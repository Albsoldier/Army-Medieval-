# Last Light launcher, step 1: interface and version checking

Branch: `claude/last-light-update-launcher`. Not merged, not deployed, nothing published or uploaded. No Cloudflare resources created. The game, the browser build, multiplayer and the backend are unchanged.

## Summary

There is now a separate Windows app, **`LastLightLauncher.exe`**, in its own Godot project (`last-light/launcher/`).

**What it does in this step:**

- finds the installed game (no fixed folder) and reads its version from `LastLight.exe`;
- fetches the latest-version manifest over HTTPS and checks every field of it;
- shows the installed and latest versions, the release notes and whether an update is available;
- handles a server that's missing, offline or invalid, and refuses a manifest that's unsigned or tampered with when signatures are required;
- starts `LastLight.exe` with **Play**, once only.

**Not yet:**

- Downloading and installing updates is **not implemented**. The progress bar area and the Update button are in place; the button explains that installing comes next.
- **Signature checks are built in but switched off:** no signing key pair exists yet.
- **No manifest address is set:** there's no download host yet, so the launcher says the update server isn't set up.

**Testing:** the launcher was tested on Linux with the same Godot 4.4.1 engine. The Windows launcher was built and inspected, but **running it on Windows is NOT TESTED**: this environment can't run Windows programs.

## 1. What I found in the existing project

| Area | Finding | What it means for the launcher |
|---|---|---|
| Windows export | `game/export_presets.cfg` "Windows Desktop": `LastLight.exe` + `LastLight.pck` side by side (PCK not embedded) | an update replaces exactly these two files |
| Build | `tools/build_windows.sh` (server address from `LAST_LIGHT_API_URL`), `tools/package_windows.sh` makes `LastLight-<version>-windows-x86_64.zip` | the release package and its name already exist |
| Version | `game/project.godot` `config/version="0.1.0"`; the build writes it into the .exe's version resource (FileVersion 0.1.0) | **the launcher reads the installed version from `LastLight.exe` itself**, so the game needs no change and no extra version file |
| Game folder | anywhere: players unzip the folder where they like; saves are in `%APPDATA%\LastLight` | the launcher never assumes a folder (section 4) and never touches saves |
| Cloudflare | one Worker (`last-light-api`) with Durable Objects and Turso; web build on Pages; no R2 | R2 is new; plan in section 6, nothing created |
| GitHub Actions | `.github/workflows/last-light.yml`: server tests, smoke test, web export, Pages + Worker deploy on `main` | unchanged; no Windows or release jobs (section 9) |
| Native Windows tooling | none (no C#, C++ or Rust projects) | see section 2 |

## 2. Technology: a small Godot app

**Chosen:** a separate Godot 4.4.1 project, `last-light/launcher/`, exported with the same official Windows templates as the game.

**Why:**

- **No native Windows code exists in the repository**, and nobody maintains a C#, C++ or Rust toolchain here. A Godot launcher uses the toolchain the game already uses: the same engine version, templates, build scripts and icon tooling.
- **It can be built and tested here.** The launcher runs on Linux with the same engine, so its interface, HTTPS fetching, manifest checks and Play logic were all tested and screenshotted. A native WinForms or WPF app couldn't be run here at all.
- **It already has what's needed:**
  - HTTPS with certificate checks (`HTTPRequest`);
  - SHA-256 (`HashingContext`) and RSA signature checks (`Crypto.verify`);
  - native folder pickers (`FileDialog.use_native_dialog`);
  - process start and tracking (`OS.create_process`, `OS.is_process_running`).
- **Same look:** it reuses the game's own Cinzel font (SIL OFL, licence included), colours and icon.
- **No Electron.**

**Trade-off: size.** The launcher is `LastLightLauncher.exe` (97.5 MB, the standard Godot Windows engine) plus `LastLightLauncher.pck` (**163 KB**, the launcher itself). Godot's engine is large for a launcher. Two ways to shrink it later, both out of scope here:

- **A custom Godot export template** without 3D, physics and other unused modules. That typically gives about 25–40 MB, and needs a one-off engine build.
- **A native launcher** (for example C# or Rust), if a much smaller download matters more than sharing the game's toolchain. Every part of the design in sections 4–7 carries over unchanged.

The launcher **stays separate from the game**: it's its own project and its own .exe, and the game doesn't know it exists.

## 3. The window

All screenshots are in `perf/launcher_step1/`. They were taken on Linux with the same engine (rendered the same way on Windows, but not tested there).

| Screenshot | State |
|---|---|
| `1_not_configured.jpg` | no manifest address set (now): "The update server isn't set up yet." |
| `2_update_available.jpg` | installed 0.1.0, latest 0.2.0: release notes, **Update to 0.2.0** |
| `3_up_to_date.jpg` | "You have the latest version." |
| `4_server_unavailable.jpg` | "Couldn't reach the update server (can't connect)." |
| `5_update_1366x768.jpg`, `6_update_1920x1080.jpg` | common desktop sizes: the layout stretches, text stays sharp |
| `7_missing_game.jpg` | Play with no game folder: "Choose the game folder in Settings first." |
| `8_settings.jpg` | Settings: the game folder, whether it's valid, **Choose folder...** (the Windows folder picker) |

**Layout:**

- **Top:** the LAST LIGHT title with "Launcher · version 0.1.0".
- **Left panel, "Your game":** installed version, latest version, and the update status in colour (green up to date, gold update available, red problems).
- **Right panel:** the release notes, shown as **plain text**, never markup.
- **Below:** the progress area for downloads (a later step).
- **Buttons:** Settings, Check again, Update, and **Play**.

The window opens at 960×600, is resizable down to 800×500, and scales with its size.

## 4. Finding the installed game

`launcher/scripts/game_install.gd` looks in this order:

1. `--game-dir=<folder>` on the command line;
2. the folder chosen in **Settings**, remembered in `%APPDATA%\LastLightLauncher\launcher.cfg` (the launcher's own data, separate from the game's saves);
3. the launcher's own folder. When shipped beside `LastLight.exe`, it finds the game with no setup.

A folder only counts if it holds **both** `LastLight.exe` and `LastLight.pck`. Otherwise Settings shows what's missing.

**The installed version** is read from `LastLight.exe`'s version resource (`VS_FIXEDFILEINFO`), reading only the PE headers and the resource section. With the real build it reads `0.1.0`. A file that isn't a Windows program, or has no version, shows "unknown version".

## 5. The version manifest

The format is described in `launcher/scripts/manifest.gd`. `launcher/manifest.example.json` is a real one, generated from the 0.1.0 build with a placeholder host:

```json
{
  "schema": 1,
  "product": "last-light",
  "channel": "stable",
  "platform": "windows-x86_64",
  "version": "0.1.0",
  "released": "2026-12-15",
  "min_launcher": "0.1.0",
  "notes": "First Windows release of Last Light.",
  "package": {
    "url": "https://<downloads host>/last-light/windows/stable/0.1.0/LastLight-0.1.0-windows-x86_64.zip",
    "size": 42928888,
    "sha256": "47bef4e1…d4d625"
  },
  "files": [
    {"path": "LastLight.exe", "size": 97520128, "sha256": "8645a332…43bbac7"},
    {"path": "LastLight.pck", "size": 11909744, "sha256": "b93082d9…5d182d"}
  ]
}
```

**Versions** are `MAJOR.MINOR.PATCH`: three whole numbers, no leading zeros and no suffixes (`0.1.0`). Comparison is numeric, so `0.10.0` is newer than `0.9.9`.

**What the launcher checks** (and refuses the whole manifest if any check fails):

- **Size:** the manifest is at most 64 KB (also capped at the HTTP level).
- **Identity:** schema 1, product `last-light`, platform `windows-x86_64`.
- **Values:** valid versions, date and channel; notes are plain text of at most 4,000 characters.
- **Package:** HTTPS only, from a host on the launcher's `allowed_hosts` list; size from 1 byte to 2 GiB; SHA-256 is 64 hex characters.
- **Files:** exactly `LastLight.exe` and `LastLight.pck`, each with a size and SHA-256. No other names, folders or paths: `../evil.exe` and `C:/Windows/...` are refused.
- **Unknown fields are dropped.** There is no field for commands, scripts or programs. The only program the launcher ever starts is `LastLight.exe` in the chosen folder.
- **Launcher version:** `min_launcher` greater than the launcher's own version shows "needs a newer launcher" instead of offering the update.

**Signed manifests** (built in now; switched on once a key exists):

- **How it's signed:** `tools/make_update_manifest.mjs --key <private key>` signs the exact manifest bytes with RSA PKCS#1 v1.5 over SHA-256, and writes the signature (base64) to `manifest.json.sig`.
- **How the launcher checks it:** it fetches the signature too and verifies it with the public key in `launcher/keys/manifest_public.pem`. Anything that fails is ignored: "The update information isn't signed by Last Light. It was ignored."
- **The private key** is made offline (`openssl genrsa -out manifest_private.pem 3072`) and kept **outside the repository**, never in the launcher or CI logs. Only the public key goes into the launcher.
- **No key pair exists yet**, so `require_signature` is off. Turning it on means three changes:
  1. make the key pair;
  2. commit the **public** key as `launcher/keys/manifest_public.pem`;
  3. set `launcher/require_signature=true`.
- **Tested end to end** (section 8): a manifest signed by the Node tool verifies in the exported launcher; a modified copy and an unsigned copy are refused.

## 6. Cloudflare R2 hosting plan (nothing created)

**R2 fits:** no egress fees, a public custom domain on Cloudflare's CDN, and it sits beside the existing Workers.

**Bucket:** one bucket, `last-light-releases`, public **only through a custom domain** such as `downloads.<your domain>` (R2 → Settings → Custom Domains). That domain is what goes in the launcher's `allowed_hosts`. The `r2.dev` address is rate-limited and meant for testing, so don't use it for players.

**Layout:**

```
last-light-releases/
  last-light/windows/stable/manifest.json              ← the launcher's manifest_url
  last-light/windows/stable/manifest.json.sig          ← its signature
  last-light/windows/stable/0.1.0/LastLight-0.1.0-windows-x86_64.zip
  last-light/windows/stable/0.2.0/LastLight-0.2.0-windows-x86_64.zip
  last-light/windows/beta/...                          ← (later) a test channel, same shape
  launcher/windows/0.1.0/LastLightLauncher-0.1.0-windows-x86_64.zip
```

**Naming and caching:**

- **Package names:** `LastLight-<version>-windows-x86_64.zip`, as `tools/package_windows.sh` already makes them.
- **Versioned folders are never overwritten**, and are cached long (`Cache-Control: public, max-age=31536000, immutable`).
- **Manifest and signature:** only these two files change per release, and they're cached briefly (`max-age=60`).

**Publishing a version (step 2 or later; nothing uploaded now):**

1. Build and package: `tools/build_windows.sh`, then `tools/package_windows.sh`.
2. Write and sign the manifest:

   ```bash
   node tools/make_update_manifest.mjs --version X.Y.Z --notes notes.txt --zip ... --dir build/windows --base https://downloads.<domain>/last-light/windows/stable --key <offline key>
   ```

3. Upload the ZIP to its versioned path:

   ```bash
   npx wrangler r2 object put last-light-releases/last-light/windows/stable/X.Y.Z/<zip> --file <zip> --content-type application/zip --cache-control "public, max-age=31536000, immutable"
   ```

4. Download it back over the public domain and check its SHA-256 against the manifest.
5. Last, upload `manifest.json.sig`, then `manifest.json` (`--cache-control "public, max-age=60"`).

**Notes on publishing:**

- **Credentials:** uploads use a Cloudflare API token limited to R2 on this bucket. It's kept by whoever publishes, or as a GitHub secret if CI publishes later. It's never in the launcher or the repository.
- **The upload race:** for a few seconds between the two uploads, a launcher could fetch a new manifest with the old signature. It then shows "not signed" until **Check again**.
  - **Better, for step 2:** publish one file holding both the manifest and its signature, so the switch happens in one upload.
- **Rollback:** a manifest with an older version doesn't offer a downgrade, because the launcher only updates when the latest is newer. A real rollback is published as a new, higher version.
- **The browser version** stays on Pages and is unaffected.

## 7. Play

- **What it starts:** only `<game folder>\LastLight.exe`, the fixed name, with no arguments, via `OS.create_process`.
- **Missing files:** if the folder is missing, or `LastLight.exe` or `LastLight.pck` isn't in it, a message explains what's missing and points to Settings.
- **Never two copies:**
  - the launcher tracks the copy it started: Play shows "Playing..." and is disabled until that copy exits, plus 3 seconds after each click;
  - on Windows it also checks for a `LastLight.exe` started some other way (`tasklist`, a fixed system command with fixed arguments). That check is untested on Windows.
- **Running game:** the Update button is disabled while the game is running, so files are never replaced under it (for step 2).

## 8. Tests

Run on Linux with Godot 4.4.1, using the launcher's real scene and a local web server for the manifests. Plain http to 127.0.0.1 is allowed only with `--dev`.

- **Commands:** `launcher/tools/run_launcher_test.sh build/windows/LastLight.exe` and `launcher/tools/run_launcher_shots.sh`.
- **Results:** `perf/launcher_step1/launcher_test.txt` and `signed_manifest_check.txt`.

| Test | Result |
|---|---|
| Version format and comparison (incl. `0.10.0 > 0.9.9`; refuses `1.0`, `01.0.0`, `1.0.0-beta`) | PASS |
| 11 kinds of invalid manifest refused with the right reason; unknown fields like `"run": "cmd.exe ..."` dropped | PASS |
| **Launcher startup** (no server set: "not set up yet") | PASS |
| **Installed version detection**: `0.1.0` read from the real `LastLight.exe` | PASS |
| **Valid update available** (0.2.0): Update enabled, notes shown as plain text | PASS |
| **No update available** (0.1.0) | PASS |
| Newer launcher needed (`min_launcher` 9.0.0) | PASS |
| **Invalid manifest** (a file path outside the game folder) | PASS |
| Invalid manifest (not JSON) | PASS |
| Manifest missing (HTTP 404) | PASS |
| **Offline server** (nothing listening) | PASS |
| Plain http refused (not https) | PASS |
| Signature: verifies; a changed manifest fails | PASS |
| Unsigned manifest refused when signatures are required | PASS |
| **Missing game executable**: Play explains, "not found" shown | PASS |
| **Play** starts the game once: a double click and a third click while running still start one copy; the button shows "Playing..." | PASS |
| Play enabled again after the game exits | PASS |
| **Total** | **17/17** |

**The exported launcher** (`LastLightLauncher.pck`, run by the Linux engine):

- with the real `LastLight.exe`: installed 0.1.0, latest 0.2.0, "update available";
- a manifest signed by `tools/make_update_manifest.mjs` (a throwaway key, made for the test and not kept): **verified** ("up to date");
- a changed copy, and an unsigned copy: **refused**.

**Windows build:** `build/launcher/LastLightLauncher.exe` is a 64-bit Windows GUI program named "Last Light Launcher", version 0.1.0, with the game's icon (`perf/launcher_step1/launcher_build_inspection.txt`). It's built by `tools/build_launcher_windows.sh`, which never commits a manifest address. **Running it on Windows: NOT TESTED.** That includes the Windows folder picker, the Play button starting `LastLight.exe` and the `tasklist` check; on Linux Play was tested with a stand-in program.

## 9. Files

| File | |
|---|---|
| `launcher/project.godot`, `launcher/main.tscn`, `launcher/export_presets.cfg`, `launcher/.gitignore` | the launcher project (Windows preset → `build/launcher/LastLightLauncher.exe` + `.pck`) |
| `launcher/scripts/launcher.gd` | the window, update checking, Play |
| `launcher/scripts/manifest.gd` | manifest checks, URL rules, signature check, file SHA-256 |
| `launcher/scripts/version_util.gd` | version parsing and comparison |
| `launcher/scripts/game_install.gd` | game folder, installed version from the .exe, running check |
| `launcher/fonts/Cinzel-Bold.ttf` (+ `Cinzel-OFL.txt`), `launcher/icon.svg`, `launcher/icon.ico` | copied from the game |
| `launcher/keys/README.txt` | where the **public** key will go |
| `launcher/manifest.example.json` | an example manifest |
| `launcher/tools/launcher_test.gd`, `run_launcher_test.sh`, `launcher_shots.gd`, `run_launcher_shots.sh` | tests and screenshots |
| `tools/build_launcher_windows.sh` | builds the Windows launcher |
| `tools/make_update_manifest.mjs` | writes, and optionally signs, a release manifest |
| `tools/set_exe_resources.cjs` | now also takes the product name (for the launcher) |
| `perf/launcher_step1/` | screenshots, test results, build inspection |

**Not changed:** the game (`game/`), the browser build, the server and Worker, multiplayer, and the CI workflow.

## 10. Remaining work (next steps)

1. **Download:** stream the package into a temporary folder beside the game, with progress, cancel and resume. Check size and SHA-256 before anything else.
2. **Install safely:**
   - unpack to a staging folder and check each file against the manifest's hashes;
   - refuse while the game runs;
   - move the current files to a backup, then move the new ones in; restore the backup if anything fails;
   - never touch `%APPDATA%\LastLight` (saves).
3. **Signing for real:** make the key pair offline, commit the public key, turn on `require_signature`, and preferably switch to a single signed file for the manifest.
4. **R2:** create the bucket and its custom domain, set `manifest_url` and `allowed_hosts`, and publish 0.1.0 (only when you decide to).
5. **The launcher updating itself** (`min_launcher`): at least point people to a new launcher download.
6. **Smaller launcher:** a custom Godot template without 3D, or a native rewrite (section 2).
7. **Windows testing:** run the launcher on Windows 10/11: the folder picker, Play, the `tasklist` check, high-DPI scaling and SmartScreen.
8. **Shipping layout:** put the launcher beside the game in the release ZIP, or offer it as a separate download.
