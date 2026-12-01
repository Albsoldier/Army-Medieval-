## Phase 5E.1 (GRAPHICS_PHASE_5E1_RENDERING_OPTIMIZATION.md): renders fixed
## views with time frozen, so two runs (with and without --renderOpt=0) can be
## compared pixel by pixel, and within one run flips the terrain shader's fast
## paths to compare the two directly.
##   xvfb-run godot --path last-light/game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/render_pixcheck.gd [-- --renderOpt=0]
## Images go to $SHOT_DIR (default: user://pixcheck).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var main: Node
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("pixcheck")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(1500.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	main.hud.toggle_help()
	main.hud.visible = false
	main.bench_mode = true
	main.rng.seed = 20261124
	var bench = PerfBench.new()
	bench.main = main
	var w = main.world
	var spots: Dictionary = bench._find_spots()
	var water: Dictionary = bench._find_water_spots()
	var rock: Dictionary = bench._find_rock_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	var views := {"village": [spots["village"], 1.0, "spring"], "forest": [spots["forest"], 1.0, "spring"],
		"field_zoom": [spots["empty"], 3.2, "spring"], "shore": [water["shore"], 1.0, "summer"],
		"rocky": [rock["shore"], 1.0, "autumn"], "winter": [spots["empty"], 1.0, "winter"],
		"first_person": [spots["empty"], 1.0, "spring"]}
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--views="):
			only = a.trim_prefix("--views=")
	for v in views:
		if only != "" and not v in only.split(","):
			continue
		var at: Vector2 = views[v][0]
		if at == Vector2.INF:
			continue
		Engine.time_scale = 1.0
		w.set_season(views[v][2])
		main.zoom = views[v][1]
		main.cam_yaw = 0.0
		if main.first_person != (v == "first_person"):
			main.set_first_person(v == "first_person", false)
		bench._go(at)
		main.clock = main.DAY_LENGTH * 0.3
		main._update_lighting()
		for i in 60:
			main.clock = main.DAY_LENGTH * 0.3
			if v == "first_person":
				main.fp_pitch = -0.08  # looking out towards the horizon
			await process_frame
		Engine.time_scale = 0.0
		# Torches and fires flicker at random: switched off in both runs, so
		# only real differences remain.
		for l in main.find_children("*", "OmniLight3D", true, false):
			(l as Light3D).visible = false
		for p in main.find_children("*", "CPUParticles3D", true, false):
			(p as Node3D).visible = false
		for i in 6:
			await process_frame
		await _save(v)
		if "--flip" in OS.get_cmdline_user_args():
			var on: float = w._terrain_mat.get_shader_parameter("fast_paths")
			w._terrain_mat.set_shader_parameter("fast_paths", 1.0 - on)
			for i in 4:
				await process_frame
			await _save(v + "_flip")
			w._terrain_mat.set_shader_parameter("fast_paths", on)
	print("PIXCHECK_DONE")
	quit(0)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(_dir.path_join(name + ".png"))
	print("PIXCHECK saved ", name)
