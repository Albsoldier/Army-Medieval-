// Phase 12A (GRAPHICS_PHASE_12A_PLAYER_PROGRESSION.md): the rules a cloud
// save's progression must keep. The game (game/scripts/progression.gd) is the
// source of these numbers; test/progression.test.js checks that both agree.
//
// The game is single-player and saves are written by the browser, so the
// server can't see how experience was earned. What it can do, and does, is
// refuse progression that no honest game could have: a level out of range,
// experience past the level's threshold, more points spent than the level
// earned, a rank past a skill's cap or its level requirement, unknown skills,
// or wrong types. Saves without progression (older saves, or ?progression=0
// with none to keep) are accepted as before.

export const XP_BASE = 80;
export const XP_GROWTH = 1.3;
export const MAX_LEVEL = 20;
export const POINTS_PER_LEVEL = 1;
export const DAILY_CAP = { combat: 250, gathering: 150, crafting: 120, building: 150 };
export const SOURCES = ["combat", "gathering", "crafting", "building", "exploration", "survival", "objectives"];
// id: [max rank, points per rank, level needed per rank]
export const SKILLS = {
  quick_hands: [3, [1, 1, 2], [2, 4, 8]],
  thick_skin: [3, [1, 1, 2], [2, 4, 8]],
  woodcutter: [3, [1, 1, 2], [2, 4, 8]],
  quarryman: [3, [1, 1, 2], [2, 4, 8]],
  forager: [2, [1, 2], [2, 4]],
  torchmaker: [2, [1, 2], [2, 4]],
  mender: [2, [1, 2], [2, 4]],
  endurance: [3, [1, 1, 2], [2, 4, 8]],
  hardy: [2, [1, 2], [2, 4]],
  pathfinder: [3, [1, 1, 2], [2, 4, 8]],
  keen_eye: [2, [1, 2], [2, 4]],
};
const MAX_FIRSTS = 5000;

// Experience from level `level` to the next (0 at the highest level).
export function xpToNext(level) {
  if (level >= MAX_LEVEL) return 0;
  return Math.round(XP_BASE * Math.pow(Math.max(level, 1), XP_GROWTH));
}

const isInt = (v) => Number.isInteger(v);
const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);

// Returns "" if `p` (a save's "progression") is acceptable, or why not.
export function checkProgression(p) {
  if (p === undefined || p === null) return "";
  if (!isObject(p)) return "not_an_object";
  const level = p.level;
  if (!isInt(level) || level < 1 || level > MAX_LEVEL) return "bad_level";
  const xp = p.xp ?? 0;
  if (!isInt(xp) || xp < 0 || (level < MAX_LEVEL ? xp >= xpToNext(level) : xp !== 0)) return "bad_xp";
  const ranks = p.ranks ?? {};
  if (!isObject(ranks)) return "bad_ranks";
  let spent = 0;
  for (const [id, rank] of Object.entries(ranks)) {
    const s = SKILLS[id];
    if (!s) return "unknown_skill";
    const [max, costs, levels] = s;
    if (!isInt(rank) || rank < 0 || rank > max) return "bad_rank";
    if (rank > 0 && level < levels[rank - 1]) return "rank_above_level";
    for (let r = 0; r < rank; r++) spent += costs[r];
  }
  if (spent > (level - 1) * POINTS_PER_LEVEL) return "too_many_points";
  const today = p.today ?? {};
  if (!isObject(today)) return "bad_today";
  for (const [k, v] of Object.entries(today)) {
    if (!(k in DAILY_CAP) || !isInt(v) || v < 0 || v > DAILY_CAP[k]) return "bad_today";
  }
  const firsts = p.firsts ?? [];
  if (!Array.isArray(firsts) || firsts.length > MAX_FIRSTS || firsts.some((f) => typeof f !== "string" || f.length > 64)) return "bad_firsts";
  const totals = p.totals ?? {};
  if (!isObject(totals)) return "bad_totals";
  for (const [k, v] of Object.entries(totals)) {
    if (!SOURCES.includes(k) || !isInt(v) || v < 0) return "bad_totals";
  }
  for (const k of ["day", "dawn"]) {
    if (p[k] !== undefined && (!isInt(p[k]) || p[k] < 0)) return "bad_" + k;
  }
  return "";
}
