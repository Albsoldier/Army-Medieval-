## PE1 step 2 (PE1_STEP2_CHARACTER_CUSTOMIZATION_REPORT.md): the character screen.
## A 3D preview of your survivor (the same model, shader and helmets the game and
## the other players draw) beside the options of character_appearance.gd: armour
## style, headgear, clothing, armour accent, heraldry, hair, hair colour, beard,
## skin and backpack. Every change shows at once; Save keeps it, Cancel (or Esc)
## goes back unchanged, Default puts every option back.
##
## Keys: Up/Down choose an option, Left/Right change it, Enter saves, Esc cancels.
## Mouse and touch: the arrows beside each option, the buttons below; drag the
## preview to turn the survivor. Laid out side by side on wide screens and
## stacked (preview above) on narrow ones. Drawn like the other menus (hud_draw.gd).
## Cosmetic only: nothing here changes play.
extends "res://scripts/hud_draw.gd"

const Appearance = preload("res://scripts/character_appearance.gd")
const PlayerScript = preload("res://scripts/player.gd")

## Called once when the screen closes: (saved: bool, look: Dictionary).
var on_done := Callable()
var draft: Dictionary = {}
var focus := 0                # the option row with the keyboard focus (OPTIONS index), or a button below
var _start: Dictionary = {}
var _view: SubViewportContainer
var _sub: SubViewport
var _pivot: Node3D
var _body: Node3D
var _yaw := 0.35
var _drag := false
var _auto := true
var _preview_rect := Rect2()
var _rows: Array = []         # [Rect2] per option
var _k := 1.0                 # drawing scale: above 1 on upright phones, where the canvas is wide and very tall
const BUTTONS := ["cc_reset", "cc_cancel", "cc_save"]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	on_action = _on_action


## Opens the screen on `look`.
func open(look: Dictionary, done: Callable) -> void:
	_start = Appearance.clean(look)
	draft = _start.duplicate()
	on_done = done
	focus = 0
	_auto = true
	_yaw = PI - 0.35   # (facing the camera)
	_ensure_preview()
	_body.set_look(draft)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = true
	queue_redraw()


func close(saved: bool) -> void:
	visible = false
	var cb := on_done
	on_done = Callable()
	if cb.is_valid():
		cb.call(saved, draft if saved else _start)


# ---------- The preview ----------

func _ensure_preview() -> void:
	if _view != null:
		return
	_view = SubViewportContainer.new()
	_view.stretch = true
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE   # (dragging is read by this screen)
	add_child(_view)
	_sub = SubViewport.new()
	_sub.own_world_3d = true
	_sub.transparent_bg = true
	_sub.msaa_3d = Viewport.MSAA_2X
	_sub.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_view.add_child(_sub)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.62, 0.58, 0.52)
	env.environment.ambient_light_energy = 0.55
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_sub.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 28, 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.94, 0.84)
	_sub.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, 200, 0)
	fill.light_energy = 0.35
	fill.light_color = Color(0.7, 0.78, 1.0)
	_sub.add_child(fill)
	var cam := Camera3D.new()
	cam.fov = 30.0
	_sub.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.05, 4.6), Vector3(0, 0.95, 0))
	_pivot = Node3D.new()
	_sub.add_child(_pivot)
	var body = PlayerScript.new()
	body.remote = true   # (no input, no lights of its own: drawn as other players are)
	body.remote_point = Vector3.ZERO
	body.remote_anim = "idle"
	_pivot.add_child(body)
	_body = body


func _process(delta: float) -> void:
	if not visible or _body == null:
		return
	if _auto and not _drag:
		_yaw += delta * 0.35
	_pivot.rotation.y = _yaw
	_body.tick_visuals(delta)


# ---------- Drawing ----------

func _draw() -> void:
	draws += 1
	_regions.clear()
	# An upright phone gets a canvas far taller than wide: the screen is laid
	# out for a narrower one and drawn larger, so it fills the phone's width.
	_k = clampf(size.x / 560.0, 1.0, 2.4) if size.y > size.x * 1.3 else 1.0
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(_k, _k))
	var vp := size / _k
	var wide := vp.x >= 760.0 and vp.x > vp.y * 1.15
	var w := minf(vp.x - 24.0, 980.0)
	var h := minf(vp.y - 24.0, 640.0 if wide else 960.0)
	var r := Rect2(round((vp.x - w) * 0.5), round((vp.y - h) * 0.5), w, h)
	_draw_frame(r, 0.95)
	_text(_title, Vector2(r.position.x + 22, r.position.y + 40), "Your survivor", 22 if w > 420 else 18, GOLD)
	_text(_font, Vector2(r.position.x + 22, r.position.y + 60), _fit("How others see you. Only your look: nothing here changes how you fight or what you carry.", w - 44, 12), 12, DIM)
	var top := r.position.y + 72.0
	var bottom := r.end.y - 58.0
	var list_r: Rect2
	if wide:
		_preview_rect = Rect2(r.position.x + 16, top, w * 0.4, bottom - top)
		list_r = Rect2(_preview_rect.end.x + 14, top, r.end.x - _preview_rect.end.x - 30, bottom - top)
	else:
		var ph := clampf((bottom - top) * 0.36, 140.0, 300.0)
		_preview_rect = Rect2(r.position.x + 16, top, w - 32, ph)
		list_r = Rect2(r.position.x + 16, top + ph + 8, w - 32, bottom - top - ph - 8)
	_rect(_preview_rect, Color(0.04, 0.03, 0.02, 0.7))
	_outline(_preview_rect, LINE, 1.0)
	if _view != null:
		_view.position = (_preview_rect.position + Vector2(1, 1)) * _k
		_view.size = (_preview_rect.size - Vector2(2, 2)) * _k
	_text(_font, Vector2(_preview_rect.position.x + 8, _preview_rect.end.y - 8), "Drag to turn", 10, DIM)
	# The options.
	var n := Appearance.OPTIONS.size()
	var rh := clampf(list_r.size.y / n, 22.0, 40.0)
	var fs := 13 if rh >= 30.0 else 11
	_rows.clear()
	for i in n:
		var opt: Array = Appearance.OPTIONS[i]
		var row := Rect2(list_r.position.x, list_r.position.y + i * rh, list_r.size.x, rh - 3)
		_rows.append(row)
		if i == focus:
			_rect(row, Color(0.16, 0.11, 0.06, 0.95))
			_outline(row, Color(0.62, 0.48, 0.26), 1.0)
		var label := _label_of(str(opt[0]))
		var lw := minf(row.size.x * 0.38, 150.0)
		_text(_font, Vector2(row.position.x + 10, row.position.y + row.size.y * 0.5 + fs * 0.38), _fit(label, lw - 10, fs), fs, DIM)
		var bw := minf(row.size.y + 6, 36.0)
		var vx := row.position.x + lw
		var vw := row.size.x - lw - 2 * bw - 12
		_button(Rect2(vx, row.position.y + 2, bw, row.size.y - 4), "<", "cc_prev:%s" % opt[0], true, "Previous", fs)
		var value_name := str((opt[2] as Dictionary).get(draft.get(opt[0]), str(draft.get(opt[0]))))
		var note := _note(str(opt[0]))
		if note != "":
			value_name += "  ·  " + note
		_text(_title, Vector2(vx + bw + 6, row.position.y + row.size.y * 0.5 + fs * 0.4), _fit(value_name, vw, fs, _title), fs, TEXT, HORIZONTAL_ALIGNMENT_CENTER, vw)
		_button(Rect2(row.end.x - bw - 4, row.position.y + 2, bw, row.size.y - 4), ">", "cc_next:%s" % opt[0], true, "Next", fs)
		_regions.append([Rect2(row.position, Vector2(lw, row.size.y)), "do", "cc_focus:%d" % i, label])
	# Default, Cancel, Save.
	var bw2 := minf((w - 60.0) / 3.0, 180.0)
	var bx := r.position.x + (w - (bw2 * 3 + 24)) * 0.5
	var labels := ["Default", "Cancel", "Save"]
	for k in 3:
		var br := Rect2(bx + k * (bw2 + 12), r.end.y - 48, bw2, 34)
		_button(br, labels[k], BUTTONS[k], true, ["Every option back to the default", "Back, unchanged (Esc)", "Keep this look (Enter)"][k], 14)
		if focus == n + k:
			_outline(br.grow(3), GOLD, 2.0)
	_flush()


static func _label_of(key: String) -> String:
	return {"armour": "Armour", "headgear": "Headgear", "clothing": "Clothing", "accent": "Armour accent",
		"heraldry": "Heraldry", "hair": "Hair", "hair_colour": "Hair colour", "beard": "Beard",
		"skin": "Skin", "backpack": "Pack"}.get(key, key)


## A short note where an option depends on another.
func _note(key: String) -> String:
	if key == "heraldry" and draft.get("heraldry") != "none" and draft.get("armour") == "tunic":
		return "shown over armour"
	if key == "accent" and draft.get("armour") == "tunic" and not str(draft.get("headgear")).ends_with("helm"):
		return "shown on armour and helmets"
	if key == "hair" and draft.get("headgear") != "none":
		return "shown bare-headed" if draft.get("headgear") == "hood" or draft.get("headgear") == "closed_helm" else ""
	return ""


# ---------- Changing ----------

func _on_action(a: String) -> void:
	if a.begins_with("cc_prev:") or a.begins_with("cc_next:"):
		_step(a.substr(8), -1 if a.begins_with("cc_prev:") else 1)
	elif a.begins_with("cc_focus:"):
		focus = int(a.substr(9))
	elif a == "cc_reset":
		draft = Appearance.clean({})
		_body.set_look(draft)
	elif a == "cc_cancel":
		close(false)
		return
	elif a == "cc_save":
		close(true)
		return
	queue_redraw()


func _step(key: String, by: int) -> void:
	for i in Appearance.OPTIONS.size():
		var opt: Array = Appearance.OPTIONS[i]
		if opt[0] != key:
			continue
		var values: Array = opt[1]
		var at := values.find(draft.get(key))
		draft[key] = values[wrapi(at + by, 0, values.size())]
		focus = i
		# (the old keys follow the new: clean() derives hood and outfit)
		draft.erase("hood")
		draft.erase("outfit")
		draft = Appearance.clean(draft)
		_body.set_look(draft)
		return


## Keys while open; true if used (every key is: none reach the game).
func handle_key(ev: InputEventKey) -> bool:
	if not ev.pressed:
		return true
	var n := Appearance.OPTIONS.size()
	match ev.keycode:
		KEY_ESCAPE:
			close(false)
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if focus >= n:
				_on_action(BUTTONS[focus - n])
			else:
				close(true)
			return true
		KEY_UP, KEY_W:
			focus = wrapi(focus - 1, 0, n + 3)
		KEY_DOWN, KEY_S, KEY_TAB:
			focus = wrapi(focus + 1, 0, n + 3)
		KEY_LEFT, KEY_A:
			if focus < n:
				_step(str(Appearance.OPTIONS[focus][0]), -1)
			else:
				focus = n + wrapi(focus - n - 1, 0, 3)
		KEY_RIGHT, KEY_D:
			if focus < n:
				_step(str(Appearance.OPTIONS[focus][0]), 1)
			else:
				focus = n + wrapi(focus - n + 1, 0, 3)
	queue_redraw()
	return true


func _gui_input(raw: InputEvent) -> void:
	# (the layout is drawn at _k: events are read in its units)
	var event := raw.xformed_by(Transform2D().scaled(Vector2(1.0 / _k, 1.0 / _k))) if _k != 1.0 else raw
	var mb := event as InputEventMouseButton
	var mm := event as InputEventMouseMotion
	var st := event as InputEventScreenDrag
	if mb and mb.button_index == MOUSE_BUTTON_LEFT and _preview_rect.has_point(mb.position):
		_drag = mb.pressed
		_auto = false
		accept_event()
		return
	if mb and not mb.pressed:
		_drag = false
	if mm and _drag:
		_yaw += mm.relative.x * 0.012
		accept_event()
		return
	if st and _preview_rect.has_point(st.position):
		_yaw += st.relative.x * 0.012
		_auto = false
		accept_event()
		return
	super._gui_input(event)
