# Phase 10A: soldier formations and group movement

**Branch:** `claude/ai-10a-formations`
**Base commit:** `7af084c` ("Merge pull request #71 from Albsoldier/claude/combat-9b-spear-shield"), the head of `main` when the phase started. Phases through 9B are merged; 9D, 9E and 9F were postponed as asked and aren't touched.

**Comparison switch:** `?formations=0` (or `--formations=0` natively) brings back the soldiers' movement and formations exactly as before: the three old formations, posts recomputed from where you face, no spacing, and marches that are a straight run to the order's point.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## What was already there (inspected, not assumed)

| | What the game had |
|---|---|
| **Soldiers** | `scripts/soldier.gd`: legionary, centurion, archer and cavalry. Each soldier has a **mode**: `follow` (behind you), `guard` (rings round a point), `hold` (in formation where you sent them) or `work` (at a job). It also has a **slot** in its group, a group size and a formation. |
| **Formations** | Three, cycled with **Z**: `line` (ranks of ten), `shield wall` (a tight square block) and `wedge`. Slots are ordered by kind: centurions in front, then legionaries, cavalry, archers (`_reassign_slots`). |
| **Leader** | You. A following army's posts were recomputed **every frame** from where you stand and **which way you face**. |
| **Orders** | Box-select (Alt and drag), then middle-click: the selected soldiers go to `hold` at that point, facing the way they marched. **T** makes the whole army follow you or guard where you stand. |
| **Movement** | `_move_toward`: straight at the post, sliding along walls axis by axis, stepping sideways round a tree or rock for 0.6 s when blocked, 1.4× pace when more than 120 px away. A follower stuck more than 400 px away (behind a wall, across water) is placed near its post. Walkability is a per-tile lookup (`world.is_walkable`); there are no physics queries and no navmesh. |
| **Combat** | Each soldier targets the nearest wolf or raider in sight (guards and holding groups only near their point), strikes when in reach, cooldown per kind. Damage +1 when **inspired** (within 110 px of a centurion). |
| **Multiplayer** | **None.** No peers, RPCs or synchronisation; the island server only stores saves, traces and runs. There's no movement authority to conflict with. |

**Problems seen in the old behaviour** (in the "before" recordings and numbers below):
- **Turning on the spot swung the army.** The formation is laid out behind where you face, so turning round sent the whole army running through and around you to the other side: an average of 93 px each.
- **Formations dissolved on the move.** On a walk with turns, a line of 20 averaged 74 px from its places, with 14 pairs of soldiers overlapping each frame and 8 left far behind at the end.
- **Soldiers crowded onto one spot.** In combat, and in a crowd of 100 (32 overlapping pairs a frame), soldiers piled up.
- **No shuffle control.** Soldiers stopped anywhere within 10 px of their place and started again at once, and stood facing wherever their last step pointed.
- **Orders were a free-for-all.** Every soldier ran straight to the point by itself.
- **Holding soldiers faced away from what they fought.** Between blows they turned back to their ordered facing.

---

## What was added

### Formations (`soldier.gd`, `formation_offset`)

Z now cycles through five formations. The two new ones are added, and the shield wall becomes a true defensive front:

| Formation | Shape | When to use |
|---|---|---|
| **Line** | Ranks of ten, 14 px apart, 16 px between ranks (unchanged) | Open ground |
| **Column** *(new)* | Two abreast (three above 16 soldiers), 12 px apart, 14 px between files | Paths, gaps, villages, woods: it follows your exact path |
| **Compact** *(new)* | A close square block, 11 px apart (the old shield wall's shape, a little looser) | Keeping a group together |
| **Shield wall** *(defensive)* | A wide front at most three deep, 10 px shoulder to shoulder. Before, it was a square block. With 9B, standing legionaries and centurions in it take the square-on shield-wall stance. | Holding a line |
| **Wedge** | Unchanged | Pushing forward |
| *Guard rings* | The existing defensive ring round a point, now **facing outward all round** | Guarding a spot (T) |

A save made with "column" or "compact" loads as "line" under `?formations=0`, through the existing check. **The save format is unchanged:** the formation is the same string as before.

### Following you: along the path you walked (`scripts/formation_trail.gd`, new)

- **The trail:** the army keeps one short trail of where you walked, a point every 6 px, up to 900 px.
- **Placing the soldiers:** each following soldier's place is on that trail, its rank's distance behind you, and offset sideways from the trail at that point.
- **Results:**
  - A **column snakes after you** round trees and through gaps, over ground you've just crossed.
  - A **line wheels** gradually when you turn, instead of jumping round you.
  - **Turning on the spot moves no one.**
- **Starting a new trail:** a jump of more than 120 px (boarding a boat, mounting, a reload) starts a new trail. Until you've walked a little, the formation lies behind the way you last walked.
- **Cost:** one trail for the army, updated once a frame. Each soldier samples it by distance with a binary search.

### Group movement (`soldier.gd`, `_march_to`)

These apply to followers, guards and holding groups when no enemy is targeted. Workers and soldiers in a fight move exactly as before.

- **Arriving:** a soldier slows in the last 26 px (down to 35 % pace) instead of stopping dead, then **stands** once within 2.5 px.
- **Standing:** it walks again only if its place moves more than 9 px away. This hysteresis means no shuffling on the spot.
- **Facing:** standing soldiers turn smoothly to face the formation's way: forward along the trail, the order's facing, or outward on a guard ring.
- **Catching up:** pace rises smoothly up to 1.5× when more than 40 px behind. Before, it jumped to 1.4× beyond 120 px.
- **Places on trees:** a place that falls on a tree, rock or wall moves toward the formation's middle line until it's walkable. This is worked out again only when the place moves more than 3 px.
- **Unsticking:** a soldier making almost no progress for 1.2 s goes first to the formation's middle line (ground the group walked), then back to its place.

### Marching to an order (`main.gd`, `_start_march` / `_update_marches`)

A group sent somewhere now **marches there as a formation**:

- **Starting:** its formation starts level with the group's front, so no one steps back to form up.
- **Pace:** the formation moves toward the point at **85 % of the slowest member's speed**.
- **Keeping together:** it **waits** while the group is strung out (average more than 24 px from places: a fight on the way, a tree to get round). After 4 s it goes on anyway.
- **Arriving:** at the point it stands in formation, facing the way it marched, as before.
- **Not saved:** the march isn't stored. On reload, a holding group simply walks to its places, as before.

### Spacing (`main.gd`, `_space_soldiers`)

- **What it does:** soldiers closer than 8 px ease apart, by at most 40 px/s, only onto walkable ground.
- **Cost:** a grid of 12 px cells, so each soldier checks only its neighbours.
- **Not in a fight:** soldiers with a target close in as before, which keeps the fight unchanged (see "Combat").

### Places handed out by position (`main.gd`, `_match_slots`)

When places are handed out (a new order, a formation change, recruits, the fallen), each soldier now takes the place **nearest where it stands**. The front places choose first, and kinds keep their order. On a new formation no one runs across the group.

### Fighting

- **Targeting is unchanged:** targets, reach, cooldowns, damage and the moment of the hit are exactly as before.
- **One change:** a soldier striking keeps facing what it strikes. Before, holding soldiers turned back to their ordered facing between blows; 9B noted this as a known issue.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/formation_trail.gd` *(new)* | The trail of where you walked: `record`, `sample` (point and direction at a distance back), `clear`. |
| `game/scripts/soldier.gd` | `FORMATIONS` is now a static var: the old list, or `FORMATIONS_10A` (adds column and compact). `use_formations` is the switch. Also: column, compact and defensive shield-wall shapes; `_post` along the trail, at the march's place, guard rings facing out; `_walkable_post`; `_march_to` (arrival, hysteresis, catch-up, facing, unsticking); `slot_place`; the striking-facing fix. **Health, damage, reach, cooldowns, speeds and targeting are unchanged.** |
| `game/scripts/main.gd` | The `?formations=0` switch. `army_trail` and `marches`. `_update_marches`, `_start_march`, `_space_soldiers` and `_match_slots`, called from `_tick_army`, `_reassign_slots` and `_order_to`. |
| `game/tools/formation_shots.gd` *(new)* | The test and recording tool (below). |
| `game/tools/smoke_test.gd` | The Z check follows the formation list. A new check: turning on the spot doesn't move anyone's place. |
| `perf/formations/` | Recordings, top-down traces, results, smoke output, browser results. |

**Not touched:** world generation, terrain, models, animations, combat stats, saves, the backend and networking.

---

## How it was tested: `tools/formation_shots.gd`

The tool plays the real game. You, the leader, are walked along routes by **the game's own movement keys**, and the army does what it does in play. Each scenario runs twice: as it is now (10A) and with `--formations=0`.

**Measured every frame:**

| Measure | What it counts |
|---|---|
| **gap** | How far soldiers are from their places (average). |
| **overlaps** | Pairs of soldiers closer than 6 px. |
| **jumps** | A soldier moving faster than anyone can walk in that frame. |
| **flips** | A moving soldier reversing direction between frames (jitter). |
| **stuck** | Soldiers still more than 80 px from their place at the end. |

**Captures:** frames are captured with the game held still while each is drawn. Between captures rendering is off, so the simulation runs at a normal frame rate even on a software renderer.

**Scenarios:** twenty soldiers (centurions, legionaries, archers, cavalry) unless noted, on open ground found near the start, in woods and in a built village.

---

## Results

All numbers are from `perf/formations/results-formations.txt` (10A) and `results-formations0.txt` (before).

### Each formation following you round a route

The route goes north 200 px, east 200, south 240, west 260, then you stop for 4 s.

| Formation | Gap avg (10A / before) | Overlapping pairs per frame | Flips per 1000 moves | Stuck at end |
|---|---|---|---|---|
| Line | **24.9** / 74.2 px | **0.29** / 13.76 | 7.0 / 3.8 | **1** / 8 |
| Column *(new)* | 14.5 px | 0.16 | 0.8 | 0 |
| Compact *(new)* | 15.2 px | 0.30 | 0.8 | 0 |
| Shield wall | **18.7** / 48.1 px | **0.31** / 8.23 | 1.5 / 1.3 | **0** / 5 |
| Wedge | **16.1** / 39.1 px | **0.20** / 3.67 | 0.9 / 0.9 | **0** / 3 |

### Turning, regrouping, marching

| Scenario | 10A | Before |
|---|---|---|
| **Turn on the spot** (you stand, then face the other way): average distance each soldier then moves | **0.0 px** | 93.3 px, the army swinging round through you |
| **Change formation while moving** (line → column → compact on the march): gap / overlaps | **15.2 px / 0.06** | 17.6 px / 1.99 (line → shield wall → wedge) |
| **Regroup** (soldiers scattered 100–250 px away): time until formed (average gap under 12 px) | **1.1 s** | **not within 12 s** (1 still stuck) |
| **March to an order 320 px away**: time to arrive formed / widest spread on the way | 5.2 s / 95 px | 2.1 s / 93 px |
| March: overlapping pairs per frame / gap on the way | **0.17 / 9.5 px** | 1.57 / 23.8 px |

**The march is slower by design.** The group marches at its slowest member's pace and arrives in formation, rather than each soldier running ahead at 1.4×.

### Obstacles

| Scenario | Gap avg (10A / before) | Overlaps | Flips per 1000 moves | Stuck |
|---|---|---|---|---|
| **Woods** (column after you through trees; before: line) | **7.1** / 13.3 px | **0.02** / 2.28 | **1.0** / 25.5 | 0 / 0 |
| **Village** (46 structures: houses, barracks, walls, fields; column; before: line) | **3.2** / 16.0 px | **0.08** / 2.50 | **0.0** / 64.2 | **0** / 1 |

### Combat

Five wolves (held where they are, too tough to kill) by the army: the soldiers break off to fight; damage dealt in 8 s.

| | 10A | Before |
|---|---|---|
| Damage dealt | **406** | 410 (406 and 422 in other runs) |
| Soldiers engaged at the end | 20 of 20 | 20 of 20 |
| Share inspired (+1 damage near a centurion) | 0.70 | 0.75 (0.70 and 0.80 in other runs) |

- **Same damage within run-to-run variation.** Every soldier gets into the fight. The small differences follow how many happen to stand near the centurion, which is the existing inspiration rule.
- **Spacing stays out of fights.** A first version applied spacing in fights too and cost about 8 % of the damage, because soldiers queued behind those striking. So fighting soldiers now close in exactly as before.

### A hundred soldiers

| | 10A | Before |
|---|---|---|
| Gap avg | **15.6 px** | 31.2 px |
| Overlapping pairs per frame | **3.52** | 31.98 |
| Stuck at end | **0** | 3 |

### Recordings and traces

| What | Files (`perf/formations/`) |
|---|---|
| In-game frames, every scenario, both modes | `after_<scenario>.jpg`, `before_<scenario>.jpg`. Your character is the green hood; the camera follows you. |
| Top-down traces: every soldier's position through the scenario (fading from first to last), before on the left and 10A on the right | `trace_<scenario>.png` |
| Raw traces (positions every 6 frames) | `traces-formations*.json.gz` |

The **turn-on-the-spot trace** shows it best. Before, the whole army crosses from behind you to in front of you. With 10A it doesn't move.

---

## AI and pathfinding performance

- **No new pathfinding:** there's no navmesh, no path search and no physics queries. The game's walkability lookup is used as before, plus at most four lookups when a soldier's place moves, and one per spacing step.
- **Added per frame:**
  - one trail update for the army;
  - a binary search per following soldier;
  - a neighbour grid for spacing;
  - a few lines per marching group.

**The army's AI timed directly** (`main._tick_army`, rendering off, best of 3 × 60 frames). This includes everything the soldiers do each frame, their animation included.

| Soldiers | Standing (10A / before) | Following you on the move (10A / before) |
|---|---|---|
| 25 | 0.56 / 0.49 ms | 0.97 / 0.64 ms |
| 50 | 1.37 / 0.93 ms | 2.10 / 1.52 ms |
| 100 | 2.33 / 3.07 ms | 4.04 / 4.79 ms |

That's **within about ±0.6 ms a frame** for up to 100 soldiers. The direct timings vary run to run by about that much (the 100-soldier rows go both ways).

**Jumps** (a soldier moving faster than anyone walks in a frame) are at the same level in both modes: 15–20 per scenario of 20 soldiers, about 90 for 100. No teleports were seen in the traces. These are frames where the game's frame time briefly stretched.

---

## Browser benchmark

Chromium, WebGL 2 over ANGLE on llvmpipe, **a software renderer, not a GPU**. The exported web build ran `?bench=1`, two runs in each mode in alternating order (`perf/formations/web-bench-*.json`). The village scenes have 10 and 30 soldiers standing in the village.

| Scene | 10A: frame ms avg (two runs) | `?formations=0` (two runs) | Video memory (both modes) |
|---|---|---|---|
| empty_area | 785, 803 | 717, 874 | 50.1 MB |
| forest | 1255, 1267 | 1094, 1329 | 49.8 MB |
| village | 783, 912 | 771, 863 | 58.4 MB |
| village_10_soldiers | 713, 758 | 667, 724 | 64.6 MB |
| village_30_soldiers | 872, 841 | 819, 862 | 70.3 MB |
| night_village_30_soldiers | 978, 895 | 864, 924 | 70.5 MB |
| area_transitions | 831, 946 | 881, 949 | 59.7 / 59.6 MB |

- **The scenes differ by as much between runs of the same mode as between modes.** For example, empty_area: 717 and 874 ms with formations off.
- **Averaged over both runs:**
  - village_30_soldiers: 857 against 841 ms (+2 %);
  - night_village_30_soldiers: 936 against 894 ms (+5 %);
  - empty_area, which has no soldiers: 794 against 796 ms.
- **Video memory is identical.**
- **Load time:** 18.8 s and 18.8 s against 18.0 s and 18.6 s.
- **Download:** `index.pck` gzipped is 9,236,846 B, about +8 KB against 9B's build (scripts only).

**Browser smoke** (`perf/run_combat_test.cjs`, both modes):
- the game starts, bakes its clips and plays (`browser-formations*-*.jpg`);
- the only console error in both modes is the 404 for CI's `wasm-gz.js` loader, which the local test server doesn't serve (as in 9B).

A new game starts with no soldiers, so the formations themselves were exercised natively.

---

## Multiplayer

**The game has no real-time multiplayer:** no peers, no RPCs, nothing synchronised. So there's no movement authority to conflict with, and no traffic was added. The backend and saves are unchanged.

**If multiplayer is added later:** the trail, marches and spacing are local, deterministic per frame, and computed from the soldiers' own positions. They'd sit on whichever peer owns the army.

---

## Test results

| Test | Result |
|---|---|
| Smoke test, default | **381 of 381**. That includes two new "everyone has their own place" checks (column, compact) and the new "turning on the spot doesn't swing the army" check (0.0 px). |
| Smoke test, `--formations=0` | **378 of 378**, as before 10A. |
| Each formation | Line, column, compact, shield wall and wedge, round the route (above). |
| Following a moving leader | All routes. |
| Changing formation while moving | Above. |
| Regrouping after separation | Above. |
| Obstacles | Woods and village (above). Before, soldiers caught behind trees on the line route were stuck. |
| Combat | Above. |
| Large groups | 100 soldiers (above). AI timing for 25, 50 and 100. |
| Multiplayer | Not applicable: the game has none. |
| Browser / WebGL | Below. |

---

## Known issues and limitations

1. **No pathfinding.** The game has none, and this phase reuses the existing movement. Formations get round trees, rocks and buildings by:
   - following your path;
   - moving places off obstacles;
   - stepping round (the existing detour);
   - unsticking via the middle line.

   A group sent by order across a lake or round a long wall still marches straight, as before. A follower more than 400 px behind is still placed near its post, by the existing rule.
2. **A line corners wide.** A wide line following you round a sharp corner bunches up on the inside for a moment, because places are offset sideways from the trail. The column has no such problem, and is the formation for paths and woods.
3. **Marches set off with a step back.** Soldiers forming up for a march step into the rear rank first, so direction reversals during a march are higher than before (27.7 per 1000 moves against 2.1). The formation starts level with the group's front, which halved this from 46.5.
4. **Marches are slower.** They go at the slowest member's pace and wait for stragglers (up to 4 s), so a sent group arrives later (5.2 s against 2.1 s for 320 px) but together and in formation.
5. **Soldiers still bunch in fights.** That's deliberate: the combat behaviour is unchanged.
6. **The defensive formation doesn't change targeting.** The shield wall is defensive in shape (and, with 9B, in stance), but its soldiers still go after enemies as before. A "hold the line and don't chase" rule would change combat AI, which this phase leaves alone.
7. **Places by kind:** soldiers of a kind only swap places among themselves. Centurions still lead and archers still stay at the back.
8. **The camera is still on you.** Groups sent away were filmed by moving you to them in the test tool.
9. **Software rendering only:** all timings are from llvmpipe; there was no GPU to test on.
