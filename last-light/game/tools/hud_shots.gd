## Phase 8A (GRAPHICS_PHASE_8A_HUD_STATUS_INTERFACE.md): the HUD at every
## screen size the phase checks, in four situations: an ordinary day in the
## village, a fight at low health and out of breath, a cold night with a
## torch, and a full pack with gear and an army. The same spots and values
## every run, so a run with --hud=0 (the HUD before) and one without compare.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game --fixed-fps 30 \
##       --rendering-driver opengl3 --script res://tools/hud_shots.gd [-- --hud=0] [-- --only=...]
## Images go to $SHOT_DIR (default: user://hud_shots) as <scene>_<w>x<h>.png.
## Also checks the layout: every HUD element on screen, none overlapping
## (prints HUD_LAYOUT lines).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

const SIZES := [Vector2i(1920, 1080), Vector2i(1600, 900), Vector2i(1366, 768), Vector2i(1280, 720),
	Vector2i(1024, 768), Vector2i(1440, 900), Vector2i(1680, 1050), Vector2i(800, 600)]

var main: Node
var bench
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("hud_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	main.rng.seed = 20261124
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	var scenes := ["day", "combat", "night", "full_pack"]
	var sizes: Array = SIZES
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sizes="):
			sizes = Array(a.trim_prefix("--sizes=").split(",")).map(func(t): return Vector2i(int(t.split("x")[0]), int(t.split("x")[1])))
	for sz in sizes:
		root.get_window().size = sz
		for i in 4:
			await process_frame
		for sc in scenes:
			if only != "" and not sc in only.split(","):
				continue
			await _set_scene(sc, spots)
			await RenderingServer.frame_post_draw
			var name := "%s_%dx%d" % [sc, sz.x, sz.y]
			root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
			_check_layout(name)
	print("HUD_DONE")
	quit(0)


## Puts the game in one of the four situations (only what the HUD shows).
func _set_scene(sc: String, spots: Dictionary) -> void:
	var p = main.player
	main.zoom = 1.0
	main.cam_yaw = 0.0
	p.torch_time = 0.0
	for k in p.inventory:
		p.inventory[k] = 0
	p.health = 100.0
	p.stamina = p.MAX_STAMINA
	p._winded = false
	p.hunger = 82.0
	p.warmth = 90.0
	p.sanity = 95.0
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()
	for wolf in main.wolves.duplicate():
		main.wolves.erase(wolf)
		wolf.queue_free()
	var clock := 0.3
	match sc:
		"day":
			p.inventory.merge({"wood": 14, "stone": 6, "berries": 5, "raw_meat": 1, "cooked_meat": 2}, true)
		"combat":
			p.inventory.merge({"wood": 3, "stone": 1, "berries": 0, "raw_meat": 2, "cooked_meat": 0}, true)
			p.spear_tier = 1
			p.equipped = "spear"
			p.hunger = 15.0
			p.health = 60.0
			p.stamina = 30.0
			for i in 2:
				var wolf = load("res://scripts/wolf.gd").new()
				wolf.world = main.world
				wolf.pos = p.pos + Vector2(60 + 30 * i, -30 + 50 * i)
				wolf.kind = "grey"
				main.entities.add_child(wolf)
				main.wolves.append(wolf)
		"night":
			p.inventory.merge({"wood": 8, "stone": 2, "berries": 1, "raw_meat": 0, "cooked_meat": 1}, true)
			p.torch_time = 74.0
			p.warmth = 22.0
			p.sanity = 18.0
			clock = 0.78
		"full_pack":
			p.inventory.merge({"wood": 126, "stone": 48, "berries": 12, "raw_meat": 4, "cooked_meat": 9,
				"smoked_meat": 6, "bread": 3, "wheat": 11, "ore": 7, "iron": 5, "steel": 2, "hide": 4, "salve": 2, "gold": 37}, true)
			p.spear_tier = 2
			p.sword_tier = 1
			p.armour_tier = 1
			p.has_axe = true
			p.has_pickaxe = true
			p.lantern = true
			p.equipped = "sword"
			bench._recruit(12)
	main.clock = main.DAY_LENGTH * clock
	main._update_lighting()
	for i in 45:
		main.clock = main.DAY_LENGTH * clock
		if sc == "combat":
			# Hurt now and then, as in a fight: the HUD's damage feedback.
			if i == 20 or i == 32:
				main._hurt(12.0, "a wolf")
			p.health = maxf(p.health, 1.0)
			p.spend_stamina(0.6)
		await process_frame
	if sc == "combat":
		p.health = 22.0
		p.spend_stamina(100.0)   # out of breath
		for i in 6:
			await process_frame


## Every HUD element that is showing: on screen, and not overlapping another.
func _check_layout(name: String) -> void:
	var hud = main.hud
	var vp: Rect2 = hud._root.get_viewport_rect()
	var boxes := {}
	if hud.has_method("layout_boxes"):
		boxes = hud.layout_boxes()
	else:
		for k in ["_hotbar", "minimap", "_help", "_toasts"]:
			var c = hud.get(k)
			if c is Control and (c as Control).is_visible_in_tree():
				boxes[k] = (c as Control).get_global_rect()
		var status: Control = hud._bars.get_parent().get_parent()
		boxes["status"] = status.get_global_rect()
	var off := []
	var overlaps := []
	for k in boxes:
		var r: Rect2 = boxes[k]
		if not vp.encloses(r.grow(-0.5)):
			off.append(k)
	var keys := boxes.keys()
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			if (boxes[keys[i]] as Rect2).grow(-1.0).intersects(boxes[keys[j]]):
				overlaps.append("%s+%s" % [keys[i], keys[j]])
	print("HUD_LAYOUT ", name, " viewport ", vp.size, " off_screen ", off, " overlapping ", overlaps)
