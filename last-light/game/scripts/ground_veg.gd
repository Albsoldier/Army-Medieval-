## Phase 5D.2 (GRAPHICS_PHASE_5D2_FOREST_FLOOR.md): where low vegetation grows:
## ferns, moss and low leafy plants, wildflowers, small shrubs, fallen twigs
## and small stones; decided tile by tile from the world (terrain type, how
## many trees stand around, slope, water, the village), the same on every
## machine.
##
##  - Dense forest: ferns, moss and low plants, twigs, a few stones.
##  - Open woodland (forest edges, thin forest): flowers, shrubs, some ferns.
##  - Open grass: scattered wildflowers and a few shrubs.
##  - Rock ground: sparse moss and stones.
##  - The village: much less of everything.
##
## Not props: nothing to harvest or bump into, nothing saved. They never grow
## on or right beside a road, trail, village path or the worn middle of the
## roadside, a building, a place to discover, the start, water, a tree, rock
## or bush, a roadside detail or a decorative rock. world.gd draws them with
## the props. Some share the roadside details' and rocks' kinds (flowers,
## twigs, stones) and the picked bush's look (a small shrub), so they add no
## draw calls where those are already drawn; ferns and ground cover are new.
extends RefCounted

## What this decides, and the kinds it uses to draw them.
const NEW_KINDS := ["gv_fern", "gv_cover"]
const VILLAGE := 40.0          # tiles from the start: restrained vegetation
## Each kind's size (scale of its mesh).
const SIZES := {"gv_fern": Vector2(1.0, 1.6), "gv_cover": Vector2(0.9, 1.5), "rs_flowers": Vector2(1.2, 1.8),
	"rs_branch": Vector2(0.8, 1.2), "rk_stones": Vector2(0.6, 1.0), "rs_pebbles": Vector2(1.2, 1.8), "bush_empty": Vector2(0.45, 0.65)}


## [kind, scale] for what grows on `cell`, or [] for nothing.
## [kind, scale] for what grows on `cell`, or [].
## Phase 5D.5: remembered per tile while prop chunks are built (world.gd
## _scatter_memo): the other scatter systems ask about the same tiles again and
## again when they keep clear of each other.
func at(world, cell: Vector2i) -> Array:
	var memo: Dictionary = world._scatter_memo
	if world.env_polish:
		var key := Vector3i(cell.x, cell.y, 3)
		if memo.has(key):
			return memo[key]
		var got := _at_raw(world, cell)
		memo[key] = got
		return got
	return _at_raw(world, cell)


func _at_raw(world, cell: Vector2i) -> Array:
	var h: float = world._hash01(cell.x, cell.y, 170)
	if h > 0.24:
		return []  # most tiles: nothing (cheap early out)
	var t: int = world.terrain_at(cell)
	if t == world.DEEP or t == world.WATER:
		return []
	var group: float = world._hash01(cell.x / 4, cell.y / 4, 171)
	var density := 0.35 + 1.3 * group  # patches, not an even spread
	var d_start := Vector2(cell).distance_to(Vector2(world.spawn_cell))
	if d_start < 8.0:
		return []
	if d_start < VILLAGE:
		density *= 0.3
	h /= density
	var pick: float = world._hash01(cell.x, cell.y, 172)
	var kind := ""
	if t == world.FOREST:
		var trees := _trees_around(world, cell)
		if trees >= 6:
			# Dense forest.
			if h < 0.22:
				kind = "gv_fern" if pick < 0.42 else ("gv_cover" if pick < 0.8 else ("rs_branch" if pick < 0.92 else ("rs_flowers" if pick < 0.96 else "stones")))
		elif h < 0.07:
			# Open woodland.
			kind = "rs_flowers" if pick < 0.3 else ("bush_empty" if pick < 0.45 else ("gv_fern" if pick < 0.65 else ("gv_cover" if pick < 0.9 else "rs_branch")))
	elif t == world.GRASS:
		var trees := _trees_around(world, cell)
		if trees >= 2 and h < 0.05:
			# Grass at the edge of the trees: open woodland too.
			kind = "rs_flowers" if pick < 0.4 else ("bush_empty" if pick < 0.55 else ("gv_fern" if pick < 0.7 else "gv_cover"))
		elif h < 0.018:
			kind = "rs_flowers" if pick < 0.6 else ("bush_empty" if pick < 0.82 else "gv_cover")
	elif t == world.ROCK:
		if h < 0.012:
			kind = "gv_cover" if pick < 0.6 else "stones"
	elif t == world.SAND:
		if h < 0.003:
			kind = "bush_empty"
	if kind == "":
		return []
	if kind == "stones":
		kind = "rk_stones" if world.rock_meshes != null else "rs_pebbles"
	if not _clear(world, cell):
		return []
	var size: Vector2 = SIZES[kind]
	return [kind, lerpf(size.x, size.y, world._hash01(cell.x, cell.y, 173))]


func _trees_around(world, cell: Vector2i) -> int:
	var n := 0
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			if world.prop_type(cell + Vector2i(dx, dz)) == "tree":
				n += 1
	return n


## Nothing in the way here: see the notes at the top.
func _clear(world, cell: Vector2i) -> bool:
	if world.prop_type(cell) != "" or world._poi_cells.has(cell):
		return false
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var c: Vector2i = cell + Vector2i(dx, dz)
			if world.road_at(c) > 0.0 or world.path_at(c) > 0.15 or world.structures.has(c) or not world.is_land(c):
				return false
	if world.roadside != null:
		if world.roadside.shoulder.has(cell) and (world.roadside.shoulder[cell] as Vector2).x < 1.0:
			return false  # keep the edge of the way clear
		if world.roadside.kind_at(world, cell) != "":
			return false
	if world.rock_scatter != null and world.rock_scatter.kind_at(world, cell) != "":
		return false
	return true
