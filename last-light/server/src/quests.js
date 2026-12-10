// Phase 12C (GRAPHICS_PHASE_12C_QUESTS_MISSIONS.md): the rules a cloud save's
// quests must keep. The game (game/scripts/quests.gd) is the source of these
// ids and stage counts; test/quests.test.js checks they agree.
//
// As with progression and objectives, the browser writes the save, so the
// server refuses what no honest game could hold: unknown quests, the story's
// chapters done out of order or more than one under way, a stage past the
// quest's last, more than three side quests at once, a reward claimed for a
// quest not done, a quest both done and under way, and (with the save's
// progression) experience paid for a quest the quests don't show as claimed.
// Saves without quests (older saves, or ?quests=0 with none to keep) are
// accepted as before.

// id: [kind, stages]
export const QUESTS = {
  ashes_of_the_watch: ["main", 3],
  wreckers_tide: ["main", 4],
  the_last_light: ["main", 4],
  keepers_ledger: ["main", 4],
  the_red_sail: ["main", 4],
  keepers_of_the_light: ["main", 4],
  firewood: ["side", 2],
  hunters_due: ["side", 2],
  stone_for_walls: ["side", 2],
  iron_for_tools: ["side", 2],
  harvest_share: ["side", 2],
  lost_cargo: ["side", 3],
  cave_echoes: ["side", 3],
  pilgrimage: ["side", 2],
};
// Phase 12C's quests: 12E's "Taleteller" asks for these (16A's chapters came after).
export const TALE = ["ashes_of_the_watch", "wreckers_tide", "the_last_light", "firewood", "hunters_due", "stone_for_walls",
  "iron_for_tools", "harvest_share", "lost_cargo", "cave_echoes", "pilgrimage"];
export const MAIN = Object.keys(QUESTS).filter((id) => QUESTS[id][0] === "main");
export const MAX_ACTIVE_SIDE = 3;

const isInt = (v) => Number.isInteger(v);
const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);

// Returns "" if `q` (a save's "quests") is acceptable, or why not.
export function checkQuests(q, progression) {
  if (q === undefined || q === null) return "";
  if (!isObject(q)) return "not_an_object";
  const done = q.done ?? [];
  const claimed = q.claimed ?? [];
  const active = q.active ?? {};
  if (!Array.isArray(done) || !Array.isArray(claimed) || !isObject(active)) return "bad_lists";
  if ([...done, ...claimed, ...Object.keys(active)].some((id) => !QUESTS[id])) return "unknown_quest";
  const doneSet = new Set(done);
  for (let i = 1; i < MAIN.length; i++) {
    if (doneSet.has(MAIN[i]) && !doneSet.has(MAIN[i - 1])) return "story_out_of_order";
  }
  const activeMain = Object.keys(active).filter((id) => QUESTS[id][0] === "main");
  if (activeMain.length > 1) return "story_out_of_order";
  if (activeMain.length === 1) {
    const i = MAIN.indexOf(activeMain[0]);
    if ((i > 0 && !doneSet.has(MAIN[i - 1])) || doneSet.has(activeMain[0])) return "story_out_of_order";
  }
  if (Object.keys(active).filter((id) => QUESTS[id][0] === "side").length > MAX_ACTIVE_SIDE) return "too_many_side_quests";
  for (const [id, a] of Object.entries(active)) {
    if (doneSet.has(id)) return "done_and_active";
    if (!isObject(a)) return "bad_active";
    const stage = a.stage ?? 0;
    if (!isInt(stage) || stage < 0 || stage >= QUESTS[id][1]) return "bad_stage";
    const progress = a.progress ?? [];
    if (!Array.isArray(progress) || progress.some((n) => !isInt(n) || n < 0 || n > 100000)) return "bad_progress";
    for (const k of ["place", "camp", "giver"]) {
      if (a[k] !== undefined && (typeof a[k] !== "string" || a[k].length > 64)) return "bad_active";
    }
  }
  if (claimed.some((id) => !doneSet.has(id))) return "claimed_not_done";
  const failed = q.failed ?? {};
  if (!isObject(failed) || Object.entries(failed).some(([id, n]) => !QUESTS[id] || QUESTS[id][0] !== "side" || !isInt(n) || n < 1)) return "bad_failed";
  if (isObject(progression) && Array.isArray(progression.firsts)) {
    const claimedSet = new Set(claimed);
    for (const key of progression.firsts) {
      if (typeof key === "string" && key.startsWith("quest:") && !claimedSet.has(key.slice(6))) return "reward_without_claim";
    }
  }
  return "";
}
