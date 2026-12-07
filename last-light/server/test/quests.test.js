// Phase 12C: the cloud save's quest rules (src/quests.js).
import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createClient } from "@libsql/client";
import { handle } from "../src/app.js";
import { QUESTS, checkQuests } from "../src/quests.js";

const schema = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");
const NOW = Date.UTC(2026, 11, 10, 12, 0, 0);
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

test("the server's quests are the game's (game/scripts/quests.gd)", () => {
  const gd = readFileSync(new URL("../../game/scripts/quests.gd", import.meta.url), "utf8");
  const found = {};
  // Each quest: its id and kind, then its stages (each a {"text": ... } line) until the next quest.
  const parts = gd.split(/\n\t\{"id": "/).slice(1);
  for (const part of parts) {
    const m = part.match(/^(\w+)", "kind": "(main|side)"/);
    if (!m) continue;
    const body = part.split(/\n\t\{"id": "/)[0];
    found[m[1]] = [m[2], (body.match(/\{"text": /g) || []).length];
  }
  assert.deepEqual(found, QUESTS);
});

test("quests a game can hold are accepted", () => {
  for (const [q, p] of [
    [undefined, undefined],
    [null, null],
    [{ v: 1 }, null],
    [{ v: 1, done: ["ashes_of_the_watch", "firewood"], claimed: ["ashes_of_the_watch"], failed: { hunters_due: 1 }, tracked: "cave_echoes",
       active: { wreckers_tide: { stage: 2, progress: [0], place: "shipwreck-1", camp: "camp-2" }, cave_echoes: { stage: 0, progress: [0], place: "cave-0", giver: "Aldo" } } },
     { level: 4, firsts: ["quest:ashes_of_the_watch", "obj:first_light"] }],
  ]) {
    assert.equal(checkQuests(q, p), "", JSON.stringify(q));
  }
});

test("quests no game could hold are refused", () => {
  const cases = {
    not_an_object: [[1], null],
    unknown_quest: [{ done: ["dragon"] }, null],
    story_out_of_order: [{ done: ["wreckers_tide"] }, null],
    too_many_side_quests: [{ active: { firewood: {}, hunters_due: {}, stone_for_walls: {}, iron_for_tools: {} } }, null],
    bad_stage: [{ active: { firewood: { stage: 2 } } }, null],
    done_and_active: [{ done: ["firewood"], active: { firewood: { stage: 0 } } }, null],
    claimed_not_done: [{ claimed: ["firewood"] }, null],
    bad_failed: [{ failed: { ashes_of_the_watch: 1 } }, null],
    reward_without_claim: [{ done: ["firewood"] }, { level: 2, firsts: ["quest:firewood"] }],
  };
  for (const [why, [q, p]] of Object.entries(cases)) assert.equal(checkQuests(q, p), why, JSON.stringify(q));
  assert.equal(checkQuests({ active: { ashes_of_the_watch: {}, wreckers_tide: {} } }), "story_out_of_order");
});

test("a cloud save with impossible quests is refused; others are kept", async () => {
  const p = (await call("POST", "/api/players", { body: { name: "Ada" } })).data;
  const save = { version: 1, day: 3, player: {}, progression: { level: 3, firsts: ["quest:firewood"] },
    quests: { done: ["firewood"], claimed: ["firewood"], active: { ashes_of_the_watch: { stage: 1, progress: [0], place: "ruins-0" } } } };
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 10, save } })).status, 200);
  const cheat = { ...save, quests: { done: ["the_last_light"], claimed: ["the_last_light"] } };
  const refused = await call("PUT", "/api/save", { token: p.token, body: { saved_at: 20, save: cheat } });
  assert.equal(refused.status, 400);
  assert.equal(refused.data.error, "bad_quests");
  assert.deepEqual((await call("GET", "/api/save", { token: p.token })).data.save, save);
  const old = { version: 1, day: 5, player: {} };   // a save from before 12C
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 30, save: old } })).status, 200);
});
