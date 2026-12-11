## MP1 (MULTIPLAYER_MP1_NETWORKING_FOUNDATION.md): the game's multiplayer
## connection (net_client.gd) against a LOCAL room server:
##   cd server && npx wrangler dev --local --var MP_TICKET_SECRET:... --var MP_DEV_TICKETS:1
##   godot --headless --script res://tools/net_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
## Every client here is a real NetClient with its own Api node, so tickets, the
## socket, auth, heartbeat, reconnect and the debug panel all run as in the game.
##   host        a room made and joined; its code valid; one member
##   join        a second player joins: both see two members; presence "join"
##   ping        round trips measured; room status answered
##   drop        a socket dropped without a goodbye: the other sees "away", it
##               reconnects with a fresh ticket and the other sees "back"
##   replace     the same player joining again (a refresh) takes the seat; the
##               old connection is told "replaced" and does not reconnect
##   bad codes   a malformed code refused without a request; an unknown room
##               refused by the server (no_such_room), no reconnect loop
##   eight       eight players in one room; a ninth refused (room_full)
##   leave       leaving gives up the seat; the others see "leave"
##   panel       the debug panel's text has every field; it is off unless asked
##   game        the game with --mp=1 joins a room and shows it; without --mp it
##               makes no connection (single player unchanged)
## Prints NET_TEST <name> PASS|FAIL <detail>, then NET_TEST_DONE <passed>/<total>.
extends SceneTree

const Api = preload("res://scripts/api.gd")
const NetClient = preload("res://scripts/net_client.gd")
const NetDebug = preload("res://scripts/hud_netdebug.gd")

var passed := 0
var total := 0
var _n := 0
var results := {}


func _initialize() -> void:
	create_timer(600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("NET_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


## A client: its own Api (dev tickets, its own player id) and NetClient, with a log of events.
func _client(pid: String, pname: String) -> NetClient:
	var api: Api = Api.new()
	root.add_child(api)
	api.player_id = pid
	api.player_name = pname
	api.token = ""
	var c: NetClient = NetClient.new()
	root.add_child(c)
	c.attach_api(api)
	c.set_meta("api", api)
	c.set_meta("events", [])
	c.presence.connect(func(ev: String, who: Dictionary, _m: Array) -> void:
		(c.get_meta("events") as Array).append("%s:%s" % [ev, str(who.get("name", ""))]))
	c.closed.connect(func(code: String, _t: String) -> void:
		(c.get_meta("events") as Array).append("closed:" + code))
	c.room_status.connect(func(m: Array) -> void:
		(c.get_meta("events") as Array).append("status:%d" % m.size()))
	return c


func _free(c: NetClient) -> void:
	if c.state != NetClient.State.CLOSED and c.state != NetClient.State.IDLE:
		c.leave()
	(c.get_meta("api") as Node).queue_free()
	c.queue_free()


func _until(cond: Callable, seconds: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		if cond.call():
			return true
		await process_frame
	return cond.call()


func _events(c: NetClient) -> Array:
	return c.get_meta("events")


func _run() -> void:
	var probe: Api = Api.new()
	root.add_child(probe)
	if not probe.is_online() or not probe.mp_dev:
		print("NET_TEST_FAILED needs --api=http://127.0.0.1:PORT --mpdev=1 and a local room server")
		quit(1)
		return
	probe.queue_free()

	# --- host
	var a := _client("net-a", "Ann")
	var t0 := Time.get_ticks_msec()
	a.create_opts = {"quick": true, "public": true}   # (MP3: started at once, no lobby; public: joined by code)
	a.host()
	var ok := await _until(func(): return a.is_joined(), 10.0)
	_check(ok and NetClient.valid_room_code(a.room) and a.members.size() == 1, "host",
		"room %s, %d member(s), joined in %d ms (state %s)" % [a.room, a.members.size(), Time.get_ticks_msec() - t0, a.state_name()])
	if not ok:
		_finish()
		return
	var code := a.room

	# --- join
	var b := _client("net-b", "Bram")
	b.join(code.to_lower())   # codes are case-insensitive for people typing them
	ok = await _until(func(): return b.is_joined() and a.members.size() == 2, 10.0)
	_check(ok and b.members.size() == 2 and "join:Bram" in _events(a), "join",
		"Bram sees %d, Ann sees %d, Ann's events %s" % [b.members.size(), a.members.size(), _events(a)])

	# --- ping and status
	ok = await _until(func(): return int(a.stats["rtt_samples"]) >= 2 and int(b.stats["rtt_samples"]) >= 2, 15.0)
	a.request_status()
	var st := await _until(func(): return "status:2" in _events(a), 5.0)
	_check(ok and st and float(a.stats["rtt_ms"]) >= 0.0, "ping",
		"Ann %.1f ms (avg %.1f, %d samples), Bram %.1f ms; status answered %s" % [a.stats["rtt_ms"], a.stats["rtt_avg_ms"],
		a.stats["rtt_samples"], b.stats["rtt_ms"], st])
	results["rtt_ms_godot"] = a.stats["rtt_avg_ms"]

	# --- drop and reconnect
	b.simulate_network_drop()
	var saw_away := await _until(func(): return "away:Bram" in _events(a), 10.0)
	var back := await _until(func(): return b.is_joined() and "back:Bram" in _events(a), 20.0)
	_check(saw_away and back and int(b.stats["reconnects"]) == 1 and a.members.size() == 2, "drop",
		"away seen %s, back %s, Bram reconnects %d, members %d" % [saw_away, back, b.stats["reconnects"], a.members.size()])

	# --- the same player again (a refresh in another tab)
	var b2 := _client("net-b", "Bram")
	b2.join(code)
	ok = await _until(func(): return b2.is_joined() and "closed:replaced" in _events(b), 10.0)
	await _until(func(): return false, 1.5)
	_check(ok and b.state == NetClient.State.CLOSED and a.members.size() == 2, "replace",
		"new joined %s, old %s (%s), members %d" % [b2.is_joined(), b.state_name(), _events(b), a.members.size()])
	_free(b)

	# --- bad codes
	var c := _client("net-c", "Cass")
	c.join("ab1")
	var bad_local := "closed:bad_room_code" in _events(c) and int(c.stats["sent"]) == 0
	c.join("QQQQQQ")
	var unknown := await _until(func(): return c.state == NetClient.State.CLOSED and "closed:no_such_room" in _events(c), 10.0)
	_check(bad_local and unknown and int(c.stats["reconnects"]) == 0, "bad codes",
		"malformed refused locally %s; unknown room %s (%s)" % [bad_local, unknown, _events(c)])
	_free(c)

	# --- eight players, a ninth refused
	var more: Array = []
	for i in 6:
		var m := _client("net-%d" % i, "P%d" % i)
		m.join(code)
		more.append(m)
	ok = await _until(func():
		for m in more:
			if not m.is_joined():
				return false
		return a.members.size() == 8, 15.0)
	var ninth := _client("net-9", "Nine")
	ninth.join(code)
	var refused := await _until(func(): return "closed:room_full" in _events(ninth), 10.0)
	_check(ok and refused and a.members.size() == 8, "eight",
		"8 in the room %s (Ann sees %d); ninth refused %s (%s)" % [ok, a.members.size(), refused, _events(ninth)])
	_free(ninth)
	for m in more:
		_free(m)
	await _until(func(): return a.members.size() == 2, 10.0)

	# --- leave
	b2.leave()
	ok = await _until(func(): return "leave:Bram" in _events(a) and a.members.size() == 1, 10.0)
	_check(ok and b2.state == NetClient.State.CLOSED, "leave", "Ann sees %d; %s" % [a.members.size(), _events(a).slice(-3)])
	_free(b2)

	# --- the debug panel
	var panel = NetDebug.new(a)
	root.add_child(panel)
	await process_frame
	var txt: String = panel.text()
	var fields := ["State: joined", "Room: " + code, "Players: 1 / 8", "Ping:", "Messages:", "Reconnects:", "Errors:"]
	var missing: Array = []
	for f in fields:
		if not txt.contains(f):
			missing.append(f)
	# This is a debug build (the editor binary), so allowed() is true; it still needs asking for.
	var asked := "--netdebug=1" in OS.get_cmdline_user_args()
	_check(missing.is_empty() and NetDebug.allowed() == OS.is_debug_build() and NetDebug.requested() == asked, "panel",
		"missing %s; requested %s (flag given %s); allowed %s (debug build %s)" % [missing, NetDebug.requested(), asked,
		NetDebug.allowed(), OS.is_debug_build()])
	print("NET_PANEL_TEXT\n" + txt)
	panel.queue_free()
	_free(a)
	await _until(func(): return false, 0.5)

	await _game()
	_finish()


## The game itself: --mp=1 (asked for through the user args of this run) joins a room.
func _game() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--mp=1" in args:
		# Single player: the game makes no connection at all.
		var main: Node = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		for i in 10:
			await process_frame
		_check(main.get("net") == null, "game single player", "net is %s" % main.get("net"))
		main.queue_free()
		return
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var ok := await _until(func(): return main.get("net") != null and main.net.is_joined(), 20.0)
	var has_panel := false
	for ch in main.get_children():
		if ch.get_script() == NetDebug:
			has_panel = true
	var noted := false
	for n in main.hud._feedback.notes() if main.hud._feedback != null else []:
		if str(n["text"]).begins_with("Room "):
			noted = true
	_check(ok and has_panel == NetDebug.enabled(), "game multiplayer",
		"joined %s room %s; panel %s; notice %s" % [ok, main.net.room if main.get("net") != null else "-", has_panel, noted])
	main.net.leave()
	main.queue_free()


func _finish() -> void:
	print("NET_TEST_RESULTS " + JSON.stringify(results))
	print("NET_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)
