## Phase 12B (GRAPHICS_PHASE_12B_OBJECTIVES_MILESTONES.md): the Journal (J)
## at desktop, tablet and phone sizes, in four states:
##   fresh   a new game: the first main objective open, nothing done
##   early   first objective done (its reward waiting), wood and stone under way
##   mid     five main objectives done and claimed, optional ones done, milestones (list)
##   late    the path almost done, many milestones reached
## With --objectives=0: no Journal (the character screen as in 12A).
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/objectives_shots.gd [-- --objectives=0]
## Images go to $SHOT_DIR (default: user://objectives_shots) as <state>_<view>_<w>x<h>.png.
## Prints OBJ_LAYOUT, OBJ_PERF, OBJ_SHOTS_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const Objectives = preload("res://scripts/objectives.gd")
const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1366, 768), Vector2i(1024, 768),
	Vector2i(844, 390), Vector2i(768, 1024), Vector2i(390, 844)]

var main: Node
var bench
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("objectives_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("OBJ_SHOTS_FAILED the game didn't load (a script error above)")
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
			if not main.use_objectives and st != "fresh":
				continue
			_set_state(st)
			for pg in ["character", "journal"]:
				if pg == "journal" and not main.use_objectives:
					continue
				if pg == "character" and (st != "early" or sz != Vector2i(1280, 720)):
					continue   # (the character page shows only the Journal tab)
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
	print("OBJ_SHOTS_DONE")
	quit(0)


## An objectives state, as a save would bring it (through Objectives.from_dict),
## with progression at a matching level.
func _set_state(st: String) -> void:
	var d := {}
	var pl := 1
	match st:
		"early":
			d = {"done": ["first_light"], "progress": {"against_the_dark": [1, 0], "forager": [12], "wolf_hunter": [2]},
				"stats": {"wood": 64, "stone": 22, "kills": 2, "nights": 1}}
			pl = 2
		"mid":
			d = {"done": ["first_light", "against_the_dark", "a_place_to_work", "shelter", "know_the_island", "forager", "keepers_light", "smoke_and_salt"],
				"claimed": ["first_light", "against_the_dark", "a_place_to_work", "shelter", "know_the_island", "forager"],
				"progress": {"wolf_hunter": [4], "deep_seams": [7], "harvest_home": [1]},
				"stats": {"wood": 1340, "stone": 610, "built": 26, "places": 8, "kills": 41, "camps": 0, "nights": 7, "settlers": 0, "army": 2},
				"ms": {"woodsman": 2, "stonecutter": 1, "builder": 1, "explorer": 1}}
			pl = 6
		"late":
			d = {"done": ["first_light", "against_the_dark", "a_place_to_work", "shelter", "know_the_island", "iron_and_fire", "hold_the_line", "raider_hunt", "a_village",
					"forager", "keepers_light", "smoke_and_salt", "wolf_hunter", "deep_seams", "pilgrim", "watchtower", "harvest_home"],
				"claimed": ["first_light", "against_the_dark", "a_place_to_work", "shelter", "know_the_island", "iron_and_fire", "hold_the_line", "raider_hunt",
					"forager", "keepers_light", "smoke_and_salt", "wolf_hunter", "deep_seams", "pilgrim"],
				"progress": {"gold_seeker": [3]},
				"stats": {"wood": 8800, "stone": 3100, "built": 74, "places": 22, "kills": 236, "camps": 3, "nights": 9, "settlers": 7, "army": 18},
				"ms": {"woodsman": 3, "stonecutter": 3, "builder": 3, "explorer": 2, "slayer": 3, "camp_breaker": 2, "survivor": 1, "founder": 2, "warlord": 2}}
			pl = 11
	main.obj = Objectives.from_dict(d)
	main.obj.state_fn = func(_t, _k): return 0   # (the saved state only, for the pictures)
	main.prog = Progression.from_dict({"level": pl})
	main._apply_progression()


func _open(st: String, pg: String) -> void:
	var e := InputEventAction.new()
	e.action = "journal" if pg == "journal" else "character"
	e.pressed = true
	main._unhandled_input(e)
	var v = main.hud._char_view
	if v == null:
		return
	v.show_page(pg)
	v.jlist = "milestones" if st in ["mid", "late"] else "optional"
	v.jchosen = {"fresh": "obj:first_light", "early": "obj:first_light", "mid": "ms:woodsman", "late": "obj:a_village"}[st]
	v.queue_redraw()


func _check_layout(name: String) -> void:
	var hud = main.hud
	var vp: Rect2 = hud._root.get_viewport_rect()
	if hud._char_view == null or not hud.is_character_open():
		print("OBJ_LAYOUT ", name, " no character screen")
		return
	var r: Rect2 = hud._char_view.get_global_rect()
	var k: float = hud._char_view.scale.x
	var on_px: float = 560.0 * k * root.get_window().size.y / vp.size.y   # the screen's height in real pixels
	print("OBJ_LAYOUT ", name, " viewport ", vp.size, " panel ", r, " scale ", snappedf(k, 0.01), " on_screen ", vp.grow(1.0).encloses(r),
		" panel_px_high ", int(on_px), " text12_px ", snappedf(12.0 * on_px / 560.0, 0.1))


## Draw calls and frame time with each page open (the game paused behind it), at 1280x720.
func _measure() -> void:
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	_set_state("late")
	var closed := await _info(20)
	var out := {"frame_ms_closed": closed[1], "draw_calls_closed": closed[0]}
	for pg in (["character", "journal"] if main.use_objectives else ["character"]):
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
	print("OBJ_PERF ", JSON.stringify(out))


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
