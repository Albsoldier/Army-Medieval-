## MP1: the multiplayer connection manager.
##
## One secure WebSocket to a room on the island server (a Cloudflare Durable
## Object, server/src/room.js), speaking protocol v1 (server/src/mp.js). It knows
## nothing about the game's world, rendering or UI: the game listens to its
## signals, and MP2 will send its own message types through send_message().
##
## Flow: ask the server for a join ticket (Api.mp_ticket: your account token is
## checked there, never sent to the room) -> open wss://.../api/mp/rooms/CODE/ws
## -> send {t:"auth", ticket} -> "welcome" -> joined. A ping every few seconds
## keeps the seat and measures the round trip. If the socket drops, it reconnects
## with a fresh ticket, waiting longer each time (with jitter), up to
## MAX_RECONNECTS tries; the room keeps your seat for its grace period.
##
## Everything is polled from _process(): nothing ever blocks the game loop. On
## the web, a browser timer (once a second) also services the connection when
## frames stop: browsers stop drawing a hidden tab, and a long stall (loading,
## a slow machine) would otherwise let the heartbeat lapse and drop the player.
extends Node

signal state_changed(state: int)
signal joined(room: String, you: Dictionary, members: Array)
signal presence(event: String, who: Dictionary, members: Array)
signal room_status(members: Array)
signal message_received(msg: Dictionary)   # any type the client doesn't handle itself (MP2)
signal error_received(code: String, text: String)
signal closed(code: String, text: String)  # final: no more reconnecting
## MP2: everyone's last movement, from the welcome (Array of pm-shaped Dictionaries).
signal states_received(states: Array)
## MP2: another player's movement {n, p, y, s, f, q, st}.
signal player_moved(msg: Dictionary)
## MP2: another player's look {n, a, g, h} (also each one in the welcome).
signal look_received(msg: Dictionary)
## MP2, the shared world: a chunk of the host's world {s, i, of, d}; a guest's
## request to the host {n, o, k, c, f, r}; the host's answer to us {r, ok, w}.
signal world_chunk(msg: Dictionary)
signal build_request(msg: Dictionary)
signal build_answer(msg: Dictionary)
## MP3: the lobby changed (players, ready, host, settings, invitation, phase).
signal lobby_changed(lobby: Dictionary)

enum State { IDLE, TICKET, CONNECTING, AUTHING, JOINED, RECONNECTING, CLOSED }
const STATE_NAMES := ["idle", "getting ticket", "connecting", "authenticating", "joined", "reconnecting", "closed"]

const PROTOCOL := 1
const MAX_MESSAGE := 2048
const MAX_WORLD_MESSAGE := 16384   # MP2: a chunk of the host's world
const CONNECT_TIMEOUT := 10.0      # seconds to open the socket and be welcomed
const MAX_RECONNECTS := 8
const BACKOFF_BASE := 1.0          # 1, 2, 4, 8 ... seconds, capped, +/- 25 % jitter
const BACKOFF_CAP := 15.0
const ROOM_CODE_CHARS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
## Close reasons after which reconnecting cannot help.
const FINAL_CODES := ["room_full", "no_such_room", "replaced", "unsupported_version", "bad_ticket",
	"wrong_room", "multiplayer_off", "left", "kicked", "room_closed",
	"bad_invite", "invite_expired", "invite_revoked", "too_many_attempts", "in_game"]   # (MP3)

## Supplies join tickets: func(room: String, cb: Callable(ok: bool, data: Dictionary)).
## data has "ticket" on success. Default: Api.mp_ticket (set by attach_api).
var ticket_source: Callable
## Creates rooms: func(ticket: String, cb: Callable(ok, data)) -> data.room.
var room_creator: Callable
var base_url := ""

var state: int = State.IDLE
var room := ""
var you: Dictionary = {}
## MP2: the room's host (the player who made it): {id, n}. Their world is the shared one.
var room_host: Dictionary = {}
## MP3: the lobby as the room last told it (see server/src/room.js lobbyState).
var lobby: Dictionary = {}
## MP3: the invitation's secret we joined (or made the room) with; kept for reconnects.
var invite_secret := ""
## MP3: the settings a new lobby is made with (host()).
var create_opts: Dictionary = {}
var members: Array = []
var heartbeat := 5.0
var server_timeout := 20.0
var grace := 30.0
var last_error := ""

## For the debug panel and the report.
var stats := {
	"sent": 0, "received": 0, "bytes_sent": 0, "bytes_received": 0,
	"reconnects": 0, "attempt": 0, "rtt_ms": -1.0, "rtt_avg_ms": -1.0, "rtt_samples": 0,
	"errors": [],   # the last few, newest last
	"connect_ms": -1.0,
	"mv_sent": 0, "pm_received": 0, "mv_refused": 0,   # MP2
}
## MP2: false once the room has refused "mv" as unknown (an older server):
## movement is then simply not sent, the connection carries on.
var movement_supported := true
var _mv_seq := 0
## The server's clock, estimated from the pongs (ms): server_now_ms().
var _clock_offset := 0.0
var _clock_rtt := INF
var _clock_known := false

var _ws: WebSocketPeer = null
var _want := false
var _creating := false
var _phase_time := 0.0          # seconds in the current connecting/authing phase
var _retry_in := -1.0
var _since_ping := 0.0
var _since_rx := 0.0
var _seq := 0
var _pings: Dictionary = {}     # seq -> Time.get_ticks_usec() at send
var _open_usec := 0
var _token := 0                 # invalidates callbacks from older attempts
var _rng := RandomNumberGenerator.new()
var _pending_ticket := ""       # sent as "auth" once the socket opens
var _last_tick_usec := 0        # the last time the connection was serviced
var _js_tick = null             # web: the JavaScript callback, kept alive here
var _js_interval := -1


func _init() -> void:
	_rng.randomize()


func _ready() -> void:
	_last_tick_usec = Time.get_ticks_usec()
	if OS.has_feature("web"):
		_js_tick = JavaScriptBridge.create_callback(_on_js_tick)
		var window = JavaScriptBridge.get_interface("window")
		_js_interval = int(window.setInterval(_js_tick, 1000))


func _exit_tree() -> void:
	if _js_interval >= 0:
		JavaScriptBridge.get_interface("window").clearInterval(_js_interval)
		_js_interval = -1


## Web only: if no frame has serviced the connection for over a second (a hidden
## tab, a stalled page), do it from the browser's timer instead.
func _on_js_tick(_args: Array) -> void:
	if (Time.get_ticks_usec() - _last_tick_usec) / 1e6 > 1.5:
		_service()


## Uses the game's Api node for tickets, rooms and the server address.
func attach_api(api: Node) -> void:
	base_url = str(api.base_url)
	ticket_source = func(r: String, cb: Callable) -> void: api.mp_ticket(r, cb)
	room_creator = func(t: String, cb: Callable) -> void: api.mp_create_room(t, cb, create_opts)


static func valid_room_code(code: String) -> bool:
	if code.length() != 6:
		return false
	for c in code:
		if not ROOM_CODE_CHARS.contains(c):
			return false
	return true


func state_name() -> String:
	return STATE_NAMES[state]


func is_joined() -> bool:
	return state == State.JOINED


# ---------- Public: host, join, leave ----------

## Creates a new room, then joins it.
func host() -> void:
	_reset_for_new_session()
	_creating = true
	_want = true
	_set_state(State.TICKET)
	var tok := _token
	ticket_source.call("*", func(ok: bool, data: Dictionary) -> void:
		if tok != _token:
			return
		if not ok:
			_fail(str(data.get("error", "no_ticket")), "Could not get a ticket to make a room.")
			return
		room_creator.call(str(data.get("ticket", "")), func(ok2: bool, d2: Dictionary) -> void:
			if tok != _token:
				return
			_creating = false
			if not ok2 or not valid_room_code(str(d2.get("room", ""))):
				_fail(str(d2.get("error", "no_room")), "Could not make a room.")
				return
			room = str(d2["room"])
			var inv := str(d2.get("invite", ""))
			invite_secret = inv.get_slice("-", 1) if "-" in inv else ""
			_connect_now()))


## Joins an existing room by its six-letter code (a public lobby, or one you
## have a seat in), or by an invitation "ABC234-K7QX9MPT2W" (MP3).
func join(code: String) -> void:
	_reset_for_new_session()
	code = code.strip_edges().to_upper()
	invite_secret = ""
	if code.length() == 17 and code[6] == "-":
		invite_secret = code.substr(7)
		code = code.left(6)
	if not valid_room_code(code):
		_fail("bad_room_code", "That isn't a room code.")
		return
	room = code
	_want = true
	_connect_now()


## Leaves the room for good (the seat is given up at once).
func leave() -> void:
	_want = false
	_token += 1
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_send_raw({"t": "leave"})
		_ws.close(1000, "leave")
	_ws = null
	members = []
	_retry_in = -1.0
	_set_state(State.CLOSED)
	closed.emit("left", "You left the room.")


## Asks the room for its member list (answered with room_status).
func request_status() -> void:
	if is_joined():
		_send_raw({"t": "status"})


## For MP2: sends a message of a type the server accepts. Returns false if not joined
## or too large.
func send_message(msg: Dictionary) -> bool:
	if not is_joined():
		return false
	return _send_raw(msg.duplicate())


## MP2: your own movement: position (metres), facing (radians), state (0 idle,
## 1 walk, 2 run), flags (mp.js F). The caller decides when (a few times a
## second, and only when something changed).
func send_move(p: Vector3, yaw: float, s: int, f: int) -> bool:
	if not is_joined() or not movement_supported:
		return false
	_mv_seq += 1
	var ok := _send_raw({"t": "mv", "p": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)],
		"y": snappedf(wrapf(yaw, -PI, PI), 0.001), "s": s, "f": f, "q": _mv_seq})
	if ok:
		stats["mv_sent"] += 1
	return ok


## MP3: the lobby's phase: "lobby" (gathering), "playing" (started), or "" (not told yet).
func phase() -> String:
	return str(lobby.get("phase", ""))


## MP3: started (movement and the shared settlement are on only then).
func is_playing() -> bool:
	return is_joined() and phase() == "playing"


## MP3: the lobby's actions. The room decides: only the host's are carried out.
func set_ready(on: bool) -> bool:
	return send_message({"t": "rd", "r": 1 if on else 0})


func start_game() -> bool:
	return send_message({"t": "go"})


func kick(n: int) -> bool:
	return send_message({"t": "kick", "n": n})


func hand_over(n: int) -> bool:
	return send_message({"t": "host", "n": n})


func close_lobby() -> bool:
	return send_message({"t": "close"})


func change_settings(settings: Dictionary) -> bool:
	var m := settings.duplicate()
	m["t"] = "set"
	return send_message(m)


func invitation(op: String) -> bool:
	return send_message({"t": "inv", "o": op})


## The invitation to share ("ABC234-K7QX9MPT2W"), or "".
func invite_code() -> String:
	var inv: Variant = lobby.get("invite", null)
	return str(inv) if inv != null else ""


## MP2: whether you are the room's host (whose world everyone shares).
## MP8: the persistent world this room holds ({id, name}), or {} for an ordinary room.
func world() -> Dictionary:
	var w: Variant = lobby.get("world", {})
	return w if typeof(w) == TYPE_DICTIONARY else {}


func is_host() -> bool:
	return not room_host.is_empty() and str(room_host.get("id", "")) == str(you.get("id", "-"))


## MP2: the server's clock now (ms), as well as it can be told from here.
func server_now_ms() -> float:
	return Time.get_ticks_usec() / 1000.0 + _clock_offset


## Test hook: drops the socket without a goodbye, as a network failure would.
func simulate_network_drop() -> void:
	if _ws != null:
		_ws.close(4000, "simulated drop")
		_on_socket_lost("network", "Connection lost.")


# ---------- Loop ----------

func _process(_delta: float) -> void:
	_service()


## Timing here is by the real clock, not the frame's delta: the engine caps a
## frame's delta, so on a page drawing one frame a second the heartbeat would
## otherwise run several times too slow and the room would time the player out.
func _service() -> void:
	var now := Time.get_ticks_usec()
	var delta := clampf((now - _last_tick_usec) / 1e6, 0.0, 60.0)
	_last_tick_usec = now
	if _retry_in >= 0.0:
		_retry_in -= delta
		if _retry_in < 0.0:
			_connect_now()
		return
	if _ws == null:
		return
	_ws.poll()
	var rs := _ws.get_ready_state()
	if rs == WebSocketPeer.STATE_OPEN:
		if _pending_ticket != "":
			_phase_time = 0.0
			if state != State.RECONNECTING:
				_set_state(State.AUTHING)
			var ticket := _pending_ticket
			_pending_ticket = ""
			var auth := {"t": "auth", "ticket": ticket, "min": PROTOCOL, "max": PROTOCOL}
			if invite_secret != "":
				auth["inv"] = invite_secret
			_send_raw(auth)
		while _ws != null and _ws.get_available_packet_count() > 0:
			var pkt := _ws.get_packet()
			_on_packet(pkt)
		if _ws == null:
			return
		if state == State.AUTHING or state == State.CONNECTING:
			_phase_time += delta
			if _phase_time > CONNECT_TIMEOUT:
				_on_socket_lost("connect_timeout", "The room did not answer.")
				return
		if state == State.JOINED:
			_since_ping += delta
			_since_rx += delta
			if _since_ping >= heartbeat:
				_ping()
			if _since_rx > server_timeout:
				_on_socket_lost("timeout", "The room stopped answering.")
	elif rs == WebSocketPeer.STATE_CONNECTING:
		_phase_time += delta
		if _phase_time > CONNECT_TIMEOUT:
			_on_socket_lost("connect_timeout", "Could not reach the room.")
	elif rs == WebSocketPeer.STATE_CLOSED:
		var reason := _ws.get_close_reason()
		_on_socket_lost("closed_%d" % _ws.get_close_code() if reason == "" else reason, "Connection closed.")


# ---------- Internals ----------

func _reset_for_new_session() -> void:
	_token += 1
	if _ws != null:
		_ws.close()
	_ws = null
	_retry_in = -1.0
	stats["attempt"] = 0
	members = []
	you = {}
	room = ""
	lobby = {}
	room_host = {}


func _ws_url() -> String:
	var u := base_url
	if u.begins_with("https://"):
		u = "wss://" + u.trim_prefix("https://")
	elif u.begins_with("http://"):
		u = "ws://" + u.trim_prefix("http://")
	return "%s/api/mp/rooms/%s/ws" % [u, room]


func _connect_now() -> void:
	_retry_in = -1.0
	if not _want:
		return
	_set_state(State.TICKET if state != State.RECONNECTING else State.RECONNECTING)
	var tok := _token
	ticket_source.call(room, func(ok: bool, data: Dictionary) -> void:
		if tok != _token or not _want:
			return
		if not ok:
			var code := str(data.get("error", "no_ticket"))
			if code in FINAL_CODES or int(data.get("status", 0)) == 401:
				_fail(code, "The server refused a ticket.")
			else:
				_on_socket_lost(code, "Could not get a ticket.")
			return
		_open_socket(str(data.get("ticket", ""))))


func _open_socket(ticket: String) -> void:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 65536
	_ws.outbound_buffer_size = 65536
	_pending_ticket = ticket
	_phase_time = 0.0
	_open_usec = Time.get_ticks_usec()
	var err := _ws.connect_to_url(_ws_url())
	if err != OK:
		_ws = null
		_on_socket_lost("connect_failed", "Could not open a connection (%d)." % err)
		return
	if state != State.RECONNECTING:
		_set_state(State.CONNECTING)


func _send_raw(msg: Dictionary) -> bool:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	msg["v"] = PROTOCOL   # (callers pass a fresh Dictionary)
	var text := JSON.stringify(msg)
	var size := text.to_utf8_buffer().size()
	if size > (MAX_WORLD_MESSAGE if str(msg.get("t", "")) == "wd" else MAX_MESSAGE):
		_note_error("too_large", "A message was too large to send.")
		return false
	if _ws.send_text(text) != OK:
		return false
	stats["sent"] += 1
	stats["bytes_sent"] += size
	return true


func _ping() -> void:
	_since_ping = 0.0
	_seq += 1
	_pings[_seq] = Time.get_ticks_usec()
	if _pings.size() > 16:
		_pings.erase(_pings.keys()[0])
	_send_raw({"t": "ping", "seq": _seq})


func _on_packet(pkt: PackedByteArray) -> void:
	stats["received"] += 1
	stats["bytes_received"] += pkt.size()
	_since_rx = 0.0
	var data: Variant = JSON.parse_string(pkt.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY or not data.has("t"):
		_note_error("bad_server_message", "The room sent something unreadable.")
		return
	var msg: Dictionary = data
	match str(msg["t"]):
		"welcome":
			you = msg.get("you", {})
			members = msg.get("members", [])
			heartbeat = maxf(1.0, float(msg.get("hb", 5000)) / 1000.0)
			server_timeout = maxf(heartbeat * 2.0, float(msg.get("timeout", 20000)) / 1000.0)
			grace = float(msg.get("grace", 30000)) / 1000.0
			stats["connect_ms"] = (Time.get_ticks_usec() - _open_usec) / 1000.0
			_mv_seq = 0   # (the room starts each connection's sequence afresh)
			if msg.has("st") and not _clock_known:
				# A first guess from the welcome (one way: half the join's round trip ahead).
				_clock_offset = float(msg["st"]) - Time.get_ticks_usec() / 1000.0
				_clock_known = true
			if state == State.RECONNECTING:
				stats["reconnects"] += 1
			stats["attempt"] = 0
			_since_ping = heartbeat   # measure the round trip straight away
			_set_state(State.JOINED)
			room_host = msg.get("host", {})
			joined.emit(room, you, members)
			states_received.emit(msg.get("states", []))
			for lk in msg.get("looks", []):
				look_received.emit(lk)
		"pong":
			var seq := int(msg.get("seq", -1))
			if _pings.has(seq):
				var rtt := (Time.get_ticks_usec() - int(_pings[seq])) / 1000.0
				_pings.erase(seq)
				stats["rtt_ms"] = rtt
				var n := int(stats["rtt_samples"]) + 1
				stats["rtt_samples"] = n
				var avg := float(stats["rtt_avg_ms"])
				stats["rtt_avg_ms"] = rtt if avg < 0.0 else avg + (rtt - avg) / minf(n, 20.0)
				if msg.has("st"):
					# The server's clock at the middle of the round trip. The quickest round
					# trips give the best estimate; slower ones only nudge it.
					var mid := (Time.get_ticks_usec() / 1000.0) - rtt / 2.0
					var off := float(msg["st"]) - mid
					if rtt <= _clock_rtt * 1.25 or not _clock_known:
						_clock_offset = off if not _clock_known or _clock_rtt == INF else lerpf(_clock_offset, off, 0.5)
						_clock_rtt = minf(rtt, _clock_rtt * 1.1 if _clock_rtt != INF else rtt)
						_clock_known = true
					else:
						_clock_offset = lerpf(_clock_offset, off, 0.05)
						_clock_rtt *= 1.02   # (forget an old best slowly)
		"presence":
			members = msg.get("members", members)
			presence.emit(str(msg.get("event", "")), msg.get("who", {}), members)
		"room":
			members = msg.get("members", members)
			room_status.emit(members)
		"ack":
			pass
		"pm":
			stats["pm_received"] += 1
			player_moved.emit(msg)
		"pl":
			look_received.emit(msg)
		"wd":
			world_chunk.emit(msg)
		"lobby":
			lobby = msg
			room_host = msg.get("host", room_host)
			lobby_changed.emit(lobby)
		"bq":
			build_request.emit(msg)
		"ba":
			build_answer.emit(msg)
		"error":
			var code := str(msg.get("code", "error"))
			if code == "bad_move":
				stats["mv_refused"] += 1
			elif code == "unknown_type" and _mv_seq > 0 and movement_supported:
				movement_supported = false   # an MP1 room: it doesn't take movement
				_note_error(code, "This room's server doesn't take movement (older version).")
				return
			_note_error(code, str(msg.get("msg", code)))
			error_received.emit(code, str(msg.get("msg", "")))
		"bye":
			# The room is closing this socket. Some hosts don't deliver the close frame
			# after a server-side close, so the goodbye itself counts as the close.
			var reason := str(msg.get("reason", "closed"))
			_on_socket_lost(reason, "The room closed the connection (%s)." % reason)
		_:
			message_received.emit(msg)


func _on_socket_lost(code: String, text: String) -> void:
	if _ws != null:
		_ws.close()
	_ws = null
	_pings.clear()
	if not _want:
		return
	_note_error(code, text)
	if code in FINAL_CODES:
		_fail(code, text)
		return
	var attempt := int(stats["attempt"]) + 1
	stats["attempt"] = attempt
	if attempt > MAX_RECONNECTS or (room == "" and not _creating):
		_fail(code, "Gave up after %d tries." % MAX_RECONNECTS)
		return
	var wait := minf(BACKOFF_CAP, BACKOFF_BASE * pow(2.0, attempt - 1))
	_retry_in = wait * _rng.randf_range(0.75, 1.25)
	_token += 1
	_set_state(State.RECONNECTING)


func _fail(code: String, text: String) -> void:
	_want = false
	_token += 1
	if _ws != null:
		_ws.close()
	_ws = null
	_retry_in = -1.0
	_note_error(code, text)
	_set_state(State.CLOSED)
	closed.emit(code, text)


func _note_error(code: String, text: String) -> void:
	last_error = code
	var errs: Array = stats["errors"]
	errs.append("%s: %s" % [code, text])
	while errs.size() > 6:
		errs.pop_front()


func _set_state(s: int) -> void:
	if s == state:
		return
	state = s
	state_changed.emit(s)
