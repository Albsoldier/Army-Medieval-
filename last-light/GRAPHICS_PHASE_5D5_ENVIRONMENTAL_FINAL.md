# Phase 5D.5: environmental polish and optimisation

Branch `claude/env-final-5d5`, from `main` at `e39f3a8`. Phases 5A through 5D.3 and the optional scatter batching are all merged (#46–#54). Phases 5B.4, 5B.5, 5C.3 (bridges) and 5D.4 (wildlife) were skipped at your request. **No animals, wildlife or bridges were added.** The branch has not been merged and there is no pull request; it is waiting for review.

**In short:** a measured optimisation pass plus one visual fix, keeping every approved look.

| Change | Result |
|---|---|
| Small scatter objects cast no shadows and have a draw distance | **−11.8% draw calls** (median of 47 scenes) |
| Placement answers remembered while map sections are built | **−34% time** to build the sections around the start |
| Large objects sit down to the lowest ground under them | No floating downhill edges on slopes |

Overall:
- **Rendering:** median triangles −2.1%, frame time p50 −1.9% and CPU time −3.7% on the software renderer.
- **Unchanged:** memory and the island itself.
- **Comparison mode:** `?envPolish=0` gives the previous behaviour.

## 1. Audit

I measured everything drawn by the 25 prop chunks around the start: nodes, instances, triangles, shadow casters and draw distance per kind (a throwaway audit script).

| Finding | Detail | Action |
|---|---|---|
| Trees and bushes are most of the triangles | Pines 3.6 M, oaks 3.5 M, bushes 0.7 M triangles in view, already with far models past 40 m and cheap shadow proxies (4A) | **Left as is.** They're approved and already optimised. |
| Small scatter casts shadows | Flowers (25 chunks), twigs (21), pebbles, posts, cairns, debris, campfire remains, timber and fragments: about 100 shadow-casting MultiMeshes near the start, for objects lower than the grass | **Fixed:** no shadows |
| Small scatter drawn to the full prop distance | The same kinds plus small stones had no draw distance, or a long one | **Fixed:** drawn to 50–90 m |
| Section build repeats work | About 20–35 ms per 16-tile section. The roadside, rock, plant and prop systems each ask the others about the same tiles while keeping clear of each other. | **Fixed:** answers remembered per tile |
| Large objects on slopes | Ruins, wells, carts, outcrops, formations and boulders were placed at the height of their centre, so on a slope the downhill side could float a little | **Fixed:** sunk to the lowest ground under the footprint |
| Materials | Props, rocks, plants and ruins already share a handful of materials (rigid, leaves, rock, wood, nature textures). No duplicates found. | None needed |
| Textures | 16.5–18 MB in use, all shared arrays or atlases. Nothing unused found. | None needed |
| Scatter batching | Still off by default, pending a real-GPU test (see `GRAPHICS_SCATTER_BATCHING.md`) | Unchanged |
| Visual consistency | Palettes, roughness and seasons are consistent across terrain, water, roads, rocks, plants and props. All 5A–5D.3 systems share the same colour logic and season data. Roads stay readable in every season. | No redesign needed |

## 2. What changed

### Small scatter: no shadows, set draw distances (`world.gd` `SMALL_SCATTER`)
| Kinds | Drawn to |
|---|---|
| Ferns, ground cover | 50 m |
| Twigs, pebbles, debris, small stones | 70 m |
| Flowers, small roadside rocks, logs, campfire remains | 80 m |
| Posts, cairns, timber, fragments | 90 m |

- **Shadows:** none of these cast shadows. They're low enough that their shadows were barely visible, and each one was a separate shadow-pass draw.
- **Still cast shadows:** boulders, formations, outcrops, walls, foundations, arches, wells, carts, fences, signposts, barrels and every tree, bush and building.
- **With `?scatterBatch=1`:** the shared batches keep their own settings.

### Placement answers remembered (`world.gd` `_scatter_memo`)
- **What changed:** `roadside.kind_at`, `rock_scatter.kind_at`, `ground_veg.at` and `env_props.kind_at` now remember each tile's answer while prop chunks are built. The old code is kept as `_kind_at_raw` / `_at_raw` and is what fills the memory.
- **When the memory is cleared:** whenever anything on the ground changes (a building placed or removed, a tree felled, a village path rebuilt, a game loaded, a new world), and when it passes 250,000 tiles.
- **Correctness:** the smoke test checks that the remembered answers match fresh ones.
- **Result:** building the 25 sections around the start from scratch takes **586 ms instead of 889 ms (−34%)**, measured natively with an empty memory. That's smoother streaming as you travel.

### Large objects grounded on slopes (`world.gd` `FOOTPRINT`)
Walls, foundations, the watch post, arches, wells, carts, timber, fences, formations, outcrops and boulders now sit at the lowest ground under four points around their footprint. On a slope the uphill side is buried slightly instead of the downhill side floating. Their position, turn and size are otherwise unchanged.

### Flags and files
| File | Change |
|---|---|
| `game/scripts/world.gd` | `env_polish`, `SMALL_SCATTER`, `FOOTPRINT`, `_scatter_memo` (and where it's cleared); small-scatter shadows and distance; grounding on slopes |
| `game/scripts/roadside.gd`, `rock_scatter.gd`, `ground_veg.gd`, `env_props.gd` | A remembering wrapper around each placement function (the logic itself is unchanged) |
| `game/scripts/main.gd` | `?envPolish=` / `--envPolish=` |
| `game/tools/final_shots.gd` | **New.** The final visual review. |
| `game/tools/smoke_test.gd` | 5D.5 checks |
| `perf/env_final/*` | Screenshots and browser benchmark |

## 3. Assets and licences

**No changes.** No assets were added or removed, and `CREDITS.md` is unchanged.

## 4. Screenshots

These are in `perf/env_final/`. They were rendered at 1280×720 with the Compatibility renderer under Xvfb (llvmpipe), from the game camera at normal zoom.

| Sheet | What |
|---|---|
| `final-places.jpg` | The final look: starting village, dense forest, open countryside, rocky coastline, river and shoreline, ruins and props |
| `final-seasons.jpg` | Open countryside in spring, summer, autumn and winter |
| `final-max-zoom.jpg` | The farthest zoom over the village |
| `before-after.jpg` | `?envPolish=0` (left) and 5D.5 (right): village, ruins, maximum zoom, winter |

**What the before/after shows:** the before and after frames are nearly identical. The only differences are the missing faint shadows of small objects, and animation (grass and water) between frames. That's intended, since this phase optimises without changing the approved look.

## 5. Performance

> **Software renderer.** All frame times are from **Chromium + ANGLE on Mesa llvmpipe**, a CPU rasteriser, at 1280×720. **These are not real-GPU numbers. No real or integrated GPU was available, so there are no real-GPU results to report.** Frame times vary ±10% between runs. Draw calls, triangles and memory are exact.

The browser build was run with every scene set (`?bench=1&perf=1&roadbench=1&rockbench=1&waterbench=1&envbench=1`, 47 scenes), once with `&envPolish=0` and once without, back to back. Data: `perf/env_final/web-old.json` and `web-new.json`.

**Median across the 47 scenes:**

| Measure | Change |
|---|---|
| Draw calls | **−11.8%** (−2.8% to −16.9%) |
| Triangles | **−2.1%** (−4.9% to +4.6%) |
| Frame time p50 | **−1.9%** (−12% to +23%, noise both ways) |
| CPU process time | **−3.7%** |
| Texture memory | identical |
| Video memory | identical (±0.1 MB) |

**The scenes the brief asked for** (`?envPolish=0` → 5D.5):

| Scene | Draw calls | Triangles | p50 ms | p95 ms | CPU ms |
|---|---|---|---|---|---|
| Starting village | 798 → 710 | 2.37 M → 2.28 M | 788 → 729 | 1762 → 1600 | 1369 → 1151 |
| Open countryside | 486 → 413 | 2.27 M → 2.21 M | 724 → 714 | 1239 → 1183 | 815 → 805 |
| Dense forest | 524 → 451 | 2.57 M → 2.53 M | 1018 → 928 | 1581 → 1509 | 1152 → 1079 |
| Rocky coastline | 617 → 540 | 2.36 M → 2.31 M | 845 → 863 | 964 → 1054 | 843 → 878 |
| River (shallow channel) | 356 → 317 | 1.35 M → 1.33 M | 589 → 578 | 692 → 662 | 604 → 573 |
| Shoreline (sandy) | 356 → 305 | 1.03 M → 1.00 M | 569 → 549 | 636 → 630 | 563 → 540 |
| Ruins and props (old site) | 530 → 458 | 2.39 M → 2.30 M | 762 → 749 | 1559 → 1410 | 836 → 804 |
| Winter (road) | 498 → 430 | 2.30 M → 2.25 M | 634 → 686 | 816 → 815 | 680 → 653 |
| Village + 30 soldiers | 811 → 746 | 2.32 M → 2.29 M | 876 → 860 | 991 → 912 | 880 → 857 |
| Night village + 30 soldiers | 946 → 856 | 2.90 M → 2.85 M | 974 → 916 | 1099 → 964 | 969 → 908 |
| Maximum zoom (village) | 889 → 809 | 2.58 M → 2.54 M | 1026 → 1085 | 1094 → 1180 | 1015 → 1073 |

**Size, generation and loading:**

| Measure | `main` (5D.3) | 5D.5 | Change |
|---|---|---|---|
| `index.pck` raw | 10,089,632 B | 10,091,664 B | +2.0 KB (script text) |
| `index.pck` gzipped | 8,235,269 B | 8,237,790 B | +2.5 KB |
| World generation, road build (browser) | 494 ms | 510 ms | unchanged (noise) |
| Roadside planning (browser) | 236 ms | 217 ms | unchanged (noise) |
| Building the 25 sections around the start (native, cold) | 889 ms | **586 ms** | **−34%** |
| Browser load to first frame | 17.6 s | 16.5 s | within run-to-run variation |

**Reading it:**
- **Draw calls:** the clear, exact win is about 70–90 fewer per scene near roads, rocks and props, from the shadow-pass draws of small objects, and fewer small objects drawn at distance. On real GPUs and in WebGL, draw calls are usually the main CPU-side cost, so this should help more there than llvmpipe shows.
- **Frame time:** on llvmpipe it improves slightly on average, but varies run to run. A few scenes measured slower: the maximum zoom, the rocky coastline and the winter road, by +2% to +8%. That's within this renderer's noise, since nothing drawn there got more expensive.
- **Streaming:** section building is clearly faster, which smooths travel across the island.

## 6. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5D.5) | **352 ok, 0 FAIL — "Smoke test passed."** |
| `--envPolish=0` | **352 ok, 0 FAIL — passed** |
| `--scatterBatch=1` | **352 ok, 0 FAIL — passed** |
| `--roads=0` | **344 ok, 0 FAIL — passed** |
| `--terrain=0` | **346 ok, 0 FAIL — passed** |

New checks:
- **Small scatter:** it casts no shadows and has a draw distance (276 MultiMeshes), and the remembered placement matches fresh placement.
- **Off:** with `--envPolish=0` nothing is remembered, giving the 5D.3 behaviour.

| Item | Result |
|---|---|
| World generation deterministic | **Yes.** All the "same every time" checks pass (roads, roadside, rocks, plants, props). |
| Terrain geometry unchanged | **Yes.** The terrain mesh hash is `1279805263` in every run. |
| Collision, movement, water behaviour, roads and paths unchanged | **Yes.** The walk/sail hash is `4209641608`, identical to `main` (and `3082881264` with `--roads=0`, as before). The road, path and water checks pass. |
| Combat, NPCs, AI, building placement | **Unchanged.** No code touched; all their checks pass. |
| Places to discover | **Unchanged.** Hash `120632883` (31 places). |
| Save/load | **Yes.** The save and reload checks pass, and the memory is cleared on load. |
| Multiplayer, Cloudflare Workers, Turso | **Untouched.** No networking, server, Worker or database code changed. Multiplayer wasn't run live: the repository has no harness for it. |
| Comparison modes | `?envPolish=0`, `?envProps=0`, `?forestFloor=0`, `?rocks=0`, `?roadside=0`, `?roadSurface=0`, `?roads=0`, `?shore=0`, `?waterDepth=0`, `?water=0`, `?terrain=0` and `?scatterBatch=1` are all still read. Five were run here. |
| Four seasons | Season checks pass; the four seasons are rendered in `final-seasons.jpg` |
| No wildlife | **None added.** The existing wolves (a gameplay enemy) are unchanged. |

## 7. Remaining limitations

1. **No real-GPU measurements.** Every number here is from llvmpipe. Both this phase's draw-call savings and the scatter-batching question need a real integrated GPU and a phone to judge.
2. **Small objects pop at their draw distance.** Ferns, pebbles, flowers and the like simply stop being drawn at 50–90 m. There's no fade, because a fade in the Compatibility renderer needs transparency, which costs more than it saves. Earlier phases' small stones and plants already worked this way.
3. **Decorative objects don't block movement** (roadside details, rocks, plants, props, ruins). They're kept off routes, but you can walk through one off the paths.
4. **Thick forest canopy** hides the forest floor and most forest props from the game camera.
5. **Stepped shorelines** remain where the terrain's own tile grid makes them (terrain heights can't change).
6. **Scatter batching is still off by default,** waiting for the real-GPU test.

## 8. Recommended next steps (Phase 5E)

1. **Real-GPU validation first:**
   - **What to run:** the full benchmark on a typical laptop (integrated graphics) and a phone, with `?envPolish=0` and with `?scatterBatch=1`.
   - **What it settles:** whether to make batching the default, and whether the draw distances can go longer.
2. **Quality settings:** low, medium and high presets built from the existing switches:
   - shadow distance;
   - small-scatter distance;
   - forest-floor and roadside density;
   - water depth effects and terrain detail.

   Phones would get "low" automatically.
3. **Scatter per region:** draw all scatter per 2×2 or 4×4 group of sections instead of per section. That's 4–16× fewer scatter draw calls with no wasted vertices. It's the safest large draw-call saving left.
4. **Shadow cascades:** check how many draw calls the directional shadow passes cost on a real GPU, and tune the cascade count and distance per quality level.
5. **Lighting and atmosphere:** a gentle distance haze and slightly warmer evening light would tie the island together further. This is a visual pass for after the performance is confirmed on real hardware.

## How to compare

- In the browser: `?envPolish=0` for the 5D.3 behaviour. The default is 5D.5.
- Native:

```bash
godot --path last-light/game -- --envPolish=0
```

- Screenshots, rendered once with the flag and once without:

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/final_shots.gd -- --envPolish=0
```

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/final_shots.gd
```
