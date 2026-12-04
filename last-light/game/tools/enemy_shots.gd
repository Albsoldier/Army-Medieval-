## Phase 10B (GRAPHICS_PHASE_10B_IMPROVED_ENEMY_AI.md): the enemies' AI in the
## running game, measured and filmed: packs of wolves against your soldiers,
## a wolf between two soldiers, a target it can't reach, a tree in the way,
## raiders, a large battle, and what the AI costs. With --enemyAI=0, the same
## before. Measured every frame:
##   switches   how often an enemy changes whom it is after (per enemy per minute)
##   crowd      the most enemies within striking reach (+2 px) of one target
##   overlaps   pairs of enemies closer than 5 pixels
##   bites      blows landed by the enemies; and soldiers' kills
## Rendering is off between captured frames (the game held still while a frame
## is drawn), so the game runs at a normal frame rate on a software renderer.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/enemy_shots.gd [-- --enemyAI=0] [--only=a,b]
## Images go to $SHOT_DIR. Prints ENEMY_RESULT (one per scenario), ENEMY_AI_COST, ENEMY_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Wolf = preload("res://scripts/wolf.gd")
const Soldier = preload("res://scripts/soldier.gd")

var main: Node
var bench
var _dir := ""
var _only := []
var _open := Vector2.ZERO
var _frames := []
var _rec := {}
var _last_target := {}
var _last_cd := {}


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("enemy_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.trim_prefix("--only=").split(",")
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("ENEMY_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 5:
		await process_frame
	main.bench_mode = true
	main.rng.seed = 20261211
	seed(20261211)
	bench = PerfBench.new()
	bench.main = main
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main.hud._help.visible = false
	root.get_window().size = Vector2i(960, 720)
	_open = _find_open()
	print("ENEMY_MODE ai=", Wolf.use_ai, " open=", _open)
	RenderingServer.render_loop_enabled = false
	await _scenario("pack_vs_squad", _pack_vs_squad)
	await _scenario("between_two", _between_two)
	await _scenario("unreachable", _unreachable)
	await _scenario("tree_in_the_way", _tree_in_the_way)
	await _scenario("raiders", _raiders)
	await _scenario("formation_attacked", _formation_attacked)
	await _scenario("large_battle", _large_battle)
	if _only.is_empty() or "ai_cost" in _only:
		await _ai_cost()
	print("ENEMY_DONE")
	quit(0)


func _find_open() -> Vector2:
	var w = main.world
	var start: Vector2 = main.player.pos
	for r in range(0, 2400, 160):
		for k in 12:
			var c: Vector2 = start + Vector2.from_angle(k * TAU / 12.0) * r
			var ok := true
			for dx in range(-12, 13, 2):
				for dy in range(-12, 13, 2):
					if not w.is_walkable(c + Vector2(dx, dy) * 16.0, true):
						ok = false
						break
				if not ok:
					break
			if ok and not main._near_base(c, 200.0):
				return c
	return start


# ---------- Running a scenario ----------

func _scenario(name: String, fn: Callable) -> void:
	if not _only.is_empty() and not name in _only:
		return
	_frames = []
	_rec = {"frames": 0, "time": 0.0, "switches": 0, "crowd_max": 0, "crowd_sum": 0.0, "overlaps": 0, "bites": 0, "extra": {}}
	_last_target = {}
	_last_cd = {}
	await fn.call()
	var n := maxi(int(_rec["frames"]), 1)
	var minutes := maxf(float(_rec["time"]) / 60.0, 0.001)
	var enemies := maxi(int(_rec.get("enemies", 1)), 1)
	var out := {"scenario": name, "seconds": snappedf(_rec["time"], 0.1),
		"target_switches_per_enemy_per_min": snappedf(float(_rec["switches"]) / enemies / minutes, 0.1),
		"crowd_max": _rec["crowd_max"], "crowd_avg": snappedf(float(_rec["crowd_sum"]) / n, 0.01),
		"enemy_overlap_pairs_per_frame": snappedf(float(_rec["overlaps"]) / n, 0.01),
		"enemy_blows_struck": int(_rec.get("blows", 0))}
	out.merge(_rec["extra"])
	print("ENEMY_RESULT ", JSON.stringify(out))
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
	main._camp_guards.clear()
	for c in main.buildings.keys():
		main._remove_structure(c)
	main.player.health = 100.0
	if not main.alive:
		print("ENEMY_WARNING the player died in this scenario")
	await process_frame


func _night() -> void:
	main.clock = main.DAY_LENGTH * 0.75
	main.wolf_spawn_timer = 1e9


func _soldier(kind: String, at: Vector2, hold := true) -> Node:
	main._spawn_soldier(at, -1.0, "hold" if hold else "follow", at, kind)
	var s = main.soldiers[-1]
	s.slot = 0
	s.group_size = 1
	s.guard_point = at
	return s


func _wolf(at: Vector2, kind := "grey") -> Node:
	var wolf = Wolf.new()
	wolf.world = main.world
	wolf.kind = kind
	wolf.pos = at
	main.entities.add_child(wolf)
	main.wolves.append(wolf)
	return wolf


## Measures this frame (call once a frame, after it).
func _measure() -> void:
	_rec["frames"] = int(_rec["frames"]) + 1
	_rec["time"] = float(_rec["time"]) + main.get_process_delta_time()
	var targets := {}
	var alive := 0
	for wolf in main.wolves:
		if not is_instance_valid(wolf) or wolf.dead:
			continue
		alive += 1
		var t = _current_target(wolf)
		var id: int = wolf.get_instance_id()
		if _last_target.has(id) and _last_target[id] != t:
			_rec["switches"] = int(_rec["switches"]) + 1
		_last_target[id] = t
		if t != null and is_instance_valid(t) and wolf.pos.distance_to(t.pos) < (20.0 if wolf.is_raider() else 15.0):
			targets[t] = int(targets.get(t, 0)) + 1
	_rec["enemies"] = maxi(int(_rec.get("enemies", 0)), alive)
	for wolf in main.wolves:
		if is_instance_valid(wolf) and not wolf.dead:
			var id2: int = wolf.get_instance_id()
			if wolf.bite_cooldown > float(_last_cd.get(id2, 0.0)) + 0.05:
				_rec["blows"] = int(_rec.get("blows", 0)) + 1   # (a blow struck: its cooldown starts again)
			_last_cd[id2] = wolf.bite_cooldown
	var crowd := 0
	for t in targets:
		crowd = maxi(crowd, int(targets[t]))
	_rec["crowd_max"] = maxi(int(_rec["crowd_max"]), crowd)
	_rec["crowd_sum"] = float(_rec["crowd_sum"]) + crowd
	var list: Array = main.wolves.filter(func(w): return is_instance_valid(w) and not w.dead)
	for i in list.size():
		for j in range(i + 1, list.size()):
			if (list[i].pos as Vector2).distance_to(list[j].pos) < 5.0:
				_rec["overlaps"] = int(_rec["overlaps"]) + 1


## Whom this enemy is after this frame: 10B keeps it on the enemy; before
## 10B it was the closest of you, your soldiers and your settlers.
func _current_target(wolf) -> Node:
	if Wolf.use_ai:
		return wolf.ai_target
	var best: Node = main.player
	var bd: float = wolf.pos.distance_to(main.player.pos)
	for so in main.soldiers:
		if not so.dead and wolf.pos.distance_to(so.pos) < bd:
			bd = wolf.pos.distance_to(so.pos)
			best = so
	return best


func _play(seconds: float, each := Callable(), capture := 0.0) -> void:
	var t := 0.0
	var next_cap := 0.0
	while t < seconds:
		if each.is_valid():
			each.call()
		_night()
		main.player.health = 100.0   # (you aren't the subject here: kept alive, so the game goes on)
		await process_frame
		t += main.get_process_delta_time()
		_measure()
		if capture > 0.0 and t >= next_cap:
			next_cap += capture
			await _capture()


func _capture() -> void:
	main.process_mode = Node.PROCESS_MODE_DISABLED
	var clock: float = main.clock
	main.clock = main.DAY_LENGTH * 0.32   # (filmed by day: the game is held still meanwhile)
	main._update_lighting()
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	RenderingServer.render_loop_enabled = true
	await process_frame
	await RenderingServer.frame_post_draw
	_frames.append(root.get_texture().get_image())
	RenderingServer.render_loop_enabled = false
	await process_frame
	main.clock = clock
	main.process_mode = Node.PROCESS_MODE_INHERIT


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


## Counts the enemies' blows (soldiers' and your health lost) and kills.
func _health() -> float:
	var h: float = main.player.health
	for so in main.soldiers:
		h += so.hp
	return h


# ---------- Scenarios ----------

## Eight wolves (two timber) against six legionaries holding a spot: who wins,
## how long, how they spread.
func _pack_vs_squad() -> void:
	bench._go(_open + Vector2(0, 90))
	main.zoom = 1.4
	for i in 6:
		_soldier("legionary" if i != 2 else "centurion", _open + Vector2(-25 + i * 10, 0))
	for i in 8:
		_wolf(_open + Vector2.from_angle(i * TAU / 8.0) * 120.0, "timber" if i % 4 == 0 else "grey")
	var wolves0: int = main.wolves.size()
	var h0 := _health()
	await _play(12.0, Callable(), 1.5)
	var alive: int = main.wolves.filter(func(w): return is_instance_valid(w) and not w.dead).size()
	var soldiers_alive: int = main.soldiers.filter(func(s): return not s.dead).size()
	_rec["extra"] = {"wolves_killed": wolves0 - alive, "soldiers_left": soldiers_alive, "health_lost": snappedf(h0 - _health(), 0.1)}


## A wolf with a soldier either side, the two stepping in and out so each is
## in turn a little closer: how often it changes its mind.
func _between_two() -> void:
	bench._go(_open + Vector2(0, 120))
	var a = _soldier("legionary", _open + Vector2(-60, 0))
	var b = _soldier("legionary", _open + Vector2(60, 0))
	for s in [a, b]:
		s.hp = 1e6
	var wolf = _wolf(_open + Vector2(0, -40))
	wolf.hp = 1000000
	var t := [0.0]
	var sway := func():
		t[0] += main.get_process_delta_time()
		var k := sin(t[0] * 3.0) * 4.0   # each in turn up to 4 px nearer
		a.pos = _open + Vector2(-60 + k, 0)
		b.pos = _open + Vector2(60 + k, 0)
		a._cooldown = 99.0
		b._cooldown = 99.0
		if is_instance_valid(wolf):
			wolf.pos = _open + Vector2(0, -40)   # (held between them: which is nearer alternates)
	await _play(8.0, sway)


## A soldier walled in (wolves can't pass walls or gates), another in the
## open: does the wolf keep pushing at the wall, or go for the one it can reach?
func _unreachable() -> void:
	bench._go(_open + Vector2(0, 160))
	main.zoom = 1.4
	var inside_at := _open
	var c0: Vector2i = main.world.cell_of(inside_at)
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			if maxi(absi(dx), absi(dy)) == 2:
				main._add_structure("stone_wall", c0 + Vector2i(dx, dy))
	var inside = _soldier("legionary", main.world.cell_center(c0))
	var outside = _soldier("legionary", _open + Vector2(130, 70))
	for s in [inside, outside]:
		s.hp = 1e6
	var wolf = _wolf(_open + Vector2(0, -70))
	wolf.hp = 1000000
	var reached := [-1.0]
	var t := [0.0]
	var hold := func():
		t[0] += main.get_process_delta_time()
		for s in [inside, outside]:
			s._cooldown = 99.0
		if reached[0] < 0.0 and is_instance_valid(wolf) and wolf.pos.distance_to(outside.pos) < 14.0:
			reached[0] = t[0]
		if OS.get_cmdline_user_args().has("--debug") and int(t[0] * 60.0) % 30 == 0 and is_instance_valid(wolf):
			print("UNREACH t=%.1f pos=%s to_inside=%.0f to_outside=%.0f target=%s" % [t[0], wolf.pos, wolf.pos.distance_to(inside.pos), wolf.pos.distance_to(outside.pos), "inside" if _current_target(wolf) == inside else ("outside" if _current_target(wolf) == outside else str(_current_target(wolf))) ])
	await _play(12.0, hold, 2.0)
	_rec["extra"] = {"seconds_until_it_reached_the_one_outside": snappedf(reached[0], 0.1) if reached[0] >= 0.0 else "never (12 s)"}


## A tree between a wolf and a soldier: how long before the wolf gets round it.
func _tree_in_the_way() -> void:
	var w = main.world
	var tree := Vector2.INF
	for r in range(0, 1600, 16):
		for k in 16:
			var c: Vector2 = _open + Vector2.from_angle(k * TAU / 16.0) * r
			var cell: Vector2i = w.cell_of(c)
			if w.prop_type(cell) in ["tree", "rock"] and w.is_walkable(w.cell_center(cell) + Vector2(0, -40), true) \
					and w.is_walkable(w.cell_center(cell) + Vector2(0, 40), true):
				tree = w.cell_center(cell)
				break
		if tree != Vector2.INF:
			break
	bench._go(tree + Vector2(60, 60))
	main.zoom = 1.2
	var s = _soldier("legionary", tree + Vector2(0, 30))
	s.hp = 1e6
	var wolf = _wolf(tree + Vector2(0, -30))
	wolf.hp = 1000000
	var reached := [-1.0]
	var t := [0.0]
	var hold := func():
		t[0] += main.get_process_delta_time()
		s._cooldown = 99.0
		s.pos = tree + Vector2(0, 30)
		if reached[0] < 0.0 and is_instance_valid(wolf) and wolf.pos.distance_to(s.pos) < 13.0:
			reached[0] = t[0]
	await _play(8.0, hold, 1.0)
	_rec["extra"] = {"obstacle": w.prop_type(w.cell_of(tree)), "seconds_until_it_got_round": snappedf(reached[0], 0.1) if reached[0] >= 0.0 else "never (8 s)"}


## Six raiders (a chief among them) against eight legionaries, three times
## (fights vary a good deal from one to the next): totals.
func _raiders() -> void:
	var killed := 0
	var left := 0
	var lost := 0.0
	for round in 3:
		bench._go(_open + Vector2(0, 100))
		main.zoom = 1.4
		for i in 8:
			_soldier("legionary", _open + Vector2(-35 + i * 10, 20))
		for i in 6:
			main._spawn_raider("raider_chief" if i == 0 else "raider", _open + Vector2(-50 + i * 20, -90 - round * 10))
		var n0: int = main.wolves.size()
		var h0 := _health()
		var dbg := func():
			if OS.get_cmdline_user_args().has("--debug"):
				for r in main.wolves:
					if not is_instance_valid(r) or r.dead:
						continue
					var near := 1e9
					for so in main.soldiers:
						if not so.dead:
							near = minf(near, r.pos.distance_to(so.pos))
					_rec["ready_frames"] = int(_rec.get("ready_frames", 0)) + (1 if r.bite_cooldown <= 0.0 else 0)
					if r.bite_cooldown <= 0.0 and near < 18.0:
						_rec["missed"] = int(_rec.get("missed", 0)) + 1
						var t = _current_target(r)
						if t and r.pos.distance_to(t.pos) >= 18.0:
							_rec["missed_other_target"] = int(_rec.get("missed_other_target", 0)) + 1
			if OS.get_cmdline_user_args().has("--debug") and round == 0 and Engine.get_process_frames() % 40 == 0 and false:
				for r in main.wolves.slice(0, 3):
					if is_instance_valid(r) and not r.dead:
						var t = _current_target(r)
						print("RAID %s tdist=%.1f goal=%s moving=%s cd=%.2f unreach=%d hunting=%s knock=%.0f" % [r.kind, r.pos.distance_to(t.pos) if t else -1.0,
							("%.1f" % r.pos.distance_to(r.ai_goal)) if r.ai_goal != Vector2.INF else "-", r._moving, r.bite_cooldown, r.ai_unreachable.size(), r.ai_hunting, r.knock.length()])
		await _play(14.0, dbg, 3.5 if round == 0 else 0.0)
		killed += n0 - main.wolves.filter(func(w): return is_instance_valid(w) and not w.dead).size()
		left += main.soldiers.filter(func(s): return not s.dead).size()
		lost += h0 - _health()
		for so in main.soldiers.duplicate():
			so.queue_free()
		main.soldiers.clear()
		for wolf in main.wolves.duplicate():
			wolf.queue_free()
		main.wolves.clear()
		await process_frame
	_rec["extra"] = {"missed_ready_in_reach_frames": _rec.get("missed", 0), "of_which_target_elsewhere": _rec.get("missed_other_target", 0), "ready_frames": _rec.get("ready_frames", 0),
		"rounds": 3, "raiders_killed_of_18": killed, "soldiers_left_of_24": left, "health_lost": snappedf(lost, 0.1)}


## Twelve soldiers following you in a line (Phase 10A), six wolves coming at
## them: the fight, and the formation afterwards.
func _formation_attacked() -> void:
	bench._go(_open)
	main.army_trail.clear()
	main.formation = "line"
	for i in 12:
		main._spawn_soldier(_open + Vector2(randf_range(-30, 30), randf_range(20, 50)), -1.0, "follow", _open, "legionary")
	main._reassign_slots()
	main.zoom = 1.4
	await _play(3.0)
	for i in 6:
		_wolf(_open + Vector2(-100 + i * 40, 150))
	await _play(10.0, Callable(), 2.0)
	var gap := 0.0
	for s in main.soldiers:
		gap += s.slot_gap
	await _play(3.0)
	var gap2 := 0.0
	for s in main.soldiers:
		gap2 += s.slot_gap
	_rec["extra"] = {"wolves_left": main.wolves.filter(func(w): return is_instance_valid(w) and not w.dead).size(),
		"soldiers_left": main.soldiers.filter(func(s): return not s.dead).size(),
		"formation_gap_3s_after": snappedf(gap2 / maxf(main.soldiers.size(), 1), 0.1)}


## Forty wolves against forty soldiers.
func _large_battle() -> void:
	bench._go(_open + Vector2(0, 160))
	main.zoom = 2.4
	for i in 40:
		_soldier("legionary" if i % 5 != 0 else "archer", _open + Vector2(-90 + (i % 10) * 20, -20 + (i / 10) * 20))
	for i in 40:
		_wolf(_open + Vector2.from_angle(i * TAU / 40.0) * 200.0, "timber" if i % 5 == 0 else "grey")
	var n0: int = main.wolves.size()
	await _play(16.0, Callable(), 4.0)
	var alive: int = main.wolves.filter(func(w): return is_instance_valid(w) and not w.dead).size()
	_rec["extra"] = {"wolves_killed": n0 - alive, "soldiers_left": main.soldiers.filter(func(s): return not s.dead).size()}


## What the enemies' AI costs: main._tick_wolves timed with E enemies and S
## soldiers (rendering off, the enemies hunting, best of 3 x 60 frames).
func _ai_cost() -> void:
	var out := {}
	for pair in [[20, 20], [40, 40], [80, 60]]:
		var e: int = pair[0]
		var n: int = pair[1]
		bench._go(_open + Vector2(0, 300))
		for i in n:
			var s = _soldier("legionary", _open + Vector2(-100 + (i % 10) * 20, (i / 10) * 20))
			s.hp = 1e6
		for i in e:
			var w = _wolf(_open + Vector2.from_angle(i * TAU / e) * 220.0)
			w.hp = 1000000
		_night()
		for i in 30:
			await process_frame
		var best := INF
		for rep in 3:
			var t0 := Time.get_ticks_usec()
			for k in 60:
				main._tick_wolves(1.0 / 60.0)
			best = minf(best, (Time.get_ticks_usec() - t0) / 60.0 / 1000.0)
		out["%d_enemies_%d_soldiers_ms" % [e, n]] = snappedf(best, 0.001)
		await _reset()
	print("ENEMY_AI_COST ", JSON.stringify(out))
