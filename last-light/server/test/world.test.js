// MP4: the shared world's rules (src/world.js), which mirror the game's
// world.gd harvest() and regrow() and poi.gd LOOT.
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  baseProps, propAt, strike, regrown, cleanChange, place, LOOT, CHANGE_TYPES, inWorld, cellIndex, distToCell,
} from "../src/world.js";
import { PROP_COUNT, PROP_HASH, PROP_KINDS, PLACES, WORLD_SIZE } from "../src/world_table.js";
import { parseMessage } from "../src/mp.js";

test("MP4: the exported island decodes to the game's own count and checksum", () => {
  const b = baseProps();
  let n = 0;
  let h = 0;
  for (let i = 0; i < b.length; i++) {
    if (!b[i]) continue;
    n++;
    h = (h * 31 + i * 7 + b[i]) % 2147483647;
  }
  assert.equal(n, PROP_COUNT);
  assert.equal(h, PROP_HASH);
  assert.equal(b.length, WORLD_SIZE * WORLD_SIZE);
  assert.ok(PLACES.length > 10);
});

test("MP4: a strike gives what the game's harvest() gives", () => {
  const tree = { type: "tree", hp: 3, rd: 0 };
  let s = strike(tree, 10, "summer");
  assert.deepEqual([s.item, s.amount], ["wood", 1]);
  assert.deepEqual(s.entry, [CHANGE_TYPES.indexOf("tree"), 2, 0]);
  s = strike({ type: "tree", hp: 1, rd: 0 }, 10, "summer");
  assert.deepEqual(s.entry, [CHANGE_TYPES.indexOf("stump"), 0, 15]);   // grows back in 5 days
  assert.deepEqual(strike({ type: "rock", hp: 1, rd: 0 }, 2, "spring").entry, [CHANGE_TYPES.indexOf("rubble"), 0, 8]);
  assert.equal(strike({ type: "iron_rock", hp: 3, rd: 0 }, 0, "spring").item, "ore");
  assert.equal(strike({ type: "gold_rock", hp: 3, rd: 0 }, 0, "spring").item, "gold");
  assert.deepEqual([strike({ type: "bush", hp: 3, rd: 0 }, 0, "summer").amount, strike({ type: "bush", hp: 3, rd: 0 }, 0, "autumn").amount], [3, 5]);
  assert.equal(strike({ type: "bush", hp: 3, rd: 0 }, 0, "winter").why, "winter");
  for (const k of ["stump", "rubble", "bush_empty", "cleared"]) assert.equal(strike({ type: k, hp: 0, rd: 0 }, 0, "spring").why, "nothing_there");
  assert.equal(strike(null, 0, "spring").why, "nothing_there");
});

test("MP4: changes override what grew, and grow back on their day", () => {
  const b = baseProps();
  const first = b.findIndex((k) => k === PROP_KINDS.indexOf("tree"));
  const x = first % WORLD_SIZE;
  const z = Math.floor(first / WORLD_SIZE);
  const ch = new Map();
  assert.equal(propAt(ch, x, z).type, "tree");
  ch.set(cellIndex(x, z), [CHANGE_TYPES.indexOf("stump"), 0, 7]);
  assert.equal(propAt(ch, x, z).type, "stump");
  assert.deepEqual(regrown(ch, 6), []);
  assert.deepEqual(regrown(ch, 7), [first]);
  const empty = b.findIndex((k) => k === 0);
  assert.equal(propAt(new Map(), empty % WORLD_SIZE, Math.floor(empty / WORLD_SIZE)), null);
});

test("MP4: the host's changes and the places are checked", () => {
  assert.deepEqual(cleanChange([1, 2, 1, 0, 5]), [1, 2, 1, 0, 5]);
  for (const bad of [[1, 2, 99, 0, 0], [-1, 2, 1, 0, 0], [1, 2, 1, 9, 0], [1, 2, 1, 0, -3], [1, 2, 1, 0], "x", [1.5, 2, 1, 0, 0], [WORLD_SIZE, 0, 1, 0, 0]]) {
    assert.equal(cleanChange(bad), null);
  }
  assert.equal(inWorld(0, WORLD_SIZE), false);
  const [id, kind, px, pz] = PLACES[0];
  assert.deepEqual(place(id), { id, kind, x: px, z: pz });
  assert.equal(place("nowhere-9"), null);
  assert.equal(place(5), null);
  assert.deepEqual(LOOT.shrine, {});
  assert.ok(Math.abs(distToCell(10.5, 10.5, 10, 10)) < 1e-9);
});

test("MP4: the shared-world messages are validated", () => {
  const ok = (m) => parseMessage(JSON.stringify({ v: 1, ...m }));
  assert.ok(ok({ t: "ga", c: [10, 20], r: 1 }).msg);
  assert.equal(ok({ t: "ga", c: [10, 20], r: 1, a: 99 }).error, "unknown_field");   // (no amount from the player)
  assert.equal(ok({ t: "ga", c: "10,20", r: 1 }).error, "bad_field");
  assert.ok(ok({ t: "lt", p: "cave-1", r: 2 }).msg);
  assert.ok(ok({ t: "dc", p: "cave-1" }).msg);
  assert.ok(ok({ t: "pk", c: [[1, 2], [3, 4]] }).msg);
  assert.equal(ok({ t: "pk", c: [[1, 2, 3]] }).error, "bad_field");
  assert.equal(ok({ t: "pk", c: Array.from({ length: 201 }, () => [1, 1]) }).error, "bad_field");   // (at most 200 a message)
  assert.ok(ok({ t: "dy", d: 3, se: 1 }).msg);
  assert.ok(ok({ t: "pw", s: 1, i: 0, of: 1, d: "x".repeat(9000) }).msg);   // (larger, like the host's buildings)
});
