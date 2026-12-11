## MP5: writes server/src/combat_table.js, the game's own combat numbers for the
## room server (which decides every blow in a multiplayer session): weapons'
## damage, reach and time between strikes (gear.gd, player.gd), Quick Hands
## (progression.gd), each enemy's health, bite and loot (wolf.gd, raider.gd),
## and the most one blow from soldiers or defences can do (soldier.gd,
## upgrades.gd). Made once and committed; run it again if any of those change.
##   godot --headless --path game --script res://tools/export_combat_table.gd
extends SceneTree

const Gear = preload("res://scripts/gear.gd")
const Wolf = preload("res://scripts/wolf.gd")
const Raider = preload("res://scripts/raider.gd")
const Soldier = preload("res://scripts/soldier.gd")
const Upgrades = preload("res://scripts/upgrades.gd")
const Progression = preload("res://scripts/progression.gd")


func _initialize() -> void:
	var weapons := {
		# player.gd attack_damage / attack_reach / attack_cooldown without a spear or sword
		"hands": {"d": 1, "r": 24.0, "c": Gear.SPEAR_COOLDOWN},
		"axe": {"d": 2, "r": 24.0, "c": Gear.SPEAR_COOLDOWN},
		"spear": [], "sword": [],
	}
	for kind in ["spear", "sword"]:
		var list: Array = Gear.SPEAR if kind == "spear" else Gear.SWORD
		for tier in list.size():
			weapons[kind].append({"d": int(Gear.info(kind, tier)["damage"]), "r": Gear.reach(kind, tier), "c": Gear.cooldown(kind, tier)})
	var enemies := {}
	for k in Wolf.KINDS:
		var w: Dictionary = Wolf.KINDS[k]
		enemies[k] = {"hp": int(w["hp"]), "bite": float(w["bite"]), "loot": {"raw_meat": int(w["meat"]), "hide": int(w["hide"])}, "raider": false}
	for k in Raider.RAIDERS:
		var r: Dictionary = Raider.RAIDERS[k]
		enemies[k] = {"hp": int(r["hp"]), "bite": float(r["bite"]), "loot": r["loot"], "raider": true}
	var army_max := 0
	for k in Soldier.KINDS:
		army_max = maxi(army_max, int(Soldier.KINDS[k]["damage"]) + 3)   # (soldier.gd damage(): +1 inspired, +1 rank 2, +1 rank 3)
	for v in Upgrades.TRAP_HIT.values() + Upgrades.OIL_HIT.values():
		army_max = maxi(army_max, int(v))
	var soldiers := {}
	var kinds_s := []
	for k in Soldier.KINDS:
		var s: Dictionary = Soldier.KINDS[k]
		soldiers[k] = {"d": int(s["damage"]) + 3, "r": float(s["reach"]), "c": float(s["cooldown"])}   # (d: the most, with inspiration and rank)
		kinds_s.append(k)
	var qh := 0.0
	for s in Progression.SKILLS:
		if s["id"] == "quick_hands":
			qh = float(s["per_rank"])
	var kinds := enemies.keys()
	var js := """// MP5 (MULTIPLAYER_MP5_COOPERATIVE_COMBAT.md): the game's own combat numbers,
// made by game/tools/export_combat_table.gd from gear.gd, player.gd, wolf.gd,
// raider.gd, soldier.gd, upgrades.gd and progression.gd. Do not edit: run the
// tool again if any of them change. Reach is in game pixels (16 to a metre),
// times between strikes in seconds.
export const WEAPONS = %s;
export const ENEMIES = %s;
export const ENEMY_KINDS = %s;
export const ARMY_MAX_HIT = %d;
export const QUICK_HANDS_PER_RANK = %s;
export const SOLDIERS = %s;
export const SOLDIER_KINDS = %s;
""" % [JSON.stringify(weapons), JSON.stringify(enemies), JSON.stringify(kinds), army_max, str(qh), JSON.stringify(soldiers), JSON.stringify(kinds_s)]
	var out := ProjectSettings.globalize_path("res://").path_join("../server/src/combat_table.js")
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(js)
	f.close()
	print("COMBAT_TABLE %s: %d spears, %d swords, %d enemy kinds %s, army max hit %d, quick hands %s" % [out, weapons["spear"].size(), weapons["sword"].size(), kinds.size(), kinds, army_max, qh])
	quit(0)
