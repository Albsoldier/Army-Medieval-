# Phase 14E: production buildings

**Branch:** `claude/production-buildings-14e`, from `main` at `8a9ec2e` ("Merge pull request #86 …").

**What was already in `main`** (checked, not assumed):
- **Phase 14B** (PR #83): walk-in buildings, with plans, collision, roof cutaway and furniture.
- **Phase 14C** (PR #85): three levels per building, with more inside at each.
- **Phase 14D** (PR #86): walls, gates, wall-walk.

14E builds on 14B's plans and models and 14C's levels.

**Comparison switch:** `?production=0` (natively `--production=0`) puts back the four buildings exactly as 14B and 14C left them: their furniture, their collision, no effects, and the Treasury's fixed decorative gold.

Nothing is merged and there's no pull request. The work stops here for review.

---

## 1. Audit: the production buildings that exist, and what they do

| Building (level 1 name) | What it does in the game | Production, storage, workers |
|---|---|---|
| **Workshop** (`workbench`) | A crafting station: you make an axe, a pickaxe, healing salve, a pitch torch, and hide armour and shields | You make things when you use it. Nothing is made on its own, and no worker uses it. |
| **Smithy** (`forge`) | A crafting station: smelt iron, make steel, a lantern, and spears, swords, armour and shields | The same: you make things at it. |
| **Smokehouse** (`smokehouse`) | A crafting station: smoke all raw meat, bake bread, cook stew | The same. Settlers' daily routine (10C) visits its door as a store. |
| **Treasury** (`vault`) | Stores gold (and the purge is started from it) | Its `items["gold"]`, saved. Taxes go into it. |
| Field (`field`) | Wheat grows and is harvested; settlers tend it | Growth is already shown. It isn't a building you walk into. |
| Storage chest (`chest`), Dock (`dock`) | Storage; boats | One-tile objects, not walk-in buildings. |

**Nothing produces on its own.** There's no worker system at the stations and no stored stock apart from the Treasury's and the chests'. So 14E adds **no production, workers or resources**:
- The "activity" shows when **you** make something, which is the game's only production.
- The **Treasury** shows exactly the gold it holds.

The four walk-in production buildings (Workshop, Smithy, Smokehouse, Treasury) are the ones changed. Fields, chests and the dock are not (section 6).

The Smithy was done first: equipment, then its fire and sparks, checked in screenshots and tests. Then the same was done for the other three.

---

## 2. What was added

### 2.1 Equipment, inside and out (all three levels)

The equipment is built into each building's existing meshes on the shared village material, so a building has no extra meshes for it. More of it appears at higher levels.

| Building | Added inside | You can't walk through | Outside |
|---|---|---|---|
| **Smithy** | **Weapon rack** on the right wall with finished blades (3, 4 and 5 at levels 1 to 3) and a shield above. **Grindstone** with crank and treadle at the front left. **A bar at red heat** on the anvil. A charcoal sack by the hearth. Horseshoes on the left wall (3, 4, 5). | The rack, the grindstone | A trade sign (an anvil) hung from the front beam |
| **Workshop** | **Chopping block** with an axe in it. **Cart wheels** leaning on the right wall (one, then two from level 2). A plank and saw on the sawhorse, shavings on the floor. Planks racked on the back wall (3, 4, 5). | The block, the wheels, and **the sawhorse**, which 14B drew but you could walk through | A trade sign (a saw) |
| **Smokehouse** | **Hams on hooks** from a beam over the fire (3, then 4). **Fish** on the racks' top rails. A lid and scoop on the salt barrel, a second sack, split firewood by the pit. | The salt barrel and the sacks (14B drew them; you walked through), the firewood | A sign by the door (a ham) |
| **Treasury** | **A counting desk** with a ledger, scales and a stool. **An iron-banded strongbox** with its lock. **The gold it holds** (2.3). | The desk and its stool, the strongbox | A sign by the door (coins) |

**Collision:**
- The new pieces are in `Plans.PRODUCTION_SOLIDS`, added to each plan's solids, so you walk round them as you do 14B's furniture.
- Every free spot is still reachable from the door: 100% in all four.
- The doors, and the open fronts of the Workshop and Smithy, are clear.

**Signs:** the signs over a door are on the cutaway layer, so they fade with the roof when you're inside, like the rest of the upper walls.

### 2.2 Production activity

- **Smithy, always:**
  - **embers** rising off the coals (12 particles, the 6D ember system, so `?effects=low` halves them);
  - **one small firelight** that flickers. It reaches 3.6 m, casts no shadow and fades out between 28 and 36 m from the camera.
- **When you make something at a station** (`work_pulse`, only after the station really made it):
  - **Smithy:** a burst of **sparks** off the anvil, the fire **flares**, and you hear a blow.
  - **Workshop:** **sawdust** off the bench and a chop.
  - **Smokehouse:** **a puff of smoke** off the pit, on top of the chimney smoke it already had.
- **Cost:** each burst is one particle node, made the first time and reused, and its material is shared by all buildings of the kind.
- **What's unchanged:** what's made, what it costs and the XP are exactly as before (the test checks this).
- **No worker** is added, because none exists. The 10C settlers still visit the Smokehouse's door as before.

### 2.3 The Treasury shows the gold it holds

- **Where the count comes from:** the Treasury's own saved `items["gold"]`, which deposit, withdraw, the purge and taxes already change. Once a second, main.gd passes that count to the Treasury, which shows the matching pile.
- **The piles:**

  | Gold inside | Shown |
  |---|---|
  | none | nothing |
  | 1 or more | a stack of coins on the plinth |
  | 50 or more | coin piles too |
  | 200 or more | a heap on the vault chest and bags of coin on the shelves |
  | 500 or more | gold bars on the strongbox too |

  Each pile is one mesh, made once.
- **What it can't do:** it can never show gold that isn't there. 14B and 14C's fixed decorative gold (coins on the plinth and shelves) is removed while 14E is on. The display may lag the count by up to a second.
- **No new data:** nothing new is saved or sent. The piles are worked out from the saved count, so everyone loading a save sees the same.

---

## 3. Tests

All run in this session. Logs are in `perf/production_buildings/logs/` (`all_tests.txt`, logs in `tests/`).

| Test | Result |
|---|---|
| **Production test** (`tools/production_test.gd`, new) | **5/5** (1/1 with `--production=0`) |
| 14B walk-in test | 103/103 (2/2 with `--enterable=0`) |
| 14D wall-walk, defences | 12/12, 10/10 (1/1 each off) |
| 14C upgrades | 43/43 (2/2 off) |
| 14A building test | 21/21, 21/21 with `--enterable=0`, 7/7 with `--buildSystem=0` |
| Earlier phases: rewards, unlocks, progression, objectives, quests | 29/29, 44/44, 61/61, 38/38, 44/44 |
| Smoke test, 12 settings: default, `--production=0`, `--wallWalk=0`, `--defences=0`, `--upgrades=0`, `--enterable=0`, `--buildSystem=0`, `--rewards=0`, `--unlockables=0`, `--quests=0`, `--objectives=0`, `--progression=0` | **396/396 in every setting** |
| Server (`npm test`) | 42/42 (no server change) |
| Browser: 14C upgrade test, 14B walk-in test, 14A build mode with `?production=0` | all passed. The one console error in each is the usual 404 for the optional `wasm-gz.js`. |

**What the production test covers:**
- **Equipment** (all four buildings, levels 1 to 3):
  - the new solid pieces and all the furniture lie within the walls, on the floor and under the ceiling;
  - every free spot is reachable from the door (100% for each);
  - each new piece blocks you.
- **Walking:** into each building through its door, past the new equipment (up to 1.9 m into the Smithy), and out again.
- **Work:**
  - one recipe at each station (salve, iron, bread): the items made and the cost taken are exactly the recipe's;
  - the building pulses once;
  - the Smithy has its firelight, sparks and embers.
  - The recipe and building tables are identical with 14E on and off (`RECIPES_HASH` printed in both logs).
- **The Treasury:**
  - empty, it shows nothing;
  - 1, 60, 250 and 600 gold deposited through the vault's own deposit show tiers 1, 2, 3 and 4;
  - withdrawn, it shows nothing again.
- **Saves:** a Treasury saved with 300 gold shows tier 3 after loading, and the save has no new keys.
- **`?production=0`:** the plans are 14B's, with no firelight, sparks, pulses or gold piles.

---

## 4. Browser performance

**Setup:**
- Chromium, WebGL 2 through ANGLE on llvmpipe: **a software renderer, not a GPU**.
- **14E** and **`main`** (`8a9ec2e`) were exported and each run three times, interleaved (`perf/production_buildings/browser/web-bench-*.json`).
- **The benchmark village** has a Workshop, a Smithy, a Smokehouse and a Treasury among its buildings.

| Scene | 14E: mean [range] ms | `main` | Draw calls (14E / main) | Video memory MB (14E / main) | Embers (14E) |
|---|---|---|---|---|---|
| empty_area | 749 [715–774] | 794 [716–876] | 304 / 307 | 50.6 / 50.6 | 0 |
| forest | 1096 [920–1266] | 1114 [1000–1254] | 335 / 342 | 50.3 / 50.3 | 0 |
| diag_forest_no_sun_shadows | 531 [472–574] | 540 [484–580] | 158 / 158 | 50.3 / 50.3 | 0 |
| diag_forest_no_props | 274 [257–290] | 272 [263–287] | 81 / 81 | 50.3 / 50.3 | 0 |
| village | 759 [632–823] | 693 [640–772] | 561 / 559 | 58.4 / 58.2 | 114 |
| village_10_soldiers | 605 [529–649] | 594 [560–643] | 577 / 575 | 64.3 / 64.1 | 114 |
| village_30_soldiers | 669 [590–710] | 635 [585–685] | 609 / 607 | 70.0 / 69.8 | 114 |
| night_village_30_soldiers | 736 [661–855] | 696 [632–758] | 686 / 687 | 70.3 / 70.1 | 120 |
| area_transitions | 874 [801–993] | 852 [775–893] | 303 / 316 | 59.8 / 59.7 | 0 |

**Reading:**
- **Draw calls:** 2 more in the village (the Smithy's embers and the Treasury's gold). Equipment adds none, being part of each building's own meshes.
- **Video memory:** about 0.2 MB more.
- **Embers:** 114 against 102 on `main`, the Smithy's 12.
- **Frame times overlap `main`'s in every scene.** But in the four village scenes 14E's average is higher, by 11–66 ms (2–10%). The most likely cost is the Smithy's firelight: on this renderer every lit pixel near it is shaded once more. I can't confirm or rule out a real cost on this software renderer; a GPU check is needed, comparing `?production=0` with the default.
- **Away from villages** 14E is the same or faster: those scenes have no production buildings.
- **Download:** `index.pck` is 11,555,584 bytes against 11,545,152 on `main` (**+10.4 KB**). There are no new textures or models.

---

## 5. Screenshots

In `perf/production_buildings/shots/`, 1280×720, software renderer:
- **`<building>_L1/L2/L3_outside_after.jpg`, `_inside_after.jpg`:** the Workshop (`workbench`), Smithy (`forge`), Smokehouse and Treasury (`vault`) at each level, from the door and inside.
- **`<building>_..._before.jpg`:** the same with `?production=0`.
- **`forge_work_after.jpg`:** sparks off the anvil and the fire flaring, just after making something.
- **`workbench_work_after.jpg`, `smokehouse_work_after.jpg`:** the sawdust and the puff of smoke. They're small and short, so they're hard to see in a still.
- **`forge_night_after.jpg`:** the Smithy's fire at night.
- **`vault_gold_0..4_after.jpg`:** the Treasury holding nothing, 1, 60, 250 and 600 gold.
- **Browser:** `perf/production_buildings/browser/`.

Trees round each building were cleared for the pictures, because they hid the camera's view.

---

## 6. Files changed

**New:**
- **`game/tools/production_test.gd`:** the test.
- **`game/tools/production_shots.gd`:** the screenshots.

**Changed:**
- **`game/scripts/enterable_plans.gd`:** `PRODUCTION_SOLIDS`, `solids(kind)` (the plan's and 14E's), `use_production`.
- **`game/scripts/enterable_models.gd`:**
  - `_production` (equipment and signs, by level), `_wheel`, `_sign`;
  - `hoard(tier)` and `_hoard_build`;
  - the Treasury's fixed gold kept for `?production=0` only;
  - the mesh cache keyed by the switch.
- **`game/scripts/structure.gd`:** the Smithy's embers and firelight (`_production_fx`), `work_pulse` and its particle bursts, `set_hoard`, `use_production`.
- **`game/scripts/effects.gd`:** a "forge" ember setting.
- **`game/scripts/main.gd`:** the switch; the station you use (`_station_b`), `_station_worked` after a successful make; `_sync_hoards` once a second.
- **`game/tools/enterable_test.gd`:** checks furniture against `Plans.solids` (14B's plus 14E's).

**Not changed:**
- production, recipes, costs, quantities and XP (the recipe and building tables are identical on and off);
- building health and placement;
- workers, settlers, soldiers and AI;
- player movement and controls;
- combat;
- world generation;
- the save format;
- server, networking and Turso;
- 14B navigation (all four buildings fully reachable) and its roof cutaway.

---

## 7. Known limitations

- **Fields, chests and the dock are unchanged.**
  - Fields already show their growth and aren't buildings you walk into.
  - Chests and the dock are one-tile objects.
  - No "granary" or "warehouse" exists, so none was made.
- **Only the Treasury shows real stock**, because only it (and the chests) hold any. The Smokehouse's hams and fish, the Smithy's finished blades and the Workshop's wheels and planks are fixed furnishing. They don't claim to be stored items and don't change with your inventory.
- **No workers at the stations:** the game has none, and adding them would be new AI. Activity shows only when you make something.
- **Effects:**
  - **The firelight:** the Smithy's firelight is the one per-building light added, and the village frame times above suggest it may cost on a software renderer.
  - **No heat shimmer:** that would need a screen-space shader.
- **Exterior props:** the outside gained only the signs. The buildings fill their tiles, and props outside the walls would stand on neighbouring tiles.
- **The Treasury's gold may lag by up to a second** after a deposit or theft.
- **Not run:** live multiplayer (there's none), a real GPU or phone, and the native benchmarks.
