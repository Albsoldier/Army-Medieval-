## Phase 12E (GRAPHICS_PHASE_12E_REWARDS_SYSTEM.md): the reward cards and the
## Rewards page, in a game part way through:
##   cards   a quest's reward, a place's finds, a level's supplies, an
##           achievement, and several at once (one card), each caught as it
##           holds on screen
##   page    the Rewards page (O): achievements, charts and the history, its
##           second page, and an older save's history ("before this record")
## Sizes: 1280x720, plus the page and a card at 1920x1080, 1024x768, 844x390
## (a phone) and 768x1024 (a tablet held upright).
## With --rewards=0: no cards or page; the Journal's claim says it in a notice.
## Images go to $SHOT_DIR. Prints REWARD_LAYOUT, REWARD_PERF, REWARD_SHOTS_DONE.
## --measure-only: only the measurements.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const Objectives = preload("res://scripts/objectives.gd")
const Quests = preload("res://scripts/quests.gd")
const Rewards = preload("res://scripts/rewards.gd")
const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1024, 768), Vector2i(844, 390), Vector2i(768, 1024)]

var main: Node
var bench
var _dir := ""
var _spot := Vector2.ZERO


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("rewards_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("REWARD_SHOTS_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	main.rng.seed = 20261213
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9
	_spot = spots["village"]
	bench._go(_spot)
	bench._build_village(_spot)
	main.home = _spot
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	main.clock = main.DAY_LENGTH * 0.3
	main.day = 6
	_fresh()
	var measure_only := OS.get_cmdline_user_args().has("--measure-only")
	if not measure_only:
		root.get_window().size = Vector2i(1280, 720)
		for i in 4:
			await process_frame
		if main.use_rewards:
			await _shot_cards()
			_play_some()
			await _shot_page("page", Vector2i(1280, 720))
			for sz in SIZES.slice(1):
				root.get_window().size = sz
				for i in 4:
					await process_frame
				await _shot_page("page", sz)
			root.get_window().size = Vector2i(1280, 720)
			for i in 4:
				await process_frame
			await _shot_page("page2", Vector2i(1280, 720), 1)
			await _shot_older()
		else:
			await _shot_off()
	await _measure()
	print("REWARD_SHOTS_DONE")
	quit(0)


func _fresh() -> void:
	main.prog = Progression.new()
	main.obj = Objectives.new()
	main.obj.state_fn = main._obj_state
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.rewards = Rewards.new()
	main.poi_found.clear()
	main.poi_looted.clear()
	main._apply_progression()
	main.started = true


func _hold() -> void:
	var layer = main.hud._rewards_layer
	if layer:
		layer._t = layer.IN + 0.6   # (caught as it holds, after sliding in)
		layer.queue_redraw()
	for i in 3:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame
	if layer:
		layer._t = layer.IN + 0.6
		layer.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw


func _snap(name: String) -> void:
	root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))


func _clear_cards() -> void:
	var layer = main.hud._rewards_layer
	if layer:
		layer._queue.clear()
		layer._card = {}
		layer.queue_redraw()


## Each kind of reward card, as it holds on screen.
func _shot_cards() -> void:
	var p = main.player
	# A quest's reward, claimed in the Quest log.
	main.quests.done["firewood"] = true
	main._claim_reward("quest:firewood")
	await _hold()
	_snap("card_quest_1280x720")
	_layout("card_quest_1280x720")
	_clear_cards()
	# A place's finds.
	var ruin: Dictionary = {}
	for d in main.world.pois:
		if d["type"] == "ruins":
			ruin = d
			break
	p.pos = main.world.cell_center(ruin["cell"]) + Vector2(30, 0)
	main._update_pois(1.0, true)
	var node = main.poi_nodes.get(ruin["id"])
	if node:
		main._use_poi(node)
		if main.hud._dialog_center.visible:
			main.hud._choose(0)
	await _hold()
	_snap("card_exploration_1280x720")
	_layout("card_exploration_1280x720")
	_clear_cards()
	bench._go(_spot)
	main.clock = main.DAY_LENGTH * 0.3
	# A level's supplies (level 3).
	while main.prog.level < 3:
		main._xp("survival", 50)
	main._rewards_check()
	_clear_cards()
	var lv: Array = main.rewards.history.filter(func(e): return e["k"] == "level:3")
	main.hud._rewards_layer._seen.erase("level:3")
	main.hud.reward_card(main._reward_card(lv[0]))
	await _hold()
	_snap("card_level_1280x720")
	_layout("card_level_1280x720")
	_clear_cards()
	# An achievement (Treasure Seeker).
	for kind in ["lighthouse", "shipwreck", "cave", "camp"]:
		main.poi_looted[kind + "-0"] = true
	for d in main.world.pois:
		if d["type"] == "hoard":
			main.poi_looted[d["id"]] = true
			break
	main._rewards_check()
	await _hold()
	_snap("card_achievement_1280x720")
	_layout("card_achievement_1280x720")
	_clear_cards()
	# Several at once (an older save catching up): one card.
	var entries := []
	for k in ["level:2", "level:3", "ach:treasure_seeker", "loot:" + ruin["id"]]:
		entries.append_array(main.rewards.history.filter(func(e): return e["k"] == k))
	main._show_reward_cards(entries)
	await _hold()
	_snap("card_several_1280x720")
	_layout("card_several_1280x720")
	_clear_cards()
	# A card on other screens.
	for sz in SIZES.slice(1):
		root.get_window().size = sz
		for i in 4:
			await process_frame
		main.hud._rewards_layer._seen.erase("ach:treasure_seeker")
		main.hud.reward_card(main._reward_card(main.rewards.history.filter(func(e): return e["k"] == "ach:treasure_seeker")[0]))
		await _hold()
		_snap("card_achievement_%dx%d" % [sz.x, sz.y])
		_layout("card_achievement_%dx%d" % [sz.x, sz.y])
		_clear_cards()
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame


## More of a game: objectives, a milestone, a chart, a skill mastered, levels.
func _play_some() -> void:
	for id in ["first_light", "against_the_dark", "a_place_to_work"]:
		main.obj.done[id] = true
		main._claim_reward("obj:" + id)
	main.obj.stats["wood"] = 600
	main._claim_reward("ms:woodsman")
	main._claim_reward("ms:woodsman")
	for d in main.world.pois:
		if d["type"] == "lighthouse":
			main.poi_found[d["id"]] = true
	while main.prog.level < 5:
		main._xp("survival", 100)
	main.prog.ranks["forager"] = 2
	main.rewards.stats["blocks"] = 31
	main._rewards_check()
	_clear_cards()


func _shot_page(name: String, sz: Vector2i, page := 0) -> void:
	var e := InputEventAction.new()
	e.action = "rewards"
	e.pressed = true
	main._unhandled_input(e)
	var v = main.hud._char_view
	if v == null or not main.hud.is_character_open():
		print("REWARD_LAYOUT %s no Rewards page" % name)
		return
	v.rpage = page
	v.queue_redraw()
	_clear_cards()
	for i in 8:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame
	await RenderingServer.frame_post_draw
	var shot := "%s_%dx%d" % [name, sz.x, sz.y]
	_snap(shot)
	var vp: Rect2 = main.hud._root.get_viewport_rect()
	var r: Rect2 = v.get_global_rect()
	var k: float = v.scale.x
	print("REWARD_LAYOUT ", shot, " scale ", snappedf(k, 0.01), " on_screen ", vp.grow(1.0).encloses(r),
		" text12_px ", snappedf(12.0 * k * root.get_window().size.y / vp.size.y, 0.1), " history ", main.rewards.history.size())
	main.hud.close_character()
	for i in 2:
		await process_frame


## A card's place: inside the screen.
func _layout(name: String) -> void:
	var layer = main.hud._rewards_layer
	if layer == null:
		return
	var vp: Rect2 = main.hud._root.get_viewport_rect()
	var c: Dictionary = layer.current()
	var lines := ceili((c.get("lines", []) as Array).size() / 2.0)
	var card := Rect2(layer.size.x * 0.5 - layer.W * 0.5, 112.0, layer.W, 84.0 + lines * 22.0)
	var xf: Transform2D = layer.get_global_transform()
	var on := vp.grow(1.0).encloses(Rect2(xf * card.position, card.size * xf.get_scale()))
	print("REWARD_LAYOUT ", name, " card_on_screen ", on, " title ", str(c.get("title", "")), " lines ", (c.get("lines", []) as Array).size())


## An older save: its earlier rewards listed, as "before this record".
func _shot_older() -> void:
	main.bench_mode = false
	main.save_game()
	var old: Dictionary = main._last_save.duplicate(true)
	old.erase("rewards")
	main._apply_save(old)
	main._rewards_check()
	main.bench_mode = true
	_clear_cards()
	await _shot_page("older_save", Vector2i(1280, 720))


## --rewards=0: the Journal's claim says it in a notice; no card, no page.
func _shot_off() -> void:
	main.obj.done["first_light"] = true
	main._claim_reward("obj:first_light")
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	_snap("off_claim_1280x720")
	var e := InputEventAction.new()
	e.action = "menu"
	e.pressed = true
	main._unhandled_input(e)
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	_snap("off_pause_1280x720")
	print("REWARD_OFF cards %s page %s" % [str(main.hud._rewards_layer != null), str(not (main._character_model().get("rewards", {}) as Dictionary).is_empty())])
	main.hud.hide_menu()
	for i in 3:
		await process_frame


## Draw calls and redraws (page open; a card showing; nothing showing), and
## the cost of the reward check and the page's data, at 1280x720.
func _measure() -> void:
	root.get_window().size = Vector2i(1280, 720)
	_clear_cards()
	for i in 4:
		await process_frame
	var out := {}
	out["draw_calls_idle"] = (await _info(20))[0]
	if main.use_rewards and main.hud._rewards_layer == null:
		main.hud.reward_card({"key": "warm", "title": "Warm", "type": "Test", "icon": "gold", "lines": [], "reason": ""})   # (the layer is made at the first card)
		_clear_cards()
		for i in 4:
			await process_frame
	var layer = main.hud._rewards_layer
	if layer:
		var d0: int = layer.draws
		for i in 20:
			await process_frame
		out["card_layer_redraws_idle_20_frames"] = layer.draws - d0
		main.hud.reward_card({"key": "measure", "title": "Measure", "type": "Test", "icon": "coin",
			"lines": [{"icon": "xp", "text": "+60 experience"}, {"icon": "gold", "text": "3 gold"}], "reason": "A card for the measurement"})
		layer._t = layer.IN + 0.5
		var d2: int = layer.draws
		out["draw_calls_card_showing"] = (await _info(20))[0]
		out["card_redraws_20_frames_showing"] = layer.draws - d2
		out["card_showing"] = not layer.current().is_empty()
		_clear_cards()
		for i in 60:
			await process_frame
		out["card_layer_processing_after"] = layer.is_processing()
	if main.use_rewards:
		var e := InputEventAction.new()
		e.action = "rewards"
		e.pressed = true
		main._unhandled_input(e)
		var v = main.hud._char_view
		for i in 3:
			await process_frame
		var d1: int = v.draws
		out["draw_calls_rewards_page"] = (await _info(20))[0]
		out["page_redraws_20_frames"] = v.draws - d1
		main.hud.close_character()
		for i in 3:
			await process_frame
	# The check (run on events, never per frame) and the page's data.
	var t0 := Time.get_ticks_usec()
	for i in 200:
		main._rewards_check()
	out["rewards_check_us"] = snappedf((Time.get_ticks_usec() - t0) / 200.0, 0.1)
	if main.use_rewards:
		t0 = Time.get_ticks_usec()
		for i in 50:
			main._rewards_model()
		out["rewards_model_us"] = snappedf((Time.get_ticks_usec() - t0) / 50.0, 0.1)
		out["save_bytes_rewards"] = JSON.stringify(main.rewards.to_dict()).length()
		out["history_entries"] = main.rewards.history.size()
	print("REWARD_PERF ", JSON.stringify(out))


func _info(n: int) -> Array:
	var dc := []
	for i in n:
		await process_frame
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	dc.sort()
	return [dc[dc.size() / 2]]
