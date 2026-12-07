## Phase 8A (GRAPHICS_PHASE_8A_HUD_STATUS_INTERFACE.md): the status panel,
## in a dark leather and iron frame: health and stamina bars, the three
## survival needs, the conditions the game already has, and the pack's
## resources. Presentation only: it shows the values main.gd already passes
## to the HUD every frame (update()), and changes none of them.
##
## Cheap by design: one Control drawing everything in _draw() (the icons all
## from one shared texture, hud_icons.gd); it is redrawn only when something it
## shows has changed, or while a short animation runs (a bar easing, a hit,
## a heal, a "+3"), and it stops processing as soon as that settles.
## (Before, the card was redrawn every frame.)
extends Control

const Icons = preload("res://scripts/hud_icons.gd")
const TITLE_FONT := preload("res://fonts/Cinzel-Bold.ttf")

const H := 64.0            # the strip's height (in the game's 1280x720 units; the window scales it)
const PAD := 12.0
const SEP := 14.0          # the gap between the strip's parts
const BAR_W := 164.0       # the health and stamina bars' length
const CHIP := 54.0         # one resource: icon and count
const GOLD := Color(0.9, 0.78, 0.52)
const TEXT := Color(0.95, 0.92, 0.86)
const DIM := Color(0.72, 0.68, 0.6)
const HEALTH := Color(0.74, 0.17, 0.13)
const STAMINA := Color(0.62, 0.74, 0.24)
const WINDED := Color(0.62, 0.55, 0.38)
## The pack, in the order shown. The first five are always shown (as the HUD
## always did); the rest only when you have some.
const ITEMS := ["wood", "stone", "berries", "raw_meat", "cooked_meat", "smoked_meat", "bread", "wheat",
	"ore", "iron", "steel", "hide", "salve", "gold", "stew"]   # (Phase 12D: stew)
const ALWAYS := 5
const NEEDS := ["hunger", "warmth", "sanity"]
## What each need does, from the game's own rules (main.gd, player.gd).
const NEED_TIPS := {
	"hunger": "Hunger %d%%\nEat to keep it up. Below 20%% stamina recovers at half speed; at 0 you starve.",
	"warmth": "Warmth %d%%\nFires, a torch and armour keep you warm. At 0 the cold hurts you.",
	"sanity": "Sanity %d%%\nDarkness wears it down at night; light restores it. At 0 madness hurts you.",
}
## The conditions the game has (main.gd decides which hold), with their tips.
const CONDITIONS := {
	"recovering": "Recovering: fed, warm and sane enough, your health slowly returns.",
	"fire": "By a fire: warming up, and wolves keep away.",
	"torch": "Torch: %ds of light left.",
	"lantern": "Lantern lit: light without a torch.",
	"armour": "Armour on: keeps out some of the cold and the blows.",
	"riding": "Riding: faster across the island.",
	"afloat": "Afloat on your boat.",
	"winded": "Out of breath: no sprinting until your stamina recovers a little.",
	"hungry": "Hungry: stamina recovers at half speed.",
	"starving": "Starving: you are losing health. Eat!",
	"freezing": "Freezing: the cold is hurting you. Find a fire.",
	"madness": "Losing your mind: the dark is hurting you. Find light.",
}
const BAD := ["winded", "hungry", "starving", "freezing", "madness"]
const ICON_OF := {"hungry": "starving"}   # an empty bowl for both

var on_backpack := Callable()
var island := ""
var day_text := ""

var _font: Font
var _title: Font
var _health := 100.0
var _max_health := 100.0
var _stamina := 100.0
var _max_stamina := 100.0
var _needs := [100.0, 100.0, 100.0]
var _items := {}
var _conditions: Array = []
var _torch := 0
var _info := ""
var _winded := false
var _first := true

# Animation: shown values ease to the real ones; the "trail" shows what a
# hit took away, then drains; short timers for hit, heal and empty flashes.
var _shown_h := 100.0
var _trail_h := 100.0
var _trail_wait := 0.0
var _shown_s := 100.0
var _trail_s := 100.0
var _hit := 0.0
var _heal := 0.0
var _empty_flash := 0.0
var _pulse := 0.0
var _deltas := {}   # item -> [amount, time left]

var _frame: StyleBoxFlat
var _strip_h := H
var _layout := {}   # name -> Rect2 (for tooltips, clicks and the layout tests)
var _info_label: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # the 64 px icons drawn small, smoothly
	_font = ThemeDB.fallback_font
	_title = TITLE_FONT
	_info_label = Label.new()
	_info_label.add_theme_font_size_override("font_size", 12)
	_info_label.add_theme_color_override("font_color", Color(0.86, 0.82, 0.74))
	_info_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_info_label.add_theme_constant_override("outline_size", 3)
	_info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_info_label)
	set_process(false)


## Called every frame by hud.gd with the game's current values. Redraws only
## if something changed.
func update(stats: Array, maxima: Array, detail: Dictionary) -> void:
	# Compared (and kept) at the precision the panel can show, so the slow
	# drift of hunger or warmth doesn't redraw it every frame: a tenth of a
	# point for the bars, half a percent for the needs' rings.
	var h := snappedf(float(stats[0]), 0.1)
	var s := snappedf(float(stats[1]), 0.1)
	var mh := float(maxima[0])
	var ms := float(maxima[1])
	var needs := [snappedf(float(stats[2]), 0.5), snappedf(float(stats[3]), 0.5), snappedf(float(stats[4]), 0.5)]
	var items: Dictionary = detail.get("items", {})
	var conditions: Array = detail.get("conditions", [])
	var torch := int(detail.get("torch_time", 0.0))
	var info: String = detail.get("info", "")
	var winded: bool = detail.get("winded", false)
	if _first:
		_shown_h = h
		_trail_h = h
		_shown_s = s
		_trail_s = s
		_first = false
	else:
		# Feedback for a change since the last frame.
		if h < _health - 0.5:
			_hit = 0.3
			_trail_h = maxf(_trail_h, _health)
			_trail_wait = 0.45
		elif h > _health + 4.5:
			_heal = 0.7   # a meal, a salve: a big step up at once
		if s <= 0.0 and _stamina > 0.0:
			_empty_flash = 0.5
		if s < _stamina:
			_trail_s = maxf(_trail_s, _stamina)
		for k in items:
			var was := int(_items.get(k, 0))
			var now := int(items[k])
			if now != was and not _items.is_empty():
				_deltas[k] = [now - was + (int(_deltas[k][0]) if _deltas.has(k) else 0), 1.4]
	var changed := h != _health or s != _stamina or mh != _max_health or ms != _max_stamina \
		or needs != _needs or items != _items or conditions != _conditions or torch != _torch \
		or info != _info or winded != _winded
	_health = h
	_stamina = s
	_max_health = mh
	_max_stamina = ms
	_needs = needs
	_items = items.duplicate()
	_conditions = conditions.duplicate()
	_torch = torch
	_winded = winded
	if info != _info:
		_info = info
		_info_label.text = info.replace("\n", "   ·   ")   # one line under the strip
		_info_label.visible = info != ""
	if changed:
		_relayout()
		queue_redraw()
		set_process(true)


func set_header(p_island: String, p_day: String) -> void:
	if p_island != island or p_day != day_text:
		island = p_island
		day_text = p_day
		queue_redraw()


## Is it still moving? (process only while it is)
func _animating() -> bool:
	return absf(_shown_h - _health) > 0.05 or absf(_shown_s - _stamina) > 0.05 or _trail_h > _shown_h + 0.05 \
		or _trail_s > _shown_s + 0.05 or _hit > 0.0 or _heal > 0.0 or _empty_flash > 0.0 or not _deltas.is_empty() \
		or _low_health() or _low_stamina()


func _low_health() -> bool:
	return _health > 0.0 and _health / maxf(_max_health, 1.0) < 0.25


func _low_stamina() -> bool:
	return _stamina / maxf(_max_stamina, 1.0) < 0.25


func _process(delta: float) -> void:
	# Down quickly (you see the hit at once), up a little slower (healing).
	_shown_h = move_toward(_shown_h, _health, delta * (120.0 if _health < _shown_h else 40.0))
	_shown_s = move_toward(_shown_s, _stamina, delta * 160.0)
	_trail_wait = maxf(_trail_wait - delta, 0.0)
	if _trail_wait <= 0.0:
		_trail_h = move_toward(_trail_h, _shown_h, delta * 45.0)
	_trail_s = move_toward(_trail_s, _shown_s, delta * 60.0)
	_trail_h = maxf(_trail_h, _shown_h)
	_trail_s = maxf(_trail_s, _shown_s)
	_hit = maxf(_hit - delta, 0.0)
	_heal = maxf(_heal - delta, 0.0)
	_empty_flash = maxf(_empty_flash - delta, 0.0)
	_pulse += delta
	for k in _deltas.keys():
		_deltas[k][1] = float(_deltas[k][1]) - delta
		if float(_deltas[k][1]) <= 0.0:
			_deltas.erase(k)
	queue_redraw()
	if not _animating():
		set_process(false)


# ---------- Layout ----------

## Where everything goes: one strip, left to right (the island and day, the
## bars, the needs and the pack, the conditions, the resources in two rows),
## with the gear, army and village line under it. It grows sideways; if it
## would reach the minimap, the resources take a third row instead.
func _relayout() -> void:
	var shown := []
	for i in ITEMS.size():
		if i < ALWAYS or int(_items.get(ITEMS[i], 0)) > 0:
			shown.append(ITEMS[i])
	var room := 1280.0 - 12.0 - 214.0   # up to the minimap (the game's width is never under 1280)
	if is_inside_tree():
		room = get_viewport_rect().size.x - 12.0 - 214.0
	var rows := 2
	var L := {}
	var width := 0.0
	var h := H
	while true:
		L = {}
		h = maxf(H, 8.0 + rows * 27.0 + 4.0)
		var mid := h / 2.0
		var x := PAD
		L["header"] = Rect2(x, mid - 20, 172, 40)
		x += 172 + SEP
		L["health_icon"] = Rect2(x, mid - 21, 20, 20)
		L["health"] = Rect2(x + 26, mid - 19, BAR_W, 16)
		L["stamina_icon"] = Rect2(x + 2, mid + 3, 17, 17)
		L["stamina"] = Rect2(x + 26, mid + 6, BAR_W, 11)
		x += 26 + BAR_W + SEP
		for i in 3:
			L["need_" + NEEDS[i]] = Rect2(x + i * 45, mid - 21, 42, 42)
		x += 3 * 45
		L["backpack"] = Rect2(x, mid - 21, 42, 42)
		x += 42 + SEP
		if not _conditions.is_empty():
			var ccols := int(ceil(_conditions.size() / 2.0))
			for i in _conditions.size():
				L["cond_" + str(_conditions[i])] = Rect2(x + (i / 2) * 28, mid - 26 + (i % 2) * 27, 25, 25)
			x += ccols * 28 + SEP - 4
		L["items_left"] = Rect2(x - SEP / 2.0, 8, 1, h - 16)
		var cols := int(ceil(shown.size() / float(rows)))
		var top := mid - rows * 27.0 / 2.0 + 2.0
		for i in shown.size():
			L["item_" + str(shown[i])] = Rect2(x + (i % cols) * CHIP, top + (i / cols) * 27, CHIP - 4, 22)
		x += cols * CHIP
		width = x + PAD - 4
		if width <= room or rows >= 4:
			break
		rows += 1
	var y := h
	if _info != "":
		_info_label.position = Vector2(4, h + 3)
		_info_label.size = Vector2(maxf(width, 420.0), 0)
		y = h + 3 + _info_label.get_combined_minimum_size().y
	_strip_h = h
	_layout = L
	var want := Vector2(width, y)
	if custom_minimum_size != want:
		custom_minimum_size = want
		size = want


## The panel's parts, in screen coordinates (for the layout tests).
func layout_rects() -> Dictionary:
	var out := {}
	for k in _layout:
		out[k] = Rect2(get_global_transform() * (_layout[k] as Rect2).position, (_layout[k] as Rect2).size * get_global_transform().get_scale())
	return out


# ---------- Drawing ----------

var draws := 0   # how many times it has been drawn (the HUD benchmark counts them)


func _draw() -> void:
	draws += 1
	if _layout.is_empty():
		_relayout()
	_draw_frame(Rect2(0, 0, size.x, _strip_h))
	# Header: the island, and the day and time.
	var hr: Rect2 = _layout["header"]
	_text(_title, hr.position + Vector2(0, 15), island, HORIZONTAL_ALIGNMENT_LEFT, hr.size.x, 14, GOLD)
	_text(_font, hr.position + Vector2(0, 34), day_text, HORIZONTAL_ALIGNMENT_LEFT, hr.size.x, 11, DIM)
	# Thin bronze rules between the strip's parts.
	for k in ["health_icon", "need_hunger", "items_left"]:
		var at: float = (_layout[k] as Rect2).position.x - SEP / 2.0 if k != "items_left" else (_layout[k] as Rect2).position.x
		_line(Vector2(at, 10), Vector2(at, _strip_h - 10), Color(0.55, 0.42, 0.25, 0.4), 1.0)
	_draw_health()
	_draw_stamina()
	for i in 3:
		_draw_need(i)
	_draw_backpack()
	for c in _conditions:
		_draw_condition(str(c))
	for k in _layout:
		if str(k).begins_with("item_"):
			_draw_item(str(k).trim_prefix("item_"))
	_flush()


## Dark leather, a thin bronze edge, iron rivets at the corners.
func _draw_frame(r: Rect2) -> void:
	if _frame == null:
		_frame = StyleBoxFlat.new()
		_frame.bg_color = Color(0.085, 0.068, 0.05, 0.8)
		_frame.border_color = Color(0.48, 0.36, 0.2, 0.9)
		_frame.set_border_width_all(2)
		_frame.set_corner_radius_all(6)
		_frame.shadow_color = Color(0, 0, 0, 0.35)
		_frame.shadow_size = 5
	draw_style_box(_frame, r)
	_stroke_rect(Rect2(r.position + Vector2(4, 4), r.size - Vector2(8, 8)), Color(0.75, 0.58, 0.33, 0.14), 1.0)
	for c in [Vector2(7, 7), Vector2(r.size.x - 7, 7), Vector2(7, r.size.y - 7), Vector2(r.size.x - 7, r.size.y - 7)]:
		_icon("rivet", Rect2(c - Vector2(3, 3), Vector2(6, 6)))


## A bar's iron frame and dark trough; returns the inside.
func _bar_frame(r: Rect2, edge: Color) -> Rect2:
	_fill_rect(r.grow(2.0), Color(0.07, 0.06, 0.05, 0.95))
	_stroke_rect(r.grow(2.0), edge, 1.5)
	_fill_rect(r, Color(0.04, 0.035, 0.03))
	return r


func _bar_fill(inner: Rect2, frac: float, color: Color) -> void:
	if frac <= 0.0:
		return
	var f := Rect2(inner.position, Vector2(inner.size.x * clampf(frac, 0.0, 1.0), inner.size.y))
	_fill_rect(f, color)
	# A soft highlight along the top and shade along the bottom: depth, not a gradient.
	_fill_rect(Rect2(f.position, Vector2(f.size.x, f.size.y * 0.32)), Color(1, 1, 1, 0.16))
	_fill_rect(Rect2(f.position + Vector2(0, f.size.y * 0.72), Vector2(f.size.x, f.size.y * 0.28)), Color(0, 0, 0, 0.22))


func _ticks(inner: Rect2) -> void:
	for q in [0.25, 0.5, 0.75]:
		var x: float = inner.position.x + inner.size.x * float(q)
		_line(Vector2(x, inner.position.y + 1), Vector2(x, inner.end.y - 1), Color(0, 0, 0, 0.35), 1.0)


func _draw_health() -> void:
	var r: Rect2 = _layout["health"]
	var top := maxf(_max_health, 1.0)
	var edge := Color(0.58, 0.46, 0.28)
	if _low_health():
		# A slow, subtle pulse of the frame: a warning, not a strobe.
		edge = edge.lerp(Color(0.95, 0.25, 0.18), 0.45 + 0.35 * sin(_pulse * 3.2))
	if _hit > 0.0:
		edge = edge.lerp(Color(1, 0.85, 0.7), _hit / 0.3 * 0.6)
	if _heal > 0.0:
		edge = edge.lerp(Color(0.55, 0.95, 0.45), _heal / 0.7 * 0.8)
	var inner := _bar_frame(r, edge)
	# What the hit took, fading out behind the bar.
	if _trail_h > _shown_h:
		_bar_fill(inner, _trail_h / top, Color(0.95, 0.72, 0.55, 0.85))
	var fill := HEALTH
	if _heal > 0.0:
		fill = fill.lerp(Color(0.85, 0.35, 0.3), _heal / 0.7 * 0.5)
	_bar_fill(inner, _shown_h / top, fill)
	_ticks(inner)
	var dead := _health <= 0.0
	_icon("health", _layout["health_icon"], Color(0.45, 0.45, 0.45) if dead else Color.WHITE)
	var txt := "%d / %d" % [int(ceil(_health)), int(_max_health)]
	_outlined(Vector2(inner.position.x, inner.position.y + 13), txt, inner.size.x - 5, 12, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)


func _draw_stamina() -> void:
	var r: Rect2 = _layout["stamina"]
	var top := maxf(_max_stamina, 1.0)
	var edge := Color(0.5, 0.42, 0.28)
	if _low_stamina() and not _winded:
		edge = edge.lerp(Color(0.85, 0.8, 0.35), 0.3 + 0.25 * sin(_pulse * 4.0))
	if _empty_flash > 0.0:
		edge = edge.lerp(Color(1, 0.9, 0.6), _empty_flash / 0.5)
	var inner := _bar_frame(r, edge)
	if _trail_s > _shown_s:
		_bar_fill(inner, _trail_s / top, Color(0.85, 0.85, 0.55, 0.55))
	_bar_fill(inner, _shown_s / top, WINDED if _winded else STAMINA)
	_ticks(inner)
	_icon("stamina", _layout["stamina_icon"], Color(0.75, 0.7, 0.6) if _winded else Color.WHITE)
	if _winded:
		_outlined(Vector2(inner.position.x + 4, inner.position.y + 10), "WINDED", inner.size.x - 8, 10, Color(1, 0.9, 0.7), HORIZONTAL_ALIGNMENT_LEFT, _title)
	_outlined(Vector2(inner.position.x, inner.position.y + 10), "%d" % int(ceil(_stamina)), inner.size.x - 6, 11, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)


## A need: its icon on a dark coin, ringed by how full it is.
func _draw_need(i: int) -> void:
	var r: Rect2 = _layout["need_" + NEEDS[i]]
	var c := r.get_center()
	var v := clampf(float(_needs[i]) / 100.0, 0.0, 1.0)
	_icon("coin", Rect2(c - Vector2(20, 20), Vector2(40, 40)))
	var ring := Color(0.86, 0.72, 0.42)
	if v < 0.25:
		ring = Color(0.92, 0.3, 0.2)
	elif v < 0.5:
		ring = Color(0.9, 0.62, 0.3)
	if v > 0.0:
		_arc(c, 17.0, -PI / 2.0, -PI / 2.0 + TAU * v, 40, ring, 3.0, true)
	_icon(NEEDS[i], Rect2(c - Vector2(13, 13), Vector2(26, 26)), Color.WHITE if v > 0.0 else Color(0.6, 0.6, 0.6))


func _draw_backpack() -> void:
	var r: Rect2 = _layout["backpack"]
	var c := r.get_center()
	_icon("coin", Rect2(c - Vector2(20, 20), Vector2(40, 40)))
	_icon("backpack", Rect2(c - Vector2(13, 13), Vector2(26, 26)))


func _draw_condition(name: String) -> void:
	var r: Rect2 = _layout.get("cond_" + name, Rect2())
	if r.size.x <= 0.0:
		return
	var bad := name in BAD
	_fill_rect(r, Color(0.06, 0.05, 0.04, 0.92))
	_stroke_rect(r, Color(0.8, 0.3, 0.2, 0.9) if bad else Color(0.55, 0.45, 0.28, 0.85), 1.5)
	_icon(ICON_OF.get(name, name), r.grow(-2.0))
	if name == "torch" and _torch > 0:
		_outlined(Vector2(r.position.x, r.end.y - 2), "%d" % _torch, r.size.x - 1, 10, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)


func _draw_item(name: String) -> void:
	var r: Rect2 = _layout["item_" + name]
	var n := int(_items.get(name, 0))
	_icon(name, Rect2(r.position + Vector2(0, 1), Vector2(20, 20)), Color.WHITE if n > 0 else Color(1, 1, 1, 0.4))
	_text(_font, r.position + Vector2(23, 16), str(n), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 23, 13, TEXT if n > 0 else DIM)
	if _deltas.has(name):
		var d := int(_deltas[name][0])
		var t := float(_deltas[name][1]) / 1.4
		if d != 0:
			var col := Color(0.6, 0.95, 0.5) if d > 0 else Color(1.0, 0.55, 0.45)
			col.a = clampf(t * 1.6, 0.0, 1.0)
			_outlined(r.position + Vector2(23, 6 - (1.0 - t) * 8.0), ("+%d" if d > 0 else "%d") % d, r.size.x, 10, col, HORIZONTAL_ALIGNMENT_LEFT)


func _outlined(at: Vector2, text: String, width: float, fsize: int, color: Color, align: int, font: Font = null) -> void:
	_text(font if font else _font, at, text, align, width, fsize, color, true)


# Drawing is gathered and done in passes, by texture: the shapes as they come,
# then every icon (one shared texture), then the text, outlines before fills,
# one font at a time. Each change of texture starts a new draw call, so
# drawing an icon, a number, an icon, a number... would cost one each.
var _icon_q: Array = []
var _text_q: Array = []
var _rect_q: Array = []     # filled rectangles, in order
var _circle_q: Array = []
var _stroke_q: Array = []   # lines, arcs and outlined rectangles


func _fill_rect(r: Rect2, color: Color) -> void:
	_rect_q.append([r, color])


func _circle(c: Vector2, radius: float, color: Color) -> void:
	_circle_q.append([c, radius, color])


## An outlined rectangle as four thin filled ones (they batch; a drawn
## outline is a draw call of its own in this renderer).
func _stroke_rect(r: Rect2, color: Color, width: float) -> void:
	var h := width / 2.0
	_fill_rect(Rect2(r.position.x - h, r.position.y - h, r.size.x + width, width), color)
	_fill_rect(Rect2(r.position.x - h, r.end.y - h, r.size.x + width, width), color)
	_fill_rect(Rect2(r.position.x - h, r.position.y + h, width, r.size.y - width), color)
	_fill_rect(Rect2(r.end.x - h, r.position.y + h, width, r.size.y - width), color)


## Straight lines here are all upright or level: a thin filled rectangle.
func _line(a: Vector2, b: Vector2, color: Color, width: float) -> void:
	var r := Rect2(a, Vector2.ZERO).expand(b)
	_fill_rect(r.grow_individual(width / 2.0 if r.size.x < 0.5 else 0.0, width / 2.0 if r.size.y < 0.5 else 0.0,
		width / 2.0 if r.size.x < 0.5 else 0.0, width / 2.0 if r.size.y < 0.5 else 0.0), color)


func _arc(c: Vector2, radius: float, from: float, to: float, points: int, color: Color, width: float, aa: bool) -> void:
	_stroke_q.append(["arc", c, radius, from, to, points, color, width, aa])


func _icon(name: String, at: Rect2, modulate := Color.WHITE) -> void:
	_icon_q.append([name, at, modulate])


func _text(font: Font, at: Vector2, text: String, align: int, width: float, fsize: int, color: Color, outline := false) -> void:
	_text_q.append([font, at, text, align, width, fsize, color, outline])


func _flush() -> void:
	for q in _rect_q:
		draw_rect(q[0], q[1])
	for q in _circle_q:
		draw_circle(q[0], q[1], q[2])
	for q in _icon_q:
		Icons.draw(self, q[0], q[1], q[2])
	# The needs' rings, over their coins (the only lines left: three arcs).
	for q in _stroke_q:
		match q[0]:
			"rect":
				draw_rect(q[1], q[2], false, q[3])
			"line":
				draw_line(q[1], q[2], q[3], q[4])
			"arc":
				draw_arc(q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8])
	_rect_q.clear()
	_circle_q.clear()
	_stroke_q.clear()
	for font in [_font, _title]:
		for q in _text_q:
			if q[0] == font and q[7]:
				draw_string_outline(q[0], q[1], q[2], q[3], q[4], q[5], 3, Color(0, 0, 0, (q[6] as Color).a * 0.85))
		for q in _text_q:
			if q[0] == font:
				draw_string(q[0], q[1], q[2], q[3], q[4], q[5], q[6])
	_icon_q.clear()
	_text_q.clear()


# ---------- Tooltips and the backpack ----------

func _get_tooltip(at: Vector2) -> String:
	for k in _layout:
		if not (_layout[k] as Rect2).has_point(at):
			continue
		var key := str(k)
		if key.begins_with("need_"):
			var need := key.trim_prefix("need_")
			return NEED_TIPS[need] % int(round(float(_needs[NEEDS.find(need)])))
		if key.begins_with("cond_"):
			var c := key.trim_prefix("cond_")
			return CONDITIONS[c] % _torch if c == "torch" else CONDITIONS.get(c, "")
		if key.begins_with("item_"):
			return "%s: %d" % [key.trim_prefix("item_").replace("_", " ").capitalize(), int(_items.get(key.trim_prefix("item_"), 0))]
		match key:
			"health", "health_icon":
				return "Health %d / %d" % [int(ceil(_health)), int(_max_health)]
			"stamina", "stamina_icon":
				return "Stamina %d / %d\nSprinting and attacking use it; it comes back when you rest." % [int(ceil(_stamina)), int(_max_stamina)]
			"backpack":
				return "Inventory (I)"
	return ""


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and _layout.has("backpack") \
			and (_layout["backpack"] as Rect2).has_point(mb.position):
		accept_event()
		if on_backpack.is_valid():
			on_backpack.call()
