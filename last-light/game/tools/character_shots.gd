## Phase 8C (GRAPHICS_PHASE_8C_CHARACTER_PROGRESSION_INTERFACE.md): the
## character screen at every size the phase checks, in three situations:
## early (bare hands, no armour), mid-game (a flint spear, hide armour, a torch)
## and late (a gilded sword, gilded armour, a lantern, an army with veterans).
## With --characterUI=0 it shows the game as it was: K opens nothing.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/character_shots.gd [-- --characterUI=0]
## Images go to $SHOT_DIR (default: user://character_shots) as <situation>_<w>x<h>.png.
## Prints CHAR_LAYOUT (on screen, the model not cut off), CHAR_PREVIEW (the
## preview wears what the player wears; the player is untouched), CHAR_PERF.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const SIZES := [Vector2i(1920, 1080), Vector2i(1600, 900), Vector2i(1366, 768), Vector2i(1280, 720),
	Vector2i(1024, 768), Vector2i(1440, 900), Vector2i(1680, 1050)]

var main: Node
var bench
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("character_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	main.rng.seed = 20261124
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	var sizes: Array = SIZES
	var only := ""
	var measure_only := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sizes="):
			sizes = Array(a.trim_prefix("--sizes=").split(",")).map(func(t): return Vector2i(int(t.split("x")[0]), int(t.split("x")[1])))
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
		if a == "--measure-only":
			measure_only = true
	if measure_only:
		sizes = []
	for sz in sizes:
		root.get_window().size = sz
		for i in 4:
			await process_frame
		for sc in ["early", "mid", "late"]:
			if only != "" and not sc in only.split(","):
				continue
			await _set_scene(sc)
			_press_k()
			for i in 8:
				main.clock = main.DAY_LENGTH * 0.3
				await process_frame
			await RenderingServer.frame_post_draw
			var name := "%s_%dx%d" % [sc, sz.x, sz.y]
			root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
			_check_layout(name)
			main.hud.close_character()
	if not main.hud.character_classic:
		await _preview_checks()
		await _measure()
	print("CHAR_DONE")
	quit(0)


## Opens the character screen as the K key does.
func _press_k() -> void:
	var e := InputEventAction.new()
	e.action = "character"
	e.pressed = true
	Input.parse_input_event(e)
	main._unhandled_input(e)


func _set_scene(sc: String) -> void:
	var p = main.player
	for k in p.inventory:
		p.inventory[k] = 0
	p.spear_tier = -1
	p.sword_tier = -1
	p.armour_tier = -1
	p.has_axe = false
	p.has_pickaxe = false
	p.lantern = false
	p.torch_time = 0.0
	p.equipped = "hands"
	p.health = 100.0
	p.stamina = p.MAX_STAMINA
	p.hunger = 82.0
	p.warmth = 90.0
	p.sanity = 95.0
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()
	match sc:
		"mid":
			p.spear_tier = 1
			p.has_axe = true
			p.armour_tier = 0
			p.armour_on = true
			p.torch_time = 96.0
			p.equipped = "spear"
			p.health = 64.0
			p.stamina = 41.0
			p.hunger = 38.0
		"late":
			p.spear_tier = 4
			p.sword_tier = 2
			p.armour_tier = 3
			p.armour_on = true
			p.has_axe = true
			p.has_pickaxe = true
			p.lantern = true
			p.lantern_on = true
			p.equipped = "sword"
			bench._recruit(12)
			for i in main.soldiers.size():
				main.soldiers[i].kills = [0, 0, 1, 3, 3, 4, 8, 9, 15, 0, 2, 5][i % 12]
	for i in 3:
		await process_frame


func _check_layout(name: String) -> void:
	var hud = main.hud
	var vp: Rect2 = hud._root.get_viewport_rect()
	if hud._char_view == null or not hud.is_character_open():
		print("CHAR_LAYOUT ", name, " viewport ", vp.size, " no character screen (K opens nothing)")
		return
	var r: Rect2 = hud._char_view.get_global_rect()
	print("CHAR_LAYOUT ", name, " viewport ", vp.size, " panel ", r, " on_screen ", vp.encloses(r), " model_in_frame ", _model_in_frame())


## Is the whole model inside the preview's picture? Every bone of its
## skeleton (a skinned mesh's box is larger than its pose), a hand's width
## around each, and the tool in hand, projected by the preview's camera.
func _model_in_frame() -> bool:
	var pv = main.hud._char_view.preview
	if pv == null:
		return false
	var cam: Camera3D = pv.get_camera_3d()
	var rect := Rect2(Vector2.ZERO, Vector2(pv.size))
	var sk: Skeleton3D = pv._body.skeleton
	var pts := []
	for b in sk.get_bone_count():
		var at: Vector3 = sk.global_transform * sk.get_bone_global_pose(b).origin
		for d in [Vector3(0.08, 0, 0), Vector3(-0.08, 0, 0), Vector3(0, 0.12, 0), Vector3(0, -0.05, 0)]:
			pts.append(at + d)
	if pv._held:
		for mi in pv._held.find_children("*", "MeshInstance3D", true, false):
			var bb: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			for i in 8:
				pts.append(bb.get_endpoint(i))
	for pt in pts:
		if not rect.has_point(cam.unproject_position(pt)):
			return false
	return true


## The preview wears what the player wears, and opening and closing the
## screen leaves the real player exactly as it was.
func _preview_checks() -> void:
	await _set_scene("late")
	var p = main.player
	var before := {"equipped": p.equipped, "pos": p.pos, "xform": p.global_transform, "health": p.health,
		"armour_on": p.armour_on, "inventory": p.inventory.duplicate(), "children": p.get_child_count(),
		"look": float(p._look_mesh.get_instance_shader_parameter("armour_on")) if p._look_mesh else -1.0}
	_press_k()
	await process_frame
	await process_frame
	var pv = main.hud._char_view.preview
	var held_kind: String = pv._held_kind
	var held_mesh: Mesh = null
	if pv._held and pv._held.get_child_count() > 0 and pv._held.get_child(0) is MeshInstance3D:
		held_mesh = (pv._held.get_child(0) as MeshInstance3D).mesh
	var want_mesh: Mesh = load(p.SWORD_MODELS[p.sword_tier])
	var preview_armour: float = float(pv._body._meshes[0].get_instance_shader_parameter("armour_on")) if p._look_mesh else -1.0
	var stats_ok: bool = main.hud._char_view.model["stats"][0]["value"] == "%d damage" % p.attack_damage() \
		and main.hud._char_view.model["vitals"][0]["value"] == p.health
	var renders0: int = pv.renders
	if OS.get_environment("PREVIEW_DUMP") != "":
		await RenderingServer.frame_post_draw
		var img: Image = pv.get_texture().get_image()
		if img:
			img.save_png(OS.get_environment("PREVIEW_DUMP"))
		print("CHAR_DUMP ", img.get_size() if img else "none", " cam ", pv.get_camera_3d(), " world ", pv.world_3d, " own ", pv.own_world_3d)
	for i in 20:
		await process_frame
	var renders: int = pv.renders - renders0
	var weak: WeakRef = weakref(pv)
	main.hud.close_character()
	await process_frame
	await process_frame
	var after := {"equipped": p.equipped, "pos": p.pos, "xform": p.global_transform, "health": p.health,
		"armour_on": p.armour_on, "inventory": p.inventory.duplicate(), "children": p.get_child_count(),
		"look": float(p._look_mesh.get_instance_shader_parameter("armour_on")) if p._look_mesh else -1.0}
	print("CHAR_PREVIEW ", JSON.stringify({"held": held_kind, "held_is_players_sword_model": held_mesh == want_mesh,
		"armour_shell_on": preview_armour == 1.0, "stats_match_player": stats_ok,
		"player_unchanged": str(before) == str(after), "preview_frames_in_20": renders,
		"preview_freed_on_close": weak.get_ref() == null}))


## The character screen's cost: its draw calls (shown, then hidden, the game
## paused behind it), the frame time and memory with it open, and the memory
## back after it closes.
func _measure() -> void:
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	await _set_scene("late")
	var hud = main.hud
	var closed := await _info(20)
	_press_k()
	var diffs := []
	for k in 5:
		hud._char_center.visible = true
		var on := await _info(3)
		hud._char_center.visible = false
		var off := await _info(3)
		diffs.append(int(on[0]) - int(off[0]))
	hud._char_center.visible = true
	diffs.sort()
	var opened := await _info(20)
	hud.close_character()
	for i in 4:
		await process_frame
	var after := await _info(20)
	print("CHAR_PERF ", JSON.stringify({"screen_draw_calls": diffs[diffs.size() / 2], "samples": diffs,
		"frame_ms_closed": closed[1], "frame_ms_open": opened[1], "frame_ms_after_close": after[1],
		"video_mem_mb_closed": closed[3], "video_mem_mb_open": opened[3], "video_mem_mb_after_close": after[3],
		"texture_mem_mb_open": opened[2], "texture_mem_mb_after_close": after[2]}))


func _info(n: int) -> Array:
	var dc := []
	var ms := []
	var last := Time.get_ticks_usec()
	for i in n:
		await process_frame
		var now := Time.get_ticks_usec()
		ms.append((now - last) / 1000.0)
		last = now
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	dc.sort()
	var avg := 0.0
	for m in ms:
		avg += m
	return [dc[dc.size() / 2], snappedf(avg / ms.size(), 0.1),
		snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.1)]
