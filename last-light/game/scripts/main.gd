## Islander: game loop, rules and the link between the island and the server.
extends Node3D

const World = preload("res://scripts/world.gd")
const Player = preload("res://scripts/player.gd")
const Campfire = preload("res://scripts/campfire.gd")
const Wolf = preload("res://scripts/wolf.gd")
const Trace = preload("res://scripts/trace.gd")
const Hud = preload("res://scripts/hud.gd")
const Api = preload("res://scripts/api.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const Structure = preload("res://scripts/structure.gd")
const Soldier = preload("res://scripts/soldier.gd")
const Progression = preload("res://scripts/progression.gd")
const Objectives = preload("res://scripts/objectives.gd")
const Quests = preload("res://scripts/quests.gd")
const Unlocks = preload("res://scripts/unlocks.gd")
const Rewards = preload("res://scripts/rewards.gd")
const FormationTrail = preload("res://scripts/formation_trail.gd")
const Boat = preload("res://scripts/boat.gd")
const Gear = preload("res://scripts/gear.gd")
const Raider = preload("res://scripts/raider.gd")
const Horse = preload("res://scripts/horse.gd")
const Settler = preload("res://scripts/settler.gd")
const PerfOverlay = preload("res://scripts/perf_overlay.gd")
const PerfBench = preload("res://scripts/perf_bench.gd")
const KitBatcher = preload("res://scripts/kit_batcher.gd")
const StaticBatcher = preload("res://scripts/static_batcher.gd")
const Weather = preload("res://scripts/weather.gd")
const Ambience = preload("res://scripts/ambience.gd")
const Effects = preload("res://scripts/effects.gd")
const GpuValidation = preload("res://scripts/gpu_validation.gd")
const BuildPalette = preload("res://scripts/hud_build.gd")
const Catalog = preload("res://scripts/building_catalog.gd")      # Phase 14A
const BuildMarkers = preload("res://scripts/build_markers.gd")    # Phase 14A
const Plans = preload("res://scripts/enterable_plans.gd")          # Phase 14B
const Upgrades = preload("res://scripts/upgrades.gd")              # Phase 14C
const CombatAnims = preload("res://scripts/combat_anims.gd")  # Phase 9A  # Phase 8D: the build groups
## The sun's shadow setups compared in GRAPHICS_SHADOWS.md: cascades (splits)
## and shadow-map atlas size. All keep the 70 m shadow distance.
const SUN_SHADOWS := {
	"A": {"mode": DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, "atlas": 4096, "about": "4 cascades, 4096 atlas"},
	"B": {"mode": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "atlas": 4096, "about": "2 cascades, 4096 atlas"},
	"C": {"mode": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "atlas": 2048, "about": "2 cascades, 2048 atlas"},
	"D": {"mode": DirectionalLight3D.SHADOW_ORTHOGONAL, "atlas": 2048, "about": "1 cascade, 2048 atlas"},
}
const SUN_SHADOW_DEFAULT := "C"  # chosen in GRAPHICS_SHADOWS.md
## Jobs for soldiers who aren't needed in the field. They work near the barracks.
const JOBS := {
	"wood": {"name": "Woodcutters", "one": "woodcutter", "gives": {"wood": 3}},
	"stone": {"name": "Quarrymen", "one": "quarryman", "gives": {"stone": 3}},
	"farm": {"name": "Farmers", "one": "farmer", "gives": {}},
}
const WORK_RADIUS := 380.0  # workers find trees, rocks and fields this close to the barracks
const FARMER_TEND := 2.0  # seconds of growth a farmer adds to a field with each stroke (doubles its pace)
const HOUSE_BEDS := 2  # settlers per cottage
const SETTLER_FOOD := 2  # food each settler eats every morning, from your chests
const SETTLER_TAX := 2  # gold each fed settler pays every morning
const SETTLER_FOODS := ["wheat", "bread", "berries", "cooked_meat", "smoked_meat"]
const DEFENCES := ["archer_tower", "spike_trap", "oil_gate"]
const HERDS := 7  # herds of wild horses around the main island
const HERD_SIZE := 3
const MAX_TAME_HORSES := 10
const Art = preload("res://scripts/art.gd")
const CAMP_NAMES := ["the Ashfang camp", "the Blackmoor camp", "the Redhand camp", "the Wolfstone camp",
	"the Ironbrook camp", "the Crowhill camp", "the Saltmarsh camp", "the Gallows Oak camp"]
const PURGE_MIN_GOLD := 50  # gold a vault needs before you can start a purge
const PURGE_STEAL := 3  # gold a raider grabs with each blow at the vault
const PURGE_REACH := 130.0
const PURGE_WAVE_GIVE_UP := 210.0  # seconds before a stuck wave flees  # purge raiders turn on defenders closer than this
const MAIN_CAMPS := 8  # raider camps scattered over the main island
const BASE_SAFE_RADIUS := 320.0  # no camp is manned, and no wolf appears, this close to your buildings
const CAMP_REGROUP_DAYS := 8  # a cleared islet camp is retaken after this many days
const Audio = preload("res://scripts/audio.gd")
const Poi = preload("res://scripts/poi.gd")

## Tools you keep once made, and the player property that records each one.
const TOOLS := {"spear": "has_spear", "iron_spear": "iron_spear", "axe": "has_axe", "pickaxe": "has_pickaxe",
	"armour": "armour", "lantern": "lantern"}
const TOOL_NAMES := {"spear": "spear", "iron_spear": "iron spear", "axe": "axe", "pickaxe": "pickaxe",
	"armour": "iron armour", "lantern": "lantern"}
const DISCOVER_RADIUS := 110.0  # game pixels

const BUILD_RANGE := 8  # tiles from the player
const SEASONS := ["spring", "summer", "autumn", "winter"]
const DAYS_PER_SEASON := 3  # a year is 12 days
const SEASON_FADE := 20.0   # Phase 6E: seconds for the ground to turn to a new season
const SEASON_NEWS := {
	"spring": "Spring. The ice breaks up and the island turns green again.",
	"summer": "Summer. Warm nights, golden meadows.",
	"autumn": "Autumn. The leaves turn, and bushes are heavy with berries. Stock up before winter.",
	"winter": "Winter. Snow falls, lakes freeze over and nothing grows. The nights are bitter: keep fires burning.",
}
const AXE_WOOD := 20  # wood per hit with an axe in hand (1 by hand)
const PICK_STONE := 20  # stone per hit with a pickaxe in hand
const PICK_ORE := 20  # iron ore or gold per hit with a pickaxe in hand
const UNDO_SECONDS := 60.0  # take a building down this soon after building it: full refund
const MAX_TORCH_POSTS := 24  # lights are expensive in the browser renderer

const ISLAND_ID := 1  # the permanent island, as the server knows it
const WORLD_SEED := 20261119  # the island's shape never changes
const SAVE_INTERVAL := 6.0  # seconds between autosaves
const CLOUD_INTERVAL := 15.0  # seconds between uploads of the save to the server

const DAY_LENGTH := 960.0  # seconds of real time per in-game day (16 minutes)
## Cold and darkness build up at this pace, so a long night costs about as much
## warmth and sanity as the old 4-minute day did. Hunger stays tied to real time.
const NIGHT_PACE := 240.0 / DAY_LENGTH
const INTERACT_RADIUS := 26.0
const ITEM_NAMES := {
	"wood": "wood", "stone": "stone", "berries": "berries",
	"raw_meat": "raw meat", "cooked_meat": "cooked meat", "smoked_meat": "smoked meat", "stew": "hearty stew",
	"ore": "iron ore", "iron": "iron", "hide": "wolf hide", "salve": "healing salve", "gold": "gold", "steel": "steel",
	"wheat": "wheat", "bread": "bread",
}
const RECIPES := {
	"campfire": {"wood": 5, "stone": 3},
	"torch": {"wood": 2},
	"spear": {"wood": 3, "stone": 2},
}
const NAME_A := ["Ashen", "Hollow", "Weeping", "Silent", "Drowned", "Ember", "Pale", "Thorn", "Grey", "Lantern", "Salt", "Gloam"]
const NAME_B := ["Isle", "Reach", "Shoal", "Haven", "Rock", "Atoll", "Key", "Holm", "Skerry", "Strand"]

var world: World
var player: Player
var hud: Hud
var api: Api
var camera: Camera3D
var sun: DirectionalLight3D
var env: Environment
var entities: Node3D
var zoom := 1.0
var weather: CPUParticles3D
## Phase 6A: the weather (scripts/weather.gd), or null with ?weather=0.
var weather_ctl: Node3D = null
## Phase 6C: the ambient sound (scripts/ambience.gd), or null with ?ambience=0.
var ambience: Node = null
## Phase 6D: environmental effects (scripts/effects.gd), or null with ?effects=0.
var effects: Node3D = null
## Phase 6E: the light atmosphere setting (half the weather's and effects' particles).
var atmosphere_light := false
## Phase 6E: the frame the light was last set in (_update_lighting()), so the
## weather doesn't set it a second time in the same frame.
var lit_frame := -1
var _effects_url_quality := 1.0
var cam_yaw := 0.0  # radians; the mouse turns the camera (while the game holds it)
var first_person := false  # V switches between the strategy camera and first person
var fp_pitch := -0.15  # first person: looking up (+) or down (-), in radians
const SETTINGS_PATH := "user://settings.cfg"
const EYE_HEIGHT := 1.55  # metres
const MOUSE_LOOK := 0.0028  # radians per pixel of mouse movement
## Blocking (hold the right mouse button, either view): blows from in front of
## you (within 60 degrees either side of where you face) do no harm, but each
## one costs stamina; too tired, and the blow gets through. While blocking you
## walk at half pace and can't attack or sprint.
const BLOCK_COST := 15.0  # stamina per blow blocked
const BLOCK_ARC := 0.5  # cos(60 degrees): how far round the block reaches
const BLOCK_PACE := 0.5
var blocking := false
## The strategy camera follows the mouse too (as first person does): left and
## right turn it, up and down tilt it, on top of the tilt the zoom gives.
var tp_tilt := 0.0  # radians
var _tired_said_at := -10.0
var _fought_ms := -100000  # Phase 9A: when you last swung at something (the stance holds a moment after)
var sky_mat: ProceduralSkyMaterial

var seed_value := 0
var island_name := ""
var day := 1
var clock := DAY_LENGTH * 0.05
var started := false
var alive := true
var run_id := ""
var last_damage := "unknown causes"
var action_cooldown := 0.0
var attack_cooldown := 0.0
var wolf_spawn_timer := 6.0
var howled_tonight := false
var campfires: Array = []
var wolves: Array = []
var traces: Array = []
var rng := RandomNumberGenerator.new()
var life_start_day := 1  # the day this survivor woke up
var home := Vector2.INF  # the last campfire you built: where you wake after dying
var _resumed := false
var _save_timer := 0.0
var _read_ids: Dictionary = {}  # notes and graves already read
var _auth_retried := false
var _js_save_callback: Variant = null
var _last_save: Dictionary = {}
var _cloud_timer := 0.0
var _cloud_dirty := false
var _cloud_busy := false
var _login_name := ""
var _new_username := ""
var buildings: Dictionary = {}  # Vector2i cell -> Structure node
var soldiers: Array = []
var boats: Array = []  # Boat nodes, moored where you left them
var sailing: Boat = null  # the boat you're on
var _resume_sailing := -1  # boat to put the player back on after loading
var army_mode := "follow"
## Raider camps: [{"id", "pos", "name", "islet"}], the same on every visit (from the seed).
## Raiders live in them and only ever defend them; they never come for your base.
var herds: Array = []  # [{"id", "pos"}]: where wild horses graze (from the seed)
var horses_taken := {}  # wild horse id -> true once tamed, so it doesn't reappear wild
var tame_horses: Array = []  # Horse nodes that trust you
var riding_horse: Horse = null  # the one you're on
var _wild_horses := {}  # id -> Horse grazing near you now
var _resume_riding := -1
var _horse_open: Horse = null  # the horse whose saddlebags are open
## The purge you started at a vault, or {}: {"vault": Structure, "wave", "waves",
## "stake" (gold at the start), "stolen", "timer", "from" (the side they come from)}.
var purge := {}
var purged_day := 0  # one purge a day
var _vault_open: Structure = null  # the vault whose screen is open
var settlers: Array = []  # Settler nodes living in your cottages
var taxes_last := 0  # gold the village paid at the last dawn
var _defences: Array = []  # towers, traps and oil gates
var _fields: Array = []  # farm fields
var _village_spots: Array = []  # where settlers like to go
var _village_timer := 0.0
var bench_mode := false  # the developer benchmark is running: never save
var dev_look := false  # developers: F8 switches the ranger's hood, F9 its outfit (?devlook=1)
var sun_shadow_preset := ""  # which SUN_SHADOWS preset is in use
var camps: Array = []
var camps_cleared := {}  # camp id -> the day you cleared it
var camps_found := {}  # camp id -> true once you've seen it
var _camp_guards := {}  # camp id -> raiders guarding it now
var _camp_nodes := {}  # camp id -> the camp's tents
var _wolf_kinds_seen := {}  # tougher wolves are announced the first time
var _station_open := ""  # the crafting station whose panel is open
var formation := "line"  # Z cycles: line, shield wall, wedge
## Phase 10A: the path you walked (your army forms up along it), and the
## groups marching to an order, each kept together on the way.
var army_trail = FormationTrail.new()
## Phase 10F: the last frame's AI time per system (microseconds): enemies
## (_tick_wolves), army (_tick_army), village (_tick_defences + _tick_village).
var ai_usec := {"enemies": 0, "army": 0, "village": 0}
## Phase 10F (GRAPHICS_PHASE_10F_AI_OPTIMIZATION_QA.md): NPCs beyond drawing
## distance (soldiers, settlers, wolves and raiders far from you) are updated
## every AI_FAR_EVERY frames instead of every frame, each in its own frame of
## the cycle (staggered), with all the time that passed: they walk as far,
## their cooldowns and the wheat they hoe count the same game time. Developers:
## ?aiOptimization=0 (or --aiOptimization=0) updates every NPC every frame, as before.
static var ai_optimization := true
## Phase 12A (GRAPHICS_PHASE_12A_PLAYER_PROGRESSION.md): experience, levels and
## skills (scripts/progression.gd). ?progression=0 (or --progression=0): none of
## it (no experience, no skill effects, no Progression page), and a save's
## progression is kept exactly as it was, untouched, for when it's back on.
static var use_progression := true
var prog = Progression.new()
var _prog_raw: Variant = null      # the saved progression (written back as is with ?progression=0)
var _build_pending: Array = []     # [cell, kind, built_ms]: buildings paid in experience once they stand past the undo time
var _yield_carry := {}             # the fractions of the gathering skills' extra yields, carried to the next strike
var _prog_timer := 0.0
## Phase 12B (GRAPHICS_PHASE_12B_OBJECTIVES_MILESTONES.md): objectives and
## milestones (scripts/objectives.gd), told what happens by the same calls that
## pay 12A's experience. ?objectives=0 (or --objectives=0): none of it (no
## tracking, no Journal, no rewards), and a save's objectives are written back
## exactly as they were.
static var use_objectives := true
var obj = Objectives.new()
var _obj_raw: Variant = null
var _poi_types := {}   # place id -> its type (lighthouse, shrine...), for objectives
## Phase 12C (GRAPHICS_PHASE_12C_QUESTS_MISSIONS.md): quests (scripts/quests.gd),
## built on 12B: the same events and state reads, the same claims. ?quests=0
## (or --quests=0): no quests, givers, markers or Quest log, and a save's
## quests are written back exactly as they were.
static var use_quests := true
var quests = Quests.new()
## Phase 16A (GRAPHICS_PHASE_16A_MAIN_STORYLINE.md): the main storyline told
## round 12C's main quests (story.gd). ?story=0: the quests as 12C had them
## (no chapter cards, briefings or endings); the chapters stay quests either way.
const Story = preload("res://scripts/story.gd")
static var use_story := true
var story = Story.new()
## Phase 16C (GRAPHICS_PHASE_16C_NPC_DIALOGUE.md): talking to settlers and
## soldiers (dialogue.gd, dialogue_content.gd, hud_dialogue.gd). ?dialogue=0:
## nobody to talk to, as before (the village panel and shrines as they are).
const Dialogue = preload("res://scripts/dialogue.gd")
const Lines = preload("res://scripts/dialogue_content.gd")
static var use_dialogue := true
var dialogue = Dialogue.new()   # the memory (saved)

## MP1: the multiplayer connection (net_client.gd), only with ?mp=1. Single-player
## never creates it. MP1 connects to a room and shows who is in it; nothing in the
## world is shared yet (that is MP2).
const NetClient = preload("res://scripts/net_client.gd")
const NetDebug = preload("res://scripts/hud_netdebug.gd")
const RemotePlayers = preload("res://scripts/remote_players.gd")   # MP2
const SharedWorld = preload("res://scripts/shared_world.gd")       # MP2
const SharedBuilding = preload("res://scripts/shared_building.gd")   # MP6
const SharedTrade = preload("res://scripts/shared_trade.gd")         # MP7
const WorldSession = preload("res://scripts/world_session.gd")       # MP8
const SharedProps = preload("res://scripts/shared_props.gd")       # MP4
const SharedCombat = preload("res://scripts/shared_combat.gd")     # MP5
const LobbyUI = preload("res://scripts/lobby_ui.gd")               # MP3: the multiplayer menus
var lobby_ui: Node = null
var _net_panel: Node = null
var net: Node = null
var remote_players: Node3D = null   # MP2: the other players in the room
var shared_world: Node = null       # MP2: the host's world, shared with everyone in the room
var shared_props: Node = null       # MP4: its trees, rocks and places: the room decides every strike
var shared_combat: Node = null      # MP5: the host's enemies for everyone; the room decides every blow
var _mp_props_own: Dictionary = {}  # MP4: a guest's own felled trees and searched places, set aside
## MP2: in someone else's room, you're in the host's settlement; your own is set
## aside here (buildings, where you wake, settlers) and is what gets saved.
var _mp_visiting := false
var _mp_own: Dictionary = {}
var _dialogue_raw: Variant = null
var _talk = null                # the conversation under way, or null
var _talk_npc: Node3D = null
var _talk_vp: SubViewport = null
## Voices (voice.gd): what NPCs say is spoken (the device's text-to-speech
## voices, or a murmur where there are none). ?voice=0: silent, as before.
const Voice = preload("res://scripts/voice.gd")
var voice: Node = null
var _voiced := ""   # the line last voiced (not said again when the panel redraws)
var _story_raw: Variant = null
var _quests_raw: Variant = null
var _quest_reach := {}   # place ids an active quest's current stage asks you to reach (checked as places are)
## Phase 12D (GRAPHICS_PHASE_12D_NEW_CONTENT_UNLOCKABLES.md): new content
## (scripts/unlocks.gd) that unlocks through 12A, 12B, 12C and exploration.
## ?unlockables=0 (or --unlockables=0): the new content isn't offered (no
## recipes, gear tiers, building or Catalogue), and a save's unlocks are
## written back exactly as they were. Gear or buildings you already have stay.
static var use_unlockables := true
var unlocks = Unlocks.new()
var _unlocks_raw: Variant = null
const MAX_BEACONS := 4   # (lights are expensive in the browser renderer, as for torch posts)
## Phase 12E (GRAPHICS_PHASE_12E_REWARDS_SYSTEM.md): one ledger and history for
## every reward (scripts/rewards.gd), reward cards, the Rewards page (O), and
## the rewards 12E adds: supplies at levels, charting every place of a kind,
## achievements. ?rewards=0 (or --rewards=0): none of that; the Journal's and
## Quest log's claims and a place's finds work exactly as before, and a save's
## rewards are written back exactly as they were.
static var use_rewards := true
var rewards = Rewards.new()
var _rewards_raw: Variant = null
var _rewards_busy := false     # (a reward's experience can level you up, which checks again)
const AI_FAR := 720.0          # beyond this from you (the soldiers' drawing distance): far
const AI_FAR_EVERY := 4
var ai_ticked := 0             # NPCs updated this frame (for the benchmarks)


## Whether a far NPC is updated this time; keeps the time that passed in its
## own store (ai_acc) either way, and counts its own steps (ai_n, starting at
## a point in the cycle set by its instance id: staggered, and the same
## whoever calls the tick). Returns the time to update by, or -1.
func _far_step(npc: Object, delta: float) -> float:
	var acc: float = npc.get_meta("ai_acc", 0.0) + delta
	var n: int = int(npc.get_meta("ai_n", npc.get_instance_id() % AI_FAR_EVERY)) + 1
	npc.set_meta("ai_n", n)
	if n % AI_FAR_EVERY != 0:
		npc.set_meta("ai_acc", acc)
		return -1.0
	npc.set_meta("ai_acc", 0.0)
	return acc
var marches: Array = []
var selected: Array = []  # soldiers picked with a drag box
var _sel_timer := 0.0  # Phase 8D: the selection panel refreshes four times a second, not every frame
## Phase 8D: the kit each kind of soldier carries (what soldier.gd builds on him).
const SOLDIER_KIT := {"legionary": ["Helmet", "Scutum (shield)", "Pilum (spear)"],
	"archer": ["Leather cap", "Bow", "Quiver"], "cavalry": ["Horse", "Helmet", "Lance"],
	"centurion": ["Crested helmet", "Scutum (shield)", "Hasta (spear)", "Cloak"]}
var _drag_from := Vector2.INF  # where a left-drag started (screen)
var _dragging := false
var build_mode := false
var build_index := 0
## Phase 14A (GRAPHICS_PHASE_14A_ADVANCED_BUILDING_SYSTEM.md): the building
## system's presentation and placement aids: markers on the ground (the tile,
## its state, the front a building faces, your reach, a pin from far out),
## turning buildings with a front (R, Shift+R; saved), inspecting a building
## in build mode (its card, a selection frame), a short rise and a pulse when
## something is built, categories from building_catalog.gd. Costs, health,
## the placement rules, refunds and damage are unchanged. ?buildSystem=0 (or
## --buildSystem=0): build mode as in 8D; saved facings are kept as they were.
static var use_build_system := true
var build_facing := 0          # the facing the next building takes (quarter turns)
var _markers: Node3D           # build_markers.gd (made at the first use)
var _facings_raw: Variant = null
var _target_far := false       # the mouse is past your reach (the tile in front of you is used)
var _inspected: Structure      # the building whose card shows in build mode
## Phase 14B: every tile a building covers -> that building (a building you
## walk into covers many; `buildings` stays keyed by the tile it was placed on,
## as saved).
var _cell_owner: Dictionary = {}
var _rooms: Array = []           # the buildings you can walk into (Structure)
var _room_light: OmniLight3D     # lights the room you're in (one, made at first use)
var _room_in: Structure          # the building you're inside, or null
var rooms_compact := 0           # buildings from a save that couldn't spread over their tiles
## Phase 14C (GRAPHICS_PHASE_14C_SETTLEMENT_UPGRADES.md): settlement upgrades.
## ?upgrades=0: none offered; levels in a save kept and written back as they were.
static var use_upgrades := true
var _upgrades_raw: Variant = null   # the save's "upgrades", for ?upgrades=0
var _help_cd := 0.0                 # E helping the work: a moment between strokes
const ROOM_MAX_SLOPE := 0.9      # metres of rise across a room's tiles, at most
var _ghost: Structure
var audio: Audio
var poi_nodes: Dictionary = {}  # poi id -> Poi node (built when you come near)
var poi_found: Dictionary = {}  # poi id -> true
var poi_looted: Dictionary = {}  # poi id -> true
var shrine_days: Dictionary = {}  # poi id -> the day you last rested there
var _poi_timer := 0.0
var _step_timer := 0.0
var _ghost_key := ""


func _ready() -> void:
	_setup_input()
	audio = Audio.new()
	add_child(audio)
	# Phase 6D: environmental effects (GRAPHICS_PHASE_6D_ENVIRONMENTAL_EFFECTS.md):
	# falling leaves, dust, embers, better snow. Developers: ?effects=0 is the
	# game before this phase; ?effects=low halves every count. Read first: fires
	# and your torch make their embers as they are built.
	var fx_arg := PerfOverlay.url_value("effects")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--effects="):
			fx_arg = arg.trim_prefix("--effects=")
	Effects.enabled = fx_arg != "0"
	Effects.quality = 0.5 if fx_arg == "low" else 1.0
	_effects_url_quality = Effects.quality
	rng.randomize()
	seed_value = ISLAND_ID
	var world_seed := seed_override() if seed_override() > 0 else WORLD_SEED
	island_name = make_island_name(world_seed)

	world = World.new()
	add_child(world)
	var nature := PerfOverlay.url_value("nature")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--nature="):
			nature = arg.trim_prefix("--nature=")
	if nature == "0":
		world.nature_models = false  # developers: the procedural trees, rocks and bushes, for comparing
	var building_models := PerfOverlay.url_value("buildings")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--buildings="):
			building_models = arg.trim_prefix("--buildings=")
	Structure.use_models = building_models != "0"  # developers: ?buildings=0 shows the old buildings, for comparing
	# The village buildings (GRAPHICS_VILLAGE_BUILDINGS.md): cottages, workbench,
	# smokehouse and barracks. Developers: ?village=0 shows the previous ones, for comparing.
	var village := PerfOverlay.url_value("village")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--village="):
			village = arg.trim_prefix("--village=")
	Structure.use_village = village != "0"
	var player_model := PerfOverlay.url_value("player")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--player="):
			player_model = arg.trim_prefix("--player=")
	Player.use_ranger = player_model != "0"  # developers: ?player=0 shows the old adventurer, for comparing
	var legionary_model := PerfOverlay.url_value("legionary")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--legionary="):
			legionary_model = arg.trim_prefix("--legionary=")
	var combat_flag := PerfOverlay.url_value("combatAnimations")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--combatAnimations="):
			combat_flag = arg.trim_prefix("--combatAnimations=")
	CombatAnims.enabled = combat_flag != "0"   # Phase 9A: ?combatAnimations=0 is the animation before
	var spear_shield_flag := PerfOverlay.url_value("spearShieldAnimations")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--spearShieldAnimations="):
			spear_shield_flag = arg.trim_prefix("--spearShieldAnimations=")
	CombatAnims.spear_shield = spear_shield_flag != "0"
	var formations_flag := PerfOverlay.url_value("formations")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--formations="):
			formations_flag = arg.trim_prefix("--formations=")
	# Phase 10A: ?formations=0 is the soldiers' movement and formations as before.
	Soldier.use_formations = formations_flag != "0"
	var enemy_ai_flag := PerfOverlay.url_value("enemyAI")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--enemyAI="):
			enemy_ai_flag = arg.trim_prefix("--enemyAI=")
	Wolf.use_ai = enemy_ai_flag != "0"
	var routines_flag := PerfOverlay.url_value("villagerRoutines")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--villagerRoutines="):
			routines_flag = arg.trim_prefix("--villagerRoutines=")
	Settler.use_routines = routines_flag != "0"
	var patrol_flag := PerfOverlay.url_value("guardPatrol")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--guardPatrol="):
			patrol_flag = arg.trim_prefix("--guardPatrol=")
	Soldier.use_patrol = patrol_flag != "0"   # Phase 10D: ?guardPatrol=0 is guard duty as before   # Phase 10C: ?villagerRoutines=0 is the settlers' wandering as before   # Phase 10B: ?enemyAI=0 is the wolves' and raiders' AI as before
	var aiopt_flag := PerfOverlay.url_value("aiOptimization")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--aiOptimization="):
			aiopt_flag = arg.trim_prefix("--aiOptimization=")
	# Phase 10F: ?aiOptimization=0 is the AI's updates as before (every NPC every frame).
	ai_optimization = aiopt_flag != "0"
	Soldier.stuck_recovery = ai_optimization
	# Phase 14B: soldiers find a way round buildings in their way. ?soldierPaths=0: as before.
	var sp_flag := PerfOverlay.url_value("soldierPaths")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--soldierPaths="):
			sp_flag = arg.trim_prefix("--soldierPaths=")
	Soldier.use_paths = sp_flag != "0"
	# At the helm and the road from your base (GRAPHICS_BASE_ROAD_SHIP_HELM.md).
	var helm_flag := PerfOverlay.url_value("helm")
	var road_flag := PerfOverlay.url_value("baseRoad")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--helm="):
			helm_flag = arg.trim_prefix("--helm=")
		if arg.begins_with("--baseRoad="):
			road_flag = arg.trim_prefix("--baseRoad=")
	Player.use_helm = helm_flag != "0"
	# Phase 14D (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): walls and gates. ?defences=0: as before.
	var def_flag := PerfOverlay.url_value("defences")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--defences="):
			def_flag = arg.trim_prefix("--defences=")
	Structure.use_defences = def_flag != "0"
	# Wall-walk: you and your soldiers on top of the walls. ?wallWalk=0: as before.
	var ww_flag := PerfOverlay.url_value("wallWalk")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--wallWalk="):
			ww_flag = arg.trim_prefix("--wallWalk=")
	use_wall_walk = ww_flag != "0" and Structure.use_defences
	# Phase 14E (GRAPHICS_PHASE_14E_PRODUCTION_BUILDINGS.md): production buildings. ?production=0: as before.
	var prod_flag := PerfOverlay.url_value("production")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--production="):
			prod_flag = arg.trim_prefix("--production=")
	Structure.use_production = prod_flag != "0"
	Plans.use_production = Structure.use_production
	Soldier.use_wall_walk = use_wall_walk
	var up_flag := PerfOverlay.url_value("upgrades")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--upgrades="):
			up_flag = arg.trim_prefix("--upgrades=")
	use_upgrades = up_flag != "0"
	Boat.use_helm = helm_flag != "0"
	load("res://scripts/village_paths.gd").base_road_on = road_flag != "0"
	Settler.cheap_updates = ai_optimization
	var prog_flag := PerfOverlay.url_value("progression")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--progression="):
			prog_flag = arg.trim_prefix("--progression=")
	use_progression = prog_flag != "0"
	var obj_flag := PerfOverlay.url_value("objectives")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--objectives="):
			obj_flag = arg.trim_prefix("--objectives=")
	use_objectives = obj_flag != "0"
	obj.state_fn = _obj_state
	var quest_flag := PerfOverlay.url_value("quests")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quests="):
			quest_flag = arg.trim_prefix("--quests=")
	use_quests = quest_flag != "0"
	quests.state_fn = _obj_state
	var story_flag := PerfOverlay.url_value("story")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--story="):
			story_flag = arg.trim_prefix("--story=")
	use_story = story_flag != "0" and use_quests
	var dlg_flag := PerfOverlay.url_value("dialogue")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dialogue="):
			dlg_flag = arg.trim_prefix("--dialogue=")
	use_dialogue = dlg_flag != "0"
	var unlock_flag := PerfOverlay.url_value("unlockables")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--unlockables="):
			unlock_flag = arg.trim_prefix("--unlockables=")
	use_unlockables = unlock_flag != "0"
	var reward_flag := PerfOverlay.url_value("rewards")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rewards="):
			reward_flag = arg.trim_prefix("--rewards=")
	use_rewards = reward_flag != "0"
	var bs_flag := PerfOverlay.url_value("buildSystem")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--buildSystem="):
			bs_flag = arg.trim_prefix("--buildSystem=")
	use_build_system = bs_flag != "0"
	Structure.use_facing = use_build_system
	# Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): buildings you walk
	# into. ?enterable=0: every building as before (one tile, its old model).
	var enter_flag := PerfOverlay.url_value("enterable")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--enterable="):
			enter_flag = arg.trim_prefix("--enterable=")
	Structure.use_enterable = enter_flag != "0"
	load("res://scripts/hud_building.gd").with_costs = use_build_system   # (Phase 14A: the card's cost row)
	Player.use_shields = use_unlockables   # Phase 12D: shields are 12D's (a saved one is kept with it off)
	Soldier.FORMATIONS = Soldier.FORMATIONS_10A if Soldier.use_formations else ["line", "shield wall", "wedge"]   # Phase 9B: ?spearShieldAnimations=0 is the spear and shield of 9A
	Soldier.use_legionary_model = legionary_model != "0"  # developers: ?legionary=0 shows the old legionary, for comparing
	var centurion_model := PerfOverlay.url_value("centurion")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--centurion="):
			centurion_model = arg.trim_prefix("--centurion=")
	Soldier.use_centurion_model = centurion_model != "0"  # developers: ?centurion=0 shows the old centurion, for comparing
	var sword_models := PerfOverlay.url_value("swords")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--swords="):
			sword_models = arg.trim_prefix("--swords=")
	Player.use_new_weapons = sword_models != "0"  # developers: ?swords=0 shows the old swords and axes, for comparing
	Raider.use_new_weapons = Player.use_new_weapons
	for item in ["spears", "shields"]:
		var flag := PerfOverlay.url_value(item)
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--%s=" % item):
				flag = arg.trim_prefix("--%s=" % item)
		# developers: ?spears=0 and ?shields=0 (each on its own) show the old spears and shields, for comparing
		if item == "spears":
			Player.use_new_spears = flag != "0"
			Soldier.use_new_spears = flag != "0"
		else:
			Soldier.use_new_shields = flag != "0"
			Raider.use_new_shields = flag != "0"
	# The player's look (the ranger only), for trying the appearance options:
	# ?hood=down&skin=light|medium|tan|dark|deep&outfit=earth&backpack=0. Not saved.
	# PE1 step 2: without them, the look chosen in the character screen (kept in this
	# browser's profile, and in the save, which goes to the cloud with it).
	var look_options := {}
	for key in ["hood", "skin", "outfit", "backpack"]:
		var value: String = PerfOverlay.url_value(key)
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--%s=" % key):
				value = arg.trim_prefix("--%s=" % key)
		if value != "":
			look_options[key] = value
	_look_from_url = not look_options.is_empty()
	Player.appearance = Player.Appearance.from_options(look_options) if _look_from_url else Player.Appearance.clean(_profile_look())
	# Developers: ?devlook=1 (or --devlook=1) lets F8 switch the hood up and
	# down (GRAPHICS_PLAYER_HOOD.md) and F9 the outfit (GRAPHICS_PLAYER_OUTFITS.md)
	# while playing, to compare them.
	var dev_look_flag := PerfOverlay.url_value("devlook")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--devlook="):
			dev_look_flag = arg.trim_prefix("--devlook=")
	dev_look = dev_look_flag != "" and dev_look_flag != "0"
	# Phase 5A: the textured terrain (GRAPHICS_PHASE_5A_TERRAIN.md). Developers:
	# ?terrain=0 shows the original terrain look, for comparing (same world).
	var terrain_look := PerfOverlay.url_value("terrain")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--terrain="):
			terrain_look = arg.trim_prefix("--terrain=")
	world.terrain_detail = terrain_look != "0"
	# Phase 5B.1: the upgraded water surface (GRAPHICS_PHASE_5B1_WATER_SURFACE.md).
	# Developers: ?water=0 shows the original water look, for comparing (same world).
	var water_look := PerfOverlay.url_value("water")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--water="):
			water_look = arg.trim_prefix("--water=")
	world.water_detail = water_look != "0"
	# Phase 5B.3: water depth and the ground under it (GRAPHICS_PHASE_5B3_WATER_DEPTH.md).
	# Developers: ?waterDepth=0 turns off only those effects, for comparing.
	var depth_look := PerfOverlay.url_value("waterDepth")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--waterDepth="):
			depth_look = arg.trim_prefix("--waterDepth=")
	world.water_depth = depth_look != "0"
	# Phase 5B.2: the shoreline (GRAPHICS_PHASE_5B2_SHORELINE.md). Developers:
	# ?shore=0 turns off only the swash and surf, for comparing.
	var shore_look := PerfOverlay.url_value("shore")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shore="):
			shore_look = arg.trim_prefix("--shore=")
	world.shore_fx = shore_look != "0"
	# Phase 5C.1: dirt roads and trails (GRAPHICS_PHASE_5C1_ROADS_PATHS.md).
	# Developers: ?roads=0 gives the island without them, for comparing.
	var roads_look := PerfOverlay.url_value("roads")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--roads="):
			roads_look = arg.trim_prefix("--roads=")
	world.roads_on = roads_look != "0"
	# Phase 5C.2: road surfaces, cobbles and village paths (GRAPHICS_PHASE_5C2_ROAD_SURFACES.md).
	# Developers: ?roadSurface=0 gives the 5C.1 roads, for comparing.
	var surface_look := PerfOverlay.url_value("roadSurface")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--roadSurface="):
			surface_look = arg.trim_prefix("--roadSurface=")
	world.road_surface = surface_look != "0"
	# Phase 5C.4: roadside details (GRAPHICS_PHASE_5C4_ROADSIDE_DETAILS.md).
	# Developers: ?roadside=0 gives the 5C.2 roads, for comparing.
	var roadside_look := PerfOverlay.url_value("roadside")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--roadside="):
			roadside_look = arg.trim_prefix("--roadside=")
	world.roadside_on = roadside_look != "0"
	# Phase 5D.1: rocks, cliffs and formations (GRAPHICS_PHASE_5D1_ROCKS_CLIFFS.md).
	# Developers: ?rocks=0 gives the 5C.4 look, for comparing.
	var rocks_look := PerfOverlay.url_value("rocks")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rocks="):
			rocks_look = arg.trim_prefix("--rocks=")
	world.rocks_on = rocks_look != "0"
	# Phase 5D.2: forest floor and ground vegetation (GRAPHICS_PHASE_5D2_FOREST_FLOOR.md).
	# Developers: ?forestFloor=0 gives the 5D.1 look, for comparing.
	var floor_look := PerfOverlay.url_value("forestFloor")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--forestFloor="):
			floor_look = arg.trim_prefix("--forestFloor=")
	world.forest_floor_on = floor_look != "0"
	# Phase 5D.3: abandoned props and ruins (GRAPHICS_PHASE_5D3_ENVIRONMENTAL_PROPS.md).
	# Developers: ?envProps=0 gives the 5D.2 look, for comparing.
	var env_look := PerfOverlay.url_value("envProps")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--envProps="):
			env_look = arg.trim_prefix("--envProps=")
	world.env_props_on = env_look != "0"
	# Phase 5D.5: the final polish and optimisation pass (GRAPHICS_PHASE_5D5_ENVIRONMENTAL_FINAL.md).
	# Developers: ?envPolish=0 gives the 5D.3 behaviour, for comparing.
	var polish_look := PerfOverlay.url_value("envPolish")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--envPolish="):
			polish_look = arg.trim_prefix("--envPolish=")
	world.env_polish = polish_look != "0"
	# Phase 5E.1: rendering optimisation (GRAPHICS_PHASE_5E1_RENDERING_OPTIMIZATION.md).
	# Developers: ?renderOpt=0 gives the 5D.5 rendering, for comparing.
	var opt_look := PerfOverlay.url_value("renderOpt")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--renderOpt="):
			opt_look = arg.trim_prefix("--renderOpt=")
	world.render_opt = opt_look != "0"
	Poi.bake_parts = world.render_opt
	# Phase 5E.2: level of detail by distance (GRAPHICS_PHASE_5E2_LOD_DISTANCE_OPTIMIZATION.md).
	# Developers: ?lod=0 gives the 5E.1 rendering, for comparing.
	var lod_look := PerfOverlay.url_value("lod")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lod="):
			lod_look = arg.trim_prefix("--lod=")
	world.lod_on = lod_look != "0" and world.render_opt  # builds on 5E.1: ?renderOpt=0 turns it off too
	var lod_off := PerfOverlay.url_value("lodOff")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lodOff="):
			lod_off = arg.trim_prefix("--lodOff=")
	world.lod_off = lod_off.split(",", false)
	StaticBatcher.enabled = world.render_opt
	# Shared scatter batches (GRAPHICS_SCATTER_BATCHING.md). Off by default;
	# developers: ?scatterBatch=1 draws the details, rocks and plants in shared
	# batches, to measure on a real GPU (the look is the same either way).
	var batch_look := PerfOverlay.url_value("scatterBatch")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scatterBatch="):
			batch_look = arg.trim_prefix("--scatterBatch=")
	world.scatter_batch = batch_look == "1"
	world.generate(world_seed)
	var prop_chunk_override := prop_chunk_size_override()
	if prop_chunk_override > 0:
		world.prop_chunk = prop_chunk_override
	var grouping := PerfOverlay.url_value("propgroup")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--propgroup="):
			grouping = arg.trim_prefix("--propgroup=")
	if grouping == "0":
		world.prop_grouping = false  # developers: one MultiMesh per part, for comparing
	_make_camps()
	_make_herds()

	# Phase 4E.5: soldiers' and raiders' kit drawn in batches, one per kind of
	# piece (kit_batcher.gd). Developers: ?kitbatch=0 draws each piece on its own, for comparing.
	var kit_batch := PerfOverlay.url_value("kitbatch")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--kitbatch="):
			kit_batch = arg.trim_prefix("--kitbatch=")
	KitBatcher.enabled = kit_batch != "0"
	# The galley and the shipwrecks as the modelled ship (GRAPHICS_SHIPS.md).
	# Developers: ?ships=0 shows the old galley and wrecks, for comparing.
	var ship_model := PerfOverlay.url_value("ships")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ships="):
			ship_model = arg.trim_prefix("--ships=")
	Boat.use_new_ship = ship_model != "0"
	Poi.use_new_ship = Boat.use_new_ship
	var kit_batcher := KitBatcher.new()
	kit_batcher.name = "KitBatcher"
	add_child(kit_batcher)
	# Phase 5E.1: the buildings' meshes drawn in batches (static_batcher.gd).
	var static_batcher := StaticBatcher.new()
	static_batcher.name = "StaticBatcher"
	add_child(static_batcher)
	entities = Node3D.new()
	add_child(entities)

	player = Player.new()
	player.world = world
	player.pos = world.cell_center(world.spawn_cell)
	_resumed = _apply_save(SaveGame.read())
	add_child(player)
	world.set_season(season_of(day))
	world.update_view(player.pos, true)

	camera = Camera3D.new()
	camera.fov = 50.0
	camera.far = 260.0
	add_child(camera)
	camera.make_current()
	_setup_environment()
	_make_weather()
	# Phase 6A: the weather (GRAPHICS_PHASE_6A_DYNAMIC_WEATHER.md). It follows
	# the days and seasons; developers: ?weather=rain (clear, light_rain,
	# heavy_rain, storm, fog, snow) holds one, ?weather=0 turns it off (the
	# seasonal snowflakes and leaves only, as before); ?weatherFade=5 makes a
	# change of weather take 5 seconds.
	var weather_arg := PerfOverlay.url_value("weather")
	var fade_arg := PerfOverlay.url_value("weatherFade")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--weather="):
			weather_arg = arg.trim_prefix("--weather=")
		elif arg.begins_with("--weatherFade="):
			fade_arg = arg.trim_prefix("--weatherFade=")
	if weather_arg != "0":
		weather_ctl = Weather.new()
		weather_ctl.name = "Weather"
		add_child(weather_ctl)
		weather_ctl.setup(self, "" if weather_arg == "auto" else weather_arg)
		if fade_arg != "":
			weather_ctl.transition = maxf(fade_arg.to_float(), 0.0)
	if Effects.enabled:
		effects = Effects.new()
		effects.name = "Effects"
		add_child(effects)
		effects.setup(self)
	# Phase 6E (GRAPHICS_PHASE_6E_WORLD_ATMOSPHERE_POLISH.md): the atmosphere
	# quality. Players: Settings, "Weather effects: full / light" (light halves
	# the rain, snow, leaves, dust and embers), kept in the settings file.
	# Developers: ?atmosphere=light or full overrides it for the session.
	var atm_cfg := ConfigFile.new()
	if atm_cfg.load(SETTINGS_PATH) == OK:
		atmosphere_light = str(atm_cfg.get_value("view", "atmosphere", "full")) == "light"
	var atm_arg := PerfOverlay.url_value("atmosphere")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--atmosphere="):
			atm_arg = arg.trim_prefix("--atmosphere=")
	if atm_arg in ["light", "full"]:
		atmosphere_light = atm_arg == "light"
	_apply_atmosphere_quality()
	_update_weather()
	# Phase 6C: the island's ambient sound (GRAPHICS_PHASE_6C_AMBIENT_AUDIO.md).
	# Developers: ?ambience=0 is the game without it; ?ambienceVolume=-6 sets
	# its volume (dB) for this session. Players: Settings, Ambience on/off.
	var amb_arg := PerfOverlay.url_value("ambience")
	var amb_db := PerfOverlay.url_value("ambienceVolume")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ambience="):
			amb_arg = arg.trim_prefix("--ambience=")
		elif arg.begins_with("--ambienceVolume="):
			amb_db = arg.trim_prefix("--ambienceVolume=")
	if amb_arg != "0":
		ambience = Ambience.new()
		ambience.name = "Ambience"
		add_child(ambience)
		ambience.setup(self)
		audio.use_ambient_bus()
		if amb_db != "":
			ambience.volume_db = clampf(amb_db.to_float(), -40.0, 6.0)
			ambience._apply_volume()
	# NPC voices (voice.gd). ?voice=0: silent, as before. Settings: kept in settings.cfg.
	var voice_flag := PerfOverlay.url_value("voice")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--voice="):
			voice_flag = arg.trim_prefix("--voice=")
	Voice.use_voice = voice_flag != "0"
	voice = Voice.new()
	voice.name = "Voice"
	add_child(voice)
	var vcfg := ConfigFile.new()
	if vcfg.load(SETTINGS_PATH) == OK:
		voice.enabled = bool(vcfg.get_value("voice", "on", true))
		voice.spoken = bool(vcfg.get_value("voice", "spoken", true))
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK and bool(cfg.get_value("view", "first_person", false)):
		set_first_person(true, false)
	if is_desktop():
		# The desktop app (WINDOWS_DESKTOP_EXPORT_REPORT.md): closing the window saves
		# (and uploads, for an account) first; full screen as it was last time.
		get_tree().auto_accept_quit = false
		if bool(cfg.get_value("display", "fullscreen", false)):
			set_fullscreen(true, false)
	_update_camera(1.0)

	hud = Hud.new()
	add_child(hud)
	api = Api.new()
	add_child(api)

	hud.set_island(island_name, "a permanent island")
	hud.setup_maps(world, _map_markers)
	hud.set_feedback_camera(camera)   # Phase 8F
	hud.feedback_audio = audio
	hud.setup_hotbar(_on_hotbar_slot)
	hud.set_backpack_action(_open_inventory)
	hud.set_crosshair(first_person)
	if _resume_riding >= 0 and _resume_riding < tame_horses.size():
		_mount(tame_horses[_resume_riding])  # you saved in the saddle
	if _resume_sailing >= 0 and _resume_sailing < boats.size():
		_board(boats[_resume_sailing])  # you saved while afloat
	_update_pois(0.0, true)
	_hook_page_unload()
	_update_lighting()
	_refresh_hud()
	# Developer tools, off for players (see perf_overlay.gd).
	if PerfOverlay.enabled():
		var overlay: PerfOverlay = PerfOverlay.new()
		overlay.shown = PerfOverlay.requested()
		add_child(overlay)
	if GpuValidation.requested():
		add_child(GpuValidation.new())  # developers: ?gpuval=1, the real-GPU test of the nature models
	elif PerfBench.requested():
		add_child(PerfBench.new())
	_setup_multiplayer()

	if api.player_name == "":
		_show_welcome()
	elif not hud.menus_classic:
		_open_title()   # Phase 8E: the title screen, with Continue
	else:
		_begin_run()


func _show_welcome() -> void:
	if not hud.menus_classic:
		_open_title()   # Phase 8E: the welcome is the title screen, with the name field
		return
	var buttons := PackedStringArray(["Begin"])
	if api.is_online():
		buttons.append("I have an account")
	hud.open_dialog("Islander",
		"You wake on the cold sand of %s. Others have washed up here before you, and some never left.\n\nWhat should the island remember you as?" % island_name,
		buttons, _on_name_chosen, "Your name", 20, false)


# ---------- Setup ----------

## Run with `-- --seed=12345` to explore a different island shape (offline only makes sense).
static func seed_override() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			return arg.trim_prefix("--seed=").to_int()
	return 0


static func make_island_name(s: int) -> String:
	var r := RandomNumberGenerator.new()
	r.seed = s
	return "%s %s" % [NAME_A[r.randi() % NAME_A.size()], NAME_B[r.randi() % NAME_B.size()]]


func _setup_input() -> void:
	_bind("move_up", [KEY_W, KEY_UP])
	_bind("move_down", [KEY_S, KEY_DOWN])
	_bind("move_left", [KEY_A, KEY_LEFT])
	_bind("move_right", [KEY_D, KEY_RIGHT])
	_bind("interact", [KEY_E])
	_bind("jump", [KEY_SPACE])    # jump (on the ground only)
	_bind("attack", [])           # the left mouse button (added below)
	_bind("eat", [KEY_F])
	_bind("slot_1", [KEY_1])
	_bind("slot_2", [KEY_2])
	_bind("slot_3", [KEY_3])
	_bind("slot_4", [KEY_4])
	_bind("slot_5", [KEY_5])
	_bind("craft_campfire", [KEY_C])
	_bind("craft_torch", [KEY_R])
	_bind("inventory", [KEY_I, KEY_TAB])
	_bind("view", [KEY_V])
	_bind("sprint", [KEY_SHIFT])
	_bind("formation", [KEY_Z])
	_bind("select_army", [KEY_Y])
	_bind("write_note", [KEY_N])
	_bind("leave_stash", [KEY_G])
	_bind("help", [KEY_H])
	_bind("menu", [KEY_ESCAPE])
	_bind("build", [KEY_B])
	_bind("demolish", [KEY_X])
	_bind("army", [KEY_T])
	_bind("map", [KEY_M])
	_bind("use_salve", [KEY_Q])
	_bind("character", [KEY_K])   # Phase 8C: the character screen
	_bind("journal", [KEY_J])     # Phase 12B: the Journal (objectives and milestones)
	_bind("quests", [KEY_L])      # Phase 12C: the Quest log
	_bind("catalogue", [KEY_U])   # Phase 12D: the Catalogue of unlockables
	_bind("upgrade", [KEY_P])     # Phase 14C: upgrade the building next to you
	_bind("rewards", [KEY_O])     # Phase 12E: the Rewards page (achievements, history)
	if not InputMap.has_action("block"):
		InputMap.add_action("block")   # hold the right mouse button
		var right := InputEventMouseButton.new()
		right.button_index = MOUSE_BUTTON_RIGHT
		InputMap.action_add_event("block", right)
	if not InputMap.action_get_events("attack").any(func(e): return e is InputEventMouseButton):
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("attack", click)


func _bind(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return  # already set up (the scene was reloaded)
	InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _on_name_chosen(choice: int, text: String) -> void:
	if choice == 1:
		_start_login(true)
		return
	api.set_player_name(text if text != "" else "Wanderer")
	_begin_run()


func _begin_run() -> void:
	started = true
	if PerfOverlay.url_value("talktest") == "1" and use_dialogue:
		_talk_test_setup()   # Phase 16C: the browser test (perf/run_dialogue_test.cjs)
	if PerfOverlay.url_value("entertest") == "1" and Structure.use_enterable:
		_enter_test_setup()   # Phase 14B: the browser test (perf/run_enterable_test.cjs)
	if use_story and not _resumed and not story.seen.has("prologue"):
		_story_card("prologue", false)   # Phase 16A: the story begins
	_quest_start_main()   # Phase 12C: the story's chapter (if none is under way)
	_story_resume()   # Phase 16A: a chapter under way not yet introduced (a save from before 16A)
	_unlock_check()   # Phase 12D: what's already earned (an older save) unlocks now
	_rewards_check()   # Phase 12E: likewise, rewards already earned are paid now
	if _resumed:
		hud.toast("Welcome back. Day %d on %s." % [day, island_name])
	else:
		hud.toast("Day %d on %s. Gather wood and stone before nightfall." % [day, island_name])
	var best := api.local_best(seed_value)
	if best >= 0:
		hud.toast("Your best on this island: %d day%s." % [best, "" if best == 1 else "s"])
	if not api.is_online():
		hud.set_connection("Offline: no island server configured.")
		return
	hud.set_connection("Reaching the island server…")
	api.ensure_registered(_on_registered)


func _on_registered(ok: bool) -> void:
	if not ok:
		hud.set_connection("Offline: couldn't reach the island server.")
		return
	hud.set_connection("Online as %s" % api.player_name)
	if run_id == "":
		api.start_run(seed_value, _on_run_started)
	api.fetch_account(_on_account_checked)
	api.fetch_save(_on_cloud_checked)
	api.fetch_traces(seed_value, _on_traces_loaded)


func _on_run_started(ok: bool, data: Variant) -> void:
	if ok:
		run_id = str(data.get("run_id", ""))
		save_game()
	elif int(data.get("status", 0)) == 401 and not _auth_retried:
		# The server no longer knows our token; sign up again once.
		_auth_retried = true
		api.ensure_registered(_on_reregistered)
	else:
		hud.set_connection("Online, but this run won't be recorded (%s)." % str(data.get("error", "error")))


func _on_reregistered(ok: bool) -> void:
	if ok:
		api.start_run(seed_value, _on_run_started)


func _on_traces_loaded(ok: bool, data: Variant) -> void:
	if not ok:
		return
	var list: Variant = data.get("traces", [])
	if typeof(list) != TYPE_ARRAY:
		return
	var count := 0
	for d in list:
		if typeof(d) == TYPE_DICTIONARY:
			_spawn_trace(d)
			count += 1
	if count > 0:
		hud.toast("Others have been here. You spot signs of %d visitor%s." % [count, "" if count == 1 else "s"])


func _spawn_trace(d: Dictionary) -> void:
	var kind := str(d.get("kind", ""))
	var pos := Vector2(float(d.get("x", 0)), float(d.get("y", 0)))
	if kind == "camp":
		if _nearest(campfires, pos, 20.0) != null:
			return  # one of your own fires, already loaded from your save
		_add_campfire(pos, 0.0, str(d.get("player_name", "someone")))
	elif kind == "grave" or kind == "note" or kind == "stash" or kind == "bag":
		var t: Trace = Trace.new()
		t.world = world
		t.setup(d)
		t.was_read = _read_ids.has(t.trace_id())
		entities.add_child(t)
		traces.append(t)


# ---------- Main loop ----------

func _process(delta: float) -> void:
	world.update_view(player.pos)
	audio.update_mix(night_amount(), delta)
	_update_pois(delta)
	player.tick_visuals(delta)
	if _talk != null:
		_talk_tick(delta)   # Phase 16C
	elif _talk_test != null and is_instance_valid(_talk_test):
		_talk_test.pos = player.pos + Vector2(0, -14)   # (the browser test: held in front of you)
	if started and alive:
		_save_timer += delta
		if _save_timer >= SAVE_INTERVAL:
			save_game()
	_cloud_timer += delta
	if _cloud_dirty and _cloud_timer >= CLOUD_INTERVAL:
		_upload_save()
	if started and alive and not hud.is_modal():
		_advance_clock(delta)
		# Up on the keyboard always means away from the camera, however it's turned.
		var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down").rotated(-cam_yaw)
		# Right mouse held: block (not on horseback or afloat).
		blocking = Input.is_action_pressed("block") and riding_horse == null and sailing == null
		if sailing != null and Player.use_helm:
			# At the helm: W/S sail on and slow, A/D put the helm over.
			var raw := Input.get_vector("move_left", "move_right", "move_up", "move_down")
			player.sail(-raw.y, raw.x, delta)
			sailing.steer = player.steer
		elif blocking:
			player.move(dir, delta * BLOCK_PACE, false)   # half pace, no sprint
		else:
			player.move(dir, delta, Input.is_action_pressed("sprint"))
		if not player.sprinting:
			player.recover_stamina(delta)
		_tick_boat()
		_tick_riding()
		_tick_horses(delta)
		if first_person and not (sailing != null and Player.use_helm):
			player.facing = _look_2d()  # you face where you look, even when stepping sideways
		if player.landed:
			audio.play("step", player.position, -12.0, 0.15)   # (back on your feet)
		if dir != Vector2.ZERO and sailing == null and not player.airborne:
			_step_timer -= delta
			if _step_timer <= 0.0:
				_step_timer = 0.3
				audio.play("step", player.position, -16.0, 0.15)
		action_cooldown = maxf(action_cooldown - delta, 0.0)
		attack_cooldown = maxf(attack_cooldown - delta, 0.0)
		for fire in campfires:
			fire.tick(delta)
		_tick_survival(delta)
		_tick_progression(delta)
		# Phase 10F: each AI system's time this frame (microseconds), for the
		# benchmarks and the developer overlay. Four clock reads a frame.
		var ai_t0 := Time.get_ticks_usec()
		ai_ticked = 0
		_tick_wolves(delta)
		var ai_t1 := Time.get_ticks_usec()
		_tick_army(delta)
		var ai_t2 := Time.get_ticks_usec()
		_tick_defences(delta)
		_tick_village(delta)
		_tick_upgrades(delta)   # Phase 14C
		_tick_gates(delta)      # Phase 14D
		if Structure.use_production:
			_sync_hoards(delta)   # Phase 14E
		if _wall_walk_dirty:
			_refresh_wall_walk()
		var ai_t3 := Time.get_ticks_usec()
		ai_usec["enemies"] = ai_t1 - ai_t0
		ai_usec["army"] = ai_t2 - ai_t1
		ai_usec["village"] = ai_t3 - ai_t2
		_sel_timer += delta
		if _sel_timer >= 0.25 and (not selected.is_empty() or hud.is_selection_open()):
			_refresh_selection_panel()
		_update_hint()
		_update_build_preview()
		if player.health <= 0.0:
			_die()
	elif started and shared_combat != null and shared_combat.is_host():
		# MP5: the host's game runs the party's enemies even while its own survivor
		# is down or a menu is open (the others are still fighting them).
		_tick_wolves(delta)
	# Phase 9A: the player's stance: on guard near an enemy or just after a fight, blocking.
	player.combat_near = started and alive and (_nearest(wolves, player.pos, 150.0) != null or Time.get_ticks_msec() - _fought_ms < 2500)
	player.block_pose = blocking
	_update_camera(delta)
	_update_rooms_view(delta)   # Phase 14B
	if weather:
		weather.global_position = camera.global_position + Vector3(0, 9, 0)
	player.place_view_model(camera, delta)
	_update_mouse_mode()
	if not (started and alive) or hud.is_modal():
		blocking = false
	hud.set_play_note("Blocking" if blocking else _look_note(), blocking)
	_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	var dev_key := event as InputEventKey
	if dev_look and dev_key and dev_key.pressed and not dev_key.echo and dev_key.keycode == KEY_F8 \
			and player and player._look_mesh:
		Player.appearance["headgear"] = "none" if Player.appearance.get("headgear", "hood") == "hood" else "hood"
		Player.appearance = Player.Appearance.clean(Player.appearance)
		player.set_look(Player.appearance)
		hud.toast("Hood %s (developer view, F8)" % ("up" if Player.appearance["hood"] else "down"))
		get_viewport().set_input_as_handled()
		return
	if dev_look and dev_key and dev_key.pressed and not dev_key.echo and dev_key.keycode == KEY_F9 \
			and player and player._look_mesh:
		var outfits: Array = Player.Appearance.OUTFITS
		var next: String = outfits[(outfits.find(str(Player.appearance.get("outfit", "ranger"))) + 1) % outfits.size()]
		Player.appearance["clothing"] = "earth" if next == "earth" else "green"
		Player.appearance = Player.Appearance.clean(Player.appearance)
		player.set_look(Player.appearance)
		hud.toast("Outfit: %s (developer view, F9)" % Player.Appearance.OUTFIT_NAMES[next])
		get_viewport().set_input_as_handled()
		return
	var drag := event as InputEventMouseMotion
	# The mouse turns the camera in both views while it is held by the game
	# (the right button is for blocking now; Alt lets go of the mouse).
	if drag and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam_yaw = wrapf(cam_yaw - drag.relative.x * MOUSE_LOOK, -PI, PI)
		if first_person:
			fp_pitch = clampf(fp_pitch - drag.relative.y * MOUSE_LOOK, -1.35, 1.25)
		else:
			tp_tilt = clampf(tp_tilt + drag.relative.y * MOUSE_LOOK, -0.3, 0.45)
		return
	var wheel := event as InputEventMouseButton
	# A click first grabs the mouse (browsers only allow that on a click); that click doesn't attack.
	if wheel and wheel.pressed and wheel.button_index == MOUSE_BUTTON_LEFT and _wants_mouse() \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
		return
	if wheel and wheel.pressed and not first_person:
		if wheel.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clampf(zoom - 0.12, 0.55, 3.2)
		elif wheel.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clampf(zoom + 0.12, 0.55, 3.2)
	if not started or not alive or hud.is_modal():
		return
	if build_mode and _build_input(event):
		return
	if not build_mode and _army_input(event):
		return
	if event.is_action_pressed("map"):
		hud.toggle_map()
	elif event.is_action_pressed("use_salve"):
		_use_salve()
	elif event.is_action_pressed("build"):
		_set_build_mode(true)
	elif event.is_action_pressed("army"):
		_toggle_army_mode()
	elif event.is_action_pressed("interact", true):
		_interact()
	elif event.is_action_pressed("attack", true):
		_attack()
	elif event.is_action_pressed("jump"):
		_jump()
	elif event.is_action_pressed("eat"):
		_eat()
	elif event.is_action_pressed("craft_campfire"):
		_craft("campfire")
	elif event.is_action_pressed("craft_torch"):
		_craft("torch")
	elif event.is_action_pressed("formation"):
		_cycle_formation()
	elif event.is_action_pressed("select_army"):
		_set_selection(soldiers.duplicate())
		hud.toast("Whole army selected (%d). Middle-click the ground to send them." % selected.size() if not selected.is_empty() else "You have no soldiers yet.")
	elif event.is_action_pressed("view"):
		set_first_person(not first_person)
	elif event.is_action_pressed("inventory"):
		_open_inventory()
	elif event.is_action_pressed("character"):
		_open_character()
	elif event.is_action_pressed("journal"):
		_open_journal()
	elif event.is_action_pressed("quests"):
		_open_quests()
	elif event.is_action_pressed("catalogue"):
		_open_catalogue()
	elif event.is_action_pressed("rewards"):
		_open_rewards()
	elif event.is_action_pressed("upgrade") and use_upgrades:
		var near := _nearest(buildings.values(), player.pos, 30.0)   # Phase 14C: P upgrades the building next to you
		if near != null:
			_try_upgrade(near)
		else:
			hud.toast("Stand next to one of your buildings and press P to upgrade it.")
	elif event.is_action_pressed("demolish"):
		_ask_demolish()
	elif _slot_pressed(event) >= 0:
		_on_hotbar_slot(_slot_pressed(event))
	elif event.is_action_pressed("write_note"):
		_write_note()
	elif event.is_action_pressed("leave_stash"):
		_leave_stash()
	elif event.is_action_pressed("help"):
		hud.toggle_help()
	elif event.is_action_pressed("menu"):
		_open_menu()


# ---------- Time of day ----------

## 0 during the day, 1 in the dead of night, in between at dusk and dawn.
func night_amount() -> float:
	var t := clock / DAY_LENGTH
	if t < 0.58:
		return 0.0
	if t < 0.68:
		return (t - 0.58) / 0.10
	if t < 0.92:
		return 1.0
	return 1.0 - (t - 0.92) / 0.08


func is_night() -> bool:
	return night_amount() > 0.6


func time_label() -> String:
	return "%s  ·  %s" % [_time_of_day(), world.season.capitalize()]


func _time_of_day() -> String:
	var t := clock / DAY_LENGTH
	if t < 0.25:
		return "Morning"
	if t < 0.5:
		return "Afternoon"
	if t < 0.62:
		return "Evening"
	if t < 0.92:
		return "Night"
	return "Dawn"


func _advance_clock(delta: float) -> void:
	var was_night := is_night()
	clock += delta
	if clock >= DAY_LENGTH:
		clock -= DAY_LENGTH
		day += 1
		if _mp_world_day >= 0:
			_mp_world_day += 1   # (MP4: the host's day moves on with its clock, which ours follows)
		howled_tonight = false
		if _mp_props_own.is_empty():
			world.regrow(day)   # (MP4: a guest's visited world grows back with the room's day)
		player.sanity = minf(player.sanity + 10.0, 100.0)
		hud.toast("Dawn of day %d. You made it through the night." % day)
		if alive and use_progression and day > prog.dawn_day:
			prog.dawn_day = day
			_xp("survival", Progression.XP_DAWN)
		if alive:
			_obj_event("dawn", "", 1)
		_village_dawn()
		var new_season := season_of(weather_day())
		if new_season != world.season:
			var ground_before: Dictionary = world.terrain_season()
			world.set_season(new_season)
			# Phase 6E: the ground's snow and colours turn over 20 s, as the
			# weather (25 s) and the ambient sound (15 s) do.
			world.fade_terrain_season(ground_before, SEASON_FADE)
			_update_weather()
			hud.toast(SEASON_NEWS[new_season])
			if new_season == "winter":
				_leave_boat_if_frozen()
		save_game(false, true)
	if not was_night and is_night():
		hud.toast("Night falls. Stay close to a fire.")
	_update_lighting()


## The season on a given day: three days each of spring, summer, autumn, winter.
static func season_of(d: int) -> String:
	return SEASONS[((maxi(d, 1) - 1) / DAYS_PER_SEASON) % SEASONS.size()]


## Snowflakes in winter, falling leaves in autumn. (Phase 6A: with the
## weather on, its snowfall replaces these snowflakes; the leaves stay.)
func _update_weather() -> void:
	if weather == null:
		return
	if weather_ctl != null and world.season == "winter":
		weather.emitting = false
		return
	if effects != null and world.season == "autumn":
		weather.emitting = false  # Phase 6D: the effects' falling leaves instead
		return
	match world.season:
		"winter":
			weather.emitting = true
			weather.amount = 700
			weather.gravity = Vector3(0.4, -2.2, 0.2)
			weather.color = Color(1, 1, 1, 0.9)
			weather.scale_amount_min = 0.6
			weather.scale_amount_max = 1.1
		"autumn":
			weather.emitting = true
			weather.amount = 50
			weather.gravity = Vector3(0.6, -1.0, 0.3)
			weather.color = Color("c8722a")
			weather.scale_amount_min = 1.2
			weather.scale_amount_max = 2.0
		_:
			weather.emitting = false


## Phase 6A: the buildings' shared plain materials (the weather darkens them
## a little when wet; the village models' shader does it itself).
func building_materials() -> Array:
	return [Art.vertex_colour_material(), Structure._building_material()]


func _make_weather() -> void:
	weather = CPUParticles3D.new()
	weather.local_coords = false
	weather.lifetime = 8.0
	weather.preprocess = 8.0
	weather.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	weather.emission_box_extents = Vector3(28, 1, 28)
	weather.direction = Vector3(0, -1, 0)
	weather.spread = 15.0
	weather.initial_velocity_min = 0.3
	weather.initial_velocity_max = 0.8
	var flake := QuadMesh.new()
	flake.size = Vector2(0.07, 0.07)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake.material = mat
	weather.mesh = flake
	weather.emitting = false
	add_child(weather)


func _setup_environment() -> void:
	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sun_angle_max = 20.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.92
	# Haze only far away (depth fog), so distant hills fade into the sky
	# without washing out what's near the camera.
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 32.0
	env.fog_depth_end = 120.0
	env.fog_depth_curve = 1.0
	env.fog_density = 1.0
	env.fog_sky_affect = 0.0
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 70.0
	sun.shadow_blur = 1.5
	add_child(sun)
	apply_sun_shadows(sun_shadow_override())
	_update_lighting()


## Sets the sun's shadow cascades and atlas size from a SUN_SHADOWS preset.
func apply_sun_shadows(preset: String) -> void:
	if not SUN_SHADOWS.has(preset):
		preset = SUN_SHADOW_DEFAULT
	var p: Dictionary = SUN_SHADOWS[preset]
	sun.directional_shadow_mode = p["mode"]
	RenderingServer.directional_shadow_atlas_set_size(int(p["atlas"]), true)
	sun_shadow_preset = preset


## Developers can try another prop chunk size (tiles): ?propchunk=40, or -- --propchunk=40.
static func prop_chunk_size_override() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--propchunk="):
			return clampi(arg.trim_prefix("--propchunk=").to_int(), 8, 128)
	var v := PerfOverlay.url_value("propchunk")
	return clampi(v.to_int(), 8, 128) if v != "" else 0


## Developers can try another preset: index.html?shadows=B, or -- --shadows=B.
static func sun_shadow_override() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shadows="):
			return arg.trim_prefix("--shadows=").to_upper()
	return PerfOverlay.url_value("shadows").to_upper()


## Picks a colour for day (n = 0), dusk/dawn (0.5) or night (1).
static func _sky_blend(day_color: Color, dusk_color: Color, night_color: Color, n: float) -> Color:
	if n < 0.5:
		return day_color.lerp(dusk_color, n * 2.0)
	return dusk_color.lerp(night_color, (n - 0.5) * 2.0)


func _update_lighting() -> void:
	var n := night_amount()
	var t := clock / DAY_LENGTH
	# The sun rises in the east, crosses the sky and sets as night falls.
	# At night the same light becomes a dim, bluish moon.
	var day_frac := clampf(t / 0.66, 0.0, 1.0)
	var sun_pitch := -(12.0 + sin(day_frac * PI) * 48.0)
	var sun_yaw := lerpf(-75.0, 75.0, day_frac)
	var moon := Vector3(-50.0, 30.0, 0.0)
	var angles := Vector3(sun_pitch, sun_yaw, 0.0).lerp(moon, clampf((n - 0.5) * 2.0, 0.0, 1.0))
	sun.rotation_degrees = angles
	sun.light_color = _sky_blend(Color(1.0, 0.94, 0.82), Color(1.0, 0.68, 0.45), Color(0.55, 0.65, 1.0), n)
	sun.light_energy = lerpf(1.0, 0.1, n)

	var top := _sky_blend(Color(0.32, 0.52, 0.78), Color(0.35, 0.33, 0.52), Color(0.01, 0.02, 0.05), n)
	var horizon := _sky_blend(Color(0.74, 0.8, 0.84), Color(0.95, 0.62, 0.42), Color(0.04, 0.05, 0.1), n)
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = horizon
	sky_mat.ground_horizon_color = horizon
	sky_mat.ground_bottom_color = horizon.darkened(0.4)
	sky_mat.sun_curve = 0.12
	env.fog_light_color = horizon
	env.ambient_light_color = _sky_blend(Color(0.58, 0.64, 0.74), Color(0.55, 0.47, 0.5), Color(0.05, 0.06, 0.12), n)
	env.ambient_light_energy = lerpf(0.45, 1.0, n)
	if weather_ctl != null:
		weather_ctl.apply_light()  # Phase 6A: overcast, fog and lightning on top
	lit_frame = Engine.get_process_frames()   # Phase 6E: lit once this frame


func _update_camera(delta: float) -> void:
	if first_person:
		var look := _look_2d()
		var forward := Vector3(look.x * cos(fp_pitch), sin(fp_pitch), look.y * cos(fp_pitch))
		camera.position = player.position + Vector3(0, EYE_HEIGHT + player.ride_height() + player.head_bob(), 0) + Vector3(look.x, 0, look.y) * 0.12
		camera.look_at(camera.position + forward)
		return
	# A strategy-game camera: it looks down more steeply the further out you zoom.
	# Mouse wheel zooms; the mouse turns and tilts it (Alt frees the cursor).
	var target := player.position + Vector3(0, 0.9, 0)
	var t := clampf((zoom - 0.55) / (3.2 - 0.55), 0.0, 1.0)
	var pitch := clampf(deg_to_rad(lerpf(30.0, 58.0, t)) + tp_tilt, deg_to_rad(14.0), deg_to_rad(80.0))
	var dist := lerpf(7.0, 34.0, t)
	if sailing != null and Boat.use_helm and sailing.kind == "galley":
		dist = maxf(dist, 24.0)   # (at a galley's helm: back far enough to see her whole, not from among her sails)
	var offset := Vector3(sin(cam_yaw) * cos(pitch), sin(pitch), cos(cam_yaw) * cos(pitch)) * dist
	var desired := target + offset
	var weight := 1.0 if delta >= 1.0 else 1.0 - exp(-delta * 6.0)
	camera.position = camera.position.lerp(desired, weight)
	camera.look_at(target)


## The direction the camera looks, flat on the ground (game coordinates).
func _look_2d() -> Vector2:
	return Vector2(-sin(cam_yaw), -cos(cam_yaw))


## Switches between the strategy camera and first person.
func set_first_person(on: bool, remember: bool = true) -> void:
	first_person = on
	player.set_first_person(on)
	if on:
		# Look the way you were facing, level with the horizon.
		var f := player.facing if player.facing.length() > 0.1 else Vector2.DOWN
		cam_yaw = atan2(-f.x, -f.y)
		fp_pitch = -0.15
		camera.fov = 72.0
	else:
		camera.fov = 50.0
		_update_camera(1.0)  # jump back behind the player
	if hud:
		hud.set_crosshair(on)
	_update_mouse_mode(on)
	if remember:
		var cfg := ConfigFile.new()
		cfg.load(SETTINGS_PATH)
		cfg.set_value("view", "first_person", on)
		cfg.save(SETTINGS_PATH)
		if hud:
			hud.toast("First person: move the mouse to look, V to go back." if on else "Strategy view: move the mouse to turn, wheel to zoom, hold Alt for a free cursor.")


## Space: jump, on the ground only (player.gd can_jump()). Not while placing a
## building (the mouse picks the ground there), and never from a menu or a text
## field: _unhandled_input only gets here with no menu open, and a focused text
## field takes Space for itself before that.
func _jump() -> void:
	if build_mode or sailing != null or riding_horse != null:
		return
	player.jump()


## First person grabs the mouse for looking around, and lets go while a menu,
## the map or the inventory is open.
## Whether the game holds the mouse (it turns the camera): while playing, in
## either view, except in build mode in the strategy view (to aim with the
## cursor), on screens and menus, and while Alt is held (a free cursor, to
## drag a box round soldiers or click the HUD).
func _wants_mouse() -> bool:
	return started and alive and hud != null and not hud.is_modal() and not Input.is_key_pressed(KEY_ALT) \
		and (first_person or not build_mode)


## What the note above the hotbar says about the mouse (empty if nothing).
func _look_note() -> String:
	if DisplayServer.get_name() == "headless" or not _wants_mouse() or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return ""
	return "Click to look around  ·  hold Alt for a free cursor"


func _update_mouse_mode(grab: bool = false) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want := _wants_mouse()
	if not want and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif want and grab and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------- Survival ----------

func _tick_survival(delta: float) -> void:
	var near_fire := _near_lit_fire(player.pos)
	var has_torch := player.torch_time > 0.0
	if has_torch:
		player.torch_time = maxf(player.torch_time - delta, 0.0)
		if player.torch_time <= 0.0:
			hud.toast("Your torch gutters out.")
	var n := night_amount()

	player.hunger = maxf(player.hunger - 0.22 * delta, 0.0)

	if near_fire:
		player.warmth = minf(player.warmth + 4.0 * delta, 100.0)
	else:
		var loss := lerpf(-0.6, 1.1, n)  # warm up by day, freeze by night
		match world.season:
			"summer":
				loss = lerpf(-0.8, 0.6, n)  # mild nights
			"autumn":
				loss = lerpf(-0.4, 1.3, n)
			"winter":
				loss = lerpf(0.25, 1.8, n)  # cold even by day
		if has_torch and loss > 0.0:
			loss *= 0.4
		if loss > 0.0:
			loss *= 1.0 - player.armour_warmth()
			loss *= 1.0 - player.mod("hardy")   # Phase 12A: Hardy
		player.warmth = clampf(player.warmth - loss * NIGHT_PACE * delta, 0.0, 100.0)

	if near_fire or has_torch or player.lantern_lit() or n < 0.5 or _near_light_post(player.pos):
		player.sanity = minf(player.sanity + 0.05 * NIGHT_PACE * delta, 100.0)
	else:
		player.sanity = maxf(player.sanity - 0.35 * NIGHT_PACE * delta, 0.0)

	if player.hunger <= 0.0:
		_hurt(1.0 * delta, "starvation")
	if player.warmth <= 0.0:
		_hurt(1.5 * delta, "the cold")
	if player.sanity <= 0.0:
		_hurt(0.6 * delta, "madness")
	if player.hunger > 50.0 and player.warmth > 30.0 and player.sanity > 20.0:
		player.health = minf(player.health + 0.4 * delta, 100.0)


func _hurt(amount: float, cause: String, from := Vector2.INF) -> void:
	player.health = maxf(player.health - amount, 0.0)
	last_damage = cause
	# Phase 8F: the blow's number rises off you; a mark at the screen's edge points to its source.
	if amount >= 1.0 and hud.feedback_on():
		hud.feedback_float("-%d" % int(round(amount)), player.position + Vector3(0, 2.1, 0), Color(1.0, 0.42, 0.34), "", 20)
		if from != Vector2.INF:
			hud.feedback_hurt_from(world.to_3d(from), player.position)
	if amount >= 5.0:
		audio.play("hurt", player.position)
		player.hurt_flash = 0.25
		hud.flash()


## A blow from `from` while you block: stopped if it comes from in front and
## you have the stamina for it (which it costs). Returns true if blocked.
func _block(from: Vector2) -> bool:
	if not blocking:
		return false
	# Phase 12D: a shield on your arm covers more of your front, and takes the
	# blow for less of your stamina (gear.gd SHIELD).
	var arc := BLOCK_ARC
	var cost := BLOCK_COST
	if player.shield_on_arm():
		var sh := Gear.info("shield", player.shield_tier)
		arc = float(sh["arc"])
		cost = BLOCK_COST * (1.0 - float(sh["block"]))
	var to := from - player.pos
	if to.length() > 0.01 and player.facing.dot(to.normalized()) < arc:
		return false   # from the side or behind
	if player.stamina < cost:
		var now := Time.get_ticks_msec() / 1000.0
		if now - _tired_said_at > 3.0:
			_tired_said_at = now
			hud.toast("Too tired to block! Let your stamina recover.")
		return false
	player.spend_stamina(cost)
	if use_rewards and player.shield_on_arm():
		rewards.count("blocks")   # Phase 12E: the Shieldbearer
		if int(rewards.stats["blocks"]) == 50:
			_rewards_check()
	audio.play("hit", player.position, -3.0, 0.25)
	hud.feedback_float("Blocked", player.position + Vector3(0, 2.1, 0), Color(0.8, 0.86, 0.95), "shield" if player.shield_on_arm() else "armour", 15)
	return true


func _near_lit_fire(pos: Vector2) -> bool:
	for fire in campfires:
		if fire.is_lit() and pos.distance_to(fire.pos) < fire.radius:
			return true
	return false


## Fires and torch posts: wolves keep away from both.
func _lights() -> Array:
	var lights := campfires.duplicate()
	for b in buildings.values():
		if b.kind == "torch_post" or b.kind == "beacon":   # (Phase 12D)
			lights.append(b)
	return lights


func _tick_wolves(delta: float) -> void:
	if shared_combat != null and shared_combat.guest_mode():
		# MP5: in a session the enemies are the host's (copies here); this game runs none.
		for w in wolves:
			w.queue_free()
		wolves.clear()
		return
	var night := is_night()
	if night:
		wolf_spawn_timer -= delta
		if wolf_spawn_timer <= 0.0:
			wolf_spawn_timer = rng.randf_range(9.0, 16.0)
			# Bigger armies draw bigger packs.
			if _count_wolves() < mini(1 + day, 6) + soldiers.size() / 10:
				var origin := player.pos
				if shared_combat != null and shared_combat.is_host() and not shared_combat.party_targets().is_empty() and rng.randf() < 0.5:
					origin = (shared_combat.party_targets().pick_random() as Node).pos   # (MP5: near anyone in the party)
				var pos := world.random_walkable_near(origin, 300.0, 420.0, rng)
				if pos != Vector2.INF and not _near_base(pos, BASE_SAFE_RADIUS):
					var wolf: Wolf = Wolf.new()
					wolf.world = world
					wolf.pos = pos
					wolf.kind = Wolf.pick_kind(day, world.season == "winter", rng.randf())
					if wolf.kind != "grey" and not _wolf_kinds_seen.has(wolf.kind):
						_wolf_kinds_seen[wolf.kind] = true
						hud.toast({"timber": "A timber wolf is out tonight: bigger and tougher. Iron gear will help.",
							"dire": "A dire wolf prowls the island. Only the best weapons and armour stand up to it."}[wolf.kind])
					entities.add_child(wolf)
					wolves.append(wolf)
					audio.play("wolf_howl", wolf_3d(pos), -4.0)
					if not howled_tonight:
						howled_tonight = true
						hud.toast("A howl rolls across the island…")
	var lights := _lights()
	if Wolf.use_ai:
		_enemy_prepare(delta)
	for wolf in wolves.duplicate():
		if not wolves.has(wolf):
			continue  # gone this frame (a purge ended)
		var w_delta := delta
		if ai_optimization and not wolf.dead and wolf.pos.distance_to(player.pos) > AI_FAR and not _near_party(wolf.pos, AI_FAR):
			w_delta = _far_step(wolf, delta)
			if w_delta < 0.0:
				continue   # (Phase 10F: far from you, its turn comes soon, with this time)
		ai_ticked += 1
		# Each wolf goes for whoever is closest: you or one of your soldiers.
		var target_pos := player.pos
		var victim: Soldier = null
		var villager: Settler = null
		var mate: Node = null   # MP5: another player in the party
		var best: float = wolf.pos.distance_to(player.pos)
		if Wolf.use_ai:
			# Phase 10B: the same choice (the closest), made every few tenths of a
			# second, kept unless another is clearly closer, sharing out a pack.
			var t: Node = _enemy_target(wolf, w_delta)
			target_pos = t.pos
			best = wolf.pos.distance_to(target_pos)
			if t is Soldier:
				victim = t
			elif t is Settler:
				villager = t
			elif t is SharedCombat.RemoteTarget:
				mate = t
		else:
			for soldier in soldiers:
				if not soldier.dead:
					var d: float = wolf.pos.distance_to(soldier.pos)
					if d < best:
						best = d
						target_pos = soldier.pos
						victim = soldier
			for st in settlers:
				if not st.dead and not st.hidden:
					var d2: float = wolf.pos.distance_to(st.pos)
					if d2 < best:
						best = d2
						target_pos = st.pos
						victim = null
						villager = st
		var raider: bool = wolf.is_raider()
		var at_vault := false
		if raider and wolf.purge and not purge.is_empty() and best > PURGE_REACH:
			# Purge raiders go for the vault, turning on you or your soldiers only up close.
			target_pos = (purge["vault"] as Structure).door_pos()   # (Phase 14B: its door; its own tile when it's one tile)
			victim = null
			villager = null
			at_vault = true
			wolf.ai_goal = Vector2.INF   # (10B: straight for the vault)
		if wolf.tick(w_delta, target_pos, lights, night):
			if at_vault:
				_purge_steal(wolf)
			elif mate != null:
				shared_combat.send_bite(wolf, mate)   # MP5: the room checks it; their game takes the bite
			elif villager != null:
				audio.play("hit" if raider else "wolf_bite", wolf.position, -2.0)
				if villager.hurt(wolf.bite):
					_on_settler_fallen(villager)
			else:
				audio.play("hit" if raider else "wolf_bite", wolf.position, -2.0)
				if victim == null and not alive:
					pass   # (MP5: the host is down; its game still runs the fight for the others)
				elif victim == null and _block(wolf.pos):
					pass   # blocked: no harm, it cost stamina
				elif victim == null:
					# Armour stops part of every blow.
					_hurt(wolf.bite * (1.0 - player.armour_reduction()) * (1.0 - player.mod("thick_skin")), "raiders" if raider else "wolves", wolf.pos)
					if player.armour_reduction() > 0.0 and hud.feedback_on():
						# Phase 8F: what the armour took (the same numbers, shown).
						hud.feedback_float("armour %d" % int(round(wolf.bite * player.armour_reduction())),
							player.position + Vector3(0.5, 1.6, 0), Color(0.72, 0.78, 0.84), "cuirass", 13)
				elif victim.hurt(wolf.bite):
					_on_soldier_fallen(victim)
		# Only purge raiders break walls: they hack their way to the vault.
		if raider and wolf.purge and _cell_owner.has(wolf.blocked_cell):
			var wall: Structure = _cell_owner[wolf.blocked_cell]
			if wall.kind != "vault" and wall.damage((8.0 if wall.kind == "stone_wall" else 22.0) * w_delta):
				hud.toast("Raiders broke through your %s!" % wall.display_name().to_lower())
				_remove_structure(wall.cell)
		var far: float = wolf.pos.distance_to(player.pos)
		if shared_combat != null and shared_combat.is_host():
			for t in shared_combat.party_targets():
				far = minf(far, wolf.pos.distance_to(t.pos))   # (MP5: near anyone in the party, it stays)
		if not raider and not night and far > 450.0:
			wolves.erase(wolf)
			wolf.queue_free()
	_tick_camps()
	_tick_purge(delta)


# ---------- Phase 10B: the enemies' decisions ----------

const ENEMY_THINK := 0.3       # seconds between an enemy's choices of target (staggered)
const ENEMY_KEEP := 12.0       # a new target must be this many pixels nearer to switch to
const ENEMY_GIVE_UP := 3.0     # seconds getting no nearer before a target counts as out of reach
const ENEMY_RETRY := 5.0       # ... and how long before it is tried again
const ENEMY_SURROUND := 40.0   # closer than this, attackers take places round their target
var _enemy_claims := {}        # target -> how many enemies are after it
const ENEMY_RING_EVERY := 0.12  # seconds between sharing out the places round each target
var _enemy_ring_timer := 0.0
var _enemy_grid := {}          # cell -> those who could be struck there (this frame)


func _enemy_gone(t: Node) -> bool:
	if t == null or not is_instance_valid(t) or t.is_queued_for_deletion():
		return true
	if t == player:
		return false
	if t is Settler:
		return t.dead or t.hidden
	return t.dead


## Once a frame: who is after whom, and each attacker's place round its target.
## Close attackers on one target spread round it (in the order they stand,
## at least a set angle apart) at just inside their striking reach.
func _enemy_prepare(delta: float) -> void:
	_enemy_claims.clear()
	# Who could be struck where: you, your soldiers and settlers in 24-pixel cells.
	_enemy_grid.clear()
	for c in [player] + soldiers + settlers:
		if _enemy_gone(c):
			continue
		var cell := Vector2i(floori(c.pos.x / 24.0), floori(c.pos.y / 24.0))
		if not _enemy_grid.has(cell):
			_enemy_grid[cell] = []
		_enemy_grid[cell].append(c)
	_enemy_ring_timer -= delta
	var rearrange := _enemy_ring_timer <= 0.0
	if rearrange:
		_enemy_ring_timer = ENEMY_RING_EVERY
	var by_target := {}
	for wolf in wolves:
		wolf.ai_goal = Vector2.INF
		var t: Node = wolf.ai_target
		if wolf.dead or _enemy_gone(t):
			continue
		_enemy_claims[t] = int(_enemy_claims.get(t, 0)) + 1
		if not (wolf.ai_hunting and wolf.pos.distance_to(t.pos) < ENEMY_SURROUND):
			wolf.ai_ring_angle = INF
			continue
		if rearrange or wolf.ai_ring_angle == INF:
			if not by_target.has(t):
				by_target[t] = []
			by_target[t].append(wolf)
		else:
			wolf.ai_goal = t.pos + Vector2.from_angle(wolf.ai_ring_angle) * (12.6 if wolf.is_raider() else 9.1)
	for t in by_target:
		var group: Array = by_target[t]
		var centre: Vector2 = t.pos
		# Bearings measured from the group's own average direction (no wrap at
		# +-180 degrees), spread at least a set angle apart in the order they
		# stand, the spread centred where they are, and no one sent more than
		# 40 degrees round from where it stands (no circling to the far side).
		var mean := Vector2.ZERO
		for wolf in group:
			mean += (wolf.pos - centre).normalized()
		var base := mean.angle() if mean.length() > 0.01 else 0.0
		var rel := []
		for wolf in group:
			rel.append([wrapf((wolf.pos - centre).angle() - base, -PI, PI), wolf])
		rel.sort_custom(func(x, y): return x[0] < y[0])
		var raw_first: float = rel[0][0]
		var raw_last: float = rel[-1][0]
		# (a body's width apart at that distance: about 35 degrees)
		var gap := minf(TAU / maxf(group.size(), 1.0), deg_to_rad(35.0))
		for i in range(1, rel.size()):
			rel[i][0] = maxf(rel[i][0], rel[i - 1][0] + gap)
		var shift: float = ((raw_first + raw_last) - (rel[0][0] + rel[-1][0])) / 2.0
		for r in rel:
			var wolf = r[1]
			var own: float = (wolf.pos - centre).angle()
			var want: float = base + r[0] + shift
			want = own + clampf(wrapf(want - own, -PI, PI), -deg_to_rad(40.0), deg_to_rad(40.0))
			wolf.ai_ring_angle = want
			# Just inside its striking reach (a wolf's 13 px, a raider's 18).
			wolf.ai_goal = centre + Vector2.from_angle(want) * (12.6 if wolf.is_raider() else 9.1)


## This enemy's target this frame: kept between decisions; a new one chosen
## when it's time (or the old one is gone or out of reach): the closest, as
## before (so a pack still falls on whoever is nearest: the balance is as it
## was), and whoever just struck it counts as a little nearer.
func _enemy_target(wolf, delta: float) -> Node:
	wolf.ai_think -= delta
	var cur: Node = wolf.ai_target
	var valid := not _enemy_gone(cur)
	# Never walk past someone it could strike right now for one it can't.
	var reach: float = 18.0 if wolf.is_raider() else 13.0
	if valid and wolf.pos.distance_to(cur.pos) > reach:
		var cell := Vector2i(floori(wolf.pos.x / 24.0), floori(wolf.pos.y / 24.0))
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for c in _enemy_grid.get(cell + Vector2i(dx, dy), []):
					if c != cur and wolf.pos.distance_to(c.pos) < reach and not wolf.ai_unreachable.has(c.get_instance_id()):
						wolf.ai_set_target(c)
						return c
	if valid and wolf.ai_hunting and wolf.ai_getting_nowhere(ENEMY_GIVE_UP, cur.pos):
		wolf.ai_unreachable[cur.get_instance_id()] = ENEMY_RETRY
		valid = false
	if valid and wolf.ai_think > 0.0:
		return cur
	wolf.ai_think = ENEMY_THINK * randf_range(0.8, 1.2)
	var cands: Array = [player] if alive else []   # (MP5: a fallen host isn't a target; the party may still be)
	if shared_combat != null:
		for t in shared_combat.party_targets() + shared_combat.soldier_targets():
			if not t.dead:
				cands.append(t)   # MP5: the party (and their soldiers), for the host's enemies
	for so in soldiers:
		if not so.dead:
			cands.append(so)
	for st in settlers:
		if not st.dead and not st.hidden:
			cands.append(st)
	var pick: Node = null
	var pick_score := INF
	var cur_score := INF
	var nearest: Node = player
	var nearest_d := INF
	for c in cands:
		var d: float = wolf.pos.distance_to(c.pos)
		if d < nearest_d:
			nearest_d = d
			nearest = c
		if wolf.ai_unreachable.has(c.get_instance_id()):
			continue
		var score := d
		if wolf.ai_hit_age < 2.0 and c.pos.distance_to(wolf.ai_hit_from) < 12.0:
			score *= 0.8
		if c == cur:
			cur_score = score
		if score < pick_score:
			pick_score = score
			pick = c
	if pick == null:
		# Nothing it can reach: the closest, as before (and try them all again).
		wolf.ai_unreachable.clear()
		pick = nearest
	elif valid and cur_score <= pick_score + ENEMY_KEEP:
		pick = cur
	if pick != cur:
		if cur != null and _enemy_claims.has(cur):
			_enemy_claims[cur] = int(_enemy_claims[cur]) - 1
		_enemy_claims[pick] = int(_enemy_claims.get(pick, 0)) + 1
		wolf.ai_set_target(pick)
	return pick


func _count_wolves() -> int:
	var n := 0
	for w in wolves:
		if not w.is_raider():
			n += 1
	return n


## Whether anything you've built is within `radius` of `pos`.
func _near_base(pos: Vector2, radius: float) -> bool:
	for b in buildings.values():
		if b.pos.distance_to(pos) < radius:
			return true
	return false


## Raider camps: about eight on the main island, far from where you start,
## and one beside each islet's hoard. Worked out from the island's seed, so
## they're always in the same places.
func _make_camps() -> void:
	camps.clear()
	var fixed := RandomNumberGenerator.new()
	fixed.seed = world.seed_value * 61 + 7
	var half := World.SIZE / 2
	var tries := 0
	var made := 0
	while made < MAIN_CAMPS and tries < 4000:
		tries += 1
		var r := sqrt(fixed.randf()) * half * 0.85
		var a := fixed.randf() * TAU
		var cell := Vector2i(half + int(cos(a) * r), half + int(sin(a) * r))
		if world.terrain_at(cell) != World.GRASS or cell.distance_to(world.spawn_cell) < 150.0:
			continue
		var spot := world.cell_center(cell)
		if not world.is_walkable(spot) or _camp_near_others(spot, 1500.0):
			continue
		var by_place := false
		for data in world.pois:
			if world.cell_center(data["cell"]).distance_to(spot) < 500.0:
				by_place = true
				break
		if by_place:
			continue
		camps.append({"id": "camp-%d" % made, "pos": spot, "name": CAMP_NAMES[made % CAMP_NAMES.size()], "islet": -1})
		made += 1
	for i in world.islets.size():
		var spot := world.cell_center(world.islets[i]["cell"])
		for data in world.pois:
			if data["id"] == "hoard-%d" % i:
				var near_hoard := world.random_walkable_near(world.cell_center(data["cell"]), 30.0, 50.0, fixed)
				spot = near_hoard if near_hoard != Vector2.INF else world.cell_center(data["cell"])
		camps.append({"id": "islet-%d" % i, "pos": spot, "name": "the raider camp on %s" % world.islets[i]["name"], "islet": i})


func _camp_near_others(spot: Vector2, gap: float) -> bool:
	for c in camps:
		if (c["pos"] as Vector2).distance_to(spot) < gap:
			return true
	return false


func _camp(id: String) -> Dictionary:
	for c in camps:
		if c["id"] == id:
			return c
	return {}


## Camps come to life as you approach: tents first, then the guards. Guards
## only defend their camp, and a camp near your buildings stays empty.
func _tick_camps() -> void:
	var hosting: bool = shared_combat != null and shared_combat.is_host()
	if not started or (not alive and not hosting):
		return
	for c in camps:
		var id: String = c["id"]
		var at: Vector2 = c["pos"]
		var own := at.distance_to(player.pos) if alive else INF
		var dist := own
		if hosting:
			for t in shared_combat.party_targets():
				dist = minf(dist, at.distance_to(t.pos))   # (MP5+: a camp wakes when anyone in the party comes near)
		var near := dist < 900.0
		if near and not _camp_nodes.has(id):
			_camp_nodes[id] = _build_camp(at)
		elif not near and dist > 1400.0 and _camp_nodes.has(id):
			_camp_nodes[id].queue_free()
			_camp_nodes.erase(id)
		if own < 380.0 and not camps_found.has(id):
			camps_found[id] = true
			hud.toast("You spot %s. Its raiders defend it, but they never leave it." % c["name"])
			_xp("exploration", Progression.XP_CAMP_SPOTTED, "spot:" + id)
			_save_timer = SAVE_INTERVAL - 1.0
		if near and not _camp_guards.has(id) and _camp_holds(id) and not _near_base(at, BASE_SAFE_RADIUS):
			_spawn_camp_guards(c)
		if _camp_guards.has(id):
			var alive_guards: Array = _camp_guards[id].filter(func(r): return is_instance_valid(r) and not r.dead and wolves.has(r))
			_camp_guards[id] = alive_guards
			if alive_guards.is_empty():
				_camp_guards.erase(id)
				camps_cleared[id] = day
				_camp_cleared(c)
				_xp("combat", Progression.XP_CAMP_CLEARED, "camp:%s:%d" % [id, day])   # (again only once it's been retaken)
				_obj_refresh()
				_quest_event("clear", id)   # Phase 12C
				if hosting:
					shared_combat.news("camp", "%s|%s" % [id, c["name"]])   # MP5+: the party cleared it together
			elif not near:
				# Out of sight: the guards go back to their tents.
				for r in alive_guards:
					wolves.erase(r)
					r.queue_free()
				_camp_guards.erase(id)


## Beating a camp's guards: islet camps free their hoard; main-island camps
## have a war chest.
func _camp_cleared(c: Dictionary) -> void:
	audio.play("discover")
	_save_timer = SAVE_INTERVAL - 1.0
	if int(c["islet"]) >= 0:
		hud.toast("You've cleared %s. Its hoard is yours." % c["name"])
		return
	var chest := {"iron": 4, "steel": 2, "gold": 1, "smoked_meat": 2}
	for item in chest:
		player.add_item(item, int(chest[item]))
	hud.toast("You've cleared %s and take its war chest: %s." % [c["name"], _items_text(chest)])


## Whether raiders hold a camp right now (a cleared one is retaken in time).
func _camp_holds(id: String) -> bool:
	return not camps_cleared.has(id) or day >= int(camps_cleared[id]) + CAMP_REGROUP_DAYS


func _spawn_camp_guards(c: Dictionary) -> void:
	var at: Vector2 = c["pos"]
	var guards := []
	var count := 3 + mini(day / 6, 3)
	for k in count + 1:
		var spot := world.random_walkable_near(at, 8.0, 50.0, rng)
		if spot == Vector2.INF:
			continue
		var r := _spawn_raider("raider_chief" if k == 0 else "raider", spot)
		r.home = at
		r.camp = int(c["islet"])
		guards.append(r)
	_camp_guards[c["id"]] = guards


func _spawn_raider(kind: String, at: Vector2) -> Raider:
	var r: Raider = Raider.new()
	r.world = world
	r.kind = kind
	r.pos = at
	entities.add_child(r)
	wolves.append(r)
	return r


## A few hide tents and a banner, where a camp's raiders live.
func _build_camp(at: Vector2) -> Node3D:
	var camp := Node3D.new()
	entities.add_child(camp)
	camp.position = world.to_3d(at)
	for k in 3:
		var a := k * TAU / 3.0 + 0.4
		Art.part(camp, Art.cylinder(0.0, 0.9, 1.5, 6), Color("5e4a36"), Vector3(cos(a) * 2.6, 0.75, sin(a) * 2.6))
	Art.part(camp, Art.cylinder(0.04, 0.04, 2.8, 5), Color("4d3420"), Vector3(0, 1.4, 0))
	Art.part(camp, Art.box(Vector3(0.7, 0.45, 0.03)), Color("7a1f1f"), Vector3(0.36, 2.5, 0))
	Art.part(camp, Art.cylinder(0.5, 0.5, 0.05, 8), Color("2b2522"), Vector3(0, 0.02, 0))  # a cold fire pit
	return camp


func wolf_3d(pos: Vector2) -> Vector3:
	return world.to_3d(pos) + Vector3(0, 0.5, 0)


func _kill_wolf(wolf: Wolf, by_army: bool, by: String = "") -> void:
	wolves.erase(wolf)
	audio.play("hurt" if wolf.is_raider() else "wolf_yelp", wolf.position)
	var loot: Dictionary = wolf.loot()
	for item in loot:
		player.add_item(item, int(loot[item]))
	var fall_time: float = wolf.die()
	get_tree().create_timer(fall_time + 1.0).timeout.connect(wolf.queue_free)
	var who := by if by != "" else ("Your soldiers bring down" if by_army else "You bring down")
	if not by_army and by == "":
		_xp("combat", int(Progression.XP_KILL.get(wolf.kind, 4)))   # Phase 12A: your own kills only
		_obj_event("kill", wolf.kind, 1)
	hud.toast("%s the %s. +%s" % [who, wolf.display_name(), _items_text(loot)])


# ---------- Actions ----------

func _nearest(list: Array, pos: Vector2, radius: float) -> Node3D:
	var best: Node3D = null
	var best_dist := radius
	for node in list:
		var dist: float = (node as Structure).reach_distance(pos) if node is Structure else pos.distance_to(node.pos)   # (Phase 14B: from a room's walls)
		if dist < best_dist:
			best_dist = dist
			best = node
	return best


func _interact() -> void:
	if action_cooldown > 0.0:
		return
	action_cooldown = 0.3
	var pos := player.pos
	if riding_horse != null:
		_dismount()
		return
	if sailing != null:
		_go_ashore()
		return
	if _use_ladder():   # Phase 14B: up to a tower's lookout, or down
		return
	if _use_wall():   # wall-walk: onto the top of a wall, or down
		return
	var dock := _nearest(buildings.values().filter(func(b): return b.kind == "dock"), pos, 24.0)
	if dock != null:
		_open_dock(dock)
		return
	var boat := _boat_near(pos)
	if boat != null:
		_board(boat)
		return
	var trace := _nearest(traces, pos, 22.0)
	if trace != null:
		_use_trace(trace)
		return
	var fire := _nearest(campfires, pos, 26.0)
	if fire != null:
		_use_fire(fire)
		return
	var place := _nearest(poi_nodes.values(), pos, 48.0)
	if place != null:
		_use_poi(place)
		return
	# Your own horse comes first, even with wild ones grazing close by.
	var horse := _nearest(tame_horses, pos, 30.0)
	if horse == null:
		horse = _nearest(_wild_horses.values(), pos, 30.0)
	if horse != null:
		_use_horse(horse)
		return
	if _try_talk():   # Phase 16C: a settler or soldier in front of you, nearer than any building
		return
	var building := _nearest(buildings.values(), pos, 24.0)
	if building != null:
		_use_building(building)
		return
	var cell := world.find_prop_near(pos, INTERACT_RADIUS)
	if cell != World.NO_CELL:
		var kind := world.prop_type(cell)
		if (kind == "iron_rock" or kind == "gold_rock") and not player.holding("pickaxe"):
			var ore := "gold" if kind == "gold_rock" else "iron ore"
			if player.has_pickaxe:
				hud.toast("Take your pickaxe in hand (4) to mine %s." % ore)
			else:
				hud.toast("%s needs a pickaxe. Make one at a workbench." % ore.capitalize())
			return
		if kind == "bush" and world.season == "winter":
			hud.toast("The bush is bare. Nothing grows in winter.")
			return
		if shared_props != null and shared_props.active():
			# MP4: the room decides; the swing shows now, the gain when it answers.
			if shared_props.request_strike(cell, kind):
				player.swing()
				audio.play({"tree": "chop", "bush": "pick"}.get(kind, "mine"), world.to_3d(world.cell_center(cell)))
			return
		player.swing()
		audio.play({"tree": "chop", "bush": "pick"}.get(kind, "mine"), world.to_3d(world.cell_center(cell)))
		_gain_from_strike(cell, world.harvest(cell, day))


## What a strike gave (`gained`, e.g. {"wood": 1}): your tool and skills added,
## shown, and counted for experience and objectives.
func _gain_from_strike(cell: Vector2i, gained: Dictionary, full := false) -> void:
	var _inv_before := player.inventory.duplicate()   # (Phase 12B: what the strike really gave, skills included)
	for item in gained:
		var amount := int(gained[item])
		if not full:   # (MP4: in a session the room has already added your tool and skills)
			amount *= _tool_bonus(item)
			amount += _skill_yield(item, amount)   # Phase 12A: Woodcutter, Quarryman, Forager
		player.add_item(item, amount)
		# Phase 8F: the gain rises off what you gathered; the notifications add it up.
		hud.feedback_gain(item, amount, ITEM_NAMES[item], world.to_3d(world.cell_center(cell)))
	for item in gained:
		_xp("gathering", int(Progression.XP_GATHER.get(item, 1)))   # (per strike or bush, not per piece)
		break
	for item in gained:
		_obj_event("gather", item, int(player.count(item)) - int(_inv_before.get(item, 0)))


## How much you gather per hit with the right tool in hand: an axe gives 20 wood,
## a pickaxe 20 stone, iron ore or gold.
func _tool_bonus(item: String) -> int:
	if item == "wood" and player.holding("axe"):
		return AXE_WOOD
	if item == "stone" and player.holding("pickaxe"):
		return PICK_STONE
	if (item == "ore" or item == "gold") and player.holding("pickaxe"):
		return PICK_ORE
	return 1


# ---------- Phase 12A: progression ----------

const SKILL_ICONS := {"quick_hands": "sword", "thick_skin": "cuirass", "woodcutter": "axe", "quarryman": "pickaxe",
	"forager": "berries", "torchmaker": "torch", "mender": "b_wood_wall", "endurance": "stamina", "hardy": "warmth",
	"pathfinder": "winded", "keen_eye": "lantern"}
const CATEGORY_ICONS := {"combat": "sword", "gathering": "axe", "crafting": "b_workbench", "survival": "fire", "exploration": "m_scroll"}


## Awards experience (Progression.award(): daily caps, one-off keys), shows it
## and any level gained. Returns the experience actually given (0 with
## ?progression=0, before the game starts, or once a cap is reached).
func _xp(source: String, amount: int, first_key := "") -> int:
	if not use_progression or not started:
		return 0
	var r: Dictionary = prog.award(source, amount, day, first_key)
	var gained := int(r["gained"])
	if gained > 0:
		hud.feedback_xp(gained)
	if int(r["levels"]) > 0:
		_on_level_up(int(r["levels"]))
	return gained


func _on_level_up(levels: int) -> void:
	var pts := levels * Progression.POINTS_PER_LEVEL
	audio.play("discover")
	var msg := "Level %d! +%d skill point%s." % [prog.level, pts, "" if pts == 1 else "s"]
	if not hud.character_classic:
		msg += " Spend %s on your Progression page (K)." % ("it" if prog.points() == 1 else "them")
	if use_rewards and started:
		_rewards_check()   # Phase 12E: the level's reward (its point, and supplies at some levels), on a card
	else:
		hud.toast(msg)
	hud.feedback_float("Level %d" % prog.level, player.position + Vector3(0, 2.6, 0), Color(0.96, 0.8, 0.38), "xp", 26)
	_save_timer = SAVE_INTERVAL - 1.0
	_unlock_check()   # Phase 12D: a level can unlock content
	if hud.is_character_open():
		hud.refresh_character(_character_model())


## Experience for making something (station recipes, a campfire, a torch).
## Gear (spears, swords, armour) is paid in _make_gear, once per tier.
func _craft_xp(id: String) -> void:
	_obj_event("craft", id, 1)   # Phase 12B (also the tools and gear, read from your kit)
	if id.begins_with("gear:"):
		return
	if TOOLS.has(id):
		_xp("crafting", Progression.XP_CRAFT_TOOL, "tool:" + id)   # a tool: once
		return
	match id:
		"smoke", "torch":
			_xp("crafting", Progression.XP_CRAFT_SMALL)
		"campfire":
			_xp("crafting", Progression.XP_CAMPFIRE)
		_:
			_xp("crafting", Progression.XP_CRAFT)
	if id != "smoke":
		_xp("crafting", Progression.XP_FIRST_TIME, "craft:" + id)   # the first time only


## The gathering skills' extra yield for a strike that gave `amount` of `item`:
## Woodcutter (wood) and Quarryman (stone, ore, gold) add a share, with the
## fraction carried to the next strike (so +10% of 1 by hand is one extra in
## ten strikes); Forager adds whole handfuls of berries.
func _skill_yield(item: String, amount: int) -> int:
	var share := 0.0
	match item:
		"wood":
			share = player.mod("woodcutter")
		"stone", "ore", "gold":
			share = player.mod("quarryman")
		"berries":
			return int(player.mod("forager"))
	if share <= 0.0:
		return 0
	var extra := amount * share + float(_yield_carry.get(item, 0.0))
	var whole := int(floor(extra + 0.0001))
	_yield_carry[item] = maxf(extra - whole, 0.0)
	return whole


## Gives the player the skills' changes (none with ?progression=0).
func _apply_progression() -> void:
	var mods := {}
	if use_progression:
		for sk in Progression.SKILLS:
			if prog.rank(sk["id"]) > 0:
				mods[sk["id"]] = prog.effect(sk["id"])
	player.prog_mods = mods


## Once a second: buildings that have stood past the undo time (so can't be
## taken down for all their materials back) are paid in experience.
func _tick_progression(delta: float) -> void:
	_prog_timer += delta
	if _prog_timer < 1.0 or _build_pending.is_empty():
		return
	_prog_timer = 0.0
	var now := Time.get_ticks_msec()
	var waiting := []
	for pb in _build_pending:
		if now - int(pb[2]) < int(UNDO_SECONDS * 1000.0):
			waiting.append(pb)
			continue
		var b: Structure = buildings.get(pb[0])
		if b != null and b.kind == pb[1] and b.built_ms == int(pb[2]):
			_xp("building", _build_xp(str(pb[1])))
			_xp("building", Progression.XP_FIRST_TIME, "build:" + str(pb[1]))
			if use_objectives and started:
				_obj_completed(obj.building_raised())   # Phase 12B: it stands (not undone)
			if use_quests and started:
				_quests_changed(quests.refresh())   # Phase 12C
			_rewards_check()   # Phase 12E: the Fortress, the Lamplighter
	_build_pending = waiting


## A building's experience: 4 plus a quarter of the materials it took, at most 30.
func _build_xp(kind: String) -> int:
	var cost := 0
	var c: Dictionary = Structure.info(kind)["cost"]
	for item in c:
		cost += int(c[item])
	return clampi(Progression.XP_BUILD_MIN + cost / 4, Progression.XP_BUILD_MIN, Progression.XP_BUILD_MAX)


## Learns the next rank of skill `id` (from the Progression page, after you
## confirm). Returns "" or why not; refused requests change nothing.
func _learn_skill(id: String) -> String:
	if not use_progression:
		return "Progression is off."
	var why: String = prog.learn(id)
	if why != "":
		hud.toast(why)
		return why
	_apply_progression()
	_unlock_check()   # Phase 12D: a skill can unlock content
	var sk := Progression.skill(id)
	audio.play("craft")
	hud.toast("You learn %s (rank %d of %d): %s %s." % [sk["name"], prog.rank(id), int(sk["max"]),
		str(sk["value"]).to_lower(), Progression.effect_text(sk, prog.rank(id))])
	_save_timer = SAVE_INTERVAL - 1.0
	hud.refresh_character(_character_model())
	return ""


# ---------- Phase 12B: objectives and milestones ----------

## The game's state for an objective requirement or a milestone (objectives.gd
## asks only when something changed): buildings standing past their undo time,
## tools and gear you own, places found, camps cleared, army, settlers, boats, day.
func _obj_state(type: String, key: String) -> int:
	match type:
		"building":
			var kinds := key.split("|")
			var now := Time.get_ticks_msec()
			var n := 0
			for b in buildings.values():
				if b.kind in kinds and (b.built_ms < 0 or now - b.built_ms >= int(UNDO_SECONDS * 1000.0)):
					n += 1
			return n
		"tool":
			return 1 if player.owns(key) else 0
		"gear":
			for g in key.split("|"):
				var kt := g.split(":")
				if kt.size() == 2 and _gear_tier(kt[0]) >= int(kt[1]):
					return 1
			return 0
		"places":
			if key == "":
				return poi_found.size()
			if _poi_types.is_empty():
				for d in world.pois:
					_poi_types[str(d["id"])] = str(d["type"])
			var n := 0
			for id in poi_found:
				if str(_poi_types.get(id, "")) == key:
					n += 1
			return n
		"camps":
			return camps_cleared.size()
		"army":
			return soldiers.filter(func(so): return not so.dead).size()
		"settlers":
			return settlers.size()
		"boat":
			return boats.size()
		"day":
			return day
	return 0


## Something happened (objectives.gd event()): counted, and completions announced.
func _obj_event(type: String, key: String, amount := 1) -> void:
	if use_objectives and started:
		_obj_completed(obj.event(type, key, amount))
	_quest_event(type, key, amount)   # Phase 12C: the same events move quests on


## The game's state changed (a building, a recruit, a place...): re-read it.
func _obj_refresh() -> void:
	if use_objectives and started:
		_obj_completed(obj.refresh())
		_unlock_check()   # Phase 12D: a milestone tier (settlers, army...) can unlock content
	if use_quests and started:
		_quests_changed(quests.refresh())


func _obj_completed(ids: Array) -> void:
	if ids.is_empty():
		return
	_unlock_check()   # Phase 12D: objectives can unlock content
	var opened := obj.current_main()
	for id in ids:
		var o := Objectives.objective(id)
		if id == "the_long_night":
			_story_card("prologue", true)   # Phase 16A: the prologue's ending
		audio.play("discover")
		hud.toast("Objective complete: %s. Claim your reward in the Journal%s." % [o["title"], "" if hud.character_classic else " (J)"])
		if o["kind"] == "main" and opened != "":
			hud.toast("New objective: %s. %s" % [Objectives.objective(opened)["title"], Objectives.objective(opened)["desc"]])
			opened = ""   # (once, after the last of them)
	_save_timer = SAVE_INTERVAL - 1.0
	if hud.is_character_open():
		hud.refresh_character(_character_model())


func _open_journal() -> void:
	if not use_objectives or hud.character_classic or not started:
		return
	hud.show_character(_character_model(), _on_inventory_action, player, "journal")


## Claims a reward from the Journal: "obj:<id>" or "ms:<id>". Checked here
## (done, not yet claimed, progression on for experience); a refused claim
## changes nothing. Experience is paid through 12A with a one-off key, so even
## a repeated request can't pay twice. Returns "" or why not.
func _claim_reward(what: String) -> String:
	if not use_objectives and not what.begins_with("quest:"):
		return "Objectives are off."
	var parts := what.split(":")
	if parts.size() != 2 or not parts[0] in ["obj", "ms", "quest"]:
		return "That isn't a reward."
	if parts[0] == "quest" and not use_quests:
		return "Quests are off."
	var id := parts[1]
	var why: String = {"obj": obj.cannot_claim(id) if parts[0] == "obj" else "", "ms": obj.cannot_claim_milestone(id) if parts[0] == "ms" else "",
		"quest": quests.cannot_claim(id) if parts[0] == "quest" else ""}[parts[0]]
	if why == "" and not use_progression:
		why = "Experience rewards need progression, which is off (?progression=0). The reward waits for you."
	if why != "":
		hud.toast(why)
		return why
	var r: Dictionary = obj.claim(id) if parts[0] == "obj" else (obj.claim_milestone(id) if parts[0] == "ms" else quests.claim(id))
	if prog.firsts.has(str(r["key"])):
		# Already paid (12A keeps every one-off key): nothing again, items included,
		# even if the Journal's own record of the claim was lost.
		hud.toast("Already claimed.")
		hud.refresh_character(_character_model())
		return "Already claimed."
	var gained := _xp("objectives", int(r["xp"]), str(r["key"]))
	var items: Dictionary = r["items"]
	for item in items:
		player.add_item(item, int(items[item]))
	var title: String = Quests.quest(id)["title"] if parts[0] == "quest" else (Objectives.objective(id)["title"] if parts[0] == "obj" else "%s, tier %d" % [Objectives.milestone(id)["title"], int(obj.ms_claimed[id])])
	if use_rewards:
		# Phase 12E: into the ledger (the same key 12A paid it under), on a card.
		var cat: String = {"quest": "quest", "obj": "objective", "ms": "milestone"}[parts[0]]
		var reason: String = {"quest": "Quest finished", "obj": "Objective done", "ms": "Milestone reached"}[parts[0]]
		if rewards.record(str(r["key"]), cat, title, reason, gained, items, day, time_label()):
			_show_reward_cards([rewards.history[-1]])
	else:
		hud.toast("Reward for %s: %d experience%s." % [title, gained, (", " + _items_text(items)) if not items.is_empty() else ""])
	audio.play("craft")
	_save_timer = SAVE_INTERVAL - 1.0
	hud.refresh_character(_character_model())
	return ""


## The Journal's data: the main path, the optional objectives and the
## milestones, each with its requirements, progress, status and reward.
func _journal_model() -> Dictionary:
	var objectives := []
	for o in Objectives.OBJECTIVES:
		var id: String = o["id"]
		var reqs := []
		for i in (o["reqs"] as Array).size():
			var rp: Array = obj.req_progress(id, i)
			reqs.append({"label": o["reqs"][i][3], "have": rp[0], "need": rp[1]})
		var items := []
		for item in o["items"]:
			items.append({"id": item, "name": ITEM_NAMES.get(item, item), "n": int(o["items"][item])})
		objectives.append({"id": id, "kind": o["kind"], "title": o["title"], "desc": o["desc"], "status": obj.status(id),
			"reqs": reqs, "xp": int(o["xp"]), "items": items, "why": obj.cannot_claim(id) if obj.status(id) == "done" else ""})
	var milestones := []
	for m in Objectives.MILESTONES:
		var tier: int = obj.milestone_tier(m["id"])
		var got := int(obj.ms_claimed.get(m["id"], 0))
		var tiers: Array = m["tiers"]
		milestones.append({"id": m["id"], "title": m["title"], "category": m["category"], "unit": m["unit"],
			"value": int(obj.stats.get(m["stat"], 0)), "tiers": tiers, "xp": m["xp"], "tier": tier, "claimed": got,
			"next": int(tiers[tier]) if tier < tiers.size() else 0})
	return {"objectives": objectives, "milestones": milestones, "current": obj.current_main(), "claimable": obj.claimable(),
		"xp_on": use_progression}


# ---------- Phase 12C: quests ----------

## An event for quests (12B's events, and "reach", "search", "clear" at places and camps).
func _quest_event(type: String, key: String, amount := 1) -> void:
	if use_quests and started:
		_quests_changed(quests.event(type, key, amount))


## Stages reached and quests done: announced, the markers moved, the next
## chapter of the story begun. `r`: quests.gd's {"stages", "done"}.
func _quests_changed(r: Dictionary) -> void:
	if r.has("error") or (r["stages"].is_empty() and r["done"].is_empty()):
		return
	for sd in r["stages"]:
		var q := Quests.quest(str(sd[0]))
		if quests.active.has(str(sd[0])):
			hud.toast("Quest: %s. Next: %s." % [q["title"], _quest_text(str(sd[0]), q["stages"][int(sd[1])]["text"])])
	for id in r["done"]:
		audio.play("discover")
		hud.toast("Quest complete: %s. Claim your reward in the Quest log%s." % [Quests.quest(id)["title"], "" if hud.character_classic else " (L)"])
		if Quests.quest(id)["kind"] == "main":
			_story_card(str(Story.chapter_of_quest(id).get("id", "")), true)   # Phase 16A: the chapter's ending
	_quest_start_main()
	_quest_markers_changed()
	if not r["done"].is_empty():
		_unlock_check()   # Phase 12D: quests can unlock content
	_save_timer = SAVE_INTERVAL - 1.0
	if hud.is_character_open():
		hud.refresh_character(_character_model())


## Starts the story's next chapter if none is under way: its place is the
## nearest of its kind to home (or to you), its camp the main island's nearest
## to that place that raiders still hold.
func _quest_start_main() -> void:
	if not use_quests or not started:
		return
	var id: String = quests.next_main()
	if id == "" or quests.current_main() != "":
		return
	var q := Quests.quest(id)
	var place := _quest_place(str(q.get("target", "")), home if home != Vector2.INF else player.pos, "")
	if place == "" and str(q.get("target", "")) != "":
		# Phase 16A: an island without that kind of place: the nearest place of
		# any kind (but a raider camp), so the story never waits on one.
		for kind in ["ruins", "cave", "shipwreck", "lighthouse", "shrine"]:
			place = _quest_place(kind, home if home != Vector2.INF else player.pos, "")
			if place != "":
				break
	var camp := ""
	if q.get("camp", false) and place != "":
		camp = _quest_camp(_place_pos(place))
	if quests.start(id, place, camp, "", day) == "":
		hud.toast("New quest: %s. %s" % [q["title"], _quest_text(id, q["stages"][0]["text"])])
		_quest_markers_changed()
		_story_started(id)   # Phase 16A


# ---------- Phase 16C: conversations ----------

const TALK_REACH := 20.0   # game pixels: how near an NPC is to talk (a little over a metre)


## The settler or soldier you'd talk to with E: the nearest within reach in
## front of you (not one hiding indoors, fighting or dead), or null.
func _talk_candidate():
	if not use_dialogue or not started or not alive or riding_horse != null or sailing != null or player.floor_level != 0:
		return null
	var best = null
	var best_d := TALK_REACH
	var face: Vector2 = player.facing.normalized() if player.facing.length() > 0.1 else Vector2.DOWN
	for group in [settlers, soldiers]:
		for n in group:
			if n.dead or (n is Settler and n.hidden):
				continue
			var d: float = n.pos.distance_to(player.pos)
			if d < best_d and (d < 6.0 or face.dot((n.pos - player.pos).normalized()) > 0.2):
				best_d = d
				best = n
	return best


## E: talks to the candidate, unless a building is nearer (its own E comes first).
func _try_talk() -> bool:
	var n = _talk_candidate()
	if n == null:
		return false
	var b := _nearest(buildings.values(), player.pos, 24.0)
	if b != null and b.reach_distance(player.pos) < n.pos.distance_to(player.pos):
		return false
	_talk_start(n)
	return true


func _talk_key(n) -> String:
	return ("settler:" + n.settler_name) if n is Settler else ("soldier:" + n.soldier_name)


func _talk_start(n) -> void:
	_talk_npc = n
	var key := _talk_key(n)
	var first: bool = not dialogue.met.has(key)
	var nodes: Dictionary = _talk_nodes(n, first)
	if not dialogue.met.has(key):
		dialogue.met[key] = day
	_talk = Dialogue.conversation(nodes, "hub", key)
	# Face each other (the NPC's model and you), and frame the NPC's face.
	var to_npc: Vector2 = (n.pos - player.pos)
	if to_npc.length() > 0.5:
		player.facing = to_npc.normalized()
		n.facing = -to_npc.normalized()
	_talk_portrait_start(n)
	audio.play("ui", Vector3.INF, -10.0)
	_talk_show()


## The chapter (16A) for what people say: its id, or "done" once the story's over.
func _talk_chapter() -> String:
	var w := Story.where(quests)
	return "done" if w["status"] == "done" else str(w["chapter"])


## What's known of `topic` (a faction) by now: the furthest entry whose chapter is over.
func _faction_line(topic: String, who: String) -> String:
	var known := []
	for entry in Lines.FACTION_TALK.get(topic, []):
		var ch := str(entry[0])
		var ok: bool = ch == "prologue" or (ch == "done" and story.ended.has("ch6")) or story.ended.has(ch)
		if ok:
			known = entry[1]
	return str(dialogue.pick("faction:%s:%d" % [topic, Lines.FACTION_TALK[topic].size()], who, known)[0])


func _steward():
	for st in settlers:
		if not st.dead:
			return st
	return null


func _captain():
	var best = null
	for s in soldiers:
		if not s.dead and (best == null or s.rank() > best.rank() or (s.rank() == best.rank() and s.soldier_name < best.soldier_name)):
			best = s
	return best


func _talk_fill(text: String) -> String:
	var stw = _steward()
	var cap = _captain()
	return text.replace("{steward}", stw.settler_name if stw != null else "the steward") \
		.replace("{captain}", cap.soldier_name if cap != null else "your best soldier") \
		.replace("{settlers}", str(settlers.size())).replace("{soldiers}", str(soldiers.size()))


## The village as a settler sees it: one of dialogue_content.gd's VILLAGE keys.
func _village_mood() -> String:
	var food := 0
	for b in buildings.values():
		if b.kind == "chest":
			for item in SETTLER_FOODS:
				food += int(b.items.get(item, 0))
	if food < settlers.size() * SETTLER_FOOD * 2:
		return "hungry"
	if world.season == "winter":
		return "winter"
	for f in _fields:
		if f.is_ripe():
			return "ripe"
	if _count("wood_wall") + _count("stone_wall") < 4:
		return "unwalled"
	var beds := 0
	for b in buildings.values():
		if b.kind == "house":
			beds += 2
	if beds > 0 and settlers.size() >= beds:
		return "crowded"
	return "well"


## The conversation with `n`: its nodes. Built from the game's state now; an
## answer that changes something (a quest accepted, handed in) builds them again.
func _talk_nodes(n, first := false) -> Dictionary:
	return _talk_settler(n, first) if n is Settler else _talk_soldier(n)


## The ask-about nodes (the factions, 16A), shared by settlers and soldiers.
func _talk_ask_nodes(nodes: Dictionary, who: String, speaker: String) -> void:
	var asks := []
	for topic in ["keepers", "red_sail", "company", "dark"]:
		nodes["about_" + topic] = {"speaker": speaker, "text": _talk_fill(_faction_line(topic, who)),
			"choices": [{"text": "Ask about something else.", "to": "ask", "do": "", "note": ""}, {"text": "That's all.", "to": "hub", "do": "", "note": ""}]}
		asks.append({"text": "About %s." % Lines.FACTION_NAMES[topic], "to": "about_" + topic, "do": "", "note": ""})
	asks.append({"text": "Never mind.", "to": "hub", "do": "", "note": ""})
	nodes["ask"] = {"speaker": speaker, "text": "What do you want to know?", "choices": asks}


func _talk_settler(st, first: bool) -> Dictionary:
	var who: String = st.settler_name
	var steward: bool = _steward() == st
	var nodes := {}
	var greet := ""
	if first:
		greet = str(dialogue.pick("settler_first", who, Lines.SETTLER_FIRST)[0]).replace("{name}", who)
	else:
		var period: String = st.period if st.period != "" else ("night" if is_night() else "day")
		greet = str(dialogue.pick("greet_" + period, who, Lines.SETTLER_GREET.get(period, Lines.SETTLER_GREET["day"]))[0])
	var hub_choices := []
	# 12C: what this settler asked of you, or could ask.
	for id in quests.active:
		if quests.active[id]["giver"] != who:
			continue
		var q := Quests.quest(id)
		var need: Dictionary = quests.turn_in_need(id)
		if need.is_empty():
			nodes["waiting"] = {"speaker": who, "text": str(dialogue.pick("waiting", who, Lines.WAITING)[0]) + " (" + _quest_text(id, q["stages"][int(quests.active[id]["stage"])]["text"]) + ".)", "to": "hub"}
			hub_choices.append({"text": "About %s..." % q["title"], "to": "waiting", "do": "", "note": ""})
		elif need["type"] == "report":
			hub_choices.append({"text": "About %s: here's what I found." % q["title"], "to": "reported", "do": "turnin:" + id, "note": "Report back (quest)"})
			nodes["reported"] = {"speaker": who, "text": str(dialogue.pick("reported", who, Lines.REPORTED)[0]), "to": "hub"}
		else:
			var have := player.count(str(need["item"]))
			var item_name := str(ITEM_NAMES.get(need["item"], need["item"])).to_lower()
			hub_choices.append({"text": "Here's the %s you asked for (%d)." % [item_name, int(need["n"])], "to": "thanks", "do": "turnin:" + id,
				"note": "Hand over (quest)" if have >= int(need["n"]) else "You have %d" % have, "enabled": have >= int(need["n"])})
			nodes["thanks"] = {"speaker": who, "text": str(dialogue.pick("thanks", who, Lines.THANKS)[0]), "to": "hub"}
	var offer := _settler_offer(who) if use_quests else ""
	if offer != "" and not dialogue.was_declined_today(offer, day):
		var q2 := Quests.quest(offer)
		var place := _offer_place(offer, who)
		var steps := PackedStringArray()
		for sg in q2["stages"]:
			steps.append(_offer_text(str(sg["text"]), place, who))
		var reward := "%d experience" % int(q2["xp"])
		if not (q2["items"] as Dictionary).is_empty():
			reward += ", " + _items_text(q2["items"])
		var accept := {"text": "I'll do it.", "to": "accepted", "do": "accept:" + offer, "note": "Accept: " + str(q2["title"])}
		var decline := {"text": "Not now.", "to": "declined", "do": "decline:" + offer, "note": "Ask again tomorrow"}
		nodes["offer"] = {"speaker": who, "text": str(dialogue.pick("offer_intro", who, Lines.OFFER_INTRO)[0]) + "\n" + _offer_text(str(q2["desc"]), place, who),
			"choices": [accept, {"text": "What would it take?", "to": "offer_more", "do": "", "note": ""}, decline]}
		nodes["offer_more"] = {"speaker": who, "text": "; then ".join(steps) + ". I'd give you " + reward + " for it.", "choices": [accept, decline]}
		nodes["accepted"] = {"speaker": who, "text": str(dialogue.pick("accepted", who, Lines.ACCEPTED)[0]), "to": "hub"}
		nodes["declined"] = {"speaker": who, "text": str(dialogue.pick("declined", who, Lines.DECLINED)[0]), "to": ""}
		hub_choices.append({"text": "Is there anything I can do for you?", "to": "offer", "do": "", "note": "A request"})
	# The village, the story (the steward), the factions.
	nodes["village"] = {"speaker": who, "text": _talk_fill(str(dialogue.pick("village_" + _village_mood(), who, Lines.VILLAGE[_village_mood()])[0])), "to": "hub"}
	hub_choices.append({"text": "How is the village?", "to": "village", "do": "", "note": ""})
	if steward and use_story:
		var ch := _talk_chapter()
		nodes["story"] = {"speaker": who, "text": _talk_fill(str(dialogue.pick("steward_" + ch, who, Lines.STEWARD.get(ch, Lines.STEWARD["prologue"]))[0])), "to": "hub"}
		hub_choices.append({"text": "What's on your mind?", "to": "story", "do": "", "note": ""})
	_talk_ask_nodes(nodes, who, who)
	hub_choices.append({"text": "What do you know about...", "to": "ask", "do": "", "note": ""})
	hub_choices.append({"text": "Goodbye.", "to": "", "do": "", "note": ""})
	nodes["hub"] = {"speaker": who, "role": "your steward" if steward else "settler", "text": greet, "choices": hub_choices}
	for k in nodes:
		if not nodes[k].has("role"):
			nodes[k]["role"] = nodes["hub"]["role"]
	return nodes


func _talk_soldier(s) -> Dictionary:
	var who: String = s.soldier_name
	var tier := clampi(s.rank() - (1 if s.rank() >= 2 else 0), 0, 2)
	var captain: bool = _captain() == s
	var nodes := {}
	var greet := str(dialogue.pick("soldier_greet_%d" % tier, who, Lines.SOLDIER_GREET[tier])[0])
	if s.hp < s.max_hp() * 0.5:
		greet += " " + str(dialogue.pick("soldier_hurt", who, Lines.SOLDIER_HURT)[0])
	elif s.inspired:
		greet += " " + str(dialogue.pick("soldier_inspired", who, Lines.SOLDIER_INSPIRED)[0])
	var hub_choices := []
	var fare: String = str(dialogue.pick("soldier_fare_%d" % tier, who, Lines.SOLDIER_FARE[tier])[0])
	nodes["fare"] = {"speaker": who, "text": fare % s.kills if fare.contains("%d") else fare, "to": "hub"}
	hub_choices.append({"text": "How are you holding up?", "to": "fare", "do": "", "note": ""})
	if captain and use_story:
		var ch := _talk_chapter()
		nodes["advice"] = {"speaker": who, "text": _talk_fill(str(dialogue.pick("captain_" + ch, who, Lines.CAPTAIN.get(ch, Lines.CAPTAIN["prologue"]))[0])), "to": "hub"}
		hub_choices.append({"text": "What's your advice, captain?", "to": "advice", "do": "", "note": ""})
	_talk_ask_nodes(nodes, who, who)
	hub_choices.append({"text": "What do you make of...", "to": "ask", "do": "", "note": ""})
	hub_choices.append({"text": "Carry on.", "to": "", "do": "", "note": ""})
	var role: String = s.rank_name() + (", your captain" if captain else "")
	nodes["hub"] = {"speaker": who, "role": role.to_lower(), "text": greet, "choices": hub_choices}
	for k in nodes:
		if not nodes[k].has("role"):
			nodes[k]["role"] = nodes["hub"]["role"]
	return nodes


## Shows where the conversation is (or ends it).
func _talk_show() -> void:
	if _talk == null or _talk.is_over():
		_talk_end()
		return
	var n: Dictionary = _talk.node()
	var answers := []
	for c in _talk.choices():
		answers.append({"text": str(c["text"]), "note": str(c.get("note", "")), "enabled": c.get("enabled", true)})
	hud.talk(str(n.get("speaker", "")), str(n.get("role", "")), str(n.get("text", "")), answers,
		_talk_vp.get_texture() if _talk_vp != null else null, _on_talk_action)
	# The line spoken (once: the panel shows it again when you hover, resize...).
	var line_key := "%s|%s" % [_talk.at, str(n.get("text", ""))]
	if voice != null and line_key != _voiced:
		_voiced = line_key
		voice.muted_by_sound = not audio.sound_on
		voice.say(_talk_key(_talk_npc) if _talk_npc != null and is_instance_valid(_talk_npc) else "", str(n.get("text", "")), _talk_npc is Soldier)
	if _talk_test != null:
		print("TALK_%s %s %d" % ["OPEN" if _talk.at == "hub" and _talk.said.size() <= 1 else "AT", _talk.at if _talk.said.size() > 1 else str(n.get("speaker", "")), answers.size()])
		if voice != null:
			print("TALK_VOICE %s %d" % [voice.mode if voice.mode != "" else "none", DisplayServer.tts_get_voices().size()])


func _on_talk_action(action: String) -> void:
	if _talk == null:
		return
	if action == "end":
		_talk.end()
		_talk_show()
		return
	if not action.begins_with("choose:"):
		return
	var ch: Array = _talk.choices()
	var i := int(action.trim_prefix("choose:"))
	if i < 0 or i >= ch.size() or not ch[i].get("enabled", true):
		return
	var c: Dictionary = _talk.choose(i)
	var act := str(c.get("do", ""))
	if act != "":
		_talk_do(act, str(c.get("to", "")))
	_talk_show()


## An answer's action, through the game's own systems; then the conversation
## is built again (what's left to say has changed) at the node it led to.
func _talk_do(act: String, to: String) -> void:
	var parts := act.split(":")
	var who := _talk_key(_talk_npc).split(":")[1] if _talk_npc != null and is_instance_valid(_talk_npc) else ""
	var ok := true
	match parts[0]:
		"accept":
			ok = _accept_quest(parts[1], who) == ""
		"decline":
			dialogue.declined[parts[1]] = day
		"turnin":
			ok = _quest_turn_in(parts[1]) == ""
	_save_timer = SAVE_INTERVAL - 1.0
	if _talk_npc == null or not is_instance_valid(_talk_npc):
		_talk.end()
		return
	var nodes: Dictionary = _talk_nodes(_talk_npc)
	if to != "" and not nodes.has(to) and _talk.nodes.has(to):
		nodes[to] = _talk.nodes[to]   # (the reply to what was done: "Thank you", "Another time")
	if not ok:
		nodes["failed"] = {"speaker": who, "role": nodes["hub"]["role"], "text": "Hm. Not now, then.", "to": "hub"}
		to = "failed"
	var keep_said: Array = _talk.said
	_talk = Dialogue.conversation(nodes, to if nodes.has(to) else ("hub" if to != "" else ""), _talk_key(_talk_npc))
	_talk.said = keep_said + _talk.said


## Phase 16C, the browser test only (?talktest=1): a settler in front of you,
## held there, so the test can talk (E), answer (keys) and end it (Esc).
## Says "TALK_OPEN <who> <answers>", "TALK_AT <node>" and "TALK_CLOSED".
var _talk_test: Settler = null


func _talk_test_setup() -> void:
	var at := player.pos + Vector2(0, -14)
	_talk_test = _spawn_settler("Wenna", 1, at, at + Vector2(80, 0), Settler.MAX_HP)   # (her home a little way off: at home, a settler is indoors, unseen)
	player.facing = Vector2(0, -1)
	cam_yaw = 0.0
	zoom = 0.8
	print("TALK_TEST_SETUP Wenna")


func _talk_end() -> void:
	if _talk_test != null:
		print("TALK_CLOSED")
		if voice != null:
			print("TALK_VOICE_SYLLABLES %d" % voice.syllables)
	hud.close_talk()
	if voice != null:
		voice.stop()
	_voiced = ""
	_talk = null
	_talk_npc = null
	if _talk_vp != null:
		_talk_vp.queue_free()
		_talk_vp = null


## While talking: the game waits (a panel is open), but the NPC turns to you
## and keeps its idle breathing; the conversation ends if they're gone.
func _talk_tick(delta: float) -> void:
	if _talk == null:
		return
	if _talk_npc == null or not is_instance_valid(_talk_npc) or _talk_npc.dead or not alive:
		_talk.end()
		_talk_show()
		return
	var n = _talk_npc
	var to_you: Vector2 = player.pos - n.pos
	if to_you.length() > 0.5:
		n._model.rotation.y = lerp_angle(n._model.rotation.y, atan2(to_you.x, to_you.y), minf(delta * 8.0, 1.0))
	n._body.play("idle")
	n._body.tick(delta)
	_talk_portrait_aim()


## The portrait: a small camera on the NPC's face in the same world (no copy,
## no camera move for you), 15 frames a second while the conversation lasts.
func _talk_portrait_start(n) -> void:
	if _talk_vp != null:
		_talk_vp.queue_free()
	_talk_vp = SubViewport.new()
	_talk_vp.size = Vector2i(232, 264)
	_talk_vp.world_3d = get_viewport().world_3d
	_talk_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_talk_vp.positional_shadow_atlas_size = 0
	var cam := Camera3D.new()
	cam.name = "Cam"
	cam.fov = 28.0
	cam.near = 0.05
	cam.far = 30.0
	_talk_vp.add_child(cam)
	add_child(_talk_vp)
	_talk_portrait_aim()


func _talk_portrait_aim() -> void:
	if _talk_vp == null or _talk_npc == null or not is_instance_valid(_talk_npc):
		return
	var cam := _talk_vp.get_node("Cam") as Camera3D
	var head: Vector3 = _talk_npc.global_position + Vector3(0, 1.55 if _talk_npc is Settler else 1.62, 0)
	var fwd := Vector3(sin(_talk_npc._model.rotation.y), 0, cos(_talk_npc._model.rotation.y))
	# Three-quarters on, to one side: you stand in front of them, and a camera
	# straight in front would be inside you.
	var side := fwd.rotated(Vector3.UP, 1.0)
	cam.global_position = head + side * 1.1 + Vector3(0, 0.08, 0)
	cam.look_at(head - Vector3(0, 0.1, 0), Vector3.UP)


# ---------- Phase 16A: the main storyline ----------

## A chapter's text with its place and camp (kept when it began: the quest
## forgets them once done), the steward and the captain filled in.
func _story_text(ch: Dictionary, text: String) -> String:
	var names: Dictionary = story.names.get(str(ch.get("id", "")), {})
	var q_id := str(ch.get("quest", ""))
	if quests.active.has(q_id):
		names = {"place": _quest_text(q_id, "{place}"), "camp": _quest_text(q_id, "{camp}")}
	return text.replace("{place}", str(names.get("place", "the place"))).replace("{camp}", str(names.get("camp", "their camp"))) \
		.replace("{steward}", _story_who("steward")).replace("{captain}", _story_who("captain"))


## Who plays a story character now (story.gd CHARACTERS' "bound"): the
## steward is your village's first settler, the captain your best soldier.
func _story_who(id: String) -> String:
	match id:
		"steward":
			for st in settlers:
				if not st.dead and str(st.settler_name) != "":
					return "%s, your steward," % st.settler_name
			return "the first settler who comes"
		"captain":
			var best = null
			for s in soldiers:
				if not s.dead and (best == null or s.rank() > best.rank() or (s.rank() == best.rank() and s.soldier_name < best.soldier_name)):
					best = s
			return ("%s, your captain," % best.soldier_name) if best != null else "your best soldier"
	return ""


## A chapter has begun: its place and camp kept, and its card shown.
func _story_started(quest_id: String) -> void:
	var ch := Story.chapter_of_quest(quest_id)
	if ch.is_empty():
		return
	story.names[ch["id"]] = {"place": _quest_text(quest_id, "{place}"), "camp": _quest_text(quest_id, "{camp}")}
	if use_story and started:
		_story_card(str(ch["id"]), false)


## After a load: the chapter under way, introduced if it hasn't been.
func _story_resume() -> void:
	var cur: String = quests.current_main()
	if cur == "" or not use_story:
		return
	var ch := Story.chapter_of_quest(cur)
	if not story.names.has(ch["id"]):
		story.names[ch["id"]] = {"place": _quest_text(cur, "{place}"), "camp": _quest_text(cur, "{camp}")}
	if not story.seen.has(ch["id"]):
		_story_card(str(ch["id"]), false)


## A chapter card (the reward cards' style, 12E): its number and title, its
## hook, its first step; or its ending. Each once, ever (story.seen/ended).
func _story_card(ch_id: String, ending: bool) -> void:
	if not use_story or ch_id == "":
		return
	var ch := Story.chapter(ch_id)
	if ch.is_empty() or (story.ended if ending else story.seen).has(ch_id):
		return
	(story.ended if ending else story.seen)[ch_id] = true
	var head := "Prologue" if ch_id == "prologue" else "Chapter %s of %s" % [ch["number"], Story.quest_chapters()[-1]["number"]]
	var lines := []
	if not ending:
		var q_id := str(ch["quest"])
		var first := ""
		if quests.active.has(q_id):
			first = _quest_text(q_id, Quests.quest(q_id)["stages"][int(quests.active[q_id]["stage"])]["text"])
		elif ch_id == "prologue" and obj.current_main() != "":
			first = Objectives.objective(obj.current_main())["title"]
		if first != "":
			lines.append({"icon": "m_scroll", "text": "First: " + first})
	hud.reward_card({"key": "story:%s:%s" % ["end" if ending else "start", ch_id], "header": (head + ("  ·  complete" if ending else "")).to_upper(),
		"title": str(ch["title"]), "icon": "m_horn" if not ending else "lantern", "lines": lines,
		"reason": _story_text(ch, str(ch["ending"] if ending else ch["hook"])),
		"more": "The full briefing is in the Quest log (L)." if not ending and ch_id != "prologue" else ("Read it again in the Quest log (L)." if ending else "")})
	_save_timer = SAVE_INTERVAL - 1.0


## The Quest log's "Briefing": the chapter's briefing, its ending once done,
## and the optional objectives that go with it.
func _story_briefing(quest_id: String) -> void:
	var ch := Story.chapter_of_quest(quest_id)
	if ch.is_empty() or not use_story:
		return
	var text := _story_text(ch, str(ch["intro"]))
	if quests.done.has(quest_id):
		text += "\n\n" + _story_text(ch, str(ch["ending"]))
	var leads := PackedStringArray()
	for id in ch["leads"]:
		var o := Objectives.objective(str(id))
		if not o.is_empty():
			leads.append("%s%s" % [o["title"], " (done)" if obj.done.has(str(id)) else ""])
	if not leads.is_empty():
		text += "\n\nAlong the way (optional): " + ", ".join(leads) + "."
	hud.open_dialog("Chapter %s · %s" % [ch["number"], ch["title"]], text, PackedStringArray(["Close"]), Callable())


## The island's story so far, in three short pages (a dialog each, Next to
## turn): the premise and the chapters told up to now; the history; the factions.
func _story_book(page := 0) -> void:
	if not use_story:
		return
	var title := "The Story of Lantern Skerry"
	var text := ""
	match page:
		0:
			var w := Story.where(quests)
			var told := PackedStringArray()
			for c in Story.CHAPTERS:
				if story.ended.has(c["id"]):
					told.append("%s. %s: done." % [c["number"], c["title"]])
				elif c["id"] == w["chapter"]:
					told.append("%s. %s: %s." % [c["number"], c["title"], w["status"]])
			text = Story.PREMISE + "\n\n" + "\n".join(told)
		1:
			title = "Lantern Skerry: its history"
			var parts := PackedStringArray()
			for h in Story.HISTORY:
				parts.append("%s. %s" % [h[0], h[1]])
			text = "\n".join(parts)
		_:
			title = "Lantern Skerry: who's who"
			var parts2 := PackedStringArray()
			for f in Story.FACTIONS:
				parts2.append("%s (%s). %s" % [f["name"], {"yours": "with you", "against": "against you", "gone": "gone"}[f["side"]], f["about"]])
			text = "\n".join(parts2)
	var buttons := PackedStringArray(["Close"]) if page >= 2 else PackedStringArray(["Close", "Next"])
	hud.open_dialog(title, text, buttons, func(c, _t): if c == 1: _story_book.call_deferred(page + 1))


## The nearest place of `type` to `from` ("" if the island has none);
## "shrine_other": a shrine other than `not_id`; "<type>_second" (Phase 16A):
## the second-nearest of that type (the nearest if there's only one).
func _quest_place(type: String, from: Vector2, not_id: String) -> String:
	if type == "":
		return ""
	var second := type.ends_with("_second")
	var want := "shrine" if type == "shrine_other" else type.trim_suffix("_second")
	var ranked := []
	for d in world.pois:
		if str(d["type"]) != want or str(d["id"]) == not_id:
			continue
		ranked.append([world.cell_center(d["cell"]).distance_to(from), str(d["id"])])
	if ranked.is_empty():
		return ""
	ranked.sort_custom(func(a, b): return a[0] < b[0])
	return str(ranked[1][1]) if second and ranked.size() > 1 else str(ranked[0][1])


## The main island's raider camp nearest `at`, preferring one raiders hold now.
func _quest_camp(at: Vector2) -> String:
	var best := ""
	var best_d := INF
	for c in camps:
		if int(c["islet"]) >= 0:
			continue
		var d: float = c["pos"].distance_to(at) + (0.0 if _camp_holds(c["id"]) else 100000.0)
		if d < best_d:
			best_d = d
			best = str(c["id"])
	return best


func _place_pos(id: String) -> Vector2:
	for d in world.pois:
		if str(d["id"]) == id:
			return world.cell_center(d["cell"])
	return Vector2.INF


func _place_name(id: String) -> String:
	for d in world.pois:
		if str(d["id"]) == id:
			return str(d["name"])
	return "a place"


## A quest text with its place, camp and giver filled in.
func _quest_text(id: String, text: String) -> String:
	var a: Dictionary = quests.active.get(id, {})
	var camp_name := "the raider camp"
	if a.get("camp", "") != "":
		camp_name = str(_camp(str(a["camp"])).get("name", camp_name))
	var giver := str(a.get("giver", ""))
	if giver.begins_with("shrine-") or giver == "":
		giver = "the shrine" if giver != "" else "a settler"
	return text.replace("{place}", _place_name(str(a.get("place", "")))).replace("{camp}", camp_name).replace("{giver}", giver)


## Whether quest `id` can be offered now (quests on, not under way or done, room for it).
func _can_offer(id: String) -> bool:
	return use_quests and started and quests.status(id) in ["available", "failed"] and quests.active_side().size() < Quests.MAX_ACTIVE_SIDE


## The request a settler has for you: the first settler quest open to be asked,
## in an order of their own (each settler asks for different things first);
## nothing while they're waiting on one already.
func _settler_offer(settler_name: String) -> String:
	for id in quests.active:
		if quests.active[id]["giver"] == settler_name:
			return ""
	var open := Quests.QUESTS.filter(func(q): return q.get("giver", "") == "settler" and _can_offer(q["id"])).map(func(q): return q["id"])
	open.sort_custom(func(a, b): return hash(settler_name + a) < hash(settler_name + b))
	return open[0] if not open.is_empty() else ""


## A settler's row in the village panel: Hand over / Report for their request, or Ask.
func _settler_quest_row(st: Settler, row: Dictionary) -> void:
	for id in quests.active:
		if quests.active[id]["giver"] != st.settler_name:
			continue
		var need: Dictionary = quests.turn_in_need(id)
		if need.is_empty():
			row["detail"] = "waiting: %s" % Quests.quest(id)["title"]
		elif need["type"] == "report":
			row["button"] = "Report"
			row["detail"] = "waiting to hear: %s" % Quests.quest(id)["title"]
			row["action"] = "quest_turnin:" + id
		else:
			row["button"] = "Hand over"
			row["detail"] = "asks for %d %s (you have %d)" % [int(need["n"]), str(ITEM_NAMES.get(need["item"], need["item"])).to_lower(), player.count(need["item"])]
			row["action"] = "quest_turnin:" + id
			row["enabled"] = player.count(need["item"]) >= int(need["n"])
		return
	var offer := _settler_offer(st.settler_name)
	if offer != "":
		row["button"] = "Ask"
		row["action"] = "quest_ask:" + st.settler_name


## Offers side quest `id` from `giver` (a settler's name, or a shrine's place
## id), with the existing dialog: what it asks and pays; Accept or Not now.
func _offer_quest(id: String, giver: String) -> void:
	if id == "" or not _can_offer(id):
		hud.toast("%s has nothing to ask of you now." % giver if not giver.begins_with("shrine") else "The shrine is silent.")
		return
	var q := Quests.quest(id)
	var from := home if home != Vector2.INF else player.pos
	if giver.begins_with("shrine"):
		from = _place_pos(giver)
	else:
		for st in settlers:
			if st.settler_name == giver:
				from = st.home
	var place := _quest_place(str(q.get("target", "")), from, giver)
	if q.has("target") and place == "":
		hud.toast("There's no such place on this island.")
		return
	var steps := PackedStringArray()
	for sg in q["stages"]:
		steps.append("• " + _offer_text(str(sg["text"]), place, giver))
	var reward := "%d experience" % int(q["xp"])
	if not (q["items"] as Dictionary).is_empty():
		reward += ", " + _items_text(q["items"])
	hud.open_dialog(q["title"], _offer_text(str(q["desc"]), place, giver) + "\n\n" + "\n".join(steps) + "\n\nReward: " + reward + ".",
		PackedStringArray(["Accept", "Not now"]), func(c, _t):
			if c == 0:
				_accept_quest(id, giver))


## The quest's place for `giver` (a settler's name or a shrine's place id).
func _offer_place(id: String, giver: String) -> String:
	var q := Quests.quest(id)
	var from := home if home != Vector2.INF else player.pos
	if giver.begins_with("shrine"):
		from = _place_pos(giver)
	else:
		for st in settlers:
			if st.settler_name == giver:
				from = st.home
	return _quest_place(str(q.get("target", "")), from, giver)


## Accepts side quest `id` from `giver` (the offer dialog's Accept, or a
## conversation's "I'll do it"). Returns "" or why not (12C's start()).
func _accept_quest(id: String, giver: String) -> String:
	var q := Quests.quest(id)
	var why: String = quests.start(id, _offer_place(id, giver), "", giver, day)
	if why != "":
		hud.toast(why)
		return why
	audio.play("discover")
	hud.toast("Quest accepted: %s. It's in your Quest log%s." % [q["title"], "" if hud.character_classic else " (L)"])
	_quest_markers_changed()
	_save_timer = SAVE_INTERVAL - 1.0
	return ""


func _offer_text(text: String, place: String, giver: String) -> String:
	return text.replace("{place}", _place_name(place)).replace("{giver}", "the shrine" if giver.begins_with("shrine") else giver)


## Hands over what quest `id`'s stage asks (or reports back) to its giver.
func _quest_turn_in(id: String) -> String:
	if not quests.active.has(id):
		return "You're not on that quest."
	var need: Dictionary = quests.turn_in_need(id)
	var have := player.count(str(need.get("item", ""))) if need.get("type", "") == "deliver" else 0
	var r: Dictionary = quests.turn_in(id, str(quests.active[id]["giver"]), have)
	if r.has("error"):
		hud.toast(str(r["error"]))
		return str(r["error"])
	if need["type"] == "deliver":
		player.add_item(str(need["item"]), -int(need["n"]))
	audio.play("craft")
	_quests_changed(r)
	return ""


func _quest_abandon(id: String) -> String:
	if not use_quests:
		return "Quests are off."
	var why: String = quests.abandon(id)
	if why != "":
		hud.toast(why)
		return why
	hud.toast("Quest abandoned: %s. It can be asked for again." % Quests.quest(id)["title"])
	_quest_markers_changed()
	_save_timer = SAVE_INTERVAL - 1.0
	hud.refresh_character(_character_model())
	return ""


## The places the quests' current stages ask you to reach (looked up as places are checked).
func _quest_markers_changed() -> void:
	_quest_reach.clear()
	for id in quests.active:
		var a: Dictionary = quests.active[id]
		for r in Quests.quest(id)["stages"][int(a["stage"])]["reqs"]:
			if r[0] == "reach":
				_quest_reach[str(a["place"])] = true


## Where the main quest's current stage and the tracked side quest point:
## their place, camp, the asking settler's home, or your home (for building).
func _quest_where(id: String) -> Array:
	var out := []
	var a: Dictionary = quests.active[id]
	for r in Quests.quest(id)["stages"][int(a["stage"])]["reqs"]:
		match str(r[0]):
			"reach", "search":
				out.append(_place_pos(str(a["place"])))
			"clear":
				out.append(_camp(str(a["camp"])).get("pos", Vector2.INF))
			"deliver", "report":
				var at := Vector2.INF
				for st in settlers:
					if st.settler_name == str(a["giver"]):
						at = st.home
				out.append(at)
			"building":
				out.append(home)
	return out.filter(func(v): return v != Vector2.INF)


func _quest_map_items() -> Array:
	var items := []
	var seen := {}
	for id in [quests.current_main(), quests.tracked]:
		if id == "" or not quests.active.has(id):
			continue
		for at in _quest_where(id):
			var k := Vector2i(at / 32.0)
			if not seen.has(k):
				seen[k] = true
				items.append(["quest", at, Quests.quest(id)["title"]])
	return items


func _open_quests() -> void:
	if not use_quests or hud.character_classic or not started:
		return
	hud.show_character(_character_model(), _on_inventory_action, player, "quests")


## The Quest log's data: every quest with its status, stages and progress.
func _quests_model() -> Dictionary:
	var list := []
	for q in Quests.QUESTS:
		var id: String = q["id"]
		var st: String = quests.status(id)
		var a: Dictionary = quests.active.get(id, {})
		var stage := int(a.get("stage", (q["stages"] as Array).size() if st in ["done", "claimed"] else -1))
		var stages := []
		for i in (q["stages"] as Array).size():
			var sg: Dictionary = q["stages"][i]
			var reqs := []
			if i == stage and not a.is_empty():
				for j in (sg["reqs"] as Array).size():
					var rp: Array = quests.req_progress(id, j)
					var r: Array = sg["reqs"][j]
					reqs.append({"label": _quest_text(id, str(r[3])), "have": rp[0], "need": rp[1], "turn_in": r[0] in Quests.TURN_IN})
			stages.append({"text": _quest_text(id, str(sg["text"])), "state": "done" if i < stage else ("current" if i == stage else "pending"), "reqs": reqs})
		var giver: String = str(a.get("giver", ""))
		var items := []
		for item in q["items"]:
			items.append({"id": item, "name": ITEM_NAMES.get(item, item), "n": int(q["items"][item])})
		var where := ""
		if not a.is_empty() and (id == quests.current_main() or id == quests.tracked) and not _quest_where(id).is_empty():
			where = "Marked on your map (M)."
		list.append({"id": id, "kind": q["kind"], "title": q["title"], "status": st,
			"desc": _quest_text(id, str(q["desc"])) if not a.is_empty() else str(q["desc"]).replace("{place}", "a place").replace("{giver}", "a settler").replace("{camp}", "a raider camp"),
			"giver": ("Asked by " + giver) if q["kind"] == "side" and giver != "" and not giver.begins_with("shrine") else ("Asked at a shrine" if giver.begins_with("shrine") else ""),
			"from": "Your settlers ask for this (E at a cottage)" if q.get("giver", "") == "settler" else ("Ask at a shrine" if q.get("giver", "") == "shrine" else "The island's story"),
			"stage": stage, "stages": stages, "xp": int(q["xp"]), "items": items, "tracked": id == quests.tracked or id == quests.current_main(),
			"failed": int(quests.failed.get(id, 0)), "where": where,
			"chapter": str(Story.chapter_of_quest(id).get("number", "")), "chapters": str(Story.quest_chapters()[-1]["number"]),
			"chapter_title": str(Story.chapter_of_quest(id).get("title", "")), "brief": use_story and q["kind"] == "main" and st != "available"})   # Phase 16A
	return {"story": use_story, "quests": list, "claimable": quests.claimable(), "xp_on": use_progression, "side_room": Quests.MAX_ACTIVE_SIDE - quests.active_side().size()}


# ---------- Phase 12D: unlockable content ----------

## The build menu's pages: without the beacon when unlockables are off.
func _build_pages() -> Array:
	if use_build_system:
		# Phase 14A: from the categories (building_catalog.gd); the same pages and keys as before.
		return Catalog.pages(Structure.ORDER, Callable() if use_unlockables else func(k): return Unlocks.for_building(k).is_empty())
	if use_unlockables:
		return Structure.PAGES
	return Structure.PAGES.map(func(pg): return (pg as Array).filter(func(k): return Unlocks.for_building(k).is_empty()))


## Why content gated by unlockable `u` can't be had now: "" (it's unlocked,
## or not gated), "hidden" (unlockables are off: not offered at all), or its
## requirements still to meet, in words.
func _locked_reason(u: Dictionary) -> String:
	if u.is_empty():
		return ""
	if not use_unlockables:
		return "hidden"
	if unlocks.is_unlocked(u["id"]):
		return ""
	var left := PackedStringArray()
	for r in u["reqs"]:
		if not _unlock_met(r):
			left.append(_req_text(r))
	return "; ".join(left)


## Whether a requirement is met, read from 12A, 12B, 12C and the places searched.
func _unlock_met(r: Array) -> bool:
	match str(r[0]):
		"level":
			return use_progression and prog.level >= int(r[1])
		"skill":
			return use_progression and prog.rank(str(r[1])) >= int(r[2])
		"objective":
			return use_objectives and obj.done.has(str(r[1]))
		"milestone":
			return use_objectives and obj.milestone_tier(str(r[1])) >= int(r[2])
		"quest":
			return use_quests and quests.done.has(str(r[1]))
		"looted":
			return _looted_count(str(r[1])) >= int(r[2])
	return false


func _looted_count(type: String) -> int:
	if _poi_types.is_empty():
		for d in world.pois:
			_poi_types[str(d["id"])] = str(d["type"])
	var n := 0
	for id in poi_looted:
		if str(_poi_types.get(id, "")) == type:
			n += 1
	return n


## A requirement in words ("Reach level 8", "Finish the quest Wreckers' Tide"...).
func _req_text(r: Array) -> String:
	match str(r[0]):
		"level":
			return "Reach level %d" % int(r[1])
		"skill":
			return "Learn %s (rank %d)" % [Progression.skill(str(r[1])).get("name", r[1]), int(r[2])]
		"objective":
			return "Complete the objective %s" % Objectives.objective(str(r[1])).get("title", r[1])
		"milestone":
			var m := Objectives.milestone(str(r[1]))
			return "Reach the milestone %s, tier %d (%d %s)" % [m.get("title", r[1]), int(r[2]), int(m["tiers"][int(r[2]) - 1]), m.get("unit", "")]
		"quest":
			return "Finish the quest %s" % Quests.quest(str(r[1])).get("title", r[1])
		"looted":
			return "Search %s and take what's there (%d)" % [{"ruins": "a ruin", "cave": "a cave", "shipwreck": "a shipwreck", "lighthouse": "a lighthouse", "shrine": "a shrine"}.get(str(r[1]), "a place"), int(r[2])]
	return str(r)


## Unlocks what's now met, once each, and says so (one notice for several).
## Returns the ids unlocked. Nothing with ?unlockables=0 or before the game starts.
func _unlock_check() -> Array:
	_rewards_check.call_deferred()   # Phase 12E: whatever could unlock content can complete an achievement
	if not use_unlockables or not started:
		return []
	var got: Array = unlocks.check(_unlock_met)
	if got.is_empty():
		return got
	var names := PackedStringArray()
	for id in got:
		names.append(Unlocks.unlock(id)["name"])
	audio.play("discover")
	hud.toast("Unlocked: %s. See %s in your Catalogue%s." % [", ".join(names), "it" if got.size() == 1 else "them", "" if hud.character_classic else " (U)"])
	_save_timer = SAVE_INTERVAL - 1.0
	if hud.is_character_open():
		hud.refresh_character(_character_model())
	return got


func _open_catalogue() -> void:
	if not use_unlockables or hud.character_classic or not started:
		return
	hud.show_character(_character_model(), _on_inventory_action, player, "unlocks")


## The Catalogue's data: every unlockable, locked or not, its requirements (met
## or not), where it's made or built, and what it costs.
func _catalogue_model() -> Dictionary:
	var list := []
	for u in Unlocks.UNLOCKS:
		var reqs := []
		for r in u["reqs"]:
			reqs.append({"text": _req_text(r), "met": _unlock_met(r)})
		var where := ""
		var cost := {}
		var stat := ""
		match str(u["kind"]):
			"gear":
				var g := Gear.info(str(u["gear"]), int(u["tier"]))
				where = "Forged at a %s" % str(g["station"])
				cost = g["cost"]
				stat = Gear.stat_text(str(u["gear"]), int(u["tier"]))
				if str(u["gear"]) == "armour":
					stat += ", %d%% against the cold" % int(round(float(g["warmth"]) * 100.0))
			"recipe":
				where = "Made at a %s" % str(u["station"])
				for rr in Structure.RECIPES[u["station"]]:
					if rr["id"] == u["recipe"]:
						cost = rr["cost"]
						stat = str(rr["about"])
			"building":
				var info := Structure.info(str(u["building"]))
				where = "Built in build mode (B), page 2"
				cost = info["cost"]
				stat = "%d health · at most %d" % [int(info["hp"]), MAX_BEACONS]
		var unlocked: bool = unlocks.is_unlocked(u["id"])
		var met := reqs.filter(func(q): return q["met"]).size()
		list.append({"id": u["id"], "kind": u["kind"], "category": u["category"], "name": u["name"], "icon": u["icon"], "about": u["about"],
			"status": "unlocked" if unlocked else ("available" if met == reqs.size() else "locked"), "new": unlocks.new.has(u["id"]),
			"reqs": reqs, "where": where, "cost_text": _items_text(cost) if not cost.is_empty() else "free", "stat": stat,
			"gear": u.get("gear", ""), "tier": int(u.get("tier", -1)), "building": u.get("building", "")})
	return {"list": list, "unlocked": unlocks.unlocked.size(), "total": Unlocks.UNLOCKS.size(), "new": unlocks.new.size(), "world": world}


# ---------- Phase 12E: rewards ----------

## Pays a reward 12E adds (a level's, a chart's, an achievement's) once: its
## experience under the same key through 12A (so it's never paid twice even
## without this ledger), its items into your pack, and a line in the history.
## Returns the history entry, or {} if it was already paid.
func _grant(key: String, category: String, title: String, reason: String, xp_source: String, xp: int, items: Dictionary, points := 0) -> Dictionary:
	if not use_rewards or rewards.has(key):
		return {}
	for item in items:
		if int(items[item]) < 0:
			return {}   # (never: the tables hold no negative amounts)
	# The ledger first, then the payment: a reward recorded is never paid again.
	if not rewards.record(key, category, title, reason, 0, items, day, time_label(), points):
		return {}
	var e: Dictionary = rewards.history[-1]
	var gained := _xp(xp_source, xp, key) if xp > 0 else 0
	if use_progression:
		prog.firsts[key] = true   # (12A's one-off keys: kept even for a reward without experience)
	e["xp"] = gained
	for item in items:
		player.add_item(item, int(items[item]))
	_save_timer = SAVE_INTERVAL - 1.0
	return e


## Pays every reward 12E adds that's now earned, once: each level reached,
## each kind of place charted, each achievement. Called on the events that
## could earn one (and when a game starts, for what an older save had earned).
## Nothing with ?rewards=0 or before the game starts.
func _rewards_check() -> void:
	if not use_rewards or not started or _rewards_busy:
		return
	_rewards_busy = true
	var paid := []
	for round in 3:   # (a reward's experience can reach a level, whose reward is paid in the next round)
		var before := paid.size()
		_rewards_round(paid)
		if paid.size() == before:
			break
	_rewards_busy = false
	if not paid.is_empty():
		audio.play("discover")
		_show_reward_cards(paid)
		if hud.is_character_open():
			hud.refresh_character(_character_model())


func _rewards_round(paid: Array) -> void:
	# Levels: each one's skill point (12A's) and, at some, supplies.
	if use_progression:
		for lv in range(2, prog.level + 1):
			var key: String = "level:%d" % lv
			if rewards.has(key):
				continue
			var items: Dictionary = Rewards.LEVEL_REWARDS.get(lv, {})
			var e: Dictionary = _grant(key, "level", "Level %d" % lv, "Level reached", "", 0, items, Progression.POINTS_PER_LEVEL)
			if not e.is_empty():
				paid.append(e)
	# Charts: every place of one kind found.
	for kind in Rewards.CHARTS:
		var key: String = "chart:" + kind
		if rewards.has(key):
			continue
		var cp := _chart_progress(kind)
		if cp[0] >= cp[1]:
			var c: Array = Rewards.CHARTS[kind]
			var e: Dictionary = _grant(key, "exploration", _chart_title(kind), "All %d %s found" % [cp[1], Rewards.CHART_NAMES[kind]], "exploration", int(c[0]), c[1])
			if not e.is_empty():
				paid.append(e)
	# Achievements.
	for a in Rewards.ACHIEVEMENTS:
		var key: String = "ach:" + str(a["id"])
		if rewards.has(key):
			continue
		var ap := _ach_progress(a)
		if ap[0] >= ap[1]:
			var e: Dictionary = _grant(key, "achievement", str(a["title"]), str(a["desc"]), "objectives", int(a["xp"]), a["items"])
			if not e.is_empty():
				paid.append(e)


## Reward cards: one each, or one for several paid at once (an older save
## catching up, a level and an achievement together), never repeated.
func _show_reward_cards(entries: Array) -> void:
	if entries.size() <= 2:
		for e in entries:
			hud.reward_card(_reward_card(e))
		return
	var xp := 0
	var items := {}
	var titles := PackedStringArray()
	var pts := 0
	for e in entries:
		xp += int(e["xp"])
		pts += int(e["pts"])
		titles.append(str(e["t"]))
		for item in e["items"]:
			items[item] = int(items.get(item, 0)) + int(e["items"][item])
	hud.reward_card({"key": "batch:%d" % rewards.history.size(), "title": "%d rewards" % entries.size(), "type": "Rewards",
		"icon": "gold", "lines": _reward_lines(xp, pts, items), "reason": ", ".join(titles.slice(0, 4)) + (" and more" if titles.size() > 4 else ""),
		"more": "See them all in your Rewards (O)."})


func _reward_card(e: Dictionary) -> Dictionary:
	var icon: String = {"quest": "m_horn", "objective": "m_scroll", "milestone": "m_scroll", "exploration": "lantern",
		"level": "xp", "achievement": "gold"}.get(str(e["c"]), "gold")
	return {"key": str(e["k"]), "title": str(e["t"]), "type": Rewards.CATEGORY_NAMES.get(str(e["c"]), "Reward"), "icon": icon,
		"lines": _reward_lines(int(e["xp"]), int(e["pts"]), e["items"]), "reason": str(e["r"])}


## What a reward gave, as lines for a card or the history ("+60 experience", "2 steel").
func _reward_lines(xp: int, pts: int, items: Dictionary) -> Array:
	var lines := []
	if xp > 0:
		lines.append({"icon": "xp", "text": "+%d experience" % xp})
	if pts > 0:
		lines.append({"icon": "n_check", "text": "+%d skill point%s" % [pts, "" if pts == 1 else "s"]})
	for item in items:
		lines.append({"icon": str(item), "text": "%d %s" % [int(items[item]), str(ITEM_NAMES.get(item, item))]})
	return lines


func _chart_title(kind: String) -> String:
	return "All the ruins charted" if kind == "ruins" else "Every %s charted" % str(Rewards.CHART_NAMES[kind]).trim_suffix("s")


## Places of `kind` found, and how many there are (the island is fixed).
func _chart_progress(kind: String) -> Array:
	var n := 0
	for id in poi_found:
		if str(id).begins_with(kind + "-"):
			n += 1
	return [n, int(World.POI_COUNTS.get(kind, 0))]


## An achievement's progress, [have, need], read from the game's own state.
func _ach_progress(a: Dictionary) -> Array:
	var c: Array = a["cond"]
	match str(c[0]):
		"structures":
			return [mini(_count(str(c[1])), int(c[2])), int(c[2])]
		"fortress":
			return [mini(_count("stone_wall"), int(c[1])) + mini(_count("archer_tower"), int(c[2])), int(c[1]) + int(c[2])]
		"gear":
			var want: Dictionary = c[1]
			var n := 0
			for kind in want:
				if _gear_tier(kind) >= int(want[kind]):
					n += 1
			return [n, want.size()]
		"looted_kinds":
			var kinds: Array = c[1]
			var seen := {}
			for id in poi_looted:
				var k: String = str(id).get_slice("-", 0)
				if k in kinds:
					seen[k] = true
			return [seen.size(), kinds.size()]
		"quests_all":   # (Phase 16A: 12C's quests, as when it was earned)
			return [Quests.TALE_IDS.filter(func(id): return quests.done.has(id)).size() if use_quests else 0, Quests.TALE_IDS.size()]
		"unlocks_all":
			return [unlocks.unlocked.size() if use_unlockables else 0, Unlocks.UNLOCKS.size()]
		"skill_max":
			if use_progression:
				for s in Progression.SKILLS:
					if prog.rank(s["id"]) >= int(s["max"]):
						return [1, 1]
			return [0, 1]
		"blocks":
			return [mini(int(rewards.stats.get("blocks", 0)), int(c[1])), int(c[1])]
	return [0, 1]


func _achievements_done() -> int:
	var n := 0
	for a in Rewards.ACHIEVEMENTS:
		if rewards.has("ach:" + str(a["id"])):
			n += 1
	return n


## Fills the ledger with rewards the game paid that it doesn't list (a save
## from before 12E, or played with ?rewards=0): marked as earlier, paid
## nothing again. Levels with supplies are left for the next check, which pays
## the supplies (12E's own reward); the others are recorded with their point.
func _rewards_reconcile() -> void:
	var filled := [0]   # (a lambda can change an array it captured, not an int)
	var add := func(key: String, cat: String, title: String, reason: String, xp: int, items: Dictionary, pts := 0) -> void:
		if not rewards.has(key) and rewards.record(key, cat, title, reason, xp, items, 0, "earlier", pts):
			filled[0] += 1
	for id in quests.claimed:
		var q := Quests.quest(str(id))
		if not q.is_empty():
			add.call("quest:" + str(id), "quest", str(q["title"]), "Quest finished", int(q["xp"]), q["items"])
	for id in obj.claimed:
		var o := Objectives.objective(str(id))
		if not o.is_empty():
			add.call("obj:" + str(id), "objective", str(o["title"]), "Objective done", int(o["xp"]), o["items"])
	for id in obj.ms_claimed:
		var m := Objectives.milestone(str(id))
		if m.is_empty():
			continue
		for tier in range(1, int(obj.ms_claimed[id]) + 1):
			add.call("ms:%s:%d" % [id, tier], "milestone", "%s, tier %d" % [m["title"], tier], "Milestone reached", int(m["xp"][tier - 1]), {})
	for data in world.pois:
		if poi_looted.has(data["id"]):
			add.call("loot:" + str(data["id"]), "exploration", str(data["name"]), "Finds taken", 0, Poi.LOOT.get(str(data["type"]), {}))
	if use_progression:
		for lv in range(2, prog.level + 1):
			# A level's supplies are 12E's own: paid at the next check unless 12A's
			# one-off keys show them paid already.
			if not Rewards.LEVEL_REWARDS.has(lv) or prog.firsts.has("level:%d" % lv):
				add.call("level:%d" % lv, "level", "Level %d" % lv, "Level reached", 0, Rewards.LEVEL_REWARDS.get(lv, {}), Progression.POINTS_PER_LEVEL)
		# 12E's charts and achievements already paid (12A keeps their keys).
		for kind in Rewards.CHARTS:
			if prog.firsts.has("chart:" + kind):
				add.call("chart:" + kind, "exploration", _chart_title(kind), "All %d %s found" % [int(World.POI_COUNTS.get(kind, 0)), Rewards.CHART_NAMES[kind]],
					int(Rewards.CHARTS[kind][0]), Rewards.CHARTS[kind][1])
		for ach in Rewards.ACHIEVEMENTS:
			if prog.firsts.has("ach:" + str(ach["id"])):
				add.call("ach:" + str(ach["id"]), "achievement", str(ach["title"]), str(ach["desc"]), int(ach["xp"]), ach["items"])
	if filled[0] > 0:
		rewards.earlier = true


func _open_rewards() -> void:
	if not use_rewards or hud.character_classic or not started:
		return
	hud.show_character(_character_model(), _on_inventory_action, player, "rewards")


## The Rewards page's data: the achievements (progress, reward, done or not),
## the history (newest first), the totals, and what the next level brings.
func _rewards_model() -> Dictionary:
	var achs := []
	for a in Rewards.ACHIEVEMENTS:
		var ap := _ach_progress(a)
		achs.append({"id": a["id"], "title": a["title"], "desc": a["desc"], "have": ap[0], "need": ap[1],
			"done": rewards.has("ach:" + str(a["id"])), "lines": _reward_lines(int(a["xp"]), 0, a["items"])})
	var charts := []
	for kind in Rewards.CHARTS:
		var cp := _chart_progress(kind)
		charts.append({"kind": kind, "name": Rewards.CHART_NAMES[kind], "have": cp[0], "need": cp[1], "done": rewards.has("chart:" + kind)})
	var hist := []
	for i in range(rewards.history.size() - 1, -1, -1):
		var e: Dictionary = rewards.history[i]
		hist.append({"title": e["t"], "type": Rewards.CATEGORY_NAMES.get(str(e["c"]), ""), "category": e["c"], "reason": e["r"],
			"lines": _reward_lines(int(e["xp"]), int(e["pts"]), e["items"]),
			"when": "Before this record" if str(e["at"]) == "earlier" else "Day %d · %s" % [int(e["day"]), str(e["at"])]})
	var next_lv := -1
	if use_progression:
		for lv in Rewards.LEVEL_REWARDS:
			if int(lv) > prog.level:
				next_lv = int(lv)
				break
	return {"achievements": achs, "done": _achievements_done(), "charts": charts, "history": hist, "totals": rewards.totals(),
		"next_level": next_lv, "next_items": _reward_lines(0, 0, Rewards.LEVEL_REWARDS.get(next_lv, {})) if next_lv > 0 else [],
		"earlier": rewards.earlier, "earned": rewards.claimed.size()}


## The Progression page's data: level, experience, points, the values the
## skills change (with and without them), each category's skills, and how much
## each everyday activity can still give today.
func _progression_model() -> Dictionary:
	var tile := float(World.TILE)
	var base_cd := Gear.SPEAR_COOLDOWN
	if player.holding("sword"):
		base_cd = Gear.cooldown("sword", player.sword_tier)
	elif player.holding("spear"):
		base_cd = Gear.cooldown("spear", player.spear_tier)   # (12D: per tier)
	var attrs := [
		{"id": "sword", "skill": "quick_hands", "name": "Strike interval", "base": "%.2f s" % base_cd, "now": "%.2f s" % player.attack_cooldown()},
		{"id": "cuirass", "skill": "thick_skin", "name": "Bite damage taken", "base": "%d%%" % int(round((1.0 - player.armour_reduction()) * 100.0)),
			"now": "%d%%" % int(round((1.0 - player.armour_reduction()) * (1.0 - player.mod("thick_skin")) * 100.0))},
		{"id": "axe", "skill": "woodcutter", "name": "Wood per axe chop", "base": "%d" % AXE_WOOD, "now": "%.0f" % (AXE_WOOD * (1.0 + player.mod("woodcutter")))},
		{"id": "pickaxe", "skill": "quarryman", "name": "Stone per pick strike", "base": "%d" % PICK_STONE, "now": "%.0f" % (PICK_STONE * (1.0 + player.mod("quarryman")))},
		{"id": "berries", "skill": "forager", "name": "Berries per bush", "base": "3", "now": "%d" % (3 + int(player.mod("forager")))},
		{"id": "torch", "skill": "torchmaker", "name": "Torch burns", "base": "180 s", "now": "%d s" % int(180.0 * (1.0 + player.mod("torchmaker")))},
		{"id": "b_wood_wall", "skill": "mender", "name": "Repair per patch-up", "base": "40%", "now": "%d%%" % int(round((0.4 + player.mod("mender")) * 100.0))},
		{"id": "stamina", "skill": "endurance", "name": "Stamina recovery", "base": "22.0 / s", "now": "%.1f / s" % (22.0 * (1.0 + player.mod("endurance")))},
		{"id": "warmth", "skill": "hardy", "name": "Cold's toll", "base": "100%", "now": "%d%%" % int(round((1.0 - player.mod("hardy")) * 100.0))},
		{"id": "winded", "skill": "pathfinder", "name": "Sprint stamina", "base": "%.0f / s" % Player.SPRINT_COST, "now": "%.0f / s" % (Player.SPRINT_COST * (1.0 - player.mod("pathfinder")))},
		{"id": "lantern", "skill": "keen_eye", "name": "Discover places at", "base": "%.1f m" % (DISCOVER_RADIUS / tile), "now": "%.1f m" % (DISCOVER_RADIUS * (1.0 + player.mod("keen_eye")) / tile)},
	]
	var skills := []
	for sk in Progression.SKILLS:
		var r: int = prog.rank(sk["id"])
		var top := r >= int(sk["max"])
		skills.append({"id": sk["id"], "name": sk["name"], "category": sk["category"], "icon": SKILL_ICONS.get(sk["id"], "xp"),
			"rank": r, "max": int(sk["max"]), "desc": sk["desc"], "value": sk["value"],
			"now": Progression.effect_text(sk, r) if r > 0 else "none",
			"next": "" if top else Progression.effect_text(sk, r + 1),
			"cost": 0 if top else int(sk["costs"][r]), "need_level": 0 if top else int(sk["levels"][r]),
			"why": prog.cannot_learn(sk["id"])})
	var cats := []
	for c in Progression.CATEGORIES:
		cats.append({"id": c, "name": Progression.CATEGORY_NAMES[c], "icon": CATEGORY_ICONS[c]})
	var today := []
	for src in Progression.SOURCES:
		today.append({"id": src, "name": Progression.SOURCE_NAMES[src], "room": prog.room_today(src, day),
			"cap": int(Progression.DAILY_CAP.get(src, -1)), "total": int(prog.totals.get(src, 0))})
	return {"level": prog.level, "xp": prog.xp, "need": Progression.xp_to_next(prog.level), "max_level": Progression.MAX_LEVEL,
		"points": prog.points(), "spent": prog.points_spent(), "attributes": attrs, "categories": cats, "skills": skills, "today": today}


func _use_fire(fire: Campfire) -> void:
	var whose := " left by %s" % fire.owner_name if fire.owner_name != "" else ""
	if fire.is_lit():
		var raw := player.count("raw_meat")
		if raw > 0:
			player.add_item("raw_meat", -raw)
			player.add_item("cooked_meat", raw)
			hud.toast("You cook %d meat over the flames." % raw)
			_xp("crafting", Progression.XP_CRAFT_SMALL)
			_obj_event("craft", "cook", 1)
		elif player.count("wood") > 0:
			player.add_item("wood", -1)
			fire.add_fuel(120.0)
			hud.toast("You feed the fire. It will burn for about %d more seconds." % int(fire.fuel))
		else:
			hud.toast("The fire crackles. Bring wood to keep it going.")
	elif player.count("wood") >= 2:
		player.add_item("wood", -2)
		fire.add_fuel(180.0)
		hud.toast("You relight the cold fire pit%s." % whose)
	else:
		hud.toast("A cold fire pit%s. 2 wood would bring it back to life." % whose)


func _use_trace(t: Trace) -> void:
	match t.kind:
		"note":
			var first := not t.was_read
			t.mark_read()
			_read_ids[t.trace_id()] = true
			var body := "\"%s\"" % t.message()
			if first:
				player.sanity = minf(player.sanity + 15.0, 100.0)
				body += "\n\nKnowing you're not alone steadies you. (+15 sanity)"
			hud.open_dialog("A note from %s" % t.author(), body, PackedStringArray(["Close"]), Callable())
		"grave":
			var body := "Here lies %s.\nSurvived %d day%s on this island." % [t.author(), t.days(), "" if t.days() == 1 else "s"]
			if t.message() != "":
				body += "\n\n\"%s\"" % t.message()
			if not t.was_read:
				t.mark_read()
				_read_ids[t.trace_id()] = true
				player.sanity = minf(player.sanity + 5.0, 100.0)
				body += "\n\nYou pay your respects. (+5 sanity)"
			hud.open_dialog("A grave", body, PackedStringArray(["Close"]), Callable())
		"bag":
			var items := t.items()
			for item in items:
				if str(item).begins_with("gear_"):
					_restore_gear(str(item).trim_prefix("gear_"), int(items[item]) - 1)
				elif TOOLS.has(item):
					player.set(TOOLS[item], true)
				elif ITEM_NAMES.has(item):
					player.add_item(item, clampi(int(items[item]), 0, 999))
			hud.toast("You recover your belongings: %s." % _items_text(items))
			_remove_trace(t)
			save_game()
		"stash":
			if t.is_own(api.player_id):
				hud.toast("Your own stash. Leave it for someone who needs it.")
				return
			var body := "%s left supplies here:\n%s" % [t.author(), _items_text(t.items())]
			hud.open_dialog("A stash", body, PackedStringArray(["Take it", "Leave it"]), _on_stash_choice.bind(t))


func _on_stash_choice(choice: int, _text: String, t: Trace) -> void:
	if choice != 0 or not is_instance_valid(t):
		return
	api.take_stash(t.trace_id(), _on_stash_taken.bind(t))


func _on_stash_taken(ok: bool, data: Variant, t: Trace) -> void:
	if not is_instance_valid(t):
		return
	if ok:
		var items: Variant = data.get("items", {})
		if typeof(items) == TYPE_DICTIONARY:
			for item in items:
				if ITEM_NAMES.has(item):
					player.add_item(item, clampi(int(items[item]), 0, 50))
			hud.toast("You take the stash: %s. Thank you, %s." % [_items_text(items), t.author()])
		_remove_trace(t)
	elif str(data.get("error", "")) == "already_taken" or int(data.get("status", 0)) == 404:
		hud.toast("Someone got here first. The stash is empty.")
		_remove_trace(t)
	else:
		hud.toast("The stash won't open right now (%s)." % str(data.get("error", "error")))


func _remove_trace(t: Trace) -> void:
	traces.erase(t)
	t.queue_free()


func _attack() -> void:
	if attack_cooldown > 0.0 or blocking:
		return
	_fought_ms = Time.get_ticks_msec()
	attack_cooldown = player.attack_cooldown()
	# Tired arms swing slower.
	if player.stamina < Player.SWING_COST:
		attack_cooldown *= 2.0
	player.spend_stamina(Player.SWING_COST)
	player.swing()
	audio.play("swing", player.position, -6.0)
	var damage := player.attack_damage()
	var reach := player.attack_reach()
	if shared_combat != null and shared_combat.active():
		# MP5: the room decides the blow (your weapon from your saved game, its reach,
		# the enemy's health); the hits show when it answers.
		var weapon := 2 if player.holding("spear") else (3 if player.holding("sword") else (1 if player.holding("axe") else 0))
		shared_combat.request_attack(weapon, shared_combat.in_reach(player.pos, reach))
		return
	for wolf in wolves.duplicate():
		if wolf.pos.distance_to(player.pos) <= reach:
			wolf.hurt(damage, player.pos)
			audio.play("hit", wolf.position)
			# Phase 8F: the blow lands: its number, and a marker on the enemy (bigger if it falls).
			hud.feedback_hit(wolf.position + Vector3(0, 0.8, 0), wolf.hp <= 0)
			hud.feedback_float("-%d" % damage, wolf.position + Vector3(0, 1.4, 0), Color(1.0, 0.88, 0.55), "", 20)
			if wolf.hp <= 0:
				_kill_wolf(wolf, false)


func _eat() -> void:
	for item in ["stew", "smoked_meat", "cooked_meat", "bread", "berries", "raw_meat"]:
		if player.count(item) > 0:
			_eat_item(item)
			return
	hud.toast("You have nothing to eat. Look for berry bushes.")


func _eat_item(item: String) -> void:
	if player.count(item) <= 0:
		return
	audio.play("eat")
	player.add_item(item, -1)
	match item:
		"stew":   # Phase 12D
			player.hunger = minf(player.hunger + 55.0, 100.0)
			player.warmth = minf(player.warmth + 15.0, 100.0)
			player.sanity = minf(player.sanity + 5.0, 100.0)
			hud.toast("You eat a bowl of hearty stew. Warm to the bones.")
		"smoked_meat":
			player.hunger = minf(player.hunger + 45.0, 100.0)
			player.sanity = minf(player.sanity + 5.0, 100.0)
			hud.toast("You eat smoked meat. Rich and satisfying.")
		"cooked_meat":
			player.hunger = minf(player.hunger + 35.0, 100.0)
			player.sanity = minf(player.sanity + 3.0, 100.0)
			hud.toast("You eat cooked meat. Warm and filling.")
		"bread":
			player.hunger = minf(player.hunger + 30.0, 100.0)
			player.sanity = minf(player.sanity + 2.0, 100.0)
			hud.toast("You eat a loaf of fresh bread.")
		"berries":
			player.hunger = minf(player.hunger + 8.0, 100.0)
			hud.toast("You eat a handful of berries.")
		"raw_meat":
			player.hunger = minf(player.hunger + 12.0, 100.0)
			player.sanity = maxf(player.sanity - 8.0, 0.0)
			_hurt(3.0, "bad meat")
			hud.toast("You choke down raw meat. Your stomach turns.")


func _craft(what: String) -> void:
	var cost: Dictionary = RECIPES[what]
	if not player.can_afford(cost):
		hud.toast("A %s needs %s." % [what, _items_text(cost)])
		return
	match what:
		"campfire":
			if _nearest(campfires, player.pos, 40.0) != null:
				hud.toast("There's already a fire here.")
				return
			if not world.room_at(player.pos).is_empty():
				hud.toast("Not indoors: build your campfire outside.")   # Phase 14B
				return
			var pos := player.pos + player.facing * 14.0
			if not world.is_walkable(pos):
				pos = player.pos
			player.pay(cost)
			_add_campfire(pos, 360.0, "")
			audio.play("craft", world.to_3d(pos))
			hud.toast("You build a campfire. If you fall, you'll wake here.")
			_craft_xp("campfire")
			home = pos
			save_game()
			if api.can_post():
				api.post_trace(seed_value, "camp", pos, "", {}, Callable())
		"torch":
			if player.torch_time > 0.0:
				hud.toast("You're already carrying a lit torch.")
				return
			player.pay(cost)
			player.torch_time = 180.0 * (1.0 + player.mod("torchmaker"))   # Phase 12A: Torchmaker
			audio.play("craft")
			hud.toast("You light a torch. It will last a while.")
			_craft_xp("torch")
		"spear":
			_make_gear("spear", 1)  # a flint spear


func _write_note() -> void:
	if not api.can_post():
		hud.toast("Notes need a connection to the island server.")
		return
	hud.open_dialog("Leave a note",
		"Write something for whoever finds this spot. Everyone on today's island can read it.",
		PackedStringArray(["Leave note", "Cancel"]), _on_note_written,
		"A warning, a tip, a last word…", 140)


func _on_note_written(choice: int, text: String) -> void:
	if choice != 0 or text == "":
		return
	var pos := player.pos
	api.post_trace(seed_value, "note", pos, text, {}, _on_note_posted.bind(text, pos))


func _on_note_posted(ok: bool, data: Variant, text: String, pos: Vector2) -> void:
	if not ok:
		hud.toast("The note blew away (%s)." % str(data.get("error", "error")))
		return
	_spawn_trace({
		"id": str(data.get("id", "")), "kind": "note", "x": pos.x, "y": pos.y, "text": text,
		"player_name": api.player_name, "player_id": api.player_id,
	})
	var t: Trace = traces.back()
	t.mark_read()
	hud.toast("You leave the note. Someone may find it.")


func _leave_stash() -> void:
	if not api.can_post():
		hud.toast("Stashes need a connection to the island server.")
		return
	var items := {}
	for item in ["wood", "stone", "berries", "cooked_meat"]:
		var half := floori(player.count(item) / 2.0)
		if half > 0:
			items[item] = half
	if items.is_empty():
		hud.toast("You have nothing to spare.")
		return
	hud.open_dialog("Leave a stash?",
		"You'll leave half your supplies here: %s.\nThe first survivor who finds it can take it." % _items_text(items),
		PackedStringArray(["Leave it", "Cancel"]), _on_stash_confirm.bind(items))


func _on_stash_confirm(choice: int, _text: String, items: Dictionary) -> void:
	if choice != 0 or not player.can_afford(items):
		return
	player.pay(items)
	var pos := player.pos
	api.post_trace(seed_value, "stash", pos, "", items, _on_stash_posted.bind(items, pos))


func _on_stash_posted(ok: bool, data: Variant, items: Dictionary, pos: Vector2) -> void:
	if not ok:
		for item in items:
			player.add_item(item, int(items[item]))
		hud.toast("Couldn't leave the stash (%s). Your supplies are back in your pack." % str(data.get("error", "error")))
		return
	_spawn_trace({
		"id": str(data.get("id", "")), "kind": "stash", "x": pos.x, "y": pos.y, "items": items,
		"player_name": api.player_name, "player_id": api.player_id,
	})
	hud.toast("You leave a stash for a stranger: %s." % _items_text(items))


func _items_text(items: Dictionary) -> String:
	var parts := PackedStringArray()
	for item in items:
		if str(item).begins_with("gear_"):
			parts.append("a " + Gear.tier_name(str(item).trim_prefix("gear_"), int(items[item]) - 1).to_lower())
			continue
		parts.append("%d %s" % [int(items[item]), ITEM_NAMES.get(item, TOOL_NAMES.get(item, str(item)))])
	return ", ".join(parts)


# ---------- HUD ----------

func _update_hint() -> void:
	var pos := player.pos
	var hint := ""
	var trace := _nearest(traces, pos, 22.0)
	var fire := _nearest(campfires, pos, 26.0)
	var cell := world.find_prop_near(pos, INTERACT_RADIUS)
	var building := _nearest(buildings.values(), pos, 24.0)
	var place := _nearest(poi_nodes.values(), pos, 48.0)
	if build_mode:
		if not use_build_system:
			hud.show_building_card({}, Callable())   # (Phase 14A: the preview shows the card of a building you aim at)
		hud.feedback_prompt("", Vector3.INF)
		return  # the build bar uses the hint line
	var card_of: Structure = null   # Phase 8D: the building whose card shows
	var hint_at := Vector3.INF   # Phase 8F: where the hinted thing is (its prompt goes above it)
	var hint_hold := false
	var boat := _boat_near(pos)
	var horse_near := _nearest(tame_horses, pos, 30.0)
	if horse_near == null:
		horse_near = _nearest(_wild_horses.values(), pos, 30.0)
	var ladder := _ladder_hint()   # Phase 14B
	if ladder == "":
		ladder = _wall_hint()   # (wall-walk)
	if riding_horse != null:
		hint = "On horseback · E: dismount"
	elif ladder != "":
		hint = ladder
	elif sailing != null:
		hint = ("At the helm of the %s · W/S sail, A/D steer · E: go ashore" if Player.use_helm else "Sailing the %s · E: go ashore") % sailing.display_name().to_lower()
	elif use_dialogue and _talk_candidate() != null:
		var tc = _talk_candidate()   # Phase 16C
		hint = "E: talk to %s" % (tc.settler_name if tc is Settler else tc.soldier_name)
		hint_at = tc.position + Vector3(0, 2.0, 0)
	elif horse_near != null:
		var hn: Horse = horse_near
		hint = "E: your horse (ride, saddlebags)" if not hn.wild else "E: offer %d berries to the wild horse (trust %d / %d)" % [Horse.BERRIES_PER_FEED, hn.trust, Horse.FEEDS_TO_TAME]
		hint_at = hn.position + Vector3(0, 1.6, 0)
	elif _nearest(buildings.values().filter(func(b): return b.kind == "dock"), pos, 24.0) != null:
		hint = "E: use the dock (boats)"
		card_of = _nearest(buildings.values().filter(func(b): return b.kind == "dock"), pos, 24.0)
		hint_at = card_of.position + Vector3(0, 1.0, 0)
	elif boat != null:
		hint = "E: board the %s" % (boat as Boat).display_name().to_lower()
		hint_at = (boat as Node3D).position + Vector3(0, 1.4, 0)
	elif trace != null:
		var t: Trace = trace
		hint_at = t.position + Vector3(0, 0.9, 0)
		hint = {"note": "E: read the note", "grave": "E: read the grave", "stash": "E: open the stash",
			"bag": "E: pick up your belongings"}.get(t.kind, "")
	elif fire != null:
		var f: Campfire = fire
		hint_at = f.position + Vector3(0, 1.0, 0)
		if not f.is_lit():
			hint = "E: relight fire (2 wood)"
		elif player.count("raw_meat") > 0:
			hint = "E: cook meat"
		elif player.count("wood") > 0:
			hint = "E: add wood to the fire"
	elif place != null:
		var pl: Poi = place
		hint_at = pl.position + Vector3(0, 2.0, 0)
		if pl.kind == "shrine":
			hint = "E: rest at %s" % pl.display_name()
		elif poi_looted.has(pl.poi_id()):
			hint = "E: look around %s" % pl.display_name()
		else:
			hint = "E: search %s" % pl.display_name()
	elif building != null:
		hint = _building_hint(building)
		card_of = building
	elif cell != World.NO_CELL:
		hint = {"tree": "E: chop tree", "rock": "E: break rock", "bush": "E: pick berries",
			"iron_rock": "E: mine iron ore" if player.holding("pickaxe") else ("Iron ore: take your pickaxe in hand (4)" if player.has_pickaxe else "Iron ore: you need a pickaxe"),
			"gold_rock": "E: mine gold" if player.holding("pickaxe") else ("Gold: take your pickaxe in hand (4)" if player.has_pickaxe else "Gold: you need a pickaxe")}.get(world.prop_type(cell), "")
		if world.prop_type(cell) == "bush" and world.season == "winter":
			hint = "A bare bush. Nothing grows in winter."
		hint_at = world.to_3d(world.cell_center(cell)) + Vector3(0, 1.8 if world.prop_type(cell) == "tree" else 1.0, 0)
		hint_hold = true   # E held keeps chopping, mining and picking
	elif is_night() and not _near_lit_fire(pos) and player.torch_time <= 0.0:
		hint = "It's dark and cold. Build a campfire (C) or light a torch (I)."
	if use_build_system and _markers:
		_markers.show_selection(card_of.position if card_of != null and not hud.is_modal() else Vector3.INF, _footprint_size(card_of) if card_of != null else Vector2.ONE)   # Phase 14A
	elif use_build_system and card_of != null:
		_ensure_markers()
		_markers.show_selection(card_of.position, _footprint_size(card_of))
	if not hud.management_classic:
		if card_of != null and not hud.is_modal():
			hud.show_building_card(_building_card_model(card_of, hint), _on_building_card.bind(card_of))
			hint = ""
		else:
			hud.show_building_card({}, Callable())
	# Phase 8F: the prompt above the thing (its key and action), not the line of text.
	if not hud.is_modal() and hud.feedback_prompt(hint, hint_at, hint_hold):
		hint = ""
	elif hud.feedback_on():
		hud.feedback_prompt("", Vector3.INF)
	hud.set_hint(hint)


func _refresh_hud() -> void:
	var inv := "Wood %d   Stone %d   Berries %d   Raw meat %d   Cooked %d" % [
		player.count("wood"), player.count("stone"), player.count("berries"),
		player.count("raw_meat"), player.count("cooked_meat"),
	]
	var extras := PackedStringArray()
	for item in ["stew", "smoked_meat", "bread", "wheat", "ore", "iron", "steel", "hide", "salve", "gold"]:
		if player.count(item) > 0:
			extras.append("%s %d" % [ITEM_NAMES[item].capitalize(), player.count(item)])
	if not extras.is_empty():
		inv += "\n" + "   ".join(extras)
	var gear := PackedStringArray()
	for kind in ["spear", "sword", "armour"]:
		if _gear_tier(kind) >= 0:
			gear.append(Gear.tier_name(kind, _gear_tier(kind)))
	for tool in ["axe", "pickaxe", "lantern"]:
		if player.get(TOOLS[tool]):
			gear.append(TOOL_NAMES[tool].capitalize())
	if player.torch_time > 0.0:
		gear.append("Torch %ds" % int(player.torch_time))
	if not gear.is_empty():
		inv += "\n" + "  ·  ".join(gear)
	if not soldiers.is_empty() or _count("barracks") > 0:
		inv += "\nArmy %d / %d  ·  %s  ·  %s (Z)" % [soldiers.size(), _army_capacity(),
			"following" if army_mode == "follow" else "guarding", formation]
		var workers := soldiers.filter(func(so): return so.mode == "work").size()
		if workers > 0:
			inv += "  ·  %d at work" % workers
	if not settlers.is_empty() or _count("house") > 0:
		inv += "\nVillage: %d settler%s  ·  %d gold in taxes this morning" % [settlers.size(), "" if settlers.size() == 1 else "s", taxes_last]
	hud.update_hotbar(_hotbar_slots(), HOTBAR.find(player.equipped if player.owns(player.equipped) else "hands"))
	hud.set_hotbar_visible(started)
	hud.update_stats([player.health, player.stamina, player.hunger, player.warmth, player.sanity], day, time_label(), inv,
		[100.0, Player.MAX_STAMINA], _hud_detail(gear, inv))


## Phase 8A (GRAPHICS_PHASE_8A_HUD_STATUS_INTERFACE.md): what the medieval
## status panel shows besides the bars, from the game's own state: the pack's
## counts, the gear, army and village lines, and the conditions that hold now
## (each one a rule the game already has; nothing new is decided here).
func _hud_detail(gear: PackedStringArray, inv: String) -> Dictionary:
	if hud.classic:
		return {}
	var lines := inv.split("\n")
	var info := PackedStringArray()
	var kit := Array(gear).filter(func(g): return not str(g).begins_with("Torch "))   # the torch has its own icon
	if not kit.is_empty():
		info.append("  ·  ".join(PackedStringArray(kit)))
	for line in lines:
		if line.begins_with("Army") or line.begins_with("Village"):
			info.append(line)
	var conds := []
	if player.health < 100.0 and player.hunger > 50.0 and player.warmth > 30.0 and player.sanity > 20.0:
		conds.append("recovering")   # _tick_needs: health returns when fed, warm and sane enough
	if _near_lit_fire(player.pos):
		conds.append("fire")
	if player.torch_time > 0.0:
		conds.append("torch")
	if player.lantern_lit():
		conds.append("lantern")
	if player.armour_tier >= 0 and player.armour_on:
		conds.append("armour")
	if riding_horse != null:
		conds.append("riding")
	if player.on_boat:
		conds.append("afloat")
	if player.is_winded():
		conds.append("winded")
	if player.hunger <= 0.0:
		conds.append("starving")
	elif player.hunger < 20.0:
		conds.append("hungry")   # player.recover_stamina(): half speed below 20
	if player.warmth <= 0.0:
		conds.append("freezing")
	if player.sanity <= 0.0:
		conds.append("madness")
	return {"items": player.inventory, "info": "\n".join(info), "conditions": conds,
		"torch_time": player.torch_time, "winded": player.is_winded()}


# ---------- Campfires, tools, stations ----------

func _add_campfire(pos: Vector2, fuel: float, owner: String) -> Campfire:
	var fire: Campfire = Campfire.new()
	fire.world = world
	fire.pos = pos
	fire.fuel = fuel
	fire.owner_name = owner
	entities.add_child(fire)
	campfires.append(fire)
	var crackle := audio.make_fire_player()
	crackle.position = Vector3(0, 0.5, 0)
	fire.add_child(crackle)
	fire.sound = crackle
	return fire


func _tools_owned() -> Array:
	var owned := []
	for tool in TOOLS:
		if player.get(TOOLS[tool]):
			owned.append(tool)
	return owned


func _use_salve() -> void:
	if player.count("salve") <= 0:
		hud.toast("You have no healing salve. Make some at a workbench (6 berries).")
		return
	if player.health >= 100.0:
		hud.toast("You're not hurt.")
		return
	player.add_item("salve", -1)
	player.health = minf(player.health + 30.0, 100.0)
	audio.play("eat", Vector3.INF, -4.0)
	hud.toast("You apply the salve. +30 health")


## A crafting station: materials and tools on the left, weapons and armour
## (gear.gd) on the right, each with its cost and what it does.
func _open_station(kind: String) -> void:
	_station_open = kind
	var basics := []
	for r in Structure.RECIPES[kind]:
		var cost: Dictionary = r["cost"]
		var lock := _locked_reason(Unlocks.for_recipe(str(r["id"])))   # Phase 12D
		if lock == "hidden":
			continue
		if lock != "":
			basics.append({"name": str(r["name"]), "detail": "Locked: " + lock, "button": "Locked", "action": "", "enabled": false, "dim": true})
			continue
		var owned: bool = TOOLS.has(r["id"]) and player.get(TOOLS[r["id"]])
		basics.append({"name": str(r["name"]), "detail": "free" if cost.is_empty() else _items_text(cost),
			"button": "Owned" if owned else "Make", "action": "station:%s:%s" % [kind, r["id"]],
			"enabled": not owned and (cost.is_empty() or player.can_afford(cost)), "dim": owned})
	# Phase 12D: each kind lists the next few tiers above what you have (at
	# most GEAR_ROWS; the one you have, "Owned", once there's nothing above
	# it), so the longer lists still fit. Shields go in whichever column is shorter.
	var sections := {"weapons": [], "armour": [], "shield": []}
	var shown := {}
	for r in Gear.recipes_for(kind):
		var rk := str(r["kind"])
		if rk == "shield" and not Player.use_shields:
			continue
		var glock := _locked_reason(Unlocks.for_gear(rk, int(r["tier"])))   # Phase 12D
		if glock == "hidden":
			continue
		var sect := "weapons" if rk in ["spear", "sword"] else rk
		var have: bool = _gear_tier(rk) >= int(r["tier"])
		if use_unlockables:   # (with ?unlockables=0, every tier as before)
			if have and int(r["tier"]) != _station_top_tier(kind, rk):
				continue   # below one you have (or a better one here)
			if int(shown.get(rk, 0)) >= GEAR_ROWS:
				continue
		shown[rk] = int(shown.get(rk, 0)) + 1
		if glock != "":
			sections[sect].append({"name": str(r["name"]), "detail": "Locked: " + glock, "button": "Locked", "action": "", "enabled": false, "dim": true})
			continue
		sections[sect].append({"name": str(r["name"]), "detail": "%s · %s" % [r["about"], _items_text(r["cost"])],
			"button": "Owned" if have else "Make", "action": "make:" + str(r["id"]),
			"enabled": not have and player.can_afford(r["cost"]), "dim": have})
	var right := []
	if not sections["weapons"].is_empty():
		right.append({"title": "Weapons", "rows": sections["weapons"]})
	if not sections["armour"].is_empty():
		right.append({"title": "Armour", "rows": sections["armour"]})
	var about := {"workbench": "Tools, hide armour and a round shield.", "forge": "Smelt iron and steel, then forge weapons, armour and shields. Gold comes from the islets.",
		"smokehouse": "Smoked meat is the best food."}
	if not Player.use_shields:
		about["workbench"] = "Tools and hide armour."
		about["forge"] = "Smelt iron and steel, then forge weapons and armour. Gold comes from the islets."
	var left := [{"title": "Make", "rows": basics}]
	if not sections["shield"].is_empty():
		var shields := {"title": "Shields", "rows": sections["shield"]}
		var right_rows := 0
		for s in right:
			right_rows += (s["rows"] as Array).size() + 1
		if basics.size() + 1 <= right_rows:
			left.append(shields)
		else:
			right.append(shields)
	var columns := [left]
	if not right.is_empty():
		columns.append(right)
	hud.show_panel(Structure.info(kind)["name"], str(about.get(kind, "")) + "   Esc to close", columns, _on_station_action)


func _on_station_action(action: String) -> void:
	var parts := action.split(":")
	if parts[0] == "make":
		if _make_gear(parts[2], int(parts[3])):
			_station_worked()
		_open_station(_station_open)
		return
	if parts[0] == "station":
		for r in Structure.RECIPES[parts[1]]:
			if r["id"] == parts[2] and _make(r):
				_craft_xp(str(r["id"]))
				_save_timer = SAVE_INTERVAL - 1.0
				_station_worked()
		_open_station(parts[1])


## Phase 14E: the station you're using (the building you opened it at).
var _station_b: Structure = null


## Phase 14E: something was made at a station: its building shows the work
## (and you hear it). Nothing else: what was made, and its cost, as before.
func _station_worked() -> void:
	if not Structure.use_production or _station_b == null or not is_instance_valid(_station_b) or _station_b.kind != _station_open:
		return
	_station_b.work_pulse()
	match _station_b.kind:
		"forge":
			audio.play("hit", _station_b.global_position, -6.0, 0.15)
		"workbench":
			audio.play("chop", _station_b.global_position, -8.0, 0.15)


## Phase 14E: the treasuries show the gold they hold: looked at once a second.
var _hoard_timer := 0.0


func _sync_hoards(delta: float) -> void:
	_hoard_timer -= delta
	if _hoard_timer > 0.0:
		return
	_hoard_timer = 1.0
	for b in buildings.values():
		if b.kind == "vault":
			b.set_hoard(_vault_gold(b))


## Phase 12D: how many tiers of each kind of gear a station lists at once.
const GEAR_ROWS := 3


## The best tier of a kind you have that this station makes (-1 if none), to
## list as "Owned" when nothing above it is left to make.
func _station_top_tier(station: String, kind: String) -> int:
	var l := Gear.list_for(kind)
	var have := _gear_tier(kind)
	for t in range(l.size() - 1, have, -1):
		if str(l[t]["station"]) == station:
			return -2   # something better to make here: list that instead
	return have if have >= 0 and str(l[have]["station"]) == station else -2


## Makes one recipe from a crafting station. Returns true if something was made.
func _make(r: Dictionary) -> bool:
	var id: String = r["id"]
	var cost: Dictionary = r["cost"]
	var lock := _locked_reason(Unlocks.for_recipe(id))   # Phase 12D: locked content can't be made
	if lock != "":
		hud.toast("%s is locked%s" % [r["name"], (": " + lock) if lock != "hidden" else "."])
		return false
	if id == "pitch_torch":   # Phase 12D: lit at once, like a torch made by hand
		if player.torch_time > 0.0:
			hud.toast("You're already carrying a lit torch.")
			return false
		if not player.can_afford(cost):
			hud.toast("%s needs %s." % [r["name"], _items_text(cost)])
			return false
		player.pay(cost)
		player.torch_time = 360.0 * (1.0 + player.mod("torchmaker"))
		audio.play("craft")
		hud.toast("You light a pitch torch. It will burn a long while.")
		return true
	if id.begins_with("gear:"):
		var parts := id.split(":")
		return _make_gear(parts[1], int(parts[2]))
	if TOOLS.has(id) and player.get(TOOLS[id]):
		hud.toast("You already have a %s." % TOOL_NAMES[id])
		return false
	if id == "smoke":
		var raw := player.count("raw_meat")
		if raw == 0:
			hud.toast("You have no raw meat to smoke. Hunt wolves for meat.")
			return false
		player.add_item("raw_meat", -raw)
		player.add_item("smoked_meat", raw)
		audio.play("craft")
		hud.toast("You smoke %d meat." % raw)
		return true
	if not player.can_afford(cost):
		hud.toast("%s needs %s." % [r["name"], _items_text(cost)])
		return false
	player.pay(cost)
	if TOOLS.has(id):
		player.set(TOOLS[id], true)
		if id == "iron_spear":
			player.has_spear = true
		# A new weapon or tool goes straight into your hand.
		var slot: String = {"iron_spear": "spear", "spear": "spear", "axe": "axe", "pickaxe": "pickaxe"}.get(id, "")
		if slot != "":
			player.equip(slot)
		elif id == "armour":
			player.armour_on = true
		elif id == "lantern":
			player.lantern_on = true
	else:
		player.add_item(id, 1)
	audio.play("craft")
	hud.toast("You make: %s." % str(r["name"]).to_lower())
	return true


## Takes back gear (from a save or a bag), keeping whichever is better.
func _restore_gear(kind: String, tier: int) -> void:
	var top := Gear.list_for(kind).size() - 1
	tier = clampi(tier, -1, top)
	match kind:
		"spear":
			player.spear_tier = maxi(player.spear_tier, tier)
		"sword":
			player.sword_tier = maxi(player.sword_tier, tier)
		"armour":
			player.armour_tier = maxi(player.armour_tier, tier)
		"shield":
			player.shield_tier = maxi(player.shield_tier, tier)


func _gear_tier(kind: String) -> int:
	match kind:
		"spear":
			return player.spear_tier
		"sword":
			return player.sword_tier
		"shield":
			return player.shield_tier
	return player.armour_tier


## Makes a spear, sword or armour of a tier (gear.gd). It replaces what you
## had, so only a better one can be made. Returns true if it was made.
func _make_gear(kind: String, tier: int) -> bool:
	var g := Gear.info(kind, tier)
	if g.is_empty() or (kind == "shield" and not Player.use_shields):
		return false
	var lock := _locked_reason(Unlocks.for_gear(kind, tier))   # Phase 12D: locked content can't be made
	if lock != "":
		hud.toast("%s is locked%s" % [g["name"], (": " + lock) if lock != "hidden" else "."])
		return false
	if _gear_tier(kind) >= tier:
		hud.toast("You already have %s." % ("a better one" if _gear_tier(kind) > tier else "one"))
		return false
	var cost: Dictionary = g["cost"]
	if not player.can_afford(cost):
		hud.toast("%s needs %s." % [g["name"], _items_text(cost)])
		return false
	player.pay(cost)
	match kind:
		"spear":
			player.spear_tier = tier
			player.equip("spear")
		"sword":
			player.sword_tier = tier
			player.equip("sword")
		"shield":
			player.shield_tier = tier
		_:
			player.armour_tier = tier
			player.armour_on = true
	audio.play("craft")
	if kind == "armour":
		hud.toast("You put on your new %s (%s)." % [str(g["name"]).to_lower(), Gear.stat_text(kind, tier)])
	elif kind == "shield":
		hud.toast("You make a %s (%s). It rides on your arm with a spear or a sword: hold the right mouse button to block." % [str(g["name"]).to_lower(), Gear.stat_text(kind, tier)])
	else:
		hud.toast("You make a %s (%s) and take it in hand." % [str(g["name"]).to_lower(), Gear.stat_text(kind, tier)])
	_xp("crafting", Progression.XP_GEAR_BASE + Progression.XP_GEAR_PER_TIER * tier, "gear:%s:%d" % [kind, tier])
	_obj_refresh()
	_rewards_check()   # Phase 12E: Armed to the Teeth
	_save_timer = SAVE_INTERVAL - 1.0
	return true


## Phase 6E: the weather's and effects' particle counts for the atmosphere
## setting (full, or light: half).
func _apply_atmosphere_quality() -> void:
	var q := 0.5 if atmosphere_light else 1.0
	if weather_ctl:
		weather_ctl.set_quality(q)
	if effects:
		effects.set_quality(_effects_url_quality * q)


func set_atmosphere_light(on: bool) -> void:
	atmosphere_light = on
	_apply_atmosphere_quality()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("view", "atmosphere", "light" if on else "full")
	cfg.save(SETTINGS_PATH)


func _open_settings() -> void:
	var options := PackedStringArray(["Sound: " + ("on" if audio.sound_on else "off"), "Music: " + ("on" if audio.music_on else "off")])
	var text := "Sound effects are %s. Music is %s." % ["on" if audio.sound_on else "off", "on" if audio.music_on else "off"]
	if ambience:
		# Phase 6C: the island's ambient sound (wind, sea, rain, village).
		options.append("Ambience: " + ("on" if ambience.enabled else "off"))
		text += " Ambience is %s." % ("on" if ambience.enabled else "off")
	if weather_ctl or effects:
		# Phase 6E: lighter rain, snow, leaves and embers for slower devices.
		options.append("Weather effects: " + ("light" if atmosphere_light else "full"))
		text += " Weather effects are %s." % ("light (fewer particles, for slower devices)" if atmosphere_light else "full")
	options.append("Close")
	hud.open_dialog("Settings", text, options, _on_settings_choice)


func _on_settings_choice(choice: int, _text: String) -> void:
	if choice == 0:
		audio.set_sound(not audio.sound_on)
		_open_settings()
	elif choice == 1:
		audio.set_music(not audio.music_on)
		_open_settings()
	elif choice == 2 and ambience:
		ambience.set_enabled(not ambience.enabled)
		_open_settings()
	elif choice == (3 if ambience else 2) and (weather_ctl or effects):
		set_atmosphere_light(not atmosphere_light)
		_open_settings()


# ---------- Places to discover ----------

## Builds places as you get near, notices when you find one, and lights the lighthouses.
func _update_pois(delta: float, force: bool = false) -> void:
	_poi_timer -= delta
	var n := night_amount()
	for node in poi_nodes.values():
		node.set_night(n)
	if _poi_timer > 0.0 and not force:
		return
	_poi_timer = 0.5
	for data in world.pois:
		var id: String = data["id"]
		var at: Vector2 = world.cell_center(data["cell"])
		var dist := at.distance_to(player.pos)
		if not poi_nodes.has(id) and dist < 1800.0:
			var place: Poi = Poi.new()
			place.setup(world, data)
			place.discovered = poi_found.has(id)
			place.looted = poi_looted.has(id)
			entities.add_child(place)
			poi_nodes[id] = place
		elif poi_nodes.has(id) and dist > 2600.0:
			poi_nodes[id].queue_free()
			poi_nodes.erase(id)
		if _quest_reach.has(id) and started and alive and dist < DISCOVER_RADIUS * (1.0 + player.mod("keen_eye")):
			_quest_event("reach", id)   # Phase 12C: a quest's place reached
		if started and alive and not poi_found.has(id) and dist < DISCOVER_RADIUS * (1.0 + player.mod("keen_eye")):
			poi_found[id] = true
			if poi_nodes.has(id):
				poi_nodes[id].discovered = true
			audio.play("discover")
			hud.toast("Discovered: %s" % data["name"])
			if shared_props != null:
				shared_props.report_find(id)   # MP4: news for the party
			_xp("exploration", Progression.XP_PLACE_FOUND, "place:" + id)
			_obj_refresh()
			_rewards_check()   # Phase 12E: every place of a kind found
			_save_timer = SAVE_INTERVAL - 1.0


func _use_poi(place: Poi) -> void:
	var id := place.poi_id()
	_quest_event("search", id)   # Phase 12C: searched (E), as a quest may ask
	if place.kind == "hoard" and not poi_looted.has(id):
		var guard_id := "islet-" + id.trim_prefix("hoard-")
		if _camp_guards.has(guard_id) and not _camp_guards[guard_id].is_empty():
			hud.toast("Raiders guard this hoard. Defeat their camp first (%d left)." % _camp_guards[guard_id].size())
			return
	if place.kind == "shrine":
		if int(shrine_days.get(id, -1)) == day:
			hud.toast("The shrine is quiet. Come back tomorrow.")   # (12C: its guidance is offered with the day's blessing)
			return
		shrine_days[id] = day
		player.sanity = 100.0
		player.health = minf(player.health + 15.0, 100.0)
		audio.play("shrine")
		if _can_offer("pilgrimage"):
			hud.open_dialog(place.display_name(), place.lore() + "\n\nYour mind clears. (Sanity restored, +15 health. Once a day.)",
				PackedStringArray(["Close", "Ask for guidance"]), func(c, _t): if c == 1: _offer_quest("pilgrimage", id))
		else:
			hud.open_dialog(place.display_name(), place.lore() + "\n\nYour mind clears. (Sanity restored, +15 health. Once a day.)",
				PackedStringArray(["Close"]), Callable())
		_save_timer = SAVE_INTERVAL - 1.0
		return
	if poi_looted.has(id):
		hud.open_dialog(place.display_name(), place.lore() + "\n\nThere's nothing left to take.",
			PackedStringArray(["Close"]), Callable())
		return
	var loot := place.loot()
	hud.open_dialog(place.display_name(), place.lore() + "\n\nYou find: %s." % _items_text(loot),
		PackedStringArray(["Take it"]), _on_poi_loot.bind(place))


func _on_poi_loot(_choice: int, _text: String, place: Poi) -> void:
	if not is_instance_valid(place) or poi_looted.has(place.poi_id()):
		return
	if shared_props != null and shared_props.active():
		shared_props.request_search(place.poi_id())   # MP4: the room decides who takes it
		return
	_take_loot(place, place.loot())


func _take_loot(place: Poi, loot: Dictionary) -> void:
	for item in loot:
		player.add_item(item, int(loot[item]))
	poi_looted[place.poi_id()] = true
	place.looted = true
	_unlock_check()   # Phase 12D: exploration can unlock content
	place.refresh()
	audio.play("craft")
	if use_rewards and rewards.record("loot:" + place.poi_id(), "exploration", str(place.data.get("name", "A place")), "Finds taken", 0, loot, day, time_label()):
		_show_reward_cards([rewards.history[-1]])   # Phase 12E
	else:
		hud.toast("You take: %s." % _items_text(loot))
	_save_timer = SAVE_INTERVAL - 1.0


## Everything the minimap and island map show.
func _map_markers() -> Dictionary:
	var items := []
	for b in buildings.values():
		var kind: String = "wall" if b.kind in Structure.LINES_UP else "building"
		items.append([kind, b.pos])
	for fire in campfires:
		items.append(["fire" if fire.is_lit() else "building", fire.pos])
	for t in traces:
		items.append([t.kind, t.pos])
	for data in world.pois:
		if poi_found.has(data["id"]) or (shared_props != null and shared_props.found.has(data["id"])):   # (MP4: or the party's)
			items.append(["poi_looted" if poi_looted.has(data["id"]) else "poi", world.cell_center(data["cell"]), data["name"]])
	if home != Vector2.INF:
		items.append(["home", home])
	for b in boats:
		items.append(["boat", b.pos])
	for h in tame_horses:
		if h != riding_horse:
			items.append(["horse", h.pos])
	# Raider camps on the islets you've found.
	for c in camps:
		if camps_found.has(c["id"]) and _camp_holds(c["id"]):
			items.append(["raiders", c["pos"]])
	var posts := {}
	for so in soldiers:
		if so.mode != "follow":
			posts[Vector2i(so.guard_point / 8.0)] = so.guard_point
	for p in posts.values():
		items.append(["soldiers", p])
	if use_quests:
		items.append_array(_quest_map_items())   # Phase 12C
	return {"player": player.pos, "facing": player.facing, "items": items}


# ---------- Building ----------

func _count(kind: String) -> int:
	var n := 0
	for b in buildings.values():
		if b.kind == kind:
			n += 1
	return n


func _torch_posts() -> Array:
	var posts := []
	for b in buildings.values():
		if b.kind == "torch_post" or b.kind == "beacon":   # (Phase 12D: beacons too)
			posts.append(b)
	return posts


## Phase 12D: whether a torch post or beacon lights `at` (each by its own radius).
func _near_light_post(at: Vector2) -> bool:
	for b in _torch_posts():
		if b.pos.distance_to(at) < b.radius:
			return true
	return false


func _add_structure(kind: String, cell: Vector2i, hp: float = -1.0, items: Dictionary = {}, facing := 0, as_room := true) -> Structure:
	var b: Structure = Structure.new()
	b.setup(world, kind, cell)
	b.facing = Catalog.turn(facing, 0) if Catalog.can_turn(kind) else 0   # Phase 14A
	# Phase 14B: a building you walk into spreads over its tiles (the caller
	# has checked they're free); otherwise it's the one tile, as before.
	if as_room and Structure.can_enter(kind) and _room_problem(kind, cell, b.facing, true) == "":
		b.make_room(Structure.room_for(world, kind, cell, b.facing))
	if hp > 0.0:
		b.hp = minf(hp, Structure.max_hp(kind))
	b.items = items
	entities.add_child(b)
	buildings[cell] = b
	for c in b.cells():
		world.add_structure(c, kind)
		_cell_owner[c] = b
		if b.enterable:
			world.rooms[c] = b.room
	if b.enterable:
		_rooms.append(b)
	if kind in DEFENCES:
		_defences.append(b)
	elif kind == "field":
		_fields.append(b)
	_village_timer = 0.0
	_line_up_around(cell)
	StaticBatcher.adopt(b)  # phase 5E.1: drawn in batches, one per kind of mesh per area
	if kind == "torch_post" or kind == "beacon":
		var crackle := audio.make_fire_player()
		crackle.position = Vector3(0, 2.0, 0)
		crackle.volume_db = -12.0
		b.add_child(crackle)
		crackle.play(randf() * 5.0)
	return b


## Re-aligns walls and gates on a tile and its four neighbours.
func _line_up_around(cell: Vector2i) -> void:
	_wall_walk_dirty = true
	for offset in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var c: Vector2i = cell + offset
		if buildings.has(c):
			buildings[c].line_up(world.structures)


func _remove_structure(cell: Vector2i) -> void:
	var b: Structure = _building_at(cell)
	if b == null:
		world.remove_structure(cell)
		_village_timer = 0.0
		_line_up_around(cell)
		return
	_defences.erase(b)
	_fields.erase(b)
	_rooms.erase(b)
	if _room_in == b:
		_room_in = null
	buildings.erase(b.cell)
	for c in b.cells():
		_cell_owner.erase(c)
		world.rooms.erase(c)
		world.remove_structure(c)
		world.wall_walk.erase(c)   # (wall-walk: at once; the rest when next refreshed)
	b.queue_free()
	_village_timer = 0.0
	_line_up_around(b.cell)


## Phase 14B: the building on a tile (any of a room's tiles), or null.
func _building_at(cell: Vector2i) -> Structure:
	return _cell_owner.get(cell, null)


## Phase 14B: why a building you walk into can't stand on its tiles round
## `cell` facing `facing`, or "". `loading`: from a save (only the ground and
## what's built count, and `reserved` tiles: other saved buildings' own).
func _room_problem(kind: String, cell: Vector2i, facing: int, loading := false, reserved := {}) -> String:
	var cells := Plans.cells(kind, cell, facing)
	for c in cells:
		if not world.can_build(c) or (c != cell and reserved.has(c)):
			var info := Structure.info(kind)
			return "The %s needs %d × %d clear tiles." % [str(info["name"]).to_lower(), Plans.size(kind, facing).x, Plans.size(kind, facing).y]
	if Structure.room_slope(world, kind, cell, facing) > ROOM_MAX_SLOPE:
		return "The ground there is too steep."
	if loading:
		return ""
	var room := Structure.room_for(world, kind, cell, facing)
	if not world.is_walkable(Plans.to_world(Plans.door_point(kind), room["centre"], facing) * World.TILE):
		return "Its door would open onto something: leave the ground in front of it clear."
	var inside := func(p: Vector2) -> bool:
		var l := Plans.to_local(p / World.TILE, room["centre"], facing)
		return Plans.distance(kind, l) <= 0.3
	if inside.call(player.pos):
		return "You're standing there."
	for f in campfires:
		if inside.call(f.pos):
			return "A campfire is in the way."
	for group in [soldiers, settlers, tame_horses]:
		for u in group:
			if inside.call(u.pos):
				return "Someone is standing there."
	return ""


## Phase 14B: after a save loads, with the buildings you walk into standing on
## their tiles: a settler's home is its cottage's door; you stand on the floor
## you were on (a tower's lookout), and anyone a building now covers (a save
## from before 14B, or one loaded with ?enterable=0) steps out by its door.
func _settle_after_load() -> void:
	var houses := buildings.values().filter(func(b): return b.kind == "house")
	for st in settlers:
		var best: Structure = null
		var best_d := 6.0 * World.TILE
		for h in houses:
			var d := minf(st.home.distance_to(h.pos), st.home.distance_to(h.door_pos()))
			if d < best_d:
				best_d = d
				best = h
		if best != null:
			st.home = best.door_pos()
	player.floor_level = 0
	_refresh_wall_walk()
	if _resume_sailing < 0 and not world.player_can_be_at(player.pos, 0):
		if world.player_can_be_at(player.pos, 2):
			player.floor_level = 2   # (on top of a wall)
		elif world.player_can_be_at(player.pos, 1):
			player.floor_level = 1
		else:
			player.pos = _out_of_buildings(player.pos)
	for group in [soldiers, settlers, tame_horses]:
		for u in group:
			if group == soldiers and world.is_wall_walk(world.cell_of(u.pos)):
				u.on_wall = true   # (on guard on a wall)
				continue
			if _cell_owner.has(world.cell_of(u.pos)):
				u.pos = _out_of_buildings(u.pos)


## Phase 14B: the nearest place to `p` outside any building: the door of the
## one it's in (when that's clear), or the nearest clear tile.
func _out_of_buildings(p: Vector2) -> Vector2:
	var b := _building_at(world.cell_of(p))
	if b != null and world.is_walkable(b.door_pos()):
		return b.door_pos()
	var c := world.cell_of(p)
	for r in range(1, 12):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) == r and world.is_walkable(world.cell_center(c + Vector2i(dx, dz))):
					return world.cell_center(c + Vector2i(dx, dz))
	return p


# ---------- Phase 14B: buildings you walk into ----------

## Each frame: the building you're inside (its roof and upper walls fade, so
## the camera sees you and the room; a warm light fills the room), and any
## building standing between the camera and you (cut away the same way). Only the
## buildings you can walk into are looked at; nothing is made per frame.
func _update_rooms_view(delta: float) -> void:
	if player.floor_level == 1 and world.room_at(player.pos).is_empty():
		player.floor_level = 0   # (its tower is gone)
	if _rooms.is_empty():
		_set_room_in(null)
		return
	var in_b: Structure = null
	if started and alive and riding_horse == null and sailing == null:
		var b := _building_at(world.cell_of(player.pos))
		if b != null and b.enterable:
			in_b = b
		elif _room_in != null and is_instance_valid(_room_in) and _room_in.reach_distance(player.pos) < 0.45 * World.TILE:
			in_b = _room_in   # (just over the door's step: still in, no flicker)
	_set_room_in(in_b)
	var cam := camera.global_position
	var head := player.position + Vector3(0, 1.2, 0)
	var feet := player.position + Vector3(0, 0.35, 0)
	for b in _rooms:
		var to := 1.0
		if not first_person:
			if b == in_b:
				to = 0.0 if player.floor_level == 0 else 1.0
			elif _room_blocks_view(b, cam, head) or _room_blocks_view(b, cam, feet):
				to = 0.0   # (cut away to its lower walls, as when you're inside: a part-faded roof reads as noise)
		b.set_fade(to)
	if _room_light != null and _room_light.visible:
		_room_light.light_energy = lerpf(0.55, 1.25, night_amount())


## Phase 14B: whether `b` stands between the camera at `from` and `to`: the
## line between them crosses its box (its walls and roof).
func _room_blocks_view(b: Structure, from: Vector3, to: Vector3) -> bool:
	var inv := b.global_transform.affine_inverse()
	var a := inv * from
	var d := inv * to - a
	var p: Dictionary = Plans.plan(b.kind)
	var hw := float(p["size"][0]) * 0.5
	var hd := float(p["size"][1]) * 0.5
	var lo := Vector3(-hw, 0.0, -hd)
	var hi := Vector3(hw, float(p["ridge"]) + 0.3, hd)
	var t0 := 0.0
	var t1 := 1.0
	for axis in 3:
		if absf(d[axis]) < 0.00001:
			if a[axis] < lo[axis] or a[axis] > hi[axis]:
				return false
			continue
		var ta := (lo[axis] - a[axis]) / d[axis]
		var tb := (hi[axis] - a[axis]) / d[axis]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
		if t0 > t1:
			return false
	return true


## Phase 14B: you've gone into `b` (or out, null): its room is lit.
func _set_room_in(b: Structure) -> void:
	if b == _room_in and (b == null or _room_light != null):
		return
	if _enter_test:
		print("ROOM_IN %s" % b.kind if b != null else "ROOM_OUT")
	_room_in = b
	if b == null:
		if _room_light != null:
			_room_light.visible = false
		return
	if _room_light == null:
		_room_light = OmniLight3D.new()
		_room_light.name = "RoomLight"
		_room_light.light_color = Color(1.0, 0.78, 0.52)
		_room_light.shadow_enabled = false
		_room_light.omni_attenuation = 1.2
		add_child(_room_light)
	var p: Dictionary = Plans.plan(b.kind)
	_room_light.omni_range = maxf(float(p["size"][0]), float(p["size"][1])) * 0.85
	_room_light.global_position = b.global_position + Vector3(0, minf(float(p["height"]), 2.6) - 0.35 if not p.get("canvas", false) else 1.6, 0)
	_room_light.light_energy = lerpf(0.55, 1.25, night_amount())
	_room_light.visible = true


# ---------- Wall-walk: on top of the walls ----------

## Wall-walk (GRAPHICS_PHASE_14D_DEFENSIVE_STRUCTURES.md): you and your
## soldiers can stand guard and walk along the tops of palisades (their
## fighting step) and stone walls (their coping, the walkway from level 2).
## E beside a wall climbs up, E on it climbs down. Nothing new is saved:
## who is on a wall follows from where they stand. ?wallWalk=0: as before.
var use_wall_walk := true
var _wall_walk_dirty := true


## The walls you can walk on (world.wall_walk), and each palisade's fighting
## step on the inside of what it encloses (or, open on both sides, to the
## south or east; at a corner, between its arms). Run when walls change.
func _refresh_wall_walk() -> void:
	_wall_walk_dirty = false
	world.wall_walk.clear()
	if not use_wall_walk:
		return
	var memo := {}
	for b in buildings.values():
		if not b.kind in ["wood_wall", "stone_wall"] or b._mask < 0:
			continue
		if b.kind == "wood_wall":
			b.set_step_side(_step_side_for(b, memo))
		world.wall_walk[b.cell] = b
	# Anyone on a wall that's gone comes down.
	if player.floor_level == 2 and not world.wall_walk_ok(player.pos):
		_off_wall_player()
	for s in soldiers:
		if s.on_wall and not world.is_wall_walk(world.cell_of(s.pos)):
			s.on_wall = false
			if not world.is_walkable(s.pos):
				s.pos = _out_of_buildings(s.pos)


func _step_side_for(b: Structure, memo: Dictionary) -> Vector2i:
	var q := Vector2i(1, 1)
	var m: int = b._mask
	for axis in 2:
		var plus := Vector2i(1, 0) if axis == 0 else Vector2i(0, 1)
		var arm_plus := (m & (2 if axis == 0 else 4)) != 0
		var arm_minus := (m & (8 if axis == 0 else 1)) != 0
		var v := 1
		if world.enclosed(b.cell + plus, memo):
			v = 1
		elif world.enclosed(b.cell - plus, memo):
			v = -1
		elif arm_minus and not arm_plus:
			v = -1   # (at a corner: between its arms)
		if axis == 0:
			q.x = v
		else:
			q.y = v
	return q


## The wall beside you to climb onto: the nearest point on a wall's top
## within a tile and a bit, or Vector2.INF.
func _wall_climb_spot() -> Vector2:
	if not use_wall_walk or riding_horse != null or sailing != null or not alive:
		return Vector2.INF
	if player.floor_level != 0 or _building_at(world.cell_of(player.pos)) != null and _building_at(world.cell_of(player.pos)).enterable:
		return Vector2.INF
	var c := world.cell_of(player.pos)
	var best := Vector2.INF
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n := c + Vector2i(dx, dz)
			if not world.is_wall_walk(n):
				continue
			var w := world.wall_waypoint(n)
			if w.distance_to(player.pos) < 1.35 * World.TILE and (best == Vector2.INF or w.distance_to(player.pos) < best.distance_to(player.pos)):
				best = w
	return best


## Where to climb down to from the wall: open ground beside you, the side
## you're facing first.
func _wall_down_spot() -> Vector2:
	var c := world.cell_of(player.pos)
	var best := Vector2.INF
	var best_d := INF
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n := c + Vector2i(dx, dz)
			var p := world.cell_center(n)
			if n == c or not world.is_walkable(p) or _cell_owner.has(n):
				continue
			var d := p.distance_to(player.pos + player.facing.normalized() * 10.0)
			if d < best_d:
				best_d = d
				best = p
	return best


func _wall_hint() -> String:
	if not use_wall_walk:
		return ""
	if player.floor_level == 2:
		return "On the wall · E: climb down"
	if _wall_climb_spot() != Vector2.INF:
		return "E: climb onto the wall"
	return ""


## E beside a wall: up onto its top; on the wall: down beside it.
func _use_wall() -> bool:
	if not use_wall_walk:
		return false
	if player.floor_level == 2:
		_off_wall_player()
		audio.play("step", player.position, -10.0, 0.1)
		action_cooldown = 0.35
		return true
	var spot := _wall_climb_spot()
	if spot == Vector2.INF:
		return false
	player.floor_level = 2
	player.pos = spot
	audio.play("step", player.position, -10.0, 0.1)
	action_cooldown = 0.35
	return true


func _off_wall_player() -> void:
	var down := _wall_down_spot()
	player.floor_level = 0
	if down != Vector2.INF:
		player.pos = down
	elif not world.is_walkable(player.pos):
		player.pos = _out_of_buildings(player.pos)


## Phase 14B: a tower's ladder: where its foot is (in the tower's frame).
func _ladder_tower() -> Structure:
	var b := _building_at(world.cell_of(player.pos))
	if b == null or not b.enterable or not Plans.plan(b.kind).has("ladder") or riding_horse != null:
		return null
	var lad: Array = Plans.plan(b.kind)["ladder"]
	var l := Plans.to_local(player.pos / World.TILE, b.room["centre"], b.facing)
	var foot := Vector2(float(lad[0]), float(lad[1]) + 0.55)
	var top := Vector2(float(lad[0]) - 0.3, float(lad[1]) + 0.4)
	var near := l.distance_to(foot) < 0.85 if player.floor_level == 0 else l.distance_to(top) < 0.9
	return b if near else null


func _ladder_hint() -> String:
	if _ladder_tower() == null:
		return ""
	return "E: climb the ladder to the lookout" if player.floor_level == 0 else "E: climb down the ladder"


## E at a tower's ladder: up to the lookout, or down to the guardroom.
func _use_ladder() -> bool:
	var b := _ladder_tower()
	if b == null:
		return false
	var lad: Array = Plans.plan(b.kind)["ladder"]
	var up := player.floor_level == 0
	var spot := Vector2(float(lad[0]) - 0.3, float(lad[1]) + 0.4) if up else Vector2(float(lad[0]), float(lad[1]) + 0.8)
	player.floor_level = 1 if up else 0
	player.pos = Plans.to_world(spot, b.room["centre"], b.facing) * World.TILE
	audio.play("step", player.position, -10.0, 0.1)
	action_cooldown = 0.35
	return true


## Phase 14B, the browser test only (?entertest=1): a cottage put up near you,
## its door facing the camera, and you a few steps in front of it, so the
## test can walk in (W) and out (S) with the keyboard. Says "ROOM_IN <kind>"
## and "ROOM_OUT" in the console as you go in and out.
var _enter_test := false


func _enter_test_setup() -> void:
	var c0 := world.cell_of(player.pos)
	for r in range(3, 40):
		for dx in range(-r, r + 1):
			for c in [c0 + Vector2i(dx, -r), c0 + Vector2i(dx, r)]:
				if _room_problem("house", c, 0, true) == "" and world.is_walkable(Plans.to_world(Plans.door_point("house"), Structure.room_for(world, "house", c, 0)["centre"], 0) * World.TILE + Vector2(0, 24)):
					var b := _add_structure("house", c)
					player.pos = b.door_pos() + Vector2(0, 10 if PerfOverlay.url_value("upgradetest") == "1" else 26)   # (14C's test: close enough for P)
					player.facing = Vector2(0, -1)
					cam_yaw = 0.0
					zoom = 1.0
					_enter_test = true
					print("ENTER_TEST_SETUP house at %s" % str(c))
					if PerfOverlay.url_value("upgradetest") == "1":
						for item in ["wood", "stone", "iron"]:   # (Phase 14C's browser test: enough to upgrade it twice)
							player.add_item(item, 80)
					return
	print("ENTER_TEST_SETUP no room")


# ---------- Phase 14C: settlement upgrades ----------

## A building's number at its level (`table`: level -> value), or `base` with ?upgrades=0.
func _up(b: Structure, table: Dictionary, base: float) -> float:
	if not use_upgrades:
		return base
	return float(table.get(b.level, base))


func _field_wheat(f: Structure) -> int:
	return int(_up(f, Upgrades.FIELD_WHEAT, Structure.FIELD_YIELD))


## The beds in `houses`, by each one's level (2 each, as before, with ?upgrades=0).
func _beds(houses: Array) -> int:
	var n := 0
	for h in houses:
		n += int(_up(h, Upgrades.BEDS, HOUSE_BEDS))
	return n


## Phase 14C: the card's upgrade button: its level, and what the next costs.
func _upgrade_card(b: Structure) -> Dictionary:
	if not use_upgrades or not Upgrades.has(b.kind):
		return {}
	var out := {"level": b.level, "max_level": Upgrades.MAX_LEVEL}
	if b.level < Upgrades.MAX_LEVEL and b.build_to == 0:
		var nxt: Dictionary = Upgrades.level(b.kind, b.level + 1)
		var problem := _upgrade_problem(b)
		out["upgrade"] = problem == ""
		out["upgrade_tip"] = "P: upgrade to %s (%s): %s. %s" % [nxt["name"], _items_text(nxt["cost"]), nxt["does"], problem]
	return out


## Why `b` can't be upgraded now, or "".
func _upgrade_problem(b: Structure) -> String:
	if not use_upgrades or not Upgrades.has(b.kind):
		return "This can't be upgraded."
	if b.build_to > 0:
		return "The work on it is under way."
	if b.level >= Upgrades.MAX_LEVEL:
		return "It's as fine as it gets."
	if not purge.is_empty() and purge["vault"] == b:
		return "Not during the purge!"
	var cost := Upgrades.cost(b.kind, b.level + 1)
	if not player.can_afford(cost):
		return "Needs %s." % _items_text(cost)
	return ""


## Pays for its next level and starts the work (scaffolding goes up).
func _try_upgrade(b: Structure) -> bool:
	if mp6():
		var why := _upgrade_problem(b)
		if why != "":
			hud.toast(why)
			return false
		return shared_building.request_upgrade(b)   # MP6: anyone may (unless the host said host only); the room decides
	if _mp_guest():
		hud.toast("Only the host can improve buildings in their settlement.")   # MP2
		return false
	var problem := _upgrade_problem(b)
	if problem != "":
		hud.toast(problem)
		return false
	var to := b.level + 1
	player.pay(Upgrades.cost(b.kind, to))
	b.set_work(to, float(Upgrades.BUILD_TIME[to]))
	if _enter_test:
		print("UPGRADE_START %s %d" % [b.kind, to])
	audio.play("build", b.position)
	hud.toast("Work begins on the %s: it will be a %s. E there helps it along." % [b.display_name().to_lower(), Upgrades.level_name(b.kind, to).to_lower()])
	_save_timer = SAVE_INTERVAL - 1.0
	return true


## E at a building under work: a stroke of help.
func _help_build(b: Structure) -> void:
	if _help_cd > 0.0:
		return
	_help_cd = 0.4
	player.swing()
	audio.play("build", b.position, -6.0, 0.2)
	if mp6():
		shared_building.request_help(b)   # MP6: the room keeps the work (everyone sees it shorten)
		return
	b.build_left = maxf(b.build_left - Upgrades.HELP, 0.0)


## The work goes on: done, the building stands at its new level.
func _tick_upgrades(delta: float) -> void:
	_help_cd = maxf(_help_cd - delta, 0.0)
	if not use_upgrades:
		return
	var shared := mp6()
	for b in buildings.values():
		if b.build_to <= 0:
			continue
		b.build_left -= delta
		if shared:
			b.build_left = maxf(b.build_left, 0.05)   # (MP6: the room says when it's done)
			continue
		if b.build_left <= 0.0:
			var to: int = b.build_to
			b.set_work(0, 0.0)
			b.set_level(to)
			if _enter_test:
				print("UPGRADE_DONE %s %d" % [b.kind, to])
			audio.play("build", b.position)
			hud.toast("The %s is finished." % b.display_name().to_lower())
			_save_timer = SAVE_INTERVAL - 1.0


## Levels for the save ("x,y": [level, building to, seconds left]), those above level 1 or under work.
func _export_upgrades() -> Dictionary:
	var out := {}
	for b in buildings.values():
		if b.level > 1 or b.build_to > 0:
			out["%d,%d" % [b.cell.x, b.cell.y]] = [b.level, b.build_to, snappedf(b.build_left, 0.1)]
	return out


# ---------- Phase 14D: gates ----------

## Gates open when one of your people (you, your soldiers, your settlers,
## your horses) comes within GATE_NEAR, and shut behind them. Only the look:
## who may pass a gate is as it always was (people yes, wolves and raiders
## no). Worked out from where everyone is, five times a second: the same for
## everyone who sees the same scene, and nothing to save.
const GATE_NEAR := 30.0
var _gate_timer := 0.0


func _tick_gates(delta: float) -> void:
	if not Structure.use_defences:
		return
	_gate_timer -= delta
	if _gate_timer > 0.0:
		return
	_gate_timer = 0.2
	var near2 := GATE_NEAR * GATE_NEAR
	for b in buildings.values():
		if not b.is_gate():
			continue
		var open: bool = not player.on_boat and player.pos.distance_squared_to(b.pos) < near2
		if not open:
			for group in [soldiers, settlers, tame_horses]:
				for u in group:
					if u.pos.distance_squared_to(b.pos) < near2 and not (u.get("dead") == true) and not (u.get("hidden") == true):
						open = true
						break
				if open:
					break
		b.set_gate(open)


## Phase 14B: the facing a building of `kind` would be built with.
func _facing_for(kind: String) -> int:
	return build_facing if use_build_system and Catalog.can_turn(kind) else 0


func _set_build_mode(on: bool) -> void:
	build_mode = on
	if not on:
		hud.hide_build_palette()
		if _markers:
			_markers.hide_target()   # Phase 14A
		_inspected = null
	if not on and _ghost:
		_ghost.queue_free()
		_ghost = null
		_ghost_key = ""
	if on:
		hud.toast("Build mode: aim with the mouse, click or E to build, X to take down, B to finish." + (" R turns a building with a front." if use_build_system else ""))


## Handles keys and clicks in build mode. Returns true if the event was used.
func _build_input(event: InputEvent) -> bool:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		var page: Array = _build_pages()[_build_page()]
		if key.physical_keycode == KEY_R and use_build_system:
			# Phase 14A: R turns the building a quarter clockwise, Shift+R back.
			var kind_r: String = Structure.ORDER[build_index]
			if Catalog.can_turn(kind_r):
				build_facing = Catalog.turn(build_facing, -1 if key.shift_pressed else 1)
				audio.play("ui", Vector3.INF, -10.0)
			else:
				hud.toast({"lines_up": "Walls and gates line up with their neighbours by themselves.",
					"water": "A dock always reaches out over the water."}.get(Catalog.facing_mode(kind_r), "The %s looks the same from every side." % Structure.info(kind_r)["name"].to_lower()))
			return true
		if key.physical_keycode == KEY_TAB:
			# Turn the page: walls and workshops, then defences and the village.
			var next: Array = _build_pages()[(_build_page() + 1) % _build_pages().size()]
			build_index = Structure.ORDER.find(next[0])
			return true
		var n: int = key.physical_keycode - KEY_1
		if key.physical_keycode == KEY_0:
			n = 9
		elif key.physical_keycode == KEY_MINUS:
			n = 10
		elif key.physical_keycode == KEY_EQUAL:
			n = 11
		if n >= 0 and n < page.size():
			build_index = Structure.ORDER.find(page[n])
			return true
	var click := event as InputEventMouseButton
	if click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		_try_build(Structure.ORDER[build_index], _build_target())
		return true
	if event.is_action_pressed("interact"):
		_try_build(Structure.ORDER[build_index], _build_target())
		return true
	if event.is_action_pressed("demolish"):
		_demolish(_build_target())
		return true
	if event.is_action_pressed("build") or event.is_action_pressed("menu"):
		_set_build_mode(false)
		return true
	return false


## Which build-menu page the chosen building is on.
func _build_page() -> int:
	var kind: String = Structure.ORDER[build_index]
	for i in _build_pages().size():
		if kind in _build_pages()[i]:
			return i
	return 0


## The tile under the mouse, if it's close enough; otherwise the tile in front of you.
func _build_target() -> Vector2i:
	var here := world.cell_of(player.pos)
	_target_far = false
	# In first person you aim with the middle of the screen.
	var mouse := get_viewport().get_visible_rect().size / 2.0 if first_person else get_viewport().get_mouse_position()
	var origin := camera.project_ray_origin(mouse)
	var dir := camera.project_ray_normal(mouse)
	if absf(dir.y) > 0.001:
		var t := (player.position.y - player.jump_height - origin.y) / dir.y
		if t > 0.0:
			var hit := origin + dir * t
			var cell := world.cell_of(Vector2(hit.x, hit.z) * World.TILE)
			if cell != here and maxi(absi(cell.x - here.x), absi(cell.y - here.y)) <= BUILD_RANGE:
				_target_far = false
				return cell
			_target_far = cell != here   # (Phase 14A: shown as your reach)
	return world.cell_of(player.pos + player.facing * World.TILE * 1.2)


func _build_problem(kind: String, cell: Vector2i) -> String:
	if cell == world.cell_of(player.pos):
		return "You're standing there."
	if not world.can_build(cell):
		return "You can't build there."
	if Structure.can_enter(kind):
		var room_problem := _room_problem(kind, cell, _facing_for(kind))   # Phase 14B: all its tiles
		if room_problem != "":
			return room_problem
	if kind == "dock" and not _next_to_water(cell):
		return "A dock must be at the water's edge."
	if kind == "torch_post" and _count("torch_post") >= MAX_TORCH_POSTS:
		return "You have the most torch posts allowed (%d)." % MAX_TORCH_POSTS
	var block := _locked_reason(Unlocks.for_building(kind))   # Phase 12D: locked buildings can't be built
	if block != "":
		return "The %s is locked%s" % [Structure.info(kind)["name"].to_lower(), (": " + block) if block != "hidden" else "."]
	if kind == "beacon" and _count("beacon") >= MAX_BEACONS:
		return "You have the most beacons allowed (%d)." % MAX_BEACONS
	if not player.can_afford(Structure.info(kind)["cost"]):
		return "Needs %s." % _items_text(Structure.info(kind)["cost"])
	return ""


func _try_build(kind: String, cell: Vector2i) -> bool:
	var problem := _build_problem(kind, cell)
	if problem != "":
		hud.toast(problem)
		return false
	if mp6():
		# MP6: the room decides (and everyone, you too, sees it go up when it says yes); you pay then.
		return shared_building.request_build(kind, cell, _facing_for(kind))
	if _mp_guest() and shared_world != null:
		# MP2: in the host's settlement: you pay, the host's game puts it up (or says why not).
		return shared_world.request_build(kind, cell, build_facing if use_build_system else 0, Structure.info(kind)["cost"])
	player.pay(Structure.info(kind)["cost"])
	var built := _add_structure(kind, cell, -1.0, {}, build_facing if use_build_system else 0)
	built.built_ms = Time.get_ticks_msec()
	if use_build_system:
		built.play_rise()   # Phase 14A: it rises, and the tile pulses
		_ensure_markers()
		_markers.pulse(built.position if built.enterable else world.to_3d(world.cell_center(cell)), _footprint_size(built))
	_build_pending.append([cell, kind, built.built_ms])   # Phase 12A: paid once it stands (not undone)
	audio.play("build", built.position)
	if kind == "tent":
		home = built.door_pos()   # (Phase 14B: a tent you walk into: you wake at its door)
		hud.toast("Tent pitched. You'll wake here if you fall.")
	_save_timer = SAVE_INTERVAL - 1.0  # save within a second
	return true


func _demolish(cell: Vector2i) -> void:
	var b: Structure = _building_at(cell)   # (Phase 14B: any of its tiles)
	if b == null:
		hud.toast("There's nothing you built there.")
		return
	cell = b.cell
	if mp6():
		shared_building.request_demolish(b)   # MP6: the room decides; the refund comes with its answer
		return
	if _mp_guest() and shared_world != null:
		# MP2: in the host's settlement: the host's game takes it down; you get the refund.
		var back := _refund(b)
		for item in b.items:
			back[item] = int(back.get(item, 0)) + int(b.items[item])
		shared_world.request_demolish(cell, back, b.display_name().to_lower())
		return
	if not purge.is_empty() and purge["vault"] == b:
		hud.toast("Not during the purge! Hold the vault.")
		return
	var refund := _refund(b)
	for item in refund:
		player.add_item(item, int(refund[item]))
	for item in b.items:
		player.add_item(item, int(b.items[item]))
	var back := "" if refund.is_empty() else " You get back %s." % _items_text(refund)
	hud.toast("You take down the %s.%s" % [b.display_name().to_lower(), back])
	audio.play("build", b.position, -4.0, 0.2)
	var tent_door := b.door_pos()
	_remove_structure(cell)
	if b.kind == "tent" and (home == world.cell_center(cell) or home == tent_door):
		home = Vector2.INF if campfires.is_empty() else campfires[-1].pos
	_save_timer = SAVE_INTERVAL - 1.0


func _update_build_preview() -> void:
	if not build_mode:
		return
	var kind: String = Structure.ORDER[build_index]
	var cell := _build_target()
	var problem := _build_problem(kind, cell)
	if use_build_system:
		_update_build_preview_14a(kind, cell, problem)
		return
	var key := "%s:%s" % [kind, problem == ""]
	if key != _ghost_key:
		if _ghost:
			_ghost.queue_free()
		var g: Structure = Structure.new()
		g.setup(world, kind, cell)
		if Structure.can_enter(kind):
			g.make_room(Structure.room_for(world, kind, cell, 0))   # Phase 14B: its full size
		add_child(g)
		g.make_ghost(problem == "")
		_ghost = g
		_ghost_key = key
	_ghost.position = world.to_3d(world.cell_center(cell))
	if _ghost.enterable:
		_place_room_ghost(_ghost, kind, cell, 0)
	_ghost.cell = cell
	_ghost.line_up(world.structures)
	if not hud.management_classic:
		# Phase 8D: the build palette (hud_build.gd) in place of the line of text.
		hud.set_hint("")
		hud.show_build_palette(_build_palette_model(kind, cell, problem), _on_build_palette)
		return
	var names := PackedStringArray()
	var page: Array = _build_pages()[_build_page()]
	for i in page.size():
		var n: String = Structure.info(page[i])["name"]
		var key_name := "0" if i == 9 else ("-" if i == 10 else ("=" if i == 11 else str(i + 1)))
		names.append(("[%s %s]" if page[i] == kind else "%s %s") % [key_name, n])
	names.append("Tab: %s" % ("defences and village" if _build_page() == 0 else "walls and workshops"))
	var info: Dictionary = Structure.info(kind)
	hud.set_hint("%s\n%s: %s. %s  %s" % [
		"  ".join(names), info["name"], _items_text(info["cost"]), info["about"],
		_build_action_text(cell, problem)])


func _ensure_markers() -> void:
	if _markers == null:
		_markers = BuildMarkers.new()
		add_child(_markers)


## Phase 14A: the preview, the markers, and the card of a building you aim at.
## The ghost is made again only when the building or its facing changes; going
## green or red swaps one of two shared materials.
func _update_build_preview_14a(kind: String, cell: Vector2i, problem: String) -> void:
	_ensure_markers()
	var existing: Structure = _building_at(cell)   # (Phase 14B: any of a room's tiles)
	var at := world.to_3d(world.cell_center(cell))
	var facing := build_facing if Catalog.can_turn(kind) else 0
	var key := "%s:%d" % [kind, facing]
	var size := Vector2.ONE
	if Structure.can_enter(kind):
		# Phase 14B: a building you walk into: its frame round all its tiles, at their middle.
		var c := Plans.centre(kind, cell, facing)
		at = Vector3(c.x, world.height_at(c * World.TILE), c.y)
		size = Vector2(Plans.size(kind, facing))
	if key != _ghost_key:
		if _ghost:
			_ghost.queue_free()
		var g: Structure = Structure.new()
		g.setup(world, kind, cell)
		g.facing = facing
		if Structure.can_enter(kind):
			g.make_room(Structure.room_for(world, kind, cell, facing))
		add_child(g)
		g.make_ghost(problem == "", true)
		_ghost = g
		_ghost_key = key
	_ghost.set_ghost_valid(problem == "")
	_ghost.position = at
	_ghost.cell = cell
	if Catalog.can_turn(kind):
		_ghost.rotation.y = facing * PI / 2.0
	if _ghost.enterable:
		_place_room_ghost(_ghost, kind, cell, facing)
	_ghost.line_up(world.structures)
	_ghost.visible = existing == null   # (over a building: that building is inspected instead)
	var cam_dist := camera.global_position.distance_to(at)
	var state := "existing" if existing != null else ("ok" if problem == "" else "bad")
	var here := world.to_3d(world.cell_center(world.cell_of(player.pos)))
	if existing != null:
		at = existing.position if existing.enterable else at
		size = _footprint_size(existing)
	_markers.show_target(at, state, facing, Catalog.can_turn(kind), cam_dist, here if _target_far else Vector3.INF, BUILD_RANGE, size)
	_markers.show_selection(existing.position if existing != null else Vector3.INF, _footprint_size(existing) if existing != null else Vector2.ONE)
	_inspected = existing
	if not hud.management_classic:
		hud.set_hint("")
		hud.show_build_palette(_build_palette_model(kind, cell, problem), _on_build_palette)
		if existing != null:
			hud.show_building_card(_building_card_model(existing, _build_action_text(cell, problem)), _on_building_card.bind(existing))
		else:
			hud.show_building_card({}, Callable())
		return
	hud.set_hint("%s: %s. %s" % [Structure.info(kind)["name"], _items_text(Structure.info(kind)["cost"]), _build_action_text(cell, problem)])


## Phase 14B: a preview of a building you walk into, moved to stand on `cell`.
func _place_room_ghost(g: Structure, kind: String, cell: Vector2i, facing: int) -> void:
	var r := Structure.room_for(world, kind, cell, facing)
	g.room = r
	var c: Vector2 = r["centre"]
	g.position = Vector3(c.x, float(r["base"]), c.y)
	g.rotation.y = facing * PI / 2.0


## Phase 14B: the tiles a building covers, as a size (x, z) for its markers.
func _footprint_size(b: Structure) -> Vector2:
	return Vector2(Plans.size(b.kind, b.facing)) if b.enterable else Vector2.ONE


## Phase 14A: buildings' facings for the save ("x,y": quarter turns), those not facing the default way.
func _export_facings() -> Dictionary:
	var out := {}
	for b in buildings.values():
		if b.facing != 0:
			out["%d,%d" % [b.cell.x, b.cell.y]] = b.facing
	return out


## Phase 8D: what the build palette shows. The same facts the hint line
## gave (pages, keys, costs, the chosen building, _build_problem and
## _build_action_text), as data.
func _build_palette_model(kind: String, cell: Vector2i, problem: String) -> Dictionary:
	var page_i := _build_page()
	var page: Array = _build_pages()[page_i]
	var have := {}
	for k in Structure.ORDER:
		for item in Structure.info(k)["cost"]:
			have[item] = player.count(item)
	var cards := []
	for i in page.size():
		var k: String = page[i]
		var info: Dictionary = Structure.info(k)
		var cost: Dictionary = info["cost"]
		var why := ""
		var klock := _locked_reason(Unlocks.for_building(k))   # Phase 12D
		if klock != "":
			why = "Locked: " + klock
		elif k == "torch_post" and _count("torch_post") >= MAX_TORCH_POSTS:
			why = "You have the most torch posts allowed (%d)." % MAX_TORCH_POSTS
		elif k == "beacon" and _count("beacon") >= MAX_BEACONS:
			why = "You have the most beacons allowed (%d)." % MAX_BEACONS
		else:
			var short := PackedStringArray()
			for item in cost:
				var lack: int = int(cost[item]) - player.count(item)
				if lack > 0:
					short.append("%d more %s" % [lack, ITEM_NAMES.get(item, item).to_lower()])
			if not short.is_empty():
				why = "Needs " + ", ".join(short) + "."
		cards.append({"kind": k, "key": "0" if i == 9 else ("-" if i == 10 else ("=" if i == 11 else str(i + 1))),
			"name": str(info["name"]), "cost": cost, "cost_text": _items_text(cost), "ok": why == "",
			"why": why, "selected": k == kind})
		if use_build_system:
			cards[-1]["category"] = Catalog.category_name(k)   # Phase 14A
	var info: Dictionary = Structure.info(kind)
	if use_build_system:
		# Phase 14A: the category, what else it needs, how it turns, and your reach.
		var caps := {"torch_post": MAX_TORCH_POSTS, "beacon": MAX_BEACONS}
		var reqs: Array = Catalog.requirements(kind, caps)
		var lock := _locked_reason(Unlocks.for_building(kind))
		if lock != "" and lock != "hidden":
			reqs.append("Locked: " + lock)
		var mode := Catalog.facing_mode(kind)
		var turning: String = {"free": "R: turn (faces %s)" % Catalog.FACING_NAMES[build_facing], "lines_up": "Lines up with its neighbours",
			"water": "Faces the water"}.get(mode, "")
		return {"page": page_i, "pages": Catalog.PAGE_NAMES, "have": have, "cards": cards,
			"sel": {"kind": kind, "name": str(info["name"]), "hp": int(info["hp"]), "blocks": str(info["blocks"]),
				"about": str(info["about"]), "cost": info["cost"], "ok": problem == "" and not buildings.has(cell),
				"existing": buildings.has(cell), "status": ("Out of reach: aim within %d tiles · " % BUILD_RANGE if _target_far else "") + _build_action_text(cell, problem),
				"category": Catalog.category_name(kind), "requirements": reqs, "turning": turning, "turns": mode == "free"}}
	return {"page": page_i, "pages": ["Walls & workshops", "Defences & village"], "have": have, "cards": cards,
		"sel": {"kind": kind, "name": str(info["name"]), "hp": int(info["hp"]), "blocks": str(info["blocks"]),
			"about": str(info["about"]), "cost": info["cost"], "ok": problem == "" and not buildings.has(cell),
			"existing": buildings.has(cell),
			"status": _build_action_text(cell, problem)}}


## The palette's cards, tabs and Done: the same as the number keys, Tab and B.
func _on_build_palette(action: String) -> void:
	if action.begins_with("select:"):
		var i := Structure.ORDER.find(action.trim_prefix("select:"))
		if i >= 0:
			build_index = i
	elif action.begins_with("page:"):
		var n := action.trim_prefix("page:").to_int()
		if n >= 0 and n < _build_pages().size():
			build_index = Structure.ORDER.find(_build_pages()[n][0])
	elif action == "turn" and use_build_system:   # Phase 14A: the palette's turn button (as R)
		if Catalog.can_turn(Structure.ORDER[build_index]):
			build_facing = Catalog.turn(build_facing, 1)
	elif action == "done":
		_set_build_mode(false)


## Phase 8D: the card for the building you stand at: the facts its hint line
## gave and the building's own state (health, stores, growth), as data.
func _building_card_model(b: Structure, hint: String) -> Dictionary:
	var info: Dictionary = Structure.info(b.kind)
	var max_hp := b.full_hp()   # (Phase 14C: at its level)
	var damaged: bool = b.hp < max_hp - 1.0
	var lines := []
	var progress := -1.0
	var progress_label := ""
	var use := ""
	match b.kind:
		"chest":
			lines.append("Stored: " + (_items_text(b.items) if not b.items.is_empty() else "nothing"))
			use = "Open"
		"vault":
			lines.append("%d gold inside" % _vault_gold(b))
			lines.append("With %d gold you can start a purge." % PURGE_MIN_GOLD)
			use = "Open"
		"tent":
			lines.append("You wake here if you fall." if home == b.door_pos() else "Rest here to wake here if you fall.")   # (Phase 14B: at its door)
			use = "Sleep" if is_night() else "Rest"
		"barracks":
			lines.append("Army %d / %d  ·  houses %d" % [soldiers.size(), _army_capacity(), Soldier.PER_BARRACKS])
			use = "Recruit"
		"workbench", "forge", "smokehouse":
			use = "Use"
		"field":
			progress = 1.0 if b.is_ripe() else b.growth
			progress_label = "Ripe: harvest it" if b.is_ripe() else "Wheat %d%% grown" % int(b.growth * 100.0)
			if world.season == "winter" and not b.is_ripe():
				lines.append("Nothing grows in winter.")
			use = "Harvest" if b.is_ripe() else ""
		"house":
			lines.append("Your village: %d settlers" % settlers.size())
			use = "Village"
		"dock":
			use = "Boats"
		"archer_tower":
			lines.append("Shoots for %d damage every %.1f s" % [Structure.TOWER_DAMAGE, Structure.TOWER_COOLDOWN])
		"spike_trap":
			lines.append("%d damage every %.1f s to what steps on it" % [Structure.TRAP_DAMAGE, Structure.TRAP_COOLDOWN])
		"oil_gate":
			lines.append("Scalds for %d every %.1f s" % [Structure.OIL_DAMAGE, Structure.OIL_COOLDOWN])
	if use_upgrades and Upgrades.has(b.kind):
		# Phase 14C: its level, the work under way, or what the next one does.
		if b.build_to > 0:
			progress = 1.0 - b.build_left / float(Upgrades.BUILD_TIME[b.build_to])
			progress_label = "Building: %s (%d s)" % [Upgrades.level_name(b.kind, b.build_to), ceili(b.build_left)]
			use = "Help build"
		lines.push_front("Level %d of %d" % [b.level, Upgrades.MAX_LEVEL] + (("  ·  next: %s, %s" % [Upgrades.level_name(b.kind, b.level + 1), Upgrades.level(b.kind, b.level + 1)["does"]]) if b.level < Upgrades.MAX_LEVEL and b.build_to == 0 else ""))
	var material := "stone" if b.kind == "stone_wall" else "wood"
	var use_tip := hint
	if use == "" and damaged:
		use = "Repair"
		use_tip = "%s (1 %s mends 40%%)" % [hint, material]
	lines.append(str(info["about"]))
	var refund := _refund(b)
	var locked: bool = not purge.is_empty() and purge["vault"] == b
	if use_build_system:
		# Phase 14A: what it cost, what taking it down gives back, which way it faces.
		var extra := {"cost": info["cost"], "refund": refund, "facing": Catalog.FACING_NAMES[b.facing] if Catalog.can_turn(b.kind) else "",
			"blocks": str(info["blocks"]), "requirements": Catalog.requirements(b.kind, {"torch_post": MAX_TORCH_POSTS, "beacon": MAX_BEACONS})}
		return {"kind": b.kind, "name": b.display_name(), "category": Catalog.category_name(b.kind),
			"hp": snappedf(b.hp, 1.0), "max_hp": max_hp, "lines": lines, "progress": snappedf(progress, 0.01),
			"progress_label": progress_label, "use": use, "use_tip": use_tip, "can_demolish": not locked,
			"demolish_tip": "Take it down (asks first). You get back %s." % (_items_text(refund) if not refund.is_empty() else "nothing")}.merged(extra).merged(_upgrade_card(b))
	return {"kind": b.kind, "name": b.display_name(), "category": str(BuildPalette.GROUPS.get(b.kind, "")),
		"hp": snappedf(b.hp, 1.0), "max_hp": max_hp, "lines": lines, "progress": snappedf(progress, 0.01),
		"progress_label": progress_label, "use": use, "use_tip": use_tip, "can_demolish": not locked,
		"demolish_tip": "Take it down (asks first). You get back %s." % (_items_text(refund) if not refund.is_empty() else "nothing")}


## The card's buttons: the same as E (use, repair) and X (take down, asking first).
func _on_building_card(action: String, b: Structure) -> void:
	if not is_instance_valid(b) or buildings.get(b.cell) != b:
		return
	if action == "use":
		_use_building(b)
	elif action == "demolish":
		_ask_demolish()
	elif action == "upgrade":
		_try_upgrade(b)   # Phase 14C


func _build_action_text(cell: Vector2i, problem: String) -> String:
	if buildings.has(cell):
		var b: Structure = buildings[cell]
		var refund := _refund(b)
		return "X: take down this %s (get back %s) · B done" % [b.display_name().to_lower(),
			_items_text(refund) if not refund.is_empty() else "nothing"]
	return problem if problem != "" else "Click or E to build · X take down · B done"


## What you get back for taking down a building: everything if you built it
## in the last minute (a mistake), otherwise half.
func _refund(b: Structure) -> Dictionary:
	var cost: Dictionary = Structure.info(b.kind)["cost"].duplicate()
	# Phase 14C: and what its upgrades cost (the one being built too), at the same share.
	for item in Upgrades.spent(b.kind, maxi(b.level, b.build_to)):
		cost[item] = int(cost.get(item, 0)) + int(Upgrades.spent(b.kind, maxi(b.level, b.build_to))[item])
	var full: bool = b.built_ms >= 0 and Time.get_ticks_msec() - b.built_ms <= int(UNDO_SECONDS * 1000.0)
	var out := {}
	for item in cost:
		var n: int = int(cost[item]) if full else int(cost[item]) / 2
		if n > 0:
			out[item] = n
	return out


## X outside build mode: take down the building next to you, after asking.
func _ask_demolish() -> void:
	var near := _nearest(buildings.values(), player.pos, 30.0)
	if near == null:
		hud.toast("Stand next to one of your buildings and press X to take it down.")
		return
	var b := near as Structure
	if not purge.is_empty() and purge["vault"] == b:
		hud.toast("Not during the purge! Hold the vault.")
		return
	var refund := _refund(b)
	var stored := "" if b.items.is_empty() else "\n\nEverything stored inside comes back to you too."
	hud.open_dialog("Take down the %s?" % b.display_name().to_lower(),
		"You get back %s.%s" % [_items_text(refund) if not refund.is_empty() else "nothing", stored],
		PackedStringArray(["Take it down", "Keep it"]), _on_demolish_choice.bind(b))


func _on_demolish_choice(choice: int, _text: String, b: Structure) -> void:
	if choice == 0 and is_instance_valid(b) and buildings.get(b.cell) == b:
		_demolish(b.cell)


# ---------- Hotbar and inventory ----------

const HOTBAR := ["hands", "spear", "axe", "pickaxe", "sword"]


func _slot_pressed(event: InputEvent) -> int:
	for i in HOTBAR.size():
		if event.is_action_pressed("slot_%d" % (i + 1)):
			return i
	return -1


## Picks a hotbar slot. Picking the slot already in hand puts it away.
func _on_hotbar_slot(i: int) -> void:
	var tool: String = HOTBAR[i]
	if not player.owns(tool):
		hud.toast("You don't have a %s yet. %s" % [tool, {
			"spear": "Craft one in the inventory (I).", "sword": "Forge one from iron at a forge.",
			"axe": "Make one at a workbench.", "pickaxe": "Make one at a workbench."}.get(tool, "")])
		return
	_equip(tool if player.equipped != tool else "hands")


func _equip(tool: String) -> void:
	if not player.equip(tool):
		return
	audio.play("ui", Vector3.INF, -8.0)
	if hud.is_inventory_open():
		_open_inventory()


func _hotbar_slots() -> Array:
	return [
		{"label": "Hands", "owned": true},
		{"label": _short(Gear.tier_name("spear", player.spear_tier), "Spear"), "owned": player.has_spear},
		{"label": "Axe", "owned": player.has_axe},
		{"label": "Pickaxe", "owned": player.has_pickaxe},
		{"label": _short(Gear.tier_name("sword", player.sword_tier), "Sword"), "owned": player.sword_tier >= 0},
	]


## "Steel spear" -> "Steel spear"; nothing yet -> the plain name.
static func _short(gear_name: String, fallback: String) -> String:
	return gear_name if gear_name != "" else fallback


func _open_inventory() -> void:
	if not hud.inventory_classic:
		# Phase 8B (GRAPHICS_PHASE_8B_INVENTORY_EQUIPMENT_INTERFACE.md): the
		# medieval inventory screen, from the same data and with the same
		# actions (_on_inventory_action) as the list below.
		hud.show_inventory_view(_inventory_model(), _on_inventory_action)
		return
	var supplies := []
	for item in ["wood", "stone", "berries", "raw_meat", "cooked_meat", "smoked_meat", "stew", "ore", "iron", "steel", "hide", "salve", "gold"]:
		var n: int = player.count(item)
		var row := {"name": str(ITEM_NAMES[item]).capitalize(), "detail": "× %d" % n, "dim": n == 0}
		if item in ["berries", "raw_meat", "cooked_meat", "smoked_meat", "stew"]:
			row.merge({"button": "Eat", "action": "eat:" + item, "enabled": n > 0})
		elif item == "salve":
			row.merge({"button": "Use", "action": "salve", "enabled": n > 0 and player.health < 100.0})
		supplies.append(row)

	var gear := []
	for i in HOTBAR.size():
		var tool: String = HOTBAR[i]
		if tool == "hands" or not player.owns(tool):
			continue
		var held: bool = player.equipped == tool
		var label := tool.capitalize()
		var stat := ""
		if tool == "spear" or tool == "sword":
			var tier: int = player.spear_tier if tool == "spear" else player.sword_tier
			label = Gear.tier_name(tool, tier)
			stat = Gear.stat_text(tool, tier) + " · "
		gear.append({"name": label,
			"detail": stat + ("in hand" if held else "key %d" % (i + 1)),
			"button": "Put away" if held else "Equip", "action": "equip:" + ("hands" if held else tool)})
	if player.armour:
		gear.append({"name": Gear.tier_name("armour", player.armour_tier),
			"detail": "%s · %s" % [Gear.stat_text("armour", player.armour_tier), "worn" if player.armour_on else "packed"],
			"button": "Take off" if player.armour_on else "Wear", "action": "armour"})
	if player.has_shield():   # Phase 12D
		gear.append({"name": Gear.tier_name("shield", player.shield_tier),
			"detail": "%s · %s" % [Gear.stat_text("shield", player.shield_tier), "on your arm" if player.shield_on_arm() else "on your back"]})
	if player.lantern:
		gear.append({"name": "Lantern", "detail": "lit" if player.lantern_on else "shuttered",
			"button": "Shutter" if player.lantern_on else "Light", "action": "lantern"})
	if player.torch_time > 0.0:
		gear.append({"name": "Torch", "detail": "%d s left" % int(player.torch_time)})
	if riding_horse != null:
		gear.append({"name": "Saddlebags", "detail": "%d / %d" % [riding_horse.load_count(), Horse.CAPACITY],
			"button": "Open", "action": "bags"})

	var crafting := []
	for what in ["campfire", "torch"]:
		var cost: Dictionary = RECIPES[what]
		var done: bool = what == "torch" and player.torch_time > 0.0
		crafting.append({"name": what.capitalize() + {"campfire": "  (C)", "torch": "  (R)"}[what],
			"detail": _items_text(cost), "button": "Craft", "action": "craft:" + what,
			"enabled": player.can_afford(cost) and not done, "dim": done})
	for r in Gear.recipes_for("hand"):
		var have: bool = _gear_tier(r["kind"]) >= int(r["tier"])
		crafting.append({"name": r["name"], "detail": _items_text(r["cost"]), "button": "Craft", "action": "make:" + str(r["id"]),
			"enabled": player.can_afford(r["cost"]) and not have, "dim": have})

	hud.show_inventory([
		[{"title": "Supplies", "rows": supplies}],
		[{"title": "Weapons and tools", "rows": gear}, {"title": "Crafting", "rows": crafting}],
	], _on_inventory_action)


# ---------- The storage screen (chest, saddlebags, vault) ----------

var _store_kind := ""
var _store_of: Node = null


## Your pack beside a chest, your horse's saddlebags or the vault, with drag
## and drop (hud_storage.gd). Every move goes through _store_move(), with the
## rules the old buttons had: the saddlebags' room, the vault's gold only and
## nothing moving during a purge.
func _open_storage(kind: String, of: Node) -> void:
	_store_kind = kind
	_store_of = of
	hud.show_storage(_storage_model(), _on_storage_action)


func _storage_model() -> Dictionary:
	var of = _store_of
	var pack := []
	for item in player.inventory:
		if player.count(item) > 0:
			pack.append({"id": item, "name": str(ITEM_NAMES.get(item, item)).capitalize(), "count": player.count(item)})
	var store := []
	var stored: Dictionary = of.items
	for item in stored:
		if int(stored[item]) > 0:
			store.append({"id": item, "name": str(ITEM_NAMES.get(item, item)).capitalize(), "count": int(stored[item])})
	var m := {"pack": pack, "store": store, "accepts": [], "buttons": [], "info": [], "locked": ""}
	match _store_kind:
		"chest":
			m.merge({"title": "Storage chest", "store_title": "In the chest", "store_short": "the chest", "store_icon": "saddlebag",
				"about": "Your soldiers at work fill your nearest chest; settlers eat from your chests each morning. A chest holds as much as you like."}, true)
			m["buttons"] = [{"label": "Store everything", "action": "store_all", "enabled": _carried() > 0},
				{"label": "Take everything", "action": "take_all", "enabled": not stored.is_empty()}]
		"bags":
			var horse: Horse = of
			m.merge({"title": "Your horse", "store_title": "Saddlebags", "store_short": "the saddlebags", "store_icon": "saddlebag",
				"capacity": "%d / %d" % [horse.load_count(), Horse.CAPACITY],
				"about": "Saddlebags hold up to %d things in all. Riding carries you almost twice as fast." % Horse.CAPACITY}, true)
			if riding_horse == null:
				m["buttons"].append({"label": "Ride", "action": "ride"})
			m["buttons"].append({"label": "Store everything", "action": "store_all", "enabled": horse.room() > 0 and _carried() > 0})
			m["buttons"].append({"label": "Take everything", "action": "take_all", "enabled": not horse.items.is_empty()})
		"vault":
			var gold := _vault_gold(of)
			var running := not purge.is_empty()
			var why := ""
			if running:
				why = "A purge is under way."
			elif gold < PURGE_MIN_GOLD:
				why = "Needs %d gold inside." % PURGE_MIN_GOLD
			elif purged_day == day:
				why = "Once a day. Come back tomorrow."
			m.merge({"title": "Treasure vault", "store_title": "In the vault", "store_short": "the vault", "store_icon": "gold",
				"accepts": ["gold"], "refuse": "The vault holds only gold.",
				"about": "Raiders smash through walls to reach the vault during a purge. More gold brings more waves."}, true)
			if running:
				m["locked"] = "Nothing moves in or out during a purge."
			m["buttons"] = [{"label": "Put in all gold", "action": "deposit", "enabled": player.count("gold") > 0 and not running},
				{"label": "Take all gold", "action": "withdraw", "enabled": gold > 0 and not running},
				{"label": "Start the purge", "action": "purge", "enabled": why == "", "why": why}]
			m["info"] = [{"name": "Start the purge", "value": why if why != "" else "%d waves of raiders" % _purge_waves(gold)},
				{"name": "If you hold them off", "value": "+%d gold, and spoils" % (gold / 2)},
				{"name": "If they reach it", "value": "they steal gold"}]
	return m


func _on_storage_action(action: String) -> void:
	var of = _store_of
	if of == null or not is_instance_valid(of):
		hud.close_inventory()
		return
	var parts := action.split(":")
	match _store_kind:
		"chest":
			match parts[0]:
				"store_all":
					if _mp_guest() and shared_world != null:
						for item in player.inventory.keys():
							if player.count(item) > 0:
								shared_world.request_chest(of, true, item, player.count(item))
					else:
						_chest_store(of)
						hud.toast("You put everything in the chest.")
				"take_all":
					if _mp_guest() and shared_world != null:
						for item in of.items.keys():
							shared_world.request_chest(of, false, item, int(of.items[item]))
					else:
						_chest_take(of)
						hud.toast("You take everything from the chest.")
		"bags":
			if parts[0] in ["ride", "store_all", "take_all"]:
				_on_horse_action(parts[0])   # the horse's own actions (it shows this screen again)
				return
		"vault":
			if parts[0] in ["deposit", "withdraw", "purge"]:
				_on_vault_action(parts[0])
				return
	if parts[0] == "move" and parts.size() == 4:
		_store_move(parts[1] == "in", parts[2], int(parts[3]))
	audio.play("ui", Vector3.INF, -8.0)
	_save_timer = SAVE_INTERVAL - 1.0
	if hud.is_inventory_open():
		hud.show_storage(_storage_model(), _on_storage_action)


## Moves `n` of an item between your pack and the open store (into it if
## `into`), by the store's own rules; says so when it can't move them all.
func _store_move(into: bool, item: String, n: int) -> void:
	var of = _store_of
	if not ITEM_NAMES.has(item) or n <= 0:
		return
	match _store_kind:
		"bags":
			var horse: Horse = of
			if into:
				var moved := _store_in_horse(horse, item, mini(n, player.count(item)))
				if moved < mini(n, player.count(item) + moved):
					hud.toast("The saddlebags are full (%d / %d)." % [horse.load_count(), Horse.CAPACITY])
			else:
				_take_from_horse(horse, item, n)
			return
		"vault":
			if item != "gold":
				hud.toast("The vault holds only gold.")
				return
			if not purge.is_empty():
				hud.toast("Not during the purge! Hold the vault.")
				return
	# A chest, or gold in the vault: any amount you have, either way.
	var b = of
	if _store_kind == "chest" and _mp_guest() and shared_world != null:
		shared_world.request_chest(b, into, item, n)   # MP4: the host's chest: its game moves it
		return
	if into:
		var moved := mini(n, player.count(item))
		if moved <= 0:
			return
		player.add_item(item, -moved)
		b.items[item] = int(b.items.get(item, 0)) + moved
	else:
		var moved := mini(n, int(b.items.get(item, 0)))
		if moved <= 0:
			return
		b.items[item] = int(b.items[item]) - moved
		if int(b.items[item]) <= 0:
			b.items.erase(item)
		player.add_item(item, moved)


## Phase 8B: what the inventory screen shows, all from the game's own data:
## the pack (player.inventory), the gear (player.gd, gear.gd), the crafting
## recipes (RECIPES, gear.gd), and each thing's facts as the game's own code
## has them (what eating it does in _eat_item(), what it is used for in the
## recipes and buildings). Every action is one _on_inventory_action() already
## handles. Nothing here changes anything.
const ITEM_CATEGORY := {"berries": "Food", "raw_meat": "Food", "cooked_meat": "Food", "smoked_meat": "Food", "stew": "Food",
	"bread": "Food", "wheat": "Food", "salve": "Medicine", "wood": "Material", "stone": "Material",
	"ore": "Material", "iron": "Material", "steel": "Material", "hide": "Material", "gold": "Treasure"}
## What each item is, in the game's own terms (the numbers are _eat_item()'s,
## _use_salve()'s and the station recipes').
const ITEM_ABOUT := {
	"berries": "Picked from berry bushes (not in winter). Eating: +8 hunger. Six make a healing salve at a workbench.",
	"raw_meat": "From wolves and hunting. Eating it raw: +12 hunger, but -8 sanity and 3 damage. Cook it at a campfire (E) or smoke it.",
	"cooked_meat": "Cooked at a campfire. Eating: +35 hunger, +3 sanity.",
	"smoked_meat": "Smoked at a smokehouse. The best food. Eating: +45 hunger, +5 sanity.",
	"stew": "Hearty stew of meat, wheat and berries, from a smokehouse (once unlocked). Eating: +55 hunger, +15 warmth, +5 sanity.",
	"bread": "Baked from 2 wheat at a smokehouse. Eating: +30 hunger, +2 sanity.",
	"wheat": "Harvested from your fields. Bake bread from 2 at a smokehouse; settlers eat it from your chests.",
	"salve": "Heals 30 health (Q). Made from 6 berries at a workbench.",
	"wood": "From trees: an axe in your hand gets 20 a hit.",
	"stone": "From rocks: a pickaxe gets 20 a hit.",
	"ore": "Iron ore, mined with a pickaxe. A forge smelts 2 into 1 iron.",
	"iron": "Smelted from iron ore at a forge.",
	"steel": "Folded from 2 iron at a forge.",
	"hide": "Wolf hide, from the wolves you kill.",
	"gold": "Mined from gold rocks with a pickaxe, and paid in settlers' taxes.",
}
const EAT_ORDER := ["stew", "smoked_meat", "cooked_meat", "bread", "berries", "raw_meat"]


func _inventory_model() -> Dictionary:
	# What each item is used for: the recipes and buildings that cost it.
	var uses := {}
	var add_use := func(cost: Dictionary, what: String) -> void:
		for item in cost:
			if not uses.has(item):
				uses[item] = []
			if not what in uses[item]:
				uses[item].append(what)
	for what in RECIPES:
		add_use.call(RECIPES[what], str(what).capitalize())
	for station in Structure.RECIPES:
		for r in Structure.RECIPES[station]:
			add_use.call(r["cost"], str(r["name"]))
	for kind in Gear.KINDS:
		if kind == "shield" and not Player.use_shields:
			continue
		for g in Gear.list_for(kind):
			add_use.call(g["cost"], str(g["name"]))
	for k in Structure.TYPES:
		add_use.call(Structure.TYPES[k].get("cost", {}), str(Structure.TYPES[k]["name"]))
	var pack := []
	for item in ["stew", "berries", "cooked_meat", "smoked_meat", "bread", "raw_meat", "wheat", "salve",
			"wood", "stone", "ore", "iron", "steel", "hide", "gold"]:
		var n: int = player.count(item)
		if n <= 0:
			continue
		var row := {"id": item, "name": str(ITEM_NAMES[item]).capitalize(), "count": n,
			"category": ITEM_CATEGORY[item], "about": ITEM_ABOUT[item], "uses": uses.get(item, [])}
		if item in EAT_ORDER:
			row.merge({"action": "eat:" + item, "action_label": "Eat"})
		elif item == "salve":
			row.merge({"action": "salve", "action_label": "Use", "enabled": player.health < 100.0,
				"why_not": "You're not hurt."})
		pack.append(row)
	# The hand: what you hold, and the five things you could (the hotbar).
	var tools := []
	for i in HOTBAR.size():
		var tool: String = HOTBAR[i]
		var held: bool = player.equipped == tool and player.owns(tool)
		var t := {"id": tool, "key": i + 1, "owned": player.owns(tool), "held": held,
			"name": tool.capitalize(), "stat": "", "about": ""}
		match tool:
			"hands":
				t["about"] = "Bare hands: punch, pick berries, carry."
			"spear", "sword":
				var tier: int = player.spear_tier if tool == "spear" else player.sword_tier
				if tier >= 0:
					t["name"] = Gear.tier_name(tool, tier)
					t["stat"] = "%d damage" % int(Gear.info(tool, tier)["damage"])
				t["about"] = "Long reach, slower strikes." if tool == "spear" else "Shorter reach, quicker strikes."
				t["detail"] = "Reach %d · a strike every %.2f s" % [int(Gear.reach(tool, tier)), Gear.cooldown(tool, tier)]   # (12D: per tier)
				t["tier"] = tier
			"axe":
				t["about"] = str(Structure.RECIPES["workbench"][0]["about"])
			"pickaxe":
				t["about"] = str(Structure.RECIPES["workbench"][1]["about"])
		if not t["owned"]:
			t["about"] = {"spear": "Craft one here, or forge a better one.", "sword": "Forge one from iron at a forge.",
				"axe": "Make one at a workbench.", "pickaxe": "Make one at a workbench."}.get(tool, "")
		t["action"] = "equip:" + ("hands" if held else tool)
		t["action_label"] = "Put away" if held else "Take in hand"
		tools.append(t)
	var equipment := {}
	if player.armour:
		var g := Gear.info("armour", player.armour_tier)
		equipment["armour"] = {"id": "armour", "name": Gear.tier_name("armour", player.armour_tier),
			"stat": "Stops %d%% of every bite" % int(round(float(g["reduce"]) * 100.0)),
			"detail": ("Keeps out %d%% of the cold" % int(round(float(g["warmth"]) * 100.0))) if float(g["warmth"]) > 0.0 else "No help against the cold",
			"worn": player.armour_on, "action": "armour", "action_label": "Take off" if player.armour_on else "Wear",
			"about": "Worn: every bite takes less from you." if player.armour_on else "Packed away: it protects nothing."}
	if player.has_shield():   # Phase 12D
		var sh := Gear.info("shield", player.shield_tier)
		equipment["shield"] = {"id": "shield", "name": Gear.tier_name("shield", player.shield_tier),
			"stat": "Blocks for %d stamina" % int(round(BLOCK_COST * (1.0 - float(sh["block"])))),
			"detail": "Covers %d° each side when you block" % int(round(rad_to_deg(acos(float(sh["arc"]))))),
			"worn": player.shield_on_arm(),
			"about": ("On your arm: hold the right mouse button to block behind it." if player.shield_on_arm()
				else "On your back: it goes on your arm when you hold a spear or a sword (and no torch).")}
	if player.lantern:
		equipment["lantern"] = {"id": "lantern", "name": "Lantern", "stat": "Lit" if player.lantern_on else "Shuttered",
			"lit": player.lantern_on, "action": "lantern", "action_label": "Shutter" if player.lantern_on else "Light",
			"about": "A light that never runs out: while it is lit, the dark doesn't wear on your sanity."}
	if player.torch_time > 0.0:
		equipment["torch"] = {"id": "torch", "name": "Torch", "stat": "%d s of light left" % int(player.torch_time),
			"about": "While it burns, the cold bites less and the dark doesn't wear on your sanity."}
	if riding_horse != null:
		equipment["mount"] = {"id": "saddlebag", "name": "Saddlebags", "stat": "%d / %d" % [riding_horse.load_count(), Horse.CAPACITY],
			"action": "bags", "action_label": "Open", "about": "Your horse's saddlebags."}
	# What you can make here, by hand.
	var crafting := []
	for what in ["campfire", "torch"]:
		var cost: Dictionary = RECIPES[what]
		var done: bool = what == "torch" and player.torch_time > 0.0
		crafting.append({"id": "fire" if what == "campfire" else "torch", "name": what.capitalize(), "key": {"campfire": "C", "torch": "R"}[what],
			"cost": cost, "action": "craft:" + what, "enabled": player.can_afford(cost) and not done, "done": done,
			"about": {"campfire": "Warmth, light and cooking. You wake at your last campfire.", "torch": "Light for 180 s."}[what]})
	for r in Gear.recipes_for("hand"):
		var have: bool = _gear_tier(r["kind"]) >= int(r["tier"])
		crafting.append({"id": str(r["kind"]), "name": str(r["name"]), "cost": r["cost"], "action": "make:" + str(r["id"]),
			"enabled": player.can_afford(r["cost"]) and not have, "done": have, "about": str(r["about"])})
	return {"pack": pack, "tools": tools, "equipment": equipment, "crafting": crafting, "have": player.inventory.duplicate()}


## Phase 8C (GRAPHICS_PHASE_8C_CHARACTER_PROGRESSION_INTERFACE.md): the
## character screen (K): your survivor in 3D, the attributes the game has (each
## from the player's own functions: attack_damage(), armour_reduction()...),
## the gear (the same equipment data as the inventory) and the survival record
## the game keeps. Last Light has no levels, experience or skill points, so none
## are shown. With ?characterUI=0 there is no character screen, as before.
func _open_character() -> void:
	if hud.character_classic or not started:
		return
	hud.show_character(_character_model(), _on_inventory_action, player)


func _character_model() -> Dictionary:
	var inv := _inventory_model()
	var held := {}
	for t in inv["tools"]:
		if t["held"]:
			held = t
	if held.is_empty():
		held = inv["tools"][0]
	var tile := float(World.TILE)
	var walk := Player.SPEED / tile
	var vitals := [
		{"id": "health", "name": "Health", "value": player.health, "max": 100.0,
			"tip": "At 0 you die. It returns slowly (0.4 a second) while you are fed (hunger over 50), warm (over 30) and sane (over 20); a healing salve gives 30 at once."},
		{"id": "stamina", "name": "Stamina", "value": player.stamina, "max": Player.MAX_STAMINA,
			"tip": "Sprinting costs %d a second, each attack %d. It comes back after a moment's rest: %d a second standing, %d walking, half that when hungry." % [int(Player.SPRINT_COST), int(Player.SWING_COST), 22, 12]},
		{"id": "hunger", "name": "Hunger", "value": player.hunger, "max": 100.0,
			"tip": "Eat to keep it up. Below 20 stamina recovers at half speed; at 0 you starve."},
		{"id": "warmth", "name": "Warmth", "value": player.warmth, "max": 100.0,
			"tip": "Fires, a torch and armour keep you warm. At 0 the cold hurts you."},
		{"id": "sanity", "name": "Sanity", "value": player.sanity, "max": 100.0,
			"tip": "Darkness wears it down at night; light restores it. At 0 madness hurts you."},
	]
	var held_name := str(held["name"]) if held["id"] != "hands" else "bare hands"
	var stats := [
		{"id": str(held["id"]), "name": "Attack", "value": "%d damage" % player.attack_damage(), "detail": "with %s" % held_name.to_lower(),
			"tip": "The damage of each strike with what is in your hand (1–5 to change)."},
		{"id": "spear", "name": "Reach", "value": "%.1f m" % (player.attack_reach() / tile), "detail": "how far a strike lands",
			"tip": "A spear reaches furthest, a sword less, bare hands and tools least."},
		{"id": "sword", "name": "Strikes", "value": "every %.2f s" % player.attack_cooldown(), "detail": "the time between strikes",
			"tip": "A sword strikes quickest."},
		{"id": "cuirass", "name": "Defence", "value": ("%d%% of each bite" % int(round(player.armour_reduction() * 100.0))) if player.wearing_armour() else "none",
			"detail": Gear.tier_name("armour", player.armour_tier) + (" worn" if player.wearing_armour() else " packed") if player.armour else "no armour",
			"tip": "The share of each bite your worn armour stops."},
		{"id": "fire", "name": "Against the cold", "value": ("%d%%" % int(round(player.armour_warmth() * 100.0))) if player.armour_warmth() > 0.0 else "none",
			"detail": "from your armour", "tip": "How much your worn armour slows the cold (hide and gilded armour help)."},
		{"id": "stamina", "name": "Speed", "value": "%.1f m/s" % walk,
			"detail": "sprinting %.1f · riding %.1f" % [walk * Player.SPRINT, walk * Player.RIDE_SPEED],
			"tip": "Walking speed; Shift sprints (×%.1f, using stamina); a horse carries you ×%.1f." % [Player.SPRINT, Player.RIDE_SPEED]},
	]
	# The survival record: what the game keeps about this survivor and island.
	var days := day - life_start_day
	var best := api.local_best(seed_value)
	var ranks := {}
	var ranked := 0
	for so in soldiers:
		if so.rank() > 0:   # Veteran, Elite or Hero (soldier.gd RANKS)
			ranks[so.rank_name()] = int(ranks.get(so.rank_name(), 0)) + 1
			ranked += 1
	var rank_text := PackedStringArray()
	for r in ranks:
		rank_text.append("%d %s" % [ranks[r], str(r).to_lower()])
	var record := [
		{"id": "fire", "name": "This life", "value": "%d day%s" % [days, "" if days == 1 else "s"], "tip": "Full days this survivor has lived (since day %d)." % life_start_day},
		{"id": "health", "name": "Longest life here", "value": ("%d day%s" % [best, "" if best == 1 else "s"]) if best >= 0 else "—", "tip": "Your longest life on this island (kept on this device)."},
		{"id": "sanity", "name": "Day", "value": "%d · %s" % [day, world.season.capitalize()], "tip": "The island's day and season."},
		{"id": "lantern", "name": "Places found", "value": "%d of %d" % [poi_found.size(), world.pois.size()], "tip": "Ruins, wrecks, caves, shrines and lighthouses you have discovered."},
		{"id": "sword", "name": "Raider camps", "value": "%d found · %d cleared" % [camps_found.size(), camps_cleared.size()], "tip": "Raider camps you have seen, and cleared."},
		{"id": "armour", "name": "Army", "value": "%d / %d" % [soldiers.size(), _army_capacity()],
			"detail": ("%d ranked" % ranked) if ranked > 0 else "",
			"tip": "Soldiers earn ranks by their kills: Veteran at 3, Elite at 8, Hero at 15.%s" % (("\nNow: " + ", ".join(rank_text) + ".") if not rank_text.is_empty() else "")},
		{"id": "bread", "name": "Village", "value": "%d settler%s" % [settlers.size(), "" if settlers.size() == 1 else "s"], "tip": "Settlers live in your cottages, eat from your chests and pay gold."},
	]
	return {"name": api.player_name if api.player_name != "" else "Wanderer", "subtitle": "A survivor on %s" % island_name,
		"vitals": vitals, "stats": stats, "tools": inv["tools"], "equipment": inv["equipment"], "held": held,
		"record": record, "progression": _progression_model() if use_progression else {},
		"journal": _journal_model() if use_objectives else {},
		"quests": _quests_model() if use_quests else {},
		"unlocks": _catalogue_model() if use_unlockables else {},
		"rewards": _rewards_model() if use_rewards and started else {}}


func _on_inventory_action(action: String) -> void:
	var parts := action.split(":")
	match parts[0]:
		"learn":   # Phase 12A: the Progression page's confirmed request
			if parts.size() > 1:
				_learn_skill(parts[1])
			return
		"claim":   # Phase 12B: a reward claimed in the Journal ("claim:obj:<id>" or "claim:ms:<id>"; 12C: "claim:quest:<id>")
			if parts.size() > 2:
				_claim_reward(parts[1] + ":" + parts[2])
			return
		"unlock_seen":   # Phase 12D: a new entry looked at in the Catalogue
			if parts.size() > 1 and use_unlockables and unlocks.new.has(parts[1]):
				unlocks.mark_seen(parts[1])
				_save_timer = SAVE_INTERVAL - 1.0
			return
		"quest_abandon":   # Phase 12C: from the Quest log
			if parts.size() > 1:
				_quest_abandon(parts[1])
			return
		"quest_brief":   # Phase 16A: a chapter's briefing, from the Quest log
			if parts.size() > 1:
				_story_briefing(parts[1])
			return
		"story_book":   # Phase 16A: the island's story so far
			_story_book()
			return
		"quest_track":
			if parts.size() > 1 and use_quests and quests.active.has(parts[1]) and Quests.quest(parts[1])["kind"] == "side":
				quests.tracked = parts[1]
				_quest_markers_changed()
				hud.refresh_character(_character_model())
			return
		"eat":
			_eat_item(parts[1])
		"salve":
			_use_salve()
		"equip":
			_equip(parts[1])
		"armour":
			player.armour_on = not player.armour_on
			hud.toast("You put on your armour." if player.armour_on else "You take off your armour.")
		"lantern":
			player.lantern_on = not player.lantern_on
			hud.toast("You light the lantern." if player.lantern_on else "You shutter the lantern.")
		"craft":
			if parts[1] == "campfire":
				hud.close_inventory()  # see where it goes
			_craft(parts[1])
		"make":
			_make_gear(parts[2], int(parts[3]))
		"bags":
			if riding_horse != null:
				_open_horse(riding_horse)
				return
		"character":   # Phase 8C: from the inventory to the character screen
			_open_character()
			return
		"inventory":   # and back
			_open_inventory()
			return
	if hud.is_inventory_open():
		_open_inventory()


func _building_hint(b: Structure) -> String:
	if b.build_to > 0 and use_upgrades:
		return "E: help build the %s (%d s of work left)" % [Upgrades.level_name(b.kind, b.build_to).to_lower(), ceili(b.build_left)]
	var damaged: bool = b.hp < b.full_hp() - 1.0
	match b.kind:
		"chest":
			return "E: open the chest"
		"tent":
			return "E: sleep until morning" if is_night() else "E: rest at your tent"
		"barracks":
			return "E: recruit soldiers (%d / %d)" % [soldiers.size(), _army_capacity()]
		"workbench", "forge", "smokehouse":
			return "E: use the %s" % b.display_name().to_lower()
		"vault":
			return "E: treasure vault (%d gold)" % _vault_gold(b)
		"field":
			if b.is_ripe():
				return "E: harvest the wheat"
			return "Wheat: %d%% grown%s" % [int(b.growth * 100.0), " (nothing grows in winter)" if world.season == "winter" else ""]
		"house":
			return "E: your village (%d settlers)" % settlers.size()
		"archer_tower":
			if b.enterable and _room_in != b:
				return "The door is by the lantern: walk in, and up the ladder to the lookout"   # Phase 14B
	if damaged:
		return "E: repair the %s (%d%%)" % [b.display_name().to_lower(), int(100.0 * b.hp / b.full_hp())]
	return ""


func _use_building(b: Structure) -> void:
	if b.build_to > 0 and use_upgrades:
		_help_build(b)   # Phase 14C: the work on its upgrade
		return
	match b.kind:
		"field":
			if _mp_guest():
				# MP4: the host's wheat is the host's settlement's (its farmers bring it in);
				# a guest harvesting it here would make wheat the host's game never lost.
				hud.toast("This is the host's field: their settlers bring the harvest in.")
				return
			if b.is_ripe():
				_harvest_field(b, true)
			else:
				hud.toast("The wheat is %d%% grown. Farmers and settlers make it grow faster." % int(b.growth * 100.0))
			return
		"house":
			_open_village()
			return
		"vault":
			_open_vault(b)
			return
		"dock":
			_open_dock(b)
			return
		"chest":
			_open_chest(b)
			return
		"tent":
			home = b.door_pos()   # (Phase 14B: you wake at its door; its own tile, as before, when it's one tile)
			if is_night():
				hud.open_dialog("Sleep until morning?",
					"You crawl into your tent. Your soldiers keep watch.",
					PackedStringArray(["Sleep", "Stay up"]), _on_sleep_choice)
			else:
				hud.toast("Your tent. You'll wake here if you fall. Come back at night to sleep.")
			return
		"barracks":
			_open_barracks()
			return
		"workbench", "forge", "smokehouse":
			_station_b = b   # (Phase 14E: where the work shows)
			_open_station(b.kind)
			return
	var max_hp := b.full_hp()
	if b.hp >= max_hp - 1.0:
		hud.toast("The %s is in good shape." % b.display_name().to_lower())
		return
	var material := "stone" if b.kind == "stone_wall" else "wood"
	if player.count(material) < 1:
		hud.toast("Repairs need 1 %s." % material)
		return
	if mp6():
		shared_building.request_repair(b)   # MP6: the room patches it up for everyone (and charges you)
		return
	player.add_item(material, -1)
	b.repair(max_hp * (0.4 + player.mod("mender")))   # Phase 12A: Mender
	hud.toast("You patch up the %s." % b.display_name().to_lower())


func _on_sleep_choice(choice: int, _text: String) -> void:
	if choice != 0:
		return
	clock = DAY_LENGTH - 0.01  # dawn arrives on the next frame
	player.warmth = 100.0
	player.sanity = minf(player.sanity + 20.0, 100.0)
	player.hunger = maxf(player.hunger - 15.0, 0.0)
	for wolf in wolves:
		wolf.queue_free()
	wolves.clear()
	_camp_guards.clear()
	hud.toast("You sleep through the night.")


func _open_chest(b: Structure) -> void:
	if _mp_guest() and hud.inventory_classic:
		hud.toast("Open the chest with the storage screen (the classic inventory can't reach the host's chests).")
		return
	if not hud.inventory_classic:
		_open_storage("chest", b)   # the storage screen: drag and drop
		return
	var stored: String = _items_text(b.items) if not b.items.is_empty() else "nothing"
	hud.open_dialog("Storage chest", "In the chest: %s." % stored,
		PackedStringArray(["Store everything", "Take everything", "Close"]), _on_chest_choice.bind(b))


func _on_chest_choice(choice: int, _text: String, b: Structure) -> void:
	if not is_instance_valid(b):
		return
	if choice == 0:
		_chest_store(b)
		hud.toast("You put everything in the chest.")
	elif choice == 1:
		_chest_take(b)
		hud.toast("You take everything from the chest.")
	_save_timer = SAVE_INTERVAL - 1.0


func _chest_store(b: Structure) -> void:
	for item in player.inventory:
		var n: int = player.count(item)
		if n > 0:
			b.items[item] = int(b.items.get(item, 0)) + n
			player.inventory[item] = 0


func _chest_take(b: Structure) -> void:
	for item in b.items:
		if ITEM_NAMES.has(item):
			player.add_item(item, int(b.items[item]))
	b.items = {}


# ---------- Treasure vault and the purge ----------

func _vault_gold(b: Structure) -> int:
	return int(b.items.get("gold", 0))


## The vault: put gold in or take it out, and start a purge once it holds enough.
func _open_vault(b: Structure) -> void:
	if _mp_guest():
		# MP5+: the host's vault: its gold stays the host's, but anyone in the party can call the raiders on.
		hud.open_dialog("The host's treasure vault", "Its gold is the host's. Start the purge? Raiders will come for it in waves, and the whole party can hold them off.",
			PackedStringArray(["Start the purge", "Not now"]), func(choice, _t):
				if choice == 0 and shared_world != null:
					shared_world.request_purge(b))
		return
	_vault_open = b
	if not hud.inventory_classic:
		_open_storage("vault", b)
		return
	var gold := _vault_gold(b)
	var running := not purge.is_empty()
	var why := ""
	if running:
		why = "A purge is under way."
	elif gold < PURGE_MIN_GOLD:
		why = "Needs %d gold inside." % PURGE_MIN_GOLD
	elif purged_day == day:
		why = "Once a day. Come back tomorrow."
	var waves := _purge_waves(gold)
	var rows := [
		{"name": "Gold in the vault", "detail": "%d" % gold},
		{"name": "Put in your gold", "detail": "you carry %d" % player.count("gold"), "button": "Deposit",
			"action": "deposit", "enabled": player.count("gold") > 0 and not running},
		{"name": "Take the gold out", "detail": "", "button": "Withdraw", "action": "withdraw", "enabled": gold > 0 and not running},
	]
	var purge_rows := [
		{"name": "Start the purge", "detail": why if why != "" else "%d waves of raiders" % waves, "button": "Start",
			"action": "purge", "enabled": why == ""},
		{"name": "If you hold them off", "detail": "+%d gold, and spoils" % (gold / 2)},
		{"name": "If they reach it", "detail": "they steal gold"},
	]
	hud.show_panel("Treasure vault", "Raiders smash through walls to reach the vault during a purge. More gold brings more waves.   Esc to close",
		[[{"title": "Gold", "rows": rows}], [{"title": "The purge", "rows": purge_rows}]], _on_vault_action)


func _on_vault_action(action: String) -> void:
	var b = _vault_open
	if b == null or not is_instance_valid(b):
		hud.close_inventory()
		return
	match action:
		"deposit":
			b.items["gold"] = _vault_gold(b) + player.count("gold")
			player.inventory["gold"] = 0
			audio.play("craft")
		"withdraw":
			player.add_item("gold", _vault_gold(b))
			b.items.erase("gold")
		"purge":
			hud.close_inventory()
			_start_purge(b)
			return
	_save_timer = SAVE_INTERVAL - 1.0
	_open_vault(b)


## How many waves a purge brings for this much gold.
static func _purge_waves(gold: int) -> int:
	return clampi(3 + (gold - PURGE_MIN_GOLD) / 75, 3, 6)


func _start_purge(b: Structure) -> bool:
	var gold := _vault_gold(b)
	if not purge.is_empty() or gold < PURGE_MIN_GOLD or purged_day == day:
		return false
	purged_day = day
	purge = {"vault": b, "wave": 0, "waves": _purge_waves(gold), "stake": gold, "stolen": 0, "timer": 8.0,
		"from": Vector2.from_angle(rng.randf() * TAU)}
	hud.toast("The purge begins! Raiders are gathering. Defend the vault: %d waves." % purge["waves"])
	if shared_combat != null and shared_combat.is_host():
		shared_combat.news("purge", "", int(purge["waves"]))   # MP5+: the whole party hears it
	audio.play("wolf_howl", world.to_3d(b.pos), 2.0, 0.0)
	_save_timer = SAVE_INTERVAL - 1.0
	return true


func _purge_side(v: Vector2) -> String:
	var names := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	return names[int(round(v.angle() / (TAU / 8.0))) % 8]


func _spawn_purge_wave() -> void:
	var b: Structure = purge["vault"]
	purge["wave"] = int(purge["wave"]) + 1
	var wave: int = purge["wave"]
	var last: bool = wave == int(purge["waves"])
	# Each wave comes from a new side, bigger than the last; chiefs lead the final one.
	var from: Vector2 = (purge["from"] as Vector2).rotated(wave * 2.1)
	var muster := world.random_walkable_near(b.pos + from * 470.0, 4.0, 80.0, rng)
	if muster == Vector2.INF:
		muster = world.random_walkable_near(b.pos, 360.0, 520.0, rng)
	var count := mini(3 + wave * 2 + int(purge["stake"]) / 60, 16)
	var chiefs := (1 + int(purge["stake"]) / 120) if last else (1 if wave >= 3 else 0)
	var made := 0
	for k in count:
		var spot := world.random_walkable_near(muster, 4.0, 60.0, rng) if muster != Vector2.INF else Vector2.INF
		if spot == Vector2.INF:
			continue
		var r := _spawn_raider("raider_chief" if k < chiefs else "raider", spot)
		r.purge = true
		made += 1
	hud.toast("Wave %d of %d: %d raiders from the %s!" % [wave, purge["waves"], made, _purge_side(from)])
	if shared_combat != null and shared_combat.is_host():
		shared_combat.news("wave", _purge_side(from), wave, int(purge["waves"]))
	audio.play("wolf_howl", world.to_3d(muster if muster != Vector2.INF else b.pos), 1.0, 0.0)


func _purge_raiders() -> Array:
	return wolves.filter(func(w): return w.is_raider() and w.purge)


## Runs the purge: waits, sends waves, and ends it when the last falls or the vault is empty.
func _tick_purge(delta: float) -> void:
	if purge.is_empty():
		hud.set_banner("")
		return
	var vault_ref = purge["vault"]
	if not is_instance_valid(vault_ref) or buildings.get((vault_ref as Structure).cell) != vault_ref:
		_end_purge(false, "The vault is gone. The raiders scatter with what they can carry.")
		return
	var b: Structure = vault_ref
	var left := _purge_raiders().size()
	# Stragglers who can't find a way in give up after a while.
	purge["wave_time"] = float(purge.get("wave_time", 0.0)) + delta
	if left > 0 and float(purge["wave_time"]) > PURGE_WAVE_GIVE_UP:
		for r in _purge_raiders():
			wolves.erase(r)
			r.queue_free()
		hud.toast("The rest of the wave loses heart and flees.")
		left = 0
	if left == 0:
		if int(purge["wave"]) >= int(purge["waves"]):
			_end_purge(true)
			return
		purge["timer"] = float(purge["timer"]) - delta
		if float(purge["timer"]) <= 0.0:
			_spawn_purge_wave()
			purge["wave_time"] = 0.0
			purge["timer"] = 12.0  # a breather before the next wave
	hud.set_banner("PURGE  ·  wave %d of %d  ·  %d raiders  ·  vault %d gold" % [
		maxi(int(purge["wave"]), 1), purge["waves"], left, _vault_gold(b)] if int(purge["wave"]) > 0 or left > 0
		else "PURGE  ·  raiders gather…  %ds  ·  vault %d gold" % [ceili(float(purge["timer"])), _vault_gold(b)])


## A raider at the vault grabs gold. If they empty it, the purge is lost.
func _purge_steal(r) -> void:
	var b: Structure = purge["vault"]
	var take := mini(PURGE_STEAL, _vault_gold(b))
	if take > 0:
		b.items["gold"] = _vault_gold(b) - take
		purge["stolen"] = int(purge["stolen"]) + take
		audio.play("hit", b.position, -4.0)
	if _vault_gold(b) <= 0:
		_end_purge(false, "The raiders emptied the vault and escape with %d gold." % purge["stolen"])


func _end_purge(won: bool, why: String = "") -> void:
	if shared_combat != null and shared_combat.is_host():
		shared_combat.news("purge_end", "won" if won else (why if why != "" else "The purge is over."))
	var b = purge.get("vault")
	var waves: int = purge.get("waves", 3)
	for r in _purge_raiders():
		wolves.erase(r)
		r.queue_free()
	if won and is_instance_valid(b):
		var bonus := int(purge["stake"]) / 2
		b.items["gold"] = _vault_gold(b) + bonus
		var spoils := {"iron": 4 * waves, "steel": waves, "hide": 2 * waves}
		for item in spoils:
			player.add_item(item, int(spoils[item]))
		audio.play("discover")
		hud.toast("The purge is over: you held the vault! +%d gold in the vault, and spoils: %s." % [bonus, _items_text(spoils)])
	else:
		hud.toast(why if why != "" else "The purge is over.")
	purge = {}
	hud.set_banner("")
	_save_timer = SAVE_INTERVAL - 1.0


# ---------- Defences ----------

## The nearest living wolf or raider within `radius` of `at`, or null.
func _nearest_enemy(at: Vector2, radius: float) -> Wolf:
	var best: Wolf = null
	var best_d := radius
	for w in wolves:
		if not w.dead:
			var d: float = w.pos.distance_to(at)
			if d < best_d:
				best_d = d
				best = w
	return best


## Archer towers shoot, spike traps stab, and oil gates scald.
func _tick_defences(delta: float) -> void:
	for b in _defences:
		b.cooldown = maxf(b.cooldown - delta, 0.0)
		if b.cooldown > 0.0 or wolves.is_empty():
			continue
		match b.kind:
			"archer_tower":
				var foe := _nearest_enemy(b.pos, Structure.TOWER_RANGE * _up(b, Upgrades.REACH, 1.0))
				if foe != null:
					b.cooldown = Structure.TOWER_COOLDOWN
					b.shoot(foe.position + Vector3(0, 0.6, 0))
					_defence_hit(foe, int(_up(b, Upgrades.TOWER_HIT, Structure.TOWER_DAMAGE)), "Your archer tower brings down")
			"spike_trap":
				var foe := _nearest_enemy(b.pos, 11.0)
				if foe != null:
					b.cooldown = Structure.TRAP_COOLDOWN
					audio.play("hit", b.position, -6.0)
					_defence_hit(foe, int(_up(b, Upgrades.TRAP_HIT, Structure.TRAP_DAMAGE)), "Your spike trap brings down")
			"oil_gate":
				if _nearest_enemy(b.pos, Structure.OIL_RANGE) != null:
					b.cooldown = Structure.OIL_COOLDOWN
					b.pour()
					audio.play("hurt", b.position, -8.0)
					for w in wolves.duplicate():
						if not w.dead and w.pos.distance_to(b.pos) < Structure.OIL_RANGE:
							_defence_hit(w, int(_up(b, Upgrades.OIL_HIT, Structure.OIL_DAMAGE)), "Boiling oil brings down")


func _defence_hit(foe: Wolf, amount: int, by: String) -> void:
	Wolf.net_source = 3 if by.begins_with("Boiling") else 2   # (MP5)
	foe.hurt(amount, foe.pos - foe.facing)
	if foe.hp <= 0 and wolves.has(foe):
		_kill_wolf(foe, true, by)


# ---------- Soldiers at work ----------

func _count_job(job: String) -> int:
	return soldiers.filter(func(so): return so.mode == "work" and so.job == job).size()


func _idle_soldiers() -> Array:
	return soldiers.filter(func(so): return not so.dead and so.mode != "work" and so.kind != "centurion")


func _barracks_near(at: Vector2) -> Structure:
	return _nearest(buildings.values().filter(func(b): return b.kind == "barracks"), at, 99999.0) as Structure


## Legionaries go to work first, then whoever is nearest the barracks.
func _better_worker(a: Soldier, b: Soldier, at: Vector2) -> bool:
	if (a.kind == "legionary") != (b.kind == "legionary"):
		return a.kind == "legionary"
	return a.pos.distance_to(at) < b.pos.distance_to(at)


## Somewhere to work near `from`: [where to stand, what to work on], or [].
## Each tree, rock or field gets one worker.
func _find_work(job: String, from: Vector2) -> Array:
	var taken := {}
	for so in soldiers:
		if so.mode == "work":
			taken[so.work_at] = true
	if job == "farm":
		var best: Structure = null
		var best_d := WORK_RADIUS * 1.5
		for f in _fields:
			var d: float = f.pos.distance_to(from)
			if d < best_d and not taken.has(f.pos):
				best_d = d
				best = f
		return [best.pos + Vector2(0, 5), best.pos] if best != null else []
	var want := "tree" if job == "wood" else "rock"
	var c0 := world.cell_of(from)
	var r := int(WORK_RADIUS / World.TILE)
	var best_at := Vector2.INF
	var best_stand := Vector2.INF
	var best_r := float(r)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var dist := Vector2(dx, dy).length()
			if dist >= best_r:
				continue
			var c := c0 + Vector2i(dx, dy)
			if world.prop_type(c) != want:
				continue
			var at := world.cell_center(c)
			if taken.has(at):
				continue
			for side in [Vector2(0, 1), Vector2(1, 0), Vector2(-1, 0), Vector2(0, -1)]:
				var stand: Vector2 = at + side * 13.0
				if world.is_walkable(stand):
					best_r = dist
					best_at = at
					best_stand = stand
					break
	return [best_stand, best_at] if best_at != Vector2.INF else []


## Puts one more soldier to work at `job` (n > 0), or calls one back (n < 0).
func _set_job(job: String, n: int) -> bool:
	if not JOBS.has(job):
		return false
	if n < 0:
		var workers := soldiers.filter(func(so): return so.mode == "work" and so.job == job)
		if workers.is_empty():
			return false
		var back: Soldier = workers[-1]
		back.mode = army_mode
		back.job = ""
		back.guard_point = player.pos
		_reassign_slots()
		_save_timer = SAVE_INTERVAL - 1.0
		return true
	var barracks := _barracks_near(player.pos)
	if barracks == null:
		hud.toast("Build a barracks first.")
		return false
	var idle := _idle_soldiers()
	if idle.is_empty():
		hud.toast("No idle soldiers. Recruit more, or call some back from other jobs.")
		return false
	# Legionaries first, then whoever is nearest the barracks.
	idle.sort_custom(_better_worker.bind(barracks.pos))
	var site := _find_work(job, barracks.pos)
	if site.is_empty():
		hud.toast({"wood": "No free trees near your barracks.", "stone": "No free rocks near your barracks.",
			"farm": "Every field near your barracks has a farmer. Build more fields (B, then Tab)."}[job])
		return false
	var s: Soldier = idle[0]
	s.mode = "work"
	s.job = job
	s.guard_point = site[0]
	s.work_at = site[1]
	selected.erase(s)
	s.set_selected(false)
	_reassign_slots()
	hud.toast("%s goes to work as a %s." % [s.soldier_name, JOBS[job]["one"]])
	_save_timer = SAVE_INTERVAL - 1.0
	return true


## A stroke of the axe, pick or hoe.
func _work_stroke(s: Soldier) -> void:
	var lost := false
	match s.job:
		"wood", "stone":
			lost = world.prop_type(world.cell_of(s.work_at)) != ("tree" if s.job == "wood" else "rock")
			if not lost:
				_store_produce(JOBS[s.job]["gives"], s.pos)
		"farm":
			var f: Structure = buildings.get(world.cell_of(s.work_at))
			lost = f == null or f.kind != "field"
			if not lost:
				if f.is_ripe():
					_harvest_field(f, false)
				elif world.season != "winter":
					f.set_growth(f.growth + FARMER_TEND / Structure.GROW_TIME)
	if lost:
		# The tree was felled or the field taken up: find another, or come back.
		var site := _find_work(s.job, s.pos)
		if site.is_empty():
			hud.toast("%s has no more work as a %s and rejoins the army." % [s.soldier_name, JOBS[s.job]["one"]])
			s.mode = army_mode
			s.job = ""
			s.guard_point = player.pos
			_reassign_slots()
		else:
			s.guard_point = site[0]
			s.work_at = site[1]


## Puts what workers make into the chest nearest them, or your pack if you have no chest.
func _store_produce(items: Dictionary, near: Vector2) -> void:
	var chest: Structure = _nearest(buildings.values().filter(func(b): return b.kind == "chest"), near, 900.0)
	for item in items:
		if chest != null:
			chest.items[item] = int(chest.items.get(item, 0)) + int(items[item])
		else:
			player.add_item(item, int(items[item]))


# ---------- Farms and the village ----------

func _harvest_field(f: Structure, by_you: bool) -> void:
	if not f.is_ripe():
		return
	f.set_growth(0.0)
	if by_you:
		player.add_item("wheat", _field_wheat(f))
		audio.play("pick", f.position, -4.0)
		hud.toast("You harvest %d wheat and sow the field again. Bake bread at a smokehouse." % _field_wheat(f))
		_xp("gathering", Progression.XP_HARVEST_FIELD)
		_obj_event("harvest", "", 1)
	else:
		_store_produce({"wheat": _field_wheat(f)}, f.pos)
	_save_timer = SAVE_INTERVAL - 1.0


## Fields grow; settlers wander, tend the wheat and hide from danger.
func _tick_village(delta: float) -> void:
	var growing := world.season != "winter"
	if growing:
		for f in _fields:
			if not f.is_ripe():
				f.set_growth(f.growth + delta / Structure.GROW_TIME)
	if settlers.is_empty():
		return
	_village_timer -= delta
	if _village_timer <= 0.0:
		_village_timer = 3.0
		_village_spots = []
		for b in buildings.values():
			if b.kind in ["field", "house", "chest", "smokehouse"]:
				_village_spots.append(b.door_pos())   # (Phase 14B: a room's door; the others' own tile, as before)
			if b.kind == "field":
				_village_spots.append(b.pos)  # fields count twice: that's where the work is
		if Settler.use_routines:
			_village_places = _routine_places()
	var field_spots := _fields.map(func(f): return f.pos)
	var day_t := clock / DAY_LENGTH if Settler.use_routines else -1.0
	for st in settlers:
		var st_delta := delta
		if ai_optimization and not st.dead and st.pos.distance_to(player.pos) > AI_FAR:
			st_delta = _far_step(st, delta)
			if st_delta < 0.0:
				continue   # (Phase 10F: far from you, its turn comes soon, with this time)
		ai_ticked += 1
		var foe := _nearest_enemy(st.pos, Settler.DANGER)
		st.tick(st_delta, foe.pos if foe != null else Vector2.INF, _village_spots, field_spots, day_t, _village_places)
		if st.tending:
			var f: Structure = _nearest(_fields, st.pos, 14.0)
			if f != null:
				if f.is_ripe():
					_harvest_field(f, false)
				elif growing:
					f.set_growth(f.growth + st_delta / Structure.GROW_TIME)  # tended wheat grows twice as fast


## Phase 10C: the village's places for the settlers' routine (worked out every
## 3 s with the wandering's spots): its fields, its stores (chests and the
## smokehouse), its cottages, and where they gather of an evening: the
## campfire nearest the middle of the village (within 160 px of it), or else
## the cottage nearest the middle. And how much of a working day goes to the
## fields: as much as the wandering gave them (fields counted twice among the
## places), so the wheat is hoed as much as it was.
var _village_places := {}


func _routine_places() -> Dictionary:
	var fields := []
	var stores := []
	var houses := []
	var mid := Vector2.ZERO
	var n := 0
	for b in buildings.values():
		match b.kind:
			"field":
				fields.append(b.pos)
			"chest", "smokehouse":
				stores.append(b.door_pos())   # (Phase 14B: at its door)
			"house":
				houses.append(b.door_pos())
			_:
				continue
		mid += b.pos
		n += 1
	var gather := Vector2.INF
	if n > 0:
		mid /= n
		var fire = _nearest(campfires, mid, 160.0)
		if fire != null:
			gather = fire.pos
		else:
			var best := INF
			for h in houses:
				if (h as Vector2).distance_to(mid) < best:
					best = (h as Vector2).distance_to(mid)
					gather = h
	var weight := 2.0 * fields.size() + houses.size() + stores.size()
	var old_share := 2.0 * fields.size() / weight if weight > 0.0 else 0.0
	return {"field": fields, "store": stores, "house": houses, "gather": gather,
		"field_share": clampf(old_share * ROUTINE_FIELD_FACTOR, 0.0, 0.95)}


## The fields' share of a working day's walks, against the wandering's share
## of all its walks (the routine keeps the fields to morning and day: about
## half the day). Set so the hoeing per day matches the wandering's (measured:
## GRAPHICS_PHASE_10C_VILLAGER_DAILY_ROUTINES.md, "the wheat").
const ROUTINE_FIELD_FACTOR := 1.9


## How much food your chests hold that settlers will eat.
func _food_in_store() -> int:
	var n := 0
	for b in buildings.values():
		if b.kind == "chest":
			for item in SETTLER_FOODS:
				n += int(b.items.get(item, 0))
	return n


## Takes up to `n` food from your chests. Returns how much it found.
func _take_food(n: int) -> int:
	var got := 0
	for item in SETTLER_FOODS:
		for b in buildings.values():
			if got >= n:
				return got
			if b.kind == "chest" and int(b.items.get(item, 0)) > 0:
				var take := mini(int(b.items[item]), n - got)
				b.items[item] = int(b.items[item]) - take
				if int(b.items[item]) <= 0:
					b.items.erase(item)
				got += take
	return got


## Each morning settlers eat from your chests and pay their taxes; hungry ones
## leave, and newcomers move into empty beds if there's food to spare.
func _village_dawn() -> void:
	if _mp_visiting:
		return   # MP2: your village is set aside while you're in the host's settlement
	var houses := buildings.values().filter(func(b): return b.kind == "house")
	if houses.is_empty() and settlers.is_empty():
		return
	var fed := 0
	var gone := PackedStringArray()
	for st in settlers.duplicate():
		if _take_food(SETTLER_FOOD) >= SETTLER_FOOD:
			fed += 1
		else:
			gone.append(st.settler_name)
			settlers.erase(st)
			st.queue_free()
	taxes_last = fed * SETTLER_TAX
	var vault: Structure = _nearest(buildings.values().filter(func(b): return b.kind == "vault"), player.pos, 99999.0)
	if taxes_last > 0:
		if vault != null:
			vault.items["gold"] = _vault_gold(vault) + taxes_last
		else:
			player.add_item("gold", taxes_last)
	var arrived := PackedStringArray()
	var beds := _beds(houses) - settlers.size()   # (Phase 14C: by each cottage's level)
	for k in mini(beds, 2):
		if _food_in_store() < SETTLER_FOOD * 2:
			break
		var house: Structure = _emptiest_house(houses)
		var door := house.door_pos()   # (Phase 14B: settlers live behind the door: they come and go by it)
		var spot := world.random_walkable_near(door, 14.0, 30.0, rng)
		var st := _spawn_settler(_settler_name(), rng.randi() % 6, spot if spot != Vector2.INF else door, door, Settler.MAX_HP)
		arrived.append(st.settler_name)
	var news := PackedStringArray()
	if fed > 0:
		news.append("%d settler%s fed, %d gold in taxes%s." % [fed, "" if fed == 1 else "s", taxes_last, " (in the vault)" if vault != null else ""])
	if not gone.is_empty():
		news.append("%s left: there was no food in your chests." % ", ".join(gone))
	if not arrived.is_empty():
		news.append("%s moved into the village." % ", ".join(arrived))
	elif beds > 0 and _food_in_store() < SETTLER_FOOD * 2:
		news.append("Empty beds wait, but nobody will come until your chests hold food.")
	if not news.is_empty():
		hud.toast("The village: " + " ".join(news))


func _emptiest_house(houses: Array) -> Structure:
	var best: Structure = houses[0]
	var best_n := 999
	for h in houses:
		var n := settlers.filter(func(st): return st.home == h.door_pos()).size()   # (Phase 14B: a settler's home is its cottage's door)
		if n < best_n:
			best_n = n
			best = h
	return best


func _settler_name() -> String:
	var used := settlers.map(func(st): return st.settler_name)
	var free := Array(Settler.NAMES).filter(func(n): return not n in used)
	if free.is_empty():
		return "%s the Younger" % Settler.NAMES[rng.randi() % Settler.NAMES.size()]
	return free[rng.randi() % free.size()]


func _spawn_settler(settler_name: String, look: int, at: Vector2, home_pos: Vector2, hp: float) -> Settler:
	var st: Settler = Settler.new()
	st.world = world
	st.settler_name = settler_name
	st.look = look
	st.pos = at
	st.home = home_pos
	st.hp = clampf(hp, 1.0, Settler.MAX_HP)
	entities.add_child(st)
	settlers.append(st)
	_village_timer = 0.0
	_obj_refresh()   # Phase 12B: the village's size (nothing while a save loads)
	return st


func _on_settler_fallen(st: Settler) -> void:
	settlers.erase(st)
	if use_quests:
		for qid in quests.giver_lost(st.settler_name):   # Phase 12C: their requests fail
			hud.toast("Quest failed: %s. %s won't see it done." % [Quests.quest(qid)["title"], st.settler_name])
		_quest_markers_changed()
	get_tree().create_timer(3.0).timeout.connect(st.queue_free)
	hud.toast("%s, one of your settlers, has been killed. Guard the village!" % st.settler_name)


func _export_settlers() -> Array:
	var out := []
	for st in settlers:
		out.append([st.settler_name, st.look, snappedf(st.pos.x, 0.1), snappedf(st.pos.y, 0.1),
			snappedf(st.home.x, 0.1), snappedf(st.home.y, 0.1), snappedf(st.hp, 0.1)])
	return out


## E at a cottage: who lives in the village, and how it's fed.
func _open_village() -> void:
	var houses := _count("house")
	var ripe := _fields.filter(func(f): return f.is_ripe()).size()
	var about := [
		{"name": "Cottages", "detail": "%d  (%d beds)" % [houses, _beds(buildings.values().filter(func(b): return b.kind == "house"))]},
		{"name": "Settlers", "detail": "%d" % settlers.size()},
		{"name": "Food in your chests", "detail": "%d  (they eat %d a day)" % [_food_in_store(), settlers.size() * SETTLER_FOOD]},
		{"name": "Taxes this morning", "detail": "%d gold" % taxes_last},
		{"name": "Fields", "detail": "%d  (%d ripe)" % [_fields.size(), ripe]},
		{"name": "Farmers", "detail": "%d" % _count_job("farm")},
	]
	var people := []
	for st in settlers:
		var row := {"name": st.settler_name, "detail": "hiding at home" if st.hidden else "%d%% health" % int(100.0 * st.hp / Settler.MAX_HP)}
		if use_quests and started:
			_settler_quest_row(st, row)   # Phase 12C: asks, hand-overs and reports
		people.append(row)
	if people.is_empty():
		people.append({"name": "Nobody yet", "detail": "they come at dawn", "dim": true})
	hud.show_panel("Village", "Each morning settlers eat %d food from your chests (wheat, bread, berries or meat) and pay %d gold, into your vault if you have one. Wolves and raiders hunt them: they run home when danger comes.   Esc to close" % [SETTLER_FOOD, SETTLER_TAX],
		[[{"title": "Your village", "rows": about}], [{"title": "Settlers", "rows": people}]], _on_village_action)


func _on_village_action(action: String) -> void:
	# Phase 12C: a settler's request asked for, or items handed over / a report given.
	var parts := action.split(":")
	if parts.size() < 2 or not use_quests:
		return
	match parts[0]:
		"quest_ask":
			_offer_quest(_settler_offer(parts[1]), parts[1])
		"quest_turnin":
			_quest_turn_in(parts[1])
			if hud.is_inventory_open():   # (the village panel, still open: refreshed)
				_open_village()


# ---------- Horses ----------

## Where wild herds graze: meadows around the island, one near the start so
## you meet horses early. Worked out from the island's seed.
func _make_herds() -> void:
	herds.clear()
	var fixed := RandomNumberGenerator.new()
	fixed.seed = world.seed_value * 29 + 11
	var half := World.SIZE / 2
	var tries := 0
	while herds.size() < HERDS and tries < 4000:
		tries += 1
		var near_start := herds.is_empty() and tries < 1500
		var cell: Vector2i
		if near_start:
			var a := fixed.randf() * TAU
			var d := fixed.randf_range(30.0, 60.0)
			cell = world.spawn_cell + Vector2i(int(cos(a) * d), int(sin(a) * d))
		else:
			var r := sqrt(fixed.randf()) * half * 0.85
			var a2 := fixed.randf() * TAU
			cell = Vector2i(half + int(cos(a2) * r), half + int(sin(a2) * r))
		if world.terrain_at(cell) != World.GRASS:
			continue
		var spot := world.cell_center(cell)
		if not world.is_walkable(spot):
			continue
		var crowded := false
		for h in herds:
			if (h["pos"] as Vector2).distance_to(spot) < 1200.0:
				crowded = true
		for c in camps:
			if (c["pos"] as Vector2).distance_to(spot) < 700.0:
				crowded = true
		if not crowded:
			herds.append({"id": "herd-%d" % herds.size(), "pos": spot})


## Wild horses appear as you come near their meadow; tame ones are always there.
func _tick_horses(delta: float) -> void:
	for h in herds:
		var at: Vector2 = h["pos"]
		var dist := at.distance_to(player.pos)
		for j in HERD_SIZE:
			var id := "%s:%d" % [h["id"], j]
			if dist < 800.0 and not _wild_horses.has(id) and not horses_taken.has(id):
				var spot := world.random_walkable_near(at, 4.0, 50.0, rng)
				if spot != Vector2.INF:
					_wild_horses[id] = _spawn_horse(spot, abs(hash(id)) % Horse.COATS.size(), true, id, at)
			elif dist > 1300.0 and _wild_horses.has(id):
				_wild_horses[id].queue_free()
				_wild_horses.erase(id)
	for horse in _wild_horses.values():
		horse.tick(delta)
	for horse in tame_horses:
		if horse != riding_horse:
			horse.tick(delta)


func _spawn_horse(at: Vector2, coat: int, wild: bool, id: String = "", home_pos: Vector2 = Vector2.ZERO) -> Horse:
	var horse: Horse = Horse.new()
	horse.world = world
	horse.pos = at
	horse.coat = coat
	horse.wild = wild
	horse.herd_id = id
	horse.home = home_pos if wild else at
	horse.facing = Vector2.from_angle(float(abs(hash(id + str(at))) % 628) / 100.0)
	entities.add_child(horse)
	return horse


## E by a horse: feed a wild one (berries win its trust), or ride a tame one.
func _use_horse(horse: Horse) -> void:
	if not horse.wild:
		_open_horse(horse)
		return
	if tame_horses.size() >= MAX_TAME_HORSES:
		hud.toast("You have all the horses you can look after (%d)." % MAX_TAME_HORSES)
		return
	if player.count("berries") < Horse.BERRIES_PER_FEED:
		hud.toast("The horse eyes you warily. Offer it %d berries to win its trust." % Horse.BERRIES_PER_FEED)
		return
	player.add_item("berries", -Horse.BERRIES_PER_FEED)
	audio.play("eat", horse.position, -4.0)
	if horse.feed():
		_wild_horses.erase(horse.herd_id)
		horses_taken[horse.herd_id] = true
		tame_horses.append(horse)
		audio.play("discover")
		hud.toast("The horse trusts you now. Press E by it to ride.")
		_save_timer = SAVE_INTERVAL - 1.0
	else:
		hud.toast("It eats from your hand. (Trust %d / %d)" % [horse.trust, Horse.FEEDS_TO_TAME])


## Your horse: ride it, or move things between your pack and its saddlebags.
func _open_horse(horse: Horse) -> void:
	_horse_open = horse
	if not hud.inventory_classic:
		_open_storage("bags", horse)
		return
	var actions := []
	if riding_horse == null:
		actions.append({"name": "Ride", "detail": "almost twice as fast", "button": "Ride", "action": "ride"})
	actions.append({"name": "Store everything", "detail": "", "button": "Store all", "action": "store_all",
		"enabled": horse.room() > 0 and _carried() > 0})
	actions.append({"name": "Take everything", "detail": "", "button": "Take all", "action": "take_all",
		"enabled": not horse.items.is_empty()})
	var pack := []
	for item in player.inventory:
		var n := player.count(item)
		if n > 0:
			pack.append({"name": str(ITEM_NAMES.get(item, item)).capitalize(), "detail": "× %d" % n, "button": "Store",
				"action": "store:" + str(item), "enabled": horse.room() > 0})
	var bags := []
	for item in horse.items:
		bags.append({"name": str(ITEM_NAMES.get(item, item)).capitalize(), "detail": "× %d" % int(horse.items[item]),
			"button": "Take", "action": "take:" + str(item)})
	hud.show_panel("Your horse", "Saddlebags: %d / %d   ·   Esc to close" % [horse.load_count(), Horse.CAPACITY],
		[[{"title": "Horse", "rows": actions}, {"title": "You carry", "rows": pack}],
		[{"title": "Saddlebags", "rows": bags}]], _on_horse_action)


func _on_horse_action(action: String) -> void:
	var horse := _horse_open
	if horse == null or not is_instance_valid(horse):
		hud.close_inventory()
		return
	var parts := action.split(":")
	match parts[0]:
		"ride":
			hud.close_inventory()
			_mount(horse)
			return
		"store_all":
			for item in player.inventory.keys():
				_store_in_horse(horse, item, player.count(item))
		"take_all":
			for item in horse.items.keys():
				_take_from_horse(horse, item, int(horse.items[item]))
		"store":
			_store_in_horse(horse, parts[1], player.count(parts[1]))
		"take":
			_take_from_horse(horse, parts[1], int(horse.items.get(parts[1], 0)))
	audio.play("ui", Vector3.INF, -8.0)
	_save_timer = SAVE_INTERVAL - 1.0
	_open_horse(horse)


## Moves up to `n` of an item into the saddlebags, as far as there's room.
func _store_in_horse(horse: Horse, item: String, n: int) -> int:
	var moved := mini(n, horse.room())
	if moved <= 0:
		return 0
	player.add_item(item, -moved)
	horse.items[item] = int(horse.items.get(item, 0)) + moved
	return moved


func _take_from_horse(horse: Horse, item: String, n: int) -> int:
	var moved := mini(n, int(horse.items.get(item, 0)))
	if moved <= 0:
		return 0
	horse.items[item] = int(horse.items[item]) - moved
	if int(horse.items[item]) <= 0:
		horse.items.erase(item)
	player.add_item(item, moved)
	return moved


func _carried() -> int:
	var n := 0
	for item in player.inventory:
		n += player.count(item)
	return n


func _mount(horse: Horse) -> void:
	if sailing != null or riding_horse != null:
		return
	riding_horse = horse
	horse.visible = false
	player.pos = horse.pos
	player.facing = horse.facing
	player.mount(true, Horse.COATS[horse.coat % Horse.COATS.size()])
	hud.toast("You swing into the saddle. You ride almost twice as fast. E to dismount.")


func _dismount() -> void:
	if riding_horse == null:
		return
	var horse := riding_horse
	riding_horse = null
	player.mount(false)
	horse.pos = player.pos
	horse.facing = player.facing
	horse.visible = true
	# Step off beside the horse.
	for side in [Vector2(14, 0), Vector2(-14, 0), Vector2(0, 14), Vector2(0, -14)]:
		var off: Vector2 = player.facing.orthogonal() * side.x + player.facing * side.y
		if world.is_walkable(player.pos + off):
			player.pos += off
			break
	_save_timer = SAVE_INTERVAL - 1.0


func _export_horses() -> Array:
	var out := []
	for h in tame_horses:
		var at: Vector2 = player.pos if h == riding_horse else h.pos  # the one you ride is where you are
		out.append([snappedf(at.x, 0.1), snappedf(at.y, 0.1), h.coat, h.items.duplicate()])
	return out


func _tick_riding() -> void:
	if riding_horse != null:
		riding_horse.pos = player.pos
		riding_horse.facing = player.facing


# ---------- Boats ----------

func _next_to_water(cell: Vector2i) -> bool:
	for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
		var t := world.terrain_at(cell + d)
		if t == World.WATER or t == World.DEEP:
			return true
	return false


func _boat_of(kind: String) -> Boat:
	for b in boats:
		if b.kind == kind:
			return b
	return null


func _open_dock(dock: Structure) -> void:
	var lines := PackedStringArray()
	var actions := []
	var buttons := PackedStringArray()
	for kind in ["raft", "galley"]:
		var info: Dictionary = Boat.info(kind)
		var owned := _boat_of(kind)
		if owned == null:
			lines.append("%s (%s): %s" % [info["name"], _items_text(info["cost"]), info["about"]])
			buttons.append("Build %s" % str(info["name"]).to_lower())
			actions.append("build:" + kind)
		else:
			lines.append("%s: yours.%s" % [info["name"], "" if owned.pos.distance_to(dock.pos) < 60.0 else " Moored far away."])
			buttons.append("Board %s" % str(info["name"]).to_lower())
			actions.append("board:" + kind)
	buttons.append("Close")
	actions.append("")
	hud.open_dialog("Dock", "\n\n".join(lines) + "\n\nA raft keeps to lakes and the shallows. Only a galley crosses the open sea to the islets.",
		buttons, _on_dock_choice.bind(dock, actions))


func _on_dock_choice(choice: int, _text: String, dock: Structure, actions: Array) -> void:
	if choice < 0 or choice >= actions.size() or str(actions[choice]) == "":
		return
	var parts := str(actions[choice]).split(":")
	if parts[0] == "build":
		_build_boat(parts[1], dock)
	else:
		var boat := _boat_of(parts[1])
		if boat:
			boat.pos = _launch_point(dock, boat.can_cross_deep())  # boats come round to the dock when you call them
			_board(boat)


## The water beside a dock, where boats are launched.
func _launch_point(dock: Structure, deep_ok: bool = true) -> Vector2:
	var out := dock.water_direction()
	for dist in [26.0, 34.0, 42.0, 50.0]:
		var p: Vector2 = dock.pos + out * dist
		if world.is_sailable(p, deep_ok):
			return p
	return dock.pos + out * 26.0


func _build_boat(kind: String, dock: Structure) -> Boat:
	var cost: Dictionary = Boat.info(kind)["cost"]
	if _boat_of(kind) != null:
		hud.toast("You already have a %s." % kind)
		return null
	if not player.can_afford(cost):
		hud.toast("A %s needs %s." % [kind, _items_text(cost)])
		return null
	var deep_ok: bool = Boat.info(kind)["deep"]
	var at := _launch_point(dock, deep_ok)
	if not world.is_sailable(at, deep_ok):
		hud.toast("The water by this dock is frozen. Wait for spring." if world.season == "winter" else "There's no open water by this dock.")
		return null
	player.pay(cost)
	var boat := _spawn_boat(kind, at, dock.water_direction())
	audio.play("build", world.to_3d(dock.pos))
	hud.toast("Your %s is ready at the dock. Press E by it to go aboard." % boat.display_name().to_lower())
	_save_timer = SAVE_INTERVAL - 1.0
	_obj_refresh()   # Phase 12B
	return boat


func _spawn_boat(kind: String, at: Vector2, facing: Vector2) -> Boat:
	var boat: Boat = Boat.new()
	boat.world = world
	boat.kind = "galley" if kind == "galley" else "raft"
	boat.pos = at
	boat.facing = facing if facing.length() > 0.1 else Vector2.DOWN
	entities.add_child(boat)
	boats.append(boat)
	return boat


func _board(boat: Boat) -> void:
	if sailing != null:
		return
	if riding_horse != null:
		_dismount()  # the horse waits on the shore
	if not world.is_sailable(boat.pos, boat.can_cross_deep()) and world.is_ice(world.cell_of(boat.pos)):
		hud.toast("Your %s is frozen in the ice until spring." % boat.display_name().to_lower())
		return
	sailing = boat
	boat.crewed = true
	player.on_boat = true
	player.boat_deep = boat.can_cross_deep()
	player.boat_speed = boat.speed_factor()
	player.deck_height = boat.deck_height()
	player.helm_local = boat.helm_point()   # (at the helm)
	player.boat_v = 0.0
	player.steer = 0.0
	player.pos = boat.pos
	player.facing = boat.facing
	hud.toast("You push off in the %s. E to go ashore." % boat.display_name().to_lower())


## Steps off the boat onto the nearest land. The boat stays moored there.
func _go_ashore() -> bool:
	if sailing == null:
		return false
	var landing := Vector2.INF
	for r in ([18.0, 26.0, 34.0, 42.0, 52.0] + ([66.0, 80.0, 96.0, 116.0, 136.0] if Boat.use_helm and sailing.kind == "galley" else [])):   # (a galley is bigger at the helm: further from the shore)
		for i in 16:
			var p: Vector2 = player.pos + Vector2.from_angle(i * TAU / 16.0) * r
			if world.is_walkable(p):
				landing = p
				break
		if landing != Vector2.INF:
			break
	if landing == Vector2.INF:
		hud.toast("There's no shore close enough. Sail closer to land.")
		return false
	var boat := sailing
	_leave_boat()
	player.pos = landing
	# The legion sails with you on a galley, and comes ashore behind you.
	if boat.kind == "galley":
		var landed := 0
		for so in soldiers:
			if so.mode == "follow" and so.pos.distance_to(landing) > 200.0:
				var spot := world.random_walkable_near(landing, 12.0, 70.0, rng)
				if spot != Vector2.INF:
					so.pos = spot
					landed += 1
		if landed > 0:
			hud.toast("Your legion comes ashore.")
	var isle := world.islet_at(world.cell_of(landing))
	if isle >= 0:
		hud.toast("You land on %s." % world.islets[isle]["name"])
	return true


## A boat close enough to board from `pos`: a raft within 36 px, as before; a
## galley at the helm, drawn larger, within 120 px of her middle.
func _boat_near(pos: Vector2) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for b in boats:
		var reach := 120.0 if Boat.use_helm and b.kind == "galley" else 36.0
		var d: float = pos.distance_to(b.pos)
		if d < reach and d < best_d:
			best_d = d
			best = b
	return best


func _leave_boat() -> void:
	if sailing == null:
		return
	sailing.pos = player.pos
	sailing.facing = player.facing
	sailing.crewed = false
	sailing.steer = 0.0
	sailing = null
	player.on_boat = false
	player.boat_v = 0.0
	player.steer = 0.0


func _leave_boat_if_frozen() -> void:
	if sailing != null and world.is_ice(world.cell_of(player.pos)):
		_leave_boat()
		hud.toast("The water freezes around your boat. You climb out onto the ice.")


func _tick_boat() -> void:
	if sailing != null:
		sailing.pos = player.pos
		sailing.facing = player.facing
		if Player.use_helm:
			player.position = player.ground_point()   # (at the helm as she moves this frame, not a frame behind)


# ---------- Army ----------

func _army_capacity() -> int:
	var room := 0
	for b in buildings.values():
		if b.kind == "barracks":
			room += int(Upgrades.BARRACKS_ROOM[b.level]) if use_upgrades else Soldier.PER_BARRACKS   # (Phase 14C: by its level)
	return mini(Soldier.MAX_ARMY, room)


func _count_kind(kind: String) -> int:
	var n := 0
	for s in soldiers:
		if s.kind == kind:
			n += 1
	return n


## The barracks: recruit each kind of soldier, and see your veterans.
func _open_barracks() -> void:
	if not hud.management_classic:
		hud.show_army(_barracks_model(), _on_barracks_action)   # Phase 8D: the barracks screen
		return
	var units := []
	for kind in ["legionary", "archer", "cavalry", "centurion"]:
		var info: Dictionary = Soldier.info(kind)
		var cost: Dictionary = info["cost"]
		var room := soldiers.size() < _army_capacity()
		var allowed: bool = kind != "centurion" or _count_kind("centurion") < _count("barracks")
		units.append({"name": str(info["name"]), "detail": _items_text(cost), "button": "Recruit 1",
			"action": "recruit:%s:1" % kind, "enabled": room and allowed and player.can_afford(cost)})
		if kind != "centurion":
			var five := {}
			for item in cost:
				five[item] = int(cost[item]) * 5
			units.append({"name": "", "detail": "", "button": "Recruit 5", "action": "recruit:%s:5" % kind,
				"enabled": room and player.can_afford(five)})
	var roster := []
	for kind in ["legionary", "archer", "cavalry", "centurion"]:
		roster.append({"name": str(Soldier.info(kind)["name"]) + "s", "detail": "× %d" % _count_kind(kind), "dim": _count_kind(kind) == 0})
	roster.append({"name": "Army", "detail": "%d / %d" % [soldiers.size(), _army_capacity()]})
	var veterans := soldiers.filter(func(so): return so.kills > 0)
	veterans.sort_custom(func(a, b): return a.kills > b.kills)
	var best := []
	for so in veterans.slice(0, 6):
		best.append({"name": so.soldier_name, "detail": "%s · %d kill%s" % [so.rank_name(), so.kills, "" if so.kills == 1 else "s"]})
	var about := []
	for kind in ["legionary", "archer", "cavalry", "centurion"]:
		about.append({"name": str(Soldier.info(kind)["name"]), "detail": str(Soldier.info(kind)["about"]).left(34) + "…"})
	var work := []
	var idle := _idle_soldiers().size()
	for job in JOBS:
		var n := _count_job(job)
		work.append({"name": str(JOBS[job]["name"]), "detail": "× %d" % n, "button": "Add one", "action": "job:%s:1" % job,
			"enabled": idle > 0})
		work.append({"name": "", "detail": "", "button": "Call one back", "action": "job:%s:-1" % job, "enabled": n > 0})
	work.append({"name": "Idle soldiers", "detail": "%d" % idle})
	work.append({"name": "Woodcutters and quarrymen", "detail": "3 a stroke, to a chest"})
	work.append({"name": "Farmers", "detail": "tend and harvest fields"})
	hud.show_panel("Barracks", "Each barracks houses %d soldiers, and one centurion. Kills make veterans: Veteran at 3, Elite at 8, Hero at 15. Workers fill your nearest chest (or your pack); T doesn't call them away.   Esc to close" % Soldier.PER_BARRACKS,
		[[{"title": "Recruit", "rows": units}], [{"title": "Work", "rows": work}],
			[{"title": "Your legion", "rows": roster}, {"title": "Most decorated", "rows": best}]],
		_on_barracks_action)


## Phase 8D: what the barracks screen shows: the same units, rules, jobs and
## veterans the list had, with each soldier's numbers from Soldier.KINDS.
## The buttons carry the list's own actions ("recruit:<kind>:<n>", "job:<job>:<n>").
func _barracks_model() -> Dictionary:
	var carry := {}
	for item in ["wood", "stone", "berries", "hide", "iron", "gold"]:
		carry[item] = player.count(item)
	var room := soldiers.size() < _army_capacity()
	var units := []
	for kind in ["legionary", "archer", "cavalry", "centurion"]:
		var info: Dictionary = Soldier.info(kind)
		var cost: Dictionary = info["cost"]
		var allowed: bool = kind != "centurion" or _count_kind("centurion") < _count("barracks")
		var short := PackedStringArray()
		for item in cost:
			var lack: int = int(cost[item]) - player.count(item)
			if lack > 0:
				short.append("%d more %s" % [lack, ITEM_NAMES.get(item, item).to_lower()])
		var why := ""
		if _count("barracks") == 0:
			why = "Build a barracks first."
		elif not room:
			why = "No room: build another barracks."
		elif not allowed:
			why = "One centurion per barracks."
		elif not short.is_empty():
			why = "Needs " + ", ".join(short) + "."
		var acts := [["Recruit 1", "recruit:%s:1" % kind, room and allowed and player.can_afford(cost), why]]
		if kind != "centurion":
			var five := {}
			for item in cost:
				five[item] = int(cost[item]) * 5
			acts.append(["Recruit 5", "recruit:%s:5" % kind, room and player.can_afford(five),
				why if why != "" or player.can_afford(five) else "Five need %s." % _items_text(five)])
		units.append({"kind": kind, "name": str(info["name"]), "about": str(info["about"]), "hp": info["hp"],
			"damage": info["damage"], "reach": info["reach"], "speed": info["speed"], "cooldown": info["cooldown"],
			"cost": cost, "cost_text": _items_text(cost), "count": _count_kind(kind), "why": why, "actions": acts,
			"rule": "One per barracks: %d / %d" % [_count_kind("centurion"), _count("barracks")] if kind == "centurion" else ""})
	var idle := _idle_soldiers().size()
	var jobs := []
	for job in JOBS:
		var n := _count_job(job)
		var gives: Dictionary = JOBS[job]["gives"]
		jobs.append({"job": job, "name": str(JOBS[job]["name"]), "count": n,
			"about": ("%d %s a stroke, to a chest" % [int(gives.values()[0]), gives.keys()[0]]) if not gives.is_empty() else "tend and harvest fields",
			"add": ["job:%s:1" % job, idle > 0], "back": ["job:%s:-1" % job, n > 0]})
	var veterans := soldiers.filter(func(so): return so.kills > 0)
	veterans.sort_custom(func(a, b): return a.kills > b.kills)
	var best := []
	for so in veterans.slice(0, 6):
		best.append([so.soldier_name, so.kind, so.rank_name(), so.kills])
	var ranks := []
	for i in Soldier.RANKS.size():
		var r: Array = Soldier.RANKS[i]
		ranks.append([str(r[0]), "from the start" if int(r[1]) == 0 else "%d kills" % int(r[1])])
	return {"army": soldiers.size(), "capacity": _army_capacity(), "barracks": _count("barracks"),
		"per": Soldier.PER_BARRACKS, "idle": idle, "carry": carry, "units": units, "jobs": jobs, "best": best, "ranks": ranks}


func _on_barracks_action(action: String) -> void:
	var parts := action.split(":")
	if parts.size() == 3 and parts[0] == "job":
		_set_job(parts[1], parts[2].to_int())
	if parts.size() == 3 and parts[0] == "recruit":
		var got := _recruit(parts[2].to_int(), parts[1])
		if got > 0:
			hud.toast("%d %s%s joined your army." % [got, str(Soldier.info(parts[1])["name"]).to_lower(), "" if got == 1 else "s"])
	if hud.is_inventory_open():
		_open_barracks()


## Recruits up to `n` soldiers of a kind. Returns how many joined.
func _recruit(n: int, kind: String = "legionary") -> int:
	var barracks: Structure = _nearest(buildings.values().filter(func(b): return b.kind == "barracks"), player.pos, 99999.0)
	if barracks == null:
		hud.toast("Build a barracks first.")
		return 0
	var cost: Dictionary = Soldier.info(kind)["cost"]
	var joined := 0
	for i in n:
		if soldiers.size() >= _army_capacity():
			hud.toast("No room: build another barracks (each houses %d)." % Soldier.PER_BARRACKS)
			break
		if kind == "centurion" and _count_kind("centurion") >= _count("barracks"):
			hud.toast("One centurion per barracks.")
			break
		if not player.can_afford(cost):
			hud.toast("Each %s needs %s." % [str(Soldier.info(kind)["name"]).to_lower(), _items_text(cost)])
			break
		player.pay(cost)
		var spot := world.random_walkable_near(barracks.door_pos(), 16.0, 40.0, rng)   # (Phase 14B: out of its door)
		_spawn_soldier(spot if spot != Vector2.INF else player.pos, -1.0, army_mode, player.pos, kind)
		joined += 1
	if joined > 0:
		_reassign_slots()
		_save_timer = SAVE_INTERVAL - 1.0
		_obj_refresh()   # Phase 12B: the army's size
	return joined


func _spawn_soldier(pos: Vector2, hp: float, mode: String, guard_point: Vector2, kind: String = "legionary",
		soldier_name: String = "", kills: int = 0) -> Soldier:
	var s: Soldier = Soldier.new()
	s.world = world
	s.kind = kind if Soldier.KINDS.has(kind) else "legionary"
	s.soldier_name = soldier_name if soldier_name != "" else Soldier.random_name(rng)
	s.kills = maxi(kills, 0)
	s.pos = pos
	s.hp = s.max_hp() if hp <= 0.0 else clampf(hp, 1.0, s.max_hp())
	s.mode = mode if mode in ["follow", "guard", "hold", "work"] else "follow"
	s.guard_point = guard_point
	s.formation = formation
	s.slot = soldiers.size()
	s.trail = army_trail
	entities.add_child(s)
	soldiers.append(s)
	return s


## T: the whole army follows you, or (if it was following) guards this spot.
func _toggle_army_mode() -> void:
	if soldiers.is_empty():
		hud.toast("You have no soldiers yet. Build a barracks (B, then 7) and recruit some.")
		return
	var army := soldiers.filter(func(so): return so.mode != "work")  # workers stay at their jobs
	var all_following := army.all(func(so): return so.mode == "follow")
	army_mode = "guard" if all_following else "follow"
	for s in army:
		s.mode = army_mode
		s.guard_point = player.pos
	_set_selection([])
	_reassign_slots()
	hud.toast("Your army guards this spot." if army_mode == "guard" else "Your army follows you.")
	_save_timer = SAVE_INTERVAL - 1.0


## Puts each group in formation order: centurions in front, archers at the back.
func _reassign_slots() -> void:
	var groups := {}  # "follow", "guard", or "hold:x,y" -> soldiers
	for s in soldiers:
		var key: String = s.mode if s.mode != "hold" else "hold:%d,%d" % [int(s.guard_point.x), int(s.guard_point.y)]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(s)
	for key in groups:
		var group: Array = groups[key]
		group.sort_custom(func(a, b): return Soldier.KIND_ORDER.find(a.kind) < Soldier.KIND_ORDER.find(b.kind))
		for i in group.size():
			group[i].slot = i
			group[i].group_size = group.size()
			group[i].formation = formation
		if Soldier.use_formations:
			_match_slots(group)
	_guard_timer = 0.0   # (Phase 10D: posts handed out again next frame)


## Z: line, shield wall, wedge.
func _cycle_formation() -> void:
	formation = Soldier.FORMATIONS[(Soldier.FORMATIONS.find(formation) + 1) % Soldier.FORMATIONS.size()]
	_reassign_slots()
	hud.toast("Formation: %s." % formation)
	_save_timer = SAVE_INTERVAL - 1.0


func _set_selection(list: Array) -> void:
	for s in selected:
		if is_instance_valid(s):
			s.set_selected(false)
	selected = list.filter(func(so): return is_instance_valid(so) and not so.dead)
	# A few soldiers show their names; in a big group only the veterans do.
	for s in selected:
		s.set_selected(true, selected.size() <= 5 or s.kills >= 3)
	_refresh_selection_panel()


## Phase 8D: the selected soldiers' panel (hud_soldiers.gd). Hidden with
## nothing selected, or with ?managementUI=0.
func _refresh_selection_panel() -> void:
	_sel_timer = 0.0
	if hud.management_classic:
		return
	hud.show_selection(_selection_model(), _on_selection_panel)


func _selection_model() -> Dictionary:
	var list := selected.filter(func(so): return is_instance_valid(so) and not so.dead)
	if list.is_empty():
		return {}
	if list.size() == 1:
		var s: Soldier = list[0]
		var info: Dictionary = Soldier.info(s.kind)
		var r := s.rank()
		var next := ""
		if r + 1 < Soldier.RANKS.size():
			next = "%s at %d" % [Soldier.RANKS[r + 1][0], int(Soldier.RANKS[r + 1][1])]
		return {"count": 1, "kind": s.kind, "kind_name": str(info["name"]), "name": s.soldier_name, "rank": s.rank_name(),
			"kills": s.kills, "next": next, "hp": snappedf(s.hp, 1.0), "max_hp": s.max_hp(), "damage": s.damage(),
			"inspired": s.inspired, "reach": info["reach"], "speed": info["speed"], "orders": _orders_text(s),
			"formation": formation, "equipment": SOLDIER_KIT.get(s.kind, [])}
	var kinds := []
	for k in ["legionary", "archer", "cavalry", "centurion"]:
		var n := list.filter(func(so): return so.kind == k).size()
		if n > 0:
			kinds.append([k, str(Soldier.info(k)["name"]) + ("s" if n > 1 else ""), n])
	var hp := 0.0
	var mx := 0.0
	var wounded := 0
	var orders := {}
	var members := []
	for s in list:
		hp += s.hp
		mx += s.max_hp()
		if s.hp < s.max_hp() - 0.5:
			wounded += 1
		var o := _orders_text(s)
		orders[o] = int(orders.get(o, 0)) + 1
		if members.size() < 6:
			members.append([s.soldier_name, s.kind, snappedf(s.hp, 1.0), s.max_hp()])
	var order_list := []
	for o in orders:
		order_list.append("%s (%d)" % [o, orders[o]])
	return {"count": list.size(), "kinds": kinds, "hp": snappedf(hp, 1.0), "max_hp": mx, "wounded": wounded,
		"orders": order_list, "formation": formation, "members": members, "more": maxi(list.size() - 6, 0)}


func _orders_text(s: Soldier) -> String:
	match s.mode:
		"follow":
			return "Following you"
		"guard":
			return "Guarding"
		"hold":
			return "Holding where sent"
		"work":
			return "Working: %s" % str(JOBS.get(s.job, {}).get("one", s.job))
	return s.mode


## The panel's buttons: the same as Esc (deselect) and Z (formation).
func _on_selection_panel(action: String) -> void:
	if action == "deselect":
		_set_selection([])
	elif action == "formation":
		_cycle_formation()
		_refresh_selection_panel()


## Sends the selected soldiers to `target`, where they hold in formation,
## facing the way they marched.
func _order_to(target: Vector2) -> void:
	if selected.is_empty():
		return
	var centre := Vector2.ZERO
	for s in selected:
		centre += s.pos
	centre /= selected.size()
	var ahead := (target - centre).normalized() if target.distance_to(centre) > 8.0 else player.facing
	for s in selected:
		s.mode = "hold"
		s.job = ""
		s.guard_point = target
		s.order_facing = ahead
	_reassign_slots()
	if Soldier.use_formations:
		_start_march(selected, target, ahead)
	hud.toast("%d soldier%s march%s there. T calls everyone back." % [selected.size(), "" if selected.size() == 1 else "s", "es" if selected.size() == 1 else ""])
	_save_timer = SAVE_INTERVAL - 1.0


func _select_in_rect(rect: Rect2) -> void:
	var picked := []
	for s in soldiers:
		if s.dead or s.pos.distance_to(player.pos) > Soldier.DRAW_DISTANCE:
			continue
		var at: Vector3 = s.global_position + Vector3(0, 1.0, 0)
		if camera.is_position_behind(at):
			continue
		if rect.has_point(camera.unproject_position(at)):
			picked.append(s)
	_set_selection(picked)
	if picked.is_empty():
		return
	hud.toast("%d selected. Middle-click the ground to send them · Z formation · Esc to deselect." % picked.size())


## Drag a box (with a free cursor: hold Alt) to select soldiers, middle-click to send them,
## Esc to let go. Returns true if the event was used.
func _army_input(event: InputEvent) -> bool:
	var mb := event as InputEventMouseButton
	if mb and mb.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if mb.pressed:
			_drag_from = mb.position
			_dragging = false
			return false  # a plain click still attacks
		var was_dragging := _dragging
		_dragging = false
		hud.set_selection_box(Rect2())
		if was_dragging and _drag_from != Vector2.INF:
			_select_in_rect(Rect2(_drag_from, Vector2.ZERO).expand(mb.position))
			_drag_from = Vector2.INF
			return true
		_drag_from = Vector2.INF
		return false
	# Middle click: send the selected soldiers there (under the cursor, or where
	# the camera aims while it holds the mouse).
	if mb and mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed and not selected.is_empty():
		var target := _ground_under_mouse()
		if target != Vector2.INF:
			_order_to(target)
			return true
	var mm := event as InputEventMouseMotion
	if mm and _drag_from != Vector2.INF and mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if mm.position.distance_to(_drag_from) > 10.0:
			_dragging = true
		if _dragging:
			hud.set_selection_box(Rect2(_drag_from, Vector2.ZERO).expand(mm.position))
			return true
	if event.is_action_pressed("menu") and not selected.is_empty():
		_set_selection([])
		return true
	return false


## The point on the ground under the mouse, in game pixels, or INF.
func _ground_under_mouse() -> Vector2:
	var mouse := get_viewport().get_mouse_position()
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse = get_viewport().get_visible_rect().size / 2.0   # the mouse is held: where the camera aims
	var origin := camera.project_ray_origin(mouse)
	var dir := camera.project_ray_normal(mouse)
	if absf(dir.y) < 0.001:
		return Vector2.INF
	var t := (player.position.y - player.jump_height - origin.y) / dir.y
	if t <= 0.0:
		return Vector2.INF
	var hit := origin + dir * t
	return Vector2(hit.x, hit.z) * World.TILE


func _tick_army(delta: float) -> void:
	if Soldier.use_formations:
		army_trail.record(player.pos, player.facing)
		_update_marches(delta)
	if Soldier.use_patrol and Soldier.use_formations:
		_guard_timer -= delta
		if _guard_timer <= 0.0:
			_guard_timer = GUARD_REPLAN
			_plan_guard_duty()
	var centurions := soldiers.filter(func(so): return so.kind == "centurion" and not so.dead)
	for s in soldiers:
		var s_delta := delta
		if ai_optimization and not s.dead and not s.selected and s.pos.distance_to(player.pos) > AI_FAR:
			s_delta = _far_step(s, delta)
			if s_delta < 0.0:
				continue   # (far: its turn comes in a frame or three, with this frame's time)
		ai_ticked += 1
		s.inspired = false
		if s.kind != "centurion":
			for c in centurions:
				if c.pos.distance_to(s.pos) < Soldier.INSPIRE_RADIUS:
					s.inspired = true
					break
		# MP5+: a guest's soldiers fight the host's enemies (their copies here); the room decides each blow.
		var foes: Array = shared_combat.proxies.values() if shared_combat != null and shared_combat.guest_mode() else wolves
		var killed: Wolf = s.tick(s_delta, player.pos, player.facing, foes)
		if killed != null and wolves.has(killed):
			_kill_wolf(killed, true)
		if s.worked:
			_work_stroke(s)
		if s.ranked_up != "":
			hud.toast("%s is now %s %s! (%d kills)" % [s.soldier_name, "an" if s.ranked_up == "Elite" else "a", s.ranked_up, s.kills])
			audio.play("discover", s.position, -6.0)
		s.set_shown(s.pos.distance_to(player.pos) < Soldier.DRAW_DISTANCE)
	if Soldier.use_formations:
		_space_soldiers(delta)


# ---------- Phase 10D: guard posts and patrols ----------

## Soldiers on guard (T) take posts at your own defences near the guard point
## (archer towers, gates, oil gates, the barracks), at most two to a post, on
## the inner side, looking out; one in four (not archers) walks a patrol from
## post to post round the guard point, spread out along it. Without defences
## near, or for guards beyond the posts, the guard rings as before, and a
## patrol walks round the ring. Worked out every few seconds (buildings come
## and go), from the guard point and the buildings only: nothing is saved.
const GUARD_SPOTS := ["archer_tower", "gate", "oil_gate", "barracks"]
const GUARD_AREA := 220.0   # defences this close to the guard point get posts
const GUARD_REPLAN := 3.0
var _guard_timer := 0.0


func _plan_guard_duty() -> void:
	var groups := {}
	for s in soldiers:
		if s.dead:
			continue
		if s.mode != "guard":
			s.guard_post = Vector2.INF
			s.patrol_route = []
			continue
		var key := Vector2i(int(s.guard_point.x), int(s.guard_point.y))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(s)
	for key in groups:
		var group: Array = groups[key]
		group.sort_custom(func(a, b): return a.slot < b.slot)
		var centre: Vector2 = group[0].guard_point
		# The posts: one beside each defence near (two side by side, such as
		# a pair of gates, share one), in order round the guard point.
		var posts := []
		for bl in buildings.values():
			if bl.kind in GUARD_SPOTS and bl.pos.distance_to(centre) < GUARD_AREA:
				var post := _guard_post_at(bl.door_pos() if bl.enterable else bl.pos, centre)   # (Phase 14D: a tower you walk into: at its door, not inside it)
				if post[0] == Vector2.INF:
					continue
				var near := false
				for q in posts:
					if (q[0] as Vector2).distance_to(post[0]) < 24.0:
						near = true
				if not near:
					posts.append(post)
		posts.sort_custom(func(x, y): return (x[0] - centre).angle() < (y[0] - centre).angle())
		# Wall-walk: posts on the walls near (their corners first, then along them).
		var wall_posts := _wall_posts(centre)
		# The patrol: along the walls' tops (two wall posts or more), else round
		# the posts (two or more), or else round the ring.
		var route := []
		for q in (wall_posts if wall_posts.size() >= 2 else posts):
			route.append(q[0])
		if route.size() < 2:
			route = []
			var r := 18.0 * _guard_rings(group.size()) + 14.0
			for k in 6:
				var at := centre + Vector2.from_angle(k * TAU / 6.0) * r
				if world.is_walkable(at):
					route.append(at)
		# Who patrols: one in four (not archers), chosen by name, so the same
		# soldiers after a reload. Then each post takes the nearest free guard
		# (twice: two to a post); the rest stand in the ring, as before.
		var patrollers := []
		if group.size() >= 3 and route.size() >= 2:
			var by_name: Array = group.filter(func(so): return so.kind != "archer")
			by_name.sort_custom(func(x, y): return hash(x.soldier_name) < hash(y.soldier_name))
			patrollers = by_name.slice(0, mini(maxi(group.size() / 4, 1), by_name.size()))
		var free: Array = group.filter(func(so): return not so in patrollers)
		# A guard keeps the post it has while that post is still there (no
		# trading places every few seconds); the free posts go to the nearest.
		var taken := {}   # "post index:round" -> the guard on it
		for so in free.duplicate():
			if so.guard_post == Vector2.INF:
				continue
			for i in posts.size():
				for round in 2:
					var spot: Vector2 = posts[i][0] + ((posts[i][1] as Vector2).orthogonal() * 12.0 if round == 1 else Vector2.ZERO)
					var spot_key := "%d:%d" % [i, round]
					if not taken.has(spot_key) and spot.distance_to(so.guard_post) < 1.0:
						taken[spot_key] = so
						so.guard_face = posts[i][1]
						free.erase(so)
		# (Wall-walk: one on a wall's post keeps it too.)
		var open_wall := wall_posts.duplicate()
		for so in free.duplicate():
			if so.guard_post == Vector2.INF:
				continue
			for q in open_wall:
				if (q[0] as Vector2).distance_to(so.guard_post) < 1.0:
					so.guard_face = q[1]
					open_wall.erase(q)
					free.erase(so)
					break
		for so in free:
			so.guard_post = Vector2.INF
		for round in 2:
			for i in posts.size():
				var q: Array = posts[i]
				if free.is_empty():
					break
				if taken.has("%d:%d" % [i, round]):
					continue
				var best = free[0]
				for so in free:
					if so.pos.distance_squared_to(q[0]) < best.pos.distance_squared_to(q[0]) \
							or (so.pos.distance_squared_to(q[0]) == best.pos.distance_squared_to(q[0]) and so.soldier_name < best.soldier_name):
						best = so
				# The second guard at a post stands to its side.
				best.guard_post = q[0] + ((q[1] as Vector2).orthogonal() * 12.0 if round == 1 else Vector2.ZERO)
				best.guard_face = q[1]
				free.erase(best)
		# Wall-walk: the rest on the walls' posts, one to a post, the nearest
		# (one already on a post keeps it); any left over stand in the ring.
		for q in open_wall:
			if free.is_empty():
				break
			var best_w = free[0]
			for so in free:
				if so.pos.distance_squared_to(q[0]) < best_w.pos.distance_squared_to(q[0]):
					best_w = so
			best_w.guard_post = q[0]
			best_w.guard_face = q[1]
			free.erase(best_w)
		for so in group:
			if so in patrollers:
				if so.patrol_route != route:
					so.patrol_route = route
					so.patrol_i = (patrollers.find(so) * route.size()) / patrollers.size()
			else:
				so.patrol_route = []


## A post beside a defence: on its inner side (toward the guard point), else
## to either side, else its outer side; looking out. [where, facing] or INF.
## Wall-walk: posts on the walls within GUARD_AREA of `centre`: [where, the
## way out], corners and junctions first, then along the walls at least five
## tiles apart (at most 12), in order round the centre.
func _wall_posts(centre: Vector2) -> Array:
	if not use_wall_walk or world.wall_walk.is_empty():
		return []
	var cands := []
	for c in world.wall_walk:
		var p := world.wall_waypoint(c)
		if p.distance_to(centre) < GUARD_AREA:
			var m: int = world.wall_walk[c]._mask
			var straight := m == 5 or m == 10 or m in [1, 2, 4, 8, 0]
			cands.append([0 if not straight else 1, p.distance_to(centre), c, p])
	cands.sort_custom(func(a, b): return a[0] < b[0] if a[0] != b[0] else (a[1] < b[1] if a[1] != b[1] else (a[2].x < b[2].x if a[2].x != b[2].x else a[2].y < b[2].y)))
	var out := []
	for cd in cands:
		var ok := true
		for q in out:
			if (q[0] as Vector2).distance_to(cd[3]) < 5.0 * World.TILE:
				ok = false
				break
		if ok:
			var p: Vector2 = cd[3]
			out.append([p, (p - centre).normalized() if p.distance_to(centre) > 1.0 else Vector2.UP])
			if out.size() >= 12:
				break
	out.sort_custom(func(x, y): return (x[0] - centre).angle() < (y[0] - centre).angle())
	return out


func _guard_post_at(at: Vector2, centre: Vector2) -> Array:
	var out := (at - centre).normalized() if at.distance_to(centre) > 1.0 else Vector2.UP
	for c in [at - out * 22.0, at + out.orthogonal() * 22.0, at - out.orthogonal() * 22.0, at + out * 22.0]:
		if world.is_walkable(c):
			return [c, out]
	return [Vector2.INF, out]


## How many rings a guard of n soldiers stands in (6, 12, 18 ... to a ring).
func _guard_rings(n: int) -> int:
	var ring := 1
	var room := 6
	while n > room:
		ring += 1
		room += ring * 6
	return ring


# ---------- Phase 10A: formations on the move ----------

## Each group sent somewhere marches there as a formation: its place moves
## from where they stood to the order's point at the pace of its slowest,
## waiting when the group has strung out (a fight on the way, a tree to get
## round) and going on when it has closed up (or after a few seconds).
const MARCH_CLOSED := 24.0   # the group's average distance from their places
const MARCH_WAIT := 4.0      # seconds it waits for stragglers at most


func _update_marches(delta: float) -> void:
	for m in marches.duplicate():
		var members: Array = (m["members"] as Array).filter(func(so): return is_instance_valid(so) and not so.dead and so.mode == "hold")
		m["members"] = members
		if members.is_empty():
			marches.erase(m)
			continue
		var gap := 0.0
		for so in members:
			gap += so.slot_gap
		gap /= members.size()
		if gap < MARCH_CLOSED or float(m["wait"]) > MARCH_WAIT:
			m["progress"] = minf(float(m["progress"]) + float(m["speed"]) * delta, float(m["length"]))
			m["wait"] = 0.0
		else:
			m["wait"] = float(m["wait"]) + delta
		var done := float(m["progress"]) >= float(m["length"])
		var anchor: Vector2 = m["from"] + (m["dir"] as Vector2) * float(m["progress"])
		for so in members:
			so.march_anchor = Vector2.INF if done else anchor
		if done:
			marches.erase(m)


## Starts the selected group's march to `target`.
func _start_march(group: Array, target: Vector2, ahead: Vector2) -> void:
	for m in marches:
		for so in group:
			(m["members"] as Array).erase(so)
	var centre := Vector2.ZERO
	var slowest := INF
	for so in group:
		centre += so.pos
		slowest = minf(slowest, float(Soldier.info(so.kind)["speed"]))
	centre /= group.size()
	var length := centre.distance_to(target)
	if length < 24.0:
		return   # (close by: they just step into place)
	var dir := (target - centre) / length
	# The formation starts level with the group's front: no one steps back to form up.
	var front := 0.0
	for so in group:
		front = maxf(front, (so.pos - centre).dot(dir))
	front = minf(front, length)
	var start: Vector2 = centre + dir * front
	var m := {"members": group.duplicate(), "from": start, "dir": dir, "length": length - front,
		"progress": 0.0, "speed": slowest * 0.85, "wait": 0.0}
	marches.append(m)
	for so in group:
		so.march_anchor = start


## Soldiers who come too close (crossing, crowding round a fight) ease apart.
## A grid of 12-pixel cells: each soldier looks only at its neighbours.
const SPACING := 8.0


func _space_soldiers(delta: float) -> void:
	var grid := {}
	for s in soldiers:
		if s.dead:
			continue
		var c := Vector2i(floori(s.pos.x / 12.0), floori(s.pos.y / 12.0))
		if not grid.has(c):
			grid[c] = []
		grid[c].append(s)
	for s in soldiers:
		if s.dead or s._engaged:
			continue   # (in a fight, soldiers close in as before: the fight is unchanged)
		var c := Vector2i(floori(s.pos.x / 12.0), floori(s.pos.y / 12.0))
		var push := Vector2.ZERO
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for o in grid.get(c + Vector2i(dx, dy), []):
					if o == s:
						continue
					var d: Vector2 = s.pos - o.pos
					var l := d.length()
					if l < SPACING:
						push += (d / l if l > 0.01 else Vector2.from_angle(s.slot * 2.4)) * (SPACING - l)
		if push != Vector2.ZERO:
			var to: Vector2 = s.pos + push.limit_length(40.0 * delta)
			if world.is_walkable(to):
				s.pos = to


## Hands out the places in a group so that each soldier takes a place near
## where it already stands (the front places choosing first), keeping kinds
## in their order: on a new order or formation, no one runs across the group.
func _match_slots(group: Array) -> void:
	var n := group.size()
	if n < 2 or group[0].mode == "work":
		return
	var calc = group[0]
	var places := []
	var place_mid := Vector2.ZERO
	var mid := Vector2.ZERO
	for i in n:
		var p: Vector2 = calc.slot_place(i, n, player.pos, player.facing)
		places.append(p)
		place_mid += p
		mid += group[i].pos
	place_mid /= n
	mid /= n
	var start := 0
	while start < n:
		var end := start
		while end < n and group[end].kind == group[start].kind:
			end += 1
		var free: Array = group.slice(start, end)
		for i in range(start, end):
			var want: Vector2 = places[i] - place_mid
			var best = free[0]
			var best_d := INF
			for so in free:
				var d: float = (so.pos - mid).distance_squared_to(want)
				if d < best_d:
					best_d = d
					best = so
			best.slot = i
			free.erase(best)
		start = end


func _on_soldier_fallen(s: Soldier) -> void:
	soldiers.erase(s)
	selected.erase(s)
	_reassign_slots()
	get_tree().create_timer(3.0).timeout.connect(s.queue_free)
	if s.kills > 0:
		hud.toast("%s has fallen. %s, %d kill%s." % [s.soldier_name, s.rank_name(), s.kills, "" if s.kills == 1 else "s"])
	else:
		hud.toast("%s has fallen." % s.soldier_name)


func _export_structures() -> Array:
	var out := []
	for b in buildings.values():
		var row := [b.cell.x, b.cell.y, b.kind, snappedf(b.hp, 0.1), b.items]
		if b.kind == "field":
			row.append(snappedf(b.growth, 0.001))
		out.append(row)
	return out


func _export_boats() -> Array:
	var out := []
	for b in boats:
		out.append([b.kind, snappedf(b.pos.x, 0.1), snappedf(b.pos.y, 0.1), snappedf(b.facing.x, 0.01), snappedf(b.facing.y, 0.01)])
	return out


func _export_soldiers() -> Array:
	var out := []
	for s in soldiers:
		out.append([snappedf(s.pos.x, 0.1), snappedf(s.pos.y, 0.1), snappedf(s.hp, 0.1), s.mode,
			snappedf(s.guard_point.x, 0.1), snappedf(s.guard_point.y, 0.1),
			{"k": s.kind, "n": s.soldier_name, "x": s.kills, "f": [snappedf(s.order_facing.x, 0.01), snappedf(s.order_facing.y, 0.01)],
				"j": s.job, "w": [snappedf(s.work_at.x, 0.1), snappedf(s.work_at.y, 0.1)]}])
	return out


# ---------- Death ----------

func _die() -> void:
	_leave_boat()
	if riding_horse != null:
		_dismount()
	alive = false
	player.die()
	hud.set_hint("")
	var days := day - life_start_day
	api.record_local_best(seed_value, days)
	# Save straight away: the survivor wakes at their last campfire, and what
	# they carried waits in a bag where they fell. Reloading now loses nothing.
	save_game(true, true)
	hud.open_dialog("You died on day %d" % day,
		"Taken by %s. This survivor lived %d full day%s.\n\nYour belongings wait in a bag where you fell, and you'll wake at your last campfire. Your grave stays on the island for everyone to find. Leave an epitaph:" % [last_damage, days, "" if days == 1 else "s"],
		PackedStringArray(["Rest"]), _on_epitaph, "Here lies…", 100, false)


func _on_epitaph(_choice: int, text: String) -> void:
	var days := day - life_start_day
	if api.can_post() and run_id != "":
		api.end_run(run_id, days, player.pos, text, last_damage, _on_run_ended)
	else:
		_show_leaderboard(false, {})


func _on_run_ended(_ok: bool, _data: Variant) -> void:
	api.fetch_leaderboard(seed_value, _show_leaderboard)


func _show_leaderboard(ok: bool, data: Variant) -> void:
	var lines := PackedStringArray()
	var entries: Variant = data.get("entries", []) if ok else []
	if typeof(entries) == TYPE_ARRAY and not entries.is_empty():
		var rank := 1
		for e in entries:
			lines.append("%d.  %s  —  %d day%s" % [rank, str(e.get("name", "?")), int(e.get("days", 0)), "" if int(e.get("days", 0)) == 1 else "s"])
			rank += 1
	else:
		lines.append("No one else is listed yet." if api.is_online() else "Offline: no leaderboard without the island server.")
	lines.append("")
	lines.append("Your longest life here: %d day%s." % [api.local_best(seed_value), "" if api.local_best(seed_value) == 1 else "s"])
	hud.open_dialog("Longest survivors on %s" % island_name, "\n".join(lines), PackedStringArray(["Wake again"]), _restart, "", 0, false)


func _restart(_choice: int, _text: String) -> void:
	get_tree().reload_current_scene()


# ---------- Cloud saves and accounts ----------

## True if a save is a real game for this island (not empty or a "start over" marker).
func _save_fits(save: Variant) -> bool:
	return typeof(save) == TYPE_DICTIONARY and save.has("player") and not save.get("reset", false) \
		and int(save.get("version", 0)) == SaveGame.VERSION and int(save.get("world_seed", 0)) == world.seed_value


func _upload_save(force: bool = false, done: Callable = Callable()) -> void:
	if not api.can_post() or _last_save.is_empty() or (_cloud_busy and not force):
		if done.is_valid():
			done.call(false)
		return
	_cloud_busy = true
	_cloud_dirty = false
	_cloud_timer = 0.0
	api.upload_save(float(_last_save.get("saved_at", 0.0)), _last_save, _on_uploaded.bind(done))


func _on_uploaded(ok: bool, data: Variant, done: Callable) -> void:
	_cloud_busy = false
	if ok and shared_props != null:
		shared_props.refresh_kit()   # MP4: the room reads your tools and skills from the save just made
	if ok and shared_building != null and shared_building.waiting_upload:
		shared_building.waiting_upload = false
		shared_building.refresh_ticket()   # MP6: and your pack, for what waited on it
	if not ok:
		if str(data.get("error", "")) == "newer_save_exists":
			# This survivor was played more recently in another browser.
			api.fetch_save(_on_cloud_checked)
		else:
			_cloud_dirty = true  # try again later
	if done.is_valid():
		done.call(ok)


## At startup (and on conflicts): if the server's save is newer than this
## browser's, switch to it. Otherwise upload this browser's progress.
func _on_cloud_checked(ok: bool, data: Variant) -> void:
	if not ok:
		return
	var cloud: Variant = data.get("save", null)
	var local_at := float(_last_save.get("saved_at", SaveGame.read().get("saved_at", 0.0)))
	if _save_fits(cloud) and float(data.get("saved_at", 0.0)) > local_at + 0.5:
		started = false
		SaveGame.write(cloud)
		hud.open_dialog("Loading your game",
			"Your survivor was played more recently in another browser. Loading that progress from the island server.",
			PackedStringArray(["Continue"]), _reload_after, "", 0, false)
	elif started and alive:
		save_game(false, true)


func _on_account_checked(_ok: bool, _data: Variant) -> void:
	pass  # api.username is now up to date


func _open_account() -> void:
	if not api.is_online():
		hud.toast("Accounts need a connection to the island server.")
		return
	if api.has_account():
		hud.open_dialog("Account",
			"Logged in as %s.\n\nYour game is saved on the island server as you play, so you can continue in any browser or on any device by logging in." % api.username,
			PackedStringArray(["Close", "Log out"]), _on_account_menu_logged_in)
	else:
		hud.open_dialog("Account",
			"Your game is saved in this browser and backed up on the island server.\n\nCreate an account to log in from any browser or device and pick up where you left off.",
			PackedStringArray(["Create account", "Log in", "Close"]), _on_account_menu)


func _on_account_menu(choice: int, _text: String) -> void:
	if choice == 0:
		hud.open_dialog("Create account", "Choose a username: 3 to 20 letters, numbers, - or _.",
			PackedStringArray(["Next", "Cancel"]), _on_new_username, "Username", 20)
	elif choice == 1:
		hud.open_dialog("Log in to another account?",
			"Logging in replaces the game in this browser with that account's game.",
			PackedStringArray(["Log in", "Cancel"]), _on_confirm_switch_login)


func _on_new_username(choice: int, text: String) -> void:
	if choice != 0 or text == "":
		return
	_new_username = text
	hud.open_dialog("Create account", "Choose a password for %s: at least 8 characters." % text,
		PackedStringArray(["Create account", "Cancel"]), _on_new_password, "Password", 100, true, true)


func _on_new_password(choice: int, text: String) -> void:
	if choice != 0 or text == "":
		return
	if text.length() < 8:
		hud.open_dialog("Create account", "That password is too short. Use at least 8 characters.",
			PackedStringArray(["Try again", "Cancel"]), _on_retry_new_password)
		return
	hud.open_dialog("Create account", "Creating your account…", PackedStringArray(), Callable(), "", 0, false)
	api.create_account(_new_username, text, _on_account_created)


func _on_retry_new_password(choice: int, _text: String) -> void:
	if choice == 0:
		_on_new_username(0, _new_username)


func _on_account_created(ok: bool, data: Variant) -> void:
	if ok:
		save_game(false, true)
		hud.open_dialog("Account created",
			"You're logged in as %s. Your game is saved on the island server.\n\nOn another browser or device, choose \"I have an account\" (or Esc → Account → Log in) and use this username and password." % api.username,
			PackedStringArray(["Great"]), Callable())
		return
	var reason: String = {
		"username_taken": "That username is taken. Try another.",
		"bad_username": "Usernames are 3 to 20 letters, numbers, - or _.",
		"bad_password": "Passwords need 8 to 100 characters.",
		"already_has_account": "This survivor already has an account.",
		"network": "Couldn't reach the island server.",
	}.get(str(data.get("error", "")), "Something went wrong (%s)." % str(data.get("error", "error")))
	hud.open_dialog("Couldn't create the account", reason, PackedStringArray(["Try again", "Cancel"]), _on_create_retry)


func _on_create_retry(choice: int, _text: String) -> void:
	if choice == 0:
		_on_account_menu(0, "")


func _on_account_menu_logged_in(choice: int, _text: String) -> void:
	if choice == 1:
		hud.open_dialog("Log out?",
			"Your game stays safe on the island server. This browser forgets it until you log in again.",
			PackedStringArray(["Log out", "Cancel"]), _on_confirm_log_out)


func _on_confirm_log_out(choice: int, _text: String) -> void:
	if choice != 0:
		return
	save_game()
	hud.open_dialog("Logging out", "Saving your game to the island server…", PackedStringArray(), Callable(), "", 0, false)
	_upload_save(true, _on_logout_uploaded)


func _on_logout_uploaded(ok: bool) -> void:
	if not ok:
		hud.open_dialog("Couldn't save to the server",
			"Your latest progress isn't on the island server yet, so logging out now could lose it. Try again in a moment.",
			PackedStringArray(["OK"]), Callable())
		return
	started = false
	api.log_out()
	SaveGame.erase()
	get_tree().reload_current_scene()


func _on_confirm_switch_login(choice: int, _text: String) -> void:
	if choice == 0:
		_start_login(false)


func _start_login(from_welcome: bool) -> void:
	hud.open_dialog("Log in", "Your username:", PackedStringArray(["Next", "Back"]),
		_on_login_name.bind(from_welcome), "Username", 20, not from_welcome)


func _on_login_name(choice: int, text: String, from_welcome: bool) -> void:
	if choice != 0 or text == "":
		if from_welcome:
			_show_welcome()
		return
	_login_name = text
	hud.open_dialog("Log in", "Password for %s:" % text, PackedStringArray(["Log in", "Back"]),
		_on_login_password.bind(from_welcome), "Password", 100, not from_welcome, true)


func _on_login_password(choice: int, text: String, from_welcome: bool) -> void:
	if choice != 0 or text == "":
		if from_welcome:
			_show_welcome()
		return
	hud.open_dialog("Log in", "Checking with the island server…", PackedStringArray(), Callable(), "", 0, false)
	api.log_in(_login_name, text, _on_logged_in.bind(from_welcome))


func _on_logged_in(ok: bool, data: Variant, from_welcome: bool) -> void:
	if not ok:
		var reason: String = {
			"wrong_login": "That username and password don't match.",
			"too_many_attempts": "Too many wrong tries. Wait 15 minutes and try again.",
			"network": "Couldn't reach the island server.",
		}.get(str(data.get("error", "")), "Login failed (%s)." % str(data.get("error", "error")))
		hud.open_dialog("Couldn't log in", reason, PackedStringArray(["Try again", "Back"]),
			_on_login_retry.bind(from_welcome), "", 0, false)
		return
	hud.open_dialog("Log in", "Welcome back, %s. Fetching your game…" % api.player_name,
		PackedStringArray(), Callable(), "", 0, false)
	api.fetch_save(_on_login_save)


func _on_login_retry(choice: int, _text: String, from_welcome: bool) -> void:
	if choice == 0:
		_start_login(from_welcome)
	elif from_welcome:
		_show_welcome()


func _on_login_save(ok: bool, data: Variant) -> void:
	started = false  # don't let an autosave overwrite what we load
	var cloud: Variant = data.get("save", null) if ok else null
	if _save_fits(cloud):
		SaveGame.write(cloud)
	else:
		# The account has no game yet: keep this browser's progress, as a new run.
		var local := SaveGame.read()
		if not local.is_empty():
			local["run_id"] = ""
			SaveGame.write(local)
	get_tree().reload_current_scene()


# ---------- Pause menu ----------

func _open_menu() -> void:
	if not hud.menus_classic:
		_menu_from = "pause"
		hud.show_menu("pause", _pause_model(), _on_menu_action)   # Phase 8E
		return
	var life := day - life_start_day
	hud.open_dialog("Paused",
		"%s, day %d.\nThis survivor has lived %d full day%s.\n\nThe game saves by itself every few seconds, at dawn, and when you close or reload the page." % [island_name, day, life, "" if life == 1 else "s"],
		PackedStringArray(["Resume", "Save now", "Account", "Settings", "Start over"]), _on_menu)


# ---------- Phase 8E: menus (GRAPHICS_PHASE_8E_MENUS_SETTINGS.md) ----------
# The title screen, pause menu, settings and save screen (hud_menus.gd). Their
# buttons call what the old dialogs called; nothing here changes what saving,
# loading, starting over or a setting does. ?menusUI=0 brings back the dialogs.

var _menu_from := "pause"   # where Settings and Save go back to: "title" or "pause"
var _confirm_yes := Callable()
var _confirm_back := ""


func _open_title() -> void:
	_menu_from = "title"
	hud.show_menu("title", _title_model(), _on_menu_action)


func _title_model() -> Dictionary:
	var items := []
	var ask := api.player_name == "" and not started
	if ask:
		items.append({"icon": "torch", "label": "Begin", "detail": "Wake on the shore", "action": "begin"})
		items.append({"icon": "m_person", "label": "Your survivor", "detail": "Armour, colours, hair", "action": "char_look"})   # PE1 step 2
		if api.is_online():
			items.append({"icon": "m_person", "label": "I have an account", "detail": "Log in", "action": "login"})
		items.append({"icon": "m_cog", "label": "Settings", "action": "settings"})
		if is_desktop():
			items.append({"icon": "m_door", "label": "Quit", "action": "quit_game"})
		return {"ask_name": true, "items": items,
			"subtitle": "You wake on the cold sand of %s. Others have washed up here before you, and some never left." % island_name}
	var save := SaveGame.read() if not started else _last_save
	var detail := "Day %d" % day
	if save.has("saved_at"):
		detail += "  ·  saved " + _ago(float(save["saved_at"]))
	items.append({"icon": "torch", "label": "Continue", "detail": detail, "action": "continue"})
	items.append({"icon": "m_scroll", "label": "Save and load", "detail": "Your save, load it, or start over", "action": "saves"})
	items.append({"icon": "m_person", "label": "Your survivor", "detail": "Armour, colours, hair", "action": "char_look"})   # PE1 step 2
	items.append({"icon": "m_cog", "label": "Settings", "detail": "Sound, graphics, controls", "action": "settings"})
	if api.is_online():
		items.append({"icon": "m_horn", "label": "Multiplayer", "detail": "Lobbies and invitations", "action": "mp_open"})   # MP3
		items.append({"icon": "m_person", "label": "Account", "detail": api.username if api.has_account() else "Play on any device", "action": "account"})
	if is_desktop():
		items.append({"icon": "m_door", "label": "Quit", "action": "quit_game"})
	return {"ask_name": false, "items": items,
		"subtitle": "Welcome back, %s.  %s, day %d." % [api.player_name, island_name, day]}


func _pause_model() -> Dictionary:
	var life := day - life_start_day
	var items := [
		{"icon": "torch", "label": "Resume", "detail": "Esc", "action": "resume"},
		{"icon": "m_scroll", "label": "Save game", "detail": ("Saved " + _ago(float(_last_save["saved_at"]))) if _last_save.has("saved_at") else "Save now", "action": "save", "enabled": started and alive},
		{"icon": "b_chest", "label": "Load game", "detail": "Your save, load it, or start over", "action": "saves"},
		{"icon": "m_person", "label": "Your survivor", "detail": "Armour, colours, hair", "action": "char_look"},   # PE1 step 2
		{"icon": "m_cog", "label": "Settings", "detail": "Sound, graphics, controls", "action": "settings"},
	]
	if use_objectives and not hud.character_classic and started:
		var waiting: int = obj.claimable()
		items.insert(1, {"icon": "m_scroll", "label": "Journal", "action": "journal",
			"detail": "J · objectives and milestones" + (" · %d reward%s to claim" % [waiting, "" if waiting == 1 else "s"] if waiting > 0 else "")})
	if use_quests and not hud.character_classic and started:
		var main_q: String = quests.current_main()
		items.insert(1, {"icon": "m_horn", "label": "Quest log", "action": "quests",
			"detail": "L · " + (Quests.quest(main_q)["title"] if main_q != "" else "quests and missions")})
	if use_unlockables and not hud.character_classic and started:
		var fresh: int = unlocks.new.size()
		items.insert(1, {"icon": "b_beacon", "label": "Catalogue", "action": "catalogue",
			"detail": "U · %d of %d unlocked" % [unlocks.unlocked.size(), Unlocks.UNLOCKS.size()] + (" · %d new" % fresh if fresh > 0 else "")})
	if use_rewards and not hud.character_classic and started:
		items.insert(1, {"icon": "gold", "label": "Rewards", "action": "rewards",
			"detail": "O · %d of %d achievements · %d rewards earned" % [_achievements_done(), Rewards.ACHIEVEMENTS.size(), rewards.claimed.size()]})
	if api.is_online():
		items.append({"icon": "m_person", "label": "Account", "detail": api.username if api.has_account() else "Play on any device", "action": "account"})
	items.append({"icon": "m_door", "label": "Main menu", "detail": "Saves first", "action": "main_menu"})
	if is_desktop():
		items.append({"icon": "m_door", "label": "Quit", "detail": "Saves first", "action": "quit_game"})
	if api.is_online():   # MP3
		var in_room: bool = net != null and net.is_joined()
		items.insert(1, {"icon": "m_horn", "label": "Party" if in_room else "Multiplayer", "action": "mp_open",
			"detail": ("%s · %d here" % [str(net.lobby.get("name", net.room)), net.members.size()]) if in_room else "Lobbies and invitations"})
	return {"items": items, "subtitle": "%s, day %d. This survivor has lived %d full day%s." % [island_name, day, life, "" if life == 1 else "s"]}


func _settings_model() -> Dictionary:
	var audio_rows := [
		{"kind": "toggle", "label": "Sound effects", "about": "Tools, footsteps, fights and fires", "on": audio.sound_on, "action": "set:sound"},
		{"kind": "toggle", "label": "Music", "about": "The day and night music", "on": audio.music_on, "action": "set:music"},
	]
	if voice != null and Voice.use_voice:
		var can := Voice.can_speak()
		audio_rows.append({"kind": "toggle", "label": "Voices", "about": "People speak their lines in a conversation (with sound effects on)", "on": voice.enabled, "action": "set:voice"})
		audio_rows.append({"kind": "toggle", "label": "Voice style", "about": "Spoken: this device's own voices" + ("" if can else " (none found here: a murmur instead)") + ". Murmur: a soft made-up murmur.",
			"on": voice.spoken, "labels": ["Spoken", "Murmur"], "enabled": voice.enabled, "action": "set:voice_style"})
	if ambience:
		audio_rows.append({"kind": "toggle", "label": "Ambience", "about": "Wind, sea, rain and the village", "on": ambience.enabled, "action": "set:ambience"})
		audio_rows.append({"kind": "slider", "label": "Ambience volume", "about": "Louder or quieter than the rest",
			"min": -40.0, "max": 6.0, "value": ambience.volume_db, "value_text": "%+d dB" % int(round(ambience.volume_db)),
			"enabled": ambience.enabled, "action": "vol:ambience"})
	var gfx_rows := []
	if weather_ctl or effects:
		gfx_rows.append({"kind": "toggle", "label": "Weather effects", "about": "Light: fewer rain, snow, leaf and ember particles, for slower devices",
			"on": not atmosphere_light, "labels": ["Full", "Light"], "action": "set:weather"})
	gfx_rows.append({"kind": "toggle", "label": "Camera", "about": "Also V while playing", "on": not first_person,
		"labels": ["Strategy", "First person"], "action": "set:camera"})
	if is_desktop():
		gfx_rows.append({"kind": "toggle", "label": "Display", "about": "Also F11 or Alt+Enter. In a window, drag its edges to resize; the interface scales with it.",
			"on": not is_fullscreen(), "labels": ["Window", "Full screen"], "action": "set:fullscreen"})
		gfx_rows.append({"kind": "info", "label": "Renderer", "about": "Godot 4 Compatibility (OpenGL 3.3 on the desktop)"})
	else:
		gfx_rows.append({"kind": "info", "label": "Display", "about": "Fills the browser tab or window; the interface scales with it. No separate resolution."})
		gfx_rows.append({"kind": "info", "label": "Renderer", "about": "Godot 4 Compatibility (WebGL 2 in the browser)"})
	var keys := []
	for pair in [["Move", "move_up"], ["Use, chop, pick", "interact"], ["Attack", "attack"], ["Jump", "jump"], ["Sprint", "sprint"], ["Eat", "eat"],
			["Healing salve", "use_salve"], ["Inventory", "inventory"], ["Character", "character"], ["Journal", "journal"], ["Quest log", "quests"], ["Catalogue", "catalogue"], ["Rewards", "rewards"], ["Map", "map"], ["Build", "build"],
			["Take down", "demolish"], ["Campfire", "craft_campfire"], ["Torch", "craft_torch"], ["Army: follow / guard", "army"],
			["Whole army", "select_army"], ["Formation", "formation"], ["First person", "view"], ["Leave a note", "write_note"],
			["Leave a stash", "leave_stash"], ["Block (in front)", "block"], ["Send soldiers", "#Middle click"],
			["Free cursor", "#Hold Alt"], ["Help", "help"], ["Pause", "menu"]]:
		var k := str(pair[1])
		keys.append([pair[0], "W A S D / arrows" if k == "move_up" else (k.trim_prefix("#") if k.begins_with("#") else _keys_of(k))])
	return {"tabs": {"audio": audio_rows, "graphics": gfx_rows,
		"controls": [{"kind": "keys", "list": keys, "note": "Keys can't be changed: the game has no key rebinding yet. Hotbar: 1 to 5."}]}}


func _keys_of(action: String) -> String:
	var out := PackedStringArray()
	if InputMap.has_action(action):
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				out.append(OS.get_keycode_string((ev as InputEventKey).physical_keycode))
			elif ev is InputEventMouseButton:
				var bi := (ev as InputEventMouseButton).button_index
				out.append("Left click" if bi == MOUSE_BUTTON_LEFT else ("Right click (hold)" if bi == MOUSE_BUTTON_RIGHT else "Mouse"))
	return " / ".join(out)


func _saves_model() -> Dictionary:
	var save := SaveGame.read()
	var slot := {}
	if _save_fits(save):
		var p: Dictionary = save.get("player", {})
		var sday := int(save.get("day", 1))
		var lived := sday - int(save.get("life_start_day", 1))
		var backed := "Only in this browser (offline)"
		if api.has_account():
			backed = "On the island server too, as %s" % api.username
		elif api.can_post():
			backed = "On the island server too (no account: this browser only can load it)"
		slot = {"title": api.player_name if api.player_name != "" else "Your survivor",
			"subtitle": "%s  ·  day %d" % [island_name, sday],
			"facts": [["Saved", "%s  (%s)" % [_ago(float(save.get("saved_at", 0.0))), Time.get_datetime_string_from_unix_time(int(save.get("saved_at", 0.0)), true)]],
				["This survivor", "has lived %d full day%s" % [lived, "" if lived == 1 else "s"]],
				["Health", "%d / 100   ·   army %d   ·   buildings %d" % [int(float(p.get("health", 100.0))), (save.get("soldiers", []) as Array).size(), (save.get("structures", []) as Array).size()]],
				["Backed up", backed]]}
	var items := [
		{"icon": "m_scroll", "label": "Save now", "detail": "Replace this save with the game as it is now (as the automatic save does)", "action": "save", "enabled": started and alive},
		{"icon": "b_chest", "label": "Load", "detail": "Go back to this save (asks first)", "action": "load", "enabled": not slot.is_empty()},
		{"icon": "m_door", "label": "Start over", "detail": "Delete this save and wake as a new survivor (asks first)", "action": "new_game", "danger": true},
	]
	return {"slot": slot, "items": items, "notes": [
		"Save now replaces the save with this same game, as the automatic save does every few seconds.",
		"Load goes back to the save, and anything since it is lost. Start over deletes it. Both ask first."]}


func _ago(t: float) -> String:
	if t <= 0.0:
		return "never"
	var s := int(Time.get_unix_time_from_system() - t)
	if s < 10:
		return "just now"
	if s < 60:
		return "%d seconds ago" % s
	if s < 3600:
		return "%d minute%s ago" % [s / 60, "" if s / 60 == 1 else "s"]
	if s < 86400:
		return "%d hour%s ago" % [s / 3600, "" if s / 3600 == 1 else "s"]
	return "%d day%s ago" % [s / 86400, "" if s / 86400 == 1 else "s"]


func _show_screen(screen: String, keep_focus := false) -> void:
	match screen:
		"title":
			hud.show_menu("title", _title_model(), _on_menu_action, keep_focus)
		"pause":
			hud.show_menu("pause", _pause_model(), _on_menu_action, keep_focus)
		"settings":
			hud.show_menu("settings", _settings_model(), _on_menu_action, keep_focus)
		"saves":
			hud.show_menu("saves", _saves_model(), _on_menu_action, keep_focus)
		"lobby", "mp":
			lobby_ui.open_menu()   # MP3

func _ask_confirm(title: String, body: String, yes: String, on_yes: Callable, danger := true) -> void:
	_confirm_back = hud.menu_screen()
	_confirm_yes = on_yes
	hud.show_menu("confirm", {"title": title, "body": body, "yes": yes, "no": "Cancel", "danger": danger, "focus": 1}, _on_menu_action)


## Every button of the menus. Each calls what the old dialogs called.
func _on_menu_action(action: String) -> void:
	var screen := hud.menu_screen()
	# MP3: the multiplayer screens' buttons (lobby_ui.gd).
	if lobby_ui != null and (screen in ["mp", "lobby"] or action.begins_with("mp_") or action.begins_with("lb_")):
		if action == "mp_open" and screen == "title" and not started:
			hud.hide_menu()
			_begin_run()   # (into the game behind the menus, as Continue would)
		lobby_ui.on_action(action)
		return
	if action == "quit_game":   # the desktop app
		quit_game()
		return
	if action == "char_look":   # PE1 step 2: the character screen, then back to this menu
		var back := screen
		hud.open_creator(Player.appearance, func(saved: bool, look: Dictionary) -> void:
			if saved:
				set_appearance(look)
				hud.toast("Your survivor's look is saved.")
			if back == "title":
				_open_title()
			elif back == "pause":
				hud.show_menu("pause", _pause_model(), _on_menu_action))
		return
	var a := action.trim_suffix("<").trim_suffix(">")
	var step := 0
	if action.ends_with("<"):
		step = -1
	elif action.ends_with(">"):
		step = 1
	var value := NAN
	if "=" in a:
		value = a.get_slice("=", 1).to_float()
		a = a.get_slice("=", 0)
	match a:
		"begin":
			var typed := hud.menu_name()
			hud.hide_menu()
			_on_name_chosen(0, typed)
		"login":
			_on_name_chosen(1, "")
		"continue":
			hud.hide_menu()
			if not started:
				_begin_run()
		"resume":
			hud.hide_menu()
		"journal":   # Phase 12B
			hud.hide_menu()
			_open_journal()
		"quests":   # Phase 12C
			hud.hide_menu()
			_open_quests()
		"catalogue":   # Phase 12D
			hud.hide_menu()
			_open_catalogue()
		"rewards":   # Phase 12E
			hud.hide_menu()
			_open_rewards()
		"settings", "saves":
			if screen in ["title", "pause"]:
				_menu_from = screen
			if a == "settings":
				hud._menu_view.tab = "audio"   # settings open on the Sound tab
			_show_screen(a)
		"account":
			_open_account()
		"main_menu":
			save_game(false, true)
			_open_title()
		"save":
			save_game(false, true)
			# The file holds what was just saved (its time, to JSON's precision), or saving failed.
			var ok := not _last_save.is_empty() and absf(float(SaveGame.read().get("saved_at", -1.0)) - float(_last_save.get("saved_at", -2.0))) < 0.01
			_show_screen(screen, true)
			hud.menu_message("Game saved." if ok else "Couldn't save: this browser may be blocking storage.", ok)
		"load":
			var at := float(SaveGame.read().get("saved_at", 0.0))
			_ask_confirm("Load your save?", "The game goes back to your save from %s. Anything you did since then is lost." % _ago(at),
				"Load", func():
					started = false   # nothing saves over it on the way out
					get_tree().reload_current_scene())
		"new_game":
			_ask_confirm("Start over?",
				"This deletes your save on this browser: your survivor, your campfires, your bags and every tree you've cut. Graves, notes and stashes on the island server stay.",
				"Delete my save", func(): _on_start_over(0, ""))
		"yes":
			var cb := _confirm_yes
			_confirm_yes = Callable()
			if cb.is_valid():
				cb.call()
		"no":
			_confirm_yes = Callable()
			_show_screen(_confirm_back)
		"back":
			match screen:
				"settings", "saves":
					_show_screen(_menu_from)
				"confirm":
					_confirm_yes = Callable()
					_show_screen(_confirm_back)
				"pause":
					hud.hide_menu()
		"tab:audio", "tab:graphics", "tab:controls":
			hud._menu_view.tab = a.trim_prefix("tab:")
			_show_screen("settings", true)
		"set:sound":
			audio.set_sound(not audio.sound_on)
			_show_screen("settings", true)
		"set:music":
			audio.set_music(not audio.music_on)
			_show_screen("settings", true)
		"set:voice", "set:voice_style":
			if voice != null:
				if a == "set:voice":
					voice.enabled = not voice.enabled
				else:
					voice.spoken = not voice.spoken
				voice.stop()
				var vc := ConfigFile.new()
				vc.load(SETTINGS_PATH)
				vc.set_value("voice", "on", voice.enabled)
				vc.set_value("voice", "spoken", voice.spoken)
				vc.save(SETTINGS_PATH)
			_show_screen("settings", true)
		"set:ambience":
			if ambience:
				ambience.set_enabled(not ambience.enabled)
			_show_screen("settings", true)
		"set:weather":
			set_atmosphere_light(not atmosphere_light)
			_show_screen("settings", true)
		"set:fullscreen":
			set_fullscreen(not is_fullscreen())
			_show_screen("settings", true)
		"set:camera":
			set_first_person(not first_person)
			_show_screen("settings", true)
		"vol:ambience":
			if ambience:
				ambience.set_volume_db(value if not is_nan(value) else ambience.volume_db + 2.0 * step)
			_show_screen("settings", true)


func _on_menu(choice: int, _text: String) -> void:
	if choice == 1:
		save_game(false, true)
		hud.toast("Game saved." if not api.can_post() else "Game saved, here and on the island server.")
	elif choice == 2:
		_open_account()
	elif choice == 3:
		_open_settings()
	elif choice == 4:
		hud.open_dialog("Start over?",
			"This deletes your save on this browser: your survivor, your campfires, your bags and every tree you've cut. Graves, notes and stashes on the island server stay.",
			PackedStringArray(["Delete my save", "Cancel"]), _on_start_over)


func _on_start_over(choice: int, _text: String) -> void:
	if choice != 0:
		return
	started = false  # stops any further autosave
	SaveGame.erase()
	if api.can_post():
		# Replace the copy on the server too, or the next visit would bring it back.
		var blank := {"version": SaveGame.VERSION, "world_seed": world.seed_value, "reset": true,
			"saved_at": Time.get_unix_time_from_system()}
		api.upload_save(blank["saved_at"], blank, _reload_after)
	else:
		get_tree().reload_current_scene()


## Reloads the game. Used both after a dialog button and after a server reply.
func _reload_after(_a: Variant = null, _b: Variant = null) -> void:
	get_tree().reload_current_scene()


# ---------- Saving ----------

## Writes the save file. With `respawn`, saves the state after death instead:
## a fresh survivor at the last campfire and a bag with what was carried.
func save_game(respawn: bool = false, upload: bool = false) -> void:
	if not started or bench_mode:
		return
	_save_timer = 0.0
	var fires := []
	for fire in campfires:
		if fire.owner_name == "":
			fires.append({"pos": [fire.pos.x, fire.pos.y], "fuel": fire.fuel})
	var bags := []
	for t in traces:
		if t.kind == "bag":
			bags.append(t.data)
	var data := {
		"version": SaveGame.VERSION,
		"world_seed": world.seed_value,
		"island": ISLAND_ID,
		"saved_at": Time.get_unix_time_from_system(),
		"day": day,
		"clock": clock,
		"life_start_day": life_start_day,
		"run_id": run_id,
		"home": [home.x, home.y] if home != Vector2.INF else null,
		"props": world.export_changes(),
		"fires": fires,
		"bags": bags,
		"read": _read_ids.keys(),
		"map": world.export_explored(),
		"places": {"found": poi_found.keys(), "looted": poi_looted.keys(), "shrine_days": shrine_days},
		"structures": _export_structures(),
		"facings": _export_facings() if use_build_system else _facings_raw,   # Phase 14A (buildings turned with R)
		"upgrades": _export_upgrades() if use_upgrades else _upgrades_raw,   # Phase 14C
		"mp_owners": _mp_owners.duplicate(),   # MP6: who built what in a shared session (player ids)
		"mp_trades": mp_trades.duplicate(),    # MP7: trades and gifts applied to your pack (so none is applied twice)
		"appearance": Player.Appearance.clean(Player.appearance),   # PE1 step 2: how you look (cosmetic)
		"soldiers": _export_soldiers(),
		"army_mode": army_mode,
		"formation": formation,
		"raids": {"cleared": camps_cleared.duplicate(), "found": camps_found.keys(), "purged_day": purged_day},
		"village": {"settlers": _export_settlers(), "taxes": taxes_last},
		"boats": _export_boats(),
		"horses": {"tame": _export_horses(),
			"riding": tame_horses.find(riding_horse) if riding_horse != null else -1, "taken": horses_taken.keys()},
		"sailing": boats.find(sailing) if sailing != null else -1,
		# Phase 12A: beside "player", so a death (which rewrites "player") keeps it.
		"progression": prog.to_dict() if use_progression else _prog_raw,
		"objectives": obj.to_dict() if use_objectives else _obj_raw,   # Phase 12B (kept through a death too)
		"quests": quests.to_dict() if use_quests else _quests_raw,   # Phase 12C (likewise)
		"story": story.to_dict() if use_story else _story_raw,   # Phase 16A (likewise)
		"dialogue": dialogue.to_dict() if use_dialogue else _dialogue_raw,   # Phase 16C (likewise)
		"unlocks": unlocks.to_dict() if use_unlockables else _unlocks_raw,   # Phase 12D (likewise)
		"rewards": rewards.to_dict() if use_rewards else _rewards_raw,   # Phase 12E (likewise)
		"player": {
			"pos": [player.pos.x, player.pos.y],
			"facing": [player.facing.x, player.facing.y],
			"health": player.health,
			"hunger": player.hunger,
			"warmth": player.warmth,
			"sanity": player.sanity,
			"inventory": player.inventory.duplicate(),
			"spear": player.has_spear,
			"tools": _tools_owned(),
			"gear": {"spear": player.spear_tier, "sword": player.sword_tier, "armour": player.armour_tier, "shield": player.shield_tier},
			"equipped": player.equipped,
			"armour_on": player.armour_on,
			"lantern_on": player.lantern_on,
			"torch": player.torch_time,
		},
	}
	if respawn:
		var items := {}
		for item in player.inventory:
			if int(player.inventory[item]) > 0:
				items[item] = int(player.inventory[item])
		for tool in _tools_owned():
			if not tool in ["spear", "iron_spear", "armour"]:  # gear goes in by tier, below
				items[tool] = 1
		for kind in Gear.KINDS:
			if _gear_tier(kind) >= 0 and (kind != "shield" or Player.use_shields):
				items["gear_" + kind] = _gear_tier(kind) + 1
		if not items.is_empty():
			bags.append({
				"id": "bag-%d" % Time.get_ticks_usec(), "kind": "bag",
				"x": player.pos.x, "y": player.pos.y, "items": items, "player_name": api.player_name,
			})
		var wake := world.cell_center(world.spawn_cell)
		if home != Vector2.INF:
			for offset in [Vector2(24, 0), Vector2(-24, 0), Vector2(0, 24), Vector2(0, -24)]:
				if world.is_walkable(home + offset):
					wake = home + offset
					break
		data["player"] = {
			"pos": [wake.x, wake.y], "facing": [0.0, 1.0], "health": 100.0, "hunger": 80.0,
			"warmth": 100.0, "sanity": 100.0, "inventory": {}, "spear": false, "tools": [], "torch": 0.0,
		}
		data["run_id"] = ""
		data["sailing"] = -1
		data["life_start_day"] = day
	if not _mp_props_own.is_empty():
		# MP4: your own felled trees and searched places are what's saved, not the host's.
		data["props"] = _mp_props_own["props"]
		data["places"]["looted"] = _mp_props_own["looted"].keys()
	if _mp_visiting:
		# MP2: in the host's settlement, your own is what's saved (as it was set aside).
		for key in ["structures", "facings", "upgrades"]:
			data[key] = _mp_own.get(key, data[key])
		data["mp_owners"] = _mp_own.get("owners", {})
		var own_home: Vector2 = _mp_own.get("home", Vector2.INF)
		data["home"] = [own_home.x, own_home.y] if own_home != Vector2.INF else null
		var keep := settlers
		settlers = _mp_own.get("settlers", [])
		data["village"]["settlers"] = _export_settlers()
		settlers = keep
	SaveGame.write(data)
	_last_save = data
	_cloud_dirty = true
	if upload:
		_upload_save(true)


## Restores a save. Returns false (and changes nothing) if there is none.
# ---------- PE1 step 2: your look (character_creator.gd) ----------

var _look_from_url := false   # (developer URL options: tried, never saved)


## The look this browser keeps (user://profile.cfg, [appearance] look), or {}.
## On the web also in localStorage, written at once (the file reaches the
## browser's storage only later: save_game.gd), which is read first.
const LOOK_WEB_KEY := "islander_look"
func _profile_look() -> Dictionary:
	var web := SaveGame.read_web_copy(LOOK_WEB_KEY)
	if not web.is_empty():
		return web
	var cfg := ConfigFile.new()
	cfg.load(Api.PROFILE_PATH)
	var v: Variant = cfg.get_value("appearance", "look", {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


## A new look, chosen in the character screen: shown at once, kept in this browser,
## saved (and so sent to the cloud save and, in a room, to the other players).
func set_appearance(new_look: Dictionary) -> void:
	Player.appearance = Player.Appearance.clean(new_look)
	_look_from_url = false
	if player != null:
		player.set_look(Player.appearance)
	var cfg := ConfigFile.new()
	cfg.load(Api.PROFILE_PATH)
	SaveGame.write_web_copy(LOOK_WEB_KEY, JSON.stringify(Player.appearance))
	cfg.set_value("appearance", "look", Player.appearance)
	cfg.save(Api.PROFILE_PATH)
	_save_timer = SAVE_INTERVAL - 1.0   # (saved within a second)


func _apply_save(save: Dictionary) -> bool:
	if save.is_empty() or int(save.get("version", 0)) != SaveGame.VERSION:
		return false
	if int(save.get("world_seed", 0)) != world.seed_value:
		return false
	day = maxi(int(save.get("day", 1)), 1)
	world.set_season(season_of(day))
	clock = clampf(float(save.get("clock", clock)), 0.0, DAY_LENGTH - 0.01)
	life_start_day = clampi(int(save.get("life_start_day", day)), 1, day)
	run_id = str(save.get("run_id", ""))
	home = _to_vec(save.get("home", null))
	var changes: Variant = save.get("props", {})
	if typeof(changes) == TYPE_DICTIONARY:
		world.import_changes(changes)

	var p: Variant = save.get("player", {})
	if typeof(p) == TYPE_DICTIONARY:
		var pos := _to_vec(p.get("pos", null))
		if pos != Vector2.INF and (world.is_walkable(pos) or world.player_can_be_at(pos, 0) or world.player_can_be_at(pos, 1)):
			player.pos = pos   # (Phase 14B: or on a building's floor)
		var facing := _to_vec(p.get("facing", null))
		if facing != Vector2.INF and facing.length() > 0.1:
			player.facing = facing.normalized()
		player.health = clampf(float(p.get("health", 100.0)), 1.0, 100.0)
		player.hunger = clampf(float(p.get("hunger", 100.0)), 0.0, 100.0)
		player.warmth = clampf(float(p.get("warmth", 100.0)), 0.0, 100.0)
		player.sanity = clampf(float(p.get("sanity", 100.0)), 0.0, 100.0)
		var inv: Variant = p.get("inventory", {})
		if typeof(inv) == TYPE_DICTIONARY:
			for item in player.inventory.keys():
				player.inventory[item] = maxi(int(inv.get(item, 0)), 0)
		player.has_spear = bool(p.get("spear", false))
		for tool in p.get("tools", []):
			if TOOLS.has(str(tool)):
				player.set(TOOLS[str(tool)], true)
		# Newer saves store each piece of gear by tier; that's exact, so it wins
		# over the old yes/no flags above.
		var gear: Variant = p.get("gear", {})
		if typeof(gear) == TYPE_DICTIONARY and not gear.is_empty():
			player.spear_tier = clampi(int(gear.get("spear", -1)), -1, Gear.SPEAR.size() - 1)
			player.sword_tier = clampi(int(gear.get("sword", -1)), -1, Gear.SWORD.size() - 1)
			player.armour_tier = clampi(int(gear.get("armour", -1)), -1, Gear.ARMOUR.size() - 1)
			player.shield_tier = clampi(int(gear.get("shield", -1)), -1, Gear.SHIELD.size() - 1)   # Phase 12D
		player.equipped = "hands"
		player.equip(str(p.get("equipped", "hands")))
		player.armour_on = bool(p.get("armour_on", true))
		player.lantern_on = bool(p.get("lantern_on", true))
		player.torch_time = maxf(float(p.get("torch", 0.0)), 0.0)

	# Phase 12A: saves from before 12A have none: a fresh level-1 survivor.
	_prog_raw = save.get("progression", null)
	prog = Progression.from_dict(_prog_raw)
	_apply_progression()

	var map_hex: Variant = save.get("map", "")
	if typeof(map_hex) == TYPE_STRING and map_hex != "":
		world.import_explored(map_hex)
	var places: Variant = save.get("places", {})
	if typeof(places) == TYPE_DICTIONARY:
		for id in places.get("found", []):
			poi_found[str(id)] = true
		for id in places.get("looted", []):
			poi_looted[str(id)] = true
		var days: Variant = places.get("shrine_days", {})
		if typeof(days) == TYPE_DICTIONARY:
			for id in days:
				shrine_days[str(id)] = int(days[id])
	for id in save.get("read", []):
		_read_ids[str(id)] = true
	for f in save.get("fires", []):
		if typeof(f) != TYPE_DICTIONARY:
			continue
		var pos := _to_vec(f.get("pos", null))
		if pos == Vector2.INF:
			continue
		_add_campfire(pos, clampf(float(f.get("fuel", 0.0)), 0.0, Campfire.MAX_FUEL), "")
	for b in save.get("bags", []):
		if typeof(b) == TYPE_DICTIONARY:
			_spawn_trace(b)
	# Phase 14A: facings ("x,y": quarter turns; none in saves from before 14A: as before).
	_facings_raw = save.get("facings", null)
	_mp_owners = save.get("mp_owners", {}) if typeof(save.get("mp_owners", {})) == TYPE_DICTIONARY else {}   # MP6
	# PE1 step 2: your look (none in saves from before: the one this browser keeps).
	if typeof(save.get("appearance", null)) == TYPE_DICTIONARY and not _look_from_url:
		Player.appearance = Player.Appearance.clean(save["appearance"])
		if player != null:
			player.set_look(Player.appearance)
	mp_trades = []   # MP7
	for x in save.get("mp_trades", []) if typeof(save.get("mp_trades", [])) == TYPE_ARRAY else []:
		if typeof(x) == TYPE_STRING and mp_trades.size() < 16:
			mp_trades.append(x)
	var facings: Dictionary = _facings_raw if typeof(_facings_raw) == TYPE_DICTIONARY else {}
	# Phase 14B: the save keeps each building's own tile, as always. Those you
	# walk into spread over the tiles round it once the rest stand (so a wall
	# saved beside one keeps its place), in the save's order, each where its
	# tiles are clear (and not over another saved building's own tile);
	# otherwise it stays one tile with its old model ("compact"). The same save
	# loads the same way every time; nothing in it changes.
	var rows: Array = []
	var reserved := {}
	for st in save.get("structures", []):
		if typeof(st) == TYPE_ARRAY and st.size() >= 4 and Structure.TYPES.has(str(st[2])):
			rows.append(st)
			reserved[Vector2i(int(st[0]), int(st[1]))] = true
	rooms_compact = 0
	for pass_rooms in [false, true]:
		for st in rows:
			if Structure.can_enter(str(st[2])) != pass_rooms:
				continue
			var cell := Vector2i(int(st[0]), int(st[1]))
			if world.can_build(cell):
				var items: Variant = st[4] if st.size() > 4 else {}
				var turned := int(facings.get("%d,%d" % [cell.x, cell.y], 0)) if use_build_system else 0
				var as_room: bool = pass_rooms and _room_problem(str(st[2]), cell, Catalog.turn(turned, 0) if Catalog.can_turn(str(st[2])) else 0, true, reserved) == ""
				if pass_rooms and not as_room:
					rooms_compact += 1
				var built := _add_structure(str(st[2]), cell, float(st[3]), items if typeof(items) == TYPE_DICTIONARY else {}, turned, as_room)
				if st.size() > 5 and built.kind == "field":
					built.set_growth(float(st[5]))
	# (Back in the save's order, so the next save writes the rows as they were.)
	var ordered := {}
	for st in rows:
		var oc := Vector2i(int(st[0]), int(st[1]))
		if buildings.has(oc) and not ordered.has(oc):
			ordered[oc] = buildings[oc]
	for oc in buildings:
		if not ordered.has(oc):
			ordered[oc] = buildings[oc]
	buildings = ordered
	# Phase 14C: levels, and work under way ("x,y": [level, building to, seconds left]).
	# A save from before 14C has none: every building at level 1, as it was.
	_upgrades_raw = save.get("upgrades", null)
	if use_upgrades and typeof(_upgrades_raw) == TYPE_DICTIONARY:
		for key in _upgrades_raw:
			var parts := str(key).split(",")
			var row: Variant = _upgrades_raw[key]
			if parts.size() != 2 or typeof(row) != TYPE_ARRAY or (row as Array).size() < 3:
				continue
			var ub: Structure = buildings.get(Vector2i(int(parts[0]), int(parts[1])))
			if ub == null or not Upgrades.has(ub.kind):
				continue
			var hp_now := ub.hp
			ub.set_level(Upgrades.clean_level(row[0]))
			ub.hp = minf(hp_now, ub.full_hp())   # (the health saved, at its level)
			var to := int(row[1]) if typeof(row[1]) in [TYPE_INT, TYPE_FLOAT] else 0
			if to == ub.level + 1 and to <= Upgrades.MAX_LEVEL:
				ub.set_work(to, clampf(float(row[2]) if typeof(row[2]) in [TYPE_INT, TYPE_FLOAT] else 0.0, 0.0, float(Upgrades.BUILD_TIME[to])))
	army_mode = "guard" if str(save.get("army_mode", "follow")) == "guard" else "follow"
	var raids: Variant = save.get("raids", {})
	if typeof(raids) == TYPE_DICTIONARY:
		var cleared: Variant = raids.get("cleared", {})
		if typeof(cleared) == TYPE_DICTIONARY:
			for k in cleared:
				camps_cleared[str(k)] = int(cleared[k])
		for k in raids.get("found", []):
			camps_found[str(k)] = true
		purged_day = int(raids.get("purged_day", 0))
	var village: Variant = save.get("village", {})
	if typeof(village) == TYPE_DICTIONARY:
		taxes_last = int(village.get("taxes", 0))
		for row in village.get("settlers", []):
			if typeof(row) == TYPE_ARRAY and row.size() >= 7:
				_spawn_settler(str(row[0]), int(row[1]), Vector2(float(row[2]), float(row[3])),
					Vector2(float(row[4]), float(row[5])), float(row[6]))
	formation = str(save.get("formation", "line"))
	if not formation in Soldier.FORMATIONS:
		formation = "line"
	for so in save.get("soldiers", []):
		if typeof(so) == TYPE_ARRAY and so.size() >= 6 and soldiers.size() < Soldier.MAX_ARMY:
			var extra: Dictionary = so[6] if so.size() > 6 and typeof(so[6]) == TYPE_DICTIONARY else {}
			var s := _spawn_soldier(Vector2(float(so[0]), float(so[1])), float(so[2]), str(so[3]),
				Vector2(float(so[4]), float(so[5])), str(extra.get("k", "legionary")), str(extra.get("n", "")), int(extra.get("x", 0)))
			var f := _to_vec(extra.get("f", null))
			if f != Vector2.INF and f.length() > 0.1:
				s.order_facing = f
			var w := _to_vec(extra.get("w", null))
			if s.mode == "work" and JOBS.has(str(extra.get("j", ""))) and w != Vector2.INF:
				s.job = str(extra.get("j", ""))
				s.work_at = w
			elif s.mode == "work":
				s.mode = "follow"
	_reassign_slots()
	for bo in save.get("boats", []):
		if typeof(bo) == TYPE_ARRAY and bo.size() >= 5 and _boat_of(str(bo[0])) == null:
			_spawn_boat(str(bo[0]), Vector2(float(bo[1]), float(bo[2])), Vector2(float(bo[3]), float(bo[4])))
	var hs: Variant = save.get("horses", {})
	if typeof(hs) == TYPE_DICTIONARY:
		for t in hs.get("taken", []):
			horses_taken[str(t)] = true
		for row in hs.get("tame", []):
			if typeof(row) == TYPE_ARRAY and row.size() >= 3 and tame_horses.size() < MAX_TAME_HORSES:
				var tame := _spawn_horse(Vector2(float(row[0]), float(row[1])), int(row[2]), false)
				if row.size() > 3 and typeof(row[3]) == TYPE_DICTIONARY:
					for item in row[3]:
						if ITEM_NAMES.has(str(item)) and int(row[3][item]) > 0:
							tame.items[str(item)] = int(row[3][item])
				tame_horses.append(tame)
		_resume_riding = int(hs.get("riding", -1))
	var aboard := int(save.get("sailing", -1))
	if aboard >= 0 and aboard < boats.size():
		_resume_sailing = aboard
	_settle_after_load()   # Phase 14B
	# Phase 12B: objectives. A save from before 12B has none: the path starts
	# afresh, and the milestones that can be read from the save (places,
	# camps, settlers, army, buildings standing, days on the island) start
	# from what's there, so nothing earned is lost. Objectives already met by
	# what you have complete at once (quietly).
	_obj_raw = save.get("objectives", null)
	obj = Objectives.from_dict(_obj_raw)
	obj.state_fn = _obj_state
	if _obj_raw == null:
		obj.stats["built"] = buildings.size()
		obj.stats["nights"] = maxi(day - 1, 0)
	obj.refresh()
	# Phase 12C: quests. A save from before 12C has none: the story starts (its
	# first chapter, at the next start). Places and camps must be this island's.
	_quests_raw = save.get("quests", null)
	var place_ids := {}
	for d in world.pois:
		place_ids[str(d["id"])] = true
	var camp_ids := {}
	for c in camps:
		camp_ids[str(c["id"])] = true
	quests = Quests.from_dict(_quests_raw, place_ids, camp_ids)
	quests.state_fn = _obj_state
	quests.refresh()
	# Phase 16A: what of the story was shown. A save from before 16A: the
	# chapters done count as shown; the one under way is introduced once.
	_story_raw = save.get("story", null)
	var done_ch := []
	for c in Story.CHAPTERS:
		if c["quest"] != "" and quests.done.has(c["quest"]):
			done_ch.append(c["id"])
	if obj.done.has("the_long_night"):
		done_ch.append("prologue")
	elif obj.current_main() != "first_light" or day > 1:
		done_ch.append("prologue")   # (its start: shown once already, or this is an old game)
	story = Story.from_dict(_story_raw, done_ch)
	_dialogue_raw = save.get("dialogue", null)   # Phase 16C: whom you've met, what you've heard
	dialogue = Dialogue.from_dict(_dialogue_raw)
	_quest_markers_changed()
	# Phase 12D: unlocks. A save from before 12D has none: what you've already
	# earned unlocks at the next check (marked new in the Catalogue).
	_unlocks_raw = save.get("unlocks", null)
	unlocks = Unlocks.from_dict(_unlocks_raw)
	# Phase 12E: the reward ledger. A save from before 12E (or from a game played
	# with ?rewards=0) has rewards it doesn't list: they're filled in, unpaid
	# again, as "earlier"; rewards 12E adds that are already earned are paid at
	# the first check.
	_rewards_raw = save.get("rewards", null)
	rewards = Rewards.from_dict(_rewards_raw)
	if use_rewards:
		_rewards_reconcile()
	return true


static func _to_vec(v: Variant) -> Vector2:
	if typeof(v) == TYPE_ARRAY and v.size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	return Vector2.INF


## On the web, also save when the tab is hidden, closed or reloaded.
# ---------- Multiplayer (MP1) ----------

## ?mp=1&room=new makes a room; ?mp=1&room=ABC234 joins one. Native: --mp=1 --room=...
func _setup_multiplayer() -> void:
	lobby_ui = LobbyUI.new()   # MP3 (the multiplayer menus; nothing happens until they're opened)
	lobby_ui.name = "LobbyUI"
	add_child(lobby_ui)
	lobby_ui.attach(self)
	var mp_flag := PerfOverlay.url_value("mp")
	var room_arg := PerfOverlay.url_value("room")
	var invite_arg := PerfOverlay.url_value("invite")   # MP3: ?mp=1&invite=ABC234-K7QX9MPT2W (a shared link)
	if invite_arg != "":
		room_arg = invite_arg
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mp="):
			mp_flag = arg.trim_prefix("--mp=")
		elif arg.begins_with("--room="):
			room_arg = arg.trim_prefix("--room=")
		elif arg.begins_with("--invite="):
			room_arg = arg.trim_prefix("--invite=")
	# MP3, screenshots and tests: ?mpmenu=menu|create|join|browse opens that screen.
	var mpmenu := PerfOverlay.url_value("mpmenu")
	if mpmenu != "":
		(func() -> void:
			await get_tree().create_timer(1.0).timeout
			lobby_ui.on_action({"menu": "mp_open", "create": "mp_create", "join": "mp_join", "browse": "mp_browse", "worlds": "mp_worlds", "world_new": "mp_world_new"}.get(mpmenu, "mp_open"))).call()
	if mp_flag != "1":
		return
	# MP3: ?mp=1&lobby=new makes a lobby straight away (&lobbyname=, &public=1, &min=N).
	if PerfOverlay.url_value("lobby") == "new" or "--lobby=new" in OS.get_cmdline_user_args():
		mp_start("lobby", {"name": PerfOverlay.url_value("lobbyname"), "public": PerfOverlay.url_value("public") == "1",
			"min": maxi(1, PerfOverlay.url_value("min").to_int()) if PerfOverlay.url_value("min") != "" else 1, "join_in_game": true})
		return
	# MP8: ?mp=1&world=new (&worldname=) makes a world and opens it; ?world=<id> opens yours.
	var world_arg := PerfOverlay.url_value("world")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--world="):
			world_arg = arg.trim_prefix("--world=")
	if world_arg != "":
		_mp_open_world_arg(world_arg)
		return
	if room_arg == "":
		return   # (?mp=1 alone: the Multiplayer menu is on the title screen and the pause menu)
	mp_start(room_arg)


## MP8 (tests and links): makes a world ("new") or opens yours by its id, started at once.
func _mp_open_world_arg(id: String) -> void:
	var log_it := PerfOverlay.url_value("nettest") == "1" or "--nettest=1" in OS.get_cmdline_user_args()
	var open_it := func(wid: String) -> void:
		api.mp_open_world(wid, {"quick": true}, func(ok: bool, data: Dictionary) -> void:
			if log_it:
				print("NET_WORLDS open %s %s %s" % [wid, "ok" if ok else "failed", str(data.get("room", data.get("error", "")))])
			if ok:
				mp_start(str(data.get("invite", "")) if str(data.get("invite", "")) != "" else str(data.get("room", "")))
			else:
				hud.notify("Couldn't open that world (%s)." % str(data.get("error", "")), "warning"))
	if id != "new":
		open_it.call(id)
		return
	api.mp_new_world(PerfOverlay.url_value("worldname"), func(ok: bool, data: Dictionary) -> void:
		if ok:
			open_it.call(str(data.get("world", {}).get("id", "")))
		else:
			hud.notify("Couldn't make a world (%s)." % str(data.get("error", "")), "warning"))


## Starts multiplayer. "lobby" makes a lobby with `opts` (MP3: name, public, min,
## join_in_game); "" or "new" makes one already started (MP2's ?room=new); a code
## (a public lobby, or one you're in) or an invitation (ABC234-K7QX9MPT2W) joins.
## (Tests call it directly.)
func mp_start(room_arg: String, opts: Dictionary = {}) -> void:
	if not api.is_online():
		hud.notify("Multiplayer needs the island server; playing alone.", "warning")
		if lobby_ui != null and hud.menu_screen() == "mp":
			lobby_ui.open_menu("Multiplayer needs the island server.", false)
		return
	if net != null:
		mp_stop()
	net = NetClient.new()
	net.name = "Net"
	add_child(net)
	net.attach_api(api)
	net.joined.connect(_on_net_joined)
	net.presence.connect(_on_net_presence)
	net.closed.connect(_on_net_closed)
	_net_log = PerfOverlay.url_value("nettest") == "1" or "--nettest=1" in OS.get_cmdline_user_args()
	# MP2: you and the others, moving (remote_players.gd).
	remote_players = RemotePlayers.new()
	remote_players.name = "RemotePlayers"
	add_child(remote_players)
	remote_players.attach(net, world, player)
	remote_players.log_lines = _net_log
	remote_players.coat_fn = func() -> int: return riding_horse.coat if riding_horse != null else 0
	shared_world = SharedWorld.new()
	shared_world.name = "SharedWorld"
	add_child(shared_world)
	shared_world.attach(net, self)
	shared_world.log_lines = _net_log
	shared_props = SharedProps.new()
	shared_props.name = "SharedProps"
	add_child(shared_props)
	shared_props.attach(net, self)
	shared_props.log_lines = _net_log
	shared_building = SharedBuilding.new()
	shared_building.name = "SharedBuilding"
	add_child(shared_building)
	shared_building.attach(net, self)
	shared_building.log_lines = _net_log
	shared_trade = SharedTrade.new()
	shared_trade.name = "SharedTrade"
	add_child(shared_trade)
	shared_trade.attach(net, self)
	shared_trade.log_lines = _net_log
	world_session = WorldSession.new()
	world_session.name = "WorldSession"
	add_child(world_session)
	world_session.attach(net, self)
	world_session.log_lines = _net_log
	api.dev_pack_fn = func() -> Dictionary:   # MP6: local development only (a real ticket's pack is read from the cloud save)
		var inv := {}
		for item in player.inventory:
			if int(player.inventory[item]) > 0:
				inv[item] = int(player.inventory[item])
		return {"i": inv, "m": prog.rank("mender") if use_progression else 0, "s": int(Time.get_unix_time_from_system() * 1000.0), "a": mp_trades.duplicate()}
	api.dev_kit_fn = func() -> Dictionary:   # MP4: local development only (a real ticket's kit is read from the cloud save)
		return {"a": 1 if player.owns("axe") else 0, "p": 1 if player.owns("pickaxe") else 0,
			"w": prog.rank("woodcutter") if use_progression else 0, "q": prog.rank("quarryman") if use_progression else 0,
			"f": prog.rank("forager") if use_progression else 0,
			"sp": player.spear_tier if player.owns("spear") else -1, "sw": player.sword_tier if player.owns("sword") else -1,
			"qh": prog.rank("quick_hands") if use_progression else 0}   # (MP5)
	shared_combat = SharedCombat.new()
	shared_combat.name = "SharedCombat"
	add_child(shared_combat)
	shared_combat.attach(net, self)
	shared_combat.log_lines = _net_log
	Wolf.net_hurt = _mp_army_blow
	if _net_log and OS.has_feature("web") and _js_test_hook == null:
		# MP4 browser test only (?nettest=1): window.llTest("tree 3"), ("e"), ("inv").
		_js_test_hook = JavaScriptBridge.create_callback(_on_js_test)
		JavaScriptBridge.get_interface("window").llTest = _js_test_hook
	if NetDebug.enabled():
		_net_panel = NetDebug.new(net)
		_net_panel.sync = remote_players
		_net_panel.building = shared_building
		add_child(_net_panel)
	if _net_log:
		print("NET_PANEL %s" % NetDebug.enabled())
	net.lobby_changed.connect(_on_net_lobby)
	if lobby_ui != null:
		lobby_ui.wire(net)
	if room_arg == "lobby":
		net.create_opts = opts
		net.host()
	elif room_arg == "" or room_arg.to_lower() == "new":
		net.create_opts = {"quick": true}
		net.host()
	else:
		net.join(room_arg)


## MP3: leaves the room (if in one) and takes the connection down; your own
## settlement comes back if you were in a host's.
func mp_stop() -> void:
	if net == null:
		return
	if net.is_joined() or net.state != NetClient.State.CLOSED:
		net.leave()
	if _mp_visiting:
		mp_restore_own_world()
	mp_restore_own_props()
	mp_restore_own_time()
	if shared_combat != null:
		shared_combat._end()
	Wolf.net_hurt = Callable()
	for w in wolves:
		w.net_id = -1   # (your own fight again)
	for node in [remote_players, shared_world, shared_props, shared_combat, world_session, _net_panel, net]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	shared_combat = null
	remote_players = null
	shared_world = null
	shared_props = null
	world_session = null
	_net_panel = null
	net = null


func _on_net_lobby(lobby: Dictionary) -> void:
	if _net_log:
		var ms := PackedStringArray()
		for m in lobby.get("members", []):
			ms.append("%d:%s%s%s" % [int(m.get("n", 0)), "H" if m.get("host", false) else "", "R" if m.get("ready", false) else "", "A" if m.get("away", false) else ""])
		print("NET_LOBBY %s %s %d %s" % [str(lobby.get("room", "")), str(lobby.get("phase", "")), int(lobby.get("min", 1)), " ".join(ms)])


var _net_log := false   # ?nettest=1: lines for the browser test
var _js_test_hook: Variant = null


## MP4 browser test (?nettest=1 only): "tree k" stands you by the k-th tree from
## the island's starting point (the same trees for every player), "e" presses E,
## "inv" prints what you carry. The room still checks every jump and strike.
func _on_js_test(args: Array) -> void:
	var cmd := str(args[0]) if not args.is_empty() else ""
	var parts := cmd.split(" ")
	match parts[0]:
		"tree":
			var k := int(parts[1]) if parts.size() > 1 else 0
			var found := 0
			var origin := world.spawn_cell
			for r in range(3, 160):
				for dx in range(-r, r + 1):
					for dz in [-r, r]:
						var c := origin + Vector2i(dx, dz)
						if world.prop_type(c) == "tree" and world.prop_type(c + Vector2i(0, 1)) == "" and world.is_walkable(world.cell_center(c + Vector2i(0, 1))) \
								and world.prop_type(c + Vector2i(-1, 1)) == "" and world.prop_type(c + Vector2i(1, 1)) == "":
							if found == k:
								player.pos = world.cell_center(c) + Vector2(0, 9)
								player.position = world.to_3d(player.pos)
								print("NET_TEST tree %d at %d,%d" % [k, c.x, c.y])
								return
							found += 1
		# MP7 (trading browser test): trade <seat>, accept, offer <item> <n>, confirm, give <seat> <item> <n>, inv7
		"trade":
			shared_trade.ask(int(parts[1]))
		"accept":
			if hud._dialog_center.visible:
				hud._choose(0)   # (the request's own "Trade" button)
			else:
				shared_trade.accept()
		"offer":
			var d: Dictionary = shared_trade.draft.duplicate()
			d[parts[1]] = int(parts[2])
			shared_trade._set_offer(d)
		"confirm":
			shared_trade.confirm()
		"give":
			shared_trade.give(int(parts[1]), {parts[2]: int(parts[3])})
		"inv7":
			print("NET_TEST inv7 %s room %s trades %s" % [JSON.stringify(player.inventory), JSON.stringify(shared_trade.room_count), JSON.stringify(mp_trades)])
		# MP6 (building browser test):
		"pack":
			player.inventory["wood"] = 80
			player.inventory["stone"] = 30
			player.inventory["iron"] = 6
			if shared_building != null:
				shared_building.refresh_ticket()   # (dev tickets carry the pack as it is now)
			print("NET_TEST pack")
		"spot":
			var k := int(parts[1]) if parts.size() > 1 else 0
			var found := 0
			var origin := world.spawn_cell
			for r in range(6, 200, 5):
				for dx in range(-r, r + 1, 5):
					for dz in [-r, r]:
						var c := origin + Vector2i(dx, dz)
						var clear := true
						for oy in range(-1, 3):
							for ox in range(-1, 2):
								if not world.can_build(c + Vector2i(ox, oy)) or buildings.has(c + Vector2i(ox, oy)):
									clear = false
						if clear:
							if found == k:
								player.pos = world.cell_center(c + Vector2i(0, 2))
								player.position = world.to_3d(player.pos)
								print("NET_TEST spot %d at %d,%d" % [k, c.x, c.y])
								return
							found += 1
		"build":
			var cell := Vector2i(int(parts[2]), int(parts[3]))
			print("NET_TEST build %s %s" % [parts[1], _try_build(parts[1], cell)])
		"up":
			var b: Structure = buildings.get(Vector2i(int(parts[1]), int(parts[2])))
			if b != null:
				print("NET_TEST up %s" % _try_upgrade(b))
		"help":
			var b: Structure = buildings.get(Vector2i(int(parts[1]), int(parts[2])))
			if b != null:
				_help_cd = 0.0
				_help_build(b)
		"builds":
			var lv := []
			for c in buildings:
				lv.append("%d,%d:%s:%d" % [c.x, c.y, buildings[c].kind, buildings[c].level])
			print("NET_TEST builds %d ids %d v %d %s" % [buildings.size(), shared_building.ids.size() if shared_building != null else -1,
				int(shared_building.version) if shared_building != null else -1, " ".join(lv)])
		"e":
			action_cooldown = 0.0
			_interact()
		"inv":
			print("NET_TEST inv wood %d berries %d stone %d" % [int(player.count("wood")), int(player.count("berries")), int(player.count("stone"))])
		# MP5 (combat browser test):
		"sword":
			player.sword_tier = 1
			player.equipped = "sword"
			if shared_props != null:
				shared_props._kit_at = -100.0
				shared_props.refresh_kit()   # (the room reads the kit again: dev tickets carry it)
			print("NET_TEST sword")
		"night":
			clock = DAY_LENGTH * 0.8
			wolf_spawn_timer = 1e9
		"dbg":
			var pt := []
			if shared_combat != null:
				for x in shared_combat.party_targets():
					pt.append("%d@%.0f,%.0f%s" % [x.seat, x.pos.x, x.pos.y, " dead" if x.dead else ""])
			print("NET_TEST dbg started %s alive %s modal %s %s" % [started, alive, hud.is_modal(), hud.get("_dialog_title") if hud.get("_dialog_title") != null else ""])
			for w in wolves:
				var tg = w.ai_target
				print("NET_TEST dbg wolf %d %s at %.0f,%.0f night %s target %s d %.0f party %s me %.0f,%.0f" % [w.net_id, w.kind, w.pos.x, w.pos.y, is_night(),
					("seat %d" % tg.seat) if tg is SharedCombat.RemoteTarget else (str(tg.get_class()) if tg != null else "-"),
					w.pos.distance_to(tg.pos) if tg != null else -1.0, pt, player.pos.x, player.pos.y])
		"soldier":
			var k := parts[1] if parts.size() > 1 else "legionary"
			_spawn_soldier(player.pos + Vector2(24, 0), -1.0, "follow", player.pos, k)
			print("NET_TEST soldier %s" % k)
		"away":
			var to := world.random_walkable_near(player.pos, 260.0, 320.0, rng)
			if to != Vector2.INF:
				player.pos = to
				player.position = world.to_3d(to)
		"wolf":
			var w: Wolf = Wolf.new()
			w.world = world
			w.kind = parts[1] if parts.size() > 1 else "dire"
			var near := player.pos
			if parts.size() > 2 and parts[2] == "party" and shared_combat != null and not shared_combat.party_targets().is_empty():
				near = (shared_combat.party_targets()[0] as Node).pos   # (by another player: it goes for them)
			w.pos = world.random_walkable_near(near, 20.0, 40.0, rng)
			entities.add_child(w)
			wolves.append(w)
			print("NET_TEST wolf %s" % w.kind)
		"hitnear":
			var best = null
			var pool: Array = shared_combat.proxies.values() if shared_combat != null and shared_combat.guest_mode() else wolves
			for e in pool:
				if is_instance_valid(e) and not e.dead and (best == null or e.pos.distance_to(player.pos) < best.pos.distance_to(player.pos)):
					best = e
			if best != null and parts.size() > 1 and parts[1] == "go":
				player.pos = best.pos + Vector2(0, 10)
				player.position = world.to_3d(player.pos)
				print("NET_TEST went to %d" % best.net_id)
			elif best != null:
				attack_cooldown = 0.0
				blocking = false
				_attack()
				print("NET_TEST struck near %d (%.0f px)" % [best.net_id, best.pos.distance_to(player.pos)])


func _on_net_joined(code: String, _you: Dictionary, members: Array) -> void:
	if _net_log:
		print("NET_JOINED %s %d %d" % [code, members.size(), int(net.stats["reconnects"])])
	hud.notify("Room %s: %d of 8 here." % [code, members.size()], "success")
	if OS.has_feature("web"):
		# Put the room in the address, so a refresh comes back to it: the invitation
		# if we have one (MP3: a private lobby, after the seat's grace), else the code.
		var key := "invite" if net.invite_secret != "" else "room"
		var val: String = ("%s-%s" % [code, net.invite_secret]) if net.invite_secret != "" else code
		JavaScriptBridge.eval("(function(){var u=new URL(window.location.href);u.searchParams.delete('room');u.searchParams.delete('invite');u.searchParams.set('mp','1');u.searchParams.set('%s','%s');window.history.replaceState(null,'',u.toString());})()" % [key, val], true)


func _on_net_presence(event: String, who: Dictionary, members: Array) -> void:
	if str(who.get("id", "")) == str(net.you.get("id", "")):
		return
	var n := str(who.get("name", "Someone"))
	if _net_log:
		print("NET_PRESENCE %s %s %d" % [event, n, members.size()])
	match event:
		"join":
			hud.notify("%s joined (%d of 8)." % [n, members.size()], "info")
		"back":
			hud.notify("%s is back." % n, "info")
		"away":
			hud.notify("%s lost their connection." % n, "warning")
		"leave":
			hud.notify("%s left." % n, "info")


func _on_net_closed(code: String, text: String) -> void:
	if _net_log:
		print("NET_CLOSED %s" % code)
	if code != "left":
		hud.notify("Multiplayer: %s" % text, "warning")


# ---------- MP2: the shared world (shared_world.gd) ----------

## Your buildings, as the host's world is sent: the save's three parts.
func mp_world_snapshot() -> Dictionary:
	if mp6():
		# MP6: the buildings are the room's; the host's game still shares what's in them.
		var items := {}
		var growth := {}
		for b in buildings.values():
			var key := "%d,%d" % [b.cell.x, b.cell.y]
			if not b.items.is_empty():
				items[key] = b.items
			if b.kind == "field":
				growth[key] = snappedf(b.growth, 0.01)
		return {"items": items, "growth": growth}
	return {"structures": _export_structures(), "facings": _export_facings() if use_build_system else {},
		"upgrades": _export_upgrades() if use_upgrades else {}}


func mp_is_visiting() -> bool:
	return _mp_visiting


## MP8: whether this room holds a persistent world: then everyone visits it, the
## host too (your own settlement, felled trees and days are set aside, and are
## what your own save keeps); the room loads and saves the world.
func mp_world_bound() -> bool:
	return net != null and not net.world().is_empty()


## A guest: shows the host's settlement in place of your own. The first time,
## your own buildings, where you wake and your settlers are set aside (not
## lost: they are what is saved, and they come back when you leave the room).
func mp_show_world(snap: Dictionary) -> void:
	if not snap.has("structures"):
		_mp_apply_items(snap)   # MP6: only what's in the buildings (the room keeps the buildings)
		return
	_mp_set_aside_own()
	_mp_apply_world(snap)


## A guest: your own settlement set aside (the first time), for the host's.
func _mp_set_aside_own() -> void:
	if not _mp_visiting:
		_mp_own = {"structures": _export_structures(), "facings": _export_facings() if use_build_system else {},
			"upgrades": _export_upgrades() if use_upgrades else {}, "owners": _mp_owners.duplicate()}   # (MP6: who built what, too)
		_mp_own["home"] = home
		_mp_own["settlers"] = settlers.duplicate()
		for st in settlers:
			entities.remove_child(st)   # (kept, out of the scene: they live in your cottages)
		settlers = []
		_mp_visiting = true
		hud.toast("You're in the host's settlement. Yours is safe, and back when you leave the room.")


## Leaving the room: your own settlement back as it was.
func mp_restore_own_world() -> void:
	if not _mp_visiting:
		return
	_mp_apply_world(_mp_own)
	for st in _mp_own.get("settlers", []):
		if is_instance_valid(st):
			entities.add_child(st)
			settlers.append(st)
	home = _mp_own.get("home", home)
	_mp_owners = _mp_own.get("owners", {})
	_mp_visiting = false
	_mp_own = {}
	hud.toast("Back in your own settlement.")


## Makes the buildings match a snapshot: those gone or changed (kind, facing)
## are taken away, new ones put up (rooms last, as a save loads), and health,
## contents and levels brought up to date.
func _mp_apply_world(snap: Dictionary) -> void:
	var facings: Dictionary = snap.get("facings", {}) if typeof(snap.get("facings", {})) == TYPE_DICTIONARY else {}
	var ups: Dictionary = snap.get("upgrades", {}) if typeof(snap.get("upgrades", {})) == TYPE_DICTIONARY else {}
	var want := {}
	for st in snap.get("structures", []):
		if typeof(st) == TYPE_ARRAY and st.size() >= 4 and Structure.TYPES.has(str(st[2])):
			want[Vector2i(int(st[0]), int(st[1]))] = st
	var turned_of := func(cell: Vector2i, kind: String) -> int:
		var f := int(facings.get("%d,%d" % [cell.x, cell.y], 0)) if use_build_system else 0
		return Catalog.turn(f, 0) if Catalog.can_turn(kind) else 0
	for cell in buildings.keys():
		var b: Structure = buildings[cell]
		var row: Variant = want.get(cell)
		if row == null or str(row[2]) != b.kind or b.facing != turned_of.call(cell, b.kind):
			_remove_structure(cell)
	for pass_rooms in [false, true]:
		for cell in want:
			var row: Array = want[cell]
			var kind := str(row[2])
			if Structure.can_enter(kind) != pass_rooms or buildings.has(cell):
				continue
			if not world.can_build(cell):
				continue
			var items: Variant = row[4] if row.size() > 4 else {}
			var built := _add_structure(kind, cell, float(row[3]), (items as Dictionary).duplicate(true) if typeof(items) == TYPE_DICTIONARY else {}, turned_of.call(cell, kind))
			if row.size() > 5 and built.kind == "field":
				built.set_growth(float(row[5]))
	for cell in want:
		var b: Structure = buildings.get(cell)
		if b == null:
			continue
		var row: Array = want[cell]
		var items: Variant = row[4] if row.size() > 4 else {}
		b.items = (items as Dictionary).duplicate(true) if typeof(items) == TYPE_DICTIONARY else {}
		if use_upgrades and Upgrades.has(b.kind):
			var up: Variant = ups.get("%d,%d" % [cell.x, cell.y], null)
			var level := Upgrades.clean_level(up[0]) if typeof(up) == TYPE_ARRAY and (up as Array).size() >= 3 else 1
			if level != b.level:
				b.set_level(level)
			var to := int(up[1]) if typeof(up) == TYPE_ARRAY and (up as Array).size() >= 3 else 0
			if to != b.build_to or (to > 0 and absf(float(up[2]) - b.build_left) > 2.0):
				b.set_work(to, float(up[2]) if to > 0 else 0.0)
		b.hp = minf(float(row[3]), b.full_hp()) if use_upgrades else minf(float(row[3]), Structure.max_hp(b.kind))
		if row.size() > 5 and b.kind == "field":
			b.set_growth(float(row[5]))


## The host: a guest asks to build (o "b") or take down (o "d"). The host's game
## checks the tile in its own world (its buildings are the shared ones); the
## guest has already checked their own resources and unlocks, and pays. Returns
## "" if done, or why not.
func mp_guest_build(o: String, kind: String, cell: Vector2i, facing: int) -> String:
	if o == "d":
		var b: Structure = _building_at(cell)
		if b == null:
			return "There's nothing built there any more."
		if not purge.is_empty() and purge["vault"] == b:
			return "Not during the purge."
		_remove_structure(b.cell)
		audio.play("build", b.position, -4.0, 0.2)
		_save_timer = SAVE_INTERVAL - 1.0
		return ""
	var why := mp_check_build(kind, cell, facing)
	if why != "":
		return why
	var built := _add_structure(kind, cell, -1.0, {}, facing if use_build_system else 0)
	built.built_ms = Time.get_ticks_msec()
	if use_build_system:
		built.play_rise()
	audio.play("build", built.position)
	_save_timer = SAVE_INTERVAL - 1.0
	return ""


## The host's game: may `kind` go up at `cell` facing `facing` in your world (what
## only it knows: the ground, a room's tiles and door, the water's edge, the limits)?
## "" if so, or why not. (MP2 guests' requests, and MP6's room, ask this.)
func mp_check_build(kind: String, cell: Vector2i, facing: int) -> String:
	if not Structure.TYPES.has(kind):
		return "Unknown building."
	if not world.can_build(cell):
		return "Something is in the way there now."
	var was := build_facing
	build_facing = facing
	var room := _room_problem(kind, cell, _facing_for(kind)) if Structure.can_enter(kind) else ""
	build_facing = was
	if room != "":
		return room
	if kind == "dock" and not _next_to_water(cell):
		return "A dock must be at the water's edge."
	if kind == "torch_post" and _count("torch_post") >= MAX_TORCH_POSTS:
		return "The settlement has the most torch posts allowed."
	if kind == "beacon" and _count("beacon") >= MAX_BEACONS:
		return "The settlement has the most beacons allowed."
	return ""


# ---------- MP6: the shared settlement, kept by the room (shared_building.gd) ----------

var shared_building: Node = null
var shared_trade: Node = null   # MP7: trading and giving (shared_trade.gd)
var world_session: Node = null  # MP8: a persistent world's room (world_session.gd)
var mp_trades: Array = []       # MP7: the trades and gifts applied to your pack (their ids, the last 16), saved
var _mp_owners := {}   # "x,y" -> who built it (a player id), kept with your own settlement


## Whether building goes through the room (a room from MP6 on, while playing).
## Stays so while the connection is briefly lost (reconnecting): building then
## waits for the room ("Not connected"), never falls back to your own world.
func mp6() -> bool:
	return shared_building != null and shared_building.supported


## The host's game: [can it come down, why not, what's inside].
func mp_check_demolish(cell: Vector2i) -> Array:
	var b: Structure = _building_at(cell)
	if b == null:
		return [false, "gone", {}]
	if not purge.is_empty() and purge["vault"] == b:
		return [false, "Not during the purge!", {}]
	return [true, "", b.items.duplicate()]


## Your settlement, for a room that has none yet: [x, z, kind, facing, level, hp, to, left, owner].
func mp_building_rows() -> Array:
	var rows := []
	for b in buildings.values():
		rows.append([b.cell.x, b.cell.y, b.kind, b.facing, b.level, int(round(b.hp)), b.build_to,
			snappedf(b.build_left, 0.1), str(_mp_owners.get("%d,%d" % [b.cell.x, b.cell.y], ""))])
	return rows


## The room's settlement ([id, kind, x, z, facing, level, hp, to, left, owner] each):
## yours made to match it (only what differs changes). If it came from someone
## else's save, your own is set aside first (and back when you leave the room).
func mp_apply_buildings(rows: Array, from: String) -> void:
	var me := str(net.you.get("id", "")) if net != null else ""
	if from != me:
		_mp_set_aside_own()
	var structures := []
	var facings := {}
	var ups := {}
	var owners := {}
	for row in rows:
		var cell := Vector2i(int(row[2]), int(row[3]))
		var kind := str(row[1])
		var key := "%d,%d" % [cell.x, cell.y]
		var old: Structure = buildings.get(cell)
		var same: bool = old != null and old.kind == kind
		var r := [cell.x, cell.y, kind, float(row[6]), old.items.duplicate(true) if same else {}]
		if same and kind == "field":
			r.append(old.growth)
		structures.append(r)
		facings[key] = int(row[4])
		if int(row[5]) > 1 or int(row[7]) > 0:
			ups[key] = [int(row[5]), int(row[7]), float(row[8])]
		if str(row[9]) != "":
			owners[key] = str(row[9])
	_mp_apply_world({"structures": structures, "facings": facings, "upgrades": ups})
	if not _mp_visiting:
		_mp_owners = owners


## MP6: the host's game's chests and fields (its snapshot carries only these now).
func _mp_apply_items(snap: Dictionary) -> void:
	var items: Dictionary = snap.get("items", {}) if typeof(snap.get("items", {})) == TYPE_DICTIONARY else {}
	var growth: Dictionary = snap.get("growth", {}) if typeof(snap.get("growth", {})) == TYPE_DICTIONARY else {}
	for b in buildings.values():
		var key := "%d,%d" % [b.cell.x, b.cell.y]
		var it: Variant = items.get(key, {})
		b.items = (it as Dictionary).duplicate(true) if typeof(it) == TYPE_DICTIONARY else {}
		if b.kind == "field" and growth.has(key):
			b.set_growth(float(growth[key]))
	mp_chest_done()


## A building the room put up (`mine`: you asked for it).
func mp_building_added(row: Array, mine: bool) -> void:
	var cell := Vector2i(int(row[2]), int(row[3]))
	var kind := str(row[1])
	var old: Structure = buildings.get(cell)
	if old != null and old.kind == kind:
		return
	if old != null or _building_at(cell) != null:
		_remove_structure(cell)
	var built := _add_structure(kind, cell, float(row[6]), {}, int(row[4]))
	built.built_ms = Time.get_ticks_msec()
	if use_build_system:
		built.play_rise()
		_ensure_markers()
		_markers.pulse(built.position if built.enterable else world.to_3d(world.cell_center(cell)), _footprint_size(built))
	audio.play("build", built.position)
	if not _mp_visiting and str(row[9]) != "":
		_mp_owners["%d,%d" % [cell.x, cell.y]] = str(row[9])
	if mine:
		_build_pending.append([cell, kind, built.built_ms])   # Phase 12A: paid once it stands
		if kind == "tent":
			home = built.door_pos()
			hud.toast("Tent pitched. You'll wake here if you fall.")
	_save_timer = SAVE_INTERVAL - 1.0


## A building the room took down (or that was destroyed).
func mp_building_removed(cell: Vector2i, destroyed: bool) -> void:
	var b: Structure = buildings.get(cell)
	if b == null:
		return
	if b.kind == "tent" and (home == world.cell_center(cell) or home == b.door_pos()):
		home = Vector2.INF if campfires.is_empty() else campfires[-1].pos
	audio.play("build", b.position, -4.0 if not destroyed else 0.0, 0.2)
	_remove_structure(cell)
	_mp_owners.erase("%d,%d" % [cell.x, cell.y])
	_save_timer = SAVE_INTERVAL - 1.0


func mp_building_work(cell: Vector2i, to: int, left: float) -> void:
	var b: Structure = buildings.get(cell)
	if b != null:
		b.set_work(to, left)


func mp_building_level(cell: Vector2i, lv: int, hp: float) -> void:
	var b: Structure = buildings.get(cell)
	if b == null:
		return
	b.set_work(0, 0.0)
	b.set_level(lv)
	b.hp = minf(hp, b.full_hp())
	b.repair(0.0)   # (its wear shown as it is now)
	audio.play("build", b.position)
	if player.pos.distance_to(b.pos) < 30.0 * World.TILE:
		hud.toast("The %s is finished." % b.display_name().to_lower())
	if _enter_test:
		print("UPGRADE_DONE %s %d" % [b.kind, lv])
	_save_timer = SAVE_INTERVAL - 1.0


func mp_building_hp(cell: Vector2i, hp: float) -> void:
	var b: Structure = buildings.get(cell)
	if b == null:
		return
	if hp < b.hp:
		b.damage(b.hp - hp)
	else:
		b.repair(hp - b.hp)


## The room said yes to what you asked: you pay (or get back) what it says.
func mp_building_done(o: String, kind: String, cell: Vector2i, pay: Variant, back: Variant) -> void:
	var name_ := str(Structure.info(kind)["name"]).to_lower() if Structure.TYPES.has(kind) else "building"
	if typeof(pay) == TYPE_DICTIONARY:
		for item in pay:
			player.add_item(item, -mini(int(pay[item]), player.count(item)))
	match o:
		"b":
			pass   # (it went up for everyone: mp_building_added)
		"d":
			var got := {}
			if typeof(back) == TYPE_DICTIONARY:
				for item in back:
					player.add_item(item, int(back[item]))
					got[item] = int(back[item])
			hud.toast("You take down the %s.%s" % [name_, "" if got.is_empty() else " You get back %s." % _items_text(got)])
		"u":
			var b: Structure = buildings.get(cell)
			if b != null:
				hud.toast("Work begins on the %s. E there helps it along." % b.display_name().to_lower())
		"p":
			hud.toast("You patch up the %s." % name_)
	_save_timer = SAVE_INTERVAL - 1.0


## The room counts too little in your pack (it goes by your last cloud save, and
## what it has seen since): save now, so it reads it again.
func mp_save_for_room() -> void:
	if shared_building == null:
		return
	if api.mp_dev:
		shared_building.refresh_ticket()   # (local development: the dev ticket carries the pack as it is)
		return
	shared_building.waiting_upload = true
	save_game(false, true)


func _hook_page_unload() -> void:
	if not OS.has_feature("web"):
		return
	if PerfOverlay.url_value("savetest") == "1":
		# The save reliability browser test only (perf/run_save_test.cjs): window.llSave("set wood 5"), ("save"), ("inv").
		_js_save_test = JavaScriptBridge.create_callback(_on_js_save_test)
		JavaScriptBridge.get_interface("window").llSave = _js_save_test
	_js_save_callback = JavaScriptBridge.create_callback(_on_page_hidden)
	JavaScriptBridge.get_interface("window").addEventListener("pagehide", _js_save_callback)
	JavaScriptBridge.get_interface("document").addEventListener("visibilitychange", _js_save_callback)
	# (a closed tab: "beforeunload" comes first, and is the one every browser sends;
	# the save it makes is kept at once, in localStorage: save_game.gd)
	JavaScriptBridge.get_interface("window").addEventListener("beforeunload", _js_save_callback)


var _js_save_test: Variant = null
func _on_js_save_test(args: Array) -> void:
	var parts := (str(args[0]) if not args.is_empty() else "").split(" ")
	match parts[0]:
		"set":
			player.inventory[parts[1]] = int(parts[2])
			print("SAVE_TEST set %s %d" % [parts[1], int(parts[2])])
		"save":
			save_game()
			print("SAVE_TEST saved at %.3f" % float(_last_save.get("saved_at", 0.0)))
		"start":   # (as the title screen's Continue / Begin)
			if not started:
				hud.hide_menu()
				if api.player_name == "":
					api.set_player_name("Wanderer")
				_begin_run()
		"inv":
			var disk := SaveGame.read()
			print("SAVE_TEST inv mem %s disk %s at %.3f trades %s started %s resumed %s persistent %s name '%s' path %s source %s" % [JSON.stringify(player.inventory.get("wood", 0)),
				JSON.stringify(disk.get("player", {}).get("inventory", {}).get("wood", -1)), float(disk.get("saved_at", 0.0)),
				JSON.stringify(mp_trades), started, _resumed, OS.is_userfs_persistent(), api.player_name, ProjectSettings.globalize_path("user://save.json"), SaveGame.last_source])


func _on_page_hidden(_args: Array) -> void:
	if started and alive:
		save_game(false, true)


func _exit_tree() -> void:
	if _js_save_callback != null:
		JavaScriptBridge.get_interface("window").removeEventListener("pagehide", _js_save_callback)
		JavaScriptBridge.get_interface("document").removeEventListener("visibilitychange", _js_save_callback)
		JavaScriptBridge.get_interface("window").removeEventListener("beforeunload", _js_save_callback)
		_js_save_callback = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if is_desktop():
			quit_game()
		elif started and alive:
			save_game()


# ---------- The desktop app (WINDOWS_DESKTOP_EXPORT_REPORT.md) ----------

## True in the desktop app (Windows, Linux, macOS), false in the browser.
static func is_desktop() -> bool:
	return OS.has_feature("pc") and not OS.has_feature("web")


func is_fullscreen() -> bool:
	var m := DisplayServer.window_get_mode()
	return m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


## Full screen or a window, remembered in settings.cfg ([display] fullscreen).
func set_fullscreen(on: bool, remember := true) -> void:
	if not is_desktop():
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	if remember:
		var cfg := ConfigFile.new()
		cfg.load(SETTINGS_PATH)
		cfg.set_value("display", "fullscreen", on)
		cfg.save(SETTINGS_PATH)


func _input(event: InputEvent) -> void:
	# F11 or Alt+Enter: full screen or a window (the desktop app).
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or not is_desktop():
		return
	if k.keycode == KEY_F11 or (k.keycode in [KEY_ENTER, KEY_KP_ENTER] and k.alt_pressed):
		set_fullscreen(not is_fullscreen())
		if hud != null and hud.is_menu_open() and hud._menu_view.screen == "settings":
			_show_screen("settings", true)
		get_viewport().set_input_as_handled()


var _quitting := false
## Quits the desktop app: saves, leaves the room, and for an account uploads the
## save to the cloud first (waiting at most 4 s, so a dead network can't hold it open).
func quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	if started and alive:
		save_game()
	if net != null and net.has_method("leave") and net.is_joined():
		net.leave()
	if api != null and api.can_post() and not _last_save.is_empty():
		_upload_save(true, func(_ok: bool) -> void: get_tree().quit())
		get_tree().create_timer(4.0).timeout.connect(func() -> void: get_tree().quit())
	else:
		get_tree().quit()


# ---------- MP4: the shared world's trees, rocks and places (shared_props.gd) ----------

const _SEASON_INDEX := {"spring": 0, "summer": 1, "autumn": 2, "winter": 3}


## The host: your world's changes as the room starts from them.
func mp_props_snapshot() -> Dictionary:
	var rows := []
	for cell in world.prop_changes:
		var p: Dictionary = world.prop_changes[cell]
		var t := World.CHANGE_TYPES.find(str(p["type"]))
		if t >= 0:
			rows.append([cell.x, cell.y, t, clampi(int(p["hp"]), 0, 3), maxi(0, int(p["regrow_day"]))])
	return {"p": rows, "lo": poi_looted.keys(), "d": day, "se": int(_SEASON_INDEX.get(world.season, 0))}


## The room's world arrives (joining, or a new host's). A guest's own felled
## trees and searched places are set aside first (they're what's saved, and come
## back on leaving); the host keeps any ground its game cleared that the room
## hasn't heard of yet.
func mp_apply_shared_props(snap: Dictionary) -> void:
	var host: bool = net != null and net.is_host() and not mp_world_bound()   # (MP8: in a world, the host visits too)
	if not host and _mp_props_own.is_empty():
		_mp_props_own = {"props": world.export_changes(), "looted": poi_looted.duplicate()}
	var keep := {}
	for cell in world.prop_changes:
		if str(world.prop_changes[cell]["type"]) == "cleared" and (host or world.structures.has(cell)):
			keep[cell] = world.prop_changes[cell]
	var data := {}
	for row in snap.get("p", []):
		if typeof(row) == TYPE_ARRAY and row.size() == 5 and int(row[2]) >= 0 and int(row[2]) < World.CHANGE_TYPES.size():
			data["%d,%d" % [int(row[0]), int(row[1])]] = [World.CHANGE_TYPES[int(row[2])], int(row[3]), int(row[4])]
	world.import_changes(data)
	for cell in keep:
		if not world.prop_changes.has(cell):
			world.prop_changes[cell] = keep[cell]
	if not host:
		poi_looted = {}
	for id in snap.get("lo", []):
		poi_looted[str(id)] = true
	for id in poi_nodes:
		poi_nodes[id].looted = poi_looted.has(id)
		poi_nodes[id].refresh()


## Leaving the room: your own felled trees and searched places back.
func mp_restore_own_props() -> void:
	if _mp_props_own.is_empty():
		return
	world.import_changes(_mp_props_own["props"])
	poi_looted = _mp_props_own["looted"]
	_mp_props_own = {}
	for id in poi_nodes:
		poi_nodes[id].looted = poi_looted.has(id)
		poi_nodes[id].refresh()


## A change the room made: someone's strike, ground cleared, or something grown back.
func mp_prop_changed(cell: Vector2i, type_index: int, hp: int, regrow_day: int) -> void:
	world.set_change(cell, type_index, hp, regrow_day)


## The room gave you a strike: what it gave, with your tool and skills, as alone.
func mp_strike_done(cell: Vector2i, item: String, amount: int) -> void:
	if not ITEM_NAMES.has(item) or amount <= 0:
		return
	_gain_from_strike(cell, {item: amount}, true)


## The room gave you what a place held.
func mp_search_done(place_id: String, items: Dictionary) -> void:
	var place: Poi = poi_nodes.get(place_id)
	var loot := {}
	for item in items:
		if ITEM_NAMES.has(str(item)) and int(items[item]) > 0:
			loot[str(item)] = int(items[item])
	if place == null:
		for item in loot:
			player.add_item(item, int(loot[item]))
		poi_looted[place_id] = true
		hud.toast("You take: %s." % _items_text(loot))
		return
	_take_loot(place, loot)


## Someone in the party took what a place held.
func mp_place_taken(place_id: String, seat: int) -> void:
	if poi_looted.has(place_id):
		return
	poi_looted[place_id] = true
	if poi_nodes.has(place_id):
		poi_nodes[place_id].looted = true
		poi_nodes[place_id].refresh()
	var who := _seat_name(seat)
	if who != "":
		hud.toast("%s took the finds at %s." % [who, _place_name(place_id)])


## Someone in the party found a place first: news, and a mark on your map. It's
## still yours to find (and be rewarded for) when you get there.
func mp_place_found_by(place_id: String, who: String) -> void:
	if poi_found.has(place_id):
		return
	audio.play("discover")
	hud.toast("%s found %s. It's on your map." % [who if who != "" else "Someone", _place_name(place_id)])


func _seat_name(seat: int) -> String:
	if net == null:
		return ""
	for m in net.members:
		if typeof(m) == TYPE_DICTIONARY and int(m.get("n", -1)) == seat:
			return "" if str(m.get("id", "")) == str(net.you.get("id", "-")) else str(m.get("name", ""))
	return ""



# ---------- MP4: one clock, one settlement for the whole room ----------

var _mp_world_day := -1   # the host's day while you're in its world (-1: your own)


## A guest in the host's world: whether this game is someone else's guest now
## (the host's own game, and a guest who took over as host, are in charge).
func _mp_guest() -> bool:
	return _mp_visiting and not (net != null and net.is_host())


## The day the world's season and weather go by: the host's in its world.
func weather_day() -> int:
	return _mp_world_day if _mp_world_day >= 0 else day


## The host's day, season and clock: your sky, light, season and weather follow
## them in its world. Your own day count (your survival, your saves) stays yours.
func mp_set_world_time(d: int, se: int, c: float) -> void:
	if net == null or (net.is_host() and not mp_world_bound()):
		return
	_mp_world_day = maxi(d, 1)
	clock = clampf(c, 0.0, DAY_LENGTH - 0.01)
	var season: String = ["spring", "summer", "autumn", "winter"][clampi(se, 0, 3)]
	if season != world.season:
		var ground_before: Dictionary = world.terrain_season()
		world.set_season(season)
		world.fade_terrain_season(ground_before, SEASON_FADE)


## Back to your own world's day and season (leaving the room).
func mp_restore_own_time() -> void:
	if _mp_world_day < 0:
		return
	_mp_world_day = -1
	if season_of(day) != world.season:
		var ground_before: Dictionary = world.terrain_season()
		world.set_season(season_of(day))
		world.fade_terrain_season(ground_before, SEASON_FADE)


## The host: a guest moves `a` of `item` into ("put") or out of ("take") the
## chest at `cell`. Returns [ok, how many moved, why not].
func mp_guest_chest(o: String, cell: Vector2i, item: String, a: int) -> Array:
	if o == "purge":
		var v: Structure = _building_at(cell)
		if v == null or v.kind != "vault":
			return [false, 0, "There's no vault there any more."]
		if not purge.is_empty():
			return [false, 0, "A purge is already under way."]
		if _vault_gold(v) < PURGE_MIN_GOLD:
			return [false, 0, "The vault needs %d gold for a purge." % PURGE_MIN_GOLD]
		if purged_day == day:
			return [false, 0, "Once a day: the raiders came today already."]
		return [_start_purge(v), 0, ""]
	var b: Structure = _building_at(cell)
	if b == null or b.kind != "chest":
		return [false, 0, "There's no chest there any more."]
	if not ITEM_NAMES.has(item) or a <= 0:
		return [false, 0, "That can't go in a chest."]
	if o == "put":
		b.items[item] = int(b.items.get(item, 0)) + a
	else:
		a = mini(a, int(b.items.get(item, 0)))
		if a <= 0:
			return [false, 0, "The chest has none left."]
		b.items[item] = int(b.items[item]) - a
		if int(b.items[item]) <= 0:
			b.items.erase(item)
	_save_timer = SAVE_INTERVAL - 1.0
	if hud.is_inventory_open() and _store_of == b:
		hud.show_storage(_storage_model(), _on_storage_action)
	return [true, a, ""]


## A guest: the host's game moved it (or not); the storage screen shows the chest now.
func mp_chest_done() -> void:
	if hud.is_inventory_open() and _store_kind == "chest" and _store_of != null and is_instance_valid(_store_of):
		hud.show_storage(_storage_model(), _on_storage_action)



# ---------- MP5: cooperative combat (shared_combat.gd) ----------

## wolf.gd's blows from soldiers and defences in a session: the host's go to
## the room (whose result comes back); anywhere else, as before.
func _mp_army_blow(w, damage: int, from: Vector2) -> void:
	var src := Wolf.net_source
	Wolf.net_source = 0
	if shared_combat != null and shared_combat.active():
		shared_combat.army_blow(w, damage, from, src)   # (MP5+: a guest's soldiers too)
		return
	w._net_bypass = true
	w.hurt(damage, from)
	w._net_bypass = false


## Your blow landed (the room's answer): its number and marker, as alone.
func mp_hit_shown(e, damage: int, died: bool) -> void:
	audio.play("hit", e.position)
	hud.feedback_hit(e.position + Vector3(0, 0.8, 0), died)
	hud.feedback_float("-%d" % damage, e.position + Vector3(0, 1.4, 0), Color(1.0, 0.88, 0.55), "", 20)
	if died:
		_xp("combat", int(Progression.XP_KILL.get(e.kind, 4)))   # (your own kills, as alone)
		_obj_event("kill", e.kind, 1)


## What your kills carried (the room's: the enemy's own loot, once).
func mp_kill_loot(loot: Dictionary) -> void:
	for item in loot:
		if ITEM_NAMES.has(str(item)) and int(loot[item]) > 0:
			player.add_item(str(item), int(loot[item]))
	hud.toast("You bring it down. +%s" % _items_text(loot))


## An enemy fell (the room says so, once): its fall here, and gone. The host's
## soldiers' and defences' kills (seat 0) are the host's, with their loot, as alone.
func mp_enemy_died(e, seat: int, i_am_host: bool, by_army := false) -> void:
	if not is_instance_valid(e) or e.dead:
		return
	var mine: bool = seat == int(net.you.get("n", -1))
	if (seat == 0 or (by_army and mine)) and i_am_host and wolves.has(e):
		_kill_wolf(e, true)   # (your soldiers' or defences' kill: its loot to you, as alone)
		return
	if by_army and mine:
		var loot: Dictionary = e.loot()
		for item in loot:
			player.add_item(item, int(loot[item]))
		hud.toast("Your soldiers bring down the %s. +%s" % [e.display_name(), _items_text(loot)])
	wolves.erase(e)
	audio.play("hurt" if e.is_raider() else "wolf_yelp", e.position)
	var fall_time: float = e.die()
	get_tree().create_timer(fall_time + 1.0).timeout.connect(e.queue_free)
	if not mine:
		var who := "Your party's soldiers" if seat == 0 else (("%s's soldiers" % _seat_name(seat)) if by_army else _seat_name(seat))
		if who != "" and who != "'s soldiers":
			hud.toast("%s %s down the %s." % [who, "bring" if by_army or seat == 0 else "brings", e.display_name()])


## A bite the room passed you (an enemy of the host's): your block and armour, as alone.
func mp_bitten(from: Vector2, bite: float, raider: bool) -> void:
	if not alive:
		return
	if _block(from):
		return
	_hurt(bite * (1.0 - player.armour_reduction()) * (1.0 - player.mod("thick_skin")), "raiders" if raider else "wolves", from)


## An archer's arrow, from where it was shot to the enemy it struck.
func mp_arrow(from: Vector2, e) -> void:
	var arrow := Node3D.new()
	arrow.top_level = true
	entities.add_child(arrow)
	Art.part(arrow, Art.cylinder(0.012, 0.012, 0.7, 4), Color("caa472"), Vector3.ZERO, Vector3(PI / 2, 0, 0))
	var a := world.to_3d(from) + Vector3(0, 1.35, 0)
	var b: Vector3 = e.position + Vector3(0, 0.4, 0)
	arrow.global_position = a
	if a.distance_to(b) > 0.1:
		arrow.look_at(b, Vector3.UP, true)
	var tw := arrow.create_tween()
	tw.tween_property(arrow, "global_position", b, clampf(a.distance_to(b) / 30.0, 0.08, 0.4))
	tw.tween_callback(arrow.queue_free)


## You became host: the enemies are yours to run now (their AI starts here).
func mp_take_over_enemies() -> void:
	for w in wolves:
		w.ai_target = null


## MP5, the host: whether anyone else in the party is within `r` of `pos`
## (enemies near them think as often as those near you).
func _near_party(pos: Vector2, r: float) -> bool:
	if shared_combat == null or not shared_combat.is_host():
		return false
	for t in shared_combat.party_targets():
		if t.pos.distance_to(pos) <= r:
			return true
	return false



## MP5+: one of your soldiers bitten by an enemy of the host's (the room checked it).
func mp_soldier_bitten(s, bite: float, e) -> void:
	if s == null or not is_instance_valid(s) or s.dead:
		return
	audio.play("hit" if e != null and e.is_raider() else "wolf_bite", s.position, -2.0)
	if s.hurt(bite):
		_on_soldier_fallen(s)



## MP5+: the host's news for the party: a camp cleared together, a purge.
func mp_news(k: String, d: String, a: int, b: int) -> void:
	match k:
		"camp":
			var parts := d.split("|")
			var id := parts[0]
			hud.toast("%s has been cleared. Well fought!" % (parts[1] if parts.size() > 1 else "The camp"))
			audio.play("discover")
			camps_cleared[id] = day
			_xp("combat", Progression.XP_CAMP_CLEARED, "camp:%s:%d" % [id, day])
			_obj_refresh()
			_quest_event("clear", id)
		"purge":
			hud.toast("The purge begins at the host's vault! %d waves of raiders: hold them off together." % a)
			audio.play("wolf_howl", player.position, 0.0, 0.0)
		"wave":
			hud.toast("Wave %d of %d: raiders from the %s!" % [a, b, d])
			hud.set_banner("PURGE  ·  wave %d of %d (the host's vault)" % [a, b])
		"purge_end":
			hud.set_banner("")
			hud.toast("The purge is over: the vault held!" if d == "won" else d)
