## Talks to the Islander island server (a Cloudflare Worker backed by Turso).
## If no server URL is configured, the game runs offline and every call
## reports failure, so the game never depends on the network to be playable.
extends Node

const PROFILE_PATH := "user://profile.cfg"

var base_url := ""
var player_name := ""
var player_id := ""
var token := ""
var username := ""  # set once the player has an account they can log in with
## MP1, local development only: ask a local room server (wrangler dev with
## MP_DEV_TICKETS=1) for tickets without an account. Set by ?mpdev=1 / --mpdev=1,
## and only honoured when the server address is localhost.
var mp_dev := false
## MP4, local development only: the kit a dev ticket carries (a real ticket's
## comes from the cloud save, read by the server). Set by main.gd.
var dev_kit_fn: Callable = Callable()
var dev_pack_fn: Callable = Callable()   # MP6: local development only (a real ticket's pack is read from the cloud save)


func _ready() -> void:
	base_url = str(ProjectSettings.get_setting("last_light/api/base_url", "")).strip_edges()
	if OS.has_feature("web"):
		# Lets you point a web build at another server: index.html?api=https://...
		var override: Variant = JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('api') || ''", true)
		if typeof(override) == TYPE_STRING and (str(override).begins_with("https://") or _is_local_url(str(override))):
			base_url = str(override)
		var dev: Variant = JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('mpdev') || ''", true)
		mp_dev = typeof(dev) == TYPE_STRING and str(dev) == "1"
	for arg in OS.get_cmdline_user_args():   # native test runs: -- --api=http://127.0.0.1:8787
		if arg.begins_with("--api="):
			var a := arg.trim_prefix("--api=")
			if a.begins_with("https://") or _is_local_url(a):
				base_url = a
		elif arg == "--mpdev=1":
			mp_dev = true
	base_url = base_url.trim_suffix("/")
	if not _is_local_url(base_url):
		mp_dev = false   # dev tickets are a localhost-only thing
	_load_profile()


## Plain http is accepted only for a server on this machine (development).
static func _is_local_url(u: String) -> bool:
	return u.begins_with("http://127.0.0.1") or u.begins_with("http://localhost")


func is_online() -> bool:
	return base_url != ""


func can_post() -> bool:
	return is_online() and token != ""


func set_player_name(n: String) -> void:
	player_name = n.strip_edges().left(20)
	_save_profile()


func forget_identity() -> void:
	player_id = ""
	token = ""
	username = ""
	_save_profile()


## Logs out on this browser: forgets the token, account and name.
func log_out() -> void:
	player_name = ""
	forget_identity()


func has_account() -> bool:
	return username != ""


# ---------- Local records (work offline too) ----------

func local_best(seed_value: int) -> int:
	var cfg := _profile()
	return int(cfg.get_value("best", str(seed_value), -1))


func record_local_best(seed_value: int, days: int) -> void:
	var cfg := _profile()
	if days > int(cfg.get_value("best", str(seed_value), -1)):
		cfg.set_value("best", str(seed_value), days)
	if days > int(cfg.get_value("best", "all_time", -1)):
		cfg.set_value("best", "all_time", days)
	cfg.save(PROFILE_PATH)


# ---------- Server calls. Every callback receives (ok: bool, data: Variant). ----------

## Callback receives (ok: bool).
func ensure_registered(callback: Callable) -> void:
	if not is_online():
		callback.call(false)
		return
	if token != "":
		callback.call(true)
		return
	# (one sign-up at a time: callers meanwhile wait for it, and so share one account)
	_registering.append(callback)
	if _registering.size() > 1:
		return
	_request(HTTPClient.METHOD_POST, "/api/players", {"name": player_name}, _on_registered.bind(func(ok: bool) -> void:
		var waiting := _registering.duplicate()
		_registering.clear()
		for cb in waiting:
			if cb.is_valid():
				cb.call(ok)))


var _registering: Array = []   # callbacks waiting for the sign-up under way
var _dev_tried_account := false   # local development: an account tried once (MP8)


func start_run(seed_value: int, callback: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/runs", {"seed": seed_value}, callback)


func end_run(run_id: String, days: int, pos: Vector2, epitaph: String, cause: String, callback: Callable) -> void:
	var body := {"days": days, "x": int(pos.x), "y": int(pos.y), "text": epitaph, "cause": cause}
	_request(HTTPClient.METHOD_POST, "/api/runs/%s/end" % run_id.uri_encode(), body, callback)


func fetch_traces(seed_value: int, callback: Callable) -> void:
	_request(HTTPClient.METHOD_GET, "/api/islands/%d/traces" % seed_value, null, callback)


func post_trace(seed_value: int, kind: String, pos: Vector2, text: String, items: Dictionary, callback: Callable) -> void:
	var body := {"kind": kind, "x": int(pos.x), "y": int(pos.y), "text": text, "items": items}
	_request(HTTPClient.METHOD_POST, "/api/islands/%d/traces" % seed_value, body, callback)


func take_stash(trace_id: String, callback: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/traces/%s/take" % trace_id.uri_encode(), {}, callback)


## Callback receives (ok, data). On success the account is remembered.
func create_account(new_username: String, password: String, callback: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/account", {"username": new_username, "password": password},
		_on_account_created.bind(callback))


func _on_account_created(ok: bool, data: Variant, callback: Callable) -> void:
	if ok:
		username = str(data.get("username", ""))
		_save_profile()
	callback.call(ok, data)


## Logs in to an existing account from this browser. Callback receives (ok, data).
func log_in(login_name: String, password: String, callback: Callable) -> void:
	_request(HTTPClient.METHOD_POST, "/api/login", {"username": login_name, "password": password},
		_on_logged_in.bind(callback))


func _on_logged_in(ok: bool, data: Variant, callback: Callable) -> void:
	if ok and data.has("token"):
		player_id = str(data["id"])
		token = str(data["token"])
		player_name = str(data.get("name", player_name))
		username = str(data.get("username", ""))
		_save_profile()
	callback.call(ok, data)


## Checks which account (if any) this browser's player has. Callback receives (ok, data).
func fetch_account(callback: Callable) -> void:
	_request(HTTPClient.METHOD_GET, "/api/account", null, _on_account_fetched.bind(callback))


func _on_account_fetched(ok: bool, data: Variant, callback: Callable) -> void:
	if ok:
		var name_value: Variant = data.get("username", null)
		username = str(name_value) if name_value != null else ""
		_save_profile()
	callback.call(ok, data)


## The save stored on the server: data = {"saved_at": float, "save": Dictionary or null}.
func fetch_save(callback: Callable) -> void:
	_request(HTTPClient.METHOD_GET, "/api/save", null, callback)


func upload_save(saved_at: float, save: Dictionary, callback: Callable) -> void:
	_request(HTTPClient.METHOD_PUT, "/api/save", {"saved_at": saved_at, "save": save}, callback)


func fetch_leaderboard(seed_value: int, callback: Callable) -> void:
	_request(HTTPClient.METHOD_GET, "/api/islands/%d/leaderboard" % seed_value, null, callback)


# ---------- Multiplayer (MP1) ----------

## A short-lived signed ticket to join `room` (a six-letter code, or "*" to make a
## room). The server checks this browser's token and puts the account's own id and
## name in the ticket, so the room never trusts an identity the client claims.
## Callback receives (ok, data) with data.ticket.
func mp_ticket(room: String, callback: Callable) -> void:
	if mp_dev and token == "" and not _dev_tried_account:
		# (local development: an account if the local server has a database, as a real
		# player has; MP8's worlds list their members by account. Otherwise a dev id.)
		_dev_tried_account = true
		ensure_registered(func(_ok: bool) -> void: mp_ticket(room, callback))
		return
	if mp_dev:
		var pid := player_id if player_id != "" else _dev_pid()
		var body := {"name": player_name if player_name != "" else "Tester", "room": room, "pid": pid}
		if dev_kit_fn.is_valid():
			body["kit"] = dev_kit_fn.call()
		if dev_pack_fn.is_valid():
			body["pack"] = dev_pack_fn.call()
		_request(HTTPClient.METHOD_POST, "/api/mp/dev-ticket", body, callback)
		return
	if token == "":
		ensure_registered(func(ok: bool) -> void:
			if ok:
				_request(HTTPClient.METHOD_POST, "/api/mp/ticket", {"room": room}, callback)
			elif callback.is_valid():
				callback.call(false, {"error": "not_registered"}))
		return
	_request(HTTPClient.METHOD_POST, "/api/mp/ticket", {"room": room}, callback)


## Local development without an account: a random id kept in this browser's
## profile, so a refresh is the same player and another browser is another.
func _dev_pid() -> String:
	var cfg := _profile()
	var pid := str(cfg.get_value("dev", "mp_pid", ""))
	if pid == "":
		pid = "dev-%08x%08x" % [randi(), randi()]
		cfg.set_value("dev", "mp_pid", pid)
		cfg.save(PROFILE_PATH)
	return pid


## Makes a new room. Callback receives (ok, data) with data.room (the code).
## MP3: `opts` are the lobby's settings: name, public (bool), min (players to
## start), join_in_game (bool), quick (started at once, no lobby).
func mp_create_room(ticket: String, callback: Callable, opts: Dictionary = {}) -> void:
	var body := opts.duplicate()
	body["ticket"] = ticket
	_request(HTTPClient.METHOD_POST, "/api/mp/rooms", body, callback)


## MP3: a page of public lobbies (data.lobbies, data.next for the following page).
func mp_lobbies(after: String, callback: Callable) -> void:
	_request(HTTPClient.METHOD_GET, "/api/mp/lobbies" + (("?after=" + after.uri_encode()) if after != "" else ""), null, callback)


# ---------- MP8: persistent worlds ----------
# A world belongs to an account (yours, once you're registered); the server keeps
# it. Callbacks receive (ok, data).

## Your worlds and those you've played in: data.worlds [{id, name, owner_name, mine, saved_at, version, room}].
func mp_worlds(callback: Callable) -> void:
	_as_account(func() -> void: _request(HTTPClient.METHOD_GET, "/api/mp/worlds", null, callback), callback)


## A new world (on this island, its seed): data.world {id, name, seed}.
func mp_new_world(world_name: String, callback: Callable) -> void:
	_as_account(func() -> void: _request(HTTPClient.METHOD_POST, "/api/mp/worlds", {"name": world_name}, callback), callback)


## Opens your world: a room for it (or the one it's live in): data.room, data.invite, data.live.
func mp_open_world(id: String, opts: Dictionary, callback: Callable) -> void:
	_as_account(func() -> void: _request(HTTPClient.METHOD_POST, "/api/mp/worlds/%s/open" % id.uri_encode(), opts, callback), callback)


func _as_account(then: Callable, callback: Callable) -> void:
	if token != "":
		then.call()
		return
	ensure_registered(func(ok: bool) -> void:
		if ok:
			then.call()
		elif callback.is_valid():
			callback.call(false, {"error": "not_registered"}))


# ---------- Internals ----------

func _on_registered(ok: bool, data: Variant, callback: Callable) -> void:
	if ok and typeof(data) == TYPE_DICTIONARY and data.has("token"):
		player_id = str(data["id"])
		token = str(data["token"])
		_save_profile()
		callback.call(true)
	else:
		callback.call(false)


func _request(method: HTTPClient.Method, path: String, body: Variant, callback: Callable) -> void:
	if not is_online():
		if callback.is_valid():
			callback.call_deferred(false, {"error": "offline"})
		return
	var http := HTTPRequest.new()
	http.timeout = 20.0
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if token != "":
		headers.append("Authorization: Bearer " + token)
	var payload := "" if body == null else JSON.stringify(body)
	http.request_completed.connect(_on_completed.bind(http, callback))
	var err := http.request(base_url + path, headers, method, payload)
	if err != OK:
		http.queue_free()
		if callback.is_valid():
			callback.call_deferred(false, {"error": "request_failed"})


func _on_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray,
		http: HTTPRequest, callback: Callable) -> void:
	http.queue_free()
	var data: Variant = null
	var text := body.get_string_from_utf8()
	if text != "":
		data = JSON.parse_string(text)
	var ok := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
	if typeof(data) != TYPE_DICTIONARY:
		data = {}
	if not ok and not data.has("error"):
		data["error"] = "network" if result != HTTPRequest.RESULT_SUCCESS else "http_%d" % code
	data["status"] = code
	if code == 401 and str(data.get("error", "")) == "unauthorized":
		forget_identity()  # the server no longer knows this browser's token
	if callback.is_valid():
		callback.call(ok, data)


func _profile() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(PROFILE_PATH)
	return cfg


func _load_profile() -> void:
	var cfg := _profile()
	player_name = str(cfg.get_value("player", "name", ""))
	player_id = str(cfg.get_value("player", "id", ""))
	token = str(cfg.get_value("player", "token", ""))
	username = str(cfg.get_value("player", "username", ""))


func _save_profile() -> void:
	var cfg := _profile()
	cfg.set_value("player", "name", player_name)
	cfg.set_value("player", "id", player_id)
	cfg.set_value("player", "token", token)
	cfg.set_value("player", "username", username)
	cfg.save(PROFILE_PATH)
