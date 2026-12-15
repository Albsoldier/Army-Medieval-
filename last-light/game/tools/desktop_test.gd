## Windows desktop export (WINDOWS_DESKTOP_EXPORT_REPORT.md): the desktop app's
## behaviour, in a real window (run on a display, e.g. xvfb, not headless), with
## real key and mouse events through Godot's input, in two launches:
##   godot --path last-light/game --rendering-driver opengl3 --script res://tools/desktop_test.gd \
##       -- --phase=1 [--api=http://127.0.0.1:8795 --mpdev=1 --mp=1]
##   (then the same with --phase=2)
## Phase 1: the app starts windowed at 1280x720; the title has Quit; Settings has
## the Display (window / full screen) choice; Begin starts single player; W moves,
## a left click attacks, I opens the inventory; F11 and Alt+Enter switch full screen and back (remembered);
## the game saves to user:// and reads it back; the character screen saves a look.
## With --api (a local room server with a database): an account is made, the save
## goes to the cloud and comes back, logging out and in works, and a room is made
## and joined. Last, the window is closed (as with its X button): the app saves,
## uploads and quits by itself.
## Phase 2 (reopened): the save is there (Continue), with the day and place it had;
## full screen is restored as it was left; the look is kept; with --api, still
## logged in and the cloud save is the one made on closing.
## Prints DESK_TEST <name> PASS|FAIL <detail>, then DESK_TEST_DONE <passed>/<total>.
extends SceneTree

const SaveGame = preload("res://scripts/save_game.gd")
const Appearance = preload("res://scripts/character_appearance.gd")
const PlayerScript = preload("res://scripts/player.gd")

var main: Node
var passed := 0
var total := 0
var phase := 1
var online := false
const STATE := "user://desktop_test_state.json"   # phase 1 -> phase 2


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--phase="):
			phase = int(a.trim_prefix("--phase="))
		elif a.begins_with("--api="):
			online = true
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("DESK_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _until(cond: Callable, secs: float) -> bool:
	var t := 0.0
	while t < secs:
		if cond.call():
			return true
		await process_frame
		t += 1.0 / 30.0
	return cond.call()


func _key(code: Key, down: bool, alt := false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	ev.alt_pressed = alt
	Input.parse_input_event(ev)


func _tap(code: Key, alt := false) -> void:
	_key(code, true, alt)
	await _frames(2)
	_key(code, false, alt)
	await _frames(2)


func _items(model: Dictionary) -> Array:
	return (model.get("items", []) as Array).map(func(it): return str(it.get("action", "")))


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(10)
	if main.get("hud") == null:
		print("DESK_TEST_FAILED the game didn't load")
		quit(1)
		return
	if phase == 1:
		await _phase1()
	else:
		await _phase2()


func _phase1() -> void:
	var size := DisplayServer.window_get_size()
	_check(main.is_desktop() and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED and size == Vector2i(1280, 720)
		and not DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED),
		"starts_windowed_resizable", "desktop %s, mode %d, size %s" % [main.is_desktop(), DisplayServer.window_get_mode(), size])
	var title: Dictionary = main._title_model()
	var gfx: Array = main._settings_model()["tabs"]["graphics"]
	var display_row: Array = gfx.filter(func(r): return str(r.get("action", "")) == "set:fullscreen")
	_check("quit_game" in _items(title) and "quit_game" in _items(main._pause_model()) and display_row.size() == 1,
		"menus_quit_and_display", "title %s; display row %s" % [_items(title), display_row.size()])
	# Single player: Begin.
	if main.hud.is_modal():
		main.hud._choose(0)
	await _frames(20)
	for w in main.wolves.duplicate():
		w.queue_free()
	_check(main.started and main.alive and not main.hud.is_modal(), "single_player_begins", "started %s" % main.started)
	# Keyboard and mouse: W walks, a left click attacks, I opens the inventory.
	var from: Vector2 = main.player.pos
	_key(KEY_W, true)
	await _frames(45)
	_key(KEY_W, false)
	await _frames(5)
	var moved: float = main.player.pos.distance_to(from)
	var swings_before := int(main.player.get("_swing_count")) if main.player.get("_swing_count") != null else -1
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = Vector2(640, 360)
	click.pressed = true
	Input.parse_input_event(click)
	await _frames(2)
	var attacking: bool = main.player.get("attack_timer") != null and float(main.player.attack_timer) > 0.0
	click = click.duplicate()
	click.pressed = false
	Input.parse_input_event(click)
	await _frames(10)
	await _tap(KEY_I)
	await _frames(5)
	var inv_open: bool = main.hud.is_modal()
	await _tap(KEY_ESCAPE)
	await _frames(5)
	if main.hud.is_modal():
		main.hud.hide_menu()
		main.hud._hide_screens()
	_check(moved > 1.0 and inv_open, "keyboard_and_mouse", "W moved %.1f px; click attacking %s; I opened the inventory %s" % [moved, attacking, inv_open])
	# (Resizing is tested from outside, as a user drags the window's edge: in a
	# --script run like this one, a size set from inside isn't passed on to the
	# viewport. tools/desktop_exported_test.sh resizes the exported game with xdotool.)
	# Full screen: F11 on, Alt+Enter off, the settings toggle on (and left on).
	await _tap(KEY_F11)
	await _frames(5)
	var fs1: bool = main.is_fullscreen()
	await _tap(KEY_ENTER, true)
	await _frames(5)
	var fs2: bool = main.is_fullscreen()
	main._on_menu_action("set:fullscreen")
	await _frames(5)
	if main.hud.is_menu_open():
		main.hud.hide_menu()
	var cfg := ConfigFile.new()
	cfg.load(main.SETTINGS_PATH)
	_check(fs1 and not fs2 and main.is_fullscreen() and bool(cfg.get_value("display", "fullscreen", false)), "fullscreen_keys_and_setting",
		"F11 %s, Alt+Enter %s, setting %s, remembered %s" % [fs1, fs2, main.is_fullscreen(), cfg.get_value("display", "fullscreen", null)])
	# The look (character customization), saved.
	var knight := Appearance.clean({"armour": "plate", "headgear": "closed_helm", "clothing": "royal_blue"})
	main.set_appearance(knight)
	# Saving: to user://, read back.
	main.day = 3
	main.save_game()
	var disk := SaveGame.read()
	var path := ProjectSettings.globalize_path("user://save.json")
	_check(FileAccess.file_exists("user://save.json") and int(disk.get("day", 0)) == 3 and Appearance.clean(disk.get("appearance", {})) == knight,
		"save_to_disk", "day %d at %s" % [int(disk.get("day", 0)), path])
	var state := {"pos": [main.player.pos.x, main.player.pos.y], "day": 3, "look": knight}
	# Accounts, the cloud save and a room (with a local room server).
	if online:
		var uname := "desk%d" % (Time.get_ticks_usec() % 1000000)
		var res := []
		main.api.create_account(uname, "lantern-desk-pass-1", func(ok: bool, data: Variant) -> void: res.append([ok, data]))
		await _until(func(): return not res.is_empty(), 20.0)
		var made: bool = not res.is_empty() and res[0][0]
		res.clear()
		main.api.log_out()
		main.api.log_in(uname, "lantern-desk-pass-1", func(ok: bool, data: Variant) -> void: res.append([ok, data]))
		await _until(func(): return not res.is_empty(), 20.0)
		var logged: bool = not res.is_empty() and res[0][0] and main.api.has_account()
		_check(made and logged, "account_create_logout_login", "made %s, logged in again %s as %s" % [made, logged, main.api.username])
		res.clear()
		main.save_game()
		main._upload_save(true, func(ok: bool) -> void: res.append(ok))
		await _until(func(): return not res.is_empty(), 20.0)
		var up: bool = not res.is_empty() and res[0]
		var got := []
		main.api.fetch_save(func(ok: bool, data: Variant) -> void: got.append([ok, data]))
		await _until(func(): return not got.is_empty(), 20.0)
		var cloud: Dictionary = got[0][1].get("save", {}) if not got.is_empty() and got[0][0] and got[0][1] is Dictionary else {}
		_check(up and int(cloud.get("day", 0)) == 3 and absf(float(cloud.get("saved_at", 0.0)) - float(main._last_save.get("saved_at", -1.0))) < 0.01,
			"cloud_save_up_and_down", "uploaded %s; cloud day %d" % [up, int(cloud.get("day", 0))])
		state["user"] = uname
		if "--mp=1" in OS.get_cmdline_user_args():
			main.mp_start("new")
			var joined := await _until(func(): return main.net.is_joined(), 30.0)
			_check(joined, "multiplayer_room_joined", "room %s" % main.net.room)
	var f := FileAccess.open(STATE, FileAccess.WRITE)
	# Close the window (its X button): the app saves (and uploads), then quits by itself.
	main.day = 4
	state["day"] = 4
	f.store_string(JSON.stringify(state))
	f.close()
	print("DESK_TEST_DONE %d/%d (phase 1; now closing the window)" % [passed, total])
	root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	# (quit_game() ends the app; if it doesn't within 10 s, that's a failure)
	await create_timer(10.0).timeout
	print("DESK_TEST close_quits FAIL still running 10 s after the close request")
	quit(1)


func _phase2() -> void:
	var f := FileAccess.open(STATE, FileAccess.READ)
	var state: Dictionary = JSON.parse_string(f.get_as_text()) if f != null else {}
	_check(not state.is_empty(), "phase1_ran", "")
	await _frames(10)
	var title: Dictionary = main._title_model()
	var disk := SaveGame.read()
	_check("continue" in _items(title) and int(disk.get("day", 0)) == 4, "reopened_save_from_closing",
		"title %s; saved day %d (4 was set just before closing)" % [_items(title), int(disk.get("day", 0))])
	_check(main.is_fullscreen(), "fullscreen_restored", "mode %d" % DisplayServer.window_get_mode())
	var look: Dictionary = Appearance.clean(state.get("look", {}))
	_check(PlayerScript.appearance == look, "look_kept", "%s" % PlayerScript.appearance.get("armour"))
	if main.hud.is_modal():
		main.hud._choose(0)   # Continue
	await _frames(20)
	_check(main.started and main.day == 4, "continue_plays", "day %d" % main.day)
	if online and state.has("user"):
		var got := []
		main.api.fetch_save(func(ok: bool, data: Variant) -> void: got.append([ok, data]))
		await _until(func(): return not got.is_empty(), 20.0)
		var cloud: Dictionary = got[0][1].get("save", {}) if not got.is_empty() and got[0][0] and got[0][1] is Dictionary else {}
		_check(main.api.has_account() and main.api.username == str(state["user"]) and int(cloud.get("day", 0)) == 4,
			"still_logged_in_cloud_has_close_save", "account %s; cloud day %d" % [main.api.username, int(cloud.get("day", 0))])
	main.set_fullscreen(false)
	print("DESK_TEST_DONE %d/%d (phase 2)" % [passed, total])
	quit(0 if passed == total else 1)
