## Phase 10F (GRAPHICS_PHASE_10F_AI_OPTIMIZATION_QA.md): what the game's AI
## costs in representative scenes, in the running game. For each scene:
##   ai_ms        the AI systems' time per frame (main.ai_usec: enemies, army,
##                village), median / p95 / max over 240 frames, rendering off
##   frame_ms     a whole frame with rendering off (all the game's CPU work), same frames
##   nav          route searches (count, time) and soldiers' places checked
##   memory       static memory and object count
##   ticked       how many NPCs were updated on an average frame (with 10F's
##                cheaper updates for distant NPCs, fewer than there are)
##   render_ms    a whole frame drawn on this machine's renderer (llvmpipe, a
##                SOFTWARE renderer: not a GPU measurement), 40 frames
## With --aiOptimization=0, the AI's updates as before 10F.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/ai_bench.gd [-- --aiOptimization=0]
## Prints AI_BENCH (one per scene), AI_BENCH_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Wolf = preload("res://scripts/wolf.gd")
const Soldier = preload("res://scripts/soldier.gd")
const Settler = preload("res://scripts/settler.gd")

var main: Node
var bench
var _centre := Vector2.ZERO
var _route := []
var _route_i := 0


func _initialize() -> void:
	create_timer(2400.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("AI_BENCH_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 5:
		await process_frame
	main.bench_mode = true
	main.rng.seed = 20261214
	seed(20261214)
	bench = PerfBench.new()
	bench.main = main
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main.hud._help.visible = false
	root.get_window().size = Vector2i(960, 720)
	_centre = main.player.pos + Vector2(0, -260)
	bench._go(_centre + Vector2(0, 120))
	bench._build_village(_centre)
	for st in main.settlers.duplicate():
		main.settlers.erase(st)
		st.queue_free()
	print("AI_BENCH_MODE aiOptimization=", main.get("ai_optimization"))
	await _scene("empty_settlement", 0, 0, 0, 0, "day")
	await _scene("npc_10", 4, 6, 0, 0, "day")
	await _scene("npc_30", 12, 18, 0, 0, "day")
	await _scene("npc_50", 20, 30, 0, 0, "day")
	await _scene("combat", 0, 20, 0, 15, "night")
	await _scene("army_moving", 0, 60, 0, 0, "march")
	await _scene("villager_routines", 24, 0, 0, 0, "day")
	await _scene("guards_patrolling", 0, 0, 30, 0, "day")
	await _scene("mixed", 16, 14, 20, 10, "night")
	await _scene("npc_50_seen_from_afar", 20, 30, 0, 0, "far")
	print("AI_BENCH_DONE")
	quit(0)


func _clear() -> void:
	for so in main.soldiers.duplicate():
		so.queue_free()
	main.soldiers.clear()
	main.selected.clear()
	main.marches.clear()
	for st in main.settlers.duplicate():
		st.queue_free()
	main.settlers.clear()
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9
	_release()


func _populate(settlers: int, followers: int, guards: int, wolves: int) -> void:
	var houses: Array = main.buildings.values().filter(func(b): return b.kind == "house")
	for i in settlers:
		var h = houses[i % houses.size()]
		var spot: Vector2 = main.world.random_walkable_near(h.pos, 12.0, 40.0, main.rng)
		main._spawn_settler(main._settler_name(), main.rng.randi() % 6, spot if spot != Vector2.INF else h.pos, h.pos, Settler.MAX_HP)
	var kinds := ["legionary", "legionary", "archer", "legionary", "centurion", "legionary", "cavalry", "legionary"]
	for i in followers:
		var spot: Vector2 = main.world.random_walkable_near(main.player.pos, 16.0, 70.0, main.rng)
		main._spawn_soldier(spot if spot != Vector2.INF else main.player.pos, -1.0, "follow", main.player.pos, kinds[i % kinds.size()])
	for i in guards:
		var spot: Vector2 = main.world.random_walkable_near(_centre, 16.0, 70.0, main.rng)
		main._spawn_soldier(spot if spot != Vector2.INF else _centre, -1.0, "guard", _centre, kinds[i % kinds.size()])
	main._reassign_slots()
	for i in wolves:
		var w = Wolf.new()
		w.world = main.world
		w.kind = "timber" if i % 4 == 0 else "grey"
		w.pos = _centre + Vector2.from_angle(i * TAU / maxf(wolves, 1)) * 170.0
		main.entities.add_child(w)
		main.wolves.append(w)


func _time_of_day(how: String) -> void:
	main.clock = main.DAY_LENGTH * (0.75 if how == "night" else 0.3)
	main.wolf_spawn_timer = 1e9
	main.player.health = 100.0


func _scene(name: String, settlers: int, followers: int, guards: int, wolves: int, how: String) -> void:
	_clear()
	await process_frame
	bench._go(_centre + Vector2(0, 120))
	main.army_trail.clear()
	_populate(settlers, followers, guards, wolves)
	if how == "far":
		bench._go(_centre + Vector2(0, 900))   # (you, far off: the village beyond drawing distance)
	_time_of_day(how)
	_route = [_centre + Vector2(0, -60), _centre + Vector2(220, -60), _centre + Vector2(220, 160), _centre + Vector2(-120, 160)]
	_route_i = 0
	RenderingServer.render_loop_enabled = false
	for i in 60:
		_step(how)
		await process_frame
	var enemies_at_start: int = main.wolves.size()
	var nav0: int = Settler.nav_searches
	var navus0: int = Settler.nav_usec
	var checks0: int = Soldier.place_checks
	var ai := []
	var proc := []
	var ticked := 0.0
	var frames := 240
	var last := Time.get_ticks_usec()
	for i in frames:
		_step(how)
		await process_frame
		var now := Time.get_ticks_usec()
		var u: Dictionary = main.ai_usec
		ai.append((int(u["enemies"]) + int(u["army"]) + int(u["village"])) / 1000.0)
		proc.append((now - last) / 1000.0)   # a whole frame, rendering off: all the game's work on the CPU
		last = now
		ticked += float(main.get("ai_ticked")) if main.get("ai_ticked") != null else float(main.soldiers.size() + main.settlers.size() + main.wolves.size())
	var parts := {"enemies": 0.0, "army": 0.0, "village": 0.0}
	for k in 30:
		_step(how)
		await process_frame
		for p in parts:
			parts[p] += int(main.ai_usec[p]) / 1000.0 / 30.0
	var mem: float = Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
	var objs: float = Performance.get_monitor(Performance.OBJECT_COUNT)
	# A whole frame, drawn (software renderer).
	RenderingServer.render_loop_enabled = true
	var render := []
	for i in 40:
		_step(how)
		var t0 := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		render.append((Time.get_ticks_usec() - t0) / 1000.0)
	RenderingServer.render_loop_enabled = false
	_release()
	ai.sort()
	proc.sort()
	render.sort()
	var npcs: int = main.soldiers.size() + main.settlers.size() + main.wolves.size()
	print("AI_BENCH ", JSON.stringify({"scene": name, "npcs": npcs, "soldiers": main.soldiers.size(), "settlers": main.settlers.size(),
		"enemies_at_start": enemies_at_start, "enemies_left": main.wolves.size(),
		"ai_ms_median": snappedf(ai[frames / 2], 0.001), "ai_ms_p95": snappedf(ai[int(frames * 0.95)], 0.001), "ai_ms_max": snappedf(ai[-1], 0.001),
		"ai_ms_by_system": {"enemies": snappedf(parts["enemies"], 0.001), "army": snappedf(parts["army"], 0.001), "village": snappedf(parts["village"], 0.001)},
		"frame_ms_cpu_median": snappedf(proc[frames / 2], 0.01), "frame_ms_cpu_p95": snappedf(proc[int(frames * 0.95)], 0.01), "frame_ms_cpu_max": snappedf(proc[-1], 0.01),
		"nav_route_searches": Settler.nav_searches - nav0, "nav_route_ms": snappedf((Settler.nav_usec - navus0) / 1000.0, 0.01),
		"place_checks": Soldier.place_checks - checks0,
		"npcs_updated_per_frame_avg": snappedf(ticked / frames, 0.1),
		"memory_static_mb": snappedf(mem, 0.1), "objects": int(objs),
		"render_ms_software_median": snappedf(render[render.size() / 2], 0.1)}))


## Each frame: marching scenes walk you round the route by the movement keys.
func _step(how: String) -> void:
	_time_of_day("night" if how == "night" else "day")
	if how != "march":
		return
	var p = main.player
	if _route_i >= _route.size():
		_route_i = 0
	var to: Vector2 = _route[_route_i] - p.pos
	if to.length() < 8.0:
		_route_i += 1
		return
	var d := to.normalized()
	for pair in [["move_right", maxf(d.x, 0.0)], ["move_left", maxf(-d.x, 0.0)], ["move_down", maxf(d.y, 0.0)], ["move_up", maxf(-d.y, 0.0)]]:
		if pair[1] > 0.05:
			Input.action_press(pair[0], pair[1])
		else:
			Input.action_release(pair[0])


func _release() -> void:
	for a in ["move_right", "move_left", "move_up", "move_down"]:
		Input.action_release(a)
