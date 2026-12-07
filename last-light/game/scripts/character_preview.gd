## Phase 8C (GRAPHICS_PHASE_8C_CHARACTER_PROGRESSION_INTERFACE.md): the
## character screen's 3D preview of your survivor.
##
## A picture only: its own small world (a SubViewport) with the same model the
## player uses (the ranger, or the adventurer with ?player=0), dressed as you
## are (your look, your worn armour's shell in its tier's colours, the tool in
## your hand, a lit lantern), one camera and one light without shadows. It is
## not a second player: no gameplay script, no collision, no input; it only
## reads the player's state when it is made, and never writes to it (the
## ranger's look is set per instance, so the real player's mesh is untouched).
##
## Cheap: it renders only while the screen is open, at about 20 frames a
## second (the idle animation, and turning when you drag), and it is freed,
## with everything it loaded, when the screen closes.
extends SubViewport

const CharacterModel = preload("res://scripts/character_model.gd")
const Appearance = preload("res://scripts/character_appearance.gd")
const Gear = preload("res://scripts/gear.gd")
const Art = preload("res://scripts/art.gd")
const PlayerScript = preload("res://scripts/player.gd")

const FPS := 20.0

var yaw := 0.35          # radians; dragging turns it
var renders := 0         # frames rendered (for the tests and the benchmark)
var _turntable: Node3D
var _body: CharacterModel
var _hand: Node3D
var _held: Node3D
var _held_kind := ""
var _torch: Node3D
var _left: Node3D
var _shield: Node3D        # Phase 12D: on the arm or the back
var _shield_arm := false
var _torso: Node3D
var _wait := 0.0


func _init() -> void:
	transparent_bg = false   # an opaque picture (alpha from this renderer is not reliable for skinned models)
	size = Vector2i(300, 400)
	msaa_3d = Viewport.MSAA_2X
	render_target_update_mode = SubViewport.UPDATE_ONCE


## Dresses the preview as `player` is now (read only).
func build_from(player: Node3D) -> void:
	var world := World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.055, 0.045)   # the niche's own dark
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.58, 0.52)
	env.ambient_light_energy = 1.2
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = env
	world_3d = world   # its own world (not the game's): nothing here is in the island's scene
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.position = Vector3(0, 0.86, 4.7)   # level, centred on the figure (1.62 m, a little more with the hood)
	add_child(cam)
	var sun := DirectionalLight3D.new()   # one light, no shadows
	sun.rotation_degrees = Vector3(-35, 35, 0)
	sun.light_energy = 1.6
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.shadow_enabled = false
	add_child(sun)
	_turntable = Node3D.new()
	add_child(_turntable)
	_body = CharacterModel.new()
	_turntable.add_child(_body)
	_body.build(load(PlayerScript.RANGER if PlayerScript.use_ranger else PlayerScript.SURVIVOR), 1.62, false, {
		"idle": ["Man_Idle", "Idle"]}, {"Shirt": {"color": Color("3b4f35")}})
	_body.play("idle")
	if PlayerScript.use_ranger and not _body._meshes.is_empty():
		var mesh: GeometryInstance3D = _body._meshes[0]
		Appearance.apply(mesh, PlayerScript.appearance)
		if player.armour and player.armour_on:
			var g := Gear.info("armour", player.armour_tier)
			Appearance.set_armour(mesh, true, g["color"], g["trim"], 0.0 if player.armour_tier == 0 else 0.8)
		else:
			Appearance.set_armour(mesh, false)
	_hand = _body.bone_follower("Palm.R")
	_held_kind = player.equipped if player.owns(player.equipped) else "hands"
	_held = _make_held(player, _held_kind)
	if _held:
		_turntable.add_child(_held)
	if player.torch_time > 0.0:
		# A burning torch in the left hand (its flame, not its light).
		_torch = Node3D.new()
		Art.part(_torch, Art.cylinder(0.03, 0.025, 0.55, 5), Color("6b4a2b"), Vector3(0, 0.12, 0))
		Art.part(_torch, Art.sphere(0.08, 3, 6), Color(1.0, 0.65, 0.2), Vector3(0, 0.44, 0), Vector3.ZERO, 4.0, true)
		_turntable.add_child(_torch)
		_left = _body.bone_follower("Palm.L")
	if player.has_method("has_shield") and player.has_shield():
		# Phase 12D: the shield, on the arm or slung on the back, as the player carries it.
		_shield = Node3D.new()
		var smi := MeshInstance3D.new()
		smi.mesh = load(PlayerScript.SHIELD_MODELS[clampi(player.shield_tier, 0, PlayerScript.SHIELD_MODELS.size() - 1)])
		_shield.add_child(smi)
		_turntable.add_child(_shield)
		_shield_arm = player.shield_on_arm()
		_left = _body.bone_follower("Palm.L")
		_torso = _body.bone_follower("Torso")
	if player.lantern and player.lantern_on:
		var lantern := Node3D.new()
		lantern.position = Vector3(-0.2, 0.75, 0.15)
		Art.part(lantern, Art.box(Vector3(0.12, 0.16, 0.12)), Color(1.0, 0.8, 0.4), Vector3.ZERO, Vector3.ZERO, 3.0, true)
		Art.part(lantern, Art.cylinder(0.08, 0.08, 0.03, 6), Color("2e2e30"), Vector3(0, 0.1, 0))
		_turntable.add_child(lantern)
	_turntable.rotation.y = yaw
	_body.tick(0.0)
	_place_held()
	render_target_update_mode = SubViewport.UPDATE_ONCE
	renders += 1


## The tool in hand, from the same models the player holds.
func _make_held(player: Node3D, kind: String) -> Node3D:
	var n := Node3D.new()
	match kind:
		"spear":
			var mi := MeshInstance3D.new()
			mi.mesh = load(PlayerScript.SPEAR_MODELS[clampi(player.spear_tier, 0, PlayerScript.SPEAR_MODELS.size() - 1)])
			n.add_child(mi)
		"sword":
			var mi := MeshInstance3D.new()
			mi.mesh = load(PlayerScript.SWORD_MODELS[clampi(player.sword_tier, 0, PlayerScript.SWORD_MODELS.size() - 1)])
			n.add_child(mi)
		"axe":
			var mi := MeshInstance3D.new()
			mi.mesh = load(PlayerScript.AXE_MODEL)
			n.add_child(mi)
		"pickaxe":
			Art.part(n, Art.cylinder(0.03, 0.03, 0.85, 6), Color("8f6640"), Vector3(0, 0.3, 0))
			Art.part(n, Art.box(Vector3(0.07, 0.08, 0.62)), Color("b9bdc3"), Vector3(0, 0.7, 0))
		_:
			return null
	return n


## Held as the player holds it (player.gd tick_visuals), in the turntable's frame.
func _place_held() -> void:
	if _torch and _left:
		_torch.transform = Transform3D(Basis(), _turntable.to_local(_left.global_position))
	if _shield and _shield_arm and _left:
		_shield.transform = Transform3D(Basis(Vector3.UP, 0.35), _turntable.to_local(_left.global_position) + Vector3(0.05, 0.05 + PlayerScript.SHIELD_LIFT, 0.14))
	elif _shield and _torso:
		_shield.transform = Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.FORWARD, 0.12), _turntable.to_local(_torso.global_position) + Vector3(0, 0.02, -0.2))
	if _held == null or _hand == null:
		return
	var at: Vector3 = _turntable.to_local(_hand.global_position)
	match _held_kind:
		"spear":
			_held.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2 - 0.3), at)
		"sword":
			_held.transform = Transform3D(Basis(Vector3.RIGHT, 0.7), at)
		_:
			_held.transform = Transform3D(Basis(Vector3.RIGHT, 0.5), at - Vector3(0, 0.08, 0))


## Turns the model (drag).
func turn(by: float) -> void:
	yaw += by
	_wait = 0.0


func _process(delta: float) -> void:
	if _body == null:
		return
	_wait -= delta
	if _wait > 0.0:
		return
	var step := 1.0 / FPS
	_wait = step
	_turntable.rotation.y = yaw
	_body.tick(step)
	_place_held()
	render_target_update_mode = SubViewport.UPDATE_ONCE
	renders += 1
