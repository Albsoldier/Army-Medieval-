# Phase 5C.2: road surfaces, cobblestones and cart tracks

Branch `claude/road-surfaces-5c2`, from `main` at `d8df5a3` (Phase 5C.1 merged in #49). The branch has not been merged and there is no pull request; it is waiting for review.

**Git state checked before starting:** 5C.1 was merged into `main`, so this phase builds on `main` and keeps all of 5C.1's work.

**In short:**
- **Dirt roads:** earth that changes along the way, a packed driving line between two cart tracks, and gravel at the sides.
- **Cart tracks:** they vary in width and plainness, with a darker compressed bed and a faint rim.
- **Cobblestones:** laid only where they make sense: around the start where the village grows, at 6 road junctions, and where roads reach 5 ruins, lighthouses and shrines.
- **Footpaths:** they now join the player's buildings to each other and to the nearest road, and follow what is built.
- **Seasons:** spring mud, summer dust, autumn leaves, and the tracks showing through winter snow.

All of this is drawn from the existing 5C.1 road network, which is unchanged. The road map is identical byte for byte (hash `3814115339` before and after). There are no new textures, meshes or materials.

**Comparison modes:**
- `?roadSurface=0`: the 5C.1 look.
- `?roads=0`: still the island without roads.

## 1. What was there (5C.1)

| Part | 5C.1 |
|---|---|
| Generation | `scripts/roads.gd`, from the seed in `world.generate()`. A spanning tree from the start to every place, routed by A* on a 4 m grid. 26 routes: 14 road links and 12 trails. |
| Road map | 1024² RG8, one pixel per tile. **R** = how much road or trail; **G** = on roads, how near the middle. |
| Look | One block in `terrain_detail.gdshader`: ragged edges, grey-brown earth, a paler crown, faint ruts at G≈0.42, sparse stones, patchy trails |
| Seasons | Winter: thinner snow on roads, ruts showing. Nothing else. |
| Props | None on road tiles above 0.3; no grass above 0.45 |
| Village | No paths between player buildings |
| `?roads=0` | Exactly the island before roads |

## 2. What changed

### Main dirt roads (`terrain_detail.gdshader`)
The 5C.1 block is kept exactly as it was, for `?roadSurface=0`. The new surface is drawn instead when `road_surface` is on:
- **Grey-brown compacted earth** that changes along the way: a slow change in tone from one stretch to the next (about 14 m scale) and patches of darker and paler dirt.
- **A worn central driving area:** between the tracks the earth is packed hard, a little paler and smoother. Outside them it's looser.
- **Gravel and small stones:** fine gravel and sparse larger stones, more at the sides than where the wheels run.
- **Irregular edges:** as in 5C.1, from noise and the grass texture, so grass and forest floor creep in.

### Cart tracks
- **Two ruts a little in from each edge,** along the existing road centre-line data (G), so they follow the roads.
- **Variation:** the width varies along the road (about 6–9% of the road's half-width), and so does how plain they are, from 35% to full.
- **Bed and rim:** a darker, compressed bed (−12%, smoother), with a faint lighter rim where the earth was pushed up, giving a hint of depth without changing the terrain.
- **Winter:** snow is thinner on the road and much thinner in the ruts, which show as two lines of grey slush.

### Cobblestones, chosen selectively (`roads.gd` + shader)
- **Where:** `roads.gd` now records `paved` spots **while the routes are laid, without changing them**:
  - **The start:** 24 m around it, where the village grows.
  - **Junctions:** where a road (not a trail) joins or leaves the network already laid.
  - **Important places:** where a road ends at a ruin, a lighthouse or a shrine (8 m).
  - **Limits:** spots too close to one already chosen are skipped, and there are at most 16.
  - **On this seed:** 12 spots (the start, 5 places, 6 junctions). **Most of the road network stays dirt.**
- **Passing them to the shader:** a 16-entry `vec3` uniform array. That's no texture and no memory to speak of. The shader only tests it on road pixels.
- **The stones:**
  - irregular sizes from a jittered cell pattern (about 19 cm), so there's no grid;
  - each stone its own grey or brown tone, with a little rock texture and earth worked in;
  - domed: lit a little more in the middle, with relief from a small normal tilt that fades by 45 m;
  - joints of packed earth, and a little damp moss in spring.
- **Blending into dirt:** the edge of each paved spot is ragged, with stones increasingly missing towards it.
- **Only on the road itself:** never on grass beside it, because props there can't move.

### Village footpaths (`scripts/village_paths.gd`, new)
- **What gets paths:** buildings people walk to: cottages, tents, the barracks, workshops, the forge, smokehouse, vault, archer towers, chests, fields and docks. Walls, gates, traps and torch posts don't.
- **How they're joined:** by the shortest network linking them all and the road network (Prim; the roads count as one place, so paths **connect naturally to the nearest road**, found within 40 tiles).
- **Curves:** each link is a gentle curve, bent to one side by an amount taken from its two ends. There are no straight lines, and it's the same every time for the same buildings.
- **When they update:**
  - **Trigger:** `world.add_structure` / `remove_structure` mark them for rebuilding.
  - **Timing:** they're rebuilt 0.4 s later (or at once with an immediate view update), so a burst of building is drawn once.
  - **Drawing:** into a copy of the road map, re-uploaded to the same texture. Grass clumps along the changed paths are gathered again so they keep off.
- **Not saved:** a loaded game rebuilds the same paths from its buildings.
- **Placement unchanged:** building placement, construction rules and props are untouched. Props still go by the road map without paths.
- **Cost:** 2.6 ms in the browser for 8 placed buildings and 26 links; about 5 ms native for the full benchmark village.

### Seasons
| Season | What happens |
|---|---|
| Spring | Damp earth (−5%), and subtle dark-brown mud in patches and in the ruts (rougher than water, so it doesn't shine like a puddle). A little moss on cobbles. |
| Summer | Dry, slightly paler and dustier earth. Dirt and stones stay clearly visible. |
| Autumn | Fallen leaves, orange to ochre, scattered at the road sides, fewer on the driving line |
| Winter | Thinner snow on roads, tracks as grey slush lines |

### Flags and files
| File | Change |
|---|---|
| `game/shaders/terrain_detail.gdshader` | New road-surface block (5C.1 block kept for `?roadSurface=0`), `cobbles()` and `hash2()`, `paved[16]`, cobble relief in the normal, the winter slush tracks |
| `game/scripts/roads.gd` | `paved` spots recorded while routing (`_add_paved`); the routes and mask are unchanged |
| `game/scripts/village_paths.gd` | **New.** The village footpaths. |
| `game/scripts/world.gd` | `road_surface` flag. `paved` and `road_surface` passed to the shader. Village paths rebuilt after building changes (`_rebuild_village_paths`). `path_at()` for grass. The road texture kept for updates. |
| `game/scripts/main.gd` | `?roadSurface=` / `--roadSurface=` |
| `game/scripts/perf_bench.gd` | Junction, winter and spread-village scenes. `_build_spread_village()`. Village path timing recorded. |
| `game/tools/roads_shots.gd` | Junction views, the village from above, spring and winter close-ups |
| `game/tools/smoke_test.gd` | 5C.2 checks; the grass reference uses `path_at` |
| `perf/road_surfaces/*` | Screenshots and browser benchmark |

## 3. Assets and licences

**None added.** The stones, earth and gravel use the Phase 5A Poly Haven CC0 ground textures already loaded (credited in `game/models/CREDITS.md`) and procedural patterns. There are no new textures and no third-party assets.

## 4. Screenshots

These are in `perf/road_surfaces/`, with **`?roadSurface=0` (5C.1) on the left and 5C.2 on the right**, at the same places with the same buildings. They were rendered at 1280×720 with the Compatibility renderer under Xvfb (llvmpipe).

| Sheet | Rows |
|---|---|
| `close.jpg` | At eye level along the way: the start (with the village), countryside road, forest trail, trail by the water |
| `cobbles.jpg` | The cobbled start up close and from the game camera; a cobbled junction from the game camera at two zooms (a large boulder by the junction blocks the eye-level view) |
| `village.jpg` | The start from above, with the spread buildings and the benchmark's village: the cobbled crossroads and the footpaths. Also the game camera at zoom 1.0 and 3.2. |
| `zoom.jpg` | The countryside road at zoom 0.55, 1.0 and 3.2, and the forest trail |
| `seasons.jpg` | Spring (mud) up close; summer; autumn (leaves); winter up close and from the camera (tracks through the snow); night |

## 5. Performance

> **Software renderer.** All frame times are from **Chromium + ANGLE on Mesa llvmpipe**, a CPU rasteriser, at 1280×720. **These are not real-GPU numbers, and no real or integrated GPU was available.** Frame times vary ±10% between runs. Draw calls, triangles and memory are exact.

The browser build was run with `?bench=1&perf=1&roadbench=1`, once with `&roadSurface=0` (5C.1) and once without, back to back. Data: `perf/road_surfaces/web-old.json` and `web-new.json`.

| Scene | Draw calls (old → new) | Triangles (old → new) | p50 ms (old → new) | p95 ms (old → new) |
|---|---|---|---|---|
| Starting village (benchmark village, cobbled) | 577 → 578 | 1.79 M → 1.79 M | 521 → 570 | 551 → 622 |
| Village with 8 spread player buildings (paths) | 580 → 580 | 1.80 M → 1.80 M | 536 → 558 | 585 → 590 |
| Open countryside | 340 → 340 | 2.09 M → 2.09 M | 629 → 658 | 858 → 792 |
| Forest road and trail | 389 → 390 | 2.21 M → 2.22 M | 670 → 631 | 778 → 657 |
| Road junction (cobbled) | 393 → 394 | 1.92 M → 1.92 M | 612 → 688 | 1122 → 1077 |
| Winter (countryside road) | 325 → 325 | 2.11 M → 2.11 M | 449 → 483 | 524 → 523 |
| Village + 30 soldiers | 631 → 631 | 2.03 M → 2.03 M | 653 → 671 | 694 → 719 |
| Road near water | 305 → 304 | 1.25 M → 1.25 M | 454 → 456 | 494 → 570 |
| Max zoom over the village | 662 → 662 | 2.24 M → 2.25 M | 762 → 787 | 805 → 852 |

Default scenes, p50 ms (old → new):

| Scene | p50 ms |
|---|---|
| Open field | 537 → 538 |
| Forest | 711 → 685 |
| Village + 30 soldiers | 655 → 643 |
| Area transitions | 711 → 690 |

**Memory, size and loading:**

| Measure | 5C.1 (`?roadSurface=0`) | 5C.2 | Change |
|---|---|---|---|
| Texture memory | 16.5–17.9 MB | 16.5–17.9 MB | **identical.** The village paths reuse the road texture, and the cobbles are a 16-entry uniform. |
| Video memory | 40.1–62.7 MB | 40.1–62.7 MB | **identical** |
| `index.pck` raw | 10,009,056 B (`main`) | 10,023,136 B | **+14.1 KB** (shader and script text) |
| `index.pck` gzipped | 8,168,991 B | 8,177,489 B | **+8.5 KB** |
| Road build at world start (browser) | 363 ms | 354 ms | unchanged (the `paved` spots add nothing measurable) |
| Village paths per rebuild (browser) | none | **2.6 ms** (8 buildings, 26 links) | only after building changes |
| Browser load to first frame | 12.3 s | 10.2 s | run-to-run variation (warm cache on the second run) |

**Reading it:**
- **Unchanged:** draw calls, triangles and memory. Nothing new is drawn as a separate mesh or material; everything stays in the terrain's one material.
- **Cost:** per-pixel work on road pixels, and more on cobbled pixels (a 3×3 cell search for the stones). On llvmpipe:
  - cobbled scenes (the start, junctions) are **+4% to +12%** at p50;
  - roads elsewhere are within noise (−6% to +8%);
  - scenes without roads are unchanged.
- **On a real GPU:** this is cheap, but a real-GPU check is recommended (§8).

## 6. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5C.2) | **339 ok, 0 FAIL — "Smoke test passed."** |
| `--roadSurface=0` | **338 ok, 0 FAIL — passed** (no village paths, the 5C.1 look) |
| `--roads=0` | **334 ok, 0 FAIL — passed.** No roads, with the grass counts (7,188) and the walk/sail hash (`3082881264`) exactly as before 5C.1. |

New checks:
- **Cobbled places:** the same every time, the start first (12).
- **Footpaths follow building:** a new building gets a footpath, gone again when it's taken down, while the roads and props stay as they were (12 → 13 → 12 links; the road map and the chunk's props compared byte for byte).
- **Drawn:** the terrain draws the road surfaces and the cobbled places.
- **Off:** with `--roadSurface=0` there are the 5C.1 roads and no village paths.

| Item | Result |
|---|---|
| Roads in identical positions; deterministic generation unchanged | **Yes.** The road map hash is `3814115339` before and after (26 routes), and "the roads are the same every time" passes. |
| Terrain shape and collision unchanged | **Yes.** The terrain mesh hash is `1279805263`; the 5A terrain check and the walk/sail hash (`4209641608`, the same as 5C.1) pass. |
| No vegetation on road tiles | **Yes.** "Nothing grows on the roads by the start: 270 road tiles, 0 with a prop" passes. |
| Player movement and building placement unchanged | **Yes.** No code touched. The building and movement checks all pass. |
| Player-placed buildings still work | **Yes.** All structure checks pass, including place and remove, hit points and blocking. |
| Save/load | **Yes**, and the save format is unchanged: nothing new is saved. The save, reload and resume checks pass. |
| Multiplayer | No networking, Worker or Turso code was touched; everything is local rendering. Not run live: there's no harness. |
| `?roads=0` reproduces the original | **Yes** (see above) |
| Seasons | Season checks pass, and the four seasons are rendered in `seasons.jpg` |

## 7. Known visual limitations

1. **Cobbles appear only on the road surface.** The plaza at the start is the crossroads itself, not a square around it: props beside the roads can't be moved, so paving grass would put cobbles under bushes and rocks.
2. **Village paths run to building centres,** because buildings have no door data. The paths go under the building and are hidden there, so near a building a path arrives at a side rather than a door.
3. **Very compact villages** show few paths: buildings packed tightly together, as in the benchmark village, leave little ground between them.
4. **Cart tracks are shading only.** No real grooves; from very low angles they read as darker lines.
5. **Mud is a look, not wetness:** no puddles or reflections, by design (no expensive effects).
6. **Seasons as given by the game:** spring is "not summer, autumn or winter". Mud shows whenever none of those is active.
7. **Software-renderer numbers only.**

## 8. Recommendation: Phase 5C.3, wooden and stone bridges

1. **Where:**
   - **Fords:** `roads.gd` already knows where routes cross shallow water, the grid cells with water cost 14. Record them like `paved`, as "crossing" spots with the direction of the route, with no change to routing.
   - **Deep channels:** they're never crossed today. A bridge there would change routing and walkability, so it's a gameplay decision for you, and only worth it if roads should cross them.
2. **Look:**
   - **Wooden bridges:** a short plank deck on posts, for trails and narrow fords.
   - **Stone bridges:** an arched stone bridge, for roads at fords, reusing the cobble colours and the Quaternius MegaKit stone and wood trims already in the game (CC0).
   - **Batching:** built per chunk with the existing prop-chunk batching, so there's no draw call per bridge.
3. **Gameplay (needs your decision):** a bridge you can walk over means `is_walkable` must allow those water tiles. That changes movement, so keep it visual-only (a bridge over a ford you can already wade) unless you want bridges to be walkable.
4. **Check against 5B water:** the bridge deck needs the depth-based water and shoreline effects to fade around the posts, the same lap the 5B.1 shader already gives anything standing in the water.
5. **Comparison mode:** a `?bridges=0` flag, as in the earlier phases.

## How to compare

- In the browser:
  - `?roadSurface=0` for the 5C.1 roads;
  - `?roads=0` for no roads;
  - the default is 5C.2.
- Native:

```bash
godot --path last-light/game -- --roadSurface=0
```

- Screenshots, rendered once with the flag and once without:

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/roads_shots.gd -- --roadSurface=0
```

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/roads_shots.gd
```
