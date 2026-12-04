# Phase 10C: villager daily routines

**Branch:** `claude/ai-10c-villager-routines`
**Base commit:** `5ce011e` ("Merge pull request #73 from Albsoldier/claude/ai-10b-enemy-ai"), the head of `main` when the phase started.
- **10A and 10B:** both merged (#72, #73). Neither has anything for villagers: 10A is the soldiers' formations and 10B the enemies' AI. 10C reuses neither and duplicates neither.
- **Not touched:** Phase 7 and the rest of Phase 9.
- **No animals:** no animals, birds or wildlife were added.

**Comparison switch:** `?villagerRoutines=0` (or `--villagerRoutines=0` natively) brings back the settlers' behaviour exactly as before. Nothing else changes with it.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## What was already there (inspected, not assumed)

| | What the game had |
|---|---|
| **Villagers** | Settlers (`scripts/settler.gd`). They move into cottages when your chests hold food (two to a cottage). Each has a name, clothes (`look`), a cottage (`home`), health and a model (the adventurer with a straw hat on some). |
| **What they did** | **Wandered at random at every hour, day and night:** picked one of the village's places (fields counted twice, cottages, chests, the smokehouse), walked beside it in a straight line, stood a few seconds, and picked again. |
| **Hoeing** | Standing on a field, they hoed it. A hoed field grows twice as fast, and a ripe field they hoe is harvested into your chests. **This is the village's wheat economy.** |
| **Danger** | An enemy within 150 px sends them running home by a tile search round obstacles (`_route_home`), where they hide indoors (`hidden`: out of sight and out of reach) until it's gone. |
| **Each morning** | They eat from your chests and pay tax in gold (`main._village_dawn`). |
| **Clock** | `main.clock` over a 960 s day. Night falls from 0.58 to 0.68 of the day and lasts until 0.92–1.0. |
| **Saves** | Each settler is saved as one row: name, look, position, cottage and health. |
| **Animations** | Idle, Walk, Run, a slash used as the hoeing stroke, and Death. |
| **Multiplayer** | **None.** No peers, RPCs or synchronisation. |

---

## How schedules and activities work

### The day

Each settler's day is divided by the **game clock**, which is unchanged. The clock starts at dawn.

| Part of the day | Clock (fraction of the day) | Real time (of 16 min) | What settlers do |
|---|---|---|---|
| **Morning** | 0.95 → 0.06 (dawn) | 1 min 46 s | Out of the house. A quarter go to the stores (a chest or the smokehouse), one in ten to a neighbour's door, the rest straight to the fields. |
| **Day** | 0.06 → 0.58 | 8 min 19 s | **In the fields, hoeing**, in long stints (12–24 s at a time). Now and then a walk to the stores or a cottage. |
| **Evening** | 0.58 → 0.66 (dusk) | 1 min 17 s | **Together at the village's gathering place:** its campfire (the one nearest the middle of the village, within 160 px), or else the middle cottage. Each stands at its own place in a loose ring (20–30 px out), facing the middle, for 8–16 s at a time. One in seven visits a cottage instead. |
| **Night** | 0.66 → 0.95 | 4 min 38 s | **Home:** by its own door (16–22 px from the cottage), facing it, moving a step now and then (every 12–25 s). |

**Who decides:** the routine is `settler._routine()`. Main passes it the time of day and the village's places (`main._routine_places()`, worked out every 3 s along with the old wandering's spots).

### Why night is spent outdoors, not inside

In this game, being inside (`hidden`) makes a settler **invisible and out of the wolves' reach**. Sending everyone indoors at night would change who the wolves hunt at night: a combat and balance change.

So at night settlers stay **by their doors, outdoors**, and danger still sends them running inside exactly as before. That part of `tick()` runs first and is untouched.

### Not all at once

- **Each settler's own clock:** each has its own shift of up to ±2.5 % of the day (±24 s), worked out from its name. Settlers change activity at different moments, the same ones every day.
- **Finishing what it's doing:** when a part of the day changes, a settler on a field finishes its stint first. One walking somewhere else stops and waits a moment (0.5–2.5 s, its own) before turning to the new routine.
- **Its own place:** each has its own place in the evening ring, from its name.

### Deterministic

- **Same habits every day:** each settler's shift, its evening place and its sequence of choices come from its name and look, as the wandering's did.
- **Same part of the day after a reload:** the part of the day comes from the game clock.
- **Order within a part:** the exact order of places within a part of the day depends on how long each walk takes, as it did before.

### Getting there

- **Walking:** settlers walk as before (`_walk`: straight, sliding along walls).
- **Blocked:** if blocked, a settler looks for the way round **once**, using the same tile search it uses to run home (`_route_near`: a copy of `_route_home` that ends at any place, not only the cottage, within the same 14 tiles). It follows those tile centres. Running home from danger still uses `_route_home`, untouched.
- **Unreachable:** if there's no way, or the way is blocked too, it **gives that place up** and stands a while. The wait is longer each time it fails (1.5 s more per failure, up to 8 s), so it never rushes at the same blocked place over and over.
- **Rechecking:** no path is recomputed while a walk is going well.

---

## Which existing activities were reused

**Every activity is one settlers already did. None is new:**

| Activity | Existing mechanism reused |
|---|---|
| Walking to a village place (fields, cottages, chests, smokehouse) | The wandering's places and `_walk` |
| Standing about | The wandering's rests, Idle animation |
| Hoeing a field (and harvesting it when ripe) | `tending`, the hoeing stroke, and `main._tick_village`'s growth and harvest, **unchanged** |
| Going home | `home`, and the route search of `_route_home` (copied as `_route_near` so it can end at any place) |
| Standing together at the campfire or a cottage | A campfire or cottage that's already there, Idle animation, facing it |
| Hiding from danger | Unchanged, and still first |

**Not added:** jobs, professions, resources, quests, buildings, economy rules, animations, models, sounds or assets. Taxes, food and growth are untouched. A field grows and is harvested by exactly the same code.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/settler.gd` | `use_routines` (the switch); the day's parts (`MORNING_END`, `DAY_END`, `EVENING_END`, `NIGHT_END`); `period`, `_shift`, `_gather_angle`, `_fails`, `_home_route`. `tick()` takes the time of day and the places (defaults keep the old call working). New: `_routine`, `_choose`, `period_at`, `_route_near`, `_arrive` and `_give_up`. **The old wandering and the flight home are unchanged** and run when the switch is off. |
| `game/scripts/main.gd` | The `?villagerRoutines=0` switch. `_tick_village` passes the time of day and `_village_places`, and builds `_routine_places()` (fields, stores, cottages, the gathering place, the fields' share of a working day). New: `ROUTINE_FIELD_FACTOR`. |
| `game/tools/village_shots.gd` *(new)* | The test tool (below). |
| `game/tools/smoke_test.gd` | A 10C check: the parts of the day, and a settler by its own door at night, outdoors. |
| `perf/villager_routines/` | Frames, plans, results, smoke output and browser results. |

**No changes** to the save format, models, world generation, combat, buildings, resources, the backend or networking.

---

## How it was tested: `tools/village_shots.gd`

- **The village:** a built village (the benchmark's: 4 cottages, 6 fields, 2 chests, a smokehouse, a campfire, walls and gates, 46 structures in all) with **12 settlers**, two to a cottage.
- **A whole game day:** 960 s, run through the game's own `main._tick_village` in fixed 0.05 s steps, with no enemies about. The same run is made with `--villagerRoutines=0`.
- **What it measures:**
  - per part of the day, what share of settler-time went to walking, standing and hoeing;
  - how far settlers are from home and from the gathering place;
  - how often they choose a new destination;
  - **the wheat:** hoeing per day, and harvests per day, both over one day and over three days running;
  - **an unreachable place:** a chest walled in with stone;
  - **save and load:** a settler's saved row made into a settler again mid-evening;
  - **cost:** the village tick's time for 8, 24 and 48 settlers;
  - **frames:** at the four times of day, and a top-down plan of where everyone is.

---

## Results

All numbers are from `perf/villager_routines/results-routines.txt` (10C) and `results-routines0.txt` (before).

### The day, part by part (12 settlers, the village with 6 fields)

| Part of the day | 10C: walking / standing / hoeing | Before | 10C: from home / from the gathering place | Before |
|---|---|---|---|---|
| Morning | 0.17 / 0.35 / 0.48 | 0.21 / 0.18 / 0.61 | 46 / 56 px | 44 / 52 px |
| Day | 0.09 / 0.17 / **0.74** | 0.21 / 0.17 / 0.62 | 48 / 51 px | 47 / 49 px |
| Evening | 0.04 / **0.82** / 0.14 | 0.21 / 0.19 / 0.59 | 48 / **32 px** | 46 / 58 px |
| Night | 0.01 / **0.99** / 0.00 | 0.22 / 0.17 / 0.61 | **21 px** / 40 px | 48 / 54 px |

- **Before:** every part of the day was the same.
- **With 10C:** **the fields by day**, **together at dusk** (32 px from the gathering place, against 58), and **home at night** (21 px from their own cottage, against 48).
- **Less purposeless walking:** a new destination 2–4 times a minute per settler, against 11–13.

### The wheat (the economy)

The rules are **unchanged**: a hoed field grows twice as fast, and a ripe field a settler hoes is harvested into your chests. What changes is **when** settlers hoe. Before, they hoed 61 % of the time all day **and all night**. With 10C they hoe from dawn to dusk only.

| | 10C | Before |
|---|---|---|
| 6 fields: hoeing per day (settler-seconds) | 5203 | 7055 |
| 6 fields: **wheat per day over 3 days** | **216.7** | **233.3** (−7 %) |
| 6 fields: wheat on day 1 | 220 | 240 |
| 2 fields: hoeing per day | 4651 | 4862 |
| 2 fields: **wheat on day 1** | **130** | **120** (+8 %) |

- **Field share tuned:** the working day's share of field walks is set from the village's own mix of places (`ROUTINE_FIELD_FACTOR`, so a village with fewer fields isn't over-worked).
- **Tuning history:** a first version of the routine gave only **−40 %** hoeing, because its working day was too short. The day was reshaped into a farmer's day (dawn to dusk, long stints) and tuned against these measurements.
- **What remains, −7 % / +8 %:** mostly fields that ripen at night waiting for the morning to be harvested. The old wandering hoed and harvested them at night.

### An unreachable place

A chest walled in with stone, over a working day (336 game seconds):

| | 10C | Before |
|---|---|---|
| Times a settler set out for it | **7** | 64 |
| Longest a settler spent on it before giving up | 3.5 s | 5.3 s |

**No settler got stuck.** Each gives a blocked place up after trying the way round once, and waits longer before its next choice each time it fails.

**Trapped settlers:** two of the twelve, placed by the test's setup inside an enclosure of cottages and walls, can't reach anything in either mode. They stand (10C) or try in vain (before), as before.

### Save and load

| Test | Result |
|---|---|
| A settler saved mid-evening and made again from its row | The saved row has the same **7 fields** as before (name, look, position ×2, cottage ×2, health). The settler made from it is in the **same part of the day** (evening) and has the same cottage. |
| The smoke test's full save and reload | All pass in both modes: "a reload resumes the saved game", "settlers are still in the village after reload", buildings, army and so on. |

The routine **saves nothing**. It's worked out from the clock and the settler's name.

### Performance (the village tick, `main._tick_village`)

Best of 3 × 60 frames, settlers at work and at the evening gathering.

| Settlers | 10C (day / evening) | Before (day / evening) |
|---|---|---|
| 8 | 0.070 / 0.066 ms | 0.061 / 0.061 ms |
| 24 | 0.28 / 0.32 ms | 0.19 / 0.16 ms |
| 48 | 0.49 / 0.50 ms | 0.32 / 0.36 ms |

That's about **+0.1–0.17 ms a frame** for 24–48 settlers. An earlier run measured 0.37 ms against 0.70 ms at 48 settlers, the other way round, so the direct timings vary by about this much.

**Work per settler per frame:** a few comparisons for the part of the day, plus the existing walking. Choices are made only when a settler arrives or finishes standing (every 3–25 s each, staggered). Places are worked out every 3 s for the whole village, as the old spots were. A route search runs only when a walk is blocked, once. **No physics queries.**

All timings are from llvmpipe, a software renderer, not a GPU.

### Frames and plans

| What | Files (`perf/villager_routines/`) |
|---|---|
| **Top-down plan** of where every settler is at morning, day, evening and night, before (top) and after (bottom). Green: hoeing. Blue: otherwise. Grey line: to its own cottage. Orange ring: the gathering place. | `plan_four_times.png` |
| In-game frames at the four times of day, before over after | `compare_four_times.jpg` (morning, day, evening and night, left to right; before on top), `before_/after_four_times.jpg`. **These are hard to read:** at the game's camera the tower and cottage roofs hide much of the village, and the night is dark. **The plan above shows the routine far more clearly.** |

---

## Browser benchmark

Chromium, WebGL 2 over ANGLE on llvmpipe, **a software renderer, not a GPU**. The exported web build ran `?bench=1`, two runs in each mode in alternating order (10C, off, off, 10C). The "village" scene is the benchmark's built village with **its settlers living their day** (`perf/villager_routines/web-bench-*.json`).

| Scene | 10C: frame ms avg (two runs) | `?villagerRoutines=0` (two runs) | Video memory (both modes) |
|---|---|---|---|
| village | 799, 1012 | 879, 1070 | 58.4 MB |
| village_10_soldiers | 798, 840 | 771, 803 | 64.6 MB |
| village_30_soldiers | 899, 949 | 894, 1043 | 70.3 MB |
| night_village_30_soldiers | 983, 1001 | 999, 1052 | 70.5 MB |
| empty_area | 862, 900 | 796, 793 | 50.1 MB |
| forest | 1079, 1392 | 1275, 1122 | 49.8 MB |
| area_transitions | 946, 968 | 992, 1028 | 59.2 / 59.6 MB |

- **The village scene:** 906 against 975 ms on average. Faster with 10C, but within the spread between two runs of the same mode (forest: 1079 and 1392 ms). **Video memory is identical.**
- **Load time:** 20.9 and 21.3 s against 19.3 and 19.5 s. 10C runs nothing at load; its scripts add about 6 KB. 10B's browser run showed the same pattern (21.2 and 19.6 s against 18.7 and 18.2 s). The difference is reported as measured, **not explained**.
- **Download:** `index.pck` gzipped is 9,251,133 B, about +6 KB against 10B's build (scripts only).

**Browser smoke** (`perf/run_combat_test.cjs`, both modes):
- the game starts, bakes its clips and plays (`browser-routines*-*.jpg`);
- the only console error in both modes is the 404 for CI's `wasm-gz.js` loader, which the local test server doesn't serve (as in 9B–10B).

A new game has no village, so the routines themselves were exercised natively and in the benchmark's village.

---

## Multiplayer

**The game has no real-time multiplayer:** no peers, no RPCs, nothing synchronised. **The authoritative source for every settler's routine is the one running game**, so no villager AI runs twice and nothing can conflict. No network messages, protocol or traffic changed.

**If multiplayer is added later:** the routine is a function of the shared game clock and each settler's name. Any peer could reproduce the part of the day, but its choices should run on the one that owns the world, as everything else here does.

**No multiplayer test was possible.**

---

## Test results

| Test | Result |
|---|---|
| Smoke test, default | **383 of 383**, including the new routine check. |
| Smoke test, `--villagerRoutines=0` | **382 of 382** (the 10C check is skipped). |
| Morning, day, evening and night routines | The day's measurements and the plan (above). |
| Moving between existing places | Above. |
| Unavailable destinations | The walled-in chest (above). |
| Crowded settlement | 12 settlers in the test village. The cost was also measured with 24 and 48. |
| Different activities at once | The plan and the part-by-part shares. |
| Save and load | Above, and the smoke test's reload. |
| Multiplayer | Not applicable: the game has none. |
| Browser / WebGL 2 | Below. |

---

## Known limitations

1. **The wheat changes a little.** It's −7 % a day for the 6-field village over 3 days and +8 % for a 2-field village on one day. The rules are the same, but settlers now hoe by day only. The figures are measured; other villages will differ a little either way.
2. **Night is outdoors.** Going indoors would make settlers invisible to wolves, a balance change, so they stand by their doors. Danger still sends them inside, as before.
3. **No new animation:** "talking" at the evening gathering is standing together facing the middle, on the existing Idle.
4. **Short route search:** the way round obstacles reaches 14 tiles, as running home did. A place beyond a long wall is given up, not reached.
5. **Trapped settlers stay trapped:** a settler shut in by buildings can't reach anything, as before.
6. **The evening gathering needs a place:** it uses the village's campfire, or failing that its middle cottage. A village with no buildings has no routine places, and its settlers stand about.
7. **Software rendering only:** all figures are from llvmpipe; there was no GPU to test on.

## No unsupported gameplay systems

No new jobs, professions, resources, quests, buildings, economy rules, combat mechanics, animals, birds, wildlife, network messages or save fields were added. The routine only decides **when** and **where** settlers do what they already did.
