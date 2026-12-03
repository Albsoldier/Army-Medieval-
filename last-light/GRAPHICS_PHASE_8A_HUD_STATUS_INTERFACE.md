# Phase 8A: HUD and status interface

## Git baseline and branch

- **Baseline:** `main` at `5a16018` (the merge of #61; 6A to 6E are all in).
- **Branch:** `claude/hud-8a`.
- **Working tree:** clean, with no open pull requests.
- **Status:** not merged, and there's no pull request. It's waiting for your review.

## 1. The HUD before (what existed)

**Code**
- `scripts/hud.gd` (a `CanvasLayer`) builds the whole interface in code. There's no scene, theme, font file or icon image.
- **Fonts:** Godot's built-in default font throughout.
- **Icons:** three need icons and a backpack, drawn with lines and circles.

**What it showed**
- **Status card, top left.** A 348 × ~260–530 px box (at 1280×720) holding:
  - the island name and the day line;
  - HEALTH and STAMINA as flat bars;
  - "Survival status" with three round gauges (hunger, warmth, sanity) and a backpack button;
  - the pack as wrapping text ("Wood 14  Stone 6 …");
  - the gear, army and village as more text lines;
  - the connection line.
- **Everything else:** the hotbar at the bottom centre, the minimap at the top right, the controls list under it, toasts at the bottom left, the hint line, dialogs, the inventory and the island map.

**How values reach it**
- The player script has no signals: `health`, `stamina`, `hunger`, `warmth` and `sanity` are plain values changed by `main.gd`.
- **Once a frame:** `main._refresh_hud()` calls `hud.update_stats(...)` with them, with the maxima (100, `Player.MAX_STAMINA`) and the pack as a string.
- **Redrawn every frame:** the card (`queue_redraw()` in `_process`), whether anything changed or not.

**Damage feedback**
- **Hits:** `main._hurt()` calls `hud.flash()` for hits of 5 or more, which is a full-screen red flash at 35%.
- **Low health:** below 25% the bar flickered quickly (`sin(t/120 ms)`).
- **Healing:** there was no feedback for healing or for running out of stamina.

**Problems the screenshots show** (section 5)
- **Controls panel:** at every size it runs off the bottom of the screen, and its widest line is cut off.
- **Toasts:** the bottom-left messages overlap the tall status card at 1280×720 and similar sizes.
- **Layout check:** 0 of 32 combinations passed.

**What is not in the game** (so it isn't shown, as the brief asks)
- buffs or debuffs with durations;
- poison or bleeding;
- an equipment durability or ammunition system;
- multiplayer play (the server only keeps the leaderboard, graves, notes and saves).

## 2. What Phase 8A adds

Everything here is presentation only. The HUD shows the values `main.gd` already passes it.
- **Not changed:** maximum health, damage, healing, death, stamina costs or regeneration, the pack, the economy, saves, networking, Cloudflare and Turso.
- **Comparison switch:** `?hud=0` (or `--hud=0`) is the HUD before, exactly.

### The status strip (`scripts/hud_status.gd`)

At your request, the panel is **one horizontal strip across the top** (64 px tall at 1280×720; the window scales it), not a box down the side. From left to right:

| Part | What it shows | Behaviour |
|---|---|---|
| Island and day | The island's name (Cinzel), then "Day 3 · Afternoon · Summer" | — |
| **Health** | A red bar in an iron frame, a heart icon, "72 / 100" | <ul><li>**Changes:** the fill eases to the value (fast down, slower up).</li><li>**Damage:** a hit leaves a pale "trail" of what it took, which drains after 0.45 s, and the frame flashes briefly.</li><li>**Healing:** a heal of 5 or more at once (a meal, a salve) glows green.</li><li>**Low health:** below 25% the frame pulses slowly and the screen edges glow faintly red.</li><li>**Zero health:** the bar is empty and the heart grey.</li></ul> |
| **Stamina** | A yellow-green bar, a boot icon, the value | <ul><li>**Changes:** it eases and leaves a short trail when spent.</li><li>**Running out:** the frame flashes when it hits 0.</li><li>**Winded:** while the game says you're out of breath (`player.is_winded()`, no sprinting until 25), it turns grey-amber and reads WINDED.</li><li>**Low:** a soft pulse below 25%.</li><li>**Regeneration:** follows the game's own recovery.</li></ul> |
| Needs | Hunger, warmth and sanity: an icon on a dark coin, ringed by how full it is | <ul><li>**Ring colour:** gold, then amber below 50%, red below 25%.</li><li>**Tooltips:** each gives the need's real rules (see below).</li></ul> |
| Backpack | Opens the inventory (I), as before | — |
| **Conditions** | Icons for the conditions that hold now (list below), in two rows | <ul><li>**Bad ones:** red frames.</li><li>**Tooltips:** each explains the condition.</li><li>**Torch:** shows its seconds left.</li></ul> |
| **Resources** | An icon and count for each of the pack's items, in two rows | <ul><li>**Always shown:** wood, stone, berries, raw meat and cooked meat (as before).</li><li>**Shown when you have some:** smoked meat, bread, wheat, iron ore, iron, steel, hide, salve and gold.</li><li>**Changes:** a "+3" or "−2" floats up and fades over 1.4 s.</li></ul> |
| Under the strip | One line: gear, then army, then village (the same text as before), then the connection line | — |

**Need tooltips,** taken from the game's rules:
- **Hunger:** below 20% stamina recovers at half speed; at 0 you starve.
- **Warmth:** at 0 the cold hurts.
- **Sanity:** darkness wears it down; at 0 madness hurts.

**Conditions,** each one a rule the game already has (`main._hud_detail()`; nothing new is decided):

| Condition | When |
|---|---|
| Recovering | Health under 100 while hunger > 50, warmth > 30 and sanity > 20 (`_tick_needs`) |
| By a fire | Within a lit campfire's radius (`_near_lit_fire`) |
| Torch | `torch_time > 0`, with the seconds left |
| Lantern | `player.lantern_lit()` |
| Armour | Armour owned and worn (`armour_on`) |
| Riding | On a horse |
| Afloat | On a boat |
| Winded | `player.is_winded()` |
| Hungry | Hunger < 20 (stamina regenerates at half speed) |
| Starving | Hunger 0 (losing health) |
| Freezing | Warmth 0 (losing health) |
| Losing your mind | Sanity 0 (losing health) |

### Damage feedback

The full-screen red flash becomes a **red glow at the screen's edges**.
- **Image:** a radial gradient, one texture and one quad.
- **Repeated hits don't strobe:** a hit while it still glows adds only a little, and it is capped at 60%. It fades in about 0.4 s.
- **Low health:** below 25% it breathes faintly (13–20%) as a warning.
- **Source:** the same `hud.flash()` call from `main._hurt()`, so the damage logic is unchanged.

### Icons (`scripts/hud_icons.gd`)

- **33 original icons,** drawn as SVG in code for Last Light (no outside art):
  - **Vitals:** health, stamina.
  - **Needs:** hunger, warmth, sanity.
  - **The 14 resources.**
  - **The 12 conditions.**
  - **The panel's own parts:** backpack, coin, rivet.
- **Style:** one muted palette with a dark outline, so they read over grass, snow, water and night.
- **One shared texture:** they are drawn once, at startup, into a single 512×320 texture with mipmaps (smooth when drawn small), so they batch.
- **Size:** no image files to download.

### Font

- **Cinzel Bold,** a Latin subset of 33 KB, for the island name and the WINDED tag only.
  - **Author:** The Cinzel Project Authors.
  - **Licence:** SIL Open Font License 1.1; see `fonts/CREDITS.md` and `fonts/Cinzel-OFL.txt`.
- **Everything else:** Godot's default font, chosen for legibility of numbers.

### Also restyled
- **Hotbar:** iron-framed slots in the same leather and bronze. With the new HUD it grows upwards if its text needs more room, so it never runs off the bottom of the screen.
- **Controls list:** the same frame and smaller type, so it fits on screen at every size (before, it ran off the bottom).

### Performance

- **Redrawn only when needed:** the strip redraws only when something it shows changes, at the precision it shows (a tenth of a point for the bars, half a percent for the rings), or while a short animation runs. Then it stops processing.
  - **Before:** the card redrew every frame.
  - **After:** in a steady scene, 2 redraws in 120 frames.
- **Drawn in passes by texture:** filled rectangles, then the icon atlas, then text, one font at a time.
  - **Outlines and lines:** thin filled rectangles.
  - **Coins and rivets:** atlas icons.
  - **Why:** each lone line or circle is a draw call of its own in this renderer.
- **No per-frame allocations:** style boxes are made once.
- **No shaders:** the HUD adds none.

## 3. Files changed

| File | Change |
|---|---|
| `game/scripts/hud_status.gd` | **New.** The status strip |
| `game/scripts/hud_icons.gd` | **New.** The icons and their shared atlas |
| `game/fonts/Cinzel-Bold.ttf`, `Cinzel-OFL.txt`, `CREDITS.md` | **New.** The heading font and its licence |
| `game/scripts/hud.gd` | `?hud=0`; builds the strip; edge vignette; iron hotbar; controls list fits on screen; `layout_boxes()` for the layout tests |
| `game/scripts/main.gd` | `_hud_detail()`: passes the HUD the pack, the gear, army and village line, and the conditions. No gameplay change |
| `game/scripts/perf_bench.gd` | `?hudbench=1`: village, 30 soldiers, combat, maximum zoom, window resizing; the HUD's draw calls, update time and redraws |
| `game/tools/hud_shots.gd` | **New.** 8 sizes × 4 situations, before/after, with a layout check |
| `game/tools/hud_drawcalls.gd` | **New.** The HUD's draw calls in all and by part |
| `game/tools/smoke_test.gd` | 8A check |
| `perf/run_hud_resize_test.cjs` | **New.** Browser resize test |
| `perf/hud/` | Screenshots, layout checks, benchmarks, draw calls, smoke results |

## 4. Health and stamina behaviour (verified)

The smoke test's 8A check, in the default mode:
- **Damage unchanged:** `main._hurt(10)` takes exactly 10 health (80 → 70), as before.
- **Feedback:** the edge glow starts and the bar's hit flash runs.
- **The panel follows the game:** it shows the player's health (to 0.06), a +3 stone change with its "+3", and the torch condition.
- **Healing:** a heal (70 → 95) glows.
- **Layout:** every HUD part is on screen.

**Behaviour already covered by the smoke test** (unchanged code, run in every mode):
- **Death:** the epitaph dialog opens.
- **Respawning:** it reloads the scene, so the HUD is built fresh with the saved values.
- **Stamina:** spending and recovering use the same functions, untouched.
- **Saves:** save and reload keep every value.

## 5. Responsive layout

**How the game scales**
- **Its setting:** `canvas_items` stretch with `expand`, from 1280×720.
- **What that means:** the interface scales with the window's height, and the usable width is never under 1280 units (wider screens get more width, taller ones more height).
- **The strip's anchors:** top left, 12 px in; the hotbar bottom centre; the minimap and controls list top right.
- **Overflow:** the strip measures itself, and if it would reach the minimap it puts the resources in a third row.

**Layout check.** `tools/hud_shots.gd` checks that every HUD part is on screen and no two overlap:
- **Sizes:** 1920×1080, 1600×900, 1366×768, 1280×720 (16:9); 1440×900, 1680×1050 (16:10); 1024×768, 800×600 (4:3).
- **Situations:** an ordinary day, a fight at low health and out of breath, a cold night with a torch, and a full pack with gear and an army.

| | Combinations with nothing off screen or overlapping |
|---|---|
| Before (`?hud=0`) | **0 of 32.** The controls list is off screen at every size; toasts overlap the card at 1280×720 and similar sizes. |
| After | **32 of 32** |

- **Data:** `perf/hud/layout-before.txt` and `layout-after.txt`.
- **Screenshots:** `perf/hud/<situation>_<size>.jpg`, before | after.

**In the browser** (`perf/run_hud_resize_test.cjs`, Chromium):
- **The run:** the game started, then the page resized through 1920×1080, 1600×900, 1366×768, 1280×720, 1024×768, 1440×900 and 800×600.
- **Result:** the HUD follows each size, with **no console errors**, so no missing textures or fonts. Screenshots are in `perf/hud/browser-resize/`.

**Readability at small sizes.** On 4:3 screens the game scales the whole interface down: 80% at 1024×768 and 62.5% at 800×600. This was already true of the HUD before, because it's the project's stretch setting. To compensate, the strip's smallest text was raised by a point. At 1024×768 it stays readable; at 800×600 it's small (section 8).

## 6. Performance

> **Software renderer only.** No real GPU was available; every figure is from **llvmpipe** (Mesa's CPU renderer). Frame times on it vary ±10–15%, and "GPU time" is CPU work. Draw calls, update times, redraws and memory are exact.

### The HUD's own cost

The HUD's draw calls are the frame with the HUD shown minus the frame with it hidden.
- **Data:** `tools/hud_drawcalls.gd` (`perf/hud/drawcalls.txt`) and `?hudbench=1`.

| | Before (`?hud=0`) | After |
|---|---|---|
| **HUD draw calls, all** (village, 1280×720, native) | **69** | **41** (−28, −41%) |
| … of which the status card or strip | 49 | 21 |
| … minimap / controls list / hotbar / hint / toasts | 7 / 2 / ~0 / ~0 / 0 | the same |
| HUD draw calls in the browser scenes (village, 30 soldiers, combat, maximum zoom) | 69–70 | 41–44 |
| Status redraws | every frame | **0.2–0.8 per second** in calm scenes; every frame only during a fight's animations (combat: 1.7–2.3 per second at llvmpipe's 1.5–2 fps) |
| The HUD's update (`_refresh_hud()` plus the HUD), per frame | browser 38–175 µs, native 31–50 µs | browser 58–97 µs, native 45–48 µs |
| Texture memory | 18.3–18.6 MB | 20.0–20.3 MB (**+1.7 MB**) |

**Where the extra texture memory goes**
- the icon atlas with mipmaps (~0.85 MB);
- the vignette gradient (0.25 MB);
- Cinzel's glyph cache.

While the window is resizing, the font is cached at several sizes (24.2 MB during that scene).

### Frame times

Data: `perf/hud/web-llvmpipe-hud-{old,new}.json` and `native-llvmpipe-hud-{old,new}.log`.

| Scene (browser, Chromium + ANGLE, llvmpipe) | p50 ms, before / after | p95 ms | Scene draw calls |
|---|---|---|---|
| Village | 667 / 635 | 1146 / 909 | 549 / 528 |
| Village, 30 soldiers | 762 / 770 | 879 / 819 | 610 / 582 |
| Combat (wolves, hits, sprinting) | 601 / 581 | 643 / 707 | 561 / 536 |
| Maximum zoom | 770 / 672 | 827 / 749 | 578 / 552 |

- **Frame times:** within this renderer's noise. The HUD is a tiny part of a 500–700 ms software frame.
- **Draw calls:** the scene's total falls by 21–28 in every scene.
- **Native window resizing** (the window cycling through four sizes four times a second): the HUD stayed at 44 draw calls, with no errors.

**The native pair's frame times aren't compared.** The `?hud=0` native run overlapped with my draw-call measurements, so its times are inflated (716 ms against 472 ms in the village). Its draw calls, update times and memory are unaffected and are used above.

### Download and loading

| | `main` (`5a16018`) | Branch | Change |
|---|---|---|---|
| `index.pck`, raw | 10,979,264 B | 11,026,672 B | **+46.3 KB** |
| `index.pck`, gzipped | 9,001,257 B | 9,048,582 B | **+46.2 KB** (the 33 KB font, the scripts) |
| Engine (`index.wasm.gz`) | 9,400,129 B | the same | — |
| Browser load to first frame | 15.5 s (`?hud=0`) | 15.3 s | within variation |

## 7. Browser and native results

| Check | Result |
|---|---|
| Godot 4.4.1 Compatibility, native Linux (llvmpipe) | Runs. Screenshots, benchmarks and the smoke test are free of script errors. |
| Browser WebGL 2 (Chromium, ANGLE on llvmpipe) | Runs. The benchmark and the resize test show **no errors**. |
| SVG icons in the web build | Drawn (the web template includes Godot's SVG support). |
| Font in the web build | Loaded, with no font errors. |
| Smoke test, every mode | See the table below. |
| Multiplayer | Not applicable. The game is single-player; the server keeps the leaderboard, graves, notes and saves, which the HUD doesn't touch. |
| Save/load, networking, Cloudflare Workers, Turso | Unchanged; save and reload are checked by the smoke test. |
| Windows export | **Not available** (only a Web export preset and web templates here). |
| Real GPU | **Not available.** |

**Smoke test** (`perf/hud/smoke-all-modes.txt`):

| Mode | Passed | Failed |
|---|---|---|
| Default | 363 | 0 |
| `--hud=0` | 363 | 0 |
| `--effects=0` | 363 | 0 |
| `--weather=0` | 363 | 0 |
| `--ambience=0` | 363 | 0 |
| `--lod=0` | 361 | 0 |
| `--renderOpt=0` | 359 | 0 |
| `--roads=0` | 355 | 0 |
| `--terrain=0` | 357 | 0 |

## 8. Known limitations

- **Small 4:3 windows:** at 800×600 everything in the interface is drawn at 62.5% by the project's stretch setting, so the strip's smallest text is about 7 px. 1024×768 is fine.
- **Very wide strips:** with a full pack, gear and many conditions at once, the strip uses a third row of resources and becomes 92 px tall instead of 64, rather than reaching the minimap.
- **Many conditions:** their icons share space; up to about 8 fit at 1280 wide before the resources wrap.
- **Values arrive by polling:** the player has no signals. Values still come every frame from `main._refresh_hud()`, but the HUD now redraws only on a visible change. Adding signals to the player would change gameplay code, so that was left.
- **Some text is still raw:** the gear, army and village line is the same text as before, on one line. It isn't broken into icons.
- **Dialogs and screens keep their old style:** the inventory, the island map and the dialogs were out of scope.
- **No real-GPU or Windows measurements.**

## 9. Recommendations for Phase 8B

1. **Inventory and crafting:** restyle them in the same leather and iron, using the same icon atlas. The 14 resource icons are already there.
2. **Signals:** give the player `health_changed`, `stamina_changed` and `inventory_changed` signals, so the HUD needn't be fed every frame. This is a small gameplay-code change, so it belongs in its own reviewed step.
3. **Hotbar icons:** add icons for hands, spear, axe, pickaxe and sword, in the same atlas.
4. **A UI scale setting:** let players on small or 4:3 screens enlarge the interface, rather than relying on the project's height-based scaling.
5. **Dialogs:** restyle them (pause menu, death, leaderboard) with the Cinzel heading.
6. **Real-GPU check:** with `?bench=1&perf=1&hudbench=1`.

## How to compare

- **Browser:** the game as usual, then the same with `?hud=0` (the HUD before).
- **Native:** `--hud=0`.
- **Benchmark:** `?bench=1&perf=1&hudbench=1`.
- **Screenshots:** `godot --path last-light/game --script res://tools/hud_shots.gd [-- --hud=0]`.
