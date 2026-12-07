# Phase 12C: quests and missions

**Branch:** `claude/quests-12c`, from `main` at `d7df6cb` ("Merge pull request #78 from Albsoldier/claude/objectives-12b").
**Working tree:** clean at the start; nothing overwritten.

**Comparison switch:** `?quests=0` (or `--quests=0` natively) turns off everything this phase adds:
- no quests, givers, map markers, Quest log, L key or pause-menu entry;
- the village panel and shrines behave as before.

A save's quests are **written back exactly as they were loaded**.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## 1. What was there (inspected, not assumed)

| | Found |
|---|---|
| **Phase 12A** (experience, levels, skills) | **Integrated** (#77). Quest rewards are its experience, through one-off keys. |
| **Phase 12B** (objectives, milestones, Journal) | **Integrated** (#78). Quests are **built on it**: the same requirement format, the same events (`_obj_event`, `_obj_refresh`), the same state reads (`_obj_state`), the same claim function (`_claim_reward`). **No second tracking or reward system.** |
| **NPCs** | **Settlers** (named villagers) and **soldiers**. Settlers have no direct "talk": E at a cottage opens the **village panel**, which lists them. Its action callback, `_on_village_action`, **existed but did nothing**: the integration point used here. Soldiers have the barracks and soldier panels (orders only). |
| **Dialogue** | **No dialogue system.** There's a dialog box (`hud.open_dialog`: title, text, buttons, callback) used by places, shrines, notes and graves. Quests use it to offer requests (Accept / Not now). **No dialogue trees were invented.** |
| **Places** | 2 lighthouses, 4 shipwrecks, 6 ruins, 4 caves, 4 shrines, 6 camps, and hoards on the islets (`world.pois`, the same for every visit), plus raider camps (`camps`). Searching a place is E (`_use_poi`); discovering is coming near (`_update_pois`, every 0.5 s). |
| **Map** | The minimap and the island map (M) draw markers that main.gd lists (`_map_markers`) each time they redraw. |
| **Saves** | One JSON document, local and cloud (`PUT /api/save`). A death rewrites only `"player"`. |
| **Multiplayer** | **No real-time multiplayer.** Players share only traces through the Worker. |

---

## 2. Quest architecture

**`scripts/quests.gd`:** pure rules and state, no nodes, built on `objectives.gd`.
- **Stages:** a quest is a list of stages, each a set of requirements. **Only the current stage counts.** The next opens when it's done, and a stage whose requirements are already met passes at once. **Stages can't complete out of order:** a search before you've reached the place counts for nothing (tested).
- **Requirements:** 12B's (gather, craft, kill, harvest, dawn; building, tool, gear, places, camps, army, settlers, boat, day), plus five of its own, each an existing action:
  - **reach** a place: as you come near it, checked by the existing place check, only for the places a quest is waiting on;
  - **search** it: E there, through the existing `_use_poi`;
  - **clear** a particular raider camp: the existing camp check;
  - **deliver** items, or **report**, to the settler who asked: in the village panel.
- **Real places:** a quest's place is the **nearest of its kind** (ruins, shipwreck, lighthouse, cave, another shrine) to your home, or to the settler or shrine that asked. Its camp is the main island's nearest camp raiders hold. Both are chosen when the quest starts and **kept in the save**.
- **Givers:**
  - **the story:** main quests start on their own, one chapter after another;
  - **settlers:** the village panel's **Ask**;
  - **shrines:** "Ask for guidance" in a shrine's daily blessing dialog.
- **Outcomes:**
  - **done:** the reward is claimed in the Quest log;
  - **abandoned:** side quests only; back to be asked again, progress lost;
  - **failed:** a request whose settler was **killed** before you returned. It's recorded and can be asked again.
- **Limits:** at most **3 side quests** at once; one request per settler at a time.
- **Event-driven:** nothing per frame. Quests hear 12B's events and three place events.

---

## 3. Quests implemented

### Main story: three chapters, each multi-stage

| Chapter | Stages | Reward |
|---|---|---|
| **1. Ashes of the Watch** (the nearest ruins) | Travel to it → search it (E) → keep a watch at home: **2 torch posts and 4 walls** standing | 80 XP, 2 iron |
| **2. Wreckers' Tide** (the nearest shipwreck, and the nearest raider camp) | Travel to it → search the wreck → **clear the camp** → build a dock | 120 XP, 1 steel |
| **3. The Last Light** (the nearest lighthouse) | Travel to it → climb it (E) → defeat 6 wolves or raiders → hold until dawn | 200 XP, 3 gold |

The story starts when a game starts, new or loaded. A save from before 12C begins at chapter 1.

### Side quests

**Asked by settlers** (village panel → Ask → the dialog's Accept):

| Quest | Stages | Reward |
|---|---|---|
| **Firewood for the Hearth** | Gather 40 wood → hand it over | 40 XP, 2 bread |
| **A Hunter's Due** | Defeat 3 wolves yourself → hand over 4 raw meat | 50 XP, 1 hide |
| **Stone for the Walls** | Gather 30 stone → hand it over | 40 XP, 1 salve |
| **Iron for Tools** | Mine 10 iron ore → hand it over | 60 XP, 1 steel |
| **A Share of the Harvest** | Reap 2 fields → hand over 6 wheat | 40 XP, 2 smoked meat |
| **Lost Cargo** (nearest wreck) | Travel to it → search it → report back | 50 XP |
| **Echoes in the Dark** (nearest cave) | Travel to it → search it → report back | 50 XP, 1 salve |

**Asked at a shrine** (its daily blessing dialog → Ask for guidance):

| Quest | Stages | Reward |
|---|---|---|
| **The Pilgrim's Road** (another shrine) | Walk to it → pray there (E) | 50 XP |

**Each settler asks for different things first:** the order is fixed by their name. **Hand-overs take the items.** They're refused, with nothing taken, if you have too few or it isn't the person who asked.

---

## 4. NPC interaction changes

**Village panel** (E at a cottage), in each settler's row (8D's panel, which already supported row buttons):
- **Ask:** they have a request. It opens the **existing dialog** with the request in their words, the stages and the reward: Accept / Not now.
- **Hand over:** their request is at its delivery stage. The row says what's asked and how many you have, and the button is disabled if you have too few.
- **Report:** you've found what they asked about.
- **"waiting: <quest>":** under way, nothing to hand over yet.

**Shrine dialog** (its once-a-day blessing): **Ask for guidance** sits beside Close while the pilgrimage can be taken. The "quiet shrine" toast on a second visit is unchanged.

**Notices:** "Quest accepted", "Quest: … Next: …", "Quest complete: … Claim your reward in the Quest log (L)", "Quest failed: … won't see it done", "New quest: …".

**No new NPCs, models, animations or dialogue system.**

---

## 5. The Quest log

**Where:**
- **L**, or the **Quests tab** of the character screen: Character · Progression · Journal · **Quests (n)**, where n is rewards waiting;
- the **pause menu** ("Quest log · L · <current chapter>");
- **L or Esc closes it.**

**Left column:**
- **Main story:** chapters done or under way ("Stage 2 of 4"), and "n more chapters to come".
- **Side quests (n of 3):** under way, or done with a reward waiting. If there are none, a hint: "Ask your settlers (E at a cottage) or a shrine."
- **Elsewhere:** counts of quests to be asked for, **completed** and **failed**, each opening an example.
- **Markers:** a gold ring marks the quests shown on the map; a star marks a reward waiting.

**The card (right):**
- chapter n of 3 or side quest, status, who asked, the description;
- **every stage**: done (check), current (filled box) with each requirement's count and bar, or pending (empty box);
- "Marked on your map (M)" when the quest is marked;
- a failed count, if any;
- the reward (XP and items);
- **Claim reward** (done), **Show on map** (a side quest not shown), **Abandon…** then **Abandon it / Keep it** (side quests).

**Fit:** desktop and small screens as 12A/12B (`_fit_character`).

**Screenshots** (`perf/quests/shots/`): three states at seven window sizes. File names are `<state>_log_<w>x<h>.jpg`.

**The three states:**
- `fresh`: chapter 1 begun;
- `mid`: chapter 2 at "clear the camp", Firewood at its hand-over and tracked, a cave quest under way, Lost Cargo done, a hunt failed;
- `late`: chapter 3 under way.

**Key images:**
- `mid_log_1280x720.jpg`: a side quest at its hand-over, with Abandon;
- `mid_log_main_1280x720.jpg`: chapter 2's four stages, at "Clear the Redhand camp";
- `mid_log_claim_1280x720.jpg`: a done quest's **Claim reward**;
- `fresh_log_1280x720.jpg`: the story's first chapter;
- `late_log_844x390.jpg`: a landscape phone.

**Browser screenshots:** `browser-new-log.jpg`, the Quest log in WebGL 2.

**Layout check** (`layout_markers.txt`): fully on screen in **all 21 shots**. Text sizes are as in 12A/12B (12 px at 1280×720, 8.2 px on a landscape phone, 9.3 px on an upright tablet, 4.7 px on an upright phone).

**The village panel** (`mid_village_1280x720.jpg`): Ysolde's row has **Hand over** ("asks for 40 wood (you have 52)"), Garth's reads "waiting: Echoes in the Dark", and Bran and Osric each have **Ask**.

---

## 6. Map markers

**What's marked:**
- **only the main quest's current stage, plus one tracked side quest** (Show on map), to keep the map clear;
- quests without a place (gathering, kills) have no marker.

**Where the marker sits:**
- the **place** (reach, search);
- the **camp** (clear);
- the **settler's home** (deliver, report);
- **your home** (build).

**The marker:** a gold ring and dot over what's there, on the minimap and the island map. On the island map it's labelled "Quest: <title>".

**It moves when the stage changes.** The marker list is built when the map draws, as for every other marker, so there's no extra per-frame work (cost measured in section 9). The places are the island's own; **no locations were invented.** A quest's place may be marked before you've found it: the person who asked knows where it is.

**Screenshots** (`perf/quests/shots/`):
- `fresh_map_1280x720.jpg`: chapter 1's ruins marked on the island map;
- `mid_map_1280x720.jpg`: two markers, Wreckers' Tide at its camp (in unexplored land, so the camp is known before it's found) and Firewood at the asking settler's home;
- `fresh_map_844x390.jpg`, `mid_map_844x390.jpg`: a phone;
- `browser-new-map.jpg`: in the browser, the watchtower marked on both the minimap and the island map;
- `quests0_fresh_map_1280x720.jpg`, `browser-old-map.jpg`: `?quests=0`, no markers.

**Marker positions** (`layout_markers.txt`):
- fresh: "Ashes of the Watch" at (7512, 7352), The Old Watchtower;
- mid: "Wreckers' Tide" at (5208, 4840), its camp, and "Firewood for the Hearth" at (8168, 8168), the settler's home.

---

## 7. Rewards

- **Paid through 12B's claim function** (`_claim_reward`, now also taking `quest:<id>`) as **12A experience** with the one-off key `quest:<id>`, under 12B's uncapped "objectives" source, plus the game's own items.
- **No new XP, reward system or currency.**
- **Refused claims change nothing:** not done, already claimed, unknown or malformed, quests off, or progression off (the reward waits).
- **Two records guard against paying twice:**
  - the quest log's claim list;
  - 12A's one-off keys.

  With the claim record erased, a second claim still pays nothing, items included (tested).

---

## 8. Saves and backend

**In the save:**
- `"quests"` sits **beside** `"player"`: `{v, active {id: {stage, progress, place, camp, giver, day}}, done, claimed, failed, tracked}`;
- **a death keeps it**;
- the save version stays 1, because the field is optional.

**Loading (`Quests.from_dict`)** repairs the data and never trusts it:
- unknown quests are dropped;
- the story's chapters count as done only in order, with at most one under way, and only the next;
- stages are clamped to the quest's;
- counts are clamped to their requirement;
- a quest whose place or camp this island doesn't have is dropped, so it can start again;
- claims need the quest done;
- at most 3 side quests;
- wrong types become defaults;
- **missing** (before 12C): no quests yet, and the story starts.

**With `?quests=0`:** the loaded quests are written back byte for byte.

**Worker:**
- **New `src/quests.js`:** `PUT /api/save` refuses (**400 `bad_quests`**) quests no honest game could hold:
  - unknown quests;
  - chapters out of order, or two under way;
  - a stage past the last;
  - more than 3 side quests;
  - a quest both done and under way;
  - a claim without the quest done;
  - bad counts or types;
  - **experience paid for a quest** (a `quest:` key in the save's progression) **that isn't claimed**.
- **No schema change, no new endpoint, no extra requests, no secrets.**
- **`test/quests.test.js`** checks the Worker's quest ids, kinds and stage counts against `game/scripts/quests.gd`.

**Honest limit (as in 12A/12B):** the browser writes the save. The server refuses impossible states, but not a self-consistent edit of one's own single-player save.

---

## 9. Multiplayer

- **No real-time multiplayer exists.**
- **Attribution:** each player's quests live in their own save, under their own player id, and only their own actions move them. Kills by soldiers, towers or traps don't count for "yourself" steps.
- **No shared objectives:** there's no shared world state to share them through.
- **No protocol change.**

---

## 10. Performance

**Cost by design:**
- **No per-frame work.** Quests react to the events that already exist.
- **The one periodic check is the place check every 0.5 s.** It now also looks up each place in a small set of the places quests are waiting on: one dictionary lookup per place.
- **Each event:** a few counters for at most 4 active quests.
- **The save** grows by a few hundred bytes. No extra network requests.

### Native (Compatibility renderer on llvmpipe, a **software** renderer; not a GPU measurement)

`tools/quests_shots.gd --measure-only`, 1280×720, mid state (`perf_measure_on_off.txt`):

| | 12C | `?quests=0` |
|---|---|---|
| Draw calls, screen closed | 560 | 557 |
| Draw calls, Character page | 600 | 597 |
| Draw calls, **Quest log** | **597** | — |
| Redraws in 20 frames while open | **0** | 0 |
| Building the map's marker list (each time the map draws) | 38.7 µs | 25.6 µs |

- **The Quest log costs the same as the Character page,** and it doesn't redraw while idle.
- **Closed, quests add 3 draw calls:** the minimap's quest marker.
- **The marker list costs 13 µs more,** only when the map redraws.

### Browser (Chromium, WebGL 2 over ANGLE on **llvmpipe, a software renderer, not a GPU**)

`?bench=1&perf=1`, two runs per mode, in the order 12C, off, off, 12C (`web-bench-quests-*.json`):

| Scene | 12C: frame ms avg (two runs) | `?quests=0` (two runs) | Video memory |
|---|---|---|---|
| empty_area | 711, 705 | 718, 692 | 50.1 MB |
| forest | 1052, 1096 | 1058, 1060 | 49.8 MB |
| village | 786, 785 | 796, 769 | 58.4 MB |
| village_10_soldiers | 683, 699 | 674, 687 | 64.6 MB |
| village_30_soldiers | 757, 800 | 750, 738 | 70.3 MB |
| night_village_30_soldiers | 894, 877 | 861, 839 | 70.5 MB |
| area_transitions | 877, 824 | 832, 799 | 59.7–59.8 MB |

- **Most scenes overlap between modes.**
- **The night village scene was slower in both 12C runs,** by about 4% (877–894 against 839–861 ms). The benchmark's scenes have no quest markers on screen and no quest events, so this isn't explained by quest work. It's reported as measured.
- **Video memory:** identical.
- **Download:** `index.pck` gzipped is 9,345,405 B, **+25 KB** against 12B's build.
- **Load time:** 17.3 and 17.5 s with 12C, against 17.4 and 15.8 s off.

---

## 11. Test results

All of these were run, and the results are in `perf/quests/`.

| Test | Result |
|---|---|
| **`tools/quests_test.gd`** (through the game's own code paths) | **44 of 44 pass** (`quests_test.txt`) |
| **`tools/quests_test.gd -- --quests=0`** | **6 of 6 pass**: nothing tracked, no log, no markers, no village buttons, no claims, and saved quests written back byte for byte (`quests_test_off.txt`) |
| **12A's `progression_test.gd`** (regression) | **61 of 61** |
| **12B's `objectives_test.gd`** (regression) | **38 of 38** |
| **Smoke test, default** | **388 of 388**, including the new 12C check (`smoke_on.txt`) |
| **Smoke test, `--quests=0`** | **388 of 388** |
| **Smoke test, `--objectives=0`, `--progression=0`, `--characterUI=0`** | **388 of 388** each |
| **Server tests** (`npm test`) | **29 of 29**: 25 earlier, 4 new (`server_tests.txt`) |
| **Browser** (WebGL 2 on llvmpipe), both modes | A new game begins chapter 1 ("New quest"). L opens the Quest log, a click picks the chapter, and desktop, phone and tablet sizes render. M shows the place **marked on the minimap and the island map**. With `?quests=0`, L opens nothing and nothing is marked. The only console error is the usual 404 for CI's `wasm-gz.js`. |

**What `quests_test.gd` covers:**
- **Main story:**
  - chapter 1 starts at **The Old Watchtower** (real ruins), and its marker is there;
  - **searching before arriving counts for nothing**;
  - reaching it (the place check) moves to "search";
  - **E there** (`_use_poi`) moves to "build";
  - the marker moves home;
  - two torch posts, then four walls (standing past the undo time), finish it;
  - **chapter 2 starts** at a real wreck with a main-island camp;
  - **clearing another camp doesn't count**; its own does.
- **Rewards:**
  - +80 XP and 2 iron, once;
  - again, refused;
  - not done, refused;
  - unknown or malformed, refused;
  - **with the claim record erased, 12A's key still blocks it**;
  - the screen's action checked the same way.
- **Side quests:**
  - the **village panel offers Ask for every settler**;
  - **Ask opens the dialog, and Accept starts their request**;
  - one request per settler;
  - gathering completes the stage;
  - **handing over too few is refused** (nothing taken);
  - **the wrong person is refused**;
  - the right hand-over takes 40 wood;
  - **reporting back** finishes Lost Cargo;
  - **a fourth side quest is refused**;
  - an untracked side quest isn't marked;
  - **abandoning works for a side quest, not the story**;
  - **a settler killed fails their two requests**, which can be asked again;
  - **a shrine sends you to another shrine**.
- **Events:** invalid ones (unknown, negative, oversized, an unknown place) change nothing.
- **Saves:**
  - **save and reload mid-stage** (chapter 2 at stage 4) restore it exactly;
  - **a save from before 12C**: no quests, and the story starts;
  - **10 kinds of tampered save repaired**;
  - **a death keeps quests**.

**Not tested:**
- **Multiplayer:** there is none.
- **A real touch device.**
- **A full playthrough:** each stage was completed through its code path, not by hours of play.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/quests.gd` | **New.** Quests: stages, places, givers, turn-ins, abandon, failure, claims, save and repair |
| `game/scripts/main.gd` | `?quests=0`; quests fed by 12B's events and refreshes, plus reach (place check), search (`_use_poi`), clear (camps); the story's chapters started; the village panel's Ask / Hand over / Report; the shrine's guidance; failure when a settler is killed; markers; `_claim_reward` takes `quest:`; save and load; L; the pause menu; the controls list |
| `game/scripts/hud_character.gd` | The Quests tab and page |
| `game/scripts/hud.gd` | L opens, turns to or closes the Quest log |
| `game/scripts/minimap.gd` | The `quest` marker (a gold ring and dot; labelled on the island map) |
| `game/tools/quests_test.gd` | **New.** Behaviour test through the game's code paths |
| `game/tools/quests_shots.gd` | **New.** Quest log, map and village panel screenshots; layout and performance |
| `game/tools/smoke_test.gd` | 12C check in each mode |
| `server/src/quests.js` | **New.** Cloud-save quest rules |
| `server/src/app.js` | `PUT /api/save` checks quests |
| `server/test/quests.test.js` | **New.** |
| `perf/run_quest_test.cjs` | **New.** Browser test |
| `perf/quests/` | **New.** Screenshots and results |

---

## Known limitations

**Security:**
- **The browser writes the save.** The server refuses impossible quests and rewards, but not a self-consistent edit of one's own save (as in 12A/12B).

**Quests:**
- **Authored and finite:** three chapters and eight side quests. No random or repeatable quests; a side quest is done once.
- **Places are chosen as the nearest of their kind** to your home, or to whoever asked. They may be far, across water or past raiders; nothing checks the way is easy.
- **State stages count what you already have.** If home already has two torch posts and four walls, chapter 1's last stage passes as soon as you reach it.
- **Failure has one cause:** a settler killed while their request is open. There are no timers or other failure conditions.

**NPCs:**
- **Settlers have no dialogue of their own.** Requests come through the village panel and the existing dialog box. A real dialogue system was not invented; the panel row and the dialog are the integration points.
- **Soldiers don't give quests.**

**Map and screen:**
- **The marker can sit on unexplored land,** so a quest's place may be shown before you've found it.
- **No on-screen tracker:** progress shows in the Quest log, on the map and in notices.
- **Upright phones:** the whole HUD is too small to read (as in 12A/12B).
- **With `?characterUI=0`, there's no Quest log.** Quests and markers still work, and rewards wait.

**Performance:**
- **The night village browser scene** was about 4% slower in both quests-on runs, unexplained by quest work (section 10).

**Not done:**
- **No GPU measurement:** only llvmpipe is available.
- **No real-time multiplayer exists** to test.
