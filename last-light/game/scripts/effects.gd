## Phase 6D (GRAPHICS_PHASE_6D_ENVIRONMENTAL_EFFECTS.md): environmental particle
## effects. Visual only: falling leaves in autumn, dust in dry weather (motes
## in the sunlight, puffs off dirt roads in the wind), and embers and sparks
## from campfires, torch posts and the torch in your hand. The snowfall is the
## weather's own (weather.gd), which this phase improves there.
##
## Nothing here has its own weather or wind: it reads the weather (weather.gd,
## phase 6A: rain, wind, snow, wetness, the wind's direction), the season, the
## clock and what the ambient sound (ambience.gd, phase 6C) found around the
## player (how much forest). No sounds are added.
##
## Costs, kept small for the browser:
##  - every effect is a GPUParticles3D, made once; its density is amount_ratio
##    (nothing made or freed as it changes); one shared material and texture
##    per kind of particle, made once for all;
##  - leaves, motes and road dust follow what the camera looks at;
##  - embers: one small emitter per fire, sharing their meshes and process
##    materials (so the wind is set once for all of them); fires far from the
##    camera stop emitting; no lights are added.
##
## Developers: ?effects=0 is the game before this phase (the old leaves and
## embers, the 6A snowflakes); ?effects=low halves every count.
extends Node3D

const WeatherScript = preload("res://scripts/weather.gd")

static var enabled := true
static var quality := 1.0
## The running controller (main.gd makes it), or null.
static var current: Node3D

const LOOK_EVERY := 0.5
const LEAVES_MAX := 420
const MOTES_MAX := 220
const DUST_MAX := 40
const EMBER_RANGE := 55.0   # metres from the camera: fires further away stop emitting
## Autumn's leaf colours on the trees (world.gd _season_color), and a dry brown.
const LEAF_COLOURS := [Color("b4561e"), Color("c98a24"), Color("8e3a1c"), Color("a8642a"), Color("7a5a2a")]

var main: Node
var _leaves: GPUParticles3D
var _leaves_mat: ParticleProcessMaterial
var _motes: GPUParticles3D
var _motes_mat: ParticleProcessMaterial
var _dust: GPUParticles3D
var _dust_mat: ParticleProcessMaterial
var _dust_points := Image.create(64, 1, false, Image.FORMAT_RGBF)
var _dust_tex: ImageTexture
var _dust_cell := Vector2i(-99999, -99999)
var _look_left := 0.0
var _emitters: Array = []   # [GPUParticles3D, owner Node3D]
## Shared by every ember emitter of a kind: [process material, draw mesh].
static var _ember_kinds := {}
static var _dot: GradientTexture2D
## Fires made before the controller (from a save, the player's torch).
static var _pending: Array = []
## Phase 6E: each effect's density eases towards what _decide() wants, every
## frame, instead of stepping twice a second: GPUParticles3D -> target ratio.
var _want := {}
const EASE := 1.5   # seconds, about, for a density to settle


func setup(p_main: Node) -> void:
	main = p_main
	current = self
	for root in _pending:
		if is_instance_valid(root):
			_emitters.append(root)
	_pending.clear()
	_make_leaves()
	_make_motes()
	_make_dust()


## Phase 6E: the atmosphere quality (Settings, "Weather effects": full = 1,
## light = 0.5): every count scaled, the fires' embers too. Changing it
## restarts the particles (once, when the setting changes).
func set_quality(q: float) -> void:
	quality = q
	_leaves.amount = maxi(1, int(LEAVES_MAX * q))
	_motes.amount = maxi(1, int(MOTES_MAX * q))
	_dust.amount = maxi(1, int(DUST_MAX * q))
	for root in _emitters:
		if not is_instance_valid(root):
			continue
		for p in (root as Node).get_children():
			var gp := p as GPUParticles3D
			if gp and gp.has_meta("base_amount"):
				gp.amount = maxi(1, int(int(gp.get_meta("base_amount")) * q))


func _exit_tree() -> void:
	if current == self:
		current = null


## A soft round dot, shared by every particle that needs one.
static func dot_texture() -> GradientTexture2D:
	if _dot == null:
		_dot = GradientTexture2D.new()
		_dot.width = 32
		_dot.height = 32
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(1.0, 0.5)
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.4, Color(1, 1, 1, 0.75))
		_dot.gradient = g
	return _dot


static func _billboard(size: float, colour: Color, additive: bool, near_fade: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = colour
	m.albedo_texture = dot_texture()
	if near_fade > 0.0:
		m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		m.distance_fade_min_distance = near_fade * 0.3
		m.distance_fade_max_distance = near_fade
	q.material = m
	return q


static func _ramp(stops: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(stops.map(func(s): return float(s[0])))
	g.colors = PackedColorArray(stops.map(func(s): return s[1] as Color))
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


# ---------- Embers ----------

## Embers (and, for campfires, sparks) for a fire: "campfire", "torch_post" or
## "torch". Returns a node to add under the fire; it emits while its owner
## wants it (set_meta("lit", bool)) and the camera is near. Null with effects off.
static func make_embers(kind: String) -> Node3D:
	if not enabled:
		return null
	var root := Node3D.new()
	root.name = "Embers"
	var spec := _ember_spec(kind)
	for part in spec:
		var p := GPUParticles3D.new()
		p.name = part["name"]
		p.amount = maxi(1, int(int(part["amount"]) * quality))
		p.set_meta("base_amount", int(part["amount"]))   # for set_quality()
		p.lifetime = part["life"]
		p.explosiveness = part.get("burst", 0.0)
		p.randomness = 0.5
		p.local_coords = false
		p.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 7, 6))
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var shared: Array = _shared_ember(kind + ":" + String(part["name"]), part)
		p.process_material = shared[0]
		p.draw_pass_1 = shared[1]
		root.add_child(p)
	root.set_meta("lit", true)
	if current:
		current.call("_register", root)
	else:
		_pending.append(root)
	return root


static func _ember_spec(kind: String) -> Array:
	match kind:
		"campfire":
			return [{"name": "Embers", "amount": 36, "life": 2.4, "radius": 0.16, "speed": [0.5, 1.3], "lift": 0.55, "size": 0.13},
				{"name": "Sparks", "amount": 6, "life": 0.7, "radius": 0.08, "speed": [2.0, 3.6], "lift": 0.0, "size": 0.08, "burst": 0.85}]
		"forge":   # Phase 14E: off the smithy's coals, up under its hood
			return [{"name": "Embers", "amount": 12, "life": 1.4, "radius": 0.3, "speed": [0.3, 0.8], "lift": 0.5, "size": 0.07}]
		"torch_post":
			return [{"name": "Embers", "amount": 10, "life": 1.5, "radius": 0.06, "speed": [0.3, 0.8], "lift": 0.45, "size": 0.1}]
		_:
			return [{"name": "Embers", "amount": 6, "life": 1.1, "radius": 0.04, "speed": [0.25, 0.6], "lift": 0.4, "size": 0.08}]


static func _shared_ember(key: String, part: Dictionary) -> Array:
	if _ember_kinds.has(key):
		return _ember_kinds[key]
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = part["radius"]
	m.direction = Vector3.UP
	m.spread = 25.0
	m.initial_velocity_min = part["speed"][0]
	m.initial_velocity_max = part["speed"][1]
	m.gravity = Vector3(0, float(part["lift"]), 0)
	m.damping_min = 0.2
	m.damping_max = 0.6
	m.scale_min = 0.6
	m.scale_max = 1.3
	# Bright yellow, then orange, cooling to a dark red as they fade.
	m.color_ramp = _ramp([[0.0, Color(1.0, 0.92, 0.55, 1.0)], [0.35, Color(1.0, 0.5, 0.12, 0.95)], [1.0, Color(0.45, 0.08, 0.03, 0.0)]])
	m.hue_variation_min = -0.03
	m.hue_variation_max = 0.03
	var mesh := _billboard(float(part["size"]), Color(1, 1, 1, 1), true, 0.0)
	_ember_kinds[key] = [m, mesh]
	return _ember_kinds[key]


func _register(root: Node3D) -> void:
	_emitters.append(root)


# ---------- Leaves, motes and dust ----------

func _make_leaves() -> void:
	_leaves = GPUParticles3D.new()
	_leaves.name = "Leaves"
	_leaves.amount = maxi(1, int(LEAVES_MAX * quality))
	_leaves.lifetime = 9.0
	_leaves.local_coords = false
	_leaves.emitting = false
	_leaves.visibility_aabb = AABB(Vector3(-40, -20, -40), Vector3(80, 32, 80))
	_leaves.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leaves_mat = ParticleProcessMaterial.new()
	_leaves_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_leaves_mat.direction = Vector3(0, -1, 0)
	_leaves_mat.spread = 35.0
	# A steady fall of about 0.6 m/s: a leaf starting 4-7 m up (in view of
	# the camera) reaches the ground about when it dies, instead of spending
	# half its life under it.
	_leaves_mat.initial_velocity_min = 0.45
	_leaves_mat.initial_velocity_max = 0.8
	_leaves_mat.angular_velocity_min = -220.0
	_leaves_mat.angular_velocity_max = 220.0
	_leaves_mat.scale_min = 0.8
	_leaves_mat.scale_max = 1.5
	# Each leaf one of autumn's colours; fading in high up and out near the ground.
	var stops := []
	for i in LEAF_COLOURS.size():
		stops.append([float(i) / (LEAF_COLOURS.size() - 1), LEAF_COLOURS[i]])
	_leaves_mat.color_initial_ramp = _ramp(stops)
	_leaves_mat.color_ramp = _ramp([[0.0, Color(1, 1, 1, 0)], [0.08, Color(1, 1, 1, 1)], [0.86, Color(1, 1, 1, 1)], [1.0, Color(1, 1, 1, 0)]])
	_leaves.process_material = _leaves_mat
	var q := QuadMesh.new()
	q.size = Vector2(0.24, 0.36)
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/leaf.gdshader")
	q.material = sm
	_leaves.draw_pass_1 = q
	add_child(_leaves)


func _make_motes() -> void:
	_motes = GPUParticles3D.new()
	_motes.name = "Motes"
	_motes.amount = maxi(1, int(MOTES_MAX * quality))
	_motes.lifetime = 7.0
	_motes.local_coords = false
	_motes.emitting = false
	_motes.visibility_aabb = AABB(Vector3(-30, -5, -30), Vector3(60, 15, 60))
	_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_motes_mat = ParticleProcessMaterial.new()
	_motes_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_motes_mat.direction = Vector3(0, 1, 0)
	_motes_mat.spread = 180.0
	_motes_mat.initial_velocity_min = 0.03
	_motes_mat.initial_velocity_max = 0.15
	_motes_mat.gravity = Vector3.ZERO
	_motes_mat.scale_min = 0.5
	_motes_mat.scale_max = 1.4
	_motes_mat.color_ramp = _ramp([[0.0, Color(1, 1, 1, 0)], [0.25, Color(1, 1, 1, 1)], [0.75, Color(1, 1, 1, 1)], [1.0, Color(1, 1, 1, 0)]])
	_motes.process_material = _motes_mat
	_motes.draw_pass_1 = _billboard(0.05, Color(1.0, 0.94, 0.78, 0.65), true, 2.0)
	add_child(_motes)


func _make_dust() -> void:
	_dust_tex = ImageTexture.create_from_image(_dust_points)
	_dust = GPUParticles3D.new()
	_dust.name = "RoadDust"
	_dust.amount = maxi(1, int(DUST_MAX * quality))
	_dust.lifetime = 3.5
	_dust.local_coords = false
	_dust.emitting = false
	_dust.visibility_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 20, 80))
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust_mat = ParticleProcessMaterial.new()
	_dust_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	_dust_mat.emission_point_texture = _dust_tex
	_dust_mat.emission_point_count = 0
	_dust_mat.direction = Vector3(0, 1, 0)
	_dust_mat.spread = 60.0
	_dust_mat.initial_velocity_min = 0.1
	_dust_mat.initial_velocity_max = 0.35
	_dust_mat.scale_min = 0.6
	_dust_mat.scale_max = 1.4
	_dust_mat.scale_curve = _curve_texture([[0.0, 0.4], [1.0, 1.6]])
	_dust_mat.color_ramp = _ramp([[0.0, Color(1, 1, 1, 0)], [0.3, Color(1, 1, 1, 1)], [1.0, Color(1, 1, 1, 0)]])
	_dust.process_material = _dust_mat
	_dust.draw_pass_1 = _billboard(0.9, Color(0.74, 0.66, 0.52, 0.18), false, 3.0)
	add_child(_dust)


static func _curve_texture(points: Array) -> CurveTexture:
	var c := Curve.new()
	for p in points:
		c.add_point(Vector2(p[0], p[1]))
	var t := CurveTexture.new()
	t.curve = c
	return t


# ---------- Every frame: follow the camera; twice a second: decide ----------

func _process(delta: float) -> void:
	if main == null or main.player == null:
		return
	var focus := _focus()
	var z := clampf((float(main.zoom) - 0.55) / (3.2 - 0.55), 0.0, 1.0)
	_leaves.global_position = focus + Vector3(0, lerpf(5.5, 12.0, z), 0)
	_motes.global_position = focus + Vector3(0, 1.4, 0)
	_dust.global_position = Vector3.ZERO
	_look_left -= delta
	if _look_left <= 0.0:
		_look_left = LOOK_EVERY
		_decide(focus, z)
	_ease_ratios(delta)


## Phase 6E: the densities follow their targets smoothly (a season changing
## at dawn, rain starting, night falling: no sudden steps).
func _ease_ratios(delta: float) -> void:
	var k := 1.0 - exp(-delta / (EASE / 3.0))
	for p in _want:
		var gp := p as GPUParticles3D
		var want: float = _want[p]
		var have := gp.amount_ratio if gp.emitting else 0.0
		var r := lerpf(have, want, k)
		if absf(r - want) < 0.004:
			r = want
		gp.emitting = r > 0.01
		if gp.emitting:
			gp.amount_ratio = r


func _focus() -> Vector3:
	var cam: Camera3D = main.camera
	if main.first_person:
		return cam.global_position + -cam.global_transform.basis.z * 5.0
	return main.player.position


func _decide(focus: Vector3, z: float) -> void:
	var w = main.world
	var season: String = w.season
	var rain := 0.0
	var wet := 0.0
	var fog := 0.0
	# Phase 6E: the weather's own wind (weather.gd wind_drift(), the one the
	# rain and snow follow), a little under half its pull for these lighter,
	# slower things; without weather, an ordinary day's breeze.
	var windy := 0.0
	var drift := Vector3(WeatherScript.WIND_DIR.x, 0.0, WeatherScript.WIND_DIR.y) * 0.96 * 0.45
	if main.weather_ctl:
		windy = main.weather_ctl.windy()
		drift = main.weather_ctl.wind_drift() * 0.45
		var cur: Dictionary = main.weather_ctl.cur
		rain = float(cur["rain"])
		wet = float(cur["wet"])
		fog = float(cur["fog"])
	var n: float = main.night_amount()
	var forest := 0.5
	if main.ambience and main.ambience.context.has("forest"):
		forest = float(main.ambience.context["forest"])
	# Fewer per square metre when the camera is high above a wide view.
	var zoom_k := lerpf(1.0, 0.65, z)

	# Leaves: autumn only; more near trees and in wind and rain.
	var leaves := 0.0
	if season == "autumn":
		leaves = (0.6 + 0.35 * windy + 0.15 * rain) * (0.55 + 0.45 * forest)
	_set_ratio(_leaves, leaves * zoom_k)
	if leaves > 0.0:
		var ext := lerpf(12.0, 26.0, z)
		_leaves_mat.emission_box_extents = Vector3(ext, lerpf(1.5, 3.0, z), ext)
		_leaves_mat.gravity = Vector3(drift.x * 0.25, -0.03 - 0.12 * rain, drift.z * 0.25)

	# Motes: dust and pollen in dry daylight, most in summer; none in rain,
	# wet, fog or snow, or at night.
	var dry_season: float = {"summer": 1.0, "spring": 0.6, "autumn": 0.5}.get(season, 0.0)
	var motes := dry_season * (1.0 - n) * (1.0 - clampf(rain * 4.0, 0.0, 1.0)) * (1.0 - wet) * (1.0 - fog)
	_set_ratio(_motes, motes * 0.8 * zoom_k)
	if motes > 0.0:
		var mext := lerpf(9.0, 20.0, z)
		_motes_mat.emission_box_extents = Vector3(mext, 1.3, mext)
		_motes_mat.gravity = drift * 0.15

	# Road dust: puffs lifting off the dirt roads near you in dry wind.
	var dust := dry_season * (1.0 - clampf(rain * 4.0, 0.0, 1.0)) * (1.0 - wet) * (0.15 + 0.85 * windy)
	if dust > 0.0:
		_update_dust_points(focus)
	_set_ratio(_dust, dust if _dust_mat.emission_point_count > 0 else 0.0)
	_dust_mat.gravity = drift * 0.6 + Vector3(0, 0.05, 0)

	# Embers: the wind bends them (one setting, shared by every fire); fires
	# far from the camera stop emitting.
	for key in _ember_kinds:
		var m: ParticleProcessMaterial = _ember_kinds[key][0]
		var lift := m.gravity.y
		m.gravity = Vector3(drift.x * 0.8, lift, drift.z * 0.8)
	var cam_pos: Vector3 = main.camera.global_position
	var i := 0
	while i < _emitters.size():
		var root = _emitters[i]
		if not is_instance_valid(root) or (root as Node).is_queued_for_deletion():
			_emitters.remove_at(i)
			continue
		i += 1
		var r3 := root as Node3D
		var on: bool = bool(r3.get_meta("lit", true)) and r3.is_visible_in_tree() \
			and r3.global_position.distance_to(cam_pos) < EMBER_RANGE
		for p in r3.get_children():
			(p as GPUParticles3D).emitting = on


func _set_ratio(p: GPUParticles3D, ratio: float) -> void:
	_want[p] = clampf(ratio, 0.0, 1.0)   # reached smoothly by _ease_ratios()


## The dirt roads and trails near the focus, as emission points (up to 64).
func _update_dust_points(focus: Vector3) -> void:
	var w = main.world
	var c0: Vector2i = w.cell_of(Vector2(focus.x, focus.z) * w.TILE)
	if (c0 - _dust_cell).length() < 3.0:
		return
	_dust_cell = c0
	var n := 0
	for r in [2, 5, 8, 12, 16]:
		for k in 16:
			if n >= 64:
				break
			var a: float = TAU * k / 16.0 + float(r)
			var c := c0 + Vector2i(roundi(cos(a) * r), roundi(sin(a) * r))
			if w.road_at(c) > 0.3 and w.is_land(c):
				var p: Vector3 = w.to_3d(w.cell_center(c))
				_dust_points.set_pixel(n, 0, Color(p.x, p.y + 0.15, p.z))
				n += 1
	_dust_tex.update(_dust_points)
	_dust_mat.emission_point_count = n


## For tests and the benchmark: particles being drawn now, by effect.
func particle_counts() -> Dictionary:
	var embers := 0
	var fires := 0
	for root in _emitters:
		if not is_instance_valid(root):
			continue
		var on := false
		for p in (root as Node).get_children():
			if (p as GPUParticles3D).emitting:
				embers += (p as GPUParticles3D).amount
				on = true
		if on:
			fires += 1
	return {"leaves": _count(_leaves), "motes": _count(_motes), "road_dust": _count(_dust), "embers": embers, "fires_emitting": fires}


func _count(p: GPUParticles3D) -> int:
	return int(p.amount * p.amount_ratio) if p.emitting else 0
