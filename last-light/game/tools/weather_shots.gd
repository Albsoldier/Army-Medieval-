## Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): screenshots of every
## weather, in several places, and of the changes between weathers. Run with
## --fixed-fps 30 so shader time is the same in every run:
##   xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/weather_shots.gd [-- --only=storm]
## Images go to $SHOT_DIR (default: user://weather_shots).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var main: Node
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("weather_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(2400.0).timeout.connect(func(): quit(1))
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
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	var only := ""
	var mode := "states"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
		elif a.begins_with("--mode="):
			mode = a.trim_prefix("--mode=")
	var w = main.weather_ctl
	var places := {"village": [spots["village"], 1.0], "forest": [spots["forest"], 1.0],
		"coast": [water["shore"], 1.0], "max_zoom": [spots["village"], 3.2], "min_zoom": [spots["village"], 0.55]}
	if mode == "states":
		var states := ["clear", "light_rain", "heavy_rain", "storm", "fog", "snow"]
		for st in states:
			if only != "" and st != only:
				continue
			for place in places:
				var season := "winter" if st == "snow" else "spring"
				await _place(places[place][0], places[place][1], season)
				if w:
					w.set_weather(st, true)
				await _settle(st == "snow")
				await _save("%s-%s" % [st, place])
	elif mode == "transitions":
		# Each change of weather at 0, 1/3, 2/3 and the end of the change.
		var pairs := [["clear", "light_rain"], ["light_rain", "heavy_rain"], ["heavy_rain", "storm"], ["storm", "clear"],
			["clear", "fog"], ["clear", "snow"], ["snow", "clear"]]
		for pr in pairs:
			var season := "winter" if "snow" in pr else "spring"
			await _place(spots["village"], 1.0, season)
			w.transition = 6.0
			w.set_weather(pr[0], true)
			await _settle(pr[0] == "snow")
			w.set_weather(pr[1])
			for k in 4:
				await _save("%s-to-%s-%d" % [pr[0], pr[1], k])
				for i in 60:   # 2 s at 30 frames a second
					main.clock = main.DAY_LENGTH * 0.3
					await process_frame
			print("WEATHER particles after ", pr, ": ", w.particle_counts())
	elif mode == "lightning":
		# A strike, in the storm: from the game camera, then in first person
		# (where the bolt itself can be seen against the sky).
		for fp in [false, true]:
			await _place(spots["village"], 1.0, "spring")
			if main.first_person != fp:
				main.set_first_person(fp, false)
			main.fp_pitch = 0.2
			w.set_weather("storm", true)
			await _settle(false)
			await _save("lightning-%s-before" % ("fp" if fp else "game"))
			for attempt in 12:
				w._next_strike = 0.0
				await process_frame
				# Point the bolt where the camera looks, far off.
				var cam: Camera3D = main.camera
				var ahead := -cam.global_transform.basis.z
				ahead.y = 0.0
				ahead = ahead.normalized()
				w._bolt.global_position = Vector3(cam.global_position.x, 0.0, cam.global_position.z) + ahead * 110.0
				await process_frame
				await _save("lightning-%s-flash" % ("fp" if fp else "game"))
				break
			for i in 30:
				await process_frame
	print("WEATHER_DONE")
	quit(0)


func _place(at: Vector2, zoom: float, season: String) -> void:
	main.world.set_season(season)
	main._update_weather()
	main.zoom = zoom
	main.cam_yaw = 0.0
	var bench = PerfBench.new()
	bench.main = main
	bench._go(at)
	main.clock = main.DAY_LENGTH * 0.3
	main._update_lighting()
	for i in 20:
		await process_frame


## Long enough for the rain (about a second) or snow (eight) to fill the air.
func _settle(snow: bool) -> void:
	for i in (300 if snow else 75):
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("WEATHER saved ", name)
