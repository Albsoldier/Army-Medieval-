# Phase 6D: environmental effects

## Git baseline and branch

- **First part:** branch `claude/effects-6d`, from `main` at `0eee5b9` (the merge of #58).
  - **What `main` contained:** 6A (weather) and 6C (ambient audio) were both merged, so 6D builds on them.
  - **Merged as #59.**
- **This follow-up:** branch `claude/effects-6d-followup`, from `main` at `f94fb03` (the merge of #59). It adds:
  - tuning of leaves and embers;
  - the effects benchmark scenes (`?fxbench=1`);
  - the before/after screenshots;
  - the benchmarks;
  - this report.
- **Not implemented, as asked:**
  - Phase 6B, animals and bridges;
  - changes to gameplay, network or saves;
  - new real-time lights;
  - new sounds (6C covers the sound).

## 1. What was added

All of this is visual only. Every effect is a `GPUParticles3D`, made once, and its density is changed with `amount_ratio`: nothing is created or freed as the weather changes.

| Effect | When | How |
|---|---|---|
| **Falling autumn leaves** | Autumn only. More in forests (from 6C's forest detection), in wind and in rain | Leaf-shaped quads in the autumn trees' five colours. Each tumbles about its own axis, drifts with the 6A wind and falls at a steady pace from 4–7 m, within the camera's view. Up to 420. |
| **Snowfall (improved 6A snow)** | Whenever 6A says it is snowing | The same particle system as 6A, not a second one: <ul><li>up to **7,000 flakes in heavy snow** (was 2,400); light snow is fuller (ratio `snow^0.75`);</li><li>round, soft flakes of mixed sizes (0.5–1.8×) that sway as they fall;</li><li>a steady fall speed, so they stay in the air rather than half of them sinking under the ground;</li><li>a higher, deeper emission box when zoomed out.</li></ul> |
| **Sunlit motes** | Dry daylight: most in summer; none in rain, fog, snow, wet ground or at night | Tiny warm additive specks floating in the light around the camera. Up to 220. |
| **Road dust** | Dry seasons on nearby dirt roads, mainly in wind | Soft, faint brown puffs rising off road cells near the camera and blown by the wind. Up to 40, and subtle by design. |
| **Campfire embers and sparks** | Lit campfires within 55 m of the camera | 36 rising embers that cool from yellow to red, plus 6 quick sparks in bursts. They bend with the wind. |
| **Torch embers** | Lit torch posts (10) and the player's torch (6) | The same, smaller. |
| **Wind** | Everything | Reads only 6A's wind strength and direction. The ember materials are shared, so the wind is set once for all fires. |

**Comparison switch**
- `?effects=0` (or `--effects=0` natively) returns to the game before 6D: the old CPU leaves and embers, and 6A's original snowflakes.
- `?effects=low` halves every particle count.

### Performance limits
- **Caps:** fixed maximums of leaves 420, motes 220, road dust 40 and snow 7,000. Embers are 36 + 6 per campfire, 10 per torch post and 6 for the player's torch.
- **Density:** a ratio of the cap, so the buffers never grow.
- **Twice a second:** the controller decides densities (season, weather, wind, forest, time of day and zoom). Fewer leaves and motes are shown per square metre when zoomed out.
- **Embers:** fires more than 55 m from the camera stop emitting. All fires share one process material and mesh per kind.
- **Road dust:** its emission points are rebuilt from nearby road cells only when it is needed.
- **No lights, no shadows:** particles cast none.

## 2. Screenshots

All screenshots are in `perf/effects/` (before is `?effects=0`, after is the default). They were rendered at a fixed 30 fps with `tools/effects_shots.gd` (Godot, Compatibility renderer on llvmpipe, 1280×720), after 10 s of game time so the air has filled.

| Scene | File | Particles (after) |
|---|---|---|
| Autumn leaves | `autumn_leaves.jpg` | leaves 168, motes 82 |
| Autumn leaves, maximum zoom | `autumn_leaves_max_zoom.jpg` | leaves 116, motes 57 |
| Windy forest (autumn storm) | `autumn_wind_forest.jpg` | leaves 309, rain 4,000 |
| Normal snowfall | `snow_normal.jpg` | snow 2,837 (+ embers 102) |
| Heavy snowfall | `snow_heavy.jpg` | snow 7,000 |
| Heavy snowfall, maximum zoom | `snow_heavy_max_zoom.jpg` | snow 7,000 |
| Dusty road | `dusty_road.jpg` | motes 165, road dust 6 |
| Campfire embers (night) | `campfire_embers.jpg` | embers 102 on 7 fires |
| Torch embers (night) | `torch_embers.jpg` | embers 102 on 7 fires |
| Storm over the village | `storm_village.jpg` | embers 102, rain 4,000 |
| Countryside in summer | `countryside_summer.jpg` | motes 165 |

`perf/effects/particle_counts.txt` holds the raw counts.

## 3. Performance

> **Software renderer.** Every figure here is from **llvmpipe**, which draws on the CPU; no real GPU was available. Frame times vary ±10–15% between runs, and the "GPU" times are also CPU work. Draw calls, triangles, particle counts and memory are exact.

### Browser: Chromium + ANGLE, WebGL 2, llvmpipe (software), 1280×720

- **What ran:** the standard benchmark plus the new effects scenes (`?bench=1&perf=1&fxbench=1`), first with effects on and then with `&effects=0`, from the same build.
- **Data:** `perf/effects/web-llvmpipe-effects-on.json` and `-off.json`.

| Scene | Effect particles | Frame p50 ms | p95 ms | Game CPU ms | Draw calls | Triangles | Video mem MB |
|---|---|---|---|---|---|---|---|
| Village (spring, day) | 204 (102 embers, 99 motes, 3 dust) | 676 → 732 | 764 → 795 | 672 → 724 | 548 → 555 | 1.684M → 1.684M | 56.2 → 56.4 |
| Forest (autumn) | 250 (168 leaves, 82 motes) | 791 → 869 | 830 → 1008 | 780 → 853 | 334 → 340 | 1.830M → 1.747M | 55.4 → 55.7 |
| Countryside (summer) | 165 motes | 609 → 673 | 686 → 780 | 616 → 686 | 314 → 316 | 1.684M → 1.685M | 55.3 → 55.7 |
| Coastline (summer) | 165 motes | 464 → 500 | 509 → 615 | 465 → 518 | 262 → 262 | 0.744M → 0.744M | 56.3 → 56.6 |
| Campfire (night) | 105 (102 embers) | 600 → 638 | 709 → 680 | 600 → 618 | 622 → 628 | 1.912M → 1.912M | 55.7 → 56.0 |
| Maximum zoom (autumn forest) | 173 (116 leaves, 57 motes) | 911 → 927 | 1113 → 1033 | 913 → 924 | 362 → 363 | 1.731M → 1.728M | 55.4 → 55.7 |
| Heavy snow | 7,102 (7,000 snow, 102 embers) | 558 → 592 | 609 → 650 | 554 → 598 | 546 → 552 | 1.639M → 1.643M | 56.4 → 58.1 |
| Autumn wind (forest storm) | 4,309 (309 leaves, 4,000 rain) | 759 → 836 | 818 → 868 | 773 → 810 | 334 → 334 | 1.850M → 1.852M | 56.1 → 57.8 |
| Storm (village) | 4,102 (102 embers, 4,000 rain) | 634 → 669 | 657 → 805 | 616 → 668 | 550 → 554 | 1.694M → 1.684M | 56.7 → 58.4 |
| *Standard:* village + 30 soldiers | 204 | 790 → 784 | 910 → 873 | 791 → 775 | 603 → 612 | 1.888M → 1.891M | 65.4 → 65.6 |
| *Standard:* night village + 30 soldiers | 111 | 814 → 831 | 935 → 907 | 818 → 820 | 692 → 699 | 2.274M → 2.273M | 65.4 → 65.6 |

Notes on the table:
- **Rain and snow counts** belong to 6A's weather. In "Heavy snow" the snowfall itself is 6D's improvement: 2,400 flakes before, 7,000 after.
- **Game CPU** is Godot's process time per frame, which on llvmpipe includes waiting for the software renderer.

### Native: Godot 4.4.1, Compatibility renderer (OpenGL 3.3), llvmpipe (software), 1280×720

- **Data:** `perf/effects/native-llvmpipe-effects-on.jsonl` and `-off.jsonl`.
- **CPU vs GPU:** the native run reports render CPU and "GPU" time separately, but on llvmpipe both are CPU work.

| Scene | Frame p50 ms | p95 ms | Render CPU ms | Render "GPU" ms | Draw calls | Video mem MB |
|---|---|---|---|---|---|---|
| Village | 499 → 521 | 649 → 602 | 484 → 499 | 488 → 499 | 543 → 551 | 47.8 → 48.0 |
| Forest (autumn) | 569 → 667 | 620 → 783 | 573 → 625 | 575 → 627 | 329 → 331 | 46.9 → 47.2 |
| Countryside | 483 → 540 | 570 → 628 | 467 → 540 | 471 → 542 | 307 → 309 | 46.9 → 47.2 |
| Coastline | 375 → 445 | 423 → 507 | 358 → 395 | 383 → 419 | 259 → 260 | 47.8 → 48.1 |
| Campfire (night) | 459 → 468 | 523 → 505 | 452 → 454 | 456 → 452 | 621 → 626 | 47.3 → 47.6 |
| Maximum zoom | 689 → 694 | 738 → 763 | 677 → 674 | 678 → 674 | 361 → 362 | 46.9 → 47.2 |
| Heavy snow | 462 → 465 | 577 → 578 | 453 → 468 | 451 → 465 | 545 → 553 | 48.0 → 49.7 |
| Autumn wind | 590 → 636 | 671 → 736 | 586 → 624 | 589 → 626 | 330 → 331 | 47.7 → 49.4 |
| Storm | 508 → 523 | 545 → 617 | 514 → 508 | 513 → 506 | 549 → 553 | 48.3 → 50.0 |

### Reading it
- **Draw calls:** +0 to +8 per scene. Each particle system is one draw, plus its update pass; fires out of range draw nothing.
- **Triangles:** unchanged within noise. Particles are two triangles each, so even 7,000 flakes add only about 14k triangles, against frames of 0.7–2.3M triangles.
- **Video memory:** +0.2–0.4 MB for the effects. Heavy snow and storms add +1.7 MB, for the larger snow buffer.
- **Frame time on llvmpipe:** in the nine effects scenes, the median frame is about **+8% slower** in the browser (range +2% to +10%), with similar figures natively.
  - **Why:** a software rasterizer pays for every blended pixel, so effects cost much more there than on a GPU.
  - **Standard scenes without many particles** moved by −1% to +2%, within noise.
  - **Not measured:** the cost on real GPUs, which should be much smaller, but no GPU was available here.
  - **If it matters on low-end devices:** `?effects=low` halves every count.
- **Download size:** the effects add code and two small shaders, with no textures or sounds. Both builds use the same 9,400,129 B gzipped engine.

| Measure | Before (main at `0eee5b9`) | After | Change |
|---|---|---|---|
| `index.pck` raw | 10,954,832 B | 10,973,520 B | **+18.7 KB** |
| `index.pck` gzipped | 8,977,893 B | 8,995,716 B | **+17.8 KB** |

- **Loading:** first frame came after 17.7 s (effects off) and 18.4 s (on), within run-to-run variation.

## 4. Regression tests

- **Smoke test:** `tools/smoke_test.gd` has a 6D check: "leaves in autumn only, dust in dry daylight only, embers on lit fires, and nothing piling up". It also checks that `--effects=0` makes no effects at all.
- **Results by mode:**

| Mode | Checks passed | Failed |
|---|---|---|
| Default | 361 | 0 |
| `--effects=0` | 361 | 0 |
| `--weather=0` | 361 | 0 |
| `--ambience=0` | 361 | 0 |
| `--lod=0` | 359 | 0 |
| `--renderOpt=0` | 357 | 0 |
| `--roads=0` | 353 | 0 |
| `--terrain=0` | 355 | 0 |

- **Why the counts differ:** some modes run a few different checks.
- **Bug found and fixed (in the test):** with `--weather=0` the 6D check failed once. It expected no motes in heavy rain, but with weather off it never rains, so that condition can't be tested. It now applies only when there is weather. The game itself was fine.
- **Separate runs:** each mode was also re-run alone. Two smoke tests at once share one save file and disturb each other's reload checks.

- **Weather and ambience:** both read their own state as before. The effects only read 6A's wind and weather and 6C's forest measure. They change neither, and add no sound.

## 5. Files changed

| File | Change |
|---|---|
| `game/scripts/effects.gd` | **New.** The effects controller: leaves, motes, road dust, embers, limits and `?effects=` flags |
| `game/shaders/leaf.gdshader` | **New.** Tumbling leaf shape |
| `game/shaders/snowflake.gdshader` | **New.** Round, swaying snowflake that fades near the camera and in the distance |
| `game/scripts/weather.gd` | Snow: more flakes, a steady fall, new shader and a zoom-aware emission box. With `?effects=0` the 6A snow is unchanged |
| `game/scripts/main.gd` | Parses `?effects=`, creates the controller, and turns off the old CPU leaves when effects are on |
| `game/scripts/campfire.gd`, `structure.gd`, `player.gd` | Embers on campfires, torch posts and the player's torch |
| `game/scripts/perf_bench.gd` | `?fxbench=1` scenes, and effect particle counts in every result |
| `game/tools/effects_shots.gd` | **New.** Before/after screenshot tool |
| `game/tools/smoke_test.gd` | 6D checks |
| `perf/effects/` | Screenshots, particle counts and benchmark data |

## 6. Known limitations

- **Snow on snow:** white flakes over snowy ground are hard to see by nature. They read best against trees, roofs and roads.
- **Road dust:** deliberately faint; it is mainly visible in wind.
- **Leaves:** they don't collide; they fade out near the ground rather than landing.
- **Embers:** they stop emitting beyond 55 m. At maximum zoom, distant village fires show no embers.
- **Performance:** measured only on a software renderer (see section 3).

## How to compare

- **Browser:** open the game normally, then with `?effects=0`. `?effects=low` gives half density.
- **Native:** pass `--effects=0`.
- **Benchmark:** `?bench=1&perf=1&fxbench=1`, with and without `&effects=0`.
