## Phase 5D.1 (GRAPHICS_PHASE_5D1_ROCKS_CLIFFS.md): the rock meshes, made here
## in code (original work, no third-party asset): angular, faceted stones and
## boulders, clusters, and layered outcrops for cliffs and steep ground.
##
## Each rock starts as a sphere, is roughened by noise, squashed to a shape,
## then cut by a few random planes, which gives the flat faces and sharp
## edges of broken stone. Faces are flat-shaded. Texture coordinates are a box
## projection, so the shared rock texture (models/nature/rock.png) wraps
## without seams. Per vertex, COLOR.rgb is a slight tint (some rocks warmer,
## some cooler) and UV2.x marks layered stone (outcrops) for the shader's bands.
## The same seed always gives the same meshes.
extends RefCounted

## The meshes, by kind (see rock_scatter.gd for where each lies).
var meshes := {}
var triangles := {}


func build() -> void:
	meshes.clear()
	triangles.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 51013
	# Small stones: a scatter of 4-6 little rocks in one mesh.
	_add("rk_stones", _cluster(rng, 5, Vector2(0.06, 0.16), 0.55, 1, 0.0, 0.0))
	# A single stone, knee-high at most.
	_add("rk_stone", _rock(rng, 0.42, Vector3(1.2, 0.7, 1.0), 2, 4, 0.0, Color(1, 1, 1)))
	# Two boulders, about 1.3 m and 1.7 m.
	_add("rk_boulder_a", _rock(rng, 0.85, Vector3(1.25, 0.8, 1.0), 2, 5, 0.0, Color(1.0, 0.98, 0.95)))
	_add("rk_boulder_b", _rock(rng, 1.0, Vector3(1.0, 0.95, 1.15), 2, 6, 0.0, Color(0.95, 0.97, 1.0)))
	# A large formation: three or four big rocks leaning together.
	_add("rk_formation", _cluster(rng, 4, Vector2(0.8, 1.6), 1.6, 2, 0.0, 0.25))
	# Layered outcrops for cliffs and steep ground: stacked slabs.
	_add("rk_outcrop", _slabs(rng, 5, 1.0))
	_add("rk_outcrop_b", _slabs(rng, 4, 1.0))


func _add(kind: String, arrays: Array) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	meshes[kind] = mesh
	triangles[kind] = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3


## One rock: an icosphere of `subdiv` subdivisions, radius `r`, roughened,
## stretched by `stretch`, cut by `cuts` planes; flat faces.
func _rock(rng: RandomNumberGenerator, r: float, stretch: Vector3, subdiv: int, cuts: int, layered: float, tint: Color) -> Array:
	var ico := _icosphere(subdiv)
	var verts: PackedVector3Array = ico[0]
	var idx: PackedInt32Array = ico[1]
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 1.3
	for i in verts.size():
		var v := verts[i]
		v *= 1.0 + noise.get_noise_3dv(v * 1.0) * 0.28
		verts[i] = Vector3(v.x * stretch.x, v.y * stretch.y, v.z * stretch.z) * r
	# Cuts: flat broken faces. The bottom is always cut flat (rests on the ground).
	var planes := [Plane(Vector3.DOWN, r * stretch.y * 0.35)]
	for c in cuts:
		var n := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 1), rng.randf_range(-1, 1)).normalized()
		planes.append(Plane(n, r * rng.randf_range(0.55, 0.85) * (stretch * n.abs()).length()))
	for i in verts.size():
		for pl in planes:
			var d: float = pl.distance_to(verts[i])
			if d > 0.0:
				verts[i] -= pl.normal * d
	var turn := Basis(Vector3.UP, rng.randf() * TAU)
	for i in verts.size():
		verts[i] = turn * verts[i]
	return _flat(verts, idx, layered, tint)


## Several rocks in one mesh, `size` their radii, spread over `spread` metres.
func _cluster(rng: RandomNumberGenerator, count: int, size: Vector2, spread: float, subdiv: int, layered: float, lean: float) -> Array:
	var all := []
	for k in count:
		var r := rng.randf_range(size.x, size.y)
		var stretch := Vector3(rng.randf_range(0.9, 1.4), rng.randf_range(0.55, 0.95), rng.randf_range(0.8, 1.2))
		var tint := Color(1, 1, 1).lerp(Color(1.05, 1.0, 0.9) if rng.randf() < 0.5 else Color(0.92, 0.96, 1.04), rng.randf() * 0.6)
		var part := _rock(rng, r, stretch, subdiv, 4, layered, tint)
		var a := rng.randf() * TAU
		var off := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.1, 1.0) * spread * 0.5
		if k == 0:
			off = Vector3.ZERO
		var tilt := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0, lean))
		var pv: PackedVector3Array = part[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = part[Mesh.ARRAY_NORMAL]
		for i in pv.size():
			pv[i] = tilt * pv[i] + off
			pn[i] = tilt * pn[i]
		part[Mesh.ARRAY_VERTEX] = pv
		part[Mesh.ARRAY_NORMAL] = pn
		all.append(part)
	return _join(all)


## Layered stone: `count` flat slabs stacked and stepped back, like strata
## breaking out of a slope.
func _slabs(rng: RandomNumberGenerator, count: int, layered: float) -> Array:
	var all := []
	var y := 0.0
	var back := 0.0
	for k in count:
		var w := rng.randf_range(1.3, 2.0) * (1.0 - k * 0.1)
		var h := rng.randf_range(0.28, 0.45)
		var part := _rock(rng, 1.0, Vector3(w, h, rng.randf_range(0.8, 1.2)), 1, 5, layered, Color(1, 1, 1).lerp(Color(1.04, 1.0, 0.92), rng.randf() * 0.5))
		var off := Vector3(rng.randf_range(-0.3, 0.3), y + h * 0.55, back)
		var pv: PackedVector3Array = part[Mesh.ARRAY_VERTEX]
		for i in pv.size():
			pv[i] += off
		part[Mesh.ARRAY_VERTEX] = pv
		all.append(part)
		y += h * 0.85
		back -= rng.randf_range(0.15, 0.4)
	return _join(all)


## Flat-shaded arrays from a mesh: every triangle its own three vertices.
func _flat(verts: PackedVector3Array, idx: PackedInt32Array, layered: float, tint: Color) -> Array:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()
	for t in range(0, idx.size(), 3):
		var a := verts[idx[t]]
		var b := verts[idx[t + 1]]
		var c := verts[idx[t + 2]]
		var fn := (b - a).cross(c - a)
		if fn.length_squared() < 1e-10:
			continue  # collapsed by a cut
		fn = fn.normalized()
		var centre := (a + b + c) / 3.0
		if fn.dot(centre - Vector3(0, centre.y * 0.3, 0)) < 0.0:
			fn = -fn
			var tmp := b
			b = c
			c = tmp
		var ax := fn.abs()
		# Godot draws clockwise faces as the front: a, c, b around the outward normal.
		for p in [a, c, b]:
			v.append(p)
			n.append(fn)
			# Box projection: the two axes across the face's main direction.
			var q: Vector2
			if ax.y >= ax.x and ax.y >= ax.z:
				q = Vector2(p.x, p.z)
			elif ax.x >= ax.z:
				q = Vector2(p.z, p.y)
			else:
				q = Vector2(p.x, p.y)
			uv.append(q * 0.6)
			uv2.append(Vector2(layered, 0.0))
			col.append(tint)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_COLOR] = col
	return arrays


func _join(parts: Array) -> Array:
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL]:
		var acc := PackedVector3Array()
		for p in parts:
			acc.append_array(p[slot])
		out[slot] = acc
	for slot in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		var acc := PackedVector2Array()
		for p in parts:
			acc.append_array(p[slot])
		out[slot] = acc
	var cols := PackedColorArray()
	for p in parts:
		cols.append_array(p[Mesh.ARRAY_COLOR])
	out[Mesh.ARRAY_COLOR] = cols
	return out


## An icosphere: [vertices, indices].
func _icosphere(subdiv: int) -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var verts := PackedVector3Array([
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)])
	for i in verts.size():
		verts[i] = verts[i].normalized()
	var idx := PackedInt32Array([0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2,
		10, 7, 6, 7, 1, 8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1])
	for s in subdiv:
		var mid := {}
		var next := PackedInt32Array()
		for f in range(0, idx.size(), 3):
			var a := idx[f]
			var b := idx[f + 1]
			var c := idx[f + 2]
			var ab := _mid(verts, mid, a, b)
			var bc := _mid(verts, mid, b, c)
			var ca := _mid(verts, mid, c, a)
			next.append_array(PackedInt32Array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca]))
		idx = next
	return [verts, idx]


func _mid(verts: PackedVector3Array, mid: Dictionary, a: int, b: int) -> int:
	var key := Vector2i(mini(a, b), maxi(a, b))
	if mid.has(key):
		return mid[key]
	verts.append(((verts[a] + verts[b]) * 0.5).normalized())
	mid[key] = verts.size() - 1
	return verts.size() - 1
