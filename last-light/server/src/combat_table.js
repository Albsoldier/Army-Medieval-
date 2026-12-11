// MP5 (MULTIPLAYER_MP5_COOPERATIVE_COMBAT.md): the game's own combat numbers,
// made by game/tools/export_combat_table.gd from gear.gd, player.gd, wolf.gd,
// raider.gd, soldier.gd, upgrades.gd and progression.gd. Do not edit: run the
// tool again if any of them change. Reach is in game pixels (16 to a metre),
// times between strikes in seconds.
export const WEAPONS = {"axe":{"c":0.45,"d":2,"r":24.0},"hands":{"c":0.45,"d":1,"r":24.0},"spear":[{"c":0.45,"d":2,"r":34.0},{"c":0.45,"d":3,"r":34.0},{"c":0.45,"d":5,"r":34.0},{"c":0.45,"d":8,"r":34.0},{"c":0.45,"d":12,"r":34.0},{"c":0.45,"d":14,"r":34.0},{"c":0.45,"d":16,"r":34.0},{"c":0.6,"d":18,"r":44.0}],"sword":[{"c":0.3,"d":6,"r":27.0},{"c":0.3,"d":10,"r":27.0},{"c":0.3,"d":15,"r":27.0},{"c":0.36,"d":18,"r":30.0},{"c":0.3,"d":21,"r":27.0}]};
export const ENEMIES = {"dire":{"bite":30.0,"hp":26,"loot":{"hide":3,"raw_meat":5},"raider":false},"grey":{"bite":12.0,"hp":3,"loot":{"hide":1,"raw_meat":2},"raider":false},"raider":{"bite":14.0,"hp":14,"loot":{"cooked_meat":1,"iron":1,"wood":4},"raider":true},"raider_chief":{"bite":24.0,"hp":45,"loot":{"gold":2,"iron":3,"steel":1},"raider":true},"timber":{"bite":18.0,"hp":10,"loot":{"hide":2,"raw_meat":3},"raider":false}};
export const ENEMY_KINDS = ["grey","timber","dire","raider","raider_chief"];
export const ARMY_MAX_HIT = 7;
export const QUICK_HANDS_PER_RANK = 0.05;
export const SOLDIERS = {"archer":{"c":1.3,"d":4,"r":130.0},"cavalry":{"c":0.9,"d":5,"r":30.0},"centurion":{"c":0.8,"d":5,"r":26.0},"legionary":{"c":0.8,"d":4,"r":26.0}};
export const SOLDIER_KINDS = ["legionary","archer","cavalry","centurion"];
