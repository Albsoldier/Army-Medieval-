## Phase 10C (GRAPHICS_PHASE_10C_VILLAGER_DAILY_ROUTINES.md): the settlers'
## day in a built village, measured and filmed. A whole game day (960 s) is
## run through the game's own village tick (main._tick_village) in steps of
## 0.05 s, no enemies about, rendering off; then frames at four times of day.
## With --villagerRoutines=0, the same before. Prints:
##   VILLAGE_DAY      per part of the day: what share of settler-time went to
##                    walking, standing, hoeing; how far they were from home
##                    and from the gathering place; destinations chosen;
##                    places given up as unreachable
##   VILLAGE_WHEAT    hoeing over the whole day (settler-seconds): the economy
##   VILLAGE_BLOCKED  a store walled in: how settlers dealt with it
##   VILLAGE_SAVE     a settler saved and loaded mid-evening: the same routine
##   VILLAGE_COST     the village tick's time for 8, 24 and 48 settlers
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/village_shots.gd [-- --villagerRoutines=0]
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Settler = preload("res://scripts/settler.gd")

var main: Node
var bench
var _dir := ""
var _centre := Vector2.ZERO
const STEP := 0.05
var _per := {}


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("village_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(1500.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("VILLAGE_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 5:
		await process_frame
	main.bench_mode = true
	main.rng.seed = 20261212
	seed(20261212)
	bench = PerfBench.new()
	bench.main = main
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main.hud._help.visible = false
	root.get_window().size = Vector2i(960, 720)
	print("VILLAGE_MODE routines=", Settler.use_routines)
	_centre = main.player.pos + Vector2(0, -260)
	bench._go(_centre + Vector2(0, 140))
	bench._build_village(_centre)
	# Twelve settlers (two to a cottage), named and dressed as the game does.
	_settle(12)
	print("VILLAGE_BUILT structures=", main.buildings.size(), " settlers=", main.settlers.size(),
		" fields=", main._fields.size())
	RenderingServer.render_loop_enabled = false
	main.process_mode = Node.PROCESS_MODE_DISABLED   # (the village is ticked here, in fixed steps)
	if OS.get_cmdline_user_args().has("--film-only"):
		main.process_mode = Node.PROCESS_MODE_INHERIT
		await _film()
		print("VILLAGE_DONE")
		quit(0)
		return
	await _day("village")
	await _wheat(3)
	# The same village with only two of its fields (another mix of places).
	var fields: Array = main._fields.duplicate()
	for i in range(2, fields.size()):
		main._remove_structure(fields[i].cell)
	main._village_timer = 0.0
	await _day("two_fields")
	await _blocked()
	await _save_load()
	await _cost()
	main.process_mode = Node.PROCESS_MODE_INHERIT
	await _film()
	print("VILLAGE_DONE")
	quit(0)


func _settle(n: int) -> void:
	var houses: Array = main.buildings.values().filter(func(b): return b.kind == "house")
	var i := 0
	while main.settlers.size() < n and not houses.is_empty():
		var h = houses[i % houses.size()]
		var spot: Vector2 = main.world.random_walkable_near(h.pos, 12.0, 40.0, main.rng)
		main._spawn_settler(main._settler_name(), main.rng.randi() % 6, spot if spot != Vector2.INF else h.pos, h.pos, Settler.MAX_HP)
		i += 1


func _no_enemies() -> void:
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9


## Runs the village from `t0` to `t1` (fractions of the day) in fixed steps,
## calling `each` after every step.
func _run_clock(t0: float, t1: float, each := Callable()) -> void:
	var t := t0
	var steps := 0
	while t < t1:
		main.clock = t * main.DAY_LENGTH
		main._tick_village(STEP)
		if each.is_valid():
			each.call(t)
		t += STEP / main.DAY_LENGTH
		steps += 1
		if steps % 400 == 0:
			await process_frame   # (lets the engine breathe; nothing else runs: the game is held)


## A whole day, from dawn: what they do in each part of it.
func _day(label: String) -> void:
	_no_enemies()
	var parts := {}
	var last_goal := {}
	var tending_total := [0.0]   # (an array: a lambda's captured locals don't write back)
	var harvests := [0]
	var growth := {}
	for f in main._fields:
		growth[f] = f.growth
	var record := func(t: float):
		var part := _part(t)
		if not parts.has(part):
			parts[part] = {"samples": 0, "walk": 0, "stand": 0, "hoe": 0, "home_dist": 0.0, "gather_dist": 0.0, "goals": 0, "gave_up": 0}
		var p: Dictionary = parts[part]
		for f in main._fields:
			if f.growth < float(growth.get(f, 0.0)) - 0.5:
				harvests[0] += 1   # (ripe, then sown again: a settler harvested it)
			growth[f] = f.growth
		var g: Vector2 = main._village_places.get("gather", Vector2.INF)
		if g == Vector2.INF:
			g = _gather_point()
		if OS.get_cmdline_user_args().has("--debug") and part == "day" and int(t * 19200.0) % 600 == 0:
			var st0 = main.settlers[0]
			var pl: Dictionary = main._village_places
			print("DBG t=%.3f period=%s goal=%s field=%s rest=%.1f fails=%d tending=%s fields=%d share=%s" % [t, st0.period, st0._goal != Vector2.INF, st0._goal_is_field, st0._rest, st0._fails, st0.tending, (pl.get("field", []) as Array).size(), pl.get("field_share", "-")])
		if OS.get_cmdline_user_args().has("--debug") and part == "day":
			for st in main.settlers:
				var k := "S%d" % main.settlers.find(st)
				var e: Array = _per.get(k, [0, 0, 0])
				e[0] += 1
				if st.tending:
					e[1] += 1
				elif not (st._moving and st._goal != Vector2.INF):
					e[2] += 1
				_per[k] = e
		for st in main.settlers:
			p["samples"] += 1
			if st.tending:
				p["hoe"] += 1
				tending_total[0] += STEP
			elif st.hidden:
				p["indoors"] = int(p.get("indoors", 0)) + 1
			elif st._moving and st._goal != Vector2.INF:
				p["walk"] += 1
			else:
				p["stand"] += 1
				var why := "between_places" if st._goal == Vector2.INF and not st._goal_is_field else \
					("on_field_resting_done" if st._goal == Vector2.INF else "goal_not_moving")
				p[why] = int(p.get(why, 0)) + 1
			p["home_dist"] += st.pos.distance_to(st.home)
			p["gather_dist"] += st.pos.distance_to(g)
			var id: int = st.get_instance_id()
			if last_goal.get(id, Vector2.INF) != st._goal and st._goal != Vector2.INF:
				p["goals"] += 1
			last_goal[id] = st._goal
	await _run_clock(0.0, 1.0, record)
	for part in ["morning", "day", "evening", "night"]:
		if not parts.has(part):
			continue
		var p: Dictionary = parts[part]
		var n := maxf(float(p["samples"]), 1.0)
		var hours: float = float(p["samples"]) / main.settlers.size() * STEP   # seconds of game time
		print("VILLAGE_DAY ", JSON.stringify({"village": label, "part": part, "game_seconds": snappedf(hours, 1.0),
			"walking": snappedf(p["walk"] / n, 0.01), "indoors": snappedf(int(p.get("indoors", 0)) / n, 0.01), "standing": snappedf(p["stand"] / n, 0.01), "hoeing": snappedf(p["hoe"] / n, 0.01),
			"avg_from_home_px": snappedf(p["home_dist"] / n, 0.1), "avg_from_gathering_px": snappedf(p["gather_dist"] / n, 0.1),
			"standing_between_places": snappedf(int(p.get("between_places", 0)) / n, 0.01),
			"standing_goal_not_moving": snappedf(int(p.get("goal_not_moving", 0)) / n, 0.01),
			"destinations_per_settler_per_min": snappedf(p["goals"] / main.settlers.size() / maxf(hours / 60.0, 0.01), 0.1)}))
	if OS.get_cmdline_user_args().has("--debug"):
		for k in _per:
			var st = main.settlers[int(k.substr(1))]
			print("PER %s hoe=%.2f stand=%.2f fails=%d home_reach=%s pos=%s home=%s" % [k, float(_per[k][1]) / _per[k][0], float(_per[k][2]) / _per[k][0], st._fails, not st._route_home().is_empty(), st.pos.snapped(Vector2.ONE), st.home.snapped(Vector2.ONE)])
		_per = {}
	print("VILLAGE_WHEAT ", JSON.stringify({"village": label, "hoeing_settler_seconds_per_day": snappedf(tending_total[0], 1.0),
		"harvests_per_day": harvests[0], "wheat_per_day": harvests[0] * main.Structure.FIELD_YIELD,
		"settlers": main.settlers.size(), "fields": main._fields.size()}))


## The wheat over `days` whole days in a row (a field that ripens at night
## waits for the morning: one day alone can be short or long by a harvest).
func _wheat(days: int) -> void:
	_no_enemies()
	var harvests := [0]
	var growth := {}
	for f in main._fields:
		growth[f] = f.growth
	var count := func(_t: float):
		for f in main._fields:
			if f.growth < float(growth.get(f, 0.0)) - 0.5:
				harvests[0] += 1
			growth[f] = f.growth
	for d in days:
		await _run_clock(0.0, 1.0, count)
	print("VILLAGE_WHEAT_DAYS ", JSON.stringify({"days": days, "harvests": harvests[0],
		"wheat": harvests[0] * main.Structure.FIELD_YIELD, "wheat_per_day": snappedf(float(harvests[0] * main.Structure.FIELD_YIELD) / days, 0.1),
		"fields": main._fields.size(), "settlers": main.settlers.size()}))


## The same parts of the day as the routine (without each settler's shift).
func _part(t: float) -> String:
	if t >= Settler.NIGHT_END or t < Settler.MORNING_END:
		return "morning"
	if t < Settler.DAY_END:
		return "day"
	if t < Settler.EVENING_END:
		return "evening"
	return "night"


## Where the routine gathers them (also measured before 10C, for comparison).
func _gather_point() -> Vector2:
	return main._routine_places().get("gather", Vector2.INF)


## A store walled in (no way to it): over a working day, how often settlers
## set out for it, how they give up, and whether anyone gets stuck.
func _blocked() -> void:
	# Clear ground for it near the village (searched outward).
	var c0 := Vector2i(-99999, 0)
	for r in range(6, 30):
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
	if c0.x == -99999:
		print("VILLAGE_BLOCKED ", JSON.stringify({"skipped": "no clear ground for the walled-in chest"}))
		return
	var chest = main._add_structure("chest", c0)
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			if maxi(absi(dx), absi(dy)) == 2:
				main._add_structure("stone_wall", c0 + Vector2i(dx, dy))
	main._village_timer = 0.0
	var tries := [0]
	var stuck_max := [0.0]
	var stuck := {}
	var watch := func(_t: float):
		for st in main.settlers:
			var id: int = st.get_instance_id()
			if st._goal != Vector2.INF and st._goal.distance_to(chest.pos) < 30.0:
				if not stuck.has(id):
					tries[0] += 1
				stuck[id] = float(stuck.get(id, 0.0)) + STEP
				stuck_max[0] = maxf(stuck_max[0], stuck[id])
			else:
				stuck.erase(id)
	await _run_clock(0.15, 0.50, watch)
	print("VILLAGE_BLOCKED ", JSON.stringify({"set_out_for_the_walled_chest": tries[0],
		"longest_spent_on_it_s": snappedf(stuck_max[0], 0.1), "game_seconds": snappedf(0.35 * main.DAY_LENGTH, 1.0)}))
	main._remove_structure(c0)
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			if maxi(absi(dx), absi(dy)) == 2:
				main._remove_structure(c0 + Vector2i(dx, dy))
	main._village_timer = 0.0


## A settler saved mid-evening (the game's own save row) and made again from
## it: the same routine from where the clock is.
func _save_load() -> void:
	main.clock = 0.61 * main.DAY_LENGTH
	await _run_clock(0.61, 0.62)
	var rows: Array = main._export_settlers()
	var st = main.settlers[0]
	var row: Array = rows[0]
	var period_before: String = st.period
	var copy = main._spawn_settler(str(row[0]), int(row[1]), Vector2(float(row[2]), float(row[3])),
		Vector2(float(row[4]), float(row[5])), float(row[6]))
	await process_frame
	await _run_clock(0.62, 0.625)
	print("VILLAGE_SAVE ", JSON.stringify({"row_fields": row.size(), "period_before": period_before, "period_after_load": copy.period,
		"same_home": copy.home == st.home}))
	main.settlers.erase(copy)
	copy.queue_free()


## The village tick's cost: 8, 24 and 48 settlers, working day and evening.
func _cost() -> void:
	var out := {}
	for n in [8, 24, 48]:
		while main.settlers.size() > n:
			var s = main.settlers.pop_back()
			s.queue_free()
		_settle(n)
		for at in [0.3, 0.62]:
			main.clock = at * main.DAY_LENGTH
			for i in 40:
				main._tick_village(1.0 / 60.0)
			var best := INF
			for rep in 3:
				var t0 := Time.get_ticks_usec()
				for k in 60:
					main._tick_village(1.0 / 60.0)
				best = minf(best, (Time.get_ticks_usec() - t0) / 60.0 / 1000.0)
			out["%d_settlers_%s_ms" % [n, "day" if at < 0.58 else "evening"]] = snappedf(best, 0.001)
	print("VILLAGE_COST ", JSON.stringify(out))
	while main.settlers.size() > 12:
		var s = main.settlers.pop_back()
		s.queue_free()


## Frames of the village at the four parts of the day (the village run a
## while into each first, at real speed).
func _film() -> void:
	# Close in on the village's middle (its fields and gathering place), from the south-east.
	main.zoom = 1.25
	main.cam_yaw = deg_to_rad(30.0)
	var places: Dictionary = main._routine_places()
	var look: Vector2 = places["gather"] if places["gather"] != Vector2.INF else _centre
	for f in places["field"]:
		look += f
	look /= 1.0 + places["field"].size()
	bench._go(look)
	main.player.visible = false   # (the camera on the village, not on you)
	for part in [["morning", 0.03], ["day", 0.3], ["evening", 0.63], ["night", 0.78]]:
		main.process_mode = Node.PROCESS_MODE_DISABLED
		await _run_clock(part[1] - 0.04, part[1])
		main.clock = float(part[1]) * main.DAY_LENGTH
		main._update_lighting()
		main.process_mode = Node.PROCESS_MODE_INHERIT
		RenderingServer.render_loop_enabled = true
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_dir.path_join("%s.png" % part[0]))
		RenderingServer.render_loop_enabled = false
	# Where everyone is, part by part (a plan, north up): positions as JSON.
	var plan := {}
	for part in [["morning", 0.04], ["day", 0.32], ["evening", 0.645], ["night", 0.8]]:
		main.process_mode = Node.PROCESS_MODE_DISABLED
		await _run_clock(float(part[1]) - 0.03, float(part[1]))
		var here := []
		for st in main.settlers:
			here.append([snappedf(st.pos.x, 0.1), snappedf(st.pos.y, 0.1), snappedf(st.home.x, 0.1), snappedf(st.home.y, 0.1), st.tending, st.hidden])
		plan[part[0]] = here
	var buildings := []
	for b in main.buildings.values():
		buildings.append([b.kind, snappedf(b.pos.x, 0.1), snappedf(b.pos.y, 0.1)])
	var f := FileAccess.open(_dir.path_join("plan.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"settlers": plan, "buildings": buildings,
		"gather": [main._routine_places()["gather"].x, main._routine_places()["gather"].y]}))
	main.process_mode = Node.PROCESS_MODE_INHERIT
