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

FEATURES_PENDING

---

## 3. Screenshots

SCREENSHOTS_PENDING

---

## 4. Tests and results

TESTS_PENDING

---

## 5. Performance, before and after

PERF_PENDING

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

PRESERVED_PENDING

---

## 8. Known issues and limitations

LIMITATIONS_PENDING
