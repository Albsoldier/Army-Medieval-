// Phase 12D (GRAPHICS_PHASE_12D_NEW_CONTENT_UNLOCKABLES.md): the rules a cloud
// save's unlocked content must keep. The game (game/scripts/unlocks.gd) is
// the source of these requirements; test/unlocks.test.js checks they agree.
//
// The server can't see the play, but it can check each unlock against the
// rest of the same save: a level or skill rank in "progression", an
// objective or a milestone tier in "objectives", a quest in "quests", places
// searched in "places.looted" (ids are "<type>-<n>"). It also refuses content
// that's locked but present anyway: a gated gear tier held in "player.gear" (the
// spears, swords, armour and shields of 12D), or a
// beacon among "structures", without its unlock. Saves without unlocks and
// without the new content are accepted as before.
import { MILESTONES } from "./objectives.js";

// id: [requirements, gear [kind, tier] or building kind]
export const UNLOCKS = {
  officer_spear: [[["quest", "wreckers_tide"], ["level", 8]], ["spear", 5]],
  pilum: [[["objective", "hold_the_line"], ["level", 9]], ["spear", 6]],
  lance: [[["quest", "the_last_light"], ["milestone", "warlord", 1]], ["spear", 7]],
  war_sword: [[["objective", "chieftain"], ["level", 7]], ["sword", 3]],
  ember_blade: [[["quest", "the_last_light"], ["level", 10]], ["sword", 4]],
  chieftain_shield: [[["objective", "chieftain"]], ["shield", 2]],
  centurion_scutum: [[["milestone", "warlord", 1], ["milestone", "camp_breaker", 1]], ["shield", 3]],
  emberforged_armour: [[["quest", "the_last_light"]], ["armour", 4]],
  pitch_torch: [[["looted", "ruins", 1]], null],
  hearty_stew: [[["milestone", "founder", 1], ["skill", "forager", 1]], null],
  beacon: [[["objective", "keepers_light"], ["level", 6]], "beacon"],
};

const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);

function met(req, save) {
  const p = isObject(save.progression) ? save.progression : {};
  const o = isObject(save.objectives) ? save.objectives : {};
  const q = isObject(save.quests) ? save.quests : {};
  switch (req[0]) {
    case "level":
      return Number.isInteger(p.level) && p.level >= req[1];
    case "skill":
      return isObject(p.ranks) && Number.isInteger(p.ranks[req[1]]) && p.ranks[req[1]] >= req[2];
    case "objective":
      return Array.isArray(o.done) && o.done.includes(req[1]);
    case "milestone": {
      const m = MILESTONES[req[1]];
      const v = isObject(o.stats) ? o.stats[m[0]] ?? 0 : 0;
      return m[1].filter((t) => v >= t).length >= req[2];
    }
    case "quest":
      return Array.isArray(q.done) && q.done.includes(req[1]);
    case "looted": {
      const looted = isObject(save.places) && Array.isArray(save.places.looted) ? save.places.looted : [];
      return looted.filter((id) => typeof id === "string" && id.startsWith(req[1] + "-")).length >= req[2];
    }
  }
  return false;
}

// Returns "" if the save's unlocks (and the new content in it) are acceptable, or why not.
export function checkUnlocks(save) {
  const u = save.unlocks;
  let unlocked = [];
  if (u !== undefined && u !== null) {
    if (!isObject(u)) return "not_an_object";
    unlocked = u.unlocked ?? [];
    const fresh = u.new ?? [];
    if (!Array.isArray(unlocked) || !Array.isArray(fresh)) return "bad_lists";
    if (unlocked.some((id) => !UNLOCKS[id])) return "unknown_unlock";
    if (fresh.some((id) => !unlocked.includes(id))) return "bad_new";
    for (const id of unlocked) {
      if (!UNLOCKS[id][0].every((r) => met(r, save))) return "requirements_not_met";
    }
  }
  // Locked content present anyway.
  const gear = isObject(save.player) && isObject(save.player.gear) ? save.player.gear : {};
  for (const [id, [, what]] of Object.entries(UNLOCKS)) {
    // The tier held is exactly the locked one (a better tier has its own unlock; one
    // can be made without the tiers between, so they aren't required).
    if (Array.isArray(what) && gear[what[0]] === what[1] && !unlocked.includes(id)) return "locked_content";
    if (typeof what === "string" && Array.isArray(save.structures) && save.structures.some((s) => Array.isArray(s) && s[2] === what) && !unlocked.includes(id)) {
      return "locked_content";
    }
  }
  return "";
}
