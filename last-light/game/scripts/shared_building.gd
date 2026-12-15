## MP6 (MULTIPLAYER_MP6_SHARED_BUILDING_AND_SETTLEMENTS.md): the shared
## settlement, kept and decided by the room.
##
## Every building in a room has the room's id. Building, taking down, improving,
## helping with the work and patching up are asked of the room ("bb"); it checks
## them (who may, what it costs against what it counts in your pack, the tiles,
## how far away you are) and tells everyone what changed ("bd"), which every
## game, the host's included, then shows. You pay only once the room says yes
## ("br"). Joining (or back after a refresh), you get the whole settlement as the
## room has it ("bs").
##
## The host's game: sends its settlement when the room has none (bwq -> bw),
## confirms what only its world knows before something goes up or comes down
## (bc -> bv: the slope, a room's door, the water's edge, the purge, what was
## inside), and reports the health its buildings lose to enemies (bdm). It
## applies every decision to its own world, so its save keeps the settlement.
##
## A room from before MP6 never sends "bs": then nothing here is used and the
## MP2 way (shared_world.gd) carries on.
extends Node

const Structure = preload("res://scripts/structure.gd")
const CHUNK := 12000
const DAMAGE_EVERY := 0.5      # seconds between the host's health checks
const ANSWER_WAIT := 180.0     # a request the room never answered: given up (it always answers, the host's checks within 20 s; a slow page can take a while to hear it)

var net: Node
var main: Node
var log_lines := false

var supported := false         # the room keeps the settlement (it sent "bs")
var last_rows := -1            # MP8: buildings in the last snapshot applied (what this game says it loaded)
var src := ""                  # whose save the room's settlement came from
var version := 0
var builders := 0              # the host's setting: 0 everyone builds, 1 the host only
var ids := {}                  # room id -> anchor cell
var owners := {}               # room id -> owner's player id
var _hp_told := {}             # host: room id -> health last reported (or told)
var _parts := {}
var _req := 0
var pending := {}              # r -> {msg, what, at}
var _damage_t := 0.0
var _retry_after_kit := {}     # a request refused for want of resources: tried again once the room has read your new save

var stats := {"requests": 0, "done": 0, "refused": 0, "deltas": 0, "snapshots": 0, "host_checks": 0,
	"damage_reports": 0, "last_answer_ms": 0.0}


func attach(client: Node, game: Node) -> void:
	net = client
	main = game
	net.message_received.connect(_on_message)
	net.joined.connect(_on_joined)
	net.closed.connect(_on_closed)
	net.lobby_changed.connect(_on_lobby)


func active() -> bool:
	return supported and net != null and net.is_joined() and net.is_playing()


func _on_joined(_room: String, _you: Dictionary, _members: Array) -> void:
	_parts.clear()   # (a fresh "bs" follows; requests still waiting are sent again once it's here)


func _on_closed(_code: String, _text: String) -> void:
	supported = false
	ids.clear()
	owners.clear()
	pending.clear()


func _on_lobby(lobby: Dictionary) -> void:
	builders = int(lobby.get("bm", builders))


## A request number that only goes up, even after a refresh (the room keeps your
## last one): tenths of a second since 2025, or one more than the last.
func _next_r() -> int:
	var now := int((Time.get_unix_time_from_system() - 1735689600.0) * 10.0)
	_req = maxi(_req + 1, now)
	return _req


func id_at(cell: Vector2i) -> int:
	for id in ids:
		if ids[id] == cell:
			return int(id)
	return 0


func owner_of(cell: Vector2i) -> String:
	return str(owners.get(id_at(cell), ""))


# ---------- Asking the room ----------

func _ask(msg: Dictionary, what: Dictionary) -> bool:
	msg["t"] = "bb"
	msg["r"] = _next_r()
	if not net.send_message(msg):
		main.hud.toast("Not connected to the room.")
		return false
	what["msg"] = msg
	what["at"] = Time.get_ticks_msec() / 1000.0
	pending[msg["r"]] = what
	stats["requests"] += 1
	return true


func request_build(kind: String, cell: Vector2i, facing: int) -> bool:
	var ok := _ask({"o": "b", "k": kind, "c": [cell.x, cell.y], "f": facing}, {"o": "b", "kind": kind, "cell": cell})
	if ok:
		main.hud.toast("Building the %s..." % _name(kind))
	return ok


func request_demolish(b: Node) -> bool:
	var id := id_at(b.cell)
	if id == 0:
		main.hud.toast("The room doesn't know that building yet.")
		return false
	return _ask({"o": "d", "id": id}, {"o": "d", "kind": b.kind, "cell": b.cell})


func request_upgrade(b: Node) -> bool:
	var id := id_at(b.cell)
	return id != 0 and _ask({"o": "u", "id": id}, {"o": "u", "kind": b.kind, "cell": b.cell})


func request_help(b: Node) -> bool:
	var id := id_at(b.cell)
	return id != 0 and _ask({"o": "h", "id": id}, {"o": "h", "kind": b.kind, "cell": b.cell})


func request_repair(b: Node) -> bool:
	var id := id_at(b.cell)
	return id != 0 and _ask({"o": "p", "id": id}, {"o": "p", "kind": b.kind, "cell": b.cell})


# ---------- Messages ----------

func _on_message(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"bs":
			_on_snapshot(m)
		"bd":
			_on_delta(m)
		"br":
			_on_answer(m)
		"bwq":
			_send_settlement()
		"bc":
			_on_host_check(m)
		"kk":
			# The room has read your latest save: what waited for it is tried again.
			for r in _retry_after_kit.keys():
				var p: Dictionary = _retry_after_kit[r]
				_retry_after_kit.erase(r)
				var msg: Dictionary = (p["msg"] as Dictionary).duplicate()
				msg.erase("t")
				msg.erase("r")
				get_tree().create_timer(0.3).timeout.connect(_ask.bind(msg, p))   # (the room takes one request per player in 150 ms)


func _on_snapshot(m: Dictionary) -> void:
	var s := int(m.get("s", 0))
	var of := int(m.get("of", 1))
	if not _parts.has(s):
		_parts[s] = {}
	_parts[s][int(m.get("i", 0))] = str(m.get("d", ""))
	if (_parts[s] as Dictionary).size() < of:
		return
	var text := ""
	for i in of:
		text += str(_parts[s].get(i, ""))
	_parts.clear()
	var snap: Variant = JSON.parse_string(text)
	if typeof(snap) != TYPE_DICTIONARY:
		return
	supported = true
	src = str(snap.get("src", ""))
	version = int(snap.get("v", 0))
	builders = int(snap.get("bm", builders))
	ids.clear()
	owners.clear()
	_hp_told.clear()
	var rows: Array = snap.get("b", [])
	for row in rows:
		if typeof(row) == TYPE_ARRAY and row.size() >= 10:
			ids[int(row[0])] = Vector2i(int(row[2]), int(row[3]))
			owners[int(row[0])] = str(row[9])
			_hp_told[int(row[0])] = int(row[6])
	main.mp_apply_buildings(rows, src)
	last_rows = rows.size()
	stats["snapshots"] += 1
	if log_lines:
		print("NET_BUILD snapshot v%d: %d buildings (from %s)" % [version, rows.size(), src.left(10)])
	# Requests still waiting (sent before a reconnect): again (the room answers each once).
	for r in pending:
		net.send_message(pending[r]["msg"])


func _on_delta(m: Dictionary) -> void:
	version = int(m.get("bv", version))
	stats["deltas"] += 1
	var mine := int(m.get("n", -1)) == int(net.you.get("n", 0))
	match str(m.get("o", "")):
		"a":
			var row: Array = m.get("b", [])
			if row.size() < 10:
				return
			var id := int(row[0])
			ids[id] = Vector2i(int(row[2]), int(row[3]))
			owners[id] = str(row[9])
			_hp_told[id] = int(row[6])
			main.mp_building_added(row, mine)
		"x":
			var id := int(m.get("id", 0))
			if ids.has(id):
				var cell: Vector2i = ids[id]
				ids.erase(id)
				owners.erase(id)
				_hp_told.erase(id)
				main.mp_building_removed(cell, int(m.get("ds", 0)) == 1)
		"w":
			var id := int(m.get("id", 0))
			if ids.has(id):
				main.mp_building_work(ids[id], int(m.get("to", 0)), float(m.get("left", 0.0)))
		"l":
			var id := int(m.get("id", 0))
			if ids.has(id):
				_hp_told[id] = int(m.get("hp", 0))
				main.mp_building_level(ids[id], int(m.get("lv", 1)), float(m.get("hp", 0)))
		"h":
			for pair in m.get("h", []):
				var id := int(pair[0])
				if ids.has(id):
					_hp_told[id] = int(pair[1])
					main.mp_building_hp(ids[id], float(pair[1]))
	if log_lines:
		var row: Array = m.get("b", [])
		var id := int(row[0]) if row.size() > 0 else int(m.get("id", 0))
		var at: Vector2i = ids.get(id, Vector2i(int(row[2]), int(row[3])) if row.size() > 3 else Vector2i(-1, -1))
		print("NET_BUILD delta %s id %d at %d,%d lv %d v%d" % [m.get("o", ""), id, at.x, at.y, int(m.get("lv", 0)), version])


const REASONS := {
	"not_enough": "The room counts too little in your pack for that (it goes by your last save). Saving, then trying again...",
	"taken": "Someone has just built there.", "in_the_way": "Something is in the way there.", "not_land": "You can't build there.",
	"too_far": "You're too far away.", "too_fast": "Not so fast.", "host_away": "The host is away: the settlement can't be built on or taken down now.",
	"host_slow": "The host's game didn't answer in time.", "host_only": "Only the host builds in this settlement (the host's setting).",
	"not_yours": "Only whoever built it, or the host, can take it down.", "gone": "It isn't there any more.",
	"under_way": "The work on it is under way.", "max_level": "It's as fine as it gets.", "no_work": "There's no work under way on it.",
	"not_damaged": "It's in good shape.", "limit_reached": "The settlement has the most of those allowed.",
	"world_loading": "The settlement is still loading.", "busy": "Someone else is changing it right now.", "old_request": "",
}


func _on_answer(m: Dictionary) -> void:
	var r := int(m.get("r", -1))
	if not pending.has(r):
		return
	var p: Dictionary = pending[r]
	pending.erase(r)
	stats["last_answer_ms"] = (Time.get_ticks_msec() / 1000.0 - float(p["at"])) * 1000.0
	if int(m.get("ok", 0)) == 1:
		stats["done"] += 1
		main.mp_building_done(str(p["o"]), str(p["kind"]), p["cell"], m.get("pay", {}), m.get("back", {}))
		if log_lines:
			print("NET_BUILD %s %s ok (%.0f ms)" % [p["o"], p["kind"], float(stats["last_answer_ms"])])
		return
	stats["refused"] += 1
	var w := str(m.get("w", ""))
	if log_lines:
		print("NET_BUILD %s %s refused: %s" % [p["o"], p["kind"], w])
	if w == "not_enough" and not p.has("retried"):
		# The room's count of your pack is from your last save (and what it saw
		# since): save now; once it has read it, this is asked again, once.
		p["retried"] = true
		_retry_after_kit[r] = p
		main.mp_save_for_room()
	if p["o"] == "h" and w in ["too_fast", "no_work"]:
		return
	var text: String = REASONS.get(w, w)
	if text != "":
		main.hud.toast(text)


func _process(delta: float) -> void:
	if not active():
		return
	var now := Time.get_ticks_msec() / 1000.0
	for r in pending.keys():
		if now - float(pending[r]["at"]) > ANSWER_WAIT:
			pending.erase(r)
	if net.is_host():
		_damage_t -= delta
		if _damage_t <= 0.0:
			_damage_t = DAMAGE_EVERY
			_report_damage()


# ---------- The host's game ----------

## The room has no settlement yet: yours (in chunks).
func _send_settlement() -> void:
	if not net.is_host():
		return
	var text := JSON.stringify({"b": main.mp_building_rows()})
	var of := maxi(1, ceili(float(text.length()) / CHUNK))
	for i in of:
		net.send_message({"t": "bw", "s": 1, "i": i, "of": of, "d": text.substr(i * CHUNK, CHUNK)})
	if log_lines:
		print("NET_BUILD sent the settlement: %d bytes" % text.length())


## The room asks: may this go up (o "b"), or come down (o "d")? Your world decides
## what only it knows; taking down, it says what was inside.
func _on_host_check(m: Dictionary) -> void:
	if not net.is_host():
		return
	stats["host_checks"] += 1
	var c: Array = m.get("c", [])
	var cell := Vector2i(int(c[0]), int(c[1])) if c.size() == 2 else Vector2i(-1, -1)
	var res: Array
	if str(m.get("o", "")) == "b":
		var why: String = main.mp_check_build(str(m.get("k", "")), cell, int(m.get("f", 0)))
		res = [why == "", why, {}]
	else:
		res = main.mp_check_demolish(cell)
	var out := {"t": "bv", "id": int(m.get("q", 0)), "ok": 1 if res[0] else 0}
	if str(res[1]) != "":
		out["w"] = str(res[1])
	if not (res[2] as Dictionary).is_empty():
		var it := {}
		for k in res[2]:
			if int(res[2][k]) > 0:
				it[k] = int(res[2][k])
		out["it"] = it
	net.send_message(out)


## Health your buildings lost in your game (raids, wolves): told to the room,
## which tells everyone. Only losses: patching up is asked of the room ("p").
func _report_damage() -> void:
	var rows := []
	for id in ids:
		var b: Node = main.buildings.get(ids[id])
		var hp := 0 if b == null else int(round(b.hp))
		if hp < int(_hp_told.get(id, hp)):
			rows.append([int(id), hp])
			_hp_told[id] = hp
		if rows.size() >= 60:
			break
	if rows.is_empty():
		return
	net.send_message({"t": "bdm", "h": rows})
	stats["damage_reports"] += 1


## A fresh ticket for this room: the room reads your pack again from your
## latest save (and starts its count from it, if that save is newer).
var waiting_upload := false
func refresh_ticket() -> void:
	if net == null or not net.is_joined():
		return
	net.ticket_source.call(net.room, func(ok: bool, data: Dictionary) -> void:
		if ok and data.has("ticket") and net != null and net.is_joined():
			net.send_message({"t": "kt", "ticket": str(data["ticket"])}))


static func _name(kind: String) -> String:
	return str(Structure.info(kind)["name"]).to_lower()
