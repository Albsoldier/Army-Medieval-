# Phase 14B: enterable buildings and interior decorations

**Branch:** `claude/enterable-buildings-14b`, from `main` at `334e74e` ("Merge pull request #82 from Albsoldier/claude/building-system-14a").
**Phase 14A:** merged into `main` (PR #82), so 14B builds on it. 14B uses 14A's building catalogue, its facings (R) and their save entry, its markers and its card. It adds no second building, save or networking system.
**An earlier 14B ("Interior Decorations")** was dropped at your request. Its unfinished work is on its own branch, `claude/interior-decorations-14b`, and nothing from it is used here.

**Comparison switch:** `?enterable=0` (natively `--enterable=0`) brings back every building as before 14B: one tile, its old model, not enterable. The same save loads either way (section 7).

**Before/after:** the "before" measurements and screenshots come from `main` itself (a checkout of `334e74e`) and from the switch. All performance numbers are from **software rendering (Mesa llvmpipe), not a GPU**.

Nothing is merged and there's no pull request. The work stops here for review, before 14C.

---

## 1. The audit

### 1.1 The survivor (`player.gd`, `main.gd`)

| | |
|---|---|
| Height | **1.62 m** (`CharacterModel.build(.., 1.62, ..)`); hips 0.84 m; first-person eye 1.55 m |
| Collision | **a point**: `_can_be_at(pos)` tests one spot, one axis at a time (`move()`), against the world's walkable tiles |
| Speed | 95 px/s = 5.9 m/s (1 tile = 16 px = 1 m) |
| Camera | strategy camera 7–34 m back, pitched 30–58°; first person (V) |

**What 14B uses:** walls and furniture are kept **0.26 m** from that point (`RADIUS`, half the shoulder width), so the body doesn't sink into them. Doors are **1.2 m** wide (1.4 m on the barracks and tent), leaving 0.68 m to pass through, and **2.2 m** high (0.58 m over the survivor's head). Ceilings are 2.5–3.0 m.

### 1.2 Every building type, before and after

"Before" is the model's measured bounds (width × depth × height, metres; `tools/enterable_audit.gd`, `perf/enterable/logs/audit.txt`). Every building stood on one tile and none could be entered.

| Building | Before (w × d × h) | After | Enterable | Interior |
|---|---|---|---|---|
| Cottage (`house`) | 1.93 × 1.97 × 2.39 | **6 × 5** tiles, ceiling 2.7, ridge 4.6 | **yes** | home for two settlers |
| Barracks | 2.08 × 1.85 × 3.25 | **8 × 6**, ceiling 3.0, ridge 5.2 | **yes** | soldiers' quarters |
| Workbench → Workshop | 1.69 × 0.90 × 0.73 | **6 × 5** open-fronted shed, ceiling 2.8 | **yes** | carpenter's shop |
| Forge → Smithy | 1.02 × 1.04 × 2.10 | **6 × 5** open-fronted shed, chimney | **yes** | smithy |
| Smokehouse | 1.54 × 1.57 × 1.94 | **4 × 4**, ceiling 2.5, ridge 3.9, chimney | **yes** | smoking room |
| Treasure vault → Treasury | 1.00 × 0.80 × 0.86 | **5 × 5** stone strongroom, ceiling 2.6 | **yes** | strongroom |
| Tent | 1.20 × 1.20 × 1.75 | **4 × 4** canvas, ridge 3.0 | **yes** | bedroll and kit |
| Archer tower | 1.74 × 2.02 × 5.33 | **4 × 4** stone, guardroom 2.6, lookout floor at 5.0 | **yes** | guardroom, ladder, lookout |
| Wooden wall | 1.00 × 0.31 × 1.90 | unchanged | no: a wall |
| Stone wall | 1.00 × 1.20 × 2.29 | unchanged | no: a wall |
| Gate | 1.13 × 0.26 × 2.10 | unchanged | no: you already **walk through** it |
| Boiling-oil gate | 1.20 × 0.50 × 2.81 | unchanged | no: as the gate |
| Torch post | 0.24 × 0.28 × 2.14 | unchanged | no: a post |
| Storage chest | 0.84 × 0.61 × 0.63 | unchanged | no: furniture |
| Dock | 1.14 × 2.27 × 2.00 | unchanged | no: you already **walk on** it |
| Spike trap | 0.90 × 0.90 × 0.34 | unchanged | no: you walk over it |
| Farm field | 1.00 × 1.00 × 0.14 | unchanged | no: open ground |
| Beacon | 1.30 × 1.30 × 3.05 | unchanged | no: a fire on a plinth |

**Why the last ten aren't enterable:** they are walls, posts, furniture or open ground, with no inside to enter. Making any of them a room would mean inventing buildings that don't exist, which the brief rules out. Three of them already let you pass: the gate, the dock and the spike trap (the field too).

**All eight with an inside were redesigned, not scaled up.** Each one's plan (`enterable_plans.gd`) and model (`enterable_models.gd`) were drawn together around the survivor:
- a real door gap in a wall about 0.3 m thick;
- a continuous floor 0.12 m above its foundation;
- walls and furniture you can't walk through;
- a clear path from the door to everything inside. The test checks this: **100% of each floor is reachable from its door**, 97% in the workshop, where a corner behind the timber stack is closed off.

### 1.3 The plans (free floor measured by the test)

| | Footprint | Door (w × h) | Ceiling | Free floor | Inside |
|---|---|---|---|---|---|
| Cottage | 6 × 5 | 1.2 × 2.2 | 2.7 | 10.2 m² | two beds, stone hearth and fire, table, two chairs, candle, rug, chest, barrel, sack, hanging lantern, windows each side |
| Barracks | 8 × 6 | 1.4 × 2.2 | 3.0 | 18.0 m² | four double bunks, spear rack, wall shields, two armour stands, table with end benches and candles, training dummy, supply crates, lantern |
| Workshop | 6 × 5 | open front 5.4 | 2.8 | 14.6 m² | 3 m workbench with tools and a plank, log stack, tool board, barrel, sawhorse |
| Smithy | 6 × 5 | open front 5.4 | 2.8 | 15.9 m² | brick forge with glowing coals and bellows, chimney, anvil on a stump, quench barrel, ore crate, tongs and hammers |
| Smokehouse | 4 × 4 | 1.2 × 2.2 | 2.5 | 4.0 m² | two racks of hanging meat, stone fire pit, barrel, sack, chimney |
| Treasury | 5 × 5 | 1.2 × 2.2 | 2.6 | 10.3 m² | iron-bound chest on a stone plinth with gold, shelves both sides, crate, sack, lantern |
| Tent | 4 × 4 | 1.4 × 2.2 | ridge 3.0 | 5.1 m² | bedroll and pillow, pack, lantern (you stand near the ridge: the canvas is at least 1.9 m above you; the low sides are solid) |
| Archer tower | 4 × 4 | 1.2 × 2.2 | 2.6 | 6.8 m² | arrows in a barrel, spear rack, shield, crate, **ladder** to a lookout with a crenellated parapet and a brazier |

---

## 2. What was built

### 2.1 Walking in and out (`world.gd`, `player.gd`)

- **Every tile of a footprint is built on,** in `world.structures` as before. Wolves, raiders, soldiers, settlers, props, grass and paths treat it as one solid building. Their movement code is unchanged, except that soldiers now find their way round buildings (section 2.6, added after review).
- **Only the survivor walks in.** `player.gd` asks `world.player_can_be_at(pos, level)`, which on a building's tiles checks the plan: inside the walls, clear of walls and furniture by 0.26 m, with the door gap open. Elsewhere it answers exactly as `is_walkable` did. This is the same per-axis step as before, so you slide along walls. It's the same world and scene, with no teleport or separate indoor mode.
- **On horseback you can't ride in:** riding still uses `is_walkable`.
- **Floors:** inside, you stand on the building's floor. Its height is the highest ground under its corners (`world.floor_height`), so the floor is level and a little above the ground. The step at the door is eased over about 0.2 s, not jumped. Building is refused where the ground rises more than 0.9 m across the footprint.
- **Tower:** **E at the ladder's foot** climbs to the lookout (level 1, 5 m up), where you can walk to the parapet but not over it. **E at the hatch** climbs down. Arrows now fly from the lookout.

### 2.2 Placing them (`main.gd`, `build_markers.gd`, `building_catalog.gd`)

- **The anchor tile is still saved:** a building is placed on a tile and its footprint spreads round it, turned by its facing (R, 14A).
- **Every tile must be buildable**, and these new reasons are given:
  - "The cottage needs 6 × 5 clear tiles." when any tile is taken;
  - "The ground there is too steep.";
  - "Its door would open onto something: leave the ground in front of it clear.", so the door can always be reached when it's built;
  - "A campfire is in the way." and "Someone is standing there." for a campfire, soldier, settler or horse inside.
- **The preview** is the full building, and the frame, fill, pulse and selection markers cover the whole footprint.
- **The archer tower now turns (R),** since it has a door. Turned buildings swap width and depth.
- **Taking down, health, damage, raiders breaking in, refunds and costs are unchanged.** X or a raider on any of its tiles takes the whole building.

### 2.3 Roof and wall visibility (`structure.gd`, `shaders/village_fade.gdshader`, `main.gd` `_update_rooms_view`)

- **Two parts of each model:**
  - **lower:** the floor, foundation and walls up to **1.3 m** (below the survivor's shoulders);
  - **upper:** walls above that, gables, roof, chimney and shutters.
- **The upper part fades out** (cutaway) when:
  - you're **inside** the building; or
  - the building stands **between the camera and you**: the line from the camera to your head or your knees crosses its box.
- **Fading:** it fades over about 0.3 s and comes back the same way when you leave. A small tolerance at the door (0.45 tiles) stops it flickering as you cross the threshold. Only obstructing buildings are cut away: the others keep their roofs.
- **The fade technique:** a screen-door fade, where pixels drop out in a 4×4 ordered pattern. It stays opaque and writes depth, so there's no transparency sorting.
  - Only buildings that are fading get a fade material, one each, made when they first fade. The rest keep the shared village material, and a fully faded roof is simply hidden.
  - I first faded obstructing buildings only part way (to 30%), but the half-dithered roof read as noise, so they cut away fully, like the one you're in.
- **First person:** no cutaway. You see the ceiling and roof from inside, both being double-sided.
- **On the lookout:** the tower isn't cut away under you.
- **Never fully hidden:** the 1.3 m lower walls are lower than the survivor, so from the strategy camera's 30–58° you are never completely hidden.

### 2.4 Interiors and lighting

- **Furniture** is at human size: beds 2 m long, table tops 0.76 m high, seats 0.46 m, doors 2.2 m. Each piece is placed where its plan's solid is, so you bump into what you see.
- **Glowing parts** (hearth fire, forge coals, smoke-pit embers, candles, lanterns, the door lantern, warm window panes) use one shared unshaded material. They add no lights.
- **The room light:** **one** warm light, with no shadows, sized to the room. It lights the room you're inside, brighter at night (energy 0.55 by day, 1.25 at night). It's made once, moved between rooms, and hidden when you're outside.
- **Entrances:** a lantern beside every door (glowing day and night), a stone step, the door swung open flat against the inside wall, and a framed doorway.
- **Prompts:** E and the building's card reach a building from its walls, so they work at the door and inside. The tower's card says "The door is by the lantern: walk in, and up the ladder to the lookout", and at the ladder the prompt is "E: climb the ladder to the lookout".
- **Character:** each building has its own materials, light and props: timber and plaster for cottage and barracks, stone for the treasury and tower, brick and coals for the smithy, smoke and racks for the smokehouse, canvas for the tent.
- **Smoke:** the smokehouse and smithy chimneys smoke.

### 2.5 Settlers, soldiers, raiders

These keep their behaviour; only the point they aim for moved from the building's middle (now inside a solid block) to its door.
- **Settlers** live at their cottage's door. They go "indoors" (hidden) there, run home to it, and come out of it, exactly as they did at the old one-tile cottage.
- **Villagers' daily places** are a building's door.
- **New recruits** appear at the barracks door.
- **Tent:** pitching one makes its door the place you wake.
- **Purge raiders** go for the treasury's door, breaking walls in their way as before.

### 2.6 Soldiers find their way round buildings (added after review)

- **The problem:** soldiers steer straight for their place, sidestepping a tile or two when blocked (10A/10F). That worked round one-tile buildings but not round an 8-tile barracks: in the smoke test only 2–3 of 10 caught up with you when it stood between you and them.
- **The fix** (`soldier.gd`): a soldier with no headway for **0.5 s** plans a way round, tile by tile. It uses A*, eight directions, no squeezing diagonally between two obstacles, within 28 tiles and at most 3,000 tiles searched, using the same walkable tiles as before. It then follows that route for as long as its goal stays within 40 px of where it was. Then it goes straight again, and searches again if blocked.
- **Cost:** searches happen only when a soldier is blocked, and at most once every 1.5 s per soldier; nothing runs while walking freely.
- **What stays the same:** formations, guard duty, fighting and their targets. The side lanes are still used when there's no route.
- **Comparison switch:** `?soldierPaths=0` (natively `--soldierPaths=0`) gives soldiers as before.
- **Not included:** wolves, raiders and settlers are unchanged. Settlers already search a route home; wolves and raiders have 10B's own unsticking.
- **Ordered soldiers:** a soldier sent somewhere (click order) plans its route to where it was sent, not to the marching point a little ahead of it.
- **Results** (run on the final code, `1be0fe5`; `perf/enterable/logs/soldier_paths/`):

| Check | With route-finding | `?soldierPaths=0` |
|---|---|---|
| Walk-in test: six soldiers at a barracks door, you behind it | **6 of 6** caught up in 2.0 s | 4 of 6 in 15 s (the check fails) |
| Smoke test: "soldiers gather behind you", the barracks in the way | **10 of 10** | 3 of 10 (fails) |
| Smoke test: "selected soldiers march where you send them" | 5 of 5 | 4 of 5 |
| AI QA (10F): a soldier sent 300 px past corners, you 900 px away | arrives in **5.0 s** | 7.2 s (2 side lanes) |
| … you 90 px away | arrives in **4.9 s** | 8.6 s (3 side lanes) |

- **AI QA tool fix:** the 10F QA tool started its walking soldier on a fixed spot, which is now inside one of the village's new buildings. It now starts on the nearest open ground.
- **Full regression rerun on `1be0fe5`:** walk-in test 103/103; 14A building test 21/21, 21/21 and 7/7; the earlier phases' tests as before; smoke test 396/396 under all eight switches; server 37/37.

### 2.6 Assets and licences

- **No new downloaded assets.** Every new model is original, built in code from boxes and cylinders (`enterable_models.gd`).
- **Textures:** they're on the village buildings' existing material and texture array, which comes from Quaternius' Medieval Village and Fantasy Props MegaKits (**CC0**, already in the game since GRAPHICS_VILLAGE_BUILDINGS.md). The layers used are wood, plaster, rock, brick, uneven brick, roof tiles, furniture, metal and props. Cloth and canvas use the plaster layer, dyed, because the kit's cloth layer is a sheet of checks and stripes.
- **New shader:** `village_fade.gdshader`, a copy of `village.gdshader` plus the fade.

---

## 3. Screenshots

`perf/enterable/shots/` (1280×720, software renderer). `_after` is 14B; `_before` is the same village with `?enterable=0`.

| | Outside (by its door) | Inside (roof cut away) | Inside at night | Inside, first person |
|---|---|---|---|---|
| Cottage | `house_outside_after.jpg` | `house_inside_after.jpg` | `house_night_after.jpg` | `house_fp_after.jpg` |
| Barracks | `barracks_outside_after.jpg` | `barracks_inside_after.jpg` | `barracks_night_after.jpg` | `barracks_fp_after.jpg` |
| Workshop | `workbench_outside_after.jpg` | `workbench_inside_after.jpg` | `workbench_night_after.jpg` | `workbench_fp_after.jpg` |
| Smithy | `forge_outside_after.jpg` | `forge_inside_after.jpg` | `forge_night_after.jpg` | `forge_fp_after.jpg` |
| Smokehouse | `smokehouse_outside_after.jpg` | `smokehouse_inside_after.jpg` | `smokehouse_night_after.jpg` | `smokehouse_fp_after.jpg` |
| Treasury | `vault_outside_after.jpg` | `vault_inside_after.jpg` | `vault_night_after.jpg` | `vault_fp_after.jpg` |
| Tent | `tent_outside_after.jpg` | `tent_inside_after.jpg` | `tent_night_after.jpg` | `tent_fp_after.jpg` |
| Archer tower | `archer_tower_outside_after.jpg` | `archer_tower_inside_after.jpg` | `archer_tower_night_after.jpg` | `archer_tower_fp_after.jpg` |

- **Entrance and exit:** `walk_in_1_after.jpg` to `walk_in_4_after.jpg` show walking into a cottage through its door, step by step. The roof is cut away as you cross. Walking out is in the browser screenshots below.
- **An obstructing building:** `behind_building_after.jpg` shows you standing behind a cottage from the camera, with it cut away.
- **The lookout:** `tower_lookout_after.jpg`, up the ladder.
- **The village:** `village_day_after.jpg` and `village_night_after.jpg` against `village_day_before.jpg` and `village_night_before.jpg`.
- **Before:** each building's `_outside_before.jpg`, except the tent. The benchmark village has no tent; the screenshot tool adds one only when buildings are enterable.
- **Browser** (`perf/enterable/browser/`):
  - `browser-enter-door.jpg` at the door;
  - `browser-enter-inside.jpg` inside, plus `-inside-844x390.jpg` (landscape phone) and `-inside-768x1024.jpg` (upright tablet);
  - `browser-enter-out.jpg` back out.

---

## 4. Tests and results

All were run in this session.

- **Code tested:** everything except the walk-in test ran on commit `3d44956`. The walk-in test was rerun on the final code (`28dc618`) after the last change, which reshaped the tent's plan; nothing else in the game changed after `3d44956`.
- **Logs:** `perf/enterable/logs/`.

| Test | Result |
|---|---|
| **Walk-in test** (`tools/enterable_test.gd`, new) | **103/103** (with the soldiers' check, section 2.6) |
| … with `--enterable=0` (one tile each, as before; not walked into) | **2/2** |
| 14A building test | 21/21; 21/21 with `--enterable=0`; 7/7 with `--buildSystem=0` |
| Earlier phases: rewards, unlocks, progression, objectives, quests | 29/29, 44/44, 61/61, 38/38, 44/44 |
| Smoke test, 8 runs: default, `--enterable=0`, `--buildSystem=0`, `--rewards=0`, `--unlockables=0`, `--quests=0`, `--objectives=0`, `--progression=0` | **396 ok, 0 failed in each** |
| Server (`npm test`) | 37/37 |
| **Browser walk-in test** (`perf/run_enterable_test.cjs`, new; Chromium, WebGL 2) | **walked in ("ROOM_IN house") and out ("ROOM_OUT")** |
| Browser build-mode test (14A's): 14B, 14B `?enterable=0`, `main` | all passed |

**What the walk-in test covers:**
- **Plans:**
  - every door is wider than the survivor and taller;
  - every ceiling (and the tent's ridge) is above their head;
  - all furniture is inside the walls;
  - every free spot is reachable from the door.
- **Models:** each kind's furniture is within its walls and not below its floor.
- **Each of the eight types:**
  - built where it fits, with every one of its tiles taken, paid as before and with health as before;
  - **reached from its door** (E and the card);
  - **walked into** through the door with the game's own movement, a frame at a time;
  - **stands on its floor;**
  - **roof cut away and room lit** inside;
  - **walls stop you** inside: walking at the back wall and each side wall, you stay inside and on free floor;
  - **creatures can't come in;**
  - **walked out,** with the roof back;
  - **a side wall stops you from outside;**
  - **taken down** from any of its tiles: every tile freed, refund as before.
- **A barracks turned east,** walked through the same way.
- **The tower:** E at the ladder takes you to the lookout (5.0 m up), the parapet holds you, and E takes you down.
- **Settlers:** they live at the cottage door and find their way home.
- **Saves:**
  - a 14B save's rows are as before;
  - it loads its rooms back, with you still inside;
  - **a save from before 14B:** a cottage with room spreads into a room; one with a wall on its tiles stays one tile with its old model; the wall is kept; anyone a building now covers steps out by its door; a settler's home becomes the cottage door. Written back, the save's building rows are **unchanged, in the same order.**

**The existing tests needed changing where they assumed one-tile buildings:**
- **14A building test:**
  - it now looks for two free tiles in a row for its wall check;
  - it picks the turned cottage's tile after turning it.
- **Smoke test:**
  - it places the barracks, tent, workshop, smithy, smokehouse, treasury, tower, cottage and second barracks where they fit, with open ground at their doors;
  - "the tent is your new home" now expects the tent's door;
  - the purge raider's wall goes across the way to the treasury's door;
  - "soldiers gather behind you" runs as it always did. Before the soldiers' route-finding (section 2.6) it failed with the barracks in the way; now it passes 10/10 (3/10 with `--soldierPaths=0`).
- **What was kept:** every check and threshold.
- **Checked as before:** with `--enterable=0` every test runs exactly as before.

**Not tested:**
- **Multiplayer:** the game has none to test. The "island server" is cloud saves and shared traces (notes, graves, bags), with no live players in one world. So "all players see the same geometry" holds because a building's footprint and model come only from its saved kind, tile and facing. Anyone loading the same save gets the same rooms, compact or not.
- **A real GPU and a real phone:** I have neither. The phone and tablet sizes were checked in Chromium at those viewport sizes.

---

## 5. Performance, before and after

All numbers come from **software rendering (Mesa llvmpipe on the CPU), not a GPU**. They compare builds; they aren't frame rates you'd see.

### 5.1 Native

- **Source:** `tools/enterable_perf.gd`, `perf/enterable/logs/perf_*.txt`; 1280×720, medians of 90 frames, two runs each, interleaved.
- **Scene:** the same built village of 46 buildings (10 of them rooms with 14B) plus a tent.
- **Caveat:** with 14B the buildings stand further apart, because the rooms need their room, so the scenes aren't identical.

| | 14B (runs 1, 2) | `?enterable=0` | `main` |
|---|---|---|---|
| Draw calls, village (zoom 1.2) | 498, 497 | 490, 490 | 490, 490 |
| Draw calls, village zoomed out (3.0) | 582, 582 | 570, 570 | 570, 570 |
| Draw calls, in a cottage (beside it before) | 574, 574 | 590, 590 | 590, 590 |
| Draw calls, in a cottage at night | 633, 633 | 644, 644 | 644, 644 |
| Frame time, village (ms) | 480, 483 | 564, 596 | 628, 534 |
| Frame time, zoomed out (ms) | 643, 645 | 711, 748 | 755, 662 |
| Frame time, in a cottage (ms) | 466, 523 | 482, 518 | 533, 529 |
| Frame time, in a cottage at night (ms) | 502, 552 | 506, 516 | 522, 534 |
| Video memory | **51.7 MB** | 49.9 MB | 49.9 MB |
| Static memory | 118.6 MB | 115.0 MB | 114.0 MB |
| Roof checks per frame (`_update_rooms_view`, 10 rooms) | 40, 49 µs | — | — |

**Reading:**
- **Draw calls:** **+8 to +12** in the village. Each room is four meshes (walls, roof, furniture, glow), one or two of them extra over a one-tile model, and the furniture is culled beyond 34 m. Inside a cottage there are **16 fewer**, because its roof and upper walls, and those of any building in the way, aren't drawn.
- **Video memory:** **+1.8 MB**, the room meshes. Every building of a kind shares one set; all eight kinds together are 30,048 vertices.
- **Frame times:** 14B is no slower in any scene and lower in most. I don't read that as 14B being faster: the spread between runs of one build is as large (`main` village: 628 against 534).
- **The cutaway's own cost:** 40–49 µs a frame for 10 rooms.

### 5.2 Browser

- **Setup:** Chromium, WebGL 2 through ANGLE on llvmpipe (software). 14B and `main` exported and each run four times, interleaved: new, old, old, new, old, new, new, old (`perf/enterable/browser/web-bench-*.json`). The benchmark's village is built by `perf_bench.gd` (rooms with 14B).

| Scene | 14B: mean [range] ms | `main`: mean [range] ms | Difference | Draw calls (14B / main) | Video memory (14B / main) |
|---|---|---|---|---|---|
| empty_area | 825 [755–998] | 882 [736–1082] | −58 | 305 / 306 | 50.6 / 50.6 MB |
| forest | 1235 [1061–1534] | 1344 [1051–1648] | −109 | 346 / 342 | 50.4 / 50.4 MB |
| diag_forest_no_sun_shadows | 554 [524–604] | 565 [506–631] | −11 | 158 / 158 | 50.4 / 50.4 MB |
| diag_forest_no_props | 293 [276–328] | 293 [265–339] | 0 | 82 / 82 | 50.4 / 50.4 MB |
| village | 856 [777–1031] | 876 [732–1055] | −20 | 554 / 567 | 59.3 / 58.9 MB |
| village_10_soldiers | 656 [597–726] | 784 [682–911] | −127 | 558 / 563 | 65.2 / 64.8 MB |
| village_30_soldiers | 738 [680–838] | 893 [802–1012] | −155 | 591 / 594 | 70.9 / 70.5 MB |
| night_village_30_soldiers | 820 [757–959] | 942 [851–1027] | −122 | 673 / 679 | 71.1 / 70.7 MB |
| area_transitions | 943 [863–1022] | 937 [880–1015] | +6 | 298 / 301 | 60.6 / 60.0 MB |

**Reading:**
- **Ranges and memory:** the ranges overlap in every scene, and video memory is +0.4 MB in the village scenes.
- **The village scenes aren't the same layout** on the two builds, so their differences aren't a like-for-like measure. With 14B the rooms push the other buildings further out, so the benchmark camera sees fewer of them at once (13 fewer draw calls); that, rather than 14B itself, is the likely reason those scenes are lower.
- **14A's open question:** the forest was 11% slower with 14A than `main` before it. This time 14B (which includes 14A) and `main` (which also includes 14A) are within noise there.

**Load and size:**
- **`index.pck`:** 11,477,568 bytes against 11,427,760 on `main`, so **+49.8 KB** (+46.0 KB gzipped): the new scripts, the shader, and the tools, which the export already includes as it did for every earlier phase. No textures or models were added.
- **Load times** were 10.9 s (14B), 11.5 s (14B `?enterable=0`) and 11.0 s (`main`), and vary between runs.
- **Console errors:** the only one, in every run, is the 404 for the optional `wasm-gz.js`, as in earlier phases.

---

## 6. Files changed

**New:**
- **`game/scripts/enterable_plans.gd`:** the plans (sizes, doors, walls, furniture, ladder, lookout) and their rules: footprint, turning, `can_stand`, `inside`, the door point, distance.
- **`game/scripts/enterable_models.gd`:** the models: walls, roofs, the tower top, the tent, furniture, glow.
- **`game/shaders/village_fade.gdshader`:** the cutaway fade.
- **`game/tools/enterable_test.gd`:** the walk-in test.
- **`game/tools/enterable_shots.gd`:** the screenshots.
- **`game/tools/enterable_perf.gd`:** the measurements; it runs on `main` too.
- **`game/tools/enterable_audit.gd`:** the audit.
- **`perf/run_enterable_test.cjs`:** the browser walk-in test.

**Changed:**
- **`game/scripts/structure.gd`:**
  - rooms: `make_room`, `cells`, `door_pos`, `reach_distance`, `has_inside`;
  - the four meshes, and the fade;
  - no wear lean for rooms; arrows from the lookout.
- **`game/scripts/world.gd`:** `rooms` (tile → room), `player_can_be_at`, `room_at`, `floor_height`.
- **`game/scripts/player.gd`:** `floor_level`; standing on floors; easing over the step; no riding in.
- **`game/scripts/main.gd`:**
  - footprints: `_cell_owner` and `_building_at`;
  - placement: `_room_problem`;
  - loading old saves (compact fallback, order kept) and `_settle_after_load`;
  - the cutaway and room light (`_update_rooms_view`);
  - the ladder; doors for settlers, recruits, the tent and raiders; no campfire indoors;
  - the markers' size; `?enterable=0`; the browser test's `?entertest=1`.
- **`game/scripts/build_markers.gd`:** frames, fill, pulse and selection the size of the footprint.
- **`game/scripts/building_catalog.gd`:** `footprint()` from the plans; the archer tower turns.
- **`game/scripts/perf_bench.gd`:** the benchmark village places rooms where they fit, doors clear.
- **`game/tools/building_test.gd`, `game/tools/smoke_test.gd`:** room for buildings on several tiles (section 4).

**Not changed:** no server file and no save format. Costs, health, recipes and every `TYPES` entry are unchanged, as are combat, AI movement code, world generation and networking.

---

## 7. Saves and compatibility

- **The save format is unchanged.** Each building is still one row (its tile, kind, health and items), and its facing is in 14A's optional `"facings"` entry. A 14B save loads in `main`, and `main`'s saves load in 14B.
- **Loading:** buildings you walk into are placed **after** the others, in the save's order.
  - Each spreads over its footprint if every tile is clear and not another saved building's own tile.
  - Otherwise it stays **compact**: one tile and its old model, not enterable, with its health, items and function kept.
  - This is the same every time for the same save. A compact building becomes a room if you take it down and build it again where it fits.
- **Afterwards:**
  - a settler's home becomes their cottage's door;
  - you stand on the floor you were on (the lookout too);
  - anyone a building now covers steps out by its door.
- **Nothing in the save is rewritten:** the next save writes the same rows in the same order (tested).
- **Server:** it doesn't look at footprints, so nothing changed there and its 37 tests pass.

---

## 8. Known issues and limitations

- **Soldiers stuck behind big buildings: fixed after review** (section 2.6). They route round them now. A route is found only within 28 tiles; beyond that they fall back on the old behaviour, and a soldier left more than 400 px behind still jumps to its place as before.
- **Wolves and raiders can still bite you through a wall** if they stand right outside it and you stand right inside. Their reach is measured in a straight line. While you're inside they can't get in, so a building is now a refuge, except near the walls.
- **The models are simple:** boxes and cylinders on the village textures. They read clearly from the strategy camera but are plainer than the Quaternius models they replace. The plaster and wood trim textures repeat visibly on long walls.
- **Furniture taller than 1.3 m** (bunks, racks, shelves, the tower's ladder) shows above the cut walls while a building is cut away. This is usual for cutaways but looks a little odd, especially the ladder standing alone up to the lookout.
- **In a crowded village** several buildings between the camera and you are cut away together. It's correct, but busy.
- **Old saves:** a building with something on its new footprint stays compact, with its old model, until you rebuild it elsewhere. How many did is counted (`rooms_compact`) but not shown in the game.
- **Steep ground:** buildings you walk into can't be built where the ground rises more than 0.9 m across them. That's a new refusal, not a change to any existing rule.
- **Buildings now need more room:** 4 × 4 to 8 × 6 tiles, plus clear ground at the door. Building a dense base takes more space than before.
- **Not checked on a GPU or a real phone** (section 4).
- **A stray empty file, `/run_entershots.sh`,** was created by mistake at the container's root, outside the repository. The safety check stopped me removing it. It isn't in the repository and does nothing.
