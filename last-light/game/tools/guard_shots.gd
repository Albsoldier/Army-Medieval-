## Phase 10D (GRAPHICS_PHASE_10D_GUARD_PATROL_SYSTEMS.md): soldiers on guard
## in a built village (its archer tower, gates and barracks), measured and
## filmed. The game runs as in play (rendering off between captured frames, the
## game held still while one is drawn). With --guardPatrol=0, the same before.
## Prints GUARD_RESULT per scenario, GUARD_COST, GUARD_DONE.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/guard_shots.gd [-- --guardPatrol=0]
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Wolf = preload("res://scripts/wolf.gd")
const Soldier = preload("res://scripts/soldier.gd")

var main: Node
var bench
var _dir := ""
var _centre := Vector2.ZERO
var _frames := []


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("guard_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(1500.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("GUARD_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 5:
		await process_frame
	main.bench_mode = true
	main.rng.seed = 20261213
	seed(20261213)
	bench = PerfBench.new()
	bench.main = main
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main.hud._help.visible = false
	root.get_window().size = Vector2i(960, 720)
	_centre = main.player.pos + Vector2(0, -260)
	bench._go(_centre)
	bench._build_village(_centre)
	var kinds := {}
	for b in main.buildings.values():
		kinds[b.kind] = int(kinds.get(b.kind, 0)) + 1
	print("GUARD_MODE patrol=", Soldier.use_patrol, " village=", JSON.stringify(kinds))
	RenderingServer.render_loop_enabled = false
	await _on_duty()
	await _threat()
	await _blocked_waypoint()
	await _save_load()
	await _cost()
	await _film()
	print("GUARD_DONE")
	quit(0)


func _day() -> void:
	main.clock = main.DAY_LENGTH * 0.3
	main.wolf_spawn_timer = 1e9


## n soldiers on guard at the village's middle (as T does with you there).
func _guard(n: int) -> void:
	for so in main.soldiers.duplicate():
		so.queue_free()
	main.soldiers.clear()
	bench._go(_centre)
	var kinds := ["legionary", "legionary", "archer", "legionary", "centurion", "legionary", "archer", "legionary"]
	for i in n:
		var spot: Vector2 = main.world.random_walkable_near(_centre, 16.0, 60.0, main.rng)
		main._spawn_soldier(spot if spot != Vector2.INF else _centre, -1.0, "guard", _centre, kinds[i % kinds.size()])
	main._reassign_slots()


func _play(seconds: float, each := Callable(), capture := 0.0) -> void:
	var t := 0.0
	var next_cap := 0.0
	while t < seconds:
		if each.is_valid():
			each.call()
		main.player.health = 100.0
		await process_frame
		t += main.get_process_delta_time()
		if capture > 0.0 and t >= next_cap:
			next_cap += capture
			await _capture()


func _capture() -> void:
	main.process_mode = Node.PROCESS_MODE_DISABLED
	var clock: float = main.clock
	main.clock = main.DAY_LENGTH * 0.32
	main._update_lighting()
	RenderingServer.render_loop_enabled = true
	await process_frame
	await RenderingServer.frame_post_draw
	_frames.append(root.get_texture().get_image())
	RenderingServer.render_loop_enabled = false
	await process_frame
	main.clock = clock
	main.process_mode = Node.PROCESS_MODE_INHERIT


## Ten soldiers on guard for 60 s, no enemies: where they stand, how they look
## about, how the patrol goes.
func _on_duty() -> void:
	_day()
	_guard(10)
	await _play(5.0, _day)   # (into place)
	var samples := [0]
	var standing := [0]
	var at_post := [0]
	var overlaps := [0]
	var turns := [0.0]
	var walked := [0.0]
	var walked_p := [0.0]
	var waypoints := [0]
	var last := {}
	var last_face := {}
	var last_wp := {}
	var each := func():
		_day()
		var list: Array = main.soldiers.filter(func(s): return not s.dead)
		for i in list.size():
			var s = list[i]
			samples[0] += 1
			if not s._moving:
				standing[0] += 1
			if s.guard_post != Vector2.INF and s.pos.distance_to(s.guard_post) < 9.0:
				at_post[0] += 1
			var id: int = s.get_instance_id()
			if last.has(id):
				if s.patrol_route.is_empty():
					walked[0] += s.pos.distance_to(last[id])
				else:
					walked_p[0] += s.pos.distance_to(last[id])
			last[id] = s.pos
			if last_face.has(id):
				turns[0] += absf((last_face[id] as Vector2).angle_to(s.facing))
			last_face[id] = s.facing
			if not s.patrol_route.is_empty():
				if last_wp.has(id) and last_wp[id] != s.patrol_i:
					waypoints[0] += 1
				last_wp[id] = s.patrol_i
			for j in range(i + 1, list.size()):
				if s.pos.distance_to(list[j].pos) < 6.0:
					overlaps[0] += 1
	_frames = []
	await _play(60.0, each, 7.5)
	var n := maxf(float(samples[0]), 1.0)
	var guards: int = main.soldiers.size()
	var posts := {}
	var patrollers := 0
	for s in main.soldiers:
		if s.guard_post != Vector2.INF:
			posts[Vector2i(s.guard_post)] = true
		if not s.patrol_route.is_empty():
			patrollers += 1
	print("GUARD_RESULT ", JSON.stringify({"scenario": "on_duty", "guards": guards, "seconds": 60,
		"standing_share": snappedf(standing[0] / n, 0.01), "at_their_post_share": snappedf(at_post[0] / n, 0.01),
		"posts_used": posts.size(), "patrollers": patrollers, "patrol_waypoints_reached_per_patroller_per_min": snappedf(float(waypoints[0]) / maxf(patrollers, 1), 0.1),
		"overlap_pairs_per_frame": snappedf(overlaps[0] / maxf(n / guards, 1.0), 0.02),
		"look_turn_deg_per_guard_per_s": snappedf(rad_to_deg(turns[0]) / guards / 60.0, 0.1),
		"walked_px_per_min_standing_guards": snappedf(walked[0] / maxf(guards - patrollers, 1), 1.0),
		"walked_px_per_min_patrollers": snappedf(walked_p[0] / maxf(patrollers, 1), 1.0)}))
	_save_strip("on_duty")
	_plan("on_duty")


## Wolves come at the village by night: the guards go for them (as before:
## the same targets, chase and blows), and afterwards back to their posts.
func _threat() -> void:
	_guard(10)
	_day()
	await _play(5.0, _day)
	var night := func():
		main.clock = main.DAY_LENGTH * 0.75
		main.wolf_spawn_timer = 1e9
	var wolves := []
	for i in 4:
		var w = Wolf.new()
		w.world = main.world
		w.pos = _centre + Vector2.from_angle(i * TAU / 4.0 + 0.4) * 150.0
		main.entities.add_child(w)
		main.wolves.append(w)
		wolves.append(w)
	var engaged_max := [0]
	var t := [0.0]
	var cleared := [-1.0]
	var back_at := [-1.0]
	var watch := func():
		night.call()
		t[0] += main.get_process_delta_time()
		var e := 0
		for s in main.soldiers:
			if s._engaged:
				e += 1
		engaged_max[0] = maxi(engaged_max[0], e)
		if cleared[0] < 0.0 and main.wolves.filter(func(w): return is_instance_valid(w) and not w.dead).is_empty():
			cleared[0] = t[0]
		# Back in place: every guard with a place to stand within 9 px of it
		# (patrollers are back on their rounds), timed from the last wolf's fall.
		if cleared[0] >= 0.0 and back_at[0] < 0.0:
			var gap := 0.0
			for s in main.soldiers:
				if s.patrol_route.is_empty():
					gap = maxf(gap, s.slot_gap)
			if gap < 9.0:
				back_at[0] = t[0] - cleared[0]
	_frames = []
	await _play(25.0, watch, 3.0)
	print("GUARD_RESULT ", JSON.stringify({"scenario": "threat", "wolves": 4, "most_guards_engaged": engaged_max[0],
		"wolves_cleared_after_s": snappedf(cleared[0], 0.1) if cleared[0] >= 0.0 else "not in 25 s",
		"soldiers_left": main.soldiers.filter(func(s): return not s.dead).size(),
		"standing_guards_back_in_place_s_after_the_last_wolf": snappedf(back_at[0], 0.1) if back_at[0] >= 0.0 else "not within the 25 s"}))
	_save_strip("threat")


## A patrol with a waypoint walled off: it gives that one up and goes on.
func _blocked_waypoint() -> void:
	if not Soldier.use_patrol:
		print("GUARD_RESULT ", JSON.stringify({"scenario": "blocked_waypoint", "skipped": "no patrols with --guardPatrol=0"}))
		return
	_guard(10)
	_day()
	await _play(4.0, _day)
	var p = null
	for s in main.soldiers:
		if not s.patrol_route.is_empty():
			p = s
	if p == null:
		print("GUARD_RESULT ", JSON.stringify({"scenario": "blocked_waypoint", "skipped": "no patroller"}))
		return
	# A waypoint walled in with stone, put into its route (as if a post's ground were enclosed).
	var c0 := Vector2i(-99999, 0)
	for r in range(8, 30):
		for k in 16:
			var c: Vector2i = main.world.cell_of(_centre + Vector2.from_angle(k * TAU / 16.0) * r * 16.0)
			var ok := true
			for dx in range(-2, 3):
				for dy in range(-2, 3):
					if not main.world.can_build(c + Vector2i(dx, dy)):
						ok = false
			if ok:
				c0 = c
				break
		if c0.x != -99999:
			break
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			if maxi(absi(dx), absi(dy)) == 2:
				main._add_structure("stone_wall", c0 + Vector2i(dx, dy))
	var walled: Vector2 = main.world.cell_center(c0)
	main._guard_timer = 1e9   # (keep this route: no re-planning during the test)
	var route: Array = p.patrol_route.duplicate()
	route.insert(1, walled)
	p.patrol_route = route
	p.patrol_i = 1
	var t := [0.0]
	var left := [-1.0]
	var visits := [0]
	var last_i := [1]
	var each := func():
		_day()
		t[0] += main.get_process_delta_time()
		if left[0] < 0.0 and p.patrol_i != 1:
			left[0] = t[0]
		if p.patrol_i != last_i[0]:
			visits[0] += 1
			last_i[0] = p.patrol_i
	await _play(45.0, each)
	print("GUARD_RESULT ", JSON.stringify({"scenario": "blocked_waypoint", "gave_up_on_it_after_s": snappedf(left[0], 0.1),
		"waypoints_after_in_45s": visits[0], "route_size": route.size()}))
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			if maxi(absi(dx), absi(dy)) == 2:
				main._remove_structure(c0 + Vector2i(dx, dy))
	main._guard_timer = 0.0


## The soldiers saved (the game's own rows) and made again from them: the same
## posts and patrols, worked out again from the guard point and the buildings.
func _save_load() -> void:
	_guard(10)
	_day()
	await _play(4.0, _day)
	var rows: Array = main._export_soldiers()
	var before := []
	for s in main.soldiers:
		before.append([s.soldier_name, s.guard_post, s.patrol_route.size()])
	for so in main.soldiers.duplicate():
		so.queue_free()
	main.soldiers.clear()
	for row in rows:
		var extra: Dictionary = row[6]
		main._spawn_soldier(Vector2(float(row[0]), float(row[1])), float(row[2]), str(row[3]),
			Vector2(float(row[4]), float(row[5])), str(extra["k"]), str(extra["n"]), int(extra["x"]))
	main._reassign_slots()
	await _play(1.0, _day)
	var same := 0
	for b in before:
		for s in main.soldiers:
			if s.soldier_name == b[0] and s.guard_post == b[1] and s.patrol_route.size() == b[2]:
				same += 1
	print("GUARD_RESULT ", JSON.stringify({"scenario": "save_load", "row_fields": (rows[0] as Array).size(),
		"soldiers": rows.size(), "same_post_or_patrol_after_reload": same}))


## The army's tick with 10, 30 and 60 soldiers on guard, and the planning alone.
func _cost() -> void:
	var out := {}
	for n in [10, 30, 60]:
		_guard(n)
		_day()
		for i in 120:
			main._tick_army(1.0 / 60.0)
		var best := INF
		for rep in 3:
			var t0 := Time.get_ticks_usec()
			for k in 60:
				main._tick_army(1.0 / 60.0)
			best = minf(best, (Time.get_ticks_usec() - t0) / 60.0 / 1000.0)
		out["%d_guards_tick_ms" % n] = snappedf(best, 0.001)
		if Soldier.use_patrol:
			var t1 := Time.get_ticks_usec()
			for k in 20:
				main._plan_guard_duty()
			out["%d_guards_plan_ms_every_3s" % n] = snappedf((Time.get_ticks_usec() - t1) / 20.0 / 1000.0, 0.001)
	print("GUARD_COST ", JSON.stringify(out))


## Frames: the village from above-ish, guards on duty.
func _film() -> void:
	_guard(12)
	_day()
	main.zoom = 1.9
	main.cam_yaw = deg_to_rad(20.0)
	main.player.visible = false
	_frames = []
	await _play(16.0, _day, 4.0)
	_save_strip("film")
	main.player.visible = true


func _save_strip(name: String) -> void:
	if _frames.is_empty():
		return
	var fw: int = _frames[0].get_width()
	var fh: int = _frames[0].get_height()
	var w := fw * 2 / 3
	var h := fh * 2 / 3
	var cols := mini(_frames.size(), 4)
	var rows := int(ceil(_frames.size() / float(cols)))
	var strip := Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
	for i in _frames.size():
		var f: Image = _frames[i]
		f.convert(Image.FORMAT_RGBA8)
		strip.blit_rect(f, Rect2i((fw - w) / 2, (fh - h) / 2, w, h), Vector2i((i % cols) * w, (i / cols) * h))
	strip.save_png(_dir.path_join(name + ".png"))
	_frames = []


## Where everyone is (and posts and routes), as JSON for a plan.
func _plan(name: String) -> void:
	var out := {"centre": [_centre.x, _centre.y], "buildings": [], "soldiers": []}
	for b in main.buildings.values():
		out["buildings"].append([b.kind, b.pos.x, b.pos.y])
	for s in main.soldiers:
		var route := []
		for w in s.patrol_route:
			route.append([w.x, w.y])
		out["soldiers"].append({"pos": [s.pos.x, s.pos.y], "kind": s.kind, "facing": [s.facing.x, s.facing.y],
			"post": [s.guard_post.x, s.guard_post.y] if s.guard_post != Vector2.INF else null, "route": route})
	var f := FileAccess.open(_dir.path_join(name + "_plan.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
