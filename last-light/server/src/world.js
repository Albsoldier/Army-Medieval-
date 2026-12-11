// MP4 (MULTIPLAYER_MP4_SHARED_WORLD_INTERACTION.md): the shared world's rules
// for the room server: what grows where (world_table.js, exported from the
// game's own world generation), what a strike on it gives, how things grow
// back, and which places can be found and searched. These mirror
// game/scripts/world.gd harvest() and regrow(), and poi.gd LOOT, exactly; the
// room uses them so that a player's game never decides by itself that it
// gathered something. Pure functions: the node tests run them directly.
import { WORLD_SIZE, PROP_KINDS, PROPS_B64, PLACES } from "./world_table.js";

// The prop kinds a cell can hold once changed (world.gd CHANGE_TYPES), by index.
export const CHANGE_TYPES = ["tree", "stump", "rock", "iron_rock", "rubble", "bush", "bush_empty", "cleared", "gold_rock"];
export const HARVESTABLE = ["tree", "rock", "iron_rock", "gold_rock", "bush"];
export const REGROW_DAYS = { stump: 5, rubble: 6, bush_empty: 2 };
export const START_HP = 3;
export const SEASONS = ["spring", "summer", "autumn", "winter"];
// poi.gd LOOT: what each kind of place holds (taken once).
export const LOOT = {
  lighthouse: { iron: 3, wood: 6, stone: 4 },
  shipwreck: { iron: 2, wood: 8, cooked_meat: 2 },
  ruins: { stone: 8, iron: 1, berries: 6 },
  cave: { ore: 4, iron: 1, stone: 5 },
  shrine: {},
  camp: { wood: 6, berries: 5, hide: 1, cooked_meat: 1 },
  hoard: { gold: 6, iron: 6, hide: 3, smoked_meat: 3 },
};
// Reach, in metres (one tile), from where the player last said they were. The
// game's own reach is 1.6 m for a strike (INTERACT_RADIUS), 3 m to search a
// place and 6.9 m to find one (more with Keen Eye); these add room for a
// position that is up to a few updates old.
export const REACH_GATHER_M = 3.5;
export const REACH_LOOT_M = 5;
export const REACH_FIND_M = 14;
export const STRIKE_MIN_MS = 200;   // the game swings at most every 0.3 s
// main.gd AXE_WOOD, PICK_STONE, PICK_ORE: per strike with the tool in hand.
export const TOOL_YIELD = 20;
// progression.gd: Woodcutter and Quarryman +10% a rank (the fraction carried to
// the next strike), Forager one more handful a rank.
export const SKILL_SHARE = 0.1;
export const DAY_LENGTH_S = 960;   // main.gd DAY_LENGTH

let base = null;   // Uint8Array(WORLD_SIZE^2): each cell's starting prop (index into PROP_KINDS)

export function baseProps() {
  if (base) return base;
  base = new Uint8Array(WORLD_SIZE * WORLD_SIZE);
  const bytes = Uint8Array.from(atob(PROPS_B64), (c) => c.charCodeAt(0));
  let i = 0;
  let at = -1;
  while (i < bytes.length) {
    let gap = 0;
    let shift = 0;
    for (;;) {
      const b = bytes[i++];
      gap |= (b & 127) << shift;
      if (b < 128) break;
      shift += 7;
    }
    at += gap;
    base[at] = bytes[i++];
  }
  return base;
}

export function inWorld(x, z) {
  return Number.isInteger(x) && Number.isInteger(z) && x >= 0 && z >= 0 && x < WORLD_SIZE && z < WORLD_SIZE;
}

export function cellIndex(x, z) {
  return z * WORLD_SIZE + x;
}

// A cell's prop now: its change [type index, hp, regrow day] if any, else what grew there.
export function propAt(changes, x, z) {
  const i = cellIndex(x, z);
  const c = changes.get(i);
  if (c) return { type: CHANGE_TYPES[c[0]], hp: c[1], rd: c[2] };
  const k = PROP_KINDS[baseProps()[i]];
  return k ? { type: k, hp: START_HP, rd: 0 } : null;
}

// One strike (world.gd harvest): returns {why} or {item, amount, entry} where
// entry is the cell's new [type index, hp, regrow day].
export function strike(prop, day, season) {
  if (!prop || !HARVESTABLE.includes(prop.type)) return { why: "nothing_there" };
  let type = prop.type;
  let hp = prop.hp;
  let item;
  let amount = 1;
  switch (type) {
    case "tree": item = "wood"; hp -= 1; if (hp <= 0) type = "stump"; break;
    case "rock": item = "stone"; hp -= 1; if (hp <= 0) type = "rubble"; break;
    case "iron_rock": item = "ore"; hp -= 1; if (hp <= 0) type = "rubble"; break;
    case "gold_rock": item = "gold"; hp -= 1; if (hp <= 0) type = "rubble"; break;
    case "bush":
      if (season === "winter") return { why: "winter" };
      item = "berries";
      amount = season === "autumn" ? 5 : 3;
      type = "bush_empty";
      break;
  }
  const rd = REGROW_DAYS[type] ? day + REGROW_DAYS[type] : prop.rd;
  return { item, amount, entry: [CHANGE_TYPES.indexOf(type), hp, rd] };
}

// A strike's full yield, as main.gd works it out (_tool_bonus, _skill_yield):
// the tool counts only if it's in hand AND in the player's saved kit. `carry`
// (per item, kept by the room per player) holds the skills' fractions.
export function fullYield(item, base, held, kit, carry) {
  const k = kit ?? { a: 0, p: 0, w: 0, q: 0, f: 0 };
  let amount = base;
  let toolMissing = false;
  if (item === "wood" && held === 1) (k.a ? (amount *= TOOL_YIELD) : (toolMissing = true));
  if (["stone", "ore", "gold"].includes(item) && held === 2) (k.p ? (amount *= TOOL_YIELD) : (toolMissing = true));
  if (item === "berries") return { amount: amount + k.f, toolMissing };
  const share = item === "wood" ? k.w * SKILL_SHARE : ["stone", "ore", "gold"].includes(item) ? k.q * SKILL_SHARE : 0;
  if (share > 0) {
    const extra = amount * share + (carry[item] ?? 0);
    const whole = Math.floor(extra + 0.0001);
    carry[item] = Math.max(extra - whole, 0);
    amount += whole;
  }
  return { amount, toolMissing };
}

// world.gd regrow: changes whose day has come are removed (the cell is as it grew).
export function regrown(changes, day) {
  const out = [];
  for (const [i, c] of changes) if (c[2] > 0 && c[2] <= day) out.push(i);
  return out;
}

// A change sent by the host's game (its own felled trees, cleared ground): checked.
export function cleanChange(row) {
  if (!Array.isArray(row) || row.length !== 5) return null;
  const [x, z, t, hp, rd] = row;
  if (!inWorld(x, z) || !Number.isInteger(t) || t < 0 || t >= CHANGE_TYPES.length) return null;
  if (!Number.isInteger(hp) || hp < 0 || hp > START_HP || !Number.isInteger(rd) || rd < 0 || rd > 1e6) return null;
  return [x, z, t, hp, rd];
}

const placeById = new Map(PLACES.map(([id, kind, x, z]) => [id, { id, kind, x, z }]));

export function place(id) {
  return typeof id === "string" ? placeById.get(id) ?? null : null;
}

// Metres between a player (x, z) and a cell's middle.
export function distToCell(px, pz, x, z) {
  return Math.hypot(px - (x + 0.5), pz - (z + 0.5));
}
