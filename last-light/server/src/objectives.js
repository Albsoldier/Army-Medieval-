// Phase 12B (GRAPHICS_PHASE_12B_OBJECTIVES_MILESTONES.md): the rules a cloud
// save's objectives must keep. The game (game/scripts/objectives.gd) is the
// source of these ids and tiers; test/objectives.test.js checks they agree.
//
// As with progression (src/progression.js), saves are written by the browser,
// so the server can't see the play itself. It refuses what no honest game
// could hold: unknown objectives, main objectives done out of path order, a
// reward claimed for an objective that isn't done, a milestone tier claimed
// beyond what its statistic reached, counts out of range, and (with the
// save's progression) experience paid for an objective or milestone tier that
// the objectives don't show as claimed. Saves without objectives (older
// saves, or ?objectives=0 with none to keep) are accepted as before.

export const MAIN = ["first_light", "against_the_dark", "a_place_to_work", "shelter", "know_the_island",
  "iron_and_fire", "hold_the_line", "raider_hunt", "a_village", "the_long_night"];
export const OPTIONAL = ["wolf_hunter", "forager", "deep_seams", "smoke_and_salt", "keepers_light", "pilgrim",
  "seafarer", "watchtower", "gold_seeker", "chieftain", "harvest_home"];
// id: [statistic, tiers]
export const MILESTONES = {
  woodsman: ["wood", [100, 500, 2000, 10000]],
  stonecutter: ["stone", [100, 500, 2000, 10000]],
  builder: ["built", [5, 20, 50, 120]],
  explorer: ["places", [3, 10, 20, 30]],
  slayer: ["kills", [10, 50, 200, 500]],
  camp_breaker: ["camps", [1, 3, 6]],
  survivor: ["nights", [3, 10, 30, 100]],
  founder: ["settlers", [2, 6, 12, 20]],
  warlord: ["army", [5, 15, 30, 60]],
};
const STATS = ["wood", "stone", "built", "kills", "nights", "places", "camps", "settlers", "army"];
const STAT_MAX = 100000000;
const ALL = new Set([...MAIN, ...OPTIONAL]);

const isInt = (v) => Number.isInteger(v);
const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);

// Returns "" if `o` (a save's "objectives") is acceptable, or why not.
// `progression` (the same save's) is used to check experience paid for rewards.
export function checkObjectives(o, progression) {
  if (o === undefined || o === null) return "";
  if (!isObject(o)) return "not_an_object";
  const done = o.done ?? [];
  const claimed = o.claimed ?? [];
  if (!Array.isArray(done) || !Array.isArray(claimed)) return "bad_lists";
  if (done.some((id) => !ALL.has(id)) || claimed.some((id) => !ALL.has(id))) return "unknown_objective";
  const doneSet = new Set(done);
  for (let i = 1; i < MAIN.length; i++) {
    if (doneSet.has(MAIN[i]) && !doneSet.has(MAIN[i - 1])) return "path_out_of_order";
  }
  if (claimed.some((id) => !doneSet.has(id))) return "claimed_not_done";
  const progress = o.progress ?? {};
  if (!isObject(progress)) return "bad_progress";
  for (const [id, counts] of Object.entries(progress)) {
    if (!ALL.has(id)) return "unknown_objective";
    if (!Array.isArray(counts) || counts.some((n) => !isInt(n) || n < 0 || n > 100000)) return "bad_progress";
  }
  const stats = o.stats ?? {};
  if (!isObject(stats)) return "bad_stats";
  for (const [k, v] of Object.entries(stats)) {
    if (!STATS.includes(k) || !isInt(v) || v < 0 || v > STAT_MAX) return "bad_stats";
  }
  const ms = o.ms ?? {};
  if (!isObject(ms)) return "bad_milestones";
  for (const [id, t] of Object.entries(ms)) {
    const m = MILESTONES[id];
    if (!m) return "unknown_milestone";
    const reached = m[1].filter((th) => (stats[m[0]] ?? 0) >= th).length;
    if (!isInt(t) || t < 0 || t > reached) return "milestone_not_reached";
  }
  // Experience paid for a reward (12A's one-off keys) must match a claim here.
  if (isObject(progression) && Array.isArray(progression.firsts)) {
    const claimedSet = new Set(claimed);
    for (const key of progression.firsts) {
      if (typeof key !== "string") continue;
      if (key.startsWith("obj:") && !claimedSet.has(key.slice(4))) return "reward_without_claim";
      if (key.startsWith("ms:")) {
        const [, id, tier] = key.split(":");
        if (!MILESTONES[id] || !(Number(tier) <= (ms[id] ?? 0))) return "reward_without_claim";
      }
    }
  }
  return "";
}
