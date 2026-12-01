## Phase 5E.1 (GRAPHICS_PHASE_5E1_RENDERING_OPTIMIZATION.md): a quick probe of
## where a scene's draw calls come from, used while auditing. Stands in open
## countryside (or --probe=forest / village / zoom) and reports the draw calls
## and triangles with single things hidden in turn.
##   xvfb-run godot --path last-light/game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/render_probe.gd [-- --probe=forest]
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var main: Node


func _initialize() -> void:
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(5)
	if main.hud.is_modal():
		main.hud._choose(0)
	main.hud.toggle_help()
	main.bench_mode = true
	main.world.set_season("spring")
	main.rng.seed = 20261124
	var bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	var where := "empty"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--probe="):
			where = a.trim_prefix("--probe=")
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.clock = main.DAY_LENGTH * 0.25
	main._update_lighting()
	if where == "village" or where == "zoom":
		bench._go(spots["village"])
		bench._build_village(spots["village"])
		if where == "zoom":
			main.zoom = 3.2
	else:
		bench._go(spots[where])
	for i in 40:
		await process_frame
	var w = main.world
	for kind in w._nature_shadow:
		var sm: Mesh = w._nature_shadow[kind]
		print("PROBE mesh ", kind, " proxy tris ", w._mesh_triangles(sm), " surfaces ", sm.get_surface_count(),
			" near ", w._mesh_triangles(w._merged_props[kind]), "/", w._merged_props[kind].get_surface_count(),
			" far ", w._mesh_triangles(w._nature_far[kind]) if w._nature_far.has(kind) else -1)
		for si in sm.get_surface_count():
			var mt = sm.surface_get_material(si)
			print("PROBE   surf ", si, " ", mt.shader.resource_path if mt is ShaderMaterial else mt, " tris ", sm.surface_get_array_index_len(si) / 3)
	for kind in w._nature_shadow_far:
		print("PROBE farproxy ", kind, " tris ", w._mesh_triangles(w._nature_shadow_far[kind]), " (near ", w._mesh_triangles(w._nature_shadow[kind]), ")")
	for kind in w._nature_far:
		print("PROBE fartris ", kind, " ", w._mesh_triangles(w._nature_far[kind]), " surfaces ", w._nature_far[kind].get_surface_count(), " lods ", w._surface_lods(w._nature_far[kind], 0).map(func(l): return [snappedf(l[0], 0.001), l[1].size() / 3]))
	for kind in w._nature_far:
		var fm: Mesh = w._nature_far[kind]
		for si in fm.get_surface_count():
			var arr := fm.surface_get_arrays(si)
			var u2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
			var u: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var mn := Vector2(INF, INF)
			var mx := -mn
			var umn := Vector2(INF, INF)
			var umx := -umn
			for v in u2:
				mn = mn.min(v)
				mx = mx.max(v)
			for v in u:
				umn = umn.min(v)
				umx = umx.max(v)
			var mt := fm.surface_get_material(si) as ShaderMaterial
			print("PROBE far ", kind, " surf ", si, " ", mt.shader.resource_path.get_file(), " tex ", str(mt.get_shader_parameter("albedo").resource_path.get_file() if mt.get_shader_parameter("albedo") is Texture2D else mt.get_shader_parameter("albedo")),
				" verts ", u2.size(), " uv2 ", mn, "..", mx, " uv ", umn, "..", umx, " color ", arr[Mesh.ARRAY_COLOR] != null)
	if "--meshes" in OS.get_cmdline_user_args():
		quit(0)
		return
	if "--structures" in OS.get_cmdline_user_args():
		var seen := {}
		for b in main.buildings.values():
			for n in b.find_children("*", "GeometryInstance3D", true, false):
				var gi := n as GeometryInstance3D
				if not gi.is_visible_in_tree():
					continue
				var mesh: Mesh = gi.mesh if gi is MeshInstance3D else ((gi as MultiMeshInstance3D).multimesh.mesh if gi is MultiMeshInstance3D else null)
				var key := "%s/%s" % [b.kind, gi.name]
				if not seen.has(key):
					seen[key] = [0, mesh.get_surface_count() if mesh else -1, gi.cast_shadow, mesh.resource_path if mesh else "", gi.material_override]
				seen[key][0] += 1
		for k in seen:
			print("PROBE struct ", k, " x", seen[k][0], " surfaces ", seen[k][1], " shadow ", seen[k][2], " ", seen[k][3], " ", seen[k][4])
		quit(0)
		return
	if "--abfar" in OS.get_cmdline_user_args():
		# Phase 5E.2: the terrain's far shading on and off, in first person.
		main.set_first_person(true, false)
		main.fp_pitch = -0.08
		var tm2: ShaderMaterial = w._terrain_mat
		var res2 := {0: [], 1: []}
		for round in 4:
			for on in [0, 1]:
				tm2.set_shader_parameter("far_detail", float(on))
				for i in 5:
					await process_frame
				var t1 := Time.get_ticks_usec()
				for i in 20:
					await process_frame
				res2[on].append(snappedf((Time.get_ticks_usec() - t1) / 20000.0, 0.1))
		print("PROBE abfar off ", res2[0], " on ", res2[1])
		quit(0)
		return
	if "--abterrain" in OS.get_cmdline_user_args():
		# The terrain shader's fast paths on and off, in turns, timing frames.
		var tm: ShaderMaterial = w._terrain_mat
		var res := {0: [], 1: []}
		for round in 4:
			for on in [0, 1]:
				tm.set_shader_parameter("fast_paths", float(on))
				for i in 5:
					await process_frame
				var t0 := Time.get_ticks_usec()
				for i in 20:
					await process_frame
				res[on].append((Time.get_ticks_usec() - t0) / 20000.0)
		print("PROBE abterrain off ", res[0], " on ", res[1])
		quit(0)
		return
	if "--abproxy" in OS.get_cmdline_user_args():
		# The one-surface shadow proxies against the same geometry split back
		# into trunk (prop_rigid) and leaves (prop_leaves) surfaces, in turns.
		var two := {}
		var nodes: Array = []
		for ck in w._prop_chunks:
			for k in (w._prop_chunks[ck]["node"] as Node).get_children():
				if String(k.name).ends_with("_shadow"):
					nodes.append(k)
					var one: Mesh = (k as MultiMeshInstance3D).multimesh.mesh
					if not two.has(one) and one.get_surface_count() == 1 and one.surface_get_material(0).shader.resource_path.ends_with("prop_shadow.gdshader"):
						two[one] = _split(one)
		var res := {0: [], 1: []}
		for round in 4:
			for split in [1, 0]:
				for k in nodes:
					var mm: MultiMesh = (k as MultiMeshInstance3D).multimesh
					for one in two:
						if split == 1 and mm.mesh == one:
							mm.mesh = two[one]
						elif split == 0 and mm.mesh == two[one]:
							mm.mesh = one
				for i in 5:
					await process_frame
				var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
				var t0 := Time.get_ticks_usec()
				for i in 20:
					await process_frame
				res[split].append(snappedf((Time.get_ticks_usec() - t0) / 20000.0, 0.1))
				if round == 0:
					print("PROBE abproxy split=", split, " draws ", dc)
		print("PROBE abproxy one-surface ", res[0], " two-surface ", res[1])
		quit(0)
		return
	if "--lodsweep" in OS.get_cmdline_user_args():
		# Phase 5E.2: the shadow proxies' switch distance, tried at several values.
		var near_n: Array = []
		var far_n: Array = []
		for ck in w._prop_chunks:
			for k in (w._prop_chunks[ck]["node"] as Node).get_children():
				if String(k.name).ends_with("_shadow"):
					near_n.append(k)
				elif String(k.name).ends_with("_shadowfar"):
					far_n.append(k)
		for d in [0.0, 30.0, 45.0, 60.0, 75.0, 1000.0]:
			for k in near_n:
				k.visibility_range_end = d if d > 0.0 else 0.001
			for k in far_n:
				k.visibility_range_begin = d
			print("PROBE lodsweep ", d, " ", await _m())
		quit(0)
		return
	if "--farchunks" in OS.get_cmdline_user_args():
		# Phase 5E.2: what the prop chunks past a distance cost.
		var cam: Camera3D = main.camera
		var base1 := await _m()
		for reach in [40.0, 50.0, 60.0, 70.0]:
			var hid: Array = []
			var kinds := 0
			for ck in w._prop_chunks:
				var node: Node3D = w._prop_chunks[ck]["node"]
				if not node.visible:
					continue
				var r: Rect2 = w._prop_chunk_rect(ck)
				var c := Vector3(r.get_center().x, 0.0, r.get_center().y)
				if cam.global_position.distance_to(c) > reach:
					node.visible = false
					hid.append(node)
					kinds += node.get_child_count()
			print("PROBE farchunks beyond ", reach, " m: ", hid.size(), " chunks, ", kinds, " nodes, cost ", _d(base1, await _m()))
			for n in hid:
				n.visible = true
		quit(0)
		return
	if "--farcount" in OS.get_cmdline_user_args():
		if "--nolod" in OS.get_cmdline_user_args():
			root.mesh_lod_threshold = 0.0
		var base0 := await _m()
		for kind in ["tree_pine", "tree_oak", "bush", "bush_empty"]:
			var nodes: Array = []
			for ck in w._prop_chunks:
				var n = (w._prop_chunks[ck]["node"] as Node).get_node_or_null(kind + "_far")
				if n and n.is_visible_in_tree():
					nodes.append(n)
			for n in nodes:
				n.visible = false
			print("PROBE farcount ", kind, " nodes ", nodes.size(), " ", _d(base0, await _m()))
			for n in nodes:
				n.visible = true
		quit(0)
		return
	if "--nolod" in OS.get_cmdline_user_args():
		root.mesh_lod_threshold = 0.0
	var base := await _m()
	print("PROBE base ", base)
	var hide_b: Array = []
	for b in main.buildings.values():
		hide_b.append(b)
	var sb = main.get_node_or_null("StaticBatcher")
	if sb:
		hide_b.append(sb)
	for n in hide_b:
		n.visible = false
	print("PROBE -buildings ", _d(base, await _m()))
	for n in hide_b:
		n.visible = true
	var tests := {
		"water": [w._water], "bed": [w._bed], "grass": [w._grass],
		"terrain": w._meshes.values(),
	}
	for t in tests:
		for n in tests[t]:
			n.visible = false
		print("PROBE -", t, " ", _d(base, await _m()))
		for n in tests[t]:
			n.visible = true
	w._bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	print("PROBE bed_noshadow ", _d(base, await _m()))
	w._bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	main.sun.shadow_enabled = false
	print("PROBE -sun_shadows ", _d(base, await _m()))
	main.sun.shadow_enabled = true
	# Shadow proxies: drawn only so far from the camera.
	var proxies: Array = []
	for ck in w._prop_chunks:
		for k in (w._prop_chunks[ck]["node"] as Node).get_children():
			if String(k.name).ends_with("_shadow"):
				proxies.append(k)
	for reach in [0.0, 60.0, 70.0, 80.0, 90.0, 100.0, 110.0]:
		for k in proxies:
			k.visibility_range_end = reach
			if reach > 0.0:
				k.visibility_range_end_margin = 0.0
		print("PROBE proxies_reach_", reach, " ", _d(base, await _m()))
	for k in proxies:
		k.visible = false
	print("PROBE -proxies ", _d(base, await _m()))
	for k in proxies:
		k.visible = true
		k.visibility_range_end = 0.0
	# Prop chunks: how far away, what they hold.
	var cam: Camera3D = main.camera
	print("PROBE camera ", cam.global_position, " far ", cam.far, " zoom ", main.zoom)
	for ck in w._prop_chunks:
		var node: Node3D = w._prop_chunks[ck]["node"]
		if not node.visible:
			continue
		var r: Rect2 = w._prop_chunk_rect(ck)
		var centre := Vector3(r.get_center().x, 0, r.get_center().y)
		print("PROBE chunk ", ck, " d=", snappedf(Vector2(cam.global_position.x, cam.global_position.z).distance_to(r.get_center()), 1.0), " kids ", node.get_child_count())
	quit(0)


## A one-surface shadow proxy split back into its trunk and leaves surfaces.
func _split(one: Mesh) -> ArrayMesh:
	var arr := one.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var out := ArrayMesh.new()
	for leaves in [false, true]:
		var keep := PackedInt32Array()
		for t in idx.size() / 3:
			var part := uv2[idx[t * 3]].y
			if (part > 0.0) == leaves:
				keep.append_array([idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]])
		if keep.is_empty():
			continue
		var a2 := arr.duplicate()
		a2[Mesh.ARRAY_INDEX] = keep
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a2)
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/prop_leaves.gdshader" if leaves else "res://shaders/prop_rigid.gdshader")
		out.surface_set_material(out.get_surface_count() - 1, mat)
	return out


func _d(a: Array, b: Array) -> Array:
	return [a[0] - b[0], a[1] - b[1]]


func _m() -> Array:
	for i in 4:
		await process_frame
	return [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)]


func _frames(n: int) -> void:
	for i in n:
		await process_frame
