## MP2: one shared settlement per room: the host's (the player who made the room).
##
## The host's game is in charge of it. Once a second it checks whether its
## buildings changed (built, taken down, damaged, improved) and, if so, sends
## them all to the room (in chunks of the save's own "structures", "facings" and
## "upgrades"); the room passes them on and keeps the latest for anyone who joins
## later. A guest's game shows that settlement in place of the guest's own
## (main.gd mp_show_world), which is set aside and is what the guest's game keeps
## saving; it comes back when the guest leaves the room.
##
## Building as a guest: the guest's game checks resources and unlocks and pays;
## the request goes to the host's game, which checks the tile in its world and
## puts it up (or says why not, and the guest gets the cost back). Taking down:
## the host's game does it, the guest gets the refund. Everyone then sees the
## change with the host's next snapshot. While the host is away, guests keep the
## last settlement they saw and can't change it.
extends Node

const Structure = preload("res://scripts/structure.gd")
const CHUNK := 12000          # characters of the snapshot per message (the room takes up to 16 KB)
const CHECK_EVERY := 1.0      # seconds between the host's checks for changes
const ANSWER_WAIT := 15.0     # seconds a guest waits for the host to answer

var net: Node
var main: Node
var log_lines := false

## For tests and the debug panel.
var stats := {"snapshots_sent": 0, "chunks_sent": 0, "snapshots_applied": 0, "requests_sent": 0,
	"requests_answered": 0, "requests_refused": 0, "requests_handled": 0, "last_size": 0}

var _check_t := 0.0
var _last_sent := ""          # the host's last snapshot (as sent)
var _seq := 0
var _parts := {}              # guest: snapshot seq -> {of, chunks: {i: text}}
var _applied_seq := -1
var _req := 0
var _pending := {}            # guest: request id -> {kind, cost or refund, what, at}


func attach(client: Node, game: Node) -> void:
	net = client
	main = game
	net.joined.connect(_on_joined)
	net.world_chunk.connect(_on_chunk)
	net.build_request.connect(_on_request)
	net.build_answer.connect(_on_answer)
	net.closed.connect(_on_closed)
	net.lobby_changed.connect(_on_lobby)
	net.message_received.connect(_on_chest_message)   # MP4: guests' chest moves


func is_host() -> bool:
	return net != null and net.is_joined() and net.is_host()


func is_guest() -> bool:
	return net != null and net.is_joined() and not net.is_host()


func _on_joined(_room: String, _you: Dictionary, _members: Array) -> void:
	if net.is_host():
		_last_sent = ""   # (send it again: the room, or a newcomer, may not have it)
		_check_t = 0.0


var _host_id := ""
var _was_playing := false

## MP3: the host can change (handed over, or the old one left): the shared world
## becomes the new host's. If that's you and you were in someone else's, your own
## settlement comes back and is sent; if it's someone else, theirs arrives.
func _on_lobby(lobby: Dictionary) -> void:
	var hid := str(lobby.get("host", {}).get("id", ""))
	var playing := str(lobby.get("phase", "")) == "playing"
	if hid != _host_id and _host_id != "":
		_applied_seq = -1
		_parts.clear()
		# MP4: the settlement carries on. A guest who becomes host takes charge of
		# the world it's in (its own stays set aside, and is what it saves).
		if log_lines:
			print("NET_WORLD host changed to %s (me: %s)" % [hid.left(10), net.is_host()])
	if (hid != _host_id or (playing and not _was_playing)) and net.is_host():
		_last_sent = ""   # (send yours now)
		_check_t = 0.0
	_host_id = hid
	_was_playing = playing


func _on_closed(_code: String, _text: String) -> void:
	# The room is gone for good: your own settlement back.
	if main.mp_is_visiting():
		main.mp_restore_own_world()
	_parts.clear()


func _process(delta: float) -> void:
	if net == null or not net.is_playing():
		return
	if net.is_host():
		_check_t -= delta
		if _check_t <= 0.0:
			_check_t = CHECK_EVERY
			_send_if_changed()
	# A guest's requests the host never answered (it went away): money back.
	var now := Time.get_ticks_msec() / 1000.0
	for r in _pending.keys():
		if now - float(_pending[r]["at"]) > ANSWER_WAIT:
			_refuse(r, "The host didn't answer.")
	for r in _chest_pending.keys():
		if now - float(_chest_pending[r]["at"]) > ANSWER_WAIT:
			var p: Dictionary = _chest_pending[r]
			_chest_pending.erase(r)
			_chest_refused(p, "The host didn't answer.")
			main.mp_chest_done()


# ---------- The host ----------

## MP8: in a world, the host's game shares what's in the world's buildings only
## once it shows them (visiting) and has what the room kept of them (items_ready):
## never its own settlement's chests over the world's.
var items_ready := true


func _send_if_changed() -> void:
	if main.mp_world_bound() and (not main.mp_is_visiting() or not items_ready):
		return
	var text := JSON.stringify(main.mp_world_snapshot())
	if text == _last_sent:
		return
	_seq += 1
	var of := maxi(1, ceili(float(text.length()) / CHUNK))
	for i in of:
		if not net.send_message({"t": "wd", "s": _seq, "i": i, "of": of, "d": text.substr(i * CHUNK, CHUNK)}):
			return   # (try again at the next check)
		stats["chunks_sent"] += 1
	_last_sent = text
	stats["snapshots_sent"] += 1
	stats["last_size"] = text.length()
	if log_lines:
		print("NET_WORLD sent s=%d bytes=%d chunks=%d" % [_seq, text.length(), of])


func _on_request(m: Dictionary) -> void:
	if not net.is_host():
		return
	if main.mp6():
		# MP6: the room keeps the settlement; an older game's request is refused.
		net.send_message({"t": "ba", "to": int(m.get("n", 0)), "r": int(m.get("r", 0)), "ok": 0, "w": "update_game"})
		return
	var c: Array = m.get("c", [])
	if c.size() != 2:
		return
	var why: String = main.mp_guest_build(str(m.get("o", "")), str(m.get("k", "")), Vector2i(int(c[0]), int(c[1])), int(m.get("f", 0)))
	stats["requests_handled"] += 1
	net.send_message({"t": "ba", "to": int(m.get("n", 0)), "r": int(m.get("r", 0)), "ok": 1 if why == "" else 0, "w": why})
	_check_t = 0.0   # (everyone sees it at once)
	if log_lines:
		print("NET_BUILD host %s %s at %s from seat %d: %s" % [m.get("o", ""), m.get("k", ""), c, int(m.get("n", 0)), "done" if why == "" else why])


# ---------- A guest ----------

func _on_chunk(m: Dictionary) -> void:
	if net.is_host() and not main.mp_world_bound():
		return
	var s := int(m.get("s", 0))
	var of := int(m.get("of", 1))
	var i := int(m.get("i", 0))
	if s < _applied_seq and not m.has("cached"):
		return
	if not _parts.has(s):
		_parts[s] = {"of": of, "chunks": {}}
	_parts[s]["chunks"][i] = str(m.get("d", ""))
	if (_parts[s]["chunks"] as Dictionary).size() < of:
		return
	var text := ""
	for k in of:
		text += str(_parts[s]["chunks"].get(k, ""))
	for old in _parts.keys():
		if int(old) <= s:
			_parts.erase(old)
	var snap: Variant = JSON.parse_string(text)
	if typeof(snap) != TYPE_DICTIONARY:
		return
	_applied_seq = s
	items_ready = true
	main.mp_show_world(snap)
	stats["snapshots_applied"] += 1
	stats["last_size"] = text.length()
	if log_lines:
		print("NET_WORLD applied s=%d bytes=%d buildings=%d" % [s, text.length(), (snap.get("structures", []) as Array).size()])


## A guest builds: pays now; the host's game decides. Returns true (sent).
func request_build(kind: String, cell: Vector2i, facing: int, cost: Dictionary) -> bool:
	_req += 1
	if not net.send_message({"t": "bq", "o": "b", "k": kind, "c": [cell.x, cell.y], "f": facing, "r": _req}):
		main.hud.toast("Not connected to the room.")
		return false
	main.player.pay(cost)
	_pending[_req] = {"o": "b", "items": cost, "what": _name_of(kind), "at": Time.get_ticks_msec() / 1000.0}
	stats["requests_sent"] += 1
	main.hud.toast("Building the %s in the host's settlement..." % _name_of(kind))
	return true


## A guest takes something down: the host's game does it; `back` is the refund
## (and anything that was inside), given once the host says it's done.
func request_demolish(cell: Vector2i, back: Dictionary, what: String) -> void:
	_req += 1
	if not net.send_message({"t": "bq", "o": "d", "k": "", "c": [cell.x, cell.y], "f": 0, "r": _req}):
		main.hud.toast("Not connected to the room.")
		return
	_pending[_req] = {"o": "d", "items": back, "what": what, "at": Time.get_ticks_msec() / 1000.0}
	stats["requests_sent"] += 1


func _on_answer(m: Dictionary) -> void:
	var r := int(m.get("r", -1))
	if not _pending.has(r):
		return
	if int(m.get("ok", 0)) == 1:
		var p: Dictionary = _pending[r]
		_pending.erase(r)
		stats["requests_answered"] += 1
		if p["o"] == "d":
			for item in p["items"]:
				main.player.add_item(item, int(p["items"][item]))
			main.hud.toast("You take down the %s." % p["what"])
		if log_lines:
			print("NET_BUILD guest %s %s: done" % [p["o"], p["what"]])
	else:
		var w := str(m.get("w", ""))
		_refuse(r, "The host is away: the settlement can't be changed now." if w == "host_away" else (w if w != "" else "The host's game said no."))


func _refuse(r: int, why: String) -> void:
	var p: Dictionary = _pending[r]
	_pending.erase(r)
	stats["requests_refused"] += 1
	if p["o"] == "b":
		for item in p["items"]:
			main.player.add_item(item, int(p["items"][item]))   # the cost back
	main.hud.toast(why)
	if log_lines:
		print("NET_BUILD guest %s %s: refused (%s)" % [p["o"], p["what"], why])


## MP5+: a guest asks the host's game to start the purge at its vault.
func request_purge(b: Node) -> void:
	_chest_req += 1
	if not net.send_message({"t": "cq", "o": "purge", "c": [b.cell.x, b.cell.y], "k": "gold", "a": 1, "r": _chest_req}):
		main.hud.toast("Not connected to the room.")
		return
	_chest_pending[_chest_req] = {"o": "purge", "item": "gold", "a": 0, "at": Time.get_ticks_msec() / 1000.0, "b": b}


# ---------- MP4: guests' chests ----------

var _chest_req := 0
var _chest_pending := {}   # request id -> {o, item, a, at}


## A guest moves `n` of `item` into (`into`) or out of the host's chest `b`. What
## goes in leaves your pack now (and comes back if the host's game says no);
## what comes out arrives when it says how many.
func request_chest(b: Node, into: bool, item: String, n: int) -> void:
	n = mini(n, main.player.count(item)) if into else n
	if n <= 0:
		return
	_chest_req += 1
	if not net.send_message({"t": "cq", "o": "put" if into else "take", "c": [b.cell.x, b.cell.y], "k": item, "a": n, "r": _chest_req}):
		main.hud.toast("Not connected to the room.")
		return
	if into:
		main.player.add_item(item, -n)
		b.items[item] = int(b.items.get(item, 0)) + n   # (shown at once; the host's next snapshot confirms it)
	_chest_pending[_chest_req] = {"o": "put" if into else "take", "item": item, "a": n, "at": Time.get_ticks_msec() / 1000.0, "b": b}
	main.mp_chest_done()


func _on_chest_message(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"cq":
			if not net.is_host():
				return
			var c: Array = m.get("c", [])
			var res: Array = main.mp_guest_chest(str(m.get("o", "")), Vector2i(int(c[0]), int(c[1])) if c.size() == 2 else Vector2i(-1, -1),
				str(m.get("k", "")), int(m.get("a", 0)))
			net.send_message({"t": "ca", "to": int(m.get("n", 0)), "r": int(m.get("r", 0)), "ok": 1 if res[0] else 0, "a": int(res[1]), "w": str(res[2])})
			_check_t = 0.0   # (everyone sees the chest at once)
		"ca":
			var r := int(m.get("r", -1))
			if not _chest_pending.has(r):
				return
			var p: Dictionary = _chest_pending[r]
			_chest_pending.erase(r)
			if int(m.get("ok", 0)) == 1:
				if p["o"] == "take":
					var got := int(m.get("a", 0))
					main.player.add_item(p["item"], got)
					var b = p["b"]
					if is_instance_valid(b):
						b.items[p["item"]] = int(b.items.get(p["item"], 0)) - got
						if int(b.items[p["item"]]) <= 0:
							b.items.erase(p["item"])
			else:
				_chest_refused(p, str(m.get("w", "")))
			main.mp_chest_done()


func _chest_refused(p: Dictionary, w: String) -> void:
	if p["o"] == "purge":
		main.hud.toast("The host is away: the purge can't be started now." if w == "host_away" else (w if w != "" else "The host's game said no."))
		return
	if p["o"] == "put":
		main.player.add_item(p["item"], int(p["a"]))   # back to your pack
		var b = p["b"]
		if is_instance_valid(b):
			b.items[p["item"]] = int(b.items.get(p["item"], 0)) - int(p["a"])
			if int(b.items[p["item"]]) <= 0:
				b.items.erase(p["item"])
	main.hud.toast("The host is away: their chests can't be opened now." if w == "host_away" else (w if w != "" else "The host's game said no."))


static func _name_of(kind: String) -> String:
	return str(Structure.info(kind)["name"]).to_lower()
