// MP5: the room's combat rules (src/combat.js) and the game's numbers (combat_table.js).
import { test } from "node:test";
import assert from "node:assert/strict";
import { weaponFor, minGap, reachM, enemyInfo, applyBlow, armyMaxHit, ENEMY_KINDS } from "../src/combat.js";
import { kitFromSave } from "../src/mp.js";
import { parseMessage } from "../src/mp.js";

test("MP5: weapons come from the saved kit, with the game's numbers", () => {
  const kit = kitFromSave({ player: { tools: ["spear", "axe"], gear: { spear: 2, sword: 1 } }, progression: { ranks: { quick_hands: 2 } } });
  assert.deepEqual([kit.sp, kit.sw, kit.qh], [2, 1, 2]);
  assert.equal(weaponFor(0, kit).d, 1);              // hands
  assert.equal(weaponFor(1, kit).d, 2);              // axe
  assert.equal(weaponFor(2, kit).d, 5);              // iron spear (tier 2)
  assert.equal(weaponFor(3, kit).d, 10);             // steel sword (tier 1)
  const bare = kitFromSave({ player: { tools: [], gear: { spear: 4, sword: -1 } } });
  assert.equal(weaponFor(2, bare), null);            // a spear tier without the spear itself
  assert.equal(weaponFor(3, bare), null);
  assert.equal(weaponFor(1, bare), null);
  assert.equal(weaponFor(9, kit), null);
  // Quick Hands 2: 10% less time between strikes; the room allows 70% of that.
  assert.ok(Math.abs(minGap(weaponFor(3, kit), kit) - 0.3 * 0.9 * 0.7) < 1e-9);
  assert.ok(Math.abs(reachM(weaponFor(2, kit)) - (34 / 16 + 1.6)) < 1e-9);
});

test("MP5: blows on an enemy apply once; a death once; the dead take no more", () => {
  assert.deepEqual(ENEMY_KINDS, ["grey", "timber", "dire", "raider", "raider_chief"]);
  const e = { hp: enemyInfo("timber").hp, dead: false };
  assert.equal(e.hp, 10);
  assert.deepEqual(applyBlow(e, 6), { hp: 4, died: false });
  assert.deepEqual(applyBlow(e, 6), { hp: 0, died: true });
  assert.deepEqual(applyBlow(e, 6), { hp: 0, died: false, refused: true });
  assert.equal(enemyInfo("raider_chief").bite, 24);
  assert.deepEqual(enemyInfo("grey").loot, { raw_meat: 2, hide: 1 });
  assert.equal(enemyInfo("bear"), null);
  assert.equal(armyMaxHit(), 7);
});

test("MP5: combat messages are validated", () => {
  const p = (m) => parseMessage(JSON.stringify({ v: 1, ...m }));
  assert.ok(p({ t: "at", r: 1, w: 2, g: [3, 4] }).msg);
  assert.equal(p({ t: "at", r: 1, w: 2, g: [3], d: 99 }).error, "unknown_field");   // (no damage from a player)
  assert.equal(p({ t: "at", r: 1, w: 2, g: [-1] }).error, "bad_field");
  assert.ok(p({ t: "es", e: [[1, 0, 5000, 5000]] }).msg);
  assert.ok(p({ t: "ev", e: [[1, 5000, 5000, 120, 1]] }).msg);
  assert.equal(p({ t: "ev", e: [[1, 5.5, 2, 1, 1]] }).error, "bad_field");
  assert.ok(p({ t: "ad", e: 1, d: 3, s: 1, r: 9, f: [5000, 5000] }).msg);
  assert.ok(p({ t: "cs", h: 80, b: 1, d: 0 }).msg);
  assert.ok(p({ t: "bt", e: 1, n: 2 }).msg);
});
