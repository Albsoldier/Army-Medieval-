## Phase 5C.1 (GRAPHICS_PHASE_5C1_ROADS_PATHS.md): the island's dirt roads and
## walking trails.
##
## Worked out from the world itself, the same way on every machine (only the
## island's seed goes in): the start, where the village grows, is joined to
## every place to discover by the shortest network linking them all (a minimum
## spanning tree). Each link is routed over the ground on a 4 m grid, keeping
## to easy going: open grass and sand, around steep slopes and rock, through
## forest when it must, wading shallow water where there is no way round
## (fords), never across deep water. Later routes are drawn to roads already
## laid, so they merge into a network.
##
## A link that many places' traffic to the start runs along becomes a dirt
## road (3.2 m wide, with wheel ruts); the rest are walking trails (1.4 m),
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
const TRAIL_HALF := 0.7         # half width of a walking trail
const ROAD_TRAFFIC := 3         # places whose way to the start runs along a link, for it to be a road

var mask: Image
## The routes, for the report and tests: [{"points": PackedVector2Array (tiles), "road": bool, "traffic": int}].
var routes: Array = []
var build_ms := 0.0

var _world
var _n := 0
var _cost := PackedFloat32Array()   # per grid cell: cost to cross, INF = impassable
var _comp := PackedInt32Array()     # per grid cell: which piece of land (-1 = deep water)
var _used := PackedByteArray()      # per grid cell: a road already runs here


func build(world) -> void:
	var t0 := Time.get_ticks_usec()
	_world = world
	_n = world.SIZE / STEP
	_grid()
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
	for i in order:
		var a: Vector2i = nodes[links[i][0]]
		var b: Vector2i = nodes[links[i][1]]
		var cells := _route(_grid_of(a), _grid_of(b))
		if cells.is_empty():
			continue
		for c in cells:
			_used[c.y * _n + c.x] = 1
		var pts := PackedVector2Array()
		pts.append(Vector2(a) + Vector2(0.5, 0.5))
		for k in range(1, cells.size() - 1):
			pts.append(Vector2(cells[k] * STEP) + Vector2(STEP, STEP) * 0.5)
		pts.append(Vector2(b) + Vector2(0.5, 0.5))
		routes.append({"points": _smooth(pts), "road": traffic[i] >= ROAD_TRAFFIC, "traffic": traffic[i]})
	_rasterize()
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0


## The routing grid: what each 4 m cell costs to cross, and the pieces of land.
func _grid() -> void:
	_cost.resize(_n * _n)
	var heights := PackedFloat32Array()
	heights.resize(_n * _n)
	for gz in _n:
		for gx in _n:
			var x := gx * STEP + STEP / 2
			var z := gz * STEP + STEP / 2
			var s: Array = _world._sample(x, z)
			var t: int = s[0]
			heights[gz * _n + gx] = _world._height_for(t, s[1])
			var c := 1.0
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
			_cost[gz * _n + gx] = c
	# Steep ground is hard going: add the height change to the neighbours.
	for gz in _n:
		for gx in _n:
			var i := gz * _n + gx
			if _cost[i] == INF:
				continue
			var h := heights[i]
			var steep := 0.0
			if gx + 1 < _n:
				steep = maxf(steep, absf(heights[i + 1] - h))
			if gz + 1 < _n:
				steep = maxf(steep, absf(heights[i + _n] - h))
			_cost[i] += steep * 2.5
	# Pieces of land (shallow water counts: fords), so nothing is routed between
	# them (an islet can't be reached by road).
	_comp.resize(_n * _n)
	_comp.fill(-1)
	var label := 0
	for i in _n * _n:
		if _comp[i] != -1 or _cost[i] == INF:
			continue
		var todo := [i]
		_comp[i] = label
		while not todo.is_empty():
			var j: int = todo.pop_back()
			var jx := j % _n
			var jz := j / _n
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = jx + d.x
				var nz: int = jz + d.y
				if nx < 0 or nz < 0 or nx >= _n or nz >= _n:
					continue
				var k := nz * _n + nx
				if _comp[k] == -1 and _cost[k] != INF:
					_comp[k] = label
					todo.append(k)
		label += 1


func _grid_of(cell: Vector2i) -> Vector2i:
	return Vector2i(clampi(cell.x / STEP, 0, _n - 1), clampi(cell.y / STEP, 0, _n - 1))


## The links of the shortest network joining the places on the same piece of
## land as each other (Prim's minimum spanning tree, straight-line distances).
func _tree(nodes: Array) -> Array:
	var links := []
	var comp := []
	for c in nodes:
		var g := _grid_of(c)
		comp.append(_comp[g.y * _n + g.x])
	var done := {}
	for start in nodes.size():
		if done.has(start) or comp[start] == -1:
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
## where a road already runs are cheaper, so routes share them.
func _route(a: Vector2i, b: Vector2i) -> Array:
	var ia := a.y * _n + a.x
	var ib := b.y * _n + b.x
	if _comp[ia] == -1 or _comp[ia] != _comp[ib]:
		return []
	var g := {ia: 0.0}
	var from := {}
	var heap := [[_h(a, b), ia]]
	var closed := {}
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var i: int = top[1]
		if i == ib:
			break
		if closed.has(i):
			continue
		closed[i] = true
		var ix := i % _n
		var iz := i / _n
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				if dx == 0 and dz == 0:
					continue
				var nx := ix + dx
				var nz := iz + dz
				if nx < 0 or nz < 0 or nx >= _n or nz >= _n:
					continue
				var j := nz * _n + nx
				var c := _cost[j]
				if c == INF or closed.has(j):
					continue
				if _used[j]:
					c = minf(c, 1.0) * 0.45
				var ng: float = g[i] + c * (1.4142 if dx != 0 and dz != 0 else 1.0)
				if ng < g.get(j, INF):
					g[j] = ng
					from[j] = i
					_push(heap, [ng + _h(Vector2i(nx, nz), b), j])
	if not from.has(ib):
		return []
	var cells := []
	var i := ib
	while i != ia:
		cells.append(Vector2i(i % _n, i / _n))
		i = from[i]
	cells.append(a)
	cells.reverse()
	return cells


func _h(p: Vector2i, b: Vector2i) -> float:
	return Vector2(p).distance_to(Vector2(b)) * 0.45  # admissible: the cheapest step is a shared road


func _push(heap: Array, item: Array) -> void:
	heap.append(item)
	var k := heap.size() - 1
	while k > 0:
		var p := (k - 1) / 2
		if heap[p][0] <= heap[k][0]:
			break
		var tmp: Array = heap[p]
		heap[p] = heap[k]
		heap[k] = tmp
		k = p


func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var k := 0
	while true:
		var l := k * 2 + 1
		var r := l + 1
		var m := k
		if l < heap.size() and heap[l][0] < heap[m][0]:
			m = l
		if r < heap.size() and heap[r][0] < heap[m][0]:
			m = r
		if m == k:
			break
		var tmp: Array = heap[m]
		heap[m] = heap[k]
		heap[k] = tmp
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


## Draws every route into the mask.
func _rasterize() -> void:
	var size: int = _world.SIZE
	var r_buf := PackedFloat32Array()
	r_buf.resize(size * size)
	var g_buf := PackedFloat32Array()
	g_buf.resize(size * size)
	for route in routes:
		var pts: PackedVector2Array = route["points"]
		var road: bool = route["road"]
		var half := ROAD_HALF if road else TRAIL_HALF
		# A trail used by one place is faint; by more, more worn.
		var strength := 1.0 if road else clampf(0.6 + 0.15 * (int(route["traffic"]) - 1), 0.6, 0.9)
		var reach := half + 1.0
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
					var i := z * size + x
					var v := clampf((reach - d) / 1.0, 0.0, 1.0) * strength
					if v > r_buf[i]:
						r_buf[i] = v
					if road:
						var centre := clampf(1.0 - d / (half + 0.5), 0.0, 1.0)
						if centre > g_buf[i]:
							g_buf[i] = centre
	var bytes := PackedByteArray()
	bytes.resize(size * size * 2)
	for i in size * size:
		bytes[i * 2] = int(r_buf[i] * 255.0)
		bytes[i * 2 + 1] = int(g_buf[i] * 255.0)
	mask = Image.create_from_data(size, size, false, Image.FORMAT_RG8, bytes)


## How much road is on a tile (0-1), for keeping props and grass off it.
func at(cell: Vector2i) -> float:
	if mask == null or cell.x < 0 or cell.y < 0 or cell.x >= mask.get_width() or cell.y >= mask.get_height():
		return 0.0
	return mask.get_pixel(cell.x, cell.y).r
