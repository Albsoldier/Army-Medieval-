# Phase 8C: character and progression interface

## Git baseline and branch

- **Baseline:** `main` at `471d4e0`, the merge of #63. **Phases 8A (HUD, #62) and 8B (inventory, #63) are integrated**, so this screen matches them.
- **Branch:** `claude/character-8c`.
- **Working tree:** clean, with no open pull requests.
- **Status:** not merged, and there's no pull request. It's waiting for your review.

## 1. What exists (character and progression)

**There was no character screen before.** The only places your character's state appeared were:
- the 8A status strip (health, stamina, needs, conditions);
- the 8B inventory (equipment and pack);
- the pause menu (account, sound, save).

**Character data** (all in `player.gd` and `main.gd`; this phase adds none):

| What | Where | Value |
|---|---|---|
| Name | `api.player_name` | Chosen at the start ("Wanderer" if left blank) |
| Class or type | — | **None.** The game calls you "a survivor"; there's no class, race or background. |
| Health | `player.health` | 0–100. Returns at 0.4 a second while fed (hunger > 50), warm (> 30) and sane (> 20); a salve gives 30. |
| Stamina | `player.stamina`, `Player.MAX_STAMINA` | 0–100. Sprinting costs 20 a second and each attack 6. It recovers at 22 a second standing or 12 walking, halved below 20 hunger. |
| Hunger, warmth, sanity | `player.hunger` / `warmth` / `sanity` | 0–100 each |
| Attack | `player.attack_damage()` | Depends on what's in hand: tiers from `gear.gd`, 2 with the axe, 1 otherwise |
| Reach | `player.attack_reach()` | Spear 34, sword 27, otherwise 24 game units (16 per metre) |
| Strike interval | `player.attack_cooldown()` | Sword 0.30 s, otherwise 0.45 s |
| Defence | `player.armour_reduction()` | The share of each bite worn armour stops (hide 20% … gilded 75%) |
| Against the cold | `player.armour_warmth()` | Hide 20%, gilded 10%, others 0 |
| Speed | `Player.SPEED`, `SPRINT`, `RIDE_SPEED` | 95 units a second (5.9 m/s); sprint ×1.5; horse ×1.9 |
| Equipment | `player.equipped`, the tiers, `armour_on`, `lantern_on`, `torch_time` | In hand, one armour, a light. **No shield, helmet or off-hand** for the player. |

**Progression: none of the requested kinds.**
- **Not in the game:** levels, experience, skill points, attribute points, talents.
- **What the game does keep,** and this screen shows (the "survival record"):
  - **this life:** `day − life_start_day`, in days;
  - **the longest life on this island:** `api.local_best`, kept on the device;
  - **the day and season;**
  - **places discovered:** `poi_found` against `world.pois`;
  - **raider camps found and cleared:** `camps_found`, `camps_cleared`;
  - **the army:** size against capacity, and soldiers' ranks by kills (Veteran at 3, Elite at 8, Hero at 15, in `soldier.gd`);
  - **the village:** settlers.
- **Gear tiers:** materials (wood → flint → iron → steel → gilded) are how you grow stronger. They appear in the equipment and attack/defence values.
- **No fake bars:** no level or experience bar is shown; the screen says plainly that there are none.

**Models**
- **Player model:** the ranger (`models/player/ranger.scn`, one skinned mesh, built in Phase 4C), or the adventurer with `?player=0`.
- **Weapons:** the modelled spears (5 tiers), swords (3), axe and pickaxe.
- **Armour:** drawn by the ranger's own armour shell, coloured per tier through per-instance shader parameters.
- **No previous preview:** there was no character preview or equipment display before.

## 2. What Phase 8C adds

**The character screen** (`scripts/hud_character.gd`).
- **Opening it:** press **K**, or use the Character (K) button on the inventory screen. It has an Inventory (I) button back.
- **Size and style:** 980 × 560 at 1280×720 (the window scales it), centred, in 8A/8B's leather, iron and parchment.
- **The game pauses** while it's open, as it does for the inventory.

| Area | Content |
|---|---|
| **Portrait** (left) | Your survivor in 3D, dressed as now: your look, the worn armour's shell in its tier's colours, the tool in your right hand (the same weapon models), a burning torch in your left hand, and a lit lantern at the hip. **Drag to turn.** Your name and "A survivor on <island>" below. |
| **Condition** | Health, stamina, hunger, warmth and sanity as bars with values, with tooltips stating their real rules (above). |
| **Combat and movement** | Attack (with what), reach, strike interval, defence, against the cold, and speed (walking, sprinting, riding). Each value comes from the player's own function, and each tooltip explains it. |
| **On you** | In hand, armour (worn or packed), light. The five hotbar tools, with the one in hand framed in gold. These come from the inventory's own equipment data (`_inventory_model()`), not a copy. Click any of them to open the inventory. |
| **Survival record** (parchment) | The seven records above, with tooltips. It closes with: "Last Light has no levels or experience: you grow by your gear, your army and your village." |

### The 3D preview (`scripts/character_preview.gd`)

**It's a picture, not a second character.**
- **What it is:** a `SubViewport` with **its own `World3D`**, holding:
  - the same model the player uses;
  - one camera;
  - one directional light, **without shadows**;
  - an ambient colour.
- **What it doesn't have:** no gameplay script, collision or input.
- **Read-only:** it reads the player's state once, when it opens, and never writes to it. The ranger's look and armour are set per instance on the preview's own mesh, so the real player's mesh is untouched.
- **Rendering:** about 20 frames a second while the screen is open (the idle animation, and turning while you drag).
- **Freed on close:** closing the screen frees it, with everything it loaded.

**Bug found and fixed:** at first the preview was set to make its own world *and* given a `World3D` as well. Freeing it then logged an engine error ("scenario is null", 46 times natively and twice in the browser). It now uses only the `World3D` it's given, and the error is gone in both.

### Comparison switch

- **`?characterUI=0`** (or `--characterUI=0`) is the game before. **There's no character screen:** K opens nothing, and the inventory has no Character button.
- **Unchanged either way:** player data and gameplay.

## 3. Files changed

| File | Change |
|---|---|
| `game/scripts/hud_character.gd` | **New.** The character screen |
| `game/scripts/character_preview.gd` | **New.** The 3D preview |
| `game/scripts/hud.gd` | `?characterUI=0`; `show_character()`, `close_character()`, `is_character_open()`; keys K, Esc, I and Tab; inventory, station panels and the character screen replace each other; modal (pauses) |
| `game/scripts/hud_inventory.gd` | "Character (K)" button in the header (not with `?characterUI=0`) |
| `game/scripts/main.gd` | K bound to `character`; `_open_character()`; `_character_model()` (the attributes from the player's own functions, the equipment from `_inventory_model()`, the survival record); the inventory's "character" and "inventory" actions. No gameplay change |
| `game/tools/character_shots.gd` | **New.** 7 sizes × 3 situations; layout and model-in-frame checks; preview and accuracy checks; measurements |
| `game/tools/smoke_test.gd` | 8C check |
| `perf/run_character_test.cjs` | **New.** Browser test: K, drag to turn, resize, close, errors |
| `perf/character/` | Screenshots, checks, measurements, browser test, smoke results |

## 4. Preview and accuracy checks

**`tools/character_shots.gd`,** native and rendered, in the late situation: gilded sword in hand, gilded armour worn, a lantern, an army.

| Check | Result |
|---|---|
| The preview holds the player's own model of what is in hand (the gilded sword's mesh) | Pass |
| The preview wears the armour shell (on, in the tier's colours) | Pass |
| The attack and health shown match `attack_damage()` and `player.health` | Pass |
| Opening and closing the screen leaves the real player exactly as it was: what it holds, position, transform, health, armour, pack and child nodes | Pass |
| The preview renders while open (20 of 20 frames at llvmpipe's frame rate; capped at 20 a second) | Pass |
| The preview is freed when the screen closes | Pass |
| The whole model is in the portrait at every size: every bone, plus a margin, plus the tool in hand, projected by the preview's camera | **21 of 21** |

**Smoke test, 8C check:**
- K opens the screen and pauses the game.
- Attack, health, stamina and defence match the player's functions.
- The preview holds what the player holds.
- Its Inventory button opens the inventory, and the inventory's Character button comes back.
- The real player is untouched.
- The preview is freed on close.
- **Result:** pass.

**`--characterUI=0`:** K opens nothing. Pass.

**Smoke test, every mode** (`perf/character/smoke-all-modes.txt`):

| Mode | Passed | Failed |
|---|---|---|
| Default | 365 | 0 |
| `--characterUI=0` | 365 | 0 |
| `--inventoryUI=0` | 365 | 0 |
| `--hud=0` | 365 | 0 |
| `--effects=0` | 365 | 0 |
| `--weather=0` | 365 | 0 |
| `--ambience=0` | 365 | 0 |
| `--lod=0` | 363 | 0 |
| `--renderOpt=0` | 361 | 0 |
| `--roads=0` | 357 | 0 |
| `--terrain=0` | 359 | 0 |

**Two first-run failures, both resolved**
- **`--inventoryUI=0`:** with the old inventory, the character screen's Inventory button opened the old panel without closing the character screen. **Fixed:** the old panel now closes it. The mode then passed.
- **`--characterUI=0`:** an army-batching check failed once while another Godot process ran alongside it. It passed when run alone, so it was a timing flake unrelated to this phase.

**Not affected**
- **The player in the world:** same model and look, since the preview has its own mesh and world.
- **Save/load:** no fields changed, and reload is checked.
- **Multiplayer:** the game is single-player; the server keeps the leaderboard, graves, notes and saves.
- **Backend:** no changes.

## 5. Responsive layout

`tools/character_shots.gd` covers these sizes, each in three situations (early, mid-game, late):
- **16:9:** 1920×1080, 1600×900, 1366×768, 1280×720.
- **4:3:** 1024×768.
- **16:10:** 1440×900, 1680×1050.

| | Screen on screen, model in frame |
|---|---|
| Before (`?characterUI=0`) | No screen (K opens nothing); 21 shots of the game as it was |
| After | **21 of 21** |

- **Fits everywhere:** the game's width is never under 1280 units, so the 980 × 560 panel fits at every shape, with the game visible around it.
- **Images:** `perf/character/<situation>_<size>.jpg`, before | after.

**In the browser** (`perf/run_character_test.cjs`, Chromium):
- **Opening:** the screen opened with K.
- **Turning:** dragging across the portrait turned the model (`perf/character/browser/char-turned.jpg`).
- **Resizing:** the page went through all seven sizes, and the screen followed each.
- **Closing:** it closed with K.
- **Errors:** **none** after the fix above.

**Readability at 1024×768:** the game scales the whole interface to 80% there, so the smallest text (10–11 px) shows at about 8–9 px (as noted in 8A and 8B).

## 6. Performance

> **Software renderer only.** Measured natively on Godot 4.4.1 Compatibility on **llvmpipe** (no real GPU was available), in the late situation at 1280×720, with the game paused behind the screen.

**Data:** `perf/character/after.txt` and `perf-after-fix.txt`.

| Measure | Value |
|---|---|
| The screen's draw calls, 3D portrait included (shown minus hidden, median of 5) | **42** |
| The preview's own scene | One skinned mesh, the tool in hand, a lantern or torch (a few parts), one light without shadows |
| Frame time: open / closed (llvmpipe, quiet run) | 459 ms / 442 ms (**+4%**, the preview rendering at up to 20 fps) |
| Video memory: closed → open → after closing | 52.4 → 56.3 → 53.2 MB (second run: 55.4 → 58.6 → **55.4**). **About +3.5 MB while open, freed on close.** |
| Texture memory: open → after closing | 22.9 → 20.5 MB (freed) |

**How it stays light**
- **Rendering:** the preview renders at most 20 times a second, only while open. The screen itself redraws only on pointer moves between parts.
- **Lighting:** one light without shadows, and no extra real-time lights. The torch is drawn without its light.
- **Freed resources:** the preview is freed on close, and its memory is released.
- **Reuse:** the same model, weapon meshes, icon atlas and font as the game, the HUD and the inventory. No new textures.

**On a GPU** at 60 fps, the preview renders 20 of every 60 frames. That wasn't measurable here.

**Download**
- **`index.pck` gzipped:** 9,092,294 B, about **+22 KB** against the 8B build. Raw: +21 KB.
- **What it is:** scripts only.

## 7. Browser and native results

| Check | Result |
|---|---|
| Native, Godot 4.4.1 Compatibility (Linux, llvmpipe) | Runs. Screenshots, preview, checks, measurements and the smoke test are free of script errors. |
| Browser WebGL 2 (Chromium, ANGLE on llvmpipe) | Exported and runs. K opens the screen, the preview shows and turns, resizing works, K closes. **No errors.** |
| The SubViewport preview in WebGL 2 | Works |
| Windows export | **Not available** (only a Web export preset and web templates here) |
| Real GPU | **Not available** |

## 8. Known limitations

- **No levels, experience, skill or attribute points:** the game has none, so there's no progression bar. The screen shows the survival record the game keeps.
- **No class, shield, helmet or off-hand:** the game has none for the player.
- **Static while open:** the screen shows the values at the moment it opens. The game is paused behind it, so they don't change while you look.
- **Idle animation only:** the preview plays the idle animation, with no attack or walk.
- **Light drawn without light:** the lantern and torch appear in the preview without casting light.
- **Small screens:** at 1024×768 the smallest text is about 8–9 px, because of the project's interface scaling.
- **Other screens keep the old look:** stations, barracks, village, vault and horse are unchanged (as in 8B).
- **No real-GPU or Windows measurements.**

## 9. Recommendations for Phase 8D

1. **Restyle the remaining panels** that share the old `show_panel()` (workbench, forge, smokehouse, barracks, village, vault, horse) with the 8B/8C layout and parchment cards. The barracks could show soldiers' ranks with the same rank data as the survival record.
2. **Dialogs:** pause menu, death and leaderboard, in the same style, with the Cinzel heading. The death dialog could show the same survival record.
3. **A UI scale setting** for small or 4:3 screens.
4. **Preview poses:** let the preview play an attack, or the weapon's idle pose, when you click the In hand slot. This would use existing animations, as presentation only.
5. **A real-GPU check** of the HUD, inventory and character screen together (draw calls and the preview's cost at 60 fps).

## How to compare

- **Browser:** the game as usual (K opens the screen), then with `?characterUI=0` (the game before: no character screen).
- **Native:** `--characterUI=0`.
- **Screenshots and checks:** `godot --path last-light/game --script res://tools/character_shots.gd [-- --characterUI=0] [-- --measure-only]`.
- **Browser test:** `node perf/run_character_test.cjs "<url>?perf=1" <out>`.
