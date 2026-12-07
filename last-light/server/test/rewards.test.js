// Phase 12E: the cloud save's reward rules (src/rewards.js).
import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createClient } from "@libsql/client";
import { handle } from "../src/app.js";
import { LEVEL_REWARDS, CHARTS, POI_COUNTS, LOOT, ACHIEVEMENTS, ITEMS, checkRewards } from "../src/rewards.js";

const schema = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");
const NOW = Date.UTC(2026, 11, 13, 12, 0, 0);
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

// GDScript dictionary text ({"a": 1, "b": 2}) to JSON.
const gdDict = (s) => JSON.parse(s.replace(/(\d+):/g, '"$1":'));

test("the server's tables are the game's (rewards.gd, poi.gd, world.gd, main.gd)", () => {
  const gd = readFileSync(new URL("../../game/scripts/rewards.gd", import.meta.url), "utf8");
  const levels = {};
  for (const m of gd.matchAll(/^\t(\d+): (\{[^}]*\}),$/gm)) levels[m[1]] = gdDict(m[2]);
  assert.deepEqual(levels, Object.fromEntries(Object.entries(LEVEL_REWARDS).map(([k, v]) => [String(k), v])));
  const charts = {};
  for (const m of gd.matchAll(/^\t"(\w+)": \[(\d+), (\{[^}]*\})\],$/gm)) charts[m[1]] = [Number(m[2]), gdDict(m[3])];
  assert.deepEqual(charts, CHARTS);
  const achs = {};
  for (const m of gd.matchAll(/\{"id": "(\w+)", "title".*\n.*"xp": (\d+), "items": (\{[^}]*\})\},/g)) achs[m[1]] = [Number(m[2]), gdDict(m[3])];
  assert.deepEqual(achs, ACHIEVEMENTS);
  const world = readFileSync(new URL("../../game/scripts/world.gd", import.meta.url), "utf8");
  assert.deepEqual(gdDict(world.match(/const POI_COUNTS := (\{[^}]*\})/)[1]), POI_COUNTS);
  const poi = readFileSync(new URL("../../game/scripts/poi.gd", import.meta.url), "utf8");
  const loot = {};
  for (const m of poi.match(/const LOOT := \{([\s\S]*?)\n\}/)[1].matchAll(/"(\w+)": (\{[^}]*\})/g)) loot[m[1]] = gdDict(m[2]);
  assert.deepEqual(loot, LOOT);
  const main = readFileSync(new URL("../../game/scripts/main.gd", import.meta.url), "utf8");
  const names = main.match(/const ITEM_NAMES := \{([\s\S]*?)\n\}/)[1];
  assert.deepEqual([...names.matchAll(/"(\w+)": "/g)].map((m) => m[1]).sort(), [...ITEMS].sort());
});

// A save that has earned a little of everything.
const BASE = {
  progression: { level: 4, firsts: ["level:3", "chart:lighthouse", "ach:treasure_seeker"], ranks: { forager: 2 } },
  objectives: { done: ["first_light"], claimed: ["first_light"], ms: { woodsman: 1 }, stats: { wood: 120, built: 3 } },
  quests: { done: ["firewood"], claimed: ["firewood"] },
  places: { found: ["lighthouse-0", "lighthouse-1", "ruins-2"], looted: ["ruins-2", "lighthouse-0", "shipwreck-1", "cave-0", "camp-3", "hoard-0"] },
};
const LEDGER = {
  claimed: ["quest:firewood", "obj:first_light", "ms:woodsman:1", "loot:ruins-2", "level:2", "level:3", "chart:lighthouse", "ach:treasure_seeker", "ach:master"],
  log: [
    { k: "quest:firewood", c: "quest", xp: 40, items: { bread: 2 } },
    { k: "loot:ruins-2", c: "exploration", xp: 0, items: { stone: 8, iron: 1, berries: 6 } },
    { k: "level:2", c: "level", xp: 0, pts: 1, items: {} },
    { k: "level:3", c: "level", xp: 0, pts: 1, items: { salve: 2, bread: 3 } },
    { k: "chart:lighthouse", c: "exploration", xp: 60, items: { steel: 2, gold: 2 } },
    { k: "ach:treasure_seeker", c: "achievement", xp: 80, items: { gold: 4 } },
  ],
  stats: { blocks: 12 },
};
const withLedger = (patch = {}) => ({ ...BASE, rewards: { ...LEDGER, ...patch } });

test("rewards a game can hold are accepted", () => {
  assert.equal(checkRewards({}), "");
  assert.equal(checkRewards({ rewards: null }), "");
  assert.equal(checkRewards(withLedger()), "");
  // A reward without experience (progression off) is fine; so is an empty ledger.
  assert.equal(checkRewards(withLedger({ log: [{ k: "chart:lighthouse", c: "exploration", xp: 0, items: { steel: 2, gold: 2 } }] })), "");
  assert.equal(checkRewards({ ...BASE, progression: { level: 1 }, rewards: { claimed: [], log: [] } }), "");
});

test("rewards no game could hold are refused", () => {
  const claim = (k) => withLedger({ claimed: [...LEDGER.claimed, k] });
  // Not earned in the rest of the save.
  assert.equal(checkRewards(claim("quest:wreckers_tide")), "not_earned");
  assert.equal(checkRewards(claim("obj:the_long_night")), "not_earned");
  assert.equal(checkRewards(claim("ms:woodsman:2")), "not_earned");
  assert.equal(checkRewards(claim("loot:cave-3")), "not_earned");
  assert.equal(checkRewards(claim("level:5")), "not_earned");
  assert.equal(checkRewards(claim("chart:ruins")), "not_earned");
  assert.equal(checkRewards(claim("ach:collector")), "not_earned");
  assert.equal(checkRewards(claim("ach:shieldbearer")), "not_earned");
  // Made up.
  assert.equal(checkRewards(claim("gold:everything")), "unknown_reward");
  assert.equal(checkRewards(claim("ach:dragon_slayer")), "unknown_reward");
  // Claimed twice.
  assert.equal(checkRewards(claim("quest:firewood")), "duplicate_claim");
  // History: amounts that aren't the reward's, negative or fractional, unknown items, unclaimed.
  const log = (e) => withLedger({ log: [...LEDGER.log, e] });
  assert.equal(checkRewards(withLedger({ log: [{ ...LEDGER.log[3], items: { salve: 20, bread: 3 } }] })), "wrong_amount");
  assert.equal(checkRewards(withLedger({ log: [{ ...LEDGER.log[4], xp: 6000 }] })), "wrong_amount");
  assert.equal(checkRewards(withLedger({ log: [{ ...LEDGER.log[1], items: { gold: 99 } }] })), "wrong_amount");
  assert.equal(checkRewards(withLedger({ log: [{ ...LEDGER.log[0], items: { bread: -2 } }] })), "bad_amount");
  assert.equal(checkRewards(withLedger({ log: [{ ...LEDGER.log[0], items: { bread: 1.5 } }] })), "bad_amount");
  assert.equal(checkRewards(withLedger({ log: [{ ...LEDGER.log[0], items: { dragon_egg: 1 } }] })), "bad_amount");
  assert.equal(checkRewards(withLedger({ log: [{ ...LEDGER.log[0], xp: -40 }] })), "bad_amount");
  assert.equal(checkRewards(log({ k: "obj:wolf_hunter", c: "objective", xp: 0, items: {} })), "log_without_claim");
  assert.equal(checkRewards(log(LEDGER.log[0])), "duplicate_claim");
  assert.equal(checkRewards(withLedger({ log: [{ ...LEDGER.log[0], c: "achievement" }] })), "bad_category");
  assert.equal(checkRewards(withLedger({ stats: { blocks: -1 } })), "bad_stats");
  // The ledger stripped while 12A shows 12E's rewards paid: refused.
  assert.equal(checkRewards({ ...BASE }), "reward_without_claim");
  assert.equal(checkRewards(withLedger({ claimed: LEDGER.claimed.filter((k) => k !== "level:3"), log: [] })), "reward_without_claim");
  assert.equal(checkRewards({ ...BASE, rewards: [1] }), "not_an_object");
});

test("a cloud save with impossible rewards is refused; others are kept", async () => {
  const p = (await call("POST", "/api/players", { body: { name: "Ada" } })).data;
  const save = { version: 1, day: 4, player: {}, ...withLedger() };
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 10, save } })).status, 200);
  const cheat = { ...save, rewards: { ...LEDGER, claimed: [...LEDGER.claimed, "level:20"] } };
  const refused = await call("PUT", "/api/save", { token: p.token, body: { saved_at: 20, save: cheat } });
  assert.equal(refused.status, 400);
  assert.equal(refused.data.error, "bad_rewards");
  assert.deepEqual((await call("GET", "/api/save", { token: p.token })).data.save, save);
  const old = { version: 1, day: 5, player: {} };   // a save from before 12E
  assert.equal((await call("PUT", "/api/save", { token: p.token, body: { saved_at: 30, save: old } })).status, 200);
});
