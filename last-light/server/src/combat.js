// MP5 (MULTIPLAYER_MP5_COOPERATIVE_COMBAT.md): the room's rules for shared
// combat. The game's own numbers (combat_table.js, exported from the game);
// pure functions, so the node tests run them directly.
//
// Who decides what:
// - the host's game runs the enemies (spawning, moving, choosing whom to go
//   for): the room can't run the game's AI. It registers each enemy (es), sends
//   where they are (ev, ten times a second) and says when one bites a player (bt);
// - the room keeps each enemy's identity and health, and decides every blow:
//   a player's (at: weapon from their saved kit, timing, reach, target) and the
//   host's soldiers' and defences' (ad: capped). Each blow is applied once; a
//   death is confirmed once, with its loot to whoever struck it;
// - each player's game applies a bite the room passed it to its own health,
//   with its own block and armour (no one changes another player's health).
import { WEAPONS, ENEMIES, ENEMY_KINDS, ARMY_MAX_HIT, QUICK_HANDS_PER_RANK, SOLDIERS, SOLDIER_KINDS } from "./combat_table.js";

export { ENEMY_KINDS, SOLDIER_KINDS };
export const MAX_SOLDIERS = 60;          // of one player's, shown to the others
export const SOLDIER_SLACK_M = 2.0;      // a soldier's reported place and the enemy's movement
export const SOLDIER_GAP = 0.6;          // a soldier strikes no sooner than this much of its time between strikes

// A soldier's numbers (soldier.gd KINDS): its reach, time between strikes, most damage.
export function soldierInfo(kind) {
  return SOLDIERS[kind] ?? null;
}
export const TILE = 16;                 // game pixels to a metre
export const REACH_SLACK_M = 1.6;       // a position a few updates old, and the enemy's own movement
export const COOLDOWN_SLACK = 0.7;      // strikes may come this much sooner than the game allows (network jitter)
export const BITE_RANGE_M = 3.0;        // the game bites at 0.8 m (wolves) or 1.1 m (raiders); room for stale positions
export const BITE_MIN_MS = 900;         // the game: 1.3 s between an enemy's bites
export const MAX_ENEMIES = 64;          // in a room at once
export const MAX_TARGETS = 8;           // one swing can hit everything in reach; at most this many
export const WEAPON_CODES = ["hands", "axe", "spear", "sword"];

// A weapon's numbers for a player's saved kit, or null if they don't have it.
// kit: {a: axe, sp: spear tier or -1, sw: sword tier or -1, qh: Quick Hands rank}.
export function weaponFor(code, kit) {
  const k = kit ?? {};
  switch (WEAPON_CODES[code]) {
    case "hands": return { ...WEAPONS.hands, w: "hands" };
    case "axe": return k.a ? { ...WEAPONS.axe, w: "axe" } : null;
    case "spear": return Number.isInteger(k.sp) && k.sp >= 0 && k.sp < WEAPONS.spear.length ? { ...WEAPONS.spear[k.sp], w: "spear" } : null;
    case "sword": return Number.isInteger(k.sw) && k.sw >= 0 && k.sw < WEAPONS.sword.length ? { ...WEAPONS.sword[k.sw], w: "sword" } : null;
  }
  return null;
}

// Seconds the room requires between a player's strikes with this weapon (the
// game's, with Quick Hands, less the slack).
export function minGap(weapon, kit) {
  const qh = Number.isInteger(kit?.qh) ? Math.min(Math.max(kit.qh, 0), 3) : 0;
  return weapon.c * (1 - qh * QUICK_HANDS_PER_RANK) * COOLDOWN_SLACK;
}

export function reachM(weapon) {
  return weapon.r / TILE + REACH_SLACK_M;
}

export function enemyInfo(kind) {
  return ENEMIES[kind] ?? null;
}

export function armyMaxHit() {
  return ARMY_MAX_HIT;
}

// One blow on an enemy {hp, dead}: returns {hp, died}. A dead enemy takes no more.
export function applyBlow(enemy, damage) {
  if (enemy.dead || damage <= 0) return { hp: enemy.hp, died: false, refused: enemy.dead };
  enemy.hp = Math.max(0, enemy.hp - damage);
  if (enemy.hp <= 0) {
    enemy.dead = true;
    return { hp: 0, died: true };
  }
  return { hp: enemy.hp, died: false };
}
