## PE1 step 2 (PE1_STEP2_CHARACTER_CUSTOMIZATION_REPORT.md): what the looks cost
## to draw. The same spot and camera, with no other survivors, then 8 survivors
## drawn as other players are (remote Player bodies, walking in place): all in
## the default look (as before PE1), all in the heaviest look (plate, closed
## helmet, tabard: the most shader work and a helmet each), and 8 different
## looks. For each: draw calls, primitives, video and texture memory, and the
## average and worst frame time over 300 frames.
##   xvfb-run godot --path last-light/game --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/appearance_perf.gd
## Prints APPEARANCE_PERF <case> {json}, then APPEARANCE_PERF_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const PlayerScript = preload("res://scripts/player.gd")
const Appearance = preload("res://scripts/character_appearance.gd")

var main: Node
var _bodies: Array = []
var _bench


func _initialize() -> void:
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	main.hud.visible = false
	main.bench_mode = true
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	_bench = PerfBench.new()
	_bench.main = main
	var spots: Dictionary = _bench._find_spots()
	var at: Vector2 = spots["empty"]
	main.world.set_season("summer")
	main._update_weather()
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	var heavy := {"armour": "plate", "headgear": "closed_helm", "heraldry": "crimson", "accent": "gold", "clothing": "royal_blue"}
	var mixed := []
	for i in 8:
		mixed.append({"armour": Appearance.ARMOURS[i % Appearance.ARMOURS.size()], "headgear": Appearance.HEADGEAR[i % Appearance.HEADGEAR.size()],
			"clothing": Appearance.CLOTHING[i], "accent": Appearance.ACCENTS[i % Appearance.ACCENTS.size()],
			"heraldry": Appearance.HERALDRY[i], "hair": Appearance.HAIR[i % 3], "hair_colour": Appearance.HAIR_COLOURS[i % 5]})
	var cases := [["none", []], ["default_8", _n(8, {})], ["heavy_8", _n(8, heavy)], ["mixed_8", mixed], ["default_8_again", _n(8, {})]]
	for c in cases:
		await _measure(c[0], c[1], at)
	print("APPEARANCE_PERF_DONE")
	quit(0)


func _n(n: int, look: Dictionary) -> Array:
	var out := []
	for i in n:
		out.append(look)
	return out


func _measure(name: String, looks: Array, at: Vector2) -> void:
	for b in _bodies:
		b.queue_free()
	_bodies.clear()
	var origin: Vector3 = main.world.to_3d(at)
	for i in looks.size():
		var b = PlayerScript.new()
		b.remote = true
		b.world = main.world
		b.remote_point = origin + Vector3((i % 4 - 1.5) * 1.3, 0, (i / 4) * 1.6 - 0.8)
		b.remote_anim = "walk"
		main.add_child(b)
		b.set_look(looks[i])
		_bodies.append(b)
	main.zoom = 0.9
	main.cam_yaw = 0.0
	_bench._go(at)
	main.player.visible = false
	var times := []
	var last := Time.get_ticks_usec()
	for i in 420:
		main.clock = main.DAY_LENGTH * 0.3
		for b in _bodies:
			b.facing = Vector2(0, 1)
			b.tick_visuals(1.0 / 30.0)
		await process_frame
		var now := Time.get_ticks_usec()
		if i >= 120:
			times.append((now - last) / 1000.0)
		last = now
	var sum := 0.0
	for t in times:
		sum += t
	times.sort()
	print("APPEARANCE_PERF ", name, " ", JSON.stringify({
		"characters": looks.size(),
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"objects": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		"video_mem_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mem_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"frame_ms_avg": snappedf(sum / times.size(), 0.01),
		"frame_ms_p95": snappedf(times[int(times.size() * 0.95)], 0.01),
		"frame_ms_max": snappedf(times[times.size() - 1], 0.01)}))
