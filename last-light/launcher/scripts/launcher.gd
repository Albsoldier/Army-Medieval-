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
const TITLE_FONT = preload("res://fonts/Cinzel-Bold.ttf")

const GOLD := Color(0.9, 0.78, 0.52)
const TEXT := Color(0.95, 0.92, 0.86)
const DIM := Color(0.68, 0.64, 0.57)
const RED := Color(0.95, 0.42, 0.34)
const GREEN := Color(0.62, 0.86, 0.5)
const FRAME_BG := Color(0.085, 0.068, 0.05, 0.94)
const FRAME_LINE := Color(0.48, 0.36, 0.2, 0.95)
const CONFIG := "user://launcher.cfg"
const PUBLIC_KEY := "res://keys/manifest_public.pem"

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
			dev = true
		elif a == "--require-signature":
			require_signature = true
	DisplayServer.window_set_min_size(Vector2i(800, 500))
	_build_ui()
	var cfg := ConfigFile.new()
	cfg.load(CONFIG)
	game_dir = GameInstall.find_folder(str(cfg.get_value("game", "folder", "")))
	_refresh_install()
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
	latest = {}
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
	if require_signature:
		_sig_http.cancel_request()
		if _sig_http.request(manifest_url + ".sig") != OK:
			_set_state("signature_failed", "Couldn't fetch the update's signature.")
		return
	_decide()


func _on_signature(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var key := FileAccess.get_file_as_string(PUBLIC_KEY) if FileAccess.file_exists(PUBLIC_KEY) else ""
	for a in OS.get_cmdline_user_args():   # (tests: a key from elsewhere)
		if a.begins_with("--public-key="):
			key = FileAccess.get_file_as_string(a.trim_prefix("--public-key="))
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not Manifest.signature_ok(_manifest_bytes, body.get_string_from_utf8(), key):
		latest = {}
		_set_state("signature_failed", "The update information isn't signed by Last Light. It was ignored.")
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
	_show_message("Updates", "Version %s is ready to download.\n\nDownloading and installing updates comes in the next launcher step. Until then, get the new version from the Last Light release page." % latest.get("version", "?"))


func _update_buttons() -> void:
	if _play == null:
		return
	var running := game_pid > 0
	_play.disabled = running or _play_cooldown > 0.0
	_play.text = "Playing..." if running else "Play"
	_update.disabled = state != "update_available" or running
	_update.text = ("Update to %s" % latest.get("version", "")) if state == "update_available" else "Up to date" if state == "up_to_date" else "Update"
	_check.disabled = state == "checking"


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
	sub.text = "Launcher  ·  version %s" % launcher_version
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
