## Phase 5D.1 (GRAPHICS_PHASE_5D1_ROCKS_CLIFFS.md): where the decorative rocks
## lie, worked out tile by tile from the world as it is (terrain type, the
## slope of the ground, water, the forest), the same on every machine.
##
##  - Layered outcrops and large formations on rock ground and steep slopes.
##  - Boulders scattered sparsely over open ground, mossy in the forest.
##  - Small stones on exposed ground, rock ground and along the shore.
##
## They are not props: nothing to harvest, nothing to bump into (they don't
## block walking, so they are kept where they don't stand in anyone's way),
## nothing saved. They never lie on or near a road, trail, village path,
## building, place to discover, the start, water, a tree, rock or bush, or a
## roadside detail. world.gd draws them with the props (one MultiMesh per kind
## per prop chunk, one shared material).
extends RefCounted

const KINDS := ["rk_stones", "rk_stone", "rk_boulder_a", "rk_boulder_b", "rk_formation", "rk_outcrop", "rk_outcrop_b"]
## Kinds that need room around them (big ones), and how much (tiles).
const ROOM := {"rk_formation": 2, "rk_outcrop": 2, "rk_outcrop_b": 2, "rk_boulder_a": 1, "rk_boulder_b": 1}
## Small kinds: drawn only near the camera.
const SMALL := ["rk_stones", "rk_stone"]


## What decorative rock lies on `cell`, or "".
## What decorative rock lies on `cell`, or "".
## Phase 5D.5: remembered per tile while prop chunks are built (world.gd
## _scatter_memo): the other scatter systems ask about the same tiles again and
## again when they keep clear of each other.
func kind_at(world, cell: Vector2i) -> String:
	var memo: Dictionary = world._scatter_memo
	if world.env_polish:
		var key := Vector3i(cell.x, cell.y, 2)
		if memo.has(key):
			return memo[key]
		var got := _kind_at_raw(world, cell)
		memo[key] = got
		return got
	return _kind_at_raw(world, cell)


func _kind_at_raw(world, cell: Vector2i) -> String:
	var t: int = world.terrain_at(cell)
	if t == world.DEEP or t == world.WATER:
		return ""
	var h: float = world._hash01(cell.x, cell.y, 150)
	if h > 0.08:
		return ""  # most tiles: nothing (cheap early out)
	var slope := _slope(world, cell)
	var group: float = world._hash01(cell.x / 5, cell.y / 5, 151)
	var near_water := _water_within(world, cell, 3)
	var kind := ""
	if t == world.ROCK or slope > 0.3:
		# Rock ground and steep slopes: outcrops and formations, stones between.
		if h < 0.022 + slope * 0.03:
			kind = "rk_outcrop" if world._hash01(cell.x, cell.y, 152) < 0.5 else "rk_outcrop_b"
		elif h < 0.042:
			kind = "rk_formation"
		elif h < 0.07:
			kind = "rk_stones" if world._hash01(cell.x, cell.y, 153) < 0.6 else "rk_stone"
	elif near_water and (t == world.SAND or t == world.GRASS):
		# The shore: small stones, now and then a boulder.
		if h < 0.03 * (0.4 + group):
			kind = "rk_stones"
		elif h < 0.036:
			kind = "rk_boulder_a"
	elif t == world.FOREST:
		# The forest: a few mossy boulders.
		if h < 0.006 * (0.3 + group * 1.4):
			kind = "rk_boulder_b" if world._hash01(cell.x, cell.y, 154) < 0.6 else "rk_boulder_a"
	elif t == world.GRASS or t == world.SAND:
		# Open ground: sparse boulders, a few stones.
		var g2 := group * group
		if h < 0.0025 * (0.2 + g2 * 2.5):
			kind = "rk_boulder_a" if world._hash01(cell.x, cell.y, 155) < 0.5 else "rk_boulder_b"
		elif h < 0.012 * (0.2 + g2 * 2.0):
			kind = "rk_stones" if world._hash01(cell.x, cell.y, 156) < 0.7 else "rk_stone"
	if kind == "" or not _clear(world, cell, int(ROOM.get(kind, 0))):
		return ""
	return kind


## The moss and lichen on a rock (instance data): mossy in forest and on
## shaded slopes, lichen on open ground.
func weathering(world, cell: Vector2i) -> Vector2:
	var t: int = world.terrain_at(cell)
	var forest := 0
	for o in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
		if world.terrain_at(cell + o) == world.FOREST:
			forest += 1
	var moss := 0.15 + 0.2 * forest
	if t == world.FOREST:
		moss = 0.75
	if t == world.SAND or t == world.ROCK:
		moss *= 0.35
	var lichen := 0.7 if t == world.GRASS or t == world.ROCK else 0.3
	return Vector2(clampf(moss, 0.0, 0.85), lichen)


## The height change across a tile (metres), from the terrain's own corners.
func _slope(world, cell: Vector2i) -> float:
	var h0: float = world._corner_height(cell.x, cell.y)
	var a: float = absf(world._corner_height(cell.x + 1, cell.y) - h0)
	var b: float = absf(world._corner_height(cell.x, cell.y + 1) - h0)
	var c: float = absf(world._corner_height(cell.x + 1, cell.y + 1) - h0)
	return maxf(a, maxf(b, c))


func _water_within(world, cell: Vector2i, r: int) -> bool:
	for o in [Vector2i(r, 0), Vector2i(-r, 0), Vector2i(0, r), Vector2i(0, -r), Vector2i(1, 1), Vector2i(-1, -1)]:
		if not world.is_land(cell + o):
			return true
	return false


## Nothing in the way within `room` tiles: no road, path, building, place,
## the start, prop, roadside detail or water.
func _clear(world, cell: Vector2i, room: int) -> bool:
	if Vector2(cell).distance_to(Vector2(world.spawn_cell)) < 14.0:
		return false
	var r := room + 1
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c: Vector2i = cell + Vector2i(dx, dz)
			if world.road_at(c) > 0.0 or world.path_at(c) > 0.0 or world.structures.has(c) or world._poi_cells.has(c):
				return false
			if world.roadside != null and world.roadside.shoulder.has(c):
				return false
			if absi(dx) <= room and absi(dz) <= room and not world.is_land(c):
				return false
			if absi(dx) + absi(dz) <= mini(room, 1) and world.prop_type(c) != "":
				return false  # no tree, rock or bush on it or right beside it
	return true
