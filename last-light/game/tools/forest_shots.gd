## Renders the forest floor and ground vegetation for GRAPHICS_PHASE_5D2_FOREST_FLOOR.md,
## to compare with the island without them: dense forest, open woodland, a
## forest path, the village outskirts and rocky ground; each from eye level
## and from the game camera at the closest, normal and farthest zoom; the
## dense forest and woodland in every season; and a line-up of the plants.
## Run it twice, with and without --forestFloor=0 (the places are the same):
##   xvfb-run godot --path last-light/game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/forest_shots.gd [-- --forestFloor=0]
## Images go to $SHOT_DIR (default: user://forest_shots).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var _dir := ""
var main: Node
var cam: Camera3D


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("forest_shots")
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
	var spots: Dictionary = bench._find_spots()
	var places: Dictionary = bench._find_veg_spots(spots)
	print("forest floor: ", "on" if w.ground_veg != null else "off", " places ", places)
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
	# A line-up of the plants (only with them on), on open ground.
	if w.ground_veg != null and places["outskirts"] != Vector2.INF:
		var spot: Vector2 = places["outskirts"]
		bench._go(spot)
		await _frames(25)
		main.hud.visible = false
		main.player.visible = false
		var row := Node3D.new()
		w.add_child(row)
		var kinds := ["gv_fern", "gv_cover", "rs_flowers", "bush_empty", "rs_branch", "rk_stones" if w.rock_meshes != null else "rs_pebbles"]
		var base: Vector3 = w.to_3d(spot)
		for n in kinds.size():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = w._merged_props[kinds[n]]
			mm.instance_count = 1
			var at := Vector3(base.x + (n - 2.5) * 0.85, 0, base.z)
			at.y = w.height_at(Vector2(at.x, at.z) * w.TILE) - 0.03
			var size: Vector2 = w.ground_veg.SIZES[kinds[n]]
			mm.set_instance_transform(0, Transform3D(Basis(Vector3.UP, 0.4 + n) * Basis.from_scale(Vector3.ONE * size.y), at))
			var params: Array = w._prop_instance_params(kinds[n], Vector2i(n, 0))
			mm.set_instance_color(0, params[0])
			mm.set_instance_custom_data(0, params[1])
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.extra_cull_margin = 2.0
			row.add_child(mi)
		cam.global_position = base + Vector3(0, 1.6, 3.2)
		cam.look_at(base + Vector3(0, 0.15, 0))
		cam.make_current()
		await _frames(6)
		_save("plants-lineup")
		row.queue_free()
		cam.current = false
		main.player.visible = true
		main.camera.make_current()
	for place: String in ["interior", "dense_forest", "woodland", "forest_path", "outskirts", "rocky"]:
		if places[place] == Vector2.INF:
			continue
		var at: Vector2 = places[place]
		bench._go(at)
		await _frames(30)
		main.hud.visible = false
		main.player.visible = false
		var ground: Vector3 = w.to_3d(at)
		cam.global_position = ground + _eye(place)
		cam.look_at(ground + Vector3(0, 0.0, -2.5))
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
	# The dense forest and the woodland in every season.
	for place: String in ["interior", "woodland"]:
		if places[place] == Vector2.INF:
			continue
		bench._go(places[place])
		await _frames(20)
		var ground: Vector3 = w.to_3d(places[place])
		for s in ["summer", "autumn", "winter", "spring"]:
			w.set_season(s)
			main._update_weather()
			await _frames(25)
			main.hud.visible = false
			main.player.visible = false
			cam.global_position = ground + _eye(place)
			cam.look_at(ground + Vector3(0, 0.0, -2.5))
			cam.make_current()
			await _frames(4)
			_save("%s-%s" % [place, s])
			cam.current = false
			main.player.visible = true
			main.camera.make_current()
	w.set_season("spring")
	print("FOREST_SHOTS_DONE ", _dir)
	quit(0)


## Where the close-up camera stands: under the branches inside the forest
## (about knee height), at eye height elsewhere.
func _eye(place: String) -> Vector3:
	return Vector3(0, 0.7, 1.6) if place == "interior" else Vector3(0, 1.5, 3.5)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _save(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("saved ", name)
