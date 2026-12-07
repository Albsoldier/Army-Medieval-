## Phase 12B (GRAPHICS_PHASE_12B_OBJECTIVES_MILESTONES.md): objectives and
## milestones, tested through the game's own code paths:
##   main        the path opens in order; First Light by chopping and mining,
##               Against the Dark by a campfire and a torch, A Place to Work by
##               a workbench (only once it stands past the undo time) and an axe
##   optional    open from the start, independent: wolves you kill (not your
##               soldiers'), berries, a lighthouse
##   multi       objectives with several requirements finish only when all are met
##   milestones  wood, stone, kills, places, nights, buildings, from play
##   claims      a reward paid once (experience through 12A, items), refused
##               when not done, again, unknown, malformed, or with progression off;
##               a milestone tier claimed only when reached
##   events      invalid events change nothing; a finished objective stops counting
##   saves       save and reload; a save from before 12B (milestones read from
##               what's there); tampered saves repaired; a death keeps it
##   switch      --objectives=0: nothing tracked, no Journal, saved objectives kept as is
## Prints OBJ_TEST <name> PASS|FAIL <detail>, then OBJ_TEST_DONE <passed>/<total>.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const Objectives = preload("res://scripts/objectives.gd")
const Wolf = preload("res://scripts/wolf.gd")
const Structure = preload("res://scripts/structure.gd")

var main: Node
var bench
var passed := 0
var total := 0


func _initialize() -> void:
	create_timer(1800.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("OBJ_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("OBJ_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261208
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	main.clock = main.DAY_LENGTH * 0.3
	main.world.set_season("summer")
	if not main.use_objectives:
		await _switch_off()
	else:
		_reset_objectives()
		await _main_path()
		await _optional()
		_events()
		_claims()
		_save_load()
	print("OBJ_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _reset_objectives(d: Variant = null) -> void:
	main.obj = Objectives.from_dict(d)
	main.obj.state_fn = main._obj_state
	main.prog = Progression.new()
	main._apply_progression()
	main._build_pending.clear()


# ---------- Gathering through E (as 12A's test does) ----------

func _near_props(kind: String) -> Array:
	var w = main.world
	var c: Vector2i = w.cell_of(main.player.pos)
	var out := []
	for r in range(1, 160):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				for cell in [c + Vector2i(dx, dy), c + Vector2i(dy, dx)]:
					if w.prop_type(cell) == kind and not out.has(cell):
						out.append(cell)
						if out.size() >= 30:
							return out
	return out


func _gather(kind: String, tool := "hands") -> Dictionary:
	var placed := false
	for cell in _near_props(kind):
		var at: Vector2 = main.world.cell_center(cell)
		for a in 16:
			for d in [10.0, 13.0, 16.0]:
				var spot: Vector2 = at + Vector2.from_angle(a * TAU / 16.0) * d
				if main.world.is_walkable(spot) and main.world.find_prop_near(spot, main.INTERACT_RADIUS) == cell \
						and main._nearest(main.buildings.values(), spot, 30.0) == null and main._nearest(main.campfires, spot, 30.0) == null \
						and main._nearest(main.poi_nodes.values(), spot, 50.0) == null and main._nearest(main.traces, spot, 30.0) == null:
					main.player.pos = spot
					placed = true
					break
			if placed:
				break
		if placed:
			break
	if not placed:
		return {"found": false, "got": {}}
	main.player.equipped = tool
	main.action_cooldown = 0.0
	var before: Dictionary = main.player.inventory.duplicate()
	main._interact()
	var got := {}
	for k in main.player.inventory:
		var d := int(main.player.inventory[k]) - int(before.get(k, 0))
		if d != 0:
			got[k] = d
	return {"found": true, "got": got}


func _free_cell(kind := "wood_wall") -> Vector2i:
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(2, 40):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r)]:
				if main._build_problem(kind, cell) == "":
					return cell
	return Vector2i(-1, -1)


## Builds `kind` with the game's build function, then lets it stand past the undo time.
func _build(kind: String, mature := true) -> Vector2i:
	for k in main.player.inventory:
		main.player.inventory[k] = 500
	var cell := _free_cell(kind)
	if cell.x < 0 or not main._try_build(kind, cell):
		return Vector2i(-1, -1)
	if mature:
		_mature()
	return cell


func _mature() -> void:
	for pb in main._build_pending:
		pb[2] = int(pb[2]) - int(main.UNDO_SECONDS * 1000.0) - 10
		if main.buildings.has(pb[0]):
			main.buildings[pb[0]].built_ms = pb[2]
	main._prog_timer = 1.0
	main._tick_progression(0.0)


# ---------- The main path ----------

func _main_path() -> void:
	var o = main.obj
	var p = main.player
	_check(o.current_main() == "first_light" and o.status("against_the_dark") == "locked" and o.status("wolf_hunter") == "open",
		"main_path_opens_in_order", "open: %s" % o.current_main())
	p.has_axe = true
	p.has_pickaxe = true
	var wood0 := int(o.stats.get("wood", 0))
	var r := _gather("tree", "axe")
	var wood := int(r["got"].get("wood", 0))
	_check(wood == main.AXE_WOOD and o.req_progress("first_light", 0)[0] == 20 and int(o.stats["wood"]) - wood0 == wood,
		"gather_counts_what_you_get", "one axe chop: %d wood -> First Light %s, Woodsman +%d" % [wood, str(o.req_progress("first_light", 0)), int(o.stats["wood"]) - wood0])
	_check(o.status("first_light") == "open", "multi_requirement_waits_for_all", "wood done, stone %s: %s" % [str(o.req_progress("first_light", 1)), o.status("first_light")])
	r = _gather("rock", "pickaxe")
	_check(o.status("first_light") == "done" and o.current_main() == "against_the_dark", "main_completes_and_opens_next",
		"First Light %s; open now: %s" % [o.status("first_light"), o.current_main()])
	# Against the Dark: a campfire and a torch, made by hand.
	for fire in main.campfires.duplicate():
		fire.queue_free()
	main.campfires.clear()
	p.inventory["wood"] = 50
	p.inventory["stone"] = 50
	p.torch_time = 0.0
	main._craft("campfire")
	var half: String = o.status("against_the_dark")
	main._craft("torch")
	_check(half == "open" and o.status("against_the_dark") == "done", "craft_requirements", "after the campfire %s, after the torch %s" % [half, o.status("against_the_dark")])
	# A Place to Work: a workbench (counted only once it stands) and an axe (you have one).
	var cell := _build("workbench", false)
	var before: String = o.status("a_place_to_work")
	_mature()
	_check(cell.x >= 0 and before == "open" and o.status("a_place_to_work") == "done", "building_counts_once_it_stands",
		"at once %s, after the undo time %s" % [before, o.status("a_place_to_work")])
	# Shelter: built then taken back within the undo time doesn't count.
	var tent := _build("tent", false)
	main._demolish(tent)
	_mature()
	_check(o.req_progress("shelter", 0)[0] == 0, "undone_building_doesnt_count", "tent %s" % str(o.req_progress("shelter", 0)))
	await process_frame


# ---------- Optional objectives and milestones ----------

func _optional() -> void:
	var o = main.obj
	var p = main.player
	for fire in main.campfires.duplicate():
		fire.queue_free()
	main.campfires.clear()
	p.torch_time = 0.0
	# Your own kills count; your soldiers' don't.
	var kills0 := int(o.stats.get("kills", 0))
	for i in 2:
		var w = Wolf.new()
		w.world = main.world
		w.kind = "grey"
		w.pos = p.pos + p.facing * 10.0
		main.entities.add_child(w)
		main.wolves.append(w)
		w.hp = 1
		main.attack_cooldown = 0.0
		main.blocking = false
		main._attack()
	var w2 = Wolf.new()
	w2.world = main.world
	main.entities.add_child(w2)
	main.wolves.append(w2)
	main._kill_wolf(w2, true)
	_check(o.req_progress("wolf_hunter", 0)[0] == 2 and int(o.stats["kills"]) - kills0 == 2, "optional_kills_yours_only",
		"Wolf Hunter %s, Slayer +%d" % [str(o.req_progress("wolf_hunter", 0)), int(o.stats["kills"]) - kills0])
	var r := _gather("bush")
	_check(o.req_progress("forager", 0)[0] == int(r["got"].get("berries", 0)) and o.req_progress("forager", 0)[0] > 0, "optional_berries",
		"Forager %s" % str(o.req_progress("forager", 0)))
	_check(o.current_main() == "shelter", "optional_independent_of_main", "the main path is still at %s" % o.current_main())
	# A lighthouse found: Keeper's Light, the Explorer milestone, nothing else.
	var light: Dictionary = {}
	for d in main.world.pois:
		if d["type"] == "lighthouse" and not main.poi_found.has(d["id"]):
			light = d
			break
	var places0 := int(o.stats.get("places", 0))
	p.pos = main.world.cell_center(light["cell"]) + Vector2(20, 0)
	main._update_pois(1.0, true)
	_check(o.status("keepers_light") == "done" and int(o.stats["places"]) == places0 + 1, "state_requirement_place",
		"Keeper's Light %s, places %d -> %d" % [o.status("keepers_light"), places0, int(o.stats["places"])])
	bench._go(main.world.cell_center(main.world.spawn_cell))
	# A dawn: Survivor counts it.
	var nights0 := int(o.stats.get("nights", 0))
	main.clock = main.DAY_LENGTH - 0.01
	main._advance_clock(0.02)
	main.clock = main.DAY_LENGTH * 0.3
	_check(int(o.stats["nights"]) == nights0 + 1, "milestone_nights", "%d -> %d" % [nights0, int(o.stats["nights"])])
	var built0 := int(o.stats.get("built", 0))
	_build("wood_wall")
	_check(int(o.stats["built"]) == built0 + 1, "milestone_buildings", "%d -> %d" % [built0, int(o.stats["built"])])
	await process_frame


func _events() -> void:
	var o = main.obj
	var snap := JSON.stringify(o.to_dict())
	o.event("gather", "wood", -5)
	o.event("gather", "wood", 0)
	o.event("gather", "wood", 5000)
	o.event("teleport", "", 1)
	o.refresh()
	o.refresh()
	_check(JSON.stringify(o.to_dict()) == snap, "invalid_events_change_nothing", "negative, zero, oversized, unknown; refresh twice")
	# A finished objective stops counting (its progress is cleared; it stays done).
	o.event("gather", "wood", 50)
	_check(not o.progress.has("first_light") and o.status("first_light") == "done", "done_stops_counting")
	_check(o.claimable() >= 4, "claimable_count", "%d rewards waiting" % o.claimable())


# ---------- Claims ----------

func _claims() -> void:
	var o = main.obj
	var p = main.player
	for k in p.inventory:
		p.inventory[k] = 0
	var xp0: int = int(main.prog.totals.get("objectives", 0))
	var why: String = main._claim_reward("obj:against_the_dark")
	var paid: int = int(main.prog.totals.get("objectives", 0)) - xp0
	_check(why == "" and paid == 30 and p.count("berries") == 6 and o.status("against_the_dark") == "claimed", "claim_pays_xp_and_items",
		"+%d XP, %d berries" % [paid, p.count("berries")])
	why = main._claim_reward("obj:against_the_dark")
	_check(why != "" and int(main.prog.totals.get("objectives", 0)) - xp0 == 30 and p.count("berries") == 6, "claim_twice_refused", why)
	why = main._claim_reward("obj:the_long_night")
	_check(why != "" and o.status("the_long_night") == "locked", "claim_not_done_refused", why)
	var bad := []
	for req in ["obj:no_such", "ms:no_such", "obj:", "x:first_light", "first_light", "obj:first_light:extra", ""]:
		bad.append(main._claim_reward(req) != "")
	_check(not bad.has(false), "claim_malformed_refused", str(bad))
	# The screen's action string reaches the same check.
	main._on_inventory_action("claim:obj:first_light")
	_check(o.status("first_light") == "claimed", "claim_from_screen", o.status("first_light"))
	# Even if the Journal's record of a claim is lost, 12A's one-off key stops a second payment.
	o.claimed.erase("first_light")
	var before: int = int(main.prog.totals.get("objectives", 0))
	why = main._claim_reward("obj:first_light")
	_check(why != "" and int(main.prog.totals.get("objectives", 0)) == before, "duplicate_blocked_by_12a_key", why)
	# With progression off: refused, and the reward still waits.
	main.use_progression = false
	why = main._claim_reward("obj:a_place_to_work")
	main.use_progression = true
	_check(why != "" and o.status("a_place_to_work") == "done", "claim_needs_progression", why)
	# Milestones: a reached tier once; an unreached one refused.
	o.stats["wood"] = 120
	var ms_ok: String = main._claim_reward("ms:woodsman")
	var ms_again: String = main._claim_reward("ms:woodsman")
	_check(ms_ok == "" and ms_again != "" and int(o.ms_claimed["woodsman"]) == 1, "milestone_claim_once_per_tier", "%s / %s" % [ms_ok, ms_again])
	o.stats["wood"] = 600
	_check(main._claim_reward("ms:woodsman") == "" and int(o.ms_claimed["woodsman"]) == 2, "milestone_next_tier")
	# The page: Claim on the card.
	var e := InputEventAction.new()
	e.action = "journal"
	e.pressed = true
	main._unhandled_input(e)
	var v = main.hud._char_view
	var opened: bool = v != null and main.hud.is_character_open() and v.page == "journal"
	if opened:
		v.jchosen = "obj:a_place_to_work"
		v._draw()
		var clicked := false
		for reg in v._regions:
			if reg[1] == "claim":
				var ev := InputEventMouseButton.new()
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.pressed = true
				ev.position = (reg[0] as Rect2).get_center()
				v._gui_input(ev)
				clicked = true
				break
		_check(clicked and o.status("a_place_to_work") == "claimed", "claim_on_page", o.status("a_place_to_work"))
	else:
		_check(false, "claim_on_page", "J didn't open the Journal")
	main.hud.close_character()


# ---------- Saves ----------

func _save_load() -> void:
	main.bench_mode = false
	main.started = true
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	var od: Dictionary = saved.get("objectives", {})
	_check(od.has("done") and od.has("claimed") and od.has("stats") and od.has("ms"), "save_writes", JSON.stringify(od).left(200))
	var want := JSON.stringify(main.obj.to_dict())
	_reset_objectives()
	main._apply_save(saved)
	_check(JSON.stringify(main.obj.to_dict()) == want, "load_restores", "")
	# A save from before 12B.
	var old := saved.duplicate(true)
	old.erase("objectives")
	main._apply_save(old)
	var o = main.obj
	_check(o.current_main() == "first_light" and o.claimed.is_empty() and int(o.stats["places"]) == main.poi_found.size()
		and int(o.stats["built"]) == main.buildings.size() and int(o.stats["nights"]) == maxi(main.day - 1, 0), "old_save_defaults",
		"path at %s; places %d, buildings %d, nights %d" % [o.current_main(), int(o.stats["places"]), int(o.stats["built"]), int(o.stats["nights"])])
	# Tampered saves, repaired.
	var cases := {
		"done_out_of_order": [{"done": ["shelter", "a_village"]}, func(q): return q.done.is_empty()],
		"claimed_not_done": [{"done": ["first_light"], "claimed": ["first_light", "shelter", "forager"]}, func(q): return q.claimed.keys() == ["first_light"]],
		"unknown_ids": [{"done": ["fly"], "claimed": ["fly"], "progress": {"fly": [9]}, "ms": {"fly": 3}}, func(q): return q.done.is_empty() and q.progress.is_empty() and q.ms_claimed.is_empty()],
		"progress_over_need": [{"progress": {"first_light": [999, -4]}}, func(q): return q.progress["first_light"] == [20, 0]],
		"milestone_over_reached": [{"stats": {"wood": 150}, "ms": {"woodsman": 4}}, func(q): return int(q.ms_claimed["woodsman"]) == 1],
		"wrong_types": [{"done": "x", "claimed": 3, "progress": [], "stats": "y", "ms": []}, func(q): return q.done.is_empty() and q.stats.is_empty()],
		"not_a_dict": ["hello", func(q): return q.current_main() == "first_light"],
		"stat_negative": [{"stats": {"wood": -50, "kills": 1e12}}, func(q): return int(q.stats["wood"]) == 0 and int(q.stats["kills"]) == Objectives.STAT_MAX],
	}
	for name in cases:
		var q = Objectives.from_dict(cases[name][0])
		_check(cases[name][1].call(q), "tampered_" + name, JSON.stringify(q.to_dict()).left(160))
	# A death keeps the Journal (it rewrites only "player").
	main.obj = Objectives.from_dict({"done": ["first_light"], "stats": {"wood": 77}})
	main.obj.state_fn = main._obj_state
	main.save_game(true)
	var after: Dictionary = main._last_save
	_check(after.get("objectives", {}).get("done", []) == ["first_light"] and int(after["objectives"]["stats"]["wood"]) == 77, "death_keeps_objectives")
	main.bench_mode = true


## --objectives=0: nothing tracked, no Journal; the save's objectives kept exactly.
func _switch_off() -> void:
	var raw := {"v": 1, "done": ["first_light"], "claimed": [], "stats": {"wood": 12}, "ms": {}, "extra": [1, 2]}
	main.bench_mode = false
	main.started = true
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	saved["objectives"] = raw
	main._apply_save(saved)
	var snap := JSON.stringify(main.obj.to_dict())
	main._obj_event("gather", "wood", 20)
	main._obj_refresh()
	_check(JSON.stringify(main.obj.to_dict()) == snap, "off_nothing_tracked")
	_check((main._character_model().get("journal", {}) as Dictionary).is_empty(), "off_no_journal")
	_check(main._claim_reward("obj:first_light") != "", "off_no_claims")
	var pause_actions: Array = main._pause_model()["items"].map(func(it): return it["action"])
	_check(not pause_actions.has("journal"), "off_no_pause_entry", str(pause_actions))
	main.save_game()
	_check(JSON.stringify(main._last_save.get("objectives", null)) == JSON.stringify(raw), "off_save_kept_as_is", JSON.stringify(main._last_save.get("objectives", null)))
	main.bench_mode = true
