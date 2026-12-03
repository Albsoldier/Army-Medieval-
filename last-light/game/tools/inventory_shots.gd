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
	if "--measure-only" in OS.get_cmdline_user_args():
		sizes = []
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
	await _measure()
	print("INV_DONE")
	quit(0)


## At 1280x720, the late situation: the inventory's own draw calls (open,
## less closed), memory and frame time, how often it redraws while you look
## at it; and, on the new screen, real clicks on what is drawn.
func _measure() -> void:
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	_set_scene("late")
	var hud = main.hud
	main._open_inventory()
	var view = hud._inv_view if hud._inv_view and hud._inv_view_center.visible else null
	var shown: Control = hud._inv_view_center if view else hud._inv_center
	# The inventory's own draw calls: shown, then hidden, a few times over,
	# with the game paused behind it as it is while the inventory is open (so
	# the world draws the same each time).
	var diffs := []
	for k in 5:
		shown.visible = true
		var on := await _frames_info(3)
		shown.visible = false
		var off := await _frames_info(3)
		diffs.append(int(on[0]) - int(off[0]))
	shown.visible = true
	diffs.sort()
	var d0: int = view.draws if view else 0
	var opened := await _frames_info(20)
	var redraws: int = (view.draws - d0) if view else -1
	hud.close_inventory()
	var closed := await _frames_info(20)
	main._open_inventory()
	print("INV_PERF ", JSON.stringify({"classic": hud.inventory_classic, "draw_calls_closed": closed[0], "draw_calls_open": opened[0],
		"inventory_draw_calls": diffs[diffs.size() / 2], "inventory_draw_calls_samples": diffs, "frame_ms_closed": closed[1], "frame_ms_open": opened[1],
		"texture_mem_mb": opened[2], "video_mem_mb": opened[3], "redraws_in_20_idle_frames": redraws}))
	if view == null:
		return
	# Real clicks on the drawn screen.
	var p = main.player
	p.equipped = "hands"
	main._open_inventory()
	await process_frame
	await process_frame
	var results := {}
	results["tool_click_equips"] = _click_region(view, "tool", "axe") and p.equipped == "axe"
	var berries: int = p.count("berries")
	_click_region(view, "pack", "berries")
	await process_frame
	_click_region(view, "pack", "berries", true)   # the second click of a double-click (as the engine marks it): eat
	results["double_click_eats"] = p.count("berries") == berries - 1
	await process_frame
	await process_frame
	view.select("equip", "armour")
	await process_frame
	await process_frame
	var worn: bool = p.armour_on
	_click_region(view, "do", "armour")
	results["card_button_takes_off_armour"] = p.armour_on != worn
	_click_region(view, "do", "armour")
	results["and_wears_it_again"] = p.armour_on == worn
	print("INV_CLICKS ", JSON.stringify(results))


func _click_region(view, kind: String, id: String, double := false) -> bool:
	for rg in view._regions:
		if rg[1] == kind and rg[2] == id:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = true
			e.double_click = double
			e.position = (rg[0] as Rect2).get_center()
			view._gui_input(e)
			return true
	return false


## Draw calls (median), frame time (mean, ms), texture and video memory (MB).
func _frames_info(n: int) -> Array:
	var dc := []
	var ms := []
	var last := Time.get_ticks_usec()
	for i in n:
		await process_frame
		var now := Time.get_ticks_usec()
		ms.append((now - last) / 1000.0)
		last = now
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	dc.sort()
	var avg := 0.0
	for m in ms:
		avg += m
	return [dc[dc.size() / 2], snappedf(avg / ms.size(), 0.1),
		snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.1)]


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
