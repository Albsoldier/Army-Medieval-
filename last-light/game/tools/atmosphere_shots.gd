## Phase 6E (GRAPHICS_PHASE_6E_WORLD_ATMOSPHERE_POLISH.md): the whole
## atmosphere (weather, effects, light, fog, season) in each season and place
## the phase checks, from the same spots and camera every run, so a run on
## main and a run on the branch compare. It also prints which ambient sounds
## play in each, and the particle counts.
##   xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/atmosphere_shots.gd [-- --only=a,b]
## Images go to $SHOT_DIR (default: user://atmosphere_shots).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var main: Node
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("atmosphere_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(5400.0).timeout.connect(func(): quit(1))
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
	var water: Dictionary = bench._find_water_spots()
	var env: Dictionary = bench._find_env_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	var camp: Vector2 = spots["village"] + Vector2(0, 24)
	var river: Vector2 = water.get("small_channel", Vector2.INF)
	if river == Vector2.INF:
		river = water.get("shallow_lake", Vector2.INF)
	# name, place, zoom, season, weather, time of day (0.25 morning-day,
	# 0.3 day, 0.05 early morning, 0.8 night)
	var scenes := [
		["summer_clear_village", spots["village"], 1.0, "summer", "clear", 0.3],
		["summer_light_rain_village", spots["village"], 1.0, "summer", "light_rain", 0.3],
		["summer_heavy_rain_coast", water["shore"], 1.0, "summer", "heavy_rain", 0.3],
		["summer_storm_village", spots["village"], 1.0, "summer", "storm", 0.3],
		["summer_fog_countryside", spots["empty"], 1.0, "summer", "fog", 0.3],
		["autumn_clear_forest", spots["forest"], 1.0, "autumn", "clear", 0.3],
		["autumn_storm_forest", spots["forest"], 1.0, "autumn", "storm", 0.3],
		["winter_light_snow_village", spots["village"], 1.0, "winter", "light_snow", 0.3],
		["winter_heavy_snow_forest", spots["forest"], 1.0, "winter", "snow", 0.3],
		["spring_clear_countryside", spots["empty"], 1.0, "spring", "clear", 0.3],
		["spring_rain_river", river, 1.0, "spring", "light_rain", 0.3],
		["spring_morning_mist_village", spots["village"], 1.0, "spring", "clear", 0.05],
		["night_village_campfire", camp, 0.55, "spring", "clear", 0.8],
		["lighthouse_dusk", env["lighthouse"], 1.0, "summer", "clear", 0.62],
		["ruins_autumn", env["site"], 1.0, "autumn", "light_rain", 0.3],
		["max_zoom_storm", spots["village"], 3.2, "summer", "storm", 0.3],
	]
	var w = main.weather_ctl
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	for sc in scenes:
		if only != "" and not sc[0] in only.split(","):
			continue
		if sc[1] == Vector2.INF:
			print("ATM ", sc[0], " skipped: no such place on this island")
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
		var info := {}
		if w:
			info.merge(w.particle_counts())
		if main.effects:
			info.merge(main.effects.particle_counts())
		if main.ambience:
			info["sounds"] = main.ambience.playing()
		print("ATM ", sc[0], " ", JSON.stringify(info))
	print("ATM_DONE")
	quit(0)
