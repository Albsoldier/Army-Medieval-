## Phase 14D (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): walls, gates, towers.
##   joins       a wall in an L, a T and a cross, an end and a lone post: each
##               tile drawn as the piece its neighbours make (mask), of its
##               kind and level; taking one down redraws its neighbours
##   collision   walls block everyone, gates let people through and stop
##               wolves: as before, the same tiles
##   gate        opens as you come near (leaves swing), shuts when you've
##               gone; opens for a soldier too; with ?defences=0 none of this
##   levels      a wall, a gate and an oil gate at levels 2 and 3 (14C): the
##               level's pieces, no 14C trim on top
##   tower       its guard posts outside its door on open ground; a soldier
##               on guard takes one and gets there
##   saves       no new save data: a save loads its walls drawn to their joins
## Prints DEF_TEST <name> PASS|FAIL and DEF_TEST_DONE passed/total.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Models = preload("res://scripts/enterable_models.gd")

var main: Node
var bench
var passed := 0
var total := 0
var _spot := Vector2.ZERO


func _initialize() -> void:
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("DEF_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("DEF_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261216
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	_spot = spots["empty"]
	bench._go(_spot)
	main.home = _spot
	main.clock = main.DAY_LENGTH * 0.3
	main.started = true
	for k in main.player.inventory:
		main.player.inventory[k] = 900
	if Structure.use_defences:
		await _joins()
		await _gate()
		await _levels()
		await _tower()
		await _saves()
	else:
		await _off()
	print("DEF_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


## A clear square of `n` x `n` tiles near you (its corner), or (-1, -1).
func _clear_square(n: int, from := Vector2i(-99999, 0)) -> Vector2i:
	var c: Vector2i = main.world.cell_of(main.player.pos) if from.x == -99999 else from
	for r in range(3, 60):
		for dx in range(-r, r + 1):
			for o in [c + Vector2i(dx, r), c + Vector2i(dx, -r), c + Vector2i(r, dx), c + Vector2i(-r, dx)]:
				var ok := true
				for z in n:
					for x in n:
						if not main.world.can_build(o + Vector2i(x, z)):
							ok = false
							break
					if not ok:
						break
				if ok:
					return o
	return Vector2i(-1, -1)


func _mesh_of(b) -> Mesh:
	var m := b.get_node_or_null("Model") as MeshInstance3D
	return m.mesh if m else null


# ---------- Joins ----------

func _joins() -> void:
	var o := _clear_square(7)
	if o.x < 0:
		_check(false, "joins_room")
		return
	# An L (corner at o+1,1), a T (o+1,4 with arms east, west and south), a
	# cross at (o+5,4), an end at (o+5,1), a lone post at (o+5,6)... drawn as:
	#   row 1: (1,1) (2,1) (3,1)          corner going east and south
	#   col 1: (1,2) (1,3) (1,4) (1,5)    down to a T at (1,4) with (0,4)
	#   cross: (4,4) with (3,4)(5,4)(4,3)(4,5)
	var cells := [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(1, 2), Vector2i(1, 3), Vector2i(1, 4), Vector2i(1, 5), Vector2i(0, 4),
		Vector2i(4, 4), Vector2i(3, 4), Vector2i(5, 4), Vector2i(4, 3), Vector2i(4, 5), Vector2i(6, 1)]
	for c in cells:
		main._add_structure("stone_wall" if c.x >= 3 and c.y >= 3 else "wood_wall", o + c)
	await _frames(3)
	var want := {Vector2i(1, 1): 2 | 4, Vector2i(2, 1): 2 | 8, Vector2i(3, 1): 8, Vector2i(1, 4): 1 | 4 | 8, Vector2i(4, 4): 15, Vector2i(6, 1): 0, Vector2i(1, 5): 1}
	var bad := []
	for c in want:
		var b = main.buildings[o + c]
		if b._mask != want[c] or _mesh_of(b) != Models.defence(b.kind, want[c], 1, b.step_side)["mesh"]:
			bad.append("%s: mask %d (want %d)" % [c, b._mask, want[c]])
	_check(bad.is_empty(), "walls_drawn_as_their_joins_corner_T_cross_end_lone", str(bad))
	# Collision as before: every wall tile blocks.
	var blocks: bool = cells.all(func(c): return not main.world.is_walkable(main.world.cell_center(o + c)))
	_check(blocks, "walls_block_the_same_tiles")
	# Take the cross's middle down: its four neighbours become ends.
	main._remove_structure(o + Vector2i(4, 4))
	await _frames(2)
	var ends := [Vector2i(3, 4), Vector2i(5, 4), Vector2i(4, 3), Vector2i(4, 5)].all(func(c): return main.buildings[o + c]._mask == 0)
	_check(ends, "taken_down_neighbours_redrawn")
	for c in main.buildings.keys():
		main._remove_structure(c)


# ---------- The gate ----------

func _gate() -> void:
	var o := _clear_square(5)
	for x in [0, 1, 3, 4]:
		main._add_structure("wood_wall", o + Vector2i(x, 2))
	main._add_structure("gate", o + Vector2i(2, 2))
	var g = main.buildings[o + Vector2i(2, 2)]
	await _frames(2)
	_check(g.is_gate() and g._mask == 10 and _mesh_of(g) == Models.defence("gate", 10, 1)["mesh"], "gate_in_the_wall_line", "mask %d" % g._mask)
	var p = main.player
	p.pos = main.world.cell_center(o + Vector2i(2, 0))
	for i in 3:
		main._tick_gates(0.3)
	for i in 30:
		await _frames(1)
	await create_timer(0.7).timeout
	var shut_far: bool = g.gate_open < 0.01
	p.pos = main.world.cell_center(o + Vector2i(2, 1))
	main._gate_timer = 0.0
	main._tick_gates(0.3)
	await create_timer(0.7).timeout
	await _frames(2)
	var opened: bool = g.gate_open > 0.99
	var swung: bool = absf((g._leaves[0] as Node3D).rotation.y - float(g._leaves[0].get_meta("base"))) > 1.2
	# Walk through it (as before: people pass a gate's tile).
	var start: Vector2 = p.pos
	for i in 40:
		p.move(Vector2(0, 1), 1.0 / 60.0)
	var through: bool = main.world.cell_of(p.pos).y >= o.y + 3
	# Wolves still can't.
	var wolf_blocked: bool = not main.world.is_walkable(g.pos, true) and main.world.is_walkable(g.pos, false)
	p.pos = main.world.cell_center(o + Vector2i(2, 4)) + Vector2(0, 60)
	main._gate_timer = 0.0
	main._tick_gates(0.3)
	await create_timer(0.8).timeout
	await _frames(2)
	var shut_again: bool = g.gate_open < 0.01
	_check(shut_far and opened and swung and through and wolf_blocked and shut_again, "gate_opens_for_you_shuts_behind_wolves_still_stopped",
		"shut far %s, opened %s (swung %s), walked through %s, wolves stopped %s, shut again %s" % [shut_far, opened, swung, through, wolf_blocked, shut_again])
	# A soldier coming opens it too.
	var s = main._spawn_soldier(main.world.cell_center(o + Vector2i(2, 1)), -1.0, "hold", main.world.cell_center(o + Vector2i(2, 1)), "legionary")   # (standing by it)
	main._gate_timer = 0.0
	main._tick_gates(0.3)
	await create_timer(0.7).timeout
	await _frames(2)
	_check(g.gate_open > 0.99, "gate_opens_for_a_soldier")
	main.soldiers.erase(s)
	s.queue_free()
	for c in main.buildings.keys():
		main._remove_structure(c)


# ---------- Levels ----------

func _levels() -> void:
	var o := _clear_square(4)
	main._add_structure("stone_wall", o + Vector2i(0, 1))
	main._add_structure("gate", o + Vector2i(1, 1))
	main._add_structure("oil_gate", o + Vector2i(2, 1))
	await _frames(2)
	var bad := []
	for lv in [2, 3]:
		for b in main.buildings.values():
			b.set_level(lv)
		await _frames(2)
		for b in main.buildings.values():
			var leaf_ok := true
			if b.is_gate():
				leaf_ok = (b._leaves[0].get_child(0) as MeshInstance3D).mesh == Models.gate_leaf(b.kind, lv)
			if _mesh_of(b) != Models.defence(b.kind, b._mask, lv, b.step_side)["mesh"] or b.get_node_or_null("Trim") != null or not leaf_ok:
				bad.append("%s L%d" % [b.kind, lv])
	_check(bad.is_empty(), "levels_draw_the_levels_pieces_no_trim", str(bad))
	for c in main.buildings.keys():
		main._remove_structure(c)


# ---------- The tower's guard posts ----------

func _tower() -> void:
	bench._go(_spot)
	main.build_facing = 0
	var c: Vector2i = main.world.cell_of(main.player.pos)
	var at := Vector2i(-1, -1)
	for r in range(4, 40):
		if main._build_problem("archer_tower", c + Vector2i(r, 0)) == "":
			at = c + Vector2i(r, 0)
			break
	main._try_build("archer_tower", at)
	var t = main.buildings[at]
	var centre: Vector2 = t.door_pos() + Vector2(0, 60)
	var post: Array = main._guard_post_at(t.door_pos(), centre)
	_check(post[0] != Vector2.INF and main.world.is_walkable(post[0]) and main._building_at(main.world.cell_of(post[0])) == null, "tower_guard_post_outside_its_door", str(post[0]))
	var s = main._spawn_soldier(centre, -1.0, "guard", centre, "archer")
	main._plan_guard_duty()
	var got: bool = s.guard_post != Vector2.INF
	for i in 150:
		main._tick_army(0.1)
	_check(got and s.pos.distance_to(s.guard_post) < 12.0, "tower_guard_takes_its_post", "post %s, at %s" % [str(s.guard_post), str(s.pos)])
	main.soldiers.erase(s)
	s.queue_free()
	main._demolish(at)


# ---------- Saves ----------

func _saves() -> void:
	main.bench_mode = false
	var o := _clear_square(4)
	for x in [0, 1, 2]:
		main._add_structure("stone_wall", o + Vector2i(x, 1))
	main._add_structure("stone_wall", o + Vector2i(1, 2))
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	for c in main.buildings.keys():
		main._remove_structure(c)
	main._apply_save(saved)
	await _frames(3)
	var mid = main.buildings.get(o + Vector2i(1, 1))
	_check(mid != null and mid._mask == 2 | 4 | 8 and _mesh_of(mid) == Models.defence("stone_wall", 14, 1)["mesh"] and not saved.has("gates"),
		"save_loads_walls_drawn_to_their_joins_nothing_new_saved")
	main.bench_mode = true


# ---------- ?defences=0 ----------

func _off() -> void:
	var o := _clear_square(3)
	main._add_structure("gate", o + Vector2i(1, 1))
	var g = main.buildings[o + Vector2i(1, 1)]
	_check(not g.is_gate() and g._mask == -1, "off_gates_as_before")
