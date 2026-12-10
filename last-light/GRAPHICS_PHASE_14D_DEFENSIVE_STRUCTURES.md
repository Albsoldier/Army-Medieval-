# Phase 14D: defensive structures

**Branch:** `claude/defensive-structures-14d`, from `main` at `bc57813` ("Merge pull request #85 …").

**What was already in `main`** (checked, not assumed):
- **Phase 14B** (PR #83): buildings you walk into, including the archer tower, which was already enterable. It had a guardroom, a ladder (E), a lookout behind a crenellated parapet, roof and upper-wall cutaway, and a brazier.
- **Phase 14C** (PR #85): three levels for every building. Before 14D, walls and gates got a "trim" mesh per level on top of their old models.
- **10D:** guard duty, with posts at towers, gates and the barracks.

14D builds on all three.

**Comparison switch:** `?defences=0` (natively `--defences=0`) brings back walls and gates exactly as before: 14C's trims, the old models, and turning to line up.

Nothing is merged and there's no pull request. The work stops here for review.

---

## 1. What was there, and what changed

| | Before 14D | 14D |
|---|---|---|
| Wooden wall (palisade) | 4 logs and a rail, the same piece turned to run east–west or north–south | **Drawn to its neighbours:** a post at the joint and logs along each joined side, so **corners, T-junctions, crossings and ends** meet properly |
| Stone wall | one KayKit block, turned | **Drawn to its neighbours:** coursed runs, a pier at the joint (taller at corners and junctions), a coping |
| Gate, oil gate | posts and planks that never moved | posts, lintel and **two leaves that swing open** as your people come near and shut behind them. The oil gate has its towers, cauldron and fire. |
| Levels (14C) | a trim mesh on top | the level is **built into the piece** (below) |
| Archer tower | enterable (14B) | **arrow slits** (dressed-stone surrounds) in the guardroom and under the lookout, on its three closed sides |
| Guard posts at a tower | **broken since 14B:** the post was worked out from the tower's middle, now inside its 4 × 4 footprint, so towers got no post | posts **at the tower's door, on open ground** |

**Wall pieces:**
- **One mesh per kind, joined sides (16 possibilities) and level,** shared by every wall that draws the same.
- **Neighbours:** when a neighbour is built or taken down, a wall or gate draws itself again as its new piece.
- **Unchanged:** collision, the tile, who may pass, and the cost.

### 1.1 Levels (14C) built into the pieces

| | Level 1 | Level 2 | Level 3 |
|---|---|---|---|
| Palisade | sharpened logs, a rail | **a fighting step** (a plank walkway behind, on posts) and braces | **iron bands**, iron-shod points |
| Stone wall | coursed stone, coping | **a timber walkway** along the top with rails both sides | **battlements** (merlons on both faces), **arrow slits**, the corner and junction piers crowned |
| Gate | wooden posts, lintel, plank leaves | heavier lintel, iron hinges, a second brace on each leaf | **stone piers, merlons, banners**, iron-strapped and studded leaves |
| Oil gate | stone towers, the cauldron platform | as the gate | as the gate, merlons over the cauldron |

**Unchanged from 14C:** level names, costs, health and effects. The oil gate still scalds for 4/5/6.

### 1.2 Gates

**How they work:**
- **They open when anyone of yours is within 30 px (about 2 m):** you (not when on a boat), a soldier, a settler or one of your horses. The leaves swing out together over about half a second and shut once everyone has gone.
- **They're worked out five times a second** from where everyone is, and cost nothing to keep.
- **Passage is unchanged:** people could always walk through a gate's tile, and wolves and raiders still can't. **No movement, pathfinding or AI code changed.**
- **Wide enough:** the opening between the posts is 0.9 m, a whole tile's passage, and the player passes through it in the test.

**Saves and multiplayer:**
- **Nothing new is saved.** Whether a gate is open follows only from who is near it, so the same scene looks the same to everyone.
- **Nothing is sent over the network:** the game has no live multiplayer world, only cloud saves and shared traces.

### 1.3 Towers and guard positions

**The archer tower** was already enterable in 14B, with a guardroom, a ladder up to the lookout and a parapet the lookout holds you within. It is unchanged except for its new arrow slits, which sit in the walls' outer faces and leave the inside space untouched. The 14B walk-in test still passes, including climbing up and down the ladder.

**Guard posts:**
- **10D guard duty is reused unchanged:** at most two guards to a post, on the inner side, looking out, with patrols round the posts.
- **The one fix:** the post is now worked out from the tower's **door** instead of its middle, so the tower's guards stand outside it again.
- **No new AI or combat system.** The tower still shoots from its lookout as before. Guards on the walls are in section 1.4.

### 1.4 Wall-walk: on top of the walls (added after the first review)

You and your soldiers can now stand guard on top of the walls and walk along them.

**Where you can stand:**
- **Stone walls:** on top, along the coping (2.6 m up) or, from level 2, the timber walkway (2.66 m).
  - The tops are now flush, so you can walk across corners and junctions; the taller corner piers are gone.
  - The level 3 corner crowns stay.
- **Palisades:** on their **fighting step**, a plank walkway on posts 1.45 m up behind the logs, so your head and shoulders show over the points.
  - Every palisade now has one at every level; before, only level 2 and up did. Level 2 adds braces under it.
- **Which side the step is on:** the game works out the inside of what the wall encloses, by checking which side of the wall is shut in, and puts the step there. On an open wall it goes south or east; at a corner, between its arms.
- **What you can't walk on:**
  - **Gates:** the wall-walk stops there, and you climb down and up again.
  - **Off a wall's sides:** you stay on the top or the step.
  - **From a palisade's step onto a stone wall:** you can, and step up 1 m.

**You:**
- **E beside a wall** climbs onto its top ("E: climb onto the wall"). **E on the wall** climbs down beside you, on the side you're facing ("On the wall · E: climb down").
- **Walking:** the usual keys, at the wall's height, in third and first person. The camera works as on the ground.
- **Not while** on horseback, at a helm, or inside a building.

**Soldiers on guard duty:**
- **Wall posts:** walls within 10D's guard area get posts, corners and junctions first, then at least 5 tiles apart along the walls, up to 12. Each looks outward.
- **Who takes them:** after 10D's posts at towers, gates and the barracks are filled (two guards each, as before), the rest of the guards go to the wall posts, one each, the nearest first. Any left over stand in the ring as before.
- **Getting up there:** a guard walks to the open ground beside its post's wall, climbs up, and stands on the top at the wall's height, the climb eased rather than a jump.
- **Patrols** walk along the walls between the wall posts when there are two or more. Where the walls don't join, they climb down and up again by the next post.
- **Coming down:** guards come down when ordered to follow or hold, when they go after a wolf or raider near their post (fighting as before), or when their wall is taken down.
- **What's reused:** 10D's guard duty, the soldiers' movement and fighting, and their route-finding on the ground.
  - The only changes: where a soldier may step (along the walls' tops when on one) and the height it's drawn at.
  - Archers shoot from wherever they stand, with damage and range unchanged.

**Saves:**
- **Nothing new is saved.** Who's on a wall follows from where they stand: a soldier or you saved on a wall's tile is back on it after loading.
- **Old saves** are unaffected.

### 1.5 Taller walls (added after the second review)

| | Before | Now |
|---|---|---|
| Palisade logs | 1.6 m | 2.4 m, two rails |
| Palisade fighting step | 0.73 m | 1.45 m (you still look over the points) |
| Stone wall top | 1.7 m | 2.6 m (walkway 2.66 m), three courses |
| Gate posts | 2.2 m | 3.1 m |
| Gate leaves | 1.85–2.0 m | 2.75 m |

The oil gate's towers, platform, cauldron and fire, the battlements, arrow slits, rails and banners all moved up with them. Collision, placement, costs and health are unchanged.

Going from a palisade's step to a stone wall's top is now a step up of 1.2 m, eased over about half a second.

**Comparison switch:** `?wallWalk=0` (natively `--wallWalk=0`) turns all of this off. `?defences=0` turns it off too.

---

## 2. Tests

All tests were run in this session. Logs are in `perf/defensive_structures/logs/`.

**The whole suite was rerun after the wall-walk and the taller walls (section 1.5) were added.** Every result below is from that run (`logs/all_tests_tall_walls.txt`, logs in `logs/tests_tall_walls/`). The smoke test passed 396/396 in all 11 settings, including `--wallWalk=0`.

| Test | Result |
|---|---|
| **Wall-walk test** (`tools/wallwalk_test.gd`, new) | **12/12** (1/1 with `--wallWalk=0`) |
| **Defence test** (`tools/defences_test.gd`, new) | **10/10** (1/1 with `--defences=0`) |
| Smoke test, 10 settings: default, `--defences=0`, `--upgrades=0`, `--enterable=0`, `--buildSystem=0`, `--rewards=0`, `--unlockables=0`, `--quests=0`, `--objectives=0`, `--progression=0` | **396/396 in all 10** |
| 14C upgrade test | 43/43 (2/2 with `--upgrades=0`) |
| 14B walk-in test | 103/103 (2/2 with `--enterable=0`) |
| 14A building test | 21/21, 21/21 with `--enterable=0`, 7/7 with `--buildSystem=0` |
| Earlier phases: rewards, unlocks, progression, objectives, quests | 29/29, 44/44, 61/61, 38/38, 44/44 |
| Server (`npm test`) | 42/42 (no server change) |
| Browser: the 14C upgrade test, the 14B walk-in test, and 14A's build-mode test with `?defences=0` | all passed |

**What the defence test covers:**
- **Joins:** an L, a T, a crossing, a run, an end and a lone wall. Each is drawn as the piece its neighbours make, for its kind and level. Taking the crossing's middle down redraws its four neighbours as ends.
- **Collision:** every wall tile still blocks.
- **The gate:**
  - it sits in a wall line as an east–west piece and stays shut when you're far;
  - it **opens as you come near** (the leaves swing more than 1.2 rad);
  - you walk through it, **wolves are still stopped**, and it **shuts once you've gone**;
  - a soldier standing by it opens it too.
- **Levels:** a stone wall, gate and oil gate at levels 2 and 3 draw their levels' pieces and leaves, with no 14C trim.
- **The tower:** its guard post is on open ground outside its door, and an archer on guard takes it and walks there.
- **Saves:** a save loads its walls drawn to their joins, and no new data is saved.

**First run on the new walls:** the three older tests that look at walls failed in places, because they checked the old representations:
- **Smoke test:** "walls in a north-south line turn to match", the stone wall as "the KayKit model, its material overridden", and "the walls' shadow cast by one batch" (with different pieces they're in several batches).
- **14A building test:** walls lining up.
- **14C upgrade test:** walls and gates "looking" their level through a trim.

With 14D on, each of these now checks the new representation instead: the run is drawn north–south, the stone wall is on the village material, and every wall's shadow is still cast by a batch, with the one taken down leaving its batch. With `--defences=0` they check exactly as before. The smoke test passed 396/396 with `--defences=0` in the first run, and again with the defaults after the change. The whole suite was then rerun on the final code, and those are the results in the table above (`logs/all_tests.txt`, logs in `logs/tests/`; the first run's are in `logs/tests_first_run/`).

---

## 3. Browser performance

**Setup:**
- Chromium, WebGL 2 through ANGLE on llvmpipe: **a software renderer, not a GPU**.
- **14D** and **`main`** (`bc57813`) were exported. Each was run three times, plus 14D with the benchmark village at **level 3** (`?benchLevel=3`) twice, interleaved (`perf/defensive_structures/browser/web-bench-*.json`).
- **The benchmark village** has 20 palisade sections and 2 gates.

| Scene | 14D, level 1: mean [range] ms | 14D, level 3 | `main` | Draw calls (14D L1 / L3 / main) | Video memory MB (L1 / L3 / main) |
|---|---|---|---|---|---|
| empty_area | 763 [699–806] | 777 [754–800] | 829 [757–893] | 304 / 305 / 307 | 50.6 / 50.6 / 50.6 |
| forest | 1192 [1085–1290] | 1203 [1123–1282] | 1244 [1139–1373] | 343 / 343 / 338 | 50.3 / 50.3 / 50.3 |
| diag_forest_no_sun_shadows | 569 [527–631] | 580 [579–581] | 576 [560–596] | 158 / 158 / 158 | 50.3 / 50.3 / 50.3 |
| diag_forest_no_props | 297 [284–312] | 297 [296–298] | 282 [275–288] | 81 / 81 / 81 | 50.3 / 50.3 / 50.3 |
| village | 763 [725–808] | 770 [750–791] | 752 [691–815] | **559** / 577 / 542 | 58.1 / 60.1 / 58.1 |
| village_10_soldiers | 678 [620–743] | 627 [599–656] | 662 [630–682] | **571** / 592 / 561 | 64.0 / 66.0 / 64.0 |
| village_30_soldiers | 677 [667–684] | 703 [673–734] | 714 [678–752] | **604** / 624 / 594 | 69.7 / 71.7 / 69.7 |
| night_village_30_soldiers | 773 [746–801] | 745 [735–754] | 728 [722–740] | **680** / 702 / 671 | 70.0 / 71.9 / 69.9 |
| area_transitions | 941 [917–972] | 920 [905–935] | 889 [878–908] | 298 / 303 / 309 | 59.6 / 61.6 / 59.6 |

**Reading:**
- **About 10–17 more draw calls in a village at level 1.**
  - Each gate's two leaves are their own meshes, because they move. They cast their own shadows, since a shadow batch can't follow them.
  - Walls drawn as different pieces (runs, corners, ends) fall into several shadow batches rather than one.
- **Level 3 adds about 20 more,** the 14C cost of levels.
- **Video memory is unchanged at level 1.** The wall pieces are small and shared.
- **Frame times overlap `main`'s in every scene.** Some scenes average higher and some lower, within this renderer's run-to-run spread.
- **Gates** are checked five times a second, and only their leaves move.
- **Download:** `index.pck` is 11,532,512 bytes against 11,522,848 on `main` (**+9.7 KB**). There are no new textures or models.

---

## 4. Screenshots

In `perf/defensive_structures/shots/`, 1280×720, software renderer:
- **`compound_L1/L2/L3_after.jpg`:** a compound from above. It has a stone wall north and east with a corner and a T inward, a palisade west and south, a gate in the south wall, an oil gate in the east wall, and the archer tower inside.
- **`corner_L1/L2/L3_after.jpg`:** the stone corner and T close up: the courses, then the walkway, then battlements and arrow slits.
- **`palisade_L1/L2/L3_after.jpg`:** the palisade run: the fighting step, then iron bands.
- **`gate_shut_after.jpg` / `gate_open_after.jpg`:** the gate from inside the compound as you walk up to it.
- **`oil_gate_L3_after.jpg`:** the oil gate at level 3.
- **`tower_outside_after.jpg`, `tower_lookout_after.jpg`, `tower_guards_after.jpg`:** the tower from outside, its lookout, and soldiers on guard duty. Trees around the compound partly hide the first, and the third shows the guards by the wall rather than clearly at the tower's door; the defence test is what checks the post's position.
- **Browser:** `perf/defensive_structures/browser/`, from the three browser tests (1280 px JPGs).
- **Before:** the same pictures with `?defences=0`, named `_before`.
- **Wall-walk:**
  - **`wall_guards_L2_after.jpg`, `wall_guards_L3_after.jpg`:** the compound from above with guards on its walls (4 of 10 took wall posts; the rest stand at the tower and gate posts and in the ring).
  - **`wall_guard_close_after.jpg`:** guards on the stone walkway and on the palisade's fighting step.
  - **`wall_you_palisade_after.jpg`:** you on the west palisade's step.
  - **`wall_you_stone_after.jpg`:** you on the north stone wall.
  - **`wall_you_stone_first_person_after.jpg`:** first person from the stone wall, looking out over it.

---

## 5. Files changed

**New:**
- **`game/tools/defences_test.gd`:** the defence test.
- **`game/tools/defences_shots.gd`:** the screenshots (and `--wallOnly=1` for the wall-walk ones).
- **`game/tools/wallwalk_test.gd`:** the wall-walk test.

**Changed:**
- **`game/scripts/enterable_models.gd`:**
  - `defence(kind, mask, level)`: palisade, stone wall, gate and oil gate pieces by joined sides and level;
  - `gate_leaf(kind, level)`;
  - the tower's arrow slits.
- **`game/scripts/structure.gd`:** walls and gates drawn as their pieces from their joined sides, and redrawn when those change; the level in the piece rather than a trim; the gate's hinged leaves and how open they are; `?defences=0`.
- **`game/scripts/world.gd`:** wall-walk: the walkable walls, where on their tops you can stand and how high, the way along them, and which side a wall encloses.
- **`game/scripts/soldier.gd`:** wall-walk: climbing up to a post on a wall and down, stepping along the walls' tops, and the height drawn at.
- **`game/scripts/main.gd`:**
  - wall-walk: the palisades' step sides, E to climb up and down, the hints, the wall posts and wall patrols in guard duty, and coming down when a wall goes;
  - `_tick_gates` (gates open for your people);
  - a tower's guard post at its door;
  - the switch.
- **`game/tools/smoke_test.gd`, `game/tools/building_test.gd`, `game/tools/upgrades_test.gd`:** with 14D on, they check walls and gates as joined pieces (section 2).

**Not changed:**
- player movement and controls, apart from where you may stand when on a wall (E to climb, as at the tower's ladder);
- combat and damage values (tower, trap and oil as 14C left them);
- AI, apart from where a tower's 10D guard post is worked out and the wall posts and patrols;
- world generation;
- placement, costs, health and the save format;
- server, networking and Turso.

---

## 6. Known limitations

- **No new defensive building types.** There's no separate watchtower or gatehouse: the archer tower at level 2 is the *Watchtower* and at level 3 the *Bastion tower* (14C), and the gate and oil gate are the gates. New types would change the build menu and the economy.
- **Wall-walk limits:**
  - **Gates break the wall-walk:** you and patrols climb down and up again there.
  - **No ladders or stairs are drawn:** you climb with E, and soldiers climb straight up beside the wall.
  - **Clipping at junctions:** at a palisade T-junction or crossing, the step can pass through a log end. On a stone wall at level 2 and 3, walking at its very edge can pass through the rail or a merlon.
  - **Enemies:** wolves and raiders can still reach someone on a wall from beside it, as with walls before. A wall-top gives no extra protection or range.
  - **Who goes up:** only soldiers on guard duty, not settlers, and not soldiers following you (they stay on the ground when you're up).
- **No soldiers on the tower lookout:** guards stand outside the tower's door (10D, now fixed).
- **Gates open for anyone of yours nearby, and never against enemies.** A gate stays shut to wolves and raiders as it always has; that's how passage works, not the leaves. A raider beside a gate while one of your people is also near sees it open, but still can't pass.
- **The gate's leaves cast their own shadows,** one more draw call each, as they move and can't join a shadow batch.
- **Walls meet only walls and gates.** A wall against a building ends with a post, as before.
- **One retaken screenshot is blocked:** in the retake for the taller walls, `palisade_L1_after.jpg` is hidden behind a tree outside the cleared site. `palisade_L2` and `palisade_L3` show the run.
- **Not run:** live multiplayer (there's none), a real GPU or phone, and the native benchmarks. The browser benchmarks in section 3 are from before the wall-walk and the taller walls.
