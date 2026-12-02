## Phase 6D (GRAPHICS_PHASE_6D_ENVIRONMENTAL_EFFECTS.md): before/after views of
## the environmental effects. Run once with --effects=0 and once without, at a
## fixed frame rate so the two runs match:
##   xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/effects_shots.gd [-- --effects=0]
## Images go to $SHOT_DIR (default: user://effects_shots). Prints particle counts.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var main: Node
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("effects_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3000.0).timeout.connect(func(): quit(1))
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
	var spots: Dictionary = bench._find_spots()
	var roads: Dictionary = bench._find_road_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	var road: Vector2 = roads.get("countryside", Vector2.INF)
	if road == Vector2.INF:
		road = spots["empty"]
	var camp: Vector2 = spots["village"] + Vector2(0, 24)
	# name, place, zoom, season, weather, time of day (0.3 = day, 0.8 = night)
	var scenes := [
		["autumn_leaves", spots["forest"], 1.0, "autumn", "clear", 0.3],
		["autumn_leaves_max_zoom", spots["forest"], 3.2, "autumn", "clear", 0.3],
		["autumn_wind_forest", spots["forest"], 1.0, "autumn", "storm", 0.3],
		["snow_normal", spots["village"], 1.0, "winter", "light_snow", 0.3],
		["snow_heavy", spots["village"], 1.0, "winter", "snow", 0.3],
		["snow_heavy_max_zoom", spots["village"], 3.2, "winter", "snow", 0.3],
		["dusty_road", road, 1.0, "summer", "clear", 0.3],
		["campfire_embers", camp, 0.55, "spring", "clear", 0.8],
		["torch_embers", spots["village"], 0.55, "spring", "clear", 0.8],
		["storm_village", spots["village"], 1.0, "spring", "storm", 0.3],
		["countryside_summer", spots["empty"], 1.0, "summer", "clear", 0.3],
	]
	var w = main.weather_ctl
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	for sc in scenes:
		if only != "" and not sc[0] in only.split(","):
			continue
		main.world.set_season(sc[3])
		main._update_weather()
		main.zoom = sc[2]
		main.cam_yaw = 0.0
		bench._go(sc[1])
		if w:
			w.set_weather(sc[4], true)
		for i in 300:   # ten seconds at 30 frames a second: the air fills
			main.clock = main.DAY_LENGTH * float(sc[5])
			main._update_lighting()
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_dir.path_join(sc[0] + ".png"))
		var counts: Dictionary = main.effects.particle_counts() if main.effects else {}
		if w:
			counts.merge(w.particle_counts())
		print("FX ", sc[0], " ", counts)
	print("FX_DONE")
	quit(0)
