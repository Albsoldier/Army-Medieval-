# Phase 12D: new content and unlockables

**Branch:** `claude/content-12d`, from `main` at `17abfc6` ("Merge pull request #79 from Albsoldier/claude/quests-12c").
**Working tree:** clean at the start; nothing overwritten.

**Comparison switch:** `?unlockables=0` (or `--unlockables=0` natively) gives:
- **none of the new content offered:** no recipes, gear tiers or Beacon in the stations and build palette;
- **no Catalogue,** no U key and no pause-menu entry;
- **no unlocking.**

**Nothing is taken away:** gear already made and Beacons already built stay, and work. A save's unlocks are **written back exactly as they were loaded**.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## 1. What was there (inspected, not assumed)

| | Found |
|---|---|
| **Phase 12A** (levels, skills) | **Integrated** (#77) |
| **Phase 12B** (objectives, milestones) | **Integrated** (#78) |
| **Phase 12C** (quests) | **Integrated** (#79) |
| **Equipment** (`gear.gd`, `player.gd`) | Spears in 5 tiers (wooden → gilded) and swords in 3 (iron → gilded), each tier its own modelled weapon (`models/weapons/`, original work, phase 4E). Armour in 4 tiers, drawn by the ranger's armour shell in each tier's colours. Saved **by tier index**. Hotbar: hands, spear, axe, pickaxe, sword. **There is no shield or off-hand slot for the player:** the left hand carries the torch (8C). |
| **Unused models in the repo** | `spear_officer.res` (the soldiers' officer spear), `spear_lance.res`, `spear_pilum.res`, the soldiers' and raiders' shields |
| **Items** | 15 kinds: food (berries, raw, cooked, smoked meat, bread, wheat), salve, materials, gold. Eaten with F or from the inventory. |
| **Crafting** | By hand (campfire, torch, spears); stations (workbench, forge, smokehouse) with recipe lists (`Structure.RECIPES`) and gear by tier (`Gear.recipes_for`) |
| **Buildings** | 17 kinds, built from shapes in code or MegaKit models. Build palette in two pages (8D). Torch posts light the night; wolves keep away from lights. |
| **Discoverable places** | 31, the same for every visit (`world.pois`: ruins, shipwrecks, caves, shrines, lighthouses, camps, hoards); searching one takes its finds (`poi_looted`) |
| **Saves** | One JSON document, local and cloud. A death rewrites only `"player"`. |
| **Multiplayer** | **No real-time multiplayer.** |

---

## 2. New content

Each unlockable is **real content added to the game's own systems**: a gear tier in `gear.gd`, a recipe in `Structure.RECIPES`, an item in the inventory, a building in `Structure.TYPES`. **No placeholder items.**

| Unlockable | What it is | Where | Cost | What it does |
|---|---|---|---|---|
| **Officer's spear** | A sixth spear tier, using the soldiers' **officer spear model** (`spear_officer.res`). Held, animated and shown in the character preview like every spear. | Forge | 4 steel, 3 gold, 2 wood | **14 damage** (gilded: 12) |
| **Ember-forged armour** | A fifth armour tier: dark tempered steel with ember-red trim, drawn by the ranger's **existing armour shell** in its colours | Forge | 5 steel, 4 gold, 3 hide | Stops **80%** of bites (gilded: 75%); **30%** against the cold (gilded: 10%) |
| **Pitch torch** | A workbench recipe, lit at once like a torch made by hand | Workbench | 2 wood, 1 hide | Burns **360 s**, twice a torch; Torchmaker (12A) adds to it as to any torch |
| **Hearty stew** | A **new food item** (inventory, F, the inventory screen's Eat, icons, notes) | Smokehouse | 2 raw meat, 2 wheat, 2 berries | **+55 hunger, +15 warmth, +5 sanity.** The first food F eats. Not settler food, so the village's economy is unchanged. |
| **Beacon** | A **new building**: a stone base, a column, an iron brazier and a great fire. Built from shapes in code like the other buildings, with its own light, embers and crackle. | Build palette, page 2 (Defences) | 10 stone, 6 wood, 2 iron | Burns forever. **Wolves keep away from it twice as far as from a torch post** (160 against 80). It lights the night for your sanity like a torch post. 220 health, blocks everyone, **at most 4**. |

**Not added, and why:**
- **Shields:** the player has no off-hand slot (the left hand holds the torch). Adding one would need new equipment slots and animations, not content.
- **The lance and pilum:** soldiers' weapons, too long for the player's grip and animations (9A/9B).
- **New swords:** all three sword models are already the three tiers.

**Balance:** each new tier is one step above the best before it (spear 12 → 14, armour 75% → 80%). Enemy health and damage are unchanged. **The five original spear tiers' damage is unchanged:** the smoke test's balance guard now checks those five exactly.

**Saves:** the tiers are **appended**, so every saved tier keeps its meaning. The old clamps (`Gear.SPEAR.size() - 1`) take the new tiers in their stride.

---

## 3. Unlock requirements and rules

**`scripts/unlocks.gd`:** each unlockable lists requirements, and **all must be met**. Each kind of requirement reads a system that's already there:

| Requirement | Reads | Used by |
|---|---|---|
| **level n** | 12A `prog.level` | Officer's spear (8), Beacon (6) |
| **skill rank** | 12A `prog.rank` | Hearty stew (Forager 1) |
| **objective** | 12B `obj.done` | Beacon (Keeper's Light: find a lighthouse) |
| **milestone tier** | 12B `obj.milestone_tier` | Hearty stew (Founder 1: 2 settlers) |
| **quest** | 12C `quests.done` | Officer's spear (Wreckers' Tide), Ember-forged armour (The Last Light) |
| **places searched** (exploration) | `poi_looted` by place type | Pitch torch (a ruin's finds taken: "the watchmen's way") |

**When requirements are checked:** only when something that could meet them happens:
- a level gained;
- a skill learned;
- an objective done;
- a milestone's state changing (12B's refresh);
- a quest done;
- a place's finds taken;
- the game starting.

It's five unlockables with at most two requirements each, so **nothing runs per frame.**

**Unlocking happens once.** The unlocked set is kept, so content once unlocked stays, and checking again does nothing (tested).

**Locked content can't be had:**
- stations show it "Locked" with what's left to do, and the button is disabled;
- the build palette's card says "Locked: …";
- `_make`, `_make_gear` and `_try_build` refuse it whichever way it's asked for (tested).

**Notifications:**
- **one notice per unlock event**, even when several unlock at once: "Unlocked: Beacon. See it in your Catalogue (U).", with the discovery sound;
- **"NEW" stays** on the entry, and a count stays on the Catalogue's tab and in the pause menu, until you look at it;
- **nothing repeats.**

---

## 4. The Catalogue

**Where:**
- **U**, or the **Unlocks tab** of the character screen: Character · Progression · Journal · Quests · **Unlocks (n new)**. The five tabs are narrowed to fit.
- the **pause menu** ("Catalogue · U · n of 5 unlocked");
- **U or Esc closes it.**

**Left:** the unlockables by category (Equipment, Items, Buildings). Each shows its icon, "Unlocked" or "Locked · n of m requirements met", and a NEW badge, padlock or check.

**Middle: the preview,** in a niche like 8C's portrait:
- **Equipment:** your survivor (8C's preview, your own look) **holding the officer's spear** or **wearing the ember-forged armour**, through a stand-in carrying only that piece (`preview_proxy.gd`);
- **Pitch torch:** your survivor holding it lit;
- **Beacon:** the **game's own building node** in a small world of its own, fire and embers included, turning slowly (`building_preview.gd`);
- **Stew:** its icon, large.

Below the preview: where it's made, and its cost. Locked previews are dimmed.

**Previews are cheap:**
- rendered only while shown, at about 20 frames a second;
- one at a time;
- freed when the choice changes or the screen closes (tested).

**Right: the parchment card:**
- category, name, unlocked or locked, the description;
- **what it does** (damage, protection, cold, burn time, health and cap);
- **to unlock:** each requirement in words, with a check or an empty box;
- a closing line ("Yours to make. Forged at a forge.").

**Fit:** desktop and small screens as 12A–12C.

SCREENSHOTS_PENDING

---

## 5. Saves and backend

**In the save:**
- `"unlocks": {v, unlocked, new}` sits **beside** `"player"`, so **a death keeps it**;
- the save version stays 1.

**Loading:**
- unknown ids are dropped, and "new" only for unlocked ones;
- **missing** (a save from before 12D): nothing yet, and **what you've already earned unlocks at the next check** (tested: all five, with the officer's spear tier kept).

**With `?unlockables=0`:** written back byte for byte. Gear tiers live in `"player"` as always.

**Worker:**
- **New `src/unlocks.js`:** `PUT /api/save` refuses (**400 `bad_unlocks`**):
  - unknown unlocks;
  - **an unlock whose requirements the same save doesn't show met:** a level or skill in its `progression`, an objective or milestone in its `objectives`, a quest in its `quests`, places searched in `places.looted`;
  - **locked content present anyway:** the sixth spear or fifth armour in `player.gear`, or a Beacon among `structures`, without its unlock.
- **No schema change, no new endpoint, no extra requests, no secrets.**
- **`test/unlocks.test.js`** reads `game/scripts/unlocks.gd` and checks every requirement and gated item matches.

**Honest limit (as in 12A–12C):** the browser writes the save. The server refuses saves whose unlocks don't follow from the rest of the save, but not a self-consistent edit of all of it.

---

## 6. Multiplayer

- **No real-time multiplayer exists.**
- **Ownership:** unlocks are in each player's own save, under their own id.
- **No shared unlocks,** and no network changes.

---

## 7. Performance

PERF_PENDING

---

## 8. Test results

TESTS_PENDING

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/unlocks.gd` | **New.** The unlockables, their requirements, unlocking once, save and repair |
| `game/scripts/gear.gd` | Officer's spear (spear tier 6), Ember-forged armour (armour tier 5), appended |
| `game/scripts/player.gd` | The officer spear model as the sixth spear; `stew` in the inventory |
| `game/scripts/structure.gd` | The Beacon (type, model, light, embers, radius, lit); its page and order; the pitch torch and stew recipes |
| `game/scripts/main.gd` | `?unlockables`; requirements read from 12A/12B/12C and places searched; checks at each event; locked content refused (make, gear, build) and shown locked (stations, palette); the pitch torch; the stew (eat, lists, inventory); beacons as lights (sanity, wolves) with their own cap; Catalogue data; U; pause menu; controls; save and load |
| `game/scripts/hud_character.gd` | The Unlocks tab and Catalogue page, its previews |
| `game/scripts/preview_proxy.gd`, `building_preview.gd` | **New.** Catalogue previews |
| `game/scripts/hud.gd` | U opens, turns to or closes the Catalogue |
| `game/scripts/hud_icons.gd` | Icons: `b_beacon`, `stew` |
| `game/scripts/hud_build.gd`, `hud_status.gd`, `hud_panel.gd` | The Beacon's group; the stew in the status strip and panels |
| `game/tools/unlocks_test.gd`, `unlocks_shots.gd` | **New.** Behaviour test; screenshots and measurements |
| `game/tools/smoke_test.gd` | 12D check; the spear-balance guard checks the five original spears |
| `server/src/unlocks.js`, `server/test/unlocks.test.js` | **New.** Cloud-save unlock rules and tests |
| `server/src/app.js` | `PUT /api/save` checks unlocks |
| `perf/run_catalogue_test.cjs` | **New.** Browser test |
| `perf/unlockables/` | **New.** Screenshots and results |

---

## Asset licensing and credits

**No new third-party assets.**
- **Officer's spear model** (`models/weapons/spear_officer.res`): **original work** of this project, made by `game/tools/build_weapon_models.gd` in phase 4E.2 (see `game/models/CREDITS.md`, "Weapons"). It was already in the repository for the soldiers; 12D gives it to the player.
- **Ember-forged armour:** the ranger's existing armour shell (phase 4C, see `CREDITS.md`) in new colours. No new asset.
- **Beacon:** built from shapes in code (`structure.gd`, `Art.cylinder`, `Art.box`, `Art.sphere`), like the other buildings drawn that way. Original. Its embers use 6D's ember effect.
- **Icons** (`b_beacon`, `stew`): original SVG drawn in `hud_icons.gd`, in the existing icon set's style.

---

## Known limitations

LIMITATIONS_PENDING
