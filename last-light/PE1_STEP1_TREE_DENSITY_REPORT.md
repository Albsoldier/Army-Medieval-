# PE1 step 1: Tree density

Branch `claude/player-experience-pe1`, from `main` at `938eb2a` (MP1–MP9 merged). Pushed; no pull request, not merged or deployed.

**Result:** about half the trees, chosen deterministically, by each tile's own hash. Same seed, same trees, for everyone. Bushes, rocks, iron and gold are exactly where they were, and biomes, terrain and roads are untouched. The room server's copy of the island was regenerated so multiplayer agrees. All regression tests pass.

## 1. How trees were placed (inspected before changing anything)

- **One placer:** `world.gd` `_chunk_props()`, run once per 32×32 chunk and cached. It's the only place trees are made.
  - **Not trees:** `ground_veg.gd` is grass and plants, `env_props.gd` is carts and timber, `roadside.gd` is branches, logs and stones.
  - **Distant trees:** the far tree models and 2×2 prop batches are lower-detail versions of these same props.
- **Tree types:** one prop kind, `"tree"`. Its look (pine, birch and others) is chosen per tile at draw time, so it isn't decided here.
- **How density is set:** by fixed thresholds on one hash per tile (`_hash01(x, z, 7)`), by ground type:

| Ground | Roll below | Gives |
|---|---|---|
| Forest | 0.30 | tree |
| Forest | 0.30–0.33 | bush |
| Grass | 0.03 | tree |
| Grass | 0.03–0.055 / –0.065 / –0.067 | bush / rock / iron |
| Rock, sand | — | no trees |

  - **Never a tree:** on islets, near the spawn, on places to discover, on roads, or within 2 tiles of a road.
- **Other copies of the trees:**
  - **The room server:** `server/src/world_table.js` holds the island's starting props, exported from this code by `tools/export_world_table.gd`, and decides every shared strike (MP4).
  - **Saves:** they store only changes (felled, stump, cleared), per tile.

**Why I didn't just lower the tree threshold:** changing the 0.30 or 0.03 would have shifted the bush, rock and ore bands that come after it. That would have moved non-tree props across the whole island. Instead, a tile that the existing roll makes a tree keeps it only if a **second, separate hash of that tile** (salt 211, used nowhere else) is below 0.5. Everything else rolls exactly as before.

## 2. The change

`game/scripts/world.gd`: two constants (`TREE_KEEP = 0.5`, `TREE_THIN_SALT = 211`), and one line after the road check:

```gdscript
if kind == "tree" and _hash01(cell.x, cell.y, TREE_THIN_SALT) >= TREE_KEEP:
    continue   # (PE1: about half the trees, chosen by the tile itself: the same every time, for everyone)
```

`server/src/world_table.js`: regenerated with `tools/export_world_table.gd`, the game's own generation. Island props went from 58,223 to 35,583; trees from 45,437 to 22,797; everything else is unchanged.

**New tools (not in the game):**
- `game/tools/tree_density.gd`: counts props for several seeds by kind and by ground, how open the forests are, and hashes of all props and of the non-tree props.
- `game/tools/tree_shots.gd`: screenshots from the same places before and after. The places are found from the ground alone, never from trees.

## 3. Tree counts (`perf/pe1/before.json`, `after.json`)

Seed 20261119 is the island the game uses (`WORLD_SEED`). The other seeds use the same generation code, to show it holds generally.

| Seed | Trees before | Trees after | Kept | On forest ground | On grassland |
|---|---|---|---|---|---|
| **20261119** | 45,437 | 22,797 | 50.2% | 40,363 → 20,235 | 5,074 → 2,562 |
| 1 | 44,807 | 22,431 | 50.1% | 39,814 → 19,917 | 4,993 → 2,514 |
| 42 | 45,857 | 22,938 | 50.0% | 40,621 → 20,311 | 5,236 → 2,627 |
| 777 | 44,906 | 22,320 | 49.7% | 39,888 → 19,784 | 5,018 → 2,536 |
| 123456 | 43,873 | 21,896 | 49.9% | 38,841 → 19,379 | 5,032 → 2,517 |

**Overall reduction: 49.8–50.3% per seed.** Rock and sand ground had no trees before or after.

| Openness (forest ground) | Before | After |
|---|---|---|
| Trees per 100 forest tiles | 29.2–29.4 | 14.5–14.7 |
| Trees per 100 grassland tiles | 2.7–2.8 | 1.36–1.42 |
| Forest tiles with no tree within 2 tiles (clearings) | 3.4–4.0% | 16.5–17.7% |
| Mean distance from a forest tile to the nearest tree | 0.86–0.88 tiles | 1.33–1.36 tiles |
| Sparsest 64×64 forest block (trees per forest tile), worst seed | 0.233 | 0.112 |
| 10th-percentile forest block | 0.265–0.272 | 0.130–0.135 |

The thinning is even. The sparsest forest area of any seed went from about 23 to about 11 trees per 100 tiles, half like everywhere else, so **no biome becomes empty**.

**Checks:**
- **Non-tree props unchanged, for every seed:** the hash of every bush, rock, iron and gold rock (kind and position) is identical before and after. For the island: 8,881 bushes, 3,214 rocks, 629 iron, 62 gold, as before.
- **Only removals:** every remaining tree stood on that tile before. No tree moved or appeared (checked as a subset, every seed).
- **Deterministic:** two runs after the change print identical counts and hashes for every seed. A tile's keep-or-remove comes only from its coordinates and the seed, never from load order, chunk order or time. So chunk boundaries and chunks loaded in any order give the same trees.

## 4. Screenshots (`perf/pe1/shots/`, before on the left, after on the right)

Same spot, camera, season (summer), weather (clear) and time (midday) both times, from `tools/tree_shots.gd`. Software-rendered (Mesa, no GPU).

| View | File | What changed |
|---|---|---|
| In the forest, normal zoom | `forest_close.jpg` | Before: the camera is buried in canopy. After: ground, trunks and open space between trees. |
| Forest from high | `forest_high.jpg` | Gaps and clearings in what was a solid canopy |
| Forest edge / from high | `forest_edge.jpg`, `forest_edge_high.jpg` | Edges keep their shape, less crowded |
| Grassland | `grassland.jpg` | Fewer scattered trees |
| Spawn, from high | `spawn_high.jpg` | Overview |

## 5. Performance (same spots; native, software-rendered OpenGL on 4 CPU cores)

| View | Trees within 40 m | Draw calls | Primitives | Frame (process) ms | Video memory MB |
|---|---|---|---|---|---|
| forest_close | 15 → 7 | 244 → 272 | 1,630,535 → 1,114,309 (−32%) | 649 → 492 (−24%) | 42.9 → 42.4 |
| forest_high | 15 → 7 | 305 → 326 | 1,441,274 → 1,018,158 (−29%) | 582 → 416 (−29%) | 42.9 → 42.4 |
| forest_edge | 9 → 7 | 275 → 282 | 1,234,311 → 918,418 (−26%) | 528 → 377 (−29%) | 42.1 → 41.6 |
| forest_edge_high | 9 → 7 | 313 → 319 | 1,536,710 → 1,078,222 (−30%) | 647 → 439 (−32%) | 42.1 → 41.6 |
| grassland | 2 → 0 | 309 → 314 | 1,599,451 → 1,125,031 (−30%) | 562 → 410 (−27%) | 42.2 → 41.6 |
| spawn_high | 0 → 0 | 322 → 334 | 1,223,802 → 951,658 (−22%) | 506 → 382 (−25%) | 43.0 → 42.5 |

- **Fewer triangles, less time:** 22–32% fewer primitives drawn and 24–32% less frame time, across all views.
- **Draw calls up slightly:** +5 to +28 (+2–11%). The likely cause is ground detail (grass and plants), which keeps off tree tiles and so now appears on more tiles. That's not measured per category here.
- **Video memory:** about 0.5 MB less.
- **Generation:** prop generation per chunk is one more hash per tree tile. The density tool (all chunks of five seeds) took the same 36 s before and after.
- **Absolute numbers:** they're this software renderer's, not a GPU's. The before/after difference is what matters.
- **Not measured:** the browser load time (the web benchmark wasn't run for this step).

## 6. Multiplayer, harvesting and saves

- **Multiplayer:** the room server's table now matches the game's island exactly (22,797 trees). It's regenerated from the same code, not edited by hand. Every shared-gathering scenario passes against it, including strikes, felling, regrowth and 2/4/8 players.
- **Harvesting and collision:** unchanged code; trees are still solid and choppable. The props, shared-world, objectives and quests tests, which chop trees, pass.
- **Saves:** no format change. Old saves load; their felled and partly-chopped trees are kept per tile as before.
  - A save's stump on a tile that no longer gets a tree stays a stump until it regrows, and then the tile is empty instead of growing a tree.
  - The same holds for MP8 persistent worlds' saved changes.
- **Prop caching and chunk loading:** unchanged. The cache (`_base_props`) is filled by the same function, and the change happens inside it.

## 7. Tests (all on this branch)

| Test | Result |
|---|---|
| Server unit tests | 85/85 |
| MP1–MP7 room scenarios (use the regenerated table) | 197/197 |
| MP8 world scenarios | 28/28 |
| Smoke test, single player / multiplayer with no server | 396/396 / 396/396 |
| Godot multiplayer: world 8/8 · gathering 15/15 · shared world 13/13 · settlement 15/15 · trade 13/13 · combat 14/14 · sync 24/24 · lobby 14/14 · network 10/10 | all pass |
| Godot single player: building 21/21 · interiors 103/103 · upgrades 43/43 · defences 10/10 · wall-walk 12/12 · production 5/5 · dialogue 13/13 · objectives 38/38 · progression 61/61 · quests 44/44 · unlocks 44/44 · rewards 29/29 · story 11/11 | all pass |

**One failed run, explained:** the first run started two local servers at the same moment. One failed to start (an internal port clash), so every test using it failed. Rerun with one server started on its own, all of them passed (above). Both logs are in `perf/pe1/logs/`.

## 8. Remaining concerns

- **Live game and server must match:** this changes both the game and the server's table, and CI deploys both together.
  - **Briefly during a deploy:** a game page loaded before the deploy shows the old trees while the server uses the new table. Its strikes on removed trees are refused ("nothing there") until the page is reloaded.
  - **Rooms already open at deploy time:** they keep the old code until they empty.
- **Wood is harder to come by:** half the trees means half the standing wood. Felled trees regrow as before, and nothing else about wood (yields, costs) changed. Whether early wood now feels too scarce is a playtest question.
- **Removed-tree stumps in existing saves** stay until regrowth, then disappear (section 6). Minor.
- **Not tested here:** a GPU, the browser load time, and phones.

**Logs:** `perf/pe1/logs/`.
