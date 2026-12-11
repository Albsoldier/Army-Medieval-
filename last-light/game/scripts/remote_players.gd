## MP2: the other players in your room, and your own movement sent to them.
##
## Sending: a few times a second (SEND_HZ), and only when something changed, your
## survivor's position (metres), facing, movement state (idle, walk, run) and a
## few flags go to the room (net_client.gd send_move). Your own movement is never
## delayed or corrected by this: your game moves you exactly as in single player.
##
## Receiving: each other player is a player.gd character in remote mode (the same
## model, jacket, held tool and idle/walk/run clips as your own survivor), drawn
## a little behind the room's clock (delay_ms: INTERP_DELAY_MS to start with,
## then following how late and how unevenly updates arrive, from MIN_DELAY_MS
## to MAX_DELAY_MS), between the two updates around that moment (snapshot
## interpolation). If updates are late it carries on briefly in
## the same direction (at most EXTRAPOLATE_MS), then waits. A jump (the sender's
## teleport flag, or more than SNAP_DIST between updates) is not walked: the
## character appears at the new place.
##
## Players appear when their first position arrives (the welcome's snapshot, or
## their first update) and disappear when they leave or lose their connection.
## Seat numbers (n) come from the room, never from another player's message.
extends Node3D

const Player = preload("res://scripts/player.gd")
const Boat = preload("res://scripts/boat.gd")
const Horse = preload("res://scripts/horse.gd")
const Appearance = preload("res://scripts/character_appearance.gd")
const World = preload("res://scripts/world.gd")

const SEND_HZ := 12.0
const INTERP_DELAY_MS := 150.0     # to start with: a little under two updates behind
const MIN_DELAY_MS := 130.0        # one update's interval plus a margin
const MAX_DELAY_MS := 800.0        # (a slow machine or connection: wait longer rather than stop and go)
const EXTRAPOLATE_MS := 250.0
const SNAP_DIST := 12.0            # metres between two updates: a jump, not a walk
const HOLD_GAP_MS := 300.0         # longer than this between updates: they had stopped
const BUFFER_MAX := 40
const MAX_SPEED := 25.0            # as the room (mp.js MAX_SPEED)
const MOVE_SLACK := 1.5
const TELEPORT_MIN_MS := 2100.0    # the room takes a jump at most every 2 s
# Flags (server/src/mp.js F); the held item in bits 8-10.
const F_SPRINT := 1
const F_RIDING := 2
const F_BOAT := 4
const F_TELEPORT := 8
const F_DEAD := 16
const F_TORCH := 32
const F_ARMOUR := 64
const F_INDOORS := 128
const F_GALLEY := 2048             # on a boat: the galley (else the raft)
const HELD := ["hands", "spear", "axe", "pickaxe", "sword"]
const ANIMS := ["idle", "walk", "run"]

var net: Node
var world: Node
var local: Node3D            # your own survivor (player.gd), or null
## Your horse's coat (index into Horse.COATS) while you ride: set by main.gd.
var coat_fn: Callable
var looks := {}              # n -> {a, g, h}: how each other player looks (pl messages)
var _look_sent := []         # the look we last sent, to send again only on change
var _look_t := 0.0
var remotes := {}            # n -> {node, label, buf: Array, name, last_t}
## How far behind the room's clock others are drawn (ms), adapted to the network.
var delay_ms := INTERP_DELAY_MS
var _lag_mean := -1.0
var _lag_dev := 0.0

## For the debug panel, the tests and the report.
var stats := {
	"sent": 0, "skipped_unchanged": 0, "received": 0, "late_dropped": 0, "snaps": 0,
	"spawned": 0, "removed": 0, "extrapolating": 0, "holding": 0, "buffer_avg": 0.0,
	"send_rate": 0.0, "recv_rate": 0.0, "last_lag_ms": 0.0,
}

var _send_acc := 0.0
var _last_sent := {}          # what went out last: p, yaw, s, f, at (ms)
var _last_tp_ms := -1e9
var _need_full := true        # after (re)joining: send at once, as a jump
var _rate_t := 0.0
var _rate_sent := 0
var _rate_recv := 0
var _me := 0                  # our own seat number
var log_lines := false        # ?nettest=1: a NET_SYNC line every 2 s (browser tests)
var _log_t := 0.0


func attach(client: Node, w: Node, survivor: Node3D) -> void:
	net = client
	world = w
	local = survivor
	net.joined.connect(_on_joined)
	net.states_received.connect(_on_states)
	net.player_moved.connect(_ingest)
	net.presence.connect(_on_presence)
	if net.has_signal("look_received"):
		net.look_received.connect(_on_look)
	net.closed.connect(func(_c: String, _t: String) -> void: clear())


func remote_count() -> int:
	return remotes.size()


func seats() -> Array:
	return remotes.keys()


## Removes every other player (leaving, or the connection closed for good).
func clear() -> void:
	for n in remotes.keys():
		_remove(n)


# ---------- Room events ----------

func _on_joined(_room: String, you: Dictionary, members: Array) -> void:
	_me = int(you.get("n", 0))
	_need_full = true
	# Back in (a reconnect): drop anyone no longer seated or now away.
	var here := {}
	for m in members:
		if not bool(m.get("away", false)):
			here[int(m.get("n", 0))] = true
	for n in remotes.keys():
		if not here.has(n):
			_remove(n)


func _on_states(states: Array) -> void:
	for s in states:
		_ingest(s, false)   # (their times are when each last moved: no measure of the network)


func _on_look(m: Dictionary) -> void:
	var n := int(m.get("n", 0))
	if n <= 0 or n == _me:
		return
	looks[n] = {"a": m.get("a", []), "g": m.get("g", []), "h": int(m.get("h", 0))}
	if remotes.has(n):
		_apply_look(n)


## Their hood, skin, outfit and backpack on the model.
func _apply_look(n: int) -> void:
	var body: Player = remotes[n]["node"]
	remotes[n]["n"] = n
	var a: Array = looks[n].get("a", [])
	if body._look_mesh == null or a.size() != 4:
		return
	var skins: Array = Appearance.SKIN_TONES.keys()
	Appearance.apply(body._look_mesh, {"hood": int(a[0]) == 1, "skin": skins[clampi(int(a[1]), 0, skins.size() - 1)],
		"outfit": Appearance.OUTFITS[clampi(int(a[2]), 0, Appearance.OUTFITS.size() - 1)], "backpack": int(a[3]) == 1})


## Your own look, as sent: appearance, gear tiers, your horse's coat.
func local_look() -> Dictionary:
	var ap: Dictionary = Player.appearance
	var skins: Array = Appearance.SKIN_TONES.keys()
	var a := [1 if ap.get("hood", true) else 0, maxi(skins.find(str(ap.get("skin", "medium"))), 0),
		maxi(Appearance.OUTFITS.find(str(ap.get("outfit", "ranger"))), 0), 1 if ap.get("backpack", true) else 0]
	var g := [clampi(local.spear_tier, -1, 9), clampi(local.sword_tier, -1, 9), clampi(local.armour_tier, -1, 9), clampi(local.shield_tier, -1, 9)]
	var h := clampi(int(coat_fn.call()) if coat_fn.is_valid() else 0, 0, 15)
	return {"a": a, "g": g, "h": h}


func _on_presence(event: String, who: Dictionary, _members: Array) -> void:
	var n := int(who.get("n", 0))
	if n == 0 or n == _me:
		return
	if event == "away" or event == "leave":
		_remove(n)   # (a "back" brings them again with their next update)
		if event == "leave":
			looks.erase(n)
	elif remotes.has(n):
		remotes[n]["name"] = str(who.get("name", ""))
		_set_label(n)


# ---------- Receiving ----------

func _ingest(m: Dictionary, measure := true) -> void:
	var n := int(m.get("n", 0))
	if n <= 0 or n == _me:
		return
	var p: Array = m.get("p", [])
	if p.size() != 3:
		return
	stats["received"] += 1
	_rate_recv += 1
	var t := float(m.get("st", 0.0))
	var f := int(m.get("f", 0))
	var snap := {"t": t, "p": Vector3(float(p[0]), float(p[1]), float(p[2])), "y": float(m.get("y", 0.0)),
		"s": clampi(int(m.get("s", 0)), 0, 2), "f": f, "jump": (f & F_TELEPORT) != 0}
	if net != null and measure:
		var lag: float = net.server_now_ms() - t
		stats["last_lag_ms"] = lag
		# How late updates arrive, and how unevenly (running mean and deviation).
		if _lag_mean < 0.0:
			_lag_mean = lag
		_lag_dev = lerpf(_lag_dev, absf(lag - _lag_mean), 0.1)
		_lag_mean = lerpf(_lag_mean, lag, 0.1)
	var r: Dictionary = remotes.get(n, {})
	if r.is_empty():
		r = _spawn(n, snap)
	var buf: Array = r["buf"]
	if not buf.is_empty():
		var last: Dictionary = buf[buf.size() - 1]
		if t <= float(last["t"]):
			stats["late_dropped"] += 1   # older than what we have: out of order, ignored
			return
		if (last["p"] as Vector3).distance_to(snap["p"]) > SNAP_DIST:
			snap["jump"] = true
		elif t - float(last["t"]) > HOLD_GAP_MS:
			# They stood still for a while (nothing is sent then): hold the old place
			# until just before this update, rather than drifting across the gap.
			var held := last.duplicate()
			held["t"] = t - 1000.0 / SEND_HZ
			held["jump"] = false
			buf.append(held)
	buf.append(snap)
	while buf.size() > BUFFER_MAX:
		buf.pop_front()


func _spawn(n: int, snap: Dictionary) -> Dictionary:
	var body: Player = Player.new()
	body.remote = true
	body.world = world
	body.remote_point = snap["p"]
	body.name = "Remote%d" % n
	add_child(body)
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.0012
	label.font_size = 22
	label.outline_size = 6
	label.modulate = Color(1.0, 0.93, 0.75)
	label.position = Vector3(0, 2.15, 0)
	body.add_child(label)
	var r := {"node": body, "label": label, "buf": [], "name": _name_of(n), "shown_jump": 0, "boat": null, "n": n}
	remotes[n] = r
	_set_label(n)
	if looks.has(n):
		_apply_look(n)
	stats["spawned"] += 1
	return r


func _name_of(n: int) -> String:
	if net == null:
		return "Player %d" % n
	for m in net.members:
		if int(m.get("n", 0)) == n:
			return str(m.get("name", "Player %d" % n))
	return "Player %d" % n


func _set_label(n: int) -> void:
	var r: Dictionary = remotes[n]
	if r["name"] == "" or r["name"].begins_with("Player "):
		r["name"] = _name_of(n)
	(r["label"] as Label3D).text = r["name"]


func _remove(n: int) -> void:
	if not remotes.has(n):
		return
	var r: Dictionary = remotes[n]
	(r["node"] as Node).queue_free()
	if r.get("boat") != null:
		(r["boat"] as Node).queue_free()
	remotes.erase(n)
	stats["removed"] += 1


# ---------- Each frame ----------

func _process(delta: float) -> void:
	if net == null:
		return
	_send_tick(delta)
	# The delay: an update's interval, plus how late they arrive and twice how
	# unevenly; eased so the drawn time never jumps.
	if _lag_mean >= 0.0:
		var want := clampf(1000.0 / SEND_HZ + 20.0 + maxf(_lag_mean, 0.0) + 2.0 * _lag_dev, MIN_DELAY_MS, MAX_DELAY_MS)
		delay_ms = move_toward(delay_ms, want, delta * 60.0)   # (at most 60 ms a second)
	stats["delay_ms"] = delay_ms
	var render_t: float = net.server_now_ms() - delay_ms
	var depth := 0
	var extrap := 0
	var holding := 0
	for n in remotes:
		var r: Dictionary = remotes[n]
		var buf: Array = r["buf"]
		if buf.is_empty():
			continue
		depth += buf.size()
		var a: Dictionary
		var b: Dictionary
		# The two updates around render_t (dropping ones we're past).
		while buf.size() >= 2 and float(buf[1]["t"]) <= render_t:
			buf.pop_front()
		var pos: Vector3
		var yaw: float
		var cur: Dictionary
		if render_t < float(buf[0]["t"]):
			cur = buf[0]   # not there yet: the oldest we have
			pos = cur["p"]
			yaw = cur["y"]
		elif buf.size() >= 2:
			a = buf[0]
			b = buf[1]
			cur = b
			if b["jump"]:
				cur = a   # (until its time comes, then straight there)
				pos = a["p"]
				yaw = a["y"]
			else:
				var k := clampf((render_t - float(a["t"])) / maxf(float(b["t"]) - float(a["t"]), 1.0), 0.0, 1.0)
				pos = (a["p"] as Vector3).lerp(b["p"], k)
				yaw = lerp_angle(float(a["y"]), float(b["y"]), k)
				cur = b if k > 0.5 else a
		else:
			# Past the newest update: carry on a little the way they were going, then wait.
			cur = buf[0]
			pos = cur["p"]
			yaw = cur["y"]
			var ahead := render_t - float(cur["t"])
			var vel: Vector3 = r.get("vel", Vector3.ZERO)
			if int(cur["s"]) != 0 and ahead > 0.0 and ahead < EXTRAPOLATE_MS:
				pos += vel * (ahead / 1000.0)
				extrap += 1
			elif ahead >= EXTRAPOLATE_MS and int(cur["s"]) != 0:
				pos += vel * (EXTRAPOLATE_MS / 1000.0)
				holding += 1
		if buf.size() >= 2:
			var dt := (float(buf[1]["t"]) - float(buf[0]["t"])) / 1000.0
			if dt > 0.0 and not buf[1]["jump"]:
				r["vel"] = ((buf[1]["p"] as Vector3) - (buf[0]["p"] as Vector3)) / dt
		var body: Player = r["node"]
		if body.remote_point.distance_to(pos) > SNAP_DIST:
			stats["snaps"] += 1
		body.remote_point = pos
		body.facing = Vector2(sin(yaw), cos(yaw))
		var f := int(cur["f"])
		body.dead = (f & F_DEAD) != 0
		body.remote_anim = ANIMS[int(cur["s"])]
		_dress(body, f, looks.get(n, {}))
		_mount_and_boat(r, body, f, yaw)
		body.set("_moving", int(cur["s"]) != 0)   # (the horse's gait)
		body.tick_visuals(delta)
	stats["buffer_avg"] = float(depth) / maxf(remotes.size(), 1.0)
	stats["extrapolating"] = extrap
	stats["holding"] = holding
	if log_lines:
		_log_t += delta
		if _log_t >= 2.0:
			_log_t = 0.0
			var where := []
			for n in remotes:
				var rp: Vector3 = (remotes[n]["node"] as Player).remote_point
				where.append("%d:%.1f,%.1f:%s" % [n, rp.x, rp.z, (remotes[n]["node"] as Player).remote_anim])
			var mine := "-" if local == null else "%.1f,%.1f" % [local.position.x, local.position.z]
			print("NET_SYNC self=%s delay=%.0f me=%d remotes=%d sent=%d recv=%d snaps=%d late=%d extrap=%d buf=%.1f lag=%.0f send_hz=%.1f recv_hz=%.1f at=%s" % [
				mine, delay_ms, _me, remotes.size(), stats["sent"], stats["received"], stats["snaps"], stats["late_dropped"], extrap,
				stats["buffer_avg"], stats["last_lag_ms"], stats["send_rate"], stats["recv_rate"], " ".join(where)])
	_rate_t += delta
	if _rate_t >= 1.0:
		stats["send_rate"] = _rate_sent / _rate_t
		stats["recv_rate"] = _rate_recv / _rate_t
		_rate_t = 0.0
		_rate_sent = 0
		_rate_recv = 0


## What the other player holds and wears: what's in hand from their flags;
## which spear, sword, armour and shield (the tiers) from their look.
func _dress(body: Player, f: int, look: Dictionary) -> void:
	var g: Array = look.get("g", [0, 0, 0, -1])
	var held := (f >> 8) & 7
	body.equipped = HELD[held] if held < HELD.size() else "hands"
	body.spear_tier = maxi(int(g[0]), 0) if body.equipped == "spear" else int(g[0])
	body.sword_tier = maxi(int(g[1]), 0) if body.equipped == "sword" else int(g[1])
	body.has_axe = body.equipped == "axe"
	body.has_pickaxe = body.equipped == "pickaxe"
	body.torch_time = 1.0 if (f & F_TORCH) != 0 else 0.0
	body.armour_tier = maxi(int(g[2]), 0) if (f & F_ARMOUR) != 0 else -1
	body.armour_on = true
	body.shield_tier = int(g[3])


## On horseback: the horse (their coat) under them. Afloat: their boat (raft or
## galley) under them, placed so they stand at its helm, as they do.
func _mount_and_boat(r: Dictionary, body: Player, f: int, yaw: float) -> void:
	var riding := (f & F_RIDING) != 0
	if riding != body.riding:
		var coats: Array = Horse.COATS
		body.mount(riding, coats[int(looks.get(r.get("n", 0), {}).get("h", 0)) % coats.size()] if riding else Color.BLACK)
	var afloat := (f & F_BOAT) != 0
	var kind := "galley" if (f & F_GALLEY) != 0 else "raft"
	var boat: Node = r.get("boat")
	if boat != null and (not afloat or boat.kind != kind):
		boat.queue_free()
		r["boat"] = null
		boat = null
	body.on_boat = afloat
	if afloat:
		if boat == null:
			boat = Boat.new()
			boat.kind = kind
			boat.world = world
			boat.crewed = true
			add_child(boat)
			r["boat"] = boat
		var face := Vector2(sin(yaw), cos(yaw))
		var helm: Vector3 = Basis(Vector3.UP, yaw) * boat.helm_point()
		boat.facing = face
		boat.pos = Vector2(body.remote_point.x - helm.x, body.remote_point.z - helm.z) * World.TILE


# ---------- Sending ----------

func _send_tick(delta: float) -> void:
	if local == null or not net.is_playing() or not net.movement_supported:
		return   # (MP3: only once the host has started the session)
	# How you look: on joining, then whenever it changes (checked once a second).
	_look_t -= delta
	if _need_full or _look_t <= 0.0:
		_look_t = 1.0
		var lk := local_look()
		var sig := [lk["a"], lk["g"], lk["h"]]
		if _need_full or sig != _look_sent:
			if net.send_message({"t": "lk", "a": lk["a"], "g": lk["g"], "h": lk["h"]}):
				_look_sent = sig
	_send_acc += delta
	if _send_acc < 1.0 / SEND_HZ and not _need_full:
		return
	_send_acc = 0.0
	var now := Time.get_ticks_msec() * 1.0
	var p: Vector3 = local.position
	var yaw := atan2(local.facing.x, local.facing.y)
	var s := 0
	if local.get("_moving_last"):
		s = 1 if local.block_pose else 2
	var f := local_flags()
	if not _need_full and not _last_sent.is_empty():
		var same: bool = (_last_sent["p"] as Vector3).distance_to(p) < 0.02 and absf(angle_difference(float(_last_sent["y"]), yaw)) < 0.02 \
			and int(_last_sent["s"]) == s and int(_last_sent["f"]) == f
		if same:
			stats["skipped_unchanged"] += 1
			return
	var jump := _need_full
	if not _last_sent.is_empty() and not jump:
		var dt := maxf(now - float(_last_sent["at"]), 50.0) / 1000.0
		var flat := Vector2(p.x - (_last_sent["p"] as Vector3).x, p.z - (_last_sent["p"] as Vector3).z).length()
		if flat > MAX_SPEED * dt + MOVE_SLACK or flat > SNAP_DIST:
			jump = true   # a respawn, boarding, a load: more than a walk
	if jump and not _need_full and now - _last_tp_ms < TELEPORT_MIN_MS:
		return   # (the room takes one jump every 2 s: wait, then send it as one)
	if jump:
		f |= F_TELEPORT
		_last_tp_ms = now
	if net.send_move(p, yaw, s, f):
		_last_sent = {"p": p, "y": yaw, "s": s, "f": f & ~F_TELEPORT, "at": now}
		_need_full = false
		stats["sent"] += 1
		_rate_sent += 1


## Your survivor's flags (mp.js F), with the held item in bits 8-10.
func local_flags() -> int:
	var f := 0
	if local.sprinting:
		f |= F_SPRINT
	if local.riding:
		f |= F_RIDING
	if local.on_boat:
		f |= F_BOAT
		if local.boat_deep:
			f |= F_GALLEY
	if local.dead:
		f |= F_DEAD
	if local.torch_time > 0.0:
		f |= F_TORCH
	if local.armour and local.armour_on:
		f |= F_ARMOUR
	if local.floor_level > 0:
		f |= F_INDOORS
	var held := HELD.find(local.equipped)
	f |= (maxi(held, 0) & 7) << 8
	return f
