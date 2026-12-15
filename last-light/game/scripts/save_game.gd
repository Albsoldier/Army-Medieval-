## Reads and writes the save file. On the web, user:// is stored in the
## browser (IndexedDB), so a save survives reloads but stays on that browser.
##
## The web, and why there are two copies there (MULTIPLAYER_MP8 report, "MP7
## save reliability"): Godot keeps user:// in memory and copies it to IndexedDB
## in the background, after the write. Measured in the browser tests, that copy
## came tens of seconds after a save on a slow page, and the save made as a page
## closes never arrived at all: a reload or a closed tab lost everything since
## the last copy. So on the web each save is also written to the browser's
## localStorage, which is written at once (synchronously, before the call
## returns), and reading takes whichever of the two is newer (by "saved_at").
## The file is still written as before; native games are unchanged.
extends RefCounted

const PATH := "user://save.json"
const VERSION := 1
const MIRROR_KEY := "islander_save"   # the web copy in localStorage

## For tests: which copy the last read() used ("file", "mirror" or "none").
static var last_source := "none"


static func read() -> Dictionary:
	var from_file := _read_file()
	var from_mirror := _read_mirror()
	if from_mirror.is_empty() and from_file.is_empty():
		last_source = "none"
		return {}
	if from_mirror.is_empty() or (not from_file.is_empty() and float(from_file.get("saved_at", 0.0)) >= float(from_mirror.get("saved_at", 0.0))):
		last_source = "file"
		return from_file
	last_source = "mirror"
	return from_mirror


static func write(data: Dictionary) -> bool:
	var text := JSON.stringify(data)
	_write_mirror(text)   # (first: it's kept at once)
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


static func erase() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	if OS.has_feature("web"):
		JavaScriptBridge.eval("try { localStorage.removeItem('%s'); } catch (e) {}" % MIRROR_KEY, true)


static func _read_file() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		return {}
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return {}
	var data: Variant = JSON.parse_string(f.get_as_text())
	return data if typeof(data) == TYPE_DICTIONARY else {}


static func _read_mirror() -> Dictionary:
	return read_web_copy(MIRROR_KEY)


static func _write_mirror(text: String) -> void:
	write_web_copy(MIRROR_KEY, text)   # (a full localStorage: the file copy still stands, as before)


## A JSON dictionary kept in localStorage under `key` (web only; {} elsewhere or none).
## PE1 step 2 keeps your chosen look this way too ("islander_look").
static func read_web_copy(key: String) -> Dictionary:
	if not OS.has_feature("web"):
		return {}
	var text: Variant = JavaScriptBridge.eval("(function () { try { return localStorage.getItem('%s') || ''; } catch (e) { return ''; } })()" % key, true)
	if typeof(text) != TYPE_STRING or str(text) == "":
		return {}
	var data: Variant = JSON.parse_string(str(text))
	return data if typeof(data) == TYPE_DICTIONARY else {}


static func write_web_copy(key: String, text: String) -> void:
	if not OS.has_feature("web"):
		return
	var w: JavaScriptObject = JavaScriptBridge.get_interface("window")
	if w == null:
		return
	if not w.__llSaveMirror:
		JavaScriptBridge.eval("window.__llSaveMirror = function (k, t) { try { localStorage.setItem(k, t); return 1; } catch (e) { return 0; } };", true)
	w.__llSaveMirror(key, text)
