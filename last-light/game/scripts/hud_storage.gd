## The storage screen: a storage chest, your horse's saddlebags or the
## treasure vault, with your pack beside it, in the leather, iron and
## parchment of the other screens.
##
## Drag and drop: drag a stack from one side to the other to move all of it;
## hold Shift as you start the drag to move half; right-click a stack to
## choose exactly how many (the split chooser: -10, -1, +1, +10, half, all);
## double-click to move a whole stack. "Store everything" and "Take
## everything" stay, as do the vault's purge and the horse's Ride.
##
## Presentation only: every move is an action ("move:in:<item>:<n>" into the
## store, "move:out:<item>:<n>" back to the pack) that main.gd carries out with
## the game's own rules (the saddlebags' room, the vault's gold only and locked
## during a purge), saying so when it can't; the screen just shows main.gd's
## model again afterwards.
extends Control

const Icons = preload("res://scripts/hud_icons.gd")
const TITLE_FONT := preload("res://fonts/Cinzel-Bold.ttf")

const W := 900.0
const H := 540.0
const GOLD := Color(0.9, 0.78, 0.52)
const TEXT := Color(0.95, 0.92, 0.86)
const DIM := Color(0.68, 0.64, 0.57)
const INK := Color(0.2, 0.14, 0.08)
const INK_DIM := Color(0.38, 0.3, 0.2)
const PARCHMENT := Color(0.86, 0.79, 0.63)
const RED := Color(0.9, 0.35, 0.28)
const SLOT := 58.0
const COLS := 5
const ROWS := 3
const PACK_AT := Vector2(18, 92)
const STORE_AT := Vector2(W - 18 - (COLS * SLOT + (COLS - 1) * 8), 92)
const DRAG_START := 6.0

var on_action := Callable()
var model := {}
var draws := 0

var _font: Font
var _title: Font
var _regions: Array = []      # [Rect2, kind, id, tooltip]
var _hover := -1
var _message := ""
var _message_t := 0.0
var _frame: StyleBoxFlat
var _card: StyleBoxFlat
# Dragging: {"side": "pack"|"store", "item", "count", "from": Vector2, "half": bool, "dragging": bool}
var _press := {}
var _pointer := Vector2.ZERO
var _last_click := {"key": "", "t": 0}
# The split chooser: {"side", "item", "max", "n"}
var _split := {}


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_font = ThemeDB.fallback_font
	_title = TITLE_FONT


func show_model(m: Dictionary, action: Callable, fresh := false) -> void:
	model = m
	on_action = action
	if fresh:
		_message = ""
		_split = {}
		_press = {}
	elif not _split.is_empty():
		# Keep the chooser only while that stack is still there.
		var left := _count(_split["side"], _split["item"])
		if left <= 0:
			_split = {}
		else:
			_split["max"] = left
			_split["n"] = clampi(int(_split["n"]), 1, left)
	queue_redraw()


func set_message(text: String) -> void:
	_message = text
	_message_t = 4.0 if text != "" else 0.0
	set_process(text != "")
	queue_redraw()


func _process(delta: float) -> void:
	_message_t -= delta
	if _message_t <= 0.0:
		_message = ""
		set_process(false)
		queue_redraw()


func _count(side: String, item: String) -> int:
	for it in model.get(side, []):
		if it["id"] == item:
			return int(it["count"])
	return 0


## Does the store take this item? (the vault takes only gold)
func _accepts(item: String) -> bool:
	var acc: Array = model.get("accepts", [])
	return acc.is_empty() or item in acc


# ---------- Drawing ----------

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
	draw_style_box(_frame, Rect2(Vector2.ZERO, size))
	for c in [Vector2(8, 8), Vector2(W - 8, 8), Vector2(8, H - 8), Vector2(W - 8, H - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(18, 38), str(model.get("title", "")), 22, GOLD)
	_text(_font, Vector2(W - 18 - 300, 36), "Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 300)
	_rect(Rect2(16, 52, W - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	_grid("pack", "Your pack", PACK_AT)
	_grid("store", str(model.get("store_title", "")), STORE_AT)
	# Between the two: how to move things.
	var mid := Rect2(PACK_AT.x + 330, 92, STORE_AT.x - PACK_AT.x - 340, 186)
	_icon("backpack", Rect2(mid.get_center() - Vector2(46, 70), Vector2(30, 30)), Color(1, 1, 1, 0.6))
	_text(_font, Vector2(mid.position.x, mid.get_center().y - 49), "⇄", 22, GOLD, HORIZONTAL_ALIGNMENT_CENTER, mid.size.x)
	_icon(str(model.get("store_icon", "saddlebag")), Rect2(mid.get_center() + Vector2(16, -70), Vector2(30, 30)), Color(1, 1, 1, 0.6))
	var hints := ["Drag a stack across", "to move all of it.", "", "Shift + drag: half.", "Right-click: how many.", "Double-click: all."]
	for i in hints.size():
		_text(_font, Vector2(mid.position.x, mid.get_center().y - 10 + i * 15), hints[i], 11, DIM, HORIZONTAL_ALIGNMENT_CENTER, mid.size.x)
	if str(model.get("locked", "")) != "":
		_text(_font, Vector2(STORE_AT.x, 300), str(model["locked"]), 12, RED, HORIZONTAL_ALIGNMENT_LEFT, 322)
	# Below: the buttons, and the parchment card (what this store is, and its facts).
	var y := 318.0
	var x := 18.0
	for b in model.get("buttons", []):
		_button(Rect2(x, y, 160, 30), str(b["label"]), "do", str(b["action"]), bool(b.get("enabled", true)), str(b.get("why", "")))
		x += 168
	var card := Rect2(18, 360, W - 36, H - 360 - 44)
	draw_style_box(_card, card)
	_para(Vector2(32, 372), str(model.get("about", "")), card.size.x - 28, 12, INK)
	var iy := 372.0 + _font.get_multiline_string_size(str(model.get("about", "")), HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 28, 12).y + 10
	for row in model.get("info", []):
		if iy + 18 > card.end.y:
			break
		_text(_font, Vector2(32, iy + 12), str(row["name"]), 12, INK_DIM)
		_text(_font, Vector2(card.end.x - 14 - 400, iy + 12), str(row["value"]), 12, INK, HORIZONTAL_ALIGNMENT_RIGHT, 400)
		iy += 20
	if _message != "":
		_text(_font, Vector2(18, H - 16), _message, 13, Color(1.0, 0.86, 0.6), HORIZONTAL_ALIGNMENT_LEFT, W - 36)
	_flush()   # the screen; then, over it, the chooser and the stack being dragged
	if not _split.is_empty():
		_draw_split()
		_flush()
	# The stack being dragged, at the pointer.
	if not _press.is_empty() and _press.get("dragging", false):
		var n := _drag_amount()
		var g := Rect2(_pointer - Vector2(24, 24), Vector2(48, 48))
		_rect(g, Color(0.1, 0.08, 0.06, 0.85))
		_outline(g, Color(1.0, 0.82, 0.45), 2.0)
		_icon(str(_press["item"]), g.grow(-6))
		_text(_font, Vector2(g.position.x + 2, g.end.y - 4), str(n), 14, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, g.size.x - 6, true)
	_flush()


func _grid(side: String, title: String, at: Vector2) -> void:
	var items: Array = model.get(side, [])
	_text(_title, at + Vector2(0, -12), title, 12, GOLD)
	var right := str(model.get("capacity", "")) if side == "store" else ""
	if right != "":
		_text(_font, at + Vector2(322 - 200, -12), right, 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 200)
	_rect(Rect2(at + Vector2(0, -6), Vector2(322, 1)), Color(0.55, 0.42, 0.25, 0.35))
	var area := Rect2(at - Vector2(6, 6), Vector2(334, ROWS * (SLOT + 8) + 4))
	var target: bool = not _press.is_empty() and _press.get("dragging", false) and _press["side"] != side
	if target:
		var ok: bool = side == "pack" or _accepts(_press["item"])
		_outline(area, Color(0.6, 0.9, 0.5, 0.8) if ok else Color(0.9, 0.35, 0.28, 0.8), 2.0)
	_regions.append([area, "area", side, ""])
	for i in COLS * ROWS:
		var r := Rect2(at.x + (i % COLS) * (SLOT + 8), at.y + (i / COLS) * (SLOT + 8), SLOT, SLOT)
		if i >= items.size():
			_rect(r, Color(0.035, 0.03, 0.025, 0.95))
			_outline(r, Color(0.25, 0.2, 0.14, 0.8), 1.5)
			continue
		var it: Dictionary = items[i]
		var idx := _regions.size()
		_regions.append([r, "slot", "%s:%s" % [side, it["id"]], "%s  ×%d\\nDrag to move · Shift: half · right-click: how many" % [it["name"], it["count"]]])
		var lifted: bool = not _press.is_empty() and _press.get("dragging", false) and _press["side"] == side and _press["item"] == it["id"]
		var grey: bool = side == "pack" and not _accepts(str(it["id"]))   # the vault won't take it
		_rect(r, Color(0.1, 0.08, 0.06, 0.95))
		var edge := Color(0.4, 0.31, 0.19, 0.9)
		if idx == _hover:
			edge = edge.lightened(0.3)
		if lifted or (not _split.is_empty() and _split["side"] == side and _split["item"] == it["id"]):
			edge = Color(1.0, 0.82, 0.45)
		_outline(r, edge, 1.5)
		_icon(str(it["id"]), Rect2(r.position + Vector2(8, 5), Vector2(42, 42)), Color(1, 1, 1, 0.35) if (lifted or grey) else Color.WHITE)
		_text(_font, Vector2(r.position.x + 4, r.end.y - 6), str(it["count"]), 14, DIM if grey else TEXT, HORIZONTAL_ALIGNMENT_RIGHT, SLOT - 9, true)


## How many the current drag moves: all, or half with Shift.
func _drag_amount() -> int:
	var n := int(_press["count"])
	return maxi(n / 2, 1) if _press.get("half", false) else n


func _draw_split() -> void:
	var box := Rect2(W / 2 - 150, 150, 300, 150)
	draw_style_box(_card, box)
	_regions.append([box, "split_box", "", ""])
	var it := str(_split["item"])
	var to_store: bool = _split["side"] == "pack"
	_icon(it, Rect2(box.position + Vector2(14, 12), Vector2(34, 34)))
	_text(_title, box.position + Vector2(58, 26), "Move how many?", 13, INK)
	_text(_font, box.position + Vector2(58, 43), ("into %s" % str(model.get("store_short", "the store"))) if to_store else "into your pack", 11, INK_DIM)
	_text(_title, Vector2(box.position.x, box.position.y + 80), "%d" % int(_split["n"]), 22, INK, HORIZONTAL_ALIGNMENT_CENTER, box.size.x)
	_text(_font, Vector2(box.position.x, box.position.y + 96), "of %d" % int(_split["max"]), 11, INK_DIM, HORIZONTAL_ALIGNMENT_CENTER, box.size.x)
	var bx := box.position.x + 12
	for step in [-10, -1]:
		_button(Rect2(bx, box.position.y + 58, 38, 26), str(step), "split_step", str(step), true)
		bx += 42
	bx = box.end.x - 12 - 38 * 2 - 4
	for step in [1, 10]:
		_button(Rect2(bx, box.position.y + 58, 38, 26), "+%d" % step, "split_step", str(step), true)
		bx += 42
	var by := box.position.y + 110
	_button(Rect2(box.position.x + 12, by, 60, 28), "Half", "split_set", "half", true)
	_button(Rect2(box.position.x + 76, by, 60, 28), "All", "split_set", "all", true)
	_button(Rect2(box.end.x - 12 - 70 - 74, by, 70, 28), "Cancel", "split_cancel", "", true)
	_button(Rect2(box.end.x - 12 - 70, by, 70, 28), "Move", "split_move", "", true)


func _button(r: Rect2, label: String, kind: String, id: String, enabled: bool, why := "") -> void:
	var i := _regions.size()
	_regions.append([r, kind if enabled else "none", id, why])
	_rect(r, Color(0.3, 0.2, 0.09) if enabled else Color(0.12, 0.1, 0.08, 0.8))
	if i == _hover and enabled:
		_rect(r, Color(1, 0.85, 0.5, 0.12))
	_outline(r, Color(0.85, 0.66, 0.34) if enabled else Color(0.3, 0.25, 0.18), 1.5)
	_text(_font, Vector2(r.position.x, r.position.y + r.size.y / 2.0 + 5), label, 13, TEXT if enabled else DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


func _para(at: Vector2, text: String, width: float, fsize: int, color: Color) -> void:
	if text != "":
		_text_q.append([_font, at + Vector2(0, fsize), text, HORIZONTAL_ALIGNMENT_LEFT, width, fsize, color, false, true])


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


func _text(font: Font, at: Vector2, text: String, fsize: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := false) -> void:
	_text_q.append([font, at, text, align, width, fsize, color, outline, false])


func _flush() -> void:
	for q in _rect_q:
		draw_rect(q[0], q[1])
	for q in _icon_q:
		Icons.draw(self, q[0], q[1], q[2])
	for font in [_font, _title]:
		for q in _text_q:
			if q[0] == font and q[7]:
				draw_string_outline(q[0], q[1], q[2], q[3], q[4], q[5], 3, Color(0, 0, 0, 0.8))
		for q in _text_q:
			if q[0] != font:
				continue
			if q[8]:
				draw_multiline_string(q[0], q[1], q[2], q[3], q[4], q[5], -1, q[6])
			else:
				draw_string(q[0], q[1], q[2], q[3], q[4], q[5], q[6])
	_rect_q.clear()
	_icon_q.clear()
	_text_q.clear()


# ---------- Pointer ----------

func _region_at(p: Vector2, kinds: Array = []) -> int:
	for i in range(_regions.size() - 1, -1, -1):
		if (_regions[i][0] as Rect2).has_point(p) and (kinds.is_empty() or _regions[i][1] in kinds):
			return i
	return -1


func _gui_input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm:
		_pointer = mm.position
		if not _press.is_empty():
			if not _press.get("dragging", false) and mm.position.distance_to(_press["from"]) > DRAG_START:
				_press["dragging"] = true
			if _press.get("dragging", false):
				queue_redraw()
				return
		var i := _region_at(mm.position)
		if i != _hover:
			_hover = i
			queue_redraw()
		return
	var mb := event as InputEventMouseButton
	if mb == null:
		return
	accept_event()
	_pointer = mb.position
	if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
		_release(mb.position)
		return
	if not mb.pressed:
		return
	# While the chooser is open, only it answers (a click outside closes it).
	if not _split.is_empty():
		var si := _region_at(mb.position, ["split_step", "split_set", "split_cancel", "split_move", "split_box"])
		if si < 0:
			_split = {}
			queue_redraw()
			return
		_split_click(_regions[si][1], _regions[si][2])
		return
	var i := _region_at(mb.position, ["slot", "do", "none"])
	if i < 0:
		return
	var kind: String = _regions[i][1]
	var id: String = _regions[i][2]
	if kind == "do" and mb.button_index == MOUSE_BUTTON_LEFT:
		_act(id)
		return
	if kind != "slot":
		if kind == "none" and str(_regions[i][3]) != "":
			set_message(str(_regions[i][3]))
		return
	var side := id.get_slice(":", 0)
	var item := id.get_slice(":", 1)
	var count := _count(side, item)
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		_split = {"side": side, "item": item, "max": count, "n": maxi(count / 2, 1)}
		queue_redraw()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var key := side + ":" + item
	var now := Time.get_ticks_msec()
	if mb.double_click or (_last_click["key"] == key and now - int(_last_click["t"]) < 400):
		_last_click = {"key": "", "t": 0}
		_move(side, item, count)   # double-click: the whole stack across
		return
	_last_click = {"key": key, "t": now}
	_press = {"side": side, "item": item, "count": count, "from": mb.position, "half": mb.shift_pressed, "dragging": false}


func _release(at: Vector2) -> void:
	if _press.is_empty():
		return
	var p := _press
	_press = {}
	queue_redraw()
	if not p.get("dragging", false):
		return
	var a := _region_at(at, ["area"])
	if a < 0 or _regions[a][2] == p["side"]:
		return   # dropped where it came from, or outside: nothing moves
	var n := int(p["count"])
	if p.get("half", false):
		n = maxi(n / 2, 1)
	_move(p["side"], p["item"], n)


func _split_click(kind: String, id: String) -> void:
	match kind:
		"split_step":
			_split["n"] = clampi(int(_split["n"]) + int(id), 1, int(_split["max"]))
		"split_set":
			_split["n"] = maxi(int(_split["max"]) / 2, 1) if id == "half" else int(_split["max"])
		"split_cancel":
			_split = {}
		"split_move":
			var s := _split
			_split = {}
			_move(s["side"], s["item"], int(s["n"]))
	queue_redraw()


## Asks the game to move `n` of an item from one side to the other.
func _move(side: String, item: String, n: int) -> void:
	if n <= 0:
		return
	if side == "pack" and not _accepts(item):
		set_message(str(model.get("refuse", "It doesn't go in there.")))
		return
	_act("move:%s:%s:%d" % ["in" if side == "pack" else "out", item, n])


func _act(action: String) -> void:
	if on_action.is_valid():
		on_action.call(action)


func _get_tooltip(at: Vector2) -> String:
	if not _press.is_empty() and _press.get("dragging", false):
		return ""
	var i := _region_at(at, ["slot", "do", "none"])
	return str(_regions[i][3]).replace("\\n", "\n") if i >= 0 else ""


## For the tests: every action the screen offers now.
func actions() -> PackedStringArray:
	var out := PackedStringArray()
	for b in model.get("buttons", []):
		if b.get("enabled", true):
			out.append(str(b["action"]))
	for it in model.get("pack", []):
		if _accepts(str(it["id"])):
			out.append("move:in:%s:%d" % [it["id"], it["count"]])
	for it in model.get("store", []):
		out.append("move:out:%s:%d" % [it["id"], it["count"]])
	return out


## For the tests: a drag from one slot to the other side, as the pointer does it.
func drag(side: String, item: String, half := false) -> void:
	_press = {"side": side, "item": item, "count": _count(side, item), "from": Vector2.ZERO, "half": half, "dragging": true}
	var other := STORE_AT if side == "pack" else PACK_AT
	_release(other + Vector2(30, 30))
