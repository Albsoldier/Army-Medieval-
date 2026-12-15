## Last Light launcher: screenshots of each state at desktop sizes (a real window,
## e.g. under xvfb). Needs the test web server (tools/run_launcher_shots.sh).
##   godot --path last-light/launcher --rendering-driver opengl3 --script res://tools/launcher_shots.gd -- --dir=<dir> --exe=<LastLight.exe> --out=<dir>
extends SceneTree

var dir := ""
var exe := ""
var out := ""
var L: Control


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="): dir = a.trim_prefix("--dir=")
		elif a.begins_with("--exe="): exe = a.trim_prefix("--exe=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	_run.call_deferred()


func _shot(name: String, size := Vector2i(960, 600)) -> void:
	root.size = size
	DisplayServer.window_set_size(size)
	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)


func _wait_state() -> void:
	var t := Time.get_ticks_msec()
	while L.state == "checking" and Time.get_ticks_msec() - t < 15000:
		await process_frame


func _run() -> void:
	var game := dir.path_join("game")
	DirAccess.make_dir_recursive_absolute(game)
	DirAccess.copy_absolute(exe, game.path_join("LastLight.exe"))
	FileAccess.open(game.path_join("LastLight.pck"), FileAccess.WRITE).store_string("pck")
	var m := {"schema": 1, "product": "last-light", "channel": "stable", "platform": "windows-x86_64",
		"version": "0.2.0", "released": "2027-01-10", "min_launcher": "0.1.0",
		"notes": "The Harbour Market\n\n- Traders now visit the harbour each morning: sell surplus wood and stone for coin.\n- New: market stalls, buildable in any settlement.\n- Wolves no longer slip through closed gates.\n- Faster loading on slower PCs.\n\nYour saves and characters carry over unchanged.",
		"package": {"url": "https://downloads.example.test/last-light/windows/stable/0.2.0/LastLight-0.2.0-windows-x86_64.zip", "size": 42928888, "sha256": "a".repeat(64)},
		"files": [{"path": "LastLight.exe", "size": 1, "sha256": "b".repeat(64)}, {"path": "LastLight.pck", "size": 1, "sha256": "c".repeat(64)}]}
	var f := FileAccess.open(dir.path_join("new.json"), FileAccess.WRITE); f.store_string(JSON.stringify(m)); f.close()
	m["version"] = "0.1.0"
	m["notes"] = "First Windows release."
	m["released"] = "2026-12-15"
	f = FileAccess.open(dir.path_join("same.json"), FileAccess.WRITE); f.store_string(JSON.stringify(m)); f.close()
	L = load("res://main.tscn").instantiate()
	L.set("dev", true)
	root.add_child(L)
	for i in 5:
		await process_frame
	L.allowed_hosts = PackedStringArray(["downloads.example.test"])
	L.set_game_folder(game)
	await _shot("1_not_configured")
	for c in [["2_update_available", "http://127.0.0.1:8870/new.json"], ["3_up_to_date", "http://127.0.0.1:8870/same.json"], ["4_server_unavailable", "http://127.0.0.1:8879/m.json"]]:
		L.manifest_url = c[1]
		L.check_for_update()
		await _wait_state()
		await _shot(c[0])
	L.manifest_url = "http://127.0.0.1:8870/new.json"
	L.check_for_update()
	await _wait_state()
	await _shot("5_update_1366x768", Vector2i(1366, 768))
	await _shot("6_update_1920x1080", Vector2i(1920, 1080))
	L.set_game_folder(dir.path_join("nowhere"))
	L.play()
	await _shot("7_missing_game")
	L._message.hide()
	L._toggle_settings()
	await _shot("8_settings")
	quit(0)
