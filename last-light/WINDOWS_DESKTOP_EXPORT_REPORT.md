# Windows desktop version (native Godot export)

Branch: `claude/windows-desktop-export`. Not merged, not deployed, not published or distributed. No backend change, no production data touched.

Last Light can now be built as a standalone Windows 10/11 x86_64 app with Godot 4.4.1's own Windows export: **`LastLight.exe`** plus **`LastLight.pck`** (the game data) in one folder. Opening `LastLight.exe` starts the game. No Electron, no Steam SDK. The browser version is unchanged and still exports and runs (section 8).

**Important limit of this environment:** the Windows executable was **built here but not run**. Wine installs but fails on any program in this container (`free(): invalid pointer`, even `wine cmd /c echo`). Everything was instead tested with the **same exported game data (`LastLight.pck`) run by the Linux build of the same Godot 4.4.1 engine**, plus the game's code natively. What remains is a first run on a real Windows PC (section 10).

## 1. Browser-specific code found

I searched every script for `JavaScriptBridge`, `JavaScriptObject`, `OS.has_feature("web")`, browser APIs and web-only startup logic.

| Where | What it does | On Windows |
|---|---|---|
| `api.gd` | reads `?api=` and `?mpdev=` from the page address | skipped; `--api=` / `--mpdev=1` command-line options already existed |
| `main.gd` page hooks | saves when the tab is hidden or closed (`pagehide`, `visibilitychange`, `beforeunload`) | skipped. **Gap found:** natively, closing the window saved locally but never uploaded to the cloud. Fixed (section 2). |
| `main.gd` room in address | puts the room or invitation in the address bar so a refresh rejoins | skipped (no address bar); rejoining by code still works |
| `main.gd`, `perf_overlay.gd`, `hud_netdebug.gd`, `ambience.gd`, `perf_bench.gd`, `gpu_validation.gd` | developer and test options read from the address, test hooks for browser tests | skipped; developer options also work as command-line options |
| `lobby_ui.gd` invite link | builds a web link | falls back to the invitation code, which players type in **Join**; copying uses the system clipboard |
| `net_client.gd` | a browser timer keeps the connection ticking in background tabs | skipped; natively the game never pauses in the background |
| `save_game.gd` | an immediate localStorage copy of the save (MP7 fix) | skipped; on Windows the save is a normal file, written at once |
| `main.gd` look copy | the PE1 look's localStorage copy | skipped; the profile file is used |

Everything browser-specific was already guarded by `OS.has_feature("web")`, so nothing stopped a native export.

**The real blockers were outside the code:**

- **No Windows export preset** existed; only "Web".
- **The server address isn't in the repository:** CI writes it into `project.godot` (`last_light/api/base_url`) just before the web export, from the repository variable `LAST_LIGHT_API_URL`. A Windows build needs the same step (section 5).
- **No Windows export templates** were installed here (only the web ones).

**Checked, no change needed:**

- **Networking:** HTTPS and secure WebSockets (WSS) use Godot's own TLS natively, with the same URLs. The Worker's CORS header only matters in browsers, and the server never rejects a request without an Origin header, so the native app needs no backend change.
- **Input:** keyboard, mouse, mouse capture (mouse look) and the hotbar are plain Godot input.
- **Speech:** the NPC voices use Godot text-to-speech, which works natively (Windows speech voices).
- **Rendering:** Compatibility renderer, OpenGL 3.3 on the desktop. Godot 4.4 can fall back to ANGLE (Direct3D 11) on drivers without OpenGL 3.3 (`rendering/gl_compatibility/fallback_to_angle`, on by default).
- **Saves:** user:// is the same files natively (section 6).

## 2. What changed

| File | Change |
|---|---|
| `game/export_presets.cfg` | new **Windows Desktop** preset (section 3); the Web preset is untouched |
| `game/project.godot` | `config/version="0.1.0"`; the Windows icon; **Windows only** (`.windows` overrides): window title "Last Light" and its own save folder `%APPDATA%\LastLight`; window resizable (already the default) |
| `game/icon.ico` (new) | the game's own icon (`icon.svg`, original to this project since its first commit) at 256, 128, 64, 48, 32 and 16 px |
| `game/scripts/main.gd` | desktop only (`is_desktop()`: a PC and not the web): **full screen** (Settings → Graphics → Display, F11, Alt+Enter, remembered in `settings.cfg`); **Quit** on the title screen and in the pause menu; **closing the window** saves, leaves the room, uploads the save for an account (waiting at most 4 s), then quits. The browser's behaviour is unchanged. |
| `tools/build_windows.sh` (new) | builds `build/windows/LastLight.exe` and `.pck` (section 5) |
| `tools/set_exe_resources.cjs` (new) | writes the icon and version details into the .exe when Godot's rcedit step isn't available |
| `game/tools/make_windows_icon.gd` (new) | regenerates `icon.ico` from `icon.svg` |
| `game/tools/desktop_test.gd` (new), `tools/desktop_exported_test.sh` (new) | the tests (section 8) |
| `.gitignore` (new, `last-light/`) | ignores `build/` |

The project's internal name stays "Islander": in the browser it determines where saves are kept, so renaming it could hide existing browser saves. The Windows app shows "Last Light" through the `.windows` override instead.

**Not changed:**

- **Backend, networking and data:** no Worker, Durable Object, Turso schema, ticket or authentication change.
- **CI:** no change to the web deployment workflow.
- **Gameplay:** the save format, single player, multiplayer and character customization are unchanged.

There is no jumping in the game yet, so there was nothing to preserve there.

## 3. Windows export configuration

Preset **"Windows Desktop"** (`game/export_presets.cfg`):

| Option | Value |
|---|---|
| Platform / architecture | Windows Desktop, `x86_64` (Windows 10/11 64-bit) |
| Output | `../build/windows/LastLight.exe` (+ `LastLight.pck` beside it) |
| Embed PCK | off: the game data is `LastLight.pck`, loaded automatically from beside the .exe. (Embedding works too, but then rewriting the .exe's icon outside Godot breaks the embedded data.) |
| Texture formats | S3TC/BPTC (desktop GPUs) |
| Icon | `res://icon.ico` |
| Product name / description | Last Light |
| Version | from `config/version` (0.1.0) |
| Console wrapper | `LastLight.console.exe` for debug builds only (shows the log) |
| Code signing | off (no certificate; Windows SmartScreen will warn on first run) |
| Excluded | `tools/*` (developer scripts) |

**Window:**

- Opens at 1280×720, resizable, with the interface stretched to the window (`canvas_items`, `expand`), so any size and shape works.
- Full screen from Settings, F11 or Alt+Enter, remembered between runs.

**Input:** keyboard and mouse as in the browser, with mouse look holding the cursor as before.

The version is new: the project had no version number, so I set **0.1.0**. Change it in one place, `config/version` in `project.godot`.

## 4. Export templates

- **Templates:** official Godot **4.4.1** export templates (`Godot_v4.4.1-stable_export_templates.tpz` from Godot's GitHub releases). The Windows build uses `windows_release_x86_64.exe` (and `windows_debug_x86_64.exe` and `..._console.exe` for debug).
- **Installing them:**
  - In the editor: Editor → Manage Export Templates → Download and Install.
  - By hand: unzip the `.tpz` and copy `templates/*` into the editor's templates folder:
    - Linux: `~/.local/share/godot/export_templates/4.4.1.stable/`
    - Windows: `%APPDATA%\Godot\export_templates\4.4.1.stable\`
    - macOS: `~/Library/Application Support/Godot/export_templates/4.4.1.stable/`
- **Icon and details in the .exe:** Godot sets them during the export using **rcedit** (open source, from github.com/electron/rcedit). Point Editor Settings → Export → Windows → `rcedit` at `rcedit-x64.exe`; on Linux or macOS also set `wine`.
  - Without rcedit, the export still works, but the .exe shows Godot's name and icon.
  - `tools/set_exe_resources.cjs` fixes that afterwards with Node.js and the `resedit` package (MIT), and `build_windows.sh` runs it automatically when they're installed. That's what produced the build tested here, because Wine doesn't run in this container.

## 5. Exact steps to build `LastLight.exe`

On Windows (Git Bash), Linux or macOS:

1. Install the **Godot 4.4.1** editor (standard build, not .NET) and its export templates (section 4).
2. Optional, for the icon and name in the .exe: either set rcedit in the editor settings, or install Node.js and run `npm install resedit@2.0.3 pe-library@1.0.1` (the build script looks for them on `NODE_PATH`).
3. From the repository's `last-light/` folder:

   ```bash
   LAST_LIGHT_API_URL=https://<worker host> GODOT=/path/to/Godot_v4.4.1-stable tools/build_windows.sh release
   ```

   - `LAST_LIGHT_API_URL` is the same server address as the repository variable CI uses for the web build. The script writes it into `project.godot` for the export only and puts the file back afterwards, so it's never committed.
   - Without it, the build is offline: single player only, no accounts or multiplayer.
   - No secret goes into the build: the address is public, and the ticket secret stays on the Worker.
4. The result is in `last-light/build/windows/`: **`LastLight.exe`** and **`LastLight.pck`**. Keep both files together; zip the folder to move it.

**From the editor instead:** set `last_light/api/base_url` in Project Settings (don't commit it), then Project → Export → **Windows Desktop** → Export Project, to a folder outside the repository.

`debug` instead of `release` adds `LastLight.console.exe`, which opens with a log window.

## 6. Saving on Windows

- **Local data:** saves and settings go in **`%APPDATA%\LastLight\`** (for example `C:\Users\<name>\AppData\Roaming\LastLight\`):
  - `save.json`: the game.
  - `settings.cfg`: sound, graphics, full screen.
  - `profile.cfg`: the player's name, account login token and chosen look.
- **When it saves:** every few seconds while playing, from the menus, on Quit, and when the window is closed.
- **Cloud saves:** for an account, saves go to the same cloud save as in the browser, in the same format. Logging in on Windows loads the browser's progress, and the other way round, with the newer save winning, as between two browsers.
- **Browser saves** aren't touched; they stay in each browser.

## 7. Built here

| File | Size | SHA-256 |
|---|---|---|
| `LastLight.exe` | 97,520,128 bytes | `8645a332…5643bbac7` |
| `LastLight.pck` | 11,909,696 bytes | `0cd5fbd2…c1737b4b` |

- **Inspected** (with `pefile`):
  - a 64-bit (x86-64) Windows GUI program;
  - ProductName and FileDescription "Last Light", version 0.1.0;
  - the game's icon at 6 sizes.
- **Not committed:** the build files are in `build/`, which is ignored. It was built without a server address (offline build).

## 8. Tests

**What could and couldn't be run here:**

- **The .exe:** not run. Wine fails on every program in this container, even `wine cmd /c echo` (`free(): invalid pointer`).
- **The exported game data:** run with the Linux build of the same Godot 4.4.1 engine, in real windows on a virtual X display (Xvfb, software OpenGL).
- **The game's code:** run natively.
- **Networking:** all against a **local** room server (`wrangler dev`) with its stand-in database. Nothing ran against production.

**Desktop behaviour, `game/tools/desktop_test.gd`** (a real window, real key and mouse events, two launches):

| Check | Result |
|---|---|
| starts windowed at 1280×720, resizable | PASS |
| title and pause menus have Quit; Settings has Display (window / full screen) | PASS |
| single player: Begin starts the game | PASS |
| keyboard and mouse: W walks (189 px), I opens the inventory (a left click is also sent; the test doesn't confirm the attack it starts) | PASS |
| full screen: F11 on, Alt+Enter off, the Settings toggle on, remembered | PASS |
| saving to `user://save.json` and reading it back, with the look | PASS |
| account: created, logged out, logged in again | PASS |
| cloud save: uploaded and fetched back the same | PASS |
| multiplayer: a room made and joined | PASS |
| **closing the window** (the close request, as its X button): the app saved, uploaded and quit by itself | PASS |
| **reopened:** Continue offered, with the save made while closing (day 4) | PASS |
| reopened: full screen restored | PASS |
| reopened: the chosen look (character customization) kept | PASS |
| reopened: Continue plays from the saved day | PASS |
| reopened: still logged in, and the cloud has the save made while closing | PASS |

**The exported game data, `tools/desktop_exported_test.sh`** (`LastLight.pck`, started like a player would, driven from outside with xdotool):

| Check | Result |
|---|---|
| starts, window 1280×720 | PASS |
| makes and joins a room on the local server | PASS |
| resized from outside to 1000×750 (as by dragging its edge): the interface re-lays out for the 4:3 shape | PASS (screenshots `perf/windows_desktop/exported-1-started.jpg`, `exported-2-resized-1000x750.jpg`) |
| no script errors | PASS |

**Environment limits, and how each was covered instead:**

- **Full screen and closing:** driving them from outside the game didn't work here. A bare X display has no window manager, and an empty Godot project ignores the same requests too. Both are covered by the in-game test above.
- **Resizing:** in a test script, a size set from inside isn't passed on to the viewport, which is why resizing was tested from outside.

**Regression (the browser version and the rest of the game):**

| Test | Result |
|---|---|
| Smoke test, single player / multiplayer without a server | 396/396 each |
| Appearance (character customization) test | 20/20 |
| Lobby test | 14/14 |
| Sync test (players seeing each other, looks) | 27/27 |
| Net test | 10/10, twice |
| **Web build exported from this branch**, two browsers (Chromium, software renderer): look chosen in the character screen, room, each sees the other, refresh keeps it | PASS |

The net test first scored 9/10: one player connecting twice, where the second connection should replace the first. That run used the local server set up with 3-second timeouts for the worlds tests. Against a standard local server it passed 10/10 twice, as it did before this branch.

**Character customization:** covered by the appearance test above, by the reopened check that the look is kept, and by the browser test against the new web export.

## 9. Known limitations

- **Not run on Windows.** The .exe is built and inspected, but nobody has opened it on Windows yet; Wine doesn't work in this container. Do the checks in section 10 on a real PC before sharing it.
- **Unsigned.** Windows SmartScreen will warn ("Windows protected your PC" → More info → Run anyway) until the .exe is signed with a code-signing certificate.
- **Two files:** keep `LastLight.exe` and `LastLight.pck` together. A single file is possible with **Embed PCK** on, if Godot sets the icon itself via rcedit.
- **The server address is set at build time.** Builds made without `LAST_LIGHT_API_URL` are offline. To change servers, rebuild, or put an `override.cfg` beside the .exe with `[last_light]` `api/base_url="https://…"`.
- **No auto-update or installer.** Players replace the folder to update. An older app keeps working with the server, as an older browser tab does.
- **Invitations:** native players join with the invitation **code**; the web link only opens the browser version.
- **The production server wasn't tried from the native app** (no production testing was allowed). It uses the same HTTPS and WSS addresses as the browser.

## 10. First run on Windows (checklist)

1. Build with the server address (section 5), or use an offline build for single player.
2. Copy the `build/windows/` folder to a Windows 10/11 PC and open `LastLight.exe`.
   - If SmartScreen warns: More info → Run anyway.
   - It should open a 1280×720 window titled "Last Light", with the island icon in the taskbar.
3. **Begin:** move with WASD, look with the mouse, I for the inventory.
4. **Full screen:** F11, Alt+Enter, and Settings → Graphics → Display.
5. **Character:** Your survivor → change, Save.
6. **Account:** Account → log in with a browser account; your browser progress should load.
7. **Multiplayer:** Multiplayer → create a lobby, and join it from a browser with the code.
8. **Close and reopen:** close the window with its X, reopen. Continue should be there, at the same place, still logged in.
9. **Save folder:** check `%APPDATA%\LastLight\` has `save.json`, `settings.cfg` and `profile.cfg`.
