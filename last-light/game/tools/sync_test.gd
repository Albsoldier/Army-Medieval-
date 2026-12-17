## MP2 (MULTIPLAYER_MP2_PLAYER_SYNCHRONIZATION.md): player synchronization.
##   godot --headless --script res://tools/sync_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
## Part 1, no network (a stand-in connection with a clock the test sets): a
## remote player walking at 6 m/s, updates at 12 Hz arriving with 20-80 ms of
## jitter, 10 % lost and some out of order. Checks how far the drawn character
## is from where it really was, that it never jumps during normal walking, that
## a teleport is a jump (not a walk), that it stops where it stopped, turns
## smoothly, and that late updates are ignored.
## Part 2, real rooms on a local room server: 2, 4 and 8 players, each a real
## NetClient with remote_players.gd and a stand-in survivor walking its own
## circle: everyone sees everyone else, close to where they are, running; then
## all stop: idle, where they stopped. Then, with 3 players: a newcomer sees
## people who are standing still; a dropped connection removes the player and
## the reconnect brings exactly one back; a jump; a refused move isn't shown;
## leaving removes the player.
## PE1 step 2: two players with different looks (armour, helmet, colours) each
## see the other's; a newcomer sees both; a look with values out of range is
## refused by the room and changes nothing.
## Prints SYNC_TEST <name> PASS|FAIL <detail>, then SYNC_TEST_DONE <passed>/<total>.
extends SceneTree

const Api = preload("res://scripts/api.gd")
const NetClient = preload("res://scripts/net_client.gd")
const RemotePlayers = preload("res://scripts/remote_players.gd")
const Fake = preload("res://tools/sync_fake.gd")
const Appearance = preload("res://scripts/character_appearance.gd")

var passed := 0
var total := 0
var results := {}


func _initialize() -> void:
	create_timer(900.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check(ok: bool, name: String, detail := "") -> void:
	total += 1
	if ok:
		passed += 1
	print("SYNC_TEST %s %s %s" % [name, "PASS" if ok else "FAIL", detail])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _until(cond: Callable, seconds: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		if cond.call():
			return true
		await process_frame
	return cond.call()


func _run() -> void:
	await _offline()
	var probe: Api = Api.new()
	root.add_child(probe)
	var online: bool = probe.is_online() and probe.mp_dev
	probe.queue_free()
	if online:
		for n in [2, 4, 8]:
			await _room(n)
		await _events()
		await _looks()
	else:
		print("SYNC_TEST_SKIPPED part 2 needs --api=http://127.0.0.1:PORT --mpdev=1 and a local room server")
	print("SYNC_TEST_RESULTS " + JSON.stringify(results))
	print("SYNC_TEST_DONE %d/%d" % [passed, total])
	quit(0 if passed == total else 1)


# ---------- Part 1: interpolation, no network ----------

func _pct(xs: Array, q: float) -> float:
	if xs.is_empty():
		return -1.0
	var s := xs.duplicate()
	s.sort()
	return float(s[mini(s.size() - 1, int(q * (s.size() - 1)))])


func _offline() -> void:
	var net = Fake.new()
	root.add_child(net)
	net.members = [{"id": "a", "name": "Wren", "n": 2, "away": false}]
	var mgr = RemotePlayers.new()
	root.add_child(mgr)
	mgr.attach(net, null, null)
	mgr.set_process(false)   # (frames driven by hand, on the test's clock)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261211
	var speed := 6.0
	var start := Vector3(500, 3, 500)
	var truth := func(t_ms: float) -> Vector3:
		return start + Vector3(speed * t_ms / 1000.0, 0, 0)
	# The updates, as the room would stamp them, and when each reaches us.
	var inbox: Array = []
	var q := 0
	var lost := 0
	for i in int(8.0 * 12):
		var sent_t := i * 1000.0 / 12.0
		q += 1
		if rng.randf() < 0.10:
			lost += 1
			continue
		var st := sent_t + rng.randf_range(5.0, 40.0)            # the sender's leg
		var arrive := st + rng.randf_range(20.0, 190.0)           # ours (wide enough to reorder some)
		var yaw := PI / 2 + 0.4 * sin(sent_t / 900.0)             # a gentle weave
		inbox.append({"arrive": arrive, "m": {"n": 2, "p": [truth.call(sent_t).x, 3.0, 500.0], "y": yaw, "s": 2, "f": 1 << 8, "q": q, "st": st}})
	inbox.sort_custom(func(a, b): return a["arrive"] < b["arrive"])
	var out_of_order := 0
	var last_st := -1.0
	for e in inbox:
		if float(e["m"]["st"]) < last_st:
			out_of_order += 1
		last_st = maxf(last_st, float(e["m"]["st"]))
	var errs: Array = []
	var steps: Array = []
	var yaws: Array = []
	var prev := Vector3.INF
	var prev_yaw := INF
	var t := 0.0
	var dt := 1000.0 / 60.0
	var anims := {}
	while t < 8000.0:
		t += dt
		net.clock_ms = t
		while not inbox.is_empty() and float(inbox[0]["arrive"]) <= t:
			net.player_moved.emit(inbox.pop_front()["m"])
		mgr._process(dt / 1000.0)
		if not mgr.remotes.has(2):
			continue
		var body = mgr.remotes[2]["node"]
		var rt: float = t - mgr.delay_ms
		if rt > 300.0 and rt < 7600.0:
			errs.append(body.remote_point.distance_to(truth.call(rt)))
			if prev != Vector3.INF:
				steps.append(body.remote_point.distance_to(prev))
			var yaw := atan2(body.facing.x, body.facing.y)
			if prev_yaw != INF:
				yaws.append(absf(angle_difference(prev_yaw, yaw)))
			prev_yaw = yaw
			anims[body.remote_anim] = true
		prev = body.remote_point
	var expected_step := speed * dt / 1000.0
	results["interp_error_m"] = {"p50": snappedf(_pct(errs, 0.5), 0.001), "p95": snappedf(_pct(errs, 0.95), 0.001), "max": snappedf(_pct(errs, 1.0), 0.001)}
	results["frame_step_m"] = {"expected": snappedf(expected_step, 0.001), "max": snappedf(_pct(steps, 1.0), 0.001)}
	results["offline_conditions"] = {"updates": q, "lost": lost, "out_of_order": out_of_order, "delay_settled_ms": snappedf(mgr.delay_ms, 1.0)}
	_check(mgr.remotes.size() == 1 and _pct(errs, 0.95) < 0.35 and _pct(errs, 1.0) < 1.0, "interpolation_close",
		"error vs the true path p50 %.3f m, p95 %.3f m, max %.3f m (%d updates, %d lost, %d out of order)" % [
		_pct(errs, 0.5), _pct(errs, 0.95), _pct(errs, 1.0), q, lost, out_of_order])
	_check(_pct(steps, 1.0) < expected_step * 3.0, "no_jumps_while_walking",
		"largest frame step %.3f m (a frame's walk is %.3f m)" % [_pct(steps, 1.0), expected_step])
	_check(_pct(yaws, 1.0) < 0.1 and anims.has("run"), "smooth_turning_and_run_clip",
		"largest turn in a frame %.3f rad; clips %s" % [_pct(yaws, 1.0), anims.keys()])
	_check(int(mgr.stats["late_dropped"]) == out_of_order, "late_updates_ignored",
		"%d late dropped, %d out of order" % [mgr.stats["late_dropped"], out_of_order])

	# A teleport: the next update 200 m away, flagged. The character must not walk there.
	var body = mgr.remotes[2]["node"]
	var before: Vector3 = body.remote_point
	q += 1
	var tp_st := t + 10.0
	net.player_moved.emit({"n": 2, "p": [before.x + 200.0, 3.0, 500.0], "y": 0.0, "s": 0, "f": 8, "q": q, "st": tp_st})
	var between := 0
	for i in 60:
		t += dt
		net.clock_ms = t
		mgr._process(dt / 1000.0)
		var x: float = body.remote_point.x
		if x > before.x + 2.0 and x < before.x + 198.0:
			between += 1
	_check(between == 0 and absf(body.remote_point.x - (before.x + 200.0)) < 0.01, "teleport_is_a_jump",
		"frames drawn in between %d; now at +%.1f m" % [between, body.remote_point.x - before.x])
	# Stopping: one idle update; the character stays exactly there, idle (no drift).
	q += 1
	var stop_x: float = body.remote_point.x + 1.0
	net.player_moved.emit({"n": 2, "p": [stop_x, 3.0, 500.0], "y": 0.0, "s": 0, "f": 0, "q": q, "st": t + 20.0})
	for i in 120:
		t += dt
		net.clock_ms = t
		mgr._process(dt / 1000.0)
	_check(absf(body.remote_point.x - stop_x) < 0.01 and body.remote_anim == "idle", "stops_where_stopped_idle",
		"%.3f m from the stop, clip %s" % [absf(body.remote_point.x - stop_x), body.remote_anim])
	# A jump on the spot (Space): the sender's position rises and falls (player.gd's
	# arc, sent 12 times a second like any move). Drawn rising and falling
	# smoothly, never snapped, and back on the ground where it started.
	var PlayerScript = load("res://scripts/player.gd")
	var ground_y: float = body.remote_point.y
	var jt0 := t + 20.0
	for i in 10:
		var js := i / 12.0
		var h := maxf(PlayerScript.JUMP_SPEED * js - 0.5 * PlayerScript.GRAVITY * js * js, 0.0)
		q += 1
		net.player_moved.emit({"n": 2, "p": [stop_x, ground_y + h, 500.0], "y": 0.0, "s": 0, "f": 0, "q": q, "st": jt0 + js * 1000.0})
	var j_top := 0.0
	var j_step := 0.0
	var j_prev: float = body.remote_point.y
	for i in 90:
		t += dt
		net.clock_ms = t
		mgr._process(dt / 1000.0)
		body.tick_visuals(dt / 1000.0)
		j_top = maxf(j_top, body.remote_point.y - ground_y)
		j_step = maxf(j_step, absf(body.remote_point.y - j_prev))
		j_prev = body.remote_point.y
	results["remote_jump"] = {"top_m": snappedf(j_top, 0.01), "largest_frame_step_m": snappedf(j_step, 0.001)}
	_check(j_top > 0.5 and j_top < 0.7 and j_step < 0.15 and absf(body.remote_point.y - ground_y) < 0.01
		and absf(body.position.y - body.remote_point.y) < 0.001 and absf(body.remote_point.x - stop_x) < 0.01,
		"remote_jump_rises_and_lands", "up %.2f m, largest step in a frame %.3f m, back on the ground %s" % [j_top, j_step, absf(body.remote_point.y - ground_y) < 0.01])
	# Their look (appearance, gear tiers, horse coat), then on horseback with a sword.
	net.look_received.emit({"n": 2, "a": [0, 3, 1, 0], "g": [2, 1, 1, 0], "h": 2})
	var flags := 2 | (4 << 8) | 64   # riding, holding the sword, armour on
	for k in 3:
		q += 1
		net.player_moved.emit({"n": 2, "p": [stop_x + k * 0.5, 3.0, 500.0], "y": 0.0, "s": 2, "f": flags, "q": q, "st": t + 30.0 + k * 80.0})
	for i in 40:
		t += dt
		net.clock_ms = t
		mgr._process(dt / 1000.0)
	_check(body.riding and body.get("_mount") != null and body.equipped == "sword" and body.sword_tier == 1 and body.armour_tier == 1 and body.shield_tier == 0,
		"look_gear_and_horse", "riding %s, held %s, sword tier %d, armour tier %d, shield tier %d" % [body.riding, body.equipped, body.sword_tier, body.armour_tier, body.shield_tier])
	# Afloat in a galley: the galley under them, with them at its helm; ashore again: gone.
	q += 1
	net.player_moved.emit({"n": 2, "p": [500.0, 0.9, 20.0], "y": 0.5, "s": 0, "f": 4 | 2048 | 8, "q": q, "st": t + 20.0})
	for i in 40:
		t += dt
		net.clock_ms = t
		mgr._process(dt / 1000.0)
	var boat = mgr.remotes[2].get("boat")
	var helm_ok := false
	if boat != null:
		var at_helm: Vector3 = Vector3(boat.pos.x / 16.0, 0, boat.pos.y / 16.0) + Basis(Vector3.UP, 0.5) * boat.helm_point()
		helm_ok = Vector2(at_helm.x, at_helm.z).distance_to(Vector2(body.remote_point.x, body.remote_point.z)) < 0.05
	_check(boat != null and boat.kind == "galley" and body.on_boat and not body.riding and helm_ok, "galley_under_them_at_helm",
		"boat %s, kind %s, standing at the helm %s" % [boat != null, boat.kind if boat != null else "-", helm_ok])
	q += 1
	net.player_moved.emit({"n": 2, "p": [stop_x, 3.0, 500.0], "y": 0.0, "s": 0, "f": 8, "q": q, "st": t + 20.0})
	for i in 40:
		t += dt
		net.clock_ms = t
		mgr._process(dt / 1000.0)
	_check(mgr.remotes[2].get("boat") == null and not body.on_boat, "boat_gone_ashore", "boat %s" % mgr.remotes[2].get("boat"))
	# Lost connection: removed, nothing left over.
	net.presence.emit("away", {"id": "a", "name": "Wren", "n": 2}, [])
	await _frames(2)
	_check(mgr.remotes.is_empty() and mgr.get_child_count() == 0, "removed_on_disconnect",
		"remotes %d, nodes left %d" % [mgr.remotes.size(), mgr.get_child_count()])
	mgr.queue_free()
	net.queue_free()
	await _frames(2)


# ---------- Part 2: real rooms ----------

class Peer:
	var api: Node
	var net: Node
	var mgr: Node
	var me: Node3D     # the stand-in survivor
	var center: Vector3
	var phase: float


func _peer(i: int, tag: String) -> Peer:
	var p := Peer.new()
	p.api = Api.new()
	root.add_child(p.api)
	p.api.player_id = "sync-%s-%d" % [tag, i]
	p.api.player_name = "P%d" % i
	p.net = NetClient.new()
	root.add_child(p.net)
	p.net.attach_api(p.api)
	p.me = Fake.new()
	root.add_child(p.me)
	p.center = Vector3(500.0 + i * 4.0, 3.0, 500.0)
	p.phase = i * 0.7
	p.me.position = p.center + Vector3(5.0, 0, 0)
	p.mgr = RemotePlayers.new()
	root.add_child(p.mgr)
	p.mgr.attach(p.net, null, p.me)
	return p


func _drop(p: Peer) -> void:
	if p.net.state != NetClient.State.CLOSED and p.net.state != NetClient.State.IDLE:
		p.net.leave()
	for x in [p.mgr, p.net, p.me, p.api]:
		x.queue_free()


## Each walks its circle (radius 5 m, 6 m/s); remembers where it was when.
func _walk(peers: Array, seconds: float, track: Dictionary) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		var now := Time.get_ticks_msec()
		for p in peers:
			var a: float = p.phase + (now - t0) / 1000.0 * 1.2
			p.me.position = p.center + Vector3(cos(a) * 5.0, 0, sin(a) * 5.0)
			p.me.facing = Vector2(-sin(a), cos(a))
			p.me._moving_last = true
			var seat: int = p.net.you.get("n", 0)
			if not track.has(seat):
				track[seat] = []
			track[seat].append([now, p.me.position])
		await process_frame


## Where seat `seat` was at local time `at_ms` (from the track).
func _was(track: Dictionary, seat: int, at_ms: float) -> Vector3:
	var best: Vector3 = Vector3.INF
	var bd := INF
	for e in track.get(seat, []):
		var d := absf(float(e[0]) - at_ms)
		if d < bd:
			bd = d
			best = e[1]
	return best


func _room(n: int) -> void:
	var peers: Array = []
	for i in n:
		peers.append(_peer(i, "r%d" % n))
	peers[0].net.create_opts = {"quick": true, "public": true}
	peers[0].net.host()
	var ok := await _until(func(): return peers[0].net.is_joined(), 10.0)
	for i in range(1, n):
		peers[i].net.join(peers[0].net.room)
	ok = ok and await _until(func():
		for p in peers:
			if not p.net.is_joined():
				return false
		return true, 20.0)
	var track := {}
	var sent0 := []
	for p in peers:
		sent0.append([p.net.stats["bytes_sent"], p.net.stats["bytes_received"], p.net.stats["mv_sent"], p.net.stats["pm_received"]])
	var t0 := Time.get_ticks_msec()
	await _walk(peers, 6.0, track)
	var secs := (Time.get_ticks_msec() - t0) / 1000.0
	# Everyone sees everyone else, near where they were ~INTERP_DELAY ago.
	var all_seen := true
	var errs: Array = []
	var anims := {}
	var now := Time.get_ticks_msec()
	for p in peers:
		if p.mgr.remote_count() != n - 1:
			all_seen = false
		for seat in p.mgr.remotes:
			var body = p.mgr.remotes[seat]["node"]
			var was := _was(track, seat, now - p.mgr.delay_ms - p.net.stats["rtt_ms"] / 2.0)
			if was != Vector3.INF:
				errs.append(body.remote_point.distance_to(was))
			anims[body.remote_anim] = true
	var up := 0.0
	var down := 0.0
	var mv_hz := 0.0
	var pm_hz := 0.0
	for i in n:
		var st: Dictionary = peers[i].net.stats
		up += (st["bytes_sent"] - sent0[i][0]) / secs
		down += (st["bytes_received"] - sent0[i][1]) / secs
		mv_hz += (st["mv_sent"] - sent0[i][2]) / secs
		pm_hz += (st["pm_received"] - sent0[i][3]) / secs
	results["room_%d" % n] = {"seconds": snappedf(secs, 0.1), "per_player_up_B_s": int(up / n), "per_player_down_B_s": int(down / n),
		"moves_sent_per_s": snappedf(mv_hz / n, 0.1), "delay_ms": snappedf(peers[0].mgr.delay_ms, 1.0), "moves_received_per_s": snappedf(pm_hz / n, 0.1),
		"position_error_m": {"p50": snappedf(_pct(errs, 0.5), 0.01), "p95": snappedf(_pct(errs, 0.95), 0.01), "max": snappedf(_pct(errs, 1.0), 0.01)}}
	_check(ok and all_seen and _pct(errs, 0.95) < 1.2 and anims.keys() == ["run"], "room_%d_players_see_each_other_moving" % n,
		"joined %s; each sees %d others: %s; error p50 %.2f m p95 %.2f m; clips %s; %.1f moves/s sent each, %.1f received" % [
		ok, n - 1, all_seen, _pct(errs, 0.5), _pct(errs, 0.95), anims.keys(), mv_hz / n, pm_hz / n])
	# All stop: idle, where they stopped.
	for p in peers:
		p.me._moving_last = false
	await _until(func(): return false, 1.2)
	var still := true
	var worst := 0.0
	for p in peers:
		for seat in p.mgr.remotes:
			var body = p.mgr.remotes[seat]["node"]
			var real: Vector3 = peers.filter(func(x): return int(x.net.you.get("n", 0)) == seat)[0].me.position
			worst = maxf(worst, body.remote_point.distance_to(real))
			if body.remote_anim != "idle":
				still = false
	_check(still and worst < 0.05, "room_%d_stop_idle_in_place" % n, "worst %.3f m from where they stopped; all idle %s" % [worst, still])
	# Nothing sent while standing still.
	var before: int = peers[0].net.stats["mv_sent"]
	await _until(func(): return false, 1.0)
	_check(int(peers[0].net.stats["mv_sent"]) == before, "room_%d_quiet_when_still" % n, "sent while still: %d" % (int(peers[0].net.stats["mv_sent"]) - before))
	for p in peers:
		_drop(p)
	await _until(func(): return false, 1.0)


func _events() -> void:
	var a := _peer(0, "ev")
	var b := _peer(1, "ev")
	a.net.create_opts = {"quick": true, "public": true}
	a.net.host()
	await _until(func(): return a.net.is_joined(), 10.0)
	b.net.join(a.net.room)
	await _until(func(): return b.net.is_joined() and a.mgr.remote_count() == 1 and b.mgr.remote_count() == 1, 10.0)
	# Both standing still (they sent their place on joining). A newcomer sees them.
	var c := _peer(2, "ev")
	c.net.join(a.net.room)
	var ok := await _until(func(): return c.net.is_joined() and c.mgr.remote_count() == 2, 10.0)
	var at_a: Vector3 = c.mgr.remotes[int(a.net.you["n"])]["node"].remote_point if ok else Vector3.INF
	_check(ok and at_a.distance_to(a.me.position) < 0.05, "newcomer_sees_players_standing_still",
		"sees %d; Ann %.3f m from where she stands" % [c.mgr.remote_count(), at_a.distance_to(a.me.position) if ok else -1.0])
	# B's connection drops; A and C remove B; B reconnects and is shown once again.
	var bseat: int = int(b.net.you["n"])
	b.net.simulate_network_drop()
	var gone := await _until(func(): return not a.mgr.remotes.has(bseat) and not c.mgr.remotes.has(bseat), 10.0)
	var back := await _until(func(): return b.net.is_joined() and a.mgr.remotes.has(bseat) and c.mgr.remotes.has(bseat), 20.0)
	var nodes := 0
	for ch in a.mgr.get_children():
		if not ch.is_queued_for_deletion():
			nodes += 1
	_check(gone and back and a.mgr.remote_count() == 2 and nodes == 2 and int(b.net.you["n"]) == bseat, "reconnect_no_duplicates",
		"removed %s, back %s, Ann sees %d (nodes %d), same seat %s" % [gone, back, a.mgr.remote_count(), nodes, int(b.net.you["n"]) == bseat])
	# A jump (a respawn far away): the others see A there, not walking.
	a.me.position = Vector3(300, 3, 310)
	var jumped := await _until(func(): return b.mgr.remotes[int(a.net.you["n"])]["node"].remote_point.distance_to(a.me.position) < 0.05, 5.0)
	_check(jumped, "teleport_seen", "B sees A at the new place: %s" % jumped)
	# A move the room refuses (too far, no jump flag, sent by hand) isn't shown.
	var shown_before: Vector3 = b.mgr.remotes[int(a.net.you["n"])]["node"].remote_point
	a.net.send_move(Vector3(900, 3, 900), 0.0, 2, 0)
	await _until(func(): return int(a.net.stats["mv_refused"]) > 0, 5.0)
	await _until(func(): return false, 0.5)
	var shown: Vector3 = b.mgr.remotes[int(a.net.you["n"])]["node"].remote_point
	_check(int(a.net.stats["mv_refused"]) >= 1 and shown.distance_to(shown_before) < 0.05, "refused_move_not_shown",
		"refused %d; B's view moved %.2f m" % [a.net.stats["mv_refused"], shown.distance_to(shown_before)])
	# C leaves: removed everywhere.
	var cseat: int = int(c.net.you["n"])
	c.net.leave()
	var left := await _until(func(): return not a.mgr.remotes.has(cseat) and not b.mgr.remotes.has(cseat), 10.0)
	_check(left, "leave_removes_player", "removed for Ann and Bram: %s" % left)
	for p in [a, b, c]:
		_drop(p)
	await _until(func(): return false, 0.5)


## PE1 step 2: looks through a real room. (Every peer here shares one game's
## Player.appearance, so A and B send theirs by hand, as the game would.)
func _looks() -> void:
	var a := _peer(0, "lk")
	var b := _peer(1, "lk")
	a.net.create_opts = {"quick": true, "public": true}
	a.net.host()
	await _until(func(): return a.net.is_joined(), 10.0)
	b.net.join(a.net.room)
	await _until(func(): return b.net.is_joined() and a.mgr.remote_count() == 1 and b.mgr.remote_count() == 1, 10.0)
	var knight := Appearance.clean({"armour": "plate", "headgear": "closed_helm", "clothing": "royal_blue", "accent": "gold", "heraldry": "crimson", "hair": "cropped", "beard": false, "hair_colour": "black"})
	var ranger := Appearance.clean({"armour": "leather", "headgear": "hood", "clothing": "earth", "accent": "brass", "heraldry": "none", "hair": "long", "hair_colour": "auburn", "skin": 3})
	await _until(func(): return false, 1.5)   # (after their own first look went out)
	for pair in [[a, knight], [b, ranger]]:
		var w := Appearance.to_wire(pair[1])
		pair[0].net.send_message({"t": "lk", "a": w["a"], "g": [0, 0, 0, 0], "h": 0, "c": w["c"]})
	var an := int(a.net.you["n"])
	var bn := int(b.net.you["n"])
	var seen := await _until(func(): return _look_of(b, an) == knight and _look_of(a, bn) == ranger, 10.0)
	_check(seen and knight != ranger, "looks_two_players_differ",
		"B sees A as %s; A sees B as %s" % [_look_of(b, an).get("armour"), _look_of(a, bn).get("armour")])
	var c := _peer(2, "lk")
	c.net.join(a.net.room)
	var late := await _until(func(): return c.net.is_joined() and _look_of(c, an) == knight and _look_of(c, bn) == ranger, 10.0)
	_check(late, "looks_late_joiner", "C sees A %s and B %s" % [_look_of(c, an).get("headgear"), _look_of(c, bn).get("headgear")])
	var errs: int = (a.net.stats["errors"] as Array).size()
	var bad := Appearance.to_wire(knight)
	var cbad: Array = (bad["c"] as Array).duplicate()
	cbad[0] = 99
	a.net.send_message({"t": "lk", "a": bad["a"], "g": [0, 0, 0, 0], "h": 0, "c": cbad})
	a.net.send_message({"t": "lk", "a": bad["a"], "g": [0, 0, 0, 0], "h": 0, "c": ["res://evil.tscn", 0, 0, 0, 0, 0, 0, 0]})
	var refused := await _until(func(): return (a.net.stats["errors"] as Array).size() >= errs + 2, 5.0)
	await _until(func(): return false, 0.5)
	_check(refused and _look_of(b, an) == knight and _look_of(c, an) == knight, "looks_invalid_refused",
		"errors +%d %s; B still sees %s" % [(a.net.stats["errors"] as Array).size() - errs, (a.net.stats["errors"] as Array).slice(errs), _look_of(b, an).get("armour")])
	for p in [a, b, c]:
		_drop(p)
	await _until(func(): return false, 0.5)


func _look_of(p: Peer, n: int) -> Dictionary:
	if not p.mgr.remotes.has(n):
		return {}
	var body = p.mgr.remotes[n]["node"]
	return body.look if body.get("look") is Dictionary else {}
