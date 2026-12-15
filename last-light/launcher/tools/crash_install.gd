## Last Light launcher, step 2 reliability tests: runs a real install in its own
## process and pauses it after N files were swapped in, so a test can kill the
## process there (SIGKILL: as a crash or power cut would stop it).
##   godot --headless --path last-light/launcher --script res://tools/crash_install.gd -- \
##       --game=<dir> --staging=<dir with the new files> --backup=<dir> --journal=<file> --version=0.2.0 --pause-after=<n>
extends SceneTree

const Updater = preload("res://scripts/updater.gd")
const Manifest = preload("res://scripts/manifest.gd")


func _initialize() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			a[kv[0]] = kv[1]
	var files := []
	for name in ["LastLight.exe", "LastLight.pck"]:
		var p := str(a["staging"]).path_join(name)
		files.append({"path": name, "size": FileAccess.open(p, FileAccess.READ).get_length(), "sha256": Manifest.file_sha256(p)})
	Updater.test_pause_after_swaps = int(a["pause-after"])
	Updater.test_pause_ms = 120000
	var r := Updater.install_files(a["game"], a["staging"], a["backup"], {"version": a["version"], "files": files}, -1, a["journal"])
	print("CRASH_INSTALL finished without being stopped: ", r)
	quit(0)
