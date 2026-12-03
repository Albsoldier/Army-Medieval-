# Phase 8B: inventory and equipment interface

## Git baseline and branch

- **Baseline:** `main` at `75c6481`, the merge of #62. **Phase 8A is integrated**, so this phase matches its status strip.
- **Branch:** `claude/inventory-8b`.
- **Working tree:** clean, with no open pull requests.
- **Status:** not merged, and there's no pull request. It's waiting for your review.

## 1. The inventory before (what exists)

**Data (unchanged by this phase)**
- **The pack:** `player.inventory`, one dictionary of counts for 14 kinds of item: wood, stone, berries, raw, cooked and smoked meat, bread, wheat, iron ore, iron, steel, wolf hide, healing salve and gold.
- **No limits:** there is no capacity, no slots, no stack limits or splitting, and no item weight.
- **Gear:**
  - **In hand:** `player.equipped`, one of hands, spear, axe, pickaxe or sword (the 1–5 hotbar).
  - **Spear and sword:** tiers from `gear.gd` (wooden → gilded), with damage values, plus reach and swing speed constants.
  - **Armour:** one piece, as an `armour_tier` (hide → gilded), with the share of each bite it stops and how much it keeps out the cold. It can be worn or packed (`armour_on`).
  - **Lantern:** lit or shuttered. **Torch:** a timer.
  - **Saddlebags:** only while riding.
- **No other gear:** the player has no shield, helmet, off-hand or other slot. Shields belong to soldiers only.
- **No item durability.**

**The screen**
- **Built by:** `main._open_inventory()`, as rows of text and buttons, through `hud.show_inventory()`.
- **Left, Supplies:** 12 items with "× n", and Eat or Use buttons.
- **Right, Weapons and tools:** Equip, Put away, Take off and Shutter buttons, then Crafting (campfire, torch, wooden and flint spears).
- **Actions:** every button sends an action string to `_on_inventory_action()`, which does the work: eat, salve, equip, armour, lantern, craft, make, bags.
- **Interaction:** select-and-click only. **There's no drag-and-drop.**
- **Gaps:** bread and wheat were missing from Supplies, even though bread can be eaten (`_eat_item` handles it).
- **Failure messages:** they appear as toasts, which the panel partly covers.

**Look:** Godot's default theme and font, with a dark panel. The same panel (`show_panel`) is reused by the workbench, forge, smokehouse, barracks, village, vault and horse.

## 2. What Phase 8B adds

**Presentation only.**
- **Unchanged:** the inventory data, item behaviour, equipment restrictions, recipes, saves, networking and the backend.
- **Same actions:** every button on the new screen sends one of the actions the old one did, to the same `_on_inventory_action()`.
- **Comparison switch:** `?inventoryUI=0` (or `--inventoryUI=0`) is the inventory before, exactly.

### The screen (`scripts/hud_inventory.gd`)

The panel is 980 × 540 at 1280×720 (the window scales it), centred. It uses 8A's dark leather, bronze edge and rivets, with Cinzel headings and a parchment card.

| Area | What it shows | Interaction |
|---|---|---|
| **Equipment** (left) | <ul><li>**In hand:** the tool's icon and name, with its damage for a spear or sword.</li><li>**Armour:** tier name, "Stops 45% of every bite", worn or packed.</li><li>**Light:** the lantern (lit or shuttered) or a torch with its seconds left.</li><li>**Saddlebags:** while riding.</li><li>**Empty slots:** greyed, with a hint ("Made at a workbench or a forge").</li></ul> | Click a slot to see it on the card, with its action (Take off / Wear, Shutter / Light, Open). |
| **Weapons and tools** (left, below) | The five hotbar tools with their keys. The one in hand is framed in gold; ones you don't own are dimmed. | Click a tool to take it in hand, or click the one in hand to put it away, exactly as keys 1–5 do. |
| **Pack** (middle) | A 5 × 3 grid with one slot per kind of item you carry (at most 14), icon and count. Empty slots are dark and recessed. | <ul><li>**Click:** select it (gold frame), with details on the card.</li><li>**Double-click:** eat or use it.</li><li>**Hover:** a tooltip with name, count and category.</li></ul> |
| **Craft by hand** (middle, below) | The four hand recipes, each with its cost as icon and count. Counts you're short of are red; things you already have read "Owned" or "Lit". | Click to see it on the card (needs as have/need, green or red), or Craft. |
| **Card** (right, parchment) | <ul><li>**Header:** icon, name, and category with count (or stats).</li><li>**Description:** what it is and does, from the game's own code.</li><li>**Used for:** the recipes and buildings that cost it.</li><li>**Action button:** at the bottom, with the reason when it's disabled ("You're not hurt.").</li></ul> | The button sends the action. |
| **Footer** | Messages from the game while the screen is open, such as "A torch needs 2 wood." Before, these were toasts the panel covered. | — |

**What the card says, all from existing data**
- **Food:** the numbers in `_eat_item()`. For example, smoked meat gives "+45 hunger, +5 sanity", and raw meat gives "+12 hunger, but −8 sanity and 3 damage".
- **Salve:** `_use_salve()`'s +30 health.
- **Materials:** where they come from, using the station recipes' own text ("an axe in your hand gets 20 a hit").
- **"Used for":** listed from `RECIPES`, `Structure.RECIPES`, `gear.gd` and `Structure.TYPES`.
- **Weapons:** damage from `gear.gd`, plus reach and strike interval from its constants.
- **Armour:** bite reduction and warmth.
- **Lantern and torch:** what they actually do in `_tick_needs` (sanity, and the cold for the torch).
- **No made-up numbers:** no durability, weight, rarity or other statistic is shown, because the game has none.

### Interactions kept, and the old screen's gaps
- **Kept:** selection, equipping and putting away, wearing and taking off, the lantern, eating, the salve, crafting, the saddlebags, and the keys (1–5, I, Tab, Esc).
- **Bread and wheat:** now shown, because they're in the pack. Bread gets the Eat action that `_on_inventory_action("eat:bread")` already handled; wheat has no action, as before.
- **Not added, because they don't exist in the game:** drag-and-drop, moving items, stacking and splitting stacks, capacity, and new equipment slots.
- **Failed actions:** each still gives the game's own message, now also in the screen's footer. Disabled buttons show why when there's a reason.

### Icons (`scripts/hud_icons.gd`)

- **Added to 8A's atlas:** 7 original icons for hands, spear, sword, axe, pickaxe, cuirass (chest armour) and saddlebags.
- **Reused:** 8A's 14 resource icons, plus fire, torch, lantern and backpack.
- **Atlas:** 40 icons in the same single 512 × 320 texture, so there are no new files.
- **Bows and arrows:** the player has none (only soldier archers), so there's no icon.

### Other screens
- **Stations, barracks, village, vault and horse:** they still use the old panel (out of scope).
- **Opening one** while the new inventory is showing now replaces it, so the two never overlap.

## 3. Files changed

| File | Change |
|---|---|
| `game/scripts/hud_inventory.gd` | **New.** The inventory and equipment screen |
| `game/scripts/hud_icons.gd` | 7 equipment icons |
| `game/scripts/hud.gd` | `?inventoryUI=0`; `show_inventory_view()`; open, close and keys for the new screen; toasts mirrored in its footer; a station panel replaces it |
| `game/scripts/main.gd` | `_inventory_model()`: the pack, gear, equipment and recipes as data, plus `ITEM_CATEGORY` and `ITEM_ABOUT` text. `_open_inventory()` uses the new screen unless `?inventoryUI=0`. No gameplay change: every action still goes through `_on_inventory_action()` |
| `game/tools/inventory_shots.gd` | **New.** 7 sizes × 4 situations; layout check; draw calls, memory and redraws; clicks on the drawn screen |
| `game/tools/smoke_test.gd` | 8B check |
| `perf/run_inventory_test.cjs` | **New.** Browser test: open with I, resize, close with Esc, errors |
| `perf/inventory/` | Screenshots, layout and performance results, browser test, smoke results |

## 4. Interaction tests

**Smoke test,** 8B check, default mode, run through the screen:

| Check | Result |
|---|---|
| The pack shows each item with exactly its count, none missing | Pass |
| A click on the axe tile takes it in hand (and a click on the tool in hand puts it away) | Pass |
| Eating berries from the screen takes exactly one, and the screen updates | Pass |
| A torch craft with 1 wood changes nothing, and the footer says "A torch needs 2 wood." | Pass |
| Closing the screen loses nothing | Pass |
| `--inventoryUI=0`: the old list and buttons | Pass |

**The existing inventory checks,** run on the new screen and on the old:
- the inventory offers equip, eat and armour;
- eating from the inventory;
- equipping;
- armour off and on (and its look on the model);
- crafting and making gear;
- every save, reload and item check.

**Rendered clicks.** `tools/inventory_shots.gd` (native, rendered) clicks the drawn screen like a player:
- a tool tile equips;
- a double-click on berries eats one;
- the card's button takes the armour off and puts it back on.

All four pass.

**Smoke test, every mode** (`perf/inventory/smoke-all-modes.txt`):

| Mode | Passed | Failed |
|---|---|---|
| Default | 364 | 0 |
| `--inventoryUI=0` | 364 | 0 |
| `--hud=0` | 364 | 0 |
| `--effects=0` | 364 | 0 |
| `--weather=0` | 364 | 0 |
| `--ambience=0` | 364 | 0 |
| `--lod=0` | 362 | 0 |
| `--renderOpt=0` | 360 | 0 |
| `--roads=0` | 356 | 0 |
| `--terrain=0` | 358 | 0 |

**Not affected:**
- **Save/load:** no save fields changed, and reload is checked.
- **Multiplayer synchronisation:** the game is single-player; the server keeps the leaderboard, graves, notes and saves.
- **Backend:** no changes.

## 5. Responsive layout

`tools/inventory_shots.gd` covers these sizes, each in four situations (early, mid-game, late and a failed craft):
- **16:9:** 1920×1080, 1600×900, 1366×768, 1280×720.
- **4:3:** 1024×768.
- **16:10:** 1440×900, 1680×1050.

| | Inventory entirely on screen |
|---|---|
| Before (`?inventoryUI=0`) | 28 of 28 (it was already on screen) |
| After | **28 of 28** |

- **Fits everywhere:** the game's width is never under 1280 units at any window shape, so the 980-wide panel always fits.
- **Taller windows:** at 4:3 and 16:10 it's centred with more of the game visible above and below.
- **The game stays visible:** a margin around the panel, with no dimming behind it.
- **Tooltips:** Godot places them inside the window.
- **Before/after images:** `perf/inventory/<situation>_<size>.jpg`.

**In the browser** (`perf/run_inventory_test.cjs`, Chromium + ANGLE):
- **Opening:** the game started and the inventory opened with I.
- **Resizing:** the page resized through all seven sizes, with the screen following each.
- **Closing:** it closed with Escape.
- **Errors:** none, so no missing textures or fonts. Screenshots are in `perf/inventory/browser/`.

**Readability at 1024×768:** the game scales the whole interface to 80% there, so the smallest text (11 px) shows at about 9 px. It's readable but small (section 8).

## 6. Performance

> **Software renderer only.** Measured natively on Godot 4.4.1 Compatibility on **llvmpipe** (no real GPU was available), in the late situation at 1280×720.

**Method:** the inventory shown, then hidden, then shown again, five times, with the game paused behind it as it is while the inventory is open, so the world draws the same each time. Data: `perf/inventory/perf.json`.

| | Before (`?inventoryUI=0`) | After |
|---|---|---|
| **Inventory draw calls** (median of 5) | **80** | **33** (−47, −59%) |
| Redraws while open and idle | — (a tree of Labels and Buttons) | 1 in 20 frames (only when its data, the selection or the pointer's slot changes) |
| Texture memory | 21.1 MB | 21.6 MB (+0.5 MB, the heading font at more sizes) |
| Frame time open (llvmpipe) | 537 ms | 540 ms (the same, within noise) |

**How it stays light**
- **Drawing:** one Control, drawn in passes by texture (filled rectangles, then the shared icon atlas, then text, one font at a time), as 8A's strip is.
- **No per-frame cost:** no per-frame processing (it runs only for the 4 s a footer message shows), no shaders, and style boxes made once.
- **One texture:** every icon comes from 8A's atlas.

**Download**
- **`index.pck` gzipped:** 9,048,582 → 9,070,230 B (**+21.1 KB**). Raw: +22.4 KB.
- **What it is:** scripts only. The new icons are drawn from code into the existing atlas.

## 7. Browser and native results

| Check | Result |
|---|---|
| Native, Godot 4.4.1 Compatibility (Linux, llvmpipe) | Runs. Screenshots, clicks, measurements and the smoke test are free of script errors. |
| Browser WebGL 2 (Chromium, ANGLE on llvmpipe) | Exported and runs. Inventory opened, resized, closed; **no errors**. |
| Fonts and icons in the web build | Shown, no errors |
| Windows export | **Not available** (only a Web export preset and web templates here) |
| Real GPU | **Not available** |

## 8. Known limitations

- **No drag-and-drop, splitting or moving items:** the game has no slots, capacity or stacks to arrange. The grid shows one slot per kind of item, in a fixed order (food, medicine, materials, treasure).
- **No shield, helmet or off-hand slots:** the player has none. Armour is one piece, shown as chest armour.
- **Small screens:** at 1024×768 the screen's smallest text is about 9 px, because of the project's height-based scaling (as with the HUD).
- **Other panels keep the old look:** stations, barracks, village, vault and horse still use the old panel.
- **No live countdown:** while the screen is open, the torch's seconds update only when it refreshes (after any action), as the old list did.
- **No real-GPU or Windows measurements.**

## 9. Recommendations for Phase 8C

1. **Restyle the station screens** (workbench, forge, smokehouse) with this layout: recipe list, parchment card, and costs as icons. They share `show_panel()` with the barracks, village, vault and horse, which could follow.
2. **Chests and saddlebags as two grids,** the chest's and the pack's, using the same slots. Storing and taking would still be the existing "Store everything" and "Take everything" actions.
3. **Dialogs:** pause menu, death and leaderboard in the same leather and parchment style.
4. **A UI scale setting** for small or 4:3 screens (also recommended in 8A).
5. **Inventory signals:** if the player gains an `inventory_changed` signal (a small gameplay-code change, for its own reviewed step), the open screen could refresh itself, for the torch countdown and for items gained while it's open.
6. **A real-GPU check** of the HUD and inventory draw calls.

## How to compare

- **Browser:** the game as usual, then with `?inventoryUI=0` (the inventory before). Press I to open it.
- **Native:** `--inventoryUI=0`.
- **Screenshots and measurements:** `godot --path last-light/game --script res://tools/inventory_shots.gd [-- --inventoryUI=0] [-- --measure-only]`.
- **Browser test:** `node perf/run_inventory_test.cjs "<url>?perf=1" <out>`.
