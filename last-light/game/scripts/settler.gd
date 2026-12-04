## A settler in your village. Settlers move into cottages when your chests
## hold food, wander between the fields and houses, tend the wheat, and pay
## taxes in gold each morning. When a wolf or raider comes near they run home
## and hide until it's gone.
extends Node3D

const World = preload("res://scripts/world.gd")
const Art = preload("res://scripts/art.gd")
const CharacterModel = preload("res://scripts/character_model.gd")
const SURVIVOR := preload("res://models/adventurer.glb")

const MAX_HP := 30.0
const SPEED := 38.0
const FLEE_SPEED := 85.0
const DANGER := 150.0  # an enemy this close sends them running home
const ROUTE_RADIUS := 14  # tiles around the cottage searched for a way home
const ROUTE_REFRESH := 1.5  # seconds before a fleeing settler looks for a new way home
const NAMES := ["Wenna", "Bran", "Elowen", "Tobin", "Maud", "Osric", "Hild", "Corin", "Ysolde", "Edric",
	"Morwen", "Aldo", "Briony", "Garth", "Isolde", "Rowan", "Tamsin", "Wat", "Agnes", "Piers"]
const SHIRTS := ["9a7b4f", "6e7f5a", "8a5a44", "5f6f86", "a88f5c", "7a6a8a"]

var world: World
var settler_name := ""
var pos := Vector2.ZERO
var home := Vector2.ZERO  # their cottage
var hp := MAX_HP
var look := 0  # which clothes
var dead := false
var hidden := false  # indoors, out of harm's way
var tending := false  # standing at a field this frame

var _model: Node3D
var _body: CharacterModel
var _hat: Node3D
var _head: Node3D
var _goal := Vector2.INF
var _goal_is_field := false
var _rest := 0.0
var _moving := false
var _hurt := 0.0
var _work_timer := 0.0
var _route: Array = []  # tile centres to run through to reach the cottage
var _route_age := 0.0
var _rng := RandomNumberGenerator.new()
var facing := Vector2.DOWN

# ---------- Phase 10C (GRAPHICS_PHASE_10C_VILLAGER_DAILY_ROUTINES.md) ----------
## Developers: ?villagerRoutines=0 (or --villagerRoutines=0) is the settlers'
## wandering as before (set by main.gd before any settler is made).
static var use_routines := true
## The parts of the day, as fractions of the game clock's day (the clock
## starts at dawn: night falls at 0.58-0.68 and lasts until 0.92-1.0).
## A farmer's day: up at dawn, in the fields from early morning until dusk
## (the hoeing is the wheat's: a day holds as much of it as the wandering
## gave), together at dusk, home through the night.
const MORNING_END := 0.06
const DAY_END := 0.58
const EVENING_END := 0.66
const NIGHT_END := 0.95
var period := ""                 # this settler's part of the day: "morning", "day", "evening", "night"
var _shift := 0.0                # its own few minutes earlier or later (not all at once)
var _gather_angle := 0.0         # its place in the evening gathering
var _fails := 0                  # destinations it couldn't reach, lately
var _home_route: Array = []      # tile centres home (the flight's route search, reused)


func _ready() -> void:
	_rng.seed = hash(settler_name) + look
	# Phase 10C: each settler keeps the same habits every day (from its name).
	var h := absi(hash(settler_name + "/routine"))
	_shift = (float(h % 1000) / 1000.0 - 0.5) * 0.05   # its own +-2.5 % of the day (24 s of 16 min) earlier or later
	_gather_angle = float((h / 1000) % 360) * TAU / 360.0
	_model = Node3D.new()
	add_child(_model)
	_body = CharacterModel.new()
	_model.add_child(_body)
	var shirt := Color(SHIRTS[look % SHIRTS.size()])
	_body.build(SURVIVOR, 1.58, false, {
		"idle": ["Man_Idle", "Idle"], "walk": ["Man_Walk", "Walk", "Man_Run", "Run"], "run": ["Man_Run", "Run"],
		"work": ["Man_SwordSlash", "Sword_Slash"], "death": ["Man_Death", "Death"],
	}, {"Shirt": {"color": shirt}, "Green": {"color": shirt}, "LightGreen": {"color": shirt.lightened(0.15)},
		"Pants": {"color": Color("4a3a2a")}, "Brown": {"color": Color("4a3a2a")}})
	_head = _body.bone_follower("Head")
	if look % 2 == 0:
		# A wide straw hat.
		_hat = Node3D.new()
		_hat.top_level = true
		add_child(_hat)
		Art.part(_hat, Art.cylinder(0.26, 0.26, 0.03, 10), Color("d9c27a"), Vector3(0, 0.1, 0))
		Art.part(_hat, Art.cylinder(0.1, 0.13, 0.12, 8), Color("cdb46c"), Vector3(0, 0.17, 0))
		Art.bake(_hat, Art.parts_of(_hat), "straw-hat")  # brim and crown as one mesh
	position = world.to_3d(pos)


## danger: the nearest enemy (Vector2.INF if none). spots: places worth
## walking to (fields first, then houses and chests). fields: field positions.
## Phase 10C: `day_t` (0-1, the game clock's time of day) and `places`
## (fields, stores, houses and the evening's gathering place) for the routine;
## day_t < 0 (or ?villagerRoutines=0) is the wandering as before.
func tick(delta: float, danger: Vector2, spots: Array, fields: Array, day_t := -1.0, places := {}) -> void:
	tending = false
	if dead:
		_body.tick(delta)
		return
	_hurt = maxf(_hurt - delta, 0.0)
	hp = minf(hp + delta * 0.5, MAX_HP)
	var threatened := danger != Vector2.INF and danger.distance_to(pos) < DANGER
	if threatened:
		# Run home and bar the door, going round anything in the way.
		_goal = Vector2.INF
		if at_home():
			_route.clear()
			_set_hidden(true)
		else:
			_route_age += delta
			# (Phase 10F: a search that found no way is not run again every frame:
			# it waits for the refresh, as a found route does. Meanwhile it runs
			# straight for home, as it did when the search came back empty.)
			if (_route.is_empty() and not (cheap_updates and _route_failed)) or _route_age > ROUTE_REFRESH:
				_route = _route_home()
				_route_age = 0.0
				_route_failed = _route.is_empty()
			var target: Vector2 = _route[0] if not _route.is_empty() else home
			_walk(target, delta, FLEE_SPEED)
			if not _route.is_empty() and pos.distance_to(target) < 3.0:
				_route.pop_front()
		_animate(delta, "run")
		return
	_route.clear()
	# (Phase 10C: at night, with the routine, a settler stays indoors.)
	if hidden and not (use_routines and day_t >= 0.0 and period_at(day_t) == "night"):
		_set_hidden(false)
		_rest = _rng.randf_range(1.0, 3.0)
		if use_routines and day_t >= 0.0:
			_step_outside()
	if use_routines and day_t >= 0.0:
		_routine(delta, day_t, places, fields)
		return
	if _goal == Vector2.INF:
		_rest -= delta
		if _rest <= 0.0 and not spots.is_empty():
			var spot: Vector2 = spots[_rng.randi() % spots.size()]
			_goal_is_field = spot in fields
			_goal = spot + Vector2.from_angle(_rng.randf() * TAU) * (_rng.randf_range(2.0, 6.0) if _goal_is_field else _rng.randf_range(14.0, 26.0))
	var action := "idle"
	if _goal != Vector2.INF:
		if pos.distance_to(_goal) < 4.0:
			_goal = Vector2.INF
			_rest = _rng.randf_range(5.0, 12.0) if _goal_is_field else _rng.randf_range(3.0, 7.0)
		elif not _walk(_goal, delta, SPEED):
			_goal = Vector2.INF  # can't get there
			_rest = 1.0
		else:
			action = "walk"
	if _goal == Vector2.INF and _goal_is_field and _rest > 0.0:
		tending = true  # hoeing the wheat
		action = "work"
	_animate(delta, action)


## True when the settler is at the cottage: on a tile touching it.
func at_home() -> bool:
	var c := world.cell_of(pos)
	var h := world.cell_of(home)
	return pos.distance_to(home) < 14.0 or (c != h and maxi(absi(c.x - h.x), absi(c.y - h.y)) <= 1)


## Phase 10F: route searches made (both kinds) and their time, for the benchmarks.
static var nav_searches := 0
static var nav_usec := 0
## Phase 10F: a flight search that found no way waits for the refresh before
## it is tried again. ?aiOptimization=0 turns this off (main.gd sets it).
static var cheap_updates := true
var _route_failed := false


## The way home as tile centres, ending on a tile beside the cottage, found by
## searching outwards over walkable tiles (no cutting corners round obstacles).
## Empty if there's no way within ROUTE_RADIUS tiles.
func _route_home() -> Array:
	var t0 := Time.get_ticks_usec()
	var r := _route_home_search()
	nav_searches += 1
	nav_usec += Time.get_ticks_usec() - t0
	return r


func _route_home_search() -> Array:
	var start := world.cell_of(pos)
	var h := world.cell_of(home)
	var came := {start: start}
	var queue: Array = [start]
	var head := 0
	var found := Vector2i(-99999, -99999)
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		if c != h and maxi(absi(c.x - h.x), absi(c.y - h.y)) <= 1:
			found = c
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
				Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			var n: Vector2i = c + d
			if came.has(n) or maxi(absi(n.x - h.x), absi(n.y - h.y)) > ROUTE_RADIUS:
				continue
			if not world.is_walkable(world.cell_center(n)):
				continue
			if d.x != 0 and d.y != 0 and not (world.is_walkable(world.cell_center(c + Vector2i(d.x, 0)))
					and world.is_walkable(world.cell_center(c + Vector2i(0, d.y)))):
				continue  # don't squeeze diagonally between two obstacles
			came[n] = c
			queue.append(n)
	if found.x == -99999:
		return []
	var path: Array = []
	var at := found
	while at != start:
		path.push_front(world.cell_center(at))
		at = came[at]
	return path


func _walk(goal: Vector2, delta: float, speed: float) -> bool:
	var to_goal := goal - pos
	if to_goal.length() < 1.0:
		return true
	facing = to_goal.normalized()
	var before := pos
	var step := facing * minf(speed * delta, to_goal.length())
	if world.is_walkable(pos + Vector2(step.x, 0)):
		pos += Vector2(step.x, 0)
	if world.is_walkable(pos + Vector2(0, step.y)):
		pos += Vector2(0, step.y)
	_moving = pos.distance_to(before) > step.length() * 0.2
	return _moving


func _set_hidden(on: bool) -> void:
	hidden = on
	visible = not on
	if on:
		pos = home


func hurt(amount: float) -> bool:
	if dead or hidden:
		return false
	hp -= amount
	_hurt = 0.2
	if hp <= 0.0:
		dead = true
		if _hat:
			_hat.visible = false
		_body.flash(false)
		_body.play_once("death")
		return true
	return false


func _animate(delta: float, action: String) -> void:
	position = world.to_3d(pos)
	_model.rotation.y = lerp_angle(_model.rotation.y, atan2(facing.x, facing.y), minf(delta * 8.0, 1.0))
	_body.tick(delta)
	_work_timer -= delta
	if action == "work":
		if _work_timer <= 0.0:
			_work_timer = 2.2
			_body.play_once("work", 0.7)
	else:
		_body.play(action, 0.75 if action == "walk" else 1.0)
	_body.flash(_hurt > 0.0)
	if _hat and _head:
		_hat.global_transform = Transform3D(Basis(Vector3.UP, _model.rotation.y), _head.global_position + Vector3(0, 0.04, 0))


# ---------- Phase 10C: the day's routine ----------

## Which part of the day it is for this settler (its own shift applied).
func period_at(day_t: float) -> String:
	var t := fposmod(day_t + _shift, 1.0)
	if t >= NIGHT_END or t < MORNING_END:
		return "morning"
	if t < DAY_END:
		return "day"
	if t < EVENING_END:
		return "evening"
	return "night"


## The routine: the same things settlers already do (walk to the village's
## places, stand about, hoe the wheat, go home), at the right times of day.
##   morning  at dawn, out of the house: to the stores (chests, smokehouse)
##            or a neighbour's door, then out to the fields
##   day      in the fields, hoeing in long stints, with a walk to the
##            stores or a house now and then
##   evening  together at the village's gathering place (its campfire, or the
##            middle cottage), standing in a loose ring, talking
##   night    home and indoors (the same "indoors" as hiding from danger:
##            out of sight and out of reach) until its morning
func _routine(delta: float, day_t: float, places: Dictionary, fields: Array) -> void:
	var now := period_at(day_t)
	if hidden:
		period = now   # indoors for the night: nothing to do until morning
		return
	if now != period:
		# A new part of the day: finish the step it's on, then the new routine.
		period = now
		_home_route.clear()
		if _goal != Vector2.INF and not _goal_is_field:
			_goal = Vector2.INF
			_rest = _rng.randf_range(0.5, 2.5)   # (each a moment apart)
	if _goal == Vector2.INF:
		_rest -= delta
		if _rest <= 0.0:
			_choose(places, fields)
	# Night: home, and in through the door (the same "indoors" as hiding from danger).
	if period == "night" and at_home():
		_goal = Vector2.INF
		_home_route.clear()
		_set_hidden(true)
		return
	var action := "idle"
	if _goal != Vector2.INF:
		var target := _goal
		if not _home_route.is_empty():
			target = _home_route[0]
		if pos.distance_to(_goal) < 4.0:
			_arrive()
		elif not _walk(target, delta, SPEED):
			# Blocked (a wall, a cottage): it finds the way round with the same
			# tile search it uses to run home, once; if there's none (or that
			# way is blocked too), it gives that place up and stands a while.
			if _home_route.is_empty():
				_home_route = _route_near(_goal)
				if _home_route.is_empty():
					_give_up()
			else:
				_home_route.clear()
				_give_up()
		else:
			action = "walk"
			_fails = maxi(_fails - 1, 0) if pos.distance_to(_goal) < 8.0 else _fails
			if not _home_route.is_empty() and pos.distance_to(target) < 3.0:
				_home_route.pop_front()
	if _goal == Vector2.INF and _goal_is_field and _rest > 0.0:
		tending = true  # hoeing the wheat
		action = "work"
	_animate(delta, action)
	# Standing about: turn to face the gathering (evening) or the house (night).
	if _goal == Vector2.INF and not tending and _rest > 0.0:
		var face := Vector2.INF
		if period == "evening" and places.get("gather", Vector2.INF) != Vector2.INF:
			face = places["gather"]
		elif period == "night":
			face = home
		if face != Vector2.INF and face.distance_to(pos) > 2.0:
			facing = facing.slerp((face - pos).normalized(), minf(delta * 3.0, 1.0)).normalized()


## Out of the door: onto the open tile beside the cottage nearest its own
## side (the cottage's own tile can't be walked on: from there every step is
## blocked). Before 10C a settler came out onto the cottage's tile itself.
func _step_outside() -> void:
	var h := world.cell_of(home)
	var best := Vector2.INF
	var best_d := INF
	var want := home + Vector2.from_angle(_gather_angle) * 16.0
	for r in [1, 2]:
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := world.cell_center(h + Vector2i(dx, dy))
				if world.is_walkable(c) and c.distance_to(want) < best_d:
					best_d = c.distance_to(want)
					best = c
		if best != Vector2.INF:
			break
	if best != Vector2.INF:
		pos = best


## Where to go next, for this part of the day.
func _choose(places: Dictionary, fields: Array) -> void:
	var stores: Array = places.get("store", [])
	var houses: Array = places.get("house", [])
	var field_list: Array = places.get("field", [])
	var gather: Vector2 = places.get("gather", Vector2.INF)
	_goal_is_field = false
	var r := _rng.randf()
	var spot := Vector2.INF
	match period:
		"morning":
			if r < 0.25 and not stores.is_empty():
				spot = stores[_rng.randi() % stores.size()]
			elif r < 0.35 and not houses.is_empty():
				spot = houses[_rng.randi() % houses.size()]
			elif not field_list.is_empty():
				spot = field_list[_rng.randi() % field_list.size()]
				_goal_is_field = true
		"day":
			var to_field: float = places.get("field_share", 0.7)
			if r < to_field and not field_list.is_empty():
				spot = field_list[_rng.randi() % field_list.size()]
				_goal_is_field = true
			elif r < to_field + (1.0 - to_field) * 0.5 and not stores.is_empty():
				spot = stores[_rng.randi() % stores.size()]
			elif not houses.is_empty():
				spot = houses[_rng.randi() % houses.size()]
		"evening":
			if gather != Vector2.INF and r < 0.85:
				# Its own place in a loose ring round the gathering place.
				_goal = gather + Vector2.from_angle(_gather_angle + _rng.randf_range(-0.25, 0.25)) * _rng.randf_range(20.0, 30.0)
				_rest = _rng.randf_range(8.0, 16.0)
				return
			if not houses.is_empty():
				spot = houses[_rng.randi() % houses.size()]
		"night":
			# Home to its cottage (the way round anything in between found as
			# for any place); it goes in at the door (see _routine).
			_goal = home
			_rest = 0.0
			return
	if spot == Vector2.INF:
		_rest = _rng.randf_range(2.0, 4.0)   # nowhere to go for now: stand a while
		return
	# Beside the place (on a field: on it), as the wandering did; a working
	# day's stint in a field is a long one.
	_goal = spot + Vector2.from_angle(_rng.randf() * TAU) * (_rng.randf_range(2.0, 6.0) if _goal_is_field else _rng.randf_range(14.0, 26.0))
	if _goal_is_field:
		_rest = _rng.randf_range(12.0, 24.0)
	else:
		_rest = _rng.randf_range(3.0, 7.0)


## The way to `target` as tile centres (the same search as _route_home, within
## ROUTE_RADIUS tiles of here), ending on the target's tile or one beside it.
## Empty if there's no way.
func _route_near(target: Vector2) -> Array:
	var t0 := Time.get_ticks_usec()
	var r := _route_near_search(target)
	nav_searches += 1
	nav_usec += Time.get_ticks_usec() - t0
	return r


func _route_near_search(target: Vector2) -> Array:
	var start := world.cell_of(pos)
	var t := world.cell_of(target)
	var came := {start: start}
	var queue: Array = [start]
	var head := 0
	var found := Vector2i(-99999, -99999)
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		if maxi(absi(c.x - t.x), absi(c.y - t.y)) <= 1:
			found = c
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
				Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			var n: Vector2i = c + d
			if came.has(n) or maxi(absi(n.x - start.x), absi(n.y - start.y)) > ROUTE_RADIUS:
				continue
			if not world.is_walkable(world.cell_center(n)):
				continue
			if d.x != 0 and d.y != 0 and not (world.is_walkable(world.cell_center(c + Vector2i(d.x, 0)))
					and world.is_walkable(world.cell_center(c + Vector2i(0, d.y)))):
				continue
			came[n] = c
			queue.append(n)
	if found.x == -99999:
		return []
	var path: Array = [target] if world.is_walkable(target) else []
	var at := found
	while at != start:
		path.push_front(world.cell_center(at))
		at = came[at]
	return path


func _arrive() -> void:
	_goal = Vector2.INF
	_home_route.clear()
	_fails = 0
	if _rest <= 0.0:
		_rest = _rng.randf_range(3.0, 7.0)


## Couldn't get there: stand a moment, longer each time (no rushing at the
## same blocked place over and over); a field it couldn't reach isn't hoed.
func _give_up() -> void:
	_goal = Vector2.INF
	_goal_is_field = false
	_fails += 1
	_rest = minf(1.0 + _fails * 1.5, 8.0)
