## Wolves hunt at night, keep away from firelight and slink off at dawn.
extends Node3D

const World = preload("res://scripts/world.gd")

const SPEED := 70.0
const BITE_DAMAGE := 12.0  # a grey wolf's bite
## Wolves get tougher as the days go by, so better weapons and armour matter.
const KINDS := {
	"grey": {"name": "grey wolf", "hp": 3, "bite": 12.0, "speed": 70.0, "size": 1.5, "fur": Color("8a8580"), "belly": Color("c9c2b8"), "meat": 2, "hide": 1},
	"timber": {"name": "timber wolf", "hp": 10, "bite": 18.0, "speed": 78.0, "size": 1.8, "fur": Color("5e4a36"), "belly": Color("9c8466"), "meat": 3, "hide": 2},
	"dire": {"name": "dire wolf", "hp": 26, "bite": 30.0, "speed": 84.0, "size": 2.3, "fur": Color("2a2624"), "belly": Color("4a4440"), "meat": 5, "hide": 3},
}

var world: World
var kind := "grey"
var pos := Vector2.ZERO
var hp := 3
var bite := BITE_DAMAGE
var speed := SPEED
var bite_cooldown := 0.0
var hurt_flash := 0.0
var knock := Vector2.ZERO
var facing := Vector2.RIGHT
## The tile of a wall or building this wolf bumped into this frame, if any.
var blocked_cell := Vector2i(-1, -1)

const CharacterModel = preload("res://scripts/character_model.gd")
const WOLF_MODEL := preload("res://models/wolf.glb")

var dead := false
var _model: Node3D
var _body: CharacterModel

# ---------- Phase 10B (GRAPHICS_PHASE_10B_IMPROVED_ENEMY_AI.md) ----------
## Developers: ?enemyAI=0 (or --enemyAI=0) is the wolves' and raiders' AI as
## before (set by main.gd before any enemy is made).
static var use_ai := true

# MP5 (shared_combat.gd): in a multiplayer session every enemy has the room's id;
# blows from soldiers and defences go to the room (net_hurt) and come back as
# its result (net_apply). A guest's copy (net_proxy) has no AI: it goes where
# the host's says, and is struck only through the room.
var net_id := -1
var net_proxy := false
static var net_hurt: Callable = Callable()
static var net_source := 0      # who is striking (set by the striker): 0 a soldier, 1 an archer, 2 a trap, 3 boiling oil
static var net_striker: Node = null   # MP5+: the soldier striking (its id goes to the room)
var _net_bypass := false
var _net_routed := false
## Who this enemy is after (you, a soldier or a settler), chosen by main.gd
## every few tenths of a second rather than every frame, and kept unless
## another is clearly closer.
var ai_target: Node = null
var ai_think := 0.0          # seconds to the next decision (staggered between enemies)
## Where to go this frame: a place of its own round its target (so a pack
## surrounds rather than piles onto one point), or INF (straight at it).
var ai_goal := Vector2.INF
## Targets it couldn't get at (instance id -> seconds before it tries again).
var ai_unreachable := {}
## Where its last blow came from, and how long ago (it turns on whoever hits it).
var ai_hit_from := Vector2.INF
var ai_hit_age := 99.0
var _ai_closest := INF       # nearest it has got to its target lately
var _ai_no_gain := 0.0       # seconds without getting any nearer
var _ai_blocked := 0.0       # seconds pushing at something without moving
var _ai_detour := 0.0        # seconds left stepping round an obstacle
var _ai_side := 1.0
var _ai_still := false       # at its place round the target: standing, not running on the spot
var ai_hunting := true       # after its target (not fleeing fire or day, not going back to camp)
var ai_ring_angle := INF     # its bearing in the ring round its target (worked out a few times a second)


## Which kind of wolf comes out on a given night: grey wolves at first, then
## timber wolves from day 4 and dire wolves from day 9 (more often in winter).
static func pick_kind(day: int, winter: bool, roll: float) -> String:
	var dire := clampf((day - 8) * 0.06, 0.0, 0.35) + (0.1 if winter and day >= 9 else 0.0)
	var timber := clampf((day - 3) * 0.1, 0.0, 0.5)
	if roll < dire:
		return "dire"
	if roll < dire + timber:
		return "timber"
	return "grey"


## Glowing eyes for all; timber and dire wolves get darker coats.
func _colours(stats: Dictionary) -> Dictionary:
	var out := {"Eyes_Black": {"color": Color(1.0, 0.2, 0.1) if kind == "dire" else Color(1.0, 0.8, 0.2), "emission": 4.0}}
	if kind != "grey":
		out["Main"] = {"color": stats["fur"]}
		out["Main_Light"] = {"color": stats["belly"]}
	return out


static func info(k: String) -> Dictionary:
	return KINDS.get(k, KINDS["grey"])


func is_raider() -> bool:
	return false


func display_name() -> String:
	return str(info(kind)["name"])


## What you get for bringing it down.
func loot() -> Dictionary:
	return {"raw_meat": int(info(kind)["meat"]), "hide": int(info(kind)["hide"])}


func _ready() -> void:
	var stats := info(kind)
	hp = int(stats["hp"])
	bite = float(stats["bite"])
	speed = float(stats["speed"])
	_model = Node3D.new()
	add_child(_model)
	_body = CharacterModel.new()
	_model.add_child(_body)
	_body.build(WOLF_MODEL, float(stats["size"]), true, {
		"idle": ["Idle"],
		"walk": ["Walk"],
		"run": ["Gallop"],
		"attack": ["Attack"],
		"death": ["Death"],
	}, _colours(stats))
	position = world.to_3d(pos)


## Moves the wolf. Returns true when it bites the player this frame.
func tick(delta: float, target: Vector2, fires: Array, night: bool) -> bool:
	if dead or net_proxy:
		_body.tick(delta)
		return false
	bite_cooldown = maxf(bite_cooldown - delta, 0.0)
	hurt_flash = maxf(hurt_flash - delta, 0.0)

	var dir := target - pos
	if use_ai and ai_goal != Vector2.INF:
		dir = ai_goal - pos   # (10B: to its own place round the target)
	var scared := not night
	if not night:
		dir = pos - target
	for fire in fires:
		if fire.is_lit() and pos.distance_to(fire.pos) < fire.radius:
			dir = pos - fire.pos
			scared = true
			break

	ai_hunting = not scared
	if dir.length() > 1.0:
		facing = dir.normalized()
	var velocity := facing * speed + knock
	if use_ai:
		velocity = _ai_velocity(delta, target, scared) + knock
	knock = knock.move_toward(Vector2.ZERO, 500.0 * delta)
	var before := pos
	_slide(velocity * delta)
	if use_ai:
		_ai_after_move(delta, before, velocity, target)
	_animate(delta)

	if not scared and bite_cooldown <= 0.0 and pos.distance_to(target) < 13.0:
		bite_cooldown = 1.3
		_body.play_once("attack", 1.5)
		return true
	return false


func hurt(damage: int, from: Vector2) -> void:
	_net_routed = false
	if net_id >= 0 and not _net_bypass and net_hurt.is_valid():
		_net_routed = true
		net_hurt.call(self, damage, from)   # MP5: the room decides; its result comes back as net_apply
		return
	ai_hit_from = from
	ai_hit_age = 0.0
	hp -= damage
	hurt_flash = 0.15
	knock = (pos - from).normalized() * 260.0 / (1.0 + float(info(kind)["size"]) - 1.5)  # big wolves barely budge


func _slide(step: Vector2) -> void:
	blocked_cell = Vector2i(-1, -1)
	var next_x := pos + Vector2(step.x, 0)
	if world.is_walkable(next_x, true):
		pos = next_x
	elif world.structures.has(world.cell_of(next_x)):
		blocked_cell = world.cell_of(next_x)
	var next_y := pos + Vector2(0, step.y)
	if world.is_walkable(next_y, true):
		pos = next_y
	elif world.structures.has(world.cell_of(next_y)):
		blocked_cell = world.cell_of(next_y)


func _animate(delta: float) -> void:
	position = world.to_3d(pos)
	_model.rotation.y = lerp_angle(_model.rotation.y, atan2(facing.x, facing.y), minf(delta * 10.0, 1.0))
	_body.tick(delta)
	_body.play("idle" if use_ai and _ai_still else "run")
	_body.flash(hurt_flash > 0.0)


## MP5: the room's result of a blow: the health it says, with the blow's
## flinch and knock-back as if struck here.
func net_apply(new_hp: int, from: Vector2) -> void:
	if dead:
		return
	_net_bypass = true
	hurt(maxi(hp - new_hp, 0), from)
	_net_bypass = false
	hp = new_hp


## MP5, a guest's copy: what the host's is doing (0 standing, 1 moving, 2 biting).
func net_state(s: int) -> void:
	_ai_still = s == 0
	if s == 2 and _body != null:
		_body.play_once("attack", 1.5)


func net_follow(delta: float) -> void:
	if dead:
		_body.tick(delta)
		return
	hurt_flash = maxf(hurt_flash - delta, 0.0)
	knock = Vector2.ZERO
	_animate(delta)


## Plays the death animation; the caller removes the wolf afterwards.
func die() -> float:
	dead = true
	_body.flash(false)
	return _body.play_once("death")


# ---------- Phase 10B: moving ----------

## How it moves this frame: to its place round the target (standing once
## there, facing the target), stepping round whatever it is stuck on.
## Running from fire or daylight is as before.
func _ai_velocity(delta: float, target: Vector2, scared: bool) -> Vector2:
	_ai_still = false
	if not scared and ai_goal != Vector2.INF and pos.distance_to(ai_goal) < 2.0:
		_ai_still = true
		if target.distance_to(pos) > 1.0:
			facing = (target - pos).normalized()
		return Vector2.ZERO
	var heading := facing
	_ai_detour = maxf(_ai_detour - delta, 0.0)
	if _ai_detour > 0.0:
		heading = (facing + facing.orthogonal() * _ai_side * 1.6).normalized()
	return heading * speed


## After moving: notices being stuck (pushing without moving) and steps round
## it, to the side with open ground; and notices getting no nearer its target
## for a while (behind water, a wall) so main.gd can choose another.
func _ai_after_move(delta: float, before: Vector2, velocity: Vector2, target: Vector2) -> void:
	var wanted := velocity.length() * delta
	if wanted > 0.01 and pos.distance_to(before) < wanted * 0.3 and knock.length() <= 10.0:
		_ai_blocked += delta   # (pushing at something; being knocked back by a blow doesn't count)
	else:
		_ai_blocked = maxf(_ai_blocked - delta, 0.0)
	if _ai_blocked > 0.35 and _ai_detour <= 0.0:
		_ai_blocked = 0.0
		_ai_detour = 0.7
		var left := pos + facing.orthogonal() * 14.0
		var right := pos - facing.orthogonal() * 14.0
		var left_ok := world.is_walkable(left, true)
		var right_ok := world.is_walkable(right, true)
		_ai_side = (1.0 if left_ok else -1.0) if left_ok != right_ok else (1.0 if randf() < 0.5 else -1.0)
	_ai_track(delta, target)


## Its timers, and whether it is getting any nearer its target.
func _ai_track(delta: float, target: Vector2) -> void:
	ai_hit_age += delta
	if not ai_unreachable.is_empty():
		_ai_tick_unreachable(delta)
	var d := pos.distance_to(target)
	if d < _ai_closest - 6.0 or bite_cooldown > 0.0 or knock.length() > 20.0:
		# (Nearer; or it has just struck, or is being knocked back: in the fight,
		# not out of reach.)
		_ai_closest = minf(d, _ai_closest) if bite_cooldown <= 0.0 and knock.length() <= 20.0 else d
		_ai_no_gain = 0.0
	else:
		_ai_no_gain += delta


func _ai_tick_unreachable(delta: float) -> void:
	for id in ai_unreachable.keys():
		ai_unreachable[id] = float(ai_unreachable[id]) - delta
		if float(ai_unreachable[id]) <= 0.0:
			ai_unreachable.erase(id)


## Starts afresh on a new target.
func ai_set_target(t: Node) -> void:
	if t == ai_target:
		return
	ai_target = t
	_ai_closest = INF
	_ai_no_gain = 0.0


## Whether it has been getting nowhere near its target for `seconds` (and isn't close).
func ai_getting_nowhere(seconds: float, target: Vector2) -> bool:
	# (beyond its own striking reach: a wolf's 13 px, a raider's 18)
	return _ai_no_gain > seconds and pos.distance_to(target) > (18.0 if is_raider() else 13.0) + 2.0
