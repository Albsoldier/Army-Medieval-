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
## Phase 12A (GRAPHICS_PHASE_12A_PLAYER_PROGRESSION.md): a second page,
## Progression (tabs in the header): your level, experience and skill points,
## the experience each activity can still give today, the skills by category,
## the values they change (without and with your skills), and the chosen
## skill's card, where a point is spent in two steps (Learn, then Confirm).
## The page only asks main.gd ("learn:<id>"), which checks and applies it.
## With ?progression=0 the model has no progression and the screen is 8C's.
## Otherwise presentation only: it reads main.gd's _character_model().
##
## Phase 12B (GRAPHICS_PHASE_12B_OBJECTIVES_MILESTONES.md): a third page, the
## Journal (J): the main path (left), the optional objectives or the milestones
## (middle), and the chosen one's card (right) with its requirements, progress,
## reward and a Claim button. Claims go to main.gd ("claim:obj:<id>",
## "claim:ms:<id>"), which checks them. With ?objectives=0 there's no Journal.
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
## Phase 12A: which page is shown, the category and skill chosen on the
## Progression page, and whether it's asking to confirm spending a point.
var page := "character"
var category := "combat"
var chosen := ""
var confirming := false
## Phase 12B: the Journal's middle list ("optional" or "milestones") and its
## chosen entry ("obj:<id>" or "ms:<id>").
var jlist := "optional"
var jchosen := ""
## Phase 12C: the Quest log's chosen quest, and whether it's asking to abandon one.
var qchosen := ""
var qabandoning := false
## Phase 12D: the Catalogue's chosen entry.
var uchosen := ""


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
	confirming = false
	qabandoning = false
	if (page == "progression" and not has_progression()) or (page == "journal" and not has_journal()) or (page == "quests" and not has_quests()) or (page == "unlocks" and not has_unlocks()) or (page == "rewards" and not has_rewards()):
		page = "character"
	close_preview()
	preview = Preview.new()
	preview.size = Vector2i(int(PREVIEW_RECT.size.x), int(PREVIEW_RECT.size.y))
	add_child(preview)
	preview.build_from(player)
	queue_redraw()


## Phase 12A: new data (a point spent, a level gained), same page and preview.
func refresh(m: Dictionary) -> void:
	model = m
	confirming = false
	qabandoning = false
	queue_redraw()
	_ensure_cat_preview.call_deferred()


func has_progression() -> bool:
	return not (model.get("progression", {}) as Dictionary).is_empty()


func has_journal() -> bool:
	return not (model.get("journal", {}) as Dictionary).is_empty()


func has_quests() -> bool:
	return not (model.get("quests", {}) as Dictionary).is_empty()


func has_unlocks() -> bool:
	return not (model.get("unlocks", {}) as Dictionary).is_empty()


func has_rewards() -> bool:
	return not (model.get("rewards", {}) as Dictionary).is_empty()


## Frees the preview and everything it loaded (the screen is closing).
func close_preview() -> void:
	_free_cat_preview()   # (Phase 12D)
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
	if page == "progression" and has_progression():
		_draw_progression_page()
		_flush()
		return
	if page == "journal" and has_journal():
		_draw_journal_page()
		_flush()
		return
	if page == "quests" and has_quests():
		_draw_quests_page()
		_flush()
		_flush_marks()
		return
	if page == "unlocks" and has_unlocks():
		_draw_unlocks_page()
		_flush()
		return
	if page == "rewards" and has_rewards():
		_draw_rewards_page()
		_flush()
		return
	draw_style_box(_card, Rect2(664, 300, 300, 244))
	# The portrait: a dark, softly lit niche for the model.
	_rect(PREVIEW_RECT, Color(0.05, 0.04, 0.035, 0.95))
	_rect(Rect2(PREVIEW_RECT.position, Vector2(PREVIEW_RECT.size.x, 140)), Color(0.16, 0.12, 0.08, 0.35))
	_rect(Rect2(PREVIEW_RECT.position + Vector2(0, PREVIEW_RECT.size.y - 70), Vector2(PREVIEW_RECT.size.x, 70)), Color(0.12, 0.09, 0.06, 0.6))
	_outline(PREVIEW_RECT, Color(0.42, 0.32, 0.19), 1.5)
	for c in [Vector2(8, 8), Vector2(W - 8, 8), Vector2(8, H - 8), Vector2(W - 8, H - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(18, 38), "Character", 22, GOLD)
	_tabs()
	_button(Rect2(W - 150, 16, 132, 28), "Inventory  (I)", "inventory")
	_text(_font, Vector2(W - 160 - 420, 36), "K or Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 420)
	_rect(Rect2(16, 52, W - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	_regions.append([PREVIEW_RECT, "preview", "", "Drag to turn"])
	if has_progression():
		var pg: Dictionary = model["progression"]
		_text(_title, Vector2(20, 486), str(model.get("name", "")), 18, GOLD, HORIZONTAL_ALIGNMENT_CENTER, 300)
		_text(_font, Vector2(20, 504), str(model.get("subtitle", "")), 12, DIM, HORIZONTAL_ALIGNMENT_CENTER, 300)
		var lv := Rect2(60, 512, 220, 20)
		_regions.append([lv, "tab", "progression", "Your level and experience. Click for your Progression page."])
		_icon("xp", Rect2(lv.position.x, lv.position.y + 1, 17, 17))
		_text(_font, Vector2(lv.position.x + 22, lv.position.y + 14), "Level %d  ·  %s" % [int(pg["level"]), _xp_text(pg)], 12, GOLD, HORIZONTAL_ALIGNMENT_LEFT, 200)
		_text(_font, Vector2(20, 546), "Drag to turn", 10, Color(DIM, 0.7), HORIZONTAL_ALIGNMENT_CENTER, 300)
	else:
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
	if eq.has("shield"):   # Phase 12D
		rows.append(["Shield", "shield", eq["shield"]["name"], "%s  ·  %s" % [eq["shield"]["stat"], "on your arm" if eq["shield"]["worn"] else "on your back"], false])
	if eq.has("lantern"):
		rows.append(["Light", "lantern", "Lantern", eq["lantern"]["stat"], false])
	elif eq.has("torch"):
		rows.append(["Light", "torch", "Torch", eq["torch"]["stat"], false])
	else:
		rows.append(["Light", "torch", "None", "", true])
	var y := 88.0
	# (Phase 12D: four rows, with a shield, are drawn a little closer, the label beside the name.)
	var tight := rows.size() > 3
	var box := 36.0 if tight else 46.0
	for row in rows:
		var r := Rect2(664, y, box, box)
		_regions.append([r, "inventory", "", "%s: %s\nClick to open the inventory." % [row[0], row[2]]])
		_rect(r, Color(0.035, 0.03, 0.025, 0.95) if row[4] else Color(0.1, 0.08, 0.06, 0.95))
		_outline(r, Color(0.25, 0.2, 0.14) if row[4] else Color(0.55, 0.43, 0.26), 1.5)
		_icon(row[1], r.grow(-5 if tight else -6), Color(1, 1, 1, 0.22) if row[4] else Color.WHITE)
		if tight:
			_text(_font, Vector2(710, y + 16), "%s  ·  %s" % [str(row[0]).to_upper(), str(row[2])], 12, DIM if row[4] else TEXT, HORIZONTAL_ALIGNMENT_LEFT, 254)
			_text(_font, Vector2(710, y + 31), str(row[3]), 10, DIM, HORIZONTAL_ALIGNMENT_LEFT, 254)
			y += 40
			continue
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
	if has_progression():
		var pg: Dictionary = model["progression"]
		var pts := int(pg["points"])
		_text(_font, Vector2(680, 524), "Level %d of %d." % [int(pg["level"]), int(pg["max_level"])], 10, INK_DIM, HORIZONTAL_ALIGNMENT_LEFT, 268)
		_text(_font, Vector2(680, 537), ("%d skill point%s to spend: see Progression." % [pts, "" if pts == 1 else "s"]) if pts > 0
			else "You also grow by your gear, your army and your village.", 10, INK if pts > 0 else INK_DIM, HORIZONTAL_ALIGNMENT_LEFT, 268)
		return
	_text(_font, Vector2(680, 524), "Last Light has no levels or experience:", 10, INK_DIM, HORIZONTAL_ALIGNMENT_LEFT, 268)
	_text(_font, Vector2(680, 537), "you grow by your gear, your army and your village.", 10, INK_DIM, HORIZONTAL_ALIGNMENT_LEFT, 268)


# ---------- Phase 12A: the Progression page ----------

## The two page tabs (only when there is progression).
func _tabs() -> void:
	if not has_progression() and not has_journal() and not has_quests() and not has_unlocks() and not has_rewards():
		return
	var tabs := [["character", "Character"]]
	if has_progression():
		var pts := int(model["progression"]["points"])
		tabs.append(["progression", "Progression" + ("  (%d)" % pts if pts > 0 else "")])
	if has_journal():
		var waiting := int(model["journal"]["claimable"])
		tabs.append(["journal", "Journal" + ("  (%d)" % waiting if waiting > 0 else "")])
	if has_quests():
		var qwait := int(model["quests"]["claimable"])
		tabs.append(["quests", "Quests" + ("  (%d)" % qwait if qwait > 0 else "")])
	if has_unlocks():
		var unew := int(model["unlocks"]["new"])
		tabs.append(["unlocks", "Unlocks" + ("  (%d)" % unew if unew > 0 else "")])
	if has_rewards():
		tabs.append(["rewards", "Rewards"])
	var x := 160.0
	# (Phase 12E: six tabs are narrower still, in a smaller font.)
	var widths: Dictionary = {"character": 110, "progression": 136, "journal": 116, "quests": 108, "unlocks": 110, "rewards": 110}
	if tabs.size() == 5:
		widths = {"character": 100, "progression": 124, "journal": 104, "quests": 96, "unlocks": 100, "rewards": 100}
	elif tabs.size() >= 6:
		widths = {"character": 86, "progression": 112, "journal": 92, "quests": 84, "unlocks": 86, "rewards": 84}
	var tab_font := 12 if tabs.size() >= 6 else 13
	for t in tabs:
		var r := Rect2(x, 16, widths[t[0]], 28)
		var on: bool = page == t[0]
		var i := _regions.size()
		_regions.append([r, "tab", t[0], "%s page" % t[1]])
		_rect(r, Color(0.36, 0.25, 0.11) if on else Color(0.13, 0.1, 0.07))
		if i == _hover and not on:
			_rect(r, Color(1, 0.85, 0.5, 0.1))
		_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.45, 0.35, 0.21), 1.5)
		_text(_font, Vector2(r.position.x, r.position.y + 19), str(t[1]), tab_font, TEXT if on else DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		x += r.size.x + (6 if tabs.size() >= 6 else 8)


func _xp_text(pg: Dictionary) -> String:
	if int(pg["level"]) >= int(pg["max_level"]):
		return "highest level"
	return "%d / %d XP" % [int(pg["xp"]), int(pg["need"])]


func _draw_progression_page() -> void:
	var pg: Dictionary = model["progression"]
	for c in [Vector2(8, 8), Vector2(W - 8, 8), Vector2(8, H - 8), Vector2(W - 8, H - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(18, 38), "Character", 22, GOLD)
	_tabs()
	_button(Rect2(W - 150, 16, 132, 28), "Inventory  (I)", "inventory")
	_text(_font, Vector2(W - 160 - 420, 36), "K or Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 420)
	_rect(Rect2(16, 52, W - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	var skills: Array = pg["skills"]
	if chosen == "" or skills.filter(func(k): return k["id"] == chosen).is_empty():
		var first: Array = skills.filter(func(k): return k["category"] == category)
		chosen = str(first[0]["id"]) if not first.is_empty() else str(skills[0]["id"])
	_draw_level(pg)
	_draw_skills(pg)
	_draw_attributes_12a(pg)
	_draw_skill_card(pg)


## Left: level, experience, points, and what each activity can still give today.
func _draw_level(pg: Dictionary) -> void:
	var x := 20.0
	_rect(Rect2(x, 62, 300, 482), Color(0.1, 0.08, 0.06, 0.55))
	_outline(Rect2(x, 62, 300, 482), Color(0.42, 0.32, 0.19), 1.0)
	_icon("xp", Rect2(x + 14, 76, 58, 58))
	_text(_font, Vector2(x + 86, 92), "LEVEL", 10, DIM)
	_text(_title, Vector2(x + 86, 122), "%d" % int(pg["level"]), 30, GOLD)
	_text(_font, Vector2(x + 132, 122), "of %d" % int(pg["max_level"]), 12, DIM)
	var lvl := int(pg["level"])
	var top := lvl >= int(pg["max_level"])
	var bar := Rect2(x + 16, 150, 268, 12)
	_regions.append([Rect2(x + 10, 142, 280, 40), "tip", "", "Experience towards level %d. Each level needs more: %d for this one.\nLevels give skill points." % [lvl + 1, int(pg["need"])] if not top else "You have reached the highest level."])
	_rect(bar.grow(2), Color(0.07, 0.06, 0.05))
	_outline(bar.grow(2), Color(0.45, 0.36, 0.22), 1.0)
	_rect(bar, Color(0.04, 0.035, 0.03))
	var f := 1.0 if top else clampf(float(pg["xp"]) / maxf(float(pg["need"]), 1.0), 0.0, 1.0)
	if f > 0.0:
		_rect(Rect2(bar.position, Vector2(bar.size.x * f, bar.size.y)), Color(0.86, 0.66, 0.25))
		_rect(Rect2(bar.position, Vector2(bar.size.x * f, 3)), Color(1, 1, 1, 0.2))
	_text(_font, Vector2(x + 16, 180), _xp_text(pg), 12, TEXT)
	if not top:
		_text(_font, Vector2(x + 16, 180), "%d to level %d" % [int(pg["need"]) - int(pg["xp"]), lvl + 1], 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 268)
	# Skill points.
	var pts := int(pg["points"])
	var pr := Rect2(x + 16, 194, 268, 40)
	_regions.append([pr, "tip", "", "Each level gives a skill point. Spend them on skills (middle); %d spent so far." % int(pg["spent"])])
	_rect(pr, Color(0.3, 0.21, 0.09, 0.85) if pts > 0 else Color(0.08, 0.065, 0.05, 0.9))
	_outline(pr, Color(0.85, 0.66, 0.34) if pts > 0 else Color(0.35, 0.28, 0.18), 1.5)
	_text(_title, Vector2(pr.position.x + 14, pr.position.y + 27), "%d" % pts, 20, GOLD if pts > 0 else DIM)
	_text(_font, Vector2(pr.position.x + 44, pr.position.y + 25), "skill point%s to spend" % ("" if pts == 1 else "s"), 13, TEXT if pts > 0 else DIM)
	_text(_font, Vector2(pr.position.x, pr.position.y + 25), "%d spent" % int(pg["spent"]), 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, pr.size.x - 10)
	# Experience today.
	_header(Vector2(x + 16, 248), "Experience today", 268)
	var y := 274.0
	for t in pg["today"]:
		var r := Rect2(x + 16, y, 268, 30)
		var cap := int(t["cap"])
		var room := int(t["room"])
		var tip := "%s: %d experience earned in all." % [t["name"], int(t["total"])]
		if cap > 0:
			tip += "\nEveryday %s gives up to %d a day; %d left today." % [str(t["name"]).to_lower(), cap, room]
		else:
			tip += "\nFrom one-off events (places found, camps spotted, a new dawn): always counted, once each."
		_regions.append([r, "tip", "", tip])
		_text(_font, Vector2(r.position.x, y + 13), str(t["name"]), 12, TEXT)
		if cap > 0:
			var b := Rect2(r.position.x + 104, y + 5, 120, 8)
			_rect(b, Color(0.04, 0.035, 0.03))
			var used := clampf(float(cap - room) / float(cap), 0.0, 1.0)
			if used > 0.0:
				_rect(Rect2(b.position, Vector2(b.size.x * used, b.size.y)), Color(0.62, 0.5, 0.28) if room > 0 else Color(0.5, 0.3, 0.2))
			_text(_font, Vector2(r.position.x, y + 13), ("%d left" % room) if room > 0 else "done today", 11, DIM if room > 0 else Color(0.85, 0.55, 0.4), HORIZONTAL_ALIGNMENT_RIGHT, 268)
		else:
			_text(_font, Vector2(r.position.x, y + 13), "one-off events", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 268)
		_text(_font, Vector2(r.position.x, y + 26), "%d earned" % int(t["total"]), 10, Color(DIM, 0.75))
		y += 30
	_wrap(Vector2(x + 16, 500), "Gathering, crafting, building and fighting give up to a day's worth each. Discoveries, firsts, dawns and objectives always count.", 10, Color(DIM, 0.85), 268, 3)


## Middle top: the categories and their skills.
func _draw_skills(pg: Dictionary) -> void:
	var x := 340.0
	var cats: Array = pg["categories"]
	var w := 306.0 / cats.size()
	for i in cats.size():
		var c: Dictionary = cats[i]
		var r := Rect2(x + i * w, 62, w - 4, 40)
		var on: bool = category == c["id"]
		var spendable := (pg["skills"] as Array).filter(func(k): return k["category"] == c["id"] and str(k["why"]) == "").size()
		var ri := _regions.size()
		_regions.append([r, "cat", c["id"], "%s skills%s" % [c["name"], ("\n%d you can learn now" % spendable) if spendable > 0 else ""]])
		_rect(r, Color(0.32, 0.23, 0.1) if on else Color(0.1, 0.08, 0.06, 0.9))
		if ri == _hover and not on:
			_rect(r, Color(1, 0.85, 0.5, 0.1))
		_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.38, 0.3, 0.19), 1.5 if on else 1.0)
		_icon(str(c["icon"]), Rect2(r.position.x + (r.size.x - 22) / 2.0, r.position.y + 3, 22, 22))
		_text(_font, Vector2(r.position.x, r.position.y + 36), str(c["name"]), 9, TEXT if on else DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		if spendable > 0:
			_rect(Rect2(r.end.x - 9, r.position.y + 3, 6, 6), Color(0.95, 0.75, 0.3))
	var y := 110.0
	for k in pg["skills"]:
		if k["category"] != category:
			continue
		var r := Rect2(x, y, 306, 58)
		var on: bool = chosen == k["id"]
		var ri := _regions.size()
		_regions.append([r, "skill", k["id"], "%s: %s\n%s" % [k["name"], k["desc"], ("Next: " + str(k["why"])) if str(k["why"]) != "" else "Ready to learn."]])
		_rect(r, Color(0.2, 0.15, 0.08, 0.95) if on else Color(0.1, 0.08, 0.06, 0.6))
		if ri == _hover and not on:
			_rect(r, Color(1, 0.85, 0.5, 0.08))
		_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.32, 0.25, 0.16), 1.5 if on else 1.0)
		var mastered := int(k["rank"]) >= int(k["max"])
		_icon(str(k["icon"]), Rect2(x + 8, y + 9, 38, 38), Color.WHITE if int(k["rank"]) > 0 else Color(1, 1, 1, 0.55))
		_text(_font, Vector2(x + 56, y + 20), str(k["name"]), 14, TEXT)
		_pips(Vector2(x + 56, y + 28), int(k["rank"]), int(k["max"]))
		_text(_font, Vector2(x + 56, y + 52), "%s: %s" % [str(k["value"]), str(k["now"])], 10, DIM, HORIZONTAL_ALIGNMENT_LEFT, 240)
		if mastered:
			_text(_font, Vector2(x, y + 20), "Mastered", 11, GOLD, HORIZONTAL_ALIGNMENT_RIGHT, 298)
		else:
			var ready := str(k["why"]) == ""
			_text(_font, Vector2(x, y + 20), "%d pt%s" % [int(k["cost"]), "" if int(k["cost"]) == 1 else "s"], 11, GOLD if ready else DIM, HORIZONTAL_ALIGNMENT_RIGHT, 298)
			if int(k["need_level"]) > int(pg["level"]):
				_text(_font, Vector2(x, y + 36), "level %d" % int(k["need_level"]), 10, Color(0.85, 0.55, 0.4), HORIZONTAL_ALIGNMENT_RIGHT, 298)
		y += 62


## Rank pips: filled for ranks held.
func _pips(at: Vector2, r: int, top: int) -> void:
	for i in top:
		var p := Rect2(at.x + i * 16, at.y, 12, 7)
		_rect(p, Color(0.9, 0.7, 0.3) if i < r else Color(0.05, 0.04, 0.03))
		_outline(p, Color(0.6, 0.47, 0.27), 1.0)


## Middle bottom: the values the skills change, without and with your skills.
func _draw_attributes_12a(pg: Dictionary) -> void:
	var x := 340.0
	_header(Vector2(x, 300), "Attributes", 306)
	_text(_font, Vector2(x, 316), "base", 9, Color(DIM, 0.8), HORIZONTAL_ALIGNMENT_RIGHT, 226)
	_text(_font, Vector2(x, 316), "yours", 9, Color(DIM, 0.8), HORIZONTAL_ALIGNMENT_RIGHT, 304)
	var y := 322.0
	for a in pg["attributes"]:
		var r := Rect2(x, y, 306, 20)
		var changed: bool = str(a["base"]) != str(a["now"])
		var sk: Dictionary = {}
		for k in pg["skills"]:
			if k["id"] == a["skill"]:
				sk = k
		_regions.append([r, "skill", a["skill"], "%s: %s (base %s)\nChanged by %s%s." % [a["name"], a["now"], a["base"], sk.get("name", ""),
			(" (rank %d)" % int(sk["rank"])) if int(sk.get("rank", 0)) > 0 else ", not yet learned"]])
		_icon(str(a["id"]), Rect2(x, y + 2, 15, 15), Color.WHITE if changed else Color(1, 1, 1, 0.6))
		_text(_font, Vector2(x + 22, y + 14), str(a["name"]), 11, TEXT if changed else DIM)
		_text(_font, Vector2(x, y + 14), str(a["base"]), 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 226)
		_text(_font, Vector2(x, y + 14), str(a["now"]), 11, GOLD if changed else DIM, HORIZONTAL_ALIGNMENT_RIGHT, 304)
		y += 20


## Right: the chosen skill's card: what it does now and next, its cost, and
## the two-step Learn / Confirm.
func _draw_skill_card(pg: Dictionary) -> void:
	var k: Dictionary = {}
	for s in pg["skills"]:
		if s["id"] == chosen:
			k = s
	if k.is_empty():
		return
	var card := Rect2(664, 62, 300, 482)
	_rect_q.push_front([card, PARCHMENT])   # (under everything on it)
	_outline(card, Color(0.42, 0.31, 0.18), 2.0)
	var x := card.position.x + 18
	var wdt := card.size.x - 36
	_icon(str(k["icon"]), Rect2(x, 78, 48, 48))
	_text(_title, Vector2(x + 60, 100), str(k["name"]), 18, INK)
	var cat_name := ""
	for c in pg["categories"]:
		if c["id"] == k["category"]:
			cat_name = c["name"]
	_text(_font, Vector2(x + 60, 120), "%s  ·  rank %d of %d" % [cat_name, int(k["rank"]), int(k["max"])], 11, INK_DIM)
	_pips(Vector2(x + 60, 128), int(k["rank"]), int(k["max"]))
	_rect(Rect2(x, 146, wdt, 1), Color(0.42, 0.31, 0.18, 0.5))
	_wrap(Vector2(x, 168), str(k["desc"]), 12, INK, wdt, 4)
	var y := 240.0
	_text(_font, Vector2(x, y), "CHANGES", 9, INK_DIM)
	_text(_font, Vector2(x, y + 16), str(k["value"]), 12, INK, HORIZONTAL_ALIGNMENT_LEFT, wdt)
	y += 38
	_text(_font, Vector2(x, y), "NOW", 9, INK_DIM)
	_text(_font, Vector2(x, y + 16), str(k["now"]), 13, INK)
	var mastered := int(k["rank"]) >= int(k["max"])
	if not mastered:
		_text(_font, Vector2(x + wdt / 2.0, y), "RANK %d" % (int(k["rank"]) + 1), 9, INK_DIM)
		_text(_font, Vector2(x + wdt / 2.0, y + 16), str(k["next"]), 13, Color(0.45, 0.25, 0.05))
	y += 38
	if mastered:
		_text(_font, Vector2(x, y + 6), "Mastered: no higher rank.", 12, INK_DIM)
		return
	_text(_font, Vector2(x, y), "COST", 9, INK_DIM)
	_text(_font, Vector2(x, y + 16), "%d skill point%s" % [int(k["cost"]), "" if int(k["cost"]) == 1 else "s"], 13, INK)
	_text(_font, Vector2(x + wdt / 2.0, y), "NEEDS", 9, INK_DIM)
	_text(_font, Vector2(x + wdt / 2.0, y + 16), "level %d" % int(k["need_level"]), 13,
		INK if int(pg["level"]) >= int(k["need_level"]) else Color(0.6, 0.2, 0.1))
	y += 44
	var why := str(k["why"])
	if why != "":
		_wrap(Vector2(x, y + 4), why, 11, Color(0.55, 0.2, 0.1), wdt, 3)
		var r := Rect2(x, 470, wdt, 34)
		_rect(r, Color(0.55, 0.48, 0.36))
		_outline(r, Color(0.42, 0.31, 0.18), 1.5)
		_text(_font, Vector2(r.position.x, r.position.y + 22), "Learn rank %d" % (int(k["rank"]) + 1), 13, Color(0.3, 0.24, 0.16), HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		_regions.append([r, "tip", "", why])
		return
	if confirming:
		_wrap(Vector2(x, y + 4), "Spend %d skill point%s on %s rank %d (%s: %s)? This can't be undone." % [int(k["cost"]), "" if int(k["cost"]) == 1 else "s",
			k["name"], int(k["rank"]) + 1, str(k["value"]).to_lower(), k["next"]], 12, INK, wdt, 4)
		_ink_button(Rect2(x, 470, wdt / 2.0 - 4, 34), "Confirm", "confirm", true)
		_ink_button(Rect2(x + wdt / 2.0 + 4, 470, wdt / 2.0 - 4, 34), "Cancel", "cancel", false)
	else:
		_text(_font, Vector2(x, y + 16), "You have %d point%s." % [int(pg["points"]), "" if int(pg["points"]) == 1 else "s"], 12, INK_DIM)
		_ink_button(Rect2(x, 470, wdt, 34), "Learn rank %d" % (int(k["rank"]) + 1), "learn", true)


# ---------- Phase 12B: the Journal ----------

const STATUS_WORDS := {"open": "In progress", "done": "Done: reward waiting", "claimed": "Done", "locked": "Not yet open"}


func _draw_journal_page() -> void:
	var jm: Dictionary = model["journal"]
	for c in [Vector2(8, 8), Vector2(W - 8, 8), Vector2(8, H - 8), Vector2(W - 8, H - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(18, 38), "Character", 22, GOLD)
	_tabs()
	_button(Rect2(W - 150, 16, 132, 28), "Inventory  (I)", "inventory")
	_text(_font, Vector2(W - 160 - 420, 36), "J, K or Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 420)
	_rect(Rect2(16, 52, W - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	if jchosen == "":
		jchosen = "obj:" + str(jm["current"]) if str(jm["current"]) != "" else "obj:" + str(jm["objectives"][0]["id"])
	_draw_main_path(jm)
	_draw_journal_list(jm)
	if jchosen.begins_with("ms:"):
		_draw_milestone_card(jm)
	else:
		_draw_objective_card(jm)


func _obj_progress(o: Dictionary) -> float:
	var have := 0.0
	var need := 0.0
	for r in o["reqs"]:
		have += minf(float(r["have"]), float(r["need"])) / float(r["need"])
		need += 1.0
	return have / maxf(need, 1.0)


## A status mark: a check (done), a gold star (reward waiting), a small box (not open), or progress.
func _status_mark(at: Vector2, o: Dictionary) -> void:
	match str(o["status"]):
		"claimed":
			_icon("n_check", Rect2(at, Vector2(18, 18)))
		"done":
			_icon("xp", Rect2(at, Vector2(18, 18)))
		"locked":
			_rect(Rect2(at + Vector2(4, 4), Vector2(10, 10)), Color(0.2, 0.16, 0.11))
			_outline(Rect2(at + Vector2(4, 4), Vector2(10, 10)), Color(0.42, 0.33, 0.2), 1.0)
		_:
			_rect(Rect2(at + Vector2(1, 7), Vector2(16, 5)), Color(0.05, 0.04, 0.03))
			_rect(Rect2(at + Vector2(1, 7), Vector2(16.0 * _obj_progress(o), 5)), Color(0.86, 0.66, 0.25))


## Left: the main path, in order.
func _draw_main_path(jm: Dictionary) -> void:
	var x := 20.0
	_header(Vector2(x, 62), "Main path", 300)
	var mains: Array = (jm["objectives"] as Array).filter(func(o): return o["kind"] == "main")
	var n_done := mains.filter(func(o): return o["status"] in ["done", "claimed"]).size()
	_text(_font, Vector2(x, 74), "%d of %d" % [n_done, mains.size()], 10, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 300)
	var y := 88.0
	for i in mains.size():
		var o: Dictionary = mains[i]
		var r := Rect2(x, y, 300, 44)
		var key := "obj:" + str(o["id"])
		var on := jchosen == key
		var ri := _regions.size()
		_regions.append([r, "jsel", key, "%s\n%s" % [o["title"], STATUS_WORDS[o["status"]]]])
		var locked: bool = o["status"] == "locked"
		_rect(r, Color(0.2, 0.15, 0.08, 0.95) if on else (Color(0.07, 0.06, 0.045, 0.6) if locked else Color(0.1, 0.08, 0.06, 0.6)))
		if ri == _hover and not on:
			_rect(r, Color(1, 0.85, 0.5, 0.08))
		_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.3, 0.24, 0.15), 1.5 if on else 1.0)
		_text(_title, Vector2(x + 8, y + 28), "%d" % (i + 1), 16, GOLD if not locked else Color(DIM, 0.5), HORIZONTAL_ALIGNMENT_CENTER, 20)
		_text(_font, Vector2(x + 36, y + 19), str(o["title"]), 13, TEXT if not locked else Color(DIM, 0.6))
		var sub: String = STATUS_WORDS[o["status"]]
		if o["status"] == "open":
			sub = "%d%%  ·  %s" % [int(round(_obj_progress(o) * 100.0)), _reqs_short(o)]
		_text(_font, Vector2(x + 36, y + 36), sub, 10, DIM if o["status"] != "done" else GOLD, HORIZONTAL_ALIGNMENT_LEFT, 236)
		_status_mark(Vector2(x + 274, y + 13), o)
		y += 45


func _reqs_short(o: Dictionary) -> String:
	var parts := PackedStringArray()
	for r in o["reqs"]:
		parts.append("%d/%d" % [int(r["have"]), int(r["need"])])
	return "  ".join(parts)


## Middle: optional objectives, or milestones.
func _draw_journal_list(jm: Dictionary) -> void:
	var x := 340.0
	var opts: Array = (jm["objectives"] as Array).filter(func(o): return o["kind"] == "optional")
	var opt_done := opts.filter(func(o): return o["status"] in ["done", "claimed"]).size()
	var ms: Array = jm["milestones"]
	var ms_tiers := 0
	var ms_total := 0
	for m in ms:
		ms_tiers += int(m["tier"])
		ms_total += (m["tiers"] as Array).size()
	var tabs := [["optional", "Optional  %d/%d" % [opt_done, opts.size()]], ["milestones", "Milestones  %d/%d" % [ms_tiers, ms_total]]]
	for i in 2:
		var r := Rect2(x + i * 155, 62, 151, 28)
		var on: bool = jlist == tabs[i][0]
		var ri := _regions.size()
		_regions.append([r, "jtab", tabs[i][0], ""])
		_rect(r, Color(0.32, 0.23, 0.1) if on else Color(0.1, 0.08, 0.06, 0.9))
		if ri == _hover and not on:
			_rect(r, Color(1, 0.85, 0.5, 0.1))
		_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.38, 0.3, 0.19), 1.5 if on else 1.0)
		_text(_font, Vector2(r.position.x, r.position.y + 19), tabs[i][1], 12, TEXT if on else DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	var y := 98.0
	if jlist == "optional":
		# Rewards waiting first, then those in progress, then the done ones.
		var order := {"done": 0, "open": 1, "claimed": 2, "locked": 3}
		opts.sort_custom(func(a, b): return order[a["status"]] < order[b["status"]])
		for o in opts:
			var r := Rect2(x, y, 306, 39)
			var key := "obj:" + str(o["id"])
			var on := jchosen == key
			var ri := _regions.size()
			_regions.append([r, "jsel", key, "%s\n%s" % [o["title"], o["desc"]]])
			_rect(r, Color(0.2, 0.15, 0.08, 0.95) if on else Color(0.1, 0.08, 0.06, 0.6))
			if ri == _hover and not on:
				_rect(r, Color(1, 0.85, 0.5, 0.08))
			_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.3, 0.24, 0.15), 1.5 if on else 1.0)
			_text(_font, Vector2(x + 10, y + 17), str(o["title"]), 13, TEXT if o["status"] != "claimed" else DIM)
			var sub: String = STATUS_WORDS[o["status"]] if o["status"] != "open" else _reqs_short(o) + "  ·  " + str(o["reqs"][0]["label"]).to_lower()
			_text(_font, Vector2(x + 10, y + 32), sub, 10, GOLD if o["status"] == "done" else DIM, HORIZONTAL_ALIGNMENT_LEFT, 250)
			_text(_font, Vector2(x, y + 17), "+%d XP" % int(o["xp"]), 10, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 270)
			_status_mark(Vector2(x + 280, y + 10), o)
			y += 40
	else:
		for m in ms:
			var r := Rect2(x, y, 306, 47)
			var key := "ms:" + str(m["id"])
			var on := jchosen == key
			var ri := _regions.size()
			var waiting := int(m["tier"]) > int(m["claimed"])
			_regions.append([r, "jsel", key, "%s (%s): %d %s" % [m["title"], m["category"], int(m["value"]), m["unit"]]])
			_rect(r, Color(0.2, 0.15, 0.08, 0.95) if on else Color(0.1, 0.08, 0.06, 0.6))
			if ri == _hover and not on:
				_rect(r, Color(1, 0.85, 0.5, 0.08))
			_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.3, 0.24, 0.15), 1.5 if on else 1.0)
			_text(_font, Vector2(x + 10, y + 17), str(m["title"]), 13, TEXT)
			_text(_font, Vector2(x + 10, y + 17), str(m["category"]).to_upper(), 9, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 260)
			_pips(Vector2(x + 10, y + 24), int(m["tier"]), (m["tiers"] as Array).size())
			var top := int(m["next"]) == 0
			var b := Rect2(x + 90, y + 25, 150, 6)
			_rect(b, Color(0.05, 0.04, 0.03))
			var prev := int(m["tiers"][int(m["tier"]) - 1]) if int(m["tier"]) > 0 else 0
			var f := 1.0 if top else clampf(float(int(m["value"]) - prev) / maxf(float(int(m["next"]) - prev), 1.0), 0.0, 1.0)
			_rect(Rect2(b.position, Vector2(b.size.x * f, b.size.y)), Color(0.86, 0.66, 0.25))
			_text(_font, Vector2(x + 10, y + 43), ("%d %s" % [int(m["value"]), m["unit"]]) + ("" if top else ("  ·  next at %d" % int(m["next"]))), 10, DIM, HORIZONTAL_ALIGNMENT_LEFT, 260)
			if waiting:
				_icon("xp", Rect2(x + 280, y + 14, 18, 18))
			y += 48


## Right: the chosen objective.
func _draw_objective_card(jm: Dictionary) -> void:
	var o: Dictionary = {}
	for ob in jm["objectives"]:
		if "obj:" + str(ob["id"]) == jchosen:
			o = ob
	if o.is_empty():
		return
	var card := Rect2(664, 62, 300, 482)
	_rect_q.push_front([card, PARCHMENT])
	_outline(card, Color(0.42, 0.31, 0.18), 2.0)
	var x := card.position.x + 18
	var wdt := card.size.x - 36
	var kind := "Main objective" if o["kind"] == "main" else "Optional objective"
	if o["kind"] == "main":
		var mains: Array = (jm["objectives"] as Array).filter(func(q): return q["kind"] == "main")
		kind += ", %d of %d" % [mains.find(o) + 1, mains.size()]
	_text(_font, Vector2(x, 84), kind.to_upper(), 9, INK_DIM)
	_text(_title, Vector2(x, 108), str(o["title"]), 19, INK)
	_text(_font, Vector2(x, 126), STATUS_WORDS[o["status"]], 11, Color(0.45, 0.25, 0.05) if o["status"] == "done" else INK_DIM)
	_rect(Rect2(x, 136, wdt, 1), Color(0.42, 0.31, 0.18, 0.5))
	if o["status"] == "locked":
		_wrap(Vector2(x, 158), "Opens when the main objective before it is done.", 12, INK_DIM, wdt, 3)
	else:
		_wrap(Vector2(x, 158), str(o["desc"]), 12, INK, wdt, 5)
	var y := 250.0
	_text(_font, Vector2(x, y), "TO DO", 9, INK_DIM)
	y += 8
	for r in o["reqs"]:
		var met := int(r["have"]) >= int(r["need"])
		_text(_font, Vector2(x + 22, y + 15), str(r["label"]), 12, INK)
		_text(_font, Vector2(x, y + 15), "%d / %d" % [int(r["have"]), int(r["need"])], 12, INK if not met else Color(0.25, 0.45, 0.2), HORIZONTAL_ALIGNMENT_RIGHT, wdt)
		if met:
			_icon("n_check", Rect2(x, y + 2, 16, 16))
		else:
			_outline(Rect2(x + 2, y + 4, 12, 12), Color(0.42, 0.31, 0.18), 1.5)
		var b := Rect2(x + 22, y + 21, wdt - 22, 4)
		_rect(b, Color(0.55, 0.48, 0.36))
		_rect(Rect2(b.position, Vector2(b.size.x * clampf(float(r["have"]) / float(r["need"]), 0.0, 1.0), b.size.y)), Color(0.45, 0.3, 0.1))
		y += 32
	y = maxf(y + 6, 370.0)
	_text(_font, Vector2(x, y), "REWARD", 9, INK_DIM)
	_icon("xp", Rect2(x, y + 8, 20, 20))
	_text(_font, Vector2(x + 26, y + 23), "%d experience" % int(o["xp"]), 12, INK)
	var ix := x + 140
	for it in o["items"]:
		_icon(str(it["id"]), Rect2(ix, y + 8, 20, 20))
		_text(_font, Vector2(ix + 24, y + 23), "%d %s" % [int(it["n"]), str(it["name"]).to_lower()], 12, INK)
		ix += 110
	_claim_button(Rect2(x, 470, wdt, 34), "obj:" + str(o["id"]), str(o["status"]), bool(jm["xp_on"]))


## Right: the chosen milestone, its tiers and rewards.
func _draw_milestone_card(jm: Dictionary) -> void:
	var m: Dictionary = {}
	for q in jm["milestones"]:
		if "ms:" + str(q["id"]) == jchosen:
			m = q
	if m.is_empty():
		return
	var card := Rect2(664, 62, 300, 482)
	_rect_q.push_front([card, PARCHMENT])
	_outline(card, Color(0.42, 0.31, 0.18), 2.0)
	var x := card.position.x + 18
	var wdt := card.size.x - 36
	_text(_font, Vector2(x, 84), ("Milestone · " + str(m["category"])).to_upper(), 9, INK_DIM)
	_text(_title, Vector2(x, 108), str(m["title"]), 19, INK)
	_text(_font, Vector2(x, 126), "%d %s so far" % [int(m["value"]), m["unit"]], 12, INK_DIM)
	_rect(Rect2(x, 136, wdt, 1), Color(0.42, 0.31, 0.18, 0.5))
	_wrap(Vector2(x, 158), "Counted across your whole time on the island, through every session and every life.", 11, INK_DIM, wdt, 3)
	var y := 200.0
	_text(_font, Vector2(x, y), "TIERS", 9, INK_DIM)
	y += 10
	var tiers: Array = m["tiers"]
	for i in tiers.size():
		var reached := int(m["tier"]) > i
		var got := int(m["claimed"]) > i
		_text(_font, Vector2(x + 24, y + 16), "%d %s" % [int(tiers[i]), m["unit"]], 12, INK if reached else INK_DIM)
		_text(_font, Vector2(x, y + 16), "+%d XP" % int(m["xp"][i]), 12, INK if reached else INK_DIM, HORIZONTAL_ALIGNMENT_RIGHT, wdt)
		if got:
			_icon("n_check", Rect2(x, y + 3, 16, 16))
		elif reached:
			_icon("xp", Rect2(x, y + 3, 16, 16))
		else:
			_outline(Rect2(x + 2, y + 5, 12, 12), Color(0.42, 0.31, 0.18), 1.5)
		y += 28
	var waiting := int(m["tier"]) - int(m["claimed"])
	var status := "done" if waiting > 0 else ("claimed" if int(m["claimed"]) >= tiers.size() else "open")
	if waiting > 0:
		_text(_font, Vector2(x, 440), "%d tier%s to claim." % [waiting, "" if waiting == 1 else "s"], 12, Color(0.45, 0.25, 0.05))
	_claim_button(Rect2(x, 470, wdt, 34), "ms:" + str(m["id"]), status, bool(jm["xp_on"]))


## Claim (when a reward waits), or why not.
func _claim_button(r: Rect2, what: String, status: String, xp_on: bool) -> void:
	if status == "done" and xp_on:
		_ink_button(r, "Claim reward", "claim", true)
		_regions[-1][2] = what
		return
	var label: String = {"claimed": "Reward claimed", "open": "Not done yet", "locked": "Not yet open"}.get(status, "Needs progression on")
	_rect(r, Color(0.55, 0.48, 0.36))
	_outline(r, Color(0.42, 0.31, 0.18), 1.5)
	_text(_font, Vector2(r.position.x, r.position.y + 22), label, 13, Color(0.3, 0.24, 0.16), HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	if status == "done" and not xp_on:
		_regions.append([r, "tip", "", "Experience rewards need progression, which is off (?progression=0). The reward waits for you."])


# ---------- Phase 12C: the Quest log ----------

const QUEST_STATUS := {"active": "Under way", "done": "Done: reward waiting", "claimed": "Done", "failed": "Failed", "available": "Not started"}


func _draw_quests_page() -> void:
	var qm: Dictionary = model["quests"]
	for c in [Vector2(8, 8), Vector2(W - 8, 8), Vector2(8, H - 8), Vector2(W - 8, H - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(18, 38), "Character", 22, GOLD)
	_tabs()
	_button(Rect2(W - 150, 16, 132, 28), "Inventory  (I)", "inventory")
	_text(_font, Vector2(W - 160 - 420, 36), "L, K or Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 420)
	_rect(Rect2(16, 52, W - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	var list: Array = qm["quests"]
	if qchosen == "" or list.filter(func(q): return q["id"] == qchosen).is_empty():
		var pick: Array = list.filter(func(q): return q["kind"] == "main" and q["status"] in ["active", "done"])
		qchosen = str(pick[0]["id"]) if not pick.is_empty() else str(list[0]["id"])
	_draw_quest_list(qm)
	_draw_quest_card(qm)


func _quest_group(qm: Dictionary, title: String, rows: Array, y: float, x: float, hint := "") -> float:
	_header(Vector2(x, y), title, 300)
	y += 24
	if rows.is_empty() and hint != "":
		_text(_font, Vector2(x + 4, y + 12), hint, 10, Color(DIM, 0.8), HORIZONTAL_ALIGNMENT_LEFT, 296)
		return y + 20
	for q in rows:
		var r := Rect2(x, y, 300, 32)
		var on: bool = qchosen == q["id"]
		var ri := _regions.size()
		_regions.append([r, "qsel", q["id"], "%s\n%s" % [q["title"], QUEST_STATUS[q["status"]]]])
		_rect(r, Color(0.2, 0.15, 0.08, 0.95) if on else Color(0.1, 0.08, 0.06, 0.6))
		if ri == _hover and not on:
			_rect(r, Color(1, 0.85, 0.5, 0.08))
		_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.3, 0.24, 0.15), 1.5 if on else 1.0)
		var dim: bool = q["status"] in ["available", "claimed"]
		_text(_font, Vector2(x + 10, y + 14), str(q["title"]), 12, DIM if dim else TEXT, HORIZONTAL_ALIGNMENT_LEFT, 220)
		var sub: String = QUEST_STATUS[q["status"]]
		if q["status"] == "active":
			sub = "Stage %d of %d" % [int(q["stage"]) + 1, (q["stages"] as Array).size()]
		_text(_font, Vector2(x + 10, y + 27), sub, 9, GOLD if q["status"] == "done" else (Color(0.85, 0.5, 0.4) if q["status"] == "failed" else DIM))
		if q["status"] == "active" and q["tracked"]:
			_draw_marker_icon(Vector2(x + 280, y + 16))
		elif q["status"] == "done":
			_icon("xp", Rect2(x + 272, y + 7, 18, 18))
		elif q["status"] == "claimed":
			_icon("n_check", Rect2(x + 272, y + 7, 18, 18))
		y += 34
	return y + 4


## The map's quest marker, small (a gold ring and dot).
func _draw_marker_icon(at: Vector2) -> void:
	_marks.append(at)


var _marks: Array = []


## Left: the quests, grouped.
func _draw_quest_list(qm: Dictionary) -> void:
	var list: Array = qm["quests"]
	var x := 20.0
	var y := 62.0
	var mains := list.filter(func(q): return q["kind"] == "main" and q["status"] != "available")
	var main_next := list.filter(func(q): return q["kind"] == "main" and q["status"] == "available")
	y = _quest_group(qm, "Main story", mains, y, x)
	if not main_next.is_empty():
		_text(_font, Vector2(x + 4, y + 2), "%d more chapter%s to come" % [main_next.size(), "" if main_next.size() == 1 else "s"], 10, Color(DIM, 0.8))
		y += 16
	if qm.get("story", false):
		_button(Rect2(x, y, 300, 24), "The story so far", "qstory")   # Phase 16A
		y += 32
	var side_active := list.filter(func(q): return q["kind"] == "side" and q["status"] in ["active", "done"])
	y = _quest_group(qm, "Side quests  (%d of 3)" % side_active.filter(func(q): return q["status"] == "active").size(), side_active, y, x,
		"Ask your settlers (E at a cottage) or a shrine.")
	var side_open := list.filter(func(q): return q["kind"] == "side" and q["status"] == "available")
	var failed := list.filter(func(q): return q["status"] == "failed")
	var finished := list.filter(func(q): return q["kind"] == "side" and q["status"] == "claimed")
	_header(Vector2(x, y), "Elsewhere", 300)
	y += 22
	for row in [["To be asked for", side_open.size(), "available"], ["Completed", finished.size(), "claimed"], ["Failed", failed.size(), "failed"]]:
		var r := Rect2(x, y, 300, 22)
		var first: Array = list.filter(func(q): return q["kind"] == "side" and q["status"] == row[2])
		_regions.append([r, "qsel" if not first.is_empty() else "tip", first[0]["id"] if not first.is_empty() else "", "%s: %d" % [row[0], row[1]]])
		_text(_font, Vector2(x + 4, y + 15), str(row[0]), 11, TEXT if int(row[1]) > 0 else DIM)
		_text(_font, Vector2(x, y + 15), "%d" % int(row[1]), 11, GOLD if row[2] == "claimed" and int(row[1]) > 0 else DIM, HORIZONTAL_ALIGNMENT_RIGHT, 296)
		y += 22


## Right: the chosen quest.
func _draw_quest_card(qm: Dictionary) -> void:
	var q: Dictionary = {}
	for it in qm["quests"]:
		if it["id"] == qchosen:
			q = it
	if q.is_empty():
		return
	var card := Rect2(340, 62, 624, 482)
	_rect_q.push_front([card, PARCHMENT])
	_outline(card, Color(0.42, 0.31, 0.18), 2.0)
	var x := card.position.x + 20
	var wdt := card.size.x - 40
	var kind := ("Main story · chapter %s of %s" % [q.get("chapter", "?"), q.get("chapters", "?")]) if q["kind"] == "main" else "Side quest"   # (Phase 16A: from the story)
	_text(_font, Vector2(x, 84), kind.to_upper(), 9, INK_DIM)
	_text(_title, Vector2(x, 108), str(q["title"]), 20, INK)
	var who: String = str(q["giver"]) if str(q["giver"]) != "" else str(q["from"])
	_text(_font, Vector2(x, 126), "%s  ·  %s" % [QUEST_STATUS[q["status"]], who], 11, Color(0.45, 0.25, 0.05) if q["status"] == "done" else INK_DIM)
	_rect(Rect2(x, 136, wdt, 1), Color(0.42, 0.31, 0.18, 0.5))
	_wrap(Vector2(x, 156), str(q["desc"]), 12, INK, wdt, 3)
	var y := 206.0
	_text(_font, Vector2(x, y), "STAGES", 9, INK_DIM)
	y += 6
	var stages: Array = q["stages"]
	for i in stages.size():
		var sg: Dictionary = stages[i]
		var st := str(sg["state"])
		if st == "done":
			_icon("n_check", Rect2(x, y + 3, 15, 15))
		elif st == "current":
			_rect(Rect2(x + 3, y + 6, 9, 9), Color(0.45, 0.3, 0.1))
		else:
			_outline(Rect2(x + 3, y + 6, 9, 9), Color(0.42, 0.31, 0.18), 1.2)
		_text(_font, Vector2(x + 22, y + 15), "%d.  %s" % [i + 1, sg["text"]], 12, INK if st != "pending" else INK_DIM)
		y += 22
		for r in sg["reqs"]:
			var met := int(r["have"]) >= int(r["need"])
			_text(_font, Vector2(x + 40, y + 13), str(r["label"]), 11, INK)
			if not r["turn_in"]:
				_text(_font, Vector2(x, y + 13), "%d / %d" % [int(r["have"]), int(r["need"])], 11, INK if not met else Color(0.25, 0.45, 0.2), HORIZONTAL_ALIGNMENT_RIGHT, wdt)
				var b := Rect2(x + 40, y + 18, wdt - 40, 3)
				_rect(b, Color(0.55, 0.48, 0.36))
				_rect(Rect2(b.position, Vector2(b.size.x * clampf(float(r["have"]) / float(r["need"]), 0.0, 1.0), b.size.y)), Color(0.45, 0.3, 0.1))
			y += 24
	if str(q["where"]) != "":
		_draw_marker_icon(Vector2(x + 7, y + 12))
		_text(_font, Vector2(x + 20, y + 16), str(q["where"]), 11, Color(0.45, 0.25, 0.05))
		y += 22
	if int(q["failed"]) > 0 and q["status"] != "active":
		_text(_font, Vector2(x, y + 14), "Failed %d time%s: whoever asked was killed before you returned." % [int(q["failed"]), "" if int(q["failed"]) == 1 else "s"], 11, Color(0.6, 0.2, 0.1))
	# Reward and buttons along the bottom.
	_text(_font, Vector2(x, 468), "REWARD", 9, INK_DIM)
	_icon("xp", Rect2(x, 476, 20, 20))
	_text(_font, Vector2(x + 26, 491), "%d experience" % int(q["xp"]), 12, INK)
	var ix := x + 140
	for it in q["items"]:
		_icon(str(it["id"]), Rect2(ix, 476, 20, 20))
		_text(_font, Vector2(ix + 24, 491), "%d %s" % [int(it["n"]), str(it["name"]).to_lower()], 12, INK)
		ix += 120
	var bw := 180.0
	var bx := card.end.x - 20 - bw
	var by := 500.0
	if q.get("brief", false):
		# Phase 16A: the chapter's briefing (and its ending, once done).
		_ink_button(Rect2(bx - (bw + 8 if q["status"] == "done" else 0.0), by, bw, 32), "Briefing", "qbrief", false)
	match str(q["status"]):
		"done":
			if bool(qm["xp_on"]):
				_ink_button(Rect2(bx, by, bw, 32), "Claim reward", "claim", true)
				_regions[-1][2] = "quest:" + str(q["id"])
			else:
				_ink_button(Rect2(bx, by, bw, 32), "Needs progression on", "none", false)
		"active":
			if q["kind"] == "side":
				if qabandoning:
					_ink_button(Rect2(bx - bw - 8, by, bw, 32), "Abandon it", "qabandon", true)
					_ink_button(Rect2(bx, by, bw, 32), "Keep it", "qkeep", false)
					_text(_font, Vector2(x, by + 21), "Abandon? Its progress is lost.", 11, Color(0.6, 0.2, 0.1))
				else:
					if not q["tracked"]:
						_ink_button(Rect2(bx - bw - 8, by, bw, 32), "Show on map", "qtrack", true)
					_ink_button(Rect2(bx, by, bw, 32), "Abandon…", "qask_abandon", false)
		"available":
			_text(_font, Vector2(x, by + 21), str(q["from"]) + ".", 11, INK_DIM)


func _flush_marks() -> void:
	for at in _marks:
		draw_arc(at, 6.0, 0.0, TAU, 18, Color(0, 0, 0, 0.6), 3.5)
		draw_arc(at, 6.0, 0.0, TAU, 18, Color(1.0, 0.8, 0.3), 2.0)
		draw_circle(at, 1.6, Color(1.0, 0.8, 0.3))
	_marks.clear()


# ---------- Phase 12D: the Catalogue ----------

const CAT_PREVIEW_RECT := Rect2(340, 62, 300, 400)
const ProxyScript = preload("res://scripts/preview_proxy.gd")
const BuildingPreview = preload("res://scripts/building_preview.gd")
var cat_preview: SubViewport
var _cat_preview_for := ""


func _cat_entry(id: String) -> Dictionary:
	for e in model.get("unlocks", {}).get("list", []):
		if e["id"] == id:
			return e
	return {}


## The chosen entry's 3D preview (made when the choice changes, never while drawing).
func _ensure_cat_preview() -> void:
	if page != "unlocks" or not has_unlocks():
		_free_cat_preview()
		return
	if uchosen == _cat_preview_for and (cat_preview != null or _cat_entry(uchosen).get("icon", "") == "stew"):
		return
	_free_cat_preview()
	_cat_preview_for = uchosen
	var e := _cat_entry(uchosen)
	if e.is_empty():
		return
	if e["kind"] == "building":
		var bp = BuildingPreview.new()
		add_child(bp)
		bp.build(model["unlocks"]["world"], str(e["building"]))
		cat_preview = bp
		return
	var proxy = ProxyScript.new()
	if e["kind"] == "gear" and e["gear"] == "spear":
		proxy.equipped = "spear"
		proxy.spear_tier = int(e["tier"])
	elif e["kind"] == "gear" and e["gear"] == "armour":
		proxy.armour = true
		proxy.armour_tier = int(e["tier"])
	elif e["kind"] == "gear" and e["gear"] == "sword":
		proxy.equipped = "sword"
		proxy.sword_tier = int(e["tier"])
	elif e["kind"] == "gear" and e["gear"] == "shield":
		proxy.shield_tier = int(e["tier"])
	elif e["id"] == "pitch_torch":
		proxy.torch_time = 1.0
	else:
		proxy.free()
		return   # (the stew: its picture is its icon)
	var cp = Preview.new()
	cp.size = Vector2i(int(CAT_PREVIEW_RECT.size.x), int(CAT_PREVIEW_RECT.size.y))
	add_child(cp)
	cp.build_from(proxy)
	proxy.free()
	cat_preview = cp


func _free_cat_preview() -> void:
	if cat_preview:
		remove_child(cat_preview)
		cat_preview.queue_free()
		cat_preview = null
	_cat_preview_for = ""


const ROW_H := 30.0   # a Catalogue row
const HIST_ROWS := 8  # Phase 12E: history entries on a page
var rpage := 0        # Phase 12E: which page of the history (0: the newest)


## Phase 12E (GRAPHICS_PHASE_12E_REWARDS_SYSTEM.md): the Rewards page. Left,
## the achievements (each with its progress, its reward, and a check once
## earned) and every kind of place charted; right, the history of rewards
## earned, newest first, a page at a time, with totals and what the next
## level's supplies are.
func _draw_rewards_page() -> void:
	var rm: Dictionary = model["rewards"]
	for c in [Vector2(8, 8), Vector2(W - 8, 8), Vector2(8, H - 8), Vector2(W - 8, H - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(18, 38), "Character", 22, GOLD)
	_tabs()
	_button(Rect2(W - 150, 16, 132, 28), "Inventory  (I)", "inventory")
	_rect(Rect2(16, 52, W - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	# Left: the achievements.
	var x := 20.0
	var y := 62.0
	var achs: Array = rm["achievements"]
	_header(Vector2(x, y), "Achievements", 452)
	_text(_font, Vector2(x, y + 12), "%d of %d" % [int(rm["done"]), achs.size()], 10, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 452)
	y += 24
	for a in achs:
		var r := Rect2(x, y, 452, 48)
		var done: bool = a["done"]
		var parts := PackedStringArray()
		for ln in a["lines"]:
			parts.append(str(ln["text"]))
		_regions.append([r, "tip", "", "%s\n%s\nReward: %s" % [a["title"], a["desc"], ", ".join(parts)]])
		_rect(r, Color(0.16, 0.13, 0.06, 0.95) if done else Color(0.1, 0.08, 0.06, 0.6))
		_outline(r, Color(0.78, 0.6, 0.3) if done else Color(0.3, 0.24, 0.15), 1.2)
		_icon("gold", Rect2(x + 7, y + 8, 30, 30), Color.WHITE if done else Color(1, 1, 1, 0.3))
		_text(_font, Vector2(x + 46, y + 19), str(a["title"]), 13, TEXT if done else DIM)
		_text(_font, Vector2(x + 46, y + 37), _rfit(str(a["desc"]), 250, 10), 10, DIM)
		var have := int(a["have"])
		var need := int(a["need"])
		if done:
			_icon("n_check", Rect2(r.end.x - 26, y + 15, 18, 18))
			_text(_font, Vector2(r.end.x - 160, y + 28), _rfit(", ".join(parts), 128, 10), 10, Color(0.62, 0.86, 0.5), HORIZONTAL_ALIGNMENT_RIGHT, 128)
		else:
			_rbar(Rect2(r.end.x - 150, y + 12, 104, 8), float(have) / maxf(float(need), 1.0), Color(0.78, 0.62, 0.3))
			_text(_font, Vector2(r.end.x - 40, y + 20), "%d/%d" % [have, need], 10, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 34)
			_text(_font, Vector2(r.end.x - 150, y + 38), _rfit(", ".join(parts), 142, 10), 10, Color(DIM, 0.8), HORIZONTAL_ALIGNMENT_RIGHT, 142)
		y += 51
	# The charts, as chips under the list.
	y += 2
	_text(_font, Vector2(x, y + 10), "CHARTED", 9, DIM)
	var cx := x + 56
	for c in rm["charts"]:
		var label := "%s %d/%d" % [str(c["name"]).capitalize(), int(c["have"]), int(c["need"])]
		var w := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 14
		if cx + w > x + 452:
			cx = x + 56
			y += 20
		var chip := Rect2(cx, y, w, 16)
		_regions.append([chip, "tip", "", "Every %s found: %s" % [c["name"], "rewarded" if c["done"] else "%d of %d so far" % [int(c["have"]), int(c["need"])]]])
		_rect(chip, Color(0.22, 0.3, 0.14, 0.9) if c["done"] else Color(0.1, 0.08, 0.06, 0.7))
		_text(_font, Vector2(cx, y + 12), label, 10, TEXT if c["done"] else DIM, HORIZONTAL_ALIGNMENT_CENTER, w)
		cx += w + 6
	# Right: the history.
	var hx := 492.0
	var hw := W - hx - 20.0
	var hist: Array = rm["history"]
	_header(Vector2(hx, 62), "Rewards earned", hw)
	_text(_font, Vector2(hx, 74), "%d in all" % int(rm["earned"]), 10, DIM, HORIZONTAL_ALIGNMENT_RIGHT, hw)
	var tot: Dictionary = rm["totals"]
	var items_n := 0
	for item in tot["items"]:
		items_n += int(tot["items"][item])
	_text(_font, Vector2(hx, 102), "In this record: %d experience  ·  %d skill points  ·  %d items" % [int(tot["xp"]), int(tot["points"]), items_n], 11, TEXT)
	var nl := int(rm["next_level"])
	if nl > 0:
		var np := PackedStringArray()
		for ln in rm["next_items"]:
			np.append(str(ln["text"]))
		_text(_font, Vector2(hx, 120), _rfit("Next supplies at level %d: %s" % [nl, ", ".join(np)], hw, 11), 11, GOLD)
	var pages := maxi(ceili(hist.size() / float(HIST_ROWS)), 1)
	rpage = clampi(rpage, 0, pages - 1)
	var hy := 130.0
	if hist.is_empty():
		_wrap(Vector2(hx, hy + 30), "Nothing yet. Rewards from quests, objectives, milestones, places searched, levels and achievements are listed here as you earn them.", 12, DIM, hw, 4)
	for i in range(rpage * HIST_ROWS, mini((rpage + 1) * HIST_ROWS, hist.size())):
		var e: Dictionary = hist[i]
		var r := Rect2(hx, hy, hw, 42)
		var parts := PackedStringArray()
		for ln in e["lines"]:
			parts.append(str(ln["text"]))
		_regions.append([r, "tip", "", "%s (%s)\n%s\n%s\n%s" % [e["title"], e["type"], e["reason"], ", ".join(parts), e["when"]]])
		_rect(r, Color(0.1, 0.08, 0.06, 0.6))
		_outline(r, Color(0.3, 0.24, 0.15), 1.0)
		var badge := Rect2(hx + 6, hy + 6, 74, 14)
		_rect(badge, _type_color(str(e["category"])))
		_text(_font, Vector2(badge.position.x, badge.position.y + 11), str(e["type"]).to_upper(), 8, INK, HORIZONTAL_ALIGNMENT_CENTER, badge.size.x)
		_text(_font, Vector2(hx + 88, hy + 17), _rfit(str(e["title"]), hw - 96, 12), 12, TEXT)
		_text(_font, Vector2(hx + 6, hy + 35), _rfit(", ".join(parts) if not parts.is_empty() else str(e["reason"]), hw - 196, 10), 10, Color(0.62, 0.86, 0.5))
		_text(_font, Vector2(hx + hw - 186, hy + 35), _rfit(str(e["when"]), 180, 10), 10, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 180)
		hy += 45
	if bool(rm["earlier"]):
		_text(_font, Vector2(hx, H - 42), "Rewards earned before this record began are listed as \"before this record\".", 10, DIM)
	if pages > 1:
		_page_button(Rect2(hx, H - 32, 90, 22), "Newer", -1, rpage > 0)
		_text(_font, Vector2(hx, H - 16), "Page %d of %d" % [rpage + 1, pages], 10, DIM, HORIZONTAL_ALIGNMENT_CENTER, hw)
		_page_button(Rect2(hx + hw - 90, H - 32, 90, 22), "Older", 1, rpage < pages - 1)


func _page_button(r: Rect2, label: String, step: int, enabled: bool) -> void:
	var i := _regions.size()
	_regions.append([r, "rpage" if enabled else "tip", step, ""])
	_rect(r, Color(0.3, 0.2, 0.09) if enabled else Color(0.12, 0.1, 0.08, 0.85))
	if i == _hover and enabled:
		_rect(r, Color(1, 0.85, 0.5, 0.12))
	_outline(r, Color(0.85, 0.66, 0.34) if enabled else Color(0.3, 0.25, 0.18), 1.5)
	_text(_font, Vector2(r.position.x, r.position.y + 16), label, 11, TEXT if enabled else DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


## Text cut to `width` with an ellipsis (as the other screens' _fit).
func _rfit(text: String, width: float, fsize: int) -> String:
	if _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= width:
		return text
	var s := text
	while s.length() > 1 and _font.get_string_size(s + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > width:
		s = s.left(s.length() - 1)
	return s.strip_edges() + "…"


func _rbar(r: Rect2, frac: float, color: Color) -> void:
	_rect(r, Color(0.04, 0.03, 0.02, 0.9))
	_rect(Rect2(r.position, Vector2(r.size.x * clampf(frac, 0.0, 1.0), r.size.y)), color)
	_outline(r, Color(0.35, 0.27, 0.16), 1.0)


func _type_color(cat: String) -> Color:
	return {"quest": Color(0.85, 0.66, 0.34), "objective": Color(0.72, 0.62, 0.42), "milestone": Color(0.62, 0.72, 0.5),
		"exploration": Color(0.5, 0.7, 0.78), "level": Color(0.9, 0.8, 0.45), "achievement": Color(0.95, 0.72, 0.3)}.get(cat, Color(0.7, 0.6, 0.45))


func _draw_unlocks_page() -> void:
	var um: Dictionary = model["unlocks"]
	for c in [Vector2(8, 8), Vector2(W - 8, 8), Vector2(8, H - 8), Vector2(W - 8, H - 8)]:
		_icon("rivet", Rect2(c - Vector2(3.5, 3.5), Vector2(7, 7)))
	_text(_title, Vector2(18, 38), "Character", 22, GOLD)
	_tabs()
	_button(Rect2(W - 150, 16, 132, 28), "Inventory  (I)", "inventory")
	_text(_font, Vector2(W - 160 - 420, 36), "Esc to close", 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 420)
	_rect(Rect2(16, 52, W - 32, 1), Color(0.55, 0.42, 0.25, 0.45))
	var list: Array = um["list"]
	if uchosen == "" or _cat_entry(uchosen).is_empty():
		var fresh: Array = list.filter(func(e): return e["new"])
		uchosen = str(fresh[0]["id"]) if not fresh.is_empty() else str(list[0]["id"])
		_ensure_cat_preview.call_deferred()
	# Left: the list, by category.
	var x := 20.0
	var y := 62.0
	_header(Vector2(x, y), "Catalogue", 300)
	_text(_font, Vector2(x, y + 12), "%d of %d unlocked" % [int(um["unlocked"]), int(um["total"])], 10, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 300)
	y += 26
	for cat in ["Equipment", "Items", "Buildings"]:
		var rows: Array = list.filter(func(e): return e["category"] == cat)
		if rows.is_empty():
			continue
		_text(_font, Vector2(x, y + 12), cat.to_upper(), 9, DIM)
		y += 18
		for e in rows:
			# (Phase 12D: one line a row, so eleven fit; the card says the rest.)
			var r := Rect2(x, y, 300, ROW_H)
			var on: bool = uchosen == e["id"]
			var ri := _regions.size()
			var unlocked: bool = e["status"] == "unlocked"
			var met: int = (e["reqs"] as Array).filter(func(q): return q["met"]).size()
			var total: int = (e["reqs"] as Array).size()
			_regions.append([r, "usel", e["id"], "%s\n%s" % [e["name"], "Unlocked" if unlocked else "Locked · %d of %d requirements met" % [met, total]]])
			_rect(r, Color(0.2, 0.15, 0.08, 0.95) if on else Color(0.1, 0.08, 0.06, 0.6))
			if ri == _hover and not on:
				_rect(r, Color(1, 0.85, 0.5, 0.08))
			_outline(r, Color(0.85, 0.66, 0.34) if on else Color(0.3, 0.24, 0.15), 1.5 if on else 1.0)
			_icon(str(e["icon"]), Rect2(x + 6, y + 4, ROW_H - 8, ROW_H - 8), Color.WHITE if unlocked else Color(1, 1, 1, 0.4))
			_text(_font, Vector2(x + 40, y + 20), str(e["name"]), 13, TEXT if unlocked else DIM, HORIZONTAL_ALIGNMENT_LEFT, 170)
			if e["new"]:
				_rect(Rect2(x + 254, y + 7, 38, 16), Color(0.85, 0.6, 0.2))
				_text(_font, Vector2(x + 254, y + 19), "NEW", 9, INK, HORIZONTAL_ALIGNMENT_CENTER, 38)
			elif not unlocked:
				_text(_font, Vector2(x + 200, y + 20), "%d / %d" % [met, total], 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 60)
				_draw_lock(Vector2(x + 272, y + 14))
			else:
				_icon("n_check", Rect2(x + 270, y + 6, 18, 18))
			y += ROW_H + 3
		y += 4
	var e := _cat_entry(uchosen)
	if e.is_empty():
		return
	# Middle: the preview, in a niche like the portrait's.
	_rect(CAT_PREVIEW_RECT, Color(0.05, 0.04, 0.035, 0.95))
	_outline(CAT_PREVIEW_RECT, Color(0.42, 0.32, 0.19), 1.5)
	if e["icon"] == "stew":
		_icon("stew", Rect2(CAT_PREVIEW_RECT.get_center() - Vector2(70, 80), Vector2(140, 140)))
	_text(_font, Vector2(CAT_PREVIEW_RECT.position.x, CAT_PREVIEW_RECT.end.y + 20), str(e["where"]), 12, TEXT, HORIZONTAL_ALIGNMENT_CENTER, CAT_PREVIEW_RECT.size.x)
	_text(_font, Vector2(CAT_PREVIEW_RECT.position.x, CAT_PREVIEW_RECT.end.y + 38), "Costs " + str(e["cost_text"]), 11, DIM, HORIZONTAL_ALIGNMENT_CENTER, CAT_PREVIEW_RECT.size.x)
	_text(_font, Vector2(CAT_PREVIEW_RECT.position.x, CAT_PREVIEW_RECT.end.y + 56), "Preview" + ("" if e["status"] == "unlocked" else ": locked"), 10, Color(DIM, 0.7), HORIZONTAL_ALIGNMENT_CENTER, CAT_PREVIEW_RECT.size.x)
	# Right: the card.
	var card := Rect2(656, 62, 308, 482)
	_rect_q.push_front([card, PARCHMENT])
	_outline(card, Color(0.42, 0.31, 0.18), 2.0)
	var cx := card.position.x + 18
	var wdt := card.size.x - 36
	_text(_font, Vector2(cx, 84), str(e["category"]).to_upper(), 9, INK_DIM)
	_text(_title, Vector2(cx, 108), str(e["name"]), 18, INK)
	var unl: bool = e["status"] == "unlocked"
	_text(_font, Vector2(cx, 126), "Unlocked" if unl else "Locked", 12, Color(0.25, 0.45, 0.2) if unl else Color(0.55, 0.2, 0.1))
	_rect(Rect2(cx, 136, wdt, 1), Color(0.42, 0.31, 0.18, 0.5))
	_wrap(Vector2(cx, 156), str(e["about"]), 12, INK, wdt, 6)
	var y2 := 268.0
	if str(e["stat"]) != "":
		_text(_font, Vector2(cx, y2), "WHAT IT DOES", 9, INK_DIM)
		_wrap(Vector2(cx, y2 + 16), str(e["stat"]), 12, INK, wdt, 2)
		y2 += 50
	_text(_font, Vector2(cx, y2), "TO UNLOCK", 9, INK_DIM)
	y2 += 8
	for q in e["reqs"]:
		if q["met"]:
			_icon("n_check", Rect2(cx, y2 + 2, 16, 16))
		else:
			_outline(Rect2(cx + 2, y2 + 4, 12, 12), Color(0.42, 0.31, 0.18), 1.5)
		_wrap(Vector2(cx + 22, y2 + 15), str(q["text"]), 12, INK if q["met"] else Color(0.45, 0.3, 0.2), wdt - 22, 2)
		y2 += 36
	if unl:
		_wrap(Vector2(cx, 500), "Yours to make. %s." % str(e["where"]), 12, Color(0.25, 0.45, 0.2), wdt, 2)
	else:
		_wrap(Vector2(cx, 500), "It unlocks by itself once every requirement is met.", 11, INK_DIM, wdt, 2)


## A small padlock (drawn: the icon set has none).
func _draw_lock(at: Vector2) -> void:
	_rect(Rect2(at + Vector2(-6, -1), Vector2(12, 10)), Color(0.55, 0.45, 0.3))
	_outline(Rect2(at + Vector2(-4, -7), Vector2(8, 8)), Color(0.55, 0.45, 0.3), 1.6)


func _ink_button(r: Rect2, label: String, id: String, primary: bool) -> void:
	var i := _regions.size()
	_regions.append([r, id, chosen, ""])
	_rect(r, Color(0.38, 0.24, 0.1) if primary else Color(0.62, 0.54, 0.4))
	if i == _hover:
		_rect(r, Color(1, 0.9, 0.6, 0.15))
	_outline(r, Color(0.25, 0.16, 0.07), 1.5)
	_text(_font, Vector2(r.position.x, r.position.y + 22), label, 13, TEXT if primary else INK, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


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


## Phase 12A: text wrapped to `width`, at most `lines` lines.
func _wrap(at: Vector2, text: String, fsize: int, color: Color, width: float, lines: int) -> void:
	_text_q.append([_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, width, fsize, color, lines])


func _flush() -> void:
	for q in _rect_q:
		draw_rect(q[0], q[1])
	if preview and page == "character":
		# The survivor, over the niche's backdrop and under the frame's text.
		draw_texture_rect(preview.get_texture(), PREVIEW_RECT.grow(-1.5), false)
	if cat_preview and page == "unlocks":
		draw_texture_rect(cat_preview.get_texture(), CAT_PREVIEW_RECT.grow(-1.5), false)   # Phase 12D
		if _cat_entry(uchosen).get("status", "") != "unlocked":
			draw_rect(CAT_PREVIEW_RECT.grow(-1.5), Color(0.05, 0.04, 0.03, 0.35))
	for q in _icon_q:
		Icons.draw(self, q[0], q[1], q[2])
	for font in [_font, _title]:
		for q in _text_q:
			if q[0] == font:
				if q.size() > 7:
					draw_multiline_string(q[0], q[1], q[2], q[3], q[4], q[5], q[7], q[6])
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
			_dragging = page == "character"
		"inventory", "do":
			if on_action.is_valid():
				on_action.call("inventory")
		"tab":
			show_page(str(_regions[i][2]))
		"cat":
			category = str(_regions[i][2])
			chosen = ""
			confirming = false
			queue_redraw()
		"skill":
			chosen = str(_regions[i][2])
			for k in model.get("progression", {}).get("skills", []):
				if k["id"] == chosen:
					category = k["category"]
			confirming = false
			queue_redraw()
		"learn":
			confirming = true
			queue_redraw()
		"cancel":
			confirming = false
			queue_redraw()
		"confirm":
			# The request goes to main.gd, which checks it again (points, rank,
			# level) and refreshes this screen; a refused one changes nothing.
			confirming = false
			if on_action.is_valid():
				on_action.call("learn:" + str(_regions[i][2]))
			queue_redraw()
		"jtab":   # Phase 12B: the Journal's middle list
			jlist = str(_regions[i][2])
			jchosen = ""
			queue_redraw()
		"jsel":
			jchosen = str(_regions[i][2])
			queue_redraw()
		"rpage":   # Phase 12E: the history's pages
			rpage = maxi(rpage + int(_regions[i][2]), 0)
			queue_redraw()
		"usel":   # Phase 12D: the Catalogue
			uchosen = str(_regions[i][2])
			if _cat_entry(uchosen).get("new", false) and on_action.is_valid():
				on_action.call("unlock_seen:" + uchosen)   # (looked at: no longer new)
			_ensure_cat_preview()
			queue_redraw()
		"qsel":   # Phase 12C: the Quest log
			qchosen = str(_regions[i][2])
			qabandoning = false
			queue_redraw()
		"qtrack":
			if on_action.is_valid():
				on_action.call("quest_track:" + qchosen)
		"qbrief":   # Phase 16A
			if on_action.is_valid():
				on_action.call("quest_brief:" + qchosen)
		"qstory":
			if on_action.is_valid():
				on_action.call("story_book")
		"qask_abandon":
			qabandoning = true
			queue_redraw()
		"qkeep":
			qabandoning = false
			queue_redraw()
		"qabandon":
			# main.gd checks it (a side quest under way) and refreshes this screen.
			qabandoning = false
			if on_action.is_valid():
				on_action.call("quest_abandon:" + qchosen)
			queue_redraw()
		"claim":
			# main.gd checks the claim (done, not yet claimed) and refreshes this screen.
			if on_action.is_valid():
				on_action.call("claim:" + str(_regions[i][2]))
			queue_redraw()


## Phase 12A: shows a page ("character", "progression" or "journal"; the last
## two only if there is any).
func show_page(p: String) -> void:
	page = p if p == "character" or (p == "progression" and has_progression()) or (p == "journal" and has_journal()) or (p == "quests" and has_quests()) or (p == "unlocks" and has_unlocks()) or (p == "rewards" and has_rewards()) else "character"
	rpage = 0
	qabandoning = false
	_ensure_cat_preview.call_deferred()
	confirming = false
	_hover = -1
	queue_redraw()


func _get_tooltip(at: Vector2) -> String:
	var i := _region_at(at)
	return str(_regions[i][3]) if i >= 0 else ""
