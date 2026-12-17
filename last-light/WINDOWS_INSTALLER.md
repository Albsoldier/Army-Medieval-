# Last Light: Windows installer

A single `LastLight-Setup-<version>.exe` that players download and run. It installs the Last Light Launcher and the game into one folder. From then on, the launcher keeps the game up to date through signed updates (`LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md`).

**Status:** the installer script, its build script and a test of the build script exist.

- **Never compiled with Inno Setup:** the environment where this was written can't run Windows programs. The first compile and every row of the checklist below need a Windows PC.
- **Nothing built or published:** no installer has been built, signed, uploaded or published.

| File | What it is |
|---|---|
| `installer/last-light.iss` | the Inno Setup script |
| `tools/build_installer.ps1` | checks the four files, stages them, scans them and compiles the installer |
| `installer/test_build_installer.ps1` | tests the build script with stand-in files and a stub compiler (no real installer) |

---

## 1. What the installer does

| | |
|---|---|
| Where | **Per-user, no admin rights:** `%LOCALAPPDATA%\Programs\Last Light`. The folder can't be changed: the launcher replaces game files in place, and it couldn't write under `Program Files`. |
| What | `LastLightLauncher.exe`, `LastLightLauncher.pck`, `LastLight.exe`, `LastLight.pck`, all in that one folder. The launcher finds the game in its own folder by itself. |
| Launcher files | **Always** replaced, so every installer brings its launcher. |
| Game files | **Only on a first install**, when neither `LastLight.exe` nor `LastLight.pck` is in the folder yet. After that the launcher owns them. Reinstalling or upgrading never puts an older game back, and never puts an older `LastLight.pck` beside a newer `LastLight.exe`. |
| Shortcuts | Start menu **Last Light**, and an optional desktop shortcut (unticked by default). Both open the **launcher**. |
| After install | an optional "Launch Last Light" tick box |
| Upgrades | A fixed `AppId` (`{1F475724-F054-46DE-906A-09BC8A1A40AC}`): every version upgrades the same installation, with one entry in Windows "Installed apps". **Never change the AppId.** |
| Running programs | Setup refuses to continue while `LastLight.exe` or `LastLightLauncher.exe` runs, and asks you to close them. Closing the game saves first. The uninstaller asks the same. |
| Uninstall | Removes the launcher files, the two game files, the launcher's temporary `.update` / `.restore` copies, the shortcuts, and the folder if it's then empty. **Nothing else.** |
| Player data | **Never touched.** Saves and settings are in `%APPDATA%\LastLight`; the launcher's own data, update backups and journal are in `%APPDATA%\LastLightLauncher`. Both are outside the install folder, and the installer never refers to them. They stay after an uninstall. |
| Contents | No addresses, keys or credentials in the installer script. The download address and the public signing key are inside `LastLightLauncher.pck`, built beforehand. |
| Needs | Windows 10 or 11, 64-bit |

---

## 2. Install Inno Setup 6 (once, on the Windows build PC)

You need **Inno Setup 6.3 or newer**: the script uses `x64compatible`, added in 6.3. It's free.

Either:
- download **`innosetup-6.x.x.exe`** from the official site (https://jrsoftware.org/isdl.php) and install it with the defaults;
- or use winget:

```powershell
winget install --id JRSoftware.InnoSetup -e
```

Then check the compiler is there. A default install puts it at `C:\Program Files (x86)\Inno Setup 6\ISCC.exe`; a per-user install puts it under `%LOCALAPPDATA%\Programs\Inno Setup 6\`.

```powershell
& "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" /?
```

`tools\build_installer.ps1` finds `ISCC.exe` in either place, or on the `PATH`. Otherwise pass `-Iscc <path>`.

**The build script also needs:**
- **Node.js 18+**, for the version check and the secret scan.
- **The two builds below.** They need Godot 4.4.1 with its export templates, Git Bash, and `resedit` + `pe-library` for the `.exe` version stamp (see `tools/set_exe_resources.cjs`).

---

## 3. Build the installer

Run everything from the `last-light` folder of an up-to-date, clean clone. `<v>` is the version, e.g. `0.2.0`.

**1. Build the game at version `<v>`.** Set `config/version="<v>"` in `game/project.godot`, through a reviewed and merged change. Then, in Git Bash:

```bash
LAST_LIGHT_API_URL=https://<api worker host> GODOT=/path/to/godot tools/build_windows.sh release
```

**2. Build the release launcher.** The download address goes in at build time and is never committed. In Git Bash:

```bash
LAST_LIGHT_MANIFEST_URL=https://<downloads host>/last-light/windows/stable/manifest.json LAST_LIGHT_DOWNLOAD_HOSTS=<downloads host> GODOT=/path/to/godot tools/build_launcher_windows.sh release
```

It must print the production `key_id` (`9f00c7b9…`).

**3. Check without compiling:**

```powershell
powershell -ExecutionPolicy Bypass -File tools\build_installer.ps1 -Version <v> -CheckOnly
```

It checks:
- **Version format:** `<v>` is `MAJOR.MINOR.PATCH`.
- **The four files:** all exist in `build\windows\` and `build\launcher\` and aren't empty.
- **Game version:** `LastLight.exe`'s version stamp equals `<v>`.
- **Production key:** `LastLightLauncher.pck` contains the production public key from `launcher\keys\manifest_public.pem`. A test or old launcher build is refused.
- **Secrets:** the four files, copied to `build\installer-staging\`, contain no private key or credential.

Any failure stops with a message naming the problem.

**4. Compile:**

```powershell
powershell -ExecutionPolicy Bypass -File tools\build_installer.ps1 -Version <v>
```

- **Output:** `build\installer\LastLight-Setup-<v>.exe`, plus a `.sha256` file with its SHA-256. `build\` is ignored by Git.
- **Same version twice:** an existing local `LastLight-Setup-<v>.exe` isn't replaced unless you add `-Force`.
- **Nothing else:** the script signs nothing and uploads nothing.

**Versions:**
- **Installer version:** `-Version` sets the installer's version, file name and "Installed apps" version.
- **Game version:** it must match the game being seeded.
- **Launcher version:** the launcher has its own version (`launcher/project.godot`). The script reports it, but doesn't require it to match.

**5. Test** with the checklist in section 5 before giving the file to anyone.

**Optional:** the build script's own tests (stand-in files, no real compile), on Windows or with PowerShell 7 anywhere:

```powershell
powershell -ExecutionPolicy Bypass -File installer\test_build_installer.ps1
```

---

## 4. Not done here (needs a decision or a Windows PC)

- **Never compiled:** the script hasn't been through `ISCC.exe` yet. The first compile is part of the checklist (C1).
- **Not code-signed:** the installer and both programs carry no Authenticode signature, so SmartScreen will warn ("Windows protected your PC" → More info → Run anyway). This is separate from the update-signing key.
- **Where players download it:** the download Worker serves only launcher update files. Putting the installer there would need an approved Worker change. Options that don't touch it: a GitHub Release, or the Cloudflare Pages site.
- **Older installers aren't blocked:** running an *older* installer over a newer installation replaces the launcher with the older one. The game files are still never downgraded.
- **Partly installed game:** if only one game file is in the folder (say `LastLight.pck` was deleted by hand), setup doesn't re-seed it, so that it never mixes versions. The launcher then says the game isn't found. Fix: uninstall (saves are kept), then install again.

---

## 5. Test checklist (fill in on Windows)

Test on **Windows 10** and **Windows 11**, signed in as a **standard user** (not an administrator).

**Before starting,** record a fingerprint of the player data. You'll compare it after the upgrade and uninstall rows.

```powershell
Get-ChildItem -Recurse -File "$env:APPDATA\LastLight", "$env:APPDATA\LastLightLauncher" -ErrorAction SilentlyContinue | Get-FileHash | Sort-Object Path | Format-Table Hash, Path -AutoSize | Out-File "$env:USERPROFILE\Desktop\ll-data-before.txt"
```

To compare later, record the same into `ll-data-after.txt`, then:

```powershell
Compare-Object (Get-Content "$env:USERPROFILE\Desktop\ll-data-before.txt") (Get-Content "$env:USERPROFILE\Desktop\ll-data-after.txt")
```

No output means unchanged. Files the game or launcher wrote while you played will differ, so compare across the install steps themselves.

| ID | Steps | Expected | Win 10 | Win 11 | Notes |
|---|---|---|---|---|---|
| C1 | Run `tools\build_installer.ps1 -Version <v>` | compiles without errors; `LastLight-Setup-<v>.exe` and `.sha256` written | | | |
| **Fresh install** | | | | | |
| I1 | On a PC without Last Light, run the setup by double-click | no admin (UAC) prompt; SmartScreen warning noted; no folder choice page; installs to `%LOCALAPPDATA%\Programs\Last Light` | | | |
| I2 | Look in the install folder | exactly `LastLightLauncher.exe`, `LastLightLauncher.pck`, `LastLight.exe`, `LastLight.pck` (plus `unins000.exe` / `.dat`) | | | |
| I3 | Start menu → **Last Light** | the launcher opens and shows **Installed: `<v>`** (found in its own folder) | | | |
| I4 | Install again with **Create a desktop shortcut** ticked | a desktop shortcut that opens the launcher; without the tick, none | | | |
| I5 | Press **Play** in the launcher | the game starts; it can save and quit normally | | | |
| I6 | Windows **Settings → Apps → Installed apps** | one entry "Last Light", version `<v>`, with the launcher's icon | | | |
| **Programs running** | | | | | |
| P1 | Start the game, then run the setup again | on "Preparing to install": "Last Light or the Last Light Launcher is running…"; nothing changes; after closing the game, **Back** then **Next** continues | | | |
| P2 | Same with only the launcher open | same as P1 | | | |
| **Upgrade** | | | | | |
| U1 | Build a setup for a newer version `<v2>`; run it over the `<v>` install | upgrades the same entry (version `<v2>`); launcher files replaced (new date / hash); **`LastLight.exe` and `LastLight.pck` unchanged** (same hashes as before) | | | |
| U2 | Let the launcher update the game to a newer version (a signed update), then run an installer that holds an older game | game files **not** replaced: the launcher still shows the newer installed version; the game runs | | | |
| U3 | Player data fingerprint after U1 and U2 | unchanged by the installs | | | |
| **Reinstall** | | | | | |
| R1 | Run the same setup again over a working install | launcher files rewritten; game files unchanged; game and saves fine | | | |
| R2 | Delete only `LastLight.pck` by hand, then run the setup | not re-seeded (by design); the launcher says the game wasn't found. Uninstall + install fixes it, with saves kept. | | | |
| **Uninstall** | | | | | |
| X1 | Put a file `my notes.txt` in the install folder; uninstall from **Installed apps** | the four files, temporary `.update` / `.restore` files (if any), shortcuts and the Apps entry are gone; **`my notes.txt` and the folder stay** | | | |
| X2 | Uninstall without extra files | the install folder is removed | | | |
| X3 | Player data fingerprint after uninstall | `%APPDATA%\LastLight` and `%APPDATA%\LastLightLauncher` **still there, unchanged** | | | |
| X4 | Start the uninstall while the game runs | asks to close it; **Cancel** stops the uninstall with nothing removed | | | |
| X5 | Install again after X2 | game seeded again; the launcher opens; the old saves are back in the game | | | |
| **Silent** | | | | | |
| S1 | `LastLight-Setup-<v>.exe /VERYSILENT /SUPPRESSMSGBOXES` | installs with no windows; same result as I1–I3 | | | |
| S2 | `"%LOCALAPPDATA%\Programs\Last Light\unins000.exe" /VERYSILENT /SUPPRESSMSGBOXES` with the game running | stops (Cancel answered automatically); nothing removed | | | |

**Until these rows are filled in on real Windows 10 and 11 PCs, the installer is untested.**
