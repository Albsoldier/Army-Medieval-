## Phase 8C+ (GRAPHICS_PHASE_8C_CHARACTER_PROGRESSION_INTERFACE.md, "the other
## screens"): the workbench, forge, smokehouse, barracks and village panels
## (everything main.gd shows through hud.show_panel()), in the leather, iron
## and parchment of the HUD, inventory and character screens.
##
## Presentation only: it draws the same columns, sections and rows main.gd
## always passed ({"title", "rows": [{"name", "detail", "button", "action",
## "enabled", "dim"}]}) and its buttons send the same actions to the same
## callback. The panel's text becomes a parchment strip under the title; each
## row gets the icon of the thing it names, where there is one; long details
## are cut to fit and shown whole in the row's tooltip. Too tall for the
## window, it scrolls (mouse wheel).
extends Control

const Icons = preload("res://scripts/hud_icons.gd")
const TITLE_FONT := preload("res://fonts/Cinzel-Bold.ttf")

const GOLD := Color(0.9, 0.78, 0.52)
const TEXT := Color(0.95, 0.92, 0.86)
const DIM := Color(0.68, 0.64, 0.57)
const INK := Color(0.2, 0.14, 0.08)
const PARCHMENT := Color(0.86, 0.79, 0.63)
const COL_W := 330.0
const ROW_H := 40.0
const PAD := 18.0

## The icon for a row, by the words in its name (first match wins).
const ICON_WORDS := [["stew", "stew"], ["shield", "shield"], ["scutum", "shield"], ["pilum", "spear"], ["lance", "spear"], ["blade", "sword"], ["smoked", "smoked_meat"], ["smoke", "smoked_meat"], ["cooked", "cooked_meat"], ["raw meat", "raw_meat"],
	["bread", "bread"], ["wheat", "wheat"], ["berr", "berries"], ["salve", "salve"], ["iron ore", "ore"], ["ore", "ore"],
	["steel", "steel"], ["iron", "iron"], ["gold", "gold"], ["hide", "hide"], ["wood", "wood"], ["stone", "stone"],
	["armour", "cuirass"], ["spear", "spear"], ["sword", "sword"], ["pickaxe", "pickaxe"], ["axe", "axe"],
	["lantern", "lantern"], ["torch", "torch"], ["campfire", "fire"], ["legionar", "sword"], ["centurion", "armour"],
	["archer", "spear"], ["cavalry", "riding"], ["woodcutter", "axe"], ["quarr", "pickaxe"], ["farmer", "wheat"],
	["settler", "bread"], ["army", "armour"], ["soldier", "armour"], ["idle", "hands"], ["worker", "pickaxe"]]

var title := ""
var intro := ""
var columns: Array = []
var on_action := Callable()
var draws := 0

var _font: Font
var _title: Font
var _regions: Array = []   # [Rect2, kind, action, tooltip]
var _hover := -1
var _scroll := 0.0
var _content_h := 0.0
var _view_h := 0.0
var _frame: StyleBoxFlat
var _card: StyleBoxFlat


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_font = ThemeDB.fallback_font
	_title = TITLE_FONT


## The same arguments as hud.show_panel(): title, the panel's text, columns, callback.
func show_panel(p_title: String, footer: String, p_columns: Array, action: Callable) -> void:
	if p_title != title:
		_scroll = 0.0
	title = p_title
	intro = footer.replace("Esc to close", "").strip_edges().trim_suffix("·").strip_edges()
	columns = p_columns
	on_action = action
	_relayout()
	queue_redraw()


func _relayout() -> void:
	var n := maxi(columns.size(), 1)
	var w := PAD * 2 + n * COL_W + (n - 1) * 16.0
	var intro_h := 0.0
	if intro != "":
		intro_h = _font.get_multiline_string_size(intro, HORIZONTAL_ALIGNMENT_LEFT, w - PAD * 2 - 24, 12).y + 18
	_content_h = 0.0
	for col in columns:
		var h := 0.0
		for section in col:
			h += 30.0 + maxi((section["rows"] as Array).size(), 1) * ROW_H + 8.0
		_content_h = maxf(_content_h, h)
	var top := 62.0 + intro_h
	var vp_h := 720.0
	if is_inside_tree():
		vp_h = get_viewport_rect().size.y
	var max_h := vp_h - 40.0
	var h := minf(top + _content_h + PAD, max_h)
	_view_h = h - top - PAD
	_scroll = clampf(_scroll, 0.0, maxf(_content_h - _view_h, 0.0))
	custom_minimum_size = Vector2(w, h)
	size = custom_minimum_size


func _icon_for(name: String) -> String:
	var low := name.to_lower()
	for pair in ICON_WORDS:
		if low.contains(pair[0]):
			return pair[1]
	return ""


func _draw() -> void:
	draws += 1
	_regions.clear()
	if _frame == null:
		_frame = StyleBoxFlat.new()
		_frame.bg_color = Color(0.085, 0.068, 0.05, 0.92)
		_frame.border_color = Color(0.48, 0.36, 0.2, 0.95)
		_frame.set_border_width_all(2)
		_frame.set_corner_radius_all(6)
		_frame.shadow_color = Color(0, 0, 0, 0.45)
		_frame.shadow_size = 10
		_card = StyleBoxFlat.new()
		_card.bg_color = PARCHMENT
		_card.border_color = Color(0.42, 0.31, 0.18)
		_card.set_border_width_all(2)
		_card.set_corner_radius_all(3)
	var w := size.x
	draw_style_box(_frame, Rect2(Vector2.ZERO, size))
	for c in [Vector2(8, 8), Vector2(w - 8, 8), Vector2(8, size.y - 8), Vector2(w - 8, size.y - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(PAD, 38), title, 22, GOLD)
	_text(_font, Vector2(w - PAD - 300, 36), "Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 300)
	_rect(Rect2(16, 52, w - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	var top := 62.0
	if intro != "":
		var ih := _font.get_multiline_string_size(intro, HORIZONTAL_ALIGNMENT_LEFT, w - PAD * 2 - 24, 12).y + 12
		draw_style_box(_card, Rect2(PAD, top, w - PAD * 2, ih))
		_para(Vector2(PAD + 12, top + 4), intro, w - PAD * 2 - 24, 12, INK)
		top += ih + 6
	var clip := Rect2(0, top, w, _view_h + 4)
	var x := PAD
	for col in columns:
		var y := top - _scroll
		for section in col:
			if y + 20 >= clip.position.y and y < clip.end.y:
				_text(_title, Vector2(x, y + 16), str(section["title"]), 12, GOLD)
				_rect(Rect2(x, y + 22, COL_W, 1), Color(0.55, 0.42, 0.25, 0.35))
			y += 30.0
			var rows: Array = section["rows"]
			if rows.is_empty():
				if y >= clip.position.y and y + ROW_H <= clip.end.y:
					_text(_font, Vector2(x + 4, y + 22), "Nothing yet.", 12, DIM)
				y += ROW_H
			for row in rows:
				if y >= clip.position.y - 1 and y + ROW_H - 4 <= clip.end.y + 1:
					_row(Rect2(x, y, COL_W, ROW_H - 4), row)
				y += ROW_H
			y += 8.0
		x += COL_W + 16.0
	if _content_h > _view_h + 1.0:
		# A thin scroll bar at the right edge.
		var track := Rect2(w - 10, top, 4, _view_h)
		_rect(track, Color(0.2, 0.16, 0.12, 0.8))
		var frac := _view_h / _content_h
		_rect(Rect2(track.position.x, track.position.y + (_scroll / _content_h) * _view_h, 4, maxf(_view_h * frac, 20.0)), Color(0.75, 0.6, 0.35))
	_flush()


func _row(r: Rect2, row: Dictionary) -> void:
	var dim: bool = row.get("dim", false)
	var name := str(row.get("name", ""))
	var detail := str(row.get("detail", ""))
	var label := str(row.get("button", ""))
	var full := name + ("\n" + detail if detail != "" else "")
	var i := _regions.size()
	_regions.append([r, "tip", "", full])
	if name != "" or detail != "":
		_rect(r, Color(0.1, 0.08, 0.06, 0.55 if dim else 0.8))
	var icon := _icon_for(name)
	var tx := r.position.x + 8
	if icon != "":
		_icon(icon, Rect2(r.position + Vector2(6, 5), Vector2(26, 26)), Color(1, 1, 1, 0.4) if dim else Color.WHITE)
		tx = r.position.x + 40
	var text_w := r.end.x - tx - (92.0 if label != "" else 8.0)
	_text(_font, Vector2(tx, r.position.y + 15), name, 13, DIM if dim else TEXT, HORIZONTAL_ALIGNMENT_LEFT, text_w)
	_text(_font, Vector2(tx, r.position.y + 31), _fit(detail, text_w, 11), 11, DIM, HORIZONTAL_ALIGNMENT_LEFT, text_w)
	if label != "":
		var enabled: bool = row.get("enabled", true)
		var b := Rect2(r.end.x - 86, r.position.y + 5, 80, 26)
		var bi := _regions.size()
		_regions.append([b, "do" if enabled else "none", str(row.get("action", "")), full])
		_rect(b, Color(0.3, 0.2, 0.09) if enabled else Color(0.12, 0.1, 0.08, 0.8))
		if bi == _hover and enabled:
			_rect(b, Color(1, 0.85, 0.5, 0.12))
		_outline(b, Color(0.85, 0.66, 0.34) if enabled else Color(0.3, 0.25, 0.18), 1.5)
		_text(_font, Vector2(b.position.x, b.position.y + 18), label, 12, TEXT if enabled else DIM, HORIZONTAL_ALIGNMENT_CENTER, b.size.x)
	elif i == _hover and (name != "" or detail != ""):
		_outline(r, Color(0.45, 0.36, 0.22), 1.0)


## Cut to fit the width, with an ellipsis (the row's tooltip has it whole).
func _fit(text: String, width: float, fsize: int) -> String:
	if _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= width:
		return text
	var t := text
	while t.length() > 1 and _font.get_string_size(t + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > width:
		t = t.left(t.length() - 1)
	return t.strip_edges() + "…"


func _para(at: Vector2, text: String, width: float, fsize: int, color: Color) -> void:
	_text_q.append([_font, at + Vector2(0, fsize), text, HORIZONTAL_ALIGNMENT_LEFT, width, fsize, color, true])


# ---------- Drawing in passes (as the other screens do) ----------

var _rect_q: Array = []
var _icon_q: Array = []
var _text_q: Array = []


func _rect(r: Rect2, color: Color) -> void:
	_rect_q.append([r, color])


func _outline(r: Rect2, color: Color, width: float) -> void:
	_rect(Rect2(r.position.x, r.position.y, r.size.x, width), color)
	_rect(Rect2(r.position.x, r.end.y - width, r.size.x, width), color)
	_rect(Rect2(r.position.x, r.position.y + width, width, r.size.y - 2 * width), color)
	_rect(Rect2(r.end.x - width, r.position.y + width, width, r.size.y - 2 * width), color)


func _icon(name: String, at: Rect2, modulate := Color.WHITE) -> void:
	_icon_q.append([name, at, modulate])


func _text(font: Font, at: Vector2, text: String, fsize: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	_text_q.append([font, at, text, align, width, fsize, color, false])


func _flush() -> void:
	for q in _rect_q:
		draw_rect(q[0], q[1])
	for q in _icon_q:
		Icons.draw(self, q[0], q[1], q[2])
	for font in [_font, _title]:
		for q in _text_q:
			if q[0] != font:
				continue
			if q[7]:
				draw_multiline_string(q[0], q[1], q[2], q[3], q[4], q[5], -1, q[6])
			else:
				draw_string(q[0], q[1], q[2], q[3], q[4], q[5], q[6])
	_rect_q.clear()
	_icon_q.clear()
	_text_q.clear()


# ---------- Pointer ----------

func _region_at(p: Vector2) -> int:
	for i in range(_regions.size() - 1, -1, -1):
		if (_regions[i][0] as Rect2).has_point(p):
			return i
	return -1


func _gui_input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm:
		var i := _region_at(mm.position)
		if i != _hover:
			_hover = i
			queue_redraw()
		return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_scroll = clampf(_scroll + (-40.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 40.0), 0.0, maxf(_content_h - _view_h, 0.0))
		accept_event()
		queue_redraw()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	var i := _region_at(mb.position)
	if i >= 0 and _regions[i][1] == "do" and on_action.is_valid():
		on_action.call(str(_regions[i][2]))


func _get_tooltip(at: Vector2) -> String:
	var i := _region_at(at)
	return str(_regions[i][3]) if i >= 0 else ""


## For the tests: every enabled button's action.
func actions() -> PackedStringArray:
	var out := PackedStringArray()
	for col in columns:
		for section in col:
			for row in section["rows"]:
				if str(row.get("button", "")) != "" and row.get("enabled", true):
					out.append(str(row.get("action", "")))
	return out
