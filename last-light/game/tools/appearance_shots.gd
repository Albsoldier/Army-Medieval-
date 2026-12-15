## PE1 step 2 (PE1_STEP2_CHARACTER_CUSTOMIZATION_REPORT.md): screenshots of the
## character customization. Line-ups of survivors drawn as other players are
## (remote Player bodies, the same model, shader and helmets), and the character
## screen at desktop and phone sizes. Also prints each line-up's draw calls,
## primitives and video memory.
##   xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 \
##       --resolution 1280x720 --script res://tools/appearance_shots.gd
## Images go to $SHOT_DIR (default: user://appearance_shots).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const PlayerScript = preload("res://scripts/player.gd")
const Appearance = preload("res://scripts/character_appearance.gd")

var main: Node
var _dir := ""
var _bodies: Array = []
var _bench


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("appearance_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3000.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _looks() -> Dictionary:
	return {
		"armour": Appearance.ARMOURS.map(func(a): return {"armour": a, "headgear": "none", "accent": "brass"}),
		"headgear": Appearance.HEADGEAR.map(func(h): return {"headgear": h, "armour": "mail"}),
		"hair": [{"headgear": "none", "hair": "long"}, {"headgear": "none", "hair": "cropped"}, {"headgear": "none", "hair": "bald"},
			{"headgear": "none", "hair": "long", "beard": false}, {"headgear": "none", "hair": "cropped", "hair_colour": "blond"},
			{"headgear": "none", "hair": "long", "hair_colour": "auburn"}, {"headgear": "none", "hair": "cropped", "hair_colour": "grey", "skin": "dark"}],
		"clothing": Appearance.CLOTHING.map(func(c): return {"clothing": c, "headgear": "none", "armour": "tunic"}),
		"styles": [
			{"armour": "gambeson", "headgear": "open_helm", "clothing": "russet", "accent": "iron", "heraldry": "none", "hair": "cropped"},   # a foot soldier
			{"armour": "plate", "headgear": "closed_helm", "clothing": "royal_blue", "accent": "gold", "heraldry": "royal_blue"},   # a knight
			{"armour": "leather", "headgear": "hood", "clothing": "green", "accent": "brass", "backpack": true},   # a ranger
			{"armour": "mail", "headgear": "none", "clothing": "crimson", "accent": "gold", "heraldry": "crimson", "hair": "long", "hair_colour": "black", "skin": "tan"},   # a noble warrior
		],
	}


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
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	var bench = PerfBench.new()
	bench.main = main
	_bench = bench
	var spots: Dictionary = bench._find_spots()
	var at: Vector2 = spots["empty"]
	main.world.set_season("summer")
	main._update_weather()
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.player.visible = false
	var looks := _looks()
	for name in ["armour", "headgear", "hair", "clothing", "styles"]:
		await _lineup(name, looks[name], at, "idle")
	await _lineup("styles_walk", looks["styles"], at, "walk")
	await _lineup("styles_run", looks["styles"], at, "run")
	# A close look at the helmets and the tabard.
	await _lineup("knight_close", [looks["styles"][1], looks["styles"][3]], at, "idle", 0.42)
	_clear()
	main.player.visible = true
	# The character screen at desktop and phone sizes.
	main.hud.visible = true
	for sz in [Vector2i(1280, 720), Vector2i(844, 390), Vector2i(390, 844)]:
		get_root().size = sz
		DisplayServer.window_set_size(sz)
		main.hud.open_creator({"armour": "plate", "headgear": "open_helm", "clothing": "crimson", "heraldry": "gold", "accent": "blackened"}, func(_s: bool, _l: Dictionary) -> void: pass)
		for i in 60:
			await process_frame
		await RenderingServer.frame_post_draw
		var cr: Control = main.hud.creator()
		get_root().get_texture().get_image().save_png(_dir.path_join("screen_%dx%d.png" % [sz.x, sz.y]))
		main.hud.creator().close(false)
		print("APPEARANCE screen %dx%d" % [sz.x, sz.y])
	print("APPEARANCE_DONE")
	quit(0)


func _clear() -> void:
	for b in _bodies:
		b.queue_free()
	_bodies.clear()


func _lineup(name: String, list: Array, at: Vector2, anim: String, zoom := 0.62) -> void:
	_clear()
	var gap := 1.2
	var n := list.size()
	var origin: Vector3 = main.world.to_3d(at)
	for i in n:
		var b = PlayerScript.new()
		b.remote = true
		b.world = main.world
		b.remote_point = origin + Vector3((i - (n - 1) * 0.5) * gap, 0, 0)
		b.remote_anim = anim
		main.add_child(b)
		b.set_look(list[i])
		_bodies.append(b)
	main.zoom = zoom * (1.0 + 0.12 * maxf(0, n - 4))
	main.cam_yaw = 0.0
	_bench._go(at)
	main.player.visible = false
	for i in 120:
		main.clock = main.DAY_LENGTH * 0.3
		main._update_lighting()
		for b in _bodies:
			b.facing = Vector2(0, 1)
			b.tick_visuals(1.0 / 30.0)
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("APPEARANCE ", name, " ", JSON.stringify({
		"characters": n,
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"video_mem_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.1)}))
