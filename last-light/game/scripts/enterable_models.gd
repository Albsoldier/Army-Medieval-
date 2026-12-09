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


static func meshes(kind: String) -> Dictionary:
	if not _cache.has(kind):
		var b = load("res://scripts/enterable_models.gd").new()
		b._build(kind)
		_cache[kind] = b._commit_all()
	return _cache[kind]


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
		if p.has("chimney"):
			var ch: Array = p["chimney"]
			_part = "upper"
			_box(Vector3(float(ch[0]), (top + float(p["ridge"]) + 1.0) * 0.5, float(ch[1])), Vector3(0.6, float(p["ridge"]) + 1.0 - top, 0.6), BRICK, Color(0.85, 0.7, 0.62))
			_part = "lower"
	_furnish(kind, p, hw, hd)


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
		_slab(eave, peak, hw * 2.0 + over * 2.0, 0.16, TILES, ROOF)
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
	_slab(Vector3(0, ridge, -hd - 0.3), Vector3(0, top, hd + 0.5), hw * 2.0 + 0.6, 0.16, TILES, ROOF)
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
