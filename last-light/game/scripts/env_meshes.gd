## Phase 5D.3 (GRAPHICS_PHASE_5D3_ENVIRONMENTAL_PROPS.md): abandoned props and
## small ruins, made here in code (original work, no third-party asset).
##
##  - Wooden props (carts, barrels and crates, fences, timber, campfire remains,
##    debris), in the merged prop format (colour in UV/UV2), drawn with the
##    props' shared rigid material: weathered greys and browns, broken
##    silhouettes, frost in winter like the other props.
##  - Stone (a well, broken walls, foundations, an arch, a wayside shrine, a
##    watch-post stump, fragments): chipped blocks made like the 5D.1 rocks (a
##    sphere cut flat by planes), on the shared rock material (prop_rock), so
##    they get its weathering, moss, lichen, snow and autumn leaves.
extends RefCounted

const RockMeshes = preload("res://scripts/rock_meshes.gd")

var meshes := {}       # kind -> ArrayMesh (no material: world.gd sets it)
var stone := {}        # kind -> true for the stone kinds (prop_rock)
var triangles := {}

var _rk
var _v: PackedVector3Array
var _n: PackedVector3Array
var _uv: PackedVector2Array
var _uv2: PackedVector2Array
var _grain := true   # the parts being added are wood (grain in prop_wood.gdshader)


func build() -> void:
	meshes.clear()
	stone.clear()
	triangles.clear()
	_rk = RockMeshes.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 53031
	# ---- Wood ----
	var wood := Color("7a654c")
	var dark := Color("5a4a3a")
	var grey := Color("857b6e")
	# An abandoned cart, tipped on one broken wheel.
	_begin()
	var tilt := Basis(Vector3.FORWARD, 0.22)
	_box(Vector3(0, 0.5, 0), Vector3(1.5, 0.08, 0.9), wood, tilt)
	_box(Vector3(0, 0.68, 0.42), Vector3(1.5, 0.3, 0.06), dark, tilt)
	_box(Vector3(0, 0.68, -0.42), Vector3(1.3, 0.22, 0.06), wood, tilt)
	_box(Vector3(-0.72, 0.68, 0), Vector3(0.06, 0.28, 0.85), dark, tilt)
	_box(Vector3(1.25, 0.32, 0.25), Vector3(1.1, 0.06, 0.06), dark, Basis(Vector3.FORWARD, -0.25) * Basis(Vector3.UP, 0.15))  # shaft, on the ground
	_wheel(Vector3(-0.15, 0.42, 0.52), 0.42, wood, Basis(Vector3.RIGHT, PI * 0.5))
	_wheel(Vector3(0.35, 0.12, -0.75), 0.42, dark, Basis.IDENTITY)  # the other wheel, fallen flat
	_finish("ep_cart", false)
	# Barrels and crates, one broken.
	_begin()
	_cyl(Vector3(0, 0.36, 0), 0.26, 0.3, 0.72, wood, Basis.IDENTITY, 10)
	_cyl(Vector3(0, 0.18, 0), 0.31, 0.31, 0.04, dark, Basis.IDENTITY, 10)
	_cyl(Vector3(0, 0.54, 0), 0.31, 0.31, 0.04, dark, Basis.IDENTITY, 10)
	_cyl(Vector3(0.65, 0.27, 0.2), 0.27, 0.27, 0.62, wood.darkened(0.1), Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.FORWARD, 0.3), 10)  # on its side
	_box(Vector3(-0.55, 0.22, 0.35), Vector3(0.48, 0.44, 0.48), grey, Basis(Vector3.UP, 0.4))
	_box(Vector3(-0.55, 0.47, 0.35), Vector3(0.5, 0.05, 0.12), dark, Basis(Vector3.UP, 0.6) * Basis(Vector3.FORWARD, 0.2))  # a loose lid board
	_box(Vector3(-0.2, 0.03, -0.55), Vector3(0.4, 0.04, 0.08), wood, Basis(Vector3.UP, 1.1))  # a stave
	_finish("ep_barrels", false)
	# An old fence: posts and rails, one rail fallen, one post leaning.
	_begin()
	for k in 3:
		var lean := Basis(Vector3.FORWARD, 0.25 if k == 2 else rng.randf_range(-0.05, 0.05))
		_box(Vector3(-1.1 + k * 1.1, 0.5, 0), Vector3(0.1, 1.0, 0.1), dark if k == 1 else wood, lean)
	_box(Vector3(-0.55, 0.75, 0), Vector3(1.15, 0.07, 0.05), wood, Basis(Vector3.FORWARD, 0.03))
	_box(Vector3(-0.55, 0.4, 0), Vector3(1.15, 0.07, 0.05), grey, Basis(Vector3.FORWARD, -0.02))
	_box(Vector3(0.55, 0.62, 0), Vector3(1.15, 0.07, 0.05), wood, Basis(Vector3.FORWARD, 0.28))
	_box(Vector3(0.6, 0.04, 0.3), Vector3(1.1, 0.06, 0.05), dark, Basis(Vector3.UP, 0.3))  # fallen rail
	_finish("ep_fence", false)
	# Fallen timber: a stack of rough-hewn beams, the top one slipped.
	_begin()
	_box(Vector3(0, 0.1, -0.12), Vector3(2.2, 0.2, 0.22), wood, Basis.IDENTITY)
	_box(Vector3(0.1, 0.1, 0.14), Vector3(2.0, 0.2, 0.22), dark, Basis(Vector3.UP, 0.04))
	_box(Vector3(0.2, 0.3, 0.02), Vector3(1.9, 0.2, 0.2), grey, Basis(Vector3.UP, 0.18) * Basis(Vector3.FORWARD, 0.06))
	_box(Vector3(1.25, 0.08, 0.6), Vector3(1.2, 0.16, 0.18), wood, Basis(Vector3.UP, 0.9))
	_finish("ep_timber", false)
	# Campfire remains: a ring of stones, charred logs, ash.
	_begin()
	_grain = false
	for k in 7:
		var a := k * TAU / 7.0
		_sphere(Vector3(cos(a) * 0.42, 0.05, sin(a) * 0.42), Vector3(0.13, 0.09, 0.11), Color("6f6a62").lerp(Color("5a5650"), rng.randf()))
	_box(Vector3(0, 0.05, 0), Vector3(0.6, 0.06, 0.09), Color("2b2622"), Basis(Vector3.UP, 0.5))
	_box(Vector3(0.02, 0.07, 0.02), Vector3(0.55, 0.06, 0.08), Color("3a302a"), Basis(Vector3.UP, -0.7))
	_cyl(Vector3(0, 0.01, 0), 0.3, 0.32, 0.02, Color("5c5852"), Basis.IDENTITY, 8)  # ash
	_grain = true
	_finish("ep_campfire", false)
	# Debris: broken pottery, a pick handle, a rusted pail.
	_begin()
	_grain = false
	_sphere(Vector3(0, 0.06, 0), Vector3(0.14, 0.1, 0.12), Color("9a6a48"))
	_box(Vector3(0.22, 0.02, 0.1), Vector3(0.12, 0.03, 0.09), Color("a6744f"), Basis(Vector3.UP, 0.7))
	_box(Vector3(-0.18, 0.02, 0.16), Vector3(0.09, 0.03, 0.07), Color("8e6243"), Basis(Vector3.UP, 1.9))
	_grain = true
	_box(Vector3(0.05, 0.03, -0.3), Vector3(0.7, 0.04, 0.04), wood, Basis(Vector3.UP, 0.3))  # the pick handle
	_grain = false
	_box(Vector3(0.32, 0.04, -0.22), Vector3(0.05, 0.05, 0.22), Color("5e5852"), Basis(Vector3.UP, 0.3))
	_cyl(Vector3(-0.35, 0.1, -0.1), 0.11, 0.09, 0.2, Color("6a5a48"), Basis(Vector3.FORWARD, 1.2), 8)
	_grain = true
	_finish("ep_debris", false)
	# ---- Stone ----
	# A stone well: a ring of blocks, two posts and a lintel.
	var parts := []
	for k in 10:
		var a := k * TAU / 10.0
		parts.append(_block(rng, Vector3(0.36, 0.34, 0.26), Vector3(cos(a) * 0.62, 0.17, sin(a) * 0.62), Basis(Vector3.UP, -a)))
		parts.append(_block(rng, Vector3(0.34, 0.3, 0.24), Vector3(cos(a + 0.31) * 0.62, 0.48, sin(a + 0.31) * 0.62), Basis(Vector3.UP, -a - 0.31)))
	parts.append(_block(rng, Vector3(0.2, 1.1, 0.2), Vector3(0.62, 1.15, 0), Basis.IDENTITY))
	parts.append(_block(rng, Vector3(0.2, 1.1, 0.2), Vector3(-0.62, 1.15, 0), Basis.IDENTITY))
	parts.append(_block(rng, Vector3(1.55, 0.18, 0.24), Vector3(0, 1.75, 0), Basis.IDENTITY))
	_stone_done("ep_well", parts)
	# A broken wall: courses of blocks, stepping down where it has fallen.
	parts = []
	var heights := [4, 3, 3, 2, 1, 1]
	for col in heights.size():
		for row in heights[col]:
			var off := 0.2 if row % 2 == 1 else 0.0
			parts.append(_block(rng, Vector3(0.52, 0.3, 0.4), Vector3(-1.3 + col * 0.52 + off, 0.15 + row * 0.3, rng.randf_range(-0.03, 0.03)), Basis(Vector3.UP, rng.randf_range(-0.06, 0.06))))
	for k in 3:
		parts.append(_block(rng, Vector3(0.45, 0.28, 0.38), Vector3(0.8 + k * 0.4, 0.12, 0.55 + rng.randf() * 0.4), Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.FORWARD, rng.randf_range(-0.4, 0.4))))
	_stone_done("ru_wall", parts)
	# A foundation: the outline of a small house, one or two courses high.
	parts = []
	for side in 4:
		var horiz := side % 2 == 0
		var along := 3.0 if horiz else 2.2
		var count := int(along / 0.5)
		for k in count:
			if side == 0 and (k == 2 or k == 3):
				continue  # the doorway
			var t := -along * 0.5 + 0.25 + k * 0.5
			var p := Vector3(t, 0.13, 1.1 if side == 0 else -1.1) if horiz else Vector3(1.5 if side == 1 else -1.5, 0.13, t)
			parts.append(_block(rng, Vector3(0.5, 0.26, 0.38) if horiz else Vector3(0.38, 0.26, 0.5), p, Basis(Vector3.UP, rng.randf_range(-0.05, 0.05))))
			if rng.randf() < 0.35:
				parts.append(_block(rng, Vector3(0.46, 0.24, 0.34) if horiz else Vector3(0.34, 0.24, 0.46), p + Vector3(0, 0.25, 0), Basis(Vector3.UP, rng.randf_range(-0.08, 0.08))))
	_stone_done("ru_foundation", parts)
	# A weathered arch: two piers and a few voussoirs, one fallen.
	parts = []
	for side in [-1, 1]:
		for row in 4:
			parts.append(_block(rng, Vector3(0.48, 0.4, 0.46), Vector3(side * 0.85, 0.2 + row * 0.4, 0), Basis(Vector3.UP, rng.randf_range(-0.05, 0.05))))
	for k in 5:
		var a := PI * (0.12 + k * 0.19)
		if k == 3:
			continue  # the missing stone
		parts.append(_block(rng, Vector3(0.42, 0.3, 0.44), Vector3(cos(a) * 0.85, 1.6 + sin(a) * 0.6, 0), Basis(Vector3.FORWARD, a - PI * 0.5)))
	parts.append(_block(rng, Vector3(0.42, 0.3, 0.44), Vector3(0.6, 0.15, 0.7), Basis(Vector3.UP, 0.8) * Basis(Vector3.FORWARD, 0.5)))
	_stone_done("ru_arch", parts)
	# A small wayside shrine: a plinth, a standing stone, a little roof slab.
	parts = []
	parts.append(_block(rng, Vector3(0.9, 0.3, 0.7), Vector3(0, 0.15, 0), Basis.IDENTITY))
	parts.append(_block(rng, Vector3(0.4, 1.1, 0.3), Vector3(0, 0.85, 0), Basis.IDENTITY))
	parts.append(_block(rng, Vector3(0.6, 0.1, 0.45), Vector3(0, 1.45, 0), Basis(Vector3.FORWARD, 0.06)))
	for k in 3:
		parts.append(_block(rng, Vector3(0.14, 0.1, 0.12), Vector3(-0.25 + k * 0.22, 0.35, 0.22), Basis(Vector3.UP, rng.randf() * TAU)))
	_stone_done("ru_shrine", parts)
	# A ruined watch post: the stump of a round tower, broken unevenly.
	parts = []
	for k in 14:
		var a := k * TAU / 14.0
		var rows := 1 + int(2.5 + 2.0 * sin(a * 1.3 + 0.5))
		for row in rows:
			parts.append(_block(rng, Vector3(0.5, 0.32, 0.36), Vector3(cos(a + row * 0.2) * 1.3, 0.16 + row * 0.32, sin(a + row * 0.2) * 1.3), Basis(Vector3.UP, -(a + row * 0.2) + PI * 0.5)))
	_stone_done("ru_watch", parts)
	# Moss-covered fragments: a few toppled worked stones.
	parts = []
	for k in 4:
		parts.append(_block(rng, Vector3(rng.randf_range(0.35, 0.6), rng.randf_range(0.2, 0.32), rng.randf_range(0.3, 0.45)),
			Vector3(rng.randf_range(-0.7, 0.7), 0.1, rng.randf_range(-0.6, 0.6)), Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.3, 0.3))))
	_stone_done("ru_fragments", parts)


# ---- Wood (merged prop format) ----

func _begin() -> void:
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_uv = PackedVector2Array()
	_uv2 = PackedVector2Array()


func _add(prim: PrimitiveMesh, at: Vector3, rot: Basis, col: Color) -> void:
	var a := prim.get_mesh_arrays()
	var pv: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var pn: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var pi: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	for i in pi:
		_v.append(rot * pv[i] + at)
		_n.append((rot * pn[i]).normalized())
		_uv.append(Vector2(col.r, col.g))
		_uv2.append(Vector2(col.b, -0.5 if _grain else 0.0))


func _box(at: Vector3, size: Vector3, col: Color, rot: Basis) -> void:
	var b := BoxMesh.new()
	b.size = size
	_add(b, at, rot, col)


func _cyl(at: Vector3, top: float, bottom: float, h: float, col: Color, rot: Basis, segs: int) -> void:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	_add(c, at, rot, col)


func _sphere(at: Vector3, size: Vector3, col: Color) -> void:
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	s.rings = 3
	s.radial_segments = 6
	_add(s, at, Basis.from_scale(size), col)


## A cart wheel: a rim and a hub (flat, then turned by `rot`).
func _wheel(at: Vector3, r: float, col: Color, rot: Basis) -> void:
	_cyl(at, r, r, 0.07, col, rot, 12)
	_cyl(at, r * 0.25, r * 0.25, 0.12, col.darkened(0.25), rot, 8)


func _finish(kind: String, _unused: bool) -> void:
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
	meshes[kind] = mesh
	triangles[kind] = _v.size() / 3


# ---- Stone (rock format: box UVs, flat faces, tint in COLOR) ----

## A chipped block about `size`, at `at`, turned by `rot`: an icosphere cut
## flat by its six faces (and a couple of random chips).
func _block(rng: RandomNumberGenerator, size: Vector3, at: Vector3, rot: Basis) -> Array:
	var ico: Array = _rk._icosphere(1)
	var verts: PackedVector3Array = ico[0]
	var idx: PackedInt32Array = ico[1]
	var half := size * 0.5
	var r := half.length() * 0.92
	for i in verts.size():
		verts[i] = verts[i] * r
	var planes := [Plane(Vector3.RIGHT, half.x), Plane(Vector3.LEFT, half.x), Plane(Vector3.UP, half.y),
		Plane(Vector3.DOWN, half.y), Plane(Vector3.BACK, half.z), Plane(Vector3.FORWARD, half.z)]
	for c in 2:
		var n := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		planes.append(Plane(n, (half * n.abs()).length() * 0.85))
	for i in verts.size():
		for pl in planes:
			var d: float = pl.distance_to(verts[i])
			if d > 0.0:
				verts[i] -= pl.normal * d
	var tint := Color(1, 1, 1).lerp(Color(1.06, 1.0, 0.9) if rng.randf() < 0.5 else Color(0.93, 0.96, 1.03), rng.randf() * 0.6)
	var arr: Array = _rk._flat(verts, idx, 0.0, tint)
	var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var pn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	for i in pv.size():
		pv[i] = rot * pv[i] + at
		pn[i] = rot * pn[i]
	arr[Mesh.ARRAY_VERTEX] = pv
	arr[Mesh.ARRAY_NORMAL] = pn
	return arr


func _stone_done(kind: String, parts: Array) -> void:
	var arrays: Array = _rk._join(parts)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	meshes[kind] = mesh
	stone[kind] = true
	triangles[kind] = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
