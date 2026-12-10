## Something the player built: a wall, gate, torch post, chest, tent or barracks.
## Each structure fills one tile. Its data (type, hp, stored items) is saved.
extends Node3D

const World = preload("res://scripts/world.gd")
const Art = preload("res://scripts/art.gd")
const StaticBatcher = preload("res://scripts/static_batcher.gd")
const Effects = preload("res://scripts/effects.gd")
const Catalog = preload("res://scripts/building_catalog.gd")
const Plans = preload("res://scripts/enterable_plans.gd")
const Models = preload("res://scripts/enterable_models.gd")
const Upgrades = preload("res://scripts/upgrades.gd")

## Everything that can be built, in build-menu order.
## blocks: "all" (nobody passes), "wolves" (only wolves are stopped) or "none".
const TYPES := {
	"wood_wall": {"name": "Wooden wall", "cost": {"wood": 4}, "hp": 100, "blocks": "all",
		"about": "Keeps wolves out."},
	"stone_wall": {"name": "Stone wall", "cost": {"stone": 3, "wood": 1}, "hp": 250, "blocks": "all",
		"about": "Much tougher than wood."},
	"gate": {"name": "Gate", "cost": {"wood": 6}, "hp": 120, "blocks": "wolves",
		"about": "You and your soldiers can pass. Wolves can't."},
	"torch_post": {"name": "Torch post", "cost": {"wood": 2, "stone": 1}, "hp": 60, "blocks": "all",
		"about": "Burns forever. Wolves keep away from its light."},
	"chest": {"name": "Storage chest", "cost": {"wood": 8}, "hp": 80, "blocks": "all",
		"about": "Store items safely."},
	"tent": {"name": "Tent", "cost": {"wood": 10, "berries": 3}, "hp": 80, "blocks": "all",
		"about": "You wake here after dying, and can sleep through the night."},
	"barracks": {"name": "Barracks", "cost": {"wood": 20, "stone": 10}, "hp": 300, "blocks": "all",
		"about": "Recruit soldiers here (10 per barracks)."},
	"workbench": {"name": "Workbench", "cost": {"wood": 8, "stone": 4}, "hp": 120, "blocks": "all",
		"about": "Make an axe, a pickaxe, healing salve and hide armour."},
	"forge": {"name": "Forge", "cost": {"stone": 12, "wood": 6}, "hp": 200, "blocks": "all",
		"about": "Smelt iron and steel; forge spears, swords, armour and a lantern."},
	"smokehouse": {"name": "Smokehouse", "cost": {"wood": 10, "stone": 4}, "hp": 150, "blocks": "all",
		"about": "Smokes all your raw meat at once. Smoked meat is the best food."},
	"dock": {"name": "Dock", "cost": {"wood": 12, "stone": 2}, "hp": 150, "blocks": "none",
		"about": "Build at the water's edge. Builds and launches a raft or a galley."},
	"vault": {"name": "Treasure vault", "cost": {"wood": 16, "iron": 6, "gold": 2}, "hp": 400, "blocks": "all",
		"about": "Store gold. With 50 gold inside, start a purge: waves of raiders come for it."},
	# Defences: they fight back.
	"archer_tower": {"name": "Archer tower", "cost": {"wood": 20, "stone": 8}, "hp": 350, "blocks": "all",
		"about": "Shoots wolves and raiders that come within range."},
	"spike_trap": {"name": "Spike trap", "cost": {"wood": 6, "iron": 1}, "hp": 100, "blocks": "none",
		"about": "Wounds wolves and raiders that step on it. Safe for you and your people."},
	"oil_gate": {"name": "Boiling-oil gate", "cost": {"wood": 10, "stone": 4, "iron": 4}, "hp": 260, "blocks": "wolves",
		"about": "A gate that scalds enemies at it or trying to break it."},
	# The village.
	"field": {"name": "Farm field", "cost": {"wood": 4, "berries": 2}, "hp": 60, "blocks": "none",
		"about": "Grows wheat in half a day (not in winter). E to harvest when golden."},
	"house": {"name": "Cottage", "cost": {"wood": 24, "stone": 6}, "hp": 250, "blocks": "all",
		"about": "Two settlers can live here, if your chests hold food. They pay taxes in gold."},
	# Phase 12D: unlockable (scripts/unlocks.gd).
	"beacon": {"name": "Beacon", "cost": {"stone": 10, "wood": 6, "iron": 2}, "hp": 220, "blocks": "all",
		"about": "A great fire on a stone base. Burns forever; wolves keep away from it twice as far as from a torch post."},
}
## Build menu pages (Tab in build mode turns the page).
const PAGES := [["wood_wall", "stone_wall", "gate", "torch_post", "chest", "tent", "barracks",
	"workbench", "forge", "smokehouse", "dock", "vault"],
	["archer_tower", "spike_trap", "oil_gate", "field", "house", "beacon"]]
const ORDER := ["wood_wall", "stone_wall", "gate", "torch_post", "chest", "tent", "barracks",
	"workbench", "forge", "smokehouse", "dock", "vault", "archer_tower", "spike_trap", "oil_gate", "field", "house", "beacon"]
## Defences
const TOWER_RANGE := 160.0  # game pixels
const TOWER_DAMAGE := 2
const TOWER_COOLDOWN := 1.1
const TRAP_DAMAGE := 5
const TRAP_COOLDOWN := 0.9
const OIL_RANGE := 28.0
const OIL_DAMAGE := 4
const OIL_COOLDOWN := 1.4
## Fields
const GROW_TIME := 480.0  # seconds from sowing to harvest (half a day)
const FIELD_YIELD := 10  # wheat per harvest
## What each crafting station makes. "gives" is an item, or a tool you keep.
const RECIPES := {
	"workbench": [
		{"id": "axe", "name": "Axe", "cost": {"wood": 4, "stone": 3}, "about": "20 wood for every hit on a tree, while it's in your hand."},
		{"id": "pickaxe", "name": "Pickaxe", "cost": {"wood": 4, "stone": 4},
			"about": "20 stone, iron ore or gold for every hit. Needed to mine ore."},
		{"id": "salve", "name": "Healing salve", "cost": {"berries": 6}, "about": "Press Q to heal 30 health."},
		{"id": "pitch_torch", "name": "Pitch torch", "cost": {"wood": 2, "hide": 1}, "about": "Lit at once; burns twice as long as a torch (360 s)."},   # Phase 12D: unlockable
	],
	"forge": [
		{"id": "iron", "name": "Smelt iron", "cost": {"ore": 2, "wood": 1}, "about": "Turns 2 iron ore into 1 iron."},
		{"id": "steel", "name": "Make steel", "cost": {"iron": 2, "wood": 2}, "about": "Folds 2 iron with charcoal into 1 steel."},
		{"id": "lantern", "name": "Lantern", "cost": {"iron": 2, "wood": 1}, "about": "A light that never runs out."},
	],
	"smokehouse": [
		{"id": "smoke", "name": "Smoke all raw meat", "cost": {}, "about": "Smoked meat fills 45 hunger."},
		{"id": "bread", "name": "Bread", "cost": {"wheat": 2}, "about": "Bake a loaf from 2 wheat. Fills 30 hunger."},
		{"id": "stew", "name": "Hearty stew", "cost": {"raw_meat": 2, "wheat": 2, "berries": 2}, "about": "Fills 55 hunger, warms 15, +5 sanity."},   # Phase 12D: unlockable
	],
}
const TORCH_RADIUS := 80.0
const BEACON_RADIUS := 160.0   # Phase 12D: twice a torch post's
## Walls and gates turn to line up with the walls next to them.
const LINES_UP := ["wood_wall", "stone_wall", "gate", "oil_gate"]  # game pixels: wolves won't come closer to a lit torch post
## Building prototype (phase 4B, GRAPHICS_BUILDING_PROTOTYPE.md): these types
## are drawn with models from Kay Lousberg's KayKit Medieval Hexagon Pack
## (models/buildings, CC0) instead of their primitive parts. Every one is one
## mesh with one surface (the cottage adds one for its glowing windows), and
## all share one material and one small palette texture. Same tile, hit points, preview, damage lean and collision as before.
const BUILDING_MODELS := {"house": "cottage", "stone_wall": "stone_wall", "archer_tower": "archer_tower"}
## Off with ?buildings=0 (set before any building is made), to compare.
static var use_models := true
## The village buildings (GRAPHICS_VILLAGE_BUILDINGS.md): cottages, the
## workbench, the smokehouse and the barracks from Quaternius' Medieval Village
## and Fantasy Props MegaKits (CC0; tools/build_village_models.gd). One mesh
## and one material each (plus a cottage's window glow); a cottage is one of
## two designs, chosen by its tile. They take the place of the KayKit cottage
## and the old primitives. Off with ?village=0, to compare.
const VILLAGE_MODELS := {"house": ["cottage_plaster", "cottage_stone"], "workbench": ["workbench"],
	"smokehouse": ["smokehouse"], "barracks": ["barracks"]}
## Where the smokehouse's chimney smokes (its model's chimney top).
const VILLAGE_SMOKE := Vector3(0.28, 2.0, -0.17)
static var use_village := true
static var _model_meshes: Dictionary = {}  # model name -> Mesh, shared by every building of a kind
static var _model_material: StandardMaterial3D

var world: World
var kind := ""
var cell := Vector2i.ZERO
var pos := Vector2.ZERO  # centre of the tile, in game pixels
var hp := 100.0
var items: Dictionary = {}  # for chests
var built_ms := -1  # Time.get_ticks_msec() when built this session; -1 if loaded from a save
var radius := 0.0  # light radius (torch posts only), so wolves treat it like a fire

var cooldown := 0.0  # defences: time until they strike again
## Phase 14A (GRAPHICS_PHASE_14A_ADVANCED_BUILDING_SYSTEM.md): quarter turns
## from the way its model faces, for buildings with a front (building_catalog.gd
## FREE_FACING; R in build mode). Walls and docks turn as they always did.
## Off with ?buildSystem=0 (use_facing: every building faces as before).
var facing := 0
static var use_facing := true
static var _ghost_mats: Array = []   # Phase 14A: the preview's two materials (valid, not), shared
var _rise := -1.0                    # Phase 14A: going up (0 to RISE_TIME), -1 when it stands
const RISE_TIME := 0.28
var growth := 0.0  # fields: 0 just sown, 1 ripe

var _flash := 0.0
var _parts: Array = []
var _crop_field: MultiMeshInstance3D  # fields: all the wheat stalks, one instance each
var _crop_spots: Array = []  # where each stalk stands (x, z)
var _stage := -1
var _model: MeshInstance3D  # the building model, when this type has one

## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): the buildings you can
## walk into (enterable_plans.gd: the cottage, barracks, workshop, smithy,
## smokehouse, treasury, tent and archer tower) stand on several tiles round
## the tile they're placed on, at the survivor's scale, with a door, a floor,
## furniture. Their roofs and upper walls fade when you're inside or behind
## them. One that can't spread over its tiles (an old save's building with
## something next to it) stays as it was: one tile, its old model ("compact").
## Off with ?enterable=0 (every building as before), to compare.
static var use_enterable := true

## Phase 14C (GRAPHICS_PHASE_14C_SETTLEMENT_UPGRADES.md): its level (1 as
## built, up to 3), and the work on its next one: the level being built (0:
## none) and the seconds of work left. While the work goes on, scaffolding
## stands round it (outside its walls, clear of its door) and it works as
## before; done, it stands at the new level (upgrades.gd).
var level := 1
var build_to := 0
var build_left := 0.0
var _trim: MeshInstance3D       # small buildings: the level's additions to the model

## Phase 14D (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): walls and gates
## drawn to meet their neighbours (enterable_models.gd defence(): a straight,
## a corner, a T, a crossing, an end, by which of the four sides have a wall
## or gate), with walkways and battlements by level; gates' leaves open as
## your people come near and close behind them (main.gd). Only the look: the
## tile, its collision and who may pass are as before. Off with ?defences=0.
static var use_defences := true
## Phase 14E (GRAPHICS_PHASE_14E_PRODUCTION_BUILDINGS.md): the production
## buildings' equipment (enterable_models.gd _production), the smithy's embers
## and firelight, a burst of work when you make something there (work_pulse),
## and the treasury's gold as much as it holds (set_hoard). ?production=0: as before.
static var use_production := true
var _hoard_tier := -1
var _forge_light: OmniLight3D
var _flare := 0.0                 # the smithy's fire flaring after a blow
var pulses := 0                   # (counted for the tests)
static var _burst_mats := {}
const DEFENCE_KINDS := ["wood_wall", "stone_wall", "gate", "oil_gate"]
const GATE_SWING := 1.35        # radians a leaf swings open
const GATE_SPEED := 2.2         # of the way a second
var _mask := -1                 # its joined sides when it was drawn (1 N, 2 E, 4 S, 8 W)
## Wall-walk (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): a palisade's
## fighting step's side (main.gd works it out: the inside of what it encloses).
var step_side := Vector2i(1, 1)
var _leaves: Array = []         # the gate's two hinges (Node3D)
var gate_open := 0.0            # 0 shut, 1 open
var _gate_to := 0.0
var _scaffold: Node3D
var enterable := false
var room: Dictionary = {}       # (world.gd rooms) kind, centre, facing, base
var _upper: MeshInstance3D      # the roof and upper walls (faded)
var _decor: MeshInstance3D      # the furniture
var _fade := 1.0                # the roof's opacity now (1 drawn, 0 gone)
var _fade_to := 1.0
var _fade_mat: ShaderMaterial
const FADE_SPEED := 3.5         # opacity per second
const DECOR_FAR := 34.0         # metres: furniture isn't drawn further away
static var _fade_shader: Shader


## Phase 14B: whether `kind` is a building you can walk into (when on).
static func can_enter(kind: String) -> bool:
	return use_enterable and Plans.has(kind)


## Phase 14B: the room a building of `kind` placed on `anchor` facing `facing`
## would be (its floor at the highest ground under its corners and middle).
static func room_for(w: World, kind: String, anchor: Vector2i, facing: int) -> Dictionary:
	var centre := Plans.centre(kind, anchor, facing)
	var s := Plans.size(kind, facing)
	var o := Vector2(Plans.origin(kind, anchor, facing))
	var base := -INF
	for p in [o + Vector2(0.3, 0.3), o + Vector2(s.x - 0.3, 0.3), o + Vector2(0.3, s.y - 0.3), o + Vector2(s) - Vector2(0.3, 0.3), centre]:
		base = maxf(base, w.height_at(p * World.TILE))
	return {"kind": kind, "centre": centre, "facing": facing, "base": base}


## Phase 14B: the ground's rise across a room's tiles (metres): too steep and it isn't built.
static func room_slope(w: World, kind: String, anchor: Vector2i, facing: int) -> float:
	var s := Plans.size(kind, facing)
	var o := Vector2(Plans.origin(kind, anchor, facing))
	var lo := INF
	var hi := -INF
	for z in s.y + 1:
		for x in s.x + 1:
			var h := w.height_at((o + Vector2(x, z).clamp(Vector2(0.2, 0.2), Vector2(s) - Vector2(0.2, 0.2))) * World.TILE)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return hi - lo


## Phase 14B: makes this a building you walk into, standing on `r` (room_for).
func make_room(r: Dictionary) -> void:
	enterable = true
	room = r
	var c: Vector2 = r["centre"]
	pos = c * World.TILE


## Phase 14B: the tiles it covers (its own tile, unless it's a room).
func cells() -> Array:
	return Plans.cells(kind, cell, facing) if enterable else [cell]


## Phase 14B: where you stand just outside its door (game pixels); its own
## middle for the others.
func door_pos() -> Vector2:
	if not enterable:
		return pos
	return Plans.to_world(Plans.door_point(kind), room["centre"], facing) * World.TILE


## Phase 14B: how far `p` is from it (game pixels): from its walls for a room
## (0 inside), from its middle for the others, as always.
func reach_distance(p: Vector2) -> float:
	if not enterable:
		return p.distance_to(pos)
	return Plans.distance(kind, Plans.to_local(p / World.TILE, room["centre"], facing)) * World.TILE


## Phase 14B: whether `p` (game pixels) is inside it, under its roof.
func has_inside(p: Vector2) -> bool:
	return enterable and Plans.inside(kind, Plans.to_local(p / World.TILE, room["centre"], facing))


static func info(type_name: String) -> Dictionary:
	return TYPES.get(type_name, {})


static func max_hp(type_name: String) -> float:
	return float(info(type_name).get("hp", 100))


func setup(p_world: World, p_kind: String, p_cell: Vector2i) -> void:
	world = p_world
	kind = p_kind
	cell = p_cell
	pos = world.cell_center(cell)
	hp = max_hp(kind)
	if kind == "torch_post":
		radius = TORCH_RADIUS
	elif kind == "beacon":
		radius = BEACON_RADIUS


func _ready() -> void:
	position = world.to_3d(pos)
	rotation.y = 0.0
	if enterable:
		var c: Vector2 = room["centre"]
		position = Vector3(c.x, float(room["base"]), c.y)
		_build_room()
		rotation.y = facing * PI / 2.0   # (its plan turns with it, whatever ?buildSystem says)
		_parts = [_model, _upper, _decor] + get_children().filter(func(n): return n is MeshInstance3D and not n in [_model, _upper, _decor])
		_show_scaffold(build_to > 0)
		return
	_build_model()
	if use_facing and facing != 0 and Catalog.can_turn(kind):
		rotation.y = facing * PI / 2.0   # (before the batches adopt it)
	# One mesh and one shared material for the whole building, rather than a
	# mesh and a material per part: a draw call instead of up to twenty.
	var crops: Array = [_crop_field] if _crop_field else []
	_parts = Art.bake(self, _parts, "structure:" + kind) + crops  # every building of a kind is built alike
	if _model:
		_parts.append(_model)  # already one mesh and one shared material: nothing to bake
	for h in _leaves:
		_parts.append(h.get_child(0))   # Phase 14D: a gate's leaves (a preview's material too)
	if level > 1:
		_make_trim()   # Phase 14C (before the batches adopt it)
	_show_scaffold(build_to > 0)


func is_lit() -> bool:
	return kind == "torch_post" or kind == "beacon"


## Which way the open water lies from this tile (for docks).
func water_direction() -> Vector2:
	for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
		if not world.is_land(cell + d):
			return Vector2(d)
	return Vector2.DOWN


func is_ripe() -> bool:
	return kind == "field" and growth >= 1.0


## Fields: how far the wheat has grown (0 to 1).
func set_growth(g: float) -> void:
	growth = clampf(g, 0.0, 1.0)
	var stage := int(growth * 20.0)
	if stage == _stage:
		return  # the wheat only looks different every 5%
	_stage = stage
	var ripe := growth >= 1.0
	if _crop_field == null:
		return
	var height := 0.15 + growth * 0.85
	var colour := Color("d9b44a") if ripe else Color("6f9a3a").lerp(Color("a8a648"), growth)
	var mm := _crop_field.multimesh
	for i in _crop_spots.size():
		var spot: Vector2 = _crop_spots[i]
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(1, height, 1)), Vector3(spot.x, 0.12 + 0.3 * height, spot.y)))
		mm.set_instance_color(i, colour)


## Towers: an arrow that flies from the top of the tower to `at`.
func shoot(at: Vector3) -> void:
	var arrow := Node3D.new()
	arrow.top_level = true
	add_child(arrow)
	Art.part(arrow, Art.cylinder(0.012, 0.012, 0.7, 4), Color("caa472"), Vector3.ZERO, Vector3(PI / 2, 0, 0))
	Art.part(arrow, Art.cylinder(0.0, 0.03, 0.08, 4), Color("8a8f95"), Vector3(0, 0, 0.38), Vector3(PI / 2, 0, 0))
	var from := global_position + Vector3(0, 4.4 if _model else 3.0, 0)  # from the top-floor windows of the tower model
	if enterable:
		from = global_position + Vector3(0, float(Plans.plan(kind)["lookout"][0]) + 1.2, 0)   # Phase 14B: from the lookout
	arrow.global_position = from
	if from.distance_to(at) > 0.1:
		arrow.look_at(at, Vector3.UP, true)
	var tween := arrow.create_tween()
	tween.tween_property(arrow, "global_position", at, clampf(from.distance_to(at) / 30.0, 0.08, 0.45))
	tween.tween_callback(arrow.queue_free)


## Oil gates: a puff of steam when it pours.
func pour() -> void:
	_flash = 0.15


## Phase 14C: its health at full, at its level.
func full_hp() -> float:
	return max_hp(kind) * Upgrades.hp_factor(level)


## Phase 14C: what level its looks and effects are at (the work on the next
## shows only as scaffolding until it's done).
func set_level(lv: int) -> void:
	var was := level
	level = clampi(lv, 1, Upgrades.MAX_LEVEL)
	if kind == "torch_post":
		radius = TORCH_RADIUS * float(Upgrades.REACH[level])
	elif kind == "beacon":
		radius = BEACON_RADIUS * float(Upgrades.REACH[level])
	if was != level and hp > 0.0:
		hp = minf(hp * Upgrades.hp_factor(level) / Upgrades.hp_factor(was), full_hp())   # (the same share of its health)
	if is_inside_tree():
		_apply_level_look()


## Phase 14C: the work on level `to` begins (`left` seconds of it), or ends (to 0).
func set_work(to: int, left: float) -> void:
	build_to = to
	build_left = maxf(left, 0.0)
	if is_inside_tree():
		_show_scaffold(build_to > 0)


func display_name() -> String:
	if level > 1 and Upgrades.level_name(kind, level) != "":
		return Upgrades.level_name(kind, level)
	return str(info(kind).get("name", kind))


func damage(amount: float) -> bool:
	hp -= amount
	_flash = 0.15
	_update_wear()
	return hp <= 0.0


func repair(amount: float) -> void:
	hp = minf(hp + amount, full_hp())
	_update_wear()


## Turns the model into a see-through preview, green or red. (Phase 14A:
## `shared` uses two materials made once, and set_ghost_valid() turns a preview
## green or red without building it again.)
func make_ghost(valid: bool, shared := false) -> void:
	var mat: StandardMaterial3D
	if shared:
		mat = _ghost_material(valid)
	else:
		mat = StandardMaterial3D.new()
		mat.albedo_color = Color(0.3, 1.0, 0.4, 0.45) if valid else Color(1.0, 0.25, 0.2, 0.45)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for mi in _parts:
		(mi as GeometryInstance3D).material_override = mat
		(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in get_children():
		var light := child as Light3D
		if light:
			light.visible = false
		if child.name == "Embers":
			(child as Node3D).visible = false   # phase 6D: no embers on a preview


static func _ghost_material(valid: bool) -> StandardMaterial3D:
	if _ghost_mats.is_empty():
		for c in [Color(0.3, 1.0, 0.4, 0.45), Color(1.0, 0.25, 0.2, 0.45)]:
			var m := StandardMaterial3D.new()
			m.albedo_color = c
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_ghost_mats.append(m)
	return _ghost_mats[0 if valid else 1]


## Phase 14A: a preview made with make_ghost(_, true), turned green or red.
func set_ghost_valid(valid: bool) -> void:
	var mat := _ghost_material(valid)
	for mi in _parts:
		if (mi as GeometryInstance3D).material_override != mat:
			(mi as GeometryInstance3D).material_override = mat


## Phase 14A: just built: it rises from the ground in a moment (its batches
## follow it), then stands as before.
func play_rise() -> void:
	_rise = 0.0
	scale = Vector3(1, 0.55, 1)
	StaticBatcher.touch(self)


func rising() -> bool:
	return _rise >= 0.0


## Turns a wall or gate so it runs north-south when its neighbours do.
func line_up(structures: Dictionary) -> void:
	if not kind in LINES_UP:
		return
	if use_defences and kind in DEFENCE_KINDS and _mask >= 0:
		# Phase 14D: drawn again when its neighbours change (the piece, not a turn).
		var m := _join_mask(structures)
		if m != _mask:
			_mask = m
			_rebuild_defence()
		return
	var east_west := _joins(structures, Vector2i(1, 0)) or _joins(structures, Vector2i(-1, 0))
	var north_south := _joins(structures, Vector2i(0, 1)) or _joins(structures, Vector2i(0, -1))
	rotation.y = PI / 2 if north_south and not east_west else 0.0
	StaticBatcher.touch(self)  # phase 5E.1: redraw its batches


func _joins(structures: Dictionary, offset: Vector2i) -> bool:
	return str(structures.get(cell + offset, "")) in LINES_UP


func _process(delta: float) -> void:
	if _forge_light != null:
		# Phase 14E: the firelight flickers, and flares after a blow on the anvil.
		_flare = maxf(_flare - delta * 1.5, 0.0)
		var tm := Time.get_ticks_msec() * 0.001
		_forge_light.light_energy = 0.8 + 0.12 * sin(tm * 7.3 + cell.x) + 0.08 * sin(tm * 13.1) + _flare * 1.2
	if _upper and _fade != _fade_to:
		_step_fade(delta)
	if not _leaves.is_empty() and absf(gate_open - _gate_to) > 0.001:
		gate_open = move_toward(gate_open, _gate_to, GATE_SPEED * delta)
		_place_leaves()
	if _rise >= 0.0:
		_rise += delta
		var u := clampf(_rise / RISE_TIME, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - u, 3.0)
		scale = Vector3(1, lerpf(0.55, 1.0, e) + 0.06 * sin(u * PI), 1)
		if u >= 1.0:
			_rise = -1.0
			scale = Vector3.ONE
		StaticBatcher.touch(self)
	if _flash > 0.0:
		_flash = maxf(_flash - delta, 0.0)
		scale = Vector3.ONE * (1.0 - _flash * 0.3)
		StaticBatcher.touch(self)


func _update_wear() -> void:
	if enterable:
		return   # (Phase 14B: a building you walk into stands straight: its floor is level)
	# Damaged structures lean a little, so you can see what needs repair.
	var wear := 1.0 - clampf(hp / full_hp(), 0.0, 1.0)
	rotation.z = wear * 0.12
	rotation.x = wear * 0.06
	StaticBatcher.touch(self)


func _add(mesh: Mesh, color: Color, offset: Vector3, rot: Vector3 = Vector3.ZERO,
		emission: float = 0.0, unshaded: bool = false) -> MeshInstance3D:
	var mi := Art.part(self, mesh, color, offset, rot, emission, unshaded)
	_parts.append(mi)
	return mi


## The shared mesh and material of a building model (loaded once).
static func _model_mesh(model: String) -> Mesh:
	if not _model_meshes.has(model):
		var scene := load("res://models/buildings/%s.glb" % model) as PackedScene
		var root := scene.instantiate()
		_model_meshes[model] = (root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		root.free()
	return _model_meshes[model]


## A village building's mesh (loaded once, shared by every building of that design).
static func _village_mesh(design: String) -> Mesh:
	if not _model_meshes.has("village:" + design):
		_model_meshes["village:" + design] = load("res://models/village/%s.res" % design)
	return _model_meshes["village:" + design]


static func _building_material() -> StandardMaterial3D:
	if _model_material == null:
		_model_material = StandardMaterial3D.new()
		_model_material.albedo_texture = load("res://models/buildings/hexagons_medieval.png")
		_model_material.roughness = 0.9  # like every other building
	return _model_material


## A model surface's material: the shared building material, or for window
## panes (the cottage's "WindowGlow" surface) the same shared glowing material
## the old cottage's window used, for the same soft glow at night.
static func _surface_material(mesh: Mesh, surface: int) -> Material:
	var source := mesh.surface_get_material(surface)
	if source and source.resource_name == "WindowGlow":
		return Art.shared_material(Color(1.0, 0.85, 0.5), 0.8)
	return _building_material()



## A smoking chimney at `at` (the smokehouse's).
func _add_smoke(at: Vector3) -> void:
	var smoke := CPUParticles3D.new()
	smoke.name = "Smoke"
	var puff := Art.sphere(0.12, 3, 6)
	var smoke_mat := Art.material(Color(0.6, 0.6, 0.6, 0.35))
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff.material = smoke_mat
	smoke.mesh = puff
	smoke.amount = 8
	smoke.lifetime = 3.0
	smoke.direction = Vector3.UP
	smoke.spread = 15.0
	smoke.gravity = Vector3(0.15, 0.25, 0)
	smoke.initial_velocity_min = 0.3
	smoke.initial_velocity_max = 0.5
	smoke.scale_amount_min = 0.8
	smoke.scale_amount_max = 2.0
	smoke.position = at
	add_child(smoke)


func _build_model() -> void:
	if use_defences and kind in DEFENCE_KINDS:
		_mask = _join_mask(world.structures)
		_build_defence()
		return
	if use_village and VILLAGE_MODELS.has(kind):
		var designs: Array = VILLAGE_MODELS[kind]
		var design: String = designs[posmod(cell.x * 7 + cell.y * 13, designs.size())]
		_model = MeshInstance3D.new()
		_model.name = "Model"
		_model.mesh = _village_mesh(design)
		if _model.mesh.get_surface_count() > 1:
			_model.set_surface_override_material(1, _surface_material(_model.mesh, 1))  # the window glow
		add_child(_model)
		if kind == "smokehouse":
			_add_smoke(VILLAGE_SMOKE)
		_update_wear()
		return
	if use_models and BUILDING_MODELS.has(kind):
		_model = MeshInstance3D.new()
		_model.name = "Model"
		_model.mesh = _model_mesh(BUILDING_MODELS[kind])
		for i in _model.mesh.get_surface_count():
			_model.set_surface_override_material(i, _surface_material(_model.mesh, i))
		add_child(_model)
		_update_wear()
		return
	match kind:
		"wood_wall":
			# A palisade of sharpened logs.
			for i in 4:
				var x := -0.375 + i * 0.25
				_add(Art.cylinder(0.12, 0.13, 1.6, 6), Color("6b4a2b").darkened(i * 0.04), Vector3(x, 0.8, 0))
				_add(Art.cylinder(0.0, 0.12, 0.3, 6), Color("7a5634"), Vector3(x, 1.75, 0))
			_add(Art.box(Vector3(1.0, 0.12, 0.1)), Color("4d3420"), Vector3(0, 1.0, 0.13))
		"stone_wall":
			_add(Art.box(Vector3(1.0, 1.4, 0.8)), Color("8a8577"), Vector3(0, 0.7, 0))
			for row in 3:
				_add(Art.box(Vector3(1.02, 0.04, 0.82)), Color("5d5a52"), Vector3(0, 0.35 + row * 0.4, 0))
			_add(Art.box(Vector3(0.3, 0.25, 0.8)), Color("8a8577"), Vector3(-0.35, 1.52, 0))
			_add(Art.box(Vector3(0.3, 0.25, 0.8)), Color("8a8577"), Vector3(0.35, 1.52, 0))
		"gate", "oil_gate":
			_add(Art.cylinder(0.12, 0.13, 2.1, 6), Color("5a3d22"), Vector3(-0.45, 1.05, 0))
			_add(Art.cylinder(0.12, 0.13, 2.1, 6), Color("5a3d22"), Vector3(0.45, 1.05, 0))
			_add(Art.box(Vector3(1.05, 0.14, 0.14)), Color("4d3420"), Vector3(0, 2.0, 0))
			for i in 3:
				_add(Art.box(Vector3(0.24, 1.2, 0.06)), Color("8f6239"), Vector3(-0.26 + i * 0.26, 0.75, 0))
			_add(Art.box(Vector3(0.8, 0.08, 0.08)), Color("4d3420"), Vector3(0, 0.95, 0.05), Vector3(0, 0, 0.6))
			if kind == "oil_gate":
				# Stone towers either side and a cauldron of boiling oil over the gate.
				for x in [-0.45, 0.45]:
					_add(Art.box(Vector3(0.3, 2.4, 0.4)), Color("7d786d"), Vector3(x, 1.2, 0))
				_add(Art.box(Vector3(1.2, 0.2, 0.5)), Color("6a665e"), Vector3(0, 2.4, 0))
				_add(Art.cylinder(0.2, 0.15, 0.3, 8), Color("2e2e30"), Vector3(0, 2.65, 0))
				_add(Art.cylinder(0.17, 0.17, 0.02, 8), Color(1.0, 0.55, 0.15), Vector3(0, 2.8, 0), Vector3.ZERO, 2.5, true)
				var glow := Art.omni(Color(1.0, 0.55, 0.2), 2.5, 0.8)
				glow.position = Vector3(0, 3.0, 0)
				add_child(glow)
		"beacon":
			# Phase 12D: a stone base, an iron brazier, a great fire.
			_add(Art.cylinder(0.55, 0.65, 0.5, 8), Color("7d786d"), Vector3(0, 0.25, 0))
			_add(Art.cylinder(0.3, 0.42, 1.6, 8), Color("8a857a"), Vector3(0, 1.3, 0))
			_add(Art.cylinder(0.5, 0.3, 0.35, 8), Color("3a3a3c"), Vector3(0, 2.25, 0))
			for i in 4:
				var a := i * PI / 2.0 + PI / 4.0
				_add(Art.box(Vector3(0.06, 0.5, 0.06)), Color("2e2e30"), Vector3(cos(a) * 0.42, 2.55, sin(a) * 0.42))
			_add(Art.sphere(0.36, 4, 8), Color(1.0, 0.55, 0.15), Vector3(0, 2.6, 0), Vector3.ZERO, 4.0, true)
			_add(Art.sphere(0.2, 3, 6), Color(1.0, 0.85, 0.4), Vector3(0, 2.85, 0), Vector3.ZERO, 5.0, true)
			var blight := Art.omni(Color(1.0, 0.68, 0.38), BEACON_RADIUS / World.TILE * 1.2, 2.6)
			blight.position = Vector3(0, 3.0, 0)
			add_child(blight)
			var bembers := Effects.make_embers("campfire")
			if bembers:
				bembers.position = Vector3(0, 2.7, 0)
				add_child(bembers)
		"torch_post":
			_add(Art.cylinder(0.06, 0.08, 1.8, 6), Color("5a3d22"), Vector3(0, 0.9, 0))
			_add(Art.cylinder(0.14, 0.1, 0.2, 6), Color("4a4846"), Vector3(0, 1.85, 0))
			_add(Art.sphere(0.14, 3, 6), Color(1.0, 0.6, 0.2), Vector3(0, 2.0, 0), Vector3.ZERO, 4.0, true)
			var light := Art.omni(Color(1.0, 0.7, 0.4), TORCH_RADIUS / World.TILE * 1.4, 2.0)
			light.position = Vector3(0, 2.1, 0)
			add_child(light)
			var embers := Effects.make_embers("torch_post")  # phase 6D
			if embers:
				embers.position = Vector3(0, 2.08, 0)
				add_child(embers)
		"chest":
			_add(Art.box(Vector3(0.8, 0.5, 0.55)), Color("7a5230"), Vector3(0, 0.25, 0))
			_add(Art.box(Vector3(0.84, 0.14, 0.59)), Color("8f6239"), Vector3(0, 0.56, 0))
			_add(Art.box(Vector3(0.84, 0.06, 0.06)), Color("3d2a18"), Vector3(0, 0.3, 0.28))
			_add(Art.box(Vector3(0.1, 0.12, 0.04)), Color("d4b25a"), Vector3(0, 0.46, 0.3), Vector3.ZERO, 1.5)
		"tent":
			_add(Art.cylinder(0.0, 0.85, 1.5, 4), Color("c9b48a"), Vector3(0, 0.75, 0), Vector3(0, PI / 4, 0))
			_add(Art.box(Vector3(0.36, 0.7, 0.02)), Color("3d2f22"), Vector3(0, 0.35, 0.47))
			_add(Art.cylinder(0.03, 0.03, 0.3, 4), Color("5a3d22"), Vector3(0, 1.6, 0))
		"workbench":
			_add(Art.box(Vector3(1.0, 0.1, 0.6)), Color("8f6239"), Vector3(0, 0.8, 0))
			for corner in [Vector3(-0.42, 0.38, -0.22), Vector3(0.42, 0.38, -0.22), Vector3(-0.42, 0.38, 0.22), Vector3(0.42, 0.38, 0.22)]:
				_add(Art.box(Vector3(0.08, 0.76, 0.08)), Color("5a3d22"), corner)
			_add(Art.box(Vector3(0.4, 0.04, 0.12)), Color("b9bcc2"), Vector3(-0.15, 0.87, 0.05), Vector3(0, 0.4, 0))
			_add(Art.cylinder(0.025, 0.025, 0.32, 5), Color("6b4a2b"), Vector3(0.25, 0.87, -0.05), Vector3(0, 0, PI / 2))
			_add(Art.box(Vector3(0.12, 0.07, 0.07)), Color("4a4846"), Vector3(0.4, 0.87, -0.05))
		"forge":
			_add(Art.box(Vector3(1.0, 0.8, 0.9)), Color("6f6b63"), Vector3(0, 0.4, 0))
			_add(Art.box(Vector3(0.6, 0.12, 0.5)), Color(1.0, 0.45, 0.1), Vector3(0, 0.82, 0), Vector3.ZERO, 3.0, true)
			_add(Art.cylinder(0.18, 0.22, 1.3, 8), Color("5d5a52"), Vector3(0.3, 1.45, -0.25))
			_add(Art.box(Vector3(0.36, 0.22, 0.18)), Color("2e2e30"), Vector3(-0.2, 0.92, 0.48))
			var coals := Art.omni(Color(1.0, 0.5, 0.2), 3.5, 1.2)
			coals.position = Vector3(0, 1.1, 0)
			add_child(coals)
		"smokehouse":
			_add(Art.box(Vector3(0.95, 1.0, 0.95)), Color("6b4a2b"), Vector3(0, 0.5, 0))
			_add(Art.cylinder(0.0, 0.8, 0.6, 4), Color("4d3420"), Vector3(0, 1.3, 0), Vector3(0, PI / 4, 0))
			_add(Art.cylinder(0.1, 0.12, 0.5, 6), Color("5d5a52"), Vector3(0.25, 1.65, 0.2))
			_add(Art.box(Vector3(0.36, 0.5, 0.03)), Color("2b1d12"), Vector3(0, 0.3, 0.49))
			_add_smoke(Vector3(0.25, 1.95, 0.2))
		"dock":
			# Planks on posts, reaching out over the water.
			var out := water_direction()
			rotation.y = atan2(out.x, out.y)
			for i in 6:
				_add(Art.box(Vector3(1.1, 0.07, 0.36)), Color("8f6239").darkened((i % 2) * 0.08), Vector3(0, 0.22, -0.3 + i * 0.37))
			for x in [-0.5, 0.5]:
				for z in [-0.3, 0.7, 1.6]:
					_add(Art.cylinder(0.07, 0.08, 1.6, 6), Color("5a3d22"), Vector3(x, -0.5, z))
			_add(Art.cylinder(0.09, 0.09, 0.5, 6), Color("4d3420"), Vector3(0.45, 0.45, 1.7))  # mooring post
		"vault":
			# A heavy iron-bound chest on a stone plinth, gold spilling from the lid.
			_add(Art.box(Vector3(1.0, 0.18, 0.8)), Color("77736b"), Vector3(0, 0.09, 0))
			_add(Art.box(Vector3(0.86, 0.5, 0.62)), Color("5a3d22"), Vector3(0, 0.43, 0))
			_add(Art.box(Vector3(0.9, 0.16, 0.66)), Color("6b4a2b"), Vector3(0, 0.74, 0))
			for x in [-0.32, 0.0, 0.32]:
				_add(Art.box(Vector3(0.07, 0.68, 0.66)), Color("4a4846"), Vector3(x, 0.5, 0))
			_add(Art.box(Vector3(0.14, 0.14, 0.04)), Color("d8b45a"), Vector3(0, 0.5, 0.33), Vector3.ZERO, 1.2)
			for k in 5:
				_add(Art.cylinder(0.07, 0.07, 0.02, 8), Color("e8c25a"), Vector3(-0.2 + k * 0.1, 0.83 + (k % 2) * 0.02, 0.05 * (k % 3)), Vector3.ZERO, 0.8)
		"archer_tower":
			# A timber tower with a railed platform, a roof and an archer on watch.
			for x in [-0.36, 0.36]:
				for z in [-0.36, 0.36]:
					_add(Art.cylinder(0.07, 0.09, 2.6, 6), Color("5a3d22"), Vector3(x, 1.3, z))
			_add(Art.box(Vector3(0.8, 0.06, 0.06)), Color("4d3420"), Vector3(0, 1.0, 0.36), Vector3(0, 0, 0.9))
			_add(Art.box(Vector3(0.8, 0.06, 0.06)), Color("4d3420"), Vector3(0, 1.0, -0.36), Vector3(0, 0, -0.9))
			_add(Art.box(Vector3(1.05, 0.1, 1.05)), Color("8f6239"), Vector3(0, 2.4, 0))
			for side in [Vector3(0, 2.7, 0.5), Vector3(0, 2.7, -0.5)]:
				_add(Art.box(Vector3(1.05, 0.5, 0.05)), Color("6b4a2b"), side)
			for side in [Vector3(0.5, 2.7, 0), Vector3(-0.5, 2.7, 0)]:
				_add(Art.box(Vector3(0.05, 0.5, 1.05)), Color("6b4a2b"), side)
			_add(Art.cylinder(0.0, 0.78, 0.6, 4), Color("8b2e2e"), Vector3(0, 3.65, 0), Vector3(0, PI / 4, 0))
			for x in [-0.45, 0.45]:
				_add(Art.cylinder(0.03, 0.03, 0.9, 4), Color("5a3d22"), Vector3(x, 3.0, 0.45))
			_add(Art.box(Vector3(0.22, 0.42, 0.16)), Color("4f5d2f"), Vector3(0.1, 2.85, 0.1))  # the archer
			_add(Art.sphere(0.1, 4, 8), Color("d9a77f"), Vector3(0.1, 3.15, 0.1))
			_add(Art.cylinder(0.11, 0.11, 0.05, 8), Color("7d8186"), Vector3(0.1, 3.24, 0.1))
		"spike_trap":
			# A board of sharpened iron spikes, low enough to step on.
			_add(Art.box(Vector3(0.9, 0.06, 0.9)), Color("5a3d22"), Vector3(0, 0.03, 0))
			for i in 4:
				for j in 4:
					_add(Art.cylinder(0.0, 0.05, 0.28, 4), Color("8a8f95"), Vector3(-0.3 + i * 0.2, 0.2, -0.3 + j * 0.2))
		"field":
			# Tilled earth in furrows, with rows of wheat.
			_add(Art.box(Vector3(1.0, 0.1, 1.0)), Color("5b4030"), Vector3(0, 0.05, 0))
			for r in 4:
				_add(Art.box(Vector3(1.0, 0.05, 0.08)), Color("4a3326"), Vector3(0, 0.11, -0.375 + r * 0.25))
				for k in 5:
					_crop_spots.append(Vector2(-0.4 + k * 0.2 + (r % 2) * 0.05, -0.375 + r * 0.25))
			# The stalks are one MultiMesh: they grow and change colour together.
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = Art.cylinder(0.035, 0.045, 0.6, 4)
			mm.instance_count = _crop_spots.size()
			_crop_field = MultiMeshInstance3D.new()
			_crop_field.name = "Wheat"
			_crop_field.multimesh = mm
			_crop_field.material_override = Art.vertex_colour_material()  # instance colours, as sRGB, roughness 0.9
			add_child(_crop_field)
			set_growth(growth)
		"house":
			# A whitewashed cottage with a thatched roof and a chimney.
			_add(Art.box(Vector3(0.95, 0.9, 0.85)), Color("d9cfb8"), Vector3(0, 0.45, 0))
			for x in [-0.46, 0.46]:
				_add(Art.box(Vector3(0.06, 0.9, 0.06)), Color("5a3d22"), Vector3(x, 0.45, 0.43))
			_add(Art.cylinder(0.0, 0.82, 0.75, 4), Color("c2a25a"), Vector3(0, 1.27, 0), Vector3(0, PI / 4, 0))
			_add(Art.box(Vector3(0.24, 0.5, 0.03)), Color("5a3d22"), Vector3(-0.18, 0.25, 0.44))
			_add(Art.box(Vector3(0.2, 0.18, 0.03)), Color(1.0, 0.85, 0.5), Vector3(0.22, 0.55, 0.44), Vector3.ZERO, 0.8)
			_add(Art.box(Vector3(0.16, 0.5, 0.16)), Color("77736b"), Vector3(0.28, 1.4, -0.2))
		"barracks":
			_add(Art.box(Vector3(1.0, 1.1, 1.0)), Color("7a5634"), Vector3(0, 0.55, 0))
			_add(Art.cylinder(0.0, 0.85, 0.8, 4), Color("8b2e2e"), Vector3(0, 1.5, 0), Vector3(0, PI / 4, 0))
			_add(Art.box(Vector3(0.3, 0.6, 0.04)), Color("2b1d12"), Vector3(0, 0.3, 0.51))
			_add(Art.cylinder(0.025, 0.025, 1.0, 4), Color("5a3d22"), Vector3(0.42, 2.1, 0.42))
			_add(Art.box(Vector3(0.35, 0.22, 0.02)), Color("b83a3a"), Vector3(0.6, 2.45, 0.42))
	_update_wear()


# ---------- Phase 14B: the building you walk into ----------

## Its meshes (enterable_models.gd, made once per kind): the lower walls and
## floor, the roof and upper walls, the furniture, what glows.
func _build_room() -> void:
	var m: Dictionary = Models.meshes(kind, level)
	_model = _room_part("Model", m["lower"])
	_upper = _room_part("Upper", m["upper"])
	_decor = _room_part("Decor", m["decor"])
	_decor.visibility_range_end = DECOR_FAR
	_decor.visibility_range_end_margin = 2.0
	_decor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # (small, indoors, under a roof)
	if (m["windows"] as ArrayMesh).get_surface_count() > 0:
		var win := _room_part("Windows", m["windows"])
		win.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if (m["glow"] as ArrayMesh).get_surface_count() > 0:
		var glow := _room_part("Glow", m["glow"])
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if use_production:
		_production_fx()
	if get_node_or_null("Smoke") != null:
		return   # (rebuilt at a new level: the chimney smokes already)
	if kind == "smokehouse":
		var ch: Array = Plans.plan(kind)["chimney"]
		_add_smoke(Vector3(float(ch[0]), float(Plans.plan(kind)["ridge"]) + 1.1, float(ch[1])))
	elif kind == "forge":
		var fc: Array = Plans.plan(kind)["chimney"]
		_add_smoke(Vector3(float(fc[0]), float(Plans.plan(kind)["ridge"]) + 1.1, float(fc[1])))


## Phase 14E: the smithy's embers off its coals and the firelight flickering
## on its walls (one small light, faded out with distance); the treasury's gold.
func _production_fx() -> void:
	if kind == "forge" and _forge_light == null:
		var em := Effects.make_embers("forge")
		if em != null:
			em.name = "Embers"
			em.position = Vector3(-1.6, Plans.FLOOR_Y + 1.05, -1.6)
			add_child(em)
		_forge_light = OmniLight3D.new()
		_forge_light.name = "ForgeLight"
		_forge_light.light_color = Color(1.0, 0.55, 0.25)
		_forge_light.light_energy = 0.9
		_forge_light.omni_range = 3.6
		_forge_light.shadow_enabled = false
		_forge_light.distance_fade_enabled = true
		_forge_light.distance_fade_begin = 28.0
		_forge_light.distance_fade_length = 8.0
		_forge_light.position = Vector3(-1.4, Plans.FLOOR_Y + 1.3, -1.1)
		add_child(_forge_light)
	if kind == "vault":
		_hoard_tier = -1
		set_hoard(int(items.get("gold", 0)))


## Phase 14E: the treasury shows the gold it holds (Models.hoard tiers), never
## more or less: called with its count whenever main.gd looks (every second).
func set_hoard(gold: int) -> void:
	if not use_production or kind != "vault" or not enterable:
		return
	var tier := Models.hoard_tier(gold)
	if tier == _hoard_tier:
		return
	_hoard_tier = tier
	var old := get_node_or_null("Hoard")
	if old:
		remove_child(old)
		old.queue_free()
	var mesh: Mesh = Models.hoard(tier)
	if mesh != null:
		var mi := MeshInstance3D.new()
		mi.name = "Hoard"
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = DECOR_FAR
		add_child(mi)


func hoard_tier() -> int:
	return _hoard_tier


## Phase 14E: something made here: the work shows (sparks off the anvil and
## the fire flaring at the smithy, sawdust at the workshop, a puff of smoke
## at the smokehouse). Only looks: what's made is main.gd's, as before.
func work_pulse() -> void:
	if not use_production or not enterable:
		return
	pulses += 1
	var f := Plans.FLOOR_Y
	match kind:
		"forge":
			_burst("Sparks", Vector3(0.62, f + 0.86, -0.2), Color(1.0, 0.7, 0.25), 24, 2.6, -6.0, 0.05)
			_flare = 1.0
		"workbench":
			_burst("Sawdust", Vector3(0.6, f + 1.0, -1.55), Color(0.95, 0.85, 0.6), 18, 0.8, -1.5, 0.06)
		"smokehouse":
			_burst("Puff", Vector3(0, f + 0.6, -0.65), Color(0.6, 0.6, 0.6, 0.5), 10, 0.6, 0.4, 0.3)


func _burst(burst_name: String, at: Vector3, col: Color, amount: int, speed: float, gravity: float, size: float) -> void:
	var p := get_node_or_null(burst_name) as GPUParticles3D
	if p == null:
		p = GPUParticles3D.new()
		p.name = burst_name
		p.one_shot = true
		p.explosiveness = 0.9
		p.amount = amount
		p.lifetime = 0.9
		p.local_coords = true
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 4, 4))
		if not _burst_mats.has(burst_name):
			var m := ParticleProcessMaterial.new()
			m.direction = Vector3.UP
			m.spread = 70.0
			m.initial_velocity_min = speed * 0.5
			m.initial_velocity_max = speed
			m.gravity = Vector3(0, gravity, 0)
			m.damping_min = 0.5
			m.damping_max = 1.5
			var q := QuadMesh.new()
			q.size = Vector2(size, size)
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = col
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			if col.a < 1.0:
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			q.material = mat
			_burst_mats[burst_name] = [m, q]
		p.process_material = _burst_mats[burst_name][0]
		p.draw_pass_1 = _burst_mats[burst_name][1]
		p.position = at
		add_child(p)
	p.restart()
	p.emitting = true


func _room_part(part_name: String, mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	add_child(mi)
	return mi


## Phase 14B: fades the roof and upper walls towards `to` (1 drawn, 0 gone):
## while you're inside, or it stands between the camera and you.
func set_fade(to: float) -> void:
	if not enterable or _upper == null:
		return
	_fade_to = clampf(to, 0.0, 1.0)


func fade() -> float:
	return _fade


func _step_fade(delta: float) -> void:
	_fade = move_toward(_fade, _fade_to, FADE_SPEED * delta)
	var win := get_node_or_null("Windows") as GeometryInstance3D
	if _fade >= 0.999:
		_upper.material_override = null   # back to the shared material, as built
		_upper.visible = true
		if win:
			win.visible = true
		return
	if _fade_mat == null:
		if _fade_shader == null:
			_fade_shader = load("res://shaders/village_fade.gdshader")
		_fade_mat = ShaderMaterial.new()
		_fade_mat.shader = _fade_shader
		_fade_mat.set_shader_parameter("textures", (load(Models.VILLAGE_MAT) as ShaderMaterial).get_shader_parameter("textures"))
	_fade_mat.set_shader_parameter("fade", _fade)
	_upper.material_override = _fade_mat
	_upper.visible = _fade > 0.01
	if win:
		win.visible = _fade > 0.5


# ---------- Phase 14C: levels and the work on them ----------

## Its looks at its level: a room's meshes made again at the level (shared by
## every room of that kind and level); a small building's model as it was,
## plus the level's additions (one shared mesh).
func _apply_level_look() -> void:
	if enterable:
		for n in ["Model", "Upper", "Decor", "Windows", "Glow"]:
			var old := get_node_or_null(n)
			if old:
				remove_child(old)
				old.queue_free()
		StaticBatcher.touch(self)
		_fade = 1.0
		_fade_to = 1.0
		_build_room()
		_parts = [_model, _upper, _decor] + get_children().filter(func(n): return n is MeshInstance3D and not n in [_model, _upper, _decor] and n.name != "Scaffold")
		StaticBatcher.adopt(self)
		return
	if use_defences and kind in DEFENCE_KINDS and _mask >= 0:
		_rebuild_defence()   # Phase 14D
		return
	if _trim:
		_parts.erase(_trim)
		remove_child(_trim)
		_trim.queue_free()
		_trim = null
		StaticBatcher.touch(self)
	if _make_trim():
		StaticBatcher.adopt(self)


func _make_trim() -> bool:
	if use_defences and kind in DEFENCE_KINDS:
		return false   # (Phase 14D: their levels are in the pieces themselves)
	var mesh: Mesh = Models.trim(kind, level)
	if mesh == null:
		return false
	_trim = MeshInstance3D.new()
	_trim.name = "Trim"
	_trim.mesh = mesh
	add_child(_trim)
	_parts.append(_trim)
	return true


func _show_scaffold(on: bool) -> void:
	if on and _scaffold == null:
		var mesh: Mesh = Models.scaffold(kind) if enterable else Models.scaffold("")
		_scaffold = MeshInstance3D.new()
		_scaffold.name = "Scaffold"
		(_scaffold as MeshInstance3D).mesh = mesh
		add_child(_scaffold)
	elif not on and _scaffold != null:
		remove_child(_scaffold)
		_scaffold.queue_free()
		_scaffold = null


# ---------- Phase 14D: walls and gates ----------

## Which sides have a wall or gate: 1 north, 2 east, 4 south, 8 west.
func _join_mask(structures: Dictionary) -> int:
	var m := 0
	if _joins(structures, Vector2i(0, -1)):
		m |= 1
	if _joins(structures, Vector2i(1, 0)):
		m |= 2
	if _joins(structures, Vector2i(0, 1)):
		m |= 4
	if _joins(structures, Vector2i(-1, 0)):
		m |= 8
	return m


func _build_defence() -> void:
	var d: Dictionary = Models.defence(kind, _mask, level, step_side)
	_model = MeshInstance3D.new()
	_model.name = "Model"
	_model.mesh = d["mesh"]
	add_child(_model)
	if d["glow"] != null:
		var g := MeshInstance3D.new()
		g.name = "Glow"
		g.mesh = d["glow"]
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(g)
	if kind == "oil_gate" and get_node_or_null("OilLight") == null:
		var glow := Art.omni(Color(1.0, 0.55, 0.2), 2.5, 0.8)
		glow.name = "OilLight"
		glow.position = Vector3(0, Models.GATE_H + 0.9, 0)
		add_child(glow)
	_leaves.clear()
	if kind in ["gate", "oil_gate"]:
		var along_z := (_mask & 2) == 0 and (_mask & 8) == 0 and (_mask & 5) != 0
		var leaf: Mesh = Models.gate_leaf(kind, level)
		for s in [-1.0, 1.0]:
			var hinge := Node3D.new()
			hinge.name = "Hinge" + ("L" if s < 0.0 else "R")
			hinge.position = (Basis(Vector3.UP, PI / 2) if along_z else Basis()) * Vector3(s * 0.45, 0.0, 0.0)
			hinge.set_meta("base", atan2(0.0, 1.0) + (PI / 2 if along_z else 0.0) + (0.0 if s < 0.0 else PI))
			hinge.set_meta("side", s)
			add_child(hinge)
			var mi := MeshInstance3D.new()
			mi.name = "Leaf"
			mi.mesh = leaf
			# (Double-sided shadows: the shadow batches leave it be, as it moves.)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
			hinge.add_child(mi)
			_leaves.append(hinge)
		_place_leaves()
	_update_wear()


## Wall-walk: the palisade's fighting step to `q`'s side (drawn again if it moved).
func set_step_side(q: Vector2i) -> void:
	if q == step_side:
		return
	step_side = q
	if kind == "wood_wall" and _mask >= 0:
		_rebuild_defence()


## Wall-walk: how high you stand on it, above its foot: a palisade's fighting
## step, a stone wall's coping, or its walkway from level 2.
func wall_height() -> float:
	if kind == "wood_wall":
		return Models.STEP_TOP
	return Models.WALKWAY_TOP if level >= 2 else Models.COPING_TOP


func _rebuild_defence() -> void:
	for n in ["Model", "Glow"]:
		var old := get_node_or_null(n)
		if old:
			_parts.erase(old)
			remove_child(old)
			old.queue_free()
	for h in _leaves:
		remove_child(h)
		h.queue_free()
	StaticBatcher.touch(self)
	_build_defence()
	_parts.append(_model)
	for h in _leaves:
		_parts.append(h.get_child(0))
	rotation.y = 0.0
	StaticBatcher.adopt(self)


## Its leaves at how open the gate is.
func _place_leaves() -> void:
	for h in _leaves:
		var s: float = h.get_meta("side")
		(h as Node3D).rotation.y = float(h.get_meta("base")) + s * GATE_SWING * gate_open


## Phase 14D: open the gate (people near) or shut it.
func set_gate(open: bool) -> void:
	_gate_to = 1.0 if open else 0.0


func is_gate() -> bool:
	return not _leaves.is_empty()
