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

SCREENSHOTS_CARDS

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

SCREENSHOTS_PAGE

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

PERF_PENDING

---

## 9. Test results

TESTS_PENDING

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

LIMITATIONS_PENDING
