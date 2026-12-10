## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): the buildings you can
## walk into, drawn round their plans (enterable_plans.gd) at the survivor's
## scale. Original work, made here from boxes on the village buildings' own
## material (shaders/village.gdshader): the Quaternius kits' wood, plaster,
## stone, brick, roof-tile, furniture, metal and props texture layers
## (CC0, already in the game), a vertex colour tinting each piece.
##
## Each kind is four meshes, made once and shared by every building of it:
##   lower   the floor, the foundation, the walls up to CUT (shoulder height:
##           the survivor stays in sight above them), the door posts
##   upper   the walls above CUT, the gables, the roof, the chimney, the
##           window shutters: faded out while you're inside or behind it
##   windows the window panes' warm glow (hidden while the roof fades)
##   decor   the furniture (hidden beyond DECOR_FAR: only seen up close)
##   glow    what glows inside (a fire, coals, candles, a lantern): unshaded
extends RefCounted

const Plans = preload("res://scripts/enterable_plans.gd")
const VILLAGE_MAT := "res://models/village/village.tres"
const CUT := 1.3
const WOOD := 0
const PLASTER := 1
const ROCK := 2
const BRICK := 3
const UNEVEN := 4
const TILES := 5
const FURNITURE := 6
const METAL := 7
const PROPS := 8
const CLOTH := 1    # (cloth, canvas, straw: the plaster layer, dyed: the kit's cloth layer is a trim sheet of checks and stripes)
const UV := 0.9    # texture repeats per metre

static var _cache := {}    # kind -> {lower, upper, decor, glow}
static var _glow_mat: StandardMaterial3D

# The mesh being made, by part.
var _parts := {}
var _part := "lower"
var _level := 1   # Phase 14C: the level being drawn


static func meshes(kind: String, lv := 1) -> Dictionary:
	var key := "%s:%d:%s" % [kind, lv, "p" if Plans.use_production else "-"]
	if not _cache.has(key):
		var b = load("res://scripts/enterable_models.gd").new()
		b._level = lv
		b._build(kind)
		_cache[key] = b._commit_all()
	return _cache[key]


## Phase 14E: the treasury's gold, as much as there is (tier 0 none, 1 a
## stack, 2 piles on the plinth, 3 a heap and bags, 4 bars on the strongbox
## too): one mesh per tier, made once. Null for tier 0.
static func hoard(tier: int) -> Mesh:
	if tier <= 0:
		return null
	var key := "hoard:%d" % tier
	if not _cache.has(key):
		var b = load("res://scripts/enterable_models.gd").new()
		b._part = "decor"
		b._hoard_build(tier)
		_cache[key] = b._commit_all()["decor"]
	return _cache[key]


## The gold tiers: how much gold makes each (the treasury's own count).
const HOARD_TIERS := [1, 50, 200, 500]


static func hoard_tier(gold: int) -> int:
	var t := 0
	for i in HOARD_TIERS.size():
		if gold >= int(HOARD_TIERS[i]):
			t = i + 1
	return t


## Phase 14C: a small building's additions at level `lv` (2, 3), on the same
## material: one mesh, made once per kind and level; null at level 1.
static func trim(kind: String, lv: int) -> Mesh:
	if lv < 2:
		return null
	var key := "trim:%s:%d" % [kind, lv]
	if not _cache.has(key):
		var b = load("res://scripts/enterable_models.gd").new()
		b._part = "lower"
		b._trim_build(kind, lv)
		var m: Dictionary = b._commit_all()
		_cache[key] = m["lower"] if (m["lower"] as ArrayMesh).get_surface_count() > 0 else null
	return _cache[key]


## Phase 14D (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): a wall or gate
## tile joined to its neighbours: `mask` says which (1 north, 2 east, 4
## south, 8 west: walls and gates on those tiles), and the piece is drawn to
## meet them (a straight run, a corner, a T, a crossing, an end), at `lv`.
## Returns {"mesh", "glow" (or null)}. One per kind, mask and level, shared.
## `side`: a palisade's fighting step: on which side of the wall it runs
## (x: east +1 or west -1 of a north-south run; y: south +1 or north -1 of an
## east-west run). The wall-walk: you and your soldiers stand on it.
static func defence(kind: String, mask: int, lv: int, side := Vector2i(1, 1)) -> Dictionary:
	if kind != "wood_wall":
		side = Vector2i(1, 1)
	var key := "def:%s:%d:%d:%d:%d" % [kind, mask, lv, side.x, side.y]
	if not _cache.has(key):
		var b = load("res://scripts/enterable_models.gd").new()
		b._part = "lower"
		b._level = lv
		b._step_side = side
		b._defence_build(kind, mask, lv)
		var m: Dictionary = b._commit_all()
		_cache[key] = {"mesh": m["lower"], "glow": m["glow"] if (m["glow"] as ArrayMesh).get_surface_count() > 0 else null}
	return _cache[key]


## Phase 14D: one leaf of a gate (its hinge at the origin, the leaf along +x).
static func gate_leaf(kind: String, lv: int) -> Mesh:
	var key := "leaf:%s:%d" % [kind, lv]
	if not _cache.has(key):
		var b = load("res://scripts/enterable_models.gd").new()
		b._part = "lower"
		b._leaf_build(kind, lv)
		_cache[key] = b._commit_all()["lower"]
	return _cache[key]


## Phase 14C: scaffolding for the work on an upgrade, round a building you
## walk into of `kind` (its plan's walls), or round a one-tile building ("").
## Poles, two lifts of planks, braces and a ladder, half a metre outside the
## walls, with the door left clear; timber and stone stacked by the back
## corners. One mesh per kind.
static func scaffold(kind: String) -> Mesh:
	var key := "scaffold:" + kind
	if not _cache.has(key):
		var b = load("res://scripts/enterable_models.gd").new()
		b._part = "lower"
		b._scaffold_build(kind)
		_cache[key] = b._commit_all()["lower"]
	return _cache[key]


static func glow_material() -> StandardMaterial3D:
	if _glow_mat == null:
		_glow_mat = StandardMaterial3D.new()
		_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow_mat.vertex_color_use_as_albedo = true
		_glow_mat.vertex_color_is_srgb = true
	return _glow_mat


func _arr(part: String) -> Dictionary:
	if not _parts.has(part):
		# Plain arrays: a packed array read out of a Dictionary is a copy.
		_parts[part] = {"v": [], "n": [], "uv": [], "uv2": [], "c": [], "gv": [], "gc": []}
	return _parts[part]


## A box: centre, size, a turn (Basis), texture layer, tint, in the current part.
func _box(c: Vector3, s: Vector3, layer: int, tint := Color.WHITE, basis := Basis()) -> void:
	var a := _arr(_part)
	var h := s * 0.5
	for f in [[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
			[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.FORWARD, Vector3.UP],
			[Vector3.BACK, Vector3.LEFT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP]]:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var cc := n * h
		var hu := u * h
		var hv := v * h
		var pts := [cc - hu - hv, cc + hu - hv, cc + hu + hv, cc - hu + hv]
		var su := absf(u.dot(s))
		var sv := absf(v.dot(s))
		var wc := c + basis * cc
		var off := Vector2(wc.x + wc.z, wc.y) * UV
		var uvs := [Vector2(0, sv), Vector2(su, sv), Vector2(su, 0), Vector2(0, 0)]
		for i: float in [0, 1, 2, 0, 2, 3]:
			(a["v"] as Array).append(c + basis * (pts[i] as Vector3))
			(a["n"] as Array).append(basis * n)
			(a["uv"] as Array).append((uvs[i] as Vector2) * UV + off)
			(a["uv2"] as Array).append(Vector2(layer, 0))
			(a["c"] as Array).append(tint)


## An upright cylinder (or lying along x).
func _cyl(c: Vector3, r: float, h: float, layer: int, tint := Color.WHITE, sides := 8, lying := false) -> void:
	var a := _arr(_part)
	var basis := Basis(Vector3.FORWARD, PI / 2.0) if lying else Basis()
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var p0 := Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0, sin(a1) * r)
		var quad := [[p0 + Vector3(0, -h * 0.5, 0), p0], [p1 + Vector3(0, -h * 0.5, 0), p1], [p1 + Vector3(0, h * 0.5, 0), p1], [p0 + Vector3(0, h * 0.5, 0), p0]]
		for i: float in [0, 1, 2, 0, 2, 3]:
			(a["v"] as Array).append(c + basis * (quad[i][0] as Vector3))
			(a["n"] as Array).append(basis * (quad[i][1] as Vector3).normalized())
			(a["uv"] as Array).append(Vector2(float(s) / sides * r * TAU, (quad[i][0] as Vector3).y) * UV * 2.0)
			(a["uv2"] as Array).append(Vector2(layer, 0))
			(a["c"] as Array).append(tint)
		for end: float in [h * 0.5, -h * 0.5]:
			var tri := [Vector3(0, end, 0), p0 + Vector3(0, end, 0), p1 + Vector3(0, end, 0)]
			if end < 0:
				tri = [tri[0], tri[2], tri[1]]
			for p in tri:
				(a["v"] as Array).append(c + basis * (p as Vector3))
				(a["n"] as Array).append(basis * (Vector3.UP if end > 0 else Vector3.DOWN))
				(a["uv"] as Array).append(Vector2(p.x, p.z) * UV)
				(a["uv2"] as Array).append(Vector2(layer, 0))
				(a["c"] as Array).append(tint)


## Something that glows (unshaded), in the current part's glow.
func _glow(c: Vector3, s: Vector3, col: Color, basis := Basis()) -> void:
	var a := _arr(_part)
	var h := s * 0.5
	for f in [[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.FORWARD, Vector3.UP],
			[Vector3.BACK, Vector3.LEFT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP], [Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD]]:
		var n: Vector3 = f[0]
		var cc: Vector3 = n * h
		var hu: Vector3 = (f[1] as Vector3) * h
		var hv: Vector3 = (f[2] as Vector3) * h
		var pts := [cc - hu - hv, cc + hu - hv, cc + hu + hv, cc - hu + hv]
		for i: float in [0, 1, 2, 0, 2, 3]:
			(a["gv"] as Array).append(c + basis * (pts[i] as Vector3))
			(a["gc"] as Array).append(col)


## A wall from (x0, z0) to (x1, z1) on the plan, split at CUT between lower and upper.
func _wall(r: Array, top: float, layer: int, tint: Color, low_layer := -1) -> void:
	var x0 := float(r[0])
	var z0 := float(r[1])
	var x1 := float(r[2])
	var z1 := float(r[3])
	var keep := _part
	var base := Plans.FLOOR_Y
	var cut := minf(CUT, top)
	_part = "lower"
	_box(Vector3((x0 + x1) * 0.5, (base + cut) * 0.5, (z0 + z1) * 0.5), Vector3(x1 - x0, cut - base, z1 - z0), low_layer if low_layer >= 0 else layer, tint)
	if top > cut:
		_part = "upper"
		_box(Vector3((x0 + x1) * 0.5, (cut + top) * 0.5, (z0 + z1) * 0.5), Vector3(x1 - x0, top - cut, z1 - z0), layer, tint)
	_part = keep


## A slab between two points across (a roof's slope), `thick`, `width` along x.
func _slab(from: Vector3, to: Vector3, width: float, thick: float, layer: int, tint := Color.WHITE) -> void:
	var d := to - from
	var len := d.length()
	var b := Basis.looking_at(d.normalized(), Vector3.UP if absf(d.normalized().y) < 0.99 else Vector3.BACK)
	# looking_at: -z along d. A box len long along its z.
	_box((from + to) * 0.5, Vector3(width, thick, len), layer, tint, b)


# ---------- The buildings ----------

const OAK := Color(0.95, 0.82, 0.7)
const DARK := Color(0.62, 0.5, 0.42)
const PALE := Color(1.0, 0.96, 0.9)
const IRON := Color(0.78, 0.78, 0.8)
const RED := Color(0.75, 0.2, 0.15)
const WOOL := Color(0.72, 0.6, 0.45)
const LINEN := Color(0.95, 0.92, 0.85)
const STONE := Color(0.82, 0.8, 0.76)
const ROOF := Color(0.86, 0.8, 0.76)   # (the tiles' own colour, a little weathered)
const CANVAS := Color(0.9, 0.84, 0.7)


func _build(kind: String) -> void:
	var p: Dictionary = Plans.plan(kind)
	var hw := float(p["size"][0]) * 0.5
	var hd := float(p["size"][1]) * 0.5
	var top := float(p["height"])
	var stone: bool = p.get("stone", false)
	var canvas: bool = p.get("canvas", false)
	var wall_layer := ROCK if stone else PLASTER
	var wall_tint := STONE if stone else PALE
	_part = "lower"
	# Foundation and floor.
	if not canvas:
		_box(Vector3(0, -0.2, 0), Vector3(hw * 2.0 + 0.1, 0.5 + Plans.FLOOR_Y, hd * 2.0 + 0.1), ROCK, Color(0.7, 0.68, 0.64))
		_box(Vector3(0, Plans.FLOOR_Y - 0.01, 0), Vector3(hw * 2.0 - 0.2, 0.02, hd * 2.0 - 0.2), ROCK if stone or kind == "forge" or kind == "smokehouse" else WOOD,
			Color(0.66, 0.64, 0.6) if stone or kind == "forge" or kind == "smokehouse" else Color(0.72, 0.58, 0.46))
	else:
		_box(Vector3(0, 0.03, 0), Vector3(hw * 2.0 - 0.4, 0.04, hd * 2.0 - 0.4), CLOTH, Color(0.55, 0.45, 0.32))   # a groundsheet
	# Walls.
	if canvas:
		_tent(hw, hd, float(p["ridge"]))
	else:
		for r in Plans.walls(kind):
			var post: bool = p.get("open_front", false) and float(r[1]) > hd - 0.35
			_wall(r, top, WOOD if post else wall_layer, DARK if post else wall_tint, WOOD if post else (UNEVEN if not stone else ROCK))
		if not stone and not p.get("open_front", false):
			_timber(hw, hd, top, p["door"])
		_door_frame(p, hd, top, stone)
		_windows(kind, p, hw, hd, top)
		match str(p["roof"]):
			"gable":
				_gable_roof(hw, hd, top, float(p["ridge"]), wall_layer, wall_tint)
			"lean":
				_lean_roof(hw, hd, top, float(p["ridge"]))
			"tower":
				_tower_top(hw, hd, top, p)
				_arrow_slits(hw, hd, top, p)   # Phase 14D
		if p.has("chimney"):
			var ch: Array = p["chimney"]
			_part = "upper"
			_box(Vector3(float(ch[0]), (top + float(p["ridge"]) + 1.0) * 0.5, float(ch[1])), Vector3(0.6, float(p["ridge"]) + 1.0 - top, 0.6), BRICK, Color(0.85, 0.7, 0.62))
			_part = "lower"
	_furnish(kind, p, hw, hd)
	if _level >= 2:
		_upgrade_outside(kind, p, hw, hd)
		_upgrade_inside(kind, p, hw, hd)
	if Plans.use_production:
		_production(kind, p, hw, hd)   # Phase 14E


## Timber framing on a plastered building's outside: corner posts, a sill and a rail.
func _timber(hw: float, hd: float, top: float, door: Array) -> void:
	for x: float in [-hw, hw]:
		for z: float in [-hd, hd]:
			_post(Vector3(x - signf(x) * 0.05, 0, z - signf(z) * 0.05), top, 0.22)
	for z: float in [-hd + 0.02, hd - 0.02]:
		var keep := _part
		_part = "upper"
		_box(Vector3(0, top - 0.08, z), Vector3(hw * 2.0, 0.16, 0.34), WOOD, DARK)                         # the wall plate
		_box(Vector3(0, CUT + 0.45, z), Vector3(hw * 2.0, 0.1, 0.33), WOOD, DARK)                           # a rail
		_part = keep


func _post(at: Vector3, top: float, w := 0.2) -> void:
	var keep := _part
	_part = "lower"
	_box(Vector3(at.x, (Plans.FLOOR_Y + CUT) * 0.5, at.z), Vector3(w, CUT - Plans.FLOOR_Y, w), WOOD, DARK)
	_part = "upper"
	_box(Vector3(at.x, (CUT + top) * 0.5, at.z), Vector3(w, top - CUT, w), WOOD, DARK)
	_part = keep


func _door_frame(p: Dictionary, hd: float, top: float, stone: bool) -> void:
	if p.get("open_front", false):
		return
	var door: Array = p["door"]
	for x: float in [float(door[0]) - 0.08, float(door[1]) + 0.08]:
		_post(Vector3(x, 0, hd - 0.15), minf(Plans.DOOR_H + 0.15, top), 0.16)
	var keep := _part
	_part = "upper"
	_box(Vector3((float(door[0]) + float(door[1])) * 0.5, Plans.DOOR_H + 0.08, hd - 0.15), Vector3(float(door[1]) - float(door[0]) + 0.32, 0.16, 0.34),
		ROCK if stone else WOOD, STONE if stone else DARK)
	if top > Plans.DOOR_H + 0.16:   # the wall above the door
		_box(Vector3((float(door[0]) + float(door[1])) * 0.5, (Plans.DOOR_H + 0.16 + top) * 0.5, hd - 0.15), Vector3(float(door[1]) - float(door[0]), top - Plans.DOOR_H - 0.16, 0.3),
			ROCK if stone else PLASTER, STONE if stone else PALE)
	_part = keep
	# The door, swung in flat against the front wall beside its opening, and a
	# step and a lantern outside it.
	_part = "decor"
	var inner := float(p["size"][0]) * 0.5 - Plans.WALL
	var room_l := float(door[0]) + inner      # wall beside the opening, left and right
	var room_r := inner - float(door[1])
	var dw := minf(float(door[1]) - float(door[0]), maxf(room_l, room_r)) - 0.05   # (whichever side has more wall for it)
	var dx := float(door[0]) - dw * 0.5 - 0.02 if room_l >= room_r else float(door[1]) + dw * 0.5 + 0.02
	_box(Vector3(dx, (Plans.FLOOR_Y + Plans.DOOR_H) * 0.5, hd - Plans.WALL - 0.05), Vector3(dw, Plans.DOOR_H - 0.1, 0.06), FURNITURE, OAK)
	_part = "lower"
	_box(Vector3((float(door[0]) + float(door[1])) * 0.5, 0.06, hd + 0.25), Vector3(float(door[1]) - float(door[0]) + 0.3, 0.12, 0.5), ROCK, STONE)
	var lx := float(door[1]) + 0.35
	_box(Vector3(lx, 1.95, hd + 0.1), Vector3(0.05, 0.05, 0.25), METAL, IRON)
	_box(Vector3(lx, 1.8, hd + 0.2), Vector3(0.14, 0.2, 0.14), METAL, Color(0.35, 0.35, 0.37))
	_glow(Vector3(lx, 1.8, hd + 0.2), Vector3(0.1, 0.14, 0.1), Color(1.0, 0.78, 0.4))   # the door lantern
	_part = keep


func _windows(kind: String, p: Dictionary, hw: float, hd: float, top: float) -> void:
	if p.get("open_front", false) or top < 2.2:
		return
	var keep := _part
	_part = "upper"
	var y := minf(1.75, top - 0.6)
	# One window each side, on the outside face, shutters open.
	for side: float in [-1.0, 1.0]:
		var x := side * (hw + 0.01)
		_box(Vector3(x, y, 0.0), Vector3(0.06, 0.8, 0.7), WOOD, DARK)                                   # the frame
		_glow(Vector3(x + side * 0.03, y, 0.0), Vector3(0.02, 0.64, 0.54), Color(1.0, 0.82, 0.5))        # the warm pane
		for s: float in [-1.0, 1.0]:
			_box(Vector3(x + side * 0.05, y, s * 0.62), Vector3(0.04, 0.78, 0.34), FURNITURE, OAK)       # shutters
	_part = keep


func _gable_roof(hw: float, hd: float, top: float, ridge: float, wall_layer: int, wall_tint: Color) -> void:
	var keep := _part
	_part = "upper"
	var over := 0.35
	for side: float in [-1.0, 1.0]:
		var eave := Vector3(0, top - 0.05, side * (hd + over))
		var peak := Vector3(0, ridge, 0)
		_slab(eave, peak, hw * 2.0 + over * 2.0, 0.16, TILES, _roof_tint())
	_box(Vector3(0, ridge + 0.06, 0), Vector3(hw * 2.0 + over * 2.0, 0.14, 0.24), WOOD, DARK)   # the ridge beam
	# Gable ends: stacked boards narrowing to the ridge.
	var steps := 6
	for i in steps:
		var y0 := top + (ridge - top) * float(i) / steps
		var y1 := top + (ridge - top) * float(i + 1) / steps
		var half := hd * (1.0 - (float(i) + 0.5) / steps)
		for x: float in [-hw + 0.15, hw - 0.15]:
			_box(Vector3(x, (y0 + y1) * 0.5, 0), Vector3(0.28, y1 - y0, half * 2.0), wall_layer, wall_tint)
	_part = keep


## A shed roof: high at the back, low over the open front, on posts.
func _lean_roof(hw: float, hd: float, top: float, ridge: float) -> void:
	var keep := _part
	_part = "upper"
	_slab(Vector3(0, ridge, -hd - 0.3), Vector3(0, top, hd + 0.5), hw * 2.0 + 0.6, 0.16, TILES, _roof_tint())
	# The back wall rises to the roof; the sides' gables.
	_box(Vector3(0, (top + ridge) * 0.5, -hd + 0.15), Vector3(hw * 2.0, ridge - top, 0.3), UNEVEN, PALE)
	for x: float in [-hw + 0.15, hw - 0.15]:
		for i in 4:
			var y0 := top + (ridge - top) * float(i) / 4.0
			var z1 := -hd + (hd * 2.0) * (1.0 - float(i + 1) / 4.0)
			_box(Vector3(x, y0 + (ridge - top) / 8.0, (-hd + z1) * 0.5), Vector3(0.28, (ridge - top) / 4.0, z1 + hd), UNEVEN, PALE)
	_box(Vector3(0, top - 0.1, hd - 0.15), Vector3(hw * 2.0, 0.2, 0.3), WOOD, DARK)   # the front beam on its posts
	_part = keep


## The tower: its walls rise to the lookout; a floor, a parapet with crenels.
func _tower_top(hw: float, hd: float, top: float, p: Dictionary) -> void:
	var keep := _part
	_part = "upper"
	var look: Array = p["lookout"]
	var floor_y := float(look[0])
	for r in Plans.walls("archer_tower"):
		_box(Vector3((float(r[0]) + float(r[2])) * 0.5, (top + floor_y) * 0.5, (float(r[1]) + float(r[3])) * 0.5),
			Vector3(float(r[2]) - float(r[0]), floor_y - top, float(r[3]) - float(r[1])), ROCK, STONE)
	_box(Vector3(0, top + 0.1, hd - 0.15), Vector3(1.4, 0.4, 0.3), ROCK, STONE)   # over the door, to the guardroom's ceiling
	_box(Vector3(0, floor_y - 0.08, 0), Vector3(hw * 2.0 + 0.2, 0.16, hd * 2.0 + 0.2), WOOD, DARK)   # the lookout's floor
	# The parapet: a low wall with crenels.
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0, floor_y + 0.45, side * (hd - 0.1)), Vector3(hw * 2.0 + 0.2, 0.9, 0.3), ROCK, STONE)
		_box(Vector3(side * (hw - 0.1), floor_y + 0.45, 0), Vector3(0.3, 0.9, hd * 2.0 + 0.2), ROCK, STONE)
		for i in 4:
			var t := -hw + 0.35 + i * (hw * 2.0 - 0.7) / 3.0
			_box(Vector3(t, floor_y + 1.05, side * (hd - 0.1)), Vector3(0.4, 0.3, 0.3), ROCK, STONE)
			_box(Vector3(side * (hw - 0.1), floor_y + 1.05, t), Vector3(0.3, 0.3, 0.4), ROCK, STONE)
	# A brazier and a lantern at the lookout.
	_cyl(Vector3(1.0, floor_y + 0.35, 1.0), 0.22, 0.25, METAL, Color(0.3, 0.3, 0.32), 8)
	_glow(Vector3(1.0, floor_y + 0.5, 1.0), Vector3(0.25, 0.08, 0.25), Color(1.0, 0.55, 0.2))
	_part = keep


## The tent: canvas from the ground to a ridge pole along its depth, the front open.
func _tent(hw: float, hd: float, ridge: float) -> void:
	var keep := _part
	_part = "upper"
	for side: float in [-1.0, 1.0]:
		_slab(Vector3(side * hw, 0.05, 0), Vector3(0, ridge, 0), hd * 2.0, 0.06, CLOTH, CANVAS)
	# The back: canvas boards narrowing upward; the front: two flaps tied back.
	for i in 6:
		var y0 := ridge * float(i) / 6.0
		var y1 := ridge * float(i + 1) / 6.0
		var half := hw * (1.0 - (float(i) + 0.5) / 6.0)
		_box(Vector3(0, (y0 + y1) * 0.5, -hd + 0.05), Vector3(half * 2.0, y1 - y0, 0.06), CLOTH, CANVAS)
		if i >= 4:
			_box(Vector3(0, (y0 + y1) * 0.5, hd - 0.05), Vector3(half * 2.0, y1 - y0, 0.06), CLOTH, CANVAS)
	for s: float in [-1.0, 1.0]:
		_slab(Vector3(s * hw, 0.05, hd - 0.05), Vector3(s * 0.85, ridge * 0.66, hd - 0.05), 0.06, 0.06, CLOTH, CANVAS)
	_part = keep
	_part = "lower"
	_cyl(Vector3(0, ridge * 0.5, hd - 0.1), 0.05, ridge, WOOD, DARK, 6)     # the poles
	_cyl(Vector3(0, ridge * 0.5, -hd + 0.1), 0.05, ridge, WOOD, DARK, 6)
	_part = keep
	_part = "upper"
	_cyl(Vector3(0, ridge, 0), 0.05, hd * 2.0, WOOD, DARK, 6, true)
	_part = keep


# ---------- Furniture, at human size ----------

func _table(at: Vector3, w: float, d: float, h := 0.76) -> void:
	_box(at + Vector3(0, h, 0), Vector3(w, 0.06, d), FURNITURE, OAK)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(at + Vector3(sx * (w * 0.5 - 0.07), h * 0.5, sz * (d * 0.5 - 0.07)), Vector3(0.08, h, 0.08), WOOD, DARK)


func _chair(at: Vector3, face: float) -> void:
	var b := Basis(Vector3.UP, face)
	_box(at + Vector3(0, 0.46, 0), Vector3(0.44, 0.05, 0.44), FURNITURE, OAK, b)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(at + b * Vector3(sx * 0.18, 0.23, sz * 0.18), Vector3(0.05, 0.46, 0.05), WOOD, DARK, b)
	_box(at + b * Vector3(0, 0.72, -0.2), Vector3(0.44, 0.5, 0.05), FURNITURE, OAK, b)


func _bench(at: Vector3, len: float, along_x := true) -> void:
	var s := Vector3(len, 0.06, 0.32) if along_x else Vector3(0.32, 0.06, len)
	_box(at + Vector3(0, 0.45, 0), s, FURNITURE, OAK)
	for t: float in [-1.0, 1.0]:
		var o := Vector3(t * (len * 0.5 - 0.15), 0.22, 0) if along_x else Vector3(0, 0.22, t * (len * 0.5 - 0.15))
		_box(at + o, Vector3(0.06, 0.44, 0.28) if along_x else Vector3(0.28, 0.44, 0.06), WOOD, DARK)


## A bed along z (head at -z): frame, straw mattress, blanket, pillow.
func _bed(at: Vector3, blanket := WOOL, w := 0.95, l := 2.0) -> void:
	_box(at + Vector3(0, 0.22, 0), Vector3(w, 0.2, l), WOOD, DARK)
	_box(at + Vector3(0, 0.55, -l * 0.5 + 0.04), Vector3(w, 0.66, 0.08), FURNITURE, OAK)   # headboard
	_box(at + Vector3(0, 0.38, 0.02), Vector3(w - 0.08, 0.14, l - 0.12), CLOTH, PALE)        # mattress
	_box(at + Vector3(0, 0.46, 0.25), Vector3(w - 0.02, 0.04, l * 0.62), CLOTH, blanket)       # blanket
	_box(at + Vector3(0, 0.49, -l * 0.5 + 0.3), Vector3(w * 0.6, 0.1, 0.32), CLOTH, LINEN)    # pillow


func _bunk(at: Vector3, blanket: Color) -> void:
	_bed(at, blanket, 0.9, 1.9)
	_box(at + Vector3(0, 1.32, 0), Vector3(0.9, 0.12, 1.9), WOOD, DARK)
	_box(at + Vector3(0, 1.45, 0.02), Vector3(0.82, 0.12, 1.8), CLOTH, PALE)
	_box(at + Vector3(0, 1.53, 0.25), Vector3(0.88, 0.04, 1.2), CLOTH, blanket)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(at + Vector3(sx * 0.42, 0.85, sz * 0.92), Vector3(0.08, 1.7, 0.08), WOOD, DARK)


func _chest(at: Vector3, face := 0.0) -> void:
	var b := Basis(Vector3.UP, face)
	_box(at + Vector3(0, 0.25, 0), Vector3(0.9, 0.5, 0.5), FURNITURE, OAK, b)
	_box(at + Vector3(0, 0.52, 0), Vector3(0.94, 0.06, 0.54), WOOD, DARK, b)
	for sx: float in [-1.0, 1.0]:
		_box(at + b * Vector3(sx * 0.3, 0.27, 0), Vector3(0.05, 0.54, 0.56), METAL, IRON, b)


func _barrel(at: Vector3, r := 0.3, h := 0.85) -> void:
	_cyl(at + Vector3(0, h * 0.5, 0), r, h, WOOD, OAK, 12)
	for y: float in [0.15, 0.85]:
		_cyl(at + Vector3(0, h * y, 0), r + 0.015, 0.05, METAL, IRON, 12)


func _crate(at: Vector3, s := 0.6, turn := 0.0) -> void:
	var b := Basis(Vector3.UP, turn)
	_box(at + Vector3(0, s * 0.5, 0), Vector3(s, s, s), PROPS, OAK, b)
	_box(at + Vector3(0, s * 0.5, 0), Vector3(s + 0.02, 0.06, s + 0.02), WOOD, DARK, b)


func _sack(at: Vector3, tint := WOOL) -> void:
	_cyl(at + Vector3(0, 0.25, 0), 0.22, 0.5, CLOTH, tint, 8)
	_cyl(at + Vector3(0, 0.54, 0), 0.08, 0.1, CLOTH, tint.darkened(0.2), 6)


func _shelf(at: Vector3, w: float, along_x := true) -> void:
	for y: float in [0.5, 1.05, 1.6]:
		_box(at + Vector3(0, y, 0), Vector3(w, 0.04, 0.4) if along_x else Vector3(0.4, 0.04, w), FURNITURE, OAK)
	for t: float in [-1.0, 1.0]:
		var o := Vector3(t * w * 0.5, 0.9, 0) if along_x else Vector3(0, 0.9, t * w * 0.5)
		_box(at + o, Vector3(0.05, 1.8, 0.4) if along_x else Vector3(0.4, 1.8, 0.05), WOOD, DARK)
	var k := 0
	for y: float in [0.52, 1.07, 1.62]:
		for i in 4:
			var o := (Vector3(-w * 0.36 + i * w * 0.24, y + 0.13, 0) if along_x else Vector3(0, y + 0.13, -w * 0.36 + i * w * 0.24))
			var col: Color = [Color(0.72, 0.45, 0.3), Color(0.55, 0.62, 0.5), Color(0.88, 0.82, 0.66), Color(0.6, 0.5, 0.42)][(k + i) % 4]
			_cyl(at + o, 0.09, 0.22, PROPS, col, 8)
		k += 1


func _rug(at: Vector3, w: float, d: float, tint: Color) -> void:
	_box(at + Vector3(0, Plans.FLOOR_Y + 0.01, 0), Vector3(w, 0.02, d), CLOTH, tint)


## A stone hearth against the back wall (its back at -z), a fire in it.
func _hearth(at: Vector3) -> void:
	_box(at + Vector3(0, 0.1, 0.05), Vector3(1.4, 0.2, 0.8), ROCK, STONE)
	for sx: float in [-1.0, 1.0]:
		_box(at + Vector3(sx * 0.58, 0.75, -0.1), Vector3(0.26, 1.1, 0.5), BRICK, Color(0.85, 0.7, 0.62))
	_box(at + Vector3(0, 1.4, -0.1), Vector3(1.42, 0.25, 0.56), ROCK, STONE)   # the mantel
	_box(at + Vector3(0, 0.75, -0.3), Vector3(0.9, 1.1, 0.1), BRICK, Color(0.4, 0.36, 0.34))   # the sooty back
	for i in 3:
		_cyl(at + Vector3(0, 0.27 + (i % 2) * 0.08, 0.0 + i * 0.05), 0.07, 0.7, WOOD, DARK, 6, true)
	_glow(at + Vector3(0, 0.38, 0.0), Vector3(0.6, 0.22, 0.3), Color(1.0, 0.55, 0.15))
	_glow(at + Vector3(0, 0.55, -0.05), Vector3(0.3, 0.2, 0.15), Color(1.0, 0.8, 0.35))


func _candle(at: Vector3) -> void:
	_cyl(at + Vector3(0, 0.08, 0), 0.03, 0.16, PROPS, LINEN, 6)
	_glow(at + Vector3(0, 0.2, 0), Vector3(0.03, 0.06, 0.03), Color(1.0, 0.86, 0.45))


func _lantern(at: Vector3) -> void:
	_box(at, Vector3(0.18, 0.26, 0.18), METAL, Color(0.35, 0.35, 0.37))
	_glow(at, Vector3(0.13, 0.19, 0.13), Color(1.0, 0.8, 0.42))


func _spear_rack(at: Vector3, along_z := true) -> void:
	var s := Vector3(0.3, 0.08, 1.6) if along_z else Vector3(1.6, 0.08, 0.3)
	_box(at + Vector3(0, 0.25, 0), s, WOOD, DARK)
	_box(at + Vector3(0, 1.3, 0), s, WOOD, DARK)
	for i in 6:
		var o := Vector3(0, 0, -0.65 + i * 0.26) if along_z else Vector3(-0.65 + i * 0.26, 0, 0)
		_cyl(at + o + Vector3(0, 1.0, 0), 0.025, 2.0, WOOD, OAK, 5)
		_cyl(at + o + Vector3(0, 2.05, 0), 0.04, 0.2, METAL, IRON, 4)


func _wall_shield(at: Vector3, face: Vector3, tint := RED) -> void:
	var b := Basis.looking_at(-face, Vector3.UP)
	_box(at, Vector3(0.6, 0.6, 0.05), PROPS, tint, b)
	_box(at + face * 0.04, Vector3(0.16, 0.16, 0.05), METAL, IRON, b)


func _armour_stand(at: Vector3) -> void:
	_box(at + Vector3(0, 0.04, 0), Vector3(0.4, 0.08, 0.4), WOOD, DARK)
	_box(at + Vector3(0, 0.75, 0), Vector3(0.07, 1.45, 0.07), WOOD, DARK)
	_box(at + Vector3(0, 1.3, 0), Vector3(0.55, 0.06, 0.06), WOOD, DARK)
	_box(at + Vector3(0, 1.05, 0), Vector3(0.48, 0.55, 0.26), METAL, IRON)       # mail
	_box(at + Vector3(0, 1.05, 0.135), Vector3(0.16, 0.45, 0.02), CLOTH, RED)     # tabard stripe
	_cyl(at + Vector3(0, 1.55, 0), 0.13, 0.2, METAL, IRON, 10)                   # helm


func _dummy(at: Vector3) -> void:
	_box(at + Vector3(0, 0.04, 0), Vector3(0.5, 0.08, 0.5), WOOD, DARK)
	_cyl(at + Vector3(0, 0.75, 0), 0.05, 1.5, WOOD, DARK, 6)
	_cyl(at + Vector3(0, 1.15, 0), 0.22, 0.6, CLOTH, Color(0.82, 0.7, 0.42), 8)   # straw
	_cyl(at + Vector3(0, 1.6, 0), 0.14, 0.25, CLOTH, Color(0.82, 0.7, 0.42), 8)
	_box(at + Vector3(0, 1.25, 0), Vector3(0.9, 0.06, 0.06), WOOD, DARK)


func _anvil(at: Vector3) -> void:
	_cyl(at + Vector3(0, 0.3, 0), 0.25, 0.6, WOOD, DARK, 10)
	_box(at + Vector3(0, 0.7, 0), Vector3(0.6, 0.18, 0.25), METAL, Color(0.42, 0.42, 0.45))
	_box(at + Vector3(0, 0.6, 0), Vector3(0.3, 0.12, 0.18), METAL, Color(0.42, 0.42, 0.45))
	_box(at + Vector3(0.1, 0.83, 0), Vector3(0.3, 0.05, 0.05), METAL, IRON)   # a hammer on it


func _logs(at: Vector3, n: int, along_z := true) -> void:
	for i in n:
		var row := i / 3
		var col := i % 3
		var o := Vector3(-0.25 + col * 0.25 + row * 0.12, 0.13 + row * 0.22, 0)   # (side by side across the logs)
		if not along_z:
			o = Vector3(o.z, o.y, o.x)
		var a := _arr(_part)
		var before := (a["v"] as Array).size()
		_cyl(at + o, 0.12, 1.6, WOOD, DARK, 7, true)
		if along_z:
			# (a lying cylinder runs along x: turn this one to run along z)
			for k in range(before, (a["v"] as Array).size()):
				var v: Vector3 = (a["v"] as Array)[k] - (at + o)
				(a["v"] as Array)[k] = at + o + Vector3(v.z, v.y, -v.x)
				var nn: Vector3 = (a["n"] as Array)[k]
				(a["n"] as Array)[k] = Vector3(nn.z, nn.y, -nn.x)


func _meat_rack(at: Vector3, len: float) -> void:
	for t: float in [-1.0, 1.0]:
		_box(at + Vector3(0, 0.9, t * len * 0.5), Vector3(0.08, 1.8, 0.08), WOOD, DARK)
	_box(at + Vector3(0, 1.75, 0), Vector3(0.08, 0.08, len), WOOD, DARK)
	for i in 5:
		var z := -len * 0.4 + i * len * 0.2
		_box(at + Vector3(0, 1.55, z), Vector3(0.015, 0.35, 0.015), CLOTH, WOOL)
		_box(at + Vector3(0, 1.28, z), Vector3(0.22, 0.34, 0.16), PROPS, Color(0.55, 0.24, 0.17))


func _furnish(kind: String, p: Dictionary, hw: float, hd: float) -> void:
	_part = "decor"
	var f := Plans.FLOOR_Y
	match kind:
		"house":
			_bed(Vector3(-2.12, f, -1.15))
			_bed(Vector3(-0.97, f, -1.15), Color(0.42, 0.48, 0.62))
			_rug(Vector3(-1.5, 0, 0.45), 1.8, 1.0, Color(0.6, 0.26, 0.2))
			_hearth(Vector3(1.9, f, -1.85))
			_table(Vector3(1.3, f, -0.18), 1.3, 0.75)
			_chair(Vector3(0.45, f, -0.18), PI / 2)
			_chair(Vector3(2.15, f, -0.18), -PI / 2)
			_candle(Vector3(1.3, f + 0.79, -0.18))
			_chest(Vector3(-2.38, f, 0.8), PI / 2)
			_lantern(Vector3(0.0, 2.3, 0.0))
			_barrel(Vector3(2.35, f, 1.75), 0.28, 0.8)
			_sack(Vector3(1.85, f, 1.9))
		"barracks":
			for x: float in [-3.17, -2.02, 2.02, 3.17]:
				_bunk(Vector3(x, f, -1.67), Color(0.6, 0.2, 0.16))
			_spear_rack(Vector3(-3.45, f, 1.2))
			for z: float in [-0.2, 0.6]:
				_wall_shield(Vector3(-3.66, 1.9, z), Vector3.RIGHT)
			_armour_stand(Vector3(3.42, f, 0.55))
			_armour_stand(Vector3(3.42, f, 1.1))
			_table(Vector3(0, f, 0.75), 1.6, 0.7)
			_bench(Vector3(-1.05, f, 0.75), 0.75, false)
			_bench(Vector3(1.05, f, 0.75), 0.75, false)
			_candle(Vector3(-0.4, f + 0.79, 0.75))
			_candle(Vector3(0.5, f + 0.79, 0.85))
			_crate(Vector3(2.75, f, 2.05), 0.65, 0.1)
			_crate(Vector3(3.3, f, 2.15), 0.55, -0.2)
			_crate(Vector3(2.8, f + 0.65, 2.05), 0.45, 0.4)
			_dummy(Vector3(-2.2, f, 1.6))   # (training)
			_lantern(Vector3(0, 2.55, 0))
		"workbench":
			_table(Vector3(0, f, -1.7), 3.0, 0.8, 0.85)
			for i in 3:   # tools on the bench
				_box(Vector3(-0.9 + i * 0.6, f + 0.92, -1.7), Vector3(0.4, 0.05, 0.1), METAL, IRON)
			_box(Vector3(0.6, f + 0.95, -1.55), Vector3(1.2, 0.1, 0.3), WOOD, OAK)   # a plank being planed
			_logs(Vector3(-2.3, f, 0.4), 6)
			_box(Vector3(2.4, f + 1.0, -2.0), Vector3(0.4, 1.8, 0.1), WOOD, DARK)   # the tool board
			for i in 3:
				_box(Vector3(2.4, f + 1.4 - i * 0.35, -1.92), Vector3(0.3, 0.06, 0.05), METAL, IRON)
			_barrel(Vector3(2.35, f, -0.9), 0.28, 0.8)
			_bench(Vector3(0.5, f, 0.6), 1.4)   # a sawhorse
		"forge":
			_box(Vector3(-1.6, f + 0.45, -1.6), Vector3(2.0, 0.9, 1.1), BRICK, Color(0.85, 0.7, 0.62))   # the hearth
			_box(Vector3(-1.6, f + 0.95, -1.6), Vector3(1.6, 0.1, 0.8), ROCK, Color(0.3, 0.28, 0.27))
			_glow(Vector3(-1.6, f + 1.02, -1.6), Vector3(1.0, 0.06, 0.5), Color(1.0, 0.45, 0.12))      # the coals
			_box(Vector3(-0.45, f + 0.6, -1.75), Vector3(0.3, 0.4, 0.7), CLOTH, Color(0.45, 0.32, 0.22))   # the bellows
			_anvil(Vector3(0.65, f, -0.2))
			_barrel(Vector3(2.38, f, -1.68), 0.3, 0.8)
			_glow(Vector3(2.38, f + 0.79, -1.68), Vector3(0.48, 0.02, 0.48), Color(0.2, 0.26, 0.3))   # dark water
			_crate(Vector3(2.3, f, 1.0), 0.6)
			for i in 6:
				_box(Vector3(2.15 + (i % 3) * 0.13, f + 0.66 + (i / 3) * 0.08, 0.95 + (i % 2) * 0.1), Vector3(0.12, 0.08, 0.1), ROCK, Color(0.55, 0.38, 0.3))   # ore
			_box(Vector3(-2.6, f + 1.2, 0.5), Vector3(0.08, 1.0, 1.2), WOOD, DARK)   # tongs and hammers
			for i in 3:
				_box(Vector3(-2.55, f + 1.3, 0.1 + i * 0.4), Vector3(0.04, 0.6, 0.06), METAL, IRON)
		"smokehouse":
			_meat_rack(Vector3(-1.45, f, -0.3), 2.4)
			_meat_rack(Vector3(1.45, f, -0.3), 2.4)
			_cyl(Vector3(0, f + 0.1, -0.65), 0.42, 0.2, ROCK, STONE, 10)
			_logs(Vector3(0, f + 0.05, -0.65), 2, false)
			_glow(Vector3(0, f + 0.22, -0.65), Vector3(0.5, 0.08, 0.5), Color(0.95, 0.38, 0.1))
			_barrel(Vector3(-1.35, f, 1.35), 0.26, 0.7)
			_sack(Vector3(1.3, f, 1.4), PALE)
		"vault":
			_box(Vector3(0, f + 0.15, -1.7), Vector3(1.6, 0.3, 0.9), ROCK, STONE)    # the plinth
			_chest(Vector3(0, f + 0.3, -1.7))
			for x: float in [-1.95, 1.95]:
				_shelf(Vector3(x, f, -0.55), 3.0, false)
			if not Plans.use_production:   # (Phase 14E: the gold shown is the gold inside: Structure.set_hoard)
				for i in 3:
					_cyl(Vector3(-0.3 + i * 0.3, f + 0.88, -1.6), 0.06, 0.03, METAL, Color(1.0, 0.82, 0.35), 8)
				_sack(Vector3(1.2, f, 1.6), Color(0.72, 0.62, 0.42))
				_crate(Vector3(-1.3, f, 1.6), 0.55, 0.3)
			_lantern(Vector3(0, 2.2, 0))
		"tent":
			_box(Vector3(-1.18, f + 0.05, -0.62), Vector3(0.9, 0.1, 2.0), CLOTH, WOOL)   # the bedroll
			_box(Vector3(-1.18, f + 0.12, -1.45), Vector3(0.55, 0.12, 0.3), CLOTH, LINEN)
			_box(Vector3(1.32, f + 0.25, -1.28), Vector3(0.5, 0.5, 0.6), CLOTH, Color(0.5, 0.42, 0.3))   # the pack
			_lantern(Vector3(1.3, f + 0.62, -1.0))
		"archer_tower":
			_barrel(Vector3(-1.28, f, -1.28), 0.3, 0.8)
			for i in 8:
				var a := TAU * i / 8.0
				_cyl(Vector3(-1.28 + cos(a) * 0.12, f + 1.0, -1.28 + sin(a) * 0.12), 0.012, 0.6, WOOD, OAK, 4)   # arrows
			_spear_rack(Vector3(-1.45, f, 0.6))
			_wall_shield(Vector3(1.66, 1.7, 0.6), Vector3.LEFT)
			_crate(Vector3(1.2, f, 1.1), 0.55)
			# The ladder to the lookout.
			var look: Array = p["lookout"]
			var lad: Array = p["ladder"]
			var lx := float(lad[0])
			var lz := float(lad[1])
			for s: float in [-0.22, 0.22]:
				_box(Vector3(lx + s, (f + float(look[0])) * 0.5, lz - 0.15), Vector3(0.07, float(look[0]) - f, 0.07), WOOD, DARK)
			var steps := int((float(look[0]) - f) / 0.3)
			for i in steps:
				_box(Vector3(lx, f + 0.3 + i * 0.3, lz - 0.15), Vector3(0.44, 0.05, 0.05), WOOD, OAK)
			_lantern(Vector3(0, 2.2, 0.3))


func _commit_all() -> Dictionary:
	var out := {}
	var mat: Material = load(VILLAGE_MAT)
	for part in ["lower", "upper", "decor"]:
		var a := _arr(part)
		var m := ArrayMesh.new()
		if not (a["v"] as Array).is_empty():
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = PackedVector3Array(a["v"])
			arr[Mesh.ARRAY_NORMAL] = PackedVector3Array(a["n"])
			arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array(a["uv"])
			arr[Mesh.ARRAY_TEX_UV2] = PackedVector2Array(a["uv2"])
			arr[Mesh.ARRAY_COLOR] = PackedColorArray(a["c"])
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			m.surface_set_material(m.get_surface_count() - 1, mat)
		out[part] = m
	# The windows' warm panes (in the upper walls: hidden as the roof fades).
	var wm := ArrayMesh.new()
	var up := _arr("upper")
	if not (up["gv"] as Array).is_empty():
		var g := []
		g.resize(Mesh.ARRAY_MAX)
		g[Mesh.ARRAY_VERTEX] = PackedVector3Array(up["gv"])
		g[Mesh.ARRAY_COLOR] = PackedColorArray(up["gc"])
		wm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, g)
		wm.surface_set_material(0, glow_material())
	out["windows"] = wm
	# Fires, candles, lanterns (inside and at the door): one glowing mesh.
	var gv := PackedVector3Array()
	var gc := PackedColorArray()
	for part in ["lower", "decor"]:
		gv.append_array(PackedVector3Array(_arr(part)["gv"]))
		gc.append_array(PackedColorArray(_arr(part)["gc"]))
	var gm := ArrayMesh.new()
	if not gv.is_empty():
		var g := []
		g.resize(Mesh.ARRAY_MAX)
		g[Mesh.ARRAY_VERTEX] = gv
		g[Mesh.ARRAY_COLOR] = gc
		gm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, g)
		gm.surface_set_material(0, glow_material())
	out["glow"] = gm
	return out


# ---------- Phase 14C (GRAPHICS_PHASE_14C_SETTLEMENT_UPGRADES.md): levels ----------
#
# A room at level 2 and 3 keeps its walls, roof, door and floor plan; what
# it gains is drawn on the outside of its walls or inside against them, above
# head height, or within the furniture already there (on the table, the
# shelves, behind the racks): the plan's solids and so the floor you walk on
# are unchanged (the test checks every level's furniture against the plan).

const BANNER := Color(0.62, 0.14, 0.12)
const GOLDEN := Color(1.0, 0.82, 0.35)


## Phase 14C: the roof's colour by level, so a settlement shows its levels
## from above: bright clay tiles (1), weathered tiles (2), dark old tiles (3).
func _roof_tint() -> Color:
	return [ROOF, Color(0.74, 0.66, 0.56), Color(0.46, 0.44, 0.48)][clampi(_level, 1, 3) - 1]


## The outside: level 2 a stone plinth round the walls, window boxes with
## flowers, a second lantern at the door; level 3 the lower walls faced in
## dressed stone, stone quoins at the corners, banners either side of the
## door, a finial on the ridge.
func _upgrade_outside(kind: String, p: Dictionary, hw: float, hd: float) -> void:
	var keep := _part
	var top := float(p["height"])
	var stone: bool = p.get("stone", false)
	if p.get("canvas", false):
		_part = "lower"
		# Guy ropes and pegs (2), a pennant on the ridge pole (3).
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_box(Vector3(sx * (hw + 0.45), 0.05, sz * (hd - 0.6)), Vector3(0.06, 0.12, 0.06), WOOD, DARK)
				_slab(Vector3(sx * (hw + 0.45), 0.08, sz * (hd - 0.6)), Vector3(sx * hw * 0.55, float(p["ridge"]) * 0.45, sz * (hd - 0.6)), 0.02, 0.02, PROPS, LINEN)
		if _level >= 3:
			_part = "upper"
			_box(Vector3(0, float(p["ridge"]) + 0.6, hd - 0.1), Vector3(0.04, 1.2, 0.04), WOOD, DARK)
			_box(Vector3(0.25, float(p["ridge"]) + 1.0, hd - 0.1), Vector3(0.45, 0.28, 0.02), CLOTH, BANNER)
			_box(Vector3(0, float(p["ridge"]) + 0.03, 0), Vector3(0.12, 0.06, hd * 2.0), CLOTH, BANNER)   # a red ridge strip
		_part = keep
		return
	var open: bool = p.get("open_front", false)
	_part = "lower"
	# Level 2: a stone plinth round the outside, knee high.
	for r in [[-hw - 0.06, -hd - 0.06, hw + 0.06, -hd + 0.02], [-hw - 0.06, -hd - 0.06, -hw + 0.02, hd + 0.06], [hw - 0.02, -hd - 0.06, hw + 0.06, hd + 0.06]]:
		_box(Vector3((r[0] + r[2]) * 0.5, 0.3, (r[1] + r[3]) * 0.5), Vector3(r[2] - r[0], 0.42, r[3] - r[1]), ROCK, Color(0.72, 0.7, 0.66))
	if not open:
		var door: Array = p["door"]
		for seg in [[-hw - 0.06, float(door[0]) - 0.1], [float(door[1]) + 0.1, hw + 0.06]]:
			if seg[1] - seg[0] > 0.1:
				_box(Vector3((seg[0] + seg[1]) * 0.5, 0.3, hd + 0.02), Vector3(seg[1] - seg[0], 0.42, 0.08), ROCK, Color(0.72, 0.7, 0.66))
		# A second lantern, the other side of the door.
		var lx := float(door[0]) - 0.35
		_box(Vector3(lx, 1.95, hd + 0.1), Vector3(0.05, 0.05, 0.25), METAL, IRON)
		_box(Vector3(lx, 1.8, hd + 0.2), Vector3(0.14, 0.2, 0.14), METAL, Color(0.35, 0.35, 0.37))
		_glow(Vector3(lx, 1.8, hd + 0.2), Vector3(0.1, 0.14, 0.1), Color(1.0, 0.78, 0.4))
	# Window boxes with flowers (where it has windows).
	if not open and top >= 2.2 and kind != "archer_tower":
		_part = "upper"
		var y := minf(1.75, top - 0.6) - 0.5
		for side in [-1.0, 1.0]:
			var x: float = side * (hw + 0.14)
			_box(Vector3(x, y, 0.0), Vector3(0.22, 0.18, 0.8), WOOD, DARK)
			for k in 4:
				var col: Color = [Color(0.85, 0.2, 0.25), Color(0.95, 0.85, 0.3), Color(0.55, 0.3, 0.75), Color(0.95, 0.5, 0.2)][k]
				_box(Vector3(x, y + 0.14, -0.3 + k * 0.2), Vector3(0.14, 0.1, 0.12), PROPS, col)
	if kind == "archer_tower":
		# Torches either side of the door (2); a pennant on the parapet (3).
		_part = "lower"
		for sx in [-1.0, 1.0]:
			_box(Vector3(sx * 0.95, 1.7, hd + 0.08), Vector3(0.06, 0.4, 0.06), WOOD, DARK)
			_glow(Vector3(sx * 0.95, 1.95, hd + 0.08), Vector3(0.1, 0.14, 0.1), Color(1.0, 0.6, 0.2))
	if _level >= 3:
		var look := float(p["lookout"][0]) if p.has("lookout") else 0.0
		# Dressed stone over the lower walls (stone buildings: their corners in brick).
		_part = "lower"
		if not stone:
			for r in [[-hw - 0.05, -hd - 0.05, hw + 0.05, -hd + 0.01], [-hw - 0.05, -hd - 0.05, -hw + 0.01, hd + 0.05], [hw - 0.01, -hd - 0.05, hw + 0.05, hd + 0.05]]:
				_box(Vector3((r[0] + r[2]) * 0.5, 0.92, (r[1] + r[3]) * 0.5), Vector3(r[2] - r[0], 0.8, r[3] - r[1]), ROCK, Color(0.8, 0.78, 0.74))
		# Quoins up the corners.
		var corner_top := top if look == 0.0 else look + 0.9
		for x in [-hw, hw]:
			for z in [-hd, hd]:
				var n := int((corner_top - 0.5) / 0.36)
				for i in n:
					var yy := 0.6 + i * 0.36
					_part = "lower" if yy < CUT else "upper"
					var long := i % 2 == 0
					_box(Vector3(x + signf(x) * 0.02 - signf(x) * (0.18 if long else 0.1), yy, z + signf(z) * 0.02 - signf(z) * (0.1 if long else 0.18)),
						Vector3(0.36 if long else 0.2, 0.3, 0.2 if long else 0.36), ROCK if not stone else BRICK, Color(0.86, 0.84, 0.8) if not stone else Color(0.82, 0.62, 0.52))
		# Banners either side of the door (not on the open sheds' fronts: on their sides).
		_part = "upper"
		if not open:
			var door2: Array = p["door"]
			for bx in [float(door2[0]) - 0.75, float(door2[1]) + 0.75]:
				if absf(bx) < hw - 0.3:
					_box(Vector3(bx, minf(top, 2.6) - 0.1, hd + 0.08), Vector3(0.5, 0.06, 0.06), WOOD, DARK)
					_box(Vector3(bx, minf(top, 2.6) - 0.7, hd + 0.06), Vector3(0.44, 1.1, 0.03), CLOTH, BANNER)
					_box(Vector3(bx, minf(top, 2.6) - 0.6, hd + 0.08), Vector3(0.16, 0.16, 0.02), PROPS, GOLDEN)
		else:
			for sx in [-1.0, 1.0]:
				_box(Vector3(sx * (hw + 0.05), 2.0, 0.6), Vector3(0.03, 1.1, 0.44), CLOTH, BANNER)
		if p.has("ridge") and str(p["roof"]) == "gable":
			_box(Vector3(0, float(p["ridge"]) + 0.45, 0), Vector3(0.06, 0.8, 0.06), METAL, IRON)   # the finial
			_box(Vector3(0.15, float(p["ridge"]) + 0.75, 0), Vector3(0.3, 0.2, 0.02), METAL, GOLDEN)
		if kind == "archer_tower":
			_box(Vector3(hw - 0.15, look + 1.6, -hd + 0.15), Vector3(0.05, 1.6, 0.05), WOOD, DARK)
			_box(Vector3(hw - 0.45, look + 2.15, -hd + 0.15), Vector3(0.6, 0.4, 0.02), CLOTH, BANNER)
	_part = keep


## The inside, against the walls, above head height or within the furniture.
func _upgrade_inside(kind: String, p: Dictionary, hw: float, hd: float) -> void:
	var keep := _part
	_part = "decor"
	var f := Plans.FLOOR_Y
	var w := hw - Plans.WALL - 0.03   # the inside face of the side walls
	var b := -hd + Plans.WALL + 0.03  # ... of the back wall
	var l3 := _level >= 3
	match kind:
		"house":
			_wall_shelf(Vector3(-w + 0.15, f + 1.45, 0.8), 0.9, false)
			_sconce(Vector3(-0.2, f + 1.7, b + 0.1))
			_herbs(Vector3(1.3, 2.25, -0.18))
			_box(Vector3(1.0, f + 0.83, -0.25), Vector3(0.24, 0.02, 0.24), PROPS, Color(0.78, 0.74, 0.66))   # a plate on the table
			if l3:
				_tapestry(Vector3(w - 0.02, f + 1.55, 0.6), false, Color(0.25, 0.32, 0.55))
				_sconce(Vector3(2.3, f + 1.7, b + 0.1))
				_box(Vector3(1.6, f + 0.9, -0.1), Vector3(0.12, 0.2, 0.12), METAL, Color(0.7, 0.55, 0.3))   # a jug
				_candle(Vector3(1.9, f + 1.53, -1.95))   # on the mantel
				_candle(Vector3(1.6, f + 1.53, -1.95))
		"barracks":
			for z in [1.4, 2.0]:
				_wall_shield(Vector3(w, 1.9, z), Vector3.LEFT, Color(0.25, 0.3, 0.55))
			_banner_wall(Vector3(0, 2.2, b + 0.05), BANNER)
			_crate(Vector3(3.3, f + 0.55, 2.2), 0.4, 0.3)   # on the crates
			if l3:
				_chandelier(Vector3(0, 2.4, 0.75))
				for z in [-0.4, 0.2]:
					_wall_shield(Vector3(-w, 2.45, z + 1.4), Vector3.RIGHT, Color(0.8, 0.65, 0.25))   # (above the spear rack)
				_banner_wall(Vector3(-2.1, 2.2, b + 0.05), Color(0.2, 0.3, 0.55))
				_banner_wall(Vector3(2.1, 2.2, b + 0.05), Color(0.2, 0.3, 0.55))
		"workbench":
			for i in 3:
				_box(Vector3(-0.9 + i * 0.9, f + 1.55, b + 0.05), Vector3(0.5, 0.04, 0.03), METAL, IRON)   # saws on the back wall
			_box(Vector3(-2.3, f + 1.0, 0.95), Vector3(0.1, 0.1, 1.2), WOOD, OAK)   # planks on the stack
			if l3:
				_wall_shelf(Vector3(0.0, f + 1.9, b + 0.2), 2.4, true)
				_lantern(Vector3(0, 2.45, -0.8))
				_box(Vector3(-0.6, f + 0.98, -1.75), Vector3(0.3, 0.12, 0.18), METAL, Color(0.5, 0.5, 0.52))   # a vice on the bench
		"forge":
			_box(Vector3(-1.6, 2.3, -1.6), Vector3(1.8, 0.5, 1.0), BRICK, Color(0.78, 0.62, 0.55))   # a hood over the hearth (above head height)
			for i in 4:
				_box(Vector3(-0.3 + i * 0.35, f + 1.6, b + 0.05), Vector3(0.05, 0.5, 0.04), METAL, IRON)   # tongs on the back wall
			if l3:
				for i in 3:   # swords on a wall rack
					_box(Vector3(w, f + 1.5, -0.6 + i * 0.35), Vector3(0.04, 0.9, 0.06), METAL, Color(0.86, 0.86, 0.9))
				_box(Vector3(2.3, f + 0.75, 1.0), Vector3(0.5, 0.06, 0.5), METAL, IRON)   # bars on the ore crate
				_lantern(Vector3(0.6, 2.45, 0.2))
		"smokehouse":
			for i in 3:
				_box(Vector3(-1.45, f + 1.28, -1.0 + i * 0.5), Vector3(0.16, 0.3, 0.12), PROPS, Color(0.6, 0.28, 0.2))
				_box(Vector3(1.45, f + 1.28, -1.0 + i * 0.5), Vector3(0.16, 0.3, 0.12), PROPS, Color(0.6, 0.28, 0.2))
			if l3:
				for i in 5:   # sausages hung from the beam, over the racks
					_box(Vector3(-1.45, f + 1.9, -1.2 + i * 0.4), Vector3(0.05, 0.35, 0.05), PROPS, Color(0.55, 0.22, 0.15))
					_box(Vector3(1.45, f + 1.9, -1.2 + i * 0.4), Vector3(0.05, 0.35, 0.05), PROPS, Color(0.55, 0.22, 0.15))
				_barrel(Vector3(1.45, f, 0.7), 0.2, 0.55)
		"vault":
			for x in ([] if Plans.use_production else [-1.95, 1.95]):   # (Phase 14E: no gold but the gold inside)
				for i in 3:
					_cyl(Vector3(x, f + 1.1, -1.6 + i * 0.6), 0.08, 0.05, METAL, GOLDEN, 8)   # gold on the shelves
			if l3:
				_banner_wall(Vector3(0, 2.0, b + 0.05), BANNER)
				_sconce(Vector3(-0.9, f + 1.6, b + 0.1))
				_sconce(Vector3(0.9, f + 1.6, b + 0.1))
				for i in (0 if Plans.use_production else 5):
					_cyl(Vector3(-0.5 + i * 0.25, f + 0.31, -1.35), 0.07, 0.03, METAL, GOLDEN, 8)   # coins on the plinth
		"tent":
			_chest(Vector3(1.45, f, 1.2), -PI / 2)
			if l3:
				_rug(Vector3(0, 0, -0.2), 1.1, 2.6, BANNER)
				_lantern(Vector3(0, 2.2, 0.2))
		"archer_tower":
			for i in 4:
				_cyl(Vector3(-1.28 + (i % 2) * 0.1, f + 1.05, -1.28 + (i / 2) * 0.1), 0.012, 0.6, WOOD, OAK, 4)   # more arrows
			_wall_shield(Vector3(w, 1.7, -0.1), Vector3.LEFT, Color(0.25, 0.3, 0.55))
			if l3:
				_sconce(Vector3(0.0, f + 1.8, b + 0.1))
				_crate(Vector3(1.2, f + 0.55, 1.1), 0.4, 0.4)
	_part = keep


func _wall_shelf(at: Vector3, length: float, along_x: bool) -> void:
	var s := Vector3(length, 0.04, 0.26) if along_x else Vector3(0.26, 0.04, length)
	_box(at, s, FURNITURE, OAK)
	for i in 4:
		var o := Vector3(-length * 0.35 + i * length * 0.23, 0.12, 0) if along_x else Vector3(0, 0.12, -length * 0.35 + i * length * 0.23)
		var col: Color = [Color(0.72, 0.45, 0.3), Color(0.55, 0.62, 0.5), Color(0.88, 0.82, 0.66), Color(0.6, 0.5, 0.42)][i]
		_cyl(at + o, 0.07, 0.2, PROPS, col, 8)


func _sconce(at: Vector3) -> void:
	_box(at + Vector3(0, -0.12, 0), Vector3(0.08, 0.06, 0.12), METAL, IRON)
	_candle(at + Vector3(0, -0.09, 0))


func _herbs(at: Vector3) -> void:
	for i in 4:
		_box(at + Vector3(-0.3 + i * 0.2, 0, 0), Vector3(0.08, 0.3, 0.08), CLOTH, Color(0.45, 0.6, 0.3).darkened(i * 0.08))


func _tapestry(at: Vector3, along_x: bool, col: Color) -> void:
	_box(at, Vector3(1.2, 1.0, 0.03) if along_x else Vector3(0.03, 1.0, 1.2), CLOTH, col)
	_box(at + Vector3(0, 0.52, 0), Vector3(1.3, 0.05, 0.05) if along_x else Vector3(0.05, 0.05, 1.3), WOOD, DARK)


func _banner_wall(at: Vector3, col: Color) -> void:
	_box(at + Vector3(0, 0.45, 0), Vector3(0.7, 0.05, 0.05), WOOD, DARK)
	_box(at, Vector3(0.6, 0.9, 0.03), CLOTH, col)
	_box(at + Vector3(0, 0.1, 0.02), Vector3(0.2, 0.2, 0.02), PROPS, GOLDEN)


func _chandelier(at: Vector3) -> void:
	_box(at + Vector3(0, 0.25, 0), Vector3(0.03, 0.5, 0.03), METAL, IRON)
	_cyl(at, 0.45, 0.04, METAL, IRON, 12)
	for i in 6:
		var a := TAU * i / 6.0
		_candle(at + Vector3(cos(a) * 0.42, 0.02, sin(a) * 0.42))


## A small building's additions at level `lv`.
func _trim_build(kind: String, lv: int) -> void:
	var l3 := lv >= 3
	match kind:
		"wood_wall":
			_box(Vector3(0, 1.05, -0.2), Vector3(1.0, 0.1, 0.08), WOOD, DARK)   # a rail behind
			_slab(Vector3(-0.42, 0.2, -0.2), Vector3(0.42, 1.0, -0.2), 0.08, 0.08, WOOD, DARK)   # a brace
			if l3:
				for y in [0.45, 1.35]:
					_box(Vector3(0, y, 0.0), Vector3(1.02, 0.07, 0.34), METAL, Color(0.3, 0.3, 0.32))
		"stone_wall":
			for y in [0.6, 1.2]:
				_box(Vector3(0, y, 0.0), Vector3(1.02, 0.05, 1.22), ROCK, Color(0.6, 0.58, 0.54))
			if l3:
				for x in [-0.33, 0.33]:
					_box(Vector3(x, 2.45, 0.0), Vector3(0.3, 0.32, 1.0), ROCK, STONE)   # merlons
		"gate", "oil_gate":
			for y in [0.45, 1.25]:
				_box(Vector3(0, y, 0.06), Vector3(0.84, 0.1, 0.05), WOOD, DARK)
			if l3:
				for x in [-0.3, 0.0, 0.3]:
					_box(Vector3(x, 0.8, 0.09), Vector3(0.06, 1.2, 0.03), METAL, Color(0.3, 0.3, 0.32))
				for x in [-0.45, 0.45]:
					_box(Vector3(x, 2.25, 0), Vector3(0.05, 0.5, 0.05), WOOD, DARK)
					_box(Vector3(x, 2.35, 0.05), Vector3(0.3, 0.3, 0.02), CLOTH, BANNER)
		"torch_post":
			for y in [1.75, 2.2]:
				_box(Vector3(0, y, 0), Vector3(0.36, 0.03, 0.36), METAL, Color(0.3, 0.3, 0.32))
			for x in [-0.17, 0.17]:
				for z in [-0.17, 0.17]:
					_box(Vector3(x, 1.97, z), Vector3(0.03, 0.45, 0.03), METAL, Color(0.3, 0.3, 0.32))   # a lantern cage
			if l3:
				_cyl(Vector3(0, 0.2, 0), 0.32, 0.4, ROCK, STONE, 8)   # a stone footing
		"beacon":
			_cyl(Vector3(0, 2.1, 0), 0.52, 0.06, METAL, Color(0.3, 0.3, 0.32), 10)
			if l3:
				for a in [0.0, PI]:
					_box(Vector3(cos(a) * 0.68, 1.4, sin(a) * 0.68), Vector3(0.05, 1.6, 0.05), WOOD, DARK)
					_box(Vector3(cos(a) * 0.68 + 0.2, 1.9, sin(a) * 0.68), Vector3(0.36, 0.5, 0.02), CLOTH, BANNER)
		"chest":
			for x in [-0.25, 0.25]:
				_box(Vector3(x, 0.32, 0), Vector3(0.05, 0.6, 0.6), METAL, Color(0.3, 0.3, 0.32))
			if l3:
				_box(Vector3(0, 0.42, 0.29), Vector3(0.16, 0.18, 0.03), METAL, GOLDEN)   # a lock plate
				for x in [-0.38, 0.38]:
					_box(Vector3(x, 0.32, 0), Vector3(0.05, 0.6, 0.6), METAL, GOLDEN)
		"field":
			for s in [-1.0, 1.0]:   # a low fence along two sides
				_box(Vector3(0, 0.35, s * 0.48), Vector3(1.0, 0.05, 0.04), WOOD, DARK)
				for x in [-0.45, 0.0, 0.45]:
					_box(Vector3(x, 0.22, s * 0.48), Vector3(0.05, 0.44, 0.05), WOOD, DARK)
			if l3:
				_box(Vector3(0.38, 0.7, -0.38), Vector3(0.05, 1.4, 0.05), WOOD, DARK)   # a scarecrow
				_box(Vector3(0.38, 1.1, -0.38), Vector3(0.6, 0.05, 0.05), WOOD, DARK)
				_box(Vector3(0.38, 1.0, -0.38), Vector3(0.28, 0.4, 0.14), CLOTH, Color(0.55, 0.4, 0.25))
				_cyl(Vector3(0.38, 1.35, -0.38), 0.18, 0.1, CLOTH, Color(0.8, 0.68, 0.4), 8)   # its straw hat
		"dock":
			for x in [-0.5, 0.5]:
				_cyl(Vector3(x, 0.55, 1.75), 0.07, 0.6, WOOD, DARK, 6)   # mooring posts
			if l3:
				_crate(Vector3(0.3, 0.26, 0.0), 0.4, 0.2)
				_barrel(Vector3(-0.3, 0.26, 0.3), 0.18, 0.45)
				_box(Vector3(-0.45, 1.3, -0.2), Vector3(0.08, 2.1, 0.08), WOOD, DARK)   # a little crane
				_box(Vector3(-0.2, 2.3, -0.2), Vector3(0.6, 0.07, 0.07), WOOD, DARK)
		"spike_trap":
			for x in [-0.42, 0.42]:
				_box(Vector3(x, 0.08, 0), Vector3(0.06, 0.08, 0.9), METAL, Color(0.3, 0.3, 0.32))
			if l3:
				for i in 4:
					_box(Vector3(-0.3 + i * 0.2, 0.25, 0.42), Vector3(0.04, 0.3, 0.04), METAL, IRON)
					_box(Vector3(-0.3 + i * 0.2, 0.25, -0.42), Vector3(0.04, 0.3, 0.04), METAL, IRON)


## Scaffolding round a room of `kind` (or a one-tile building: "").
func _scaffold_build(kind: String) -> void:
	var hw := 0.75
	var hd := 0.75
	var top := 2.4
	var door := [-0.5, 0.5]
	var open_front := false
	if kind != "":
		var p: Dictionary = Plans.plan(kind)
		hw = float(p["size"][0]) * 0.5 + 0.5
		hd = float(p["size"][1]) * 0.5 + 0.5
		top = minf(float(p["height"]) + 0.5, 3.6) if not p.get("canvas", false) else 2.4
		door = p["door"]
		open_front = p.get("open_front", false)
	var dx0 := float(door[0]) - 0.6
	var dx1 := float(door[1]) + 0.6
	var poles := []
	for side in [-1.0, 1.0]:
		var n := maxi(2, int(hd * 2.0 / 1.8) + 1)
		for i in n:
			poles.append(Vector2(side * hw, -hd + i * hd * 2.0 / (n - 1)))
	var nx := maxi(2, int(hw * 2.0 / 1.8) + 1)
	for i in nx:
		var x := -hw + i * hw * 2.0 / (nx - 1)
		poles.append(Vector2(x, -hd))
		if open_front or x < dx0 or x > dx1:
			if not open_front:
				poles.append(Vector2(x, hd))
	for q in poles:
		_box(Vector3(q.x, top * 0.5, q.y), Vector3(0.08, top, 0.08), WOOD, Color(0.8, 0.68, 0.5))
	# Planks at two lifts: the back and the sides all along; the front either side of the door.
	for y in [1.3, top - 0.1]:
		_box(Vector3(0, y, -hd), Vector3(hw * 2.0, 0.05, 0.3), WOOD, Color(0.85, 0.72, 0.55))
		for side in [-1.0, 1.0]:
			_box(Vector3(side * hw, y, 0), Vector3(0.3, 0.05, hd * 2.0), WOOD, Color(0.85, 0.72, 0.55))
		if not open_front:
			for seg in [[-hw, dx0], [dx1, hw]]:
				if seg[1] - seg[0] > 0.2:
					_box(Vector3((seg[0] + seg[1]) * 0.5, y, hd), Vector3(seg[1] - seg[0], 0.05, 0.3), WOOD, Color(0.85, 0.72, 0.55))
	# Braces along the back and a ladder at one side.
	_slab(Vector3(-hw, 0.1, -hd - 0.05), Vector3(hw * 0.2, top - 0.2, -hd - 0.05), 0.06, 0.06, WOOD, Color(0.75, 0.62, 0.45))
	for s in [-0.2, 0.2]:
		_box(Vector3(-hw - 0.25, top * 0.5, s), Vector3(0.05, top, 0.05), WOOD, OAK)
	for i in int(top / 0.35):
		_box(Vector3(-hw - 0.25, 0.3 + i * 0.35, 0), Vector3(0.05, 0.04, 0.42), WOOD, OAK)
	# Timber and stone by the back corners.
	_logs(Vector3(hw + 0.7, 0.0, -hd + 0.3), 5, true)
	for i in 6:
		_box(Vector3(-hw - 0.6 + (i % 3) * 0.32, 0.14 + (i / 3) * 0.28, -hd - 0.5), Vector3(0.3, 0.26, 0.3), ROCK, STONE)


# ---------- Phase 14D: walls and gates ----------

var _step_side := Vector2i(1, 1)
## The wall-walk's heights (metres above the wall's foot): a palisade's
## fighting step, a stone wall's coping and its walkway (level 2 and up).
## (Taller walls: a palisade's logs PALI_H, a stone wall to COPING_TOP, a
## gate's posts GATE_H; the fighting step high enough to look over the points.)
const PALI_H := 2.4
const STEP_TOP := 1.45
const COPING_TOP := 2.6
const WALKWAY_TOP := 2.66
const GATE_H := 3.1
## A palisade's fighting step: how far its middle line is from the logs'.
const STEP_OFF := 0.38

const DIRS := [[1, Vector3(0, 0, -1)], [2, Vector3(1, 0, 0)], [4, Vector3(0, 0, 1)], [8, Vector3(-1, 0, 0)]]
const LOG := Color(0.62, 0.45, 0.3)
const LOG_DARK := Color(0.5, 0.36, 0.24)
const WALL_STONE := Color(0.78, 0.76, 0.72)


## The arms a piece reaches out along: its joined sides, or a straight east-west
## run when it stands alone (as a lone wall always has), or both ways along a
## single neighbour (an end continues straight).
static func _arms(mask: int) -> Array:
	var out := []
	for d in DIRS:
		if mask & int(d[0]):
			out.append(d[1])
	if out.is_empty():
		return [Vector3(1, 0, 0), Vector3(-1, 0, 0)]
	if out.size() == 1:
		out.append(-(out[0] as Vector3))
	return out


func _defence_build(kind: String, mask: int, lv: int) -> void:
	match kind:
		"wood_wall":
			_palisade(mask, lv)
		"stone_wall":
			_stone_wall(mask, lv)
		"gate", "oil_gate":
			_gatehouse(kind, mask, lv)


## A palisade of sharpened logs: a post where its arms meet, logs along each
## arm, a rail behind, and a fighting step (a plank walkway on posts) on one
## side, the wall-walk (its side chosen by the game: the inside of what the
## wall encloses). Level 2: braces; level 3: iron bands and iron-shod points.
func _palisade(mask: int, lv: int) -> void:
	var arms := _arms(mask)
	_cyl(Vector3(0, (PALI_H + 0.36) * 0.5, 0), 0.14, PALI_H + 0.36, WOOD, LOG_DARK, 8)   # the post at the joint
	_box(Vector3(0, PALI_H + 0.42, 0), Vector3(0.14, 0.16, 0.14), WOOD, LOG_DARK, Basis(Vector3.UP, PI / 4))
	for a in arms:
		var d: Vector3 = a
		var side := Vector3(d.z, 0, -d.x)   # (the same side for opposite arms: one rail line)
		if side.x < 0.0 or side.z < 0.0:
			side = -side
		for i in 2:
			var t := 0.125 + i * 0.25
			var h := PALI_H + 0.1 * ((i + int(absf(d.x) > 0.5)) % 2)
			_cyl(d * t + Vector3(0, h * 0.5, 0), 0.12, h, WOOD, LOG.darkened(0.05 * i), 7)
			_box(d * t + Vector3(0, h + 0.08, 0), Vector3(0.12, 0.16, 0.12), WOOD if lv < 3 else METAL, LOG if lv < 3 else Color(0.32, 0.32, 0.34), Basis(Vector3.UP, PI / 4))
		for ry in [PALI_H * 0.3, PALI_H * 0.75]:
			_box(d * 0.25 + side * 0.13 + Vector3(0, ry, 0), Vector3(0.5 * absf(d.x) + 0.08, 0.1, 0.5 * absf(d.z) + 0.08), WOOD, LOG_DARK)   # the rails
		if lv >= 3:
			for y in [PALI_H * 0.3, PALI_H * 0.8]:
				_box(d * 0.25 + Vector3(0, y, 0), Vector3(0.5 * absf(d.x) + 0.27 * absf(d.z), 0.06, 0.5 * absf(d.z) + 0.27 * absf(d.x)), METAL, Color(0.3, 0.3, 0.32))
	_fighting_step(arms, lv)


## The fighting step: a plank along each arm on the step's side, meeting at
## the joint's corner (STEP_OFF from the logs both ways), on posts; level 2
## and up, braced back to the logs. Its top is STEP_TOP.
func _fighting_step(arms: Array, lv: int) -> void:
	var q := Vector2(_step_side)
	var has_x := false
	var has_z := false
	for a in arms:
		has_x = has_x or absf((a as Vector3).x) > 0.5
		has_z = has_z or absf((a as Vector3).z) > 0.5
	var y := STEP_TOP - 0.025
	var spans := []   # [from, to] in the tile, along the step's middle line
	if not has_z:
		spans.append([Vector3(-0.5, y, q.y * STEP_OFF), Vector3(0.5, y, q.y * STEP_OFF)])
	elif not has_x:
		spans.append([Vector3(q.x * STEP_OFF, y, -0.5), Vector3(q.x * STEP_OFF, y, 0.5)])
	else:
		var joint := Vector3(q.x * STEP_OFF, y, q.y * STEP_OFF)
		for a in arms:
			var d: Vector3 = a
			var end := joint + Vector3(d.x * 0.5 - (joint.x if absf(d.x) > 0.5 else 0.0), 0, d.z * 0.5 - (joint.z if absf(d.z) > 0.5 else 0.0))
			spans.append([joint, end])
	for s in spans:
		var a0: Vector3 = s[0]
		var a1: Vector3 = s[1]
		var mid := (a0 + a1) * 0.5
		var len := a0.distance_to(a1) + 0.3
		var along_x := absf(a1.x - a0.x) > absf(a1.z - a0.z)
		if a0.distance_to(a1) < 0.02:
			continue
		_box(mid, Vector3(len if along_x else 0.3, 0.05, 0.3 if along_x else len), WOOD, OAK)   # the planks
		_box(mid + Vector3(0, -y * 0.5, 0), Vector3(0.07, y, 0.07), WOOD, LOG_DARK)   # a post under it
		if lv >= 2:
			var back := Vector3(-signf(mid.x) if not along_x else 0.0, 0, -signf(mid.z) if along_x else 0.0) * 0.25
			_slab(mid + Vector3(0, -y + 0.1, 0) - back * 0.2, mid + back + Vector3(0, 0.4, 0), 0.07, 0.07, WOOD, LOG_DARK)   # a brace


## A stone wall: a run of coursed stone along each arm, a pier where they
## meet (taller at a corner or junction), a coping on top. Level 2: a timber
## walkway along the top with a rail; level 3: battlements (merlons on both
## faces) and arrow slits.
func _stone_wall(mask: int, lv: int) -> void:
	var arms := _arms(mask)
	var straight := arms.size() == 2 and (arms[0] as Vector3).dot(arms[1]) < -0.9
	var pier_h := COPING_TOP - 0.1   # (Phase 14D wall-walk: flush with the coping, to walk over)
	_box(Vector3(0, pier_h * 0.5, 0), Vector3(0.92, pier_h, 0.92), ROCK, WALL_STONE.darkened(0.04))
	_box(Vector3(0, pier_h + 0.05, 0), Vector3(1.0, 0.1, 1.0), ROCK, Color(0.66, 0.64, 0.6))
	for a in arms:
		var d: Vector3 = a
		var along := Vector3(absf(d.x), 0, absf(d.z))
		var across := Vector3(absf(d.z), 0, absf(d.x))
		_box(d * 0.25 + Vector3(0, (COPING_TOP - 0.1) * 0.5, 0), along * 0.5 + across * 0.82 + Vector3(0, COPING_TOP - 0.1, 0), ROCK, WALL_STONE)
		for y in [0.6, 1.25, 1.9]:
			_box(d * 0.25 + Vector3(0, y, 0), along * 0.5 + across * 0.84 + Vector3(0, 0.04, 0), ROCK, Color(0.6, 0.58, 0.54))   # the courses
		_box(d * 0.25 + Vector3(0, COPING_TOP - 0.05, 0), along * 0.5 + across * 0.9 + Vector3(0, 0.1, 0), ROCK, Color(0.66, 0.64, 0.6))   # coping
		if lv >= 2:
			_box(d * 0.25 + Vector3(0, WALKWAY_TOP - 0.03, 0), along * 0.5 + across * 0.6 + Vector3(0, 0.05, 0), WOOD, OAK)   # the walkway
			for s in [-1.0, 1.0]:
				_box(d * 0.25 + across * 0.4 * s + Vector3(0, COPING_TOP + 0.35, 0), along * 0.5 + Vector3(0, 0.05, 0.0) + across * 0.05, WOOD, LOG_DARK)   # its rail
				_box(d * 0.45 + across * 0.4 * s + Vector3(0, COPING_TOP + 0.2, 0), Vector3(0.05, 0.32, 0.05), WOOD, LOG_DARK)
		if lv >= 3:
			for s in [-1.0, 1.0]:
				for t in [0.15, 0.4]:
					_box(d * t + across * 0.38 * s + Vector3(0, COPING_TOP + 0.22, 0), along * 0.16 + across * 0.14 + Vector3(0, 0.44, 0), ROCK, WALL_STONE)   # merlons
				_box(d * 0.27 + across * 0.415 * s + Vector3(0, COPING_TOP * 0.6, 0), along * 0.07 + across * 0.02 + Vector3(0, 0.6, 0), ROCK, Color(0.12, 0.11, 0.1))   # an arrow slit
	if lv >= 3 and not straight:
		for x in [-0.36, 0.36]:
			for z in [-0.36, 0.36]:
				_box(Vector3(x, pier_h + 0.3, z), Vector3(0.22, 0.42, 0.22), ROCK, WALL_STONE)   # the pier's crown


## A gate: posts either side of its opening (along the wall it stands in), a
## lintel, the leaves hung separately (gate_leaf: they open). The oil gate:
## stone towers either side, a platform over the gate with the cauldron.
## Level 2: a heavier lintel and iron hinges; level 3: stone piers, merlons
## and banners. Its opening is 0.9 m clear, a whole tile's passage.
func _gatehouse(kind: String, mask: int, lv: int) -> void:
	var along_z := (mask & 2) == 0 and (mask & 8) == 0 and (mask & 5) != 0   # (a north-south wall: the gate runs along z)
	var b := Basis(Vector3.UP, PI / 2) if along_z else Basis()
	var oil := kind == "oil_gate"
	var post_w := 0.18 if lv < 3 else 0.32
	for s in [-1.0, 1.0]:
		var at := b * Vector3(s * (0.45 + post_w * 0.5), 0, 0)
		if lv < 3 and not oil:
			_cyl(at + Vector3(0, GATE_H * 0.5, 0), post_w * 0.6, GATE_H, WOOD, LOG_DARK, 8)
		else:
			_box(at + Vector3(0, (GATE_H + 0.4) * 0.5, 0), Vector3(post_w, GATE_H + 0.4, 0.42), ROCK, WALL_STONE, b)
		# Arms out to the walls beside it.
		for d in DIRS:
			if mask & int(d[0]):
				var dv: Vector3 = d[1]
				if absf(dv.dot(b * Vector3(1, 0, 0))) > 0.9 and dv.dot(at) > 0.0:
					_box(at + dv * 0.06 + Vector3(0, PALI_H * 0.5, 0), Vector3(0.12, PALI_H, 0.12), WOOD, LOG_DARK)
	_box(Vector3(0, GATE_H - 0.05 if lv < 2 else GATE_H, 0), Vector3(1.2 + post_w, 0.16 if lv < 2 else 0.26, 0.24), WOOD, LOG_DARK, b)   # the lintel
	if lv >= 2:
		for s in [-1.0, 1.0]:
			for y in [0.45, 2.3]:
				_box(b * Vector3(s * 0.45, y, 0.13), Vector3(0.12, 0.06, 0.03), METAL, Color(0.3, 0.3, 0.32), b)   # hinges
	if oil:
		for s in [-1.0, 1.0]:
			_box(b * Vector3(s * 0.72, (GATE_H + 0.6) * 0.5, 0), Vector3(0.36, GATE_H + 0.6, 0.5), ROCK, Color(0.7, 0.68, 0.62), b)   # the towers
		_box(Vector3(0, GATE_H + 0.4, 0), Vector3(1.8, 0.2, 0.6), ROCK, Color(0.64, 0.62, 0.58), b)
		_cyl(Vector3(0, GATE_H + 0.65, 0), 0.2, 0.3, METAL, Color(0.2, 0.2, 0.22), 10)   # the cauldron
		_glow(Vector3(0, GATE_H + 0.8, 0), Vector3(0.3, 0.03, 0.3), Color(1.0, 0.55, 0.15))
	if lv >= 3:
		var top := GATE_H + 0.75 if oil else GATE_H + 0.4
		for s in [-1.0, 1.0]:
			for k in 2:
				_box(b * Vector3(s * (0.55 + k * 0.25), top + 0.18, 0), Vector3(0.18, 0.36, 0.3), ROCK, WALL_STONE, b)   # merlons
			_box(b * Vector3(s * 0.45, GATE_H * 0.7, 0.24), Vector3(0.3, 0.9, 0.02), CLOTH, BANNER, b)   # banners on the posts


## One leaf of a gate: planks on ledges with a brace. Level 2: a second brace;
## level 3: iron straps and studs.
func _leaf_build(kind: String, lv: int) -> void:
	var w := 0.46
	var h := GATE_H - 0.35
	for i in 3:
		_box(Vector3(0.08 + i * 0.155, h * 0.5 + 0.05, 0), Vector3(0.14, h, 0.05), WOOD, OAK.darkened(0.06 * (i % 2)))
	for y in [0.35, h - 0.3]:
		_box(Vector3(w * 0.5, y, 0.04), Vector3(w, 0.1, 0.04), WOOD, LOG_DARK)   # ledges
	_slab(Vector3(0.05, 0.4, 0.05), Vector3(w - 0.05, h - 0.35, 0.05), 0.07, 0.03, WOOD, LOG_DARK)
	if lv >= 2:
		_slab(Vector3(0.05, h * 0.5, 0.06), Vector3(w - 0.05, h - 0.35, 0.06), 0.06, 0.03, WOOD, LOG_DARK)
	if lv >= 3:
		for y in [0.6, h * 0.5 + 0.3, h - 0.15]:
			_box(Vector3(w * 0.5, y, 0.06), Vector3(w, 0.05, 0.02), METAL, Color(0.3, 0.3, 0.32))
		for i in 3:
			_box(Vector3(0.1 + i * 0.13, h * 0.5 - 0.1, 0.07), Vector3(0.04, 0.04, 0.02), METAL, IRON)



## Phase 14D: arrow slits in a tower's walls: in the guardroom (two a side,
## not the door's) and under the lookout; dark, narrow, splayed in a dressed
## stone surround.
func _arrow_slits(hw: float, hd: float, top: float, p: Dictionary) -> void:
	var keep := _part
	var look := float(p["lookout"][0]) if p.has("lookout") else top
	for y in [1.55, (top + look) * 0.5]:
		_part = "lower" if y < CUT else "upper"
		for spot in [[Vector3(-hw - 0.01, y, -0.5), Vector3(0.05, 0.6, 0.1)], [Vector3(-hw - 0.01, y, 0.6), Vector3(0.05, 0.6, 0.1)],
				[Vector3(hw + 0.01, y, -0.5), Vector3(0.05, 0.6, 0.1)], [Vector3(hw + 0.01, y, 0.6), Vector3(0.05, 0.6, 0.1)],
				[Vector3(-0.6, y, -hd - 0.01), Vector3(0.1, 0.6, 0.05)], [Vector3(0.6, y, -hd - 0.01), Vector3(0.1, 0.6, 0.05)]]:
			var at: Vector3 = spot[0]
			var s: Vector3 = spot[1]
			_box(at, s + Vector3(0.12, 0.16, 0.12) * Vector3(1.0 if s.x > 0.08 else 0.0, 1, 1.0 if s.z > 0.08 else 0.0) + Vector3(0.01, 0, 0.01), ROCK, Color(0.88, 0.86, 0.82))   # the surround
			_box(at + at.normalized() * 0.0 + Vector3(signf(at.x) * 0.01 if absf(at.x) > hw * 0.9 else 0.0, 0, signf(at.z) * 0.01 if absf(at.z) > hd * 0.9 else 0.0), s, ROCK, Color(0.08, 0.07, 0.06))   # the slit
	_part = keep


# ---------- Phase 14E: production buildings ----------

const COIN := Color(1.0, 0.8, 0.3)
const SOOT := Color(0.25, 0.23, 0.22)


## The production buildings' equipment and signs (Plans.PRODUCTION_SOLIDS
## are the parts you can't walk through), more of it at higher levels.
func _production(kind: String, p: Dictionary, hw: float, hd: float) -> void:
	var keep := _part
	var f := Plans.FLOOR_Y
	var w := hw - Plans.WALL - 0.03
	var b := -hd + Plans.WALL + 0.03
	var top := float(p["height"])
	match kind:
		"forge":
			_part = "decor"
			# The weapon rack on the right wall: finished blades and spears.
			for z in [-0.9, 0.3]:
				_box(Vector3(2.5, f + 0.8, z), Vector3(0.08, 1.6, 0.08), WOOD, DARK)
			for y in [0.35, 1.25]:
				_box(Vector3(2.5, f + y, -0.3), Vector3(0.12, 0.06, 1.3), WOOD, DARK)
			var blades := 2 + _level
			for i in blades:
				var z := -0.75 + i * (1.05 / maxf(blades - 1, 1))
				_box(Vector3(2.47, f + 0.9, z), Vector3(0.03, 0.85, 0.06), METAL, Color(0.86, 0.86, 0.9))   # a blade
				_box(Vector3(2.47, f + 0.42, z), Vector3(0.05, 0.05, 0.16), METAL, IRON)                    # its guard
				_box(Vector3(2.47, f + 0.3, z), Vector3(0.04, 0.2, 0.04), WOOD, DARK)                       # its grip
			_wall_shield(Vector3(w, f + 1.95, -0.3), Vector3.LEFT, Color(0.55, 0.5, 0.42))
			# The grindstone, front left.
			_box(Vector3(-2.12, f + 0.25, 1.6), Vector3(0.5, 0.5, 0.5), WOOD, DARK)
			_cyl(Vector3(-2.12, f + 0.72, 1.6), 0.3, 0.09, ROCK, Color(0.6, 0.58, 0.54), 14, true)
			_box(Vector3(-1.85, f + 0.72, 1.6), Vector3(0.22, 0.04, 0.04), METAL, IRON)   # its crank
			_box(Vector3(-2.12, f + 0.42, 1.88), Vector3(0.4, 0.08, 0.12), WOOD, OAK)     # the treadle
			# On the anvil: a bar at red heat and the hammer.
			_glow(Vector3(0.62, f + 0.82, -0.2), Vector3(0.34, 0.035, 0.05), Color(1.0, 0.42, 0.1))
			# Charcoal by the hearth, horseshoes and tools on the left wall.
			_cyl(Vector3(-0.3, f + 0.2, -1.95), 0.2, 0.4, CLOTH, SOOT, 8)
			for i in (2 + _level):
				_box(Vector3(-w, f + 1.85, -0.6 + i * 0.22), Vector3(0.03, 0.14, 0.12), METAL, Color(0.4, 0.4, 0.42))
			# The sign under the front beam: an anvil on a board.
			_part = "upper"
			_sign(Vector3(hw - 0.8, top - 0.5, hd - 0.12), Color(0.35, 0.35, 0.38), "anvil")
		"workbench":
			_part = "decor"
			# The chopping block with an axe in it.
			_cyl(Vector3(2.2, f + 0.25, 1.5), 0.26, 0.5, WOOD, DARK, 10)
			_box(Vector3(2.2, f + 0.6, 1.5), Vector3(0.05, 0.42, 0.05), WOOD, OAK, Basis(Vector3.FORWARD, 0.5))
			_box(Vector3(2.12, f + 0.48, 1.5), Vector3(0.14, 0.1, 0.03), METAL, IRON)
			# Cart wheels leaning on the right wall (finished work).
			for z in ([0.0, 0.5] if _level >= 2 else [0.25]):
				_wheel(Vector3(2.55, f + 0.46, z))
			# A plank on the sawhorse, a saw on it; shavings on the floor.
			_box(Vector3(0.5, f + 0.52, 0.6), Vector3(1.5, 0.05, 0.25), WOOD, OAK)
			_box(Vector3(0.9, f + 0.57, 0.62), Vector3(0.5, 0.02, 0.12), METAL, IRON)
			for i in 5:
				_box(Vector3(-0.8 + i * 0.37, f + 0.012, -0.95 + (i % 2) * 0.25), Vector3(0.3, 0.015, 0.18), CLOTH, Color(0.95, 0.85, 0.6))
			# Planks racked on the back wall, above the bench.
			for i in (2 + _level):
				_box(Vector3(0, f + 1.05 + i * 0.1, b + 0.08), Vector3(2.6, 0.04, 0.12), WOOD, OAK.darkened(0.05 * (i % 2)))
			_part = "upper"
			_sign(Vector3(hw - 0.8, top - 0.5, hd - 0.12), OAK, "saw")
		"smokehouse":
			_part = "decor"
			# Hams on hooks from a beam over the fire.
			_box(Vector3(0, 2.05, -0.65), Vector3(1.2, 0.08, 0.08), WOOD, DARK)
			for i in (2 + mini(_level, 2)):
				var x := -0.42 + i * (0.84 / maxf(1 + mini(_level, 2), 1))
				_box(Vector3(x, 1.95, -0.65), Vector3(0.02, 0.15, 0.02), METAL, IRON)
				_cyl(Vector3(x, 1.68, -0.65), 0.1, 0.36, PROPS, Color(0.55, 0.25, 0.17), 8)
			# Fish on the racks' top rails.
			for side in [-1.45, 1.45]:
				for i in 4:
					_box(Vector3(side, f + 1.55, -1.3 + i * 0.5), Vector3(0.04, 0.32, 0.1), PROPS, Color(0.7, 0.62, 0.45))
			# The salt barrel's lid and scoop; a second sack; firewood by the pit.
			_cyl(Vector3(-1.35, f + 0.72, 1.35), 0.27, 0.04, WOOD, DARK, 12)
			_box(Vector3(-1.3, f + 0.76, 1.3), Vector3(0.16, 0.04, 0.08), WOOD, OAK)
			_sack(Vector3(1.3, f, 1.4) + Vector3(0.0, 0.0, 0.0), Color(0.88, 0.86, 0.8))
			for i in 4:   # short split logs
				_cyl(Vector3(0.85, f + 0.08 + (i / 2) * 0.13, -1.55 + (i % 2) * 0.16), 0.07, 0.55, WOOD, DARK, 6, true)
			_part = "upper"
			_sign(Vector3(1.15, 1.75, hd + 0.04), Color(0.55, 0.25, 0.17), "ham", true)
		"vault":
			_part = "decor"
			# The counting desk: a ledger, scales and a stool.
			_table(Vector3(-1.75, f, 1.65), 0.8, 0.6, 0.8)
			_box(Vector3(-1.85, f + 0.85, 1.6), Vector3(0.36, 0.05, 0.26), CLOTH, Color(0.45, 0.2, 0.15))   # the ledger
			_box(Vector3(-1.85, f + 0.875, 1.6), Vector3(0.32, 0.01, 0.22), CLOTH, LINEN)
			_box(Vector3(-1.5, f + 0.95, 1.7), Vector3(0.03, 0.2, 0.03), METAL, Color(0.7, 0.55, 0.3))       # the scales
			_box(Vector3(-1.5, f + 1.05, 1.7), Vector3(0.3, 0.02, 0.02), METAL, Color(0.7, 0.55, 0.3))
			for s in [-1.0, 1.0]:
				_cyl(Vector3(-1.5 + s * 0.14, f + 0.98, 1.7), 0.06, 0.02, METAL, Color(0.7, 0.55, 0.3), 8)
			_cyl(Vector3(-1.75, f + 0.22, 1.1), 0.17, 0.44, WOOD, DARK, 8)   # the stool (in front of the desk)
			# The strongbox, front right.
			_chest(Vector3(1.75, f, 1.65))
			_box(Vector3(1.75, f + 0.35, 1.38), Vector3(0.12, 0.14, 0.03), METAL, Color(0.3, 0.3, 0.32))   # its lock
			_part = "upper"
			_sign(Vector3(1.15, 1.75, hd + 0.04), COIN, "coin", true)
	_part = keep


## A cart wheel standing in the y-z plane (its axle along x).
func _wheel(at: Vector3) -> void:
	_cyl(at, 0.45, 0.06, WOOD, DARK, 14, true)
	_cyl(at, 0.38, 0.065, WOOD, OAK, 14, true)
	_cyl(at, 0.08, 0.14, WOOD, DARK, 8, true)
	for i in 4:
		_box(at, Vector3(0.07, 0.74, 0.05), WOOD, DARK, Basis(Vector3.RIGHT, i * PI / 4.0))


## A trade sign: a board with its trade on it; hung from the beam above
## (two chains), or flat on the wall (`on_wall`, facing out along +z).
func _sign(at: Vector3, col: Color, what: String, on_wall := false) -> void:
	if not on_wall:
		for s in [-0.2, 0.2]:
			_box(at + Vector3(s, 0.28, 0), Vector3(0.02, 0.26, 0.02), METAL, IRON)
	_box(at, Vector3(0.62, 0.42, 0.04), WOOD, DARK)
	_box(at + Vector3(0, 0, 0.025), Vector3(0.54, 0.34, 0.01), FURNITURE, OAK)
	var o := at + Vector3(0, 0, 0.035)
	match what:
		"anvil":
			_box(o + Vector3(0, 0.05, 0), Vector3(0.3, 0.07, 0.01), METAL, col)
			_box(o + Vector3(0, -0.04, 0), Vector3(0.1, 0.12, 0.01), METAL, col)
			_box(o + Vector3(-0.06, -0.11, 0), Vector3(0.22, 0.04, 0.01), METAL, col)
		"saw":
			_box(o, Vector3(0.36, 0.08, 0.01), METAL, IRON)
			_box(o + Vector3(0.21, 0.02, 0), Vector3(0.08, 0.14, 0.01), WOOD, col.darkened(0.3))
		"ham":
			_cyl(o, 0.1, 0.02, PROPS, col, 10, false)
			_box(o + Vector3(0.12, 0.08, 0), Vector3(0.12, 0.03, 0.01), PROPS, LINEN)
		"coin":
			for i in 3:
				_box(o + Vector3(-0.12 + i * 0.12, -0.03 + (i % 2) * 0.06, 0), Vector3(0.1, 0.1, 0.01), METAL, col)


## Phase 14E: the treasury's gold at `tier` (see hoard()).
func _hoard_build(tier: int) -> void:
	var f := Plans.FLOOR_Y
	var plinth := f + 0.3
	# Tier 1: a stack of coins on the plinth.
	for i in 4:
		_cyl(Vector3(0.6, plinth + 0.015 + i * 0.03, -1.4), 0.07, 0.028, METAL, COIN, 10)
	if tier >= 2:
		for k in 2:
			var at := Vector3(-0.6 + k * 1.2, plinth, -1.38) if k == 0 else Vector3(0.45, plinth, -1.42)
			_cyl(at + Vector3(0, 0.03, 0), 0.16, 0.06, METAL, COIN, 10)
			_cyl(at + Vector3(0, 0.08, 0), 0.1, 0.05, METAL, COIN, 10)
	if tier >= 3:
		_cyl(Vector3(0, plinth + 0.56, -1.7), 0.3, 0.08, METAL, COIN, 12)   # a heap on the chest's lid
		_cyl(Vector3(0, plinth + 0.63, -1.7), 0.18, 0.07, METAL, COIN, 12)
		for x in [-1.95, 1.95]:
			for i in 2:
				_cyl(Vector3(x, f + 0.68, -1.3 + i * 0.7), 0.12, 0.26, CLOTH, Color(0.6, 0.5, 0.32), 8)   # bags of coin on the shelves
	if tier >= 4:
		for i in 6:
			_box(Vector3(1.5 + (i % 3) * 0.17, f + 0.6 + (i / 3) * 0.06, 1.62), Vector3(0.15, 0.055, 0.08), METAL, COIN)   # bars on the strongbox
