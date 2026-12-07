## Phase 8B (GRAPHICS_PHASE_8B_INVENTORY_EQUIPMENT_INTERFACE.md): the
## inventory and equipment screen, in the dark leather and iron of the status
## strip (Phase 8A), with a parchment card for the selected thing.
##
## Presentation only. It shows what main.gd's _inventory_model() gives it (the
## pack, the gear, the crafting recipes, all from the game's own data) and
## every button sends one of the actions the inventory always had
## (_on_inventory_action: eat, use, equip, wear, light, craft, make, bags).
## Nothing here changes an item or decides anything.
##
## Left, EQUIPMENT: what is in your hand, the armour you wear, your light (and
## the saddlebags when riding), then your five tools (the hotbar: click one to
## take it in hand). Middle, PACK: one slot per kind of item you carry, with
## its count; then CRAFTING, what you can make by hand. Right, the selected
## thing on parchment: what it is, what it does, what it is used for, and its
## action. Click to select, double-click a pack item to eat or use it; hover
## for a tooltip.
##
## Cheap like the strip: one Control, drawn in passes by texture (shapes, the
## shared icon atlas, then text), redrawn only when its data, the selection
## or the pointer's slot changes.
extends Control

const Icons = preload("res://scripts/hud_icons.gd")
const TITLE_FONT := preload("res://fonts/Cinzel-Bold.ttf")

const W := 980.0
const H := 540.0
const GOLD := Color(0.9, 0.78, 0.52)
const TEXT := Color(0.95, 0.92, 0.86)
const DIM := Color(0.68, 0.64, 0.57)
const INK := Color(0.2, 0.14, 0.08)
const INK_DIM := Color(0.38, 0.3, 0.2)
const PARCHMENT := Color(0.86, 0.79, 0.63)
const RED := Color(0.9, 0.35, 0.28)
const BAD_INK := Color(0.62, 0.16, 0.1)
const GOOD_INK := Color(0.22, 0.42, 0.16)
const SLOT := 58.0
const COLS := 5
const ROWS := 3

var on_action := Callable()
var model := {}
var show_character_button := false   # Phase 8C: set by hud.gd when the character screen exists

var _font: Font
var _title: Font
var _sel := {}          # {"kind": "pack"|"tool"|"equip"|"craft", "id": ...}
var _hover := -1        # index into _regions
var _regions: Array = []  # [Rect2, kind, id, tooltip]
var _message := ""
var _message_t := 0.0
var _last_click := {"i": -1, "t": 0}
var _frame: StyleBoxFlat
var _card: StyleBoxFlat
var draws := 0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_font = ThemeDB.fallback_font
	_title = TITLE_FONT
	set_process(false)


## New data from the game (after every action, and when the screen opens).
func show_model(m: Dictionary, action: Callable) -> void:
	model = m
	on_action = action
	if not _selection_exists():
		_sel = _default_selection()
	queue_redraw()


## A message from the game (a toast) while the screen is open: shown in its
## footer, since the screen covers where toasts appear.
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


func _default_selection() -> Dictionary:
	for t in model.get("tools", []):
		if t["held"]:
			return {"kind": "tool", "id": t["id"]}
	if not model.get("pack", []).is_empty():
		return {"kind": "pack", "id": model["pack"][0]["id"]}
	return {"kind": "tool", "id": "hands"}


func _selection_exists() -> bool:
	return not _selected().is_empty()


## The selected thing's data, or {}.
func _selected() -> Dictionary:
	if _sel.is_empty():
		return {}
	match _sel["kind"]:
		"pack":
			for r in model.get("pack", []):
				if r["id"] == _sel["id"]:
					return r
		"tool":
			for t in model.get("tools", []):
				if t["id"] == _sel["id"]:
					return t
		"equip":
			return model.get("equipment", {}).get(_sel["id"], {})
		"craft":
			for c in model.get("crafting", []):
				if c["action"] == _sel["id"]:
					return c
	return {}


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
	draw_style_box(_card, Rect2(660, 60, 304, 422))
	_rect(Rect2(5, 5, W - 10, 1), Color(0.75, 0.58, 0.33, 0.16))
	for c in [Vector2(8, 8), Vector2(W - 8, 8), Vector2(8, H - 8), Vector2(W - 8, H - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(18, 38), "Inventory", 22, GOLD)
	if show_character_button:
		# Phase 8C: to the character screen (K).
		_button(Rect2(W - 150, 16, 132, 28), "Character  (K)", "do", "character", true)
		_text(_font, Vector2(W - 160 - 560, 36), "Click to select  ·  double-click to eat or use  ·  1–5 hotbar  ·  I, Tab or Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 560)
	else:
		_text(_font, Vector2(W - 18 - 640, 36), "Click to select  ·  double-click to eat or use  ·  1–5 hotbar  ·  I, Tab or Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 640)
	_rect(Rect2(16, 50, W - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	_draw_equipment()
	_draw_pack()
	_draw_crafting()
	_draw_details()
	if _message != "":
		_text(_font, Vector2(18, H - 16), _message, 13, Color(1.0, 0.86, 0.6), HORIZONTAL_ALIGNMENT_LEFT, W - 36)
	_flush()


func _header(at: Vector2, title: String, width: float) -> void:
	_text(_title, at + Vector2(0, 12), title, 12, GOLD)
	_rect(Rect2(at + Vector2(0, 18), Vector2(width, 1)), Color(0.55, 0.42, 0.25, 0.35))


## A slot: a recessed dark tile with an iron edge; gold when it is the
## selected one, brighter when the pointer is on it.
func _slot(r: Rect2, kind: String, id: String, tip: String, empty := false, active := false) -> bool:
	var i := _regions.size()
	_regions.append([r, kind, id, tip])
	var selected: bool = not _sel.is_empty() and _sel["kind"] == kind and str(_sel["id"]) == id
	var hovered := i == _hover
	_rect(r, Color(0.035, 0.03, 0.025, 0.95) if empty else Color(0.1, 0.08, 0.06, 0.95))
	var edge := Color(0.4, 0.31, 0.19, 0.9)
	if empty:
		edge = Color(0.25, 0.2, 0.14, 0.8)
	if active:
		edge = Color(0.85, 0.66, 0.34)
	if hovered and not empty:
		edge = edge.lightened(0.25)
	if selected:
		edge = Color(1.0, 0.82, 0.45)
	_outline(r, edge, 3.0 if selected else 1.5)
	if selected:
		_rect(Rect2(r.position + Vector2(3, 3), Vector2(r.size.x - 6, 2)), Color(1, 0.85, 0.5, 0.25))
	return selected


func _draw_equipment() -> void:
	_header(Vector2(16, 60), "Equipment", 290)
	var eq: Dictionary = model.get("equipment", {})
	var held := {}
	for t in model.get("tools", []):
		if t["held"]:
			held = t
	# What is in your hand. (Phase 12D: with a shield, five rows a little closer.)
	var sh := eq.has("shield")
	var step := 60.0 if sh else 74.0
	var sz := 56.0 if sh else 64.0
	var y := 86.0
	_equip_row(Vector2(16, y), "In hand", "tool", str(held.get("id", "hands")), str(held.get("id", "hands")),
		str(held.get("name", "Bare hands")), str(held.get("stat", "")), "", true, false, sz)
	y += step
	# Armour.
	if eq.has("armour"):
		var a: Dictionary = eq["armour"]
		_equip_row(Vector2(16, y), "Armour", "equip", "armour", "cuirass", a["name"], a["stat"], "worn" if a["worn"] else "packed", a["worn"], false, sz)
	else:
		_equip_row(Vector2(16, y), "Armour", "", "", "cuirass", "None", "Made at a workbench or a forge", "", false, true, sz)
	y += step
	if sh:
		var s: Dictionary = eq["shield"]
		_equip_row(Vector2(16, y), "Shield", "", "", "shield", s["name"], s["stat"], "on your arm" if s["worn"] else "on your back", s["worn"], false, sz)
		y += step
	# Light: the lantern, or a torch.
	if eq.has("lantern"):
		var l: Dictionary = eq["lantern"]
		_equip_row(Vector2(16, y), "Light", "equip", "lantern", "lantern", "Lantern", l["stat"], "", l["lit"], false, sz)
	elif eq.has("torch"):
		var t: Dictionary = eq["torch"]
		_equip_row(Vector2(16, y), "Light", "equip", "torch", "torch", "Torch", t["stat"], "", true, false, sz)
	else:
		_equip_row(Vector2(16, y), "Light", "", "", "torch", "None", "Light a torch (R) or forge a lantern", "", false, true, sz)
	if eq.has("torch") and eq.has("lantern"):
		_text(_font, Vector2(96, y + sz + 2), "and a torch: %s" % eq["torch"]["stat"], 11, DIM)
	y += step + 4.0
	if eq.has("mount"):
		var m: Dictionary = eq["mount"]
		_equip_row(Vector2(16, y), "Saddlebags", "equip", "mount", "saddlebag", "Saddlebags", m["stat"], "", false, false, sz)
	# The five tools (the hotbar).
	_header(Vector2(16, 392), "Weapons and tools", 290)
	var x := 16.0
	for t in model.get("tools", []):
		var r := Rect2(x, 416, 52, 52)
		var tip: String = "%s  (%d)%s" % [t["name"], t["key"], "" if t["owned"] else "\nYou don't have one yet."]
		_slot(r, "tool", str(t["id"]), tip, not t["owned"], t["held"])
		_icon(str(t["id"]), r.grow(-7), Color.WHITE if t["owned"] else Color(1, 1, 1, 0.22))
		_text(_font, r.position + Vector2(4, 13), str(t["key"]), 11, GOLD if t["held"] else DIM)
		x += 58
	_text(_font, Vector2(16, 488), "Click a tool to take it in hand, or to put it away.", 11, DIM, HORIZONTAL_ALIGNMENT_LEFT, 290)


func _equip_row(at: Vector2, label: String, kind: String, id: String, icon: String, name: String, stat: String,
		state: String, active: bool, empty := false, size := 64.0) -> void:
	var r := Rect2(at, Vector2(size, size))
	_slot(r, kind if kind != "" else "none", id, "%s: %s" % [label, name], empty, active)
	_icon(icon, r.grow(-9), Color(1, 1, 1, 0.22) if empty else Color.WHITE)
	_text(_font, at + Vector2(76, 14), label.to_upper(), 10, DIM)
	_text(_font, at + Vector2(76, 32), name, 15, DIM if empty else TEXT, HORIZONTAL_ALIGNMENT_LEFT, 214)
	var line := stat
	if state != "":
		line = "%s  ·  %s" % [stat, state] if stat != "" else state
	_text(_font, at + Vector2(76, 50), line, 11, DIM, HORIZONTAL_ALIGNMENT_LEFT, 214)


func _draw_pack() -> void:
	var pack: Array = model.get("pack", [])
	_header(Vector2(322, 60), "Pack", 322)
	_text(_font, Vector2(544, 72), "%d kinds" % pack.size(), 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 100)
	for i in COLS * ROWS:
		var r := Rect2(322 + (i % COLS) * (SLOT + 8), 86 + (i / COLS) * (SLOT + 8), SLOT, SLOT)
		if i >= pack.size():
			_slot(r, "none", "", "", true)
			continue
		var it: Dictionary = pack[i]
		_slot(r, "pack", str(it["id"]), "%s  ×%d\n%s" % [it["name"], it["count"], it["category"]])
		_icon(str(it["id"]), Rect2(r.position + Vector2(8, 5), Vector2(42, 42)))
		_text(_font, Vector2(r.position.x + 4, r.end.y - 6), str(it["count"]), 14, TEXT, HORIZONTAL_ALIGNMENT_RIGHT, SLOT - 9, true)


func _draw_crafting() -> void:
	_header(Vector2(322, 296), "Craft by hand", 322)
	var have: Dictionary = model.get("have", {})
	var y := 320.0
	for c in model.get("crafting", []):
		var r := Rect2(322, y, 322, 38)
		var i := _regions.size()
		_regions.append([r, "craft", str(c["action"]), "%s\n%s" % [c["name"], c["about"]]])
		var selected: bool = not _sel.is_empty() and _sel["kind"] == "craft" and _sel["id"] == c["action"]
		_rect(r, Color(0.1, 0.08, 0.06, 0.85) if not selected else Color(0.16, 0.12, 0.07, 0.95))
		_outline(r, Color(1.0, 0.82, 0.45) if selected else (Color(0.55, 0.43, 0.26) if i == _hover else Color(0.3, 0.24, 0.16)), 2.0 if selected else 1.0)
		_icon(str(c["id"]), Rect2(r.position + Vector2(5, 4), Vector2(30, 30)), Color.WHITE if not c["done"] else Color(1, 1, 1, 0.4))
		_text(_font, r.position + Vector2(42, 16), str(c["name"]), 13, TEXT if not c["done"] else DIM, HORIZONTAL_ALIGNMENT_LEFT, 150)
		# The cost: each material's icon and count, red where you are short.
		var x := r.position.x + 42.0
		for item in c["cost"]:
			var need := int(c["cost"][item])
			var short := int(have.get(item, 0)) < need
			_icon(str(item), Rect2(x, r.position.y + 20, 15, 15))
			_text(_font, Vector2(x + 17, r.position.y + 33), str(need), 11, RED if short and not c["done"] else DIM)
			x += 44.0
		_button(Rect2(r.end.x - 74, r.position.y + 6, 68, 26), "Owned" if c["done"] and c["action"].begins_with("make") else ("Lit" if c["done"] else "Craft"),
			"do", str(c["action"]), bool(c["enabled"]))
		y += 42


func _button(r: Rect2, label: String, kind: String, id: String, enabled: bool) -> void:
	var i := _regions.size()
	_regions.append([r, kind if enabled else "none", id, ""])
	var hovered := i == _hover and enabled
	_rect(r, Color(0.3, 0.2, 0.09) if enabled else Color(0.12, 0.1, 0.08, 0.8))
	if hovered:
		_rect(r, Color(1, 0.85, 0.5, 0.12))
	_outline(r, Color(0.85, 0.66, 0.34) if enabled else Color(0.3, 0.25, 0.18), 1.5)
	_text(_font, Vector2(r.position.x, r.position.y + r.size.y / 2.0 + 5), label, 13, TEXT if enabled else DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


## The parchment card: the selected thing, in full.
func _draw_details() -> void:
	var d := _selected()
	var at := Vector2(678, 78)
	var w := 268.0
	if d.is_empty():
		_text(_font, at + Vector2(0, 20), "Select something to see it here.", 13, INK_DIM, HORIZONTAL_ALIGNMENT_LEFT, w)
		return
	var icon_id := str(d.get("id", ""))
	if _sel["kind"] == "equip" and _sel["id"] == "armour":
		icon_id = "cuirass"
	_icon(icon_id, Rect2(at, Vector2(56, 56)))
	_text(_title, at + Vector2(66, 22), str(d.get("name", "")), 16, INK, HORIZONTAL_ALIGNMENT_LEFT, w - 66)
	var sub := ""
	match _sel["kind"]:
		"pack":
			sub = "%s  ·  ×%d" % [d["category"], d["count"]]
		"tool":
			sub = ("In hand" if d["held"] else ("Key %d" % d["key"])) if d["owned"] else "Not yet yours"
			if d.get("stat", "") != "":
				sub = "%s  ·  %s" % [d["stat"], sub]
		"equip":
			sub = str(d.get("stat", ""))
		"craft":
			sub = "Craft by hand" + (("  ·  key %s" % d["key"]) if d.has("key") else "")
	_text(_font, at + Vector2(66, 44), sub, 12, INK_DIM, HORIZONTAL_ALIGNMENT_LEFT, w - 66)
	_rect(Rect2(at + Vector2(0, 66), Vector2(w, 1)), Color(0.42, 0.31, 0.18, 0.5))
	var y := at.y + 88.0
	y = _para(Vector2(at.x, y), str(d.get("about", "")), w, 13, INK)
	if d.has("detail"):
		y = _para(Vector2(at.x, y + 4), str(d["detail"]), w, 12, INK_DIM)
	if _sel["kind"] == "pack" and not (d.get("uses", []) as Array).is_empty():
		var uses: Array = d["uses"]
		var listed := ", ".join(PackedStringArray(uses.slice(0, 7)))
		if uses.size() > 7:
			listed += " and %d more" % (uses.size() - 7)
		_text(_title, Vector2(at.x, y + 14), "Used for", 11, INK)
		y = _para(Vector2(at.x, y + 20), listed + ".", w, 12, INK_DIM)
	if _sel["kind"] == "craft":
		_text(_title, Vector2(at.x, y + 14), "Needs", 11, INK)
		var have: Dictionary = model.get("have", {})
		var x := at.x
		for item in d["cost"]:
			var short := int(have.get(item, 0)) < int(d["cost"][item])
			_icon(str(item), Rect2(x, y + 22, 18, 18))
			_text(_font, Vector2(x + 21, y + 36), "%d / %d" % [int(have.get(item, 0)), int(d["cost"][item])], 12, BAD_INK if short else GOOD_INK)
			x += 76.0
		y += 44
	# The action, at the bottom of the card.
	var action := ""
	var label := ""
	var enabled := true
	var why := ""
	match _sel["kind"]:
		"pack", "equip":
			action = str(d.get("action", ""))
			label = str(d.get("action_label", ""))
			enabled = bool(d.get("enabled", true))
			why = str(d.get("why_not", ""))
		"tool":
			if d["owned"] and not (d["id"] == "hands" and d["held"]):
				action = str(d["action"])
				label = str(d["action_label"])
		"craft":
			action = str(d["action"])
			label = "Craft"
			enabled = bool(d["enabled"])
			if d["done"]:
				label = "Owned" if action.begins_with("make") else "Already lit"
	if action != "":
		_button(Rect2(at.x, 422, w, 34), label, "do", action, enabled)
		if not enabled and why != "":
			_text(_font, Vector2(at.x, 414), why, 11, BAD_INK, HORIZONTAL_ALIGNMENT_LEFT, w)


## Wrapped text; returns where it ends.
func _para(at: Vector2, text: String, width: float, fsize: int, color: Color) -> float:
	if text == "":
		return at.y
	var h := _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, fsize).y
	_text_q.append([_font, at + Vector2(0, fsize), text, HORIZONTAL_ALIGNMENT_LEFT, width, fsize, color, false, true])
	return at.y + h + 4


# ---------- Drawing in passes (as the status strip does) ----------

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
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	var i := _region_at(mb.position)
	if i < 0:
		return
	var kind: String = _regions[i][1]
	var id: String = _regions[i][2]
	var now := Time.get_ticks_msec()
	var double: bool = mb.double_click or (_last_click["i"] == i and now - int(_last_click["t"]) < 400)
	_last_click = {"i": i, "t": now}
	match kind:
		"pack":
			_sel = {"kind": "pack", "id": id}
			queue_redraw()
			if double:
				var d := _selected()
				if str(d.get("action", "")) != "" and bool(d.get("enabled", true)):
					_act(str(d["action"]))
		"tool":
			_sel = {"kind": "tool", "id": id}
			queue_redraw()
			for t in model.get("tools", []):
				if t["id"] == id and t["owned"]:
					_act(str(t["action"]))   # click a tool: take it in hand (or put it away), as the hotbar does
		"equip":
			_sel = {"kind": "equip", "id": id}
			queue_redraw()
		"craft":
			_sel = {"kind": "craft", "id": id}
			queue_redraw()
		"do":
			_act(id)


func _act(action: String) -> void:
	if on_action.is_valid():
		on_action.call(action)


func _get_tooltip(at: Vector2) -> String:
	var i := _region_at(at)
	return str(_regions[i][3]) if i >= 0 else ""


## For the tests: every action the screen offers now (the tools you own,
## the pack's eat and use, the equipment's, the crafts you can afford).
func actions() -> PackedStringArray:
	var out := PackedStringArray()
	for t in model.get("tools", []):
		if t["owned"]:
			out.append(str(t["action"]))
	for p in model.get("pack", []):
		if str(p.get("action", "")) != "" and bool(p.get("enabled", true)):
			out.append(str(p["action"]))
	for k in model.get("equipment", {}):
		var e: Dictionary = model["equipment"][k]
		if str(e.get("action", "")) != "":
			out.append(str(e["action"]))
	for c in model.get("crafting", []):
		if c["enabled"]:
			out.append(str(c["action"]))
	return out


## For the tests: select something as a click would.
func select(kind: String, id: String) -> void:
	_sel = {"kind": kind, "id": id}
	queue_redraw()
