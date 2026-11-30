## Renders the roads and trails for GRAPHICS_PHASE_5C1_ROADS_PATHS.md, to compare
## with the island without them: the village at the start (where the roads
## meet, with the benchmark's village built), a road over open countryside, a
## trail through forest and a road by the water; each from eye level along
## the way and from the game's camera at the closest, normal and farthest
## zoom; the countryside road in every season and at night; and the whole
## road map. Run it twice, with and without --roads=0 (the places are the same):
##   xvfb-run godot --path last-light/game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/roads_shots.gd [-- --roads=0]
## Images go to $SHOT_DIR (default: user://roads_shots).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var _dir := ""
var main: Node
var cam: Camera3D


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("roads_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(1500.0).timeout.connect(func(): quit(1))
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
	var places: Dictionary = bench._find_road_spots()
	places["village"] = w.cell_center(w.spawn_cell) + Vector2(0, 10 * w.TILE)
	print("roads: ", "on" if w.roads != null else "off", " places ", places)
	if w.roads != null:
		var img: Image = w.roads.mask.duplicate()
		img.convert(Image.FORMAT_RGB8)
		img.save_png(_dir.path_join("road_mask.png"))
	for so in main.soldiers.duplicate():
		main.soldiers.erase(so)
		so.queue_free()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	cam = Camera3D.new()
	cam.fov = 50.0
	root.add_child(cam)
	main.clock = main.DAY_LENGTH * 0.3
	main._update_lighting()
	bench._go(w.cell_center(w.spawn_cell))
	bench._build_village(w.cell_center(w.spawn_cell))
	for place: String in ["village", "countryside", "forest_trail", "near_water"]:
		if places[place] == Vector2.INF:
			continue
		var at: Vector2 = places[place]
		bench._go(at)
		await _frames(30)
		# From eye level, looking along the ground.
		main.hud.visible = false
		main.player.visible = false
		var ground: Vector3 = w.to_3d(at)
		if places.has(place + "_ahead"):
			# Standing on the way, looking along it.
			var ahead: Vector3 = w.to_3d(places[place + "_ahead"])
			cam.global_position = ground + Vector3(0, 1.7, 0) - (ahead - ground).normalized() * 2.0
			cam.look_at(ahead + Vector3(0, 0.4, 0))
		else:
			cam.global_position = ground + Vector3(0, 1.7, 5.0)
			cam.look_at(ground + Vector3(0, 0.3, -4.0))
		cam.make_current()
		await _frames(4)
		_save("%s-close" % place)
		cam.current = false
		main.player.visible = true
		main.camera.make_current()
		for z in [0.55, 1.0, 3.2]:
			main.zoom = z
			main.cam_yaw = 0.6
			await _frames(25)
			_save("%s-z%.2f" % [place, z])
	# The countryside road at night and in every season.
	var c_at: Vector2 = places["countryside"] if places["countryside"] != Vector2.INF else places["village"]
	bench._go(c_at)
	main.zoom = 1.0
	await _frames(20)
	main.clock = main.DAY_LENGTH * 0.85
	main._update_lighting()
	main.player.torch_time = 999.0
	await _frames(25)
	_save("countryside-night")
	main.player.torch_time = 0.0
	main.clock = main.DAY_LENGTH * 0.3
	main._update_lighting()
	for s in ["summer", "autumn", "winter"]:
		w.set_season(s)
		main._update_weather()
		await _frames(25)
		_save("countryside-%s" % s)
	print("ROADS_SHOTS_DONE ", _dir)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _save(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("saved ", name)
