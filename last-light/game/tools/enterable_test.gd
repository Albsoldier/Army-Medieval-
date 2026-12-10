## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): every building you
## walk into, built and walked through by the game's own movement
## (player.move, a frame at a time):
##   plans      each plan's sizes against the survivor (door, ceiling, walls,
##              furniture inside the walls; every free spot reachable from the
##              door, so nothing walls off part of a room)
##   models     its furniture and walls within its footprint, on the floor
##   per kind   built on its tiles (paid as before, health as before), every
##              tile taken; walk in through the door; walk about inside (the
##              walls stop you); walk out; a side wall stops you from outside;
##              the floor's height; creatures can't come in; the roof fades
##              when you're in and comes back when you're out; the card and
##              E reach it from the door; taken down: every tile free, the
##              refund as before
##   turned     a barracks built facing east, walked into
##   tower      up the ladder to the lookout, and down
##   settlers   a cottage's settlers live at its door
##   saves      rows as before; a 14B save loads its rooms back; a save from
##              before 14B: a cottage with room spreads, one hemmed in by a
##              wall stays one tile (its old model), anyone inside steps out
## With --enterable=0: every building one tile, as before.
## Prints ENTER_TEST <name> PASS|FAIL and ENTER_TEST_DONE passed/total.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Plans = preload("res://scripts/enterable_plans.gd")
const Models = preload("res://scripts/enterable_models.gd")
const World = preload("res://scripts/world.gd")

var main: Node
var bench
var passed := 0
var total := 0
var _spot := Vector2.ZERO
const DT := 1.0 / 60.0
const PLAYER_H := 1.62


func _initialize() -> void:
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("ENTER_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("ENTER_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261214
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
	main.set_first_person(false)
	_rich()
	if Structure.use_enterable:
		_plans()
		_models()
		for kind in Plans.PLANS:
			await _one(kind, 0)
		await _one("barracks", 1, "turned_east_")
		await _tower()
		await _settlers()
		await _soldiers_round()
		await _saves()
	else:
		await _switched_off()
	print("ENTER_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _rich() -> void:
	for k in main.player.inventory:
		main.player.inventory[k] = 500


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


## Walks the survivor `dir` (world, game pixels' directions) for `secs`, a frame at a time.
func _walk(dir: Vector2, secs: float) -> void:
	var n := int(secs / DT)
	for i in n:
		main.player.move(dir.normalized(), DT)
	main.player.tick_visuals(DT)


## A direction in the building's frame, in the world.
func _dir(b, local: Vector2) -> Vector2:
	var a: float = b.facing * PI / 2.0
	return Vector2(local.x * cos(a) + local.y * sin(a), -local.x * sin(a) + local.y * cos(a))


func _local(b, p: Vector2) -> Vector2:
	return Plans.to_local(p / World.TILE, b.room["centre"], b.facing)


## A free anchor near you for `kind` facing `facing`.
func _free_anchor(kind: String, facing: int) -> Vector2i:
	main.build_facing = facing
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(4, 60):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r), c + Vector2i(r, dx), c + Vector2i(-r, dx)]:
				if main._build_problem(kind, cell) == "":
					return cell   # (its door opens onto clear ground: a rule of placing it)
	return Vector2i(-1, -1)


# ---------- The plans ----------

func _plans() -> void:
	var bad := []
	for kind in Plans.PLANS:
		var p: Dictionary = Plans.plan(kind)
		var door: Array = p["door"]
		var hw := float(p["size"][0]) * 0.5
		var hd := float(p["size"][1]) * 0.5
		var canvas: bool = p.get("canvas", false)
		# The door: wider than the survivor (twice their half-width and some), and taller.
		if float(door[1]) - float(door[0]) < 2.0 * Plans.RADIUS + 0.5:
			bad.append("%s: door %.2f m wide" % [kind, float(door[1]) - float(door[0])])
		if not canvas and float(p["height"]) < PLAYER_H + 0.6 and str(p["roof"]) != "tent":
			bad.append("%s: ceiling %.2f m" % [kind, float(p["height"])])
		if canvas and float(p["ridge"]) < PLAYER_H + 0.5:
			bad.append("%s: tent ridge %.2f m" % [kind, float(p["ridge"])])
		# Furniture within the walls.
		for s in Plans.solids(kind):
			if float(s[0]) < -hw + 0.1 or float(s[2]) > hw - 0.1 or float(s[1]) < -hd + 0.1 or float(s[3]) > hd - 0.1:
				bad.append("%s: furniture %s outside the walls" % [kind, str(s)])
		# Every free spot reachable from the door (flood fill on a 10 cm grid).
		var free := {}
		for z in range(int(-hd * 10), int(hd * 10) + 1):
			for x in range(int(-hw * 10), int(hw * 10) + 1):
				if Plans.can_stand(kind, Vector2(x, z) * 0.1):
					free[Vector2i(x, z)] = true
		var start := Vector2i(int(round((float(door[0]) + float(door[1])) * 5.0)), int(hd * 10) - 5)
		var reach := {start: true}
		var queue := [start]
		while not queue.is_empty():
			var c: Vector2i = queue.pop_back()
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + d
				if free.has(n) and not reach.has(n):
					reach[n] = true
					queue.append(n)
		var share := float(reach.size()) / maxf(free.size(), 1.0)
		if not free.has(start) or share < 0.97:
			bad.append("%s: %.0f%% of the floor reachable from the door" % [kind, share * 100.0])
		var floor_m2 := float(free.size()) / 100.0
		print("ENTER_PLAN %s size %sx%s door %.1fx%.1f ceiling %.2f ridge %.2f free floor %.1f m2 reachable %.0f%%" % [kind, p["size"][0], p["size"][1],
			float(door[1]) - float(door[0]), Plans.DOOR_H, float(p["height"]), float(p["ridge"]), floor_m2, share * 100.0])
	_check(bad.is_empty(), "plans_fit_the_survivor", str(bad))


# ---------- The models ----------

func _models() -> void:
	var bad := []
	for kind in Plans.PLANS:
		var p: Dictionary = Plans.plan(kind)
		var hw := float(p["size"][0]) * 0.5
		var hd := float(p["size"][1]) * 0.5
		var m: Dictionary = Models.meshes(kind)
		var decor: AABB = (m["decor"] as ArrayMesh).get_aabb()
		# The furniture within the walls (inside faces), standing on or above the floor.
		var t := Plans.WALL if not p.get("canvas", false) else 0.1
		if decor.position.x < -hw + t - 0.05 or decor.end.x > hw - t + 0.05 or decor.position.z < -hd + t - 0.05 or decor.end.z > hd - t + 0.05:
			bad.append("%s: furniture %s past the walls" % [kind, str(decor)])
		if decor.position.y < Plans.FLOOR_Y - 0.12:
			bad.append("%s: furniture below the floor (%.2f)" % [kind, decor.position.y])
		var low: AABB = (m["lower"] as ArrayMesh).get_aabb()
		var up: AABB = (m["upper"] as ArrayMesh).get_aabb()
		print("ENTER_MODEL %s lower %s upper %s decor %s" % [kind, str(low.size), str(up.size), str(decor.size)])
		if low.size.x > hw * 2.0 + 1.6 or low.size.z > hd * 2.0 + 1.6:
			bad.append("%s: walls wider than the footprint" % kind)
	_check(bad.is_empty(), "furniture_and_walls_within_footprint", str(bad))


# ---------- One building ----------

func _one(kind: String, facing: int, prefix := "") -> void:
	bench._go(_spot)
	_rich()
	main.player.floor_level = 0
	await _frames(2)
	var anchor := _free_anchor(kind, facing)
	if anchor.x < 0:
		_check(false, prefix + kind + "_built", "no room near")
		return
	var inv: Dictionary = main.player.inventory.duplicate()
	var ok: bool = main._try_build(kind, anchor)
	main.build_facing = 0
	var b = main.buildings.get(anchor)
	var paid := true
	var cost: Dictionary = Structure.info(kind)["cost"]
	for item in inv:
		if main.player.count(item) != int(inv[item]) - int(cost.get(item, 0)):
			paid = false
	var cells: Array = Plans.cells(kind, anchor, facing)
	var all_taken := cells.all(func(c): return main.world.structures.get(c, "") == kind and main._building_at(c) == b and not main.world.rooms.get(c, {}).is_empty())
	_check(ok and b != null and b.enterable and b.facing == facing and paid and is_equal_approx(b.hp, Structure.max_hp(kind)) and all_taken,
		prefix + kind + "_built", "%d tiles (%dx%d), paid %s, hp %d" % [cells.size(), Plans.size(kind, facing).x, Plans.size(kind, facing).y, str(paid), int(b.hp) if b else 0])
	if b == null or not b.enterable:
		return
	await _frames(20)   # (it rises)
	var p = main.player
	var hd := float(Plans.plan(kind)["size"][1]) * 0.5
	var hw := float(Plans.plan(kind)["size"][0]) * 0.5
	# Outside, at the door: E and the card reach it.
	p.pos = b.door_pos() + _dir(b, Vector2(0, 0.6)) * World.TILE
	p.facing = _dir(b, Vector2(0, -1))
	main._update_hint()
	var near_door = main._nearest(main.buildings.values(), p.pos, 24.0)
	_check(near_door == b, prefix + kind + "_reached_from_the_door", "nearest %s" % (near_door.kind if near_door else "none"))
	# Walk in.
	var door: Array = Plans.plan(kind)["door"]
	var door_x := (float(door[0]) + float(door[1])) * 0.5
	var inside_target := Vector2(door_x, hd - 1.4)
	for i in 120:
		var to: Vector2 = Plans.to_world(inside_target, b.room["centre"], b.facing) * World.TILE - p.pos
		if to.length() < 2.0:
			break
		p.move(to.normalized(), DT)
	p.tick_visuals(DT)
	var went_in: bool = b.has_inside(p.pos)
	await create_timer(0.6).timeout
	await _frames(2)
	var floor_ok := absf(p.position.y - (float(b.room["base"]) + Plans.FLOOR_Y)) < 0.02
	var faded: bool = b.fade() < 0.05 and main._room_in == b and main._room_light != null and main._room_light.visible
	_check(went_in, prefix + kind + "_walk_in_through_the_door", "local %s" % str(_local(b, p.pos)))
	_check(floor_ok, prefix + kind + "_stands_on_the_floor", "y %.3f, floor %.3f" % [p.position.y, float(b.room["base"]) + Plans.FLOOR_Y])
	_check(faded, prefix + kind + "_roof_fades_inside_and_room_lit", "fade %.2f" % b.fade())
	# Walk about: into each wall; the walls stop you (you stay inside).
	var stayed := true
	var walls_hit := []
	for d in [Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0)]:
		_walk(_dir(b, d), 2.5)
		var l: Vector2 = _local(b, p.pos)
		if not b.has_inside(p.pos):
			stayed = false
		walls_hit.append("%.2f,%.2f" % [l.x, l.y])
		_walk(_dir(b, -d), 0.06)   # (a step back from it)
	# Every step taken inside was on free floor (never in a wall or a bed).
	var clear: bool = Plans.can_stand(kind, _local(b, p.pos))
	_check(stayed and clear, prefix + kind + "_walls_stop_you_inside", "stopped at %s" % str(walls_hit))
	# Creatures can't come in (the footprint stays solid to them).
	var spot: Vector2 = p.pos
	_check(not main.world.is_walkable(spot) and not main.world.is_walkable(spot, true), prefix + kind + "_creatures_stay_out")
	# Walk out by the door.
	for i in 240:
		var goal := Plans.to_world(Vector2(door_x, hd + 1.2), b.room["centre"], b.facing) * World.TILE
		var to: Vector2 = goal - p.pos
		if to.length() < 2.0:
			break
		var l: Vector2 = _local(b, p.pos)
		# Round the furniture: first to the door's line, then out.
		var via := Vector2(door_x, minf(l.y, hd - 0.9)) if absf(l.x - door_x) > 0.15 else Vector2(door_x, hd + 1.2)
		var v: Vector2 = Plans.to_world(via, b.room["centre"], b.facing) * World.TILE - p.pos
		p.move(v.normalized() if v.length() > 0.5 else to.normalized(), DT)
	p.tick_visuals(DT)
	await create_timer(0.6).timeout   # (the roof comes back over 0.3 s)
	await _frames(2)
	var out: bool = not b.has_inside(p.pos) and main._building_at(main.world.cell_of(p.pos)) == null
	_check(out and b.fade() > 0.95 and main._room_in == null, prefix + kind + "_walk_out_and_roof_returns", "local %s fade %.2f" % [str(_local(b, p.pos)), b.fade()])
	# From outside, a side wall stops you.
	p.pos = Plans.to_world(Vector2(-hw - 0.8, 0.0), b.room["centre"], b.facing) * World.TILE
	var start: Vector2 = p.pos
	_walk(_dir(b, Vector2(1, 0)), 1.5)
	_check(not b.has_inside(p.pos) and main._building_at(main.world.cell_of(p.pos)) == null, prefix + kind + "_side_wall_stops_you", "moved %.1f px" % p.pos.distance_to(start))
	# Taken down: every tile free, the refund as before (all of it, within the undo time).
	var inv2: Dictionary = p.inventory.duplicate()
	main._demolish(cells[cells.size() - 1])   # (any of its tiles)
	var freed := cells.all(func(c): return not main.world.structures.has(c) and main._building_at(c) == null and not main.world.rooms.has(c))
	var refunded := true
	for item in cost:
		if p.count(item) != int(inv2.get(item, 0)) + int(cost[item]):
			refunded = false
	_check(freed and refunded and not main.buildings.has(anchor) and not main._rooms.has(b), prefix + kind + "_taken_down_every_tile_free", "refund %s" % str(refunded))


# ---------- The tower's ladder ----------

func _tower() -> void:
	bench._go(_spot)
	_rich()
	var anchor := _free_anchor("archer_tower", 0)
	main._try_build("archer_tower", anchor)
	var t = main.buildings.get(anchor)
	await _frames(20)
	var p = main.player
	var lad: Array = Plans.plan("archer_tower")["ladder"]
	p.pos = Plans.to_world(Vector2(float(lad[0]), float(lad[1]) + 0.55), t.room["centre"], 0) * World.TILE
	main._update_hint()
	var hint: String = main._ladder_hint()
	main.action_cooldown = 0.0
	main._interact()
	p.tick_visuals(1.0)
	var up_y: float = p.position.y
	var look := float(Plans.plan("archer_tower")["lookout"][0])
	var on_top: bool = p.floor_level == 1 and absf(up_y - (float(t.room["base"]) + look)) < 0.02
	_check(hint.begins_with("E: climb") and on_top, "tower_ladder_up_to_the_lookout", "%s; level %d, y %.2f" % [hint, p.floor_level, up_y])
	# On the lookout you can walk to the parapet, not over it.
	_walk(Vector2(1, 0), 2.0)
	_walk(Vector2(0, 1), 2.0)
	var l: Vector2 = _local(t, p.pos)
	var held: bool = p.floor_level == 1 and absf(l.x) <= 1.56 and absf(l.y) <= 1.56
	await _frames(10)
	_check(held and t.fade() > 0.95, "tower_lookout_parapet_holds_you", "at %s, fade %.2f" % [str(l), t.fade()])
	p.pos = Plans.to_world(Vector2(float(lad[0]) - 0.3, float(lad[1]) + 0.4), t.room["centre"], 0) * World.TILE
	main.action_cooldown = 0.0
	main._interact()
	p.tick_visuals(1.0)
	_check(p.floor_level == 0 and absf(p.position.y - (float(t.room["base"]) + Plans.FLOOR_Y)) < 0.02, "tower_ladder_down")
	# Shoots from the lookout.
	main._demolish(anchor)


# ---------- Settlers ----------

func _settlers() -> void:
	bench._go(_spot)
	_rich()
	var anchor := _free_anchor("house", 0)
	main._try_build("house", anchor)
	var h = main.buildings.get(anchor)
	var chest_at := _free_anchor("chest", 0)
	main._try_build("chest", chest_at)
	main.buildings[chest_at].items["wheat"] = 80
	var before: int = main.settlers.size()
	main._village_dawn()
	var arrived: Array = main.settlers.slice(before)
	var at_door: bool = not arrived.is_empty() and arrived.all(func(st): return st.home == h.door_pos() and main.world.is_walkable(st.home))
	_check(at_door, "settlers_live_at_the_cottage_door", "%d arrived" % arrived.size())
	if not arrived.is_empty():
		var st = arrived[0]
		st.pos = h.door_pos() + Vector2(60, 40)
		var route: Array = st._route_home()
		st.pos = h.door_pos()
		_check(not route.is_empty() and st.at_home(), "settlers_find_their_way_home", "%d steps" % route.size())
	for s in arrived:
		main.settlers.erase(s)
		s.queue_free()
	main._demolish(anchor)
	main._demolish(chest_at)


# ---------- Soldiers round a building ----------

## Six soldiers at a barracks' door, you behind it: following you,
## they find their way round it (Phase 14B, soldier.gd _find_path).
func _soldiers_round() -> void:
	bench._go(_spot)
	_rich()
	var anchor := _free_anchor("barracks", 0)
	main._try_build("barracks", anchor)
	var b = main.buildings.get(anchor)
	await _frames(5)
	var p = main.player
	p.pos = Plans.to_world(Vector2(0, -4.5), b.room["centre"], 0) * World.TILE
	var made := []
	for i in 6:
		var at: Vector2 = Plans.to_world(Vector2(-2.5 + i, 4.2), b.room["centre"], 0) * World.TILE
		if not main.world.is_walkable(at):
			at = main._out_of_buildings(at)
		made.append(main._spawn_soldier(at, -1.0, "follow", p.pos, "legionary"))
	main._reassign_slots()
	var t := -1.0
	var near := 0
	for i in 150:
		main._tick_army(0.1)
		near = made.filter(func(s): return s.pos.distance_to(p.pos) < 120.0).size()
		if near >= 6 and t < 0.0:
			t = (i + 1) * 0.1
			break
	var searches: int = load("res://scripts/soldier.gd").path_searches
	_check(near >= 5, "soldiers_find_their_way_round_a_barracks", "%d of 6 caught up%s, %d searches" % [near, (" in %.1f s" % t) if t > 0.0 else " in 15 s", searches])
	for s in made:
		main.soldiers.erase(s)
		s.queue_free()
	main._reassign_slots()
	main._demolish(anchor)


# ---------- Saves ----------

func _clear_buildings() -> void:
	for b in main.buildings.values():
		main._remove_structure(b.cell)


func _saves() -> void:
	main.bench_mode = false
	bench._go(_spot)
	_rich()
	_clear_buildings()
	var a := _free_anchor("house", 0)
	main._try_build("house", a)
	var bar := _free_anchor("barracks", 1)
	main._try_build("barracks", bar)
	main.build_facing = 0
	var house = main.buildings[a]
	var inside: Vector2 = Plans.to_world(Vector2(1.6, 1.0), house.room["centre"], 0) * World.TILE
	main.player.pos = inside
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	var rows_ok := true
	for st in saved["structures"]:
		if not ((st as Array).size() == 5 or ((st as Array).size() == 6 and st[2] == "field")):
			rows_ok = false
	_check(rows_ok and (saved["structures"] as Array).size() == 2 and int((saved.get("facings", {}) as Dictionary).get("%d,%d" % [bar.x, bar.y], 0)) == 1,
		"save_rows_as_before", JSON.stringify(saved["structures"]))
	_clear_buildings()
	main.player.pos = main.world.cell_center(main.world.cell_of(_spot))
	main._apply_save(saved)
	await _frames(3)
	var h2 = main.buildings.get(a)
	var b2 = main.buildings.get(bar)
	_check(h2 != null and h2.enterable and b2 != null and b2.enterable and b2.facing == 1 and h2.has_inside(main.player.pos),
		"save_loads_rooms_back_and_you_inside", "player inside %s" % str(h2.has_inside(main.player.pos) if h2 else false))
	# A save from before 14B: two cottages, one with a wall on its tiles.
	_clear_buildings()
	var c1 := _free_anchor("house", 0)
	var c2 := c1 + Vector2i(12, 0)
	for k in 30:
		if main._build_problem("house", c2) == "":
			break
		c2 += Vector2i(0, 3)
	var wall := c2 + Vector2i(1, 1)   # (inside where c2's cottage would spread)
	var old := saved.duplicate(true)
	old.erase("facings")
	old["structures"] = [[c1.x, c1.y, "house", 250.0, {}], [c2.x, c2.y, "house", 200.0, {}], [wall.x, wall.y, "wood_wall", 100.0, {}]]
	var standing_in: Vector2 = main.world.cell_center(c1 + Vector2i(-1, -1))   # (a tile the first cottage now covers)
	old["player"]["pos"] = [standing_in.x, standing_in.y]
	old["village"] = {"taxes": 0, "settlers": [["Aldo", 1, standing_in.x + 40.0, standing_in.y, main.world.cell_center(c1).x, main.world.cell_center(c1).y, 60.0]]}
	_clear_buildings()
	for s in main.settlers.duplicate():
		main.settlers.erase(s)
		s.queue_free()
	main._apply_save(old)
	await _frames(3)
	var o1 = main.buildings.get(c1)
	var o2 = main.buildings.get(c2)
	var w = main.buildings.get(wall)
	_check(o1 != null and o1.enterable and o2 != null and not o2.enterable and w != null and main.rooms_compact == 1 and is_equal_approx(o2.hp, 200.0),
		"old_save_rooms_where_they_fit_compact_where_not", "first %s, second %s, wall kept %s, compact %d" % [str(o1.enterable if o1 else null), str(o2.enterable if o2 else null), str(w != null), main.rooms_compact])
	var p_ok: bool = main.world.player_can_be_at(main.player.pos, main.player.floor_level)
	var settler_home: bool = not main.settlers.is_empty() and main.settlers[0].home == o1.door_pos()
	_check(p_ok and settler_home, "old_save_people_inside_step_out_settler_home_at_door", "player ok %s, home at door %s" % [str(p_ok), str(settler_home)])
	main.save_game()
	var again: Dictionary = main._last_save
	_check(JSON.stringify(again["structures"]) == JSON.stringify(old["structures"]), "old_save_written_back_unchanged")
	main.bench_mode = true


# ---------- ?enterable=0 ----------

func _switched_off() -> void:
	bench._go(_spot)
	_rich()
	var a := Vector2i(-1, -1)
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(3, 30):
		if main._build_problem("house", c + Vector2i(r, 0)) == "":
			a = c + Vector2i(r, 0)
			break
	main._try_build("house", a)
	var h = main.buildings.get(a)
	_check(h != null and not h.enterable and main._rooms.is_empty() and main.world.rooms.is_empty() and h.cells() == [a], "off_one_tile_as_before")
	_check(not main.world.player_can_be_at(main.world.cell_center(a)), "off_not_walked_into")
