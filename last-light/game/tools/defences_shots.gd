## Phase 14D (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): a walled compound,
## palisade and stone, with corners, a T, a gate and an oil gate, an archer
## tower and guards; at levels 1, 2 and 3 (and with --defences=0, as before):
##   compound_L1/L2/L3     from above
##   corner_L1/L2/L3       a stone corner and T close up
##   palisade_L1/L2/L3     the palisade run and its gate close up
##   gate_shut / gate_open the gate as you walk up to it
##   oil_gate_L3           the oil gate at level 3
##   tower_outside / tower_lookout / tower_guards   the archer tower: its arrow
##                         slits, up on its lookout, guards at its door
## Images go to $SHOT_DIR (suffix _after, or _before with --defences=0).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Plans = preload("res://scripts/enterable_plans.gd")

var main: Node
var bench
var _dir := ""
var _tag := ""
var _o := Vector2i.ZERO
var _tower = null


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("defences_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("DEF_SHOTS_FAILED")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	_tag = "after" if Structure.use_defences else "before"
	main.bench_mode = true
	main.rng.seed = 20261216
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9
	bench._go(spots["empty"])
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	main.started = true
	main.hud._help.visible = false
	main.set_first_person(false)
	root.get_window().size = Vector2i(1280, 720)
	for k in main.player.inventory:
		main.player.inventory[k] = 900
	_build()
	await _frames(10)
	await _shots()
	print("DEF_SHOTS_DONE")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join("%s_%s.png" % [name, _tag]))
	print("DEF_SHOT ", name)


## A compound 11 x 9: a stone wall on the north and east (a corner, a T
## inward), a palisade on the west and south, a gate in the south wall, an
## oil gate in the east wall, an archer tower inside.
func _build() -> void:
	var c: Vector2i = main.world.cell_of(main.player.pos)
	var w = main.world
	var found := false
	for r in range(0, 70, 2):
		for k in 16:
			var o: Vector2i = c + Vector2i(Vector2.from_angle(k * TAU / 16.0) * r) - Vector2i(5, 4)
			var ok := true
			for z in range(-1, 11):
				for x in range(-1, 13):
					var q: Vector2i = o + Vector2i(x, z)
					if not w.is_land(q) or w.structures.has(q) or w._poi_cells.has(q) or w.height_at(w.cell_center(q)) < w.WATER_LEVEL + 0.15:
						ok = false
						break
				if not ok:
					break
			if ok:
				_o = o
				found = true
				break
		if found:
			break
	print("DEF_SITE ", _o, " found ", found)
	# (Its trees, rocks and bushes cleared, as felling would: a clear site for the pictures.)
	for z in range(-5, 15):
		for x in range(-5, 17):
			var q: Vector2i = _o + Vector2i(x, z)
			if w.prop_type(q) != "" and w.prop_type(q) != "cleared":
				w.prop_changes[q] = {"type": "cleared", "hp": 0, "regrow_day": 0}
				w._mark_props_dirty(q)
	var cells := {}
	for x in 11:
		cells[Vector2i(x, 0)] = "stone_wall"
		cells[Vector2i(x, 8)] = "wood_wall"
	for z in 9:
		cells[Vector2i(0, z)] = "wood_wall"
		cells[Vector2i(10, z)] = "stone_wall"
	cells[Vector2i(0, 0)] = "stone_wall"
	cells[Vector2i(5, 1)] = "stone_wall"   # a T inward from the north wall
	cells[Vector2i(5, 2)] = "stone_wall"
	cells[Vector2i(5, 8)] = "gate"
	cells[Vector2i(10, 4)] = "oil_gate"
	for k in cells:
		main._add_structure(cells[k], _o + k)
	var anchor := _o + Vector2i(7, 4)
	main.build_facing = 0
	if main._build_problem("archer_tower", anchor) == "":
		main._try_build("archer_tower", anchor)
		_tower = main.buildings.get(anchor)


func _set_level(lv: int) -> void:
	for b in main.buildings.values():
		if b.has_method("set_level"):
			b.set_level(lv)


func _at(cell: Vector2i, zoom: float, yaw: float) -> void:
	main.player.floor_level = 0
	main.player.pos = main.world.cell_center(_o + cell)
	main.zoom = zoom
	main.cam_yaw = yaw


func _shots() -> void:
	if "--wallOnly=1" in OS.get_cmdline_user_args():
		await _wall_shots()
		return
	if "--palisadeOnly=1" in OS.get_cmdline_user_args():
		for lv in [1, 2, 3]:
			_set_level(lv)
			_at(Vector2i(3, 5), 0.85, PI + 0.3)
			await _frames(25)
			await _snap("palisade_L%d" % lv)
		return
	for lv in [1, 2, 3]:
		_set_level(lv)
		_at(Vector2i(5, 5), 2.3, 0.5)
		await _frames(30)
		await _snap("compound_L%d" % lv)
		_at(Vector2i(4, 3), 0.9, 2.4)
		await _frames(25)
		await _snap("corner_L%d" % lv)
		_at(Vector2i(3, 5), 0.85, PI + 0.3)   # (from inside the compound: trees outside hid it)
		await _frames(25)
		await _snap("palisade_L%d" % lv)
	_set_level(1)
	# The gate as you walk up to it.
	_at(Vector2i(5, 5), 0.75, PI)   # (from inside, looking out through it)
	await _frames(30)
	await _snap("gate_shut")
	_at(Vector2i(5, 7), 0.75, PI)
	main.player.pos += Vector2(0, 2)
	await _frames(40)
	await _snap("gate_open")
	_set_level(3)
	_at(Vector2i(12, 4), 0.85, PI * 0.5)
	await _frames(30)
	await _snap("oil_gate_L3")
	_set_level(1)
	if _tower != null and _tower.get("enterable"):
		main.player.pos = _tower.door_pos() + Vector2(-20, 24)
		main.zoom = 1.0
		main.cam_yaw = -0.4
		await _frames(30)
		await _snap("tower_outside")
		var lad: Array = Plans.plan("archer_tower")["ladder"]
		main.player.pos = Plans.to_world(Vector2(float(lad[0]), float(lad[1]) + 0.55), _tower.room["centre"], _tower.facing) * 16.0
		main.action_cooldown = 0.0
		main._use_ladder()
		main.zoom = 1.3
		main.cam_yaw = 0.4
		await _frames(30)
		await _snap("tower_lookout")
		main.action_cooldown = 0.0
		main._use_ladder()
		# Guards at its door (10D's guard duty, posts outside it).
		var centre: Vector2 = _tower.door_pos() + Vector2(0, 50)
		var made := []
		for i in 3:
			made.append(main._spawn_soldier(centre + Vector2(i * 14 - 14, 0), -1.0, "guard", centre, "archer" if i == 0 else "legionary"))
		main._plan_guard_duty()
		for i in 120:
			main._tick_army(0.1)
		main.player.pos = centre + Vector2(30, 20)
		main.zoom = 1.0
		main.cam_yaw = PI + 0.3
		await _frames(30)
		await _snap("tower_guards")
	await _wall_shots()


## Wall-walk: guards on the walls (levels 2 and 3), you on a palisade's
## fighting step and on the stone wall, a patrol along the top.
func _wall_shots() -> void:
	if not main.use_wall_walk:
		return
	_set_level(2)
	await _frames(3)
	var mid: Vector2 = main.world.cell_center(_o + Vector2i(3, 5))
	var gs := []
	for i in 10:
		gs.append(main._spawn_soldier(mid + Vector2(i * 8 - 40, 0), -1.0, "guard", mid, "archer" if i % 3 == 0 else "legionary"))
	main._plan_guard_duty()
	for i in 400:
		main._tick_army(0.1)
	print("WALL_SHOTS on the walls: ", gs.filter(func(s): return s.on_wall).size(), " of ", gs.size())
	for lv in [2, 3]:
		_set_level(lv)
		main.player.floor_level = 0
		main.player.pos = mid + Vector2(0, 20)
		main.zoom = 2.0
		main.cam_yaw = 0.5
		await _frames(30)
		await _snap("wall_guards_L%d" % lv)
	_set_level(2)
	var on_wall: Array = gs.filter(func(s): return s.on_wall)
	if not on_wall.is_empty():
		var g = on_wall[0]
		main.player.floor_level = 0
		main.player.pos = g.pos + Vector2(10, 40)
		main.zoom = 0.8
		main.cam_yaw = 0.2
		await _frames(30)
		await _snap("wall_guard_close")
	main.player.floor_level = 2
	main.player.pos = main.world.wall_waypoint(_o + Vector2i(0, 5))
	main.player.facing = Vector2(-1, 0)
	main.zoom = 0.8
	main.cam_yaw = PI * 0.5 + 0.35
	await _frames(40)
	await _snap("wall_you_palisade")
	main.player.pos = main.world.wall_waypoint(_o + Vector2i(3, 0))
	main.player.facing = Vector2(0, -1)
	main.zoom = 0.8
	main.cam_yaw = 0.35
	await _frames(40)
	await _snap("wall_you_stone")
	main.set_first_person(true)
	await _frames(30)
	await _snap("wall_you_stone_first_person")
	main.set_first_person(false)
	main.player.floor_level = 0
