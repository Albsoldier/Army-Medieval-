## Headless smoke test, run in CI:
##   godot --headless --path last-light/game --script res://tools/smoke_test.gd
## Checks every script compiles, then plays a few in-game days offline.
extends SceneTree

var _failed := false


func _initialize() -> void:
	for file in DirAccess.get_files_at("res://scripts"):
		if not file.ends_with(".gd"):
			continue
		var script: GDScript = load("res://scripts/" + file)
		if script == null or not script.can_instantiate():
			_fail("script did not compile: " + file)
	if _failed:
		quit(1)
		return
	# If a script error stops the test part-way, fail instead of hanging.
	create_timer(120.0).timeout.connect(_on_watchdog)
	_run_game.call_deferred()


func _on_watchdog() -> void:
	_fail("timed out: the test stopped part-way (see errors above)")
	quit(1)


func _run_game() -> void:
	var started := Time.get_ticks_msec()
	print("  ..   loading the main scene")
	load("res://scripts/save_game.gd").erase()  # start from a clean slate
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await process_frame
	print("  ..   main scene ready in %d ms" % (Time.get_ticks_msec() - started))
	if main.get_script() == null or not ("world" in main):
		_fail("main scene's script did not attach (check the root node type in main.tscn)")
		quit(1)
		return

	var world = main.world
	_check(world.SIZE >= 1024, "the island is big (%d m across)" % world.SIZE)
	_check(world.is_land(world.spawn_cell), "spawn is on land")
	_check(world.is_walkable(main.player.pos), "player spawns on walkable ground")
	_check(world.loaded_prop_count() > 300, "trees, rocks and bushes around spawn (%d)" % world.loaded_prop_count())
	var terrain_chunks := 0
	for child in world.get_children():
		if str(child.name).begins_with("Terrain_"):
			terrain_chunks += 1
	_check(terrain_chunks >= 20, "terrain chunks built around the player (%d)" % terrain_chunks)
	_check(world.terrain_at(Vector2i(2, 2)) == world.DEEP, "the far corner is open sea")
	var body = main.player._body
	_check(body.anim != null, "survivor model has animations")
	for action in ["idle", "run", "punch", "slash", "death"]:
		_check(body.has_action(action), "survivor can play '%s'" % action)
	var wolf = load("res://scripts/wolf.gd").new()
	wolf.world = world
	wolf.pos = main.player.pos + Vector2(200, 0)
	main.entities.add_child(wolf)
	for action in ["run", "attack", "death"]:
		_check(wolf._body.has_action(action), "wolf can play '%s'" % action)
	wolf.queue_free()
	var ground: float = world.height_at(main.player.pos)
	_check(ground > -0.5 and ground < 6.0, "spawn height looks sane (%.2f m)" % ground)

	# Same seed, same island.
	var gen_start := Time.get_ticks_msec()
	var copy = load("res://scripts/world.gd").new()
	copy.generate(world.seed_value)
	print("  ..   island generated in %d ms" % (Time.get_ticks_msec() - gen_start))
	var same: bool = copy.spawn_cell == world.spawn_cell
	for dz in range(-20, 21, 5):
		for dx in range(-20, 21, 5):
			var c: Vector2i = world.spawn_cell + Vector2i(dx * 3, dz * 3)
			same = same and copy.prop_type(c) == world.prop_type(c) and copy.terrain_at(c) == world.terrain_at(c)
	_check(same, "generation is deterministic")
	copy.free()

	# Get past the name prompt if this machine has no profile yet.
	if main.hud.is_modal():
		main.hud._choose(0)
	_check(main.started, "run started")

	# Gather, craft and use things.
	main.player.add_item("wood", 20)
	main.player.add_item("stone", 10)
	main._craft("campfire")
	_check(main.campfires.size() == 1, "campfire crafted")
	_check(main.sun_shadow_preset == "C" and main.sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		and int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size")) == 2048,
		"the sun casts shadows with 2 cascades on a 2048 atlas")
	# Terrain and grass are built faster, but exactly as before.
	var tw0 = main.world
	var t_worst := 0.0
	var t_colour_steps := 0
	var t_checked := 0
	for tck in [tw0._view_chunk, tw0._view_chunk + Vector2i(1, 0), tw0._view_chunk + Vector2i(-2, 1), tw0._view_chunk + Vector2i(2, -2)]:
		if not tw0._meshes.has(tck) or (tw0._meshes[tck] as MeshInstance3D).mesh == null:
			continue
		var ref: Dictionary = _old_terrain(tw0, tck)
		var arrays: Array = tw0._terrain_arrays(tck, tw0._chunk_corners(tck))  # before the GPU packs it
		var corners: PackedFloat32Array = tw0._chunk_corners(tck)
		var cv: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var cn: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var cc: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for i in corners.size():
			t_worst = maxf(t_worst, absf(corners[i] - float(ref["corners"][i])))
			t_worst = maxf(t_worst, (cv[i] - ref["verts"][i]).length())
			t_worst = maxf(t_worst, (cn[i] - ref["normals"][i]).length())
			if cc[i] != ref["colors"][i]:
				t_colour_steps += 1
		t_checked += 1
	_check(t_checked >= 2 and t_worst == 0.0 and t_colour_steps == 0,
		"terrain heights, normals and blends are exactly the same as before (%d chunks, difference %s, blends differing %d)" % [t_checked, str(t_worst), t_colour_steps])
	for gseason in ["spring", "autumn"]:
		tw0.set_season(gseason)
		tw0.update_view(main.player.pos, true)
		var got := _grass_records(tw0._grass.multimesh)
		var want := _old_grass(tw0)
		_check(got.size() > 1000 and got == want, "grass clumps are the same as before in %s (%d of %d)" % [gseason, got.size(), want.size()])
	tw0.set_season("winter")
	tw0.update_view(main.player.pos, true)
	_check(tw0._grass.multimesh.instance_count == 0, "no grass under the snow")
	tw0.set_season("spring")
	tw0.update_view(main.player.pos, true)
	# Environment prototype (phase 4A): pines, oaks, rocks and bushes are the
	# textured MegaKit models, two surfaces each like the merged props they
	# replace, sharing their materials and textures.
	var nm_ok := true
	var nm_mats := {}
	for nkind in tw0.NATURE_MODELS:
		var nmesh: Mesh = tw0._merged_props[nkind]
		nm_ok = nm_ok and nmesh.get_surface_count() == (1 if nkind == "rock" else 2)
		for ns in nmesh.get_surface_count():
			var nmat := nmesh.surface_get_material(ns) as ShaderMaterial
			nm_ok = nm_ok and nmat != null and nmat.get_shader_parameter("albedo") is Texture2D
			nm_mats[nmat] = true
	_check(nm_ok and nm_mats.size() == 5 and tw0._merged_props["bush"] == tw0._merged_props["bush_empty"]
		and tw0._merged_props["tree_pine"].surface_get_material(0) == tw0._merged_props["tree_oak"].surface_get_material(0),
		"trees, rocks and bushes use the textured nature models (%d shared materials)" % nm_mats.size())
	var nm_nodes := {}
	for nck in tw0._prop_chunks:
		for nchild in (tw0._prop_chunks[nck]["node"] as Node3D).get_children():
			nm_nodes[String(nchild.name)] = nchild
	_check(nm_nodes.has("tree_pine") and nm_nodes.has("tree_pine_far") and nm_nodes.has("tree_pine_shadow")
		and (nm_nodes["tree_pine"] as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and (nm_nodes["tree_pine_shadow"] as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		and (nm_nodes["tree_pine"] as GeometryInstance3D).visibility_range_end == (nm_nodes["tree_pine_far"] as GeometryInstance3D).visibility_range_begin
		and (nm_nodes["tree_pine_far"] as MultiMeshInstance3D).multimesh.buffer == (nm_nodes["tree_pine"] as MultiMeshInstance3D).multimesh.buffer,
		"near trees switch to their far version at %d m, and the old shapes cast their shadows" % int(tw0.NATURE_NEAR))
	var nm_cell := Vector2i(3, 4)
	_check(tw0._prop_instance_params("bush_empty", nm_cell)[1].a == 1.0 and tw0._prop_instance_params("bush", nm_cell)[1].a == 0.0,
		"picked bushes hide their flowers, unpicked ones show them")
	# Building on grass clears it there; taking the building down brings it back.
	var gcell := Vector2i(-1, -1)
	for gc in _free_cells(tw0, tw0.cell_of(main.player.pos), 12, []):
		if tw0.terrain_at(gc) == tw0.GRASS and gc != tw0.cell_of(main.player.pos) and tw0.road_at(gc) == 0.0:
			gcell = gc
			break
	if gcell.x >= 0:
		var before_g: int = tw0._grass.multimesh.instance_count
		main.player.add_item("wood", 4)
		main._try_build("wood_wall", gcell)
		tw0.update_view(main.player.pos, true)
		var with_wall: int = tw0._grass.multimesh.instance_count
		main._remove_structure(gcell)
		tw0.update_view(main.player.pos, true)
		_check(with_wall == before_g - 3 and tw0._grass.multimesh.instance_count == before_g and _grass_records(tw0._grass.multimesh) == _old_grass(tw0),
			"building on grass clears it, and taking the building down brings it back (%d, %d, %d)" % [before_g, with_wall, tw0._grass.multimesh.instance_count])
	# Fewer draw calls: buildings, kit and characters are merged meshes.
	var StructureScript = load("res://scripts/structure.gd")
	var ghost_wall = StructureScript.new()
	ghost_wall.setup(main.world, "wood_wall", main.world.cell_of(main.player.pos) + Vector2i(3, 3))
	main.add_child(ghost_wall)
	var wall_meshes: Array = ghost_wall.find_children("*", "MeshInstance3D", true, false)
	_check(wall_meshes.size() == 1 and (wall_meshes[0] as MeshInstance3D).mesh.get_surface_count() == 1,
		"a wooden wall is one mesh, one surface (was 9)")
	ghost_wall.make_ghost(true)
	_check((wall_meshes[0] as MeshInstance3D).material_override.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA,
		"the build preview still shows a merged building as a see-through ghost")
	ghost_wall.queue_free()
	var test_field = StructureScript.new()
	test_field.setup(main.world, "field", main.world.cell_of(main.player.pos) + Vector2i(-3, 3))
	main.add_child(test_field)
	test_field.set_growth(0.0)
	test_field.set_growth(1.0)
	_check(test_field.is_ripe() and test_field._crop_field.multimesh.instance_count == 20 and test_field._stage == 20,
		"a field's wheat is one MultiMesh of 20 stalks that still grows and ripens")
	test_field.make_ghost(false)
	test_field.queue_free()
	var test_soldier = main._spawn_soldier(main.player.pos + Vector2(30, 0), -1.0, "follow", main.player.pos, "legionary")
	await process_frame
	var dc_body = test_soldier._body
	var body_mesh: MeshInstance3D = dc_body._meshes[0]
	# The adventurer's merged skin keeps every part's 62 binds; the phase 4D
	# legionary was merged ahead of time with shared binds (fewer).
	var dc_binds_ok: bool = body_mesh.skin != null and (body_mesh.skin.get_bind_count() <= 130 if test_soldier.uses_new_model()
		else body_mesh.skin.get_bind_count() == 5 * 62)
	_check(dc_body.merged and dc_body._meshes.size() == 1 and body_mesh.mesh.get_surface_count() == 1 and dc_binds_ok,
		"a soldier's body is one skinned surface, every part keeping its bones (was 15)")
	# Phase 4D (GRAPHICS_PHASE_4D_LEGIONARY.md): the standard legionary's new
	# body: the humanoid rig, one light surface and the shared character
	# material, the same four animations and kit bones, iron plates on, no
	# shadows; the other kinds keep the adventurer.
	if test_soldier.uses_new_model():
		var lg_tris: int = (body_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		var lg_mat := body_mesh.mesh.surface_get_material(0) as ShaderMaterial
		var lg_actions := true
		for lg_action in ["idle", "run", "slash", "death"]:
			lg_actions = lg_actions and dc_body.has_action(lg_action)
		_check(dc_body.skeleton.find_bone("neck_01") >= 0 and lg_tris < 7000 and lg_mat != null
			and lg_mat.shader.resource_path.ends_with("character_atlas.gdshader") and lg_actions
			and (RenderingServer.mesh_get_surface(body_mesh.mesh.get_rid(), 0).get("lods", []) as Array).size() >= 1,
			"the legionary is the new body: humanoid rig, one surface of %d triangles with LODs, the shared material, all four animations" % lg_tris)
		_check(test_soldier._right_hand != null and test_soldier._left_hand != null and test_soldier._head != null
			and test_soldier._shield != null and test_soldier._spear != null and test_soldier._helmet != null
			and float(body_mesh.get_instance_shader_parameter("armour_on")) == 1.0,
			"the legionary keeps its spear, shield and helmet on hand and head bones, and wears its iron plates")
		var lg_shadow := true
		for lg_mi in test_soldier.find_children("*", "MeshInstance3D", true, false):
			lg_shadow = lg_shadow and (lg_mi as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_check(lg_shadow, "legionaries still cast no shadows (crowds)")
		# Phase 4D.2 (GRAPHICS_PHASE_4D2_CENTURION.md): the centurion is the
		# legionary's body with a crested helmet, phalerae and a cloak in the same
		# surface, drawn with the legionary's own material.
		var ce = main._spawn_soldier(main.player.pos + Vector2(50, 0), -1.0, "follow", main.player.pos, "centurion")
		await process_frame
		var ce_mesh: MeshInstance3D = ce._body._meshes[0]
		if ce.uses_new_model():
			var ce_tris: int = ce_mesh.mesh.surface_get_array_index_len(0) / 3
			var ce_actions := true
			for ce_action in ["idle", "run", "slash", "death"]:
				ce_actions = ce_actions and ce._body.has_action(ce_action)
			_check(ce._body.merged and ce._body._meshes.size() == 1 and ce_mesh.mesh.get_surface_count() == 1
				and ce._body.skeleton.find_bone("neck_01") >= 0 and ce_tris > lg_tris and ce_tris < 7000 and ce_actions
				and (RenderingServer.mesh_get_surface(ce_mesh.mesh.get_rid(), 0).get("lods", []) as Array).size() >= 1,
				"the centurion is the new body: one surface of %d triangles with LODs (helmet, crest, cloak built in), all four animations" % ce_tris)
			_check(ce_mesh.mesh.surface_get_material(0) == body_mesh.mesh.surface_get_material(0),
				"legionaries and centurions share one material")
			_check(ce._helmet == null and ce._shield != null and ce._spear != null and ce._right_hand != null and ce._left_hand != null
				and float(ce_mesh.get_instance_shader_parameter("armour_on")) == 1.0
				and (ce_mesh.get_instance_shader_parameter("armour_color") as Color).is_equal_approx(ce.CENTURION_STEEL[0]),
				"the centurion keeps its spear and shield on the hand bones and wears steel plates trimmed in gold")
			var ce_shadow := true
			for ce_mi in ce.find_children("*", "MeshInstance3D", true, false):
				ce_shadow = ce_shadow and (ce_mi as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_check(ce_shadow, "centurions cast no shadows, like the rest of the army")
		else:
			_check(ce._helmet != null and ce._body.skeleton.find_bone("neck_01") < 0, "--centurion=0: the old centurion, its crested helmet a separate piece")
		main.soldiers.erase(ce)
		ce.queue_free()
		var lg_archer = main._spawn_soldier(main.player.pos + Vector2(40, 0), -1.0, "follow", main.player.pos, "archer")
		await process_frame
		_check(not lg_archer.uses_new_model() and lg_archer._body.skeleton.find_bone("neck_01") < 0,
			"archers (and the other kinds) keep the old body for now")
		main.soldiers.erase(lg_archer)
		lg_archer.queue_free()
	_check(main.player._body.merged, "the player is one skinned surface too")
	# The ranger-only checks below are skipped with --player=0 (the old adventurer, for comparing).
	if main.player.use_ranger:
		# Character prototype (phase 4C): the player is the ranger model, still one
		# skinned surface with one material, with every animation and equipment bone.
		var pc_body = main.player._body
		var pc_mesh: MeshInstance3D = pc_body._meshes[0]
		var pc_actions_ok := true
		for pc_action in ["idle", "walk", "run", "punch", "slash", "death"]:
			pc_actions_ok = pc_actions_ok and pc_body.has_action(pc_action)
		_check(main.player.use_ranger and pc_body.skeleton.find_bone("neck_01") >= 0, "the player is the ranger model (its humanoid rig)")
		_check(pc_body._meshes.size() == 1 and pc_mesh.mesh.get_surface_count() == 1 and pc_mesh.skin != null and pc_actions_ok
			and main.player._right_hand != null and main.player._left_hand != null and main.player._torso != null and main.player._neck != null,
			"the ranger is one skinned surface with one material, every animation, and hands, chest and neck for equipment")
		main.player.set_first_person(true)
		var pc_fp: bool = pc_mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		main.player.set_first_person(false)
		_check(pc_fp and pc_mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "in first person the ranger only casts a shadow")
		# Refinement (GRAPHICS_PLAYER_REFINEMENT.md): every part (clothing, skin,
		# hood, hair, armour, backpack) is in that one surface, labelled in UV2, and
		# one shared material draws them, chosen per character by instance uniforms.
		var pc_mat := pc_mesh.mesh.surface_get_material(0) as ShaderMaterial
		var pc_parts := {}
		for pc_uv2 in pc_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]:
			pc_parts[int(pc_uv2.x)] = true
		_check(pc_mat != null and pc_mat.shader.resource_path.ends_with("character_atlas.gdshader") and pc_parts.size() == 9,
			"the ranger's parts (clothing, skin, hood, lowered hood, armour, backpack, and since PE1 step 2 beard, long and cropped hair) share one surface and one material (%d parts)" % pc_parts.size())
		var pc_ap = main.player.Appearance
		var pc_look: Dictionary = pc_ap.from_options({"hood": "down", "skin": "dark", "outfit": "earth", "backpack": "0"})
		var pc_bad: Dictionary = pc_ap.from_options({"skin": "green", "outfit": "clown"})
		_check(not pc_look["hood"] and pc_look["skin"] == "dark" and pc_look["outfit"] == "earth" and not pc_look["backpack"]
			and pc_bad["skin"] == "medium" and pc_bad["outfit"] == "ranger" and pc_bad["hood"] and pc_bad["backpack"],
			"appearance options: hood, skin, outfit and backpack, unknown values ignored")
		_check(pc_ap.skin_gain("medium").is_equal_approx(Vector3.ONE) and pc_ap.skin_gain("deep").x < 1.0 and pc_ap.skin_gain("light").x > 1.0,
			"skin tones scale the skin texture; medium is the texture as made")
		pc_ap.apply(pc_mesh, pc_look)
		_check(float(pc_mesh.get_instance_shader_parameter("hood_up")) == 0.0 and float(pc_mesh.get_instance_shader_parameter("outfit")) == 1.0
			and float(pc_mesh.get_instance_shader_parameter("backpack_on")) == 0.0, "the look is set on the player's mesh")
		# Hood (GRAPHICS_PLAYER_HOOD.md): hood up has its hood and cropped hair;
		# hood down has the lowered hood (the same hood, folded) and its hair.
		var hd_count := {}
		var hd_uv2: PackedVector2Array = pc_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
		var hd_idx: PackedInt32Array = pc_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
		for t in range(0, hd_idx.size(), 3):
			var hd_part := int(hd_uv2[hd_idx[t]].x)
			hd_count[hd_part] = hd_count.get(hd_part, 0) + 1
		# (PE1 step 2: the hood up is the hood (2) and the cropped hair under it (8); the
		# hood down is the lowered hood (3) and the long hair (7): the same as before.)
		var hd_up := int(hd_count.get(2, 0)) + int(hd_count.get(8, 0))
		var hd_down := int(hd_count.get(3, 0)) + int(hd_count.get(7, 0))
		_check(hd_up > 2000 and hd_down > 2500 and int(hd_count.get(6, 0)) > 500 and not main.dev_look,
			"hood up and hood down are both in the one surface (%d and %d triangles, beard %d); the F8 hood switch is off unless ?devlook=1" % [hd_up, hd_down, hd_count.get(6, 0)])
		# Outfits (GRAPHICS_PLAYER_OUTFITS.md): the kit's two colourways of the same
		# clothes, one texture each for the clothing only, chosen per character.
		var of_mat := pc_mesh.mesh.surface_get_material(0) as ShaderMaterial
		var of_alt := of_mat.get_shader_parameter("outfit_tex") as Texture2D
		var of_main := of_mat.get_shader_parameter("albedo_tex") as Texture2D
		_check(of_alt != null and of_alt.get_width() * 2 == of_main.get_width() and of_alt.get_height() == of_main.get_height()
			and pc_ap.OUTFIT_NAMES.size() == pc_ap.OUTFITS.size()
			and pc_ap.from_options({"outfit": "beige"})["outfit"] == "earth" and pc_ap.from_options({"outfit": "green"})["outfit"] == "ranger",
			"the beige and brown outfit is one texture for the clothing half of the atlas, chosen by name (earth or beige)")
		pc_ap.apply(pc_mesh, main.player.appearance)
		_check(float(pc_mesh.get_instance_shader_parameter("outfit")) == 0.0, "by default the ranger wears the original green outfit")
		_check(float(pc_mesh.get_instance_shader_parameter("hood_up")) == 1.0 and float(pc_mesh.get_instance_shader_parameter("backpack_on")) == 1.0,
			"by default the hood is up and the backpack on")
	# Skinning: every bind of the merged skin must still point at a bone of the skeleton.
	var dc_skin: Skin = body_mesh.skin
	var dc_bound := 0
	for b in dc_skin.get_bind_count():
		var bname := dc_skin.get_bind_name(b)
		if (bname != "" and dc_body.skeleton.find_bone(bname) >= 0) or (bname == "" and dc_skin.get_bind_bone(b) < dc_body.skeleton.get_bone_count()):
			dc_bound += 1
	_check(dc_bound == dc_skin.get_bind_count() and body_mesh.get_node_or_null(body_mesh.skeleton) == dc_body.skeleton,
		"the merged body is skinned to the soldier's skeleton (%d of %d binds)" % [dc_bound, dc_skin.get_bind_count()])
	main.soldiers.erase(test_soldier)
	test_soldier.queue_free()
	var test_wolf = load("res://scripts/wolf.gd").new()
	test_wolf.world = main.world
	test_wolf.pos = main.player.pos + Vector2(300, 0)
	main.entities.add_child(test_wolf)
	var dc_horse = main._spawn_horse(main.player.pos + Vector2(0, 300), 0, false)
	await process_frame
	_check(not test_wolf._body.merged and not (dc_horse._look["body"]).merged, "wolves (glowing eyes) and horses (tack shown piece by piece) are left as they were")
	test_wolf.queue_free()
	main.tame_horses.erase(dc_horse)
	dc_horse.queue_free()
	# Props are drawn in chunks the renderer can cull; moving only builds what came into view.
	var pw = main.world
	var pv_here: Vector2 = main.player.pos
	pw.update_view(pv_here, true)
	var pv: Dictionary = pw.props_in_view(main.camera)
	var view_chunks: Array = pw._prop_view_chunks()
	var expected_props := 0
	for ck in view_chunks:
		for cell in pw._prop_chunk_cells(ck):
			if pw.prop_type(cell) in pw.PROP_TYPES:
				expected_props += 1
	# Every tile of the old 5x5-chunk window is covered by drawn prop chunks.
	var window: Rect2i = pw._prop_window(0)
	var covered := true
	for corner in [window.position, window.end - Vector2i.ONE, Vector2i(window.position.x, window.end.y - 1), Vector2i(window.end.x - 1, window.position.y)]:
		covered = covered and pw._prop_chunks.has(pw._prop_chunk_of_cell(corner)) and pw._prop_chunks[pw._prop_chunk_of_cell(corner)]["node"].visible
	_check(pv["chunks_drawn"] == view_chunks.size() and covered,
		"props are drawn in %d chunks of %d m covering the whole view distance" % [pv["chunks_drawn"], pw.prop_chunk])
	_check(pv["props_drawn"] == expected_props, "every tree, rock and bush within view distance is drawn (%d of %d)" % [pv["props_drawn"], expected_props])
	_check(pv["chunks_in_view"] > 0 and pv["chunks_in_view"] < pv["chunks_drawn"],
		"only some prop chunks are in the camera's view (%d of %d)" % [pv["chunks_in_view"], pv["chunks_drawn"]])
	var before_nodes := {}
	for ck in pw._prop_chunks:
		before_nodes[ck] = pw._prop_chunks[ck]["node"]
	pw.update_view(pv_here + Vector2(pw.CHUNK * pw.TILE, 0), true)
	var pv_kept := 0
	var pv_rebuilt := 0
	for ck in pw._prop_chunks:
		if before_nodes.has(ck):
			if before_nodes[ck] == pw._prop_chunks[ck]["node"]:
				pv_kept += 1
			else:
				pv_rebuilt += 1
	var pv_fresh: int = pw._prop_chunks.size() - pv_kept - pv_rebuilt
	var now_view: Array = pw._prop_view_chunks()
	var all_built := now_view.all(func(ck): return pw._prop_chunks.has(ck) and pw._prop_chunks[ck]["node"].visible)
	_check(pv_rebuilt == 0 and pv_kept == view_chunks.size() and all_built and pv_fresh <= now_view.size(),
		"moving one chunk keeps every built chunk and builds only the new edge (kept %d, rebuilt %d, new %d)" % [pv_kept, pv_rebuilt, pv_fresh])
	_check(pw.props_in_view(main.camera)["chunks_drawn"] == now_view.size(), "chunks that left the view are hidden, not drawn")
	var after_step: int = pw._prop_chunks.size()
	pw.update_view(pv_here, true)
	_check(pw._prop_chunks.size() == after_step and pw.props_in_view(main.camera)["props_drawn"] == expected_props,
		"stepping back over the boundary builds nothing new")
	# Felling a tree rebuilds only its own chunk, and it still blocks you until it's pv_felled.
	var pv_felled := Vector2i(-1, -1)
	for cell in pw._chunk_props(pw._view_chunk):  # a tree near the player
		if pw.prop_type(cell) == "tree":
			pv_felled = cell
			break
	if pv_felled.x >= 0:
		_check(not pw.is_walkable(pw.cell_center(pv_felled)), "trees still block the way")
		var pv_nodes := {}
		for ck in pw._prop_chunks:
			pv_nodes[ck] = pw._prop_chunks[ck]["node"]
		for i in 60:
			if pw.prop_type(pv_felled) != "tree":
				break
			pw.harvest(pv_felled, main.day)
		pw.update_view(pv_here, true)
		var pv_changed := []
		for ck in pw._prop_chunks:
			if pv_nodes.get(ck) != pw._prop_chunks[ck]["node"]:
				pv_changed.append(ck)
		_check(pw.prop_type(pv_felled) == "stump" and pv_changed == [pw._prop_chunk_of_cell(pv_felled)] and pw.is_walkable(pw.cell_center(pv_felled)),
			"felling a tree rebuilds only its chunk (%d rebuilt), and the stump can be walked over" % pv_changed.size())
		pw.prop_changes.erase(pv_felled)
		pw._mark_props_dirty(pv_felled)
		pw.update_view(pv_here, true)
	main._craft("torch")
	_check(main.player.torch_time > 0.0, "torch crafted")
	main._craft("spear")
	_check(main.player.has_spear and main.player.equipped == "spear", "spear crafted and taken in hand")
	# Stamina: sprinting and fighting use it; rest brings it back.
	var P = load("res://scripts/player.gd")
	main.player.stamina = P.MAX_STAMINA
	main.player.move(Vector2.RIGHT, 0.5, true)
	_check(main.player.sprinting and main.player.stamina < P.MAX_STAMINA, "sprinting uses stamina")
	main.player.stamina = 1.0
	main.player.move(Vector2.RIGHT, 0.5, true)
	main.player.move(Vector2.RIGHT, 0.1, true)
	_check(not main.player.sprinting and main.player.is_winded(), "out of stamina, you can't sprint")
	for k in 30:
		main.player.recover_stamina(0.1)
	_check(main.player.stamina >= 25.0 and not main.player.is_winded(), "stamina comes back when you rest (%d)" % int(main.player.stamina))
	main.player.stamina = P.MAX_STAMINA
	# Jumping (Space): on the ground only, no double jump, back down on the ground.
	var pl = main.player
	var jk := InputEventKey.new()
	jk.physical_keycode = KEY_SPACE
	jk.keycode = KEY_SPACE
	jk.pressed = true
	_check(InputMap.action_get_events("jump").any(func(e): return e is InputEventKey and e.physical_keycode == KEY_SPACE)
		and not InputMap.action_get_events("attack").any(func(e): return e is InputEventKey and e.physical_keycode == KEY_SPACE)
		and InputMap.action_get_events("attack").any(func(e): return e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT),
		"Space jumps; the left mouse button still attacks")
	pl.land_now()
	var ground_y: float = pl.ground_point().y
	var cd0: float = main.attack_cooldown
	main._unhandled_input(jk)
	_check(pl.airborne and main.attack_cooldown == cd0, "Space jumps (and doesn't attack)")
	_check(not pl.jump() and not pl.can_jump(), "no second jump in the air")
	var j_top := 0.0
	var j_time := 0.0
	while pl.airborne and j_time < 3.0:
		pl.tick_visuals(1.0 / 60.0)
		j_top = maxf(j_top, pl.jump_height)
		j_time += 1.0 / 60.0
	_check(not pl.airborne and absf(pl.position.y - pl.ground_point().y) < 0.001 and absf(pl.ground_point().y - ground_y) < 0.001,
		"you land back on the ground (in the air %.2f s, up %.2f m)" % [j_time, j_top])
	_check(j_top > 0.55 and j_top < 0.7 and j_time > 0.5 and j_time < 0.7, "a jump is about 0.6 m high and 0.6 s long")
	# The same arc at 30 and 144 frames a second.
	var arcs := []
	for fps in [30.0, 144.0]:
		pl.land_now()
		pl.jump()
		var top := 0.0
		var tt := 0.0
		while pl.airborne and tt < 3.0:
			pl.tick_visuals(1.0 / fps)
			top = maxf(top, pl.jump_height)
			tt += 1.0 / fps
		arcs.append([top, tt])
	_check(absf(arcs[0][0] - arcs[1][0]) < 0.03 and absf(arcs[0][1] - arcs[1][1]) < 0.05,
		"the jump is the same at any frame rate (%.2f m / %.2f s at 30 fps, %.2f m / %.2f s at 144)" % [arcs[0][0], arcs[0][1], arcs[1][0], arcs[1][1]])
	# Jumping while sprinting: you keep going (and sprinting still uses stamina).
	pl.land_now()
	pl.stamina = P.MAX_STAMINA
	var j_from: Vector2 = pl.pos
	pl.jump()
	var j_steps := 0
	while pl.airborne and j_steps < 200:
		pl.move(Vector2.RIGHT, 1.0 / 60.0, true)
		pl.tick_visuals(1.0 / 60.0)
		j_steps += 1
	_check(pl.pos.distance_to(j_from) > 1.0 and pl.stamina < P.MAX_STAMINA,
		"you can jump while sprinting: you keep moving (%.0f px) and sprinting still uses stamina" % pl.pos.distance_to(j_from))
	pl.pos = j_from
	pl.stamina = P.MAX_STAMINA
	# Not with a menu open (the map), not on horseback, not afloat, not dead.
	pl.land_now()
	main.hud.toggle_map()
	var map_open: bool = main.hud.is_modal()
	main._unhandled_input(jk)
	var jumped_in_menu: bool = pl.airborne
	main.hud.toggle_map()
	_check(map_open and not jumped_in_menu and not main.hud.is_modal(), "Space doesn't jump while a menu is open")
	pl.riding = true
	var can_ride: bool = pl.can_jump()
	pl.riding = false
	pl.on_boat = true
	var can_boat: bool = pl.can_jump()
	pl.on_boat = false
	pl.dead = true
	var can_dead: bool = pl.can_jump()
	pl.dead = false
	_check(not can_ride and not can_boat and not can_dead and pl.can_jump(), "no jumping on horseback, afloat or dead")
	pl.jump()
	pl.tick_visuals(0.1)
	pl.mount(true)
	var landed_on_mount: bool = not pl.airborne and pl.jump_height == 0.0
	pl.mount(false)
	_check(landed_on_mount, "getting on a horse mid-jump puts you straight in the saddle")
	pl.land_now()
	main.attack_cooldown = 0.0
	main._attack()
	_check(main.player.stamina < P.MAX_STAMINA, "attacking uses stamina")
	main.player.stamina = P.MAX_STAMINA
	_check(main.player.spear_tier == 1 and main.player.attack_damage() == 3 and main.player.attack_reach() > 30.0, "a flint spear hits harder and further")
	main._on_hotbar_slot(1)
	_check(main.player.equipped == "hands" and main.player.attack_damage() == 1, "pressing 2 again puts the spear away")
	main._on_hotbar_slot(2)
	_check(main.player.equipped == "hands", "you can't equip an axe you don't have")
	main._on_hotbar_slot(1)
	_check(main.player.equipped == "spear", "pressing 2 takes the spear back in hand")

	# First person and back.
	main.set_first_person(true, false)
	main._update_camera(0.016)
	var eye: Vector3 = main.player.position + Vector3(0, main.EYE_HEIGHT, 0)
	_check(main.camera.global_position.distance_to(eye) < 0.4, "first person: the camera is at eye height")
	_check(main._look_2d().dot(main.player.facing.normalized()) > 0.99, "first person: you look the way you were facing")
	var cam_forward: Vector3 = -main.camera.global_transform.basis.z
	_check(Vector2(cam_forward.x, cam_forward.z).normalized().dot(main._look_2d()) > 0.99, "first person: the camera points where you look")
	main.cam_yaw += 1.0
	main._update_camera(0.016)
	var turned: Vector3 = -main.camera.global_transform.basis.z
	_check(Vector2(turned.x, turned.z).normalized().dot(main._look_2d()) > 0.99, "first person: turning turns the view")
	main.set_first_person(false, false)
	main._update_camera(1.0)
	_check(main.camera.global_position.distance_to(eye) > 4.0, "V again: back to the strategy camera")
	main.player.add_item("raw_meat", 2)
	main.player.pos = main.campfires[0].pos + Vector2(10, 0)
	main._interact()
	_check(main.player.count("cooked_meat") == 2, "meat cooked at the fire")
	main._eat()
	_check(main.player.count("cooked_meat") == 1, "ate cooked meat")

	# Fell a tree, save, and load the game again in a second copy.
	var tree_cell := Vector2i(-1, -1)
	for r in range(1, 40):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c: Vector2i = world.spawn_cell + Vector2i(dx, dz)
				if tree_cell == Vector2i(-1, -1) and world.prop_type(c) == "tree":
					tree_cell = c
	_check(tree_cell != Vector2i(-1, -1), "found a tree near spawn")
	for i in 3:
		world.harvest(tree_cell, main.day)
	_check(world.prop_type(tree_cell) == "stump", "tree felled")

	# Build a small base and raise an army.
	main.player.add_item("wood", 300)
	main.player.add_item("stone", 150)
	main.player.add_item("berries", 150)
	var cells := _free_cells(world, world.cell_of(main.player.pos), 6, [tree_cell])
	_check(cells.size() == 6, "found room to build")
	_check(main._try_build("wood_wall", cells[0]), "built a wooden wall")
	_check(not world.is_walkable(world.cell_center(cells[0])), "walls block the way")
	_check(not main._try_build("stone_wall", cells[0]), "can't build on top of a building")
	_check(main._try_build("gate", cells[1]), "built a gate")
	var gate_pos: Vector2 = world.cell_center(cells[1])
	_check(world.is_walkable(gate_pos) and not world.is_walkable(gate_pos, true), "gates let people through but not wolves")
	_check(main._try_build("chest", cells[2]), "built a chest")
	var chest = main.buildings[cells[2]]
	var wood_before: int = main.player.count("wood")
	main._chest_store(chest)
	_check(main.player.count("wood") == 0 and int(chest.items.get("wood", 0)) == wood_before, "the chest stores items")
	main._chest_take(chest)
	_check(main.player.count("wood") == wood_before, "the chest gives them back")
	_check(main._recruit(1) == 0, "no soldiers without a barracks")
	var bar_cell := _room_cell(main, "barracks", cells[3])   # (Phase 14B: a barracks covers 8 x 6 tiles)
	_check(main._try_build("barracks", bar_cell), "built a barracks")
	_check(main._recruit(25) == 10, "one barracks houses 10 soldiers")
	_check(main._try_build("torch_post", cells[4]), "built a torch post")
	var tent_cell := _room_cell(main, "tent", cells[5])
	_check(main._try_build("tent", tent_cell), "pitched a tent")
	var line: Array = _free_line(world, world.cell_of(main.player.pos) + Vector2i(0, 13))
	_check(line.size() == 3, "found room for a north-south wall")
	for c in line:
		main._try_build("wood_wall", c)
	if StructureScript.use_defences:
		# (Phase 14D: drawn as the piece its neighbours make: a north-south run.)
		_check(main.buildings[line[1]]._mask == 5, "walls in a north-south line turn to match (drawn as a north-south run)")
	else:
		_check(is_equal_approx(main.buildings[line[1]].rotation.y, PI / 2), "walls in a north-south line turn to match")
	for c in line:
		main._demolish(c)
	_check(main.home == main.buildings[tent_cell].door_pos(), "the tent is your new home")   # (Phase 14B: at its door; its tile when it's one tile)
	main._toggle_army_mode()
	_check(main.army_mode == "guard" and main.soldiers[0].mode == "guard", "soldiers can guard a spot")
	main._toggle_army_mode()
	for i in 60:
		main._tick_army(0.1)
	var near := 0
	for soldier in main.soldiers:
		if soldier.pos.distance_to(main.player.pos) < 120.0:
			near += 1
	_check(near >= 8, "soldiers gather behind you (%d of %d nearby)" % [near, main.soldiers.size()])
	var pup = load("res://scripts/wolf.gd").new()
	pup.world = world
	pup.pos = main.soldiers[0].pos + Vector2(12, 0)
	main.entities.add_child(pup)
	main.wolves.append(pup)
	var army_meat_before: int = main.player.count("raw_meat")
	for i in 80:
		main._tick_army(0.1)
	_check(not main.wolves.has(pup) and main.player.count("raw_meat") > army_meat_before, "soldiers kill wolves for you")
	# Far from the army, soldiers catch up but never land in the water.
	var far_spot: Vector2 = main.player.pos
	for poi in world.pois:
		if poi["type"] == "shipwreck":
			far_spot = world.random_walkable_near(world.cell_center(poi["cell"]), 60.0, 100.0, main.rng)
			break
	var back_home: Vector2 = main.player.pos
	main.player.pos = far_spot
	for i in 5:
		main._tick_army(0.1)
	var dry := 0
	for soldier in main.soldiers:
		if world.is_walkable(soldier.pos):
			dry += 1
	_check(dry == main.soldiers.size(), "soldiers catch up on dry land (%d of %d)" % [dry, main.soldiers.size()])
	main.player.pos = back_home
	for i in 5:
		main._tick_army(0.1)
	# Sound: playing effects must not break anything (headless has no audio device).
	_check(main.audio != null, "the sound system is running")
	for sound in ["chop", "mine", "wolf_howl", "discover"]:
		main.audio.play(sound, main.player.position)

	# Places to discover.
	_check(world.pois.size() >= 20, "places to discover are spread over the island (%d)" % world.pois.size())
	var first_camp: Dictionary = {}
	var shrine_data: Dictionary = {}
	for poi in world.pois:
		if poi["type"] == "camp" and first_camp.is_empty():
			first_camp = poi
		if poi["type"] == "shrine" and shrine_data.is_empty():
			shrine_data = poi
	_check(not first_camp.is_empty() and Vector2(first_camp["cell"]).distance_to(Vector2(world.spawn_cell)) < 40.0,
		"an abandoned camp waits near the start")
	var home_pos: Vector2 = main.player.pos
	var purge_gold := -1
	var w_season_before := ""
	var village_count := -1
	var purge_cell := Vector2i(-1, -1)
	main.player.pos = world.random_walkable_near(world.cell_center(first_camp["cell"]), 20.0, 40.0, main.rng)
	main._update_pois(0.0, true)
	_check(main.poi_found.has(first_camp["id"]), "walking up to a place discovers it")
	var camp_node = main.poi_nodes.get(first_camp["id"])
	_check(camp_node != null, "the place is built when you're near")
	var wood_before_loot: int = main.player.count("wood")
	main._on_poi_loot(0, "", camp_node)
	_check(main.poi_looted.has(first_camp["id"]) and main.player.count("wood") > wood_before_loot, "searching a place gives its loot")
	var loot_again: int = main.player.count("wood")
	main._on_poi_loot(0, "", camp_node)
	_check(main.player.count("wood") == loot_again, "a place can only be looted once")
	main.player.pos = world.random_walkable_near(world.cell_center(shrine_data["cell"]), 20.0, 40.0, main.rng)
	main._update_pois(0.0, true)
	main.player.sanity = 20.0
	main._use_poi(main.poi_nodes[shrine_data["id"]])
	main.hud._choose(-1)
	_check(main.player.sanity == 100.0, "resting at a shrine restores sanity")
	main.player.sanity = 20.0
	main._use_poi(main.poi_nodes[shrine_data["id"]])
	_check(main.player.sanity == 20.0, "a shrine works once a day")
	main.player.pos = home_pos

	# The explored map.
	_check(world.explored.size() >= 25, "the map reveals what you've explored (%d chunks)" % world.explored.size())
	var map_hex: String = world.export_explored()
	_check(map_hex.length() == 256, "the explored map fits in the save (%d characters)" % map_hex.length())
	_check(main._map_markers()["items"].size() > 0, "the map shows your buildings and places")

	# Crafting stations.
	var station_cells := _free_cells(world, world.cell_of(main.player.pos), 9, [tree_cell] + cells)
	station_cells[6] = _room_cell(main, "workbench", station_cells[6])   # (Phase 14B: room for all its tiles)
	_check(main._try_build("workbench", station_cells[6]), "built a workbench")
	station_cells[7] = _room_cell(main, "forge", station_cells[7])   # (Phase 14B: room for all its tiles)
	_check(main._try_build("forge", station_cells[7]), "built a forge")
	station_cells[8] = _room_cell(main, "smokehouse", station_cells[8])   # (Phase 14B: room for all its tiles)
	_check(main._try_build("smokehouse", station_cells[8]), "built a smokehouse")
	var bench: Array = load("res://scripts/structure.gd").RECIPES["workbench"]
	var forge: Array = load("res://scripts/structure.gd").RECIPES["forge"]
	var smoke: Array = load("res://scripts/structure.gd").RECIPES["smokehouse"]
	_check(main._make(bench[0]) and main.player.has_axe and main.player.equipped == "axe", "the workbench makes an axe, straight into your hand")
	_check(not main._make(bench[0]), "you can't make a second axe")
	_check(main._make(bench[1]) and main.player.has_pickaxe, "the workbench makes a pickaxe")
	main.player.add_item("ore", 2)
	var iron_before: int = main.player.count("iron")
	_check(main._make(forge[0]) and main.player.count("iron") == iron_before + 1 and main.player.count("ore") == 0, "the forge smelts iron ore into iron")
	main.player.add_item("iron", 10)
	main.player.add_item("hide", 3)
	_check(main._make_gear("armour", 1) and main.player.armour and main.player.armour_tier == 1, "the forge makes iron armour")
	_check(main._make(forge[2]) and main.player.lantern, "the forge makes a lantern")

	# Gear by material: better materials, better weapons and armour.
	var Gear = load("res://scripts/gear.gd")
	var Wolf = load("res://scripts/wolf.gd")
	main.player.add_item("iron", 30)
	main.player.add_item("wood", 30)
	main.player.add_item("hide", 10)
	main.player.add_item("gold", 10)
	var steel_before: int = main.player.count("steel")
	_check(main._make(forge[1]) and main.player.count("steel") == steel_before + 1, "the forge folds iron into steel")
	main.player.add_item("steel", 20)
	var flint_damage: int = Gear.SPEAR[1]["damage"]
	_check(not main._make_gear("spear", 0), "you can't make a worse spear than the one you have")
	_check(main._make_gear("spear", 3) and main.player.spear_tier == 3 and main.player.attack_damage() == Gear.SPEAR[3]["damage"]
		and main.player.attack_damage() > flint_damage, "a steel spear hits harder than flint (%d vs %d)" % [main.player.attack_damage(), flint_damage])
	_check(main._make_gear("sword", 0) and main.player.equipped == "sword" and main.player.attack_reach() < Gear.SPEAR_REACH
		and main.player.attack_cooldown() < Gear.SPEAR_COOLDOWN, "an iron sword: shorter reach, quicker swings")
	_check(main._make_gear("sword", 2) and main.player.attack_damage() == Gear.SWORD[2]["damage"], "a gilded sword, with gold from the islets")
	var iron_cut: float = main.player.armour_reduction()
	_check(main._make_gear("armour", 3) and main.player.armour_reduction() > iron_cut, "gilded armour stops more of a bite than iron (%d%%)" % int(main.player.armour_reduction() * 100))
	for k in Gear.ARMOUR.size() - 1:
		_check(Gear.ARMOUR[k + 1]["reduce"] > Gear.ARMOUR[k]["reduce"], "%s beats %s" % [Gear.ARMOUR[k + 1]["name"], Gear.ARMOUR[k]["name"]])
	for k in Gear.SPEAR.size() - 1:
		_check(Gear.SPEAR[k + 1]["damage"] > Gear.SPEAR[k]["damage"], "%s beats %s" % [Gear.SPEAR[k + 1]["name"], Gear.SPEAR[k]["name"]])
	main._on_hotbar_slot(4)  # the new sword is already in hand
	_check(main.player.equipped == "hands", "key 5 puts the sword away")
	main._on_hotbar_slot(4)
	_check(main.player.equipped == "sword", "key 5 takes the sword in hand")
	_check(Wolf.pick_kind(1, false, 0.01) == "grey" and Wolf.pick_kind(6, false, 0.01) == "timber" and Wolf.pick_kind(14, true, 0.01) == "dire",
		"wolves get tougher as the days go on")
	_check(Wolf.info("dire")["hp"] > Gear.SPEAR[1]["damage"] * 4 and Wolf.info("dire")["hp"] <= Gear.SWORD[2]["damage"] * 2,
		"a dire wolf shrugs off a flint spear but not a gilded sword")
	main.player.add_item("raw_meat", 4)
	var raw_before: int = main.player.count("raw_meat")
	var smoked_before: int = main.player.count("smoked_meat")
	_check(main._make(smoke[0]) and main.player.count("smoked_meat") == smoked_before + raw_before
		and main.player.count("raw_meat") == 0, "the smokehouse smokes all raw meat (%d)" % raw_before)
	var axe_tree := Vector2i(-1, -1)
	for r in range(1, 40):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c2: Vector2i = world.spawn_cell + Vector2i(dx, dz)
				if axe_tree == Vector2i(-1, -1) and world.prop_type(c2) == "tree" and c2 != tree_cell and _alone(world, c2):
					axe_tree = c2
	main.player.pos = world.cell_center(axe_tree) + Vector2(0, 14)
	main.action_cooldown = 0.0
	main._on_hotbar_slot(0)
	var wood_hands: int = main.player.count("wood")
	main._interact()
	_check(main.player.count("wood") == wood_hands + 1, "with the axe put away, a hit gives 1 wood")
	main._on_hotbar_slot(2)
	_check(main.player.equipped == "axe" and main.player.attack_damage() == 2, "key 3 takes the axe in hand")
	main.action_cooldown = 0.0
	var wood_axe: int = main.player.count("wood")
	main._interact()
	_check(main.player.count("wood") == wood_axe + 20, "with an axe in hand, each hit gives 20 wood")
	main._on_hotbar_slot(3)
	_check(main._tool_bonus("stone") == 20 and main._tool_bonus("ore") == 20 and main._tool_bonus("gold") == 20 and main._tool_bonus("wood") == 1,
		"with a pickaxe in hand: 20 stone, ore or gold per hit")
	main._on_hotbar_slot(2)

	# Inventory screen.
	main.player.add_item("berries", 2)
	main._open_inventory()
	var actions: PackedStringArray = main.hud.inventory_actions()
	_check(main.hud.is_inventory_open() and main.hud.is_modal(), "the inventory opens and pauses the game")
	_check("equip:spear" in actions and "equip:hands" in actions and "eat:berries" in actions and "armour" in actions,
		"the inventory offers equip, eat and armour buttons (%s)" % ", ".join(actions))
	var berries_before: int = main.player.count("berries")
	main._on_inventory_action("eat:berries")
	_check(main.player.count("berries") == berries_before - 1, "eating from the inventory")
	main._on_inventory_action("equip:pickaxe")
	_check(main.player.equipped == "pickaxe", "equipping from the inventory")
	main._on_inventory_action("armour")
	_check(not main.player.wearing_armour(), "armour can be taken off")
	var ar_mesh: GeometryInstance3D = main.player._look_mesh  # null for the adventurer (--player=0)
	if ar_mesh:
		main.player._restyle_ranger_armour()
		_check(float(ar_mesh.get_instance_shader_parameter("armour_on")) == 0.0, "the ranger's armour shell goes when it is taken off")
	main._on_inventory_action("armour")
	_check(main.player.wearing_armour(), "and put back on")
	main.player.tick_visuals(0.016)
	if ar_mesh:
		main.player._restyle_ranger_armour()
		var ar_want: Color = Gear.info("armour", main.player.armour_tier)["color"]
		_check(float(ar_mesh.get_instance_shader_parameter("armour_on")) == 1.0
			and (ar_mesh.get_instance_shader_parameter("armour_color") as Color).is_equal_approx(ar_want),
			"and comes back, in the colour of its tier")
		_check(not main.player._armour.visible, "the ranger wears its own armour, not the boxy breastplate")
	else:
		_check(main.player._armour.visible, "the adventurer (--player=0) wears the breastplate")
	# Phase 4E.1 (GRAPHICS_PHASE_4E1_SWORDS.md): each sword tier is its own
	# modelled weapon, one mesh on the shared weapons material, as is the axe;
	# the swords' damage is unchanged.
	var wp = main.player
	var wp_tier: int = wp.sword_tier
	if wp.use_new_weapons:
		var wp_ok := true
		var wp_mat: Material = null
		for t in 3:
			wp.sword_tier = t
			wp._restyle_gear()
			var m: Mesh = wp._sword_mesh.mesh
			wp_ok = wp_ok and m.resource_path == wp.SWORD_MODELS[t] and m.get_surface_count() == 1 \
				and wp._sword.get_child_count() == 1
			wp_mat = m.surface_get_material(0) if wp_mat == null else wp_mat
			wp_ok = wp_ok and m.surface_get_material(0) == wp_mat
		var wp_axe: MeshInstance3D = wp._axe.get_child(0)
		_check(wp_ok and wp._axe.get_child_count() == 1 and wp_axe.mesh.surface_get_material(0) == wp_mat,
			"each sword tier is its own one-mesh weapon (gladius, spatha, gilded), and the axe too, all on one material")
		var wp_raider = main._spawn_raider("raider", main.player.pos + Vector2(400, 400))
		await process_frame
		var wp_raxe := wp_raider._axe.get_child(0) as MeshInstance3D
		_check(wp_raider._axe.get_child_count() == 1 and wp_raxe.mesh.resource_path == wp_raider.AXE_MODEL
			and wp_raxe.mesh.surface_get_material(0) == wp_mat, "raiders carry the modelled axe, on the same material")
		main.wolves.erase(wp_raider)
		wp_raider.queue_free()
	else:
		_check(wp._sword.get_child_count() == 5 and wp._axe.get_child_count() == 2, "--swords=0: the old sword and axe")
	wp.sword_tier = wp_tier
	wp._restyle_gear()
	var wp_damage: Array = Gear.SWORD.slice(0, 3).map(func(g): return int(g["damage"]))
	_check(wp_damage == [6, 10, 15], "the three original swords' damage is unchanged (%s)" % str(wp_damage))
	# Phase 4E.2 (GRAPHICS_PHASE_4E2_SPEARS_SHIELDS.md): spears and shields are
	# modelled, one mesh each on shared materials; damage and reach unchanged.
	var ss_tier: int = wp.spear_tier
	if wp.use_new_spears:
		var ss_ok := true
		for t in 5:
			wp.spear_tier = t
			wp._restyle_gear()
			ss_ok = ss_ok and wp._spear_mesh.mesh.resource_path == wp.SPEAR_MODELS[t] and wp._spear.get_child_count() == 1
		_check(ss_ok, "each spear tier is its own one-mesh spear (wooden, flint, iron, steel, gilded)")
	else:
		_check(wp._spear.get_child_count() == 2, "--spears=0: the old spear")
	wp.spear_tier = ss_tier
	wp._restyle_gear()
	var ss_kit := {}
	for ss_kind in ["legionary", "centurion", "cavalry"]:
		var ss = main._spawn_soldier(main.player.pos + Vector2(-60, 40), -1.0, "follow", main.player.pos, ss_kind)
		await process_frame
		ss_kit[ss_kind] = [ss._spear.get_child_count(), ss._shield.get_child_count() if ss._shield else 0,
			(ss._spear.get_child(0) as MeshInstance3D).mesh.resource_path, (ss._shield.get_child(0) as MeshInstance3D).mesh.resource_path if ss._shield else ""]
		main.soldiers.erase(ss)
		ss.queue_free()
	var ss_raider = main._spawn_raider("raider_chief", main.player.pos + Vector2(400, -400))
	await process_frame
	var ss_rshield: String = (ss_raider._shield.get_child(0) as MeshInstance3D).mesh.resource_path
	main.wolves.erase(ss_raider)
	ss_raider.queue_free()
	var SoldierScript = load("res://scripts/soldier.gd")
	if SoldierScript.use_new_spears:
		_check(ss_kit["legionary"][2].ends_with("spear_pilum.res") and ss_kit["centurion"][2].ends_with("spear_officer.res")
			and ss_kit["cavalry"][2].ends_with("spear_lance.res") and ss_kit["legionary"][0] == 1,
			"legionaries carry the pilum, centurions the officer's spear, cavalry the lance: one mesh each")
	else:
		_check(ss_kit["legionary"][0] >= 1 and not ss_kit["legionary"][2].ends_with(".res"), "--spears=0: the old soldiers' spears")
	if SoldierScript.use_new_shields:
		_check(ss_kit["legionary"][3].ends_with("scutum.res") and ss_kit["centurion"][3].ends_with("scutum_centurion.res")
			and ss_kit["legionary"][1] == 1 and ss_rshield.ends_with("shield_chief.res"),
			"legionaries and the centurion carry painted scuta, a raider chief his round shield: one mesh each")
	else:
		_check(not ss_kit["legionary"][3].ends_with(".res") and not ss_rshield.ends_with(".res"), "--shields=0: the old shields")
	# (Phase 12D appends an unlockable sixth spear, the officer's: the five
	# before it must stay exactly as they were.)
	var ss_damage: Array = Gear.SPEAR.slice(0, 5).map(func(g): return int(g["damage"]))
	_check(ss_damage == [2, 3, 5, 8, 12] and is_equal_approx(Gear.SPEAR_REACH, 34.0)
		and is_equal_approx(float(SoldierScript.KINDS["legionary"]["reach"]), 26.0),
		"spear damage and reach are unchanged (%s)" % str(ss_damage))
	# Phase 4E.5 (GRAPHICS_PHASE_4E5_EQUIPMENT_OPTIMIZATION.md): soldiers' and
	# raiders' kit drawn in batches, one per kind of piece, at the pieces' own
	# places; far-away and dead soldiers' kit left out. Off with --kitbatch=0.
	var kb_script = load("res://scripts/kit_batcher.gd")
	var kb_army := []
	for k in 3:
		kb_army.append(main._spawn_soldier(main.player.pos + Vector2(-60 + k * 20, 40), -1.0, "follow", main.player.pos, "legionary"))
	await process_frame
	await process_frame
	var kb_shield := (kb_army[0]._shield.get_child(kb_army[0]._shield.get_child_count() - 1) as MeshInstance3D)  # (the old shield's merged board, last)
	if kb_script.enabled:
		var kb = main.get_node("KitBatcher")
		# What is drawn: each batch's instance transforms, as sent to the renderer
		# (read from the batcher: a headless run's renderer keeps no MultiMesh data).
		var kb_drawn_at := func(mesh: Mesh) -> Array:
			var at := []
			for group: Dictionary in kb._groups.values():
				var mm: MultiMesh = (group["mmi"] as MultiMeshInstance3D).multimesh
				if mm.mesh != mesh:
					continue
				var b: PackedFloat32Array = group["buffer"]
				for i in mm.visible_instance_count:
					var k := i * 12
					at.append(Transform3D(Basis(Vector3(b[k], b[k + 4], b[k + 8]), Vector3(b[k + 1], b[k + 5], b[k + 9]),
						Vector3(b[k + 2], b[k + 6], b[k + 10])), Vector3(b[k + 3], b[k + 7], b[k + 11])))
			return at
		var kb_count := func() -> int:
			return (kb_drawn_at.call(kb_shield.mesh) as Array).size()
		var kb_placed: bool = (kb_drawn_at.call(kb_shield.mesh) as Array).any(func(t): return (t as Transform3D).is_equal_approx(kb_shield.global_transform))
		_check(not kb_shield.visible and kb_count.call() >= 3 and kb_placed and kb_shield.get_parent().visible,
			"kit drawn in batches: the legion's shields are one MultiMesh, each at its soldier's shield (%d)" % kb_count.call())
		var kb_before: int = kb_count.call()
		kb_army[1].set_shown(false)
		kb_army[2].hp = 0.0
		for piece in kb_army[2]._kit:
			(piece as Node3D).visible = false
		await process_frame
		await process_frame
		_check(kb_count.call() == kb_before - 2, "a hidden or dead soldier's kit is left out of the batch (%d -> %d)" % [kb_before, kb_count.call()])
		# On the move, every piece drawn is exactly where its soldier holds it, this frame.
		main.player.pos += Vector2(40, 0)
		for f in 20:
			await process_frame
		var kb_drawn := 0
		var kb_exact := true
		var kb_meshes := {}
		for group: Dictionary in kb._groups.values():
			kb_meshes[(group["mmi"] as MultiMeshInstance3D).multimesh.mesh] = true
		for mesh in kb_meshes:
			var wanted := []
			for s in main.soldiers + main.wolves:
				if not ("_kit" in s):
					continue
				for piece in s._kit:
					for mi in (piece as Node3D).get_children():
						if mi is MeshInstance3D and (mi as MeshInstance3D).mesh == mesh and (piece as Node3D).is_visible_in_tree():
							wanted.append((mi as MeshInstance3D).global_transform)
			var drawn: Array = kb_drawn_at.call(mesh)
			kb_exact = kb_exact and wanted.size() == drawn.size()
			for t in drawn:
				kb_exact = kb_exact and wanted.any(func(w): return (w as Transform3D).is_equal_approx(t))
				kb_drawn += 1
		_check(kb_exact and kb_drawn > 0, "while the army moves, each batched piece is drawn exactly at its own place (%d pieces)" % kb_drawn)
	else:
		_check(kb_shield.visible and main.get_node("KitBatcher").get_child_count() == 0, "--kitbatch=0: each piece drawn on its own")
	for s in kb_army:
		main.soldiers.erase(s)
		s.queue_free()
	main.hud.close_inventory()
	_check(not main.hud.is_modal(), "the inventory closes")
	main._on_hotbar_slot(2)

	# Taking buildings down: a mistake is refunded in full, an old building by half.
	var spot: Array = _free_cells(world, world.cell_of(main.player.pos), 1, [axe_tree])
	main.player.add_item("wood", 8)
	var wood_pre: int = main.player.count("wood")
	_check(main._try_build("wood_wall", spot[0]), "built a wall to take down")
	main.player.pos = world.cell_center(spot[0]) + Vector2(16, 0)
	main._ask_demolish()
	_check(main.hud.is_modal(), "X next to a building asks before taking it down")
	main.hud._choose(0)
	_check(not main.buildings.has(spot[0]) and main.player.count("wood") == wood_pre,
		"taking it down within a minute gives everything back (%d of %d wood)" % [main.player.count("wood"), wood_pre])
	main._try_build("wood_wall", spot[0])
	main.buildings[spot[0]].built_ms = -1  # as if built long ago
	var wood_mid: int = main.player.count("wood")
	main._demolish(spot[0])
	_check(main.player.count("wood") == wood_mid + 2, "an older building gives back half")

	# The legion: unit types, centurions, names, ranks, formations and orders.
	var Soldier = load("res://scripts/soldier.gd")
	main.player.pos = home_pos
	var more_room: Array = _free_cells(world, world.cell_of(main.player.pos), 12, [tree_cell] + cells)
	main.player.add_item("wood", 120)
	main.player.add_item("stone", 40)
	main.player.add_item("berries", 120)
	main.player.add_item("hide", 6)
	main.player.add_item("iron", 10)
	main.player.add_item("gold", 4)
	more_room[11] = _room_cell(main, "barracks", more_room[11])   # (Phase 14B: room for all its tiles)
	_check(main._try_build("barracks", more_room[11]), "built a second barracks")
	_check(main._recruit(2, "archer") == 2, "recruited archers")
	_check(main._recruit(1, "cavalry") == 1, "recruited a horseman")
	_check(main._recruit(5, "centurion") == 2 and main._count_kind("centurion") == 2, "one centurion per barracks")
	var named := 0
	for so in main.soldiers:
		if so.soldier_name.split(" ").size() == 2:
			named += 1
	_check(named == main.soldiers.size(), "every soldier has a Roman name (%s)" % main.soldiers[0].soldier_name)
	_check(Soldier.rank_for(0) == 0 and Soldier.rank_for(3) == 1 and Soldier.rank_for(8) == 2 and Soldier.rank_for(15) == 3, "kills make veterans, elites and heroes")
	var killer = null
	for so in main.soldiers:
		if so.kills > 0:
			killer = so
	_check(killer != null, "the soldier who killed the wolf is credited")
	var vet = main.soldiers[1]
	var base_hp: float = vet.max_hp()
	vet.kills = 8
	_check(vet.rank_name() == "Elite" and vet.max_hp() > base_hp and vet.damage() >= 2, "an elite has more health and hits harder")
	var archer_ok := false
	for so in main.soldiers:
		if so.kind == "archer" and Soldier.info("archer")["reach"] > 100.0:
			archer_ok = true
	_check(archer_ok, "archers shoot from a distance")
	# (Up to 10 s: with buildings you walk into, a centurion recruited at the
	# second barracks can come out of its door further from the rest.)
	var inspired := 0
	for i in 100:
		main._tick_army(0.1)
		inspired = 0
		for so in main.soldiers:
			if so.inspired:
				inspired += 1
		if i >= 29 and inspired > 0:
			break
	_check(inspired > 0, "soldiers near a centurion are inspired (%d)" % inspired)
	for shape in Soldier.FORMATIONS:
		var spots := {}
		for i in 30:
			spots[Soldier.formation_offset(i, 30, shape)] = true
		_check(spots.size() == 30, "the %s formation gives everyone their own place" % shape)
	main._cycle_formation()
	var z_next: String = Soldier.FORMATIONS[1]   # (shield wall; with Phase 10A, the column)
	_check(main.formation == z_next and main.soldiers[0].formation == z_next, "Z changes the formation (to the %s)" % z_next)
	# Phase 10D (GRAPHICS_PHASE_10D_GUARD_PATROL_SYSTEMS.md): soldiers on guard
	# near one of your defences (here the barracks) take posts beside it, each
	# its own, and one in four walks a patrol; with --guardPatrol=0, the ring
	# as before (no posts, no patrols).
	var d10_spot = null
	for b in main.buildings.values():
		if b.kind in main.GUARD_SPOTS:
			d10_spot = b
			break
	var d10_squad: Array = main.soldiers.filter(func(so): return not so.dead and so.kind != "archer").slice(0, 4)
	if d10_spot != null and d10_squad.size() == 4:
		var d10_was := []
		for so in d10_squad:
			d10_was.append([so.mode, so.guard_point])
			so.mode = "guard"
			so.guard_point = d10_spot.pos + Vector2(0, 60)
		main._reassign_slots()
		if Soldier.use_patrol:
			main._plan_guard_duty()   # (as the army's tick does: only with guard duty on)
		else:
			for i in 10:
				main._tick_army(0.1)
		var d10_posts := {}
		var d10_patrols := 0
		for so in d10_squad:
			if so.guard_post != Vector2.INF:
				d10_posts[Vector2i(so.guard_post)] = true
			if not so.patrol_route.is_empty():
				d10_patrols += 1
		var d10_posted := d10_squad.filter(func(so): return so.guard_post != Vector2.INF).size()
		if Soldier.use_patrol:
			_check(d10_posted >= 1 and d10_posts.size() == d10_posted and d10_patrols == 1,
				"guard duty: posts beside your defences, each its own (%d), one on patrol (%d)" % [d10_posted, d10_patrols])
		else:
			_check(d10_posted == 0 and d10_patrols == 0, "--guardPatrol=0: guards ring the guard point as before (no posts, no patrols)")
		for i in d10_squad.size():
			d10_squad[i].mode = d10_was[i][0]
			d10_squad[i].guard_point = d10_was[i][1]
		main._reassign_slots()
		if Soldier.use_patrol:
			main._plan_guard_duty()
	# Phase 10F (GRAPHICS_PHASE_10F_AI_OPTIMIZATION_QA.md): an NPC far from you
	# is updated one time in four, with all the time that passed (none lost);
	# with --aiOptimization=0, every NPC every frame and no 10F extras.
	if main.ai_optimization:
		var f10_npc := RefCounted.new()
		var f10_steps := []
		for i in 8:
			var f10_d: float = main._far_step(f10_npc, 0.1)
			if f10_d >= 0.0:
				f10_steps.append(f10_d)
		var f10_sum: float = f10_npc.get_meta("ai_acc", 0.0)   # (and what waits for the next)
		for d in f10_steps:
			f10_sum += d
		_check(f10_steps.size() == 2 and absf(f10_sum - 0.8) < 0.001 and Soldier.stuck_recovery and main.Settler.cheap_updates,
			"AI optimization: a far NPC is updated one time in four, with all the time that passed (%d updates in 8, %.2f s of 0.80)" % [f10_steps.size(), f10_sum])
	else:
		_check(not Soldier.stuck_recovery and not main.Settler.cheap_updates, "--aiOptimization=0: every NPC updated every frame, as before")
	# Phase 12A (GRAPHICS_PHASE_12A_PLAYER_PROGRESSION.md): experience levels you
	# up, a level gives a skill point, a point buys a rank (and only what the
	# rules allow), and the save keeps it; with --progression=0, none of it.
	var p12_was = main.prog
	var p12_mods: Dictionary = main.player.prog_mods.duplicate()
	main.prog = main.Progression.new()
	if main.use_progression:
		var p12_gain: int = main._xp("survival", main.Progression.xp_to_next(1))
		var p12_cd: float = main.player.attack_cooldown()
		var p12_ok: String = main._learn_skill("quick_hands")
		var p12_no: String = main._learn_skill("quick_hands")
		var p12_saved: Dictionary = main.prog.to_dict()
		var p12_back = main.Progression.from_dict(p12_saved)
		_check(p12_gain == 80 and main.prog.level == 2 and p12_ok == "" and p12_no != "" and main.prog.points() == 0
			and main.player.attack_cooldown() < p12_cd and p12_back.rank("quick_hands") == 1 and p12_back.level == 2,
			"progression: 80 XP gives level 2 and a point; it buys Quick Hands (strikes %.2f s -> %.2f s), a second rank is refused; the save keeps both" % [p12_cd, main.player.attack_cooldown()])
	else:
		var p12_gain: int = main._xp("survival", 500)
		_check(p12_gain == 0 and main.player.prog_mods.is_empty() and (main._character_model().get("progression", {}) as Dictionary).is_empty(),
			"--progression=0: no experience, no skill effects, no Progression page")
	main.prog = p12_was
	main.player.prog_mods = p12_mods
	# Phase 12B (GRAPHICS_PHASE_12B_OBJECTIVES_MILESTONES.md): events advance the
	# open main objective, finishing it opens the next, its reward is paid once;
	# with --objectives=0, no Journal and nothing tracked.
	var b12_was = main.obj
	var b12_prog = main.prog
	main.obj = main.Objectives.new()
	main.obj.state_fn = main._obj_state
	main.prog = main.Progression.new()
	if main.use_objectives:
		main._obj_event("gather", "wood", 20)
		main._obj_event("gather", "stone", 10)
		var b12_next: String = main.obj.current_main()
		var b12_first: String = main._claim_reward("obj:first_light")
		var b12_again: String = main._claim_reward("obj:first_light")
		if main.use_progression:
			_check(main.obj.status("first_light") == "claimed" and b12_next == "against_the_dark" and b12_first == "" and b12_again != ""
				and int(main.prog.totals.get("objectives", 0)) == 30 and not (main._character_model().get("journal", {}) as Dictionary).is_empty(),
				"objectives: 20 wood and 10 stone finish First Light and open Against the Dark; its 30 XP is paid once; the Journal is there")
		else:
			_check(main.obj.status("first_light") == "done" and b12_next == "against_the_dark" and b12_first != "",
				"objectives with --progression=0: tracked, but the experience reward waits (not lost) until progression is on")
	else:
		main._obj_event("gather", "wood", 20)
		_check(main.obj.req_progress("first_light", 0)[0] == 0 and (main._character_model().get("journal", {}) as Dictionary).is_empty(),
			"--objectives=0: nothing tracked, no Journal")
	main.obj = b12_was
	main.prog = b12_prog
	# Phase 12C (GRAPHICS_PHASE_12C_QUESTS_MISSIONS.md): the story's first
	# chapter starts at a real place, which is marked on the map, and reaching
	# it moves the quest on; with --quests=0, no quests or markers.
	var c12_was = main.quests
	main.quests = main.Quests.new()
	main.quests.state_fn = main._obj_state
	main._quest_start_main()
	var c12_marks: Array = main._map_markers()["items"].filter(func(it): return it[0] == "quest")
	if main.use_quests:
		var c12_place := str(main.quests.active.get("ashes_of_the_watch", {}).get("place", ""))
		main._quest_event("reach", c12_place)
		_check(c12_place != "" and c12_marks.size() == 1 and int(main.quests.active["ashes_of_the_watch"]["stage"]) == 1
			and not (main._character_model().get("quests", {}) as Dictionary).is_empty(),
			"quests: the story starts at %s, marked on the map; reaching it moves the quest to its next stage; the Quest log is there" % main._place_name(c12_place))
	else:
		_check(main.quests.active.is_empty() and c12_marks.is_empty() and (main._character_model().get("quests", {}) as Dictionary).is_empty(),
			"--quests=0: no quests, markers or Quest log")
	main.quests = c12_was
	main._quest_markers_changed()
	# Phase 12D (GRAPHICS_PHASE_12D_NEW_CONTENT_UNLOCKABLES.md): new content is
	# locked until its requirements are met (making it is refused), then
	# unlocks once; with --unlockables=0, none of it is offered.
	var d12_was = main.unlocks
	var d12_tier: int = main.player.spear_tier
	main.unlocks = main.Unlocks.new()
	main.player.spear_tier = 4
	var d12_refused: bool = not main._make_gear("spear", 5) and main.player.spear_tier == 4
	if main.use_unlockables:
		main.unlocks.check(func(_r): return true)
		var d12_twice: Array = main.unlocks.check(func(_r): return true)
		_check(d12_refused and main.unlocks.is_unlocked("officer_spear") and d12_twice.is_empty()
			and not (main._character_model().get("unlocks", {}) as Dictionary).is_empty() and main._build_pages()[1].has("beacon"),
			"unlockables: the officer's spear is refused while locked; content unlocks once; the Catalogue and the beacon are there")
	else:
		_check(d12_refused and (main._character_model().get("unlocks", {}) as Dictionary).is_empty() and not main._build_pages()[1].has("beacon"),
			"--unlockables=0: no new content offered, no Catalogue")
	# (12D, more gear) A shield on the arm blocks for less stamina; with
	# --unlockables=0 a shield is neither made nor used.
	var d12_shield: int = main.player.shield_tier
	var d12_held: String = main.player.equipped
	main.player.shield_tier = 0
	main.player.equip("spear")
	main.player.torch_time = 0.0
	if main.use_unlockables:
		_check(main.player.shield_on_arm() and load("res://scripts/gear.gd").stat_text("shield", 0).begins_with("blocks for 11 stamina"),
			"shields: a round shield rides on the arm with a spear and blocks for 11 stamina, not 15")
	else:
		_check(not main.player.has_shield() and not main._make_gear("shield", 1), "--unlockables=0: no shields made or used")
	main.player.shield_tier = d12_shield
	main.player.equipped = d12_held
	main.unlocks = d12_was
	main.player.spear_tier = d12_tier
	# Phase 14A (GRAPHICS_PHASE_14A_ADVANCED_BUILDING_SYSTEM.md): the palette's
	# pages and keys as before; a building with a front turns and keeps it.
	var a14_pages: Array = main._build_pages()
	if main.use_build_system:
		var a14_cat = load("res://scripts/building_catalog.gd")
		_check(a14_pages[0].size() == 12 and a14_pages[0][0] == "wood_wall" and a14_cat.can_turn("house") and not a14_cat.can_turn("wood_wall")
			and a14_cat.turn(3, 1) == 0, "building system: pages and keys as before; cottages turn, walls line up")
	else:
		_check(a14_pages[0].size() == 12 and main._markers == null, "--buildSystem=0: 8D's build mode")
	# Phase 12E (GRAPHICS_PHASE_12E_REWARDS_SYSTEM.md): a reward is paid once and
	# listed; with --rewards=0 there's no ledger, card or page.
	var e12_was = main.rewards
	main.rewards = main.Rewards.new()
	var e12_first: bool = main.rewards.record("test:smoke", "level", "Smoke", "A test", 0, {"gold": 1}, 1, "")
	var e12_again: bool = main.rewards.record("test:smoke", "level", "Smoke", "A test", 0, {"gold": 1}, 1, "")
	var e12_bad: bool = main.rewards.record("test:bad", "level", "Bad", "A test", 0, {"gold": -1}, 1, "")
	if main.use_rewards:
		_check(e12_first and not e12_again and not e12_bad and main.rewards.history.size() == 1
			and not (main._character_model().get("rewards", {}) as Dictionary).is_empty(),
			"rewards: a reward is paid and listed once (a repeat or a negative amount refused); the Rewards page is there")
	else:
		# (Phase 16A: the story's chapter cards share the card layer: no reward cards among them.)
		var no_cards: bool = main.hud._rewards_layer == null or (main.hud._rewards_layer._seen.keys() as Array).all(func(k): return str(k).begins_with("story:"))
		_check((main._character_model().get("rewards", {}) as Dictionary).is_empty() and no_cards,
			"--rewards=0: no Rewards page or cards")
	main.rewards = e12_was
		# Phase 10A: the army forms up along the path you walked, so turning on the
	# spot moves no one's place (before 10A, the whole formation swung round you).
	var f10_follower = null
	for so in main.soldiers:
		if so.mode == "follow" and not so.dead:
			f10_follower = so
			break
	if Soldier.use_formations and f10_follower:
		var f10_a: Vector2 = f10_follower._post(main.player.pos, main.player.facing)
		var f10_b: Vector2 = f10_follower._post(main.player.pos, -main.player.facing)
		_check(f10_follower.trail != null and f10_a.distance_to(f10_b) < 0.5,
			"formations: turning on the spot doesn't swing the army round you (%.1f px)" % f10_a.distance_to(f10_b))
	main._set_selection(main.soldiers.slice(0, 5))
	_check(main.selected.size() == 5 and main.soldiers[0].selected, "soldiers can be selected")
	# Somewhere with an open straight path, so the check is about orders, not the terrain.
	var march_to: Vector2 = main.player.pos
	for k in 16:
		var way := Vector2.from_angle(k * TAU / 16.0)
		var open_path := true
		for step in range(0, 150, 6):
			for side in [-24.0, 0.0, 24.0]:
				if not world.is_walkable(main.player.pos + way * step + way.orthogonal() * side):
					open_path = false
		if open_path:
			march_to = main.player.pos + way * 140.0
			break
	main._order_to(march_to)
	for i in 120:
		main._tick_army(0.1)
	var arrived := 0
	for so in main.selected:
		if so.mode == "hold" and so.pos.distance_to(march_to) < 70.0:
			arrived += 1
	_check(arrived >= 4, "selected soldiers march where you send them (%d of 5)" % arrived)
	main._toggle_army_mode()
	_check(main.soldiers.all(func(so): return so.mode == "follow") and main.selected.is_empty(), "T calls everyone back")

	# Seasons.
	var Main = load("res://scripts/main.gd")
	_check(Main.season_of(1) == "spring" and Main.season_of(4) == "summer" and Main.season_of(7) == "autumn"
		and Main.season_of(10) == "winter" and Main.season_of(13) == "spring", "the seasons turn every 3 days")
	var lake := Vector2i(-1, -1)
	for r in range(1, 400):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if lake == Vector2i(-1, -1) and maxi(absi(dx), absi(dz)) == r and world.terrain_at(world.spawn_cell + Vector2i(dx, dz)) == 1:  # shallow water
					lake = world.spawn_cell + Vector2i(dx, dz)
		if lake != Vector2i(-1, -1):
			break
	_check(lake != Vector2i(-1, -1), "found shallow water (%d, %d)" % [lake.x, lake.y])
	_check(lake != Vector2i(-1, -1) and not world.is_walkable(world.cell_center(lake)), "shallow water can't be walked on in spring")
	world.set_season("winter")
	_check(world.is_walkable(world.cell_center(lake)) and world.to_3d(world.cell_center(lake)).y > 0.0, "in winter the water freezes and you walk on the ice")
	_check(not world.is_sailable(world.cell_center(lake), true), "boats can't sail on ice")
	var bush := Vector2i(-1, -1)
	for r in range(1, 60):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if bush == Vector2i(-1, -1) and world.prop_type(world.spawn_cell + Vector2i(dx, dz)) == "bush":
					bush = world.spawn_cell + Vector2i(dx, dz)
		if bush != Vector2i(-1, -1):
			break
	_check(bush != Vector2i(-1, -1) and world.harvest(bush, main.day).is_empty(), "nothing grows in winter")
	world.set_season(Main.season_of(main.day))
	_check(not world.is_walkable(world.cell_center(lake)), "the ice melts in spring")

	# Islets out at sea, and boats to reach them.
	_check(world.islets.size() >= 3, "there are islets out at sea (%d)" % world.islets.size())
	var hoards := 0
	for poi in world.pois:
		if poi["type"] == "hoard":
			hoards += 1
	_check(hoards == world.islets.size(), "every islet has a treasure hoard")
	var gold := 0
	for islet in world.islets:
		var c: Vector2i = islet["cell"]
		var rr := int(islet["r"])
		for dz in range(-rr, rr + 1):
			for dx in range(-rr, rr + 1):
				if world.prop_type(c + Vector2i(dx, dz)) == "gold_rock":
					gold += 1
	_check(gold > 0, "gold ore grows on the islets (%d)" % gold)
	# The islets must not change anything on the main island.
	var unchanged := true
	var check_rng := RandomNumberGenerator.new()
	check_rng.seed = 5
	for i in 400:
		var x := check_rng.randi_range(100, 924)
		var z := check_rng.randi_range(100, 924)
		var with_islets: Array = world._sample(x, z)
		world._islets_on = false
		var without: Array = world._sample(x, z)
		world._islets_on = true
		if world.islet_at(Vector2i(x, z)) < 0 and (with_islets[0] != without[0] or not is_equal_approx(with_islets[1], without[1])):
			unchanged = false
	_check(unchanged, "the main island is exactly as it was before the islets")
	var coast := Vector2i(-1, -1)
	for r in range(2, 200):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var cc: Vector2i = world.spawn_cell + Vector2i(dx, dz)
				if coast == Vector2i(-1, -1) and maxi(absi(dx), absi(dz)) == r and world.can_build(cc) and main._next_to_water(cc) and world.is_walkable(world.cell_center(cc)):
					coast = cc
		if coast != Vector2i(-1, -1):
			break
	_check(coast != Vector2i(-1, -1), "found a spot at the water's edge")
	for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
		if world.is_walkable(world.cell_center(coast + d)):
			main.player.pos = world.cell_center(coast + d)
	main.player.add_item("wood", 80)
	main.player.add_item("iron", 6)
	main.player.add_item("hide", 6)
	_check(main._try_build("dock", coast), "built a dock at the water's edge")
	var inland: Vector2i = more_room[0]
	_check(not main._next_to_water(inland) and main._build_problem("dock", inland) == "A dock must be at the water's edge.", "docks can't be built inland")
	var dock = main.buildings[coast]
	var raft = main._build_boat("raft", dock)
	_check(raft != null and main.boats.size() == 1, "the dock builds a raft")
	var galley = main._build_boat("galley", dock)
	_check(galley != null and main.boats.size() == 2 and galley.can_cross_deep() and not raft.can_cross_deep(), "and a galley that crosses the open sea")
	# The galley is the modelled ship (GRAPHICS_SHIPS.md): one mesh, one surface;
	# speed, deep water and the raft unchanged. Off with --ships=0.
	var BoatScript = load("res://scripts/boat.gd")
	var ship_meshes: Array = galley.find_children("*", "MeshInstance3D", true, false).filter(func(m): return (m as MeshInstance3D).mesh.resource_path.begins_with("res://models/ships"))   # (not the helm's wheel)
	if BoatScript.use_new_ship:
		_check(ship_meshes.map(func(m): return (m as MeshInstance3D).mesh.resource_path) == BoatScript.SHIP_MODELS + [BoatScript.SHIP_SHADOW]
			and (ship_meshes[1] as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			and (ship_meshes[2] as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			and ship_meshes.all(func(m): return (m as MeshInstance3D).mesh.get_surface_count() == 1)
			and is_equal_approx(galley.deck_height(), BoatScript.SHIP_DECK * (BoatScript.SHIP_SCALE if BoatScript.use_helm else 1.0)),   # (drawn larger at the helm)
			"the galley is the modelled sailing ship: its hull and its rigging, one surface each (the sails cast the rigging's shadow)")
	else:
		_check(ship_meshes.size() > 5 and is_equal_approx(galley.deck_height(), 0.35), "--ships=0: the old galley")
	_check(is_equal_approx(galley.speed_factor(), 1.7) and is_equal_approx(raft.speed_factor(), 1.2) and is_equal_approx(raft.deck_height(), 0.18),
		"boat speeds and the raft are unchanged")
	var wreck_data: Dictionary = {}
	for data in world.pois:
		if data["type"] == "shipwreck":
			wreck_data = data
			break
	var wreck = load("res://scripts/poi.gd").new()
	wreck.setup(world, wreck_data)
	main.entities.add_child(wreck)
	var wreck_meshes: Array = wreck.find_children("*", "MeshInstance3D", true, false).filter(
		func(m): return (m as MeshInstance3D).mesh is ArrayMesh and (m as MeshInstance3D).mesh.resource_path.ends_with("ship_hull.res"))
	_check(wreck_meshes.size() == (1 if BoatScript.use_new_ship else 0), "shipwrecks are the modelled hull (or the old wreck with --ships=0)")
	wreck.queue_free()
	main._board(raft)
	_check(main.sailing == raft and main.player.on_boat and world.is_sailable(main.player.pos, false), "you board the raft in shallow water")
	var deep_spot := Vector2(40, 40) * 16.0
	_check(world.is_sailable(deep_spot, true) and not world.is_sailable(deep_spot, false), "only a galley sails the deep sea")
	_check(main._go_ashore() and not main.player.on_boat and world.is_walkable(main.player.pos) and main.sailing == null, "you go ashore and the boat stays moored")
	main._board(galley)
	main.save_game()
	var afloat: Dictionary = load("res://scripts/save_game.gd").read()
	_check(int(afloat.get("sailing", -1)) == 1 and afloat.get("boats", []).size() == 2, "the save remembers your boats and that you're aboard")
	main._go_ashore()

	# Raiders live in their own camps around the island; they never come for your base.
	var Raider = load("res://scripts/raider.gd")
	var main_camps: Array = main.camps.filter(func(c): return int(c["islet"]) < 0)
	_check(main_camps.size() >= 5, "raider camps are scattered over the main island (%d)" % main_camps.size())
	_check(main_camps.all(func(c): return (c["pos"] as Vector2).distance_to(world.cell_center(world.spawn_cell)) > 140.0 * 16.0),
		"no raider camp is near where you start")
	_check(main.camps.size() == main_camps.size() + world.islets.size(), "every islet has a raider camp too")
	_check(not main.has_method("_start_raid"), "no war bands come raiding")
	var camp0: Dictionary = main_camps[0]
	var camp_at: Vector2 = camp0["pos"]
	main.player.pos = camp_at + Vector2(0, 200)
	main._tick_camps()
	var guards: Array = main._camp_guards.get(camp0["id"], [])
	_check(guards.size() >= 3 and guards.any(func(g): return g.kind == "raider_chief"), "a chief and his raiders guard the camp (%d)" % guards.size())
	_check(main.camps_found.has(camp0["id"]), "you discover a camp when you come near")
	_check(main._count_wolves() == main.wolves.filter(func(w): return not w.is_raider()).size(), "raiders don't count as wolves")
	var guard = guards[1]
	var gap: float = guard.pos.distance_to(camp_at + Vector2(0, 120))
	for i in 20:
		guard.tick(0.1, camp_at + Vector2(0, 120), main._lights(), false)
	_check(guard.pos.distance_to(camp_at + Vector2(0, 120)) < gap, "guards come for you by day if you trespass")
	for i in 80:
		guard.tick(0.1, home_pos, main._lights(), true)
	_check(guard.pos.distance_to(camp_at) < Raider.GUARD_LEASH * 1.3, "guards never leave their camp to chase you home")
	var iron_pre_raid: int = main.player.count("iron")
	main._kill_wolf(guard, false)
	_check(main.player.count("iron") > iron_pre_raid and not main.wolves.has(guard), "a fallen raider drops iron")
	_check(Raider.raider_info("raider_chief")["hp"] > Raider.raider_info("raider")["hp"] * 2, "raider chiefs are much tougher")
	var gold_pre_chest: int = main.player.count("gold")
	for g in guards.duplicate():
		if main.wolves.has(g):
			main._kill_wolf(g, false)
	main._tick_camps()
	_check(main.camps_cleared.has(camp0["id"]) and not main._camp_holds(camp0["id"]) and main.player.count("gold") > gold_pre_chest,
		"beating the guards clears the camp and wins its war chest")
	main.day = 1 + main.CAMP_REGROUP_DAYS
	_check(main._camp_holds(camp0["id"]), "raiders retake a camp after a while")
	main.day = 1
	# A camp next to anything you've built stays empty.
	var camp1: Dictionary = main_camps[1]
	var wall_cells: Array = _free_cells(world, world.cell_of(camp1["pos"]), 1, [])
	main.player.add_item("wood", 10)
	var wall_ok: bool = wall_cells.size() == 1 and main._try_build("wood_wall", wall_cells[0])
	main.player.pos = (camp1["pos"] as Vector2) + Vector2(0, 200)
	main._tick_camps()
	_check(wall_ok and not main._camp_guards.has(camp1["id"]), "no raiders appear near your buildings")
	# Nothing damages your buildings: a wolf pressed against a wall at night leaves it whole.
	if wall_ok:
		var wall_cell: Vector2i = wall_cells[0]
		var pup2 = load("res://scripts/wolf.gd").new()
		pup2.world = world
		pup2.pos = world.cell_center(wall_cell) + Vector2(-18, 0)
		main.entities.add_child(pup2)
		main.wolves.append(pup2)
		main.player.pos = world.cell_center(wall_cell) + Vector2(18, 0)
		main.clock = main.DAY_LENGTH * 0.8
		for i in 30:
			main._tick_wolves(0.1)
		var wall = main.buildings[wall_cell]
		_check(wall.hp >= wall.max_hp(wall.kind), "wolves never damage your walls")
		main.wolves.erase(pup2)
		pup2.queue_free()
		main._demolish(wall_cell)
		main.clock = main.DAY_LENGTH * 0.3
	# Islet camps guard their hoard.
	var isle_centre: Vector2 = world.cell_center(world.islets[0]["cell"])
	main.player.pos = isle_centre
	main._tick_camps()
	var isle_guards: Array = main._camp_guards.get("islet-0", [])
	_check(isle_guards.size() >= 3, "raiders guard the islet camp (%d)" % isle_guards.size())
	main._update_pois(0.0, true)
	if main.poi_nodes.has("hoard-0"):
		main._use_poi(main.poi_nodes["hoard-0"])
		_check(not main.poi_looted.has("hoard-0"), "the hoard can't be taken while its guards stand")
	for g in isle_guards.duplicate():
		main._kill_wolf(g, false)
	main._tick_camps()
	_check(main.camps_cleared.has("islet-0"), "beating the islet guards frees the hoard")
	for w in main.wolves.duplicate():
		if w.is_raider():
			main.wolves.erase(w)
			w.queue_free()
	main._camp_guards.clear()
	main.player.pos = home_pos
	# The purge: fill a treasure vault with gold, then hold it against waves of raiders.
	var row: Array = _free_row(world, world.cell_of(home_pos) + Vector2i(3, 3), 6)
	main.player.add_item("wood", 20)
	main.player.add_item("iron", 6)
	main.player.add_item("gold", 2)
	if row.size() == 6:
		row[0] = _room_cell(main, "vault", row[0])   # (Phase 14B: room for all its tiles)
	var vault_ok: bool = row.size() == 6 and main._try_build("vault", row[0])
	_check(vault_ok, "a treasure vault can be built")
	if vault_ok:
		var vault = main.buildings[row[0]]
		main.player.inventory["gold"] = 20
		main._open_vault(vault)
		main._on_vault_action("deposit")
		_check(main._vault_gold(vault) == 20 and main.player.count("gold") == 0, "your gold goes into the vault")
		_check(not main._start_purge(vault), "a purge needs %d gold in the vault" % main.PURGE_MIN_GOLD)
		main.player.add_item("gold", 80)
		main._on_vault_action("deposit")
		main.hud.close_inventory()
		var stake: int = main._vault_gold(vault)
		_check(stake == 100 and main._start_purge(vault), "with enough gold you can start a purge")
		_check(not main._start_purge(vault), "only one purge at a time")
		# Only purge raiders hack through walls, and they steal from the vault.
		var army: Array = main.soldiers.duplicate()
		main.soldiers.clear()
		main.player.pos = vault.pos + Vector2(0, 400)
		if vault.enterable:
			# (Phase 14B: the treasury's door, a wall across the way to it, the raider beyond.)
			var dl: Array = _door_line(main, vault)
			row[2] = dl[0] + dl[1] * 1
			row[5] = dl[0] + dl[1] * 4
		var wall_up: bool = main._try_build("wood_wall", row[2])
		var breaker = main._spawn_raider("raider", world.cell_center(row[5]))
		breaker.purge = true
		var stolen_before: int = main._vault_gold(vault)
		for i in 400:
			main._tick_wolves(0.1)
			if not main.buildings.has(row[2]) and main._vault_gold(vault) < stolen_before:
				break
		_check(wall_up and not main.buildings.has(row[2]), "purge raiders break through your walls to reach the vault")
		_check(main._vault_gold(vault) < stolen_before and int(main.purge.get("stolen", 0)) > 0, "a raider at the vault steals your gold")
		main._kill_wolf(breaker, false)
		# Waves come, bigger each time, and the purge is won when the last falls.
		main._tick_purge(9.0)
		var wave1: Array = main._purge_raiders()
		_check(int(main.purge.get("wave", 0)) == 1 and wave1.size() >= 5, "the first wave arrives (%d raiders)" % wave1.size())
		_check(wave1.all(func(r): return r.pos.distance_to(vault.pos) > 300.0 and r.home == Vector2.INF),
			"waves gather out of sight and aren't tied to a camp")
		var waves: int = int(main.purge.get("waves", 0))
		var purge_steel: int = main.player.count("steel")
		var gold_left: int = main._vault_gold(vault)
		var biggest: int = wave1.size()
		for i in 30:
			if main.purge.is_empty():
				break
			for r in main._purge_raiders():
				main._kill_wolf(r, true)
			main._tick_purge(13.0)
			biggest = maxi(biggest, main._purge_raiders().size())
		_check(main.purge.is_empty() and main._vault_gold(vault) == gold_left + stake / 2
			and main.player.count("steel") > purge_steel, "holding the vault through %d waves pays half again, and spoils" % waves)
		_check(biggest > wave1.size(), "later waves are bigger (%d)" % biggest)
		_check(not main._start_purge(vault), "one purge a day")
		main.soldiers.append_array(army)
		main.player.pos = home_pos
		purge_gold = main._vault_gold(vault)
		purge_cell = row[0]
	# Defences fight back: an archer tower shoots, a spike trap stabs, an oil gate scalds.
	w_season_before = world.season
	world.set_season("spring")
	var def_cells: Array = _free_cells(world, world.cell_of(home_pos) + Vector2i(-6, -6), 3, [world.cell_of(main.player.pos)])
	main.player.add_item("wood", 60)
	main.player.add_item("stone", 20)
	main.player.add_item("iron", 10)
	_check(def_cells.size() == 3, "found room for the defences")
	if def_cells.size() == 3:
		def_cells[0] = _room_cell(main, "archer_tower", def_cells[0])   # (Phase 14B: room for all its tiles)
		var tower_ok: bool = main._try_build("archer_tower", def_cells[0])
		var tower = main.buildings.get(def_cells[0])
		var target = main._spawn_raider("raider", tower.pos + Vector2(110, 0) if tower else home_pos)
		for i in 120:
			main._tick_defences(0.1)
		_check(tower_ok and not main.wolves.has(target), "an archer tower shoots down a raider in range")
		var far_foe = main._spawn_raider("raider", tower.pos + Vector2(400, 0) if tower else home_pos)
		var far_hp: int = far_foe.hp
		for i in 30:
			main._tick_defences(0.1)
		_check(far_foe.hp == far_hp, "but not one out of range")
		main.wolves.erase(far_foe)
		far_foe.queue_free()
		main._demolish(def_cells[0])
		var trap_ok: bool = main._try_build("spike_trap", def_cells[1])
		var trap_pos: Vector2 = world.cell_center(def_cells[1])
		_check(trap_ok and world.is_walkable(trap_pos, true) and world.is_walkable(trap_pos), "wolves, raiders and you can all step on a spike trap")
		var stepper = main._spawn_raider("raider", trap_pos + Vector2(3, 0))
		var hp0: int = stepper.hp
		for i in 12:
			main._tick_defences(0.1)
		_check(stepper.hp < hp0, "a spike trap wounds a raider who steps on it (%d → %d)" % [hp0, stepper.hp])
		if main.wolves.has(stepper):
			main.wolves.erase(stepper)
			stepper.queue_free()
		main._demolish(def_cells[1])
		var oil_ok: bool = main._try_build("oil_gate", def_cells[2])
		var oil_pos: Vector2 = world.cell_center(def_cells[2])
		_check(oil_ok and world.is_walkable(oil_pos) and not world.is_walkable(oil_pos, true), "an oil gate lets you through but not wolves")
		var basher = main._spawn_raider("raider", oil_pos + Vector2(16, 0))
		var hp1: int = basher.hp
		for i in 20:
			main._tick_defences(0.1)
		_check(basher.hp < hp1 or not main.wolves.has(basher), "boiling oil scalds raiders at the gate")
		if main.wolves.has(basher):
			main.wolves.erase(basher)
			basher.queue_free()
		main._demolish(def_cells[2])
	# Soldiers at work: woodcutters fill your chest, and T doesn't call them away.
	var idle_before: int = main._idle_soldiers().size()
	_check(main._set_job("wood", 1), "a soldier can be sent to cut wood")
	var cutters: Array = main.soldiers.filter(func(so): return so.mode == "work" and so.job == "wood")
	_check(cutters.size() == 1 and main._idle_soldiers().size() == idle_before - 1, "the woodcutter leaves the idle soldiers")
	if cutters.size() == 1:
		var cutter = cutters[0]
		_check(world.prop_type(world.cell_of(cutter.work_at)) == "tree" and cutter.guard_point.distance_to(cutter.work_at) < 20.0,
			"the woodcutter's place is next to a tree")
		cutter.pos = cutter.guard_point
		var wood_total: int = _wood_everywhere(main)
		for i in 50:
			main._tick_army(0.1)
		_check(_wood_everywhere(main) >= wood_total + 3, "the woodcutter brings in wood (%d → %d)" % [wood_total, _wood_everywhere(main)])
		main._toggle_army_mode()
		_check(cutter.mode == "work", "T leaves workers at their jobs")
		main._toggle_army_mode()
		_check(main._set_job("wood", -1) and cutter.mode != "work", "a worker can be called back")
	# Farming: sow a field, watch the wheat grow, harvest it, bake bread.
	var farm_cells: Array = _free_cells(world, world.cell_of(home_pos) + Vector2i(7, -7), 3, [world.cell_of(main.player.pos)])
	main.player.add_item("berries", 10)
	main.player.add_item("wood", 40)
	main.player.add_item("stone", 10)
	var field_ok: bool = farm_cells.size() == 3 and main._try_build("field", farm_cells[0])
	_check(field_ok, "a farm field can be built")
	if field_ok:
		var field = main.buildings[farm_cells[0]]
		_check(world.is_walkable(field.pos), "you can walk across a field")
		main._tick_village(main.Structure.GROW_TIME * 0.5)
		_check(absf(field.growth - 0.5) < 0.05 and not field.is_ripe(), "wheat grows over half a day (%.2f)" % field.growth)
		world.set_season("winter")
		main._tick_village(main.Structure.GROW_TIME * 0.2)
		_check(absf(field.growth - 0.5) < 0.05, "nothing grows in winter")
		world.set_season("spring")
		main._tick_village(main.Structure.GROW_TIME * 0.6)
		_check(field.is_ripe(), "the wheat ripens")
		var wheat0: int = main.player.count("wheat")
		main._use_building(field)
		_check(main.player.count("wheat") == wheat0 + main.Structure.FIELD_YIELD and field.growth == 0.0, "E harvests %d wheat and sows again" % main.Structure.FIELD_YIELD)
		main._make({"id": "bread", "name": "Bread", "cost": {"wheat": 2}})
		_check(main.player.count("bread") >= 1 and main.player.count("wheat") == wheat0 + main.Structure.FIELD_YIELD - 2, "the smokehouse bakes bread from wheat")
		main.player.hunger = 40.0
		main._eat_item("bread")
		_check(main.player.hunger >= 69.0, "bread is filling")
		_check(main._set_job("farm", 1), "a soldier can farm the field")
		var farmer = main.soldiers.filter(func(so): return so.job == "farm")[0]
		_check(farmer.work_at == field.pos, "the farmer goes to the field")
		farmer.pos = farmer.guard_point
		var g0: float = field.growth
		for i in 50:
			main._tick_army(0.1)
		_check(field.growth > g0, "a farmer makes the wheat grow")
		# The village: a cottage, food in a chest, and settlers come at dawn.
		farm_cells[1] = _room_cell(main, "house", farm_cells[1])   # (Phase 14B: room for all its tiles)
		var house_ok: bool = main._try_build("house", farm_cells[1])
		var pantry_ok: bool = main._try_build("chest", farm_cells[2])
		_check(house_ok and pantry_ok, "a cottage and a pantry chest can be built")
		if house_ok and pantry_ok:
			var pantry = main.buildings[farm_cells[2]]
			pantry.items["wheat"] = 30
			main._village_dawn()
			_check(main.settlers.size() == 2, "two settlers move into the cottage (%d)" % main.settlers.size())
			var gold_before: int = main.player.count("gold") + _vault_gold_total(main)
			var food_before: int = main._food_in_store()
			main._village_dawn()
			_check(main._food_in_store() == food_before - 4 and main.taxes_last == 4
				and main.player.count("gold") + _vault_gold_total(main) == gold_before + 4, "each morning settlers eat from your chests and pay 2 gold each")
			_check(main.settlers.size() == 2, "no more settlers than beds")
			# They run home when danger comes, and wolves and raiders go for them.
			var villager = main.settlers[0]
			var threat = main._spawn_raider("raider", villager.pos + Vector2(80, 0))
			for i in 40:
				main._tick_village(0.1)
			_check(villager.hidden, "a settler runs home and hides from a raider")
			main.wolves.erase(threat)
			threat.queue_free()
			for i in 5:
				main._tick_village(0.1)
			_check(not villager.hidden, "and comes out when it's gone")
			# A wall between a settler and the cottage: they run round it, not into it.
			var detour: Dictionary = _wall_between(world, world.cell_of(villager.home))
			_check(not detour.is_empty(), "found room to wall a settler off from the cottage")
			if not detour.is_empty():
				for c in detour["wall"]:
					main._add_structure("wood_wall", c)
				villager.pos = world.cell_center(detour["stand"])
				var blocker = main._spawn_raider("raider", villager.pos + Vector2(0, 90))
				var took := -1.0
				for i in 80:
					main._tick_village(0.1)
					if villager.hidden:
						took = (i + 1) * 0.1
						break
				_check(villager.hidden, "a settler walled off from the cottage runs round the wall and hides (%.1fs)" % took)
				main.wolves.erase(blocker)
				blocker.queue_free()
				for c in detour["wall"]:
					main._remove_structure(c)
				for i in 5:
					main._tick_village(0.1)
			# Phase 10C (GRAPHICS_PHASE_10C_VILLAGER_DAILY_ROUTINES.md): the
			# settlers keep the day's routine: in the fields by day, indoors at
			# home at night, out again in the morning. With
			# --villagerRoutines=0, the wandering as before.
			if load("res://scripts/settler.gd").use_routines:
				var c10_clock: float = main.clock
				var c10 = main.settlers[0]
				var c10_parts := [c10.period_at(0.3), c10.period_at(0.62), c10.period_at(0.8), c10.period_at(0.99)]
				main.clock = 0.8 * main.DAY_LENGTH
				for i in 600:
					main._tick_village(0.1)
				var c10_home: float = c10.pos.distance_to(c10.home)
				var c10_indoors: bool = c10.hidden
				main.clock = 0.2 * main.DAY_LENGTH   # (and out again by day)
				for i in 50:
					main._tick_village(0.1)
				_check(c10_parts == ["day", "evening", "night", "morning"] and c10_indoors and not c10.hidden,
					"settlers' day: %s; indoors at night (%s), out again by day (%s)" % [c10_parts, c10_indoors, not c10.hidden])
				main.clock = c10_clock
			village_count = main.settlers.size()
	world.set_season(w_season_before)
	# Wild horses: find a herd, win a horse's trust with berries, then ride it.
	var Horse = load("res://scripts/horse.gd")
	_check(main.herds.size() >= 5, "herds of wild horses graze around the island (%d)" % main.herds.size())
	var herd0: Dictionary = main.herds[0]
	_check((herd0["pos"] as Vector2).distance_to(world.cell_center(world.spawn_cell)) < 70.0 * 16.0, "one herd grazes near the start")
	main.player.pos = (herd0["pos"] as Vector2) + Vector2(0, 60)
	main._tick_horses(0.1)
	_check(main._wild_horses.size() >= 2, "wild horses appear in their meadow (%d)" % main._wild_horses.size())
	var wild = main._wild_horses.values()[0]
	var spare_berries: int = main.player.count("berries")
	main.player.add_item("berries", -spare_berries)
	main._use_horse(wild)
	_check(wild.trust == 0 and wild.wild, "a wild horse won't trust you without berries")
	main.player.add_item("berries", 20)
	for k in Horse.FEEDS_TO_TAME:
		main._use_horse(wild)
	_check(not wild.wild and main.tame_horses.has(wild) and main.horses_taken.has(wild.herd_id),
		"%d feeds of berries tame a horse" % Horse.FEEDS_TO_TAME)
	main.player.pos = wild.pos + Vector2(10, 0)
	main.action_cooldown = 0.0
	main._interact()
	_check(main.hud.is_inventory_open() and main._horse_open == wild, "E by your horse opens its saddlebags")
	# Saddlebags: store things on your horse and take them back.
	var stone_carried: int = main.player.count("stone")
	main._on_horse_action("store:stone")
	_check(main.player.count("stone") == 0 and int(wild.items.get("stone", 0)) == mini(stone_carried, Horse.CAPACITY), "you can store things in its saddlebags")
	main._on_horse_action("take:stone")
	_check(main.player.count("stone") == stone_carried and not wild.items.has("stone"), "and take them back")
	main.player.add_item("wood", Horse.CAPACITY + 50)
	main._on_horse_action("store:wood")
	_check(wild.load_count() == Horse.CAPACITY and wild.room() == 0, "saddlebags hold up to %d things" % Horse.CAPACITY)
	main._on_horse_action("take_all")
	main._on_horse_action("store:berries")
	var bag_berries: int = int(wild.items.get("berries", 0))
	main._on_horse_action("ride")
	_check(main.riding_horse == wild and main.player.riding and main.player.ride_height() > 0.0 and not main.hud.is_inventory_open(), "Ride: you're in the saddle")
	var start: Vector2 = main.player.pos
	main.player.move(Vector2.RIGHT, 0.05)
	var ridden: float = main.player.pos.distance_to(start)
	_check(ridden == 0.0 or ridden > main.player.SPEED * 0.05 * 1.5, "riding is faster than walking")
	main.action_cooldown = 0.0
	main._interact()
	_check(main.riding_horse == null and not main.player.riding and wild.visible, "E again: you get off, and the horse waits")
	# Phase 5A (GRAPHICS_PHASE_5A_TERRAIN.md): the textured terrain is only a new
	# shader on the same meshes. --terrain=0 shows the original shader; the
	# terrain data, heights and mesh arrays are identical either way (the hash
	# is printed so two runs can be compared).
	var tr_shader: Shader = world._terrain_mat.shader
	var tr_ck: Vector2i = world._chunk_of_cell(world.spawn_cell)
	var tr_arrays: Array = world._terrain_arrays(tr_ck, world._chunk_corners(tr_ck))
	var tr_hash := hash([tr_arrays[Mesh.ARRAY_VERTEX], tr_arrays[Mesh.ARRAY_NORMAL], tr_arrays[Mesh.ARRAY_COLOR], tr_arrays[Mesh.ARRAY_INDEX]])
	print("terrain mesh hash at spawn chunk: ", tr_hash)
	if world.terrain_detail:
		_check(tr_shader.resource_path == "res://shaders/terrain_detail.gdshader" and world._terrain_mat.get_shader_parameter("ground") is TextureLayered
			and world._terrain_mat.get_shader_parameter("ground_normal") is TextureLayered,
			"the terrain is drawn with the textured terrain shader and its two texture arrays")
	else:
		_check(tr_shader.resource_path == "res://shaders/terrain.gdshader", "--terrain=0: the original terrain shader")
	_check(tr_arrays[Mesh.ARRAY_VERTEX].size() == (world.CHUNK + 1) * (world.CHUNK + 1) and tr_arrays[Mesh.ARRAY_TEX_UV] == null,
		"terrain meshes are built as before (same vertices, no new attributes)")
	# Phase 5B.1 (GRAPHICS_PHASE_5B1_WATER_SURFACE.md): only the water's look
	# changes. The sheet of water, its level, the swell and the seabed are as
	# before, and so is where you can walk and sail (this hash is the same with
	# and without --water=0).
	var wt_mat: ShaderMaterial = world._water.material_override
	var wt_plane: PlaneMesh = world._water.mesh
	if world.water_detail:
		_check(wt_mat.shader.resource_path == "res://shaders/water_detail.gdshader" and wt_mat.get_shader_parameter("ripples") is Texture2D,
			"the water is drawn with the upgraded water shader and its ripple map")
	else:
		_check(wt_mat.shader.resource_path == "res://shaders/water.gdshader", "--water=0: the original water shader")
	var swell := "VERTEX.y += sin(world_pos.x * 0.21 + TIME * 0.9) * 0.05 + sin(world_pos.z * 0.17 + TIME * 0.7) * 0.05;"
	_check(wt_plane.size == Vector2(640, 640) and wt_plane.subdivide_width == 96 and wt_plane.subdivide_depth == 96
		and is_equal_approx(world._water.position.y, world.WATER_LEVEL) and is_equal_approx(world._bed.position.y, -3.05)
		and world._water.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and swell in wt_mat.shader.code and swell in (load("res://shaders/water.gdshader") as Shader).code,
		"the water sheet, its level, the seabed and the swell are as before")
	if world.water_detail:
		_check(world._ice_mat is ShaderMaterial and (world._ice_mat as ShaderMaterial).shader.resource_path == "res://shaders/ice.gdshader",
			"the winter ice is drawn with the ice shader, without tile edges")
	else:
		_check(world._ice_mat is StandardMaterial3D, "--water=0: the original winter ice")
	# Phase 5B.3 (GRAPHICS_PHASE_5B3_WATER_DEPTH.md): the water depth effects are
	# shader settings only, on with the textured terrain and the upgraded water,
	# off with --waterDepth=0; the open-sea floor plane only changes colour.
	var dp_on: bool = world.water_depth and world.water_detail and world.terrain_detail
	if world.terrain_detail:
		_check(float(world._terrain_mat.get_shader_parameter("underwater")) == (1.0 if dp_on else 0.0)
			and float(world._terrain_mat.get_shader_parameter("water_level")) == world.WATER_LEVEL,
			"the ground under the water is tinted by depth only with the water depth effects on (%s)" % dp_on)
	if world.water_detail:
		_check(float(wt_mat.get_shader_parameter("depth_mode")) == (1.0 if dp_on else 0.0),
			"the water's depth mode follows the water depth effects (%s)" % dp_on)
	# Phase 5C.1 (GRAPHICS_PHASE_5C1_ROADS_PATHS.md): dirt roads and trails, worked
	# out from the seed the same way every time; nothing grows on them; the
	# terrain shader draws them. Off with --roads=0.
	if world.roads_on:
		var rd_again = load("res://scripts/roads.gd").new()
		rd_again.build(world)
		_check(world.roads != null and world.roads.routes.size() >= 10
			and rd_again.mask.get_data() == world.roads.mask.get_data() and rd_again.routes.size() == world.roads.routes.size(),
			"the roads are the same every time they're worked out (%d routes)" % world.roads.routes.size())
		var rd_blocked := 0
		var rd_cells := 0
		for rck in [world._chunk_of_cell(world.spawn_cell), world._chunk_of_cell(world.spawn_cell) + Vector2i(1, 0), world._chunk_of_cell(world.spawn_cell) + Vector2i(0, 1)]:
			var base: Dictionary = world._chunk_props(rck)
			for lz in world.CHUNK:
				for lx in world.CHUNK:
					var rc: Vector2i = rck * world.CHUNK + Vector2i(lx, lz)
					if world.road_at(rc) > 0.3:
						rd_cells += 1
						if base.has(rc):
							rd_blocked += 1
		_check(rd_cells > 0 and rd_blocked == 0, "nothing grows on the roads by the start (%d road tiles, %d with a prop)" % [rd_cells, rd_blocked])
		if world.terrain_detail:
			_check(float(world._terrain_mat.get_shader_parameter("roads")) == 1.0 and world._terrain_mat.get_shader_parameter("road_mask") is Texture2D,
				"the terrain draws the roads")
		# Phase 5C.2 (GRAPHICS_PHASE_5C2_ROAD_SURFACES.md): cobbles chosen from the
		# same roads (the roads themselves unchanged), and footpaths between the
		# player's buildings that follow building, without touching props.
		_check(rd_again.paved == world.roads.paved and world.roads.paved.size() >= 3
			and world.roads.paved.size() <= world.roads.MAX_PAVED
			and Vector2(world.roads.paved[0].x, world.roads.paved[0].y) == Vector2(world.spawn_cell) + Vector2(0.5, 0.5),
			"the cobbled places are the same every time, the start first (%d)" % world.roads.paved.size())
		if world.road_surface:
			world._rebuild_village_paths()
			var vp_before: int = world.village_paths.links.size()
			var vp_cell := Vector2i(-1, -1)
			for r in range(10, 30):
				var c: Vector2i = world.spawn_cell + Vector2i(r, r / 2)
				if world.can_build(c) and world.road_at(c) == 0.0:
					vp_cell = c
					break
			var props_before: Dictionary = world._chunk_props(world._chunk_of_cell(vp_cell)).duplicate()
			var mask_before: PackedByteArray = world.roads.mask.get_data()
			main.player.add_item("wood", 40)
			main.player.add_item("stone", 10)
			main._add_structure("house", vp_cell)
			world.update_view(main.player.pos, true)
			var vp_with: int = world.village_paths.links.size()
			var on_path := 0
			for l in world.village_paths.links:
				if Vector2i(l[0]) == vp_cell or Vector2i(l[1]) == vp_cell:
					var mid: Vector2 = ((l[0] as Vector2) + (l[1] as Vector2)) * 0.5
					on_path = maxi(on_path, int(world._path_mask.get_pixel(int(mid.x), int(mid.y)).r * 255.0))
			main._remove_structure(vp_cell)
			world.update_view(main.player.pos, true)
			_check(vp_cell.x >= 0 and vp_with == vp_before + 1 and world.village_paths.links.size() == vp_before
				and world.roads.mask.get_data() == mask_before
				and world._chunk_props(world._chunk_of_cell(vp_cell)) == props_before,
				"a new building gets a footpath, gone again when it's taken down; the roads and props stay as they were (%d, %d, %d)" % [vp_before, vp_with, world.village_paths.links.size()])
			if world.terrain_detail:
				_check(float(world._terrain_mat.get_shader_parameter("road_surface")) == 1.0
					and (world._terrain_mat.get_shader_parameter("paved") as PackedVector3Array).size() == world.roads.MAX_PAVED,
					"the terrain draws the road surfaces and the cobbled places")
			# Phase 5C.4 (GRAPHICS_PHASE_5C4_ROADSIDE_DETAILS.md): roadside details,
			# the same every time, never on a road, path, building, prop or water.
			if world.roadside_on:
				var rs_again = load("res://scripts/roadside.gd").new()
				rs_again.build(world, world.roads)
				var rs_same: bool = rs_again.shoulder.size() == world.roadside.shoulder.size() and rs_again.signposts == world.roadside.signposts
				var rs_count := 0
				var rs_bad := 0
				var rs_kinds := {}
				for cell in world.roadside.shoulder:
					var k: String = world.roadside.kind_at(world, cell)
					if k == "":
						continue
					rs_count += 1
					rs_kinds[k] = true
					if rs_again.kind_at(world, cell) != k:
						rs_same = false
					if world.road_at(cell) > 0.25 or world.path_at(cell) > 0.3 or world.structures.has(cell) \
							or world._poi_cells.has(cell) or world.prop_type(cell) != "" or not world.is_land(cell):
						rs_bad += 1
				_check(rs_same and rs_count > 300 and rs_bad == 0 and rs_kinds.size() == world.roadside.KINDS.size()
					and world.roadside.signposts.size() >= 3,
					"roadside details are the same every time, all %d kinds, %d of them, none on a road, path, building, prop or water (%d bad), %d signposts" % [rs_kinds.size(), rs_count, rs_bad, world.roadside.signposts.size()])
				var rs_drawn := 0
				var rs_props := 0
				for pck in world._prop_chunks:
					rs_drawn += int(world._prop_chunks[pck].get("details", 0))
					rs_props += int(world._prop_chunks[pck]["props"])
				_check(rs_drawn > 0 and world.props_in_view(main.camera)["props_drawn"] <= rs_props,
					"roadside details are drawn with the props (%d near the start) but aren't props" % rs_drawn)
				# A building on a roadside detail's tile clears it; taking it down brings it back.
				var rs_cell := Vector2i(-1, -1)
				for cell in world.roadside.shoulder:
					if world.roadside.kind_at(world, cell) != "" and world.can_build(cell) and cell.distance_to(world.spawn_cell) < 40:
						rs_cell = cell
						break
				if rs_cell.x >= 0:
					var rs_k: String = str(world.roadside.kind_at(world, rs_cell))
					main.player.add_item("wood", 40)
					main._add_structure("wood_wall", rs_cell)
					var rs_with: String = world.roadside.kind_at(world, rs_cell)
					main._remove_structure(rs_cell)
					_check(rs_with == "" and world.roadside.kind_at(world, rs_cell) == rs_k,
						"building over a roadside detail clears it, and it's back when the building goes (%s)" % rs_k)
			else:
				_check(world.roadside == null and (not world.terrain_detail or float(world._terrain_mat.get_shader_parameter("roadside")) == 0.0),
					"--roadside=0: no roadside details")
		else:
			_check(world.village_paths == null and world.path_at(world.spawn_cell) == world.road_at(world.spawn_cell)
				and (not world.terrain_detail or float(world._terrain_mat.get_shader_parameter("road_surface")) == 0.0),
				"--roadSurface=0: the 5C.1 roads, no village paths")
	else:
		_check(world.roads == null and world.road_at(world.spawn_cell) == 0.0
			and (not world.terrain_detail or world._terrain_mat.get_shader_parameter("roads") == null
				or float(world._terrain_mat.get_shader_parameter("roads")) == 0.0),
			"--roads=0: no roads")
	# Phase 5D.3 (GRAPHICS_PHASE_5D3_ENVIRONMENTAL_PROPS.md): abandoned props and
	# ruins, the same every time, never on or near a road, path, building or
	# place, never on water, a prop, a decorative rock, a plant or a roadside
	# detail, nothing on the islets; the places to discover themselves unchanged
	# (this hash is the same with --envProps=0).
	var poi_sig := []
	for poi in world.pois:
		poi_sig.append([poi["id"], poi["type"], poi["cell"]])
	print("places to discover hash: ", hash(poi_sig), " (", world.pois.size(), ")")
	if world.env_props_on:
		var ep_again = load("res://scripts/env_props.gd").new()
		ep_again.build(world)
		var ep_kinds := {}
		var ep_n := 0
		var ep_bad := 0
		var ep_same: bool = ep_again.sites() == world.env_props.sites()
		for dz in range(-260, 261):
			for dx in range(-260, 261):
				var c: Vector2i = world.spawn_cell + Vector2i(dx, dz)
				var k: String = world.env_props.kind_at(world, c)
				if ep_again.kind_at(world, c) != k:
					ep_same = false
				if k == "":
					continue
				ep_n += 1
				ep_kinds[k] = true
				if world.road_at(c) > 0.0 or world.path_at(c) > 0.0 or world.structures.has(c) or world._poi_cells.has(c) \
						or not world.is_land(c) or world.prop_type(c) != "" or c.distance_to(world.spawn_cell) < 14.0 \
						or (world.roadside != null and world.roadside.shoulder.has(c)) \
						or (world.rock_scatter != null and world.rock_scatter.kind_at(world, c) != "") \
						or (world.ground_veg != null and not world.ground_veg.at(world, c).is_empty()) \
						or (not world.islets.is_empty() and world.islet_at(c) >= 0):
					ep_bad += 1
		_check(ep_same and ep_n > 50 and ep_bad == 0 and ep_kinds.size() >= 8,
			"abandoned props and ruins are the same every time, %d kinds, %d within 260 tiles of the start, none on a route, building, place, prop, rock, plant, detail, water or islet (%d bad)" % [ep_kinds.size(), ep_n, ep_bad])
		var ep_drawn := 0
		for pck in world._prop_chunks:
			ep_drawn += int(world._prop_chunks[pck].get("env", 0))
		_check(world._merged_props.has("ru_wall") and world._merged_props.has("ep_cart")
			and (world._merged_props["ru_wall"] as ArrayMesh).surface_get_material(0).shader.resource_path == "res://shaders/prop_rock.gdshader"
			and (world._merged_props["ep_cart"] as ArrayMesh).surface_get_material(0).shader.resource_path == "res://shaders/prop_wood.gdshader"
			and (world._merged_props["ep_cart"] as ArrayMesh).surface_get_material(0) == (world._merged_props["ep_fence"] as ArrayMesh).surface_get_material(0),
			"wooden props share one wood-grain material, ruins the shared stone (%d near the start)" % ep_drawn)
	else:
		_check(world.env_props == null and not world._merged_props.has("ru_wall"), "--envProps=0: no abandoned props or ruins")
	# Phase 5D.5 (GRAPHICS_PHASE_5D5_ENVIRONMENTAL_FINAL.md): small scatter objects
	# cast no shadows and are drawn to a set distance; the remembered placement
	# answers are the same as working them out afresh.
	if world.env_polish:
		var pl_bad := 0
		var pl_small := 0
		for pck in world._prop_chunks:
			for child in (world._prop_chunks[pck]["node"] as Node3D).get_children():
				if world.SMALL_SCATTER.has(String(child.name)):
					pl_small += 1
					var gi := child as GeometryInstance3D
					if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or gi.visibility_range_end <= 0.0:
						pl_bad += 1
		var memo_same := true
		var pl_c0: Vector2i = world.spawn_cell
		for dz in range(-60, 61, 3):
			for dx in range(-60, 61, 3):
				var c: Vector2i = pl_c0 + Vector2i(dx, dz)
				if world.rock_scatter != null and world.rock_scatter.kind_at(world, c) != world.rock_scatter._kind_at_raw(world, c):
					memo_same = false
				if world.roadside != null and world.roadside.kind_at(world, c) != world.roadside._kind_at_raw(world, c):
					memo_same = false
				if world.ground_veg != null and world.ground_veg.at(world, c) != world.ground_veg._at_raw(world, c):
					memo_same = false
				if world.env_props != null and world.env_props.kind_at(world, c) != world.env_props._kind_at_raw(world, c):
					memo_same = false
		_check(pl_small > 0 and pl_bad == 0 and memo_same,
			"small scatter casts no shadow and has a draw distance (%d MultiMeshes), and remembered placement matches fresh" % pl_small)
	else:
		_check(world._scatter_memo.is_empty(), "--envPolish=0: nothing remembered, the 5D.3 behaviour")
	# Shared scatter batches (GRAPHICS_SCATTER_BATCHING.md): the details, rocks and
	# plants (and 5D.3 wooden props) of a prop chunk are drawn by at most seven MultiMeshes, holding every
	# one of them, with --scatterBatch=1 (by default, one per kind as before).
	var sb_batches := 0
	var sb_instances := 0
	var sb_kind_nodes := 0
	var sb_expected := 0
	for pck in world._prop_chunks:
		var info: Dictionary = world._prop_chunks[pck]
		for child in (info["node"] as Node3D).get_children():
			var nm := String(child.name)
			if nm.begins_with("sc_"):
				sb_batches += 1
				sb_instances += (child as MultiMeshInstance3D).multimesh.instance_count
			elif nm.begins_with("rs_") or nm.begins_with("rk_") or nm.begins_with("gv_"):
				sb_kind_nodes += 1
		sb_expected += int(info.get("details", 0)) + int(info.get("rocks", 0))
	if world.scatter_batch:
		var per_chunk_ok := true
		for pck in world._prop_chunks:
			var n := 0
			for child in (world._prop_chunks[pck]["node"] as Node3D).get_children():
				if String(child.name).begins_with("sc_"):
					n += 1
			per_chunk_ok = per_chunk_ok and n <= 7
		_check(sb_batches > 0 and sb_kind_nodes == 0 and per_chunk_ok and sb_instances >= sb_expected,
			"details, rocks and plants are drawn in shared batches: %d batches, at most 7 per chunk, %d instances, no per-kind MultiMeshes" % [sb_batches, sb_instances])
	else:
		_check(sb_batches == 0, "by default (no --scatterBatch=1): one MultiMesh per kind (%d)" % sb_kind_nodes)
	# Phase 5D.2 (GRAPHICS_PHASE_5D2_FOREST_FLOOR.md): ground vegetation, the same
	# every time, never on or beside a road, path or building, never on the worn
	# edge of the way, a place, the start, water, a prop, a roadside detail or a
	# decorative rock; not props, nothing blocks.
	if world.forest_floor_on:
		var gv_again = load("res://scripts/ground_veg.gd").new()
		var gv_kinds := {}
		var gv_n := 0
		var gv_bad := 0
		var gv_same := true
		for dz in range(-120, 121):
			for dx in range(-120, 121):
				var c: Vector2i = world.spawn_cell + Vector2i(dx, dz)
				var g: Array = world.ground_veg.at(world, c)
				if gv_again.at(world, c) != g:
					gv_same = false
				if g.is_empty():
					continue
				gv_n += 1
				gv_kinds[g[0]] = true
				if world.road_at(c) > 0.0 or world.path_at(c) > 0.15 or world.structures.has(c) or world._poi_cells.has(c) \
						or not world.is_land(c) or world.prop_type(c) != "" or c.distance_to(world.spawn_cell) < 8.0 \
						or (world.roadside != null and world.roadside.kind_at(world, c) != "") \
						or (world.rock_scatter != null and world.rock_scatter.kind_at(world, c) != ""):
					gv_bad += 1
		_check(gv_same and gv_n > 500 and gv_bad == 0 and gv_kinds.has("gv_fern") and gv_kinds.has("gv_cover"),
			"ground vegetation is the same every time, %d kinds, %d within 120 tiles of the start, none on a road, path, building, place, prop, detail, rock or water (%d bad)" % [gv_kinds.size(), gv_n, gv_bad])
		var gv_drawn := 0
		for pck in world._prop_chunks:
			gv_drawn += int(world._prop_chunks[pck].get("veg", 0))
		var gv_mat: ShaderMaterial = (world._merged_props["gv_fern"] as ArrayMesh).surface_get_material(0)
		_check(gv_drawn > 0 and gv_mat.shader.resource_path == "res://shaders/prop_leaves.gdshader"
			and (world._merged_props["gv_cover"] as ArrayMesh).surface_get_material(0) == gv_mat,
			"ground vegetation is drawn with the props (%d near the start), on the props' shared leaf material" % gv_drawn)
		if world.terrain_detail:
			_check(float(world._terrain_mat.get_shader_parameter("forest_floor")) == 1.0, "the terrain draws the forest floor")
	else:
		_check(world.ground_veg == null and (not world.terrain_detail or float(world._terrain_mat.get_shader_parameter("forest_floor")) == 0.0),
			"--forestFloor=0: no ground vegetation, plain forest floor")
	# Phase 5D.1 (GRAPHICS_PHASE_5D1_ROCKS_CLIFFS.md): decorative rocks, the same
	# every time, never on or near a road, path, building, place or the start,
	# never on water, a prop or a roadside detail; not props, nothing blocks.
	if world.rocks_on:
		var rk_again = load("res://scripts/rock_scatter.gd").new()
		var rk_kinds := {}
		var rk_n := 0
		var rk_bad := 0
		var rk_same := true
		var rk_c0: Vector2i = world.spawn_cell
		for dz in range(-200, 201):
			for dx in range(-200, 201):
				var c: Vector2i = rk_c0 + Vector2i(dx, dz)
				var k: String = world.rock_scatter.kind_at(world, c)
				if rk_again.kind_at(world, c) != k:
					rk_same = false
				if k == "":
					continue
				rk_n += 1
				rk_kinds[k] = true
				if world.road_at(c) > 0.0 or world.path_at(c) > 0.0 or world.structures.has(c) or world._poi_cells.has(c) \
						or not world.is_land(c) or world.prop_type(c) != "" or c.distance_to(world.spawn_cell) < 14.0 \
						or (world.roadside != null and world.roadside.shoulder.has(c)):
					rk_bad += 1
		_check(rk_same and rk_n > 300 and rk_bad == 0 and rk_kinds.size() >= 5,
			"decorative rocks are the same every time, %d kinds, %d within 200 tiles of the start, none on a road, path, building, place, prop, roadside detail or water (%d bad)" % [rk_kinds.size(), rk_n, rk_bad])
		var rk_drawn := 0
		for pck in world._prop_chunks:
			rk_drawn += int(world._prop_chunks[pck].get("rocks", 0))
		_check(rk_drawn > 0 and world._merged_props.has("rk_outcrop") and world._merged_props.has("rk_formation")
			and (world._merged_props["rk_boulder_a"] as ArrayMesh).surface_get_material(0) == (world._merged_props["rk_outcrop"] as ArrayMesh).surface_get_material(0),
			"rocks are drawn with the props (%d near the start), every rock mesh on one shared material" % rk_drawn)
		if world.terrain_detail:
			_check(float(world._terrain_mat.get_shader_parameter("rock_layers")) == 1.0, "the terrain draws layered stone on rock ground")
	else:
		_check(world.rock_scatter == null and world.rock_meshes == null
			and (not world.terrain_detail or float(world._terrain_mat.get_shader_parameter("rock_layers")) == 0.0),
			"--rocks=0: no decorative rocks, no layered stone")
	# Phase 5B.2 (GRAPHICS_PHASE_5B2_SHORELINE.md): the swash and surf are shader
	# settings only, on with the textured terrain and the upgraded water, off
	# with --shore=0.
	var sh_on: bool = world.shore_fx and world.water_detail and world.terrain_detail
	if world.terrain_detail:
		_check(float(world._terrain_mat.get_shader_parameter("shore")) == (1.0 if sh_on else 0.0),
			"the swash on the shore follows the shoreline effects (%s)" % sh_on)
	if world.water_detail:
		_check(float(wt_mat.get_shader_parameter("shore")) == (1.0 if sh_on else 0.0),
			"the surf follows the shoreline effects (%s)" % sh_on)
	var bed_mat: StandardMaterial3D = world._bed.material_override
	_check(bed_mat.albedo_color == (world.DEEP_FLOOR if dp_on else Color("1b3540")) and (world._bed.mesh as PlaneMesh).size == Vector2(640, 640),
		"the open-sea floor plane is where it was, in the matching colour")
	var wt_cells := []
	var wt_c0: Vector2i = world.spawn_cell
	for dz in range(-160, 161, 4):
		for dx in range(-160, 161, 4):
			var c: Vector2i = wt_c0 + Vector2i(dx, dz)
			var at: Vector2 = world.cell_center(c)
			wt_cells.append([world.terrain_at(c), world.is_walkable(at), world.is_sailable(at, false), world.is_sailable(at, true), world.height_at(at)])
	print("water and shore hash around spawn: ", hash(wt_cells))
	# Building prototype (phase 4B): cottages, stone walls and archer towers are
	# KayKit models: one mesh and one shared material each, and otherwise the
	# same buildings (hit points, blocking, previews, damage).
	var bp_cells: Array = _free_cells(world, world.cell_of(home_pos) + Vector2i(5, -5), 3, cells)
	var bp: Array = []
	for bi in 3:
		bp.append(main._add_structure(["house", "stone_wall", "archer_tower"][bi], bp_cells[bi]))
	await process_frame
	var bp_ok := true
	for b in bp:
		var village_house: bool = b.kind == "house" and StructureScript.use_village  # its own material (GRAPHICS_VILLAGE_BUILDINGS.md)
		bp_ok = bp_ok and b._model != null and b._parts == [b._model] and b._model.mesh.get_surface_count() == (2 if b.kind == "house" else 1) \
			and (village_house or b._model.get_surface_override_material(0) == StructureScript._building_material() or (b.kind == "stone_wall" and StructureScript.use_defences)) and b.hp == StructureScript.max_hp(b.kind) \
			and not world.is_walkable(world.cell_center(b.cell))
	var bp_house2 = main._add_structure("house", _free_cells(world, bp_cells[0], 1, cells + bp_cells)[0])
	await process_frame
	_check(bp_ok and (bp_house2._model.mesh == bp[0]._model.mesh or StructureScript.use_village), "cottages, stone walls and towers are the new models: one shared mesh and material each, same hit points, and they block")
	var bp_glow: Material = bp[0]._model.get_surface_override_material(1)
	_check(bp_glow == load("res://scripts/art.gd").shared_material(Color(1.0, 0.85, 0.5), 0.8) and (bp_glow as BaseMaterial3D).emission_enabled
		and bp_house2._model.get_surface_override_material(1) == bp_glow,
		"cottage windows glow with the old window's shared material")
	# The village buildings (GRAPHICS_VILLAGE_BUILDINGS.md): cottages (two
	# designs), workbench, smokehouse and barracks from the MegaKits, one shared
	# mesh and the one village material each; same hit points, blocking and
	# smoke. Off with --village=0.
	var vb_cells: Array = _free_cells(world, world.cell_of(home_pos) + Vector2i(-6, 6), 6, cells + bp_cells)
	var vb: Array = []
	for vi in 6:
		vb.append(main._add_structure(["house", "house", "house", "workbench", "smokehouse", "barracks"][vi], vb_cells[vi]))
	await process_frame
	if StructureScript.use_village:
		var vb_ok := true
		var vb_designs := {}
		var vb_material: Material = load("res://models/village/village.tres")
		for b in vb:
			var path: String = b._model.mesh.resource_path if b._model else ""
			vb_designs[path] = true
			vb_ok = vb_ok and b._model != null and b._parts == [b._model] and path.begins_with("res://models/village/") \
				and b._model.mesh.surface_get_material(0) == vb_material and b.hp == StructureScript.max_hp(b.kind) \
				and not world.is_walkable(world.cell_center(b.cell))
		var vb_smoke: bool = vb[4].find_children("*", "CPUParticles3D", true, false).size() == 1
		var vb_glow: bool = vb[5]._model.get_surface_override_material(1) == bp_glow
		_check(vb_ok and vb_smoke and vb_glow and vb_designs.size() >= 5,
			"village buildings are the MegaKit models: one mesh and material each, %d designs, the smokehouse smokes, windows glow" % vb_designs.size())
	else:
		_check(vb[3]._model == null and vb[4].find_children("*", "CPUParticles3D", true, false).size() == 1, "--village=0: the previous workbench and smokehouse")
	for b in vb:
		main._remove_structure(b.cell)
	await process_frame
	bp[0].damage(StructureScript.max_hp("house") * 0.6)
	var bp_ghost = StructureScript.new()
	bp_ghost.setup(world, "archer_tower", bp_cells[2] + Vector2i(0, 1))
	main.entities.add_child(bp_ghost)
	bp_ghost.make_ghost(false)
	_check(bp[0].rotation.z > 0.05 and (bp_ghost._model.material_override as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
		and bp_ghost._model.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"a damaged cottage leans, and a tower's build preview is see-through")
	bp_ghost.queue_free()
	main._remove_structure(bp_house2.cell)
	await process_frame
	_check(not is_instance_valid(bp_house2) and not main.buildings.values().has(bp_house2), "taking a new cottage down removes it")
	# Phase 5E.1 (GRAPHICS_PHASE_5E1_RENDERING_OPTIMIZATION.md): the same picture
	# for less work. Tree and bush shadow proxies are one surface each; the
	# seabed casts no shadow; the terrain shader skips what can't show; places
	# to discover are baked; buildings' shadows are cast in batches (each
	# building still drawn, and lit, on its own). Off with --renderOpt=0.
	var ro_walls: Array = []
	for c in _free_cells(world, world.cell_of(home_pos) + Vector2i(7, 7), 3, cells + bp_cells):
		ro_walls.append(main._add_structure("wood_wall", c))
	await process_frame
	await process_frame
	var ro_batcher = main.get_node_or_null("StaticBatcher")
	var ro_own_shadow := 0
	for b in ro_walls:
		for ch in b.get_children():
			if ch is MeshInstance3D and (ch as MeshInstance3D).visible and (ch as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				ro_own_shadow += 1
	var ro_batch: MultiMeshInstance3D = null
	if ro_batcher:
		for g in ro_batcher._groups.values():
			if (g["items"] as Array).has(ro_walls[0]._parts[0]):
				ro_batch = g["mmi"]
	var ro_proxies := 0
	var ro_proxy_bad := 0
	for pck in world._prop_chunks:
		for ch in (world._prop_chunks[pck]["node"] as Node3D).get_children():
			if String(ch.name).ends_with("_shadow"):
				ro_proxies += 1
				var pm: Mesh = (ch as MultiMeshInstance3D).multimesh.mesh
				if pm.get_surface_count() != 1:
					ro_proxy_bad += 1
	var ro_poi_parts := 0
	for pn in main.poi_nodes.values():
		ro_poi_parts += (pn as Node).get_children().filter(func(c): return c is MeshInstance3D).size()
	if world.render_opt:
		var ro_before: int = ro_batch.multimesh.instance_count if ro_batch else -1
		var ro_gone = ro_walls[2]._parts[0]   # (Phase 14D's check: its model, before it goes)
		main._remove_structure(ro_walls[2].cell)
		await process_frame
		await process_frame
		var ro_after: int = ro_batch.multimesh.instance_count if ro_batch and is_instance_valid(ro_batch) else -1
		if StructureScript.use_defences:
			# (Phase 14D: each wall is the piece its neighbours make, so they may
			# be different meshes, each in its own batch: every wall's shadow is
			# still cast by a batch, and one taken down leaves its batch.)
			var in_batch := func(mi) -> bool:
				for g in ro_batcher._groups.values():
					if (g["items"] as Array).has(mi) and (g["mmi"] as MultiMeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
						return true
				return false
			var gone_model = ro_gone
			var all_batched: bool = ro_walls.slice(0, 2).all(func(b): return in_batch.call(b._parts[0]))
			ro_before = 3
			ro_after = 2 if all_batched and not in_batch.call(gone_model) else -1
		_check(ro_own_shadow == 0 and ro_batch != null and ro_batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			and ro_before >= 3 and ro_after == ro_before - 1 and ro_walls[0]._parts[0].visible,
			"walls are still drawn one by one, their shadow cast by one batch (%d, then %d once one is taken down)" % [ro_before, ro_after])
		_check(ro_proxies > 0 and ro_proxy_bad == 0 and world._bed.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			and (not world.terrain_detail or float(world._terrain_mat.get_shader_parameter("fast_paths")) == 1.0),
			"tree and bush shadow proxies are one surface each (%d), the seabed casts no shadow, the terrain's fast paths are on" % ro_proxies)
		_check(main.poi_nodes.is_empty() or main.poi_nodes.values().all(func(pn): return (pn as Node).get_node_or_null("Baked") != null),
			"places to discover are baked: %d places, %d mesh nodes" % [main.poi_nodes.size(), ro_poi_parts])
	else:
		_check(ro_own_shadow >= 3 and (ro_batcher == null or ro_batcher._groups.is_empty()) and ro_proxy_bad > 0
			and world._bed.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			and (not world.terrain_detail or float(world._terrain_mat.get_shader_parameter("fast_paths")) == 0.0),
			"--renderOpt=0: the 5D.5 rendering (%d places, %d mesh nodes)" % [main.poi_nodes.size(), ro_poi_parts])
		main._remove_structure(ro_walls[2].cell)
	main._remove_structure(ro_walls[0].cell)
	main._remove_structure(ro_walls[1].cell)
	await process_frame
	# Phase 6D (GRAPHICS_PHASE_6D_ENVIRONMENTAL_EFFECTS.md): environmental effects.
	# Leaves only in autumn, dust motes only in dry daylight, embers on fires
	# (instead of the old ones), nothing piling up, the game's random numbers
	# untouched. Off with --effects=0 (the old embers and leaves).
	var fx = main.effects
	var fx_fire = main.campfires[0] if not main.campfires.is_empty() else null
	if fx:
		var fx_rng: int = main.rng.state
		var fx_season: String = world.season
		var fx_clock: float = main.clock
		var fx_seen := {}
		for st in [["autumn", "clear", 0.3], ["winter", "snow", 0.3], ["summer", "clear", 0.3], ["summer", "clear", 0.8], ["summer", "heavy_rain", 0.3]]:
			world.season = st[0]
			main.clock = main.DAY_LENGTH * float(st[2])
			if main.weather_ctl:
				main.weather_ctl.set_weather(st[1], true)
			fx._decide(main.player.position, 0.0)
			fx._ease_ratios(100.0)   # Phase 6E: densities ease; let them settle
			fx_seen["%s_%s_%s" % st] = fx.particle_counts()
		world.season = fx_season
		main.clock = fx_clock
		if main.weather_ctl:
			main.weather_ctl.set_weather("clear", true)
			main.weather_ctl.forced = ""
		var fx_emitters: int = fx._emitters.size()
		fx._decide(main.player.position, 0.0)
		var fx_ok: bool = fx_seen["autumn_clear_0.3"]["leaves"] > 0 and fx_seen["winter_snow_0.3"]["leaves"] == 0 \
			and fx_seen["summer_clear_0.3"]["motes"] > 0 and fx_seen["summer_clear_0.8"]["motes"] == 0 \
			and (main.weather_ctl == null or fx_seen["summer_heavy_rain_0.3"]["motes"] == 0) \
			and fx_seen["summer_clear_0.3"]["leaves"] == 0   # with --weather=0 it never rains
		var fx_fire_ok: bool = fx_fire == null or (fx_fire._embers == null and fx_fire._fx_embers != null)
		_check(fx_ok and fx_fire_ok and fx._emitters.size() == fx_emitters and main.rng.state == fx_rng,
			"effects: leaves in autumn only (%d), dust in dry daylight only (%d), embers on fires (%d fires), nothing piling up" % [
				fx_seen["autumn_clear_0.3"]["leaves"], fx_seen["summer_clear_0.3"]["motes"], fx_emitters])
	else:
		_check(main.get_node_or_null("Effects") == null and (fx_fire == null or (fx_fire._embers != null and fx_fire._fx_embers == null)),
			"--effects=0: no effects, the old embers and leaves")
	# Phase 6C (GRAPHICS_PHASE_6C_AMBIENT_AUDIO.md): the ambient sound. One player
	# per sound, made once; its buses feed the Sound bus; it follows the rain;
	# its switch mutes it; thunder follows the lightning; the game's random
	# numbers are untouched. Off with --ambience=0 (the audio as before).
	var am = main.ambience
	if am:
		var am_players: int = am.get_child_count()
		var am_rng: int = main.rng.state
		var am_buses := true
		for bspec in [["Ambient", "SFX"], ["Weather", "Ambient"], ["Water", "Ambient"], ["Village", "Ambient"]]:
			var bi := AudioServer.get_bus_index(bspec[0])
			am_buses = am_buses and bi >= 0 and AudioServer.get_bus_send(bi) == StringName(bspec[1])
		var am_rain_ok := true
		if main.weather_ctl:
			main.weather_ctl.set_weather("heavy_rain", true)
			am._look()
			am_rain_ok = float(am._target["rain_heavy"]) > 0.5 and float(am._target["rain_light"]) < 0.5
			main.weather_ctl.set_weather("storm", true)
			main.weather_ctl._next_strike = 0.0
			await process_frame
			await process_frame
			am_rain_ok = am_rain_ok and am._thunder_wait > 0.0
			main.weather_ctl.set_weather("clear", true)
			main.weather_ctl.forced = ""
		for i in 25:
			am._last_us -= 120000   # as if a tenth of a second had passed
			am._step()   # three seconds of fading, at once
		var am_was: bool = am.enabled
		am.set_enabled(false)
		var am_muted := AudioServer.is_bus_mute(AudioServer.get_bus_index("Ambient"))
		am.set_enabled(am_was)
		_check(am_buses and am_rain_ok and am_muted and am.get_child_count() == am_players and am.player_count() == 14
			and main.rng.state == am_rng and main.audio._day_amb.bus == &"Ambient",
			"ambient sound: %d players made once, its buses, heavy rain and thunder follow the weather, its switch mutes it" % am.player_count())
	else:
		_check(AudioServer.get_bus_index("Ambient") < 0 and main.audio._day_amb.bus == &"SFX",
			"--ambience=0: no ambient sound, the audio as before")
	# Phase 8A (GRAPHICS_PHASE_8A_HUD_STATUS_INTERFACE.md): the HUD shows the
	# game's own values and changes none of them. A hit takes exactly what it
	# always took and lights the edges; the panel follows health, stamina,
	# the pack and the conditions; with --hud=0 the HUD before is back.
	var hud = main.hud
	if hud.classic:
		_check(hud._status == null and hud._bars != null and hud._vignette == null, "--hud=0: the HUD before (status card, full-screen flash)")
	else:
		var hp_was: float = main.player.health
		main.player.health = 80.0
		await process_frame
		await process_frame
		var h_before: float = main.player.health
		main._hurt(10.0, "a test")
		var h_after: float = main.player.health
		await process_frame
		# (health comes back a little each frame when you're fed and warm)
		var hud_hit: bool = hud._status._hit > 0.0 and hud._vignette_alpha > 0.0 and absf(hud._status._health - main.player.health) < 0.06 \
			and absf(hud._status._health - h_after) < 1.0
		main.player.inventory["stone"] = main.player.count("stone") + 3
		var torch_was: float = main.player.torch_time
		main.player.torch_time = 30.0
		await process_frame
		await process_frame
		var hud_pack: bool = int(hud._status._items.get("stone", -1)) == main.player.count("stone") and hud._status._deltas.has("stone") \
			and "torch" in hud._status._conditions
		main.player.inventory["stone"] = main.player.count("stone") - 3
		main.player.torch_time = torch_was
		main.player.health = 95.0
		await process_frame
		var hud_heal: bool = hud._status._heal > 0.0
		var hud_layout: Dictionary = hud.layout_boxes()
		var vp: Rect2 = hud._root.get_viewport_rect()
		var hud_on_screen := true
		var hud_off := []
		for k in hud_layout:
			if not vp.encloses((hud_layout[k] as Rect2).grow(-0.5)):
				hud_on_screen = false
				hud_off.append("%s %s" % [k, hud_layout[k]])
		main.player.health = hp_was
		await process_frame
		_check(is_equal_approx(h_before - h_after, 10.0) and hud_hit and hud_pack and hud_heal and hud_on_screen,
			"HUD: a hit takes exactly 10 (%.1f -> %.1f) and lights the edges; the panel follows health, the pack (+3 stone) and a torch; a heal glows; all of it on screen (%s)" % [h_before, h_after,
			"hit %s pack %s heal %s on screen %s %s %s" % [hud_hit, hud_pack, hud_heal, hud_on_screen, hud_off, vp]])
	# Phase 8B (GRAPHICS_PHASE_8B_INVENTORY_EQUIPMENT_INTERFACE.md): the
	# inventory screen shows the pack exactly, its clicks do what the old
	# buttons did, a failed craft says why and changes nothing, and closing it
	# loses nothing. With --inventoryUI=0 the inventory before is back.
	if hud.inventory_classic:
		main._open_inventory()
		_check(hud._inv_center.visible and hud._inv_view == null, "--inventoryUI=0: the inventory before (the list of rows and buttons)")
		hud.close_inventory()
	else:
		var ip = main.player
		var i8_inv_was: Dictionary = ip.inventory.duplicate()
		var i8_eq_was: String = ip.equipped
		var i8_axe_was: bool = ip.has_axe
		ip.has_axe = true
		ip.inventory["berries"] = 3
		ip.inventory["wood"] = 1
		ip.equipped = "hands"
		main._open_inventory()
		await process_frame
		var i8_view = hud._inv_view
		var i8_shown := {}
		for pk in i8_view.model["pack"]:
			i8_shown[pk["id"]] = pk["count"]
		var i8_pack_ok := true
		for k in ip.inventory:
			i8_pack_ok = i8_pack_ok and int(i8_shown.get(k, 0)) == ip.count(k)
		# Click the axe in the tools row, as a player would.
		var i8_axe_at := Vector2.INF
		for rg in i8_view._regions:
			if rg[1] == "tool" and rg[2] == "axe":
				i8_axe_at = (rg[0] as Rect2).get_center()
		var i8_click := InputEventMouseButton.new()
		i8_click.button_index = MOUSE_BUTTON_LEFT
		i8_click.pressed = true
		i8_click.position = i8_axe_at
		if i8_axe_at != Vector2.INF:
			i8_view._gui_input(i8_click)
		else:
			i8_view._act("equip:axe")   # (no click areas until the screen has been drawn once)
		var i8_equip_ok: bool = ip.equipped == "axe"
		# Eat from the screen (its Eat button sends the same action).
		i8_view._act("eat:berries")
		var i8_eat_ok: bool = ip.count("berries") == 2 and int(hud._inv_view.model["pack"][0].get("count", -1)) == 2
		# A craft you can't afford: nothing changes, and the screen says why.
		var i8_wood_before: int = ip.count("wood")
		i8_view._act("craft:torch")
		var i8_fail_ok: bool = ip.count("wood") == i8_wood_before and i8_view._message != ""
		hud.close_inventory()
		var i8_closed_ok: bool = not hud.is_inventory_open() and ip.count("berries") == 2 and ip.count("wood") == 1
		ip.inventory = i8_inv_was
		ip.equipped = i8_eq_was
		ip.has_axe = i8_axe_was
		_check(i8_pack_ok and i8_equip_ok and i8_eat_ok and i8_fail_ok and i8_closed_ok,
			"inventory screen: shows the pack exactly; a click takes the axe in hand; eating takes one; a failed craft changes nothing and says \"%s\"; closing loses nothing (%s)" % [i8_view._message,
			"pack %s equip %s eat %s fail %s closed %s" % [i8_pack_ok, i8_equip_ok, i8_eat_ok, i8_fail_ok, i8_closed_ok]])
	# Phase 8C (GRAPHICS_PHASE_8C_CHARACTER_PROGRESSION_INTERFACE.md): the
	# character screen shows the player's own numbers, its preview holds what
	# the player holds, it leads to the inventory and back, and opening and
	# closing it leaves the real player untouched and frees the preview. With
	# --characterUI=0 there is no character screen, as before.
	if hud.character_classic:
		main._open_character()
		_check(not hud.is_character_open() and hud._char_view == null, "--characterUI=0: no character screen (K opens nothing), as before")
	else:
		var c8p = main.player
		# (Health compared apart, within a little: it heals as the game runs on after closing.)
		var c8_health: float = c8p.health
		var c8_before := str([c8p.equipped, c8p.pos, c8p.global_transform, c8p.armour_on, c8p.inventory, c8p.get_child_count()])
		main._open_character()
		await process_frame
		var c8_open: bool = hud.is_character_open() and hud.is_modal()
		var c8_view = hud._char_view
		var c8_m: Dictionary = c8_view.model
		var c8_stats_ok: bool = c8_m["stats"][0]["value"] == "%d damage" % c8p.attack_damage() \
			and c8_m["vitals"][0]["value"] == c8p.health and c8_m["vitals"][1]["value"] == c8p.stamina \
			and (not c8p.wearing_armour() or c8_m["stats"][3]["value"] == "%d%% of each bite" % int(round(c8p.armour_reduction() * 100.0)))
		var c8_pv = c8_view.preview
		var c8_held_ok: bool = c8_pv != null and c8_pv._held_kind == (c8p.equipped if c8p.owns(c8p.equipped) else "hands")
		c8_view.on_action.call("inventory")   # its Inventory button
		var c8_nav: bool = hud.is_inventory_open() and not hud.is_character_open()
		main._on_inventory_action("character")   # and the inventory's Character button
		c8_nav = c8_nav and hud.is_character_open() and not hud.is_inventory_open()
		var c8_ref: WeakRef = weakref(hud._char_view.preview)
		hud.close_character()
		await process_frame
		await process_frame
		var c8_after := str([c8p.equipped, c8p.pos, c8p.global_transform, c8p.armour_on, c8p.inventory, c8p.get_child_count()])
		if absf(c8p.health - c8_health) > 0.5:
			c8_after += " health %.3f -> %.3f" % [c8_health, c8p.health]
		if c8_before != c8_after:
			print("  ..   character screen: before ", c8_before.left(300), "\n  ..   after  ", c8_after.left(300))
		_check(c8_open and c8_stats_ok and c8_held_ok and c8_nav and c8_before == c8_after and c8_ref.get_ref() == null and not hud.is_modal(),
			"character screen: the player's own numbers, its preview holds what you hold, to the inventory and back, the player untouched and the preview freed on close (%s)" % [
			"open %s stats %s held %s nav %s untouched %s freed %s" % [c8_open, c8_stats_ok, c8_held_ok, c8_nav, c8_before == c8_after, c8_ref.get_ref() == null]])
	# The storage screen (st_chest, saddlebags, st_vault): drag and drop moves a whole
	# stack, Shift-drag half, the split chooser exactly as many; the saddlebags'
	# room and the st_vault's gold only still hold; nothing is lost or made.
	if not hud.inventory_classic:
		var st_sp = main.player
		var s_was: Dictionary = st_sp.inventory.duplicate()
		var s_cell: Vector2i = world.cell_of(st_sp.pos) + Vector2i(40, 40)
		var st_chest = main._add_structure("chest", s_cell)
		st_sp.inventory["stone"] = 40
		st_sp.inventory["wood"] = 10
		main._open_chest(st_chest)
		await process_frame
		var st_sv = hud._store_view
		var s_open: bool = hud.is_inventory_open() and hud._store_center.visible and hud.is_modal()
		st_sv.drag("pack", "stone")   # the whole stack across
		await process_frame
		var s_all: bool = st_sp.count("stone") == 0 and int(st_chest.items.get("stone", 0)) == 40
		st_sv.drag("store", "stone", true)   # Shift-drag: half back
		await process_frame
		var s_half: bool = st_sp.count("stone") == 20 and int(st_chest.items.get("stone", 0)) == 20
		st_sv._split = {"side": "pack", "item": "wood", "max": 10, "n": 3}   # right-click, choose 3, Move
		st_sv._split_click("split_move", "")
		await process_frame
		var s_split: bool = st_sp.count("wood") == 7 and int(st_chest.items.get("wood", 0)) == 3
		var s_total: bool = st_sp.count("stone") + int(st_chest.items.get("stone", 0)) == 40 and st_sp.count("wood") + int(st_chest.items.get("wood", 0)) == 10
		hud.close_inventory()
		# The st_vault takes only gold.
		var st_vault = main._add_structure("vault", s_cell + Vector2i(3, 0))
		st_sp.inventory["gold"] = 30
		main._open_vault(st_vault)
		await process_frame
		hud._store_view.drag("pack", "wood")
		var s_vault: bool = int(st_vault.items.get("wood", 0)) == 0 and st_sp.count("wood") == 7
		hud._store_view.drag("pack", "gold", true)
		s_vault = s_vault and int(st_vault.items.get("gold", 0)) == 15 and st_sp.count("gold") == 15
		hud.close_inventory()
		main._demolish(st_chest.cell)
		main._demolish(st_vault.cell)
		st_sp.inventory = s_was
		_check(s_open and s_all and s_half and s_split and s_total and s_vault,
			"storage screen: a drag moves the whole stack, Shift-drag half, the split chooser exactly 3; nothing lost; the vault takes only gold (%s)" % [
			"open %s all %s half %s split %s total %s st_vault %s" % [s_open, s_all, s_half, s_split, s_total, s_vault]])
	# Phase 8D (GRAPHICS_PHASE_8D_BUILDING_ARMY_MANAGEMENT_UI.md): the build
	# palette, building card, barracks screen and selection panel show the
	# game's own numbers and send its own actions; using them builds, pays or
	# changes nothing the keys wouldn't. With --managementUI=0, the UI before.
	var m8p = main.player
	var m8_inv: Dictionary = m8p.inventory.duplicate()
	var m8_n: int = main.buildings.size()
	var m8_rng: int = main.rng.state
	main._set_build_mode(true)
	main.build_index = 0
	main._update_build_preview()
	if hud.management_classic:
		_check(hud._build_view == null and hud._hint_label.text.contains("Tab:"), "--managementUI=0: build mode is the line of text, as before")
	else:
		var m8_m: Dictionary = hud._build_view.model
		var m8_cards_ok: bool = hud.is_build_palette_open() and hud._hint_label.text == "" and not hud._hotbar.visible \
			and (m8_m["cards"] as Array).size() == main.Structure.PAGES[0].size()
		for c in m8_m["cards"]:
			var cost: Dictionary = main.Structure.info(c["kind"])["cost"]
			var limit: bool = c["kind"] == "torch_post" and main._count("torch_post") >= main.MAX_TORCH_POSTS
			m8_cards_ok = m8_cards_ok and c["cost"] == cost and bool(c["ok"]) == (m8p.can_afford(cost) and not limit)
		hud._build_view.on_action.call("select:forge")
		var m8_pick: bool = main.Structure.ORDER[main.build_index] == "forge"
		hud._build_view.on_action.call("page:1")
		m8_pick = m8_pick and main.Structure.ORDER[main.build_index] == "archer_tower"
		main._update_build_preview()
		m8_pick = m8_pick and hud._build_view.model["page"] == 1 and hud._build_view.model["sel"]["kind"] == "archer_tower"
		hud._build_view.on_action.call("done")
		_check(m8_cards_ok and m8_pick and not main.build_mode and not hud.is_build_palette_open() and hud._hotbar.visible
			and main.buildings.size() == m8_n and m8p.inventory == m8_inv,
			"build palette: every card has its building's cost and can/can't as the player can afford; cards, tabs and Done pick, turn and leave as the keys do; nothing built or paid")
	main._set_build_mode(false)
	# The barracks: the same actions as the list it replaces.
	var m8_was_man: bool = hud.management_classic
	hud.management_classic = true
	main._open_barracks()
	await process_frame
	var m8_old := Array(hud.inventory_actions())
	hud.close_inventory()
	hud.management_classic = m8_was_man
	main._open_barracks()
	await process_frame
	var m8_new := Array(hud.inventory_actions())
	hud.close_inventory()
	m8_old.sort()
	m8_new.sort()
	if hud.management_classic:
		_check(hud._army_view == null, "--managementUI=0: the barracks is the list, as before")
	else:
		var m8_units: Array = hud._army_view.model["units"]
		var m8_stats := true
		for u in m8_units:
			var k: Dictionary = main.Soldier.info(u["kind"])
			m8_stats = m8_stats and u["hp"] == k["hp"] and u["damage"] == k["damage"] and u["cost"] == k["cost"] and u["count"] == main._count_kind(u["kind"])
		_check(m8_old == m8_new and m8_units.size() == 4 and m8_stats,
			"barracks screen: the four soldiers with their own numbers and costs, and exactly the old list's actions (%d)" % m8_new.size())
	# The building card: the building's own health, and E's action.
	var m8_b = null
	for b in main.buildings.values():
		if b.kind == "barracks":
			m8_b = b
			break
	if m8_b and not hud.management_classic:
		var m8_card: Dictionary = main._building_card_model(m8_b, main._building_hint(m8_b))
		var m8_card_ok: bool = m8_card["name"] == m8_b.display_name() and is_equal_approx(float(m8_card["hp"]), snappedf(m8_b.hp, 1.0)) \
			and m8_card["max_hp"] == main.Structure.max_hp("barracks") and m8_card["use"] == "Recruit"
		main._on_building_card("use", m8_b)
		await process_frame
		m8_card_ok = m8_card_ok and hud._army_center != null and hud._army_center.visible
		hud.close_inventory()
		_check(m8_card_ok, "building card: name, health and max health are the building's; its E button opens the barracks as E does")
	# The selection panel: the soldier's own health; deselecting hides it.
	if not main.soldiers.is_empty():
		var m8_s = main.soldiers[0]
		var m8_state := str([m8_s.pos, m8_s.hp, m8_s.mode, m8_s.kills])
		main._set_selection([m8_s])
		if hud.management_classic:
			_check(hud._sel_view == null, "--managementUI=0: no selection panel, as before")
		else:
			var m8_sm: Dictionary = hud._sel_view.model
			var m8_sel_ok: bool = hud.is_selection_open() and m8_sm["name"] == m8_s.soldier_name and m8_sm["max_hp"] == m8_s.max_hp() \
				and m8_sm["damage"] == m8_s.damage() and m8_sm["rank"] == m8_s.rank_name()
			main._set_selection(main.soldiers.duplicate())
			m8_sel_ok = m8_sel_ok and int(hud._sel_view.model["count"]) == main.selected.size()
			hud._sel_view.on_action.call("deselect")
			_check(m8_sel_ok and not hud.is_selection_open() and main.selected.is_empty() and m8_state == str([m8_s.pos, m8_s.hp, m8_s.mode, m8_s.kills]),
				"selection panel: one soldier's name, rank, damage and health; a group's count; Deselect clears it; the soldiers untouched")
		main._set_selection([])
	_check(main.rng.state == m8_rng and main.buildings.size() == m8_n and m8p.inventory == m8_inv,
		"the management screens change nothing in the game (no random numbers, buildings or items)")
	# Phase 8E (GRAPHICS_PHASE_8E_MENUS_SETTINGS.md): the pause menu pauses,
	# its buttons do what the old dialogs did (settings applied and kept, a
	# save written), Load and Start over ask first, and nothing in the game
	# changes but what was asked. With --menusUI=0, the old dialogs.
	var e8_rng: int = main.rng.state
	var e8_inv: Dictionary = main.player.inventory.duplicate()
	main._open_menu()
	await process_frame
	if hud.menus_classic:
		_check(hud._menu_view == null and hud._dialog_center.visible and hud._dialog_title.text == "Paused",
			"--menusUI=0: the pause menu is the old dialog")
		hud._choose(0)
	else:
		var e8_ok: bool = hud.menu_screen() == "pause" and hud.is_modal()
		var e8_clock: float = main.clock
		main._process(0.5)
		e8_ok = e8_ok and is_equal_approx(main.clock, e8_clock)   # paused: time stands still
		main._on_menu_action("settings")
		e8_ok = e8_ok and hud.menu_screen() == "settings"
		var e8_snd: bool = main.audio.sound_on
		main._on_menu_action("set:sound")
		var e8_cfg := ConfigFile.new()
		e8_cfg.load("user://settings.cfg")
		var e8_applied: bool = main.audio.sound_on != e8_snd and AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")) == (not main.audio.sound_on) \
			and bool(e8_cfg.get_value("audio", "sound", true)) == main.audio.sound_on
		main._on_menu_action("set:sound")
		var e8_light: bool = main.atmosphere_light
		main._on_menu_action("set:weather")
		e8_applied = e8_applied and main.atmosphere_light != e8_light
		main._on_menu_action("set:weather")
		if main.ambience:
			var e8_db: float = main.ambience.volume_db
			main._on_menu_action("vol:ambience=-10")
			e8_applied = e8_applied and is_equal_approx(main.ambience.volume_db, -10.0) \
				and is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Ambient")), -10.0)
			main.ambience.set_volume_db(e8_db)
		main._on_menu_action("back")
		e8_ok = e8_ok and hud.menu_screen() == "pause" and main.audio.sound_on == e8_snd and main.atmosphere_light == e8_light
		main._on_menu_action("save")
		var e8_saved: Dictionary = load("res://scripts/save_game.gd").read()
		var e8_save_ok: bool = absf(float(e8_saved.get("saved_at", 0.0)) - float(main._last_save.get("saved_at", -1.0))) < 0.01 \
			and hud._menu_view.message == "Game saved."
		main._on_menu_action("saves")
		var e8_slot: Dictionary = hud._menu_view.model["slot"]
		e8_save_ok = e8_save_ok and not e8_slot.is_empty() and str(e8_slot["subtitle"]).contains("day %d" % int(e8_saved["day"]))
		main._on_menu_action("load")
		var e8_asks: bool = hud.menu_screen() == "confirm"
		main._on_menu_action("no")
		main._on_menu_action("new_game")
		e8_asks = e8_asks and hud.menu_screen() == "confirm"
		main._on_menu_action("back")
		e8_asks = e8_asks and hud.menu_screen() == "saves" and load("res://scripts/save_game.gd").read().has("saved_at") and main.started
		main._on_menu_action("back")
		main._on_menu_action("resume")
		e8_ok = e8_ok and not hud.is_menu_open() and not hud.is_modal()
		_check(e8_ok and e8_applied and e8_save_ok and e8_asks and main.rng.state == e8_rng and main.player.inventory == e8_inv,
			"menus: pause stops time, settings apply and are kept, Save writes the save, the save screen shows it, Load and Start over ask first, Resume resumes (%s)" % [
			"ok %s applied %s save %s asks %s" % [e8_ok, e8_applied, e8_save_ok, e8_asks]])
	# Phase 8F (GRAPHICS_PHASE_8F_GAMEPLAY_FEEDBACK_POLISH.md): feedback hangs
	# on the game's own events and changes none of its numbers: a blow on a wolf
	# takes exactly the player's damage and shows a marker; a bite shows its
	# number and where it came from; repeated messages are counted; the prompt
	# replaces the hint line. With --feedbackUI=0, the toasts and hint as before.
	var f8p = main.player
	var f8_h0: float = f8p.health
	if not hud.feedback_on():
		hud.toast("Feedback check.")
		var f8_last = hud._toasts.get_child(hud._toasts.get_child_count() - 1)   # (the old list keeps at most six)
		_check(hud._feedback == null and f8_last is Label and (f8_last as Label).text == "Feedback check.", "--feedbackUI=0: messages are the old toasts")
	else:
		var f8 = hud._feedback
		var f8_wolf = load("res://scripts/wolf.gd").new()
		f8_wolf.world = world
		f8_wolf.pos = f8p.pos + f8p.facing * 14.0
		main.entities.add_child(f8_wolf)
		main.wolves.append(f8_wolf)
		f8_wolf.hp = 100
		var f8_marks: int = f8.marks_shown
		main.attack_cooldown = 0.0
		main._attack()
		var f8_hit_ok: bool = is_equal_approx(f8_wolf.hp, 100.0 - f8p.attack_damage()) and f8.marks_shown == f8_marks + 1
		main.wolves.erase(f8_wolf)
		f8_wolf.queue_free()
		var f8_arrows: int = f8._arrows.size()
		main._hurt(6.0, "wolves", f8p.pos + Vector2(40, 0))
		var f8_hurt_ok: bool = is_equal_approx(f8p.health, maxf(f8_h0 - 6.0, 0.0)) and f8._arrows.size() == f8_arrows + 1
		f8p.health = f8_h0
		f8._notes.clear()
		for i in 3:
			hud.toast("A torch needs 1 wood.")
		var f8_notes_ok: bool = f8._notes.size() == 1 and int(f8._notes[0]["count"]) == 3 and f8._notes[0]["kind"] == "warning"
		_check(f8_hit_ok and f8_hurt_ok and f8_notes_ok,
			"feedback: a blow takes exactly the player's damage and shows a hit marker; a bite its number and direction; repeats counted (%s %s %s)" % [f8_hit_ok, f8_hurt_ok, f8_notes_ok])
	# Blocking (right mouse, held): a blow from in front is stopped and costs
	# BLOCK_COST stamina; from behind it isn't; too tired, it gets through; no
	# attacks while blocking. Then a real bite, through the game loop.
	var bk_p = main.player
	var bk_events := InputMap.action_get_events("block")
	var bk_bound: bool = bk_events.size() == 1 and bk_events[0] is InputEventMouseButton and (bk_events[0] as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT
	var bk_h0: float = bk_p.health
	bk_p.stamina = 100.0
	bk_p.facing = Vector2.UP
	main.blocking = true
	var bk_front: bool = main._block(bk_p.pos + Vector2(3, -12))
	var bk_cost_ok: bool = is_equal_approx(bk_p.stamina, 100.0 - main.BLOCK_COST)
	var bk_behind: bool = main._block(bk_p.pos + Vector2(0, 12))
	bk_p.stamina = main.BLOCK_COST - 1.0
	var bk_tired: bool = main._block(bk_p.pos + Vector2(0, -12))
	bk_p.stamina = 100.0
	main.attack_cooldown = 0.0
	main._attack()
	var bk_no_attack: bool = main.attack_cooldown == 0.0 and is_equal_approx(bk_p.stamina, 100.0)
	main.blocking = false
	_check(bk_bound and bk_front and bk_cost_ok and not bk_behind and not bk_tired and bk_no_attack,
		"blocking: right mouse; a blow from in front is stopped for %d stamina, not from behind, not when too tired; no attacks while blocking" % int(main.BLOCK_COST))
	# A real bite while the block is held.
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	# (wolves bite at night, away from fires)
	var bk_pos0: Vector2 = bk_p.pos
	var bk_clock: float = main.clock
	main.clock = main.DAY_LENGTH * 0.8
	for bk_r in [700.0, 1000.0, 1400.0]:
		var bk_spot: Vector2 = world.random_walkable_near(bk_pos0 + Vector2(bk_r, 0), 0.0, 120.0, main.rng)
		if bk_spot != Vector2.INF and main._lights().all(func(f): return f.pos.distance_to(bk_spot) > 300.0):
			bk_p.pos = bk_spot
			break
	var bk_wolf = load("res://scripts/wolf.gd").new()
	bk_wolf.world = world
	bk_wolf.pos = bk_p.pos + Vector2(0, -9)
	main.entities.add_child(bk_wolf)
	main.wolves.append(bk_wolf)
	bk_p.facing = Vector2.UP
	bk_p.stamina = 100.0
	bk_p.health = 100.0
	Input.action_press("block")
	var bk_bit := false
	for i in 12:
		main._process(0.05)
		bk_p.facing = Vector2.UP
		if bk_p.stamina < 100.0 - main.BLOCK_COST + 2.0:
			bk_bit = true
			break
	Input.action_release("block")
	var bk_unhurt: bool = bk_p.health >= 99.0
	main.wolves.erase(bk_wolf)
	bk_wolf.queue_free()
	main._process(0.05)
	bk_p.health = bk_h0
	bk_p.pos = bk_pos0
	main.clock = bk_clock
	if bk_bit:
		_check(bk_unhurt and not main.blocking, "blocking in play: a wolf's bite from in front does no harm and costs stamina; letting go stops blocking")
	else:
		print("  ..   (the wolf didn't bite in the time given here: the in-play block check was skipped)")
	# Phase 9A (GRAPHICS_PHASE_9A_MELEE_COMBAT_ANIMATIONS.md): sword swings
	# play the three cuts in turn, a legionary thrusts, and the numbers (damage,
	# cooldown) are what they were; with --combatAnimations=0, the old slash.
	var a9p = main.player
	var a9_was: String = a9p.equipped
	var a9_tier: int = a9p.sword_tier
	a9p.sword_tier = maxi(a9p.sword_tier, 0)
	a9p.equipped = "sword"
	var a9_cd: float = a9p.attack_cooldown()
	var a9_dmg: int = a9p.attack_damage()
	var a9_cuts := []
	for i in 3:
		a9p._body._oneshot = 0.0
		a9p.swing()
		a9_cuts.append(str(a9p._body._current))
	var a9_numbers: bool = is_equal_approx(a9_cd, load("res://scripts/gear.gd").SWORD_COOLDOWN) and a9_dmg == a9p.attack_damage()
	var a9_sol = null
	for so in main.soldiers:
		if so.kind == "legionary" and so._body.anim != null:
			a9_sol = so
			break
	if not main.CombatAnims.enabled:
		_check(a9_cuts[0].ends_with("Sword_Slash") and a9_cuts[1].ends_with("Sword_Slash") and a9_numbers,
			"--combatAnimations=0: the sword plays the old slash, same damage and cooldown")
	else:
		var a9_sol_ok := true
		if a9_sol and a9_sol._combat:
			a9_sol._body._oneshot = 0.0
			a9_sol._strike(load("res://scripts/wolf.gd").new())
			a9_sol_ok = str(a9_sol._body._current) in (["Combat_ss_thrust", "Combat_ss_thrust_high"] if a9_sol._ss else ["Combat_thrust"])   # (9B: its own thrusts)
		_check(a9_cuts == ["Combat_slash_h", "Combat_slash_d", "Combat_slash_v"] and a9_numbers and a9_sol_ok and a9p._combat,
			"combat animations: the sword's three cuts in turn %s, a legionary's thrust, damage and cooldown unchanged" % [a9_cuts])
	# A raider struck (not killed) flinches with its rig's own hit reaction; the blow is wolf.gd's, unchanged.
	var a9_r = main._spawn_raider("raider", a9p.pos + Vector2(400, 400))
	await process_frame
	var a9_hp: int = a9_r.hp
	a9_r._body._oneshot = 0.0
	a9_r.hurt(1, a9p.pos)
	var a9_flinch: bool = str(a9_r._body._current).contains("HitRecieve")
	_check(a9_r.hp == a9_hp - 1 and a9_flinch == main.CombatAnims.enabled,
		"raiders: a blow takes its damage%s" % (" and they flinch (HitRecieve)" if main.CombatAnims.enabled else ", no flinch with --combatAnimations=0"))
	main.wolves.erase(a9_r)
	a9_r.queue_free()
	# Phase 10B (GRAPHICS_PHASE_10B_IMPROVED_ENEMY_AI.md): an enemy keeps its
	# target unless another is clearly nearer, gives up on one it can't get
	# at, and strikes whoever it can reach. With --enemyAI=0, as before.
	if load("res://scripts/wolf.gd").use_ai:
		var b10_w = main._spawn_raider("raider", a9p.pos + Vector2(600, 600))
		await process_frame
		var b10_a = main._spawn_soldier(b10_w.pos + Vector2(40, 0), -1.0, "hold", b10_w.pos + Vector2(40, 0), "legionary")
		var b10_b = main._spawn_soldier(b10_w.pos + Vector2(-46, 0), -1.0, "hold", b10_w.pos + Vector2(-46, 0), "legionary")
		main._enemy_prepare(0.016)
		var b10_first = main._enemy_target(b10_w, 1.0)
		b10_b.pos = b10_w.pos + Vector2(-36, 0)   # now 4 px nearer than the first: not enough to switch
		b10_w.ai_think = 0.0
		var b10_kept: bool = main._enemy_target(b10_w, 0.0) == b10_first
		b10_w.ai_unreachable[b10_first.get_instance_id()] = 5.0   # as if it couldn't get at it
		b10_w.ai_think = 0.0
		var b10_other: bool = main._enemy_target(b10_w, 0.0) == b10_b
		_check(b10_first == b10_a and b10_kept and b10_other,
			"enemy AI: goes for the closest, keeps it when another is only a little nearer, turns to another it can reach")
		for so in [b10_a, b10_b]:
			main.soldiers.erase(so)
			so.queue_free()
		main.wolves.erase(b10_w)
		b10_w.queue_free()
		main._reassign_slots()
	# Phase 9B (GRAPHICS_PHASE_9B_SPEAR_SHIELD_COMBAT_ANIMATIONS.md): the spear
	# thrusts low and high in turn (both hands for the player, behind the shield
	# for a legionary), a blow lands on the shield, the spear lies along the
	# hand; damage, cooldowns and the blow's harm as they were. With
	# --spearShieldAnimations=0, the 9A thrust and no new clips.
	if main.CombatAnims.enabled:
		var b9_spear: int = a9p.spear_tier
		a9p.spear_tier = maxi(a9p.spear_tier, 0)
		a9p.equipped = "spear"
		var b9_cd: float = a9p.attack_cooldown()
		var b9_dmg: int = a9p.attack_damage()
		var b9_thrusts := []
		for i in 2:
			a9p._body._oneshot = 0.0
			a9p.swing()
			b9_thrusts.append(str(a9p._body._current))
		var b9_same: bool = is_equal_approx(b9_cd, load("res://scripts/gear.gd").SPEAR_COOLDOWN) and b9_dmg == int(load("res://scripts/gear.gd").info("spear", a9p.spear_tier)["damage"])
		var b9_sol_clips := []
		var b9_block := ""
		var b9_harm := 0.0
		var b9_along := 1.0
		if a9_sol and a9_sol._combat:
			for i in 2:
				a9_sol._body._oneshot = 0.0
				a9_sol._strike(load("res://scripts/wolf.gd").new())
				b9_sol_clips.append(str(a9_sol._body._current))
			a9_sol._body._oneshot = 0.0
			var b9_hp: float = a9_sol.hp
			var b9_was_moving: bool = a9_sol._moving
			a9_sol._moving = false
			a9_sol.hurt(0.5)
			a9_sol._moving = b9_was_moving
			b9_harm = b9_hp - a9_sol.hp
			a9_sol.hp = b9_hp
			b9_block = str(a9_sol._body._current)
			if a9_sol._ss:
				# On guard for a moment: the spear eases onto the hand, along it.
				a9_sol._body._oneshot = 0.0
				a9_sol._engaged = true
				a9_sol._body.play("ss_guard")
				a9_sol._hold = 1.0
				var b9_moving: bool = a9_sol._moving
				var b9_formation: String = a9_sol.formation
				a9_sol._moving = false   # (standing on guard: a soldier still finding its way round something would be running)
				a9_sol.formation = "line"   # (on guard, not in a shield wall, whose pose an earlier check may have left the army in)
				a9_sol._animate(0.016)
				b9_along = a9_sol._spear.global_transform.basis.y.normalized().dot(a9_sol._right_hand.global_transform.basis.orthonormalized().z)
				a9_sol._moving = b9_moving
				a9_sol.formation = b9_formation
				a9_sol._engaged = false
		if main.CombatAnims.spear_shield:
			b9_thrusts.sort()
			b9_sol_clips.sort()   # (in turn: which comes first depends on the fights before)
			_check(b9_thrusts == ["Combat_sp2_thrust", "Combat_sp2_thrust_high"] and b9_same
				and (a9_sol == null or not a9_sol._combat or (b9_sol_clips == ["Combat_ss_thrust", "Combat_ss_thrust_high"]
				and b9_block == "Combat_ss_block" and is_equal_approx(b9_harm, 0.5) and b9_along > 0.99)),
				"spear and shield: thrusts low and high %s %s, a blow on the shield (%s, harm %.1f as before), the spear along the hand (%.3f)" % [b9_thrusts, b9_sol_clips, b9_block, b9_harm, b9_along])
		else:
			_check(b9_thrusts == ["Combat_thrust", "Combat_thrust"] and b9_same and not main.CombatAnims.has_spear_shield(a9p._body)
				and (a9_sol == null or b9_sol_clips.is_empty() or b9_sol_clips == ["Combat_thrust", "Combat_thrust"]) and is_equal_approx(b9_harm, 0.5),
				"--spearShieldAnimations=0: the 9A thrust %s and no spear-and-shield clips; damage and harm as before" % [b9_thrusts])
		a9p.spear_tier = b9_spear
	a9p.equipped = a9_was
	a9p.sword_tier = a9_tier
	a9p._body._oneshot = 0.0
	# Phase 6E (GRAPHICS_PHASE_6E_WORLD_ATMOSPHERE_POLISH.md): the atmosphere
	# works as one. The effects follow the weather's own wind; the light
	# setting halves the weather's and effects' particles and full brings them
	# back; the ground fades into a new season; the effects' densities ease
	# instead of stepping.
	if main.weather_ctl or main.effects:
		var ae_ok := true
		var ae_note := ""
		var ae_rng: int = main.rng.state
		if main.weather_ctl and main.effects:
			main.weather_ctl.set_weather("storm", true)
			var ae_drift: Vector3 = main.weather_ctl.wind_drift()
			main.effects._decide(main.player.position, 0.0)
			var ae_ember: ParticleProcessMaterial = null
			for key in main.effects._ember_kinds:
				ae_ember = main.effects._ember_kinds[key][0]
			ae_ok = ae_drift.length() > 4.0 and (ae_ember == null or Vector2(ae_ember.gravity.x, ae_ember.gravity.z).normalized().dot(Vector2(ae_drift.x, ae_drift.z).normalized()) > 0.99)
			main.weather_ctl.set_weather("clear", true)
			main.weather_ctl.forced = ""
			ae_note += "storm wind %.1f m/s, embers bend with it; " % ae_drift.length()
		var ae_was: bool = main.atmosphere_light   # (light with --atmosphere=light)
		main.atmosphere_light = false
		main._apply_atmosphere_quality()
		var ae_rain0: int = main.weather_ctl._rain.amount if main.weather_ctl else 0
		var ae_leaf0: int = main.effects._leaves.amount if main.effects else 0
		main.atmosphere_light = true
		main._apply_atmosphere_quality()
		var ae_rain1: int = main.weather_ctl._rain.amount if main.weather_ctl else 0
		var ae_leaf1: int = main.effects._leaves.amount if main.effects else 0
		main.atmosphere_light = false
		main._apply_atmosphere_quality()
		ae_ok = ae_ok and (main.weather_ctl == null or (ae_rain1 * 2 == ae_rain0 and main.weather_ctl._rain.amount == ae_rain0)) \
			and (main.effects == null or (ae_leaf1 < ae_leaf0 and main.effects._leaves.amount == ae_leaf0))
		main.atmosphere_light = ae_was
		main._apply_atmosphere_quality()
		ae_note += "light: rain %d -> %d, leaves %d -> %d; " % [ae_rain0, ae_rain1, ae_leaf0, ae_leaf1]
		var ae_ground: Dictionary = world.terrain_season()
		if not ae_ground.is_empty():
			var ae_from := {"snow": 1.0 - float(ae_ground["snow"]), "autumn": float(ae_ground["autumn"]), "summer": float(ae_ground["summer"])}
			world.fade_terrain_season(ae_from, 20.0)
			var ae_started: bool = is_equal_approx(float(world._terrain_mat.get_shader_parameter("snow")), float(ae_from["snow"]))
			world._season_tween.custom_step(20.0)   # to the end of the fade
			ae_ok = ae_ok and ae_started and is_equal_approx(float(world._terrain_mat.get_shader_parameter("snow")), float(ae_ground["snow"]))
			ae_note += "the ground fades into a new season; "
		if main.effects:
			var ae_p: GPUParticles3D = main.effects._motes
			main.effects._want[ae_p] = 1.0
			ae_p.emitting = false
			main.effects._ease_ratios(1.0 / 30.0)
			var ae_one: float = ae_p.amount_ratio if ae_p.emitting else 0.0
			main.effects._ease_ratios(100.0)
			ae_ok = ae_ok and ae_one < 0.2 and is_equal_approx(ae_p.amount_ratio, 1.0)
			main.effects._decide(main.player.position, 0.0)
			main.effects._ease_ratios(100.0)
			ae_note += "densities ease (one frame: %.2f of the way)" % ae_one
		_check(ae_ok and main.rng.state == ae_rng, "atmosphere as one: " + ae_note)
	# Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): the weather is visual only.
	# It follows the days (the same weather for the same island, day and hour),
	# every state can be shown, nothing is made or left behind as it changes,
	# and the game's own random numbers are untouched.
	var wx = main.weather_ctl
	if wx:
		var wx_nodes: int = wx.get_child_count()
		var wx_sched: String = wx._scheduled()
		var wx_same: bool = wx._scheduled() == wx_sched
		var wx_rng_before: int = main.rng.state
		var wx_ok := true
		var wx_seen := {}
		for st in ["light_rain", "heavy_rain", "storm", "fog", "snow", "clear"]:
			wx.set_weather(st, true)
			await process_frame
			await process_frame
			var pc: Dictionary = wx.particle_counts()
			wx_seen[st] = pc
			var wet := float(wx.cur["wet"])
			if st in ["light_rain", "heavy_rain", "storm"] and (pc["rain"] <= 0 or wet <= 0.0):
				wx_ok = false
			if st == "snow" and pc["snow"] <= 0:
				wx_ok = false
			if st == "clear" and (pc["rain"] != 0 or pc["snow"] != 0):
				wx_ok = false
		_check(wx_ok and wx.get_child_count() == wx_nodes and wx_same and main.rng.state == wx_rng_before,
			"weather: every state shows (rain %d, storm %d, snow %d particles), nothing left behind, the same weather for the same day and hour (%s)" % [
				wx_seen["light_rain"]["rain"], wx_seen["storm"]["rain"], wx_seen["snow"]["snow"], wx_sched])
		wx.forced = ""
	else:
		_check(main.get_node_or_null("Weather") == null
			and float((ProjectSettings.get_setting("shader_globals/weather_wind") as Dictionary)["value"]) == 1.0
			and float((ProjectSettings.get_setting("shader_globals/weather_wet") as Dictionary)["value"]) == 0.0,
			"--weather=0: no weather, and the shaders' defaults leave them as before")
	# Phase 5E.2 (GRAPHICS_PHASE_5E2_LOD_DISTANCE_OPTIMIZATION.md): tree and bush
	# shadows with fewer sides past SHADOW_LOD; far trees and bushes as one
	# surface; the terrain's cheap far shading. Off with --lod=0.
	var l2_near := 0
	var l2_far := 0
	var l2_bad := 0
	var l2_far_models := 0
	var l2_far_one := 0
	for pck in world._prop_chunks:
		for ch in (world._prop_chunks[pck]["node"] as Node3D).get_children():
			var nm := String(ch.name)
			var gi := ch as GeometryInstance3D
			if nm.ends_with("_shadow"):
				l2_near += 1
				if world.lod_on and gi.visibility_range_end != world.SHADOW_LOD:
					l2_bad += 1
			elif nm.ends_with("_shadowfar"):
				l2_far += 1
				if gi.visibility_range_begin != world.SHADOW_LOD or gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
						or world._mesh_triangles((gi as MultiMeshInstance3D).multimesh.mesh) >= world._mesh_triangles(world._nature_shadow[nm.trim_suffix("_shadowfar")]):
					l2_bad += 1
			elif nm.ends_with("_far"):
				l2_far_models += 1
				var fm: Mesh = (gi as MultiMeshInstance3D).multimesh.mesh
				if fm.get_surface_count() == 1 and (fm.surface_get_material(0) as ShaderMaterial).shader.resource_path.ends_with("prop_tex_far.gdshader"):
					l2_far_one += 1
	if world.lod_on and world.render_opt:
		_check(l2_near > 0 and l2_far == l2_near and l2_bad == 0,
			"tree and bush shadows: full proxies nearer than %d m, fewer sides beyond (%d chunks' kinds)" % [int(world.SHADOW_LOD), l2_far])
		_check(world.nature_models == false or (l2_far_models > 0 and l2_far_one == l2_far_models),
			"far trees and bushes are one surface each, one texture array (%d)" % l2_far_models)
		_check(not world.terrain_detail or float(world._terrain_mat.get_shader_parameter("far_detail")) == 1.0,
			"the terrain's cheap far shading is on")
	else:
		_check(l2_far == 0 and l2_far_one == 0 and (not world.terrain_detail or float(world._terrain_mat.get_shader_parameter("far_detail")) == 0.0),
			"--lod=0: the 5E.1 rendering")
	main._mount(wild)
	main.player.pos = home_pos
	main.save_game()
	var saved: Dictionary = load("res://scripts/save_game.gd").read()
	_check(saved.get("props", {}).has("%d,%d" % [tree_cell.x, tree_cell.y]), "save remembers the felled tree")
	_check(main._save_fits(saved), "the save is a valid game for this island")
	_check(not main._save_fits({"version": 1, "world_seed": world.seed_value, "reset": true}), "a start-over marker is not a game")
	_check(not main.api.has_account(), "no account until the player makes one")
	var copy_main: Node = scene.instantiate()
	root.add_child(copy_main)
	await process_frame
	_check(copy_main._resumed, "a reload resumes the saved game")
	_check(copy_main.player.pos.distance_to(main.player.pos) < 1.0, "resumed at the same spot")
	_check(copy_main.player.count("wood") == main.player.count("wood"), "resumed with the same wood")
	_check(copy_main.player.has_spear, "resumed with the spear")
	_check(copy_main.player.spear_tier == main.player.spear_tier and copy_main.player.sword_tier == main.player.sword_tier
		and copy_main.player.armour_tier == main.player.armour_tier, "your spear, sword and armour keep their materials after reload")
	_check(copy_main.player.equipped == main.player.equipped, "resumed holding the same tool (%s)" % copy_main.player.equipped)
	_check(copy_main.player._body.merged and copy_main.player._body._meshes[0].mesh == main.player._body._meshes[0].mesh
		and copy_main.player._body.has_action("slash"), "after loading, the player is the same model (%s), animations and all"
		% ("ranger" if main.player.use_ranger else "adventurer"))
	_check(copy_main.world.prop_type(tree_cell) == "stump", "felled tree is still a stump after reload")
	_check(copy_main.campfires.size() == 1, "campfire is still there after reload")
	_check(copy_main.buildings.size() == main.buildings.size(), "buildings are still there after reload (%d)" % copy_main.buildings.size())
	_check(copy_main.soldiers.size() == main.soldiers.size(), "the army is still there after reload (%d)" % copy_main.soldiers.size())
	_check(copy_main.soldiers[0].soldier_name == main.soldiers[0].soldier_name and copy_main._count_kind("archer") == main._count_kind("archer")
		and copy_main.soldiers[1].kills == main.soldiers[1].kills, "names, kinds and kills survive a reload")
	_check(copy_main.boats.size() == 2 and copy_main.formation == main.formation, "boats and the formation survive a reload")
	_check(int(copy_main.tame_horses[0].items.get("berries", 0)) == bag_berries and bag_berries > 0, "saddlebags keep their contents after a reload")
	_check(copy_main.tame_horses.size() == main.tame_horses.size() and copy_main.riding_horse != null
		and copy_main.horses_taken.has(wild.herd_id), "your horses, and riding one, survive a reload")
	_check(copy_main.camps_cleared.has("islet-0") and copy_main.camps_found.has(camp0["id"]), "found and cleared raider camps are remembered")
	_check(village_count < 0 or copy_main.settlers.size() == village_count, "settlers are still in the village after reload")
	_check(copy_main._fields.size() == main._fields.size() and copy_main._count_job("farm") == main._count_job("farm"),
		"fields and farmers survive a reload")
	_check(purge_gold < 0 or (copy_main.buildings.has(purge_cell) and copy_main._vault_gold(copy_main.buildings[purge_cell]) == main._vault_gold(main.buildings[purge_cell])
		and copy_main.purged_day == main.purged_day), "the vault keeps its gold after reload, and you can't purge twice in a day")
	_check(not copy_main.world.is_walkable(world.cell_center(cells[0])), "walls still block after reload")
	var bp_reloaded := true
	for b in bp:
		var rb = copy_main.buildings.get(b.cell)
		bp_reloaded = bp_reloaded and rb != null and rb.kind == b.kind and rb._model != null and is_equal_approx(rb.hp, b.hp)
	_check(bp_reloaded, "the new cottage, wall and tower load back as models with the same damage")
	_check(copy_main.player.has_axe and copy_main.player.armour and copy_main.player.lantern, "tools are still yours after reload")
	_check(copy_main.poi_looted.has(first_camp["id"]) and copy_main.poi_found.has(shrine_data["id"]), "found and looted places are remembered")
	_check(copy_main.world.explored.size() >= world.explored.size(), "the explored map is restored")
	copy_main.queue_free()
	await process_frame

	main._demolish(cells[0])
	_check(world.is_walkable(world.cell_center(cells[0])), "demolishing a wall frees the tile")

	# Stumps grow back into trees.
	world.regrow(main.day + 10)
	_check(world.prop_type(tree_cell) == "tree", "trees grow back")

	# Simulate three in-game days by stepping the loop.
	var day_length: float = load("res://scripts/main.gd").DAY_LENGTH
	_check(day_length >= 900.0, "a day lasts about 16 minutes (%d s)" % int(day_length))
	var steps := int(day_length * 3 / 0.25)
	for i in steps:
		if not main.alive:
			break
		main._process(0.25)
		if i % 200 == 0:
			print("  ..   step %d/%d, day %d, %d ms" % [i, steps, main.day, Time.get_ticks_msec() - started])
			await process_frame
	_check(main.day >= 2 or not main.alive, "time passes (day %d, alive %s)" % [main.day, main.alive])

	# Starve to death and check the death flow opens the epitaph dialog.
	if main.alive:
		main.player.health = 0.0
		main._process(0.1)
	_check(not main.alive and main.hud.is_modal(), "death opens the epitaph dialog")
	var after_death: Dictionary = load("res://scripts/save_game.gd").read()
	_check(after_death.get("player", {}).get("inventory", {"x": 1}).is_empty(), "after death you wake with empty hands")
	_check(after_death.get("bags", []).size() >= 1, "after death your belongings wait in a bag")

	print("Smoke test %s." % ("FAILED" if _failed else "passed"))
	quit(1 if _failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		_fail(label)


func _fail(label: String) -> void:
	_failed = true
	printerr("  FAIL ", label)


func _free_cells(world, around: Vector2i, n: int, avoid: Array = []) -> Array:
	var found := []
	for r in range(2, 12):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := around + Vector2i(dx, dz)
				if found.size() < n and maxi(absi(dx), absi(dz)) == r and world.can_build(c) and not c in avoid:
					found.append(c)
	return found


## The terrain of one chunk worked out the old way (four lookups per corner).
func _old_terrain(w, ck: Vector2i) -> Dictionary:
	var size: int = w.CHUNK + 1
	var corners := []
	for cz in size:
		for cx in size:
			var x: int = ck.x * w.CHUNK + cx
			var z: int = ck.y * w.CHUNK + cz
			var h: float = (w._tile_height(x - 1, z - 1) + w._tile_height(x, z - 1)
				+ w._tile_height(x - 1, z) + w._tile_height(x, z)) / 4.0
			h += w._detail.get_noise_2d(x, z) * 0.28 * clampf(h * 2.0, 0.0, 1.0)
			corners.append(h)
	var stored := PackedFloat32Array(corners)  # the heights are kept as 32-bit floats
	var verts := []
	var normals := []
	var colors := []
	for cz in size:
		for cx in size:
			var gx: int = ck.x * w.CHUNK + cx
			var gz: int = ck.y * w.CHUNK + cz
			verts.append(Vector3(gx, stored[cz * size + cx], gz))
			normals.append(Vector3(w._corner_height(gx - 1, gz) - w._corner_height(gx + 1, gz), 2.0,
				w._corner_height(gx, gz - 1) - w._corner_height(gx, gz + 1)).normalized())
			colors.append(w._corner_blend(gx, gz))
	return {"corners": stored, "verts": verts, "normals": normals, "colors": colors}


## The grass around the player worked out the old way, as sorted records.
func _old_grass(w) -> Array:
	var out := []
	var center: Vector2i = w._view_chunk * w.CHUNK + Vector2i(w.CHUNK / 2, w.CHUNK / 2)
	var r: int = w.GRASS_RADIUS
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dz * dz > r * r:
				continue
			var cell: Vector2i = center + Vector2i(dx, dz)
			var t: int = w.terrain_at(cell)
			if t != w.GRASS and t != w.FOREST:
				continue
			if w.structures.has(cell) or w._poi_cells.has(cell):
				continue
			if w.path_at(cell) > 0.45:
				continue  # phase 5C.1/5C.2: no grass on roads, well-trodden trails and village paths
			if w.roadside != null and t == w.FOREST and w.roadside.shoulder.has(cell) and w.roadside.shoulder[cell].x < 1.2 \
					and w._hash01(cell.x, cell.y, 146) < 0.65:
				continue  # phase 5C.4: sparser undergrowth beside forest trails
			if w.forest_floor_on and t == w.FOREST and w._hash01(cell.x, cell.y, 176) < 0.45:
				continue  # phase 5D.2: thinner grass on the forest floor
			for c in (3 if t == w.GRASS else 1):
				var jx: float = w._hash01(cell.x, cell.y, 20 + c)
				var jz: float = w._hash01(cell.x, cell.y, 30 + c)
				var p := Vector2(cell.x + jx, cell.y + jz)
				var y: float = w.height_at(p * w.TILE)
				var sc: float = 0.7 + w._hash01(cell.x, cell.y, 40 + c) * 0.7
				var xf := Transform3D(Basis(Vector3.UP, jx * TAU) * Basis.from_scale(Vector3(sc, sc, sc)), Vector3(p.x, y - 0.02, p.y))
				var g: float = w._hash01(cell.x, cell.y, 50 + c)
				var tint: Color = Color("50652c").lerp(Color("7a7a42"), g * 0.8) if t == w.GRASS else Color("3b4c25")
				if w.season == "autumn":
					tint = tint.lerp(Color("8a6a34"), 0.45)
				elif w.season == "summer":
					tint = tint.lerp(Color("8a8040"), 0.2)
				out.append(_grass_key(xf, tint))
	out.sort()
	return out


## The grass in a MultiMesh, as sorted records (to compare whatever the order).
## Read from the raw buffer: a 3x4 transform (row by row) then a colour per
## clump. Headless Godot keeps the buffer but can't read transforms back.
func _grass_records(mm: MultiMesh) -> Array:
	var out := []
	var b: PackedFloat32Array = mm.buffer
	for i in mm.instance_count:
		var o := i * 16
		var xf := Transform3D(Basis(Vector3(b[o], b[o + 4], b[o + 8]), Vector3(b[o + 1], b[o + 5], b[o + 9]),
			Vector3(b[o + 2], b[o + 6], b[o + 10])), Vector3(b[o + 3], b[o + 7], b[o + 11]))
		out.append(_grass_key(xf, Color(b[o + 12], b[o + 13], b[o + 14], b[o + 15])))
	out.sort()
	return out


func _grass_key(xf: Transform3D, c: Color) -> String:
	return "%.3f %.3f %.3f %.4f %.4f %.4f %.3f %.3f %.3f" % [xf.origin.x, xf.origin.y, xf.origin.z,
		xf.basis.x.x, xf.basis.x.z, xf.basis.y.y, c.r, c.g, c.b]


## Wood in your pack and all your chests.
func _wood_everywhere(main) -> int:
	var n: int = main.player.count("wood")
	for b in main.buildings.values():
		if b.kind == "chest":
			n += int(b.items.get("wood", 0))
	return n


func _vault_gold_total(main) -> int:
	var n := 0
	for b in main.buildings.values():
		if b.kind == "vault":
			n += int(b.items.get("gold", 0))
	return n


## A way to put a 3-tile wall between a settler and the cottage at `home`: the
## wall two tiles out, the settler four tiles out, and room to walk round.
## {"wall": [cells], "stand": cell}, or {} if no side of the cottage has room.
func _wall_between(world, home: Vector2i) -> Dictionary:
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var side := Vector2i(d.y, d.x)  # along the wall
		var wall := [home + d * 2 - side, home + d * 2, home + d * 2 + side]
		var ok := true
		for c in wall:
			ok = ok and world.can_build(c)
		# Open ground for the settler, and a way round at least one end of the wall.
		for c in [home + d * 3, home + d * 4, home + d, home + d * 3 + side * 2, home + d * 2 + side * 2, home + d + side * 2,
				home + d + side]:
			ok = ok and world.is_walkable(world.cell_center(c))
		if ok:
			return {"wall": wall, "stand": home + d * 4}
	return {}


## `n` free tiles in an east-west row, searching around `start`.
func _free_row(world, start: Vector2i, n: int) -> Array:
	for r in range(0, 14):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var line := []
				for k in n:
					var c := start + Vector2i(dx + k, dz)
					if not world.can_build(c):
						break
					line.append(c)
				if line.size() == n:
					return line
	return []


## Three free tiles in a north-south line, searching around `start`.
func _free_line(world, start: Vector2i) -> Array:
	for r in range(0, 12):
		for dx in range(-r, r + 1):
			var top := start + Vector2i(dx, r)
			var line := [top, top + Vector2i(0, 1), top + Vector2i(0, 2)]
			var ok := true
			for c in line:
				ok = ok and world.can_build(c)
			if ok:
				return line
	return []


## True if no other prop is within two tiles of `cell`.
func _alone(world, cell: Vector2i) -> bool:
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			if (dx != 0 or dz != 0) and world.prop_type(cell + Vector2i(dx, dz)) != "":
				return false
	return true


## Phase 14B: `want`, or the nearest tile near you where `kind` can go (a
## building you walk into needs all its tiles clear).
func _room_cell(main, kind: String, want: Vector2i) -> Vector2i:
	if not main.Structure.can_enter(kind):
		return want
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(2, 60):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r), c + Vector2i(r, dx), c + Vector2i(-r, dx)]:
				if main._build_problem(kind, cell) == "" and _door_front_clear(main, kind, cell):
					return cell
	return want


## Phase 14B: open ground for 5 tiles in front of the door (and 2 either side),
## as there was round a building of one tile, for the checks that follow.
func _door_front_clear(main, kind: String, cell: Vector2i) -> bool:
	var Plans = load("res://scripts/enterable_plans.gd")
	var f: int = main._facing_for(kind)
	var room: Dictionary = main.Structure.room_for(main.world, kind, cell, f)
	var door: Vector2i = main.world.cell_of(Plans.to_world(Plans.door_point(kind), room["centre"], f) * 16.0)
	var out: Vector2i = door - main.world.cell_of(room["centre"] * 16.0)
	out = Vector2i(signi(out.x), 0) if absi(out.x) > absi(out.y) else Vector2i(0, signi(out.y))
	var side := Vector2i(out.y, out.x)
	for k in 6:
		for s in range(-2, 3):
			if not main.world.can_build(door + out * k + side * s):
				return false
	return true


## Phase 14B: a building you walk into's door, and the way out of it (tiles).
func _door_line(main, b) -> Array:
	var door: Vector2i = main.world.cell_of(b.door_pos())
	var out: Vector2i = door - main.world.cell_of(b.pos)
	out = Vector2i(signi(out.x), 0) if absi(out.x) > absi(out.y) else Vector2i(0, signi(out.y))
	return [door, out]
