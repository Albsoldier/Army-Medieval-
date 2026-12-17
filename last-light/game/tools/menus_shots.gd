## Phase 8E (GRAPHICS_PHASE_8E_MENUS_SETTINGS.md): the title screen (a first
## visit, and a returning player), the pause menu, the three settings tabs,
## the save screen and a confirmation, at a few sizes. With --menusUI=0, the
## same moments before (the welcome, pause, settings and start-over dialogs).
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/menus_shots.gd [-- --menusUI=0]
## Images go to $SHOT_DIR (default: user://menus_shots). Prints MENU_LAYOUT,
## MENU_PERF (each screen's draw calls, and redraws while nothing changes) and
## MENU_INPUT (keys and clicks through Godot's input, as a player's).
## It writes a save (user://save.json) as it plays: delete it afterwards.
extends SceneTree

const SIZES := [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(1440, 900)]
const NEW := ["title_new", "title_return", "pause", "settings_audio", "settings_graphics", "settings_controls", "saves", "confirm"]
const OLD := ["title_new", "pause", "settings", "confirm"]

var main: Node
var hud
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("menus_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	load("res://scripts/save_game.gd").erase()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	hud = main.hud
	print("MENU_STARTUP title_open=%s dialog_open=%s started=%s" % [hud.is_menu_open(), hud._dialog_center.visible, main.started])
	if hud.is_modal():
		hud._choose(0)   # Begin
	for i in 10:
		await process_frame
	print("MENU_BEGUN started=%s menu_open=%s" % [main.started, hud.is_menu_open()])
	main.clock = main.DAY_LENGTH * 0.3
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.save_game()
	var screens: Array = OLD if hud.menus_classic else NEW
	var sizes: Array = SIZES
	if OS.get_cmdline_user_args().has("--no-shots"):
		sizes = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sizes="):
			sizes = Array(a.trim_prefix("--sizes=").split(",")).map(func(t): return Vector2i(int(t.split("x")[0]), int(t.split("x")[1])))
	for sz in sizes:
		root.get_window().size = sz
		for i in 4:
			await process_frame
		for sc in screens:
			await _show(sc)
			await RenderingServer.frame_post_draw
			var name := "%s_%dx%d" % [sc, sz.x, sz.y]
			root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
			_layout(name)
			_close()
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	var perf := {}
	for sc in screens:
		await _show(sc)
		var row := {"frame_draw_calls": await _dc()}
		var v: Control = hud._menu_view if not hud.menus_classic else null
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
			var before: int = v.draws
			for i in 60:
				await process_frame
			row["redraws_in_60_frames"] = v.draws - before
		perf[sc] = row
		_close()
	print("MENU_PERF ", JSON.stringify(perf))
	if not hud.menus_classic:
		await _input_test()
	print("MENU_DONE")
	quit(0)


func _show(sc: String) -> void:
	var classic: bool = hud.menus_classic
	match sc:
		"title_new":
			var was_name: String = main.api.player_name
			main.api.player_name = ""
			main.started = false
			main._show_welcome()
			for i in 3:
				await process_frame
			main.api.player_name = was_name
			main.started = true
		"title_return":
			main._open_title()
		"pause":
			main._open_menu()
		"settings":
			main._open_settings()   # (the old dialog)
		"settings_audio", "settings_graphics", "settings_controls":
			hud._menu_view.tab = sc.trim_prefix("settings_")
			main._menu_from = "pause"
			main._show_screen("settings")
		"saves":
			main._menu_from = "pause"
			main._show_screen("saves")
		"confirm":
			if classic:
				main._on_menu(4, "")   # "Start over" asks first
			else:
				main._menu_from = "pause"
				main._show_screen("saves")
				main._on_menu_action("new_game")
	for i in 5:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _close() -> void:
	hud.hide_menu()
	if hud._dialog_center.visible:
		hud._dim.visible = false
		hud._dialog_center.visible = false
		hud._on_choice = Callable()


func _layout(name: String) -> void:
	var vp: Rect2 = hud._root.get_viewport_rect()
	if hud.menus_classic:
		var d: Control = hud._dialog_center.get_child(0) if hud._dialog_center.get_child_count() > 0 else hud._dialog_center
		print("MENU_LAYOUT ", name, " viewport ", vp.size, " dialog ", d.get_global_rect(), " on_screen ", vp.encloses(d.get_global_rect()))
		return
	# The menu's own regions all inside the window.
	var inside := true
	var worst := Rect2()
	for rg in hud._menu_view._regions:
		var r: Rect2 = rg[0]
		if not vp.encloses(r):
			inside = false
			worst = r
	print("MENU_LAYOUT ", name, " viewport ", vp.size, " regions ", hud._menu_view._regions.size(), " all_on_screen ", inside, " ", worst if not inside else "")


func _dc() -> int:
	var d := []
	for i in 3:
		await process_frame
	for i in 3:
		await process_frame
		d.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	d.sort()
	return d[1]


# ---------- Real keys and clicks ----------

func _input_test() -> void:
	var res := {}
	var p = main.player
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	# Esc in the game opens the pause menu, and the game stands still.
	await _key(KEY_ESCAPE)
	res["esc_opens_pause"] = hud.menu_screen() == "pause"
	var clock0: float = main.clock
	var pos0: Vector2 = p.pos
	await _hold(KEY_W, 20)
	res["paused_while_open"] = is_equal_approx(main.clock, clock0) and p.pos == pos0
	await _key(KEY_SPACE)   # Space chooses the highlighted button (Resume), and doesn't attack
	res["space_on_resume_resumes"] = not hud.is_menu_open() and main.attack_cooldown == 0.0 and not main.player.airborne   # (nor jumps)
	await _key(KEY_ESCAPE)
	# Keys: Down x3 then Enter is Settings; the game never sees them.
	await _key(KEY_DOWN)
	await _key(KEY_DOWN)
	await _key(KEY_DOWN)
	await _key(KEY_ENTER)
	res["keys_reach_settings"] = hud.menu_screen() == "settings"
	# Down x3 to Sound effects (after the three tabs); Enter flips it; again, back.
	await _key(KEY_DOWN)
	await _key(KEY_DOWN)
	await _key(KEY_DOWN)
	var snd: bool = main.audio.sound_on
	await _key(KEY_ENTER)
	var flipped: bool = main.audio.sound_on == (not snd)
	var cfg := ConfigFile.new()
	cfg.load("user://settings.cfg")
	var saved_flip: bool = bool(cfg.get_value("audio", "sound", true)) == main.audio.sound_on
	await _key(KEY_ENTER)
	res["toggle_sound_by_keys"] = flipped and main.audio.sound_on == snd
	res["sound_setting_persists"] = saved_flip
	# The ambience volume slider: click it, then Left by keys.
	var amb = main.ambience
	if amb:
		var at: Vector2 = _slider_point("vol:ambience", 0.75)
		await _click(at)
		var v1: float = amb.volume_db
		await _key(KEY_LEFT)
		res["slider_click_and_keys"] = absf(v1 - lerpf(-40.0, 6.0, 0.75)) < 1.5 and is_equal_approx(amb.volume_db, v1 - 2.0) \
			and is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Ambient")), amb.volume_db)
		amb.set_volume_db(0.0)
	# Graphics: weather effects by a click on its row.
	await _click(hud._menu_view.button_center("tab:graphics"))
	var light: bool = main.atmosphere_light
	await _click(hud._menu_view.button_center("set:weather"))
	res["weather_setting_applies"] = main.atmosphere_light != light
	await _click(hud._menu_view.button_center("set:weather"))
	# Esc: back to the pause menu.
	await _key(KEY_ESCAPE)
	res["esc_backs_to_pause"] = hud.menu_screen() == "pause"
	# Save game by a click: the file has the new time, and a message says so.
	var t0 := float(load("res://scripts/save_game.gd").read().get("saved_at", 0.0))
	await process_frame
	OS.delay_msec(1100)
	await _click(hud._menu_view.button_center("save"))
	var t1 := float(load("res://scripts/save_game.gd").read().get("saved_at", 0.0))
	if OS.get_cmdline_user_args().has("--debug"):
		print("DBG save t0=%f t1=%f last=%f" % [t0, t1, float(main._last_save.get("saved_at", 0.0))])
	res["save_click_saves"] = t1 > t0 and hud._menu_view.message == "Game saved." and hud._menu_view.message_ok
	var cool: float = main.attack_cooldown
	res["clicks_never_attack"] = cool == 0.0
	# Load game: the save screen; Load asks first; Cancel keeps everything.
	await _click(hud._menu_view.button_center("saves"))
	res["save_screen_shows_slot"] = hud.menu_screen() == "saves" and not (hud._menu_view.model["slot"] as Dictionary).is_empty()
	await _click(hud._menu_view.button_center("load"))
	res["load_asks_first"] = hud.menu_screen() == "confirm"
	await _click(hud._menu_view.button_center("no"))
	res["cancel_returns"] = hud.menu_screen() == "saves" and main.started
	await _click(hud._menu_view.button_center("new_game"))
	await _key(KEY_ESCAPE)
	res["start_over_cancel_keeps_save"] = hud.menu_screen() == "saves" and load("res://scripts/save_game.gd").read().has("saved_at")
	await _key(KEY_ESCAPE)
	# Main menu: saves, shows the title; Continue resumes.
	await _click(hud._menu_view.button_center("main_menu"))
	res["main_menu_shows_title"] = hud.menu_screen() == "title" and main.started
	await _click(hud._menu_view.button_center("continue"))
	res["continue_resumes"] = not hud.is_menu_open() and not hud.is_modal()
	var clock1: float = main.clock
	for i in 10:
		await process_frame
	res["game_runs_again"] = main.clock > clock1
	print("MENU_INPUT ", JSON.stringify(res))


func _slider_point(action: String, frac: float) -> Vector2:
	var s: Array = hud._menu_view._slider.get(action, [])
	if s.is_empty():
		return Vector2(-1, -1)
	var r: Rect2 = s[0]
	return hud._menu_view.get_global_transform() * Vector2(r.position.x + r.size.x * frac, r.get_center().y)


func _dbg(tag: String) -> void:
	if OS.get_cmdline_user_args().has("--debug"):
		var it = hud._menu_view._items[hud._menu_view.focus] if hud.is_menu_open() and hud._menu_view.focus < hud._menu_view._items.size() else []
		print("DBG ", tag, " screen=", hud.menu_screen(), " focus=", hud._menu_view.focus if hud._menu_view else -1, " item=", it.slice(1) if not it.is_empty() else "", " sound=", main.audio.sound_on, " light=", main.atmosphere_light, " msg=", hud._menu_view.message if hud._menu_view else "")


func _key(code: int) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.pressed = true
	root.push_input(k)
	var u := k.duplicate() as InputEventKey
	u.pressed = false
	root.push_input(u)
	for i in 3:
		await process_frame
	_dbg("key %d" % code)


func _hold(code: int, frames: int) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.pressed = true
	root.push_input(k)
	Input.action_press("move_up")
	for i in frames:
		await process_frame
	Input.action_release("move_up")
	var u := k.duplicate() as InputEventKey
	u.pressed = false
	root.push_input(u)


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
	_dbg("click %s" % at)
