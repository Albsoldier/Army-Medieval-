## MP3 (MULTIPLAYER_MP3_LOBBIES_AND_INVITATIONS.md): the lobby, in the real game,
## against a LOCAL room server:
##   godot --headless --script res://tools/lobby_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
## Part A, the game as HOST (stand-in guests are plain NetClients): a private
## lobby made from the menus' own actions; its screen (players, the invitation,
## Start not yet allowed); guests join with the invitation and get ready; Start
## allowed and done (the menu closes, the session is on); a guest removed.
## Part B, the game as a GUEST: a wrong invitation (the menu says so); the public
## lobby browser lists a stand-in host's lobby; joining it from the list; Ready
## from the lobby screen; the host starts; the host hands the lobby over to the
## game (it becomes the host).
## Prints LOBBY_TEST <name> PASS|FAIL <detail>, then LOBBY_TEST_DONE <passed>/<total>.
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
	print("LOBBY_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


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
	return m


func _peer(pid: String, pname: String) -> NetClient:
	var api: Api = Api.new()
	root.add_child(api)
	api.player_id = pid
	api.player_name = pname
	var c: NetClient = NetClient.new()
	root.add_child(c)
	c.attach_api(api)
	c.set_meta("api", api)
	return c


func _member(lobby: Dictionary, n: int) -> Dictionary:
	for m in lobby.get("members", []):
		if int(m.get("n", 0)) == n:
			return m
	return {}


func _run() -> void:
	var probe: Api = Api.new()
	root.add_child(probe)
	if not probe.is_online() or not probe.mp_dev:
		print("LOBBY_TEST_FAILED needs --api=http://127.0.0.1:PORT --mpdev=1 and a local room server")
		quit(1)
		return
	probe.queue_free()
	SaveGame.erase()
	await _part_host()
	await _part_guest()
	SaveGame.erase()
	print("LOBBY_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


func _part_host() -> void:
	var m := await _game()
	var ui = m.lobby_ui
	# The menus' own actions: Multiplayer, Create a lobby, settings, Create.
	m._on_menu_action("mp_open")
	var menu_ok: bool = m.hud.menu_screen() == "mp" and ui.screen == "menu"
	m._on_menu_action("mp_create")
	m.hud._menu_view.field_edit.text = "Test Hall"
	m._on_menu_action("mp_opt_min")   # 1 -> 2 players to start
	var made := await _until(func(): return false, 0.1)
	m._on_menu_action("mp_create_go")
	var in_lobby := await _until(func(): return m.net != null and m.net.phase() == "lobby" and m.hud.menu_screen() == "lobby", 15.0)
	var model: Dictionary = ui.lobby_model()
	_check(menu_ok and in_lobby and model["name"] == "Test Hall" and model["is_host"] and (model["players"] as Array).size() == 1
		and str(model["invite"]).length() == 17 and not model["can_start"], "host_creates_private_lobby",
		"menu %s; lobby screen %s; name %s; invite %s; can start %s" % [menu_ok, in_lobby, model.get("name"), model.get("invite"), model.get("can_start")])
	var invite: String = m.net.invite_code()
	# Two guests join with the invitation.
	var g1 := _peer("lobby-g1", "Gwen")
	var g2 := _peer("lobby-g2", "Hal")
	g1.join(invite)
	g2.join(invite)
	var both := await _until(func(): return g1.is_joined() and g2.is_joined() and (ui.lobby_model()["players"] as Array).size() == 3, 15.0)
	model = ui.lobby_model()
	_check(both and not model["can_start"], "guests_join_with_invitation", "3 in the lobby %s; can start before ready %s" % [both, model["can_start"]])
	# Ready: the host's screen shows it, and Start becomes possible.
	g1.set_ready(true)
	g2.set_ready(true)
	var ready := await _until(func(): return ui.lobby_model()["can_start"], 10.0)
	_check(ready and str(ui.lobby_model()["count_text"]).contains("3 ready"), "everyone_ready_start_allowed", str(ui.lobby_model()["count_text"]))
	# A guest asking to start: refused by the room.
	g1.start_game()
	await _until(func(): return false, 0.5)
	_check(m.net.phase() == "lobby", "guest_cannot_start", "phase %s" % m.net.phase())
	m._on_menu_action("lb_start")
	var on := await _until(func(): return m.net.is_playing() and g1.is_playing() and not m.hud.is_menu_open(), 10.0)
	_check(on, "host_starts_session", "playing %s, menu closed %s" % [m.net.is_playing(), not m.hud.is_menu_open()])
	# Removing a guest (from the lobby screen's button).
	var hal_n := int(g2.you.get("n", 0))
	var removed := [false]
	g2.closed.connect(func(code: String, _t: String) -> void: removed[0] = code == "kicked")
	ui.open_lobby()
	m._on_menu_action("lb_kick:%d" % hal_n)
	var gone := await _until(func(): return removed[0] and _member(m.net.lobby, hal_n).is_empty(), 10.0)
	_check(gone, "host_removes_guest", "guest told kicked %s; gone from the lobby %s" % [removed[0], _member(m.net.lobby, hal_n).is_empty()])
	# Leaving: the menu says so; the connection is down.
	m._on_menu_action("lb_leave")
	_check(m.net == null and m.hud.menu_screen() == "mp", "host_leaves", "connection %s; screen %s" % [m.net, m.hud.menu_screen()])
	g1.leave()
	m.queue_free()
	await _until(func(): return false, 1.0)


func _part_guest() -> void:
	var host := _peer("lobby-h", "Hale")
	host.create_opts = {"name": "Hale's Open Shore", "public": true, "min": 1}
	host.host()
	await _until(func(): return host.is_joined(), 10.0)
	var priv := _peer("lobby-p", "Pia")
	priv.create_opts = {"name": "Pia's private hall", "public": false}
	priv.host()
	await _until(func(): return priv.is_joined(), 10.0)
	var m := await _game()
	var ui = m.lobby_ui
	# A wrong invitation for a real (private) lobby: refused, the menu says why.
	m._on_menu_action("mp_open")
	m._on_menu_action("mp_join")
	m.hud._menu_view.field_edit.text = "%s-ZZZZZZZZZZ" % priv.room
	m._on_menu_action("mp_join_go")
	var said := await _until(func(): return m.hud.menu_screen() == "mp" and str(m.hud._menu_view.message).contains("isn't right"), 15.0)
	_check(said, "wrong_invitation_explained", str(m.hud._menu_view.message))
	# Malformed: refused at once, nothing sent.
	m._on_menu_action("mp_join")
	m.hud._menu_view.field_edit.text = "hello"
	m._on_menu_action("mp_join_go")
	_check(ui.screen == "join" and str(m.hud._menu_view.message).contains("ABC234"), "malformed_invitation_refused", str(m.hud._menu_view.message))
	# The browser lists the public lobby; joining it from the list.
	m._on_menu_action("mp_back")
	m._on_menu_action("mp_browse")
	var listed := await _until(func(): return ui._browse.any(func(l): return str(l.get("code", "")) == host.room), 10.0)
	var row: Dictionary = {}
	for l in ui._browse:
		if str(l.get("code", "")) == host.room:
			row = l
	_check(listed and str(row.get("name", "")) == "Hale's Open Shore" and str(row.get("host", "")) == "Hale" and int(row.get("players", 0)) == 1,
		"browser_lists_public_lobby", str(row))
	m._on_menu_action("mp_pick:" + host.room)
	var in_lobby := await _until(func(): return m.net != null and m.net.phase() == "lobby" and m.hud.menu_screen() == "lobby", 15.0)
	var model: Dictionary = ui.lobby_model()
	_check(in_lobby and not model["is_host"] and (model["players"] as Array).size() == 2, "guest_joins_from_browser", "players %d" % (model.get("players", []) as Array).size())
	m._on_menu_action("lb_ready")
	var me := int(m.net.you.get("n", 0))
	var r1 := await _until(func(): return bool(_member(host.lobby, me).get("ready", false)), 10.0)
	_check(r1, "guest_ready_from_lobby_screen", "host sees ready %s" % r1)
	host.start_game()
	var on := await _until(func(): return m.net.is_playing() and not m.hud.is_menu_open(), 10.0)
	_check(on, "host_starts_guest_enters_game", "playing %s; menu closed %s" % [m.net.is_playing(), not m.hud.is_menu_open()])
	# The host hands the lobby to the game: it's the host now (and its world the shared one).
	host.hand_over(me)
	var mine := await _until(func(): return m.net.is_host() and ui.lobby_model()["is_host"], 10.0)
	_check(mine, "handover_to_game", "the game is host %s" % mine)
	host.leave()
	priv.leave()
	m.mp_stop()
	m.queue_free()
	await _until(func(): return false, 0.5)
