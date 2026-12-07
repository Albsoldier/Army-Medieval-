## Phase 12E (GRAPHICS_PHASE_12E_REWARDS_SYSTEM.md): one ledger for every
## reward the game pays, and the rewards 12E adds. Pure rules and state, no
## nodes. main.gd pays through it (grant()) and the Rewards page and reward
## cards read it.
##
## Rewards already in the game are recorded here, not duplicated: a quest's,
## an objective's or a milestone tier's reward claimed in the Journal or the
## Quest log (12B, 12C: experience through 12A's one-off keys, and items), and
## a place's finds taken (exploration). 12E adds three kinds, each paid once:
##   level        each level reached: its skill point (12A's, not a second
##                one), and at some levels a bundle of supplies (LEVEL_REWARDS)
##   chart        every place of one kind found (the island is fixed, so is
##                each count: world.gd POI_COUNTS): experience and supplies
##   achievement  feats read from the game's own state (ACHIEVEMENTS)
##
## Every reward has a key, and a key is paid once: `claimed` keeps them all
## (and 12A's one-off keys keep the experience from being paid twice even if
## this record were lost). `history` (saved as "log") is the record (the newest LOG_MAX). The
## Worker checks the same rules on cloud saves (server/src/rewards.js).
extends RefCounted

const VERSION := 1
const LOG_MAX := 200
const STAT_MAX := 1000000

## Supplies at some levels (the skill point comes at every level, from 12A).
## Keep server/src/rewards.js in step (its test compares them).
const LEVEL_REWARDS := {
	3: {"salve": 2, "bread": 3},
	5: {"iron": 6, "hide": 3},
	8: {"steel": 4, "salve": 2},
	10: {"steel": 5, "gold": 3},
	12: {"smoked_meat": 6, "gold": 4},
	15: {"steel": 8, "gold": 6},
	18: {"gold": 8, "salve": 4},
	20: {"gold": 12, "steel": 10},
}

## Every place of a kind found: [experience, items].
const CHARTS := {
	"lighthouse": [60, {"steel": 2, "gold": 2}],
	"shipwreck": [60, {"iron": 4, "hide": 4}],
	"ruins": [80, {"stone": 20, "salve": 2}],
	"cave": [60, {"ore": 8, "steel": 2}],
	"shrine": [60, {"salve": 3, "bread": 4}],
	"camp": [80, {"hide": 6, "smoked_meat": 4}],
}
const CHART_NAMES := {"lighthouse": "lighthouses", "shipwreck": "shipwrecks", "ruins": "ruins", "cave": "caves",
	"shrine": "shrines", "camp": "abandoned camps"}

## Achievements: each read from the game's state (main.gd _ach_progress), with
## its reward. "cond" says what's read; the Worker checks what a save can show.
const ACHIEVEMENTS := [
	{"id": "lamplighter", "title": "Lamplighter", "desc": "Raise four Beacons, the most the island allows.",
		"cond": ["structures", "beacon", 4], "xp": 60, "items": {"gold": 3}},
	{"id": "fortress", "title": "Fortress", "desc": "Stand behind twenty stone walls and two archer towers at once.",
		"cond": ["fortress", 20, 2], "xp": 80, "items": {"stone": 20, "steel": 2}},
	{"id": "armed", "title": "Armed to the Teeth", "desc": "Own the lance, the ember blade, ember-forged armour and the centurion's scutum at once.",
		"cond": ["gear", {"spear": 7, "sword": 4, "armour": 4, "shield": 3}], "xp": 120, "items": {"gold": 6}},
	{"id": "treasure_seeker", "title": "Treasure Seeker", "desc": "Take the finds from one of every kind of place: a lighthouse, a shipwreck, ruins, a cave, an abandoned camp and a hoard.",
		"cond": ["looted_kinds", ["lighthouse", "shipwreck", "ruins", "cave", "camp", "hoard"]], "xp": 80, "items": {"gold": 4}},
	{"id": "taleteller", "title": "Taleteller", "desc": "Finish every quest on the island: the three chapters of the story and all eight side quests.",
		"cond": ["quests_all"], "xp": 150, "items": {"gold": 8}},
	{"id": "collector", "title": "Collector", "desc": "Unlock everything in the Catalogue.",
		"cond": ["unlocks_all"], "xp": 100, "items": {"steel": 4, "gold": 4}},
	{"id": "master", "title": "Master of a Craft", "desc": "Raise any skill to its highest rank.",
		"cond": ["skill_max"], "xp": 50, "items": {"salve": 3}},
	{"id": "shieldbearer", "title": "Shieldbearer", "desc": "Take fifty blows on a shield.",
		"cond": ["blocks", 50], "xp": 60, "items": {"hide": 4}},
]
const CATEGORY_NAMES := {"quest": "Quest", "objective": "Objective", "milestone": "Milestone", "exploration": "Exploration",
	"level": "Level", "achievement": "Achievement"}

var claimed := {}   # key -> true (every reward ever paid)
var history: Array = []  # [{k, c, t, r, xp, pts, items, day, at, ts}] newest last, at most LOG_MAX (saved as "log")
var stats := {}     # counted here for achievements nothing else counts: "blocks"
var earlier := false   # the history was filled in from a save made before 12E


static func achievement(id: String) -> Dictionary:
	for a in ACHIEVEMENTS:
		if a["id"] == id:
			return a
	return {}


func has(key: String) -> bool:
	return claimed.has(key)


## Records a reward paid now (the caller has paid it). Returns false, recording
## nothing, if `key` was already paid or the reward isn't valid (no negative or
## fractional amounts, nothing at all).
func record(key: String, category: String, title: String, reason: String, xp: int, items: Dictionary, day: int, at: String, points := 0) -> bool:
	if key == "" or key.length() > 64 or claimed.has(key) or not CATEGORY_NAMES.has(category):
		return false
	if xp < 0 or points < 0:
		return false
	var clean := {}
	for item in items:
		var n := int(items[item])
		if n < 0 or typeof(items[item]) == TYPE_FLOAT and float(items[item]) != float(n):
			return false
		if n > 0:
			clean[str(item)] = n
	claimed[key] = true
	history.append({"k": key, "c": category, "t": title, "r": reason, "xp": xp, "pts": points, "items": clean,
		"day": day, "at": at, "ts": int(Time.get_unix_time_from_system())})
	while history.size() > LOG_MAX:
		history.pop_front()
	return true


func count(stat: String, amount := 1) -> void:
	stats[stat] = mini(int(stats.get(stat, 0)) + amount, STAT_MAX)


## Totals over the history: experience, skill points and each item.
func totals() -> Dictionary:
	var xp := 0
	var pts := 0
	var items := {}
	for e in history:
		xp += int(e["xp"])
		pts += int(e["pts"])
		for item in e["items"]:
			items[item] = int(items.get(item, 0)) + int(e["items"][item])
	return {"xp": xp, "points": pts, "items": items}


func to_dict() -> Dictionary:
	return {"v": VERSION, "claimed": claimed.keys(), "log": history.duplicate(true), "stats": stats.duplicate(), "earlier": earlier}


## From saved data, repaired, never trusted: unknown categories, bad amounts
## and entries for keys not claimed are dropped; counts clamped. Nothing saved
## (before 12E): an empty ledger (main.gd fills in what was already paid).
static func from_dict(d: Variant) -> RefCounted:
	var r = load("res://scripts/rewards.gd").new()
	if typeof(d) != TYPE_DICTIONARY:
		return r
	var c: Variant = d.get("claimed", [])
	if typeof(c) == TYPE_ARRAY:
		for k in c:
			if typeof(k) == TYPE_STRING and k.length() <= 64 and k.contains(":"):
				r.claimed[k] = true
	var l: Variant = d.get("log", [])
	if typeof(l) == TYPE_ARRAY:
		var seen := {}
		for e in l:
			if typeof(e) != TYPE_DICTIONARY or typeof(e.get("k")) != TYPE_STRING or not r.claimed.has(e["k"]) or seen.has(e["k"]):
				continue
			if not CATEGORY_NAMES.has(str(e.get("c", ""))):
				continue
			var xp := int(e.get("xp", 0))
			var pts := int(e.get("pts", 0))
			var items: Variant = e.get("items", {})
			if xp < 0 or pts < 0 or typeof(items) != TYPE_DICTIONARY:
				continue
			var ok := true
			var clean := {}
			for item in items:
				if typeof(items[item]) not in [TYPE_INT, TYPE_FLOAT] or int(items[item]) <= 0:
					ok = false
					break
				clean[str(item)] = int(items[item])
			if not ok:
				continue
			seen[e["k"]] = true
			r.history.append({"k": e["k"], "c": str(e["c"]), "t": str(e.get("t", "")).left(80), "r": str(e.get("r", "")).left(120),
				"xp": xp, "pts": pts, "items": clean, "day": maxi(int(e.get("day", 0)), 0), "at": str(e.get("at", "")).left(24),
				"ts": maxi(int(e.get("ts", 0)), 0)})
		while r.history.size() > LOG_MAX:
			r.history.pop_front()
	var s: Variant = d.get("stats", {})
	if typeof(s) == TYPE_DICTIONARY:
		for k in s:
			if str(k) == "blocks":
				r.stats["blocks"] = clampi(int(s[k]), 0, STAT_MAX)
	r.earlier = bool(d.get("earlier", false))
	return r
