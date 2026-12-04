## Phase 10A (GRAPHICS_PHASE_10A_SOLDIER_FORMATIONS.md): soldier formations
## and group movement in the running game, measured and filmed. You (the
## leader) are walked along routes by the game's own movement keys; the army
## does what it does in play. Each scenario records, every frame:
##   gap       how far soldiers are from their places (average, pixels)
##   overlaps  pairs of soldiers closer than 6 pixels (crowding, crossing)
##   jumps     a soldier moved faster than anyone walks (300 px/s) in a frame (snapping, teleports)
##   flips     a moving soldier turned more than 120 degrees between frames (jitter)
##   stuck     soldiers still more than 80 pixels from their place at the end
## and the time the army's AI takes (main._tick_army). Rendering is switched
## off between captured frames, so the game runs at a normal frame rate on a
## software renderer.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/formation_shots.gd [-- --formations=0] [--only=a,b]
## Images (strips of frames, and top-down traces as JSON) go to $SHOT_DIR.
## Prints FORM_RESULT (one per scenario), FORM_AI (AI cost), FORM_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Wolf = preload("res://scripts/wolf.gd")
const Soldier = preload("res://scripts/soldier.gd")

var main: Node
var bench
var _dir := ""
var _only := []
var _open := Vector2.ZERO     # a clear stretch of ground
var _forest := Vector2.ZERO   # among trees
var _traces := {}


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("formation_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.trim_prefix("--only=").split(",")
	create_timer(2400.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 5:
		await process_frame
	main.bench_mode = true
	main.rng.seed = 20261210
	seed(20261210)
	bench = PerfBench.new()
	bench.main = main
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main.hud._help.visible = false
	root.get_window().size = Vector2i(960, 720)
	main.player.health = 100.0
	_find_ground()
	print("FORM_MODE formations=", Soldier.use_formations, " list=", Soldier.FORMATIONS, " open=", _open, " forest=", _forest)
	RenderingServer.render_loop_enabled = false
	for shape in Soldier.FORMATIONS:
		await _scenario("route_" + shape.replace(" ", "_"), _route.bind(shape))
	await _scenario("turn_on_spot", _turn_on_spot)
	await _scenario("change_while_moving", _change_while_moving)
	await _scenario("regroup", _regroup)
	await _scenario("march", _march)
	await _scenario("forest", _forest_route)
	await _scenario("combat", _combat)
	await _scenario("village", _village)
	await _scenario("large_100", _large)
	if _only.is_empty() or "ai_cost" in _only:
		await _ai_cost()
	var f := FileAccess.open(_dir.path_join("traces.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(_traces))
	print("FORM_DONE")
	quit(0)


# ---------- Ground ----------

## A clear stretch near the start (for the routes) and a wooded one.
func _find_ground() -> void:
	var w = main.world
	var start: Vector2 = main.player.pos
	var best_open := -1.0
	var best_forest := -1.0
	for r in range(0, 2400, 160):
		for k in 12:
			var c: Vector2 = start + Vector2.from_angle(k * TAU / 12.0) * r
			var land := 0
			var trees := 0
			var n := 0
			for dx in range(-14, 15, 2):
				for dy in range(-14, 15, 2):
					var cell: Vector2i = w.cell_of(c + Vector2(dx, dy) * 16.0)
					n += 1
					if w.is_walkable(c + Vector2(dx, dy) * 16.0):
						land += 1
					elif w.is_land(cell) and w.prop_type(cell) == "tree":
						trees += 1
			var land_share := float(land + trees) / n
			if land_share < 0.97:
				continue
			var tree_share := float(trees) / n
			var open_score := 1.0 - tree_share - r / 20000.0
			if land == n and open_score > best_open:
				best_open = open_score
				_open = c
			var forest_score := 1.0 - absf(tree_share - 0.16) - r / 20000.0
			if tree_share > 0.08 and forest_score > best_forest:
				best_forest = forest_score
				_forest = c
	if best_open < 0.0:
		_open = start
	if best_forest < 0.0:
		_forest = start


# ---------- Running a scenario ----------

var _frames := []
var _rec := {}


func _scenario(name: String, fn: Callable) -> void:
	if not _only.is_empty() and not name in _only:
		return
	_frames = []
	_rec = {"name": name, "frames": 0, "gap_sum": 0.0, "gap_max_avg": 0.0, "overlaps": 0, "jumps": 0, "flips": 0,
		"moves": 0, "trace": [], "extra": {}}
	_last_pos = {}
	_last_dir = {}
	await fn.call()
	var n := maxi(int(_rec["frames"]), 1)
	var stuck := 0
	for s in main.soldiers:
		if not s.dead and s.slot_gap > 80.0:
			stuck += 1
	var out := {"scenario": name, "soldiers": main.soldiers.size(), "frames": _rec["frames"],
		"gap_avg": snappedf(float(_rec["gap_sum"]) / n, 0.1), "gap_worst_frame": snappedf(_rec["gap_max_avg"], 0.1),
		"overlap_pairs_per_frame": snappedf(float(_rec["overlaps"]) / n, 0.01),
		"jumps": _rec["jumps"], "flips_per_1000_moves": snappedf(1000.0 * float(_rec["flips"]) / maxf(float(_rec["moves"]), 1.0), 0.1),
		"stuck_at_end": stuck}
	out.merge(_rec["extra"])
	print("FORM_RESULT ", JSON.stringify(out))
	_traces[name] = _rec["trace"]
	_save_strip(name)
	await _reset()


func _reset() -> void:
	for so in main.soldiers.duplicate():
		so.queue_free()
	main.soldiers.clear()
	main.selected.clear()
	main.marches.clear()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	_release()
	main.formation = "line"
	await process_frame


func _army(n: int, at: Vector2, shape: String) -> void:
	bench._go(at)
	main.army_trail.clear()
	main.formation = shape
	var kinds := ["centurion", "legionary", "legionary", "legionary", "legionary", "archer", "legionary", "legionary", "cavalry", "legionary"]
	for i in n:
		var spot: Vector2 = main.world.random_walkable_near(at, 16.0, 70.0, main.rng)
		main._spawn_soldier(spot if spot != Vector2.INF else at, -1.0, "follow", at, kinds[i % kinds.size()])
	main._reassign_slots()


## Measures this frame (call once a frame).
var _last_pos := {}
var _last_dir := {}


func _measure() -> void:
	_rec["frames"] = int(_rec["frames"]) + 1
	var gap := 0.0
	var alive := 0
	var grid := {}
	for s in main.soldiers:
		if s.dead:
			continue
		alive += 1
		gap += s.slot_gap
		var id: int = s.get_instance_id()
		if _last_pos.has(id):
			var step: Vector2 = s.pos - _last_pos[id]
			# Faster than any soldier walks in this frame's time (cavalry at a run,
			# caught up, nudged: 300 px/s): a snap or a teleport.
			if step.length() > 300.0 * main.get_process_delta_time() + 3.0:
				_rec["jumps"] = int(_rec["jumps"]) + 1
				if OS.get_cmdline_user_args().has("--debug"):
					print("JUMP %.1f px kind=%s gap=%.1f settled=%s engaged=%s" % [step.length(), s.kind, s.slot_gap, s._settled, s._engaged])
			if step.length() > 0.3:
				_rec["moves"] = int(_rec["moves"]) + 1
				if _last_dir.has(id) and (_last_dir[id] as Vector2).dot(step.normalized()) < -0.5:
					_rec["flips"] = int(_rec["flips"]) + 1
				_last_dir[id] = step.normalized()
		_last_pos[id] = s.pos
		var c := Vector2i(floori(s.pos.x / 8.0), floori(s.pos.y / 8.0))
		if not grid.has(c):
			grid[c] = []
		grid[c].append(s.pos)
	var overlaps := 0
	for c in grid:
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var other: Vector2i = c + Vector2i(dx, dy)
				if not grid.has(other) or other < c:
					continue
				for a in grid[c]:
					for b in grid[other]:
						if other == c and a >= b:
							continue
						if (a as Vector2).distance_to(b) < 6.0:
							overlaps += 1
	_rec["overlaps"] = int(_rec["overlaps"]) + overlaps
	if alive > 0:
		_rec["gap_sum"] = float(_rec["gap_sum"]) + gap / alive
		_rec["gap_max_avg"] = maxf(float(_rec["gap_max_avg"]), gap / alive)
	if int(_rec["frames"]) % 6 == 0:
		var snap := [[snappedf(main.player.pos.x, 0.1), snappedf(main.player.pos.y, 0.1)]]
		for s in main.soldiers:
			snap.append([snappedf(s.pos.x, 0.1), snappedf(s.pos.y, 0.1), s.kind[0]])
		(_rec["trace"] as Array).append(snap)


## Runs the game for `seconds`, measuring; `steer` (optional) is called each
## frame first; a frame is captured every `capture` seconds (0: none).
func _play(seconds: float, steer := Callable(), capture := 0.0) -> void:
	var t := 0.0
	var next_cap := 0.0
	while t < seconds:
		if steer.is_valid():
			steer.call()
		await process_frame
		t += main.get_process_delta_time()   # (game time: a drawn frame is a long one)
		_measure()
		if capture > 0.0 and t >= next_cap:
			next_cap += capture
			await _capture()


func _capture() -> void:
	# The game is held still while a frame is drawn (a drawn frame takes long on
	# a software renderer: the army mustn't take one long stride in it).
	main.process_mode = Node.PROCESS_MODE_DISABLED
	main.clock = main.DAY_LENGTH * 0.32
	RenderingServer.render_loop_enabled = true
	await process_frame
	await RenderingServer.frame_post_draw
	_frames.append(root.get_texture().get_image())
	RenderingServer.render_loop_enabled = false
	await process_frame   # (the frame after a drawn one is long too)
	main.process_mode = Node.PROCESS_MODE_INHERIT
	_last_pos = {}
	_last_dir = {}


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


# ---------- Walking you (the leader) ----------

var _route_pts := []
var _route_i := 0
var _route_stall := 0.0
var _route_last := Vector2.ZERO


func _walk(points: Array) -> void:
	_route_pts = points
	_route_i = 0
	_route_stall = 0.0
	_route_last = main.player.pos


## Presses the movement keys toward the next point of the route (the camera
## faces north, so up is up); releases them when the route is done.
func _steer() -> void:
	var p = main.player
	if _route_i >= _route_pts.size():
		_release()
		return
	var to: Vector2 = _route_pts[_route_i] - p.pos
	if to.length() < 6.0:
		_route_i += 1
		_route_stall = 0.0
		return
	if p.pos.distance_to(_route_last) < 0.2:
		_route_stall += 1.0 / 60.0
		if _route_stall > 2.0:
			_route_i += 1   # (blocked: on to the next point)
			_route_stall = 0.0
	_route_last = p.pos
	var d := to.normalized()
	_press("move_right", maxf(d.x, 0.0))
	_press("move_left", maxf(-d.x, 0.0))
	_press("move_down", maxf(d.y, 0.0))
	_press("move_up", maxf(-d.y, 0.0))


func _press(action: String, strength: float) -> void:
	if strength > 0.05:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _release() -> void:
	for a in ["move_right", "move_left", "move_up", "move_down"]:
		Input.action_release(a)


func _done_walking() -> bool:
	return _route_i >= _route_pts.size()


# ---------- Scenarios ----------

## Twenty soldiers following you round a route with turns (north, east, south,
## back west), then you stop.
func _route(shape: String) -> void:
	_army(20, _open, shape)
	main.cam_yaw = 0.0
	main.zoom = 1.6
	await _play(1.5)
	var o := _open
	_walk([o + Vector2(0, -200), o + Vector2(200, -200), o + Vector2(200, 40), o + Vector2(-60, 40)])
	await _play(10.0, _steer, 1.4)
	_release()
	await _play(4.0, Callable(), 2.0)
	_rec["extra"] = {"formation": shape}


## You stand still and turn round: the army should not swing round you.
func _turn_on_spot() -> void:
	_army(20, _open, "line")
	main.zoom = 1.6
	_walk([_open + Vector2(0, -60)])
	await _play(3.0, _steer)
	_release()
	await _play(4.0)
	var before := {}
	for s in main.soldiers:
		before[s] = s.pos
	main.player.facing = Vector2.DOWN   # turned round, not walking
	await _play(4.0, func(): main.player.facing = Vector2.DOWN, 1.3)
	var moved := 0.0
	for s in main.soldiers:
		moved += s.pos.distance_to(before[s])
	_rec["extra"] = {"avg_moved_after_turning_px": snappedf(moved / main.soldiers.size(), 0.1)}


## Walking east, the formation changed twice on the way (Z).
func _change_while_moving() -> void:
	_army(20, _open + Vector2(-150, 0), "line")
	main.zoom = 1.6
	await _play(1.5)
	_walk([_open + Vector2(250, 0)])
	await _play(1.2, _steer)
	main._cycle_formation()
	await _play(1.6, _steer, 0.8)
	main._cycle_formation()
	await _play(1.6, _steer, 0.8)
	_release()
	await _play(3.0, Callable(), 1.5)
	_rec["extra"] = {"formations_seen": main.formation}


## Soldiers scattered 100-250 pixels away: how long until they've formed up.
func _regroup() -> void:
	_army(20, _open, "line")
	main.zoom = 1.6
	await _play(3.0)
	for s in main.soldiers:
		var spot: Vector2 = main.world.random_walkable_near(_open, 100.0, 250.0, main.rng)
		if spot != Vector2.INF:
			s.pos = spot
	var t := 0.0
	var formed := -1.0
	while t < 12.0:
		await process_frame
		t += main.get_process_delta_time()   # (game time: a drawn frame is a long one)
		_measure()
		var gap := 0.0
		for s in main.soldiers:
			gap += s.slot_gap
		if formed < 0.0 and gap / main.soldiers.size() < 12.0:
			formed = t
		if OS.get_cmdline_user_args().has("--debug") and int(_rec["frames"]) % 40 == 0:
			print("REGROUP t=%.2f gap=%.1f s0=%s home_gap=%.1f" % [t, gap / main.soldiers.size(), main.soldiers[0].pos, main.soldiers[0].slot_gap])
		if int(_rec["frames"]) % 50 == 0 and _frames.size() < 8:
			await _capture()
	_rec["extra"] = {"seconds_to_form_up": snappedf(formed, 0.1) if formed >= 0.0 else "not within 12 s"}


## Sent somewhere 320 pixels off (selected, middle-click): marching there.
func _march() -> void:
	_army(20, _open + Vector2(0, 160), "line")
	main.zoom = 1.8
	await _play(3.0)
	main._set_selection(main.soldiers.duplicate())
	main._order_to(_open + Vector2(0, -160))
	main._set_selection([])
	var spread_max := 0.0
	var arrive := -1.0
	var t := 0.0
	while t < 14.0:
		await process_frame
		t += main.get_process_delta_time()   # (game time: a drawn frame is a long one)
		_measure()
		var c := Vector2.ZERO
		for s in main.soldiers:
			c += s.pos
		c /= main.soldiers.size()
		var spread := 0.0
		for s in main.soldiers:
			spread = maxf(spread, s.pos.distance_to(c))
		if t > 0.5:
			spread_max = maxf(spread_max, spread)
		if arrive < 0.0 and c.distance_to(_open + Vector2(0, -160)) < 30.0:
			var gap := 0.0
			for s in main.soldiers:
				gap += s.slot_gap
			if gap / main.soldiers.size() < 12.0:
				arrive = t
		if int(_rec["frames"]) % 60 == 0 and _frames.size() < 8:
			main.player.pos = c + Vector2(0, 40)   # (the camera goes with them)
			await _capture()
	_rec["extra"] = {"max_spread_on_the_march_px": snappedf(spread_max, 0.1), "seconds_to_arrive_formed": snappedf(arrive, 0.1) if arrive >= 0.0 else "not within 14 s"}


## Twenty soldiers following you through trees.
func _forest_route() -> void:
	_army(20, _forest, "column" if "column" in Soldier.FORMATIONS else "line")
	main.zoom = 1.6
	await _play(1.5)
	var o := _forest
	_walk([o + Vector2(0, -180), o + Vector2(180, -180), o + Vector2(180, 60)])
	await _play(9.0, _steer, 1.5)
	_release()
	await _play(5.0, Callable(), 2.5)
	_rec["extra"] = {"formation": main.formation}


## Wolves (held where they are) round a following army: the soldiers break
## off to fight them; the damage they do is counted (each wolf's last known
## health: one the game removes is counted as it last was).
func _combat() -> void:
	_army(20, _open, "line")
	main.zoom = 1.6
	await _play(3.0)
	var wolves := []
	var last_hp := []
	for i in 5:
		var wolf = Wolf.new()
		wolf.world = main.world
		wolf.pos = _open + Vector2(-80 + i * 40, 60 + (i % 2) * 20)
		main.entities.add_child(wolf)
		wolf.hp = 1000000   # (after it joins the scene: its _ready sets its health)
		wolf.speed = 0.0
		main.wolves.append(wolf)
		wolves.append(wolf)
		last_hp.append(1000000)
	var pinned := func():
		for i in wolves.size():
			if is_instance_valid(wolves[i]):
				wolves[i].pos = _open + Vector2(-80 + i * 40, 60 + (i % 2) * 20)
				wolves[i].knock = Vector2.ZERO
				last_hp[i] = wolves[i].hp
	var counting := func():
		pinned.call()
		for so in main.soldiers:
			_rec["insp_n"] = int(_rec.get("insp_n", 0)) + 1
			if so.inspired:
				_rec["insp"] = int(_rec.get("insp", 0)) + 1
	await _play(8.0, counting, 2.0)
	pinned.call()
	var dealt := 0
	var gone := 0
	for i in wolves.size():
		dealt += 1000000 - int(last_hp[i])
		if not is_instance_valid(wolves[i]):
			gone += 1
	var engaged := 0
	for s in main.soldiers:
		if s._engaged:
			engaged += 1
	_rec["extra"] = {"damage_dealt_in_8s": dealt, "engaged_at_end": engaged, "wolves_removed_by_game": gone,
		"inspired_share": snappedf(float(_rec.get("insp", 0)) / maxf(float(_rec.get("insp_n", 1)), 1.0), 0.001)}


## A column following you through a village: houses, a barracks, walls.
func _village() -> void:
	var at := _open + Vector2(0, -420)
	bench._go(at)
	bench._build_village(at)
	_army(20, at + Vector2(-260, 0), "column" if "column" in Soldier.FORMATIONS else "line")
	main.zoom = 1.8
	await _play(1.5)
	_walk([at + Vector2(-60, 0), at + Vector2(0, 60), at + Vector2(120, 40), at + Vector2(240, -40)])
	await _play(10.0, _steer, 1.6)
	_release()
	await _play(4.0, Callable(), 2.0)
	_rec["extra"] = {"formation": main.formation, "structures": main.buildings.size()}


## A hundred soldiers following you round the route.
func _large() -> void:
	_army(100, _open, "line")
	main.zoom = 2.4
	await _play(3.0)
	var o := _open
	_walk([o + Vector2(0, -200), o + Vector2(200, -200), o + Vector2(200, 40)])
	await _play(9.0, _steer, 3.0)
	_release()
	await _play(4.0)
	_rec["extra"] = {"formation": "line"}


## What the army's AI costs: main._tick_army timed for 25, 50 and 100
## soldiers, standing and following you on the move (rendering off).
func _ai_cost() -> void:
	var out := {}
	for n in [25, 50, 100]:
		_army(n, _open, "line")
		for i in 60:
			await process_frame
		for phase in ["standing", "moving"]:
			var best := INF
			for rep in 3:
				var t0 := Time.get_ticks_usec()
				for k in 60:
					if phase == "moving":
						main.player.pos += Vector2(0, -95.0 / 60.0)
						main.player.facing = Vector2.UP
					main._tick_army(1.0 / 60.0)
				best = minf(best, (Time.get_ticks_usec() - t0) / 60.0 / 1000.0)
			out["%d_%s_ms" % [n, phase]] = snappedf(best, 0.001)
		await _reset()
	print("FORM_AI ", JSON.stringify(out))
