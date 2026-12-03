## Phase 8D (GRAPHICS_PHASE_8D_BUILDING_ARMY_MANAGEMENT_UI.md): the build
## palette (two pages, and short of materials), the building card (barracks,
## a growing field, a damaged wall), the barracks screen and the selected
## soldiers' panel (one, many), at a few sizes. With --managementUI=0 they are
## the same moments before (hint text, the barracks list, no panel).
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/management_shots.gd [-- --managementUI=0]
## Images go to $SHOT_DIR (default: user://management_shots). Prints
## MANAGE_LAYOUT (where each view is, and what it overlaps), MANAGE_PERF (the
## frame's draw calls per moment; with the new views, what each costs and
## whether it redraws while nothing changes) and MANAGE_INPUT (real clicks).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const SIZES := [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(1440, 900)]
const SCREENS := ["build_page1", "build_page2", "build_short", "card_barracks", "card_field", "card_wall",
	"barracks", "select_one", "select_many"]

var main: Node
var bench
var _dir := ""
var _spots := {}
var _built := {}


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("management_shots")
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
	main.rng.seed = 20261203
	bench = PerfBench.new()
	bench.main = main
	_spots = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(_spots["village"])
	bench._build_village(_spots["village"])
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	for b in main.buildings.values():
		if not _built.has(b.kind):
			_built[b.kind] = b
	var c0: Vector2i = main.world.cell_of(_spots["village"])
	var wall = main._add_structure("wood_wall", _lone_cell(c0))
	wall.hp = 38.0
	_built["damaged_wall"] = wall
	# A barracks of its own, apart (the village's is boxed in by cottages).
	_built["barracks"] = main._add_structure("barracks", _lone_cell(c0))
	var field = _built.get("field")
	if field:
		field.growth = 0.46
	bench._go(_spots["village"])
	bench._recruit(9)
	main.soldiers[0].kills = 4
	main.soldiers[1].hp -= 25.0
	main.soldiers[2].kills = 9
	main.soldiers[3].hp -= 50.0
	var sizes: Array = SIZES
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sizes="):
			sizes = Array(a.trim_prefix("--sizes=").split(",")).map(func(t): return Vector2i(int(t.split("x")[0]), int(t.split("x")[1])))
	if OS.get_cmdline_user_args().has("--no-shots"):
		sizes = []
	for sz in sizes:
		root.get_window().size = sz
		for i in 4:
			await process_frame
		for sc in SCREENS:
			await _show(sc)
			await RenderingServer.frame_post_draw
			var name := "%s_%dx%d" % [sc, sz.x, sz.y]
			root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
			_layout(name, sc)
			_hide(sc)
	# The cost of each moment at 1280x720.
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	var perf := {}
	for sc in SCREENS:
		await _show(sc)
		var row := {"frame_draw_calls": await _dc()}
		var v: Control = _view(sc)
		if v:
			var diffs := []
			for k in 3:
				v.visible = true
				var on := await _dc()
				v.visible = false
				var off := await _dc()
				diffs.append(on - off)
			v.visible = true
			diffs.sort()
			row["view_draw_calls"] = diffs[1]
			var drawn: Control = v.get_child(0) if v is CenterContainer else v
			var before: int = drawn.draws
			for i in 60:
				await process_frame
			row["redraws_in_60_frames"] = drawn.draws - before
		perf[sc] = row
		_hide(sc)
	print("MANAGE_PERF ", JSON.stringify(perf))
	if not main.hud.management_classic:
		await _input_test()
	print("MANAGE_DONE")
	quit(0)


## A free tile with no other building within 4 tiles (so its card is the one shown).
func _lone_cell(c0: Vector2i) -> Vector2i:
	for r in range(14, 40):
		for d in range(-r, r + 1):
			for c in [c0 + Vector2i(d, r), c0 + Vector2i(r, d), c0 + Vector2i(d, -r), c0 + Vector2i(-r, d)]:
				if not main.world.can_build(c) or not main.world.can_build(c + Vector2i(0, 1)):
					continue
				var alone := true
				for b in main.buildings.values():
					if maxi(absi(b.cell.x - c.x), absi(b.cell.y - c.y)) <= 4:
						alone = false
						break
				if alone:
					return c
	return c0 + Vector2i(20, 20)


func _free_cell(near: Vector2i) -> Vector2i:
	for r in range(0, 8):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := near + Vector2i(dx, dz)
				if main.world.can_build(c) and not main.buildings.has(c):
					return c
	return near


## Stands the player next to a building (with nothing else nearer).
func _stand_at(b) -> void:
	var best: Vector2 = b.pos + Vector2(0, 17)
	for off in [Vector2(0, 17), Vector2(0, -17), Vector2(17, 0), Vector2(-17, 0), Vector2(14, 14), Vector2(-14, 14), Vector2(14, -14), Vector2(-14, -14)]:
		var at: Vector2 = b.pos + off
		if main._nearest(main.buildings.values(), at, 24.0) == b and main.world.is_walkable(at):
			best = at
			break
	bench._go(best)
	main.player.facing = (b.pos - best).normalized()


func _show(sc: String) -> void:
	var p = main.player
	p.inventory.merge({"wood": 140, "stone": 60, "berries": 40, "hide": 3, "iron": 8, "gold": 4}, true)
	match sc:
		"build_page1", "build_page2", "build_short":
			bench._go(_spots["village"] + Vector2(0, 90))
			if sc == "build_short":
				p.inventory.merge({"wood": 9, "stone": 2, "berries": 1, "iron": 0, "gold": 0}, true)
			main._set_build_mode(true)
			main.build_index = main.Structure.ORDER.find("archer_tower" if sc == "build_page2" else ("barracks" if sc == "build_short" else "workbench"))
		"card_barracks":
			_stand_at(_built["barracks"])
		"card_field":
			_stand_at(_built["field"])
		"card_wall":
			_stand_at(_built["damaged_wall"])
		"barracks":
			bench._go(_spots["village"])
			main._open_barracks()
		"select_one":
			bench._go(_spots["village"])
			main._set_selection([main.soldiers[0]])
		"select_many":
			bench._go(_spots["village"])
			main._set_selection(main.soldiers.duplicate())
	for i in 6:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _hide(sc: String) -> void:
	if sc.begins_with("build"):
		main._set_build_mode(false)
	main.hud.close_inventory()
	main._set_selection([])


## The new view for a moment (null with ?managementUI=0).
func _view(sc: String) -> Control:
	var hud = main.hud
	if hud.management_classic:
		return null
	if sc.begins_with("build"):
		return hud._build_view
	if sc.begins_with("card"):
		return hud._card_view
	if sc == "barracks":
		return hud._army_center
	return hud._sel_view


func _layout(name: String, sc: String) -> void:
	var hud = main.hud
	var vp: Rect2 = hud._root.get_viewport_rect()
	var v := _view(sc)
	var boxes: Dictionary = hud.layout_boxes()
	if v == null:
		print("MANAGE_LAYOUT ", name, " viewport ", vp.size, " classic hint '", hud._hint_label.text.replace("\n", " / "), "'")
		return
	var r: Rect2 = v.get_global_rect()
	if sc == "barracks":
		r = (v.get_child(0) as Control).get_global_rect()
	var over := []
	for k in boxes:
		if sc != "barracks" and (boxes[k] as Rect2).intersects(r):
			over.append(k)
	print("MANAGE_LAYOUT ", name, " viewport ", vp.size, " view ", r, " on_screen ", vp.encloses(r), " overlapping ", over)


func _dc() -> int:
	var d := []
	for i in 3:
		await process_frame
	for i in 3:
		await process_frame
		d.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	d.sort()
	return d[1]


# ---------- Real clicks (Godot's input, as a player's mouse) ----------

func _input_test() -> void:
	var res := {}
	var hud = main.hud
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	# Build palette: a card picks, a tab turns the page, a click on it builds nothing, Done leaves.
	await _show("build_page1")
	var n_before: int = main.buildings.size()
	await _click(hud._build_view.button_center("select:forge"))
	res["card_click_picks"] = main.Structure.ORDER[main.build_index] == "forge"
	await _click(hud._build_view.button_center("page:1"))
	res["tab_click_turns_page"] = main.Structure.ORDER[main.build_index] == "archer_tower"
	res["palette_click_builds_nothing"] = main.buildings.size() == n_before
	await _key(KEY_3)
	res["number_key_still_picks"] = main.Structure.ORDER[main.build_index] == "oil_gate"
	await _key(KEY_TAB)
	res["tab_key_still_turns"] = main.Structure.ORDER[main.build_index] == "wood_wall"
	await _click(hud._build_view.button_center("done"))
	res["done_leaves_build_mode"] = not main.build_mode and not hud.is_build_palette_open()
	res["hotbar_back"] = hud._hotbar.visible
	# Building card: E on a barracks opens the barracks screen; X asks first.
	await _show("card_barracks")
	res["card_shows"] = hud.is_building_card_open()
	await _click(hud._card_view.button_center("use"))
	res["card_use_opens_barracks"] = hud._army_center != null and hud._army_center.visible
	# Barracks: Recruit 1 legionary, the same as the list's button.
	var army: int = main.soldiers.size()
	var wood: int = main.player.count("wood")
	await _click(hud._army_view.button_center("recruit:legionary:1"))
	res["recruit_click_recruits"] = main.soldiers.size() == army + 1 and main.player.count("wood") == wood - 3
	res["screen_refreshes"] = int(hud._army_view.model["army"]) == army + 1
	main.hud.close_inventory()
	await _show("card_wall")
	var hp: float = _built["damaged_wall"].hp
	await _click(hud._card_view.button_center("use"))
	res["card_repair_repairs"] = _built["damaged_wall"].hp > hp
	await _click(hud._card_view.button_center("demolish"))
	res["card_take_down_asks"] = hud._dialog_center.visible and main.buildings.has(_built["damaged_wall"].cell)
	hud._choose(1)   # "Keep it"
	for i in 3:
		await process_frame
	res["kept_after_no"] = main.buildings.has(_built["damaged_wall"].cell)
	# Selection panel: Formation (Z), Deselect (Esc).
	await _show("select_many")
	res["panel_shows"] = hud.is_selection_open()
	var f: String = main.formation
	await _click(hud._sel_view.button_center("formation"))
	res["formation_click_cycles"] = main.formation != f
	await _click(hud._sel_view.button_center("deselect"))
	res["deselect_click_clears"] = main.selected.is_empty() and not hud.is_selection_open()
	_hide("select_many")
	print("MANAGE_INPUT ", JSON.stringify(res))


func _click(at: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	root.push_input(m)
	var d := InputEventMouseButton.new()
	d.button_index = MOUSE_BUTTON_LEFT
	d.pressed = true
	d.position = at
	d.global_position = at
	root.push_input(d)
	var u := d.duplicate() as InputEventMouseButton
	u.pressed = false
	root.push_input(u)
	for i in 4:
		await process_frame


func _key(code: int) -> void:
	var k := InputEventKey.new()
	k.physical_keycode = code
	k.keycode = code
	k.pressed = true
	root.push_input(k)
	var u := k.duplicate() as InputEventKey
	u.pressed = false
	root.push_input(u)
	for i in 4:
		await process_frame
