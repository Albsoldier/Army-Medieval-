## Phase 14E (GRAPHICS_PHASE_14E_PRODUCTION_BUILDINGS.md): the production
## buildings (workshop, smithy, smokehouse, treasury).
##   <kind>_L1/L2/L3_outside, _inside   each at each level, from its door and inside
##   forge_work, workbench_work, smokehouse_work   just after you make something there
##   vault_gold_0..4                    the treasury holding nothing, 1, 60, 250, 600 gold
##   forge_night                        the smithy's fire at night
## Suffix _after, or _before with --production=0. Prints PROD_SHOT, PROD_SHOTS_DONE.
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
var _tag := "after"


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("production_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("PROD_SHOTS_FAILED the game didn't load")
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
	_tag = "after" if Structure.use_production else "before"
	await _rooms()
	print("PROD_SHOTS_DONE")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join(name + "_" + _tag + ".png"))
	print("PROD_SHOT ", name)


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


func _inside_at(b, kind: String, local: Vector2) -> void:
	main.player.floor_level = 0
	main.player.pos = Plans.to_world(local, b.room["centre"], b.facing) * 16.0


func _rooms() -> void:
	for kind in ["forge", "workbench", "smokehouse", "vault"]:
		_clear()
		bench._go(_empty)
		await _frames(3)
		var cell := _free_anchor(kind)
		if cell.x < 0:
			continue
		# (Trees and bushes round it cleared, as felling would: they hid the camera's view.)
		var w = main.world
		for z in range(-14, 15):
			for x in range(-14, 15):
				var q: Vector2i = cell + Vector2i(x, z)
				if w.prop_type(q) != "" and w.prop_type(q) != "cleared":
					w.prop_changes[q] = {"type": "cleared", "hp": 0, "regrow_day": 0}
					w._mark_props_dirty(q)
		main._add_structure(kind, cell)
		var b = main.buildings[cell]
		var door: Array = Plans.plan(kind)["door"]
		var inside := Vector2((float(door[0]) + float(door[1])) * 0.5, float(Plans.plan(kind)["size"][1]) * 0.5 - 1.2)
		for lv in [1, 2, 3]:
			b.set_level(lv)
			main.player.floor_level = 0
			main.player.pos = b.door_pos() + Vector2(0, 6)
			main.player.facing = Vector2(0, -1)
			main.zoom = 1.25
			main.cam_yaw = 0.3
			await _frames(30)
			await _snap("%s_L%d_outside" % [kind, lv])
			_inside_at(b, kind, inside)
			main.zoom = 0.7
			main.cam_yaw = 0.35
			await _frames(40)
			await _snap("%s_L%d_inside" % [kind, lv])
		if not Structure.use_production:
			continue
		b.set_level(2)
		_inside_at(b, kind, inside)
		main.zoom = 0.6
		main.cam_yaw = 0.35
		await _frames(30)
		if kind == "vault":
			var amounts := [0, 1, 60, 250, 600]
			for i in amounts.size():
				b.items["gold"] = amounts[i]
				main._hoard_timer = 0.0
				await _frames(20)
				await _snap("vault_gold_%d" % i)
			continue
		main._station_b = b
		main._station_open = kind
		main._station_worked()
		await _frames(6)
		await _snap("%s_work" % kind)
		if kind == "forge":
			main.clock = main.DAY_LENGTH * 0.85
			for i in 30:
				main.clock = main.DAY_LENGTH * 0.85
				await process_frame
			await _snap("forge_night")
