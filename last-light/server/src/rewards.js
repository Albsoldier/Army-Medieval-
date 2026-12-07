// Phase 12E (GRAPHICS_PHASE_12E_REWARDS_SYSTEM.md): the rules a cloud save's
// rewards must keep. The game (game/scripts/rewards.gd, poi.gd, world.gd) is
// the source of these tables; test/rewards.test.js checks they agree.
//
// The server can't see the play, but every reward in a save's ledger
// ("rewards.claimed") must follow from the rest of the same save:
//   quest:<id>      a quest claimed in "quests.claimed"
//   obj:<id>        an objective claimed in "objectives.claimed"
//   ms:<id>:<t>     a milestone tier claimed ("objectives.ms")
//   loot:<place>    a place searched ("places.looted")
//   level:<n>       a level reached ("progression.level")
//   chart:<kind>    every place of that kind found ("places.found"; the island
//                   is fixed, so are the counts)
//   ach:<id>        an achievement whose conditions the save shows (or, for
//                   one about what stands now, what it needs: a Beacon can't
//                   be raised without its unlock, walls not without building)
// The history ("rewards.log") may only list claimed rewards, once each, with
// whole, non-negative amounts of real items; the rewards the game's tables fix
// (levels, charts, achievements, places' finds) must give exactly those. And
// experience paid under 12E's keys (12A's "progression.firsts") must have its
// reward in the ledger, so the ledger can't be stripped to pay it again.
// Saves without rewards and without 12E's keys are accepted as before.
import { MILESTONES } from "./objectives.js";
import { QUESTS } from "./quests.js";
import { UNLOCKS } from "./unlocks.js";
import { SKILLS } from "./progression.js";

export const LOG_MAX = 200;
const MAX_CLAIMED = 2000;
const STAT_MAX = 1000000;
export const ITEMS = ["wood", "stone", "berries", "raw_meat", "cooked_meat", "smoked_meat", "stew", "ore", "iron", "hide",
  "salve", "gold", "steel", "wheat", "bread"];
export const CATEGORIES = ["quest", "objective", "milestone", "exploration", "level", "achievement"];
// level: items
export const LEVEL_REWARDS = {
  3: { salve: 2, bread: 3 },
  5: { iron: 6, hide: 3 },
  8: { steel: 4, salve: 2 },
  10: { steel: 5, gold: 3 },
  12: { smoked_meat: 6, gold: 4 },
  15: { steel: 8, gold: 6 },
  18: { gold: 8, salve: 4 },
  20: { gold: 12, steel: 10 },
};
// kind: [experience, items]
export const CHARTS = {
  lighthouse: [60, { steel: 2, gold: 2 }],
  shipwreck: [60, { iron: 4, hide: 4 }],
  ruins: [80, { stone: 20, salve: 2 }],
  cave: [60, { ore: 8, steel: 2 }],
  shrine: [60, { salve: 3, bread: 4 }],
  camp: [80, { hide: 6, smoked_meat: 4 }],
};
// world.gd POI_COUNTS
export const POI_COUNTS = { lighthouse: 2, shipwreck: 4, ruins: 6, cave: 4, shrine: 4, camp: 6 };
// poi.gd LOOT: what each kind of place gives when searched
export const LOOT = {
  lighthouse: { iron: 3, wood: 6, stone: 4 },
  shipwreck: { iron: 2, wood: 8, cooked_meat: 2 },
  ruins: { stone: 8, iron: 1, berries: 6 },
  cave: { ore: 4, iron: 1, stone: 5 },
  shrine: {},
  camp: { wood: 6, berries: 5, hide: 1, cooked_meat: 1 },
  hoard: { gold: 6, iron: 6, hide: 3, smoked_meat: 3 },
};
// id: [experience, items]
export const ACHIEVEMENTS = {
  lamplighter: [60, { gold: 3 }],
  fortress: [80, { stone: 20, steel: 2 }],
  armed: [120, { gold: 6 }],
  treasure_seeker: [80, { gold: 4 }],
  taleteller: [150, { gold: 8 }],
  collector: [100, { steel: 4, gold: 4 }],
  master: [50, { salve: 3 }],
  shieldbearer: [60, { hide: 4 }],
};

const isInt = (v) => Number.isInteger(v);
const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);
const list = (v) => (Array.isArray(v) ? v : []);
const sameItems = (a, b) => {
  const ka = Object.keys(a);
  return ka.length === Object.keys(b).length && ka.every((k) => a[k] === b[k]);
};

// What a save shows of an achievement (what it needs, for one about what stands now).
function achievementShown(id, save, rewards) {
  const unlocked = list(isObject(save.unlocks) ? save.unlocks.unlocked : []);
  const o = isObject(save.objectives) ? save.objectives : {};
  const stats = isObject(o.stats) ? o.stats : {};
  const q = isObject(save.quests) ? save.quests : {};
  const looted = list(isObject(save.places) ? save.places.looted : []);
  const ranks = isObject(save.progression) && isObject(save.progression.ranks) ? save.progression.ranks : {};
  switch (id) {
    case "lamplighter":
      return unlocked.includes("beacon");
    case "fortress":
      return isInt(stats.built) && stats.built >= 22;
    case "armed":
      return ["lance", "ember_blade", "emberforged_armour", "centurion_scutum"].every((u) => unlocked.includes(u));
    case "treasure_seeker":
      return ["lighthouse", "shipwreck", "ruins", "cave", "camp", "hoard"].every((k) =>
        looted.some((p) => typeof p === "string" && p.startsWith(k + "-")));
    case "taleteller":
      return Object.keys(QUESTS).every((id2) => list(q.done).includes(id2));
    case "collector":
      return Object.keys(UNLOCKS).every((u) => unlocked.includes(u));
    case "master":
      return Object.entries(ranks).some(([s, r]) => SKILLS[s] && r === SKILLS[s][0]);
    case "shieldbearer": {
      const st = isObject(rewards.stats) ? rewards.stats : {};
      return isInt(st.blocks) && st.blocks >= 50;
    }
  }
  return false;
}

// Whether the rest of the save shows reward `key` earned; "" if so, or why not.
function eligible(key, save, rewards) {
  const [kind, id, extra] = key.split(":");
  const o = isObject(save.objectives) ? save.objectives : {};
  const q = isObject(save.quests) ? save.quests : {};
  const places = isObject(save.places) ? save.places : {};
  switch (kind) {
    case "quest":
      return list(q.claimed).includes(id) ? "" : "not_earned";
    case "obj":
      return list(o.claimed).includes(id) ? "" : "not_earned";
    case "ms": {
      const t = Number(extra);
      if (!MILESTONES[id] || !isInt(t) || t < 1) return "unknown_reward";
      const ms = isObject(o.ms) ? o.ms : {};
      return isInt(ms[id]) && ms[id] >= t ? "" : "not_earned";
    }
    case "loot":
      return list(places.looted).includes(id) ? "" : "not_earned";
    case "level": {
      const n = Number(id);
      if (!isInt(n) || n < 2) return "unknown_reward";
      const level = isObject(save.progression) ? save.progression.level : undefined;
      return isInt(level) && level >= n ? "" : "not_earned";
    }
    case "chart": {
      if (!CHARTS[id]) return "unknown_reward";
      const found = list(places.found).filter((p) => typeof p === "string" && p.startsWith(id + "-")).length;
      return found >= POI_COUNTS[id] ? "" : "not_earned";
    }
    case "ach":
      if (!ACHIEVEMENTS[id]) return "unknown_reward";
      return achievementShown(id, save, rewards) ? "" : "not_earned";
  }
  return "unknown_reward";
}

const CATEGORY_OF = { quest: "quest", obj: "objective", ms: "milestone", loot: "exploration", chart: "exploration", level: "level", ach: "achievement" };

// What a fixed reward gives: [experience (or null: not fixed), items (or null)].
function fixed(key) {
  const [kind, id] = key.split(":");
  switch (kind) {
    case "level":
      return [0, LEVEL_REWARDS[Number(id)] ?? {}];
    case "chart":
      return CHARTS[id] ? [CHARTS[id][0], CHARTS[id][1]] : [null, null];
    case "ach":
      return ACHIEVEMENTS[id] ? [ACHIEVEMENTS[id][0], ACHIEVEMENTS[id][1]] : [null, null];
    case "loot": {
      const type = id.split("-")[0];
      return [0, LOOT[type] ?? null];
    }
  }
  return [null, null];
}

// Returns "" if the save's rewards are acceptable, or why not.
export function checkRewards(save) {
  const r = save.rewards;
  const firsts = isObject(save.progression) ? list(save.progression.firsts) : [];
  const ours = firsts.filter((k) => typeof k === "string" && /^(level|chart|ach):/.test(k));
  if (r === undefined || r === null) return ours.length > 0 ? "reward_without_claim" : "";
  if (!isObject(r)) return "not_an_object";
  const claimed = r.claimed ?? [];
  if (!Array.isArray(claimed) || claimed.length > MAX_CLAIMED) return "bad_claimed";
  if (claimed.some((k) => typeof k !== "string" || k.length > 64)) return "bad_claimed";
  const claimedSet = new Set(claimed);
  if (claimedSet.size !== claimed.length) return "duplicate_claim";
  if (r.stats !== undefined) {
    if (!isObject(r.stats)) return "bad_stats";
    for (const [k, v] of Object.entries(r.stats)) {
      if (k !== "blocks" || !isInt(v) || v < 0 || v > STAT_MAX) return "bad_stats";
    }
  }
  for (const key of claimed) {
    const why = eligible(key, save, r);
    if (why !== "") return why;
  }
  const log = r.log ?? [];
  if (!Array.isArray(log) || log.length > LOG_MAX) return "bad_log";
  const seen = new Set();
  for (const e of log) {
    if (!isObject(e) || typeof e.k !== "string" || !claimedSet.has(e.k)) return "log_without_claim";
    if (seen.has(e.k)) return "duplicate_claim";
    seen.add(e.k);
    if (CATEGORY_OF[e.k.split(":")[0]] !== e.c) return "bad_category";
    const xp = e.xp ?? 0;
    const pts = e.pts ?? 0;
    const items = e.items ?? {};
    if (!isInt(xp) || xp < 0 || xp > 10000 || !isInt(pts) || pts < 0 || pts > 1 || !isObject(items)) return "bad_amount";
    for (const [item, n] of Object.entries(items)) {
      if (!ITEMS.includes(item) || !isInt(n) || n <= 0 || n > 10000) return "bad_amount";
    }
    const [fxp, fitems] = fixed(e.k);
    if (fitems !== null && !sameItems(items, fitems)) return "wrong_amount";
    if (fxp !== null && xp !== 0 && xp !== fxp) return "wrong_amount";
  }
  for (const k of ours) {
    if (!claimedSet.has(k)) return "reward_without_claim";
  }
  return "";
}
