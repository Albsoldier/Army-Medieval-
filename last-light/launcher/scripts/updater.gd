## Last Light launcher, step 2 (LAST_LIGHT_LAUNCHER_STEP2_REPORT.md): downloads a
## release, checks it, and installs it with a backup and rollback.
##
##   1. download the package (HTTPS, an approved host, no redirects) to
##      <launcher data>/updates/download/
##   2. check its size and SHA-256 against the (signed) manifest
##   3. check the ZIP: only LastLight.exe and LastLight.pck (and an optional
##      README.txt, never installed), at the top or in one folder; no other files,
##      no absolute paths, "..", backslashes or drive letters
##   4. unpack those two files into <launcher data>/updates/staging/<version>/ and
##      check each one's size and SHA-256 against the manifest, and the .exe's own
##      version against the manifest's
##   5. refuse if the game is running
##   6. back up the installed LastLight.exe and LastLight.pck to
##      <launcher data>/updates/backup/<version>/ (outside the game folder), checked
##   7. copy the new files into the game folder under temporary names, check them,
##      then swap them in
##   8. check the installed files; any failure from 6 on puts the backup back
##   9. only then record the new version; clear staging and downloads; keep the one
##      backup of the previous version
##
## It only ever writes LastLight.exe, LastLight.pck (and their temporary
## ".update" copies) in the game folder, and its own folder under the launcher's
## user data. Player data (%APPDATA%\LastLight: saves, settings, account) is never
## read, written, moved or deleted. Nothing downloaded is ever run.
extends Node

const Manifest = preload("res://scripts/manifest.gd")
const GameInstall = preload("res://scripts/game_install.gd")

signal progress(phase: String, done: int, total: int, speed: float)
signal finished(ok: bool, outcome: String, message: String)

## The files an update installs, in the order they are swapped in.
const GAME_FILES := ["LastLight.pck", "LastLight.exe"]
## A file a package may also carry, which is never installed.
const IGNORED_FILES := ["README.txt"]
const ROOT := "user://updates"
const STALL_SECONDS := 30.0

var busy := false
var phase := ""                 # "download", "verify", "install", "" when idle
var cancel_requested := false
## Tests only: makes installation fail after this many files were swapped in, to
## prove the rollback. Never set by a manifest; -1 = off.
var test_fail_after_swaps := -1
var running_fn: Callable = Callable()   # () -> bool: is the game running?

var _http: HTTPRequest
var _manifest: Dictionary = {}
var _game_dir := ""
var _zip_path := ""
var _thread: Thread
var _last_bytes := 0
var _speed := 0.0
var _sample_t := 0.0
var _stall_t := 0.0


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.max_redirects = 0      # (a redirect could lead off the approved host)
	_http.timeout = 0.0          # (large files: a stall is detected instead)
	_http.request_completed.connect(_on_downloaded)
	add_child(_http)


## Starts an update to `manifest` (already checked by Manifest.parse) for the game in
## `game_dir`. `signature_verified` must be true: unsigned release information is
## never installed.
func start(manifest: Dictionary, game_dir: String, signature_verified: bool, allowed_hosts: PackedStringArray, dev := false) -> String:
	if busy:
		return "busy"
	if not signature_verified:
		return "unsigned"
	if manifest.is_empty() or GameInstall.check_folder(game_dir) != "":
		return "no_game"
	if Manifest.check_url(str(manifest["package"]["url"]), allowed_hosts, dev) != "":
		return "host_not_allowed"
	if _game_running():
		return "game_running"
	busy = true
	cancel_requested = false
	_manifest = manifest
	_game_dir = game_dir
	_make_dir(ROOT.path_join("download"))
	var name := str(manifest["package"]["url"]).get_file().get_basename()
	if name == "" or not name.is_valid_filename():
		name = "package"
	_zip_path = ProjectSettings.globalize_path(ROOT.path_join("download").path_join(name + ".zip.part"))
	_remove(_zip_path)
	_http.download_file = _zip_path
	_http.body_size_limit = int(manifest["package"]["size"]) + 1
	_last_bytes = 0
	_speed = 0.0
	_sample_t = 0.0
	_stall_t = 0.0
	phase = "download"
	var err := _http.request(str(manifest["package"]["url"]))
	if err != OK:
		_finish(false, "download_failed", "The download couldn't start.")
		return "download_failed"
	_log("DOWNLOAD start %s (%d bytes)" % [manifest["package"]["url"], manifest["package"]["size"]])
	return ""


## Cancels while downloading or checking (installing can't be cancelled: it is short
## and is either completed or rolled back).
func cancel() -> bool:
	if not busy or phase == "install":
		return false
	cancel_requested = true
	if phase == "download":
		_http.cancel_request()
		_remove(_zip_path)
		_finish(false, "cancelled", "Download cancelled. Nothing was changed.")
	return true


func _process(delta: float) -> void:
	if phase != "download":
		return
	var got := _http.get_downloaded_bytes()
	_sample_t += delta
	if _sample_t >= 0.5:
		var rate := float(got - _last_bytes) / _sample_t
		_speed = rate if _speed == 0.0 else lerpf(_speed, rate, 0.4)
		_stall_t = _stall_t + _sample_t if got == _last_bytes else 0.0
		_last_bytes = got
		_sample_t = 0.0
	progress.emit("download", got, int(_manifest["package"]["size"]), _speed)
	if _stall_t >= STALL_SECONDS:
		_http.cancel_request()
		_remove(_zip_path)
		_finish(false, "download_failed", "The download stopped (no data for %d seconds). Check your connection and try again." % int(STALL_SECONDS))


func _on_downloaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if phase != "download":
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_remove(_zip_path)
		var got := _http.get_downloaded_bytes()
		var why := ("the server answered %d" % code) if result == HTTPRequest.RESULT_SUCCESS else _result_text(result)
		if result != HTTPRequest.RESULT_SUCCESS and got > 0:
			why = "the connection broke off after %.1f of %.1f MB" % [got / 1048576.0, int(_manifest["package"]["size"]) / 1048576.0]
		_finish(false, "download_failed", "The download failed (%s). Nothing was changed; you can try again." % why)
		return
	phase = "verify"
	progress.emit("verify", 0, 1, 0.0)
	_thread = Thread.new()
	_thread.start(_prepare.bind(_zip_path, _manifest.duplicate(true)))


# ---------- Checking and staging (on a thread) ----------

func _prepare(zip_path: String, m: Dictionary) -> void:
	var r := prepare_package(zip_path, m, ProjectSettings.globalize_path(ROOT.path_join("staging").path_join(str(m["version"]))), func() -> bool: return cancel_requested)
	_after_prepare.call_deferred(r)


## Checks a downloaded package and unpacks it into `staging`. Returns
## {"ok": true} or {"ok": false, "outcome": ..., "message": ...}. Static: the tests
## call it on packages directly.
static func prepare_package(zip_path: String, m: Dictionary, staging: String, cancelled := Callable()) -> Dictionary:
	if not FileAccess.file_exists(zip_path):
		return _no("download_failed", "The download is missing.")
	var f := FileAccess.open(zip_path, FileAccess.READ)
	var size := f.get_length() if f != null else -1
	f = null
	if size != int(m["package"]["size"]):
		return _no("incomplete", "The download is incomplete or the wrong size (%d of %d bytes). Nothing was changed; try again." % [size, int(m["package"]["size"])])
	if Manifest.file_sha256(zip_path) != str(m["package"]["sha256"]):
		return _no("bad_hash", "The download doesn't match the release's checksum (SHA-256). It was deleted; nothing was changed.")
	if cancelled.is_valid() and cancelled.call():
		return _no("cancelled", "Cancelled. Nothing was changed.")
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return _no("bad_zip", "The download isn't a valid ZIP archive. Nothing was changed.")
	var plan := zip_plan(zip.get_files())
	if not plan["ok"]:
		zip.close()
		return _no("bad_contents", "The package contains something it shouldn't (%s). It was rejected; nothing was changed." % plan["error"])
	DirAccess.make_dir_recursive_absolute(staging)
	for name in GAME_FILES:
		_remove(staging.path_join(name))
	var expected := {}
	for e in m["files"]:
		expected[str(e["path"])] = e
	for name in GAME_FILES:
		if cancelled.is_valid() and cancelled.call():
			zip.close()
			return _no("cancelled", "Cancelled. Nothing was changed.")
		var data := zip.read_file(str(plan["files"][name]))
		if data.size() != int(expected[name]["size"]):
			zip.close()
			return _no("bad_contents", "%s in the package has the wrong size. It was rejected; nothing was changed." % name)
		var out := FileAccess.open(staging.path_join(name), FileAccess.WRITE)
		if out == null:
			zip.close()
			return _no("disk", "Couldn't write to the launcher's update folder (%s)." % error_string(FileAccess.get_open_error()))
		out.store_buffer(data)
		out.close()
		if Manifest.file_sha256(staging.path_join(name)) != str(expected[name]["sha256"]):
			zip.close()
			return _no("bad_hash", "%s in the package doesn't match the release's checksum. It was rejected; nothing was changed." % name)
	zip.close()
	var v := GameInstall.read_exe_version(staging.path_join("LastLight.exe"))
	if v != str(m["version"]):
		return _no("bad_contents", "The new LastLight.exe says it is version %s, not %s. It was rejected; nothing was changed." % [v if v != "" else "unknown", m["version"]])
	return {"ok": true}


## Which ZIP entries hold LastLight.exe and LastLight.pck, or why the archive is refused.
## Entries are accepted at the top or inside one folder (as tools/package_windows.sh
## makes them); anything else is refused.
static func zip_plan(entries: PackedStringArray) -> Dictionary:
	var top := ""
	var files := {}
	var seen := {}
	for raw in entries:
		var e := str(raw)
		if e == "" or e.length() > 260:
			return {"ok": false, "error": "a bad name"}
		if seen.has(e):
			return {"ok": false, "error": "a name twice: %s" % e}
		seen[e] = true
		if e.contains("\\") or e.begins_with("/") or e.contains(":") or e.contains("//"):
			return {"ok": false, "error": "an unsafe path: %s" % e}
		for c in e:
			if c.unicode_at(0) < 32:
				return {"ok": false, "error": "an unsafe path"}
		var is_dir := e.ends_with("/")
		var parts := e.trim_suffix("/").split("/")
		for p in parts:
			if p == ".." or p == "." or p == "":
				return {"ok": false, "error": "an unsafe path: %s" % e}
		if parts.size() > 2 or (is_dir and parts.size() > 1):
			return {"ok": false, "error": "an unexpected file: %s" % e}
		if is_dir or parts.size() == 2:
			var folder := parts[0]
			if top == "":
				top = folder
			elif top != folder:
				return {"ok": false, "error": "more than one folder"}
		if is_dir:
			continue
		var leaf := parts[parts.size() - 1]
		if parts.size() == 1 and top != "":
			return {"ok": false, "error": "files both inside and outside the folder"}
		if GAME_FILES.has(leaf):
			files[leaf] = e
		elif not IGNORED_FILES.has(leaf):
			return {"ok": false, "error": "an unexpected file: %s" % e}
	if top != "":
		for leaf in files:
			if not str(files[leaf]).begins_with(top + "/"):
				return {"ok": false, "error": "files both inside and outside the folder"}
	for name in GAME_FILES:
		if not files.has(name):
			return {"ok": false, "error": "%s is missing" % name}
	return {"ok": true, "files": files}


func _after_prepare(r: Dictionary) -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_remove(_zip_path)   # (checked or rejected, the download isn't needed again)
	if not r["ok"]:
		_clear_staging()
		_finish(false, str(r["outcome"]), str(r["message"]))
		return
	if cancel_requested:
		_clear_staging()
		_finish(false, "cancelled", "Cancelled. Nothing was changed.")
		return
	if _game_running():
		_finish(false, "game_running", "Last Light is running. Close the game, then press Update again. Nothing was changed.")
		return
	phase = "install"
	progress.emit("install", 0, 1, 0.0)
	_thread = Thread.new()
	_thread.start(_install_thread.bind(_game_dir, _manifest.duplicate(true), test_fail_after_swaps))


# ---------- Installing, with a backup (on a thread) ----------

func _install_thread(game_dir: String, m: Dictionary, fail_after: int) -> void:
	var staging := ProjectSettings.globalize_path(ROOT.path_join("staging").path_join(str(m["version"])))
	var backup_root := ProjectSettings.globalize_path(ROOT.path_join("backup"))
	var r := install_files(game_dir, staging, backup_root, m, fail_after)
	_after_install.call_deferred(r)


## Backs up, installs and checks; rolls back on any failure. Static for the tests.
static func install_files(game_dir: String, staging: String, backup_root: String, m: Dictionary, fail_after := -1) -> Dictionary:
	var old_version := GameInstall.read_exe_version(game_dir.path_join("LastLight.exe"))
	var backup := backup_root.path_join("%s-%d" % [old_version if old_version != "" else "unknown", int(Time.get_unix_time_from_system())])
	DirAccess.make_dir_recursive_absolute(backup)
	# 1. The backup, checked.
	var original := {}
	for name in GAME_FILES:
		var src := game_dir.path_join(name)
		original[name] = Manifest.file_sha256(src)
		if original[name] == "" or DirAccess.copy_absolute(src, backup.path_join(name)) != OK \
				or Manifest.file_sha256(backup.path_join(name)) != original[name]:
			DirAccess.remove_absolute(backup.path_join(GAME_FILES[0]))
			DirAccess.remove_absolute(backup.path_join(GAME_FILES[1]))
			DirAccess.remove_absolute(backup)
			return _no("backup_failed", "Couldn't back up the installed game, so nothing was changed.")
	var expected := {}
	for e in m["files"]:
		expected[str(e["path"])] = str(e["sha256"])
	# 2. The new files beside the old ones, under temporary names, checked.
	for name in GAME_FILES:
		var tmp := game_dir.path_join(name + ".update")
		DirAccess.remove_absolute(tmp)
		if DirAccess.copy_absolute(staging.path_join(name), tmp) != OK or Manifest.file_sha256(tmp) != expected[name]:
			_remove_temps(game_dir)
			return _no("install_failed", "Couldn't copy the new files into the game folder (is it read-only?). Nothing was changed.")
	# 3. Swap them in; 4. check. Any failure: the backup goes back.
	var swapped := 0
	var why := ""
	for name in GAME_FILES:
		if fail_after >= 0 and swapped >= fail_after:
			why = "a test failure"
			break
		var dst := game_dir.path_join(name)
		if DirAccess.remove_absolute(dst) != OK or DirAccess.rename_absolute(game_dir.path_join(name + ".update"), dst) != OK:
			why = "couldn't replace %s" % name
			break
		swapped += 1
	if why == "":
		for name in GAME_FILES:
			if Manifest.file_sha256(game_dir.path_join(name)) != expected[name]:
				why = "%s didn't check out after installing" % name
				break
	if why == "" and GameInstall.read_exe_version(game_dir.path_join("LastLight.exe")) != str(m["version"]):
		why = "the installed version didn't check out"
	if why != "":
		var restored := rollback(game_dir, backup, original)
		_remove_temps(game_dir)
		if restored:
			return _no("rolled_back", "The update couldn't be installed (%s). Your previous version %s was restored and still works." % [why, old_version])
		return _no("rollback_failed", "The update couldn't be installed (%s), and restoring the previous version failed. The backup is in:\n%s" % [why, backup])
	_remove_temps(game_dir)
	return {"ok": true, "backup": backup, "old_version": old_version}


## Puts the backed-up files back and checks them. True if the game is as it was.
static func rollback(game_dir: String, backup: String, original: Dictionary) -> bool:
	var ok := true
	for name in GAME_FILES:
		var dst := game_dir.path_join(name)
		if Manifest.file_sha256(dst) == original[name]:
			continue
		DirAccess.remove_absolute(dst)
		if DirAccess.copy_absolute(backup.path_join(name), dst) != OK or Manifest.file_sha256(dst) != original[name]:
			ok = false
	return ok


func _after_install(r: Dictionary) -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_clear_staging()
	if not r["ok"]:
		_finish(false, str(r["outcome"]), str(r["message"]))
		return
	# Only now: the new version is recorded, and older backups go (the one just made,
	# of the previous version, is kept).
	var cfg := ConfigFile.new()
	cfg.load("user://launcher.cfg")
	cfg.set_value("game", "installed_version", str(_manifest["version"]))
	cfg.set_value("game", "previous_backup", str(r["backup"]))
	cfg.save("user://launcher.cfg")
	_prune_backups(str(r["backup"]))
	_finish(true, "installed", "Last Light %s is installed. The previous version (%s) is backed up." % [_manifest["version"], r["old_version"]])


# ---------- Helpers ----------

func _finish(ok: bool, outcome: String, message: String) -> void:
	busy = false
	phase = ""
	_log("FINISHED %s %s | %s" % ["ok" if ok else "failed", outcome, message.replace("\n", " ")])
	finished.emit(ok, outcome, message)


func _game_running() -> bool:
	return running_fn.is_valid() and bool(running_fn.call())


func _clear_staging() -> void:
	var dir := ProjectSettings.globalize_path(ROOT.path_join("staging").path_join(str(_manifest.get("version", "x"))))
	for name in GAME_FILES:
		DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)


func _prune_backups(keep: String) -> void:
	var root := ProjectSettings.globalize_path(ROOT.path_join("backup"))
	for d in DirAccess.get_directories_at(root):
		var path := root.path_join(d)
		if path == keep:
			continue
		for name in GAME_FILES:
			DirAccess.remove_absolute(path.path_join(name))
		DirAccess.remove_absolute(path)


static func _remove_temps(game_dir: String) -> void:
	for name in GAME_FILES:
		DirAccess.remove_absolute(game_dir.path_join(name + ".update"))


static func _remove(path: String) -> void:
	if path != "" and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _make_dir(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path))


static func _no(outcome: String, message: String) -> Dictionary:
	return {"ok": false, "outcome": outcome, "message": message}


static func _result_text(r: int) -> String:
	return {HTTPRequest.RESULT_CANT_CONNECT: "can't connect to the server", HTTPRequest.RESULT_CANT_RESOLVE: "the server's name wasn't found",
		HTTPRequest.RESULT_CONNECTION_ERROR: "the connection broke off", HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: "a secure-connection (TLS) error",
		HTTPRequest.RESULT_TIMEOUT: "it timed out", HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED: "the file is bigger than the release says",
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED: "the server redirected elsewhere, which isn't allowed",
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN: "couldn't write the download", HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR: "couldn't write the download (disk full?)",
		HTTPRequest.RESULT_NO_RESPONSE: "no response"}.get(r, "error %d" % r)


func _log(s: String) -> void:
	print("UPDATER " + s)
