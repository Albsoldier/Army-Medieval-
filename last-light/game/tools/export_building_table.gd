## MP6: writes server/src/building_table.js, the game's own building rules for
## the room server (which decides every building action in a multiplayer
## session): each kind's cost, health, footprint (its tiles for each facing,
## from the anchor tile), whether it turns, its upgrades (cost, health, build
## time), the repair rule, the limits on torch posts and beacons, the reach for
## building and the refund window. From structure.gd, enterable_plans.gd,
## building_catalog.gd, upgrades.gd, main.gd and progression.gd. Made once and
## committed; run it again if any of them change.
##   godot --headless --path game --script res://tools/export_building_table.gd
extends SceneTree

const Structure = preload("res://scripts/structure.gd")
const Plans = preload("res://scripts/enterable_plans.gd")
const Catalog = preload("res://scripts/building_catalog.gd")
const Upgrades = preload("res://scripts/upgrades.gd")
const Main = preload("res://scripts/main.gd")
const Progression = preload("res://scripts/progression.gd")


func _initialize() -> void:
	var types := {}
	for kind in Structure.ORDER:
		var info: Dictionary = Structure.info(kind)
		var turns := Catalog.can_turn(kind)
		var feet := []
		for f in 4:
			var cells := []
			if Structure.can_enter(kind):
				for c in Plans.cells(kind, Vector2i.ZERO, f if turns else 0):
					cells.append([c.x, c.y])
			else:
				cells.append([0, 0])
			feet.append(cells)
		var up := {}
		if Upgrades.has(kind):
			for lv in [2, 3]:
				up[str(lv)] = Upgrades.cost(kind, lv)
		types[kind] = {"cost": info["cost"], "hp": int(info["hp"]), "turns": turns, "feet": feet, "up": up,
			"repair": "stone" if kind == "stone_wall" else "wood"}
	var mender := 0.0
	for s in Progression.SKILLS:
		if s["id"] == "mender":
			mender = float(s["per_rank"])
	var rules := {"max_level": Upgrades.MAX_LEVEL, "hp_factor": Upgrades.HP_FACTOR, "build_time": Upgrades.BUILD_TIME,
		"help": Upgrades.HELP, "undo_s": Main.UNDO_SECONDS, "build_range": Main.BUILD_RANGE,
		"max_kind": {"torch_post": Main.MAX_TORCH_POSTS, "beacon": Main.MAX_BEACONS},
		"repair_base": 0.4, "mender_per_rank": mender}
	var js := """// MP6 (MULTIPLAYER_MP6_SHARED_BUILDING_AND_SETTLEMENTS.md): the game's own
// building rules, made by game/tools/export_building_table.gd from
// structure.gd, enterable_plans.gd, building_catalog.gd, upgrades.gd, main.gd and
// progression.gd. Do not edit: run the tool again if any of them change.
// feet[f]: the tiles a building covers facing f (0-3), from its anchor tile.
export const BUILDINGS = %s;
export const BUILD_RULES = %s;
""" % [JSON.stringify(types), JSON.stringify(rules)]
	var out := ProjectSettings.globalize_path("res://").path_join("../server/src/building_table.js")
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(js)
	f.close()
	print("BUILDING_TABLE %s: %d kinds, %d bytes" % [out, types.size(), js.length()])
	quit(0)
