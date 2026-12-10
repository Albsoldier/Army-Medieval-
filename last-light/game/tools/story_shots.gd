## Phase 16A (GRAPHICS_PHASE_16A_MAIN_STORYLINE.md): the storyline on screen.
##   card_prologue, card_ch4, card_ch6_end   chapter cards (12E's layer)
##   log_ch5, log_ch5_<w>x<h>                the Quest log, chapter V under way
##   briefing_ch5                            its briefing
##   story_book                              "The story so far"
##   log_ch5_story0                          the same Quest log with ?story=0
## Images go to $SHOT_DIR. Prints STORY_SHOT and STORY_SHOTS_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Quests = preload("res://scripts/quests.gd")
const Story = preload("res://scripts/story.gd")
const Progression = preload("res://scripts/progression.gd")

var main: Node
var bench
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("story_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(2400.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("STORY_SHOT ", name)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("STORY_SHOTS_FAILED")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	main.rng.seed = 20261219
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	main.wolf_spawn_timer = 1e9
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	main.home = spots["village"]
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	main.hud._help.visible = false
	root.get_window().size = Vector2i(1280, 720)
	var off: bool = not main.use_story
	# A new game's first cards.
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.story = Story.new()
	main._resumed = false
	main._begin_run()
	if not off:
		await _frames(40)
		await _snap("card_prologue")
	# Chapter V under way (I-IV done), as a save brings it.
	var places := {}
	for dd in main.world.pois:
		places[str(dd["id"])] = true
	var camps := {}
	for c in main.camps:
		camps[str(c["id"])] = true
	main.quests = Quests.from_dict({"done": ["ashes_of_the_watch", "wreckers_tide", "the_last_light"], "claimed": ["ashes_of_the_watch", "wreckers_tide", "the_last_light"]}, places, camps)
	main.quests.state_fn = main._obj_state
	main.prog = Progression.from_dict({"level": 9})
	main._apply_progression()
	if main.hud._rewards_layer:
		main.hud._rewards_layer._queue.clear()
		main.hud._rewards_layer._next()
	main._quest_start_main()   # chapter IV
	if not off:
		await _frames(40)
		await _snap("card_ch4")
	main.quests.done["keepers_ledger"] = true
	main.quests.claimed["keepers_ledger"] = true
	main.quests.active.erase("keepers_ledger")
	main.story.ended["ch4"] = true
	main._quest_start_main()   # chapter V
	if main.hud._rewards_layer:
		main.hud._rewards_layer._queue.clear()
		main.hud._rewards_layer._next()
	main.quests.active["the_red_sail"]["stage"] = 2
	main.quests.active["the_red_sail"]["progress"] = [0]
	var e := InputEventAction.new()
	e.action = "quests"
	e.pressed = true
	main._unhandled_input(e)
	var v = main.hud._char_view
	if v != null:
		v.qchosen = "the_red_sail"
		v.queue_redraw()
	await _frames(8)
	await _snap("log_ch5" + ("_story0" if off else ""))
	if not off:
		for sz in [Vector2i(1920, 1080), Vector2i(844, 390)]:
			root.get_window().size = sz
			await _frames(8)
			await _snap("log_ch5_%dx%d" % [sz.x, sz.y])
		root.get_window().size = Vector2i(1280, 720)
		await _frames(4)
		main._story_briefing("the_red_sail")
		await _frames(8)
		await _snap("briefing_ch5")
		main.hud._choose(0)
		main._story_book()
		await _frames(8)
		await _snap("story_book")
		for pg in [1, 2]:
			main.hud._choose(1)   # Next
			await _frames(8)
			await _snap("story_book_%d" % pg)
		main.hud._choose(0)
		main.hud.close_character()
		# The finale's ending card.
		main.quests.done["the_red_sail"] = true
		main.quests.active.erase("the_red_sail")
		main.story.names["ch6"] = {"place": "", "camp": ""}
		main._story_card("ch6", true)
		await _frames(40)
		await _snap("card_ch6_end")
	print("STORY_SHOTS_DONE")
	quit(0)
