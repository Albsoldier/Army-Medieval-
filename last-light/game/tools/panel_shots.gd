## The other screens, restyled (GRAPHICS_PHASE_8C_CHARACTER_PROGRESSION_INTERFACE.md,
## "the other screens and storage"): the workbench, forge, smokehouse,
## barracks and village panels, and the storage screen for a chest (with its
## split chooser open), a horse's saddlebags and the treasure vault, at a few
## sizes. With --inventoryUI=0 they are the screens before.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/panel_shots.gd [-- --inventoryUI=0]
## Images go to $SHOT_DIR (default: user://panel_shots). Prints PANEL_LAYOUT
## (each screen on screen) and PANEL_PERF (each screen's draw calls).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const SIZES := [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(1440, 900)]

var main: Node
var bench
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("panel_shots")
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
	var p = main.player
	p.inventory.merge({"wood": 126, "stone": 48, "berries": 12, "raw_meat": 4, "cooked_meat": 9, "ore": 7, "iron": 5,
		"steel": 2, "hide": 4, "salve": 2, "gold": 80, "wheat": 6}, true)
	p.spear_tier = 1
	p.has_axe = true
	var c0: Vector2i = main.world.cell_of(p.pos)
	var chest = main._add_structure("chest", c0 + Vector2i(5, 5), -1.0, {"wood": 40, "stone": 22, "bread": 3, "iron": 4})
	var vault = main._add_structure("vault", c0 + Vector2i(8, 5), -1.0, {"gold": 60})
	var horse = main._spawn_horse(p.pos + Vector2(40, 0), 1, false)
	horse.items = {"wood": 30, "hide": 2}
	main.tame_horses.append(horse)
	bench._recruit(8)
	var sizes: Array = SIZES
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sizes="):
			sizes = Array(a.trim_prefix("--sizes=").split(",")).map(func(t): return Vector2i(int(t.split("x")[0]), int(t.split("x")[1])))
	var screens := ["workbench", "forge", "smokehouse", "barracks", "village", "chest", "chest_split", "saddlebags", "vault"]
	for sz in sizes:
		root.get_window().size = sz
		for i in 4:
			await process_frame
		for sc in screens:
			_open(sc, chest, vault, horse)
			for i in 5:
				main.clock = main.DAY_LENGTH * 0.3
				await process_frame
			await RenderingServer.frame_post_draw
			var name := "%s_%dx%d" % [sc, sz.x, sz.y]
			root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
			_layout(name)
			main.hud.close_inventory()
	# Each screen's draw calls, at 1280x720: shown, then hidden, the game paused behind.
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	var perf := {}
	for sc in screens:
		_open(sc, chest, vault, horse)
		await process_frame
		var shown: Control = _shown()
		var diffs := []
		for k in 3:
			shown.visible = true
			var on := await _dc()
			shown.visible = false
			var off := await _dc()
			diffs.append(on - off)
		shown.visible = true
		diffs.sort()
		perf[sc] = diffs[1]
		main.hud.close_inventory()
	print("PANEL_PERF ", JSON.stringify(perf))
	if not main.hud.inventory_classic:
		await _real_input_test(chest)
	print("PANEL_DONE")
	quit(0)


func _open(sc: String, chest, vault, horse) -> void:
	match sc:
		"workbench", "forge", "smokehouse":
			main._open_station(sc)
		"barracks":
			main._open_barracks()
		"village":
			main._open_village()
		"chest", "chest_split":
			main._open_chest(chest)
			if sc == "chest_split" and main.hud._store_view:
				main.hud._store_view._split = {"side": "pack", "item": "stone", "max": 48, "n": 24}
		"saddlebags":
			main._open_horse(horse)
		"vault":
			main._open_vault(vault)


## The screen that is showing (new or old).
func _shown() -> Control:
	var hud = main.hud
	for c in [hud._panel_center, hud._store_center]:
		if c and c.visible:
			return c
	if hud._dialog_center.visible:
		return hud._dialog_center
	return hud._inv_center


func _layout(name: String) -> void:
	var hud = main.hud
	var vp: Rect2 = hud._root.get_viewport_rect()
	var c := _shown()
	var r: Rect2 = (c.get_child(0) as Control).get_global_rect() if c.get_child_count() > 0 else c.get_global_rect()
	print("PANEL_LAYOUT ", name, " viewport ", vp.size, " panel ", r, " on_screen ", vp.encloses(r))


func _dc() -> int:
	var d := []
	for i in 3:
		await process_frame
	for i in 3:
		await process_frame
		d.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	d.sort()
	return d[1]


## Drag and drop with real mouse events, through Godot's input (the same path
## a player's mouse takes): a drag across, a Shift-drag, a right-click split
## chooser (-10, Move), and a double-click. Checks the counts after each.
func _real_input_test(chest) -> void:
	var p = main.player
	p.inventory["stone"] = 48
	p.inventory["wood"] = 20
	chest.items = {}
	main._open_chest(chest)
	for i in 3:
		await process_frame
	var view = main.hud._store_view
	var res := {}
	await _drag(view, "pack:stone", "store", false)
	res["drag_moves_all"] = p.count("stone") == 0 and int(chest.items.get("stone", 0)) == 48
	await _drag(view, "store:stone", "pack", true)
	res["shift_drag_moves_half"] = p.count("stone") == 24 and int(chest.items.get("stone", 0)) == 24
	# Right-click the wood, -10 (20 -> 10 by default half... from 10: -10 clamps to 1), +10 -> 11, Move.
	await _click(view, _slot_at(view, "pack:wood"), MOUSE_BUTTON_RIGHT)
	await _click(view, _region_center(view, "split_step", "-1"), MOUSE_BUTTON_LEFT)   # 10 -> 9
	await _click(view, _region_center(view, "split_move", ""), MOUSE_BUTTON_LEFT)
	res["split_moves_chosen"] = p.count("wood") == 11 and int(chest.items.get("wood", 0)) == 9
	await _click(view, _slot_at(view, "store:wood"), MOUSE_BUTTON_LEFT, true)
	res["double_click_moves_all"] = p.count("wood") == 20 and not chest.items.has("wood")
	res["nothing_lost"] = p.count("stone") + int(chest.items.get("stone", 0)) == 48 and p.count("wood") + int(chest.items.get("wood", 0)) == 20
	main.hud.close_inventory()
	print("PANEL_INPUT ", JSON.stringify(res))


func _slot_at(view, key: String) -> Vector2:
	return _region_center(view, "slot", key)


func _region_center(view, kind: String, id: String) -> Vector2:
	for rg in view._regions:
		if rg[1] == kind and rg[2] == id:
			return view.get_global_transform() * (rg[0] as Rect2).get_center()
	return Vector2(-100, -100)


func _area_center(view, side: String) -> Vector2:
	return _region_center(view, "area", side)


func _push(e: InputEvent) -> void:
	root.push_input(e)


func _click(view, at: Vector2, button: int, double := false) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	_push(m)
	for k in (2 if double else 1):
		var d := InputEventMouseButton.new()
		d.button_index = button
		d.pressed = true
		d.double_click = double and k == 1
		d.position = at
		d.global_position = at
		_push(d)
		var u := d.duplicate() as InputEventMouseButton
		u.pressed = false
		u.double_click = false
		_push(u)
	for i in 3:
		await process_frame


func _drag(view, from_key: String, to_side: String, shift: bool) -> void:
	var a := _slot_at(view, from_key)
	var b := _area_center(view, to_side)
	var m := InputEventMouseMotion.new()
	m.position = a
	m.global_position = a
	_push(m)
	var d := InputEventMouseButton.new()
	d.button_index = MOUSE_BUTTON_LEFT
	d.pressed = true
	d.shift_pressed = shift
	d.position = a
	d.global_position = a
	_push(d)
	await process_frame
	for k in 6:
		var mv := InputEventMouseMotion.new()
		mv.position = a.lerp(b, (k + 1) / 6.0)
		mv.global_position = mv.position
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		_push(mv)
		await process_frame
	var u := InputEventMouseButton.new()
	u.button_index = MOUSE_BUTTON_LEFT
	u.pressed = false
	u.position = b
	u.global_position = b
	_push(u)
	for i in 3:
		await process_frame
