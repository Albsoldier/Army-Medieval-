## Phase 8B (GRAPHICS_PHASE_8B_INVENTORY_EQUIPMENT_INTERFACE.md): the
## inventory screen at every size the phase checks, in four situations: early
## (a few things, bare hands), mid-game (a spear, tools, hide armour, a torch;
## a food selected), late (a full pack, gilded gear, a lantern; a recipe
## selected) and a failed action (crafting without the wood: the message).
## The same values every run, so a run with --inventoryUI=0 (the inventory
## before) and one without compare.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game --fixed-fps 30 \
##       --rendering-driver opengl3 --script res://tools/inventory_shots.gd [-- --inventoryUI=0]
## Images go to $SHOT_DIR (default: user://inventory_shots) as <situation>_<w>x<h>.png.
## Checks that the inventory is all on screen (INV_LAYOUT lines).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const SIZES := [Vector2i(1920, 1080), Vector2i(1600, 900), Vector2i(1366, 768), Vector2i(1280, 720),
	Vector2i(1024, 768), Vector2i(1440, 900), Vector2i(1680, 1050)]

var main: Node
var bench
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("inventory_shots")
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
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	main.clock = main.DAY_LENGTH * 0.3
	main._update_lighting()
	var sizes: Array = SIZES
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sizes="):
			sizes = Array(a.trim_prefix("--sizes=").split(",")).map(func(t): return Vector2i(int(t.split("x")[0]), int(t.split("x")[1])))
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	for sz in sizes:
		root.get_window().size = sz
		for i in 4:
			await process_frame
		for sc in ["early", "mid", "late", "failed"]:
			if only != "" and not sc in only.split(","):
				continue
			_set_scene(sc)
			for i in 6:
				main.clock = main.DAY_LENGTH * 0.3
				await process_frame
			await RenderingServer.frame_post_draw
			var name := "%s_%dx%d" % [sc, sz.x, sz.y]
			root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
			_check_layout(name)
			main.hud.close_inventory()
	print("INV_DONE")
	quit(0)


func _set_scene(sc: String) -> void:
	var p = main.player
	for k in p.inventory:
		p.inventory[k] = 0
	p.spear_tier = -1
	p.sword_tier = -1
	p.armour_tier = -1
	p.has_axe = false
	p.has_pickaxe = false
	p.lantern = false
	p.torch_time = 0.0
	p.equipped = "hands"
	p.health = 100.0
	var select := []
	match sc:
		"early":
			p.inventory.merge({"wood": 6, "stone": 2, "berries": 4}, true)
		"mid":
			p.inventory.merge({"wood": 23, "stone": 9, "berries": 7, "raw_meat": 2, "cooked_meat": 3, "hide": 5, "salve": 1}, true)
			p.spear_tier = 1
			p.has_axe = true
			p.has_pickaxe = true
			p.armour_tier = 0
			p.armour_on = true
			p.torch_time = 96.0
			p.equipped = "spear"
			p.health = 72.0
			select = ["pack", "cooked_meat"]
		"late":
			p.inventory.merge({"wood": 126, "stone": 48, "berries": 12, "raw_meat": 4, "cooked_meat": 9,
				"smoked_meat": 6, "bread": 3, "wheat": 11, "ore": 7, "iron": 5, "steel": 2, "hide": 4, "salve": 2, "gold": 37}, true)
			p.spear_tier = 4
			p.sword_tier = 2
			p.armour_tier = 3
			p.armour_on = true
			p.has_axe = true
			p.has_pickaxe = true
			p.lantern = true
			p.lantern_on = true
			p.equipped = "sword"
			select = ["craft", "make:gear:spear:1"]
		"failed":
			p.inventory.merge({"wood": 1, "stone": 1}, true)
			select = ["craft", "craft:torch"]
	main._open_inventory()
	var hud = main.hud
	if hud._inv_view and not select.is_empty():
		hud._inv_view.select(select[0], select[1])
	if sc == "failed":
		main._on_inventory_action("craft:torch")   # not enough wood: the game says so


## The inventory (and, if open, its tooltip) on screen, and not cut off.
func _check_layout(name: String) -> void:
	var hud = main.hud
	var vp: Rect2 = hud._root.get_viewport_rect()
	var panel: Control = hud._inv_view if (hud._inv_view and hud._inv_view_center.visible) else hud._inv_center.get_child(0)
	var r: Rect2 = panel.get_global_rect()
	print("INV_LAYOUT ", name, " viewport ", vp.size, " panel ", r, " on_screen ", vp.encloses(r))
