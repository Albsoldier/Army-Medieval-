# Phase 12E: rewards system

**Branch:** `claude/rewards-12e`, from `main` at `f20ec0b` ("Merge pull request #80 from Albsoldier/claude/content-12d").
**Working tree:** clean at the start; nothing overwritten.

**Comparison switch:** `?rewards=0` (or `--rewards=0` natively) gives:
- **no ledger, reward cards, Rewards page, O key or pause-menu entry;**
- **none of the rewards 12E adds** (level supplies, charts, achievements);
- **the Journal's and Quest log's claims and a place's finds work exactly as before**, with their old notices.

A save's rewards are **written back exactly as they were loaded**. Nothing has been merged and there is no pull request. The work stops here for review.

---

## 1. What was there (inspected, not assumed)

| | Found |
|---|---|
| **Phase 12A** (experience, levels, skills) | **Integrated** (#77). `prog.award(source, amount, day, first_key)`: everyday sources capped per game day; one-off rewards paid once by their key (`prog.firsts`). A skill point per level. |
| **Phase 12B** (objectives, milestones) | **Integrated** (#78). Rewards (experience, some items) **claimed** in the Journal: `_claim_reward("obj:…" / "ms:…")`, each paid once through 12A's keys. |
| **Phase 12C** (quests) | **Integrated** (#79). Rewards claimed in the Quest log: `_claim_reward("quest:…")`, same path. |
| **Phase 12D** (unlockables) | **Integrated** (#80). Unlocks are content, not payouts. |
| **Exploration** | 31 places on a fixed island (`world.gd POI_COUNTS`, plus hoards). Discovering one gives 30 experience (12A). Searching one gives its finds once (`poi.gd LOOT`, `poi_looted`). |
| **Achievements** | **None existed.** |
| **Reward notifications / history** | Only plain notices ("Reward for …", "You take: …"). **No history.** |
| **Inventory** | `player.inventory` (15 item kinds) and gear by tier. |
| **Saves** | One JSON document, local and cloud. The Worker checks 12A–12D on every `PUT /api/save`. |
| **Multiplayer** | **No real-time multiplayer.** |

**What 12E reuses, and doesn't duplicate:**
- **experience** through 12A's `award()` (and its one-off keys);
- **skill points** are 12A's, never added again;
- **quest, objective and milestone rewards** through 12B/12C's own claims;
- **places' finds** through the existing loot;
- **inventory** through `player.add_item`.

---

## 2. Reward categories

**One ledger** (`scripts/rewards.gd`) records **every** reward the game pays, with a key paid once. Existing rewards are recorded, not re-implemented. 12E adds three kinds of its own.

| Category | Source | Key | When | Paid |
|---|---|---|---|---|
| **Quest** | 12C, claimed in the Quest log | `quest:<id>` | You claim it | Its experience and items (as before) |
| **Objective** | 12B, claimed in the Journal | `obj:<id>` | You claim it | As before |
| **Milestone** | 12B, claimed in the Journal | `ms:<id>:<tier>` | You claim a tier | As before |
| **Exploration: finds** | A place searched | `loot:<place>` | You take its finds | As before (`poi.gd LOOT`) |
| **Exploration: charts** (new) | Every place of a kind found | `chart:<kind>` | Automatically | Experience and supplies (below) |
| **Level** (new) | 12A's level | `level:<n>` | Automatically | Its skill point (12A's, listed) and supplies at some levels |
| **Achievement** (new) | The game's own state | `ach:<id>` | Automatically | Experience and supplies (below) |

**Quest rewards before completion:** the Quest log and Journal already show each reward before you claim it (12B/12C). After it's paid, a **reward card** shows it and the **history** keeps it.

---

## 3. Reward values and conditions

**Level supplies** (each level also lists its skill point, which is 12A's):

| Level | 3 | 5 | 8 | 10 | 12 | 15 | 18 | 20 |
|---|---|---|---|---|---|---|---|---|
| Supplies | 2 salve, 3 bread | 6 iron, 3 hide | 4 steel, 2 salve | 5 steel, 3 gold | 6 smoked meat, 4 gold | 8 steel, 6 gold | 8 gold, 4 salve | 12 gold, 10 steel |

**No experience** for a level (it would level you again), and **no stat bonuses**: skills remain the only bonuses, and 12A caps them. Levels without supplies only list their point.

**Charts** (every place of a kind found; the island is fixed, so each count is):

| Kind | Places | Experience | Supplies |
|---|---|---|---|
| Lighthouses | 2 | 60 | 2 steel, 2 gold |
| Shipwrecks | 4 | 60 | 4 iron, 4 hide |
| Ruins | 6 | 80 | 20 stone, 2 salve |
| Caves | 4 | 60 | 8 ore, 2 steel |
| Shrines | 4 | 60 | 3 salve, 4 bread |
| Abandoned camps | 6 | 80 | 6 hide, 4 smoked meat |

No place is generated for this. They are the island's own places (`world.pois`), and world generation is unchanged.

**Achievements** (8). Each reads **real game state**. None needs a mechanic the game doesn't have, and none duplicates an objective or a milestone:

| Achievement | Condition (read from) | Reward |
|---|---|---|
| **Lamplighter** | 4 Beacons standing (12D's cap) | 60 experience, 3 gold |
| **Fortress** | 20 stone walls and 2 archer towers standing | 80 experience, 20 stone, 2 steel |
| **Armed to the Teeth** | The lance, ember blade, ember-forged armour and centurion's scutum held at once (12D's top tiers) | 120 experience, 6 gold |
| **Treasure Seeker** | The finds of one of every kind of place: lighthouse, shipwreck, ruins, cave, abandoned camp, hoard | 80 experience, 4 gold |
| **Taleteller** | Every quest done: the 3 chapters and all 8 side quests (12C) | 150 experience, 8 gold |
| **Collector** | Every Catalogue entry unlocked (12D) | 100 experience, 4 steel, 4 gold |
| **Master of a Craft** | Any skill at its highest rank (12A) | 50 experience, 3 salve |
| **Shieldbearer** | 50 blows blocked on a shield (counted where blocking happens) | 60 experience, 4 hide |

**Experience source:** achievements pay under "objectives" and charts under "exploration", the 12A sources they belong to. Both are one-off, so no daily cap applies.

**Against farming:**
- every reward is **one-off by its key**;
- nothing here is paid for repeating an everyday action;
- the counted achievement (blows on a shield) counts only blocks that cost stamina and were taken with a shield on your arm.

---

## 4. Validation and anti-exploit mechanisms

**In the game:**
- **Once per key, two ways:** the ledger's `claimed` set, and 12A's one-off keys (`prog.firsts`). 12E also writes 12A's key for rewards without experience (a level's supplies). **Even a save with its rewards record removed doesn't pay again:** the keys in `firsts` fill the record back in, unpaid (tested).
- **Ledger first, payment second:** `_grant()` records the reward and then pays it, in one call, in a single-threaded game. A repeated or interrupted request finds the key and does nothing. Payment and record are in **one save document**, so a reload can't hold one without the other.
- **Claims** (`_claim_reward`) accept only `quest:`, `obj:` and `ms:` for rewards actually done and unclaimed (12B/12C's own checks). Anything else is refused ("That isn't a reward.", "Already claimed.") and nothing is paid (tested).
- **Amounts:** `rewards.record()` refuses negative or fractional amounts, negative experience, unknown categories, and a key already paid. Rewards come only from the tables in `rewards.gd` or the existing systems' own tables.
- **Loading repairs, never trusts:** unknown entries, entries for keys not claimed, bad amounts and repeated keys are dropped, and the counts clamped (tested).
- **Notifications** never repeat: a card per key, once.

**On the server (new `server/src/rewards.js`; `PUT /api/save` refuses with 400 `bad_rewards`):**
- **every claimed reward must follow from the rest of the same save:**
  - a quest or objective claimed (12B/12C's lists);
  - a milestone tier claimed;
  - a place searched;
  - a level reached;
  - every place of a kind found (fixed counts);
  - for achievements, what the save can show. Lamplighter needs the Beacon unlocked, Fortress 22 buildings raised, Armed all four top tiers unlocked, Shieldbearer its count, and the rest their exact state.
- **the history** lists only claimed rewards, once each, with whole, non-negative amounts of real items. **Fixed rewards** (levels, charts, achievements, places' finds) must give **exactly** their table's amounts.
- **12E's keys in 12A's `firsts` must be in the ledger,** so stripping the ledger to be paid again is refused;
- **no duplicate claims;** the history is at most 200 entries.
- The Worker's tables are **read from the game's own files by its test** (`rewards.gd`, `poi.gd`, `world.gd`, `main.gd`), so they can't drift.

**Honest limit (as in 12A–12D):** the browser writes the save. The server refuses rewards the rest of the save doesn't support, but can't see play, so it can't refuse a self-consistent edit of everything. The Worker has no authority over play to use. There are **no new endpoints, no extra requests and no secrets**.

---

## 5. Reward notifications

**Reward cards** (`scripts/hud_reward.gd`), top centre, in the HUD's dark-and-gold style. Each card shows:
- **reward type** ("Reward · Quest", "· Level", "· Achievement", "· Exploration"…);
- **name** (the quest, place, level or achievement);
- **reason** ("Quest finished", "Finds taken", "Level reached", the achievement's description);
- **what it gave**, with icons: experience, a skill point, each item and its quantity.

**Behaviour:**
- **Animation:** slides down and fades in (0.35 s, eased), holds 4.2 s with a gold edge that settles, then fades out (0.5 s).
- **One at a time,** queued. **Never repeated** (by key).
- **Several at once** (an older save catching up, a level and an achievement together) become **one card**: "4 rewards", the totals, and "See them all in your Rewards (O)."
- **Lightweight:** the layer draws only while a card shows and stops itself after (measured in section 8).
- **Fits every screen size** (section 6). With the old HUD (`?hud=0`) a plain notice says the same.

**Screenshots** (native, Xvfb; `perf/rewards/shots/`, with `_closeup` crops):

| Shot | Shows |
|---|---|
| `card_quest_1280x720` | A quest's reward claimed in the Quest log: "Reward · Quest", Firewood for the Hearth, quest finished, +40 experience, 2 bread |
| `card_exploration_1280x720` | A place's finds taken: The Old Watchtower: 8 stone, 1 iron, 6 berries |
| `card_level_1280x720` | Level 3: +1 skill point, 2 healing salve, 3 bread |
| `card_achievement_1280x720` | Treasure Seeker: +80 experience, 4 gold |
| `card_several_1280x720` | Four at once on one card: "4 rewards", their names, the totals, "See them all in your Rewards (O)" |
| `card_achievement_1920x1080`, `1024x768`, `844x390`, `768x1024` | The card on other screens: on screen at every size (`logs/shots_layout.txt`) |
| `shots_off/off_claim_1280x720` | `?rewards=0`: the Journal's claim says it in the old notice; no card |

---

## 6. Reward history and achievements: the Rewards page

**Where:**
- **O**, or the **Rewards tab** of the character screen (six tabs now, narrowed to fit);
- the **pause menu** ("Rewards · O · n of 8 achievements · n rewards earned");
- **O or Esc closes it.**

**Left: the achievements.** Each shows:
- its description;
- a **progress bar** with counts ("31/50"), or a check once earned;
- **its reward**.

Below them, the six **charts** as chips ("Lighthouses 2/2").

**Right: the history**, newest first, 8 a page, with Newer and Older buttons. Each entry shows:
- its **type** (a coloured badge);
- its **source** (the quest, place, level or achievement);
- **what it gave**;
- **game time** ("Day 6 · Afternoon · Summer"; the saved entry also holds the real time).

Above the list: **totals** in the record (experience, skill points, items) and **the next level's supplies**. Rewards filled in from an older save say "Before this record".

**Lightweight:** at most 200 entries saved (the oldest drop off; the claimed keys stay). The page draws only when something changes.

**Screenshots** (`perf/rewards/shots/`; browser in `browser/`):

| Shot | Shows |
|---|---|
| `page_1280x720` | Part way through a game: 2 of 8 achievements (Treasure Seeker, Master of a Craft) with checks, the rest with progress (Shieldbearer 31/50, Fortress 1/22…); charts (Lighthouses 2/2); the history: an achievement, levels with their point and supplies, a chart, milestone tiers, objectives, a quest, a place's finds; totals; "Next supplies at level 8" |
| `page2_1280x720` | The history's second page |
| `page_1920x1080`, `1024x768`, `844x390`, `768x1024` | Fit on other screens: on screen at every size; the smallest text 8.2 px at 844×390 (scaled ×1.26), as 12A–12D |
| `older_save_1280x720` | A save with its rewards record removed: everything already paid listed as "Before this record", nothing paid again |
| `shots_off/off_pause_1280x720` | `?rewards=0`: no Rewards in the pause menu |
| `browser/browser-new-page`, `-pause`, five sizes | Chromium: a new game's page (0 of 8, an empty history, "Next supplies at level 3") and the pause menu's Rewards entry |

---

## 7. Saves and backend

**In the save:**
- `"rewards": {v, claimed, log, stats, earlier}` sits **beside** `"player"`, so **a death keeps it**;
- the save version stays 1.

**Older saves (safe defaults):** a save from before 12E, or one played with `?rewards=0`, has rewards the ledger doesn't list. On loading:
- what the game already paid (quests, objectives and milestone tiers claimed, places searched, levels, and any 12E keys in 12A's `firsts`) is **listed as "before this record", unpaid again**;
- **12E's new rewards already earned** (a level's supplies, a chart, an achievement) are **paid once at the first check**, on one card.

**Never reset:** nothing in a player's data is reset or taken away. `?rewards=0` writes the record back byte for byte.

**Worker:**
- **new `src/rewards.js`** and its test; `app.js` calls it on `PUT /api/save`;
- **no schema change**, no new endpoint, no new request.

**Multiplayer:** there is **no real-time multiplayer**. Rewards are in each player's own save, under their own id, checked by the Worker; nothing is shared or synchronised between players.

---

## 8. Performance

All numbers below come from **software rendering** (Mesa llvmpipe on the CPU), **not a GPU**. They are useful for comparing one build with the other, not as real frame rates.

**Native** (`perf/rewards/logs/perf_on.txt`, `perf_off.txt`; a village, 1280×720; a new game's ledger):

| | 12E | `?rewards=0` |
|---|---|---|
| Draw calls, nothing showing | 508 | 508 |
| Draw calls, **a reward card showing** | **510** (+2) | — |
| Draw calls, **Rewards page** open | **529** | — |
| Card layer redraws in 20 frames: idle / showing a card | **0** / 21 | — |
| Card layer still running after its card is gone | **no** (it stops itself) | — |
| Rewards page redraws in 20 frames while open | **0** | — |
| `_rewards_check()` (levels, 6 charts, 8 achievements) | **43.6 µs** per call, on events only, never per frame | 0.1 µs (returns at once) |
| The page's data (`_rewards_model()`) | 118 µs with an empty history; **337 µs with 19 entries** (built when the page opens or changes) | — |
| Rewards in the save | 56 bytes new; **3,559 bytes with 19 entries**; at most 200 entries (about 40 KB) | written back as loaded |

The populated run (`logs/shots_layout.txt`) measured the page at 591 draw calls against 544 idle in a fuller village: +47.

**Browser** (Chromium, WebGL 2 through ANGLE on llvmpipe, software renderer; `perf/rewards/browser/web-bench-*.json`; order new, old, old, new):

| Scene | 12E: frame ms avg (two runs) | `?rewards=0` (two runs) | Video memory |
|---|---|---|---|
| empty_area | 694, 726 | 613, 645 | 50.6 MB |
| forest | 966, **1334** | 1044, 1009 | 50.4 MB |
| village | 699, 723 | 742, 804 | 58.9 MB |
| village_10_soldiers | 705, 669 | 659, 615 | 64.8 MB |
| village_30_soldiers | 715, 757 | 708, 716 | 70.5 MB |
| night_village_30_soldiers | 803, 833 | 816, 739 | 70.7 MB |
| area_transitions | 769, 829 | 779, 777 | 59.8–60.5 MB |

The benchmark earns no rewards, so the only difference is the code being present. Video memory is the same with the switch on or off. **Frame times go both ways and are within this software renderer's noise**:
- the village is 43–105 ms faster with 12E, and empty_area 49–113 ms slower;
- **one outlier:** the second 12E forest run (1,334 ms, with 350 draw calls against 332–335 in the others). The first 12E run was 966 ms, faster than both runs without 12E. I don't attribute it to 12E, which does nothing per frame there.
- draw calls are otherwise within ±6.

**No measurable cost.**

**Load and size:** `index.pck` 11,412,496 bytes (11.41 MB; +25 KB since 12D). The browser test loaded in 9.5 s (12E) and 10.0 s (off); the benchmark loads were 15.7 / 16.4 s (12E) and 15.6 / 15.4 s (off). These overlap.

---

## 9. Test results

**Everything below was run in this session; logs are in `perf/rewards/logs/`.**

| Test | Result |
|---|---|
| `tools/rewards_test.gd` (behaviour) | **29/29 pass** (`rewards_test.txt`) |
| `tools/rewards_test.gd -- --rewards=0` | **3/3 pass** (`rewards_test_off.txt`) |
| 12D unlocks test (regression) | 44/44 pass |
| 12A progression test (regression) | 61/61 pass |
| 12B objectives test (regression) | 38/38 pass |
| 12C quests test (regression) | 44/44 pass |
| Smoke test: default, and with `?rewards=0`, `?unlockables=0`, `?quests=0`, `?objectives=0`, `?progression=0`, `?charui=0` | **395 ok, 0 FAIL in each of the seven runs**, exit 0 |
| Server (`npm test`) | **37/37 pass**, including 4 new reward tests (the tables read from the game's files; rewards accepted; 25 kinds of impossible rewards refused; `PUT /api/save` refuses `bad_rewards` and keeps the last good save) |
| Browser (`perf/run_rewards_test.cjs`, Chromium) | O opens the Rewards page; all five sizes fit; the pause menu lists Rewards. With `?rewards=0`: no page, no entry. **The only console error in both runs is the expected 404 for the optional `wasm-gz.js`** |

**The behaviour test covers:**
- **quest rewards:** claimed through the game's own claim, paid (its experience and items), recorded, shown on a card; **claimed again: refused, nothing paid**;
- **objective and milestone rewards:** recorded; a tier claimed twice: refused;
- **exploration:** a place's finds recorded, once; **a chart** paid only once every lighthouse is found (not after the first), with its supplies and 12A's key;
- **levels:** each level's point listed and level 3's supplies paid; **skill points not doubled** (still one a level); paid once;
- **achievements:**
  - Treasure Seeker, paid only once the sixth kind of place is searched;
  - Master of a Craft, paid when Forager reaches its top rank (not before), learned the game's way;
  - Shieldbearer, after 50 blocks through the game's own blocking;
  - one not yet earned (Lamplighter) shows its progress and pays nothing;
  - each achievement paid once;
- **cards:** the same reward never shown twice; several rewards at once on one card;
- **invalid requests:**
  - unknown and unearned claims refused, nothing paid;
  - negative, fractional and negative-experience amounts, unknown categories and a key paid twice, all refused;
  - a tampered save repaired (duplicates, unclaimed entries, bad amounts and unknown stats dropped), and non-dictionary data;
- **history:** newest first, with game time and totals; the page opens with O;
- **saves:**
  - save and load keep the ledger, the pack, the level and the experience exactly;
  - **a save with its rewards record stripped:** everything listed as earlier, **nothing paid again**;
  - a save from before 12E (no 12E keys anywhere) gets level 3's supplies **once**;
  - a death keeps the rewards;
- **switch off:** claims work as before with no ledger entry or card; no level rewards or page; saved rewards kept byte for byte.

**Fixed along the way:**
- **Test assumptions:** the first run of the test failed 6 of 29, and all six were in the test's own assumptions:
  - claimed experience also reaches a level, whose reward is listed, so the history counts were off;
  - one check needed a frame for the deferred check;
  - the card queue was full;
  - the save test set places as searched without taking their finds.
- **Switch-off test:** it expected an empty ledger, but the game correctly holds the saved one untouched.
- **Card measurement:** the first full run measured the card at the same draw calls as idle. Rerun with the card confirmed on screen (21 redraws in 20 frames), it was +2. The table uses the rerun.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/rewards.gd` | **New.** The ledger (claimed, history, stats), the level, chart and achievement tables, recording once, save and repair |
| `game/scripts/hud_reward.gd` | **New.** Reward cards |
| `game/scripts/main.gd` | `?rewards`; `_grant()`; `_rewards_check()` (levels, charts, achievements) on the events that can earn one; quest, objective and milestone claims and places' finds recorded; level-ups on cards; blocks counted; older saves filled in (`_rewards_reconcile`); the Rewards page's data; O; pause menu; controls; save and load |
| `game/scripts/hud.gd` | `reward_card()`, O on the character screen |
| `game/scripts/hud_character.gd` | The Rewards tab and page (six tabs fit) |
| `game/tools/rewards_test.gd`, `rewards_shots.gd` | **New.** Behaviour test; screenshots and measurements |
| `game/tools/smoke_test.gd` | 12E check |
| `server/src/rewards.js`, `server/test/rewards.test.js` | **New.** Cloud-save reward rules and tests |
| `server/src/app.js` | `PUT /api/save` checks rewards |
| `perf/run_rewards_test.cjs` | **New.** Browser test |
| `perf/rewards/` | **New.** Screenshots and results |

No new assets: the cards and page use the existing icon set and fonts.

---

## Known limitations

- **The server trusts a self-consistent save.** It checks every reward against the rest of the same save, but it can't see play, so it can't refuse an edit that changes everything consistently (as in 12A–12D). Achievements about what stands now (Beacons, walls, gear held) are checked by what they need (an unlock, buildings raised), since what stands can later change.
- **History before 12E** is filled in from what the save shows. Exact amounts come from the game's tables, but not when it happened ("Before this record").
- **The history keeps the newest 200 entries.** Older ones drop off the list; their claims (and so their protection against being paid twice) stay.
- **Shieldbearer's count lives in the rewards record.** A save stripped of it starts the count again (the reward itself, if paid, stays paid by 12A's key).
- **Charts need every place of a kind.** The island is fixed, but if a place failed to generate on some island the chart would be out of reach (the counts are `POI_COUNTS`; I didn't see this happen).
- **Cards queue at most six.** More at once (only possible when a test injects them) are still in the history; one card already sums any batch of three or more.
- **The browser test opens the page on a new game** (no rewards yet). The cards are checked natively; there's no quick way to earn a reward in a browser test without play.
- **All performance numbers are software-rendered** (llvmpipe). No GPU measurement was possible here.
- **Not tested:** real phones and tablets (only browser viewport sizes), and real-time multiplayer (it doesn't exist).
