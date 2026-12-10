# Phase 16A: main storyline

**Branch:** `claude/main-storyline-16a`, from `main` at `35c07c8` ("Merge pull request #87 …").

**Comparison switch:** `?story=0` (natively `--story=0`) turns off the story's presentation: no chapter cards, briefings or "The story so far". The quest log looks as it did, except the chapter label counts six chapters. The chapters stay ordinary quests either way, so a save's progress is never lost or changed by the switch.

Nothing is merged and there's no pull request. The work stops here for review.

---

## 1. Audit: what was already there

Checked in `main`, not assumed. Phases 12A–12E and 14A–14E are all merged.

| Area | What exists | Where |
|---|---|---|
| **Lore** | **The island, Lantern Skerry:** settled by the **Island Company**; its lighthouse was kept by **keepers**. **The places' lore:** the keeper's log ("Lantern Skerry Light. First lit by the Island Company. Keep it burning."); wreck letters ("We made for the light in the storm. The rocks found us first."); the Company granary "rations by order of the Keeper"; Company pay chests; a carving of a ship with a **red sail**; abandoned camps. | `poi.gd` LORE, `world.gd` POI_NAMES |
| **The story so far** | **12C's three main quests**, "the island's story", one chapter after another: **Ashes of the Watch** (a ruined watch, then keep a watch at home), **Wreckers' Tide** (a wreck lured onto the rocks, the wreckers' camp, a dock), **The Last Light** (climb the lighthouse, hold it through the night). | `quests.gd` |
| **Objectives** | 12B's main path, a survival tutorial from "First Light" to "The Long Night" (day 10), and 11 optional objectives | `objectives.gd` |
| **Side quests** | 8: six from settlers (village panel), one from a shrine, and Lost Cargo / Echoes in the Dark at real places | `quests.gd` |
| **NPCs** | **Settlers:** named, with routines (10C); they ask for side quests. **Soldiers:** named veterans with ranks (10D). **Raiders and raider chiefs** (camps, purges). **Shrines.** Other players' **traces** (notes and stashes). No talking NPC system: dialogue is Phase 16C. | `settler.gd`, `soldier.gd`, `raider.gd`, `trace.gd` |
| **Rewards** | 12A experience (one-off keys), 12B/12C claims, 12E's ledger and achievements ("Taleteller": every quest done) | `progression.gd`, `rewards.gd` |
| **Saves and server** | **Saves:** one per player (local and cloud). **The server** checks quests (known ids, chapters in order, stages in range, claims), objectives, progression and rewards. | `save_game.gd`, `server/src/*.js` |
| **Multiplayer** | **Each island is fixed by its seed:** the same places and camps for everyone. **Players meet through traces only:** notes, stashes and leaderboards. There's no shared live world, and **every save is the player's own**. | `api.gd`, `server/src/app.js` |

**What was missing for a storyline:**
- **Story content:** no history, factions, antagonist or characters, and the chapters ended at III.
- **Presentation:** no chapter introductions, endings or briefings beyond a toast and the quest's short description.
- **Story-wide tracking:** nothing tracked the story as a whole.

16A adds those **on top of** 12C's quests and 12B's objectives. There's no second quest or progression system.

---

## 2. The story

**Premise:**
- Lantern Skerry was settled by the Island Company, and its lighthouse kept their ships off the rocks.
- Then the ships stopped coming. The keepers kept the light anyway, until **wreckers under a red sail** began lighting false fires on the rocks to lure ships in and strip them.
- Now the light is dark, the keepers are gone, and you've woken on the shore of a wreck. *Whoever keeps a fire, keeps a home* (the ruins' own inscription).

**History** (the places' lore put in order):
- **The Company years:** settlement, granary, chapel, watchtowers, the great light.
- **The ships stop:** nobody learns why, and the keepers keep the light anyway.
- **The false lights:** wreckers under a red sail; ships break on the reefs.
- **The dark:** the watchtowers burn, and the last keeper hides her ledger. Wolves come out at night; the settlers scatter to caves and camps.
- **Now:** your ship steered for a false light.

**Central conflict:** the true light against the false lights. A working lighthouse warns ships off the wreckers' rocks, so the Red Sail needs the coast dark.

**Antagonist:**
- **Hask Varrow, master of the Red Sail.** He never comes ashore.
- **His captains are the game's raider chiefs**, and his men are its raiders and camps.

### 2.1 Factions

| Faction | Side | Wants | In the game |
|---|---|---|---|
| **The Keepers** | yours | the light kept, ships brought home | the lighthouses, ruined watchtowers, lore; you, once you relight the light |
| **The Settlers** | yours | safety, food, a roof | your village's settlers, their routines and requests |
| **The Red Sail** | against | the coast dark, every ship theirs | raiders, raider chiefs (Varrow's captains), camps, raids, purges |
| **The Island Company** | gone | unknown: their ships stopped coming | Company ruins, the granary, pay chests (treasure hoards) |
| **The Dark** | against | to hunt (not a faction) | night, wolves, winter |

### 2.2 Characters

These are played by things already in the game; there's no new NPC system. Each has a `voice` note ready for 16C's dialogue.

| Character | Faction | Role | Played by |
|---|---|---|---|
| **Ione Marr**, the last keeper | Keepers | the voice of the old light: her log, her ledger (chapter IV) | the lore (dead) |
| **The Steward** | Settlers | speaks for the settlers, keeps the stores | **your first settler** (by name, e.g. "Wenna, your steward") |
| **Your captain** | Keepers | leads the company that breaks the Red Sail (chapter V) | **your highest-ranked soldier** (10D's ranks) |
| **Hask Varrow** | Red Sail | the wreckers' master; never ashore | the **raider chiefs**, his captains |
| **The Quiet Stones** | Keepers | the shrines: they point the way and steady you | the **shrines** (12C's pilgrimage) |

### 2.3 Chapters

The **prologue** is 12B's main objectives. **Chapters I–VI** are 12C's main quests: **I–III are 12C's own, unchanged; IV–VI are new.** Each has:
- a **hook** (its card);
- a **briefing** (the Quest log);
- an **ending** (a card when it's done, and in the briefing afterwards);
- **optional leads**: 12B's optional objectives that fit it.

| | Chapter | Stages (the quest's own requirements) | Reward |
|---|---|---|---|
| Prologue | **The Strange Shore** | 12B's ten main objectives (wood and stone, fire, a workbench, shelter, places, iron, soldiers, a camp, a village, day 10) | 12B's |
| I | **Ashes of the Watch** | reach a ruined watch, search it, keep a watch at home (2 torch posts, 4 walls) | 80 XP, 2 iron |
| II | **Wreckers' Tide** | reach a wreck, search it, clear the wreckers' camp, build a dock | 120 XP, 1 steel |
| III | **The Last Light** | reach the lighthouse, climb it, defeat 6 wolves or raiders, see the dawn | 200 XP, 3 gold |
| **IV** | **The Keeper's Ledger** | reach **the second-nearest ruins** (I took the nearest), find the ledger (search), build a **treasure vault**, **3 settlers** | 220 XP, 2 steel, 2 salve |
| **V** | **The Red Sail** | reach a **cave** (the wreckers' store), search it, **8 soldiers**, clear **the camp nearest it** and **defeat a raider chief yourself** | 300 XP, 3 steel, 4 gold |
| **VI** | **Keepers of the Light** | **a beacon or an archer tower** and **4 torch posts**, **defeat 12 raiders yourself**, see the dawn, **reach day 20** | 400 XP, 10 gold, 4 steel |

**How each chapter ends:**
- **I:** the watch's last report saw false fires and a red sail.
- **II:** a red sailcloth and years of tallies; someone leads them.
- **III:** the keeper's log points to her ledger.
- **IV:** the ledger names Varrow.
- **V:** a note from Varrow: "I will come for it myself."
- **VI:** the Red Sail's last tide breaks on your walls, and you are the keeper now.

**Not strictly linear:**
- 12C's main quests come one after another, as before.
- But each chapter's goals are things you build or do anyway, and goals already met count at once. A player who already has a vault and three settlers finishes chapter IV's last stages as soon as they're reached.
- The prologue's objectives run alongside chapter I.
- Side quests and optional objectives are open throughout.

---

## 3. What was built

### 3.1 Systems reused (not duplicated)

- **12C quests (`quests.gd`):**
  - chapters IV–VI are three more entries in `QUESTS`, kind "main";
  - stages, places, camps, progress, turn-in rules, rewards (`quest:<id>`, claimed once), saving and repair are all 12C's;
  - their requirements are only 12B/12C types the game already counts (reach, search, clear, building, settlers, army, kill, dawn, day).
- **12B objectives:** the prologue and every chapter's optional leads.
- **12A progression, 12E rewards:** quest claims pay experience and items once and are recorded in 12E's ledger, as for any quest.
- **12E's reward cards:** the chapter cards are drawn by the same layer, in the same style, once each.
- **The Quest log (12C):** chapters listed and drawn as before.

### 3.2 New

- **`scripts/story.gd`:**
  - the premise, history, factions, characters and chapters as data;
  - `where(quests)` reads where the story is from the quests, so it can't disagree with them;
  - its only state is what was shown (`seen`, `ended`) and the chapters' place names (kept for the endings, since a finished quest forgets its place).
- **Chapter cards (non-blocking):**
  - **When they appear:** when the prologue begins, when each chapter begins ("CHAPTER IV OF VI", its title, hook and first step), and when one ends (its ending).
  - **How long:** they hold about 8.5 s and fade, and never stop play.
  - **What doesn't block:** no unskippable cinematics. A dialog opens only when you press Briefing or The story so far.
  - **Each card is shown once, ever**, saved.
- **Quest log:**
  - each chapter is labelled "Main story · chapter IV of VI";
  - a **Briefing** button gives the chapter's briefing, its ending once done, and its optional leads with what's done;
  - **The story so far** has three short pages: the premise and the chapters told so far, then the history, then the factions.
- **`_quest_place`:** a `<type>_second` target (chapter IV's ruins).
  - **Fallback:** if an island had none of a chapter's kind of place, the nearest place of any kind is used, so a chapter never waits on a place that doesn't exist.
- **Server (`server/src/quests.js`):** knows the three new chapters and their stage counts, so it refuses them out of order or with stages out of range, as it does I–III.
- **12E's Taleteller ("finish every quest"):** now counts the **11 quests 12C shipped with** (`Quests.TALE_IDS`, and `TALE` on the server).
  - **Why:** otherwise three new chapters would make a save that already earned it fail the server's check, and new players would face a harder achievement than its old wording. Its description now says "the story's first three chapters and all eight side quests".

---

## 4. Saves, server and multiplayer

- **Saved:**
  - `"story": {"v", "seen", "ended", "names"}`, a few dozen bytes;
  - chapter progress is 12C's `"quests"` as before.
- **Old saves (no `"story"`):**
  - chapters already done count as seen and ended, so they aren't shown again;
  - the chapter under way is introduced once;
  - a save past the first day counts the prologue as seen.
- **Tampered saves:** unknown chapters and junk are dropped (`Story.from_dict`). Quest repairs are 12C's.
- **Authoritative checks:**
  - the server refuses quests no honest game could hold: the new chapters out of order, a stage past the last, rewards without a claim (12C/12E's checks, now covering IV–VI);
  - rewards are paid once: a claim needs the quest done and not claimed, and experience has a one-off key.
- **Shared vs. per player:**
  - **The island is shared.** The story's places and camps come from the seed, so every player on an island has the same watchtower, wreck, lighthouse, ruins and cave for each chapter.
  - **Story progress is per player.** It's part of each player's own save under their own account, and the server only accepts a save for its owner, so no player can overwrite another's story.
  - There's no live shared world in which a chapter could be finished together. Nothing is sent over the network beyond the save.

---

## 5. Tests

All run in this session. Logs are in `perf/main_storyline/logs/` (`all_tests.txt`, logs in `tests/`).

| Test | Result |
|---|---|
| **Story test** (`tools/story_test.gd`, new) | **11/11** (3/3 with `--story=0`) |
| 12C quests, 12B objectives, 12A progression, 12E rewards, 12D unlocks | 44/44, 38/38, 61/61, 29/29, 44/44 |
| 14E production, 14D wall-walk and defences, 14C upgrades, 14B walk-in, 14A building | 5/5, 12/12, 10/10, 43/43, 103/103, 21/21 (all their `=0` runs pass too) |
| Smoke test, 13 settings (default, `--story=0`, `--production=0`, `--wallWalk=0`, `--defences=0`, `--upgrades=0`, `--enterable=0`, `--buildSystem=0`, `--rewards=0`, `--unlockables=0`, `--quests=0`, `--objectives=0`, `--progression=0`) | **396/396 in every setting** |
| Server (`npm test`) | 42/42 (including "the server's quests are the game's") |
| Browser: 14C upgrade, 14B walk-in, 14A build mode with `?story=0` | all passed. The one console error in each is the usual 404 for the optional `wasm-gz.js`. |

**What the story test covers:**
- **Data:**
  - every chapter is a main quest, in the quests' order;
  - every faction, character and optional lead it names exists, and its texts use only known tags;
  - every chapter's place exists on the island;
  - chapter IV's ruins aren't chapter I's.
- **Play:**
  - a new game shows the prologue's card, then chapter I's;
  - **all six chapters are played stage by stage** through the game's own paths: places reached and searched, camps cleared, buildings raised, settlers and soldiers added, kills, dawns, day 20;
  - none stuck, in order only;
  - every chapter's start and end card shown once each.
- **Rewards:**
  - each chapter's reward is claimed once and refused again (12A's one-off key recorded);
  - Taleteller still counts 12C's 11 quests.
- **Endings:** they name their places after the quest has forgotten them.
- **Quest log:** "chapter V of VI", the briefing and the story pages open.
- **Saves:**
  - save and load mid-story: nothing shown again, names kept;
  - a save from before 16A: done chapters shown, the current one once and not again;
  - a tampered `story` is repaired.
- **`--story=0`:** no cards, and the chapters still progress.

**Changed to fit the story's cards** (test changes only):
- **12E's rewards test:** it looked for "the card on screen", which can now be a chapter card first. It now finds the reward card among those queued.
- **The smoke test's `--rewards=0` check ("no reward cards"):** it now ignores the story's cards, which aren't rewards. It failed in the full run (395/396 in that setting) before this change. That setting and the default were then rerun and pass 396/396 (`logs/tests/smoke/*_rerun.txt`); the other settings are from the full run.

**Can a chapter get stuck?** The stages were checked by hand:
- **Places:** every target exists, with a fallback.
- **Camps:** retaken 8 days after being cleared, so there's always one to clear.
- **Raider chiefs:** they lead every camp and come with purges. If your soldiers kill a chief, another comes.
- **Raiders:** they come with camps, raids and purges.
- **The beacon:** chapter VI accepts an archer tower instead, so its unlock never holds the story up.
- **Days:** just pass.
- **Settlers and soldiers:** come with cottages and barracks.

The test plays every chapter to its end.

---

## 6. Browser performance

**Setup:**
- Chromium, WebGL 2 through ANGLE on llvmpipe: **a software renderer, not a GPU**.
- **16A** and **`main`** (`35c07c8`) were exported and each run three times, interleaved, plus 16A once with `?story=0` (`perf/main_storyline/browser/web-bench-*.json`).

| Scene | 16A: mean [range] ms | `main` | Draw calls (16A / main) | Video memory MB (16A / main) |
|---|---|---|---|---|
| empty_area | 838 [814–870] | 835 [810–865] | 311 / 305 | 50.8 / 50.6 |
| forest | 1282 [1278–1284] | 1251 [1204–1335] | 348 / 338 | 50.6 / 50.3 |
| diag_forest_no_sun_shadows | 572 [550–588] | 583 [569–592] | 164 / 158 | 50.6 / 50.3 |
| diag_forest_no_props | 283 [269–295] | 297 [288–305] | 87 / 81 | 50.6 / 50.3 |
| village | 822 [769–894] | 764 [751–786] | 567 / 558 | 58.7 / 58.4 |
| village_10_soldiers | 651 [618–690] | 655 [631–686] | 584 / 577 | 64.6 / 64.3 |
| village_30_soldiers | 723 [685–758] | 717 [649–766] | 616 / 609 | 70.3 / 70.0 |
| night_village_30_soldiers | 791 [728–834] | 787 [754–805] | 694 / 686 | 70.4 / 70.3 |
| area_transitions | 959 [934–993] | 917 [882–941] | 308 / 305 | 60.0 / 59.9 |

**Reading:**
- **About 6–10 more draw calls in each scene, and 0.3 MB of video memory.**
  - With `?story=0` the draw calls are `main`'s (307/336/158/81/565/577/609/686/314), so the cost is the story's presentation.
  - The story does no per-frame work: it reacts only to quest changes.
  - So the likely cause is the new game's two chapter cards (12E's card layer, about 6 draw calls while showing) still on screen during the benchmark's short scenes, which pass little game time. **Not proven.**
  - In play, a card shows for about 8.5 s when a chapter starts or ends.
- **Frame times overlap `main`'s in every scene but `village`** (822 [769–894] against 764 [751–786]). The `?story=0` run of the same build gave 780 there, so it's this renderer's spread.
- **Download:** `index.pck` is 11,573,616 bytes against 11,555,600 on `main` (**+18 KB**, text only).

---

## 7. Screenshots

In `perf/main_storyline/shots/`, software renderer:
- **`card_prologue.jpg`:** a new game's first card: "PROLOGUE · The Strange Shore", its hook and first step.
- **`card_ch4.jpg`:** "CHAPTER IV OF VI · The Keeper's Ledger", its hook, first step (to the ruins) and where the briefing is.
- **`card_ch6_end.jpg`:** the finale's ending card.
- **`log_ch5.jpg`** (and `_1920x1080`, `_844x390`): the Quest log at chapter V. It shows "chapter V of VI", the stages, the Briefing button and "The story so far" under the chapters.
- **`briefing_ch5.jpg`:** chapter V's briefing (the steward and captain filled in) and its optional leads.
- **`story_book.jpg`, `story_book_1.jpg`, `story_book_2.jpg`:** The story so far: premise and chapters, history, factions.
- **`log_ch5_story0.jpg`:** the same Quest log with `?story=0`: no Briefing or story button.
- **Browser:** `perf/main_storyline/browser/`.

---

## 8. Files changed

**New:**
- **`game/scripts/story.gd`:** the story's data and its small state.
- **`game/tools/story_test.gd`:** the test.
- **`game/tools/story_shots.gd`:** the screenshots.

**Changed:**
- **`game/scripts/quests.gd`:** chapters IV–VI; `TALE_IDS`.
- **`game/scripts/main.gd`:**
  - the switch and the story's state, saved and loaded;
  - chapter cards on start and end, and the prologue's;
  - `_story_text` (places, steward, captain), the briefing and the story pages;
  - the Quest log model's chapter fields;
  - `_quest_place`'s `_second` targets and fallback;
  - Taleteller on `TALE_IDS`.
- **`game/scripts/hud_character.gd`:** the chapter label from the story, the Briefing and "The story so far" buttons.
- **`game/scripts/hud_reward.gd`:** a card may carry its own header and a wrapped paragraph, and holds longer.
- **`game/scripts/rewards.gd`:** Taleteller's description.
- **`server/src/quests.js`:** the new chapters, `TALE`.
- **`server/src/rewards.js`:** Taleteller on `TALE`.
- **`game/tools/rewards_test.gd`, `game/tools/smoke_test.gd`:** see section 5.

**Not changed:**
- combat, player movement, AI;
- world generation (the places are the seed's);
- settlements, buildings, networking, the save format beyond the new `"story"` key, Turso;
- 12A–12E's rules: the quests' engine, objectives, progression and rewards are used, not rewritten.

---

## 9. Known limitations

- **No talking characters yet.**
  - The story's characters are named roles played by existing settlers, soldiers, raider chiefs and the lore. Their lines are for 16C.
  - Varrow never appears in person: his captains are the ordinary raider chiefs.
- **The chapters are sequential,** as 12C's main quests always were, though most of their goals can be met in any order.
- **Failure:** chapters can't be failed, only delayed. A chief killed by your soldiers rather than by you doesn't count, and you wait for the next (a retaken camp or a purge). Dying doesn't reset the story.
- **No shared story in multiplayer:** the game has no live shared world, so each player's story is their own.
- **Text only:** no voice, music cues or cutscenes, and the cards and dialogs are English only.
- **The draw-call cost** in the benchmark (section 6) isn't proven to be the cards.
- **Not run:** a real GPU or phone, live multiplayer (none), and the native benchmarks.
