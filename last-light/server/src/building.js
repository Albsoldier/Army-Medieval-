// MP6 (MULTIPLAYER_MP6_SHARED_BUILDING_AND_SETTLEMENTS.md): the room's rules for
// the shared settlement. The game's own numbers (building_table.js, exported
// from the game); pure functions, so the node tests run them directly.
//
// Who decides what:
// - the room keeps the settlement's buildings (each with the room's id, its
//   kind, place, facing, owner, level, health and any work under way) and
//   decides every building action: who may, what it costs (the game's own
//   table), whether the player has it (their ledger: their saved pack, plus
//   and minus what the room has seen since), whether the tiles are free (the
//   other buildings', and the trees and rocks there), how far away they are,
//   and the limits; refunds, repairs and upgrade work are worked out here;
// - the host's game confirms what the room can't see (the slope of the
//   ground, a room's door, the water's edge for a dock), runs the settlement
//   (the enemies' damage to it, fields, chest contents) and keeps it in its
//   save, the durable copy (its cloud save in Turso), as before.
import { BUILDINGS, BUILD_RULES } from "./building_table.js";

export { BUILDINGS, BUILD_RULES };
export const OPS = ["b", "d", "u", "h", "p"];   // build, demolish, upgrade, help with work, repair
export const BUILD_BUFFER_M = 3;          // a position a few updates old
export const NEAR_BUILDING_M = 12;        // demolish, upgrade, repair: from the building's anchor
export const HELP_NEAR_M = 9;             // help with the work (rooms are up to 8 tiles across)
export const HELP_MIN_MS = 300;           // the game: a stroke of help every 0.4 s
export const ACTION_MIN_MS = 150;
export const MAX_BUILDINGS = 1500;        // in a settlement
export const BUILD_OVER = [null, "stump", "rubble", "bush_empty", "cleared"];   // world.gd BUILD_OVER

export function kindInfo(kind) {
  return BUILDINGS[kind] ?? null;
}

// The tiles a building covers (x, z), its anchor at (x, z), facing f.
export function footprint(kind, x, z, f) {
  const info = kindInfo(kind);
  if (!info) return [];
  const feet = info.feet[info.turns ? f & 3 : 0];
  return feet.map(([dx, dz]) => [x + dx, z + dz]);
}

export function hpFactor(lv) {
  return BUILD_RULES.hp_factor[String(lv)] ?? 1;
}

export function fullHp(kind, lv) {
  const info = kindInfo(kind);
  return info ? info.hp * hpFactor(lv) : 0;
}

export function upgradeCost(kind, lv) {
  return kindInfo(kind)?.up?.[String(lv)] ?? null;
}

// What its upgrades cost up to level lv (upgrades.gd spent).
export function spentOnUpgrades(kind, lv) {
  const out = {};
  for (let l = 2; l <= lv; l++) for (const [k, n] of Object.entries(upgradeCost(kind, l) ?? {})) out[k] = (out[k] ?? 0) + n;
  return out;
}

// What taking it down gives back (main.gd _refund): everything within the
// first minute after it went up (a mistake), otherwise half; its upgrades too.
export function refund(b, now) {
  const cost = { ...kindInfo(b.k).cost };
  for (const [k, n] of Object.entries(spentOnUpgrades(b.k, Math.max(b.lv, b.to ?? 0)))) cost[k] = (cost[k] ?? 0) + n;
  const full = b.built && now - b.built <= BUILD_RULES.undo_s * 1000;
  const out = {};
  for (const [k, n] of Object.entries(cost)) {
    const v = full ? n : Math.floor(n / 2);
    if (v > 0) out[k] = v;
  }
  return out;
}

// A patch-up (main.gd _use_building): one wood (stone for a stone wall), and
// 40% of its full health, more with Mender.
export function repairOf(b, menderRank) {
  const full = fullHp(b.k, b.lv);
  return { pay: { [kindInfo(b.k).repair]: 1 }, hp: Math.min(full, Math.round((b.hp + full * (BUILD_RULES.repair_base + menderRank * BUILD_RULES.mender_per_rank)) * 10) / 10) };
}

// The work on an upgrade: seconds left now (it goes on by itself, and strokes of help shorten it).
export function workLeft(b, now) {
  if (!b.to) return 0;
  return Math.max(0, b.left - (now - b.at) / 1000);
}

// ---------- A player's ledger: what the room knows they have ----------
// Their pack as their cloud save had it when their ticket was made (signed into
// it), plus what the room has given them since (strikes, finds, loot, refunds)
// and less what it has charged (buildings, upgrades, repairs, chests). Their
// own game's crafting and eating aren't seen here, so it can only be an upper
// bound until their game next saves (a fresh ticket then resets it).
export function canAfford(ledger, cost) {
  if (!ledger) return false;
  return Object.entries(cost).every(([k, n]) => (ledger[k] ?? 0) >= n);
}

export function charge(ledger, cost) {
  for (const [k, n] of Object.entries(cost)) ledger[k] = (ledger[k] ?? 0) - n;
}

export function credit(ledger, items) {
  if (!ledger) return;
  for (const [k, n] of Object.entries(items ?? {})) if (Number.isInteger(n) && n > 0 && /^[a-z_]{1,24}$/.test(k)) ledger[k] = (ledger[k] ?? 0) + n;
}

// A pack from a save or a ticket: item -> count, checked.
export function cleanPack(p) {
  if (!p || typeof p !== "object" || Array.isArray(p)) return null;
  const out = {};
  let n = 0;
  for (const [k, v] of Object.entries(p)) {
    if (n >= 40 || !/^[a-z_]{1,24}$/.test(k) || !Number.isInteger(v) || v <= 0 || v > 1e6) continue;
    out[k] = v;
    n++;
  }
  return out;
}
