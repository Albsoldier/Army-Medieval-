# Phase 14C: settlement upgrades

**Branch:** `claude/settlement-upgrades-14c`, from `main` at `aff91f4` ("Merge pull request #84 …").
**Integration checked, not assumed:** `main` contains Phase 14A (PR #82), Phase 14B (PR #83, enterable buildings) and the base road and ship's helm (PR #84). 14C builds on 14B's rooms, plans, models, cutaway and walk-in test. Before 14C there was no upgrade system: `building_catalog.gd` only reserved a slot for one (`"upgrades_to"`), and the building card said buildings "have no upgrades".
**Comparison switch:** `?upgrades=0` (natively `--upgrades=0`) means no upgrades are offered and every building looks and works as at level 1. Levels in a save are kept and written back unchanged.

Nothing is merged and there's no pull request. The work stops here for review.

---

## 1. What was built

**Every building type has three levels** (`scripts/upgrades.gd`, data and rules only).
- **Level 1** is the building as built. It's also how every save from before 14C holds it.
- **Upgrading** takes the building to level 2 and then level 3. Each step costs the island's own materials (wood, stone, iron, hide, gold) and takes some work.

**How you upgrade:**
- **Starting it:** stand at a building and press **P**, or use the building card's new **Upgrade** button. The button is greyed out when you can't upgrade, and its tooltip gives the cost, what the level does, or why you can't.
- **Paying:** the cost is paid when the work begins. **Scaffolding goes up** round the building: poles, two lifts of planks, braces and a ladder, plus timber and stone stacked by its back corners.
- **The work:** it takes **40 s for level 2 and 75 s for level 3**. Pressing **E** at the building helps it along (4 s a stroke, like repairing), and the card shows the progress bar and the seconds left.
- **During the work:** the building keeps working as before, and you can still walk into a room.
- **When it's done:** the building stands at its new level, with its new name, looks and effect.

**On the card:** its name at the level (for example *Timber cottage*, *Stone house*), and "LEVEL 2/3" beside the category. A line shows the level and what the next one does.

**Health:** 1.25× at level 2 and 1.5× at level 3. The building keeps the same share of its health when it goes up a level.

**Taking it down** gives back its cost as before, **plus the same share of what its upgrades cost**.

### 1.1 Building types and stages

| Building | Level 2 | Level 3 | What upgrading does (through the building's existing numbers) |
|---|---|---|---|
| Cottage | Timber cottage | Stone house | **Beds 2 → 3 → 4** (the village's settlers per cottage) |
| Barracks | Garrison hall | Fortified barracks | **Houses 10 → 12 → 15 soldiers** (the army cap of 100 stays) |
| Workbench | Carpenter's shop | Joiner's workshop | Sturdier; its shop fitted out |
| Forge | Smithy | Master forge | Sturdier; a hood over the hearth, more tools |
| Smokehouse | Smoking shed | Larder house | Sturdier; more racks hung |
| Treasure vault | Strongroom | Treasury | Sturdier: 400 → 500 → 600 health |
| Tent | Field tent | Pavilion | Sturdier; a chest, then a rug and a lantern |
| Archer tower | Watchtower | Bastion tower | **Range +10% / +20%; damage 2 → 2 → 3** |
| Wooden wall | Braced palisade | Banded palisade | 100 → 125 → 150 health |
| Stone wall | Coursed wall | Crenellated wall | 250 → 312 → 375 health |
| Gate | Braced gate | Iron-bound gate | 120 → 150 → 180 health |
| Boiling-oil gate | Murder gate | Gatehouse | **Scalds for 4 → 5 → 6** |
| Torch post | Lantern post | Iron brazier | **Light (wolves keep away) +10% / +20%** |
| Beacon | Signal beacon | Great beacon | **Light +10% / +20%** |
| Storage chest | Banded chest | Strongbox | Sturdier |
| Farm field | Fenced field | Tended field | **Wheat 10 → 12 → 14 a harvest** |
| Dock | Jetty | Wharf | Sturdier; mooring posts, then a crane and stores |
| Spike trap | Iron spikes | Caltrop bed | **Wounds for 5 → 6 → 7** |

**Balance:**
- **Every effect goes through a number the game already had,** for beds, barracks room, wheat per harvest, tower range and damage, trap and oil damage, light radius, and health. There's no new resource or mechanic.
- **No production rates were invented** for the workbench, forge and smokehouse, because none exist: they craft at once. So their upgrades are visual and health only.
- **Costs and costs of play:** costs rise with the level (the full table is in `upgrades.gd`, and a level costs about as much as the building again). More beds also mean more settlers eating from your chests.

### 1.2 Exteriors (`enterable_models.gd`)

**The eight buildings you walk into:**
- **Level 2:**
  - a knee-high stone plinth round the walls;
  - window boxes with flowers under the windows;
  - a second lantern at the door;
  - weathered roof tiles;
  - **tent:** guy ropes and pegs;
  - **tower:** torches either side of the door.
- **Level 3:**
  - the lower walls faced in dressed stone (brick quoins on the stone buildings);
  - stone quoins up the corners;
  - red banners either side of the door (on the sides of the open-fronted sheds);
  - an iron finial on the ridge;
  - dark old roof tiles;
  - **tent:** a red ridge strip and a pennant;
  - **tower:** a banner on the parapet.
- **Roofs** go from bright clay (level 1) to weathered (2) to dark old tiles (3), so a settlement shows its levels from above as well as up close.

**The ten one-tile buildings** get one extra mesh per level ("trim"), for example:
- **palisade:** a rail and brace, then iron bands;
- **stone wall:** coursing, then merlons;
- **gates:** braces, then iron straps and banners;
- **torch post:** a lantern cage, then a stone footing;
- **beacon:** an iron ring, then banners;
- **chest:** iron bands, then a gold lock plate;
- **field:** a fence, then a scarecrow;
- **dock:** mooring posts, then a crane, crates and barrels;
- **spike trap:** an iron frame, then a ring of spikes.

The building's own model is unchanged.

### 1.3 Interiors (compatible with 14B)

**At levels 2 and 3 a room's plan is unchanged:** the same walls, door, floor, ceiling and furniture collision. What it gains sits in one of three places:
- **on the walls:** shelves with pots, candle sconces, tapestries, banners, wall shields, saws, tongs, swords on a rack;
- **above head height (1.9 m or more):** hanging herbs, a candle chandelier in the barracks, the forge's hood, sausages hung over the smokehouse racks;
- **within furniture already there:** a plate, jug and candles on the cottage table and mantel, a crate on the barracks crates, gold on the treasury shelves, coins on the plinth, more meat on the racks, a barrel behind a smokehouse rack, a chest on the tent's low side.

**The test checks this directly** (`interiors_at_every_level_keep_the_floor_clear`):
- For every room at every level, it counts the furniture points below 1.9 m that stand where the survivor can walk.
- No level adds any over level 1.

**Doorways, ceiling height and the cutaway are unchanged,** and the test walks into every room at level 3.

**One 14B fix:** the archer tower's crate (from 14B) stood on free floor. Its plan now counts it as furniture, so you bump into it.

### 1.4 Construction stages and workers

**Stages:**
- **During the work:** scaffolding up, with the progress bar on the card.
- **When it's done:** the scaffolding comes down and the new level shows.
- **The scaffolding** stands half a metre outside the walls and **leaves the door clear**: no pole or plank stands in front of a doorway. It's only visual, so it never blocks walking.

**Workers:**
- **The game has worker systems,** but none that builds: soldiers' jobs (wood, stone, farm) and settlers' daily routine. Adding a building job to either would be a new AI behaviour.
- **So the work goes on by itself, and you can help it with E.** That's the same help as repairing, which already existed.
- **No worker or AI system was added or duplicated.**

**New buildings still go up at once,** with 14A's rise animation, as before. Making first construction take time would change how building works today.

### 1.5 Settlement progression

**Visible by level:** a village's levels show in its roofs, walls, banners, lanterns and fences.

**Screenshots:** `settlement_L1/L2/L3` show the same village at each level. The materials are those of the existing village (timber, plaster, stone, brick, the village texture set), so upgraded and new buildings look like they belong together.

---

## 2. Save migration and the server

**The save format:**
- The building rows are unchanged.
- A new optional entry, `"upgrades"`, maps a building's own tile `"x,y"` to `[level, level being built (0 if none), seconds of work left]`. It holds only buildings above level 1 or with work under way.
- It's saved and loaded the same way as 14A's `"facings"`.

**Old saves:**
- **A save from before 14C has no `"upgrades"` entry,** so every building loads at level 1 with nothing under way, exactly as it was.
- **Building rows are written back unchanged.**

**Bad data:**
- **Loading checks each entry:** a level outside 1–3, a skipped level, a level already reached, work longer than the level takes, or a tile with no upgradable building is ignored.
- **With `?upgrades=0`** the entry is kept and written back as it was.

**Server (`server/src/upgrades.js`, wired into `PUT /save` like 12A–12E's checks):** a cloud save is refused (`bad_upgrades`) if `"upgrades"` contains any of these:
- an entry for a tile with no building in the same save's `"structures"`;
- a kind that can't be upgraded;
- a level outside 1–3, or a non-integer level;
- work on any level but the next one;
- more work left than that level takes;
- an empty entry.

`test/upgrades.test.js` also checks that the server's kinds, top level and work times are the game's.

**What stops repeat or unauthorised upgrades:**
- the game refuses a second upgrade while work is under way, and refuses any above level 3;
- you pay before the work starts;
- the server refuses impossible levels or work.

**What the server can't check:** as with 12A–12E, it can't see play. A save edited consistently (levels that are possible, with resources removed to match) can't be told from an honest one.

**Multiplayer:**
- **The game has no live shared world.** The "island server" is cloud saves and shared traces.
- **Consistency:** everyone loading a save sees the same levels and work, because they come only from the save. The server is the authority on what a cloud save may hold.
- **Not tested:** live multiplayer, since the game has none to test.

---

## 3. Tests

All tests were run in this session.

| Test | Result |
|---|---|
| **Upgrade test** (`tools/upgrades_test.gd`, new) | **43/43** |
| … with `--upgrades=0` | 2/2 |
| 14B walk-in test | 103/103 (2/2 with `--enterable=0`) |
| 14A building test | 21/21; 21/21 with `--enterable=0`; 7/7 with `--buildSystem=0` |
| Earlier phases: rewards, unlocks, progression, objectives, quests | 29/29, 44/44, 61/61, 38/38, 44/44 |
| Smoke test, 9 runs: default, `--upgrades=0`, `--enterable=0`, `--buildSystem=0`, `--rewards=0`, `--unlockables=0`, `--quests=0`, `--objectives=0`, `--progression=0` | 396/396 in 8; **395/396 in `--progression=0`** (see below), then 396/396 three times after the fix |
| Server (`npm test`) | **42/42** (37 before, plus 5 new upgrade tests) |
| Browser upgrade test (`perf/run_upgrade_test.cjs`, new; Chromium, WebGL 2) | **passed:** P started the work ("UPGRADE_START house 2"); E (held, a stroke every 2 s) saw it done ("UPGRADE_DONE house 2"); walked in ("ROOM_IN house"). The only console error was the usual 404 for the optional `wasm-gz.js` |
| Browser walk-in test (14B) and 14A build-mode test with `?upgrades=0` | passed |

**Which code these ran on:** the browser upgrade test ran on the final code. In its first run the test placed the player 1.6 m from the cottage, out of P's reach, so it failed; the test hook now places them 0.6 m away, and it passed. The other tests ran before the last two changes (the smoke test's spear check and that hook); the smoke test was rerun after its change, as above.

**What the upgrade test covers:**
- **Data:** all 18 types have levels 2 and 3, priced in the island's own items.
- **Interiors:** checked at every level (1.3).
- **Each of the 18 types:**
  - built, then upgraded twice;
  - each time: paid exactly, scaffolding up, a second upgrade refused while the work goes on, E helps, the card shows "Help build" and the progress;
  - the work finishes at the right level, name and health share, and its looks are the level's meshes (rooms) or the level's trim (small buildings);
  - at level 3, further upgrades are refused;
  - **a room at level 3 is still walked into through its door, its roof cut away;**
  - taken down, every item of its cost and its upgrades' cost comes back.
- **Effects by level:**
  - beds 2/3/4;
  - barracks room 10/12/15;
  - wheat 10/12/14;
  - tower range 160/176/192 and damage 2/2/3;
  - torch light 80/88/96.
- **Saves:**
  - levels and work saved, with the building rows as before;
  - loaded back with the scaffolding still up;
  - a save from before 14C loads every building at level 1;
  - impossible entries are ignored.

**The one smoke failure:** the spear-and-shield check ("the spear along the hand", 0.949 against 0.99) failed once.
- **It's the timing-sensitive check** I tightened for PR #84. It depends on what an earlier check left the sampled soldier doing: here, standing in a shield wall, whose guard pose holds the spear differently.
- **The check now samples the soldier on guard in line.**
- **After that, `--progression=0` passed 396/396 three times running** (1.000 each time).
- The game code is unchanged; only the test changed.

---

## 4. Browser performance

**Setup:**
- Chromium, WebGL 2 through ANGLE on llvmpipe: **a software renderer, not a GPU**.
- **14C** and **`main`** (`aff91f4`) were exported. Each was run twice, plus **14C with the benchmark village at level 3** (`?benchLevel=3`) twice, in the order 14C, main, L3, main, 14C, L3 (`perf/settlement_upgrades/browser/web-bench-*.json`).
- **Scene:** the benchmark's village is the same 46 buildings, 10 of them rooms.

| Scene | 14C, level 1: mean [range] ms | 14C, level 3 | `main` | Draw calls (14C L1 / L3 / main) | Video memory MB (L1 / L3 / main) |
|---|---|---|---|---|---|
| empty_area | 819 [810–827] | 883 [813–954] | 937 [928–945] | 304 / 305 / 306 | 50.6 / 50.6 / 50.6 |
| forest | 1201 [1116–1285] | 1421 [1335–1507] | 1335 [1303–1367] | 343 / 347 / 339 | 50.3 / 50.3 / 50.3 |
| diag_forest_no_sun_shadows | 575 [563–587] | 608 [602–613] | 602 [601–603] | 158 / 158 / 158 | 50.3 / 50.3 / 50.3 |
| diag_forest_no_props | 298 [288–309] | 311 [294–328] | 325 [318–332] | 81 / 81 / 81 | 50.3 / 50.3 / 50.3 |
| village | 816 [721–911] | 773 [720–827] | 864 [841–886] | 547 / **590** / 549 | 58.1 / **59.9** / 58.1 |
| village_10_soldiers | 625 [604–646] | 671 [630–713] | 717 [715–718] | 561 / **605** / 562 | 64.0 / 65.8 / 64.0 |
| village_30_soldiers | 712 [665–759] | 707 [704–710] | 807 [785–829] | 594 / **637** / 595 | 69.7 / 71.5 / 69.7 |
| night_village_30_soldiers | 749 [702–797] | 755 [749–760] | 822 [788–857] | 671 / **718** / 671 | 69.9 / 71.8 / 69.9 |
| area_transitions | 975 [917–1033] | 901 [885–917] | 994 [990–999] | 301 / 310 / 300 | 59.4 / 61.5 / 59.5 |

**Reading:**
- **At level 1, nothing changed.** Draw calls and video memory are the same as `main` (within ±2), and frame times are no higher, within this renderer's noise.
- **A whole village at level 3 costs about 43 more draw calls (+8%) and 1.8 MB more video memory.**
  - The draw calls come from the one-tile buildings' trims. Each is one more mesh: 36 of the village's 46 buildings are one-tile.
  - The video memory is the level 2 and 3 meshes, made once per kind and level and shared by every building of that kind.
  - Frame times at level 3 are within noise of level 1 in the village scenes.
  - **One forest run at level 3 (1,507 ms) was the slowest of all.** The forest has no buildings, so I read that as noise, but I can't prove it on this renderer.
- **Without upgrades:** building at level 1 and `?upgrades=0` add nothing per frame. The work is ticked only for buildings under way.
- **Download:** `index.pck` is **11,522,816 bytes against 11,502,560 on `main` (+20 KB)**: the scripts and tools. No textures or models were added.

**Not measured:** the native benchmarks this time. The browser runs above are the measurement.

---

## 5. Screenshots

In `perf/settlement_upgrades/shots/`, 1280×720, software renderer:

| | Level 1 | Level 2 | Level 3 | The work |
|---|---|---|---|---|
| Each room, outside | `<kind>_L1_outside.jpg` | `<kind>_L2_outside.jpg` | `<kind>_L3_outside.jpg` | `<kind>_work.jpg` |
| Each room, inside | `<kind>_L1_inside.jpg` | `<kind>_L2_inside.jpg` | `<kind>_L3_inside.jpg` | |
| The one-tile buildings in a row | `small_L1.jpg` | `small_L2.jpg` | `small_L3.jpg` | `small_work.jpg` |
| The same village | `settlement_L1.jpg` | `settlement_L2.jpg` | `settlement_L3.jpg` | |

`<kind>` is `house`, `barracks`, `workbench`, `forge`, `smokehouse`, `vault`, `tent` or `archer_tower`. The inside shots show the building card with its level and the Upgrade button.

**Browser** (`perf/settlement_upgrades/browser/`): `browser-upgrade-level1.jpg`, `-work.jpg`, `-level2.jpg`, `-level2-inside.jpg` and `-level2-inside-844x390.jpg`.

---

## 6. Files changed

**New:**
- **`game/scripts/upgrades.gd`:** the levels, costs, work times, health factors and effects, and their rules.
- **`game/tools/upgrades_test.gd`:** the upgrade test.
- **`game/tools/upgrades_shots.gd`:** the screenshots.
- **`server/src/upgrades.js`, `server/test/upgrades.test.js`:** the server check and its tests.
- **`perf/run_upgrade_test.cjs`:** the browser upgrade test.

**Changed:**
- **`game/scripts/structure.gd`:**
  - `level`, `build_to`, `build_left`;
  - `full_hp()`, `set_level()`, `set_work()`, the name at the level;
  - the looks at a level: a room's meshes, a small building's trim, scaffolding;
  - a post's light by level.
- **`game/scripts/enterable_models.gd`:**
  - `meshes(kind, level)`;
  - the level 2 and 3 exteriors and interiors, the roof's colour by level;
  - `trim()`, `scaffold()`.
- **`game/scripts/enterable_plans.gd`:** the tower's crate counted as furniture (1.3).
- **`game/scripts/main.gd`:**
  - P and the card's Upgrade button;
  - `_try_upgrade`, `_help_build` (E), `_tick_upgrades`;
  - effects through `_beds`, `_army_capacity`, `_field_wheat` and the tower, trap and oil damage;
  - refunds; save and load of `"upgrades"`;
  - `?upgrades=0`; the browser test's `?upgradetest=1`.
- **`game/scripts/hud_building.gd`:** the level beside the name, and a third button (P: Upgrade).
- **`game/scripts/static_batcher.gd`:** a building whose meshes change at a new level is adopted again, its new meshes joining its batches.
- **`game/scripts/perf_bench.gd`:** `?benchLevel=2/3` sets the benchmark village's level.
- **`game/tools/smoke_test.gd`:** the spear check samples the soldier on guard in line (3).
- **`server/src/app.js`:** `checkUpgrades` on `PUT /save`.

**Not changed:**
- building costs, health at level 1, placement, footprints and plans (apart from the tower's crate);
- player movement and controls (P was unbound before);
- combat, AI and world generation;
- networking and the save architecture (one optional entry added).

---

## 7. Known issues and limitations

- **The workbench, forge, smokehouse, tent, chest and dock gain only looks and health.** The game has no production rate or storage limit for upgrades to improve, and inventing one is outside this phase.
- **Work isn't done by workers.** The game's soldiers and settlers have no building job, and adding one would be a new AI behaviour. You help with E instead.
- **New buildings still go up at once.** Only upgrades take time.
- **Each one-tile building at level 2 or 3 is one extra draw call** for its trim: +43 in an all-level-3 benchmark village. Merging a building's model and trim into one mesh per kind and level would remove that, if it matters on real devices.
- **Some 14B furniture already overlaps the floor you can walk on** at level 1: the cottage's chairs and the edges of the smokehouse racks and treasury shelves, which their plans' furniture boxes don't quite cover. 14C adds none, as the test checks.
- **The level 3 tower's quoins and pennant fade with the rest of its upper part** when you're in its guardroom, like all of 14B's upper walls.
- **Not run:** live multiplayer (there's none), a real GPU or phone, and the native benchmarks.
