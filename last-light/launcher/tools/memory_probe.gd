## Last Light launcher, step 2 reliability: peak memory while unpacking a package's
## files, the old way (ZIPReader: each file read whole into memory) or the new way
## (streamed in 1 MB pieces). Run once per mode, each in its own process.
##   godot --headless --path last-light/launcher --script res://tools/memory_probe.gd -- --zip=<pkg.zip> --mode=stream|whole --out=<dir>
extends SceneTree

const Updater = preload("res://scripts/updater.gd")


func _initialize() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			a[kv[0]] = kv[1]
	var base := OS.get_static_memory_usage()
	var t := Time.get_ticks_msec()
	var total := 0
	if a["mode"] == "whole":
		var z := ZIPReader.new()
		z.open(a["zip"])
		for f in z.get_files():
			if f.ends_with("LastLight.exe") or f.ends_with("LastLight.pck"):
				var data := z.read_file(f)
				total += data.size()
				FileAccess.open(str(a["out"]).path_join(f.get_file()), FileAccess.WRITE).store_buffer(data)
		z.close()
	else:
		var dir := Updater.zip_directory(a["zip"])
		for e in dir["entries"]:
			if str(e["name"]).ends_with("LastLight.exe") or str(e["name"]).ends_with("LastLight.pck"):
				var r := Updater.extract_entry(a["zip"], e, str(a["out"]).path_join(str(e["name"]).get_file()))
				total += int(r.get("size", 0))
	print("MEMORY mode=%s unpacked=%d bytes peak_over_start=%.1f MB time=%d ms" % [a["mode"], total, (OS.get_static_memory_peak_usage() - base) / 1048576.0, Time.get_ticks_msec() - t])
	quit(0)
