## The survivor: position, survival stats, inventory and the 3D model.
## `pos` is the position on the game grid (pixels); the model follows it.
extends Node3D

const World = preload("res://scripts/world.gd")
const Art = preload("res://scripts/art.gd")
const Effects = preload("res://scripts/effects.gd")
const Gear = preload("res://scripts/gear.gd")
const Horse = preload("res://scripts/horse.gd")
const RIDE_SPEED := 1.9  # how much faster you go on horseback
const HIPS := 0.84  # how high a standing survivor's hips are (for sitting in a saddle)

const SPEED := 95.0
const SPRINT := 1.5  # how much faster you go sprinting (Shift)
const MAX_STAMINA := 100.0
const SPRINT_COST := 20.0  # stamina per second of sprinting
const SWING_COST := 6.0  # stamina per attack
## Jumping (Space): a height above the ground you stand on (ground_point():
## terrain or a building's floor), not a separate physics body, so every
## collision and floor rule stays as it is. Up at JUMP_SPEED, down at GRAVITY:
## about 0.6 m high and 0.6 s in the air, the same at any frame rate.
const JUMP_SPEED := 4.2   # metres a second, straight up, as you leave the ground
const GRAVITY := 14.0     # metres a second, every second
const TORCH_RADIUS := 85.0

var world: World
var pos := Vector2.ZERO
var health := 100.0
var hunger := 100.0
var warmth := 100.0
var sanity := 100.0
var stamina := MAX_STAMINA
## Phase 12A: the skills' changes (Progression.effect() by skill id), set by
## main.gd. Empty (no change) without skills or with ?progression=0.
var prog_mods := {}
var sprinting := false  # sprinting this frame
var jump_height := 0.0  # how far above the ground you are (metres): 0 on the ground
var airborne := false   # in the air from a jump; no second jump until you land
var landed := false     # true for the frame you land (main.gd plays a step)
var _jump_v := 0.0      # upward speed while in the air (metres a second)
var _winded := false  # ran out: no sprinting until stamina recovers a little
var _rest_time := 0.0  # seconds since stamina was last spent
var inventory := {"wood": 0, "stone": 0, "berries": 0, "raw_meat": 0, "cooked_meat": 0,
	"smoked_meat": 0, "ore": 0, "iron": 0, "hide": 0, "salve": 0, "gold": 0, "steel": 0, "wheat": 0, "bread": 0,
	"stew": 0}   # (Phase 12D: hearty stew, unlockable)
## Your best spear, sword and armour, as tiers in gear.gd (-1: none).
var spear_tier := -1
var sword_tier := -1
var armour_tier := -1
var shield_tier := -1   # Phase 12D: -1 without a shield (gear.gd SHIELD)
var has_axe := false
var has_pickaxe := false
var lantern := false
## Older saves stored "has a spear", "has an iron spear" and "has armour".
var has_spear: bool:
	get:
		return spear_tier >= 0
	set(v):
		spear_tier = maxi(spear_tier, 1) if v else -1
var iron_spear: bool:
	get:
		return spear_tier >= 2
	set(v):
		if v:
			spear_tier = maxi(spear_tier, 2)
var armour: bool:
	get:
		return armour_tier >= 0
	set(v):
		armour_tier = maxi(armour_tier, 1) if v else -1
## What's in your hand: "hands", "spear", "axe", "pickaxe" or "sword" (the hotbar).
var equipped := "hands"
var armour_on := true  # armour can be taken off in the inventory
var lantern_on := true  # and the lantern shuttered
var torch_time := 0.0
var first_person := false
## Afloat: set by main.gd while you're on a boat.
var on_boat := false
var riding := false  # on horseback (set with mount())
## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): which floor you're
## on in a building you walk into: 0 the ground floor (or outside), 1 a
## tower's lookout (up the ladder). The building's plan decides where you can
## stand (world.gd player_can_be_at); its floor how high you stand.
var floor_level := 0
## At the helm (GRAPHICS_BASE_ROAD_SHIP_HELM.md): aboard, you stand at the
## helm, inside the ship (the wheel on a galley's quarterdeck, the steering
## oar at a raft's stern), and steer it: W/S sail on and slow (a little
## astern), A/D put the helm over. The boat keeps its way and turns as boats
## do; you stand. Off with ?helm=0: as before (you run about, the boat under you).
static var use_helm := true
var helm_local := Vector3.ZERO   # where you stand, in the boat's frame (x across, y up from its deck, z forward)
var boat_v := 0.0                # the boat's speed ahead (game pixels a second; below 0: astern)
var steer := 0.0                 # the helm, -1 (hard to port) to 1 (to starboard), for the wheel
var _stand_y := NAN   # the height you stand at, eased over a door's step
var _mount: Node3D
var _mount_look: Dictionary = {}
var _saddle := 0.0  # how much higher you sit on your horse
var boat_deep := false  # a galley can cross the deep sea
var boat_speed := 1.0
var deck_height := 0.2  # set with set_first_person()
var facing := Vector2.DOWN
var hurt_flash := 0.0
var swing_time := 0.0

const CharacterModel = preload("res://scripts/character_model.gd")
## Phase 9A (GRAPHICS_PHASE_9A_MELEE_COMBAT_ANIMATIONS.md): combat clips on the
## ranger's rig (combat_anims.gd): a guard stance near enemies, three sword cuts
## in turn (horizontal, diagonal, overhead), a spear thrust, a block; the blade
## turns with the hand in them. ?combatAnimations=0 is the animation before.
const CombatAnims = preload("res://scripts/combat_anims.gd")
var combat_near := false   # set by main.gd: an enemy close, or a fight just now
var block_pose := false    # set by main.gd: blocking
var _combat := false       # the combat clips are in
var _cut := 0              # which cut comes next
var _ss := false           # Phase 9B: the two-handed spear clips are in
var _thrusts := 0          # Phase 9B: spear thrusts low and high in turn
var _align := 0.0          # 0: tools held as before; 1: turning with the hand (in combat clips)
const SURVIVOR := "res://models/adventurer.glb"
## Character prototype (phase 4C, GRAPHICS_CHARACTER_PROTOTYPE.md): the player
## is a ranger built from Quaternius's CC0 character kits (models/player, made
## by tools/build_player_model.gd): one skinned mesh, one surface, one material,
## and the same animation names, so nothing else changes. Off with ?player=0
## (set before the player is made), to compare with the old adventurer.
const RANGER := "res://models/player/ranger.scn"
static var use_ranger := true
## The ranger's look (refinement, GRAPHICS_PLAYER_REFINEMENT.md): hood, skin
## tone, outfit and backpack, as character_appearance.gd. Worn armour is drawn
## by the ranger's own armour shell, coloured for its tier.
const Appearance = preload("res://scripts/character_appearance.gd")
const Helmets = preload("res://scripts/character_helmets.gd")   # PE1 step 2
static var appearance: Dictionary = Appearance.DEFAULT.duplicate()
## PE1 step 2: this character's look (character_appearance.gd): your own is
## `appearance`; another player's comes over the network (remote_players.gd).
var look: Dictionary = {}
var _helmet: Node3D
var _helmet_key := ""
## Phase 4E.1 (GRAPHICS_PHASE_4E1_SWORDS.md): modelled swords and axe on one
## shared weapons material (tools/build_weapon_models.gd): each sword tier is
## its own weapon (iron: a gladius; steel: a spatha; gilded: a sword with gilded
## fittings), one mesh each. Off with ?swords=0, to compare with the old ones.
const SWORD_MODELS := ["res://models/weapons/gladius.res", "res://models/weapons/spatha.res",
	"res://models/weapons/gilded_sword.res", "res://models/weapons/war_sword.res", "res://models/weapons/ember_blade.res"]
const AXE_MODEL := "res://models/weapons/axe.res"
static var use_new_weapons := true
var _sword_mesh: MeshInstance3D  # the sword shown (new weapons only)
## Phase 4E.2: each spear tier is its own modelled spear (wooden: a fire-
## hardened point; flint: a knapped head bound on; iron; steel; gilded), one
## mesh each. Off with ?spears=0.
## (Phase 12D: the sixth, the officer's spear, is the soldiers' officer spear model.)
const SPEAR_MODELS := ["res://models/weapons/spear_wooden.res", "res://models/weapons/spear_flint.res",
	"res://models/weapons/spear_iron.res", "res://models/weapons/spear_steel.res", "res://models/weapons/spear_gilded.res",
	"res://models/weapons/spear_officer.res", "res://models/weapons/spear_pilum.res", "res://models/weapons/spear_lance.res"]
## Phase 12D (GRAPHICS_PHASE_12D_NEW_CONTENT_UNLOCKABLES.md): the pilum and the
## lance are the soldiers' models; the war sword and ember blade were made for
## the player (tools/build_weapon_models.gd); the shields are the soldiers' and
## raiders' (gear.gd SHIELD, in order). A shield rides on the left arm while you
## hold a spear or a sword, and on your back otherwise (or while the left hand
## holds a torch). With a spear and a shield on the arm you fight as the
## legionaries do (9B's spear-and-shield clips), one-handed behind it.
## Off with ?unlockables=0 (use_shields: a saved shield is kept, not shown or used).
const SHIELD_MODELS := ["res://models/weapons/shield_raider.res", "res://models/weapons/scutum.res",
	"res://models/weapons/shield_chief.res", "res://models/weapons/scutum_centurion.res"]
const SHIELD_LIFT := 0.16   # as soldier.gd lifts it on this rig (NEW_SHIELD_LIFT)
static var use_shields := true
var _shield: Node3D
var _shield_mesh: MeshInstance3D
var _sh_hold := 0.0   # how much the shield hangs on the forearm (the 9B clips) rather than at its fixed angle
static var use_new_spears := true
var _spear_mesh: MeshInstance3D  # the spear shown (new spears only)
var _look_mesh: GeometryInstance3D  # the ranger's mesh (null for the adventurer)
var _armour_look := ""  # which armour the ranger's shell shows

var dead := false
## MP2: another player's character, driven by the network (remote_players.gd):
## no input, no lights of its own; it stands where remote_point says and plays
## remote_anim ("idle", "walk" or "run"). Off (false) for your own survivor.
var remote := false
var remote_point := Vector3.ZERO
var remote_anim := "idle"
var _model: Node3D  # turns to face the walking direction
var _body: CharacterModel
var _right_hand: Node3D
var _left_hand: Node3D
var _spear: Node3D
var _sword: Node3D
var _gear_look := ""  # which tiers the models are coloured for
var _axe: Node3D
var _pickaxe: Node3D
var _armour: Node3D
var _torso: Node3D
var _fp_swing := 0.0  # first-person swing animation, counts down from 1
var _bob := 0.0
var _neck: Node3D
var _torch: Node3D
var _torch_light: OmniLight3D
var _torch_embers: Node3D
var _moving := false
var _moving_last := false
var _lantern: Node3D


func _ready() -> void:
	_model = Node3D.new()
	add_child(_model)
	_body = CharacterModel.new()
	_model.add_child(_body)
	_body.build(load(RANGER if use_ranger else SURVIVOR), 1.62, false, {
		"idle": ["Man_Idle", "Idle"],
		"walk": ["Man_Walk", "Walk"],
		"run": ["Man_Run", "Run"],
		"punch": ["Man_Punch", "Punch_Right"],
		"slash": ["Man_SwordSlash", "Sword_Slash"],
		"death": ["Man_Death", "Death"],
	}, {"Shirt": {"color": Color("3b4f35")}})  # a dark green field jacket
	_right_hand = _body.bone_follower("Palm.R")
	_left_hand = _body.bone_follower("Palm.L")
	if CombatAnims.enabled and use_ranger:
		_combat = CombatAnims.install(_body)
		_ss = _combat and CombatAnims.has_spear_shield(_body)
		if _combat:
			_body.set_manual()   # advanced in tick_visuals, before the blade is placed
	_torso = _body.bone_follower("Torso")
	_neck = _body.bone_follower("Neck")
	if use_ranger:
		_look_mesh = _body._meshes[0]
		if look.is_empty():
			look = Appearance.clean({} if remote else appearance)   # (another player: the default until their look arrives)
		_apply_look()

	# Spear and torch follow the hands but keep their own size and direction.
	_spear = Node3D.new()
	_spear.top_level = true
	add_child(_spear)
	if use_new_spears:
		_spear_mesh = MeshInstance3D.new()  # its mesh is chosen by tier (_restyle_gear)
		_spear_mesh.mesh = load(SPEAR_MODELS[0])
		_spear.add_child(_spear_mesh)
	else:
		Art.part(_spear, Art.cylinder(0.022, 0.022, 1.6, 5), Color("caa472"), Vector3(0, 0.3, 0))
		Art.part(_spear, Art.cylinder(0.0, 0.05, 0.2, 5), Color("c9ccd1"), Vector3(0, 1.2, 0))
	_spear.visible = false

	# The sword: a straight blade, a cross-guard and a wrapped grip.
	_sword = Node3D.new()
	_sword.top_level = true
	add_child(_sword)
	if use_new_weapons:
		_sword_mesh = MeshInstance3D.new()  # its mesh is chosen by tier (_restyle_gear)
		_sword_mesh.mesh = load(SWORD_MODELS[0])
		_sword.add_child(_sword_mesh)
	else:
		Art.part(_sword, Art.box(Vector3(0.05, 0.75, 0.012)), Color("9ea2a8"), Vector3(0, 0.5, 0))
		Art.part(_sword, Art.cylinder(0.0, 0.025, 0.08, 4), Color("9ea2a8"), Vector3(0, 0.91, 0))
		Art.part(_sword, Art.box(Vector3(0.2, 0.035, 0.04)), Color("5a3d22"), Vector3(0, 0.12, 0))
		Art.part(_sword, Art.cylinder(0.018, 0.018, 0.16, 5), Color("3d2a18"), Vector3(0, 0.03, 0))
		Art.part(_sword, Art.sphere(0.03, 3, 6), Color("5a3d22"), Vector3(0, -0.06, 0))
	_sword.visible = false

	# Phase 12D: the shield (its mesh is chosen by tier, _restyle_gear).
	_shield = Node3D.new()
	_shield.top_level = true
	add_child(_shield)
	_shield_mesh = MeshInstance3D.new()
	_shield_mesh.mesh = load(SHIELD_MODELS[0])
	_shield.add_child(_shield_mesh)
	_shield.visible = false

	# The axe: a short haft with an iron head on one side.
	_axe = Node3D.new()
	_axe.top_level = true
	add_child(_axe)
	if use_new_weapons:
		var axe_mesh := MeshInstance3D.new()
		axe_mesh.mesh = load(AXE_MODEL)
		_axe.add_child(axe_mesh)
	else:
		Art.part(_axe, Art.cylinder(0.03, 0.03, 0.85, 6), Color("a07548"), Vector3(0, 0.3, 0))
		Art.part(_axe, Art.box(Vector3(0.06, 0.22, 0.28)), Color("c4c8ce"), Vector3(0, 0.62, 0.13))
	_axe.visible = false

	# The pickaxe: a haft with a curved iron head across the top.
	_pickaxe = Node3D.new()
	_pickaxe.top_level = true
	add_child(_pickaxe)
	Art.part(_pickaxe, Art.cylinder(0.03, 0.03, 0.85, 6), Color("8f6640"), Vector3(0, 0.3, 0))
	Art.part(_pickaxe, Art.box(Vector3(0.07, 0.08, 0.62)), Color("b9bdc3"), Vector3(0, 0.7, 0))
	_pickaxe.visible = false

	# Worn iron armour: a breastplate and shoulder guards that follow the chest.
	_armour = Node3D.new()
	_armour.top_level = true
	add_child(_armour)
	Art.part(_armour, Art.box(Vector3(0.3, 0.26, 0.08)), Color("7d8186"), Vector3(0, 0, 0.1))
	Art.part(_armour, Art.box(Vector3(0.3, 0.26, 0.06)), Color("6a6e73"), Vector3(0, 0, -0.1))
	Art.part(_armour, Art.box(Vector3(0.12, 0.05, 0.2)), Color("8c9095"), Vector3(0.19, 0.14, 0))
	Art.part(_armour, Art.box(Vector3(0.12, 0.05, 0.2)), Color("8c9095"), Vector3(-0.19, 0.14, 0))
	_armour.visible = false

	_torch = Node3D.new()
	_torch.top_level = true
	add_child(_torch)
	Art.part(_torch, Art.cylinder(0.03, 0.025, 0.55, 5), Color("6b4a2b"), Vector3(0, 0.12, 0))
	Art.part(_torch, Art.sphere(0.08, 3, 6), Color(1.0, 0.65, 0.2), Vector3(0, 0.44, 0), Vector3.ZERO, 4.0, true)
	if not remote:   # (MP2: another player's torch is drawn, but lights nothing: lights are costly)
		_torch_light = Art.omni(Color(1.0, 0.72, 0.4), TORCH_RADIUS / World.TILE * 1.3, 2.2)
		_torch_light.position = Vector3(0, 0.6, 0)
		_torch.add_child(_torch_light)
	_torch_embers = Effects.make_embers("torch")  # phase 6D
	if _torch_embers:
		_torch_embers.position = Vector3(0, 0.48, 0)
		_torch.add_child(_torch_embers)
	_torch.visible = false

	# The lantern hangs at the hip and lights the way for good.
	_lantern = Node3D.new()
	_lantern.position = Vector3(-0.2, 0.75, 0.15)
	_model.add_child(_lantern)
	Art.part(_lantern, Art.box(Vector3(0.12, 0.16, 0.12)), Color(1.0, 0.8, 0.4), Vector3.ZERO, Vector3.ZERO, 3.0, true)
	Art.part(_lantern, Art.cylinder(0.08, 0.08, 0.03, 6), Color("2e2e30"), Vector3(0, 0.1, 0))
	if not remote:
		var lantern_light := Art.omni(Color(1.0, 0.82, 0.55), TORCH_RADIUS / World.TILE * 1.1, 1.6)
		lantern_light.position = Vector3(0, 0.6, 0)
		_lantern.add_child(lantern_light)
	_lantern.visible = false

	if remote:
		position = remote_point
		return
	# A faint glow so you can always see yourself at night.
	var glow := Art.omni(Color(0.6, 0.7, 1.0), 2.6, 0.35)
	glow.position = Vector3(0, 1.9, 0)
	add_child(glow)
	position = ground_point()


## Can you jump now? Only on your own feet and on the ground: not in the air
## (no double jump), not dead, not riding, not afloat, not another player.
func can_jump() -> bool:
	return not airborne and not dead and not riding and not on_boat and not remote


## Jumps if you can (see can_jump). Returns whether you left the ground. Your
## pace keeps carrying you along while you're in the air (walking or sprinting).
func jump() -> bool:
	if not can_jump():
		return false
	airborne = true
	_jump_v = JUMP_SPEED
	return true


## Back on the ground at once (getting on a horse or a boat, dying, a load).
func land_now() -> void:
	airborne = false
	jump_height = 0.0
	_jump_v = 0.0


## One frame of a jump: rise and fall under GRAVITY (exact for a constant pull,
## so frame rate doesn't change the arc), landing when you're back on the ground.
func _tick_jump(delta: float) -> void:
	landed = false
	if not airborne:
		return
	if dead or riding or on_boat:
		land_now()
		return
	jump_height += _jump_v * delta - 0.5 * GRAVITY * delta * delta
	_jump_v -= GRAVITY * delta
	if jump_height <= 0.0 and _jump_v < 0.0:
		land_now()
		landed = true


func move(dir: Vector2, delta: float, sprint: bool = false) -> void:
	_moving = dir != Vector2.ZERO and not dead
	sprinting = sprint and _moving and not on_boat and not _winded and stamina > 0.0
	if sprinting:
		spend_stamina(SPRINT_COST * (1.0 - mod("pathfinder")) * delta)
	if not _moving:
		return
	facing = dir.normalized()
	var pace := boat_speed if on_boat else (RIDE_SPEED if riding else 1.0)
	if sprinting:
		pace *= SPRINT
	var step := facing * SPEED * pace * delta
	var next_x := pos + Vector2(step.x, 0)
	if _can_be_at(next_x):
		pos = next_x
	var next_y := pos + Vector2(0, step.y)
	if _can_be_at(next_y):
		pos = next_y


## At the helm: `throttle` -1 to 1 (W ahead, S slow and astern), `turn` -1 to
## 1 (A to port, D to starboard). The boat gathers way and loses it gently,
## turns faster with way on, and stops against the shore.
func sail(throttle: float, turn: float, delta: float) -> void:
	var top := SPEED * boat_speed
	var want := clampf(throttle, -0.3, 1.0) * top
	boat_v = move_toward(boat_v, want, top * (0.55 if absf(want) > absf(boat_v) else 0.9) * delta)
	steer = move_toward(steer, clampf(turn, -1.0, 1.0), delta * 3.0)
	var way := clampf(absf(boat_v) / maxf(top, 1.0), 0.0, 1.0)
	if absf(steer) > 0.01:
		facing = facing.rotated(steer * (0.35 + 0.95 * way) * delta * (1.0 if boat_v >= 0.0 else -1.0)).normalized()
	var step := facing * boat_v * delta
	var before := pos
	var next_x := pos + Vector2(step.x, 0)
	if _can_be_at(next_x):
		pos = next_x
	var next_y := pos + Vector2(0, step.y)
	if _can_be_at(next_y):
		pos = next_y
	if step.length() > 0.001 and pos.distance_to(before) < step.length() * 0.5:
		boat_v *= 0.5   # aground: she loses her way
	_moving = false     # (you stand at the helm: no running)


## Gets on a horse of the given coat colour, or off it (coat ignored).
func mount(on: bool, coat_color: Color = Color.BLACK) -> void:
	riding = on
	land_now()
	if _mount:
		_mount.queue_free()
		_mount = null
		_mount_look = {}
	if on:
		_mount = Node3D.new()
		_model.add_child(_mount)
		_mount_look = Horse.build_model(_mount, coat_color, true)
		if first_person:
			for mi in _mount.find_children("*", "MeshInstance3D", true, false):
				(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	# Hips on the saddle: the legs hang down either side.
	_saddle = 0.62 if on else 0.0  # refined from the horse's back each frame
	_body.position = Vector3(0, _saddle, -0.05) if on else Vector3.ZERO


## How far above the ground your eyes are lifted (by a horse).
func ride_height() -> float:
	return _saddle if riding else 0.0


## Uses up stamina. Running out leaves you winded until it recovers to 25.
func spend_stamina(amount: float) -> void:
	stamina = maxf(stamina - amount, 0.0)
	_rest_time = 0.0
	if stamina <= 0.0:
		_winded = true


## Stamina comes back after a moment's rest: fastest standing still, slower
## when you're starving.
func recover_stamina(delta: float) -> void:
	_rest_time += delta
	if _rest_time < 0.8:
		return
	var rate := 22.0 if not _moving_last else 12.0
	if hunger < 20.0:
		rate *= 0.5
	rate *= 1.0 + mod("endurance")   # Phase 12A
	stamina = minf(stamina + rate * delta, MAX_STAMINA)
	if _winded and stamina >= 25.0:
		_winded = false


func is_winded() -> bool:
	return _winded


func _can_be_at(p: Vector2) -> bool:
	if on_boat:
		return world.is_sailable(p, boat_deep)
	if riding:
		return world.is_walkable(p)   # (Phase 14B: not into buildings on horseback)
	return world.player_can_be_at(p, floor_level)


## Where the survivor stands in 3D: on the ground, or on the deck of a boat.
func ground_point() -> Vector3:
	if on_boat:
		var deck := Vector3(pos.x / World.TILE, World.WATER_LEVEL + deck_height, pos.y / World.TILE)
		if use_helm:
			deck += Basis(Vector3.UP, atan2(facing.x, facing.y)) * helm_local   # (at the helm)
		return deck
	var floor_y := world.floor_height(pos, floor_level)   # Phase 14B: on a building's floor
	if not is_nan(floor_y):
		return Vector3(pos.x / World.TILE, floor_y, pos.y / World.TILE)
	return world.to_3d(pos)


func tick_visuals(delta: float) -> void:
	hurt_flash = maxf(hurt_flash - delta, 0.0)
	swing_time = maxf(swing_time - delta, 0.0)
	position = remote_point if remote else ground_point()
	# Phase 14B: over a door's step (a floor up to a little above the ground
	# outside), up or down smoothly rather than in a jump. Elsewhere it never
	# differs from the ground by more than a frame's walk.
	if not remote and not is_nan(_stand_y) and absf(position.y - _stand_y) < 1.2 and not on_boat:
		position.y = move_toward(_stand_y, position.y, delta * 3.0)
	_stand_y = position.y
	# A jump lifts you above the ground under you, wherever you move meanwhile:
	# you come down on the terrain or floor you're over when you land.
	if not remote:
		_tick_jump(delta)
		position.y += jump_height
	_model.rotation.y = lerp_angle(_model.rotation.y, atan2(facing.x, facing.y), minf(delta * 12.0, 1.0))
	_body.tick(delta)
	if remote and not dead:
		_body.play(remote_anim)   # MP2: idle, walk or run, as the other player's game said
	elif not dead:
		if _combat and not riding and not on_boat:
			# Phase 9A: blocking holds the guard (walking, not running, when moving);
			# near a fight, standing on guard; otherwise as before.
			var behind_shield := _ss and holding("spear") and shield_on_arm()   # Phase 12D
			if block_pose:
				# Phase 9B: with the spear, its haft held across in both hands
				# (12D: behind a shield, square on behind it, as a shield wall).
				_body.play("walk" if _moving else ("ss_wall" if behind_shield else ("sp2_block" if _ss and holding("spear") else "block")))
			elif _moving:
				_body.play("run")
			elif combat_near:
				_body.play(("ss_guard" if behind_shield else ("sp2_guard" if _ss else "spear_guard")) if holding("spear") else "combat_idle")
			else:
				_body.play("idle")
		else:
			_body.play("idle" if riding or (on_boat and use_helm) else ("run" if _moving else "idle"))
	_body.advance(delta)   # Phase 9A: this frame's pose, before the gear goes on it
	if riding:
		Horse.animate(_mount_look, delta, 1.0 if _moving else 0.0)
		# Sit in the saddle, whatever the horse's gait.
		_saddle = maxf(Horse.saddle_height(_mount_look) - HIPS, 0.2)
		_body.position = Vector3(0, _saddle, -0.05)
	_moving_last = _moving
	_moving = false
	_body.flash(hurt_flash > 0.0)

	var turn := Basis(Vector3.UP, _model.rotation.y)
	_lantern.visible = lantern and lantern_on and not dead
	_armour.visible = armour and armour_on and not dead and _look_mesh == null
	_restyle_gear()
	_restyle_ranger_armour()
	_spear.visible = equipped == "spear" and has_spear and not dead
	_sword.visible = equipped == "sword" and sword_tier >= 0 and not dead
	_axe.visible = equipped == "axe" and has_axe and not dead
	_pickaxe.visible = equipped == "pickaxe" and has_pickaxe and not dead
	_shield.visible = has_shield() and not dead
	if _shield.visible:
		_place_shield(turn, delta)
	if _armour.visible and _torso and _neck:
		_armour.global_transform = Transform3D(turn, _torso.global_position.lerp(_neck.global_position, 0.45))
	if _right_hand:
		if _spear.visible:
			# Held low and pointing forward, tipped slightly up.
			_spear.global_transform = Transform3D(turn * Basis(Vector3.RIGHT, PI / 2 - 0.3), _right_hand.global_position)
		# Phase 9A: in the combat clips the blade (or haft) turns with the hand,
		# easing in and out as they start and end; otherwise held as before.
		var want := 1.0 if _combat and str(_body._current).begins_with("Combat_") else 0.0
		_align = move_toward(_align, want, delta * 8.0)
		var grip := _hand_grip() if _align > 0.0 else Transform3D()
		if _spear.visible and _ss:
			# Phase 9B: in both hands, the haft along the grip (eased in and out like the blades).
			_spear.global_transform = _held(_spear.global_transform, grip)
		if _sword.visible:
			_sword.global_transform = _held(Transform3D(turn * Basis(Vector3.RIGHT, 0.7), _right_hand.global_position), grip)
		for tool in [_axe, _pickaxe]:
			if tool.visible:
				# Held by the end of the haft, head up and a little forward.
				tool.global_transform = _held(Transform3D(turn * Basis(Vector3.RIGHT, 0.5), _right_hand.global_position - turn * Vector3(0, 0.08, 0)), grip)
	_torch.visible = torch_time > 0.0 and not dead
	if _torch_embers:
		_torch_embers.set_meta("lit", _torch.visible)
	if _torch.visible and _left_hand:
		_torch.global_transform = Transform3D(turn, _left_hand.global_position)
		if _torch_light:
			_torch_light.light_energy = 2.2 + sin(Time.get_ticks_msec() / 90.0) * 0.15


## Phase 12D: the shield on the left arm (held in front, a little turned, as
## the soldiers hold theirs; in the 9B clips facing the way the forearm
## turns), or slung on your back.
func _place_shield(turn: Basis, delta: float) -> void:
	var want := 1.0 if _combat and str(_body._current).begins_with("Combat_ss_") else 0.0
	_sh_hold = move_toward(_sh_hold, want, delta * 8.0)
	if shield_on_arm() and _left_hand:
		var held := Transform3D(turn * Basis(Vector3.UP, 0.35), _left_hand.global_position + turn * Vector3(0.05, 0.05 + SHIELD_LIFT, 0.14))
		if _sh_hold > 0.0:
			held = CombatAnims.blend(held, CombatAnims.shield_hold(_left_hand.global_transform, CombatAnims.SHIELD_OFFSET), _sh_hold)
		_shield.global_transform = held
	elif _torso:
		# Face out behind you, hung between the shoulder blades.
		_shield.global_transform = Transform3D(turn * Basis(Vector3.UP, PI) * Basis(Vector3.FORWARD, 0.12),
			_torso.global_position + turn * Vector3(0, 0.02, -0.2))


## Phase 12D: whether you have a shield (and shields are on), and whether it's on your arm.
func has_shield() -> bool:
	return use_shields and shield_tier >= 0


func shield_on_arm() -> bool:
	return has_shield() and torch_time <= 0.0 and (holding("spear") or holding("sword"))


func die() -> void:
	dead = true
	land_now()   # (the body falls where you stand, not in mid-air)
	_body.play_once("death")


func count(item: String) -> int:
	return int(inventory.get(item, 0))


func add_item(item: String, amount: int) -> void:
	inventory[item] = count(item) + amount


func can_afford(cost: Dictionary) -> bool:
	for item in cost:
		if count(item) < int(cost[item]):
			return false
	return true


func pay(cost: Dictionary) -> void:
	for item in cost:
		inventory[item] = count(item) - int(cost[item])


## In first person the body is hidden (it still casts a shadow) and the held
## tool and torch are drawn in front of the camera by place_view_model().
func set_first_person(on: bool) -> void:
	first_person = on
	if not on:
		_torch_light.position = Vector3(0, 0.6, 0)
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = mode


## How far the view bobs up and down while walking, in metres.
func head_bob() -> float:
	return sin(_bob) * 0.035


## First person: puts the held tool at the lower right of the view and the torch
## at the lower left. Called after the camera has moved this frame.
func place_view_model(cam: Camera3D, delta: float) -> void:
	if not first_person or dead:
		return
	_fp_swing = maxf(_fp_swing - delta * 3.5, 0.0)
	if _moving_last:
		_bob += delta * 9.0
	var b := cam.global_transform.basis
	var o := cam.global_transform.origin
	var sway := Vector3(sin(_bob * 0.5) * 0.012, absf(sin(_bob * 0.5)) * 0.012, 0)
	# A swing chops down and forward.
	var chop := sin(_fp_swing * PI) * 1.0
	var hand := o + b * (Vector3(0.34, -0.52, -0.75) + sway + Vector3(-0.08 * chop, -0.04 * chop, -0.12 * chop))
	_armour.visible = false
	if _spear.visible:
		# Held low and pointing ahead; a swing is a thrust.
		var thrust := o + b * (Vector3(0.26, -0.4, -0.35 - 0.35 * chop) + sway)
		_spear.global_transform = Transform3D(b * Basis(Vector3.RIGHT, -PI / 2 + 0.12) * Basis(Vector3.FORWARD, 0.08), thrust)
	for tool in [_axe, _pickaxe, _sword]:
		if tool.visible:
			if tool == _sword and _combat and _fp_swing > 0.0 and cut_kind() != 2:
				# Phase 9A: the cut across (0) sweeps right to left, the blade laid
				# flat; the diagonal (1) falls from high right to low left.
				var p := 1.0 - _fp_swing
				var arc := sin(p * PI)
				var kind := cut_kind()
				var from := Vector3(0.42, -0.36, -0.6) if kind == 0 else Vector3(0.4, -0.18, -0.62)
				var to := Vector3(-0.32, -0.4, -0.7) if kind == 0 else Vector3(-0.22, -0.62, -0.72)
				var at := o + b * (from.lerp(to, smoothstep(0.0, 1.0, p)) + Vector3(0, 0, -0.12 * arc) + sway)
				var roll := (1.25 if kind == 0 else 0.7) - 0.25 * p
				tool.global_transform = Transform3D(b * Basis(Vector3.FORWARD, roll) * Basis(Vector3.RIGHT, -1.1 - 0.5 * arc), at)
				continue
			# Head forward and up, not in your face; a swing tips it further forward.
			tool.global_transform = Transform3D(b * Basis(Vector3.RIGHT, -0.9 - 0.8 * chop) * Basis(Vector3.FORWARD, 0.3), hand)
	if _shield.visible:
		if shield_on_arm():
			# Phase 12D: at the lower left, its face ahead; raised to the middle while blocking.
			var at := Vector3(-0.2, -0.32, -0.62) if block_pose else Vector3(-0.5, -0.55, -0.78)
			_shield.global_transform = Transform3D(b * Basis(Vector3.UP, PI + (0.1 if block_pose else 0.45)), o + b * (at + sway))
		else:
			_shield.visible = false   # on your back: out of sight
	if _torch.visible:
		_torch.global_transform = Transform3D(b * Basis(Vector3.RIGHT, -0.35) * Basis(Vector3.FORWARD, -0.2), o + b * (Vector3(-0.42, -0.6, -0.8) + sway))
		# Light the way ahead rather than the hands, which would glare white.
		_torch_light.global_position = o + b * Vector3(0, 0.4, -1.6)


func swing() -> void:
	swing_time = 0.15
	_fp_swing = 1.0
	if dead:
		return
	if _combat and not riding:
		# Phase 9A: the sword's three cuts in turn; a thrust with the spear; a
		# diagonal chop with the axe and pick; fists as before.
		match equipped:
			"sword":
				_body.play_once(["slash_h", "slash_d", "slash_v"][_cut % 3], 1.0)
				_cut += 1
				return
			"spear":
				if _ss:
					# Phase 9B: low and high in turn, both hands on the haft (12D:
					# one hand, past the shield's edge and over its rim, with one on the arm).
					var pre := "ss" if shield_on_arm() else "sp2"
					_body.play_once(pre + ("_thrust" if _thrusts % 2 == 0 else "_thrust_high"), 1.0)
					_thrusts += 1
				else:
					_body.play_once("thrust", 1.0)
				return
			"axe", "pickaxe":
				_body.play_once("slash_d", 1.15)
				return
	_body.play_once("punch" if equipped == "hands" else "slash", 2.2 if equipped == "sword" else 1.6)


## The cut the first-person view shows (0 across, 1 diagonal, 2 overhead).
func cut_kind() -> int:
	return (_cut - 1) % 3 if _combat and holding("sword") else 2


## Where the right hand grips, as it is this frame (read from the skeleton's
## pose, not the bone attachment, which follows a frame behind).
func _hand_grip() -> Transform3D:
	var sk: Skeleton3D = _body.skeleton
	var i := sk.find_bone("hand_r") if sk else -1
	if i < 0:
		return _right_hand.global_transform
	var g := sk.global_transform * sk.get_bone_global_pose(i)
	var b := g.basis.orthonormalized()
	return Transform3D(b * Basis(Vector3.RIGHT, PI / 2), g.origin + b.y * 0.07 * g.basis.get_scale().y)


## A tool's place: as it used to be held, eased toward the grip as `_align` rises.
func _held(old: Transform3D, grip: Transform3D) -> Transform3D:
	if _align <= 0.0:
		return old
	var q := old.basis.get_rotation_quaternion().slerp(grip.basis.get_rotation_quaternion(), _align)
	return Transform3D(Basis(q), old.origin.lerp(grip.origin, _align))


## Puts a tool in your hand ("hands" puts it away). Returns false if you don't have it.
func equip(tool: String) -> bool:
	if not owns(tool):
		return false
	equipped = tool
	return true


func owns(tool: String) -> bool:
	match tool:
		"hands": return true
		"spear": return has_spear
		"sword": return sword_tier >= 0
		"axe": return has_axe
		"pickaxe": return has_pickaxe
	return false


func holding(tool: String) -> bool:
	return equipped == tool and owns(tool)


## Damage a swing does with what's in your hand.
func attack_damage() -> int:
	if holding("spear"):
		return int(Gear.info("spear", spear_tier)["damage"])
	if holding("sword"):
		return int(Gear.info("sword", sword_tier)["damage"])
	if holding("axe"):
		return 2
	return 1


func attack_reach() -> float:
	if holding("spear"):
		return Gear.reach("spear", spear_tier)
	if holding("sword"):
		return Gear.reach("sword", sword_tier)
	return 24.0


## Seconds between swings: a sword is quicker than a spear or your fists.
func attack_cooldown() -> float:
	var base := Gear.SPEAR_COOLDOWN
	if holding("sword"):
		base = Gear.cooldown("sword", sword_tier)
	elif holding("spear"):
		base = Gear.cooldown("spear", spear_tier)   # Phase 12D: the lance is slower
	return base * (1.0 - mod("quick_hands"))


## Phase 12A: a skill's change to its value (0 without it).
func mod(id: String) -> float:
	return float(prog_mods.get(id, 0.0))


func wearing_armour() -> bool:
	return armour and armour_on


## The share of a bite your armour stops (0 without armour).
func armour_reduction() -> float:
	return float(Gear.info("armour", armour_tier)["reduce"]) if wearing_armour() else 0.0


## How much your armour slows the cold (hide keeps you warm).
func armour_warmth() -> float:
	return float(Gear.info("armour", armour_tier)["warmth"]) if wearing_armour() else 0.0


## Colours the spear, sword and armour for the materials they're made of.
func _restyle_gear() -> void:
	var gear_key := "%d/%d/%d/%d" % [spear_tier, sword_tier, armour_tier, shield_tier]
	if gear_key == _gear_look:
		return
	_gear_look = gear_key
	if spear_tier >= 0:
		var g := Gear.info("spear", spear_tier)
		if _spear_mesh:
			_spear_mesh.mesh = load(SPEAR_MODELS[clampi(spear_tier, 0, SPEAR_MODELS.size() - 1)])
		else:
			_tint(_spear, [g["shaft"], g["tip"]])
	if sword_tier >= 0 and _sword_mesh:
		_sword_mesh.mesh = load(SWORD_MODELS[clampi(sword_tier, 0, SWORD_MODELS.size() - 1)])
	elif sword_tier >= 0:
		var g := Gear.info("sword", sword_tier)
		_tint(_sword, [g["blade"], g["blade"], g["hilt"], g["hilt"].darkened(0.3), g["hilt"]])
	if shield_tier >= 0:
		_shield_mesh.mesh = load(SHIELD_MODELS[clampi(shield_tier, 0, SHIELD_MODELS.size() - 1)])
	if armour_tier >= 0:
		var g := Gear.info("armour", armour_tier)
		_tint(_armour, [g["color"], g["color"].darkened(0.12), g["trim"], g["trim"]])


## PE1 step 2: a new look for this character (cleaned: unknown values become the
## defaults), shown at once: body, armour shell and helmet.
func set_look(new_look: Dictionary) -> void:
	look = Appearance.clean(new_look)
	_apply_look()


func _apply_look() -> void:
	if _look_mesh == null:
		return
	Appearance.apply(_look_mesh, look)
	_armour_look = ""   # (the shell is styled again next frame)
	_restyle_ranger_armour()
	var head := str(look.get("headgear", "hood"))
	var accent: Color = Appearance.ACCENT_COLOURS.get(str(look.get("accent", "iron")), Appearance.ACCENT_COLOURS["iron"])
	var key := "%s/%s" % [head, accent.to_html(false)]
	if key == _helmet_key:
		return
	_helmet_key = key
	if _helmet != null and is_instance_valid(_helmet):
		_helmet.queue_free()
	_helmet = Helmets.attach(_body, head, accent)
	if _helmet != null:
		_set_view_layers(_helmet)


## The helmet follows the body's first-person setting (shadow only).
func _set_view_layers(node: Node3D) -> void:
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		(mi as GeometryInstance3D).cast_shadow = (_look_mesh as GeometryInstance3D).cast_shadow


## The ranger's armour shell: shown while armour is worn (it is skinned, so it
## stays on through every animation, death included), in the tier's colours;
## hide is leather, the rest metal. PE1: the chosen look can show a style of its
## own whatever is worn (cosmetic), and its accent and tabard (character_appearance.gd).
func _restyle_ranger_armour() -> void:
	if _look_mesh == null:
		return
	var on := armour and armour_on
	var key := "%s/%d/%s" % [on, armour_tier, look.hash()]
	if key == _armour_look:
		return
	_armour_look = key
	var g := Gear.info("armour", armour_tier) if on else {}
	Appearance.apply_armour(_look_mesh, look, on, g.get("color", Color.GRAY), g.get("trim", Color.DIM_GRAY),
		0.0 if armour_tier == 0 else 0.8)


func _tint(node: Node3D, colors: Array) -> void:
	var parts := node.get_children()
	for i in mini(parts.size(), colors.size()):
		var mi := parts[i] as MeshInstance3D
		if mi and mi.material_override is StandardMaterial3D:
			(mi.material_override as StandardMaterial3D).albedo_color = colors[i]
			var shiny: bool = colors[i].s < 0.35 and colors[i].v > 0.55
			(mi.material_override as StandardMaterial3D).metallic = 0.6 if shiny else 0.0
			(mi.material_override as StandardMaterial3D).roughness = 0.35 if shiny else 0.9


func lantern_lit() -> bool:
	return lantern and lantern_on
