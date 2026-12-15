## MP8 (MULTIPLAYER_MP8_PERSISTENT_WORLDS.md): a persistent world with the real
## game. Against a LOCAL room server whose Turso is server/scripts/dev-db.mjs
## (short timings: MP_EMPTY_ROOM_MS, MP_GRACE_MS, MP_WORLD_SAVE_MS):
##   godot --headless --script res://tools/world_test.gd -- --api=http://127.0.0.1:8795 --mpdev=1
## The game makes a world and opens it as its host; it visits the world (its own
## settlement and day set aside, and kept in its own save); it builds there; the
## room saves the world; leaving brings its own back; the world is opened again
## later and is as it was left; an old save (from before MP8) still loads.
## Prints WORLD_TEST <name> PASS|FAIL <detail>, then WORLD_TEST_DONE <passed>/<total>.
extends SceneTree

const Api = preload("res://scripts/api.gd")
const SaveGame = preload("res://scripts/save_game.gd")

var passed := 0
var total := 0


func _initialize() -> void:
	create_timer(600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("WORLD_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _until(cond: Callable, seconds: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		if cond.call():
			return true
		await process_frame
	return cond.call()


func _game() -> Node:
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for i in 6:
		await process_frame
	if m.hud.is_modal():
		m.hud._choose(0)
	for i in 3:
		await process_frame
	m.started = true
	m.bench_mode = false
	m.wolf_spawn_timer = 1e9
	for w in m.wolves.duplicate():
		w.queue_free()
	m.wolves.clear()
	return m


func _free_cells(m: Node, n: int) -> Array:
	var out: Array = []
	var me: Vector2i = m.world.cell_of(m.player.pos)
	for r in range(2, 9):
		for dx in range(-r, r + 1, 2):
			for dy in [-r, r]:
				for c in [me + Vector2i(dx, dy), me + Vector2i(dy, dx)]:
					if m.world.can_build(c) and not out.has(c):
						out.append(c)
						if out.size() >= n:
							return out
	return out


## An API call's answer: [ok, data].
func _call(f: Callable) -> Array:
	var got := []
	f.call(func(ok: bool, data: Dictionary) -> void: got.append_array([ok, data]))
	await _until(func(): return not got.is_empty(), 20.0)
	return got if not got.is_empty() else [false, {"error": "no_answer"}]


func _open(m: Node, id: String) -> Dictionary:
	var r := await _call(func(cb): m.api.mp_open_world(id, {"quick": true}, cb))
	if not r[0]:
		return {}
	m.mp_start(str(r[1].get("invite", r[1].get("room", ""))))
	await _until(func(): return m.net != null and m.net.is_joined() and m.world_session != null and m.world_session.acked and int(m.world_session.stats["wko_ok"]) >= 1, 20.0)
	return r[1]


func _live(m: Node, id: String) -> Variant:
	var r := await _call(func(cb): m.api.mp_worlds(cb))
	for w in r[1].get("worlds", []):
		if str(w.get("id", "")) == id:
			return w.get("room")
	return "?"


func _run() -> void:
	var probe: Api = Api.new()
	root.add_child(probe)
	if not probe.is_online() or not probe.mp_dev:
		print("WORLD_TEST_FAILED needs --api=http://127.0.0.1:PORT --mpdev=1 and a local room server with a database")
		quit(1)
		return
	probe.queue_free()
	SaveGame.erase()
	var m := await _game()
	var cells := _free_cells(m, 6)
	m._add_structure("wood_wall", cells[0])   # (your own settlement)
	m.day = 7
	m.player.inventory["wood"] = 30
	m.player.inventory["stone"] = 10
	m.save_game()
	# A world: made, opened (you're its host), and shown.
	var made := await _call(func(cb): m.api.mp_new_world("World test", cb))
	var id := str(made[1].get("world", {}).get("id", ""))
	var listed := await _call(func(cb): m.api.mp_worlds(cb))
	_check(made[0] and id.begins_with("w_") and int(made[1]["world"].get("seed", 0)) == m.WORLD_SEED and (listed[1].get("worlds", []) as Array).size() == 1,
		"world_made_and_listed", "%s seed %s; listed %d" % [id, made[1].get("world", {}).get("seed"), (listed[1].get("worlds", []) as Array).size()])
	var o := await _open(m, id)
	var ok: bool = not o.is_empty() and m.net.is_joined()
	_check(ok and m.mp_world_bound() and m.net.is_host() and m.world_session.stats["seed_ok"], "world_opened_as_host",
		"joined %s; host %s; world %s; seed checked %s; load confirmed by the room (wko) %d" % [ok, m.net.is_host() if ok else false, m.net.world() if ok else {}, m.world_session.stats["seed_ok"] if ok else false, int(m.world_session.stats["wko_ok"]) if ok else 0])
	var visiting: bool = await _until(func(): return m.mp_is_visiting() and not m.buildings.has(cells[0]), 10.0)
	var timed: bool = await _until(func(): return m.weather_day() == 1, 10.0)
	_check(visiting and timed and m.day == 7, "host_visits_the_world", "your settlement set aside %s; the world's day %d (yours still %d)" % [visiting, m.weather_day(), m.day])
	# Building in the world (through the room, as any player), on ground free in the world.
	var wc := _free_cells(m, 4).filter(func(c): return c != cells[0])
	cells[2] = wc[0]
	var why: String = m._build_problem("torch_post", cells[2])
	var sent: bool = m._try_build("torch_post", cells[2])
	var up: bool = await _until(func(): return m.buildings.has(cells[2]), 8.0)
	_check(sent and up, "build_in_world", "sent %s (%s); built %s" % [sent, why, up])
	# The room saves the world (it tells you); your own save keeps your own.
	var saved_w: bool = await _until(func(): return int(m.world_session.stats["saves"]) >= 1 and int(m.world_session.stats["version"]) >= 1, 15.0)
	m.save_game()
	var own: Dictionary = SaveGame.read()
	var has_wall := false
	var has_torch := false
	for st in own.get("structures", []):
		var c := Vector2i(int(st[0]), int(st[1]))
		has_wall = has_wall or c == cells[0]
		has_torch = has_torch or c == cells[2]
	_check(saved_w and has_wall and not has_torch and int(own.get("day", 0)) == 7, "world_saved_your_save_your_own",
		"the room saved the world (version %d); your save: your wall %s, the world's torch %s, day %d" % [int(m.world_session.stats["version"]), has_wall, has_torch, int(own.get("day", 0))])
	# Leaving: your own settlement and day back.
	m.mp_stop()
	await _until(func(): return false, 0.5)
	_check(m.buildings.has(cells[0]) and not m.buildings.has(cells[2]) and not m.mp_is_visiting() and m.weather_day() == 7, "own_world_back_on_leaving",
		"your wall %s; the world's torch %s; day %d" % [m.buildings.has(cells[0]), m.buildings.has(cells[2]), m.weather_day()])
	# Later: the room has saved and let go; opened again, the world is as left.
	var freed := await _until(func(): return false, 0.1)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 30000:
		if await _live(m, id) == null:
			freed = true
			break
		await _until(func(): return false, 1.0)
	var o2 := await _open(m, id)
	var back: bool = await _until(func(): return m.buildings.has(cells[2]) and not m.buildings.has(cells[0]), 10.0)
	_check(freed and not o2.is_empty() and str(o2.get("room", "")) != str(o.get("room", "")) and back and int(m.world_session.info.get("wv", 0)) >= 1,
		"world_reopened_as_left", "freed after everyone left %s; a new room %s; the torch there %s, your wall not %s; version %d" % [
		freed, o2.get("room", ""), m.buildings.has(cells[2]), not m.buildings.has(cells[0]), int(m.world_session.info.get("wv", 0)) if m.world_session != null else -1])
	m.mp_stop()
	m.queue_free()
	await _until(func(): return false, 1.0)
	# An old save (no MP8 fields at all) loads as before.
	var g := await _game()
	var loaded: bool = g.buildings.has(cells[0]) and g.day == 7
	_check(loaded and not g.mp_world_bound(), "old_save_loads", "your wall %s, day %d" % [g.buildings.has(cells[0]), g.day])
	g.queue_free()
	SaveGame.erase()
	print("WORLD_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)
