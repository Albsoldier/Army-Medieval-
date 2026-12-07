## Phase 12B (GRAPHICS_PHASE_12B_OBJECTIVES_MILESTONES.md): objectives and
## milestones. Pure rules and state, no nodes: main.gd tells it what happens
## (event(): something gathered, crafted, built, killed, a dawn) and lets it
## read the game's state when something changes (refresh(): buildings, gear,
## places, army, settlers...). Nothing is checked per frame.
##
## Main objectives are a path: one is open at a time, the next opens when it's
## done. Optional objectives are all open from the start, done in any order or
## not at all. Each objective has one or more requirements; each requirement is
## either counted (from events while the objective is open: "gather 20 wood")
## or a state ("have a workbench", "3 soldiers in your army"), read from the game.
##
## Milestones are long-term, across sessions and lives: tiers of lifetime
## statistics (wood gathered, buildings raised, places found, enemies
## defeated, nights lived, settlers, army).
##
## Rewards are Phase 12A experience (source "objectives", paid once each
## through Progression.award's one-off keys "obj:<id>" and "ms:<id>:<tier>")
## and, for some main objectives, a few of the game's own items. They're
## claimed in the Journal; a claim is refused unless the objective is done and
## not yet claimed (and, for experience, progression is on), so nothing is
## paid twice.
extends RefCounted

const VERSION := 1

## Requirement types. Counted ("event") ones add up while the objective is
## open; state ones read the game (main.gd's state function).
const EVENT_TYPES := ["gather", "craft", "kill", "harvest", "dawn"]
const STATE_TYPES := ["building", "tool", "gear", "places", "camps", "army", "settlers", "boat", "day"]
const MAX_EVENT_AMOUNT := 1000     # more than any one action gives: anything bigger is refused

## Objectives. reqs: [type, key ("a|b" = any of them), amount, words]. reward:
## experience, and items (the game's own) for some main ones.
const OBJECTIVES := [
	{"id": "first_light", "kind": "main", "title": "First Light", "desc": "You wake on a strange shore with nothing. Gather what the island gives freely: wood from the trees, stone from the rocks (E beside them).",
		"reqs": [["gather", "wood", 20, "Gather wood"], ["gather", "stone", 10, "Gather stone"]], "xp": 30, "items": {}},
	{"id": "against_the_dark", "kind": "main", "title": "Against the Dark", "desc": "Wolves fear fire, and the nights are long. Build a campfire (C) and light a torch (R).",
		"reqs": [["craft", "campfire", 1, "Build a campfire"], ["craft", "torch", 1, "Light a torch"]], "xp": 30, "items": {"berries": 6}},
	{"id": "a_place_to_work", "kind": "main", "title": "A Place to Work", "desc": "Build a workbench (B to build) and make an axe at it: one swing fells twenty times the wood.",
		"reqs": [["building", "workbench", 1, "Build a workbench"], ["tool", "axe", 1, "Make an axe"]], "xp": 40, "items": {"salve": 1}},
	{"id": "shelter", "kind": "main", "title": "Shelter", "desc": "Pitch a tent, where you'll wake if you fall, and raise walls against the wolves.",
		"reqs": [["building", "tent", 1, "Pitch a tent"], ["building", "wood_wall|stone_wall", 4, "Build walls"]], "xp": 50, "items": {}},
	{"id": "know_the_island", "kind": "main", "title": "Know the Island", "desc": "Ruins, wrecks, caves and shrines lie across the island. Find three of them.",
		"reqs": [["places", "", 3, "Discover places"]], "xp": 60, "items": {"smoked_meat": 2}},
	{"id": "iron_and_fire", "kind": "main", "title": "Iron and Fire", "desc": "Build a forge, mine iron ore with a pickaxe, and forge an iron spear or an iron sword.",
		"reqs": [["building", "forge", 1, "Build a forge"], ["gear", "spear:2|sword:0", 1, "Forge an iron weapon"]], "xp": 80, "items": {}},
	{"id": "hold_the_line", "kind": "main", "title": "Hold the Line", "desc": "Build a barracks and recruit soldiers to fight beside you.",
		"reqs": [["building", "barracks", 1, "Build a barracks"], ["army", "", 3, "Soldiers in your army"]], "xp": 80, "items": {"iron": 4}},
	{"id": "raider_hunt", "kind": "main", "title": "Raider Hunt", "desc": "Raiders hold camps across the island. Take one: defeat every raider guarding it.",
		"reqs": [["camps", "", 1, "Clear a raider camp"]], "xp": 100, "items": {}},
	{"id": "a_village", "kind": "main", "title": "A Village", "desc": "Build a cottage and a farm field, and keep food in your chests: settlers will come to live there.",
		"reqs": [["building", "house", 1, "Build a cottage"], ["building", "field", 1, "Build a farm field"], ["settlers", "", 2, "Settlers in your village"]], "xp": 100, "items": {}},
	{"id": "the_long_night", "kind": "main", "title": "The Long Night", "desc": "Hold out on the island until the tenth day dawns.",
		"reqs": [["day", "", 10, "Reach day 10"]], "xp": 150, "items": {"gold": 2}},
	{"id": "wolf_hunter", "kind": "optional", "title": "Wolf Hunter", "desc": "Bring down wolves with your own weapon.",
		"reqs": [["kill", "grey|timber|dire", 5, "Defeat wolves yourself"]], "xp": 40, "items": {}},
	{"id": "forager", "kind": "optional", "title": "Forager", "desc": "Pick berries from the bushes (not in winter).",
		"reqs": [["gather", "berries", 30, "Pick berries"]], "xp": 25, "items": {}},
	{"id": "deep_seams", "kind": "optional", "title": "Deep Seams", "desc": "Mine iron ore from the dark rocks, with a pickaxe in hand.",
		"reqs": [["gather", "ore", 20, "Mine iron ore"]], "xp": 40, "items": {}},
	{"id": "smoke_and_salt", "kind": "optional", "title": "Smoke and Salt", "desc": "Build a smokehouse and smoke your meat in it: the best food there is.",
		"reqs": [["building", "smokehouse", 1, "Build a smokehouse"], ["craft", "smoke", 1, "Smoke meat"]], "xp": 30, "items": {}},
	{"id": "keepers_light", "kind": "optional", "title": "Keeper's Light", "desc": "Find one of the island's lighthouses.",
		"reqs": [["places", "lighthouse", 1, "Find a lighthouse"]], "xp": 40, "items": {}},
	{"id": "pilgrim", "kind": "optional", "title": "Pilgrim", "desc": "Find two of the island's shrines.",
		"reqs": [["places", "shrine", 2, "Find shrines"]], "xp": 40, "items": {}},
	{"id": "seafarer", "kind": "optional", "title": "Seafarer", "desc": "Build a dock at the water's edge, and a boat at it.",
		"reqs": [["building", "dock", 1, "Build a dock"], ["boat", "", 1, "Build a boat"]], "xp": 50, "items": {}},
	{"id": "watchtower", "kind": "optional", "title": "Watchtower", "desc": "Defend your home: an archer tower, and torch posts the wolves keep away from.",
		"reqs": [["building", "archer_tower", 1, "Build an archer tower"], ["building", "torch_post", 2, "Build torch posts"]], "xp": 50, "items": {}},
	{"id": "gold_seeker", "kind": "optional", "title": "Gold Seeker", "desc": "Mine gold from the glinting rocks.",
		"reqs": [["gather", "gold", 5, "Mine gold"]], "xp": 50, "items": {}},
	{"id": "chieftain", "kind": "optional", "title": "Chieftain's Fall", "desc": "Defeat a raider chief with your own weapon.",
		"reqs": [["kill", "raider_chief", 1, "Defeat a raider chief"]], "xp": 60, "items": {}},
	{"id": "harvest_home", "kind": "optional", "title": "Harvest Home", "desc": "Reap ripe wheat from your fields yourself (E when golden).",
		"reqs": [["harvest", "", 3, "Reap fields"]], "xp": 30, "items": {}},
]

## Milestones: lifetime statistics in tiers. `stat` is counted from events
## (wood, stone, built, kills, nights) or the best the game's state has been
## (places, camps, settlers, army). xp[i]: the reward for tier i.
const MILESTONES := [
	{"id": "woodsman", "category": "Gathering", "title": "Woodsman", "stat": "wood", "unit": "wood gathered", "tiers": [100, 500, 2000, 10000], "xp": [20, 50, 100, 200]},
	{"id": "stonecutter", "category": "Gathering", "title": "Stonecutter", "stat": "stone", "unit": "stone, ore and gold mined", "tiers": [100, 500, 2000, 10000], "xp": [20, 50, 100, 200]},
	{"id": "builder", "category": "Construction", "title": "Builder", "stat": "built", "unit": "buildings raised", "tiers": [5, 20, 50, 120], "xp": [20, 50, 100, 200]},
	{"id": "explorer", "category": "Exploration", "title": "Explorer", "stat": "places", "unit": "places discovered", "tiers": [3, 10, 20, 30], "xp": [20, 60, 120, 250]},
	{"id": "slayer", "category": "Combat", "title": "Slayer", "stat": "kills", "unit": "enemies defeated yourself", "tiers": [10, 50, 200, 500], "xp": [20, 50, 100, 200]},
	{"id": "camp_breaker", "category": "Combat", "title": "Camp Breaker", "stat": "camps", "unit": "raider camps cleared", "tiers": [1, 3, 6], "xp": [40, 100, 200]},
	{"id": "survivor", "category": "Survival", "title": "Survivor", "stat": "nights", "unit": "nights lived through", "tiers": [3, 10, 30, 100], "xp": [20, 60, 120, 250]},
	{"id": "founder", "category": "Settlement", "title": "Founder", "stat": "settlers", "unit": "settlers at once", "tiers": [2, 6, 12, 20], "xp": [30, 80, 150, 250]},
	{"id": "warlord", "category": "Settlement", "title": "Warlord", "stat": "army", "unit": "soldiers at once", "tiers": [5, 15, 30, 60], "xp": [30, 80, 150, 250]},
]
const EVENT_STATS := ["wood", "stone", "built", "kills", "nights"]
const STATE_STATS := ["places", "camps", "settlers", "army"]
const STAT_MAX := 100000000

# ---------- State ----------

var progress := {}    # objective id -> [count per requirement] (counted requirements; state ones are read)
var done := {}        # objective id -> true
var claimed := {}     # objective id -> true
var stats := {}       # milestone stat -> lifetime count or best
var ms_claimed := {}  # milestone id -> tiers claimed (0..)
## Set by main.gd: Callable(type: String, key: String) -> int, the game's state
## for a state requirement (e.g. ("building", "workbench") -> 1).
var state_fn := Callable()


static func objective(id: String) -> Dictionary:
	for o in OBJECTIVES:
		if o["id"] == id:
			return o
	return {}


static func milestone(id: String) -> Dictionary:
	for m in MILESTONES:
		if m["id"] == id:
			return m
	return {}


static func main_ids() -> Array:
	return OBJECTIVES.filter(func(o): return o["kind"] == "main").map(func(o): return o["id"])


## The open main objective ("" when the path is finished).
func current_main() -> String:
	for id in main_ids():
		if not done.has(id):
			return id
	return ""


func is_open(id: String) -> bool:
	var o := objective(id)
	if o.is_empty() or done.has(id):
		return false
	return o["kind"] == "optional" or current_main() == id


## "locked", "open", "done" (reward waiting) or "claimed".
func status(id: String) -> String:
	if claimed.has(id):
		return "claimed"
	if done.has(id):
		return "done"
	return "open" if is_open(id) else "locked"


## A requirement's progress: [have, need].
func req_progress(id: String, i: int) -> Array:
	var o := objective(id)
	var r: Array = o["reqs"][i]
	var need := int(r[2])
	if done.has(id):
		return [need, need]
	if r[0] in STATE_TYPES:
		return [clampi(_state(str(r[0]), str(r[1])), 0, need), need]
	var p: Array = progress.get(id, [])
	return [clampi(int(p[i]) if i < p.size() else 0, 0, need), need]


func _state(type: String, key: String) -> int:
	return int(state_fn.call(type, key)) if state_fn.is_valid() else 0


static func _matches(key: String, value: String) -> bool:
	return key == "" or value in key.split("|")


## Something happened: `type` (gather, craft, kill, harvest, dawn) of `key`
## (wood, campfire, grey...), `amount` times. Counts it for open objectives
## and lifetime statistics, then checks for completions. Returns the ids
## completed by it. Unknown types, negative or oversized amounts change nothing.
func event(type: String, key: String, amount := 1) -> Array:
	if not type in EVENT_TYPES or amount <= 0 or amount > MAX_EVENT_AMOUNT:
		return []
	match type:
		"gather":
			if key == "wood":
				_add_stat("wood", amount)
			elif key in ["stone", "ore", "gold"]:
				_add_stat("stone", amount)
		"kill":
			_add_stat("kills", amount)
		"dawn":
			_add_stat("nights", amount)
	for o in OBJECTIVES:
		var id: String = o["id"]
		if not is_open(id):
			continue
		var reqs: Array = o["reqs"]
		var p: Array = progress.get(id, [])
		while p.size() < reqs.size():
			p.append(0)
		for i in reqs.size():
			var r: Array = reqs[i]
			if r[0] == type and _matches(str(r[1]), key):
				p[i] = mini(int(p[i]) + amount, int(r[2]))
		progress[id] = p
	return refresh()


## A building stood past the undo time (counted for the Builder milestone).
func building_raised() -> Array:
	_add_stat("built", 1)
	return refresh()


func _add_stat(stat: String, amount: int) -> void:
	stats[stat] = mini(int(stats.get(stat, 0)) + amount, STAT_MAX)


## Reads the game's state (best values for the state milestones) and completes
## every open objective whose requirements are all met; a finished main
## objective opens the next, which is checked at once. Returns the ids completed.
func refresh() -> Array:
	for s in STATE_STATS:
		stats[s] = maxi(int(stats.get(s, 0)), _state(s, ""))
	var completed := []
	var again := true
	while again:
		again = false
		for o in OBJECTIVES:
			var id: String = o["id"]
			if not is_open(id):
				continue
			var all := true
			for i in (o["reqs"] as Array).size():
				var rp := req_progress(id, i)
				if int(rp[0]) < int(rp[1]):
					all = false
					break
			if all:
				done[id] = true
				progress.erase(id)
				completed.append(id)
				again = true
	return completed


## Milestone tier reached (0 = none) and the next threshold (0 at the top).
func milestone_tier(id: String) -> int:
	var m := milestone(id)
	var v := int(stats.get(m["stat"], 0))
	var t := 0
	for th in m["tiers"]:
		if v >= int(th):
			t += 1
	return t


## Why objective `id`'s reward can't be claimed now, or "".
func cannot_claim(id: String) -> String:
	var o := objective(id)
	if o.is_empty():
		return "There's no such objective."
	if claimed.has(id):
		return "Already claimed."
	if not done.has(id):
		return "Not done yet."
	return ""


## Marks objective `id` claimed and returns its reward ({"xp", "items"}), or
## {} (and changes nothing) if it can't be claimed.
func claim(id: String) -> Dictionary:
	if cannot_claim(id) != "":
		return {}
	claimed[id] = true
	var o := objective(id)
	return {"xp": int(o["xp"]), "items": (o["items"] as Dictionary).duplicate(), "key": "obj:" + id}


## Why milestone `id`'s next tier can't be claimed now, or "".
func cannot_claim_milestone(id: String) -> String:
	var m := milestone(id)
	if m.is_empty():
		return "There's no such milestone."
	var have := int(ms_claimed.get(id, 0))
	if have >= (m["tiers"] as Array).size():
		return "Every tier claimed."
	if milestone_tier(id) <= have:
		return "Reach %d %s first." % [int(m["tiers"][have]), m["unit"]]
	return ""


func claim_milestone(id: String) -> Dictionary:
	if cannot_claim_milestone(id) != "":
		return {}
	var have := int(ms_claimed.get(id, 0))
	ms_claimed[id] = have + 1
	var m := milestone(id)
	return {"xp": int(m["xp"][have]), "items": {}, "key": "ms:%s:%d" % [id, have + 1]}


## Rewards waiting to be claimed (objectives and milestone tiers).
func claimable() -> int:
	var n := 0
	for id in done:
		if not claimed.has(id):
			n += 1
	for m in MILESTONES:
		n += maxi(milestone_tier(m["id"]) - int(ms_claimed.get(m["id"], 0)), 0)
	return n


# ---------- Saving ----------

func to_dict() -> Dictionary:
	return {"v": VERSION, "progress": progress.duplicate(true), "done": done.keys(), "claimed": claimed.keys(),
		"stats": stats.duplicate(), "ms": ms_claimed.duplicate()}


## Objectives from saved data, repaired where out of bounds (never trusted):
## nothing saved (a save from before 12B) starts the path afresh; unknown ids
## are dropped; main objectives count as done only in path order; a claim
## needs its objective done; counts are clamped to their requirement; a
## milestone's claimed tiers can't pass the tiers its statistic has reached.
static func from_dict(d: Variant) -> RefCounted:
	var q = load("res://scripts/objectives.gd").new()
	if typeof(d) != TYPE_DICTIONARY:
		return q
	var dn: Variant = d.get("done", [])
	if typeof(dn) == TYPE_ARRAY:
		for id in dn:
			if typeof(id) == TYPE_STRING and not objective(id).is_empty():
				q.done[id] = true
	var path_ok := true
	for id in main_ids():
		if not q.done.has(id):
			path_ok = false
		elif not path_ok:
			q.done.erase(id)   # (done after one that isn't: not in path order)
	var cl: Variant = d.get("claimed", [])
	if typeof(cl) == TYPE_ARRAY:
		for id in cl:
			if typeof(id) == TYPE_STRING and q.done.has(id):
				q.claimed[id] = true
	var pr: Variant = d.get("progress", {})
	if typeof(pr) == TYPE_DICTIONARY:
		for id in pr:
			var o := objective(str(id))
			if o.is_empty() or q.done.has(str(id)) or typeof(pr[id]) != TYPE_ARRAY:
				continue
			var reqs: Array = o["reqs"]
			var p := []
			for i in reqs.size():
				var v: Variant = pr[id][i] if i < pr[id].size() else 0
				var n := clampi(int(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else 0, 0, int(reqs[i][2]))
				p.append(n if reqs[i][0] in EVENT_TYPES else 0)
			q.progress[str(id)] = p
	var st: Variant = d.get("stats", {})
	if typeof(st) == TYPE_DICTIONARY:
		for k in st:
			if str(k) in EVENT_STATS or str(k) in STATE_STATS:
				q.stats[str(k)] = clampi(int(st[k]) if typeof(st[k]) in [TYPE_INT, TYPE_FLOAT] else 0, 0, STAT_MAX)
	var ms: Variant = d.get("ms", {})
	if typeof(ms) == TYPE_DICTIONARY:
		for k in ms:
			if milestone(str(k)).is_empty():
				continue
			q.ms_claimed[str(k)] = clampi(int(ms[k]) if typeof(ms[k]) in [TYPE_INT, TYPE_FLOAT] else 0, 0, q.milestone_tier(str(k)))
	return q
