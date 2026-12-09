## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): every building you
## walk into, in a built-up village (perf_bench.gd _build_village):
##   <kind>_outside    from the strategy camera, standing at its door (the lantern)
##   <kind>_inside     standing inside: the roof and upper walls faded
##   <kind>_night      inside at night: the room's light, the fire, the candles
##   <kind>_fp         inside, in first person (the ceiling over you)
##   walk_in_1..4      walking in through a cottage's door, step by step
##   behind_building   standing behind a building from the camera: it's cut away
##   tower_lookout     up the ladder, on the archer tower's lookout
##   village_day / village_night   the village from above
## With --enterable=0 the same village, as before 14B (one tile each).
## Images go to $SHOT_DIR. Prints ENTER_SHOT and ENTER_SHOTS_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Plans = preload("res://scripts/enterable_plans.gd")

var main: Node
var bench
var _dir := ""
var _spot := Vector2.ZERO
var _tag := ""
var _night := false


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("enterable_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("ENTER_SHOTS_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	_tag = "after" if Structure.use_enterable else "before"
	main.bench_mode = true
	main.rng.seed = 20261214
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9
	_spot = spots["village"]
	bench._go(_spot)
	bench._build_village(_spot)
	main.home = _spot
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	main.started = true
	main.hud._help.visible = false   # (the controls list: out of the way)
	if Structure.use_enterable and main.buildings.values().filter(func(b): return b.kind == "tent").is_empty():
		# The village has no tent: one pitched nearby, where it fits.
		var c0: Vector2i = main.world.cell_of(_spot)
		for r in range(8, 40):
			var done := false
			for dx in range(-r, r + 1):
				var c := c0 + Vector2i(dx, r)
				if bench._room_fits("tent", c, {}):
					main._add_structure("tent", c)
					done = true
					break
			if done:
				break
	root.get_window().size = Vector2i(1280, 720)
	for i in 8:
		await _frame()
	await _shots()
	print("ENTER_SHOTS_DONE")
	quit(0)


func _frame() -> void:
	main.clock = main.DAY_LENGTH * (0.93 if _night else 0.3)
	await process_frame


func _frames(n: int) -> void:
	for i in n:
		await _frame()


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join("%s_%s.png" % [name, _tag]))
	var r = main.get("_room_in")
	print("ENTER_SHOT %s_%s in %s level %d" % [name, _tag, (r.kind if r != null else "-"), int(main.player.get("floor_level") if main.player.get("floor_level") != null else 0)])


func _buildings(kind: String) -> Array:
	return main.buildings.values().filter(func(b): return b.kind == kind)


## A free spot inside `b` (its frame, metres), nearest `want`.
func _inside_spot(b, want: Vector2) -> Vector2:
	var best := Vector2.INF
	for z in range(-30, 31):
		for x in range(-40, 41):
			var l := Vector2(x, z) * 0.1
			if Plans.can_stand(b.kind, l) and (best == Vector2.INF or l.distance_to(want) < best.distance_to(want)):
				best = l
	return best


func _stand(b, local: Vector2, face_local := Vector2(0, -1)) -> void:
	var p = main.player
	p.floor_level = 0
	p.pos = Plans.to_world(local, b.room["centre"], b.facing) * 16.0 if b.enterable else b.door_pos()
	var a: float = b.facing * PI / 2.0
	p.facing = Vector2(face_local.x * cos(a) + face_local.y * sin(a), -face_local.x * sin(a) + face_local.y * cos(a))
	main.cam_yaw = a + 0.45
	main._update_camera(1.0)


func _shots() -> void:
	main.set_first_person(false)
	var kinds := ["house", "barracks", "workbench", "forge", "smokehouse", "vault", "tent", "archer_tower"]
	for kind in kinds:
		var list := _buildings(kind)
		if list.is_empty():
			print("ENTER_SHOT missing %s" % kind)
			continue
		var b = list[0]
		main.zoom = 1.25
		_night = false
		if b.enterable:
			_stand(b, Plans.door_point(kind) + Vector2(0.0, 1.6), Vector2(0, -1))
		else:
			main.player.pos = b.pos + Vector2(0, 40)
			main.cam_yaw = 0.35
		await _frames(24)
		await _snap("%s_outside" % kind)
		if not b.enterable:
			continue
		var spot := _inside_spot(b, Vector2(0.0, 0.6))
		main.zoom = 0.75
		_stand(b, spot, Vector2(0, -1))
		await _frames(30)
		await _snap("%s_inside" % kind)
		_night = true
		await _frames(30)
		await _snap("%s_night" % kind)
		_night = false
		main.set_first_person(true)
		main.cam_yaw = b.facing * PI / 2.0
		main.fp_pitch = -0.1
		await _frames(12)
		await _snap("%s_fp" % kind)
		main.set_first_person(false)
	# Walking in through a cottage's door.
	var houses := _buildings("house")
	if not houses.is_empty() and houses[0].enterable:
		var h = houses[0]
		main.zoom = 0.9
		_stand(h, Plans.door_point("house") + Vector2(0, 1.6), Vector2(0, -1))
		await _frames(20)
		var dir: Vector2 = main.player.facing
		for k in 4:
			await _snap("walk_in_%d" % (k + 1))
			for i in 14:
				main.player.move(dir, 1.0 / 60.0)
				main.player.tick_visuals(1.0 / 60.0)
				await _frame()
		# Standing behind a building from the camera (it fades part way).
		var back: Vector2 = Vector2(0, -float(Plans.plan("house")["size"][1]) * 0.5 - 1.0)
		main.player.floor_level = 0
		main.player.pos = Plans.to_world(back, h.room["centre"], h.facing) * 16.0
		main.cam_yaw = h.facing * PI / 2.0
		main.zoom = 1.0
		await _frames(30)
		await _snap("behind_building")
	# The tower's lookout.
	var towers := _buildings("archer_tower")
	if not towers.is_empty() and towers[0].enterable:
		var t = towers[0]
		var lad: Array = Plans.plan("archer_tower")["ladder"]
		_stand(t, Vector2(float(lad[0]), float(lad[1]) + 0.55), Vector2(0, -1))
		await _frames(6)
		main.action_cooldown = 0.0
		var climbed: bool = main._use_ladder()
		main.zoom = 1.2
		await _frames(30)
		print("ENTER_SHOT ladder climbed %s level %d" % [str(climbed), main.player.floor_level])
		await _snap("tower_lookout")
		main.action_cooldown = 0.0
		main._use_ladder()
	# The village from above.
	main.player.floor_level = 0
	bench._go(_spot)
	main.zoom = 2.6
	main.cam_yaw = 0.5
	_night = false
	await _frames(40)
	await _snap("village_day")
	_night = true
	await _frames(40)
	await _snap("village_night")
