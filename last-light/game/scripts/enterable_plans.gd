## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): the plans of the
## buildings you can walk into. Pure data and rules, no nodes.
##
## Scale: one tile is one metre (world.gd TILE: 16 game pixels; 3D units are
## tiles). The survivor is 1.62 m tall (player.gd: CharacterModel.build(..,
## 1.62, ..)), stands on a point (player.gd _can_be_at tests one point), walks
## 95 px (5.9 m) a second. Each plan is drawn round them: doors 1.2 m wide and
## 2.2 m high, ceilings about 2.8 m, walls 0.3 m thick (stone and timber),
## furniture at human size, a clear walk from the door to everything inside.
##
## A plan is in metres in the building's own frame: x across, z from back
## (-) to front (+, where the door is), y up from the floor. A building facing
## another way (building_catalog.gd FREE_FACING, R) turns its plan with it.
##   size      [w, d]: its footprint in tiles (whole tiles: the grid it stands on)
##   walls     solid rectangles [x0, z0, x1, z1] (the walls, their posts, minus
##             the door opening)
##   solids    furniture you can't walk through (beds, tables, the forge...)
##   door      [x0, x1]: the opening in the front wall
##   ladder    [x, z]: where a ladder climbs to the lookout (towers)
##   lookout   the lookout's height, and its floor's inside edge (the parapet
##             round it is solid)
## Collision: a point is blocked if it lies within RADIUS of a wall or a solid
## (so the survivor's body doesn't sink into them); outside the walls is the
## world's as before.
extends RefCounted

const RADIUS := 0.26        # the survivor's half-width, in metres
const WALL := 0.3           # wall thickness
const DOOR_W := 1.2
const DOOR_H := 2.2
const FLOOR_Y := 0.12       # the floor above the building's ground point

const PLANS := {
	# A cottage for two settlers: two beds, a table, a hearth.
	"house": {"name": "Cottage", "size": [6, 5], "door": [0.6, 1.8], "height": 2.7, "roof": "gable", "ridge": 4.6,
		"solids": [[-2.65, -2.15, -1.6, -0.15], [-1.5, -2.15, -0.45, -0.15],   # two beds along the back wall
			[1.2, -2.2, 2.6, -1.55],                                            # the hearth (back wall, right)
			[0.6, -0.6, 2.0, 0.25],                                             # the table (chairs round it)
			[-2.65, 0.35, -2.1, 1.25]]},                                        # a chest and shelf by the left wall
	# Soldiers' quarters: bunks along the back, racks along the sides, a long table.
	"barracks": {"name": "Barracks", "size": [8, 6], "door": [-0.7, 0.7], "height": 3.0, "roof": "gable", "ridge": 5.2,
		"solids": [[-3.65, -2.65, -2.7, -0.7], [-2.5, -2.65, -1.55, -0.7], [1.55, -2.65, 2.5, -0.7], [2.7, -2.65, 3.65, -0.7],   # four bunks
			[-3.65, 0.2, -3.25, 2.2],                       # weapon racks, left wall
			[3.2, 0.3, 3.65, 1.3],                          # armour stands, right wall
			[-1.25, 0.35, 1.25, 1.15],                      # the table, a bench at each end
			[-2.45, 1.35, -1.95, 1.85],                     # the training dummy
			[2.4, 1.6, 3.65, 2.65]]},                       # supply crates
	# The carpenter's workshop: a shed open at the front.
	"workbench": {"name": "Workshop", "size": [6, 5], "door": [-2.7, 2.7], "height": 2.8, "roof": "lean", "ridge": 3.6, "open_front": true,
		"solids": [[-1.6, -2.15, 1.6, -1.25],              # the workbench along the back
			[-2.65, -0.6, -1.9, 1.4],                       # timber stacked by the left wall
			[2.1, -2.15, 2.65, -0.6]]},                     # the tool rack and barrel
	# The smithy: open at the front, the forge and its chimney at the back.
	"forge": {"name": "Smithy", "size": [6, 5], "door": [-2.7, 2.7], "height": 2.8, "roof": "lean", "ridge": 3.6, "open_front": true, "chimney": [-1.6, -1.9],
		"solids": [[-2.65, -2.15, -0.6, -1.0],             # the forge hearth
			[0.3, -0.5, 1.0, 0.1],                          # the anvil on its stump
			[2.1, -2.15, 2.65, -1.2],                       # the quench barrel
			[1.9, 0.6, 2.65, 1.5]]},                        # ore and charcoal
	# The smokehouse: a small room with a fire pit and racks.
	"smokehouse": {"name": "Smokehouse", "size": [4, 4], "door": [-0.6, 0.6], "height": 2.5, "roof": "gable", "ridge": 3.9, "chimney": [1.1, -1.2],
		"solids": [[-1.65, -1.65, -1.2, 1.0], [1.2, -1.65, 1.65, 1.0],   # racks along the sides
			[-0.45, -1.05, 0.45, -0.25]]},                                  # the fire pit
	# The treasury: a stone strongroom round the vault.
	"vault": {"name": "Treasury", "size": [5, 5], "door": [-0.6, 0.6], "height": 2.6, "roof": "gable", "ridge": 4.1, "stone": true,
		"solids": [[-0.8, -2.15, 0.8, -1.25],              # the vault chest, at the back
			[-2.15, -2.15, -1.75, 1.0], [1.75, -2.15, 2.15, 1.0]]},   # shelves along both sides
	# The tent: canvas over a ridge pole, a bedroll inside.
	# (Under its sloping canvas you stand only near the ridge: the low sides,
	# where the bedroll and the pack lie, are solid. The canvas is 1.9 m up
	# where you can stand furthest out.)
	"tent": {"name": "Tent", "size": [4, 4], "door": [-0.7, 0.7], "height": 0.6, "roof": "tent", "ridge": 3.0, "canvas": true,
		"solids": [[-1.9, -1.9, -1.0, 1.9],                # the low side, the bedroll on it
			[1.0, -1.9, 1.9, 1.9]]},                        # the low side, a pack and a lantern
	# The archer tower: a stone guardroom, a ladder to a lookout behind a parapet.
	"archer_tower": {"name": "Archer tower", "size": [4, 4], "door": [-0.6, 0.6], "height": 2.6, "roof": "tower", "ridge": 6.0, "stone": true,
		"ladder": [1.1, -1.25], "lookout": [5.0, 1.55],
		"solids": [[-1.65, -1.65, -0.9, -0.9],             # arrows by the barrel
			[-1.65, -0.25, -1.25, 1.45],                    # the weapon rack
			[0.75, -1.65, 1.45, -0.95],                     # the ladder's foot (climbed with E)
			[0.9, 0.8, 1.5, 1.4]]},                         # the crate (Phase 14C: it stood on free floor)
}


## Phase 14E (GRAPHICS_PHASE_14E_PRODUCTION_BUILDINGS.md): the production
## buildings' added equipment you can't walk through (with ?production=0,
## none: the plans as 14B left them).
static var use_production := true
const PRODUCTION_SOLIDS := {
	"forge": [[2.3, -0.95, 2.68, 0.35],      # the weapon rack, right wall
		[-2.5, 1.25, -1.75, 1.95]],           # the grindstone, front left
	"workbench": [[1.9, 1.2, 2.5, 1.8],      # the chopping block
		[2.38, -0.25, 2.68, 0.75],            # cart wheels leaning on the right wall
		[-0.25, 0.45, 1.25, 0.75]],           # the sawhorse (14B drew it; now you walk round it)
	"smokehouse": [[-1.65, 1.1, -1.05, 1.65],  # the salt barrel
		[1.0, 1.15, 1.6, 1.65],               # sacks of salt and sawdust
		[0.55, -1.65, 1.15, -1.3]],           # firewood by the pit
	"vault": [[-2.15, 0.95, -1.35, 1.95],    # the counting desk and its stool
		[1.35, 1.35, 2.15, 1.95]],            # the strongbox
}


## The furniture you can't walk through: the plan's, and 14E's equipment.
static func solids(kind: String) -> Array:
	var p: Dictionary = PLANS.get(kind, {})
	var out: Array = (p.get("solids", []) as Array).duplicate()
	if use_production:
		out.append_array(PRODUCTION_SOLIDS.get(kind, []))
	return out


static func has(kind: String) -> bool:
	return PLANS.has(kind)


static func plan(kind: String) -> Dictionary:
	return PLANS.get(kind, {})


## The footprint's size in tiles for `facing` (quarter turns): [w, d] turned.
static func size(kind: String, facing: int) -> Vector2i:
	var s: Array = PLANS[kind]["size"]
	return Vector2i(int(s[0]), int(s[1])) if facing % 2 == 0 else Vector2i(int(s[1]), int(s[0]))


## The first (top-left) tile of `kind`'s footprint when its anchor (the tile
## it's placed on) is `anchor`.
static func origin(kind: String, anchor: Vector2i, facing: int) -> Vector2i:
	var s := size(kind, facing)
	return anchor - Vector2i((s.x - 1) / 2, (s.y - 1) / 2)


## Every tile the building covers.
static func cells(kind: String, anchor: Vector2i, facing: int) -> Array:
	var o := origin(kind, anchor, facing)
	var s := size(kind, facing)
	var out := []
	for z in s.y:
		for x in s.x:
			out.append(o + Vector2i(x, z))
	return out


## The footprint's middle, in tiles (3D x, z).
static func centre(kind: String, anchor: Vector2i, facing: int) -> Vector2:
	return Vector2(origin(kind, anchor, facing)) + Vector2(size(kind, facing)) * 0.5


## From the building's frame (metres, door at +z) to the world's (tiles), and back.
static func to_world(local: Vector2, centre_t: Vector2, facing: int) -> Vector2:
	var a := facing * PI / 2.0
	return centre_t + Vector2(local.x * cos(a) + local.y * sin(a), -local.x * sin(a) + local.y * cos(a))


static func to_local(world_t: Vector2, centre_t: Vector2, facing: int) -> Vector2:
	var d := world_t - centre_t
	var a := facing * PI / 2.0
	return Vector2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a))


## The walls as rectangles [x0, z0, x1, z1] (metres, its own frame), the door left open.
static func walls(kind: String) -> Array:
	var p: Dictionary = PLANS[kind]
	var hw := float(p["size"][0]) * 0.5
	var hd := float(p["size"][1]) * 0.5
	var t := WALL if not p.get("canvas", false) else 0.16
	var out := [[-hw, -hd, hw, -hd + t], [-hw, -hd, -hw + t, hd], [hw - t, -hd, hw, hd]]
	var door: Array = p["door"]
	if p.get("open_front", false):
		# Posts only, at the corners: the front is open its whole width.
		for x in [-hw, hw - 0.3]:
			out.append([x, hd - 0.3, x + 0.3, hd])
	else:
		out.append([-hw, hd - t, float(door[0]), hd])
		out.append([float(door[1]), hd - t, hw, hd])
	return out


## Whether the survivor (a point, `RADIUS` round it) can stand at `local` on
## `level` (0 the floor, 1 the lookout): inside the walls, clear of the walls
## and furniture. Outside the walls: false (that's the world's own ground,
## tested as before by the caller).
static func can_stand(kind: String, local: Vector2, level := 0) -> bool:
	var p: Dictionary = PLANS[kind]
	var hw := float(p["size"][0]) * 0.5
	var hd := float(p["size"][1]) * 0.5
	if level == 1:
		var look: Array = p.get("lookout", [])
		if look.is_empty():
			return false
		var inner := float(look[1])
		return absf(local.x) <= inner and absf(local.y) <= inner
	if absf(local.x) > hw or absf(local.y) > hd:
		return false
	for r in walls(kind) + solids(kind):
		if local.x > float(r[0]) - RADIUS and local.x < float(r[2]) + RADIUS and local.y > float(r[1]) - RADIUS and local.y < float(r[3]) + RADIUS:
			return false
	return true


## Whether `local` is under the roof (inside the walls, or the door's step).
static func inside(kind: String, local: Vector2) -> bool:
	var p: Dictionary = PLANS[kind]
	var hw := float(p["size"][0]) * 0.5 - WALL * 0.5
	var hd := float(p["size"][1]) * 0.5
	return absf(local.x) < hw and local.y > -hd + WALL * 0.5 and local.y < hd


## Where you stand just outside the door (its frame, metres): settlers'
## "door" (their home), and where you come out.
static func door_point(kind: String) -> Vector2:
	var p: Dictionary = PLANS[kind]
	var door: Array = p["door"]
	return Vector2((float(door[0]) + float(door[1])) * 0.5, float(p["size"][1]) * 0.5 + 0.7)


## How far `local` is from the building (0 inside its footprint), in metres.
static func distance(kind: String, local: Vector2) -> float:
	var p: Dictionary = PLANS[kind]
	var hw := float(p["size"][0]) * 0.5
	var hd := float(p["size"][1]) * 0.5
	var dx := maxf(absf(local.x) - hw, 0.0)
	var dz := maxf(absf(local.y) - hd, 0.0)
	return Vector2(dx, dz).length()
