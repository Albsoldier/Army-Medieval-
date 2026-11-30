## Renders the rocks for GRAPHICS_PHASE_5D1_ROCKS_CLIFFS.md, to compare with the
## island without them: steep ground with outcrops and formations, rock ground,
## the rocky shore, the forest (mossy boulders), open countryside and the
## village at the start; each from eye level and from the game camera at the
## closest, normal and farthest zoom; the cliffs in every season and at night;
## and a line-up of every rock kind. Run it twice, with and without --rocks=0
## (the places are the same):
##   xvfb-run godot --path last-light/game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/rocks_shots.gd [-- --rocks=0]
## Images go to $SHOT_DIR (default: user://rocks_shots).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var _dir := ""
var main: Node
var cam: Camera3D


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("rocks_shots")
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
	var places: Dictionary = bench._find_rock_spots()
	print("rocks: ", "on" if w.rock_scatter != null else "off", " places ", places)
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
	# A line-up of every rock kind (only with rocks on), on open ground.
	if w.rock_meshes != null and places["countryside"] != Vector2.INF:
		var spot: Vector2 = places["countryside"]
		bench._go(spot)
		await _frames(25)
		main.hud.visible = false
		main.player.visible = false
		var row := Node3D.new()
		w.add_child(row)
		var kinds: Array = w.rock_scatter.KINDS
		var base: Vector3 = w.to_3d(spot)
		var xs := [-5.2, -3.9, -2.4, -0.4, 2.2, 5.0, 7.6]
		for n in kinds.size():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = w._merged_props[kinds[n]]
			mm.instance_count = 1
			var at := Vector3(base.x + xs[n], 0, base.z - (2.5 if n >= 4 else 0.0))
			at.y = w.height_at(Vector2(at.x, at.z) * w.TILE) - 0.1
			mm.set_instance_transform(0, Transform3D(Basis(Vector3.UP, 0.4 + n), at))
			mm.set_instance_color(0, Color(1, 1, 1, 0))
			mm.set_instance_custom_data(0, Color(0.0, 0.0, 0.35 if n == 3 else 0.1, 0.6))
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.extra_cull_margin = 4.0
			row.add_child(mi)
		cam.global_position = base + Vector3(1.2, 3.6, 7.5)
		cam.look_at(base + Vector3(1.2, 0.4, -1.0))
		cam.make_current()
		await _frames(6)
		_save("rocks-lineup")
		row.queue_free()
		cam.current = false
		main.player.visible = true
		main.camera.make_current()
	for place: String in ["cliffs", "rock_ground", "shore", "forest", "countryside", "village"]:
		if places[place] == Vector2.INF:
			continue
		var at: Vector2 = places[place]
		bench._go(at)
		await _frames(30)
		main.hud.visible = false
		main.player.visible = false
		var ground: Vector3 = w.to_3d(at)
		cam.global_position = ground + Vector3(0, 1.8, 6.5)
		cam.look_at(ground + Vector3(0, 0.6, -2.0))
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
	# The cliffs in every season and at night.
	var c_at: Vector2 = places["cliffs"] if places["cliffs"] != Vector2.INF else places["rock_ground"]
	bench._go(c_at)
	main.zoom = 0.55
	await _frames(20)
	for s in ["summer", "autumn", "winter"]:
		w.set_season(s)
		main._update_weather()
		await _frames(25)
		_save("cliffs-%s" % s)
	w.set_season("spring")
	main.clock = main.DAY_LENGTH * 0.85
	main._update_lighting()
	main.player.torch_time = 999.0
	await _frames(25)
	_save("cliffs-night")
	print("ROCKS_SHOTS_DONE ", _dir)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _save(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("saved ", name)
