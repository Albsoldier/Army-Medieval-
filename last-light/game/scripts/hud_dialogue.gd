## Phase 16C (GRAPHICS_PHASE_16C_NPC_DIALOGUE.md): the conversation panel.
## Along the bottom of the screen in the HUD's dark leather and gold: the
## speaker's live portrait (a small camera on the NPC in the world: no camera
## move for the game, no copy of the model), their name and role, what they
## say (written out quickly; a click, E, Space or Enter shows it all), and your
## answers, numbered, with what an answer will do beside it.
## Keys: 1-9 answer, E / Space / Enter go on (or take the only answer), Esc
## ends it. Mouse and touch: click or tap an answer, tap the text to show it
## all, the × to end. It draws in passes (hud_draw.gd) and only when it changes
## or while text is being written out.
extends "res://scripts/hud_draw.gd"

const REVEAL_CPS := 90.0    # characters a second as it's written out
const MAX_W := 860.0

var speaker := ""
var role := ""
var text := ""
var answers: Array = []     # [{text, note, enabled}]
var portrait: Texture2D = null
var shown_chars := 0.0
var lines_shown := 0        # (for the tests)


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)


## Shows a line: who says it, what, and your answers.
func show_line(p_speaker: String, p_role: String, p_text: String, p_answers: Array) -> void:
	speaker = p_speaker
	role = p_role
	text = p_text
	answers = p_answers
	shown_chars = 0.0
	lines_shown += 1
	set_process(true)
	queue_redraw()


func revealing() -> bool:
	return shown_chars < float(text.length())


func reveal_all() -> void:
	shown_chars = float(text.length())
	queue_redraw()


func _process(delta: float) -> void:
	if revealing():
		shown_chars = minf(shown_chars + REVEAL_CPS * delta, float(text.length()))
		queue_redraw()
	elif portrait == null:
		set_process(false)
	else:
		queue_redraw()   # (the portrait is live: about the camera's own rate)


## A key: true if it was used.
func handle_key(k: InputEventKey) -> bool:
	if not k.pressed or k.echo:
		return false
	if k.keycode == KEY_ESCAPE:
		on_action.call("end")
		return true
	if k.physical_keycode >= KEY_1 and k.physical_keycode <= KEY_9:
		var i: int = k.physical_keycode - KEY_1
		if revealing():
			reveal_all()
		elif i < answers.size() and answers[i].get("enabled", true):
			on_action.call("choose:%d" % i)
		return true
	if k.physical_keycode in [KEY_E, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
		if revealing():
			reveal_all()
		elif answers.size() == 1 and answers[0].get("enabled", true):
			on_action.call("choose:0")
		return true
	return false


func _panel() -> Rect2:
	var w := minf(MAX_W, size.x - 24.0)
	var compact := w < 620.0
	var pw := 0.0 if compact else 132.0
	var text_w := w - pw - 44.0
	var lines := maxi(2, ceili(_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x / maxf(text_w, 100.0)) + 1)
	var h := 64.0 + lines * 20.0 + answers.size() * 32.0 + 14.0
	h = maxf(h, 150.0 if not compact else 0.0)
	h = minf(h, size.y - 24.0)
	return Rect2((size.x - w) * 0.5, size.y - h - 12.0, w, h)


func _draw() -> void:
	draws += 1
	_regions.clear()
	if text == "" and answers.is_empty():
		return
	var r := _panel()
	_regions.append([r, "tip", "", ""])   # (the panel takes the pointer)
	_draw_frame(r, 0.94)
	var compact := r.size.x < 620.0
	var x := r.position.x + 18.0
	if not compact:
		# The portrait in an iron-edged frame.
		var pr := Rect2(r.position + Vector2(16, 16), Vector2(116, 132))
		_rect(pr, Color(0.03, 0.025, 0.02))
		if portrait != null:
			_flush()
			draw_texture_rect(portrait, pr.grow(-2), false)
		_outline(pr, Color(0.62, 0.48, 0.26), 2.0)
		x = pr.end.x + 16.0
	var w := r.end.x - x - 18.0
	# The ×: end the conversation.
	var close := Rect2(r.end.x - 32, r.position.y + 10, 22, 22)
	_regions.append([close, "do", "end", "End the conversation (Esc)"])
	_text(_font, Vector2(close.position.x, close.position.y + 16), "×", 18, DIM, HORIZONTAL_ALIGNMENT_CENTER, close.size.x)
	_text(_title, Vector2(x, r.position.y + 32), speaker, 18, GOLD)
	if role != "":
		var sw := _title.get_string_size(speaker, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		_text(_font, Vector2(x + sw + 10, r.position.y + 31), role, 11, DIM)
	_rect(Rect2(x, r.position.y + 40, w - 24, 1), LINE)
	var shown := text.left(int(shown_chars))
	_para(Vector2(x, r.position.y + 44), shown, w, 15, TEXT)
	var lines := maxi(1, ceili(_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x / maxf(w, 100.0)) + 1)
	var text_r := Rect2(x, r.position.y + 44, w, lines * 20.0)
	_regions.append([text_r, "do", "reveal", ""])
	var y := text_r.end.y + 8.0
	if revealing():
		_text(_font, Vector2(x, r.end.y - 12), "Click, tap or press E to show it all", 10, Color(DIM, 0.8))
	else:
		for i in answers.size():
			var a: Dictionary = answers[i]
			var on: bool = a.get("enabled", true)
			var row := Rect2(x - 6, y, w + 6, 30)
			var ri := _regions.size()
			_regions.append([row, "do" if on else "none", "choose:%d" % i, str(a.get("note", ""))])
			if ri == _hover and on:
				_rect(row, Color(1, 0.85, 0.5, 0.1))
			_key(Rect2(x, y + 6, 18, 18), str(i + 1))
			var t := str(a["text"])
			_text(_font, Vector2(x + 28, y + 20), _fit(t, w - 40 - (180.0 if str(a.get("note", "")) != "" else 0.0), 14), 14, TEXT if on else DIM)
			if str(a.get("note", "")) != "":
				_text(_font, Vector2(x, y + 20), str(a["note"]), 11, GOLD if on else DIM, HORIZONTAL_ALIGNMENT_RIGHT, w - 4)
			y += 32.0
	_flush()


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		var i := _region_at(mb.position)
		accept_event()
		if i < 0:
			return
		var act := str(_regions[i][2])
		if act == "reveal" or (revealing() and act.begins_with("choose")):
			reveal_all()
		elif _regions[i][1] == "do" and on_action.is_valid():
			on_action.call(act)
		return
	var st := event as InputEventScreenTouch
	if st and st.pressed:
		var j := _region_at(st.position)
		accept_event()
		if j >= 0:
			var act2 := str(_regions[j][2])
			if act2 == "reveal" or (revealing() and act2.begins_with("choose")):
				reveal_all()
			elif _regions[j][1] == "do" and on_action.is_valid():
				on_action.call(act2)
		return
	super(event)
