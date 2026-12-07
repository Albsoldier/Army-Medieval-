## Phase 12D (GRAPHICS_PHASE_12D_NEW_CONTENT_UNLOCKABLES.md): the Catalogue's
## preview of a building: the game's own building node (structure.gd, built
## exactly as in the world, fire and embers included) in a small world of its
## own, turning slowly, one camera and one light without shadows. Like the
## character preview (8C): rendered only while shown, about 20 frames a second,
## freed with everything in it when the Catalogue closes or shows something else.
extends SubViewport

const Structure = preload("res://scripts/structure.gd")

const FPS := 20.0

var renders := 0
var _turntable: Node3D
var _wait := 0.0


func _init() -> void:
	transparent_bg = false
	size = Vector2i(300, 400)
	msaa_3d = Viewport.MSAA_2X
	render_target_update_mode = SubViewport.UPDATE_ONCE


## Shows building `kind` (`world`: the island's, which a building needs to set itself up).
func build(world: Object, kind: String) -> void:
	var w := World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.055, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.56, 0.5)
	env.ambient_light_energy = 1.1
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	w.environment = env
	world_3d = w
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.position = Vector3(0, 1.9, 8.2)
	cam.rotation.x = -0.12
	add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 35, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = false
	add_child(sun)
	_turntable = Node3D.new()
	add_child(_turntable)
	var b = Structure.new()
	b.setup(world, kind, Vector2i(0, 0))
	_turntable.add_child(b)
	b.position = Vector3.ZERO   # (its _ready put it at its cell on the island)
	render_target_update_mode = SubViewport.UPDATE_ONCE
	renders += 1


func _process(delta: float) -> void:
	if _turntable == null:
		return
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = 1.0 / FPS
	_turntable.rotation.y += 0.35 / FPS
	render_target_update_mode = SubViewport.UPDATE_ONCE
	renders += 1
