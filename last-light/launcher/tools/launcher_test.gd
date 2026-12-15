## Last Light launcher (LAST_LIGHT_LAUNCHER_STEP1_REPORT.md): tests, through the
## real launcher scene. A local web server (tools/run_launcher_test.sh starts one on
## 127.0.0.1:8870) serves the test manifests; the launcher runs with --dev so it may
## use plain http to this computer only.
##   godot --path last-light/launcher --script res://tools/launcher_test.gd -- --dir=<test dir> --exe=<a real LastLight.exe>
## <test dir> is where the server's files are (the test writes them).
## Prints LAUNCHER_TEST <name> PASS|FAIL <detail>, then LAUNCHER_TEST_DONE <passed>/<total>.
extends SceneTree

const VersionUtil = preload("res://scripts/version_util.gd")
const Manifest = preload("res://scripts/manifest.gd")
const GameInstall = preload("res://scripts/game_install.gd")
const BASE := "http://127.0.0.1:8870"
const HOST := "downloads.example.test"

var passed := 0
var total := 0
var dir := ""
var real_exe := ""
var L: Control


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a.begins_with("--exe="):
			real_exe = a.trim_prefix("--exe=")
	create_timer(300.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, info := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("LAUNCHER_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", info])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _until(cond: Callable, secs: float) -> bool:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < secs * 1000.0:
		if cond.call():
			return true
		await process_frame
	return cond.call()


func _manifest(over: Dictionary = {}) -> Dictionary:
	var m := {"schema": 1, "product": "last-light", "channel": "stable", "platform": "windows-x86_64",
		"version": "0.2.0", "released": "2027-01-10", "min_launcher": "0.1.0",
		"notes": "New: the harbour market.\nFixed: wolves no longer walk through walls.\n[b]not bold[/b]",
		"package": {"url": "https://%s/last-light/windows/stable/0.2.0/LastLight-0.2.0-windows-x86_64.zip" % HOST,
			"size": 42928888, "sha256": "47bef4e181aa5ec9f2149e439a9cf5db86daa3ff4059bddbbb6f640e86d4d625"},
		"files": [{"path": "LastLight.exe", "size": 97520128, "sha256": "8645a33228632383d11b09356a19437946779ad60ad866b3b72c25d5643bbac7"},
			{"path": "LastLight.pck", "size": 11909744, "sha256": "b93082d9bf2d9a3be50b202e01beb54db743a61842ef565518bdb61e395d182d"}]}
	for k in over:
		m[k] = over[k]
	return m


func _serve(name: String, content: String) -> String:
	var f := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
	f.store_string(content)
	f.close()
	return "%s/%s" % [BASE, name]


## Points the launcher at `url` and waits for the outcome.
func _check_url(url: String) -> String:
	L.manifest_url = url
	L.check_for_update()
	await _until(func(): return L.state != "checking", 15.0)
	await _frames(2)
	return L.state


func _run() -> void:
	# ---- Versions and manifests, on their own ----
	_check(VersionUtil.compare("0.1.0", "0.2.0") == -1 and VersionUtil.compare("0.10.0", "0.9.9") == 1 and VersionUtil.compare("1.2.3", "1.2.3") == 0
		and not VersionUtil.is_valid("1.0") and not VersionUtil.is_valid("1.0.0.0") and not VersionUtil.is_valid("01.0.0") and not VersionUtil.is_valid("1.0.-1")
		and not VersionUtil.is_valid("1.0.0-beta") and not VersionUtil.is_valid(100), "version_format_and_compare")
	var hosts := PackedStringArray([HOST])
	var bad_cases := {
		"not_json": "{not json",
		"schema": JSON.stringify(_manifest({"schema": 2})),
		"version": JSON.stringify(_manifest({"version": "0.2"})),
		"notes": JSON.stringify(_manifest({"notes": "x".repeat(4001)})),
		"package_url_not_https": JSON.stringify(_manifest({"package": {"url": "http://%s/a.zip" % HOST, "size": 5, "sha256": "a".repeat(64)}})),
		"package_url_host_not_allowed": JSON.stringify(_manifest({"package": {"url": "https://evil.example/a.zip", "size": 5, "sha256": "a".repeat(64)}})),
		"package_sha256": JSON.stringify(_manifest({"package": {"url": "https://%s/a.zip" % HOST, "size": 5, "sha256": "xyz"}})),
		"package_size": JSON.stringify(_manifest({"package": {"url": "https://%s/a.zip" % HOST, "size": -5, "sha256": "a".repeat(64)}})),
		"file_path": JSON.stringify(_manifest({"files": [{"path": "../evil.exe", "size": 1, "sha256": "a".repeat(64)}, {"path": "LastLight.pck", "size": 1, "sha256": "a".repeat(64)}]})),
		"files": JSON.stringify(_manifest({"files": [{"path": "LastLight.exe", "size": 1, "sha256": "a".repeat(64)}]})),
		"product": JSON.stringify(_manifest({"product": "other-game"})),
	}
	var wrong := []
	for want in bad_cases:
		var r := Manifest.parse(bad_cases[want], hosts)
		if r["ok"] or str(r["error"]) != want:
			wrong.append("%s -> %s" % [want, r.get("error", "accepted")])
	var good := Manifest.parse(JSON.stringify(_manifest({"run": "cmd.exe /c del *", "post_install": "evil.bat"})), hosts)
	_check(wrong.is_empty() and good["ok"] and not good["manifest"].has("run") and not good["manifest"].has("post_install"),
		"invalid_manifests_refused_unknown_fields_dropped", "%d bad cases; wrong: %s" % [bad_cases.size(), wrong])

	# ---- The launcher itself ----
	var game := dir.path_join("game")
	DirAccess.make_dir_recursive_absolute(game)
	DirAccess.copy_absolute(real_exe, game.path_join("LastLight.exe"))
	FileAccess.open(game.path_join("LastLight.pck"), FileAccess.WRITE).store_string("pck")
	L = load("res://main.tscn").instantiate()
	L.set("dev", true)
	root.add_child(L)
	await _frames(5)
	L.allowed_hosts = hosts
	L.set_game_folder(game)
	_check(L.get_node_or_null(".") != null and L._play != null and L.state == "not_configured", "startup_not_configured",
		"state %s: %s" % [L.state, L.detail])
	_check(L.installed == "0.1.0" and L._installed_label.text == "0.1.0", "installed_version_from_exe", "read %s from %s" % [L.installed, game.path_join("LastLight.exe")])

	var st := await _check_url(_serve("m_new.json", JSON.stringify(_manifest())))
	_check(st == "update_available" and not L._update.disabled and L._update.text == "Update to 0.2.0" and L._latest_label.text == "0.2.0"
		and L._notes.text.contains("harbour market") and L._notes.text.contains("[b]not bold[/b]"),
		"update_available", "%s; button '%s'; notes shown as plain text" % [st, L._update.text])
	st = await _check_url(_serve("m_same.json", JSON.stringify(_manifest({"version": "0.1.0"}))))
	_check(st == "up_to_date" and L._update.disabled, "no_update_available", st)
	st = await _check_url(_serve("m_old_launcher.json", JSON.stringify(_manifest({"min_launcher": "9.0.0"}))))
	_check(st == "launcher_too_old", "needs_newer_launcher", L.detail)
	st = await _check_url(_serve("m_bad.json", JSON.stringify(_manifest({"files": [{"path": "C:/Windows/evil.exe", "size": 1, "sha256": "a".repeat(64)}, {"path": "LastLight.pck", "size": 1, "sha256": "a".repeat(64)}]}))))
	_check(st == "invalid_manifest" and L.latest.is_empty() and L._update.disabled, "invalid_manifest_handled", L.detail)
	st = await _check_url(_serve("m_garbage.json", "<html>not a manifest</html>"))
	_check(st == "invalid_manifest", "garbage_manifest_handled", L.detail)
	st = await _check_url("%s/missing.json" % BASE)
	_check(st == "server_unavailable", "manifest_404_handled", L.detail)
	st = await _check_url("http://127.0.0.1:8879/manifest.json")
	_check(st == "server_unavailable", "offline_server_handled", L.detail)
	L.dev = false
	st = await _check_url("http://downloads.example.test/manifest.json")
	_check(st == "invalid_manifest" and L.detail.contains("HTTPS"), "plain_http_refused", L.detail)
	L.dev = true

	# ---- Signed manifests (a throwaway key made for this test only) ----
	var crypto := Crypto.new()
	var key := crypto.generate_rsa(2048)
	var pub := dir.path_join("test_public.pem")
	key.save(pub, true)
	var text := JSON.stringify(_manifest())
	var url := _serve("m_signed.json", text)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	_serve("m_signed.json.sig", Marshalls.raw_to_base64(crypto.sign(HashingContext.HASH_SHA256, ctx.finish(), key)))
	var ok_sig := Manifest.signature_ok(text.to_utf8_buffer(), FileAccess.get_file_as_string(dir.path_join("m_signed.json.sig")), FileAccess.get_file_as_string(pub))
	var tampered := Manifest.signature_ok(text.replace("0.2.0", "0.3.0").to_utf8_buffer(), FileAccess.get_file_as_string(dir.path_join("m_signed.json.sig")), FileAccess.get_file_as_string(pub))
	_check(ok_sig and not tampered, "signature_verifies_and_detects_tampering")
	# (in the launcher: --public-key is read from the command line, so check the flow by hand)
	L.require_signature = true
	_serve("m_unsigned.json", JSON.stringify(_manifest()))
	st = await _check_url("%s/m_unsigned.json" % BASE)
	_check(st == "signature_failed" and L.latest.is_empty(), "unsigned_manifest_refused_when_required", L.detail)
	L.require_signature = false

	# ---- Play ----
	var empty := dir.path_join("empty")
	DirAccess.make_dir_recursive_absolute(empty)
	L.set_game_folder(empty)
	L.play()
	await _frames(2)
	_check(L.game_pid == -1 and L._message.visible and L._message.dialog_text.contains("LastLight.exe wasn't found") and L._installed_label.text == "not found",
		"missing_exe_error", L._message.dialog_text.replace("\n", " "))
	L._message.hide()
	var fake := dir.path_join("fake_game")
	DirAccess.make_dir_recursive_absolute(fake)
	var marker := dir.path_join("started.txt")
	var sh := FileAccess.open(fake.path_join("LastLight.exe"), FileAccess.WRITE)
	sh.store_string("#!/bin/sh\necho started >> '%s'\nsleep 4\n" % marker)
	sh.close()
	OS.execute("chmod", ["+x", fake.path_join("LastLight.exe")])
	FileAccess.open(fake.path_join("LastLight.pck"), FileAccess.WRITE).store_string("pck")
	L.set_game_folder(fake)
	L.play()
	var pid: int = L.game_pid
	L.play()   # (a second click straight away)
	await _frames(10)
	L._play_cooldown = 0.0
	L.play()   # (and another while it runs)
	await _frames(5)
	var running_text: String = L._play.text
	var disabled: bool = L._play.disabled
	await _until(func(): return L.game_pid == -1, 15.0)
	await _frames(3)
	var starts := FileAccess.get_file_as_string(marker).split("\n", false).size() if FileAccess.file_exists(marker) else 0
	_check(pid > 0 and starts == 1 and running_text == "Playing..." and disabled, "play_starts_once",
		"pid %d; started %d time(s); while running: '%s', disabled %s" % [pid, starts, running_text, disabled])
	_check(L.game_pid == -1 and not L._play.disabled and L._play.text == "Play", "play_again_after_exit", "button '%s'" % L._play.text)
	print("LAUNCHER_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)
