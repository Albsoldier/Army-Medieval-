## MP6 (MULTIPLAYER_MP6_SHARED_BUILDING_AND_SETTLEMENTS.md): the shared
## settlement, kept and decided by the room, with the real game. Against a LOCAL
## room server:
##   godot --headless --script res://tools/settlement_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
## Part A, the game as the HOST (a stand-in guest, a plain NetClient): the room
##   takes the game's settlement; a guest's building goes up in the host's game;
##   the host's own building is paid for only on the room's yes; damage in the
##   host's game reaches the guest; the guest patches up, improves and helps, and
##   the host's game shows it; taking down follows who built it; a building
##   destroyed in the host's game is gone for everyone; the host's save keeps the
##   settlement and who built what.
## Part B, the game as a GUEST (a stand-in host that confirms what it's asked):
##   the room's settlement is shown, the guest's own set aside; building is paid
##   on the room's yes; refused for want of resources (the room goes by the last
##   save), it saves and is tried again; a reconnect brings the same settlement
##   back with nothing doubled; leaving brings the guest's own back.
## Prints SETTLE_TEST <name> PASS|FAIL <detail>, then SETTLE_TEST_DONE <passed>/<total>.
extends SceneTree

const Api = preload("res://scripts/api.gd")
const NetClient = preload("res://scripts/net_client.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const Structure = preload("res://scripts/structure.gd")

var passed := 0
var total := 0


func _initialize() -> void:
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("SETTLE_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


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


## Free tiles near where the survivor stands (within building reach; not under them).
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


func _peer(pid: String, pname: String, pack: Dictionary) -> NetClient:
	var api: Api = Api.new()
	root.add_child(api)
	api.player_id = pid
	api.player_name = pname
	api.dev_pack_fn = func() -> Dictionary: return {"i": pack, "m": 0, "s": int(Time.get_unix_time_from_system() * 1000.0)}
	var c: NetClient = NetClient.new()
	root.add_child(c)
	c.attach_api(api)
	c.set_meta("other", [])
	c.message_received.connect(func(m: Dictionary) -> void: (c.get_meta("other") as Array).append(m))
	return c


func _msgs(c: NetClient, t: String) -> Array:
	return (c.get_meta("other") as Array).filter(func(x): return str(x.get("t", "")) == t)


## The peer's latest complete settlement snapshot ("bs"), parsed, or {}.
func _snap(c: NetClient) -> Dictionary:
	var bs := _msgs(c, "bs")
	if bs.is_empty():
		return {}
	var s := int(bs.back()["s"])
	var parts := bs.filter(func(x): return int(x["s"]) == s)
	if parts.size() < int(parts[0]["of"]):
		return {}
	parts.sort_custom(func(a, b): return int(a["i"]) < int(b["i"]))
	var text := ""
	for p in parts:
		text += str(p["d"])
	var d: Variant = JSON.parse_string(text)
	return d if typeof(d) == TYPE_DICTIONARY else {}


var _r := 100
func _bb(c: NetClient, msg: Dictionary) -> int:
	_r += 1
	msg["t"] = "bb"
	msg["r"] = _r
	c.send_message(msg)
	return _r


func _answer(c: NetClient, r: int) -> Dictionary:
	await _until(func(): return _msgs(c, "br").any(func(x): return int(x["r"]) == r), 8.0)
	var a := _msgs(c, "br").filter(func(x): return int(x["r"]) == r)
	return a[0] if not a.is_empty() else {}


func _stand(c: NetClient, cell: Vector2i) -> void:
	c.send_message({"t": "mv", "p": [cell.x + 0.5, 3.0, cell.y + 0.5], "y": 0.0, "s": 0, "f": 8, "q": 1})
	await _until(func(): return false, 0.3)


func _run() -> void:
	var probe: Api = Api.new()
	root.add_child(probe)
	if not probe.is_online() or not probe.mp_dev:
		print("SETTLE_TEST_FAILED needs --api=http://127.0.0.1:PORT --mpdev=1 and a local room server")
		quit(1)
		return
	probe.queue_free()
	SaveGame.erase()
	await _part_host()
	await _part_guest()
	SaveGame.erase()
	print("SETTLE_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


# ---------- Part A: the game as the host ----------

func _part_host() -> void:
	var m := await _game()
	var cells := _free_cells(m, 8)
	m._add_structure("wood_wall", cells[0])
	m._add_structure("torch_post", cells[1])
	m.player.inventory["wood"] = 30
	m.player.inventory["stone"] = 10
	m.mp_start("new")
	var ok := await _until(func(): return m.net.is_joined() and m.mp6(), 10.0)
	_check(ok and m.net.is_host() and m.shared_building.ids.size() == 2, "room_takes_host_settlement",
		"joined as host %s; the room keeps it %s with %d ids" % [m.net.is_host(), m.mp6(), m.shared_building.ids.size()])
	var g := _peer("settle-guest", "Gwen", {"wood": 100, "stone": 50, "iron": 6})
	g.join(m.net.invite_code())
	var snapped := await _until(func(): return not _snap(g).is_empty(), 10.0)
	var snap := _snap(g)
	_check(snapped and (snap.get("b", []) as Array).size() == 2, "guest_gets_room_settlement", "%d buildings in the guest's snapshot" % (snap.get("b", []) as Array).size())
	# The guest builds a wall next to the host: the room asks the host's game, which shows it.
	await _stand(g, cells[2])
	var r := _bb(g, {"o": "b", "k": "wood_wall", "c": [cells[2].x, cells[2].y], "f": 0})
	var a := await _answer(g, r)
	var shown := await _until(func(): return m.buildings.has(cells[2]), 5.0)
	_check(int(a.get("ok", 0)) == 1 and shown and int(m.shared_building.stats["host_checks"]) >= 1, "guest_build_shown_in_host_game",
		"answer %s; in the host's game %s; host checks %d" % [a.get("ok"), shown, int(m.shared_building.stats["host_checks"])])
	var guest_wall := int(a.get("id", 0))
	# The host builds: paid only once the room says yes.
	var wood0: int = m.player.count("wood")
	var sent: bool = m._try_build("torch_post", cells[3])
	var not_yet: bool = m.player.count("wood") == wood0 and not m.buildings.has(cells[3])
	var up := await _until(func(): return m.buildings.has(cells[3]), 5.0)
	await _until(func(): return m.player.count("wood") < wood0, 3.0)
	var seen := await _until(func(): return _msgs(g, "bd").any(func(x): return x["o"] == "a" and int(x["b"][2]) == cells[3].x and int(x["b"][3]) == cells[3].y), 5.0)
	_check(sent and not_yet and up and m.player.count("wood") == wood0 - 2 and seen, "host_build_paid_on_yes",
		"sent %s; nothing paid or built before the answer %s; built %s; wood %d -> %d; the guest saw it %s" % [sent, not_yet, up, wood0, m.player.count("wood"), seen])
	# Damage in the host's game (raiders, say): the guest sees it.
	var b: Node = m.buildings[cells[2]]
	b.damage(30.0)
	var dmg := await _until(func(): return _msgs(g, "bd").any(func(x): return x["o"] == "h" and int(x["h"][0][0]) == guest_wall and int(x["h"][0][1]) == 70), 5.0)
	_check(dmg, "host_damage_reaches_guest", "the guest saw the wall at 70: %s" % dmg)
	# The guest patches it up: the host's game shows it mended.
	await _until(func(): return false, 0.2)
	r = _bb(g, {"o": "p", "id": guest_wall})
	a = await _answer(g, r)
	var mended := await _until(func(): return b.hp >= 99.0, 5.0)
	_check(int(a.get("ok", 0)) == 1 and mended, "guest_repair_seen_by_host", "answer %s; host's wall hp %.0f" % [a.get("ok"), b.hp])
	# The guest improves it and helps: the host's game shows the work, then level 2.
	await _until(func(): return false, 0.2)
	r = _bb(g, {"o": "u", "id": guest_wall})
	a = await _answer(g, r)
	var work := await _until(func(): return b.build_to == 2, 5.0)
	for i in 12:
		_bb(g, {"o": "h", "id": guest_wall})
		await _until(func(): return false, 0.34)
		if b.level == 2:
			break
	var lv2 := await _until(func(): return b.level == 2 and b.build_to == 0, 5.0)
	_check(int(a.get("ok", 0)) == 1 and work and lv2, "guest_upgrade_and_help_seen_by_host", "work shown %s; level %d" % [work, b.level])
	# Taking down: the guest can't take the host's; the host can take the guest's (refund to the host).
	await _until(func(): return false, 0.2)
	r = _bb(g, {"o": "d", "id": int(m.shared_building.id_at(cells[0]))})
	a = await _answer(g, r)
	var not_yours: bool = str(a.get("w", "")) == "not_yours" and m.buildings.has(cells[0])
	var w_before: int = m.player.count("wood")
	m._demolish(cells[2])
	var down := await _until(func(): return not m.buildings.has(cells[2]), 5.0)
	var refunded := await _until(func(): return m.player.count("wood") > w_before, 3.0)
	_check(not_yours and down and refunded, "take_down_permissions_in_game",
		"guest on the host's: %s; host on the guest's: gone %s, refund %s (wood %d -> %d)" % [a.get("w", ""), down, refunded, w_before, m.player.count("wood")])
	# Destroyed in the host's game: gone for everyone.
	var torch_id := int(m.shared_building.id_at(cells[1]))
	m._remove_structure(cells[1])
	var gone := await _until(func(): return _msgs(g, "bd").any(func(x): return x["o"] == "x" and int(x["id"]) == torch_id and int(x.get("ds", 0)) == 1), 5.0)
	var forgot := await _until(func(): return not m.shared_building.ids.has(torch_id), 5.0)   # (the host's game hears it a frame or so later)
	_check(gone and forgot, "destroyed_in_host_game_gone_for_all", "the guest was told %s" % gone)
	# The host's save keeps the settlement, and who built what.
	await _stand(g, cells[4])
	r = _bb(g, {"o": "b", "k": "wood_wall", "c": [cells[4].x, cells[4].y], "f": 0})
	a = await _answer(g, r)
	await _until(func(): return m.buildings.has(cells[4]), 5.0)
	m.save_game()
	var saved: Dictionary = SaveGame.read()
	var has_it := false
	for st in saved.get("structures", []):
		if int(st[0]) == cells[4].x and int(st[1]) == cells[4].y:
			has_it = true
	var owner := str(saved.get("mp_owners", {}).get("%d,%d" % [cells[4].x, cells[4].y], ""))
	_check(has_it and owner == "settle-guest", "host_save_keeps_settlement_and_owner", "in the save %s; built by %s" % [has_it, owner])
	g.leave()
	m.net.leave()
	m.queue_free()
	await _until(func(): return false, 1.0)


# ---------- Part B: the game as a guest ----------

## A stand-in host's game: its settlement when the room asks, and yes to whatever it's asked to confirm.
func _stand_in_host(x: Dictionary, h: NetClient, cells: Array) -> void:
	var t := str(x.get("t", ""))
	if t == "bwq":
		var rows := [[cells[0].x, cells[0].y, "wood_wall", 0, 1, 100, 0, 0], [cells[1].x, cells[1].y, "chest", 0, 1, 50, 0, 0]]
		h.send_message({"t": "bw", "s": 1, "i": 0, "of": 1, "d": JSON.stringify({"b": rows})})
	elif t == "bc":
		h.send_message({"t": "bv", "id": int(x["q"]), "ok": 1})

func _part_guest() -> void:
	var m := await _game()
	var cells := _free_cells(m, 8)
	var own_cell: Vector2i = cells[7]
	m._add_structure("wood_wall", own_cell)
	m.player.inventory["wood"] = 40
	m.player.inventory["stone"] = 0
	var h := _peer("settle-host", "Hale", {"wood": 10})
	h.create_opts = {"quick": true, "public": true}
	h.message_received.connect(_stand_in_host.bind(h, cells))
	h.host()
	await _until(func(): return h.is_joined() and not _snap(h).is_empty(), 10.0)
	m.mp_start(h.room)
	var shown := await _until(func(): return m.mp6() and m.mp_is_visiting() and m.buildings.has(cells[0]) and m.buildings.has(cells[1]), 10.0)
	_check(shown and not m.buildings.has(own_cell), "guest_sees_room_settlement", "visiting %s; host's two %s; own wall set aside %s" % [
		m.mp_is_visiting(), m.buildings.has(cells[0]) and m.buildings.has(cells[1]), not m.buildings.has(own_cell)])
	await _until(func(): return false, 0.6)   # (the room hears where the guest stands)
	var wood0: int = m.player.count("wood")
	m._try_build("wood_wall", cells[2])
	var unpaid: bool = m.player.count("wood") == wood0
	var built := await _until(func(): return m.buildings.has(cells[2]) and m.player.count("wood") == wood0 - 4, 6.0)
	_check(unpaid and built, "guest_build_paid_on_yes", "nothing paid before the answer %s; built and paid %s (wood %d)" % [unpaid, built, m.player.count("wood")])
	# The room counts no stone (the pack it read had none); the game has some now
	# (as if crafted since): refused, it saves for the room, and it goes up.
	m.player.inventory["stone"] = 5
	await _until(func(): return false, 0.3)
	m._try_build("torch_post", cells[3])
	var retried := await _until(func(): return m.buildings.has(cells[3]), 12.0)
	_check(retried and int(m.shared_building.stats["refused"]) >= 1 and m.player.count("stone") == 4, "not_enough_then_saved_and_retried",
		"refused first %d; up after the save %s; stone %d" % [int(m.shared_building.stats["refused"]), retried, m.player.count("stone")])
	# A dropped connection: back in, the same settlement, nothing doubled.
	var count0: int = m.buildings.size()
	var snaps0 := int(m.shared_building.stats["snapshots"])
	m.net.simulate_network_drop()
	var back := await _until(func(): return m.net.is_joined() and int(m.shared_building.stats["snapshots"]) > snaps0, 15.0)
	_check(back and m.buildings.size() == count0 and m.shared_building.ids.size() == count0, "reconnect_same_settlement",
		"back %s; buildings %d (were %d); ids %d" % [back, m.buildings.size(), count0, m.shared_building.ids.size()])
	# Leaving: your own settlement back.
	m.net.leave()
	var own := await _until(func(): return not m.mp_is_visiting(), 5.0)
	_check(own and m.buildings.has(own_cell) and not m.buildings.has(cells[0]), "leaving_brings_own_back", "own wall %s" % m.buildings.has(own_cell))
	h.leave()
	m.queue_free()
	await _until(func(): return false, 0.5)
