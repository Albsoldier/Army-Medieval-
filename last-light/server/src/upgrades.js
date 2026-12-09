// Phase 14C (GRAPHICS_PHASE_14C_SETTLEMENT_UPGRADES.md): the rules a cloud
// save's building upgrades must keep. The game (game/scripts/upgrades.gd) is
// the source of these; test/upgrades.test.js checks they agree.
//
// "upgrades" maps a building's own tile ("x,y") to [level, building to,
// seconds of work left]. Each entry must be a building in the same save's
// "structures" of a kind that has upgrades; its level 1 to 3; the level being
// built either none (0) or the next one; the work left within that level's
// work. An entry for a building at level 1 with no work under way isn't
// written. Saves without "upgrades" (before 14C) are accepted as before.

export const UPGRADE_KINDS = ["house", "barracks", "workbench", "forge", "smokehouse", "vault", "tent", "archer_tower",
  "wood_wall", "stone_wall", "gate", "oil_gate", "torch_post", "beacon", "chest", "field", "dock", "spike_trap"];
export const MAX_LEVEL = 3;
export const BUILD_TIME = { 2: 40, 3: 75 };

const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);

// "" when the save's upgrades are possible, otherwise why not.
export function checkUpgrades(save) {
  if (!isObject(save) || save.upgrades === undefined || save.upgrades === null) return "";
  if (!isObject(save.upgrades)) return "not_an_object";
  const kinds = {};
  for (const s of Array.isArray(save.structures) ? save.structures : []) {
    if (Array.isArray(s) && s.length >= 3) kinds[`${s[0]},${s[1]}`] = s[2];
  }
  const keys = Object.keys(save.upgrades);
  if (keys.length > 500) return "too_many";
  for (const key of keys) {
    if (!/^-?\d+,-?\d+$/.test(key)) return "bad_key";
    const kind = kinds[key];
    if (kind === undefined) return "no_such_building";
    if (!UPGRADE_KINDS.includes(kind)) return "not_upgradable";
    const row = save.upgrades[key];
    if (!Array.isArray(row) || row.length !== 3) return "bad_entry";
    const [level, to, left] = row;
    if (!Number.isInteger(level) || level < 1 || level > MAX_LEVEL) return "bad_level";
    if (!Number.isInteger(to) || (to !== 0 && to !== level + 1)) return "bad_work";
    if (typeof left !== "number" || !Number.isFinite(left) || left < 0) return "bad_work_left";
    if (to === 0 && (level === 1 || left !== 0)) return "bad_entry";
    if (to !== 0 && left > BUILD_TIME[to]) return "bad_work_left";
  }
  return "";
}
