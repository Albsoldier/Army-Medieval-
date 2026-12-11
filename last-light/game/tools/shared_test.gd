## MP2 (MULTIPLAYER_MP2_PLAYER_SYNCHRONIZATION.md): the shared world: one
## settlement per room, the host's. Against a LOCAL room server:
##   godot --headless --script res://tools/shared_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
## Part A, the game as the HOST (a stand-in guest, a plain NetClient):
##   the host's buildings reach the guest; a guest's request to build is done by
##   the host's game and seen by the guest; one on a taken tile is refused, with
##   why; a request to take down is done.
## Part B, the game as a GUEST (a stand-in host sends a settlement):
##   the host's settlement is shown, the guest's own set aside (buildings and
##   settlers); saving while there keeps the guest's own settlement in the save;
##   building pays and asks the host; a refusal gives the cost back; taking down
##   gives the refund once done; with the host away, nothing changes and the
##   cost comes back; chests are the host's; leaving the room brings the guest's
##   own settlement back.
## Prints SHARED_TEST <name> PASS|FAIL <detail>, then SHARED_TEST_DONE <passed>/<total>.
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
	print("SHARED_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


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


## Free tiles a few metres from where the survivor stands (not on them).
func _free_cells(m: Node, n: int) -> Array:
	var out: Array = []
	var me: Vector2i = m.world.cell_of(m.player.pos)
	for r in range(4, 40):
		for dx in range(-r, r + 1, 3):
			for dy in [-r, r]:
				var c := me + Vector2i(dx, dy)
				if m.world.can_build(c) and not out.has(c):
					out.append(c)
					if out.size() >= n:
						return out
	return out


func _peer(pid: String, pname: String) -> NetClient:
	var api: Api = Api.new()
	root.add_child(api)
	api.player_id = pid
	api.player_name = pname
	var c: NetClient = NetClient.new()
	root.add_child(c)
	c.attach_api(api)
	c.set_meta("api", api)
	c.set_meta("chunks", {})
	c.set_meta("worlds", [])
	c.set_meta("requests", [])
	c.set_meta("answers", [])
	c.world_chunk.connect(func(m: Dictionary) -> void:
		var parts: Dictionary = c.get_meta("chunks")
		var s := int(m["s"])
		if not parts.has(s):
			parts[s] = {}
		parts[s][int(m["i"])] = str(m["d"])
		if (parts[s] as Dictionary).size() == int(m["of"]):
			var text := ""
			for i in int(m["of"]):
				text += str(parts[s][i])
			(c.get_meta("worlds") as Array).append(JSON.parse_string(text)))
	c.build_request.connect(func(m: Dictionary) -> void: (c.get_meta("requests") as Array).append(m))
	c.build_answer.connect(func(m: Dictionary) -> void: (c.get_meta("answers") as Array).append(m))
	c.set_meta("other", [])
	c.message_received.connect(func(m: Dictionary) -> void: (c.get_meta("other") as Array).append(m))
	return c


func _has_row(world: Dictionary, cell: Vector2i, kind: String) -> bool:
	for st in world.get("structures", []):
		if int(st[0]) == cell.x and int(st[1]) == cell.y and str(st[2]) == kind:
			return true
	return false


func _run() -> void:
	var probe: Api = Api.new()
	root.add_child(probe)
	if not probe.is_online() or not probe.mp_dev:
		print("SHARED_TEST_FAILED needs --api=http://127.0.0.1:PORT --mpdev=1 and a local room server")
		quit(1)
		return
	probe.queue_free()
	SaveGame.erase()
	var cells := await _part_host()
	await _part_guest(cells)
	SaveGame.erase()
	print("SHARED_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


# ---------- Part A: the game as the host ----------

func _part_host() -> Array:
	var m := await _game()
	var cells := _free_cells(m, 6)
	m._add_structure("wood_wall", cells[0])
	m._add_structure("torch_post", cells[1])
	m.mp_start("new")
	var ok := await _until(func(): return m.net.is_joined(), 10.0)
	_check(ok and m.net.is_host() and m.shared_world.is_host(), "game_is_host", "joined %s, host %s" % [ok, m.net.is_host()])
	var g := _peer("shared-guest", "Gwen")
	g.join(m.net.invite_code())   # (MP3: a private room: with its invitation)
	var got := await _until(func(): return g.is_joined() and not (g.get_meta("worlds") as Array).is_empty(), 10.0)
	var w: Dictionary = (g.get_meta("worlds") as Array).back() if got else {}
	_check(got and _has_row(w, cells[0], "wood_wall") and _has_row(w, cells[1], "torch_post") and (w["structures"] as Array).size() == m.buildings.size(),
		"host_world_reaches_guest", "%d buildings received (host has %d)" % [(w.get("structures", []) as Array).size(), m.buildings.size()])
	# A guest asks to build a wall: the host's game puts it up; the guest sees it.
	g.send_message({"t": "bq", "o": "b", "k": "wood_wall", "c": [cells[2].x, cells[2].y], "f": 0, "r": 5})
	var ans := await _until(func(): return (g.get_meta("answers") as Array).any(func(a): return int(a["r"]) == 5), 10.0)
	var a5: Dictionary = (g.get_meta("answers") as Array).filter(func(a): return int(a["r"]) == 5).front() if ans else {}
	var seen := await _until(func(): return _has_row((g.get_meta("worlds") as Array).back(), cells[2], "wood_wall"), 5.0)
	_check(ans and int(a5.get("ok", 0)) == 1 and m.buildings.has(cells[2]) and seen, "guest_build_done_by_host",
		"answer %s; host has it %s; guest sees it %s" % [a5, m.buildings.has(cells[2]), seen])
	# On a taken tile: refused, with why.
	g.send_message({"t": "bq", "o": "b", "k": "wood_wall", "c": [cells[0].x, cells[0].y], "f": 0, "r": 6})
	await _until(func(): return (g.get_meta("answers") as Array).any(func(a): return int(a["r"]) == 6), 10.0)
	var a6: Array = (g.get_meta("answers") as Array).filter(func(a): return int(a["r"]) == 6)
	_check(not a6.is_empty() and int(a6[0]["ok"]) == 0 and str(a6[0]["w"]) != "", "guest_build_on_taken_tile_refused", str(a6))
	# Taking down.
	g.send_message({"t": "bq", "o": "d", "k": "", "c": [cells[2].x, cells[2].y], "f": 0, "r": 7})
	await _until(func(): return (g.get_meta("answers") as Array).any(func(a): return int(a["r"]) == 7), 10.0)
	var gone := await _until(func(): return not _has_row((g.get_meta("worlds") as Array).back(), cells[2], "wood_wall"), 5.0)
	_check(not m.buildings.has(cells[2]) and gone, "guest_demolish_done_by_host", "host still has it %s; guest's view updated %s" % [m.buildings.has(cells[2]), gone])
	g.leave()
	m.net.leave()
	m.queue_free()
	await _until(func(): return false, 1.0)
	return cells


# ---------- Part B: the game as a guest ----------

func _part_guest(cells: Array) -> void:
	var h := _peer("shared-host", "Hale")
	h.create_opts = {"quick": true, "public": true}
	h.host()
	await _until(func(): return h.is_joined(), 10.0)
	# The stand-in host's settlement: two walls and a torch post.
	var host_world := {"structures": [[cells[0].x, cells[0].y, "wood_wall", 100.0, {}], [cells[1].x, cells[1].y, "torch_post", 60.0, {}],
		[cells[3].x, cells[3].y, "chest", 50.0, {"wood": 7}]], "facings": {}, "upgrades": {}}
	var text := JSON.stringify(host_world)
	h.send_message({"t": "wd", "s": 1, "i": 0, "of": 1, "d": text})
	var m := await _game()
	# The guest's own settlement: a wall elsewhere, and a settler.
	var own_cell: Vector2i = cells[5]
	m._add_structure("wood_wall", own_cell)
	var st = m._spawn_settler("Ivo", 1, m.player.pos + Vector2(40, 0), m.player.pos + Vector2(40, 0), 30.0)
	m.player.inventory["wood"] = 40
	m.mp_start(h.room)
	var shown := await _until(func(): return m.net.is_joined() and m.mp_is_visiting() and m.buildings.has(cells[0]), 10.0)
	_check(shown and m.buildings.has(cells[1]) and m.buildings.has(cells[3]) and not m.buildings.has(own_cell) and m.settlers.is_empty() and not m.shared_world.is_host(),
		"guest_sees_host_settlement", "visiting %s; host's buildings %s; own wall hidden %s; settlers set aside %s" % [
		shown, m.buildings.has(cells[1]), not m.buildings.has(own_cell), m.settlers.is_empty()])
	# Saving now keeps the guest's own settlement.
	m.save_game()
	var saved: Dictionary = SaveGame.read()
	var own_saved := _has_row(saved, own_cell, "wood_wall") and not _has_row(saved, cells[0], "wood_wall")
	var settlers_saved: Array = saved.get("village", {}).get("settlers", [])
	_check(own_saved and settlers_saved.size() == 1, "save_keeps_own_settlement",
		"own wall saved %s, host's not %s; settlers saved %d" % [_has_row(saved, own_cell, "wood_wall"), not _has_row(saved, cells[0], "wood_wall"), settlers_saved.size()])
	# MP4: the host's chest, through the host's game: putting in leaves your pack at
	# once (shown in the chest); taking out arrives when the host's game says how many.
	var chest: Node = m.buildings[cells[3]]
	m._open_chest(chest)
	var opened: bool = m.hud.is_inventory_open()
	var w_in: int = m.player.count("wood")
	m._on_storage_action("move:in:wood:5")
	var cq_ok := await _until(func(): return (h.get_meta("other") as Array).any(func(x): return x["t"] == "cq"), 5.0)
	var cq: Dictionary = (h.get_meta("other") as Array).filter(func(x): return x["t"] == "cq").back() if cq_ok else {}
	var paid: bool = m.player.count("wood") == w_in - 5 and int(chest.items.get("wood", 0)) == 12
	h.send_message({"t": "ca", "to": int(cq.get("n", 0)), "r": int(cq.get("r", 0)), "ok": 1, "a": 5})
	await _until(func(): return false, 0.5)
	m._on_storage_action("move:out:wood:3")
	var cq2_ok := await _until(func(): return (h.get_meta("other") as Array).filter(func(x): return x["t"] == "cq").size() >= 2, 5.0)
	var cq2: Dictionary = (h.get_meta("other") as Array).filter(func(x): return x["t"] == "cq").back() if cq2_ok else {}
	var before_take: int = m.player.count("wood")
	h.send_message({"t": "ca", "to": int(cq2.get("n", 0)), "r": int(cq2.get("r", 0)), "ok": 1, "a": 3})
	var took := await _until(func(): return m.player.count("wood") == before_take + 3, 5.0)
	_check(opened and cq_ok and str(cq.get("o", "")) == "put" and int(cq.get("a", 0)) == 5 and paid and cq2_ok and str(cq2.get("o", "")) == "take" and took
		and int(chest.items.get("wood", 0)) == 9, "guest_chest_through_host",
		"opened %s; put 5: asked %s, paid at once %s; take 3: asked %s, arrived on the answer %s (before it: %d); chest now %d" % [opened, cq_ok, paid, cq2_ok, took,
		before_take - (w_in - 5), int(chest.items.get("wood", 0))])
	m.hud.close_inventory()
	# Building: paid at once, the request reaches the host.
	m.player.pos = m.world.cell_center(cells[4]) + Vector2(48, 0)
	var wood0: int = m.player.count("wood")
	var sent: bool = m._try_build("wood_wall", cells[2])
	var req := await _until(func(): return not (h.get_meta("requests") as Array).is_empty(), 10.0)
	var rq: Dictionary = (h.get_meta("requests") as Array).back() if req else {}
	var cost := int(Structure.info("wood_wall")["cost"].get("wood", 0))
	_check(sent and req and str(rq.get("k", "")) == "wood_wall" and int(rq.get("n", 0)) == int(m.net.you.get("n", -1)) and m.player.count("wood") == wood0 - cost,
		"guest_build_request", "sent %s; host got %s with the guest's seat; wood %d -> %d" % [sent, rq.get("k", ""), wood0, m.player.count("wood")])
	# The host says no: the cost comes back.
	h.send_message({"t": "ba", "to": int(rq.get("n", 0)), "r": int(rq.get("r", 0)), "ok": 0, "w": "Something is in the way there now."})
	var back := await _until(func(): return m.player.count("wood") == wood0, 5.0)
	_check(back, "refused_build_refunded", "wood back to %d" % m.player.count("wood"))
	# Taking down the host's wall: the refund once the host says it's done.
	var wood1: int = m.player.count("wood")
	m._demolish(cells[0])
	await _until(func(): return (h.get_meta("requests") as Array).size() >= 2, 5.0)
	var dq: Dictionary = (h.get_meta("requests") as Array).back()
	var before_answer: int = m.player.count("wood")
	h.send_message({"t": "ba", "to": int(dq.get("n", 0)), "r": int(dq.get("r", 0)), "ok": 1})
	var refunded := await _until(func(): return m.player.count("wood") > wood1, 5.0)
	_check(str(dq.get("o", "")) == "d" and before_answer == wood1 and refunded, "guest_demolish_refund_on_answer",
		"request %s; wood %d before the answer, %d after" % [dq.get("o", ""), before_answer, m.player.count("wood")])
	# The host's next snapshot: the wall gone for the guest too.
	host_world["structures"].remove_at(0)
	h.send_message({"t": "wd", "s": 2, "i": 0, "of": 1, "d": JSON.stringify(host_world)})
	var updated := await _until(func(): return not m.buildings.has(cells[0]), 5.0)
	_check(updated and m.buildings.has(cells[1]), "host_change_seen_by_guest", "wall gone %s, torch post kept %s" % [updated, m.buildings.has(cells[1])])
	# The host's connection drops: the room says the host is away; the cost comes back.
	h.simulate_network_drop()
	await _until(func(): return false, 0.3)
	var wood2: int = m.player.count("wood")
	m._try_build("wood_wall", cells[2])
	var away := await _until(func(): return m.player.count("wood") == wood2 and int(m.shared_world.stats["requests_refused"]) >= 2, 10.0)
	_check(away, "host_away_refunded", "wood %d (was %d); refused %d" % [m.player.count("wood"), wood2, m.shared_world.stats["requests_refused"]])
	# MP3/MP4: the host leaves for good: the lobby passes to the guest (the game),
	# which takes charge of the same settlement (its own stays set aside).
	await _until(func(): return h.is_joined(), 15.0)
	var sent0 := int(m.shared_world.stats["snapshots_sent"])
	h.leave()
	var handed := await _until(func(): return m.net.is_host() and int(m.shared_world.stats["snapshots_sent"]) > sent0, 10.0)
	_check(handed and m.mp_is_visiting() and m.buildings.has(cells[1]) and not m.buildings.has(own_cell), "host_leaves_world_carries_on",
		"the game is host %s and sends the settlement %s; the same settlement %s; own still set aside %s" % [m.net.is_host(),
		int(m.shared_world.stats["snapshots_sent"]) > sent0, m.buildings.has(cells[1]), not m.buildings.has(own_cell)])
	# Leaving the room: the guest's own settlement back.
	m.net.leave()
	var own := await _until(func(): return not m.mp_is_visiting(), 5.0)
	_check(own and m.buildings.has(own_cell) and not m.buildings.has(cells[1]) and m.settlers.size() == 1 and m.settlers[0] == st,
		"leaving_brings_own_settlement_back", "own wall %s; host's gone %s; settler back %s" % [m.buildings.has(own_cell), not m.buildings.has(cells[1]), m.settlers.size() == 1])
	m.queue_free()
	await _until(func(): return false, 0.5)
