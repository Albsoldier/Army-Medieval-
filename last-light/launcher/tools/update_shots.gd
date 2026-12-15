## Last Light launcher, step 2: screenshots of downloading and installing (a real
## window, e.g. xvfb), against the local mock update server. Never production.
##   godot --path last-light/launcher --rendering-driver opengl3 --script res://tools/update_shots.gd -- \
##       --dir=<packages> --port=<port> --out=<shots> --real=<folder with pkg.zip, new/, game/> --dev
extends SceneTree

const Manifest = preload("res://scripts/manifest.gd")

var pk := ""
var port := 8871
var out := ""
var real := ""
var L: Control
var key: CryptoKey
var crypto := Crypto.new()
var n := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="): pk = a.trim_prefix("--dir=")
		elif a.begins_with("--port="): port = int(a.trim_prefix("--port="))
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--real="): real = a.trim_prefix("--real=")
	_run.call_deferred()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)


func _frames(k: int) -> void:
	for i in k:
		await process_frame


func _until(cond: Callable, secs: float) -> void:
	var t := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t < secs * 1000.0:
		await process_frame


func _offer(zip_path: String, mode: String, exe: String, pck: String, over := {}) -> void:
	n += 1
	var served := "pkg_%d.zip" % n
	DirAccess.copy_absolute(zip_path, pk.path_join(served))
	var m := {"schema": 1, "product": "last-light", "channel": "stable", "platform": "windows-x86_64",
		"version": "0.2.0", "released": "2027-01-10", "min_launcher": "0.1.0",
		"notes": "The Harbour Market\n\n- Traders now visit the harbour each morning: sell surplus wood and stone for coin.\n- New: market stalls, buildable in any settlement.\n- Wolves no longer slip through closed gates.\n\nYour saves and characters carry over unchanged.",
		"package": {"url": "http://127.0.0.1:%d/%s/%s" % [port, mode, served], "size": FileAccess.open(zip_path, FileAccess.READ).get_length(), "sha256": Manifest.file_sha256(zip_path)},
		"files": [{"path": "LastLight.exe", "size": FileAccess.open(exe, FileAccess.READ).get_length(), "sha256": Manifest.file_sha256(exe)},
			{"path": "LastLight.pck", "size": FileAccess.open(pck, FileAccess.READ).get_length(), "sha256": Manifest.file_sha256(pck)}]}
	if over.has("package_sha256"):
		m["package"]["sha256"] = over["package_sha256"]
	var text := JSON.stringify(m)
	var f := FileAccess.open(pk.path_join("m_%d.json" % n), FileAccess.WRITE); f.store_string(text); f.close()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	f = FileAccess.open(pk.path_join("m_%d.json.sig" % n), FileAccess.WRITE)
	f.store_string(Marshalls.raw_to_base64(crypto.sign(HashingContext.HASH_SHA256, ctx.finish(), key)))
	f.close()
	L.manifest_url = "http://127.0.0.1:%d/files/m_%d.json" % [port, n]
	L.check_for_update()
	await _until(func(): return L.state != "checking", 15.0)
	await _frames(5)


func _restore_game(dir: String, src: String) -> void:
	for f in ["LastLight.exe", "LastLight.pck"]:
		DirAccess.copy_absolute(src.path_join(f), dir.path_join(f))
	L._refresh_install()


func _run() -> void:
	root.size = Vector2i(960, 600)
	key = crypto.generate_rsa(2048)
	var pubpem := OS.get_cache_dir().path_join("lastlight_shots_pub.pem")
	key.save(pubpem, true)
	L = load("res://main.tscn").instantiate()
	L.set("dev", true)
	root.add_child(L)
	await _frames(5)
	L.test_public_key = FileAccess.get_file_as_string(pubpem)
	L.require_signature = true
	var game := real.path_join("game")
	var orig := real.path_join("orig")
	DirAccess.make_dir_recursive_absolute(orig)
	for f in ["LastLight.exe", "LastLight.pck"]:
		DirAccess.copy_absolute(game.path_join(f), orig.path_join(f))
	L.set_game_folder(game)
	var new_exe := real.path_join("new/LastLight-0.2.0-windows-x86_64/LastLight.exe")
	var new_pck := real.path_join("new/LastLight-0.2.0-windows-x86_64/LastLight.pck")
	var zip := real.path_join("pkg.zip")
	# 1. Ready to update; 2. downloading (slowly, to see it); cancel.
	await _offer(zip, "slow", new_exe, new_pck)
	await _shot("1_update_ready")
	L.start_update()
	await _until(func(): return L._progress.value > 3.0, 60.0)
	await _frames(40)
	await _shot("2_downloading")
	L._on_update_pressed()   # Cancel
	await _until(func(): return L.last_outcome != "", 10.0)
	await _frames(5)
	await _shot("3_cancelled")
	# 4. Checking, 5. installing, 6. done (the real-size package, fast).
	await _offer(zip, "files", new_exe, new_pck)
	L.last_outcome = ""
	L.start_update()
	await _until(func(): return L.updater.phase == "verify", 60.0)
	await _frames(2)
	await _shot("4_checking")
	await _until(func(): return L.updater.phase == "install" or L.last_outcome != "", 60.0)
	await _frames(1)
	await _shot("5_installing")
	await _until(func(): return L.last_outcome != "", 60.0)
	await _frames(5)
	await _shot("6_installed")
	# 7. A rejected download (wrong checksum).
	_restore_game(game, orig)
	await _offer(zip, "files", new_exe, new_pck, {"package_sha256": "0".repeat(64)})
	L.last_outcome = ""
	L.start_update()
	await _until(func(): return L.last_outcome != "", 60.0)
	await _frames(5)
	await _shot("7_rejected_checksum")
	L._message.hide()
	# 8. A failed install, rolled back.
	await _offer(zip, "files", new_exe, new_pck)
	L.updater.test_fail_after_swaps = 1
	L.last_outcome = ""
	L.start_update()
	await _until(func(): return L.last_outcome != "", 60.0)
	await _frames(5)
	await _shot("8_rolled_back")
	L._message.hide()
	L.updater.test_fail_after_swaps = -1
	# 9. The game running.
	var pid := OS.create_process("sleep", ["20"])
	L.game_pid = pid
	await _frames(5)
	L._update.disabled = false
	L._on_update_pressed()
	await _frames(5)
	await _shot("9_game_running")
	OS.kill(pid)
	DirAccess.remove_absolute(pubpem)
	quit(0)
