## Wall-walk (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): you and your
## soldiers on top of the walls. A compound: stone walls north and east,
## palisades south and west, a gate in the south wall.
##   steps       each palisade's fighting step is on the compound's inside,
##               drawn so; every wall's top is walkable, the gate isn't
##   climb       E beside a wall: up onto its top, standing at its height
##   walk        along the palisade's step, not off its side, round the
##               corner onto the stone wall (higher); E again: down
##   guards      soldiers on guard take posts on the walls, climb up and
##               stand there at the wall's height; a patrol walks the walls
##   orders      ordered to follow, they come down
##   saves       nothing new saved: after a load, those on the walls (you and
##               the guards) are on them again
##   gone        a wall taken down under a guard: it comes down
##   off         ?wallWalk=0: none of this
## Prints WALL_TEST <name> PASS|FAIL and WALL_TEST_DONE passed/total.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Models = preload("res://scripts/enterable_models.gd")

var main: Node
var bench
var passed := 0
var total := 0
var o := Vector2i.ZERO   # the compound's corner tile
const W := 9   # walls at x 0..W-1
const H := 7   # and y 0..H-1


func _initialize() -> void:
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("WALL_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("WALL_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261217
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	bench._go(spots["empty"])
	main.home = spots["empty"]
	main.clock = main.DAY_LENGTH * 0.3
	main.started = true
	for k in main.player.inventory:
		main.player.inventory[k] = 900
	o = _clear_rect(W + 2, H + 2) + Vector2i(1, 1)
	if o.x < 1:
		_check(false, "room_for_the_compound")
	elif main.use_wall_walk:
		_build_compound()
		await _frames(3)
		await _steps()
		await _climb_and_walk()
		await _guards()
		await _saves()
		await _gone()
	else:
		_build_compound()
		await _frames(3)
		await _off()
	print("WALL_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _clear_rect(w: int, h: int) -> Vector2i:
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(3, 80):
		for dx in range(-r, r + 1):
			for start in [c + Vector2i(dx, r), c + Vector2i(dx, -r), c + Vector2i(r, dx), c + Vector2i(-r, dx)]:
				var ok := true
				for z in h:
					for x in w:
						if not main.world.can_build(start + Vector2i(x, z)):
							ok = false
							break
					if not ok:
						break
				if ok:
					return start
	return Vector2i(-1, -1)


func _kind_at(x: int, y: int) -> String:
	if y == H - 1 and x == W / 2:
		return "gate"
	if y == 0 or x == W - 1:
		return "stone_wall"
	return "wood_wall"


func _build_compound() -> void:
	for y in H:
		for x in W:
			if x == 0 or y == 0 or x == W - 1 or y == H - 1:
				main._add_structure(_kind_at(x, y), o + Vector2i(x, y))


func _c(x: int, y: int) -> Vector2i:
	return o + Vector2i(x, y)


# ---------- The steps ----------

func _steps() -> void:
	var bad := []
	for y in H:
		for x in W:
			var b = main.buildings.get(_c(x, y))
			if b == null or b.kind != "wood_wall":
				continue
			# Inside: east of the west wall, north of the south wall.
			if x == 0 and b.step_side.x != 1:
				bad.append("%d,%d x %d" % [x, y, b.step_side.x])
			if y == H - 1 and b.step_side.y != -1:
				bad.append("%d,%d y %d" % [x, y, b.step_side.y])
			if (b.get_node("Model") as MeshInstance3D).mesh != Models.defence("wood_wall", b._mask, b.level, b.step_side)["mesh"]:
				bad.append("%d,%d mesh" % [x, y])
	_check(bad.is_empty(), "palisade_steps_on_the_inside", str(bad))
	var walls_ok := true
	for y in H:
		for x in W:
			if x == 0 or y == 0 or x == W - 1 or y == H - 1:
				var want := _kind_at(x, y) != "gate"
				if main.world.is_wall_walk(_c(x, y)) != want:
					walls_ok = false
	_check(walls_ok, "every_wall_top_walkable_not_the_gate", str(main.world.wall_walk.size()))


# ---------- You on the walls ----------

func _climb_and_walk() -> void:
	var p = main.player
	p.floor_level = 0
	p.pos = main.world.cell_center(_c(1, 3))   # inside, beside the west palisade
	p.facing = Vector2(-1, 0)
	main.action_cooldown = 0.0
	var hint: String = main._wall_hint()
	var up: bool = main._use_wall()
	await _frames(20)
	var on: bool = up and p.floor_level == 2 and main.world.cell_of(p.pos) == _c(0, 3)
	var want_y: float = main.world.height_at(main.world.cell_center(_c(0, 3))) + Models.STEP_TOP
	_check(on and hint.contains("climb onto") and absf(p.position.y - want_y) < 0.12, "climb_onto_the_palisade_E",
		"floor %d at %s, y %.2f (want %.2f), hint '%s'" % [p.floor_level, str(main.world.cell_of(p.pos) - o), p.position.y, want_y, hint])
	# Along it (north), and not off its side.
	for i in 12:
		p.move(Vector2(0, -1), 1.0 / 30.0)
	var along: bool = p.floor_level == 2 and main.world.cell_of(p.pos).x == o.x and main.world.cell_of(p.pos).y < o.y + 3 and main.world.cell_of(p.pos).y > o.y
	var x_before: float = p.pos.x
	for i in 30:
		p.move(Vector2(-1, 0), 1.0 / 30.0)
	for i in 30:
		p.move(Vector2(1, 0), 1.0 / 30.0)
	var stays: bool = main.world.cell_of(p.pos).x == o.x and main.world.wall_walk_ok(p.pos)
	_check(along and stays, "walk_along_the_wall_not_off_its_side", "at %s (x was %.1f, now %.1f)" % [str(main.world.cell_of(p.pos) - o), x_before, p.pos.x])
	# On round the corner onto the stone wall to the north, then east along it.
	for i in 90:
		p.move(Vector2(0, -1), 1.0 / 30.0)
	for i in 90:
		p.move(Vector2(1, 0), 1.0 / 30.0)
	await _frames(30)
	await create_timer(1.0).timeout   # (the step up eased: give it a second)
	await _frames(5)
	var cell: Vector2i = main.world.cell_of(p.pos)
	var stone_y: float = main.world.height_at(main.world.cell_center(cell)) + Models.COPING_TOP
	_check(cell.y == o.y and cell.x > o.x + 1 and main.buildings[cell].kind == "stone_wall" and absf(p.position.y - stone_y) < 0.12,
		"round_the_corner_onto_the_stone_wall_higher", "at %s y %.2f (want %.2f)" % [str(cell - o), p.position.y, stone_y])
	# Down (from the middle of the north wall, facing in).
	p.pos = main.world.wall_waypoint(_c(W / 2, 0))
	main.action_cooldown = 0.0
	p.facing = Vector2(0, 1)
	var down: bool = main._use_wall()
	_check(down and p.floor_level == 0 and main.world.is_walkable(p.pos) and main.world.cell_of(p.pos).y == o.y + 1, "climb_down_E_inside",
		"floor %d at %s" % [p.floor_level, str(main.world.cell_of(p.pos) - o)])


# ---------- Soldiers on guard ----------

var _guards_list := []


func _guards() -> void:
	var centre: Vector2 = main.world.cell_center(_c(W / 2, H / 2))
	main.player.pos = centre + Vector2(0, 8)
	for i in 8:
		_guards_list.append(main._spawn_soldier(centre + Vector2(i * 6 - 24, 0), -1.0, "guard", centre, "archer" if i % 3 == 0 else "legionary"))
	main._plan_guard_duty()
	var posted: Array = _guards_list.filter(func(s): return s.guard_post != Vector2.INF and main.world.is_wall_walk(main.world.cell_of(s.guard_post)))
	_check(posted.size() >= 3, "guards_posted_on_the_walls", "%d of %d on wall posts" % [posted.size(), _guards_list.size()])
	var visited := {}
	var patrol = null
	for s in _guards_list:
		if not s.patrol_route.is_empty():
			patrol = s
	for i in 400:
		main._tick_army(0.1)
		if patrol != null and patrol.on_wall:
			visited[main.world.cell_of(patrol.pos)] = true
		if i % 10 == 0:
			main.clock = main.DAY_LENGTH * 0.3
	var up: Array = posted.filter(func(s): return s.on_wall and s.pos.distance_to(s.guard_post) < 14.0)
	var heights_ok := true
	for s in up:
		s._animate(0.5)
		s._animate(0.5)
		var want: float = main.world.wall_walk_y(s.pos)
		if absf(s.position.y - want) > 0.1:
			heights_ok = false
	_check(up.size() == posted.size() and heights_ok, "guards_climb_up_and_stand_on_the_walls",
		"%d of %d at their wall posts, heights %s" % [up.size(), posted.size(), heights_ok])
	var patrol_route_up: bool = patrol != null and (patrol.patrol_route as Array).all(func(q): return main.world.is_wall_walk(main.world.cell_of(q)))
	_check(patrol != null and patrol_route_up and visited.size() >= 4, "a_patrol_walks_the_walls",
		"patrol %s, route on walls %s, wall tiles walked %d" % [patrol != null, patrol_route_up, visited.size()])
	# Ordered to follow: down they come.
	for s in _guards_list:
		s.mode = "follow"
	main._plan_guard_duty()
	for i in 120:
		main._tick_army(0.1)
	var down: Array = _guards_list.filter(func(s): return not s.on_wall and main.world.is_walkable(s.pos))
	_check(down.size() == _guards_list.size(), "ordered_to_follow_they_come_down", "%d of %d down" % [down.size(), _guards_list.size()])
	for s in _guards_list:
		s.mode = "guard"
		s.guard_point = centre
	main._plan_guard_duty()
	for i in 300:
		main._tick_army(0.1)


# ---------- Saves ----------

func _saves() -> void:
	main.bench_mode = false
	var p = main.player
	p.floor_level = 0
	p.pos = main.world.cell_center(_c(1, 3))
	main.action_cooldown = 0.0
	main._use_wall()
	var up_before: int = _guards_list.filter(func(s): return s.on_wall).size()
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	for s in main.soldiers.duplicate():
		s.queue_free()
	main.soldiers.clear()
	for c in main.buildings.keys():
		main._remove_structure(c)
	p.floor_level = 0
	main._apply_save(saved)
	await _frames(3)
	var up_after: int = main.soldiers.filter(func(s): return s.on_wall).size()
	var new_keys: Array = ["wall_walk", "on_wall", "floor_level"].filter(func(k): return saved.has(k))
	_check(up_before >= 3 and up_after == up_before and p.floor_level == 2 and main.world.wall_walk_ok(p.pos) and new_keys.is_empty(),
		"save_and_load_on_the_walls_nothing_new_saved", "guards up %d -> %d, you on floor %d, new keys %s" % [up_before, up_after, p.floor_level, str(new_keys)])
	_guards_list = main.soldiers.duplicate()
	main.action_cooldown = 0.0
	main._use_wall()
	main.bench_mode = true


# ---------- A wall taken down ----------

func _gone() -> void:
	var s = null
	for so in _guards_list:
		if so.on_wall:
			s = so
			break
	if s == null:
		_check(false, "wall_gone_guard_comes_down", "nobody on a wall")
		return
	var cell: Vector2i = main.world.cell_of(s.pos)
	main._remove_structure(cell)
	await _frames(2)
	for i in 5:
		main._tick_army(0.1)
	_check(not s.on_wall and main.world.is_walkable(s.pos), "wall_gone_guard_comes_down", "on wall %s at %s" % [s.on_wall, str(main.world.cell_of(s.pos) - o)])


# ---------- ?wallWalk=0 ----------

func _off() -> void:
	var p = main.player
	p.pos = main.world.cell_center(_c(1, 3))
	main.action_cooldown = 0.0
	var centre: Vector2 = main.world.cell_center(_c(W / 2, H / 2))
	var s = main._spawn_soldier(centre, -1.0, "guard", centre, "legionary")
	main._plan_guard_duty()
	_check(main.world.wall_walk.is_empty() and not main._use_wall() and p.floor_level == 0 and (s.guard_post == Vector2.INF or not main.world.is_wall_walk(main.world.cell_of(s.guard_post))),
		"off_nobody_on_the_walls")
