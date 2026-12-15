## Last Light launcher, step 2 (LAST_LIGHT_LAUNCHER_STEP2_REPORT.md): downloading,
## checking and installing updates, through the real launcher, against a local mock
## update server (tools/mock_update_server.py) and test packages
## (tools/make_test_packages.py). Never production.
##
## Signatures stay REQUIRED: every manifest here is signed with a throwaway key made
## for the run (never kept), given to the launcher in --dev mode only.
##   godot --headless --path last-light/launcher --script res://tools/update_test.gd -- --dir=<packages> --port=<port> --appdata=<fake %APPDATA%\LastLight>
## Prints UPDATE_TEST <name> PASS|FAIL <detail>, then UPDATE_TEST_DONE <passed>/<total>.
extends SceneTree

const Manifest = preload("res://scripts/manifest.gd")
const Updater = preload("res://scripts/updater.gd")
const GameInstall = preload("res://scripts/game_install.gd")

var passed := 0
var total := 0
var pk := ""       # the packages (served)
var port := 8871
var appdata := ""  # a stand-in for %APPDATA%\LastLight (saves, settings, account)
var game := ""     # the installed game folder
var L: Control
var key: CryptoKey
var crypto := Crypto.new()
var n := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			pk = a.trim_prefix("--dir=")
		elif a.begins_with("--port="):
			port = int(a.trim_prefix("--port="))
		elif a.begins_with("--appdata="):
			appdata = a.trim_prefix("--appdata=")
	create_timer(600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, info := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("UPDATE_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", info])


func _frames(k: int) -> void:
	for i in k:
		await process_frame


func _until(cond: Callable, secs: float) -> bool:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < secs * 1000.0:
		if cond.call():
			return true
		await process_frame
	return cond.call()


## Hashes of every file under `dir` (relative path -> sha256).
func _snapshot(dir: String) -> Dictionary:
	var out := {}
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for f in DirAccess.get_files_at(dir):
		out[f] = Manifest.file_sha256(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		var sub := _snapshot(dir.path_join(d))
		for k in sub:
			out[d.path_join(k)] = sub[k]
	return out


func _url(mode: String, file: String) -> String:
	return "http://127.0.0.1:%d/%s/%s" % [port, mode, file]


## Writes a signed manifest for `zip` (served as `mode`) and points the launcher at it.
func _offer(zip: String, mode := "files", version := "0.2.0", signed := true, over := {}) -> void:
	n += 1
	var m := {"schema": 1, "product": "last-light", "channel": "stable", "platform": "windows-x86_64",
		"version": version, "released": "2027-01-10", "min_launcher": "0.1.0", "notes": "Test release %d." % n,
		"package": {"url": _url(mode, zip), "size": _size(pk.path_join(zip)), "sha256": Manifest.file_sha256(pk.path_join(zip))},
		"files": [{"path": "LastLight.exe", "size": _size(pk.path_join("new_LastLight.exe")), "sha256": Manifest.file_sha256(pk.path_join("new_LastLight.exe"))},
			{"path": "LastLight.pck", "size": _size(pk.path_join("new_LastLight.pck")), "sha256": Manifest.file_sha256(pk.path_join("new_LastLight.pck"))}]}
	for k in over:
		if k == "package_sha256":
			m["package"]["sha256"] = over[k]
		elif k == "package_url":
			m["package"]["url"] = over[k]
		elif k == "exe_file":   # (the release lists this .exe: e.g. one claiming the wrong version)
			m["files"][0] = {"path": "LastLight.exe", "size": _size(pk.path_join(over[k])), "sha256": Manifest.file_sha256(pk.path_join(over[k]))}
		else:
			m[k] = over[k]
	var text := JSON.stringify(m)
	var name := "manifest_%d.json" % n
	var f := FileAccess.open(pk.path_join(name), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	if signed:
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(text.to_utf8_buffer())
		f = FileAccess.open(pk.path_join(name + ".sig"), FileAccess.WRITE)
		f.store_string(Marshalls.raw_to_base64(crypto.sign(HashingContext.HASH_SHA256, ctx.finish(), key)))
		f.close()
	L.manifest_url = _url("files", name)
	L.check_for_update()
	await _until(func(): return L.state != "checking", 15.0)
	await _frames(3)


func _rmrf(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_rmrf(dir.path_join(d))
	DirAccess.remove_absolute(dir)


func _size(p: String) -> int:
	var f := FileAccess.open(p, FileAccess.READ)
	return f.get_length() if f != null else -1


## Starts the update and waits for its end. Returns [start result, outcome].
func _update() -> Array:
	L.last_outcome = ""
	var why: String = L.start_update()
	if why != "":
		return [why, ""]
	await _until(func(): return L.last_outcome != "", 60.0)
	await _frames(2)
	return ["", L.last_outcome]


func _install_fresh_old() -> void:
	for f in ["LastLight.exe", "LastLight.pck"]:
		DirAccess.copy_absolute(pk.path_join("installed").path_join(f), game.path_join(f))
	L._refresh_install()


func _game_hashes() -> Array:
	return [Manifest.file_sha256(game.path_join("LastLight.exe")), Manifest.file_sha256(game.path_join("LastLight.pck"))]


func _recorded_version() -> String:
	var cfg := ConfigFile.new()
	cfg.load("user://launcher.cfg")
	return str(cfg.get_value("game", "installed_version", ""))


func _run() -> void:
	key = crypto.generate_rsa(2048)
	var pub := OS.get_cache_dir().path_join("lastlight_update_test_pub.pem")
	key.save(pub, true)
	# The game folder (with a player's own file beside the game) and stand-in player data.
	game = pk.path_join("game")
	DirAccess.make_dir_recursive_absolute(game.path_join("screenshots"))
	FileAccess.open(game.path_join("my notes.txt"), FileAccess.WRITE).store_string("keep me")
	FileAccess.open(game.path_join("screenshots/shot1.png"), FileAccess.WRITE).store_string("png")
	DirAccess.make_dir_recursive_absolute(appdata)
	var player_files := {"save.json": "{\"day\": 42}", "settings.cfg": "[display]\nfullscreen=true\n", "profile.cfg": "[account]\ntoken=\"secret-test-token\"\n"}
	for f in player_files:
		FileAccess.open(appdata.path_join(f), FileAccess.WRITE).store_string(player_files[f])
	var appdata_before := _snapshot(appdata)
	var real_userdata := OS.get_data_dir().path_join("godot/app_userdata/Islander")   # (this machine's real Last Light data, if any)
	var real_before := _snapshot(real_userdata)
	var cfg := ConfigFile.new()
	cfg.load("user://launcher.cfg")
	cfg.set_value("game", "installed_version", "0.1.0")
	cfg.save("user://launcher.cfg")
	_rmrf(ProjectSettings.globalize_path("user://updates"))

	L = load("res://main.tscn").instantiate()
	L.set("dev", true)
	root.add_child(L)
	await _frames(5)
	L.test_public_key = FileAccess.get_file_as_string(pub)
	L.require_signature = true
	_install_fresh_old()
	L.set_game_folder(game)
	var old := _game_hashes()

	# ---- Refusals before anything is downloaded ----
	await _offer("good.zip", "files", "0.2.0", false)
	_check(L.state == "signature_failed" and L.start_update() == "no_update", "unsigned_manifest_not_installable", L.detail)
	L.require_signature = false   # (showing an unsigned update is allowed; installing it is not)
	await _offer("good.zip", "files", "0.2.0", false)
	_check(L.state == "update_available" and not L.signature_verified and L.start_update() == "unsigned" and _game_hashes() == old,
		"unsigned_update_shown_but_never_installed", L._message.dialog_text)
	L._message.hide()
	L.require_signature = true
	await _offer("good.zip", "files", "0.2.0", true, {"package_url": "https://evil.example/LastLight.zip"})
	_check(L.state == "invalid_manifest", "unapproved_host_refused", L.detail)

	# ---- 1-3, 10: download, check, install ----
	await _offer("good.zip")
	_check(L.state == "update_available" and L.signature_verified, "signed_update_offered", "%s, signature verified %s" % [L.state, L.signature_verified])
	var seen_progress := [false]
	var sample := [""]
	var on_prog := func(p: String, done: int, total: int, _speed: float) -> void:
		if p == "download" and done > 0:
			seen_progress[0] = true
			sample[0] = L._progress_label.text
	L.updater.progress.connect(on_prog)
	var second := ""
	L.last_outcome = ""
	var first: String = L.start_update()
	second = L.start_update()   # (14: a second update while one runs)
	await _until(func(): return L.last_outcome != "", 60.0)
	await _frames(2)
	L.updater.progress.disconnect(on_prog)
	var now := _game_hashes()
	_check(first == "" and second == "busy", "no_two_updates_at_once", "first '%s', second '%s'" % [first, second])
	_check(L.last_outcome == "installed" and now[0] == Manifest.file_sha256(pk.path_join("new_LastLight.exe")) and now[1] == Manifest.file_sha256(pk.path_join("new_LastLight.pck")),
		"download_verify_install_success", "outcome %s; installed files match the release" % L.last_outcome)
	_check(seen_progress[0] and sample[0].contains("MB") and sample[0].contains("%"), "download_progress_shown", "e.g. '%s'" % sample[0])
	_check(L.installed == "0.2.0" and _recorded_version() == "0.2.0" and L.state == "up_to_date" and not L._play.disabled,
		"version_recorded_after_success_play_ready", "installed %s, recorded %s, state %s, Play enabled %s" % [L.installed, _recorded_version(), L.state, not L._play.disabled])
	var backups := DirAccess.get_directories_at(ProjectSettings.globalize_path("user://updates/backup"))
	var bdir := ProjectSettings.globalize_path("user://updates/backup").path_join(backups[0]) if backups.size() == 1 else ""
	_check(backups.size() == 1 and Manifest.file_sha256(bdir.path_join("LastLight.exe")) == old[0] and Manifest.file_sha256(bdir.path_join("LastLight.pck")) == old[1]
		and not bdir.begins_with(game), "backup_kept_outside_game_folder", "%s" % bdir)
	var leftovers := DirAccess.get_files_at(game)
	_check(not leftovers.has("LastLight.exe.update") and not leftovers.has("LastLight.pck.update") and DirAccess.get_files_at(ProjectSettings.globalize_path("user://updates/download")).is_empty(),
		"no_temporary_files_left", "game folder: %s" % [leftovers])
	# 14: again, now up to date: nothing to do.
	await _offer("good.zip")
	_check(L.state == "up_to_date" and L.start_update() == "no_update", "repeat_when_up_to_date_does_nothing", L.state)

	# The root-level ZIP layout works too.
	_install_fresh_old()
	await _offer("good_root.zip")
	var r := await _update()
	_check(r[1] == "installed", "zip_with_files_at_top_level_installs", str(r))

	# ---- 3, 5-9: bad packages are rejected, nothing changes ----
	var bad := [["bad hash", "good.zip", {"package_sha256": "0".repeat(64)}, "bad_hash"],
		["invalid ZIP", "invalid.zip", {}, "bad_zip"],
		["unexpected file (evil.dll)", "bad_extra.zip", {}, "bad_contents"],
		["unexpected script (install.bat)", "bad_script.zip", {}, "bad_contents"],
		["path traversal (../)", "bad_traversal.zip", {}, "bad_contents"],
		["absolute path", "bad_absolute.zip", {}, "bad_contents"],
		["backslash path", "bad_backslash.zip", {}, "bad_contents"],
		["drive letter path", "bad_drive.zip", {}, "bad_contents"],
		["missing LastLight.exe", "bad_noexe.zip", {}, "bad_contents"],
		["missing LastLight.pck", "bad_nopck.zip", {}, "bad_contents"],
		["exe of the wrong version", "bad_version.zip", {"exe_file": "wrong_LastLight.exe"}, "bad_contents"],
		["tampered file inside", "bad_content.zip", {}, "bad_hash"]]
	for b in bad:
		_install_fresh_old()
		var before := _game_hashes()
		await _offer(b[1], "files", "0.2.0", true, b[2])
		r = await _update()
		var untouched := _game_hashes() == before and _recorded_version() == "0.2.0"
		var no_staging := not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("user://updates/staging/0.2.0"))
		_check(r[1] == b[3] and untouched and no_staging, "rejected_" + str(b[0]).replace(" ", "_"), "outcome %s (wanted %s); game untouched %s; message: %s" % [r[1], b[3], untouched, L._progress_label.text])

	# ---- 4, 15: interrupted, offline, redirect; retry ----
	_install_fresh_old()
	await _offer("good.zip", "flaky")
	r = await _update()
	var first_try: String = r[1]
	var msg1: String = L._progress_label.text
	var retry_label: String = L._update.text
	r = await _update()
	_check(first_try in ["download_failed", "incomplete"] and retry_label == "Retry update" and r[1] == "installed", "interrupted_download_then_retry",
		"first: %s (%s); button '%s'; retry: %s" % [first_try, msg1, retry_label, r[1]])
	_install_fresh_old()
	await _offer("good.zip", "cut")
	r = await _update()
	_check(r[1] in ["download_failed", "incomplete"] and _game_hashes() == old, "always_cut_download_rejected", "%s: %s" % [r[1], L._progress_label.text])
	await _offer("good.zip", "files", "0.2.0", true, {"package_url": "http://127.0.0.1:8899/files/good.zip"})
	r = await _update()
	_check(r[1] == "download_failed" and L._progress_label.text.contains("can't connect") and _game_hashes() == old, "offline_server", L._progress_label.text)
	await _offer("good.zip", "redirect")
	r = await _update()
	_check(r[1] == "download_failed" and _game_hashes() == old, "redirect_refused", L._progress_label.text)

	# ---- Cancel ----
	await _offer("good.zip", "slow")
	L.last_outcome = ""
	L.start_update()
	await _until(func(): return L.updater.get("_http").get_downloaded_bytes() > 200000, 20.0)
	var cancel_text: String = L._update.text
	L._on_update_pressed()   # (the button: "Cancel" while downloading)
	await _until(func(): return L.last_outcome != "", 10.0)
	_check(cancel_text == "Cancel" and L.last_outcome == "cancelled" and _game_hashes() == old and DirAccess.get_files_at(ProjectSettings.globalize_path("user://updates/download")).is_empty(),
		"cancel_download", "button '%s'; %s" % [cancel_text, L._progress_label.text])

	# ---- 12: the game running ----
	var pid := OS.create_process("sleep", ["30"])
	L.game_pid = pid
	await _offer("good.zip")
	r = await _update()
	_check(r[0] == "game_running" and _game_hashes() == old, "refused_while_game_running", "start: %s" % r[0])
	OS.kill(pid)
	L.game_pid = -1
	await _frames(3)
	# ... and if it starts while the download is being checked: refused before installing.
	await _offer("good.zip", "slow")
	L.last_outcome = ""
	L.start_update()
	pid = OS.create_process("sleep", ["30"])
	L.game_pid = pid
	await _until(func(): return L.last_outcome != "", 60.0)
	_check(L.last_outcome == "game_running" and _game_hashes() == old, "refused_when_game_started_during_download", L._progress_label.text)
	OS.kill(pid)
	L.game_pid = -1
	await _frames(3)

	# ---- 11: installation fails part-way: the previous version comes back ----
	L.updater.test_fail_after_swaps = 1
	await _offer("good.zip")
	var ver_before := _recorded_version()
	r = await _update()
	L.updater.test_fail_after_swaps = -1
	_check(r[1] == "rolled_back" and _game_hashes() == old and L.installed == "0.1.0" and _recorded_version() == ver_before
		and L._message.dialog_text.contains("previous version 0.1.0 was restored"), "failed_install_rolled_back",
		"outcome %s; files are the old ones %s; recorded %s; message: %s" % [r[1], _game_hashes() == old, _recorded_version(), L._message.dialog_text])
	_check(L.state == "update_available" and L._update.text == "Retry update", "retry_offered_after_failure", L._update.text)
	r = await _update()
	_check(r[1] == "installed" and L.installed == "0.2.0", "retry_after_rollback_installs", str(r))

	# ---- 13: player data ----
	var kept := ["my notes.txt", "screenshots/shot1.png"].all(func(p): return FileAccess.file_exists(game.path_join(p)))
	_check(_snapshot(appdata) == appdata_before and _snapshot(real_userdata) == real_before and kept, "player_data_untouched",
		"%d files in the stand-in %%APPDATA%%\\LastLight unchanged; this machine's real game data (%d files) unchanged; the player's own files in the game folder kept: %s" % [appdata_before.size(), real_before.size(), kept])
	print("UPDATE_TEST_DONE %d/%d" % [passed, total])
	DirAccess.remove_absolute(pub)
	quit(0 if passed == total else 1)
