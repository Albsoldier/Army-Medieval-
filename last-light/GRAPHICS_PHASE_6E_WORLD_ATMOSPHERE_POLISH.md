# Phase 6E: world atmosphere polish

## Git baseline and branch

- **Baseline:** `main` at `54761f4` (the merge of #60). I checked it before starting.
- **Branch:** `claude/atmosphere-6e`.
- **Working tree:** clean, with no open pull requests and no unmerged work.
- **Status:** not merged, and there's no pull request. It's waiting for your review.

**Phases integrated in that baseline**

| Phase | Merged | What it brought |
|---|---|---|
| 6A dynamic weather | #57 | `weather.gd`: 7 weather states that follow the days and seasons, a 25 s transition, rain and snow particles, wind, wet surfaces, fog, mist and lightning |
| 6B | not implemented | Skipped on purpose (animals and bridges); not added here |
| 6C ambient audio | #58 | `ambience.gd`: 13 looping layers plus thunder on their own buses, fading by real time and following place, weather, time and season |
| 6D environmental effects | #59, #60 | `effects.gd`: falling leaves, motes, road dust and embers; denser 6A snow; `?effects=0` |
| Day/night and seasons | earlier | `main.gd`: a 16-minute day, dusk 96 s, dawn 77 s; 3 days per season, the season changing at the day's rollover |

**No new major systems.** No controller was added: the work is fixes inside the existing weather, ambience and effects controllers, one setting, and test tools.

## 1. How it was reviewed

**Reading the controllers side by side** found the first problem.
- **Wind:** it was worked out three different ways.
  - 6A's rain and snow drifted at `(wind − 0.6) × 2.4` m/s.
  - 6D's leaves, dust and embers used `0.3 + 2.2 × windy`.
  - 6C's sound had its own "windy" measure.
- **Effect of that:** in light snow, the flakes drifted about three times faster than leaves or embers would.

**Measuring, rather than judging by eye.** A new probe, `tools/atmosphere_probe.gd`, plays 15 transitions one after another, in real time at 30 fps:
- **The transitions:**
  - every weather change in summer;
  - autumn storm in and out (forest);
  - light to heavy snow and back to clear;
  - spring rain in and out;
  - dusk and dawn by the game's own clock;
  - autumn turning to winter at the day's rollover.
- **What it records every frame:**
  - the weather's values;
  - fog depth;
  - sun, ambient light and sky brightness;
  - the ground's season values;
  - each particle system's density;
  - every ambient sound's volume;
  - duplicate sounds, objects and memory.
- **Per transition it reports:**
  - the largest change from one frame to the next (a pop, flicker or sudden disappearance shows as a big one);
  - what is still there once it settles.

I ran it on `main` and on the branch. Results: `perf/atmosphere/probe-before-main.jsonl` and `probe-after.jsonl`.

**Real time matters.** The ambient sound fades by the real clock, so a faster-than-real headless run makes the sound look slower than it is. The probe runs with `--max-fps 30` for that reason.

## 2. What was found, and fixed

| # | Problem (measured on `main`) | Fix |
|---|---|---|
| 1 | **Three different winds** (see above) | `weather.gd` gains `wind_drift()` and `windy()`, the one wind. Effects (leaves, motes, dust and embers, at 0.45× its pull) and the ambience now read it. Rain and snow already used it. The smoke test checks that embers bend in exactly the storm wind's direction. |
| 2 | **Effect densities stepped** twice a second. When rain started or night fell, motes jumped by up to **9.6%** of their maximum in one frame. | Densities are still decided twice a second, but now **ease** towards the target every frame (about 1.5 s). The largest step is now **0.9%**. |
| 3 | **Season change at dawn was a switch.** The ground turned white in one frame, leaves dropped by 33% of their maximum and motes by 25% in one frame, and the winter wind sound jumped in. | <ul><li>**Ground:** the snow, autumn and summer colours fade over **20 s** (`world.fade_terrain_season()`).</li><li>**Sound:** winter and autumn blend over **15 s**.</li><li>**Effects:** they ease (fix 2).</li><li>**Largest one-frame steps after the fix:** ground snow 1.00 → **0.003**, leaves 0.33 → 0.08, motes 0.25 → 0.06, winter wind sound 0.080 → **0.007**.</li></ul>See `perf/atmosphere/season_change_transition.png`. |
| 4 | **A step in the wind sound at the day's rollover.** The "morning calm" started abruptly at midnight on the clock (0.037 of the gain in one frame). | The calm now rises through the dawn and settles by mid-morning, continuous across the rollover. |
| 5 | **The day's light was set twice a frame:** by the clock, then again by the weather. The second pass replaced the first with the same result. | The weather sets the light only when the clock hasn't already, which happens in menus, where the clock stops. Lightning and transitions are unchanged. |

### What was already fine (measured, no change)

- **Fog:** it moves at most 0.1 m of depth per frame in any weather change (0.4 m at the season's change). It doesn't move at dusk or dawn.
- **Light and sky:** outside lightning, the sun's energy moves at most 0.0012 per frame (of about 1.0) and the sky's brightness 0.0016 per frame.
- **Lightning:** it lights the scene for about 0.2 s by design. Its flashes are the only larger steps in the ambient light (0.13), in storms only.
- **Rain density:** at most 0.4% of the maximum per frame.
- **Snow density:** at most 2.8% of the maximum per frame, at the very start and end of a snowfall, where the curve that thickens light snow is steepest. Otherwise 0.1%.
- **Particles already falling:** when the rain or snow stops, new particles stop at once, but those already falling finish their fall, so nothing vanishes in mid-air.
- **Sound:** every layer fades by at most 0.02 of its gain per frame. Nothing pops.
- **No duplicate sounds:** no looping sound ever played twice at once, in any transition.
- **Nothing lingers:** 20 s after a weather settles, the rain, snow and their sounds are gone.
  - **Wet ground:** it dries slowly on purpose (a quarter of the speed it gets wet).
  - **Thunder:** it may still roll for a few seconds after the last strike.
- **Fog and weather:** they share one fog, which the weather moves in and out. No second fog layers on top.

## 3. Location and season checks

`tools/atmosphere_shots.gd` renders 16 scenes from the same spots and camera on `main` and on the branch (`perf/atmosphere/*.jpg`, before | after). It records which sounds and particles are active in each (`shots-before-main.txt` and `shots-after.txt`).

| Scene | Particles | Ambient sound playing (gain) |
|---|---|---|
| Summer, clear, village | motes 165, embers 102 (7 fires) | village 1.0, forge 0.84, soft wind 0.62, forest 0.04 |
| Summer, light rain, village | rain 1,200 | light rain 1.0, rain on roofs 0.42, soft wind 0.51 … |
| Summer, heavy rain, coast | rain 3,200 | heavy rain 0.9, shore 0.53, sea 0.48, strong wind 0.53 |
| Summer, storm, village | rain 4,000, embers 102 | heavy rain 1.0, roofs 1.0, strong wind 1.0, village 0.5 |
| Summer, fog, countryside | none | soft wind 0.54, forest 0.14 |
| Autumn, clear, forest | leaves 168, motes 82 | soft wind 0.6, forest 0.19 |
| Autumn, storm, forest | leaves 309, rain 4,000 | heavy rain 1.0, strong wind 1.0, forest 0.43, rain on leaves 0.36 |
| Winter, light snow, village | snow 2,837 | snowy wind 0.75, village 1.0, forge 0.84 |
| Winter, heavy snow, forest | snow 7,000 | snowy wind 1.0, strong wind 0.26 |
| Spring, clear, countryside | motes 99 | soft wind 0.54, forest 0.14 |
| Spring, rain, river | rain 1,200 | light rain 1.0, river 0.93, shore 0.76 |
| Spring, morning mist, village | motes 99, embers | village, forge, soft wind 0.44 (the morning calm) |
| Night, village campfire | embers 102 | soft wind 0.42, forge 0.32 (quieter at night); no village work |
| Lighthouse, dusk | motes 99 | soft wind 0.65, river 0.29, shore 0.22, sea 0.15 |
| Ruins, autumn rain | leaves 172, rain 1,200 | light rain 1.0, soft wind 0.57 |
| Maximum zoom, storm | rain 4,000, embers on the 7 fires in range | as the village storm |

**Reading it**
- **Each place sounds like itself:**
  - sea and shore only at the coast;
  - the river only at fresh water;
  - village work only in the village, by day;
  - the forge strongest near it;
  - the cold wind only in winter.
- **Embers:** only fires within 55 m of the camera emit.
- **No excess:** the most layers playing at once is 9, in the village in heavy rain. There are 14 players in all, made once.
- **Before and after look alike:** that is expected, since 6E changes how things move and change, not how they look at rest.
  - **The one visible difference:** storm leaves now drift with the same wind as the rain.
- **Lighthouse:** the river layer plays faintly (0.29) from the shallow water around the spit. It is plausible there, so it was left; see section 9.

## 4. Transition results (branch, real time)

| Transition | Largest one-frame change | Duplicate sounds | Still there after it settles |
|---|---|---|---|
| Clear → light rain | rain sound 0.020, motes 0.009, fog 0.1 m | 0 | — |
| Light → heavy rain | rain sounds 0.015 | 0 | — |
| Heavy rain → storm | rain sound 0.013 (lightning flashes by design) | 0 | — |
| Storm → clear | rain sound 0.020, motes 0.009 | 0 | nothing (wet ground drying) |
| Clear → fog → clear | motes 0.014, fog 0.1 m | 0 | nothing |
| Autumn storm in and out (forest) | rain sound 0.020, leaves 0.005 | 0 | nothing |
| Light → heavy snow → clear | snowy wind 0.009 | 0 | nothing |
| Spring rain in and out | rain sound 0.020 | 0 | nothing |
| Dusk (96 s) | motes 0.009 | 0 | — |
| Dawn (77 s) | soft wind 0.037 (fixed by fix 4, after this run) | 0 | — |
| Autumn → winter at dawn | ground 0.003, leaves 0.08, motes 0.06, snowy wind 0.007 | 0 | — |

The before/after comparison per transition is in section 2.

**Memory and allocation during transitions.**
- **No object pile-up:** across all 15 transitions, the game's object count changed by −8 to +8 in each, and by +58 over the whole run, from chunks loaded by moving between village and forest.
- **Memory:** static memory rose by about 1.3 MB per transition in both `main` and the branch. That is the probe's own frame log. See the long run in section 6.

## 5. Performance

> **Software renderer only.** Every figure here is from **llvmpipe** (Mesa's CPU renderer), in Chromium + ANGLE and natively. No real GPU was available, so there are **no real-GPU results**. Frame times on llvmpipe vary ±10–15% between runs, and "GPU time" on it is also CPU work. Draw calls, triangles, particle counts, sound players and memory are exact.

### Browser: Chromium + ANGLE, WebGL 2, llvmpipe, 1280×720

- **What ran:** `?bench=1&perf=1&atmobench=1`, in three runs, back to back.
  - `main` (before);
  - the branch (after);
  - the branch with `&atmosphere=light`.
- **Data:** `perf/atmosphere/web-llvmpipe-{before,after,light}.json`.

| Scene | Frame p50 ms (before / after / light) | p95 ms | Game CPU ms | Draw calls | Triangles | Particles (before / after / light) | Sound players playing | Video mem MB |
|---|---|---|---|---|---|---|---|---|
| Village, clear | 539 / 545 / 605 | 587 / 702 / 678 | 537 / 560 / 606 | 554 / 554 / 554 | 1.68M | 273 / 273 / 136 | 15 | 56.5 / 56.5 / 55.8 |
| Village, heavy rain | 556 / 574 / 632 | 646 / 643 / 725 | 558 / 581 / 619 | 552 / 553 / 553 | 1.68M | 3,302 / 3,302 / 1,651 | 20 | 56.5 / 56.5 / 55.8 |
| Village, night | 645 / 636 / 605 | 738 / 776 / 696 | 650 / 633 / 628 | 632 / 633 / 632 | 2.04M | 108 / 108 / 54 | 14 | 56.5 / 56.5 / 55.8 |
| Village, 30 soldiers (light rain) | 750 / 717 / 741 | 868 / 913 / 782 | 743 / 744 / 696 | 609 / 609 / 610 | 1.92M | 1,302 / 1,302 / 651 | 19 | 65.9 / 65.9 / 65.2 |
| Dense forest, autumn wind (heavy rain) | 726 / 727 / 750 | 851 / 794 / 805 | 724 / 705 / 729 | 335 / 334 / 334 | 1.81–1.85M | 3,446 / 3,442 / 1,719 | 17 | 55.7 / 55.7 / 55.0 |
| Dense forest, storm | 752 / 720 / 766 | 848 / 797 / 833 | 758 / 724 / 761 | 333 / 332 / 333 | 1.84M | 4,309 / 4,309 / 2,154 | 15 | 55.7 / 55.7 / 55.0 |
| Coast, heavy rain | 457 / 399 / 483 | 514 / 457 / 576 | 482 / 407 / 491 | 262 / 263 / 263 | 0.75M | 3,200 / 3,200 / 1,600 | 19 | 56.6 / 56.6 / 55.8 |
| Winter snowfall | 621 / 508 / 546 | 700 / 556 / 688 | 581 / 513 / 561 | 554 / 554 / 554 | 1.66M | 2,939 / 2,939 / 1,469 | 17 | 57.8 / 57.8 / 56.1 |
| Heavy snow | 628 / 558 / 602 | 686 / 613 / 630 | 608 / 538 / 577 | 552 / 552 / 553 | 1.66M | 7,102 / 7,102 / 3,551 | 17 | 57.8 / 57.8 / 56.1 |
| Maximum zoom, storm | 795 / 756 / 779 | 938 / 808 / 837 | 792 / 759 / 756 | 582 / 582 / 582 | 1.59M | 4,102 / 4,102 / 2,051 | 18 / 19 / 19 | 58.2 / 58.2 / 56.4 |

Notes on the table:
- **Particles** are rain, snow, leaves, motes, dust and embers together.
- **Sound players** counts everything playing: ambient layers, fire crackles, the day or night loop and music.
- **Texture memory:** 18.3–19.3 MB, the same in all three.

### Native: Godot 4.4.1, Compatibility (OpenGL 3.3), llvmpipe, 1280×720

- **Data:** `perf/atmosphere/native-llvmpipe-{before,after}.log`.
- **CPU vs GPU:** the native run reports render CPU and "GPU" time separately, but on llvmpipe both are CPU work.

| Scene | Frame p50 ms (before / after) | p95 ms | Render CPU ms | Render "GPU" ms | Draw calls | Video mem MB |
|---|---|---|---|---|---|---|
| Village, clear | 467 / 460 | 546 / 524 | 418 / 437 | 419 / 436 | 550 / 550 | 48.0 |
| Village, heavy rain | 506 / 442 | 544 / 545 | 479 / 436 | 479 / 437 | 550 / 551 | 48.0 |
| Village, night | 498 / 499 | 539 / 571 | 505 / 464 | 501 / 462 | 630 / 630 | 48.0 |
| Village, 30 soldiers | 526 / 485 | 573 / 616 | 520 / 500 | 500 / 484 | 607 / 607 | 57.5 |
| Forest, autumn wind | 548 / 600 | 615 / 651 | 536 / 560 | 538 / 563 | 330 / 330 | 47.2 |
| Forest, storm | 536 / 553 | 648 / 672 | 525 / 549 | 529 / 553 | 329 / 329 | 47.2 |
| Coast, heavy rain | 377 / 375 | 424 / 438 | 341 / 327 | 366 / 350 | 260 / 261 | 48.1 |
| Winter snowfall | 422 / 385 | 470 / 478 | 396 / 374 | 393 / 371 | 553 / 553 | 49.4 |
| Heavy snow | 396 / 392 | 476 / 488 | 383 / 381 | 382 / 379 | 552 / 551 | 49.4 |
| Maximum zoom, storm | 502 / 562 | 628 / 608 | 502 / 529 | 500 / 529 | 580 / 580 | 49.7 |

### Reading it

- **6E costs nothing measurable.**
  - **Browser:** the branch's median frame is 4% faster than `main` (range −18% to +3%).
  - **Native:** scenes go both ways, −13% to +12%.
  - **Both are within this renderer's noise.**
  - **Draw calls, triangles, particle counts, video and texture memory:** unchanged.
- **Browser runs include one-pass lighting?** No. The browser builds were exported before fix 5, so they don't include it; the native runs do. Its saving is a few dozen microseconds of script per frame, too small to see here.
- **"Weather effects: light":** it halves every particle count and saves 0.7–1.7 MB of video memory.
  - **On llvmpipe it is not faster:** median +7%, which is noise.
  - **Why:** frame time on a CPU renderer is dominated by the scene's geometry and shadows (1.6–2.3M triangles, 260–700 draw calls), not by particles. Particles add 0 to 8 draw calls in all.
  - **Why keep it:** it's for weak GPUs, where blending many particles costs more. That couldn't be measured here.
- **No optimization beyond fix 5 was justified by these measurements:**
  - update frequencies are already low: weather every frame but cheap; ambience looks around twice a second and steps volume ten times a second; effects decide twice a second;
  - sound players are made once, with silent ones stopped;
  - no textures or shaders were added.
- **Download:** `index.pck` raw is 10,975,424 → 10,978,912 B (**+3.5 KB**), gzipped 8,996,832 → 9,000,574 B (**+3.7 KB**). The engine (`index.wasm.gz`, 9,400,129 B) is unchanged.
- **Loading** (browser, to the first frame): 14.9 s before, 14.1 s after, 14.6 s light, within run-to-run variation.

## 6. Browser and native QA

| Check | Result |
|---|---|
| Godot 4.4.1 Compatibility, native Linux (llvmpipe) | Runs; benchmarks, screenshots and probe ran without script errors |
| Browser WebGL 2, Chromium (ANGLE on llvmpipe) | Runs; three benchmark runs and the audio test with **no page errors** |
| Shader compilation | No new shaders; existing ones compile on both |
| Particle rendering | Screenshots: rain, snow, leaves, motes and embers draw as before |
| Audio before interaction | The Web Audio context is **suspended until the first click**, then **running** (`perf/atmosphere/browser-audio-test.json`) |
| Tab switching | Tab hidden and frozen for 5 s, then back: the context stays **running**, with the same 14 players and the same layers |
| Weather in the browser | A storm page plays heavy rain, strong wind and the forest, with no errors |
| Weather and audio transitions | Section 4 (probe) |
| Memory stability, long run | 13.3 min in real time through all 15 transitions (the probe without its frame log): see the notes below the table |
| Windows export | **Not available.** The project has only a Web export preset, and only the web export templates are installed here. Not tested. |
| Real GPU | **Not available** here; see section 5. |

**Long-run memory, in detail:** no script errors in the 13.3 minutes.
- **Weather changes in one place:** static memory moved by −0.04 to +0.02 MB per transition, and objects by −8 to +8.
- **Moving between places:** memory rose only when the run moved between the village and the forest (+5.3 and +5.5 MB, chunks and grass loading).
- **The season's change:** +1.7 MB (vegetation rebuilt for winter).
- **Warm-up:** +2.3 MB in the first transition.
- **Whole run:** +15.6 MB, all from the world loading places. Objects went 4,547 → 4,605.
- **Conclusion:** the atmosphere itself allocates nothing as it changes.

## 7. Regression

**Smoke test** (`tools/smoke_test.gd`, which plays several in-game days offline).
- **New 6E check:**
  - the effects follow the weather's wind;
  - "light" halves rain and leaves, and "full" restores them;
  - the ground fades into a new season;
  - densities ease (6% of the way in one frame);
  - the game's random numbers are untouched.
- **Existing checks:** cover movement, combat, AI, stamina and health, world generation, terrain collision, water, save and reload, the weather schedule and every earlier phase.

| Mode | Checks passed | Failed | Script errors |
|---|---|---|---|
| Default | 362 | 0 | 0 |
| `--effects=0` | 362 | 0 | 0 |
| `--weather=0` | 362 | 0 | 0 |
| `--ambience=0` | 362 | 0 | 0 |
| `--lod=0` | 360 | 0 | 0 |
| `--renderOpt=0` | 358 | 0 | 0 |
| `--roads=0` | 354 | 0 | 0 |
| `--terrain=0` | 356 | 0 | 0 |
| `--atmosphere=light` (new) | 362 | 0 | 0 |

- **One more check than 6D:** the new 6E check, which every mode now runs.
- **Why the counts differ:** some modes run a few different checks.
- **How they ran:** each mode on its own, one after another.

**What 6E doesn't touch**
- **Gameplay, networking and storage:** gameplay code, multiplayer, saves, Cloudflare Workers and Turso are unchanged.
- **Weather schedule:** `_scheduled()` is unchanged; the same island has the same weather on the same day and hour.
- **Day/night clock:** unchanged.
- **Season rollover time:** unchanged; only how the ground looks while it turns.
- **No new features:** no wildlife, bridges or other skipped features.

## 8. Files changed

| File | Change |
|---|---|
| `game/scripts/weather.gd` | `wind_drift()` and `windy()` (the one wind); `set_quality()`; sets the light only if the clock hasn't this frame |
| `game/scripts/effects.gd` | Reads the weather's wind; densities ease every frame; `set_quality()`, embers included |
| `game/scripts/ambience.gd` | Reads the weather's windiness; winter and autumn blend over 15 s; the morning calm is continuous through the dawn |
| `game/scripts/world.gd` | `fade_terrain_season()` and `terrain_season()`: the ground fades into a new season |
| `game/scripts/main.gd` | Fades the ground at the season's change; the "Weather effects: full / light" setting (Settings dialog, `settings.cfg`, `?atmosphere=`); the light set once a frame |
| `game/scripts/perf_bench.gd` | `?atmobench=1` (the brief's ten scenes); sound players playing in every result |
| `game/tools/atmosphere_probe.gd` | **New.** Frame-by-frame transition probe |
| `game/tools/atmosphere_shots.gd` | **New.** 16 before/after scenes |
| `game/tools/smoke_test.gd` | 6E check; the 6D check lets eased densities settle |
| `perf/atmosphere/` | Screenshots, probe results, benchmarks, audio test, chart |

**The new setting**
- **Where:** Settings → "Weather effects: full / light", kept in `user://settings.cfg` (`view/atmosphere`).
- **Developers:** `?atmosphere=light|full` (or `--atmosphere=`) overrides it for the session.
- **Kept as they were:** `?weather=0`, `?effects=0`, `?effects=low`, `?ambience=0` and the others.

## 9. Known limitations

- **Trees and grass change at once when the season turns.** Only the ground, the sound and the effects fade. The trees' and grass's season colours are built into their batched meshes, and fading them would mean rebuilding them over and over.
- **Rain may fall into the first winter morning.** If the autumn weather was rain when the season turns, it fades out over the weather's 25 s transition while the ground turns white. The weather keeps its own schedule.
- **Lighthouse river sound:** a faint river layer plays at the lighthouse, from the shallow water around the spit (section 3).
- **"Light" shows no gain on llvmpipe;** its benefit on weak GPUs is untested.
- **No real-GPU or Windows results** (section 6).

## 10. Remaining issues

- **Thunder after a storm:** it can roll for a few seconds after the storm has passed. It's the last strike's delayed sound, by design.
- **Lightning flicker:** each flash lights the scene for about 0.2 s, by design. In the probe it is the only fast change in the light.

## 11. Recommendations

1. **Measure on a real GPU,** low-end and integrated if possible, with `?bench=1&perf=1&atmobench=1`, with and without `&atmosphere=light`. That would tell whether the light setting earns its place, and whether particles matter there at all.
2. **Fade the trees and grass between seasons** later, if wanted. It would need a season blend in the vegetation shaders rather than rebuilt meshes, so it's a larger change than this pass.
3. **Run `tools/atmosphere_probe.gd`** after any future weather, sound or effects change. It catches pops, steps and leftovers in a few minutes.

## How to compare

- **Before and after:** `main` against this branch. There's no 6E switch, since these are fixes; the 6A, 6C and 6D switches (`?weather=0`, `?ambience=0`, `?effects=0`) still work.
- **Light setting:** `?atmosphere=light`.
- **Benchmark:** `?bench=1&perf=1&atmobench=1`.
- **Probe:** `godot --headless --path last-light/game --max-fps 30 --script res://tools/atmosphere_probe.gd`.
