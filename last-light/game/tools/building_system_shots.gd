## Phase 14A (GRAPHICS_PHASE_14A_ADVANCED_BUILDING_SYSTEM.md): build mode in
## a built-up village, before and after (run with --buildSystem=0 for 8D's):
##   place      a cottage where it can go, turned (R), close in, middle and
##              far out (the pin); a tile where it can't (red)
##   inspect    aiming at a building in build mode (its card, the selection
##              frame); standing at one outside build mode
##   reach      the mouse past your reach (the reach square)
##   palette    the dock chosen (requirements, "faces the water"); a cottage
##              chosen (the Turn button)
##   rise       a building caught going up, and the pulse
## Then measurements: draw calls and frame time in build mode and out of it,
## and the cost of the preview each frame.
## Images go to $SHOT_DIR. Prints BUILD_SHOT, BUILD_PERF, BUILD_SHOTS_DONE.
## --measure-only: only the measurements.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")

var main: Node
var bench
var _dir := ""
var _spot := Vector2.ZERO
var _open := Vector2.ZERO   # open ground, for placing
var _tag := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("building_system_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("BUILD_SHOTS_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	# (Also run on main before 14A, which has no use_build_system: "main".)
	_tag = "main" if main.get("use_build_system") == null else ("after" if main.use_build_system else "before")
	main.bench_mode = true
	main.rng.seed = 20261214
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9
	_spot = spots["village"]
	_open = spots["empty"]
	bench._go(_spot)
	bench._build_village(_spot)
	main.home = _spot
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	main.started = true
	main.unlocks.unlocked["beacon"] = true
	_rich()
	root.get_window().size = Vector2i(1280, 720)
	for i in 6:
		await _frame()
	if not OS.get_cmdline_user_args().has("--measure-only"):
		await _shots()
	await _measure()
	print("BUILD_SHOTS_DONE")
	quit(0)


func _rich() -> void:
	for k in main.player.inventory:
		main.player.inventory[k] = 300


func _frame() -> void:
	main.clock = main.DAY_LENGTH * 0.3
	await process_frame


## Aims the mouse at `cell` (its middle on screen).
func _aim(cell: Vector2i) -> void:
	var at: Vector3 = main.world.to_3d(main.world.cell_center(cell))
	var px: Vector2 = main.camera.unproject_position(at)
	root.get_window().warp_mouse(px)
	Input.warp_mouse(px)


func _free_cell_near(kind: String, from: Vector2i, dir: Vector2i) -> Vector2i:
	for k in range(4, 10):
		var c := from + dir * k
		if main._build_problem(kind, c) == "":
			return c
	for r in range(2, 9):
		for dx in range(-r, r + 1):
			for c in [from + Vector2i(dx, r), from + Vector2i(dx, -r)]:
				if main._build_problem(kind, c) == "":
					return c
	return from + dir * 3


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join("%s_%s.png" % [name, _tag]))
	var m = main.get("_markers")
	print("BUILD_SHOT %s_%s marker %s card %s" % [name, _tag, str(m.shown) if m else "-", str(main.hud.is_building_card_open())])


func _settle(cell: Vector2i, n := 10) -> void:
	for i in n:
		_aim(cell)
		await _frame()


func _shots() -> void:
	var p = main.player
	bench._go(_open)
	for i in 6:
		await _frame()
	var here: Vector2i = main.world.cell_of(p.pos)
	main.set_first_person(false)
	main.cam_yaw = 0.0
	# Facing away from the camera: the tile ahead is on screen.
	p.facing = Vector2(0, -1)
	main._set_build_mode(true)
	main.build_index = Structure.ORDER.find("house")
	var free := _free_cell_near("house", here, Vector2i(0, -1))
	for z in [[0.7, "close"], [1.6, "middle"], [3.0, "far"]]:
		main.zoom = z[0]
		for i in 16:
			await _frame()
		if main.get("build_facing") != null:
			main.build_facing = 1
		await _settle(free)
		await _snap("place_%s" % z[1])
	main.zoom = 1.0
	for i in 12:
		await _frame()
	# Where it can't go: a dock inland (red).
	main.build_index = Structure.ORDER.find("dock")
	await _settle(free)
	await _snap("invalid_dock_inland")
	# Turned the other ways (a workbench, R).
	main.build_index = Structure.ORDER.find("workbench")
	for f in 4:
		if main.get("build_facing") != null:
			main.build_facing = f
		await _settle(free, 4)
		await _snap("turn_%d" % f)
	# Going up, and the pulse.
	await _settle(free, 6)
	main._try_build("workbench", free)
	await process_frame
	await process_frame
	await _snap("rise_and_pulse")
	for i in 20:
		await _frame()
	# Into the village: aiming at a building, its card and the selection frame.
	main._set_build_mode(false)
	bench._go(_spot)
	p.facing = Vector2(0, -1)
	for i in 8:
		await _frame()
	here = main.world.cell_of(p.pos)
	main._set_build_mode(true)
	main.build_index = Structure.ORDER.find("house")
	main.build_index = Structure.ORDER.find("house")
	var nearest: Vector2i = free
	var best := 1e9
	for c in main.buildings:
		var d: float = (Vector2(c) - Vector2(here)).length()
		if d < best and d > 1.0 and d <= 6.0:
			best = d
			nearest = c
	await _settle(nearest)
	await _snap("inspect_in_build_mode")
	# Past your reach.
	main.zoom = 2.4
	for i in 12:
		await _frame()
	var far_px := Vector2(1240, 120)
	for i in 10:
		root.get_window().warp_mouse(far_px)
		Input.warp_mouse(far_px)
		await _frame()
	await _snap("out_of_reach")
	main.zoom = 1.2
	for i in 12:
		await _frame()
	main._set_build_mode(false)
	for i in 4:
		await _frame()
	# Outside build mode: standing at a building.
	var bcell: Vector2i = nearest
	p.pos = main.world.cell_center(bcell) + Vector2(0, 18)
	for i in 10:
		await _frame()
	await _snap("inspect_standing_at")
	bench._go(_spot)
	for i in 6:
		await _frame()


## Draw calls and frame time, in build mode (the preview, the markers) and out
## of it, and what the preview costs a frame.
func _measure() -> void:
	main.zoom = 1.2
	main.set_first_person(false)
	var out := {}
	main._set_build_mode(false)
	var a := await _info(60)
	out["draw_calls_village"] = a[0]
	out["frame_ms_village"] = a[1]
	main._set_build_mode(true)
	main.build_index = Structure.ORDER.find("house")
	var here: Vector2i = main.world.cell_of(main.player.pos)
	var free := _free_cell_near("house", here, Vector2i(0, -1))
	var b := await _info(60, free)
	out["draw_calls_build_mode"] = b[0]
	out["frame_ms_build_mode"] = b[1]
	# The preview's cost per frame (the ghost, the markers, the palette's data).
	var t0 := Time.get_ticks_usec()
	for i in 200:
		main._update_build_preview()
	out["preview_us_per_frame"] = snappedf((Time.get_ticks_usec() - t0) / 200.0, 0.1)
	# Alternating valid and invalid tiles: the ghost made again (8D) or recoloured (14A).
	var bad: Vector2i = here   # (a tile with a building on it, within reach: "You can't build there.")
	for c in main.buildings:
		if c != here and maxi(absi(c.x - here.x), absi(c.y - here.y)) <= 6:
			bad = c
			break
	var made := 0
	var g0 = main._ghost
	t0 = Time.get_ticks_usec()
	for i in 100:
		var c := free if i % 2 == 0 else bad
		_aim(c)
		main._update_build_preview()
		if main._ghost != g0:
			made += 1
			g0 = main._ghost
	out["preview_valid_invalid_us"] = snappedf((Time.get_ticks_usec() - t0) / 100.0, 0.1)
	out["ghosts_made_in_100_switches"] = made
	out["invalid_tile_problem"] = main._build_problem("house", bad)
	main._set_build_mode(false)
	out["buildings"] = main.buildings.size()
	print("BUILD_PERF ", JSON.stringify(out))


func _info(n: int, aim := Vector2i(-99999, 0)) -> Array:
	var dc := []
	var ft := []
	for i in n:
		if aim.x != -99999:
			_aim(aim)
		var t0 := Time.get_ticks_usec()
		await _frame()
		ft.append((Time.get_ticks_usec() - t0) / 1000.0)
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	dc.sort()
	ft.sort()
	return [dc[dc.size() / 2], snappedf(ft[ft.size() / 2], 0.01)]
