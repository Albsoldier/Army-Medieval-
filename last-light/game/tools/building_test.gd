## Phase 14A (GRAPHICS_PHASE_14A_ADVANCED_BUILDING_SYSTEM.md): the building
## system, through the game's own code paths:
##   data        every building in one category; the palette's pages and keys
##               as before; costs and health exactly as before (a copy of the
##               table on main before 14A)
##   placement   every one of the 18 buildings placed where it may go (its
##               cost paid exactly, full health); refused where it may not
##               (your tile, another building, water, a dock inland), nothing
##               paid
##   preview     the markers: green where it can go, red where it can't, gold
##               over a building (whose card shows, with its cost and refund,
##               and which gets a selection frame); the ghost turns colour
##               without being made again; the reach square past your reach
##   turning     R and Shift+R turn a building with a front; walls, docks and
##               posts don't; a building keeps its facing
##   building    it rises, then stands at full size; the tile pulses
##   taking down the refund as before (everything within the undo time)
##   saves       facings saved and loaded; a save from before 14A loads as
##               before (every building facing the default way); the rows of
##               "structures" unchanged
##   switch      --buildSystem=0: 8D's build mode; R doesn't turn; facings in a
##               save kept as they were
## Prints BUILD_TEST <name> PASS|FAIL <detail>, then BUILD_TEST_DONE <passed>/<total>.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Catalog = preload("res://scripts/building_catalog.gd")
const Unlocks = preload("res://scripts/unlocks.gd")

## structure.gd TYPES on main before 14A (27018ab): cost and health of each.
const BEFORE := {
	"wood_wall": [{"wood": 4}, 100], "stone_wall": [{"stone": 3, "wood": 1}, 250], "gate": [{"wood": 6}, 120],
	"torch_post": [{"wood": 2, "stone": 1}, 60], "chest": [{"wood": 8}, 80], "tent": [{"wood": 10, "berries": 3}, 80],
	"barracks": [{"wood": 20, "stone": 10}, 300], "workbench": [{"wood": 8, "stone": 4}, 120], "forge": [{"stone": 12, "wood": 6}, 200],
	"smokehouse": [{"wood": 10, "stone": 4}, 150], "dock": [{"wood": 12, "stone": 2}, 150], "vault": [{"wood": 16, "iron": 6, "gold": 2}, 400],
	"archer_tower": [{"wood": 20, "stone": 8}, 350], "spike_trap": [{"wood": 6, "iron": 1}, 100], "oil_gate": [{"wood": 10, "stone": 4, "iron": 4}, 260],
	"field": [{"wood": 4, "berries": 2}, 60], "house": [{"wood": 24, "stone": 6}, 250], "beacon": [{"stone": 10, "wood": 6, "iron": 2}, 220],
}
const PAGES_BEFORE := [["wood_wall", "stone_wall", "gate", "torch_post", "chest", "tent", "barracks",
	"workbench", "forge", "smokehouse", "dock", "vault"], ["archer_tower", "spike_trap", "oil_gate", "field", "house", "beacon"]]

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
	print("BUILD_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("BUILD_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261214
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	main.wolf_spawn_timer = 1e9
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()
	_spot = spots["empty"]
	bench._go(_spot)
	main.home = _spot
	main.clock = main.DAY_LENGTH * 0.3
	main.started = true
	main.unlocks.unlocked["beacon"] = true
	_rich()
	_data()
	if main.use_build_system:
		await _placement()
		await _preview_and_turning()
		_save_load()
	else:
		await _switch_off()
	print("BUILD_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _rich() -> void:
	for k in main.player.inventory:
		main.player.inventory[k] = 500


## A free tile near you where `kind` may go ("" problem), or (-1, -1).
func _free_cell(kind: String, near: Vector2i = Vector2i(-99999, 0)) -> Vector2i:
	var c: Vector2i = main.world.cell_of(main.player.pos) if near.x == -99999 else near
	for r in range(2, 80):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r), c + Vector2i(r, dx), c + Vector2i(-r, dx)]:
				if main._build_problem(kind, cell) == "":
					return cell
	return Vector2i(-1, -1)


# ---------- Data ----------

func _data() -> void:
	var missing := Structure.TYPES.keys().filter(func(k): return Catalog.category(k).is_empty())
	var extra := Catalog.CATEGORY_OF.keys().filter(func(k): return not Structure.TYPES.has(k))
	_check(missing.is_empty() and extra.is_empty(), "every_building_in_one_category", "missing %s, extra %s" % [missing, extra])
	_check(Catalog.pages(Structure.ORDER) == PAGES_BEFORE and Structure.PAGES == PAGES_BEFORE and main._build_pages() == PAGES_BEFORE, "pages_and_keys_as_before",
		str(Catalog.pages(Structure.ORDER)))
	# Each category runs together on its page (one group label each).
	var runs_ok := true
	for page in Catalog.pages(Structure.ORDER):
		var seen := []
		var last := ""
		for k in page:
			var c := str(Catalog.CATEGORY_OF[k])
			if c != last:
				if c in seen:
					runs_ok = false
				seen.append(c)
				last = c
	_check(runs_ok, "categories_run_together")
	var changed := []
	for k in BEFORE:
		var info: Dictionary = Structure.TYPES.get(k, {})
		if info.get("cost", {}) != BEFORE[k][0] or int(info.get("hp", -1)) != int(BEFORE[k][1]):
			changed.append(k)
	_check(changed.is_empty() and Structure.TYPES.size() == BEFORE.size(), "costs_and_health_unchanged", str(changed))


# ---------- Placement, building, taking down ----------

func _placement() -> void:
	var p = main.player
	var placed := []
	var bad := []
	for kind in Structure.ORDER:
		_rich()
		var cell := Vector2i(-1, -1)
		if kind == "dock":
			# The water's edge: search wider from the island's shore near you.
			var c0: Vector2i = main.world.cell_of(p.pos)
			for r in range(2, 200):
				for dx in range(-r, r + 1):
					for c in [c0 + Vector2i(dx, r), c0 + Vector2i(dx, -r), c0 + Vector2i(r, dx), c0 + Vector2i(-r, dx)]:
						if cell.x < 0 and main._build_problem("dock", c) == "":
							cell = c
				if cell.x >= 0:
					break
			if cell.x >= 0:
				p.pos = main.world.cell_center(cell) + Vector2(0, 0)
				# Stand beside it (not on it).
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if main.world.is_walkable(main.world.cell_center(cell + d)):
						p.pos = main.world.cell_center(cell + d)
						break
		else:
			bench._go(_spot)
			cell = _free_cell(kind)
		if cell.x < 0:
			bad.append(kind + " (no tile)")
			continue
		var inv: Dictionary = p.inventory.duplicate()
		var ok: bool = main._try_build(kind, cell)
		var b = main.buildings.get(cell)
		var paid := true
		var cost: Dictionary = Structure.info(kind)["cost"]
		for item in inv:
			if p.count(item) != int(inv[item]) - int(cost.get(item, 0)):
				paid = false
		if ok and b != null and b.kind == kind and is_equal_approx(b.hp, Structure.max_hp(kind)) and paid:
			placed.append(kind)
		else:
			bad.append(kind)
	bench._go(_spot)
	_check(placed.size() == 18 and bad.is_empty(), "all_18_buildings_placed", "placed %d; not %s" % [placed.size(), bad])
	# Refused where it may not go, nothing paid.
	_rich()
	var inv2: Dictionary = p.inventory.duplicate()
	var here: Vector2i = main.world.cell_of(p.pos)
	var taken: Vector2i = main.buildings.keys()[0]
	var water := Vector2i(-1, -1)
	for r in range(2, 300):
		var c: Vector2i = here + Vector2i(r, 0)
		if not main.world.is_land(c):
			water = c
			break
	var inland := _free_cell("wood_wall")
	var refused: bool = not main._try_build("wood_wall", here) and not main._try_build("wood_wall", taken) \
		and (water.x < 0 or not main._try_build("wood_wall", water)) and not main._try_build("dock", inland)
	_check(refused and p.inventory == inv2, "refused_where_it_may_not_go", "your tile, a building, water, a dock inland")
	# It rises, then stands; the tile pulses.
	var cell := _free_cell("chest")
	main._try_build("chest", cell)
	var b = main.buildings[cell]
	var rising_then: bool = b.rising() and b.scale.y < 1.0
	var pulsing: bool = main._markers._pulse.visible
	await create_timer(0.8).timeout   # (headless frames run faster than real time: wait out both)
	await process_frame
	_check(rising_then and pulsing and not b.rising() and b.scale.is_equal_approx(Vector3.ONE) and not main._markers._pulse.visible, "rises_then_stands",
		"rising then %s, pulsing %s, scale now %s" % [str(rising_then), str(pulsing), str(b.scale)])
	# Taken down: the refund as before (all of it within the undo time).
	var inv3: Dictionary = p.inventory.duplicate()
	main._demolish(cell)
	_check(not main.buildings.has(cell) and p.count("wood") == int(inv3["wood"]) + 8, "taken_down_refund_as_before", "wood +%d" % (p.count("wood") - int(inv3["wood"])))
	# Walls still line up with their neighbours.
	var w0 := _free_cell("wood_wall")
	for k in 40:   # (Phase 14B: two free tiles, one above the other, now some buildings cover several)
		if main._build_problem("wood_wall", w0 + Vector2i(0, 1)) == "":
			break
		w0 = _free_cell("wood_wall", w0 + Vector2i(3, 0))
	main._try_build("wood_wall", w0)
	main._try_build("wood_wall", w0 + Vector2i(0, 1))
	var lined: bool = main.buildings.has(w0 + Vector2i(0, 1)) and (main.buildings[w0]._mask == 4 if Structure.use_defences else is_equal_approx(main.buildings[w0].rotation.y, PI / 2))   # (Phase 14D: drawn as the piece its neighbours make)
	_check(lined, "walls_line_up_as_before")


# ---------- Preview, markers, inspecting, turning ----------

func _key(code: Key, shift := false) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	e.shift_pressed = shift
	return e


func _preview_and_turning() -> void:
	bench._go(_spot)
	_rich()
	main._set_build_mode(true)
	main.build_index = Structure.ORDER.find("house")
	var free := _free_cell("house")
	main._update_build_preview_14a("house", free, main._build_problem("house", free))
	var m = main._markers
	var ghost = main._ghost
	_check(m.shown == "ok" and main._ghost.visible, "preview_ok_green")
	var here: Vector2i = main.world.cell_of(main.player.pos)
	main._update_build_preview_14a("house", here, main._build_problem("house", here))
	_check(m.shown == "bad" and main._ghost == ghost and main._ghost.get_child(0) != null, "preview_bad_red_without_rebuilding", "same ghost: %s" % str(main._ghost == ghost))
	# Over a building: gold, its card (with cost and refund), a selection frame, no ghost.
	var at: Vector2i = main.buildings.keys()[0]
	main._update_build_preview_14a("house", at, main._build_problem("house", at))
	var card: Dictionary = main.hud._card_view.model if main.hud._card_view else {}
	_check(m.shown == "existing" and not main._ghost.visible and m.selection_visible() and main.hud.is_building_card_open()
		and card.has("cost") and card.has("refund") and str(card.get("category", "")) != "", "inspect_building_in_build_mode",
		"%s: cost %s, back %s" % [card.get("name", ""), str(card.get("cost", {})), str(card.get("refund", {}))])
	# The palette: its category, requirements and turning.
	var pal: Dictionary = main._build_palette_model("dock", free, main._build_problem("dock", free))
	_check(str(pal["sel"]["category"]) == "Workshops" and (pal["sel"]["requirements"] as Array).has("At the water's edge") and str(pal["sel"]["turning"]) == "Faces the water",
		"palette_category_requirements_turning", str(pal["sel"]))
	# Turning: R and Shift+R for a building with a front; not for walls.
	main.build_facing = 0
	main._build_input(_key(KEY_R))
	var one: int = main.build_facing
	main._build_input(_key(KEY_R))
	main._build_input(_key(KEY_R, true))
	var back: int = main.build_facing
	main.build_index = Structure.ORDER.find("wood_wall")
	main._build_input(_key(KEY_R))
	var wall_kept: bool = main.build_facing == back
	_check(one == 1 and back == 1 and wall_kept, "r_turns_a_building_with_a_front", "R: %d; R, Shift+R: %d; a wall: unchanged %s" % [one, back, str(wall_kept)])
	main.build_index = Structure.ORDER.find("house")
	free = _free_cell("house")   # (Phase 14B: turned, a cottage covers other tiles)
	main._update_build_preview_14a("house", free, main._build_problem("house", free))
	_check(is_equal_approx(main._ghost.rotation.y, PI / 2) and main._markers._arrow.visible, "preview_shows_facing")
	main._try_build("house", free)
	var h = main.buildings.get(free)
	_check(h != null and h.facing == 1 and is_equal_approx(h.rotation.y, PI / 2), "built_with_its_facing", "facing %d" % (h.facing if h else -1))
	# Past your reach: the reach square.
	main._target_far = true
	main._update_build_preview_14a("house", free + Vector2i(2, 0), "")
	_check(m._reach.visible, "reach_square_past_reach")
	main._target_far = false
	# Far out: the pin shows; close in it doesn't.
	m.show_target(Vector3.ZERO, "ok", 0, false, 30.0)
	var pin_far: bool = m._pin.visible
	m.show_target(Vector3.ZERO, "ok", 0, false, 8.0)
	_check(pin_far and not m._pin.visible, "pin_from_far_out")
	main._set_build_mode(false)
	await process_frame
	_check(not m._frame.visible and main.hud.is_build_palette_open() == false, "markers_gone_after_build_mode")
	# The ghost's two materials are shared (made once).
	_check(Structure._ghost_mats.size() == 2, "ghost_materials_shared")


# ---------- Saves ----------

func _save_load() -> void:
	main.bench_mode = false
	_rich()
	bench._go(_spot)
	var f := _free_cell("field")
	main.build_facing = 3
	main._try_build("field", f)
	main.build_facing = 0
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	var facings: Dictionary = saved.get("facings", {})
	var rows_ok := true
	for st in saved["structures"]:
		if not ((st as Array).size() == 5 or ((st as Array).size() == 6 and st[2] == "field")):
			rows_ok = false
	_check(int(facings.get("%d,%d" % [f.x, f.y], 0)) == 3 and rows_ok, "facings_saved_rows_unchanged", JSON.stringify(facings))
	var n: int = main.buildings.size()
	main._apply_save(saved)
	for i in 3:
		await process_frame
	var fb = main.buildings.get(f)
	_check(main.buildings.size() == n and fb != null and fb.facing == 3 and is_equal_approx(fb.rotation.y, 3 * PI / 2), "facings_loaded")
	var old := saved.duplicate(true)
	old.erase("facings")
	main._apply_save(old)
	for i in 3:
		await process_frame
	var all_default: bool = main.buildings.values().all(func(b): return b.facing == 0)
	_check(main.buildings.size() == n and all_default, "pre14a_save_loads_as_before", "%d buildings" % main.buildings.size())
	main.bench_mode = true


## --buildSystem=0: 8D's build mode; facings in a save kept as they were.
func _switch_off() -> void:
	main._set_build_mode(true)
	main.build_index = Structure.ORDER.find("house")
	var before: int = main.build_facing
	var e := InputEventKey.new()
	e.physical_keycode = KEY_R
	e.keycode = KEY_R
	e.pressed = true
	var used: bool = main._build_input(e)
	_check(not used and main.build_facing == before, "off_r_doesnt_turn")
	main._update_build_preview()
	_check(main._markers == null and main._ghost != null, "off_8d_preview")
	main._set_build_mode(false)
	main.bench_mode = false
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	saved["facings"] = {"3,4": 2, "x": 9}
	main._apply_save(saved)
	main.save_game()
	_check(JSON.stringify(main._last_save.get("facings", null)) == JSON.stringify(saved["facings"]), "off_facings_kept_as_is")
	main.bench_mode = true
