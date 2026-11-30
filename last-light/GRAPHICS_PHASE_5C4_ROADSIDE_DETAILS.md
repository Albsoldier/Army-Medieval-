# Phase 5C.4: roadside details and environmental integration

Branch `claude/roadside-5c4`, from `main` at `0e29acb`. The branch has not been merged and there is no pull request; it is waiting for review.

**Git state checked before starting:**
- **Merged:** 5C.1 (#49) and 5C.2 (#50) are both in `main`, so this phase builds on `main`.
- **Skipped as asked:** 5C.3 (bridges). **No bridges were added.**

**In short:**
- **Roadside details:** 606 small details now lie along the 3 km of roads and trails, in loose natural groups. There are 9 kinds:
  - pebbles and gravel;
  - small rocks;
  - flowers and low plants;
  - fallen branches and logs, in forest;
  - wooden posts by the village;
  - stone cairns marking trails;
  - remnants of old stonework;
  - **wooden signposts at the 6 road junctions**.
- **The ground beside the way:** trampled and uneven, with mud on low ground near water and leaf litter in autumn.
- **Forest trails:** stand out from the forest floor, with sparser undergrowth beside them.
- **Around the village:** worn, trodden ground around every building people use and around gates.

How it's built:
- **Deterministic:** everything comes from the seed and the existing roads. Nothing is saved and there's no gameplay: the details are not props, so they're never harvested, never block and never stand on a road, path, building, place, prop or water.
- **Drawing:** they're drawn with the existing prop-chunk system, one MultiMesh per kind per chunk, with the props' own materials and seasons.
- **Comparison mode:** `?roadside=0` gives exactly the 5C.2 look.

## 1. Existing implementation (reviewed)

| Part | State before 5C.4 |
|---|---|
| Roads | 5C.1 `roads.gd`: 26 routes from the seed, a 1024² road map (R = road amount, G = road middle) |
| Surfaces | 5C.2 shader: earth, cart tracks, cobbles at 12 `paved` spots, seasons, village footpaths (`village_paths.gd`) |
| Props | `world.gd`: trees, rocks and bushes per tile from a hash; none on road tiles above 0.3. Drawn in 16-tile prop chunks, one MultiMesh per kind, merged meshes, `prop_rigid` and `prop_leaves` shaders with per-instance season data. |
| Grass | Clumps around the player; none on roads or paths above 0.45 |

## 2. What changed

### Roadside details (`game/scripts/roadside.gd`, new)
- **Where they can go:** `build()` marks the **shoulder**, the band 2.6 tiles wide beside every road and trail. Each tile records how far it is from the edge and whether it's beside a road or a trail. There are 19,490 tiles on this seed.
- **Signposts:** one per junction, on the nearest clear shoulder tile beside a road. Junctions come from the 5C.2 `paved` spots.
- **What lies on a tile:** `kind_at()` decides when the tile's prop chunk is drawn, from a hash of the tile, the ground type and the distance from the edge. A hash of the 6-tile block around it scales the density, so details **come in loose groups** with empty stretches between, rather than evenly spaced.

| Kind | Where | On this seed |
|---|---|---|
| Pebbles and gravel | Any shoulder | 218 |
| Flowers and low plants | Grass and forest edges, a little back from the way | 200 |
| Small rocks | Open ground | 57 |
| Fallen branches | Forest | 40 |
| Logs | Forest | 18 |
| Cairns (trail markers) | Beside trails | 30 |
| Wooden posts | Beside the roads within about 55 m of the start | 19 |
| Old stonework | In a few stretches along roads, away from the village | 18 |
| Signposts | At road junctions | 6 |
| **Total** | | **606** |

- **Kept clear:** a tile gets nothing if it is any of the following:
  - water, or at the water's edge;
  - a road above 0.25 or a village path;
  - a building or a place to discover;
  - a tile already holding a tree, rock or bush.
- **Building over a detail:** building on a detail's tile clears it, and it's back when the building goes. That's because `add_structure` and `remove_structure` mark the prop chunk for rebuilding.
- **Cost:** built once at world start, in 170 ms in the browser (110–170 ms native).

### Drawing (`game/scripts/world.gd`)
- **Prop kinds:** the 9 kinds are added to `DRAW_TYPES`. Their shapes are small, low-poly parts in muted earth and stone colours, in `_prop_parts()`, merged like every other prop. They're drawn by `_build_prop_chunk()` with the same MultiMesh per kind per chunk, the same two prop materials, and per-instance season data.
- **Not counted as props:** they're counted in a separate `details` count, so `props_drawn` and every prop rule are unchanged.
- **Bigger draw size:** `DETAIL_SCALE` draws the smallest kinds 1.25–1.7× their part size, so they read from the game camera.
- **Seasons:**
  - Flower heads use the bushes' "berries" mechanism: they're hidden in winter.
  - Flower leaves take the season's tint, like bushes.
  - Wood and stone frost over in winter, at 0.45 as against 0.3 on rocks.
  - Nothing disappears between seasons or zoom levels except the winter flower heads, the same rule as the bushes' berries.
- **Forest trails:** beside forest trails, within 1.2 tiles of the edge, about 65% of the grass clumps are left out (by tile hash). The trail surface then shows between the trees. **Tree placement is unchanged:** only the road-tile exclusion from 5C.1 applies.

### Ground beside the way (`game/shaders/terrain_detail.gdshader`, `roadside` uniform)
- **Trampled ground:** the shoulder (the soft edge of the road map) is trampled and uneven, varying from a little darker to a little paler. The grass there is slightly paler and drier, where people step off the road.
- **Mud on low ground by the water:** on low ground (between −0.4 and 0.5 m) the road and its shoulder turn to dark-brown mud in patches. It's rougher than water, so it doesn't shine.
- **Leaf litter:** in autumn it gathers along the shoulders.
- **Forest trails:** their earth is a little paler than the dark forest floor, so they show.

### Village integration (`game/scripts/village_paths.gd`)
- **Worn ground:** with `worn_ground` on (this phase), every building people walk to, and every gate, gets a soft, ragged patch of trodden ground around it, fainter than a path.
- **Gates:** they also join the path network, so paths lead out through them.
- **Unchanged:** the 5C.2 paths, building placement and construction rules.

### Flags and files
| File | Change |
|---|---|
| `game/scripts/roadside.gd` | **New.** The shoulder, signposts, and what lies where. |
| `game/scripts/world.gd` | `roadside_on` and `roadside`; the 9 detail kinds and their shapes; `DETAIL_SCALE`; details drawn in prop chunks; season and frost rules for them; sparser grass beside forest trails; prop chunks rebuilt on building changes |
| `game/scripts/village_paths.gd` | `worn_ground`: worn ground around buildings and gates; gates join the paths |
| `game/shaders/terrain_detail.gdshader` | `roadside`: trampled shoulders, mud on low ground by water, autumn leaf litter, paler forest trails |
| `game/scripts/main.gd` | `?roadside=` / `--roadside=` |
| `game/scripts/perf_bench.gd` | The roadside build time is recorded |
| `game/tools/roads_shots.gd` | A line-up of all the details, and close-ups |
| `game/tools/smoke_test.gd` | 5C.4 checks; the grass reference follows the forest-trail rule |
| `perf/roadside/*` | Screenshots and browser benchmark |

## 3. Assets and licences

**None added.** Every detail is built in code from Godot primitive meshes (spheres, cylinders, boxes) in `_prop_parts()`, drawn with the existing prop shaders. The ground effects use the Phase 5A Poly Haven CC0 textures already credited in `game/models/CREDITS.md`.

## 4. Screenshots

These are in `perf/roadside/`, with **`?roadside=0` (5C.2) on the left and 5C.4 on the right**, at the same places with the same buildings. They were rendered at 1280×720 with the Compatibility renderer under Xvfb (llvmpipe).

| Sheet | Rows |
|---|---|
| `details.jpg` | The line-up of the kinds (pebbles, rock, flowers, branch, log, post, cairn, stonework) on the countryside road; a signpost at a junction; a cairn beside a trail; flowers at a road edge |
| `roadside.jpg` | Countryside road at eye level and from the game camera; the trail by the water at eye level and from the game camera |
| `forest-village.jpg` | Forest trail at eye level; the village entrance at eye level and from the game camera; the village from above (worn ground around buildings, paths out through the gates) |
| `junction.jpg` | A cobbled junction from the game camera at two zooms; the countryside road at zoom 1.0 and 3.2 |
| `seasons.jpg` | Spring up close; summer; autumn (leaf litter, autumn flowers); winter from the camera and up close (frosted details, no flower heads); night |

**Note:** under thick forest the game camera sees mostly canopy in both modes, so forest trails are shown at eye level.

## 5. Performance

> **Software renderer.** All frame times are from **Chromium + ANGLE on Mesa llvmpipe**, a CPU rasteriser, at 1280×720. **These are not real-GPU numbers, and no real or integrated GPU was available.** Frame times vary ±10% between runs. Draw calls, triangles and memory are exact.

The browser build was run with `?bench=1&perf=1&roadbench=1`, once with `&roadside=0` (5C.2) and once without, back to back. Data: `perf/roadside/web-old.json` and `web-new.json`.

| Scene | Draw calls (old → new) | Triangles (old → new) | p50 ms (old → new) | p95 ms (old → new) |
|---|---|---|---|---|
| Starting village | 579 → 623 | 1.80 M → 1.81 M | 567 → 569 | 627 → 609 |
| Village with 8 spread player buildings | 580 → 624 | 1.80 M → 1.81 M | 577 → 565 | 614 → 681 |
| Open countryside | 340 → 363 | 2.09 M → 2.08 M | 635 → 663 | 824 → 846 |
| Forest road and trail | 389 → 417 | 2.21 M → 2.24 M | 651 → 636 | 696 → 701 |
| Road junction | 395 → 435 | 1.94 M → 1.93 M | 682 → 712 | 1113 → 1028 |
| Roads near water | 304 → 351 | 1.25 M → 1.27 M | 464 → 464 | 478 → 487 |
| Winter (countryside road) | 325 → 345 | 2.11 M → 2.12 M | 502 → 491 | 581 → 548 |
| Village + 30 soldiers | 631 → 673 | 2.03 M → 2.04 M | 676 → 650 | 756 → 727 |
| Max zoom over the village | 662 → 718 | 2.25 M → 2.27 M | 838 → 812 | 955 → 874 |

**Away from roads:** open field 311 → 311 draw calls, 545 → 564 ms p50; forest 334 → 332 draw calls.

**Memory, size and loading:**

| Measure | 5C.2 (`?roadside=0`) | 5C.4 | Change |
|---|---|---|---|
| Draw calls | | | **+20 to +56** near roads (+6–15%): one MultiMesh per detail kind per prop chunk where that kind lies, and their shadows |
| Triangles | | | **+0.3–1.6%** (the details are a few hundred triangles each) |
| Texture memory | 16.5–17.9 MB | 16.5–17.9 MB | **identical** (no textures) |
| Video memory | 40.2–62.7 MB | 40.2–62.8 MB | +0.1 MB (instance buffers) |
| `index.pck` raw | 10,023,136 B (`main`) | 10,033,392 B | **+10.3 KB** |
| `index.pck` gzipped | 8,177,489 B | 8,186,996 B | **+9.5 KB** |
| Roadside build at world start (browser) | none | **170 ms** | once per load |
| Browser load to first frame | 12.8 s | 10.8 s | run-to-run variation (warm cache on the second run) |
| Props drawn | e.g. 4,666 | 4,666 | **unchanged**: details aren't props |

**Reading it:**
- **Draw calls:** the real cost. There are 9 detail kinds, each drawn per prop chunk where it lies, the same pattern as the props.
- **Frame time:** p50 changes are −4% to +5%, mixed both ways and within this renderer's noise.
- **On a real GPU:** a few dozen small instanced draws are cheap.
- **Reducing draw calls:** this could be cut by merging all detail kinds into one mesh with per-part visibility, see §8.

## 6. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5C.4) | **342 ok, 0 FAIL — "Smoke test passed."** |
| `--roadside=0` | **340 ok, 0 FAIL — passed** (the 5C.2 grass counts, 5,924) |
| `--roadSurface=0` | **338 ok, 0 FAIL — passed** |
| `--roads=0` | **334 ok, 0 FAIL — passed** (exactly the pre-roads island: 7,188 clumps, walk/sail hash `3082881264`) |

New checks:
- **Deterministic and clear:** roadside details are the same every time, in all 9 kinds, 606 of them, none on a road, path, building, prop or water (0 bad), with 6 signposts.
- **Not props:** roadside details are drawn with the props (101 near the start) but aren't counted as props.
- **Buildings:** building over a roadside detail clears it, and it's back when the building goes.
- **Off:** with `--roadside=0` there are no roadside details and the shader setting is off.

Updated check:
- **Grass reference:** "grass clumps are the same as before" now follows the forest-trail rule (5,920 clumps around the start, 4 fewer than 5C.2).

| Item | Result |
|---|---|
| Road and footpath positions unchanged | **Yes.** The road map is unchanged and "the roads are the same every time" passes. The 5C.2 path checks pass. |
| Deterministic across repeated generation | **Yes** (checked above) |
| Terrain shape and collision unchanged | **Yes.** The terrain mesh hash is `1279805263`. |
| Player movement and speed unchanged | **Yes.** No code touched. **The walk/sail hash is `4209641608`, identical to 5C.2**, so no detail blocks anything. |
| Building placement unchanged | **Yes.** `can_build` is untouched, and all building checks pass. |
| No unexpected objects block roads or paths | **Yes.** Details are never on road or path tiles and never block. |
| Save/load | **Yes.** Nothing new is saved, and the save and reload checks pass. |
| Multiplayer | No networking, Worker or Turso code was touched; everything comes from the seed on each device. Not run live: there's no harness. |
| Seasons | Season checks pass, and the seasons are rendered in `seasons.jpg` |
| `?roads=0` | **Yes** (see above) |
| No bridges | **Yes.** None were added. |

## 7. Known limitations

1. **Draw calls:** +20–56 near roads, one per detail kind per chunk. See §8 for how to cut them.
2. **Snow on details is a frost tint, not a snow cap:** rocks and stumps work the same way today. There's no geometry for snow on top.
3. **Signposts are plain boards:** no lettering, by design (no navigation markers).
4. **Details don't sway in wind.** Flowers use the leaf shader's gentle sway on their leaves only.
5. **Forest trails under thick canopy** are still mostly hidden from the game camera. Thinning the canopy would mean removing trees, which this phase doesn't do.
6. **Old stonework appears in a few stretches only** (10% of 16-tile blocks along roads), so some long roads have none.
7. **Software-renderer numbers only.**

## 8. Recommendation: Phase 5D, environmental details

1. **One detail mesh:**
   - **Merge** all roadside detail kinds into a single merged mesh, choosing which parts show per instance (the same trick as the berries). That cuts the draw calls back to about +2 per chunk.
   - **Extend** the same idea to future scatter details.
2. **Ground scatter away from roads:**
   - **What:** fallen branches and leaf litter in forests, wildflower meadows in open grass, reeds along lakes, driftwood on beaches.
   - **How:** the same deterministic, per-chunk, non-prop system as `roadside.gd`, driven by terrain type instead of the road shoulder.
3. **Snow caps:** a small white cap on rocks, logs and posts in winter, using the shader's frost value as a top-facing mask. No new meshes.
4. **Wind:** give flowers and tall grass a shared gentle wind animation, so meadows move together.
5. **Landmarks:** occasional larger natural features (a fallen giant tree, a standing stone, a spring) near places to discover, as visual-only props.
6. **Real-GPU check:** measure draw-call cost on integrated graphics and phones before adding more scatter.

## How to compare

- In the browser:
  - `?roadside=0` for the 5C.2 roads;
  - `?roadSurface=0` for 5C.1;
  - `?roads=0` for no roads;
  - the default is 5C.4.
- Native:

```bash
godot --path last-light/game -- --roadside=0
```

- Screenshots, rendered once with the flag and once without:

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/roads_shots.gd -- --roadside=0
```

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/roads_shots.gd
```
