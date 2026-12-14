## MP7 (MULTIPLAYER_MP7_SHARED_INVENTORY_AND_TRADING.md): trading and giving,
## with the real game and a stand-in player (a plain NetClient). Against a LOCAL
## room server:
##   godot --headless --script res://tools/trade_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
## The game asks, the stand-in accepts; the trade screen opens; offers are made
## through the screen and both confirm; the room asks the game whether it holds
## its offer; the game's pack changes by exactly the trade, once (a repeat of the
## same trade changes nothing), and it's saved. Also: a gift received; a request
## declined; closing the screen calls the trade off; the game says no when it no
## longer holds its offer; and an offer of something the room hasn't counted
## yet (gained since the last save) goes through once the game has saved.
## Prints TRADE_TEST <name> PASS|FAIL <detail>, then TRADE_TEST_DONE <passed>/<total>.
extends SceneTree

const Api = preload("res://scripts/api.gd")
const NetClient = preload("res://scripts/net_client.gd")
const SaveGame = preload("res://scripts/save_game.gd")

var passed := 0
var total := 0


func _initialize() -> void:
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("TRADE_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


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



var _r := 100
func _tr(c: NetClient, msg: Dictionary) -> void:
	_r += 1
	msg["r"] = _r
	c.send_message(msg)


func _tw(c: NetClient, pred: Callable) -> Dictionary:
	var ok := await _until(func(): return _msgs(c, "tw").any(pred), 8.0)
	return _msgs(c, "tw").filter(pred).back() if ok else {}


## A new game (as a reopened tab: it reads the save on disk) back in the same room. Returns [game].
func _rejoin(room_code: String) -> Array:
	var g := await _game()
	g.mp_start(room_code)
	await _until(func(): return g.net.is_joined() and g.shared_trade.supported, 15.0)
	await _until(func(): return false, 2.5)   # (any exchange the room sends again arrives)
	return [g]


func _run() -> void:
	var probe: Api = Api.new()
	root.add_child(probe)
	if not probe.is_online() or not probe.mp_dev:
		print("TRADE_TEST_FAILED needs --api=http://127.0.0.1:PORT --mpdev=1 and a local room server")
		quit(1)
		return
	probe.queue_free()
	SaveGame.erase()
	var m := await _game()
	m.player.inventory["wood"] = 30
	m.player.inventory["iron"] = 0
	m.player.inventory["stone"] = 0
	m.player.inventory["berries"] = 2
	m.mp_start("new")
	var ok := await _until(func(): return m.net.is_joined() and m.shared_trade.supported, 10.0)
	_check(ok and int(m.shared_trade.room_count.get("wood", 0)) == 30, "room_counts_your_pack", "supported %s; the room counts wood %s" % [m.shared_trade.supported, m.shared_trade.room_count.get("wood")])
	var p := _peer("trade-peer", "Pell", {"iron": 6, "berries": 10})
	p.message_received.connect(func(x: Dictionary) -> void:
		if str(x.get("t", "")) == "tc":
			p.send_message({"t": "tv", "q": int(x["q"]), "ok": 1})
		if str(x.get("t", "")) == "tx":
			p.send_message({"t": "tk", "x": str(x["id"])}))
	p.join(m.net.invite_code())
	await _until(func(): return p.is_joined() and not _msgs(p, "lg").is_empty(), 10.0)
	var ps := int(p.you.get("n", 0))
	# 1. The game asks; the stand-in accepts; the screen opens.
	m.shared_trade.ask(ps)
	var asked := await _tw(p, func(x): return str(x["st"]) == "asked")
	_tr(p, {"t": "tr", "o": "accept", "id": int(asked.get("id", 0))})
	var opened := await _until(func(): return m.hud.is_inventory_open() and str(m.shared_trade.trade.get("st", "")) == "open", 8.0)
	_check(not asked.is_empty() and opened, "ask_accept_screen_opens", "asked %s; screen open %s" % [not asked.is_empty(), opened])
	# (the save as it is before any exchange: for the stale-save case at the end)
	m.save_game()
	var stale: Dictionary = SaveGame.read()
	# 2. Offers through the screen; both confirm; the room checks the game; the exchange.
	var id := int(asked.get("id", 0))
	m.shared_trade._on_screen("move:in:wood:5")
	await _tw(p, func(x): return int(x["id"]) == id and int((x["oa"] as Dictionary).get("wood", 0)) == 5)
	_tr(p, {"t": "tr", "o": "offer", "id": id, "it": {"iron": 2}})
	await _until(func(): return int(m.shared_trade.trade.get("ov", 0)) == 2, 8.0)
	m.shared_trade._on_screen("confirm")
	await _tw(p, func(x): return int(x["id"]) == id and int(x["ca"]) == 1)
	_tr(p, {"t": "tr", "o": "confirm", "id": id, "ov": 2})
	var done := await _until(func(): return m.player.count("iron") == 2, 8.0)
	await _until(func(): return false, 0.5)
	var saved: Dictionary = SaveGame.read()
	var sv_inv: Dictionary = saved.get("player", {}).get("inventory", {})
	_check(done and m.player.count("wood") == 25 and m.mp_trades.size() == 1 and not m.hud.is_inventory_open()
		and int(sv_inv.get("iron", 0)) == 2 and (saved.get("mp_trades", []) as Array).size() == 1 and int(m.shared_trade.stats["checks"]) >= 1,
		"trade_done_once_and_saved", "wood 30 -> %d, iron 0 -> %d; applied %s; screen closed %s; in the save: iron %d, ids %s; checked by the room %d" % [
		m.player.count("wood"), m.player.count("iron"), m.mp_trades, not m.hud.is_inventory_open(), int(sv_inv.get("iron", 0)), saved.get("mp_trades", []), int(m.shared_trade.stats["checks"])])
	# 3. The same exchange again (as a resend would bring it): nothing changes.
	if not done:
		print("TRADE_DEBUG trade %s stats %s peer tw %s ta %s" % [JSON.stringify(m.shared_trade.trade), JSON.stringify(m.shared_trade.stats),
			JSON.stringify(_msgs(p, "tw").slice(-3)), JSON.stringify(_msgs(p, "ta"))])
	m.net.message_received.emit({"t": "tx", "id": m.mp_trades[0] if not m.mp_trades.is_empty() else "X.1", "d": {"wood": -5, "iron": 2}, "n": ps})
	await _until(func(): return false, 0.3)
	_check(m.player.count("wood") == 25 and m.player.count("iron") == 2, "same_trade_twice_applied_once", "wood %d, iron %d" % [m.player.count("wood"), m.player.count("iron")])
	# 4. A gift received.
	_tr(p, {"t": "gv", "n": int(m.net.you.get("n", 0)), "it": {"berries": 3}})
	var gift := await _until(func(): return m.player.count("berries") == 5, 8.0)
	_check(gift, "gift_received", "berries 2 -> %d" % m.player.count("berries"))
	# 5. Declined.
	await _until(func(): return false, 0.3)
	m.shared_trade.ask(ps)
	var a2 := await _tw(p, func(x): return str(x["st"]) == "asked" and int(x["id"]) != id)
	_tr(p, {"t": "tr", "o": "decline", "id": int(a2.get("id", 0))})
	var off := await _until(func(): return m.shared_trade.trade.is_empty(), 8.0)
	_check(off and not a2.is_empty(), "declined", "the game's trade cleared %s" % off)
	# 6. Closing the screen calls it off.
	await _until(func(): return false, 0.3)
	m.shared_trade.ask(ps)
	var a3 := await _tw(p, func(x): return str(x["st"]) == "asked" and int(x["id"]) > int(a2.get("id", 0)))
	_tr(p, {"t": "tr", "o": "accept", "id": int(a3.get("id", 0))})
	await _until(func(): return m.hud.is_inventory_open(), 8.0)
	m.hud.close_inventory()
	var called := await _tw(p, func(x): return int(x["id"]) == int(a3.get("id", 0)) and str(x["st"]) == "closed")
	_check(str(called.get("w", "")) == "cancelled", "closing_the_screen_cancels", "the other side told: %s" % called.get("w", ""))
	# 7. The game no longer holds its offer (eaten meanwhile): it says no; nothing changes.
	await _until(func(): return false, 0.3)
	m.shared_trade.ask(ps)
	var a4 := await _tw(p, func(x): return str(x["st"]) == "asked" and int(x["id"]) > int(a3.get("id", 0)))
	var id4 := int(a4.get("id", 0))
	_tr(p, {"t": "tr", "o": "accept", "id": id4})
	await _until(func(): return str(m.shared_trade.trade.get("st", "")) == "open", 8.0)
	m.shared_trade._on_screen("move:in:berries:4")
	await _tw(p, func(x): return int(x["id"]) == id4 and int(x["ov"]) == 1)
	m.player.inventory["berries"] = 1   # (eaten)
	m.shared_trade._on_screen("confirm")
	await _tw(p, func(x): return int(x["id"]) == id4 and int(x["ca"]) == 1)
	_tr(p, {"t": "tr", "o": "confirm", "id": id4, "ov": 1})
	var refused := await _tw(p, func(x): return int(x["id"]) == id4 and str(x.get("w", "")) == "not_in_pack")
	_check(str(refused.get("st", "")) == "open" and m.player.count("berries") == 1 and m.mp_trades.size() == 2, "game_says_no_when_not_held",
		"back to %s; berries %d; trades applied %d (the gift and the first trade)" % [refused.get("st", ""), m.player.count("berries"), m.mp_trades.size()])
	# 8. Something the room hasn't counted (gained since the last save): the game saves, and it goes up.
	m.shared_trade._on_screen("move:out:berries:4")
	await _tw(p, func(x): return int(x["id"]) == id4 and (x["oa"] as Dictionary).is_empty())
	await _until(func(): return false, 0.3)
	m.player.inventory["stone"] = 4
	m.shared_trade._on_screen("move:in:stone:3")
	var stone := await _tw(p, func(x): return int(x["id"]) == id4 and int((x["oa"] as Dictionary).get("stone", 0)) == 3)
	_check(not stone.is_empty() and int(m.shared_trade.stats["refused"]) >= 1, "uncounted_item_offered_after_save", "the offer reached them %s (refused first %d; last refusal %s; the room counts %s)" % [not stone.is_empty(), int(m.shared_trade.stats["refused"]),
		m.shared_trade.stats["last_refusal"], JSON.stringify(m.shared_trade.room_count) + " errors " + str(m.net.stats["errors"])])
	m.shared_trade.cancel()
	await _until(func(): return false, 0.5)
	# 9. Back in with a save that's up to date, stale (from before any exchange) or
	# empty (lost): the room sends again what the save doesn't list; each exchange
	# is applied exactly once, whatever the save. (The game is closed abruptly each
	# time, as a closed tab is: its seat is kept for its return.)
	m.save_game()
	var room_code: String = m.net.room
	var trades_now: Array = m.mp_trades.duplicate()
	var cur_inv := {"wood": m.player.count("wood"), "iron": m.player.count("iron"), "berries": m.player.count("berries")}
	m.queue_free()
	await _until(func(): return false, 1.0)
	var r1: Array = await _rejoin(room_code)
	var g1: Node = r1[0]
	_check(int(g1.shared_trade.stats["applied"]) == 0 and g1.player.count("wood") == int(cur_inv["wood"]) and g1.player.count("iron") == int(cur_inv["iron"])
		and g1.player.count("berries") == int(cur_inv["berries"]), "rejoin_with_current_save_nothing_again",
		"applied again %d; wood %d iron %d berries %d (as before: %s)" % [int(g1.shared_trade.stats["applied"]), g1.player.count("wood"), g1.player.count("iron"), g1.player.count("berries"), cur_inv])
	g1.queue_free()
	await _until(func(): return false, 1.0)
	SaveGame.write(stale)
	var r2: Array = await _rejoin(room_code)
	var g2: Node = r2[0]
	var exp_wood := int(stale["player"]["inventory"].get("wood", 0)) - 5
	var exp_iron := int(stale["player"]["inventory"].get("iron", 0)) + 2
	var exp_berries := int(stale["player"]["inventory"].get("berries", 0)) + 3
	_check(int(g2.shared_trade.stats["applied"]) == trades_now.size() and g2.player.count("wood") == exp_wood and g2.player.count("iron") == exp_iron
		and g2.player.count("berries") == exp_berries and g2.mp_trades.size() == trades_now.size(), "rejoin_with_stale_save_each_once",
		"applied %d of %d; wood %d (want %d), iron %d (want %d), berries %d (want %d)" % [int(g2.shared_trade.stats["applied"]), trades_now.size(),
		g2.player.count("wood"), exp_wood, g2.player.count("iron"), exp_iron, g2.player.count("berries"), exp_berries])
	g2.save_game()
	g2.queue_free()
	await _until(func(): return false, 1.0)
	var r3: Array = await _rejoin(room_code)
	var g3: Node = r3[0]
	_check(int(g3.shared_trade.stats["applied"]) == 0 and g3.player.count("iron") == exp_iron, "and_again_nothing_twice",
		"applied again %d; iron %d" % [int(g3.shared_trade.stats["applied"]), g3.player.count("iron")])
	g3.queue_free()
	await _until(func(): return false, 1.0)
	SaveGame.erase()
	var r4: Array = await _rejoin(room_code)
	var g4: Node = r4[0]
	_check(int(g4.shared_trade.stats["applied"]) == trades_now.size() and g4.player.count("iron") == 2 and g4.player.count("berries") == 3
		and g4.player.count("wood") == 0, "rejoin_with_empty_save_each_once",
		"applied %d; a new pack plus each exchange once: wood %d (the 5 given can't go below 0), iron %d, berries %d" % [int(g4.shared_trade.stats["applied"]),
		g4.player.count("wood"), g4.player.count("iron"), g4.player.count("berries")])
	g4.queue_free()
	await _until(func(): return false, 0.5)
	p.leave()
	await _until(func(): return false, 0.5)
	SaveGame.erase()
	print("TRADE_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)
