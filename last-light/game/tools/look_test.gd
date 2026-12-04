## The mouse-look camera and blocking, with real mouse and key events through
## Godot's input (as a player's), on a real display (xvfb), not headless:
##  - a left click grabs the mouse in the strategy view (and doesn't attack);
##  - moving the mouse turns the camera and tilts it;
##  - holding Alt lets the cursor go; build mode lets it go;
##  - holding the right button blocks ("Blocking" shows), letting go stops;
##  - a middle click sends selected soldiers; a left click attacks.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/look_test.gd
## Prints LOOK_INPUT, and saves a few pictures to $SHOT_DIR.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var main: Node
var hud
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("look_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	hud = main.hud
	if hud.is_modal():
		hud._choose(0)
	for i in 5:
		await process_frame
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	main.clock = main.DAY_LENGTH * 0.3
	var bench = PerfBench.new()
	bench.main = main
	bench._recruit(3)
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	var res := {}
	res["third_person"] = not main.first_person
	res["free_cursor_note"] = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and hud._play_note != null and hud._play_note.visible
	await _shot("free_cursor")
	# A click grabs the mouse, and doesn't swing.
	await _click(Vector2(640, 360), MOUSE_BUTTON_LEFT)
	res["click_grabs"] = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	res["grab_click_no_attack"] = main.attack_cooldown == 0.0
	# Mouse movement turns and tilts the camera.
	var yaw0: float = main.cam_yaw
	var tilt0: float = main.tp_tilt
	await _move(Vector2(120, 0))
	res["mouse_turns"] = absf(main.cam_yaw - yaw0) > 0.2
	await _move(Vector2(0, 60))
	res["mouse_tilts"] = main.tp_tilt > tilt0
	await _shot("turned")
	# Right button held: blocking; let go: not.
	await _button(MOUSE_BUTTON_RIGHT, true)
	res["right_held_blocks"] = main.blocking and hud._play_note.visible and hud._play_note.text == "Blocking"
	var cd: float = main.attack_cooldown
	main._attack()
	res["no_attack_while_blocking"] = main.attack_cooldown == cd
	await _shot("blocking")
	await _button(MOUSE_BUTTON_RIGHT, false)
	res["release_stops"] = not main.blocking
	# A left click attacks (the mouse is held).
	main.attack_cooldown = 0.0
	main.player.stamina = 50.0   # (a swing spends stamina: the sign it happened, whatever the frame rate)
	await _click(Vector2(640, 360), MOUSE_BUTTON_LEFT)
	res["left_click_attacks"] = main.player.stamina < 50.0 or main.attack_cooldown > 0.0
	# Middle click: the selected soldiers go where the camera aims.
	main._set_selection(main.soldiers.duplicate())
	await _click(Vector2(640, 360), MOUSE_BUTTON_MIDDLE)
	res["middle_click_sends"] = not main.soldiers.is_empty() and main.soldiers.all(func(s): return s.mode == "hold")
	main._set_selection([])
	# Alt held: the cursor goes free; let go of Alt and click: held again.
	await _key(KEY_ALT, true)
	res["alt_frees_cursor"] = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
	await _shot("alt_free")
	await _key(KEY_ALT, false)
	await _click(Vector2(640, 360), MOUSE_BUTTON_LEFT)
	res["click_again_grabs"] = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	# Build mode: the cursor goes free to aim; leaving it, a click grabs again.
	await _key(KEY_B, true)
	await _key(KEY_B, false)
	res["build_mode_frees_cursor"] = main.build_mode and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
	await _key(KEY_B, true)
	await _key(KEY_B, false)
	# Esc: the pause menu lets the cursor go too.
	await _click(Vector2(640, 360), MOUSE_BUTTON_LEFT)
	await _key(KEY_ESCAPE, true)
	await _key(KEY_ESCAPE, false)
	res["menu_frees_cursor"] = hud.is_modal() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
	print("LOOK_INPUT ", JSON.stringify(res))
	quit(0)


func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))


func _frames(n := 4) -> void:
	for i in n:
		await process_frame


func _move(rel: Vector2) -> void:
	for k in 6:
		var m := InputEventMouseMotion.new()
		m.relative = rel / 6.0
		m.position = Vector2(640, 360)
		m.global_position = m.position
		Input.parse_input_event(m)
		await process_frame
	await _frames()


func _button(b: int, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	e.position = Vector2(640, 360)
	e.global_position = e.position
	e.button_mask = MOUSE_BUTTON_MASK_RIGHT if (down and b == MOUSE_BUTTON_RIGHT) else 0
	Input.parse_input_event(e)
	await _frames()


func _click(at: Vector2, b: int) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = true
	e.position = at
	e.global_position = at
	Input.parse_input_event(e)
	await process_frame
	var u := e.duplicate() as InputEventMouseButton
	u.pressed = false
	Input.parse_input_event(u)
	await _frames()


func _key(code: int, down: bool) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.pressed = down
	Input.parse_input_event(k)
	await _frames()
