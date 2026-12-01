# Phase 5D.3: environmental props and ruins

Branch `claude/env-props-5d3`, from `main` at `3386d23`. Everything through 5D.2 and the optional scatter batching (#53) is merged. Phase 5C.3 (bridges) was skipped at your request, and none were added. The branch has not been merged and there is no pull request; it is waiting for review.

**In short:**
- **Props and ruins:** about 440 abandoned props and small ruins across the island, in 13 kinds, all made in code.
- **24 old sites:** small clusters of foundations, broken walls, an arch, fragments and debris, as if a hamlet once stood there.
- **Where they lie, by surroundings:**
  - **Forest:** carts, fallen timber, fragments, old campfires.
  - **Beside roads:** fences, barrels, debris.
  - **Rocky ground:** broken walls, fragments, a watch-post stump.
  - **Shore:** barrels and washed-up timber.
  - **Around shrines:** small wayside shrines and fragments.
  - **Near the village:** wells, fences, barrels.
- **No new assets:** everything uses the existing shared materials.

How it's built:
- **Deterministic:** placement comes from the seed and nothing is saved.
- **No gameplay:** nothing is interactive, harvestable or blocking.
- **Kept clear:** away from roads, paths, buildings, places to discover and the islets.
- **Comparison mode:** `?envProps=0` gives the 5D.2 look.

## 1. Audit

| Part | Before 5D.3 |
|---|---|
| Places to discover | 31 from the seed (`_place_pois`): 2 lighthouses, 4 shipwrecks, 6 ruins, 4 caves, 4 shrines, 6 camps (5 on islets). Built by `poi.gd` with their own models and gameplay (looting, guards). **Untouched by this phase.** |
| Existing ruins | Only the 6 "ruins" places, which are gameplay landmarks. There were no small decorative ruins. |
| Abandoned objects | Only the "camp" places (gameplay). No carts, barrels, wells or fences outside the village. |
| Decorative systems | Roadside details (5C.4), decorative rocks (5D.1), ground vegetation (5D.2): per-tile, deterministic, not props, drawn in prop chunks with shared materials. Optional shared batching. |
| Materials | `prop_rigid` (flat-coloured parts, season frost) and `prop_rock` (textured stone: weathering, moss, lichen, snow) |
| Asset packs | Quaternius Stylized Nature, Medieval Village and Fantasy Props MegaKits; KayKit buildings; Poly Haven (all CC0). The village models are approved 4/5C work and are **not reused here**, so the village buildings stay unique to the village. |

## 2. What changed

### Props and ruins: `game/scripts/env_meshes.gd` (new, original work)

**Wood:** in the props' merged format, drawn with the shared `prop_rigid` material. Weathered greys and browns, broken silhouettes, frosted in winter like other props.

| Kind | What | Triangles |
|---|---|---|
| `ep_cart` | Abandoned cart tipped on one broken wheel, the other wheel and the shaft on the ground | 300 |
| `ep_barrels` | A barrel, one on its side, a crate with a loose lid board, a stave | 276 |
| `ep_fence` | Three posts (one leaning), rails, one rail fallen | 84 |
| `ep_timber` | A stack of rough-hewn beams, the top one slipped | 48 |
| `ep_campfire` | Ring of stones, charred logs, ash | 408 |
| `ep_debris` | Broken pottery, a pick handle, a rusted pail | 144 |

**Stone:** chipped blocks made like the 5D.1 rocks (an icosphere cut flat on six sides plus two chips), on the shared rock material. They get its weathering, moss (more than on rocks), lichen and winter snow, and **in autumn, fallen leaves gathered on top**, a new detail in `prop_rock.gdshader`.

| Kind | What | Triangles |
|---|---|---|
| `ep_well` | A stone well: ring of blocks, two posts and a lintel | 1,790 |
| `ru_wall` | A broken wall, courses stepping down where it fell, fallen blocks | 1,360 |
| `ru_foundation` | The outline of a small house with a doorway, one or two courses high | 1,760 |
| `ru_arch` | Two piers and an arch with one stone missing, one fallen | 1,040 |
| `ru_shrine` | A small wayside shrine: plinth, standing stone, roof slab, offerings | 471 |
| `ru_watch` | The broken stump of a round watch post | 3,760 |
| `ru_fragments` | A few toppled worked stones, moss-covered | 320 |

### Placement: `game/scripts/env_props.gd` (new)

**Old sites:** 24 on this seed. The island is split into 40-tile blocks, and about 1 in 7 holds a site on open land (grass, rock or forest from the noise). Each site is at least 60 tiles from the start and 22 from any place to discover, with none on islets.

**Other props:** everything else is decided tile by tile when a prop chunk is drawn (a hash of the tile, surroundings, and loose grouping).

| Where | What (roughly in order of likelihood) |
|---|---|
| Within 7 tiles of an old site | Fragments, walls, foundations, an arch, debris, barrels |
| 4.5–9 tiles from a shrine (outside its own ground) | Fragments, small wayside shrines |
| 16–42 tiles from the start | Fences, barrels, a well |
| 3 tiles beyond a road or trail shoulder | Fences, barrels and crates, debris |
| Forest | Fallen timber, fragments, carts, old campfires |
| Rock ground | Broken walls, fragments, a watch-post stump, an arch |
| Sand by the water | Barrels, timber, fragments |
| Open grass | Rare fragments, campfire remains, debris |

**On this seed:** about 440 props and ruins:

| Kind | Count |
|---|---|
| Fragments | 160 |
| Debris | 69 |
| Campfires | 68 |
| Timber | 43 |
| Carts | 23 |
| Barrels | 23 |
| Foundations | 23 |
| Walls | 21 |
| Arches | 7 |
| Fences, wells and the shrine | the rest |

Restrained, with room between them. Fences, wells and shrines are rare because the clearance rules leave little room near the village and the shrines.

**Kept clear:**
- **Routes and landmarks:** nothing on or within one tile of a road, trail or village path; nothing within two tiles of the roadside shoulder; no building, place to discover or the start.
- **Ground:** nothing on water, and the bigger kinds keep 1–3 tiles of room.
- **Other objects:** nothing on or right beside a tree, rock, bush or decorative rock, and nothing on a plant or roadside detail.
- **Islets:** nothing on the five islet places or any islet.

**Not props:** never interactive, harvested, blocking or saved. Building marks nearby chunks for rebuilding, so props give way to buildings and come back when they go.

### World integration: `game/scripts/world.gd`
- **Flags:** `env_props_on` (with `?envProps=0` off) and `env_props`.
- **Materials:** the new meshes join the prop layers. Wood uses the shared rigid material, stone the shared rock material taken from the 5D.1 boulders, so there's no new material.
- **Chunk drawing:**
  - prop chunks draw them with the other kinds;
  - they're sized 0.9–1.1× and set slightly into the ground;
  - barrels, debris and campfires are drawn within 90 m;
  - stone gets more moss, plus winter snow and autumn leaves;
  - wood frosts in winter.
- **Batching:** with `?scatterBatch=1` (off by default) the wooden kinds join a seventh shared batch.

### Files
| File | Change |
|---|---|
| `game/scripts/env_meshes.gd` | **New.** The props and ruins. |
| `game/scripts/env_props.gd` | **New.** Old sites, and where everything lies. |
| `game/scripts/world.gd` | `env_props_on`; meshes on shared materials; props drawn in chunks; their instance data and seasons; chunks rebuilt around building changes; seventh scatter batch |
| `game/shaders/prop_rock.gdshader` | Autumn leaves gathered on stone (custom.y = −1) |
| `game/scripts/main.gd` | `?envProps=` / `--envProps=` |
| `game/scripts/perf_bench.gd` | `?envbench=1` scenes, `_find_env_spots()` |
| `game/tools/env_shots.gd` | **New.** Before/after renders and the prop line-up. |
| `game/tools/smoke_test.gd` | 5D.3 checks, the places-to-discover hash, the batch check allows 7 |
| `game/models/CREDITS.md` | Entry for the code-made props and ruins |
| `perf/env_props/*` | Screenshots and browser benchmark |

## 3. Assets and licences

**No new assets.** All props and ruins are made in code (original work), recorded in `game/models/CREDITS.md`. The ruins use the existing rock texture (Quaternius Stylized Nature MegaKit, **CC0**). No texture sets were added.

## 4. Screenshots

These are in `perf/env_props/`, with **`?envProps=0` (5D.2) on the left and 5D.3 on the right**, at the same places. They were rendered at 1280×720 with the Compatibility renderer under Xvfb (llvmpipe).

| Sheet | Rows |
|---|---|
| `lineup.jpg` | An overview of the props and ruins (arch, wayside shrine, watch-post stump, fence, timber and others) |
| `ruins.jpg` | The old site nearest the start at eye level and from the game camera at three zooms |
| `forest-roadside.jpg` | A cart or timber in the forest (under the branches) and from the camera; a fence beside a road, close and from the camera |
| `coast-shrine.jpg` | Washed-up timber on the shore; beside a shrine; near a lighthouse; a well by the village |
| `seasons.jpg` | The old site in spring, summer, autumn (leaves on the stones) and winter (snow on stone, frosted wood) |

**Note:** several props are small and meant to be noticed in passing; from the game camera they read as details rather than landmarks. The well, wayside shrine and arch are rare by design.

## 5. Performance

> **Software renderer.** All frame times are from **Chromium + ANGLE on Mesa llvmpipe**, a CPU rasteriser, at 1280×720. **These are not real-GPU numbers, and no real or integrated GPU was available.** Frame times vary ±10% between runs. Draw calls, triangles and memory are exact.

The browser build was run with `?bench=1&perf=1&envbench=1`, once with `&envProps=0` (5D.2) and once without, back to back. Data: `perf/env_props/web-old.json` and `web-new.json`.

| Scene | Draw calls (old → new) | Triangles (old → new) | p50 ms (old → new) | p95 ms (old → new) |
|---|---|---|---|---|
| Starting village | 733 → 753 | 2.15 M → 2.18 M | 928 → 974 | 1227 → 1428 |
| Dense forest | 498 → 514 | 2.58 M → 2.57 M | 1219 → 1425 | 1522 → 1567 |
| Open countryside | 432 → 445 | 2.19 M → 2.20 M | 726 → 767 | 1174 → 1218 |
| Shore | 283 → 288 | 617 k → 621 k | 468 → 452 | 565 → 536 |
| Beside a shrine | 530 → 545 | 2.24 M → 2.26 M | 853 → 897 | 1270 → 1209 |
| Near a lighthouse | 223 → 229 | 416 k → 418 k | 407 → 424 | 444 → 473 |
| Old site (most ruins) | 473 → 492 | 2.32 M → 2.32 M | 733 → 742 | 1484 → 1317 |
| Forest prop | 562 → 587 | 2.24 M → 2.26 M | 942 → 949 | 1034 → 1076 |
| Roadside | 633 → 644 | 2.43 M → 2.44 M | 1067 → 1034 | 1591 → 1448 |
| Maximum zoom (old site) | 507 → 527 | 2.48 M → 2.50 M | 1055 → 1006 | 1138 → 1156 |
| Village + 30 soldiers | 774 → 786 | 2.30 M → 2.31 M | 1039 → 960 | 1153 → 1016 |

**Memory, size and loading:**

| Measure | `?envProps=0` | 5D.3 | Change |
|---|---|---|---|
| Draw calls | | | **+5 to +25** (+1.5% to +5%) |
| Triangles | | | **under +1.5%** |
| Texture memory | 16.5–17.9 MB | 16.5–17.9 MB | **identical** (no textures) |
| Video memory | | | **+1.3–1.4 MB** (the props' meshes: the watch post, well and foundation are the largest, and instance buffers) |
| `index.pck` raw | 10,068,864 B (`main`) | 10,087,072 B | **+18.2 KB** |
| `index.pck` gzipped | 8,216,149 B | 8,234,259 B | **+18.1 KB** |
| Old-site planning at world start | | | **under 1 ms** |
| Prop placement | | | per prop chunk as it's built, a few ms per chunk (most tiles exit early) |
| Browser load to first frame | 17.3 s | 17.2 s | unchanged |

**Reading it:**
- **Cost:** small (a few draw calls and well under 2% more triangles) because the props are sparse.
- **Frame time:** p50 changes are −8% to +17%, both ways and mostly within noise. The dense forest scene (+17%) has few props in view, so that's run-to-run variation.

## 6. Regression tests

`tools/smoke_test.gd`, run headless:

| Run | Result |
|---|---|
| Default (5D.3) | **351 ok, 0 FAIL — "Smoke test passed."** |
| `--envProps=0` | **350 ok, 0 FAIL — passed** |
| `--scatterBatch=1` | **351 ok, 0 FAIL — passed** (205 batches, at most 7 per chunk) |

New checks:
- **Deterministic and clear:** abandoned props and ruins are the same every time, in 12 kinds, 335 within 260 tiles of the start, and none is on a route, building, place, prop, rock, plant, detail, water or islet (0 bad).
- **Shared materials:** props are drawn with the props' shared materials, ruins with the shared stone (56 near the start).
- **Off:** with `--envProps=0` there are no abandoned props or ruins.
- **Places unchanged:** the places-to-discover hash (id, type and cell of all 31) is `120632883` with and without the props.

| Item | Result |
|---|---|
| Existing places to discover unchanged | **Yes.** The same hash both ways, and `poi.gd` is untouched. The place checks pass ("an abandoned camp waits near the start", looting and so on). |
| No duplicate major landmarks | **Yes.** No lighthouses, shipwrecks, caves or camps were added. The ruins are small (at most a 3 m watch-post stump) and kept 22+ tiles from the places. |
| Terrain geometry and collision unchanged | **Yes.** The terrain mesh hash is `1279805263` and the walk/sail hash is `4209641608`, identical to 5D.2. |
| Roads and paths unchanged | **Yes.** The road checks pass, and props keep off routes and their shoulders. |
| Player movement and building placement unchanged | **Yes.** No code touched, and props give way to buildings. |
| No props block routes | **Yes.** They don't block at all, and they're kept away from every route, building and place. |
| Deterministic | **Yes** (checked above) |
| Seasons | Season checks pass. Snow and frost in winter, leaves in autumn (`seasons.jpg`). |
| Save/load | **Yes.** Nothing new is saved, and the save and reload checks pass. |
| Multiplayer | No networking, Worker or Turso code was touched; everything comes from the seed. Not run live: there's no harness. |
| Comparison modes | `?envProps=0` is new; all the earlier ones still work |
| No bridges | **Yes.** None were added. |

## 7. Known limitations

1. **Props don't block.** You can walk through a cart or a wall if you step off the paths. That's why they're kept away from routes; making them solid would change collision.
2. **Simple, flat-coloured wood.** The wooden props use flat colours (like the existing procedural props), not textures, so they read as stylised rather than detailed up close.
3. **Rare kinds are rare.** Wells, fences near the village and wayside shrines need room that the clearance rules seldom leave, so there are only a handful on the island.
4. **Old sites appear where the noise puts them,** sometimes beside a rock field, so a site can look like ruins among boulders rather than a clear hamlet.
5. **Under thick canopy,** forest props are mostly hidden from the game camera.
6. **Software-renderer numbers only.**

## 8. Recommendation: Phase 5D.4, wildlife and ambient world details

1. **Ambient creatures, visual only:**
   - birds circling over the forest and the shore;
   - butterflies over flower meadows in spring and summer;
   - fish jumping in lakes;
   - fireflies at summer dusk.

   They'd be drawn as small instanced particles or MultiMeshes near the camera, with no gameplay, no collision and no saves.
2. **Grazing animals:** deer or rabbits that keep to open land far from the player and flee as they approach. Animation only, with the same rule: no gameplay, deterministic spawn points.
3. **Ambient effects:**
   - smoke from old campfire remains on some evenings;
   - mist in hollows at dawn;
   - falling leaves under oaks in autumn.

   The existing weather particles show the pattern.
4. **Sound (if wanted):** birdsong in forests, gulls on the shore, wind on rocky ground. Cheap and very effective.
5. **Budget:** keep all of it near the camera and capped. Measure on a real GPU first, together with the scatter batching question from the previous phase.

## How to compare

- In the browser: `?envProps=0` for the 5D.2 look. The default is 5D.3.
- Native:

```bash
godot --path last-light/game -- --envProps=0
```

- Screenshots, rendered once with the flag and once without:

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/env_shots.gd -- --envProps=0
```

```bash
xvfb-run godot --path last-light/game --rendering-driver opengl3 --resolution 1280x720 --script res://tools/env_shots.gd
```
