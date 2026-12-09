## Phase 14B (GRAPHICS_PHASE_14B_INTERIOR_DECORATIONS.md): what's inside the
## buildings, and a cutaway to see it from the game's own camera.
##
## Every building with walls (the cottages, the barracks, the smokehouse, the
## archer tower) is a closed model: from above you see its roof. The building
## you're at (its card shows) is drawn cut away instead: its model clipped
## below a height on its walls (made once per model and shared), and the
## furniture inside it. Buildings in the open (the workbench, the forge, the
## vault) get their gear set out around them, always shown, faded out by
## distance.
##
## All of it is original, made here from boxes and cylinders, on the village
## buildings' own material (shaders/village.gdshader): the Quaternius kits'
## wood, furniture, metal, props, cloth, brick and stone texture layers (CC0,
## already in the game), a vertex colour to tint each piece. One mesh per
## design (one draw call), plus one small unshaded mesh for what glows (a
## hearth's fire, embers, a candle). Nothing new is downloaded but this script.
extends RefCounted

const VILLAGE_MAT := "res://models/village/village.tres"
## The texture array's layers (tools/build_village_models.gd LAYERS).
const WOOD := 0
const PLASTER := 1
const ROCK := 2
const BRICK := 3
const UNEVEN := 4
const FURNITURE := 6
const METAL := 7
const PROPS := 8
const CLOTH := 9
const UV_SCALE := 1.6   # texture repeats per unit along a face

## How low each building is cut (its walls' height, about half), by its model.
const CUT := {"cottage_plaster": 0.46, "cottage_stone": 0.46, "barracks": 0.5, "smokehouse": 0.52,
	"cottage": 0.5, "archer_tower": 0.62}

static var _shells := {}    # mesh instance id + cut -> ArrayMesh
static var _decor := {}     # design -> ArrayMesh
static var _glows := {}     # design -> ArrayMesh
static var _glow_mat: StandardMaterial3D

# The mesh being made.
var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _uv := PackedVector2Array()
var _uv2 := PackedVector2Array()
var _c := PackedColorArray()
# Its glowing parts (unshaded, vertex coloured).
var _gv := PackedVector3Array()
var _gc := PackedColorArray()


# ---------- What the game asks for ----------

## Whether `design` (a model name, or a building kind for those in the open) has an inside to show.
static func has_inside(design: String) -> bool:
	return CUT.has(design)


## The building's model cut away below its cut height (made once per model, shared).
static func shell(mesh: Mesh, design: String) -> ArrayMesh:
	var cut: float = CUT.get(design, 0.5)
	var key := "%d:%s" % [mesh.get_instance_id(), cut]
	if not _shells.has(key):
		_shells[key] = _clip(mesh, cut)
	return _shells[key]


## The furniture for `design` (one mesh, on the village material), or null.
static func decor(design: String) -> ArrayMesh:
	if not _decor.has(design):
		var b = load("res://scripts/interiors.gd").new()
		if not b._furnish(design):
			_decor[design] = null
			_glows[design] = null
		else:
			_decor[design] = b._commit()
			_glows[design] = b._commit_glow()
	return _decor[design]


## What glows in `design` (a fire, embers, a candle), or null.
static func glow(design: String) -> ArrayMesh:
	decor(design)
	return _glows.get(design)


## Where `design`'s warm light hangs (for the room's light at night), or Vector3.INF.
static func light_at(design: String) -> Vector3:
	return {"cottage_plaster": Vector3(-0.3, 0.45, -0.35), "cottage_stone": Vector3(-0.3, 0.45, -0.35),
		"cottage": Vector3(-0.3, 0.5, -0.35), "barracks": Vector3(0.0, 0.55, 0.0), "smokehouse": Vector3(0, 0.35, 0),
		"archer_tower": Vector3(0, 0.6, 0)}.get(design, Vector3.INF)


# ---------- The cutaway ----------

## Keeps the parts of `mesh`'s first surface below `cut` (triangles crossing it
## are clipped along it), with every vertex attribute interpolated.
static func _clip(mesh: Mesh, cut: float) -> ArrayMesh:
	var a: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		idx.resize(verts.size())
		for i in verts.size():
			idx[i] = i
	var kinds := [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]
	var src := {}
	for k in kinds:
		if a[k] != null and (a[k] as Variant).size() > 0:
			src[k] = a[k]
	# (Plain arrays while collecting: a packed array in a dictionary is a copy
	# each time it's read, so appending to it there would be lost.)
	var out := {Mesh.ARRAY_VERTEX: []}
	for k in src:
		out[k] = []
	var t := 0
	while t + 2 < idx.size():
		var tri := [idx[t], idx[t + 1], idx[t + 2]]
		t += 3
		var below := 0
		for i in tri:
			if verts[i].y <= cut:
				below += 1
		if below == 0:
			continue
		# The triangle as points (attributes as weights of its corners), clipped.
		var poly := []
		for i in 3:
			poly.append({i: 1.0})
		var clipped := []
		for i in poly.size():
			var p: Dictionary = poly[i]
			var q: Dictionary = poly[(i + 1) % poly.size()]
			var py := _y(p, tri, verts)
			var qy := _y(q, tri, verts)
			if py <= cut:
				clipped.append(p)
			if (py <= cut) != (qy <= cut):
				var f := (cut - py) / (qy - py)
				var m := {}
				for c in p:
					m[c] = float(m.get(c, 0.0)) + float(p[c]) * (1.0 - f)
				for c in q:
					m[c] = float(m.get(c, 0.0)) + float(q[c]) * f
				clipped.append(m)
		for i in range(1, clipped.size() - 1):
			for w in [clipped[0], clipped[i], clipped[i + 1]]:
				_emit(out, src, w, tri, verts)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	for k in out:
		var packed = src[k].duplicate() if k != Mesh.ARRAY_VERTEX else PackedVector3Array()
		packed.resize(0)
		packed.append_array(out[k])
		arr[k] = packed
	var m := ArrayMesh.new()
	if (out[Mesh.ARRAY_VERTEX] as Array).is_empty():
		return m
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, mesh.surface_get_material(0))
	return m


static func _y(w: Dictionary, tri: Array, verts: PackedVector3Array) -> float:
	var y := 0.0
	for c in w:
		y += verts[tri[c]].y * float(w[c])
	return y


static func _emit(out: Dictionary, src: Dictionary, w: Dictionary, tri: Array, verts: PackedVector3Array) -> void:
	var p := Vector3.ZERO
	for c in w:
		p += verts[tri[c]] * float(w[c])
	(out[Mesh.ARRAY_VERTEX] as Array).append(p)
	for k in src:
		var arr = src[k]
		if k == Mesh.ARRAY_TANGENT:
			var tv := [0.0, 0.0, 0.0, 0.0]
			for c in w:
				for j in 4:
					tv[j] += float(arr[tri[c] * 4 + j]) * float(w[c])
			for j in 4:
				out[k].append(tv[j])
			continue
		var acc = null
		for c in w:
			var v = arr[tri[c]] * float(w[c])
			acc = v if acc == null else acc + v
		if k == Mesh.ARRAY_NORMAL:
			acc = (acc as Vector3).normalized()
		out[k].append(acc)


# ---------- Building pieces ----------

func _box(centre: Vector3, size: Vector3, layer: int, tint := Color.WHITE, yaw := 0.0) -> void:
	var h := size * 0.5
	var basis := Basis(Vector3.UP, yaw)
	# (normal, u axis, v axis) for each face.
	var faces := [[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
		[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.FORWARD, Vector3.UP],
		[Vector3.BACK, Vector3.LEFT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP]]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var c := n * h
		var hu := u * h
		var hv := v * h
		var pts := [c - hu - hv, c + hu - hv, c + hu + hv, c - hu + hv]
		var su := absf(u.dot(size))
		var sv := absf(v.dot(size))
		var uvs := [Vector2(0, sv), Vector2(su, sv), Vector2(su, 0), Vector2(0, 0)]
		for i in [0, 1, 2, 0, 2, 3]:
			_v.append(centre + basis * pts[i])
			_n.append(basis * n)
			_uv.append(uvs[i] * UV_SCALE + Vector2(centre.x + centre.z, centre.y) * 0.37)
			_uv2.append(Vector2(layer, 0))
			_c.append(tint)


## An upright cylinder (or a lying one, `lying`), `sides` sides.
func _cyl(centre: Vector3, r: float, h: float, layer: int, tint := Color.WHITE, sides := 8, lying := false, yaw := 0.0) -> void:
	var basis := Basis(Vector3.UP, yaw) * (Basis(Vector3.FORWARD, PI / 2.0) if lying else Basis())
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var p0 := Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0, sin(a1) * r)
		var n0 := Vector3(cos(a0), 0, sin(a0))
		var n1 := Vector3(cos(a1), 0, sin(a1))
		var lo := -h * 0.5
		var hi := h * 0.5
		var quad := [[p0 + Vector3(0, lo, 0), n0, Vector2(float(s) / sides, h)], [p1 + Vector3(0, lo, 0), n1, Vector2(float(s + 1) / sides, h)],
			[p1 + Vector3(0, hi, 0), n1, Vector2(float(s + 1) / sides, 0)], [p0 + Vector3(0, hi, 0), n0, Vector2(float(s) / sides, 0)]]
		for i in [0, 1, 2, 0, 2, 3]:
			_v.append(centre + basis * (quad[i][0] as Vector3))
			_n.append(basis * (quad[i][1] as Vector3))
			_uv.append(Vector2((quad[i][2] as Vector2).x * r * TAU, (quad[i][2] as Vector2).y) * UV_SCALE)
			_uv2.append(Vector2(layer, 0))
			_c.append(tint)
		# The ends.
		for end in [[hi, Vector3.UP], [lo, Vector3.DOWN]]:
			var y: float = end[0]
			var tri := [Vector3(0, y, 0), p0 + Vector3(0, y, 0), p1 + Vector3(0, y, 0)]
			if y < 0:
				tri = [tri[0], tri[2], tri[1]]
			for p in tri:
				_v.append(centre + basis * (p as Vector3))
				_n.append(basis * (end[1] as Vector3))
				_uv.append(Vector2(p.x, p.z) * UV_SCALE)
				_uv2.append(Vector2(layer, 0))
				_c.append(tint)


## Something that glows (unshaded): a flat-shaded box in `col`.
func _glowbox(centre: Vector3, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	for f in [[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.FORWARD, Vector3.UP],
			[Vector3.BACK, Vector3.LEFT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP]]:
		var n: Vector3 = f[0]
		var c: Vector3 = n * h
		var hu: Vector3 = (f[1] as Vector3) * h
		var hv: Vector3 = (f[2] as Vector3) * h
		var pts := [c - hu - hv, c + hu - hv, c + hu + hv, c - hu + hv]
		for i in [0, 1, 2, 0, 2, 3]:
			_gv.append(centre + pts[i])
			_gc.append(col)


func _commit() -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _v
	arr[Mesh.ARRAY_NORMAL] = _n
	arr[Mesh.ARRAY_TEX_UV] = _uv
	arr[Mesh.ARRAY_TEX_UV2] = _uv2
	arr[Mesh.ARRAY_COLOR] = _c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, load(VILLAGE_MAT))
	return m


func _commit_glow() -> ArrayMesh:
	if _gv.is_empty():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _gv
	arr[Mesh.ARRAY_COLOR] = _gc
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if _glow_mat == null:
		_glow_mat = StandardMaterial3D.new()
		_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow_mat.vertex_color_use_as_albedo = true
		_glow_mat.vertex_color_is_srgb = true
	m.surface_set_material(0, _glow_mat)
	return m


# ---------- Furniture ----------

const OAK := Color(0.95, 0.82, 0.7)
const DARK := Color(0.62, 0.5, 0.42)
const PALE := Color(1.0, 0.95, 0.88)
const IRON := Color(0.75, 0.75, 0.78)
const RED := Color(0.78, 0.2, 0.15)
const WOOL := Color(0.75, 0.62, 0.45)
const LINEN := Color(0.95, 0.92, 0.85)


func _floor(half_x: float, half_z: float, layer := WOOD, tint := DARK) -> void:
	_box(Vector3(0, 0.012, 0), Vector3(half_x * 2.0, 0.02, half_z * 2.0), layer, tint)


func _table(at: Vector3, w: float, d: float, h: float, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box(at + Vector3(0, h, 0), Vector3(w, 0.03, d), FURNITURE, OAK, yaw)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_box(at + b * Vector3(sx * (w * 0.5 - 0.03), h * 0.5, sz * (d * 0.5 - 0.03)), Vector3(0.03, h, 0.03), WOOD, DARK, yaw)


func _stool(at: Vector3, h := 0.13) -> void:
	_cyl(at + Vector3(0, h, 0), 0.045, 0.02, FURNITURE, OAK, 8)
	for i in 3:
		var a := TAU * i / 3.0
		_box(at + Vector3(cos(a) * 0.03, h * 0.5, sin(a) * 0.03), Vector3(0.015, h, 0.015), WOOD, DARK)


func _chair(at: Vector3, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box(at + Vector3(0, 0.13, 0), Vector3(0.1, 0.02, 0.1), FURNITURE, OAK, yaw)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_box(at + b * Vector3(sx * 0.04, 0.065, sz * 0.04), Vector3(0.015, 0.13, 0.015), WOOD, DARK, yaw)
	_box(at + b * Vector3(0, 0.21, -0.045), Vector3(0.1, 0.14, 0.015), FURNITURE, OAK, yaw)


## A bed against a wall: a frame, a straw mattress, a wool blanket, a linen pillow.
func _bed(at: Vector3, yaw := 0.0, blanket := WOOL) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box(at + Vector3(0, 0.06, 0), Vector3(0.24, 0.07, 0.44), WOOD, DARK, yaw)
	_box(at + b * Vector3(0, 0.12, -0.215), Vector3(0.24, 0.12, 0.025), FURNITURE, OAK, yaw)   # headboard
	_box(at + Vector3(0, 0.11, 0), Vector3(0.21, 0.035, 0.41), CLOTH, PALE, yaw)                # mattress
	_box(at + b * Vector3(0, 0.13, 0.05), Vector3(0.22, 0.012, 0.3), CLOTH, blanket, yaw)        # blanket
	_box(at + b * Vector3(0, 0.14, -0.16), Vector3(0.14, 0.03, 0.07), CLOTH, LINEN, yaw)         # pillow


## Two beds stacked (the barracks).
func _bunk(at: Vector3, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	_bed(at, yaw, Color(0.55, 0.22, 0.18))
	_box(at + Vector3(0, 0.3, 0), Vector3(0.24, 0.04, 0.44), WOOD, DARK, yaw)
	_box(at + Vector3(0, 0.335, 0), Vector3(0.21, 0.03, 0.41), CLOTH, PALE, yaw)
	_box(at + b * Vector3(0, 0.352, 0.05), Vector3(0.22, 0.01, 0.3), CLOTH, Color(0.55, 0.22, 0.18), yaw)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_box(at + b * Vector3(sx * 0.11, 0.2, sz * 0.21), Vector3(0.022, 0.4, 0.022), WOOD, DARK, yaw)


func _chest(at: Vector3, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box(at + Vector3(0, 0.06, 0), Vector3(0.2, 0.12, 0.12), FURNITURE, OAK, yaw)
	_box(at + Vector3(0, 0.125, 0), Vector3(0.21, 0.02, 0.13), WOOD, DARK, yaw)
	for sx in [-1, 1]:
		_box(at + b * Vector3(sx * 0.07, 0.065, 0), Vector3(0.012, 0.125, 0.132), METAL, IRON, yaw)


func _barrel(at: Vector3, r := 0.06, h := 0.16) -> void:
	_cyl(at + Vector3(0, h * 0.5, 0), r, h, WOOD, OAK, 10)
	for y in [0.2, 0.8]:
		_cyl(at + Vector3(0, h * y, 0), r + 0.004, 0.012, METAL, IRON, 10)


func _crate(at: Vector3, s := 0.12, yaw := 0.0) -> void:
	_box(at + Vector3(0, s * 0.5, 0), Vector3(s, s, s), PROPS, OAK, yaw)
	var b := Basis(Vector3.UP, yaw)
	for sx in [-1, 1]:
		_box(at + b * Vector3(sx * s * 0.5, s * 0.5, 0), Vector3(0.008, s * 1.02, s * 1.02), WOOD, DARK, yaw)


func _sack(at: Vector3, tint := WOOL) -> void:
	_cyl(at + Vector3(0, 0.05, 0), 0.045, 0.1, CLOTH, tint, 7)
	_cyl(at + Vector3(0, 0.105, 0), 0.02, 0.02, CLOTH, tint.darkened(0.2), 5)


## A shelf on a wall with jars, pots and a bundle on it.
func _shelf(at: Vector3, w: float, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	for y in [0.18, 0.34]:
		_box(at + Vector3(0, y, 0), Vector3(w, 0.015, 0.08), FURNITURE, OAK, yaw)
	for sx in [-1, 1]:
		_box(at + b * Vector3(sx * w * 0.5, 0.2, 0), Vector3(0.015, 0.4, 0.08), WOOD, DARK, yaw)
	var k := 0
	for y in [0.19, 0.35]:
		for i in 3:
			var x := -w * 0.35 + i * w * 0.35
			var col: Color = [Color(0.7, 0.45, 0.3), Color(0.55, 0.6, 0.5), Color(0.85, 0.8, 0.65)][(k + i) % 3]
			_cyl(at + b * Vector3(x, y + 0.03, 0), 0.02, 0.05, PROPS, col, 6)
		k += 1


func _rug(at: Vector3, w: float, d: float, tint: Color, yaw := 0.0) -> void:
	_box(at + Vector3(0, 0.026, 0), Vector3(w, 0.006, d), CLOTH, tint, yaw)


## A fireplace against a wall (its back to `yaw`'s -z): a stone hearth and
## breast, logs, and a fire (glowing).
func _fireplace(at: Vector3, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box(at + b * Vector3(0, 0.025, 0.02), Vector3(0.34, 0.05, 0.2), ROCK, PALE, yaw)                 # hearth
	for sx in [-1, 1]:
		_box(at + b * Vector3(sx * 0.14, 0.2, -0.04), Vector3(0.06, 0.34, 0.12), BRICK, PALE, yaw)     # jambs
	_box(at + b * Vector3(0, 0.38, -0.04), Vector3(0.36, 0.06, 0.14), ROCK, PALE, yaw)                 # lintel
	_box(at + b * Vector3(0, 0.22, -0.09), Vector3(0.24, 0.3, 0.03), BRICK, Color(0.45, 0.4, 0.38), yaw)   # sooty back
	for i in 2:
		_cyl(at + b * Vector3(0, 0.07 + i * 0.03, 0.0 + i * 0.01), 0.018, 0.18, WOOD, DARK, 6, true, yaw + PI / 2 + i * 0.4)
	_glowbox(at + b * Vector3(0, 0.1, 0.0), Vector3(0.12, 0.07, 0.06), Color(1.0, 0.55, 0.15))
	_glowbox(at + b * Vector3(0, 0.15, -0.01), Vector3(0.06, 0.06, 0.03), Color(1.0, 0.8, 0.35))


func _candle(at: Vector3) -> void:
	_cyl(at + Vector3(0, 0.02, 0), 0.008, 0.04, PROPS, LINEN, 5)
	_glowbox(at + Vector3(0, 0.05, 0), Vector3(0.01, 0.018, 0.01), Color(1.0, 0.85, 0.45))


## A rack of spears standing against a wall.
func _spear_rack(at: Vector3, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box(at + Vector3(0, 0.05, 0), Vector3(0.3, 0.03, 0.06), WOOD, DARK, yaw)
	_box(at + Vector3(0, 0.3, 0), Vector3(0.3, 0.03, 0.04), WOOD, DARK, yaw)
	for i in 4:
		var x := -0.11 + i * 0.075
		_cyl(at + b * Vector3(x, 0.24, 0.0), 0.006, 0.46, WOOD, OAK, 5)
		_cyl(at + b * Vector3(x, 0.49, 0.0), 0.011, 0.05, METAL, IRON, 4)


## A round shield hung on a wall (facing +z of `yaw`), in the legion's red.
func _shield(at: Vector3, yaw := 0.0, tint := RED) -> void:
	var b := Basis(Vector3.UP, yaw)
	# (a disc turned to face out of the wall)
	var basis := b * Basis(Vector3.RIGHT, PI / 2.0)
	_disc(at, 0.085, 0.015, basis, PROPS, tint)
	_disc(at + b * Vector3(0, 0, 0.012), 0.022, 0.012, basis, METAL, IRON)


func _disc(centre: Vector3, r: float, h: float, basis: Basis, layer: int, tint: Color) -> void:
	var sides := 12
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var p0 := Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0, sin(a1) * r)
		for y in [h * 0.5, -h * 0.5]:
			var n := Vector3.UP if y > 0 else Vector3.DOWN
			var tri := [Vector3(0, y, 0), p0 + Vector3(0, y, 0), p1 + Vector3(0, y, 0)]
			if y < 0:
				tri = [tri[0], tri[2], tri[1]]
			for p in tri:
				_v.append(centre + basis * (p as Vector3))
				_n.append(basis * n)
				_uv.append(Vector2(p.x, p.z) * UV_SCALE * 3.0)
				_uv2.append(Vector2(layer, 0))
				_c.append(tint)
		var quad := [p0 + Vector3(0, -h * 0.5, 0), p1 + Vector3(0, -h * 0.5, 0), p1 + Vector3(0, h * 0.5, 0), p0 + Vector3(0, h * 0.5, 0)]
		for i in [0, 1, 2, 0, 2, 3]:
			_v.append(centre + basis * (quad[i] as Vector3))
			_n.append(basis * Vector3(cos(a0), 0, sin(a0)))
			_uv.append(Vector2(float(s) / sides, 0) * UV_SCALE)
			_uv2.append(Vector2(layer, 0))
			_c.append(tint.darkened(0.25))


## An armour stand: a post, a cross-bar, a mail shirt and a helm.
func _armour_stand(at: Vector3, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box(at + Vector3(0, 0.01, 0), Vector3(0.1, 0.02, 0.1), WOOD, DARK, yaw)
	_box(at + Vector3(0, 0.2, 0), Vector3(0.02, 0.4, 0.02), WOOD, DARK, yaw)
	_box(at + Vector3(0, 0.33, 0), Vector3(0.14, 0.02, 0.02), WOOD, DARK, yaw)
	_box(at + Vector3(0, 0.27, 0), Vector3(0.12, 0.13, 0.06), METAL, IRON, yaw)                # mail
	_box(at + b * Vector3(0, 0.27, 0.031), Vector3(0.04, 0.1, 0.004), CLOTH, RED, yaw)          # a red tabard stripe
	_cyl(at + Vector3(0, 0.4, 0), 0.03, 0.05, METAL, IRON, 8)                                    # helm


func _meat_rack(at: Vector3, w: float, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	for sx in [-1, 1]:
		_box(at + b * Vector3(sx * w * 0.5, 0.22, 0), Vector3(0.025, 0.44, 0.025), WOOD, DARK, yaw)
	_box(at + Vector3(0, 0.43, 0), Vector3(w, 0.02, 0.02), WOOD, DARK, yaw)
	for i in 4:
		var x := -w * 0.36 + i * w * 0.24
		_box(at + b * Vector3(x, 0.38, 0), Vector3(0.004, 0.08, 0.004), CLOTH, WOOL, yaw)   # string
		_box(at + b * Vector3(x, 0.32, 0), Vector3(0.05, 0.08, 0.035), PROPS, Color(0.55, 0.25, 0.18), yaw)   # meat


func _anvil(at: Vector3, yaw := 0.0) -> void:
	_cyl(at + Vector3(0, 0.07, 0), 0.06, 0.14, WOOD, DARK, 8)      # stump
	_box(at + Vector3(0, 0.16, 0), Vector3(0.16, 0.05, 0.07), METAL, Color(0.45, 0.45, 0.48), yaw)
	_box(at + Vector3(0, 0.13, 0), Vector3(0.08, 0.03, 0.05), METAL, Color(0.45, 0.45, 0.48), yaw)


func _logs(at: Vector3, n: int, yaw := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	for i in n:
		var row := i / 3
		var col := i % 3
		_cyl(at + b * Vector3(-0.05 + col * 0.05 + row * 0.025, 0.025 + row * 0.045, 0), 0.024, 0.24, WOOD, DARK, 6, true, yaw + PI / 2)


func _arrow_barrel(at: Vector3) -> void:
	_barrel(at, 0.05, 0.13)
	for i in 6:
		var a := TAU * i / 6.0
		_cyl(at + Vector3(cos(a) * 0.022, 0.18, sin(a) * 0.022), 0.003, 0.12, WOOD, OAK, 4)
		_box(at + Vector3(cos(a) * 0.022, 0.24, sin(a) * 0.022), Vector3(0.012, 0.025, 0.004), CLOTH, LINEN)


# ---------- Each building's inside ----------

func _furnish(design: String) -> bool:
	match design:
		"cottage_plaster", "cottage_stone", "cottage":
			# Two settlers live here: two beds, a table with two stools, a
			# chest, a hearth with its fire, a shelf of pots, a rug, a barrel.
			var s := 1.0 if design != "cottage" else 1.1
			_floor(0.58 * s, 0.58 * s, WOOD, Color(0.7, 0.58, 0.48))
			_bed(Vector3(0.42, 0, -0.32) * s)
			_bed(Vector3(0.14, 0, -0.32) * s, 0.0, Color(0.45, 0.5, 0.62))
			_chest(Vector3(0.42, 0, 0.0) * s, PI / 2)
			_fireplace(Vector3(-0.38, 0, -0.5) * s)
			_table(Vector3(-0.2, 0, 0.12) * s, 0.26, 0.18, 0.15)
			_stool(Vector3(-0.38, 0, 0.12) * s)
			_stool(Vector3(-0.02, 0, 0.12) * s)
			_candle(Vector3(-0.2, 0.165, 0.12) * s)
			_shelf(Vector3(-0.55, 0, 0.1) * s, 0.28, PI / 2)
			_rug(Vector3(-0.15, 0, -0.18) * s, 0.4, 0.24, Color(0.62, 0.28, 0.2))
			_barrel(Vector3(0.45, 0, 0.36) * s, 0.055, 0.14)
			_sack(Vector3(0.32, 0, 0.42) * s)
			return true
		"barracks":
			# Soldiers' quarters: bunks, a rack of spears, shields on the wall,
			# an armour stand, supply crates, a table with a candle.
			_floor(0.55, 0.55, WOOD, Color(0.62, 0.52, 0.44))
			_bunk(Vector3(0.38, 0, -0.3))
			_bunk(Vector3(0.1, 0, -0.3))
			_spear_rack(Vector3(-0.3, 0, -0.5))
			_shield(Vector3(-0.53, 0.3, -0.15), PI / 2)
			_shield(Vector3(-0.53, 0.3, 0.08), PI / 2)
			_armour_stand(Vector3(-0.38, 0, 0.32))
			_crate(Vector3(0.42, 0, 0.3), 0.13, 0.2)
			_crate(Vector3(0.42, 0.13, 0.3), 0.1, -0.3)
			_crate(Vector3(0.25, 0, 0.4), 0.11)
			_table(Vector3(-0.1, 0, 0.05), 0.24, 0.16, 0.15)
			_stool(Vector3(-0.1, 0, 0.2))
			_candle(Vector3(-0.1, 0.165, 0.05))
			_rug(Vector3(0.24, 0, 0.0), 0.36, 0.18, Color(0.6, 0.18, 0.14))
			return true
		"smokehouse":
			# Meat hung over a smouldering fire pit, barrels of salt, sacks.
			_floor(0.5, 0.5, ROCK, Color(0.6, 0.58, 0.55))
			_meat_rack(Vector3(0, 0, -0.18), 0.6)
			_meat_rack(Vector3(0, 0, 0.18), 0.6)
			_cyl(Vector3(0, 0.03, 0), 0.12, 0.05, ROCK, PALE, 10)   # the pit's stones
			_logs(Vector3(0, 0.02, 0), 2)
			_glowbox(Vector3(0, 0.06, 0), Vector3(0.12, 0.03, 0.12), Color(0.95, 0.35, 0.1))
			_barrel(Vector3(-0.38, 0, 0.38))
			_barrel(Vector3(-0.38, 0, 0.24), 0.05, 0.14)
			_sack(Vector3(0.38, 0, 0.38))
			_sack(Vector3(0.3, 0, 0.42), PALE)
			_crate(Vector3(0.38, 0, -0.38), 0.12)
			return true
		"archer_tower":
			# The guardroom at the foot of the tower: arrows by the barrel, a
			# rack of spears, a shield, crates of supplies, a bench.
			_floor(0.55, 0.55, ROCK, Color(0.62, 0.6, 0.57))
			_arrow_barrel(Vector3(0.3, 0, -0.3))
			_arrow_barrel(Vector3(0.18, 0, -0.38))
			_spear_rack(Vector3(-0.2, 0, -0.42))
			_shield(Vector3(-0.48, 0.3, 0.0), PI / 2)
			_crate(Vector3(0.32, 0, 0.25), 0.13)
			_crate(Vector3(0.18, 0, 0.32), 0.1, 0.4)
			_barrel(Vector3(-0.3, 0, 0.3))
			_box(Vector3(-0.05, 0.09, 0.05), Vector3(0.3, 0.02, 0.08), FURNITURE, OAK)   # bench
			for x in [-0.17, 0.07]:
				_box(Vector3(x, 0.045, 0.05), Vector3(0.02, 0.09, 0.06), WOOD, DARK)
			_candle(Vector3(0.32, 0.13, 0.25))
			return true
		"workbench":
			# Out in the open, by the bench: planks, a log pile, a sawhorse.
			_logs(Vector3(-0.3, 0, -0.55), 5)
			for i in 3:
				_box(Vector3(0.35, 0.012 + i * 0.016, -0.55), Vector3(0.34, 0.014, 0.08), WOOD, OAK, 0.05 * i)   # planks
			_box(Vector3(0.62, 0.15, 0.25), Vector3(0.04, 0.03, 0.3), WOOD, DARK)   # a sawhorse
			for z in [0.14, 0.36]:
				for sx in [-1, 1]:
					_box(Vector3(0.62 + sx * 0.03, 0.075, z), Vector3(0.012, 0.15, 0.012), WOOD, DARK)
			return true
		"forge":
			# By the forge: an anvil on its stump, a quench barrel, a crate of ore.
			_anvil(Vector3(0.36, 0, 0.5), 0.3)
			_barrel(Vector3(-0.38, 0, 0.52), 0.06, 0.15)
			_glowbox(Vector3(-0.38, 0.152, 0.52), Vector3(0.08, 0.004, 0.08), Color(0.25, 0.3, 0.32))   # dark water
			_crate(Vector3(0.0, 0, 0.56), 0.11)
			for i in 4:
				_box(Vector3(-0.03 + (i % 2) * 0.05, 0.12 + (i / 2) * 0.02, 0.56 - 0.02 + (i % 2) * 0.03), Vector3(0.04, 0.025, 0.035), ROCK, Color(0.55, 0.38, 0.3))   # ore
			return true
		"vault":
			# Treasure: sacks of coin and a strongbox beside the vault.
			_sack(Vector3(0.42, 0, 0.36), Color(0.7, 0.6, 0.4))
			_sack(Vector3(0.34, 0, 0.44), Color(0.6, 0.5, 0.35))
			_crate(Vector3(-0.4, 0, 0.4), 0.11, 0.3)
			for k in 3:
				_cyl(Vector3(0.46 - k * 0.03, 0.104 + k * 0.006, 0.36 + (k % 2) * 0.02), 0.012, 0.005, METAL, Color(1.0, 0.82, 0.35), 6)
			return true
	return false
