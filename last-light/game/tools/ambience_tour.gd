## Phase 6C (GRAPHICS_PHASE_6C_AMBIENT_AUDIO.md): a tour of the ambient sound.
## Ten seconds in each place and weather; prints what plays. Run it in Godot's
## Movie Maker mode to record the sound (and pictures), for listening:
##   xvfb-run godot --path last-light/game --resolution 320x180 --fixed-fps 30 \
##       --write-movie tour.avi --script res://tools/ambience_tour.gd
## Each scene's start time is printed (AMB scene <name> at <seconds>).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const SCENE_SECONDS := 10.0

var main: Node
var _frames := 0


func _initialize() -> void:
	create_timer(3000.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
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
	var w = main.weather_ctl
	if w:
		w.transition = 3.0
	var scenes := [
		["countryside", spots["empty"], "spring", "clear", 0.3],
		["forest", spots["forest"], "spring", "clear", 0.3],
		["forest_windy", spots["forest"], "autumn", "heavy_rain", 0.3],
		["coast", water["shore"], "summer", "clear", 0.3],
		["river", water["small_channel"] if water["small_channel"] != Vector2.INF else water["shore"], "spring", "clear", 0.3],
		["village_day", spots["village"], "spring", "clear", 0.3],
		["village_night", spots["village"], "spring", "clear", 0.78],
		["light_rain", spots["village"], "spring", "light_rain", 0.3],
		["heavy_rain", spots["forest"], "spring", "heavy_rain", 0.3],
		["storm_coast", water["shore"], "autumn", "storm", 0.3],
		["winter_snow", spots["empty"], "winter", "snow", 0.3],
	]
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	for sc in scenes:
		if only != "" and sc[0] != only:
			continue
		if sc[1] == Vector2.INF:
			print("AMB skip ", sc[0], " (no such place)")
			continue
		main.world.set_season(sc[2])
		main._update_weather()
		bench._go(sc[1])
		if w:
			w.set_weather(sc[3])
		print("AMB scene ", sc[0], " at ", snappedf(_frames / 30.0, 0.1))
		for i in int(SCENE_SECONDS * 30):
			main.clock = main.DAY_LENGTH * float(sc[4])
			main._update_lighting()
			await process_frame
			_frames += 1
			if i == int(SCENE_SECONDS * 30) - 15 and main.ambience:
				print("AMB   ", sc[0], " playing ", main.ambience.playing(), " around ", main.ambience.context)
				if w:
					print("AMB   particles ", w.particle_counts())
	print("AMB_DONE at ", snappedf(_frames / 30.0, 0.1))
	quit(0)
