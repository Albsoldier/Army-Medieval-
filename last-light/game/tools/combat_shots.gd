## Phase 9A: melee combat in the game, frame by frame, through the game's own
## functions: the player's three sword cuts, the guard stance near an enemy,
## blocking, a spear thrust, the first-person cuts, a line of legionaries and
## centurions fighting, raiders on guard and flinching. Each sequence is a strip
## of frames (a "recording"). Then the cost: frame time and draw calls with
## forty soldiers in the fight. With --combatAnimations=0, the same before.
## Phase 9B adds the spear and shield sequences; --only=name,name runs just those.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/combat_shots.gd [-- --combatAnimations=0]
## Images go to $SHOT_DIR. Prints COMBAT_ALIGN (blade on the hand, per frame),
## COMBAT_PERF and COMBAT_VALUES (damage, cooldowns, hits: compared between modes).
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Wolf = preload("res://scripts/wolf.gd")

var main: Node
var bench
var _dir := ""
var _start := Vector2.ZERO
var _spot := Vector2.ZERO   # Phase 9B: in the open, for the close-ups of soldiers


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("combat_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3000.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	for i in 5:
		await process_frame
	main.bench_mode = true
	main.rng.seed = 20261205
	bench = PerfBench.new()
	bench.main = main
	_clear()
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	_start = main.player.pos
	_spot = _start + Vector2(0, 30)
	var p = main.player
	p.sword_tier = 1
	p.has_spear = true
	p.spear_tier = 1
	p.equipped = "sword"
	root.get_window().size = Vector2i(960, 720)
	for i in 4:
		await process_frame
	main.zoom = 0.6
	main.hud._help.visible = false
	print("COMBAT_BAKE_MS ", main.CombatAnims.bake_ms)
	await _values()
	if OS.get_cmdline_user_args().has("--perf-only"):
		await _perf()
		print("COMBAT_DONE")
		quit(0)
		return
	await _sequence("cuts", _cuts)
	await _sequence("stance", _stance)
	await _sequence("block", _block)
	await _sequence("spear", _spear)
	await _sequence("first_person", _first_person)
	await _sequence("soldiers", _soldiers)
	await _sequence("raiders", _raiders)
	# Phase 9B: the spear and shield (with --spearShieldAnimations=0, as in 9A).
	await _sequence("spear_block", _spear_block)
	await _sequence("legionary_duel", _legionary_duel)
	await _sequence("shield_hit", _shield_hit)
	await _sequence("shield_wall", _shield_wall)
	await _sequence("raise_lower", _raise_lower)
	await _perf()
	print("COMBAT_DONE")
	quit(0)


func _clear() -> void:
	for w in main.wolves.duplicate():
		w.queue_free()
	main.wolves.clear()


func _wolf(at: Vector2, frozen := true) -> Node:
	var wolf = Wolf.new()
	wolf.world = main.world
	wolf.pos = at
	main.entities.add_child(wolf)
	main.wolves.append(wolf)
	if frozen:
		wolf.speed = 0.0
		wolf.hp = 100000
		wolf.set_meta("pin", at)   # held where it stands (blows still knock it: undone each frame)
	return wolf


func _frame(frames: Array) -> void:
	main.clock = main.DAY_LENGTH * 0.32
	await RenderingServer.frame_post_draw
	frames.append(root.get_texture().get_image())


## Runs `fn` (which appends frames), then saves them as one strip.
func _sequence(name: String, fn: Callable) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only=") and not name in a.trim_prefix("--only=").split(","):
			return   # (--only=a,b: just those sequences)
	var frames := []
	await fn.call(frames)
	if frames.is_empty():
		return
	# Each frame cropped to the middle of the screen, where the fight is (full detail).
	var full_w: int = frames[0].get_width()
	var full_h: int = frames[0].get_height()
	var whole := name == "first_person"   # (the blade is at the screen's edge: keep the whole frame)
	var w: int = full_w if whole else full_w / 2
	var h: int = full_h if whole else full_h / 2
	var cols := mini(frames.size(), 6)
	var rows := int(ceil(frames.size() / float(cols)))
	var strip := Image.create((w / 2 if whole else w) * cols, (h / 2 if whole else h) * rows, false, Image.FORMAT_RGBA8)
	for i in frames.size():
		var f: Image = frames[i]
		f.convert(Image.FORMAT_RGBA8)
		if whole:
			f.resize(w / 2, h / 2, Image.INTERPOLATE_BILINEAR)
			strip.blit_rect(f, Rect2i(0, 0, w / 2, h / 2), Vector2i((i % cols) * w / 2, (i / cols) * h / 2))
		else:
			strip.blit_rect(f, Rect2i(full_w / 4, full_h / 4 - full_h / 12, w, h), Vector2i((i % cols) * w, (i / cols) * h))
	strip.save_png(_dir.path_join(name + ".png"))
	print("COMBAT_SEQ ", name, " frames ", frames.size())
	_clear()
	Input.action_release("block")
	main.player._body._oneshot = 0.0
	for i in 4:
		await process_frame


## Frames every `step` seconds of game time for `seconds` (the game runs as usual).
func _film(frames: Array, seconds: float, step: float) -> void:
	var t := 0.0
	var next := 0.0
	while t < seconds:
		var t0 := Time.get_ticks_msec()
		for w in main.wolves:
			if is_instance_valid(w) and w.has_meta("pin"):
				w.pos = w.get_meta("pin")
				w.knock = Vector2.ZERO
		for sd in main.soldiers:
			if sd.has_meta("pin"):
				sd.pos = sd.get_meta("pin")   # (a close-up keeps them where they were put)
		await process_frame
		t += maxf((Time.get_ticks_msec() - t0) / 1000.0, 0.001)
		if t >= next:
			next += step
			await _frame(frames)
			_align_check()


func _cuts(frames: Array) -> void:
	var p = main.player
	bench._go(_start)
	p.facing = Vector2.UP
	main.cam_yaw = deg_to_rad(-35.0)
	p.equipped = "sword"
	for k in 3:
		p._body._oneshot = 0.0
		main.attack_cooldown = 0.0
		main._attack()
		await _film(frames, 0.66, 0.11)


func _stance(frames: Array) -> void:
	var p = main.player
	bench._go(_start)
	p.facing = Vector2.UP
	_wolf(_start + Vector2(0, -70))
	for i in 10:
		await process_frame
	await _film(frames, 1.2, 0.4)
	p.equipped = "hands"
	await _film(frames, 0.8, 0.4)
	p.equipped = "sword"


func _block(frames: Array) -> void:
	var p = main.player
	bench._go(_start)
	p.facing = Vector2.UP
	Input.action_press("block")
	for i in 8:
		await process_frame
	await _film(frames, 0.9, 0.45)
	Input.action_release("block")


func _spear(frames: Array) -> void:
	var p = main.player
	_drop_soldiers()   # (no one standing in front)
	bench._go(_start)
	p.facing = Vector2.UP
	p.equipped = "spear"
	main.cam_yaw = deg_to_rad(-70.0)   # side on: the thrust along the view
	for i in 10:
		await process_frame
	for k in 2:
		p._body._oneshot = 0.0
		main.attack_cooldown = 0.0
		main._attack()
		await _film(frames, 0.6, 0.15)
	p.equipped = "sword"
	main.cam_yaw = deg_to_rad(-35.0)


func _first_person(frames: Array) -> void:
	var p = main.player
	bench._go(_start)
	main.set_first_person(true, false)
	p.equipped = "sword"
	for k in 3:
		p._body._oneshot = 0.0
		main.attack_cooldown = 0.0
		main._attack()
		await _film(frames, 0.3, 0.1)
	main.set_first_person(false, false)


func _soldiers(frames: Array) -> void:
	bench._go(_start)
	while main.soldiers.size() < 8:
		bench._recruit(1, "legionary" if main.soldiers.size() % 4 != 3 else "centurion")
	for s in main.soldiers:
		s.pos = _start + Vector2(randf_range(-40, 40), randf_range(-10, 20))
	for i in 3:
		_wolf(_start + Vector2(-40 + i * 40, -60))
	main.cam_yaw = deg_to_rad(-20.0)
	for i in 6:
		await process_frame
	await _film(frames, 3.0, 0.25)


func _raiders(frames: Array) -> void:
	var p = main.player
	bench._go(_start)
	p.facing = Vector2.UP
	var r = main._spawn_raider("raider", _start + Vector2(0, -16))
	for i in 10:
		await process_frame
	await _film(frames, 0.5, 0.25)
	p._body._oneshot = 0.0
	main.attack_cooldown = 0.0
	main._attack()   # a blow: the raider flinches
	await _film(frames, 0.75, 0.15)


## Phase 9B: the player blocking with the spear (its haft across).
func _spear_block(frames: Array) -> void:
	var p = main.player
	_drop_soldiers()
	bench._go(_start)
	main.cam_yaw = deg_to_rad(-35.0)
	p.facing = Vector2.UP
	p.equipped = "spear"
	Input.action_press("block")
	for i in 8:
		await process_frame
	await _film(frames, 0.9, 0.45)
	Input.action_release("block")
	p.equipped = "sword"


## One legionary close up, side on, thrusting at a wolf: low, high, low.
func _one(kind: String, at: Vector2) -> Node:
	bench._recruit(1, kind)
	var s = main.soldiers[-1]
	s.pos = at
	s.mode = "hold"   # standing where put (a group of one)
	s.guard_point = at
	s.slot = 0
	s.group_size = 1
	s.order_facing = (_spot + Vector2(10, 6) - at).normalized()   # (holding soldiers face their order between blows)
	s.guard_point = at - (s._post(at, Vector2.UP) - at)   # its post: where it stands
	s.set_meta("pin", at)
	return s


func _legionary_duel(frames: Array) -> void:
	_stage()
	_one("legionary", _spot)
	_wolf(_spot + Vector2(10, 6))   # (the soldier turns to it: three-quarters to the camera)
	await _settle()
	await _film(frames, 3.0, 0.1)
	_drop_soldiers()


## A wolf's bite on a centurion: the blow taken on the shield.
func _shield_hit(frames: Array) -> void:
	_stage()
	var s = _one("centurion", _spot)
	_wolf(_spot + Vector2(10, 6))
	await _settle(s)
	for k in 2:
		s._body._oneshot = 0.0
		s.hurt(0.01)
		for i in 5:
			s._cooldown = 99.0
			await _film(frames, 0.1, 0.1)
	_drop_soldiers()


## A shield wall facing wolves (and the camera): square on, spears past the rims.
func _shield_wall(frames: Array) -> void:
	_stage()
	for i in 5:
		var s = _one("legionary" if i != 2 else "centurion", _spot + Vector2(-24 + i * 12, 0))
		s.formation = "shield wall"
		s.order_facing = Vector2.DOWN
		s.facing = Vector2.DOWN
	for i in 3:
		_wolf(_spot + Vector2(-18 + i * 18, 14))
	await _settle()
	await _film(frames, 2.4, 0.4)
	_drop_soldiers()


## Raising the shield as a wolf comes, lowering it when it has gone.
func _raise_lower(frames: Array) -> void:
	_stage()
	var s = _one("legionary", _spot)
	s.facing = Vector2(10, 6).normalized()
	await _settle()
	_wolf(_spot + Vector2(10, 6))
	for i in 8:
		s._cooldown = 99.0
		await _film(frames, 0.08, 0.08)
	_clear()
	await process_frame
	for i in 8:
		await _film(frames, 0.08, 0.08)
	_drop_soldiers()


## The camera on the soldiers (it follows the player: the player stands among
## them, unseen), and no one else's soldiers about.
func _stage() -> void:
	_drop_soldiers()
	bench._go(_spot + Vector2(-14, 12))   # (beside them, not shoving them aside)
	main.cam_yaw = 0.0
	main.player.facing = Vector2.UP
	main.player.visible = false
	main.zoom = 0.55   # (the closest the game zooms)


## The camera catching up with the player (and the soldier, `held`, not striking).
func _settle(held = null) -> void:
	for i in 40:
		if held:
			held._cooldown = 99.0
		_pin()
		await process_frame


func _drop_soldiers() -> void:
	main.player.visible = true
	main.zoom = 0.6
	for s in main.soldiers.duplicate():
		s.queue_free()
	main.soldiers.clear()


## The held wolves back where they were (blows knock them away).
func _pin() -> void:
	for w in main.wolves:
		if is_instance_valid(w) and w.has_meta("pin"):
			w.pos = w.get_meta("pin")
			w.knock = Vector2.ZERO
	for sd in main.soldiers:
		if sd.has_meta("pin"):
			sd.pos = sd.get_meta("pin")


## The blade on the hand: the sword's grip point against the hand bone, this frame.
func _align_check() -> void:
	var p = main.player
	if not p._sword.visible or main.first_person:
		return
	var sk: Skeleton3D = p._body.skeleton
	var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand_r"))
	var gap: float = p._sword.global_position.distance_to(hand.origin)
	print("COMBAT_ALIGN clip=%s align=%.2f grip_to_hand=%.3f m" % [p._body._current, p._align, gap])


## The game's numbers for the same blows, in either mode (feedback only from animation).
func _values() -> void:
	var p = main.player
	bench._go(_start)
	p.facing = Vector2.UP
	p.stamina = 100.0
	var out := {}
	for tool in ["sword", "spear"]:
		p.equipped = tool
		var wolf = _wolf(_start + Vector2(0, -16))
		wolf.hp = 100
		main.attack_cooldown = 0.0
		main._attack()
		out[tool] = {"damage": 100 - wolf.hp, "cooldown": snappedf(main.attack_cooldown, 0.001), "stamina": p.stamina}
		_clear()
	# A soldier's strike.
	bench._recruit(1, "legionary")
	var s = main.soldiers[-1]
	s.pos = _start + Vector2(30, 0)
	var w2 = _wolf(s.pos + Vector2(0, -10))
	w2.hp = 100
	s._cooldown = 0.0
	s.tick(0.016, p.pos, p.facing, main.wolves)
	out["legionary"] = {"damage": 100 - w2.hp, "cooldown": snappedf(s._cooldown, 0.001)}
	_clear()
	p.equipped = "sword"
	print("COMBAT_VALUES ", JSON.stringify(out))


func _perf() -> void:
	# Forty soldiers fighting a dozen (frozen) wolves near the player.
	bench._go(_start)
	while main.soldiers.size() < 40:
		bench._recruit(1, "legionary" if main.soldiers.size() % 5 != 4 else "centurion")
	for s in main.soldiers:
		s.pos = _start + Vector2(randf_range(-120, 120), randf_range(-60, 60))
	for i in 12:
		_wolf(_start + Vector2(randf_range(-120, 120), randf_range(-90, 90)))
	for i in 60:
		_pin()
		await process_frame
	var proc := []
	var dc := []
	for i in 120:
		_pin()
		await process_frame
		proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	proc.sort()
	dc.sort()
	var engaged := 0
	var guarding := 0
	for s in main.soldiers:
		if s._engaged:
			engaged += 1
		if str(s._body._current).begins_with("Combat_"):
			guarding += 1
	print("COMBAT_PERF ", JSON.stringify({"soldiers": main.soldiers.size(), "wolves": main.wolves.size(),
		"engaged": engaged, "in_combat_clips": guarding,
		"process_ms_median": snappedf(proc[proc.size() / 2], 0.01), "process_ms_p90": snappedf(proc[int(proc.size() * 0.9)], 0.01),
		"draw_calls_median": dc[dc.size() / 2], "bake_ms": snappedf(main.CombatAnims.bake_ms, 0.1)}))
