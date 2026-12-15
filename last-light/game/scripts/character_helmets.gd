## PE1 step 2 (PE1_STEP2_CHARACTER_CUSTOMIZATION_REPORT.md): the player's helmets,
## original work made here from simple shapes (no third-party assets), fitted to
## the ranger's head (models/player/ranger.scn: the head's skin spans x ±0.093,
## y 1.52-1.81, z -0.12 to 0.12 m, the face towards +Z) and carried by its head
## bone, so they follow every animation. One small mesh and one material each,
## coloured by vertex (steel, with a band in the armour accent's colour), cached per
## kind and accent: every character with the same helmet shares them.
##   open_helm   a rounded steel cap with a brow band and a nasal guard
##   closed_helm a flat-topped great helm with an eye slit and a cross on the face
## Cosmetic only.
extends RefCounted

const STEEL := Color8(156, 160, 168)
const DARK := Color8(16, 16, 18)
const SEGMENTS := 20
const CENTRE := Vector3(0.0, 1.70, -0.004)

static var _meshes: Dictionary = {}
static var _material: StandardMaterial3D


## A helmet on `body` (character_model.gd), or none ("" / "none"). Returns the node
## (a BoneAttachment3D on the head bone), or null.
static func attach(body: Node, kind: String, accent: Color) -> Node3D:
	if not kind in ["open_helm", "closed_helm"] or body == null or body.skeleton == null:
		return null
	var sk: Skeleton3D = body.skeleton
	var bone := sk.find_bone("Head")
	if bone < 0:
		return null
	var holder := BoneAttachment3D.new()
	holder.name = "Helmet"
	holder.bone_name = "Head"
	sk.add_child(holder)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh(kind, accent)
	# Made in the model's own space: undo the head bone's rest pose, so at rest the
	# helmet sits where it was made, and it moves with the head from there.
	mi.transform = sk.get_bone_global_rest(bone).affine_inverse()
	holder.add_child(mi)
	return holder


static func mesh(kind: String, accent: Color) -> ArrayMesh:
	var key := "%s/%s" % [kind, accent.to_html(false)]
	if _meshes.has(key):
		return _meshes[key]
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.metallic = 0.8
		_material.roughness = 0.38
		_material.rim_enabled = true
		_material.rim = 0.12
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED   # (thin shells: both sides drawn)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if kind == "open_helm":
		_open_helm(st, accent)
	else:
		_closed_helm(st, accent)
	st.generate_normals()
	var m := st.commit()
	m.surface_set_material(0, _material)
	_meshes[key] = m
	return m


## A ring of points around the head at height y, radius (rx, rz), centred on CENTRE.
static func _ring(y: float, rx: float, rz: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in SEGMENTS + 1:
		var a := TAU * i / SEGMENTS
		out.append(Vector3(CENTRE.x + sin(a) * rx, y, CENTRE.z + cos(a) * rz))
	return out


## Joins two rings (outward faces), colouring each quad by `colour_at(angle, y)`.
static func _band(st: SurfaceTool, lo: PackedVector3Array, hi: PackedVector3Array, colour_at: Callable) -> void:
	for i in SEGMENTS:
		var a := TAU * (i + 0.5) / SEGMENTS
		var c: Color = colour_at.call(a, (lo[i].y + hi[i].y) * 0.5)
		for p in [lo[i], hi[i], hi[i + 1], lo[i], hi[i + 1], lo[i + 1]]:
			st.set_color(c)
			st.add_vertex(p)


static func _cap(st: SurfaceTool, ring: PackedVector3Array, top: Vector3, c: Color) -> void:
	for i in SEGMENTS:
		for p in [ring[i], top, ring[i + 1]]:
			st.set_color(c)
			st.add_vertex(p)


static func _box(st: SurfaceTool, lo: Vector3, hi: Vector3, c: Color) -> void:
	var v := [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z),
		Vector3(lo.x, lo.y, hi.z), Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)]
	for f in [[4, 5, 6, 7], [1, 0, 3, 2], [5, 1, 2, 6], [0, 4, 7, 3], [7, 6, 2, 3], [0, 1, 5, 4]]:
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_color(c)
			st.add_vertex(v[f[k]])


## A rounded cap from the brow up, a band at its rim, a nasal guard down the nose.
static func _open_helm(st: SurfaceTool, accent: Color) -> void:
	var rings := []
	var steps := 7
	for k in steps + 1:
		var t := float(k) / steps   # 0 at the rim, 1 at the crown
		var ang := t * PI * 0.5
		var y := 1.735 + sin(ang) * 0.155
		rings.append(_ring(y, 0.118 * cos(ang) + 0.004, 0.142 * cos(ang) + 0.004))
	var steel := func(_a: float, _y: float) -> Color: return STEEL
	for k in steps:
		_band(st, rings[k], rings[k + 1], steel)
	# the rim band, in the accent colour, a little proud of the cap
	var band_lo := _ring(1.722, 0.126, 0.150)
	var band_hi := _ring(1.752, 0.126, 0.150)
	_band(st, band_lo, band_hi, func(_a: float, _y: float) -> Color: return accent)
	_band(st, rings[0], band_lo, steel)
	# the nasal guard
	_box(st, Vector3(-0.012, 1.655, CENTRE.z + 0.140), Vector3(0.012, 1.745, CENTRE.z + 0.158), STEEL)


## A great helm: chin to crown, a flat-ish top, a dark eye slit across the face and
## breaths below it, and a cross of the accent colour on the face.
static func _closed_helm(st: SurfaceTool, accent: Color) -> void:
	var front := func(a: float) -> bool: return cos(a) > 0.55
	var face := func(a: float, y: float) -> Color:
		if front.call(a) and y > 1.712 and y < 1.736:
			return DARK   # the eye slit
		if absf(sin(a)) < 0.12 and cos(a) > 0 and y < 1.70:
			return accent   # the cross: down the face ...
		if front.call(a) and y > 1.742 and y < 1.758:
			return accent   # ... and across the brow
		return STEEL
	var ys := [1.540, 1.600, 1.660, 1.700, 1.712, 1.736, 1.742, 1.758, 1.800, 1.850]
	var rings := []
	for y in ys:
		var swell := 1.0 + 0.04 * sin(clampf((y - 1.54) / 0.31, 0.0, 1.0) * PI)
		rings.append(_ring(y, 0.124 * swell, 0.152 * swell))
	for k in ys.size() - 1:
		_band(st, rings[k], rings[k + 1], face)
	# the top: a low cone, nearly flat
	var crown := _ring(1.872, 0.096, 0.118)
	_band(st, rings[rings.size() - 1], crown, func(_a: float, _y: float) -> Color: return STEEL)
	_cap(st, crown, Vector3(CENTRE.x, 1.884, CENTRE.z), STEEL)
