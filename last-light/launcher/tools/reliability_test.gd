## Last Light launcher, step 2 reliability (LAST_LIGHT_LAUNCHER_STEP2_REPORT.md):
## interrupted installs and recovery, disk space, file locks, streaming ZIP checks.
## Linux, with stand-in game files (tools/make_test_packages.py). "Simulated Windows"
## tests make file operations fail the way a locked file does on Windows; they are
## NOT tests on Windows.
##   godot --headless --path last-light/launcher --script res://tools/reliability_test.gd -- --dir=<packages> --work=<dir>
## Prints REL_TEST <name> PASS|FAIL <detail>, then REL_TEST_DONE <passed>/<total>.
extends SceneTree

const Updater = preload("res://scripts/updater.gd")
const Manifest = preload("res://scripts/manifest.gd")
const GameInstall = preload("res://scripts/game_install.gd")

var passed := 0
var total := 0
var pk := ""
var work := ""
var appdata := ""
var m: Dictionary = {}
var old: Dictionary = {}
var new: Dictionary = {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			pk = a.trim_prefix("--dir=")
		elif a.begins_with("--work="):
			work = a.trim_prefix("--work=")
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, info := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("REL_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", info])


func _hashes(dir: String) -> Dictionary:
	var h := {}
	for name in Updater.GAME_FILES:
		h[name] = Manifest.file_sha256(dir.path_join(name))
	return h


func _fresh(tag: String) -> Dictionary:
	# A game folder with the old version, staging with the new, and where the backup
	# and journal go.
	var d := work.path_join(tag)
	for sub in ["game", "staging", "backup"]:
		DirAccess.make_dir_recursive_absolute(d.path_join(sub))
	for name in Updater.GAME_FILES:
		DirAccess.copy_absolute(pk.path_join("installed").path_join(name), d.path_join("game").path_join(name))
		DirAccess.copy_absolute(pk.path_join("new_" + name), d.path_join("staging").path_join(name))
	FileAccess.open(d.path_join("game/my notes.txt"), FileAccess.WRITE).store_string("keep")
	return {"game": d.path_join("game"), "staging": d.path_join("staging"), "backup": d.path_join("backup"), "journal": d.path_join("journal.json")}


func _snapshot(dir: String) -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at(dir):
		out[f] = Manifest.file_sha256(dir.path_join(f))
	return out


## Runs crash_install.gd in its own process, waits until it pauses after `after`
## swaps, then kills it (SIGKILL).
func _crash(p: Dictionary, after: int) -> bool:
	var log := work.path_join("crash_%d.log" % Time.get_ticks_usec())
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tools/crash_install.gd", "--",
		"--game=" + p["game"], "--staging=" + p["staging"], "--backup=" + p["backup"], "--journal=" + p["journal"],
		"--version=0.2.0", "--pause-after=%d" % after]
	var sh := "exec '%s' %s > '%s' 2>&1" % [OS.get_executable_path(), " ".join(args.map(func(s): return "'" + s + "'")), log]
	var pid := OS.create_process("/bin/sh", ["-c", sh])
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < 60000:
		if FileAccess.get_file_as_string(log).contains("UPDATER PAUSED"):
			OS.kill(pid)   # SIGKILL on Linux: no clean-up runs
			OS.delay_msec(300)
			return true
		OS.delay_msec(100)
	OS.kill(pid)
	return false


func _run() -> void:
	var player := work.path_join("appdata/LastLight")
	DirAccess.make_dir_recursive_absolute(player)
	FileAccess.open(player.path_join("save.json"), FileAccess.WRITE).store_string("{\"day\": 42}")
	FileAccess.open(player.path_join("profile.cfg"), FileAccess.WRITE).store_string("[account]\ntoken=\"t\"\n")
	var player_before := _snapshot(player)
	old = _hashes(pk.path_join("installed"))
	for name in Updater.GAME_FILES:
		new[name] = Manifest.file_sha256(pk.path_join("new_" + name))
	var files := []
	for name in ["LastLight.exe", "LastLight.pck"]:
		files.append({"path": name, "size": FileAccess.open(pk.path_join("new_" + name), FileAccess.READ).get_length(), "sha256": new[name]})
	m = {"version": "0.2.0", "files": files, "package": {"size": 0, "sha256": ""}}
	Updater.retry_first_ms = 20   # (keeps persistent-failure tests quick; same number of tries)

	# ---- 1. Interrupted installs, killed for real (SIGKILL) ----
	for c in [[1, "restored", old, "after 1 of 2 files was swapped"], [2, "completed", new, "after both files were swapped, before the end"], [0, "untouched", old, "before any file was swapped"]]:
		var p := _fresh("crash_%d" % c[0])
		var killed := _crash(p, c[0])
		var j_after_kill := FileAccess.file_exists(p["journal"])
		var mid := _hashes(p["game"])
		var r := Updater.recover(p["journal"])
		var now := _hashes(p["game"])
		var temps: Array = Array(DirAccess.get_files_at(p["game"])).filter(func(f): return f.ends_with(".update") or f.ends_with(".restore"))
		_check(killed and j_after_kill and r["action"] == c[1] and now == c[2] and not FileAccess.file_exists(p["journal"]) and temps.is_empty() and FileAccess.file_exists(p["game"].path_join("my notes.txt")),
			"killed_%s" % str(c[3]).replace(" ", "_"), "killed %s; journal left %s; game was %s; recovery: %s -> %s version; temporary files left %s" % [killed, j_after_kill,
				"mixed" if mid != old and mid != new else ("old" if mid == old else "new"), r["action"], "old" if now == old else ("new" if now == new else "MIXED"), temps])

	# A crash plus a damaged backup: nothing more is touched, the journal is kept.
	var p2 := _fresh("crash_badbackup")
	_crash(p2, 1)
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(p2["journal"]))
	FileAccess.open(str(j["backup"]).path_join("LastLight.exe"), FileAccess.WRITE).store_string("damaged")
	var before := _hashes(p2["game"])
	var r2 := Updater.recover(p2["journal"])
	_check(r2["action"] == "failed" and _hashes(p2["game"]) == before and FileAccess.file_exists(p2["journal"]) and str(r2["message"]).contains(str(j["backup"])),
		"damaged_backup_touches_nothing", "recovery: %s; game files unchanged %s; journal kept %s" % [r2["action"], _hashes(p2["game"]) == before, FileAccess.file_exists(p2["journal"])])
	# An unreadable journal: nothing changed.
	var p3 := _fresh("badjournal")
	FileAccess.open(p3["journal"], FileAccess.WRITE).store_string("{not json")
	var r3 := Updater.recover(p3["journal"])
	_check(r3["action"] == "failed" and _hashes(p3["game"]) == old, "unreadable_journal_touches_nothing", str(r3["message"]))
	# No journal: nothing to do.
	_check(Updater.recover(work.path_join("none.json"))["action"] == "none", "no_journal_no_action")

	# ---- 2. The launcher at start-up, after a crash; and refusing updates until then ----
	var p4 := _fresh("launcher_start")
	_crash(p4, 1)
	var real_journal := Updater.journal_path()
	DirAccess.make_dir_recursive_absolute(real_journal.get_base_dir())
	DirAccess.copy_absolute(p4["journal"], real_journal)
	DirAccess.remove_absolute(p4["journal"])
	var u: Node = Updater.new()
	root.add_child(u)
	var refused: String = u.start({"package": {"url": "https://x.test/a.zip", "size": 1, "sha256": "a".repeat(64)}, "files": files, "version": "0.2.0"}, p4["game"], true, PackedStringArray(["x.test"]))
	u.queue_free()
	var cfg := ConfigFile.new()
	cfg.load("user://launcher.cfg")
	cfg.set_value("game", "folder", p4["game"])
	cfg.save("user://launcher.cfg")
	var L: Control = load("res://main.tscn").instantiate()
	root.add_child(L)
	for i in 5:
		await process_frame
	_check(refused == "recovery_pending" and L.recovery.get("action") == "restored" and _hashes(p4["game"]) == old and L.installed == "0.1.0"
		and L._message.visible and L._message.dialog_text.contains("restored") and not FileAccess.file_exists(real_journal),
		"launcher_start_recovers", "update refused first: %s; at start: %s; message: %s" % [refused, L.recovery.get("action"), L._message.dialog_text.replace("\n", " ")])
	L.queue_free()
	for i in 3:
		await process_frame

	# ---- 3. Disk space (simulated free space) ----
	var free_now := Updater.space_left(work)
	_check(free_now > 0, "free_space_read", "%d MB free here" % (free_now / 1048576))
	var p5 := _fresh("space")
	var mm := m.duplicate(true)
	mm["package"] = {"size": 50 * 1048576, "sha256": "a".repeat(64)}
	Updater.test_space_fn = func(_d): return 40 * 1048576
	var msg := Updater.static_space_check(p5["game"], work.path_join("data"), mm, true, true, true)
	Updater.test_space_fn = func(_d): return 10 * 1073741824
	var ok_msg := Updater.static_space_check(p5["game"], work.path_join("data"), mm, true, true, true)
	Updater.test_space_fn = func(d): return 10 * 1073741824 if str(d).begins_with(work.path_join("data")) else 20 * 1048576
	var game_msg := Updater.static_space_check(p5["game"], work.path_join("data"), mm, true, true, true)
	Updater.test_space_fn = Callable()
	_check(msg.contains("Not enough free disk space") and msg.contains("MB") and ok_msg == "" and game_msg.contains("game folder"), "disk_space_checks",
		"'%s' | enough: '%s' | game disk: '%s'" % [msg, ok_msg, game_msg])

	# ---- 4. File locks (SIMULATED Windows behaviour, on Linux) ----
	# a) LastLight.exe held for a moment (3 failed removes), then free: installs.
	var p6 := _fresh("lock_brief")
	var fails := [0]
	Updater.test_fault_fn = func(op: String, path: String) -> bool:
		if op == "remove" and path.ends_with("game/LastLight.exe") and fails[0] < 3:
			fails[0] += 1
			return true
		return false
	var r6 := Updater.install_files(p6["game"], p6["staging"], p6["backup"], m, -1, p6["journal"])
	Updater.test_fault_fn = Callable()
	_check(r6["ok"] and _hashes(p6["game"]) == new and fails[0] == 3 and not FileAccess.file_exists(p6["journal"]), "simulated_brief_lock_retried", "failed removes %d, then installed %s" % [fails[0], r6["ok"]])
	# b) LastLight.exe held the whole time (e.g. still running): rolled back, game works.
	var p7 := _fresh("lock_held")
	Updater.test_fault_fn = func(op: String, path: String) -> bool: return op == "remove" and path.ends_with("game/LastLight.exe")
	var r7 := Updater.install_files(p7["game"], p7["staging"], p7["backup"], m, -1, p7["journal"])
	Updater.test_fault_fn = Callable()
	_check(not r7["ok"] and r7["outcome"] == "rolled_back" and _hashes(p7["game"]) == old and not FileAccess.file_exists(p7["journal"]), "simulated_held_lock_rolls_back", str(r7.get("message", "")))
	# c) a real (not simulated) failure writing into the game folder: a folder already
	#    sits where LastLight.exe.update must be written, so the copy fails for real.
	#    (A read-only folder can't be used: the tests run as root, which ignores it.)
	var p8 := _fresh("blocked")
	DirAccess.make_dir_recursive_absolute(p8["game"].path_join("LastLight.exe.update"))
	var r8 := Updater.install_files(p8["game"], p8["staging"], p8["backup"], m, -1, p8["journal"])
	_check(not r8["ok"] and _hashes(p8["game"]) == old and not FileAccess.file_exists(p8["journal"]), "real_write_failure_nothing_changed", "%s: %s" % [r8.get("outcome"), r8.get("message")])
	# d) a lock that also blocks the rollback: LastLight.exe is held the whole time,
	#    and LastLight.pck becomes held once it has been swapped in. The rollback can't
	#    finish, so the journal stays; at the next start (locks gone), recovery restores.
	var p9 := _fresh("lock_rollback")
	var pck_swapped := [false]
	Updater.test_fault_fn = func(op: String, path: String) -> bool:
		if path.ends_with("game/LastLight.exe") and op in ["remove", "rename"]:
			return true
		if path.ends_with("game/LastLight.pck") and op in ["remove", "rename"]:
			if pck_swapped[0]:
				return true
			if op == "rename":
				pck_swapped[0] = true
		return false
	var r9 := Updater.install_files(p9["game"], p9["staging"], p9["backup"], m, -1, p9["journal"])
	Updater.test_fault_fn = Callable()
	var mid9 := _hashes(p9["game"])
	var kept9 := FileAccess.file_exists(p9["journal"])
	var rec9 := Updater.recover(p9["journal"])
	_check(r9.get("outcome") == "rollback_failed" and mid9 != old and kept9 and rec9["action"] == "restored" and _hashes(p9["game"]) == old and not FileAccess.file_exists(p9["journal"]),
		"simulated_lock_blocks_rollback_then_recovered", "install: %s (game left mixed %s, journal kept %s); next start: %s; old version back %s" % [r9.get("outcome"), mid9 != old, kept9, rec9["action"], _hashes(p9["game"]) == old])

	# ---- 5. Streaming ZIP: the security checks are kept, and more ----
	var crafted := [["ZIP bomb (200 MB of zeros)", "bad_bomb.zip", "bad_contents"], ["local header disagrees", "bad_local_name.zip", "bad_contents"],
		["encrypted entry", "bad_encrypted.zip", "bad_contents"], ["unsupported compression", "bad_method.zip", "bad_zip"], ["ZIP64 marker", "bad_zip64.zip", "bad_zip"],
		["wrong CRC-32 on a deflated file", "bad_crc.zip", "bad_zip"], ["deflated good package", "good_deflated.zip", ""]]
	for c in crafted:
		var zp := pk.path_join(c[1])
		var mz := m.duplicate(true)
		mz["package"] = {"size": FileAccess.open(zp, FileAccess.READ).get_length(), "sha256": Manifest.file_sha256(zp)}
		var st := work.path_join("stage_" + str(c[1]).get_basename())
		var t := Time.get_ticks_msec()
		var r := Updater.prepare_package(zp, mz, st)
		var outcome: String = "" if r["ok"] else str(r["outcome"])
		_check(outcome == c[2] and (c[2] == "" or not FileAccess.file_exists(st.path_join("LastLight.pck")) or Manifest.file_sha256(st.path_join("LastLight.pck")) != Manifest.file_sha256(pk.path_join("bad_bomb.zip"))),
			"zip_" + str(c[0]).replace(" ", "_"), "%s in %d ms: %s" % ["accepted" if r["ok"] else outcome, Time.get_ticks_msec() - t, r.get("message", "")])

	# ---- 6. Player data ----
	_check(_snapshot(player) == player_before, "player_data_untouched", "%d files" % player_before.size())
	print("REL_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)
