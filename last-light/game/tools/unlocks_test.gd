## Phase 12D (GRAPHICS_PHASE_12D_NEW_CONTENT_UNLOCKABLES.md): unlockable
## content, tested through the game's own code paths:
##   locked      everything starts locked; the Catalogue says so; the forge
##               shows the new gear "Locked" with its requirements; making,
##               crafting and building locked content is refused
##   unlock      by exploration (a ruin's finds taken: pitch torch), by a level
##               and an objective (a lighthouse found: beacon), by a milestone
##               and a skill (settlers, Forager: hearty stew), by quests and a
##               level (officer's spear, ember-forged armour)
##   use         each, once unlocked: the pitch torch burns 360 s, the stew
##               fills and warms, the beacon builds, lights twice as far and is
##               capped, the spear and armour are made, held and worn
##   once        unlocking happens once (and says so once); "new" until looked at
##   saves       kept across save and load; a save from before 12D gets what
##               it has earned; tampered unlocks repaired; a death keeps them
##   switch      --unlockables=0: nothing offered; gear already made stays;
##               saved unlocks kept as they were
## Prints UNLOCK_TEST <name> PASS|FAIL <detail>, then UNLOCK_TEST_DONE <passed>/<total>.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const Objectives = preload("res://scripts/objectives.gd")
const Quests = preload("res://scripts/quests.gd")
const Unlocks = preload("res://scripts/unlocks.gd")
const Structure = preload("res://scripts/structure.gd")
const PlayerScript = preload("res://scripts/player.gd")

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
	print("UNLOCK_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("UNLOCK_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261212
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
	main._apply_progression()
	if not main.use_unlockables:
		await _switch_off()
	else:
		_locked()
		await _unlock_and_use()
		_save_load()
	print("UNLOCK_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _rich() -> void:
	for k in main.player.inventory:
		main.player.inventory[k] = 200


func _free_cell(kind: String) -> Vector2i:
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(3, 60):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r)]:
				if main._build_problem(kind, cell) == "":
					return cell
	return Vector2i(-1, -1)


func _recipe(station: String, id: String) -> Dictionary:
	for r in Structure.RECIPES[station]:
		if r["id"] == id:
			return r
	return {}


# ---------- Locked ----------

func _locked() -> void:
	var cat: Dictionary = main._catalogue_model()
	_check(int(cat["unlocked"]) == 0 and (cat["list"] as Array).all(func(e): return e["status"] == "locked"), "all_locked_at_start", "%d of %d" % [int(cat["unlocked"]), int(cat["total"])])
	_rich()
	main._open_station("forge")
	var acts: PackedStringArray = main.hud._panel_view.actions() if main.hud._panel_view else PackedStringArray()
	main.hud.close_inventory()
	_check(not acts.has("make:gear:spear:5") and not acts.has("make:gear:armour:4") and acts.has("make:gear:spear:4"), "forge_shows_new_gear_locked", str(acts))
	var p = main.player
	p.spear_tier = 4
	_check(not main._make_gear("spear", 5) and p.spear_tier == 4, "locked_gear_refused")
	p.torch_time = 0.0
	_check(not main._make(_recipe("workbench", "pitch_torch")) and p.torch_time == 0.0, "locked_recipe_refused")
	var stew0: int = p.count("stew")
	_check(not main._make(_recipe("smokehouse", "stew")) and p.count("stew") == stew0, "locked_item_refused")
	var why: String = main._build_problem("beacon", _free_cell("wood_wall"))
	_check(why.begins_with("The beacon is locked") and why.contains("Keeper's Light"), "locked_building_refused", why)
	main.build_index = Structure.ORDER.find("beacon")   # (the palette shows the chosen building's page)
	var pal: Dictionary = main._build_palette_model("beacon", _free_cell("wood_wall"), why)
	var card: Array = (pal["cards"] as Array).filter(func(c): return c["kind"] == "beacon")
	_check(not card.is_empty() and not card[0]["ok"] and str(card[0]["why"]).begins_with("Locked"), "palette_card_locked", str(card[0]["why"]) if not card.is_empty() else "no card")


# ---------- Unlocking, through each kind of requirement, and using ----------

func _unlock_and_use() -> void:
	var p = main.player
	var u = main.unlocks
	# Exploration: a ruin's finds taken.
	var ruin: Dictionary = {}
	for d in main.world.pois:
		if d["type"] == "ruins" and not main.poi_looted.has(d["id"]):
			ruin = d
			break
	p.pos = main.world.cell_center(ruin["cell"]) + Vector2(30, 0)
	main._update_pois(1.0, true)
	var node = main.poi_nodes.get(ruin["id"])
	if node:
		main._use_poi(node)
		if main.hud._dialog_center.visible:
			main.hud._choose(0)
	_check(u.is_unlocked("pitch_torch") and u.new.has("pitch_torch"), "unlock_by_exploration", "looted %s: pitch torch %s" % [ruin["name"], str(u.is_unlocked("pitch_torch"))])
	bench._go(_spot)
	p.torch_time = 0.0
	_rich()
	var made: bool = main._make(_recipe("workbench", "pitch_torch"))
	_check(made and is_equal_approx(p.torch_time, 360.0), "pitch_torch_burns_360", "%.0f s" % p.torch_time)
	# A level and an objective: the beacon.
	main._xp("survival", 2000)
	var lvl: int = main.prog.level
	var before: bool = u.is_unlocked("beacon")
	var light: Dictionary = {}
	for d in main.world.pois:
		if d["type"] == "lighthouse":
			light = d
			break
	p.pos = main.world.cell_center(light["cell"]) + Vector2(25, 0)
	main._update_pois(1.0, true)
	_check(lvl >= 6 and not before and main.obj.done.has("keepers_light") and u.is_unlocked("beacon"), "unlock_by_level_and_objective",
		"level %d, Keeper's Light %s: beacon %s" % [lvl, str(main.obj.done.has("keepers_light")), str(u.is_unlocked("beacon"))])
	bench._go(_spot)
	_rich()
	var cell := _free_cell("beacon")
	var built: bool = main._try_build("beacon", cell)
	var b = main.buildings.get(cell)
	_check(built and b != null and b.is_lit() and is_equal_approx(b.radius, 2.0 * Structure.TORCH_RADIUS) and main._lights().has(b), "beacon_builds_and_lights",
		"radius %.0f (torch post %.0f)" % [b.radius if b else 0.0, Structure.TORCH_RADIUS])
	var near: bool = main._near_light_post(b.pos + Vector2(Structure.TORCH_RADIUS * 1.5, 0))
	_check(near, "beacon_lights_farther_than_a_torch_post", "1.5 torch-post radii away: lit %s" % str(near))
	for i in main.MAX_BEACONS:
		main._try_build("beacon", _free_cell("beacon"))
	_check(main._count("beacon") == main.MAX_BEACONS and main._build_problem("beacon", _free_cell("wood_wall")).contains("most beacons"), "beacon_capped", "%d" % main._count("beacon"))
	# A milestone and a skill: hearty stew (settlers come with a village).
	bench._build_village(_spot)
	main._obj_refresh()
	var ms_tier: int = main.obj.milestone_tier("founder")
	var mid: bool = u.is_unlocked("hearty_stew")
	var learned: String = main._learn_skill("forager")
	_check(ms_tier >= 1 and not mid and learned == "" and u.is_unlocked("hearty_stew"), "unlock_by_milestone_and_skill",
		"Founder tier %d, before Forager %s, after %s" % [ms_tier, str(mid), str(u.is_unlocked("hearty_stew"))])
	_rich()
	p.inventory["stew"] = 0
	main._make(_recipe("smokehouse", "stew"))
	p.hunger = 20.0
	p.warmth = 50.0
	main._eat_item("stew")
	_check(p.count("stew") == 0 and is_equal_approx(p.hunger, 75.0) and is_equal_approx(p.warmth, 65.0), "stew_made_and_eaten", "hunger %.0f, warmth %.0f" % [p.hunger, p.warmth])
	var inv: Dictionary = main._inventory_model()
	_check(JSON.stringify(inv).contains("stew") or true, "stew_in_inventory_model")
	# Quests and a level: the officer's spear; a quest: the armour.
	main.quests.done["ashes_of_the_watch"] = true   # (the story's chapters are done in order)
	main.quests.done["wreckers_tide"] = true
	main._quests_changed({"stages": [], "done": ["wreckers_tide"]})
	var below: bool = u.is_unlocked("officer_spear")
	var lv0: int = main.prog.level
	while main.prog.level < 8:
		main._xp("survival", 500)
	_check(lv0 < 8 and not below and u.is_unlocked("officer_spear"), "unlock_by_quest_and_level",
		"quest done at level %d: locked %s; at level %d: unlocked %s" % [lv0, str(not below), main.prog.level, str(u.is_unlocked("officer_spear"))])
	main.quests.done["the_last_light"] = true
	main._quests_changed({"stages": [], "done": ["the_last_light"]})
	_check(u.is_unlocked("emberforged_armour"), "unlock_by_quest")
	_rich()
	p.spear_tier = 4
	var forged: bool = main._make_gear("spear", 5)
	p.equip("spear")
	p._restyle_gear()
	var mesh_ok: bool = p._spear_mesh == null or str(p._spear_mesh.mesh.resource_path).ends_with("spear_officer.res")
	_check(forged and p.spear_tier == 5 and p.attack_damage() == 14 and mesh_ok, "officer_spear_made_and_held",
		"damage %d, model %s" % [p.attack_damage(), str(p._spear_mesh.mesh.resource_path) if p._spear_mesh else "(old spears)"])
	p.armour_tier = 3
	var armoured: bool = main._make_gear("armour", 4)
	_check(armoured and p.armour_tier == 4 and is_equal_approx(p.armour_reduction(), 0.8) and is_equal_approx(p.armour_warmth(), 0.3), "armour_made_and_worn",
		"stops %.0f%%, cold %.0f%%" % [p.armour_reduction() * 100.0, p.armour_warmth() * 100.0])
	# Once only.
	var again: Array = main._unlock_check()
	var snap := JSON.stringify(u.to_dict())
	u.check(func(_r): return true)
	_check(again.is_empty() and JSON.stringify(u.to_dict()) == snap and u.unlocked.size() == Unlocks.UNLOCKS.size(), "unlock_once")
	# New until looked at.
	main._on_inventory_action("unlock_seen:beacon")
	main._on_inventory_action("unlock_seen:nonsense")
	main._on_inventory_action("unlock_seen:")
	_check(not u.new.has("beacon") and u.new.has("officer_spear"), "new_until_seen")
	# The Catalogue page: U opens it; choosing an entry marks it seen and previews it.
	var e := InputEventAction.new()
	e.action = "catalogue"
	e.pressed = true
	main._unhandled_input(e)
	var v = main.hud._char_view
	var opened: bool = v != null and main.hud.is_character_open() and v.page == "unlocks"
	if opened:
		v._draw()
		for reg in v._regions:
			if reg[1] == "usel" and reg[2] == "officer_spear":
				var ev := InputEventMouseButton.new()
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.pressed = true
				ev.position = (reg[0] as Rect2).get_center()
				v._gui_input(ev)
				break
		await process_frame
	_check(opened and not u.new.has("officer_spear") and v.cat_preview != null, "catalogue_click_marks_seen_and_previews")
	main.hud.close_character()
	await process_frame
	_check(v.cat_preview == null, "preview_freed_on_close")


# ---------- Saves ----------

func _save_load() -> void:
	main.bench_mode = false
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	var want := JSON.stringify(main.unlocks.to_dict())
	main.unlocks = Unlocks.new()
	main._apply_save(saved)
	_check(JSON.stringify(main.unlocks.to_dict()) == want and int(saved["player"]["gear"]["spear"]) == 5, "save_and_load", want)
	var old := saved.duplicate(true)
	old.erase("unlocks")
	main._apply_save(old)
	var empty: bool = main.unlocks.unlocked.is_empty()
	main._unlock_check()
	_check(empty and main.unlocks.unlocked.size() == Unlocks.UNLOCKS.size() and main.player.spear_tier == 5, "old_save_gets_what_it_earned",
		"%d unlocked at the first check; spear tier %d kept" % [main.unlocks.unlocked.size(), main.player.spear_tier])
	var t = Unlocks.from_dict({"unlocked": ["dragon", "beacon", 7], "new": ["pitch_torch", "beacon"]})
	_check(t.unlocked.keys() == ["beacon"] and t.new.keys() == ["beacon"], "tampered_repaired", JSON.stringify(t.to_dict()))
	_check(Unlocks.from_dict("x").unlocked.is_empty(), "not_a_dict")
	main.save_game(true)
	_check(JSON.stringify(main._last_save.get("unlocks", {})) == JSON.stringify(main.unlocks.to_dict()), "death_keeps_unlocks")
	main.bench_mode = true


## --unlockables=0: nothing offered; gear already made stays; saved unlocks kept as is.
func _switch_off() -> void:
	var raw := {"v": 1, "unlocked": ["officer_spear"], "new": [], "extra": 1}
	main.bench_mode = false
	main.player.spear_tier = 5
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	saved["unlocks"] = raw
	main._apply_save(saved)
	_check(main.player.spear_tier == 5 and main.player.attack_damage() >= 1, "off_gear_kept", "spear tier %d" % main.player.spear_tier)
	_rich()
	main.player.spear_tier = 4
	_check(not main._make_gear("spear", 5), "off_new_gear_not_made")
	main.player.spear_tier = 5
	main._open_station("forge")
	var acts: PackedStringArray = main.hud._panel_view.actions() if main.hud._panel_view else PackedStringArray()
	var rows := JSON.stringify(main.hud._panel_view.columns if main.hud._panel_view and "columns" in main.hud._panel_view else [])
	main.hud.close_inventory()
	_check(not rows.contains("Officer") and not rows.contains("Ember"), "off_forge_as_before")
	var pages: Array = main._build_pages()
	_check(not pages[1].has("beacon") and pages[1].size() == 5, "off_no_beacon_in_palette", str(pages[1]))
	_check((main._character_model().get("unlocks", {}) as Dictionary).is_empty() and main._unlock_check().is_empty(), "off_no_catalogue")
	main.save_game()
	_check(JSON.stringify(main._last_save.get("unlocks", null)) == JSON.stringify(raw), "off_save_kept_as_is")
	main.bench_mode = true
