# Shared scatter batches for roadside details, rocks and plants

Branch `claude/scatter-batch`, built on `claude/forest-floor-5d2` (Phase 5D.2, not yet merged when this was done). The branch has not been merged and there is no pull request; it is waiting for review.

**You asked** to merge the roadside details (5C.4), decorative rocks (5D.1) and ground vegetation (5D.2) into shared batches, to cut the draw calls those phases added.

**Result in short:**
- **Batching works:** the same places, sizes, colours and seasons, with up to 18 per-kind MultiMeshes per map section collapsed into at most 6.
- **On the software renderer it costs more than it saves:** about 7% fewer draw calls, but about 13% more triangle work and about 6% slower frames (median).
- **So it's in the game but switched off by default**, with **`?scatterBatch=1`** to turn it on for a real-GPU test. With it off, the game is exactly as in 5D.2.

## 1. How it works

Before this, every scatter kind was drawn as its own MultiMesh in each prop chunk:
- 9 roadside kinds;
- 7 rock kinds;
- 2 plant kinds.

Each of those is a draw call, plus a shadow draw for the ones that cast shadows.

With batching on:
- **The batch mesh:** each batch has one mesh holding the shapes of all its kinds (`world.gd` `_build_scatter_batches`). Every vertex is tagged with its kind's slot.
  - **Details and plants:** the slot goes in `UV2.y` as part + 8 × slot. They use the props' shared rigid and leaf materials, one surface each.
  - **Rocks:** the slot goes in `UV2.y` as 8 × slot. They use the shared rock material.
- **Instances:** every instance carries its own slot.
  - **Details and plants:** in `INSTANCE_CUSTOM.z`. Value 1 still means "bare branches" for oaks; slots start at 2.
  - **Rocks:** in the instance colour's alpha, which the rock shader didn't use.
- **Shaders:** the vertex shaders (`props.gdshaderinc`, `prop_rigid`, `prop_leaves`, `prop_rock`) drop every vertex that isn't the instance's own kind, the same way bare oaks drop their leaves.
- **Per section:** each prop chunk then draws one MultiMesh per batch present instead of one per kind.

**Ordinary props are unaffected:** trees, bushes, harvestable rocks and the like have slot 0.

**The catch:** every instance still runs the vertex shader over all the shapes in its batch, even though only its own are kept.
- **First attempt, 3 batches:** details and plants together, small stones, and boulders with formations. Every pebble and flower processed all eleven detail and plant shapes, and every boulder processed the 1,280-triangle formations.
  - Draw calls fell 10–17%.
  - Triangle work doubled.
  - Frames were 10–50% slower.
  - Data: `perf/scatter_batch/web-first-grouping.json`.
- **Final, 6 batches of similar-sized kinds**, with the plentiful small kinds kept apart from the big ones:

| Batch | Kinds | Draw distance | Shadows |
|---|---|---|---|
| `sc_plants` | ferns, ground cover | 50 m | no |
| `sc_flowers` | flowers | 80 m | yes |
| `sc_details` | pebbles, small rocks, twigs, logs, posts, cairns, stonework, signposts | full | yes |
| `sc_stones` | stone scatters, single stones | 70 m | no |
| `sc_boulders` | both boulder shapes (decorative and the redrawn harvestable rocks) | full | yes |
| `sc_formations` | formations, outcrops | full | yes |

Near the start this draws 187 batches in place of 319 per-kind MultiMeshes.

## 2. Measurements

> **Software renderer.** Chromium + ANGLE on Mesa llvmpipe, a CPU rasteriser, at 1280×720. **These are not real-GPU numbers, and no real or integrated GPU was available.** Frame times vary ±10% between runs.

The browser build was run with `?bench=1&perf=1&roadbench=1&rockbench=1&vegbench=1`: 33 scenes, each once per-kind (`web-old.json`) and once batched (`web-new.json`), back to back.

**Median change across the 33 scenes:**

| Measure | First grouping (3 batches) | Final grouping (6 batches) |
|---|---|---|
| Draw calls | about −13% | **−7.4%** (−4% to −11%) |
| Triangles (including dropped vertices) | about +90% | **+12.6%** |
| Frame time p50 | about +20% | **+6.1%** (−20% to +27%, within noise in many scenes) |
| Video memory | +0.5 MB | +0.5 MB (the batch meshes) |
| Download (gzipped) | | +4.7 KB |

**Selected scenes** (per-kind → batched):

| Scene | Draw calls | p50 ms |
|---|---|---|
| Open field | 438 → 421 | 711 → 708 |
| Village + 30 soldiers | 789 → 742 | 865 → 872 |
| Road junction | 582 → 524 | 908 → 1041 |
| Cliffs | 615 → 546 | 980 → 959 |
| Rocky ground (formation) | 518 → 470 | 798 → 910 |
| Dense forest (rocks bench) | 493 → 445 | 1180 → 948 |
| Village outskirts | 863 → 792 | 1002 → 1270 |

**Reading it:** llvmpipe runs vertex shaders on the CPU, so the vertices that batching processes and then drops cost about as much as real ones, while a draw call is cheap there. On real GPUs it's usually the other way round: draw calls are the expensive part, especially in WebGL, and a few hundred extra dropped vertices per instance are nearly free. **So the software renderer can't tell us whether batching is worth it.** That's why it's off by default and available with one URL switch.

## 3. Regression tests

`tools/smoke_test.gd`:

| Run | Result |
|---|---|
| Default (batching off) | **349 ok, 0 FAIL**: "by default (no --scatterBatch=1): one MultiMesh per kind (319)" |
| `--scatterBatch=1` | **349 ok, 0 FAIL**: "details, rocks and plants are drawn in shared batches: 187 batches, at most 6 per chunk, 2484 instances, no per-kind MultiMeshes" |

**Unchanged in both:**
- the terrain mesh hash and the walk/sail hash;
- all detail, rock and plant checks (positions, determinism, exclusions);
- seasons, saves and the rest.

**Visual check:** rocks renders with and without batching are identical. The only pixel differences are frame-to-frame motion such as grass sway and water.

## 4. Files

| File | Change |
|---|---|
| `game/scripts/world.gd` | `scatter_batch` (default off), `SCATTER_BATCHES`, `_build_scatter_batches()`, batched drawing in `_build_prop_chunk()` |
| `game/scripts/main.gd` | `?scatterBatch=1` / `--scatterBatch=1` |
| `game/shaders/props.gdshaderinc` | `prop_slot()` and `prop_other_slot()`; `prop_hidden()` reads custom.z = 1 only as "bare branches" |
| `game/shaders/prop_rigid.gdshader`, `prop_leaves.gdshader` | Decode the slot, drop other kinds' vertices |
| `game/shaders/prop_rock.gdshader` | The same, with the instance's slot in the colour's alpha |
| `game/tools/smoke_test.gd` | Batching checks for both modes |
| `perf/scatter_batch/*` | Browser benchmark results (both groupings) |

## 5. Recommendation

1. **Measure on a real GPU:** open the game on an integrated GPU (a typical laptop) and a phone, with and without `?scatterBatch=1`, using `?bench=1&perf=1&roadbench=1&rockbench=1&vegbench=1`. If batching is faster there, which is likely, make it the default by changing one line (`var scatter_batch := true`).
2. **Cut draw calls without the vertex cost:**
   - **Bigger regions for scatter:** draw the scatter per group of 2×2 or 4×4 prop chunks instead of per chunk. That's still one MultiMesh per kind, but 4–16 times fewer of them, with no wasted vertices.
   - **Trim kinds:** fewer kinds (merge similar shapes such as the two boulders or the two outcrops, varied by scale and turn) would also help on every renderer.
