# Phase 10B: improved enemy AI

**Branch:** `claude/ai-10b-enemy-ai`
**Base commit:** `6562406` ("Merge pull request #72 from Albsoldier/claude/ai-10a-formations"), the head of `main` when the phase started. Phase 10A is merged. This phase builds on it and doesn't touch the soldiers' formations.

**Comparison switch:** `?enemyAI=0` (or `--enemyAI=0` natively) brings back the wolves' and raiders' AI exactly as before. Nothing else in the game changes with it.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## What was already there (inspected, not assumed)

| | What the game had |
|---|---|
| **Enemies** | Wolves (`scripts/wolf.gd`: grey, timber, dire) and raiders (`scripts/raider.gd`, which extends wolf.gd: raider and raider chief). Camp guards and purge raiders are raiders. All live in `main.wolves` and are run by `main._tick_wolves`. |
| **Target selection** | **Every frame, every enemy** looped over you, every soldier and every settler, and went for **the closest**. Purge raiders go for the vault unless someone is close. Camp guards don't leave their camp (`GUARD_LEASH`). |
| **Attacking** | A wolf bites within **13 px** (cooldown 1.3 s); a raider strikes within **18 px** (1.1 s). Damage is the enemy's `bite`. Soldiers' blows knock enemies back. You block frontal blows (#69). |
| **Wolves' other rules** | They hunt at night, run from firelight and daylight, and leave at dawn when far away. |
| **Movement** | Straight at the target, sliding along walls axis by axis (`_slide`). Wolves never stopped: they ran on the spot at their target. Only **purge** raiders stepped round obstacles (a random side, 0.8 s). |
| **Detection** | Distance only (no vision, hearing or stealth). |
| **Multiplayer** | **None.** No peers, RPCs or synchronisation. The AI runs once, in the one game. |

**Problems seen in the old behaviour** (in the "before" numbers and recordings):
- **Indecision:** the closest target changes whenever two are at similar distances. Enemies switched target **100–190 times a minute** in a fight, and **52 times a minute** with two soldiers at about the same distance.
- **Piling on:** every attacker on one target aimed at the same point, so up to 9 piled on one spot (3.9 overlapping pairs a frame in a 40-on-40 battle).
- **Stuck on obstacles:** a wolf with a tree between it and its target pushed at the tree **for good**.
- **Unreachable targets:** a wolf whose closest target was walled in pushed at the wall **for good**, even with another soldier in the open.
- **Running on the spot:** wolves at their target kept running in place.

---

## AI improvements

All changes are in `wolf.gd` (and so in raiders), `raider.gd` and `main.gd`, behind `Wolf.use_ai`. The architecture is unchanged: `main._tick_wolves` still drives each enemy's `tick()` with a target position, and the same code applies the blows.

### 1. Target selection (`main._enemy_target`)

- **Same rule:** each enemy still goes for **the closest** of you, your soldiers and your settlers, with the same purge and camp rules.
- **Fewer decisions:** the choice is made **every 0.3 s or so** (0.24–0.36 s, staggered between enemies) and **kept in between**. Before, every enemy decided every frame.
- **Less dithering:** it switches only if another is **more than 12 px nearer**. Near-ties no longer flip back and forth.
- **Never passes up a blow:** if its target is out of reach and someone else is within its striking reach right now, it takes that one at once. A neighbour grid of 24 px cells, built once per frame, makes this check cheap.
- **Turns on its attacker:** whoever just struck it (within 2 s) counts as slightly nearer (×0.8). This is a tie-breaker, not a new priority.
- **Unreachable targets:** if it gets **no nearer for 3 s** while beyond its striking reach (behind water or a wall), it sets that target aside for **5 s** and takes the next closest. If no one can be reached, it goes back to the closest, as before.
- **Not given up on wrongly:** being knocked back, or having just struck, never counts as "getting no nearer".

### 2. Combat decisions and positioning (`main._enemy_prepare`, `wolf._ai_velocity`)

- **Approach:** an enemy farther than 40 px from its target runs straight at it, as before.
- **Places round the target:** within 40 px, each attacker has **its own place round its target**, just inside its striking reach (9 px for wolves, 12.6 px for raiders).
  - The places are a body's width apart (35°), in the order the attackers stand.
  - The spread is centred where they already are.
  - No one is sent more than 40° round, so nobody circles to the far side.
  - A pack **surrounds its target instead of piling onto one point**.
  - Places are shared out 8 times a second, and follow the target every frame in between.
- **Attack:** unchanged. A wolf bites within 13 px and a raider strikes within 18 px, with the same cooldowns, damage and moment of the blow.
- **Holding:** at its place, a wolf **stands facing its target** (the rig's Idle) instead of running on the spot. A raider stands in its guard stance, as before.
- **Fleeing:** wolves still flee fire and daylight exactly as before.

### 3. Threat awareness

- **Detection is unchanged:** still distance only, the same ranges.
- **Turning on the attacker:** the one improvement is the tie-breaker above, which handles a blow from another direction.
- **Not added:** vision, hearing or stealth.

### 4. Group combat

- **Placement:** attackers on one target take separate places, so their approach paths and positions differ.
- **Staggered decisions:** decision times are spread out between enemies, so they don't all re-target in the same frame.
- **Kept the same:** each enemy's own attack timing is unchanged, and so is **who** they go for. A pack still falls on whoever is nearest.
- **Soldiers' side:** soldiers' formations and fighting (10A, 9A–9B) are untouched.

### 5. Navigation and recovery (`wolf._ai_after_move`, `raider.tick`)

- **Stepping round obstacles:** an enemy **pushing at something** (a tree, a rock, a building corner) for 0.35 s steps round it for 0.7 s, **toward the side with open ground** (one walkability check each side). Before, only purge raiders did this, and to a random side.
- **Knock-back isn't being stuck:** a blow's knock-back doesn't count. A first version did count it, and raiders spent 0.8 s stepping sideways after every hit, which weakened them (see "Balance").
- **Unreachable targets:** handled by the give-up rule in part 1.
- **No pathfinding added:** there's none in the game, and none of the cost.

### What did *not* change

- **Combat numbers:** damage, health, cooldowns, attack ranges, speeds, detection, knock-back and the "closest" target rule.
- **Special rules:** wolves' fear of fire and day, camp leashes, the purge raiders' vault run and wall-breaking, and blocking.
- **Everything else:** models, animations (the wolves' existing Idle clip is now used), world generation, saves, the backend and networking.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/wolf.gd` | `use_ai`; the AI state (`ai_target`, `ai_think`, `ai_goal`, `ai_unreachable`, `ai_hit_from`/`ai_hit_age`, `ai_hunting`, `ai_ring_angle`); `_ai_velocity` (to its place, standing there); `_ai_after_move` (stepping round obstacles); `_ai_track` (progress, timers); `ai_set_target`; `ai_getting_nowhere`. `hurt()` records where the blow came from. |
| `game/scripts/raider.gd` | With `use_ai`: to its place round the target and facing it; stepping round obstacles for every raider (open side first, not when knocked back); progress tracked. |
| `game/scripts/main.gd` | The `?enemyAI=0` switch. In `_tick_wolves`, the 10B target and place in place of the per-frame closest loop. New: `_enemy_prepare` (who's after whom, the neighbour grid, places round targets), `_enemy_target` (the decision) and `_enemy_gone`. |
| `game/tools/enemy_shots.gd` *(new)* | The test and recording tool (below). |
| `game/tools/smoke_test.gd` | A 10B check: closest first, kept against a near-tie, another taken when the first can't be reached. The 8C character-screen check now compares health within 0.5: it regenerates in the two frames it lets run, which it does whenever a fight earlier in the test left you below full health. |
| `perf/enemy_ai/` | Recordings, results, smoke output and browser results. |

---

## How it was tested: `tools/enemy_shots.gd`

The tool plays the real game at night with real fights, rendering off between captured frames. Every scenario is run with 10B and with `--enemyAI=0`.

**Measured every frame:**

| Measure | What it counts |
|---|---|
| **target switches** | Per enemy per minute. |
| **crowd** | The most enemies within striking reach of one target. |
| **enemy overlaps** | Pairs of enemies closer than 5 px. |
| **blows struck** | By the enemies. |
| **outcome** | Kills and survivors. |

You are kept alive throughout; you aren't the subject.

---

## Results

All numbers are from `perf/enemy_ai/results-enemyAI.txt` (10B) and `results-enemyAI0.txt` (before).

### Target selection and switching

| Scenario | 10B | Before |
|---|---|---|
| **Wolf held between two soldiers** whose distances alternate by up to 8 px: switches per minute | **15** | 52.5 |
| **8 wolves vs 6 legionaries:** switches per enemy per minute | **2.5** | 98.7 |
| **6 raiders vs 8 legionaries (3 rounds):** switches per enemy per minute | **20.2** | 111.9 |
| **40 wolves vs 40 soldiers:** switches per enemy per minute | **4.0** | 21.5 |

### Unreachable targets and obstacles

| Scenario | 10B | Before |
|---|---|---|
| **A soldier walled in, another in the open:** time until the wolf reaches the one it can get at | **5.6 s** | **never** (it pushes at the wall for all 12 s) |
| **A tree between a wolf and a soldier:** time until it gets round | **1.4 s** | **never** (8 s) |

**A note on the walled-in soldier:** that soldier walks up to the wall and stabs the wolf across it, because a soldier's reach (26 px) is longer than a wolf's bite (13 px). That's existing combat behaviour and wasn't changed. With 10B the wolf no longer stands there taking it.

### Crowding

| Scenario | Overlapping enemy pairs per frame (10B / before) | Crowd max |
|---|---|---|
| 8 wolves vs 6 legionaries | **0.00** / 0.39 | 3 / 3 |
| 6 raiders vs 8 legionaries | **0.04** / 0.50 | 5 / 4 |
| 40 wolves vs 40 soldiers | **0.25** / 3.90 | 9 / 9 |

The crowd max is unchanged: **a pack still falls on whoever is nearest**, as before (see "Balance"). The attackers now stand **round** the target instead of on top of each other.

### Balance: the fights come out the same

| Fight | 10B | Before |
|---|---|---|
| **8 wolves vs 6 legionaries** (12 s) | 8 wolves killed, 6 soldiers left, 14 blows struck | 8 killed, 6 left, 14 blows |
| **6 raiders vs 8 legionaries**, 3 rounds: blows struck | **118** | 120 |
| Raiders: health lost by the soldiers | 1417 | 1371 |
| Raiders: raiders killed (of 18) / soldiers left (of 24) | 9 / 1 | 4 / 3 (other runs: 1 / 0, 4 / 3, 1 / 0) |
| **40 wolves vs 40 soldiers** (16 s) | 40 wolves killed, 37 soldiers left, 66 blows | 40 killed, 37 left, 73 blows |
| **6 wolves on 12 soldiers following you in a line** (10A) | all 6 wolves killed, 12 left; formation back within 2.7 px 3 s later | all 6 killed, 12 left; 2.5 px |

**Raider fights vary a lot from one run to the next,** in both modes, so they were run three rounds at a time and repeated.

**The balance work during development:**

| Version | Raider blows (10B / before) | Cause | Fix |
|---|---|---|---|
| First version | 27 / 37 | A "share the pack out" rule (a target already beset counted as farther) spread raiders across soldiers. That removed their focus-fire, a balance change. | **Removed**, so the closest rule is as before. |
| Next | 65 / 138 | The step-round-obstacles rule treated knock-back as being stuck. | Knock-back no longer counts. |
| Next | 105–124 / 128–134 | The places round a target were spread up to 70° apart, so raiders walked farther back after each knock-back. | Places are now a body's width apart (35°), at most 40° round. |
| Final | **118 / 120** | | |

### Formation compatibility (10A)

- **Who was tested:** soldiers following you in a line, attacked by wolves.
- **Fight:** they break off, fight and kill the pack exactly as before.
- **Formation:** they're back in formation (2.7 px from their places) 3 s later.
- **No interference:** 10B changes nothing on the soldiers' side.

### Recordings

| What | Files (`perf/enemy_ai/`) |
|---|---|
| Frames from each scenario, both modes | `after_<scenario>.jpg`, `before_<scenario>.jpg` |
| Before (top) over after (bottom) | `compare_<scenario>.jpg` |

Frames are filmed by day while the game is held still; the fights themselves run at night.

---

## AI decision and pathfinding performance

**The enemies' AI timed directly** (`main._tick_wolves`, rendering off, best of 3 × 60 frames, enemies hunting). This includes everything the enemies do each frame, their movement and animation included.

| Enemies / soldiers | 10B | Before |
|---|---|---|
| 20 / 20 | 0.57 ms | 0.67 ms |
| 40 / 40 | 1.20 ms | 1.13 ms |
| 80 / 60 | **2.47 ms** | 2.83 ms |

**What changed in the work done per frame:**
- **Target search:** before, every enemy checked every target every frame (80 × 61 distance checks a frame at the largest size). Now each enemy checks all targets only at its decision, about 3 times a second, plus a 3×3-cell neighbour lookup when its target is out of reach.
- **Added per frame:** the neighbour grid and the places round targets, one pass over the enemies. The places are re-spread 8 times a second.
- **No physics queries or pathfinding.** The only extra walkability checks are two when an enemy is stuck.

**Result:** about the same cost for small groups and **about 13 % less at 80 enemies**, where the old per-frame search grew fastest. All timings are from llvmpipe, a software renderer, not a GPU.

**An optimisation along the way:** a first version cost 0.70 ms at 20 enemies. It walked each enemy's "unreachable" list every frame even when empty, and re-spread the places every frame.

---

## Browser benchmark

Chromium, WebGL 2 over ANGLE on llvmpipe, **a software renderer, not a GPU**. The exported web build ran `?bench=1&combatbench=1`, two runs in each mode in alternating order (10B, off, off, 10B). The scenes include `melee_30` (thirty soldiers fighting wolves) and villages with 10 and 30 soldiers (`perf/enemy_ai/web-bench-*.json`).

| Scene | 10B: frame ms avg (two runs) | `?enemyAI=0` (two runs) | Video memory (both modes) |
|---|---|---|---|
| melee_30 | 804, 781 | 763, 762 | 56.4 MB |
| empty_area | 813, 865 | 778, 801 | 50.1 MB |
| forest | 1541, 1245 | 1113, 1207 | 50.2 MB |
| village | 894, 810 | 923, 870 | 57.6 MB |
| village_10_soldiers | 750, 765 | 801, 784 | 63.7 MB |
| village_30_soldiers | 896, 849 | 908, 871 | 69.4 MB |
| night_village_30_soldiers | 957, 952 | 998, 927 | 69.4 MB |
| area_transitions | 933, 984 | 970, 946 | 58.5 / 58.4 MB |

- **melee_30:** 10B averages 792 against 762 ms (+4 %).
- **empty_area:** +6 %, a scene with no enemies at all.
- **The village scenes:** 3–4 % faster with 10B.
- **Forest:** varied by 300 ms between two runs of the same mode.

So the differences are the drift of a ~1 fps software run, not the AI. That agrees with the direct AI timing above, which is smaller than a frame's noise here. **Video memory is identical.**

**Other measurements:**
- **Load time:** 21.2 and 19.6 s against 18.7 and 18.2 s. The first run of the session was the slowest, and the browser's clip-baking time varied between runs the same way (376 ms and 246 ms for the same 18 clips). Nothing in 10B runs at load.
- **Download:** `index.pck` gzipped is 9,244,896 B, about +8 KB against 10A's build (scripts only).

**Browser smoke** (`perf/run_combat_test.cjs`, both modes):
- the game starts, bakes its clips and plays (`browser-enemyAI*-*.jpg`);
- the only console error in both modes is the 404 for CI's `wasm-gz.js` loader, which the local test server doesn't serve (as in 9B and 10A).

A new game starts by day with no enemies near, so the fights themselves were exercised natively and in `melee_30`.

---

## Multiplayer

**The game has no real-time multiplayer:** no peers, no RPCs, nothing synchronised. **The authoritative source for every enemy's decisions is the one running game**, so there is no duplicated AI and nothing to conflict. No network messages or traffic were added.

**If multiplayer is added later:** the AI state lives on each enemy node and is driven from one place (`main._tick_wolves`). It belongs to whichever peer owns the world, and other peers would receive positions as they do any entity's.

---

## Test results

| Test | Result |
|---|---|
| Smoke test, default | **382 of 382**, including the new enemy-AI check. |
| Smoke test, `--enemyAI=0` | **381 of 381** (the 10B check is skipped). |
| Target selection with several enemies | All fights (above). |
| Target switching | Between two soldiers (above). |
| Approach, attack and holding | All fights. Wolves stand at their places. |
| Obstacles and unreachable targets | Tree; walled-in soldier (above). |
| Several enemies at once | 8 wolves, 6 raiders, 40 wolves (above). |
| Formation compatibility | Above. |
| Large battles | 40 vs 40, and the AI timing up to 80 enemies. In the browser: `melee_30` and `village_30_soldiers` (below). |
| AI CPU before and after | Above. |
| Multiplayer | Not applicable: the game has none. |

---

## Known issues and limitations

1. **No pathfinding.** The game has none. Enemies step round single obstacles, and give up on targets they can't reach and take the next. They don't plan routes round long walls or lakes.
2. **Coming back after giving up.** A target set aside as unreachable is tried again after 5 s. If it's still the closest and still unreachable, the enemy returns to the wall for another 3 s before giving up again. This is a slow cycle, not a frozen one.
3. **Same balance means same focus-fire.** The balance is deliberately unchanged, so a pack still all goes for the nearest target (the crowd max is the same as before). They now surround it instead of overlapping. Spreading them across targets was tried and removed, because it made raiders much weaker.
4. **Raider fights vary a lot between runs** in both modes. The comparison uses three rounds at a time and repeated runs.
5. **Defensive behaviour** is limited to the existing actions: holding a place in reach facing the target, and the raiders' existing guard stance. No new defensive moves were added.
6. **No stealth or senses:** detection is unchanged (distance only), as asked.
7. **Software rendering only:** all figures are from llvmpipe; there was no GPU to test on.
