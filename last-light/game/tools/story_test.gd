## Phase 16A (GRAPHICS_PHASE_16A_MAIN_STORYLINE.md): the main storyline,
## tested through the game's own paths (12C's quests, 12B's objectives, 12E's
## reward cards, the Quest log's model, saving).
##   data        every chapter is a main quest, in the quests' order; every
##               character, faction and optional lead it names exists; no
##               chapter's place is missing on this island, and chapter IV's
##               ruins aren't chapter I's
##   play        a new game: the prologue's card, then chapter I's; each of
##               the six chapters played stage by stage (its places reached
##               and searched, its camp cleared, its buildings raised, its
##               army and settlers, its kills and dawns), in order only; each
##               chapter's ending card and the next one's card, once each
##   rewards     each chapter's reward claimed once (12A experience and items),
##               refused again; 12E's Taleteller still means 12C's quests
##   log         the Quest log shows "chapter n of VI", the briefing and the
##               story so far
##   saves       save and load mid-story: nothing shown again, the places'
##               names kept for the endings; a save from before 16A: chapters
##               done count as shown, the one under way is shown once
##   stuck       no chapter can wait on something that can't happen
##   switch      --story=0: no cards or briefings; the chapters still progress
## Prints STORY_TEST <name> PASS|FAIL <detail>, then STORY_TEST_DONE <passed>/<total>.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const Quests = preload("res://scripts/quests.gd")
const Story = preload("res://scripts/story.gd")
const Objectives = preload("res://scripts/objectives.gd")
const Structure = preload("res://scripts/structure.gd")

var main: Node
var bench
var passed := 0
var total := 0
var _cards := []   # story card keys seen


func _initialize() -> void:
	create_timer(2400.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("STORY_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("STORY_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261219
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	bench._go(spots["empty"])
	main.home = spots["empty"]
	main.clock = main.DAY_LENGTH * 0.3
	main.world.set_season("summer")
	main.bench_mode = false
	for k in main.player.inventory:
		main.player.inventory[k] = 900
	_data()
	if main.use_story:
		await _play()
		_log()
		await _saves()
	else:
		await _switch_off()
	print("STORY_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


## Story cards queued or showing (their keys), from 12E's card layer.
func _story_keys() -> Array:
	var layer = main.hud._rewards_layer
	if layer == null:
		return []
	return layer._seen.keys().filter(func(k): return str(k).begins_with("story:"))


# ---------- Data ----------

func _data() -> void:
	var bad := []
	var qc: Array = Story.quest_chapters().map(func(c): return c["quest"])
	if qc != Quests.main_ids():
		bad.append("chapters %s vs main quests %s" % [str(qc), str(Quests.main_ids())])
	for c in Story.CHAPTERS:
		for id in c["leads"]:
			if Objectives.objective(str(id)).is_empty():
				bad.append("%s: lead %s" % [c["id"], id])
		for k in ["intro", "ending", "hook"]:
			var s: String = str(c[k])
			for tag in ["{place}", "{camp}", "{steward}", "{captain}"]:
				s = s.replace(tag, "")
			if s.contains("{"):
				bad.append("%s %s: unknown tag" % [c["id"], k])
	for ch in Story.CHARACTERS:
		if Story.faction(str(ch["faction"])).is_empty():
			bad.append("character %s: faction" % ch["id"])
	_check(bad.is_empty(), "story_data_matches_the_quests", str(bad))
	# Places: every chapter's target exists on this island; IV's ruins aren't I's.
	var from: Vector2 = main.home
	var missing := []
	for id in Quests.main_ids():
		var t := str(Quests.quest(id).get("target", ""))
		if t != "" and main._quest_place(t, from, "") == "":
			missing.append(id)
	var p1: String = main._quest_place("ruins", from, "")
	var p4: String = main._quest_place("ruins_second", from, "")
	_check(missing.is_empty() and p1 != "" and p4 != "" and p1 != p4, "every_chapter_has_its_place", "missing %s, I %s, IV %s" % [str(missing), p1, p4])


# ---------- Playing the story ----------

func _free_cell(kind: String) -> Vector2i:
	main.build_facing = 0
	var c: Vector2i = main.world.cell_of(main.home)
	for r in range(3, 70):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r), c + Vector2i(r, dx), c + Vector2i(-r, dx)]:
				if main._build_problem(kind, cell) == "":
					return cell
	return Vector2i(-1, -1)


func _satisfy(id: String) -> void:
	var q = main.quests
	var a: Dictionary = q.active[id]
	var stage: Dictionary = Quests.quest(id)["stages"][int(a["stage"])]
	for r in stage["reqs"]:
		var type := str(r[0])
		var key := str(r[1])
		var need := int(r[2])
		match type:
			"reach", "search":
				main._quest_event(type, str(a["place"]))
			"clear":
				main._quest_event("clear", str(a["camp"]))
			"kill", "gather", "craft", "harvest":
				main._quest_event(type, key.split("|")[0], need)
			"dawn":
				main._quest_event("dawn", "", 1)
			"building":
				main.player.pos = main.home
				for k2 in main.player.inventory:
					main.player.inventory[k2] = 900
				var kind := key.split("|")[0]
				if kind == "beacon":
					kind = key.split("|")[1]   # (an archer tower: the beacon needs its unlock)
				for i in need:
					var cell := _free_cell(kind)
					main._add_structure(kind, cell)
			"settlers":
				while main.settlers.size() < need:
					main._spawn_settler("Wenna" if main.settlers.is_empty() else "Bran%d" % main.settlers.size(), 0, main.home, main.home, 100.0)   # (it joins the village itself)
			"army":
				while main.soldiers.size() < need:
					main._spawn_soldier(main.home + Vector2(main.soldiers.size() * 8, 30), -1.0, "follow", main.home, "legionary")
			"day":
				main.day = maxi(main.day, need)
	main._obj_refresh()


func _play() -> void:
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.story = Story.new()
	main.prog = Progression.new()
	main._apply_progression()
	main._resumed = false
	main._begin_run()
	await _frames(2)
	var keys := _story_keys()
	_check(keys.has("story:start:prologue") and keys.has("story:start:ch1") and main.quests.current_main() == "ashes_of_the_watch",
		"new_game_prologue_then_chapter_one", str(keys))
	var order := []
	var bad := []
	for n in Quests.main_ids().size():
		var id: String = main.quests.current_main()
		if id == "":
			bad.append("no chapter under way after %s" % str(order))
			break
		order.append(id)
		var stages: int = (Quests.quest(id)["stages"] as Array).size()
		var guard := 0
		while main.quests.active.has(id) and guard < stages + 2:
			guard += 1
			var before := int(main.quests.active[id]["stage"])
			_satisfy(id)
			if main.quests.active.has(id) and int(main.quests.active[id]["stage"]) == before:
				var prog := []
				for i in (Quests.quest(id)["stages"][before]["reqs"] as Array).size():
					prog.append(main.quests.req_progress(id, i))
				bad.append("%s stuck at stage %d %s" % [id, before, str(prog)])
				break
		if not main.quests.done.has(id):
			break
		# The reward: once.
		var r1: String = main._claim_reward("quest:" + id)
		var r2: String = main._claim_reward("quest:" + id)
		if r1 != "" or r2 == "":
			bad.append("%s: claim %s, again %s" % [id, r1, r2])
		await _frames(1)
	var keys2 := _story_keys()
	var want_cards := ["story:start:ch1", "story:end:ch1", "story:start:ch2", "story:end:ch2", "story:start:ch3", "story:end:ch3",
		"story:start:ch4", "story:end:ch4", "story:start:ch5", "story:end:ch5", "story:start:ch6", "story:end:ch6"]
	var missing := want_cards.filter(func(k): return not keys2.has(k))
	_check(bad.is_empty() and order == Quests.main_ids() and main.quests.next_main() == "" and missing.is_empty(), "six_chapters_played_in_order_each_card_once",
		"order %s, problems %s, missing cards %s" % [str(order), str(bad), str(missing)])
	var claimed_all: bool = Quests.main_ids().all(func(id): return main.quests.claimed.has(id) and main.prog.firsts.has("quest:" + id))
	_check(claimed_all, "each_chapter_reward_paid_once", str(main.quests.claimed.keys()))
	# 12E: Taleteller is still about 12C's quests (the side quests aren't done here: not earned).
	var tale: Array = main._ach_progress({"cond": ["quests_all"]})
	_check(int(tale[1]) == Quests.TALE_IDS.size() and int(tale[0]) == 3, "taleteller_still_means_12c_quests", str(tale))
	# The endings name the places (kept when their quests finished).
	var ending4: String = main._story_text(Story.chapter("ch4"), Story.chapter("ch4")["ending"])
	var names4: Dictionary = main.story.names.get("ch4", {})
	_check(names4.get("place", "") != "" and not str(names4["place"]).contains("{") and main.story.ended.has("ch6"), "endings_keep_their_places",
		"%s / %s" % [str(names4), ending4.left(60)])


# ---------- The Quest log ----------

func _log() -> void:
	var m: Dictionary = main._quests_model()
	var row := {}
	for q in m["quests"]:
		if q["id"] == "the_red_sail":
			row = q
	main._story_briefing("the_red_sail")
	var dlg_ok: bool = main.hud.is_modal()
	if main.hud.is_modal():
		main.hud._choose(0)
	main._story_book()
	var book_ok: bool = main.hud.is_modal()
	if main.hud.is_modal():
		main.hud._choose(0)
	_check(m.get("story", false) and row.get("chapter", "") == "V" and row.get("chapters", "") == "VI" and row.get("brief", false) and dlg_ok and book_ok,
		"quest_log_chapters_briefing_and_story", "chapter %s of %s, briefing %s, story %s" % [row.get("chapter", ""), row.get("chapters", ""), dlg_ok, book_ok])


# ---------- Saves ----------

func _saves() -> void:
	# Mid-story: back to chapter IV under way.
	main.quests = Quests.from_dict({"done": ["ashes_of_the_watch", "wreckers_tide", "the_last_light"], "claimed": []}, {}, {})
	main.quests.state_fn = main._obj_state
	main.story.ended.erase("ch4")
	main.story.seen.erase("ch4")
	main._quest_start_main()
	var seen_before: bool = main.story.seen.has("ch4")
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	main._apply_save(saved)
	await _frames(2)
	var kept: bool = main.story.seen.has("ch4") and main.story.seen.has("ch1") and main.story.ended.has("ch3") and main.story.names.has("ch4")
	var shown_before: int = main.hud._rewards_layer.shown + main.hud._rewards_layer.waiting()
	main._story_resume()
	var shown_after: int = main.hud._rewards_layer.shown + main.hud._rewards_layer.waiting()
	_check(seen_before and kept and shown_after == shown_before and saved.has("story"), "save_load_nothing_shown_again", "kept %s, cards %d -> %d" % [kept, shown_before, shown_after])
	# A save from before 16A: no "story". Chapters done count as shown; IV (under way) is introduced once.
	var old := saved.duplicate(true)
	old.erase("story")
	main._apply_save(old)
	await _frames(2)
	var done_shown: bool = main.story.seen.has("ch3") and main.story.ended.has("ch3") and not main.story.seen.has("ch4")
	main.hud._rewards_layer._seen.erase("story:start:ch4")
	main._story_resume()
	var once1: bool = main.story.seen.has("ch4")
	var n1: int = main.hud._rewards_layer.waiting() + main.hud._rewards_layer.shown
	main._story_resume()
	var n2: int = main.hud._rewards_layer.waiting() + main.hud._rewards_layer.shown
	_check(done_shown and once1 and n1 == n2, "old_save_done_chapters_shown_current_once", "done shown %s, IV shown %s, again %d -> %d" % [done_shown, once1, n1, n2])
	# Tampered: unknown chapters and junk dropped.
	var s2 = Story.from_dict({"seen": ["ch1", "nope", 5], "ended": "x", "names": {"ch2": {"place": "A", "camp": 3}, "zz": {}}})
	_check(s2.seen.keys() == ["ch1"] and s2.ended.is_empty() and s2.names.keys() == ["ch2"], "tampered_story_repaired", str(s2.to_dict()))


# ---------- ?story=0 ----------

func _switch_off() -> void:
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.prog = Progression.new()
	main._apply_progression()
	main._resumed = false
	main._begin_run()
	await _frames(2)
	var id: String = main.quests.current_main()
	_satisfy(id)
	var progressed: bool = int(main.quests.active.get(id, {"stage": 99})["stage"]) >= 1 or main.quests.done.has(id)
	_check(_story_keys().is_empty() and id == "ashes_of_the_watch" and progressed and main._quests_model().get("story", true) == false, "off_no_cards_quests_still_progress")
