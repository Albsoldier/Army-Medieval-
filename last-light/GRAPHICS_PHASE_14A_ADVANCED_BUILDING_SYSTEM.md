# Phase 14A: advanced building system

**Branch:** `claude/building-system-14a`, from `main` at `27018ab` ("Merge pull request #81 from Albsoldier/claude/rewards-12e").
**Working tree:** clean at the start. One tool, `game/tools/building_shots.gd` (the building prototype's), was overwritten by mistake while writing this phase's screenshot tool. It was **restored from git** before anything was committed, and the new tool is `building_system_shots.gd`.

**Comparison switch:** `?buildSystem=0` (or `--buildSystem=0` natively) gives build mode exactly as 8D left it: no markers, turning, inspecting in build mode, rise, pulse or cost row. Facings in a save are kept as they were.

**Before/after:** the "before" measurements and screenshots come from **`main` itself** (a checkout of `27018ab`), and from the switch.

Nothing has been merged and there is no pull request. The work stops here for review, before 14B.

---

## 1. What was there (inspected on `main`, not assumed)

**Merged into `main`:** every phase through **12E** (#81). The building system as it stands is **4B** (KayKit models), the **village models**, **5E.1** (static batching), **8D** (the build palette and building card) and **12D** (the Beacon). There is **no Phase 13** in the repository.

| | Found |
|---|---|
| **Building data** | `structure.gd TYPES`: 18 buildings (name, cost, health, what they block, description); `PAGES` and `ORDER` (two pages, keys 1–0, -, =) |
| **Placement** | `main.gd`: the tile under the mouse within 8 tiles (`BUILD_RANGE`), else the tile in front of you; `_build_problem()` (your tile, `world.can_build`, a dock at the water's edge, the torch-post and beacon caps, 12D's locks, the cost); `_try_build()` |
| **Preview** | A ghost: the building itself in see-through green or red, **made again** (with a new material) whenever the building or its validity changes. No mark on the ground. |
| **Rotation** | **None to choose.** Walls and gates line up with their neighbours; a dock faces the water; everything else faces one way. |
| **Categories** | Two pages in `structure.gd`, and the palette's groups written **in the palette** (`hud_build.gd GROUPS`, presentation code) |
| **Inspecting** | 8D's building card for the building you **stand next to** (health, what it's doing, E and X). **Hidden in build mode.** No cost or refund on it. |
| **Construction** | Instant (no stages); a sound; 12A pays its experience once it stands past the one-minute undo |
| **Destruction** | X with a refund (all of it within a minute, half after), damage, a lean when worn, repair with E |
| **Saves** | `"structures"`: `[x, y, kind, hp, items(, growth)]` per building |

---

## 2. Features implemented

### 2.1 Building placement

- **A mark on the ground for the target tile:** a frame and a faint fill.
  - **Green** where the building can go, **red** where it can't.
  - **Gold** over a building you'd take down (X). There, the ghost hides and that building is inspected instead.
- **Facing arrow:** on the side a building's front will face, for buildings that turn.
- **Zoom:**
  - the frame gets bolder from further out (three weights, swapped by camera distance);
  - **far out**, a thin upright **pin** marks the tile, so it can be found among roofs and trees (from a camera distance of 20 units, about 20 tiles, or more);
  - the fill is a little stronger far out.
- **Precision and reach:** when the mouse is **past your reach**, the game still uses the tile in front of you, as it always has. Now it **shows your reach** (the square of tiles within 8 of you) and says so in the palette ("Out of reach: aim within 8 tiles · …"). Before, the preview silently jumped to the tile in front of you.
- **Turning (rotation):** **R** turns the building a quarter clockwise, **Shift+R** back; the palette has a **Turn** button for mouse and touch, and says which way it faces.
  - **Buildings with a front turn:** the chest, tent, barracks, workbench, forge, smokehouse, vault, cottage and farm field.
  - **Walls and gates** still line up with their neighbours, the **dock** still faces the water, and posts, towers, traps and the beacon look the same from every side. R on those says so.
  - **The facing is kept** in the save.
- **The rules are unchanged:** the same `_build_problem()` (your tile, `world.can_build`, a dock at the water's edge, the torch-post and beacon caps, 12D's locks, the cost) and `_try_build()`.

### 2.2 Building categories

- **One place for the categories:** `building_catalog.gd`, which until now lived in the palette's presentation code (`hud_build.gd GROUPS`). Each building is in one category: walls, camp, army, workshops, treasure, defences or village, each on a page.
- **The pages and keys come from it, unchanged:** every building keeps its page and number key (tested against `main`'s).
  - The **Beacon** is now grouped with the **village**, where its key (6 on page 2) already was. On `main` the palette showed "Defences" twice on page 2 because of it.
- **No duplicate data:** names, costs, health, what they block and descriptions stay in `structure.gd TYPES`, read by the palette, card and catalogue alike.
- **Requirements** besides cost come from the catalogue: "At the water's edge", "At most 24" torch posts, "At most 4" beacons, and 12D's locks.

### 2.3 Building interaction

- **Inspecting in build mode** (new): aim at a building and its **card** shows, above the palette, with a gold **selection frame** round it. On `main` the card was hidden in build mode.
- **Outside build mode,** the building you stand at (8D's card) also gets the selection frame.
- **The card's new row:** **what it cost** (chips), **what taking it down gives back now** (all of it within a minute of building, half after, as before), and **which way it faces**. It also shows its category from the catalogue.
- **The palette** shows the chosen building's category, its requirements, how it turns (with the Turn button), and its reach state.
- **Unchanged:** health, damage, repair, the lean when worn, E's actions, X (asking first, with the refund), and the purge's lock on the vault.

### 2.4 Visual feedback

- **Building:**
  - the building **rises** from the ground in 0.28 s with a slight overshoot, its batches following;
  - the tile **pulses** (a frame grows and fades, 0.45 s).
- **The preview** turns green or red by **swapping one of two shared materials**. On `main` it was made again (with a new material) every time validity changed: 99 times in 100 switches, measured.
- **Light:** the markers are a few dozen vertices made in code once, on three shared unshaded materials. They are hidden when not in use, and nothing is allocated per frame.

### 2.5 Architecture and future compatibility

**Data apart from presentation:**
- `building_catalog.gd` holds rules (no nodes);
- `build_markers.gd` is presentation only;
- `structure.gd` keeps the data and the models;
- `main.gd` keeps placement.

**Ready for 14B–14E** (documented in `building_catalog.gd`; **none of it built yet**):

| Phase | How it plugs in |
|---|---|
| **14B interior decorations** | A category marked as placed inside a building's tiles; the footprint and marker code already work per tile |
| **14C settlement upgrades** | An `upgrades_to` on a type (the same tile, a better building); the card already gathers a building's facts in one place |
| **14D defensive structures** | More types in "defences"; footprints larger than a tile (`Catalog.footprint()` returns the tiles a building covers) |
| **14E production buildings** | More types in "workshops", using the station recipes (`Structure.RECIPES`) as the workbench and forge do |

**Adding a building:** a `TYPES` entry, a `CATEGORY_OF` entry and, if it has a front, an entry in `FREE_FACING`. The palette, preview, markers, card and saves pick it up.

---

## 3. Screenshots

`perf/building_system/shots/`. Native, Xvfb, 1280×720; Mesa llvmpipe, a **software renderer**. Each scene was taken on **`main`** (`*_main`), with **14A** (`*_after`), and some with the switch (`*_before`). Crops of the middle are `*_closeup`.

| Shot | Shows |
|---|---|
| `compare_inspect_main_vs_after` | Build mode aimed at a cottage. **main:** no card, the palette splits Defences around the Beacon. **14A:** the cottage's card above the palette (health, its cost row: 24 wood, 6 stone; back if taken down: 12 wood, 3 stone; faces south), the gold selection frame, the palette grouped Defences / Village, "Turn R (faces west)" |
| `compare_far_main_vs_after` | Zoomed out. **main:** a small green ghost. **14A:** the ghost, the frame, the pin over the tile and the facing arrow |
| `place_close_*`, `place_middle_*`, `place_far_*` | A cottage on open ground at three zooms, turned (R) |
| `turn_0_after` … `turn_3_after` | A workbench turned four ways: the arrow and the model follow |
| `invalid_dock_inland_*` | A dock inland: red frame and fill, red ghost |
| `out_of_reach_*` | The mouse past your reach: the reach square, "Out of reach: aim within 8 tiles" |
| `rise_and_pulse_*` | A workbench just built: rising, its tile pulsing, then its card and the selection frame |
| `inspect_standing_at_*` | Outside build mode, at a building: its card and (14A) the selection frame |
| `browser/browser-new-*` | Chromium: build mode on a new game, the chest chosen and turned ("Turn R (faces east)", red: "Needs 8 wood"), the facing arrow; page 2; five screen sizes. `browser-off-*` and `browser-main-*`: the same with `?buildSystem=0` and on `main` |

---

## 4. Tests and results

**Everything below was run in this session; logs are in `perf/building_system/logs/`.**

| Test | Result |
|---|---|
| `tools/building_test.gd` (new) | **21/21 pass** |
| `tools/building_test.gd -- --buildSystem=0` | **7/7 pass** |
| 12E rewards test (regression) | 29/29 pass |
| 12D unlocks test (regression) | 44/44 pass |
| 12A progression test (regression) | 61/61 pass |
| 12B objectives test (regression) | 38/38 pass |
| 12C quests test (regression) | 44/44 pass |
| Smoke test: default, and with `?buildSystem=0`, `?rewards=0`, `?unlockables=0`, `?quests=0`, `?objectives=0`, `?progression=0`, `?charui=0` | **396 ok, 0 FAIL in each of the eight runs**, exit 0 |
| Server (`npm test`) | **37/37 pass** (no server change; run to confirm) |
| Browser (`perf/run_building_test.cjs`, Chromium) | Build mode, chest chosen and turned, page 2, five sizes: on 14A, with `?buildSystem=0`, and on `main`. **The only console error in all three is the expected 404 for the optional `wasm-gz.js`** |

**The building test covers:**
- **Data:**
  - every building in exactly one category;
  - **the palette's pages and keys exactly as on `main`**;
  - categories contiguous on their page;
  - **every building's cost and health exactly as on `main`** (compared with a copy of `main`'s table).
- **Placement:**
  - **all 18 buildings placed** where they may go, each paying exactly its cost and standing at full health;
  - **refused**, with nothing paid, on your tile, on another building, on water, and a dock inland.
- **Preview:**
  - green where it can go;
  - red where it can't, **without making the ghost again**;
  - over a building: gold, no ghost, its card (with cost, refund and category) and the selection frame;
  - the palette's category, requirements ("At the water's edge") and turning ("Faces the water");
  - the reach square past your reach;
  - the pin from far out but not close in;
  - the markers gone after build mode;
  - the ghost's materials shared.
- **Turning:**
  - R turns a cottage, and R then Shift+R comes back;
  - R doesn't turn a wall;
  - the preview shows the facing (rotation and arrow);
  - **built with its facing**.
- **Building:** it rises then stands at full size; the tile pulses and stops.
- **Taking down:**
  - the refund as before (all 8 wood within the undo time);
  - **walls still line up** with their neighbours.
- **Saves:**
  - facings saved, and the rows of `"structures"` unchanged in shape;
  - loaded back with their facing;
  - **a save from before 14A** (no `"facings"`) loads every building as before, facing the default way.
- **Switch off:**
  - R doesn't turn (and isn't taken from the torch key);
  - 8D's preview with no markers;
  - facings in a save written back as they were.

**Fixed along the way:**
- **A test wait:** the first run failed one check because the pulse hadn't finished. Headless frames run faster than real time, so the test now waits in real time.
- **Facing names:** the screenshots showed the names were wrong ("west" for a quarter turn that points the front east). Fixed in `building_catalog.gd`.
- **Placement screenshots:** first taken in the crowded village, where roofs hid the target tile; retaken on open ground.
- **Overwritten tool:** writing this phase's screenshot tool overwrote `tools/building_shots.gd` (the building prototype's). It was restored from git before any commit.

---

## 5. Performance, before and after

All numbers below come from **software rendering** (Mesa llvmpipe on the CPU), **not a GPU**. They're useful for comparing builds, not as real frame rates. **"main"** is a checkout of `27018ab` running the same measuring tool; **"off"** is this branch with `?buildSystem=0`.

**Native** (`perf/building_system/logs/perf_*.txt`): a built village (46 buildings), 1280×720, two runs each.

| | 14A (two runs) | main (two runs) | off (two runs) |
|---|---|---|---|
| Draw calls, village (not in build mode) | 523, 523 | 523, 523 | 523, 523 |
| Draw calls, **build mode** (ghost and markers) | **522**, 522 | 519, 519 | 519, 519 |
| Frame time, village (ms) | 540, 523 | 556, 531 | 543, 537 |
| Frame time, build mode (ms) | 565, 552 | 553, 550 | 539, 566 |
| **The preview, per frame** (`_update_build_preview`, µs) | **474, 736** | 262, 426 | 231, 340 |
| Valid ↔ invalid tile, 100 switches: ghosts made again | **0** | **99** | 99 |
| … time per switch (µs) | 595, 676 | 499, 645 | 454, 474 |

**What this shows:**
- **Outside build mode nothing changed:** the same draw calls, and frame times within run-to-run noise.
- **In build mode the markers add 3 draw calls** (frame, fill and arrow; the pin only far out). Frame times are within noise.
- **The ghost is no longer remade when validity changes** (0 against 99 in 100 switches on `main`), so there's no new material and no new nodes each time.
- **But the preview's own per-frame work is higher:** about **0.2–0.3 ms more per frame, in build mode only**, from the markers, the camera-distance check, and building the palette's and card's larger data each frame (as 8D already did for its own). On a 500+ ms software frame it doesn't show; on a GPU it would be a fraction of a millisecond. Section 8 records it.

**Browser** (Chromium, WebGL 2 through ANGLE on llvmpipe, software renderer). **14A and `main` each exported and run four times**, in the order new, old, old, new, then old, new, new, old (`perf/building_system/browser/web-bench-*.json`). The benchmark doesn't enter build mode.

| Scene | 14A: mean [range] ms | main: mean [range] ms | Difference of means | Video memory (both) |
|---|---|---|---|---|
| empty_area | 819 [770–874] | 775 [715–810] | +44 | 50.6 MB |
| forest | 1238 [1122–1325] | 1116 [1068–1231] | **+122** | 50.4 MB |
| diag_forest_no_sun_shadows | 552 [538–571] | 540 [507–582] | +12 | 50.4 MB |
| diag_forest_no_props | 301 [294–308] | 296 [275–307] | +5 | 50.4 MB |
| village | 836 [808–909] | 828 [789–894] | +8 | 58.9 MB |
| village_10_soldiers | 744 [704–762] | 744 [703–792] | 0 | 64.8 MB |
| village_30_soldiers | 820 [812–825] | 839 [802–894] | −19 | 70.5 MB |
| night_village_30_soldiers | 934 [887–1030] | 902 [836–998] | +33 | 70.7 MB |
| area_transitions | 932 [919–947] | 907 [857–977] | +25 | 60.1–60.3 MB |

**Honest reading:**
- **The ranges overlap in every scene,** and video memory and draw calls are the same (within ±8, as between runs of one build).
- **But 14A's mean is higher in 7 of 9 scenes,** most in the **forest (+122 ms, 11%)**, where one `main` run (1,231) was slower than one 14A run (1,122).
- **The cause is unexplained.** Outside build mode, 14A adds only a flag check per frame to the hint update and to each building's `_process`, and the forest scene has no buildings.
- **I can't rule a real cost out on this software renderer, nor confirm one.** It should be checked on a GPU before merging (section 8).

**Load and size:** `index.pck` is 11,427,728 bytes with 14A against 11,412,560 on `main` (+15 KB: the two new scripts). The browser test loaded in 11.6 s (14A), 10.2 s (14A, off) and 10.9 s (`main`); these vary run to run.

---

## 6. Files changed

| File | Change |
|---|---|
| `game/scripts/building_catalog.gd` | **New.** Categories, page order (the same keys), facing rules, footprints, requirements; how 14B–14E plug in |
| `game/scripts/build_markers.gd` | **New.** The ground markers: target frame and fill, facing arrow, far-out pin, reach square, selection frame, build pulse |
| `game/scripts/structure.gd` | `facing` (applied before the batches adopt the building); shared preview materials and `set_ghost_valid()`; `play_rise()` |
| `game/scripts/main.gd` | `?buildSystem`; R / Shift+R; the 14A preview (`_update_build_preview_14a`: one ghost per building and facing, recoloured; markers; the card of a building you aim at); `_build_pages()` from the catalogue; out-of-reach state; facing passed to `_add_structure()`; rise and pulse on building; the selection frame outside build mode; the palette's and card's extra data; `"facings"` saved and loaded |
| `game/scripts/hud_build.gd` | Groups from the model (the catalogue); requirements; the Turn button (R) and the way it faces |
| `game/scripts/hud_building.gd` | The cost row: cost, what taking it down gives back now, facing |
| `game/scripts/hud.gd` | The building card sits above the palette in build mode |
| `game/tools/building_test.gd`, `building_system_shots.gd` | **New.** Behaviour test; screenshots and measurements (also run on `main`) |
| `game/tools/smoke_test.gd` | 14A check |
| `perf/run_building_test.cjs` | **New.** Browser test |
| `perf/building_system/` | **New.** Screenshots and results |

**No new assets:** the markers are a few vertices made in code, on three shared unshaded materials. No textures, no shaders, no models.

---

## 7. What was preserved

- **Costs and health** of all 18 buildings: unchanged (tested against `main`'s table).
- **Placement rules** (`_build_problem`, `world.can_build`, the dock's water, the caps, 12D's locks), **reach** (8 tiles, the tile in front when the mouse is further) and **collision**: unchanged. Only how they're shown is new.
- **Pages and number keys:** unchanged (tested).
- **Destruction, refunds, health, damage, repair, the wear lean, E's actions, the purge's lock on the vault:** unchanged.
- **Walls lining up, docks facing the water:** unchanged (tested).
- **Combat, AI, movement, networking and the backend:** untouched.
  - No server file changed.
  - **Multiplayer:** there is no real-time multiplayer to test, and nothing networked changed.
- **Saves:**
  - the rows of `"structures"` are unchanged;
  - the only addition is `"facings"` (`"x,y": quarter turns`, only for buildings turned from the default), which a game without 14A ignores;
  - **old saves load exactly as before** (tested);
  - with `?buildSystem=0` the key is written back as loaded;
  - the server stores the save whole and checks nothing about structures here, so it needs no change.
- **No building or asset removed; no bridges; no wildlife.**
- **Key bindings:**
  - **in build mode only, R now turns the building** (with the switch off, R lights a torch there as before);
  - outside build mode, R lights a torch as always.

---

## 8. Known issues and limitations

- **R in build mode turns instead of lighting a torch.** Outside build mode R still lights one. In build mode you can light one from the inventory, or leave build mode (B) first.
- **The preview costs more per frame in build mode** (section 5): about 0.2–0.3 ms more on this software renderer, from the markers, the camera-distance check and the palette's and card's extra data. Outside build mode nothing new runs per frame.
- **Facings are a separate save key** (`"facings"`), so the rows of `"structures"` didn't change shape. A game from before 14A loading a 14A save ignores it (buildings face the default way); nothing breaks.
- **Footprints are one tile each.** Larger buildings (14D) will need `Catalog.footprint()` used by `world.can_build` and the batching; the markers already take any tile.
- **The markers draw over everything** (no depth test, so the ground's bumps and the ghost don't hide them). A building or tree in front of the target tile doesn't hide its frame either, which is deliberate, but can look odd from a low angle.
- **Notices overlap the palette's top row** in build mode. This is the same on `main` (visible in 12D's screenshots).
- **Taking a building down still asks to stand next to it outside build mode, or aim at it in build mode;** there's no click-to-select from afar outside build mode, because the left mouse button attacks there.
- **Buildings still go up at once** (the rise is visual). Construction stages would change gameplay and were out of scope.
- **The browser benchmark's means are higher with 14A in 7 of 9 scenes** (up to +122 ms, 11%, in the forest), with overlapping ranges, over four runs of each build. I found no cause: 14A does nothing per frame outside build mode beyond a flag check. **Worth checking on a GPU before merging.**
- **All performance numbers are software-rendered** (llvmpipe). No GPU measurement was possible here.
- **Not tested:** real phones and tablets (only browser viewport sizes), and real-time multiplayer (it doesn't exist).
