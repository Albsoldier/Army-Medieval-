## Phase 5D.3 (GRAPHICS_PHASE_5D3_ENVIRONMENTAL_PROPS.md): where abandoned props
## and small ruins lie, decided tile by tile from the world, the same on every
## machine:
##
##  - Forest: abandoned carts, fallen timber, stone fragments, old campfires.
##  - Beside roads and trails (on the far side of the shoulder): old fences,
##    barrels and crates, debris.
##  - Rocky ground: broken walls, fragments, now and then a watch-post stump
##    or an arch.
##  - The shore: barrels and timber washed up, old stone fragments.
##  - Around the island's shrines (outside their own ground): fragments and
##    small wayside shrines, as if the place were older than it looks.
##  - Near the village: a well or two, fences, barrels.
##  - Old sites: a few spots on the island where a settlement once stood, with
##    foundations, walls, an arch, fragments and debris together.
##
## Not props (nothing to harvest, nothing that blocks, nothing saved), so they
## keep well away from roads, trails, village paths, buildings and the places
## to discover, the start, water, and the trees, rocks, bushes, roadside
## details, decorative rocks and plants already there. Nothing on the islets.
extends RefCounted

const KINDS := ["ep_cart", "ep_barrels", "ep_fence", "ep_timber", "ep_campfire", "ep_debris",
	"ep_well", "ru_wall", "ru_foundation", "ru_arch", "ru_shrine", "ru_watch", "ru_fragments"]
## Room each kind needs around it (tiles kept clear of everything above).
const ROOM := {"ep_cart": 2, "ep_barrels": 1, "ep_fence": 1, "ep_timber": 2, "ep_campfire": 1, "ep_debris": 1,
	"ep_well": 1, "ru_wall": 2, "ru_foundation": 3, "ru_arch": 2, "ru_shrine": 0, "ru_watch": 3, "ru_fragments": 1}
const SITE_BLOCK := 40       # tiles: the island is split into blocks; a few hold an old site
const SITE_RADIUS := 9.0

var _shrines: Array = []     # cells of the shrines (places to discover)
var _sites: Array = []       # Vector2i: centres of the old sites
var build_ms := 0.0


func build(world) -> void:
	var t0 := Time.get_ticks_usec()
	_shrines.clear()
	_sites.clear()
	for poi in world.pois:
		if poi["type"] == "shrine" and (world.islets.is_empty() or world.islet_at(poi["cell"]) < 0):
			_shrines.append(poi["cell"])
	# Old sites: one in a few blocks, on open land, away from places and roads.
	var n: int = world.SIZE / SITE_BLOCK
	for bz in n:
		for bx in n:
			if world._hash01(bx, bz, 180) > 0.2:
				continue
			var c := Vector2i(bx * SITE_BLOCK + int(world._hash01(bx, bz, 181) * SITE_BLOCK),
				bz * SITE_BLOCK + int(world._hash01(bx, bz, 182) * SITE_BLOCK))
			var t: int = world._sample(c.x, c.y)[0]  # straight from the noise: no chunk data built here
			if t != world.GRASS and t != world.ROCK and t != world.FOREST:
				continue
			if not world.islets.is_empty() and world.islet_at(c) >= 0:
				continue
			if Vector2(c).distance_to(Vector2(world.spawn_cell)) < 60.0 or _near_place(world, c, 22.0):
				continue
			_sites.append(c)
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0


## The old sites' centres (for the report and the shots).
func sites() -> Array:
	return _sites


## What lies on `cell`, or "".
## What lies on `cell`, or "".
## Phase 5D.5: remembered per tile while prop chunks are built (world.gd
## _scatter_memo): the other scatter systems ask about the same tiles again and
## again when they keep clear of each other.
func kind_at(world, cell: Vector2i) -> String:
	var memo: Dictionary = world._scatter_memo
	if world.env_polish:
		var key := Vector3i(cell.x, cell.y, 4)
		if memo.has(key):
			return memo[key]
		var got := _kind_at_raw(world, cell)
		memo[key] = got
		return got
	return _kind_at_raw(world, cell)


func _kind_at_raw(world, cell: Vector2i) -> String:
	var h: float = world._hash01(cell.x, cell.y, 183)
	if h > 0.08:
		return ""  # most tiles: nothing (cheap early out)
	var t: int = world.terrain_at(cell)
	if t == world.DEEP or t == world.WATER:
		return ""
	if not world.islets.is_empty() and world.islet_at(cell) >= 0:
		return ""
	var pick: float = world._hash01(cell.x, cell.y, 184)
	var d_start := Vector2(cell).distance_to(Vector2(world.spawn_cell))
	var kind := ""
	# An old site nearby?
	var site_d := INF
	for s in _sites:
		site_d = minf(site_d, Vector2(cell).distance_to(Vector2(s)))
	var shrine_d := INF
	for s in _shrines:
		shrine_d = minf(shrine_d, Vector2(cell).distance_to(Vector2(s)))
	var shoulder := Vector2(INF, 0)
	if world.roadside != null and world.roadside.shoulder.has(cell):
		shoulder = world.roadside.shoulder[cell]
	if site_d < SITE_RADIUS:
		if h < 0.07:
			kind = "ru_foundation" if pick < 0.18 else ("ru_wall" if pick < 0.42 else ("ru_fragments" if pick < 0.68 else ("ru_arch" if pick < 0.76 else ("ep_debris" if pick < 0.9 else "ep_barrels"))))
	elif shrine_d > 4.5 and shrine_d < 9.0:
		if h < 0.05:
			kind = "ru_fragments" if pick < 0.5 else "ru_shrine"
	elif d_start > 16.0 and d_start < 42.0:
		if h < 0.02:
			kind = "ep_well" if pick < 0.22 else ("ep_fence" if pick < 0.62 else "ep_barrels")
	elif shoulder.x > 2.2 and shoulder.x < 3.0:
		pass  # beside the way: decided below, on the shoulder's outer edge only
	elif t == world.FOREST:
		if h < 0.018:
			kind = "ep_timber" if pick < 0.35 else ("ru_fragments" if pick < 0.6 else ("ep_cart" if pick < 0.8 else "ep_campfire"))
	elif t == world.ROCK:
		if h < 0.03:
			kind = "ru_wall" if pick < 0.4 else ("ru_fragments" if pick < 0.8 else ("ru_watch" if pick < 0.9 else "ru_arch"))
	elif t == world.SAND and _water_within(world, cell, 4):
		if h < 0.012:
			kind = "ep_barrels" if pick < 0.4 else ("ep_timber" if pick < 0.75 else "ru_fragments")
	elif t == world.GRASS:
		if h < 0.005:
			kind = "ru_fragments" if pick < 0.5 else ("ep_campfire" if pick < 0.75 else "ep_debris")
	# Beside roads and trails: just beyond the shoulder (it is kept clear).
	if kind == "" and shoulder.x == INF and _beside_way(world, cell) and h < 0.03:
		kind = "ep_fence" if pick < 0.45 else ("ep_barrels" if pick < 0.7 else "ep_debris")
	if kind == "" or not _clear(world, cell, int(ROOM[kind])):
		return ""
	return kind


## Just beyond a road's or trail's shoulder (3 tiles from it).
func _beside_way(world, cell: Vector2i) -> bool:
	if world.roadside == null:
		return false
	for o in [Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3)]:
		if world.roadside.shoulder.has(cell + o):
			return true
	return false


func _near_place(world, cell: Vector2i, r: float) -> bool:
	for poi in world.pois:
		if Vector2(cell).distance_to(Vector2(poi["cell"])) < r:
			return true
	return false


func _water_within(world, cell: Vector2i, r: int) -> bool:
	for o in [Vector2i(r, 0), Vector2i(-r, 0), Vector2i(0, r), Vector2i(0, -r)]:
		if not world.is_land(cell + o):
			return true
	return false


## Nothing in the way within `room` tiles (and one more for routes and
## buildings): see the notes at the top.
func _clear(world, cell: Vector2i, room: int) -> bool:
	if Vector2(cell).distance_to(Vector2(world.spawn_cell)) < 14.0:
		return false
	var r := room + 1
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c: Vector2i = cell + Vector2i(dx, dz)
			if world.road_at(c) > 0.0 or world.path_at(c) > 0.0 or world.structures.has(c) or world._poi_cells.has(c):
				return false
			if world.roadside != null and absi(dx) <= 2 and absi(dz) <= 2 and world.roadside.shoulder.has(c):
				return false  # two clear tiles beyond the shoulder
			if absi(dx) <= room and absi(dz) <= room and not world.is_land(c):
				return false
			if absi(dx) + absi(dz) <= 1:
				# On it or right beside it: no tree, rock or bush, no decorative rock.
				if world.prop_type(c) != "":
					return false
				if world.rock_scatter != null and world.rock_scatter.kind_at(world, c) != "":
					return false
	if world.ground_veg != null and not world.ground_veg.at(world, cell).is_empty():
		return false
	if world.roadside != null and world.roadside.kind_at(world, cell) != "":
		return false
	return true
