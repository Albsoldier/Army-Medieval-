## Phase 8D (GRAPHICS_PHASE_8D_BUILDING_ARMY_MANAGEMENT_UI.md): the build
## palette, shown in build mode (B) in place of the line of text it had.
##
## The same two pages the keys and Tab always turned, sorted into the groups
## they were already in (walls, camp, army, workshops, treasure; defences,
## village), each building a card: its key, its picture, its cost (red where
## you have too few). What you can't build is dimmed, and its tooltip says
## why. Above the cards, the chosen building: health, what it stops, its
## cost against what you carry, and what happens if you click now (the same
## words as before: "You can't build there.", "X: take down this ...").
##
## Presentation only. Clicking a card picks it (as its number key does),
## a page tab turns the page (as Tab does), Done leaves build mode (as B
## does). Placing, the ghost, costs and refunds are main.gd's, unchanged.
##
## Phase 14A: each card's group comes from building_catalog.gd (the model's
## "category"; GROUPS below is 8D's, kept for ?buildSystem=0); the chosen
## building shows what else it needs (at the water's edge, at most so many)
## and how it turns: a Turn button and its key, R, with the way it faces.
extends "res://scripts/hud_draw.gd"

const CARD := Vector2(70, 76)
const GAP := 4.0
const GROUP_GAP := 10.0
const PAD := 14.0
const WIDTH := 944.0
const HEIGHT := 184.0
## The group each building is in, by the page order (presentation only).
const GROUPS := {"wood_wall": "Walls", "stone_wall": "Walls", "gate": "Walls",
	"torch_post": "Camp", "chest": "Camp", "tent": "Camp", "barracks": "Army",
	"workbench": "Workshops", "forge": "Workshops", "smokehouse": "Workshops", "dock": "Workshops",
	"vault": "Treasure", "archer_tower": "Defences", "spike_trap": "Defences", "oil_gate": "Defences",
	"field": "Village", "house": "Village", "beacon": "Defences"}
const BLOCKS := {"all": "Blocks everyone", "wolves": "Stops wolves; your people pass", "none": "Can be walked over"}

var model: Dictionary = {}


func _init() -> void:
	super()
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	size = custom_minimum_size


## The palette's contents (main.gd's _build_palette_model()). Redraws only if they changed.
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
	_draw_frame(Rect2(Vector2.ZERO, size), 0.88)
	var have: Dictionary = model.get("have", {})
	var sel: Dictionary = model.get("sel", {})
	# The chosen building.
	if not sel.is_empty():
		var kind := str(sel["kind"])
		_rect(Rect2(PAD - 2, 10, 46, 46), Color(0.16, 0.12, 0.08, 0.9))
		_outline(Rect2(PAD - 2, 10, 46, 46), Color(0.62, 0.48, 0.26), 1.0)
		_icon("b_" + kind, Rect2(PAD + 1, 13, 40, 40))
		var nx := PAD + 54
		var name := str(sel["name"])
		_text(_title, Vector2(nx, 28), name, 15, GOLD)
		var nw := _title.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		_text(_font, Vector2(nx + nw + 10, 27), str(sel.get("category", GROUPS.get(kind, ""))).to_upper(), 10, DIM)
		var stats := "Health %d  ·  %s  ·  Cost " % [int(sel["hp"]), BLOCKS.get(str(sel["blocks"]), "")]
		_text(_font, Vector2(nx, 48), stats, 12, TEXT)
		var cx := nx + _font.get_string_size(stats, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 2
		cx = _chips(Vector2(cx, 37), sel["cost"], have, 15.0, 12)
		var status := str(sel["status"])
		var good: bool = sel.get("ok", false)
		_text(_font, Vector2(WIDTH - PAD - 420, 27), _fit(status, 420, 13), 13, GREEN if good else (GOLD if sel.get("existing", false) else RED),
			HORIZONTAL_ALIGNMENT_RIGHT, 420)
		var about := str(sel["about"])
		var reqs: Array = sel.get("requirements", [])
		if not reqs.is_empty():
			about = "%s. %s" % [". ".join(PackedStringArray(reqs)), about]   # (Phase 14A)
		var aw := WIDTH - PAD - cx - 8
		if aw > 80:
			_text(_font, Vector2(cx + 8, 48), _fit(about, aw, 12), 12, DIM)
		_regions.append([Rect2(PAD, 8, WIDTH - PAD * 2, 50), "tip", "", "%s\n%s\n%s" % [name, about, status]])
	_rect(Rect2(PAD, 62, WIDTH - PAD * 2, 1), LINE)
	# Page tabs (Tab) and Done (B).
	var page := int(model.get("page", 0))
	var pages: Array = model.get("pages", [])
	var tx := PAD
	for i in pages.size():
		var r := Rect2(tx, 68, 170, 20)
		var on := i == page
		_regions.append([r, "do", "page:%d" % i, "Tab turns the page"])
		_rect(r, Color(0.32, 0.22, 0.1) if on else Color(0.1, 0.08, 0.06, 0.9))
		if _regions.size() - 1 == _hover and not on:
			_rect(r, Color(1, 0.85, 0.5, 0.1))
		_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.36, 0.28, 0.17), 1.0)
		_text(_font, Vector2(r.position.x, r.position.y + 14), str(pages[i]), 11, GOLD if on else DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		tx += 174
	_key(Rect2(tx + 2, 70, 30, 16), "Tab")
	_text(_font, Vector2(tx + 38, 82), "next page", 11, DIM)
	var turning := str(sel.get("turning", ""))
	if turning != "":
		# Phase 14A: how the chosen building turns (a button, as R, when it can).
		var rx := tx + 104
		if sel.get("turns", false):
			_button(Rect2(rx, 68, 56, 20), "Turn  R", "turn", true, "Turn it a quarter (R; Shift+R the other way)", 11)
			_text(_font, Vector2(rx + 62, 82), _fit(turning.trim_prefix("R: turn "), 150, 11), 11, GOLD)
		else:
			_text(_font, Vector2(rx, 82), _fit(turning, 200, 11), 11, DIM)
	_key(Rect2(WIDTH - PAD - 236, 70, 16, 16), "E")
	_text(_font, Vector2(WIDTH - PAD - 216, 82), "or click: build", 11, DIM)
	_key(Rect2(WIDTH - PAD - 136, 70, 16, 16), "X")
	_text(_font, Vector2(WIDTH - PAD - 116, 82), "take down", 11, DIM)
	_button(Rect2(WIDTH - PAD - 54, 68, 54, 20), "Done  B", "done", true, "Leave build mode (B)", 11)
	# The cards, in their groups.
	var cards: Array = model.get("cards", [])
	var x := PAD
	var group := ""
	var group_x := x
	for c in cards:
		var g := str(c.get("category", GROUPS.get(str(c["kind"]), "")))
		if g != group:
			if group != "":
				_group_label(group, group_x, x - GAP)
				x += GROUP_GAP
			group = g
			group_x = x
		_card(Rect2(x, 104, CARD.x, CARD.y), c, have)
		x += CARD.x + GAP
	if group != "":
		_group_label(group, group_x, x - GAP)
	_flush()


func _group_label(g: String, from: float, to: float) -> void:
	_text(_title, Vector2(from + 1, 100), g.to_upper(), 10, GOLD)
	var lw := _title.get_string_size(g.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 6
	if to - from - lw > 4:
		_rect(Rect2(from + lw, 96, to - from - lw, 1), LINE)


func _card(r: Rect2, c: Dictionary, have: Dictionary) -> void:
	var ok: bool = c.get("ok", false)
	var chosen: bool = c.get("selected", false)
	var i := _regions.size()
	var tip := "%s  (key %s)\nCost: %s" % [c["name"], c["key"], c.get("cost_text", "")]
	if str(c.get("why", "")) != "":
		tip += "\n" + str(c["why"])
	_regions.append([r, "do", "select:" + str(c["kind"]), tip])
	_rect(r, Color(0.24, 0.17, 0.09, 0.95) if chosen else (Color(0.13, 0.1, 0.07, 0.92) if ok else Color(0.07, 0.06, 0.05, 0.9)))
	if i == _hover and not chosen:
		_rect(r, Color(1, 0.85, 0.5, 0.1))
	_outline(r, GOLD if chosen else (Color(0.45, 0.35, 0.2) if ok else Color(0.28, 0.22, 0.15)), 2.0 if chosen else 1.0)
	_icon("b_" + str(c["kind"]), Rect2(r.position + Vector2(17, 5), Vector2(36, 36)), Color.WHITE if ok else Color(1, 1, 1, 0.42))
	_key(Rect2(r.position + Vector2(3, 3), Vector2(14, 14)), str(c["key"]))
	if not ok:
		_rect(Rect2(r.end.x - 13, r.position.y + 4, 9, 9), Color(0.7, 0.2, 0.15, 0.95))
	_text(_font, Vector2(r.position.x + 2, r.position.y + 53), _fit(str(c["name"]), r.size.x - 4, 10), 10, TEXT if ok else DIM,
		HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 4)
	# Cost, centred under the name.
	var cost: Dictionary = c["cost"]
	var w := 0.0
	for item in cost:
		w += 11 + 2 + _font.get_string_size(str(cost[item]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 5
	_chips(Vector2(r.position.x + maxf((r.size.x - w + 5) * 0.5, 2.0), r.position.y + 59), cost, have, 11.0, 10)
