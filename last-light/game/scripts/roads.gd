## Phase 5C.1 (GRAPHICS_PHASE_5C1_ROADS_PATHS.md): the island's dirt roads and
## walking trails.
##
## Worked out from the world itself, the same way on every machine (only the
## island's seed goes in): the start, where the village grows, is joined to
## every place to discover by the shortest network linking them all (a minimum
## spanning tree; places on islets are left out, there's no road over the
## sea). Each link is routed over the ground on a 4 m grid (A*), keeping
## to easy going: open grass and sand, around steep slopes and rock, through
## forest when it must, wading shallow water where there is no way round
## (fords), never across deep water. Later routes are drawn to roads already
## laid, so they merge into a network.
##
## A link that many places' traffic to the start runs along becomes a dirt
## road (3.2 m wide, with wheel ruts); the rest are walking trails (under 1 m),
## fainter the less they are used.
##
## The result is `mask`: an image of the island at one pixel per tile.
##   R: how much road or trail is there (0-1; a trail's strength also says how
##      worn it is),
##   G: on dirt roads only, how near the middle of the road (1 = centre,
##      falling to 0 at the edge; the terrain shader puts the ruts by it).
## The terrain shader draws the roads from it; world.gd keeps trees, rocks,
## bushes and grass off them. Nothing else in the game uses it: roads change
## no heights, no collision, no walking speed.
extends RefCounted

const STEP := 4                 # tiles per routing grid cell
const ROAD_HALF := 1.6          # half width of a dirt road, in tiles (metres)
const TRAIL_HALF := 0.35        # half width of a walking trail
const ROAD_TRAFFIC := 3         # places whose way to the start runs along a link, for it to be a road

var mask: Image
## The routes, for the report and tests: [{"points": PackedVector2Array (tiles), "road": bool, "traffic": int}].
var routes: Array = []
## Phase 5C.2 (GRAPHICS_PHASE_5C2_ROAD_SURFACES.md): where the roads are paved
## with cobblestones, as Vector3(x, z, radius) in tiles: the roads around the
## start (where the village grows), junctions where a road joins the network,
## and where a road reaches a ruin, a lighthouse or a shrine. Chosen from the
## routes as they are laid; it changes nothing about them.
var paved: Array = []
const MAX_PAVED := 16
const PAVED_PLACES := ["ruins", "lighthouse", "shrine"]
var build_ms := 0.0

var _world
var _n := 0
var _cost := PackedFloat32Array()   # per grid cell: cost to cross, INF = impassable, -1 = not worked out yet
var _height := PackedFloat32Array() # per grid cell: ground height, NAN = not worked out yet
var _type := PackedByteArray()      # per grid cell: terrain type, once worked out
const MAX_SEARCH := 30000           # grid cells a route may search before giving up
var _used := PackedByteArray()      # per grid cell: a road already runs here
# A* working arrays, reused for every link.
var _g := PackedFloat32Array()
var _from := PackedInt32Array()
var _closed := PackedByteArray()
var _heap_f := PackedFloat32Array()
var _heap_i := PackedInt32Array()


func build(world) -> void:
	var t0 := Time.get_ticks_usec()
	_world = world
	_n = world.SIZE / STEP
	_prepare()
	var nodes: Array = [world.spawn_cell]
	for poi in world.pois:
		nodes.append(poi["cell"])
	var links := _tree(nodes)
	# Traffic: how many places' way to the start (node 0) runs along each link.
	var traffic := _traffic(nodes.size(), links)
	# Busiest links first, so trails join roads that are already there.
	var order := range(links.size())
	order.sort_custom(func(a, b): return traffic[a] > traffic[b])
	_used.resize(_n * _n)
	var junctions := []
	paved.clear()
	_add_paved(Vector2(world.spawn_cell) + Vector2(0.5, 0.5), 24.0)
	for i in order:
		var a: Vector2i = nodes[links[i][0]]
		var b: Vector2i = nodes[links[i][1]]
		var cells := _route(_grid_of(a), _grid_of(b))
		if cells.is_empty():
			continue
		# Where a road meets the network already laid (it joins or leaves it):
		# a junction, a candidate for cobbles.
		if traffic[i] >= ROAD_TRAFFIC:
			for k in range(1, cells.size()):
				var on: int = _used[cells[k].y * _n + cells[k].x]
				var was: int = _used[cells[k - 1].y * _n + cells[k - 1].x]
				if on != was:
					var j: Vector2i = cells[k] if on else cells[k - 1]
					junctions.append(Vector2(j * STEP) + Vector2(STEP, STEP) * 0.5)
			for e in [links[i][0], links[i][1]]:
				if e > 0 and str(world.pois[e - 1]["type"]) in PAVED_PLACES:
					_add_paved(Vector2(nodes[e]) + Vector2(0.5, 0.5), 8.0)
		for c in cells:
			_used[c.y * _n + c.x] = 1
		var pts := PackedVector2Array()
		pts.append(Vector2(a) + Vector2(0.5, 0.5))
		for k in range(1, cells.size() - 1):
			pts.append(Vector2(cells[k] * STEP) + Vector2(STEP, STEP) * 0.5)
		pts.append(Vector2(b) + Vector2(0.5, 0.5))
		routes.append({"points": _smooth(pts), "road": traffic[i] >= ROAD_TRAFFIC, "traffic": traffic[i]})
	for j in junctions:
		_add_paved(j, 9.0)
	_rasterize()
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0


## Adds a paved spot, unless one is already close by (or there are enough).
func _add_paved(at: Vector2, radius: float) -> void:
	for q in paved:
		if Vector2(q.x, q.y).distance_to(at) < q.z + radius * 0.6:
			return
	if paved.size() >= MAX_PAVED:
		return
	paved.append(Vector3(at.x, at.y, radius))


## The routing grid: what each 4 m cell costs to cross. Worked out only for
## the cells the routes search (from the same noise as the terrain itself).
func _prepare() -> void:
	_cost.resize(_n * _n)
	_cost.fill(-1.0)
	_height.resize(_n * _n)
	_height.fill(NAN)
	_type.resize(_n * _n)


func _sample_cell(i: int) -> void:
	var s: Array = _world._sample((i % _n) * STEP + STEP / 2, (i / _n) * STEP + STEP / 2)
	_type[i] = s[0]
	_height[i] = _world._height_for(s[0], s[1])


func _height_of(i: int) -> float:
	if is_nan(_height[i]):
		_sample_cell(i)
	return _height[i]


## What crossing a grid cell costs: easy on grass, more on sand, forest and
## rock, a lot to wade shallow water; deep water can't be crossed. Steep
## ground costs more (the height change to the next cells).
func _cell_cost(i: int) -> float:
	var c: float = _cost[i]
	if c >= 0.0:
		return c
	var h := _height_of(i)
	var t: int = _type[i]
	c = 1.0
	if t == _world.DEEP:
		c = INF
	elif t == _world.WATER:
		c = 14.0   # a ford: only where there is no way round
	elif t == _world.SAND:
		c = 1.3
	elif t == _world.FOREST:
		c = 2.2
	elif t == _world.ROCK:
		c = 9.0
	if c != INF:
		var gx := i % _n
		var gz := i / _n
		var steep := 0.0
		if gx + 1 < _n:
			steep = maxf(steep, absf(_height_of(i + 1) - h))
		if gz + 1 < _n:
			steep = maxf(steep, absf(_height_of(i + _n) - h))
		c += steep * 2.5
	_cost[i] = c
	return c


## Which piece of land a place is on: the main island (-1) or an islet
## (its number). Places on different pieces aren't joined by road.
func _piece(cell: Vector2i) -> int:
	return _world.islet_at(cell) if not _world.islets.is_empty() else -1


func _grid_of(cell: Vector2i) -> Vector2i:
	return Vector2i(clampi(cell.x / STEP, 0, _n - 1), clampi(cell.y / STEP, 0, _n - 1))


## The links of the shortest network joining the places on the same piece of
## land as each other (Prim's minimum spanning tree, straight-line distances).
func _tree(nodes: Array) -> Array:
	var links := []
	var comp := []
	for c in nodes:
		comp.append(_piece(c))
	var done := {}
	for start in nodes.size():
		if done.has(start):
			continue
		done[start] = true
		var inside := [start]
		while true:
			var best := INF
			var pick := Vector2i(-1, -1)
			for a in inside:
				for b in nodes.size():
					if done.has(b) or comp[b] != comp[a]:
						continue
					var d: float = Vector2(nodes[a]).distance_to(Vector2(nodes[b]))
					if d < best:
						best = d
						pick = Vector2i(a, b)
			if pick.x < 0:
				break
			done[pick.y] = true
			inside.append(pick.y)
			links.append([pick.x, pick.y])
	return links


## For each link, how many places' way to node 0 (the start) runs along it.
func _traffic(count: int, links: Array) -> Array:
	var adj := []
	for i in count:
		adj.append([])
	for li in links.size():
		adj[links[li][0]].append([links[li][1], li])
		adj[links[li][1]].append([links[li][0], li])
	var traffic := []
	traffic.resize(links.size())
	traffic.fill(1)
	# Count each subtree below the start: a link carries everyone beyond it.
	var parent := {0: [-1, -1]}
	var order := [0]
	var k := 0
	while k < order.size():
		var a: int = order[k]
		k += 1
		for e in adj[a]:
			if not parent.has(e[0]):
				parent[e[0]] = [a, e[1]]
				order.append(e[0])
	var below := {}
	for i in range(order.size() - 1, -1, -1):
		var a: int = order[i]
		below[a] = below.get(a, 0) + 1
		var p: Array = parent[a]
		if p[0] >= 0:
			below[p[0]] = below.get(p[0], 0) + below[a]
			traffic[p[1]] = below[a]
	return traffic


## The cheapest way from grid cell a to b (A*; diagonal steps allowed). Cells
## where a road already runs are cheaper, so routes share them. Flat typed
## arrays and a typed binary heap: this runs for every link at world start.
func _route(a: Vector2i, b: Vector2i) -> Array:
	var ia := a.y * _n + a.x
	var ib := b.y * _n + b.x
	if _cell_cost(ia) == INF or _cell_cost(ib) == INF:
		return []
	var count := _n * _n
	if _g.size() != count:
		_g.resize(count)
		_from.resize(count)
		_closed.resize(count)
	_g.fill(INF)
	_closed.fill(0)
	_g[ia] = 0.0
	_from[ia] = -1
	_heap_f.clear()
	_heap_i.clear()
	_push(_h(a.x, a.y, b), ia)
	var found := false
	var searched := 0
	while _heap_i.size() > 0:
		var i := _pop()
		if i == ib:
			found = true
			break
		if _closed[i]:
			continue
		_closed[i] = 1
		searched += 1
		if searched > MAX_SEARCH:
			break  # no way there (cut off by deep water): give up on this link
		var ix := i % _n
		var iz := i / _n
		var gi: float = _g[i]
		for dz in range(-1, 2):
			var nz := iz + dz
			if nz < 0 or nz >= _n:
				continue
			for dx in range(-1, 2):
				var nx := ix + dx
				if (dx == 0 and dz == 0) or nx < 0 or nx >= _n:
					continue
				var j := nz * _n + nx
				if _closed[j]:
					continue
				var c: float = _cell_cost(j)
				if c == INF:
					continue
				if _used[j]:
					c = minf(c, 1.0) * 0.45
				var ng := gi + (c * 1.4142 if dx != 0 and dz != 0 else c)
				if ng < _g[j]:
					_g[j] = ng
					_from[j] = i
					_push(ng + _h(nx, nz, b), j)
	if not found:
		return []
	var cells := []
	var k := ib
	while k != -1:
		cells.append(Vector2i(k % _n, k / _n))
		k = _from[k]
	cells.reverse()
	return cells


func _h(x: int, z: int, b: Vector2i) -> float:
	var dx := float(x - b.x)
	var dz := float(z - b.y)
	return sqrt(dx * dx + dz * dz) * 0.9  # a little under the cost of open grass: quick, and close to the best way


func _push(f: float, i: int) -> void:
	_heap_f.append(f)
	_heap_i.append(i)
	var k := _heap_f.size() - 1
	while k > 0:
		var p := (k - 1) >> 1
		if _heap_f[p] <= _heap_f[k]:
			break
		var tf := _heap_f[p]
		_heap_f[p] = _heap_f[k]
		_heap_f[k] = tf
		var ti := _heap_i[p]
		_heap_i[p] = _heap_i[k]
		_heap_i[k] = ti
		k = p


func _pop() -> int:
	var top := _heap_i[0]
	var last := _heap_f.size() - 1
	_heap_f[0] = _heap_f[last]
	_heap_i[0] = _heap_i[last]
	_heap_f.resize(last)
	_heap_i.resize(last)
	var k := 0
	while true:
		var l := k * 2 + 1
		if l >= last:
			break
		var m := l
		if l + 1 < last and _heap_f[l + 1] < _heap_f[l]:
			m = l + 1
		if _heap_f[k] <= _heap_f[m]:
			break
		var tf := _heap_f[m]
		_heap_f[m] = _heap_f[k]
		_heap_f[k] = tf
		var ti := _heap_i[m]
		_heap_i[m] = _heap_i[k]
		_heap_i[k] = ti
		k = m
	return top


## Rounds off the grid's corners (Chaikin, twice) and adds a gentle wander, so
## a road bends like one rather than stepping along the grid.
func _smooth(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts
	for it in 3:
		var next := PackedVector2Array()
		next.append(out[0])
		for k in out.size() - 1:
			var p: Vector2 = out[k]
			var q: Vector2 = out[k + 1]
			next.append(p.lerp(q, 0.25))
			next.append(p.lerp(q, 0.75))
		next.append(out[out.size() - 1])
		out = next
	for k in range(1, out.size() - 1):
		var p: Vector2 = out[k]
		var wander := Vector2(_world._hash01(int(p.x * 0.25), int(p.y * 0.25), 61) - 0.5,
			_world._hash01(int(p.x * 0.25), int(p.y * 0.25), 62) - 0.5)
		out[k] = p + wander * 0.9
	return out


## Draws every route into the mask (straight into its bytes: R, G per tile).
func _rasterize() -> void:
	var size: int = _world.SIZE
	var bytes := PackedByteArray()
	bytes.resize(size * size * 2)
	for route in routes:
		var pts: PackedVector2Array = route["points"]
		var road: bool = route["road"]
		var half := ROAD_HALF if road else TRAIL_HALF
		var soft := 1.0 if road else 0.7
		# A trail used by one place is faint; by more, more worn.
		var strength := 1.0 if road else clampf(0.6 + 0.15 * (int(route["traffic"]) - 1), 0.6, 0.9)
		var reach := half + soft
		for k in pts.size() - 1:
			var p: Vector2 = pts[k]
			var q: Vector2 = pts[k + 1]
			var x0 := clampi(floori(minf(p.x, q.x) - reach), 0, size - 1)
			var x1 := clampi(ceili(maxf(p.x, q.x) + reach), 0, size - 1)
			var z0 := clampi(floori(minf(p.y, q.y) - reach), 0, size - 1)
			var z1 := clampi(ceili(maxf(p.y, q.y) + reach), 0, size - 1)
			var seg := q - p
			var len2 := maxf(seg.length_squared(), 1e-6)
			for z in range(z0, z1 + 1):
				for x in range(x0, x1 + 1):
					var c := Vector2(x + 0.5, z + 0.5)
					var tt := clampf((c - p).dot(seg) / len2, 0.0, 1.0)
					var d := c.distance_to(p + seg * tt)
					if d > reach:
						continue
					var i := (z * size + x) * 2
					var v := int(clampf((reach - d) / soft, 0.0, 1.0) * strength * 255.0)
					if v > bytes[i]:
						bytes[i] = v
					if road:
						var centre := int(clampf(1.0 - d / (half + 0.5), 0.0, 1.0) * 255.0)
						if centre > bytes[i + 1]:
							bytes[i + 1] = centre
	mask = Image.create_from_data(size, size, false, Image.FORMAT_RG8, bytes)


## The road from your base (GRAPHICS_BASE_ROAD_SHIP_HELM.md): the way from
## tile `a` to tile `b` over the ground, routed the way the island's roads
## were (the same costs, along roads already laid where it can), smoothed.
## Empty if there's no way.
func route_points(a: Vector2i, b: Vector2i) -> PackedVector2Array:
	var cells := _route(_grid_of(a), _grid_of(b))
	var pts := PackedVector2Array()
	if cells.is_empty():
		return pts
	pts.append(Vector2(a) + Vector2(0.5, 0.5))
	for k in range(1, cells.size() - 1):
		pts.append(Vector2(cells[k] * STEP) + Vector2(STEP, STEP) * 0.5)
	pts.append(Vector2(b) + Vector2(0.5, 0.5))
	return _smooth(pts)


## Draws a dirt road along `pts` into `bytes` (an RG8 mask `size` wide), as
## _rasterize draws the island's roads: R how much road, G near its middle.
static func draw_road(bytes: PackedByteArray, size: int, pts: PackedVector2Array) -> void:
	var half := ROAD_HALF
	var soft := 1.0
	var reach := half + soft
	for k in pts.size() - 1:
		var p: Vector2 = pts[k]
		var q: Vector2 = pts[k + 1]
		var x0 := clampi(floori(minf(p.x, q.x) - reach), 0, size - 1)
		var x1 := clampi(ceili(maxf(p.x, q.x) + reach), 0, size - 1)
		var z0 := clampi(floori(minf(p.y, q.y) - reach), 0, size - 1)
		var z1 := clampi(ceili(maxf(p.y, q.y) + reach), 0, size - 1)
		var seg := q - p
		var len2 := maxf(seg.length_squared(), 1e-6)
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1):
				var c := Vector2(x + 0.5, z + 0.5)
				var tt := clampf((c - p).dot(seg) / len2, 0.0, 1.0)
				var d := c.distance_to(p + seg * tt)
				if d > reach:
					continue
				var i := (z * size + x) * 2
				var v := int(clampf((reach - d) / soft, 0.0, 1.0) * 255.0)
				if v > bytes[i]:
					bytes[i] = v
				var centre := int(clampf(1.0 - d / (half + 0.5), 0.0, 1.0) * 255.0)
				if centre > bytes[i + 1]:
					bytes[i + 1] = centre


## How much road is on a tile (0-1), for keeping props and grass off it.
func at(cell: Vector2i) -> float:
	if mask == null or cell.x < 0 or cell.y < 0 or cell.x >= mask.get_width() or cell.y >= mask.get_height():
		return 0.0
	return mask.get_pixel(cell.x, cell.y).r
