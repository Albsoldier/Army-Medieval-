## Phase 12A (GRAPHICS_PHASE_12A_PLAYER_PROGRESSION.md): progression, tested
## through the game's own code paths (not the rules alone):
##   xp_*        experience from each activity, by doing it (a tree chopped,
##               a rock mined, a bush picked, a field reaped, a wolf killed
##               with your own strike, a recipe made at a station, gear made,
##               a campfire and a torch, a building left standing past the
##               undo time, one taken back within it, a place discovered,
##               a camp spotted, a dawn reached)
##   caps        a capped activity stops at its daily cap and opens again the next day
##   levels      thresholds, several levels at once, skill points, the highest level
##   learn       buying ranks, refusals (no points, rank at its cap, level too
##               low, unknown skill, a tampered request) change nothing
##   effects     each skill's change, measured in the game's own values
##   save        a save and reload keeps everything; a save from before 12A
##               loads as level 1; a tampered save is repaired; a death keeps it
##   switch      --progression=0: no experience, no effects, the saved
##               progression written back exactly as it was
## Prints PROG_TEST <name> PASS|FAIL <detail>, then PROG_TEST_DONE <passed>/<total>.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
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
	print("PROG_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("PROG_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261207
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	main.clock = main.DAY_LENGTH * 0.3
	if not main.use_progression:
		await _switch_off()
		print("PROG_TEST_DONE %d/%d" % [passed, total])
		quit(0 if passed == total else 1)
		return
	_reset()
	await _xp_sources()
	_caps()
	_levels()
	_learn()
	await _effects()
	await _save_load()
	print("PROG_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _reset(d: Variant = null) -> void:
	main.prog = Progression.from_dict(d)
	main._apply_progression()
	main._yield_carry.clear()
	main._build_pending.clear()


## Total experience earned (all levels' worth), to compare before and after.
func _earned() -> int:
	var t := 0
	for k in main.prog.totals:
		t += int(main.prog.totals[k])
	return t


# ---------- Experience from each activity ----------

## Props of `kind`, nearest first (up to 30).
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


## Stands next to a prop of `kind` and uses it (E), as the game does: at a
## spot where that prop is the nearest one, with nothing E would pick first
## (a building, a fire, a place) in reach.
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
		return {"found": false}
	main.player.equipped = tool
	main.action_cooldown = 0.0
	var before: Dictionary = main.player.inventory.duplicate()
	var xp0 := _earned()
	main._interact()
	var got := {}
	for k in main.player.inventory:
		var d := int(main.player.inventory[k]) - int(before.get(k, 0))
		if d != 0:
			got[k] = d
	return {"found": true, "xp": _earned() - xp0, "got": got}


func _xp_sources() -> void:
	main.world.set_season("summer")
	var p = main.player
	p.has_axe = true
	p.has_pickaxe = true
	var r := _gather("tree", "axe")
	_check(r["found"] and int(r["xp"]) == 1 and int(r["got"].get("wood", 0)) == main.AXE_WOOD, "xp_chop_tree", str(r))
	r = _gather("rock", "pickaxe")
	_check(r["found"] and int(r["xp"]) == 1 and int(r["got"].get("stone", 0)) == main.PICK_STONE, "xp_mine_rock", str(r))
	r = _gather("bush")
	_check(r["found"] and int(r["xp"]) == 3 and int(r["got"].get("berries", 0)) == 3, "xp_pick_bush", str(r))
	# A ripe field reaped by you.
	var xp0 := _earned()
	var fcell := _free_cell()
	var f = main._add_structure("field", fcell)
	f.set_growth(1.0)
	main._harvest_field(f, true)
	_check(_earned() - xp0 == Progression.XP_HARVEST_FIELD, "xp_reap_field", "+%d" % (_earned() - xp0))
	main._remove_structure(fcell)
	# A wolf brought down by your own strike (and none for your soldiers' kills).
	for kind in ["grey", "timber"]:
		var w = Wolf.new()
		w.world = main.world
		w.kind = kind
		w.pos = p.pos + p.facing * 10.0
		main.entities.add_child(w)
		main.wolves.append(w)
		w.hp = 1
		xp0 = _earned()
		main.attack_cooldown = 0.0
		main.blocking = false
		main._attack()
		_check(_earned() - xp0 == int(Progression.XP_KILL[kind]), "xp_kill_" + kind, "+%d (%s)" % [_earned() - xp0, "dead" if w.dead else "alive"])
	var w2 = Wolf.new()
	w2.world = main.world
	main.entities.add_child(w2)
	main.wolves.append(w2)
	xp0 = _earned()
	main._kill_wolf(w2, true)
	_check(_earned() == xp0, "xp_soldiers_kill_gives_none", "+%d" % (_earned() - xp0))
	# Crafting at a station: a tool (once), a recipe (and its first-time extra).
	p.has_axe = false
	for k in p.inventory:
		p.inventory[k] = 200
	xp0 = _earned()
	var axe_recipe := _recipe("axe")
	var made: bool = not axe_recipe.is_empty() and main._make(axe_recipe)
	if made:
		main._craft_xp("axe")
	_check(made and _earned() - xp0 == Progression.XP_CRAFT_TOOL, "xp_craft_tool", "+%d" % (_earned() - xp0))
	p.has_axe = false
	xp0 = _earned()
	if main._make(axe_recipe):
		main._craft_xp("axe")
	_check(_earned() == xp0, "xp_craft_tool_again_gives_none", "+%d (a tool is paid once, e.g. remade after a death)" % (_earned() - xp0))
	var salve := _recipe("salve")
	xp0 = _earned()
	if not salve.is_empty() and main._make(salve):
		main._craft_xp("salve")
	var first := _earned() - xp0
	xp0 = _earned()
	if not salve.is_empty() and main._make(salve):
		main._craft_xp("salve")
	var second := _earned() - xp0
	_check(first == Progression.XP_CRAFT + Progression.XP_FIRST_TIME and second == Progression.XP_CRAFT, "xp_craft_recipe",
		"first +%d, again +%d" % [first, second])
	# Gear: paid by tier, once.
	p.spear_tier = -1
	xp0 = _earned()
	main._make_gear("spear", 1)
	_check(_earned() - xp0 == Progression.XP_GEAR_BASE + Progression.XP_GEAR_PER_TIER, "xp_make_gear", "+%d" % (_earned() - xp0))
	# By hand: a torch, a campfire.
	p.torch_time = 0.0
	xp0 = _earned()
	main._craft("torch")
	_check(_earned() - xp0 == Progression.XP_CRAFT_SMALL + Progression.XP_FIRST_TIME, "xp_torch", "+%d" % (_earned() - xp0))
	for fire in main.campfires.duplicate():
		fire.queue_free()
	main.campfires.clear()
	xp0 = _earned()
	main._craft("campfire")
	_check(_earned() - xp0 == Progression.XP_CAMPFIRE + Progression.XP_FIRST_TIME, "xp_campfire", "+%d" % (_earned() - xp0))
	# Building: paid only once it has stood past the undo time.
	var cell := _free_cell()
	xp0 = _earned()
	var built: bool = cell.x >= 0 and main._try_build("wood_wall", cell)
	main._prog_timer = 1.0
	main._tick_progression(0.0)
	var at_once := _earned() - xp0
	for pb in main._build_pending:
		pb[2] = int(pb[2]) - int(main.UNDO_SECONDS * 1000.0) - 10
		main.buildings[pb[0]].built_ms = pb[2]
	main._prog_timer = 1.0
	main._tick_progression(0.0)
	var later := _earned() - xp0
	var expect: int = main._build_xp("wood_wall") + Progression.XP_FIRST_TIME
	_check(built and at_once == 0 and later == expect, "xp_build_after_undo_time", "at once +%d, after the undo time +%d (expected %d)" % [at_once, later, expect])
	# Built and taken back within the undo time (all materials back): nothing.
	var cell2 := _free_cell()
	xp0 = _earned()
	var built2: bool = cell2.x >= 0 and main._try_build("wood_wall", cell2)
	if built2:
		main._demolish(cell2)
	for pb in main._build_pending:
		pb[2] = int(pb[2]) - int(main.UNDO_SECONDS * 1000.0) - 10
	main._prog_timer = 1.0
	main._tick_progression(0.0)
	_check(built2 and _earned() == xp0 and main._build_pending.is_empty(), "xp_build_undone_gives_none", "+%d" % (_earned() - xp0))
	# Discovering a place, spotting a camp: once each.
	var poi: Dictionary = {}
	for d in main.world.pois:
		if not main.poi_found.has(d["id"]):
			poi = d
			break
	xp0 = _earned()
	main.player.pos = main.world.cell_center(poi["cell"]) + Vector2(20, 0)
	main._update_pois(1.0, true)
	var got_place := _earned() - xp0
	main._update_pois(1.0, true)
	_check(got_place == Progression.XP_PLACE_FOUND and _earned() - xp0 == got_place, "xp_discover_place", "+%d (and nothing the second time)" % got_place)
	var camp: Dictionary = main.camps[0]
	main.camps_found.erase(camp["id"])
	xp0 = _earned()
	main.player.pos = camp["pos"] + Vector2(300, 0)
	main._tick_camps()
	_check(_earned() - xp0 == Progression.XP_CAMP_SPOTTED, "xp_spot_camp", "+%d" % (_earned() - xp0))
	for g in main._camp_guards.values():
		for rr in g:
			if is_instance_valid(rr):
				main.wolves.erase(rr)
				rr.queue_free()
	main._camp_guards.clear()
	bench._go(main.world.cell_center(main.world.spawn_cell))
	# Dawn: once per new day.
	xp0 = _earned()
	main.clock = main.DAY_LENGTH - 0.01
	main._advance_clock(0.02)
	var dawn := _earned() - xp0
	main.prog.dawn_day = main.day
	main._advance_clock(0.0)
	_check(dawn == Progression.XP_DAWN, "xp_dawn", "+%d on day %d" % [dawn, main.day])
	main.clock = main.DAY_LENGTH * 0.3
	for k in p.inventory:
		p.inventory[k] = 0
	await process_frame


func _recipe(id: String) -> Dictionary:
	for st in Structure.RECIPES:
		for r in Structure.RECIPES[st]:
			if r["id"] == id:
				return r
	return {}


func _free_cell() -> Vector2i:
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(2, 30):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r)]:
				if main._build_problem("wood_wall", cell) == "":
					return cell
	return Vector2i(-1, -1)


# ---------- Caps, levels, learning ----------

func _caps() -> void:
	_reset()
	var gained := 0
	for i in 400:
		gained += main._xp("gathering", 1)
	_check(gained == int(Progression.DAILY_CAP["gathering"]), "cap_gathering_per_day", "400 chops give %d (cap %d)" % [gained, Progression.DAILY_CAP["gathering"]])
	var more: int = main._xp("gathering", 5)
	main.day += 1
	var next_day: int = main._xp("gathering", 5)
	main.day -= 1
	_check(more == 0 and next_day == 5, "cap_resets_next_day", "same day +%d, next day +%d" % [more, next_day])
	var other: int = main._xp("combat", 10)
	_check(other == 10, "cap_per_activity", "combat still pays while gathering is capped: +%d" % other)
	var one_off: int = main._xp("exploration", Progression.XP_PLACE_FOUND, "place:test")
	var again: int = main._xp("exploration", Progression.XP_PLACE_FOUND, "place:test")
	_check(one_off == Progression.XP_PLACE_FOUND and again == 0, "one_off_counted_once", "+%d then +%d" % [one_off, again])


func _levels() -> void:
	_reset()
	var need1 := Progression.xp_to_next(1)
	main.prog.award("survival", need1 - 1, 1)
	var lvl_before: int = main.prog.level
	main.prog.award("survival", 1, 1)
	_check(lvl_before == 1 and main.prog.level == 2 and main.prog.xp == 0 and main.prog.points() == 1, "level_threshold",
		"level %d at %d XP, level %d at %d; points %d" % [lvl_before, need1 - 1, main.prog.level, need1, main.prog.points()])
	var big := Progression.xp_to_next(2) + Progression.xp_to_next(3) + 7
	var r: Dictionary = main.prog.award("survival", big, 1)
	_check(int(r["levels"]) == 2 and main.prog.level == 4 and main.prog.xp == 7 and main.prog.points() == 3, "several_levels_at_once",
		"+%d levels, level %d, xp %d, points %d" % [int(r["levels"]), main.prog.level, main.prog.xp, main.prog.points()])
	var curve := []
	for l in range(1, 6):
		curve.append(Progression.xp_to_next(l))
	_check(curve == [80, 197, 334, 485, 648], "level_curve", str(curve))
	main.prog.award("survival", 10000000, 1)
	_check(main.prog.level == Progression.MAX_LEVEL and main.prog.xp == 0 and main.prog.points() == Progression.MAX_LEVEL - 1, "highest_level",
		"level %d, xp %d, points %d" % [main.prog.level, main.prog.xp, main.prog.points()])
	# Level-up feedback: through _xp, the toast names the level.
	_reset()
	main._xp("survival", need1)
	_check(main.prog.level == 2, "level_up_through_game", "level %d" % main.prog.level)


func _learn() -> void:
	_reset({"level": 3})   # 2 points
	var no: String = main._learn_skill("no_such_skill")
	_check(no != "" and main.prog.points() == 2, "learn_unknown_refused", no)
	var a: String = main._learn_skill("quick_hands")
	_check(a == "" and main.prog.rank("quick_hands") == 1 and main.prog.points() == 1, "learn_rank_1", "points left %d" % main.prog.points())
	var b: String = main._learn_skill("quick_hands")
	_check(b != "" and main.prog.rank("quick_hands") == 1 and main.prog.points() == 1, "learn_level_too_low_refused", b)
	main._learn_skill("woodcutter")
	var c: String = main._learn_skill("forager")
	_check(c != "" and main.prog.points() == 0 and main.prog.rank("forager") == 0, "learn_no_points_refused", c)
	_reset({"level": 20})
	for i in 5:
		main._learn_skill("quick_hands")
	_check(main.prog.rank("quick_hands") == 3 and main.prog.points() == 19 - 4, "learn_max_rank", "rank %d, points %d" % [main.prog.rank("quick_hands"), main.prog.points()])
	# A request from the screen goes through _on_inventory_action("learn:<id>").
	main._on_inventory_action("learn:endurance")
	main._on_inventory_action("learn:")
	main._on_inventory_action("learn:../../etc")
	_check(main.prog.rank("endurance") == 1 and main.prog.points() == 14, "learn_from_screen_and_bad_requests", "points %d" % main.prog.points())
	# Spending on the page: Learn, then Confirm.
	_reset({"level": 2})
	var e := InputEventAction.new()
	e.action = "character"
	e.pressed = true
	main._unhandled_input(e)
	var v = main.hud._char_view
	v.show_page("progression")
	v.chosen = "hardy"
	v.queue_redraw()
	var ok: bool = v != null and main.hud.is_character_open()
	if ok:
		v._draw()
		var pressed := _press(v, "learn")
		var not_yet: int = main.prog.rank("hardy")
		v._draw()
		pressed = pressed and _press(v, "confirm")
		_check(pressed and not_yet == 0 and main.prog.rank("hardy") == 1, "learn_on_page_with_confirm", "rank after Learn %d, after Confirm %d" % [not_yet, main.prog.rank("hardy")])
	else:
		_check(false, "learn_on_page_with_confirm", "no screen")
	main.hud.close_character()


## Clicks the screen's region of kind `kind` (as a pointer would).
func _press(v, kind: String) -> bool:
	for reg in v._regions:
		if reg[1] == kind:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = true
			ev.position = (reg[0] as Rect2).get_center()
			v._gui_input(ev)
			return true
	return false


# ---------- Effects, measured in the game's values ----------

func _effects() -> void:
	var p = main.player
	for fire in main.campfires.duplicate():
		fire.queue_free()
	main.campfires.clear()
	p.torch_time = 0.0
	p.lantern = false
	_reset({"level": 20})
	p.equipped = "hands"
	var cd0: float = p.attack_cooldown()
	for i in 3:
		main._learn_skill("quick_hands")
	_check(is_equal_approx(p.attack_cooldown(), cd0 * 0.85), "effect_quick_hands", "%.3f s -> %.3f s" % [cd0, p.attack_cooldown()])
	# Thick Skin: a bite against you with and without it.
	var bite := []
	for with_skill in [false, true]:
		_reset({"level": 20, "ranks": {"thick_skin": 3} if with_skill else {}})
		p.health = 100.0
		p.armour_on = false
		var w = Wolf.new()
		w.world = main.world
		w.kind = "grey"
		w.pos = p.pos + Vector2(6, 0)
		main.entities.add_child(w)
		main.wolves.append(w)
		w.bite_cooldown = 0.0
		main.clock = main.DAY_LENGTH * 0.8
		var h0: float = p.health
		for k in 900:
			main.blocking = false
			main._tick_wolves(1.0 / 60.0)
			if p.health < h0:
				break
		bite.append(h0 - p.health)
		if h0 - p.health <= 0.0:
			print("BITE_DEBUG dist %.1f cd %.2f scared %s" % [w.pos.distance_to(p.pos), w.bite_cooldown, str(w.get("scared"))])
		main.wolves.erase(w)
		w.queue_free()
	_check(bite[0] > 0.0 and is_equal_approx(bite[1], bite[0] * 0.85), "effect_thick_skin", "bite %.2f -> %.2f" % [bite[0], bite[1]])
	# Woodcutter: 3 ranks, +30% wood per axe chop.
	_reset({"level": 20, "ranks": {"woodcutter": 3}})
	p.has_axe = true
	var r := _gather("tree", "axe")
	_check(int(r["got"].get("wood", 0)) == int(main.AXE_WOOD * 1.3), "effect_woodcutter", str(r["got"]))
	# Woodcutter by hand: +10% of 1 wood is one extra every ten chops.
	_reset({"level": 20, "ranks": {"woodcutter": 1}})
	var wood := 0
	for i in 10:
		wood += 1 + main._skill_yield("wood", 1)
	_check(wood == 11, "effect_woodcutter_by_hand", "10 chops by hand give %d wood" % wood)
	_reset({"level": 20, "ranks": {"quarryman": 2}})
	r = _gather("rock", "pickaxe")
	_check(int(r["got"].get("stone", 0)) == int(main.PICK_STONE * 1.2), "effect_quarryman", str(r["got"]))
	_reset({"level": 20, "ranks": {"forager": 2}})
	r = _gather("bush")
	_check(int(r["got"].get("berries", 0)) == 5, "effect_forager", str(r["got"]))
	_reset({"level": 20, "ranks": {"torchmaker": 2}})
	p.torch_time = 0.0
	p.inventory["wood"] = 10
	main._craft("torch")
	_check(is_equal_approx(p.torch_time, 270.0), "effect_torchmaker", "%.0f s" % p.torch_time)
	# Mender: a damaged wall patched.
	_reset({"level": 20, "ranks": {"mender": 2}})
	var cell := _free_cell()
	p.inventory["wood"] = 50
	main._try_build("wood_wall", cell)
	var b = main.buildings[cell]
	var mx: float = Structure.max_hp("wood_wall")
	b.hp = 1.0
	main._use_building(b)
	_check(is_equal_approx(b.hp, minf(1.0 + mx * 0.6, mx)), "effect_mender", "%.0f of %.0f after one patch-up" % [b.hp, mx])
	main._remove_structure(cell)
	main._build_pending.clear()
	# Endurance and Pathfinder: stamina over one second.
	var rec := []
	var spr := []
	for with_skill in [false, true]:
		_reset({"level": 20, "ranks": {"endurance": 3, "pathfinder": 3} if with_skill else {}})
		p.stamina = 10.0
		p._rest_time = 5.0
		p._moving_last = false
		p.recover_stamina(1.0)
		rec.append(p.stamina - 10.0)
		p.stamina = 100.0
		p._winded = false
		p.move(Vector2.RIGHT, 0.5, true)
		spr.append(100.0 - p.stamina)
	_check(is_equal_approx(rec[1], rec[0] * 1.3), "effect_endurance", "%.1f -> %.1f a second" % [rec[0], rec[1]])
	_check(is_equal_approx(spr[1], spr[0] * 0.7), "effect_pathfinder", "%.1f -> %.1f per half second of sprinting" % [spr[0], spr[1]])
	# Hardy: warmth lost on a winter night, away from fire, over a second.
	var cold := []
	for with_skill in [false, true]:
		_reset({"level": 20, "ranks": {"hardy": 2} if with_skill else {}})
		main.world.set_season("winter")
		main.clock = main.DAY_LENGTH * 0.8
		p.warmth = 80.0
		p.torch_time = 0.0
		p.armour_on = false
		for fire in main.campfires.duplicate():
			fire.queue_free()
		main.campfires.clear()
		main._tick_survival(1.0)
		cold.append(80.0 - p.warmth)
	main.world.set_season("summer")
	main.clock = main.DAY_LENGTH * 0.3
	_check(cold[0] > 0.0 and is_equal_approx(cold[1], cold[0] * 0.8), "effect_hardy", "%.3f -> %.3f a second" % [cold[0], cold[1]])
	# Keen Eye: a place at 1.2x the old discovery distance.
	var found := []
	for with_skill in [false, true]:
		_reset({"level": 20, "ranks": {"keen_eye": 2} if with_skill else {}})
		var poi: Dictionary = {}
		for d in main.world.pois:
			if not main.poi_found.has(d["id"]):
				poi = d
				break
		p.pos = main.world.cell_center(poi["cell"]) + Vector2(main.DISCOVER_RADIUS * 1.2, 0)
		main._update_pois(1.0, true)
		found.append(main.poi_found.has(poi["id"]))
	_check(found == [false, true], "effect_keen_eye", "at 1.2x the distance: without %s, with %s" % found)
	bench._go(main.world.cell_center(main.world.spawn_cell))
	# Off: no effects at all.
	_reset({"level": 20, "ranks": {"quick_hands": 3}})
	main.use_progression = false
	main._apply_progression()
	p.equipped = "hands"
	var off_cd: float = p.attack_cooldown()
	main.use_progression = true
	_check(is_equal_approx(off_cd, cd0), "effect_none_when_off", "%.3f s" % off_cd)
	await process_frame


# ---------- Saves ----------

func _save_load() -> void:
	main.bench_mode = false
	main.started = true
	_reset({"level": 6, "xp": 123, "ranks": {"quick_hands": 2, "endurance": 1}, "day": main.day, "today": {"gathering": 40}})
	main.prog.firsts["craft:salve"] = true
	main.save_game()
	var saved: Dictionary = main._last_save
	var pr: Dictionary = saved.get("progression", {})
	_check(int(pr.get("level", 0)) == 6 and int(pr.get("xp", 0)) == 123 and int(pr["ranks"].get("quick_hands", 0)) == 2, "save_writes", JSON.stringify(pr))
	# Reload into a fresh progression.
	_reset()
	main._apply_save(saved)
	var p2 = main.prog
	_check(p2.level == 6 and p2.xp == 123 and p2.rank("quick_hands") == 2 and p2.rank("endurance") == 1 and p2.points() == 5 - 3
		and p2.firsts.has("craft:salve") and int(p2.daily_earned.get("gathering", 0)) == 40, "load_restores",
		"level %d xp %d points %d" % [p2.level, p2.xp, p2.points()])
	_check(main.player.mod("quick_hands") > 0.0, "load_applies_effects", "quick_hands %.2f" % main.player.mod("quick_hands"))
	# A save from before 12A: no progression at all.
	var old := saved.duplicate(true)
	old.erase("progression")
	main._apply_save(old)
	_check(main.prog.level == 1 and main.prog.xp == 0 and main.prog.ranks.is_empty() and main.player.prog_mods.is_empty(), "old_save_defaults", "level %d" % main.prog.level)
	# Tampered saves: repaired, never trusted.
	var cases := {
		"level_out_of_range": [{"level": 999, "xp": -5}, func(q): return q.level == Progression.MAX_LEVEL and q.xp == 0],
		"overspent_ranks": [{"level": 2, "ranks": {"quick_hands": 3, "woodcutter": 3}}, func(q): return q.ranks.is_empty() and q.points() == 1],
		"rank_over_cap": [{"level": 20, "ranks": {"forager": 9}}, func(q): return q.rank("forager") == 2],
		"rank_over_level": [{"level": 5, "ranks": {"quick_hands": 3}}, func(q): return q.rank("quick_hands") == 2],
		"unknown_skill": [{"level": 5, "ranks": {"fly": 3}}, func(q): return q.ranks.is_empty()],
		"wrong_types": [{"level": "x", "ranks": [1, 2], "today": "y", "firsts": 7}, func(q): return q.level == 1 and q.ranks.is_empty()],
		"not_a_dict": ["hello", func(q): return q.level == 1],
		"xp_over_threshold": [{"level": 3, "xp": 99999}, func(q): return q.level == 3 and q.xp == Progression.xp_to_next(3) - 1],
		"capped_today_over_cap": [{"today": {"gathering": 9999}}, func(q): return int(q.daily_earned["gathering"]) == Progression.DAILY_CAP["gathering"]],
	}
	for name in cases:
		var q = Progression.from_dict(cases[name][0])
		_check(cases[name][1].call(q), "tampered_" + name, JSON.stringify(q.to_dict()))
	# A death keeps progression (it rewrites only "player").
	_reset({"level": 4, "ranks": {"hardy": 1}})
	main.save_game(true)
	var after_death: Dictionary = main._last_save
	_check(int(after_death.get("progression", {}).get("level", 0)) == 4 and float(after_death["player"]["health"]) == 100.0, "death_keeps_progression",
		"level %s" % str(after_death.get("progression", {}).get("level", "?")))
	main.bench_mode = true


## --progression=0: no experience, no effects, no page; the save's progression kept as is.
func _switch_off() -> void:
	var raw := {"v": 1, "level": 9, "xp": 77, "ranks": {"quick_hands": 2, "hardy": 1}, "firsts": ["x"], "extra_field_kept": true}
	main.bench_mode = false
	main.started = true
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	saved["progression"] = raw
	main._apply_save(saved)
	var gained: int = main._xp("combat", 50)
	_check(gained == 0, "off_no_xp", "+%d" % gained)
	_check(main.player.prog_mods.is_empty(), "off_no_effects", str(main.player.prog_mods))
	_check((main._character_model().get("progression", {}) as Dictionary).is_empty(), "off_no_page")
	main.save_game()
	var out: Variant = main._last_save.get("progression", null)
	_check(typeof(out) == TYPE_DICTIONARY and JSON.stringify(out) == JSON.stringify(raw), "off_save_kept_as_is", JSON.stringify(out))
	main.bench_mode = true
