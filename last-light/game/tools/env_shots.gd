## Renders the abandoned props and ruins for GRAPHICS_PHASE_5D3_ENVIRONMENTAL_PROPS.md,
## to compare with the island without them: an old site, a cart or timber in
## the forest, the roadside, the shore, beside a shrine and a lighthouse, and
## a well by the village; each from eye level and from the game camera at the
## closest, normal and farthest zoom; the old site in every season; and a
## line-up of every prop and ruin. Run it twice, with and without --envProps=0:
##   xvfb-run godot --path last-light/game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/env_shots.gd [-- --envProps=0]
## Images go to $SHOT_DIR (default: user://env_shots).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var _dir := ""
var main: Node
var cam: Camera3D


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("env_shots")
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
	var places: Dictionary = bench._find_env_spots()
	print("env props: ", "on" if w.env_props != null else "off", " places ", places)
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
	# A line-up of every prop and ruin (only with them on), on open ground.
	var spots: Dictionary = bench._find_spots()
	if w.env_props != null:
		var spot: Vector2 = spots["empty"]
		bench._go(spot)
		await _frames(25)
		main.hud.visible = false
		main.player.visible = false
		var row := Node3D.new()
		w.add_child(row)
		var base: Vector3 = w.to_3d(spot)
		var kinds: Array = w.env_props.KINDS
		for n in kinds.size():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = w._merged_props[kinds[n]]
			mm.instance_count = 1
			var col := n % 7
			var rowi := n / 7
			var at := Vector3(base.x + (col - 3) * 2.7, 0, base.z - rowi * 4.0)
			at.y = w.height_at(Vector2(at.x, at.z) * w.TILE) - 0.05
			var params: Array = w._prop_instance_params(kinds[n], Vector2i(n, 3))
			mm.set_instance_transform(0, Transform3D(Basis(Vector3.UP, 0.5), at))
			mm.set_instance_color(0, params[0])
			mm.set_instance_custom_data(0, params[1])
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.extra_cull_margin = 4.0
			row.add_child(mi)
		cam.global_position = base + Vector3(0, 8.5, 11.5)
		cam.look_at(base + Vector3(0, 0.3, -2.0))
		cam.make_current()
		await _frames(6)
		_save("props-lineup")
		row.queue_free()
		cam.current = false
		main.player.visible = true
		main.camera.make_current()
	for place: String in ["site", "forest_prop", "roadside", "shore", "shrine", "lighthouse", "well"]:
		if places[place] == Vector2.INF:
			continue
		var at: Vector2 = places[place]
		bench._go(at + Vector2(0, 4 * w.TILE))
		await _frames(30)
		main.hud.visible = false
		main.player.visible = false
		var ground: Vector3 = w.to_3d(at)
		# Under the branches in the forest, at eye height elsewhere.
		cam.global_position = ground + (Vector3(0, 0.9, 4.0) if place == "forest_prop" else Vector3(0, 2.2, 7.0))
		cam.look_at(ground + Vector3(0, 0.4, 0))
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
	# The old site in every season and at night.
	if places["site"] != Vector2.INF:
		bench._go(places["site"] + Vector2(0, 4 * w.TILE))
		await _frames(20)
		var ground: Vector3 = w.to_3d(places["site"])
		for s in ["summer", "autumn", "winter", "spring"]:
			w.set_season(s)
			main._update_weather()
			await _frames(25)
			main.hud.visible = false
			main.player.visible = false
			cam.global_position = ground + Vector3(0, 2.2, 7.0)
			cam.look_at(ground + Vector3(0, 0.6, 0))
			cam.make_current()
			await _frames(4)
			_save("site-%s" % s)
			cam.current = false
			main.player.visible = true
			main.camera.make_current()
	print("ENV_SHOTS_DONE ", _dir)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _save(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("saved ", name)
