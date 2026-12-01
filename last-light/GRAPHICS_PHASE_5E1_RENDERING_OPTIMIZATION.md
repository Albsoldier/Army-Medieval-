# Phase 5E.1: world rendering optimisation

Branch `claude/render-opt-5e1`, from `main` at `7dbfda1`.

**Starting point.** Phases 5A through 5D.5 are all merged, including #55 (5D.5). Earlier phases skipped at your request (5B.4, 5B.5, 5C.3 bridges, 5D.4 wildlife) stay skipped. No animals, wildlife or bridges were added.

**Status.** Not merged, and there's no pull request. It's waiting for your review.

**Summary**
- **Draw calls:** 16% fewer per frame across the 51 browser benchmark scenes (median), and up to 24% fewer.
  - In the village: 18% fewer (712 → 584).
  - With 30 soldiers: 17% fewer (747 → 621).
- **Picture:** unchanged. Before/after renders with time held still match to within a few pixels.
- **Unchanged:** triangles, memory, textures, the download (+8 KB gzipped) and everything the game does.
- **Comparison mode:** `?renderOpt=0` gives the 5D.5 rendering.

> **Hardware.** Every number here comes from **Mesa llvmpipe, a software rasteriser running on the CPU**:
> - the browser through Chromium, ANGLE and WebGL 2;
> - the native desktop through OpenGL 4.5 core on Linux.
>
> **These are not GPU results.** No real or integrated GPU, and no Windows machine, was available. Draw calls, triangles and memory are exact on any hardware. Frame times on llvmpipe are dominated by pixel filling and vary ±10–15% between runs. The draw-call savings mainly save CPU time in the graphics driver on real GPUs and in WebGL; llvmpipe can't show that.

## 1. Rendering audit

### How it was measured
- **New benchmark mode:** `?renderaudit=1` / `--renderaudit`, in `perf_bench.gd`.
- **Method:** for each benchmark scene, it hides one group of drawn things at a time and measures the frame again. The difference is that group's cost across all passes:
  - the colour pass;
  - the two sun-shadow cascades;
  - the extra pass the Compatibility renderer makes for each nearby light.
- **Sun shadows:** measured on their own as well.
- **Detail:** a quick probe tool (`tools/render_probe.gd`) breaks down single objects (the water, the seabed, terrain, shadow proxies at different distances, each building's meshes).
- **Raw data:** `perf/render_opt/audit_before_native.log` and `audit_after_native.log`.

### Where the draw calls went (before; native llvmpipe, 1280×720, exact counts)

| | Open countryside | Dense forest | Village | Village + 30 soldiers | Night village + 30 | Max zoom (village) |
|---|---|---|---|---|---|---|
| **Total draw calls** | 391 | 400 | 661 | 757 | 859 | 734 |
| **Total triangles** | 2.21 M | 2.45 M | 1.98 M | 2.47 M | 2.86 M | 2.21 M |
| **Sun shadows (all casters)** | **221 (57%)**, 1.64 M tris (74%) | **201 (50%)**, 1.79 M (73%) | **338 (51%)**, 1.26 M (64%) | **377 (50%)**, 1.52 M (61%) | **476 (55%)**, 1.90 M (66%) | **364 (50%)**, 1.47 M (67%) |
| Tree and bush shadow proxies | **150**, 1.53 M tris | **130**, 1.69 M | **99**, 0.96 M | **100**, 1.12 M | **145**, 1.43 M | **127**, 1.17 M |
| Buildings | – | – | **160** (68 mesh nodes) | **154** | **177** | **151** |
| Places to discover | 9 | 1 | **64** (63 mesh nodes) | **57** | **60** | **56** |
| Trees near (textured models) | 67 | 69 | 64 | 58 | 76 | 74 |
| Trees far | 40 | 59 | 32 | 17 | 35 | 64 |
| Decorative rocks | 60 | 64 | 61 | 61 | 83 | 90 |
| Roadside, plants, props | 94 | 58 | 58 | 24 | 69 | ~60 |
| Terrain | 36 | 25 | 31 | 23 | 40 | – |
| Soldiers (30) | – | – | – | 47 | 50 | 51 |
| Water and seabed, grass | 1–2 each | 1–2 each | – | – | – | – |

The groups overlap (a group's shadows are also in the sun-shadows row), and a few small groups are within the measurement noise (±10). Other scenes are in the logs.

### Findings
1. **Sun shadows are half of all draw calls and two-thirds of all triangles.** The biggest part is the tree and bush shadow proxies, the cheap stand-in shapes from phase 4A that cast the trees' shadows.
   - **Two surfaces each:** every proxy is two surfaces (trunk and leaves, with two materials), so it costs **two draw calls in each of the two cascades** in every prop chunk it's in.
2. **Proxy distance can't be cut.** I tried shortening how far the proxies are drawn, which Godot does apply to shadow passes. The chunks 60–90 m away really do cast shadows into the 70 m shadow area: cutting at 80 m removed 36 draw calls but visibly dropped tree shadows in the middle distance. **Rejected.**
3. **Buildings cost far more than their count suggests.** 20 wall sections, 6 torch posts and 6 fields each draw separately, in the colour pass and both cascades: 160 draw calls from 68 mesh nodes.
4. **Places to discover were still built part by part,** one mesh and one material per part (a lighthouse is 14 parts). Phase 3D merged the buildings' parts with `Art.bake`; these were never merged. A place near the village cost about 60 draw calls.
5. **The seabed casts a shadow.** It's a flat 640 m plane three metres under the water, and its shadow can never land on anything.
6. **Terrain pixels do much more work than they show.**
   - **Texture reads:** the terrain shader reads 12 textures for every pixel (each ground type twice, plus normals and the road mask), whatever the ground is.
   - **Noise:** it works out about 25 noise values per pixel, including the forest floor, the shore swash and the underwater light patterns.
   - **Wasted work:** most pixels show only grass, and most are far from the forest or the water's edge.
7. **Already efficient:**
   - **Water:** 1 draw call. The land hides the water beneath it at the depth test.
   - **Grass:** 1 MultiMesh.
   - **Soldiers:** their kit is batched since 4E.5, and they cast no shadows.
   - **Seasons:** all done in shaders.
   - **Materials:** shared everywhere except the places to discover.
   - **Culling:** near/far trees switch at 40 m; small scatter is limited to 50–90 m since 5D.5; props are drawn in 32 m chunks; the camera's far plane is at 260 m, behind fog that is complete at 120 m.
8. **Also considered, not done:**
   - **Merging the near and far tree models' two surfaces.** Bark and leaves use different textures, and the leaves have their own lighting. Merging them needs a texture array, which changes the materials. It's a candidate for 5E.2.
   - **Culling at the fog.** Everything beyond 120 m is fog-coloured, but the sky behind it isn't, so silhouettes on the horizon would change.
   - **Drawing whole buildings in batches.** See section 2.2.

## 2. What changed

### 2.1 Tree and bush shadow proxies as one surface (`world.gd`, new `shaders/prop_shadow.gdshader`)
- **What changed:** each proxy's trunk and leaves are merged into one surface with one material, so it costs **one draw call per shadow pass instead of two**. This is built once per tree type and shared by every chunk.
- **Same shape:** the new material moves every vertex exactly as the two old ones did. The leaves sway in the wind and disappear when branches are bare (bare oaks in winter); berries hide in winter; trunks stand still.
- **Both sides drawn:** trunks are now drawn double-sided in the shadow pass, as the leaves already were. They're closed shapes, so their shadow is the same.
- **Result:** **50–70 fewer draw calls** in every outdoor scene, and the same triangles.

### 2.2 Building shadows cast in batches (new `scripts/static_batcher.gd`)
- **What changed:** each kind of building mesh in a 48 m area now casts its shadow through **one shadow-only MultiMesh**: walls, torch posts, fields, gates, chests, and the glowing torch and forge parts. Each building is **still drawn on its own** in the colour pass and only stops casting its own shadow.
- **Why only the shadows:** I first batched the buildings completely. The Compatibility renderer gives each drawn object its own few nearest lights (torches, the campfire, the forge). One batch across the village would be lit by whichever 8 lights the renderer picks for it, so at night some walls would lose their torchlight. Batching only the shadows keeps the lighting exact.
- **Kept on their own:** imported building models (cottages, barracks, tower, workshop) aren't batched. They switch detail levels (LOD) per building by distance, and a batch would pick one level for all of them. I measured this: some nearby buildings would have been drawn at a coarser level.
- **Reuses 4E.5:**
  - **Same approach:** this is the approach of 4E.5's kit batcher.
  - **Redrawn only when a building changes:**
    - it's hit (it shrinks briefly);
    - it's damaged (it leans);
    - it turns to line up with its neighbours;
    - it's shown or hidden;
    - it's removed.
  - **No per-frame cost:** nothing is redone each frame.
- **Never batched:** build previews.
- **Result:** in the village, buildings cost **about 90 draw calls instead of 155–177**. Triangles rise by under 1%, because a batch is drawn in a shadow cascade whenever any of its buildings is.

### 2.3 Places to discover baked (`poi.gd`)
- **What changed:** the still parts of lighthouses, ruins, caves, shrines, camps, hoards and the old shipwreck are merged with `Art.bake`, exactly as the buildings have been since phase 3D: one mesh and one shared material, with the colours in the vertices.
- **Kept separate:** the glowing lamp and crystal, the chest and its opening lid, the bobbing marker, the lights and the modelled ship.
- **Result:** the place nearest the start goes from 13 mesh nodes to 6. In the village scene: 64 → about 20 draw calls.

### 2.4 Seabed casts no shadow (`world.gd`)
2 draw calls per frame. The picture is unchanged.

### 2.5 Terrain shader: skip what a pixel can't show (`shaders/terrain_detail.gdshader`)
The shader now skips five kinds of work a pixel can't show. Each is skipped only where its weight is exactly zero, so the result is the same:

| Skipped work | Where it's skipped |
|---|---|
| Forest-floor and sand textures (2 reads each) | Where that ground has no weight |
| Forest-floor patches (6 noise values) | Away from the forest |
| Shore swash | Above 0.2 m or below −0.3 m |
| Underwater light patterns | Outside 0.05–1.3 m deep or beyond 30 m |
| Relief normal map | Where the relief has faded out (beyond 80 m, deep snow, deep water) |

- **Texture reads:** inside these branches textures are read with explicit gradients (`textureGrad`), so the mipmaps chosen are the same as before. WebGL 2 supports this.
- **Measured on llvmpipe**, switching the paths on and off in one run (4 rounds each): frame time **−3.2%** in open countryside, **−2.6%** in the forest, **−1.2%** at maximum zoom. On a real GPU, groups of neighbouring pixels skip the same branches together, so the saving should be larger.
- **Comparison:** the old full calculation runs with `?renderOpt=0`.

### Developer tools added
| File | What it does |
|---|---|
| `perf_bench.gd` | `?renderaudit=1` / `--renderaudit`: the per-group audit above |
| `tools/render_probe.gd` | Single-object breakdowns, plus two A/B timing tests: `--abterrain` (fast paths) and `--abproxy` (one- vs two-surface proxies) |
| `tools/render_pixcheck.gd` | Six fixed views with time held still, for pixel-by-pixel before/after comparisons |

### Modified files
| File | Change |
|---|---|
| `game/scripts/world.gd` | `render_opt`; `_one_surface_shadow`; seabed shadow; terrain `fast_paths` uniform |
| `game/shaders/prop_shadow.gdshader` | **New.** The one-surface shadow proxy material. |
| `game/scripts/static_batcher.gd` | **New.** Batched building shadows. |
| `game/scripts/structure.gd` | Tells the batcher when a building moves |
| `game/scripts/poi.gd` | `bake_parts`: places baked with `Art.bake` |
| `game/scripts/main.gd` | `?renderOpt=` / `--renderOpt=`; creates the batcher and hands it new buildings |
| `game/shaders/terrain_detail.gdshader` | `fast_paths` |
| `game/scripts/perf_bench.gd` | `?renderaudit=1` |
| `game/tools/render_probe.gd`, `render_pixcheck.gd` | **New.** Audit and comparison tools. |
| `game/tools/smoke_test.gd` | 5E.1 checks |
| `perf/render_opt/*` | Audit logs, benchmarks, screenshots, `compare.py` |

**Assets and licences:** no assets were added, removed or changed, and `CREDITS.md` is unchanged.

## 3. Performance

### Browser: Chromium + ANGLE + WebGL 2 on **llvmpipe (software)**, 1280×720
- **What ran:** all 51 benchmark scenes, every bench set (`?bench=1&perf=1&zoombench=1&roadbench=1&rockbench=1&waterbench=1&envbench=1`).
- **Order:** first with `&renderOpt=0`, then without, back to back, from the same build.
- **Data:** `perf/render_opt/web-old.json` and `web-new.json`; `compare.py` prints these tables.

**Median across the 51 scenes:**

| Measure | Change |
|---|---|
| Draw calls | **−16.1%** (0% to −24.4%) |
| Triangles | +0.2% (−6.9% to +3.5%) |
| Frame time p50 | +0.5% (−12.9% to +32.8%, noise both ways) |
| Frame time p95 | +3.5% (noise) |
| Game CPU per frame | +0.3% (noise) |
| Video memory | unchanged (±0.4%) |
| Texture memory | identical |

**The scenes the brief asked for** (`?renderOpt=0` → 5E.1):

| Scene | Draw calls | Triangles | p50 ms | p95 ms | Video MB | Texture MB |
|---|---|---|---|---|---|---|
| Starting village | 712 → 584 (**−18%**) | 2.29 M → 2.31 M | 690 → 793 | 1637 → 1798 | 50.6 → 50.6 | 17.1 → 17.1 |
| Village + 30 soldiers | 747 → 621 (**−17%**) | 2.29 M → 2.29 M | 814 → 829 | 1004 → 853 | 62.6 → 62.6 | 17.9 → 17.9 |
| Night village + 30 soldiers | 855 → 709 (**−17%**) | 2.85 M → 2.85 M | 927 → 1007 | 1023 → 1037 | 62.6 → 62.6 | 17.9 → 17.9 |
| Dense forest | 450 → 399 (**−11%**) | 2.53 M → 2.54 M | 896 → 1190 | 1420 → 1603 | 42.2 → 42.2 | 17.0 → 17.0 |
| Open countryside | 411 → 352 (**−14%**) | 2.21 M → 2.20 M | 708 → 822 | 1012 → 1296 | 42.4 → 42.4 | 16.9 → 16.9 |
| Rocky coastline | 532 → 417 (**−22%**) | 2.26 M → 2.27 M | 823 → 771 | 940 → 874 | 61.7 → 61.7 | 18.1 → 18.1 |
| River (shallow) | 316 → 275 (**−13%**) | 1.32 M → 1.32 M | 587 → 604 | 758 → 725 | 53.1 → 53.1 | 17.3 → 17.3 |
| Sandy shore | 305 → 264 (**−13%**) | 1.00 M → 1.00 M | 505 → 523 | 549 → 626 | 55.0 → 55.0 | 17.6 → 17.6 |
| Ruins and props (old site) | 458 → 388 (**−15%**) | 2.30 M → 2.30 M | 700 → 878 | 1464 → 1528 | 58.3 → 58.3 | 17.3 → 17.3 |
| Winter (road) | 428 → 345 (**−19%**) | 2.25 M → 2.25 M | 639 → 676 | 721 → 770 | 58.5 → 58.5 | 17.3 → 17.3 |
| Maximum zoom (village) | 735 → 617 (**−16%**) | 2.20 M → 2.21 M | 1047 → 983 | 1171 → 1019 | 62.6 → 62.6 | 17.9 → 17.9 |
| Maximum zoom (open field) | 491 → 427 (**−13%**) | 2.49 M → 2.51 M | 955 → 994 | 1233 → 1252 | 62.1 → 62.1 | 17.9 → 17.9 |

**Native desktop: Linux, OpenGL 4.5 core on llvmpipe (software), Compatibility renderer, 1280×720.**
- **Order:** four runs, alternating old, new, old, new, so drift on the machine affects both equally.
- **Frame times:** both runs of each are shown.
- **Data:** `perf/render_opt/native-*.jsonl`.

| Scene | Draw calls | Triangles | p50 ms, old runs → new runs | p95 ms (mean) | Video MB |
|---|---|---|---|---|---|
| Open countryside | 399 → 334 (−16%) | 2.21 M → 2.21 M | 512 / 515 → 556 / 516 (+4.5%) | 602 → 601 | 33.9 → 33.9 |
| Dense forest | 427 → 367 (−14%) | 2.53 M → 2.53 M | 654 / 675 → 657 / 759 (+6.5%) | 863 → 1031 | 33.7 → 33.7 |
| Forest without props (terrain only) | 104 → 102 | 0.15 M → 0.15 M | 264 / 284 → 249 / 252 (**−8.5%**) | 321 → 280 | 33.7 → 33.7 |
| Starting village | 687 → 560 (−18%) | 2.08 M → 2.09 M | 504 / 538 → 541 / 503 (+0.2%) | 633 → 614 | 42.2 → 42.2 |
| Village + 30 soldiers | 738 → 613 (−17%) | 2.29 M → 2.29 M | 601 / 653 → 651 / 563 (−3.2%) | 781 → 691 | 54.1 → 54.1 |
| Night village + 30 soldiers | 855 → 708 (−17%) | 2.84 M → 2.85 M | 592 / 668 → 696 / 622 (+4.5%) | 703 → 720 | 54.1 → 54.1 |
| Maximum zoom (village) | 735 → 617 (−16%) | 2.20 M → 2.21 M | 680 / 746 → 741 / 668 (−1.1%) | 801 → 764 | 54.1 → 54.1 |
| Maximum zoom (open field) | 459 → 398 (−13%) | 2.40 M → 2.39 M | 724 / 765 → 697 / 684 (−7.2%) | 922 → 826 | 53.7 → 53.7 |
| Travelling (chunk crossings) | 402 → 352 (−12%) | 1.73 M → 1.72 M | 761 / 735 → 707 / 663 (−8.4%) | 899 → 813 | 43.7 → 43.3 |

**Where the draw calls went after the change** (native audit; counts within ±10 of noise; triangles are the same):

| Group | Open countryside | Dense forest | Night village + 30 |
|---|---|---|---|
| Total draw calls | 391 → **325** | 400 → **341** | 859 → **712** |
| Sun shadows | 221 → **155** | 201 → **142** | 476 → **339** |
| Tree and bush shadow proxies | 150 → **86** | 130 → **73** | 145 → **75** |
| Buildings | – | – | 177 → **102** |
| Places to discover | 9 → 8 | 1 → 1 | 60 → **22** |

**Size, generation and loading:**

| Measure | `main` (5D.5) | 5E.1 | Change |
|---|---|---|---|
| `index.pck` raw | 10,091,664 B | 10,103,152 B | +11.5 KB (scripts and the new developer tools) |
| `index.pck` gzipped | 8,237,790 B | 8,245,743 B | +8.0 KB |
| `index.wasm` | unchanged | unchanged | same engine |
| World generation: roads (browser) | 449 ms | 496 ms | no generation code changed: noise |
| World generation: roadside (browser) | 204 ms | 226 ms | noise |
| Browser load to first frame | 19.4 s | 17.2 s | within run-to-run variation |
| CPU time | see "Game CPU" above | | unchanged within noise |
| GPU time | **not available** | | llvmpipe's "GPU" time is the CPU rasteriser |

**Reading it**
- **Draw calls: exact.** Every scene draws 12–24% fewer, almost all in the sun's shadow passes. With sun shadows off, the forest scene has exactly the same 199 draw calls before and after. Triangles, video memory and texture memory don't change.
- **Frame time on the software renderer: unchanged within noise.**
  - **Browser:** median +0.5%.
  - **Native:** some scenes faster, some slower, averaging about 0%.
  - **Noise:** two runs of the *same* build differ by up to 15% (village: 504 vs 538 ms; night village: 592 vs 668 ms).
  - **Why no gain shows:** llvmpipe draws every pixel on the CPU. Its cost is filling pixels, not draw calls, so it can't show this phase's main saving.
- **Checked one by one, in the same run** (to rule out a hidden cost):
  - **Terrain fast paths:** 1–3% faster.
  - **One-surface shadow proxies:**
    - **Open countryside:** the same speed (479 vs 480 ms).
    - **Dense forest:** inconclusive, 688 vs 669 ms, about 3% slower. Samples of the *same* version varied by 20% (593–737 ms), and trunks drawn double-sided in the shadow pass are the only plausible extra cost.
    - **On a real GPU:** a depth-only shadow pass makes that negligible next to the saved draw calls.
- **On real GPUs and in WebGL,** each draw call costs CPU time in the browser and driver, typically 10–30 µs in WebGL. Saving 60–150 per frame should be worth about 1–4 ms of CPU per frame. This still needs confirming on real hardware.

## 4. Visual regression

**Pixel comparison** (`tools/render_pixcheck.gd`):
- **Setup:** six fixed views, rendered at a fixed 30 frames per second so the shaders' wind and water time is identical in both runs. Time is then held still, and flickering torch lights and smoke particles are switched off in both runs.
- **Compared:** run with `--renderOpt=0` against the default, pixel by pixel.

| View | Pixels that differ at all | Largest difference |
|---|---|---|
| Starting village | 654 (0.07%) | 202/255, on 5 pixels of a walking settler (animation, not rendering) |
| Dense forest | 325 (0.04%) | 1/255 |
| Open countryside, maximum zoom | 356 (0.04%) | 2/255 |
| River and shoreline (summer) | 4,487 (0.49%) | 3/255 |
| Rocky coastline (autumn) | 2,466 (0.27%) | 2/255 |
| Winter countryside | 50 (0.01%) | 1/255 |

- **Within one run:** switching only the terrain fast paths on and off changes at most 1–2/255, on under 1% of pixels. That's rounding in the texture gradients.
- **Sheets:**
  - `perf/render_opt/before-after.jpg`: before, after and the difference ×16, for each view.
  - `final-places.jpg`: village, dense forest, countryside, rocky coastline, river and shoreline, ruins and props, maximum zoom.
  - `final-seasons.jpg`: the four seasons.
- **Checked:**
  - nothing is missing;
  - no broken materials;
  - no new or missing shadows (bare oaks in winter cast bare-branch shadows, as before);
  - no new popping (no draw distance was changed);
  - water, shore and terrain transitions are unchanged;
  - all four seasons render;
  - characters, soldiers and buildings are drawn exactly as before.

## 5. Functional regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5E.1) | **355 ok, 0 FAIL — "Smoke test passed."** |
| `--renderOpt=0` | **353 ok, 0 FAIL — passed** |
| `--envPolish=0` | **355 ok, 0 FAIL — passed** |
| `--scatterBatch=1` | **355 ok, 0 FAIL — passed** |
| `--roads=0` | **347 ok, 0 FAIL — passed** |
| `--terrain=0` | **349 ok, 0 FAIL — passed** |

New checks:
- **Walls:** each is still drawn on its own, with its shadow cast by one batch. The batch drops a wall when it's taken down (4, then 3).
- **Proxies and seabed:** every tree and bush shadow proxy is one surface (134 near the start), the seabed casts no shadow, and the terrain's fast paths are on.
- **Places:** places to discover are baked.
- **Off:** `--renderOpt=0` gives the 5D.5 rendering.

| Item | Result |
|---|---|
| World generation deterministic | **Yes.** Every "same every time" check passes. |
| Terrain geometry and collision unchanged | **Yes.** The terrain mesh hash is `1279805263` in every run. |
| Movement, water behaviour, roads and paths | **Unchanged.** The walk/sail hash is `4209641608`, identical to `main` (`3082881264` with `--roads=0`, as before). |
| Places to discover | **Unchanged.** Hash `120632883` (31 places). |
| Player, combat, NPC AI, building placement | **Unchanged.** No gameplay code touched; all their checks pass. |
| Buildings: damage lean, hit shrink, line-up, removal, build previews | Checked: the batch follows each change, and previews aren't batched. |
| Save/load | **Passes.** |
| Multiplayer, Cloudflare Workers, Turso | **Untouched.** No networking, server, Worker or database code changed. Multiplayer wasn't run live: the repository has no harness for it. |
| Debug and comparison modes | All still read. `?renderOpt=0` added. |
| Wildlife | **None added.** |

## 6. Browser and desktop compatibility

- **Renderer:** Compatibility only. No RenderingDevice features were used.
- **Shader functions:** the new shader code uses `textureGrad`, `dFdx` and `dFdy`, which are core in GLSL ES 3.00 (WebGL 2) and OpenGL 3.3.
- **Tested here:**
  - **Browser:** Chromium (ANGLE on llvmpipe), WebGL 2.
  - **Native:** Linux desktop, OpenGL 4.5 core on llvmpipe.
  - **Shader compilation:** all shaders compile in both, with no shader errors in any log.
- **Unchanged:** texture formats, transparency (the water and leaves), shadow settings (2 cascades, 70 m) and memory.
- **Not tested:** native Windows (no Windows machine), and any real GPU. The changes use nothing platform-specific.
- **Pre-existing log noise (not from this phase):**
  - `Parameter "material" is null` repeats in benchmark logs: it was already in the first audit, run before any change.
  - `Cannot set a buffer on a Multimesh…` in headless smoke runs comes from the dummy renderer. It appears with `--renderOpt=0` too.

## 7. Remaining bottlenecks

1. **Shadow triangles.** The tree and bush shadow proxies are still **1.0–1.7 M triangles per frame**, more than half the frame's triangles. Draw calls are halved now; triangles need a level-of-detail answer (see 5E.2).
2. **Prop draw calls in the colour pass.**
   - **Tree models:** about 100–140 draw calls, since near and far models have two surfaces (bark and leaves).
   - **Scatter:** about 100–200 more, one MultiMesh per kind per chunk.
   - **Scatter batching:** still off by default (it changes no picture), waiting for a real GPU.
3. **Terrain fragment work.** About 20 noise values and 8 texture reads per pixel remain for the look. The broad noise could come from a small baked texture.
4. **Lights at night.** The Compatibility renderer draws an extra pass per object per nearby light. This is why the night village costs 150 more draw calls than the day.
5. **No real-GPU data.** Every frame time here is from a software rasteriser.

## 8. Recommendation for Phase 5E.2: LOD and distance

1. **Measure on real hardware first:** a typical laptop with integrated graphics and a phone, with `?renderOpt=0`, the default and `?scatterBatch=1`. That decides how far the next steps go.
2. **Shadow proxies by distance:**
   - **What:** a simpler proxy (a few dozen triangles: cone or blob) for chunks past about 45 m, where shadows are already fading and fogged; the current proxy nearer.
   - **Result:** removes most of the 1–1.7 M shadow triangles.
   - **Approval needed:** it changes the far shadow shapes slightly, so it needs your approval and a side-by-side check.
3. **Far trees in one surface:** a bark-and-leaves texture array for the far tree models, so each far type is one draw call, not two. Only past 40 m, so any texture difference is in the fog.
4. **Distant chunks merged:** past about 60 m, draw all of a prop chunk's far kinds as one MultiMesh, or larger regions together (2×2 chunks). That's the 4–16× draw-call reduction recommended in 5D.5.
5. **Terrain detail by distance:** half-resolution meshes for terrain chunks past about 70 m, and the detail fade (which already starts at 25 m) ending in a cheap far shading path.
6. **Quality presets:** low, medium and high, built from the existing switches:
   - shadow distance and cascades;
   - scatter distances;
   - batching.

   Phones would get "low" automatically.

## How to compare

- **Browser:** `?renderOpt=0` for the 5D.5 rendering. The default is 5E.1.
- **Native:**

```bash
godot --path last-light/game -- --renderOpt=0
```

- **Audit:**

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 -- --bench --perf --renderaudit
```

- **Pixel check,** run once with each setting and compare the images:

```bash
xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 --resolution 1280x720 --script res://tools/render_pixcheck.gd -- --renderOpt=0
```

```bash
xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 --resolution 1280x720 --script res://tools/render_pixcheck.gd
```
