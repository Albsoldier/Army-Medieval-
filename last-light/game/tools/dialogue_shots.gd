## Phase 16C (GRAPHICS_PHASE_16C_NPC_DIALOGUE.md): conversations on screen.
##   talk_hint           E: talk to … over a settler
##   settler_first       meeting a settler (live portrait, answers)
##   settler_offer       their request, with what each answer does
##   settler_handover    handing over what was asked (and short of it)
##   steward_story       the steward on the chapter under way
##   ask_factions        what do you know about…
##   captain_advice      the captain
##   settler_first_<w>x<h>   other screen sizes (1920x1080, phone 844x390)
## Images go to $SHOT_DIR. Prints DLG_SHOT and DLG_SHOTS_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Quests = preload("res://scripts/quests.gd")
const Dialogue = preload("res://scripts/dialogue.gd")

var main: Node
var bench
var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("dialogue_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(2400.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.35
		await process_frame


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	print("DLG_SHOT ", name)


func _pick(prefix: String) -> void:
	var ch: Array = main._talk.choices()
	for i in ch.size():
		if str(ch[i]["text"]).begins_with(prefix):
			main._on_talk_action("choose:%d" % i)
			return


func _shown() -> void:
	if main.hud._talk_view:
		main.hud._talk_view.reveal_all()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("DLG_SHOTS_FAILED")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	main.rng.seed = 20261220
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
	main.started = true
	main.hud._help.visible = false
	root.get_window().size = Vector2i(1280, 720)
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.dialogue = Dialogue.new()
	main._quest_start_main()
	await _frames(10)
	# A settler (not the steward) on open ground near the village, you in front.
	var st = main.settlers[1] if main.settlers.size() > 1 else main.settlers[0]
	var open: Vector2 = spots["empty"]   # (open ground: no building nearer than the settler)
	st.pos = open
	main.player.pos = open + Vector2(-6, 14)
	main.player.facing = (st.pos - main.player.pos).normalized()
	main.zoom = 0.7
	main.cam_yaw = 0.2
	for i in 20:   # (held there: left alone, they'd walk back to the village)
		st.pos = open
		st.facing = Vector2(0, 1)
		await _frames(1)
	await _snap("talk_hint")
	st.pos = open
	main.action_cooldown = 0.0
	main._interact()
	await _frames(6)
	await _snap("settler_first_typing")
	_shown()
	await _frames(4)
	await _snap("settler_first")
	for sz in [Vector2i(1920, 1080), Vector2i(844, 390)]:
		root.get_window().size = sz
		await _frames(6)
		_shown()
		await _frames(2)
		await _snap("settler_first_%dx%d" % [sz.x, sz.y])
	root.get_window().size = Vector2i(1280, 720)
	await _frames(4)
	_pick("Is there anything I can do")
	await _frames(2)
	_shown()
	await _frames(2)
	await _snap("settler_offer")
	_pick("I'll do it")
	_shown()
	await _frames(2)
	main._on_talk_action("end")
	# The hand-over (firewood at its delivery stage, a little short).
	main.quests.start("firewood", "", "", st.settler_name, main.day)
	main.quests.active["firewood"]["stage"] = 1
	main.player.inventory["wood"] = 52
	st.pos = open
	main._talk_start(st)
	await _frames(2)
	_shown()
	await _frames(2)
	await _snap("settler_handover")
	main._on_talk_action("end")
	# The steward on the story.
	var stw = main._steward()
	stw.pos = open + Vector2(20, 0)
	main.player.pos = stw.pos + Vector2(0, 14)
	main.player.facing = Vector2(0, -1)
	main.action_cooldown = 0.0
	await _frames(4)
	main._talk_start(stw)
	_pick("What's on your mind")
	await _frames(2)
	_shown()
	await _frames(3)
	await _snap("steward_story")
	main._on_talk_action("choose:0")
	_pick("What do you know about")
	await _frames(2)
	_shown()
	await _frames(2)
	await _snap("ask_factions")
	main._on_talk_action("end")
	# The captain.
	var cap = main._spawn_soldier(open + Vector2(-20, 0), -1.0, "follow", main.home, "legionary")
	cap.kills = 12
	main.player.pos = cap.pos + Vector2(0, 14)
	main.player.facing = Vector2(0, -1)
	await _frames(6)
	main._talk_start(cap)
	_pick("What's your advice")
	await _frames(2)
	_shown()
	await _frames(3)
	await _snap("captain_advice")
	main._on_talk_action("end")
	print("DLG_SHOTS_DONE")
	quit(0)
