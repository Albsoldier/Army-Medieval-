## Last Light launcher, step 2 (LAST_LIGHT_LAUNCHER_STEP2_REPORT.md): downloads a
## release, checks it, and installs it with a backup, a journal and rollback.
##
##   1. check free disk space (download + unpacked files + backup)
##   2. download the package (HTTPS, an approved host, no redirects) to
##      <launcher data>/updates/download/
##   3. check its size and SHA-256 against the (signed) manifest
##   4. read the ZIP's own directory: only LastLight.exe and LastLight.pck (and an
##      optional README.txt, never installed), at the top or in one folder; no other
##      files, no absolute paths, "..", backslashes or drive letters; sizes must be
##      the manifest's (before anything is unpacked)
##   5. stream those two files (never the whole archive in memory) into
##      <launcher data>/updates/staging/<version>/ and check each one's size and
##      SHA-256, and the .exe's own version, against the manifest
##   6. refuse if the game is running; check disk space again
##   7. write the install JOURNAL, then back up the installed LastLight.exe and
##      LastLight.pck to <launcher data>/updates/backup/ (outside the game folder),
##      checked
##   8. copy the new files into the game folder under temporary names, check them,
##      then swap them in (file operations retry for a few seconds: Windows can hold a
##      file briefly, e.g. an antivirus scan or a game that has just closed)
##   9. check the installed files; any failure from 7 on puts the backup back
##  10. only then record the new version and remove the journal; clear staging and
##      downloads; keep the one backup of the previous version
##
## If the launcher (or the computer) stops part-way, the journal is still there at
## the next start: recover() compares the game files with the hashes it recorded and
## either completes (the new version is fully in place), leaves things (nothing had
## changed), or restores the checked backup. It never removes a game file unless a
## checked copy is ready to take its place.
##
## It only ever writes LastLight.exe, LastLight.pck (and their temporary ".update" /
## ".restore" copies) in the game folder, and its own folder under the launcher's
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
const CHUNK := 1024 * 1024
## Free space kept spare beyond what an update needs.
const SPACE_MARGIN := 64 * 1024 * 1024
## Retries for file operations (Windows: a file held briefly by another program):
## 8 tries, pausing 0.1, 0.2, 0.4 ... 6.4 s between them (about 13 s in all).
static var retries := 8
static var retry_first_ms := 100

## Tests only (never set by a manifest):
## - install fails after this many files were swapped in (proves the rollback)
var test_fail_after_swaps := -1
## - (static) (op, path) -> true makes a file operation fail, as a locked file would
static var test_fault_fn: Callable = Callable()
## - (static) (path) -> free bytes, instead of the disk's real free space
static var test_space_fn: Callable = Callable()
## - (static) pause this many ms after N swaps (a crash test kills the process then)
static var test_pause_after_swaps := -1
static var test_pause_ms := 0

var busy := false
var phase := ""                 # "download", "verify", "install", "" when idle
var cancel_requested := false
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


static func journal_path() -> String:
	return ProjectSettings.globalize_path(ROOT.path_join("journal.json"))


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
	if FileAccess.file_exists(journal_path()):
		return "recovery_pending"
	if Manifest.check_url(str(manifest["package"]["url"]), allowed_hosts, dev) != "":
		return "host_not_allowed"
	if _game_running():
		return "game_running"
	var space := space_check(game_dir, manifest, true)
	if space != "":
		_last_space_message = space
		return "no_space"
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
var _last_space_message := ""


## Why there isn't enough room for this update, or "". `with_download`: the package
## isn't downloaded yet. The launcher's data folder needs room for the download, the
## unpacked files and the backup; the game folder for the new files' temporary
## copies; on one disk, for all of it.
func space_check(game_dir: String, m: Dictionary, with_download: bool) -> String:
	return static_space_check(game_dir, ProjectSettings.globalize_path(ROOT), m, with_download, true, true)


static func static_space_check(game_dir: String, data_dir: String, m: Dictionary, with_download: bool, with_staging: bool, with_backup: bool) -> String:
	var new_total := 0
	for e in m["files"]:
		new_total += int(e["size"])
	var old_total := 0
	for name in GAME_FILES:
		var f := FileAccess.open(game_dir.path_join(name), FileAccess.READ)
		if f != null:
			old_total += f.get_length()
	var need_data := (int(m["package"]["size"]) if with_download else 0) + (new_total if with_staging else 0) + (old_total if with_backup else 0)
	var need_game := new_total
	DirAccess.make_dir_recursive_absolute(data_dir)
	var free_data := space_left(data_dir)
	var free_game := space_left(game_dir)
	if free_data < 0 or free_game < 0:
		return ""   # (unknown: let the file operations themselves fail safely)
	var same_disk := free_data == free_game
	if same_disk and free_data < need_data + need_game + SPACE_MARGIN:
		return "Not enough free disk space for the update: it needs about %s free, and there is %s. Free some space and try again." % [_size_text(need_data + need_game + SPACE_MARGIN), _size_text(free_data)]
	if not same_disk and free_data < need_data + SPACE_MARGIN:
		return "Not enough free disk space for the update's download and backup (in %s): it needs about %s free, and there is %s." % [data_dir, _size_text(need_data + SPACE_MARGIN), _size_text(free_data)]
	if not same_disk and free_game < need_game + SPACE_MARGIN:
		return "Not enough free disk space in the game folder: the update needs about %s free there, and there is %s." % [_size_text(need_game + SPACE_MARGIN), _size_text(free_game)]
	return ""


static func space_left(dir: String) -> int:
	if test_space_fn.is_valid():
		return int(test_space_fn.call(dir))
	var d := DirAccess.open(dir)
	return d.get_space_left() if d != null else -1


static func _size_text(b: int) -> String:
	return "%.0f MB" % (float(b) / 1048576.0) if b < 10 * 1073741824 else "%.1f GB" % (float(b) / 1073741824.0)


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
		var got := _http.get_downloaded_bytes()
		_remove(_zip_path)
		var why := ("the server answered %d" % code) if result == HTTPRequest.RESULT_SUCCESS else _result_text(result)
		if result != HTTPRequest.RESULT_SUCCESS and got > 0:
			why = "the connection broke off after %.1f of %.1f MB" % [got / 1048576.0, int(_manifest["package"]["size"]) / 1048576.0]
		_finish(false, "download_failed", "The download failed (%s). Nothing was changed; you can try again." % why)
		return
	# Room to unpack and back up (the download is already on disk).
	var space := static_space_check(_game_dir, ProjectSettings.globalize_path(ROOT), _manifest, false, true, true)
	if space != "":
		_remove(_zip_path)
		_finish(false, "no_space", space)
		return
	phase = "verify"
	progress.emit("verify", 0, 1, 0.0)
	_thread = Thread.new()
	_thread.start(_prepare.bind(_zip_path, _manifest.duplicate(true)))


# ---------- Checking and staging (on a thread) ----------

func _prepare(zip_path: String, m: Dictionary) -> void:
	var r := prepare_package(zip_path, m, ProjectSettings.globalize_path(ROOT.path_join("staging").path_join(str(m["version"]))), func() -> bool: return cancel_requested)
	_after_prepare.call_deferred(r)


## Checks a downloaded package and streams its two game files into `staging`.
## Returns {"ok": true} or {"ok": false, "outcome": ..., "message": ...}.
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
	var dir := zip_directory(zip_path)
	if not dir["ok"]:
		return _no("bad_zip", "The download isn't a valid ZIP archive (%s). Nothing was changed." % dir["error"])
	var names := PackedStringArray()
	for e in dir["entries"]:
		names.append(str(e["name"]))
	var plan := zip_plan(names)
	if not plan["ok"]:
		return _no("bad_contents", "The package contains something it shouldn't (%s). It was rejected; nothing was changed." % plan["error"])
	var expected := {}
	for e in m["files"]:
		expected[str(e["path"])] = e
	var by_name := {}
	for e in dir["entries"]:
		by_name[str(e["name"])] = e
	# Sizes and methods first, from the ZIP's directory: nothing is unpacked from an
	# archive whose files aren't exactly the release's sizes (no "ZIP bombs").
	for name in GAME_FILES:
		var e: Dictionary = by_name[str(plan["files"][name])]
		if int(e["usize"]) != int(expected[name]["size"]):
			return _no("bad_contents", "%s in the package has the wrong size. It was rejected; nothing was changed." % name)
		if int(e["flags"]) & 1:
			return _no("bad_contents", "%s in the package is encrypted. It was rejected; nothing was changed." % name)
		if not int(e["method"]) in [0, 8]:
			return _no("bad_zip", "%s in the package uses an unsupported compression. It was rejected; nothing was changed." % name)
	DirAccess.make_dir_recursive_absolute(staging)
	for name in GAME_FILES:
		_remove(staging.path_join(name))
	for name in GAME_FILES:
		if cancelled.is_valid() and cancelled.call():
			return _no("cancelled", "Cancelled. Nothing was changed.")
		var r := extract_entry(zip_path, by_name[str(plan["files"][name])], staging.path_join(name))
		if not r["ok"]:
			return _no(str(r.get("outcome", "bad_zip")), "%s couldn't be unpacked (%s). It was rejected; nothing was changed." % [name, r["error"]])
		if str(r["sha256"]) != str(expected[name]["sha256"]):
			return _no("bad_hash", "%s in the package doesn't match the release's checksum. It was rejected; nothing was changed." % name)
	var v := GameInstall.read_exe_version(staging.path_join("LastLight.exe"))
	if v != str(m["version"]):
		return _no("bad_contents", "The new LastLight.exe says it is version %s, not %s. It was rejected; nothing was changed." % [v if v != "" else "unknown", m["version"]])
	return {"ok": true}


## The ZIP's own directory (its "central directory"), read from the end of the file:
## {"ok": true, "entries": [{name, method, flags, csize, usize, offset}]} or an error.
## ZIP64 archives (over 4 GB) and multi-disk archives are refused.
static func zip_directory(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "unreadable"}
	var length := f.get_length()
	if length < 22:
		return {"ok": false, "error": "too short"}
	var tail_len := mini(length, 22 + 65535)
	f.seek(length - tail_len)
	var tail := f.get_buffer(tail_len)
	var eocd := -1
	for i in range(tail.size() - 22, -1, -1):
		if tail.decode_u32(i) == 0x06054b50:
			eocd = i
			break
	if eocd < 0:
		return {"ok": false, "error": "no ZIP directory"}
	var disk := tail.decode_u16(eocd + 4)
	var cd_disk := tail.decode_u16(eocd + 6)
	var count := tail.decode_u16(eocd + 10)
	var cd_size := tail.decode_u32(eocd + 12)
	var cd_at := tail.decode_u32(eocd + 16)
	if disk != 0 or cd_disk != 0 or count == 0xFFFF or cd_at == 0xFFFFFFFF:
		return {"ok": false, "error": "multi-part or ZIP64 archive"}
	if count > 64 or cd_at + cd_size > length:
		return {"ok": false, "error": "bad directory"}
	f.seek(cd_at)
	var cd := f.get_buffer(cd_size)
	var out := []
	var p := 0
	for i in count:
		if p + 46 > cd.size() or cd.decode_u32(p) != 0x02014b50:
			return {"ok": false, "error": "bad directory entry"}
		var flags := cd.decode_u16(p + 8)
		var method := cd.decode_u16(p + 10)
		var crc := cd.decode_u32(p + 16)
		var csize := cd.decode_u32(p + 20)
		var usize := cd.decode_u32(p + 24)
		var nlen := cd.decode_u16(p + 28)
		var xlen := cd.decode_u16(p + 30)
		var clen := cd.decode_u16(p + 32)
		var off := cd.decode_u32(p + 42)
		if p + 46 + nlen > cd.size() or csize == 0xFFFFFFFF or usize == 0xFFFFFFFF or off == 0xFFFFFFFF:
			return {"ok": false, "error": "bad directory entry"}
		var name := cd.slice(p + 46, p + 46 + nlen).get_string_from_utf8()
		if off + 30 + csize > length:
			return {"ok": false, "error": "entry outside the file"}
		out.append({"name": name, "flags": flags, "method": method, "crc": crc, "csize": csize, "usize": usize, "offset": off})
		p += 46 + nlen + xlen + clen
	return {"ok": true, "entries": out}


## Streams one entry (stored or deflated) to `dest` in 1 MB pieces, hashing as it
## goes: memory stays small whatever the file's size. Checks the entry's local header
## agrees with the directory, and the unpacked size.
static func extract_entry(zip_path: String, e: Dictionary, dest: String) -> Dictionary:
	var f := FileAccess.open(zip_path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "unreadable"}
	f.seek(int(e["offset"]))
	var lh := f.get_buffer(30)
	if lh.size() != 30 or lh.decode_u32(0) != 0x04034b50:
		return {"ok": false, "error": "bad local header"}
	var nlen := lh.decode_u16(26)
	var xlen := lh.decode_u16(28)
	if f.get_buffer(nlen).get_string_from_utf8() != str(e["name"]) or lh.decode_u16(8) != int(e["method"]):
		return {"ok": false, "error": "local header disagrees with the directory", "outcome": "bad_contents"}
	f.seek(int(e["offset"]) + 30 + nlen + xlen)
	var out := FileAccess.open(dest, FileAccess.WRITE)
	if out == null:
		return {"ok": false, "error": "can't write the staging file (%s)" % error_string(FileAccess.get_open_error()), "outcome": "disk"}
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var written := 0
	var left := int(e["csize"])
	var limit := int(e["usize"])
	var inflate: StreamPeerGZIP = null
	var trailer := PackedByteArray()
	if int(e["method"]) == 8:
		# Godot inflates gzip (or zlib) streams; a ZIP holds raw deflate data. It is fed
		# as a gzip stream: a gzip header, the raw data, then a trailer made from the
		# ZIP directory's CRC-32 and size, which zlib checks at the end. (Without the
		# trailer, zlib can hold back the last few bytes.) The SHA-256 of the result is
		# checked as well.
		inflate = StreamPeerGZIP.new()
		inflate.start_decompression(false, 262144)
		inflate.put_data(PackedByteArray([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0xff]))
		trailer.resize(8)
		trailer.encode_u32(0, int(e["crc"]))
		trailer.encode_u32(4, int(e["usize"]) & 0xFFFFFFFF)
	var trailer_sent := false
	while left > 0 or (inflate != null and not trailer_sent):
		var piece: PackedByteArray
		if left > 0:
			piece = f.get_buffer(mini(CHUNK, left))
			if piece.is_empty():
				out.close()
				return {"ok": false, "error": "archive ends early"}
			left -= piece.size()
		else:
			piece = trailer
			trailer_sent = true
		if inflate == null:
			written += piece.size()
			if written > limit:
				out.close()
				return {"ok": false, "error": "larger than its stated size", "outcome": "bad_contents"}
			ctx.update(piece)
			out.store_buffer(piece)
			continue
		var at := 0
		var stuck := 0
		while at < piece.size():
			var r := inflate.put_partial_data(piece.slice(at))
			if r[0] != OK:
				out.close()
				return {"ok": false, "error": "corrupt compressed data"}
			at += int(r[1])
			var drained := _drain(inflate, out, ctx, limit, written)
			if drained < 0:
				out.close()
				return {"ok": false, "error": "unpacks larger than its stated size", "outcome": "bad_contents"}
			written += drained
			# (no input taken and nothing out: the decompressor is full or done; a few
			# rounds without progress mean the data is bad)
			stuck = stuck + 1 if int(r[1]) == 0 and drained == 0 else 0
			if stuck > 8:
				out.close()
				return {"ok": false, "error": "corrupt compressed data"}
	if inflate != null:
		# What the decompressor still holds after the last input.
		for i in 64:
			inflate.put_partial_data(PackedByteArray())
			var drained := _drain(inflate, out, ctx, limit, written)
			if drained < 0:
				out.close()
				return {"ok": false, "error": "unpacks larger than its stated size", "outcome": "bad_contents"}
			written += drained
			if drained == 0:
				break
	out.close()
	if written != limit:
		return {"ok": false, "error": "unpacked %d of %d bytes" % [written, limit], "outcome": "bad_contents"}
	return {"ok": true, "sha256": ctx.finish().hex_encode(), "size": written}


## Moves what the decompressor has produced into `out` (and the hash). Returns the
## bytes moved, or -1 if the total would pass `limit`.
static func _drain(inflate: StreamPeerGZIP, out: FileAccess, ctx: HashingContext, limit: int, written: int) -> int:
	var moved := 0
	while inflate.get_available_bytes() > 0:
		var got: Array = inflate.get_partial_data(mini(inflate.get_available_bytes(), CHUNK))
		var data: PackedByteArray = got[1]
		if written + moved + data.size() > limit:
			return -1
		ctx.update(data)
		out.store_buffer(data)
		moved += data.size()
	return moved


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
		_clear_staging()
		_finish(false, "game_running", "Last Light is running. Close the game, then press Update again. Nothing was changed.")
		return
	var space := static_space_check(_game_dir, ProjectSettings.globalize_path(ROOT), _manifest, false, false, true)
	if space != "":
		_clear_staging()
		_finish(false, "no_space", space)
		return
	phase = "install"
	progress.emit("install", 0, 1, 0.0)
	_thread = Thread.new()
	_thread.start(_install_thread.bind(_game_dir, _manifest.duplicate(true), test_fail_after_swaps))


# ---------- Installing, with a journal and a backup (on a thread) ----------

func _install_thread(game_dir: String, m: Dictionary, fail_after: int) -> void:
	var staging := ProjectSettings.globalize_path(ROOT.path_join("staging").path_join(str(m["version"])))
	var backup_root := ProjectSettings.globalize_path(ROOT.path_join("backup"))
	var r := install_files(game_dir, staging, backup_root, m, fail_after, journal_path())
	_after_install.call_deferred(r)


## Journals, backs up, installs and checks; rolls back on any failure.
static func install_files(game_dir: String, staging: String, backup_root: String, m: Dictionary, fail_after := -1, journal := "") -> Dictionary:
	var old_version := GameInstall.read_exe_version(game_dir.path_join("LastLight.exe"))
	var backup := backup_root.path_join("%s-%d" % [old_version if old_version != "" else "unknown", int(Time.get_unix_time_from_system())])
	var original := {}
	for name in GAME_FILES:
		original[name] = Manifest.file_sha256(game_dir.path_join(name))
		if original[name] == "":
			return _no("install_failed", "%s couldn't be read in the game folder. Nothing was changed." % name)
	var expected := {}
	for e in m["files"]:
		expected[str(e["path"])] = str(e["sha256"])
	# 0. The journal: written before anything changes, so a crash can be undone.
	var j := {"version": 1, "game_dir": game_dir, "old_version": old_version, "new_version": str(m["version"]),
		"backup": backup, "original": original, "expected": expected, "state": "backing_up", "started": Time.get_datetime_string_from_system()}
	if journal != "" and not write_journal(journal, j):
		return _no("install_failed", "Couldn't write the update journal (is the disk full?). Nothing was changed.")
	# 1. The backup, checked.
	DirAccess.make_dir_recursive_absolute(backup)
	for name in GAME_FILES:
		var src := game_dir.path_join(name)
		if not _fs_copy(src, backup.path_join(name)) or Manifest.file_sha256(backup.path_join(name)) != original[name]:
			_remove_dir(backup)
			_drop_journal(journal)
			return _no("backup_failed", "Couldn't back up the installed game, so nothing was changed.")
	j["state"] = "installing"
	if journal != "" and not write_journal(journal, j):
		_remove_dir(backup)
		_drop_journal(journal)
		return _no("install_failed", "Couldn't write the update journal (is the disk full?). Nothing was changed.")
	# 2. The new files beside the old ones, under temporary names, checked.
	for name in GAME_FILES:
		var tmp := game_dir.path_join(name + ".update")
		_fs_remove(tmp)
		if not _fs_copy(staging.path_join(name), tmp) or Manifest.file_sha256(tmp) != expected[name]:
			_remove_temps(game_dir)
			_drop_journal(journal)
			return _no("install_failed", "Couldn't copy the new files into the game folder (is it read-only, or full?). Nothing was changed.")
	# 3. Swap them in; 4. check. Any failure: the backup goes back.
	var swapped := 0
	var why := ""
	for name in GAME_FILES:
		if fail_after >= 0 and swapped >= fail_after:
			why = "a test failure"
			break
		if test_pause_after_swaps >= 0 and swapped == test_pause_after_swaps:
			print("UPDATER PAUSED after %d swap(s)" % swapped)
			OS.delay_msec(test_pause_ms)
		if not _fs_replace(game_dir.path_join(name + ".update"), game_dir.path_join(name)):
			why = "couldn't replace %s (is it in use?)" % name
			break
		swapped += 1
	if why == "" and test_pause_after_swaps == swapped:
		print("UPDATER PAUSED after %d swap(s)" % swapped)
		OS.delay_msec(test_pause_ms)
	if why == "":
		for name in GAME_FILES:
			if Manifest.file_sha256(game_dir.path_join(name)) != expected[name]:
				why = "%s didn't check out after installing" % name
				break
	if why == "" and GameInstall.read_exe_version(game_dir.path_join("LastLight.exe")) != str(m["version"]):
		why = "the installed version didn't check out"
	if why != "":
		var restored := restore_from_backup(game_dir, backup, original)
		_remove_temps(game_dir)
		if restored:
			_drop_journal(journal)
			return _no("rolled_back", "The update couldn't be installed (%s). Your previous version %s was restored and still works." % [why, old_version])
		j["state"] = "rollback_failed"
		if journal != "":
			write_journal(journal, j)   # (kept: the next start tries again)
		return _no("rollback_failed", "The update couldn't be installed (%s), and restoring the previous version failed. The launcher will try again when it next starts. The backup is in:\n%s" % [why, backup])
	_remove_temps(game_dir)
	_drop_journal(journal)
	return {"ok": true, "backup": backup, "old_version": old_version}


## Puts the backed-up files back where they differ from the originals, each through
## a checked temporary copy: a game file is only removed once its checked replacement
## is ready. True if the game is exactly as it was.
static func restore_from_backup(game_dir: String, backup: String, original: Dictionary) -> bool:
	for name in GAME_FILES:
		if Manifest.file_sha256(backup.path_join(name)) != original[name]:
			return false   # (no checked backup: touch nothing)
	var ok := true
	for name in GAME_FILES:
		var dst := game_dir.path_join(name)
		if Manifest.file_sha256(dst) == original[name]:
			continue
		var tmp := dst + ".restore"
		_fs_remove(tmp)
		if not _fs_copy(backup.path_join(name), tmp) or Manifest.file_sha256(tmp) != original[name]:
			_fs_remove(tmp)
			ok = false
			continue
		if not _fs_replace(tmp, dst) or Manifest.file_sha256(dst) != original[name]:
			ok = false
	return ok


## Recovers from an install that stopped part-way (the launcher or the computer was
## stopped). Returns {"action": "none"|"completed"|"untouched"|"restored"|"failed",
## "message", "version"}.
static func recover(journal: String) -> Dictionary:
	if not FileAccess.file_exists(journal):
		return {"action": "none"}
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(journal))
	if typeof(j) != TYPE_DICTIONARY or not j.has("game_dir") or typeof(j.get("original")) != TYPE_DICTIONARY or typeof(j.get("expected")) != TYPE_DICTIONARY:
		return {"action": "failed", "message": "The launcher found an unreadable update journal at %s. Nothing was changed; check that Last Light starts, and delete the journal file." % journal}
	var game_dir := str(j["game_dir"])
	var current := {}
	for name in GAME_FILES:
		current[name] = Manifest.file_sha256(game_dir.path_join(name))
	var all_new := GAME_FILES.all(func(nm): return current[nm] != "" and current[nm] == str(j["expected"].get(nm, "")))
	var all_old := GAME_FILES.all(func(nm): return current[nm] != "" and current[nm] == str(j["original"].get(nm, "")))
	if all_new:
		_remove_temps(game_dir)
		DirAccess.remove_absolute(journal)
		return {"action": "completed", "version": str(j["new_version"]), "backup": str(j["backup"]),
			"message": "The last update to %s had finished installing before the launcher stopped. It is complete." % j["new_version"]}
	if all_old:
		_remove_temps(game_dir)
		DirAccess.remove_absolute(journal)
		return {"action": "untouched", "version": str(j["old_version"]),
			"message": "The last update stopped before it changed anything. Your version %s is as it was." % j["old_version"]}
	if restore_from_backup(game_dir, str(j["backup"]), j["original"]):
		_remove_temps(game_dir)
		DirAccess.remove_absolute(journal)
		return {"action": "restored", "version": str(j["old_version"]),
			"message": "The last update was interrupted while installing. Your previous version %s was restored from its backup and works again." % j["old_version"]}
	return {"action": "failed", "message": "The last update was interrupted, and the previous version couldn't be restored automatically. Nothing more was changed. The backup is in:\n%s" % j["backup"]}


static func write_journal(path: String, j: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(j, "  "))
	f.flush()
	f.close()
	return _fs_replace(tmp, path)


static func _drop_journal(path: String) -> void:
	if path != "":
		DirAccess.remove_absolute(path)


func _after_install(r: Dictionary) -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_clear_staging()
	if not r["ok"]:
		_finish(false, str(r["outcome"]), str(r["message"]))
		return
	_record_install(str(_manifest["version"]), str(r["backup"]))
	_finish(true, "installed", "Last Light %s is installed. The previous version (%s) is backed up." % [_manifest["version"], r["old_version"]])


## Recovery at launcher start (see recover()); records the outcome.
func recover_if_needed() -> Dictionary:
	var r := recover(journal_path())
	if r["action"] == "completed":
		_record_install(str(r["version"]), str(r["backup"]))
	elif r["action"] in ["untouched", "restored"]:
		var cfg := ConfigFile.new()
		cfg.load("user://launcher.cfg")
		cfg.set_value("game", "installed_version", str(r["version"]))
		cfg.save("user://launcher.cfg")
	if r["action"] != "none":
		_log("RECOVERY %s | %s" % [r["action"], str(r.get("message", "")).replace("\n", " ")])
	return r


## Only after a complete, checked install: the new version is recorded, and older
## backups go (the one of the previous version is kept).
func _record_install(version: String, backup: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://launcher.cfg")
	cfg.set_value("game", "installed_version", version)
	cfg.set_value("game", "previous_backup", backup)
	cfg.save("user://launcher.cfg")
	_prune_backups(backup)


# ---------- File operations, with retries ----------
# Windows can refuse to delete or replace a file for a moment: an antivirus scanning
# the new LastLight.exe, the game just closing, a backup tool. Each operation is
# retried with growing pauses (about 13 s in all) before it counts as a failure.

static func _retry(op: String, path: String, fn: Callable) -> bool:
	var wait := retry_first_ms
	for i in retries:
		var faulted := test_fault_fn.is_valid() and bool(test_fault_fn.call(op, path))
		if not faulted and fn.call():
			return true
		if i < retries - 1:
			OS.delay_msec(wait)
			wait = mini(wait * 2, 6400)
	return false


static func _fs_copy(src: String, dst: String) -> bool:
	return _retry("copy", dst, func() -> bool: return DirAccess.copy_absolute(src, dst) == OK)


static func _fs_remove(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return true
	return _retry("remove", path, func() -> bool: return DirAccess.remove_absolute(path) == OK)


## Puts `src` in place of `dst`. Godot's rename on Windows (MoveFileExW without
## REPLACE_EXISTING) fails if `dst` exists, so `dst` is removed first: the moment in
## between is covered by the journal and the backup.
static func _fs_replace(src: String, dst: String) -> bool:
	if FileAccess.file_exists(dst) and not _fs_remove(dst):
		return false
	return _retry("rename", dst, func() -> bool: return DirAccess.rename_absolute(src, dst) == OK)


# ---------- Helpers ----------

func _finish(ok: bool, outcome: String, message: String) -> void:
	busy = false
	phase = ""
	_log("FINISHED %s %s | %s" % ["ok" if ok else "failed", outcome, message.replace("\n", " ")])
	finished.emit(ok, outcome, message)


func _game_running() -> bool:
	return running_fn.is_valid() and bool(running_fn.call())


func _clear_staging() -> void:
	_remove_dir(ProjectSettings.globalize_path(ROOT.path_join("staging").path_join(str(_manifest.get("version", "x")))))


func _prune_backups(keep: String) -> void:
	var root := ProjectSettings.globalize_path(ROOT.path_join("backup"))
	for d in DirAccess.get_directories_at(root):
		var path := root.path_join(d)
		if path != keep:
			_remove_dir(path)


static func _remove_dir(dir: String) -> void:
	for name in GAME_FILES:
		DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)


static func _remove_temps(game_dir: String) -> void:
	for name in GAME_FILES:
		for ext in [".update", ".restore"]:
			if FileAccess.file_exists(game_dir.path_join(name + ext)):
				_fs_remove(game_dir.path_join(name + ext))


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
