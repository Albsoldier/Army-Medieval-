## Phase 5C.4 (GRAPHICS_PHASE_5C4_ROADSIDE_DETAILS.md): what lies along the
## roads and trails: stones and gravel, small rocks, flowers and low plants,
## fallen branches and logs in forest, wooden posts near the village, stone
## cairns marking trails, remnants of old stonework, and wooden signposts at
## junctions.
##
## Only the look, the same on every machine: worked out from the seed and the
## roads (roads.gd), nothing saved, no gameplay. They're not props: nothing to
## harvest or bump into, and they never stand on a road, a path, a building, a
## place to discover, a tree, rock or bush, or water. world.gd draws them with
## the props (one MultiMesh per kind per prop chunk, the props' materials).
##
## build() marks the band of ground beside every road and trail (the shoulder)
## and one spot per junction for a signpost. kind_at() then decides, tile by
## tile when its chunk is drawn, what (if anything) lies there: by the kind of
## ground and a hash of the tile, thinned and gathered by a hash of the
## surrounding block so they come in loose groups rather than evenly spaced.
extends RefCounted

## What can lie by a road (drawn by world.gd as prop kinds).
const KINDS := ["rs_pebbles", "rs_rock", "rs_flowers", "rs_branch", "rs_log", "rs_post", "rs_cairn",
	"rs_stonework", "rs_signpost"]
## Of those, the ones that are wood or stone (frost and snow in winter).
const SOLID := ["rs_pebbles", "rs_rock", "rs_branch", "rs_log", "rs_post", "rs_cairn", "rs_stonework", "rs_signpost"]
const BAND := 2.6               # how far beyond the edge of the way the shoulder reaches, in tiles
const VILLAGE := 55.0           # tiles from the start counted as "by the village" (posts)

## Shoulder tiles: Vector2i -> Vector2(distance beyond the edge of the way, 1 = beside a road / 0 = a trail).
var shoulder: Dictionary = {}
## Tiles with a signpost (one by each junction).
var signposts: Dictionary = {}
var build_ms := 0.0
var _spawn := Vector2i.ZERO


func build(world, roads) -> void:
	var t0 := Time.get_ticks_usec()
	_spawn = world.spawn_cell
	shoulder.clear()
	signposts.clear()
	for route in roads.routes:
		var pts: PackedVector2Array = route["points"]
		var road: bool = route["road"]
		var half: float = roads.ROAD_HALF if road else roads.TRAIL_HALF
		var reach := half + BAND
		for k in pts.size() - 1:
			var p: Vector2 = pts[k]
			var q: Vector2 = pts[k + 1]
			var seg := q - p
			var len2 := maxf(seg.length_squared(), 1e-6)
			for z in range(floori(minf(p.y, q.y) - reach), ceili(maxf(p.y, q.y) + reach) + 1):
				for x in range(floori(minf(p.x, q.x) - reach), ceili(maxf(p.x, q.x) + reach) + 1):
					var c := Vector2(x + 0.5, z + 0.5)
					var tt := clampf((c - p).dot(seg) / len2, 0.0, 1.0)
					var beyond := c.distance_to(p + seg * tt) - half
					if beyond > BAND:
						continue
					var cell := Vector2i(x, z)
					var old: Vector2 = shoulder.get(cell, Vector2(INF, 0))
					# The nearest way counts; a road beats a trail.
					if beyond < old.x or (road and old.y == 0.0 and beyond < old.x + 1.0):
						shoulder[cell] = Vector2(beyond, 1.0 if road else 0.0)
	# A signpost at each junction: the shoulder tile beside a road nearest the
	# junction, a little off the road.
	for q in roads.paved:
		if q.z < 8.5 or q.z > 20.0:
			continue  # only junctions (not the start or the places)
		var centre := Vector2(q.x, q.y)
		var best := Vector2i(-1, -1)
		var best_d := INF
		for z in range(int(q.y) - 6, int(q.y) + 7):
			for x in range(int(q.x) - 6, int(q.x) + 7):
				var cell := Vector2i(x, z)
				var s: Vector2 = shoulder.get(cell, Vector2(INF, 0))
				if s.y < 1.0 or s.x < 0.9 or s.x > 2.0:
					continue
				if not world.is_land(cell) or world.prop_type(cell) != "" or world._poi_cells.has(cell) \
						or world.road_at(cell) > 0.25:
					continue  # a clear spot beside the road
				var d := centre.distance_to(Vector2(cell) + Vector2(0.5, 0.5))
				if d < best_d:
					best_d = d
					best = cell
		if best.x >= 0:
			signposts[best] = true
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0


## What lies on `cell`, or "" (decided when its chunk is drawn).
## What lies on `cell`, or "".
## Phase 5D.5: remembered per tile while prop chunks are built (world.gd
## _scatter_memo): the other scatter systems ask about the same tiles again and
## again when they keep clear of each other.
func kind_at(world, cell: Vector2i) -> String:
	var memo: Dictionary = world._scatter_memo
	if world.env_polish:
		var key := Vector3i(cell.x, cell.y, 1)
		if memo.has(key):
			return memo[key]
		var got := _kind_at_raw(world, cell)
		memo[key] = got
		return got
	return _kind_at_raw(world, cell)


func _kind_at_raw(world, cell: Vector2i) -> String:
	if not shoulder.has(cell):
		return ""
	if not world.is_land(cell) or world.structures.has(cell) or world._poi_cells.has(cell) \
			or world.prop_type(cell) != "" or world.road_at(cell) > 0.25 or world.path_at(cell) > 0.3:
		return ""
	if signposts.has(cell):
		return "rs_signpost"
	for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if not world.is_land(cell + o):
			return ""  # not at the water's edge
	var s: Vector2 = shoulder[cell]
	var beyond := s.x
	var by_road := s.y > 0.5
	var t: int = world.terrain_at(cell)
	var h: float = world._hash01(cell.x, cell.y, 140)
	# Loose groups: a hash of the 6-tile block around says how much lies here.
	var group: float = world._hash01(cell.x / 6, cell.y / 6, 141)
	var density := 0.25 + 1.5 * group * group
	var near_village := Vector2(cell).distance_to(Vector2(_spawn)) < VILLAGE
	# Wooden posts along the roads by the village, set back from the edge.
	if by_road and near_village and beyond > 1.1 and beyond < 2.2 and world._hash01(cell.x, cell.y, 142) < 0.06:
		return "rs_post"
	# A cairn now and then beside a trail, to mark the way.
	if not by_road and beyond > 0.6 and beyond < 1.6 and world._hash01(cell.x, cell.y, 143) < 0.012:
		return "rs_cairn"
	# Old stonework: in a few stretches along the roads, away from the village.
	if by_road and not near_village and world._hash01(cell.x / 16, cell.y / 16, 144) < 0.1 \
			and beyond > 0.8 and world._hash01(cell.x, cell.y, 145) < 0.07:
		return "rs_stonework"
	h /= density
	if t == world.FOREST:
		if h < 0.05:
			return "rs_branch"
		if h < 0.062:
			return "rs_log"
		if h < 0.08:
			return "rs_pebbles"
		if h < 0.092 and beyond > 0.8:
			return "rs_flowers"
		return ""
	if h < 0.035:
		return "rs_pebbles"
	if h < 0.047 and beyond > 0.7:
		return "rs_rock"
	if t == world.GRASS and h < 0.09 and beyond > 0.5:
		return "rs_flowers"
	return ""
