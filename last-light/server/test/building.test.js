// MP6: the shared settlement's rules (src/building.js) and message checks (src/mp.js).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  BUILDINGS, BUILD_RULES, footprint, fullHp, refund, repairOf, workLeft, canAfford, charge, credit, spentOnUpgrades,
} from "../src/building.js";
import { cleanPackSeed, packFromSave, signTicket, verifyTicket, parseMessage, validateBuildAction, MAX_TICKET } from "../src/mp.js";

test("the room's building table is the game's (structure.gd costs and health)", () => {
  const gd = readFileSync(new URL("../../game/scripts/structure.gd", import.meta.url), "utf8");
  for (const kind of ["house", "barracks", "wood_wall", "stone_wall", "torch_post", "chest"]) {
    const line = gd.split("\n").find((l) => l.includes(`"${kind}": {`));
    assert.ok(line, kind);
    const hp = Number(line.match(/"hp": ([\d.]+)/)?.[1]);
    assert.equal(BUILDINGS[kind].hp, hp, `${kind} hp`);
  }
  assert.equal(Object.keys(BUILDINGS).length, 18);
  assert.equal(BUILD_RULES.max_level, 3);
  assert.equal(BUILD_RULES.undo_s, 60);
});

test("footprints: rooms cover their plan, turned with their facing; small buildings one tile", () => {
  assert.deepEqual(footprint("wood_wall", 10, 12, 2), [[10, 12]]);
  const h0 = footprint("house", 100, 100, 0);
  const h1 = footprint("house", 100, 100, 1);
  assert.equal(h0.length, 30);
  assert.equal(h1.length, 30);
  assert.ok(h0.some(([x, z]) => x === 100 && z === 100), "the anchor is in it");
  assert.notDeepEqual(h0.map(String).sort(), h1.map(String).sort(), "turned");
  assert.deepEqual(footprint("nonsense", 1, 1, 0), []);
});

test("refunds: all of it in the first minute, half after; upgrades too", () => {
  const now = 1_000_000;
  const b = { k: "house", lv: 1, to: 0, built: now - 30_000 };
  assert.deepEqual(refund(b, now), { stone: 6, wood: 24 });
  assert.deepEqual(refund({ ...b, built: now - 120_000 }, now), { stone: 3, wood: 12 });
  assert.deepEqual(refund({ ...b, built: 0 }, now), { stone: 3, wood: 12 }, "from a save: half");
  assert.deepEqual(spentOnUpgrades("house", 3), { stone: 34, wood: 32, iron: 2 });
  assert.deepEqual(refund({ k: "house", lv: 2, to: 3, built: 0 }, now), { stone: 20, wood: 28, iron: 1 });
});

test("repairs: 40% of full health (more with Mender), never above full", () => {
  const b = { k: "house", lv: 1, hp: 50 };
  assert.deepEqual(repairOf(b, 0), { pay: { wood: 1 }, hp: 150 });
  assert.deepEqual(repairOf(b, 2), { pay: { wood: 1 }, hp: 200 });
  assert.equal(repairOf({ k: "stone_wall", lv: 1, hp: 240 }, 0).hp, 250);
  assert.deepEqual(repairOf({ k: "stone_wall", lv: 1, hp: 1 }, 0).pay, { stone: 1 });
  assert.equal(fullHp("house", 3), 375);
});

test("upgrade work runs down by itself", () => {
  assert.equal(workLeft({ to: 2, left: 40, at: 0 }, 10_000), 30);
  assert.equal(workLeft({ to: 2, left: 40, at: 0 }, 99_000), 0);
  assert.equal(workLeft({ to: 0, left: 40, at: 0 }, 0), 0);
});

test("the ledger: affordable, charged, credited; bad items ignored", () => {
  const lg = { wood: 30, stone: 6 };
  assert.ok(canAfford(lg, BUILDINGS.house.cost));
  charge(lg, BUILDINGS.house.cost);
  assert.deepEqual(lg, { wood: 6, stone: 0 });
  assert.ok(!canAfford(lg, BUILDINGS.house.cost));
  credit(lg, { wood: 4, "bad key": 9, stone: -3, iron: 1.5 });
  assert.deepEqual(lg, { wood: 10, stone: 0 });
  assert.ok(!canAfford(null, {}));
});

test("a ticket carries the saved pack, cleaned, and stays within its size", async () => {
  const inv = {};
  for (let i = 0; i < 60; i++) inv[`item_${String.fromCharCode(97 + (i % 26))}${String.fromCharCode(97 + Math.floor(i / 26))}`] = 1000 + i;
  const pack = packFromSave({ player: { inventory: { ...inv, wood: 5, "Bad!": 3, neg: -2 } }, progression: { ranks: { mender: 2 } } }, 1700000000.5);
  assert.equal(Object.keys(pack.i).length, 32, "the biggest stacks, at most 32");
  assert.equal(pack.m, 2);
  assert.equal(pack.s, 1700000000500);
  assert.equal(pack.i["Bad!"], undefined);
  const t = await signTicket("dev-secret-0123456789abcdef", { pid: "p1", name: "A", room: "ABCDEF", kit: { a: 1 }, pack });
  assert.ok(t.length <= MAX_TICKET, `ticket ${t.length} chars`);
  const back = await verifyTicket("dev-secret-0123456789abcdef", t, { room: "ABCDEF" });
  assert.deepEqual(back.b, pack);
  assert.equal(cleanPackSeed({ i: { wood: 1e9 }, m: 7, s: -1 }).m, 0);
  assert.deepEqual(cleanPackSeed({ i: { wood: 1e9 } }).i, {});
  // and an auth message with it still parses
  assert.ok(parseMessage(JSON.stringify({ v: 1, t: "auth", ticket: t })).msg);
});

test("building messages are checked", () => {
  const ok = (m) => parseMessage(JSON.stringify({ v: 1, ...m })).msg;
  assert.ok(ok({ t: "bb", o: "b", r: 1, k: "house", c: [10, 10], f: 1 }));
  assert.ok(ok({ t: "bb", o: "u", r: 2, id: 5 }));
  assert.ok(ok({ t: "bv", id: 3, ok: 1, it: { wood: 4 } }));
  assert.equal(parseMessage(JSON.stringify({ v: 1, t: "bv", id: 3, ok: 1, it: { wood: -4 } })).error, "bad_field");
  assert.equal(parseMessage(JSON.stringify({ v: 1, t: "bb", o: "b", r: 1, k: "house", c: [10, 10], hp: 9999 })).error, "unknown_field");
  assert.equal(validateBuildAction({ o: "b", r: 1, k: "house", c: [10, 10], f: 1 }), "");
  assert.equal(validateBuildAction({ o: "b", r: 1, k: "House!", c: [10, 10] }), "bad_request");
  assert.equal(validateBuildAction({ o: "b", r: 1, k: "house", c: [10, 2000] }), "bad_request");
  assert.equal(validateBuildAction({ o: "x", r: 1, id: 2 }), "bad_request");
  assert.equal(validateBuildAction({ o: "d", r: 1 }), "bad_request");
  assert.equal(validateBuildAction({ o: "u", r: 1, id: 0 }), "bad_request");
});
