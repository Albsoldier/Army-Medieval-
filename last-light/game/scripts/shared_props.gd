## MP4: the shared world's trees, rocks, bushes and places, in a multiplayer
## session (MULTIPLAYER_MP4_SHARED_WORLD_INTERACTION.md).
##
## The room decides. A strike, a search or a find is a request; only the room's
## answer gives anything, and every change it makes reaches everyone ("pc", "lx",
## "dx"). The room knows what grew where from the game's own world generation
## and keeps every change since; the host's game sends its world's changes once
## (when the room asks, "wq"), then any ground it clears for buildings ("pk")
## and its day and season ("dy"). A guest's own felled trees and searched places
## are set aside while visiting (main.gd) and come back when they leave.
##
## An older room (before MP4) doesn't answer any of this: after a few seconds of
## silence, gathering stays in each player's own world, as in MP3.
extends Node

const CHUNK := 12000
const ANSWER_WAIT := 4.0       # seconds before a request is sent again
const SUPPORT_WAIT := 5.0      # seconds of silence from the room before it's taken as an older one
const CHECK_EVERY := 1.0
const SEASONS := ["spring", "summer", "autumn", "winter"]
const WHY := {
	"nothing_there": "Someone got there first: there's nothing left to take.",
	"too_far": "Too far away to reach.",
	"too_fast": "",
	"winter": "The bush is bare. Nothing grows in winter.",
	"world_loading": "The shared world is still on its way. Try again in a moment.",
	"no_position": "The room doesn't know where you are yet. Move a step and try again.",
	"already_taken": "Someone in your party already took what was here.",
	"not_started": "The session hasn't started.",
	"bad_cell": "There's nothing there.",
	"no_such_place": "There's nothing to search here.",
	"nothing_to_take": "There's nothing to take here.",
}

var net: Node
var main: Node
var log_lines := false

## For tests and the debug panel.
var stats := {"strikes_sent": 0, "strikes_ok": 0, "strikes_refused": 0, "changes_applied": 0, "snapshots_applied": 0,
	"searches_ok": 0, "searches_refused": 0, "finds_sent": 0, "finds_heard": 0, "baseline_sent": 0, "cleared_sent": 0,
	"resent": 0, "last_snapshot_bytes": 0, "last_answer_ms": 0.0}

var supported := false        # the room answers MP4 (heard pn, ps, wq or pa)
var unsupported := false      # an older room: gathering stays local
var world_ready := false            # the shared world has arrived (or, the host, the room has yours)
var found := {}               # place id -> who found it first in the room (name)

var _playing_since := -1.0
var _pending: Dictionary = {} # the one request awaiting its answer: {msg, kind, at, sent_ms}
var _last_r := 0
var _parts := {}
var _check_t := 0.0
var _cleared_sent := {}       # host: cells already told as cleared
var _day_sent := -1
var _season_sent := ""


func attach(client: Node, game: Node) -> void:
	net = client
	main = game
	net.message_received.connect(_on_message)
	net.joined.connect(_on_joined)
	net.error_received.connect(_on_error)
	net.closed.connect(_on_closed)


## Whether strikes, searches and finds go through the room now.
func active() -> bool:
	return net != null and net.is_playing() and not unsupported


func _on_joined(_room: String, _you: Dictionary, _members: Array) -> void:
	world_ready = false
	_parts.clear()
	_day_sent = -1
	if not _pending.is_empty():
		_send_pending_again()


func _on_closed(_code: String, _text: String) -> void:
	if not _pending.is_empty():
		_pending = {}
	world_ready = false
	found.clear()
	main.mp_restore_own_props()
	main.mp_restore_own_time()


func _on_error(code: String, _text: String) -> void:
	if code == "unknown_type" and not supported:
		unsupported = true   # an older room
		if log_lines:
			print("NET_PROPS room has no shared world: gathering stays local")


func _process(delta: float) -> void:
	if net == null or not net.is_playing():
		_playing_since = -1.0
		return
	var now := Time.get_ticks_msec() / 1000.0
	if _playing_since < 0.0:
		_playing_since = now
	if not supported and not unsupported and now - _playing_since > SUPPORT_WAIT:
		unsupported = true
		if log_lines:
			print("NET_PROPS no answer from the room: gathering stays local")
	for id in _finds.keys():
		if now >= float(_finds[id][0]):
			if int(_finds[id][1]) >= FIND_TRIES:
				_finds.erase(id)
				continue
			net.send_message({"t": "dc", "p": id})
			_finds[id] = [now + 1.5, int(_finds[id][1]) + 1]
			stats["finds_sent"] += 1
	if not _pending.is_empty() and now - float(_pending["at"]) > ANSWER_WAIT:
		_send_pending_again()
	if net.is_host() and world_ready and (time_heard or not main.mp_world_bound()):   # (MP8: a world's time first)
		_check_t -= delta
		if _check_t <= 0.0:
			_check_t = CHECK_EVERY
			_host_tell_changes()


## MP8: the world's time has come from the room (a world's host follows it, then tells it on).
var time_heard := false
## MP8: how many changed cells the last snapshot had (what this game says it loaded: wk).
var last_snapshot_rows := -1


# ---------- Requests ----------

## A strike on the prop at `cell`. Returns false if one is still awaiting its answer.
func request_strike(cell: Vector2i, kind: String) -> bool:
	if not _pending.is_empty():
		return false
	if not world_ready:
		main.hud.toast(WHY["world_loading"])
		return false
	var held := 1 if main.player.holding("axe") else (2 if main.player.holding("pickaxe") else 0)
	_send_request({"t": "ga", "c": [cell.x, cell.y], "h": held}, {"what": "strike", "cell": cell, "kind": kind})
	stats["strikes_sent"] += 1
	return true


## Taking what a place holds.
func request_search(place_id: String) -> bool:
	if not _pending.is_empty():
		return false
	if not world_ready:
		main.hud.toast(WHY["world_loading"])
		return false
	_send_request({"t": "lt", "p": place_id}, {"what": "search", "place": place_id})
	return true


## Your saved tools and skills, read again by the room (after the game saved to
## the cloud: a new axe, a new rank). At most once every 20 seconds.
func refresh_kit() -> void:
	if not active() or unsupported:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _kit_at < 20.0:
		return
	_kit_at = now
	net.ticket_source.call(net.room, func(ok: bool, data: Dictionary) -> void:
		if ok and data.has("ticket") and net != null and net.is_joined():
			net.send_message({"t": "kt", "ticket": str(data["ticket"])}))


var _kit_at := -100.0
var _told_no_tool := false
const CLOCK_EVERY := 15.0
var _clock_sent := 0.0
var _clock_sent_at := -1.0
var _clock_t := 0.0


## A place you found: news for the others. The room checks you're near it, so
## it's sent a moment later (the room hears where you are first) and again until
## the room confirms it (after a jump, your new position can take a moment).
func report_find(place_id: String) -> void:
	if active() and supported and not found.has(place_id):
		found[place_id] = str(net.you.get("name", ""))
		_finds[place_id] = [Time.get_ticks_msec() / 1000.0 + FIND_DELAY, 0]


const FIND_DELAY := 0.8
const FIND_TRIES := 6
var _finds: Dictionary = {}   # place id -> [when to send, tries]


func _send_request(msg: Dictionary, info: Dictionary) -> void:
	# Numbered upwards, and above anything sent before a page refresh (the room
	# answers a number it has already seen with the same answer, once).
	_last_r = maxi(_last_r + 1, int(Time.get_unix_time_from_system() * 1000.0))
	msg["r"] = _last_r
	info["msg"] = msg
	info["at"] = Time.get_ticks_msec() / 1000.0
	info["sent_ms"] = Time.get_ticks_usec() / 1000.0
	_pending = info
	net.send_message(msg)


func _send_pending_again() -> void:
	_pending["at"] = Time.get_ticks_msec() / 1000.0
	stats["resent"] += 1
	net.send_message(_pending["msg"])
	if log_lines:
		print("NET_PROPS request %d sent again" % int(_pending["msg"]["r"]))


# ---------- From the room ----------

func _on_message(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"pn":
			supported = true
			world_ready = false
		"wq":
			supported = true
			if net.is_host():
				_send_baseline()
		"pa":
			supported = true
			world_ready = true
			if log_lines:
				print("NET_PROPS room has the host's world: %d changes" % int(m.get("n", 0)))
		"ps":
			supported = true
			_on_snapshot_chunk(m)
		"pc":
			_apply_changes(m.get("c", []))
		"gr":
			_on_strike_answer(m)
		"lr":
			_on_search_answer(m)
		"lx":
			main.mp_place_taken(str(m.get("p", "")), int(m.get("n", 0)))
		"tm":
			time_heard = true
			main.mp_set_world_time(int(m.get("d", 1)), int(m.get("se", 0)), float(m.get("c", 0.0)))
		"kk":
			_told_no_tool = false
			stats["kits"] = int(stats.get("kits", 0)) + 1
			if log_lines:
				print("NET_PROPS kit %s" % [m.get("kit", {})])
		"dx":
			var id := str(m.get("p", ""))
			if _finds.has(id):
				_finds.erase(id)   # (yours, confirmed; or someone found it first)
				found[id] = str(m.get("name", ""))
				return
			if not found.has(id):
				found[id] = str(m.get("name", ""))
				stats["finds_heard"] += 1
				main.mp_place_found_by(id, str(m.get("name", "")))


func _on_snapshot_chunk(m: Dictionary) -> void:
	var s := int(m.get("s", 0))
	if not _parts.has(s):
		_parts[s] = {"of": int(m.get("of", 1)), "chunks": {}}
	_parts[s]["chunks"][int(m.get("i", 0))] = str(m.get("d", ""))
	if (_parts[s]["chunks"] as Dictionary).size() < int(_parts[s]["of"]):
		return
	var text := ""
	for k in int(_parts[s]["of"]):
		text += str(_parts[s]["chunks"].get(k, ""))
	_parts.clear()
	var snap: Variant = JSON.parse_string(text)
	if typeof(snap) != TYPE_DICTIONARY:
		return
	for row in snap.get("dc", []):
		if typeof(row) == TYPE_ARRAY and row.size() >= 3:
			found[str(row[0])] = str(row[2])
	main.mp_apply_shared_props(snap)
	for row in snap.get("p", []):
		if typeof(row) == TYPE_ARRAY and row.size() == 5 and int(row[2]) == World_CLEARED:
			_cleared_sent[Vector2i(int(row[0]), int(row[1]))] = true   # (the room has these)
	world_ready = true
	last_snapshot_rows = (snap.get("p", []) as Array).size()
	stats["snapshots_applied"] += 1
	stats["last_snapshot_bytes"] = text.length()
	if log_lines:
		print("NET_PROPS snapshot applied: %d changes, %d places taken, %d found, %d bytes" % [(snap.get("p", []) as Array).size(), (snap.get("lo", []) as Array).size(), found.size(), text.length()])


func _apply_changes(rows: Variant) -> void:
	if typeof(rows) != TYPE_ARRAY:
		return
	for row in rows:
		if typeof(row) == TYPE_ARRAY and row.size() == 5:
			main.mp_prop_changed(Vector2i(int(row[0]), int(row[1])), int(row[2]), int(row[3]), int(row[4]))
			stats["changes_applied"] += 1
			if log_lines:
				print("NET_PROPS change %d,%d %d %d" % [int(row[0]), int(row[1]), int(row[2]), int(row[3])])


func _on_strike_answer(m: Dictionary) -> void:
	if _pending.is_empty() or _pending.get("what") != "strike" or int(m.get("r", -1)) != int(_pending["msg"]["r"]):
		return
	var p := _pending
	_pending = {}
	stats["last_answer_ms"] = Time.get_ticks_usec() / 1000.0 - float(p["sent_ms"])
	if int(m.get("ok", 0)) == 1:
		stats["strikes_ok"] += 1
		main.mp_strike_done(p["cell"], str(m.get("i", "")), int(m.get("a", 0)))   # (the full yield: the room worked it out)
		if int(m.get("nt", 0)) == 1 and not _told_no_tool:
			_told_no_tool = true
			main.hud.toast("Your tool isn't in your saved game yet, so this counts as by hand. It will once the game saves.")
			refresh_kit()
		if log_lines:
			print("NET_PROPS strike ok %d,%d %s %d (%.0f ms)" % [p["cell"].x, p["cell"].y, m.get("i", ""), int(m.get("a", 0)), float(stats["last_answer_ms"])])
	else:
		stats["strikes_refused"] += 1
		var w := str(m.get("w", ""))
		var text: String = WHY.get(w, "The room said no (%s)." % w)
		if text != "":
			main.hud.toast(text)
		if log_lines:
			print("NET_PROPS strike refused %d,%d %s" % [p["cell"].x, p["cell"].y, w])


func _on_search_answer(m: Dictionary) -> void:
	if _pending.is_empty() or _pending.get("what") != "search" or int(m.get("r", -1)) != int(_pending["msg"]["r"]):
		return
	var p := _pending
	_pending = {}
	if int(m.get("ok", 0)) == 1:
		stats["searches_ok"] += 1
		var items: Dictionary = m.get("it", {}) if typeof(m.get("it", {})) == TYPE_DICTIONARY else {}
		main.mp_search_done(str(p["place"]), items)
	else:
		stats["searches_refused"] += 1
		var w := str(m.get("w", ""))
		main.hud.toast(WHY.get(w, "The room said no (%s)." % w))


# ---------- The host ----------

func _send_baseline() -> void:
	main.mp_restore_own_props()   # (a guest who became host: its own world is the shared one now)
	var snap: Dictionary = main.mp_props_snapshot()
	_cleared_sent.clear()
	for row in snap["p"]:
		if int(row[2]) == World_CLEARED:
			_cleared_sent[Vector2i(int(row[0]), int(row[1]))] = true
	var text := JSON.stringify(snap)
	var of := maxi(1, ceili(float(text.length()) / CHUNK))
	var s := int(Time.get_unix_time_from_system()) % 1000000
	for i in of:
		net.send_message({"t": "pw", "s": s, "i": i, "of": of, "d": text.substr(i * CHUNK, CHUNK)})
	_day_sent = int(snap["d"])
	_season_sent = SEASONS[int(snap["se"])]
	stats["baseline_sent"] += 1
	if log_lines:
		print("NET_PROPS host world sent: %d changes, %d bytes in %d chunks" % [(snap["p"] as Array).size(), text.length(), of])


const World_CLEARED := 7   # world.js CHANGE_TYPES index of "cleared"


## Ground your game cleared since (a building, its road), and your day and season.
func _host_tell_changes() -> void:
	var new_cells := []
	for cell in main.world.prop_changes:
		if str(main.world.prop_changes[cell].get("type", "")) == "cleared" and not _cleared_sent.has(cell):
			new_cells.append([cell.x, cell.y])
			_cleared_sent[cell] = true
	for i in range(0, new_cells.size(), 150):
		net.send_message({"t": "pk", "c": new_cells.slice(i, i + 150)})
		stats["cleared_sent"] += mini(150, new_cells.size() - i)
	var day: int = main.weather_day()   # (the world's day: a guest who took over as host keeps the room's)
	var season: String = main.world.season
	_clock_t -= CHECK_EVERY
	# (a jump in the clock, as sleeping makes: at once, not at the next 15 s)
	var expected: float = fmod(_clock_sent + (Time.get_ticks_msec() / 1000.0 - _clock_sent_at), main.DAY_LENGTH)
	var jumped: bool = _clock_sent_at >= 0.0 and absf(main.clock - expected) > 5.0 and absf(main.clock - expected) < main.DAY_LENGTH - 5.0
	if day != _day_sent or season != _season_sent or _clock_t <= 0.0 or jumped:
		_clock_sent = main.clock
		_clock_sent_at = Time.get_ticks_msec() / 1000.0
		_day_sent = day
		_season_sent = season
		_clock_t = CLOCK_EVERY
		# (with the clock: everyone's time of day, season and weather follow the host's)
		net.send_message({"t": "dy", "d": day, "se": maxi(0, SEASONS.find(season)), "c": snappedf(main.clock, 0.1)})
