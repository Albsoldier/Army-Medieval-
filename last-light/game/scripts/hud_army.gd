## Phase 8D (GRAPHICS_PHASE_8D_BUILDING_ARMY_MANAGEMENT_UI.md): the barracks
## screen (E at a barracks), in place of its list.
##
## Your legion against the room your barracks give, and what you carry to pay
## with; then a card for each of the four soldiers the game has (legionary,
## archer, cavalry, centurion) with its picture, how many you have, its
## numbers from soldier.gd (health, damage, reach, speed, how often it
## strikes), its cost (red where you have too few), any rule (one centurion
## per barracks) and Recruit buttons that say why they can't when they can't.
## Below: the work soldiers can be given, your most decorated, and the ranks.
##
## The buttons send the very actions the old list sent ("recruit:archer:5",
## "job:wood:1") to the same function: recruiting, paying and spawning are
## main.gd's, unchanged.
extends "res://scripts/hud_draw.gd"

const WIDTH := 900.0
const PAD := 18.0

var model: Dictionary = {}


func _init() -> void:
	super()
	custom_minimum_size = Vector2(WIDTH, 590)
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
	var w := WIDTH
	_draw_frame(Rect2(Vector2.ZERO, size))
	_text(_title, Vector2(PAD, 38), "Barracks", 22, GOLD)
	_text(_font, Vector2(w - PAD - 300, 36), "Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 300)
	_rect(Rect2(16, 52, w - 32, 1), LINE)
	# Your legion, and what you carry.
	var army := int(model["army"])
	var cap := int(model["capacity"])
	_icon("armour", Rect2(PAD, 62, 26, 26))
	_text(_title, Vector2(PAD + 34, 80), "Your legion", 13, GOLD)
	_bar(Rect2(PAD + 140, 68, 160, 14), float(army) / maxf(cap, 1), Color(0.7, 0.24, 0.18))
	_text(_font, Vector2(PAD + 308, 80), "%d / %d" % [army, cap], 13, TEXT if army < cap else RED)
	_text(_font, Vector2(PAD + 34, 98), "%d barracks · each houses %d soldiers and one centurion · %d idle" % [
		int(model["barracks"]), int(model["per"]), int(model["idle"])], 11, DIM)
	_text(_font, Vector2(w - PAD - 330, 80), "You carry", 11, DIM)
	_chips(Vector2(w - PAD - 270, 68), model["carry"], {}, 16.0, 12)
	# The four soldiers.
	var units: Array = model["units"]
	var cw := (w - PAD * 2 - 12.0 * (units.size() - 1)) / maxf(units.size(), 1)
	var x := PAD
	for u in units:
		_unit(Rect2(x, 110, cw, 268), u)
		x += cw + 12
	# Work, the decorated, the ranks.
	var y := 392.0
	_work(Rect2(PAD, y, 320, 190))
	_best(Rect2(PAD + 340, y, 270, 190))
	_ranks(Rect2(PAD + 630, y, w - PAD * 2 - 630, 190))
	_flush()


func _section(r: Rect2, title: String) -> void:
	_text(_title, Vector2(r.position.x, r.position.y + 14), title, 12, GOLD)
	_rect(Rect2(r.position.x, r.position.y + 20, r.size.x, 1), LINE)


func _unit(r: Rect2, u: Dictionary) -> void:
	_rect(r, Color(0.12, 0.09, 0.065, 0.95))
	_outline(r, Color(0.45, 0.35, 0.2), 1.0)
	var p := r.position
	var ir := Rect2(p + Vector2(10, 10), Vector2(50, 50))
	_rect(ir, Color(0.18, 0.13, 0.08))
	_outline(ir, Color(0.62, 0.48, 0.26), 1.0)
	_icon("u_" + str(u["kind"]), ir.grow(-4))
	_text(_title, p + Vector2(70, 30), str(u["name"]), 15, GOLD)
	var n := int(u["count"])
	_text(_font, p + Vector2(70, 50), "× %d in your army" % n if n > 0 else "None yet", 12, TEXT if n > 0 else DIM)
	_para(p + Vector2(10, 64), str(u["about"]), r.size.x - 20, 11, DIM)
	_regions.append([Rect2(p + Vector2(4, 64), Vector2(r.size.x - 8, 48)), "tip", "", str(u["about"])])
	# Its numbers.
	var sy := p.y + 128
	var c1 := p.x + 10
	var c2 := p.x + r.size.x * 0.5 + 4
	_stat(Vector2(c1, sy), "Health", "%d" % int(u["hp"]))
	_stat(Vector2(c2, sy), "Damage", "%d" % int(u["damage"]))
	_stat(Vector2(c1, sy + 17), "Reach", "%d" % int(u["reach"]))
	_stat(Vector2(c2, sy + 17), "Speed", "%d" % int(u["speed"]))
	_stat(Vector2(c1, sy + 34), "Strikes every", "%.1f s" % float(u["cooldown"]))
	_rect(Rect2(p.x + 10, sy + 44, r.size.x - 20, 1), LINE)
	# Its cost, any rule, and why not.
	_text(_font, Vector2(c1, sy + 64), "Cost", 11, DIM)
	_chips(Vector2(c1 + 34, sy + 52), u["cost"], model["carry"], 15.0, 12)
	if str(u.get("rule", "")) != "":
		_text(_font, Vector2(c1, sy + 84), _fit(str(u["rule"]), r.size.x - 20, 11), 11, TEXT)
	var why := str(u.get("why", ""))
	_text(_font, Vector2(c1, sy + 102), _fit(why if why != "" else "Ready to recruit", r.size.x - 20, 11), 11, RED if why != "" else GREEN)
	# Recruit.
	var acts: Array = u["actions"]
	var bw := (r.size.x - 20 - 8.0 * (acts.size() - 1)) / maxf(acts.size(), 1)
	var bx := p.x + 10
	for a in acts:
		_button(Rect2(bx, r.end.y - 36, bw, 26), str(a[0]), str(a[1]), bool(a[2]),
			str(a[3]) if str(a[3]) != "" else "%s: %s" % [a[0], u["cost_text"]], 12)
		bx += bw + 8


func _stat(at: Vector2, label: String, value: String) -> void:
	_text(_font, at, label, 11, DIM)
	_text(_font, at + Vector2(_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 6, 0), value, 12, TEXT)


func _work(r: Rect2) -> void:
	_section(r, "Work")
	var y := r.position.y + 30
	for j in model["jobs"]:
		var icon: String = {"wood": "axe", "stone": "pickaxe", "farm": "wheat"}.get(str(j["job"]), "hands")
		_icon(icon, Rect2(r.position.x, y + 1, 22, 22))
		_text(_font, Vector2(r.position.x + 28, y + 11), "%s  ×  %d" % [j["name"], int(j["count"])], 12, TEXT)
		_text(_font, Vector2(r.position.x + 28, y + 24), str(j["about"]), 10, DIM)
		var a: Array = j["add"]
		var b: Array = j["back"]
		_button(Rect2(r.end.x - 136, y + 2, 64, 22), "Add one", str(a[0]), bool(a[1]), "Send an idle soldier to this work", 11)
		_button(Rect2(r.end.x - 66, y + 2, 66, 22), "Call back", str(b[0]), bool(b[1]), "Call one back to the army", 11)
		y += 34
	_text(_font, Vector2(r.position.x, y + 12), "Idle soldiers: %d" % int(model["idle"]), 12, TEXT)
	_para(Vector2(r.position.x, y + 18), "Workers fill your nearest chest (or your pack); T doesn't call them away.", r.size.x, 10, DIM)


func _best(r: Rect2) -> void:
	_section(r, "Most decorated")
	var y := r.position.y + 42
	var best: Array = model["best"]
	if best.is_empty():
		_text(_font, Vector2(r.position.x + 2, y), "No kills yet.", 12, DIM)
	for b in best:
		_icon("u_" + str(b[1]), Rect2(r.position.x, y - 13, 16, 16))
		_text(_font, Vector2(r.position.x + 22, y), _fit(str(b[0]), 130, 12), 12, TEXT)
		_text(_font, Vector2(r.position.x + 156, y), "%s · %d kill%s" % [b[2], int(b[3]), "" if int(b[3]) == 1 else "s"], 11, DIM)
		y += 22


func _ranks(r: Rect2) -> void:
	_section(r, "Ranks")
	var y := r.position.y + 42
	for rk in model["ranks"]:
		_text(_font, Vector2(r.position.x, y), str(rk[0]), 12, GOLD)
		_text(_font, Vector2(r.position.x + 64, y), str(rk[1]), 11, DIM)
		y += 22
	_para(Vector2(r.position.x, y - 6), "Each rank adds 20% health. Elite and Hero hit harder.", r.size.x, 10, DIM)
