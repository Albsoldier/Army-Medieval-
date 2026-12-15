## The island: one large, permanent island generated from a fixed seed.
##
## The island is too big to build in one go (SIZE x SIZE tiles), so it is split
## into CHUNK x CHUNK chunks. Terrain data is generated on demand, and 3D meshes
## and props are only built for the chunks around the player.
##
## Trees, rocks and bushes come from the seed. Only the props a player has
## changed are stored, in `prop_changes`, which the save file keeps.
##
## Game logic works on a flat grid in "pixels" (TILE pixels per tile), which is
## also what the server stores. In 3D, one tile is one metre: see to_3d().
extends Node3D

const Plans = preload("res://scripts/enterable_plans.gd")

const TILE := 16
const SIZE := 1024  # tiles per side: about a kilometre
const CHUNK := 32
const VIEW := 3  # terrain chunks drawn around the player in each direction
const PROP_VIEW := 2  # trees, rocks and bushes are drawn a little closer in
const GRASS_RADIUS := 34  # tiles of grass around the player
const CHUNKS := SIZE / CHUNK
const BUILDS_PER_FRAME := 2
const PROP_CHUNK_DEFAULT := 32  # tiles (metres) per side of a prop chunk; see GRAPHICS_PROP_CHUNKS.md
const PROP_BUILDS_PER_FRAME := 1
const GRASS_FLOATS := 16  # MultiMesh data per grass clump: a 3x4 transform and a colour
const GRASS_ROWS_PER_FRAME := 6  # rows of grass worked out ahead of time each frame  # prop chunks built per frame as you travel (they appear far out, in the fog)
const NO_CELL := Vector2i(-1, -1)
const WATER_LEVEL := 0.0
## Phase 5B.3: the open-sea floor's colour with the water depth effects on.
const DEEP_FLOOR := Color(0.06, 0.15, 0.17)

enum { DEEP, WATER, SAND, GRASS, FOREST, ROCK }

const TERRAIN_COLORS := [
	Color("1d3b5c"),  # deep water (seabed)
	Color("3d6f7a"),  # shallow water (seabed)
	Color("c7ae74"),  # sand (a little darker, so beaches don't wash out at midday)
	Color("6f9e48"),  # grass
	Color("4c7a36"),  # forest floor
	Color("8a8577"),  # rock
]

## Prop types that are drawn. "rubble" is what's left of a broken rock.
const PROP_TYPES := ["tree", "stump", "rock", "iron_rock", "rubble", "bush", "bush_empty", "gold_rock"]
## Saved prop changes may also be "cleared": the ground under a building.
const CHANGE_TYPES := ["tree", "stump", "rock", "iron_rock", "rubble", "bush", "bush_empty", "cleared", "gold_rock"]
## Props you can build over (they are cleared for good).
const BUILD_OVER := ["", "stump", "rubble", "bush_empty", "cleared"]
## Days before something you used grows back.
const REGROW_DAYS := {"stump": 5, "rubble": 6, "bush_empty": 2}

var seed_value := 0
var spawn_cell := Vector2i.ZERO
## Vector2i cell -> {"type": String, "hp": int, "regrow_day": int}. Saved.
var prop_changes: Dictionary = {}
## Vector2i cell -> structure type, for everything the player built. The 3D
## nodes and their hit points live in main.gd.
var structures: Dictionary = {}
## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): the buildings you can
## walk into, by every tile they cover: cell -> {"kind", "centre" (tiles, 3D
## x z), "facing", "base" (the floor's ground height, metres)}, one dictionary
## shared by a building's tiles. Their tiles are in `structures` too, so
## creatures, props, paths and building treat them as built on, as before;
## only the survivor (player_can_be_at) walks in, through the door.
var rooms: Dictionary = {}
## Wall-walk (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): the walls you and
## your soldiers can walk along the top of (a palisade's fighting step, a stone
## wall's coping or walkway): tile -> its wall (main.gd keeps it).
var wall_walk: Dictionary = {}
## Places to discover: Array of {"id", "type", "cell", "name", "seed"}. Fixed by the seed.
var pois: Array = []
## The explored map: one pixel per MAP_SCALE tiles, dark until explored.
var map_image: Image
var map_texture: ImageTexture
var explored: Dictionary = {}  # Vector2i chunk -> true

const MAP_SCALE := 4  # tiles per map pixel
const UNEXPLORED := Color(0.80, 0.73, 0.58)  # blank parchment
## The map is drawn like an old chart: muted, with shaded hills.
const MAP_COLORS := [
	Color("3d5c68"),  # deep water
	Color("5c8390"),  # shallow water
	Color("d6c497"),  # sand
	Color("a9aa6a"),  # grass
	Color("75814d"),  # forest
	Color("9c9383"),  # rock
]
## What the props are drawn as. Trees come in two kinds.
## Phase 5C.4: how much bigger the small roadside details are drawn than their parts.
const DETAIL_SCALE := {"rs_pebbles": 1.6, "rs_rock": 1.3, "rs_flowers": 1.7, "rs_branch": 1.3, "rs_cairn": 1.25}
const DRAW_TYPES := ["tree_pine", "tree_oak", "stump", "rock", "iron_rock", "rubble", "bush", "bush_empty", "gold_rock",
	# Phase 5C.4: roadside details (scripts/roadside.gd), drawn with the props but not props.
	"rs_pebbles", "rs_rock", "rs_flowers", "rs_branch", "rs_log", "rs_post", "rs_cairn", "rs_stonework", "rs_signpost"]
## Rocks you can't walk through, and props you can hit for materials.
const SOLID_PROPS := ["tree", "rock", "iron_rock", "gold_rock"]
const HARVESTABLE := ["tree", "rock", "iron_rock", "gold_rock", "bush"]
## Small islands out at sea, reached by galley. Each has a treasure hoard.
const ISLET_COUNT := 5
const ISLET_NAMES := ["Gull Rock", "Ember Isle", "The Black Teeth", "Saint Brine", "Hollow Key", "Far Holm"]
const POI_COUNTS := {"lighthouse": 2, "shipwreck": 4, "ruins": 6, "cave": 4, "shrine": 4, "camp": 6}
var _poi_cells: Dictionary = {}  # cells kept clear around places to discover
var _poi_centers: Dictionary = {}  # Vector2i cell -> poi id (these tiles can't be walked through)
var _map_dirty := false
var _map_timer := 0.0

var _noise: FastNoiseLite
var _detail: FastNoiseLite
var _grass: MultiMeshInstance3D
var _grass_cache: Dictionary = {}  # chunk -> rows of ready-made grass data (see _grass_rows)
var _grass_dirty := true  # the grass around the player needs gathering again
var _grass_partial: Dictionary = {}  # chunk -> rows worked out so far, ahead of time
var _continent: FastNoiseLite
var _moisture: FastNoiseLite
var _data: Dictionary = {}  # chunk -> {"t": PackedByteArray, "e": PackedFloat32Array}
var _corners: Dictionary = {}  # chunk -> PackedFloat32Array of (CHUNK + 1)^2 corner heights
var _base_props: Dictionary = {}  # chunk -> {Vector2i cell: String type}
var _meshes: Dictionary = {}  # chunk -> MeshInstance3D
var _build_queue: Array = []
var _view_chunk := Vector2i(-999, -999)
var _last_prop_center := Vector2i(-999, -999)
var _props_dirty := true  # every built prop chunk needs rebuilding (season, loaded save)
## Props are drawn per chunk, so the camera and shadow passes can cull each one:
## chunk -> {"node": Node3D, "props": int}. See GRAPHICS_PROP_CHUNKS.md.
var _prop_chunks: Dictionary = {}
var prop_chunk := PROP_CHUNK_DEFAULT  # prop chunk size in tiles; set before the first update_view
## One MultiMesh per prop type per chunk (each type's parts merged into one mesh),
## rather than one per part. Set before the first update_view.
var prop_grouping := true
var _merged_props: Dictionary = {}  # kind -> ArrayMesh: every part of the type, rigid and leaf surfaces
## Environment prototype (phase 4A): these prop types are drawn with textured
## models from Quaternius's Stylized Nature MegaKit (models/nature, CC0) instead
## of their procedural parts. Same places, sizes, seasons and collision; only
## the mesh changes. Picked bushes use the bush model with its flowers hidden.
## Set before generate(); ?nature=0 turns it off. See GRAPHICS_ENVIRONMENT_PROTOTYPE.md.
const NATURE_MODELS := {"tree_pine": "pine", "tree_oak": "oak", "rock": "rock", "bush": "bush", "bush_empty": "bush"}
## Which texture each of their surfaces uses (by the model's material name).
const NATURE_TEXTURES := {"Bark_NormalTree": "bark", "Leaves_Pine": "pine_needles",
	"Leaves_NormalTree": "leaves", "Flowers": "flowers", "Rocks": "rock"}
var nature_models := true
## The models' far versions (fewer, larger leaf cards; simpler bark, each with
## its own small vertex buffer) are drawn for chunks further than this from the
## camera: kind -> ArrayMesh. Rocks rely on Godot's automatic mesh LOD alone.
const NATURE_NEAR := 40.0
var _nature_far: Dictionary = {}
## The models don't cast shadows themselves: their leaf cards would need the
## cut-out shader in every shadow pass. Instead each chunk draws the type's old
## procedural mesh into the shadow maps only (same instances, same seasons):
## kind -> ArrayMesh. The shadows stay what they were before the prototype.
var _nature_shadow: Dictionary = {}
var _prop_queue: Array = []  # chunks in view that still need building, nearest first
var _dirty_prop_chunks: Dictionary = {}  # chunk -> true: rebuild (something there changed)
var _props_root: Node3D
## kind -> Array of layer definitions {"parts": [part, ...], "material": Material}.
## Parts that share a mesh and material (a bush's berries) share one layer.
var _prop_defs: Dictionary = {}
var _terrain_mat: ShaderMaterial
var _season_tween: Tween   # Phase 6E: the ground fading into a new season
## Phase 5A (GRAPHICS_PHASE_5A_TERRAIN.md): the textured terrain shader. Off with
## ?terrain=0 (set before generate()), to compare with the original look. It
## changes only how the ground is drawn: the terrain data, heights and meshes
## are the same either way.
var terrain_detail := true
## Phase 5B.1 (GRAPHICS_PHASE_5B1_WATER_SURFACE.md): the upgraded water surface
## shader. Off with ?water=0 (set before generate()), to compare with the
## original look. It changes only how the water is drawn: where water is, its
## level, boats and everything that walks or sails are the same either way.
var water_detail := true
## Phase 5B.3 (GRAPHICS_PHASE_5B3_WATER_DEPTH.md): the water depth effects. The
## ground under the water is tinted by how deep it lies (light is absorbed,
## red first), with soft light patterns in the shallows and less detail in
## the deep; the water itself is clearer over the shallows to match, and the
## open-sea floor plane matches the deep ground. Off with ?waterDepth=0 (set
## before generate()). Needs the textured terrain and the upgraded water
## (it is off with ?terrain=0 or ?water=0). Only the look: water level,
## terrain, boats and everything that walks or sails are the same either way.
var water_depth := true
## Phase 5B.2 (GRAPHICS_PHASE_5B2_SHORELINE.md): the shoreline: waves washing
## up the shore and back (a band of wet, glossier ground) and surf rolling in,
## strong on shores facing open deep water. Off with ?shore=0 (set before
## generate()). Needs the textured terrain and the upgraded water. Only the
## look: the water level, terrain and everything that walks or sails are the
## same either way.
var shore_fx := true
## Phase 5C.1 (GRAPHICS_PHASE_5C1_ROADS_PATHS.md): dirt roads and walking trails
## joining the start to the places to discover (scripts/roads.gd), worked out
## from the seed in generate(). Trees, rocks, bushes and grass don't grow on
## them; the textured terrain draws them. They change no heights, collision or
## walking speed, and aren't saved (the same seed gives the same roads). Off
## with ?roads=0 (set before generate()): the island exactly as before them.
var roads_on := true
var roads: RefCounted = null   # scripts/roads.gd, or null with ?roads=0
const MAP_ROAD := Color("b39a6e")
## Phase 5C.2 (GRAPHICS_PHASE_5C2_ROAD_SURFACES.md): road surfaces (cobblestones
## where roads meet and around the start, cart tracks, worn driving lines,
## gravel, seasons) and worn footpaths between the player's buildings
## (scripts/village_paths.gd), drawn from the same roads. Off with
## ?roadSurface=0 (set before generate()): the 5C.1 look.
var road_surface := true
## Phase 5C.4 (GRAPHICS_PHASE_5C4_ROADSIDE_DETAILS.md): details along the roads
## and trails (scripts/roadside.gd), the ground beside them, forest trails,
## and worn ground around the village. Off with ?roadside=0 (set before
## generate()): the 5C.2 look.
var roadside_on := true
var roadside: RefCounted = null   # scripts/roadside.gd, or null
## Phase 5D.1 (GRAPHICS_PHASE_5D1_ROCKS_CLIFFS.md): rocks and natural formations
## (scripts/rock_meshes.gd, rock_scatter.gd): decorative stones, boulders,
## formations and layered outcrops placed from the world, more varied
## harvestable rocks, and layered stone on cliffs and steep ground. Off with
## ?rocks=0 (set before generate()): the 5C.4 look.
var rocks_on := true
var rock_scatter: RefCounted = null   # scripts/rock_scatter.gd, or null
var rock_meshes: RefCounted = null    # scripts/rock_meshes.gd, or null
const ROCK_SMALL_RANGE := 70.0        # metres: small stones are drawn this far from the camera
## Phase 5D.2 (GRAPHICS_PHASE_5D2_FOREST_FLOOR.md): the forest floor and ground
## vegetation (scripts/ground_veg.gd, veg_meshes.gd): ferns, moss and low
## plants, wildflowers, small shrubs, twigs and stones, and litter, moss and
## soil on the forest floor itself. Off with ?forestFloor=0 (set before
## generate()): the 5D.1 look.
var forest_floor_on := true
var ground_veg: RefCounted = null     # scripts/ground_veg.gd, or null
const VEG_RANGE := 50.0               # metres: ferns and ground cover are drawn this far from the camera
## Phase 5D.3 (GRAPHICS_PHASE_5D3_ENVIRONMENTAL_PROPS.md): abandoned props and
## small ruins (scripts/env_meshes.gd, env_props.gd): carts, barrels, fences,
## timber, old campfires, debris, wells, broken walls, foundations, arches,
## wayside shrines, watch-post stumps and fragments, placed from the world.
## Off with ?envProps=0 (set before generate()): the 5D.2 look.
var env_props_on := true
var env_props: RefCounted = null      # scripts/env_props.gd, or null
const ENV_SMALL := ["ep_barrels", "ep_debris", "ep_campfire"]
const ENV_SMALL_RANGE := 90.0
## Phase 5D.5 (GRAPHICS_PHASE_5D5_ENVIRONMENTAL_FINAL.md): the final polish and
## optimisation pass. Small scatter objects (flowers, twigs, pebbles, debris,
## fragments...) cast no shadows (they are lower than the grass, so their
## shadows hardly show) and are drawn only out to a set distance; the scatter
## systems' per-tile answers are remembered while prop chunks are built.
## Off with ?envPolish=0 (set before generate()): the 5D.3 behaviour.
var env_polish := true
## Phase 5E.1 (GRAPHICS_PHASE_5E1_RENDERING_OPTIMIZATION.md): the same picture
## for less work: each tree's and bush's shadow proxy drawn as one surface
## (one draw call per shadow pass instead of two), the seabed casting no
## shadow, and the terrain shader skipping what a pixel can't show.
## Off (?renderOpt=0 / --renderOpt=0): the 5D.5 rendering.
var render_opt := true
## Phase 5E.2 (GRAPHICS_PHASE_5E2_LOD_DISTANCE_OPTIMIZATION.md): level of
## detail by distance. Off (?lod=0 / --lod=0): the 5E.1 rendering.
var lod_on := true
## Developers: single 5E.2 changes turned off, to measure each on its own
## (?lodOff=shadow,far,terrain).
var lod_off: PackedStringArray = []


func _lod(part: String) -> bool:
	return lod_on and not part in lod_off
## Tree and bush shadows: past this distance (a prop chunk's centre from the
## camera) the shadow proxies are the same shapes with fewer sides
## (_nature_shadow_far); nearer, the full proxies as before.
const SHADOW_LOD := 45.0
var _nature_shadow_far: Dictionary = {}
var _scatter_memo := {}
const MEMO_LIMIT := 250000            # tiles remembered before the memory is cleared
## Small scatter kinds: no shadows, and the distance (m) they are drawn to.
const SMALL_SCATTER := {"rs_flowers": 80.0, "rs_branch": 70.0, "rs_pebbles": 70.0, "rs_rock": 80.0, "rs_log": 80.0,
	"rs_post": 90.0, "rs_cairn": 90.0, "ep_debris": 70.0, "ep_campfire": 80.0, "ep_timber": 90.0, "ru_fragments": 90.0,
	"rk_stones": 70.0, "rk_stone": 70.0, "gv_fern": 50.0, "gv_cover": 50.0}
## Phase 5D.5: the footprint radius (m, before scaling) of the larger scatter
## objects: on a slope they sit down to the lowest ground under them, so the
## downhill side doesn't float.
const FOOTPRINT := {"ru_foundation": 1.6, "ru_watch": 1.4, "ru_wall": 1.3, "ru_arch": 1.0, "ep_well": 0.8,
	"ep_cart": 1.0, "ep_timber": 1.0, "rk_formation": 1.3, "rk_outcrop": 1.2, "rk_outcrop_b": 1.2,
	"rk_boulder_a": 0.7, "rk_boulder_b": 0.7, "ep_fence": 1.1}
## Shared scatter batches (GRAPHICS_SCATTER_BATCHING.md): the roadside details
## (5C.4), rocks (5D.1) and ground vegetation (5D.2) are drawn per prop chunk
## in at most six shared MultiMeshes instead of one per kind (eighteen kinds).
## Each batch's mesh holds the shapes of its kinds; each instance shows only
## its own (the vertex shaders drop the others), so every instance also runs
## the vertex shader over the other shapes in its batch: kinds are grouped
## with others of a similar size, and the plentiful small ones kept apart from
## the big ones, so that cost stays small. The same places, sizes, colours and
## seasons. OFF by default: on the software renderer the extra vertex work
## outweighs the saved draw calls (GRAPHICS_SCATTER_BATCHING.md); turn on with
## ?scatterBatch=1 (set before generate()) to measure on a real GPU.
var scatter_batch := false
## batch -> [its kinds, draw distance in metres (0 = as far as props), casts shadows]
const SCATTER_BATCHES := {
	"sc_plants": [["gv_fern", "gv_cover"], 50.0, false],
	"sc_flowers": [["rs_flowers"], 80.0, true],
	"sc_details": [["rs_pebbles", "rs_rock", "rs_branch", "rs_log", "rs_post", "rs_cairn", "rs_stonework", "rs_signpost"], 0.0, true],
	"sc_stones": [["rk_stones", "rk_stone"], 70.0, false],
	"sc_boulders": [["rk_boulder_a", "rk_boulder_b"], 0.0, true],
	"sc_formations": [["rk_formation", "rk_outcrop", "rk_outcrop_b"], 0.0, true],
	"sc_env_wood": [["ep_cart", "ep_barrels", "ep_fence", "ep_timber", "ep_campfire", "ep_debris"], 0.0, true],
}
var _batch_of := {}       # kind -> [batch, slot]
var _batch_mesh := {}     # batch -> ArrayMesh
var village_paths: RefCounted = null   # scripts/village_paths.gd, when roads and road_surface are on
var _road_tex: ImageTexture = null
var _path_mask: Image = null           # the road mask with the village paths in (for grass)
var _paths_dirty := false
var _paths_timer := 0.0
var islets: Array = []  # [{"cell": Vector2i, "r": float, "name": String}]
var _islets_on := false
var season := "spring"  # spring, summer, autumn or winter (main.gd sets it)
var _ice_mat: Material
var _water: MeshInstance3D
var _bed: MeshInstance3D


func generate(p_seed: int) -> void:
	seed_value = p_seed
	roads = null
	_scatter_memo.clear()
	roadside = null
	village_paths = null
	_path_mask = null
	_road_tex = null
	_paths_dirty = false
	_data.clear()
	_corners.clear()
	_base_props.clear()
	prop_changes.clear()

	_noise = FastNoiseLite.new()
	_noise.seed = p_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.03
	_noise.fractal_octaves = 4

	# Large shapes: bays, lakes, headlands and mountain ranges.
	_continent = FastNoiseLite.new()
	_continent.seed = p_seed + 4049
	_continent.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_continent.frequency = 0.004
	_continent.fractal_octaves = 3

	_moisture = FastNoiseLite.new()
	_moisture.seed = p_seed + 7919
	_moisture.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_moisture.frequency = 0.02

	# Small bumps and dips that make the ground look natural up close.
	_detail = FastNoiseLite.new()
	_detail.seed = p_seed + 1231
	_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_detail.frequency = 0.16
	_detail.fractal_octaves = 2

	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = preload("res://shaders/terrain.gdshader")
	if terrain_detail and ResourceLoader.exists("res://shaders/terrain_detail.gdshader"):
		_terrain_mat.shader = load("res://shaders/terrain_detail.gdshader")
		_terrain_mat.set_shader_parameter("ground", load("res://textures/terrain/ground_albedo.png"))
		_terrain_mat.set_shader_parameter("ground_normal", load("res://textures/terrain/ground_normal.png"))
		_terrain_mat.set_shader_parameter("underwater", 1.0 if _depth_effects() else 0.0)
		_terrain_mat.set_shader_parameter("shore", 1.0 if _shore_effects() else 0.0)
		_terrain_mat.set_shader_parameter("water_level", WATER_LEVEL)
		_terrain_mat.set_shader_parameter("fast_paths", 1.0 if render_opt else 0.0)
		_terrain_mat.set_shader_parameter("far_detail", 1.0 if _lod("terrain") else 0.0)  # phase 5E.2

	_islets_on = false
	_find_spawn()
	_place_pois()
	# The islets came after the main island, so they must not move anything on it:
	# they're only placed in open sea, and the caches are rebuilt with them included.
	_place_islets()
	_islets_on = true
	_data.clear()
	_corners.clear()
	_base_props.clear()
	if roads_on:
		roads = load("res://scripts/roads.gd").new()
		roads.build(self)
		if terrain_detail:
			var road_img: Image = roads.mask.duplicate()
			road_img.generate_mipmaps()
			_road_tex = ImageTexture.create_from_image(road_img)
			_terrain_mat.set_shader_parameter("road_mask", _road_tex)
			_terrain_mat.set_shader_parameter("roads", 1.0)
			# Phase 5C.2: the road surfaces, and where the roads are paved.
			_terrain_mat.set_shader_parameter("road_surface", 1.0 if road_surface else 0.0)
			var paved := PackedVector3Array()
			for q in roads.paved:
				paved.append(q)
			while paved.size() < roads.MAX_PAVED:
				paved.append(Vector3(-1000, -1000, 0))
			_terrain_mat.set_shader_parameter("paved", paved)
		if road_surface:
			village_paths = load("res://scripts/village_paths.gd").new()
			village_paths.worn_ground = roadside_on
		if roadside_on and road_surface:
			roadside = load("res://scripts/roadside.gd").new()
			roadside.build(self, roads)
		if terrain_detail:
			_terrain_mat.set_shader_parameter("roadside", 1.0 if roadside != null else 0.0)
	if terrain_detail:
		_terrain_mat.set_shader_parameter("rock_layers", 1.0 if rocks_on else 0.0)
		_terrain_mat.set_shader_parameter("forest_floor", 1.0 if forest_floor_on else 0.0)
	_place_hoards()
	var ice_std := StandardMaterial3D.new()
	ice_std.albedo_color = Color(0.78, 0.86, 0.92)
	ice_std.roughness = 0.2
	ice_std.metallic_specular = 0.8
	_ice_mat = ice_std
	if water_detail and ResourceLoader.exists("res://shaders/ice.gdshader"):
		var ice_sm := ShaderMaterial.new()
		ice_sm.shader = load("res://shaders/ice.gdshader")
		ice_sm.set_shader_parameter("ripples", load("res://textures/water/ripples_normal.png"))
		_ice_mat = ice_sm
	map_image = Image.create(SIZE / MAP_SCALE, SIZE / MAP_SCALE, false, Image.FORMAT_RGBA8)
	map_image.fill(UNEXPLORED)
	map_texture = ImageTexture.create_from_image(map_image)
	explored.clear()
	_build_water()
	_build_prop_layers()


## Builds the terrain and props around `pos`. Call every frame; it spreads the
## work over several frames. `immediate` builds everything at once.
func update_view(pos: Vector2, immediate: bool = false) -> void:
	var center := _chunk_of_cell(cell_of(pos))
	var ground := to_3d(pos)
	_water.position = Vector3(snappedf(ground.x, 8.0), WATER_LEVEL, snappedf(ground.z, 8.0))
	_bed.position = Vector3(_water.position.x, -3.05, _water.position.z)

	if center != _view_chunk:
		_view_chunk = center
		_build_queue.clear()
		_queue_prop_chunks()
		for gk in _grass_cache.keys():
			var gfar: Vector2i = (gk - center).abs()
			if maxi(gfar.x, gfar.y) > 4:
				_grass_cache.erase(gk)  # keep only the grass near you
		for gk in _grass_partial.keys():
			var pfar: Vector2i = (gk - center).abs()
			if maxi(pfar.x, pfar.y) > 4:
				_grass_partial.erase(gk)
		var wanted := {}
		for dz in range(-VIEW, VIEW + 1):
			for dx in range(-VIEW, VIEW + 1):
				var ck := center + Vector2i(dx, dz)
				if _chunk_in_bounds(ck):
					wanted[ck] = true
					if not _meshes.has(ck):
						_build_queue.append(ck)
		_build_queue.sort_custom(_nearer_to_view)  # nearest chunks first
		for ck in _meshes.keys():
			var far: Vector2i = (ck - center).abs()
			if maxi(far.x, far.y) > VIEW + 1:
				_meshes[ck].queue_free()
				_meshes.erase(ck)

	var budget := _build_queue.size() if immediate else BUILDS_PER_FRAME
	while budget > 0 and not _build_queue.is_empty():
		var ck: Vector2i = _build_queue.pop_front()
		if not _meshes.has(ck):
			_build_chunk_mesh(ck)
		budget -= 1

	_update_props(immediate, center != _last_prop_center)
	_last_prop_center = center

	# Reveal the map around the player.
	for dz in range(-VIEW, VIEW + 1):
		for dx in range(-VIEW, VIEW + 1):
			var ck := center + Vector2i(dx, dz)
			if _chunk_in_bounds(ck) and not explored.has(ck):
				explored[ck] = true
				_paint_chunk(ck, true)
	# Phase 5C.2: the village paths, a moment after building changes (a burst of
	# building is drawn once).
	_paths_timer += get_process_delta_time()
	if _paths_dirty and (_paths_timer > 0.4 or immediate):
		_rebuild_village_paths()
	_map_timer += get_process_delta_time()
	if _map_dirty and (_map_timer > 0.5 or immediate):
		_map_dirty = false
		_map_timer = 0.0
		map_texture.update(map_image)


func _nearer_to_view(a: Vector2i, b: Vector2i) -> bool:
	return (a - _view_chunk).length_squared() < (b - _view_chunk).length_squared()


# ---------- Queries used by the game logic ----------

func terrain_at(cell: Vector2i) -> int:
	if cell.x < 0 or cell.y < 0 or cell.x >= SIZE or cell.y >= SIZE:
		return DEEP
	var ck := _chunk_of_cell(cell)
	var data: Dictionary = _chunk_data(ck)
	var t: PackedByteArray = data["t"]
	return t[(cell.y - ck.y * CHUNK) * CHUNK + (cell.x - ck.x * CHUNK)]


func cell_of(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / TILE), floori(pos.y / TILE))


func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell) * TILE + Vector2(TILE, TILE) * 0.5


func is_land(cell: Vector2i) -> bool:
	var t := terrain_at(cell)
	return t != DEEP and t != WATER


## Whether a creature can stand at `pos`. Gates let people through but not wolves.
func is_walkable(pos: Vector2, wolf: bool = false) -> bool:
	var cell := cell_of(pos)
	if not is_land(cell) and not is_ice(cell):
		return false
	if structures.has(cell):
		var built: String = structures[cell]
		return (built in ["gate", "oil_gate"] and not wolf) or built in ["dock", "spike_trap", "field"]
	if _poi_centers.has(cell):
		return false
	return not prop_type(cell) in SOLID_PROPS


## Phase 14B: whether the survivor can stand at `pos` on `level` (0 the
## ground or a floor, 1 a tower's lookout): inside a building you can walk
## into, its plan decides (walls, furniture, the door); elsewhere, as before.
func player_can_be_at(pos: Vector2, level := 0) -> bool:
	if level == 2:
		return wall_walk_ok(pos)   # (on top of the walls)
	var room: Dictionary = rooms.get(cell_of(pos), {})
	if room.is_empty():
		return level == 0 and is_walkable(pos)
	return Plans.can_stand(room["kind"], Plans.to_local(pos / TILE, room["centre"], room["facing"]), level)


## Wall-walk: whether `cell` is a wall you can walk along the top of.
func is_wall_walk(cell: Vector2i) -> bool:
	return wall_walk.has(cell)


## Wall-walk: how high you stand at `pos` on a wall (NAN off one).
func wall_walk_y(pos: Vector2) -> float:
	var c := cell_of(pos)
	var w = wall_walk.get(c, null)
	if w == null:
		return NAN
	return height_at(cell_center(c)) + float(w.wall_height())


## Wall-walk: where to stand on a wall's tile: the middle of a stone wall's
## top; on a palisade, on its fighting step (at the joint's corner where runs meet).
func wall_waypoint(cell: Vector2i) -> Vector2:
	var w = wall_walk.get(cell, null)
	if w == null or w.kind != "wood_wall":
		return cell_center(cell)
	var arms := _wall_arms(int(w._mask))
	var off := Vector2(0, float(w.step_side.y)) if not arms[1] else (Vector2(float(w.step_side.x), 0) if not arms[0] else Vector2(w.step_side))
	return cell_center(cell) + off * STEP_OFF * TILE


const STEP_OFF := 0.38   # (as enterable_models.gd's)
const WALL_BAND := 0.42  # metres either side of a stone wall's middle you can stand on (its whole top: a palisade's step joins it)


## [has east-west arms, has north-south arms] of a wall's joined sides (a lone
## wall, or a single neighbour, runs on straight, as the pieces are drawn).
static func _wall_arms(mask: int) -> Array:
	var x := (mask & 10) != 0
	var z := (mask & 5) != 0
	if not x and not z:
		x = true
	return [x, z]


## Wall-walk: whether you can stand at `pos` on top of a wall: on a stone
## wall's top (its middle, WALL_BAND either side, along its arms); on a
## palisade, on its fighting step (the side it's on, along its arms).
func wall_walk_ok(pos: Vector2) -> bool:
	var c := cell_of(pos)
	var w = wall_walk.get(c, null)
	if w == null:
		return false
	var l := (pos - cell_center(c)) / TILE   # metres in the tile, -0.5..0.5
	var m := int(w._mask)
	var dirs := []   # the arms: unit steps
	if m & 1: dirs.append(Vector2(0, -1))
	if m & 2: dirs.append(Vector2(1, 0))
	if m & 4: dirs.append(Vector2(0, 1))
	if m & 8: dirs.append(Vector2(-1, 0))
	if dirs.is_empty():
		dirs = [Vector2(1, 0), Vector2(-1, 0)]
	elif dirs.size() == 1:
		dirs.append(-(dirs[0] as Vector2))
	if w.kind != "wood_wall":
		if absf(l.x) <= WALL_BAND and absf(l.y) <= WALL_BAND:
			return true
		for d in dirs:
			var along: float = l.dot(d)
			var across: float = absf(l.dot((d as Vector2).orthogonal()))
			if along >= 0.0 and across <= WALL_BAND:
				return true
		return false
	var q := Vector2(w.step_side)
	var arms := _wall_arms(m)
	for d in dirs:
		var dv: Vector2 = d
		if absf(dv.x) > 0.5:
			# Along x: on the step's side (across from 0.15 to the edge), from the joint corner (or the far edge on a straight run) out.
			var start := q.x * 0.15 if arms[1] else -dv.x * 0.5
			if l.y * q.y >= 0.15 and minf(start, dv.x * 0.5) <= l.x and l.x <= maxf(start, dv.x * 0.5):
				return true
		else:
			var start_z := q.y * 0.15 if arms[0] else -dv.y * 0.5
			if l.x * q.x >= 0.15 and minf(start_z, dv.y * 0.5) <= l.y and l.y <= maxf(start_z, dv.y * 0.5):
				return true
	return false


## Wall-walk: the way along the walls from `from` to `to` (both on walls), as
## the walls' waypoints, ending at `to`; [] if they aren't joined (within 400 tiles).
func wall_route(from: Vector2, to: Vector2) -> Array:
	var a := cell_of(from)
	var b := cell_of(to)
	if not wall_walk.has(a) or not wall_walk.has(b):
		return []
	if a == b:
		return [to]
	var came := {a: a}
	var queue := [a]
	var i := 0
	while i < queue.size() and i < 400:
		var c: Vector2i = queue[i]
		i += 1
		if c == b:
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if wall_walk.has(n) and not came.has(n):
				came[n] = c
				queue.append(n)
	if not came.has(b):
		return []
	var out := [to]
	var c2: Vector2i = came[b]
	while c2 != a:
		out.push_front(wall_waypoint(c2))
		c2 = came[c2]
	return out


## Wall-walk: whether `start` is shut in by walls and gates (its open ground
## runs out within `limit` tiles). `memo` (tile -> bool) carries answers
## between calls (every tile reached shares the answer).
func enclosed(start: Vector2i, memo: Dictionary, limit := 1500) -> bool:
	if str(structures.get(start, "")) in ["wood_wall", "stone_wall", "gate", "oil_gate"]:
		return false
	if memo.has(start):
		return memo[start]
	var seen := {start: true}
	var queue := [start]
	var i := 0
	var shut := true
	while i < queue.size():
		if queue.size() > limit:
			shut = false
			break
		var c: Vector2i = queue[i]
		i += 1
		if memo.has(c):
			shut = memo[c]
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if seen.has(n) or n.x < 0 or n.y < 0 or n.x >= SIZE or n.y >= SIZE:
				continue
			if str(structures.get(n, "")) in ["wood_wall", "stone_wall", "gate", "oil_gate"]:
				continue
			seen[n] = true
			queue.append(n)
	for c in seen:
		memo[c] = shut
	return shut


## Phase 14B: the building you can walk into at `pos`, or {}.
func room_at(pos: Vector2) -> Dictionary:
	return rooms.get(cell_of(pos), {})


## Phase 14B: the height of the floor you stand on at `pos` (`level` 1: a
## lookout), or NAN off any building's floor.
func floor_height(pos: Vector2, level := 0) -> float:
	if level == 2:
		return wall_walk_y(pos)
	var room: Dictionary = rooms.get(cell_of(pos), {})
	if room.is_empty():
		return NAN
	if level == 1:
		return float(room["base"]) + float((Plans.plan(room["kind"]).get("lookout", [0.0]) as Array)[0])
	return float(room["base"]) + Plans.FLOOR_Y


## In winter, lakes and shallow sea freeze over and can be walked on.
func is_ice(cell: Vector2i) -> bool:
	return season == "winter" and terrain_at(cell) == WATER


## Whether a boat can be at `pos`. Rafts keep to shallow water; a galley can
## cross the deep sea. Ice stops both.
func is_sailable(pos: Vector2, deep_ok: bool) -> bool:
	var cell := cell_of(pos)
	if cell.x < 4 or cell.y < 4 or cell.x >= SIZE - 4 or cell.y >= SIZE - 4:
		return false
	var t := terrain_at(cell)
	if t == DEEP:
		return deep_ok
	return t == WATER and season != "winter"


## Which islet a cell is on, or -1.
func islet_at(cell: Vector2i) -> int:
	for i in islets.size():
		var c: Vector2i = islets[i]["cell"]
		if Vector2(cell - c).length() < float(islets[i]["r"]) * 1.3:
			return i
	return -1


func can_build(cell: Vector2i) -> bool:
	return is_land(cell) and not structures.has(cell) and not _poi_cells.has(cell) and prop_type(cell) in BUILD_OVER


func add_structure(cell: Vector2i, kind: String) -> void:
	structures[cell] = kind
	_paths_dirty = village_paths != null
	if roadside != null or rock_scatter != null or forest_floor_on or env_props != null:
		_mark_props_dirty(cell)  # roadside details, rocks, plants and props keep off buildings (5C.4, 5D.1-5D.3)
		for o in [Vector2i(3, 3), Vector2i(-3, -3), Vector2i(3, -3), Vector2i(-3, 3)]:
			_mark_props_dirty(cell + o)  # rocks keep room around buildings, maybe in the next chunk
	_grass_changed(cell)
	if prop_type(cell) != "" and prop_type(cell) != "cleared":
		prop_changes[cell] = {"type": "cleared", "hp": 0, "regrow_day": 0}
		_mark_props_dirty(cell)


func remove_structure(cell: Vector2i) -> void:
	structures.erase(cell)
	_paths_dirty = village_paths != null
	if roadside != null or rock_scatter != null or forest_floor_on or env_props != null:
		_mark_props_dirty(cell)
		for o in [Vector2i(3, 3), Vector2i(-3, -3), Vector2i(3, -3), Vector2i(-3, 3)]:
			_mark_props_dirty(cell + o)
	_grass_changed(cell)


func world_size_px() -> int:
	return SIZE * TILE


## Ground height in metres at a game position.
func height_at(pos: Vector2) -> float:
	var fx := clampf(pos.x / TILE, 0.0, SIZE - 0.001)
	var fz := clampf(pos.y / TILE, 0.0, SIZE - 0.001)
	var ix := floori(fx)
	var iz := floori(fz)
	var ck := _chunk_of_cell(Vector2i(ix, iz))
	var corners := _chunk_corners(ck)
	var lx := ix - ck.x * CHUNK
	var lz := iz - ck.y * CHUNK
	var w := CHUNK + 1
	var tx := fx - ix
	var tz := fz - iz
	var h00 := corners[lz * w + lx]
	var h10 := corners[lz * w + lx + 1]
	var h01 := corners[(lz + 1) * w + lx]
	var h11 := corners[(lz + 1) * w + lx + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


## Converts a game position (pixels on the grid) to a point on the 3D ground.
func to_3d(pos: Vector2) -> Vector3:
	var y := height_at(pos)
	if season == "winter" and y < 0.05 and terrain_at(cell_of(pos)) == WATER:
		y = 0.05  # standing on the ice
	return Vector3(pos.x / TILE, y, pos.y / TILE)


## The prop on a cell as {"type", "hp", "regrow_day"}, or {} if there is none.
func get_prop(cell: Vector2i) -> Dictionary:
	if prop_changes.has(cell):
		return prop_changes[cell]
	if cell.x < 0 or cell.y < 0 or cell.x >= SIZE or cell.y >= SIZE:
		return {}
	var base: Dictionary = _chunk_props(_chunk_of_cell(cell))
	if not base.has(cell):
		return {}
	return {"type": base[cell], "hp": 3, "regrow_day": 0}


func prop_type(cell: Vector2i) -> String:
	return str(get_prop(cell).get("type", ""))


## Returns the closest harvestable prop within `radius` pixels, or NO_CELL.
func find_prop_near(pos: Vector2, radius: float) -> Vector2i:
	var best := NO_CELL
	var best_dist := radius
	var base := cell_of(pos)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var cell := base + Vector2i(dx, dy)
			var kind := prop_type(cell)
			if not kind in HARVESTABLE:
				continue
			var dist := pos.distance_to(cell_center(cell))
			if dist < best_dist:
				best_dist = dist
				best = cell
	return best


## Hits a prop once. Returns the items gained, e.g. {"wood": 1}.
func harvest(cell: Vector2i, day: int) -> Dictionary:
	var prop := get_prop(cell).duplicate()
	if prop.is_empty():
		return {}
	var gained := {}
	match str(prop["type"]):
		"tree":
			gained = {"wood": 1}
			prop["hp"] = int(prop["hp"]) - 1
			if int(prop["hp"]) <= 0:
				prop["type"] = "stump"
		"rock":
			gained = {"stone": 1}
			prop["hp"] = int(prop["hp"]) - 1
			if int(prop["hp"]) <= 0:
				prop["type"] = "rubble"
		"iron_rock":
			gained = {"ore": 1}
			prop["hp"] = int(prop["hp"]) - 1
			if int(prop["hp"]) <= 0:
				prop["type"] = "rubble"
		"gold_rock":
			gained = {"gold": 1}
			prop["hp"] = int(prop["hp"]) - 1
			if int(prop["hp"]) <= 0:
				prop["type"] = "rubble"
		"bush":
			if season == "winter":
				return {}  # nothing grows in winter
			gained = {"berries": 5 if season == "autumn" else 3}
			prop["type"] = "bush_empty"
		_:
			return {}
	if REGROW_DAYS.has(prop["type"]):
		prop["regrow_day"] = day + int(REGROW_DAYS[prop["type"]])
		_mark_props_dirty(cell)
	prop_changes[cell] = prop
	return gained


## MP4: a change the room made (index into CHANGE_TYPES, or -1: back as it grew).
func set_change(cell: Vector2i, type_index: int, hp: int, regrow_day: int) -> void:
	if type_index < 0:
		prop_changes.erase(cell)
	elif type_index < CHANGE_TYPES.size():
		prop_changes[cell] = {"type": CHANGE_TYPES[type_index], "hp": hp, "regrow_day": regrow_day}
	else:
		return
	_mark_props_dirty(cell)
	_grass_changed(cell)


## Felled trees, broken rocks and picked bushes grow back after a few days.
func regrow(day: int) -> void:
	for cell in prop_changes.keys():
		var regrow_day := int(prop_changes[cell].get("regrow_day", 0))
		if regrow_day > 0 and regrow_day <= day:
			prop_changes.erase(cell)
			_mark_props_dirty(cell)


## A random walkable point between min_r and max_r pixels from `origin`,
## or Vector2.INF if none was found.
func random_walkable_near(origin: Vector2, min_r: float, max_r: float, rng: RandomNumberGenerator) -> Vector2:
	for i in 24:
		var angle := rng.randf() * TAU
		var r := rng.randf_range(min_r, max_r)
		var pos := origin + Vector2.from_angle(angle) * r
		if is_walkable(pos):
			return pos
	return Vector2.INF


## Number of seed props in the chunks generated so far (used by tests).
func loaded_prop_count() -> int:
	var count := 0
	for ck in _base_props:
		count += _base_props[ck].size()
	return count


# ---------- Saving ----------

func export_changes() -> Dictionary:
	var out := {}
	for cell in prop_changes:
		var p: Dictionary = prop_changes[cell]
		out["%d,%d" % [cell.x, cell.y]] = [p["type"], int(p["hp"]), int(p["regrow_day"])]
	return out


func import_changes(data: Dictionary) -> void:
	prop_changes.clear()
	for key in data:
		var parts := str(key).split(",")
		var v: Variant = data[key]
		if parts.size() != 2 or typeof(v) != TYPE_ARRAY or v.size() < 3:
			continue
		var kind := str(v[0])
		if not kind in CHANGE_TYPES:
			continue
		prop_changes[Vector2i(parts[0].to_int(), parts[1].to_int())] = {
			"type": kind, "hp": int(v[1]), "regrow_day": int(v[2]),
		}
	_scatter_memo.clear()  # phase 5D.5: a loaded game's felled trees and buildings
	_props_dirty = true


# ---------- Generation ----------

func _chunk_of_cell(cell: Vector2i) -> Vector2i:
	return Vector2i(floori(float(cell.x) / CHUNK), floori(float(cell.y) / CHUNK))


func _chunk_in_bounds(ck: Vector2i) -> bool:
	return ck.x >= 0 and ck.y >= 0 and ck.x * CHUNK < SIZE and ck.y * CHUNK < SIZE


## Terrain type and elevation for one tile, straight from the noise.
func _sample(x: int, z: int) -> Array:
	var half := SIZE * 0.5
	var d := Vector2(x - half, z - half).length() / half
	var big := _continent.get_noise_2d(x, z) * 0.5 + 0.5
	var detail := _noise.get_noise_2d(x, z) * 0.5 + 0.5
	var e := big * 0.55 + detail * 0.45 + 0.3 - d * d * 1.25
	if _islets_on:
		for islet in islets:
			var c: Vector2i = islet["cell"]
			var r: float = islet["r"]
			var dist := Vector2(x - c.x, z - c.y).length()
			if dist < r * 1.3:
				e = maxf(e, 0.06 + 0.95 * (1.0 - (dist / r) * (dist / r)) + (detail - 0.5) * 0.25)
	var t := GRASS
	if d > 0.97 or e < 0.12:
		t = DEEP
	elif e < 0.26:
		t = WATER
	elif e < 0.32:
		t = SAND
	elif e > 0.9:
		t = ROCK
	elif _moisture.get_noise_2d(x, z) > 0.05:
		t = FOREST
	return [t, e]


func _chunk_data(ck: Vector2i) -> Dictionary:
	if _data.has(ck):
		return _data[ck]
	var t := PackedByteArray()
	t.resize(CHUNK * CHUNK)
	var e := PackedFloat32Array()
	e.resize(CHUNK * CHUNK)
	for lz in CHUNK:
		for lx in CHUNK:
			var s := _sample(ck.x * CHUNK + lx, ck.y * CHUNK + lz)
			t[lz * CHUNK + lx] = s[0]
			e[lz * CHUNK + lx] = s[1]
	var data := {"t": t, "e": e}
	_data[ck] = data
	return data


func _tile_height(x: int, z: int) -> float:
	if x < 0 or z < 0 or x >= SIZE or z >= SIZE:
		return -3.0
	var ck := Vector2i(x / CHUNK, z / CHUNK)
	var data: Dictionary = _chunk_data(ck)
	var i := (z - ck.y * CHUNK) * CHUNK + (x - ck.x * CHUNK)
	return _height_for(data["t"][i], data["e"][i])


## Ground height in metres for a terrain type and elevation: rolling hills,
## with rocky peaks rising well above them.
static func _height_for(t: int, e: float) -> float:
	if t == DEEP:
		return -3.0
	if t == WATER:
		return -1.0
	if t == SAND:
		return 0.1 + (e - 0.26) * 1.5
	if t == ROCK:
		return minf(2.2 + (e - 0.9) * 14.0, 7.5)
	return 0.3 + (e - 0.32) * 3.4


## Heights live on tile corners, averaged from the four tiles around each
## corner, plus a little noise so the land isn't perfectly smooth.
func _chunk_corners(ck: Vector2i) -> PackedFloat32Array:
	if _corners.has(ck):
		return _corners[ck]
	var w := CHUNK + 1
	# Each tile touches four corners: look its height up once, not four times.
	# Tiles run from one before the chunk to one after it (CHUNK + 2 a side).
	var tw := CHUNK + 2
	var tiles := PackedFloat64Array()
	tiles.resize(tw * tw)
	for tz in tw:
		for tx in tw:
			tiles[tz * tw + tx] = _tile_height(ck.x * CHUNK - 1 + tx, ck.y * CHUNK - 1 + tz)
	var corners := PackedFloat32Array()
	corners.resize(w * w)
	for cz in w:
		for cx in w:
			var x := ck.x * CHUNK + cx
			var z := ck.y * CHUNK + cz
			var t := cz * tw + cx  # the tile up and to the left of this corner
			var h := (tiles[t] + tiles[t + 1]
				+ tiles[t + tw] + tiles[t + tw + 1]) / 4.0
			h += _detail.get_noise_2d(x, z) * 0.28 * clampf(h * 2.0, 0.0, 1.0)
			corners[cz * w + cx] = h
	_corners[ck] = corners
	return corners


## The height of any tile corner on the island, across chunk borders.
func _corner_height(gx: int, gz: int) -> float:
	gx = clampi(gx, 0, SIZE)
	gz = clampi(gz, 0, SIZE)
	var ck := Vector2i(mini(gx / CHUNK, CHUNKS - 1), mini(gz / CHUNK, CHUNKS - 1))
	var corners := _chunk_corners(ck)
	return corners[(gz - ck.y * CHUNK) * (CHUNK + 1) + (gx - ck.x * CHUNK)]


## The blend weights for the four terrain types around a corner (see _corner_blend).
static func _blend_of(types: Array) -> Color:
	var c := Color(0, 0, 0, 1)
	for t in types:
		if t == SAND or t == WATER or t == DEEP:
			c.r += 0.25
		elif t == FOREST:
			c.g += 0.25
		elif t == ROCK:
			c.b += 0.25
	return c


## How much sand, forest floor and rock meet at a corner, for the terrain shader.
func _corner_blend(gx: int, gz: int) -> Color:
	var c := Color(0, 0, 0, 1)
	for o in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
		var t := terrain_at(Vector2i(gx, gz) + o)
		if t == SAND or t == WATER or t == DEEP:
			c.r += 0.25
		elif t == FOREST:
			c.g += 0.25
		elif t == ROCK:
			c.b += 0.25
	return c


## Phase 5C.2: draws the footpaths between the player's buildings into the
## road mask the terrain shader reads, and keeps grass off them.
func _rebuild_village_paths() -> void:
	_paths_dirty = false
	_paths_timer = 0.0
	if village_paths == null or roads == null:
		return
	_scatter_memo.clear()  # phase 5D.5: the paths changed, so may what lies beside them
	var old_links: Array = village_paths.links.duplicate()
	var old_road: PackedVector2Array = village_paths.base_road
	_path_mask = village_paths.build(self, roads.mask)
	if village_paths.base_road.size() >= 2:
		_clear_along(village_paths.base_road, roads.ROAD_HALF)
	if _road_tex != null:
		var img: Image = _path_mask.duplicate()
		img.generate_mipmaps()
		_road_tex.update(img)
	# Grass along the old and the new paths is gathered again.
	var changed := {}
	for l in old_links + village_paths.links:
		for t in 9:
			var q: Vector2 = (l[0] as Vector2).lerp(l[1], t / 8.0)
			changed[_chunk_of_cell(Vector2i(q))] = true
	for q in old_road + village_paths.base_road:   # (the road from your base too)
		changed[_chunk_of_cell(Vector2i(q))] = true
	for ck in changed:
		_grass_changed(ck * CHUNK)


## How much footpath, road or trail is on a tile (0-1): the roads plus the
## village paths (phase 5C.2). For grass only; props go by road_at().
func path_at(cell: Vector2i) -> float:
	if _path_mask == null:
		return road_at(cell)
	if cell.x < 0 or cell.y < 0 or cell.x >= SIZE or cell.y >= SIZE:
		return 0.0
	return _path_mask.get_pixel(cell.x, cell.y).r


## How much road or trail is on a tile (0-1); 0 with ?roads=0 (phase 5C.1).
func road_at(cell: Vector2i) -> float:
	return roads.at(cell) if roads != null else 0.0


func _chunk_props(ck: Vector2i) -> Dictionary:
	if _base_props.has(ck):
		return _base_props[ck]
	var props := {}
	var data: Dictionary = _chunk_data(ck)
	var types: PackedByteArray = data["t"]
	for lz in CHUNK:
		for lx in CHUNK:
			var cell := Vector2i(ck.x * CHUNK + lx, ck.y * CHUNK + lz)
			if cell.distance_to(spawn_cell) < 3.0 or _poi_cells.has(cell):
				continue
			if roads != null and roads.at(cell) > 0.3:
				continue  # nothing grows on a road or trail (phase 5C.1)
			var roll := _hash01(cell.x, cell.y, 7)
			var kind := ""
			var on_islet := not islets.is_empty() and islet_at(cell) >= 0
			if on_islet and (types[lz * CHUNK + lx] == ROCK or types[lz * CHUNK + lx] == GRASS):
				# The islets hold the island's richest ore: gold, and plenty of iron.
				if roll < 0.045:
					props[cell] = "gold_rock"
					continue
				if roll < 0.09:
					props[cell] = "iron_rock"
					continue
			match types[lz * CHUNK + lx]:
				FOREST:
					if roll < 0.3:
						kind = "tree"
					elif roll < 0.33:
						kind = "bush"
				GRASS:
					if roll < 0.03:
						kind = "tree"
					elif roll < 0.055:
						kind = "bush"
					elif roll < 0.065:
						kind = "rock"
					elif roll < 0.067:
						kind = "iron_rock"
				ROCK:
					if roll < 0.035:
						kind = "iron_rock"
					elif roll < 0.2:
						kind = "rock"
				SAND:
					if roll < 0.012:
						kind = "rock"
			if kind == "tree" and roads != null and _road_near(cell, TREE_ROAD_CLEAR):
				continue   # (no tree's crown over a road: trees keep back from them)
			if kind == "tree" and _hash01(cell.x, cell.y, TREE_THIN_SALT) >= TREE_KEEP:
				continue   # (PE1: about half the trees, chosen by the tile itself: the same every time, for everyone)
			if kind != "":
				props[cell] = kind
	_base_props[ck] = props
	return props


## Trees keep this many tiles back from a road's edge, so no crown hangs over it.
const TREE_ROAD_CLEAR := 2

## PE1 (PE1_STEP1_TREE_DENSITY_REPORT.md): the share of tree tiles that keep their
## tree. Each tile decides with its own hash (TREE_THIN_SALT, used for nothing else),
## after the ground's own roll, so bushes, rocks and ore are exactly where they were,
## and a seed always gives the same trees. The room server has the same island in
## server/src/world_table.js (made from this by tools/export_world_table.gd).
const TREE_KEEP := 0.5
const TREE_THIN_SALT := 211


## Whether a road or trail is within `r` tiles of `cell`.
func _road_near(cell: Vector2i, r: int) -> bool:
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dz * dz <= r * r and roads.at(cell + Vector2i(dx, dz)) > 0.3:
				return true
	return false


## The road from your base: what grows on it, and trees beside it whose crowns
## would hang over it, are cleared (as felled: kept in the save like any other
## change). Ore stays. The island's own roads never had any (_chunk_props).
func _clear_along(pts: PackedVector2Array, half: float) -> void:
	var done := {}
	var reach := half + float(TREE_ROAD_CLEAR) + 0.5   # (from the soft edge)
	for k in pts.size() - 1:
		var p: Vector2 = pts[k]
		var q: Vector2 = pts[k + 1]
		var seg := q - p
		var len2 := maxf(seg.length_squared(), 1e-6)
		for z in range(floori(minf(p.y, q.y) - reach), ceili(maxf(p.y, q.y) + reach) + 1):
			for x in range(floori(minf(p.x, q.x) - reach), ceili(maxf(p.x, q.x) + reach) + 1):
				var cell := Vector2i(x, z)
				if done.has(cell):
					continue
				var c := Vector2(x + 0.5, z + 0.5)
				var d := c.distance_to(p + seg * clampf((c - p).dot(seg) / len2, 0.0, 1.0))
				if d > reach:
					continue
				done[cell] = true
				var kind := prop_type(cell)
				var on_road := d <= half + 1.0   # (its soft edge too)
				if (kind == "tree" or (on_road and kind in ["rock", "bush", "bush_empty", "stump", "rubble"])) and not structures.has(cell):
					prop_changes[cell] = {"type": "cleared", "hp": 0, "regrow_day": 0}
					_mark_props_dirty(cell)
					_grass_changed(cell)


func _find_spawn() -> void:
	# The grass tile closest to the middle of the island.
	var center := Vector2i(SIZE / 2, SIZE / 2)
	spawn_cell = center
	for r in range(0, 200):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var cell := center + Vector2i(dx, dz)
				if terrain_at(cell) == GRASS:
					spawn_cell = cell
					return


# ---------- 3D building ----------

func _build_chunk_mesh(ck: Vector2i) -> void:
	# One smooth surface per chunk: shared corners, smooth normals, and blend
	# weights for the terrain shader. Open sea is left to the seabed plane.
	var corners := _chunk_corners(ck)
	var mi := MeshInstance3D.new()
	mi.name = "Terrain_%d_%d" % [ck.x, ck.y]
	add_child(mi)
	_meshes[ck] = mi
	var any_land := false
	for h in corners:
		if h > -2.7:
			any_land = true
			break
	if not any_land:
		return
	var arrays := _terrain_arrays(ck, corners)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mi.mesh = mesh
	mi.material_override = _terrain_mat
	_build_ice(ck, mi)


## The terrain mesh data for one chunk: one smooth surface with shared corners,
## smooth normals, and blend weights for the terrain shader.
func _terrain_arrays(ck: Vector2i, corners: PackedFloat32Array) -> Array:
	var w := CHUNK + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(w * w)
	normals.resize(w * w)
	colors.resize(w * w)
	# Corner heights with a one-corner border from the neighbouring chunks (for
	# the normals), and the terrain under every corner (for the blend weights),
	# each looked up once rather than four times per vertex.
	var ew := w + 2
	var near := PackedFloat32Array()
	near.resize(ew * ew)
	for ez in ew:
		for ex in ew:
			var cx := ex - 1
			var cz := ez - 1
			if cx >= 0 and cz >= 0 and cx < w and cz < w:
				near[ez * ew + ex] = corners[cz * w + cx]
			else:
				near[ez * ew + ex] = _corner_height(ck.x * CHUNK + cx, ck.y * CHUNK + cz)
	var tw := CHUNK + 2
	var kinds := PackedByteArray()
	kinds.resize(tw * tw)
	for tz in tw:
		for tx in tw:
			kinds[tz * tw + tx] = terrain_at(Vector2i(ck.x * CHUNK - 1 + tx, ck.y * CHUNK - 1 + tz))
	for cz in w:
		for cx in w:
			var gx := ck.x * CHUNK + cx
			var gz := ck.y * CHUNK + cz
			var i := cz * w + cx
			verts[i] = Vector3(gx, corners[i], gz)
			var e := (cz + 1) * ew + (cx + 1)
			normals[i] = Vector3(near[e - 1] - near[e + 1], 2.0, near[e - ew] - near[e + ew]).normalized()
			var t := cz * tw + cx  # the tile up and to the left of this corner
			colors[i] = _blend_of([kinds[t], kinds[t + 1], kinds[t + tw], kinds[t + tw + 1]])
	var indices := PackedInt32Array()
	indices.resize(CHUNK * CHUNK * 6)
	var k := 0
	for z in CHUNK:
		for x in CHUNK:
			var a := z * w + x
			indices[k] = a
			indices[k + 1] = a + 1
			indices[k + 2] = a + w + 1
			indices[k + 3] = a
			indices[k + 4] = a + w + 1
			indices[k + 5] = a + w
			k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## A sheet of ice over the shallow water in a chunk, shown in winter.
func _build_ice(ck: Vector2i, parent: Node3D) -> void:
	if water_detail:
		_build_ice_smooth(ck, parent)
		return
	var verts := PackedVector3Array()
	for lz in CHUNK:
		for lx in CHUNK:
			var x := ck.x * CHUNK + lx
			var z := ck.y * CHUNK + lz
			if terrain_at(Vector2i(x, z)) != WATER:
				continue
			var y := 0.04
			verts.append_array(PackedVector3Array([Vector3(x, y, z), Vector3(x + 1, y, z), Vector3(x + 1, y, z + 1),
				Vector3(x, y, z), Vector3(x + 1, y, z + 1), Vector3(x, y, z + 1)]))
	if verts.is_empty():
		return
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var ice := MeshInstance3D.new()
	ice.name = "Ice"
	ice.mesh = mesh
	ice.material_override = _ice_mat
	ice.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ice.visible = season == "winter"
	parent.add_child(ice)


## Phase 5B.1 (GRAPHICS_PHASE_5B1_WATER_SURFACE.md): the winter ice drawn
## without the square tile edges. Only the look: where the ice is for walking
## and sailing (is_ice, is_sailable, to_3d) is still the frozen tiles.
## The sheet also covers the land tiles next to the ice, under the ground, so
## the ground cuts it off along the real, smooth shoreline. Towards open
## (unfrozen) deep water it fades out: each corner of the grid carries how
## much ice is there (none where a deep-water tile touches it), and ice.gdshader
## cuts the edge where that fades, broken up by noise, so it is a ragged ice
## edge rather than steps.
func _build_ice_smooth(ck: Vector2i, parent: Node3D) -> void:
	# The terrain types in and around the chunk, two tiles beyond each side.
	var pad := 2
	var span := CHUNK + pad * 2
	var types := PackedByteArray()
	types.resize(span * span)
	var any_water := false
	for z in span:
		for x in span:
			var t := terrain_at(Vector2i(ck.x * CHUNK + x - pad, ck.y * CHUNK + z - pad))
			types[z * span + x] = t
			any_water = any_water or t == WATER
	if not any_water:
		return
	# How much ice at each grid corner: none unless a frozen tile touches it;
	# towards deep water, the share of non-deep tiles in the 4×4 tiles around
	# it, so the edge against open water is a smooth curve, not tile steps.
	# The ice also reaches over low ground beside frozen tiles (ground still
	# under the ice there), so it meets the shore wherever the ground rises.
	var w := CHUNK + 1
	var heights := _chunk_corners(ck)
	var ice := PackedFloat32Array()
	ice.resize(w * w)
	var any := false
	for lz in w:
		for lx in w:
			var cx := lx + pad
			var cz := lz + pad
			var water := false
			for c in [Vector2i(cx - 1, cz - 1), Vector2i(cx, cz - 1), Vector2i(cx - 1, cz), Vector2i(cx, cz)]:
				water = water or types[c.y * span + c.x] == WATER
			var open := 0
			var near_water := false
			for dz in range(-2, 2):
				for dx in range(-2, 2):
					var t2 := types[(cz + dz) * span + cx + dx]
					if t2 != DEEP:
						open += 1
					near_water = near_water or t2 == WATER
			if not water and not (near_water and heights[lz * w + lx] < 0.12):
				continue
			var v := clampf((open - 4.0) / 10.0, 0.0, 1.0)
			ice[lz * w + lx] = v
			any = any or v > 0.0
	if not any:
		return
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var y := 0.04
	for lz in CHUNK:
		for lx in CHUNK:
			var a00 := ice[lz * w + lx]
			var a10 := ice[lz * w + lx + 1]
			var a01 := ice[(lz + 1) * w + lx]
			var a11 := ice[(lz + 1) * w + lx + 1]
			if a00 + a10 + a01 + a11 == 0.0:
				continue
			var x := float(ck.x * CHUNK + lx)
			var z := float(ck.y * CHUNK + lz)
			verts.append_array(PackedVector3Array([Vector3(x, y, z), Vector3(x + 1, y, z), Vector3(x + 1, y, z + 1),
				Vector3(x, y, z), Vector3(x + 1, y, z + 1), Vector3(x, y, z + 1)]))
			colors.append_array(PackedColorArray([Color(1, 1, 1, a00), Color(1, 1, 1, a10), Color(1, 1, 1, a11),
				Color(1, 1, 1, a00), Color(1, 1, 1, a11), Color(1, 1, 1, a01)]))
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "Ice"
	mi.mesh = mesh
	mi.material_override = _ice_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = season == "winter"
	parent.add_child(mi)


## Whether the phase 5B.3 water depth effects are on (see water_depth).
func _depth_effects() -> bool:
	return water_depth and water_detail and terrain_detail


## Whether the phase 5B.2 shoreline effects are on (see shore_fx).
func _shore_effects() -> bool:
	return shore_fx and water_detail and terrain_detail


func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(640, 640)
	plane.subdivide_width = 96
	plane.subdivide_depth = 96
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/water.gdshader")
	if water_detail and ResourceLoader.exists("res://shaders/water_detail.gdshader"):
		mat.shader = load("res://shaders/water_detail.gdshader")
		mat.set_shader_parameter("ripples", load("res://textures/water/ripples_normal.png"))
		mat.set_shader_parameter("depth_mode", 1.0 if _depth_effects() else 0.0)
		mat.set_shader_parameter("shore", 1.0 if _shore_effects() else 0.0)
	_water = MeshInstance3D.new()
	_water.name = "Water"
	_water.mesh = plane
	_water.material_override = mat
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water)

	# Dark seabed under the open sea.
	var bed_plane := PlaneMesh.new()
	bed_plane.size = Vector2(640, 640)
	var bed_mat := StandardMaterial3D.new()
	bed_mat.albedo_color = Color("1b3540")
	if _depth_effects():
		# The colour the terrain shader gives sand three metres down (phase 5B.3),
		# so the open-sea floor and the deep ground next to it match.
		bed_mat.albedo_color = DEEP_FLOOR
	bed_mat.roughness = 1.0
	_bed = MeshInstance3D.new()
	_bed.mesh = bed_plane
	_bed.material_override = bed_mat
	if render_opt:
		# Phase 5E.1: a flat floor three metres down, under everything: its
		# shadow never falls on anything.
		_bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_bed)


func _part(mesh: Mesh, color: Color, offset: Vector3, size: Vector3 = Vector3.ONE, sway: float = 0.0) -> Dictionary:
	return {"mesh": mesh, "color": color, "offset": offset, "scale": size, "sway": sway}


func _prop_parts() -> Dictionary:
	var berry := _sphere(0.07, 4, 6)
	var bark := Color("4f3a28")
	return {
		# A tall pine in tiers of needles.
		"tree_pine": [
			_part(_cylinder(0.1, 0.22, 3.4, 8), bark, Vector3(0, 1.7, 0)),
			_part(_cylinder(0.08, 1.55, 2.3, 11), Color("23402a"), Vector3(0, 2.1, 0), Vector3.ONE, 0.03),
			_part(_cylinder(0.06, 1.25, 2.0, 11), Color("2a4a30"), Vector3(0, 3.1, 0), Vector3.ONE, 0.04),
			_part(_cylinder(0.04, 0.95, 1.7, 10), Color("315636"), Vector3(0, 4.0, 0), Vector3.ONE, 0.05),
			_part(_cylinder(0.0, 0.6, 1.5, 9), Color("3a613c"), Vector3(0, 4.9, 0), Vector3.ONE, 0.06),
		],
		# A broad-leaved tree with a rounded, lumpy crown.
		"tree_oak": [
			_part(_cylinder(0.16, 0.3, 2.8, 8), Color("5a4430"), Vector3(0, 1.4, 0)),
			_part(_sphere(1.45, 6, 10), Color("34482a"), Vector3(0, 3.5, 0), Vector3(1.0, 0.85, 1.0), 0.05),
			_part(_sphere(1.1, 6, 10), Color("3e552e"), Vector3(0.95, 3.15, 0.35), Vector3(1.0, 0.85, 1.0), 0.06),
			_part(_sphere(1.05, 6, 10), Color("2f4226"), Vector3(-0.85, 3.25, -0.4), Vector3(1.0, 0.85, 1.0), 0.06),
			_part(_sphere(0.95, 6, 10), Color("4a6133"), Vector3(0.2, 4.2, -0.45), Vector3(1.0, 0.85, 1.0), 0.07),
			_part(_sphere(0.85, 6, 10), Color("3b522c"), Vector3(-0.35, 3.95, 0.75), Vector3(1.0, 0.85, 1.0), 0.07),
		],
		"stump": [
			_part(_cylinder(0.22, 0.3, 0.42, 9), bark, Vector3(0, 0.2, 0)),
			_part(_cylinder(0.2, 0.2, 0.02, 9), Color("b89466"), Vector3(0, 0.42, 0)),
		],
		"rock": [
			_part(_sphere(0.75, 5, 9), Color("7d7a72"), Vector3(0, 0.12, 0), Vector3(1.25, 0.62, 1.0)),
			_part(_sphere(0.42, 5, 8), Color("8f8b82"), Vector3(0.55, 0.12, 0.35), Vector3(1.0, 0.7, 1.1)),
			_part(_sphere(0.3, 4, 7), Color("6c6a64"), Vector3(-0.5, 0.06, -0.35), Vector3(1.1, 0.6, 1.0)),
		],
		"iron_rock": [
			_part(_sphere(0.75, 5, 9), Color("6b6058"), Vector3(0, 0.14, 0), Vector3(1.2, 0.68, 1.0)),
			_part(_sphere(0.17, 4, 6), Color("a4532a"), Vector3(0.38, 0.5, 0.25)),
			_part(_sphere(0.14, 4, 6), Color("b9612e"), Vector3(-0.35, 0.44, -0.12)),
			_part(_sphere(0.12, 4, 6), Color("944822"), Vector3(0.05, 0.6, -0.36)),
		],
		"gold_rock": [
			_part(_sphere(0.72, 5, 9), Color("5f5a55"), Vector3(0, 0.14, 0), Vector3(1.2, 0.7, 1.0)),
			_part(_sphere(0.16, 4, 6), Color("e0b43c"), Vector3(0.36, 0.5, 0.22)),
			_part(_sphere(0.13, 4, 6), Color("f0c850"), Vector3(-0.32, 0.46, -0.1)),
			_part(_sphere(0.11, 4, 6), Color("d4a434"), Vector3(0.05, 0.62, -0.34)),
		],
		"rubble": [
			_part(_sphere(0.16, 4, 6), Color("7d7a72"), Vector3(0.18, 0.04, 0.05)),
			_part(_sphere(0.12, 4, 6), Color("8f8b82"), Vector3(-0.18, 0.03, -0.12)),
			_part(_sphere(0.1, 4, 6), Color("6c6a64"), Vector3(0.0, 0.03, 0.24)),
		],
		"bush": [
			_part(_sphere(0.5, 5, 9), Color("355a2a"), Vector3(0, 0.34, 0), Vector3(1.0, 0.8, 1.0), 0.03),
			_part(_sphere(0.36, 5, 8), Color("3f6630"), Vector3(0.38, 0.28, 0.2), Vector3(1.0, 0.8, 1.0), 0.03),
			_part(_sphere(0.32, 5, 8), Color("2f5126"), Vector3(-0.32, 0.26, -0.22), Vector3(1.0, 0.8, 1.0), 0.03),
			_part(berry, Color("b8263c"), Vector3(0.3, 0.55, 0.15)),
			_part(berry, Color("c42a40"), Vector3(-0.22, 0.6, 0.25)),
			_part(berry, Color("a8233a"), Vector3(0.05, 0.7, -0.28)),
			_part(berry, Color("c42a40"), Vector3(-0.4, 0.42, -0.1)),
		],
		"bush_empty": [
			_part(_sphere(0.45, 5, 9), Color("4c6a3a"), Vector3(0, 0.3, 0), Vector3(1.0, 0.75, 1.0), 0.03),
			_part(_sphere(0.3, 5, 8), Color("557040"), Vector3(0.3, 0.24, 0.2), Vector3(1.0, 0.75, 1.0), 0.03),
		],
		# Phase 5C.4 (GRAPHICS_PHASE_5C4_ROADSIDE_DETAILS.md): roadside details,
		# small and low-poly, in muted earth and stone colours.
		"rs_pebbles": [
			_part(_sphere(0.09, 3, 5), Color("5e584d"), Vector3(0.0, 0.02, 0.0), Vector3(1.0, 0.55, 0.8)),
			_part(_sphere(0.07, 3, 5), Color("544e44"), Vector3(0.16, 0.01, 0.07), Vector3(1.0, 0.6, 0.9)),
			_part(_sphere(0.06, 3, 5), Color("666054"), Vector3(-0.12, 0.01, 0.12), Vector3(0.9, 0.6, 1.0)),
			_part(_sphere(0.05, 3, 5), Color("4a443b"), Vector3(0.05, 0.01, -0.15), Vector3(1.0, 0.6, 1.0)),
			_part(_sphere(0.045, 3, 5), Color("5a5347"), Vector3(-0.2, 0.0, -0.05), Vector3(1.0, 0.55, 1.0)),
		],
		"rs_rock": [
			_part(_sphere(0.24, 4, 6), Color("5b554a"), Vector3(0, 0.06, 0), Vector3(1.0, 0.55, 0.85)),
			_part(_sphere(0.12, 3, 5), Color("514b41"), Vector3(0.26, 0.02, 0.1), Vector3(1.0, 0.6, 0.9)),
		],
		"rs_flowers": [
			_part(_sphere(0.13, 3, 6), Color("4a6a30"), Vector3(0, 0.05, 0), Vector3(1.0, 0.5, 1.0), 0.04),
			_part(_cylinder(0.006, 0.01, 0.26, 3), Color("4d6d2e"), Vector3(0.05, 0.13, 0.02), Vector3.ONE, 0.05),
			_part(_cylinder(0.006, 0.01, 0.22, 3), Color("4d6d2e"), Vector3(-0.06, 0.11, 0.04), Vector3.ONE, 0.05),
			_part(_cylinder(0.006, 0.01, 0.3, 3), Color("4d6d2e"), Vector3(0.0, 0.15, -0.07), Vector3.ONE, 0.05),
			_part(_sphere(0.05, 3, 5), Color("f2ead0"), Vector3(0.05, 0.27, 0.02)),
			_part(_sphere(0.048, 3, 5), Color("e8c23a"), Vector3(-0.06, 0.23, 0.04)),
			_part(_sphere(0.05, 3, 5), Color("9b6fc4"), Vector3(0.0, 0.31, -0.07)),
		],
		"rs_branch": [
			_part(BoxMesh.new(), Color("4a3826"), Vector3(0, 0.03, 0), Vector3(1.1, 0.05, 0.05)),
			_part(BoxMesh.new(), Color("53402b"), Vector3(0.25, 0.03, 0.12), Vector3(0.45, 0.035, 0.035)),
			_part(BoxMesh.new(), Color("3f3021"), Vector3(-0.2, 0.025, -0.1), Vector3(0.35, 0.03, 0.03)),
		],
		"rs_log": [
			_part(BoxMesh.new(), Color("4f3a28"), Vector3(0, 0.11, 0), Vector3(1.0, 0.2, 0.22)),
			_part(BoxMesh.new(), Color("45331f"), Vector3(0, 0.2, 0), Vector3(0.96, 0.05, 0.16)),
			_part(BoxMesh.new(), Color("8a7152"), Vector3(0.505, 0.11, 0), Vector3(0.02, 0.17, 0.18)),
			_part(BoxMesh.new(), Color("8a7152"), Vector3(-0.505, 0.11, 0), Vector3(0.02, 0.17, 0.18)),
		],
		"rs_post": [
			_part(BoxMesh.new(), Color("5a4530"), Vector3(0, 0.42, 0), Vector3(0.12, 0.85, 0.12)),
			_part(BoxMesh.new(), Color("4b3a28"), Vector3(0, 0.86, 0), Vector3(0.15, 0.05, 0.15)),
		],
		"rs_cairn": [
			_part(_sphere(0.2, 3, 6), Color("605a4f"), Vector3(0, 0.08, 0), Vector3(1.0, 0.45, 0.9)),
			_part(_sphere(0.15, 3, 6), Color("554f45"), Vector3(0.02, 0.22, 0.0), Vector3(1.0, 0.5, 0.9)),
			_part(_sphere(0.11, 3, 5), Color("676155"), Vector3(-0.01, 0.33, 0.01), Vector3(1.0, 0.55, 0.9)),
			_part(_sphere(0.07, 3, 5), Color("5b554a"), Vector3(0.0, 0.42, 0.0), Vector3(1.0, 0.6, 1.0)),
		],
		"rs_stonework": [
			_part(BoxMesh.new(), Color("625d54"), Vector3(-0.45, 0.14, 0), Vector3(0.5, 0.28, 0.34)),
			_part(BoxMesh.new(), Color("57534b"), Vector3(0.08, 0.13, 0.02), Vector3(0.48, 0.26, 0.32)),
			_part(BoxMesh.new(), Color("6a655b"), Vector3(-0.2, 0.39, 0.0), Vector3(0.44, 0.24, 0.3)),
			_part(BoxMesh.new(), Color("524e47"), Vector3(0.55, 0.1, 0.08), Vector3(0.34, 0.2, 0.28)),
			_part(BoxMesh.new(), Color("5a6050"), Vector3(0.62, 0.04, -0.35), Vector3(0.3, 0.08, 0.26)),
		],
		"rs_signpost": [
			_part(BoxMesh.new(), Color("5a4530"), Vector3(0, 0.8, 0), Vector3(0.1, 1.6, 0.1)),
			_part(BoxMesh.new(), Color("8b7352"), Vector3(0.3, 1.36, 0.0), Vector3(0.62, 0.17, 0.05)),
			_part(BoxMesh.new(), Color("7d6646"), Vector3(0.04, 1.1, -0.27), Vector3(0.05, 0.16, 0.56)),   # the other way
			_part(BoxMesh.new(), Color("4b3a28"), Vector3(0, 1.62, 0), Vector3(0.13, 0.04, 0.13)),
		],
	}


## Sets up how each prop type is drawn: its layers and their shared materials,
## and the grass. The props themselves are built per chunk (_build_prop_chunk).
func _build_prop_layers() -> void:
	if _props_root:
		_props_root.queue_free()
	_prop_chunks.clear()
	_prop_queue.clear()
	_dirty_prop_chunks.clear()
	_props_root = Node3D.new()
	_props_root.name = "Props"
	add_child(_props_root)
	_prop_defs.clear()
	var parts := _prop_parts()
	var foliage_shader := preload("res://shaders/foliage.gdshader")
	var bark := StandardMaterial3D.new()  # one material for everything that doesn't sway
	bark.vertex_color_use_as_albedo = true
	bark.vertex_color_is_srgb = true
	bark.roughness = 0.95
	var leaves_by_sway := {}
	for kind in DRAW_TYPES:
		var layers := []
		var by_key := {}
		for p in parts[kind]:
			var sway := float(p["sway"])
			var key := "%d:%s" % [(p["mesh"] as Mesh).get_instance_id(), sway]
			if by_key.has(key):
				by_key[key]["parts"].append(p)  # same mesh, same material: one layer
				continue
			var mat: Material = bark
			if sway > 0.0:
				if not leaves_by_sway.has(sway):
					var leaves := ShaderMaterial.new()
					leaves.shader = foliage_shader
					leaves.set_shader_parameter("sway", sway)
					leaves_by_sway[sway] = leaves
				mat = leaves_by_sway[sway]
			var layer := {"parts": [p], "material": mat, "mesh": p["mesh"], "sway": sway}
			by_key[key] = layer
			layers.append(layer)
		_prop_defs[kind] = layers
	_merged_props.clear()
	var rigid_mat := ShaderMaterial.new()
	rigid_mat.shader = preload("res://shaders/prop_rigid.gdshader")
	var leaf_mat := ShaderMaterial.new()
	leaf_mat.shader = preload("res://shaders/prop_leaves.gdshader")
	for kind in DRAW_TYPES:
		_merged_props[kind] = _merge_parts(kind, parts[kind], rigid_mat, leaf_mat)
	# Phase 5E.2: the same trees and bushes with fewer sides, for far shadows.
	_lod_parts.clear()
	for kind in ["tree_pine", "tree_oak", "bush", "bush_empty"]:
		_lod_parts[kind] = _fewer_sides(parts[kind])
	if nature_models:
		_use_nature_models()
	# Phase 5D.2: ferns and ground cover, on the props' two shared materials.
	ground_veg = null
	if forest_floor_on:
		var veg = load("res://scripts/veg_meshes.gd").new()
		veg.build(rigid_mat, leaf_mat)
		for vk in veg.meshes:
			_merged_props[vk] = veg.meshes[vk]
			_prop_defs[vk] = []
		ground_veg = load("res://scripts/ground_veg.gd").new()
	# (The scatter batches are built below, once every kind's mesh is ready.)
	# Phase 5D.1: the rock meshes, one shared material.
	rock_meshes = null
	rock_scatter = null
	if rocks_on:
		rock_meshes = load("res://scripts/rock_meshes.gd").new()
		rock_meshes.build()
		rock_scatter = load("res://scripts/rock_scatter.gd").new()
		var rmat := ShaderMaterial.new()
		rmat.shader = load("res://shaders/prop_rock.gdshader")
		rmat.set_shader_parameter("albedo", load("res://models/nature/rock.png"))
		for rk in rock_meshes.meshes:
			var rmesh: ArrayMesh = rock_meshes.meshes[rk]
			rmesh.surface_set_material(0, rmat)
			_merged_props[rk] = rmesh
			_prop_defs[rk] = []
	# Phase 5D.3: abandoned props (the props' rigid material) and ruins (the
	# shared rock material).
	env_props = null
	if env_props_on:
		var env = load("res://scripts/env_meshes.gd").new()
		env.build()
		var stone_mat: Material = null
		if _merged_props.has("rk_boulder_a"):
			stone_mat = (_merged_props["rk_boulder_a"] as ArrayMesh).surface_get_material(0)
		if stone_mat == null:
			var smat := ShaderMaterial.new()
			smat.shader = load("res://shaders/prop_rock.gdshader")
			smat.set_shader_parameter("albedo", load("res://models/nature/rock.png"))
			stone_mat = smat
		# Wood grain on the wooden props (the village kit's wood trim, already in the game).
		var wood_mat := ShaderMaterial.new()
		wood_mat.shader = load("res://shaders/prop_wood.gdshader")
		wood_mat.set_shader_parameter("wood_tex", load("res://models/village/village_textures.png"))
		for ek in env.meshes:
			var emesh: ArrayMesh = env.meshes[ek]
			emesh.surface_set_material(0, stone_mat if env.stone.has(ek) else wood_mat)
			_merged_props[ek] = emesh
			_prop_defs[ek] = []
		env_props = load("res://scripts/env_props.gd").new()
		env_props.build(self)
	_build_scatter_batches(rigid_mat, leaf_mat)
	# Grass clumps around the player.
	_grass = MultiMeshInstance3D.new()
	_grass.name = "Grass"
	var gmm := MultiMesh.new()
	gmm.transform_format = MultiMesh.TRANSFORM_3D
	gmm.use_colors = true
	gmm.mesh = _grass_clump_mesh()
	_grass.multimesh = gmm
	var gmat := ShaderMaterial.new()
	gmat.shader = preload("res://shaders/grass.gdshader")
	_grass.material_override = gmat
	_grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grass)


## The shared scatter batches: for each, one mesh holding the shapes of all its
## kinds, each kind's vertices tagged with its slot (UV2.y + 8 * slot; the
## shaders read it back, see props.gdshaderinc and prop_rock.gdshader), one
## surface per material.
func _build_scatter_batches(rigid_mat: Material, leaf_mat: Material) -> void:
	_batch_of.clear()
	_batch_mesh.clear()
	if not scatter_batch:
		return
	for batch in SCATTER_BATCHES:
		var kinds := []
		for k in SCATTER_BATCHES[batch][0]:
			if _merged_props.has(k):
				kinds.append(k)
		if kinds.is_empty():
			continue
		var by_mat := {}  # material -> [arrays..., material]
		var order := []
		for i in kinds.size():
			var kind: String = kinds[i]
			var slot := i + 2
			_batch_of[kind] = [batch, slot]
			var mesh: ArrayMesh = _merged_props[kind]
			for sidx in mesh.get_surface_count():
				var mat := mesh.surface_get_material(sidx)
				if not by_mat.has(mat):
					by_mat[mat] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array(), PackedVector2Array(), PackedColorArray(), PackedInt32Array()]
					order.append(mat)
				var acc: Array = by_mat[mat]
				var a := mesh.surface_get_arrays(sidx)
				var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
				var first: int = (acc[0] as PackedVector3Array).size()
				acc[0].append_array(v)
				acc[1].append_array(a[Mesh.ARRAY_NORMAL])
				acc[2].append_array(a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array())
				var uv2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2] if a[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
				if uv2.size() != v.size():
					uv2.resize(v.size())
				for j in uv2.size():
					uv2[j].y += 8.0 * slot
				acc[3].append_array(uv2)
				var col: PackedColorArray = a[Mesh.ARRAY_COLOR] if a[Mesh.ARRAY_COLOR] != null else PackedColorArray()
				if col.size() != v.size():
					col.resize(v.size())
					col.fill(Color.WHITE)
				acc[4].append_array(col)
				var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
				if idx.is_empty():
					for j in v.size():
						acc[5].append(first + j)
				else:
					for j in idx:
						acc[5].append(first + j)
		var out := ArrayMesh.new()
		for mat in order:
			var acc: Array = by_mat[mat]
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = acc[0]
			arrays[Mesh.ARRAY_NORMAL] = acc[1]
			if (acc[2] as PackedVector2Array).size() == (acc[0] as PackedVector3Array).size():
				arrays[Mesh.ARRAY_TEX_UV] = acc[2]
			arrays[Mesh.ARRAY_TEX_UV2] = acc[3]
			arrays[Mesh.ARRAY_COLOR] = acc[4]
			arrays[Mesh.ARRAY_INDEX] = acc[5]
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out.surface_set_material(out.get_surface_count() - 1, mat)
		_batch_mesh[batch] = out


## Swaps the merged meshes of NATURE_MODELS' prop types for the textured
## models. Each model has the same two kinds of surface as a merged prop (rigid
## and leaves), so a chunk still draws one MultiMesh per type, and the textures
## and materials are shared by every model that uses them.
func _use_nature_models() -> void:
	var rigid := preload("res://shaders/prop_tex_rigid.gdshader")
	var leaves := preload("res://shaders/prop_tex_leaves.gdshader")
	var materials := {}
	var meshes := {}
	_nature_far.clear()
	_nature_shadow.clear()
	_nature_shadow_far.clear()
	for kind in NATURE_MODELS:
		var file: String = NATURE_MODELS[kind]
		if kind != "rock":  # rocks are solid: they cast their own shadow
			_nature_shadow[kind] = _merged_props[kind]  # the procedural mesh, before it's swapped
			if render_opt:
				_nature_shadow[kind] = _one_surface_shadow(_merged_props[kind])
			if _lod("shadow") and render_opt and _lod_parts.has(kind):
				_nature_shadow_far[kind] = _one_surface_shadow(_merge_parts(kind, _lod_parts[kind],
					_merged_props[kind].surface_get_material(0), _merged_props[kind].surface_get_material(_merged_props[kind].get_surface_count() - 1)))
		for variant in [file, file + "_far"]:
			if meshes.has(variant) or not ResourceLoader.exists("res://models/nature/%s.glb" % variant):
				continue
			var scene := load("res://models/nature/%s.glb" % variant) as PackedScene
			var root := scene.instantiate()
			var mesh := (root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh as ArrayMesh
			root.free()
			for s in mesh.get_surface_count():
				var mat_name := mesh.surface_get_material(s).resource_name
				var tex: String = NATURE_TEXTURES[mat_name]
				if not materials.has(tex):
					var mat := ShaderMaterial.new()
					mat.resource_name = mat_name  # the imported mesh is cached: found by the same name next time
					mat.shader = rigid if tex in ["bark", "rock"] else leaves
					mat.set_shader_parameter("albedo", load("res://models/nature/%s.png" % tex))
					materials[tex] = mat
				mesh.surface_set_material(s, materials[tex])
			meshes[variant] = mesh
		_merged_props[kind] = meshes[file]
		if meshes.has(file + "_far"):
			_nature_far[kind] = meshes[file + "_far"]
			if _lod("far"):
				var one := _one_surface_far(meshes[file + "_far"])
				if one != null:
					_nature_far[kind] = one


## Phase 5E.2: the far tree and bush models as one surface each, drawn with
## prop_tex_far.gdshader and one texture array: one draw call per far kind
## per chunk instead of two. Each vertex keeps its part (bark, leaves or
## flowers) and gains its texture's layer (UV2.x = part + 4 * layer). Shared by
## every chunk; null if the textures can't be read (the two surfaces then stay).
const FAR_LAYERS := ["bark", "pine_needles", "leaves", "flowers"]
const FAR_TEXTURE_SIZE := 256
var _far_material: ShaderMaterial = null
var _far_one: Dictionary = {}


func _one_surface_far(mesh: ArrayMesh) -> ArrayMesh:
	if mesh.get_surface_count() < 2:
		return null
	if _far_one.has(mesh.get_instance_id()):
		return _far_one[mesh.get_instance_id()]
	if _far_material == null:
		var arr_tex := _far_texture_array()
		if arr_tex == null:
			push_warning("far models: texture array not made, two surfaces kept")
			return null
		_far_material = ShaderMaterial.new()
		_far_material.shader = preload("res://shaders/prop_tex_far.gdshader")
		_far_material.set_shader_parameter("albedo", arr_tex)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var index := PackedInt32Array()
	var surface_lods: Array = []  # per surface: [[edge length, PackedInt32Array], ...]
	for si in mesh.get_surface_count():
		surface_lods.append(_surface_lods(mesh, si))
	for si in mesh.get_surface_count():
		var mat := mesh.surface_get_material(si) as ShaderMaterial
		var tex := mat.get_shader_parameter("albedo") as Texture2D if mat else null
		var layer := FAR_LAYERS.find(tex.resource_path.get_file().get_basename()) if tex else -1
		if layer < 0:
			push_warning("far models: unknown texture, two surfaces kept")
			return null
		var arr := mesh.surface_get_arrays(si)
		var first := verts.size()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		verts.append_array(v)
		normals.append_array(arr[Mesh.ARRAY_NORMAL])
		uvs.append_array(arr[Mesh.ARRAY_TEX_UV])
		var rigid: bool = mat.shader.resource_path.ends_with("prop_tex_rigid.gdshader")
		for u2 in (arr[Mesh.ARRAY_TEX_UV2] as PackedVector2Array):
			uv2s.append(Vector2((0.0 if rigid else u2.x) + 4.0 * layer, u2.y))
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		if idx == null:
			for i in v.size():
				index.append(first + i)
		else:
			for i in (idx as PackedInt32Array):
				index.append(first + i)
		for lod in surface_lods[si]:
			var shifted := PackedInt32Array()
			for i in (lod[1] as PackedInt32Array):
				shifted.append(first + i)
			lod[1] = shifted
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = index
	# The imported models' detail levels (LODs), kept: at each level's edge
	# length, every part uses the level it would have picked on its own.
	var edges: Array = []
	for sl in surface_lods:
		for lod in sl:
			if not lod[0] in edges:
				edges.append(lod[0])
	edges.sort()
	var lods := {}
	for e in edges:
		var joined := PackedInt32Array()
		for si in surface_lods.size():
			var pick: Variant = null
			for lod in surface_lods[si]:
				if float(lod[0]) <= float(e):
					pick = lod[1]
			if pick == null:
				# This part has no level that coarse yet: its full detail.
				var arr := mesh.surface_get_arrays(si)
				var base := 0
				for sj in si:
					base += (mesh.surface_get_arrays(sj)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
				for i in (arr[Mesh.ARRAY_INDEX] as PackedInt32Array):
					joined.append(base + i)
			else:
				joined.append_array(pick)
		lods[e] = joined
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	out.surface_set_material(0, _far_material)
	_far_one[mesh.get_instance_id()] = out
	return out


## A surface's detail levels (LODs) as made on import: [[edge length, indices], ...].
func _surface_lods(mesh: Mesh, si: int) -> Array:
	# (Read from the mesh's stored surfaces: [edge, index bytes, edge, ...].)
	var out: Array = []
	var surfaces: Variant = mesh.get("_surfaces")
	if typeof(surfaces) != TYPE_ARRAY or si >= (surfaces as Array).size():
		return out
	var flat: Array = (surfaces as Array)[si].get("lods", [])
	var nverts: int = int((surfaces as Array)[si].get("vertex_count", 0))
	for k in range(0, flat.size() - 1, 2):
		var bytes: PackedByteArray = flat[k + 1]
		var ints := PackedInt32Array()
		if nverts <= 65535:
			for i in bytes.size() / 2:
				ints.append(bytes.decode_u16(i * 2))
		else:
			ints = bytes.to_int32_array()
		out.append([float(flat[k]), ints])
	return out


## The far models' four textures as one array, FAR_TEXTURE_SIZE square. Each
## layer is the texture's own (decompressed) mipmaps from that size down, so
## at the distances far models are drawn (their texels much smaller than a
## pixel) the same texels are sampled. A smaller texture (the flowers) gets a
## larger top level made from it, above its own mipmaps.
func _far_texture_array() -> Texture2DArray:
	var images: Array[Image] = []
	for tname in FAR_LAYERS:
		var tex := load("res://models/nature/%s.png" % tname) as Texture2D
		if tex == null:
			return null
		var img := tex.get_image()
		if img == null:
			return null
		img = img.duplicate()
		if img.is_compressed() and img.decompress() != OK:
			return null
		img.convert(Image.FORMAT_RGBA8)
		if not img.has_mipmaps():
			img.generate_mipmaps()
		var w := img.get_width()
		var data := img.get_data()
		var layer_img: Image
		if w == FAR_TEXTURE_SIZE:
			layer_img = img
		elif w > FAR_TEXTURE_SIZE:
			# Its mipmaps from FAR_TEXTURE_SIZE down.
			var level := int(round(log(float(w) / FAR_TEXTURE_SIZE) / log(2.0)))
			layer_img = Image.create_from_data(FAR_TEXTURE_SIZE, FAR_TEXTURE_SIZE, true, Image.FORMAT_RGBA8,
				data.slice(img.get_mipmap_offset(level)))
		else:
			# A larger top level, then its own mipmaps.
			var top := img.duplicate()
			top.clear_mipmaps()
			top.resize(FAR_TEXTURE_SIZE, FAR_TEXTURE_SIZE, Image.INTERPOLATE_BILINEAR)
			var chain: PackedByteArray = top.get_data()
			chain.append_array(data)
			layer_img = Image.create_from_data(FAR_TEXTURE_SIZE, FAR_TEXTURE_SIZE, true, Image.FORMAT_RGBA8, chain)
		images.append(layer_img)
	var arr := Texture2DArray.new()
	var err := arr.create_from_images(images)
	if err != OK:
		push_warning("far models: texture array failed (%d)" % err)
		return null
	return arr


## Phase 5E.2: a prop's parts with fewer sides: the same shapes, places and
## sizes, about half the triangles. Berries (too small to show in a far
## shadow) are left out.
var _lod_parts: Dictionary = {}


func _fewer_sides(kind_parts: Array) -> Array:
	var out := []
	for p in kind_parts:
		var m: PrimitiveMesh = p["mesh"]
		var low: PrimitiveMesh
		if m is SphereMesh:
			var sm := m as SphereMesh
			if sm.radius < 0.1:
				continue  # a berry
			low = _sphere(sm.radius, maxi(3, sm.rings / 2), maxi(6, int(sm.radial_segments * 0.6)))
		elif m is CylinderMesh:
			var cm := m as CylinderMesh
			low = _cylinder(cm.top_radius, cm.bottom_radius, cm.height, maxi(5, int(cm.radial_segments * 0.6)))
		else:
			low = m
		var q: Dictionary = p.duplicate()
		q["mesh"] = low
		out.append(q)
	return out


## Phase 5E.1: a merged prop mesh (trunk and leaves surfaces) as one surface
## for its shadow proxy, drawn with prop_shadow.gdshader: the leaves sway and
## the bare and berry parts hide exactly as with the two materials, so the
## shadow is the same, for one draw call per shadow pass instead of two.
## Shared by every chunk (one copy per prop type).
var _one_surface: Dictionary = {}


func _one_surface_shadow(mesh: ArrayMesh) -> ArrayMesh:
	if mesh.get_surface_count() < 2:
		return mesh
	if _one_surface.has(mesh.get_instance_id()):
		return _one_surface[mesh.get_instance_id()]
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var index := PackedInt32Array()
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var first := verts.size()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		verts.append_array(v)
		normals.append_array(arr[Mesh.ARRAY_NORMAL])
		uvs.append_array(arr[Mesh.ARRAY_TEX_UV])
		uv2s.append_array(arr[Mesh.ARRAY_TEX_UV2])
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		if idx == null:
			for i in v.size():
				index.append(first + i)
		else:
			for i in (idx as PackedInt32Array):
				index.append(first + i)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = index
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/prop_shadow.gdshader")
	out.surface_set_material(0, mat)
	_one_surface[mesh.get_instance_id()] = out
	return out


## Five thin blades leaning out from one root.
func _grass_clump_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var r := RandomNumberGenerator.new()
	r.seed = 7
	for b in 7:
		var a := r.randf() * TAU
		var root := Vector3(cos(a), 0, sin(a)) * r.randf_range(0.0, 0.18)
		var side := Vector3(cos(a + PI / 2), 0, sin(a + PI / 2)) * r.randf_range(0.025, 0.04)
		var lean := Vector3(cos(a), 0, sin(a)) * r.randf_range(0.08, 0.25)
		var height := r.randf_range(0.35, 0.6)
		for v in [[root - side, 0.0], [root + side, 0.0], [root + lean + Vector3(0, height, 0), 1.0]]:
			verts.append(v[0])
			normals.append(Vector3.UP)
			uvs.append(Vector2(0.5, v[1]))
			colors.append(Color(1, 1, 1))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Which kind of tree grows on a cell: mostly pines in forests, broad-leaved trees in the open.
func _tree_kind(cell: Vector2i) -> String:
	var pine_share := 0.7 if terrain_at(cell) == FOREST else 0.25
	return "tree_pine" if _hash01(cell.x, cell.y, 9) < pine_share else "tree_oak"


## Merges every part of a prop type into one mesh: a surface for the rigid
## parts and one for the leaves. Each vertex carries its part's colour and sway
## (see props.gdshaderinc), so one MultiMesh instance draws the whole prop.
func _merge_parts(kind: String, kind_parts: Array, rigid_mat: Material, leaf_mat: Material) -> ArrayMesh:
	var groups := {"rigid": [], "leaf": []}
	for p in kind_parts:
		groups["leaf" if float(p["sway"]) > 0.0 else "rigid"].append(p)
	var mesh := ArrayMesh.new()
	for group in ["rigid", "leaf"]:
		if groups[group].is_empty():
			continue
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var uv2s := PackedVector2Array()
		var colors := PackedColorArray()
		var indices := PackedInt32Array()
		for p in groups[group]:
			var arrays: Array = (p["mesh"] as PrimitiveMesh).get_mesh_arrays()
			var pv: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var pn: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var pi: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var scale: Vector3 = p["scale"]
			var offset: Vector3 = p["offset"]
			var base: Color = p["color"]
			var sway := float(p["sway"])
			var part := sway if sway > 0.0 else (-1.0 if kind == "bush" or kind == "rs_flowers" else 0.0)  # a bush's rigid parts are its berries (and flower heads)
			var first := verts.size()
			for i in pv.size():
				verts.append(pv[i] * scale + offset)
				normals.append((pn[i] / scale).normalized())
				uvs.append(Vector2(base.r, base.g))
				uv2s.append(Vector2(base.b, part))
				colors.append(Color.WHITE)
			for i in pi:
				indices.append(first + i)
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = verts
		out[Mesh.ARRAY_NORMAL] = normals
		out[Mesh.ARRAY_TEX_UV] = uvs
		out[Mesh.ARRAY_TEX_UV2] = uv2s
		out[Mesh.ARRAY_COLOR] = colors
		out[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
		mesh.surface_set_material(mesh.get_surface_count() - 1, leaf_mat if group == "leaf" else rigid_mat)
	return mesh


## A merged prop's per-instance colouring this season: [leaf tint (rgb, amount),
## (shade, frost on rocks and stumps, hide leaves, hide berries)]. The same
## rules as _season_color, worked out once per prop instead of once per part.
func _prop_instance_params(kind: String, cell: Vector2i) -> Array:
	if kind.begins_with("rk_") or kind.begins_with("ru_") or kind == "ep_well":
		# Phase 5D.1: (shade, winter snow / autumn leaves (-1), moss, lichen) for
		# prop_rock.gdshader. Phase 5D.3: ruins are mossier.
		var wth: Vector2 = rock_scatter.weathering(self, cell) if rock_scatter != null else Vector2(0.2, 0.4)
		if not kind.begins_with("rk_"):
			wth = Vector2(clampf(wth.x + 0.3, 0.0, 0.85), 0.6)
		var rshade := (_hash01(cell.x, cell.y, 6) - 0.5) * 0.22
		var weather := 1.0 if season == "winter" else (-1.0 if season == "autumn" and env_props != null else 0.0)
		return [Color(1, 1, 1, 0), Color(rshade, weather, wth.x, wth.y)]
	var tint := Color(0, 0, 0, 0)
	var frost := 0.0
	var hide_leaves := 0.0
	var hide_berries := 0.0
	match season:
		"summer":
			tint = Color("6f7d34")
			tint.a = 0.15
			if kind.begins_with("gv_"):
				tint = Color("3e7a26")
				tint.a = 0.2  # richer green ground cover in summer (phase 5D.2)
		"autumn":
			if kind == "tree_oak":
				var turn := _hash01(cell.x, cell.y, 71)
				tint = Color("b4561e") if turn < 0.4 else (Color("c98a24") if turn < 0.75 else Color("8e3a1c"))
				tint.a = 0.75
			elif kind == "bush" or kind == "rs_flowers":
				tint = Color("7a5a2a")
				tint.a = 0.45
				if kind == "rs_flowers" and _hash01(cell.x, cell.y, 174) < 0.6:
					hide_berries = 1.0  # most flowers are over by autumn (phase 5D.2)
			elif kind == "gv_fern":
				tint = Color("a8762e") if _hash01(cell.x, cell.y, 175) < 0.6 else Color("8a6a2a")
				tint.a = 0.65  # bracken turning gold and brown
			elif kind == "gv_cover":
				tint = Color("8a7a3a")
				tint.a = 0.4
		"winter":
			if kind == "tree_oak":
				hide_leaves = 1.0
			else:
				tint = Color(0.9, 0.93, 0.96, 0.55)
			if kind == "bush" or kind == "rs_flowers":
				hide_berries = 1.0
			if kind in ["rock", "iron_rock", "gold_rock", "stump"]:
				frost = 0.3
			elif roadside != null and kind in roadside.SOLID:
				frost = 0.45  # roadside stones and wood under snow (phase 5C.4)
			elif kind.begins_with("ep_"):
				frost = 0.5  # abandoned wood under snow (phase 5D.3)
	if kind == "bush_empty" and nature_models:
		hide_berries = 1.0  # a picked bush is the bush model without its flowers
	var shade := (_hash01(cell.x, cell.y, 6) - 0.5) * 0.22
	return [tint, Color(shade, frost, hide_leaves, hide_berries)]


## A change to the prop on `cell` (felled, picked, regrown, built over):
## only its chunk is rebuilt.
func _mark_props_dirty(cell: Vector2i) -> void:
	_scatter_memo.clear()  # phase 5D.5: something changed on the ground
	var ck := _prop_chunk_of_cell(cell)
	if _prop_chunks.has(ck):
		_dirty_prop_chunks[ck] = true


func _prop_chunk_of_cell(cell: Vector2i) -> Vector2i:
	return Vector2i(floori(float(cell.x) / prop_chunk), floori(float(cell.y) / prop_chunk))


## The tiles a prop chunk covers.
func _prop_chunk_rect(pck: Vector2i) -> Rect2i:
	return Rect2i(pck * prop_chunk, Vector2i(prop_chunk, prop_chunk))


## The area whose props are drawn: the same PROP_VIEW terrain chunks around the
## player as always, plus `extra` more terrain chunks each way.
func _prop_window(extra: int) -> Rect2i:
	var r := PROP_VIEW + extra
	return Rect2i((_view_chunk - Vector2i(r, r)) * CHUNK, Vector2i(2 * r + 1, 2 * r + 1) * CHUNK)


## The prop chunks that overlap `area` (and the island).
func _prop_chunks_over(area: Rect2i) -> Array:
	area = area.intersection(Rect2i(0, 0, SIZE, SIZE))
	var out := []
	if area.size.x <= 0 or area.size.y <= 0:
		return out
	var a := _prop_chunk_of_cell(area.position)
	var b := _prop_chunk_of_cell(area.end - Vector2i.ONE)
	for z in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			out.append(Vector2i(x, z))
	return out


## The props in one prop chunk, gathered from the terrain chunks under it.
func _prop_chunk_cells(pck: Vector2i) -> Array:
	var rect := _prop_chunk_rect(pck)
	var a := _chunk_of_cell(rect.position)
	var b := _chunk_of_cell(rect.end - Vector2i.ONE)
	var out := []
	for z in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			var ck := Vector2i(x, z)
			if not _chunk_in_bounds(ck):
				continue
			for cell in _chunk_props(ck):
				if rect.has_point(cell):
					out.append(cell)
	return out


func _nearer_prop_chunk(a: Vector2i, b: Vector2i) -> bool:
	var centre := Vector2(_view_chunk * CHUNK) + Vector2(CHUNK, CHUNK) * 0.5
	var half := Vector2(prop_chunk, prop_chunk) * 0.5
	return (Vector2(a * prop_chunk) + half).distance_squared_to(centre) < (Vector2(b * prop_chunk) + half).distance_squared_to(centre)


## The prop chunks that are drawn: those overlapping the view window.
func _prop_view_chunks() -> Array:
	return _prop_chunks_over(_prop_window(0))


## On entering a new chunk: queue the chunks that came into view (nearest
## first), hide the ones that left it, and free those well out of it. Chunks
## one ring beyond the view are kept (hidden), so walking back and forth over
## a boundary rebuilds nothing, and the drawn area is the same as before.
func _queue_prop_chunks() -> void:
	_prop_queue.clear()
	for ck in _prop_view_chunks():
		if not _prop_chunks.has(ck):
			_prop_queue.append(ck)
	_prop_queue.sort_custom(_nearer_prop_chunk)
	var shown := _prop_window(0)
	var kept := _prop_window(1)
	for ck in _prop_chunks.keys():
		var rect := _prop_chunk_rect(ck)
		if not rect.intersects(kept):
			(_prop_chunks[ck]["node"] as Node3D).queue_free()
			_prop_chunks.erase(ck)
			_dirty_prop_chunks.erase(ck)
		else:
			(_prop_chunks[ck]["node"] as Node3D).visible = rect.intersects(shown)


## Builds queued chunks (one per frame, or all of them when `immediate`)
## and rebuilds changed ones. Grass follows the player, and is gathered again
## only when you move to a new chunk, the season turns, or a building changes.
func _update_props(immediate: bool, moved: bool) -> void:
	if _props_dirty:
		_props_dirty = false
		for ck in _prop_chunks:
			_dirty_prop_chunks[ck] = true
	for ck in _dirty_prop_chunks.keys():
		_build_prop_chunk(ck)
	_dirty_prop_chunks.clear()
	var budget := _prop_queue.size() if immediate else PROP_BUILDS_PER_FRAME
	while budget > 0 and not _prop_queue.is_empty():
		var ck: Vector2i = _prop_queue.pop_front()
		if not _prop_chunks.has(ck):
			_build_prop_chunk(ck)
		budget -= 1
	if moved or _grass_dirty:
		_refresh_grass()
	elif not immediate:
		_grass_prepare()


## (Re)builds one chunk's props: one small MultiMesh per layer of each prop
## type found there, so Godot can cull the chunk as a whole.
func _build_prop_chunk(ck: Vector2i) -> void:
	if _scatter_memo.size() > MEMO_LIMIT:
		_scatter_memo.clear()
	if _prop_chunks.has(ck):
		(_prop_chunks[ck]["node"] as Node3D).queue_free()
	var node := Node3D.new()
	node.name = "Props_%d_%d" % [ck.x, ck.y]
	_props_root.add_child(node)
	var cells_by_kind := {}
	var total := 0
	var tris := 0  # triangles in this chunk, for checking the renderer's culling
	var bounds := AABB()  # every prop's footprint and height, for measuring what's in view
	var has_bounds := false
	for cell in _prop_chunk_cells(ck):
		var kind := prop_type(cell)
		if kind == "tree":
			kind = _tree_kind(cell)
		if _prop_defs.has(kind):
			if not cells_by_kind.has(kind):
				cells_by_kind[kind] = []
			cells_by_kind[kind].append(cell)
			total += 1
	# Phase 5C.4: the roadside details in this chunk, drawn the same way (but
	# not props, so not counted with them).
	var details := 0
	if roadside != null:
		var drect := _prop_chunk_rect(ck)
		for dz in range(drect.position.y, drect.end.y):
			for dx in range(drect.position.x, drect.end.x):
				var cell := Vector2i(dx, dz)
				if not roadside.shoulder.has(cell):
					continue
				var dkind: String = roadside.kind_at(self, cell)
				if dkind != "":
					if not cells_by_kind.has(dkind):
						cells_by_kind[dkind] = []
					cells_by_kind[dkind].append(cell)
					details += 1
	# Phase 5D.1: decorative rocks (not props either), and the harvestable
	# rocks drawn as one of three shapes.
	var rocks := 0
	if rock_scatter != null:
		var rrect := _prop_chunk_rect(ck)
		for rz in range(rrect.position.y, rrect.end.y):
			for rx in range(rrect.position.x, rrect.end.x):
				var rcell := Vector2i(rx, rz)
				var rkind: String = rock_scatter.kind_at(self, rcell)
				if rkind != "":
					if not cells_by_kind.has(rkind):
						cells_by_kind[rkind] = []
					cells_by_kind[rkind].append(rcell)
					rocks += 1
		if cells_by_kind.has("rock"):
			var keep := []
			for rcell in cells_by_kind["rock"]:
				var pick := _hash01(rcell.x, rcell.y, 157)
				var as_kind := "rock" if pick < 0.34 else ("rk_boulder_a" if pick < 0.67 else "rk_boulder_b")
				if as_kind == "rock":
					keep.append(rcell)
				else:
					if not cells_by_kind.has(as_kind):
						cells_by_kind[as_kind] = []
					cells_by_kind[as_kind].append(rcell)
			cells_by_kind["rock"] = keep
			if keep.is_empty():
				cells_by_kind.erase("rock")
	# Phase 5D.2: ground vegetation (not props), some in the kinds already
	# drawn here (flowers, twigs, stones, the picked bush as a small shrub).
	var veg := 0
	var veg_scale := {}
	if ground_veg != null:
		var vrect := _prop_chunk_rect(ck)
		for vz in range(vrect.position.y, vrect.end.y):
			for vx in range(vrect.position.x, vrect.end.x):
				var vcell := Vector2i(vx, vz)
				var got: Array = ground_veg.at(self, vcell)
				if got.is_empty() or not _merged_props.has(got[0]):
					continue
				if not cells_by_kind.has(got[0]):
					cells_by_kind[got[0]] = []
				cells_by_kind[got[0]].append(vcell)
				veg_scale[vcell] = got[1]
				veg += 1
	# Phase 5D.3: abandoned props and ruins (not props either).
	var env := 0
	if env_props != null:
		var erect := _prop_chunk_rect(ck)
		for ez in range(erect.position.y, erect.end.y):
			for ex in range(erect.position.x, erect.end.x):
				var ecell := Vector2i(ex, ez)
				var ekind: String = env_props.kind_at(self, ecell)
				if ekind == "":
					continue
				if not cells_by_kind.has(ekind):
					cells_by_kind[ekind] = []
				cells_by_kind[ekind].append(ecell)
				env += 1
	var batched := {}  # batch -> [[Transform3D, Color, Color], ...]
	for kind in cells_by_kind:
		var cells: Array = cells_by_kind[kind]
		# Work out each prop's place, turn and size once, then use it for every part.
		var origins := []
		var turns := []
		for cell in cells:
			var jitter := Vector3(_hash01(cell.x, cell.y, 4) - 0.5, 0, _hash01(cell.x, cell.y, 5) - 0.5) * 0.35
			var origin := Vector3(cell.x + 0.5, 0, cell.y + 0.5) + jitter
			origin.y = height_at(Vector2(origin.x, origin.z) * TILE) - 0.05
			var s := 0.8 + _hash01(cell.x, cell.y, 3) * 0.45
			s *= float(DETAIL_SCALE.get(kind, 1.0))
			var turn := Basis(Vector3.UP, _hash01(cell.x, cell.y, 2) * TAU)
			if kind.begins_with("rk_"):
				# Phase 5D.1: rocks vary more in size, lean a little with the ground
				# and sit sunk into it (no gap underneath).
				s = 0.7 + _hash01(cell.x, cell.y, 3) * 0.75
				if kind.begins_with("rk_outcrop") or kind == "rk_formation":
					s = 0.85 + _hash01(cell.x, cell.y, 3) * 0.6
				var tilt_axis := Vector3(_hash01(cell.x, cell.y, 158) - 0.5, 0, _hash01(cell.x, cell.y, 159) - 0.5)
				if tilt_axis.length() > 0.01:
					turn = Basis(tilt_axis.normalized(), 0.12 * _hash01(cell.x, cell.y, 160)) * turn
				origin.y -= 0.12 * s
				if kind.begins_with("rk_outcrop"):
					# Outcrops face down the slope, set into it.
					var hx := height_at(Vector2(origin.x + 1, origin.z) * TILE) - height_at(Vector2(origin.x - 1, origin.z) * TILE)
					var hz := height_at(Vector2(origin.x, origin.z + 1) * TILE) - height_at(Vector2(origin.x, origin.z - 1) * TILE)
					if absf(hx) + absf(hz) > 0.05:
						turn = Basis(Vector3.UP, atan2(hx, hz)) * Basis(Vector3.RIGHT, -0.08)
					origin.y -= 0.25 * s
			if kind.begins_with("ru_") or kind.begins_with("ep_"):
				# Phase 5D.3: near their made size, set a little into the ground.
				s = 0.9 + _hash01(cell.x, cell.y, 3) * 0.2
				origin.y -= 0.06 * s if kind.begins_with("ep_") and kind != "ep_well" else 0.12 * s
			if env_polish and FOOTPRINT.has(kind):
				var fr: float = FOOTPRINT[kind] * s
				var low := origin.y
				for o in [Vector2(fr, 0), Vector2(-fr, 0), Vector2(0, fr), Vector2(0, -fr)]:
					low = minf(low, height_at(Vector2(origin.x + o.x, origin.z + o.y) * TILE) - 0.05)
				origin.y = low
			var squash := 1.0
			if veg_scale.has(cell):
				# Phase 5D.2: ground vegetation at its own size; in winter, low
				# plants lie flattened and half under the snow.
				s = veg_scale[cell]
				if season == "winter" and kind.begins_with("gv_"):
					squash = 0.4
					origin.y -= 0.03
			origins.append(origin)
			turns.append(turn * Basis.from_scale(Vector3(s, s * squash, s)))
			var box := AABB(origin - Vector3(2.0, 0.5, 2.0), Vector3(4.0, 7.0, 4.0))  # the tallest pine, scaled up
			bounds = box if not has_bounds else bounds.merge(box)
			has_bounds = true
		if prop_grouping and _batch_of.has(kind):
			# A scatter kind: into its shared batch, tagged with its slot.
			var bslot: Array = _batch_of[kind]
			if not batched.has(bslot[0]):
				batched[bslot[0]] = []
			for n in cells.size():
				var params := _prop_instance_params(kind, cells[n])
				var tint: Color = params[0]
				var custom: Color = params[1]
				if kind.begins_with("rk_"):
					tint = Color(1, 1, 1, float(bslot[1]))  # rocks: the slot in the instance colour's alpha
				else:
					custom.b = float(bslot[1])  # details and plants: the slot in custom.z (never "bare branches" here)
				batched[bslot[0]].append([Transform3D(turns[n], origins[n]), tint, custom])
			tris += cells.size() * _mesh_triangles(_merged_props[kind])
			continue
		if prop_grouping:
			var gm := MultiMesh.new()
			gm.transform_format = MultiMesh.TRANSFORM_3D
			gm.use_colors = true
			gm.use_custom_data = true
			gm.mesh = _merged_props[kind]
			gm.instance_count = cells.size()
			for n in cells.size():
				var params := _prop_instance_params(kind, cells[n])
				gm.set_instance_transform(n, Transform3D(turns[n], origins[n]))
				gm.set_instance_color(n, params[0])
				gm.set_instance_custom_data(n, params[1])
			tris += cells.size() * _mesh_triangles(gm.mesh)
			var ginst := MultiMeshInstance3D.new()
			ginst.name = kind
			ginst.multimesh = gm
			ginst.extra_cull_margin = 0.5  # leaves sway a little outside their resting bounds
			node.add_child(ginst)
			if rock_scatter != null and kind in rock_scatter.SMALL:
				ginst.visibility_range_end = ROCK_SMALL_RANGE
				ginst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if kind in ENV_SMALL:
				ginst.visibility_range_end = ENV_SMALL_RANGE
			if env_polish and SMALL_SCATTER.has(kind):
				ginst.visibility_range_end = SMALL_SCATTER[kind]
				ginst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if ground_veg != null and kind in ground_veg.NEW_KINDS:
				ginst.visibility_range_end = VEG_RANGE
				ginst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if _nature_shadow.has(kind):
				ginst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var sh := _prop_copy(kind + "_shadow", _nature_shadow[kind], gm, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
				node.add_child(sh)
				if _nature_shadow_far.has(kind):
					# Phase 5E.2: the full proxy near, fewer sides further out;
					# only one of the two is ever drawn.
					sh.visibility_range_end = SHADOW_LOD
					var shf := _prop_copy(kind + "_shadowfar", _nature_shadow_far[kind], gm, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
					shf.visibility_range_begin = SHADOW_LOD
					node.add_child(shf)
			if _nature_far.has(kind):
				# The same props drawn with the far model once the chunk is
				# NATURE_NEAR from the camera; only one of the two is ever drawn.
				ginst.visibility_range_end = NATURE_NEAR
				var finst := _prop_copy(kind + "_far", _nature_far[kind], gm, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
				finst.visibility_range_begin = NATURE_NEAR
				node.add_child(finst)
			continue
		for layer in _prop_defs[kind]:
			var layer_parts: Array = layer["parts"]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = layer["mesh"]
			mm.instance_count = cells.size() * layer_parts.size()
			var i := 0
			for p in layer_parts:
				var base_color: Color = p["color"]
				var offset: Vector3 = p["offset"]
				var part_scale := Basis.from_scale(p["scale"])
				for n in cells.size():
					var cell: Vector2i = cells[n]
					var turn: Basis = turns[n]
					var origin: Vector3 = origins[n]
					var shade := (_hash01(cell.x, cell.y, 6) - 0.5) * 0.22
					var c := _season_color(kind, p, base_color, cell)
					if c.a <= 0.0:
						mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), origin))
						mm.set_instance_color(i, base_color)
					else:
						mm.set_instance_transform(i, Transform3D(turn * part_scale, origin + turn * offset))
						mm.set_instance_color(i, c.lightened(shade) if shade > 0.0 else c.darkened(-shade))
					i += 1
			tris += mm.instance_count * _mesh_triangles(mm.mesh)
			var inst := MultiMeshInstance3D.new()
			inst.name = kind
			inst.multimesh = mm
			inst.material_override = layer["material"]
			if float(layer["sway"]) > 0.0:
				inst.extra_cull_margin = 0.5  # leaves sway a little outside their resting bounds
			node.add_child(inst)
	for batch in batched:
		var list: Array = batched[batch]
		var bm := MultiMesh.new()
		bm.transform_format = MultiMesh.TRANSFORM_3D
		bm.use_colors = true
		bm.use_custom_data = true
		bm.mesh = _batch_mesh[batch]
		bm.instance_count = list.size()
		for n in list.size():
			bm.set_instance_transform(n, list[n][0])
			bm.set_instance_color(n, list[n][1])
			bm.set_instance_custom_data(n, list[n][2])
		var binst := MultiMeshInstance3D.new()
		binst.name = batch
		binst.multimesh = bm
		binst.extra_cull_margin = 0.5
		var reach: float = SCATTER_BATCHES[batch][1]
		if reach > 0.0:
			binst.visibility_range_end = reach
		if not SCATTER_BATCHES[batch][2]:
			binst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(binst)
	node.visible = _prop_chunk_rect(ck).intersects(_prop_window(0))
	_prop_chunks[ck] = {"node": node, "props": total, "tris": tris, "bounds": bounds if has_bounds else null, "details": details, "rocks": rocks, "veg": veg, "env": env}


## Another MultiMeshInstance3D drawing the same props as `source` (same
## places, sizes and seasonal data) with a different mesh: the nature models'
## far versions and shadow proxies.
func _prop_copy(copy_name: String, mesh: Mesh, source: MultiMesh, shadows: GeometryInstance3D.ShadowCastingSetting) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = source.instance_count
	mm.buffer = source.buffer
	var inst := MultiMeshInstance3D.new()
	inst.name = copy_name
	inst.multimesh = mm
	inst.extra_cull_margin = 0.5  # leaves sway a little outside their resting bounds
	inst.cast_shadow = shadows
	return inst


var _mesh_tris: Dictionary = {}  # mesh instance id -> triangle count


func _mesh_triangles(mesh: Mesh) -> int:
	var id := mesh.get_instance_id()
	if not _mesh_tris.has(id):
		var n := 0
		for i in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(i)
			var idx: Variant = arrays[Mesh.ARRAY_INDEX]
			n += (idx as PackedInt32Array).size() / 3 if idx != null else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		_mesh_tris[id] = n
	return _mesh_tris[id]


## Trees, rocks and bushes in the chunks being drawn (not the hidden spare ring).
func drawn_prop_count() -> int:
	var n := 0
	for ck in _prop_chunks:
		if (_prop_chunks[ck]["node"] as Node3D).visible:
			n += int(_prop_chunks[ck]["props"])
	return n


## Prop chunks and props inside `camera`'s view (a chunk counts if any of it is).
## For measuring; the renderer does its own culling.
func props_in_view(camera: Camera3D) -> Dictionary:
	var planes := camera.get_frustum()
	var chunks := 0
	var props := 0
	var tris_in_view := 0
	for ck in _prop_chunks:
		var node: Node3D = _prop_chunks[ck]["node"]
		if not node.visible or _prop_chunks[ck]["bounds"] == null:
			continue
		var box: AABB = _prop_chunks[ck]["bounds"]
		var inside := true
		for plane in planes:
			if _box_outside(plane, box):
				inside = false
				break
		if inside:
			chunks += 1
			props += int(_prop_chunks[ck]["props"])
			tris_in_view += int(_prop_chunks[ck]["tris"])
	var shown := 0
	var tris_drawn := 0
	var nodes := 0
	var props_built := 0
	for ck in _prop_chunks:
		props_built += int(_prop_chunks[ck]["props"])
		if (_prop_chunks[ck]["node"] as Node3D).visible:
			shown += 1
			tris_drawn += int(_prop_chunks[ck]["tris"])
			nodes += (_prop_chunks[ck]["node"] as Node3D).get_child_count()
	return {"chunks_built": _prop_chunks.size(), "chunks_drawn": shown, "chunks_in_view": chunks,
		"props_drawn": drawn_prop_count(), "props_in_view": props, "tris_drawn": tris_drawn, "tris_in_view": tris_in_view,
		"multimeshes": nodes, "chunk_m": prop_chunk, "grouped": prop_grouping, "props_built": props_built}


## Camera3D.get_frustum() planes point outwards: a box is outside a plane when
## even its corner deepest inside lies in front of (outside) it.
static func _box_outside(plane: Plane, box: AABB) -> bool:
	var inner := Vector3(box.position.x if plane.normal.x > 0.0 else box.end.x,
		box.position.y if plane.normal.y > 0.0 else box.end.y,
		box.position.z if plane.normal.z > 0.0 else box.end.z)
	return plane.is_point_over(inner)


## Shows or hides every prop chunk (for the benchmark's diagnostics).
func set_props_visible(on: bool) -> void:
	_props_root.visible = on


## Grass around the player: a circle GRASS_RADIUS tiles across, centred on
## the chunk you're in. Each chunk's grass is worked out once (per season) as
## ready-made MultiMesh data in rows, so following the player only copies rows.
func _refresh_grass() -> void:
	_grass_dirty = false
	if season == "winter":
		_grass.multimesh.instance_count = 0  # under the snow
		return
	var center := _view_chunk * CHUNK + Vector2i(CHUNK / 2, CHUNK / 2)
	var r2 := GRASS_RADIUS * GRASS_RADIUS
	var out := PackedFloat32Array()
	for dz in range(-GRASS_RADIUS, GRASS_RADIUS + 1):
		var z := center.y + dz
		if z < 0 or z >= SIZE:
			continue
		var half := int(sqrt(float(r2 - dz * dz)))
		while (half + 1) * (half + 1) + dz * dz <= r2:
			half += 1
		while half * half + dz * dz > r2:
			half -= 1
		var x0 := maxi(center.x - half, 0)
		var x1 := mini(center.x + half, SIZE - 1)
		for kx in range(x0 / CHUNK, x1 / CHUNK + 1):
			var ck := Vector2i(kx, z / CHUNK)
			var row: Array = _grass_rows(ck)[z - ck.y * CHUNK]
			var xs: PackedInt32Array = row[0]
			if xs.is_empty():
				continue
			var a := xs.bsearch(x0, true)
			var b := xs.bsearch(x1 + 1, true)
			if b > a:
				out.append_array((row[1] as PackedFloat32Array).slice(a * GRASS_FLOATS, b * GRASS_FLOATS))
	var mm := _grass.multimesh
	mm.instance_count = out.size() / GRASS_FLOATS
	if not out.is_empty():
		mm.buffer = out


## One chunk's grass, row by row: [cell x of each clump (ascending), and each
## clump's MultiMesh data: a 3x4 transform then a colour, GRASS_FLOATS floats].
func _grass_rows(ck: Vector2i) -> Array:
	if not _grass_cache.has(ck):
		_grass_work(ck, CHUNK)
	return _grass_cache[ck]


## Works out up to `budget` more rows of a chunk's grass. Returns how many it did.
func _grass_work(ck: Vector2i, budget: int) -> int:
	var rows: Array = _grass_partial.get(ck, [])
	var done := 0
	while rows.size() < CHUNK and done < budget:
		rows.append(_grass_row(ck, rows.size()))
		done += 1
	if rows.size() == CHUNK:
		_grass_partial.erase(ck)
		_grass_cache[ck] = rows
	else:
		_grass_partial[ck] = rows
	return done


## Before you get there: works out the grass of the chunks just beyond the
## patch around you, a few rows a frame, so moving on only copies ready rows.
func _grass_prepare() -> void:
	if season == "winter":
		return
	var budget := GRASS_ROWS_PER_FRAME
	for r in range(0, 4):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var ck := _view_chunk + Vector2i(dx, dz)
				if _grass_cache.has(ck) or not _chunk_in_bounds(ck):
					continue
				budget -= _grass_work(ck, budget)
				if budget <= 0:
					return


## One row of a chunk's grass: [cell x of each clump, and their MultiMesh data].
func _grass_row(ck: Vector2i, lz: int) -> Array:
	var xs := PackedInt32Array()
	var data := PackedFloat32Array()
	for lx in CHUNK:
		var cell := Vector2i(ck.x * CHUNK + lx, ck.y * CHUNK + lz)
		var t := terrain_at(cell)
		if t != GRASS and t != FOREST:
			continue
		if structures.has(cell) or _poi_cells.has(cell):
			continue
		if roads != null and path_at(cell) > 0.45:
			continue  # no grass on roads, well-trodden trails (phase 5C.1) or village paths (5C.2)
		if roadside != null and t == FOREST and roadside.shoulder.has(cell) and roadside.shoulder[cell].x < 1.2 \
				and _hash01(cell.x, cell.y, 146) < 0.65:
			continue  # sparser undergrowth beside forest trails, so they show (phase 5C.4)
		if forest_floor_on and t == FOREST and _hash01(cell.x, cell.y, 176) < 0.45:
			continue  # thinner grass on the forest floor, so its litter and moss show (phase 5D.2)
		var clumps := 3 if t == GRASS else 1
		for c in clumps:
			var jx := _hash01(cell.x, cell.y, 20 + c)
			var jz := _hash01(cell.x, cell.y, 30 + c)
			var p := Vector2(cell.x + jx, cell.y + jz)
			var y := height_at(p * TILE)
			var s := 0.7 + _hash01(cell.x, cell.y, 40 + c) * 0.7
			var basis := Basis(Vector3.UP, jx * TAU) * Basis.from_scale(Vector3(s, s, s))
			var origin := Vector3(p.x, y - 0.02, p.y)
			var g := _hash01(cell.x, cell.y, 50 + c)
			var tint := Color("50652c").lerp(Color("7a7a42"), g * 0.8) if t == GRASS else Color("3b4c25")
			if season == "autumn":
				tint = tint.lerp(Color("8a6a34"), 0.45)
			elif season == "summer":
				tint = tint.lerp(Color("8a8040"), 0.2)
			xs.append(cell.x)
			data.append_array(PackedFloat32Array([
				basis.x.x, basis.y.x, basis.z.x, origin.x,
				basis.x.y, basis.y.y, basis.z.y, origin.y,
				basis.x.z, basis.y.z, basis.z.z, origin.z,
				tint.r, tint.g, tint.b, tint.a]))
	return [xs, data]


## Something was built or taken down: that chunk's grass is worked out again.
func _grass_changed(cell: Vector2i) -> void:
	_grass_cache.erase(_chunk_of_cell(cell))
	_grass_partial.erase(_chunk_of_cell(cell))
	_grass_dirty = true


func _hash01(x: int, y: int, salt: int) -> float:
	var h := (x * 73856093) ^ (y * 19349663) ^ (seed_value * 83492791) ^ (salt * 2654435761)
	h = (h ^ (h >> 13)) * 1274126177
	return float(absi(h ^ (h >> 16)) % 10000) / 10000.0


func _sphere(radius: float, rings: int, segments: int) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.rings = rings
	m.radial_segments = segments
	return m


func _cylinder(top: float, bottom: float, height: float, segments: int) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	return m


# ---------- Map ----------

## Paints one chunk onto the map. `loaded` uses the chunk's generated data;
## otherwise (restoring a save) it samples the noise directly, which is cheaper.
func _paint_chunk(ck: Vector2i, loaded: bool) -> void:
	var per := CHUNK / MAP_SCALE
	for py in per:
		for px in per:
			var x := ck.x * CHUNK + px * MAP_SCALE + MAP_SCALE / 2
			var z := ck.y * CHUNK + py * MAP_SCALE + MAP_SCALE / 2
			var here := _map_sample(x, z, loaded)
			var t: int = here[0]
			var color: Color = MAP_COLORS[t]
			if roads != null and t != DEEP and t != WATER:
				color = color.lerp(MAP_ROAD, roads.at(Vector2i(x, z)) * 0.8)
			# Shade hills as if lit from the north-west, like a relief map.
			var nw: float = _map_sample(x - MAP_SCALE, z - MAP_SCALE, loaded)[1]
			var se: float = _map_sample(x + MAP_SCALE, z + MAP_SCALE, loaded)[1]
			var shade := clampf((nw - se) * 0.22, -0.22, 0.22)
			if t == DEEP or t == WATER:
				shade = 0.0
			color = color.lightened(shade) if shade > 0.0 else color.darkened(-shade)
			map_image.set_pixel(ck.x * per + px, ck.y * per + py, color)
	_map_dirty = true


## [terrain type, height] for a tile, from loaded chunk data or straight from the noise.
func _map_sample(x: int, z: int, loaded: bool) -> Array:
	if x < 0 or z < 0 or x >= SIZE or z >= SIZE:
		return [DEEP, -3.0]
	if loaded or _data.has(Vector2i(x / CHUNK, z / CHUNK)):
		var t := terrain_at(Vector2i(x, z))
		return [t, _tile_height(x, z)]
	var s := _sample(x, z)
	return [int(s[0]), _height_for(int(s[0]), float(s[1]))]


## Explored chunks as a compact hex string (one bit per chunk), for the save file.
func export_explored() -> String:
	var per_side := SIZE / CHUNK
	var bytes := PackedByteArray()
	bytes.resize(per_side * per_side / 8)
	for ck in explored:
		var i: int = ck.y * per_side + ck.x
		bytes[i / 8] |= 1 << (i % 8)
	return bytes.hex_encode()


func import_explored(hex: String) -> void:
	var per_side := SIZE / CHUNK
	var bytes := hex.hex_decode()
	if bytes.size() != per_side * per_side / 8:
		return
	for i in per_side * per_side:
		if bytes[i / 8] & (1 << (i % 8)):
			var ck := Vector2i(i % per_side, i / per_side)
			if not explored.has(ck):
				explored[ck] = true
				_paint_chunk(ck, _data.has(ck))
	map_texture.update(map_image)


# ---------- Places to discover ----------

const POI_NAMES := {
	"lighthouse": ["Gull Point Lighthouse", "The Last Lighthouse", "Cormorant Light"],
	"shipwreck": ["Wreck of the Margarethe", "Wreck of the Grey Heron", "Wreck of the Kestrel", "Wreck of the Salt Maiden", "Wreck of the Undine"],
	"ruins": ["The Old Watchtower", "Fallen Chapel", "Keeper's Hall", "The Broken Granary", "Mossgate Ruins", "The Signal Post", "Stone Barrows"],
	"cave": ["Wolf's Mouth", "Echo Cave", "The Hollow Deep", "Lantern Cave", "Drip Cavern"],
	"shrine": ["Shrine of the Tide", "Moss Shrine", "Shrine of Embers", "The Quiet Stones", "Shrine of the Lost"],
	"camp": ["Mara's Camp", "The Surveyors' Camp", "Tomas's Hideout", "A Fisher's Shelter", "The Last Watch", "Ivo's Camp", "The Deserters' Fire"],
}


func _place_pois() -> void:
	pois.clear()
	_poi_cells.clear()
	_poi_centers.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 977 + 3
	var half := SIZE / 2
	var placed: Array = []
	for kind in ["lighthouse", "shipwreck", "cave", "ruins", "shrine", "camp"]:
		var names: Array = POI_NAMES[kind].duplicate()
		var want: int = POI_COUNTS[kind]
		var tries := 0
		var made := 0
		while made < want and tries < 3000:
			tries += 1
			var r := sqrt(rng.randf()) * half * 0.9
			var a := rng.randf() * TAU
			var cell := Vector2i(half + int(cos(a) * r), half + int(sin(a) * r))
			# The first abandoned camp sits near the start, so new players find one early.
			if kind == "camp" and made == 0 and tries < 400:
				cell = spawn_cell + Vector2i(int(cos(a) * rng.randf_range(14, 24)), int(sin(a) * rng.randf_range(14, 24)))
			elif cell.distance_to(spawn_cell) < 30.0:
				continue
			if not _poi_site_ok(kind, cell):
				continue
			var too_close := false
			for other in placed:
				if cell.distance_to(other) < 45.0:
					too_close = true
					break
			if too_close:
				continue
			placed.append(cell)
			var poi_name: String = names[made % names.size()]
			pois.append({"id": "%s-%d" % [kind, made], "type": kind, "cell": cell, "name": poi_name,
				"seed": rng.randi()})
			var radius := 3 if kind == "lighthouse" or kind == "shipwreck" or kind == "cave" else 2
			for dz in range(-radius, radius + 1):
				for dx in range(-radius, radius + 1):
					_poi_cells[cell + Vector2i(dx, dz)] = true
			_poi_centers[cell] = pois[-1]["id"]
			made += 1


## Small islands in the open sea around the main island. Only placed where the
## sea is deep all around, so the main island never changes.
func _place_islets() -> void:
	islets.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 131 + 17
	var half := SIZE * 0.5
	var tries := 0
	while islets.size() < ISLET_COUNT and tries < 400:
		tries += 1
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.8, 0.9)
		var r := rng.randf_range(12.0, 19.0)
		var c := Vector2i(int(half + cos(a) * d * half), int(half + sin(a) * d * half))
		var clear := true
		for other in islets:
			var oc: Vector2i = other["cell"]
			if Vector2(c - oc).length() < r + float(other["r"]) + 60.0:
				clear = false
				break
		if not clear:
			continue
		# Everything within reach of the islet must be open sea now.
		var reach := int(r * 1.3) + 14
		for dz in range(-reach, reach + 1, 3):
			for dx in range(-reach, reach + 1, 3):
				if dx * dx + dz * dz <= reach * reach and int(_sample(c.x + dx, c.y + dz)[0]) != DEEP:
					clear = false
					break
			if not clear:
				break
		if clear:
			islets.append({"cell": c, "r": r, "name": ISLET_NAMES[islets.size() % ISLET_NAMES.size()]})


## A treasure hoard on every islet: the reason to build a galley.
func _place_hoards() -> void:
	for i in islets.size():
		var c: Vector2i = islets[i]["cell"]
		var spot := NO_CELL
		for r in range(3, 14):
			for dz in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if spot == NO_CELL and maxi(absi(dx), absi(dz)) == r:
						var t := terrain_at(c + Vector2i(dx, dz))
						if t == GRASS or t == FOREST:
							spot = c + Vector2i(dx, dz)
		if spot == NO_CELL:
			continue
		var id := "hoard-%d" % i
		pois.append({"id": id, "type": "hoard", "cell": spot, "name": "Hoard of %s" % islets[i]["name"],
			"seed": int(_hash01(spot.x, spot.y, 61) * 100000.0)})
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				_poi_cells[spot + Vector2i(dx, dz)] = true
		_poi_centers[spot] = id


## Sets the season: terrain colours, snow, autumn leaves and ice.
func set_season(p_season: String) -> void:
	if p_season == season:
		return
	season = p_season
	if _season_tween and _season_tween.is_valid():
		_season_tween.kill()   # a fade still running: the new season wins
	if _terrain_mat:
		_terrain_mat.set_shader_parameter("snow", 1.0 if season == "winter" else 0.0)
		_terrain_mat.set_shader_parameter("autumn", 1.0 if season == "autumn" else 0.0)
		_terrain_mat.set_shader_parameter("summer", 1.0 if season == "summer" else 0.0)
	for ck in _meshes:
		var ice: Node = _meshes[ck].get_node_or_null("Ice")
		if ice:
			(ice as MeshInstance3D).visible = season == "winter"
	_props_dirty = true
	_grass_cache.clear()  # the grass is tinted by season
	_grass_partial.clear()
	_grass_dirty = true


## Phase 6E (GRAPHICS_PHASE_6E_WORLD_ATMOSPHERE_POLISH.md): when the season
## turns during play (at dawn), the ground's snow, autumn and summer colours
## blend from the old season's over `seconds` instead of switching at once.
## Called by main.gd right after set_season(), with the values from before it.
## The trees and grass still change at once (their colours are built into
## their meshes).
func fade_terrain_season(before: Dictionary, seconds: float) -> void:
	if _terrain_mat == null or seconds <= 0.0:
		return
	if _season_tween and _season_tween.is_valid():
		_season_tween.kill()
	_season_tween = create_tween().set_parallel(true)
	for k in ["snow", "autumn", "summer"]:
		var to := float(_terrain_mat.get_shader_parameter(k))
		var from := float(before.get(k, to))
		if is_equal_approx(from, to):
			continue
		_terrain_mat.set_shader_parameter(k, from)
		_season_tween.tween_method(func(v: float): _terrain_mat.set_shader_parameter(k, v), from, to, seconds) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## The ground's season values now (for fade_terrain_season()).
func terrain_season() -> Dictionary:
	if _terrain_mat == null:
		return {}
	var out := {}
	for k in ["snow", "autumn", "summer"]:
		var v: Variant = _terrain_mat.get_shader_parameter(k)
		out[k] = float(v) if v != null else 0.0   # (unset, as on a headless run: none)
	return out


## A prop part's colour this season, or a transparent colour to hide it.
func _season_color(kind: String, p: Dictionary, base: Color, cell: Vector2i) -> Color:
	var leafy := float(p["sway"]) > 0.0
	var berry: bool = (kind == "bush" or kind == "rs_flowers") and not leafy
	match season:
		"summer":
			if leafy:
				return base.lerp(Color("6f7d34"), 0.15)
		"autumn":
			if kind == "tree_oak" and leafy:
				var turn := _hash01(cell.x, cell.y, 71)
				var fall := Color("b4561e") if turn < 0.4 else (Color("c98a24") if turn < 0.75 else Color("8e3a1c"))
				return base.lerp(fall, 0.75)
			if (kind == "bush" or kind == "rs_flowers") and leafy:
				return base.lerp(Color("7a5a2a"), 0.45)
		"winter":
			if kind == "tree_oak" and leafy:
				return Color(0, 0, 0, 0)  # bare branches
			if berry:
				return Color(0, 0, 0, 0)
			if leafy:
				return base.lerp(Color(0.9, 0.93, 0.96), 0.55)
			if kind in ["rock", "iron_rock", "gold_rock", "stump"]:
				return base.lerp(Color(0.88, 0.9, 0.94), 0.3)
			if roadside != null and kind in roadside.SOLID:
				return base.lerp(Color(0.88, 0.9, 0.94), 0.45)
	return base


func _poi_site_ok(kind: String, cell: Vector2i) -> bool:
	var t := int(_sample(cell.x, cell.y)[0])
	var near_water := false
	for o in [Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3)]:
		var tn := int(_sample(cell.x + o.x, cell.y + o.y)[0])
		if tn == WATER or tn == DEEP:
			near_water = true
	match kind:
		"lighthouse":
			return (t == SAND or t == GRASS or t == ROCK) and near_water
		"shipwreck":
			return t == SAND and near_water
		"cave":
			return t == ROCK and not near_water
		_:
			return (t == GRASS or t == FOREST) and not near_water
