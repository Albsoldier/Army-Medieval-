## Phase 12E (GRAPHICS_PHASE_12E_REWARDS_SYSTEM.md): reward cards. One card
## at a time at the top of the screen, in the HUD's dark-and-gold style: what
## kind of reward it is, its name, what it gave (experience, a skill point,
## items, each with its icon) and why. It slides down and fades in, holds,
## then fades out; the next waits its turn. A reward is shown once (its key),
## so nothing repeats. Presentation only: main.gd has paid the reward before
## a card is made. Like the other HUD layers it never takes the mouse and works
## only while a card is showing.
extends "res://scripts/hud_draw.gd"

const IN := 0.35
const HOLD := 4.2
const OUT := 0.5
const W := 400.0
const QUEUE_MAX := 6

var shown := 0          # cards shown so far (for the tests)
var _queue: Array = []  # cards waiting
var _card := {}         # the card showing ({} when none)
var _t := 0.0
var _seen := {}         # keys shown


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


## Queues a card: {key, title, type, icon, lines: [{icon, text}], reason, more?}.
## A key already shown or waiting is ignored.
func add(card: Dictionary) -> void:
	var key := str(card.get("key", ""))
	if key != "" and _seen.has(key):
		return
	if key != "":
		_seen[key] = true
	if _queue.size() >= QUEUE_MAX:
		return   # (more than a screenful at once: they're all in the history)
	_queue.append(card)
	if _card.is_empty():
		_next()
	set_process(true)


func current() -> Dictionary:
	return _card


func waiting() -> int:
	return _queue.size()


func _next() -> void:
	_card = _queue.pop_front() if not _queue.is_empty() else {}
	_t = 0.0
	if not _card.is_empty():
		shown += 1
	queue_redraw()


func _process(delta: float) -> void:
	if _card.is_empty():
		set_process(false)
		return
	_t += delta
	var hold := HOLD + (4.0 if _card.has("header") else 0.0)   # (Phase 16A: a chapter card stays longer: it's read)
	if _t > IN + hold + OUT:
		_next()
		if _card.is_empty():
			set_process(false)
	queue_redraw()


func _draw() -> void:
	draws += 1
	_regions.clear()
	if _card.is_empty():
		return
	var lines: Array = _card.get("lines", [])
	var rows := ceili(lines.size() / 2.0)
	# Phase 16A: a chapter card's text runs over several lines (an ending is a paragraph).
	var story_lines: Array = _wrap_lines(str(_card.get("reason", "")), W - 40, 12) if _card.has("header") else []
	var h := 84.0 + rows * 22.0 + (18.0 if str(_card.get("more", "")) != "" else 0.0) + maxf(story_lines.size() - 1, 0) * 16.0 + (6.0 if not story_lines.is_empty() else 0.0)
	var u := clampf(_t / IN, 0.0, 1.0)
	var ease_in := 1.0 - pow(1.0 - u, 3.0)
	var a := ease_in
	var hold := HOLD + (4.0 if _card.has("header") else 0.0)
	if _t > IN + hold:
		a = 1.0 - clampf((_t - IN - hold) / OUT, 0.0, 1.0)
	var r := Rect2(size.x * 0.5 - W * 0.5, 112.0 - 22.0 * (1.0 - ease_in), W, h)
	# Frame: dark, gold-edged, a brighter edge that settles as it arrives.
	_rect(r, Color(0.075, 0.058, 0.042, 0.93 * a))
	var glow := 1.0 - clampf((_t - IN) / 0.6, 0.0, 1.0)
	_outline(r, Color(GOLD.r, GOLD.g, GOLD.b, (0.55 + 0.45 * glow) * a), 1.5 + glow)
	_rect(Rect2(r.position + Vector2(0, 0), Vector2(W, 3)), Color(GOLD.r, GOLD.g, GOLD.b, 0.8 * a))
	# The icon in a ring.
	var ic := Rect2(r.position + Vector2(16, 18), Vector2(46, 46))
	_rect(ic, Color(0.16, 0.12, 0.07, a))
	_outline(ic, Color(GOLD.r, GOLD.g, GOLD.b, 0.7 * a), 1.5)
	_icon(str(_card.get("icon", "coin")), ic.grow(-7), Color(1, 1, 1, a))
	var x := r.position.x + 76
	var head := str(_card["header"]) if _card.has("header") else ("Reward  ·  " + str(_card.get("type", ""))).to_upper()   # (Phase 16A: a chapter card's own)
	_text(_font, Vector2(x, r.position.y + 26), head, 10, Color(GOLD.r, GOLD.g, GOLD.b, a))
	_text(_title, Vector2(x, r.position.y + 50), _fit(str(_card.get("title", "")), W - 92, 18, _title), 18, Color(TEXT.r, TEXT.g, TEXT.b, a))
	if story_lines.is_empty():
		_text(_font, Vector2(x, r.position.y + 68), _fit(str(_card.get("reason", "")), W - 92, 12), 12, Color(DIM.r, DIM.g, DIM.b, a))
	else:
		for i in story_lines.size():
			_text(_font, Vector2(r.position.x + 20, r.position.y + 84 + i * 16.0), str(story_lines[i]), 12, Color(TEXT.r, TEXT.g, TEXT.b, 0.9 * a))
	# What it gave, two to a row.
	for i in lines.size():
		var ln: Dictionary = lines[i]
		var lx := r.position.x + 20 + (i % 2) * (W - 40) * 0.5
		var ly := r.position.y + 82 + (i / 2) * 22.0 + (story_lines.size() * 16.0 + 6.0 if not story_lines.is_empty() else 0.0)
		_icon(str(ln["icon"]), Rect2(lx, ly, 18, 18), Color(1, 1, 1, a))
		_text(_font, Vector2(lx + 24, ly + 14), _fit(str(ln["text"]), (W - 40) * 0.5 - 30, 13), 13, Color(GREEN.r, GREEN.g, GREEN.b, a))
	if str(_card.get("more", "")) != "":
		_text(_font, Vector2(r.position.x, r.end.y - 10), str(_card["more"]), 11, Color(DIM.r, DIM.g, DIM.b, a), HORIZONTAL_ALIGNMENT_CENTER, W)
	_flush()


## Phase 16A: `text` in lines no wider than `width` (at most 6).
func _wrap_lines(text: String, width: float, fsize: int) -> Array:
	var out := []
	var line := ""
	for word in text.split(" ", false):
		var next := word if line == "" else line + " " + word
		if _font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > width and line != "":
			out.append(line)
			line = word
		else:
			line = next
	if line != "":
		out.append(line)
	if out.size() > 6:
		out = out.slice(0, 6)
		out[5] = _fit(str(out[5]) + " …", width, fsize)
	return out
