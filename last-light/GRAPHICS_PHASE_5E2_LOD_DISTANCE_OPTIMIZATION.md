# Phase 5E.2: LOD and distance optimisation

## Git baseline and branch

- **Branch:** `claude/lod-distance-5e2`.
- **Based on:** `claude/render-opt-5e1` at `4aadeb8` (the Phase 5E.1 report commit).
- **Dependency:** **Phase 5E.1 is not merged into `main`, and there's no pull request for it.**
  - `main` is still at `7dbfda1`, the 5D.5 merge (#55).
  - This branch contains 5E.1's two commits underneath its own. Merge 5E.1 first, or merge this branch, which brings both.
- **Working tree:** clean before starting; no user changes were touched.
- **Status:** not merged, and there's no pull request. It's waiting for your review.

**Summary**
- **Tree and bush shadows:** the shadow stand-ins past 45 m use the same shapes with fewer sides. That's **16–29% fewer triangles per frame** in every scene with trees, with no visible change. Natively on the software renderer, every benchmark scene is **8–22% faster** (p50).
- **Far trees and bushes:** drawn as **one surface instead of two**, with a texture array. That's 9–21 fewer draw calls per scene. The look is the same (under 1% of pixels differ, almost all by 1–2/255), and texture memory rises by 1.4 MB.
- **Distant terrain:** shaded cheaply past 85–100 m. The picture is unchanged, but that ground only appears in first-person view, so the measured gain is negligible.
- **Distant props in 2×2 groups:** tried and **rejected**. They saved at most 15 draw calls, made two scenes worse, and added triangles everywhere.
- **Comparison modes:**
  - `?lod=0` gives the 5E.1 rendering.
  - `?lodOff=shadow,far,terrain` turns single changes off.
  - `?renderOpt=0` gives 5D.5.

> **Hardware.** Every number comes from **Mesa llvmpipe, a software rasteriser running on the CPU**: in Chromium through ANGLE and WebGL 2, and natively through OpenGL 4.5 on Linux. **These are not GPU results.** No real GPU and no Windows machine were available. Draw calls, triangles and memory are exact (but see the triangle-counter note in section 6). Frame times vary ±10–15% between runs.

## 1. LOD distances, before and after

| What | 5E.1 | 5E.2 |
|---|---|---|
| Tree and bush models | textured near model to 40 m, far model beyond (two surfaces each) | same distances; **far model one surface** |
| Tree and bush shadows | full proxy at every distance (the 70 m shadow reach) | **full proxy to 45 m, fewer-sided proxy beyond** |
| Imported model detail levels (mesh LOD) | Godot's automatic LODs | unchanged, **carried over into the merged far models** |
| Small scatter | 50–90 m by kind (5D.5) | unchanged |
| Prop chunks | 32 m chunks, 5×5 drawn | unchanged (2×2 groups tried, not kept) |
| Terrain textures and surface detail | fade to 55% between 25 and 90 m | the same, then **fade out between 85 and 100 m; plain colours only beyond** |
| Terrain mesh | full resolution, 7×7 chunks of 32 m | unchanged (lower resolution investigated, not done: see 5) |
| Sun shadows | 2 cascades, 70 m | unchanged |
| Fog | 32 m to fully fogged at 120 m | unchanged |

Distances are measured from the camera to the centre of each prop chunk, as Godot's visibility ranges are.

## 2. Tree and bush shadow LOD (`world.gd`: `SHADOW_LOD`, `_fewer_sides`)

The shadows of trees and bushes come from proxies: simple shapes cast instead of the textured models (phase 4A). 5E.1 found they were 1.0–1.7 M triangles per frame.

**What changed**
- **The far proxy:** the same parts, sizes and places, with fewer sides. Spheres get half the rings and 60% of the segments; cylinders get 60% of the segments. Berries are left out: at 0.07 m they're far too small to show in a far shadow.
- **Triangle counts:**
  - **Pine:** 285 → 163.
  - **Oak:** 748 → 270.
  - **Bush:** 540 → 144.
  - **Bare bush:** 204 → 96.
- **Unchanged behaviour:** it's merged into one surface like the 5E.1 proxy and moves the same way: leaves sway, bare oaks lose their leaf shadow in winter.
- **Switch-over:** each prop chunk draws the full proxy to 45 m and the fewer-sided one beyond. Only one of the two is ever drawn.

**Switch distance tried at 0, 30, 45, 60 and 75 m** (frame triangles; draw calls unchanged):

| Scene | No LOD | 75 m | 60 m | **45 m** | 30 m | All simplified |
|---|---|---|---|---|---|---|
| Open countryside | 2.16 M | 1.95 M | 1.76 M | **1.69 M (−22%)** | 1.49 M | 1.31 M |
| Dense forest | 2.54 M | 2.24 M | 2.10 M | **1.97 M (−23%)** | 1.72 M | 1.52 M |
| Village | 2.06 M | 2.02 M | 1.89 M | **1.73 M (−16%)** | 1.62 M | 1.49 M |
| Maximum zoom | 2.31 M | 2.06 M | 1.79 M | **1.65 M (−29%)** | 1.50 M | 1.50 M |

**Why 45 m:** inside it, the shadow is in the sharper near cascade and fully visible. Beyond it, the shadow is in the coarser far cascade, fading out towards 70 m and under 15–40% fog. 30 m would put the simpler shapes in the sharp cascade.

**Screenshots:** `perf/lod_distance/shadow-lod.jpg` shows the same frozen views with and without, plus the difference ×16.

| View | Pixels that differ |
|---|---|
| Village surrounded by trees | **0** |
| Dense forest | 355 (0.04%) |
| Open countryside at maximum zoom | 4.2%: thin outlines along far shadow edges, which move by a pixel or two |
| Shoreline (summer) | **0** |
| Rocky coastline (autumn) | 297 (0.03%) |
| Winter | 0.22% |

- **Close-up:** `shadow-lod-max-zoom-crop.png` enlarges the far shadows at maximum zoom side by side. The crowns keep their outline with slightly fewer facets.
- **No blobs, no odd silhouettes, nothing disappearing.** All four seasons were checked (spring village, summer shore, autumn coast, winter).

## 3. Far tree models as one surface (`world.gd`: `_one_surface_far`, `_far_texture_array`; new `shaders/prop_tex_far.gdshader`)

**Before:** the far pine and oak were bark plus leaves; the far bushes were leaves plus flowers. That's two surfaces and two draw calls per far kind per chunk.

**Now:** one surface, one material, one draw call.

**Textures: one texture array (bark, pine needles, leaves, flowers) at 256 px**
- **How each layer is made:** each layer is that texture's own decompressed mipmaps from 256 px down:
  - **Leaves (512 px):** its second mip level onward.
  - **Bark and needles (256 px):** used as is.
  - **Flowers (128 px):** gets one larger level on top of its own.
- **Same texels:** far models are drawn past 40 m, where each texel is far smaller than a pixel (mip level 4 and up), so they sample the same texels as before.
- **Cost:** +1.4 MB of texture memory. The array is uncompressed; the originals stay for the near models.

**Lighting: each part lit as before**
- **Leaves, needles and flowers:** their own lighting from `prop_tex_leaves.gdshader`. That covers sway, bare branches, hidden flowers, the rim and softened shadows on leaves, and the alpha cut-out.
- **Bark:** Godot's default lighting, which the bark material used. Godot 4.4's Compatibility `light_compute` (Burley diffuse, Schlick-GGX specular) is **copied from the engine's own shader source**, embedded in the Godot binary.

**Detail levels kept:** the imported models' automatic detail levels (mesh LODs) are carried over.
- **Problem found:** without them the merged far trees drew **660 k more triangles**.
- **Fix:** each merged level joins every part's own level at that threshold, so each part switches exactly as before.
- **Source:** Godot 4.4's `RenderingServer.mesh_get_surface` returns them self-referencing and unusable, so they're read from the mesh's stored surfaces instead.

**Results**
- **Draw calls:** 9–21 fewer per scene (in the forest, 345 → 324 in the probe).
- **Triangles drawn:** identical. With mesh LOD off, both versions draw exactly 3,317,845 triangles.
- **Screenshots:** `perf/lod_distance/far-trees.jpg`.

| View | Pixels that differ | Largest difference |
|---|---|---|
| Village | 18 | 3/255 |
| Dense forest | 345 (0.04%) | 17/255 (4 pixels over 8/255) |
| Open countryside at maximum zoom | 1.07% | 267 pixels over 8/255, on edges of far leaves |
| Shoreline | 1 | – |
| Rocky coastline | 119 | 2 pixels over 8/255 |
| Winter | 0.17% | 167 pixels over 8/255: single pixels on thin, distant bare trunks |

- **Overall:** no colour, material or transparency change shows, and the seasons work: autumn colours, bare winter oaks and hidden flowers.

## 4. Distant prop batching: tried, not kept

**What I built:** 2×2 groups of prop chunks, 64 m square.
- **Switch-over:** past 64 m from the camera, a group drew each kind of prop of its four chunks with one MultiMesh, and the chunks' own nodes hid. This used Godot's `visibility_parent`, its built-in HLOD.
- **Coverage:** every far-drawn kind went in: far trees and their far shadows, rocks, ruins, props and the longer-range details.
- **Switch timing:** every group batch shared the group's box, so near and far switched at exactly the same distance for everything in the group.

**Measured** (exact draw calls and triangles, same views):

| Scene | Draw calls without → with groups | Triangles |
|---|---|---|
| Open countryside | 303 → 288 (−15) | +105 k |
| Dense forest | 324 → 312 (−12) | +128 k |
| Village | 544 → 551 (**+7**) | +74 k |
| Maximum zoom | 575 → 592 (**+17**) | +121 k |

**Why it didn't pay:**
- **Little left to group:** beyond 64 m each 32 m chunk has only a few kinds left to draw. Prop chunks beyond 60 m cost 67–119 draw calls in total (measured by hiding them).
- **Partial groups:** a 5×5 window leaves partial 2×2 groups at its edges.
- **Coarser culling:** a whole 64 m group is drawn, in the colour pass and in the shadow cascades, whenever any corner of it is in view. That added triangles everywhere and draw calls in two scenes.
- **Popping:** it would also change when small details pop out.

**Decision:** following the brief ("do not introduce a complicated system for negligible gains"), the code was **removed**. The measuring probe (`render_probe.gd --farchunks`) stays.

## 5. Terrain at distance (`shaders/terrain_detail.gdshader`: `far_detail`)

**Cheaper shading far away**
- **What changed:** the textures' detail already faded to 55% between 25 and 90 m. Now it fades out completely between 85 and 100 m. Beyond 100 m only the ground's plain colours are worked out:
  - the palette and its broad variation;
  - roads;
  - snow, wet ground, the shore and the water depth.
- **Skipped beyond 100 m:** texture reads, forest-floor patches, rock layers and road surface detail.
- **Fog:** it already hides 60% of the colour at 85 m and 77% at 100 m.
- **Result:**
  - **Strategy camera: no change at all,** because at every zoom the top of the screen meets the ground 45–60 m away. Pixel comparisons of all six standard views are identical.
  - **First person:** looking at the horizon, 25 pixels differ, by at most 1/255.
  - **Frame time in first person** on llvmpipe, A/B in one run, 4 rounds each: 718 → 720 ms, **no measurable gain**.
- **Why kept:** it changes nothing visible and adds little shader code. It's a small saving for first-person views on real GPUs, and you asked for it earlier.

**Lower-resolution terrain beyond 70 m: investigated, not done.**
- **Little to gain:** all terrain is 51–80 k triangles per frame (2–4%), and the strategy camera never sees ground beyond about 60 m.
- **Risk:** lower-resolution chunks would risk cracks at chunk borders and changed coastlines.
- **Unchanged:** terrain heights, collision and the terrain mesh. The terrain hash is identical.

## 6. Performance

### Browser: Chromium + ANGLE + WebGL 2 on **llvmpipe (software)**, 1280×720

- **What ran:** all 52 benchmark scenes, every bench set plus the new minimum-zoom scene.
- **Order:** `&lod=0` (the 5E.1 rendering), then the default, back to back, from the same build.
- **Data:** `perf/lod_distance/web-old.json`, `web-new.json`; `compare.py` prints these tables.

**Median across the 52 scenes:**

| Measure | Change |
|---|---|
| Draw calls | **−3.4%** (−11.8% to +1.5%) |
| Triangles (Godot's counter) | **−25.3%** (−38.8% to 0%), but see the note below |
| Frame time p50 | **−6.7%** (−23% to +16%, noise both ways) |
| Frame time p95 | −3.4% (noise) |
| Game CPU per frame | −5.1% (noise) |
| Video memory | +2.8% (+1.5 MB: the texture array and the extra proxy nodes) |
| Texture memory | **+8.0% (+1.4 MB: the far-tree texture array)** |

**The scenes the brief asked for** (`?lod=0` → 5E.2):

| Scene | Draw calls | Triangles (counter) | p50 ms | p95 ms | Video MB | Texture MB |
|---|---|---|---|---|---|---|
| Starting village | 588 → 577 (−2%) | 2.33 M → 1.79 M | 779 → 780 | 1904 → 1963 | 50.6 → 52.3 | 17.1 → 18.5 |
| Village + 30 soldiers | 622 → 606 (−3%) | 2.29 M → 1.89 M | 934 → 867 | 1025 → 986 | 62.6 → 64.2 | 17.9 → 19.3 |
| Night village + 30 soldiers | 711 → 693 (−3%) | 2.85 M → 2.27 M | 1025 → 950 | 1082 → 1078 | 62.6 → 64.2 | 17.9 → 19.3 |
| Dense forest | 401 → 364 (**−9%**) | 2.56 M → 1.78 M | 1409 → 1304 | 1775 → 1989 | 42.2 → 43.8 | 17.0 → 18.4 |
| Open countryside | 356 → 328 (**−8%**) | 2.20 M → 1.67 M | 918 → 785 | 1215 → 1161 | 42.4 → 44.1 | 16.9 → 18.2 |
| Rocky coastline | 421 → 410 (−3%) | 2.31 M → 1.80 M | 943 → 825 | 1034 → 916 | 61.7 → 63.3 | 18.1 → 19.4 |
| River (shallow) | 276 → 277 | 1.32 M → 1.11 M | 658 → 736 | 860 → 1008 | 53.1 → 54.7 | 17.3 → 18.6 |
| Sandy shore | 263 → 254 (−3%) | 1.00 M → 0.71 M | 578 → 543 | 695 → 633 | 55.0 → 56.5 | 17.6 → 19.0 |
| Ruins and props (old site) | 391 → 374 (−4%) | 2.34 M → 1.73 M | 790 → 693 | 1679 → 1717 | 58.3 → 60.0 | 17.3 → 18.7 |
| Winter (road) | 347 → 331 (−5%) | 2.25 M → 1.72 M | 703 → 743 | 745 → 876 | 58.5 → 60.2 | 17.3 → 18.7 |
| Maximum zoom (village) | 617 → 598 (−3%) | 2.21 M → 1.62 M | 1115 → 968 | 1156 → 1076 | 62.6 → 64.2 | 17.9 → 19.3 |
| Maximum zoom (open field) | 427 → 395 (**−7%**) | 2.50 M → 1.67 M | 1054 → 1052 | 1338 → 1443 | 62.1 → 63.8 | 17.9 → 19.2 |
| Minimum zoom (village) | 641 → 624 (−3%) | 2.29 M → 1.87 M | 814 → 942 | 1247 → 1294 | 62.6 → 64.2 | 17.9 → 19.3 |
| Chunk crossings (travelling) | 333 → 316 (−5%) | 1.61 M → 1.34 M | 975 → 997 | 1269 → 1325 | 51.5 → 53.3 | 17.3 → 18.6 |

> **Triangle-counter note.** Godot 4.4's Compatibility renderer counts **one instance** for a MultiMesh whose mesh has detail levels (mesh LODs).
> - **The evidence:** far pines show 622 triangles per draw call, exactly one tree, in both versions.
> - **Before:** the far oak's leaves had no LODs, so they were counted for every tree.
> - **Now:** the merged far oak has LODs, so the counter drops by about 150 k in tree scenes although **exactly the same triangles are drawn** (proved with LOD off: 3,317,845 both ways).
> - **The real reduction** is the shadow LOD's, from section 2: **−16% to −29%**. The counter's −25% median overstates it by a few points.

**Native desktop: Linux, OpenGL 4.5 core on llvmpipe (software), Compatibility renderer, 1280×720.**
- **Order:** four runs, alternating `--lod=0`, default, `--lod=0`, default.
- **Frame times:** both runs of each are shown.
- **Data:** `perf/lod_distance/native-*.jsonl`.

| Scene | Draw calls | Triangles (counter) | p50 ms, old runs → new runs | p95 ms (mean) | Video MB | Texture MB |
|---|---|---|---|---|---|---|
| Open countryside | 335 → 321 | 2.21 M → 1.68 M | 580 / 559 → 526 / 517 (-8.4%) | 700 → 599 (-14.5%) | 33.9 → 35.5 | 16.5 → 17.8 |
| Dense forest | 376 → 344 | 2.50 M → 1.78 M | 780 / 691 → 653 / 611 (-14.1%) | 985 → 886 (-10.1%) | 33.7 → 35.4 | 16.7 → 18.1 |
| Starting village | 561 → 546 | 2.10 M → 1.68 M | 663 / 546 → 514 / 537 (-13.0%) | 680 → 604 (-11.3%) | 42.2 → 43.8 | 16.8 → 18.2 |
| Village + 30 soldiers | 616 → 598 | 2.29 M → 1.89 M | 703 / 586 → 600 / 571 (-9.1%) | 716 → 651 (-9.1%) | 54.1 → 55.8 | 17.6 → 19.0 |
| Night village + 30 soldiers | 709 → 692 | 2.85 M → 2.27 M | 793 / 644 → 603 / 616 (-15.1%) | 807 → 654 (-19.0%) | 54.1 → 55.8 | 17.6 → 19.0 |
| Maximum zoom (village) | 617 → 598 | 2.20 M → 1.62 M | 907 / 740 → 657 / 624 (-22.2%) | 901 → 742 (-17.6%) | 54.1 → 55.8 | 17.6 → 19.0 |
| Maximum zoom (open field) | 399 → 370 | 2.40 M → 1.57 M | 791 / 717 → 674 / 612 (-14.7%) | 841 → 715 (-14.9%) | 53.7 → 55.3 | 17.6 → 18.9 |
| Minimum zoom (village) | 653 → 638 | 2.37 M → 1.97 M | 589 / 517 → 518 / 496 (-8.4%) | 635 → 575 (-9.5%) | 54.1 → 55.8 | 17.6 → 19.0 |
| Chunk crossings (travelling) | 345 → 349 | 1.70 M → 1.47 M | 739 / 745 → 671 / 656 (-10.6%) | 874 → 781 (-10.6%) | 43.8 → 45.4 | 17.0 → 18.3 |

**Size, generation and loading:**

| Measure | 5E.1 | 5E.2 | Change |
|---|---|---|---|
| `index.pck` raw | 10,103,152 B | 10,114,656 B | +11.5 KB (scripts, one shader) |
| `index.pck` gzipped | 8,245,743 B | 8,253,218 B | +7.5 KB |
| `index.wasm` | unchanged | unchanged | same engine |
| World generation, roads / roadside (browser) | 556 / 404 ms | 643 / 437 ms | no generation code changed: noise |
| Browser load to first frame | 23.8 s | 19.1 s | within run-to-run variation; the texture array is built at start-up in a few ms |
| GPU time | **not available** | | llvmpipe's "GPU" time is the CPU rasteriser |

**Reading it**
- **The clear, exact win:** triangles, 16–29% fewer per frame wherever there are trees. These were almost all shadow-pass triangles, from the proxies. On a real GPU, shadow passes are pure vertex and depth work, so this is the kind of saving that shows.
- **Draw calls:** 3–9% fewer, from the far trees.
- **Frame time:** on llvmpipe, natively, **every scene is faster: p50 −8% to −22%, p95 −9% to −19%.** Each new run beats its matching old run, except one starting-village pair (old 546 ms vs new 537 ms), where the two overlap. In the browser the median is −6.7%, with more noise.
  - **Why:** llvmpipe draws every triangle on the CPU, and the shadow proxies were most of them.
  - **Real GPUs:** expect the same direction, but measure before relying on the size.
- **Memory:** +1.4 MB texture memory, the price of the far-tree merge.

## 7. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5E.2) | **358 ok, 0 FAIL — passed** |
| `--lod=0` | **356 ok, 0 FAIL — passed** |
| `--renderOpt=0` (5D.5 rendering, 5E.2 off too) | **354 ok, 0 FAIL — passed** |
| `--envPolish=0` | **358 ok, 0 FAIL — passed** |
| `--scatterBatch=1` | **358 ok, 0 FAIL — passed** |
| `--roads=0` | **350 ok, 0 FAIL — passed** |
| `--terrain=0` | **352 ok, 0 FAIL — passed** |

**New checks:**
- **Shadows:** full proxies nearer than 45 m and fewer sides beyond (134 chunks' kinds), with the far proxy always smaller.
- **Far models:** far trees and bushes are one surface on the far material.
- **Terrain:** the far terrain shading is on.
- **Off:** `--lod=0` gives the 5E.1 rendering.

| Item | Result |
|---|---|
| World generation deterministic | **Yes.** All "same every time" checks pass. |
| Terrain geometry and collision | **Unchanged.** Terrain hash `1279805263` in every run. |
| Trees and vegetation placement | **Unchanged.** Placement code untouched; prop and scatter checks pass. |
| Seasons | Season checks pass. Autumn, winter (bare oaks, snow) and summer were checked in the screenshots. |
| Roads, paths, water, shoreline | **Unchanged.** Walk/sail hash `4209641608` (`3082881264` with `--roads=0`, as before); the road and water checks pass. |
| Buildings, ruins, places to discover | **Unchanged.** Places hash `120632883` (31). |
| NPCs, player, animation | **Unchanged.** No character code touched; their checks pass. |
| Shadows | Visually equivalent (section 2) |
| Comparison modes | All still read; `?lod=` and `?lodOff=` added. `?renderOpt=0` now turns off both 5E.1 and 5E.2. |
| Gameplay, saves, multiplayer, Workers, Turso | **Untouched.** Multiplayer wasn't run live: there's no harness for it here. |

## 8. Browser and desktop compatibility

- **Renderer:** Compatibility only. No RenderingDevice features were used.
- **Features used:** texture arrays (`sampler2DArray`) are core in WebGL 2 and OpenGL 3.3. Custom `light()` and `varying flat` are supported by the Compatibility renderer.
- **Tested:**
  - **Browser:** Chromium + ANGLE (WebGL 2).
  - **Native:** Linux OpenGL 4.5 core.
  - **Shader compilation:** no shader errors in any run.
- **Not tested:** native Windows (no machine available) and any real GPU.
- **Mobile caveat:** the texture array is built at start-up from the decompressed textures, which works with the desktop (S3TC) textures the build ships. A mobile texture format (ETC2/ASTC) would also decompress, but that's untested.

## 9. Files changed

| File | Change |
|---|---|
| `game/scripts/world.gd` | `lod_on`, `lod_off`; shadow LOD (`SHADOW_LOD`, `_lod_parts`, `_fewer_sides`); far models in one surface (`_one_surface_far`, `_surface_lods`, `_far_texture_array`); terrain `far_detail` |
| `game/shaders/prop_tex_far.gdshader` | **New.** The far tree and bush material. |
| `game/shaders/terrain_detail.gdshader` | Cheap far shading (`far_detail`, `far_start`, `far_end`) |
| `game/scripts/main.gd` | `?lod=` / `--lod=`, `?lodOff=` / `--lodOff=` |
| `game/scripts/perf_bench.gd` | Minimum-zoom scene; the audit knows the far shadow proxies |
| `game/tools/render_probe.gd` | `--lodsweep`, `--farchunks`, `--farcount`, `--abfar`, far-model listing |
| `game/tools/render_pixcheck.gd` | First-person view |
| `game/tools/smoke_test.gd` | 5E.2 checks |
| `perf/lod_distance/*` | Benchmarks, comparison sheets, `compare.py` |

No assets were added or changed, and `CREDITS.md` is unchanged. The texture array is made at run time from the existing textures.

## 10. Known limitations

1. **No real-GPU numbers.** Frame times are software-rendered; draw calls, triangles and memory are exact.
2. **Godot's triangle counter under-counts** MultiMeshes with mesh LODs (section 6). Compare triangles with care.
3. **Far trees cost 1.4 MB more texture memory** (an uncompressed 256 px array beside the compressed originals).
4. **Shadow LOD switches per 32 m chunk.** It switches at 45 m, but a chunk's nearest trees can be about 22 m closer than its centre. The simplified shadows are therefore sometimes drawn from about 23 m. At that distance they're in the far cascade, and the screenshots show no difference.
5. **Cheaper far terrain only helps first person.** The strategy camera never shows ground that far.
6. **Distant props are still one draw call per kind per chunk.** The 2×2 grouping didn't pay (section 4).

## 11. Recommendation for the next phase

1. **Real-hardware validation before more optimisation:**
   - **Hardware:** a laptop with integrated graphics and a phone.
   - **Runs:** `?renderOpt=0`, `?lod=0` and the default.
   - **What it shows:** what the 5E.1 draw-call savings and the 5E.2 triangle savings are worth there.
   - **What it decides:** scatter batching (`?scatterBatch=1`).
2. **Quality presets, as a report recommendation only** (not built here, as the brief asked):

   | Preset | Settings |
   |---|---|
   | Low | Shadow LOD at 30 m, 1 cascade, shorter scatter distances, scatter batching on, far terrain path from 60 m |
   | Medium | Today's defaults |
   | High | Shadow LOD at 60 m |

3. **Lights at night:** the Compatibility renderer draws an extra pass per object per nearby light, the largest remaining per-object cost at night. Fewer, merged torch lights, or a light range limit, is the next draw-call saving.
4. **Near tree models in one surface:** the same texture-array approach could merge the near trees. Their 512 px leaves would need a 512 px array (about 5.6 MB uncompressed), so do it only if real-GPU numbers show the draw calls matter.

## How to compare

- **Browser:** `?lod=0` for 5E.1, `?renderOpt=0` for 5D.5; `?lodOff=shadow`, `?lodOff=far` or `?lodOff=terrain` turns one change off.
- **Native:**

```bash
godot --path last-light/game -- --lod=0
```

- **Pixel checks,** run once with each setting and compare the images:

```bash
xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 --resolution 1280x720 --script res://tools/render_pixcheck.gd -- --lod=0
```

```bash
xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 --resolution 1280x720 --script res://tools/render_pixcheck.gd
```
