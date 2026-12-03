## Phase 8D (GRAPHICS_PHASE_8D_BUILDING_ARMY_MANAGEMENT_UI.md): the card for
## the building you stand next to, in place of its line of hint text.
##
## Its picture, name and group; its health as a bar (and whether it needs
## repair); what it is doing (what is stored, how far the wheat has grown,
## the gold in the vault, your army against the barracks' room, how far a
## tower shoots); and its two actions with their keys: E (the same thing E
## did: open, recruit, harvest, repair) and X (take it down, after asking,
## with the refund). The buttons call the same functions as the keys.
##
## Buildings here go up at once and have no upgrades, so there is no
## construction progress or upgrade button to show (see the report).
extends "res://scripts/hud_draw.gd"

const WIDTH := 410.0
const HEIGHT := 96.0

var model: Dictionary = {}


func _init() -> void:
	super()
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	size = custom_minimum_size


func show_model(m: Dictionary, action: Callable) -> void:
	on_action = action
	if m == model:
		return
	model = m
	queue_redraw()


func _draw() -> void:
	draws += 1
	_regions.clear()
	if model.is_empty():
		return
	_draw_frame(Rect2(Vector2.ZERO, size), 0.86)
	var kind := str(model["kind"])
	var ir := Rect2(12, 14, 64, 64)
	_rect(ir, Color(0.16, 0.12, 0.08, 0.9))
	_outline(ir, Color(0.62, 0.48, 0.26), 1.0)
	_icon("b_" + kind, ir.grow(-5))
	var x := 88.0
	var name := str(model["name"])
	_text(_title, Vector2(x, 28), name, 15, GOLD)
	var nw := _title.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	_text(_font, Vector2(x + nw + 8, 27), str(model.get("category", "")).to_upper(), 10, DIM)
	# Health.
	var hp := float(model["hp"])
	var mx := maxf(float(model["max_hp"]), 1.0)
	var frac := hp / mx
	_icon("health", Rect2(x, 36, 14, 14))
	_bar(Rect2(x + 18, 38, 120, 10), frac, health_color(frac))
	var cond := "Sound" if frac >= 0.995 else ("Damaged" if frac > 0.4 else "Badly damaged")
	_text(_font, Vector2(x + 144, 48), "%d / %d  ·  %s" % [ceili(hp), int(mx), cond], 11, TEXT if frac >= 0.995 else RED)
	# What it is doing.
	var y := 66.0
	var prog := float(model.get("progress", -1.0))
	if prog >= 0.0:
		_bar(Rect2(x, y - 9, 80, 10), prog, Color(0.85, 0.7, 0.28))
		_text(_font, Vector2(x + 86, y), _fit(str(model.get("progress_label", "")), 210, 11), 11, TEXT)
		y += 16
	for line in model.get("lines", []):
		if y > HEIGHT - 6:
			break
		_text(_font, Vector2(x, y), _fit(str(line), 214, 11), 11, DIM)
		y += 15
	_regions.append([Rect2(x, 14, 216, HEIGHT - 20), "tip", "", "\n".join(PackedStringArray(model.get("lines", [])))])
	# Its actions, with their keys.
	var bx := WIDTH - 104
	var use := str(model.get("use", ""))
	if use != "":
		_key(Rect2(bx, 16, 18, 26), "E")
		_button(Rect2(bx + 20, 16, 74, 26), use, "use", true, str(model.get("use_tip", use)), 11)
	if model.get("can_demolish", true):
		_key(Rect2(bx, 52, 18, 26), "X")
		_button(Rect2(bx + 20, 52, 74, 26), "Take down", "demolish", true, str(model.get("demolish_tip", "")), 11)
	_flush()
