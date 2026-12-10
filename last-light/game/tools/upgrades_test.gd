## Phase 14C (GRAPHICS_PHASE_14C_SETTLEMENT_UPGRADES.md): settlement upgrades.
##   data        every building type has levels 2 and 3, in the island's own
##               materials; the plans (14B) unchanged by them
##   interiors   at every level, a room's furniture below head height stands
##               only where the plan already has furniture or walls (not on
##               the floor you walk on), within the walls
##   per type    built, upgraded twice (paid, scaffolding up, E helps, the
##               work finishes): its level, name, health share, looks (its
##               room's meshes at the level, or a small building's trim);
##               refused at level 3; a room still walked into at level 3
##   effects     beds, barracks room, wheat, a tower's reach and blow, a
##               trap's and the oil's harm, a post's light: by level
##   refund      what its upgrades cost comes back too
##   saves       levels and work saved and loaded back; a save from before
##               14C: every building at level 1; with --upgrades=0 kept as is
## Prints UP_TEST <name> PASS|FAIL and UP_TEST_DONE passed/total.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Plans = preload("res://scripts/enterable_plans.gd")
const Models = preload("res://scripts/enterable_models.gd")
const Upgrades = preload("res://scripts/upgrades.gd")
const World = preload("res://scripts/world.gd")

var main: Node
var bench
var passed := 0
var total := 0
var _spot := Vector2.ZERO
const HEAD := 1.9   # below this, furniture must be where you can't walk anyway


func _initialize() -> void:
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("UP_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("UP_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261215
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
	main.unlocks.unlocked["beacon"] = true
	_rich()
	if main.use_upgrades:
		_data()
		_interiors()
		for kind in Structure.ORDER:
			await _one(kind)
		await _effects()
		await _saves()
	else:
		await _switched_off()
	print("UP_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _rich() -> void:
	for k in main.player.inventory:
		main.player.inventory[k] = 800


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _free_anchor(kind: String) -> Vector2i:
	main.build_facing = 0
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(3, 60):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r), c + Vector2i(r, dx), c + Vector2i(-r, dx)]:
				if kind == "dock":
					if main._build_problem(kind, cell) == "":
						return cell
				elif main._build_problem(kind, cell) == "":
					return cell
	return Vector2i(-1, -1)


func _dock_cell() -> Vector2i:
	var c0: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(2, 300):
		for dx in range(-r, r + 1):
			for c in [c0 + Vector2i(dx, r), c0 + Vector2i(dx, -r), c0 + Vector2i(r, dx), c0 + Vector2i(-r, dx)]:
				if main._build_problem("dock", c) == "":
					return c
	return Vector2i(-1, -1)


# ---------- Data ----------

func _data() -> void:
	var missing := Structure.TYPES.keys().filter(func(k): return not Upgrades.has(k))
	var bad := []
	for kind in Upgrades.LEVELS:
		for lv in [2, 3]:
			var c: Dictionary = Upgrades.cost(kind, lv)
			if c.is_empty() or Upgrades.level_name(kind, lv) == "":
				bad.append("%s %d" % [kind, lv])
			for item in c:
				if not main.ITEM_NAMES.has(item) or int(c[item]) <= 0:
					bad.append("%s %d: %s" % [kind, lv, item])
	_check(missing.is_empty() and bad.is_empty(), "every_type_has_levels_in_the_islands_materials", "missing %s, bad %s" % [missing, bad])


# ---------- Interiors at every level ----------

## What a room gains at levels 2 and 3 below head height stands only where
## you can't walk anyway (or flat on the floor): no more furniture points on
## the floor you walk on than at level 1 (whose furniture is 14B's).
func _interiors() -> void:
	var bad := []
	var base := {}
	for kind in Plans.PLANS:
		var p: Dictionary = Plans.plan(kind)
		var hw := float(p["size"][0]) * 0.5
		var hd := float(p["size"][1]) * 0.5
		for lv in [1, 2, 3]:
			var m: ArrayMesh = Models.meshes(kind, lv)["decor"]
			var on_floor := 0
			var outside := 0
			for s in m.get_surface_count():
				var v: PackedVector3Array = m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
				for q in v:
					if absf(q.x) > hw - 0.05 or absf(q.z) > hd - 0.05:
						outside += 1
					if q.y > 0.2 and q.y < HEAD and Plans.can_stand(kind, Vector2(q.x, q.z)):
						on_floor += 1
			if lv == 1:
				base[kind] = on_floor
			if on_floor > int(base.get(kind, 0)) or outside > 0:
				bad.append("%s %d: %d on the floor (level 1: %d), %d past the walls" % [kind, lv, on_floor, int(base.get(kind, 0)), outside])
	_check(bad.is_empty(), "interiors_at_every_level_keep_the_floor_clear", str(bad) if not bad.is_empty() else str(base))


# ---------- One type ----------

func _one(kind: String) -> void:
	bench._go(_spot)
	_rich()
	main.player.floor_level = 0
	await _frames(2)
	var cell := _dock_cell() if kind == "dock" else _free_anchor(kind)
	if cell.x < 0 or not main._try_build(kind, cell):
		_check(false, kind + "_upgrades", "couldn't build it")
		return
	var b = main.buildings.get(cell)
	main.player.pos = b.door_pos() + Vector2(0, 10) if b.enterable else b.pos + Vector2(0, 14)
	if kind == "dock":
		main.player.pos = main.world.cell_center(cell + Vector2i(0, -1)) if main.world.is_walkable(main.world.cell_center(cell + Vector2i(0, -1))) else b.pos
	await _frames(20)
	var notes := []
	var ok := true
	for to in [2, 3]:
		var inv: Dictionary = main.player.inventory.duplicate()
		var hp_share: float = b.hp / b.full_hp()
		if not main._try_upgrade(b):
			ok = false
			notes.append("refused %d" % to)
			break
		var paid := true
		for item in Upgrades.cost(kind, to):
			if main.player.count(item) != int(inv[item]) - int(Upgrades.cost(kind, to)[item]):
				paid = false
		var scaffold: bool = b.get_node_or_null("Scaffold") != null
		var again: bool = not main._try_upgrade(b)   # (no second upgrade while the work goes on)
		var left0: float = b.build_left
		main.action_cooldown = 0.0
		main._help_cd = 0.0
		main._use_building(b)   # E helps
		var helped: bool = b.build_left <= left0 - Upgrades.HELP + 0.01
		var card: Dictionary = main._building_card_model(b, "")
		var card_ok: bool = str(card.get("use", "")) == "Help build" and float(card.get("progress", -1.0)) >= 0.0
		for i in 2000:
			main._tick_upgrades(0.1)
			if b.build_to == 0:
				break
		await _frames(3)
		var looks := true
		if b.enterable:
			looks = (b.get_node("Model") as MeshInstance3D).mesh == Models.meshes(kind, to)["lower"] and (b.get_node("Decor") as MeshInstance3D).mesh == Models.meshes(kind, to)["decor"]
		elif Structure.use_defences and kind in Structure.DEFENCE_KINDS:
			looks = (b.get_node("Model") as MeshInstance3D).mesh == Models.defence(kind, b._mask, to, b.step_side)["mesh"]   # (Phase 14D: walls and gates draw their levels in their pieces)
		else:
			looks = b.get_node_or_null("Trim") != null and (b.get_node("Trim") as MeshInstance3D).mesh == Models.trim(kind, to)
		var done: bool = b.level == to and b.build_to == 0 and b.get_node_or_null("Scaffold") == null and b.display_name() == Upgrades.level_name(kind, to)
		var hp_ok := absf(b.hp / b.full_hp() - hp_share) < 0.01 and is_equal_approx(b.full_hp(), Structure.max_hp(kind) * Upgrades.hp_factor(to))
		if not (paid and scaffold and again and helped and card_ok and done and looks and hp_ok):
			ok = false
			notes.append("level %d: paid %s scaffold %s again-refused %s helped %s card %s done %s looks %s hp %s" % [to, paid, scaffold, again, helped, card_ok, done, looks, hp_ok])
	var at_top: bool = not main._try_upgrade(b) and main._upgrade_problem(b) == "It's as fine as it gets."
	# A room at level 3: still walked into through its door.
	var walked := true
	if b.enterable:
		var p = main.player
		var door: Array = Plans.plan(kind)["door"]
		var hd := float(Plans.plan(kind)["size"][1]) * 0.5
		var inside_t := Vector2((float(door[0]) + float(door[1])) * 0.5, hd - 1.2)
		p.pos = b.door_pos() + Vector2(0, 8).rotated(-b.facing * PI / 2.0)
		for i in 160:
			var to_v: Vector2 = Plans.to_world(inside_t, b.room["centre"], b.facing) * World.TILE - p.pos
			if to_v.length() < 2.0:
				break
			p.move(to_v.normalized(), 1.0 / 60.0)
		walked = b.has_inside(p.pos)
		if not walked:
			print("UP_DEBUG %s walk ended at %s (door %s)" % [kind, str(Plans.to_local(p.pos / World.TILE, b.room["centre"], b.facing)), str(b.door_pos())])
		await create_timer(0.6).timeout   # (the roof fades over 0.3 s)
		await _frames(2)
		walked = walked and b.fade() < 0.5
	_check(ok and at_top and walked, kind + "_upgrades_to_level_3", "%s; at level 3: refused %s; walked in %s" % [", ".join(PackedStringArray(notes)) if not notes.is_empty() else "both levels built", at_top, walked])
	# Taken down: what it and its upgrades cost comes back (all of it, within the undo time).
	var inv2: Dictionary = main.player.inventory.duplicate()
	var want: Dictionary = (Structure.info(kind)["cost"] as Dictionary).duplicate()
	for item in Upgrades.spent(kind, 3):
		want[item] = int(want.get(item, 0)) + int(Upgrades.spent(kind, 3)[item])
	main._demolish(cell)
	var back := true
	for item in want:
		if main.player.count(item) != int(inv2.get(item, 0)) + int(want[item]):
			back = false
	_check(back, kind + "_refund_includes_upgrades", str(want))


# ---------- Effects ----------

func _effects() -> void:
	bench._go(_spot)
	_rich()
	var out := {}
	for kind in ["house", "barracks", "field", "archer_tower", "torch_post"]:
		var cell := _free_anchor(kind)
		main._try_build(kind, cell)
		var b = main.buildings[cell]
		var row := []
		for lv in [1, 2, 3]:
			b.set_level(lv)
			match kind:
				"house":
					row.append(main._beds([b]))
				"barracks":
					row.append(main._army_capacity())
				"field":
					row.append(main._field_wheat(b))
				"archer_tower":
					row.append([snappedf(Structure.TOWER_RANGE * main._up(b, Upgrades.REACH, 1.0), 0.1), int(main._up(b, Upgrades.TOWER_HIT, Structure.TOWER_DAMAGE))])
				"torch_post":
					row.append(snappedf(b.radius, 0.1))
		out[kind] = row
		main._demolish(cell)
	var want := {"house": [2, 3, 4], "barracks": [10, 12, 15], "field": [10, 12, 14],
		"archer_tower": [[160.0, 2], [176.0, 2], [192.0, 3]], "torch_post": [80.0, 88.0, 96.0]}
	_check(JSON.stringify(out) == JSON.stringify(want), "effects_by_level_through_existing_numbers", JSON.stringify(out))


# ---------- Saves ----------

func _clear() -> void:
	for b in main.buildings.values():
		main._remove_structure(b.cell)


func _saves() -> void:
	main.bench_mode = false
	bench._go(_spot)
	_rich()
	_clear()
	var h := _free_anchor("house")
	main._try_build("house", h)
	var w := _free_anchor("wood_wall")
	main._try_build("wood_wall", w)
	var hb = main.buildings[h]
	hb.set_level(2)
	hb.set_work(3, 33.0)
	main.buildings[w].set_level(3)
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	var ups: Dictionary = saved.get("upgrades", {})
	var rows_ok: bool = (saved["structures"] as Array).all(func(st): return (st as Array).size() in [5, 6])
	_check(rows_ok and JSON.stringify(ups.get("%d,%d" % [h.x, h.y], [])) == "[2,3,33.0]" and JSON.stringify(ups.get("%d,%d" % [w.x, w.y], [])) == "[3,0,0.0]",
		"save_upgrades_rows_as_before", JSON.stringify(ups))
	_clear()
	main._apply_save(saved)
	await _frames(3)
	var h2 = main.buildings.get(h)
	var w2 = main.buildings.get(w)
	_check(h2 != null and h2.level == 2 and h2.build_to == 3 and absf(h2.build_left - 33.0) < 1.0 and h2.get_node_or_null("Scaffold") != null
		and w2 != null and w2.level == 3 and (w2.get_node_or_null("Trim") != null or (Structure.use_defences and (w2.get_node("Model") as MeshInstance3D).mesh == Models.defence("wood_wall", w2._mask, 3, w2.step_side)["mesh"])), "save_loads_levels_and_work",
		"house %s, wall %s" % [str([h2.level, h2.build_to, h2.build_left, h2.get_node_or_null("Scaffold") != null]) if h2 else "none", str([w2.level, w2.get_node_or_null("Trim") != null]) if w2 else "none"])
	# Before 14C: no "upgrades": everything at level 1, nothing under way.
	var old := saved.duplicate(true)
	old.erase("upgrades")
	_clear()
	main._apply_save(old)
	await _frames(3)
	_check(main.buildings.values().all(func(b): return b.level == 1 and b.build_to == 0), "old_save_every_building_at_level_1")
	# A doctored save: a level out of range, a skipped level, an unknown tile: ignored.
	var bad := saved.duplicate(true)
	bad["upgrades"] = {"%d,%d" % [h.x, h.y]: [7, 0, 0], "%d,%d" % [w.x, w.y]: [1, 3, 10], "1,1": [3, 0, 0]}
	_clear()
	main._apply_save(bad)
	await _frames(3)
	_check(main.buildings.values().all(func(b): return b.level == 1 and b.build_to == 0), "bad_levels_in_a_save_ignored")
	main.bench_mode = true


# ---------- ?upgrades=0 ----------

func _switched_off() -> void:
	bench._go(_spot)
	_rich()
	var h := _free_anchor("house")
	main._try_build("house", h)
	var b = main.buildings[h]
	_check(not main._try_upgrade(b) and not main._building_card_model(b, "").has("upgrade") and main._beds([b]) == 2, "off_no_upgrades")
	main.bench_mode = false
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	saved["upgrades"] = {"%d,%d" % [h.x, h.y]: [2, 0, 0]}
	main._apply_save(saved)
	main.save_game()
	_check(JSON.stringify(main._last_save.get("upgrades", null)) == JSON.stringify(saved["upgrades"]) and b.level == 1, "off_save_levels_kept_as_is")
	main.bench_mode = true
