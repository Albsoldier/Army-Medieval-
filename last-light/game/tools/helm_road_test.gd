## The road from your base and steering at the helm (GRAPHICS_BASE_ROAD_SHIP_HELM.md).
##   road      a base of fields and chests put up 25-60 tiles from the nearest
##             road: a dirt road from its edge to that road (its end on the
##             road, its start beside the base, its tiles drawn into the path
##             mask as road), the footpaths joining it; taken down, it goes
##   helm      a galley in open water: boarded, you stand at her wheel on the
##             quarterdeck (in her frame, above her deck), standing (not
##             running); W: she gathers way and sails ahead; A: she turns to
##             port; S: she slows; the wheel turns; ashore and back; a raft too
## Screenshots (with a display) go to $SHOT_DIR. --helm=0 / --baseRoad=0: as before.
## Prints HR_TEST <name> PASS|FAIL, HR_SHOT, HR_TEST_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const World = preload("res://scripts/world.gd")

var main: Node
var bench
var passed := 0
var total := 0
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("HR_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _snap(name: String) -> void:
	if _dir == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("HR_SHOT ", name)


func _frames(n: int, day := 0.3) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * day
		await process_frame


func _run() -> void:
	if _dir != "":
		DirAccess.make_dir_recursive_absolute(_dir)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("HR_TEST_FAILED the game didn't load")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	main.rng.seed = 20261210
	bench = PerfBench.new()
	bench.main = main
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	main.started = true
	main.hud._help.visible = false
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	root.get_window().size = Vector2i(1280, 720)
	await _road()
	await _helm()
	print("HR_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


# ---------- The road ----------

func _road() -> void:
	var w = main.world
	var vp = w.village_paths
	if vp == null:
		_check(false, "road_village_paths_on")
		return
	var mask: Image = w.roads.mask
	var data := mask.get_data()
	var size: int = mask.get_width()
	var spawn: Vector2i = w.spawn_cell
	var base := Vector2i(-1, -1)
	var road := Vector2i(-1, -1)
	for r in range(30, 160, 6):
		for k in 24:
			var c: Vector2i = spawn + Vector2i(Vector2.from_angle(k * TAU / 24.0) * r)
			if not (w.can_build(c) and w.can_build(c + Vector2i(2, 0)) and w.can_build(c + Vector2i(0, 2)) and w.can_build(c + Vector2i(2, 2)) and w.can_build(c + Vector2i(4, 0))):
				continue
			var near: Vector2i = vp._nearest_road_in(data, size, c, 70)
			if near.x >= 0 and Vector2(near).distance_to(Vector2(c)) > 25.0 and Vector2(near).distance_to(Vector2(c)) < 60.0:
				base = c
				road = near
				break
		if base.x >= 0:
			break
	if base.x < 0:
		_check(false, "road_found_a_base_away_from_the_roads")
		return
	bench._go(w.cell_center(base) + Vector2(0, 40))
	await _frames(5)
	for o in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2)]:
		main._add_structure("field", base + o)
	main._add_structure("chest", base + Vector2i(4, 0))
	w._rebuild_village_paths()
	var pts: PackedVector2Array = vp.base_road
	var on: bool = vp.base_road_on
	if not on:
		_check(pts.is_empty(), "road_off_none_drawn", "%d points" % pts.size())
		return
	var ok := pts.size() >= 2
	var last := Vector2i(pts[pts.size() - 1]) if ok else Vector2i.ZERO
	var end_on_road: bool = ok and mask.get_pixel(last.x, last.y).r > 0.7 and mask.get_pixel(last.x, last.y).g > 0.3
	var start_near := ok and Vector2(pts[0]).distance_to(Vector2(base) + Vector2(2.0, 1.0)) < 6.0
	var drawn := 0
	for i in range(0, pts.size(), 4):
		var q := Vector2i(pts[i])
		if w.path_at(q) > 0.9:
			drawn += 1
	var length := 0.0
	for i in pts.size() - 1:
		length += pts[i].distance_to(pts[i + 1])
	_check(ok and end_on_road and start_near and drawn >= (pts.size() + 3) / 4 - 1,
		"road_from_the_base_to_the_nearest_road", "%.0f tiles long, from %s (base %s) to %s (on the road %s), %d/%d samples drawn" % [length, str(pts[0]) if ok else "-", base, last, str(end_on_road), drawn, (pts.size() + 3) / 4])
	# Footpaths join it: a footpath link ends on the base road.
	var joined := false
	for l in vp.links:
		for i in pts.size():
			if (l[1] as Vector2).distance_to(pts[i]) < 3.0:
				joined = true
	_check(joined, "road_footpaths_join_it", "%d footpath links" % vp.links.size())
	# Nothing grows on it, and no tree stands within 2 tiles of its edge.
	var trees := 0
	var on_road := 0
	for i in pts.size():
		var c := Vector2i(pts[i])
		for dz in range(-4, 5):
			for dx in range(-4, 5):
				var q := c + Vector2i(dx, dz)
				var d := Vector2(q).distance_to(pts[i])
				if d <= 1.6 and w.prop_type(q) in ["tree", "rock", "bush"]:
					on_road += 1
				elif d <= 3.4 and w.prop_type(q) == "tree":
					trees += 1
	_check(on_road == 0 and trees == 0, "road_clear_of_trees", "%d on it, %d trees beside it" % [on_road, trees])
	# The island's own roads: no tree within 2 tiles either.
	var near_island := 0
	var checked := 0
	var c0: Vector2i = w.spawn_cell
	for dz in range(-60, 61, 2):
		for dx in range(-60, 61, 2):
			var q := c0 + Vector2i(dx, dz)
			if w.prop_type(q) == "tree":
				checked += 1
				if w._road_near(q, 2):
					near_island += 1
	_check(near_island == 0, "island_roads_clear_of_trees", "%d trees within 2 tiles of a road, of %d near the start" % [near_island, checked])
	# From above.
	main.set_first_person(false)
	main.player.pos = (w.cell_center(base) + Vector2(road) * 16.0 + Vector2(8, 8)) * 0.5
	main.zoom = 3.2
	main.cam_yaw = 0.3
	await _frames(30)
	await _snap("road_from_base")
	main.player.pos = w.cell_center(base) + Vector2(0, -40)
	main.zoom = 1.6
	await _frames(30)
	await _snap("road_at_base")
	# Taken down, the road goes.
	for o in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2), Vector2i(4, 0)]:
		main._remove_structure(base + o)
	w._rebuild_village_paths()
	_check(vp.base_road.is_empty(), "road_gone_with_the_base")


# ---------- At the helm ----------

func _water_spot() -> Vector2:
	var w = main.world
	var s: Vector2i = w.spawn_cell
	for r in range(10, 400, 3):
		for k in 32:
			var c: Vector2i = s + Vector2i(Vector2.from_angle(k * TAU / 32.0) * r)
			if w.terrain_at(c) == World.DEEP:
				# Open water all round (12 tiles), land within 30.
				var open := true
				for d in [Vector2i(12, 0), Vector2i(-12, 0), Vector2i(0, 12), Vector2i(0, -12), Vector2i(8, 8), Vector2i(-8, -8), Vector2i(8, -8), Vector2i(-8, 8)]:
					if w.terrain_at(c + d) != World.DEEP:
						open = false
				if open:
					return w.cell_center(c)
	return Vector2.INF


func _helm() -> void:
	var at := _water_spot()
	if at == Vector2.INF:
		_check(false, "helm_open_water_found")
		return
	var p = main.player
	var galley = main._spawn_boat("galley", at, Vector2.DOWN)
	bench._go(at)
	await _frames(5)
	main._board(galley)
	main.set_first_person(false)
	main.zoom = 1.0
	main.cam_yaw = 0.0
	await _frames(20)
	var helm_on: bool = main.Player.use_helm
	var local: Vector3 = galley.global_transform.affine_inverse() * p.position
	var anim: String = str(p._body.current) if p._body.get("current") != null else "?"
	if helm_on:
		_check(local.z < -1.5 and local.y > galley.deck_height() + 0.5 and absf(local.x) < 0.3, "helm_you_stand_at_the_wheel_on_the_quarterdeck",
			"at %s in her frame (deck %.2f)" % [str(local), galley.deck_height()])
	await _snap("helm_galley_%s" % ("on" if helm_on else "off"))
	# W: she gathers way and sails ahead (south, the way she faces).
	var start: Vector2 = p.pos
	var input_t := 1.5
	if helm_on:
		for i in int(input_t * 60):
			p.sail(1.0, 0.0, 1.0 / 60.0)
			main._tick_boat()
		var moved: Vector2 = p.pos - start
		_check(moved.y > 30.0 and absf(moved.x) < 4.0 and p.boat_v > 40.0 and not p._moving,
			"helm_w_sails_her_ahead_you_standing", "moved %s, speed %.0f px/s" % [str(moved), p.boat_v])
		# A: to port. Facing south (0, 1), port is east (+x).
		var f0: Vector2 = p.facing
		for i in 90:
			p.sail(1.0, -1.0, 1.0 / 60.0)
			main._tick_boat()
		var turned := f0.angle_to(p.facing)
		_check(turned < -0.4 and p.facing.x > 0.3, "helm_a_turns_her_to_port", "turned %.0f degrees, now facing %s" % [rad_to_deg(turned), str(p.facing)])
		await _frames(3)
		var wheel_turned: bool = absf(galley._wheel.rotation.z) > 0.5
		_check(wheel_turned, "helm_the_wheel_turns", "%.2f rad" % galley._wheel.rotation.z)
		await _snap("helm_galley_turning")
		# S: she slows.
		var v0: float = p.boat_v
		for i in 120:
			p.sail(-1.0, 0.0, 1.0 / 60.0)
			main._tick_boat()
		_check(p.boat_v < v0 * 0.3, "helm_s_slows_her", "%.0f -> %.0f px/s" % [v0, p.boat_v])
		# Following her: you stay at the wheel as she moves.
		galley._place(0.0)
		var local2: Vector3 = galley.global_transform.affine_inverse() * p.ground_point()
		_check(Vector2(local2.x, local2.z).distance_to(Vector2(local.x, local.z)) < 0.05 and absf(local2.y - local.y) < 0.1, "helm_you_stay_at_the_wheel", "%s" % str(local2))
		main.set_first_person(true)
		await _frames(10)
		await _snap("helm_galley_first_person")
		main.set_first_person(false)
		main.zoom = 0.6
		main.cam_yaw = atan2(p.facing.x, p.facing.y) + PI + 0.5   # (from astern, to one side)
		await _frames(20)
		await _snap("helm_galley_close")
	main._leave_boat()
	# A raft.
	var raft = main._spawn_boat("raft", at + Vector2(0, 160), Vector2.RIGHT)
	p.pos = raft.pos
	main._board(raft)
	main.zoom = 0.8
	main.cam_yaw = 0.6
	await _frames(20)
	if helm_on:
		var rl: Vector3 = raft.global_transform.affine_inverse() * p.position
		_check(rl.z < -0.5 and absf(rl.x) < 0.2, "helm_raft_at_the_steering_oar", "at %s" % str(rl))
		for i in 60:
			p.sail(1.0, 1.0, 1.0 / 60.0)
			main._tick_boat()
		await _frames(3)
	await _snap("helm_raft_%s" % ("on" if helm_on else "off"))
	main._leave_boat()
