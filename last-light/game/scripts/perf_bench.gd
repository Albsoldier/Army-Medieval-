## Developer benchmark: plays a fixed set of scenes and measures each one,
## for GRAPHICS_BASELINE.md. Never runs for players: it starts only when the
## web page is opened with ?bench (index.html?bench=1&perf=1) or the command
## line has --bench.
##
## While it runs, the game is offline and never saves, so it can't touch a
## real save or the island server. Results go to the console as lines that
## start with PERF_RESULT (JSON), and to window.perfResults on the web.
extends Node

const PerfOverlay = preload("res://scripts/perf_overlay.gd")
const Structure = preload("res://scripts/structure.gd")
const Plans = preload("res://scripts/enterable_plans.gd")
const WARMUP := 3.0  # seconds to settle before measuring
const SAMPLE := 6.0  # seconds measured per scene
const TRAVEL := 14.0  # seconds of travel for the area-transition run (about 6 chunks)

var main: Node
var results: Array = []


static func requested() -> bool:
	return "--bench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("bench")


func _ready() -> void:
	main = get_parent()
	main.bench_mode = true  # no saving
	main.api.base_url = ""  # no network
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_run.call_deferred()


func _run() -> void:
	await _frames(5)
	if main.hud.is_modal():
		main.hud._choose(0)  # "Begin", as a wanderer
	main.hud.toggle_help()
	main.world.set_season("spring")
	# Phase 6A: the standard scenes in clear weather, so runs compare with
	# ?weather=0 (the weather's own scenes are ?weatherbench=1).
	if main.weather_ctl:
		main.weather_ctl.set_weather("clear", true)
	_day()
	main.rng.seed = 20261124  # the same standing spots and soldiers every run, so runs compare fairly
	var spots := _find_spots()
	_note("environment", {"adapter": RenderingServer.get_video_adapter_name(),
		"vendor": RenderingServer.get_video_adapter_vendor(), "renderer": RenderingServer.get_current_rendering_method(),
		"api": RenderingServer.get_video_adapter_api_version(), "viewport": str(get_viewport().get_visible_rect().size),
		"empty": str(spots["empty"]), "forest": str(spots["forest"]), "village": str(spots["village"])})

	# 1. Empty area: open grassland with few props.
	_go(spots["empty"])
	await _measure("empty_area")
	# Phase 4E.1 (GRAPHICS_PHASE_4E1_SWORDS.md), only with ?swordbench=1 (or
	# --swordbench): you hold the iron sword from here on, and ten raiders with
	# their axes stand round you (out of the fight: drawn, not hunting).
	if "--swordbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("swordbench"):
		main.player.sword_tier = 0
		main.player.equip("sword")
		await _measure("player_sword")
		var bench_raiders := []
		for k in 10:
			var spot: Vector2 = main.world.random_walkable_near(main.player.pos, 30.0, 90.0, main.rng)
			var r = main._spawn_raider("raider_chief" if k == 0 else "raider", spot if spot != Vector2.INF else main.player.pos)
			main.wolves.erase(r)
			r._animate(0.016)
			bench_raiders.append(r)
		await _measure("raiders_10")
		for r in bench_raiders:
			r.queue_free()
	# Phase 4D (GRAPHICS_PHASE_4D_LEGIONARY.md), only with ?legionbench=1 (or
	# --legionbench): 1, 10 and 30 legionaries following you on open ground.
	# Phase 4D.2 (GRAPHICS_PHASE_4D2_CENTURION.md), only with ?centurionbench=1
	# (or --centurionbench): the same with centurions (more than the game allows,
	# one per barracks, to measure a crowd of them).
	for bench_kind in [["legionbench", "legionary", "legion"], ["centurionbench", "centurion", "centurion"]]:
		if not ("--" + bench_kind[0] in OS.get_cmdline_user_args() or PerfOverlay.url_flag(bench_kind[0])):
			continue
		for n in [1, 10, 30]:
			_recruit(n - main.soldiers.size(), bench_kind[1])
			await _measure("%s_%d" % [bench_kind[2], n])
		for s in main.soldiers.duplicate():
			main.soldiers.erase(s)
			s.queue_free()
	# Phase 9A (GRAPHICS_PHASE_9A_MELEE_COMBAT_ANIMATIONS.md), only with
	# ?combatbench=1 (or --combatbench): thirty legionaries and centurions in a
	# fight round you, a dozen wolves held where they stand (they don't move or
	# fall, so the fight lasts the measurement): on guard, thrusting.
	if "--combatbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("combatbench"):
		var bench_wolves := []
		while main.soldiers.size() < 30:
			_recruit(1, "centurion" if main.soldiers.size() % 6 == 5 else "legionary")
		for i in 12:
			var w = load("res://scripts/wolf.gd").new()
			w.world = main.world
			w.pos = main.player.pos + Vector2(cos(i * 0.52) * 70.0, sin(i * 0.52) * 70.0)
			w.speed = 0.0
			w.hp = 1000000
			main.entities.add_child(w)
			main.wolves.append(w)
			bench_wolves.append(w)
		await _measure("melee_30")
		for w in bench_wolves:
			main.wolves.erase(w)
			w.queue_free()
		for s in main.soldiers.duplicate():
			main.soldiers.erase(s)
			s.queue_free()
	# Ships (GRAPHICS_SHIPS.md), only with ?shipbench=1 (or --shipbench): open
	# sea, then you aboard a galley, then four more galleys round you, then a
	# shipwreck on its shore.
	if "--shipbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("shipbench"):
		await _ship_scenes()
	# 2. Forest: the densest woods near the start.
	_go(spots["forest"])
	await _measure("forest")
	# Diagnostics, not changes: where do the forest's primitives come from?
	main.sun.shadow_enabled = false
	await _measure("diag_forest_no_sun_shadows")
	main.sun.shadow_enabled = true
	_set_props_visible(false)
	await _measure("diag_forest_no_props")
	_set_props_visible(true)
	# 3. Village: a built-up base with cottages, fields, workshops, walls, settlers.
	_go(spots["village"])
	_build_village(spots["village"])
	await _measure("village")
	# 4–5. Soldiers following you around the village.
	_recruit(10)
	await _measure("village_10_soldiers")
	_recruit(20)
	await _measure("village_30_soldiers")
	# 6. The same at night, with the campfire, torch posts and your torch lit.
	main.clock = main.DAY_LENGTH * 0.85
	main.player.torch_time = 9999.0
	main._update_lighting()
	await _measure("night_village_30_soldiers")
	# Phase 5A (GRAPHICS_PHASE_5A_TERRAIN.md), only with ?zoombench=1 (or
	# --zoombench): the village and its army by day from the farthest zoom, then
	# the open field there, where the most terrain is on screen.
	if "--zoombench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("zoombench"):
		main.clock = main.DAY_LENGTH * 0.3
		main.player.torch_time = 0.0
		main._update_lighting()
		main.zoom = 3.2
		await _measure("village_max_zoom")
		_go(spots["empty"])
		await _measure("field_max_zoom")
		# Phase 5E.2: and the nearest zoom, over the village.
		main.zoom = 0.55
		_go(spots["village"])
		await _measure("village_min_zoom")
		main.zoom = 1.0
		_go(spots["village"])
		main.clock = main.DAY_LENGTH * 0.85
		main.player.torch_time = 9999.0
		main._update_lighting()
	# 7. Area transitions: no army, crossing chunk after chunk at riding pace.
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()
	main.player.torch_time = 0.0
	_day()
	await _measure_travel("area_transitions", spots["village"])
	# Phase 5B.1 (GRAPHICS_PHASE_5B1_WATER_SURFACE.md), only with ?waterbench=1
	# (or --waterbench): the water, after everything else so the other scenes
	# are as before.
	if "--waterbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("waterbench"):
		await _water_scenes()
	# Phase 5C.1 (GRAPHICS_PHASE_5C1_ROADS_PATHS.md), only with ?roadbench=1 (or
	# --roadbench): the roads and trails, last, so the other scenes are as before.
	if "--roadbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("roadbench"):
		await _road_scenes(spots)
	# Phase 5D.1 (GRAPHICS_PHASE_5D1_ROCKS_CLIFFS.md), only with ?rockbench=1 (or
	# --rockbench): rocky places, last, so the other scenes are as before.
	if "--rockbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("rockbench"):
		await _rock_scenes(spots)
	# Phase 5D.2 (GRAPHICS_PHASE_5D2_FOREST_FLOOR.md), only with ?vegbench=1 (or
	# --vegbench): forests and ground vegetation, last.
	if "--vegbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("vegbench"):
		await _veg_scenes(spots)
	# Phase 5D.3 (GRAPHICS_PHASE_5D3_ENVIRONMENTAL_PROPS.md), only with ?envbench=1
	# (or --envbench): abandoned props and ruins, last.
	if "--envbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("envbench"):
		await _env_scenes(spots)
	# Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md), only with ?weatherbench=1
	# (or --weatherbench): every weather over the village, then the storm with
	# an army, in the forest, on the coast and from the farthest zoom.
	if "--weatherbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("weatherbench"):
		await _weather_scenes(spots)

	# Phase 6D (GRAPHICS_PHASE_6D_ENVIRONMENTAL_EFFECTS.md), only with ?fxbench=1
	# (or --fxbench): the environmental effects' scenes. With ?effects=0 they
	# are the same places and weather without the effects, for comparing.
	if "--fxbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("fxbench"):
		await _fx_scenes(spots)

	# Phase 6E (GRAPHICS_PHASE_6E_WORLD_ATMOSPHERE_POLISH.md), only with
	# ?atmobench=1 (or --atmobench): the whole atmosphere (weather, effects,
	# ambient sound, light) in the ten scenes of the phase's brief.
	if "--atmobench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("atmobench"):
		await _atmo_scenes(spots)

	# Phase 8A (GRAPHICS_PHASE_8A_HUD_STATUS_INTERFACE.md), only with
	# ?hudbench=1 (or --hudbench): the HUD's own cost in the village, with an
	# army, in a fight, from the farthest zoom and while the window resizes.
	if "--hudbench" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("hudbench"):
		await _hud_scenes(spots)

	print("PERF_DONE")
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.perfDone = true;", true)
	else:
		get_tree().quit()


# ---------- Scenes ----------

## Phase 6A: the weather scenes. With ?weather=0 they are the same places in
## the game without weather, for comparing.
func _weather_scenes(spots: Dictionary) -> void:
	var w = main.weather_ctl
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()
	main.player.torch_time = 0.0
	main.zoom = 1.0
	_day()
	var water := _find_water_spots()
	_go(spots["village"])
	for st in ["clear", "light_rain", "heavy_rain", "storm", "fog"]:
		if w:
			w.set_weather(st, true)
		await _measure("weather_" + st)
	main.world.set_season("winter")
	main._update_weather()
	if w:
		w.set_weather("snow", true)
	await _wait(6.0)   # snow takes a few seconds to fill the air
	await _measure("weather_snow")
	main.world.set_season("spring")
	main._update_weather()
	if w:
		w.set_weather("storm", true)
	_recruit(30)
	await _measure("weather_storm_village_30_soldiers")
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()
	_go(spots["forest"])
	await _measure("weather_storm_forest")
	if water["shore"] != Vector2.INF:
		_go(water["shore"])
		await _measure("weather_storm_coast")
	_go(spots["village"])
	main.zoom = 3.2
	await _measure("weather_storm_max_zoom")
	main.zoom = 1.0
	if w:
		w.set_weather("clear", true)


## Phase 6D: the effects' scenes: the village, the forest in autumn,
## countryside in summer, the coast, a campfire at night, the farthest zoom,
## heavy snow, autumn wind in the forest and a storm over the village.
func _fx_scenes(spots: Dictionary) -> void:
	var w = main.weather_ctl
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()
	main.player.torch_time = 0.0
	var water := _find_water_spots()
	var scenes := [
		["fx_village", spots["village"], 1.0, "spring", "clear", false],
		["fx_forest", spots["forest"], 1.0, "autumn", "clear", false],
		["fx_countryside", spots["empty"], 1.0, "summer", "clear", false],
		["fx_coast", water["shore"], 1.0, "summer", "clear", false],
		["fx_campfire_night", spots["village"] + Vector2(0, 24), 0.55, "spring", "clear", true],
		["fx_max_zoom", spots["forest"], 3.2, "autumn", "clear", false],
		["fx_heavy_snow", spots["village"], 1.0, "winter", "snow", false],
		["fx_autumn_wind", spots["forest"], 1.0, "autumn", "storm", false],
		["fx_storm", spots["village"], 1.0, "spring", "storm", false],
	]
	for sc in scenes:
		if sc[1] == Vector2.INF:
			continue
		main.world.set_season(sc[3])
		main._update_weather()
		main.zoom = sc[2]
		if sc[5]:
			main.clock = main.DAY_LENGTH * 0.8
			main._update_lighting()
		else:
			_day()
		_go(sc[1])
		if w:
			w.set_weather(sc[4], true)
		await _wait(6.0)   # the air fills with leaves, snow and embers
		await _measure(sc[0])
	main.zoom = 1.0
	main.world.set_season("spring")
	main._update_weather()
	_day()
	if w:
		w.set_weather("clear", true)


## Phase 6E: the atmosphere scenes, from the same places and camera every run.
func _atmo_scenes(spots: Dictionary) -> void:
	var w = main.weather_ctl
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()
	main.player.torch_time = 0.0
	var water := _find_water_spots()
	# name, place, zoom, season, weather, night, soldiers
	var scenes := [
		["atmo_village_clear", spots["village"], 1.0, "summer", "clear", false, 0],
		["atmo_village_rain", spots["village"], 1.0, "summer", "heavy_rain", false, 0],
		["atmo_village_night", spots["village"], 1.0, "summer", "clear", true, 0],
		["atmo_village_30_soldiers", spots["village"], 1.0, "summer", "light_rain", false, 30],
		["atmo_forest_autumn_wind", spots["forest"], 1.0, "autumn", "heavy_rain", false, 0],
		["atmo_forest_storm", spots["forest"], 1.0, "autumn", "storm", false, 0],
		["atmo_coast_heavy_rain", water["shore"], 1.0, "summer", "heavy_rain", false, 0],
		["atmo_winter_snowfall", spots["village"], 1.0, "winter", "light_snow", false, 0],
		["atmo_heavy_snow", spots["village"], 1.0, "winter", "snow", false, 0],
		["atmo_max_zoom", spots["village"], 3.2, "summer", "storm", false, 0],
	]
	for sc in scenes:
		if sc[1] == Vector2.INF:
			continue
		main.world.set_season(sc[3])
		main._update_weather()
		main.zoom = sc[2]
		if sc[5]:
			main.clock = main.DAY_LENGTH * 0.8
			main._update_lighting()
		else:
			_day()
		_go(sc[1])
		if int(sc[6]) > 0:
			_recruit(int(sc[6]))
		if w:
			w.set_weather(sc[4], true)
		await _wait(6.0)   # the air fills, the sounds fade in
		await _measure(sc[0])
		for s in main.soldiers.duplicate():
			main.soldiers.erase(s)
			s.queue_free()
	main.zoom = 1.0
	main.world.set_season("spring")
	main._update_weather()
	_day()
	if w:
		w.set_weather("clear", true)


## Phase 6E: every sound player playing now, in the whole game (the ambient
## layers, the fires' crackle, the day and night ambience, music).
func _audio_playing() -> int:
	var n := 0
	var stack: Array = [main]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		if (node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is AudioStreamPlayer2D) and node.get("playing"):
			n += 1
	return n


## Phase 8A: the HUD scenes. Each is measured as usual, then the HUD's own
## share is noted: its draw calls (the frame with the HUD hidden, taken from
## the frame with it shown), how long the HUD's update takes per frame, and
## how often the status panel was redrawn.
func _hud_scenes(spots: Dictionary) -> void:
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()
	main.zoom = 1.0
	_day()
	_go(spots["village"])
	await _hud_scene("hud_village")
	_recruit(30)
	await _hud_scene("hud_village_30_soldiers")
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()
	# A fight: wolves at you, health and stamina moving, hits landing.
	for i in 3:
		var wolf = load("res://scripts/wolf.gd").new()
		wolf.world = main.world
		wolf.pos = main.player.pos + Vector2(70 + 25 * i, -30 + 35 * i)
		wolf.kind = "grey"
		main.entities.add_child(wolf)
		main.wolves.append(wolf)
	_hud_fight = true
	await _hud_scene("hud_combat")
	_hud_fight = false
	_clear_enemies()
	main.player.health = 100.0
	main.zoom = 3.2
	await _hud_scene("hud_max_zoom")
	main.zoom = 1.0
	if not OS.has_feature("web"):
		_hud_resize = true
		await _hud_scene("hud_window_resizing")
		_hud_resize = false
		get_window().size = Vector2i(1280, 720)


var _hud_fight := false
var _hud_resize := false


func _hud_scene(scene: String) -> void:
	var st = main.hud._status
	var draws0: int = st.draws if st else 0
	var t0 := Time.get_ticks_msec()
	await _measure(scene)
	var secs := (Time.get_ticks_msec() - t0) / 1000.0
	var redraws: int = (st.draws - draws0) if st else -1
	# The HUD's draw calls: the frame with it, less the frame without it.
	var with_hud := await _audit_frames()
	main.hud._root.visible = false
	var without := await _audit_frames()
	main.hud._root.visible = true
	# The HUD's update (what main.gd does for it every frame), timed.
	var t := Time.get_ticks_usec()
	for i in 200:
		main._refresh_hud()
	var per_call := (Time.get_ticks_usec() - t) / 200.0
	_note("hud_" + scene, {"hud_draw_calls": with_hud[0] - without[0], "hud_primitives": with_hud[1] - without[1],
		"refresh_hud_us": snappedf(per_call, 0.1), "status_redraws_per_s": snappedf(redraws / maxf(secs, 0.01), 0.1) if redraws >= 0 else -1,
		"classic": main.hud.classic})


func _day() -> void:
	main.clock = main.DAY_LENGTH * 0.25
	main._update_lighting()


## Picks an open meadow, the thickest forest, and a clearing for the village,
## all within a few chunks of the start (the same every run: the island is fixed).
func _find_spots() -> Dictionary:
	var w = main.world
	var start: Vector2i = w._chunk_of_cell(w.spawn_cell)
	var best_empty := Vector2i(-99, -99)
	var best_forest := Vector2i(-99, -99)
	var fewest := 1 << 30
	var most_trees := -1
	var counts := {}
	for dz in range(-7, 8):
		for dx in range(-7, 8):
			var ck: Vector2i = start + Vector2i(dx, dz)
			if w._chunk_in_bounds(ck):
				counts[ck] = _prop_counts(ck)
	for ck in counts:
		var props := 0
		var trees := 0
		var ok := true
		for oz in range(-1, 2):
			for ox in range(-1, 2):
				var c: Vector2i = ck + Vector2i(ox, oz)
				if not counts.has(c):
					ok = false
					continue
				props += int(counts[c][0])
				trees += int(counts[c][1])
		if not ok:
			continue
		var centre: Vector2i = ck * w.CHUNK + Vector2i(w.CHUNK / 2, w.CHUNK / 2)
		if w.terrain_at(centre) != w.GRASS or _near_camp(w.cell_center(centre)):
			continue
		if _land_share(ck) < 0.9:
			continue
		if props < fewest:
			fewest = props
			best_empty = ck
		if trees > most_trees:
			most_trees = trees
			best_forest = ck
	var empty_pos: Vector2 = w.cell_center(best_empty * w.CHUNK + Vector2i(w.CHUNK / 2, w.CHUNK / 2))
	var forest_pos: Vector2 = w.cell_center(best_forest * w.CHUNK + Vector2i(w.CHUNK / 2, w.CHUNK / 2))
	# Stand on open ground in the forest.
	var open: Vector2 = w.random_walkable_near(forest_pos, 0.0, 60.0, main.rng)
	return {"empty": empty_pos, "forest": open if open != Vector2.INF else forest_pos,
		"village": w.cell_center(w.spawn_cell), "empty_props": fewest, "forest_trees": most_trees}


func _prop_counts(ck: Vector2i) -> Array:
	var props: Dictionary = main.world._chunk_props(ck)
	var trees := 0
	for cell in props:
		if main.world.prop_type(cell) == "tree":
			trees += 1
	return [props.size(), trees]


func _land_share(ck: Vector2i) -> float:
	var w = main.world
	var land := 0
	var n := 0
	for z in range(0, w.CHUNK * 3, 4):
		for x in range(0, w.CHUNK * 3, 4):
			n += 1
			if w.is_land((ck - Vector2i(1, 1)) * w.CHUNK + Vector2i(x, z)):
				land += 1
	return float(land) / float(n)


func _near_camp(pos: Vector2) -> bool:
	for c in main.camps:
		if (c["pos"] as Vector2).distance_to(pos) < 700.0:
			return true
	return false


## The road scenes (?roadbench=1): the village at the start (where the roads
## meet), open countryside on a road, a forest trail, a road by the water, the
## village with 30 soldiers, and the farthest zoom over the village.
func _road_scenes(spots: Dictionary) -> void:
	var rs := _find_road_spots()
	_note("road_spots", rs)
	# What working out the roads costs at world start (part of generate()).
	var w = main.world
	_note("road_build", {"build_ms": w.roads.build_ms if w.roads != null else 0.0,
		"routes": w.roads.routes.size() if w.roads != null else 0,
		"roadside_ms": w.roadside.build_ms if w.roadside != null else 0.0,
		"rock_meshes": w.rock_meshes != null})
	main.zoom = 1.0
	_day()
	for k in ["countryside", "forest_trail", "near_water", "junction"]:
		if rs[k] != Vector2.INF:
			_go(rs[k])
			await _measure("road_" + k)
	# Phase 5C.2: the countryside road in winter (snow, tracks through it).
	if rs["countryside"] != Vector2.INF:
		w.set_season("winter")
		_go(rs["countryside"])
		await _measure("road_winter")
		w.set_season("spring")
	# Phase 5C.2: a village of buildings spread out as a player might place
	# them, with footpaths between them (before the benchmark's dense village).
	_go(spots["village"])
	var spread := _build_spread_village(w.spawn_cell)
	await _wait(1.0)
	await _measure("road_village_spread")
	_note("village_paths", {"buildings": spread, "links": w.village_paths.links.size() if w.village_paths != null else 0,
		"build_ms": w.village_paths.build_ms if w.village_paths != null else 0.0})
	_go(spots["village"])
	if main.buildings.size() < 10:
		_build_village(spots["village"])
	await _measure("road_village")
	_recruit(30)
	await _wait(1.0)
	await _measure("road_village_30_soldiers")
	main.zoom = 3.2
	await _measure("road_max_zoom")
	main.zoom = 1.0
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()


## The rock scenes (?rockbench=1): the starting village, open countryside, dense
## forest, the rocky shore, cliffs and steep ground, the village with 30
## soldiers, and the farthest zoom over the cliffs.
func _rock_scenes(spots: Dictionary) -> void:
	var rs := _find_rock_spots()
	_note("rock_spots", rs)
	main.zoom = 1.0
	_day()
	_go(spots["empty"])
	await _measure("rock_countryside_field")
	_go(spots["forest"])
	await _measure("rock_dense_forest")
	for k in ["countryside", "forest", "shore", "cliffs", "rock_ground"]:
		if rs[k] != Vector2.INF:
			_go(rs[k])
			await _measure("rock_" + k)
	if rs["cliffs"] != Vector2.INF:
		_go(rs["cliffs"])
		main.zoom = 3.2
		await _measure("rock_max_zoom")
		main.zoom = 1.0
	_go(spots["village"])
	if main.buildings.size() < 10:
		_build_village(spots["village"])
	await _measure("rock_village")
	_recruit(30)
	await _wait(1.0)
	await _measure("rock_village_30_soldiers")
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()


## The vegetation scenes (?vegbench=1): dense forest, open woodland, a forest
## path, the village outskirts, rocky ground, the forest in winter, and the
## village with 30 soldiers.
func _veg_scenes(spots: Dictionary) -> void:
	var vs := _find_veg_spots(spots)
	_note("veg_spots", vs)
	main.zoom = 1.0
	_day()
	for k in ["dense_forest", "interior", "woodland", "forest_path", "outskirts", "rocky"]:
		if vs[k] != Vector2.INF:
			_go(vs[k])
			await _measure("veg_" + k)
	main.world.set_season("winter")
	_go(vs["dense_forest"])
	await _measure("veg_winter_forest")
	main.world.set_season("spring")
	_go(spots["village"])
	if main.buildings.size() < 10:
		_build_village(spots["village"])
	_recruit(30)
	await _wait(1.0)
	await _measure("veg_village_30_soldiers")
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()


## The props scenes (?envbench=1): the starting village, dense forest, open
## countryside, the rocky shore, a shrine and a lighthouse, an old site (the
## most ruins), the village with 30 soldiers, and the farthest zoom.
func _env_scenes(spots: Dictionary) -> void:
	var es := _find_env_spots()
	_note("env_spots", es)
	main.zoom = 1.0
	_day()
	_go(spots["forest"])
	await _measure("env_dense_forest")
	_go(spots["empty"])
	await _measure("env_countryside")
	for k in ["shore", "shrine", "lighthouse", "site", "forest_prop", "roadside"]:
		if es[k] != Vector2.INF:
			_go(es[k])
			await _measure("env_" + k)
	if es["site"] != Vector2.INF:
		_go(es["site"])
		main.zoom = 3.2
		await _measure("env_max_zoom")
		main.zoom = 1.0
	_go(spots["village"])
	if main.buildings.size() < 10:
		_build_village(spots["village"])
	await _measure("env_village")
	_recruit(30)
	await _wait(1.0)
	await _measure("env_village_30_soldiers")
	for s in main.soldiers.duplicate():
		main.soldiers.erase(s)
		s.queue_free()


## Phase 5D.3: places to see the props, the same with or without ?envProps=0
## (worked out with env_props.gd on its own): "site" (the old site nearest the
## start), "shrine" / "lighthouse" (beside the nearest of each), "shore" (a
## prop on the shore), "forest_prop" (a cart or timber in the forest),
## "roadside" (a fence or barrels beside a road), "well" (near the village).
func _find_env_spots() -> Dictionary:
	var w = main.world
	var ep = load("res://scripts/env_props.gd").new()
	ep.build(w)
	var found := {"site": Vector2.INF, "shrine": Vector2.INF, "lighthouse": Vector2.INF, "shore": Vector2.INF,
		"forest_prop": Vector2.INF, "roadside": Vector2.INF, "well": Vector2.INF}
	var best := INF
	for s in ep.sites():
		var d := Vector2(s).distance_to(Vector2(w.spawn_cell))
		if d < best:
			best = d
			found["site"] = w.cell_center(s)
	for kind in ["shrine", "lighthouse"]:
		var bd := INF
		for poi in w.pois:
			if poi["type"] == kind and (w.islets.is_empty() or w.islet_at(poi["cell"]) < 0):
				var d := Vector2(poi["cell"]).distance_to(Vector2(w.spawn_cell))
				if d < bd:
					bd = d
					found[kind] = w.cell_center(poi["cell"] + Vector2i(0, 6))
	var start: Vector2i = w.spawn_cell
	# The roadside and the well: every tile in a square around the start (rare
	# kinds the ring search below can step over).
	for dz in range(-160, 161):
		for dx in range(-160, 161):
			var c: Vector2i = start + Vector2i(dx, dz)
			var k: String = ep.kind_at(w, c)
			if k == "":
				continue
			if found["roadside"] == Vector2.INF and (k == "ep_fence" or k == "ep_barrels") and ep._beside_way(w, c):
				found["roadside"] = w.cell_center(c)
			elif found["well"] == Vector2.INF and k == "ep_well":
				found["well"] = w.cell_center(c)
		if found["roadside"] != Vector2.INF and found["well"] != Vector2.INF:
			break
	for r in range(14, 420, 2):
		var steps := maxi(24, r * 2)
		for i in steps:
			var c: Vector2i = start + Vector2i(roundi(cos(i * TAU / steps) * r), roundi(sin(i * TAU / steps) * r))
			var k: String = ep.kind_at(w, c)
			if k == "":
				continue
			var t: int = w.terrain_at(c)
			if found["shore"] == Vector2.INF and t == w.SAND:
				found["shore"] = w.cell_center(c)
			elif found["forest_prop"] == Vector2.INF and t == w.FOREST and (k == "ep_cart" or k == "ep_timber"):
				found["forest_prop"] = w.cell_center(c)
		if found["shore"] != Vector2.INF and found["forest_prop"] != Vector2.INF:
			break
	return found


## Phase 5D.2: places to look at the ground vegetation, the same with or without
## ?forestFloor=0: "dense_forest" (open ground in the thickest forest),
## "woodland" (grass at the edge of trees), "forest_path" (a forest trail),
## "outskirts" (just beyond the village), "rocky" (rock ground).
func _find_veg_spots(spots: Dictionary) -> Dictionary:
	var w = main.world
	var found := {"dense_forest": spots["forest"], "interior": Vector2.INF, "woodland": Vector2.INF, "forest_path": Vector2.INF,
		"outskirts": w.cell_center(w.spawn_cell + Vector2i(30, 12)), "rocky": Vector2.INF}
	var rd: Dictionary = _find_road_spots()
	found["forest_path"] = rd["forest_trail"]
	var rk: Dictionary = _find_rock_spots()
	found["rocky"] = rk["rock_ground"]
	var start: Vector2i = w.spawn_cell
	# The outskirts: open grass a little beyond the village.
	for r in range(26, 60, 2):
		var steps := maxi(24, r * 2)
		var got := false
		for i in steps:
			var c: Vector2i = start + Vector2i(roundi(cos(i * TAU / steps) * r), roundi(sin(i * TAU / steps) * r))
			if w.terrain_at(c) == w.GRASS and _trees_near(c, 2) == 0 and w.road_at(c) == 0.0 and _land_around(c, 6) >= 0.98:
				found["outskirts"] = w.cell_center(c)
				got = true
				break
		if got:
			break
	# Inside the forest: forest ground ringed by trees, the tile itself clear.
	for r in range(20, 300, 3):
		var steps := maxi(24, r * 2)
		var got_i := false
		for i in steps:
			var c: Vector2i = start + Vector2i(roundi(cos(i * TAU / steps) * r), roundi(sin(i * TAU / steps) * r))
			if w.terrain_at(c) == w.FOREST and _trees_near(c, 4) >= 18 and _trees_near(c, 1) == 0 and w.road_at(c) == 0.0:
				found["interior"] = w.cell_center(c)
				got_i = true
				break
		if got_i:
			break
	for r in range(20, 300, 3):
		var steps := maxi(24, r * 2)
		for i in steps:
			var c: Vector2i = start + Vector2i(roundi(cos(i * TAU / steps) * r), roundi(sin(i * TAU / steps) * r))
			if w.terrain_at(c) == w.GRASS and _trees_near(c, 3) >= 4 and _trees_near(c, 1) == 0 and w.road_at(c) == 0.0:
				found["woodland"] = w.cell_center(c)
				break
		if found["woodland"] != Vector2.INF:
			break
	return found


## Phase 5D.1: places with rocks, the same with or without ?rocks=0 (worked out
## here with rock_scatter.gd on its own): "cliffs" (an outcrop on steep
## ground), "rock_ground" (a large formation), "shore" (stones by the water),
## "forest" (a boulder in the forest), "countryside" (a boulder in open grass),
## "village" (beside the start).
func _find_rock_spots() -> Dictionary:
	var w = main.world
	var sc = load("res://scripts/rock_scatter.gd").new()
	var found := {"cliffs": Vector2.INF, "rock_ground": Vector2.INF, "shore": Vector2.INF, "forest": Vector2.INF,
		"countryside": Vector2.INF, "village": w.cell_center(w.spawn_cell + Vector2i(0, 10))}
	var start: Vector2i = w.spawn_cell
	for r in range(16, 420, 2):
		var steps := maxi(24, r * 2)
		for i in steps:
			var c: Vector2i = start + Vector2i(roundi(cos(i * TAU / steps) * r), roundi(sin(i * TAU / steps) * r))
			var k: String = sc.kind_at(w, c)
			if k == "":
				continue
			var t: int = w.terrain_at(c)
			var at: Vector2 = w.cell_center(c)
			if found["cliffs"] == Vector2.INF and k.begins_with("rk_outcrop"):
				found["cliffs"] = at
			elif found["rock_ground"] == Vector2.INF and k == "rk_formation":
				found["rock_ground"] = at
			elif found["shore"] == Vector2.INF and k == "rk_stones" and _water_near(c, 3):
				found["shore"] = at
			elif found["forest"] == Vector2.INF and k.begins_with("rk_boulder") and t == w.FOREST and _trees_near(c, 3) <= 3:
				found["forest"] = at
			elif found["countryside"] == Vector2.INF and k.begins_with("rk_boulder") and t == w.GRASS and _land_around(c, 6) >= 0.98:
				found["countryside"] = at
		var done := true
		for key in found:
			done = done and found[key] != Vector2.INF
		if done:
			break
	return found


## How many trees stand within `r` tiles of `cell`.
func _trees_near(cell: Vector2i, r: int) -> int:
	var n := 0
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if main.world.prop_type(cell + Vector2i(dx, dz)) == "tree":
				n += 1
	return n


## Phase 5C.2: a few buildings around `centre`, 9-23 tiles out and off the
## roads, as a player might spread a village: cottages, workshops, fields and
## a chest. Returns how many were placed.
func _build_spread_village(centre: Vector2i) -> int:
	var w = main.world
	var kinds := ["house", "house", "workbench", "forge", "smokehouse", "field", "house", "chest"]
	var placed := 0
	for i in 40:
		if placed >= kinds.size():
			break
		var a := i * 2.39996
		var rr := 9.0 + (i % 5) * 3.5
		var c: Vector2i = centre + Vector2i(roundi(cos(a) * rr), roundi(sin(a) * rr))
		if w.can_build(c) and w.road_at(c) < 0.2:
			main._add_structure(kinds[placed], c)
			placed += 1
	main.world.update_view(main.player.pos, true)
	return placed


## Phase 5C.1: places on the roads, the same with or without ?roads=0 (the
## routes are worked out here on their own, without changing the world):
## "countryside" (a road over open grass, away from the start), "forest_trail"
## (a trail through forest), "near_water" (a road or trail beside water); and
## for each, "<name>_ahead": a point a few metres further along, to look at.
func _find_road_spots() -> Dictionary:
	var w = main.world
	var net = load("res://scripts/roads.gd").new()
	net.build(w)
	var found := {"countryside": Vector2.INF, "forest_trail": Vector2.INF, "near_water": Vector2.INF,
		"junction": Vector2.INF}
	# Phase 5C.2: a cobbled junction (not the start), from the same roads.
	for q in net.paved:
		if q.z < 20.0 and q.z > 8.5:
			found["junction"] = w.cell_center(Vector2i(int(q.x), int(q.y)))
			break
	for route in net.routes:
		var pts: PackedVector2Array = route["points"]
		for k in range(4, pts.size() - 4, 3):
			var cell := Vector2i(int(pts[k].x), int(pts[k].y))
			var t: int = w.terrain_at(cell)
			var at: Vector2 = w.cell_center(cell)
			var ahead: Vector2 = w.cell_center(Vector2i(pts[mini(k + 6, pts.size() - 1)]))
			if found["countryside"] == Vector2.INF and route["road"] and t == w.GRASS \
					and cell.distance_to(w.spawn_cell) > 70.0 and _land_around(cell, 8) >= 0.95:
				found["countryside"] = at
				found["countryside_ahead"] = ahead
			if found["forest_trail"] == Vector2.INF and not route["road"] and t == w.FOREST and _land_around(cell, 6) >= 0.95 \
					and net.mask.get_pixel(cell.x, cell.y).g == 0.0:  # only a trail here, no road alongside
				found["forest_trail"] = at
				found["forest_trail_ahead"] = ahead
			if found["near_water"] == Vector2.INF and w.is_land(cell) and _water_near(cell, 3):
				found["near_water"] = at
				found["near_water_ahead"] = ahead
	return found


## The water scenes (?waterbench=1): shallow and deep "rivers" (channels),
## shallow and deep "lakes", a sandy and a rocky shore, a village by the water,
## boats off the beach, the farthest zoom and night, all at the default zoom
## and by day unless named.
func _water_scenes() -> void:
	var w = main.world
	var ws := _find_water_spots()
	_note("water_spots", ws)
	main.zoom = 1.0
	_day()
	# The phase 5B.3 list (GRAPHICS_PHASE_5B3_WATER_DEPTH.md): see _find_water_spots
	# for what stands in for rivers, a deep lake and a rocky shore on this island.
	for k in [["small_channel", "shallow_river"], ["deep_channel", "deep_river"], ["shallow_lake", "shallow_lake"],
			["deep_lake", "deep_lake"], ["shore", "sandy_shore"], ["rocky_shore", "rocky_shore"]]:
		if ws[k[0]] != Vector2.INF:
			_go(ws[k[0]])
			await _measure("water_" + k[1])
	if ws["village_shore"] != Vector2.INF:
		_go(ws["village_shore"])
		_build_village(ws["village_shore"])
		await _measure("water_village")
	if ws["shore"] == Vector2.INF:
		return
	var sh: Vector2 = ws["shore"]
	var fleet := [main._spawn_boat("galley", sh + Vector2(40, 22 * w.TILE), Vector2.LEFT),
		main._spawn_boat("raft", sh + Vector2(-60, 7 * w.TILE), Vector2.RIGHT),
		main._spawn_boat("raft", sh + Vector2(90, 9 * w.TILE), Vector2.LEFT)]
	_go(sh + Vector2(0, 2 * w.TILE))
	await _measure("water_boats")
	main.zoom = 3.2
	await _measure("water_max_zoom")
	main.zoom = 1.0
	main.clock = main.DAY_LENGTH * 0.85
	main.player.torch_time = 9999.0
	main._update_lighting()
	await _measure("water_night")
	main.player.torch_time = 0.0
	_day()
	for b in fleet:
		main.boats.erase(b)
		b.queue_free()


## Phase 5B.1 (GRAPHICS_PHASE_5B1_WATER_SURFACE.md): water to look at, nearest
## the start first. The island has no rivers as such (water is only shallow
## water and deep sea), so a narrow channel of water between land stands in
## for a small river and a wider one for a large river. Returns positions:
## "small_channel", "large_channel", "lake" (water not joined to the sea),
## "shore" (a beach on open water) and "village_shore" (land by the water
## with room for the benchmark's village). A missing one is Vector2.INF.
func _find_water_spots() -> Dictionary:
	var w = main.world
	var start: Vector2i = w.spawn_cell
	var found := {"small_channel": Vector2.INF, "large_channel": Vector2.INF, "lake": Vector2.INF,
		"shore": Vector2.INF, "village_shore": Vector2.INF,
		# Phase 5B.3 (GRAPHICS_PHASE_5B3_WATER_DEPTH.md): shallow and deep water
		# (shallow water is 1 m deep, deep water 3 m) and a rocky shore. This
		# island has no deep lakes and no rock ground at the water, so "deep_lake"
		# is open deep water near the shore and "rocky_shore" a shore with
		# boulders at the water's edge.
		"deep_channel": Vector2.INF, "shallow_lake": Vector2.INF, "deep_lake": Vector2.INF,
		"rocky_shore": Vector2.INF}
	var seen_lake := {}
	for r in range(4, 500, 3):
		var steps := maxi(16, r)
		for i in steps:
			var c: Vector2i = start + Vector2i(roundi(cos(i * TAU / steps) * r), roundi(sin(i * TAU / steps) * r))
			var t: int = w.terrain_at(c)
			if t != w.WATER and t != w.DEEP:
				if found["village_shore"] == Vector2.INF and (t == w.GRASS or t == w.SAND):
					var share := _land_around(c, 10)
					if share >= 0.6 and share <= 0.8:
						found["village_shore"] = w.cell_center(c)
				if found["rocky_shore"] == Vector2.INF and (t == w.SAND or t == w.GRASS) and _boulders_near(c, 4) >= 3 \
						and _water_near(c, 2):
					found["rocky_shore"] = w.cell_center(c)
				if found["shore"] == Vector2.INF and t == w.SAND and _water_width(c + Vector2i(0, 6), 40) >= 40 \
						and _water_width(c + Vector2i(0, 10), 40) >= 40:
					found["shore"] = w.cell_center(c)
				continue
			var width := _water_width(c, 40)
			if found["small_channel"] == Vector2.INF and width >= 3 and width <= 7 and _channel_runs(c, width):
				found["small_channel"] = w.cell_center(c)
			if found["large_channel"] == Vector2.INF and width >= 10 and width <= 24 and _channel_runs(c, width):
				found["large_channel"] = w.cell_center(c)
			if found["deep_lake"] == Vector2.INF and t == w.DEEP and _land_around(c, 30) >= 0.15 \
					and _water_width(c, 40) >= 32 and _far_from(c, found["deep_channel"], 80):
				found["deep_lake"] = w.cell_center(c)
			if found["deep_channel"] == Vector2.INF and t == w.DEEP and width >= 8 and width <= 30 \
					and _channel_runs(c, mini(width, 12)) and _land_around(c, 20) >= 0.2 \
					and _far_from(c, found["deep_lake"], 80):
				found["deep_channel"] = w.cell_center(c)
			if not seen_lake.has(c):
				var info := {}
				var size := _water_body(c, 5000, seen_lake, info)
				if size >= 150 and size < 5000:
					if found["lake"] == Vector2.INF:
						found["lake"] = w.cell_center(c)
					if not info.has("deep") and found["shallow_lake"] == Vector2.INF:
						found["shallow_lake"] = w.cell_center(info["middle"])
		var done := true
		for k in found:
			done = done and found[k] != Vector2.INF
		if done:
			break
	return found


## The narrower of the runs of water through `cell` across and along (capped).
func _water_width(cell: Vector2i, cap: int) -> int:
	var best := cap
	for d in [Vector2i(1, 0), Vector2i(0, 1)]:
		var n := 1
		for s in [1, -1]:
			var k := 1
			while k < cap and not main.world.is_land(cell + d * s * k):
				k += 1
				n += 1
		best = mini(best, n)
	return best


## Whether the water through `cell` goes on along some direction for at least
## twice its width each way, like a river, rather than being a round pond or a
## narrow gap in one place.
func _channel_runs(cell: Vector2i, width: int) -> bool:
	var w = main.world
	for d in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]:
		var ok := true
		for s in [1, -1]:
			for k in range(1, mini(width * 2, 30) + 1):
				if w.is_land(cell + d * s * k):
					ok = false
					break
		if ok:
			return true
	return false


## The share of land within `r` cells of `cell`.
func _land_around(cell: Vector2i, r: int) -> float:
	var land := 0
	var n := 0
	for dz in range(-r, r + 1, 2):
		for dx in range(-r, r + 1, 2):
			n += 1
			if main.world.is_land(cell + Vector2i(dx, dz)):
				land += 1
	return float(land) / float(n)


## The size of the body of water at `cell`, up to `cap` cells (cap = joined to the sea).
## `info` gets "deep": a deep-water cell in it (if any) and "middle": its cell
## farthest from the shore, roughly.
func _water_body(cell: Vector2i, cap: int, seen: Dictionary, info: Dictionary = {}) -> int:
	var w = main.world
	var todo := [cell]
	var body := {cell: true}
	while not todo.is_empty() and body.size() < cap:  # (capped: joined to the sea)
		var c: Vector2i = todo.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if body.has(n) or w.is_land(n):
				continue
			if n.x < 0 or n.y < 0 or n.x >= w.SIZE or n.y >= w.SIZE:
				for b in body:
					seen[b] = true  # the open sea: not searched again from each of its cells
				return cap
			body[n] = true
			todo.append(n)
	var best := -1
	for c in body:
		seen[c] = true
		if w.terrain_at(c) == w.DEEP and not info.has("deep"):
			info["deep"] = c
		var wd := _water_width(c, 30)
		if wd > best:
			best = wd
			info["middle"] = c
	return body.size()


## Whether `cell` is more than `cells` away from `pos` (or `pos` is not found yet).
func _far_from(cell: Vector2i, pos: Vector2, cells: int) -> bool:
	return pos == Vector2.INF or Vector2(main.world.cell_of(pos)).distance_to(Vector2(cell)) > cells


## How many boulders (rock props) are within `r` cells of `cell`.
func _boulders_near(cell: Vector2i, r: int) -> int:
	var n := 0
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if main.world.prop_type(cell + Vector2i(dx, dz)) == "rock":
				n += 1
	return n


## Whether there is water within `r` cells of `cell`.
func _water_near(cell: Vector2i, r: int) -> bool:
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if not main.world.is_land(cell + Vector2i(dx, dz)):
				return true
	return false


func _ship_scenes() -> void:
	var w = main.world
	var sea := Vector2.INF
	for r in range(200, 6000, 80):
		for i in 48:
			var at: Vector2 = w.cell_center(w.spawn_cell) + Vector2.from_angle(i * TAU / 48.0) * r
			var clear: bool = w.is_sailable(at, true)
			for k in 8:
				clear = clear and w.is_sailable(at + Vector2.from_angle(k * TAU / 8.0) * 110.0, true)
			if clear:
				sea = at
				break
		if sea != Vector2.INF:
			break
	if sea == Vector2.INF:
		return
	_go(sea)
	await _measure("sea")
	var fleet := [main._spawn_boat("galley", sea, Vector2.LEFT)]
	main._board(fleet[0])
	await _measure("ship_1")
	for k in 4:
		var at: Vector2 = sea + Vector2.from_angle(k * TAU / 4.0 + 0.4) * 95.0
		if w.is_sailable(at, true):
			fleet.append(main._spawn_boat("galley", at, Vector2.from_angle(k * 1.3)))
	await _measure("ships_%d" % fleet.size())
	main._leave_boat()
	for b in fleet:
		main.boats.erase(b)
		b.queue_free()
	for data in w.pois:
		if data["type"] == "shipwreck":
			_go(w.cell_center(data["cell"]) + Vector2(0, 90))
			await _measure("shipwreck")
			break


func _go(pos: Vector2) -> void:
	_clear_enemies()
	main.player.pos = pos
	main.player.facing = Vector2.UP
	main.world.update_view(pos, true)
	main._update_pois(0.0, true)


func _set_props_visible(on: bool) -> void:
	main.world.set_props_visible(on)


func _clear_enemies() -> void:
	for wolf in main.wolves.duplicate():
		main.wolves.erase(wolf)
		wolf.queue_free()
	main._camp_guards.clear()
	main.wolf_spawn_timer = 1e9


## A fixed village around `centre`: cottages, fields, workshops, a tower,
## chests, torch posts, a campfire, walls, and four settlers.
func _build_village(centre: Vector2) -> void:
	var w = main.world
	var plan := ["house", "house", "house", "house", "field", "field", "field", "field", "field", "field",
		"barracks", "workbench", "forge", "smokehouse", "vault", "archer_tower", "chest", "chest",
		"torch_post", "torch_post", "torch_post", "torch_post", "torch_post", "torch_post", "gate", "gate"]
	for i in 20:
		plan.append("wood_wall")
	var free: Array = []
	var c0: Vector2i = w.cell_of(centre)
	for r in range(2, 14):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) == r and free.size() < plan.size() and (dx + dz) % 2 == 0:
					var c: Vector2i = c0 + Vector2i(dx, dz)
					if w.can_build(c):
						free.append(c)
	# Phase 14B: the buildings you walk into first, each where all its tiles
	# are clear and its door opens onto clear ground (nearest the middle);
	# then the rest on the tiles left, as before. (Before 14B every building
	# was one tile: they took the first free tiles in plan order.)
	var rooms_on: bool = main.get("_rooms") != null and Structure.use_enterable
	var keep_clear := {}
	var picked := {}
	if rooms_on:
		var spots := []
		for r in range(3, 34):
			for dz in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if maxi(absi(dx), absi(dz)) == r:
						spots.append(c0 + Vector2i(dx, dz))
		for i in plan.size():
			if not Structure.can_enter(plan[i]):
				continue
			for c in spots:
				if _room_fits(plan[i], c, keep_clear):
					picked[i] = c
					var room: Dictionary = Structure.room_for(w, plan[i], c, 0)
					for fc in Plans.cells(plan[i], c, 0):
						keep_clear[fc] = true
					var door: Vector2i = w.cell_of(Plans.to_world(Plans.door_point(plan[i]), room["centre"], 0) * w.TILE)
					for dz in range(-1, 2):
						for dx in range(-1, 2):
							keep_clear[door + Vector2i(dx, dz)] = true
					break
		# The rest on clear tiles round the middle, as before (further out: the rooms take room).
		free = []
		for r in range(2, 40):
			for dz in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var fc: Vector2i = c0 + Vector2i(dx, dz)
					if maxi(absi(dx), absi(dz)) == r and free.size() < plan.size() and (dx + dz) % 2 == 0 and w.can_build(fc) and not keep_clear.has(fc):
						free.append(fc)
		var rest := 0
		for i in plan.size():
			if picked.has(i):
				main._add_structure(plan[i], picked[i])
				continue
			if rest >= free.size():
				continue
			var b2 = main._add_structure(plan[i], free[rest])
			rest += 1
			if plan[i] == "chest":
				b2.items["wheat"] = 60
			if plan[i] == "field":
				b2.set_growth(fmod(0.3 + 0.12 * i, 1.0))
		main._add_campfire(_clear_near(centre + Vector2(0, 24)), 9999.0, "")
		main._village_dawn()
		main._village_dawn()
		_set_levels()
		_note("village_built", {"structures": main.buildings.size(), "settlers": main.settlers.size(), "rooms": main._rooms.size()})
		return
	for i in mini(free.size(), plan.size()):
		var b = main._add_structure(plan[i], free[i])
		if plan[i] == "chest":
			b.items["wheat"] = 60
		if plan[i] == "field":
			b.set_growth(fmod(0.3 + 0.12 * i, 1.0))
	main._add_campfire(centre + Vector2(0, 24), 9999.0, "")
	main._village_dawn()
	main._village_dawn()
	_note("village_built", {"structures": main.buildings.size(), "settlers": main.settlers.size()})


## Phase 14C: ?benchLevel=2 or 3 (--benchLevel=): the benchmark village's
## buildings at that level, to measure upgraded settlements.
func _set_levels() -> void:
	var lv := PerfOverlay.url_value("benchLevel")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--benchLevel="):
			lv = arg.trim_prefix("--benchLevel=")
	if lv in ["2", "3"]:
		for b in main.buildings.values():
			if b.has_method("set_level"):
				b.set_level(int(lv))


## Phase 14B: whether a building you walk into fits on `c` (its tiles clear,
## none kept clear for another's door, its own door onto clear ground).
func _room_fits(kind: String, c: Vector2i, keep_clear: Dictionary) -> bool:
	var w = main.world
	for fc in Plans.cells(kind, c, 0):
		if keep_clear.has(fc) or not w.can_build(fc):
			return false
	if main._room_problem(kind, c, 0, true) != "":
		return false
	var room: Dictionary = Structure.room_for(w, kind, c, 0)
	var door: Vector2i = w.cell_of(Plans.to_world(Plans.door_point(kind), room["centre"], 0) * w.TILE)
	return w.can_build(door) and not keep_clear.has(door)


## Phase 14B: `p`, or the nearest clear tile's middle (not in a building).
func _clear_near(p: Vector2) -> Vector2:
	var w = main.world
	if w.is_walkable(p):
		return p
	var c: Vector2i = w.cell_of(p)
	for r in range(1, 10):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) == r and w.is_walkable(w.cell_center(c + Vector2i(dx, dz))):
					return w.cell_center(c + Vector2i(dx, dz))
	return p


## Recruits n soldiers, a mixed army (or only `only`, a kind).
func _recruit(n: int, only := "") -> void:
	var kinds := ["legionary", "legionary", "legionary", "legionary", "legionary", "legionary", "archer", "archer", "cavalry", "centurion"]
	for i in n:
		var spot: Vector2 = main.world.random_walkable_near(main.player.pos, 20.0, 80.0, main.rng)
		main._spawn_soldier(spot if spot != Vector2.INF else main.player.pos, -1.0, "follow", main.player.pos,
			only if only != "" else kinds[main.soldiers.size() % kinds.size()])
	main._reassign_slots()


# ---------- Measuring ----------

func _keep_alive() -> void:
	if _hud_fight:
		# Hits and swings, as in a fight (the HUD's damage and stamina feedback).
		if Engine.get_process_frames() % 20 == 0:
			main._hurt(6.0, "a wolf")
		main.player.spend_stamina(0.5)
		main.player.health = maxf(main.player.health, 30.0)
		main.player.hunger = 100.0
		main.player.warmth = 100.0
		main.player.sanity = 100.0
		return
	if _hud_resize and Engine.get_process_frames() % 15 == 0:
		var sizes := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1024, 768), Vector2i(1366, 768)]
		get_window().size = sizes[(Engine.get_process_frames() / 15) % sizes.size()]
	main.player.health = 100.0
	main.player.hunger = 100.0
	main.player.warmth = 100.0
	main.player.sanity = 100.0


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		_keep_alive()
		await get_tree().process_frame


## Measures the scene as it stands, standing still.
func _measure(scene: String) -> void:
	await _wait(WARMUP)
	await _sample(scene, Vector2.ZERO, Vector2.ZERO)
	if "--renderaudit" in OS.get_cmdline_user_args() or PerfOverlay.url_flag("renderaudit"):
		await _audit(scene)


## Phase 5E.1 (GRAPHICS_PHASE_5E1_RENDERING_OPTIMIZATION.md), only with
## ?renderaudit=1 (or --renderaudit): where this scene's draw calls and
## triangles come from. Each group of drawn things is hidden in turn and the
## frame measured again; the difference is that group's share (colour pass,
## shadow passes and lights together). Then the sun's shadows alone.
func _audit(scene: String) -> void:
	var groups := {}
	var stack: Array = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var gi := n as GeometryInstance3D
		if gi == null or not gi.visible or not gi.is_visible_in_tree():
			continue
		var g := _audit_group(gi)
		if not groups.has(g):
			groups[g] = {"nodes": [], "casters": 0, "instances": 0}
		groups[g]["nodes"].append(gi)
		if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			groups[g]["casters"] += 1
		if gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh:
			groups[g]["instances"] += (gi as MultiMeshInstance3D).multimesh.instance_count
	var base := await _audit_frames()
	var out := {"total_draws": base[0], "total_tris": base[1]}
	for g in groups:
		var list: Array = groups[g]["nodes"]
		for gi in list:
			gi.visible = false
		var less := await _audit_frames()
		for gi in list:
			gi.visible = true
		out[g] = {"nodes": list.size(), "casters": groups[g]["casters"], "instances": groups[g]["instances"],
			"draws": base[0] - less[0], "tris": base[1] - less[1]}
	main.sun.shadow_enabled = false
	var ns := await _audit_frames()
	main.sun.shadow_enabled = true
	out["sun_shadows"] = {"draws": base[0] - ns[0], "tris": base[1] - ns[1]}
	await _audit_frames()
	_note("audit_" + scene, out)


## Draw calls and primitives, the median of a few frames.
func _audit_frames() -> Array:
	await _frames(3)
	var d: Array = []
	var t: Array = []
	for i in 5:
		await get_tree().process_frame
		d.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		t.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	d.sort()
	t.sort()
	return [d[2], t[2]]


func _audit_group(gi: GeometryInstance3D) -> String:
	var w = main.world
	var n: Node = gi
	while n != null and n != main:
		if n == w._props_root:
			var k := String(gi.name)
			if k.ends_with("_shadow"):
				return "props_nature_shadow_proxy"
			if k.ends_with("_shadowfar"):
				return "props_nature_shadow_proxy_far"
			if k.ends_with("_far"):
				return "props_nature_far"
			if k.begins_with("tree") or k.begins_with("bush") or k in ["stump", "rock", "iron_rock", "rubble", "gold_rock"]:
				return "props_nature_near"
			if k.begins_with("rs_"):
				return "scatter_roadside"
			if k.begins_with("rk_"):
				return "scatter_rocks"
			if k.begins_with("gv_"):
				return "scatter_ground_veg"
			if k.begins_with("ep_") or k.begins_with("ru_"):
				return "scatter_env_props"
			return "props_other:" + k
		if n == w._grass:
			return "grass"
		if n == w._water or n == w._bed:
			return "water"
		if n == w:
			return "terrain" if gi is MeshInstance3D and w._meshes.values().has(gi) else "world_other:" + String(gi.name)
		if n.get_parent() == main.entities:
			var sc: Script = n.get_script()
			return "entity:" + (sc.resource_path.get_file().get_basename() if sc else String(n.name))
		n = n.get_parent()
	return "other:" + String(gi.name)


## Moves at riding pace through new chunks and measures the hitches.
func _measure_travel(scene: String, from: Vector2) -> void:
	# Head whichever way stays on land longest.
	var w = main.world
	var best_dir := Vector2.RIGHT
	var best_land := -1
	for k in 8:
		var d := Vector2.from_angle(k * TAU / 8.0)
		var land := 0
		for step in 40:
			if w.is_land(w.cell_of(from + d * step * 80.0)):
				land += 1
		if land > best_land:
			best_land = land
			best_dir = d
	_go(from)
	await _wait(WARMUP)
	await _sample(scene, from, best_dir * 220.0, TRAVEL)


func _sample(scene: String, from: Vector2, velocity: Vector2, seconds_to_run: float = SAMPLE) -> void:
	var ms: Array = []
	var draws: Array = []
	var prims: Array = []
	var objs: Array = []
	var crossing_ms: Array = []
	var render_cpu: Array = []
	var render_gpu: Array = []
	var process_ms: Array = []
	var vp := get_viewport().get_viewport_rid()
	var chunks := 0
	var start := Time.get_ticks_usec()
	var last := start
	var last_chunk: Vector2i = main.world._view_chunk
	while Time.get_ticks_usec() - start < int(seconds_to_run * 1e6):
		_keep_alive()
		if velocity != Vector2.ZERO:
			main.player.pos = from + velocity * ((Time.get_ticks_usec() - start) / 1e6)
			main.player.facing = velocity.normalized()
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var frame := (now - last) / 1000.0
		last = now
		ms.append(frame)
		draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		prims.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		objs.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
		render_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
		render_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		process_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		if main.world._view_chunk != last_chunk:
			last_chunk = main.world._view_chunk
			chunks += 1
			crossing_ms.append(frame)
	var seconds := (Time.get_ticks_usec() - start) / 1e6
	var sorted := ms.duplicate()
	sorted.sort()
	var r := {
		"scene": scene,
		"seconds": snappedf(seconds, 0.01),
		"frames": ms.size(),
		"fps_avg": snappedf(ms.size() / seconds, 0.1),
		"frame_ms_avg": snappedf(_avg(ms), 0.01),
		"frame_ms_p50": snappedf(_pct(sorted, 0.5), 0.01),
		"frame_ms_p95": snappedf(_pct(sorted, 0.95), 0.01),
		"frame_ms_p99": snappedf(_pct(sorted, 0.99), 0.01),
		"frame_ms_max": snappedf(float(sorted[-1]) if not sorted.is_empty() else 0.0, 0.01),
		# 1% low: the frame rate of the slowest 1% of frames (their average frame time).
		"fps_1pct_low": snappedf(1000.0 / maxf(_avg(sorted.slice(sorted.size() - maxi(sorted.size() / 100, 1))), 0.001), 0.1),
		"frames_over_33ms": ms.filter(func(f): return f > 33.4).size(),
		"frames_over_50ms": ms.filter(func(f): return f > 50.0).size(),
		"draw_calls_avg": roundi(_avg(draws)),
		"draw_calls_max": int(draws.max()) if not draws.is_empty() else 0,
		"primitives_avg": roundi(_avg(prims)),
		"primitives_max": int(prims.max()) if not prims.is_empty() else 0,
		"objects_avg": roundi(_avg(objs)),
		"process_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01),
		"render_cpu_ms_avg": snappedf(_avg(render_cpu), 0.01),
		"render_gpu_ms_avg": snappedf(_avg(render_gpu), 0.01),
		"cpu_process_ms_avg": snappedf(_avg(process_ms), 0.01),  # game logic per frame (CPU)
		"shadow_preset": main.sun_shadow_preset,
		"shadow_mode": main.sun.directional_shadow_mode,
		"shadow_atlas": int(main.SUN_SHADOWS[main.sun_shadow_preset]["atlas"]),
		"video_mem_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mem_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"buffer_mem_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0, 0.1),
		"static_mem_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"scene_meshes": _scene_meshes()[0],
		"scene_surfaces": _scene_meshes()[1],
		"props_drawn": _props_drawn(),
		"grass_clumps": main.world._grass.multimesh.instance_count,
		"prop_view": main.world.props_in_view(main.camera),
		"soldiers": main.soldiers.size(),
		"buildings": main.buildings.size(),
		"settlers": main.settlers.size(),
		"night": main.is_night(),
		"weather": main.weather_ctl.state if main.weather_ctl else "off",
		"particles": main.weather_ctl.particle_counts() if main.weather_ctl else {},
		# Phase 6D: the environmental effects' particles (leaves, motes, road
		# dust, embers) and how many fires are emitting.
		"effects": main.effects.particle_counts() if main.effects else {},
		# Phase 6C: the ambient sound: layers playing now (of 14 players), and which.
		"ambience_playing": main.ambience.playing().size() if main.ambience else -1,
		"ambience_layers": main.ambience.playing() if main.ambience else {},
		# Phase 6E: every sound player playing (ambience, fires, music...).
		"audio_players_playing": _audio_playing(),
	}
	if OS.has_feature("web"):
		var heap: Variant = JavaScriptBridge.eval(PerfOverlay.JS_MEMORY, true)
		r["js_heap_mb"] = snappedf(float(heap) / 1048576.0, 0.1) if typeof(heap) in [TYPE_INT, TYPE_FLOAT] and float(heap) > 0.0 else -1.0
	if velocity != Vector2.ZERO:
		r["chunks_crossed"] = chunks
		r["crossing_frame_ms"] = crossing_ms.map(func(f): return snappedf(f, 0.1))
	_note(scene, r)


func _note(label: String, data: Dictionary) -> void:
	data["label"] = label
	results.append(data)
	var line := JSON.stringify(data)
	print("PERF_RESULT " + line)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("(window.perfResults = window.perfResults || []).push(%s);" % line, true)


## Visible mesh nodes (MeshInstance3D and MultiMeshInstance3D) in the game,
## and their surfaces: each surface is a draw call per pass it's drawn in.
func _scene_meshes() -> Array:
	var meshes := 0
	var surfaces := 0
	var stack: Array = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var gi := n as GeometryInstance3D
		if gi == null or not gi.is_visible_in_tree():
			continue
		var mesh: Mesh = null
		if n is MeshInstance3D:
			mesh = (n as MeshInstance3D).mesh
		elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh:
			mesh = (n as MultiMeshInstance3D).multimesh.mesh
		if mesh:
			meshes += 1
			surfaces += mesh.get_surface_count()
	return [meshes, surfaces]


## Trees, rocks and bushes currently in the prop MultiMeshes (one per prop, not per part).
func _props_drawn() -> int:
	return main.world.drawn_prop_count()


static func _avg(a: Array) -> float:
	var t := 0.0
	for v in a:
		t += float(v)
	return t / maxf(a.size(), 1.0)


static func _pct(sorted: Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	return float(sorted[clampi(int(ceil(p * sorted.size())) - 1, 0, sorted.size() - 1)])
