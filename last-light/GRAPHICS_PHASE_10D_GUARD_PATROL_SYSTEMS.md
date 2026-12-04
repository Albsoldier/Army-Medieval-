# Phase 10D: guard and patrol systems

**Branch:** `claude/ai-10d-guard-patrol`
**Base commit:** `2153fd6` ("Merge pull request #74 from Albsoldier/claude/ai-10c-villager-routines"), the head of `main` when the phase started.
- **Earlier AI phases:** 10A (#72), 10B (#73) and 10C (#74) are all merged.
- **Built on 10A:** guard duty uses 10A's movement into place (arriving, standing, unsticking, spacing). The rings it falls back to are 10A's.
- **Untouched:** 10B (enemy AI) and 10C (villagers).
- **Not touched:** Phase 7 and the rest of Phase 9.
- **No animals:** no animals, birds or wildlife were added.

**Comparison switch:** `?guardPatrol=0` (or `--guardPatrol=0` natively) brings back guard duty exactly as before: rings round the guard point, no posts, no patrols, no looking about. Nothing else changes with it.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## What was already there (inspected, not assumed)

| | What the game had |
|---|---|
| **Guard-capable NPCs** | **Your soldiers.** **T** puts the army on guard where you stand (`mode = "guard"`, `guard_point`). They stood in rings round that point, 6 in the first ring, 12 in the next and so on (10A: facing outward). Guards chase enemies only near their guard point (`sight × 1.3`), strike as usual, and go back. |
| **Other "guards"** | Raider camp guards are **enemies** (10B), so they aren't touched. |
| **Military structures** | Archer towers (they shoot on their own: no NPC), gates, oil gates, spike traps, walls and the barracks. None of them held a soldier. |
| **Navigation** | Per-tile walkability, straight walking with sliding and a step to the side (`_move_toward`), and 10A's arriving, standing, unsticking and spacing. There's no navmesh and no pathfinding for soldiers. |
| **Saves** | Each soldier is saved as one row: position, health, mode, guard point and its details. |
| **Multiplayer** | **None.** No peers, RPCs or synchronisation. |

---

## How guard posts and patrol routes work

### Posts (`main._plan_guard_duty`, `main._guard_post_at`)

Every 3 s, and at once whenever the army's groups change, each group of soldiers on guard is given its duty:

1. **Posts at your defences.** Each **archer tower, gate, oil gate and barracks within 220 px of the guard point** gives a post beside it:
   - on its **inner side** (toward the guard point), or to either side, or its outer side, whichever is open ground;
   - **facing out**, away from the guard point.
   - Two defences side by side (a pair of gates) share one post.
   - **No buildings are made or changed.**
2. **Two guards to a post at most:** the second stands 12 px to the first's side.
3. **Keeping posts:** a guard **keeps its post while that post is still there**, so guards don't trade places every few seconds. Free posts go to the **nearest** free guard.
4. **Everyone else:** guards beyond the posts, and every guard when no defences are near, stand **in the ring, as before**.

### Patrols (`main._plan_guard_duty`, `soldier._guard_duty`)

- **Who patrols:** in a group of three or more, **one in four** (never an archer) walks a patrol. They're chosen by name, so the same soldiers patrol after a reload.
- **The route:** the posts in order round the guard point (a loop). With fewer than two posts, it's six points round the ring.
- **Spread out:** patrollers start at different points along the route.
- **At each waypoint:** the patroller arrives (10A's arrival: it slows and stands), **looks out for 4–8 s**, then walks on to the next.
- **Unreachable waypoints:** if it can't reach a waypoint within **12 s** (blocked, walled off), it **goes on to the next one**. It never keeps pushing at the same point.

### Watching (`soldier._guard_duty`)

- **Looking about:** a guard standing at its post or waypoint looks about. Every 2.5–5.5 s it turns to a new direction, up to 65° either side of the way its post faces, turning smoothly.
- **Walking:** a guard on the move looks where it's going.
- **Model and animation:** no new animation. It's the existing Idle and the model's facing.

### Threats

**Detection and combat are the soldier's usual ones, unchanged:**
- **Targeting:** the nearest enemy in sight.
- **Chase limit:** guards chase only near their guard point.
- **Combat numbers:** reach, cooldown, damage and the moment of the blow.

10A already left the post to fight; now **`_post` brings a guard back to its post or patrol waypoint** afterwards. No vision, hearing, stealth or range was added or changed.

### Deterministic and saved

**Nothing new is saved:**
- **Posts** come from the guard point and the buildings, both saved, with nearest-guard assignment from the saved positions.
- **Patrollers** come from names.

So a reload gives the same posts and patrols. The save row format is unchanged.

---

## Which existing AI and navigation systems were reused

| Reused | How |
|---|---|
| Guard mode (T), guard point, slots | Unchanged; 10D adds posts and patrols to the guard group |
| 10A's movement into place (`_march_to`: slowing, standing, catching up, unsticking via the middle line) | Guards walk to their posts and waypoints with it |
| 10A's `_walkable_post` (a place on a tree moves toward open ground) | Posts and waypoints |
| 10A's spacing (`_space_soldiers`) | Keeps guards from standing on one another |
| 10A's rings | Guards beyond the posts, and with no defences near |
| The soldier's targeting, chase limit and strike | Unchanged |
| The game's walkability (`world.is_walkable`) | Choosing open ground beside a defence |
| The buildings dictionary (`main.buildings`) | Finding the defences |

**Nothing duplicated:** no pathfinding, no new movement code, no new detection.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/soldier.gd` | The `use_patrol` switch. New state: `guard_post`, `guard_face`, `patrol_route`, `patrol_i`, and the watch and patrol timers. In `_post`'s guard branch: the post or the patrol's waypoint, and the way to look. New: `_guard_duty` (looking about, the patrol's next waypoint, giving up an unreachable one) and `PATROL_GIVE_UP`. **The old ring is unchanged** and runs when the switch is off or there is no post. |
| `game/scripts/main.gd` | The `?guardPatrol=0` switch. `_tick_army` re-plans every 3 s (and at once after `_reassign_slots`). New: `_plan_guard_duty`, `_guard_post_at`, `_guard_rings`, `GUARD_SPOTS`, `GUARD_AREA` and `GUARD_REPLAN`. |
| `game/tools/guard_shots.gd` *(new)* | The test tool (below). |
| `game/tools/smoke_test.gd` | A 10D check (posts beside a defence, each its own, one on patrol), and with the switch off, no posts or patrols. |
| `perf/guard_patrol/` | The plan, frames, results, smoke output and browser results. |

**No changes** to the save format, models, animations, world generation, buildings, combat, detection, speeds, the backend or networking.

---

## How it was tested: `tools/guard_shots.gd`

- **The village:** the benchmark's built village, with an archer tower, two gates, a barracks, cottages, fields, walls and more (46 structures).
- **The guards:** ten soldiers on guard at its middle, legionaries, archers and a centurion, as **T** does with you standing there.
- **The game runs as in play.** Rendering is off between captured frames, and the game is held still while a frame is drawn.
- **Every scenario** is run with 10D and with `--guardPatrol=0`.

---

## Results

All numbers are from `perf/guard_patrol/results-guardPatrol.txt` (10D) and `results-guardPatrol0.txt` (before).

### On duty: 60 s, no enemies

| | 10D | Before |
|---|---|---|
| Posts in use (beside the tower, the gates, the barracks; two to a post) | 6 | none (a ring) |
| Patrollers | 2 | none |
| Share of guard-time standing at its own post | 0.40 | — |
| Patrol waypoints reached per patroller per minute | 5.5 | — |
| Walking per minute, standing guards | **7 px** | 0 px |
| Walking per minute, patrollers | 1576 px | — |
| Looking about (turning, degrees per guard per second) | 14 | 0 |
| Pairs of guards closer than 6 px, per frame | 0.02 | 0.00 |

- **Posts are kept:** standing guards barely move (7 px a minute), so they keep their posts rather than trading places. An earlier version handed posts to the nearest guard every 3 s and they swapped; that's fixed.
- **Not everyone has a post:** 6 of the 10 have posts, 2 patrol and 2 stand in the ring. That's why the at-post share is 0.40, and it's near its ceiling of 0.6.

### Threats: four wolves at night

| | 10D | Before |
|---|---|---|
| Most guards fighting at once | 10 of 10 | 10 of 10 |
| Wolves all killed after | 2.6 s | 2.6 s |
| Soldiers left | 10 | 10 |
| **Standing guards back in place, after the last wolf** | **1.0 s** | **not within 25 s** |

- **The fight is the same.** Guards leave their posts to fight with the usual targeting and chase.
- **Back afterwards:** they return to their posts and patrols at once.
- **Why the old ring doesn't re-form:** some of its places fall inside or between buildings in a village, so a few guards never settle back.

### A blocked patrol waypoint

A waypoint walled in with stone was put into a patrol's route:

| | 10D |
|---|---|
| Gave it up and went on after | **12.0 s** (`PATROL_GIVE_UP`) |
| Waypoints reached in the next 45 s | 4 (its route has 4) |

**No stall:** the patrol goes round as usual.

### Save and load

**Test:** the ten guards' rows saved by the game (`_export_soldiers`), the soldiers removed, and made again from those rows.

| | Result |
|---|---|
| Row format | **7 fields, unchanged** |
| The same post or patrol after the reload | **10 of 10** guards |

A first version chose patrollers and posts by slot order, which can change on reload: 5 of 10. They are now chosen by name and by nearest saved position.

The smoke test's full save and reload passes in both modes.

### Performance

**The army's tick** (`main._tick_army`: everything soldiers do each frame, their animation included), best of 3 × 60 frames:

| Guards | 10D | Before |
|---|---|---|
| 10 | 0.26 ms | 0.18 ms |
| 30 | 0.88 ms | 0.75 ms |
| 60 | 1.54 ms | 1.38 ms |

**Planning** (`_plan_guard_duty`), **once every 3 s**: 0.11 ms for 10 guards, 0.20 ms for 30 and 0.35 ms for 60.

**Where the cost goes:**
- **About +0.1–0.16 ms a frame:** mostly the patrollers walking (a walking soldier costs more than a standing one) and the small watch update.
- **Planning:** spread out, it's about 0.1 ms a second.
- **Not added:** paths recomputed every frame, physics queries, draw calls, memory, or assets.

All timings are from llvmpipe, a software renderer, not a GPU.

### Plan and frames

| What | Files (`perf/guard_patrol/`) |
|---|---|
| **Top-down plan of the guards on duty**, before (left) and 10D (right): posts (orange) beside the tower, gates and barracks, the patrol route (green), each guard with the way it faces | `plan_on_duty.png` |
| In-game frames (on duty, the fight, a closer look), both modes | `after_*.jpg`, `before_*.jpg` |

**The in-game frames are hard to read:** at the game's camera, the tower and the cottage roofs hide much of the village. **The plan shows the posts and patrols clearly.**

---

## Browser benchmark

Chromium, WebGL 2 over ANGLE on llvmpipe, **a software renderer, not a GPU**. The exported web build ran `?bench=1`, two runs in each mode in alternating order (10D, off, off, 10D) (`perf/guard_patrol/web-bench-*.json`).

| Scene | 10D: frame ms avg (two runs) | `?guardPatrol=0` (two runs) | Video memory (both modes) |
|---|---|---|---|
| village | 806, 824 | 816, 792 | 58.4 MB |
| village_10_soldiers | 695, 684 | 745, 703 | 64.6 MB |
| village_30_soldiers | 835, 833 | 814, 836 | 70.3 MB |
| night_village_30_soldiers | 860, 845 | 840, 922 | 70.5 MB |
| empty_area | 761, 777 | 733, 716 | 50.1 MB |
| forest | 1069, 1061 | 1213, 1079 | 49.8 MB |
| area_transitions | 846, 864 | 820, 875 | 59.8 / 60.0 MB |

- **Every scene is within run-to-run spread.** For example, night_village_30_soldiers was 840 and 922 ms with guard duty off.
- **Video memory is identical.**
- **Load time:** 16.3 and 17.6 s against 18.8 and 16.7 s.
- **Download:** `index.pck` gzipped is 9,256,970 B, about +6 KB against 10C's build (scripts only).
- **The benchmark's soldiers follow you rather than guard**, so this run shows that nothing else got slower. Guard duty's own cost was measured natively (above).

**Browser smoke** (`perf/run_combat_test.cjs`, both modes):
- the game starts, bakes its clips and plays (`browser-guardPatrol*-*.jpg`);
- the only console error in both modes is the 404 for CI's `wasm-gz.js` loader, which the local test server doesn't serve (as in 9B–10C).

---

## Multiplayer

**The game has no real-time multiplayer:** no peers, no RPCs, nothing synchronised. **The authoritative source for every guard's duty is the one running game**, so no AI runs twice and nothing can conflict. No network messages, protocol or traffic changed.

**If multiplayer is added later:** the posts and patrols are a function of the guard point, the buildings and the soldiers' names. That plan belongs to whichever peer owns the army.

**No multiplayer test was possible.**

---

## Test results

| Test | Result |
|---|---|
| Smoke test, default | **384 of 384**, including the new guard-duty check. |
| Smoke test, `--guardPatrol=0` | **384 of 384**, including "guards ring the guard point as before". |
| Guards standing at posts | "On duty" (above). |
| Guards following patrol routes | Above. |
| Guards meeting enemies, and returning afterwards | "Threats" (above). |
| Blocked and unreachable patrol points | Above. |
| Several guards in one settlement | 10 here; the cost was measured with 30 and 60. |
| Save and load | Above, and the smoke test's reload. |
| Multiplayer | Not applicable: the game has none. |
| Browser / WebGL 2 | Below. |

---

## Known limitations

1. **Posts only at the defences already there** (archer towers, gates, oil gates, the barracks), within 220 px of the guard point. Walls and spike traps don't get posts. With no defences near, guards ring the guard point as before. The patrol then walks round the ring.
2. **No pathfinding:** the game has none. Patrols walk straight from post to post, round obstacles with 10A's unsticking. A waypoint they can't reach is skipped after 12 s.
3. **One guard group per guard point:** guarding is still the army-wide **T**. No new command system was added, as asked. "Hold" groups (sent somewhere with middle-click) don't patrol.
4. **Looking about** is the model turning, with no new animation.
5. **Fixed share of patrollers:** one in four in a group of three or more. There's no way to choose who patrols, since that would be a command system.
6. **Software rendering only:** all figures are from llvmpipe; there was no GPU to test on.

## No unsupported gameplay systems

No new buildings, defensive structures, commands, jobs, detection, vision, hearing or stealth mechanics, combat changes, animals, birds, wildlife, network messages or save fields were added. Guard duty only decides **where** soldiers on guard stand and walk, and **which way they look**.
