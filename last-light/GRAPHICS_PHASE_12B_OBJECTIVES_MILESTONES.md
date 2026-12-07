# Phase 12B: objectives and milestones

**Branch:** `claude/objectives-12b`, from `main` at `3235cca` ("Merge pull request #77 from Albsoldier/claude/progression-12a").
**Working tree:** clean at the start; nothing overwritten.

**Comparison switch:** `?objectives=0` (or `--objectives=0` natively) turns off everything this phase adds:
- nothing is tracked;
- no Journal tab, J key or pause-menu entry;
- no rewards.

A save's objectives are **written back exactly as they were loaded**, so turning the switch off and on loses nothing.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## 1. What was there (inspected, not assumed)

| | Found |
|---|---|
| **Objectives, quests, tutorials, achievements** | **None.** The only guidance was the help panel (H) and toasts. |
| **Phase 12A** | **Integrated** (#77, `3235cca`). Experience, levels and skills (`progression.gd`) with one-off reward keys (`award(…, first_key)`), the character screen's Progression tab, and the Worker's progression checks. **12B uses these; it adds no second experience system.** |
| **Gameplay events** | All the places 12A pays experience: gathering (`_interact`), fields, your own kills (`_kill_wolf`), crafting by hand, at stations and gear (`_craft`, `_make`, `_make_gear`), buildings past the 60 s undo window (`_tick_progression`), places (`_update_pois`), camps (`_tick_camps`), dawn (`_advance_clock`). Also recruits (`_recruit`), settlers (`_spawn_settler`) and boats (`_build_boat`). |
| **Content to aim at** | 17 buildings, 8 station recipes, campfire and torch, gear in 5 spear, 3 sword and armour tiers. Places: 2 lighthouses, 4 shipwrecks, 6 ruins, 4 caves, 4 shrines, 6 camps, plus islet hoards. Enemies: grey, timber and dire wolves, raiders, raider chiefs. Army up to 100; settlers in cottages. |
| **Menus** | The K character screen (8C, with 12A's Progression tab) and the pause menu (8E). |
| **Saves** | One JSON document, local and cloud (`PUT /api/save`). A death rewrites only `"player"`. |
| **Multiplayer** | **No real-time multiplayer.** Players share only traces (graves, notes, stashes) through the Worker. |

---

## 2. Design

**Logic** (`scripts/objectives.gd`): pure rules and state, no nodes.
- **Main objectives** are a path: one open at a time, the next opening when it's done.
- **Optional objectives** are all open from the start and independent.
- **Milestones** are tiers of lifetime statistics.

**Requirements** come in two sorts, and an objective with several finishes only when all are met:
- **counted** (from events while the objective is open): *gather 20 wood*, *defeat 5 wolves*;
- **state** (read from the game): *have a workbench*, *3 soldiers*, *find a lighthouse*.

**Tracking is event-driven.** Main.gd calls `_obj_event(type, key, amount)` at the existing hook points (beside 12A's experience calls), and `_obj_refresh()` when state changes. **Nothing runs per frame.** The only timer is 12A's once-a-second check for buildings waiting out their undo window.

**Rewards:**
- **12A experience** under a new one-off source, "objectives", plus a few of the game's own items for some main objectives;
- **claimed in the Journal**, never twice;
- **no new currency or resource.**

**The Journal:** a third tab in the character screen, opened directly with **J** or from the **pause menu**.

---

## 3. Objectives implemented

### Main path (in order)

| # | Objective | Requirements | Reward |
|---|---|---|---|
| 1 | **First Light** | Gather 20 wood; gather 10 stone | 30 XP |
| 2 | **Against the Dark** | Build a campfire (C); light a torch (R) | 30 XP, 6 berries |
| 3 | **A Place to Work** | Build a workbench; make an axe | 40 XP, 1 healing salve |
| 4 | **Shelter** | Pitch a tent; build 4 walls (wooden or stone) | 50 XP |
| 5 | **Know the Island** | Discover 3 places | 60 XP, 2 smoked meat |
| 6 | **Iron and Fire** | Build a forge; forge an iron spear or iron sword | 80 XP |
| 7 | **Hold the Line** | Build a barracks; 3 soldiers in your army | 80 XP, 4 iron |
| 8 | **Raider Hunt** | Clear a raider camp | 100 XP |
| 9 | **A Village** | Build a cottage; build a farm field; 2 settlers | 100 XP |
| 10 | **The Long Night** | Reach day 10 | 150 XP, 2 gold |

The whole path pays 720 XP. That's about level 4–5 on 12A's curve (1,096 XP to reach level 5), alongside what the play itself earns.

### Optional (any order, or not at all)

| Objective | Requirements | Reward |
|---|---|---|
| **Wolf Hunter** | Defeat 5 wolves with your own weapon | 40 XP |
| **Forager** | Pick 30 berries | 25 XP |
| **Deep Seams** | Mine 20 iron ore | 40 XP |
| **Smoke and Salt** | Build a smokehouse; smoke meat | 30 XP |
| **Keeper's Light** | Find a lighthouse | 40 XP |
| **Pilgrim** | Find 2 shrines | 40 XP |
| **Seafarer** | Build a dock; build a boat | 50 XP |
| **Watchtower** | Build an archer tower; build 2 torch posts | 50 XP |
| **Gold Seeker** | Mine 5 gold | 50 XP |
| **Chieftain's Fall** | Defeat a raider chief yourself | 60 XP |
| **Harvest Home** | Reap 3 ripe fields yourself | 30 XP |

**Every requirement is an existing mechanic, and no objective needs a mechanic that doesn't exist.** Gathered amounts count what you actually got: one axe chop gives 20 wood, skill bonuses included.

---

## 4. Milestones

Lifetime statistics carry across sessions and lives. **Counted** stats come from events; **best** stats are the highest the game's state has reached.

| Milestone | Category | Statistic | Tiers | XP per tier |
|---|---|---|---|---|
| Woodsman | Gathering | wood gathered (counted) | 100 · 500 · 2,000 · 10,000 | 20 · 50 · 100 · 200 |
| Stonecutter | Gathering | stone, ore and gold mined (counted) | 100 · 500 · 2,000 · 10,000 | 20 · 50 · 100 · 200 |
| Builder | Construction | buildings raised past the undo window (counted) | 5 · 20 · 50 · 120 | 20 · 50 · 100 · 200 |
| Explorer | Exploration | places discovered (best) | 3 · 10 · 20 · 30 | 20 · 60 · 120 · 250 |
| Slayer | Combat | enemies defeated yourself (counted) | 10 · 50 · 200 · 500 | 20 · 50 · 100 · 200 |
| Camp Breaker | Combat | raider camps cleared (best) | 1 · 3 · 6 | 40 · 100 · 200 |
| Survivor | Survival | nights lived through (counted, at each dawn) | 3 · 10 · 30 · 100 | 20 · 60 · 120 · 250 |
| Founder | Settlement | settlers at once (best) | 2 · 6 · 12 · 20 | 30 · 80 · 150 · 250 |
| Warlord | Settlement | soldiers at once (best) | 5 · 15 · 30 · 60 | 30 · 80 · 150 · 250 |

There are **35 tiers** in all; the top tiers are long-term goals.

---

## 5. Tracking architecture

**Events** (main.gd → `objectives.event`): `gather` (item, amount), `craft` (recipe id), `kill` (enemy kind), `harvest`, `dawn`, plus `building_raised()`.

**State changes** (→ `refresh()`) re-read the game:
- **buildings:** counted only once past the undo window, so build-and-undo can't complete anything;
- **tools and gear tiers;**
- **places:** all, or by type;
- **camps cleared, army, settlers, boats, the day.**

Each refresh is a few dozen comparisons, and it runs only when something happens.

**Safety:**
- **Bad events change nothing:** unknown types, zero, negative or oversized amounts (over 1,000).
- **Counts only add up while an objective is open,** and stop at their target.
- **A finished objective stays finished** and stops counting.
- **Refreshing twice changes nothing.**
- **Every hook fires once per action,** so progress can't be counted twice.

**Old saves:** progress starts at the path's beginning. The milestones that can be read from the save start from what's there:
- places, camps, settlers, army;
- buildings standing;
- nights, taken as the day number minus one.

Objectives already met by state complete quietly on load.

---

## 6. Rewards and 12A integration

- **Experience:** `Progression.award("objectives", xp, day, "obj:<id>")`, or `"ms:<id>:<tier>"` for a milestone tier.
  - "objectives" is a **new source in 12A's list** (game and Worker), uncapped because every reward is one-off.
  - It shows on the Progression page's "Experience today".
- **Items:** existing items only (berries, salve, smoked meat, iron, gold).
- **Claiming:** a **Claim reward** button on the Journal's card, so the player chooses when.
- **Refused claims change nothing.** A claim is refused when:
  - the objective isn't done;
  - it was already claimed;
  - it's unknown or the request is malformed;
  - a milestone tier isn't reached;
  - **progression is off** (`?progression=0`); the reward then waits instead of being lost.
- **Two records guard against paying twice:**
  - the Journal's own claim list;
  - 12A's one-off keys.

  Even if the Journal's record of a claim is lost, a second claim pays nothing, items included (tested).

---

## 7. The Journal

**Where:**
- **J**, or the **Journal tab** in the character screen (K): Character · Progression · **Journal (n)**, where n is rewards waiting;
- the **pause menu** ("Journal · J · objectives and milestones · n rewards to claim");
- **J or Esc closes it**, and J from another tab turns to it.

**Layout** (the same frame, fonts and parchment card as 8C and 12A):

| Area | Content |
|---|---|
| **Left: Main path** | The ten main objectives in order, with "n of 10". Each shows: done (check), reward waiting (gold star), in progress (percent, each requirement's count, a bar) or not yet open. |
| **Middle** | Two tabs. **Optional (done/total):** rewards waiting first, then in progress, then done; each with its counts and XP. **Milestones (tiers reached/35):** each with tier pips, a bar to the next tier, the statistic and the next threshold, and a star if a tier waits. |
| **Right: the chosen entry's card** | **Objective:** main n of 10 or optional, status, description, each requirement with its count, a check or box, and a bar, the reward (XP and items), and Claim reward (or why not). **Milestone:** the statistic so far, each tier with its threshold and XP (claimed, reached or not yet), and Claim. |

**Notifications:**
- "Objective complete: … Claim your reward in the Journal (J)", with the discovery sound;
- "New objective: …" with its description when the path moves on.

**Fit:** desktop and small screens as in 12A (`_fit_character`).

**Screenshots** (`perf/objectives/shots/`): four states at seven window sizes. File names are `<state>_<view>_<w>x<h>.jpg`.

**The four states:**
- `fresh`: a new game;
- `early`: First Light done, its reward waiting;
- `mid`: five main objectives done, the Milestones list showing;
- `late`: nine done, a reward waiting.

**Key images:**
- `early_journal_1280x720.jpg`: a finished objective's card with **Claim reward**; optional counts under way;
- `mid_journal_1280x720.jpg`: **milestones**, tiers and bars, stars where a tier waits;
- `late_journal_1280x720.jpg`: a multi-requirement objective done;
- `early_character_1280x720.jpg`: the three tabs;
- `late_journal_844x390.jpg`: a landscape phone.

**Browser screenshots:**
- `browser-new-journal.jpg` and `browser-new-milestones.jpg`: J in the browser;
- `browser-old-journal.jpg`: `?objectives=0`, where J opens nothing.

**Layout check** (`layout.txt`): fully on screen in **all 29 shots**. Text sizes per window are as in 12A:

| Window | 12 pt text on screen |
|---|---|
| 1280×720 | 12 px |
| 1024×768 | 9.6 px |
| 844×390 (phone, landscape) | 8.2 px (filled) |
| 768×1024 (tablet, upright) | 9.3 px (filled) |
| 390×844 (phone, upright) | 4.7 px |

---

## 8. Saves and backend

**In the save:**
- `"objectives"` sits **beside** `"player"`: `{v, progress, done, claimed, stats, ms}`;
- **a death keeps it**;
- the save version stays 1, because the field is optional.

**Loading (`Objectives.from_dict`)** repairs the data and never trusts it:
- unknown ids are dropped;
- main objectives count as done only in path order;
- a claim needs its objective done;
- counts are clamped to their requirement;
- statistics are clamped to 0–100,000,000;
- a milestone's claimed tiers can't pass the tiers reached;
- wrong types become defaults;
- **missing** (a save from before 12B): the defaults of section 5.

**With `?objectives=0`:** the loaded objectives are written back byte for byte.

**Worker (`server/`):**
- **New `src/objectives.js`:** `PUT /api/save` refuses (**400 `bad_objectives`**) objectives no honest game could hold:
  - unknown ids;
  - main objectives out of path order;
  - a claim without its objective done;
  - bad counts or statistics;
  - a milestone tier claimed beyond its statistic;
  - **experience paid for a reward** (an `obj:` or `ms:` one-off key in the save's progression) **that the objectives don't show as claimed**.
- **Accepted as before:** saves without objectives.
- **No schema change, no new endpoint, no extra requests, no secrets.** Objectives travel in the existing save document.
- **`test/objectives.test.js`** reads `game/scripts/objectives.gd` and checks the Worker's ids, path order and milestone tiers match, so they can't drift apart.

**Honest limit (as in 12A):** saves are written by the browser. The server refuses impossible states, but not a self-consistent edit of one's own single-player save.

---

## 9. Multiplayer

- **No real-time multiplayer exists.**
- **Attribution:** each player's objectives live in their own save, under their own player id on the Worker, and only their own actions count. Kills by your soldiers, towers and traps don't count towards "yourself" objectives, as in 12A.
- **No progress is shared or duplicated between players.** Traces are unchanged.
- **No network protocol change.**

---

## 10. Performance

**Cost by design:**
- **No per-frame work:** objectives react to events.
- **Each event** adds to at most a few counters.
- **Each state change** re-reads a few dozen values (buildings counted by kind, places, army, settlers).
- **Save data:** a few hundred bytes of JSON.
- **No extra network requests:** it rides in the existing save.

### Native (Compatibility renderer on llvmpipe, a **software** renderer; not a GPU measurement)

`tools/objectives_shots.gd --measure-only`, 1280×720, late state (`perf_measure_on_off.txt`):

| | 12B | `?objectives=0` |
|---|---|---|
| Draw calls, screen closed | 553 | 553 |
| Draw calls, Character page | 594 | 594 |
| Draw calls, **Journal** | **616** | — |
| Redraws in 20 frames while open | **0** | 0 |

- **The Journal costs 22 draw calls more than the Character page,** and nothing when closed.
- **It's drawn only when something changes.**
- **Frame times** on this software renderer (438–542 ms) swing by more than any difference between modes, so they're not compared.

### Browser (Chromium, WebGL 2 over ANGLE on **llvmpipe, a software renderer, not a GPU**)

`?bench=1&perf=1`, two runs per mode, in the order 12B, off, off, 12B (`web-bench-objectives-*.json`):

| Scene | 12B: frame ms avg (two runs) | `?objectives=0` (two runs) | Video memory |
|---|---|---|---|
| empty_area | 615, 698 | 610, 619 | 50.1 MB |
| forest | 1062, 910 | 1037, 1047 | 49.8 MB |
| village | 609, 630 | 602, 672 | 58.4 MB |
| village_10_soldiers | 595, 678 | 647, 615 | 64.6 MB |
| village_30_soldiers | 721, 738 | 699, 678 | 70.3 MB |
| night_village_30_soldiers | 829, 770 | 818, 756 | 70.5 MB |
| area_transitions | 778, 785 | 812, 767 | 59.4–60.0 MB |

- **Frame times:** every scene is within run-to-run spread; the two modes overlap in each.
- **Video memory:** identical.
- **Download:** `index.pck` gzipped is 9,320,117 B, **+29 KB** against 12A's build (scripts).
- **Load time:** 15.0 and 15.0 s with 12B, against 14.7 and 14.5 s off, both on the same build.

---

## 11. Test results

All of these were run, and the results are in `perf/objectives/`.

| Test | Result |
|---|---|
| **`tools/objectives_test.gd`** (through the game's own code paths) | **38 of 38 pass** (`objectives_test.txt`) |
| **`tools/objectives_test.gd -- --objectives=0`** | **5 of 5 pass**: nothing tracked, no Journal, no claims, no pause entry, and saved objectives written back byte for byte (`objectives_test_off.txt`) |
| **12A's `progression_test.gd`** (regression) | **61 of 61 pass** (`progression_test_12a_regression.txt`) |
| **Smoke test, default** | **387 of 387**, including the new 12B check (`smoke_on.txt`) |
| **Smoke test, `--objectives=0`** | **387 of 387** (`smoke_objectives0.txt`) |
| **Smoke test, `--progression=0`** | **387 of 387**: objectives tracked, the experience reward waits (`smoke_progression0.txt`) |
| **Smoke test, `--characterUI=0`** | **387 of 387** (`smoke_charui0.txt`) |
| **Server tests** (`npm test`) | **25 of 25**: 21 earlier, 4 new (`server_tests.txt`) |
| **Browser** (WebGL 2 on llvmpipe), both modes | J opens the Journal, and the Milestones tab and a milestone respond to clicks. Desktop, landscape-phone and upright-tablet sizes render. J closes it. With `?objectives=0`, J opens nothing. The only console error is the usual 404 for CI's `wasm-gz.js`. |

**What `objectives_test.gd` covers:**
- **Main progression:**
  - the path opens in order;
  - **one axe chop counts its 20 wood** (First Light 20/20, Woodsman +20);
  - **a multi-requirement objective waits for all of them;**
  - finishing opens the next (First Light, then Against the Dark);
  - a campfire, then a torch, complete Against the Dark;
  - **a workbench counts only once it stands past the undo time;**
  - **a tent taken back within it doesn't count.**
- **Optional and independent:**
  - **your own kills count** (Wolf Hunter 2/5, Slayer +2), **your soldiers' don't**;
  - berries count;
  - the main path is unaffected;
  - **finding a lighthouse** completes Keeper's Light (a state requirement by place type).
- **Milestones:** nights at dawn, buildings raised.
- **Event safety:**
  - negative, zero, oversized and unknown events, and refreshing twice, change nothing;
  - a finished objective stops counting.
- **Claims:**
  - **XP and items paid** (+30 XP, 6 berries);
  - **a second claim refused,** with no XP or items;
  - not-done, unknown and malformed requests (7 kinds) refused;
  - a claim from the screen's action;
  - **with the Journal's claim record erased, 12A's key still blocks a second payment;**
  - **with progression off, the claim waits;**
  - **a milestone tier claimed once,** the next only when reached;
  - **Claim on the Journal card** (a pointer click).
- **Saves:**
  - written and restored exactly;
  - **a save from before 12B:** the path at the start; places, buildings and nights read from the save;
  - **8 kinds of tampered save repaired;**
  - **a death keeps the Journal.**

**Not tested:**
- **Multiplayer:** there is none.
- **A real touch device.**
- **Long play sessions:** every objective has been met through its code path, but not by hours of real play.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/objectives.gd` | **New.** Objectives, milestones, events, state checks, claims, save and repair |
| `game/scripts/main.gd` | `?objectives`; events and refreshes at the existing hooks; `_obj_state`; `_claim_reward` (through 12A); `_journal_model`; save and load of `"objectives"`; J; the pause-menu entry; the controls list |
| `game/scripts/hud_character.gd` | The Journal page (path, optional, milestones, card, Claim); three tabs; 12A's "Experience today" spacing for the new source |
| `game/scripts/hud.gd` | `show_character(…, page)`; J opens, turns to or closes the Journal |
| `game/scripts/progression.gd` | One line: the "objectives" experience source |
| `game/tools/objectives_test.gd` | **New.** Behaviour test through the game's code paths |
| `game/tools/objectives_shots.gd` | **New.** Screenshots, layout and performance |
| `game/tools/smoke_test.gd` | 12B check in each mode |
| `server/src/objectives.js` | **New.** Cloud-save objective rules |
| `server/src/progression.js` | The "objectives" source |
| `server/src/app.js` | `PUT /api/save` checks objectives |
| `server/test/objectives.test.js` | **New.** Rule agreement, accepted and refused cases, the endpoint |
| `perf/run_journal_test.cjs` | **New.** Browser test |
| `perf/objectives/` | **New.** Screenshots and results |

---

## Known limitations

**Security:**
- **Saves are written by the browser.** The server refuses impossible objectives and rewards, but not a self-consistent edit of one's own save (as in 12A).

**Old saves:**
- **Partial statistics:** wood, stone and kills from before 12B are unknown, so they start at 0. Nights start from the day number, buildings from what stands, places, camps, settlers and army from the save.
- **The path starts at First Light for everyone,** even a long-time player with a village. Its early steps are quick (a chop and a pick strike), and later objectives met by what you have complete as soon as the path reaches them.

**The Journal:**
- **No on-screen tracker:** progress appears in the Journal, plus toasts when an objective completes or opens. A HUD tracker was left out to avoid redesigning the HUD.
- **Requirement counting is per objective, while it's open.** Wood gathered before First Light opens doesn't count for it; it's the first objective, so this doesn't arise in practice.
- **Objectives are fixed and authored.** There are no random or repeatable ones, and finished objectives don't reset.
- **With `?characterUI=0` (8C off), there's no Journal.** Objectives still track, and rewards wait.
- **Rewards need 12A progression on.** Off, they wait rather than pay, by design.

**Interface and devices:**
- **Upright phones:** the whole HUD, this screen included, is too small to read (as in 12A).
- **No real touch device tested.**

**Not done:**
- **No GPU measurement:** only llvmpipe is available.
- **No real-time multiplayer exists** to test.
