## MP3: the multiplayer menus. The screens are drawn by hud_menus.gd ("mp" and
## "lobby"); this decides what they show and does what their buttons say, through
## main.gd's connection (net_client.gd). Everything a host does is checked by the
## room: these buttons only ask.
##
##   menu      Create a lobby · Join with an invitation · Public lobbies · Back
##   create    the lobby's name, private or public, players needed to start,
##             joining once started; Create
##   join      the invitation (ABC234-K7QX9MPT2W); Join
##   browse    public lobbies, a page at a time (fetched when opened or refreshed,
##             never polled)
##   lobby     the party: players (host, ready, away), the invitation (copy, and
##             for the host: new, revoke), ready, start, settings, remove, hand
##             over, close, leave; once started, the same without ready and start
##   settings  the host's: as create, saved to the room
##   worlds    MP8: your persistent worlds and those you've played in (open
##             yours; join one that's live); New world
##   world_new MP8: the new world's name; Create (then it opens as your lobby)
extends Node

const NetClient = preload("res://scripts/net_client.gd")
const CODE_CHARS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

## What the room's refusals mean, in plain words.
const WHY := {
	"bad_invite": "That invitation isn't right. Check it, or ask for a new one.",
	"invite_expired": "That invitation has expired. Ask the host for a new one.",
	"invite_revoked": "The host has cancelled that invitation. Ask for a new one.",
	"too_many_attempts": "Too many wrong invitations for that lobby. Wait ten minutes and try again.",
	"room_full": "That lobby is full (8 of 8).",
	"no_such_room": "That lobby no longer exists.",
	"in_game": "That session has started, and the host isn't letting anyone else in.",
	"kicked": "The host removed you from that lobby.",
	"room_closed": "The host closed the lobby.",
	"replaced": "You joined this lobby in another tab or window.",
	"multiplayer_off": "Multiplayer isn't available on this server right now.",
	"not_registered": "Couldn't reach the island server to sign you in.",
	"not_host": "Only the host can do that.",
	"not_ready": "Not everyone is ready.",
	"not_enough_players": "Not enough players to start.",
	"no_such_player": "They're no longer in the lobby.",
	"bad_room_code": "That isn't an invitation: it looks like ABC234-K7QX9MPT2W.",
	"network": "Couldn't reach the island server.",
	"too_many_worlds": "You have the most worlds allowed (10).",
	"too_many_rooms": "You've made a lot of lobbies in the last few minutes. Wait a little, then try again.",   # MP9
	"not_owner": "Only the world's owner can open it. Ask them to, then join.",
	"no_such_world": "That world no longer exists.",
	"server_error": "The island server couldn't open the world just now. Try again in a moment.",
}

var main: Node
var screen := ""              # "menu", "create", "join", "browse", "lobby", "settings", "wait"
var draft := {"name": "", "public": false, "min": 1, "join_in_game": true, "host_builds": false}
var _browse: Array = []
var _browse_next := ""
var _browse_after := ""
var _worlds: Array = []       # MP8: the last list fetched
var _message := ""
var _message_ok := true
var _wired: Node = null       # the connection whose signals are connected


func attach(game: Node) -> void:
	main = game


## The multiplayer menu (from the title screen or the pause menu).
func open_menu(msg := "", ok := true) -> void:
	_message = msg
	_message_ok = ok
	if _in_room():
		open_lobby()
		return
	screen = "menu"
	_show()


func open_lobby() -> void:
	screen = "lobby"
	_show()


# ---------- The connection ----------

func _in_room() -> bool:
	return main.net != null and main.net.state != NetClient.State.CLOSED and main.net.state != NetClient.State.IDLE


## Called by main.gd when it makes a new connection: follow its lobby and its end.
func wire(net: Node) -> void:
	if _wired == net:
		return
	_wired = net
	net.lobby_changed.connect(_on_lobby)
	net.closed.connect(_on_closed)
	net.error_received.connect(_on_error)


var _was_phase := ""

func _on_lobby(lobby: Dictionary) -> void:
	var phase := str(lobby.get("phase", ""))
	if phase == "playing" and _was_phase == "lobby":
		# Started: into the game (the title screen's Continue, if you came from there).
		main.hud.hide_menu()
		screen = ""
		if not main.started:
			if main.api.player_name == "":
				main.api.set_player_name("Wanderer")   # (a new player who came straight from an invitation)
			main._begin_run()
		main.hud.notify("The session has started.", "success")
	elif phase == "lobby" and (screen in ["lobby", "wait", ""] or _was_phase == ""):
		if screen == "" and _was_phase != "" and not main.hud.is_menu_open():
			pass   # (in the game with the lobby closed: nothing to show)
		else:
			screen = "lobby"
			if _was_phase == "":
				_message = ""
			_show(true)
	elif screen == "lobby" and main.hud.menu_screen() == "lobby":
		_show(true)
	_was_phase = phase


func _on_closed(code: String, text: String) -> void:
	_was_phase = ""
	if code == "left":
		return
	var msg: String = WHY.get(code, text)
	if main.started and not main.hud.is_menu_open():
		main.hud.notify("Multiplayer: %s" % msg, "warning")
		return
	open_menu(msg, false)


func _on_error(code: String, text: String) -> void:
	# Refusals of what you asked for in the lobby (start, settings...): shown there.
	if main.hud.menu_screen() in ["lobby", "mp"] and code in WHY:
		_message = "%s%s" % [WHY[code], (" " + text) if text != "" and code in ["not_ready", "not_enough_players"] else ""]
		_message_ok = false
		_show(true)


# ---------- Models ----------

func _show(keep_focus := false) -> void:
	match screen:
		"menu":
			main.hud.show_menu("mp", _menu_model(), main._on_menu_action, keep_focus)
		"create", "settings":
			main.hud.show_menu("mp", _create_model(), main._on_menu_action, keep_focus)
		"join":
			main.hud.show_menu("mp", _join_model(), main._on_menu_action, keep_focus)
		"browse":
			main.hud.show_menu("mp", _browse_model(), main._on_menu_action, keep_focus)
		"worlds":
			main.hud.show_menu("mp", _worlds_model(), main._on_menu_action, keep_focus)
		"world_new":
			main.hud.show_menu("mp", {"title": "New world", "subtitle": "A world of your own on %s, kept on the island server. Your friends play in it with you; it's saved as you go." % main.island_name,
				"field": {"label": "The world's name", "placeholder": ("%s's world" % main.api.player_name) if main.api.player_name != "" else "Your world", "text": "", "max": 40, "submit": "mp_world_create"},
				"items": [{"icon": "m_scroll", "label": "Create", "action": "mp_world_create"}, {"icon": "m_door", "label": "Back", "action": "mp_back"}]},
				main._on_menu_action, keep_focus)
		"wait":
			main.hud.show_menu("mp", {"title": "Multiplayer", "subtitle": "One moment…", "info": [_wait_text],
				"items": [{"icon": "m_door", "label": "Cancel", "action": "mp_cancel"}]}, main._on_menu_action, keep_focus)
		"lobby":
			main.hud.show_menu("lobby", lobby_model(), main._on_menu_action, keep_focus)
	main.hud.menu_message(_message, _message_ok)


func _menu_model() -> Dictionary:
	return {"title": "Multiplayer", "subtitle": "Play with up to seven friends on %s." % main.island_name, "items": [
		{"icon": "torch", "label": "Create a lobby", "detail": "Invite friends, or open it to anyone", "action": "mp_create"},
		{"icon": "m_scroll", "label": "Join with an invitation", "detail": "A code like ABC234-K7QX9MPT2W", "action": "mp_join"},
		{"icon": "m_horn", "label": "Public lobbies", "detail": "Find one to join", "action": "mp_browse"},
		{"icon": "m_cog", "label": "Your worlds", "detail": "Saved worlds you come back to", "action": "mp_worlds"},   # MP8
		{"icon": "m_door", "label": "Back", "action": "mp_back"},
	]}


## MP8: your worlds (opened by you, their owner) and those you've played in (joined while live).
func _worlds_model() -> Dictionary:
	var items := []
	for w in _worlds:
		var mine := bool(w.get("mine", false))
		var live := str(w.get("room", "")) != "" and w.get("room") != null
		var saved := float(w.get("saved_at", 0))
		var when := Time.get_datetime_string_from_unix_time(int(saved / 1000.0), true).left(16) if saved > 0.0 else "never played"
		var whose := "Yours" if mine else "%s's" % str(w.get("owner_name", "Someone"))
		items.append({"icon": "m_horn" if live else "m_scroll", "label": str(w.get("name", "World")),
			"action": "mp_world:" + str(w.get("id", "")), "enabled": mine or live,
			"detail": "%s · %s · %s" % [whose, "live now" if live else "saved " + when if saved > 0.0 else when,
				"open" if mine and not live else ("join" if live else "its owner opens it")]})
	items.append({"icon": "torch", "label": "New world", "detail": "Up to 10 of your own", "action": "mp_world_new"})
	items.append({"icon": "m_horn", "label": "Refresh", "action": "mp_worlds"})
	items.append({"icon": "m_door", "label": "Back", "action": "mp_back"})
	return {"title": "Your worlds", "subtitle": "Worlds are kept on the island server: felled trees, buildings and found places stay as you left them. Your own pack and progress stay yours.",
		"info": [] if not _worlds.is_empty() else ["No worlds yet. Make one, and invite your friends into it."], "items": items}


func _create_model() -> Dictionary:
	var editing := screen == "settings"
	var lb: Dictionary = main.net.lobby if editing and main.net != null else {}
	var d := draft
	var items_ := _settings_items(d, editing, lb)
	return {"title": "Lobby settings" if editing else "Create a lobby",
		"subtitle": "Only you, the host, can change these." if editing else "You'll be the host: you start the game when everyone's ready.",
		"field": {"label": "The lobby's name", "placeholder": ("%s's lobby" % main.api.player_name) if main.api.player_name != "" else "Your lobby", "text": str(d["name"]), "max": 32, "submit": "mp_create_go"},
		"items": items_}


func _settings_items(d: Dictionary, editing: bool, lb: Dictionary) -> Array:
	var out := [
		{"icon": "m_person", "label": "Public" if d["public"] else "Private", "action": "mp_opt_public",
			"detail": "Anyone can find it and join" if d["public"] else "Only with your invitation"},
		{"icon": "m_horn", "label": "Players needed to start: %d" % int(d["min"]), "action": "mp_opt_min", "detail": "1 to 8 (press again to change)"},
		{"icon": "torch", "label": "Join after the start: %s" % ("Yes" if d["join_in_game"] else "No"), "action": "mp_opt_jig",
			"detail": "Latecomers can come in" if d["join_in_game"] else "Closed once you start"},
		{"icon": "m_horn", "label": "Who builds: %s" % ("Only you" if d.get("host_builds", false) else "Everyone"), "action": "mp_opt_bm",
			"detail": "Only the host builds, takes down and improves" if d.get("host_builds", false) else "Everyone builds; only a building's builder or you take it down"},
		{"icon": "m_scroll", "label": "Save" if editing else "Create", "action": "mp_save_settings" if editing else "mp_create_go",
			"detail": lb.get("name", "") if editing else "Then share the invitation"},
		{"icon": "m_door", "label": "Back", "action": "mp_back"},
	]
	if not editing:
		out.remove_at(3)   # (MP6: who builds is set from the lobby's settings, once it's made)
	return out


func _join_model() -> Dictionary:
	return {"title": "Join with an invitation", "subtitle": "Paste or type the invitation the host shared.",
		"field": {"label": "Invitation", "placeholder": "ABC234-K7QX9MPT2W", "text": "", "max": 24, "submit": "mp_join_go"},
		"items": [
			{"icon": "m_scroll", "label": "Join", "action": "mp_join_go"},
			{"icon": "m_door", "label": "Back", "action": "mp_back"},
		]}


func _browse_model() -> Dictionary:
	var items := []
	for l in _browse:
		var status: String = {"open": "open", "full": "full", "in_game": "in game", "in_game_open": "in game, open"}.get(str(l.get("status", "")), str(l.get("status", "")))
		items.append({"icon": "m_horn", "label": str(l.get("name", "")), "action": "mp_pick:" + str(l.get("code", "")),
			"enabled": str(l.get("status", "")) in ["open", "in_game_open"],
			"detail": "%s · %d/%d · %d seat%s · %s" % [str(l.get("host", "")), int(l.get("players", 0)), int(l.get("max", 8)),
				int(l.get("seats", 0)), "" if int(l.get("seats", 0)) == 1 else "s", status]})
	if _browse_next != "":
		items.append({"icon": "m_scroll", "label": "More", "action": "mp_more"})
	items.append({"icon": "m_horn", "label": "Refresh", "action": "mp_browse"})
	items.append({"icon": "m_door", "label": "Back", "action": "mp_back"})
	return {"title": "Public lobbies", "subtitle": "Anyone can join these. Private lobbies aren't listed.",
		"info": [] if not _browse.is_empty() else ["No public lobbies right now. Create one, or refresh in a while."], "items": items}


## The lobby screen's model (also used by tests).
func lobby_model() -> Dictionary:
	var net = main.net
	var lb: Dictionary = net.lobby if net != null else {}
	var me := int(net.you.get("n", 0)) if net != null else 0
	var is_host: bool = net != null and net.is_host()
	var playing := str(lb.get("phase", "")) == "playing"
	var players := []
	var here := 0
	var ready := 0
	var my_ready := false
	for m in lb.get("members", []):
		var p := {"n": int(m.get("n", 0)), "name": str(m.get("name", "")), "host": bool(m.get("host", false)),
			"ready": bool(m.get("ready", false)), "away": bool(m.get("away", false)), "you": int(m.get("n", 0)) == me,
			"tag": "#" + str(m.get("id", "")).right(6)}
		players.append(p)
		if not p["away"]:
			here += 1
			if p["ready"] or p["host"]:
				ready += 1
		if p["you"]:
			my_ready = p["ready"]
	var mn := int(lb.get("min", 1))
	var can_start: bool = is_host and not playing and here >= mn and ready == here
	var buttons := []
	if not playing:
		if not is_host:
			buttons.append({"icon": "n_check" if not my_ready else "m_door", "label": "Ready" if not my_ready else "Not ready", "action": "lb_ready"})
		else:
			buttons.append({"icon": "torch", "label": "Start", "action": "lb_start", "enabled": can_start})
	else:
		buttons.append({"icon": "torch", "label": "Back to the game", "action": "lb_back"})
	buttons.append({"icon": "m_scroll", "label": "Copy invitation", "action": "lb_copy", "enabled": net != null and net.invite_code() != ""})
	if is_host:
		buttons.append({"icon": "m_cog", "label": "Settings", "action": "lb_settings"})
		buttons.append({"icon": "m_scroll", "label": "New invitation", "action": "lb_inv_new"})
		buttons.append({"icon": "m_door", "label": "Cancel invitation", "action": "lb_inv_revoke", "enabled": net.invite_code() != ""})
		buttons.append({"icon": "m_door", "label": "Close lobby", "action": "lb_close", "danger": true})
	buttons.append({"icon": "m_door", "label": "Leave", "action": "lb_leave", "danger": not is_host})
	var exp := float(lb.get("invite_exp", 0)) / 1000.0
	var left := exp - Time.get_unix_time_from_system()
	var wname := str(lb.get("world", {}).get("name", "")) if typeof(lb.get("world", {})) == TYPE_DICTIONARY else ""
	var sub := "%s%s lobby · %d of %d · %s" % ["World: %s · " % wname if wname != "" else "", "Public" if int(lb.get("pv", 0)) == 1 else "Private", here, int(lb.get("max", 8)),
		"started" if playing else ("ready to start" if can_start else "needs %d to start" % mn if here < mn else "waiting for everyone to be ready")]
	return {"name": str(lb.get("name", "Lobby")), "subtitle": sub, "players": players, "is_host": is_host, "playing": playing,
		"trade": main.shared_trade != null and main.shared_trade.supported,   # MP7: Trade and Give beside each player
		"count_text": "Players (%d of %d)%s" % [players.size(), int(lb.get("max", 8)), "" if playing else ", %d ready" % ready],
		"invite": net.invite_code() if net != null else "",
		"invite_label": ("Invitation · lasts %s more" % _hours(left)) if left > 0 and net != null and net.invite_code() != "" else "Invitation",
		"buttons": buttons, "can_start": can_start,
		"hint": "Esc  %s   ·   Arrow keys and Enter  choose" % ("back to the game" if playing else "the game behind (the lobby stays)")}


static func _hours(seconds: float) -> String:
	if seconds >= 3600.0:
		return "%d h" % int(seconds / 3600.0)
	return "%d min" % maxi(1, int(seconds / 60.0))


# ---------- Actions ----------

func on_action(a: String) -> void:
	_message = ""
	var net = main.net
	match a:
		"mp_open":
			open_menu()
		"mp_back", "back":
			match screen:
				"create", "join", "browse", "worlds":
					screen = "menu"
					_show()
				"world_new":
					screen = "worlds"
					_show()
				"settings":
					open_lobby()
				"lobby":
					main.hud.hide_menu()   # (the lobby stays; the pause menu brings it back)
					screen = ""
				"wait":
					on_action("mp_cancel")
				_:
					main.hud.hide_menu()
					screen = ""
					if main.hud.get("_menu_view") != null and not main.started:
						main._open_title()
		"mp_create":
			draft = {"name": "", "public": false, "min": 1, "join_in_game": true, "host_builds": false}
			screen = "create"
			_show()
		"mp_opt_public", "mp_opt_min", "mp_opt_jig", "mp_opt_bm":
			draft["name"] = main.hud._menu_view.field_edit.text
			if a == "mp_opt_public":
				draft["public"] = not draft["public"]
			elif a == "mp_opt_min":
				draft["min"] = wrapi(int(draft["min"]) + 1, 1, 9)
			elif a == "mp_opt_bm":
				draft["host_builds"] = not draft.get("host_builds", false)
			else:
				draft["join_in_game"] = not draft["join_in_game"]
			_show(true)
		"mp_create_go":
			draft["name"] = main.hud._menu_view.field_edit.text.strip_edges()
			_wait("Making your lobby…")
			main.mp_start("lobby", {"name": draft["name"], "public": draft["public"], "min": int(draft["min"]), "join_in_game": draft["join_in_game"]})
		"mp_join":
			screen = "join"
			_show()
		"mp_join_go":
			var code: String = main.hud._menu_view.field_edit.text.strip_edges().to_upper().replace(" ", "")
			if not _looks_like_invite(code):
				_message = WHY["bad_room_code"]
				_message_ok = false
				main.hud.menu_message(_message, false)
				return
			_wait("Joining the lobby…")
			main.mp_start(code)
		"mp_browse":
			_browse = []
			_browse_after = ""
			_fetch_page()
		"mp_more":
			_browse_after = _browse_next
			_fetch_page()
		"mp_cancel":
			main.mp_stop()
			open_menu()
		"mp_worlds":
			_fetch_worlds()
		"mp_world_new":
			screen = "world_new"
			_show()
		"mp_world_create":
			var wn: String = main.hud._menu_view.field_edit.text.strip_edges()
			_wait("Making your world…")
			main.api.mp_new_world(wn, func(ok: bool, data: Dictionary) -> void:
				if screen != "wait":
					return
				if not ok:
					screen = "worlds"
					_message = WHY.get(str(data.get("error", "network")), "Couldn't make the world.")
					_message_ok = false
					_show()
					return
				_open_world(str(data.get("world", {}).get("id", ""))))
		"lb_ready":
			if net != null:
				var mine := false
				for m in net.lobby.get("members", []):
					if int(m.get("n", 0)) == int(net.you.get("n", -1)):
						mine = bool(m.get("ready", false))
				net.set_ready(not mine)
		"lb_start":
			if net != null:
				net.start_game()
		"lb_copy":
			if net != null and net.invite_code() != "":
				DisplayServer.clipboard_set(invite_link(net.invite_code()))
				_message = "Copied: send it to your friends."
				_message_ok = true
				main.hud.menu_message(_message, true)
		"lb_inv_new":
			if net != null:
				net.invitation("new")
		"lb_inv_revoke":
			if net != null:
				net.invitation("revoke")
		"lb_settings":
			if net != null:
				draft = {"name": str(net.lobby.get("name", "")), "public": int(net.lobby.get("pv", 0)) == 1,
					"min": int(net.lobby.get("min", 1)), "join_in_game": int(net.lobby.get("jig", 1)) == 1, "host_builds": int(net.lobby.get("bm", 0)) == 1}
				screen = "settings"
				_show()
		"mp_save_settings":
			if net != null:
				draft["name"] = main.hud._menu_view.field_edit.text.strip_edges()
				net.change_settings({"name": str(draft["name"]), "pv": 1 if draft["public"] else 0, "min": int(draft["min"]),
					"jig": 1 if draft["join_in_game"] else 0, "bm": 1 if draft.get("host_builds", false) else 0})
			open_lobby()
		"lb_close":
			main._ask_confirm("Close the lobby?", "Everyone in it is sent away, and the invitation stops working.", "Close it", func():
				if main.net != null:
					main.net.close_lobby()
				main.hud.hide_menu())
			main._confirm_back = "lobby"
		"lb_leave":
			main.mp_stop()
			open_menu("You left the lobby.")
		"lb_back":
			main.hud.hide_menu()
			screen = ""
		_:
			if a.begins_with("mp_world:"):   # MP8
				var id := a.trim_prefix("mp_world:")
				for w in _worlds:
					if str(w.get("id", "")) == id and not bool(w.get("mine", false)) and str(w.get("room", "")) != "" and w.get("room") != null:
						_wait("Joining the world…")
						main.mp_start(str(w["room"]))   # (you've played there: a member comes in without an invitation)
						return
				_open_world(id)
			elif a.begins_with("mp_pick:"):
				_wait("Joining the lobby…")
				main.mp_start(a.trim_prefix("mp_pick:"))
			elif a.begins_with("lb_kick:") and net != null:
				net.kick(int(a.trim_prefix("lb_kick:")))
			elif a.begins_with("lb_host:") and net != null:
				net.hand_over(int(a.trim_prefix("lb_host:")))
			elif a.begins_with("lb_trade:") and main.shared_trade != null:   # MP7
				main.hud.hide_menu()
				screen = ""
				main.shared_trade.ask(int(a.trim_prefix("lb_trade:")))
			elif a.begins_with("lb_give:") and main.shared_trade != null:
				main.hud.hide_menu()
				screen = ""
				main.shared_trade.open_gift(int(a.trim_prefix("lb_give:")))


var _wait_text := ""

func _wait(text: String) -> void:
	screen = "wait"
	_wait_text = text
	_show()


func _fetch_page() -> void:
	screen = "browse"
	_show()
	main.hud.menu_message("Looking for lobbies…", true)
	main.api.mp_lobbies(_browse_after, func(ok: bool, data: Dictionary) -> void:
		if screen != "browse":
			return
		if not ok:
			_message = WHY.get(str(data.get("error", "network")), "Couldn't reach the island server.")
			_message_ok = false
		else:
			_browse.append_array(data.get("lobbies", []))
			_browse_next = str(data.get("next", "")) if data.get("next", null) != null else ""
			_message = "%d public lobb%s." % [_browse.size(), "y" if _browse.size() == 1 else "ies"]
			_message_ok = true
		_show(true))


## MP8: the list of your worlds (fetched when opened or refreshed, never polled).
func _fetch_worlds() -> void:
	screen = "worlds"
	_show()
	main.hud.menu_message("Looking for your worlds…", true)
	main.api.mp_worlds(func(ok: bool, data: Dictionary) -> void:
		if screen != "worlds":
			return
		if not ok:
			_message = WHY.get(str(data.get("error", "network")), "Couldn't reach the island server.")
			_message_ok = false
		else:
			_worlds = data.get("worlds", [])
			_message = "%d world%s." % [_worlds.size(), "" if _worlds.size() == 1 else "s"]
			_message_ok = true
		_show(true))


## MP8: opens your world: the server makes a room for it (a private lobby, its
## invitation yours to share) and the room loads it; or it's live already: in.
func _open_world(id: String) -> void:
	_wait("Opening the world…")
	main.api.mp_open_world(id, {"public": false, "min": 1, "join_in_game": true}, func(ok: bool, data: Dictionary) -> void:
		if screen != "wait":
			return
		if not ok:
			screen = "worlds"
			_message = WHY.get(str(data.get("error", "network")), "Couldn't open the world.")
			_message_ok = false
			_show()
			return
		var inv := str(data.get("invite", ""))
		main.mp_start(inv if inv != "" else str(data.get("room", ""))))


static func _looks_like_invite(code: String) -> bool:
	if code.length() != 17 or code[6] != "-":
		return false
	for i in code.length():
		if i != 6 and not CODE_CHARS.contains(code[i]):
			return false
	return true


## A link that opens the game straight into the lobby (on the web), or the code.
func invite_link(code: String) -> String:
	if OS.has_feature("web"):
		var base: Variant = JavaScriptBridge.eval("window.location.origin + window.location.pathname", true)
		if typeof(base) == TYPE_STRING and str(base) != "":
			return "%s?mp=1&invite=%s" % [base, code]
	return code
