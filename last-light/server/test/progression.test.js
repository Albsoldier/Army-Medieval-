// Phase 12A: the cloud save's progression rules (src/progression.js).
import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createClient } from "@libsql/client";
import { handle } from "../src/app.js";
import { SKILLS, XP_BASE, XP_GROWTH, MAX_LEVEL, POINTS_PER_LEVEL, DAILY_CAP, xpToNext, checkProgression } from "../src/progression.js";

const schema = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");
const NOW = Date.UTC(2026, 11, 7, 12, 0, 0);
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

test("the server's rules are the game's (game/scripts/progression.gd)", () => {
  const gd = readFileSync(new URL("../../game/scripts/progression.gd", import.meta.url), "utf8");
  const num = (name) => Number(gd.match(new RegExp(`const ${name} := ([0-9.]+)`))[1]);
  assert.equal(num("XP_BASE"), XP_BASE);
  assert.equal(num("XP_GROWTH"), XP_GROWTH);
  assert.equal(num("MAX_LEVEL"), MAX_LEVEL);
  assert.equal(num("POINTS_PER_LEVEL"), POINTS_PER_LEVEL);
  const caps = Object.fromEntries([...gd.match(/const DAILY_CAP := \{([^}]*)\}/)[1].matchAll(/"(\w+)": (\d+)/g)].map((m) => [m[1], Number(m[2])]));
  assert.deepEqual(caps, DAILY_CAP);
  const skills = {};
  for (const m of gd.matchAll(/\{"id": "(\w+)", [^\n]*"max": (\d+), "costs": \[([\d, ]+)\], "levels": \[([\d, ]+)\]/g)) {
    skills[m[1]] = [Number(m[2]), m[3].split(",").map(Number), m[4].split(",").map(Number)];
  }
  assert.deepEqual(skills, SKILLS);
  assert.deepEqual([1, 2, 3, 4, 5].map(xpToNext), [80, 197, 334, 485, 648]);
});

test("progression a game can have is accepted", () => {
  for (const p of [
    undefined,
    null,
    { level: 1 },
    { v: 1, level: 3, xp: 120, ranks: { quick_hands: 1 }, day: 4, today: { gathering: 64 }, firsts: ["craft:salve"], dawn: 4, totals: { gathering: 210 } },
    { level: 20, xp: 0, ranks: { quick_hands: 3, woodcutter: 3, endurance: 3, keen_eye: 2, hardy: 2 } },
  ]) {
    assert.equal(checkProgression(p), "", JSON.stringify(p));
  }
});

test("progression no game could have is refused", () => {
  const cases = {
    not_an_object: [1, 2],
    bad_level: { level: 21 },
    bad_xp: { level: 2, xp: 197 },
    unknown_skill: { level: 5, ranks: { fly: 1 } },
    bad_rank: { level: 20, ranks: { forager: 3 } },
    rank_above_level: { level: 5, ranks: { quick_hands: 3 } },
    too_many_points: { level: 3, ranks: { quick_hands: 1, woodcutter: 1, forager: 1 } },
    bad_today: { level: 2, today: { gathering: 151 } },
    bad_firsts: { level: 2, firsts: [7] },
    bad_totals: { level: 2, totals: { gathering: -1 } },
  };
  for (const [why, p] of Object.entries(cases)) assert.equal(checkProgression(p), why, JSON.stringify(p));
});

test("a cloud save with impossible progression is refused; others are kept", async () => {
  const p = (await call("POST", "/api/players", { body: { name: "Ada" } })).data;
  const save = { version: 1, day: 3, player: {}, progression: { level: 4, xp: 10, ranks: { hardy: 1 } } };
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 10, save } })).status, 200);
  const cheat = { ...save, progression: { level: 4, ranks: { quick_hands: 3 } } };
  const refused = await call("PUT", "/api/save", { token: p.token, body: { saved_at: 20, save: cheat } });
  assert.equal(refused.status, 400);
  assert.equal(refused.data.error, "bad_progression");
  assert.deepEqual((await call("GET", "/api/save", { token: p.token })).data.save, save);
  const old = { version: 1, day: 5, player: {} };   // a save from before 12A
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 30, save: old } })).status, 200);
});
