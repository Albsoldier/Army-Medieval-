## Phase 10F (GRAPHICS_PHASE_10F_AI_OPTIMIZATION_QA.md): does updating far NPCs
## every few frames (10F) change what they do? Run with and without
## --aiOptimization=0 and compare:
##   far_village_day   a built village 900 px from you, 12 settlers, a whole game
##                     day at real speed: wheat harvested, settlers indoors at night
##   far_battle        10 legionaries and 8 grey and timber wolves fighting
##                     900 px from you: wolves killed, soldiers left, wolf blows,
##                     soldiers' health lost, time taken
##   far_walk          a soldier sent 300 px past two corners, 900 px from you:
##                     time to arrive (and side lanes taken round a corner)
##   near_walk         the same, you 90 px off (updated every frame)
## The game runs as in play (rendering off), sped up (Engine.time_scale: 8 for
## the day, 2 for the rest: each frame's step is that much longer, the same
## in both modes).
## Prints AI_QA (one per check), AI_QA_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Wolf = preload("res://scripts/wolf.gd")
const Settler = preload("res://scripts/settler.gd")

var main: Node
var bench
var _centre := Vector2.ZERO


func _initialize() -> void:
	create_timer(3000.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("AI_QA_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 5:
		await process_frame
	main.bench_mode = true
	main.rng.seed = 20261215
	seed(20261215)
	bench = PerfBench.new()
	bench.main = main
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	RenderingServer.render_loop_enabled = false
	_centre = main.player.pos + Vector2(0, -260)
	bench._go(_centre)
	bench._build_village(_centre)
	print("AI_QA_MODE aiOptimization=", main.ai_optimization)
	if not OS.get_cmdline_user_args().has("--walk-only"):
		if not OS.get_cmdline_user_args().has("--battle-only"):
			await _far_village_day()
		await _far_battle()
	await _far_walk(900.0, "far_walk")
	await _far_walk(90.0, "near_walk")
	print("AI_QA_DONE")
	quit(0)


## Runs the game for `seconds` of game time in fixed 1/60 s frames (time scale
## set so each real frame is one game frame), calling `each` per frame.
func _play(seconds: float, each := Callable()) -> void:
	var t := 0.0
	while t < seconds:
		if each.is_valid():
			each.call()
		main.player.health = 100.0
		await process_frame
		t += main.get_process_delta_time()


func _far_village_day() -> void:
	for st in main.settlers.duplicate():
		main.settlers.erase(st)
		st.queue_free()
	var houses: Array = main.buildings.values().filter(func(b): return b.kind == "house")
	for i in 12:
		var h = houses[i % houses.size()]
		var spot: Vector2 = main.world.random_walkable_near(h.pos, 12.0, 40.0, main.rng)
		main._spawn_settler("Q%d" % i, i % 6, spot if spot != Vector2.INF else h.pos, h.pos, Settler.MAX_HP)
	bench._go(_centre + Vector2(0, 900))
	main.wolf_spawn_timer = 1e9
	main.clock = 0.0
	var harvests := [0]
	var growth := {}
	for f in main._fields:
		growth[f] = f.growth
	var indoors_night := [0, 0]
	var each := func():
		main.wolf_spawn_timer = 1e9
		for w in main.wolves.duplicate():
			w.queue_free()
		main.wolves.clear()
		for f in main._fields:
			if f.growth < float(growth.get(f, 0.0)) - 0.5:
				harvests[0] += 1
			growth[f] = f.growth
		var t: float = main.clock / main.DAY_LENGTH
		if t > 0.7 and t < 0.9:
			for st in main.settlers:
				indoors_night[1] += 1
				if st.hidden:
					indoors_night[0] += 1
	Engine.time_scale = 8.0
	await _play(main.DAY_LENGTH, each)
	Engine.time_scale = 2.0
	print("AI_QA ", JSON.stringify({"check": "far_village_day", "settlers": main.settlers.size(), "fields": main._fields.size(),
		"harvests": harvests[0], "indoors_share_at_night": snappedf(float(indoors_night[0]) / maxf(indoors_night[1], 1), 0.01)}))
	for st in main.settlers.duplicate():
		main.settlers.erase(st)
		st.queue_free()


func _far_battle() -> void:
	var at := _centre + Vector2(420, 0)
	bench._go(at + Vector2(0, 900))   # (first: it clears enemies away)
	for so in main.soldiers.duplicate():
		so.queue_free()
	main.soldiers.clear()
	for i in 10:
		main._spawn_soldier(at + Vector2(-45 + i * 10, 0), -1.0, "hold", at, "legionary")
	main._reassign_slots()
	var wolves := []
	for i in 8:
		var w = Wolf.new()
		w.world = main.world
		w.kind = "timber" if i % 4 == 0 else "grey"
		w.pos = at + Vector2.from_angle(i * TAU / 8.0) * 110.0
		main.entities.add_child(w)
		main.wolves.append(w)
		wolves.append(w)
	var blows := [0]
	var last_cd := {}
	var t := [0.0]
	var done := [-1.0]
	var hp0: float = main.soldiers.reduce(func(a, s): return a + s.hp, 0.0)
	var each := func():
		main.clock = main.DAY_LENGTH * 0.75
		main.wolf_spawn_timer = 1e9
		t[0] += main.get_process_delta_time()
		for w in wolves:
			if is_instance_valid(w) and not w.dead:
				var id: int = w.get_instance_id()
				if w.bite_cooldown > float(last_cd.get(id, 0.0)) + 0.05:
					blows[0] += 1
				last_cd[id] = w.bite_cooldown
		if OS.get_cmdline_user_args().has("--debug") and Engine.get_process_frames() % 10 == 0:
			print("BATTLE t=%.2f %s" % [t[0], wolves.map(func(w): return ("gone" if not is_instance_valid(w) else "%d%s@%d" % [w.hp, "d" if w.dead else "", int(w.pos.distance_to(at))]))])
		if done[0] < 0.0 and wolves.all(func(w): return not is_instance_valid(w) or w.dead):
			done[0] = t[0]
	await _play(30.0, each)
	print("AI_QA ", JSON.stringify({"check": "far_battle", "wolves_killed": wolves.filter(func(w): return not is_instance_valid(w) or w.dead).size(),
		"soldiers_left": main.soldiers.filter(func(s): return not s.dead).size(), "wolf_blows": blows[0],
		"soldier_hp_lost": snappedf(hp0 - main.soldiers.reduce(func(a, s): return a + (0.0 if s.dead else s.hp), 0.0), 0.1),
		"all_wolves_down_after_s": snappedf(done[0], 0.1) if done[0] >= 0.0 else "not in 30 s"}))


func _far_walk(away: float, check: String) -> void:
	for so in main.soldiers.duplicate():
		so.queue_free()
	main.soldiers.clear()
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	var from := _centre + Vector2(0, 200)
	if main.has_method("_out_of_buildings") and not main.world.is_walkable(from):
		from = main._out_of_buildings(from)   # (Phase 14B: not inside a building that covers that spot now)
	var to := from + Vector2(300, 0)
	main._spawn_soldier(from, -1.0, "hold", from, "legionary")
	var s = main.soldiers[-1]
	s.slot = 0
	s.group_size = 1
	bench._go(from + Vector2(0, away))
	await _play(1.0)
	main._set_selection([s])
	main._order_to(to)
	main._set_selection([])
	var t := [0.0]
	var arrived := [-1.0]
	var unsticks0: int = main.Soldier.unsticks
	var each := func():
		main.clock = main.DAY_LENGTH * 0.3
		t[0] += main.get_process_delta_time()
		if arrived[0] < 0.0 and s.pos.distance_to(to) < 12.0:
			arrived[0] = t[0]
		if OS.get_cmdline_user_args().has("--debug") and Engine.get_process_frames() % 60 == 0:
			print("WALK t=%.1f pos=%s to=%s mode=%s gp=%s anchor=%s gap=%.1f moving=%s engaged=%s path=%s settled=%s" % [t[0], s.pos, to, s.mode, s.guard_point, s.march_anchor, s.slot_gap, s._moving, s._engaged, str(s._path.size()) if s.get("_path") != null else "-", str(s._settled)])
	await _play(12.0, each)
	print("AI_QA ", JSON.stringify({"check": check, "you_away_px": away, "distance_px": 300, "unsticks": main.Soldier.unsticks - unsticks0,
		"arrived_after_s": snappedf(arrived[0], 0.1) if arrived[0] >= 0.0 else "not in 12 s"}))
