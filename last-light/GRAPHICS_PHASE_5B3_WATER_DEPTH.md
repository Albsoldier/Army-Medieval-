# Graphics Phase 5B.3: water depth, transparency and underwater ground

Branch `claude/water-depth-5b3`, from `main` at `d10cb1c`. The branch has not been merged and there is no pull request; it is waiting for review.

**State of the earlier phases, checked in the repository before starting:**
- **Phase 5A** (textured terrain): merged in #46.
- **Phase 5B.1** (water surface and winter ice): merged in #47.
- **Phase 5B.2** (shoreline): **does not exist.** There is no branch, commit or report for it, so this phase builds on 5A + 5B.1 only. Where the brief asks to keep 5B.2 working, there was nothing to keep.

> **Update:** the shoreline (Phase 5B.2) was done afterwards, on request, on top of this branch. See `GRAPHICS_PHASE_5B2_SHORELINE.md`. Both are delivered together.

**In short:** the ground under the water is now coloured by how deep it lies.
- **Ground tint:** light is absorbed with depth, red first. Shallow sand turns a soft green-turquoise, and the ground fades to a dark blue-green further down.
- **Ground detail:** it gets less textured and loses its relief with depth, as if seen through the water.
- **Shallows:** faint, fine light patterns drift over the shallow seabed.
- **Water surface:** clearer over the shallows, since the ground now carries the colour, and it closes in more slowly and evenly towards the deep.
- **Open-sea floor:** the flat floor plane takes the colour of the deep ground next to it.

How it's built:
- **No new data:** depth is the ground's own height below the water level, which each pixel already has, so there is nothing new to pass in.
- **Unchanged:** no new mesh attributes, no new textures, no change to terrain geometry, water level, collision or gameplay.
- **Comparison mode:** `?waterDepth=0` turns only these effects off and gives exactly the 5B.1 look.

**Cost:** the same draw calls, triangles and memory, +1.8 KB to the gzipped download, and 1–7% at p50 in water scenes on the software renderer.

## 1. Audit

| Part | What it is |
|---|---|
| Water mesh | One 640 m `PlaneMesh` (96×96) at `WATER_LEVEL` = 0, following the player; swell ±0.1 m in the vertex shader (5B.1, unchanged). |
| Water shader | `water_detail.gdshader` (5B.1): reads the scene depth (`hint_depth_texture`). Colour and alpha come from the water depth behind each pixel, with a soft waterline, ripples and sheen. `?water=0` gives the original `water.gdshader`. |
| Water depth on the island | Fixed by world generation: shallow-water tiles (`WATER`) are **1.0 m** deep and deep-water tiles (`DEEP`) **3.0 m**. Mesh corners average the four tiles around them, so slopes run between them and up to the shore. **There are no other depths.** |
| Underwater ground | The terrain mesh itself (`terrain_detail.gdshader`, 5A) continues under the water. Water tiles blend as sand, and underwater drop-offs, from 1 m to 3 m, take the shader's slope-rock. Wet ground (y < 0.35) is darkened by 28%. Nothing else knew it was under water. |
| Open sea | Where a chunk has no land, no terrain mesh is built. A flat 640 m plane at −3.05 m (`StandardMaterial3D`, `#1b3540`) is the floor. |
| Depth and transparency before 5B.3 | Only in the water shader: alpha 0.18 → 0.94 over about 0.75 m, colour shallow → deep. The ground under it was drawn as on land, so in the shallows its dry-land colours were simply veiled by water colour. |
| Comparison flags | `?terrain=0` (5A), `?water=0` (5B.1, including ice), `?ships=0`, `?village=0` and others. |
| Terrain data for depth | The terrain shader has `world_pos.y` for every pixel. Water level is a constant. Depth below water = `0 − y`, **exact, per pixel, continuous across chunks, with no new inputs.** |

**Rivers, lakes and rocks on this island** (scanned over the whole map):
- 17 lakes. **None has deep water**; every lake is the 1 m kind.
- A few 26–29 m channels of deep water.
- **No rock ground anywhere at the water.** Rock only appears on the peaks.

So for testing:
- "shallow river" is a narrow shallow channel;
- "deep river" is a deep channel;
- "deep lake" is open deep water near the shore (a bay);
- "rocky shore" is a shore with boulders at the water's edge.

Underwater rock does exist on the drop-offs into deep water.

## 2. What changed

### `game/shaders/terrain_detail.gdshader`: the ground under the water

New uniforms:

| Uniform | Value | Purpose |
|---|---|---|
| `underwater` | 0/1 | Off by default; set by `world.gd` |
| `water_level` | 0 | The water level |
| `absorb` | (0.95, 0.42, 0.33) | Light lost per metre: red, then green, then blue |
| `water_glow` | (0.05, 0.17, 0.19) | The colour the water gives off as it deepens |

When `underwater` is 1, for ground below the water, after all the 5A colour work:
1. **Depth** = water level − height. It eases in over the first 15 cm, so there's no line at the waterline.
2. **Detail fades with depth:** the textured colour blends towards the plain palette colour, up to 75% between 0.6 and 2.6 m. The normal-map relief fades out between 0.3 and 2 m.
3. **Absorption:** `colour × exp(−absorb × depth) + water_glow × (1 − mean transmission)`. At 0.5 m sand is a muted green-sand. At 1 m (all shallow water) it is green-turquoise with the texture still visible. At 3 m (deep water) it is a dark blue-green close to the open-sea floor.
4. **Light patterns:** where two slowly drifting noise fields meet, the ground is brightened by up to 22%:
   - only between 5 cm and about 1.3 m deep;
   - only within 12–30 m of the camera;
   - in fine, thin lines that come and go.

   They are part of the ground's colour, so they follow the lighting: none at night.

When `underwater` is 0 (`?waterDepth=0`), none of this runs, and the shader gives exactly the 5A result.

**Cost per terrain pixel:** a few multiply-adds plus 3 value-noise lookups for the light patterns, and only for pixels below the water. There are no texture reads, and nothing is added to the mesh.

### `game/shaders/water_detail.gdshader`: the surface over it

There's a new `depth_mode` uniform. When it is on:
- **Opacity** follows `1 − exp(−depth / 1.9 m)` instead of `/ 0.75 m`.
- **Alpha** runs 0.06 → 0.90 instead of 0.18 → 0.94.

The shallows are therefore much clearer, since the ground now carries the colour, and the water closes in over about 2–3 m with no sudden step: 1 m of water is about 40% opaque, and 3 m about 72% (plus a little more at grazing angles).

Unchanged:
- colour by depth;
- the soft waterline and lap;
- ripples, sheen and swell.

When `depth_mode` is off, the shader is exactly 5B.1's.

### `game/scripts/world.gd`
- **`water_depth` flag:** the effects are on only when `water_depth`, `water_detail` and `terrain_detail` are all on (`_depth_effects()`). They need the 5A terrain shader and the 5B.1 water shader, so `?terrain=0` or `?water=0` also switch them off.
- **Shader settings:** sets `underwater` and `water_level` on the terrain material and `depth_mode` on the water material.
- **Open-sea floor colour:** when on, the floor plane takes `DEEP_FLOOR` (0.06, 0.15, 0.17) instead of `#1b3540`. That is what the tinted ground looks like at 3 m, so the open-sea floor and the deep ground next to it match. **Its position, size and mesh are unchanged.**

### `game/scripts/main.gd`
Reads `?waterDepth=` / `--waterDepth=` before `world.generate`.

### Tools and benchmark
- **`perf_bench.gd`:**
  - `_find_water_spots` gains `deep_channel`, `shallow_lake`, `deep_lake` and `rocky_shore`.
  - It is faster: open sea is no longer flooded again from each of its cells, and a 20 s search became 2.6 s natively.
  - The `?waterbench=1` scenes are now the brief's list (§6).
- **`water_shots.gd`:** the new places, and a `-down` shot looking down into the water from 4.5 m for every place.
- **`water_timing.gd`:** also times the terrain shader, plus any shader files given in `$EXTRA_SHADERS`, for comparing with an earlier version.
- **`smoke_test.gd`:** 5B.3 checks (§7).

## 3. Assets and licences

**No new assets.** The look is shader code only. The seabed textures are the Phase 5A Poly Haven CC0 textures, already credited in `game/models/CREDITS.md`.

## 4. Screenshots

These are in `perf/water_depth/`, with **`?waterDepth=0` (the current 5B.1 look) on the left and 5B.3 on the right**, from the same build. They were rendered at 1280×720 with the Compatibility renderer under Xvfb (llvmpipe), except `browser.jpg`.

| Sheet | Rows |
|---|---|
| `shallow-deep.jpg` | Looking down into the shallow channel, into the deep channel, the shallow lake and the deep bay from the game camera, and the deep channel at the closest zoom |
| `underwater.jpg` | Looking down into the water at the sandy beach, the boulder shore, the lake, the village shore, the wide channel and the shallow lake: the ground under it |
| `close.jpg` | From low over the water: shallow channel, deep channel, shallow lake, beach, boulder shore, boats |
| `zoom-normal.jpg` / `zoom-max.jpg` | Game camera at zoom 1.0 / 3.2 |
| `seasons-light.jpg` | Beach in summer, autumn, winter (ice) and at night by torchlight |
| `browser.jpg` | The last benchmark frame in Chromium (WebGL 2): the depth tint works in the browser |

**What to look at:**
- **Shallows:** sand under 1 m of water is green-turquoise with its grain and pebbles visible, rather than a grey veil over dry-looking sand.
- **Light patterns:** thin and faint, close up only.
- **Shallow to deep:** the change into the 3 m channels and bays is a smooth darkening over several metres. The ground fades out of sight instead of the water simply turning opaque.
- **Open sea:** the open-sea floor and the deep ground next to it are the same colour.
- **Farthest zoom:** the shallows read as slightly greener water and the deep holes have softer edges. There's no repetition, and the 5A textures are washed out under depth.
- **Night, winter, autumn:** no change in character. The tint is part of the ground's colour, so it follows the lighting, and under winter ice nothing shows.

Mean screen brightness (0–255), `?waterDepth=0` → 5B.3: the new look is slightly darker in water scenes, as expected of deeper colour, and the same at night and in winter.

| Shot | `?waterDepth=0` | 5B.3 |
|---|---|---|
| Beach | 104.0 | 102.2 |
| Shallow lake | 90.9 | 87.1 |
| Deep channel | 87.4 | 82.0 |
| Boulder shore | 87.5 | 87.1 |
| Night | 4.8 | 4.9 |
| Winter | 216.4 | 216.5 |

## 5. Terrain integration

| Check | Result |
|---|---|
| Sand under shallow water | Textured, green-turquoise, clearly visible through 1 m of water |
| Rocky seabed | Underwater drop-offs (1 → 3 m) take the 5A slope-rock texture; it darkens and loses relief with depth, so it reads as a slope going down, not as a rock face |
| Grass and soil near shorelines | Above the water, unchanged. The tint starts at the waterline and eases in over 15 cm, so there's no line at the shore |
| Ground below deep water | Dark blue-green, detail mostly gone, matching the open-sea floor plane |
| Texture repetition | None visible; the 5A anti-tiling is untouched, and depth washes detail out further |
| Colour clashes | None seen; the absorption pulls every ground type towards the same water colours |
| Terrain/water gaps | None. The terrain mesh, water sheet and floor plane are all where they were (checked by the smoke test) |

## 6. Performance

> **Software renderer.** All frame times are from **Chromium + ANGLE on Mesa llvmpipe**, a CPU rasteriser, at 1280×720. **These are not real-GPU measurements, and no real GPU was available.** llvmpipe exaggerates per-pixel cost, and frame times vary ±10% between runs. Draw calls, triangles and memory are exact.

The browser build was run with `?bench=1&perf=1&waterbench=1`, once with `&waterDepth=0` (the current integrated 5B.1 look) and once without (5B.3), back to back. Data: `perf/water_depth/web-old.json` and `web-new.json`.

| Scene | Draw calls (old → new) | Triangles (old → new) | p50 ms (old → new) | p95 ms (old → new) |
|---|---|---|---|---|
| 1. Shallow river (narrow channel) | 245 → 244 | 1.29 M → 1.27 M | 418 → 429 | 487 → 524 |
| 2. Deep river (deep channel) | 229 → 229 | 928 k → 928 k | 315 → 338 | 356 → 382 |
| 3. Shallow lake | 317 → 316 | 1.48 M → 1.48 M | 439 → 458 | 502 → 576 |
| 4. Deep "lake" (deep bay) | 155 → 156 | 249 k → 249 k | 234 → 242 | 267 → 280 |
| 5. Sandy shoreline | 241 → 241 | 931 k → 930 k | 385 → 410 | 405 → 454 |
| 6. "Rocky" shoreline (boulders) | 327 → 327 | 1.70 M → 1.70 M | 525 → 531 | 716 → 877 |
| 7. Village by the water | 536 → 540 | 2.11 M → 2.11 M | 611 → 635 | 872 → 824 |
| 8. Boats off the beach | 279 → 279 | 932 k → 932 k | 348 → 343 | 396 → 373 |
| 9. Max zoom over water | 300 → 300 | 975 k → 975 k | 435 → 459 | 451 → 532 |
| Night by the water | 433 → 433 | 1.31 M → 1.31 M | 403 → 430 | 426 → 468 |

The default scenes are within noise: open field 594 → 584, forest 811 → 681, village + 30 soldiers 685 → 700, area transitions 671 → 697 (all p50 ms).

**Memory and size:**

| Measure | Before (`main`) | After | Change |
|---|---|---|---|
| Texture memory | 13.8–15.4 MB | 13.8–15.4 MB | **identical** |
| Video memory | 37.2–58.1 MB | 37.2–58.1 MB | **identical** (no new textures or buffers) |
| `index.pck` raw | 9,987,168 B | 9,989,952 B | **+2.8 KB** (shader and script text) |
| `index.pck` gzipped | 8,152,065 B | 8,153,893 B | **+1.8 KB** |

**Shader compile and first render:**
- **Method:** `tools/water_timing.gd`, native OpenGL3 on llvmpipe. A fresh copy of each shader is put in view, and the extra time of the frame that first draws it is measured. Three runs each.
- **Terrain shader:** 5B.3 took 14 / 60 / 114 ms extra, against `main`'s terrain shader at 9 / 43 / 109 ms. **No difference outside the noise.**
- **Water shader:** 28 / 64 / 87 ms, against the original water shader at 48 / 52 / 63 ms.
- **Browser load to first frame:** 13.9 s (`?waterDepth=0` run) and 10.1 s (5B.3 run). Both versions load the same shaders, so this is run-to-run variation (the second run started with a warm browser cache), not a cost.

**Reading it:**
- **Unchanged:** draw calls, triangles and memory. Nothing new is drawn or stored.
- **Cost:** some extra arithmetic on terrain pixels under water and a few more on the water. Water scenes are 1–7% slower at p50 on llvmpipe, and p95 varies more; the default scenes are within noise.
- **On a real GPU** this is very cheap, but it should be confirmed (§9).

## 7. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5B.3) | **331 ok, 0 FAIL — "Smoke test passed."** |
| `--waterDepth=0` | **331 ok, 0 FAIL — passed** |
| `--terrain=0` | **330 ok, 0 FAIL — passed** (the terrain-tint check doesn't apply there; depth effects are correctly off) |

New checks:
- **Ground tint:** the terrain shader's `underwater` is on only with the depth effects on, and its `water_level` is the game's water level.
- **Water:** the water's `depth_mode` follows the depth effects.
- **Open-sea floor plane:** same size, in `DEEP_FLOOR` with the effects on and `#1b3540` without.

Same in all three runs:
- **Terrain mesh hash** at the spawn chunk: `1279805263`. Terrain geometry is unchanged.
- **Water and shore hash:** `3082881264`, covering terrain type, `is_walkable`, `is_sailable` (raft and galley) and height over 320 m around spawn. Water collision, navigation, levels and generation are unchanged.

The existing checks all pass. They include:
- terrain heights, normals and blends identical (5A);
- the water sheet, level, seabed and identical swell (5B.1);
- the 5B.1 water and ice materials;
- shallow water can't be walked on, ice in winter, boats stop at ice, the ice melts;
- docks, raft and galley;
- boat speeds unchanged;
- boarding, the deep sea for galleys only, going ashore;
- the save remembers your boats and that you're aboard;
- save, reload and resume;
- world generation and places.

**Multiplayer:** no networking, Worker or Turso code was touched. All changes are rendering-only and take no part in sync. There is no multiplayer test harness in the repository, so this wasn't run live.

**Pre-existing engine messages:** `Parameter "material" is null` and the MultiMesh `set_buffer` size messages appear in every run. They were already on `main` and come from equipment code, not water or terrain.

## 8. Known limitations

1. **Two depths only.** The island's water is either 1 m or 3 m deep, with slopes between, so "deep lakes" and graded river beds don't exist. The effect is ready for any depth, but there is nothing deeper to show.
2. **The light patterns are a pattern, not real caustics.** They don't follow the ripples or the sun direction. They are kept faint, close up only and shallow only, so they don't read as a swimming pool.
3. **Seabed detail fades by depth, not by viewing angle.** Real water hides more of the seabed at grazing angles; here the 5B.1 Fresnel on the water surface does part of that.
4. **Seen through ice, nothing changes.** The ice is opaque, so the tinted ground under winter ice isn't visible.
5. **Depth uses the ground height against the still water level.** The ±0.1 m swell isn't included, which is invisible at these depths.
6. **Software-renderer numbers only.** No real GPU was available.
7. **5B.2 (shoreline) was never done**, so shoreline-specific work (surf, wet sand bands) is not part of this.

## 9. Recommendations for Phase 5B.4

1. **Real-GPU check:** run `?bench=1&waterbench=1` with and without `&waterDepth=0`, and `&water=0`, on integrated graphics and a phone. This also covers the 5B.1 depth copy.
2. **Shoreline (the missing 5B.2):** wet-sand bands that follow the water's edge and dry above it, and gentle surf where beaches face open deep water.
3. **Caustics tied to the ripples:** project the water's ripple normal map onto the shallow seabed with the sun's direction, so the light patterns move with the surface.
4. **Underwater fog for the camera:** only if the camera can ever go below the water. Today it can't.
5. **More varied seabed:** if a later phase may touch world generation, give shallow water a range of depths (sandbars, deeper pools), which the depth tint will show at once.
6. **Quality setting:** with weak GPUs in mind, a setting that turns off the light patterns (the costliest part) while keeping the tint.

## How to compare

- In the browser: open the game with `?waterDepth=0` for the 5B.1 look. The default is 5B.3.
- Native:

```bash
godot --path last-light/game -- --waterDepth=0
```

- Screenshots, rendered once with the flag and once without:

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/water_shots.gd -- --waterDepth=0
```

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/water_shots.gd
```
