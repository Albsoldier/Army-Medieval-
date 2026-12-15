# Windows desktop build verification

Branch: `claude/windows-build-verification` (from `main` after PR #102). Not merged, not deployed, not distributed.

## Summary

| Part | Status |
|---|---|
| Build (`LastLight.exe` + `LastLight.pck`, production server address) | **Done**, here, with Godot 4.4.1 and its Windows templates |
| Packaging: files, name, version, icon, contents, no secrets | **Checked** by inspecting the files |
| ZIP package (`LastLight-0.1.0-windows-x86_64.zip`) | **Made and checked** (section 2a) |
| **Actual executable on Windows 10/11** | **NOT TESTED.** This environment cannot run Windows applications (below). Nothing here shows the Windows app works. |
| Exported game data, run by the Linux build of the same engine (not counted as a Windows test) | Passed: start, room, resize, from another folder |
| Browser regression (web export from this branch) | **Passed** (two browsers, local server) |

**Why the .exe wasn't run.** This environment cannot run Windows applications:

- **Wine** installs in this container but fails on every program, even `wine cmd /c echo hi` (`free(): invalid pointer`).
- **Your Windows PC (PC-IT3)** appears in your Remote Control list, but it offers no folders to cloud sessions (both listed folders, "medieval village" and "fantasy props", are marked not available), so this session can't run anything on it.

So **none** of the 10 executable tests in section 3 are counted as passed. All are **NOT TESTED**. They are waiting for a run on Windows. `tools/verify_windows_build.ps1` (section 6) automates what it can and records the rest.

## 1. Build

- **Command:** run from `last-light/`, with the production Worker address in the existing environment variable, which is written into `project.godot` only for the export and put back afterwards:

  ```bash
  LAST_LIGHT_API_URL=https://<worker host> GODOT=<Godot 4.4.1> tools/build_windows.sh release
  ```

- **Engine:** Godot **4.4.1** stable (official build), with the official 4.4.1 export templates (`windows_release_x86_64.exe`).
- **Icon and version details:** written by `tools/set_exe_resources.cjs` (resedit), because rcedit can't run under the broken Wine here.
- **Result:** exit 0; `project.godot` was put back exactly (server address empty again, nothing to commit).

| File | Size | SHA-256 |
|---|---|---|
| `build/windows/LastLight.exe` | 97,520,128 bytes (93.0 MiB) | `8645a33228632383d11b09356a19437946779ad60ad866b3b72c25d5643bbac7` |
| `build/windows/LastLight.pck` | 11,909,744 bytes (11.4 MiB) | `b93082d9bf2d9a3be50b202e01beb54db743a61842ef565518bdb61e395d182d` |
| Total | 109.4 MB | |

The .exe is byte-identical to the one built for PR #102: only the game data changed, by the server address. A second build, run afterwards, gave the same two hashes: the build is reproducible.

**Sizes are as expected:**

- `LastLight.exe` is the official Godot 4.4.1 Windows release template (97,520,128 bytes) with its resources edited in place, so the size is unchanged.
- `LastLight.pck` (11.4 MiB) matches the web build's `index.pck` (11,909,696 bytes) to within 48 bytes, the server address.

## 2. Packaging

| Check | Result | How |
|---|---|---|
| Both files present | yes | `build/windows/` holds exactly `LastLight.exe` and `LastLight.pck` |
| Windows x86_64 GUI program | yes | PE header: machine x86-64 (0x8664), Windows GUI subsystem |
| Name "Last Light", version 0.1.0 | yes | version resource: ProductName and FileDescription "Last Light", FileVersion and ProductVersion 0.1.0, OriginalFilename LastLight.exe |
| Icon | yes | 6 icon images (256 to 16 px) from the game's own `icon.svg` |
| Window title and save folder on Windows | set | the pack holds `config/name.windows` = "Last Light" and the custom save folder `LastLight` (`.windows` only); the mechanism was checked on Linux with `.linuxbsd` (title and folder both followed) |
| Compatibility renderer | yes | the pack's project settings: `gl_compatibility` |
| Production server address | yes, the public Worker address only | one occurrence, in the project settings |
| **No secrets** | none found | searched the .exe and the .pck for `dev-secret`, `MP_TICKET_SECRET`, `TURSO_AUTH`, `TURSO_DATABASE`, `.dev.vars`, `CLOUDFLARE_API`, `password=`, private keys and the account e-mail: no matches. Exception: two `-----BEGIN PRIVATE KEY-----` texts in the .exe, which are the TLS library's built-in format markers, present identically in Godot's own untouched template. No key data. |
| **No development files** | none | all 391 files in the pack listed (`perf/windows_build_verification/pck_contents.txt`): game scripts (compiled), scenes, models, textures, sounds, shaders, fonts, icon, project settings. No `tools/`, tests, `perf/`, reports, server code or env files. |
| Runs from a different folder | **on Linux only** | both files copied to `/tmp/…/Last Light/` (a path with a space), run from there by the Linux engine: started, joined a room, resized. On Windows: see section 6. |
| Save data under `%APPDATA%\LastLight\` | **not checked on Windows** | set by the `.windows` override (above); the folder is checked by the Windows script |

## 2a. ZIP package

`tools/package_windows.sh` packs `build/windows/` into `build/LastLight-0.1.0-windows-x86_64.zip`. The ZIP is local only, not committed (`build/` is ignored) and not distributed.

| Check | Result |
|---|---|
| Contents | one folder, `LastLight-0.1.0-windows-x86_64/`, with `LastLight.exe` (97,520,128 bytes), `LastLight.pck` (11,909,744 bytes) and `README.txt` (how to run it, the SmartScreen warning, where saves are kept; Windows line endings) |
| Size | 42,928,888 bytes (40.9 MiB) compressed; 109,430,625 bytes unpacked |
| SHA-256 | `47bef4e181aa5ec9f2149e439a9cf5db86daa3ff4059bddbbb6f640e86d4d625` |
| Integrity | `unzip -t`: no errors |
| Same files as the build | extracted elsewhere, `LastLight.exe` and `LastLight.pck` have the build's exact SHA-256 |
| No secrets in the packed files | searched again after extracting: none |
| Reproducible | packed twice: identical SHA-256 (fixed file times, no extra attributes) |

## 3. Actual executable tests (Windows 10/11): NOT TESTED

**Windows version used: none.** This environment cannot run Windows applications. Every test below is **NOT TESTED**; none is replaced by a Linux result.

| # | Test | Result |
|---|---|---|
| 1 | First launch | **NOT TESTED** |
| 2 | Main menu | **NOT TESTED** |
| 3 | Single player | **NOT TESTED** |
| 4 | Account login | **NOT TESTED** |
| 5 | Cloud save loading | **NOT TESTED** |
| 6 | Multiplayer room joining | **NOT TESTED** |
| 7 | Full screen and window resizing | **NOT TESTED** |
| 8 | Saving and reopening | **NOT TESTED** |
| 9 | Closing, and the cloud save upload | **NOT TESTED** |
| 10 | Quit buttons | **NOT TESTED** |

## 4. What was tested instead (not counted as Windows tests)

These used the same game data and the same Godot 4.4.1 engine, built for Linux, and a **local** room server with its stand-in database (`wrangler dev`). The production server wasn't used: online tests register accounts, and production data mustn't change. Each run pointed the exported game at the local server with `--api=`.

**The exported pack, copied to another folder** (`tools/desktop_exported_test.sh`, driven from outside with xdotool on a virtual display):

| Check | Result |
|---|---|
| starts (window 1280×720) | PASS |
| makes and joins a room | PASS |
| resized to 1000×750 from outside: re-lays out | PASS |
| no script errors | PASS |

Screenshots: `perf/windows_build_verification/linux-engine-1_started.jpg` and `linux-engine-2_resized_1000x750.jpg`. These are Linux screenshots, not Windows.

**The desktop behaviour in the game's code** (`game/tools/desktop_test.gd`, two launches, real window):

- **First launch, 9/9:**
  - starts windowed and resizable;
  - Quit and Display in the menus;
  - single player;
  - keyboard and mouse;
  - full screen with F11, Alt+Enter and the setting, remembered;
  - saving to disk;
  - account create, log out and log in;
  - cloud save uploaded and fetched back;
  - a multiplayer room joined;
  - closing the window saved, uploaded and quit by itself.
- **Reopened, 6/6:**
  - Continue offers the save made while closing;
  - full screen restored;
  - the look kept;
  - Continue plays from that save;
  - still logged in, and the cloud has the close save.

Smoke test 396/396.

## 5. Browser regression

I exported the web build from this branch (`index.pck` 11.9 MB, `index.wasm` 43.7 MB) and served it locally. Two Chromium browsers (software renderer, not a GPU) ran `perf/run_appearance_test.cjs` against the local room server:

| Step | Result |
|---|---|
| player 1 makes a room (invitation in the address) | PASS |
| player 2 joins by invitation | PASS |
| each chose a look in the character screen and sees the other's | PASS |
| player 2 refreshes and keeps the look; player 1 sees it again | PASS |

**Run again after the final build and packaging:**

- **Fresh web export:** `index.pck` 11,909,696 bytes, `index.wasm` 43,699,190 bytes.
- **Smoke test:** 396/396.
- **Two-browser test:** all 4 steps passed again. Player 1 is plate/closed helmet and sees leather/bare-headed; player 2 sees the reverse; player 2's refresh keeps the look.

Logs: `perf/windows_build_verification/web_browser_test_final.txt`.

The Cloudflare deployment wasn't touched.

## 6. Running the Windows checks (`tools/verify_windows_build.ps1`)

On a Windows 10/11 PC:

1. Build as in section 1, or copy `build/windows/` from a build machine. Put `verify_windows_build.ps1` beside `LastLight.exe` and `LastLight.pck`.
2. In PowerShell, in that folder, run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File verify_windows_build.ps1
   ```

**What it checks by itself:**

- the files, their SHA-256, and the .exe's name, version and icon;
- copies both files to another folder (`%TEMP%\Last Light verify`) and starts the game from there;
- the window title, with a screenshot;
- closes the window as its X button does, and checks the game quits by itself;
- that `%APPDATA%\LastLight\` holds `settings.cfg`, `profile.cfg` and a fresh `save.json`;
- reopens the game, with a screenshot, and waits for you to press Quit.

**What it asks you:** after each step you try in the game, it asks whether it worked (y/n):

- main menu, single player, full screen, resizing, character customization;
- account login and cloud save loading;
- multiplayer with a browser player;
- Continue after reopening, and the cloud upload (checked from a browser).

**Your data:** it moves any existing `%APPDATA%\LastLight` aside first and offers to put it back.

**Where results go:** `LastLight-verification\results.txt` (with the Windows version and GPU) and screenshots. Those fill in section 3.

The script parses without errors in PowerShell 7.4. It hasn't been run on Windows.

## 7. Known limitations

- **The Windows app is NOT TESTED** (the main gap). Don't treat it as working until it has run on a real Windows 10 or 11 PC, using section 6.
- **Unsigned:** SmartScreen will warn on first run (More info → Run anyway) until the .exe is code-signed.
- **Two files:** `LastLight.exe` and `LastLight.pck` must stay together.
- **The server address is fixed at build time.** This build uses the production Worker; a build without it is offline.
- **Production not tested from the native app:** it uses the same HTTPS and WSS addresses as the browser, but nothing was run against production here.
- **Rendering:** OpenGL 3.3; Godot can fall back to ANGLE (Direct3D 11) on drivers without it. Untested on real GPUs here.
- **No installer or auto-update.**
