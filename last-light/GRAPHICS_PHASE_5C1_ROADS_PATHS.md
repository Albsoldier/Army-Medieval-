# Phase 5C.1: dirt roads and walking trails

Branch `claude/roads-5c1`, from `main` at `2600f98`. The branch has not been merged and there is no pull request; it is waiting for review.

## 0. Before starting: no roads existed

**State of the earlier phases, checked in the repository:**
- **Merged into `main`:** 5A (#46), 5B.1 (#47), and 5B.3 with 5B.2 (#48).
- **Not done:** 5B.4 and 5B.5. You asked to skip them; this phase doesn't depend on them.

**There were no roads, trails or paths in the game.** I checked world generation, terrain types, props, structures, places to discover and every shader. The only bare ground was the terrain's random dirt patches. The brief asks to upgrade *existing* roads and to keep their positions, so as written it couldn't be done.

I asked how to go on, and you chose **"Real road network"**: add roads as a new world feature. That knowingly goes beyond two of the brief's restrictions, and only in these ways:
- **World generation:** roads are now part of the generated world. The terrain types, heights and the places to discover are unchanged. The one thing that changes is that **trees, rocks, bushes and grass clumps no longer grow on road and trail tiles**.
- **No other gameplay change:** no walking-speed bonus, no change to collision rules, navigation code, building, saves, networking, Workers or Turso. NPCs and the player can now walk where a tree used to stand, because the tree isn't there.

`?roads=0` gives **exactly the island as before**, and the tests check this (§7).

## 1. Audit

| Area | Before this phase |
|---|---|
| Road and path generation | None |
| Road meshes and materials | None. The terrain is one smooth mesh per 32 m chunk, drawn by `terrain_detail.gdshader` (5A). |
| Bare ground | The 5A shader's noise-driven "bare earth" patches in grass, which aren't connected and aren't paths |
| Village | Built by the player around the start (`spawn_cell`, the grass tile nearest the island's middle). No paths between buildings. |
| Places to discover | 26 on the main island (lighthouses, shipwrecks, caves, ruins, shrines, camps) and 5 on islets, placed from the seed (`_place_pois`) |
| Navigation and collision | Tile-based: `is_walkable` (terrain type, solid props, structures, places). Nothing to do with paths. |
| River crossings | No rivers (Phase 5B reports). Only shallow (1 m) and deep (3 m) water. |
| Server | `server/src/app.js` stores players' notes, stashes and camps by position only. It doesn't generate or check the world, so roads need nothing there. |

## 2. How the roads are made: `game/scripts/roads.gd` (new)

They are worked out in `world.generate()` **from the seed only**, the same on every machine, so there's nothing to save or sync. They come after the places and islets are placed and before anything uses props.

1. **Which places to join.** The start, where the village grows, and every place to discover on the same piece of land. The 5 islet places are left out, since there are no roads over the sea.
2. **The network.**
   - **Shape:** the shortest network joining them all, a minimum spanning tree over straight-line distances (Prim).
   - **Traffic:** for each link, how many places' way back to the start runs along it.
   - **Roads and trails:** links used by 3 or more places become **dirt roads** (3.2 m wide); the rest are **walking trails** (about 0.7 m of worn earth). A trail used by more places is more worn.
3. **Routing each link over the ground:** A* on a 4 m grid, busiest links first.
   - **Cost by ground:** grass ×1, sand ×1.3, forest ×2.2, rock ×9, steep ground extra.
   - **Water:** shallow water ×14, a ford, used only where there's no way round. Deep water can't be crossed.
   - **Sharing:** ground where a road already runs costs less, so later routes join earlier ones into a network instead of running side by side.
   - **Only where needed:** the grid's costs are worked out from the same noise as the terrain, only for cells the routes search.
   - **Search cap:** a route gives up after 30,000 cells, for a seed where deep water cuts a place off.
4. **Shape:** the grid path is rounded off (Chaikin ×3), with a gentle seeded wander so it bends like a real road.
5. **Road map texture:** one RG8 pixel per tile over the island (1024×1024).
   - **R** is how much road or trail is there, with soft edges. A trail's strength also says how worn it is.
   - **G**, on roads only, is how near the middle of the road a tile is; the ruts and the worn crown come from it.

On this seed: **26 routes, 14 road links (about 1.5 km) and 12 trails (about 1.5 km)**, reaching all 26 places on the main island (`perf/roads/road_map.png`). The busiest roads run out of the start in four directions. Trails branch off to the outlying lighthouses, shrines and wrecks.

**Build time:**

| Where | Time |
|---|---|
| Native, first version | 716 ms |
| Native, final version | **214 ms** |
| Browser (WASM) | **439 ms** |

The speed-up came from typed arrays and a typed heap for A*, sampling the routing grid only where needed, and writing the road map straight into its bytes. The routes are byte-for-byte the same as the first version's. `world.generate()` as a whole went from 28 ms to about 250 ms natively.

## 3. How they look: `game/shaders/terrain_detail.gdshader`

The roads use the 5A ground textures already loaded. There are **no new textures or assets**.

- **Edges:** the road map is read once per terrain pixel. Its edge is broken up by two scales of noise and by the grass texture's own pattern, so grass and forest floor creep in irregularly. There are no straight strips.
- **Dirt roads:**
  - compacted grey-brown earth, from the dirt texture with a little of the grass texture's grit;
  - the ground beneath showing a little at the edges;
  - a slightly paler, worn crown;
  - two faint wheel ruts a little in from each edge, darker and smoother;
  - small stones pressed in (sparse, from the rock texture).
- **Trails:** paler, patchier earth that the grass keeps reclaiming. They're narrower, and fainter the less they're used.
- **Further out:** roads also show in the distant plain-colour fade, so they don't vanish or change colour with distance. They take the dirt layer's normal map for relief, and roughness 0.9, a little less in the ruts.
- **Seasons:**
  - **Winter:** snow lies thinner on roads, and the ruts show through as two tracks.
  - **Autumn and summer:** the ground beside the road changes as before.
  - **Night:** lit like everything else.
- **Water:** where a trail runs along a beach it shows as packed earth on the sand. Fords are under water and take the 5B.3 underwater tint.

### `game/scripts/world.gd`
- **Flags:** `roads_on` (with `?roads=0` off) and `roads` (the network). `road_at(cell)` gives the road amount on a tile, 0 with roads off.
- **Build:** `generate()` builds the network and hands the road map to the terrain shader, with mipmaps.
- **Props:** `_chunk_props()` grows no tree, rock or bush on tiles with road above 0.3.
- **Grass:** `_grass_row()` puts no grass clumps on roads or well-trodden trails (above 0.45).
- **Map:** `_paint_chunk()` draws roads on the map in a dirt colour.

### `game/scripts/main.gd`
Reads `?roads=` / `--roads=` before `world.generate`.

## 4. Terrain integration

| Check | Result |
|---|---|
| Follows terrain heights | Yes. The roads are drawn on the terrain itself, so they can't float or clip. |
| Floating or clipping sections | None possible: there is no road mesh |
| Terrain gaps | None. The terrain mesh is identical (hash `1279805263` both ways). |
| Dirt-to-grass transition | Soft and ragged (§3), see `close.jpg` |
| Near water | Trails cross beaches as packed earth. Fords are rare and under water. |
| Vegetation | Unchanged everywhere except on the roads themselves, where nothing grows. Grass at the roadside is untouched. |

## 5. Screenshots

These are in `perf/roads/`, with **`?roads=0` on the left and roads on the right**, at the same places. They were rendered at 1280×720 with the Compatibility renderer under Xvfb (llvmpipe).

| Sheet | Rows |
|---|---|
| `close.jpg` | At eye level, looking along the way: the village at the start (the benchmark's village built), a road through open countryside, a trail through forest, a trail by the water |
| `zoom-near.jpg` / `zoom-normal.jpg` / `zoom-max.jpg` | The same four places from the game camera at zoom 0.55 / 1.0 / 3.2 |
| `seasons-night.jpg` | The countryside road in summer, autumn, winter (ruts through the snow) and at night by torchlight |
| `road_map.png` | The whole network (red = how much road, yellow = road middle) |

The places come from `perf_bench.gd` `_find_road_spots()`. It works the routes out on its own, so the places are the same with roads on or off.

Under thick forest the game camera mostly sees canopy with or without a trail (`zoom-normal.jpg`, forest row). Trails there are seen from eye level or where the canopy opens.

## 6. Performance

> **Software renderer.** All frame times are from **Chromium + ANGLE on Mesa llvmpipe**, a CPU rasteriser, at 1280×720. **These are not real-GPU numbers, and no real or integrated GPU was available.** Frame times vary ±10% between runs. Draw calls, triangles and memory are exact.

The browser build was run with `?bench=1&perf=1&roadbench=1`, once with `&roads=0` and once without, back to back. Data: `perf/roads/web-old.json` and `web-new.json`.

| Scene | Draw calls (old → new) | Triangles (old → new) | p50 ms (old → new) | p95 ms (old → new) |
|---|---|---|---|---|
| 1. Village (at the start, where the roads meet) | 568 → 567 | 1.90 M → 1.76 M | 637 → 595 | 876 → 812 |
| 2. Open countryside (on a road) | 356 → 340 | 2.20 M → 2.09 M | 675 → 619 | 1088 → 761 |
| 3. Forest trail | 379 → 379 | 2.19 M → 2.12 M | 661 → 641 | 791 → 723 |
| 4. Road near water | 307 → 304 | 1.32 M → 1.25 M | 492 → 477 | 555 → 538 |
| 5. Village + 30 soldiers | 619 → 617 | 2.17 M → 2.01 M | 728 → 703 | 758 → 791 |
| 6. Max zoom over the village | 641 → 640 | 2.35 M → 2.25 M | 831 → 790 | 877 → 883 |

The default benchmark scenes, p50 ms (old → new):

| Scene | p50 ms |
|---|---|
| Open field | 569 → 596 |
| Forest | 778 → 898 |
| Village + 30 soldiers | 729 → 652 |
| Night village + 30 | 801 → 745 |
| Area transitions | 727 → 681 |

These are mixed both ways and within this renderer's noise.

**Memory, size and generation:**

| Measure | `?roads=0` | Roads | Change |
|---|---|---|---|
| Texture memory | 13.8–15.3 MB | 16.5–17.9 MB | **+2.6–2.7 MB**: the 1024² RG8 road map with mipmaps |
| Video memory | 37.2–58.1 MB | 39.8–60.7 MB | the same +2.6 MB |
| `index.pck` raw | 9,994,288 B (`main`) | 10,009,056 B | **+14.8 KB** (script and shader text) |
| `index.pck` gzipped | 8,156,413 B | 8,168,991 B | **+12.6 KB** |
| Road build at world start | none | **439 ms in the browser** (214 ms native) | part of `world.generate()` |
| Browser load to first frame | 11.6 s | 12.2 s | +0.6 s, the road build plus noise |
| Props drawn | e.g. 4,842 | 4,666 | −1 to −4%: no trees or rocks on the roads |

**Reading it:**
- **Draw calls:** unchanged. The roads are part of the terrain's one material: no new meshes or draw calls.
- **Triangles:** 3–7% fewer, because there are fewer props on the roads.
- **Per-pixel cost:** one more texture read per terrain pixel and some noise on road pixels. On llvmpipe this is lost in the noise.
- **Real costs:**
  - **Road build:** about 0.4 s at world start in the browser, once per game load.
  - **Road map:** 2.7 MB of texture memory.

## 7. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (roads on) | **336 ok, 0 FAIL — "Smoke test passed."** |
| `--roads=0` | **334 ok, 0 FAIL — passed** |

New checks:
- **Same every time:** the roads are the same every time they're worked out (26 routes, the same road map byte for byte).
- **Nothing grows on roads:** nothing grows on the roads by the start (270 road tiles, 0 with a prop).
- **Drawn:** the terrain draws the roads.
- **Off:** with `--roads=0` there are no roads and the shader's roads setting is off.

Updated checks:
- **Grass clumps:** "grass clumps are the same as before" now expects no clumps on roads, the new rule (5,900 clumps around the start, against 7,188 with `--roads=0`).
- **Building on grass:** the "building on grass clears it" check picks a grass tile that isn't on a road.

Both checks still pass with `--roads=0` against the old numbers.

| Item | Result |
|---|---|
| Road positions and generation | New. Deterministic (same mask every build) and the same on every machine. Not saved. |
| Terrain heights, geometry and collision | **Unchanged.** The terrain mesh hash is `1279805263` both ways, and the 5A "terrain heights, normals and blends are exactly the same" check passes. |
| Walking and sailing | **Rules unchanged.** The walk/sail hash around the start differs with roads on (`4209641608` against `3082881264`) only because trees and rocks that stood on road tiles are gone. With `--roads=0` it's exactly as before. |
| Player movement and NPC navigation | Code unchanged. They walk the island as before, and road tiles are simply free of props. |
| Building placement | Unchanged: you can build on a road (it's grass or sand underneath). The building checks pass. |
| Save/load | **Format unchanged**, and the save and reload checks pass. Roads aren't saved, since the seed gives them. |
| Multiplayer | No networking, Worker or Turso code was touched, and the server doesn't generate the world. Every client builds the same roads from the seed. Not run live: there is no multiplayer harness. |
| Terrain and water visuals | All 5A, 5B.1, 5B.2 and 5B.3 checks pass, and the water flags are unchanged |

## 8. Files

| File | Change |
|---|---|
| `game/scripts/roads.gd` | **New.** The road network: places, spanning tree, traffic, A* routing, smoothing, road map. |
| `game/scripts/world.gd` | `roads_on`, `roads`, `road_at()`. Builds the roads in `generate()`. No props or grass on roads, and roads on the map. |
| `game/scripts/main.gd` | `?roads=` / `--roads=` |
| `game/shaders/terrain_detail.gdshader` | Draws roads and trails from the road map |
| `game/scripts/perf_bench.gd` | `?roadbench=1` scenes, `_find_road_spots()`, road build time recorded |
| `game/tools/roads_shots.gd` | **New.** Before/after renders. |
| `game/tools/smoke_test.gd` | Road checks, and the grass checks updated for roads |
| `perf/roads/*` | Screenshots, road map, browser benchmark |

## 9. Assets and licences

**None added.** Roads use the Phase 5A ground textures (Poly Haven, CC0, already credited in `game/models/CREDITS.md`) and procedural noise.

## 10. Known limitations

1. **Old saves:**
   - **Felled trees:** a save made before roads keeps its record of felled trees. If one of those trees stood where a road now runs, its stump can show on the road.
   - **Buildings:** buildings in such a save stay where they are, even on a road.
   - Nothing breaks either way.
2. **Paths between the player's own buildings aren't drawn.** Buildings are placed during play. Worn paths between them would need the road map updated as you build, so this is left for 5C.2. The main roads all meet at the start, where the village grows.
3. **Some sections are hidden in forest.** Trails through thick forest only clear the trees on the trail's own tiles, so from the game camera they're mostly under canopy.
4. **No bridges.** Roads ford shallow water when they must and never cross deep water.
5. **No walking-speed bonus.** Roads are a look and a cleared way, not faster.
6. **Road map cost:** 2.7 MB of GPU texture memory for the 1024² road map. It could be halved by packing it, see §11.
7. **Load time:** world start is about 0.4 s longer in the browser.
8. **Original terrain:** with `?terrain=0` the roads are still worked out and props kept off them, but the old terrain shader doesn't draw them.
9. **Software-renderer numbers only.**

## 11. Recommendations for Phase 5C.2

1. **Village paths:** worn paths from each building to the village centre, updated in the road map as you build, plus trodden ground in front of doors.
2. **Bridges and fords:** a small wooden bridge or stepping stones where a road meets water, using the existing building pipeline.
3. **Wider forest clearings:** clear a 2–3 m band of trees along trails through forest (props only), so trails show from the game camera.
4. **Roadside details:** milestones or a signpost where roads branch, very sparse, as props with no gameplay.
5. **Road map memory:** pack it into a single 8-bit channel, or keep it only around the player, to save about 2 MB.
6. **Gameplay (optional, your call):** a small walking-speed bonus on roads, which would make the network useful as well as good-looking.

## How to compare

- In the browser: open the game with `?roads=0` for the island without roads. The default has them.
- Native:

```bash
godot --path last-light/game -- --roads=0
```

- Screenshots, rendered once with the flag and once without:

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/roads_shots.gd -- --roads=0
```

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/roads_shots.gd
```
