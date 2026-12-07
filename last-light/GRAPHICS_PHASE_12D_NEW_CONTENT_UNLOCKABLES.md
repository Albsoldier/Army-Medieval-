# Phase 12D: new content and unlockables

**Branch:** `claude/content-12d`, from `main` at `17abfc6` ("Merge pull request #79 from Albsoldier/claude/quests-12c").
**Working tree:** clean at the start; nothing overwritten.

**Comparison switch:** `?unlockables=0` (or `--unlockables=0` natively) gives:
- **none of the new content offered:** no recipes, gear tiers, shields or Beacon in the stations and build palette (the stations list every tier as before);
- **no Catalogue,** no U key and no pause-menu entry;
- **no unlocking.**

**Nothing is taken away:** gear already made and Beacons already built stay, and work. A saved shield is kept in the save, unshown and unused. A save's unlocks are **written back exactly as they were loaded**.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## 1. What was there (inspected, not assumed)

| | Found |
|---|---|
| **Phase 12A** (levels, skills) | **Integrated** (#77) |
| **Phase 12B** (objectives, milestones) | **Integrated** (#78) |
| **Phase 12C** (quests) | **Integrated** (#79) |
| **Equipment** (`gear.gd`, `player.gd`) | Spears in 5 tiers (wooden → gilded) and swords in 3 (iron → gilded), each tier its own modelled weapon (`models/weapons/`, original work, phase 4E). Armour in 4 tiers, drawn by the ranger's armour shell in each tier's colours. Saved **by tier index**. Hotbar: hands, spear, axe, pickaxe, sword. **No shield for the player** (the left hand carries the torch, 8C), but the player's ranger is on the **same rig as the legionaries**, so 9B's spear-and-shield clips are already baked for it. |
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

| **Pilum** | A seventh spear tier: the **legionaries' pilum model** (`spear_pilum.res`, the same length as the player's spears) | Forge | 4 steel, 3 iron, 2 wood | **16 damage** |
| **Lance** | An eighth spear tier: the **cavalry's lance model** (`spear_lance.res`, 0.6 m longer) | Forge | 5 steel, 3 gold, 4 wood | **18 damage, reach 44** (spears: 34), **a strike every 0.60 s** (spears: 0.45) |
| **War sword** | A fourth sword tier: a **new model**, a long broad fullered blade with a bronze cross-guard (`war_sword.res`) | Forge | 5 steel, 2 iron, 1 hide | **18 damage, reach 30** (swords: 27), **a strike every 0.36 s** (swords: 0.30) |
| **Ember blade** | A fifth sword tier: a **new model**, a dark-steel diamond blade with gilded fittings (`ember_blade.res`) | Forge | 5 steel, 4 gold, 1 hide | **21 damage** (gilded sword: 15) |
| **Shields** (new kind of gear, 4 tiers) | The soldiers' and raiders' **shield models**: round shield (raiders'), Legion scutum, **Chieftain's shield** (unlockable), **Centurion's scutum** (unlockable) | Round shield: workbench (6 wood, 2 hide). Others: forge (scutum 3 iron, 6 wood, 2 hide; chieftain's 3 steel, 5 wood, 2 hide; centurion's 4 steel, 2 gold, 5 wood) | Blocking (right mouse) costs **11 / 8 / 6 / 4 stamina** a blow instead of 15, and covers **70° / 80° / 84° / 90°** each side instead of 60° |

**How a shield is carried:**
- **on the left arm while you hold a spear or a sword;**
- **on your back** with empty hands, the axe or the pickaxe, or **while the left hand holds a torch**;
- with a spear and a shield on the arm you fight as the legionaries do: **9B's one-handed spear-and-shield clips** (guard, low and high thrusts, and blocking square behind the shield), the shield turning with the forearm;
- with a sword, 9A's sword clips, the shield held in front as the soldiers hold theirs;
- in first person it sits at the lower left, and comes up to the middle while you block.

Shields are a **new kind of gear** (`Gear.SHIELD`), saved by tier in `player.gear.shield` beside the others. The two lower shields need no unlock (as the iron and steel tiers need none); the top two are unlockables.

**Earlier draft of this report:** it listed shields, the lance and pilum, and new swords as "not added". **They are now added** (above). The pilum turned out to be the same length as the player's spears (1.87 m against 1.86 m), and the player's rig already had the shield clips.

**Balance:** each new tier is a step above the one before it (spears 12 → 14 → 16 → 18, swords 15 → 18 → 21, armour 75% → 80%). The lance and war sword trade speed for reach. Shields only change **blocking**, which already costs stamina and stops only blows from in front. Enemy health and damage are unchanged. **The original five spears' and three swords' damage is unchanged:** the smoke test's balance guards check those exactly.

**Saves:** the tiers are **appended**, so every saved tier keeps its meaning. The old clamps (`Gear.SPEAR.size() - 1`) take the new tiers in their stride.

---

## 3. Unlock requirements and rules

**`scripts/unlocks.gd`:** each unlockable lists requirements, and **all must be met**. Each kind of requirement reads a system that's already there:

| Requirement | Reads | Used by |
|---|---|---|
| **level n** | 12A `prog.level` | Officer's spear (8), Beacon (6), War sword (7), Pilum (9), Ember blade (10) |
| **skill rank** | 12A `prog.rank` | Hearty stew (Forager 1) |
| **objective** | 12B `obj.done` | Beacon (Keeper's Light: find a lighthouse), War sword and Chieftain's shield (Chieftain's Fall: defeat a raider chief), Pilum (Hold the Line: build a barracks, recruit soldiers) |
| **milestone tier** | 12B `obj.milestone_tier` | Hearty stew (Founder 1: 2 settlers), Lance (Warlord 1: 5 soldiers at once), Centurion's scutum (Warlord 1 and Camp Breaker 1: a raider camp cleared) |
| **quest** | 12C `quests.done` | Officer's spear (Wreckers' Tide), Ember-forged armour, Lance and Ember blade (The Last Light) |
| **places searched** (exploration) | `poi_looted` by place type | Pitch torch (a ruin's finds taken: "the watchmen's way") |

**When requirements are checked:** only when something that could meet them happens:
- a level gained;
- a skill learned;
- an objective done;
- a milestone's state changing (12B's refresh);
- a quest done;
- a place's finds taken;
- the game starting.

It's eleven unlockables with at most two requirements each, so **nothing runs per frame.**

**Unlocking happens once.** The unlocked set is kept, so content once unlocked stays, and checking again does nothing (tested).

**Locked content can't be had:**
- stations show it "Locked" with what's left to do, and the button is disabled;
- **stations list the next three tiers of each kind above yours** (or the one you have, "Owned", when nothing is above it), so the longer lists still fit; shields go in whichever column is shorter. With `?unlockables=0`, every tier is listed as before;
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
- the **pause menu** ("Catalogue · U · n of 11 unlocked");
- **U or Esc closes it.**

**Left:** the eleven unlockables by category (Equipment, Items, Buildings), one line each so they all fit: icon, name, and a NEW badge, a check, or "n / m" requirements met with a padlock. (Hovering says "Locked · n of m requirements met".)

**Middle: the preview,** in a niche like 8C's portrait:
- **Equipment:** your survivor (8C's preview, your own look) **holding the spear or sword**, **wearing the armour**, or with **the shield on the arm**, through a stand-in carrying only that piece (`preview_proxy.gd`);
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

**Screenshots** (native, Xvfb, `perf/unlockables/shots/`; switch off in `shots_off/`; browser in `browser/`):

| Shot | Shows |
|---|---|
| `fresh_catalogue_officer_spear_1280x720` | A new game: 0 of 11 unlocked, every requirement box empty, the spear held by your survivor in the preview |
| `mid_catalogue_beacon_1280x720` | Part way: the pitch torch and the Beacon unlocked, the Beacon marked **New**, its building preview |
| `late_catalogue_*` (eleven) | Each entry unlocked, with its preview: the spears and swords in hand, the shields on the arm, the armour worn, the torch lit, the Beacon; the stew as its icon |
| `mid_catalogue_beacon_1920x1080`, `1024x768`, `844x390`, `768x1024` | Fit on other screens. Every layout check is on screen; the smallest text is 8.2 px at 844×390 (scaled ×1.26), as 12A–12C |
| `locked_forge_1280x720` | The forge with the gilded spear, sword and armour already made: the next spears (officer's, pilum, lance), swords, armour and the shields, the unlockable ones "Locked" with what's missing |
| `workbench_1280x720` | The workbench's round shield |
| `locked_build_palette_1280x720` | Build page 2 with the Beacon card locked |
| `world_lance_scutum_*` | **The lance behind the centurion's scutum, on guard** (9B's spear-and-shield guard), with a `_closeup` crop |
| `world_war_sword_shield_*` | The war sword and the chieftain's shield on guard |
| `world_ember_blade_*` | The ember blade with the Legion scutum on the arm |
| `world_shield_on_back_*` | Empty hands: the scutum slung on your back |
| `world_gear_day_1280x720`, `world_beacon_night_1280x720` | The officer's spear and ember-forged armour; a Beacon lit at night in the village |
| `screen_inventory_shield_1280x720`, `screen_character_shield_1280x720` | The shield among your equipment in the inventory and on the Character page (the preview shows it) |
| `shots_off/*` | `?unlockables=0`: page 2 has no Beacon; the forge lists every old tier and no new ones, and no shields |
| `browser/browser-new-*` | Chromium: the Catalogue (spear, centurion's scutum, beacon) at five sizes, and the build page |

**Note on the `late_*` shots:** the screenshot tool grants the unlocks directly rather than playing through every quest, so some requirement rows show an empty box next to "Unlocked". The rows show the save's current state; in play an unlock only happens when every row is met, and stays once earned.

---

## 5. Saves and backend

**In the save:**
- `"unlocks": {v, unlocked, new}` sits **beside** `"player"`, so **a death keeps it**;
- the save version stays 1.

**Loading:**
- unknown ids are dropped, and "new" only for unlocked ones;
- **missing** (a save from before 12D): nothing yet, and **what you've already earned unlocks at the next check** (tested: all eleven, with the lance kept).

**With `?unlockables=0`:** written back byte for byte. Gear tiers live in `"player"` as always.

**Worker:**
- **New `src/unlocks.js`:** `PUT /api/save` refuses (**400 `bad_unlocks`**):
  - unknown unlocks;
  - **an unlock whose requirements the same save doesn't show met:** a level or skill in its `progression`, an objective or milestone in its `objectives`, a quest in its `quests`, places searched in `places.looted`;
  - **locked content present anyway:** a gated gear tier held in `player.gear` (the officer's spear, pilum, lance, war sword, ember blade, ember-forged armour, chieftain's shield or centurion's scutum), or a Beacon among `structures`, without its unlock. Only the tier actually held is checked, since a better tier can be made without the ones between: a lance without the pilum's unlock is accepted.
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

All numbers below come from **software rendering** (Mesa llvmpipe on the CPU), **not a GPU**. They are useful for comparing one build with the other, not as real frame rates.

**Native** (`perf/unlockables/logs/perf_on.txt`, `perf_off.txt`; village with 46 structures, 1280×720):

| | 12D | `?unlockables=0` |
|---|---|---|
| Draw calls, screen closed | 558 | 558 |
| Draw calls, Character page | 597 | 597 |
| Draw calls, **Catalogue** (with its 3D preview) | **585** | — |
| Redraws in 20 frames while open (Character / Catalogue) | 0 / **0** | 0 |
| Preview renders in 20 frames (the preview's own viewport) | 20 | — |
| Preview freed when the screen closes | **yes** | yes |

Unlock checks run only on events (level up, skill, objective, quest, a place searched, load), never per frame. **A shield is one mesh** (one draw call when shown) on the soldiers' shared shield material; blocking with it is a lookup and two multiplications per blow.

**Browser** (Chromium, WebGL 2 through ANGLE on llvmpipe, software renderer; `perf/unlockables/browser/web-bench-*.json`; order new, old, old, new):

| Scene | 12D: frame ms avg (two runs) | `?unlockables=0` (two runs) | Video memory |
|---|---|---|---|
| empty_area | 693, 658 | 697, 679 | 50.6 MB |
| forest | 1010, 1001 | 1014, 1042 | 50.4 MB |
| village | 723, 790 | 727, 799 | 58.9 MB |
| village_10_soldiers | 648, 706 | 640, 585 | 64.8 MB |
| village_30_soldiers | 708, 837 | 724, 715 | 70.5 MB |
| night_village_30_soldiers | 744, 800 | 799, 821 | 70.7 MB |
| area_transitions | 793, 784 | 832, 815 | 59.8–60.3 MB |

Draw calls per scene vary between runs by about as much with the switch on as off (area_transitions: 301–319 across all four runs; other scenes within ±5). The benchmark builds no Beacon and gives no shield. Video memory is the same with the switch on or off. The frame-time differences are within this software renderer's run-to-run noise: the same build's two runs differ by up to 129 ms (village_30_soldiers). **No measurable cost.**

**Load and size:** `index.pck` 11,387,168 bytes (11.39 MB; +35 KB for the two sword models since the first 12D measurement). The browser test loaded in 10.3 s (12D) and 9.4 s (off); the benchmark loads were 16.4 / 15.3 s (12D) and 16.7 / 15.3 s (off). These overlap, so there's no load-time difference I can claim.

---

## 8. Test results

**Everything below was run in this session; logs are in `perf/unlockables/logs/`.**

| Test | Result |
|---|---|
| `tools/unlocks_test.gd` (behaviour) | **44/44 pass** (`unlocks_test.txt`) |
| `tools/unlocks_test.gd -- --unlockables=0` | **7/7 pass** (`unlocks_test_off.txt`) |
| 12A progression test (regression) | 61/61 pass |
| 12B objectives test (regression) | 38/38 pass |
| 12C quests test (regression) | 44/44 pass |
| Smoke test: default, and with `?unlockables=0`, `?quests=0`, `?objectives=0`, `?progression=0`, `?charui=0` | **394 ok, 0 FAIL in each of the six runs**, exit 0 |
| Server (`npm test`, Node test runner) | **33/33 pass** (the 4 unlock tests now also cover the new gear and shields) |
| Browser (`perf/run_catalogue_test.cjs`, Chromium) | Catalogue opens with U, rows clicked (officer's spear, centurion's scutum, beacon), previews draw, all five sizes fit, build page 2 shows the locked Beacon. With `?unlockables=0`: U does nothing and there's no Beacon. **The only console error in both runs is the expected 404 for the optional `wasm-gz.js`** |

**The behaviour test covers:**
- everything locked at the start; the forge shows the new gear locked;
- locked gear, recipe, item and building refused;
- the palette card locked;
- unlocking by exploration, level and objective, milestone and skill, quest and level, quest alone, objective alone, and two milestones;
- the pitch torch burning 360 s;
- the Beacon built, lit, farther-reaching than a torch post, and capped at 4;
- stew made and eaten, and present in the inventory;
- the officer's spear made and held (damage 14, the right model);
- **shields:** the round shield made; on the arm with a spear or a sword, on the back with empty hands or a torch; blocking with it costs less stamina (15 → 11) and catches a blow from 65° off that a bare block misses; the centurion's scutum catches one from 85° for under 4 stamina; with a spear, the guard, thrust and block are 9B's spear-and-shield clips (`ss_guard`, `ss_thrust`, `ss_wall`);
- the forge listing the next tiers and the shields; the chieftain's shield made;
- **the pilum** made (16); **the lance** made and held (18 damage, reach 44, slower strikes, the lance model); **the war sword** (18, reach 30, its model) and **the ember blade** (21, its model);
- the shield in the inventory model;
- the armour made and worn;
- unlocking only once; "New" until seen; a Catalogue click marks it seen and builds a preview; the preview is freed on close;
- save and load (the lance and the shield kept); an old save getting what it earned; tampered and non-dict data repaired; a death keeping unlocks;
- with the switch off: a saved shield kept in the save but not shown or used, and none made.

**Fixed along the way:**
- An earlier run of the test failed 6 of 29. These were test-setup mistakes, not game bugs: the palette needed the Beacon chosen, the spear needs level 8, and quests must be done in order.
- After the new gear: the block-pose check waited for the thrust to finish, and the pilum's objective needed the earlier main objectives done, as in play (saves repair main objectives done out of order).
- The smoke test's balance guards now check only the five original spears and three original swords, because the new tiers are new by design.
- **Server bug found and fixed:** the server's locked-content check used "this tier or better", so a lance made without the pilum's unlock would have been refused. It now checks the exact tier held.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/unlocks.gd` | **New.** The unlockables, their requirements, unlocking once, save and repair |
| `game/scripts/gear.gd` | Officer's spear, Pilum, Lance (spear tiers 6–8), War sword, Ember blade (sword tiers 4–5), Ember-forged armour (armour tier 5), appended; **shields** (`SHIELD`, 4 tiers); per-tier reach and strike interval; `KINDS` |
| `game/scripts/player.gd` | The officer spear, pilum and lance models as spears 6–8; the two new swords; **the shield** (on the arm or back, the 9B clips behind it, first person); reach and strike interval per tier; `stew` in the inventory |
| `game/scripts/character_preview.gd` | The shield, on the arm or back |
| `game/tools/build_weapon_models.gd` | `TARGETS=newswords`: the war sword and ember blade (only those two files are written) |
| `game/models/weapons/war_sword.res`, `ember_blade.res` | **New.** The two sword models |
| `game/scripts/structure.gd` | The Beacon (type, model, light, embers, radius, lit); its page and order; the pitch torch and stew recipes |
| `game/scripts/main.gd` | `?unlockables`; blocking with a shield (cost and arc); shields made, saved, restored from a bag, and listed (inventory, equipment); stations list the next tiers, and shields; requirements read from 12A/12B/12C and places searched; checks at each event; locked content refused (make, gear, build) and shown locked (stations, palette); the pitch torch; the stew (eat, lists, inventory); beacons as lights (sanity, wolves) with their own cap; Catalogue data; U; pause menu; controls; save and load |
| `game/scripts/hud_character.gd` | The Unlocks tab and Catalogue page (one-line rows), its previews (swords, shields); the shield among "On you" |
| `game/scripts/hud_inventory.gd` | The shield's equipment row |
| `game/scripts/preview_proxy.gd`, `building_preview.gd` | **New.** Catalogue previews |
| `game/scripts/hud.gd` | U opens, turns to or closes the Catalogue |
| `game/scripts/hud_icons.gd` | Icons: `b_beacon`, `stew`, `shield` |
| `game/scripts/hud_build.gd`, `hud_status.gd`, `hud_panel.gd` | The Beacon's group; the stew in the status strip and panels; icons for the new gear's rows |
| `game/tools/unlocks_test.gd`, `unlocks_shots.gd` | **New.** Behaviour test; screenshots and measurements |
| `game/tools/smoke_test.gd` | 12D checks (unlocking; a shield's block); the balance guards check the five original spears and three original swords |
| `server/src/unlocks.js`, `server/test/unlocks.test.js` | **New.** Cloud-save unlock rules and tests |
| `server/src/app.js` | `PUT /api/save` checks unlocks |
| `perf/run_catalogue_test.cjs` | **New.** Browser test |
| `perf/unlockables/` | **New.** Screenshots and results |

---

## Asset licensing and credits

**No new third-party assets.**
- **Officer's spear, pilum and lance models** (`models/weapons/spear_officer.res`, `spear_pilum.res`, `spear_lance.res`) and **the four shields** (`shield_raider.res`, `scutum.res`, `shield_chief.res`, `scutum_centurion.res`): **original work** of this project, made by `game/tools/build_weapon_models.gd` in phase 4E.2 (see `game/models/CREDITS.md`, "Weapons"). They were already in the repository for the soldiers and raiders; 12D gives them to the player.
- **War sword and ember blade** (`war_sword.res`, `ember_blade.res`): **new original models**, made in this phase by the same tool (`TARGETS=newswords`), on the existing weapons material and atlas. No other file was rewritten.
- **Ember-forged armour:** the ranger's existing armour shell (phase 4C, see `CREDITS.md`) in new colours. No new asset.
- **Beacon:** built from shapes in code (`structure.gd`, `Art.cylinder`, `Art.box`, `Art.sphere`), like the other buildings drawn that way. Original. Its embers use 6D's ember effect.
- **Icons** (`b_beacon`, `stew`, `shield`): original SVG drawn in `hud_icons.gd`, in the existing icon set's style.

---

## Known limitations

- **Shields with a sword** use 9A's sword clips, with the shield held at the soldiers' fixed angle; there are no sword-and-shield clips of their own. With a spear, 9B's clips are used.
- **The lance** is held like the other spears. Its longer haft reaches further behind the hand, and in the two-handed clips (shield on the back) it can pass close to the body.
- **A shield only changes blocking.** It doesn't stop blows you don't block, and it isn't drawn on the hotbar (it isn't held; it goes with the weapon).
- **The server trusts a self-consistent save.** It checks that unlocks follow from the rest of the save, but it can't see play (as in 12A–12C).
- **Stew** has an icon in the Catalogue, not a 3D preview.
- **The screenshot tool** grants unlocks directly, so one requirement row in the `late_*` shots shows an empty box (see section 4).
- **Unlocks are permanent.** One whose requirement later stops holding (for example, a cloud save repaired back) stays unlocked.
- **All performance numbers are software-rendered** (llvmpipe). No GPU measurement was possible here.
- **Not tested:** real phones and tablets (only browser viewport sizes), and real-time multiplayer (it doesn't exist).
