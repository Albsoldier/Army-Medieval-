## Phase 5C.2 (GRAPHICS_PHASE_5C2_ROAD_SURFACES.md): worn footpaths between the
## buildings the player has placed, and from them to the nearest road.
##
## Worked out from what is built (world.structures) and the roads already
## there (roads.gd's mask), each time something is built or taken down: the
## buildings people walk to (cottages, workshops, the barracks, chests,
## fields...) are joined by the shortest network linking them all and the
## road network (a minimum spanning tree, the roads counting as one place).
## Each link is drawn as a gentle curve, its bend chosen from the two
## buildings it joins, so it is the same every time for the same buildings.
##
## Only the look: nothing is saved (a loaded game rebuilds the same paths from
## its buildings), nothing is added to the world, no props move. The paths go
## into a copy of the road mask (R channel, like a trail; G stays 0), which the
## terrain shader draws; grass clumps keep off them.
extends RefCounted

## What people walk to. Walls, gates, traps and torch posts don't get paths.
const DESTINATIONS := ["house", "tent", "barracks", "workbench", "forge", "smokehouse", "vault",
	"archer_tower", "chest", "field", "dock"]
const HALF := 0.55            # half width of a village path, in tiles
const SOFT := 0.6             # soft edge
const STRENGTH := 0.95        # how worn (a trail's mask strength)
const ROAD_SEARCH := 40       # tiles to look for a road to join
const MAX_LINK := 70.0        # tiles: buildings further apart than this aren't joined

## Phase 5C.4 (GRAPHICS_PHASE_5C4_ROADSIDE_DETAILS.md): also wear the ground
## around each building people walk to and around gates, and lead paths out
## to the gates. Off with ?roadside=0 (the 5C.2 paths).
var worn_ground := false
const WORN_RADIUS := 1.7     # tiles of worn ground around a building
const WORN_STRENGTH := 0.55  # fainter than a path

## The road from your base (GRAPHICS_BASE_ROAD_SHIP_HELM.md): a dirt road,
## as wide as the island's own roads and drawn the same way (ruts and all),
## from the edge of your base (the building nearest the island's roads, of
## those people walk to) to the nearest road, routed over the ground as the
## island's roads were (round steep slopes and rock, through forest only
## where it must, never across deep water). Your base's footpaths then join
## it. Only when the nearest road is further than BASE_ROAD_MIN tiles (closer,
## the footpaths reach it) and within BASE_ROAD_SEARCH. Like the paths it's
## only the look, worked out again when you build or take something down (the
## route kept while its two ends stay put), and not saved. Off with ?baseRoad=0.
static var base_road_on := true
const BASE_ROAD_MIN := 10
const BASE_ROAD_SEARCH := 220
var base_road: PackedVector2Array = PackedVector2Array()   # its points, in tiles (empty: none)
var _base_key := ""

## The links drawn: [[from: Vector2, to: Vector2]] in tiles.
var links: Array = []
var build_ms := 0.0


## The road mask with the village paths drawn in (a new image; `base` is kept).
func build(world, base: Image) -> Image:
	var t0 := Time.get_ticks_usec()
	links.clear()
	var spots: Array = []
	for cell in world.structures:
		var k := str(world.structures[cell])
		if k in DESTINATIONS or (worn_ground and k == "gate"):
			spots.append(cell)
	spots.sort()  # the same order every time for the same buildings
	var img: Image = base.duplicate()
	if spots.is_empty():
		base_road = PackedVector2Array()
		_base_key = ""
		build_ms = (Time.get_ticks_usec() - t0) / 1000.0
		return img
	# The road from your base, first: the footpaths then join it.
	if base_road_on and world.roads != null:
		_update_base_road(world, base, spots)
		if base_road.size() >= 2:
			var rb := img.get_data()
			world.roads.draw_road(rb, img.get_width(), base_road)
			img = Image.create_from_data(img.get_width(), img.get_height(), false, Image.FORMAT_RG8, rb)
			base = img
	else:
		base_road = PackedVector2Array()
	# The nearest road tile to each building (or none in reach).
	var road_pt := []
	for c in spots:
		road_pt.append(_nearest_road(base, c))
	# Prim: start from the roads (node -1), take the shortest link each time.
	var joined := {}
	var best_d := []
	var best_to := []
	for i in spots.size():
		var rd: Vector2i = road_pt[i]
		best_d.append(Vector2(spots[i]).distance_to(Vector2(rd)) if rd.x >= 0 else INF)
		best_to.append(-1)
	while joined.size() < spots.size():
		var pick := -1
		for i in spots.size():
			if not joined.has(i) and (pick < 0 or best_d[i] < best_d[pick]):
				pick = i
		joined[pick] = true
		if best_d[pick] <= MAX_LINK:
			var from := Vector2(spots[pick]) + Vector2(0.5, 0.5)
			var to: Vector2
			if best_to[pick] < 0:
				to = Vector2(road_pt[pick]) + Vector2(0.5, 0.5)
			else:
				to = Vector2(spots[best_to[pick]]) + Vector2(0.5, 0.5)
			links.append([from, to])
		for i in spots.size():
			if joined.has(i):
				continue
			var d := Vector2(spots[i]).distance_to(Vector2(spots[pick]))
			if d < best_d[i]:
				best_d[i] = d
				best_to[i] = pick
	var bytes := img.get_data()
	var size := img.get_width()
	for l in links:
		_draw_curve(bytes, size, l[0], l[1])
	if worn_ground:
		for c in spots:
			_draw_worn(bytes, size, Vector2(c) + Vector2(0.5, 0.5))
	img = Image.create_from_data(size, size, false, Image.FORMAT_RG8, bytes)
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	return img


## Finds the road from the base to the nearest road (kept while its ends stay put).
func _update_base_road(world, base: Image, spots: Array) -> void:
	# The base's middle: its buildings' average; the nearest road to it.
	var mid := Vector2.ZERO
	for c in spots:
		mid += Vector2(c)
	mid /= spots.size()
	var data := base.get_data()
	var size := base.get_width()
	var target := _nearest_road_in(data, size, Vector2i(mid.round()), BASE_ROAD_SEARCH)
	if target.x < 0:
		base_road = PackedVector2Array()
		_base_key = ""
		return
	# Starting beside the building nearest that road (the edge of the base).
	var start: Vector2i = spots[0]
	for c in spots:
		if Vector2(c).distance_to(Vector2(target)) < Vector2(start).distance_to(Vector2(target)):
			start = c
	if Vector2(start).distance_to(Vector2(target)) <= BASE_ROAD_MIN:
		base_road = PackedVector2Array()   # (close enough: the footpaths reach it)
		_base_key = ""
		return
	var key := "%s>%s" % [start, target]
	if key == _base_key:
		return
	_base_key = key
	base_road = world.roads.route_points(start, target)


## The nearest dirt-road tile to `c` within `reach` tiles (rings outward), or (-1, -1).
func _nearest_road_in(data: PackedByteArray, size: int, c: Vector2i, reach: int) -> Vector2i:
	for r in range(1, reach):
		var best := Vector2i(-1, -1)
		var best_d := INF
		for dz in range(-r, r + 1):
			var step := 1 if absi(dz) == r else 2 * r
			var dx := -r
			while dx <= r:
				var q := c + Vector2i(dx, dz)
				if q.x >= 0 and q.y >= 0 and q.x < size and q.y < size:
					var i := (q.y * size + q.x) * 2
					if data[i] > 178 and data[i + 1] > 76:
						var d := Vector2(dx, dz).length()
						if d < best_d:
							best_d = d
							best = q
				dx += step
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


## The nearest tile of road (not trail) within reach, or (-1, -1).
func _nearest_road(base: Image, c: Vector2i) -> Vector2i:
	var size := base.get_width()
	for r in range(1, ROAD_SEARCH):
		var best := Vector2i(-1, -1)
		var best_d := INF
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var q := c + Vector2i(dx, dz)
				if q.x < 0 or q.y < 0 or q.x >= size or q.y >= size:
					continue
				var px := base.get_pixel(q.x, q.y)
				if px.r > 0.7 and px.g > 0.3:
					var d := Vector2(dx, dz).length()
					if d < best_d:
						best_d = d
						best = q
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


## Worn, trodden ground around a building: a soft, ragged patch.
func _draw_worn(bytes: PackedByteArray, size: int, at: Vector2) -> void:
	var reach := WORN_RADIUS + 1.0
	for z in range(maxi(0, floori(at.y - reach)), mini(size, ceili(at.y + reach) + 1)):
		for x in range(maxi(0, floori(at.x - reach)), mini(size, ceili(at.x + reach) + 1)):
			var c := Vector2(x + 0.5, z + 0.5)
			var wobble := fposmod(sin(x * 12.9898 + z * 78.233) * 43758.5453, 1.0) * 0.8
			var d := c.distance_to(at) + wobble
			if d > reach:
				continue
			var i := (z * size + x) * 2
			var v := int(clampf((reach - d) / 1.2, 0.0, 1.0) * WORN_STRENGTH * 255.0)
			if v > bytes[i]:
				bytes[i] = v


## A gently curved path from a to b (a quadratic curve, bent to one side by an
## amount taken from the two ends), drawn into the mask's R channel.
func _draw_curve(bytes: PackedByteArray, size: int, a: Vector2, b: Vector2) -> void:
	var len := a.distance_to(b)
	if len < 0.5:
		return
	var side := Vector2(-(b - a).y, (b - a).x) / len
	var h := fposmod(sin(a.x * 12.9898 + a.y * 78.233 + b.x * 37.719 + b.y * 11.137) * 43758.5453, 1.0)
	var ctrl := (a + b) * 0.5 + side * len * (h - 0.5) * 0.35
	var steps := maxi(4, int(len / 1.5))
	var prev := a
	var reach := HALF + SOFT
	for s in range(1, steps + 1):
		var t := float(s) / steps
		var q := a.lerp(ctrl, t).lerp(ctrl.lerp(b, t), t)
		var seg := q - prev
		var len2 := maxf(seg.length_squared(), 1e-6)
		var x0 := clampi(floori(minf(prev.x, q.x) - reach), 0, size - 1)
		var x1 := clampi(ceili(maxf(prev.x, q.x) + reach), 0, size - 1)
		var z0 := clampi(floori(minf(prev.y, q.y) - reach), 0, size - 1)
		var z1 := clampi(ceili(maxf(prev.y, q.y) + reach), 0, size - 1)
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1):
				var c := Vector2(x + 0.5, z + 0.5)
				var tt := clampf((c - prev).dot(seg) / len2, 0.0, 1.0)
				var d := c.distance_to(prev + seg * tt)
				if d > reach:
					continue
				var i := (z * size + x) * 2
				var v := int(clampf((reach - d) / SOFT, 0.0, 1.0) * STRENGTH * 255.0)
				if v > bytes[i]:
					bytes[i] = v
		prev = q
