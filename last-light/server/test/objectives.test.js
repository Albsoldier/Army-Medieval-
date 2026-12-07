// Phase 12B: the cloud save's objective rules (src/objectives.js).
import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createClient } from "@libsql/client";
import { handle } from "../src/app.js";
import { MAIN, OPTIONAL, MILESTONES, checkObjectives } from "../src/objectives.js";

const schema = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");
const NOW = Date.UTC(2026, 11, 8, 12, 0, 0);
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

test("the server's objectives are the game's (game/scripts/objectives.gd)", () => {
  const gd = readFileSync(new URL("../../game/scripts/objectives.gd", import.meta.url), "utf8");
  const ids = (kind) => [...gd.matchAll(new RegExp(`\\{"id": "(\\w+)", "kind": "${kind}"`, "g"))].map((m) => m[1]);
  assert.deepEqual(ids("main"), MAIN);
  assert.deepEqual(ids("optional"), OPTIONAL);
  const ms = {};
  for (const m of gd.matchAll(/\{"id": "(\w+)", "category": "\w+", "title": "[^"]+", "stat": "(\w+)", "unit": "[^"]+", "tiers": \[([\d, ]+)\]/g)) {
    ms[m[1]] = [m[2], m[3].split(",").map(Number)];
  }
  assert.deepEqual(ms, MILESTONES);
});

test("objectives a game can hold are accepted", () => {
  for (const [o, p] of [
    [undefined, undefined],
    [null, null],
    [{ v: 1 }, null],
    [{ v: 1, done: ["first_light", "against_the_dark", "forager"], claimed: ["first_light"], progress: { a_place_to_work: [0, 1] },
       stats: { wood: 640, kills: 3 }, ms: { woodsman: 2 } },
     { level: 3, firsts: ["obj:first_light", "ms:woodsman:1", "ms:woodsman:2", "place:p1"] }],
  ]) {
    assert.equal(checkObjectives(o, p), "", JSON.stringify(o));
  }
});

test("objectives no game could hold are refused", () => {
  const cases = {
    not_an_object: [[1], null],
    unknown_objective: [{ done: ["fly"] }, null],
    path_out_of_order: [{ done: ["shelter"] }, null],
    claimed_not_done: [{ done: ["first_light"], claimed: ["forager"] }, null],
    bad_progress: [{ progress: { forager: [-1] } }, null],
    bad_stats: [{ stats: { gold: 5 } }, null],
    milestone_not_reached: [{ stats: { wood: 150 }, ms: { woodsman: 2 } }, null],
    reward_without_claim: [{ done: ["first_light"] }, { level: 2, firsts: ["obj:first_light"] }],
  };
  for (const [why, [o, p]] of Object.entries(cases)) assert.equal(checkObjectives(o, p), why, JSON.stringify(o));
  assert.equal(checkObjectives({ stats: { wood: 600 }, ms: { woodsman: 1 } }, { firsts: ["ms:woodsman:2"] }), "reward_without_claim");
});

test("a cloud save with impossible objectives is refused; others are kept", async () => {
  const p = (await call("POST", "/api/players", { body: { name: "Ada" } })).data;
  const save = { version: 1, day: 3, player: {}, progression: { level: 2, firsts: ["obj:first_light"] },
    objectives: { done: ["first_light"], claimed: ["first_light"], stats: { wood: 40 } } };
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 10, save } })).status, 200);
  const cheat = { ...save, objectives: { done: ["the_long_night"], claimed: ["the_long_night"] } };
  const refused = await call("PUT", "/api/save", { token: p.token, body: { saved_at: 20, save: cheat } });
  assert.equal(refused.status, 400);
  assert.equal(refused.data.error, "bad_objectives");
  assert.deepEqual((await call("GET", "/api/save", { token: p.token })).data.save, save);
  const old = { version: 1, day: 5, player: {} };   // a save from before 12B
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 30, save: old } })).status, 200);
});
