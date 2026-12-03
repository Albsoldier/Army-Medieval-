# Phase 8D: building and army management interface

**Branch:** `claude/ui-8d-building-army`
**Base commit:** `3d1f8c2` ("Merge pull request #64 from Albsoldier/claude/character-8c"), the head of `main` when this phase started.

**Phases already in that base:**

| Phase | Pull request | Shows up as |
|---|---|---|
| 8A | #62 | `hud_status.gd` |
| 8B | #63 | `hud_inventory.gd` |
| 8C, with the restyled panels and storage screen | #64 | `hud_character.gd`, `hud_panel.gd`, `hud_storage.gd`, `character_preview.gd` |

**Comparison switch:** `?managementUI=0` in the browser, or `--managementUI=0` natively, runs the game exactly as before. That means the build bar as a line of text, buildings as hint lines, the barracks as a list, and no selection panel.

Nothing here has been merged and there is no pull request. The work stops at this report for review.

---

## What was there before, and what is supported

I inspected the game before designing anything, so that the interface only shows what the game actually has.

| Asked for | In the game? | What this phase does |
|---|---|---|
| **Building information** (name, type, health, status) | Partly. Health exists for every building. There is no way to *select* a building: you stand next to one and a hint line names its E action. | A **building card** for the building you stand at. It follows the same rule as the hint line it replaces: the nearest building, unless something nearer takes the hint. |
| **Construction progress** | **No.** Buildings go up instantly when placed. | Not shown. The only thing that grows over time is a **farm field's wheat**, and that progress is shown as a bar. |
| **Upgrades** | **No.** There is no upgrade system. | No upgrade button. |
| **Costs and requirements** | Yes. Each building has a cost. Some have rules: a dock must be at the water's edge, there is a torch-post limit (24), and you can't build on your own tile or on unbuildable ground. | Shown in the palette, with what is missing. The rule text is the game's own (`_build_problem`). |
| **Build menu** | Yes. Two key-driven pages (1–0, −, =, Tab) with a ghost preview shown as a line of text. | A **build palette** with groups, cards, icons and costs. Keys, Tab, the ghost, click or E to build, X and B all work unchanged. |
| **Recruitment** | Yes, at the barracks. Four soldier types, Recruit 1 and Recruit 5, one centurion per barracks, and room for 10 soldiers per barracks. | A **barracks screen** with a card per soldier type. It sends the same actions to the same function as before. |
| **Selected-soldier panel** | **No.** Selection only showed a toast and green rings. | A **selection panel**, using only the soldier's own values. |
| **Soldier XP or levels** | **No.** There are only **ranks by kills** (Recruit 0, Veteran 3, Elite 8, Hero 15). | Rank, kills and the next rank are shown. No XP or levels are invented. |
| **Soldier equipment** | Fixed by type: the kit `soldier.gd` builds on the model. There is no per-soldier gear. | The kit is listed by type (for example, legionary: helmet, scutum, pilum). |
| **Recruitment queue or training time** | **No.** Recruits appear at once. | Not shown. |

---

## What was implemented

All four parts use one shared drawing base, `hud_draw.gd`. It provides:

- the leather-and-iron frame;
- cost chips: an item's icon and amount, in red where you carry too few;
- key badges;
- buttons with tooltips.

Drawing is queued and flushed in passes, as in the 8B/8C screens: plain rectangles first, then every icon from the one atlas, then text grouped by font and then by size. This keeps each view to a handful of draw calls.

A view only redraws when its data changes. `show_model()` compares the new model with the last one, so nothing redraws per frame.

### Part 1: building card (`hud_building.gd`)

![Building card, before and after](perf/management/compare_card_barracks.jpg)

The card shows:

- the building's picture, name and group (Walls, Camp, Army, Workshops, Treasure, Defences, Village);
- **health as a bar**, with `hp / max` and a condition: Sound, Damaged or Badly damaged;
- **what it is doing**, using only existing values:

  | Building | Shown |
  |---|---|
  | Chest | What is stored |
  | Vault | Gold inside, and the purge threshold (50) |
  | Barracks | Army / capacity, and how many each barracks houses |
  | Field | A wheat-growth bar ("Wheat 46% grown" or "Ripe: harvest it"), and the winter note |
  | Cottage | Settlers |
  | Tent | Whether you wake here |
  | Tower, trap, oil gate | Damage and rate, from `Structure` constants |
  | Every building | Its own description |

- **E**: the action E already did there ("Open", "Recruit", "Harvest", "Use", "Village", "Boats", "Sleep" or "Rest", or "Repair" when damaged). Its tooltip is the old hint, including the repair cost. It calls `_use_building(b)`.
- **X Take down**: calls `_ask_demolish()`, which asks first. Its tooltip gives the refund from `_refund(b)`. It is hidden on the vault during a purge, matching the game's own rule.

![Field and damaged wall](perf/management/compare_card_field.jpg)
![Damaged wall](perf/management/compare_card_wall.jpg)

### Part 2: build palette (`hud_build.gd`)

![Build palette, before and after](perf/management/compare_build_page1.jpg)

- **Groups:** the same two pages in the same order, grouped by what the buildings already were.
  - Page 1: **Walls** (wooden wall, stone wall, gate), **Camp** (torch post, chest, tent), **Army** (barracks), **Workshops** (workbench, forge, smokehouse, dock), **Treasure** (vault).
  - Page 2: **Defences** (archer tower, spike trap, oil gate), **Village** (field, cottage).
- **Cards:** each card has its number key, a new icon, the name and the cost.
  - **Unavailable** cards are dimmed with a red corner mark. Their tooltip says what is missing ("Needs 11 more wood, 8 more stone.") or the torch-post limit.
- **The chosen building's strip:**
  - health, what it blocks ("Blocks everyone", "Stops wolves; your people pass", "Can be walked over");
  - its cost against what you carry, and its description;
  - on the right, the game's own status text from `_build_action_text`:
    - in green: "Click or E to build · X take down · B done";
    - in red: problems such as "You can't build there.", "A dock must be at the water's edge." or "Needs …";
    - in gold: "X: take down this … (get back …)" when a building stands there.
- **Page tabs and Done:** they do exactly what Tab and B do. Clicking a card does what its number key does.
- **Placement:** the palette sits at the **bottom left**, clear of the controls help panel at the right. It takes the hotbar's place while you build (the number keys pick buildings in build mode anyway), and the hotbar comes back when you leave.
- **Unchanged:** the ghost, placement, costs, refunds and all keys.
- **A click on the palette never places a building.** Godot's GUI takes the click before `_unhandled_input`, and this is checked with real input.

![Short of materials](perf/management/compare_build_short.jpg)
![Page 2](perf/management/compare_build_page2.jpg)

### Part 3: barracks screen (`hud_army.gd`)

![Barracks, before and after](perf/management/compare_barracks.jpg)

- **Your legion:** army against capacity as a bar, the number of barracks, how many each houses, the idle soldiers, and **what you carry** of the six recruiting materials.
- **A card per soldier type** (legionary, archer, cavalry, centurion):
  - icon, how many you have, and its description;
  - **Health, Damage, Reach, Speed and "Strikes every"**, read from `Soldier.KINDS`;
  - its cost (red where short) and its rule ("One per barracks: 0 / 2" for the centurion);
  - a status line: "Ready to recruit", or why not ("No room: build another barracks.", "One centurion per barracks.", "Needs 4 more hide.");
  - Recruit 1 and Recruit 5, enabled exactly as before.
- **Below the cards:**
  - **Work:** add or call back woodcutters, quarrymen and farmers;
  - **Most decorated:** the top six by kills;
  - **Ranks:** the four ranks and their kill thresholds.
- **Same actions as the old list:**
  - The buttons send the list's own actions (`recruit:<kind>:<n>`, `job:<job>:±1`) to the same `_on_barracks_action`. That function calls `_recruit`, which pays, spawns and toasts as before.
  - The smoke test checks that the set of enabled actions is **identical** to the old list's.
- **No new soldier types or mechanics.**

### Part 4: selection panel (`hud_soldiers.gd`)

![One soldier selected](perf/management/compare_select_one.jpg)
![Many soldiers selected](perf/management/compare_select_many.jpg)

- **Placement:** at the left, under the status strip. It is 270 px wide and doesn't cover the field.
- **One soldier:**
  - name, rank and kind ("Veteran legionary"), and health (`hp / max_hp()`, where max includes the rank bonus);
  - kills and the next rank ("4 · Elite at 8");
  - damage (`damage()`, with "+1, a centurion is near" when `inspired`);
  - reach and speed;
  - orders ("Following you", "Guarding", "Holding where sent", "Working: woodcutter");
  - formation, and the kit his type carries.
- **Several soldiers:**
  - the count per type, total health and the number wounded;
  - orders with counts;
  - the first six by name with health bars, then "and N more".
- **Buttons:** **Deselect (Esc)** calls `_set_selection([])` and **Formation (Z)** calls `_cycle_formation()`.
- **Refresh:** it updates when the selection changes, and otherwise **four times a second** while soldiers are selected. Because it redraws only when a value changes, the redraw count stays at 0 when nothing happens.

### Icons

There are 21 new original SVG icons in the shared atlas (`hud_icons.gd`): one per building (`b_<kind>`) and one per soldier type (`u_<kind>`). The atlas grows automatically from 40 to 61 icons, which takes it from 512×320 to 512×512 pixels.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/hud_draw.gd` | **New.** Shared drawing base: frame, bars, cost chips, buttons, key badges, queued passes, hit regions, tooltips. |
| `game/scripts/hud_build.gd` | **New.** Build palette. |
| `game/scripts/hud_building.gd` | **New.** Building card. |
| `game/scripts/hud_army.gd` | **New.** Barracks screen. |
| `game/scripts/hud_soldiers.gd` | **New.** Selection panel. |
| `game/scripts/hud_icons.gd` | 17 building and 4 soldier icons. |
| `game/scripts/hud.gd` | The `managementUI` switch. `show_build_palette` / `hide_build_palette`, `show_building_card`, `show_selection`, `show_army`. The toasts sit above whatever is at the bottom. The barracks screen joins `is_inventory_open`, `close_inventory`, `_hide_screens` and `inventory_actions`. |
| `game/scripts/main.gd` | Models built from existing data: `_build_palette_model`, `_building_card_model`, `_barracks_model`, `_selection_model`, `_orders_text`. Handlers that only call existing functions: `_on_build_palette`, `_on_building_card`, `_on_selection_panel`. Calls into these from `_update_build_preview`, `_set_build_mode`, `_update_hint`, `_open_barracks`, `_set_selection` and `_process` (a 0.25 s selection refresh). |
| `game/tools/management_shots.gd` | **New.** Screenshots at four sizes, layout, draw calls, redraws, and a real-input test. |
| `game/tools/smoke_test.gd` | 8D checks. |
| `perf/run_management_test.cjs` | **New.** Browser test. |
| `perf/management/` | Screenshots, comparisons, measurements, smoke results, browser results. |

**Gameplay is untouched.** There are no changes to:

- costs, health, damage, recruitment, AI, combat, movement or spawning;
- saves, networking, the backend or world generation.

`structure.gd`, `soldier.gd`, `world.gd`, `save_game.gd` and `api.gd` are unchanged: `git diff 3d1f8c2 -- game/scripts/structure.gd game/scripts/soldier.gd game/scripts/world.gd` is empty. Every button calls a function the game already had.

---

## Test results

### Smoke test

**8D checks, default mode** (`perf/management/smoke-default.txt`):

- **Build palette:** every card has its building's cost and its can/can't-afford state. Cards, tabs and Done pick, turn and leave exactly as the keys do. Nothing is built or paid. ✔
- **Barracks screen:** four soldier cards with their own numbers and costs, and **exactly the old list's actions**. ✔
- **Building card:** its name, health and max health are the building's, and its E button opens the barracks as E does. ✔
- **Selection panel:** one soldier's name, rank, damage and health; a group's count; Deselect clears it; the soldiers themselves untouched. ✔
- **No game state changes:** the screens change nothing (the random-number state, buildings and items are all identical). ✔

**`--managementUI=0`** (`perf/management/smoke-classic.txt`): build mode is the line of text, the barracks is the list, and there is no selection panel, all as before. ✔

**Totals:**

| Run | Passed | Failed |
|---|---|---|
| Default | 368 | 3 |
| `--managementUI=0` | 367 | 3 |
| **Base commit `3d1f8c2`, unchanged `main`** | 363 | **the same 3** |

The three failures are all grass checks:

- "grass clumps are the same as before in spring / autumn";
- "building on grass clears it…".

**They fail identically on the untouched base commit** (`perf/management/smoke-base-3d1f8c2.txt`), so this phase didn't cause them. Their counts match (5566 of 5566), so the difference is in the exact per-clump records, in code this phase never touches. They passed in the 8C report, so something in this environment has changed since then. See Known issues.

### Real input (`management_shots.gd`, `MANAGE_INPUT`)

These checks use mouse clicks and key presses sent through Godot's input. **All 17 pass**:

| Check | Result |
|---|---|
| A card click picks the building | ✔ |
| A tab click turns the page | ✔ |
| A click on the palette builds nothing | ✔ |
| Number key 3 still picks | ✔ |
| The Tab key still turns the page | ✔ |
| Done leaves build mode | ✔ |
| The hotbar comes back | ✔ |
| The card shows | ✔ |
| The card's E opens the barracks | ✔ |
| Recruit 1 recruits one legionary and takes 3 wood | ✔ |
| The screen refreshes | ✔ |
| The card's Repair repairs | ✔ |
| Take down asks first | ✔ |
| The building is kept after "Keep it" | ✔ |
| The selection panel shows | ✔ |
| Formation cycles | ✔ |
| Deselect clears | ✔ |

### Layout (`perf/management/after.txt`)

The sizes tested are 1920×1080, 1280×720, 1024×768 and 1440×900, which are virtual 1280×720, 1280×960 and 1280×800.

All 9 moments at every size are fully on screen, and **none overlaps** the status strip, minimap, hotbar, help panel, toasts or hint (**36 of 36**). The modal barracks screen is excluded from the overlap check, since it covers the game by design.

### Browser (Chromium, WebGL 2, software renderer: llvmpipe, not a GPU)

`perf/run_management_test.cjs` on the web export (`?perf=1`):

- it starts the game, presses B, then Tab, clicks the first card, resizes through 1920×1080, 1600×900, 1366×768, 1280×720, 1024×768, 1440×900 and 1680×1050, and presses B to leave;
- **0 console errors** with the new UI, and **0** with `?managementUI=0`;
- the palette rendered, the click picked the card, and every size laid out as it does natively (`perf/management/browser-new-*.jpg`, `browser-old-*.jpg`).

**What wasn't tested in the browser:** a new game has no barracks, soldiers or resources, and the browser test has no way to give them. So the building card, barracks screen and selection panel were tested natively only, with the same renderer (Compatibility) and the same scripts.

---

## Performance and memory

All figures are from the **software renderer** (llvmpipe), not a GPU.

### Draw calls

Each new view was measured by showing it and hiding it with the game paused behind, using the median of three. The numbers come from `MANAGE_PERF` at 1280×720.

| View | Draw calls |
|---|---|
| Build palette | ~1 |
| Building card | ~1–2 |
| Selection panel (one / many) | ~0–1 |
| Barracks screen | **6** |

For comparison, the 8C-styled barracks list measured 46 by the same method in the 8C report.

The barracks screen first measured 83, because text in four sizes alternated between font-cache pages. Drawing the text one size at a time brought it to 6.

Whole-frame draw calls for each moment, before and after, are within the run-to-run noise of about ±10. For example:

| Moment | Before | After |
|---|---|---|
| Build page 1 | 540 | 535 |
| Barracks | 568 | 538 |
| Select one | 534 | 543 |

**Browser, build mode:** 349 draw calls against 346 before.

### Per-frame work

- **Redraws while nothing changes, over 60 frames:**

  | View | Redraws |
  |---|---|
  | Palette | 0 |
  | Building card | 0 |
  | Selection panel | 0 |
  | Barracks screen | 1 (the mouse moving onto a button) |
  | Growing field's card | 5 (the wheat-growth value changing) |

- The selection model is rebuilt four times a second, only while soldiers are selected.
- The palette and card models are small dictionaries, rebuilt where the old hint text was already built each frame.

### Memory and download

- **Icon atlas:** 512×320 becomes 512×512 RGBA with mipmaps, **about +0.5 MB** of texture.
- **Browser video memory** (from the overlay): 58.1 MB against 57.8 MB before.
- **Browser JS heap** (`browser-*.json`): 119.6 MB to 159.6 MB over the run with the new UI, against 115.4 MB to 140.7 MB without. This is too noisy to show an effect: the engine's own memory is in the wasm heap, and the JS heap grows with garbage between collections.
- **Download:** `index.pck` gzipped is 9,161,415 B, about **+40 KB** against 8C. This is scripts and the icon SVGs only, with no new image files.

---

## Before and after

Side-by-side images at 1280×720 are in `perf/management/compare_*.jpg`:

- `build_page1`, `build_page2`, `build_short`;
- `card_barracks`, `card_field`, `card_wall`;
- `barracks`, `select_one`, `select_many`.

Every moment is also there alone, after at four sizes (`after_*`) and before at two (`before_*`).

---

## Known issues

- **Grass smoke checks:** the three grass checks fail in this environment **on the unchanged base commit too**. They need looking into separately, because they passed when 8C was reported.
- **Which building gets the card:** the card is for the nearest building, the same rule the E key and the old hint use. In a dense village, standing between buildings shows the nearest one, which may not be the one you meant. There is no click-to-select for buildings, because the game has none.
- **Construction progress and upgrades:** not shown, because the game has neither (buildings are instant).
- **The hotbar during build mode:** it is hidden while the palette is open, since the number keys pick buildings in build mode. It comes back on leaving.
- **The selection panel and box-selecting:** the panel takes mouse clicks over its own area. A drag-select starting on the panel won't begin there.
- **The barracks screen's size:** it is a fixed 900×590 virtual pixels. It fits at every tested size; the smallest virtual height is 720.

---

## How to compare

- **Browser:** add `?managementUI=0` to the URL.
- **Native:** pass `--managementUI=0` after `--`.
- **Screenshot tool:**

```bash
xvfb-run -a -s "-screen 0 1920x1200x24" godot --path last-light/game --rendering-driver opengl3 --script res://tools/management_shots.gd -- [--managementUI=0]
```
