## Phase 12C (GRAPHICS_PHASE_12C_QUESTS_MISSIONS.md): quests. Pure rules and
## state, no nodes, built on Phase 12B's objectives: the same requirement
## format, the same events (main.gd's _obj_event / _obj_refresh feed both),
## the same state function (main._obj_state). What quests add:
##
##   stages      a quest is a list of stages, each a set of requirements; only
##               the current stage counts, and the next opens when it's done
##               (stages can't complete out of order)
##   places      a quest is about real places of this island: its target (a
##               ruin, a wreck, a lighthouse, a shrine, a cave) and a raider
##               camp, chosen when the quest starts and kept in the save
##   steps       "reach" a place (as you come near it), "search" it (E there),
##               "clear" a camp, and "deliver" items or "report" back to the
##               settler who asked (in the village panel)
##   givers      main quests are the island's story (one chapter after
##               another); side quests are asked of your settlers (the village
##               panel) or of a shrine (its dialog)
##   outcomes    done (reward to claim in the Quest log), abandoned (side
##               quests: back to be asked again), failed (a delivery whose
##               settler was killed before you returned; it can be asked again)
##
## Rewards are paid by main.gd's _claim_reward (12B's), as 12A experience with
## the one-off key "quest:<id>", and items of the game's own.
extends RefCounted

const Objectives = preload("res://scripts/objectives.gd")

const VERSION := 1
## The quests 12C shipped with (the story's first three chapters and the
## eight side quests): 12E's "Taleteller" achievement asks for these, so it
## means the same after 16A added chapters (a save that earned it keeps it).
const TALE_IDS := ["ashes_of_the_watch", "wreckers_tide", "the_last_light", "firewood", "hunters_due", "stone_for_walls",
	"iron_for_tools", "harvest_share", "lost_cargo", "cave_echoes", "pilgrimage"]
const MAX_ACTIVE_SIDE := 3
## Requirement types quests add to 12B's (counted from events at a place, or
## completed at the giver).
const PLACE_EVENTS := ["reach", "search", "clear"]
const TURN_IN := ["deliver", "report"]

## Quests. `target`: the type of place it's about (the nearest such place to
## home when it starts; "other" means not the shrine that gave it), `camp`: a
## raider camp too (the main island's nearest to the target). In texts,
## {place}, {camp} and {giver} are filled in. reqs: [type, key, amount, words];
## key "@place"/"@camp" stands for the quest's own.
const QUESTS := [
	{"id": "ashes_of_the_watch", "kind": "main", "title": "Ashes of the Watch", "target": "ruins",
		"desc": "Smoke once rose from {place}, a watch that kept these shores. Whoever kept it is gone. Find out what's left, and light a watch of your own.",
		"stages": [
			{"text": "Travel to {place}", "reqs": [["reach", "@place", 1, "Reach {place}"]]},
			{"text": "Search {place}", "reqs": [["search", "@place", 1, "Search it (E there)"]]},
			{"text": "Keep a watch at home", "reqs": [["building", "torch_post", 2, "Torch posts standing"], ["building", "wood_wall|stone_wall", 4, "Walls standing"]]},
		], "xp": 80, "items": {"iron": 2}},
	{"id": "wreckers_tide", "kind": "main", "title": "Wreckers' Tide", "target": "shipwreck", "camp": true,
		"desc": "{place} didn't run aground by chance. Raiders lure ships onto the rocks and pick them clean, and they're camped close by.",
		"stages": [
			{"text": "Travel to {place}", "reqs": [["reach", "@place", 1, "Reach {place}"]]},
			{"text": "Search the wreck", "reqs": [["search", "@place", 1, "Search it (E there)"]]},
			{"text": "Break the wreckers", "reqs": [["clear", "@camp", 1, "Clear {camp}"]]},
			{"text": "A safe harbour", "reqs": [["building", "dock", 1, "Build a dock"]]},
		], "xp": 120, "items": {"steel": 1}},
	{"id": "the_last_light", "kind": "main", "title": "The Last Light", "target": "lighthouse",
		"desc": "{place} stands dark. Climb it, hold it through a night against what comes out of the dark, and the island will know someone still keeps a light.",
		"stages": [
			{"text": "Travel to {place}", "reqs": [["reach", "@place", 1, "Reach {place}"]]},
			{"text": "Climb the lighthouse", "reqs": [["search", "@place", 1, "Search it (E there)"]]},
			{"text": "Drive back the dark", "reqs": [["kill", "grey|timber|dire|raider|raider_chief", 6, "Defeat wolves or raiders"]]},
			{"text": "Hold until dawn", "reqs": [["dawn", "", 1, "See the next dawn"]]},
		], "xp": 200, "items": {"gold": 3}},
	# Phase 16A (GRAPHICS_PHASE_16A_MAIN_STORYLINE.md): the story's chapters IV
	# to VI (story.gd tells it). The same requirement types as every quest; the
	# "_second" places are the second-nearest of their kind to home (chapter I
	# took the nearest ruins).
	{"id": "keepers_ledger", "kind": "main", "title": "The Keeper's Ledger", "target": "ruins_second",
		"desc": "The last keeper kept a ledger of every ship, every settler and every false light on the rocks. It was hidden at {place}. Find it, keep it safe, and let the people who see your light come to you.",
		"stages": [
			{"text": "Travel to {place}", "reqs": [["reach", "@place", 1, "Reach {place}"]]},
			{"text": "Find the keeper's ledger", "reqs": [["search", "@place", 1, "Search it (E there)"]]},
			{"text": "Keep the ledger safe", "reqs": [["building", "vault", 1, "Build a treasure vault"]]},
			{"text": "Those who answer the light", "reqs": [["settlers", "", 3, "Settlers in your village"]]},
		], "xp": 220, "items": {"steel": 2, "salve": 2}},
	{"id": "the_red_sail", "kind": "main", "title": "The Red Sail", "target": "cave", "camp": true,
		"desc": "The ledger names the wreckers' master: Hask Varrow, who flies a red sail and lights false fires on the rocks. His captains hold {camp}, and his men use {place} as a store.",
		"stages": [
			{"text": "Travel to {place}", "reqs": [["reach", "@place", 1, "Reach {place}"]]},
			{"text": "Search the wreckers' store", "reqs": [["search", "@place", 1, "Search it (E there)"]]},
			{"text": "Muster a company", "reqs": [["army", "", 8, "Soldiers in your army"]]},
			{"text": "Break Varrow's captains", "reqs": [["clear", "@camp", 1, "Clear {camp}"], ["kill", "raider_chief", 1, "Defeat a raider chief yourself"]]},
		], "xp": 300, "items": {"steel": 3, "gold": 4}},
	{"id": "keepers_of_the_light", "kind": "main", "title": "Keepers of the Light",
		"desc": "Varrow has lost his captains and his store, and he'll come for the light himself. Raise a fire the whole coast can see, hold your home against the Red Sail, and keep the light burning.",
		"stages": [
			{"text": "A fire the coast can see", "reqs": [["building", "beacon|archer_tower", 1, "Raise a beacon or an archer tower"], ["building", "torch_post", 4, "Torch posts standing"]]},
			{"text": "The Red Sail's last tide", "reqs": [["kill", "raider|raider_chief", 12, "Defeat raiders yourself"]]},
			{"text": "Hold until dawn", "reqs": [["dawn", "", 1, "See the next dawn"]]},
			{"text": "Keep the light", "reqs": [["day", "", 20, "Reach day 20"]]},
		], "xp": 400, "items": {"gold": 10, "steel": 4}},
	{"id": "firewood", "kind": "side", "giver": "settler", "title": "Firewood for the Hearth",
		"desc": "{giver} shivers by an empty hearth: \"Wood for the winter, before the frost comes. Forty logs would do.\"",
		"stages": [
			{"text": "Gather wood", "reqs": [["gather", "wood", 40, "Gather wood"]]},
			{"text": "Bring it to {giver}", "reqs": [["deliver", "wood", 40, "Hand over wood (village)"]]},
		], "xp": 40, "items": {"bread": 2}},
	{"id": "hunters_due", "kind": "side", "giver": "settler", "title": "A Hunter's Due",
		"desc": "{giver} heard wolves at the fields last night: \"Thin them out, and bring us meat for the pot.\"",
		"stages": [
			{"text": "Hunt wolves", "reqs": [["kill", "grey|timber|dire", 3, "Defeat wolves yourself"]]},
			{"text": "Bring meat to {giver}", "reqs": [["deliver", "raw_meat", 4, "Hand over raw meat (village)"]]},
		], "xp": 50, "items": {"hide": 1}},
	{"id": "stone_for_walls", "kind": "side", "giver": "settler", "title": "Stone for the Walls",
		"desc": "{giver} wants stronger walls: \"Wood burns and rots. Bring stone, and we'll build something that lasts.\"",
		"stages": [
			{"text": "Gather stone", "reqs": [["gather", "stone", 30, "Gather stone"]]},
			{"text": "Bring it to {giver}", "reqs": [["deliver", "stone", 30, "Hand over stone (village)"]]},
		], "xp": 40, "items": {"salve": 1}},
	{"id": "iron_for_tools", "kind": "side", "giver": "settler", "title": "Iron for Tools",
		"desc": "{giver}'s hoe snapped in the field: \"Iron ore, if you can dig it. Ten pieces.\"",
		"stages": [
			{"text": "Mine iron ore", "reqs": [["gather", "ore", 10, "Mine iron ore"]]},
			{"text": "Bring it to {giver}", "reqs": [["deliver", "ore", 10, "Hand over iron ore (village)"]]},
		], "xp": 60, "items": {"steel": 1}},
	{"id": "harvest_share", "kind": "side", "giver": "settler", "title": "A Share of the Harvest",
		"desc": "{giver} counts the stores: \"Reap the fields yourself, and set some wheat aside for the lean days.\"",
		"stages": [
			{"text": "Reap ripe fields", "reqs": [["harvest", "", 2, "Reap fields yourself"]]},
			{"text": "Bring wheat to {giver}", "reqs": [["deliver", "wheat", 6, "Hand over wheat (village)"]]},
		], "xp": 40, "items": {"smoked_meat": 2}},
	{"id": "lost_cargo", "kind": "side", "giver": "settler", "title": "Lost Cargo", "target": "shipwreck",
		"desc": "{giver} came ashore from {place}: \"My chest went down with her. If anything's left, I'd like to know.\"",
		"stages": [
			{"text": "Travel to {place}", "reqs": [["reach", "@place", 1, "Reach {place}"]]},
			{"text": "Search the wreck", "reqs": [["search", "@place", 1, "Search it (E there)"]]},
			{"text": "Tell {giver} what you found", "reqs": [["report", "", 1, "Report back (village)"]]},
		], "xp": 50, "items": {}},
	{"id": "cave_echoes", "kind": "side", "giver": "settler", "title": "Echoes in the Dark", "target": "cave",
		"desc": "{giver} heard voices from {place}: \"Probably the wind. Probably.\"",
		"stages": [
			{"text": "Travel to {place}", "reqs": [["reach", "@place", 1, "Reach {place}"]]},
			{"text": "Search the cave", "reqs": [["search", "@place", 1, "Search it (E there)"]]},
			{"text": "Tell {giver} what you found", "reqs": [["report", "", 1, "Report back (village)"]]},
		], "xp": 50, "items": {"salve": 1}},
	{"id": "pilgrimage", "kind": "side", "giver": "shrine", "title": "The Pilgrim's Road", "target": "shrine_other",
		"desc": "The shrine's stones are cold, but the old marks point the way to {place}. Walk the road the pilgrims walked.",
		"stages": [
			{"text": "Walk to {place}", "reqs": [["reach", "@place", 1, "Reach {place}"]]},
			{"text": "Pray at {place}", "reqs": [["search", "@place", 1, "Pray there (E)"]]},
		], "xp": 50, "items": {}},
]

# ---------- State ----------

## quest id -> {"stage": int, "progress": [counts], "place": poi id, "camp": camp id, "giver": name or shrine id, "day": started}
var active := {}
var done := {}        # quest id -> true
var claimed := {}     # quest id -> true
var failed := {}      # quest id -> times failed (it can be asked again)
var tracked := ""     # the side quest shown on the map ("" = none)
var state_fn := Callable()   # main._obj_state (12B's)


static func quest(id: String) -> Dictionary:
	for q in QUESTS:
		if q["id"] == id:
			return q
	return {}


static func main_ids() -> Array:
	return QUESTS.filter(func(q): return q["kind"] == "main").map(func(q): return q["id"])


## The main quest to start next (the first not yet done or under way), or "".
func next_main() -> String:
	for id in main_ids():
		if not done.has(id):
			return "" if active.has(id) else id
	return ""


func current_main() -> String:
	for id in main_ids():
		if active.has(id):
			return id
	return ""


func status(id: String) -> String:
	if claimed.has(id):
		return "claimed"
	if done.has(id):
		return "done"
	if active.has(id):
		return "active"
	if failed.has(id):
		return "failed"
	return "available"


## Starts quest `id` at `place` (a place id; "" if it has none), `camp`, from
## `giver`. Returns "" or why not (nothing changes).
func start(id: String, place := "", camp := "", giver := "", day := 0) -> String:
	var q := quest(id)
	if q.is_empty():
		return "There's no such quest."
	if active.has(id):
		return "You're already on it."
	if done.has(id):
		return "You've done that already."
	if q["kind"] == "main" and next_main() != id:
		return "Not yet: the story isn't there."
	if q["kind"] == "side" and active_side().size() >= MAX_ACTIVE_SIDE:
		return "You have %d side quests already. Finish or abandon one first." % MAX_ACTIVE_SIDE
	if q.has("target") and place == "":
		return "There's no such place on this island."
	if q.get("camp", false) and camp == "":
		return "There's no raider camp to clear."
	active[id] = {"stage": 0, "progress": _zeros(q, 0), "place": place, "camp": camp, "giver": giver, "day": day}
	failed.erase(id)
	if q["kind"] == "side" and tracked == "":
		tracked = id
	return ""


func active_side() -> Array:
	return active.keys().filter(func(id): return quest(id)["kind"] == "side")


static func _zeros(q: Dictionary, stage: int) -> Array:
	var z := []
	for r in q["stages"][stage]["reqs"]:
		z.append(0)
	return z


## A side quest given up: it goes back to be asked again (its progress is lost).
func abandon(id: String) -> String:
	if not active.has(id):
		return "You're not on that quest."
	if quest(id)["kind"] != "side":
		return "The island's story can't be abandoned."
	active.erase(id)
	if tracked == id:
		tracked = active_side()[0] if not active_side().is_empty() else ""
	return ""


## A settler who asked for something was killed: their quests fail. Returns the ids failed.
func giver_lost(giver: String) -> Array:
	var out := []
	for id in active.keys():
		if active[id]["giver"] == giver and quest(id).get("giver", "") == "settler":
			active.erase(id)
			failed[id] = int(failed.get(id, 0)) + 1
			out.append(id)
	if not active.has(tracked):
		tracked = active_side()[0] if not active_side().is_empty() else ""
	return out


## Requirement `i` of quest `id`'s current stage: [have, need].
func req_progress(id: String, i: int) -> Array:
	var a: Dictionary = active[id]
	var r: Array = quest(id)["stages"][int(a["stage"])]["reqs"][i]
	var need := int(r[2])
	if r[0] in Objectives.STATE_TYPES:
		return [clampi(int(state_fn.call(str(r[0]), str(r[1]))) if state_fn.is_valid() else 0, 0, need), need]
	return [clampi(int(a["progress"][i]) if i < (a["progress"] as Array).size() else 0, 0, need), need]


func _key(a: Dictionary, key: String) -> String:
	return str(a["place"]) if key == "@place" else (str(a["camp"]) if key == "@camp" else key)


## Something happened (12B's events, and "reach", "search", "clear" at a place
## or camp id): counted for each active quest's current stage only. Returns
## {"stages": [[id, stage reached]], "done": [ids]}.
func event(type: String, key: String, amount := 1) -> Dictionary:
	if not (type in Objectives.EVENT_TYPES or type in PLACE_EVENTS) or amount <= 0 or amount > Objectives.MAX_EVENT_AMOUNT:
		return {"stages": [], "done": []}
	for id in active:
		var a: Dictionary = active[id]
		var reqs: Array = quest(id)["stages"][int(a["stage"])]["reqs"]
		for i in reqs.size():
			var r: Array = reqs[i]
			if r[0] == type and Objectives._matches(_key(a, str(r[1])), key):
				a["progress"][i] = mini(int(a["progress"][i]) + amount, int(r[2]))
	return refresh()


## Advances every active quest whose current stage is met (one stage at a
## time, in order; a quest whose next stage is met already moves on at once).
func refresh() -> Dictionary:
	var out := {"stages": [], "done": []}
	for id in active.keys():
		var guard := 0
		while active.has(id) and guard < 10:
			guard += 1
			if not _stage_met(id):
				break
			_advance(id, out)
	return out


func _stage_met(id: String) -> bool:
	var a: Dictionary = active[id]
	var reqs: Array = quest(id)["stages"][int(a["stage"])]["reqs"]
	for i in reqs.size():
		if reqs[i][0] in TURN_IN:
			return false   # (completed at the giver, by turn_in())
		var rp := req_progress(id, i)
		if int(rp[0]) < int(rp[1]):
			return false
	return true


func _advance(id: String, out: Dictionary) -> void:
	var q := quest(id)
	var a: Dictionary = active[id]
	var next := int(a["stage"]) + 1
	if next >= (q["stages"] as Array).size():
		active.erase(id)
		done[id] = true
		if tracked == id:
			tracked = active_side()[0] if not active_side().is_empty() else ""
		out["done"].append(id)
	else:
		a["stage"] = next
		a["progress"] = _zeros(q, next)
		out["stages"].append([id, next])


## What the current stage asks to hand over at its giver: {} if nothing, or
## {"type": "deliver"/"report", "item": id, "n": amount}.
func turn_in_need(id: String) -> Dictionary:
	if not active.has(id):
		return {}
	var a: Dictionary = active[id]
	for r in quest(id)["stages"][int(a["stage"])]["reqs"]:
		if r[0] in TURN_IN:
			return {"type": r[0], "item": str(r[1]), "n": int(r[2])}
	return {}


## The giver's turn-in: completes the current stage (deliver: `have` must hold
## enough of the item, which main.gd then takes). Returns refresh()'s result,
## or {"error": why}.
func turn_in(id: String, giver: String, have: int) -> Dictionary:
	var need := turn_in_need(id)
	if need.is_empty():
		return {"error": "Nothing to hand over for that quest."}
	if str(active[id]["giver"]) != giver:
		return {"error": "That isn't who asked."}
	if need["type"] == "deliver" and have < int(need["n"]):
		return {"error": "You need %d; you have %d." % [int(need["n"]), have]}
	var out := {"stages": [], "done": []}
	_advance(id, out)
	var more := refresh()
	out["stages"].append_array(more["stages"])
	out["done"].append_array(more["done"])
	return out


func cannot_claim(id: String) -> String:
	if quest(id).is_empty():
		return "There's no such quest."
	if claimed.has(id):
		return "Already claimed."
	if not done.has(id):
		return "Not done yet."
	return ""


func claim(id: String) -> Dictionary:
	if cannot_claim(id) != "":
		return {}
	claimed[id] = true
	var q := quest(id)
	return {"xp": int(q["xp"]), "items": (q["items"] as Dictionary).duplicate(), "key": "quest:" + id}


func claimable() -> int:
	return done.keys().filter(func(id): return not claimed.has(id)).size()


# ---------- Saving ----------

func to_dict() -> Dictionary:
	return {"v": VERSION, "active": active.duplicate(true), "done": done.keys(), "claimed": claimed.keys(),
		"failed": failed.duplicate(), "tracked": tracked}


## Quests from saved data, repaired (never trusted): unknown quests dropped;
## main quests done only in order, at most one under way (the next); a stage
## within the quest; counts within their requirement; a quest needing a place
## or a camp keeps one that `places`/`camps` (the island's ids) know, or it's
## dropped (it can start again); claims need the quest done; at most
## MAX_ACTIVE_SIDE side quests. Nothing saved (before 12C): no quests yet.
static func from_dict(d: Variant, places: Dictionary = {}, camps: Dictionary = {}) -> RefCounted:
	var s = load("res://scripts/quests.gd").new()
	if typeof(d) != TYPE_DICTIONARY:
		return s
	var dn: Variant = d.get("done", [])
	if typeof(dn) == TYPE_ARRAY:
		for id in dn:
			if typeof(id) == TYPE_STRING and not quest(id).is_empty():
				s.done[id] = true
	var in_order := true
	for id in main_ids():
		if not s.done.has(id):
			in_order = false
		elif not in_order:
			s.done.erase(id)
	var cl: Variant = d.get("claimed", [])
	if typeof(cl) == TYPE_ARRAY:
		for id in cl:
			if typeof(id) == TYPE_STRING and s.done.has(id):
				s.claimed[id] = true
	var fl: Variant = d.get("failed", {})
	if typeof(fl) == TYPE_DICTIONARY:
		for id in fl:
			if not quest(str(id)).is_empty() and quest(str(id))["kind"] == "side" and not s.done.has(str(id)):
				s.failed[str(id)] = clampi(int(fl[id]) if typeof(fl[id]) in [TYPE_INT, TYPE_FLOAT] else 1, 1, 1000)
	var ac: Variant = d.get("active", {})
	if typeof(ac) == TYPE_DICTIONARY:
		for id in ac:
			var q := quest(str(id))
			var a: Variant = ac[id]
			if q.is_empty() or s.done.has(str(id)) or typeof(a) != TYPE_DICTIONARY:
				continue
			if q["kind"] == "main" and s.next_main() != str(id):
				continue
			if q["kind"] == "side" and s.active_side().size() >= MAX_ACTIVE_SIDE:
				continue
			var place := str(a.get("place", ""))
			var camp := str(a.get("camp", ""))
			if q.has("target") and not places.has(place):
				continue
			if q.get("camp", false) and not camps.has(camp):
				continue
			var stage := clampi(int(a.get("stage", 0)) if typeof(a.get("stage", 0)) in [TYPE_INT, TYPE_FLOAT] else 0, 0, (q["stages"] as Array).size() - 1)
			var reqs: Array = q["stages"][stage]["reqs"]
			var pr: Variant = a.get("progress", [])
			var p := []
			for i in reqs.size():
				var v: Variant = pr[i] if typeof(pr) == TYPE_ARRAY and i < pr.size() else 0
				p.append(clampi(int(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else 0, 0, int(reqs[i][2])) if reqs[i][0] in Objectives.EVENT_TYPES or reqs[i][0] in PLACE_EVENTS else 0)
			s.active[str(id)] = {"stage": stage, "progress": p, "place": place if q.has("target") else "",
				"camp": camp if q.get("camp", false) else "", "giver": str(a.get("giver", "")).left(64), "day": maxi(int(a.get("day", 0)) if typeof(a.get("day", 0)) in [TYPE_INT, TYPE_FLOAT] else 0, 0)}
			s.failed.erase(str(id))
	var tr: Variant = d.get("tracked", "")
	s.tracked = str(tr) if typeof(tr) == TYPE_STRING and s.active.has(str(tr)) and quest(str(tr))["kind"] == "side" else ""
	return s
