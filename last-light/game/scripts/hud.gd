## On-screen interface: survival bars, inventory, hints, messages and dialogs.
## Everything is built in code so the project has no hand-edited scene files.
extends CanvasLayer

const HELP_TEXT := """[ Controls ]
WASD / arrows   move
E (hold)          chop, mine, pick, use, read
Click              attack     Space  jump
1 – 5              hands, spear, axe, pickaxe, sword
                      (press again to put away)
I / Tab            inventory and crafting
F                    eat         Q   healing salve
Shift              sprint (uses stamina)
C                    campfire   R   torch
M                    island map
N / G              leave a note / a stash
Mouse wheel     zoom       V   first person
B                    build (1–0, –, = to choose, Tab: more)
X                    take down a building
T                    army: follow me / guard here
Right mouse (hold)  block blows from in front
Alt (hold)  free cursor: drag round soldiers
Middle click  send selected soldiers
Y  whole army    Z  formation
Esc                 pause: save, account, sound
H                    show / hide this help

Build a workbench, forge and smokehouse
for tools, iron gear and smoked meat.
A dock (in build mode, –) builds boats.
Build mode, Tab: towers, traps, oil gates,
fields and cottages for settlers.

Wolves fear fire. Explore to find ruins,
wrecks, caves, shrines and a lighthouse."""
const Minimap = preload("res://scripts/minimap.gd")
const PerfOverlay = preload("res://scripts/perf_overlay.gd")
## Phase 8A (GRAPHICS_PHASE_8A_HUD_STATUS_INTERFACE.md): the medieval status
## panel (hud_status.gd), the damage vignette and the hotbar's iron frames.
## Developers: ?hud=0 (or --hud=0) is the HUD before, for comparing.
const StatusPanel = preload("res://scripts/hud_status.gd")
static var classic := false
## Phase 8B (GRAPHICS_PHASE_8B_INVENTORY_EQUIPMENT_INTERFACE.md): the
## inventory and equipment screen (hud_inventory.gd). Developers:
## ?inventoryUI=0 (or --inventoryUI=0) is the inventory before.
const InventoryView = preload("res://scripts/hud_inventory.gd")
static var inventory_classic := false
## Phase 8C (GRAPHICS_PHASE_8C_CHARACTER_PROGRESSION_INTERFACE.md): the
## character screen (hud_character.gd, K). Developers: ?characterUI=0 (or
## --characterUI=0) is the game before, which had no character screen.
const CharacterView = preload("res://scripts/hud_character.gd")
static var character_classic := false
## The other screens (stations, barracks, village: show_panel()) in the same
## style, and the chest, saddlebags and vault as one storage screen with drag
## and drop (hud_panel.gd, hud_storage.gd). ?inventoryUI=0 brings back the old.
const PanelView = preload("res://scripts/hud_panel.gd")
const StorageView = preload("res://scripts/hud_storage.gd")
## Phase 8D (GRAPHICS_PHASE_8D_BUILDING_ARMY_MANAGEMENT_UI.md): the build
## palette (hud_build.gd), the card for the building you stand at
## (hud_building.gd), the barracks screen (hud_army.gd) and the selected
## soldiers' panel (hud_soldiers.gd). Developers: ?managementUI=0 (or
## --managementUI=0) is the game before: the build bar and building hints
## as text, the barracks as a list, no selection panel.
const BuildPalette = preload("res://scripts/hud_build.gd")
const BuildingCard = preload("res://scripts/hud_building.gd")
const ArmyView = preload("res://scripts/hud_army.gd")
const SoldierPanel = preload("res://scripts/hud_soldiers.gd")
static var management_classic := false
## Phase 8E (GRAPHICS_PHASE_8E_MENUS_SETTINGS.md): the title screen, pause
## menu, settings and save screen (hud_menus.gd). Developers: ?menusUI=0 (or
## --menusUI=0) is the game before: those as plain dialogs.
const MenuView = preload("res://scripts/hud_menus.gd")
static var menus_classic := false
## Phase 8F (GRAPHICS_PHASE_8F_GAMEPLAY_FEEDBACK_POLISH.md): hit markers,
## rising numbers and gains, the edge mark toward what bit you, the prompt
## above what you can use, and notification cards (hud_feedback.gd).
## Developers: ?feedbackUI=0 (or --feedbackUI=0) is the feedback before.
const FeedbackLayer = preload("res://scripts/hud_feedback.gd")
const RewardLayer = preload("res://scripts/hud_reward.gd")   # Phase 12E: reward cards
static var feedback_classic := false


## The status card: health and stamina as big bars, then the survival needs
## (hunger, warmth, sanity) as round gauges, and a backpack that opens the inventory.
class StatusCard extends Control:
	const GOLD := Color(0.93, 0.8, 0.55)
	const NEEDS := ["Hunger", "Warmth", "Sanity"]
	## health, stamina, hunger, warmth, sanity (0–100 each)
	var values := [100.0, 100.0, 100.0, 100.0, 100.0]
	var max_values := [100.0, 100.0]
	var on_backpack := Callable()
	var _bar_bg: StyleBoxFlat
	var _bar_fill: StyleBoxFlat
	var _tips: Array = []

	func _init() -> void:
		_bar_bg = StyleBoxFlat.new()
		_bar_bg.bg_color = Color(0.05, 0.04, 0.03, 0.9)
		_bar_bg.set_corner_radius_all(4)
		_bar_fill = StyleBoxFlat.new()
		_bar_fill.set_corner_radius_all(4)
		# Invisible hover areas for the round gauges (tooltips), and the backpack button.
		for i in 4:
			var spot: Control = Button.new() if i == 3 else Control.new()
			spot.position = Vector2(i * 46, 116)
			spot.size = Vector2(38, 38)
			spot.mouse_filter = Control.MOUSE_FILTER_STOP if i == 3 else Control.MOUSE_FILTER_PASS
			if spot is Button:
				var b := spot as Button
				b.flat = true
				b.focus_mode = Control.FOCUS_NONE
				b.tooltip_text = "Inventory (I)"
				b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
				b.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
				b.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
				b.pressed.connect(_backpack_pressed)
			add_child(spot)
			_tips.append(spot)

	func _backpack_pressed() -> void:
		if on_backpack.is_valid():
			on_backpack.call()

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var w := size.x
		_big_bar(font, 0.0, "HEALTH", values[0], max_values[0], Color("b8322a"))
		_big_bar(font, 50.0, "STAMINA", values[1], max_values[1], Color("d9a53a"))
		var status := (float(values[2]) + float(values[3]) + float(values[4])) / 3.0
		draw_string(font, Vector2(0, 106), "SURVIVAL STATUS", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.75, 0.72, 0.66))
		draw_string(font, Vector2(0, 106), "%d%%" % int(round(status)), HORIZONTAL_ALIGNMENT_RIGHT, w, 10, Color(0.75, 0.72, 0.66))
		for i in 4:
			var c := Vector2(19 + i * 46, 135)
			var v := 1.0 if i == 3 else clampf(float(values[2 + i]) / 100.0, 0.0, 1.0)
			_gauge(c, v, i)
			if i < 3:
				(_tips[i] as Control).tooltip_text = "%s %d%%" % [NEEDS[i], int(round(v * 100.0))]

	func _big_bar(font: Font, y: float, title: String, value: float, top: float, color: Color) -> void:
		var w := size.x
		draw_string(font, Vector2(0, y + 14), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, GOLD)
		draw_string(font, Vector2(0, y + 14), "%d / %d" % [int(ceil(value)), int(top)], HORIZONTAL_ALIGNMENT_RIGHT, w, 13, Color(0.96, 0.94, 0.9))
		var r := Rect2(0, y + 24, w, 14)
		draw_style_box(_bar_bg, r)
		var v := clampf(value / maxf(top, 1.0), 0.0, 1.0)
		if v > 0.0:
			var fill := color
			if v < 0.25:
				fill = color.lerp(Color.WHITE, 0.25 + 0.25 * sin(Time.get_ticks_msec() / 120.0))
			_bar_fill.bg_color = fill
			draw_style_box(_bar_fill, Rect2(r.position, Vector2(maxf(r.size.x * v, 8.0), r.size.y)))

	## A round gauge: a dark coin with an icon, ringed by how full the need is.
	func _gauge(c: Vector2, v: float, kind: int) -> void:
		draw_circle(c, 18.0, Color(0.16, 0.13, 0.1))
		draw_arc(c, 18.0, 0.0, TAU, 40, Color(0.55, 0.45, 0.3, 0.6), 1.2, true)
		if kind < 3:
			var ring := Color(0.85, 0.7, 0.4)
			if v < 0.25:
				ring = Color(0.9, 0.2, 0.15).lerp(Color.WHITE, 0.3 + 0.3 * sin(Time.get_ticks_msec() / 120.0))
			if v > 0.0:
				draw_arc(c, 18.5, -PI / 2.0, -PI / 2.0 + TAU * v, 40, ring, 2.6, true)
		match kind:
			0:  # hunger: a drumstick
				draw_line(c + Vector2(1, 1), c + Vector2(8, 8), Color(0.94, 0.9, 0.82), 3.0)
				draw_circle(c + Vector2(9, 7), 2.2, Color(0.94, 0.9, 0.82))
				draw_circle(c + Vector2(7, 9), 2.2, Color(0.94, 0.9, 0.82))
				draw_circle(c + Vector2(-3, -3), 7.5, Color("9a4b2a"))
				draw_circle(c + Vector2(-5, -5), 3.0, Color("c06a3e"))
			1:  # warmth: a thermometer
				draw_rect(Rect2(c + Vector2(-2.5, -11), Vector2(5, 15)), Color(0.9, 0.9, 0.92))
				var level := 13.0 * v
				draw_rect(Rect2(c + Vector2(-1.2, 3 - level), Vector2(2.4, level)), Color("d9342b"))
				draw_circle(c + Vector2(0, 6), 4.5, Color("d9342b"))
				draw_circle(c + Vector2(0, 6), 4.5, Color(0.9, 0.9, 0.92), false, 1.0)
			2:  # sanity: a crescent moon
				draw_circle(c, 9.0, Color(0.96, 0.9, 0.65))
				draw_circle(c + Vector2(4.5, -3.5), 8.0, Color(0.16, 0.13, 0.1))
			3:  # inventory: a backpack
				draw_rect(Rect2(c + Vector2(-8, -6), Vector2(16, 15)), Color("c2453a"))
				draw_rect(Rect2(c + Vector2(-8, -6), Vector2(16, 5)), Color("a3362d"))
				draw_rect(Rect2(c + Vector2(-5, 2), Vector2(10, 5)), Color("d65a4e"))
				draw_arc(c + Vector2(0, -6), 4.0, PI, TAU, 10, Color("7a2a22"), 2.0)


var _root: Control
var _bars: StatusCard
var _status: Control   # Phase 8A: the new status panel (null with ?hud=0)
var _status_box: VBoxContainer
var _vignette: TextureRect
var _vignette_alpha := 0.0
var _vignette_low := false
var _island_name := ""
var _island_label: Label
var _day_label: Label
var _inv_label: Label
var _conn_label: Label
var _hint_label: Label
var _toasts: VBoxContainer
var _help: PanelContainer
var minimap: Minimap
var _map_center: CenterContainer
var _big_map: Minimap
var _hurt_overlay: ColorRect
var _dim: ColorRect
var _dialog_center: CenterContainer
var _dialog_title: Label
var _dialog_body: Label
var _dialog_input: LineEdit
var _dialog_buttons: HBoxContainer
var _on_choice := Callable()
var _dismissable := true
var _hotbar: HBoxContainer
var _crosshair: Control
var _banner: Label
var _hotbar_buttons: Array = []
var _on_hotbar := Callable()
var _inv_center: CenterContainer
var _inv_columns: HBoxContainer
var _inv_footer: Label
var _inv_title: Label
var _select_box: Panel
var _on_inv_action := Callable()
var _inv_view_center: CenterContainer   # Phase 8B
var _inv_view: Control
var _char_center: Control   # Phase 8C (12A: a full-screen holder; the screen is centred and scaled by _fit_character)
var _char_view: Control
var _panel_center: CenterContainer
var _panel_view: Control
var _store_center: CenterContainer
var _store_view: Control
var _build_view: Control   # Phase 8D
var _card_view: Control
var _sel_view: Control
var _army_center: CenterContainer
var _army_view: Control
var _hotbar_wanted := true
var _menu_view: Control   # Phase 8E
var _feedback: Control   # Phase 8F (null with ?feedbackUI=0)
var _rewards_layer: Control   # Phase 12E: reward cards (made at the first one)
var feedback_audio: Node   # main.gd's audio, for the warning click
var _warn_click_at := -10.0
var _low_noted_at := -100.0


func _ready() -> void:
	var hud_arg := PerfOverlay.url_value("hud")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hud="):
			hud_arg = arg.trim_prefix("--hud=")
	classic = hud_arg == "0"
	var inv_arg := PerfOverlay.url_value("inventoryUI")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--inventoryUI="):
			inv_arg = arg.trim_prefix("--inventoryUI=")
	inventory_classic = inv_arg == "0"
	var char_arg := PerfOverlay.url_value("characterUI")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--characterUI="):
			char_arg = arg.trim_prefix("--characterUI=")
	character_classic = char_arg == "0"
	var man_arg := PerfOverlay.url_value("managementUI")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--managementUI="):
			man_arg = arg.trim_prefix("--managementUI=")
	management_classic = man_arg == "0"
	var menus_arg := PerfOverlay.url_value("menusUI")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--menusUI="):
			menus_arg = arg.trim_prefix("--menusUI=")
	menus_classic = menus_arg == "0"
	var fb_arg := PerfOverlay.url_value("feedbackUI")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--feedbackUI="):
			fb_arg = arg.trim_prefix("--feedbackUI=")
	feedback_classic = fb_arg == "0"
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_hurt_overlay = ColorRect.new()
	_hurt_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt_overlay.color = Color(0.7, 0.0, 0.0, 0.0)
	_hurt_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hurt_overlay)
	if not classic:
		_build_vignette()

	if classic:
		_build_status_panel()
	else:
		_build_medieval_status()
	_build_hint_and_toasts()
	if not feedback_classic:
		_feedback = FeedbackLayer.new()
		_feedback.set_anchors_preset(Control.PRESET_FULL_RECT)
		_root.add_child(_feedback)
	_build_help()
	_build_maps()
	_build_hotbar()
	_build_crosshair()
	_banner = _label(20, Color(1.0, 0.82, 0.45))
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_left = -360
	_banner.offset_right = 360
	_banner.offset_top = 16
	_banner.add_theme_color_override("font_outline_color", Color(0.25, 0.04, 0.02))
	_banner.add_theme_constant_override("outline_size", 6)
	_banner.visible = false
	_root.add_child(_banner)
	_build_inventory()
	_build_dialog()


func _build_status_panel() -> void:
	var panel := PanelContainer.new()
	var card := StyleBoxFlat.new()
	card.bg_color = Color(0.085, 0.075, 0.065, 0.93)
	card.border_color = Color(0.62, 0.48, 0.28, 0.75)
	card.set_border_width_all(1)
	card.set_corner_radius_all(10)
	card.set_content_margin_all(14)
	card.shadow_color = Color(0, 0, 0, 0.35)
	card.shadow_size = 6
	panel.add_theme_stylebox_override("panel", card)
	panel.position = Vector2(12, 12)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	_island_label = _label(13, Color(0.93, 0.8, 0.55))
	box.add_child(_island_label)
	_day_label = _label(12, Color(0.78, 0.76, 0.72))
	box.add_child(_day_label)

	_bars = StatusCard.new()
	_bars.custom_minimum_size = Vector2(320, 158)
	_bars.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(_bars)

	_inv_label = _label(12, Color(0.9, 0.87, 0.8))
	_inv_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inv_label.custom_minimum_size = Vector2(320, 0)
	box.add_child(_inv_label)
	_conn_label = _label(11, Color(0.6, 0.64, 0.68))
	box.add_child(_conn_label)


func _build_hint_and_toasts() -> void:
	_hint_label = _label(16, Color(1, 1, 1))
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.anchor_left = 0.0
	_hint_label.anchor_right = 1.0
	_hint_label.anchor_top = 1.0
	_hint_label.anchor_bottom = 1.0
	_hint_label.offset_top = -112
	_hint_label.offset_bottom = -84
	_hint_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hint_label.add_theme_constant_override("outline_size", 5)
	_root.add_child(_hint_label)

	_toasts = VBoxContainer.new()
	_toasts.alignment = BoxContainer.ALIGNMENT_END
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toasts.anchor_top = 1.0
	_toasts.anchor_bottom = 1.0
	_toasts.offset_left = 14
	_toasts.offset_right = 640
	_toasts.offset_top = -360
	_toasts.offset_bottom = -140
	if not classic:
		_toasts.offset_top = -320   # Phase 8A: clear of the status panel at every size
	_root.add_child(_toasts)


func _build_help() -> void:
	_help = PanelContainer.new()
	_help.add_theme_stylebox_override("panel", _panel_style())
	_help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help.anchor_left = 1.0
	_help.anchor_right = 1.0
	_help.offset_left = -300
	_help.offset_right = -12
	_help.offset_top = 214
	_root.add_child(_help)
	var text := _label(13, Color(0.92, 0.9, 0.85))
	text.text = HELP_TEXT
	_help.add_child(text)
	if not classic:
		# Phase 8A: the controls fit on screen at every size (before, the list
		# ran past the bottom of the screen and its widest line was cut off),
		# in the same leather and iron as the status panel.
		var sb := _panel_style()
		sb.bg_color = Color(0.085, 0.068, 0.05, 0.78)
		sb.border_color = Color(0.48, 0.36, 0.2, 0.9)
		sb.set_border_width_all(2)
		sb.set_content_margin_all(10)
		_help.add_theme_stylebox_override("panel", sb)
		text.add_theme_font_size_override("font_size", 11)
		text.add_theme_constant_override("line_spacing", -1)
		_help.offset_left = -318
		_help.offset_top = 210


func _build_dialog() -> void:
	_dim = ColorRect.new()
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0, 0, 0, 0.55)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.visible = false
	_root.add_child(_dim)

	_dialog_center = CenterContainer.new()
	_dialog_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialog_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialog_center.visible = false
	_root.add_child(_dialog_center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	panel.custom_minimum_size = Vector2(460, 0)
	_dialog_center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	_dialog_title = _label(22, Color(1.0, 0.85, 0.6))
	box.add_child(_dialog_title)
	_dialog_body = _label(15, Color(0.92, 0.9, 0.85))
	_dialog_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialog_body.custom_minimum_size = Vector2(436, 0)
	box.add_child(_dialog_body)
	_dialog_input = LineEdit.new()
	_dialog_input.text_submitted.connect(_on_input_submitted)
	box.add_child(_dialog_input)
	_dialog_buttons = HBoxContainer.new()
	_dialog_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_dialog_buttons.add_theme_constant_override("separation", 10)
	box.add_child(_dialog_buttons)


func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.06, 0.05, 0.82)
	sb.border_color = Color(0.85, 0.6, 0.3, 0.45)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(12)
	return sb


# ---------- Public API used by main.gd ----------

## What the backpack on the status card opens.
func set_backpack_action(action: Callable) -> void:
	if _status:
		_status.on_backpack = action
	else:
		_bars.on_backpack = action


func set_island(island_name: String, subtitle: String) -> void:
	_island_label.text = "%s  ·  %s" % [island_name, subtitle]
	_island_name = island_name


func set_connection(text: String) -> void:
	_conn_label.text = text


func set_hint(text: String) -> void:
	_hint_label.text = text


func toggle_help() -> void:
	_help.visible = not _help.visible


## stats: [health, stamina, hunger, warmth, sanity]; maxima: [max health, max stamina].
func update_stats(stats: Array, day: int, time_label: String, inventory_text: String, maxima: Array = [100.0, 100.0], detail: Dictionary = {}) -> void:
	if _status:
		# Phase 8A: the new panel redraws only when something changed.
		_status.set_header(_island_name, "Day %d  ·  %s" % [day, time_label])
		_status.update(stats, maxima, detail)
		_set_low_health(float(stats[0]) > 0.0 and float(stats[0]) / maxf(float(maxima[0]), 1.0) < 0.25)
		return
	_bars.values = stats
	_bars.max_values = maxima
	_day_label.text = "Day %d  ·  %s" % [day, time_label]
	_inv_label.text = inventory_text


## Phase 12E: a reward card ({key, title, type, icon, lines, reason, more?}),
## at the top of the screen, one at a time, never repeated. With the old
## interface (?hud=0) a plain notice says the same.
func reward_card(card: Dictionary) -> void:
	if classic:
		var parts := PackedStringArray()
		for ln in card.get("lines", []):
			parts.append(str(ln["text"]))
		toast("%s: %s (%s)." % [card.get("title", "Reward"), ", ".join(parts), card.get("reason", "")])
		return
	if _rewards_layer == null:
		_rewards_layer = RewardLayer.new()
		_rewards_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
		_root.add_child(_rewards_layer)
		if _feedback:
			_root.move_child(_rewards_layer, _feedback.get_index() + 1)
	_rewards_layer.add(card)


func toast(text: String) -> void:
	if _store_view and _store_center.visible:
		_store_view.set_message(text)   # the storage screen says it in its footer too
	if _inv_view and _inv_view_center.visible:
		_inv_view.set_message(text)   # Phase 8B: the screen covers the toasts; it says it in its footer too
	if _feedback:
		notify(text, note_kind(text))   # Phase 8F: a notification card
		return
	var l := _label(14, Color(1, 1, 1))
	l.text = text
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 4)
	_toasts.add_child(l)
	while _toasts.get_child_count() > 6:
		var oldest := _toasts.get_child(0)
		_toasts.remove_child(oldest)
		oldest.queue_free()
	var tween := l.create_tween()
	tween.tween_interval(4.0)
	tween.tween_property(l, "modulate:a", 0.0, 1.0)
	tween.tween_callback(l.queue_free)


func flash() -> void:
	if _vignette:
		# Phase 8A: a red glow at the screen's edges, not a full red screen; a
		# hit while it still glows adds only a little, so many hits don't strobe.
		_vignette_alpha = minf(maxf(_vignette_alpha, 0.0) + 0.42, 0.6)
		set_process(true)
		return
	_hurt_overlay.color.a = 0.35
	var tween := _hurt_overlay.create_tween()
	tween.tween_property(_hurt_overlay, "color:a", 0.0, 0.4)


func is_modal() -> bool:
	return _dialog_center.visible or _map_center.visible or is_inventory_open() or is_character_open() or is_menu_open() or is_talk_open() \
		or is_creator_open()


# ---------- PE1 step 2: the character screen (character_creator.gd) ----------

const CreatorView = preload("res://scripts/character_creator.gd")
var _creator: Control = null


## Opens the character screen on `look`; done(saved, look) when it closes.
func open_creator(look: Dictionary, done: Callable) -> void:
	if _creator == null:
		_creator = CreatorView.new()
		_creator.visible = false
		_root.add_child(_creator)
	_hide_screens()
	hide_menu()
	_creator.open(look, done)


func is_creator_open() -> bool:
	return _creator != null and _creator.visible


func creator() -> Control:
	return _creator


# ---------- Phase 16C: conversations ----------

const TalkView = preload("res://scripts/hud_dialogue.gd")
var _talk_view: Control = null


## Shows a line of a conversation (hud_dialogue.gd); `on_action` gets
## "choose:<i>" and "end". While it's open the game waits, as for any panel.
func talk(speaker: String, role: String, text: String, answers: Array, portrait: Texture2D, on_action: Callable) -> void:
	if _talk_view == null:
		_talk_view = TalkView.new()
		_talk_view.set_anchors_preset(Control.PRESET_FULL_RECT)
		_root.add_child(_talk_view)
	_talk_view.on_action = on_action
	_talk_view.portrait = portrait
	_talk_view.visible = true
	_talk_view.show_line(speaker, role, text, answers)


func close_talk() -> void:
	if _talk_view != null:
		_talk_view.visible = false
		_talk_view.portrait = null
		_talk_view.set_process(false)


func is_talk_open() -> bool:
	return _talk_view != null and _talk_view.visible


# ---------- Phase 8E: menus ----------

## Shows a menu screen ("title", "pause", "settings", "saves", "confirm")
## from main.gd's model; its buttons call `on_action`. While it is open the
## game is paused (is_modal()) and its keys never reach the game.
func show_menu(screen: String, model: Dictionary, on_action: Callable, keep_focus := false) -> void:
	if _menu_view == null:
		_menu_view = MenuView.new()
		_menu_view.set_anchors_preset(Control.PRESET_FULL_RECT)
		_menu_view.visible = false
		_root.add_child(_menu_view)
		_root.move_child(_menu_view, _dim.get_index())   # under the dialogs (account, log in)
	_hide_screens()
	_map_center.visible = false
	_menu_view.open(screen, model, on_action, keep_focus)
	_menu_view.visible = true


func hide_menu() -> void:
	if _menu_view != null and _menu_view.visible:
		_menu_view.visible = false
		_menu_view.name_edit.release_focus()
		_menu_view.screen = ""


func is_menu_open() -> bool:
	return _menu_view != null and _menu_view.visible


func menu_screen() -> String:
	return _menu_view.screen if is_menu_open() else ""


func menu_message(text: String, ok := true) -> void:
	if _menu_view != null:
		_menu_view.set_message(text, ok)


## The name typed on the title screen.
func menu_name() -> String:
	return _menu_view.name_edit.text.strip_edges() if _menu_view != null else ""


# ---------- Phase 8A: the medieval status panel and the damage vignette ----------

func _build_medieval_status() -> void:
	_status_box = VBoxContainer.new()
	_status_box.position = Vector2(12, 12)
	_status_box.add_theme_constant_override("separation", 4)
	_status_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_status_box)
	_status = StatusPanel.new()
	_status_box.add_child(_status)
	# The labels the rest of the HUD still sets (the island line is drawn by
	# the panel; the connection is a quiet line under it).
	_island_label = _label(13, Color(0.93, 0.8, 0.55))
	_day_label = _label(12, Color(0.78, 0.76, 0.72))
	_inv_label = _label(12, Color(0.9, 0.87, 0.8))
	_conn_label = _label(11, Color(0.68, 0.7, 0.72))
	_conn_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_conn_label.add_theme_constant_override("outline_size", 3)
	_status_box.add_child(_conn_label)


## A soft red glow at the screen's edges: a hit, and low health.
func _build_vignette() -> void:
	var g := Gradient.new()
	g.set_color(0, Color(0.6, 0.0, 0.0, 0.0))
	g.set_color(1, Color(0.6, 0.02, 0.0, 0.85))
	g.add_point(0.55, Color(0.6, 0.0, 0.0, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.05, 0.5)
	tex.width = 256
	tex.height = 256
	_vignette = TextureRect.new()
	_vignette.texture = tex
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.modulate.a = 0.0
	_vignette.visible = false
	_root.add_child(_vignette)
	set_process(false)


func _set_low_health(low: bool) -> void:
	if low != _vignette_low:
		_vignette_low = low
		set_process(true)
		# Phase 8F: say it once as it happens (not again for 30 s), with what helps.
		var now := Time.get_ticks_msec() / 1000.0
		if low and _feedback and now - _low_noted_at > 30.0:
			_low_noted_at = now
			notify("Badly hurt: eat, warm up by a fire, or use a healing salve (Q).", "danger")


# ---------- Phase 8F: gameplay feedback (hud_feedback.gd) ----------

## Kinds of message, by the words in them (presentation only).
const DANGER_WORDS := ["has fallen", "you died", "raid", "purge", "attack", "wolves are", "badly hurt", "howl"]
const WARNING_WORDS := ["needs ", "need ", "can't", "cannot", "no room", "is full", "are full", "nothing", "don't",
	"bare", "take your", "too ", "not during", "already", "only ", "first.", "isn't", "aren't", "no longer", "couldn't", "out of"]
const SUCCESS_WORDS := ["you build", "built", "joined", "you make", "you craft", "you smelt", "you forge", "saved",
	"is now", "tamed", "pitched", "you patch", "you take down", "you bring down", "your soldiers bring down",
	"harvest", "you light", "you cook", "you smoke", "you buy", "launched", "welcome back", "you learn"]


func note_kind(text: String) -> String:
	var low := text.to_lower()
	if text.begins_with("+"):
		return "item"
	for w in DANGER_WORDS:
		if low.contains(w):
			return "danger"
	for w in WARNING_WORDS:
		if low.contains(w):
			return "warning"
	for w in SUCCESS_WORDS:
		if low.contains(w):
			return "success"
	return "info"


## A notification card (Phase 8F). Warnings make the soft UI click (on the
## sound effects' bus, so the Sound setting silences it), at most twice a second.
func notify(text: String, kind := "info", icon := "", item := "", amount := 0) -> void:
	if _feedback == null:
		toast(text)
		return
	if icon == "" and kind in ["info", "item"]:
		icon = _item_icon(text)
	_sync_notice_rect()
	_feedback.notify(text, kind, icon, item, amount)
	var now := Time.get_ticks_msec() / 1000.0
	if kind == "warning" and feedback_audio and now - _warn_click_at > 0.5:
		_warn_click_at = now
		feedback_audio.play("ui", Vector3.INF, -12.0)


## The icon of the item a message names (the panels' own word list).
func _item_icon(text: String) -> String:
	var low := text.to_lower()
	for pair in PanelView.ICON_WORDS:
		if low.contains(pair[0]):
			return pair[1]
	return ""


func _sync_notice_rect() -> void:
	if _feedback:
		var r := _toasts.get_global_rect()
		_feedback.notice_rect = Rect2(r.position.x, r.position.y, maxf(r.size.x, 520.0), r.size.y)


func feedback_on() -> bool:
	return _feedback != null


func set_feedback_camera(cam: Camera3D) -> void:
	if _feedback:
		_feedback.camera = cam


## Gathered or looted: the gain rises from where it came from, and the
## notifications add it up ("+60 Wood" after three swings).
func feedback_gain(item: String, amount: int, item_name: String, at: Vector3) -> void:
	if _feedback == null:
		toast("+%d %s" % [amount, item_name])
		return
	_feedback.float_text("+%d" % amount, at + Vector3(0, 1.2, 0), Color(1.0, 0.92, 0.7), item, 16)
	notify(item_name, "item", item, item, amount)


## Phase 12A: experience earned. The notifications add it up ("+14 Experience"
## after several chops), like gathered items; without 8F's feedback (?feedback=0)
## only larger rewards are toasted, so chopping doesn't fill the log.
func feedback_xp(amount: int) -> void:
	if _feedback == null:
		if amount >= 10:
			toast("+%d experience" % amount)
		return
	notify("Experience", "item", "xp", "xp", amount)


func feedback_float(text: String, at: Vector3, color: Color, icon := "", size := 16) -> void:
	if _feedback:
		_feedback.float_text(text, at, color, icon, size)


func feedback_hit(at: Vector3, kill: bool) -> void:
	if _feedback:
		_feedback.hit_marker(at, kill)


func feedback_hurt_from(from: Vector3, to: Vector3) -> void:
	if _feedback:
		_feedback.hurt_from(from, to)


## The interaction prompt: "E: chop tree" above the tree. Returns false (and
## shows nothing) when the hint isn't an action with a place.
func feedback_prompt(hint: String, at: Vector3, hold := false) -> bool:
	if _feedback == null:
		return false
	if hint == "" or at == Vector3.INF:
		_feedback.set_prompt("", "", Vector3.ZERO)
		return false
	var key := ""
	var label := hint
	if hint.length() > 3 and hint[1] == ":" and hint[0] == hint[0].to_upper():
		key = hint.left(1)
		label = hint.substr(2).strip_edges()
	label = label.left(1).to_upper() + label.substr(1)
	_feedback.set_prompt(key, label, at, hold and key != "")
	return true


func _process(delta: float) -> void:
	if _vignette == null:
		set_process(false)
		return
	_vignette_alpha = maxf(_vignette_alpha - delta * 1.4, 0.0)
	# Low health: a faint, slow breathing at the edges (under 25%).
	var low := (0.13 + 0.07 * sin(Time.get_ticks_msec() / 650.0)) if _vignette_low else 0.0
	var a := maxf(_vignette_alpha, low)
	_vignette.modulate.a = a
	_vignette.visible = a > 0.003
	if _vignette_alpha <= 0.0 and not _vignette_low:
		set_process(false)


## Iron-framed hotbar slots (Phase 8A).
func _iron_slot_style(state: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(4)
	sb.set_border_width_all(2)
	sb.shadow_color = Color(0, 0, 0, 0.3)
	sb.shadow_size = 3
	match state:
		"pressed", "hover_pressed":
			sb.bg_color = Color(0.2, 0.14, 0.07, 0.92)
			sb.border_color = Color(0.95, 0.74, 0.38)
			sb.set_border_width_all(3)
		"hover":
			sb.bg_color = Color(0.12, 0.095, 0.07, 0.88)
			sb.border_color = Color(0.72, 0.56, 0.32)
		"disabled":
			sb.bg_color = Color(0.05, 0.045, 0.04, 0.55)
			sb.border_color = Color(0.32, 0.28, 0.22, 0.5)
		_:
			sb.bg_color = Color(0.085, 0.068, 0.05, 0.82)
			sb.border_color = Color(0.48, 0.36, 0.2, 0.9)
	return sb


## The HUD's parts on screen, for the layout tests (tools/hud_shots.gd).
func layout_boxes() -> Dictionary:
	var out := {}
	var status_box: Control = _status_box if _status_box else _bars.get_parent().get_parent()
	out["status"] = status_box.get_global_rect()
	for k in ["_hotbar", "minimap", "_help"]:
		var c = get(k)
		if c is Control and (c as Control).is_visible_in_tree():
			out[k] = (c as Control).get_global_rect()
	if _toasts.get_child_count() > 0:
		out["_toasts"] = _toasts.get_global_rect()
	if _hint_label.text != "":
		# The hint line spans the screen; what shows is its text, centred.
		var r := _hint_label.get_global_rect()
		var tw: float = _hint_label.get_theme_font("font").get_string_size(_hint_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _hint_label.get_theme_font_size("font_size")).x
		out["_hint"] = Rect2(r.get_center().x - tw / 2.0, r.position.y, tw, r.size.y)
	return out


# ---------- Crosshair (first person) ----------

class Crosshair extends Control:
	func _draw() -> void:
		var c := size / 2.0
		draw_circle(c, 3.2, Color(0, 0, 0, 0.55))
		draw_circle(c, 2.0, Color(1, 0.95, 0.85, 0.9))


func _build_crosshair() -> void:
	_crosshair = Crosshair.new()
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.offset_left = -8
	_crosshair.offset_right = 8
	_crosshair.offset_top = -8
	_crosshair.offset_bottom = 8
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.visible = false
	_root.add_child(_crosshair)


## A big line across the top of the screen (the purge). "" hides it.
func set_banner(text: String) -> void:
	_banner.text = text
	_banner.visible = text != ""


func set_crosshair(on: bool) -> void:
	_crosshair.visible = on


## A short note above the hotbar: "Blocking" (gold) while the right mouse is
## held, or how to get the camera back when the cursor is free. Empty hides it.
var _play_note: Label


func set_play_note(text: String, strong := false) -> void:
	if _play_note == null:
		if text == "":
			return
		_play_note = _label(14, GOLD_NOTE)
		_play_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_play_note.anchor_left = 0.5
		_play_note.anchor_right = 0.5
		_play_note.anchor_top = 0.5   # just under the middle of the screen, clear of the hint line
		_play_note.anchor_bottom = 0.5
		_play_note.offset_left = -300
		_play_note.offset_right = 300
		_play_note.offset_top = 64
		_play_note.offset_bottom = 88
		_play_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_play_note.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		_play_note.add_theme_constant_override("outline_size", 5)
		_root.add_child(_play_note)
	if _play_note.text == text and _play_note.visible == (text != ""):
		return   # (called every frame: only changes cost anything)
	_play_note.text = text
	_play_note.add_theme_font_size_override("font_size", 16 if strong else 13)
	_play_note.add_theme_color_override("font_color", GOLD_NOTE if strong else Color(0.92, 0.9, 0.85, 0.85))
	_play_note.visible = text != ""


const GOLD_NOTE := Color(0.95, 0.8, 0.45)


# ---------- Hotbar ----------

const HOTBAR_SLOTS := ["Hands", "Spear", "Axe", "Pickaxe", "Sword"]


func _build_hotbar() -> void:
	_hotbar = HBoxContainer.new()
	_hotbar.add_theme_constant_override("separation", 6)
	_hotbar.alignment = BoxContainer.ALIGNMENT_CENTER
	_hotbar.anchor_left = 0.5
	_hotbar.anchor_right = 0.5
	_hotbar.anchor_top = 1.0
	_hotbar.anchor_bottom = 1.0
	_hotbar.offset_left = -240
	_hotbar.offset_right = 240
	_hotbar.offset_top = -72
	_hotbar.offset_bottom = -14
	if not classic:
		_hotbar.grow_vertical = Control.GROW_DIRECTION_BEGIN   # Phase 8A: taller slots grow up, never off the bottom
	_hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hotbar)
	for i in HOTBAR_SLOTS.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(88, 54)
		b.focus_mode = Control.FOCUS_NONE  # number keys and Space must not "press" it
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 13)
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			b.add_theme_stylebox_override(state, _slot_style(state))
		b.add_theme_color_override("font_disabled_color", Color(0.6, 0.58, 0.55, 0.55))
		b.add_theme_color_override("font_pressed_color", Color(1.0, 0.9, 0.65))
		b.add_theme_color_override("font_hover_pressed_color", Color(1.0, 0.9, 0.65))
		b.pressed.connect(_on_slot_pressed.bind(i))
		_hotbar.add_child(b)
		_hotbar_buttons.append(b)


func _slot_style(state: String) -> StyleBoxFlat:
	if not classic:
		return _iron_slot_style(state)
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(5)
	sb.set_content_margin_all(4)
	sb.set_border_width_all(2)
	match state:
		"pressed", "hover_pressed":
			sb.bg_color = Color(0.25, 0.17, 0.08, 0.9)
			sb.border_color = Color(1.0, 0.75, 0.35)
		"hover":
			sb.bg_color = Color(0.14, 0.11, 0.08, 0.88)
			sb.border_color = Color(0.85, 0.6, 0.3, 0.8)
		"disabled":
			sb.bg_color = Color(0.05, 0.05, 0.05, 0.55)
			sb.border_color = Color(0.4, 0.4, 0.4, 0.3)
		_:
			sb.bg_color = Color(0.07, 0.06, 0.05, 0.82)
			sb.border_color = Color(0.85, 0.6, 0.3, 0.45)
	return sb


## `on_select` is called with the slot index (0 hands, 1 spear, 2 axe, 3 pickaxe).
func setup_hotbar(on_select: Callable) -> void:
	_on_hotbar = on_select


## `slots`: one {"label": String, "owned": bool} per slot; `active` is the slot in hand.
func update_hotbar(slots: Array, active: int) -> void:
	for i in _hotbar_buttons.size():
		var b: Button = _hotbar_buttons[i]
		var slot: Dictionary = slots[i]
		var text := "%d\n%s" % [i + 1, slot["label"]]
		if b.text != text:
			b.text = text
		b.disabled = not bool(slot["owned"])
		b.set_pressed_no_signal(i == active)
		b.tooltip_text = "" if slot["owned"] else "You don't have one yet."


func hotbar_slot_label(i: int) -> String:
	return (_hotbar_buttons[i] as Button).text


func _on_slot_pressed(i: int) -> void:
	if _on_hotbar.is_valid():
		_on_hotbar.call(i)


func set_hotbar_visible(shown: bool) -> void:
	_hotbar_wanted = shown
	_hotbar.visible = shown and not (_build_view != null and _build_view.visible)


# ---------- Phase 8D: building and army management ----------

## A view anchored to the bottom centre (or, `left`, the bottom left: clear
## of the help panel at the right), `lift` above the bottom.
func _bottom_view(view: Control, lift: float, left := false) -> Control:
	view.anchor_left = 0.0 if left else 0.5
	view.anchor_right = view.anchor_left
	view.anchor_top = 1.0
	view.anchor_bottom = 1.0
	var sz := view.custom_minimum_size
	view.offset_left = 12.0 if left else -sz.x / 2.0
	view.offset_right = view.offset_left + sz.x
	view.offset_top = -lift - sz.y
	view.offset_bottom = -lift
	view.visible = false
	_root.add_child(view)
	_root.move_child(view, _toasts.get_index())   # under the toasts and every screen
	return view


## The messages (toasts) sit above whatever is at the bottom centre.
func _place_toasts() -> void:
	var bottom := 140.0
	if _build_view != null and _build_view.visible:
		bottom = maxf(bottom, 8.0 + _build_view.size.y + 8.0)
	if _card_view != null and _card_view.visible:
		bottom = maxf(bottom, 80.0 + _card_view.size.y + 8.0)
	_toasts.offset_bottom = -bottom
	_toasts.offset_top = -bottom - (180.0 if not classic else 220.0)


## Build mode: the palette (hud_build.gd) from main.gd's _build_palette_model();
## its cards, page tabs and Done call `on_action` ("select:<kind>", "page:<n>", "done").
## It sits where the hotbar was (number keys pick buildings in build mode).
func show_build_palette(model: Dictionary, on_action: Callable) -> void:
	if _build_view == null:
		_build_view = _bottom_view(BuildPalette.new(), 8.0, true)
	_build_view.show_model(model, on_action)
	if not _build_view.visible:
		_build_view.visible = true
		_hotbar.visible = false
		_place_toasts()


func hide_build_palette() -> void:
	if _build_view != null and _build_view.visible:
		_build_view.visible = false
		_hotbar.visible = _hotbar_wanted
		_place_toasts()


func is_build_palette_open() -> bool:
	return _build_view != null and _build_view.visible


## The card for the building you stand at (an empty model hides it). Its
## buttons call `on_action` with "use" (E) or "demolish" (X).
func show_building_card(model: Dictionary, on_action: Callable) -> void:
	if model.is_empty():
		if _card_view != null and _card_view.visible:
			_card_view.visible = false
			_place_toasts()
		return
	if _card_view == null:
		_card_view = _bottom_view(BuildingCard.new(), 80.0)
	_card_view.show_model(model, on_action)
	# Phase 14A: in build mode it sits above the palette (the building you aim at).
	var lift := 80.0
	if _build_view != null and _build_view.visible:
		lift = 8.0 + _build_view.size.y + 8.0
	if _card_view.offset_bottom != -lift:
		_card_view.offset_top = -lift - _card_view.custom_minimum_size.y
		_card_view.offset_bottom = -lift
	if not _card_view.visible:
		_card_view.visible = true
		_place_toasts()


func is_building_card_open() -> bool:
	return _card_view != null and _card_view.visible


## The selected soldiers' panel, at the left under the status strip (an empty
## model hides it). Its buttons call `on_action` with "deselect" or "formation".
func show_selection(model: Dictionary, on_action: Callable) -> void:
	if model.is_empty():
		if _sel_view != null:
			_sel_view.visible = false
		return
	if _sel_view == null:
		_sel_view = SoldierPanel.new()
		_sel_view.visible = false
		_root.add_child(_sel_view)
		_root.move_child(_sel_view, _toasts.get_index())
	_sel_view.show_model(model, on_action)
	var top := 64.0
	var status_box: Control = _status if _status else null
	if status_box and status_box.is_visible_in_tree():
		top = status_box.get_global_rect().end.y + 30.0
	_sel_view.position = Vector2(12, top)
	_sel_view.visible = true


func is_selection_open() -> bool:
	return _sel_view != null and _sel_view.visible


## The barracks screen (hud_army.gd), from main.gd's _barracks_model(); its
## buttons call `on_action` with the old list's actions.
func show_army(model: Dictionary, on_action: Callable) -> void:
	if _army_view == null:
		_army_center = _modal_center()
		_army_view = ArmyView.new()
		_army_center.add_child(_army_view)
	_hide_screens()
	_army_view.show_model(model, on_action)
	_army_center.visible = true


# ---------- Inventory ----------

func _build_inventory() -> void:
	_inv_center = CenterContainer.new()
	_inv_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_inv_center.mouse_filter = Control.MOUSE_FILTER_STOP
	_inv_center.visible = false
	_root.add_child(_inv_center)
	var panel := PanelContainer.new()
	var sb := _panel_style()
	sb.bg_color = Color(0.07, 0.06, 0.05, 0.94)
	sb.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", sb)
	_inv_center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	_inv_title = _label(22, Color(1.0, 0.85, 0.6))
	_inv_title.text = "Inventory"
	box.add_child(_inv_title)
	_inv_columns = HBoxContainer.new()
	_inv_columns.add_theme_constant_override("separation", 28)
	box.add_child(_inv_columns)
	_inv_footer = _label(12, Color(0.75, 0.72, 0.66))
	_inv_footer.text = "Click to use, equip or craft.   1–5 hotbar   ·   I, Tab or Esc to close"
	box.add_child(_inv_footer)


## Shows (or refreshes) the inventory. `columns` is an Array of columns; each column
## is an Array of sections {"title": String, "rows": [{"name", "detail", "button", "action", "enabled", "dim"}]}.
## `on_action` is called with a row's "action" when its button is pressed.
func show_inventory(columns: Array, on_action: Callable) -> void:
	show_panel("Inventory", "Click to use, equip or craft.   1–5 hotbar   ·   I, Tab or Esc to close", columns, on_action)


## The same panel with another title (the barracks uses it).
func show_panel(title: String, footer: String, columns: Array, on_action: Callable) -> void:
	if not inventory_classic:
		# The other screens, restyled: same data, same actions.
		if _panel_view == null:
			_panel_center = _modal_center()
			_panel_view = PanelView.new()
			_panel_center.add_child(_panel_view)
		_hide_screens()
		_panel_view.show_panel(title, footer, columns, on_action)
		_panel_center.visible = true
		return
	_inv_title.text = title
	_inv_footer.text = footer
	_on_inv_action = on_action
	for child in _inv_columns.get_children():
		_inv_columns.remove_child(child)
		child.queue_free()
	for column in columns:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 6)
		col.custom_minimum_size = Vector2(330, 0)
		_inv_columns.add_child(col)
		for section in column:
			var head := _label(15, Color(1.0, 0.78, 0.45))
			head.text = section["title"]
			col.add_child(head)
			var grid := GridContainer.new()
			grid.columns = 3
			grid.add_theme_constant_override("h_separation", 12)
			grid.add_theme_constant_override("v_separation", 4)
			col.add_child(grid)
			for row in section["rows"]:
				var dim: bool = row.get("dim", false)
				var name_label := _label(14, Color(0.95, 0.92, 0.85, 0.45 if dim else 1.0))
				name_label.text = row["name"]
				name_label.custom_minimum_size = Vector2(120, 0)
				grid.add_child(name_label)
				var detail := _label(13, Color(0.8, 0.78, 0.72, 0.45 if dim else 0.95))
				detail.text = row.get("detail", "")
				detail.custom_minimum_size = Vector2(110, 0)
				grid.add_child(detail)
				var label: String = row.get("button", "")
				if label == "":
					grid.add_child(Control.new())
					continue
				var b := Button.new()
				b.text = label
				b.focus_mode = Control.FOCUS_NONE
				b.custom_minimum_size = Vector2(84, 26)
				b.add_theme_font_size_override("font_size", 13)
				b.disabled = not row.get("enabled", true)
				b.set_meta("action", str(row.get("action", "")))
				b.pressed.connect(_on_inv_pressed.bind(str(row.get("action", ""))))
				grid.add_child(b)
			if section["rows"].is_empty():
				var none := _label(13, Color(0.7, 0.68, 0.62))
				none.text = "Nothing yet."
				col.add_child(none)
	if _inv_view_center:
		_inv_view_center.visible = false   # a station's panel takes the inventory screen's place
	close_character()   # Phase 8C: and the character screen's
	_inv_center.visible = true


## The box you drag to select soldiers. An empty rect hides it.
func set_selection_box(rect: Rect2) -> void:
	if _select_box == null:
		_select_box = Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.45, 1.0, 0.45, 0.12)
		sb.border_color = Color(0.55, 1.0, 0.55, 0.85)
		sb.set_border_width_all(1)
		_select_box.add_theme_stylebox_override("panel", sb)
		_select_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(_select_box)
	_select_box.visible = rect.size.x > 2.0 and rect.size.y > 2.0
	_select_box.position = rect.position
	_select_box.size = rect.size


func close_inventory() -> void:
	_inv_center.visible = false
	if _inv_view_center:
		_inv_view_center.visible = false
	if _panel_center:
		_panel_center.visible = false
	if _store_center:
		_store_center.visible = false
	if _army_center:
		_army_center.visible = false


func is_inventory_open() -> bool:
	return _inv_center.visible or (_inv_view_center != null and _inv_view_center.visible) \
		or (_panel_center != null and _panel_center.visible) or (_store_center != null and _store_center.visible) \
		or (_army_center != null and _army_center.visible)


## A full-screen centring container under the dialogs, for a screen.
func _modal_center() -> CenterContainer:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.visible = false
	_root.add_child(c)
	_root.move_child(c, _dim.get_index())
	return c


## Hides every screen (one screen at a time).
func _hide_screens() -> void:
	_inv_center.visible = false
	for c in [_inv_view_center, _panel_center, _store_center, _army_center]:
		if c:
			c.visible = false
	close_character()


## The chest, the saddlebags and the vault: your pack and the store side by
## side; drag between them (hud_storage.gd). `model` from main.gd.
func show_storage(model: Dictionary, on_action: Callable) -> void:
	if _store_view == null:
		_store_center = _modal_center()
		_store_view = StorageView.new()
		_store_center.add_child(_store_view)
	var was_open := _store_center.visible
	_hide_screens()
	_store_view.show_model(model, on_action, not was_open)
	_store_center.visible = true


## Phase 8B: the inventory and equipment screen (hud_inventory.gd), from
## main.gd's _inventory_model(); its buttons call `on_action` with the same
## actions as the list it replaces.
func show_inventory_view(model: Dictionary, on_action: Callable) -> void:
	if _inv_view == null:
		_inv_view_center = CenterContainer.new()
		_inv_view_center.set_anchors_preset(Control.PRESET_FULL_RECT)
		_inv_view_center.mouse_filter = Control.MOUSE_FILTER_STOP
		_inv_view_center.visible = false
		_root.add_child(_inv_view_center)
		_root.move_child(_inv_view_center, _dim.get_index())   # under dialogs
		_inv_view = InventoryView.new()
		_inv_view.show_character_button = not character_classic
		_inv_view_center.add_child(_inv_view)
	var was_open := _inv_view_center.visible
	_hide_screens()   # one screen at a time (Phase 8C: the character screen too)
	if not was_open:
		_inv_view.set_message("")   # opened afresh: no message left from last time
	_inv_view.show_model(model, on_action)
	_inv_view_center.visible = true


## The buttons currently in the inventory, by action (for tests).
func inventory_actions() -> PackedStringArray:
	if _army_view != null and _army_center.visible:
		return _army_view.actions()
	if _panel_view != null and _panel_center.visible:
		return _panel_view.actions()
	if _store_view != null and _store_center.visible:
		return _store_view.actions()
	if _inv_view != null and _inv_view_center.visible:
		return _inv_view.actions()   # Phase 8B: the new screen's actions
	var out := PackedStringArray()
	for b in _inv_columns.find_children("*", "Button", true, false):
		if not (b as Button).disabled:
			out.append(str((b as Button).get_meta("action", "")))
	return out


func _on_inv_pressed(action: String) -> void:
	if _on_inv_action.is_valid():
		_on_inv_action.call(action)


func _build_maps() -> void:
	minimap = Minimap.new()
	minimap.anchor_left = 1.0
	minimap.anchor_right = 1.0
	minimap.offset_left = -202
	minimap.offset_right = -12
	minimap.offset_top = 12
	minimap.offset_bottom = 202
	_root.add_child(minimap)

	_map_center = CenterContainer.new()
	_map_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_center.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_center.visible = false
	_root.add_child(_map_center)
	var panel := PanelContainer.new()
	var parchment := StyleBoxFlat.new()  # the island map is drawn on old parchment
	parchment.bg_color = Color(0.86, 0.79, 0.63)
	parchment.border_color = Color(0.36, 0.27, 0.17)
	parchment.set_border_width_all(3)
	parchment.set_corner_radius_all(4)
	parchment.set_content_margin_all(16)
	parchment.shadow_color = Color(0, 0, 0, 0.5)
	parchment.shadow_size = 12
	panel.add_theme_stylebox_override("panel", parchment)
	_map_center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var title := _label(22, Color(0.27, 0.19, 0.11))
	title.text = "Lantern Skerry"
	box.add_child(title)
	_big_map = Minimap.new()
	_big_map.full = true
	_big_map.custom_minimum_size = Vector2(560, 560)
	box.add_child(_big_map)
	var legend := _label(12, Color(0.3, 0.22, 0.13))
	legend.text = "◆ places you've found   ■ your buildings   ● campfires   ✝ graves   ▲ you      M or Esc to close"
	box.add_child(legend)


## Connects both maps to the world and to a function that returns the markers.
func setup_maps(world: Node3D, markers: Callable) -> void:
	minimap.world = world
	minimap.get_markers = markers
	_big_map.world = world
	_big_map.get_markers = markers


func toggle_map() -> void:
	_map_center.visible = not _map_center.visible


func is_map_open() -> bool:
	return _map_center.visible


## Shows a dialog. `on_choice` is called with (button_index, typed_text);
## button_index is -1 when the player closes it with Esc.
func open_dialog(title: String, body: String, buttons: PackedStringArray, on_choice: Callable,
		input_hint: String = "", max_length: int = 140, dismissable: bool = true, secret: bool = false) -> void:
	_on_choice = on_choice
	_dismissable = dismissable
	_dialog_title.text = title
	_dialog_body.text = body
	_dialog_body.visible = body != ""
	_dialog_input.visible = input_hint != ""
	_dialog_input.text = ""
	_dialog_input.placeholder_text = input_hint
	_dialog_input.max_length = max_length
	_dialog_input.secret = secret
	for child in _dialog_buttons.get_children():
		_dialog_buttons.remove_child(child)
		child.queue_free()
	for i in buttons.size():
		var b := Button.new()
		b.text = buttons[i]
		b.custom_minimum_size = Vector2(110, 34)
		b.pressed.connect(_choose.bind(i))
		_dialog_buttons.add_child(b)
	_dim.visible = true
	_dialog_center.visible = true
	if _dialog_input.visible:
		_dialog_input.grab_focus.call_deferred()
	elif _dialog_buttons.get_child_count() > 0:
		var first: Button = _dialog_buttons.get_child(0)
		first.grab_focus.call_deferred()


func _on_input_submitted(_text: String) -> void:
	_choose(0)


func _choose(index: int) -> void:
	if not _dialog_center.visible:
		if index == 0 and is_menu_open():
			_menu_view.primary()   # Phase 8E: tools that dismiss the opening screen
		return
	var text := _dialog_input.text.strip_edges()
	_dim.visible = false
	_dialog_center.visible = false
	get_viewport().gui_release_focus()
	var callback := _on_choice
	_on_choice = Callable()
	if callback.is_valid():
		callback.call(index, text)


## Phase 8C: the character screen, with a fresh 3D preview of `player`.
func show_character(model: Dictionary, on_action: Callable, player: Node3D, page := "") -> void:
	if _char_view == null:
		_char_center = Control.new()
		_char_center.set_anchors_preset(Control.PRESET_FULL_RECT)
		_char_center.mouse_filter = Control.MOUSE_FILTER_STOP
		_char_center.visible = false
		_root.add_child(_char_center)
		_root.move_child(_char_center, _dim.get_index())   # under dialogs
		# Phase 12A: a plain holder (not centring) so the screen can be scaled to fit.
		var holder := Control.new()
		holder.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_char_center.add_child(holder)
		_char_view = CharacterView.new()
		holder.add_child(_char_view)
		holder.resized.connect(_fit_character)
	close_inventory()
	_char_view.open(model, on_action, player)
	if page != "":
		_char_view.show_page(page)   # Phase 12B: J opens it on the Journal
	_char_center.visible = true
	_fit_character()


## Phase 12A: the character screen, centred and scaled to fit. On a desktop
## window it's drawn at its own size (as in 8C; smaller only if the window is
## too small). On a small screen (a phone, under 560 pixels high or 700 wide,
## or any window taller than wide, where the game's 1280x720 canvas is
## shrunk) it fills the screen instead, so its text stays as large as it can be.
func _fit_character() -> void:
	if _char_view == null:
		return
	var holder: Control = _char_view.get_parent()
	var avail: Vector2 = holder.size if holder.size.x > 0.0 else _root.get_viewport_rect().size
	var base: Vector2 = _char_view.size
	var fit := minf((avail.x - 16.0) / base.x, (avail.y - 16.0) / base.y)
	var win := DisplayServer.window_get_size()
	var small := win.y < 560 or win.x < 700 or win.y > win.x   # (a phone, or a tablet held upright)
	var k := fit if small else minf(fit, 1.0)
	k = clampf(k, 0.3, 2.0)
	_char_view.scale = Vector2(k, k)
	_char_view.position = ((avail - base * k) / 2.0).floor()


## Phase 12A: new data for the open character screen (after spending a skill
## point), keeping its page and preview.
func refresh_character(model: Dictionary) -> void:
	if is_character_open():
		_char_view.refresh(model)


## Closes the character screen and frees its preview.
func close_character() -> void:
	if _char_view:
		_char_view.close_preview()
		_char_center.visible = false


func is_character_open() -> bool:
	return _char_center != null and _char_center.visible


func _input(event: InputEvent) -> void:
	if is_creator_open() and not _dialog_center.visible:
		# PE1 step 2: the character screen takes every key (none reach the game).
		var ek := event as InputEventKey
		if ek:
			_creator.handle_key(ek)
			get_viewport().set_input_as_handled()
		return
	if is_talk_open() and not _dialog_center.visible:
		# Phase 16C: a conversation takes its keys (none reach the game).
		var tk := event as InputEventKey
		if tk and _talk_view.handle_key(tk):
			get_viewport().set_input_as_handled()
		elif tk:
			get_viewport().set_input_as_handled()
		return
	if is_menu_open() and not _dialog_center.visible:
		# Phase 8E: a menu takes every key (none reach the game behind it).
		var mk := event as InputEventKey
		if mk and _menu_view.handle_key(mk) and is_inside_tree():   # (Load reloads the scene mid-key)
			get_viewport().set_input_as_handled()
		return
	if is_character_open() and not _dialog_center.visible:
		var ck := event as InputEventKey
		if ck and ck.pressed and not ck.echo:
			if ck.keycode == KEY_ESCAPE or ck.physical_keycode == KEY_K:
				close_character()
				get_viewport().set_input_as_handled()
			elif ck.physical_keycode in [KEY_I, KEY_TAB]:
				_char_view.on_action.call("inventory")
				get_viewport().set_input_as_handled()
			elif ck.physical_keycode == KEY_O and _char_view.has_rewards():
				# Phase 12E: O closes the Rewards page, or turns to it.
				if _char_view.page == "rewards":
					close_character()
				else:
					_char_view.show_page("rewards")
				get_viewport().set_input_as_handled()
			elif ck.physical_keycode == KEY_U and _char_view.has_unlocks():
				# Phase 12D: U closes the Catalogue, or turns to it.
				if _char_view.page == "unlocks":
					close_character()
				else:
					_char_view.show_page("unlocks")
				get_viewport().set_input_as_handled()
			elif ck.physical_keycode == KEY_L and _char_view.has_quests():
				# Phase 12C: L closes the Quest log, or turns to it.
				if _char_view.page == "quests":
					close_character()
				else:
					_char_view.show_page("quests")
				get_viewport().set_input_as_handled()
			elif ck.physical_keycode == KEY_J and _char_view.has_journal():
				# Phase 12B: J closes the Journal, or turns to it.
				if _char_view.page == "journal":
					close_character()
				else:
					_char_view.show_page("journal")
				get_viewport().set_input_as_handled()
		return
	if is_inventory_open() and not _dialog_center.visible:
		var inv_key := event as InputEventKey
		if inv_key and inv_key.pressed and not inv_key.echo:
			if inv_key.keycode == KEY_ESCAPE or inv_key.physical_keycode in [KEY_I, KEY_TAB]:
				close_inventory()
				get_viewport().set_input_as_handled()
			elif inv_key.physical_keycode >= KEY_1 and inv_key.physical_keycode <= KEY_5:
				_on_slot_pressed(inv_key.physical_keycode - KEY_1)
				get_viewport().set_input_as_handled()
		return
	if _map_center.visible and not _dialog_center.visible:
		var map_key := event as InputEventKey
		if map_key and map_key.pressed and not map_key.echo and (map_key.keycode == KEY_ESCAPE or map_key.physical_keycode == KEY_M):
			_map_center.visible = false
			get_viewport().set_input_as_handled()
		return
	if not _dialog_center.visible or not _dismissable:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		_choose(-1)
		get_viewport().set_input_as_handled()
