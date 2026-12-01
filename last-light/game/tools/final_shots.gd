## The final visual review for GRAPHICS_PHASE_5D5_ENVIRONMENTAL_FINAL.md: the
## starting village, dense forest, open countryside, the rocky coastline, the
## shoreline, an old site with ruins and props, each from the game camera at
## normal zoom, at the farthest zoom over the village, and open countryside
## in all four seasons. Run it with and without --envPolish=0:
##   xvfb-run godot --path last-light/game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/final_shots.gd [-- --envPolish=0]
## Images go to $SHOT_DIR (default: user://final_shots).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var _dir := ""
var main: Node


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("final_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(1700.0).timeout.connect(func(): quit(1))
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
	var w = main.world
	var spots: Dictionary = bench._find_spots()
	var rock: Dictionary = bench._find_rock_spots()
	var water: Dictionary = bench._find_water_spots()
	var env: Dictionary = bench._find_env_spots()
	var places := {"village": spots["village"], "forest": spots["forest"], "countryside": spots["empty"],
		"rocky_coast": rock["shore"], "shoreline": water["shore"], "ruins": env["site"]}
	print("final: polish ", "on" if w.env_polish else "off", " places ", places)
	for so in main.soldiers.duplicate():
		main.soldiers.erase(so)
		so.queue_free()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.hud.visible = false
	main.clock = main.DAY_LENGTH * 0.3
	main._update_lighting()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	for place: String in places:
		if places[place] == Vector2.INF:
			continue
		bench._go(places[place])
		main.zoom = 1.0
		main.cam_yaw = 0.6
		await _frames(30)
		_save(place)
	bench._go(spots["village"])
	main.zoom = 3.2
	await _frames(30)
	_save("max_zoom")
	main.zoom = 1.0
	bench._go(spots["empty"])
	for s in ["spring", "summer", "autumn", "winter"]:
		w.set_season(s)
		main._update_weather()
		await _frames(30)
		_save("season-%s" % s)
	print("FINAL_SHOTS_DONE ", _dir)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _save(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("saved ", name)
