# Phase 10F: AI optimization and quality assurance

**Branch:** `claude/ai-10f-ai-optimization`
**Base commit:** `0bbf82e` ("Merge pull request #75 from Albsoldier/claude/ai-10d-guard-patrol"), the head of `main` when the phase started. The working tree was clean, and nothing was overwritten or discarded.

**Comparison switch:** `?aiOptimization=0` (or `--aiOptimization=0` natively) restores the AI's updates exactly as before 10F:
- every NPC updated every frame;
- a fleeing settler's failed route search is retried every frame;
- a stuck soldier only falls back to the formation's middle line.

No gameplay data changes with the switch. Health, damage, attack cooldowns, speeds, sight and reach, kinds, equipment, buildings, resources, saves, world generation and controls are the same in both modes.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## 1. Integration status of Phase 10 (inspected, not assumed)

| Subphase | Status on `main` | Evidence |
|---|---|---|
| **10A** Soldier formations and group movement | **Merged** (#72) | `GRAPHICS_PHASE_10A_SOLDIER_FORMATIONS.md`; `Soldier.use_formations`, `FormationTrail`, `_march_to`, `main.marches`; `?formations=0` |
| **10B** Improved enemy AI and targeting | **Merged** (#73) | `GRAPHICS_PHASE_10B_IMPROVED_ENEMY_AI.md`; `Wolf.use_ai`, `main._enemy_target` (ENEMY_THINK 0.3 s, staggered); `?enemyAI=0` |
| **10C** Villager daily routines | **Merged** (#74) | `GRAPHICS_PHASE_10C_VILLAGER_DAILY_ROUTINES.md`; `Settler.use_routines`, `_village_places`, indoors at night; `?villagerRoutines=0` |
| **10D** Guard and patrol systems | **Merged** (#75) | `GRAPHICS_PHASE_10D_GUARD_PATROL_SYSTEMS.md`; `Soldier.use_patrol`, `main._plan_guard_duty`, `soldier._guard_duty`; `?guardPatrol=0` |
| **10E** | **Absent** | No branch, no pull request, no report, no code. **Nothing was built in its place.** |

### Systems the brief asked about

| System | What exists | Where |
|---|---|---|
| Formations and group movement | 10A: places along your walked trail, march groups for orders, cohesion (the march anchor waits for stragglers), spacing, unsticking | `soldier._post`, `_march_to`, `formation_trail.gd`, `main.marches` |
| Enemy AI and targeting | 10B: target choice every ~0.3 s (staggered, kept unless another is clearly closer), pack sharing, surrounding, unsticking | `main._enemy_target`, `wolf.gd` |
| Villager routines | 10C: day plan (work, fields, rest), indoors at night, flight home from danger along a searched route | `settler.gd` |
| Guards and patrols | 10D: posts at defences, one in four patrols, looking about, return to post after a fight | `main._plan_guard_duty`, `soldier._guard_duty` |
| Army commands | Follow, guard (T), hold (click order), work; selection by drag box; formation cycling (Z) | `main._order_to`, `_toggle_army_mode`, `_set_selection` |
| Navigation and pathfinding | Tile walkability (16 px tiles). Soldiers and wolves walk straight with sliding and a side-step. Settlers' flight and routine use breadth-first route searches within 14 tiles. **No navmesh.** | `world.is_walkable`, `soldier._move_toward`, `settler._route_home`, `_route_near` |
| Multiplayer authority | **No real-time multiplayer exists**: no peers, no RPCs, nothing synchronised. | — |

---

## 2. What the AI costs, and where (before 10F)

Measured with the new `tools/ai_bench.gd` (section 6), with `?aiOptimization=0`, which is the code before 10F:

- **AI time is small:** 0.06–1.9 ms a frame (median) in every scene, against roughly 440–570 ms to draw a frame on this machine's software renderer.
- **The army is most of it:** the soldiers' per-frame tick (target scan over the enemies, movement, animation) grows with soldier count. It is 1.7 ms for 60 marching soldiers.
- **One real waste:** in the **mixed** scene (settlers, soldiers and wolves at night), settlers fleeing wolves whose way home was blocked **re-ran their failed route search every frame**. That was **352–548 searches and 16–26 ms of search time per 240 frames**, against 4–6 searches otherwise.
- **NPCs you can't see cost the same as ones you can:** 50 NPCs 900 px away were all updated every frame.
- **Already efficient (left alone):**
  - 10B enemy target choice: every ~0.3 s, staggered.
  - 10D guard planning: every 3 s.
  - 10A place checks: cached, recomputed only when the place moves.
  - 10C settler routine decisions: timed.
  - Settler route searches: refreshed every 1.5 s, not every frame.

---

## 3. Optimizations (all behind `?aiOptimization=0`)

### 3.1 NPCs beyond drawing distance updated one frame in four (`main._far_step`)

**Which NPCs:** soldiers, settlers, wolves and raiders more than **720 px** from you. That is the soldiers' existing `DRAW_DISTANCE`, beyond which they aren't drawn or animated.

**How they update:**
- **Every 4th time** their system ticks, instead of every frame.
- **With all the time that passed:** the skipped frames' time is added up and given to the update. Walking distance, cooldowns, healing, wall damage and wheat growth count the same game time.
- **Staggered:** each NPC counts its own steps, starting at a point in the cycle set by its instance id. A quarter of far NPCs update on each frame, so there's no spike every 4th frame.

**Never thinned:**
- NPCs near you.
- Selected soldiers, so orders respond at once.
- Dead NPCs.
- Anything when the switch is off.

**Effect:** 50 NPCs seen from afar went from 50 to 35 updated a frame. The settlers were far; the soldiers walk with you. AI time fell from 1.29 to 1.09 ms median.

### 3.2 A failed flight search is not repeated every frame (`settler.gd`)

**The problem:** when a fleeing settler's route search found no way home, the old code searched again **every frame**, because "no route" looked the same as "no route yet".

**The fix:**
- A failed search now waits for the normal 1.5 s refresh, like a found route does.
- Meanwhile the settler runs straight for home, which is what it did when the search came back empty.

**Effect:** in the mixed scene, route searches fell from **352–548 to 4–6** per 240 frames, and search time from **16–26 ms to 0.16–0.26 ms**.

### 3.3 Stuck soldiers take a side lane (`soldier._side_lane`)

**Found by QA:** a soldier ordered to march (10A's march group) past a one-tile corner jittered against it **forever**:
- 10A's unsticking sent it to the march line, which ran into the same corner.
- The march anchor waited for it.

This was a **pre-existing stall**. It was visible in `--aiOptimization=0`, where a soldier sent 300 px never arrived in 12 s.

**The fix:** after 1.2 s without headway (10A's existing stuck timer), the soldier steps to a point 16 or 32 px to one side that:
- is walkable;
- has walkable ground halfway to it;
- has open ground a tile beyond it, towards its goal.

Then it carries on. If no lane is open, it falls back to 10A's middle line as before.

**Cost:** a few tile checks, only when stuck. **Effect:** the same order now arrives in **7.0 s** with you nearby.

### 3.4 Instrumentation (always on, negligible)

- `main.ai_usec`: the last frame's AI time per system (enemies, army, village), from four clock reads a frame.
- `main.ai_ticked`: NPCs updated this frame.
- `Settler.nav_searches` and `nav_usec`: route searches and their time.
- `Soldier.place_checks` and `unsticks`: place recomputations and side lanes taken.

### Not changed, on purpose

- **Soldiers' target scan.** It runs over the enemies every frame, but there are few enemies, and changing it would change who they fight.
- **Animation.** Far soldiers already skip it.
- **Formation logic.**
- **10B's decision timing.**
- **Rendering.**

---

## 4. Coordination audit (priorities between systems)

| Situation | Which wins | Where |
|---|---|---|
| Enemy within sight (near the guard or hold point) | **Combat**: the soldier's goal becomes the target. Formation, patrol and post movement are skipped that frame. | `soldier.tick`: `if target != null` … else `_march_to` / `_guard_duty` |
| Player's order (hold, follow, guard, work) | **Sets the soldier's mode.** Only one mode at a time; the order replaces the old one. | `main._order_to`, `_toggle_army_mode` |
| After a fight | **The soldier resumes what it was doing.** Mode, guard point, post and patrol aren't changed by combat; `_post` gives the same place again. | `soldier._post`, 10D `guard_post` and `patrol_route` |
| Guard far from its post | **Chases only near its guard point** (`sight × 1.3`), then returns to its post. | `soldier.tick`, 10D |
| Settler in danger | **Flight home beats the day routine.** The routine resumes after. | `settler.tick` |
| Night | **Settlers go indoors** (10C). Soldiers keep their orders. | `settler.tick` |

- **No duplicate controllers.** Each NPC type has one tick, called once a frame from one place:
  - wolves and raiders from `_tick_wolves`;
  - soldiers from `_tick_army`;
  - settlers from `_tick_village`.
- **10F's thinning only skips or merges those calls.** It never adds a second controller.
- **No new mechanics.**

---

## 5. Multiplayer

- **The game has no real-time multiplayer:** no peers, no RPCs, nothing synchronised.
- **The authority for all AI is the one running game.** Every NPC is updated by exactly one call per tick, or one per four ticks when far.
- **No processing is duplicated.**
- **No protocol, backend, database or network code changed.**
- **No multiplayer test was possible.**
- **If multiplayer is added later:** the thinning should key on distance to the *nearest* player and run only on the authoritative peer.

---

## 6. Benchmarks

### How

**Tool:** `tools/ai_bench.gd`, run natively under Xvfb with the Compatibility renderer (`opengl3`).

**Per scene:**
- 60 warm-up frames;
- **240 measured frames with rendering off** (`RenderingServer.render_loop_enabled = false`), so the AI's CPU time isn't buried in drawing;
- then 40 frames drawn.

**Measured:**
- **AI ms:** the three AI systems' time per frame (`main.ai_usec`).
- **CPU frame ms:** the wall time of a whole frame with rendering off, which is all of the game's CPU work.
- **Navigation:** route searches and their time.
- **NPCs updated:** per frame.
- **Memory:** static memory and object count.
- **Software frame ms:** the drawn frames. **This machine's renderer is llvmpipe, a software renderer, not a GPU.** These numbers are not hardware measurements, and no GPU measurement was possible here.

**Runs:** three runs in each mode, interleaved (on, off, on, off, on, off). The tables give the **median of the three runs' medians**.
- Runs 1–2 were made with the 10F build before the side-lane fix and the per-NPC cycle counter.
- Run 3 was made with the final code.
- Raw data: `perf/ai_optimization/ai_bench_*.txt` and `ai_bench_summary.json`.

### AI and CPU time per frame

| Scene | NPCs | Updated/frame 10F | Updated/frame off | AI ms 10F (median, p95) | AI ms off (median, p95) | CPU frame ms 10F | CPU frame ms off |
|---|---|---|---|---|---|---|---|
| empty_settlement | 0 | 0 | 0 | 0.06, 0.09 | 0.07, 0.09 | 2.51 | 2.53 |
| npc_10 (4 settlers, 6 soldiers) | 10 | 10 | 10 | 0.47, 0.69 | 0.44, 0.66 | 2.35 | 2.13 |
| npc_30 (12, 18) | 30 | 30 | 30 | 0.90, 1.49 | 0.93, 1.39 | 3.13 | 3.15 |
| npc_50 (20, 30) | 50 | 50 | 50 | 1.34, 1.90 | 1.30, 2.17 | 4.17 | 4.21 |
| combat (20 soldiers, 15 wolves, night) | 20–35 | 29 | 29 | 1.14, 1.82 | 1.08, 1.39 | 3.89 | 3.84 |
| army_moving (60 followers marching) | 60 | 60 | 60 | 1.85, 2.57 | 1.70, 2.34 | 5.27 | 4.94 |
| villager_routines (24 settlers) | 24 | 24 | 24 | 0.48, 0.62 | 0.47, 0.70 | 2.24 | 2.23 |
| guards_patrolling (30 guards) | 30 | 30 | 30 | 1.13, 1.69 | 1.05, 1.65 | 3.57 | 3.39 |
| **mixed** (16 settlers, 14 followers, 20 guards, 10 wolves, night) | 50–60 | 55 | 56 | **1.72, 2.74** | **1.93, 2.89** | **5.16** | **5.52** |
| **npc_50_seen_from_afar** (you 900 px away) | 50 | **35** | **50** | **1.09, 1.55** | **1.29, 2.14** | **3.84** | **4.16** |

**What the table shows:**
- **Where 10F applies, it helps:**
  - **mixed:** the failed searches are gone.
  - **seen from afar:** far NPCs are thinned.
- **Elsewhere it's equal within run-to-run noise.** In every other scene all NPCs are near you, so 10F does nothing there by design.
  - The spread between runs of the same mode is about ±0.2 ms on AI time and ±0.5 ms on CPU frame time.
  - The 10F column is a little higher in army_moving and guards_patrolling, but the same mode's runs overlap: army_moving 1.73–1.89 against 1.67–1.71; guards 1.13 in all three 10F runs against 1.04–1.13 off.
- **10F adds nothing measurable to near NPCs.** Its per-NPC cost is one distance check.

### Navigation

| Scene | Route searches per 240 frames, 10F (3 runs) | Off (3 runs) | Search ms, 10F | Search ms, off |
|---|---|---|---|---|
| **mixed** | **4, 6, 6** | **352, 406, 548** | **0.16, 0.26, 0.24** | **19.6, 15.8, 26.4** |
| npc_50_seen_from_afar | 4, 5, 4 | 6, 7, 9 | 1.18, 1.34, 1.15 | 1.85, 1.86, 2.10 |
| villager_routines | 7, 6, 7 | 7, 7, 6 | 5.5, 5.8, 5.6 | 6.9, 5.4, 5.3 |
| npc_10 / npc_30 / npc_50 | 2–7 | 3–7 | 1.1–4.3 | 1.4–2.8 |
| others | 0 | 0 | 0 | 0 |

- **Spikes:** spread over every frame, the old mixed scene's searches added **~0.07–0.11 ms a frame on average**, almost all of it gone with 10F.
- **Worst frames** (AI ms max over 240 frames) are 2–5 ms in both modes. They come from frames where several soldiers change place at once, and 10F doesn't change them.

### Memory

| | 10F | Off |
|---|---|---|
| Static memory | 102.3–117.7 MB (by scene) | the same, ±0.4 MB |
| Objects | identical counts per scene | |

The per-NPC store is two metadata values on far NPCs only.

### Drawn frames (software renderer llvmpipe, **not a GPU**)

| Scene | 10F median ms (3 runs) | Off |
|---|---|---|
| empty_settlement | 472 | 488 |
| npc_50 | 545 | 567 |
| army_moving | 518 | 475 |
| mixed | 514 | 531 |
| npc_50_seen_from_afar | 442 | 497 |

- On this machine a drawn frame is **~100–250× the AI's time**. The AI is not what limits the frame rate here.
- These rows move ±50 ms between runs of the same mode, so they don't show a difference between modes.

---

## 7. Behaviour checks: does thinning change what NPCs do?

**Tool:** `tools/ai_qa.gd`. It runs the game (rendering off) and compares the two modes. Results are in `perf/ai_optimization/qa_*.txt`.

| Check | 10F | `--aiOptimization=0` |
|---|---|---|
| **far_village_day**: 12 settlers, a whole game day, you 900 px away (time ×8) | **24** harvests; **100 %** indoors at night | **24** harvests; **100 %** indoors at night |
| **far_battle**: 10 legionaries against 8 grey and timber wolves, 900 px away (time ×2), two runs | all 8 killed, **10/10** soldiers left, in **4.2 s / 4.1 s**; 8 / 6 wolf blows; 20.4 / 8.2 hp lost | all 8 killed, **10/10** left, in **4.0 s / 4.4 s**; 7 / 7 blows; 22.2 / 19.3 hp lost |
| **far_walk**: a soldier sent 300 px past two corners, 900 px away | arrives in **4.0 s** (4 side lanes) | **never arrives** in 12 s (stuck at the first corner) |
| **near_walk**: the same with you 90 px away (updated every frame) | arrives in **7.0 s** (4 side lanes) | **never arrives** in 12 s |

- **The village and the fight come out the same.** Fight time and blows vary by run in both modes.
- **The walk differs by design.** The stall happens in the old code whether you're near or far; 10F's side lane fixes it.
- **Before the fix,** with only 3.1 and 3.2, the *far* soldier sometimes escaped the corner: its four-frame step made a bigger side-step. That was a difference between far and near movement. The side lane removed the stall for both, so near and far now behave alike.

**Two bugs in the test tool were found and fixed during QA, and are noted for honesty:**
- An early far_battle placed the wolves before moving you away, and the move clears enemies, so the "fight" had no wolves. Those lines were removed from the evidence.
- A tougher version (dire wolves) ended with the wolves winning in **both** modes: 6 soldiers lost, 0 wolves killed. That is the game's balance; nothing in 10F caused it.

---

## 8. Regression testing

| Test | Result |
|---|---|
| **Smoke test, default** (`tools/smoke_test.gd`) | **385 of 385 ok**, including the new 10F check: a far NPC is updated 2 times in 8, with all 0.80 s of time accounted for. |
| **Smoke test, `--aiOptimization=0`** | **385 of 385 ok**, including the check that every NPC is updated every frame with no 10F extras. |
| Combat and targeting | Smoke checks (soldiers fight and kill wolves; wolves pick targets, 10B) pass in both modes. far_battle QA matches between modes. |
| Commands | The smoke check "selected soldiers march where you send them (5 of 5)", T/guard, Z/formation and follow mode pass. |
| Formations | The 10A smoke checks (own place for everyone in every shape, turning on the spot doesn't swing the army) pass. |
| Guards return to posts | The 10D smoke check (posts beside defences, one on patrol) passes in both modes. Combat doesn't change mode or post (section 4). |
| Villager routines | The 10C smoke checks pass. In QA, the village day gives the same harvests and 100 % indoors at night in both modes. |
| Blocked paths | Settler flight with no route: searched every 1.5 s instead of every frame. Soldier stuck at a corner: side lane, arrives (QA walk). |
| **Save/load** | The smoke test's save and reload checks pass in both modes (the save is valid, the reload resumes, buildings, stumps and campfire remain, the player model and gear survive). 10F adds nothing to the save: the far-step store is runtime metadata only. |
| Multiplayer authority | Not applicable (none exists). |
| **Browser / WebGL2** | Section 9. |

**Not run in 10F** (each takes 6–25 minutes; their systems are covered above by smoke checks and QA):
- the per-phase screenshot tools (`formation_shots`, `enemy_shots`, `village_shots`, `guard_shots`).

---

## 9. Browser / WebGL2

**Setup:** Chromium, WebGL 2 over ANGLE on llvmpipe, **a software renderer, not a GPU**.
- The exported web build ran `?bench=1&perf=1`.
- Two runs in each mode, in the order 10F, off, off, 10F.
- Raw data: `perf/ai_optimization/web-bench-aiOptimization-*.json`.

| Scene | 10F: frame ms avg (two runs) | `?aiOptimization=0` (two runs) | Video memory (both modes) |
|---|---|---|---|
| empty_area | 733, 672 | 700, 686 | 50.1 MB |
| forest | 1000, 947 | 1045, 1034 | 49.8 MB |
| village | 725, 630 | 784, 766 | 58.4 MB |
| village_10_soldiers | 717, 633 | 687, 634 | 64.6 MB |
| village_30_soldiers | 741, 733 | 778, 752 | 70.3 MB |
| night_village_30_soldiers | 802, 797 | 847, 811 | 70.5 MB |
| area_transitions | 854, 794 | 877, 771 | 59.8–60.0 MB |

- **No scene is slower with 10F.** The 10F column is a little lower in most rows, but the runs overlap: village_10_soldiers was 687 and 634 ms off against 717 and 633 ms on.
  - The browser benchmark's soldiers follow you, so they're near and never thinned.
  - Its frames are dominated by software rendering (~630–1050 ms).
  - So this run shows that **nothing got slower**, not an AI gain. The AI's own gains were measured natively (section 6).
- **Video memory is identical.**
- **Load time:** 17.0 and 16.2 s with 10F, against 18.1 and 17.1 s off.
- **Download:** `index.pck` gzipped is 9,259,553 B, about +2.6 KB against 10D's build (scripts only).

**Browser smoke** (`perf/run_combat_test.cjs`, both modes):
- the game starts, bakes its 18 combat clips (210 / 205 ms) and plays (`browser-aiOptimization*-*.jpg`);
- the only console error in both modes is the 404 for CI's `wasm-gz.js` loader, which the local test server doesn't serve (as in 9B–10D).

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/main.gd` | `ai_optimization`, `AI_FAR` (720), `AI_FAR_EVERY` (4), `_far_step` (per-NPC time store and staggered counter); thinning in `_tick_wolves`, `_tick_army`, `_tick_village`; AI timing per system (`ai_usec`), `ai_ticked`; `?aiOptimization` / `--aiOptimization` parsing |
| `game/scripts/settler.gd` | Route-search counters (`nav_searches`, `nav_usec`); a failed flight search waits for the refresh (`cheap_updates`, `_route_failed`) |
| `game/scripts/soldier.gd` | `place_checks` counter; stuck recovery by side lane (`stuck_recovery`, `_side_lane`, `unsticks`) |
| `game/tools/ai_bench.gd` | **New:** the AI benchmark (10 scenes) |
| `game/tools/ai_qa.gd` | **New:** behaviour comparison between modes (far village day, far battle, far and near walk) |
| `game/tools/smoke_test.gd` | One 10F check per mode |
| `perf/ai_optimization/` | **New:** benchmark logs and summary, QA results, smoke results, browser results |
| `GRAPHICS_PHASE_10F_AI_OPTIMIZATION_QA.md` | This report |

**Untouched:**
- saves and their format;
- world generation;
- networking (none);
- controls;
- the HUD;
- rendering;
- every gameplay value.

---

## Limitations and remaining bottlenecks

**Limitations of the far-NPC thinning:**
- **Combat timing.** A far NPC strikes at the first update after its cooldown ends, so in a fight you can't see, a blow can land **up to ~50 ms late** (3 frames). The far_battle times (4.0–4.4 s in both modes) show no measurable effect.
- **Movement steps.** A far NPC moves in four-frame steps (about 6 px for a legionary, 10 px for cavalry) instead of 1.5–2.5 px steps. Walls are still checked on every step, and one tile is 16 px, so no wall is skipped.
- **The radius is distance to you.** Wolves despawn by day beyond 450 px (unchanged); at night they hunt from farther, and those beyond 720 px are thinned until they come near.

**Limitations of stuck recovery:**
- **The side lane only helps soldiers in 10A movement** (march, follow, guard). Combat chasing uses the old straight walk. Wolves have 10B's own unsticking.
- **A soldier walled in on all sides** still can't get out. There is no pathfinding for soldiers (unchanged).

**Remaining bottlenecks:**
- **On this machine:** rendering in software, ~450–570 ms a frame against ≤2 ms of AI.
- **Within the AI:** the soldiers' per-frame tick (target scan over all enemies, movement, centurion inspiration scan), ~0.03 ms per soldier. 60 marching soldiers cost ~1.7–1.9 ms.
  - The next step would be a spatial grid for the soldier–enemy and centurion scans.
  - That wasn't needed at today's numbers, and it would risk changing who fights whom.

**Not done:**
- **No GPU measurement:** only the llvmpipe software renderer is available here.
- **No multiplayer test:** the game has none.

---

## No unsupported mechanics

- **No new gameplay systems, unit types, abilities, buildings, resources or items.**
- **No animals, birds or wildlife.**
- **Nothing from 10E** (absent), **postponed Phase 7** or **postponed Phase 9** work.
- **No duplicate systems:** 10F only changes how often the existing ticks run, stops a repeated failed search, and gives 10A's existing stuck timer a better way out.
- **All of it is reversible with `?aiOptimization=0`.**
