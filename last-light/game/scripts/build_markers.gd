## Phase 14A (GRAPHICS_PHASE_14A_ADVANCED_BUILDING_SYSTEM.md): the marks on
## the ground that build mode and inspecting draw. Presentation only: main.gd
## decides where a building would go and whether it can; this shows it.
##   target     the tile the building would take: a frame and a faint fill,
##              green where it can go, red where it can't, gold over a
##              building you'd take down (X); an arrow on the side its front
##              faces when it turns (R)
##   pin        from far out (zoomed out), a thin upright light over the tile,
##              so the tile can be found on screen; the frame grows bolder too
##   reach      when the mouse is past your reach, the square you can build in
##   selection  a gold frame round the building you're looking at (its card)
##   pulse      a frame that grows and fades where something was just built
## Everything is made once and moved, recoloured or hidden: a few small
## unshaded meshes on three shared materials, no textures, no shaders, and
## nothing allocated per frame. Hidden, it draws nothing.
extends Node3D

const FRAME_W := 0.09       # the frame's width, in tiles, close up
const FAR := 20.0           # camera distance beyond which the pin shows
const LIFT := 0.06          # above the ground, so it isn't lost in it
const PULSE_TIME := 0.45
const OK := Color(0.4, 1.0, 0.5)
const BAD := Color(1.0, 0.32, 0.26)
const EXISTING := Color(1.0, 0.78, 0.32)
const SELECT := Color(0.98, 0.84, 0.45)

var _frame: MeshInstance3D
var _fill: MeshInstance3D
var _arrow: MeshInstance3D
var _pin: MeshInstance3D
var _reach: MeshInstance3D
var _select: MeshInstance3D
var _pulse: MeshInstance3D
var _mat: StandardMaterial3D        # the target's frame, arrow and pin
var _fill_mat: StandardMaterial3D   # the target's fill (fainter)
var _sel_mat: StandardMaterial3D    # selection, reach and the pulse
var _pulse_mat: StandardMaterial3D
var _pulse_t := -1.0
var _pulse_size := Vector2.ONE
var _frames: Array = []             # the frame at three weights: close, middle, far
var shown := ""                     # what the target shows now ("ok", "bad", "existing" or ""), for the tests
var _sized := {}                    # Phase 14B: frames for buildings on several tiles, by size and weight (made once each)
var shown_size := Vector2.ONE       # Phase 14B: the tiles the target frame covers now, for the tests


## Phase 14B: the frame `weight` (0 close, 1, 2 far) round `size` tiles.
func _frame_for(size: Vector2, weight: int) -> ArrayMesh:
	if size == Vector2.ONE:
		return _frames[weight]
	var key := "%d:%d:%d:%d" % [size.x, size.y, weight, 0]
	if not _sized.has(key):
		_sized[key] = _ring(0.5, [FRAME_W, FRAME_W * 1.7, FRAME_W * 2.6][weight], size)
	return _sized[key]


func _select_for(size: Vector2) -> ArrayMesh:
	var key := "sel:%d:%d" % [size.x, size.y]
	if not _sized.has(key):
		_sized[key] = _ring(0.56, 0.05, size)
	return _sized[key]


func _ready() -> void:
	_mat = _material(OK, 0.95)
	_fill_mat = _material(OK, 0.16)
	_sel_mat = _material(SELECT, 0.9)
	_pulse_mat = _material(OK, 0.9)
	_frames = [_ring(0.5, FRAME_W), _ring(0.5, FRAME_W * 1.7), _ring(0.5, FRAME_W * 2.6)]
	_frame = _add(_frames[0], _mat)
	_fill = _add(_plane(0.48), _fill_mat)
	_arrow = _add(_triangle(), _mat)
	_pin = _add(_column(), _mat)
	_reach = _add(_ring(0.5, 0.012), _sel_mat)
	_select = _add(_ring(0.56, 0.05), _sel_mat)
	_sized["sel:1:1"] = _select.mesh
	_pulse = _add(_ring(0.5, 0.05), _pulse_mat)
	set_process(false)


static func _material(c: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(c.r, c.g, c.b, alpha)
	m.no_depth_test = true   # (seen through the ghost and the ground's bumps)
	m.render_priority = 2
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _add(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi


## A square frame round a tile: outer half-size `half`, `w` wide (flat, in XZ).
## (Phase 14B: `size` tiles across, for a building on several.)
static func _ring(half: float, w: float, size := Vector2.ONE) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ox := half + (size.x - 1.0) * 0.5
	var oz := half + (size.y - 1.0) * 0.5
	var ix := ox - w
	var iz := oz - w
	var sides := [[Vector3(-ox, 0, -oz), Vector3(ox, 0, -oz), Vector3(ix, 0, -iz), Vector3(-ix, 0, -iz)],
		[Vector3(ox, 0, -oz), Vector3(ox, 0, oz), Vector3(ix, 0, iz), Vector3(ix, 0, -iz)],
		[Vector3(ox, 0, oz), Vector3(-ox, 0, oz), Vector3(-ix, 0, iz), Vector3(ix, 0, iz)],
		[Vector3(-ox, 0, oz), Vector3(-ox, 0, -oz), Vector3(-ix, 0, -iz), Vector3(-ix, 0, iz)]]
	for q in sides:
		for idx in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[idx])
	return st.commit()


static func _plane(half: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3(-half, 0, -half), Vector3(half, 0, -half), Vector3(half, 0, half),
			Vector3(-half, 0, -half), Vector3(half, 0, half), Vector3(-half, 0, half)]:
		st.add_vertex(v)
	return st.commit()


## The facing arrow: a flat triangle outside the tile's front edge (+z before turning).
static func _triangle() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3(-0.16, 0, 0.56), Vector3(0.16, 0, 0.56), Vector3(0, 0, 0.78)]:
		st.add_vertex(v)
	return st.commit()


## The pin: a thin upright bar (two crossed quads, seen from any side).
static func _column() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 0.06
	var h := 3.2
	for q in [[Vector3(-w, 0, 0), Vector3(w, 0, 0), Vector3(w, h, 0), Vector3(-w, h, 0)],
			[Vector3(0, 0, -w), Vector3(0, 0, w), Vector3(0, h, w), Vector3(0, h, -w)]]:
		for idx in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[idx])
	return st.commit()


## The target tile: where (its centre on the ground), its state ("ok", "bad",
## "existing"), its facing (quarter turns) if it turns (`turns`), how far the
## camera is (for the pin and the frame's weight), and, when the mouse is past
## your reach, `reach_at` (your tile) and `reach_tiles` (how far you can build).
func show_target(at: Vector3, state: String, facing: int, turns: bool, cam_dist: float, reach_at := Vector3.INF, reach_tiles := 0, size := Vector2.ONE) -> void:
	var c: Color = {"ok": OK, "bad": BAD, "existing": EXISTING}.get(state, OK)
	var far := cam_dist > FAR
	_mat.albedo_color = Color(c.r, c.g, c.b, 0.95)
	_fill_mat.albedo_color = Color(c.r, c.g, c.b, 0.3 if far else 0.2)
	var p := at + Vector3(0, LIFT, 0)
	# Bolder from further out (the frame keeps about the same width on screen).
	var bold := clampf(cam_dist / 12.0, 1.0, 2.6)
	var w := 0 if cam_dist < 14.0 else (1 if cam_dist < 24.0 else 2)
	if _frame.mesh != _frame_for(size, w):
		_frame.mesh = _frame_for(size, w)
	shown_size = size
	_frame.position = p
	_frame.visible = true
	_fill.scale = Vector3(size.x, 1, size.y)
	_fill.position = p
	_fill.visible = true
	_arrow.visible = turns and state != "existing"
	if _arrow.visible:
		_arrow.transform = Transform3D(Basis(Vector3.UP, facing * PI / 2.0).scaled(Vector3.ONE * minf(bold, 1.8)), p)
	_pin.visible = far
	if far:
		_pin.position = p
	_reach.visible = reach_at != Vector3.INF and reach_tiles > 0
	if _reach.visible:
		var s := float(reach_tiles * 2 + 1)
		_reach.transform = Transform3D(Basis.from_scale(Vector3(s, 1, s)), reach_at + Vector3(0, LIFT, 0))
	shown = state


func hide_target() -> void:
	for mi in [_frame, _fill, _arrow, _pin, _reach]:
		mi.visible = false
	shown = ""


## A gold frame round the building being inspected (Vector3.INF hides it).
func show_selection(at: Vector3, size := Vector2.ONE) -> void:
	_select.visible = at != Vector3.INF
	if _select.visible:
		_select.position = at + Vector3(0, LIFT, 0)
		var m := _select_for(size)
		if _select.mesh != m:
			_select.mesh = m


func selection_visible() -> bool:
	return _select.visible


## Something was just built at `at`: a frame grows from its tile and fades.
func pulse(at: Vector3, size := Vector2.ONE) -> void:
	_pulse.position = at + Vector3(0, LIFT, 0)
	_pulse_size = size
	_pulse_t = 0.0
	_pulse.visible = true
	set_process(true)


func _process(delta: float) -> void:
	if _pulse_t < 0.0:
		set_process(false)
		return
	_pulse_t += delta
	var u := clampf(_pulse_t / PULSE_TIME, 0.0, 1.0)
	var s := 1.0 + 0.7 * (1.0 - pow(1.0 - u, 3.0)) / maxf(_pulse_size.x, 1.0)
	_pulse.scale = Vector3(s * _pulse_size.x, 1, s * _pulse_size.y)
	_pulse_mat.albedo_color = Color(OK.r, OK.g, OK.b, 0.9 * (1.0 - u))
	if u >= 1.0:
		_pulse.visible = false
		_pulse_t = -1.0
		set_process(false)
