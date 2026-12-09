## Phase 14C (GRAPHICS_PHASE_14C_SETTLEMENT_UPGRADES.md): settlement upgrades.
## Pure data and rules, no nodes: what each building becomes at each level,
## what that costs, how long the work takes, and what it does through the
## systems the building already has. Nothing here is a new resource or a new
## mechanic: costs are in the island's own materials; effects are the
## building's existing numbers (beds, barracks room, wheat per harvest, a
## tower's reach and blow, a trap's or the oil's harm, a post's light) and its
## health.
##
## Every building has three levels. Level 1 is the building as built (and as
## every save before 14C holds it). Upgrading pays the next level's cost and
## starts the work: scaffolding goes up round it for BUILD_TIME seconds
## (pressing E at it helps the work along, as repairing does), and the
## building keeps working meanwhile; when the work is done it stands at its
## new level: a better exterior, more inside (wall-mounted or within the
## furniture already there: the floor you walk on is the same), and its
## effect. Taking it down gives back what it cost as before, plus the same
## share of what its upgrades cost.
##
## Off with ?upgrades=0: no upgrades offered, levels in a save shown and kept
## as they are, and written back unchanged.
extends RefCounted

const MAX_LEVEL := 3
## Seconds of work for each level (2, 3); E at the building takes HELP off.
const BUILD_TIME := {2: 40.0, 3: 75.0}
const HELP := 4.0
## Health at each level, times the building's own.
const HP_FACTOR := {1: 1.0, 2: 1.25, 3: 1.5}

## kind -> [level 2, level 3]: {"name", "cost", "does"} (what it does, in a line).
const LEVELS := {
	"house": [
		{"name": "Timber cottage", "cost": {"wood": 20, "stone": 10}, "does": "3 beds (was 2)"},
		{"name": "Stone house", "cost": {"stone": 24, "wood": 12, "iron": 2}, "does": "4 beds"}],
	"barracks": [
		{"name": "Garrison hall", "cost": {"wood": 20, "stone": 14}, "does": "Houses 12 soldiers (was 10)"},
		{"name": "Fortified barracks", "cost": {"stone": 28, "wood": 14, "iron": 4}, "does": "Houses 15 soldiers"}],
	"workbench": [
		{"name": "Carpenter's shop", "cost": {"wood": 12, "stone": 4}, "does": "Sturdier; tools racked, timber stored"},
		{"name": "Joiner's workshop", "cost": {"wood": 18, "stone": 8, "iron": 2}, "does": "Sturdier still; a full joiner's shop"}],
	"forge": [
		{"name": "Smithy", "cost": {"stone": 14, "wood": 6}, "does": "Sturdier; a second hearth, more tools"},
		{"name": "Master forge", "cost": {"stone": 20, "iron": 4, "wood": 6}, "does": "Sturdier still; a master smith's forge"}],
	"smokehouse": [
		{"name": "Smoking shed", "cost": {"wood": 10, "stone": 6}, "does": "Sturdier; more racks hung"},
		{"name": "Larder house", "cost": {"stone": 12, "wood": 8}, "does": "Sturdier still; a stocked larder"}],
	"vault": [
		{"name": "Strongroom", "cost": {"stone": 16, "iron": 4}, "does": "Sturdier: 500 health (was 400)"},
		{"name": "Treasury", "cost": {"stone": 24, "iron": 8, "gold": 2}, "does": "Sturdier still: 600 health"}],
	"tent": [
		{"name": "Field tent", "cost": {"wood": 6, "hide": 2}, "does": "Sturdier; a cot and a chest"},
		{"name": "Pavilion", "cost": {"wood": 10, "hide": 4}, "does": "Sturdier still; a captain's tent"}],
	"archer_tower": [
		{"name": "Watchtower", "cost": {"wood": 14, "stone": 10}, "does": "Shoots 10% further"},
		{"name": "Bastion tower", "cost": {"stone": 20, "wood": 10, "iron": 4}, "does": "Shoots 20% further, 3 damage (was 2)"}],
	"wood_wall": [
		{"name": "Braced palisade", "cost": {"wood": 3}, "does": "125 health (was 100)"},
		{"name": "Banded palisade", "cost": {"wood": 3, "iron": 1}, "does": "150 health"}],
	"stone_wall": [
		{"name": "Coursed wall", "cost": {"stone": 3}, "does": "312 health (was 250)"},
		{"name": "Crenellated wall", "cost": {"stone": 4, "iron": 1}, "does": "375 health"}],
	"gate": [
		{"name": "Braced gate", "cost": {"wood": 4}, "does": "150 health (was 120)"},
		{"name": "Iron-bound gate", "cost": {"wood": 4, "iron": 2}, "does": "180 health"}],
	"oil_gate": [
		{"name": "Murder gate", "cost": {"stone": 4, "iron": 2}, "does": "Scalds for 5 (was 4)"},
		{"name": "Gatehouse", "cost": {"stone": 6, "iron": 3}, "does": "Scalds for 6"}],
	"torch_post": [
		{"name": "Lantern post", "cost": {"wood": 2, "iron": 1}, "does": "Lights 10% further"},
		{"name": "Iron brazier", "cost": {"stone": 2, "iron": 2}, "does": "Lights 20% further"}],
	"beacon": [
		{"name": "Signal beacon", "cost": {"stone": 6, "iron": 2}, "does": "Lights 10% further"},
		{"name": "Great beacon", "cost": {"stone": 10, "iron": 3}, "does": "Lights 20% further"}],
	"chest": [
		{"name": "Banded chest", "cost": {"wood": 4, "iron": 1}, "does": "Sturdier"},
		{"name": "Strongbox", "cost": {"wood": 4, "iron": 2}, "does": "Sturdier still"}],
	"field": [
		{"name": "Fenced field", "cost": {"wood": 4}, "does": "12 wheat a harvest (was 10)"},
		{"name": "Tended field", "cost": {"wood": 4, "stone": 2}, "does": "14 wheat a harvest"}],
	"dock": [
		{"name": "Jetty", "cost": {"wood": 8}, "does": "Sturdier; mooring posts"},
		{"name": "Wharf", "cost": {"wood": 10, "stone": 4}, "does": "Sturdier still; a crane and stores"}],
	"spike_trap": [
		{"name": "Iron spikes", "cost": {"iron": 1, "wood": 2}, "does": "Wounds for 6 (was 5)"},
		{"name": "Caltrop bed", "cost": {"iron": 2, "wood": 2}, "does": "Wounds for 7"}],
}

## The effects, through the building's existing numbers (level 1: as before).
const BEDS := {1: 2, 2: 3, 3: 4}               # cottage (main.gd HOUSE_BEDS)
const BARRACKS_ROOM := {1: 10, 2: 12, 3: 15}   # soldier.gd PER_BARRACKS
const FIELD_WHEAT := {1: 10, 2: 12, 3: 14}     # structure.gd FIELD_YIELD
const REACH := {1: 1.0, 2: 1.1, 3: 1.2}        # a tower's range, a post's light
const TOWER_HIT := {1: 2, 2: 2, 3: 3}
const TRAP_HIT := {1: 5, 2: 6, 3: 7}
const OIL_HIT := {1: 4, 2: 5, 3: 6}


static func has(kind: String) -> bool:
	return LEVELS.has(kind)


## The level `level` (2 or 3) of `kind`, or {}.
static func level(kind: String, lv: int) -> Dictionary:
	if not LEVELS.has(kind) or lv < 2 or lv > MAX_LEVEL:
		return {}
	return LEVELS[kind][lv - 2]


## Its name at `lv` ("" at level 1: its own name).
static func level_name(kind: String, lv: int) -> String:
	return str(level(kind, lv).get("name", ""))


static func cost(kind: String, lv: int) -> Dictionary:
	return level(kind, lv).get("cost", {})


## What all its upgrades up to `lv` cost together (for the refund).
static func spent(kind: String, lv: int) -> Dictionary:
	var out := {}
	for l in range(2, lv + 1):
		var c: Dictionary = cost(kind, l)
		for item in c:
			out[item] = int(out.get(item, 0)) + int(c[item])
	return out


static func hp_factor(lv: int) -> float:
	return float(HP_FACTOR.get(clampi(lv, 1, MAX_LEVEL), 1.0))


## A level read from a save: 1 to MAX_LEVEL (anything else: 1).
static func clean_level(v: Variant) -> int:
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		return 1
	var n := int(v)
	return n if n >= 1 and n <= MAX_LEVEL and float(n) == float(v) else 1
