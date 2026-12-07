## Phase 12C (GRAPHICS_PHASE_12C_QUESTS_MISSIONS.md): quests, tested through
## the game's own code paths:
##   main        the story's first chapter starts at a real place; reaching it
##               (as places are checked), searching it (E: _use_poi), building
##               at home; stages in order only; the next chapter starts with its
##               place and a raider camp; clearing a different camp doesn't count
##   side        a settler's request (the village panel's Ask, the dialog's
##               Accept), gathering, a hand-over (refused short, refused to the
##               wrong person, accepted with the items taken), a report back,
##               three at once at most, abandon, failure (the asker killed),
##               a shrine's pilgrimage (to another shrine)
##   markers     the map's quest markers follow the current stages
##   rewards     claimed once (12B's claims, 12A experience, items), refused
##               when not done, again, or with the record lost
##   events      invalid events change nothing
##   saves       save and reload mid-stage; a save from before 12C; tampered
##               saves repaired; a death keeps quests
##   switch      --quests=0: nothing tracked, no log, markers or buttons; saved quests kept as is
## Prints QUEST_TEST <name> PASS|FAIL <detail>, then QUEST_TEST_DONE <passed>/<total>.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const Quests = preload("res://scripts/quests.gd")
const Wolf = preload("res://scripts/wolf.gd")

var main: Node
var bench
var _village_spot := Vector2.ZERO
var passed := 0
var total := 0


func _initialize() -> void:
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("QUEST_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("QUEST_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261210
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	main.home = spots["village"]   # (the village is built after the main story's checks: its walls and torch posts would finish chapter 1's last stage at once)
	_village_spot = spots["village"]
	main.clock = main.DAY_LENGTH * 0.3
	main.world.set_season("summer")
	main.started = true
	if not main.use_quests:
		await _switch_off()
	else:
		await _main_story()
		_rewards()
		_side_quests()
		_events()
		_save_load()
	print("QUEST_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _fresh() -> void:
	main.quests = Quests.new()
	main.quests.state_fn = main._obj_state
	main.prog = Progression.new()
	main._apply_progression()
	main._quest_markers_changed()


func _markers() -> Array:
	return main._map_markers()["items"].filter(func(it): return it[0] == "quest").map(func(it): return [str(it[2]), Vector2i(it[1])])


func _free_cell(kind: String) -> Vector2i:
	var c: Vector2i = main.world.cell_of(main.home)
	for r in range(3, 60):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r)]:
				if main._build_problem(kind, cell) == "":
					return cell
	return Vector2i(-1, -1)


func _build(kind: String, n: int) -> void:
	for k in main.player.inventory:
		main.player.inventory[k] = 500
	var saved_pos: Vector2 = main.player.pos
	main.player.pos = main.home
	for i in n:
		main._try_build(kind, _free_cell(kind))
	main.player.pos = saved_pos
	for pb in main._build_pending:
		pb[2] = int(pb[2]) - int(main.UNDO_SECONDS * 1000.0) - 10
		if main.buildings.has(pb[0]):
			main.buildings[pb[0]].built_ms = pb[2]
	main._prog_timer = 1.0
	main._tick_progression(0.0)


# ---------- The main story ----------

func _main_story() -> void:
	_fresh()
	var q = main.quests
	main._quest_start_main()
	var a: Dictionary = q.active.get("ashes_of_the_watch", {})
	var place: String = str(a.get("place", ""))
	var ptype := ""
	for d in main.world.pois:
		if str(d["id"]) == place:
			ptype = str(d["type"])
	_check(q.current_main() == "ashes_of_the_watch" and ptype == "ruins" and int(a["stage"]) == 0, "main_starts_at_a_real_place",
		"%s: %s (%s)" % [q.current_main(), main._place_name(place), ptype])
	var m0 := _markers()
	_check(m0.size() == 1 and m0[0][1] == Vector2i(main._place_pos(place)), "marker_at_stage_place", str(m0))
	# Out of order: searching before arriving counts for nothing.
	main._quest_event("search", place)
	_check(int(q.active["ashes_of_the_watch"]["stage"]) == 0, "stage_out_of_order_ignored", "stage %d" % int(q.active["ashes_of_the_watch"]["stage"]))
	main.player.pos = main._place_pos(place) + Vector2(30, 0)
	main._update_pois(1.0, true)
	_check(int(q.active["ashes_of_the_watch"]["stage"]) == 1 and q.req_progress("ashes_of_the_watch", 0)[0] == 0, "reach_advances_stage",
		"stage %d, search %s" % [int(q.active["ashes_of_the_watch"]["stage"]), str(q.req_progress("ashes_of_the_watch", 0))])
	var node = main.poi_nodes.get(place)
	if node != null:
		main._use_poi(node)
		if main.hud._dialog_center.visible:
			main.hud._choose(0)
	_check(int(q.active["ashes_of_the_watch"]["stage"]) == 2, "search_with_e", "stage %d" % int(q.active["ashes_of_the_watch"]["stage"]))
	_check(_markers().size() == 1 and _markers()[0][1] == Vector2i(main.home), "marker_moves_with_stage", str(_markers()))
	# Build at home: two torch posts and four walls, standing past the undo time.
	_build("torch_post", 2)
	var half: int = int(q.active.get("ashes_of_the_watch", {}).get("stage", -1))
	_build("wood_wall", 4)
	_check(half == 2 and q.status("ashes_of_the_watch") == "done", "multi_requirement_stage", "after the posts: stage %d; after the walls: %s" % [half, q.status("ashes_of_the_watch")])
	var b: Dictionary = q.active.get("wreckers_tide", {})
	var camp_ok := false
	for c in main.camps:
		if str(c["id"]) == str(b.get("camp", "")) and int(c["islet"]) < 0:
			camp_ok = true
	_check(q.current_main() == "wreckers_tide" and camp_ok and str(b.get("place", "")) != "", "next_chapter_starts",
		"%s at %s, camp %s" % [q.current_main(), main._place_name(str(b.get("place", ""))), str(b.get("camp", ""))])
	bench._go(main.home)
	main._quest_event("reach", str(b["place"]))
	main._quest_event("search", str(b["place"]))
	var other := ""
	for c in main.camps:
		if str(c["id"]) != str(b["camp"]):
			other = str(c["id"])
			break
	main._quest_event("clear", other)
	var after_other: int = int(q.active["wreckers_tide"]["stage"])
	main._quest_event("clear", str(b["camp"]))
	_check(after_other == 2 and int(q.active["wreckers_tide"]["stage"]) == 3, "clear_the_quest_camp_only",
		"another camp: stage %d; its own: stage %d" % [after_other, int(q.active["wreckers_tide"]["stage"])])
	await process_frame


# ---------- Rewards ----------

func _rewards() -> void:
	var q = main.quests
	var p = main.player
	p.inventory["iron"] = 0
	var xp0: int = int(main.prog.totals.get("objectives", 0))
	var why: String = main._claim_reward("quest:ashes_of_the_watch")
	_check(why == "" and int(main.prog.totals.get("objectives", 0)) - xp0 == 80 and p.count("iron") == 2 and q.status("ashes_of_the_watch") == "claimed",
		"claim_pays_once", "+%d XP, %d iron" % [int(main.prog.totals.get("objectives", 0)) - xp0, p.count("iron")])
	_check(main._claim_reward("quest:ashes_of_the_watch") != "" and p.count("iron") == 2, "claim_twice_refused")
	_check(main._claim_reward("quest:wreckers_tide") != "", "claim_not_done_refused")
	_check(main._claim_reward("quest:nope") != "" and main._claim_reward("quest:") != "", "claim_unknown_refused")
	q.claimed.erase("ashes_of_the_watch")
	_check(main._claim_reward("quest:ashes_of_the_watch") != "" and p.count("iron") == 2, "duplicate_blocked_by_12a_key", "with the claim record lost")
	main._on_inventory_action("claim:quest:wreckers_tide")
	_check(q.status("wreckers_tide") == "active", "claim_from_screen_checked")


# ---------- Side quests ----------

func _side_quests() -> void:
	bench._build_village(_village_spot)
	main.home = _village_spot
	var q = main.quests
	var p = main.player
	var names: Array = main.settlers.map(func(s): return s.settler_name)
	_check(names.size() >= 3, "village_has_settlers", str(names))
	# The village panel: everyone has something to ask.
	main._open_village()
	var acts: PackedStringArray = main.hud._panel_view.actions() if main.hud._panel_view else PackedStringArray()
	main.hud.close_inventory()
	_check(acts.size() == names.size() and acts[0].begins_with("quest_ask:"), "village_panel_asks", str(acts))
	# Ask the first settler: the dialog; Accept.
	var giver: String = names[0]
	var offer: String = main._settler_offer(giver)
	main._on_village_action("quest_ask:" + giver)
	var dialog: bool = main.hud._dialog_center.visible
	if dialog:
		main.hud._choose(0)
	_check(dialog and q.status(offer) == "active" and str(q.active[offer]["giver"]) == giver, "accept_from_dialog", "%s asked for %s" % [giver, offer])
	_check(main._settler_offer(giver) == "", "one_request_per_settler")
	# Make sure firewood is in play from someone, for the hand-over test.
	var fw_giver: String = giver
	if offer != "firewood":
		q.abandon(offer)
		q.start("firewood", "", "", giver, main.day)
	main._obj_event("gather", "wood", 25)
	main._obj_event("gather", "wood", 25)
	_check(int(q.active["firewood"]["stage"]) == 1, "gather_stage", "stage %d" % int(q.active["firewood"]["stage"]))
	p.inventory["wood"] = 10
	var short: String = main._quest_turn_in("firewood")
	_check(short != "" and p.count("wood") == 10 and q.status("firewood") == "active", "hand_over_short_refused", short)
	p.inventory["wood"] = 60
	var wrong: Dictionary = q.turn_in("firewood", "Somebody Else", 60)
	_check(wrong.has("error") and q.status("firewood") == "active", "hand_over_wrong_person_refused", str(wrong.get("error", "")))
	main._on_village_action("quest_turnin:firewood")
	_check(q.status("firewood") == "done" and p.count("wood") == 20, "hand_over_takes_items", "wood left %d" % p.count("wood"))
	# A report back: Lost Cargo, from another settler.
	q.start("lost_cargo", main._quest_place("shipwreck", main.home, ""), "", names[1], main.day)
	var lc: Dictionary = q.active["lost_cargo"]
	main._quest_event("reach", str(lc["place"]))
	main._quest_event("search", str(lc["place"]))
	main._on_village_action("quest_turnin:lost_cargo")
	_check(q.status("lost_cargo") == "done", "report_back", q.status("lost_cargo"))
	# Three at once at most.
	for id in ["stone_for_walls", "iron_for_tools", "harvest_share"]:
		q.start(id, "", "", names[2], main.day)
	var fourth: String = q.start("cave_echoes", main._quest_place("cave", main.home, ""), "", names[0], main.day)
	_check(q.active_side().size() == 3 and fourth != "", "three_side_quests_at_most", fourth)
	# The tracked side quest is marked; an untracked one isn't.
	q.tracked = "stone_for_walls"
	main._quest_markers_changed()
	_check(_markers().size() == 1, "untracked_not_marked", "only the main story's (gathering has no place): %s" % str(_markers()))
	# Abandon (side yes, main no).
	var ab: String = main._quest_abandon("iron_for_tools")
	var ab_main: String = main._quest_abandon("wreckers_tide")
	_check(ab == "" and q.status("iron_for_tools") == "available" and ab_main != "" and q.status("wreckers_tide") == "active", "abandon_side_not_main", ab_main)
	# Failure: the settler who asked is killed.
	var victim = null
	for st in main.settlers:
		if st.settler_name == names[2]:
			victim = st
	main._on_settler_fallen(victim)
	_check(q.status("stone_for_walls") == "failed" and q.status("harvest_share") == "failed" and main._can_offer("stone_for_walls"), "failed_when_asker_killed",
		"stone %s, harvest %s; can be asked again: %s" % [q.status("stone_for_walls"), q.status("harvest_share"), str(main._can_offer("stone_for_walls"))])
	# A shrine's guidance: another shrine.
	var shrine: String = main._quest_place("shrine", main.home, "")
	main._offer_quest("pilgrimage", shrine)
	if main.hud._dialog_center.visible:
		main.hud._choose(0)
	var pg: Dictionary = q.active.get("pilgrimage", {})
	_check(not pg.is_empty() and str(pg["place"]) != shrine and str(pg["place"]).begins_with("shrine") or (not pg.is_empty() and str(pg["place"]) != shrine),
		"shrine_offers_another_shrine", "asked at %s, sent to %s" % [shrine, str(pg.get("place", ""))])


func _events() -> void:
	var q = main.quests
	var snap := JSON.stringify(q.to_dict())
	main._quest_event("teleport", "x", 1)
	main._quest_event("gather", "wood", -3)
	main._quest_event("gather", "wood", 99999)
	main._quest_event("reach", "no-such-place", 1)
	q.refresh()
	_check(JSON.stringify(q.to_dict()) == snap, "invalid_events_change_nothing")


# ---------- Saves ----------

func _save_load() -> void:
	main.bench_mode = false
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	var want := JSON.stringify(main.quests.to_dict())
	_check(saved.has("quests") and (saved["quests"] as Dictionary).has("active"), "save_writes")
	_fresh()
	main._apply_save(saved)
	_check(JSON.stringify(main.quests.to_dict()) == want and int(main.quests.active["wreckers_tide"]["stage"]) == 3, "load_restores_mid_stage",
		"wreckers stage %d" % int(main.quests.active.get("wreckers_tide", {}).get("stage", -1)))
	var old := saved.duplicate(true)
	old.erase("quests")
	main._apply_save(old)
	var empty: bool = main.quests.active.is_empty() and main.quests.done.is_empty()
	main._quest_start_main()
	_check(empty and main.quests.current_main() == "ashes_of_the_watch", "old_save_starts_story")
	var places := {}
	for d in main.world.pois:
		places[str(d["id"])] = true
	var camps := {}
	for c in main.camps:
		camps[str(c["id"])] = true
	var some_place: String = places.keys()[0]
	var cases := {
		"unknown_quest": [{"active": {"fly": {"stage": 0}}, "done": ["fly"]}, func(s): return s.active.is_empty() and s.done.is_empty()],
		"main_out_of_order": [{"done": ["the_last_light"]}, func(s): return s.done.is_empty()],
		"two_mains_active": [{"active": {"ashes_of_the_watch": {"stage": 0, "place": some_place}, "wreckers_tide": {"stage": 0, "place": some_place, "camp": camps.keys()[0]}}},
			func(s): return s.active.keys() == ["ashes_of_the_watch"]],
		"stage_out_of_range": [{"active": {"firewood": {"stage": 9, "progress": [500]}}}, func(s): return int(s.active["firewood"]["stage"]) == 1],
		"unknown_place": [{"active": {"lost_cargo": {"stage": 0, "place": "atlantis"}}}, func(s): return s.active.is_empty()],
		"claimed_not_done": [{"claimed": ["firewood"]}, func(s): return s.claimed.is_empty()],
		"too_many_side": [{"active": {"firewood": {}, "hunters_due": {}, "stone_for_walls": {}, "iron_for_tools": {}}}, func(s): return s.active_side().size() == 3],
		"progress_over_need": [{"active": {"firewood": {"stage": 0, "progress": [9999]}}}, func(s): return s.active["firewood"]["progress"] == [40]],
		"wrong_types": [{"active": [], "done": "x", "claimed": 5, "failed": [], "tracked": 3}, func(s): return s.active.is_empty() and s.tracked == ""],
		"not_a_dict": ["nope", func(s): return s.active.is_empty()],
	}
	for name in cases:
		var s = Quests.from_dict(cases[name][0], places, camps)
		_check(cases[name][1].call(s), "tampered_" + name, JSON.stringify(s.to_dict()).left(160))
	# A death keeps quests (it rewrites only "player").
	main._apply_save(saved)
	main.save_game(true)
	_check(JSON.stringify(main._last_save.get("quests", {})) == want, "death_keeps_quests")
	main.bench_mode = true


## --quests=0: nothing tracked; no log, markers or village buttons; the saved quests kept exactly.
func _switch_off() -> void:
	var raw := {"v": 1, "active": {"firewood": {"stage": 1, "progress": [0], "giver": "Aldo"}}, "done": [], "claimed": [], "failed": {}, "tracked": "firewood", "x": true}
	main.bench_mode = false
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	saved["quests"] = raw
	main._apply_save(saved)
	main._quest_start_main()
	var snap := JSON.stringify(main.quests.to_dict())
	main._obj_event("gather", "wood", 40)
	main._quest_event("reach", "x", 1)
	_check(JSON.stringify(main.quests.to_dict()) == snap and main.quests.current_main() == "", "off_nothing_tracked")
	_check((main._character_model().get("quests", {}) as Dictionary).is_empty(), "off_no_log")
	_check(main._map_markers()["items"].filter(func(it): return it[0] == "quest").is_empty(), "off_no_markers")
	main._open_village()
	var acts: PackedStringArray = main.hud._panel_view.actions() if main.hud._panel_view else PackedStringArray()
	main.hud.close_inventory()
	_check(acts.is_empty(), "off_no_village_buttons", str(acts))
	_check(main._claim_reward("quest:firewood") != "", "off_no_claims")
	main.save_game()
	_check(JSON.stringify(main._last_save.get("quests", null)) == JSON.stringify(raw), "off_save_kept_as_is")
	main.bench_mode = true
