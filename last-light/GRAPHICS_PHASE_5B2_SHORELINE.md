# Graphics Phase 5B.2: shoreline

Branch `claude/shoreline-5b2`, built on top of `claude/water-depth-5b3` (Phase 5B.3), from `main` at `d10cb1c`. You asked for it after reviewing 5B.3, as the shoreline work that had been skipped, so the two are delivered together.

**In short:** the shores move.
- **Swash:** every few seconds a wave washes up the beach and back. It leaves a ragged band of darker, glossier wet ground that dries again as it recedes.
- **Surf:** with each wave, a soft foamy crest rolls in from about half a metre deep to the waterline, with fading whitewash behind it. It's in step with the wash on the sand, and gentle everywhere, stronger where deep water comes close to the shore.

This is a **shader-only change**: the water level, terrain, collision, boats and gameplay are unchanged, and the tests check this. `?shore=0` turns only these effects off.

**Cost:** the same draw calls, triangles and memory, +2.5 KB to the gzipped download, and no measurable frame-time change on the software renderer (within noise).

## 1. Starting point

| | |
|---|---|
| Wet ground | `terrain_detail.gdshader` (5A) darkened ground below 0.35 m by up to 28% and lowered its roughness: a fixed band by height, **the same at every moment** |
| Waterline | `water_detail.gdshader` (5B.1) fades out over the last few centimetres, with a faint, noise-broken lap of light water |
| Shore types on this island | Sandy and grassy shores onto 1 m-deep shallow water. Many beaches have a wide 1 m shelf before the 3 m deep water. **No rock ground at the water** (rock only on the peaks), but boulders along some shores. |

So the shores were still, the same at every moment, with nothing to show that the water moves against the land.

## 2. What changed

### Swash: `terrain_detail.gdshader`, new uniform `shore`

When `shore` is 1, for ground around the waterline:
- **Rhythm:** each stretch of shore has its own rhythm, phase-shifted by a slow noise along the shore, so the waves don't all arrive together. The cycle is about 6 s.
- **Reach:** in the first third of the cycle the wash runs up to its reach, 3 to 12 cm above the water level (a ragged edge from fine noise). On a gentle beach that's a band about 0.5–1.5 m wide.
- **Wetness:** what it wetted is darkened by 14% and drops to roughness 0.32, so it catches the light like wet sand. It dries back over the rest of the cycle.
- **Turned off:**
  - in winter, where the water is frozen;
  - far from the camera, faded out from 40 to 120 m.

### Surf: `water_detail.gdshader`, new uniforms `shore` and `foam`

When `shore` is 1, in water less than 1.3 m deep:
- **Waves:** they run in the same rhythm as the swash, using the same formula and noise, so a crest reaches the sand just as the sand turns wet.
- **Crest:** a band of foam that runs from about 0.55 m depth to the waterline in the first third of the cycle. Noise bends it so it doesn't trace the depth contours, which follow the tile grid.
- **Behind the crest:** whitewash that fades with distance from the crest. The foam then dies away until the next wave.
- **Breakup:** the foam is torn up by drifting noise and the ripple map. It stays out of water deeper than about 0.7 m and is halved in strength at a distance.
- **Exposed shores:**
  - **How it works:** the shader works out which way is out to sea from the slope of the ground under the water. It takes the screen-space change of the scene-depth position, the same depth 5B.1 reads. It then looks at the scene depth 8 m and 22 m further that way. If there is deep water there, the shore is exposed and the surf is up to 1.7× stronger.
  - **Limit:** on this island most beaches face a 1 m shelf for more than 40 m, further than the look can reach on screen. So most shores get the gentle surf, and the stronger surf shows where deep water comes close, such as along the deep channels. See §6.

### Flags
- **`world.gd`:** a `shore_fx` flag. The effects are on only when `shore_fx`, `water_detail` and `terrain_detail` are all on (`_shore_effects()`). It sets `shore` on the terrain and water materials.
- **`main.gd`:** reads `?shore=` / `--shore=` before `world.generate`.

## 3. Assets and licences

**None.** The look is shader code only.

## 4. Screenshots

These are in `perf/shoreline/`, with **`?shore=0` on the left and 5B.2 on the right**, both with 5B.3 on. They were rendered at 1280×720 with the Compatibility renderer under Xvfb (llvmpipe), except `browser.jpg`. The swash and surf move, so each still catches one moment of the cycle; each stretch of shore is at a different point in its cycle.

| Sheet | Rows |
|---|---|
| `shore.jpg` | Game camera, close zoom: the beach (twice), the shallow lake, the boulder shore, the wide channel, the deep channel |
| `close.jpg` | From low over the water: beach, shallow lake, narrow channel, boulder shore, boats |
| `zoom-max.jpg` | Farthest zoom: beach, shallow lake, deep channel |
| `seasons-light.jpg` | Beach in summer, autumn, winter (no swash or surf on ice) and at night |
| `browser.jpg` | The last benchmark frame in Chromium (WebGL 2) |

**What to look at:**
- **Wet sand:** a darker, glossier band along the beaches where the last wave reached, irregular and different along the shore.
- **Foam:** soft crests and whitewash near the waterline, not crisp lines.
- **Tile grid:** no grid pattern in the foam.
- **Winter and night:** nothing in winter; at night it is barely visible, as it should be.

## 5. Performance

> **Software renderer.** All frame times are from **Chromium + ANGLE on Mesa llvmpipe**, a CPU rasteriser, at 1280×720. **These are not real-GPU numbers, and no real GPU was available.** Frame times vary ±10% between runs. Draw calls, triangles and memory are exact.

The browser build was run with `?bench=1&perf=1&waterbench=1`, once with `&shore=0` and once without, back to back. Data: `perf/shoreline/web-old.json` and `web-new.json`.

| Scene | Draw calls (old → new) | p50 ms (old → new) | p95 ms (old → new) |
|---|---|---|---|
| Shallow river | 245 → 245 | 434 → 427 | 456 → 483 |
| Deep river | 229 → 229 | 328 → 329 | 369 → 345 |
| Shallow lake | 316 → 316 | 412 → 438 | 472 → 490 |
| Deep "lake" (bay) | 155 → 155 | 228 → 235 | 256 → 261 |
| Sandy shore | 241 → 241 | 404 → 389 | 453 → 455 |
| "Rocky" shore (boulders) | 326 → 327 | 513 → 530 | 561 → 858 |
| Village by the water | 537 → 539 | 611 → 603 | 835 → 883 |
| Boats | 280 → 280 | 352 → 368 | 385 → 482 |
| Max zoom over water | 300 → 300 | 443 → 466 | 492 → 524 |
| Night by the water | 433 → 433 | 397 → 401 | 456 → 442 |

- **Triangles, texture memory and video memory:** identical in every scene.
- **Frame times:** p50 changes between −4% and +6%, both ways, within run-to-run noise. Single p95 spikes, such as the boulder shore, are one slow frame in a short sample.
- **Download:** `index.pck` 9,989,952 → 9,994,288 B (**+4.3 KB**), gzipped 8,153,893 → 8,156,413 B (**+2.5 KB**).
- **Shader cost:**
  - **Swash:** a few noise lookups on terrain pixels around the waterline.
  - **Surf:** pixels under 1.3 m of water also take two screen derivatives, two extra depth reads and some noise.
  - Neither adds new textures or passes.

## 6. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5B.2 + 5B.3) | **333 ok, 0 FAIL — "Smoke test passed."** |
| `--shore=0` | **333 ok, 0 FAIL — passed** |

New checks:
- **Ground:** the terrain's `shore` follows the shoreline flag.
- **Water:** the water's `shore` follows it too.

Same in both runs:
- **Terrain mesh hash:** `1279805263`.
- **Water and shore hash:** `3082881264`. That covers terrain type, `is_walkable`, `is_sailable` and heights around spawn, so water and terrain collision, navigation, levels and generation are unchanged.

All earlier checks pass, including:
- the 5A, 5B.1 and 5B.3 checks;
- boats, ice and docks;
- save, reload and resume.

**Not run:** multiplayer, live. No networking, Worker or Turso code was touched, and there is no multiplayer test harness in the repository.

## 7. Known limitations

1. **The surf can't see far out to sea.**
   - **Why:** it judges how exposed a shore is from what is on screen, 8–22 m out. On this island most beaches face a wide 1 m shelf, so they get the gentle surf. Lakes get the same gentle surf, a soft lapping.
   - **Fix:** a proper exposure value would need data from the world, a "distance to deep water" map (§8).
2. **The rhythm is regular.** Waves come about every 6 s on each stretch of shore, phase-shifted along it. There are no sets of bigger waves and no wind or weather.
3. **The swash band is set by height.** On a very flat beach the wetted band is wider. That's realistic, but it can look like wide damp patches there.
4. **Boats and people standing in the surf** get the foam around them too, through the depth read. That's intended, but it is not split per object.
5. **Software-renderer numbers only.**

## 8. Recommendations

1. **Exposure map:** if a later phase may add a world-derived texture, bake "distance to deep water" once per chunk or for the island. The surf (and the swash width) can then follow real exposure: rolling surf on sea beaches, still lakes.
2. **Weather:** tie the surf strength and rhythm to wind, if the game gets weather.
3. **Sound:** a soft surf sound near exposed shores would add a lot for very little.
4. **Real-GPU check:** run `?bench=1&waterbench=1` with `&shore=0`, `&waterDepth=0` and `&water=0` on integrated graphics and a phone.

## How to compare

- In the browser: open the game with `?shore=0` to turn off the swash and surf. The default has them.
- Native:

```bash
godot --path last-light/game -- --shore=0
```

- Screenshots, rendered once with the flag and once without:

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/water_shots.gd -- --shore=0
```

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/water_shots.gd
```
