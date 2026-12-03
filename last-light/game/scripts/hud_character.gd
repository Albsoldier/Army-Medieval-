## Phase 8C (GRAPHICS_PHASE_8C_CHARACTER_PROGRESSION_INTERFACE.md): the
## character screen (K), in the leather, iron and parchment of the status strip
## and the inventory (phases 8A and 8B).
##
## Left: your survivor in 3D (character_preview.gd), as dressed now; drag to
## turn. Middle: the attributes the game has, each from the player's own
## values and functions (health, stamina, hunger, warmth, sanity; attack,
## reach, strikes, defence, cold, speed), with tooltips that say what they do.
## Right: what you have on you (the inventory's own equipment data) and a way
## to the inventory, then the survival record the game keeps (days lived,
## longest life, places found, raider camps, army ranks, village).
##
## Last Light has no levels, experience, skill or attribute points: none are
## shown. Presentation only: it reads main.gd's _character_model() and changes
## nothing; its one button opens the inventory.
extends Control

const Icons = preload("res://scripts/hud_icons.gd")
const TITLE_FONT := preload("res://fonts/Cinzel-Bold.ttf")
const Preview = preload("res://scripts/character_preview.gd")

const W := 980.0
const H := 560.0
const GOLD := Color(0.9, 0.78, 0.52)
const TEXT := Color(0.95, 0.92, 0.86)
const DIM := Color(0.68, 0.64, 0.57)
const INK := Color(0.2, 0.14, 0.08)
const INK_DIM := Color(0.38, 0.3, 0.2)
const PARCHMENT := Color(0.86, 0.79, 0.63)
const BAR := {"health": Color(0.74, 0.17, 0.13), "stamina": Color(0.62, 0.74, 0.24), "hunger": Color(0.82, 0.55, 0.25),
	"warmth": Color(0.86, 0.42, 0.18), "sanity": Color(0.75, 0.7, 0.42)}
const PREVIEW_RECT := Rect2(20, 62, 300, 400)

var on_action := Callable()
var model := {}
var preview: SubViewport
var draws := 0

var _font: Font
var _title: Font
var _regions: Array = []   # [Rect2, kind, id, tooltip]
var _hover := -1
var _dragging := false
var _frame: StyleBoxFlat
var _card: StyleBoxFlat


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_font = ThemeDB.fallback_font
	_title = TITLE_FONT


## Opens with the game's data and a fresh preview of `player` (read only).
func open(m: Dictionary, action: Callable, player: Node3D) -> void:
	model = m
	on_action = action
	close_preview()
	preview = Preview.new()
	preview.size = Vector2i(int(PREVIEW_RECT.size.x), int(PREVIEW_RECT.size.y))
	add_child(preview)
	preview.build_from(player)
	queue_redraw()


## Frees the preview and everything it loaded (the screen is closing).
func close_preview() -> void:
	if preview:
		remove_child(preview)
		preview.queue_free()
		preview = null


# ---------- Drawing ----------

func _draw() -> void:
	draws += 1
	_regions.clear()
	if _frame == null:
		_frame = StyleBoxFlat.new()
		_frame.bg_color = Color(0.085, 0.068, 0.05, 0.9)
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
	draw_style_box(_card, Rect2(664, 300, 300, 244))
	# The portrait: a dark, softly lit niche for the model.
	_rect(PREVIEW_RECT, Color(0.05, 0.04, 0.035, 0.95))
	_rect(Rect2(PREVIEW_RECT.position, Vector2(PREVIEW_RECT.size.x, 140)), Color(0.16, 0.12, 0.08, 0.35))
	_rect(Rect2(PREVIEW_RECT.position + Vector2(0, PREVIEW_RECT.size.y - 70), Vector2(PREVIEW_RECT.size.x, 70)), Color(0.12, 0.09, 0.06, 0.6))
	_outline(PREVIEW_RECT, Color(0.42, 0.32, 0.19), 1.5)
	for c in [Vector2(8, 8), Vector2(W - 8, 8), Vector2(8, H - 8), Vector2(W - 8, H - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(18, 38), "Character", 22, GOLD)
	_button(Rect2(W - 150, 16, 132, 28), "Inventory  (I)", "inventory")
	_text(_font, Vector2(W - 160 - 420, 36), "K or Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 420)
	_rect(Rect2(16, 52, W - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	_regions.append([PREVIEW_RECT, "preview", "", "Drag to turn"])
	_text(_title, Vector2(20, 490), str(model.get("name", "")), 18, GOLD, HORIZONTAL_ALIGNMENT_CENTER, 300)
	_text(_font, Vector2(20, 510), str(model.get("subtitle", "")), 12, DIM, HORIZONTAL_ALIGNMENT_CENTER, 300)
	_text(_font, Vector2(20, 530), "Drag to turn", 11, Color(DIM, 0.7), HORIZONTAL_ALIGNMENT_CENTER, 300)
	_draw_attributes()
	_draw_equipment()
	_draw_record()
	_flush()


func _header(at: Vector2, title: String, width: float, ink := false) -> void:
	_text(_title, at + Vector2(0, 12), title, 12, INK if ink else GOLD)
	_rect(Rect2(at + Vector2(0, 18), Vector2(width, 1)), Color(0.42, 0.31, 0.18, 0.5) if ink else Color(0.55, 0.42, 0.25, 0.35))


func _draw_attributes() -> void:
	_header(Vector2(340, 62), "Condition", 306)
	var y := 88.0
	for v in model.get("vitals", []):
		var r := Rect2(340, y, 306, 26)
		_regions.append([r, "tip", "", "%s %d / %d\n%s" % [v["name"], int(ceil(float(v["value"]))), int(v["max"]), v["tip"]]])
		_icon(str(v["id"]), Rect2(340, y + 2, 20, 20))
		_text(_font, Vector2(368, y + 17), str(v["name"]), 13, TEXT)
		var bar := Rect2(452, y + 7, 140, 10)
		_rect(bar.grow(2), Color(0.07, 0.06, 0.05))
		_outline(bar.grow(2), Color(0.45, 0.36, 0.22), 1.0)
		_rect(bar, Color(0.04, 0.035, 0.03))
		var f := clampf(float(v["value"]) / maxf(float(v["max"]), 1.0), 0.0, 1.0)
		if f > 0.0:
			_rect(Rect2(bar.position, Vector2(bar.size.x * f, bar.size.y)), BAR.get(v["id"], GOLD))
			_rect(Rect2(bar.position, Vector2(bar.size.x * f, 3)), Color(1, 1, 1, 0.16))
		_text(_font, Vector2(600, y + 17), "%d" % int(ceil(float(v["value"]))), 13, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 46)
		y += 28
	_header(Vector2(340, 238), "Combat and movement", 306)
	y = 262.0
	for st in model.get("stats", []):
		var r := Rect2(340, y, 306, 42)
		_regions.append([r, "tip", "", "%s: %s\n%s" % [st["name"], st["value"], st["tip"]]])
		_rect(r, Color(0.1, 0.08, 0.06, 0.55))
		_icon(str(st["id"]), Rect2(346, y + 7, 28, 28))
		_text(_font, Vector2(384, y + 18), str(st["name"]).to_upper(), 10, DIM)
		_text(_font, Vector2(384, y + 35), str(st["value"]), 15, TEXT, HORIZONTAL_ALIGNMENT_LEFT, 120)
		_text(_font, Vector2(500, y + 35), str(st["detail"]), 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 140)
		y += 46


func _draw_equipment() -> void:
	_header(Vector2(664, 62), "On you", 300)
	var eq: Dictionary = model.get("equipment", {})
	var held: Dictionary = model.get("held", {})
	var rows := []
	rows.append(["In hand", str(held.get("id", "hands")), str(held.get("name", "Hands")), str(held.get("stat", "")), false])
	if eq.has("armour"):
		rows.append(["Armour", "cuirass", eq["armour"]["name"], "%s  ·  %s" % [eq["armour"]["stat"], "worn" if eq["armour"]["worn"] else "packed"], false])
	else:
		rows.append(["Armour", "cuirass", "None", "", true])
	if eq.has("lantern"):
		rows.append(["Light", "lantern", "Lantern", eq["lantern"]["stat"], false])
	elif eq.has("torch"):
		rows.append(["Light", "torch", "Torch", eq["torch"]["stat"], false])
	else:
		rows.append(["Light", "torch", "None", "", true])
	var y := 88.0
	for row in rows:
		var r := Rect2(664, y, 46, 46)
		_regions.append([r, "inventory", "", "%s: %s\nClick to open the inventory." % [row[0], row[2]]])
		_rect(r, Color(0.035, 0.03, 0.025, 0.95) if row[4] else Color(0.1, 0.08, 0.06, 0.95))
		_outline(r, Color(0.25, 0.2, 0.14) if row[4] else Color(0.55, 0.43, 0.26), 1.5)
		_icon(row[1], r.grow(-6), Color(1, 1, 1, 0.22) if row[4] else Color.WHITE)
		_text(_font, Vector2(720, y + 14), str(row[0]).to_upper(), 10, DIM)
		_text(_font, Vector2(720, y + 31), str(row[2]), 14, DIM if row[4] else TEXT, HORIZONTAL_ALIGNMENT_LEFT, 244)
		_text(_font, Vector2(720, y + 45), str(row[3]), 11, DIM, HORIZONTAL_ALIGNMENT_LEFT, 244)
		y += 52
	# The tools you carry (the hotbar), small, as in the inventory.
	var x := 664.0
	for t in model.get("tools", []):
		var r := Rect2(x, 248, 34, 34)
		_regions.append([r, "inventory", "", "%s  (%d)%s" % [t["name"], t["key"], "" if t["owned"] else "\nYou don't have one yet."]])
		_rect(r, Color(0.1, 0.08, 0.06, 0.95) if t["owned"] else Color(0.035, 0.03, 0.025, 0.95))
		_outline(r, Color(0.85, 0.66, 0.34) if t["held"] else Color(0.35, 0.28, 0.18), 2.0 if t["held"] else 1.0)
		_icon(str(t["id"]), r.grow(-5), Color.WHITE if t["owned"] else Color(1, 1, 1, 0.22))
		x += 40


func _draw_record() -> void:
	_header(Vector2(680, 314), "Survival record", 268, true)
	var y := 336.0
	for rec in model.get("record", []):
		var r := Rect2(680, y, 268, 24)
		_regions.append([r, "tip", "", "%s: %s\n%s" % [rec["name"], rec["value"], rec["tip"]]])
		_icon(str(rec["id"]), Rect2(680, y + 2, 18, 18))
		_text(_font, Vector2(704, y + 16), str(rec["name"]), 12, INK_DIM)
		var value := str(rec["value"])
		if rec.has("detail") and str(rec["detail"]) != "":
			value += "  (%s)" % rec["detail"]
		_text(_font, Vector2(790, y + 16), value, 12, INK, HORIZONTAL_ALIGNMENT_RIGHT, 158)
		y += 24
	_text(_font, Vector2(680, 524), "Last Light has no levels or experience:", 10, INK_DIM, HORIZONTAL_ALIGNMENT_LEFT, 268)
	_text(_font, Vector2(680, 537), "you grow by your gear, your army and your village.", 10, INK_DIM, HORIZONTAL_ALIGNMENT_LEFT, 268)


func _button(r: Rect2, label: String, id: String) -> void:
	var i := _regions.size()
	_regions.append([r, "do", id, ""])
	_rect(r, Color(0.3, 0.2, 0.09))
	if i == _hover:
		_rect(r, Color(1, 0.85, 0.5, 0.12))
	_outline(r, Color(0.85, 0.66, 0.34), 1.5)
	_text(_font, Vector2(r.position.x, r.position.y + r.size.y / 2.0 + 5), label, 13, TEXT, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


# ---------- Drawing in passes (as the strip and the inventory do) ----------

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
	_text_q.append([font, at, text, align, width, fsize, color])


func _flush() -> void:
	for q in _rect_q:
		draw_rect(q[0], q[1])
	if preview:
		# The survivor, over the niche's backdrop and under the frame's text.
		draw_texture_rect(preview.get_texture(), PREVIEW_RECT.grow(-1.5), false)
	for q in _icon_q:
		Icons.draw(self, q[0], q[1], q[2])
	for font in [_font, _title]:
		for q in _text_q:
			if q[0] == font:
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
		if _dragging and preview:
			preview.turn(mm.relative.x * 0.012)
			return
		var i := _region_at(mm.position)
		if i != _hover:
			_hover = i
			queue_redraw()
		return
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	if not mb.pressed:
		_dragging = false
		return
	var i := _region_at(mb.position)
	if i < 0:
		return
	match _regions[i][1]:
		"preview":
			_dragging = true
		"inventory", "do":
			if on_action.is_valid():
				on_action.call("inventory")


func _get_tooltip(at: Vector2) -> String:
	var i := _region_at(at)
	return str(_regions[i][3]) if i >= 0 else ""
