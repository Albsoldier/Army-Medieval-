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
- **Restyled screens:** the stations, barracks, village, chest, vault and horse are now restyled (section 10).
- **No real-GPU or Windows measurements.**

## 9. Recommendations for Phase 8D

1. **Dialogs:** pause menu, death and leaderboard, in the same style, with the Cinzel heading. The death dialog could show the same survival record.
2. **A UI scale setting** for small or 4:3 screens.
3. **Preview poses:** let the preview play an attack, or the weapon's idle pose, when you click the In hand slot. This would use existing animations, as presentation only.
4. **The dock:** it still uses a dialog; it could use the panel style too.
5. **A real-GPU check** of the HUD, inventory, character screen and panels together (draw calls and the preview's cost at 60 fps).

## 10. The other screens, and storage with drag and drop

At your request, before the pull request, the other screens were restyled and storage gained drag and drop and stack splitting.

### The other screens (`scripts/hud_panel.gd`)

- **Screens:** the **workbench, forge, smokehouse, barracks and village**. These are everything `main.gd` shows through `hud.show_panel()`.
- **Style:** the same leather, iron and parchment as the HUD, inventory and character screens.
- **Same data and actions:** the same columns, sections, rows and buttons as before, sending the same actions to the same callbacks.
- **The panel's text:** it becomes a parchment strip under the title.
- **Icons:** each row gets the icon of what it names, where there is one: materials, weapons, armour, soldiers, workers.
- **Long details:** cut to fit, and shown whole in the row's tooltip.
- **Tall panels:** too tall for the window, they scroll with the mouse wheel.
- **Fit:** the old barracks panel was too wide for the screen at 1920×1080 (1297 units on a 1280 game width). The new one fits.

### Storage: chest, saddlebags and vault (`scripts/hud_storage.gd`)

**One storage screen:** your pack's grid on the left, the store's grid on the right.
- **For a chest:** "Store everything" and "Take everything" (before, a chest was a dialog with only those two buttons).
- **For your horse's saddlebags:** with how full they are (x / 300), and the Ride button.
- **For the treasure vault:** gold deposit and withdraw, and the purge with its facts.

**You chose "move items between containers"**, so drag and drop and splitting move things between your pack and a store. The pack itself keeps no slot layout, so **save games are unchanged**.

| Doing this | Moves |
|---|---|
| Drag a stack to the other side | All of it |
| **Shift** + drag | Half |
| **Right-click** a stack | Opens the split chooser: −10, −1, +1, +10, Half, All, then Move: exactly that many |
| Double-click a stack | All of it |
| "Store everything" / "Take everything" | As before |

**Every move goes through the game's own rules** (`main._store_move()`):
- **The saddlebags' room:** through the existing `_store_in_horse()` and `_take_from_horse()`, which already took amounts. When they're full it says "The saddlebags are full (300 / 300)."
- **The vault takes only gold:** other items are greyed out in your pack, and a drop says "The vault holds only gold."
- **The vault during a purge:** nothing moves, and the screen says so.
- **A chest:** any amount, either way. Its contents were already saved, in the same form.

**Messages:** the game's messages appear in the screen's footer.

**Comparison:** `?inventoryUI=0` brings back all the old screens, the chest dialog included.

### Tests

**Smoke test,** new storage check:
- a drag moves the whole stack (40 stone);
- Shift-drag moves half back (20);
- the split chooser moves exactly 3 wood;
- the totals are unchanged;
- the vault refuses wood and takes half the gold on a Shift-drag.
- **Result:** pass.

**Real input,** `tools/panel_shots.gd`: real mouse events sent through Godot's input (the path a player's mouse takes) to the chest screen.
- a drag across moves all 48 stone;
- a Shift-drag back moves 24;
- right-click, −1, Move moves exactly 9 wood;
- a double-click moves the wood back;
- nothing is lost.
- **Result:** all pass.

**Layout:** at 1920×1080, 1280×720, 1024×768 and 1440×900, all 9 screens are on screen: **36 of 36**. The 9 screens are the workbench, forge, smokehouse, barracks, village, chest, chest with the split chooser open, saddlebags and vault. Before: 35 of 36, the old barracks at 1920×1080 being too wide.
- **Images:** `perf/panels/<screen>_<size>.jpg`, before | after.

**Draw calls of each new screen,** at 1280×720 on llvmpipe (`perf/panels/after.txt`):

| Screen | Draw calls |
|---|---|
| Vault | 14 |
| Chest | 13 |
| Chest with the split chooser | 20 |
| Saddlebags | 15 |
| Smokehouse | 14 |
| Workbench | 20 |
| Village | 28 |
| Forge | 44 |
| Barracks (three full columns) | 46 |

The same method gave a flat 9 for every old screen, which can't be right, so no before/after comparison is claimed for these.

**Smoke test, every mode,** after this work (`perf/panels/smoke-all-modes.txt`):

| Mode | Passed | Failed |
|---|---|---|
| Default | 366 | 0 |
| `--inventoryUI=0` | 365 | 0 (the storage check doesn't apply to the old screens) |
| `--characterUI=0` | 366 | 0 |
| `--hud=0` | 366 | 0 |
| `--effects=0` | 366 | 0 |
| `--weather=0` | 366 | 0 |
| `--ambience=0` | 366 | 0 |
| `--lod=0` | 364 | 0 |
| `--renderOpt=0` | 362 | 0 |
| `--roads=0` | 358 | 0 |
| `--terrain=0` | 360 | 0 |

**Browser:** a fresh web export runs the character and inventory browser tests with **no errors**.

**Download:** `index.pck` gzipped is 9,121,027 B, **+29 KB**, scripts only.

**Files added:**
- `game/scripts/hud_panel.gd`;
- `game/scripts/hud_storage.gd`;
- `game/tools/panel_shots.gd`;
- `perf/panels/`.

**Files changed:**
- `hud.gd`: routing, one screen at a time, `show_storage()`;
- `main.gd`: `_open_storage()`, `_storage_model()`, `_on_storage_action()`, `_store_move()`;
- `smoke_test.gd`: the storage check.

**Not covered:**
- **The pack's own layout:** dragging to rearrange your own pack wasn't chosen; it would need a slot layout in the save.
- **No browser drag test:** there's no test of dragging in the browser, because it needs a chest built in a browser session. The native real-input test covers drag and drop.

## How to compare

- **Browser:** the game as usual (K opens the screen), then with `?characterUI=0` (the game before: no character screen).
- **Other screens and storage:** use a workbench, forge, smokehouse, barracks, village cottage, chest, vault or tame horse; `?inventoryUI=0` brings back the old screens.
- **Native:** `--characterUI=0`.
- **Screenshots and checks:** `godot --path last-light/game --script res://tools/character_shots.gd [-- --characterUI=0] [-- --measure-only]`.
- **Browser test:** `node perf/run_character_test.cjs "<url>?perf=1" <out>`.
