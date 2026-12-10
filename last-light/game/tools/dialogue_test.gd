## Phase 16C (GRAPHICS_PHASE_16C_NPC_DIALOGUE.md): NPC dialogue, tested
## through the game's own paths (E to talk, the panel's answers, 12C's quests).
##   runner      lines, answers, going on, ending, an answer out of range; lines
##               not heard yet come first, then the same one for the same NPC
##   talk        E in front of a settler opens a conversation (the game waits);
##               first meeting, remembered; a building nearer keeps its own E
##   branches    every node of a settler's, the steward's, a soldier's and the
##               captain's conversation reached; every answer leads somewhere
##   quests      a settler's request offered, turned down (asked again the next
##               day), accepted (once: not offered again, a second accept
##               refused); items handed over (refused short, taken once); a
##               report back; the reward claimed once in the Quest log
##   story       the steward and captain speak of the chapter under way; what
##               people know of the Red Sail follows the story (Varrow named
##               only once chapter IV is over)
##   interrupt   Esc ends it; the NPC gone mid-conversation ends it
##   saves       whom you've met, lines heard, requests turned down: saved and
##               loaded; a save from before 16C; tampered memory repaired
##   off         --dialogue=0: nobody to talk to; the cottage's E as before
## Prints DLG_TEST <name> PASS|FAIL <detail>, then DLG_TEST_DONE <passed>/<total>.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Quests = preload("res://scripts/quests.gd")
const Story = preload("res://scripts/story.gd")
const Dialogue = preload("res://scripts/dialogue.gd")
const Progression = preload("res://scripts/progression.gd")

var main: Node
var bench
var passed := 0
var total := 0
var _open := Vector2.ZERO   # open ground, away from the village's buildings


func _initialize() -> void:
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("DLG_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("DLG_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261220
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	_open = spots["empty"]
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	main.home = spots["village"]
	main.clock = main.DAY_LENGTH * 0.3
	main.world.set_season("summer")
	main.started = true
	main.bench_mode = false
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.prog = Progression.new()
	main._apply_progression()
	await _frames(3)
	if main.use_dialogue:
		_runner()
		await _talk()
		await _branches()
		await _quests()
		await _story()
		await _interrupt()
		await _voices()
		await _saves()
	else:
		await _off()
	print("DLG_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


## Stands `n` on open ground and you just in front of it, facing it, with
## no building near (a building nearer keeps its own E: tested on its own).
func _face(n) -> void:
	n.pos = _open
	main.player.pos = n.pos + Vector2(0, 12)
	main.player.facing = Vector2(0, -1)
	main.action_cooldown = 0.0


func _settler(i := 0):
	var alive: Array = main.settlers.filter(func(s): return not s.dead and not s.hidden)
	return alive[i] if i < alive.size() else null


func _texts() -> Array:
	return main._talk.choices().map(func(c): return str(c["text"]))


func _pick_text(prefix: String) -> void:
	var ch: Array = main._talk.choices()
	for i in ch.size():
		if str(ch[i]["text"]).begins_with(prefix):
			main._on_talk_action("choose:%d" % i)
			return
	push_error("no answer starting " + prefix)


# ---------- The runner ----------

func _runner() -> void:
	var nodes := {"a": {"speaker": "X", "text": "One.", "to": "b"}, "b": {"speaker": "X", "text": "Two?", "choices": [
		{"text": "Yes", "to": "c", "do": "act", "note": ""}, {"text": "No", "to": "", "do": "", "note": ""}]}, "c": {"speaker": "X", "text": "Three."}}
	var c = Dialogue.conversation(nodes, "a", "t:x")
	var cont: bool = c.choices().size() == 1 and c.choices()[0]["text"] == "Continue"
	c.choose(0)
	var at_b: bool = c.at == "b" and c.choices().size() == 2
	var bad: Dictionary = c.choose(7)
	var still_b: bool = bad.is_empty() and c.at == "b"
	var yes: Dictionary = c.choose(0)
	var end_text: bool = c.at == "c" and c.choices()[0]["text"] == "Goodbye"
	c.choose(0)
	var mem = Dialogue.new()
	var l1: Array = mem.pick("t", "Ann", ["a", "b", "c"])
	var l2: Array = mem.pick("t", "Ann", ["a", "b", "c"])
	var l3: Array = mem.pick("t", "Ann", ["a", "b", "c"])
	var l4: Array = mem.pick("t", "Ann", ["a", "b", "c"])
	var l5: Array = mem.pick("t", "Ann", ["a", "b", "c"])
	var new_first: bool = l1[1] and l2[1] and l3[1] and not l4[1] and [l1[0], l2[0], l3[0]].duplicate().size() == 3 and l1[0] != l2[0] and l2[0] != l3[0] and l1[0] != l3[0]
	var stable: bool = l4[0] == l5[0]
	_check(cont and at_b and still_b and yes.get("do", "") == "act" and end_text and c.is_over() and new_first and stable, "runner_lines_answers_end_and_variety",
		"cont %s, b %s, bad index ignored %s, end %s, new first %s, stable %s" % [cont, at_b, still_b, end_text, new_first, stable])


# ---------- Talking ----------

func _talk() -> void:
	var st = _settler()
	if st == null:
		_check(false, "talk_to_a_settler", "no settlers")
		return
	_face(st)
	await _frames(2)
	var hint_name: bool = main._talk_candidate() == st
	main._interact()
	await _frames(2)
	var open: bool = main.hud.is_talk_open() and main.hud.is_modal() and main._talk != null and main._talk.node()["speaker"] == st.settler_name
	var first_line: String = str(main._talk.node()["text"]) if main._talk else ""
	var met: bool = main.dialogue.met.has("settler:" + st.settler_name)
	var answers := _texts()
	_check(hint_name and open and met and first_line.contains(st.settler_name) and answers.has("How is the village?") and answers.back() == "Goodbye.",
		"e_talks_to_a_settler_first_meeting_remembered", "%s: '%s' %s" % [st.settler_name, first_line.left(60), str(answers)])
	# Goodbye ends it; the panel closes; the game goes on.
	_pick_text("Goodbye")
	await _frames(1)
	_check(main._talk == null and not main.hud.is_talk_open() and not main.hud.is_modal(), "goodbye_ends_it")
	# A second time: not the first-meeting line.
	_face(st)
	main._interact()
	var second: String = str(main._talk.node()["text"])
	main._on_talk_action("end")
	_check(second != first_line and not second.contains("I'm " + st.settler_name), "second_meeting_greets_by_time_of_day", second.left(60))
	# A building nearer than the NPC keeps its own E (the cottage's village panel).
	var house = null
	for b in main.buildings.values():
		if b.kind == "house":
			house = b
	if house != null:
		main.player.pos = house.door_pos()
		main.player.facing = Vector2(0, -1)
		st.pos = house.door_pos() + Vector2(0, 14)
		main.action_cooldown = 0.0
		main._interact()
		var panel_open: bool = main.hud.is_inventory_open() or main.hud._dialog_center.visible
		var talked: bool = main._talk != null
		if main._talk != null:
			main._on_talk_action("end")
		main.hud.close_inventory()
		if main.hud._dialog_center.visible:
			main.hud._choose(1)
		_check(panel_open and not talked, "a_nearer_building_keeps_its_e", "panel %s, talked %s" % [panel_open, talked])


# ---------- Every branch ----------

func _walk_all(nodes: Dictionary) -> Array:
	var bad := []
	var seen := {"hub": true}
	var queue := ["hub"]
	while not queue.is_empty():
		var id: String = queue.pop_front()
		var n: Dictionary = nodes[id]
		if str(n.get("text", "")) == "" or str(n.get("speaker", "")) == "":
			bad.append(id + ": empty")
		if str(n.get("text", "")).contains("{"):
			bad.append(id + ": tag left")
		var outs := []
		for c in n.get("choices", []):
			outs.append(str(c["to"]))
		if n.get("choices", []).is_empty():
			outs.append(str(n.get("to", "")))
		for to in outs:
			if to == "":
				continue
			if not nodes.has(to):
				bad.append("%s -> %s missing" % [id, to])
			elif not seen.has(to):
				seen[to] = true
				queue.append(to)
	for id in nodes:
		if not seen.has(id):
			bad.append(id + ": unreachable")
	return bad


func _branches() -> void:
	var st = _settler(1) if _settler(1) != null else _settler()
	var steward = main._steward()
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main._quest_start_main()
	var s1 = main._spawn_soldier(main.home + Vector2(30, 30), -1.0, "follow", main.home, "legionary")
	var s2 = main._spawn_soldier(main.home + Vector2(40, 30), -1.0, "follow", main.home, "legionary")
	s1.kills = 20   # (the captain)
	var report := {}
	var bad := []
	for who in [["settler", st], ["steward", steward], ["soldier", s2], ["captain", s1]]:
		var nodes: Dictionary = main._talk_nodes(who[1])
		var b: Array = _walk_all(nodes)
		report[who[0]] = nodes.size()
		if not b.is_empty():
			bad.append("%s: %s" % [who[0], str(b)])
	var stw_nodes: Dictionary = main._talk_nodes(steward)
	var cap_nodes: Dictionary = main._talk_nodes(s1)
	var sol_nodes: Dictionary = main._talk_nodes(s2)
	_check(bad.is_empty() and stw_nodes.has("story") and cap_nodes.has("advice") and not sol_nodes.has("advice") and str(cap_nodes["hub"]["role"]).contains("captain"),
		"every_branch_reached_every_answer_leads_somewhere", "nodes %s, problems %s" % [str(report), str(bad)])


# ---------- Quests ----------

func _quests() -> void:
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.dialogue = Dialogue.new()
	var st = _settler()
	var who: String = st.settler_name
	var offer: String = main._settler_offer(who)
	_face(st)
	main._interact()
	var asks: bool = _texts().has("Is there anything I can do for you?")
	_pick_text("Is there anything I can do")
	var offer_said: bool = main._talk.at == "offer" and str(main._talk.node()["text"]).length() > 20
	_pick_text("Not now")
	var declined: bool = main._talk.at == "declined" and int(main.dialogue.declined.get(offer, -1)) == main.day and not main.quests.active.has(offer)
	main._on_talk_action("choose:0")   # Goodbye
	_face(st)
	main._interact()
	var not_again: bool = not _texts().has("Is there anything I can do for you?")
	main._on_talk_action("end")
	main.day += 1
	_face(st)
	main._interact()
	var asked_tomorrow: bool = _texts().has("Is there anything I can do for you?")
	_pick_text("Is there anything I can do")
	_pick_text("What would it take")
	_pick_text("I'll do it")
	var accepted: bool = main.quests.active.has(offer) and str(main.quests.active[offer]["giver"]) == who and main._talk.at == "accepted"
	main._on_talk_action("choose:0")   # Continue -> hub
	var no_second_offer: bool = not _texts().has("Is there anything I can do for you?")
	var again: String = main._accept_quest(offer, who)
	main._on_talk_action("end")
	_check(asks and offer_said and declined and not_again and asked_tomorrow and accepted and no_second_offer and again != "",
		"request_offered_declined_asked_tomorrow_accepted_once", "%s: asks %s, offer %s, declined %s, hidden today %s, tomorrow %s, accepted %s, not offered again %s, second accept '%s'" % [
			offer, asks, offer_said, declined, not_again, asked_tomorrow, accepted, no_second_offer, again])
	# Hand-over: firewood at its delivery stage.
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.quests.start("firewood", "", "", who, main.day)
	main.quests.active["firewood"]["stage"] = 1
	main.quests.active["firewood"]["progress"] = [0]
	main.player.inventory["wood"] = 10
	_face(st)
	main._interact()
	var row: Dictionary = {}
	for c in main._talk.choices():
		if str(c["text"]).begins_with("Here's the wood"):
			row = c
	var refused_short: bool = not row.is_empty() and not row.get("enabled", true)
	main._on_talk_action("end")
	main.player.inventory["wood"] = 55
	_face(st)
	main._interact()
	_pick_text("Here's the wood")
	var handed: bool = main.quests.done.has("firewood") and int(main.player.inventory["wood"]) == 15 and main._talk.at == "thanks"
	main._on_talk_action("choose:0")
	var no_more: bool = _texts().filter(func(t): return t.begins_with("Here's the wood")).is_empty()
	main._on_talk_action("end")
	var claim1: String = main._claim_reward("quest:firewood")
	var claim2: String = main._claim_reward("quest:firewood")
	_check(refused_short and handed and no_more and claim1 == "" and claim2 != "", "hand_over_once_reward_claimed_once",
		"refused short %s, handed %s (wood %d), not again %s, claims '%s' / '%s'" % [refused_short, handed, int(main.player.inventory["wood"]), no_more, claim1, claim2])
	# A report back: lost cargo at its last stage.
	var wreck: String = main._quest_place("shipwreck", main.home, "")
	main.quests.start("lost_cargo", wreck, "", who, main.day)
	main.quests.active["lost_cargo"]["stage"] = 2
	main.quests.active["lost_cargo"]["progress"] = [0]
	_face(st)
	main._interact()
	_pick_text("About Lost Cargo")
	var reported: bool = main.quests.done.has("lost_cargo") and main._talk.at == "reported"
	main._on_talk_action("end")
	_check(reported, "report_back_completes_the_quest")


# ---------- The story ----------

func _story() -> void:
	var steward = main._steward()
	main.quests = Quests.from_dict({"done": ["ashes_of_the_watch", "wreckers_tide", "the_last_light"]}, {}, {})
	main.quests.state_fn = main._obj_state
	main.story = Story.new()
	main._quest_start_main()   # chapter IV under way
	var n4: Dictionary = main._talk_nodes(steward)
	var said4: String = str(n4["story"]["text"])
	var red_before: String = str(n4["about_red_sail"]["text"])
	main.story.ended["ch4"] = true
	main.dialogue = Dialogue.new()
	var red_after: String = str(main._talk_nodes(steward)["about_red_sail"]["text"])
	_check(said4.to_lower().contains("ledger") and not red_before.contains("Varrow") and red_after.contains("Varrow"), "story_aware_steward_and_faction_knowledge",
		"steward: '%s' | before: '%s' | after: '%s'" % [said4.left(50), red_before.left(50), red_after.left(50)])


# ---------- Interruptions ----------

func _interrupt() -> void:
	var st = _settler()
	_face(st)
	main._interact()
	main.hud._talk_view.handle_key(_key(KEY_ESCAPE))
	await _frames(1)
	var esc_ok: bool = main._talk == null and not main.hud.is_talk_open()
	var s = main._spawn_soldier(main.player.pos + Vector2(0, -10), -1.0, "follow", main.home, "legionary")
	main.action_cooldown = 0.0
	main._talk_start(s)
	s.dead = true
	await _frames(2)
	var gone_ok: bool = main._talk == null and not main.hud.is_talk_open() and not main.hud.is_modal()
	_check(esc_ok and gone_ok, "esc_or_npc_gone_ends_it", "esc %s, gone %s" % [esc_ok, gone_ok])


func _key(code: int) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.pressed = true
	return k


# ---------- Voices ----------

func _voices() -> void:
	var v = main.voice
	var st = _settler()
	if v == null:
		_check(false, "lines_are_voiced", "no voice")
		return
	if not main.Voice.use_voice:
		_face(st)
		main._interact()
		var silent: bool = v.lines == 0 and v.mode == ""
		main._on_talk_action("end")
		_check(silent, "voice_off_switch_silent")
		return
	main.audio.sound_on = true
	v.enabled = true
	var l0: int = v.lines
	var s0: int = v.syllables
	_face(st)
	main._interact()
	await _frames(1)
	var said_once: bool = v.lines == l0 + 1 and v.mode in ["speech", "murmur"]
	main._talk_show()   # (the panel shown again: the same line isn't said again)
	var not_twice: bool = v.lines == l0 + 1
	for i in 40:
		await process_frame
	var heard: bool = v.mode == "speech" or v.syllables > s0
	_pick_text("How is the village")
	await _frames(1)
	var next_line: bool = v.lines == l0 + 2
	main._on_talk_action("end")
	await _frames(1)
	var stopped: bool = v._left == 0 and not v.is_processing()
	# The setting off: silent.
	v.enabled = false
	_face(st)
	main._interact()
	var off_silent: bool = v.lines == l0 + 2 and v.mode == ""
	main._on_talk_action("end")
	v.enabled = true
	# Sound effects off: silent too.
	main.audio.sound_on = false
	_face(st)
	main._interact()
	var mute_silent: bool = v.mode == ""
	main._on_talk_action("end")
	main.audio.sound_on = true
	_check(said_once and not_twice and heard and next_line and stopped and off_silent and mute_silent, "lines_are_voiced_once_and_stop",
		"mode %s (device voices %s), once %s, not twice %s, heard %s (syllables %d), next line %s, stopped %s, setting off silent %s, sound off silent %s" % [
			v.mode, main.Voice.can_speak(), said_once, not_twice, heard, v.syllables - s0, next_line, stopped, off_silent, mute_silent])


# ---------- Saves ----------

func _saves() -> void:
	main.dialogue.met["settler:Testa"] = 3
	main.dialogue.declined["firewood"] = main.day
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	main.dialogue = Dialogue.new()
	main._apply_save(saved)
	await _frames(2)
	var kept: bool = int(main.dialogue.met.get("settler:Testa", -1)) == 3 and main.dialogue.declined.has("firewood") and not main.dialogue.heard.is_empty()
	var old := saved.duplicate(true)
	old.erase("dialogue")
	main._apply_save(old)
	await _frames(2)
	var fresh: bool = main.dialogue.met.is_empty() and main.dialogue.heard.is_empty()
	var t = Dialogue.from_dict({"met": {"a": 2, "b": "x", "c": -1}, "heard": ["x:1", 5], "declined": {"q": 4.0, "r": "y"}})
	var repaired: bool = t.met.keys() == ["a"] and t.heard.keys() == ["x:1"] and t.declined.keys() == ["q"]
	_check(kept and fresh and repaired and saved.has("dialogue"), "memory_saved_old_save_and_tampered", "kept %s, old save fresh %s, repaired %s" % [kept, fresh, repaired])


# ---------- ?dialogue=0 ----------

func _off() -> void:
	var st = _settler()
	if st == null:
		_check(false, "off_no_talking", "no settlers")
		return
	_face(st)
	var cand = main._talk_candidate()
	main._interact()
	var talked: bool = main._talk != null
	if main.hud.is_inventory_open():
		main.hud.close_inventory()
	if main.hud._dialog_center.visible:
		main.hud._choose(1)
	_check(cand == null and not talked and not main.hud.is_talk_open(), "off_no_talking")
