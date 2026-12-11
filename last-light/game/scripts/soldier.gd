## A soldier in your army: a legionary, archer, cavalryman or centurion.
## Follows you in formation, guards a spot, or holds where you send it, and
## fights wolves. Soldiers have names and rise through the ranks with kills.
extends Node3D

const World = preload("res://scripts/world.gd")
const Art = preload("res://scripts/art.gd")
const CharacterModel = preload("res://scripts/character_model.gd")
const Wolf = preload("res://scripts/wolf.gd")
const SURVIVOR := preload("res://models/adventurer.glb")
## Phase 4D (GRAPHICS_PHASE_4D_LEGIONARY.md): the standard legionary's body is
## built from the same CC0 kits as the player's ranger (tools/build_legionary_model.gd):
## one skinned surface, one shared material, ~5.5k triangles, LODs. The other
## kinds keep the adventurer for now. Off with ?legionary=0 (set before
## soldiers are made), to compare with the old look.
const LEGIONARY := "res://models/soldiers/legionary.scn"
const Appearance = preload("res://scripts/character_appearance.gd")
static var use_legionary_model := true
## The legionary's iron plates (Gear's iron armour colours, as the player's shell).
const LEGIONARY_IRON := [Color("7d8186"), Color("5d6166"), 0.8]
## The kit (helmet, shield) is placed on bones that sit differently in the new
## rig: its head bone is lower in the head and its hand bone is at the wrist,
## not the palm. These keep the kit where it was on the body: the helmet's lift
## and size (the adventurer's head was larger), and the shield's lift.
const NEW_HELMET_LIFT := 0.05
const NEW_HELMET_SCALE := 0.88
const NEW_SHIELD_LIFT := 0.16
## Phase 4D.2 (GRAPHICS_PHASE_4D2_CENTURION.md): the centurion's body is the
## legionary's with an officer's kit built into the same surface (a crested
## galea, phalerae, a red cloak; tools/build_centurion_model.gd), drawn with
## the legionary's own material. Off with ?centurion=0, to compare.
const CENTURION := "res://models/soldiers/centurion.scn"
static var use_centurion_model := true
## The centurion's plates: steel with gold trim (Gear's steel and gilded colours).
const CENTURION_STEEL := [Color("c4cad2"), Color("e0b43c"), 0.85]
## One material for legionaries and centurions: the legionary's (see _share_material).
static var _soldier_material: Material
## Phase 4E.2 (GRAPHICS_PHASE_4E2_SPEARS_SHIELDS.md): modelled spears and
## shields (tools/build_weapon_models.gd), one mesh each on the shared weapons
## and shields materials: the legionaries' pilum and painted scutum, the
## centurion's bronze-fitted hasta and officer's scutum, the cavalry's lance.
## Off with ?spears=0 and ?shields=0 (each on its own), to compare.
const SPEAR_MODELS := {"legionary": "res://models/weapons/spear_pilum.res",
	"centurion": "res://models/weapons/spear_officer.res", "cavalry": "res://models/weapons/spear_lance.res"}
const SHIELD_MODELS := {"legionary": "res://models/weapons/scutum.res",
	"centurion": "res://models/weapons/scutum_centurion.res"}
static var use_new_spears := true
static var use_new_shields := true
const Horse = preload("res://scripts/horse.gd")
## Phase 4E.5: the kit is drawn in batches, one per kind of piece (kit_batcher.gd).
const KitBatcher = preload("res://scripts/kit_batcher.gd")
## Phase 9A (GRAPHICS_PHASE_9A_MELEE_COMBAT_ANIMATIONS.md): legionaries and
## centurions (the shared rig) thrust with the spear behind the shield instead
## of the rig's leaping sword spin, stand on guard while an enemy is in sight,
## and chop at work. The clips are baked once and shared (combat_anims.gd).
const CombatAnims = preload("res://scripts/combat_anims.gd")
var _combat := false
var _engaged := false
var _ss := false        # Phase 9B: the spear and shield clips are in (legionaries, centurions)
var _hold := 0.0        # Phase 9B: how much the spear and shield hang on the hands (eased)
var _strikes := 0       # Phase 9B: thrusts low and high in turn

const MAX_ARMY := 100
const PER_BARRACKS := 10
const DRAW_DISTANCE := 720.0  # game pixels (45 m): farther soldiers aren't drawn or animated
const INSPIRE_RADIUS := 110.0
const WORK_STROKE := 2.0  # seconds between strokes of work  # a centurion makes soldiers this close fight harder

## Unit types. Costs are paid at a barracks.
const KINDS := {
	"legionary": {"name": "Legionary", "hp": 60.0, "damage": 1, "reach": 26.0, "cooldown": 0.8, "speed": 92.0,
		"sight": 170.0, "cost": {"wood": 3, "stone": 2, "berries": 5},
		"about": "Shield and spear: the backbone of the legion."},
	"archer": {"name": "Archer", "hp": 40.0, "damage": 1, "reach": 130.0, "cooldown": 1.3, "speed": 95.0,
		"sight": 200.0, "cost": {"wood": 6, "berries": 5},
		"about": "Shoots wolves from a distance. Best behind the line or on the walls."},
	"cavalry": {"name": "Cavalry", "hp": 90.0, "damage": 2, "reach": 30.0, "cooldown": 0.9, "speed": 150.0,
		"sight": 260.0, "cost": {"wood": 6, "berries": 12, "hide": 2},
		"about": "Fast riders who run wolves down."},
	"centurion": {"name": "Centurion", "hp": 110.0, "damage": 2, "reach": 26.0, "cooldown": 0.8, "speed": 92.0,
		"sight": 170.0, "cost": {"iron": 3, "gold": 1, "berries": 5},
		"about": "An officer. Soldiers near him hit harder (+1) and heal faster. One per barracks."},
}
## Front to back in a formation.
const KIND_ORDER := ["centurion", "legionary", "cavalry", "archer"]
## [rank name, kills needed]. Each rank adds 20% health; Elite and Hero hit harder.
const RANKS := [["Recruit", 0], ["Veteran", 3], ["Elite", 8], ["Hero", 15]]
## The formations Z cycles through. Phase 10A (GRAPHICS_PHASE_10A_SOLDIER_FORMATIONS.md)
## adds the column and the compact block, and makes the shield wall a wide,
## shallow defensive front; with ?formations=0, the three as before.
static var FORMATIONS := ["line", "shield wall", "wedge"]
const FORMATIONS_10A := ["line", "column", "compact", "shield wall", "wedge"]
## Developers: ?formations=0 (or --formations=0) is the soldiers' movement and
## formations as before 10A (set by main.gd before any soldier is made).
static var use_formations := true
const PRAENOMINA := ["Marcus", "Gaius", "Lucius", "Titus", "Quintus", "Publius", "Gnaeus", "Aulus", "Decimus",
	"Sextus", "Servius", "Tiberius", "Manius", "Spurius", "Numerius", "Appius", "Kaeso", "Vibius"]
const NOMINA := ["Varro", "Cassius", "Flavius", "Junius", "Valerius", "Antonius", "Cornelius", "Aurelius",
	"Fabius", "Licinius", "Claudius", "Domitius", "Sulpicius", "Pompeius", "Octavius", "Marius", "Vettius",
	"Sertorius", "Calpurnius", "Petronius", "Rufus", "Naso", "Crassus", "Brutus"]

var world: World
var kind := "legionary"
var soldier_name := ""
var kills := 0
var pos := Vector2.ZERO
var hp := 60.0
## "follow" (behind you in formation), "guard" (rings round a point),
## "hold" (in formation at a point you sent them to) or "work" (at a job).
var mode := "follow"
## Workers: "wood", "stone" or "farm", and what they're working on.
var job := ""
var work_at := Vector2.ZERO
var worked := false  # finished a stroke of work this frame
var guard_point := Vector2.ZERO  # the guard or hold point
var order_facing := Vector2.UP  # which way a holding group faces
var formation := "line"
var slot := 0  # place in the formation
var group_size := 1  # how many share the formation
var facing := Vector2.DOWN
var dead := false
var inspired := false  # a centurion is close
var selected := false
var ranked_up := ""  # the new rank, for one frame after a promotion

var _model: Node3D
var _body: CharacterModel
var _right_hand: Node3D
var _left_hand: Node3D
var _head: Node3D
var _kit: Array = []  # top-level pieces that follow the body
var _shield: Node3D
var _helmet: Node3D
var _spear: Node3D
var _bow: Node3D
var _horse: Node3D
var _horse_look: Dictionary = {}
var _ring: MeshInstance3D
var _label: Label3D
var _cooldown := 0.0
var _hurt := 0.0
var _moving := false
var _shown := true
var _thrust := 0.0
var _detour_time := 0.0
var _detour_side := 1.0
# Phase 10A: moving as a formation.
## The army's trail (formation_trail.gd), for following you; set by main.gd.
var trail: RefCounted = null
## Where a marching group's formation is now (main.gd moves it), or INF.
var march_anchor := Vector2.INF
## How far this soldier is from its place (main.gd keeps a march together by it).
var slot_gap := 0.0
var _ahead := Vector2.ZERO      # the way the formation faces at this soldier's place
var _centre := Vector2.ZERO     # the formation's middle line, level with this soldier's place
var _raw_post := Vector2.INF    # the last place worked out, before moving it off a tree
var _adj_post := Vector2.ZERO   # ... and where it went
var _settled := false           # standing in place (hysteresis: no shuffling)
var _in_reach := false          # a target within reach this frame
var _progress := 1.0            # how much of its step the last move made (blocked: low)
var _stuck := 0.0
var _fall_in := 0.0             # seconds left going to the middle line first (unsticking)
var _fall_in_point := Vector2.ZERO

# ---------- Phase 10D (GRAPHICS_PHASE_10D_GUARD_PATROL_SYSTEMS.md) ----------
## Developers: ?guardPatrol=0 (or --guardPatrol=0) is guard duty as before
## (rings round the guard point; set by main.gd before any soldier is made).
static var use_patrol := true
## Phase 10F: places checked for open ground (10A's _walkable_post), for the benchmarks.
static var place_checks := 0
## Phase 10F: a soldier stuck on a corner (no headway for over a second) takes
## a side lane round it, a tile or two to one side, with open ground beyond,
## before falling in on the middle line (which ran into the same corner, and
## left it stuck for good). Off with ?aiOptimization=0 (as before).
static var stuck_recovery := true
static var unsticks := 0
## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): a soldier blocked for
## a moment (a building several tiles wide in the way: a side lane doesn't get
## round it) finds a way round, tile by tile (A*, no cutting corners, within
## PATH_RADIUS tiles), and follows it while its goal stays put. Searched only
## when blocked, at most once every PATH_RETRY seconds each. Off with
## ?soldierPaths=0 (as before: straight on, side lanes, the middle line).
static var use_paths := true
## Wall-walk (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): soldiers stand guard
## and walk on top of the walls; up and down beside the wall they want.
static var use_wall_walk := true
var on_wall := false
var _wall_y := NAN   # the height drawn at, eased up and down the wall
static var path_searches := 0
static var path_usec := 0
const PATH_RADIUS := 28
const PATH_MAX_NODES := 3000
const PATH_RETRY := 1.5
const PATH_BLOCKED := 0.5      # seconds without headway before it searches
var _path: Array = []          # tile centres still to walk to
var _path_goal := Vector2.INF  # the goal it was found for
var _path_wait := 0.0
var _blocked := 0.0
## On guard (T): its post beside one of your towers, gates or barracks, and
## the way it faces from there (main.gd hands these out), or INF: the ring.
var guard_post := Vector2.INF
var guard_face := Vector2.ZERO
## A patrol: the posts it walks round, in order, and which it's going to.
var patrol_route: Array = []
var patrol_i := 0
var _patrol_wait := 0.0          # seconds left watching at this waypoint
var _patrol_trying := 0.0        # seconds spent trying to reach this waypoint
var _watch_dir := Vector2.ZERO   # where it is looking now (a sweep round the way its post faces)
var _watch_base := Vector2.ZERO
var _watch_timer := 0.0
var _duty_rng := RandomNumberGenerator.new()
var _work_timer := 1.0


static func info(k: String) -> Dictionary:
	return KINDS.get(k, KINDS["legionary"])


static func random_name(rng: RandomNumberGenerator) -> String:
	return "%s %s" % [PRAENOMINA[rng.randi() % PRAENOMINA.size()], NOMINA[rng.randi() % NOMINA.size()]]


static func rank_for(kill_count: int) -> int:
	var r := 0
	for i in RANKS.size():
		if kill_count >= int(RANKS[i][1]):
			r = i
	return r


func rank() -> int:
	return rank_for(kills)


func rank_name() -> String:
	return str(RANKS[rank()][0])


func title() -> String:
	return "%s %s, %s" % [rank_name(), soldier_name, str(info(kind)["name"]).to_lower()]


func max_hp() -> float:
	return float(info(kind)["hp"]) * (1.0 + 0.2 * rank())


func damage() -> int:
	var r := rank()
	return int(info(kind)["damage"]) + (1 if inspired else 0) + (1 if r >= 2 else 0) + (1 if r >= 3 else 0)


func _ready() -> void:
	_model = Node3D.new()
	add_child(_model)
	_body = CharacterModel.new()
	_model.add_child(_body)
	var tunic := {"legionary": "8b2e2e", "archer": "4f5d2f", "cavalry": "7a2a3a", "centurion": "6e1f1f"}
	var cloth := Color(tunic.get(kind, "8b2e2e"))
	var actions := {
		"idle": ["Man_Idle", "Idle"], "run": ["Man_Run", "Run"], "slash": ["Man_SwordSlash", "Sword_Slash"],
		"death": ["Man_Death", "Death"],
	}
	if uses_new_model():
		var centurion := kind == "centurion"
		var scene: PackedScene = load(CENTURION if centurion else LEGIONARY)
		_share_material(scene)
		_body.build(scene, 1.62, false, actions)
		var plates: Array = CENTURION_STEEL if centurion else LEGIONARY_IRON
		Appearance.set_armour(_body._meshes[0], true, plates[0], plates[1], float(plates[2]))
	else:
		_body.build(SURVIVOR, 1.62, false, actions,
			{"Shirt": {"color": cloth}, "Green": {"color": cloth}, "LightGreen": {"color": cloth.lightened(0.12)},
			"Pants": {"color": Color("3a2a1a")}, "Brown": {"color": Color("3a2a1a")}})
	_right_hand = _body.bone_follower("Palm.R")
	_left_hand = _body.bone_follower("Palm.L")
	_head = _body.bone_follower("Head")
	if CombatAnims.enabled and uses_new_model():
		_combat = CombatAnims.install(_body)
		_ss = _combat and kind in ["legionary", "centurion"] and CombatAnims.has_spear_shield(_body)
	match kind:
		"archer":
			_build_archer()
		"cavalry":
			_build_horse()
			_build_helmet(Color("8f8f95"), false)
			_build_spear()
		"centurion":
			if not uses_new_model():
				# The new body has its crested helmet and cloak built in.
				_build_helmet(Color("b8b8bf"), true)
				var cloak := Art.part(_model, Art.box(Vector3(0.42, 0.75, 0.04)), Color("9e2a24"), Vector3(0, 0.95, -0.17), Vector3(0.12, 0, 0))
				cloak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_build_shield(Color("6e1f1f"))
			_build_spear()
		_:
			_build_helmet(Color("a07a3a"), false)
			_build_shield(Color("8e2323"))
			_build_spear()
	# Each piece of kit is one mesh (fewer draw calls), and so are the pieces
	# worn on the body (a cloak, a quiver of arrows).
	# Every soldier of a kind wears the same kit, so they share the merged meshes.
	for i in _kit.size():
		Art.bake(_kit[i], Art.parts_of(_kit[i]), "kit:%s:%d" % [kind, i])
	Art.bake(_model, Art.parts_of(_model), "worn:" + kind)
	# With up to a hundred soldiers, shadows cost too much.
	for mi in find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for piece in _kit:
		KitBatcher.adopt(piece)
	_ring = Art.part(self, _ring_mesh(), Color(0.45, 1.0, 0.45), Vector3(0, 0.06, 0), Vector3.ZERO, 0.0, true)
	_ring.visible = false
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.006
	_label.font_size = 40
	_label.outline_size = 10
	_label.position = Vector3(0, 2.5 if kind == "cavalry" else 2.15, 0)
	_label.no_depth_test = true
	_label.visible = false
	add_child(_label)
	hp = minf(hp, max_hp())
	position = world.to_3d(pos)


## True if this soldier wears a phase 4D body (the standard legionary, 4D;
## the centurion, 4D.2). Every other kind keeps the adventurer.
func uses_new_model() -> bool:
	return (kind == "legionary" and use_legionary_model) or (kind == "centurion" and use_centurion_model)


## Legionaries and centurions are drawn with one material: the centurion's
## mesh is given the legionary's material instance (same shader, same atlas)
## the first time it is used. Without the legionary model (?legionary=0) the
## centurion keeps its own copy, with the same textures.
static func _share_material(scene: PackedScene) -> void:
	if _soldier_material != null or not use_legionary_model or scene.resource_path != CENTURION:
		return
	# Every instance of a loaded scene shares its mesh, so this is done once.
	var legionary: Node = (load(LEGIONARY) as PackedScene).instantiate()
	_soldier_material = (legionary.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh.surface_get_material(0)
	legionary.free()
	var probe: Node = scene.instantiate()
	(probe.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh.surface_set_material(0, _soldier_material)
	probe.free()


static func _ring_mesh() -> Mesh:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.52
	torus.rings = 16
	torus.ring_segments = 4
	return torus


## Moves and fights. `leader`/`leader_facing` are where you are and face.
## Returns a wolf this soldier killed this frame, or null.
func tick(delta: float, leader: Vector2, leader_facing: Vector2, wolves: Array) -> Wolf:
	ranked_up = ""
	worked = false
	if dead:
		_body.tick(delta)
		return null
	var stats := info(kind)
	_cooldown = maxf(_cooldown - delta, 0.0)
	_hurt = maxf(_hurt - delta, 0.0)
	_thrust = maxf(_thrust - delta * 4.0, 0.0)
	hp = minf(hp + delta * (2.5 if inspired else 1.0), max_hp())

	var home := _post(leader, leader_facing)
	var sight: float = stats["sight"]
	var reach: float = stats["reach"]
	var target: Wolf = null
	var best := sight
	for wolf in wolves:
		var d: float = wolf.pos.distance_to(pos)
		# Guards and holding groups don't chase far from their post.
		if d < best and (mode == "follow" or wolf.pos.distance_to(guard_point) < sight * 1.3):
			best = d
			target = wolf

	_engaged = target != null
	_in_reach = false
	slot_gap = pos.distance_to(home)
	var killed: Wolf = null
	var goal := home
	if target != null:
		goal = target.pos
		var dist := pos.distance_to(target.pos)
		if dist <= reach:
			goal = pos
			_in_reach = true
			facing = (target.pos - pos).normalized()
			if _cooldown <= 0.0:
				_cooldown = float(stats["cooldown"])
				_strike(target)
				Wolf.net_source = 1 if kind == "archer" else 0   # (MP5: an archer's arrow, for the others' view)
				Wolf.net_striker = self
				target.hurt(damage(), pos)
				if target.hp <= 0:
					killed = target
					_add_kill()
		elif kind == "archer":
			# Archers close in only until the wolf is in range.
			goal = pos + (target.pos - pos).normalized() * (dist - reach * 0.85)
	if use_formations and target == null and mode != "work":
		_march_to(goal, delta, float(stats["speed"]))   # Phase 10A: into place in the formation
		if use_patrol and mode == "guard":
			_guard_duty(delta)
	else:
		_settled = false
		_move_toward(goal, delta, (4.0 if mode == "work" else 10.0) if target == null else 2.0, float(stats["speed"]))
	# Workers swing their axe, pick or hoe when they're at the job.
	if mode == "work" and target == null and pos.distance_to(home) < 8.0:
		if work_at.distance_to(pos) > 1.0:
			facing = (work_at - pos).normalized()
		_work_timer -= delta
		if _work_timer <= 0.0:
			_work_timer = WORK_STROKE
			_body.play_once("slash_d" if _combat else "slash", 1.1)
			worked = true
	_animate(delta)
	return killed


# ---------- MP5+: another player's soldier, as a copy (no AI) ----------

var net_proxy := false


## Goes where its player's game says (shared_combat.gd sets its goal).
func net_follow(delta: float) -> void:
	if dead:
		_body.tick(delta)
		return
	var goal: Vector2 = get_meta("goal", pos)
	_moving = pos.distance_to(goal) > 1.5
	pos = goal if pos.distance_to(goal) > 120.0 else pos.lerp(goal, minf(delta * 8.0, 1.0))
	_hurt = maxf(_hurt - delta, 0.0)
	_thrust = maxf(_thrust - delta * 4.0, 0.0)
	_animate(delta)


## Its strike, as its player's game played it.
func net_strike() -> void:
	match kind:
		"archer":
			_body.play_once("slash", 2.2)
		"cavalry":
			_thrust = 1.0
		_:
			_engaged = true
			if _ss:
				_body.play_once("ss_thrust" if _strikes % 2 == 0 else "ss_thrust_high", 1.0)
				_strikes += 1
			elif _combat:
				_body.play_once("thrust", 1.0)
			else:
				_body.play_once("slash", 1.6)


## Public for MP5+: a kill counted for its rank (the room confirmed it).
func count_kill() -> void:
	_add_kill()


func _add_kill() -> void:
	var before := rank()
	kills += 1
	if rank() > before:
		ranked_up = rank_name()
		hp = max_hp()
		_update_label()


func _strike(target: Wolf) -> void:
	match kind:
		"archer":
			_body.play_once("slash", 2.2)
			_shoot(target.position + Vector3(0, 0.4, 0))
		"cavalry":
			_thrust = 1.0  # a lance thrust from the saddle
		_:
			if _ss:
				# Phase 9B: low and high in turn, the shield turning aside to let it through.
				_body.play_once("ss_thrust" if _strikes % 2 == 0 else "ss_thrust_high", 1.0)
				_strikes += 1
			elif _combat:
				_body.play_once("thrust", 1.0)   # behind the shield, the hips driving it
			else:
				_body.play_once("slash", 1.6)


## An arrow that flies to the target (the hit itself is instant).
func _shoot(at: Vector3) -> void:
	var arrow := Node3D.new()
	arrow.top_level = true
	add_child(arrow)
	Art.part(arrow, Art.cylinder(0.012, 0.012, 0.7, 4), Color("caa472"), Vector3.ZERO, Vector3(PI / 2, 0, 0))
	Art.part(arrow, Art.cylinder(0.0, 0.03, 0.08, 4), Color("8a8f95"), Vector3(0, 0, 0.38), Vector3(PI / 2, 0, 0))
	var from := global_position + Vector3(0, 1.35, 0)
	arrow.global_position = from
	if from.distance_to(at) > 0.1:
		arrow.look_at(at, Vector3.UP, true)
	var tween := arrow.create_tween()
	tween.tween_property(arrow, "global_position", at, clampf(from.distance_to(at) / 30.0, 0.08, 0.4))
	tween.tween_callback(arrow.queue_free)


func hurt(amount: float) -> bool:
	hp -= amount
	_hurt = 0.2
	if _ss and hp > 0.0 and _body._oneshot <= 0.0 and not _moving:
		_body.play_once("ss_block")   # Phase 9B: the blow lands on the shield (only the look: the damage is as before)
	if hp <= 0.0 and not dead:
		dead = true
		selected = false
		for piece in _kit:
			(piece as Node3D).visible = false
		_ring.visible = false
		_label.visible = false
		_body.flash(false)
		_body.play_once("death")
		return true
	return false


var show_name := false  # name tags only when few are picked, or for veterans


func set_selected(on: bool, with_name: bool = true) -> void:
	selected = on and not dead
	show_name = with_name
	_ring.visible = selected and _shown
	_update_label()


func _update_label() -> void:
	_label.text = "%s\n%s" % [soldier_name, rank_name()] if rank() > 0 else soldier_name
	_label.modulate = Color(1.0, 0.85, 0.4) if rank() >= 2 else Color(1, 1, 1)
	_label.visible = selected and show_name and _shown


## Where this soldier should stand.
func _post(leader: Vector2, leader_facing: Vector2) -> Vector2:
	if mode == "work":
		return guard_point
	if mode == "guard":
		# Rings around the guard point: 6 soldiers in the first ring, 12 in the next, and so on.
		var ring := 1
		var index := slot
		while index >= ring * 6:
			index -= ring * 6
			ring += 1
		var angle := index * TAU / (ring * 6) + ring * 0.5
		if use_patrol and use_formations and (not patrol_route.is_empty() or guard_post != Vector2.INF):
			# Phase 10D: a patrol's next waypoint, or its post; looking out from there.
			_centre = guard_point
			var at: Vector2 = patrol_route[patrol_i % patrol_route.size()] if not patrol_route.is_empty() else guard_post
			var face: Vector2 = guard_face if patrol_route.is_empty() else ((at - guard_point).normalized() if at.distance_to(guard_point) > 1.0 else Vector2.UP)
			_watch_base = face
			_ahead = _watch_dir if _watch_dir != Vector2.ZERO else face
			return _walkable_post(at, guard_point)
		if use_formations:
			_ahead = Vector2.from_angle(angle)   # a ring faces outward, all round
			_centre = guard_point
			return _walkable_post(guard_point + _ahead * (18.0 * ring), guard_point)
		return guard_point + Vector2.from_angle(angle) * (18.0 * ring)
	var spot := formation_offset(slot, group_size, formation)  # x: to the side, y: rows back
	if use_formations:
		if mode == "hold":
			# At the order's point, or where the marching formation has got to.
			var ahead_h := order_facing.normalized() if order_facing.length() > 0.1 else Vector2.UP
			_ahead = ahead_h
			_centre = (march_anchor if march_anchor != Vector2.INF else guard_point) - ahead_h * spot.y
			return _walkable_post(_centre + ahead_h.orthogonal() * spot.x, _centre)
		if trail != null:
			# Laid out along the path you walked, not straight behind where you face.
			var at: Array = trail.call("sample", 22.0 + spot.y)
			var back_t: Vector2 = at[1]
			_ahead = -back_t
			_centre = at[0]
			return _walkable_post(_centre + back_t.orthogonal() * spot.x, _centre)
	if mode == "hold":
		var ahead := order_facing.normalized() if order_facing.length() > 0.1 else Vector2.UP
		return guard_point - ahead * spot.y + ahead.orthogonal() * spot.x
	var back := -leader_facing.normalized() if leader_facing.length() > 0.1 else Vector2.UP
	return leader + back * (22.0 + spot.y) + back.orthogonal() * spot.x


## A place in a formation, in game pixels: x is to the side of the centre,
## y is how far behind the front row.
static func formation_offset(i: int, n: int, shape: String) -> Vector2:
	if use_formations:
		match shape:
			"column":
				# Two abreast (three for a big army), file after file: for paths and gaps.
				var cols := 2 if n <= 16 else 3
				var r := i / cols
				var in_row := mini(n - r * cols, cols)
				return Vector2((float(i % cols) - (in_row - 1) / 2.0) * 12.0, r * 14.0)
			"compact":
				# A close square block: the army kept together.
				var cols := maxi(int(ceil(sqrt(float(maxi(n, 1))))), 1)
				var r := i / cols
				var in_row := mini(n - r * cols, cols)
				return Vector2((float(i % cols) - (in_row - 1) / 2.0) * 11.0, r * 11.0)
			"shield wall":
				# Defensive: a wide front, shoulder to shoulder, at most three deep.
				var rows := 3 if n >= 12 else (2 if n >= 4 else 1)
				var cols := int(ceil(float(maxi(n, 1)) / rows))
				var r := i / cols
				var in_row := mini(n - r * cols, cols)
				return Vector2((float(i % cols) - (in_row - 1) / 2.0) * 10.0, r * 11.0)
	match shape:
		"shield wall":
			# A tight block, shoulder to shoulder.
			var cols := maxi(int(ceil(sqrt(float(maxi(n, 1))))), 1)
			var row := i / cols
			var in_row := mini(n - row * cols, cols)
			return Vector2((float(i % cols) - (in_row - 1) / 2.0) * 10.0, row * 10.0)
		"wedge":
			# A point at the front, widening row by row.
			var row := 0
			var first := 0
			while first + row + 1 <= i:
				first += row + 1
				row += 1
			return Vector2((float(i - first) - row / 2.0) * 14.0, row * 13.0)
	# Line: ranks of ten.
	var r := i / 10
	var in_line := mini(n - r * 10, 10)
	return Vector2((float(i % 10) - (in_line - 1) / 2.0) * 14.0, r * 16.0)


func _move_toward(goal: Vector2, delta: float, stop_at: float, speed: float, boost := true) -> void:
	if use_wall_walk:
		goal = _wall_leg(goal)
	var to_goal := goal - pos
	_moving = to_goal.length() > stop_at
	_path_wait = maxf(_path_wait - delta, 0.0)
	if not _moving:
		_progress = 1.0
		_path.clear()
		_blocked = 0.0
		# (10A: a soldier striking keeps facing what it strikes.)
		if mode == "hold" and order_facing.length() > 0.1 and not (use_formations and _in_reach):
			facing = order_facing.normalized()
		return
	# Phase 14B: on a way round something, toward its next tile instead.
	var full_goal := goal
	# (Sent somewhere, it marches toward a point a little ahead of it on the
	# way: the way round is found to where it was sent, not to that point.)
	var far_goal := guard_point if mode == "hold" and guard_point != Vector2.INF and not on_wall else goal
	if not _path.is_empty():
		if _path_goal.distance_to(far_goal) > 40.0:
			_path.clear()   # (the goal moved on: straight for it again, searching if blocked)
		else:
			while _path.size() > 1 and pos.distance_to(_path[0]) < 6.0:
				_path.pop_front()
			if _path.size() == 1 and pos.distance_to(_path[0]) < 6.0:
				_path.clear()
			else:
				to_goal = (_path[0] as Vector2) - pos
	facing = to_goal.normalized() if to_goal.length() > 0.001 else facing
	var pace := speed * (1.4 if boost and (full_goal - pos).length() > 120.0 else 1.0)
	var step := facing * minf(pace * delta, to_goal.length())
	var before := pos
	var next_x := pos + Vector2(step.x, 0)
	if _ok(next_x):
		pos = next_x
	var next_y := pos + Vector2(0, step.y)
	if _ok(next_y):
		pos = next_y
	_progress = pos.distance_to(before) / maxf(step.length(), 0.001)
	if use_paths:
		if _progress < 0.3:
			_blocked += delta
		else:
			_blocked = maxf(_blocked - delta, 0.0)
		if _blocked > PATH_BLOCKED and _path_wait <= 0.0 and not on_wall:
			_blocked = 0.0
			_path_wait = PATH_RETRY
			_path = _find_path(far_goal)
			_path_goal = far_goal
			if not _path.is_empty():
				_detour_time = 0.0
				return
	if pos.distance_to(before) < step.length() * 0.3 and _path.is_empty():
		# Blocked by a tree or a rock: step round it, keeping to one side.
		if _detour_time <= 0.0:
			_detour_side = 1.0 if (slot + int(Time.get_ticks_msec() / 2000)) % 2 == 0 else -1.0
		_detour_time = 0.6
	if _detour_time > 0.0:
		_detour_time -= delta
		var around := pos + facing.orthogonal() * _detour_side * pace * delta
		if _ok(around):
			pos = around
		else:
			_detour_side = -_detour_side
	# Stuck far behind (behind a wall, across water): catch up with the player,
	# landing on solid ground near your place in the formation.
	if mode == "follow" and to_goal.length() > 400.0 and not on_wall:
		var landing := goal
		if not world.is_walkable(landing):
			var rng := RandomNumberGenerator.new()
			rng.seed = slot * 7919 + 1
			landing = world.random_walkable_near(goal, 4.0, 60.0, rng)
		if landing != Vector2.INF and world.is_walkable(landing):
			pos = landing


# ---------- Phase 10D: guard duty ----------

## At its post or waypoint: looking about (a new look every few seconds, up to
## 65 degrees either side of the way its post faces); on patrol, on to the next
## waypoint after a while, or past one it can't reach. Fighting is as before:
## the target, the chase (only near the guard point) and the blow are the
## soldier's usual ones, and afterwards _post brings it back to its post.
func _guard_duty(delta: float) -> void:
	if _duty_rng.seed == 0:
		_duty_rng.seed = hash(soldier_name + "/guard") | 1
	if _settled:
		_watch_timer -= delta
		if _watch_timer <= 0.0 and _watch_base != Vector2.ZERO:
			_watch_timer = _duty_rng.randf_range(2.5, 5.5)
			_watch_dir = _watch_base.rotated(_duty_rng.randf_range(-1.13, 1.13))
	else:
		_watch_dir = Vector2.ZERO   # walking: eyes on the way
	if patrol_route.is_empty():
		return
	if _settled:
		_patrol_trying = 0.0
		if _patrol_wait <= 0.0:
			_patrol_wait = _duty_rng.randf_range(4.0, 8.0)   # arrived: a look round, then on
		else:
			_patrol_wait -= delta
			if _patrol_wait <= 0.0:
				patrol_i = (patrol_i + 1) % patrol_route.size()
				_settled = false
				_watch_dir = Vector2.ZERO
	else:
		_patrol_wait = 0.0
		_patrol_trying += delta
		if _patrol_trying > PATROL_GIVE_UP:
			# Can't get there (blocked, walled off): on to the next one.
			_patrol_trying = 0.0
			patrol_i = (patrol_i + 1) % patrol_route.size()


const PATROL_GIVE_UP := 12.0   # seconds trying to reach a waypoint before going on to the next


# ---------- Phase 10A: moving as a formation ----------

## Your place, moved toward the formation's middle line if it is on a tree,
## a rock or a wall (worked out again only when the place has moved).
func _walkable_post(p: Vector2, centre: Vector2) -> Vector2:
	if _raw_post != Vector2.INF and p.distance_to(_raw_post) < 3.0:
		return _adj_post + (p - _raw_post)
	_raw_post = p
	_adj_post = p
	place_checks += 1   # (Phase 10F: counted for the benchmarks)
	if use_wall_walk and mode == "guard" and world.is_wall_walk(world.cell_of(p)):
		return p   # (a post on a wall: there)
	if not world.is_walkable(p):
		for t in [0.66, 0.33, 0.0]:
			var q := centre.lerp(p, t)
			if world.is_walkable(q):
				_adj_post = q
				break
	return _adj_post


## Where slot `i` of `n` would be (for handing out places), without
## disturbing this soldier's own.
func slot_place(i: int, n: int, leader: Vector2, leader_facing: Vector2) -> Vector2:
	var keep := [slot, group_size, _raw_post, _adj_post, _ahead, _centre]
	slot = i
	group_size = n
	_raw_post = Vector2.INF
	var p := _post(leader, leader_facing)
	slot = keep[0]
	group_size = keep[1]
	_raw_post = keep[2]
	_adj_post = keep[3]
	_ahead = keep[4]
	_centre = keep[5]
	return p


## Into place: slowing as it arrives, standing once there (until the place
## moves well away: no shuffling), catching up smoothly when left behind,
## turning to face the formation's way, and, if stuck behind something, going
## to the formation's middle line (ground the group walked) first.
const SETTLE := 2.5     # close enough: stand
const UNSETTLE := 9.0   # moved this far off: walk again


func _march_to(goal: Vector2, delta: float, speed: float) -> void:
	slot_gap = pos.distance_to(goal)
	if _fall_in > 0.0:
		_fall_in -= delta
		if pos.distance_to(_fall_in_point) > 6.0:
			goal = _fall_in_point
		else:
			_fall_in = 0.0
	var gap := pos.distance_to(goal)
	if _settled and gap < UNSETTLE:
		_moving = false
		if _ahead.length() > 0.1:
			facing = facing.slerp(_ahead, minf(delta * 5.0, 1.0)).normalized()
		return
	_settled = false
	if gap < SETTLE:
		_settled = true
		_moving = false
		return
	# Slow in the last stretch; up to half again as fast when far behind.
	var pace := speed * clampf(gap / 26.0, 0.35, 1.0) * (1.0 + clampf((gap - 40.0) / 200.0, 0.0, 0.5))
	_move_toward(goal, delta, 0.0, pace, false)
	if _moving and _progress < 0.3:
		_stuck += delta
	else:
		_stuck = maxf(_stuck - delta * 2.0, 0.0)
	if not _path.is_empty():
		_stuck = 0.0   # (Phase 14B: on a way round: no side lanes)
		return
	if stuck_recovery and _stuck > 1.2 and _fall_in <= 0.0 and not on_wall:
		var lane := _side_lane(goal)
		if lane != Vector2.INF:
			_stuck = 0.0
			_fall_in = 1.5
			_fall_in_point = lane
			unsticks += 1
			return
	if _stuck > 1.2 and _fall_in <= 0.0 and _centre.distance_to(pos) > 8.0 and world.is_walkable(_centre) and not on_wall:
		_stuck = 0.0
		_fall_in = 1.5
		_fall_in_point = _centre


## Wall-walk: where to head for on the way to `goal`. On the ground with a
## goal on a wall: the ground beside the goal's wall (there, up onto it). On
## a wall with a goal on the ground: down beside you first. On the walls: along
## them (world.wall_route), or down and round if they don't join.
func _wall_leg(goal: Vector2) -> Vector2:
	var here := world.cell_of(pos)
	if on_wall and not world.is_wall_walk(here):
		on_wall = false   # (the wall's gone)
	elif not on_wall and world.is_wall_walk(here) and not world.is_walkable(pos):
		on_wall = true    # (put on one: a save, or a wall built round it)
	var goal_cell := world.cell_of(goal)
	var goal_up := mode == "guard" and world.is_wall_walk(goal_cell)   # (only guards go up)
	if goal_up and not on_wall:
		var foot := _wall_foot(goal_cell)
		if foot == Vector2.INF:
			return goal
		if pos.distance_to(foot) < 12.0:
			on_wall = true
			pos = world.wall_waypoint(goal_cell)
			_path.clear()
			wall_climbs += 1
			return goal
		return foot
	if on_wall and not goal_up:
		var down := _wall_down(goal)
		if down != Vector2.INF:
			on_wall = false
			pos = down
			_path.clear()
			wall_climbs += 1
		return goal
	if on_wall and goal_up and goal_cell != here:
		if _path.is_empty() or _path_goal.distance_to(goal) > 1.0:
			_path = world.wall_route(pos, goal)
			_path_goal = goal
			if _path.is_empty():
				# Not joined: down, and up again by the goal's wall.
				var down2 := _wall_down(goal)
				if down2 != Vector2.INF:
					on_wall = false
					pos = down2
					wall_climbs += 1
	return goal


static var wall_climbs := 0   # (counted for the tests)


## The open ground beside a wall's tile to climb it from: the side nearest you.
func _wall_foot(cell: Vector2i) -> Vector2:
	var best := Vector2.INF
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var p := world.cell_center(cell + d)
		if world.is_walkable(p) and (best == Vector2.INF or p.distance_to(pos) < best.distance_to(pos)):
			best = p
	return best


## Open ground beside you on a wall, toward `goal`.
func _wall_down(goal: Vector2) -> Vector2:
	var c := world.cell_of(pos)
	var best := Vector2.INF
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		var p := world.cell_center(c + d)
		if world.is_walkable(p) and (best == Vector2.INF or p.distance_to(goal) < best.distance_to(goal)):
			best = p
	return best


## Where a soldier may step: along the walls' tops when on one, else the ground.
func _ok(p: Vector2) -> bool:
	if on_wall:
		return world.is_wall_walk(world.cell_of(p))
	return world.is_walkable(p)


## Phase 14B: the way to `goal` as tile centres (A* over walkable tiles, eight
## ways, no squeezing diagonally between two obstacles, within PATH_RADIUS
## tiles of here), ending at `goal` itself (or the tile beside it nearest, if
## it's on something). Empty if there's none.
func _find_path(goal: Vector2) -> Array:
	var t0 := Time.get_ticks_usec()
	path_searches += 1
	var start := world.cell_of(pos)
	var end := world.cell_of(goal)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var heap := [[_h(start, end), start]]   # a binary heap of [f, tile]
	var g := {start: 0.0}
	var came := {}
	var done := {}
	var found := Vector2i(-99999, -99999)
	var nodes := 0
	while not heap.is_empty() and nodes < PATH_MAX_NODES:
		var c: Vector2i = _heap_pop(heap)[1]
		if done.has(c):
			continue
		done[c] = true
		nodes += 1
		if c == end or (maxi(absi(c.x - end.x), absi(c.y - end.y)) <= 1 and not world.is_walkable(world.cell_center(end))):
			found = c
			break
		for d in dirs:
			var n: Vector2i = c + d
			if done.has(n) or maxi(absi(n.x - start.x), absi(n.y - start.y)) > PATH_RADIUS:
				continue
			if not world.is_walkable(world.cell_center(n)):
				continue
			if d.x != 0 and d.y != 0 and not (world.is_walkable(world.cell_center(c + Vector2i(d.x, 0))) and world.is_walkable(world.cell_center(c + Vector2i(0, d.y)))):
				continue
			var ng: float = float(g[c]) + (1.414 if d.x != 0 and d.y != 0 else 1.0)
			if ng < float(g.get(n, INF)):
				g[n] = ng
				came[n] = c
				_heap_push(heap, [ng + _h(n, end), n])
	var out: Array = []
	if found.x != -99999:
		var at := found
		while at != start:
			out.push_front(world.cell_center(at))
			at = came[at]
		if found == end:
			out.append(goal)
	path_usec += Time.get_ticks_usec() - t0
	return out


static func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var up := (i - 1) / 2
		if float(heap[up][0]) <= float(item[0]):
			break
		heap[i] = heap[up]
		i = up
	heap[i] = item


static func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	var i := 0
	var n := heap.size()
	while true:
		var l := i * 2 + 1
		if l >= n:
			break
		var r := l + 1
		var m := r if r < n and float(heap[r][0]) < float(heap[l][0]) else l
		if float(heap[m][0]) >= float(last[0]):
			break
		heap[i] = heap[m]
		i = m
	heap[i] = last
	return top


static func _h(a: Vector2i, b: Vector2i) -> float:
	var dx := absi(a.x - b.x)
	var dy := absi(a.y - b.y)
	return float(maxi(dx, dy)) + 0.414 * float(mini(dx, dy))


## Phase 10F: a point beside you (16 or 32 px, nearer first, then the other
## side) you can walk to, with open ground a tile beyond it towards `goal`.
## A handful of tile checks, only when stuck. Vector2.INF: none.
func _side_lane(goal: Vector2) -> Vector2:
	var ahead := (goal - pos).normalized()
	if ahead.length() < 0.5:
		return Vector2.INF
	var side := ahead.orthogonal()
	for d in [16.0, 32.0]:
		for sgn in [_detour_side, -_detour_side]:
			var p: Vector2 = pos + side * sgn * d
			if world.is_walkable(p) and world.is_walkable(pos + side * sgn * d * 0.5) and world.is_walkable(p + ahead * 16.0):
				return p
	return Vector2.INF


# ---------- Looks ----------

func _build_helmet(metal: Color, transverse: bool) -> void:
	_helmet = _piece()
	var dome := Art.part(_helmet, Art.sphere(0.155, 6, 12), metal, Vector3(0, 0.1, -0.01))
	dome.scale = Vector3(1.0, 0.9, 1.08)
	Art.part(_helmet, Art.box(Vector3(0.34, 0.03, 0.04)), metal.darkened(0.15), Vector3(0, 0.02, -0.15))  # neck guard
	if transverse:
		# A centurion's crest runs side to side.
		Art.part(_helmet, Art.box(Vector3(0.42, 0.13, 0.05)), Color("c42f2a"), Vector3(0, 0.28, 0.0))
	else:
		Art.part(_helmet, Art.box(Vector3(0.045, 0.12, 0.3)), Color("a32626"), Vector3(0, 0.27, -0.02))


## A tall red shield with gold trim.
func _build_shield(color: Color) -> void:
	_shield = _piece()
	if use_new_shields and SHIELD_MODELS.has(kind):
		_shield.add_child(_kit_mesh(SHIELD_MODELS[kind]))
		return
	Art.part(_shield, Art.box(Vector3(0.52, 0.86, 0.05)), color, Vector3.ZERO)
	Art.part(_shield, Art.box(Vector3(0.56, 0.05, 0.06)), Color("c9a24a"), Vector3(0, 0.42, 0))
	Art.part(_shield, Art.box(Vector3(0.56, 0.05, 0.06)), Color("c9a24a"), Vector3(0, -0.42, 0))
	Art.part(_shield, Art.box(Vector3(0.04, 0.8, 0.06)), Color("c9a24a"), Vector3(0, 0, 0.005))
	Art.part(_shield, Art.sphere(0.075, 5, 8), Color("d8b45a"), Vector3(0, 0, 0.04), Vector3.ZERO, 0.4)


func _build_spear() -> void:
	_spear = _piece()
	if use_new_spears and SPEAR_MODELS.has(kind):
		_spear.add_child(_kit_mesh(SPEAR_MODELS[kind]))
		return
	var length := 2.2 if kind == "cavalry" else 1.6
	Art.part(_spear, Art.cylinder(0.022, 0.022, length, 5), Color("caa472"), Vector3(0, length * 0.19, 0))
	Art.part(_spear, Art.cylinder(0.0, 0.05, 0.2, 5), Color("c9ccd1"), Vector3(0, length * 0.69 + 0.1, 0))


## A modelled piece of kit: one mesh, its material on the mesh (so Art.bake,
## which merges procedural parts, leaves it as it is).
func _kit_mesh(path: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = load(path)
	return mi


## A leather cap, a bow and a quiver of arrows.
func _build_archer() -> void:
	_helmet = _piece()
	var cap := Art.part(_helmet, Art.sphere(0.15, 5, 10), Color("6b4a2b"), Vector3(0, 0.08, -0.01))
	cap.scale = Vector3(1.0, 0.75, 1.05)
	_bow = _piece()
	for i in 5:
		var a := (i - 2) * 0.32
		Art.part(_bow, Art.box(Vector3(0.03, 0.24, 0.03)), Color("6b4a2b"), Vector3(0, sin(a) * 0.55, (cos(a) - 1.0) * 0.18 + 0.06), Vector3(-a, 0, 0))
	Art.part(_bow, Art.box(Vector3(0.006, 1.05, 0.006)), Color("e8e0cc"), Vector3(0, 0, -0.1))  # string
	var quiver := Art.part(_model, Art.cylinder(0.07, 0.06, 0.55, 6), Color("5a3d22"), Vector3(0.12, 1.15, -0.18), Vector3(0.3, 0, 0.2))
	quiver.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in 3:
		Art.part(_model, Art.cylinder(0.008, 0.008, 0.25, 4), Color("e0dccf"), Vector3(0.1 + i * 0.03, 1.48, -0.25), Vector3(0.3, 0, 0.2))


## The horse a cavalryman rides (horse.gd).
func _build_horse() -> void:
	_horse = Node3D.new()
	_model.add_child(_horse)
	_horse_look = Horse.build_model(_horse, Horse.COATS[randi() % Horse.COATS.size()], true)
	_body.position = Vector3(0, 0.62, -0.05)


func _piece() -> Node3D:
	var n := Node3D.new()
	n.top_level = true
	add_child(n)
	_kit.append(n)
	return n


## Hides soldiers far from the player so a big army stays fast.
func set_shown(shown: bool) -> void:
	if shown == _shown:
		return
	_shown = shown
	_model.visible = shown
	for piece in _kit:
		(piece as Node3D).visible = shown and not dead
	_ring.visible = shown and selected
	_label.visible = shown and selected and show_name
	if _body.anim:
		_body.anim.active = shown


func _animate(delta: float) -> void:
	if not _shown:
		return
	position = world.to_3d(pos)
	if use_wall_walk:
		# On a wall: on its top (up and down eased, a climb, not a jump).
		var to_y := world.wall_walk_y(pos) if on_wall else NAN
		var want := position.y if is_nan(to_y) else to_y
		_wall_y = want if is_nan(_wall_y) else move_toward(_wall_y, want, delta * 4.0)
		position.y = _wall_y
	_model.rotation.y = lerp_angle(_model.rotation.y, atan2(facing.x, facing.y), minf(delta * 10.0, 1.0))
	_body.tick(delta)
	if kind == "cavalry":
		_body.play("idle")
		Horse.animate(_horse_look, delta, 1.0 if _moving else 0.0)
		_body.position = Vector3(0, maxf(Horse.saddle_height(_horse_look) - 0.84, 0.2), -0.05)
	elif _ss:
		_animate_spear_shield(delta)
	elif _combat and _engaged and not _moving:
		_body.play("spear_guard")
	else:
		_body.play("run" if _moving else "idle")
	_body.flash(_hurt > 0.0)
	var turn := Basis(Vector3.UP, _model.rotation.y)
	if _spear and _right_hand:
		if kind == "cavalry":
			# A lance held level, thrust forward when striking.
			_spear.global_transform = Transform3D(turn * Basis(Vector3.RIGHT, PI / 2 - 0.08), _right_hand.global_position + turn * Vector3(0, 0, 0.5 * _thrust))
		else:
			_spear.global_transform = Transform3D(turn * Basis(Vector3.RIGHT, PI / 2 - 0.3), _right_hand.global_position)
			if _hold > 0.0:
				# Phase 9B: in the spear and shield clips, the haft along the hand.
				_spear.global_transform = CombatAnims.blend(_spear.global_transform,
					Transform3D(CombatAnims.spear_basis(_right_hand.global_transform.basis), _right_hand.global_position), _hold)
	if _shield and _left_hand:
		# Held in front, slightly turned; a shield wall locks them square.
		var angle := 0.0 if formation == "shield wall" and mode != "guard" else 0.35
		var lift := NEW_SHIELD_LIFT if uses_new_model() else 0.0
		var held := Transform3D(turn * Basis(Vector3.UP, angle), _left_hand.global_position + turn * Vector3(0.05, 0.05 + lift, 0.14))
		if _hold > 0.0:
			# Phase 9B: facing the way the clip turns the forearm.
			held = CombatAnims.blend(held, CombatAnims.shield_hold(_left_hand.global_transform, CombatAnims.SHIELD_OFFSET), _hold)
		_shield.global_transform = held
	if _bow and _left_hand:
		_bow.global_transform = Transform3D(turn * Basis(Vector3.UP, PI / 2), _left_hand.global_position)
	if _helmet and _head:
		if uses_new_model():
			_helmet.global_transform = Transform3D(turn.scaled(Vector3.ONE * NEW_HELMET_SCALE), _head.global_position + Vector3(0, 0.06 + NEW_HELMET_LIFT, 0))
		else:
			_helmet.global_transform = Transform3D(turn, _head.global_position + Vector3(0, 0.06, 0))


## Phase 9B: on guard behind the shield when a fight is on and they stand (the
## shield raised first, a shield wall square on), lowered when it is over; the
## spear and shield follow the hands as the clips move them.
const _SS_UP := ["Combat_ss_guard", "Combat_ss_wall", "Combat_ss_thrust", "Combat_ss_thrust_high", "Combat_ss_block", "Combat_ss_raise"]


func _animate_spear_shield(delta: float) -> void:
	var current: String = _body._current
	if _engaged and not _moving:
		if _body._oneshot <= 0.0:
			if current in _SS_UP:
				_body.play("ss_wall" if formation == "shield wall" and mode != "guard" else "ss_guard")
			else:
				_body.play_once("ss_raise")
	elif not _moving and current in _SS_UP and _body._oneshot <= 0.0:
		_body.play_once("ss_lower")
	else:
		_body.play("run" if _moving else "idle")
	current = _body._current
	var at: float = _body.anim.current_animation_position if CombatAnims.hold_moves(current) else 0.0
	var want := CombatAnims.hold_weight(current, at)
	_hold = move_toward(_hold, want, delta * 6.0)
