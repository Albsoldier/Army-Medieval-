## Phase 8F (GRAPHICS_PHASE_8F_GAMEPLAY_FEEDBACK_POLISH.md): the moments of
## feedback, through the game's own functions: a blow landing on a wolf, a
## bite on you (with armour), low health, the prompts at a tree and a fire,
## gathering three times, and a burst of messages (repeats, a warning, news).
## With --feedbackUI=0 the same moments before. At a few sizes.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/feedback_shots.gd [-- --feedbackUI=0]
## Images go to $SHOT_DIR. Prints FEEDBACK_LAYOUT, FEEDBACK_PERF (the layer's
## draw calls; whether it stops working when nothing shows), FEEDBACK_VALUES
## (the game's numbers after the same actions: compared between the two modes)
## and FEEDBACK_INPUT (real keys).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Wolf = preload("res://scripts/wolf.gd")
const SIZES := [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(1440, 900)]
const MOMENTS := ["hit", "kill", "bitten", "low_health", "prompt_tree", "prompt_fire", "gather", "messages"]

var main: Node
var hud
var bench
var _dir := ""
var _tree := Vector2i(-1, -1)
var _fire_at := Vector2.ZERO
var _start := Vector2.ZERO


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("feedback_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	hud = main.hud
	if hud.is_modal():
		hud._choose(0)
	for i in 5:
		await process_frame
	main.bench_mode = true
	main.rng.seed = 20261204
	bench = PerfBench.new()
	bench.main = main
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	_start = main.player.pos
	_tree = _find("tree")
	_fire_at = _start + Vector2(0, 60)
	main._add_campfire(_fire_at, 360.0, "")
	var sizes: Array = SIZES
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sizes="):
			sizes = Array(a.trim_prefix("--sizes=").split(",")).map(func(t): return Vector2i(int(t.split("x")[0]), int(t.split("x")[1])))
		if a == "--no-shots":
			sizes = []
	for sz in sizes:
		root.get_window().size = sz
		for i in 4:
			await process_frame
		for m in MOMENTS:
			await _moment(m)
			await RenderingServer.frame_post_draw
			if OS.get_cmdline_user_args().has("--debug") and hud.feedback_on():
				for mk in hud._feedback._marks:
					print("DBG mark t=%s at=%s screen=%s" % [mk["t"], mk["at"], hud._feedback._screen(mk["at"])])
				for fl in hud._feedback._floats:
					print("DBG float t=%s screen=%s" % [fl["t"], hud._feedback._screen(fl["at"])])
			var name := "%s_%dx%d" % [m, sz.x, sz.y]
			root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
			_layout(name)
			if hud.feedback_on():
				hud._feedback.set_process(true)
			await _settle()
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	await _values()
	await _perf()
	if hud.feedback_on():
		await _input_test()
	print("FEEDBACK_DONE")
	quit(0)


func _find(kind: String) -> Vector2i:
	var w = main.world
	var c0: Vector2i = w.cell_of(_start)
	for r in range(1, 30):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := c0 + Vector2i(dx, dz)
				if w.prop_type(c) == kind:
					return c
	return Vector2i(-1, -1)


func _wolf(at: Vector2, kind := "grey") -> Node:
	var wolf = Wolf.new()
	wolf.world = main.world
	wolf.pos = at
	wolf.kind = kind
	main.entities.add_child(wolf)
	main.wolves.append(wolf)
	return wolf


## Stand beside a cell (on walkable ground), facing it.
func _stand_by(cell: Vector2i) -> void:
	var w = main.world
	var c: Vector2 = w.cell_center(cell)
	for off in [Vector2(0, 14), Vector2(14, 0), Vector2(-14, 0), Vector2(0, -14)]:
		if w.is_walkable(c + off):
			bench._go(c + off)
			main.player.facing = -off.normalized()
			return
	bench._go(c + Vector2(0, 14))


func _moment(m: String) -> void:
	var p = main.player
	p.health = 100.0
	match m:
		"hit", "kill":
			bench._go(_start)
			p.facing = Vector2.UP
			var wolf = _wolf(_start + Vector2(0, -18))
			if m == "kill":
				wolf.hp = 1
			main.attack_cooldown = 0.0
			main._attack()
		"bitten":
			bench._go(_start)
			p.armour_tier = 0
			p.armour = true
			p.armour_on = true
			var wolf = _wolf(_start + Vector2(30, -10))
			main._hurt(wolf.bite * (1.0 - p.armour_reduction()), "wolves", wolf.pos)
			if p.armour_reduction() > 0.0 and hud.feedback_on():
				hud.feedback_float("armour %d" % int(round(wolf.bite * p.armour_reduction())),
					p.position + Vector3(0.5, 1.6, 0), Color(0.72, 0.78, 0.84), "cuirass", 13)
			hud.flash()
		"low_health":
			bench._go(_start)
			p.health = 18.0
		"prompt_tree":
			_tree = _find("tree")   # (the gathering fells trees as it goes)
			_stand_by(_tree)
		"prompt_fire":
			bench._go(_fire_at + Vector2(0, 18))
			p.facing = Vector2.UP
		"gather":
			_tree = _find("tree")
			_stand_by(_tree)
			for i in 3:
				main.action_cooldown = 0.0
				main._interact()
				for k in 4:
					await process_frame
		"messages":
			bench._go(_start)
			for t in ["You build a campfire. If you fall, you'll wake here.", "A torch needs 1 wood.", "A torch needs 1 wood.",
					"A torch needs 1 wood.", "Marcus Valerius has fallen.", "You eat a handful of berries."]:
				hud.toast(t)
				for k in 2:
					await process_frame
	# Combat moments are caught as they happen: the layer's timers are held for
	# the picture (a hit marker lasts a fifth of a second, a few frames here).
	if m in ["hit", "kill", "bitten"] and hud.feedback_on():
		hud._feedback.set_process(false)
	for i in (1 if m in ["hit", "kill", "bitten"] else 6):
		main.clock = main.DAY_LENGTH * 0.3
		main._update_hint()
		main._refresh_hud()
		await process_frame


## Let everything fade before the next moment.
func _settle() -> void:
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	main.player.health = 100.0
	main._refresh_hud()
	for i in 4:
		await process_frame
	if hud.feedback_on():
		var f = hud._feedback
		f._floats.clear()
		f._marks.clear()
		f._arrows.clear()
		f._notes.clear()
		f.queue_redraw()
	else:
		for c in hud._toasts.get_children():
			c.queue_free()
	hud._vignette_alpha = 0.0
	await process_frame


func _layout(name: String) -> void:
	var vp: Rect2 = hud._root.get_viewport_rect()
	var boxes: Dictionary = hud.layout_boxes()
	if not hud.feedback_on():
		print("FEEDBACK_LAYOUT ", name, " viewport ", vp.size, " classic hint '", hud._hint_label.text, "' toasts ", hud._toasts.get_child_count())
		return
	var f = hud._feedback
	var notes_box := Rect2()
	var y: float = f.notice_rect.end.y - f._notes.size() * 34.0
	if not f._notes.is_empty():
		notes_box = Rect2(f.notice_rect.position.x, y, f.notice_rect.size.x, f.notice_rect.end.y - y)
	var over := []
	for k in ["status", "_hotbar", "minimap"]:
		if boxes.has(k) and not notes_box.has_area() == false and (boxes[k] as Rect2).intersects(notes_box):
			over.append(k)
	print("FEEDBACK_LAYOUT ", name, " viewport ", vp.size, " notes ", f._notes.size(), " box ", notes_box, " on_screen ", notes_box.size == Vector2.ZERO or vp.encloses(notes_box),
		" overlapping ", over, " prompt ", f._prompt_shown, " floats ", f._floats.size(), " marks ", f._marks.size())


## The same actions in either mode give the same numbers (feedback changes none).
func _values() -> void:
	var p = main.player
	bench._go(_start)
	p.facing = Vector2.UP
	p.health = 100.0
	p.inventory = {}
	main.rng.seed = 777
	var wolf = _wolf(_start + Vector2(0, -18), "timber")
	var hp0: float = wolf.hp
	main.attack_cooldown = 0.0
	main._attack()
	var hp1: float = wolf.hp
	main._hurt(7.0, "wolves", wolf.pos)
	_stand_by(_tree)
	main.action_cooldown = 0.0
	_tree = _find("tree")
	_stand_by(_tree)
	main._interact()
	var out := {"wolf_hp_before": hp0, "wolf_hp_after": hp1, "attack_cooldown": snappedf(main.attack_cooldown, 0.001),
		"player_health": snappedf(p.health, 0.001), "stamina": snappedf(p.stamina, 0.001), "inventory": p.inventory.duplicate(),
		"last_damage": main.last_damage}
	print("FEEDBACK_VALUES ", JSON.stringify(out))
	await _settle()


func _dc() -> int:
	var d := []
	for i in 3:
		await process_frame
	for i in 3:
		await process_frame
		d.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	d.sort()
	return d[1]


func _perf() -> void:
	var perf := {}
	for m in ["hit", "bitten", "prompt_tree", "gather", "messages"]:
		await _moment(m)
		var row := {"frame_draw_calls": await _dc()}
		if hud.feedback_on():
			var f = hud._feedback
			# Keep the moment showing while measuring (its timers paused).
			f.set_process(false)
			var diffs := []
			for k in 3:
				f.visible = true
				var on := await _dc()
				f.visible = false
				var off := await _dc()
				diffs.append(on - off)
			f.visible = true
			diffs.sort()
			row["layer_draw_calls"] = diffs[1]
			f.set_process(true)
		perf[m] = row
		await _settle()
	if hud.feedback_on():
		# With nothing to show, the layer stops working.
		hud.feedback_prompt("", Vector3.INF)
		bench._go(_start + Vector2(400, 400))
		for i in 30:
			await process_frame
		perf["idle_processing"] = hud._feedback.is_processing()
		var d0: int = hud._feedback.draws
		for i in 30:
			await process_frame
		perf["idle_redraws_in_30_frames"] = hud._feedback.draws - d0
	print("FEEDBACK_PERF ", JSON.stringify(perf))


# ---------- Real keys ----------

func _input_test() -> void:
	var res := {}
	var f = hud._feedback
	var p = main.player
	# E at a tree: the prompt shows; a press gathers; the gain rises and adds up.
	_tree = _find("tree")
	_stand_by(_tree)
	for i in 4:
		main._update_hint()
		await process_frame
	res["prompt_at_tree"] = f._prompt_shown and str(f._prompt.get("key", "")) == "E" and hud._hint_label.text == ""
	var wood0: int = p.count("wood")
	await _key(KEY_E)
	main.action_cooldown = 0.0
	await _key(KEY_E)
	var got: int = p.count("wood") - wood0
	var note = f._notes.filter(func(n): return n["item"] == "wood")
	res["gather_by_key_adds_up"] = got > 0 and not note.is_empty() and int(note[0]["amount"]) == got and not f._floats.is_empty()
	# Walk away: the prompt goes.
	bench._go(_start + Vector2(400, 400))
	for i in 4:
		main._update_hint()
		await process_frame
	res["prompt_hides_out_of_reach"] = not f._prompt_shown or f._prompt.get("label", "") != "Chop tree"
	# An attack at a wolf (the left mouse button; Space was the attack key
	# before jumping took it): a hit marker and its number.
	bench._go(_start)
	p.facing = Vector2.UP
	var wolf = _wolf(_start + Vector2(0, -18))
	var hp0: float = wolf.hp
	main.attack_cooldown = 0.0
	var shown0: int = f.marks_shown
	await _action("attack")
	res["space_hit_marks"] = wolf.hp < hp0 and f.marks_shown == shown0 + 1
	# Repeats count up; at most five cards.
	f._notes.clear()
	for i in 4:
		hud.toast("A torch needs 1 wood.")
	for t in ["one", "two", "three", "four", "five", "six"]:
		hud.toast("News %s." % t)
	res["repeats_counted"] = f._notes.filter(func(n): return str(n["text"]) == "A torch needs 1 wood.").size() <= 1
	res["at_most_five"] = f._notes.size() <= 5
	# Kinds by the words.
	res["kinds"] = hud.note_kind("A torch needs 1 wood.") == "warning" and hud.note_kind("Marcus Valerius has fallen.") == "danger" \
		and hud.note_kind("You build a campfire.") == "success" and hud.note_kind("+20 Wood") == "item"
	# Low health: one warning, not repeated at once.
	f._notes.clear()
	hud._low_noted_at = -100.0
	p.health = 18.0
	main._refresh_hud()
	await process_frame
	p.health = 60.0
	main._refresh_hud()
	p.health = 18.0
	main._refresh_hud()
	res["low_health_once"] = f._notes.filter(func(n): return str(n["text"]).begins_with("Badly hurt")).size() == 1 \
		and int(f._notes.filter(func(n): return str(n["text"]).begins_with("Badly hurt"))[0]["count"]) == 1
	p.health = 100.0
	main._refresh_hud()
	print("FEEDBACK_INPUT ", JSON.stringify(res))


## Presses and releases an input action (as its key or mouse button would).
func _action(action: String) -> void:
	var a := InputEventAction.new()
	a.action = action
	a.pressed = true
	root.push_input(a)
	await process_frame
	var u := a.duplicate() as InputEventAction
	u.pressed = false
	root.push_input(u)
	for i in 3:
		await process_frame


func _key(code: int) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.pressed = true
	root.push_input(k)
	await process_frame
	var u := k.duplicate() as InputEventKey
	u.pressed = false
	root.push_input(u)
	for i in 3:
		await process_frame
