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
## Phase 14C (GRAPHICS_PHASE_14C_SETTLEMENT_UPGRADES.md): its level beside
## its name, the work on an upgrade as the progress bar, and a third button,
## P: upgrade (greyed when you can't, its tip saying why and what it costs).
##
## Phase 14A (GRAPHICS_PHASE_14A_ADVANCED_BUILDING_SYSTEM.md): a row below
## with what it cost (chips) and what taking it down gives back now, which way
## it faces and what it stops; shown in build mode too, for the building you
## aim at. Off with ?buildSystem=0 (with_costs false: the 8D card).
extends "res://scripts/hud_draw.gd"

const WIDTH := 410.0
const HEIGHT := 96.0
const FOOT := 30.0                 # Phase 14A: the cost row
static var with_costs := false     # set by main.gd before the first card

var model: Dictionary = {}


func _init() -> void:
	super()
	custom_minimum_size = Vector2(WIDTH, HEIGHT + (FOOT if with_costs else 0.0))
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
	var cat := str(model.get("category", "")).to_upper()
	if model.has("level"):
		cat = "LEVEL %d/%d  ·  %s" % [int(model["level"]), int(model["max_level"]), cat]   # Phase 14C
	_text(_font, Vector2(x + nw + 8, 27), cat, 10, DIM)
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
			break   # (the cost row starts at HEIGHT)
		_text(_font, Vector2(x, y), _fit(str(line), 214, 11), 11, DIM)
		y += 15
	_regions.append([Rect2(x, 14, 216, HEIGHT - 20), "tip", "", "\n".join(PackedStringArray(model.get("lines", [])))])
	if with_costs and model.has("cost"):
		# Phase 14A: what it cost, what taking it down gives back now, which way it faces.
		var fy := HEIGHT - 2.0
		_rect(Rect2(12, fy - 4, WIDTH - 24, 1), LINE)
		_text(_font, Vector2(12, fy + 16), "COST", 9, DIM)
		var have := {}
		for item in model["cost"]:
			have[item] = 1 << 20   # (shown as plain chips, not against your pack)
		var cx := _chips(Vector2(46, fy + 4), model["cost"], have, 14.0, 11)
		var refund: Dictionary = model.get("refund", {})
		_text(_font, Vector2(cx + 10, fy + 16), "BACK IF TAKEN DOWN", 9, DIM)
		var rx := cx + 10 + _font.get_string_size("BACK IF TAKEN DOWN", HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 6
		if refund.is_empty():
			_text(_font, Vector2(rx, fy + 16), "nothing", 11, DIM)
		else:
			var rhave := {}
			for item in refund:
				rhave[item] = 1 << 20
			rx = _chips(Vector2(rx, fy + 4), refund, rhave, 14.0, 11)
		var facing := str(model.get("facing", ""))
		if facing != "":
			_text(_font, Vector2(WIDTH - 12 - 110, fy + 16), "Faces " + facing, 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 110)
	# Its actions, with their keys.
	var bx := WIDTH - 104
	var use := str(model.get("use", ""))
	var three := model.has("upgrade")   # Phase 14C: three buttons, closer together
	var ys := [10.0, 37.0, 64.0] if three else [16.0, 52.0]
	var bh := 24.0 if three else 26.0
	if use != "":
		_key(Rect2(bx, ys[0], 18, bh), "E")
		_button(Rect2(bx + 20, ys[0], 74, bh), use, "use", true, str(model.get("use_tip", use)), 11)
	if three:
		_key(Rect2(bx, ys[1], 18, bh), "P")
		_button(Rect2(bx + 20, ys[1], 74, bh), "Upgrade", "upgrade", bool(model["upgrade"]), str(model.get("upgrade_tip", "")), 11)
	if model.get("can_demolish", true):
		_key(Rect2(bx, ys[ys.size() - 1], 18, bh), "X")
		_button(Rect2(bx + 20, ys[ys.size() - 1], 74, bh), "Take down", "demolish", true, str(model.get("demolish_tip", "")), 11)
	_flush()
