# Phase 6A: dynamic weather

## Git baseline and branch

- **Branch:** `claude/weather-6a`, from `main` at `ae729ce` (the merge of #56).
- **What `main` contains:** every Phase 5 change, including 5E.1 (rendering optimisation) and 5E.2 (LOD and distance). I checked that #56 was merged; nothing depends on an unmerged branch.
- **Working tree:** clean before starting.
- **Status:** not merged, and there's no pull request. It's waiting for your review.

**What existed before**
- **Day and night:** `main.gd` keeps a real clock: 16-minute days, with `_update_lighting()` setting the sun, sky, fog colour and ambient light each frame. **Weather integrates with it without changing it.**
- **Seasons:** three days each.
- **Old weather:** one `CPUParticles3D` drifted snowflakes in winter and leaves in autumn.
- **Wind:** a `TIME`-based sway in the leaf and grass shaders.
- **Fog:** a fixed distance fog from 32 m to fully fogged at 120 m.
- **Not present:** no weather states, no rain and no lightning.

**What 6A adds** (visual only):
- **Six weathers,** with smooth changes between them: clear, light rain, heavy rain, storm, fog and snow.
- **Rain:** slanting streaks; wet, darker, glossier ground, rock, wood, leaves and buildings; puddles in ruts and hollows; splashes on the ground and rings on the water.
- **Storms:** stronger wind, a dark overcast sky and occasional lightning.
- **Fog:** closer fog, plus low mist in the morning, on the coast and in the forest.
- **Snowfall:** light and heavy, built into winter.
- **Wind:** stronger sway and a lean in trees, bushes and grass.
- **Off switch:** `?weather=0` is the game exactly as before.

> **Hardware.** All performance numbers are from **Mesa llvmpipe, a software rasteriser running on the CPU**, in Chromium (ANGLE, WebGL 2) and natively (OpenGL 4.5, Linux). **These are not GPU results.** No real GPU and no Windows machine were available.

## 1. Architecture

**`scripts/weather.gd` (new): the weather controller.** `main.gd` creates one, and it drives everything else.

**States.** Each weather is a set of targets:

| Target | Meaning |
|---|---|
| `rain`, `snow` | particle density, 0–1 |
| `wind` | sway multiplier (1 = as before) |
| `cloud` | overcast, 0–1 |
| `fog` | how close the fog comes |
| `wet` | wetness |
| `storm` | lightning |
| `mist` | low mist |

- **Transitions:** current values move towards the targets over `TRANSITION` (25 s, configurable; `?weatherFade=5` for 5 s). Nothing switches abruptly.
- **Drying:** things dry four times slower than they get wet, so the ground stays wet after the rain.
- **Winter:** has its own "light snow" state, the light snowfall winter always had.

**Which weather, when.**
- **The schedule:** a hash of the island's seed, the day and the quarter of the day, with odds per season:
  - spring: some showers and fog;
  - summer: mostly clear, the odd storm;
  - autumn: wetter and foggier;
  - winter: light snow, heavy snow or fog, never rain.
- **It can change four times a day,** using `main.clock` and `main.day` read-only.
- **No changes needed elsewhere:**
  - **No new time system:** it reads the clock that already exists.
  - **Everyone sees the same weather:** every player on the same island and day sees the same weather.
  - **Saves unchanged:** nothing is saved; loading a game recomputes it.
- **Random numbers:** the controller has its own random number generator for lightning, so the game's random numbers are untouched. The smoke test checks this.

**Particles.**
- **One `GPUParticles3D` for rain and one for snow,** made once and following what the camera looks at. Both are supported by the Compatibility renderer, including WebGL 2.
- **Density:** set with `amount_ratio`. Nothing is created or freed as the weather changes, and the effects die away cleanly when it clears.
- **Rain:** 4,000 drops at most.
  - **Streaks:** drawn by the new `shaders/rain.gdshader` as thin streaks turned to face the camera around their own direction of fall, so they slant with the wind.
  - **Fill rate:** soft edges, no lighting, no depth writes.
  - **Zoom:** wider far away so they don't flicker below a pixel. Zoomed out, the rain starts higher and spans a deeper band, so it fills the air between the high camera and the ground.
- **Snow:** 2,400 flakes at most, round and soft. A light snowfall is 720, close to the 700 winter always had.
- **Near the camera:** both fade out right in front of it, so no large square crosses the view.

**Global shader uniforms** (`project.godot` `[shader_globals]`): `weather_wind`, `weather_lean`, `weather_wind_dir`, `weather_wet`, `weather_rain`, `weather_mist`, `weather_mist_near` and `weather_mist_color`.
- **One place:** the controller sets them once a frame; every shader reads them, with no per-object updates.
- **Their defaults (wind 1, everything else 0) leave every shader's output exactly as before.**

**Light.** `main.gd`'s `_update_lighting()` sets the day's light as before, then calls `weather.apply_light()`, which adds on top of those fresh values (so nothing builds up from frame to frame):
- **overcast:** a dimmer, greyer sun, softer shadows (`shadow_opacity`), a grey sky and greyer ambient light;
- **fog:** closer distance fog;
- **lightning:** short flashes.

**Buildings.** The plain building materials (`Art.vertex_colour_material`, `Structure._building_material`) are adjusted when the wetness changes. The village models' `village.gdshader` reads the wetness itself.

**Developer options** (the existing `?name=value` / `--name=value` system):

| Option | Effect |
|---|---|
| `?weather=clear`, `light_rain` (or `rain`), `heavy_rain`, `storm`, `fog`, `snow` | Holds that weather |
| `?weather=auto` | The default: follows the days |
| `?weather=0` | No weather system: the game exactly as before, with the old seasonal snowflakes and leaves |
| `?weatherFade=5` | A change of weather takes 5 s |
| `?weatherbench=1` | The weather benchmark scenes |

## 2. Rain

- **Streaks:** light rain is 1,200 drops; heavy rain 3,200; a storm 4,000. They slant with the wind and drift in from upwind.
- **Colour:** a pale grey by day and dim at night, briefly lighter during lightning.
- **Wet ground** (`terrain_detail.gdshader`):
  - **Wet look:** darker, and the roughness drops, so the light catches it.
  - **Not affected:** ground under snow and the already-wet sea floor.
- **Puddles:** in the ruts and hollows of roads, trails and bare earth, on flat ground. They fill as it gets wetter: dark, smooth (no surface relief) and glossy.
- **Splashes:** a small ring of spray wherever a drop lands, near the camera, on flat ground.
- **Water** (`water_detail.gdshader`): rings spreading where drops land near the camera, and rougher ripples in the wind.
- **Rock, wood, trunks, leaves, grass and buildings:** a little darker and glossier when wet.
- **Cost:** all in shaders, no extra objects. When dry the work is skipped (branches on uniforms).

## 3. Storms

- **Rain and wind:** full rain, and wind at 3× the normal sway, with trees, bushes and grass leaning away from the wind.
- **Sky:** dark overcast and a grey sky; softer shadows.
- **Lightning:** every 7–18 s:
  - **The flash:** a short flash of light over the whole scene (ambient light and sky), with a second, weaker pulse a moment later. It's capped, never a white screen.
  - **The bolt:** a jagged bolt far off (110 m), visible where there's an open horizon (mostly in first person).
  - **No thunder:** there's no audio in this phase.

## 4. Fog and mist

- **Weather fog:** the existing distance fog, closer.
  - **Fog colour:** the fog takes the sky's grey.
  - **Keeping the player clear:** it starts **just beyond what the camera looks at, at every zoom** (3 m past the camera's distance to the player) and is dense about 34 m further on.
  - **Result:** the player, the village and what's around them stay clear, while the distance fades. Because it is Godot's own fog, it applies to everything equally, with no visible boundary.
- **Low mist** (terrain and water shaders):
  - **Where:** over low ground near sea level (coasts, shores) and in the forest.
  - **How:** blended into the fog's own colour after the lighting, so it's as bright by day as dark by night. It drifts slowly.
  - **When:** in fog weather, lightly in rain and snow, and as **morning mist** from dawn into the morning on dry days (from the existing clock).
- **Not used:** Godot's own height fog. It isn't distance-based, so it would fog the player standing in a low spot right in front of the camera.

## 5. Snowfall

- **Light snow:** winter's ordinary days, much as before.
- **Heavy snowfall:** the `snow` weather, with more flakes, more wind and closer fog.
- **Wind:** the flakes drift with it.
- **The winter look is unchanged:** snow cover, bare oaks, frozen water and the frosted rocks of the existing winter.
- **No new accumulation:** the terrain is already snow-covered in winter. Accumulation in other seasons would mean frosting every prop, which is set per prop when the season changes. So heavy snow outside winter (only possible with `?weather=snow`) falls without settling.
- **Unchanged:** terrain height, collision, movement, building placement and world generation.

## 6. Wind

- **What moves:** the existing sway of trees, bushes, leaves and grass (and their shadow proxies, so shadows move with them) is scaled by `weather_wind`.
- **Storms:** add a lean away from the wind.
- **Seasons:** bare winter oaks still hide their leaves; autumn colours are unchanged.
- **Cost:** one multiply in shaders, no per-object updates.
- **Default:** `weather_wind = 1` with no lean is exactly the old sway.

## 7. Screenshots

All in `perf/weather/`, at 1280×720, with the Compatibility renderer and a fixed frame rate for repeatability.

| Sheet | Shows |
|---|---|
| `weather-states.jpg` | **Every weather** (clear, light rain, heavy rain, storm, fog, snow) in five places: starting village, dense forest, coast, maximum zoom, minimum zoom |
| `weather-village-coast.jpg` | Each weather larger, over the village and on the coast |
| `weather-transitions.jpg` | **Each change**, at the start, after 2 s, 4 s and 6 s, with the change shortened to 6 s: clear → light rain, light rain → heavy rain, heavy rain → storm, storm → clear, clear → fog, clear → snow, snow → clear |
| `weather-lightning.jpg` | A storm just before and during a flash, from the game camera and in first person |

**What they show**
- **The changes are gradual,** with no jumps in particles, light or fog.
- **Drying is slower:** after storm → clear the ground is still drying when the sky has cleared.
- **The particles clean up:** when the weather clears, the counts drop to 0 (rain 0 and snow 0 after storm → clear and snow → clear).

## 8. Performance

### Browser: Chromium + ANGLE + WebGL 2 on **llvmpipe (software)**, 1280×720

- **What ran:** the standard scenes plus water scenes and the new weather scenes, first with `&weather=0`, then with weather, back to back, from the same build.
- **Weather during the standard scenes:** held clear, so they show the system's own cost.
- **Data:** `perf/weather/web-off.json`, `web-on.json`; `compare.py` prints this table.

| Scene | Weather | Particles | Draw calls | Triangles | p50 ms | p95 ms | Video MB | Texture MB |
|---|---|---|---|---|---|---|---|---|
| Village (weather scenes) | clear | 0 | 581 → 584 | 1.76 M → 1.76 M | 948 → 930 | 1250 → 1256 | 60.8 → 62.0 | 18.7 → 18.7 |
| Village | light rain | 1,200 | 547 → 548 | 1.69 M → 1.70 M | 698 → 693 | 801 → 763 | 60.8 → 62.0 | 18.7 → 18.7 |
| Village | heavy rain | 3,200 | 546 → 547 | 1.68 M → 1.69 M | 717 → 677 | 790 → 755 | 60.8 → 62.0 | 18.7 → 18.7 |
| Village | storm | 4,000 | 544 → 545 | 1.68 M → 1.68 M | 731 → 712 | 894 → 875 | 60.8 → 62.0 | 18.7 → 18.7 |
| Village | fog | 0 | 544 → 543 | 1.68 M → 1.68 M | 744 → 702 | 822 → 720 | 60.8 → 62.0 | 18.7 → 18.7 |
| Village (winter) | snow | 2,400 | 545 → 545 | 1.66 M → 1.66 M | 663 → 646 | 796 → 684 | 60.5 → 62.4 | 18.7 → 18.7 |
| Village + 30 soldiers | storm | 4,000 | 604 → 604 | 1.93 M → 1.94 M | 814 → 890 | 944 → 963 | 70.3 → 72.2 | 19.3 → 19.3 |
| Dense forest | storm | 4,000 | 367 → 369 | 1.75 M → 1.78 M | 1463 → 1393 | 1685 → 1622 | 60.4 → 62.3 | 18.7 → 18.7 |
| Coastline | storm | 4,000 | 251 → 256 | 0.71 M → 0.72 M | 492 → 516 | 577 → 589 | 61.3 → 63.2 | 19.0 → 19.0 |
| Maximum zoom | storm | 4,000 | 593 → 593 | 1.57 M → 1.58 M | 788 → 888 | 1413 → 1363 | 60.7 → 62.7 | 18.7 → 18.7 |
| Standard: village + 30 soldiers | clear | 0 | 605 → 605 | 1.89 M → 1.89 M | 742 → 774 | 817 → 868 | 64.2 → 65.4 | 19.3 → 19.3 |
| Standard: dense forest | clear | 0 | 353 → 359 | 1.79 M → 1.79 M | 819 → 872 | 1326 → 1492 | 43.8 → 45.1 | 18.4 → 18.4 |
| Standard: open countryside | clear | 0 | 342 → 327 | 1.67 M → 1.67 M | 682 → 654 | 1307 → 1042 | 44.1 → 45.3 | 18.2 → 18.3 |
| Standard: maximum zoom | clear | 0 | 598 → 598 | 1.62 M → 1.62 M | 842 → 837 | 989 → 903 | 64.2 → 65.4 | 19.3 → 19.3 |

(In the weather rows, "→" is the same scene without weather → with that weather.)

**Reading it**

| Measure | Cost of the weather |
|---|---|
| Draw calls | +0 to +1 (one per particle system that's falling) |
| Triangles | at most +8 k (4,000 drops at 2 triangles each) |
| Video memory | +1.2 to +1.9 MB: the two particle systems' buffers, made once |
| Texture memory | unchanged (the snowflake's soft dot is a 32×32 gradient) |

- **Frame time:** within this renderer's run-to-run noise (±10–15%) in every scene, some faster, some slower.
  - **Largest difference:** the storm at maximum zoom (+13% p50, but p95 lower).
  - **Real GPU:** 4,000 thin, unlit, alpha-blended streaks are cheap, but the fill cost at maximum zoom is the thing to check.
- **GPU time:** not measurable here (llvmpipe's "GPU" time is the CPU).

**Native desktop: Linux, OpenGL 4.5 core on llvmpipe (software), Compatibility renderer, 1280×720.**
- **Order:** one run with `--weather=0`, then one with weather.
- **Data:** `perf/weather/native-*.jsonl`.

| Scene | Particles | Draw calls | Triangles | p50 ms | p95 ms | Video MB |
|---|---|---|---|---|---|---|
| Village, clear | 0 | 545 → 545 | 1.67 M → 1.67 M | 465 → 460 (-1%) | 501 → 559 | 46.6 → 47.9 |
| Village, light rain | 1,200 | 545 → 546 | 1.67 M → 1.68 M | 474 → 466 (-2%) | 527 → 537 | 46.6 → 47.9 |
| Village, heavy rain | 3,200 | 540 → 541 | 1.65 M → 1.66 M | 489 → 488 (-0%) | 548 → 634 | 46.6 → 47.9 |
| Village, storm | 4,000 | 540 → 542 | 1.66 M → 1.67 M | 490 → 484 (-1%) | 561 → 568 | 46.6 → 47.9 |
| Village, fog | 0 | 541 → 541 | 1.67 M → 1.66 M | 480 → 489 (+2%) | 532 → 577 | 46.6 → 47.9 |
| Village (winter), snow | 2,400 | 540 → 539 | 1.64 M → 1.64 M | 427 → 485 (+13%) | 498 → 530 | 46.4 → 48.3 |
| Village + 30 soldiers, storm | 4,000 | 597 → 598 | 1.91 M → 1.92 M | 537 → 537 (+0%) | 605 → 602 | 56.1 → 58.1 |
| Dense forest, storm | 4,000 | 338 → 340 | 1.64 M → 1.64 M | 578 → 668 (+16%) | 842 → 878 | 45.7 → 47.7 |
| Coastline, storm | 4,000 | 255 → 256 | 0.71 M → 0.71 M | 395 → 414 (+5%) | 491 → 446 | 46.6 → 48.6 |
| Maximum zoom, storm | 4,000 | 565 → 575 | 1.51 M → 1.53 M | 554 → 606 (+9%) | 625 → 743 | 46.1 → 48.0 |
| Standard: dense forest (clear) | 0 | 340 → 340 | 1.79 M → 1.79 M | 595 → 594 (-0%) | 821 → 768 | 35.4 → 36.6 |
| Standard: village + 30 soldiers (clear) | 0 | 598 → 598 | 1.89 M → 1.89 M | 512 → 539 (+5%) | 543 → 611 | 55.8 → 57.0 |
| Standard: maximum zoom (clear) | 0 | 598 → 598 | 1.62 M → 1.62 M | 579 → 584 (+1%) | 636 → 635 | 55.8 → 57.0 |

**Reading the native runs** (single runs, ±10% noise):
- **The village:** the weather costs nothing measurable in clear, rain, storm or fog (−2% to +2%).
- **The heaviest cases:** snowfall (+13%), the storm in the dense forest (+16%) and the storm at maximum zoom (+9%) may be real costs. On a CPU rasteriser, thousands of alpha-blended streaks and flakes, plus the splash and ring shading, add pixel work.
- **Recommendation:** check these on real hardware before relying on them, and reduce `RAIN_MAX` / `SNOW_MAX` for low-end devices if needed.

**Download and loading**

| Measure | `main` (5E.2) | 6A | Change |
|---|---|---|---|
| `index.pck` raw | 10,114,656 B | 10,140,176 B | +25.5 KB (scripts and shaders, no assets) |
| `index.pck` gzipped | 8,253,218 B | 8,270,784 B | +17.6 KB |
| `index.wasm` | unchanged | unchanged | same engine |
| Browser load to first frame | 28.9 s (`weather=0` run) | 17.2 s | run-to-run variation; the weather makes two particle systems and one small mesh at start-up |

## 9. Compatibility and regression

**Compatibility**
- **Renderer:** Compatibility only. No RenderingDevice features.
- **Features used:**
  - `GPUParticles3D` with `ParticleProcessMaterial`;
  - global shader uniforms;
  - `skip_vertex_transform` and `depth_draw_never` in the rain shader;
  - `StandardMaterial3D` distance fade and `GradientTexture2D`.

  All are supported by the Compatibility renderer.
- **Tested:**
  - **Browser:** Chromium + ANGLE (WebGL 2).
  - **Native:** Linux OpenGL 4.5.
  - **Shader compilation:** no shader or script errors in any run.
- **Not tested:** native Windows (no machine) and real GPUs.

**Smoke test** (`tools/smoke_test.gd`, headless):

| Run | Result |
|---|---|
| Default (weather on) | **359 ok, 0 FAIL — passed** |
| `--weather=0` | **359 ok, 0 FAIL — passed** |
| `--lod=0` | **357 ok, 0 FAIL — passed** |
| `--renderOpt=0` | **355 ok, 0 FAIL — passed** |
| `--scatterBatch=1` | **359 ok, 0 FAIL — passed** |
| `--roads=0` | **351 ok, 0 FAIL — passed** |
| `--terrain=0` | **353 ok, 0 FAIL — passed** |

New checks:
- **Every weather shows:** light rain 1,200, storm 4,000 and snow 2,400 particles; wet when raining.
- **Nothing left behind:** the controller has the same nodes after every change, and clear has 0 particles.
- **Same weather:** the same weather for the same island, day and hour.
- **Random numbers:** the game's random-number state is untouched.
- **Off:** `--weather=0` has no weather node, and the uniforms' defaults leave every shader as before.

| Item | Result |
|---|---|
| Seasons | Unchanged: spring, summer, autumn and winter as before (winter's snowfall now comes from the weather, at the same density on ordinary days) |
| Day and night | Unchanged. The clock is read, never written. With `?weather=0` the light is exactly as before; in clear weather too, except for a light morning mist from dawn into the morning. |
| Terrain textures, water, roads and paths | Unchanged when dry; roads stay visible in rain (darker, with puddles) and fog (they're near the player) |
| Buildings and characters | Render correctly (screenshots); buildings are slightly darker when wet |
| Terrain geometry, collision, world generation | **Unchanged.** Terrain hash `1279805263`, places `120632883`, walk/sail `4209641608` in every run. |
| Particle leaks | None. The same nodes throughout (smoke test); 0 particles when clear. |
| Gameplay, movement, stamina, combat, AI, survival | **Unchanged.** No gameplay code touched; the fog is visual only (the AI doesn't use it). |
| Saves, networking, Workers, Turso | **Untouched.** Nothing about the weather is saved or sent. |
| Comparison modes | All still work; `?weather=` added |
| Wildlife and audio | **None added.** |

## 10. Files changed

| File | Change |
|---|---|
| `game/scripts/weather.gd` | **New.** The weather controller. |
| `game/shaders/rain.gdshader` | **New.** Rain streaks. |
| `game/project.godot` | The weather's global shader uniforms (defaults leave everything as before) |
| `game/scripts/main.gd` | Makes the weather and reads `?weather=` / `?weatherFade=`; `_update_lighting()` hands over to it; winter's old snowflakes give way to the weather's; `building_materials()`; the fog curve made explicit (its default, 1) |
| `game/shaders/terrain_detail.gdshader` | Wet ground, puddles, splashes, low mist |
| `game/shaders/water_detail.gdshader` | Rain rings, wind ripples, low mist |
| `game/shaders/foliage`, `grass`, `prop_leaves`, `prop_shadow`, `prop_tex_leaves`, `prop_tex_far` | The weather's wind and lean on the existing sway |
| `game/shaders/prop_rigid`, `prop_tex_rigid`, `prop_rock`, `prop_wood`, `prop_leaves`, `prop_tex_leaves`, `prop_tex_far`, `foliage`, `grass`, `village` | Wet: a little darker and glossier |
| `game/scripts/perf_bench.gd` | `?weatherbench=1` scenes; weather and particle counts in every result; standard scenes held clear |
| `game/tools/weather_shots.gd` | **New.** States, transitions and lightning screenshots. |
| `game/tools/smoke_test.gd` | Weather checks |
| `perf/weather/*` | Screenshots, benchmarks, `compare.py` |

No assets were added. The snowflake dot and the lightning bolt are made in code, and `CREDITS.md` is unchanged.

## 11. Known limitations

1. **No real-GPU or Windows measurements.** Particle fill cost at maximum zoom is the thing to watch on real hardware.
2. **Rain falls through roofs and canopies.** There's no occlusion: drops pass through buildings and trees to the ground. This is usual for top-down games, but visible at the minimum zoom.
3. **Some surfaces don't get wet:** characters and soldiers (their shaders are untouched), the ships, and the old-look terrain (`?terrain=0`).
4. **No snow accumulation outside winter.** `?weather=snow` in summer falls without settling (see 5).
5. **The lightning bolt is mostly unseen.** The strategy camera never sees the horizon, so storms show the flash; the bolt itself shows in first person.
6. **Splashes and rings are shader patterns near the camera** (within about 30 m), not physical splashes.
7. **The weather is per island and hour, not tied to the network.** Players on the same island see the same weather because it's computed from the same seed and clock. Clients whose clocks differ (if the game's clock is local) can see different weather. It's visual only.
8. **Winter's snowfall comes from the new system:** about the same density as before (720 vs 700 flakes), but round soft flakes instead of squares.

## 12. Recommended next steps

1. **Real-hardware check:**
   - **What:** rain at maximum zoom on a laptop with integrated graphics and a phone.
   - **If too expensive:** scale `RAIN_MAX` down for low-end devices.
2. **Audio (a later phase):** rain, wind and thunder timed to the lightning. The controller already knows when lightning strikes.
3. **Shelter from the rain:** stop drops inside the village's buildings (a simple height check per drop, using the building grid) and under dense canopies.
4. **Characters getting wet:** the same `weather_wet` lines in the character shaders.
5. **Weather in multiplayer:** derive the weather from the shared server day if the game's clock becomes shared, so every client agrees exactly.
6. **Quality settings (later):** rain density, splashes and mist as low/medium/high options.

## How to compare

- **Browser:**
  - `?weather=0` for the game without weather;
  - `?weather=storm` (or `light_rain`, `heavy_rain`, `fog`, `snow`, `clear`) to hold one;
  - `&weatherFade=5` for quick changes.
- **Screenshots:**

```bash
xvfb-run godot --path last-light/game --fixed-fps 30 --rendering-driver opengl3 --resolution 1280x720 --script res://tools/weather_shots.gd
```

  Add `-- --mode=transitions` or `-- --mode=lightning` for those sets.
