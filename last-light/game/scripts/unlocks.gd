## Phase 12D (GRAPHICS_PHASE_12D_NEW_CONTENT_UNLOCKABLES.md): content that
## unlocks through play. Pure rules and state, no nodes. Each unlockable is
## real content added to the game's own systems (a gear tier in gear.gd, a
## station recipe in structure.gd, a building in structure.gd) and stays
## locked until all of its requirements are met:
##   ["level", n]                12A: your level
##   ["skill", id, rank]         12A: a skill's rank
##   ["objective", id]           12B: an objective done
##   ["milestone", id, tier]     12B: a milestone tier reached
##   ["quest", id]               12C: a quest done
##   ["looted", place type, n]   exploration: places of a type searched (their finds taken)
## main.gd checks the requirements when something that could meet them
## happens (a level, a skill, an objective, a quest, a place searched) and
## unlocks what's met, once (unlocked is kept: content once unlocked stays).
## Locked content can't be made or built (main.gd refuses it); with
## ?unlockables=0 the new content isn't offered at all.
extends RefCounted

const VERSION := 1

const UNLOCKS := [
	{"id": "officer_spear", "kind": "gear", "gear": "spear", "tier": 5, "category": "Equipment", "name": "Officer's spear", "icon": "spear",
		"about": "A long ash-shafted spear with a broad steel head and a gilded collar, the kind a watch captain carried. 14 damage, two more than the gilded spear. Forged at a forge.",
		"reqs": [["quest", "wreckers_tide"], ["level", 8]]},
	{"id": "pilum", "kind": "gear", "gear": "spear", "tier": 6, "category": "Equipment", "name": "Pilum", "icon": "spear",
		"about": "The legion's heavy spear: a long iron shank on an ash shaft, made to punch through a raider's guard. 16 damage. Forged at a forge.",
		"reqs": [["objective", "hold_the_line"], ["level", 9]]},
	{"id": "lance", "kind": "gear", "gear": "spear", "tier": 7, "category": "Equipment", "name": "Lance", "icon": "spear",
		"about": "A cavalry lance, longer than any spear: it strikes from farther off (44 rather than 34), though each thrust takes longer. 18 damage. Forged at a forge.",
		"reqs": [["quest", "the_last_light"], ["milestone", "warlord", 1]]},
	{"id": "war_sword", "kind": "gear", "gear": "sword", "tier": 3, "category": "Equipment", "name": "War sword", "icon": "sword",
		"about": "A long, broad blade with a bronze cross-guard: it reaches farther than other swords, a little slower. 18 damage. Forged at a forge.",
		"reqs": [["objective", "chieftain"], ["level", 7]]},
	{"id": "ember_blade", "kind": "gear", "gear": "sword", "tier": 4, "category": "Equipment", "name": "Ember blade", "icon": "sword",
		"about": "Dark steel tempered in the lighthouse's fire, with gilded fittings. The finest sword on the island: 21 damage. Forged at a forge.",
		"reqs": [["quest", "the_last_light"], ["level", 10]]},
	{"id": "chieftain_shield", "kind": "gear", "gear": "shield", "tier": 2, "category": "Equipment", "name": "Chieftain's shield", "icon": "shield",
		"about": "A raider chief's round shield, its iron boss and rim rebuilt in steel. Blocking costs 6 stamina a blow and covers 84 degrees each side. Forged at a forge.",
		"reqs": [["objective", "chieftain"]]},
	{"id": "centurion_scutum", "kind": "gear", "gear": "shield", "tier": 3, "category": "Equipment", "name": "Centurion's scutum", "icon": "shield",
		"about": "An officer's tall shield, gilded and bossed. Blocking costs 4 stamina a blow and covers your whole front. Forged at a forge.",
		"reqs": [["milestone", "warlord", 1], ["milestone", "camp_breaker", 1]]},
	{"id": "emberforged_armour", "kind": "gear", "gear": "armour", "tier": 4, "category": "Equipment", "name": "Ember-forged armour", "icon": "cuirass",
		"about": "Steel plates tempered in the lighthouse's fire and lined with hide: stops 80% of every bite, and keeps out 30% of the cold. Forged at a forge.",
		"reqs": [["quest", "the_last_light"]]},
	{"id": "pitch_torch", "kind": "recipe", "station": "workbench", "recipe": "pitch_torch", "category": "Items", "name": "Pitch torch", "icon": "torch",
		"about": "The old watchmen's way: a torch wrapped in pitch-soaked hide burns twice as long (360 s). Made at a workbench and lit at once.",
		"reqs": [["looted", "ruins", 1]]},
	{"id": "hearty_stew", "kind": "recipe", "station": "smokehouse", "recipe": "stew", "category": "Items", "name": "Hearty stew", "icon": "stew",
		"about": "Meat, wheat and berries, stewed at a smokehouse. The most filling food there is: +55 hunger, +15 warmth, +5 sanity.",
		"reqs": [["milestone", "founder", 1], ["skill", "forager", 1]]},
	{"id": "beacon", "kind": "building", "building": "beacon", "category": "Buildings", "name": "Beacon", "icon": "b_beacon",
		"about": "A great fire in an iron brazier on a stone base. It burns forever, lights the night, and wolves keep away from it twice as far as from a torch post.",
		"reqs": [["objective", "keepers_light"], ["level", 6]]},
]

var unlocked := {}   # id -> true
var new := {}        # id -> true (unlocked, not yet looked at in the catalogue)


static func unlock(id: String) -> Dictionary:
	for u in UNLOCKS:
		if u["id"] == id:
			return u
	return {}


## The unlockable that gates gear `kind` at `tier`, a station recipe, or a building ({} if none).
static func for_gear(kind: String, tier: int) -> Dictionary:
	for u in UNLOCKS:
		if u["kind"] == "gear" and u["gear"] == kind and int(u["tier"]) == tier:
			return u
	return {}


static func for_recipe(recipe_id: String) -> Dictionary:
	for u in UNLOCKS:
		if u["kind"] == "recipe" and u["recipe"] == recipe_id:
			return u
	return {}


static func for_building(kind: String) -> Dictionary:
	for u in UNLOCKS:
		if u["kind"] == "building" and u["building"] == kind:
			return u
	return {}


func is_unlocked(id: String) -> bool:
	return unlocked.has(id)


## Checks every locked unlockable against `met` (Callable(req: Array) -> bool,
## main.gd's reading of 12A/12B/12C and the places searched) and unlocks the
## ones whose requirements are all met. Returns the ids unlocked now.
func check(met: Callable) -> Array:
	var out := []
	for u in UNLOCKS:
		if unlocked.has(u["id"]):
			continue
		var all := true
		for r in u["reqs"]:
			if not bool(met.call(r)):
				all = false
				break
		if all:
			unlocked[u["id"]] = true
			new[u["id"]] = true
			out.append(u["id"])
	return out


func mark_seen(id: String) -> void:
	new.erase(id)


func to_dict() -> Dictionary:
	return {"v": VERSION, "unlocked": unlocked.keys(), "new": new.keys()}


## From saved data, repaired: unknown ids dropped, "new" only for unlocked ones.
## Nothing saved (before 12D): nothing yet; what you've already earned unlocks
## at the first check.
static func from_dict(d: Variant) -> RefCounted:
	var s = load("res://scripts/unlocks.gd").new()
	if typeof(d) != TYPE_DICTIONARY:
		return s
	var ul: Variant = d.get("unlocked", [])
	if typeof(ul) == TYPE_ARRAY:
		for id in ul:
			if typeof(id) == TYPE_STRING and not unlock(id).is_empty():
				s.unlocked[id] = true
	var nw: Variant = d.get("new", [])
	if typeof(nw) == TYPE_ARRAY:
		for id in nw:
			if typeof(id) == TYPE_STRING and s.unlocked.has(id):
				s.new[id] = true
	return s
