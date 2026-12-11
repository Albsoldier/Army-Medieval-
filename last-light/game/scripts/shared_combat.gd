## MP5: cooperative combat in a multiplayer session (MULTIPLAYER_MP5_COOPERATIVE_COMBAT.md).
##
## Who decides what:
## - The HOST's game runs the enemies with the game's own code (spawning, the
##   10B AI, whom to go for: now its party too). It registers each with the
##   room (es), sends where they are ten times a second (ev), says when one
##   bites another player (bt), and sends its soldiers' and defences' blows (ad).
## - The ROOM keeps every enemy's identity and health and decides every blow: a
##   player's strike (at) with the weapon in their saved kit, not too soon, in
##   reach; a death once, its loot to whoever struck it.
## - Every game shows the room's results: the host's real enemies and the
##   guests' copies of them take the same blows (eh), fall at the same moment
##   (ed). A bite the room passed reaches only the bitten player's game, which
##   applies it with its own block and armour.
## Players' strikes, blocks, wounds and falls are shown on everyone's screen
## (ax: a swing; cp: health, blocking, down).
extends Node

const Wolf = preload("res://scripts/wolf.gd")
const Raider = preload("res://scripts/raider.gd")
const KINDS := ["grey", "timber", "dire", "raider", "raider_chief"]   # (combat_table.js ENEMY_KINDS)
const SEND_HZ := 10.0
const ANSWER_WAIT := 3.0

var net: Node
var main: Node
var log_lines := false

var stats := {"spawned": 0, "states_sent": 0, "attacks_sent": 0, "hits_confirmed": 0, "refused": 0, "kills": 0,
	"bites_sent": 0, "bites_taken": 0, "army_blows": 0, "proxies": 0, "deaths_seen": 0, "last_answer_ms": 0.0}

var supported := false            # the room knows MP5 (it answered a strike, or sent enemies)
var proxies := {}                 # guests: id -> a copy of the host's enemy (no AI: it goes where the host says)
var targets := {}                 # host: seat -> RemoteTarget (other players, for the enemies to go for)
var _known := {}                  # host: id -> {node, x, z, y, s} as last sent
var _next_id := 0
var _send_t := 0.0
var _req := 0
var _pending := {}                # r -> {at, ms}
var _army_r := 0
var _cs_sent := []
var _cs_t := 0.0
var _was_host := false


## Another player, as the host's enemies see them: where they are, and whether down.
class RemoteTarget extends Node:
	var pos := Vector2.ZERO
	var dead := false
	var seat := 0


func attach(client: Node, game: Node) -> void:
	net = client
	main = game
	net.message_received.connect(_on_message)
	net.lobby_changed.connect(_on_lobby)
	net.error_received.connect(func(code: String, _t: String) -> void:
		if log_lines and (code.begins_with("bite") or code in ["no_such_enemy", "bad_blow", "not_host"]):
			print("NET_COMBAT refused %s" % code))
	net.closed.connect(func(_c, _t): _end())


## Whether strikes go through the room (a started session).
func active() -> bool:
	return net != null and net.is_playing()


func is_host() -> bool:
	return active() and net.is_host()


## A guest: the enemies are the host's; this game runs none of its own.
func guest_mode() -> bool:
	return active() and not net.is_host()


func _process(delta: float) -> void:
	if not active():
		return
	if net.is_host() != _was_host:
		_was_host = net.is_host()
		_switch_role()
	if net.is_host():
		_host_tick(delta)
	else:
		_guest_tick(delta)
	_send_combat_state(delta)


# ---------- The host ----------

func _host_tick(delta: float) -> void:
	_update_targets()
	_send_t -= delta
	if _send_t > 0.0:
		return
	_send_t = 1.0 / SEND_HZ
	var spawn := []
	var moved := []
	var live := {}
	for w in main.wolves:
		if not is_instance_valid(w) or w.dead:
			continue
		if w.net_id < 0:
			w.net_id = _new_id()
			if log_lines:
				print("NET_COMBAT enemy %d %s hp %d" % [w.net_id, w.kind, w.hp])
		live[w.net_id] = true
		var x := int(round(w.pos.x / 16.0 * 10.0))
		var z := int(round(w.pos.y / 16.0 * 10.0))
		var y := int(round(atan2(w.facing.x, w.facing.y) * 100.0))
		var s: int = 2 if w.bite_cooldown > 1.0 else (0 if w.get("_ai_still") == true or (w.is_raider() and not w.get("_moving")) else 1)
		if not _known.has(w.net_id):
			spawn.append([w.net_id, maxi(0, KINDS.find(w.kind)), x, z])
			_known[w.net_id] = {"node": w, "x": x, "z": z, "y": y, "s": s}
			stats["spawned"] += 1
			continue
		var k: Dictionary = _known[w.net_id]
		if absi(x - int(k["x"])) + absi(z - int(k["z"])) > 0 or absi(y - int(k["y"])) > 8 or s != int(k["s"]):
			moved.append([w.net_id, x, z, y, s])
			k["x"] = x
			k["z"] = z
			k["y"] = y
			k["s"] = s
	var gone := []
	for id in _known.keys():
		if not live.has(id):
			var node = _known[id]["node"]
			if not (is_instance_valid(node) and node.dead):
				gone.append(id)   # (gone without falling: daylight, or far away)
			_known.erase(id)
	for i in range(0, spawn.size(), 20):
		net.send_message({"t": "es", "e": spawn.slice(i, i + 20)})
	for i in range(0, moved.size(), 40):
		net.send_message({"t": "ev", "e": moved.slice(i, i + 40)})
		stats["states_sent"] += 1
	if not gone.is_empty():
		net.send_message({"t": "ex", "e": gone.slice(0, 64)})


func _new_id() -> int:
	_next_id += 1
	return int(net.you.get("n", 1)) * 10000000 + _next_id   # (each host its own range: a later host's never clash)


## The other players, for the enemies to go for (main.gd _enemy_target).
func _update_targets() -> void:
	var seen := {}
	if main.remote_players != null:
		for n in main.remote_players.remotes:
			var body = main.remote_players.remotes[n]["node"]
			if not is_instance_valid(body):
				continue
			seen[n] = true
			var t: RemoteTarget = targets.get(n)
			if t == null:
				t = RemoteTarget.new()
				t.seat = n
				add_child(t)
				targets[n] = t
			t.pos = Vector2(body.remote_point.x, body.remote_point.z) * 16.0
			t.dead = body.dead or body.riding
	for n in targets.keys():
		if not seen.has(n):
			targets[n].queue_free()
			targets.erase(n)


func party_targets() -> Array:
	return targets.values() if is_host() else []


## An enemy of the host's bites another player: the room checks it and passes it on.
func send_bite(wolf, t: RemoteTarget) -> void:
	if wolf.net_id < 0:
		return
	net.send_message({"t": "bt", "e": wolf.net_id, "n": t.seat})
	stats["bites_sent"] += 1
	if log_lines:
		print("NET_COMBAT bite %d on seat %d" % [wolf.net_id, t.seat])


## The host's soldiers and defences strike (wolf.gd hurt, routed here): the room applies it.
func army_blow(wolf, damage: int, from: Vector2, source: int) -> void:
	_army_r += 1
	net.send_message({"t": "ad", "e": wolf.net_id, "d": clampi(damage, 1, 99), "s": source, "r": _army_r,
		"f": [int(round(from.x / 16.0 * 10.0)), int(round(from.y / 16.0 * 10.0))]})
	stats["army_blows"] += 1


# ---------- Guests: the host's enemies, as copies ----------

func _guest_tick(delta: float) -> void:
	for id in proxies:
		var p = proxies[id]
		if not is_instance_valid(p):
			continue
		var goal: Vector2 = p.get_meta("goal", p.pos)
		if p.pos.distance_to(goal) > 80.0:
			p.pos = goal   # (a jump: not across the island)
		else:
			p.pos = p.pos.lerp(goal, minf(delta * 12.0, 1.0))
		p.net_follow(delta)


func _proxy(id: int, kind: String, x: int, z: int, hp: int) -> void:
	if proxies.has(id):
		return
	var p: Wolf = Raider.new() if kind.begins_with("raider") else Wolf.new()
	p.world = main.world
	p.kind = kind
	p.pos = Vector2(x, z) / 10.0 * 16.0
	p.net_id = id
	p.net_proxy = true
	p.set_meta("goal", p.pos)
	main.entities.add_child(p)
	if hp > 0:
		p.hp = hp
	proxies[id] = p
	stats["proxies"] = proxies.size()
	if log_lines:
		print("NET_COMBAT enemy %d %s hp %d" % [id, kind, p.hp])


## Enemies near `at` within `reach` (game pixels) that a strike could hit: the
## host's own (registered), or a guest's copies.
func in_reach(at: Vector2, reach: float) -> Array:
	var out := []
	var pool: Array = proxies.values() if guest_mode() else main.wolves
	for w in pool:
		if is_instance_valid(w) and not w.dead and w.net_id >= 0 and w.pos.distance_to(at) <= reach:
			out.append(w)
	return out


func _enemy(id: int):
	if proxies.has(id):
		return proxies[id]
	if _known.has(id) and is_instance_valid(_known[id]["node"]):
		return _known[id]["node"]
	for w in main.wolves:
		if is_instance_valid(w) and w.net_id == id:
			return w
	return null


# ---------- Strikes ----------

## Your strike (main.gd _attack): every enemy in reach, for the room to decide.
func request_attack(weapon: int, hit: Array) -> void:
	_req = maxi(_req + 1, int(Time.get_unix_time_from_system() * 1000.0))
	var ids := []
	for w in hit:
		ids.append(w.net_id)
	_pending[_req] = {"at": Time.get_ticks_msec() / 1000.0, "ms": Time.get_ticks_usec() / 1000.0}
	net.send_message({"t": "at", "r": _req, "w": weapon, "g": ids.slice(0, 8)})
	stats["attacks_sent"] += 1


func _on_answer(m: Dictionary) -> void:
	supported = true
	var r := int(m.get("r", -1))
	if not _pending.has(r):
		return
	stats["last_answer_ms"] = Time.get_ticks_usec() / 1000.0 - float(_pending[r]["ms"])
	_pending.erase(r)
	var w := str(m.get("w", ""))
	if w != "":
		stats["refused"] += 1
		if w == "no_weapon":
			main.hud.toast("That weapon isn't in your saved game yet: it strikes once the game has saved.")
		if log_lines:
			print("NET_COMBAT strike refused: %s" % w)
		return
	for h in m.get("h", []):
		var e = _enemy(int(h[0]))
		stats["hits_confirmed"] += 1
		if e != null:
			e.net_apply(int(h[2]), main.player.pos)
			main.mp_hit_shown(e, int(h[1]), int(h[3]) == 1)
		if log_lines:
			print("NET_COMBAT hit %d -%d hp %d%s" % [int(h[0]), int(h[1]), int(h[2]), " died" if int(h[3]) == 1 else ""])
	var loot: Dictionary = m.get("l", {}) if typeof(m.get("l", {})) == TYPE_DICTIONARY else {}
	if not loot.is_empty():
		main.mp_kill_loot(loot)
		if log_lines:
			print("NET_COMBAT loot %s" % [loot])


# ---------- From the room ----------

func _on_message(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"es":
			supported = true
			if net.is_host():
				return
			for row in m.get("e", []):
				_proxy(int(row[0]), KINDS[clampi(int(row[1]), 0, KINDS.size() - 1)], int(row[2]), int(row[3]), int(row[4]) if row.size() > 4 else 0)
		"ev":
			for row in m.get("e", []):
				var p = proxies.get(int(row[0]))
				if p == null:
					continue
				p.set_meta("goal", Vector2(int(row[1]), int(row[2])) / 10.0 * 16.0)
				var yaw := float(row[3]) / 100.0
				p.facing = Vector2(sin(yaw), cos(yaw))
				p.net_state(int(row[4]))
		"ex":
			for id in m.get("e", []):
				var p = proxies.get(int(id))
				if p != null:
					p.queue_free()
					proxies.erase(int(id))
		"eh":
			var from := Vector2.INF
			if m.has("a"):
				var a: Array = m["a"]
				from = Vector2(int(a[0]), int(a[1])) / 10.0 * 16.0
			for h in m.get("h", []):
				var e = _enemy(int(h[0]))
				if e == null:
					continue
				var src: Vector2 = from if from != Vector2.INF else _seat_pos(int(m.get("n", 0)), e)
				e.net_apply(int(h[2]), src)
				if int(m.get("s", -1)) == 1 and from != Vector2.INF:
					main.mp_arrow(from, e)   # (an archer's arrow: from where it was shot)
		"ed":
			_on_death(int(m.get("e", -1)), int(m.get("n", 0)))
		"hb":
			stats["bites_taken"] += 1
			if log_lines:
				print("NET_COMBAT bitten %s" % [m.get("d", 0)])
			var e = _enemy(int(m.get("e", -1)))
			main.mp_bitten(e.pos if e != null else main.player.pos, float(m.get("d", 0.0)), str(m.get("k", "")).begins_with("raider"))
		"ax":
			var r: Dictionary = main.remote_players.remotes.get(int(m.get("n", 0)), {}) if main.remote_players != null else {}
			if not r.is_empty() and is_instance_valid(r["node"]):
				r["node"].swing()
		"cp":
			_on_player_state(m)
		"ar":
			_on_answer(m)


func _seat_pos(n: int, e) -> Vector2:
	if n == int(net.you.get("n", -1)):
		return main.player.pos
	var r: Dictionary = main.remote_players.remotes.get(n, {}) if main.remote_players != null else {}
	if not r.is_empty() and is_instance_valid(r["node"]):
		return Vector2(r["node"].remote_point.x, r["node"].remote_point.z) * 16.0
	return e.pos - e.facing


func _on_death(id: int, seat: int) -> void:
	stats["deaths_seen"] += 1
	var e = _enemy(id)
	if e == null:
		return
	proxies.erase(id)
	_known.erase(id)
	main.mp_enemy_died(e, seat, net.is_host())
	if log_lines:
		print("NET_COMBAT died %d by seat %d" % [id, seat])


# ---------- Players' combat states ----------

## Your health, block and fall, to the others when they change (at most 4 a second).
func _send_combat_state(delta: float) -> void:
	_cs_t -= delta
	if _cs_t > 0.0:
		return
	var s := [clampi(int(round(main.player.health)), 0, 100), 1 if main.blocking else 0, 0 if main.alive else 1]
	if s != _cs_sent:
		_cs_t = 0.25
		_cs_sent = s
		net.send_message({"t": "cs", "h": s[0], "b": s[1], "d": s[2]})


func _on_player_state(m: Dictionary) -> void:
	if main.remote_players == null:
		return
	var n := int(m.get("n", 0))
	var r: Dictionary = main.remote_players.remotes.get(n, {})
	if r.is_empty() or not is_instance_valid(r["node"]):
		return
	var body = r["node"]
	var h := int(m.get("h", 100))
	if h < int(r.get("hp", 100)):
		body.hurt_flash = 0.25   # (their wound, on everyone's screen)
	r["hp"] = h
	body.block_pose = int(m.get("b", 0)) == 1
	r["label"].text = str(r["name"]) + ("" if h >= 100 else "  %d%%" % h)


# ---------- Changes of host ----------

## A guest who becomes host takes over the enemies (its copies become real ones,
## with the game's AI); a host who hands over lets its own go (they become copies).
func _switch_role() -> void:
	if net.is_host():
		for id in proxies.keys():
			var p = proxies[id]
			if not is_instance_valid(p):
				continue
			p.net_proxy = false
			main.wolves.append(p)
			_known[id] = {"node": p, "x": 0, "z": 0, "y": 0, "s": -1}
		proxies.clear()
		main.mp_take_over_enemies()
	else:
		for w in main.wolves.duplicate():
			if is_instance_valid(w) and w.net_id >= 0 and not w.dead:
				w.net_proxy = true
				w.set_meta("goal", w.pos)
				proxies[w.net_id] = w
				main.wolves.erase(w)
		_known.clear()


func _on_lobby(_lobby: Dictionary) -> void:
	if active() and net.is_host() != _was_host:
		_was_host = net.is_host()
		_switch_role()


func _end() -> void:
	for id in proxies:
		if is_instance_valid(proxies[id]):
			proxies[id].queue_free()
	proxies.clear()
	_known.clear()
	for n in targets:
		targets[n].queue_free()
	targets.clear()
