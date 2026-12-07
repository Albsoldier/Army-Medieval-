# Phase 12A: player progression

**Branch:** `claude/progression-12a`, from `main` at `60c9e3c` ("Merge pull request #76 from Albsoldier/claude/ai-10f-ai-optimization").
**Working tree:** clean at the start; nothing overwritten.

**Comparison switch:** `?progression=0` (or `--progression=0` natively) turns off everything this phase adds:
- no experience;
- no skill effects;
- no Progression page (the character screen is 8C's).

A save's progression is **written back exactly as it was loaded**, so turning the switch off and on never loses or changes it.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## 1. What was there (inspected, not assumed)

| | Found |
|---|---|
| **Phase 8C character screen** | **Integrated** (#64 and later on `main`). K opens it: a 3D portrait, condition bars, combat and movement values, equipment, and a parchment "survival record". It said: *"Last Light has no levels or experience: you grow by your gear, your army and your village."* |
| **XP, levels, skill or attribute points** | **None.** No code, data or save fields. |
| **What grows already** | Gear tiers (wood → flint → iron → steel → gilded), soldiers' ranks by kills (Veteran 3, Elite 8, Hero 15), the army, the village, places found and camps cleared. All unchanged. |
| **Character values** (`player.gd`) | Health 0–100, stamina 0–100 (sprint 20/s, swing 6; recovers 22/s standing, 12 walking), hunger, warmth, sanity; attack from the weapon tier (1–15); reach; strike interval (sword 0.30 s, others 0.45 s); armour reduction; armour warmth; speed. |
| **Activities** | Gathering is one strike per action (`world.harvest`: a tree gives 1 wood by hand or 20 with an axe; props are used up and regrow in days). Crafting by hand (`_craft`), at stations (`_make`), and gear by tier (`_make_gear`). Building (`_try_build`, with a **full refund within 60 s**). Kills (`_kill_wolf`). Places (`_update_pois`). Camps (`_tick_camps`). Dawn (`_advance_clock`). Fields (`_harvest_field`). |
| **Saves** | One JSON document, version 1, on the device (`SaveGame`) and in the cloud (`PUT /api/save`). **A death rewrites only `"player"`**, so the world, the army and the village carry on. |
| **Backend** | A Cloudflare Worker (`server/src/app.js`) on Turso. Cloud saves are stored as an opaque document per player, checked only for shape, size and age. |
| **Multiplayer** | **No real-time multiplayer.** Players share only "traces" (graves, notes, stashes, camps) through the Worker. Each game is single-player and writes its own save. |

---

## 2. Design summary

- **One new state object** (`scripts/progression.gd`): pure rules, no nodes.
- **Experience** comes from the activities above, through their existing code paths:
  - everyday activities stop at a **daily cap** per game day;
  - **one-off events are paid once**.
- **Levels** come from a configurable curve and give **one skill point each**.
- **Eleven skills in five categories.** Each changes **exactly one existing value** by a fixed amount per rank:
  - no two skills touch the same value, so bonuses can't stack;
  - each rank has a cost and a level requirement.
- **Attributes are the game's existing values.** The Progression page shows each one without and with your skills. No new attribute, stat or point type was added (section 5).
- **The save** keeps progression beside `"player"`, so it **survives death**. Older saves load as level 1.
- **Rules are checked twice:**
  - the game repairs a bad save;
  - the Worker refuses an impossible cloud save.

---

## 3. Experience sources and rewards

All values are constants at the top of `progression.gd`.

| Activity | Where it's awarded | Reward | Limit |
|---|---|---|---|
| Chop a tree / mine a rock | `_interact` (each strike that yields) | **1** (per strike, not per piece: an axe's 20 wood is still 1) | gathering cap |
| Mine iron ore / gold | same | **3 / 4** | gathering cap |
| Pick a bush | same | **3** | gathering cap |
| Reap a ripe field yourself | `_harvest_field(by_you)` | **5** | gathering cap |
| Kill an enemy **with your own strike** | `_kill_wolf` (not your soldiers', towers' or traps') | grey wolf **4**, timber **8**, dire **15**, raider **10**, raider chief **25** | combat cap |
| Clear a raider camp | `_tick_camps` | **60** | once per camp per time it's retaken |
| Make a recipe at a station | `_on_station_action` → `_craft_xp` | **4**, plus **10** the first time | crafting cap (first time uncapped) |
| Smoke meat / cook at a fire / light a torch | same, `_use_fire`, `_craft` | **2** (torch: +10 the first time) | crafting cap |
| Build a campfire | `_craft` | **5**, plus **10** the first time | crafting cap |
| Make a tool (axe, pickaxe, lantern…) | `_craft_xp` | **20** | **once per tool ever** (not again after a death) |
| Make a spear, sword or armour | `_make_gear` | **15 + 10 × tier** | once per kind and tier |
| A building **still standing after the 60 s undo window** | `_tick_progression` | **4 + materials / 4** (at most 30), plus **10** the first time of a kind | building cap |
| Discover a place | `_update_pois` | **30** | once per place |
| Spot a raider camp | `_tick_camps` | **20** | once per camp |
| Live to see a new dawn | `_advance_clock` | **20** | once per day number |

### Daily caps (per game day of 16 minutes)

| Activity | Most experience per day |
|---|---|
| Combat | 250 |
| Gathering | 150 |
| Crafting | 120 |
| Building | 150 |

- **Exploration and survival** come only from one-off events, so they need no cap.
- **The day's counts are saved,** so reloading doesn't reset them.

### Anti-farming, case by case

- **Chopping all day:** the gathering cap. An axe doesn't multiply experience: it's one per strike.
- **Build, undo, repeat:** buildings pay only after the undo window, when taking one down returns only half its materials. Each rebuild then costs real materials, and the building cap applies.
- **Remaking a tool after dying,** or remaking the same gear tier: paid once ever.
- **Torches and other cheap recipes:** 2–4 each, inside the crafting cap.
- **Places, camps, dawns:** keyed once each.
- **Night wolves:** endless but dangerous; the combat cap applies. Kills by your army, towers or traps give nothing.

---

## 4. Leveling

**`xp_to_next(level) = round(80 × level^1.3)`**, up to **level 20**. One skill point per level, so 19 in all.

| Level | XP to the next | Total to reach it |
|---|---|---|
| 1 → 2 | 80 | 80 |
| 2 → 3 | 197 | 277 |
| 3 → 4 | 334 | 611 |
| 4 → 5 | 485 | 1,096 |
| 9 → 10 | 1,392 | 6,156 |
| 14 → 15 | 2,400 (approx.) | 16,299 |
| 19 → 20 | 3,677 | 32,230 |

**Pace:** an active game day earns roughly 200–400 experience, so:

| Reaching | Roughly |
|---|---|
| Level 2 | the first few minutes |
| Level 5 | about an hour |
| Level 10 | about 5–6 hours |
| Level 20 | about 30 hours |

The curve is configurable: `XP_BASE`, `XP_GROWTH`, `MAX_LEVEL` and `POINTS_PER_LEVEL`.

**Level-up feedback:**
- a toast ("Level 3! +1 skill point. Spend it on your Progression page (K).");
- a gold "Level 3" rising over you;
- the discovery sound.

**Experience gains** add up in 8F's notifications ("+14 Experience" after several chops), like gathered items.

---

## 5. Attributes

**No new attributes were added.** The game already has the values progression should change, and a parallel set ("Strength", "Agility") would duplicate them or need new rules.

The Progression page's **Attributes** list shows each value a skill changes: its **base** and **yours**, highlighted when a skill changes it.

| Attribute (existing value) | Base | Changed by |
|---|---|---|
| Strike interval (`player.attack_cooldown()`) | 0.45 s (sword 0.30 s) | Quick Hands |
| Bite damage taken (after armour) | 100% − armour | Thick Skin |
| Wood per axe chop (`AXE_WOOD`) | 20 | Woodcutter |
| Stone per pick strike (`PICK_STONE`, also ore and gold) | 20 | Quarryman |
| Berries per bush | 3 (5 in autumn) | Forager |
| Torch burns (`torch_time`) | 180 s | Torchmaker |
| Repair per patch-up | 40% of full strength | Mender |
| Stamina recovery (`recover_stamina`) | 22 / s standing | Endurance |
| Cold's toll (warmth lost) | 100% | Hardy |
| Sprint stamina (`SPRINT_COST`) | 20 / s | Pathfinder |
| Discover places at (`DISCOVER_RADIUS`) | 6.9 m | Keen Eye |

**Deliberately not changed:**
- **Maximum health and stamina:** 100 is assumed in dozens of places (healing, food, salves, saves).
- **Weapon damage:** whole numbers 1–15, so a percentage would round unevenly.
- **Enemy health, damage and speed:** untouched.

---

## 6. Skill tree

Rank costs and level requirements:
- **3-rank skills:** ranks cost **1, 1, 2** points and need levels **2, 4, 8**.
- **2-rank skills:** ranks cost **1, 2** points and need levels **2, 4**.

| Category | Skill | Changes | Per rank | Max | Full |
|---|---|---|---|---|---|
| **Combat** | Quick Hands | Time between your strikes | −5% | 3 | −15% |
| | Thick Skin | Damage from bites and blows (after armour) | −5% | 3 | −15% |
| **Gathering** | Woodcutter | Wood per chop | +10% | 3 | +30% |
| | Quarryman | Stone, ore and gold per strike | +10% | 3 | +30% |
| | Forager | Berries per bush | +1 | 2 | +2 |
| **Crafting** | Torchmaker | How long a torch burns | +25% | 2 | +50% |
| | Mender | Repaired per patch-up | +10% of full strength | 2 | +20% |
| **Survival** | Endurance | Stamina recovery | +10% | 3 | +30% |
| | Hardy | Warmth lost to the cold | −10% | 2 | −20% |
| **Exploration** | Pathfinder | Stamina spent sprinting | −10% | 3 | −30% |
| | Keen Eye | Distance you notice places from | +25% | 2 | +50% |

**Totals:**
- buying every rank costs **36 points**;
- level 20 gives **19**;
- so players choose.

**Rounding:** fractional gathering bonuses carry over between strikes, so +10% on 1 wood by hand gives exactly one extra in ten strikes.

---

## 7. Spending points (rules and safety)

- **Two steps:** choose a skill, then **Learn rank N**, then **Confirm** or **Cancel**. The card shows the change now and at the next rank, the cost and the level needed first.
- **Every request is checked by `Progression.learn()`.** It refuses, and changes nothing, when:
  - the skill is unknown;
  - the rank is already at its cap;
  - the level is too low;
  - there are too few points.

  The page sends only a skill id; `main.gd` re-checks it and refreshes the page.
- **Points are never stored.** Available = (level − 1) − cost of the ranks held, so they can't drift.
- **Interrupted requests:**
  - closing the screen while confirming cancels it;
  - a refused request leaves the state as it was;
  - nothing is half-applied.

---

## 8. The progression interface

**Where:** a **Progression tab** in the 8C character screen (K). Same frame, fonts and leather/iron/parchment palette.

**Character page additions** (otherwise unchanged):
- "Level N · xp / need XP" under the name, which opens the Progression page;
- the record's closing line names your level and unspent points.

**Progression page:**

| Area | Content |
|---|---|
| **Left** | Level badge, XP bar ("120 / 334 XP", "214 to level 4"), skill points to spend and spent, and **Experience today**: each activity's progress against its cap, or "one-off events", with totals |
| **Middle** | Five category tabs (a gold dot marks a category with a skill you can learn now), that category's skills (rank pips, current effect, cost, the level needed in red), and the **Attributes** list (base and yours) |
| **Right** | The chosen skill's parchment card: description, what it changes, now and next rank, cost, level needed, why it can't be learned yet, and **Learn → Confirm / Cancel**. A mastered skill says so. |

**Fit:**
- **Desktop windows:** drawn at 8C's size, so desktop looks are unchanged.
- **Small screens** (under 560 px high or 700 wide, or taller than wide): scaled to fill the screen (section 10).

**Touch:** all information is drawn on the page. Tooltips only repeat it, so nothing needs hover.

**Screenshots:** `perf/progression/` (SCREENSHOTS_PENDING).

---

## 9. Saves and backend

**In the save:**
- `"progression"` sits **beside** `"player"`: `{v, level, xp, ranks, day, today, firsts, dawn, totals}`;
- **a death keeps it**, since the respawn path rewrites only `"player"`;
- the save version stays 1, because the field is optional.

**Loading (`Progression.from_dict`):**
- **missing** (a save from before 12A): a fresh level-1 survivor; nothing else in the save changes;
- **repaired, never trusted:**
  - level clamped to 1–20;
  - experience clamped below the threshold;
  - unknown skills dropped;
  - ranks capped by maximum and level requirement;
  - if ranks cost more than the level earned, **all ranks are dropped and the points returned**;
  - wrong types become defaults.

**`?progression=0`:** the loaded progression is written back **byte for byte**, extra fields included.

**Backend (Cloudflare Worker, `server/`):**
- **New `src/progression.js`:** the same rules in JavaScript.
- **`PUT /api/save`:** refuses a cloud save whose progression no honest game could have (**400 `bad_progression`**):
  - level out of range;
  - experience past the threshold;
  - more points spent than earned;
  - rank past its cap or level;
  - unknown skill;
  - daily counts past their caps;
  - wrong types.
- **Accepted as before:** saves without progression.
- **No schema change, no new endpoint, no secrets.** Progression travels inside the existing save document.
- **`test/progression.test.js`** reads `game/scripts/progression.gd` and checks the Worker's numbers match (curve, caps, every skill's cap, costs and levels), so the two can't drift apart.

**Honest limit:** saves are written by the browser, so the server can't see *how* experience was earned. A player editing their own save could give themselves any *consistent* progression (for example level 20 with valid ranks). The server stops impossible states, not self-consistent edits of one's own single-player save. True server authority would need the server to run the game's rules, which is out of scope.

---

## 10. Testing

TESTS_PENDING

---

## 11. Performance

PERF_PENDING

---

## 12. Multiplayer

- **No real-time multiplayer exists.**
- **Authority:** each game computes its own progression, and the Worker checks it on upload (section 9).
- **No progression data is exchanged** between players. Traces (graves, notes, stashes) are unchanged, and no rewards are duplicated across clients.
- **No new network protocol** and no new endpoint.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/progression.gd` | **New.** Rules and state: curve, sources, caps, skills, award, learn, save/repair |
| `game/scripts/main.gd` | `?progression`; experience at each source; skill effects at each value; `_learn_skill`; `_progression_model`; save and load of `"progression"` |
| `game/scripts/player.gd` | `prog_mods`, `mod()`; Quick Hands (strike interval), Endurance (recovery), Pathfinder (sprint cost) |
| `game/scripts/hud_character.gd` | Tabs; the Progression page; the Character page's level line and record line; wrapped text |
| `game/scripts/hud.gd` | `refresh_character`, `feedback_xp`; the character screen fits small screens (`_fit_character`) |
| `game/scripts/hud_icons.gd` | One icon: `xp` (a gold star) |
| `game/tools/progression_test.gd` | **New.** Behaviour test through the game's code paths |
| `game/tools/progression_shots.gd` | **New.** Screenshots, layout checks, frame and draw-call measurements |
| `game/tools/smoke_test.gd` | 12A check in each mode |
| `server/src/progression.js` | **New.** Cloud-save rules |
| `server/src/app.js` | `PUT /api/save` checks progression |
| `server/test/progression.test.js` | **New.** Rule agreement, accepted and refused cases, the endpoint |
| `perf/progression/` | **New.** Screenshots and results |

---

## Known limitations

LIMITATIONS_PENDING
