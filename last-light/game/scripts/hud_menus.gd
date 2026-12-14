## Phase 8E (GRAPHICS_PHASE_8E_MENUS_SETTINGS.md): the title screen, pause
## menu, settings, save screen and confirmations, in the leather, iron and
## gold of the HUD (hud_draw.gd).
##
## Presentation only. Each screen is a model from main.gd (the island, the
## save's own fields, the settings' current values) and every button sends an
## action back to main.gd, which calls the function the old dialogs called:
## save_game(), audio.set_sound(), ambience.set_volume_db(),
## set_atmosphere_light(), _open_account(), the start-over flow...
##
## Mouse and keyboard: Up/Down (or Tab) move between the buttons, Left/Right
## change a setting or a slider, Enter or Space choose, Esc goes back. Keys
## that reach this screen never reach the game behind it.
extends "res://scripts/hud_draw.gd"

const EMBER := Color(1.0, 0.55, 0.2)
const ROW := 46.0

var screen := ""
var model: Dictionary = {}
var focus := 0
var tab := "audio"
var message := ""
var message_ok := true
var name_edit: LineEdit
## MP3: the text field of the multiplayer screens (a lobby's name, an invitation).
var field_edit: LineEdit

var _items: Array = []   # focusable, in order: [Rect2, action, kind ("button", "toggle", "slider", "tab"), enabled]
var _slider: Dictionary = {}   # action -> [Rect2, min, max]


func _init() -> void:
	super()
	focus_mode = Control.FOCUS_NONE
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Your name"
	name_edit.max_length = 20
	name_edit.visible = false
	name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_edit.add_theme_font_size_override("font_size", 16)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.04, 0.03, 0.95)
	sb.border_color = Color(0.62, 0.48, 0.26)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.set_content_margin_all(8)
	name_edit.add_theme_stylebox_override("normal", sb)
	var sf := sb.duplicate() as StyleBoxFlat
	sf.border_color = GOLD
	sf.set_border_width_all(2)
	name_edit.add_theme_stylebox_override("focus", sf)
	name_edit.add_theme_color_override("font_color", TEXT)
	name_edit.add_theme_color_override("font_placeholder_color", DIM)
	name_edit.text_submitted.connect(func(_t): _send("begin"))
	add_child(name_edit)
	field_edit = name_edit.duplicate() as LineEdit
	field_edit.placeholder_text = ""
	field_edit.max_length = 40
	field_edit.text_submitted.connect(func(_t): _send(str(model.get("field", {}).get("submit", "back"))))
	add_child(field_edit)


## Shows a screen. `keep_focus` keeps the highlighted button (a screen
## refreshed after a toggle); otherwise the first button is highlighted.
func open(p_screen: String, m: Dictionary, action: Callable, keep_focus := false) -> void:
	on_action = action
	if p_screen != screen or not keep_focus:
		focus = int(m.get("focus", 0))
		if p_screen != screen:
			message = str(m.get("message", ""))
			message_ok = bool(m.get("message_ok", true))
	screen = p_screen
	model = m
	name_edit.visible = screen == "title" and bool(m.get("ask_name", false))
	if name_edit.visible and keep_focus == false:
		name_edit.text = ""
		name_edit.grab_focus.call_deferred()
	elif not name_edit.visible:
		name_edit.release_focus()
	# MP3: a field on a multiplayer screen (kept as typed while the screen refreshes).
	var fd: Dictionary = m.get("field", {}) if screen == "mp" else {}
	field_edit.visible = not fd.is_empty()
	if field_edit.visible and not keep_focus:
		field_edit.placeholder_text = str(fd.get("placeholder", ""))
		field_edit.max_length = int(fd.get("max", 40))
		field_edit.text = str(fd.get("text", ""))
		field_edit.grab_focus.call_deferred()
	elif not field_edit.visible:
		field_edit.release_focus()
	queue_redraw()


func set_message(text: String, ok := true) -> void:
	message = text
	message_ok = ok
	queue_redraw()


func _send(action: String) -> void:
	if on_action.is_valid():
		on_action.call(action)


# ---------- Drawing ----------

func _draw() -> void:
	draws += 1
	_regions.clear()
	_items.clear()
	_slider.clear()
	if screen == "":
		return
	var vp := size
	# The world behind, darkened (more on the title screen, to read the title).
	# (drawn at once: the panels' frames go over it, then the queued contents)
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.02, 0.015, 0.01, 0.72 if screen == "title" else 0.5))
	draw_rect(Rect2(0, 0, vp.x, vp.y * 0.22), Color(0, 0, 0, 0.25))
	draw_rect(Rect2(0, vp.y * 0.82, vp.x, vp.y * 0.18), Color(0, 0, 0, 0.25))
	match screen:
		"title":
			_title_screen(vp)
		"pause":
			_pause(vp)
		"settings":
			_settings(vp)
		"saves":
			_saves(vp)
		"confirm":
			_confirm(vp)
		"mp":
			_mp_screen(vp)
		"lobby":
			_lobby(vp)
	focus = clampi(focus, 0, maxi(_items.size() - 1, 0))
	if not _items.is_empty():
		var f: Rect2 = _items[focus][0]
		_outline(f.grow(2), GOLD, 2.0)
	_flush()


## A panel centred at x, from y, with the frame drawn now (behind the queue).
func _panel(vp: Vector2, w: float, h: float, top := -1.0) -> Rect2:
	var y := (vp.y - h) * 0.5 if top < 0.0 else top
	var r := Rect2(round((vp.x - w) * 0.5), round(y), w, h)
	_draw_frame(r, 0.94)
	return r


func _header(r: Rect2, title: String, sub := "") -> float:
	_text(_title, Vector2(r.position.x + 22, r.position.y + 42), title, 24, GOLD)
	var y := r.position.y + 54.0
	if sub != "":
		_text(_font, Vector2(r.position.x + 22, r.position.y + 66), _fit(sub, r.size.x - 44, 12), 12, DIM)
		y += 18
	_rect(Rect2(r.position.x + 18, y, r.size.x - 36, 1), LINE)
	return y + 12


## A menu button: icon, label, detail on the right. Focusable.
func _item(r: Rect2, icon: String, label: String, detail: String, action: String, enabled := true, danger := false) -> void:
	var i := _items.size()
	var hover: bool = _regions.size() == _hover
	_items.append([r, action, "button", enabled])
	_regions.append([r, "do" if enabled else "none", action, detail if detail != "" else label])
	var bg := Color(0.16, 0.11, 0.06, 0.95) if (i == focus or hover) and enabled else Color(0.09, 0.07, 0.05, 0.9)
	_rect(r, bg)
	_outline(r, Color(0.45, 0.35, 0.2) if enabled else Color(0.25, 0.2, 0.14), 1.0)
	if icon != "":
		_icon(icon, Rect2(r.position + Vector2(12, (r.size.y - 24) * 0.5), Vector2(24, 24)), Color.WHITE if enabled else Color(1, 1, 1, 0.4))
	var col := (RED if danger else TEXT) if enabled else DIM
	_text(_title, Vector2(r.position.x + 46, r.position.y + r.size.y * 0.5 + 6), label, 15, col)
	if detail != "":
		var lw := _title.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var dw := r.size.x - 46 - lw - 26
		_text(_font, Vector2(r.end.x - 12 - dw, r.position.y + r.size.y * 0.5 + 4), _fit(detail, dw, 11), 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, dw)


func _message(at: Vector2, w: float) -> void:
	if message != "":
		_text(_font, at, _fit(message, w, 13), 13, GREEN if message_ok else RED, HORIZONTAL_ALIGNMENT_CENTER, w)


func _hint(r: Rect2, text: String) -> void:
	_text(_font, Vector2(r.position.x, r.end.y - 12), text, 11, DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


# ---------- The title screen ----------

func _title_screen(vp: Vector2) -> void:
	var cx := vp.x * 0.5
	var ty := vp.y * 0.5 - 168.0
	var t := "LAST LIGHT"
	var tw := _title.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 68).x
	# A faint ember glow behind the gold letters (drawn once, no animation).
	for o in [Vector2(-2, 0), Vector2(2, 0), Vector2(0, -2), Vector2(0, 2)]:
		_text(_title, Vector2(cx - tw * 0.5, ty) + o, t, 68, Color(EMBER.r, EMBER.g, EMBER.b, 0.22))
	_text(_title, Vector2(cx - tw * 0.5, ty), t, 68, GOLD)
	# The opening words, wrapped and centred under the title.
	_text_q.append([_font, Vector2(cx - 320, ty + 30), str(model.get("subtitle", "")), HORIZONTAL_ALIGNMENT_CENTER, 640.0, 15, TEXT, true])
	var rows: Array = model.get("items", [])
	var ask: bool = model.get("ask_name", false)
	var h := 32.0 + rows.size() * (ROW + 8) + (74.0 if ask else 0.0) + 40.0
	var r := _panel(vp, 420, h, vp.y * 0.5 - 92.0)
	var y := r.position.y + 18
	if ask:
		_text(_font, Vector2(r.position.x, y + 14), str(model.get("ask_text", "What should the island remember you as?")), 13, TEXT, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		name_edit.position = Vector2(r.position.x + 40, y + 26)
		name_edit.size = Vector2(r.size.x - 80, 38)
		y += 74
	for it in rows:
		_item(Rect2(r.position.x + 18, y, r.size.x - 36, ROW), str(it.get("icon", "")), str(it["label"]), str(it.get("detail", "")),
			str(it["action"]), bool(it.get("enabled", true)), bool(it.get("danger", false)))
		y += ROW + 8
	_message(Vector2(r.position.x, y + 14), r.size.x)
	_hint(r, "Arrow keys  choose   ·   Enter  select")


# ---------- MP3: multiplayer ----------

## The width of a panel: as asked, but never wider than the screen allows (phones).
func _fit_w(vp: Vector2, want: float) -> float:
	return minf(want, vp.x - 24.0)


## A multiplayer screen: the menu, creating a lobby, joining by invitation, the
## lobby browser, a lobby's settings. model: title, subtitle, field?, info?
## (lines), items (buttons, as on the title screen), message.
func _mp_screen(vp: Vector2) -> void:
	var rows: Array = model.get("items", [])
	var info: Array = model.get("info", [])
	var has_field: bool = field_edit.visible
	var row_h := ROW if vp.y >= 560.0 else 38.0
	var h := 96.0 + (58.0 if has_field else 0.0) + info.size() * 22.0 + rows.size() * (row_h + 6) + 56.0
	var r := _panel(vp, _fit_w(vp, 560), minf(h, vp.y - 16), maxf(8.0, (vp.y - h) * 0.5))
	var y := _header(r, str(model.get("title", "Multiplayer")), str(model.get("subtitle", "")))
	if has_field:
		var fd: Dictionary = model.get("field", {})
		_text(_font, Vector2(r.position.x + 22, y + 12), str(fd.get("label", "")), 12, DIM)
		field_edit.position = Vector2(r.position.x + 22, y + 18)
		field_edit.size = Vector2(r.size.x - 44, 36)
		y += 58
	for line in info:
		_text(_font, Vector2(r.position.x + 22, y + 14), _fit(str(line), r.size.x - 44, 13), 13, TEXT)
		y += 22
	for it in rows:
		_item(Rect2(r.position.x + 18, y, r.size.x - 36, row_h), str(it.get("icon", "")), str(it["label"]), str(it.get("detail", "")),
			str(it["action"]), bool(it.get("enabled", true)), bool(it.get("danger", false)))
		y += row_h + 6
	_message(Vector2(r.position.x, y + 14), r.size.x)
	_hint(r, str(model.get("hint", "Arrow keys  choose   ·   Enter  select   ·   Esc  back")))


## A small button (a player's row: remove, make host). Focusable.
func _small(r: Rect2, label: String, action: String, danger := false) -> void:
	var hover: bool = _regions.size() == _hover
	var i := _items.size()
	_items.append([r, action, "button", true])
	_regions.append([r, "do", action, label])
	_rect(r, Color(0.16, 0.11, 0.06, 0.95) if i == focus or hover else Color(0.09, 0.07, 0.05, 0.9))
	_outline(r, Color(0.45, 0.35, 0.2), 1.0)
	_text(_font, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + 4), label, 11, RED if danger else TEXT, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


## The party: who is in the lobby (host, ready, away), its invitation, and what
## you can do (ready, start, the host's controls). Two columns on a short, wide
## screen (a phone held sideways), one otherwise.
func _lobby(vp: Vector2) -> void:
	var players: Array = model.get("players", [])
	var wide := vp.x > vp.y * 1.45 and vp.y < 620.0
	var row_h := 30.0 if vp.y < 620.0 else 36.0
	var btn_h := 36.0 if vp.y < 620.0 else 42.0
	var w := _fit_w(vp, 860.0 if wide else 600.0)
	var buttons: Array = model.get("buttons", [])
	var list_h := players.size() * (row_h + 4)
	var controls_h := 64.0 + ceili(buttons.size() / 2.0) * (btn_h + 6)
	var h := (86.0 + maxf(list_h + 30, controls_h) + 48.0) if wide else (86.0 + list_h + 30 + controls_h + 48.0)
	h = minf(h, vp.y - 12)
	var r := _panel(vp, w, h, maxf(6.0, (vp.y - h) * 0.5))
	var y := _header(r, str(model.get("name", "Lobby")), str(model.get("subtitle", "")))
	var left := Rect2(r.position.x + 18, y, (r.size.x - 54) * 0.55 if wide else r.size.x - 36, 0)
	var right_x := left.end.x + 18 if wide else left.position.x
	var right_w := r.size.x - 36 - left.size.x - 18 if wide else left.size.x
	# (The main buttons first: they come first for the arrow keys and Enter, so
	# Enter means Ready or Start, never a player's Remove.)
	# The invitation and the buttons.
	var cy0 := y + 14.0 if wide else y + 20 + players.size() * (row_h + 4) + 10.0
	var inv := str(model.get("invite", ""))
	_text(_font, Vector2(right_x, cy0), str(model.get("invite_label", "Invitation")), 12, DIM)
	_text(_title, Vector2(right_x, cy0 + 24), inv if inv != "" else "No invitation", 18 if right_w > 330 else 15, GOLD if inv != "" else DIM)
	var by := cy0 + 40.0
	var bw := (right_w - 6) * 0.5
	for i in buttons.size():
		var b: Dictionary = buttons[i]
		var br := Rect2(right_x + (i % 2) * (bw + 6), by + floori(i / 2.0) * (btn_h + 6), bw, btn_h)
		_item(br, str(b.get("icon", "")), str(b["label"]), "", str(b["action"]), bool(b.get("enabled", true)), bool(b.get("danger", false)))
	# Players.
	_text(_font, Vector2(left.position.x, y + 12), str(model.get("count_text", "")), 12, DIM)
	var py := y + 20
	for p in players:
		var row := Rect2(left.position.x, py, left.size.x, row_h)
		_rect(row, Color(0.2, 0.15, 0.08, 0.55) if p.get("you", false) else Color(0.07, 0.055, 0.04, 0.75))
		_outline(row, LINE, 1.0)
		var cy := row.position.y + row_h * 0.5 + 5
		_text(_title, Vector2(row.position.x + 8, cy), str(p.get("n", "")), 14, GOLD)
		var name := str(p.get("name", "")) + ("  (you)" if p.get("you", false) else "")
		_text(_title, Vector2(row.position.x + 30, cy), _fit(name, row.size.x * 0.42, 14), 14, TEXT if not p.get("away", false) else DIM)
		var tags := PackedStringArray()
		if p.get("host", false):
			tags.append("Host")
		if p.get("away", false):
			tags.append("Away")
		elif model.get("playing", false):
			tags.append("Playing")
		elif not p.get("host", false):   # (the host starts it: no need to be ready)
			tags.append("Ready" if p.get("ready", false) else "Not ready")
		var tag_col := DIM if p.get("away", false) else (GREEN if p.get("ready", false) or model.get("playing", false) else GOLD)
		var tx := row.position.x + 30 + row.size.x * 0.42 + 6
		_text(_font, Vector2(tx, cy - 1), " · ".join(tags), 12, tag_col)
		# Buttons on the row, from the right: the host's Remove and Host, then (MP7,
		# in a game under way, with someone here) Trade and Give.
		var row_buttons := []
		if model.get("is_host", false) and not p.get("you", false):
			row_buttons.append(["Host", "lb_host:%d" % int(p.get("n", 0)), false])
			row_buttons.append(["Remove", "lb_kick:%d" % int(p.get("n", 0)), true])
		if model.get("trade", false) and model.get("playing", false) and not p.get("you", false) and not p.get("away", false):
			row_buttons.append(["Give", "lb_give:%d" % int(p.get("n", 0)), false])
			row_buttons.append(["Trade", "lb_trade:%d" % int(p.get("n", 0)), false])
		_text(_font, Vector2(tx, cy - 1), str(p.get("tag", "")), 10, DIM, HORIZONTAL_ALIGNMENT_RIGHT, row.end.x - tx - (row_buttons.size() * 56 + 6 if not row_buttons.is_empty() else 8))
		for i in row_buttons.size():
			var b: Array = row_buttons[i]
			_small(Rect2(row.end.x - 56 * (i + 1), row.position.y + 4, 52, row_h - 8), str(b[0]), str(b[1]), bool(b[2]))
		py += row_h + 4
	_message(Vector2(r.position.x, r.end.y - 34), r.size.x)
	_hint(r, str(model.get("hint", "Arrow keys  choose   ·   Enter  select")))


# ---------- The pause menu ----------

func _pause(vp: Vector2) -> void:
	var rows: Array = model.get("items", [])
	var h := 96.0 + rows.size() * (ROW + 8) + 52.0
	var r := _panel(vp, 460, h)
	var y := _header(r, "Paused", str(model.get("subtitle", "")))
	for it in rows:
		_item(Rect2(r.position.x + 18, y, r.size.x - 36, ROW), str(it.get("icon", "")), str(it["label"]), str(it.get("detail", "")),
			str(it["action"]), bool(it.get("enabled", true)), bool(it.get("danger", false)))
		y += ROW + 8
	_message(Vector2(r.position.x, y + 12), r.size.x)
	_hint(r, "The game is paused   ·   Esc  resume   ·   Arrow keys and Enter  choose")


# ---------- Settings ----------

func _settings(vp: Vector2) -> void:
	var r := _panel(vp, 620, 470)
	var y := _header(r, "Settings", "Changes apply at once and are remembered in this browser.")
	# Tabs.
	var tabs := [["audio", "Sound", "m_horn"], ["graphics", "Graphics", "lantern"], ["controls", "Controls", "hands"]]
	var tx := r.position.x + 18
	var tw := (r.size.x - 36 - 16) / 3.0
	for tb in tabs:
		var tr := Rect2(tx, y, tw, 34)
		var on: bool = tab == tb[0]
		_items.append([tr, "tab:" + tb[0], "tab", true])
		_regions.append([tr, "do", "tab:" + tb[0], tb[1]])
		_rect(tr, Color(0.3, 0.2, 0.09) if on else Color(0.09, 0.07, 0.05, 0.9))
		_outline(tr, Color(0.85, 0.66, 0.34) if on else Color(0.36, 0.28, 0.17), 1.0)
		_icon(tb[2], Rect2(tr.position + Vector2(10, 6), Vector2(22, 22)))
		_text(_title, Vector2(tr.position.x + 38, tr.position.y + 23), tb[1], 14, GOLD if on else DIM)
		tx += tw + 8
	y += 48
	var rows: Array = (model.get("tabs", {}) as Dictionary).get(tab, [])
	for row in rows:
		var rr := Rect2(r.position.x + 18, y, r.size.x - 36, ROW)
		match str(row["kind"]):
			"toggle":
				_toggle(rr, row)
			"slider":
				_slider_row(rr, row)
			"info":
				_info(rr, row)
			"keys":
				y = _keys(Rect2(r.position.x + 18, y, r.size.x - 36, 0), row)
				continue
		y += ROW + 6
	_message(Vector2(r.position.x, r.end.y - 72), r.size.x)
	_item(Rect2(r.position.x + r.size.x * 0.5 - 90, r.end.y - 62, 180, 34), "", "Back", "", "back")
	_hint(r, "Up / Down  choose   ·   Left / Right  change   ·   Esc  back")


func _toggle(r: Rect2, row: Dictionary) -> void:
	var action := str(row["action"])
	_items.append([r, action, "toggle", true])
	_regions.append([r, "do", action, str(row.get("about", ""))])
	_rect(r, Color(0.09, 0.07, 0.05, 0.9))
	_text(_title, Vector2(r.position.x + 14, r.position.y + 21), str(row["label"]), 14, TEXT)
	_text(_font, Vector2(r.position.x + 14, r.position.y + 37), _fit(str(row.get("about", "")), r.size.x - 220, 11), 11, DIM)
	# Two segments: the current one lit.
	var on: bool = row["on"]
	var labels: Array = row.get("labels", ["On", "Off"])
	var seg := Rect2(r.end.x - 190, r.position.y + 9, 176, 28)
	for k in 2:
		var s := Rect2(seg.position.x + k * 88, seg.position.y, 88, seg.size.y)
		var lit := (k == 0) == on
		_rect(s, Color(0.36, 0.25, 0.1) if lit else Color(0.05, 0.04, 0.03, 0.9))
		_outline(s, Color(0.85, 0.66, 0.34) if lit else Color(0.3, 0.24, 0.16), 1.0)
		_text(_font, Vector2(s.position.x, s.position.y + 19), str(labels[k]), 12, GOLD if lit else DIM, HORIZONTAL_ALIGNMENT_CENTER, s.size.x)


func _slider_row(r: Rect2, row: Dictionary) -> void:
	var action := str(row["action"])
	var lo := float(row["min"])
	var hi := float(row["max"])
	var v := float(row["value"])
	var enabled: bool = row.get("enabled", true)
	_items.append([r, action, "slider", enabled])
	_rect(r, Color(0.09, 0.07, 0.05, 0.9))
	_text(_title, Vector2(r.position.x + 14, r.position.y + 21), str(row["label"]), 14, TEXT if enabled else DIM)
	_text(_font, Vector2(r.position.x + 14, r.position.y + 37), _fit(str(row.get("about", "")), r.size.x - 260, 11), 11, DIM)
	var bar := Rect2(r.end.x - 232, r.position.y + 19, 160, 8)
	_slider[action] = [bar, lo, hi]
	_regions.append([bar.grow_individual(4, 12, 4, 12), "slider" if enabled else "none", action, str(row.get("about", ""))])
	var frac := (v - lo) / maxf(hi - lo, 0.001)
	_bar(bar, frac, Color(0.85, 0.66, 0.34) if enabled else Color(0.4, 0.34, 0.25))
	var knob := Rect2(bar.position.x + bar.size.x * frac - 5, bar.position.y - 6, 10, 20)
	_rect(knob, GOLD if enabled else DIM)
	_outline(knob, INK, 1.0)
	_text(_font, Vector2(r.end.x - 64, r.position.y + 28), str(row.get("value_text", "")), 12, TEXT if enabled else DIM)


func _info(r: Rect2, row: Dictionary) -> void:
	_rect(r, Color(0.07, 0.055, 0.04, 0.7))
	_text(_title, Vector2(r.position.x + 14, r.position.y + 21), str(row["label"]), 14, DIM)
	_text(_font, Vector2(r.position.x + 14, r.position.y + 37), _fit(str(row.get("about", "")), r.size.x - 28, 11), 11, DIM)
	_regions.append([r, "tip", "", str(row.get("about", ""))])


func _keys(r: Rect2, row: Dictionary) -> float:
	var y := r.position.y
	var list: Array = row["list"]
	var half := ceili(list.size() / 2.0)
	var cw := (r.size.x - 12) * 0.5
	for i in list.size():
		var col := 0 if i < half else 1
		var yy := y + (i % half) * 21
		var x := r.position.x + col * (cw + 12)
		_text(_font, Vector2(x + 4, yy + 15), str(list[i][0]), 12, TEXT)
		_text(_font, Vector2(x + cw - 140, yy + 15), _fit(str(list[i][1]), 136, 11), 11, GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 136)
		_rect(Rect2(x, yy + 20, cw, 1), Color(0.55, 0.42, 0.25, 0.18))
	y += half * 21 + 8
	_text(_font, Vector2(r.position.x + 4, y + 12), str(row.get("note", "")), 11, DIM)
	return y + 20


# ---------- Save and load ----------

func _saves(vp: Vector2) -> void:
	var r := _panel(vp, 620, 470)
	var y := _header(r, "Save and load", "One save per browser. The game also saves by itself every few seconds.")
	var slot: Dictionary = model.get("slot", {})
	var card := Rect2(r.position.x + 18, y, r.size.x - 36, 160)
	_rect(card, Color(0.86, 0.79, 0.63) if not slot.is_empty() else Color(0.09, 0.07, 0.05, 0.9))
	_outline(card, Color(0.42, 0.31, 0.18), 2.0)
	if slot.is_empty():
		_text(_font, Vector2(card.position.x, card.position.y + 84), "No saved game in this browser yet.", 14, DIM, HORIZONTAL_ALIGNMENT_CENTER, card.size.x)
	else:
		_icon("b_chest", Rect2(card.position + Vector2(16, 16), Vector2(52, 52)))
		_text(_title, Vector2(card.position.x + 84, card.position.y + 34), str(slot["title"]), 18, INK)
		_text(_font, Vector2(card.position.x + 84, card.position.y + 56), str(slot["subtitle"]), 12, Color(0.32, 0.24, 0.15))
		var ly := card.position.y + 88
		for pair in slot["facts"]:
			_text(_font, Vector2(card.position.x + 20, ly), str(pair[0]), 12, Color(0.38, 0.29, 0.18))
			_text(_font, Vector2(card.position.x + 150, ly), _fit(str(pair[1]), card.size.x - 170, 12), 12, INK)
			ly += 18
	y += 172
	var rows: Array = model.get("items", [])
	var bw := (r.size.x - 36 - 8.0 * (rows.size() - 1)) / maxf(rows.size(), 1)
	var x := r.position.x + 18
	for it in rows:
		_item(Rect2(x, y, bw, ROW), str(it.get("icon", "")), str(it["label"]), "", str(it["action"]),
			bool(it.get("enabled", true)), bool(it.get("danger", false)))
		_regions[-1][3] = str(it.get("detail", it["label"]))
		x += bw + 8
	y += ROW + 10
	for line in model.get("notes", []):
		_text(_font, Vector2(r.position.x + 22, y + 12), _fit(str(line), r.size.x - 44, 11), 11, DIM)
		y += 16
	_message(Vector2(r.position.x, r.end.y - 72), r.size.x)
	_item(Rect2(r.position.x + r.size.x * 0.5 - 90, r.end.y - 62, 180, 34), "", "Back", "", "back")
	_hint(r, "Arrow keys  choose   ·   Enter  select   ·   Esc  back")


# ---------- Confirmation ----------

func _confirm(vp: Vector2) -> void:
	var body := str(model.get("body", ""))
	var bh := _font.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, 420, 13).y
	var r := _panel(vp, 480, 150 + bh)
	var y := _header(r, str(model.get("title", "Are you sure?")))
	_para(Vector2(r.position.x + 30, y), body, 420, 13, TEXT)
	var by := r.end.y - 62
	_item(Rect2(r.position.x + 24, by, 206, 40), "", str(model.get("yes", "Yes")), "", "yes", true, bool(model.get("danger", false)))
	_item(Rect2(r.end.x - 230, by, 206, 40), "", str(model.get("no", "Cancel")), "", "no")


# ---------- Pointer and keys ----------

func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		var i := _region_at(mb.position)
		if i >= 0 and _regions[i][1] == "slider":
			accept_event()
			var a := str(_regions[i][2])
			var s: Array = _slider[a]
			var frac := clampf((mb.position.x - (s[0] as Rect2).position.x) / (s[0] as Rect2).size.x, 0.0, 1.0)
			_focus_action(a)
			_send("%s=%s" % [a, str(snappedf(lerpf(float(s[1]), float(s[2]), frac), 1.0))])
			return
		if i >= 0 and _regions[i][1] == "do":
			_focus_action(str(_regions[i][2]))
	super(event)


func _focus_action(a: String) -> void:
	for k in _items.size():
		if _items[k][1] == a:
			focus = k
			return


## Keys while a menu is open (hud.gd routes them here). True if used.
func handle_key(ev: InputEventKey) -> bool:
	if not ev.pressed:
		return true
	var editing := (name_edit.visible and name_edit.has_focus()) or (field_edit.visible and field_edit.has_focus())
	match ev.keycode:
		KEY_ESCAPE:
			if editing:
				name_edit.release_focus()
				field_edit.release_focus()
			_send("back")
			return true
		KEY_UP:
			_move(-1)
			return true
		KEY_DOWN, KEY_TAB:
			if ev.keycode == KEY_TAB and ev.shift_pressed:
				_move(-1)
			else:
				_move(1)
			return true
		KEY_LEFT, KEY_RIGHT:
			if editing:
				return false
			var it: Array = _items[focus] if focus < _items.size() else []
			if not it.is_empty() and it[2] in ["toggle", "slider"] and it[3]:
				_send("%s%s" % [it[1], "<" if ev.keycode == KEY_LEFT else ">"])
			else:
				_move(-1 if ev.keycode == KEY_LEFT else 1)
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if editing:
				return false   # the name field's own Enter begins
			activate()
			return true
	return editing == false   # other keys: swallowed (never reach the game), unless typing a name


func _move(d: int) -> void:
	if _items.is_empty():
		return
	if (name_edit.visible and name_edit.has_focus()) or (field_edit.visible and field_edit.has_focus()):
		name_edit.release_focus()
		field_edit.release_focus()
		focus = 0 if d > 0 else _items.size() - 1
	else:
		focus = wrapi(focus + d, 0, _items.size())
	queue_redraw()


## Chooses the highlighted button (Enter), as a click would.
func activate() -> void:
	if focus < _items.size() and _items[focus][3]:
		var a := str(_items[focus][1])
		_send(a + (">" if _items[focus][2] in ["toggle", "slider"] else ""))


## The screen's first choice (for tools that dismiss the opening screen).
func primary() -> void:
	if screen == "title" and not _items.is_empty():
		_send(str(_items[0][1]))
