// Phase 12D: the cloud save's unlock rules (src/unlocks.js).
import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createClient } from "@libsql/client";
import { handle } from "../src/app.js";
import { UNLOCKS, checkUnlocks } from "../src/unlocks.js";

const schema = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");
const NOW = Date.UTC(2026, 11, 12, 12, 0, 0);
let db;

beforeEach(async () => {
  db = createClient({ url: ":memory:" });
  await db.executeMultiple(schema);
});

async function call(method, path, { body, token } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  const req = new Request(`https://api.test${path}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  const res = await handle(req, {}, db, NOW);
  return { status: res.status, data: await res.json() };
}

test("the server's unlocks are the game's (game/scripts/unlocks.gd)", () => {
  const gd = readFileSync(new URL("../../game/scripts/unlocks.gd", import.meta.url), "utf8");
  const found = {};
  for (const m of gd.matchAll(/\{"id": "(\w+)", "kind": "(\w+)"([^\n]*)\n[^\n]*\n\t\t"reqs": (\[.*\])\},/g)) {
    const reqs = JSON.parse(m[4]);
    let what = null;
    const gear = m[3].match(/"gear": "(\w+)", "tier": (\d+)/);
    const building = m[3].match(/"building": "(\w+)"/);
    if (gear) what = [gear[1], Number(gear[2])];
    if (building) what = building[1];
    found[m[1]] = [reqs, what];
  }
  assert.deepEqual(found, UNLOCKS);
});

// A save that has earned everything.
const EARNED = {
  progression: { level: 10, ranks: { forager: 1 } },
  objectives: { done: ["first_light", "keepers_light", "hold_the_line", "chieftain"], stats: { settlers: 3, army: 5, camps: 1 } },
  quests: { done: ["ashes_of_the_watch", "wreckers_tide", "the_last_light"] },
  places: { looted: ["ruins-2", "cave-0"] },
};

test("unlocks a game can hold are accepted", () => {
  assert.equal(checkUnlocks({}), "");
  assert.equal(checkUnlocks({ unlocks: null }), "");
  assert.equal(checkUnlocks({ ...EARNED, unlocks: { unlocked: Object.keys(UNLOCKS), new: ["beacon"] },
    player: { gear: { spear: 5, armour: 4 } }, structures: [[10, 12, "beacon", 220]] }), "");
  assert.equal(checkUnlocks({ ...EARNED, unlocks: { unlocked: ["pitch_torch"] }, player: { gear: { spear: 4 } } }), "");
  // A lance made without the pilum or the officer's spear: only its own unlock counts.
  assert.equal(checkUnlocks({ ...EARNED, unlocks: { unlocked: ["lance"] }, player: { gear: { spear: 7, sword: 2, shield: 1 } } }), "");
  assert.equal(checkUnlocks({ ...EARNED, unlocks: { unlocked: ["ember_blade", "centurion_scutum"] }, player: { gear: { sword: 4, shield: 3 } } }), "");
});

test("unlocks no game could hold are refused", () => {
  assert.equal(checkUnlocks({ unlocks: [1] }), "not_an_object");
  assert.equal(checkUnlocks({ unlocks: { unlocked: ["dragon_armour"] } }), "unknown_unlock");
  assert.equal(checkUnlocks({ unlocks: { unlocked: [], new: ["beacon"] } }), "bad_new");
  // Unlocked without its requirements: level 7 isn't 8.
  assert.equal(checkUnlocks({ ...EARNED, progression: { level: 7 }, unlocks: { unlocked: ["officer_spear"] } }), "requirements_not_met");
  assert.equal(checkUnlocks({ unlocks: { unlocked: ["pitch_torch"] }, places: { looted: ["cave-1"] } }), "requirements_not_met");
  // Locked content present anyway.
  assert.equal(checkUnlocks({ player: { gear: { spear: 5 } } }), "locked_content");
  assert.equal(checkUnlocks({ structures: [[1, 2, "beacon", 100]] }), "locked_content");
  assert.equal(checkUnlocks({ player: { gear: { shield: 2 } } }), "locked_content");
  assert.equal(checkUnlocks({ ...EARNED, unlocks: { unlocked: ["pilum"] }, player: { gear: { spear: 7 } } }), "locked_content");
  assert.equal(checkUnlocks({ ...EARNED, progression: { level: 9 }, unlocks: { unlocked: ["ember_blade"] } }), "requirements_not_met");
  assert.equal(checkUnlocks({ ...EARNED, objectives: { done: [], stats: { army: 5 } }, unlocks: { unlocked: ["centurion_scutum"] } }), "requirements_not_met");
});

test("a cloud save with impossible unlocks is refused; others are kept", async () => {
  const p = (await call("POST", "/api/players", { body: { name: "Ada" } })).data;
  const save = { version: 1, day: 3, player: { gear: { spear: 4 } }, places: { looted: ["ruins-0"] }, unlocks: { unlocked: ["pitch_torch"], new: [] } };
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 10, save } })).status, 200);
  const cheat = { ...save, player: { gear: { spear: 5 } } };
  const refused = await call("PUT", "/api/save", { token: p.token, body: { saved_at: 20, save: cheat } });
  assert.equal(refused.status, 400);
  assert.equal(refused.data.error, "bad_unlocks");
  assert.deepEqual((await call("GET", "/api/save", { token: p.token })).data.save, save);
  const old = { version: 1, day: 5, player: {} };   // a save from before 12D
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 30, save: old } })).status, 200);
});
