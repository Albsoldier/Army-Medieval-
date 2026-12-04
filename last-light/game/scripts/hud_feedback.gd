## Phase 8F (GRAPHICS_PHASE_8F_GAMEPLAY_FEEDBACK_POLISH.md): gameplay
## feedback in the HUD's style, on one layer that never takes the mouse:
##  - numbers and gains that rise from where they happened (a hit on a wolf,
##    a bite on you, the wood off a tree), then fade;
##  - a hit marker on the enemy your blow struck (bigger when it falls);
##  - a red mark at the screen's edge toward what bit you;
##  - the interaction prompt (its key, and what it does) above the thing you'd
##    use, fading in, and gone when nothing is in reach;
##  - notifications: one card per message with an icon by kind (gain,
##    success, warning, danger, news), repeats counted instead of stacked,
##    gathered items added up, slid in and faded out on a timer.
##
## Presentation only: main.gd and hud.gd call it from the game's own events
## (_attack, _hurt, _interact, _update_hint, toast()); nothing here changes a
## value. It works only while something is showing or moving (_process stops
## itself), and draws in passes like the other screens.
extends "res://scripts/hud_draw.gd"

const NOTE_LIFE := 4.5
const NOTE_FADE := 0.8
const NOTE_MAX := 5
const NOTE_H := 30.0
const RISE := 38.0
## Colour of a notification's edge, by kind.
const KIND_COLOR := {"item": Color(0.86, 0.72, 0.42), "success": Color(0.45, 0.75, 0.35),
	"warning": Color(0.92, 0.66, 0.22), "danger": Color(0.85, 0.27, 0.2), "info": Color(0.62, 0.52, 0.36)}
const KIND_ICON := {"success": "n_check", "warning": "n_warn", "danger": "n_danger", "info": "m_scroll"}

var camera: Camera3D
var notice_rect := Rect2(14, 400, 620, 180)   # where the notifications stack (the old toasts' box)

var _floats: Array = []    # {text, icon, color, at (Vector3), t, life, size}
var _marks: Array = []     # {at, t, life, kill}
var _arrows: Array = []    # {from (Vector3), to (Vector3), t, life}
var _notes: Array = []     # {text, kind, icon, key, amount, count, t, in}
var _prompt := {}          # {key, label, at, hold, t}
var _prompt_shown := false
var marks_shown := 0   # hit markers shown so far (for the tests)


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


# ---------- What the game calls ----------

## A number or gain rising from a point in the world.
func float_text(text: String, at: Vector3, color: Color, icon := "", size := 16, life := 1.1) -> void:
	_floats.append({"text": text, "icon": icon, "color": color, "at": at, "t": 0.0, "life": life, "size": size})
	if _floats.size() > 24:
		_floats.pop_front()
	_wake()


## A hit marker on the enemy your blow struck.
func hit_marker(at: Vector3, kill := false) -> void:
	_marks.append({"at": at, "t": 0.0, "life": 0.36 if kill else 0.22, "kill": kill})
	marks_shown += 1
	_wake()


## A mark at the screen's edge, toward where the blow came from.
func hurt_from(from: Vector3, to: Vector3) -> void:
	_arrows.append({"from": from, "to": to, "t": 0.0, "life": 0.9})
	if _arrows.size() > 4:
		_arrows.pop_front()
	_wake()


## The interaction prompt above `at` (an empty label hides it).
func set_prompt(key: String, label: String, at: Vector3, hold := false) -> void:
	if label == "":
		if _prompt_shown:
			_prompt_shown = false
			_prompt = {}
			queue_redraw()
		return
	if not _prompt_shown or _prompt.get("label", "") != label or _prompt.get("key", "") != key:
		_prompt = {"key": key, "label": label, "at": at, "hold": hold, "t": 0.0}
	else:
		_prompt["at"] = at
	_prompt_shown = true
	_wake()


## A notification. `item` (with `amount`) adds up gains of the same item.
func notify(text: String, kind := "info", icon := "", item := "", amount := 0) -> void:
	for n in _notes:
		var same: bool = (item != "" and n["item"] == item) or (item == "" and n["item"] == "" and n["text"] == text)
		if same and n["t"] < NOTE_LIFE:
			if item != "":
				n["amount"] = int(n["amount"]) + amount
				n["text"] = text   # (the caller's wording, with the new sum below)
			else:
				n["count"] = int(n["count"]) + 1
			n["t"] = 0.0
			_wake()
			return
	_notes.append({"text": text, "kind": kind, "icon": icon if icon != "" else str(KIND_ICON.get(kind, "m_scroll")),
		"item": item, "amount": amount, "count": 1, "t": 0.0})
	while _notes.size() > NOTE_MAX:
		_notes.pop_front()
	_wake()


func notes() -> Array:
	return _notes


func busy() -> bool:
	return not (_floats.is_empty() and _marks.is_empty() and _arrows.is_empty() and _notes.is_empty()) or _prompt_shown


func _wake() -> void:
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	# A slow frame counts as at most 0.1 s, so on a slow device a short-lived
	# marker is still drawn (more slowly) rather than gone before it shows.
	delta = minf(delta, 0.1)
	for list in [_floats, _marks, _arrows]:
		for e in list:
			e["t"] = float(e["t"]) + delta
	_floats = _floats.filter(func(e): return e["t"] < e["life"])
	_marks = _marks.filter(func(e): return e["t"] < e["life"])
	_arrows = _arrows.filter(func(e): return e["t"] < e["life"])
	for n in _notes:
		n["t"] = float(n["t"]) + delta
	_notes = _notes.filter(func(n): return n["t"] < NOTE_LIFE + NOTE_FADE)
	if _prompt_shown:
		_prompt["t"] = float(_prompt["t"]) + delta
	if not busy():
		set_process(false)
	queue_redraw()


# ---------- Drawing ----------

func _screen(at: Vector3) -> Variant:
	if camera == null or not is_instance_valid(camera) or camera.is_position_behind(at):
		return null
	# The camera's viewport is the window; the HUD is in the scaled canvas.
	var p := camera.unproject_position(at)
	var vp := get_viewport_rect().size
	var win := Vector2(camera.get_viewport().get_visible_rect().size)
	return p * (vp / win) if win.x > 0.0 else p


func _draw() -> void:
	draws += 1
	_regions.clear()
	var vp := get_viewport_rect().size
	# The edge marks toward what bit you (drawn now: polygons, under the rest).
	for a in _arrows:
		var sp = _screen(a["from"])
		var me = _screen(a["to"])
		var centre: Vector2 = me if me != null else vp * 0.5
		var dir: Vector2 = ((sp - centre) if sp != null else Vector2(0, -1)).normalized()
		if dir == Vector2.ZERO:
			dir = Vector2(0, -1)
		var k: float = float(a["t"]) / float(a["life"])
		var alpha := 0.85 * (1.0 - k)
		var r := Vector2(vp.x * 0.44, vp.y * 0.40)
		var tip := vp * 0.5 + Vector2(dir.x * r.x, dir.y * r.y)
		var side := dir.orthogonal() * 22.0
		draw_colored_polygon(PackedVector2Array([tip + dir * 18.0, tip + side - dir * 6.0, tip - side - dir * 6.0]), Color(0.85, 0.12, 0.08, alpha))
	# Hit markers: four short ticks round the enemy.
	for m in _marks:
		var p = _screen(m["at"])
		if p == null:
			continue
		var k: float = float(m["t"]) / float(m["life"])
		var kill: bool = m["kill"]
		var rad := lerpf(12.0, 24.0 if kill else 18.0, k)
		var col := Color(0.95, 0.3, 0.2, 1.0 - k) if kill else Color(1.0, 0.88, 0.55, 1.0 - k)
		var length := 13.0 if kill else 10.0
		var width := 4.0 if kill else 3.0
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var a2: Vector2 = p + d.normalized() * rad
			var b2: Vector2 = p + d.normalized() * (rad + length)
			draw_line(a2, b2, Color(0, 0, 0, 0.6 * (1.0 - k)), width + 2.0, true)   # a dark edge, to read on snow and sand
			draw_line(a2, b2, col, width, true)
	# Rising numbers and gains.
	for f in _floats:
		var p = _screen(f["at"])
		if p == null:
			continue
		var k: float = float(f["t"]) / float(f["life"])
		var pos: Vector2 = p + Vector2(0, -RISE * k - 10.0)
		var a3 := 1.0 if k < 0.6 else 1.0 - (k - 0.6) / 0.4
		var size: int = int(f["size"]) + (3 if float(f["t"]) < 0.12 else 0)
		var col: Color = f["color"]
		col.a = a3
		var text := str(f["text"])
		var tw := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var icon := str(f["icon"])
		var x0 := pos.x - (tw + (20.0 if icon != "" else 0.0)) * 0.5
		if icon != "":
			_icon(icon, Rect2(Vector2(x0, pos.y - 15), Vector2(18, 18)), Color(1, 1, 1, a3))
			x0 += 20.0
		_outlined(Vector2(x0, pos.y), text, size, col)
	_draw_prompt(vp)
	_draw_notes()
	_flush()


## Text with a dark outline (queued as four shadows and the text).
func _outlined(at: Vector2, text: String, size: int, col: Color, font: Font = null) -> void:
	var f := font if font else _font
	var sh := Color(0, 0, 0, col.a * 0.85)
	for o in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1), Vector2(1, 1)]:
		_text(f, at + o, text, size, sh)
	_text(f, at, text, size, col)


func _draw_prompt(vp: Vector2) -> void:
	if not _prompt_shown:
		return
	var p = _screen(_prompt["at"])
	var key := str(_prompt["key"])
	var label := str(_prompt["label"])
	var a := clampf(float(_prompt["t"]) / 0.15, 0.0, 1.0)
	var lw := _title.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var w := lw + 22.0 + (34.0 if key != "" else 0.0) + (36.0 if _prompt["hold"] else 0.0)
	var h := 32.0
	var at: Vector2
	if p == null:
		at = Vector2(vp.x * 0.5 - w * 0.5, vp.y - 150.0)
	else:
		at = (p as Vector2) + Vector2(-w * 0.5, -h - 14.0 - 6.0 * (1.0 - a))
	at.x = clampf(at.x, 8.0, vp.x - w - 8.0)
	at.y = clampf(at.y, 60.0, vp.y - 150.0)
	var r := Rect2(at, Vector2(w, h))
	_rect(r, Color(0.07, 0.055, 0.04, 0.86 * a))
	_outline(r, Color(0.62, 0.48, 0.26, a), 1.0)
	var x := r.position.x + 8.0
	if key != "":
		var kr := Rect2(x, r.position.y + 5, 24 if key.length() == 1 else 12 + key.length() * 8, 22)
		_rect(kr, Color(0.22, 0.15, 0.07, a))
		_outline(kr, Color(GOLD.r, GOLD.g, GOLD.b, a), 1.5)
		_text(_title, Vector2(kr.position.x, kr.position.y + 16), key, 13, Color(GOLD.r, GOLD.g, GOLD.b, a), HORIZONTAL_ALIGNMENT_CENTER, kr.size.x)
		x = kr.end.x + 8.0
		if _prompt["hold"]:
			_text(_font, Vector2(x, r.position.y + 21), "hold", 11, Color(DIM.r, DIM.g, DIM.b, a))
			x += 36.0
	_text(_title, Vector2(x, r.position.y + 21), label, 14, Color(TEXT.r, TEXT.g, TEXT.b, a) if key != "" else Color(DIM.r, DIM.g, DIM.b, a))
	# A small notch pointing down at the thing.
	if p != null:
		var c := Vector2(clampf((p as Vector2).x, r.position.x + 10, r.end.x - 10), r.end.y)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-6, 0), c + Vector2(6, 0), c + Vector2(0, 7)]), Color(0.62, 0.48, 0.26, a))


func _draw_notes() -> void:
	var y := notice_rect.end.y
	for i in range(_notes.size() - 1, -1, -1):
		var n: Dictionary = _notes[i]
		var t := float(n["t"])
		var a := clampf(t / 0.18, 0.0, 1.0)
		if t > NOTE_LIFE:
			a = 1.0 - (t - NOTE_LIFE) / NOTE_FADE
		var slide := (1.0 - clampf(t / 0.18, 0.0, 1.0)) * -18.0
		var text := str(n["text"])
		if str(n["item"]) != "":
			text = "+%d %s" % [int(n["amount"]), text]
		var count := int(n["count"])
		var tw := minf(_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x, notice_rect.size.x - 80.0)
		var w := tw + 52.0 + (34.0 if count > 1 else 0.0)
		y -= NOTE_H + 4.0
		if y < notice_rect.position.y:
			break
		var r := Rect2(notice_rect.position.x + slide, y, w, NOTE_H)
		var edge: Color = KIND_COLOR.get(str(n["kind"]), KIND_COLOR["info"])
		_rect(r, Color(0.07, 0.055, 0.04, 0.82 * a))
		_rect(Rect2(r.position, Vector2(3, r.size.y)), Color(edge.r, edge.g, edge.b, a))
		_icon(str(n["icon"]), Rect2(r.position + Vector2(10, 5), Vector2(20, 20)), Color(1, 1, 1, a))
		var col := Color(TEXT.r, TEXT.g, TEXT.b, a)
		if str(n["kind"]) == "danger":
			col = Color(1.0, 0.78, 0.7, a)
		_text(_font, Vector2(r.position.x + 38, r.position.y + 20), _fit(text, notice_rect.size.x - 80.0, 14), 14, col)
		if count > 1:
			_text(_title, Vector2(r.end.x - 36, r.position.y + 20), "×%d" % count, 13, Color(GOLD.r, GOLD.g, GOLD.b, a))
