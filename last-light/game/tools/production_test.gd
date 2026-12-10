## Phase 14E (GRAPHICS_PHASE_14E_PRODUCTION_BUILDINGS.md): production buildings.
##   equipment   the workshop, smithy, smokehouse and treasury at levels 1-3:
##               their furniture inside the walls and on the floor, their new
##               solid pieces within the walls and every free spot reachable
##               from the door
##   walk        in through the door, past the new equipment, and out again
##   work        making something at a station: the same items made and the
##               same cost taken as before, and that building shows the work
##               (one pulse each time), the smithy its embers and firelight
##   gold        the treasury's gold shows as much as it holds, through the
##               vault's own deposit and withdraw: none when empty
##   saves       after a save and load, the treasury shows its gold again;
##               nothing new saved
##   off         ?production=0: none of it, the plans as 14B left them
## Prints PROD_TEST <name> PASS|FAIL, RECIPES_HASH and PROD_TEST_DONE passed/total.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Plans = preload("res://scripts/enterable_plans.gd")
const Models = preload("res://scripts/enterable_models.gd")

const KINDS := ["workbench", "forge", "smokehouse", "vault"]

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
	print("PROD_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("PROD_TEST_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 3:
		await process_frame
	main.rng.seed = 20261218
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
	main.bench_mode = false
	for k in main.player.inventory:
		main.player.inventory[k] = 900
	print("RECIPES_HASH %d %d" % [hash(JSON.stringify(Structure.RECIPES)), hash(JSON.stringify(Structure.TYPES))])
	if Structure.use_production:
		_equipment()
		await _walk()
		await _work()
		await _gold()
		await _saves()
	else:
		await _off()
	print("PROD_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _frames(n: int) -> void:
	for i in n:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame


func _place(kind: String) -> Structure:
	main.build_facing = 0
	var c: Vector2i = main.world.cell_of(main.player.pos)
	for r in range(3, 60):
		for dx in range(-r, r + 1):
			for cell in [c + Vector2i(dx, r), c + Vector2i(dx, -r), c + Vector2i(r, dx), c + Vector2i(-r, dx)]:
				if main._build_problem(kind, cell) == "":
					main._add_structure(kind, cell)
					return main.buildings[cell]
	return null


func _clear() -> void:
	for b in main.buildings.values():
		main._remove_structure(b.cell)


# ---------- The equipment ----------

func _equipment() -> void:
	var bad := []
	for kind in KINDS:
		var p: Dictionary = Plans.plan(kind)
		var hw := float(p["size"][0]) * 0.5
		var hd := float(p["size"][1]) * 0.5
		for s in Plans.PRODUCTION_SOLIDS[kind]:
			if float(s[0]) < -hw + Plans.WALL - 0.05 or float(s[2]) > hw - Plans.WALL + 0.05 or float(s[1]) < -hd + Plans.WALL - 0.05 or float(s[3]) > hd - 0.1:
				bad.append("%s: solid %s past the walls" % [kind, str(s)])
		for lv in [1, 2, 3]:
			var decor: AABB = (Models.meshes(kind, lv)["decor"] as ArrayMesh).get_aabb()
			if decor.position.x < -hw + Plans.WALL - 0.05 or decor.end.x > hw - Plans.WALL + 0.05 or decor.position.z < -hd + Plans.WALL - 0.05 or decor.end.z > hd + 0.05:
				bad.append("%s L%d: furniture %s past the walls" % [kind, lv, str(decor)])
			if decor.position.y < Plans.FLOOR_Y - 0.12 or decor.end.y > float(p["height"]):
				bad.append("%s L%d: furniture %.2f..%.2f (floor to ceiling)" % [kind, lv, decor.position.y, decor.end.y])
		# Every free spot reachable from the door, with the new pieces in.
		var door: Array = p["door"]
		var free := {}
		for z in range(int(-hd * 10), int(hd * 10) + 1):
			for x in range(int(-hw * 10), int(hw * 10) + 1):
				if Plans.can_stand(kind, Vector2(x, z) * 0.1):
					free[Vector2i(x, z)] = true
		var start := Vector2i(int(round((float(door[0]) + float(door[1])) * 5.0)), int(hd * 10) - 5)
		var reach := {start: true}
		var queue := [start]
		while not queue.is_empty():
			var c: Vector2i = queue.pop_back()
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + d
				if free.has(n) and not reach.has(n):
					reach[n] = true
					queue.append(n)
		var share := float(reach.size()) / maxf(free.size(), 1.0)
		print("PROD_PLAN %s free floor %.1f m2 reachable %.0f%%" % [kind, free.size() / 100.0, share * 100.0])
		if share < 0.97:
			bad.append("%s: %.0f%% reachable" % [kind, share * 100.0])
		# The new pieces block (you walk round them).
		for s in Plans.PRODUCTION_SOLIDS[kind]:
			var mid := Vector2((float(s[0]) + float(s[2])) * 0.5, (float(s[1]) + float(s[3])) * 0.5)
			if Plans.can_stand(kind, mid):
				bad.append("%s: %s walkable" % [kind, str(s)])
	_check(bad.is_empty(), "equipment_fits_inside_and_leaves_the_floor_reachable", str(bad))


# ---------- Walking in and out ----------

func _walk() -> void:
	var bad := []
	for kind in KINDS:
		_clear()
		bench._go(_spot)
		await _frames(2)
		var b := _place(kind)
		if b == null:
			bad.append(kind + ": no room")
			continue
		await _frames(2)
		var p = main.player
		p.floor_level = 0
		p.pos = b.door_pos() + Vector2(0, 10)
		var inside := false
		for i in 90:
			p.move(Vector2(0, -1), 1.0 / 30.0)
			if main._building_at(main.world.cell_of(p.pos)) == b:
				inside = true
		var deep: float = Plans.to_local(p.pos / 16.0, b.room["centre"], b.facing).y
		for i in 120:
			p.move(Vector2(0, 1), 1.0 / 30.0)
		var out: bool = main._building_at(main.world.cell_of(p.pos)) != b
		if not inside or not out:
			bad.append("%s: in %s (to %.2f m), out %s" % [kind, inside, deep, out])
		print("PROD_WALK %s in %s reached %.2f m from the middle, out %s" % [kind, inside, deep, out])
	_check(bad.is_empty(), "walk_in_past_the_equipment_and_out", str(bad))


# ---------- Work ----------

func _work() -> void:
	var bad := []
	var recipes := {"workbench": "salve", "forge": "iron", "smokehouse": "bread"}
	for kind in recipes:
		_clear()
		bench._go(_spot)
		await _frames(2)
		var b := _place(kind)
		await _frames(2)
		main.player.pos = b.door_pos()
		var r: Dictionary = {}
		for rr in Structure.RECIPES[kind]:
			if rr["id"] == recipes[kind]:
				r = rr
		var before: Dictionary = main.player.inventory.duplicate()
		main._use_building(b)
		main._on_station_action("station:%s:%s" % [kind, recipes[kind]])
		var spent := {}
		for k in before:
			var d: int = int(before[k]) - int(main.player.inventory.get(k, 0))
			if d != 0:
				spent[k] = d
		var cost_ok := true
		for k in r["cost"]:
			if int(spent.get(k, 0)) != int(r["cost"][k]):
				cost_ok = false
		if b.pulses != 1 or not cost_ok:
			bad.append("%s: pulses %d, spent %s (cost %s)" % [kind, b.pulses, str(spent), str(r["cost"])])
		if kind == "forge":
			await _frames(3)
			var embers := b.get_node_or_null("Embers")
			var light := b.get_node_or_null("ForgeLight")
			var sparks := b.get_node_or_null("Sparks")
			if light == null or sparks == null or (main.effects != null and embers == null):
				bad.append("forge: light %s, sparks %s, embers %s" % [light != null, sparks != null, embers != null])
		print("PROD_WORK %s spent %s pulses %d" % [kind, str(spent), b.pulses])
	_check(bad.is_empty(), "making_something_costs_the_same_and_shows_the_work", str(bad))


# ---------- The treasury's gold ----------

func _hoard_of(b) -> int:
	main._hoard_timer = 0.0
	main._sync_hoards(0.0)
	return b.hoard_tier()


func _gold() -> void:
	_clear()
	bench._go(_spot)
	await _frames(2)
	var b := _place("vault")
	await _frames(2)
	main.player.pos = b.door_pos()
	main.player.inventory["gold"] = 0
	var empty: bool = _hoard_of(b) == 0 and b.get_node_or_null("Hoard") == null
	var seen := []
	for amount in [1, 60, 250, 600]:
		main.player.inventory["gold"] = amount
		main._vault_open = b
		main._on_vault_action("deposit")
		seen.append([main._vault_gold(b), _hoard_of(b), b.get_node_or_null("Hoard") != null])
		main._on_vault_action("withdraw")
		main.player.inventory["gold"] = 0
	var after_out: bool = _hoard_of(b) == 0 and b.get_node_or_null("Hoard") == null
	var ok: bool = empty and after_out and seen == [[1, 1, true], [60, 2, true], [250, 3, true], [600, 4, true]]
	_check(ok, "treasury_shows_the_gold_it_holds", "empty %s, deposits %s, emptied %s" % [empty, str(seen), after_out])


# ---------- Saves ----------

func _saves() -> void:
	var b = null
	for x in main.buildings.values():
		if x.kind == "vault":
			b = x
	main.player.inventory["gold"] = 300
	main._vault_open = b
	main._on_vault_action("deposit")
	main.save_game()
	var saved: Dictionary = main._last_save.duplicate(true)
	_clear()
	main._apply_save(saved)
	await _frames(3)
	var v = null
	for x in main.buildings.values():
		if x.kind == "vault":
			v = x
	var new_keys := ["hoard", "pulses", "production"].filter(func(k): return saved.has(k))
	_check(v != null and main._vault_gold(v) == 300 and _hoard_of(v) == 3 and new_keys.is_empty(), "save_load_treasury_gold_shown_nothing_new_saved",
		"gold %d tier %d new keys %s" % [main._vault_gold(v) if v else -1, v.hoard_tier() if v else -1, str(new_keys)])


# ---------- ?production=0 ----------

func _off() -> void:
	var same := true
	for kind in KINDS:
		if Plans.solids(kind) != (Plans.plan(kind)["solids"] as Array):
			same = false
	var b := _place("forge")
	await _frames(2)
	main.player.pos = b.door_pos()
	main._use_building(b)
	main._on_station_action("station:forge:iron")
	var v := _place("vault")
	await _frames(2)
	v.items["gold"] = 300
	main._hoard_timer = 0.0
	main._sync_hoards(0.0)
	_check(same and b.get_node_or_null("ForgeLight") == null and b.get_node_or_null("Sparks") == null and b.pulses == 0 and v.get_node_or_null("Hoard") == null,
		"off_as_before")
