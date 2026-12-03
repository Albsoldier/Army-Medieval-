# Phase 8E: menus and settings

**Branch:** `claude/ui-8e-menus-settings`
**Base commit:** `b1b641d` ("Merge pull request #66 from Albsoldier/claude/fix-web-audio-buses"), the head of `main` when this phase started.

The earlier phases were checked in that base rather than assumed:

| Phase | Merged as | Present in the base |
|---|---|---|
| 8A | #62 | `hud_status.gd` |
| 8B | #63 | `hud_inventory.gd` |
| 8C (with the restyled panels) | #64 | `hud_character.gd`, `hud_panel.gd`, `hud_storage.gd` |
| 8D | #65 | `hud_build.gd`, `hud_building.gd`, `hud_army.gd`, `hud_soldiers.gd` |

The web audio fix (#66) is also in the base. The working tree was clean when the branch was made.

**Comparison switch:** `?menusUI=0` in the browser, or `--menusUI=0` natively. It brings back the previous menus and their behaviour:
- the welcome dialog on a first visit;
- straight into the game on later visits;
- the old Paused, Settings and Start over dialogs.

Nothing is merged and there is no pull request. The work stops here for review.

---

## What the game had before

I inspected the game before building anything. What it had:

| | Before | Supported by the game? |
|---|---|---|
| **Main menu** | **None.** A first visit showed one dialog ("Islander": your name, Begin, "I have an account" when online). A returning player went **straight into the game**. | There was nothing to navigate to: one island, one survivor, one save. |
| **Pause** | A dialog: Resume, Save now, Account, Settings, Start over. While any screen is open the game stands still (`hud.is_modal()` stops `_process`'s gameplay). | Yes. |
| **Settings** | A row of text buttons: Sound on/off, Music on/off, Ambience on/off, Weather effects full/light. All are kept in `user://settings.cfg`. | Yes. Two more settings already existed with no menu control: **ambience volume** (`ambience.set_volume_db`, saved) and the **camera view** (`set_first_person`, saved, V key). |
| **Save / load** | One save per browser (`user://save.json`). It autosaves every 6 s, at dawn and when the page closes; "Save now" in the pause dialog; a server copy when online; Start over erases it after asking. | One slot. Loading is the scene reload the game already uses (Start over, a newer save from another browser, logging in). |
| **Resolution / display** | The game fills its window or tab. The interface scales by `canvas_items` from 1280×720. | **No resolution or fullscreen setting exists.** |
| **Key rebinding** | Keys are fixed in `_setup_input()`. | **No.** |
| **Separate effect and music volumes** | On/off only. | **No.** Only ambience has a volume. |

---

## What was implemented

Everything is one new view, `hud_menus.gd`. It uses the drawing base from 8D (`hud_draw.gd`):
- the leather-and-iron frame, Cinzel titles, gold focus outlines and icons from the shared atlas;
- drawing in passes;
- redrawing only when something changes.

Each screen is a model built by `main.gd` from the game's own values. Every button sends an action that calls **the function the old dialog called**.

### Part 1: title screen

![Title, before and after](perf/menus/compare_title_new.jpg)

- **First visit:**
  - the title **LAST LIGHT** with a faint ember glow (drawn once; no animation);
  - the game's own opening words ("You wake on the cold sand of …");
  - the name field, with **Begin** (Enter in the field also begins), **I have an account** (only when online, as before) and **Settings**.
- **Returning player:** previously the game started at once; now the title shows first, with:
  - **Continue**, showing the day and when it was last saved;
  - **Save and load**, **Settings**, and **Account** (when online).
  - Continue calls the same `_begin_run()` the game called before.
  - `?menusUI=0` keeps the old behaviour of starting at once.
- **Main menu:** from the pause menu this saves first, then shows this screen. Continue resumes.
- **Behind it:** the island, dimmed; the title screen dims it more.

![Returning player](perf/menus/after_title_return_1280x720.jpg)

### Part 2: pause menu

![Pause, before and after](perf/menus/compare_pause.jpg)

- **Resume** (Esc).
- **Save game**, showing when it last saved.
- **Load game**, which opens the save screen.
- **Settings**.
- **Account** (online only, as before).
- **Main menu**, which saves first.
- **The game is paused while it's open:** the same `is_modal()` pause as before, now covering the menus too. Time, movement, AI and autosave all stop. The smoke test and the input test check this.
- **No keys or clicks reach the game:**
  - The menu takes every key (`hud._input`), and the full-screen view takes every click.
  - A click or Space on a button never attacks; checked with real input.
- **Start over** moved from the pause row to the save screen, next to Load. It still asks first, with the same text.

### Part 3: settings

![Settings, before and after](perf/menus/compare_settings_audio.jpg)

Three tabs:

**Sound**
- Sound effects, Music and Ambience on/off.
- **Ambience volume** as a slider from −40 to +6 dB. It was already a saved setting with no control.
- Drag or click the slider, or use Left/Right in 2 dB steps.

**Graphics**
- **Weather effects:** Full or Light.
- **Camera:** Strategy or First person (the V key's setting).
- Two information rows with no controls: *Display* ("Fills the browser tab or window; the interface scales with it. No separate resolution.") and *Renderer*.

![Graphics](perf/menus/after_settings_graphics_1280x720.jpg)

**Controls**
- Every key, read from Godot's `InputMap`, so it always matches the game.
- Says plainly that keys can't be changed.

![Controls](perf/menus/after_settings_controls_1280x720.jpg)

**How the settings are wired:**

| Control | Function it calls |
|---|---|
| Sound effects | `audio.set_sound` |
| Music | `audio.set_music` |
| Ambience | `ambience.set_enabled` |
| Ambience volume | `ambience.set_volume_db` |
| Weather effects | `set_atmosphere_light` |
| Camera | `set_first_person` |

Each function saves to `user://settings.cfg` as before, so the settings persist. That's checked natively and in the browser: Sound and Music stayed off after a reload.

### Part 4: save and load

![Save screen](perf/menus/after_saves_1280x720.jpg)

**The save card** shows what is in `save.json`:
- the survivor's name, the island and the day;
- when it was saved, as "N minutes ago" plus the date and time;
- how many full days this survivor has lived;
- health, army size and buildings;
- where it's backed up: only this browser, the island server under the account name, or the server without an account.

**Save now**
- Writes the save through `save_game()`.
- Then reads the file back to confirm it, showing "Game saved." in green, or "Couldn't save: this browser may be blocking storage." in red.
- It doesn't ask first. It replaces the save with **the same game**, which the automatic save already does every 6 seconds. The screen says so.

**Load**
- **Asks first:** "The game goes back to your save from … Anything you did since then is lost."
- Then reloads it the way the game already reloads (Start over, a newer save from another browser). Autosave is stopped first, so nothing overwrites the save on the way out.

**Start over**
- **Asks first**, with the game's own wording, then calls `_on_start_over` unchanged.
- Cancel is highlighted by default on both confirmations.

**The save format is unchanged.** `save_game.gd`, the save's fields and `save_game()` are untouched; the save screen only reads.

![Confirmation](perf/menus/compare_confirm.jpg)

### Part 5: look, keyboard and sizes

- **Look:** one visual identity across all screens: leather panels, iron rivets, Cinzel gold titles, parchment for the save card, and the HUD's icons plus five new ones (cog, scroll, door, person, horn).
- **Keyboard:**
  - Up, Down and Tab move between buttons; Left and Right change a setting.
  - Enter or Space choose; Esc goes back (Settings or Save → the menu you came from; Pause → resume).
  - The hint at the bottom of each screen says this in words: the web build's font has no arrow glyphs, which first showed as boxes in the browser and were then replaced.
- **Mouse:** hover highlights, and every button has a tooltip.
- **Sizes:** all 32 screens are fully on screen at 1920×1080, 1280×720, 1024×768 and 1440×900. In the browser the pause menu was also checked at 1600×900, 1366×768 and 1680×1050.

---

## What isn't supported

These were reported rather than imitated:

- **Several save slots, or loading another save.** The game has one save per browser (one island, one survivor), so the save screen shows that one.
- **Resolution, fullscreen or window mode.** These aren't in the project. The game fills its tab, and the Display row says so.
- **Key rebinding.** There's no rebinding system; the Controls tab lists the keys and says they can't be changed.
- **Separate volume for sound effects or music.** Only on/off exists. Ambience has a volume, and it now has a slider.
- **Quit.** It's a browser game, so there's nothing to quit to; the tab closes.
- **A separate main-menu scene.** The title screen sits over the paused island, as the welcome dialog did. "Main menu" saves first and shows it; nothing is unloaded.
- **Animated menu effects.** Left out on purpose. The title's glow is drawn once, and no menu redraws while nothing changes.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/hud_menus.gd` | **New.** Title, pause, settings (three tabs), save screen and confirmation. Keyboard and mouse, slider, name field. |
| `game/scripts/hud.gd` | The `menusUI` switch. `show_menu`, `hide_menu`, `is_menu_open`, `menu_screen`, `menu_message`, `menu_name`. `is_modal()` now covers menus. Menus take every key. `_choose(0)` also starts from the title screen, so the existing tools still start the game. |
| `game/scripts/hud_icons.gd` | Five menu icons. |
| `game/scripts/main.gd` | **Startup:** the title screen. **Hooks:** `_show_welcome` and `_open_menu` route to the new screens unless `menusUI=0`. **New:** the models (`_title_model`, `_pause_model`, `_settings_model`, `_saves_model`) and `_on_menu_action`. Each action calls an existing function: `save_game`, `audio.set_sound` and `set_music`, `ambience.set_enabled` and `set_volume_db`, `set_atmosphere_light`, `set_first_person`, `_open_account`, `_on_start_over`, `_begin_run`, the scene reload. |
| `game/tools/menus_shots.gd` | **New.** Screenshots at four sizes, layout, draw calls, redraws, and a real-input test. |
| `game/tools/smoke_test.gd` | 8E check. |
| `perf/run_menus_test.cjs` | **New.** Browser test, keyboard-driven, which also measures the sound that actually plays. |
| `perf/menus/` | Screenshots, comparisons, measurements, smoke and browser results. |

**Untouched:**
- gameplay, balance, combat, AI, movement and world generation;
- networking, the backend and accounts (the old account dialogs open over the menus);
- `save_game.gd` and the save's format.

---

## Test results

### Smoke test

**Default** (`perf/menus/smoke-default.txt`), **369 passed**. The new check passes: the pause menu stops time; settings apply (the SFX bus mute, the Ambient bus volume) and are written to `settings.cfg`; Save writes the save and the save screen shows it; Load and Start over ask first; Resume resumes; no random numbers or items change.

**`--menusUI=0`** (`perf/menus/smoke-menusUI0.txt`), **369 passed**, including "the pause menu is the old dialog".

**Both modes:** the same **3 grass checks fail** as on unchanged `main` (shown on `3d1f8c2` in the 8D report). They predate this phase.

### Real keys and clicks, native (`perf/menus/after.txt`, `MENU_INPUT`)

**18 of 18 pass:**
- **Pausing:** Esc opens the pause menu, and the game stands still while it's open (time and position, even with W held). Space on Resume resumes without attacking, and clicks never attack.
- **Settings:** the arrow keys and Enter reach Settings, and toggle Sound effects by keys. The setting persists to `settings.cfg`. The slider sets the Ambient bus by a click and by the Left key. Weather effects applies on click.
- **Navigation:** Esc goes back from Settings to Pause.
- **Saving and loading:**
  - a Save click writes a newer save and says "Game saved.";
  - the save screen shows the slot;
  - Load asks first, and Cancel returns;
  - Start over → Esc keeps the save.
- **Main menu:** it shows the title, Continue resumes, and the game runs again.

The test found a real bug, which is fixed. The "Couldn't save" message compared save times exactly, but a save's time loses microseconds going through JSON, so every save would have claimed to fail. It now allows for that rounding.

### Browser: Chromium, WebGL 2, software renderer (llvmpipe), not a GPU

`perf/run_menus_test.cjs` on the web export. The new build was driven by the keyboard; the old build only to its pause dialog (see below).

**New** (`perf/menus/browser-new.json`). It typed a name and pressed Enter, then went Esc → Settings → Sound off and Music off → Esc → Load game → Load → confirm → the page's game reloads → Continue → Sound and Music back on.

| Moment | Audio level at the page's Web Audio output |
|---|---|
| Playing | 0.085 |
| Sound and Music **off** | **0** |
| After **Load** reloaded the save | **0** (the setting was kept) |
| After **Continue** | **0** |
| Back on | 0.085 |

- The title screen came back after Load with "Welcome back, Tester", showing that Load reloaded the save.
- **Console:** no errors from the menus. The only messages are the renderer's "material is null" lines, which come with **any** scene reload. The same reload with `--menusUI=0` printed 96 of them natively, so they predate this phase.
- **Bug found and fixed:** the first browser run showed one error of ours. Load reloads the scene in the middle of a key press, and the key was then marked as handled outside the tree.

**`?menusUI=0`** (`perf/menus/browser-old.json`): the old welcome and pause dialogs, **0 errors**. The old build had no Settings or Save screens to drive, so its sound and Load steps weren't run.

**Screenshots:** `perf/menus/browser-new-*.jpg` and `browser-old-*.jpg`, including the pause menu at 7 browser sizes.

### What wasn't tested

- **Logging in from the title screen, and the Account screen.** There's no island server in this environment, so `api.is_online()` is false and those buttons are hidden, as they were before. They open the old account dialogs, which are unchanged.
- **The "Couldn't save" error.** It wasn't triggered, because storage can't be blocked here. The success path was checked.
- **An old save file loaded by the new menus.** Not tested separately, because the save is read with the unchanged `_save_fits()` and its format is untouched.

---

## Performance and memory

All figures are from the software renderer (llvmpipe), not a GPU.

### Draw calls

Each screen was measured by showing and hiding it, at 1280×720, using the median of three (`MENU_PERF`):

| Screen | Draw calls |
|---|---|
| Title (first visit) | 11 |
| Title (returning) | 8 |
| Pause | 8 |
| Settings tabs | 8–9 |
| Save screen | 9 |
| Confirmation | 8 |

**Whole frame:**

| Where | Before | After |
|---|---|---|
| Native | 344–351 | 342–348 |
| Browser, pause open | 353 | 346 |

### Per-frame work

- Each screen redraws **once in 60 frames** while nothing changes (a hover when the mouse first moves).
- No screen redraws every frame, and there's no animation.
- The models are built only when a screen opens or a setting changes.

### Memory and download

- **Browser video memory** (overlay, pause open): **60.5 MB** against **57.7 MB** before, so +2.8 MB. This most likely comes from the icon atlas growing a row (66 icons, 512×576) and the font cache holding the title's large glyphs. The split was not measured.
- **Browser JS heap:** 100–186 MB across runs. It's too noisy to compare.
- **Download:** `index.pck` gzipped is **9,188,499 B**, about **+27 KB** against the 8D build. Scripts and SVG icons only.

---

## Known issues

- **Grass smoke checks:** the 3 grass checks fail on unchanged `main` too. This predates 8E.
- **Returning players see the title first.** Previously they went straight into the game; this phase adds one Continue press, which is what a main menu with "Continue" means. `?menusUI=0` restores the old start.
- **Account and login dialogs** still use the old dialog style over the new menus. Restyling them was beyond this phase, and they couldn't be tested offline.
- **Save now doesn't ask first.** It writes the same game's own save, which the automatic save rewrites every 6 seconds anyway. Load and Start over always ask, and Cancel is the default.
- **The Display info row** is shortened to fit. It has a tooltip.
- **Renderer messages on reload:** the "material is null" lines come with any scene reload. They come from Godot and the game's reload, not the menus.

---

## How to compare

- **Browser:** add `?menusUI=0` to the URL.
- **Native:** pass `--menusUI=0` after `--`.
- **Screenshot tool:**

```bash
xvfb-run -a -s "-screen 0 1920x1200x24" godot --path last-light/game --rendering-driver opengl3 --script res://tools/menus_shots.gd -- [--menusUI=0]
```
