## Last Light launcher, step 2: the checking and installing steps on real-size files
## (the real 97 MB LastLight.exe), timed. No network: the package is already local.
##   godot --headless --path last-light/launcher --script res://tools/real_size_test.gd -- --zip=<pkg.zip> --new=<folder with the new files> --game=<installed game folder>
extends SceneTree

const Manifest = preload("res://scripts/manifest.gd")
const Updater = preload("res://scripts/updater.gd")
const GameInstall = preload("res://scripts/game_install.gd")


func _initialize() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			a[kv[0]] = kv[1]
	var zip: String = a["zip"]
	var newd: String = a["new"]
	var game: String = a["game"]
	var m := {"version": "0.2.0", "package": {"size": FileAccess.open(zip, FileAccess.READ).get_length(), "sha256": Manifest.file_sha256(zip)},
		"files": [{"path": "LastLight.exe", "size": FileAccess.open(newd.path_join("LastLight.exe"), FileAccess.READ).get_length(), "sha256": Manifest.file_sha256(newd.path_join("LastLight.exe"))},
			{"path": "LastLight.pck", "size": FileAccess.open(newd.path_join("LastLight.pck"), FileAccess.READ).get_length(), "sha256": Manifest.file_sha256(newd.path_join("LastLight.pck"))}]}
	var staging := OS.get_cache_dir().path_join("lastlight_real_staging")
	var backups := OS.get_cache_dir().path_join("lastlight_real_backup")
	var before := GameInstall.read_exe_version(game.path_join("LastLight.exe"))
	var t0 := Time.get_ticks_msec()
	var r := Updater.prepare_package(zip, m, staging)
	var t1 := Time.get_ticks_msec()
	var r2 := Updater.install_files(game, staging, backups, m) if r["ok"] else {}
	var t2 := Time.get_ticks_msec()
	var after := GameInstall.read_exe_version(game.path_join("LastLight.exe"))
	print("REAL_SIZE package %d bytes; check + unpack + check: %s in %d ms; backup + install + check: %s in %d ms; version %s -> %s" % [
		m["package"]["size"], r.get("ok", false), t1 - t0, r2.get("ok", false), t2 - t1, before, after])
	print("REAL_SIZE %s" % ("PASS" if r.get("ok", false) and r2.get("ok", false) and before == "0.1.0" and after == "0.2.0" else "FAIL"))
	quit(0)
