## Phase 14C (GRAPHICS_PHASE_14C_SETTLEMENT_UPGRADES.md): every upgrade stage.
##   <kind>_L1/L2/L3_outside, _inside   each building you walk into at each
##                                      level, from its door and from inside
##   <kind>_work                        the work on level 2: scaffolding
##   small_L1/L2/L3, small_work         the one-tile buildings in a row
##   settlement_L1/L2/L3                the same village at level 1, 2 and 3
## Images go to $SHOT_DIR. Prints UP_SHOT and UP_SHOTS_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Plans = preload("res://scripts/enterable_plans.gd")
const Upgrades = preload("res://scripts/upgrades.gd")

var main: Node
var bench
var _dir := ""
var _empty := Vector2.ZERO
var _village := Vector2.ZERO


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("upgrades_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("UP_SHOTS_FAILED the game didn't load")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	main.rng.seed = 20261215
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9
	_empty = spots["empty"]
	_village = spots["village"]
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	main.started = true
	main.hud._help.visible = false
	main.unlocks.unlocked["beacon"] = true
	main.set_first_person(false)
	root.get_window().size = Vector2i(1280, 720)
	for k in main.player.inventory:
		main.player.inventory[k] = 900
	await _rooms()
	await _small()
	await _settlement()
	print("UP_SHOTS_DONE")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("UP_SHOT ", name)


func _free_anchor(kind: String) -> Vector2i:
	main.build_facing = 0
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(3, 60):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r), c + Vector2i(r, dx), c + Vector2i(-r, dx)]:
				if main._build_problem(kind, cell) == "":
					return cell
	return Vector2i(-1, -1)


func _clear() -> void:
	for b in main.buildings.values():
		main._remove_structure(b.cell)


func _rooms() -> void:
	for kind in ["house", "barracks", "workbench", "forge", "smokehouse", "vault", "tent", "archer_tower"]:
		_clear()
		bench._go(_empty)
		await _frames(3)
		var cell := _free_anchor(kind)
		if cell.x < 0:
			continue
		main._add_structure(kind, cell)
		var b = main.buildings[cell]
		for lv in [1, 2, 3]:
			b.set_level(lv)
			# Outside, from its door, three-quarters on.
			main.player.floor_level = 0
			main.player.pos = b.door_pos() + Vector2(0, 30)
			main.player.facing = Vector2(0, -1)
			main.zoom = 1.35 if kind != "barracks" else 1.6
			main.cam_yaw = 0.55
			await _frames(30)
			await _snap("%s_L%d_outside" % [kind, lv])
			# Inside.
			var door: Array = Plans.plan(kind)["door"]
			var local := Vector2((float(door[0]) + float(door[1])) * 0.5, float(Plans.plan(kind)["size"][1]) * 0.5 - 1.2)
			main.player.pos = Plans.to_world(local, b.room["centre"], b.facing) * 16.0
			main.zoom = 0.7
			main.cam_yaw = 0.35
			await _frames(40)
			await _snap("%s_L%d_inside" % [kind, lv])
			if lv == 1:
				b.set_work(2, 30.0)
				main.player.pos = b.door_pos() + Vector2(0, 30)
				main.zoom = 1.35 if kind != "barracks" else 1.6
				main.cam_yaw = 0.55
				await _frames(30)
				await _snap("%s_work" % kind)
				b.set_work(0, 0.0)


func _small() -> void:
	_clear()
	bench._go(_empty)
	await _frames(3)
	var kinds := ["wood_wall", "stone_wall", "gate", "oil_gate", "torch_post", "beacon", "chest", "field", "spike_trap"]
	var c0: Vector2i = main.world.cell_of(main.player.pos) + Vector2i(-8, -3)
	var placed := []
	var x := 0
	for kind in kinds:
		var cell := c0 + Vector2i(x, 0)
		for k in 10:
			if main._build_problem(kind, cell) == "":
				break
			cell += Vector2i(0, -1)
		if main._build_problem(kind, cell) == "":
			main._add_structure(kind, cell)
			placed.append(main.buildings[cell])
		x += 2
	main.player.pos = main.world.cell_center(c0 + Vector2i(8, 4))
	main.player.facing = Vector2(0, -1)
	main.zoom = 1.7
	main.cam_yaw = 0.0
	for lv in [1, 2, 3]:
		for b in placed:
			b.set_level(lv)
		await _frames(30)
		await _snap("small_L%d" % lv)
	for b in placed:
		b.set_level(1)
		b.set_work(2, 30.0)
	await _frames(20)
	await _snap("small_work")


func _settlement() -> void:
	_clear()
	bench._go(_village)
	bench._build_village(_village)
	await _frames(10)
	for lv in [1, 2, 3]:
		for b in main.buildings.values():
			b.set_level(lv)
		main.player.pos = _village
		main.zoom = 2.6
		main.cam_yaw = 0.5
		await _frames(40)
		await _snap("settlement_L%d" % lv)
