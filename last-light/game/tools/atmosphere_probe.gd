## Phase 6E (GRAPHICS_PHASE_6E_WORLD_ATMOSPHERE_POLISH.md): plays the weather,
## day/night and season transitions one after another, at a fixed 30 frames a
## second, and records every frame what the atmosphere does: the weather's
## values, the fog, the light, the particles (weather and effects) and every
## ambient sound's volume. Then, per transition: the largest change from one
## frame to the next (a pop, a flicker or a sudden disappearance would show
## as a big one), what is still there after it settles (lingering effects),
## duplicated sounds, and objects and memory before and after.
##   godot --headless --path last-light/game --max-fps 30 --script res://tools/atmosphere_probe.gd
## (Headless: nothing is drawn, but every value that drives the drawing and
## the sound is computed as in the game. --max-fps 30 keeps it in real time:
## the ambient sound fades by the real clock, so a faster-than-real run
## would make the sound look slower than it is.) Prints PROBE <json> per transition;
## with $PROBE_CSV set, also writes every frame there.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")

var main: Node
var _rows: Array = []
var _csv := ""


func _initialize() -> void:
	_csv = OS.get_environment("PROBE_CSV")
	create_timer(5400.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	main.hud.toggle_help()
	main.bench_mode = true
	main.rng.seed = 20261124
	var bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	for wolf in main.wolves.duplicate():
		wolf.queue_free()
	main.wolves.clear()
	bench._go(spots["village"])
	bench._build_village(spots["village"])
	main.player.torch_time = 0.0
	var w = main.weather_ctl
	if w == null:
		print("PROBE_SKIP no weather (?weather=0)")
		quit(0)
		return
	main.zoom = 1.0
	_set_time(0.25)
	main.world.set_season("summer")
	main._update_weather()
	w.set_weather("clear", true)
	await _frames(90)
	var obj0 := Performance.get_monitor(Performance.OBJECT_COUNT)
	var mem0 := Performance.get_monitor(Performance.MEMORY_STATIC)
	# name, season, weather from, weather to, seconds (the transition is 25 s)
	var weather_runs := [
		["summer clear -> light rain", "summer", "clear", "light_rain", 40],
		["summer light rain -> heavy rain", "summer", "", "heavy_rain", 40],
		["summer heavy rain -> storm", "summer", "", "storm", 40],
		["summer storm -> clear", "summer", "", "clear", 45],
		["summer clear -> fog", "summer", "", "fog", 40],
		["summer fog -> clear", "summer", "", "clear", 40],
		["autumn clear -> storm (forest)", "autumn", "clear", "storm", 40],
		["autumn storm -> clear (forest)", "autumn", "", "clear", 45],
		["winter light snow -> heavy snow", "winter", "light_snow", "snow", 40],
		["winter heavy snow -> clear", "winter", "", "clear", 45],
		["spring clear -> light rain", "spring", "clear", "light_rain", 40],
		["spring light rain -> clear", "spring", "", "clear", 45],
	]
	for r in weather_runs:
		if String(r[0]).contains("forest"):
			bench._go(spots["forest"])
		else:
			bench._go(spots["village"])
		main.world.set_season(r[1])
		main._update_weather()
		_set_time(0.25)
		if r[2] != "":
			w.set_weather(r[2], true)
			await _frames(60)
		w.set_weather(r[3])
		await _record(r[0], int(r[4]) * 30, w)
	bench._go(spots["village"])
	w.set_weather("clear", true)
	main.world.set_season("spring")
	main._update_weather()
	# Dusk and dawn, by the game's own clock (dusk takes 96 s, dawn 77 s).
	_set_time(0.57)
	await _record("dusk (day -> night), clear", 110 * 30, w)
	_set_time(0.91)
	await _record("dawn (night -> day), clear", 90 * 30, w)
	# A new season by the game's own day rollover: the last seconds of the
	# last autumn day, into the first of winter, in the autumn's weather.
	main.day = 3 * main.DAYS_PER_SEASON   # the last day of autumn (days 7-9)
	main.world.set_season(main.season_of(main.day))
	main._update_weather()
	w.forced = ""   # the days' own weather from here on
	main.clock = main.DAY_LENGTH - 5.0
	await _record("season change at the day's rollover (autumn -> winter)", 45 * 30, w)
	var obj1 := Performance.get_monitor(Performance.OBJECT_COUNT)
	var mem1 := Performance.get_monitor(Performance.MEMORY_STATIC)
	print("PROBE_TOTAL ", JSON.stringify({"objects_before": obj0, "objects_after": obj1,
		"static_mem_mb_before": snappedf(mem0 / 1048576.0, 0.01), "static_mem_mb_after": snappedf(mem1 / 1048576.0, 0.01)}))
	if _csv != "":
		var f := FileAccess.open(_csv, FileAccess.WRITE)
		if f:
			f.store_string("\n".join(_rows))
	print("PROBE_DONE")
	quit(0)


func _set_time(frac: float) -> void:
	main.clock = main.DAY_LENGTH * frac
	main._update_lighting()


func _frames(n: int) -> void:
	for i in n:
		main.player.health = 100.0
		main.player.hunger = 100.0
		main.player.warmth = 100.0
		await process_frame


## Records `frames` frames of the atmosphere and prints what happened.
func _record(label: String, frames: int, w) -> void:
	var prev := {}
	var jumps := {}
	var flash_frames := 0
	var dup_sounds := 0
	var obj_start := Performance.get_monitor(Performance.OBJECT_COUNT)
	var mem_start := Performance.get_monitor(Performance.MEMORY_STATIC)
	var t_start := Time.get_ticks_msec()
	var last := {}
	for f in frames:
		main.player.health = 100.0
		main.player.hunger = 100.0
		main.player.warmth = 100.0
		await process_frame
		var s := _sample(w)
		if _csv != "":
			if _rows.is_empty():
				_rows.append("label,frame," + ",".join(s.keys()))
			_rows.append("%s,%d,%s" % [label.replace(",", ";"), f, ",".join(s.values().map(func(v): return str(snappedf(float(v), 0.0001))))])
		var flashing: bool = float(w._flash) > 0.0
		if flashing:
			flash_frames += 1
		for k in s:
			if prev.has(k):
				var d := absf(float(s[k]) - float(prev[k]))
				# Lightning lights the scene for a moment by design: its
				# frames don't count as flicker for the light and the sky.
				if flashing and (k in ["sun", "ambient", "sky", "rain_tint"]):
					continue
				if d > float(jumps.get(k, 0.0)):
					jumps[k] = d
		prev = s
		dup_sounds = maxi(dup_sounds, _duplicate_sounds())
		last = s
	var out := {"transition": label, "seconds": frames / 30.0, "flash_frames": flash_frames,
		"duplicate_sounds_max": dup_sounds, "objects_change": int(Performance.get_monitor(Performance.OBJECT_COUNT) - obj_start),
		"static_mem_change_mb": snappedf((Performance.get_monitor(Performance.MEMORY_STATIC) - mem_start) / 1048576.0, 0.01),
		"real_seconds": snappedf((Time.get_ticks_msec() - t_start) / 1000.0, 0.1)}
	var j := {}
	for k in jumps:
		j[k] = snappedf(float(jumps[k]), 0.0001)
	out["largest_frame_step"] = j
	out["at_end"] = last
	out["playing_at_end"] = main.ambience.playing() if main.ambience else {}
	print("PROBE ", JSON.stringify(out))


## The values that drive what you see and hear, this frame.
func _sample(w) -> Dictionary:
	var s := {}
	for k in ["rain", "snow", "wind", "fog", "cloud", "wet", "storm", "mist"]:
		s[k] = float(w.cur[k])
	s["fog_begin"] = main.env.fog_depth_begin
	s["fog_end"] = main.env.fog_depth_end
	s["sun"] = main.sun.light_energy
	s["ambient"] = main.env.ambient_light_energy
	s["sky"] = main.sky_mat.sky_horizon_color.get_luminance()
	if main.world._terrain_mat:
		s["ground_snow"] = float(main.world._terrain_mat.get_shader_parameter("snow"))
		s["ground_autumn"] = float(main.world._terrain_mat.get_shader_parameter("autumn"))
	var pc: Dictionary = w.particle_counts()
	# Particle densities as a share of their maximum (0..1).
	s["p_rain"] = float(pc.get("rain", 0)) / float(w._rain.amount)
	s["p_snow"] = float(pc.get("snow", 0)) / float(w._snow.amount)
	if main.effects:
		var fx: Dictionary = main.effects.particle_counts()
		s["p_leaves"] = float(fx["leaves"]) / float(main.effects._leaves.amount)
		s["p_motes"] = float(fx["motes"]) / float(main.effects._motes.amount)
		s["p_dust"] = float(fx["road_dust"]) / float(main.effects._dust.amount)
		s["fires"] = float(fx["fires_emitting"])
	if main.ambience:
		for name in main.ambience._gain:
			s["a_" + name] = float(main.ambience._gain[name])
		s["a_playing"] = float(main.ambience.playing().size())
	return s


## Sounds playing more than once at the same time: the same stream in two
## players (thunder and the fire crackles may overlap by design, so only
## looping streams count).
func _duplicate_sounds() -> int:
	var seen := {}
	var dups := 0
	var stack: Array = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if (n is AudioStreamPlayer or n is AudioStreamPlayer3D) and n.get("playing"):
			var st: AudioStream = n.get("stream")
			if st is AudioStreamOggVorbis and (st as AudioStreamOggVorbis).loop and not n.get_parent() is Node3D:
				var key := st.resource_path
				if seen.has(key):
					dups += 1
				seen[key] = true
	return dups
