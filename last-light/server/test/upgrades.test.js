// Phase 14C: the cloud save's upgrade rules (src/upgrades.js).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { UPGRADE_KINDS, MAX_LEVEL, BUILD_TIME, checkUpgrades } from "../src/upgrades.js";

test("the server's upgrades are the game's (game/scripts/upgrades.gd)", () => {
  const gd = readFileSync(new URL("../../game/scripts/upgrades.gd", import.meta.url), "utf8");
  const levels = gd.slice(gd.indexOf("const LEVELS"), gd.indexOf("## The effects"));
  const kinds = [...levels.matchAll(/^\t"(\w+)": \[/gm)].map((m) => m[1]).sort();
  assert.deepEqual(kinds, [...UPGRADE_KINDS].sort());
  assert.equal(Number(gd.match(/const MAX_LEVEL := (\d+)/)[1]), MAX_LEVEL);
  const bt = gd.match(/const BUILD_TIME := \{2: ([\d.]+), 3: ([\d.]+)\}/);
  assert.equal(Number(bt[1]), BUILD_TIME[2]);
  assert.equal(Number(bt[2]), BUILD_TIME[3]);
});

const base = { structures: [[10, 12, "house", 250, {}], [20, 5, "wood_wall", 100, {}], [3, 3, "field", 60, {}, 0.5]] };

test("saves without upgrades are accepted, as before", () => {
  assert.equal(checkUpgrades(base), "");
  assert.equal(checkUpgrades({ ...base, upgrades: {} }), "");
});

test("honest upgrades are accepted", () => {
  assert.equal(checkUpgrades({ ...base, upgrades: { "10,12": [2, 0, 0], "20,5": [3, 0, 0], "3,3": [1, 2, 31.5] } }), "");
  assert.equal(checkUpgrades({ ...base, upgrades: { "10,12": [2, 3, 75] } }), "");
});

test("impossible upgrades are refused", () => {
  const bad = (u) => checkUpgrades({ ...base, upgrades: u });
  assert.equal(bad([]), "not_an_object");
  assert.equal(bad({ "99,99": [2, 0, 0] }), "no_such_building");
  assert.equal(bad({ "10,12": [4, 0, 0] }), "bad_level");
  assert.equal(bad({ "10,12": [0, 0, 0] }), "bad_level");
  assert.equal(bad({ "10,12": [2.5, 0, 0] }), "bad_level");
  assert.equal(bad({ "10,12": [1, 3, 10] }), "bad_work");         // skipping a level
  assert.equal(bad({ "10,12": [2, 2, 10] }), "bad_work");         // building the level it has
  assert.equal(bad({ "10,12": [1, 2, 41] }), "bad_work_left");    // more work than the level takes
  assert.equal(bad({ "10,12": [1, 2, -1] }), "bad_work_left");
  assert.equal(bad({ "10,12": [1, 0, 0] }), "bad_entry");         // nothing to say
  assert.equal(bad({ "10,12": [2, 0] }), "bad_entry");
  assert.equal(bad({ "x,y": [2, 0, 0] }), "bad_key");
});

test("a building that isn't upgradable is refused", () => {
  assert.equal(checkUpgrades({ structures: [[1, 1, "statue", 10, {}]], upgrades: { "1,1": [2, 0, 0] } }), "not_upgradable");
});
