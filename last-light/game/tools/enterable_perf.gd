## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): before and after.
## The same built-up village (perf_bench.gd _build_village: four cottages, a
## barracks, workshop, smithy, smokehouse, treasury, archer tower, fields,
## chests, posts and walls; plus a tent), measured from the strategy camera:
##   village      in the middle of it, zoomed in a little (zoom 1.2)
##   village_far  zoomed right out (3.0): every building in view
##   inside      standing in a cottage (14B: its roof cut away, its room lit;
##               before 14B: beside the cottage)
##   night_inside the same at night
## Each: draw calls, objects drawn and frame time (medians of 90 frames), and
## video memory. Also, on 14B, the per-frame cost of the roof checks
## (_update_rooms_view) and the meshes' size.
## Runs on main too (no 14B there). Prints ENTER_PERF {json}.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")

var main: Node
var bench
var _night := false


func _initialize() -> void:
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("ENTER_PERF_FAILED the game didn't load")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	main.rng.seed = 20261214
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9
	var spot: Vector2 = spots["village"]
	bench._go(spot)
	bench._build_village(spot)
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	main.started = true
	main.hud._help.visible = false
	main.set_first_person(false)
	root.get_window().size = Vector2i(1280, 720)
	var rooms_on: bool = main.get("_rooms") != null and not OS.get_cmdline_user_args().has("--enterable=0")
	var out := {"build": "14B" if main.get("_rooms") != null else "main", "enterable": rooms_on,
		"buildings": main.buildings.size(), "rooms": (main._rooms.size() if main.get("_rooms") != null else 0)}
	main.cam_yaw = 0.5
	main.zoom = 1.2
	bench._go(spot)
	out["village"] = await _info(90)
	main.zoom = 3.0
	out["village_far"] = await _info(90)
	# Inside a cottage (or beside it, before 14B).
	var house = main.buildings.values().filter(func(b): return b.kind == "house")[0]
	main.zoom = 0.8
	if rooms_on and house.enterable:
		var Plans = load("res://scripts/enterable_plans.gd")
		main.player.pos = Plans.to_world(Vector2(1.2, 1.0), house.room["centre"], house.facing) * 16.0
	else:
		main.player.pos = house.pos + Vector2(0, 24)
	main.cam_yaw = 0.5
	out["inside"] = await _info(90)
	_night = true
	out["night_inside"] = await _info(90)
	_night = false
	if rooms_on:
		var t0 := Time.get_ticks_usec()
		for i in 500:
			main._update_rooms_view(1.0 / 60.0)
		out["rooms_view_us_per_frame"] = snappedf((Time.get_ticks_usec() - t0) / 500.0, 0.1)
		var verts := 0
		var Models = load("res://scripts/enterable_models.gd")
		var Plans2 = load("res://scripts/enterable_plans.gd")
		for k in Plans2.PLANS:
			for part in Models.meshes(k):
				var m: ArrayMesh = Models.meshes(k)[part]
				for s in m.get_surface_count():
					verts += m.surface_get_array_len(s)
		out["room_mesh_vertices_all_kinds"] = verts
	out["video_mem_mb"] = snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1)
	out["static_mem_mb"] = snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1)
	print("ENTER_PERF ", JSON.stringify(out))
	quit(0)


func _frame() -> void:
	main.clock = main.DAY_LENGTH * (0.93 if _night else 0.3)
	await process_frame


func _info(n: int) -> Dictionary:
	for i in 20:
		await _frame()
	var dc := []
	var ob := []
	var ft := []
	for i in n:
		var t0 := Time.get_ticks_usec()
		await _frame()
		ft.append((Time.get_ticks_usec() - t0) / 1000.0)
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		ob.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
	dc.sort()
	ob.sort()
	ft.sort()
	return {"draw_calls": dc[dc.size() / 2], "objects": ob[ob.size() / 2], "frame_ms": snappedf(ft[ft.size() / 2], 0.01)}
