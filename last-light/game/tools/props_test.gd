## MP4 (MULTIPLAYER_MP4_SHARED_WORLD_INTERACTION.md): the shared world's
## trees, rocks and places, with the real game. Against a LOCAL room server:
##   godot --headless --script res://tools/props_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
## Part A, the game as the HOST (a stand-in guest, a plain NetClient): its world
##   goes to the room; its strikes (E, as a player presses it) give only once the
##   room answers; the guest's strikes and finds reach it; ground it clears is told.
## Part B, the game as a GUEST (a stand-in host): the room's world is shown, its
##   own set aside and still what's saved; a strike and a search go through the
##   room (once); its finds are told; leaving brings its own world back.
## Prints PROPS_TEST <name> PASS|FAIL <detail>, then PROPS_TEST_DONE <passed>/<total>.
extends SceneTree

const Api = preload("res://scripts/api.gd")
const NetClient = preload("res://scripts/net_client.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const World = preload("res://scripts/world.gd")

var passed := 0
var total := 0


func _initialize() -> void:
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("PROPS_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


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


func _peer(pid: String, pname: String) -> NetClient:
	var api: Api = Api.new()
	root.add_child(api)
	api.player_id = pid
	api.player_name = pname
	var c: NetClient = NetClient.new()
	root.add_child(c)
	c.attach_api(api)
	c.set_meta("msgs", [])
	c.message_received.connect(func(msg: Dictionary) -> void: (c.get_meta("msgs") as Array).append(msg))
	return c


func _got(c: NetClient, pred: Callable) -> Array:
	return (c.get_meta("msgs") as Array).filter(pred)


## `n` trees a few metres apart, near (not on) where the survivor is, each with
## open ground on its south side to stand.
func _trees(m: Node, n: int) -> Array:
	var out: Array = []
	var me: Vector2i = m.world.cell_of(m.player.pos)
	for r in range(3, 200):
		for dx in range(-r, r + 1):
			for dz in [-r, r]:
				var c := me + Vector2i(dx, dz)
				if m.world.prop_type(c) != "tree" or m.world.prop_type(c + Vector2i(0, 1)) != "" or not m.world.is_walkable(m.world.cell_center(c + Vector2i(0, 1))):
					continue
				if out.any(func(o): return (o as Vector2i).distance_to(c) < 6.0):
					continue
				out.append(c)
				if out.size() >= n:
					return out
	return out


## Stands the survivor just south of `cell` (within reach of it, nearer than any
## other) and waits for the room to hear where they are (a jump: one every 2 s).
func _stand_by(m: Node, cell: Vector2i) -> void:
	m.player.pos = m.world.cell_center(cell) + Vector2(0, 9)
	m.player.position = m.world.to_3d(m.player.pos)
	await _until(func(): return false, 2.6)


func _place_of(m: Node, kinds: Array, not_id := "") -> Dictionary:
	for d in m.world.pois:
		if str(d["type"]) in kinds and str(d["id"]) != not_id:
			return d
	return {}


func _run() -> void:
	var probe: Api = Api.new()
	root.add_child(probe)
	if not probe.is_online() or not probe.mp_dev:
		print("PROPS_TEST_FAILED needs --api=http://127.0.0.1:PORT --mpdev=1 and a local room server")
		quit(1)
		return
	probe.queue_free()
	SaveGame.erase()
	await _part_host()
	await _part_guest()
	SaveGame.erase()
	print("PROPS_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


# ---------- Part A: the game as the host ----------

func _part_host() -> void:
	var m := await _game()
	var trees := _trees(m, 5)
	var own: Vector2i = trees[0]
	for i in 3:
		m.world.harvest(own, m.day)   # (felled before the session: the host's own world)
	m.player.has_axe = true   # (in the kit the ticket carries: dev tickets take it from the game, real ones from the cloud save)
	m.player.equipped = "axe"
	m.mp_start("new")
	var ready := await _until(func(): return m.net.is_joined() and m.shared_props.world_ready, 10.0)
	_check(ready and int(m.shared_props.stats["baseline_sent"]) == 1, "host_world_sent_when_asked",
		"joined %s, ready %s, sent %d" % [m.net.is_joined(), m.shared_props.world_ready, m.shared_props.stats["baseline_sent"]])
	var g := _peer("props-guest", "Gwen")
	g.join(m.net.invite_code())
	var snap_ok := await _until(func(): return not _got(g, func(x): return x["t"] == "ps").is_empty(), 10.0)
	var snap: Variant = JSON.parse_string(str(_got(g, func(x): return x["t"] == "ps").front()["d"])) if snap_ok else {}
	var has_own := typeof(snap) == TYPE_DICTIONARY and (snap["p"] as Array).any(func(r): return int(r[0]) == own.x and int(r[1]) == own.y and int(r[2]) == World.CHANGE_TYPES.find("stump"))
	_check(snap_ok and has_own, "guest_gets_host_world", "snapshot %s; host's felled tree in it %s" % [snap_ok, has_own])
	# The host strikes a tree with E: the swing now, the wood only when the room answers.
	var t1: Vector2i = trees[1]
	await _stand_by(m, t1)
	var wood0 := int(m.player.count("wood"))
	m.action_cooldown = 0.0
	m._interact()
	var at_once := int(m.player.count("wood")) - wood0
	var got := await _until(func(): return int(m.player.count("wood")) > wood0, 5.0)
	var seen := await _until(func(): return not _got(g, func(x): return x["t"] == "pc" and (x["c"] as Array).any(func(r): return int(r[0]) == t1.x and int(r[1]) == t1.y)).is_empty(), 5.0)
	_check(got and at_once == 0 and int(m.player.count("wood")) - wood0 == 20 and int(m.world.get_prop(t1)["hp"]) == 2 and seen, "host_strike_through_room",
		"nothing before the answer %s; +%d wood (axe: the room's count); tree hp %d; guest saw it %s; answer %.0f ms" % [at_once == 0, int(m.player.count("wood")) - wood0,
		int(m.world.get_prop(t1)["hp"]), seen, float(m.shared_props.stats["last_answer_ms"])])
	# The guest strikes another tree: the host's world shows it.
	var t2: Vector2i = trees[2]
	g.send_move(Vector3(t2.x + 0.5, 3.0, t2.y + 1.2), 0.0, 0, 8)
	await _until(func(): return false, 0.3)
	g.send_message({"t": "ga", "c": [t2.x, t2.y], "r": 1})
	var ans := await _until(func(): return not _got(g, func(x): return x["t"] == "gr").is_empty(), 5.0)
	var shown := await _until(func(): return int(m.world.get_prop(t2).get("hp", 3)) == 2, 5.0)
	_check(ans and int(_got(g, func(x): return x["t"] == "gr").front()["ok"]) == 1 and shown, "guest_strike_reaches_host", "answered %s; host's world shows it %s" % [ans, shown])
	# The guest finds a place: news for the host, and on its map.
	var pl := _place_of(m, ["ruins", "cave", "shipwreck", "lighthouse"])
	await _until(func(): return false, 2.1)
	g.send_move(Vector3(int(pl["cell"].x) + 0.5, 3.0, int(pl["cell"].y) + 2.5), 0.0, 0, 8)
	await _until(func(): return false, 0.3)
	g.send_message({"t": "dc", "p": str(pl["id"])})
	var told := await _until(func(): return m.shared_props.found.has(str(pl["id"])), 5.0)
	var marked: bool = (m._map_markers().get("items", []) as Array).any(func(it): return it.size() > 2 and str(it[2]) == str(pl["name"]))
	_check(told and marked and not m.poi_found.has(str(pl["id"])), "guest_find_told_to_host",
		"told %s; on the host's map %s; still the host's to find %s" % [told, marked, not m.poi_found.has(str(pl["id"]))])
	# Ground the host's game clears (as its roads do) is told to the room.
	var t3: Vector2i = trees[3]
	m.world.prop_changes[t3] = {"type": "cleared", "hp": 0, "regrow_day": 0}
	var cleared := await _until(func(): return not _got(g, func(x): return x["t"] == "pc" and (x["c"] as Array).any(func(r): return int(r[0]) == t3.x and int(r[1]) == t3.y and int(r[2]) == 7)).is_empty(), 5.0)
	_check(cleared, "host_cleared_ground_told", "guest told %s" % cleared)
	# The host's clock reaches the guest.
	var tm_before := _got(g, func(x): return x["t"] == "tm").size()
	m.shared_props._clock_t = 0.0
	var tm_ok := await _until(func(): return _got(g, func(x): return x["t"] == "tm").size() > tm_before, 5.0)
	var host_clock: float = m.clock
	var tm: Dictionary = _got(g, func(x): return x["t"] == "tm").back() if tm_ok else {}
	_check(tm_ok and int(tm.get("d", 0)) == m.day and absf(float(tm.get("c", -99.0)) - host_clock) < 3.0, "host_clock_sent",
		"guest told day %s, clock %s (host's %.1f when it arrived)" % [tm.get("d", "-"), tm.get("c", "-"), host_clock])
	g.leave()
	m.mp_stop()
	m.queue_free()
	await _until(func(): return false, 1.0)


# ---------- Part B: the game as a guest ----------

func _part_guest() -> void:
	var h := _peer("props-host", "Hale")
	h.create_opts = {"quick": true, "public": true}
	h.host()
	await _until(func(): return h.is_joined() and not _got(h, func(x): return x["t"] == "wq").is_empty(), 10.0)
	var m := await _game()
	var trees := _trees(m, 4)
	var hosts_felled: Vector2i = trees[0]
	var my_felled: Vector2i = trees[1]
	var cave := _place_of(m, ["cave", "ruins", "shipwreck", "lighthouse", "camp"])
	var mine := _place_of(m, ["cave", "ruins", "shipwreck", "lighthouse", "camp"], str(cave["id"]))
	# The host's world: a felled tree, a place already searched.
	h.send_message({"t": "pw", "s": 1, "i": 0, "of": 1, "d": JSON.stringify({"p": [[hosts_felled.x, hosts_felled.y, 1, 0, 99]], "lo": [str(cave["id"])], "d": 1, "se": 1})})
	await _until(func(): return not _got(h, func(x): return x["t"] == "pa").is_empty(), 5.0)
	# The guest's own world: a tree it felled, a place it searched.
	for i in 3:
		m.world.harvest(my_felled, m.day)
	m.poi_looted[str(mine["id"])] = true
	m.player.has_axe = false   # (Part A's save gave this survivor an axe: start without, to see one arrive)
	m.player.equipped = "hands"
	m.mp_start(h.room)
	var ready := await _until(func(): return m.net.is_joined() and m.shared_props.world_ready, 10.0)
	_check(ready and m.world.prop_type(hosts_felled) == "stump" and m.world.prop_type(my_felled) == "tree" and m.poi_looted.has(str(cave["id"])) and not m.poi_looted.has(str(mine["id"])),
		"guest_shows_room_world", "ready %s; host's felled: %s; own felled: %s; host's searched place %s; own searched hidden %s" % [ready,
		m.world.prop_type(hosts_felled), m.world.prop_type(my_felled), m.poi_looted.has(str(cave["id"])), not m.poi_looted.has(str(mine["id"]))])
	# The host's day, season and clock: the guest's sky follows them; its own day stays.
	var own_day: int = m.day
	h.send_message({"t": "dy", "d": own_day + 6, "se": 2, "c": 500.0})
	var timed := await _until(func(): return absf(m.clock - 500.0) < 3.0 and m.world.season == "autumn", 5.0)
	_check(timed and m.weather_day() == own_day + 6 and m.day == own_day, "guest_follows_host_clock",
		"clock %.1f; season %s; weather's day %d; own day still %d" % [m.clock, m.world.season, m.weather_day(), m.day])
	# Saving now keeps the guest's own world.
	m.save_game()
	var saved: Dictionary = SaveGame.read()
	var sp: Dictionary = saved.get("props", {})
	var sl: Array = saved.get("places", {}).get("looted", [])
	_check(sp.has("%d,%d" % [my_felled.x, my_felled.y]) and not sp.has("%d,%d" % [hosts_felled.x, hosts_felled.y]) and str(mine["id"]) in sl and not str(cave["id"]) in sl,
		"guest_save_keeps_own_world", "own felled saved %s; host's not %s; own searched %s; host's not %s" % [sp.has("%d,%d" % [my_felled.x, my_felled.y]),
		not sp.has("%d,%d" % [hosts_felled.x, hosts_felled.y]), str(mine["id"]) in sl, not str(cave["id"]) in sl])
	# A strike with E, through the room.
	var t: Vector2i = trees[2]
	await _stand_by(m, t)
	var wood0 := int(m.player.count("wood"))
	m.action_cooldown = 0.0
	m._interact()
	var got := await _until(func(): return int(m.player.count("wood")) > wood0, 5.0)
	var host_saw := await _until(func(): return not _got(h, func(x): return x["t"] == "pc" and (x["c"] as Array).any(func(r): return int(r[0]) == t.x and int(r[1]) == t.y)).is_empty(), 5.0)
	_check(got and host_saw and int(m.world.get_prop(t)["hp"]) == 2, "guest_strike_through_room", "+%d wood; host told %s" % [int(m.player.count("wood")) - wood0, host_saw])
	# A new axe the room doesn't know yet (not in the kit it joined with): by hand,
	# and the kit is read again; then the axe counts.
	m.player.has_axe = true
	m.player.equipped = "axe"
	await _until(func(): return false, 0.4)
	var w1 := int(m.player.count("wood"))
	m.action_cooldown = 0.0
	m._interact()
	await _until(func(): return int(m.player.count("wood")) > w1, 5.0)
	var by_hand := int(m.player.count("wood")) - w1
	var kit := await _until(func(): return int(m.shared_props.stats.get("kits", 0)) >= 1, 8.0)
	await _until(func(): return false, 0.4)
	var w2 := int(m.player.count("wood"))
	m.action_cooldown = 0.0
	m._interact()
	await _until(func(): return int(m.player.count("wood")) > w2, 5.0)
	_check(by_hand == 1 and kit and int(m.player.count("wood")) - w2 == 20, "new_axe_counted_after_kit_refresh",
		"before the room knew: +%d; kit read again %s; after: +%d" % [by_hand, kit, int(m.player.count("wood")) - w2])
	m.player.equipped = "hands"
	# A place: found (told to the host), searched through the room (once).
	var target := _place_of(m, ["cave", "ruins", "shipwreck", "lighthouse", "camp"], str(cave["id"]))
	if str(target["id"]) == str(mine["id"]):
		for d in m.world.pois:
			if str(d["type"]) in ["cave", "ruins", "shipwreck", "lighthouse", "camp"] and str(d["id"]) != str(cave["id"]) and str(d["id"]) != str(mine["id"]):
				target = d
				break
	var was_found: bool = m.poi_found.has(str(target["id"]))
	m.player.pos = m.world.cell_center(target["cell"]) + Vector2(0, 20)
	m.player.position = m.world.to_3d(m.player.pos)
	await _until(func(): return false, 2.6)
	m._update_pois(1.0, true)
	var found := await _until(func(): return not _got(h, func(x): return x["t"] == "dx" and str(x["p"]) == str(target["id"])).is_empty(), 5.0)
	var node = m.poi_nodes.get(str(target["id"]))
	var items0 := int(m.player.count("iron")) + int(m.player.count("stone")) + int(m.player.count("wood")) + int(m.player.count("ore"))
	if node != null:
		m._on_poi_loot(0, "", node)
	var taken := await _until(func(): return m.poi_looted.has(str(target["id"])), 5.0)
	var items1 := int(m.player.count("iron")) + int(m.player.count("stone")) + int(m.player.count("wood")) + int(m.player.count("ore"))
	var told := await _until(func(): return not _got(h, func(x): return x["t"] == "lx" and str(x["p"]) == str(target["id"])).is_empty(), 5.0)
	h.send_move(Vector3(int(target["cell"].x) + 0.5, 3.0, int(target["cell"].y) + 1.5), 0.0, 0, 8)
	await _until(func(): return false, 0.3)
	h.send_message({"t": "lt", "p": str(target["id"]), "r": 5})
	await _until(func(): return not _got(h, func(x): return x["t"] == "lr").is_empty(), 5.0)
	var second: Array = _got(h, func(x): return x["t"] == "lr")
	_check(found and taken and items1 > items0 and told and not second.is_empty() and str(second[0].get("w", "")) == "already_taken", "guest_find_and_search_through_room",
		"%s: found (host told) %s; taken %s (+%d items); host told %s; host's own search after: %s" % [target["name"], found, taken, items1 - items0, told,
		second[0].get("w", "") if not second.is_empty() else "-"])
	# Leaving: the guest's own world back.
	m.mp_stop()
	await _until(func(): return false, 0.5)
	_check(m.world.prop_type(my_felled) == "stump" and m.world.prop_type(hosts_felled) == "tree" and m.poi_looted.has(str(mine["id"])) and not m.poi_looted.has(str(cave["id"])),
		"leaving_brings_own_world_back", "own felled: %s; host's: %s; own searched %s" % [m.world.prop_type(my_felled), m.world.prop_type(hosts_felled), m.poi_looted.has(str(mine["id"]))])
	_check(m.weather_day() == m.day and m.world.season == m.season_of(m.day), "leaving_brings_own_time_back", "weather's day %d, season %s" % [m.weather_day(), m.world.season])
	h.leave()
	m.queue_free()
	await _until(func(): return false, 1.0)
