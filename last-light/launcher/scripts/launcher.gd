## Last Light launcher (LAST_LIGHT_LAUNCHER_STEP1_REPORT.md), step 1: the window,
## the installed and latest versions, release notes, update status, and Play.
## Downloading and installing updates come in a later step: the progress area is
## there for them, and the Update button explains that for now.
##
## Settings (project.godot [launcher], overridable on the command line):
##   manifest_url      where the latest release is described (HTTPS); "" = not set up yet
##   allowed_hosts     the hosts updates may be downloaded from
##   require_signature refuse manifests without a valid signature (needs keys/manifest_public.pem)
## Command line (after --): --manifest-url=<url>  --game-dir=<folder>  --dev (allows
## http://127.0.0.1 for local testing)  --allow-host=<host>
## Its own settings (the chosen game folder) are in user://launcher.cfg; on Windows
## %APPDATA%\LastLightLauncher\. The game's saves are never touched.
extends Control

const VersionUtil = preload("res://scripts/version_util.gd")
const Manifest = preload("res://scripts/manifest.gd")
const GameInstall = preload("res://scripts/game_install.gd")
const Updater = preload("res://scripts/updater.gd")
const TITLE_FONT = preload("res://fonts/Cinzel-Bold.ttf")

const GOLD := Color(0.9, 0.78, 0.52)
const TEXT := Color(0.95, 0.92, 0.86)
const DIM := Color(0.68, 0.64, 0.57)
const RED := Color(0.95, 0.42, 0.34)
const GREEN := Color(0.62, 0.86, 0.5)
const FRAME_BG := Color(0.085, 0.068, 0.05, 0.94)
const FRAME_LINE := Color(0.48, 0.36, 0.2, 0.95)
const CONFIG := "user://launcher.cfg"
## The production public keys (LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md): the current
## one, and an optional "next" one while a key is being rotated. Private keys never
## come near the launcher.
const PUBLIC_KEYS := ["res://keys/manifest_public.pem", "res://keys/manifest_public_next.pem"]

## The state, for the window and for tests: "checking", "up_to_date", "update_available",
## "launcher_too_old", "not_configured", "server_unavailable", "invalid_manifest",
## "signature_failed", "no_game".
var state := ""
var detail := ""
var game_dir := ""
var installed := ""        # the installed game's version ("" if unknown)
var latest: Dictionary = {}   # the checked manifest
var launcher_version := ""
var manifest_url := ""
var allowed_hosts := PackedStringArray()
var require_signature := false
var dev := false
var game_pid := -1
## True only when the manifest's signature was checked and is valid: installing
## needs it (step 2), whatever require_signature says about merely showing updates.
var signature_verified := false
var updater: Node
var last_outcome := ""      # the last update's outcome (tests)
var recovery: Dictionary = {}   # what start-up recovery did
var _play_cooldown := 0.0

var _installed_label: Label
var _latest_label: Label
var _status_label: Label
var _notes: RichTextLabel
var _notes_title: Label
var _progress: ProgressBar
var _progress_label: Label
var _play: Button
var _update: Button
var _check: Button
var _settings_btn: Button
var _settings: PanelContainer
var _dim: ColorRect
var _folder_label: Label
var _folder_status: Label
var _dialog: FileDialog
var _message: AcceptDialog
var _http: HTTPRequest
var _sig_http: HTTPRequest
var _manifest_bytes := PackedByteArray()


func _ready() -> void:
	launcher_version = str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
	manifest_url = str(ProjectSettings.get_setting("launcher/manifest_url", ""))
	allowed_hosts = PackedStringArray(ProjectSettings.get_setting("launcher/allowed_hosts", PackedStringArray()))
	require_signature = bool(ProjectSettings.get_setting("launcher/require_signature", false))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--manifest-url="):
			manifest_url = a.trim_prefix("--manifest-url=")
		elif a.begins_with("--allow-host="):
			allowed_hosts.append(a.trim_prefix("--allow-host=").to_lower())
		elif a == "--dev":
			# Test mode (local http, test keys) exists only in DEBUG builds: a release
			# build ignores --dev, so it can never accept a test-signed update.
			dev = OS.is_debug_build()
		elif a == "--require-signature":
			require_signature = true
	DisplayServer.window_set_min_size(Vector2i(800, 500))
	_load_production_keys()
	_build_ui()
	var cfg := ConfigFile.new()
	cfg.load(CONFIG)
	game_dir = GameInstall.find_folder(str(cfg.get_value("game", "folder", "")))
	recovery = updater.recover_if_needed()   # (an update interrupted last time: finish or undo it first)
	_refresh_install()
	if str(recovery.get("action", "none")) != "none":
		_show_message("Update recovered" if recovery["action"] != "failed" else "Update needs attention", str(recovery["message"]))
	check_for_update()


func _process(delta: float) -> void:
	_play_cooldown = maxf(0.0, _play_cooldown - delta)
	if game_pid > 0 and not OS.is_process_running(game_pid):
		game_pid = -1
		_log("GAME_EXITED")
	_update_buttons()


# ---------- The installed game ----------

func _refresh_install() -> void:
	var why := GameInstall.check_folder(game_dir)
	installed = GameInstall.read_exe_version(GameInstall.exe_path(game_dir)) if why == "" else ""
	_installed_label.text = installed if installed != "" else ("unknown version" if why == "" else "not found")
	_folder_label.text = game_dir if game_dir != "" else "(none chosen)"
	_folder_status.text = {"": "Last Light is here.", "no_folder": "This folder doesn't exist.",
		"no_exe": "LastLight.exe isn't in this folder.", "no_pck": "LastLight.pck is missing beside LastLight.exe."}[why]
	_folder_status.add_theme_color_override("font_color", GREEN if why == "" else RED)
	_log("INSTALL dir=%s check=%s version=%s" % [game_dir, why if why != "" else "ok", installed if installed != "" else "-"])


## Chooses the game folder (Settings), remembered for next time.
func set_game_folder(dir: String) -> void:
	game_dir = dir
	var cfg := ConfigFile.new()
	cfg.load(CONFIG)
	cfg.set_value("game", "folder", dir)
	cfg.save(CONFIG)
	_refresh_install()
	if not latest.is_empty():
		_decide()   # (the update status depends on the installed version)
	else:
		_apply_state()


# ---------- The latest version ----------

func check_for_update() -> void:
	if updater != null and updater.busy:
		return
	latest = {}
	signature_verified = false
	_manifest_bytes = PackedByteArray()
	if manifest_url == "":
		_set_state("not_configured", "The update server isn't set up yet.")
		return
	var why := Manifest.check_url(manifest_url, PackedStringArray([_host_of(manifest_url)]), dev)
	if why != "":
		_set_state("invalid_manifest", "The update address must use HTTPS (%s)." % why)
		return
	_set_state("checking", "Checking for updates...")
	_http.cancel_request()
	var err := _http.request(manifest_url, PackedStringArray(["Accept: application/json"]))
	if err != OK:
		_set_state("server_unavailable", "Couldn't reach the update server.")


func _on_manifest(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_set_state("server_unavailable", "Couldn't reach the update server (%s)." % (("HTTP %d" % code) if result == HTTPRequest.RESULT_SUCCESS else _result_name(result)))
		return
	_manifest_bytes = body
	var parsed := Manifest.parse(body.get_string_from_utf8(), allowed_hosts, dev)
	if not parsed["ok"]:
		_set_state("invalid_manifest", "The update information was not valid (%s)." % parsed["error"])
		return
	latest = parsed["manifest"]
	if require_signature or _public_key() != "":
		_sig_http.cancel_request()
		if _sig_http.request(manifest_url + ".sig") != OK:
			_set_state("signature_failed", "Couldn't fetch the update's signature.")
		return
	_decide()


## The production public keys this launcher trusts: key_id -> PEM (from PUBLIC_KEYS).
## Tests may replace it (scripts only; nothing from the command line).
var production_keys: Dictionary = {}
## Debug builds in --dev only: a test public key (--public-key=<file>, or set by tests).
var test_public_key := ""
var signature_problem := ""   # why the last signature wasn't accepted (tests, messages)


func _load_production_keys() -> void:
	production_keys = {}
	for path in PUBLIC_KEYS:
		if FileAccess.file_exists(path):
			var pem := FileAccess.get_file_as_string(path)
			var id := Manifest.key_id(pem)
			if id != "":
				production_keys[id] = pem


func _test_key() -> String:
	if not dev:
		return ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--public-key="):
			return FileAccess.get_file_as_string(a.trim_prefix("--public-key="))
	return test_public_key


## Any key at all to check signatures with (else signatures aren't even fetched).
func _public_key() -> String:
	if not production_keys.is_empty():
		return production_keys.values()[0]
	return _test_key()


## Decides whether a manifest's signature is acceptable. A release build (or debug
## without --dev): only "production" manifests, naming a production key this
## launcher embeds, verified with that key. Debug --dev: also "test" manifests (or
## legacy ones without a signing block) verified with the test key.
func check_signature(manifest_bytes: PackedByteArray, sig_b64: String, m: Dictionary) -> String:
	var s: Dictionary = m.get("signing", {})
	if s.is_empty():
		if dev and _test_key() != "" and Manifest.signature_ok(manifest_bytes, sig_b64, _test_key()):
			return ""
		return "unsigned_metadata"
	if s["environment"] == "production":
		var pem: String = production_keys.get(s["key_id"], "")
		if pem == "":
			return "unknown_key"
		return "" if Manifest.signature_ok(manifest_bytes, sig_b64, pem) else "bad_signature"
	# "test"
	if not dev:
		return "test_signed"
	var tk := _test_key()
	if tk == "" or Manifest.key_id(tk) != s["key_id"]:
		return "unknown_key"
	if production_keys.has(s["key_id"]):
		return "production_key_used_for_test"
	return "" if Manifest.signature_ok(manifest_bytes, sig_b64, tk) else "bad_signature"


func _on_signature(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	signature_problem = "no_signature" if result != HTTPRequest.RESULT_SUCCESS or code != 200 else check_signature(_manifest_bytes, body.get_string_from_utf8(), latest)
	signature_verified = signature_problem == ""
	if signature_problem != "":
		_log("SIGNATURE refused %s" % signature_problem)
	if not signature_verified and require_signature:
		latest = {}
		_set_state("signature_failed", "This update was signed with a test key, not Last Light's release key. It was ignored." if signature_problem == "test_signed" \
			else "The update information isn't signed by Last Light. It was ignored.")
		return
	_decide()


func _decide() -> void:
	if VersionUtil.compare(launcher_version, str(latest["min_launcher"])) < 0:
		_set_state("launcher_too_old", "Version %s needs a newer launcher (%s or later). Download the new launcher." % [latest["version"], latest["min_launcher"]])
	elif installed == "":
		_set_state("no_game", "Latest is %s. Choose the game folder in Settings." % latest["version"])
	elif VersionUtil.compare(installed, str(latest["version"])) < 0:
		_set_state("update_available", "Version %s is available." % latest["version"])
	else:
		_set_state("up_to_date", "You have the latest version.")


func _set_state(s: String, text: String) -> void:
	state = s
	detail = text
	_apply_state()
	_log("STATE %s installed=%s latest=%s | %s" % [s, installed if installed != "" else "-", latest.get("version", "-"), text])


func _apply_state() -> void:
	if _status_label == null:
		return
	_latest_label.text = str(latest.get("version", "unknown")) if not latest.is_empty() else ("checking..." if state == "checking" else "unknown")
	_status_label.text = detail
	_status_label.add_theme_color_override("font_color", {"up_to_date": GREEN, "update_available": GOLD, "checking": DIM}.get(state, RED))
	if latest.is_empty():
		_notes_title.text = "Release notes"
		_notes.text = "No release notes yet." if state != "checking" else "..."
	else:
		_notes_title.text = "What's new in %s  (%s)" % [latest["version"], latest["released"]]
		_notes.text = str(latest["notes"]) if str(latest["notes"]) != "" else "No notes for this release."
	_update_buttons()


# ---------- Play ----------

func game_is_running() -> bool:
	return (game_pid > 0 and OS.is_process_running(game_pid)) or GameInstall.game_running_elsewhere()


## Starts LastLight.exe from the game folder: never anything else, never twice.
func play() -> void:
	if _play_cooldown > 0.0:
		return
	var why := GameInstall.check_folder(game_dir)
	if why != "":
		_show_message("Can't start Last Light", {"no_folder": "Choose the game folder in Settings first.",
			"no_exe": "LastLight.exe wasn't found in:\n%s\n\nChoose the right folder in Settings." % game_dir,
			"no_pck": "LastLight.pck is missing beside LastLight.exe in:\n%s\n\nThe game needs both files." % game_dir}[why])
		_log("PLAY refused %s" % why)
		return
	if game_is_running():
		_show_message("Last Light is running", "Last Light is already running.")
		_log("PLAY refused already_running")
		return
	var pid := OS.create_process(GameInstall.exe_path(game_dir), PackedStringArray())
	if pid <= 0:
		_show_message("Can't start Last Light", "Windows couldn't start LastLight.exe.")
		_log("PLAY failed")
		return
	game_pid = pid
	_play_cooldown = 3.0
	_log("PLAY started pid=%d" % pid)


func _on_update_pressed() -> void:
	if updater.busy:
		updater.cancel()
		return
	start_update()


## Downloads, checks and installs the latest version (step 2). Returns "" if started,
## else why not.
func start_update() -> String:
	if state != "update_available" or latest.is_empty():
		return "no_update"
	var why: String = updater.start(latest, game_dir, signature_verified, allowed_hosts, dev)
	if why != "":
		_show_message("Can't update", {
			"busy": "An update is already in progress.",
			"unsigned": "This update's release information isn't signed by Last Light, so it can't be installed.",
			"no_game": "Choose the game folder in Settings first.",
			"host_not_allowed": "The update would come from a server that isn't approved, so it wasn't downloaded.",
			"game_running": "Last Light is running. Close the game, then press Update again.",
			"no_space": updater.get("_last_space_message"),
			"recovery_pending": "An earlier update was interrupted. Restart the launcher so it can put that right first.",
			"download_failed": "The download couldn't start."}.get(why, why))
		_log("UPDATE refused %s" % why)
		return why
	_progress.value = 0
	_update_buttons()
	return ""


func _on_update_progress(p: String, done: int, total: int, speed: float) -> void:
	if p == "download":
		var pct := 100.0 * float(done) / maxf(float(total), 1.0)
		_progress.value = pct
		_progress_label.text = "Downloading %s  ·  %s of %s  ·  %s/s  ·  %d%%" % [latest.get("version", ""), _mb(done), _mb(total), _mb(int(speed)), int(pct)]
	elif p == "verify":
		_progress.value = 100
		_progress_label.text = "Checking the download (SHA-256) and the files inside..."
	elif p == "install":
		_progress.value = 100
		_progress_label.text = "Installing: backing up your current version, then replacing LastLight.exe and LastLight.pck..."
	_progress_label.add_theme_color_override("font_color", TEXT)


func _on_update_finished(ok: bool, outcome: String, message: String) -> void:
	last_outcome = outcome
	_progress_label.text = message.split("\n")[0]
	_progress_label.add_theme_color_override("font_color", GREEN if ok else (DIM if outcome == "cancelled" else RED))
	if not ok:
		_progress.value = 0
	_refresh_install()
	if not latest.is_empty():
		_decide()
	if ok:
		_status_label.text = "Updated to %s. Ready to play." % installed
	elif outcome != "cancelled":
		_show_message("Update not installed" if outcome != "rolled_back" else "Update failed: previous version restored", message)
	_update_buttons()


static func _mb(b: int) -> String:
	return "%.1f MB" % (float(b) / 1048576.0)


func _update_buttons() -> void:
	if _play == null:
		return
	var running := game_pid > 0
	var updating: bool = updater != null and updater.busy
	_play.disabled = running or _play_cooldown > 0.0 or updating
	_play.text = "Playing..." if running else "Play"
	if updating:
		_update.text = "Installing..." if updater.phase == "install" else "Cancel"
		_update.disabled = updater.phase == "install"
	else:
		_update.disabled = state != "update_available" or running
		if state == "update_available":
			var failed_before := last_outcome not in ["", "installed", "cancelled"]
			_update.text = "Retry update" if failed_before else "Update to %s" % latest.get("version", "")
		else:
			_update.text = "Up to date" if state == "up_to_date" else "Update"
	_check.disabled = state == "checking" or updating
	_settings_btn.disabled = updating


# ---------- The window ----------

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.13, 0.1, 0.07))
	grad.set_color(1, Color(0.03, 0.025, 0.02))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.25)
	gt.fill_to = Vector2(1.1, 1.1)
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	margin.add_child(col)
	# The title.
	var title := Label.new()
	title.text = "LAST LIGHT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", TITLE_FONT)
	title.add_theme_font_size_override("font_size", 54)
	title.add_theme_color_override("font_color", GOLD)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("shadow_offset_y", 3)
	col.add_child(title)
	var sub := Label.new()
	sub.text = "Launcher  ·  version %s" % launcher_version + ("   ·   TEST MODE (test keys, local servers)" if dev else "")
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", DIM)
	col.add_child(sub)
	# Versions and status | release notes.
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)
	var left := _frame()
	left.custom_minimum_size = Vector2(300, 0)
	row.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	left.add_child(lv)
	lv.add_child(_heading("Your game"))
	_installed_label = _value_row(lv, "Installed")
	_latest_label = _value_row(lv, "Latest")
	var sep := HSeparator.new()
	lv.add_child(sep)
	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 17)
	lv.add_child(_status_label)
	var right := _frame()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	right.add_child(rv)
	_notes_title = _heading("Release notes")
	rv.add_child(_notes_title)
	_notes = RichTextLabel.new()
	_notes.bbcode_enabled = false   # (notes are shown as plain text, never markup)
	_notes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_notes.add_theme_color_override("default_color", TEXT)
	_notes.selection_enabled = true
	rv.add_child(_notes)
	# The progress area (downloads: a later step).
	var prog := VBoxContainer.new()
	col.add_child(prog)
	_progress_label = Label.new()
	_progress_label.text = "Downloads will show their progress here."
	_progress_label.add_theme_color_override("font_color", DIM)
	prog.add_child(_progress_label)
	_progress = ProgressBar.new()
	_progress.custom_minimum_size = Vector2(0, 14)
	_progress.show_percentage = false
	_progress.value = 0
	var fill := StyleBoxFlat.new()
	fill.bg_color = GOLD.darkened(0.15)
	var under := StyleBoxFlat.new()
	under.bg_color = Color(0.05, 0.04, 0.03, 0.9)
	under.border_color = FRAME_LINE
	under.set_border_width_all(1)
	_progress.add_theme_stylebox_override("fill", fill)
	_progress.add_theme_stylebox_override("background", under)
	prog.add_child(_progress)
	# The buttons.
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	col.add_child(buttons)
	_settings_btn = _button("Settings", _toggle_settings)
	buttons.add_child(_settings_btn)
	_check = _button("Check again", check_for_update)
	buttons.add_child(_check)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(spacer)
	_update = _button("Update", _on_update_pressed)
	buttons.add_child(_update)
	_play = _button("Play", play, true)
	buttons.add_child(_play)
	# Settings: the game folder, over the window (dimmed behind).
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.6)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.visible = false
	add_child(_dim)
	_settings = _frame()
	_settings.visible = false
	_settings.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_settings.custom_minimum_size = Vector2(620, 0)
	_settings.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_settings.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_settings)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 10)
	_settings.add_child(sv)
	sv.add_child(_heading("Settings  ·  Game folder"))
	var help := Label.new()
	help.text = "The folder that holds LastLight.exe and LastLight.pck."
	help.add_theme_color_override("font_color", DIM)
	sv.add_child(help)
	_folder_label = Label.new()
	_folder_label.add_theme_color_override("font_color", TEXT)
	_folder_label.clip_text = true
	sv.add_child(_folder_label)
	_folder_status = Label.new()
	sv.add_child(_folder_status)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 12)
	sv.add_child(srow)
	srow.add_child(_button("Choose folder...", func() -> void: _dialog.popup_centered_ratio(0.7)))
	var sspace := Control.new()
	sspace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow.add_child(sspace)
	srow.add_child(_button("Close", _toggle_settings))
	_dialog = FileDialog.new()
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.use_native_dialog = true
	_dialog.title = "Choose the folder with LastLight.exe"
	_dialog.dir_selected.connect(set_game_folder)
	add_child(_dialog)
	_message = AcceptDialog.new()
	var th := Theme.new()
	var win := StyleBoxFlat.new()
	win.bg_color = Color(0.07, 0.055, 0.04)
	win.border_color = FRAME_LINE
	win.set_border_width_all(2)
	win.expand_margin_top = 28
	win.border_width_top = 30
	win.set_corner_radius_all(5)
	th.set_stylebox("embedded_border", "Window", win)
	th.set_stylebox("embedded_unfocused_border", "Window", win)
	th.set_color("title_color", "Window", GOLD)
	th.set_font("title_font", "Window", TITLE_FONT)
	var body := StyleBoxFlat.new()
	body.bg_color = Color(0.07, 0.055, 0.04)
	body.set_content_margin_all(14)
	th.set_stylebox("panel", "AcceptDialog", body)
	th.set_color("font_color", "Label", TEXT)
	_message.theme = th
	add_child(_message)
	_http = HTTPRequest.new()
	_http.timeout = 10.0
	_http.body_size_limit = Manifest.MAX_BYTES
	_http.request_completed.connect(_on_manifest)
	add_child(_http)
	_sig_http = HTTPRequest.new()
	_sig_http.timeout = 10.0
	_sig_http.body_size_limit = 4096
	_sig_http.request_completed.connect(_on_signature)
	add_child(_sig_http)
	updater = Updater.new()
	updater.running_fn = game_is_running
	updater.progress.connect(_on_update_progress)
	updater.finished.connect(_on_update_finished)
	add_child(updater)


func _toggle_settings() -> void:
	_settings.visible = not _settings.visible
	_dim.visible = _settings.visible


func _frame() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = FRAME_BG
	sb.border_color = FRAME_LINE
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(16)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 8
	p.add_theme_stylebox_override("panel", sb)
	return p


func _heading(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", TITLE_FONT)
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", GOLD)
	return l


func _value_row(parent: Control, name: String) -> Label:
	var h := HBoxContainer.new()
	parent.add_child(h)
	var k := Label.new()
	k.text = name
	k.custom_minimum_size = Vector2(110, 0)
	k.add_theme_color_override("font_color", DIM)
	h.add_child(k)
	var v := Label.new()
	v.add_theme_font_override("font", TITLE_FONT)
	v.add_theme_font_size_override("font_size", 22)
	v.add_theme_color_override("font_color", TEXT)
	h.add_child(v)
	return v


func _button(text: String, on_press: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150 if primary else 130, 46 if primary else 40)
	b.add_theme_font_override("font", TITLE_FONT)
	b.add_theme_font_size_override("font_size", 22 if primary else 16)
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		var base := Color(0.36, 0.25, 0.12) if primary else Color(0.16, 0.12, 0.08)
		sb.bg_color = {"normal": base, "hover": base.lightened(0.15), "pressed": base.darkened(0.2),
			"disabled": Color(0.1, 0.08, 0.06), "focus": base}[st]
		sb.border_color = GOLD if primary and st != "disabled" else FRAME_LINE
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(5)
		if st == "focus":
			sb.draw_center = false
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_color_override("font_color", GOLD if primary else TEXT)
	b.add_theme_color_override("font_disabled_color", DIM.darkened(0.3))
	b.pressed.connect(on_press)
	return b


func _show_message(title_text: String, text: String) -> void:
	_message.title = title_text
	_message.dialog_text = text
	_message.popup_centered()
	_log("MESSAGE %s: %s" % [title_text, text.replace("\n", " ")])


static func _host_of(url: String) -> String:
	return url.trim_prefix("https://").split("/")[0].split(":")[0].to_lower()


static func _result_name(r: int) -> String:
	return {HTTPRequest.RESULT_CANT_CONNECT: "can't connect", HTTPRequest.RESULT_CANT_RESOLVE: "unknown host",
		HTTPRequest.RESULT_TIMEOUT: "timed out", HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: "TLS error",
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED: "too large"}.get(r, "error %d" % r)


func _log(s: String) -> void:
	print("LAUNCHER " + s)
