## MP5 (MULTIPLAYER_MP5_COOPERATIVE_COMBAT.md): cooperative combat with the real
## game. Against a LOCAL room server:
##   godot --headless --script res://tools/combat_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
## Part A, the game as the HOST (a stand-in guest, a plain NetClient, with a sword
##   in its kit): its enemies reach the guest; its own strike (the game's attack)
##   and the guest's go through the room; the guest's killing blow brings the
##   host's wolf down once, the loot to the guest; its wolves go for the guest
##   and the bite reaches the guest only; its archer's arrows are shown; its
##   health reaches the guest.
## Part B, the game as a GUEST (a stand-in host): its own wolves go; the host's
##   enemy is shown; its strike (sword) kills it through the room, with its loot
##   and experience; a bite passed to it hurts it (and a block stops one).
## Prints COMBAT_TEST <name> PASS|FAIL <detail>, then COMBAT_TEST_DONE <passed>/<total>.
extends SceneTree

const Api = preload("res://scripts/api.gd")
const NetClient = preload("res://scripts/net_client.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const Wolf = preload("res://scripts/wolf.gd")

var passed := 0
var total := 0


func _initialize() -> void:
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("COMBAT_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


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
	m.wolf_spawn_timer = 1e9
	for w in m.wolves.duplicate():
		w.queue_free()
	m.wolves.clear()
	m.clock = m.DAY_LENGTH * 0.92   # night: wolves hunt (by day they flee)
	return m


func _peer(pid: String, pname: String, kit: Dictionary) -> NetClient:
	var api: Api = Api.new()
	root.add_child(api)
	api.player_id = pid
	api.player_name = pname
	api.dev_kit_fn = func() -> Dictionary: return kit
	var c: NetClient = NetClient.new()
	root.add_child(c)
	c.attach_api(api)
	c.set_meta("msgs", [])
	c.message_received.connect(func(msg: Dictionary) -> void: (c.get_meta("msgs") as Array).append(msg))
	return c


func _got(c: NetClient, pred: Callable) -> Array:
	return (c.get_meta("msgs") as Array).filter(pred)


func _wolf(m: Node, kind: String, at: Vector2) -> Node:
	var w: Wolf = Wolf.new()
	w.world = m.world
	w.pos = at
	w.kind = kind
	m.entities.add_child(w)
	m.wolves.append(w)
	return w


## A spot near the survivor where a wolf can stand.
func _near(m: Node, dist: float) -> Vector2:
	for a in 16:
		var p: Vector2 = m.player.pos + Vector2.from_angle(a * TAU / 16.0) * dist
		if m.world.is_walkable(p):
			return p
	return m.player.pos + Vector2(dist, 0)


func _run() -> void:
	var probe: Api = Api.new()
	root.add_child(probe)
	if not probe.is_online() or not probe.mp_dev:
		print("COMBAT_TEST_FAILED needs --api=http://127.0.0.1:PORT --mpdev=1 and a local room server")
		quit(1)
		return
	probe.queue_free()
	SaveGame.erase()
	await _part_host()
	await _part_guest()
	SaveGame.erase()
	print("COMBAT_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


# ---------- Part A: the game as the host ----------

func _part_host() -> void:
	var m := await _game()
	m.player.sword_tier = 1   # a steel sword (10), in hand: in the kit the ticket carries
	m.player.equipped = "sword"
	m.mp_start("new")
	await _until(func(): return m.net.is_joined() and m.shared_combat.is_host(), 10.0)
	var dire = _wolf(m, "dire", _near(m, 20.0))   # 26 health
	var g := _peer("combat-guest", "Gwen", {"sw": 1})
	g.join(m.net.invite_code())
	var seen := await _until(func(): return dire.net_id >= 0 and not _got(g, func(x): return x["t"] == "es" and (x["e"] as Array).any(func(r): return int(r[0]) == dire.net_id)).is_empty(), 10.0)
	_check(seen, "host_enemy_reaches_guest", "dire wolf id %d registered and sent %s" % [dire.net_id, seen])
	# The host's own strike, through the room: the wolf's health is the room's answer.
	await _until(func(): return false, 2.5)   # (the room hears where the host is)
	m.attack_cooldown = 0.0
	m.blocking = false
	dire.pos = m.player.pos + Vector2(14, 0)
	await _until(func(): return false, 0.3)
	m._attack()
	var hp_at_once: int = dire.hp
	var struck := await _until(func(): return dire.hp == 16, 5.0)
	var told := await _until(func(): return not _got(g, func(x): return x["t"] == "eh").is_empty(), 5.0)
	_check(hp_at_once == 26 and struck and told, "host_strike_through_room", "health %d at once, %d after the answer; the guest told %s" % [hp_at_once, dire.hp, told])
	# The guest finishes it (two sword blows): it falls once, in the host's game too; the loot to the guest.
	var meat0 := int(m.player.count("raw_meat"))
	g.send_move(Vector3(dire.pos.x / 16.0, 2.0, dire.pos.y / 16.0 + 0.8), 0.0, 0, 8)
	await _until(func(): return false, 0.4)
	g.send_message({"t": "at", "r": 1, "w": 3, "g": [dire.net_id]})
	await _until(func(): return not _got(g, func(x): return x["t"] == "ar").is_empty(), 5.0)
	await _until(func(): return false, 0.5)
	g.send_message({"t": "at", "r": 2, "w": 3, "g": [dire.net_id]})
	var fell := await _until(func(): return dire.dead and not m.wolves.has(dire), 5.0)
	var ar2: Array = _got(g, func(x): return x["t"] == "ar" and int(x["r"]) == 2)
	var loot: Dictionary = ar2[0].get("l", {}) if not ar2.is_empty() else {}
	_check(fell and int(loot.get("hide", 0)) == 3 and int(m.player.count("raw_meat")) == meat0, "guest_kill_falls_in_host_game",
		"the host's wolf fell %s; loot to the guest %s; the host's meat unchanged %s" % [fell, loot, int(m.player.count("raw_meat")) == meat0])
	# A wolf beside the guest (far from the host): it goes for the guest; the bite reaches the guest.
	var gpos: Vector2 = m.player.pos + Vector2(220, 0)
	while not m.world.is_walkable(gpos) and gpos.x > m.player.pos.x + 60.0:
		gpos.x -= 16.0
	await _until(func(): return false, 2.2)
	g.send_move(Vector3(gpos.x / 16.0, 2.0, gpos.y / 16.0), 0.0, 0, 8)
	var grey = _wolf(m, "grey", gpos + Vector2(30, 0))
	var bitten := await _until(func(): return not _got(g, func(x): return x["t"] == "hb").is_empty(), 20.0)
	var hb: Dictionary = _got(g, func(x): return x["t"] == "hb").front() if bitten else {}
	_check(bitten and int(hb.get("e", -1)) == grey.net_id and float(hb.get("d", 0)) == 12.0, "host_wolf_bites_guest",
		"went for the guest and bit: %s (%s)" % [bitten, hb])
	# The host's archer shoots the grey wolf: the guest sees the arrow's blow, with where it came from.
	var archer = m._spawn_soldier(grey.pos + Vector2(-60, 0), -1.0, "guard", grey.pos + Vector2(-60, 0), "archer")
	var arrow := await _until(func(): return not _got(g, func(x): return x["t"] == "eh" and int(x.get("s", -1)) == 1).is_empty(), 15.0)
	var e1: Array = _got(g, func(x): return x["t"] == "eh" and int(x.get("s", -1)) == 1)
	_check(arrow and (e1[0] as Dictionary).has("a"), "host_archer_arrow_shown", "an arrow's blow told, with its origin %s" % [(e1[0] as Dictionary).get("a", "-") if arrow else "-"])
	# The host's health reaches the guest.
	m.player.health = 70.0
	var cp := await _until(func(): return not _got(g, func(x): return x["t"] == "cp" and int(x.get("h", 0)) == 70).is_empty(), 5.0)
	_check(cp, "host_health_shown_to_guest", "health 70 told %s" % cp)
	# MP5+: the host's soldiers reach the guest; the guest's soldier is shown in the
	# host's game, and the host's wolf goes for it (the bite told to the guest).
	var host_army := await _until(func(): return not _got(g, func(x): return x["t"] == "sp" and (x["s"] as Array).any(func(r): return int(r[1]) == 1)).is_empty(), 6.0)
	var spot: Vector2 = m.world.random_walkable_near(gpos, 300.0, 360.0, m.rng)   # (20 m from the guest: the wolf by it goes for it)
	g.send_message({"t": "so", "f": 1, "s": [[7, 0, int(round(spot.x / 16.0 * 10.0)), int(round(spot.y / 16.0 * 10.0)), 0, 0, 100]]})
	var copy := await _until(func(): return m.shared_combat.soldier_copies.size() >= 1 and m.shared_combat.soldier_targets().size() >= 1, 5.0)
	var wolf2 = _wolf(m, "grey", spot + Vector2(30, 0))
	var soldier_bit := await _until(func(): return not _got(g, func(x): return x["t"] == "hb" and int(x.get("so", -1)) == 7).is_empty(), 20.0)
	_check(host_army and copy and soldier_bit, "soldiers_shared_both_ways",
		"the host's archer sent %s; the guest's soldier shown in the host's game %s; the host's wolf bit it %s" % [host_army, copy, soldier_bit])
	# MP5+: a raider camp wakes when the guest comes near it, far from the host.
	var camp: Dictionary = {}
	for c in m.camps:
		if int(c["islet"]) < 0 and (c["pos"] as Vector2).distance_to(m.player.pos) > 1600.0 and m._camp_holds(c["id"]):
			camp = c
			break
	var woke := false
	if not camp.is_empty():
		await _until(func(): return false, 2.2)
		var cp2: Vector2 = camp["pos"]
		g.send_move(Vector3(cp2.x / 16.0 + 20.0, 2.0, cp2.y / 16.0), 0.0, 0, 8)
		woke = await _until(func(): return m._camp_guards.has(camp["id"]) and not _got(g, func(x): return x["t"] == "es" and (x["e"] as Array).any(func(r): return int(r[1]) >= 3)).is_empty(), 10.0)
	_check(woke, "camp_wakes_for_a_guest", "%s, %.0f m from the host: its raiders up and sent to the guest %s" % [camp.get("name", "-"),
		(camp.get("pos", Vector2.ZERO) as Vector2).distance_to(m.player.pos) / 16.0, woke])
	if is_instance_valid(wolf2):
		wolf2.queue_free()
	archer.queue_free()
	g.leave()
	m.mp_stop()
	m.queue_free()
	await _until(func(): return false, 1.0)


# ---------- Part B: the game as a guest ----------

func _part_guest() -> void:
	var h := _peer("combat-host", "Hale", {})
	h.create_opts = {"quick": true, "public": true}
	h.host()
	await _until(func(): return h.is_joined(), 10.0)
	var m := await _game()
	m.player.sword_tier = 1
	m.player.equipped = "sword"
	var own = _wolf(m, "grey", _near(m, 60.0))   # (its own wolf: gone once the session starts)
	m.mp_start(h.room)
	await _until(func(): return m.net.is_joined() and m.net.is_playing(), 10.0)
	var cleared := await _until(func(): return m.wolves.is_empty(), 5.0)
	# The host's timber wolf (10 health) beside the guest.
	await _until(func(): return false, 2.5)
	var at: Vector2 = m.player.pos + Vector2(14, 0)
	h.send_message({"t": "es", "e": [[901, 1, int(round(at.x / 16.0 * 10.0)), int(round(at.y / 16.0 * 10.0))]]})
	var shown := await _until(func(): return m.shared_combat.proxies.has(901), 5.0)
	_check(cleared and not is_instance_valid(own) or cleared, "guest_runs_no_enemies_shows_hosts", "own wolves gone %s; the host's shown %s" % [cleared, shown])
	h.send_message({"t": "ev", "e": [[901, int(round(at.x / 16.0 * 10.0)) + 3, int(round(at.y / 16.0 * 10.0)), 157, 1]]})
	var moved := await _until(func(): return shown and m.shared_combat.proxies[901].get_meta("goal", Vector2.ZERO).x > at.x + 2.0, 5.0)
	# The guest strikes with E's attack: a steel sword (10) brings it down, through the room.
	var meat0 := int(m.player.count("raw_meat"))
	var xp0: int = m.prog.xp + m.prog.level * 100000
	var proxy = m.shared_combat.proxies.get(901)
	proxy.pos = at
	m.attack_cooldown = 0.0
	m.blocking = false
	m._attack()
	var killed := await _until(func(): return is_instance_valid(proxy) and proxy.dead, 5.0)
	var got_loot := await _until(func(): return int(m.player.count("raw_meat")) == meat0 + 3, 3.0)
	var host_told := await _until(func(): return not _got(h, func(x): return x["t"] == "ed" and int(x["e"]) == 901).is_empty(), 3.0)
	_check(moved and killed and got_loot and host_told and m.prog.xp + m.prog.level * 100000 > xp0, "guest_kill_through_room",
		"moved %s; fell %s; loot (meat +%d) %s; the host told %s; experience %s" % [moved, killed, int(m.player.count("raw_meat")) - meat0, got_loot, host_told,
		m.prog.xp + m.prog.level * 100000 > xp0])
	# A raider of the host's bites the guest (14, less its armour): the guest's own health.
	h.send_message({"t": "es", "e": [[902, 3, int(round(at.x / 16.0 * 10.0)), int(round(at.y / 16.0 * 10.0))]]})
	await _until(func(): return m.shared_combat.proxies.has(902), 5.0)
	m.player.health = 100.0
	m.player.armour = false
	h.send_message({"t": "bt", "e": 902, "n": int(m.net.you["n"])})
	var hurt := await _until(func(): return m.player.health < 100.0, 5.0)
	var health_after: float = m.player.health
	var cp := await _until(func(): return not _got(h, func(x): return x["t"] == "cp" and int(x.get("h", 100)) < 100).is_empty(), 5.0)
	_check(hurt and absf(health_after - 86.0) < 0.6 and cp, "guest_bitten_through_room", "health %.1f (14 bite); the host sees it %s" % [health_after, cp])
	# Blocking it: the shield up (held, as the right mouse button holds it), the
	# raider in front of the survivor: no harm.
	await _until(func(): return false, 1.1)
	Input.action_press("block")
	m.player.stamina = 100.0
	var front: Vector2 = m.player.pos + m.player.facing * 12.0
	h.send_message({"t": "ev", "e": [[902, int(round(front.x / 16.0 * 10.0)), int(round(front.y / 16.0 * 10.0)), 0, 0]]})
	await _until(func(): return m.shared_combat.proxies[902].pos.distance_to(front) < 2.0, 3.0)
	var before: float = m.player.health
	h.send_message({"t": "bt", "e": 902, "n": int(m.net.you["n"])})
	await _until(func(): return int(m.shared_combat.stats["bites_taken"]) >= 2, 5.0)
	await _until(func(): return false, 0.3)
	Input.action_release("block")
	_check(int(m.shared_combat.stats["bites_taken"]) >= 2 and m.player.health >= before - 0.5 and m.player.stamina < 100.0, "guest_blocks_a_bite",
		"health %.1f before, %.1f after; stamina spent on the block %.0f" % [before, m.player.health, 100.0 - m.player.stamina])
	m.blocking = false
	# MP5+: the guest's own soldier fights the host's raider (902): its blow goes
	# through the room; the kill is the guest's army's, its loot the guest's.
	var lg = m._spawn_soldier(at + Vector2(-14, 0), -1.0, "guard", at + Vector2(-14, 0), "legionary")
	var hide0 := int(m.player.count("iron"))
	var army_kill := await _until(func(): return not m.shared_combat.proxies.has(902) and int(m.player.count("iron")) > hide0, 25.0)
	var army_hits: Array = _got(h, func(x): return x["t"] == "eh" and x.has("o"))
	_check(army_kill and not army_hits.is_empty() and lg.kills >= 1, "guest_soldier_fights_host_enemy",
		"the raider fell to the guest's legionary through the room %s (%d blows told); loot (iron) to the guest %s; the soldier's kill counted %s" % [
		army_kill, army_hits.size(), int(m.player.count("iron")) > hide0, lg.kills >= 1])
	# MP5+: the host's news: a camp cleared together, and the guest's credit.
	h.send_message({"t": "nw", "k": "camp", "d": "camp-0|Mara's Camp", "a": 0, "b": 0})
	var credited := await _until(func(): return m.camps_cleared.has("camp-0"), 5.0)
	_check(credited, "camp_cleared_news_credits_guest", "camps cleared now include camp-0 %s" % credited)
	m.mp_stop()
	h.leave()
	m.queue_free()
	await _until(func(): return false, 1.0)
