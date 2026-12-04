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
| **Night** | 0.66 → 0.95 | 4 min 38 s | **Home and indoors.** It walks home (round anything in the way) and goes in at its door: the game's own "indoors" state, out of sight. In the morning it comes out at its own moment, onto the open tile beside its cottage nearest its own side. |

**Who decides:** the routine is `settler._routine()`. Main passes it the time of day and the village's places (`main._routine_places()`, worked out every 3 s along with the old wandering's spots).

### Night indoors: what it changes

In this game being indoors (`hidden`) means **out of sight and out of the wolves' reach**. This is the same state settlers used when they ran home from danger.

**With routines, settlers spend the night indoors**, at your request (review of the first version). It's a deliberate gameplay change: **at night wolves no longer find settlers outside**, so they go for you, your soldiers or no one.
- **A settler still out at nightfall** (on its way home) is in danger as before.
- **Danger still sends any settler running inside.**
- **With `?villagerRoutines=0`**, settlers wander all night and are hunted, as before.

**One fix this needed.** When a settler came out of its cottage, it was placed on the cottage's own tile, which can't be walked on, so every step was blocked. Before 10C this only happened after hiding from danger, and rarely mattered. With a night indoors every morning, nobody could leave the house. With routines, a settler coming out now steps onto the open tile beside its cottage nearest its own side (`_step_outside`). **With the switch off, it comes out as before.**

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
| Indoors for the night | The existing "indoors" state (`hidden`, `_set_hidden`), used before for hiding from danger |
| Standing together at the campfire or a cottage | A campfire or cottage that's already there, Idle animation, facing it |
| Hiding from danger | Unchanged, and still first |

**Not added:** jobs, professions, resources, quests, buildings, economy rules, animations, models, sounds or assets. Taxes, food and growth are untouched. A field grows and is harvested by exactly the same code.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/settler.gd` | `use_routines` (the switch); the day's parts (`MORNING_END`, `DAY_END`, `EVENING_END`, `NIGHT_END`); `period`, `_shift`, `_gather_angle`, `_fails`, `_home_route`. At night it goes indoors and stays in until its morning. `tick()` takes the time of day and the places (defaults keep the old call working). New: `_routine`, `_choose`, `period_at`, `_route_near`, `_step_outside`, `_arrive` and `_give_up`. **The old wandering and the flight home are unchanged** and run when the switch is off. |
| `game/scripts/main.gd` | The `?villagerRoutines=0` switch. `_tick_village` passes the time of day and `_village_places`, and builds `_routine_places()` (fields, stores, cottages, the gathering place, the fields' share of a working day). New: `ROUTINE_FIELD_FACTOR`. |
| `game/tools/village_shots.gd` *(new)* | The test tool (below). |
| `game/tools/smoke_test.gd` | A 10C check: the parts of the day, a settler indoors at night, and out again by day. |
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

| Part of the day | 10C: walking / standing / hoeing / indoors | Before: walking / standing / hoeing | 10C: from home / from the gathering place | Before |
|---|---|---|---|---|
| Morning | 0.15 / 0.24 / 0.55 / 0.06 | 0.21 / 0.18 / 0.61 | 46 / 56 px | 44 / 52 px |
| Day | 0.09 / 0.17 / **0.74** / 0.00 | 0.21 / 0.17 / 0.62 | 48 / 51 px | 47 / 49 px |
| Evening | 0.04 / **0.79** / 0.14 / 0.03 | 0.21 / 0.19 / 0.59 | 47 / **32 px** | 46 / 58 px |
| Night | 0.01 / 0.12 / 0.00 / **0.87** | 0.22 / 0.17 / 0.61 | **4 px** (home) / 49 px | 48 / 54 px |

- **Before:** every part of the day was the same.
- **With 10C:**
  - **the fields by day**;
  - **together at dusk** (32 px from the gathering place, against 58);
  - **indoors at night** (87 % of settler-time).
- **The rest at night:** two of these twelve settlers can't get home (see below), which accounts for the remaining 12 % standing.
- **Less purposeless walking:** settlers choose a new destination a few times a minute, against 11–13 before.

### The wheat (the economy)

The rules are **unchanged**: a hoed field grows twice as fast, and a ripe field a settler hoes is harvested into your chests. What changes is **when** settlers hoe. Before, they hoed 61 % of the time all day **and all night**. With 10C they hoe from dawn to dusk, and are indoors at night.

| | 10C | Before |
|---|---|---|
| 6 fields: hoeing per day (settler-seconds) | 5277 | 7055 |
| 6 fields: **wheat per day over 3 days** | **213.3** | **233.3** (−9 %) |
| 6 fields: wheat on day 1 | 230 | 240 |
| 2 fields: hoeing per day | 5124 | 4862 |
| 2 fields: **wheat on day 1** | **150** | **120** (+25 %) |

- **Field share tuned:** the working day's share of field walks is set from the village's own mix of places (`ROUTINE_FIELD_FACTOR`).
- **What remains:** mostly fields that ripen at night waiting for the morning to be harvested. The old wandering hoed and harvested them at night. With two fields, a working day spent mostly in the fields harvests them sooner.
- **One-day results vary:** the two-field figure is from one day, and an earlier one-day run gave 130 against 120.

### An unreachable place

A chest walled in with stone, over a working day (336 game seconds):

| | 10C | Before |
|---|---|---|
| Times a settler set out for it | **6** | 64 |
| Longest a settler spent on it before giving up | 1.9 s | 5.3 s |

**No settler got stuck.** Each gives a blocked place up after trying the way round once, and waits longer before its next choice each time it fails.

**Trapped settlers:** two of the twelve, placed by the test's setup inside an enclosure of cottages and walls, can't reach anything (their own cottage included) in either mode. They stand outside (10C) or try in vain (before), as before.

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
| 8 | 0.062 / 0.060 ms | 0.061 / 0.061 ms |
| 24 | 0.21 / 0.21 ms | 0.19 / 0.16 ms |
| 48 | 0.45 / 0.43 ms | 0.32 / 0.36 ms |

That's **up to about +0.1 ms a frame** for 48 settlers. The direct timings vary run to run by about this much: an earlier run measured 0.37 ms against 0.70 ms at 48 settlers, the other way round. A settler indoors at night does no work at all.

**Work per settler per frame:** a few comparisons for the part of the day, plus the existing walking. Choices are made only when a settler arrives or finishes standing (every 3–25 s each, staggered). Places are worked out every 3 s for the whole village, as the old spots were. A route search runs only when a walk is blocked, once. **No physics queries.**

All timings are from llvmpipe, a software renderer, not a GPU.

### Frames and plans

| What | Files (`perf/villager_routines/`) |
|---|---|
| **Top-down plan** of where every settler is at morning, day, evening and night, before (top) and after (bottom). Green: hoeing. Blue: otherwise. Grey line: to its own cottage. Orange ring: the gathering place. Settlers indoors are counted, not drawn: **all 12 at night** in this run. | `plan_four_times.png` |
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
| Smoke test, default | **383 of 383**, including the routine check (indoors at night, out again by day). |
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

1. **The wheat changes.** It's −9 % a day for the 6-field village over 3 days and +25 % for a 2-field village on one day. The rules are the same, but settlers now hoe by day only. The figures are measured; other villages will differ either way.
2. **Night is indoors, so wolves find no settlers outside at night.** This is a deliberate balance change, made at your request. Settlers still out at nightfall, and any caught out by danger, are at risk as before.
3. **The browser benchmark predates the indoors change.** It was measured with settlers outdoors at night. The change only removes work, since a settler indoors does nothing, so it wasn't re-run.
4. **No new animation:** "talking" at the evening gathering is standing together facing the middle, on the existing Idle.
5. **Short route search:** the way round obstacles reaches 14 tiles, as running home did. A place beyond a long wall is given up, not reached.
6. **Trapped settlers stay trapped:** a settler shut in by buildings can't reach anything, its cottage included, as before. Such a settler spends the night outside.
7. **The evening gathering needs a place:** it uses the village's campfire, or failing that its middle cottage. A village with no buildings has no routine places, and its settlers stand about.
8. **Software rendering only:** all figures are from llvmpipe; there was no GPU to test on.

## No unsupported gameplay systems

No new jobs, professions, resources, quests, buildings, economy rules, combat mechanics, animals, birds, wildlife, network messages or save fields were added. The routine only decides **when** and **where** settlers do what they already did.
