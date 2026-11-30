# Phase 5D.1: rocks, cliffs and natural formations

Branch `claude/rocks-5d1`, from `main` at `e1cd0d9`. All Phase 5 work up to 5C.4 is merged (#46–#51); 5B.4, 5B.5 and 5C.3 were skipped at your request. The branch has not been merged and there is no pull request; it is waiting for review.

**In short:**
- **New rocks:** the island gets about 2,700 new decorative rocks in 7 kinds (stone scatters, single stones, two boulder shapes, large formations and two layered outcrops), placed from the existing world data:
  - **Cliffs and steep ground:** layered outcrops and formations on rock ground and steep slopes.
  - **Shore and open ground:** stone scatters along the shore and on exposed ground, with sparse boulders in open grass.
  - **Forest:** mossy boulders.
- **Harvestable rocks:** now drawn in three shapes instead of one. Their gameplay is unchanged.
- **Rock ground and steep slopes:** in the terrain itself they now show layered stone, with bands, warmer and cooler layers, and a gritty, earthy edge where rock meets turf.

How it's built:
- **No new assets:** all the geometry is made in code. It uses the existing rock texture and one shared material.
- **Unchanged:** terrain heights, collision, walkable areas, world generation, roads, saves and multiplayer.
- **Comparison mode:** `?rocks=0` gives exactly the 5C.4 look.

## 1. Audit

| Part | Before 5D.1 |
|---|---|
| Rock props | `rock`, `iron_rock`, `gold_rock` and `rubble`, placed per tile from a hash. `rock` is drawn with **one** model (`models/nature/rock.glb`, Quaternius Stylized Nature MegaKit, CC0, 82 triangles, textured `rock.png`); the ore rocks use procedural spheres. Every harvestable rock looked the same. |
| Rock ground | `ROCK` terrain type on the island's peaks (about 6,000 tiles), with rock props on 20% of its tiles |
| Cliffs and steep ground | No cliff geometry. Steep slopes are the terrain mesh, drawn as rock by the 5A shader where the slope is steep, as a single flat rock texture. Few tiles are steep: about 3,300 tiles change height by more than 0.3 m across a tile. |
| Coast | Sand and grass shores. No rock at the water (5B reports). |
| Drawing | Prop chunks (16 tiles): one MultiMesh per kind, merged or textured meshes, shared materials; per-instance season data. Trees and bushes have far models past 40 m; the rock model relies on automatic mesh LOD. |
| Seasons | Rocks get a frost tint in winter (`frost = 0.3`) |
| Earlier phases | 4A nature models, 5A terrain textures, 5C roads and roadside details: all reused |

## 2. What changed

### Rock meshes: `game/scripts/rock_meshes.gd` (new, original work)
- **How each rock is made:**
  1. Start from an icosphere.
  2. Roughen it with 3D noise.
  3. Stretch it to a shape.
  4. Cut it with 4–6 random planes. The cuts give the flat broken faces and sharp edges of real stone, and **angular, irregular silhouettes**. The bottom is always cut flat.
  5. Flat-shade the faces.
- **Texture:** a box projection, so the shared `rock.png` wraps without seams.
- **Per vertex:** a slight warm or cool tint per rock, and a "layered" flag for outcrops.
- **Same every time:** built at load from a fixed seed. There are no files and nothing to download.

| Kind | What | Triangles |
|---|---|---|
| `rk_stones` | A scatter of 4–6 small stones | 400 |
| `rk_stone` | A single knee-high stone | 320 |
| `rk_boulder_a` / `rk_boulder_b` | Two boulders, about 1.3 m and 1.7 m | 320 each |
| `rk_formation` | Four big rocks leaning together (about 3–4 m) | 1,280 |
| `rk_outcrop` / `rk_outcrop_b` | Layered slabs stacked and stepped back, like strata | 400 / 320 |

**Placement variation:** every rock is turned to a random angle, sized 0.7–1.45×, tilted slightly and sunk into the ground. Outcrops face down the slope and sit lower in it.

### One material: `game/shaders/prop_rock.gdshader` (new)
- **Base:** the texture's grain on a believable grey stone colour, the same approach as the terrain.
- **Weathering:** paler upper faces, darker low down and in crevices.
- **Cracks:** thin, broken and only here and there.
- **Outcrops:** darker bands and alternating warmer and cooler layers.
- **Moss and lichen:**
  - **Moss** grows on the upward faces where the rock lies: strongest in forest, some at forest edges, little on sand and rock ground.
  - **Lichen** spots appear in the open.
- **Winter:** snow settles on the upward faces, with a light frosting on the sides.
- **Per rock:** a shade from a hash, as for props.
- **Cost:** one texture read and a few value-noise calls per pixel, with no extra passes.

### Placement: `game/scripts/rock_scatter.gd` (new)
Rocks are decided tile by tile when a prop chunk is drawn, from the terrain type, the tile's slope (from the terrain's own corner heights), the water and the forest, plus a hash of the tile and of its 5-tile block so they come in loose groups. **They're deterministic from the seed.**

| Where | What |
|---|---|
| Rock ground and slopes steeper than 0.3 m per tile | Layered outcrops (more on steeper ground), formations, stones between |
| Shore (sand and grass within 3 tiles of water) | Stone scatters, an occasional boulder |
| Forest | A few boulders, mossy |
| Open grass and sand | Sparse boulders, a few stones |

**On this seed:** 2,702 rocks over the island:

| Kind | Count |
|---|---|
| Stone scatters | 1,518 |
| Single stones | 601 |
| Boulders | 505 |
| Formations | 24 |
| Outcrops | 54 |

**Kept clear.** No rock lies:
- on or within one tile of a road, trail or village path, or on the roadside shoulder;
- on or near a building or a place to discover;
- within 14 tiles of the start;
- on water;
- on or right beside a tree, rock or bush, or on a roadside detail.

Big kinds need 1–2 tiles of room. Building something marks the nearby chunks for rebuilding, so rocks give way to new buildings and come back when they go.

**Not props:** they're never harvested and never block. That's why they're kept away from every route and building.

### World integration: `game/scripts/world.gd`
- **Flags:** `rocks_on` (with `?rocks=0` off), `rock_meshes` and `rock_scatter`.
- **Prop layers:** the rock meshes join the prop layers on one shared `ShaderMaterial`.
- **Chunk drawing:** prop chunks draw the rocks with the props, one MultiMesh per rock kind per chunk.
  - **Harvestable rocks:** drawn as one of three shapes by tile hash (the Quaternius model or one of the two new boulders). Their prop type, harvesting, blocking and counts are unchanged.
  - **Small kinds:** stone scatters and single stones are drawn only within 70 m of the camera (`visibility_range_end`) and cast no shadow.
  - **Instance data:** each rock gets its shade, winter flag, moss and lichen.

### Layered stone on cliffs: `game/shaders/terrain_detail.gdshader`, `rock_layers` uniform
- **Bands:** where the terrain is drawn as rock (rock ground and steep slopes), it now shows bands that follow the height (strata, bent by noise), warmer and cooler layers, and broad colour variation.
- **Edge:** the rock-to-turf edge passes through earth and grit instead of a sharp change.
- **Unchanged:** the terrain mesh and heights.

### Files
| File | Change |
|---|---|
| `game/scripts/rock_meshes.gd` | **New.** The rock meshes. |
| `game/scripts/rock_scatter.gd` | **New.** Where rocks lie, and their weathering. |
| `game/shaders/prop_rock.gdshader` | **New.** The shared rock material. |
| `game/scripts/world.gd` | `rocks_on`; rocks drawn in prop chunks; harvestable rocks in three shapes; rock instance data; small-stone draw distance; chunks rebuilt around building changes; `rock_layers` passed to the terrain |
| `game/shaders/terrain_detail.gdshader` | `rock_layers`: layered stone and earthier edges |
| `game/scripts/main.gd` | `?rocks=` / `--rocks=` |
| `game/scripts/perf_bench.gd` | `?rockbench=1` scenes, `_find_rock_spots()`, `_trees_near()` |
| `game/tools/rocks_shots.gd` | **New.** Before/after renders and the rock line-up. |
| `game/tools/smoke_test.gd` | 5D.1 checks |
| `perf/rocks/*` | Screenshots and browser benchmark |

## 3. Assets and licences

**No new assets.**
- **Rock meshes:** made in code, original work for this project.
- **Rock texture:** `models/nature/rock.png`, the existing one from Quaternius' Stylized Nature MegaKit, **CC0 1.0** (already credited in `game/models/CREDITS.md`).
- **Terrain layering:** uses the Phase 5A Poly Haven CC0 textures already in the game.

## 4. Screenshots

These are in `perf/rocks/`, with **`?rocks=0` (5C.4) on the left and 5D.1 on the right**, at the same places. They were rendered at 1280×720 with the Compatibility renderer under Xvfb (llvmpipe).

| Sheet | Rows |
|---|---|
| `lineup.jpg` | Every kind on open ground: stone scatter, single stone, boulder A, boulder B (mossy), formation, outcrop, outcrop B |
| `cliffs.jpg` | Steep ground with outcrops, at eye level and from the game camera; rock ground with a formation, at eye level and from the game camera (layered stone in the terrain) |
| `places.jpg` | The shore (stones by the water); the forest (a mossy boulder); open countryside (sparse boulders), each at eye level and from the game camera |
| `village-zoom.jpg` | The start from the game camera (no rocks near the start, by design); cliffs and countryside at the farthest zoom |
| `seasons.jpg` | Cliffs in summer, autumn, winter (snow on rocks) and at night |

**Notes:**
- **Forest eye-level shot:** in places it looks into a trunk. The game-camera view shows the forest boulder.
- **Bench places:** in the benchmark and shots the player stands on the chosen rock's tile, so a boulder can surround the player. See §7.

## 5. Performance

> **Software renderer.** All frame times are from **Chromium + ANGLE on Mesa llvmpipe**, a CPU rasteriser, at 1280×720. **These are not real-GPU numbers, and no real or integrated GPU was available.** Frame times vary ±10% between runs. Draw calls, triangles and memory are exact.

The browser build was run with `?bench=1&perf=1&rockbench=1`, once with `&rocks=0` and once without, back to back. Data: `perf/rocks/web-old.json` and `web-new.json`.

| Scene | Draw calls (old → new) | Triangles (old → new) | p50 ms (old → new) | p95 ms (old → new) |
|---|---|---|---|---|
| Starting village | 605 → 665 | 1.79 M → 2.03 M | 645 → 658 | 697 → 831 |
| Open countryside (field) | 303 → 335 | 2.07 M → 2.11 M | 628 → 606 | 727 → 755 |
| Open countryside (boulders) | 575 → 637 | 2.33 M → 2.52 M | 697 → 690 | 815 → 763 |
| Dense forest | 332 → 371 | 2.38 M → 2.45 M | 899 → 856 | 1401 → 1201 |
| Forest boulder | 306 → 346 | 1.99 M → 2.06 M | 754 → 682 | 916 → 891 |
| Rocky shore | 326 → 358 | 2.02 M → 2.06 M | 615 → 631 | 715 → 717 |
| Cliffs and steep ground | 434 → 514 | 1.84 M → 2.09 M | 685 → 722 | 1268 → 1201 |
| Rock ground (formation) | 359 → 426 | 1.97 M → 2.24 M | 728 → 673 | 800 → 803 |
| Village + 30 soldiers | 659 → 722 | 2.02 M → 2.27 M | 763 → 746 | 902 → 877 |
| Maximum zoom (cliffs) | 544 → 624 | 1.99 M → 2.25 M | 893 → 867 | 1013 → 1042 |

**Memory, size and loading:**

| Measure | `?rocks=0` | 5D.1 | Change |
|---|---|---|---|
| Draw calls | | | **+32 to +80** (+10–18%): one MultiMesh per rock kind per prop chunk, plus their shadows |
| Triangles | | | **+2% to +14%** (counts include the shadow passes; large formations cast shadows) |
| Texture memory | 16.5–18.0 MB | 16.5–18.0 MB | **identical** (the existing rock texture) |
| Video memory | | | **+0.3–0.4 MB** (the rock meshes and instance buffers) |
| `index.pck` raw | 10,033,392 B (`main`) | 10,051,952 B | **+18.6 KB** (scripts and shader) |
| `index.pck` gzipped | 8,186,996 B | 8,202,061 B | **+15.1 KB** |
| Rock meshes at load | | | a few ms (7 meshes, about 3,400 triangles in all) |
| Rock placement | | | decided per prop chunk as it's built: about 1 ms per chunk natively (about 4 µs per tile, most tiles exit early) |
| Browser load to first frame | 14.8 s | 14.0 s | within run-to-run variation |

**Reading it:**
- **Draw calls and triangles:** these are the costs, the same pattern as the other prop kinds.
- **Frame time:** p50 changes are −10% to +5%, mixed both ways and within this renderer's noise.
- **Shadow triangles:** the triangle increase near the start (about +240 k) is mostly shadows of the formations and of the harvestable rocks' new shapes.
- **Reducing them:** both costs can be cut by merging the rock kinds into fewer MultiMeshes, and by making only the big kinds cast shadows (§8).

## 6. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5D.1) | **345 ok, 0 FAIL — "Smoke test passed."** |
| `--rocks=0` | **343 ok, 0 FAIL — passed** |

New checks:
- **Deterministic and clear:** decorative rocks are the same every time, in 7 kinds. There are 990 within 200 tiles of the start, and none is on a road, path, building, place, prop, roadside detail or water (0 bad).
- **Drawing:** rocks are drawn with the props (275 near the start), every rock mesh on one shared material.
- **Terrain:** the terrain draws layered stone on rock ground.
- **Off:** with `--rocks=0` there are no decorative rocks and no layered stone.

| Item | Result |
|---|---|
| Terrain geometry and heights unchanged | **Yes.** The terrain mesh hash is `1279805263` both ways, and the 5A terrain check passes. |
| Collision unchanged | **Yes.** The walk/sail hash is `4209641608`, identical to 5C.4. Rocks are not props and don't block. |
| Player movement unaffected | **Yes.** No code touched, and the movement checks pass. |
| Building placement unaffected | **Yes.** `can_build` is untouched. Rocks give way to buildings; the building checks pass. |
| Road and path positions unchanged | **Yes.** The road checks pass, and rocks keep off roads, trails, paths and their shoulders. |
| Rocks don't block important routes | **Yes.** They don't block at all, and they're kept away from every route, building and place. |
| Deterministic placement | **Yes** (checked above) |
| Harvestable rocks | **Unchanged** in type, count, harvesting and blocking: "every tree, rock and bush within view distance is drawn (4666 of 4666)" passes both ways. Only their shape varies. |
| Save/load | **Yes.** Nothing new is saved, and the save and reload checks pass. |
| Multiplayer | No networking, Worker or Turso code was touched; everything comes from the seed on each device. Not run live: there's no harness. |
| Seasons | Season checks pass. Snow on rocks in winter, see `seasons.jpg`. |
| Comparison modes | `?rocks=0`, `?roadside=0`, `?roadSurface=0`, `?roads=0`, `?water=0`, `?terrain=0` and the others are all still read; the smoke test passes with `--rocks=0`. |

## 7. Known limitations

1. **Decorative rocks don't block.** The player and NPCs can walk through a boulder or formation. To keep this from showing, rocks are kept off every road, trail, path, building and place, and away from the start. You can still walk through one if you step into it off the paths. Making them solid would change collision, which this phase must not do.
2. **No true cliffs.** The island's heights are gentle (few slopes steeper than 0.3 m per tile) and can't change. "Cliffs" are steep ground drawn as layered stone, with outcrops on it, not new cliff walls.
3. **Rocky coastline:** there is no rock ground at the water on this island. The shore gets stone scatters and occasional boulders instead.
4. **Draw calls and shadows:** +10–18% draw calls near rocky areas (§5).
5. **Rocks in thick forest** are mostly under the canopy from the game camera.
6. **Software-renderer numbers only.**

## 8. Recommendation: Phase 5D.2, forest floor and ground vegetation

1. **One scatter system:** merge the roadside details (5C.4) and the decorative rocks (5D.1) into one per-chunk scatter MultiMesh, choosing parts per instance. That cuts their draw calls to about 2 per chunk, before adding forest-floor scatter.
2. **Forest floor:**
   - fallen branches, leaf litter patches, ferns, mushrooms and moss patches;
   - placed by tree density, so they're densest under the canopy and thinner at edges;
   - deterministic and not props, using the same pattern as `rock_scatter.gd`.
3. **Ground vegetation:**
   - **Clump types:** varied grass clumps (tall and short, flowering, dry), placed by moisture and shade.
   - **Meadows:** wildflower meadows in open grass.
   - **Water edges:** reeds and rushes along lakes and shallow water.
4. **Seasons:** ferns brown in autumn, flowers gone in winter, everything flattened under snow. The same instance-data approach as the bushes and rocks.
5. **Shadows:** only rocks above about 1 m and vegetation above about 0.5 m cast shadows.
6. **Real-GPU check:** measure on integrated graphics and phones before adding dense ground cover.

## How to compare

- In the browser: `?rocks=0` for the 5C.4 look. The default is 5D.1.
- Native:

```bash
godot --path last-light/game -- --rocks=0
```

- Screenshots, rendered once with the flag and once without:

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/rocks_shots.gd -- --rocks=0
```

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/rocks_shots.gd
```
