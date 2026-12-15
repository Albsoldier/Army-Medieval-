## PE1 step 1 (PE1_STEP1_TREE_DENSITY_REPORT.md): the same places, camera, season
## and time of day every run, so a run before and after the tree change compare.
## The places are found from the ground alone (never from the trees), so they're
## the same both times. Also prints each view's draw calls, objects, primitives and
## frame time.
##   xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/tree_shots.gd
## Images go to $SHOT_DIR (default: user://tree_shots).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const World = preload("res://scripts/world.gd")

var main: Node
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("tree_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


## The tile in the middle of the most forest ground (or grass, or a forest edge) in a
## 13x13 window, searched on a coarse grid within `r` tiles of the spawn.
func _place(kind: String, r: int) -> Vector2:
	var w = main.world
	var sp: Vector2i = w.spawn_cell
	var best := -1.0
	var at := Vector2i(sp)
	for z in range(sp.y - r, sp.y + r + 1, 8):
		for x in range(sp.x - r, sp.x + r + 1, 8):
			var f := 0
			var g := 0
			for dz in range(-6, 7, 2):
				for dx in range(-6, 7, 2):
					var c := Vector2i(x + dx, z + dz)
					var ck := Vector2i(floori(float(c.x) / World.CHUNK), floori(float(c.y) / World.CHUNK))
					if ck.x < 0 or ck.y < 0 or ck.x >= World.CHUNKS or ck.y >= World.CHUNKS:
						continue
					var t: int = w._chunk_data(ck)["t"][(c.y - ck.y * World.CHUNK) * World.CHUNK + (c.x - ck.x * World.CHUNK)]
					if t == World.FOREST:
						f += 1
					elif t == World.GRASS:
						g += 1
			var score := float(f) if kind == "forest" else (float(g) if kind == "grass" else float(mini(f, g)))
			score -= Vector2(x - sp.x, z - sp.y).length() * 0.001   # (the nearest, among equals)
			if score > best:
				best = score
				at = Vector2i(x, z)
	return w.cell_center(at)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	main.hud.toggle_help()
	main.hud.visible = false
	main.bench_mode = true
	main.rng.seed = 20261124
	var bench = PerfBench.new()
	bench.main = main
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	var scenes := [
		["forest_close", _place("forest", 160), 1.0],
		["forest_high", _place("forest", 160), 3.0],
		["forest_edge", _place("edge", 160), 1.0],
		["forest_edge_high", _place("edge", 160), 3.0],
		["grassland", _place("grass", 120), 1.0],
		["spawn_high", main.world.cell_center(main.world.spawn_cell), 3.0],
	]
	main.world.set_season("summer")
	main._update_weather()
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	for sc in scenes:
		main.zoom = sc[2]
		main.cam_yaw = 0.0
		bench._go(sc[1])
		var ft := []
		for i in 240:   # eight seconds at 30 frames a second: chunks and far trees settle
			main.clock = main.DAY_LENGTH * 0.3
			main._update_lighting()
			await process_frame
			if i >= 180:
				ft.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_dir.path_join(sc[0] + ".png"))
		var info := {
			"at": [snappedf(sc[1].x, 0.1), snappedf(sc[1].y, 0.1)], "zoom": sc[2],
			"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			"objects": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			"primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			"video_mem_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.1),
			"process_ms_avg": snappedf(ft.reduce(func(a, b): return a + b, 0.0) / maxf(1, ft.size()), 0.01),
			"trees_within_40m": _trees_near(sc[1], 40.0),
		}
		print("TREE_SHOT ", sc[0], " ", JSON.stringify(info))
	print("TREE_SHOT_DONE")
	quit(0)


func _trees_near(p: Vector2, r: float) -> int:
	var w = main.world
	var n := 0
	var c0: Vector2i = w.cell_of(p)
	var rt := int(ceil(r / w.TILE)) if "TILE" in w else int(r)
	for dz in range(-rt, rt + 1):
		for dx in range(-rt, rt + 1):
			if w.prop_type(c0 + Vector2i(dx, dz)) == "tree":
				n += 1
	return n
