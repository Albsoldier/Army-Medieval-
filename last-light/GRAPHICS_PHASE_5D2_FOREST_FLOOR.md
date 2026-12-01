# Phase 5D.2: forest floor and ground vegetation

Branch `claude/forest-floor-5d2`, from `main` at `d943d0c`. All Phase 5 work up to 5D.1 is merged (#46–#52); 5B.4, 5B.5 and 5C.3 were skipped at your request. The branch has not been merged and there is no pull request; it is waiting for review.

**In short:**
- **The forest floor:** no longer one even green. It shows patches of brown needle litter, leaf litter, moss cushions, forest grass and damp soil, with thinner grass so they show through. In autumn the leaf litter spreads and turns orange.
- **Ground vegetation:** about 12,000 low plants are added across the island, by environment:
  - **Dense forest:** ferns, moss and low leafy plants, twigs and a few stones.
  - **Open woodland:** wildflowers, small shrubs and some ferns.
  - **Open grass:** scattered flowers and shrubs.
  - **Rock:** sparse moss and stones.
  - **The village:** much less of everything.
- **Seasons:**
  - **Summer:** richer green ground cover.
  - **Autumn:** bracken turns gold and brown, and most flowers are over.
  - **Winter:** low plants are flattened and frosted, half under the snow.
  - **Spring:** fresh green, with the flowers back.

How it's built:
- **Placement:** deterministic from the seed, nothing saved, no gameplay.
- **Drawing:** the plants are drawn with the existing prop system and its two shared materials, with no textures and no alpha.
- **Comparison mode:** `?forestFloor=0` gives exactly the 5D.1 look.

## 1. Audit

| Part | Before 5D.2 |
|---|---|
| Grass | Clumps around the player (MultiMesh, `grass.gdshader`): 3 per grass tile, 1 per forest tile; none on roads and paths, thinned beside forest trails (5C.4) |
| Forest floor | `terrain_detail.gdshader` (5A): the forest-floor texture layer (Poly Haven Forest Leaves 02) in a dark green-brown palette, the same everywhere under the trees |
| Trees and bushes | Prop chunks: textured Quaternius pines, oaks and berry bushes (4A) with far models past 40 m; one MultiMesh per kind per chunk; season data per instance |
| Ground details so far | Roadside details (5C.4: flowers, twigs, pebbles…) along roads only; decorative rocks (5D.1) |
| Low plants in the forest | **None.** No ferns, no ground cover, nothing between the trees but grass clumps. |
| Seasons | Grass and leaves tinted by season; berries hidden in winter; snow on the terrain |

The new work reuses all of that:
- **Materials:** the props' two shared materials (`prop_rigid`, `prop_leaves`), their season tints and per-instance data.
- **Drawing:** the prop-chunk MultiMeshes.
- **Placement:** the 5C.4 and 5D.1 placement pattern (decided per tile when a chunk is drawn, not props).
- **Existing kinds:** flowers, twigs, stones and the picked bush are drawn as existing kinds. There's no separate vegetation system.

## 2. What changed

### Plant meshes: `game/scripts/veg_meshes.gd` (new, original work)
They're built in code, in the props' merged format: colour in UV/UV2 and sway in UV2.y. So they draw with the existing leaf material, sway gently in the wind and take the seasons. They're solid low-poly shapes, with no textures and no alpha cut-outs, so **no overdraw**.

| Kind | What | Triangles |
|---|---|---|
| `gv_fern` | Seven arching fronds with a raised midrib, fresh yellow-green | 140 |
| `gv_cover` | Two moss mounds and a small leafy plant | about 70 |

### Reused kinds
These are drawn in the same MultiMesh as the existing kind wherever that kind is already in the chunk:

| Plant | Drawn as |
|---|---|
| Wildflowers | 5C.4 roadside flowers, `rs_flowers` |
| Fallen twigs | `rs_branch` |
| Small stones | 5D.1 `rk_stones` |
| Small shrubs | The picked berry bush (`bush_empty`), drawn at half size |

### Placement: `game/scripts/ground_veg.gd` (new)
Plants are decided tile by tile when a prop chunk is drawn:
- **Inputs:** terrain type, how many trees stand within 2 tiles, a hash of the tile, and a hash of its 4-tile block. The block hash gives patches with gaps, not an even spread.
- **Variation:** scale per tile, random turn, and colour variation from the props' per-instance shade.

| Environment | What grows |
|---|---|
| Dense forest (6+ trees around) | Ferns 42%, moss and low plants 38%, twigs 12%, flowers and stones |
| Open woodland (thin forest, grass at a forest edge) | Flowers, small shrubs, ferns, moss |
| Open grass | Scattered flowers, a few shrubs and moss |
| Rock ground | Sparse moss and stones |
| Sand | A rare shrub |
| Within 40 tiles of the start | 30% of the density; nothing within 8 tiles |

**On this seed:** about 12,000 plants:

| Plant | Count |
|---|---|
| Ground cover | 3,764 |
| Flowers | 3,015 |
| Ferns | about 3,000 before the density was doubled, more now |
| Shrubs | 1,145 |
| Twigs | 864 |
| Stones | 216 |

**Kept clear:** no plant grows on or right beside a road, trail, village path or building, or on the worn edge of the way (within 1 tile of a road or trail edge). Nor on a place to discover, near the start, on water or the water's edge, on a tree, rock or bush, on a roadside detail or on a decorative rock.

**Not props:** never harvested, never blocking, not saved. Building marks the chunk for rebuilding, so plants give way to buildings and come back when they go.

### The forest floor: `game/shaders/terrain_detail.gdshader`, `forest_floor` uniform
Where the terrain is forest floor, it now mixes in noise-driven patches of:
- warm-brown needle litter;
- browner leaf litter, more and oranger in autumn;
- soft green moss, less in autumn;
- paler forest grass;
- darker damp soil.

### Thinner grass on the forest floor: `world.gd` `_grass_row`
About 45% of forest tiles' grass clumps are left out (by tile hash), so the forest floor shows between the trees.

### Seasons (`world.gd` `_prop_instance_params`, chunk drawing)
| Season | Ferns and ground cover | Flowers |
|---|---|---|
| Spring | Fresh green (no tint) | In flower |
| Summer | Richer, deeper green | In flower |
| Autumn | Bracken turns gold or brown; moss and leaves turn olive-brown | 60% are over (heads hidden) |
| Winter | Flattened to 40% height, sunk slightly, frosted white like other winter foliage | Gone (heads hidden) |

Shrubs, twigs and stones follow their existing kinds' seasons.

### Distance and shadows
- **Draw distance:** ferns and ground cover are drawn only within 50 m of the camera (`visibility_range_end`).
- **Shadows:** they cast no shadows.

### Flags and files
| File | Change |
|---|---|
| `game/scripts/veg_meshes.gd` | **New.** Fern and ground-cover meshes. |
| `game/scripts/ground_veg.gd` | **New.** Where plants grow. |
| `game/scripts/world.gd` | `forest_floor_on`, `ground_veg`, `VEG_RANGE`; plant meshes on the shared materials; plants drawn in prop chunks with their own sizes and winter flattening; seasons for the plants; thinner forest grass; chunks rebuilt around building changes; `forest_floor` passed to the terrain |
| `game/shaders/terrain_detail.gdshader` | `forest_floor`: litter, moss, grass and soil patches |
| `game/scripts/main.gd` | `?forestFloor=` / `--forestFloor=` |
| `game/scripts/perf_bench.gd` | `?vegbench=1` scenes, `_find_veg_spots()` (including a forest interior) |
| `game/tools/forest_shots.gd` | **New.** Before/after renders and the plant line-up. |
| `game/tools/smoke_test.gd` | 5D.2 checks; the grass reference follows the forest-grass rule |
| `perf/forest_floor/*` | Screenshots and browser benchmark |

## 3. Assets and licences

**No new assets.**
- **Plants:** made in code (original work). The reused kinds (flowers, twigs, stones, the picked bush) are earlier procedural shapes and the 4A Quaternius bush model (CC0, credited in `game/models/CREDITS.md`).
- **Forest floor:** uses the Phase 5A Poly Haven CC0 textures already credited.

## 4. Screenshots

These are in `perf/forest_floor/`, with **`?forestFloor=0` (5D.1) on the left and 5D.2 on the right**, at the same places. They were rendered at 1280×720 with the Compatibility renderer under Xvfb (llvmpipe).

| Sheet | Rows |
|---|---|
| `lineup.jpg` | The plants: fern, moss with a leafy plant, wildflowers, small shrub, twigs, stones |
| `dense-forest.jpg` | Inside the forest, from knee height under the branches (the litter and moss floor); a forest clearing at eye level; the clearing from the game camera at zoom 0.55 and 1.0 |
| `woodland.jpg` | Open woodland at eye level and from the game camera; the village outskirts; a forest path |
| `rocky-zoom.jpg` | Rock ground at eye level and from the game camera; the forest and woodland at the farthest zoom |
| `seasons-interior.jpg` | Inside the forest in spring, summer, autumn (orange leaf litter) and winter |
| `seasons-woodland.jpg` | Open woodland in spring, summer, autumn (golden bracken, fewer flowers) and winter (flattened, frosted plants) |

**Notes:**
- **Under the canopy:** from the game camera, the ground under thick canopy is mostly hidden by the trees, so the forest floor is shown from inside the forest. That was the earlier phases' limitation too.
- **Darkness:** inside the forest the ground is in deep shadow, so the floor changes are clearest in the brighter patches.

## 5. Performance

> **Software renderer.** All frame times are from **Chromium + ANGLE on Mesa llvmpipe**, a CPU rasteriser, at 1280×720. **These are not real-GPU numbers, and no real or integrated GPU was available.** Frame times vary ±10% between runs. Draw calls, triangles and memory are exact.

The browser build was run with `?bench=1&perf=1&vegbench=1`, once with `&forestFloor=0` (5D.1) and once without, back to back. Data: `perf/forest_floor/web-old.json` and `web-new.json`.

| Scene | Draw calls (old → new) | Triangles (old → new) | p50 ms (old → new) | p95 ms (old → new) |
|---|---|---|---|---|
| Dense forest | 376 → 490 | 2.44 M → 2.55 M | 971 → 968 | 1369 → 1509 |
| Inside the forest | 509 → 566 | 2.34 M → 2.38 M | 825 → 827 | 928 → 906 |
| Open woodland | 638 → 692 | 2.24 M → 2.28 M | 821 → 854 | 914 → 959 |
| Forest path | 434 → 530 | 2.07 M → 2.27 M | 774 → 761 | 994 → 960 |
| Village outskirts | 777 → 845 | 2.67 M → 2.69 M | 949 → 987 | 1335 → 1354 |
| Rocky ground | 433 → 526 | 2.25 M → 2.34 M | 759 → 796 | 1192 → 1066 |
| Winter forest | 364 → 469 | 2.34 M → 2.45 M | 646 → 665 | 1022 → 1023 |
| Village + 30 soldiers | 722 → 773 | 2.32 M → 2.35 M | 782 → 789 | 954 → 857 |

**Default scenes:**

| Scene | Draw calls (old → new) | p50 ms (old → new) |
|---|---|---|
| Open field | 344 → 438 | 669 → 692 |
| Forest | 375 → 484 | 905 → 947 |
| Area transitions | 353 → 418 | 810 → 851 |

**Memory, size and loading:**

| Measure | `?forestFloor=0` | 5D.2 | Change |
|---|---|---|---|
| Draw calls | | | **+50 to +115** (+7% to +30%). This is the main cost: ferns and ground cover are two new kinds per prop chunk within 50 m, and the reused kinds now appear in more chunks |
| Triangles | | | **+1% to +10%** |
| Texture memory | 16.5–17.9 MB | 16.5–17.9 MB | **identical** (no textures) |
| Video memory | | | +0.1 MB |
| `index.pck` raw | 10,051,952 B (`main`) | 10,064,176 B | **+12.2 KB** |
| `index.pck` gzipped | 8,202,061 B | 8,211,485 B | **+9.4 KB** |
| Plant meshes at load | | | under a few ms (two small meshes) |
| Plant placement | | | per prop chunk as it's built: about 15 µs per tile natively (most tiles exit early); about 4 ms per chunk |
| Browser load to first frame | 18.0 s | 14.6 s | run-to-run variation |

**Reading it:**
- **Frame time:** p50 changes are −2% to +5%, mostly within this renderer's noise.
- **Draw calls:** the real cost, especially in open fields (+27%), where small numbers of plants now appear in many chunks.
- **Fix:** §8's first recommendation, one shared scatter MultiMesh per chunk, would bring this back to about +2 draw calls per chunk.
- **Real GPUs:** a real-GPU check on integrated graphics is advised before adding more ground cover.

## 6. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5D.2) | **348 ok, 0 FAIL — "Smoke test passed."** |
| `--forestFloor=0` | **346 ok, 0 FAIL — passed** (grass counts exactly as 5D.1: 5,920 clumps) |

New checks:
- **Deterministic and clear:** ground vegetation is the same every time, in 6 kinds, 2,841 within 120 tiles of the start, and none is on a road, path, building, place, prop, detail, rock or water (0 bad).
- **Drawing:** ground vegetation is drawn with the props (1,653 near the start), on the props' shared leaf material.
- **Terrain:** the terrain draws the forest floor.
- **Off:** with `--forestFloor=0` there's no ground vegetation and a plain forest floor.

Updated check:
- **Grass reference:** "grass clumps are the same as before" now follows the forest-grass rule (5,566 clumps, 354 fewer than 5D.1).

| Item | Result |
|---|---|
| Existing trees unchanged | **Yes.** Tree placement and props are untouched: "every tree, rock and bush within view distance is drawn (4666 of 4666)" passes. |
| Terrain geometry unchanged | **Yes.** The terrain mesh hash is `1279805263`. |
| Collision unchanged | **Yes.** The walk/sail hash is `4209641608`, identical to 5D.1; plants are not props and don't block. |
| Road and path positions unchanged; paths not covered | **Yes.** The road checks pass, and plants keep off roads, trails, paths and the worn edge of the way. |
| Building placement unchanged | **Yes.** `can_build` is untouched, and plants give way to buildings. |
| Deterministic | **Yes** (checked above) |
| Seasons | Season checks pass; the four seasons are rendered in the season sheets |
| Save/load | **Yes.** Nothing new is saved, and the save and reload checks pass. |
| Multiplayer | No networking, Worker or Turso code was touched; everything comes from the seed. Not run live: there's no harness. |
| Comparison modes | `?forestFloor=0`, `?rocks=0`, `?roadside=0`, `?roads=0` and the rest are still read |

## 7. Known limitations

1. **Draw calls:** +7% to +30%, the main cost (§5).
2. **Under thick canopy** the new floor is mostly hidden from the game camera; it shows inside the forest, in clearings and at forest edges.
3. **The game's seasons have no "early spring":** plants switch with the season, with no gradual return. The brief's "gradual return of ground vegetation" isn't modelled.
4. **Winter plants:** they're flattened and frosted, not buried. Very short plants can still show a sliver above the snow.
5. **Shrubs are the picked berry bush scaled down,** so they share its shape.
6. **Software-renderer numbers only.**

## 8. Recommendation: Phase 5D.3, environmental props and ruins

1. **First, one scatter MultiMesh per chunk:**
   - **Merge:** combine roadside details (5C.4), rocks (5D.1) and ground vegetation (5D.2) into a single merged mesh per chunk, selecting each instance's shape in the vertex shader. That cuts the draw-call cost of all three phases to about 2 per chunk (leaves and rigid).
   - **Before new props:** do this before adding more props, so ruins don't pay the same price.
2. **Ruins near places to discover:**
   - **What:** crumbling walls, fallen columns and overgrown foundations around the existing ruins, shrines and camps.
   - **How:** use the CC0 Quaternius MegaKit stone pieces already in the game (5C/village), placed deterministically around each place's cell, and kept visual only. The places themselves keep their gameplay.
3. **Scattered remnants:** boundary stones, old wells, broken carts and abandoned fences, sparse and along roads and old field edges, deterministic from the seed.
4. **Overgrowth:** ivy and moss on ruin stones, reusing 5D.1's moss in `prop_rock.gdshader`.
5. **Real-GPU check:** measure the scatter cost on integrated graphics first.

## How to compare

- In the browser: `?forestFloor=0` for the 5D.1 look. The default is 5D.2.
- Native:

```bash
godot --path last-light/game -- --forestFloor=0
```

- Screenshots, rendered once with the flag and once without:

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/forest_shots.gd -- --forestFloor=0
```

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/forest_shots.gd
```
