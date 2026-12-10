## Phase 12E (GRAPHICS_PHASE_12E_REWARDS_SYSTEM.md): the rewards, tested
## through the game's own code paths:
##   quests, objectives, milestones  claimed (Journal, Quest log), recorded in
##               the ledger, shown on a card; claimed twice: refused, nothing
##               paid again
##   exploration a place's finds taken (recorded once); every place of a kind
##               found (a chart: experience and supplies)
##   levels      each level's point (12A's, not a second one) and supplies at
##               some levels; skill points not doubled
##   achievements read from the game (places searched, a skill mastered,
##               blows on a shield...), paid once
##   cards       one per reward, never repeated; several at once on one card
##   invalid     unknown claims, negative or bad amounts, a key paid twice,
##               tampered saves: refused or repaired
##   history     newest first, with totals
##   saves       kept across save and load; a save from before 12E: earlier
##               rewards listed, nothing paid twice (even with its rewards
##               record stripped); a death keeps them
##   switch      --rewards=0: claims and finds as before, no ledger, cards or
##               page; saved rewards kept as they were
## Prints REWARD_TEST <name> PASS|FAIL <detail>, then REWARD_TEST_DONE <passed>/<total>.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const Objectives = preload("res://scripts/objectives.gd")
const Quests = preload("res://scripts/quests.gd")
const Unlocks = preload("res://scripts/unlocks.gd")
const Rewards = preload("res://scripts/rewards.gd")

var main: Node
var bench
var passed := 0
var total := 0
var _spot := Vector2.ZERO


func _initialize() -> void:
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("REWARD_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("REWARD_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261213
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	_spot = spots["village"]
	bench._go(_spot)
	main.home = _spot
	main.clock = main.DAY_LENGTH * 0.3
	main.world.set_season("summer")
	main.started = true
	main.prog = Progression.new()
	main.obj = Objectives.new()
	main.obj.state_fn = main._obj_state
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.unlocks = Unlocks.new()
	main.rewards = Rewards.new()
	main.poi_found.clear()
	main.poi_looted.clear()
	main._apply_progression()
	if not main.use_rewards:
		await _switch_off()
	else:
		_claims()
		await _exploration()
		_levels()
		await _achievements()
		_cards()
		_invalid()
		_history()
		_save_load()
	print("REWARD_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _card() -> Dictionary:
	if not main.hud._rewards_layer:
		return {}
	# (Phase 16A: the story's chapter cards share the layer: the reward card
	# looked for is the first that isn't one.)
	var layer = main.hud._rewards_layer
	for c in [layer.current()] + layer._queue:
		if not str(c.get("key", "")).begins_with("story:"):
			return c
	return {}


func _cards_shown() -> int:
	return main.hud._rewards_layer.shown if main.hud._rewards_layer else 0


# ---------- Quests, objectives, milestones (12B, 12C claims, recorded) ----------

func _claims() -> void:
	var p = main.player
	var r = main.rewards
	_check(r.claimed.is_empty() and r.history.is_empty() and not (main._character_model().get("rewards", {}) as Dictionary).is_empty(), "fresh_ledger_and_page")
	# A side quest finished, its reward claimed in the Quest log.
	main.quests.done["firewood"] = true
	var q: Dictionary = Quests.quest("firewood")
	var xp0: int = main.prog.totals.get("objectives", 0)
	var items0: Dictionary = p.inventory.duplicate()
	var why: String = main._claim_reward("quest:firewood")
	var e: Dictionary = r.history[-1] if not r.history.is_empty() else {}
	var items_ok := true
	for item in q["items"]:
		items_ok = items_ok and p.count(item) == int(items0.get(item, 0)) + int(q["items"][item])
	_check(why == "" and r.has("quest:firewood") and str(e.get("c", "")) == "quest" and int(e.get("xp", 0)) == int(q["xp"])
		and int(main.prog.totals.get("objectives", 0)) - xp0 == int(q["xp"]) and items_ok, "quest_reward_paid_and_recorded",
		"%d experience, %s" % [int(e.get("xp", 0)), str(e.get("items", {}))])
	_check(str(_card().get("key", "")) == "quest:firewood" and str(_card().get("type", "")) == "Quest", "quest_reward_card", str(_card()))
	# Claimed again (a second click, a repeated request): refused, nothing paid.
	var inv1: Dictionary = p.inventory.duplicate()
	var xp1: int = main.prog.xp + main.prog.level * 100000
	var again: String = main._claim_reward("quest:firewood")
	_check(again != "" and r.history.size() == 1 and p.inventory == inv1 and main.prog.xp + main.prog.level * 100000 == xp1, "quest_claimed_once", again)
	# An objective and a milestone tier.
	main.obj.done["first_light"] = true
	var ow: String = main._claim_reward("obj:first_light")
	main.obj.stats["wood"] = 120
	var mw: String = main._claim_reward("ms:woodsman")
	# (Their experience may reach a level: its reward is listed too, so count these by key.)
	var claims := func(): return r.history.filter(func(e): return not str(e["k"]).begins_with("level:")).size()
	_check(ow == "" and mw == "" and r.has("obj:first_light") and r.has("ms:woodsman:1") and claims.call() == 3, "objective_and_milestone_rewards",
		"%s / %s" % [ow, mw])
	_check(main._claim_reward("ms:woodsman") != "" and claims.call() == 3, "milestone_tier_claimed_once")


# ---------- Exploration ----------

func _exploration() -> void:
	var p = main.player
	var r = main.rewards
	# A place's finds taken (the game's own loot), recorded once.
	var ruin: Dictionary = {}
	for d in main.world.pois:
		if d["type"] == "ruins":
			ruin = d
			break
	p.pos = main.world.cell_center(ruin["cell"]) + Vector2(30, 0)
	main._update_pois(1.0, true)
	var node = main.poi_nodes.get(ruin["id"])
	var stone0: int = p.count("stone")
	if node:
		main._use_poi(node)
		if main.hud._dialog_center.visible:
			main.hud._choose(0)
	_check(r.has("loot:" + ruin["id"]) and p.count("stone") > stone0 and str(r.history[-1]["c"]) == "exploration", "place_finds_recorded",
		"%s: %s" % [ruin["name"], str(r.history[-1]["items"])])
	var n_hist: int = r.history.size()
	var stone1: int = p.count("stone")
	main._on_poi_loot(0, "", node)
	_check(r.history.size() == n_hist and p.count("stone") == stone1, "place_finds_once")
	# Every lighthouse found: a chart.
	var lights := []
	for d in main.world.pois:
		if d["type"] == "lighthouse":
			lights.append(d["id"])
	var steel0: int = p.count("steel")
	main.poi_found[lights[0]] = true
	main._rewards_check()
	var early: bool = r.has("chart:lighthouse")
	for id in lights:
		main.poi_found[id] = true
	main._rewards_check()
	var c: Array = Rewards.CHARTS["lighthouse"]
	_check(not early and lights.size() == 2 and r.has("chart:lighthouse") and p.count("steel") == steel0 + int(c[1]["steel"])
		and main.prog.firsts.has("chart:lighthouse"), "chart_every_lighthouse", "%d lighthouses; steel +%d" % [lights.size(), p.count("steel") - steel0])
	bench._go(_spot)


# ---------- Levels (12A) ----------

func _levels() -> void:
	var p = main.player
	var r = main.rewards
	var salve0: int = p.count("salve")
	var bread0: int = p.count("bread")
	while main.prog.level < 3:
		main._xp("survival", 50)
	main._rewards_check()
	var lv3: Dictionary = {}
	for e in r.history:
		if e["k"] == "level:3":
			lv3 = e
	_check(r.has("level:2") and r.has("level:3") and int(lv3.get("pts", 0)) == 1 and p.count("salve") == salve0 + 2 and p.count("bread") == bread0 + 3,
		"level_rewards_point_and_supplies", "level %d; salve +%d, bread +%d" % [main.prog.level, p.count("salve") - salve0, p.count("bread") - bread0])
	# The skill points are 12A's, not doubled: one a level.
	_check(main.prog.points() == main.prog.level - 1, "skill_points_not_doubled", "%d points at level %d" % [main.prog.points(), main.prog.level])
	var n: int = r.history.size()
	main._rewards_check()
	_check(r.history.size() == n, "level_rewards_once")


# ---------- Achievements ----------

func _achievements() -> void:
	var p = main.player
	var r = main.rewards
	# Treasure Seeker: the finds of one of every kind of place.
	for kind in ["lighthouse", "shipwreck", "ruins", "cave", "camp"]:
		main.poi_looted[kind + "-0"] = true
	main._rewards_check()
	var before: bool = r.has("ach:treasure_seeker")
	for d in main.world.pois:
		if d["type"] == "hoard":
			main.poi_looted[d["id"]] = true
			break
	var gold0: int = p.count("gold")
	main._rewards_check()
	_check(not before and r.has("ach:treasure_seeker") and p.count("gold") == gold0 + 4, "achievement_treasure_seeker", "gold +%d" % (p.count("gold") - gold0))
	# Master of a Craft: a skill at its highest rank (learned the game's way).
	while main.prog.level < 4:
		main._xp("survival", 100)
	main._learn_skill("forager")
	var mid: bool = r.has("ach:master")
	main._learn_skill("forager")
	await process_frame   # (a skill learned checks rewards at the end of the frame, with the unlocks)
	_check(not mid and main.prog.rank("forager") == 2 and r.has("ach:master"), "achievement_master", "Forager rank %d" % main.prog.rank("forager"))
	# Shieldbearer: fifty blows taken on a shield (blocking, the game's own path).
	p.shield_tier = 1
	p.torch_time = 0.0
	p.has_spear = true
	p.spear_tier = maxi(p.spear_tier, 2)
	p.equip("spear")
	p.facing = Vector2(1, 0)
	main.blocking = true
	for i in 50:
		p.stamina = 100.0
		main._block(p.pos + Vector2(30, 0))
	main.blocking = false
	_check(int(r.stats.get("blocks", 0)) == 50 and r.has("ach:shieldbearer"), "achievement_shieldbearer", "%d blows" % int(r.stats.get("blocks", 0)))
	# Not yet earned: no reward, progress shown.
	var m: Dictionary = main._rewards_model()
	var lamp: Dictionary = (m["achievements"] as Array).filter(func(a): return a["id"] == "lamplighter")[0]
	_check(not r.has("ach:lamplighter") and not lamp["done"] and int(lamp["need"]) == 4, "achievement_not_yet", "%d / %d beacons" % [int(lamp["have"]), int(lamp["need"])])
	var n: int = r.history.size()
	main._rewards_check()
	main._rewards_check()
	_check(r.history.size() == n, "achievements_once")


# ---------- Cards ----------

func _cards() -> void:
	var layer = main.hud._rewards_layer
	var shown0: int = layer.shown + layer.waiting() + (0 if layer.current().is_empty() else 1)
	main.hud.reward_card({"key": "test:same", "title": "Same", "type": "Test", "icon": "coin", "lines": [], "reason": ""})
	main.hud.reward_card({"key": "test:same", "title": "Same", "type": "Test", "icon": "coin", "lines": [], "reason": ""})
	var shown1: int = layer.shown + layer.waiting() + (0 if layer.current().is_empty() else 1)
	_check(shown1 - shown0 <= 1 and layer._seen.has("test:same"), "card_not_repeated")
	# Several rewards at once: one card. (The queue holds at most a screenful; clear what's waiting.)
	layer._queue.clear()
	var entries := []
	for i in 4:
		entries.append({"k": "x:%d" % i, "c": "level", "t": "Level %d" % (i + 30), "r": "Test", "xp": 0, "pts": 1, "items": {"gold": 1}})
	var w0: int = layer.waiting()
	main._show_reward_cards(entries)
	var last: Dictionary = layer._queue[-1] if not layer._queue.is_empty() else layer.current()
	_check(layer.waiting() - w0 <= 1 and str(last.get("title", "")) == "4 rewards", "several_rewards_one_card", str(last.get("title", "")))


# ---------- Invalid requests ----------

func _invalid() -> void:
	var r = main.rewards
	var n: int = r.history.size()
	_check(main._claim_reward("gold:everything") != "" and main._claim_reward("quest:no_such_quest") != "" and main._claim_reward("obj:the_long_night") != ""
		and r.history.size() == n, "unknown_or_unearned_claims_refused")
	_check(not r.record("x:neg", "level", "x", "x", 0, {"gold": -5}, 1, "") and not r.record("x:frac", "level", "x", "x", 0, {"gold": 1.5}, 1, "")
		and not r.record("x:xp", "level", "x", "x", -10, {}, 1, "") and not r.record("x:cat", "bribe", "x", "x", 0, {}, 1, "")
		and not r.record("quest:firewood", "quest", "x", "x", 0, {"gold": 99}, 1, "") and r.history.size() == n, "bad_amounts_and_repeats_refused")
	var t = Rewards.from_dict({"claimed": ["quest:firewood", 7, "nonsense"], "log": [
		{"k": "quest:firewood", "c": "quest", "t": "Firewood", "xp": 40, "items": {"bread": 2}},
		{"k": "quest:firewood", "c": "quest", "t": "Again", "xp": 40, "items": {}},
		{"k": "ach:fake", "c": "achievement", "xp": 9999, "items": {}},
		{"k": "quest:firewood", "c": "quest", "xp": -5, "items": {}},
		{"k": "level:2", "c": "level", "items": {"gold": -3}}], "stats": {"blocks": -4, "cheats": 9}})
	_check(t.claimed.keys() == ["quest:firewood"] and t.history.size() == 1 and int(t.stats.get("blocks", 0)) == 0 and not t.stats.has("cheats"), "tampered_repaired",
		JSON.stringify(t.to_dict()))
	_check(Rewards.from_dict("x").claimed.is_empty(), "not_a_dict")


# ---------- History ----------

func _history() -> void:
	var m: Dictionary = main._rewards_model()
	var hist: Array = m["history"]
	var tot: Dictionary = m["totals"]
	_check(hist.size() == main.rewards.history.size() and str(hist[0]["title"]) == str(main.rewards.history[-1]["t"]) and str(hist[0]["when"]).begins_with("Day ")
		and int(tot["points"]) >= 2 and int(m["earned"]) == main.rewards.claimed.size(), "history_newest_first_with_totals",
		"%d entries; newest: %s (%s)" % [hist.size(), hist[0]["title"], hist[0]["when"]])
	# The page opens with O and shows it.
	var ev := InputEventAction.new()
	ev.action = "rewards"
	ev.pressed = true
	main._unhandled_input(ev)
	var v = main.hud._char_view
	var opened: bool = v != null and main.hud.is_character_open() and v.page == "rewards"
	if opened:
		v._draw()
	main.hud.close_character()
	_check(opened, "rewards_page_opens")


# ---------- Saves ----------

func _save_load() -> void:
	main.bench_mode = false
	var p = main.player
	main._rewards_reconcile()   # (the test set places searched directly, without their finds: list them first)
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	var want := JSON.stringify(main.rewards.to_dict())
	var inv: Dictionary = p.inventory.duplicate()
	var lvl: int = main.prog.level
	var xp: int = main.prog.xp
	main.rewards = Rewards.new()
	main._apply_save(saved)
	main._rewards_check()
	_check(JSON.stringify(main.rewards.to_dict()) == want and main.player.inventory == inv and main.prog.level == lvl and main.prog.xp == xp, "save_and_load",
		"%d rewards" % main.rewards.claimed.size())
	# A save from before 12E (or with its rewards record stripped): what was
	# paid is listed as earlier, and nothing is paid again.
	var old := saved.duplicate(true)
	old.erase("rewards")
	main._apply_save(old)
	var inv2: Dictionary = main.player.inventory.duplicate()
	var xp2: int = main.prog.xp + main.prog.level * 100000
	main._rewards_check()
	var keys_ok: bool = main.rewards.has("quest:firewood") and main.rewards.has("obj:first_light") and main.rewards.has("ms:woodsman:1") and main.rewards.has("level:3")
	_check(main.rewards.earlier and keys_ok and main.player.inventory == inv2 and main.prog.xp + main.prog.level * 100000 == xp2, "old_save_listed_not_paid_again",
		"%d rewards filled in" % main.rewards.claimed.size())
	# A truly old save (no 12E keys anywhere): a level's supplies are paid once.
	var older := old.duplicate(true)
	var firsts: Array = older["progression"]["firsts"]
	older["progression"]["firsts"] = firsts.filter(func(k): return not str(k).begins_with("level:"))
	main._apply_save(older)
	var salve0: int = main.player.count("salve")
	main._rewards_check()
	var salve1: int = main.player.count("salve")
	main._rewards_check()
	_check(salve1 == salve0 + 2 and main.player.count("salve") == salve1, "pre12e_save_gets_level_supplies_once", "salve +%d" % (salve1 - salve0))
	main.save_game(true)
	_check(JSON.stringify(main._last_save.get("rewards", {})) == JSON.stringify(main.rewards.to_dict()), "death_keeps_rewards")
	main.bench_mode = true


## --rewards=0: claims and finds as before; no ledger, cards or page; saved rewards kept.
func _switch_off() -> void:
	var raw := {"v": 1, "claimed": ["level:2"], "log": [], "extra": 1}
	main.bench_mode = false
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	saved["rewards"] = raw
	main._apply_save(saved)
	main.quests.done["firewood"] = true
	var why: String = main._claim_reward("quest:firewood")
	# (The saved rewards are held as they were, never added to.)
	_check(why == "" and main.quests.claimed.has("firewood") and main.rewards.claimed.keys() == ["level:2"] and main.hud._rewards_layer == null, "off_claims_as_before", why)
	while main.prog.level < 3:
		main._xp("survival", 50)
	main._rewards_check()
	_check(main.rewards.claimed.keys() == ["level:2"] and (main._character_model().get("rewards", {}) as Dictionary).is_empty(), "off_no_level_rewards_or_page")
	main.save_game()
	_check(JSON.stringify(main._last_save.get("rewards", null)) == JSON.stringify(raw), "off_save_kept_as_is")
	main.bench_mode = true
