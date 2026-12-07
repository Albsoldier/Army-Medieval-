## Phase 12C (GRAPHICS_PHASE_12C_QUESTS_MISSIONS.md): the Quest log (L), the
## island map's quest markers (M) and the village panel's quest buttons, at
## desktop, tablet and phone sizes, in three states:
##   fresh   the story's first chapter just begun (its place marked)
##   mid     chapter 2 at "clear the camp"; side quests: firewood waiting to be
##           handed over (tracked), a cave under way, lost cargo done (reward
##           waiting), a hunt failed
##   late    chapter 3 under way, two chapters and three side quests done
## With --quests=0: no Quest log, no markers, no quest buttons.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/quests_shots.gd [-- --quests=0]
## Images go to $SHOT_DIR (default: user://quests_shots).
## Prints QUEST_LAYOUT, QUEST_MARKERS, QUEST_PERF, QUEST_SHOTS_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const Quests = preload("res://scripts/quests.gd")
const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1366, 768), Vector2i(1024, 768),
	Vector2i(844, 390), Vector2i(768, 1024), Vector2i(390, 844)]

var main: Node
var bench
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("quests_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("QUEST_SHOTS_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	main.rng.seed = 20261209
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	main.home = spots["village"]
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	var p = main.player
	p.spear_tier = 1
	p.has_axe = true
	p.has_pickaxe = true
	p.equipped = "spear"
	p.inventory["wood"] = 52
	var sizes: Array = SIZES
	var measure_only := OS.get_cmdline_user_args().has("--measure-only")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sizes="):
			sizes = Array(a.trim_prefix("--sizes=").split(",")).map(func(t): return Vector2i(int(t.split("x")[0]), int(t.split("x")[1])))
	if measure_only:
		sizes = []
	for sz in sizes:
		root.get_window().size = sz
		for i in 4:
			await process_frame
		for st in ["fresh", "mid", "late"]:
			_set_state(st)
			if main.use_quests:
				await _shot_log(st, sz)
			if sz in [Vector2i(1280, 720), Vector2i(844, 390)] and st != "late":
				await _shot_map(st, sz)
			if sz == Vector2i(1280, 720) and st == "mid":
				await _shot_village(sz)
	await _measure()
	print("QUEST_SHOTS_DONE")
	quit(0)


func _place(type: String) -> String:
	return main._quest_place(type, main.home, "")


## A quest state, as a save would bring it (through Quests.from_dict, with this island's places and camps).
func _set_state(st: String) -> void:
	var ruins := _place("ruins")
	var wreck := _place("shipwreck")
	var light := _place("lighthouse")
	var cave := _place("cave")
	var camp: String = main._quest_camp(main._place_pos(wreck))
	var names: Array = main.settlers.map(func(s): return s.settler_name)
	var n0: String = names[0] if names.size() > 0 else "Aldo"
	var n1: String = names[1] if names.size() > 1 else "Maud"
	var d := {}
	var lvl := 1
	match st:
		"fresh":
			d = {"active": {"ashes_of_the_watch": {"stage": 0, "progress": [0], "place": ruins}}}
		"mid":
			d = {"done": ["ashes_of_the_watch", "lost_cargo"], "claimed": ["ashes_of_the_watch"], "failed": {"hunters_due": 1},
				"active": {"wreckers_tide": {"stage": 2, "progress": [0], "place": wreck, "camp": camp},
					"firewood": {"stage": 1, "progress": [0], "giver": n0, "day": 3},
					"cave_echoes": {"stage": 0, "progress": [0], "place": cave, "giver": n1, "day": 4}},
				"tracked": "firewood"}
			lvl = 5
		"late":
			d = {"done": ["ashes_of_the_watch", "wreckers_tide", "lost_cargo", "firewood", "stone_for_walls"],
				"claimed": ["ashes_of_the_watch", "wreckers_tide", "lost_cargo", "firewood"],
				"active": {"the_last_light": {"stage": 2, "progress": [4], "place": light}}}
			lvl = 10
	var places := {}
	for dd in main.world.pois:
		places[str(dd["id"])] = true
	var camps := {}
	for c in main.camps:
		camps[str(c["id"])] = true
	main.quests = Quests.from_dict(d, places, camps)
	main.quests.state_fn = main._obj_state
	main._quest_markers_changed()
	main.prog = Progression.from_dict({"level": lvl})
	main._apply_progression()


func _shot_log(st: String, sz: Vector2i) -> void:
	var e := InputEventAction.new()
	e.action = "quests"
	e.pressed = true
	main._unhandled_input(e)
	var v = main.hud._char_view
	if v == null or not main.hud.is_character_open():
		print("QUEST_LAYOUT %s no Quest log" % st)
		return
	v.qchosen = {"fresh": "ashes_of_the_watch", "mid": "firewood", "late": "the_last_light"}[st]
	v.queue_redraw()
	for i in 6:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame
	await RenderingServer.frame_post_draw
	var name := "%s_log_%dx%d" % [st, sz.x, sz.y]
	root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	var vp: Rect2 = main.hud._root.get_viewport_rect()
	var r: Rect2 = v.get_global_rect()
	var k: float = v.scale.x
	var on_px: float = 560.0 * k * root.get_window().size.y / vp.size.y
	print("QUEST_LAYOUT ", name, " scale ", snappedf(k, 0.01), " on_screen ", vp.grow(1.0).encloses(r), " text12_px ", snappedf(12.0 * on_px / 560.0, 0.1))
	if st == "mid" and sz == Vector2i(1280, 720):
		v.qchosen = "lost_cargo"
		v.queue_redraw()
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_dir.path_join("mid_log_claim_%dx%d.png" % [sz.x, sz.y]))
		v.qchosen = "wreckers_tide"
		v.queue_redraw()
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_dir.path_join("mid_log_main_%dx%d.png" % [sz.x, sz.y]))
	main.hud.close_character()


func _shot_map(st: String, sz: Vector2i) -> void:
	var items: Array = main._map_markers()["items"].filter(func(it): return it[0] == "quest")
	print("QUEST_MARKERS %s %s" % [st, str(items.map(func(it): return [it[2], Vector2i(it[1])]))])
	main.hud.toggle_map()
	for i in 6:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join("%s_map_%dx%d.png" % [st, sz.x, sz.y]))
	main.hud.toggle_map()


func _shot_village(sz: Vector2i) -> void:
	main._open_village()
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join("mid_village_%dx%d.png" % [sz.x, sz.y]))
	if main.hud._panel_view:
		print("QUEST_VILLAGE buttons %s" % str(main.hud._panel_view.actions()))
	main.hud.close_inventory()


## Draw calls and redraws with the Quest log open, at 1280x720 (the game paused behind it).
func _measure() -> void:
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	_set_state("mid")
	var closed := await _info(20)
	var out := {"draw_calls_closed": closed[0]}
	var pages := ["character", "quests"] if main.use_quests else ["character"]
	for pg in pages:
		var e := InputEventAction.new()
		e.action = "character"
		e.pressed = true
		main._unhandled_input(e)
		main.hud._char_view.show_page(pg)
		for i in 3:
			await process_frame
		var d0: int = main.hud._char_view.draws
		var opened := await _info(20)
		out["draw_calls_open_" + pg] = opened[0]
		out["redraws_in_20_frames_" + pg] = main.hud._char_view.draws - d0
		main.hud.close_character()
		for i in 3:
			await process_frame
	# The markers' cost: building the map's marker list, with and without quests.
	var t0 := Time.get_ticks_usec()
	for i in 200:
		main._map_markers()
	out["map_markers_us_each"] = snappedf((Time.get_ticks_usec() - t0) / 200.0, 0.1)
	print("QUEST_PERF ", JSON.stringify(out))


func _info(n: int) -> Array:
	var dc := []
	for i in n:
		await process_frame
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	dc.sort()
	return [dc[dc.size() / 2]]
