## Phase 12D (GRAPHICS_PHASE_12D_NEW_CONTENT_UNLOCKABLES.md): the Catalogue (U)
## with its previews, the new content in the world, and how locked content
## shows where it's made:
##   catalogue  fresh (everything locked), mid (two unlocked, one new),
##              late (everything unlocked); each entry's preview: the spear in
##              hand, the armour worn, the pitch torch lit, the beacon, the stew
##   world      you with the officer's spear and ember-forged armour; a beacon
##              lit at night beside a torch post
##   locked     the forge with the officer's spear and armour locked; the
##              build palette's beacon card locked
## Sizes: 1280x720 for everything, plus the Catalogue at 1920x1080, 1024x768,
## 844x390 (a phone) and 768x1024 (a tablet held upright).
## With --unlockables=0: no Catalogue; the forge and palette as before.
## Images go to $SHOT_DIR. Prints UNLOCK_LAYOUT, UNLOCK_PERF, UNLOCK_SHOTS_DONE.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Progression = preload("res://scripts/progression.gd")
const Unlocks = preload("res://scripts/unlocks.gd")
const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1024, 768), Vector2i(844, 390), Vector2i(768, 1024)]

var main: Node
var bench
var _dir := ""
var _spot := Vector2.ZERO


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("unlocks_shots")
	DirAccess.make_dir_recursive_absolute(_dir)
	create_timer(3600.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.get("hud") == null:
		print("UNLOCK_SHOTS_FAILED the game didn't load (a script error above)")
		quit(1)
		return
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	main.rng.seed = 20261211
	bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	_spot = spots["village"]
	bench._go(_spot)
	bench._build_village(_spot)
	main.home = _spot
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	main.world.set_season("summer")
	main._update_weather()
	var measure_only := OS.get_cmdline_user_args().has("--measure-only")
	if not measure_only:
		root.get_window().size = Vector2i(1280, 720)
		for i in 4:
			await process_frame
		if main.use_unlockables:
			for st in ["fresh", "mid", "late"]:
				_set_state(st)
				for id in (["officer_spear", "emberforged_armour", "pitch_torch", "hearty_stew", "beacon"] if st == "late" else ["officer_spear" if st == "fresh" else "beacon"]):
					await _shot_catalogue(st, id, Vector2i(1280, 720))
			for sz in SIZES.slice(1):
				root.get_window().size = sz
				for i in 4:
					await process_frame
				_set_state("mid")
				await _shot_catalogue("mid", "beacon", sz)
			root.get_window().size = Vector2i(1280, 720)
			for i in 4:
				await process_frame
		await _shot_locked()
		if main.use_unlockables:
			await _shot_world()
	await _measure()
	print("UNLOCK_SHOTS_DONE")
	quit(0)


func _set_state(st: String) -> void:
	var lv: int = {"fresh": 1, "mid": 7, "late": 14}[st]
	main.prog = Progression.from_dict({"level": lv})
	main._apply_progression()
	var d := {}
	match st:
		"mid":
			d = {"unlocked": ["pitch_torch", "beacon"], "new": ["beacon"]}
		"late":
			d = {"unlocked": Unlocks.UNLOCKS.map(func(u): return u["id"]), "new": []}
	main.unlocks = Unlocks.from_dict(d)


func _shot_catalogue(st: String, id: String, sz: Vector2i) -> void:
	var e := InputEventAction.new()
	e.action = "catalogue"
	e.pressed = true
	main._unhandled_input(e)
	var v = main.hud._char_view
	if v == null or not main.hud.is_character_open():
		print("UNLOCK_LAYOUT %s no Catalogue" % st)
		return
	v.uchosen = id
	v._ensure_cat_preview()
	v.queue_redraw()
	for i in 10:
		main.clock = main.DAY_LENGTH * 0.3
		await process_frame
	await RenderingServer.frame_post_draw
	var name := "%s_catalogue_%s_%dx%d" % [st, id, sz.x, sz.y]
	root.get_texture().get_image().save_png(_dir.path_join(name + ".png"))
	var vp: Rect2 = main.hud._root.get_viewport_rect()
	var r: Rect2 = v.get_global_rect()
	var k: float = v.scale.x
	var on_px: float = 560.0 * k * root.get_window().size.y / vp.size.y
	print("UNLOCK_LAYOUT ", name, " scale ", snappedf(k, 0.01), " on_screen ", vp.grow(1.0).encloses(r), " text12_px ", snappedf(12.0 * on_px / 560.0, 0.1),
		" preview ", v.cat_preview != null, " preview_renders ", v.cat_preview.renders if v.cat_preview else 0)
	main.hud.close_character()


## The forge's panel and the build palette, with the new content locked.
func _shot_locked() -> void:
	_set_state("fresh")
	var p = main.player
	for k in p.inventory:
		p.inventory[k] = 30
	main._open_station("forge")
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join("locked_forge_1280x720.png"))
	print("UNLOCK_FORGE actions %s" % str(main.hud._panel_view.actions() if main.hud._panel_view else []))
	main.hud.close_inventory()
	main._set_build_mode(true)
	main.build_index = Structure_order().find("house")
	main._update_build_preview()
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join("locked_build_palette_1280x720.png"))
	main._set_build_mode(false)
	for i in 3:
		await process_frame


func Structure_order() -> Array:
	return load("res://scripts/structure.gd").ORDER


## You with the new gear; a beacon lit at night.
func _shot_world() -> void:
	_set_state("late")
	var p = main.player
	p.spear_tier = 5
	p.armour_tier = 4
	p.armour_on = true
	p.equipped = "spear"
	p._restyle_gear()
	main.clock = main.DAY_LENGTH * 0.3
	main.set_first_person(false)
	main.zoom = 0.55   # (close in on you: the closest the game allows)
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join("world_gear_day_1280x720.png"))
	# A beacon (and, for scale, a torch post) a little ahead of you, at night.
	for k in p.inventory:
		p.inventory[k] = 99
	var c: Vector2i = main.world.cell_of(p.pos)
	var placed := 0
	for r in range(2, 8):
		for cell in [c + Vector2i(1, r), c + Vector2i(-1, r), c + Vector2i(2, r), c + Vector2i(-2, r)]:
			var kind: String = "beacon" if placed == 0 else "torch_post"
			if placed < 2 and main._build_problem(kind, cell) == "":
				main._try_build(kind, cell)
				placed += 1
	for i in 6:
		main.clock = main.DAY_LENGTH * 0.8
		await process_frame
	for i in 10:
		main.clock = main.DAY_LENGTH * 0.8
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join("world_beacon_night_1280x720.png"))
	print("UNLOCK_WORLD beacons %d torch posts %d" % [main._count("beacon"), main._count("torch_post")])
	main.zoom = 1.0
	main.clock = main.DAY_LENGTH * 0.3


## Draw calls and redraws with the Catalogue open (preview turning), at 1280x720.
func _measure() -> void:
	root.get_window().size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	_set_state("late")
	var closed := await _info(20)
	var out := {"draw_calls_closed": closed[0]}
	for pg in (["character", "unlocks"] if main.use_unlockables else ["character"]):
		var e := InputEventAction.new()
		e.action = "character"
		e.pressed = true
		main._unhandled_input(e)
		var v = main.hud._char_view
		v.show_page(pg)
		if pg == "unlocks":
			v.uchosen = "beacon"
			v._ensure_cat_preview()
		for i in 3:
			await process_frame
		var d0: int = v.draws
		var r0: int = v.cat_preview.renders if v.cat_preview else 0
		var opened := await _info(20)
		out["draw_calls_open_" + pg] = opened[0]
		out["redraws_in_20_frames_" + pg] = v.draws - d0
		if pg == "unlocks":
			out["preview_renders_in_20_frames"] = (v.cat_preview.renders if v.cat_preview else 0) - r0
		main.hud.close_character()
		for i in 3:
			await process_frame
		out["preview_freed_on_close_" + pg] = v.cat_preview == null
	print("UNLOCK_PERF ", JSON.stringify(out))


func _info(n: int) -> Array:
	var dc := []
	for i in n:
		await process_frame
		dc.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	dc.sort()
	return [dc[dc.size() / 2]]
