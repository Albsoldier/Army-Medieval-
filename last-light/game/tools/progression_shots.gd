## Phase 12A (GRAPHICS_PHASE_12A_PLAYER_PROGRESSION.md): the character screen's
## Progression page (and the Character page's level line) at desktop, tablet
## and phone sizes, in four states:
##   fresh   level 1, nothing learned (as a save from before 12A loads)
##   early   level 3, Quick Hands 1, a point to spend (Combat)
##   mid     level 8, several skills, asking to confirm a point (Gathering)
##   late    level 14, many skills, a mastered one chosen (Combat)
## With --progression=0: the Character page only, as in 8C.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/progression_shots.gd [-- --progression=0]
## Images go to $SHOT_DIR (default: user://progression_shots) as <state>_<page>_<w>x<h>.png.
## Prints PROG_LAYOUT (the screen on screen, its scale), PROG_PERF, PROG_SHOTS_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1366, 768), Vector2i(1024, 768),
	Vector2i(844, 390), Vector2i(768, 1024), Vector2i(390, 844)]

var main: Node
var bench
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("progression_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("PROG_SHOTS_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	main.rng.seed = 20261207
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	var p = main.player
	p.spear_tier = 1
	p.has_axe = true
	p.has_pickaxe = true
	p.armour_tier = 0
	p.armour_on = true
	p.equipped = "spear"
	var sizes: Array = SIZES
	var only := ""
	if OS.get_cmdline_user_args().has("--measure-only"):
		sizes = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sizes="):
			sizes = Array(a.trim_prefix("--sizes=").split(",")).map(func(t): return Vector2i(int(t.split("x")[0]), int(t.split("x")[1])))
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	for sz in sizes:
		root.get_window().size = sz
		for i in 4:
			await process_frame
		for st in ["fresh", "early", "mid", "late"]:
			if only != "" and not st in only.split(","):
				continue
			if not main.use_progression and st != "fresh":
				continue
			_set_state(st)
			for pg in ["character", "progression"]:
				if pg == "progression" and not main.use_progression:
					continue
				if pg == "character" and st in ["mid", "late"] and sz != Vector2i(1280, 720):
					continue   # (the character page changes only by its level line)
				_open(st, pg)
				for i in 6:
					main.clock = main.DAY_LENGTH * 0.3
					await process_frame
				await RenderingServer.frame_post_draw
				var name := "%s_%s_%dx%d" % [st, pg, sz.x, sz.y]
				root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
				_check_layout(name)
				main.hud.close_character()
	await _measure()
	print("PROG_SHOTS_DONE")
	quit(0)


## A progression state, as a save would bring it (through Progression.from_dict).
func _set_state(st: String) -> void:
	var d := {}
	match st:
		"early":
			d = {"level": 3, "xp": 120, "ranks": {"quick_hands": 1}, "day": main.day, "today": {"gathering": 64, "combat": 30},
				"totals": {"gathering": 210, "combat": 96, "crafting": 44, "exploration": 60, "survival": 20}}
		"mid":
			d = {"level": 8, "xp": 610, "ranks": {"quick_hands": 2, "woodcutter": 2, "endurance": 1, "keen_eye": 1}, "day": main.day,
				"today": {"gathering": 150, "crafting": 36, "building": 58, "combat": 120},
				"totals": {"gathering": 1680, "combat": 1150, "crafting": 640, "building": 820, "exploration": 390, "survival": 140}}
		"late":
			d = {"level": 14, "xp": 1500, "ranks": {"quick_hands": 3, "thick_skin": 2, "woodcutter": 3, "endurance": 1, "hardy": 1},
				"day": main.day, "today": {"gathering": 40, "combat": 250},
				"totals": {"gathering": 5600, "combat": 4980, "crafting": 1920, "building": 2300, "exploration": 1210, "survival": 600}}
	main.prog = Progression.from_dict(d)
	main._apply_progression()


func _open(st: String, pg: String) -> void:
	var e := InputEventAction.new()
	e.action = "character"
	e.pressed = true
	main._unhandled_input(e)
	var v = main.hud._char_view
	if v == null:
		return
	v.show_page(pg)
	match st:
		"fresh", "early":
			v.category = "combat"
			v.chosen = "quick_hands" if st == "early" else "thick_skin"
		"mid":
			v.category = "gathering"
			v.chosen = "quarryman"
			v.confirming = true
		"late":
			v.category = "combat"
			v.chosen = "quick_hands"
	v.queue_redraw()


func _check_layout(name: String) -> void:
	var hud = main.hud
	var vp: Rect2 = hud._root.get_viewport_rect()
	if hud._char_view == null or not hud.is_character_open():
		print("PROG_LAYOUT ", name, " no character screen")
		return
	var r: Rect2 = hud._char_view.get_global_rect()
	var k: float = hud._char_view.scale.x
	var on_px: float = 560.0 * k * root.get_window().size.y / vp.size.y   # the screen's height in real pixels
	print("PROG_LAYOUT ", name, " viewport ", vp.size, " panel ", r, " scale ", snappedf(k, 0.01), " on_screen ", vp.grow(1.0).encloses(r),
		" panel_px_high ", int(on_px), " text12_px ", snappedf(12.0 * on_px / 560.0, 0.1))


## Draw calls and frame time with each page open (the game paused behind it), at 1280x720.
func _measure() -> void:
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	_set_state("late")
	var closed := await _info(20)
	var out := {"frame_ms_closed": closed[1], "draw_calls_closed": closed[0]}
	for pg in (["character", "progression"] if main.use_progression else ["character"]):
		_open("late", pg)
		for i in 3:
			await process_frame
		var d0: int = main.hud._char_view.draws
		var opened := await _info(20)
		out["frame_ms_open_" + pg] = opened[1]
		out["draw_calls_open_" + pg] = opened[0]
		out["redraws_in_20_frames_" + pg] = main.hud._char_view.draws - d0
		main.hud.close_character()
		for i in 3:
			await process_frame
	print("PROG_PERF ", JSON.stringify(out))


func _info(n: int) -> Array:
	var dc := []
	var ms := []
	var last := Time.get_ticks_usec()
	for i in n:
		await process_frame
		var now := Time.get_ticks_usec()
		ms.append((now - last) / 1000.0)
		last = now
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	dc.sort()
	ms.sort()
	return [dc[dc.size() / 2], snappedf(ms[ms.size() / 2], 0.1)]
