## Phase 14B (GRAPHICS_PHASE_14B_INTERIOR_DECORATIONS.md): the insides,
## from the game's own camera:
##   inside     each building with an inside (both cottage designs, the
##              barracks, the smokehouse, the archer tower), cut away because
##              you stand at it, by day and at night (its room lit)
##   outdoors   the workbench, the forge and the vault with their gear
##   village    a built-up village with one cottage open
## Then measurements: draw calls and frame time in the village with nothing
## open and with a building open, and the cost of opening one.
## With --interiors=0: the same places, as before.
## Images go to $SHOT_DIR. Prints INSIDE_SHOT, INSIDE_PERF, INSIDE_SHOTS_DONE.
## --measure-only: only the measurements.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")

var main: Node
var bench
var _dir := ""
var _spot := Vector2.ZERO
var _open := Vector2.ZERO
var _tag := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("interiors_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("INSIDE_SHOTS_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	# "after" (14B), "before" (--interiors=0), or "main" (run on main, before 14B).
	_tag = "main" if not ("_inside_target" in main) else ("before" if OS.get_cmdline_user_args().has("--interiors=0") else "after")
	main.bench_mode = true
	main.rng.seed = 20261215
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9
	_spot = spots["village"]
	_open = spots["empty"]
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	main.started = true
	main.unlocks.unlocked["beacon"] = true
	for k in main.player.inventory:
		main.player.inventory[k] = 500
	root.get_window().size = Vector2i(1280, 720)
	main.set_first_person(false)
	for i in 6:
		await _frame(0.3)
	if not OS.get_cmdline_user_args().has("--measure-only"):
		await _shots()
	await _measure()
	print("INSIDE_SHOTS_DONE")
	quit(0)


func _frame(t: float) -> void:
	main.clock = main.DAY_LENGTH * t
	await process_frame


func _snap(name: String, focus := Vector3.INF) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(_dir.path_join("%s_%s.png" % [name, _tag]))
	if focus != Vector3.INF:
		# A close-up around the building, at twice the size.
		var px: Vector2 = main.camera.unproject_position(focus)
		var r := Rect2i(Vector2i(px) - Vector2i(170, 120), Vector2i(340, 240))
		r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		var crop := img.get_region(r)
		crop.resize(r.size.x * 2, r.size.y * 2, Image.INTERPOLATE_BILINEAR)
		crop.save_png(_dir.path_join("%s_%s_close.png" % [name, _tag]))
	print("INSIDE_SHOT %s_%s" % [name, _tag])


## Builds `kind` a few tiles north of you on open ground and stands you at its south side.
func _place(kind: String, offset: Vector2i) -> Structure:
	bench._go(_open)
	var here: Vector2i = main.world.cell_of(main.player.pos)
	var cell := here + offset
	for r in range(0, 6):
		var c := cell + Vector2i(r, 0)
		if main._build_problem(kind, c) == "":
			cell = c
			break
	main._try_build(kind, cell)
	var b: Structure = main.buildings.get(cell)
	# South of it, the camera looking south from beyond it (cam_yaw PI): the
	# building between the camera and you, clear of the card at the bottom.
	main.player.pos = main.world.cell_center(cell) + Vector2(0, 20)
	main.player.facing = Vector2(0, -1)
	return b


func _shots() -> void:
	main.cam_yaw = PI
	main.zoom = 0.6
	main.tp_tilt = 0.62   # (looking down steeply, as the mouse can tilt it)
	var k := 0
	for kind in ["house", "house", "barracks", "smokehouse", "archer_tower", "workbench", "forge", "vault"]:
		var b := _place(kind, Vector2i(0, -3 - (k % 2) * 6) + Vector2i(k * 4, 0))
		k += 1
		if b == null:
			print("INSIDE_SHOT %s not built" % kind)
			continue
		var name: String = "%s_%s" % [kind, str(b.get("_design")) if b.get("_design") else kind]
		for t in [[0.3, "day"], [0.82, "night"]]:
			for i in 30:
				await _frame(t[0])
			await _snap("%s_%s" % [name, t[1]], b.position + Vector3(0, 0.3, 0))
		print("INSIDE_STATE %s shown %s" % [name, str(b.get("inside_shown"))])
	# A village, one cottage open.
	bench._go(_spot)
	bench._build_village(_spot)
	var near: Structure = null
	var best := 1e9
	for b in main.buildings.values():
		if b.kind == "house":
			var d: float = b.pos.distance_to(main.player.pos)
			if d < best:
				best = d
				near = b
	if near:
		main.player.pos = near.pos + Vector2(0, 20)
		main.player.facing = Vector2(0, -1)
	main.zoom = 1.3
	main.tp_tilt = 0.2
	main.cam_yaw = 0.0
	for i in 30:
		await _frame(0.3)
	await _snap("village_day")
	for i in 30:
		await _frame(0.82)
	await _snap("village_night")


## Draw calls and frame time in the village: nothing open, then a cottage open.
func _measure() -> void:
	bench._go(_spot)
	if main.buildings.size() < 20:
		bench._build_village(_spot)
	main.zoom = 1.3
	var out := {"buildings": main.buildings.size()}
	main.player.pos = main.world.cell_center(main.world.cell_of(_spot)) + Vector2(0, 0)
	var away := await _info(60)
	out["draw_calls_village"] = away[0]
	out["frame_ms_village"] = away[1]
	var near: Structure = null
	for b in main.buildings.values():
		if b.kind == "house":
			near = b
			break
	if near:
		main.player.pos = near.pos + Vector2(0, 20)
		var at := await _info(60)
		out["draw_calls_one_open"] = at[0]
		out["frame_ms_one_open"] = at[1]
		out["open"] = str(near.get("inside_shown"))
		# Opening and closing (the first time makes the cutaway; after, it's kept).
		if near.has_method("show_inside"):
			var t0 := Time.get_ticks_usec()
			for i in 100:
				near.show_inside(false)
				near.show_inside(true, 0.5)
			out["open_close_us"] = snappedf((Time.get_ticks_usec() - t0) / 100.0, 0.1)
	out["static_mem_mb"] = snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1)
	out["video_mem_mb"] = snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1)
	print("INSIDE_PERF ", JSON.stringify(out))


func _info(n: int) -> Array:
	var dc := []
	var ft := []
	for i in n:
		var t0 := Time.get_ticks_usec()
		await _frame(0.3)
		ft.append((Time.get_ticks_usec() - t0) / 1000.0)
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	dc.sort()
	ft.sort()
	return [dc[dc.size() / 2], snappedf(ft[ft.size() / 2], 0.01)]
