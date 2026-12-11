## Phase 6A (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md): the weather. Visual only:
## nothing here changes gameplay, movement, visibility for the AI, saves or
## the network. main.gd makes one, and it does everything else.
##
## Weather states: clear, light rain, heavy rain, storm, fog, snow. Each is a
## set of targets (how much rain or snow, the wind, cloud, fog, wetness,
## lightning); the current values move smoothly towards them, so a change of
## weather takes TRANSITION seconds and nothing switches abruptly.
##
## Which weather: picked from the island's seed, the day and the quarter of
## the day, with odds by season (winter snows, autumn rains more, summer is
## mostly clear). The same on every machine and after loading a game, and
## nothing about it is saved. Developers: ?weather=rain (clear, light_rain,
## rain, heavy_rain, storm, fog, snow) holds one; ?weather=0 is the game
## without this system (the seasonal snowflakes and leaves only).
##
## What it drives:
##  - rain and snow: one GPU particle system each, following the camera,
##    their density by amount_ratio (no particles made or freed as it changes);
##  - global shader uniforms (project.godot [shader_globals]): weather_wind and
##    weather_lean (the trees', bushes' and grass's existing sway, stronger and
##    leaning), weather_wet and weather_rain (wet ground, puddles, splashes,
##    rings on water, wet rock, wood and leaves), weather_mist (low mist);
##  - the light, on top of main.gd's day and night: overcast skies, softer
##    shadows, closer fog, lightning flashes in storms;
##  - the buildings' few shared materials: darker and glossier when wet.
extends Node3D

## Phase 6C (GRAPHICS_PHASE_6C_AMBIENT_AUDIO.md): when lightning strikes, for the
## thunder (ambience.gd). Sound only listens; nothing here changes for it.
signal lightning_struck

const TRANSITION := 25.0   # seconds for one weather to become another
const PERIODS_PER_DAY := 4  # the weather can change four times a day

## Targets per state. rain/snow: particle density (0-1); wind: sway multiplier
## (1 = as before); cloud: overcast (0-1); fog: closer fog (0-1); wet: how wet
## things get (0-1); storm: lightning (0-1); mist: low mist (0-1).
const STATES := {
	"clear":      {"rain": 0.0, "snow": 0.0, "wind": 1.0, "cloud": 0.0, "fog": 0.0, "wet": 0.0, "storm": 0.0, "mist": 0.0},
	"light_rain": {"rain": 0.3, "snow": 0.0, "wind": 1.35, "cloud": 0.4, "fog": 0.2, "wet": 0.65, "storm": 0.0, "mist": 0.2},
	"heavy_rain": {"rain": 0.8, "snow": 0.0, "wind": 1.9, "cloud": 0.65, "fog": 0.35, "wet": 1.0, "storm": 0.0, "mist": 0.3},
	"storm":      {"rain": 1.0, "snow": 0.0, "wind": 3.0, "cloud": 0.85, "fog": 0.45, "wet": 1.0, "storm": 1.0, "mist": 0.3},
	"fog":        {"rain": 0.0, "snow": 0.0, "wind": 0.6, "cloud": 0.35, "fog": 1.0, "wet": 0.2, "storm": 0.0, "mist": 1.0},
	"snow":       {"rain": 0.0, "snow": 1.0, "wind": 1.6, "cloud": 0.5, "fog": 0.45, "wet": 0.0, "storm": 0.0, "mist": 0.2},
	# Winter's ordinary days: the light snowfall winter always had.
	"light_snow": {"rain": 0.0, "snow": 0.3, "wind": 1.1, "cloud": 0.15, "fog": 0.1, "wet": 0.0, "storm": 0.0, "mist": 0.0},
}
const NAMES := {"rain": "light_rain"}  # short names developers may type
## Odds per season (they needn't add up to 1).
const ODDS := {
	"spring": {"clear": 0.45, "light_rain": 0.25, "heavy_rain": 0.1, "storm": 0.05, "fog": 0.15},
	"summer": {"clear": 0.65, "light_rain": 0.1, "heavy_rain": 0.05, "storm": 0.1, "fog": 0.1},
	"autumn": {"clear": 0.35, "light_rain": 0.2, "heavy_rain": 0.15, "storm": 0.1, "fog": 0.2},
	"winter": {"light_snow": 0.5, "snow": 0.3, "fog": 0.15, "clear": 0.05},
}
const RAIN_MAX := 4000
const SNOW_MAX := 2400
## Phase 6D: with the effects on, a denser, more visible snowfall (up to 5,000
## flakes; winter's ordinary light snow about 2,000).
const SNOW_MAX_FX := 7000
var _fx_snow := false
const WIND_DIR := Vector2(0.8, 0.6)  # the way the wind blows (x, z)

var main: Node
var forced := ""          # a state held by ?weather=, or "" to follow the days
var transition := TRANSITION
var state := "clear"
var cur := {}             # current values, moving towards STATES[state]
var _rain: GPUParticles3D
var _snow: GPUParticles3D
var _rain_mat: ParticleProcessMaterial
var _snow_mat: ParticleProcessMaterial
var _rain_draw: ShaderMaterial
var _bolt: MeshInstance3D
var _rng := RandomNumberGenerator.new()  # our own: the game's random numbers are untouched
var _flash := 0.0
var _flash_t := 0.0
var _next_strike := 8.0
var _wet_applied := -1.0
var _building_mats: Array = []  # [material, its own colour, its own roughness]


func setup(p_main: Node, p_forced: String) -> void:
	main = p_main
	forced = NAMES.get(p_forced, p_forced)
	if forced != "" and not STATES.has(forced):
		forced = ""
	_rng.seed = 6061
	state = forced if forced != "" else _scheduled()
	cur = (STATES[state] as Dictionary).duplicate()
	_make_rain()
	_make_snow()
	_make_bolt()
	process_priority = 900  # after main.gd has moved the camera


## The weather the days call for now.
func _scheduled() -> String:
	var season: String = main.world.season
	var period := int(float(main.clock) / main.DAY_LENGTH * PERIODS_PER_DAY)
	var h: int = hash([int(main.world.seed_value), int(main.weather_day()) if main.has_method("weather_day") else int(main.day), period, "weather"])
	var roll := float(absi(h) % 100000) / 100000.0
	var odds: Dictionary = ODDS.get(season, ODDS["spring"])
	var total := 0.0
	for k in odds:
		total += float(odds[k])
	var acc := 0.0
	for k in odds:
		acc += float(odds[k]) / total
		if roll < acc:
			return k
	return odds.keys()[0]


func set_weather(name: String, immediate := false) -> void:
	name = NAMES.get(name, name)
	if not STATES.has(name):
		return
	forced = name
	state = name
	if immediate:
		cur = (STATES[state] as Dictionary).duplicate()


func _process(delta: float) -> void:
	if main == null:
		return
	if forced == "":
		state = _scheduled()
	var target: Dictionary = STATES[state]
	var step := delta / maxf(transition, 0.01)
	for k in target:
		var to: float = target[k]
		var rate := step
		if k == "wet" and to < float(cur[k]):
			rate = step * 0.25  # things dry more slowly than they get wet
		cur[k] = move_toward(float(cur[k]), to, rate * maxf(1.0, absf(to - float(cur[k]))))
	_update_particles()
	_update_lightning(delta)
	_update_globals()
	_update_buildings()
	# The day's light, then ours on top (apply_light). Phase 6E: only when the
	# game's clock hasn't lit this frame already (it does every frame while
	# you play; in menus and dialogs the clock stops and this keeps the
	# weather's light moving).
	if main.lit_frame != Engine.get_process_frames():
		main._update_lighting()


## Where the falling rain and snow should be: around what the camera looks at.
func _focus() -> Vector3:
	var cam: Camera3D = main.camera
	if main.first_person:
		return cam.global_position + -cam.global_transform.basis.z * 6.0
	return main.player.position


func _zoom_t() -> float:
	return clampf((float(main.zoom) - 0.55) / (3.2 - 0.55), 0.0, 1.0)


## Phase 6E: the atmosphere quality (Settings, "Weather effects": full = 1,
## light = 0.5): fewer raindrops and snowflakes. Changing it restarts them.
func set_quality(q: float) -> void:
	_rain.amount = maxi(1, int(RAIN_MAX * q))
	_snow.amount = maxi(1, int((SNOW_MAX_FX if _fx_snow else SNOW_MAX) * q))


## Phase 6E: the one wind every effect follows (rain, snow, and in
## effects.gd leaves, dust and embers): the way it blows, in metres a second
## of drift, from the current wind. About 1 m/s on a clear day, 5 m/s in a
## storm; none in still fog.
func wind_drift() -> Vector3:
	return Vector3(WIND_DIR.x, 0.0, WIND_DIR.y) * maxf(float(cur["wind"]) - 0.6, 0.0) * 2.4


## Phase 6E: how windy it is, 0 (an ordinary day or calmer) to 1 (a storm),
## for what grows with the wind (leaves, dust, the strong wind's sound).
func windy() -> float:
	return clampf((float(cur["wind"]) - 1.0) / 2.0, 0.0, 1.0)


func _update_particles() -> void:
	var focus := _focus()
	var z := _zoom_t()
	var drift := wind_drift()
	# Rain: falls about 15 m a second; starts upwind so it drifts into view.
	# Zoomed out, the camera is high up: the rain starts higher and deeper,
	# so it fills the air between the camera and the ground.
	var rain := float(cur["rain"])
	_rain.emitting = rain > 0.003
	if _rain.emitting:
		_rain.amount_ratio = clampf(rain, 0.0, 1.0)
		_rain.global_position = focus + Vector3(0, lerpf(14.0, 26.0, z), 0) - drift * 0.9
		_rain_mat.emission_box_extents = Vector3(lerpf(13.0, 28.0, z), lerpf(1.0, 9.0, z), lerpf(13.0, 28.0, z))
		_rain_mat.gravity = Vector3(drift.x, -9.8, drift.z)
		_rain_draw.set_shader_parameter("tint", _rain_tint())
	var snow := float(cur["snow"])
	_snow.emitting = snow > 0.003
	if _snow.emitting:
		_snow.amount_ratio = clampf(snow, 0.0, 1.0)
		_snow.global_position = focus + Vector3(0, 9.0, 0) - drift * 2.5
		_snow_mat.emission_box_extents = Vector3(lerpf(20.0, 32.0, z), 1.0, lerpf(20.0, 32.0, z))
		if _fx_snow:
			# Phase 6D: light snow fuller (0.3 -> 0.4), and zoomed out the flakes
			# start higher and deeper, filling the air between camera and ground.
			_snow.amount_ratio = clampf(pow(snow, 0.75), 0.0, 1.0)
			# Flakes fall at a steady pace (no gravity pull) and reach the ground
			# about when they die, so none spend their life hidden under it.
			_snow.global_position = focus + Vector3(0, lerpf(11.0, 22.0, z), 0) - drift * 2.5
			_snow_mat.emission_box_extents = Vector3(lerpf(18.0, 30.0, z), lerpf(2.0, 7.0, z), lerpf(18.0, 30.0, z))
		_snow_mat.gravity = Vector3(drift.x * 0.35, 0.0 if _fx_snow else -0.5, drift.z * 0.35)


## Rain takes the colour of the light: pale grey by day, dim at night.
func _rain_tint() -> Color:
	var n: float = main.night_amount()
	var c := Color(0.72, 0.76, 0.82).lerp(Color(0.16, 0.18, 0.24), n)
	c.a = 0.42 + 0.1 * float(cur["rain"])
	return c.lightened(_flash * 0.4)


func _update_lightning(delta: float) -> void:
	var storm := float(cur["storm"])
	_flash = maxf(_flash - delta * 6.0, 0.0)
	if _flash_t > 0.0:
		_flash_t -= delta
		# A second, weaker pulse a moment after the first, as lightning does.
		if _flash_t <= 0.0:
			_flash = maxf(_flash, 0.55)
	_bolt.visible = _flash > 0.35
	if storm < 0.5:
		return
	_next_strike -= delta
	if _next_strike <= 0.0:
		_next_strike = _rng.randf_range(7.0, 18.0)
		lightning_struck.emit()
		_flash = 1.0
		_flash_t = _rng.randf_range(0.12, 0.22)
		# Far off, low over the horizon, somewhere around the camera.
		var cam: Camera3D = main.camera
		var a := _rng.randf() * TAU
		_bolt.global_position = Vector3(cam.global_position.x + cos(a) * 110.0, 0.0, cam.global_position.z + sin(a) * 110.0)
		_bolt.rotation = Vector3(0.0, _rng.randf() * TAU, _rng.randf_range(-0.15, 0.15))


func _update_globals() -> void:
	var wind := float(cur["wind"])
	RenderingServer.global_shader_parameter_set("weather_wind", wind)
	RenderingServer.global_shader_parameter_set("weather_lean", maxf(wind - 1.0, 0.0) * 0.35)
	RenderingServer.global_shader_parameter_set("weather_wind_dir", WIND_DIR)
	RenderingServer.global_shader_parameter_set("weather_wet", float(cur["wet"]))
	RenderingServer.global_shader_parameter_set("weather_rain", float(cur["rain"]))
	RenderingServer.global_shader_parameter_set("weather_mist", _mist())
	var cam_dist: float = main.camera.global_position.distance_to(_focus())
	RenderingServer.global_shader_parameter_set("weather_mist_near", cam_dist + 4.0)
	RenderingServer.global_shader_parameter_set("weather_mist_color", main.env.fog_light_color)


## Low mist: the weather's, plus morning mist from dawn into the morning on
## days without rain.
func _mist() -> float:
	var t: float = main.clock / main.DAY_LENGTH
	var morning := 0.0
	if t > 0.9:
		morning = smoothstep(0.9, 0.97, t)
	elif t < 0.16:
		morning = 1.0 - smoothstep(0.06, 0.16, t)
	morning *= 0.55 * (1.0 - clampf(float(cur["rain"]) * 2.0, 0.0, 1.0))
	return maxf(float(cur["mist"]), morning)


## Called by main.gd at the end of _update_lighting(), on its fresh values.
func apply_light() -> void:
	var cloud := float(cur["cloud"])
	var n: float = main.night_amount()
	var day_cloud := cloud * (1.0 - 0.7 * n)  # by night it's dark either way
	var sun: DirectionalLight3D = main.sun
	var env: Environment = main.env
	var sky: ProceduralSkyMaterial = main.sky_mat
	sun.light_energy *= 1.0 - 0.6 * day_cloud
	sun.light_color = sun.light_color.lerp(Color(0.78, 0.8, 0.84), 0.6 * day_cloud)
	sun.shadow_opacity = 1.0 - 0.55 * cloud
	var grey := Color(0.5, 0.53, 0.57).lerp(Color(0.05, 0.06, 0.08), n).darkened(0.35 * cloud)
	sky.sky_top_color = sky.sky_top_color.lerp(grey.darkened(0.15), minf(1.1 * cloud, 1.0))
	sky.sky_horizon_color = sky.sky_horizon_color.lerp(grey.lightened(0.1), minf(cloud, 1.0))
	sky.ground_horizon_color = sky.sky_horizon_color
	sky.ground_bottom_color = sky.sky_horizon_color.darkened(0.4)
	env.fog_light_color = sky.sky_horizon_color
	env.ambient_light_color = env.ambient_light_color.lerp(grey.lightened(0.15), 0.5 * cloud)
	# Closer fog: it starts a little past what the camera looks at (so the
	# player and what's around them stay clear at every zoom) and thickens
	# beyond. 32-120 m with no fog weather.
	var fog := float(cur["fog"])
	var cam_dist: float = main.camera.global_position.distance_to(_focus())
	env.fog_depth_begin = lerpf(32.0, cam_dist + 3.0, fog)
	env.fog_depth_end = lerpf(120.0, cam_dist + 34.0, fog)
	env.fog_depth_curve = lerpf(1.0, 0.75, fog)   # thicker sooner, then levelling off
	# Lightning: the whole scene lit for a moment, not a white screen.
	if _flash > 0.0:
		var f := _flash * float(cur["storm"])
		env.ambient_light_energy += f * 0.9
		env.ambient_light_color = env.ambient_light_color.lerp(Color(0.85, 0.88, 1.0), f * 0.6)
		sky.sky_top_color = sky.sky_top_color.lerp(Color(0.75, 0.78, 0.9), f * 0.5)
		sky.sky_horizon_color = sky.sky_horizon_color.lerp(Color(0.85, 0.87, 0.95), f * 0.5)


## The buildings' shared materials, a little darker and glossier when wet.
func _update_buildings() -> void:
	var wet := float(cur["wet"])
	if absf(wet - _wet_applied) < 0.01:
		return
	_wet_applied = wet
	if _building_mats.is_empty():
		for m in main.building_materials():
			var bm := m as BaseMaterial3D
			if bm:
				_building_mats.append([bm, bm.albedo_color, bm.roughness])
	for e in _building_mats:
		var bm: BaseMaterial3D = e[0]
		bm.albedo_color = (e[1] as Color).darkened(0.16 * wet)
		bm.roughness = lerpf(float(e[2]), float(e[2]) * 0.6, wet)


# ---------- Making the effects (once) ----------

func _make_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = RAIN_MAX
	_rain.lifetime = 1.35
	_rain.local_coords = false
	_rain.emitting = false
	_rain.visibility_aabb = AABB(Vector3(-45, -40, -45), Vector3(90, 50, 90))
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_mat = ParticleProcessMaterial.new()
	_rain_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_mat.direction = Vector3(0, -1, 0)
	_rain_mat.spread = 2.0
	_rain_mat.initial_velocity_min = 13.0
	_rain_mat.initial_velocity_max = 16.0
	_rain_mat.particle_flag_align_y = true  # each drop's streak along its fall
	_rain.process_material = _rain_mat
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	_rain_draw = ShaderMaterial.new()
	_rain_draw.shader = preload("res://shaders/rain.gdshader")
	quad.material = _rain_draw
	_rain.draw_pass_1 = quad
	add_child(_rain)


func _make_snow() -> void:
	_snow = GPUParticles3D.new()
	_snow.name = "Snow"
	_snow.amount = SNOW_MAX
	_snow.lifetime = 8.0
	_snow.local_coords = false
	_snow.emitting = false
	_snow.visibility_aabb = AABB(Vector3(-45, -30, -45), Vector3(90, 40, 90))
	_snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_snow_mat = ParticleProcessMaterial.new()
	_snow_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_snow_mat.direction = Vector3(0, -1, 0)
	_snow_mat.spread = 25.0
	_snow_mat.initial_velocity_min = 0.6
	_snow_mat.initial_velocity_max = 1.4
	_snow_mat.scale_min = 0.6
	_snow_mat.scale_max = 1.3
	_snow.process_material = _snow_mat
	# The same flake as winter's snowfall always had.
	var flake := QuadMesh.new()
	flake.size = Vector2(0.07, 0.07)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 0.9)
	# Round and soft, and fading out right in front of the camera (a flake
	# passing the lens would otherwise be a big white square).
	var dot := GradientTexture2D.new()
	dot.width = 32
	dot.height = 32
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.85))
	dot.gradient = g
	mat.albedo_texture = dot
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 0.6
	mat.distance_fade_max_distance = 2.5
	flake.material = mat
	_snow.draw_pass_1 = flake
	# Phase 6D (GRAPHICS_PHASE_6D_ENVIRONMENTAL_EFFECTS.md): with the effects on,
	# flakes of more different sizes and speeds, swaying as they fall and
	# fading gently into the distance (shaders/snowflake.gdshader).
	if load("res://scripts/effects.gd").enabled:
		_fx_snow = true
		_snow.amount = SNOW_MAX_FX
		_snow_mat.scale_min = 0.5
		_snow_mat.scale_max = 1.8
		_snow_mat.initial_velocity_min = 1.0
		_snow_mat.initial_velocity_max = 1.7
		_snow_mat.spread = 12.0
		var sflake := QuadMesh.new()
		sflake.size = Vector2(1.0, 1.0)
		var smat := ShaderMaterial.new()
		smat.shader = preload("res://shaders/snowflake.gdshader")
		sflake.material = smat
		_snow.draw_pass_1 = sflake
	add_child(_snow)


## A jagged line of light: drawn only for a moment during a flash, far away.
func _make_bolt() -> void:
	var verts := PackedVector3Array()
	var x := 0.0
	var y := 60.0
	var r := RandomNumberGenerator.new()
	r.seed = 77
	while y > 2.0:
		var ny := y - r.randf_range(4.0, 9.0)
		var nx := x + r.randf_range(-3.5, 3.5)
		var w := 0.35
		verts.append_array([Vector3(x - w, y, 0), Vector3(x + w, y, 0), Vector3(nx + w, ny, 0),
			Vector3(x - w, y, 0), Vector3(nx + w, ny, 0), Vector3(nx - w, ny, 0)])
		x = nx
		y = ny
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.88, 0.9, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	_bolt = MeshInstance3D.new()
	_bolt.name = "Lightning"
	_bolt.mesh = mesh
	_bolt.material_override = mat
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt.visible = false
	add_child(_bolt)


## For tests and the benchmark: the particles drawn now.
func particle_counts() -> Dictionary:
	return {"rain": int(_rain.amount * _rain.amount_ratio) if _rain.emitting else 0,
		"snow": int(_snow.amount * _snow.amount_ratio) if _snow.emitting else 0}
