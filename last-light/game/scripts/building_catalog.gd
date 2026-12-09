## Phase 14A (GRAPHICS_PHASE_14A_ADVANCED_BUILDING_SYSTEM.md): what kind of
## building each one is, and how it's placed. Pure data and rules, no nodes.
##
## The buildings themselves (name, cost, health, what they block, their
## description) stay where they always were, in structure.gd TYPES: this file
## adds no second copy of them. It holds what sits around that data:
##   categories  the groups the build palette sorts the buildings into (8D's
##               groups, until now written in the palette itself), in palette
##               order, each on a page; the palette's pages and key order come
##               from here (structure.gd PAGES is checked against them)
##   facing      how a building turns: "free" (R turns it a quarter at a time;
##               it has a front: a door, a fire mouth, a workbench's tools),
##               "lines_up" (walls and gates follow their neighbours, as they
##               always have), "water" (a dock faces the water, as always), or
##               "fixed" (round or square from every side: posts, towers)
##   footprint   the tiles a building covers, from its own tile: one tile,
##               or (Phase 14B) the tiles a building you walk into stands on
##
## Ready for what comes next, without building any of it yet:
##   14B interior decorations  a category marked "inside" (placed within a
##                             building's tiles rather than on open ground)
##   14C settlement upgrades   "upgrades_to" on a type (the same tile, a
##                             better building); the card already shows a
##                             building's facts in one place
##   14D defensive structures  more types in "defences"; footprints larger
##                             than a tile (towers, gatehouses)
##   14E production buildings  more types in "workshops", using the station
##                             recipes as the workbench and forge do
## A new building needs a TYPES entry (structure.gd), a CATEGORY_OF entry here
## and, if it has a front, an entry in FREE_FACING; the palette, previews,
## markers, card and saves pick it up from these.
extends RefCounted

const Plans = preload("res://scripts/enterable_plans.gd")

## The palette's groups, in order, and the page each is on (Tab turns pages).
const CATEGORIES := [
	{"id": "walls", "name": "Walls", "page": 0},
	{"id": "camp", "name": "Camp", "page": 0},
	{"id": "army", "name": "Army", "page": 0},
	{"id": "workshops", "name": "Workshops", "page": 0},
	{"id": "treasure", "name": "Treasure", "page": 0},
	{"id": "defences", "name": "Defences", "page": 1},
	{"id": "village", "name": "Village", "page": 1},
]
const PAGE_NAMES := ["Walls & workshops", "Defences & village"]

## Each building's category (every TYPES entry is in exactly one).
const CATEGORY_OF := {
	"wood_wall": "walls", "stone_wall": "walls", "gate": "walls",
	"torch_post": "camp", "chest": "camp", "tent": "camp",
	"barracks": "army",
	"workbench": "workshops", "forge": "workshops", "smokehouse": "workshops", "dock": "workshops",
	"vault": "treasure",
	"archer_tower": "defences", "spike_trap": "defences", "oil_gate": "defences",
	"field": "village", "house": "village", "beacon": "village",   # (the beacon lights the village; last on its page, as its key always was)
}

## Buildings with a front, which R turns (a quarter turn at a time).
## (Phase 14B: the archer tower too, now it has a door.)
const FREE_FACING := ["chest", "tent", "barracks", "workbench", "forge", "smokehouse", "vault", "house", "field", "archer_tower"]
const LINES_UP := ["wood_wall", "stone_wall", "gate", "oil_gate"]   # (structure.gd LINES_UP)
const FACING_NAMES := ["south", "east", "north", "west"]   # quarter turns from the way a model faces (+z, south; a turn is +90 degrees about up)


static func category(kind: String) -> Dictionary:
	var id := str(CATEGORY_OF.get(kind, ""))
	for c in CATEGORIES:
		if c["id"] == id:
			return c
	return {}


static func category_name(kind: String) -> String:
	return str(category(kind).get("name", ""))


## How `kind` turns: "free", "lines_up", "water" or "fixed".
static func facing_mode(kind: String) -> String:
	if kind in FREE_FACING:
		return "free"
	if kind in LINES_UP:
		return "lines_up"
	if kind == "dock":
		return "water"
	return "fixed"


static func can_turn(kind: String) -> bool:
	return facing_mode(kind) == "free"


## A facing (quarter turns), kept within 0..3.
static func turn(facing: int, by: int) -> int:
	return posmod(facing + by, 4)


## The tiles `kind` covers when its own tile is `cell`, facing `facing`:
## one tile, or (Phase 14B) a building you walk into's tiles round it
## (enterable_plans.gd; `rooms` false: as before, one tile).
static func footprint(kind: String, cell: Vector2i, facing := 0, rooms := true) -> Array:
	if rooms and Plans.has(kind):
		return Plans.cells(kind, cell, facing)
	return [cell]


## The palette's pages: each page's buildings in `order` (structure.gd ORDER,
## so every building keeps its key), those whose category is on that page.
## `allowed` filters (the beacon is left out with ?unlockables=0). Categories
## run together on a page (the test checks it).
static func pages(order: Array, allowed := Callable()) -> Array:
	var out := []
	for p in PAGE_NAMES.size():
		var page := []
		for kind in order:
			if int(category(kind).get("page", -1)) == p and (not allowed.is_valid() or allowed.call(kind)):
				page.append(kind)
		out.append(page)
	return out


## What a building needs besides its cost, in words (the placement rules that
## main.gd's _build_problem() enforces; `caps`: how many of a kind are allowed).
static func requirements(kind: String, caps: Dictionary) -> Array:
	var out := []
	if kind == "dock":
		out.append("At the water's edge")
	if caps.has(kind):
		out.append("At most %d" % int(caps[kind]))
	return out
