## Phase 8D (GRAPHICS_PHASE_8D_BUILDING_ARMY_MANAGEMENT_UI.md): what the
## building and army screens share: the leather-and-iron frame, cost chips,
## clickable regions with tooltips, and drawing in passes (all the plain
## rectangles, then every icon from the one atlas, then the text, a font at a
## time), as the inventory, character and storage screens do, so a screen is
## a handful of draw calls. A screen only redraws when what it shows changes.
extends Control

const Icons = preload("res://scripts/hud_icons.gd")
const TITLE_FONT := preload("res://fonts/Cinzel-Bold.ttf")

const GOLD := Color(0.9, 0.78, 0.52)
const TEXT := Color(0.95, 0.92, 0.86)
const DIM := Color(0.68, 0.64, 0.57)
const RED := Color(0.95, 0.42, 0.34)
const GREEN := Color(0.62, 0.86, 0.5)
const INK := Color(0.2, 0.14, 0.08)
const PARCHMENT := Color(0.86, 0.79, 0.63)
const LINE := Color(0.55, 0.42, 0.25, 0.4)

var on_action := Callable()
var draws := 0   # how many times it has redrawn (for the tests)

var _font: Font
var _title: Font
var _regions: Array = []   # [Rect2, kind ("do", "none", "tip"), action, tooltip]
var _hover := -1
var _frame: StyleBoxFlat


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_font = ThemeDB.fallback_font
	_title = TITLE_FONT


## The dark leather frame with iron rivets at the corners.
func _draw_frame(r: Rect2, alpha := 0.92) -> void:
	if _frame == null:
		_frame = StyleBoxFlat.new()
		_frame.border_color = Color(0.48, 0.36, 0.2, 0.95)
		_frame.set_border_width_all(2)
		_frame.set_corner_radius_all(6)
		_frame.shadow_color = Color(0, 0, 0, 0.4)
		_frame.shadow_size = 8
	_frame.bg_color = Color(0.085, 0.068, 0.05, alpha)
	draw_style_box(_frame, r)
	for c in [Vector2(7, 7), Vector2(r.size.x - 7, 7), Vector2(7, r.size.y - 7), Vector2(r.size.x - 7, r.size.y - 7)]:
		_icon("rivet", Rect2(r.position + c - Vector2(3, 3), Vector2(6, 6)))


## A bar (health, growth, capacity): a dark track, the fill, a thin frame.
func _bar(r: Rect2, frac: float, color: Color) -> void:
	_rect(r, Color(0.05, 0.04, 0.03, 0.9))
	_rect(Rect2(r.position + Vector2(1, 1), Vector2(maxf(r.size.x - 2, 0.0) * clampf(frac, 0.0, 1.0), r.size.y - 2)), color)
	_outline(r, Color(0.42, 0.32, 0.18), 1.0)


## The colour of a health bar: green, then amber, then red.
static func health_color(frac: float) -> Color:
	if frac > 0.6:
		return Color(0.42, 0.68, 0.3)
	if frac > 0.3:
		return Color(0.85, 0.62, 0.2)
	return Color(0.78, 0.24, 0.18)


## Cost chips: an item's icon and how many, red where you have too few
## (`have` holds what you carry). Returns the x after the last chip.
func _chips(at: Vector2, cost: Dictionary, have: Dictionary, isize := 14.0, fsize := 11) -> float:
	var x := at.x
	for item in cost:
		var need := int(cost[item])
		var short: bool = int(have.get(item, need)) < need
		_icon(item, Rect2(Vector2(x, at.y), Vector2(isize, isize)))
		var t := str(need)
		_text(_font, Vector2(x + isize + 2, at.y + isize * 0.5 + fsize * 0.38), t, fsize, RED if short else TEXT)
		x += isize + 2 + _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x + 5
	return x


## A button: a region that sends `action` when clicked (if enabled).
func _button(r: Rect2, label: String, action: String, enabled: bool, tip := "", fsize := 12) -> void:
	var i := _regions.size()
	_regions.append([r, "do" if enabled else "none", action, tip])
	_rect(r, Color(0.3, 0.2, 0.09) if enabled else Color(0.12, 0.1, 0.08, 0.85))
	if i == _hover and enabled:
		_rect(r, Color(1, 0.85, 0.5, 0.14))
	_outline(r, Color(0.85, 0.66, 0.34) if enabled else Color(0.3, 0.25, 0.18), 1.5)
	_text(_font, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + fsize * 0.38), label, fsize, TEXT if enabled else DIM,
		HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


## A key badge ("E", "X", "3"): a small dark square with the key in gold.
func _key(r: Rect2, key: String) -> void:
	_rect(r, Color(0.05, 0.04, 0.03, 0.9))
	_outline(r, Color(0.62, 0.48, 0.26), 1.0)
	_text(_font, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + 4), key, 11, GOLD, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


## Cut to fit the width, with an ellipsis (the tooltip has it whole).
func _fit(text: String, width: float, fsize: int, font: Font = null) -> String:
	var f := font if font else _font
	if f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= width:
		return text
	var t := text
	while t.length() > 1 and f.get_string_size(t + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > width:
		t = t.left(t.length() - 1)
	return t.strip_edges() + "…"


# ---------- Drawing in passes ----------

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
	if text != "":
		_text_q.append([font, at, text, align, width, fsize, color, false])


func _para(at: Vector2, text: String, width: float, fsize: int, color: Color) -> void:
	_text_q.append([_font, at + Vector2(0, fsize), text, HORIZONTAL_ALIGNMENT_LEFT, width, fsize, color, true])


func _flush() -> void:
	for q in _rect_q:
		draw_rect(q[0], q[1])
	for q in _icon_q:
		Icons.draw(self, q[0], q[1], q[2])
	# Text a font at a time and, within a font, a size at a time: each size's
	# glyphs sit together in the font's cache, so this keeps them in few batches.
	var sizes := []
	for q in _text_q:
		if not sizes.has(q[5]):
			sizes.append(q[5])
	sizes.sort()
	for font in [_font, _title]:
		for fs in sizes:
			for q in _text_q:
				if q[0] != font or q[5] != fs:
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
	if _wheel(mb):
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	var i := _region_at(mb.position)
	if i >= 0 and _regions[i][1] == "do" and on_action.is_valid():
		on_action.call(str(_regions[i][2]))


## A screen that scrolls takes the wheel here (true if it did).
func _wheel(_mb: InputEventMouseButton) -> bool:
	return false


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover != -1:
		_hover = -1
		queue_redraw()


func _get_tooltip(at: Vector2) -> String:
	var i := _region_at(at)
	return str(_regions[i][3]) if i >= 0 else ""


## For the tests: every enabled button's action, as last drawn.
func actions() -> PackedStringArray:
	var out := PackedStringArray()
	for rg in _regions:
		if rg[1] == "do":
			out.append(str(rg[2]))
	return out


## For the tests: the middle of the button that sends `action` (or -1,-1).
func button_center(action: String) -> Vector2:
	for rg in _regions:
		if rg[1] in ["do", "none"] and rg[2] == action:
			return get_global_transform() * (rg[0] as Rect2).get_center()
	return Vector2(-1, -1)
