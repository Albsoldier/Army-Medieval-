## Phase 6C (GRAPHICS_PHASE_6C_AMBIENT_AUDIO.md): the island's ambient sound:
## wind, forest, sea, shore and river, rain and storm, snow, and the village.
## Sound only: it reads the world, the weather (weather.gd), the clock and the
## season, and changes none of them.
##
## Buses (made here, all sent to the existing SFX bus, so the Sound switch
## still silences everything): Ambient (wind, forest, and the day and night
## ambience audio.gd already had), and under it Weather (rain, thunder), Water
## (sea, shore, river) and Village (activity, forge). The Ambient bus is the
## master ambience volume: set_volume_db() / set_enabled(), kept in the
## settings file; the in-game Settings dialog has an Ambience switch.
##
## Each layer is one player, made once (never more than one copy of a sound).
## Twice a second the controller looks around the player (how near the sea
## and shallow water are, how much forest, which buildings, the weather, the
## time and season) and sets each layer's target; ten times a second the
## volumes move towards their targets, so everything fades in and out. A
## silent layer is stopped (no mixing cost); one coming in starts at a random
## point of its loop, and the winds drift slightly in pitch, so the loops
## don't line up and repeat audibly.
extends Node

const PerfOverlay = preload("res://scripts/perf_overlay.gd")

const LOOK_EVERY := 0.5   # seconds between looking around
const STEP_EVERY := 0.1   # seconds between volume steps
const FADE := 1.6         # seconds for a volume to settle (about)
const SILENT := 0.0015    # gain below which a layer stops

## name -> [file, bus, base gain, 3D]
const LAYERS := {
	"wind_soft": ["res://sounds/amb_wind_soft.ogg", "Ambient", 0.55, false],
	"wind_strong": ["res://sounds/amb_wind_strong.ogg", "Ambient", 0.6, false],
	"snow_wind": ["res://sounds/amb_snow_wind.ogg", "Ambient", 0.55, false],
	"forest": ["res://sounds/amb_forest_rustle.ogg", "Ambient", 0.6, false],
	"rain_light": ["res://sounds/amb_rain_light.ogg", "Weather", 0.9, false],
	"rain_heavy": ["res://sounds/amb_rain_heavy.ogg", "Weather", 0.55, false],
	"rain_leaves": ["res://sounds/amb_rain_leaves.ogg", "Weather", 0.55, false],
	"rain_roof": ["res://sounds/amb_rain_roof.ogg", "Weather", 0.5, false],
	"ocean": ["res://sounds/amb_ocean_waves.ogg", "Water", 0.75, true],
	"shore": ["res://sounds/amb_shore_lap.ogg", "Water", 0.6, true],
	"river": ["res://sounds/amb_river.ogg", "Water", 0.55, true],
	"village": ["res://sounds/amb_village_loop.ogg", "Village", 0.9, false],
	"forge": ["res://sounds/amb_forge_loop.ogg", "Village", 0.6, true],
}
const THUNDER := preload("res://sounds/amb_thunder.ogg")

var main: Node
var enabled := true
var volume_db := 0.0
var _players := {}     # name -> AudioStreamPlayer / AudioStreamPlayer3D
var _target := {}      # name -> gain 0..1
var _gain := {}        # name -> current gain
var _thunder: AudioStreamPlayer
var _thunder_wait := -1.0
var _look_left := 0.0
var _t := 0.0
var _last_us := 0   # when the last step ran: fades go by real time, however slow the frames
var _rng := RandomNumberGenerator.new()   # our own: the game's random numbers are untouched
## What the last look found (for tests, the benchmark and the report).
var context := {}
## Phase 6E: how much it is winter and autumn (0..1), moving slowly to the
## season's: when the season turns at dawn, the cold wind and the autumn
## leaves come in over about 15 s instead of in a second. -1 until the first look.
var _winter := -1.0
var _autumn := -1.0
const SEASON_FADE := 15.0


func setup(p_main: Node) -> void:
	main = p_main
	_rng.seed = 6336
	_load_settings()
	_make_buses()
	for name in LAYERS:
		var spec: Array = LAYERS[name]
		var stream := load(spec[0]) as AudioStreamOggVorbis
		stream.loop = true
		var p: Node
		if spec[3]:
			var p3 := AudioStreamPlayer3D.new()
			# The volume is ours (by distance, below); the 3D player only
			# places the sound left or right of the listener.
			p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
			p3.max_distance = 0.0
			p3.panning_strength = 0.6
			p = p3
		else:
			p = AudioStreamPlayer.new()
		p.name = "Amb_" + name
		p.set("stream", stream)
		p.set("bus", spec[1])
		p.set("volume_db", -80.0)
		add_child(p)
		_players[name] = p
		_target[name] = 0.0
		_gain[name] = 0.0
	_thunder = AudioStreamPlayer.new()
	_thunder.name = "Amb_thunder"
	_thunder.stream = THUNDER
	_thunder.bus = "Weather"
	add_child(_thunder)
	# Thunder follows the weather's lightning (weather.gd), if it is there.
	if main.weather_ctl and main.weather_ctl.has_signal("lightning_struck"):
		main.weather_ctl.lightning_struck.connect(_on_lightning)
	var timer := Timer.new()
	timer.name = "Step"
	timer.wait_time = STEP_EVERY
	timer.autostart = true
	timer.timeout.connect(_step)
	add_child(timer)
	_apply_volume()


func _make_buses() -> void:
	for spec in [["Ambient", "SFX"], ["Weather", "Ambient"], ["Water", "Ambient"], ["Village", "Ambient"]]:
		if AudioServer.get_bus_index(spec[0]) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, spec[0])
		AudioServer.set_bus_send(AudioServer.get_bus_index(spec[0]), spec[1])


# ---------- The master ambience control ----------

func set_enabled(on: bool) -> void:
	enabled = on
	_apply_volume()
	_save_settings()


func set_volume_db(db: float) -> void:
	volume_db = clampf(db, -40.0, 6.0)
	_apply_volume()
	_save_settings()


func _apply_volume() -> void:
	var i := AudioServer.get_bus_index("Ambient")
	AudioServer.set_bus_mute(i, not enabled)
	AudioServer.set_bus_volume_db(i, volume_db)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(main.audio.SETTINGS_PATH) == OK:
		enabled = bool(cfg.get_value("audio", "ambience", true))
		volume_db = float(cfg.get_value("audio", "ambience_db", 0.0))


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(main.audio.SETTINGS_PATH)
	cfg.set_value("audio", "ambience", enabled)
	cfg.set_value("audio", "ambience_db", volume_db)
	cfg.save(main.audio.SETTINGS_PATH)


# ---------- Ten times a second ----------

func _step() -> void:
	if main == null or main.player == null:
		return
	# The real time since the last step: the timer can't fire more than once a
	# frame, so on a slow machine (or a slow frame) a step covers more time.
	var now := Time.get_ticks_usec()
	var dt := STEP_EVERY if _last_us == 0 else clampf((now - _last_us) / 1e6, 0.0, 2.0)
	_last_us = now
	_t += dt
	_look_left -= dt
	if _look_left <= 0.0:
		_look_left = LOOK_EVERY
		_look()
	var w := 1.0 - exp(-dt / (FADE / 3.0))
	for name in _players:
		var g: float = _gain[name]
		g = lerpf(g, float(_target[name]), w)
		if absf(g - float(_target[name])) < 0.0005:
			g = float(_target[name])
		_gain[name] = g
		var p: Node = _players[name]
		var spec: Array = LAYERS[name]
		if g <= SILENT:
			if p.get("playing"):
				p.call("stop")
			continue
		p.set("volume_db", linear_to_db(g * float(spec[2])))
		if name.begins_with("wind") or name == "snow_wind":
			p.set("pitch_scale", 1.0 + 0.03 * sin(_t * 0.07 + name.length()))  # the wind never quite repeats
		if not p.get("playing"):
			var length: float = (p.get("stream") as AudioStream).get_length()
			p.call("play", _rng.randf() * length)
	if _thunder_wait > 0.0:
		_thunder_wait -= dt
		if _thunder_wait <= 0.0 and enabled:
			_thunder.pitch_scale = _rng.randf_range(0.8, 1.1)
			_thunder.volume_db = _rng.randf_range(-6.0, 0.0)
			_thunder.play()


## Distant lightning (weather.gd): thunder a little later, never at once.
func _on_lightning() -> void:
	_thunder_wait = _rng.randf_range(0.8, 3.0)


# ---------- Twice a second: what is around the player ----------

func _look() -> void:
	var w = main.world
	var pos: Vector2 = main.player.pos
	var c0: Vector2i = w.cell_of(pos)
	# Sea and shallow water: the nearest of each, looking out in 16 directions.
	var deep_d := 999.0
	var deep_at := Vector2i.ZERO
	var shallow_d := 999.0
	var shallow_at := Vector2i.ZERO
	for r in [1, 2, 4, 7, 11, 16, 22, 30, 40]:
		for k in 16:
			var a := TAU * k / 16.0
			var c := c0 + Vector2i(roundi(cos(a) * r), roundi(sin(a) * r))
			var t: int = w.terrain_at(c)
			if t == w.DEEP and r < deep_d:
				deep_d = r
				deep_at = c
			elif t == w.WATER and r < shallow_d:
				shallow_d = r
				shallow_at = c
	# Forest: how much of the ground around is forest, and how many trees
	# stand around (a wood on grassland counts too).
	var forest := 0
	var trees := 0
	var samples := 0
	for dz in range(-9, 10, 3):
		for dx in range(-9, 10, 3):
			samples += 1
			var c := c0 + Vector2i(dx, dz)
			if w.terrain_at(c) == w.FOREST:
				forest += 1
			if w.prop_type(c) == "tree":
				trees += 1
	var forest_f := clampf(maxf(float(forest) / samples, float(trees) / samples * 2.5), 0.0, 1.0)
	# The village: buildings near, and the nearest forge.
	var near := 0
	var forge_d := 999.0
	var forge_at := Vector2i.ZERO
	for cell in main.buildings:
		var d := Vector2(cell - c0).length()
		if d < 30.0:
			near += 1
		if main.buildings[cell].kind == "forge" and d < forge_d:
			forge_d = d
			forge_at = cell
	var village := clampf(float(near) / 12.0, 0.0, 1.0)
	# The weather (weather.gd, phase 6A), the time and the season.
	var rain := 0.0
	var wind := 1.0
	var snow := 0.0
	var storm := 0.0
	if main.weather_ctl:
		var cur: Dictionary = main.weather_ctl.cur
		rain = float(cur["rain"])
		wind = float(cur["wind"])
		snow = float(cur["snow"])
		storm = float(cur["storm"])
	var n: float = main.night_amount()
	var t_day: float = main.clock / main.DAY_LENGTH
	# The morning calm rises through the dawn and settles by mid-morning
	# (Phase 6E: continuous across the day's rollover, so no step at dawn).
	var morning := 0.0
	if t_day >= 0.92:
		morning = smoothstep(0.92, 1.0, t_day)
	elif t_day < 0.3:
		morning = 1.0 - smoothstep(0.0, 0.2, t_day)
	var season: String = w.season
	var winter_to := 1.0 if season == "winter" else 0.0
	var autumn_to := 1.0 if season == "autumn" else 0.0
	if _winter < 0.0:
		_winter = winter_to
		_autumn = autumn_to
	else:
		_winter = move_toward(_winter, winter_to, LOOK_EVERY / SEASON_FADE)
		_autumn = move_toward(_autumn, autumn_to, LOOK_EVERY / SEASON_FADE)
	var winter := _winter
	var open_f := 1.0 - forest_f
	var coast := clampf(1.0 - deep_d / 32.0, 0.0, 1.0)
	# Phase 6E: the weather's own measure of wind (the one the effects use).
	var windy := clampf((wind - 1.0) / 2.0, 0.0, 1.0)
	if main.weather_ctl:
		windy = main.weather_ctl.windy()

	# Wind: gentle in the open, stronger by the sea, through the trees in the
	# forest, strong in storms; calmer in the morning and at night; in winter
	# and snow a colder, hollow wind instead.
	var calm := (1.0 - 0.35 * morning) * (1.0 - 0.3 * n)
	var soft := (0.3 + 0.35 * open_f + 0.35 * coast) * calm * (1.0 - windy) * (1.0 - 0.7 * maxf(winter, snow))
	soft *= 1.0 + 0.15 * _autumn
	_target["wind_soft"] = clampf(soft, 0.0, 1.0)
	_target["wind_strong"] = clampf(windy * (0.65 + 0.35 * open_f) + coast * 0.3 * windy + storm * 0.2, 0.0, 1.0)
	_target["snow_wind"] = clampf((0.25 + 0.35 * open_f) * winter * calm + snow * 0.6, 0.0, 1.0)
	# Leaves: in the forest, more with the wind; fewer in winter (bare oaks).
	_target["forest"] = clampf(forest_f * (0.45 + 0.55 * windy) * (1.0 - 0.55 * winter) * (1.0 + 0.2 * _autumn), 0.0, 1.0)
	# Rain: light and heavy cross over; on leaves in the forest, on roofs in
	# the village.
	var light := clampf(rain / 0.3, 0.0, 1.0) * (1.0 - clampf((rain - 0.45) / 0.4, 0.0, 1.0))
	var heavy := clampf((rain - 0.35) / 0.5, 0.0, 1.0)
	_target["rain_light"] = light
	_target["rain_heavy"] = heavy
	_target["rain_leaves"] = clampf(rain * 1.4, 0.0, 1.0) * forest_f
	_target["rain_roof"] = clampf(rain * 1.4, 0.0, 1.0) * village
	# The sea: louder near it and in the wind (never frozen); the shore's
	# lapping close to any water's edge; the river and lakes near shallow
	# water, silent when it freezes in winter.
	_target["ocean"] = clampf(pow(coast, 1.4) * (0.75 + 0.25 * windy + 0.15 * storm), 0.0, 1.0)
	var edge: float = minf(deep_d, shallow_d if winter < 0.5 else 999.0)
	_target["shore"] = clampf(1.0 - edge / 9.0, 0.0, 1.0) * (1.0 - 0.5 * rain)
	# (Shallow water by the sea is the sea's own edge: no river there.)
	_target["river"] = clampf(1.0 - shallow_d / 14.0, 0.0, 1.0) * (1.0 - winter) * clampf((deep_d - 14.0) / 14.0, 0.0, 1.0)
	# The village: work by day, quiet at night and in heavy rain; the forge
	# nearby.
	_target["village"] = village * (1.0 - n) * (1.0 - 0.5 * heavy)
	_target["forge"] = clampf(1.0 - forge_d / 20.0, 0.0, 1.0) * (1.0 - 0.6 * n)
	# Where the water and the forge are, for left and right.
	(_players["ocean"] as Node3D).global_position = w.to_3d(w.cell_center(deep_at))
	(_players["shore"] as Node3D).global_position = w.to_3d(w.cell_center(deep_at if deep_d <= shallow_d else shallow_at))
	(_players["river"] as Node3D).global_position = w.to_3d(w.cell_center(shallow_at))
	(_players["forge"] as Node3D).global_position = w.to_3d(w.cell_center(forge_at))
	if OS.has_feature("web") and PerfOverlay.enabled():
		# Developers (?perf=1): what plays, for the browser tests.
		JavaScriptBridge.eval("window.llAmbience = %s;" % JSON.stringify({"playing": playing(), "players": player_count(),
			"enabled": enabled, "volume_db": volume_db}), true)
	context = {"sea_m": deep_d, "shallow_m": shallow_d, "forest": snappedf(forest_f, 0.01), "buildings_near": near,
		"forge_m": forge_d, "rain": snappedf(rain, 0.01), "wind": snappedf(wind, 0.01), "night": snappedf(n, 0.01), "season": season}


## For tests and the benchmark: the layers playing now (audibly: fading tails
## below -40 dB aren't counted), and their gains.
func playing() -> Dictionary:
	var out := {}
	for name in _players:
		if (_players[name] as Node).get("playing") and float(_gain[name]) > 0.01:
			out[name] = snappedf(float(_gain[name]), 0.01)
	if _thunder.playing:
		out["thunder"] = 1.0
	return out


func player_count() -> int:
	return _players.size() + 1
