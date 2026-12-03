## Phase 8D (GRAPHICS_PHASE_8D_BUILDING_ARMY_MANAGEMENT_UI.md): the panel for
## the soldiers you have selected (drag a box round them, or Y for all), at
## the left under the status strip, out of the way of the field.
##
## One soldier: name, kind and rank, health, kills and the next rank, damage
## (and a centurion's +1 when he is near), orders, formation and the kit he
## carries. Several: how many of each kind, their health together, who is
## wounded, their orders, and the first few by name. Every value is the
## soldier's own (soldier.gd): there are no levels or experience to show.
## Deselect sends Esc's action; Formation, Z's.
extends "res://scripts/hud_draw.gd"

const WIDTH := 270.0

var model: Dictionary = {}


func _init() -> void:
	super()
	custom_minimum_size = Vector2(WIDTH, 120)
	size = custom_minimum_size


func show_model(m: Dictionary, action: Callable) -> void:
	on_action = action
	if m == model:
		return
	model = m
	var h := 0.0
	if int(m.get("count", 0)) == 1:
		h = 236.0
	elif not m.is_empty():
		h = 158.0 + (m["kinds"] as Array).size() * 20.0 + (m["members"] as Array).size() * 17.0 + (14.0 if int(m.get("more", 0)) > 0 else 0.0)
	custom_minimum_size = Vector2(WIDTH, h)
	size = custom_minimum_size
	queue_redraw()


func _draw() -> void:
	draws += 1
	_regions.clear()
	if model.is_empty():
		return
	_draw_frame(Rect2(Vector2.ZERO, size), 0.86)
	var y := 0.0
	if int(model["count"]) == 1:
		y = _one()
	else:
		y = _many()
	# Orders for the selection: the same as Esc and Z.
	_button(Rect2(12, y, 118, 24), "Deselect  (Esc)", "deselect", true, "Let go of the selection (Esc)", 11)
	_button(Rect2(WIDTH - 130, y, 118, 24), "Formation  (Z)", "formation", true,
		"Change the army's formation: line, shield wall, wedge (Z)", 11)
	_flush()


func _header(kind: String, title: String, sub: String) -> void:
	var ir := Rect2(12, 12, 44, 44)
	_rect(ir, Color(0.16, 0.12, 0.08, 0.9))
	_outline(ir, Color(0.62, 0.48, 0.26), 1.0)
	_icon("u_" + kind, ir.grow(-4))
	_text(_title, Vector2(64, 30), _fit(title, WIDTH - 76, 14, _title), 14, GOLD)
	_text(_font, Vector2(64, 49), _fit(sub, WIDTH - 76, 12), 12, DIM)


func _hp_row(y: float, hp: float, mx: float, label := "") -> void:
	var frac := hp / maxf(mx, 1.0)
	_icon("health", Rect2(12, y - 11, 14, 14))
	_bar(Rect2(30, y - 9, 140, 10), frac, health_color(frac))
	_text(_font, Vector2(178, y), "%d / %d%s" % [ceili(hp), int(mx), label], 11, TEXT)


func _row(y: float, label: String, value: String, color := TEXT) -> void:
	_text(_font, Vector2(14, y), label, 11, DIM)
	_text(_font, Vector2(86, y), _fit(value, WIDTH - 98, 12), 12, color)


func _one() -> float:
	var m := model
	_header(str(m["kind"]), str(m["name"]), "%s %s" % [m["rank"], str(m["kind_name"]).to_lower()])
	_hp_row(76, float(m["hp"]), float(m["max_hp"]))
	var y := 98.0
	var kills := int(m["kills"])
	_row(y, "Kills", "%d%s" % [kills, ("  ·  %s" % m["next"]) if str(m["next"]) != "" else "  ·  highest rank"])
	y += 18
	var dmg := "%d" % int(m["damage"])
	if m.get("inspired", false):
		dmg += "  (+1, a centurion is near)"
	_row(y, "Damage", dmg, GREEN if m.get("inspired", false) else TEXT)
	y += 18
	_row(y, "Reach", "%d  ·  speed %d" % [int(m["reach"]), int(m["speed"])])
	y += 18
	_row(y, "Orders", str(m["orders"]))
	y += 18
	_row(y, "Formation", str(m["formation"]).capitalize())
	y += 18
	_row(y, "Kit", "  ·  ".join(PackedStringArray(m["equipment"])))
	_regions.append([Rect2(12, y - 12, WIDTH - 24, 16), "tip", "", "Kit: " + ", ".join(PackedStringArray(m["equipment"]))])
	return y + 14


func _many() -> float:
	var m := model
	var kinds: Array = m["kinds"]
	var first := str(kinds[0][0]) if not kinds.is_empty() else "legionary"
	_header(first, "%d soldiers" % int(m["count"]), "Formation: %s" % str(m["formation"]))
	var y := 76.0
	_hp_row(y, float(m["hp"]), float(m["max_hp"]), "  ·  %d wounded" % int(m["wounded"]) if int(m["wounded"]) > 0 else "")
	y += 20
	for k in kinds:
		_icon("u_" + str(k[0]), Rect2(14, y - 13, 16, 16))
		_text(_font, Vector2(36, y), "%s  ×  %d" % [k[1], int(k[2])], 12, TEXT)
		y += 20
	_text(_font, Vector2(14, y), _fit(", ".join(PackedStringArray(m["orders"])), WIDTH - 28, 11), 11, DIM)
	_regions.append([Rect2(12, y - 12, WIDTH - 24, 16), "tip", "", "Orders: " + ", ".join(PackedStringArray(m["orders"]))])
	y += 8
	_rect(Rect2(12, y, WIDTH - 24, 1), LINE)
	y += 16
	for s in m["members"]:
		var frac := float(s[2]) / maxf(float(s[3]), 1.0)
		_icon("u_" + str(s[1]), Rect2(14, y - 11, 13, 13))
		_text(_font, Vector2(32, y), _fit(str(s[0]), 150, 11), 11, TEXT)
		_bar(Rect2(188, y - 8, 68, 8), frac, health_color(frac))
		y += 17
	if int(m.get("more", 0)) > 0:
		_text(_font, Vector2(32, y), "and %d more" % int(m["more"]), 11, DIM)
		y += 14
	return y + 2
