## Phase 5D.2 (GRAPHICS_PHASE_5D2_FOREST_FLOOR.md): low plants for the ground,
## made here in code (original work, no third-party asset), in the merged
## prop format, so they draw with the props' two shared materials and take
## the seasons the same way (see props.gdshaderinc):
##   UV.xy, UV2.x = the part's colour; UV2.y = sway (leaves) or 0 (rigid);
##   two surfaces: rigid, then leaves.
## No textures and no alpha: solid low-poly leaves, so no overdraw from cutouts.
##   gv_fern   a fern: seven arching fronds with a raised midrib.
##   gv_cover  low ground cover: two moss mounds and a small leafy plant.
extends RefCounted

var meshes := {}
var triangles := {}

var _v: PackedVector3Array
var _n: PackedVector3Array
var _uv: PackedVector2Array
var _uv2: PackedVector2Array


func build(rigid_mat: Material, leaf_mat: Material) -> void:
	meshes.clear()
	triangles.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 52021
	# A fern.
	_begin()
	for k in 7:
		var a := k * TAU / 7.0 + rng.randf_range(-0.25, 0.25)
		var length := rng.randf_range(0.55, 0.8)
		var col := Color("5e8c34").lerp(Color("7aa042"), rng.randf())
		_frond(a, length, rng.randf_range(0.5, 0.75), col, 0.04)
	_finish("gv_fern", rigid_mat, leaf_mat, true)
	# Low ground cover: moss mounds and a leafy plant.
	_begin()
	_mound(Vector3(-0.12, 0, 0.05), Vector3(0.36, 0.09, 0.28), Color("43602a"), 0.004)
	_mound(Vector3(0.18, 0, -0.14), Vector3(0.24, 0.07, 0.2), Color("4f6b2e"), 0.004)
	for k in 5:
		var a := k * TAU / 5.0 + 0.4
		_leaf(Vector3(0.22, 0.02, 0.18), a, rng.randf_range(0.18, 0.26), Color("4d7a2c").lerp(Color("6e8f3c"), rng.randf()), 0.03)
	_finish("gv_cover", rigid_mat, leaf_mat, true)


func _begin() -> void:
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_uv = PackedVector2Array()
	_uv2 = PackedVector2Array()


func _tri(a: Vector3, b: Vector3, c: Vector3, col: Color, sway: float) -> void:
	var nrm := (b - a).cross(c - a).normalized()
	if nrm.y < 0.0:
		nrm = -nrm  # leaves are lit from above whichever side is seen (cull is off)
	for p in [a, c, b]:
		_v.append(p)
		_n.append(nrm)
		_uv.append(Vector2(col.r, col.g))
		_uv2.append(Vector2(col.b, sway))


## A frond: a strip arching out from the middle and drooping at the tip,
## tapering, with a raised midrib (a shallow V).
func _frond(angle: float, length: float, rise: float, col: Color, sway: float) -> void:
	var dir := Vector3(cos(angle), 0, sin(angle))
	var side := Vector3(-dir.z, 0, dir.x)
	var segs := 5
	var prev_mid := Vector3(0, 0.03, 0)
	var prev_w := 0.0
	for s in range(1, segs + 1):
		var t := float(s) / segs
		var mid := dir * length * t + Vector3.UP * (rise * length * sin(t * PI * 0.8) + 0.03)
		var w := 0.12 * sin(t * PI) * (1.0 - t * 0.4)
		var lift := Vector3.UP * 0.015
		var c := col.lerp(Color("8fae4a"), t * 0.4)
		var pl := prev_mid + side * prev_w - lift
		var pr := prev_mid - side * prev_w - lift
		var ml := mid + side * w - lift
		var mr := mid - side * w - lift
		_tri(prev_mid, pl, ml, c, sway * t)
		_tri(prev_mid, ml, mid, c, sway * t)
		_tri(prev_mid, mid, mr, c, sway * t)
		_tri(prev_mid, mr, pr, c, sway * t)
		prev_mid = mid
		prev_w = w


## A low leaf lying out from `at`: a folded diamond.
func _leaf(at: Vector3, angle: float, length: float, col: Color, sway: float) -> void:
	var dir := Vector3(cos(angle), 0.35, sin(angle)).normalized()
	var side := Vector3(-sin(angle), 0, cos(angle))
	var tip := at + dir * length
	var midp := at + dir * length * 0.45 + Vector3.UP * 0.02
	_tri(at, midp + side * length * 0.28, tip, col, sway)
	_tri(at, tip, midp - side * length * 0.28, col, sway)


## A low mound (moss): a flattened sphere, its bottom half under the ground.
func _mound(at: Vector3, size: Vector3, col: Color, sway: float) -> void:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.rings = 4
	sm.radial_segments = 8
	var arr := sm.get_mesh_arrays()
	var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var pi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for t in range(0, pi.size(), 3):
		var a: Vector3 = pv[pi[t]]
		var b: Vector3 = pv[pi[t + 1]]
		var c: Vector3 = pv[pi[t + 2]]
		if a.y < -0.2 and b.y < -0.2 and c.y < -0.2:
			continue  # under the ground
		var shade := col.lerp(Color("2f4a1c"), clampf(-(a.y + b.y + c.y) / 3.0, 0.0, 1.0) * 0.5)
		_tri(at + a * size, at + c * size, at + b * size, shade, sway)


## The arrays as one leaf surface (everything here is foliage; it takes the
## season's tint and sways a little).
func _finish(kind: String, rigid_mat: Material, leaf_mat: Material, leafy: bool) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_TEX_UV2] = _uv2
	var cols := PackedColorArray()
	cols.resize(_v.size())
	cols.fill(Color.WHITE)
	arrays[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, leaf_mat if leafy else rigid_mat)
	meshes[kind] = mesh
	triangles[kind] = _v.size() / 3
