# Last Light launcher: Windows test plan

**Purpose:** to verify `LastLightLauncher.exe` (steps 1 and 2, including the reliability update) on real Windows 10 and Windows 11 PCs.

**Status: nothing in this plan has been run on Windows yet.** Every test here needs a real Windows machine (a physical PC or a Windows virtual machine).

Earlier test runs, described in `LAST_LIGHT_LAUNCHER_STEP1_REPORT.md` and `LAST_LIGHT_LAUNCHER_STEP2_REPORT.md`, ran on **Linux**:
- The file-lock tests there were **simulated**: Godot file operations were made to fail on purpose.
- The crash tests killed a process **on Linux**.

**Those runs do not count as Windows verification.** This plan replaces them with the real Windows behaviour: real process kills (`taskkill /F`), real file locks held by another program, and real disk-space limits.

This plan changes no game, launcher, backend, save or update logic. It uses only the launcher as built, its existing command-line options, and the test helpers already in the repository (`launcher/tools/`).

---

## 0. What the launcher does (the facts these tests rely on)

From the two reports and the code (`launcher/scripts/updater.gd`, `launcher.gd`, `game_install.gd`):

**Files and folders:**

| | |
|---|---|
| Game files it manages | only `LastLight.exe` and `LastLight.pck` in the game folder, plus temporary `LastLight.exe.update`, `LastLight.pck.update` (new files) and `*.restore` (rollback) |
| Launcher's own data | `%APPDATA%\LastLightLauncher\`: `launcher.cfg` (game folder, installed version) and `updates\` (`download\`, `staging\<version>\`, `backup\<old version>-<time>\`, `journal.json`) |
| Player data, never touched | `%APPDATA%\LastLight\`: `save.json`, `settings.cfg`, `profile.cfg` (name, account token, look) |

**How an install runs:**

| | |
|---|---|
| Swap order | **`LastLight.pck` first, then `LastLight.exe`**. "After replacing `LastLight.exe`" therefore means **both** files are already new. |
| Retries | each copy, remove and rename is tried 8 times, pausing 0.1, 0.2, 0.4 ... 6.4 s (about **13 s** in all) before it counts as a failure |
| Recovery | runs **only when the launcher starts** (`recover_if_needed`). Opening `LastLight.exe` directly doesn't run it (test W9). |
| Disk space | checked before downloading, before unpacking and before installing, with 64 MB kept spare |
| Signatures | **installing always needs a verified manifest signature.** These tests use a **throwaway test key**, which only a **debug** launcher build accepts, and only with `--dev` (`--public-key=<file>`). Since the production-signing stage (`LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md`), a **release** build ignores `--dev` and trusts only the production public key built into it, so it refuses every test-signed manifest. |
| Which build | **build the launcher with `tools/build_launcher_windows.sh debug` for these tests.** A release build can't run them (it ignores `--dev`). The debug build shows "TEST MODE" under the title when `--dev` is on. |

**The launcher's command-line options** (after `--`):

| Option | Effect |
|---|---|
| `--game-dir=<folder>` | the game folder |
| `--manifest-url=<url>` | the update manifest |
| `--dev` | **debug builds only** (a release build ignores it): allows `http://127.0.0.1` (a local test server) and `--public-key` |
| `--public-key=<file>` | the test public key (`--dev` only) |
| `--require-signature` | refuses to even show unsigned manifests |
| `--allow-host=<host>` | adds an approved download host |

---

## 1. Test environments (real Windows required)

| ID | Machine | Windows | Account | Notes |
|---|---|---|---|---|
| ENV-10 | VM or PC | **Windows 10 22H2**, x64, fully updated | a **standard (non-admin)** user | Microsoft Defender on (default), SmartScreen on (default) |
| ENV-11 | VM or PC | **Windows 11 23H2 or 24H2**, x64, fully updated | a standard user | same |
| ENV-11-DPI | ENV-11 | display scaling **150%** (Settings → Display → Scale) | | for the window layout check (W1.6) |

**Run every test on both ENV-10 and ENV-11.**

**Strongly recommended: virtual machines** (Hyper-V, VirtualBox or VMware), with a **snapshot** taken before the tests:
- the disk-space tests fill a disk;
- the crash tests are easier to repeat from a clean state.

### Tools on the test machine

Install all of these as the standard user where possible.

| Tool | Used for | Where |
|---|---|---|
| The launcher build: `LastLightLauncher.exe` + `LastLightLauncher.pck` | everything | built with **`tools/build_launcher_windows.sh debug`** (no manifest address: the tests pass `--manifest-url`). For W1.1, and for the extra check that a release build ignores `--dev`, also keep a **release** build |
| The game, version **0.1.0**: `LastLight.exe` + `LastLight.pck` | the installed game | `tools/build_windows.sh`, or the existing 0.1.0 ZIP |
| A test "0.2.0" package (section 2) | the update | made from the 0.1.0 files |
| Python 3.10+ | the local mock update server (`launcher/tools/mock_update_server.py`) | python.org |
| Node.js 18+ | making and signing test manifests, relabelling the .exe | nodejs.org; then `npm install resedit@2.0.3 pe-library@1.0.1` in the test folder |
| **Godot 4.4.1 editor, Windows** (`Godot_v4.4.1-stable_win64_console.exe`) | only the interruption tests (W4): it runs `launcher/tools/crash_install.gd` | godotengine.org (4.4.1 stable) |
| A copy of the repository's `last-light/launcher/` and `last-light/tools/` folders | the helper scripts | `git clone`, or copy them across |
| PowerShell 5.1 (built in) | file locks, hashes, disk space | |

### Folders used in this plan

Change them to suit, but keep the same layout.

```
C:\LLTest\game\            the installed game (LastLight.exe 0.1.0 + LastLight.pck)
C:\LLTest\launcher\        LastLightLauncher.exe + LastLightLauncher.pck
C:\LLTest\server\          what the mock server serves (packages, manifests, .sig)
C:\LLTest\keys\            the throwaway test key pair (private key never leaves this folder)
C:\LLTest\repo\            the repository's last-light\launcher and last-light\tools folders
C:\LLTest\results\         hashes, screenshots, notes
```

---

## 2. Test material (prepare once)

All of this is **test-only**: a throwaway key, local files and a local server. Nothing touches production hosting, and nothing is uploaded.

The helper scripts in 2.1–2.4 (key pair, `zipdir.py`, `make_manifest.mjs`) were dry-run on Linux before this plan was written, with the real 0.1.0 build:
- `good.json` parsed, its signature verified, and its package passed the launcher's own check and unpacking;
- `tampered.json`'s signature failed, as it should.

That only checks that the scripts produce the right test material. **It is not a Windows test.**

### 2.1 A test key pair

In PowerShell, in `C:\LLTest\keys\`:

```powershell
node -e "const c=require('crypto');const k=c.generateKeyPairSync('rsa',{modulusLength:3072});require('fs').writeFileSync('test_private.pem',k.privateKey.export({type:'pkcs1',format:'pem'}));require('fs').writeFileSync('test_public.pem',k.publicKey.export({type:'spki',format:'pem'}))"
```

### 2.2 A "0.2.0" game

**Make ZIPs with Python, not `Compress-Archive`:** Windows PowerShell 5.1's `Compress-Archive` writes backslashes into ZIP entry names, and the launcher correctly refuses those as unsafe paths. Save this as `C:\LLTest\zipdir.py`:

```python
# python zipdir.py <folder> <out.zip>: the folder's files under "<folder name>/...", forward slashes
import os, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
base = os.path.dirname(os.path.abspath(src))
with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(src):
        for f in files:
            full = os.path.join(root, f)
            z.write(full, os.path.relpath(full, base).replace(os.sep, "/"))
```

Then make the game:

The same game, with its version resource set to 0.2.0. That is enough to test updating; the game content doesn't matter here. In `C:\LLTest\`:

```powershell
mkdir new\LastLight-0.2.0-windows-x86_64
copy game\LastLight.exe, game\LastLight.pck new\LastLight-0.2.0-windows-x86_64\
node repo\tools\set_exe_resources.cjs new\LastLight-0.2.0-windows-x86_64\LastLight.exe repo\launcher\icon.ico 0.2.0
Add-Content -Path new\LastLight-0.2.0-windows-x86_64\LastLight.pck -Value "x" -NoNewline   # so the .pck differs from 0.1.0
python zipdir.py new\LastLight-0.2.0-windows-x86_64 server\LastLight-0.2.0-windows-x86_64.zip
mkdir staging; copy new\LastLight-0.2.0-windows-x86_64\LastLight.* staging\   # (for the W4 helper)
```

Then check that the relabelled `.exe` reads 0.2.0: right-click → Properties → Details shows "Product version 0.2.0".

### 2.3 Bad packages

In `C:\LLTest\`:

```powershell
# unexpected file inside the archive
mkdir bad_extra\LastLight-0.2.0-windows-x86_64; copy new\LastLight-0.2.0-windows-x86_64\* bad_extra\LastLight-0.2.0-windows-x86_64\
Set-Content bad_extra\LastLight-0.2.0-windows-x86_64\install.bat "echo this must never run"
python zipdir.py bad_extra\LastLight-0.2.0-windows-x86_64 server\bad_extra.zip
# not a ZIP at all
python -c "import os; open(r'server\bad_notzip.zip','wb').write(os.urandom(300000))"
```

### 2.4 A signed local manifest

Save this as `C:\LLTest\make_manifest.mjs`. It is a test helper outside the repository, because the repository's `tools/make_update_manifest.mjs` deliberately allows only `https://` addresses.

```js
// node make_manifest.mjs <zip in server\> <out name> [sha256 override] [--unsigned] [--tamper] [--mode=files|slow|flaky]
import { createHash, sign, createPrivateKey } from 'node:crypto';
import { readFileSync, writeFileSync, statSync } from 'node:fs';
const [zip, out, shaOverride] = process.argv.slice(2).filter(a => !a.startsWith('--'));
const flags = process.argv.slice(2).filter(a => a.startsWith('--'));
const sha = p => createHash('sha256').update(readFileSync(p)).digest('hex');
const mode = (flags.find(f => f.startsWith('--mode=')) || '--mode=files').slice(7);   // the mock server: normal, slow, or cut off once
const dir = 'new/LastLight-0.2.0-windows-x86_64';
const m = { schema: 1, product: 'last-light', channel: 'stable', platform: 'windows-x86_64', version: '0.2.0',
  released: '2027-01-10', min_launcher: '0.1.0', notes: 'Windows test release (not a real release).',
  package: { url: `http://127.0.0.1:8871/${mode}/${zip}`, size: statSync(`server/${zip}`).size, sha256: shaOverride || sha(`server/${zip}`) },
  files: ['LastLight.exe', 'LastLight.pck'].map(f => ({ path: f, size: statSync(`${dir}/${f}`).size, sha256: sha(`${dir}/${f}`) })) };
const bytes = Buffer.from(JSON.stringify(m, null, 2) + '\n');
writeFileSync(`server/${out}`, bytes);
if (!flags.includes('--unsigned')) writeFileSync(`server/${out}.sig`, sign('sha256', bytes, createPrivateKey(readFileSync('keys/test_private.pem'))).toString('base64'));
if (flags.includes('--tamper')) writeFileSync(`server/${out}`, bytes.toString().replace('Windows test release', 'Windows TAMPERED release'));
```

In `C:\LLTest\`, make these manifests:

```powershell
node make_manifest.mjs LastLight-0.2.0-windows-x86_64.zip good.json
node make_manifest.mjs LastLight-0.2.0-windows-x86_64.zip badsha.json 0000000000000000000000000000000000000000000000000000000000000000
node make_manifest.mjs LastLight-0.2.0-windows-x86_64.zip tampered.json "" --tamper
node make_manifest.mjs LastLight-0.2.0-windows-x86_64.zip unsigned.json "" --unsigned
node make_manifest.mjs bad_extra.zip badextra.json
node make_manifest.mjs bad_notzip.zip notzip.json
node make_manifest.mjs LastLight-0.2.0-windows-x86_64.zip slow.json "" --mode=slow     # (W2.6, W6.2: a slow download)
node make_manifest.mjs LastLight-0.2.0-windows-x86_64.zip flaky.json "" --mode=flaky   # (W10.1: cut off the first time)
```

### 2.5 Start the mock update server

In its own PowerShell window. It listens on this computer only (127.0.0.1); allow it if Windows Firewall asks.

```powershell
python C:\LLTest\repo\launcher\tools\mock_update_server.py C:\LLTest\server 8871
```

### 2.6 How to start the launcher in the tests

In PowerShell; `<manifest>` is one of the files from 2.4:

```powershell
C:\LLTest\launcher\LastLightLauncher.exe -- --dev --game-dir=C:\LLTest\game --public-key=C:\LLTest\keys\test_public.pem --manifest-url=http://127.0.0.1:8871/files/<manifest>
```

### 2.7 Snapshot helpers (run before and after tests)

```powershell
function Snap($dir, $out) { Get-ChildItem $dir -Recurse -File | Get-FileHash -Algorithm SHA256 | Select-Object Path, Hash | Export-Csv $out -NoTypeInformation }
function SameSnap($a, $b) { $x = Import-Csv $a; $y = Import-Csv $b; if (Compare-Object $x $y -Property Path, Hash) { "DIFFERENT" } else { "SAME" } }
function GameHashes { Get-FileHash C:\LLTest\game\LastLight.exe, C:\LLTest\game\LastLight.pck | Select-Object Path, Hash }
function ResetGame { copy C:\LLTest\game0\* C:\LLTest\game\ -Force; Remove-Item C:\LLTest\game\*.update, C:\LLTest\game\*.restore -ErrorAction SilentlyContinue }
```

Keep a pristine copy of the 0.1.0 game in `C:\LLTest\game0\`, so `ResetGame` can put the game back between tests.

---

## 3. Tests

**Every test below needs a real Windows machine.** Run each on ENV-10 and ENV-11.

Unless a test says otherwise, start each one with:
- `ResetGame`;
- the launcher closed;
- no `%APPDATA%\LastLightLauncher\updates\journal.json`.

### W1. Fresh install and game-folder detection

| ID | Steps | Expected |
|---|---|---|
| W1.1 | Delete `%APPDATA%\LastLightLauncher`. Copy `LastLightLauncher.exe` + `.pck` **into** `C:\LLTest\game\`. Double-click `LastLightLauncher.exe` (no options). | SmartScreen may warn (unsigned): More info → Run anyway, and note it. The window opens: "LAST LIGHT · Launcher · version 0.1.0". **Installed: 0.1.0** (found in its own folder). Status: "The update server isn't set up yet." Taskbar icon is the island icon. |
| W1.2 | Run it from `C:\LLTest\launcher\` (a different folder) with no options. | **Installed: not found**. Settings shows "(none chosen)" or a red reason. |
| W1.3 | Settings → **Choose folder...** → pick `C:\LLTest\game`. Close and reopen the launcher. | The Windows folder picker opens. After choosing: "Last Light is here.", Installed 0.1.0. After reopening: still chosen (saved in `%APPDATA%\LastLightLauncher\launcher.cfg`). |
| W1.4 | Choose a folder with only `LastLight.exe` (no `.pck`). Press Play. | Settings: "LastLight.pck is missing beside LastLight.exe." Play: a message, and nothing starts. |
| W1.5 | Choose the right folder. Press **Play**, then press Play again at once, and again while the game runs. | The game starts **once** (one `LastLight.exe` in Task Manager). The button shows "Playing..." until the game closes, then "Play". |
| W1.6 | ENV-11-DPI (150%): open the launcher; resize the window down to its smallest. | Text sharp; nothing cut off at 960×600 or at the minimum 800×500. |
| W1.7 | Start `LastLight.exe` yourself (not from the launcher), then press Play in the launcher. | "Last Light is already running." (the `tasklist` check), and no second copy. |

### W2. Successful signed update (0.1.0 → 0.2.0)

| ID | Steps | Expected |
|---|---|---|
| W2.1 | Snapshot `%APPDATA%\LastLight` (section 2.7). Start the launcher with `good.json`. | Installed 0.1.0, **Latest 0.2.0**, "Version 0.2.0 is available.", the notes shown, **Update to 0.2.0** enabled. |
| W2.2 | Press **Update to 0.2.0**. Watch it to the end. | Progress shows "Downloading 0.2.0 · x MB of 41 MB · speed · %". Then "Checking the download...", then "Installing...". Then: "Last Light 0.2.0 is installed. The previous version (0.1.0) is backed up." Installed **0.2.0**, "Updated to 0.2.0. Ready to play.", Play enabled. |
| W2.3 | Check the files. | `LastLight.exe` → Properties → Details = 0.2.0. `GameHashes` equal the hashes in `good.json`. No `*.update` or `*.restore` files left. `%APPDATA%\LastLightLauncher\updates\backup\0.1.0-<time>\` holds the old two files, and their hashes equal `C:\LLTest\game0`. **No `journal.json`.** |
| W2.4 | Press Play. | 0.2.0 runs (the title screen, a short play). |
| W2.5 | Reopen the launcher with `good.json`. | "You have the latest version."; Update disabled. |
| W2.6 | Launcher with `slow.json` (about 400 KB/s); press Update, then **Cancel** while it downloads. | "Download cancelled. Nothing was changed."; game files unchanged; no partial file in `updates\download\`. |
| W2.7 | Snapshot `%APPDATA%\LastLight` again and compare with W2.1. | **SAME** (section W8). |

### W3. Bad releases

| ID | Steps | Expected |
|---|---|---|
| W3.1 | Launcher with `tampered.json` **and** `--require-signature`. | "The update information isn't signed by Last Light. It was ignored."; no update offered. |
| W3.2 | Launcher with `tampered.json` without `--require-signature`, then press Update. | The update is shown, but Update says: "This update's release information isn't signed by Last Light, so it can't be installed." Nothing downloaded. |
| W3.3 | Launcher with `unsigned.json` (no `.sig` exists), then press Update. | As W3.2: refused. |
| W3.4 | Launcher with `badsha.json`, then press Update. | Downloads, then: "The download doesn't match the release's checksum (SHA-256). It was deleted; nothing was changed." Game hashes unchanged. |
| W3.5 | Launcher with `notzip.json`, then press Update. | "The download isn't a valid ZIP archive (...). Nothing was changed." |
| W3.6 | Launcher with `badextra.json`, then press Update. | "The package contains something it shouldn't (an unexpected file: .../install.bat). It was rejected; nothing was changed." `install.bat` never appears anywhere and never runs. |
| W3.7 | After W3.4–W3.6: `GameHashes`; look for `updates\staging\`. | Game unchanged; staging empty or absent; no journal. |

### W4. Interrupted installation (real process kills)

**Why a helper is used:** install takes about 2 seconds, too short to kill by hand at an exact point. So these tests run the **same install code** in a separate process using `launcher/tools/crash_install.gd`. It pauses after N files have been swapped and prints `UPDATER PAUSED`. The test then kills it with **`taskkill /F`**, the same as a crash or power cut: no clean-up runs. Recovery is then done by the **real `LastLightLauncher.exe`**.

The helper writes the **real** launcher journal (`%APPDATA%\LastLightLauncher\updates\journal.json`), so the launcher's start-up recovery finds it.

**Setup for each W4 test:**

1. `ResetGame`.
2. Unpack the 0.2.0 files to `C:\LLTest\staging\`.
3. Make sure the launcher's game folder is `C:\LLTest\game` (W1.3).

**Run the helper** in PowerShell window A, with N from the table below:

```powershell
$G = "C:\LLTest\Godot_v4.4.1-stable_win64_console.exe"
$J = "$env:APPDATA\LastLightLauncher\updates\journal.json"
& $G --headless --path C:\LLTest\repo\launcher --script res://tools/crash_install.gd -- --game=C:\LLTest\game --staging=C:\LLTest\staging --backup=$env:APPDATA\LastLightLauncher\updates\backup --journal=$J --version=0.2.0 --pause-after=N
```

When window A prints `UPDATER PAUSED after N swap(s)`, kill it from window B:

```powershell
taskkill /F /IM Godot_v4.4.1-stable_win64_console.exe
```

The `%APPDATA%\LastLightLauncher` path is the same for the helper and the exported launcher, because the launcher project uses the custom data folder `LastLightLauncher`.

| ID | Interruption | Helper option | Expected right after the kill | Then: start `LastLightLauncher.exe` (no options) | Expected after restart |
|---|---|---|---|---|---|
| W4.1 | **Before any file is replaced** | `--pause-after=0` | `journal.json` exists; game files = 0.1.0; `.update` copies present | message "Update recovered" | "The last update stopped before it changed anything. Your version 0.1.0 is as it was." Game = 0.1.0; journal and `.update` files gone. |
| W4.2 | **After replacing `LastLight.pck`** (only the .pck is new) | `--pause-after=1` | journal exists; `.pck` = 0.2.0, `.exe` = 0.1.0 (mixed) | "Update recovered" | "...was interrupted while installing. Your previous version 0.1.0 was restored from its backup and works again." Both files = 0.1.0 (hashes = `game0`); journal and temporary files gone. |
| W4.3 | **After replacing `LastLight.exe`** (both files new: the `.exe` is swapped second) | `--pause-after=2` | journal exists; both files = 0.2.0 | "Update recovered" | "The last update to 0.2.0 had finished installing before the launcher stopped. It is complete." Installed 0.2.0; journal gone. |
| W4.4 | **During rollback** (see the procedure below) | the launcher, with real locks | "Installing..." while rollback retries | kill the launcher **during** the rollback retries | After releasing the locks and restarting: restored to 0.1.0 as W4.2, or "untouched", depending on how far the rollback got. **Never** a missing or broken game with the journal gone. |
| W4.5 | Damaged backup: W4.2's kill, then overwrite `updates\backup\0.1.0-*\LastLight.exe` with a few bytes | `--pause-after=1` | as W4.2 | "Update needs attention" | "...the previous version couldn't be restored automatically. Nothing more was changed. The backup is in: ..." Game files left exactly as after the kill; **journal kept**. |
| W4.6 | Update refused while a journal is waiting. After a W4.2 kill, **copy** `journal.json` to `C:\LLTest\results\journal_copy.json` before restarting. Restart the launcher (it recovers), then start it with `good.json`. With it open, copy `journal_copy.json` back to `%APPDATA%\LastLightLauncher\updates\journal.json` and press Update. | `--pause-after=1` | | | "An earlier update was interrupted. Restart the launcher so it can put that right first." Close and reopen the launcher: it finds the game already as before ("stopped before it changed anything") and removes the journal. |

**W4.4 procedure (during rollback, real locks).** This uses the lock scripts from W5:

1. Start the lock watcher from **W5.3** (it makes the rollback fail by locking the files).
2. Start the launcher with `good.json` and press Update.
3. When the progress line says "Installing...", the rollback is retrying, for up to about 13 s per file operation. **Kill the launcher** during that time:

   ```powershell
   taskkill /F /IM LastLightLauncher.exe
   ```

4. Close the watcher window, which releases the locks.
5. Start the launcher again (no options) and record the recovery message.

### W5. File locks (real Windows locks, held by PowerShell)

**How the locks are made:** PowerShell opens a file with `FileShare.Read`. Others can still read it, so the launcher's hashing and backups work, but **nobody can delete, replace or rename it**. That's the same kind of lock a running program or an antivirus scan holds.

**Timing:** each script waits for `LastLight.pck.update` to appear before locking. That file appears just after the backup is made and just before the files are swapped, so the backup itself isn't blocked.

**W5.1: brief lock** (should succeed after retries). Run in window B, then press Update in the launcher (`good.json`):

```powershell
$g = "C:\LLTest\game"
while (-not (Test-Path "$g\LastLight.pck.update")) { Start-Sleep -Milliseconds 5 }
$f = [IO.File]::Open("$g\LastLight.exe", 'Open', 'Read', 'Read')
"locked"; Start-Sleep -Seconds 3; $f.Close(); "released"
```

**W5.2: persistent lock** (should roll back). Same, but don't release until the launcher shows its result:

```powershell
$g = "C:\LLTest\game"
while (-not (Test-Path "$g\LastLight.pck.update")) { Start-Sleep -Milliseconds 5 }
$f = [IO.File]::Open("$g\LastLight.exe", 'Open', 'Read', 'Read'); "locked: press Enter to release after the launcher reports"; Read-Host; $f.Close()
```

**W5.3: a lock that blocks the rollback, then recovery at the next start.** `LastLight.exe` is locked before its swap, and `LastLight.pck` is locked as soon as it has been swapped in (when `LastLight.pck.update` disappears). The rollback, which has to put the old `.pck` back, can't:

```powershell
$g = "C:\LLTest\game"
while (-not (Test-Path "$g\LastLight.pck.update")) { Start-Sleep -Milliseconds 1 }
$e = [IO.File]::Open("$g\LastLight.exe", 'Open', 'Read', 'Read'); "exe locked"
while (Test-Path "$g\LastLight.pck.update") { Start-Sleep -Milliseconds 1 }
$p = [IO.File]::Open("$g\LastLight.pck", 'Open', 'Read', 'Read'); "pck locked (after its swap): press Enter to release both after the launcher reports"
Read-Host; $p.Close(); $e.Close()
```

| ID | Lock | Expected result | Then |
|---|---|---|---|
| W5.1 | `LastLight.exe` held for 3 s during the swap | "Installing..." takes a few seconds longer (retries), then **installs 0.2.0** normally | `GameHashes` = 0.2.0; no journal |
| W5.2 | `LastLight.exe` held for the whole install | after about 13 s of retries: "**Update failed: previous version restored**" ("...couldn't replace LastLight.exe (is it in use?). Your previous version 0.1.0 was restored and still works."); **Retry update** offered | release the lock; game = 0.1.0; no journal; Retry update then succeeds |
| W5.3 | `LastLight.exe` held, and `LastLight.pck` held once it's swapped | "The update couldn't be installed (...), and restoring the previous version failed. The launcher will try again when it next starts. The backup is in: ..." | game files **mixed**; `journal.json` **kept**. Release both locks (Enter), close the launcher, start it again → "...Your previous version 0.1.0 was restored from its backup and works again."; game = 0.1.0; journal gone. |
| W5.4 | A real **antivirus** scan | with Defender real-time protection **on** (default), do W2.2 five times in a row (`ResetGame` between) | every run installs, or rolls back cleanly with a message; never a broken game. Note any run that took longer than usual. |
| W5.5 | **The game running** | start `LastLight.exe` 0.1.0 yourself, then press Update | "Last Light is running. Close the game, then press Update again." Nothing downloaded or changed. |

### W6. Insufficient disk space (real limits)

**What the update needs:** about **43 MB** (download) + **109 MB** (unpacked) + **109 MB** (backup), in `%APPDATA%\LastLightLauncher`, plus **109 MB** (the new files' temporary copies) in the game folder, plus **64 MB** spare. On one disk that's about **434 MB**.

**W6.1: same disk, too little space** (best on a VM). On the C: drive, which holds both `%APPDATA%` and `C:\LLTest\game`, fill the disk to leave about 300 MB free:

```powershell
$free = (Get-PSDrive C).Free; fsutil file createnew C:\LLTest\filler.bin ([int64]($free - 300MB))
```

Press Update (`good.json`) → expected: "**Not enough free disk space for the update: it needs about 4xx MB free, and there is 3xx MB.** Free some space and try again." Nothing is downloaded. Then delete `C:\LLTest\filler.bin`.

**W6.2: same disk, space runs out after the download.**

1. Fill C: to leave about **500 MB** free, which passes the check before downloading (about 434 MB).
2. Start the launcher with `slow.json` and press Update.
3. While it downloads, add a second filler file so only about **250 MB** are left:

   ```powershell
   fsutil file createnew C:\LLTest\filler2.bin 250000000
   ```

**Expected:** when the download ends, before anything is unpacked, "Not enough free disk space ...". The check after downloading needs about 391 MB on one disk: unpacked files + backup + the new files' copies + 64 MB. Nothing changed in the game folder.

**W6.3: different disks, the game folder's disk too small.** Make a small virtual disk:

1. Disk Management → Action → Create VHD → `C:\LLTest\small.vhdx`, **150 MB**, dynamic.
2. Initialize it, format it NTFS, and give it the letter G:.
3. Copy `C:\LLTest\game0\*` to `G:\game\`; that takes about 109 MB.
4. Start the launcher with `--game-dir=G:\game` and `good.json`.

Expected: "**Not enough free disk space in the game folder: the update needs about 173 MB free there, and there is ~40 MB.**" Nothing changed on G:.

**W6.4: different disks, enough space.** Make the VHD 400 MB instead. Expected: installs 0.2.0 on G:, with the backup on C: (`%APPDATA%`).

| ID | Expected |
|---|---|
| W6.1 | refused before downloading, with the needed and free sizes in MB |
| W6.2 | refused after downloading, before unpacking; game unchanged |
| W6.3 | refused: "...in the game folder..."; G: unchanged |
| W6.4 | installs on G:; backup on C: |

After the disk-space tests, delete the filler files and detach the VHD.

### W7. (Folded into W3)

The invalid signature, incorrect SHA-256, malformed ZIP and unexpected archive file tests are **W3.1–W3.6**.

### W8. Player saves, settings and account data are untouched

1. **Before the whole test run:** play Last Light 0.1.0 once.
   - Start a game, play a minute, change a setting (e.g. full screen), log in to a test account if you use one, and quit.
   - That creates `%APPDATA%\LastLight\save.json`, `settings.cfg` and `profile.cfg`.
2. **Snapshot it** (one line in PowerShell):

   ```powershell
   Snap "$env:APPDATA\LastLight" C:\LLTest\results\player_before.csv
   ```

3. **After each group** (W2, W3, W4, W5, W6), and at the very end:

   ```powershell
   Snap "$env:APPDATA\LastLight" C:\LLTest\results\player_after.csv
   SameSnap C:\LLTest\results\player_before.csv C:\LLTest\results\player_after.csv
   ```

   **Expected: `SAME` every time.**
   - The game itself rewrites these files when you play it (W1.5, W2.4, W9), so take a fresh "before" snapshot after any test where the game was played.
   - The rule being tested is that **the launcher** never changes them.
4. **At the end,** start Last Light (the version now installed):
   - Continue offers your game;
   - your settings are as you left them;
   - you're still logged in.
5. **Also check** that `C:\LLTest\game` never gains or loses files other than `LastLight.exe` and `LastLight.pck`. Put a file `C:\LLTest\game\my notes.txt` there at the start; it must survive every test.

### W9. Opening `LastLight.exe` directly after an interrupted install (a known limitation)

**The limitation:** recovery runs **only when the launcher starts**. If an install is interrupted and the player then opens `LastLight.exe` directly, without the launcher, nothing repairs the game first. This test **records what happens; it isn't expected to pass cleanly.**

| ID | Steps | What to record | Expected (current behaviour) |
|---|---|---|---|
| W9.1 | W4.1's kill (before any swap), then double-click `C:\LLTest\game\LastLight.exe` | does it start? | **Starts normally** (both files still 0.1.0). The journal stays until the launcher next starts. |
| W9.2 | W4.2's kill (the `.pck` is new, the `.exe` is old), then open `LastLight.exe` directly | does it start? errors? | **Undefined.** With this plan's test package (the same game relabelled), it will probably start. With a real new release, an old `.exe` with a new `.pck` may refuse to start, crash, or misbehave. Record exactly what happens. |
| W9.3 | W4.3's kill (both new), then open `LastLight.exe` directly | does it start? | **Starts as 0.2.0**. The journal stays until the launcher runs and completes it. |
| W9.4 | After each of W9.1–W9.3: start the launcher | the recovery message | as W4.1–W4.3: the launcher puts things right at its start |
| W9.5 | Check the player data | `SameSnap` | the launcher doesn't change it. Playing the game in W9.2/W9.3 may change the save, as normal play does. |

**Recommendation for later (not part of this plan):** the game could check for the launcher's journal at start and tell the player to open the launcher first. That would need a game change, which isn't made here.

### W10. Retry after a network failure (optional)

| ID | Steps | Expected |
|---|---|---|
| W10.1 | Make a manifest whose package URL uses `/flaky/` instead of `/files/`; press Update; then press **Retry update** | first: "The download failed (the connection broke off after x of 41 MB). Nothing was changed; you can try again." Second: installs. |
| W10.2 | Stop the mock server (Ctrl+C in its window) and press **Check again** | "Couldn't reach the update server (can't connect)." |

### W11. A release build ignores test mode

| ID | Steps | Expected |
|---|---|---|
| W11.1 | With the **release** launcher build, run the W-test command line (`-- --dev --public-key=... --manifest-url=http://127.0.0.1:8871/files/good.json`) | no "TEST MODE" under the title; "The update address must use HTTPS (...)" (local http refused); nothing installable |

---

## 4. Results table (fill in on Windows)

Every row needs a real Windows machine. Record the Windows build (`winver`) for each environment at the top:

- **ENV-10 build:** ______
- **ENV-11 build:** ______

| ID | Test | Expected result | Actual result (ENV-10) | Actual result (ENV-11) | Pass/Fail | Notes |
|---|---|---|---|---|---|---|
| W1.1 | Fresh start in the game folder | finds 0.1.0; "not set up yet"; island icon | | | | SmartScreen? |
| W1.2 | Started from another folder | "not found" | | | | |
| W1.3 | Choose folder; remembered | Windows folder picker; 0.1.0; kept after reopening | | | | |
| W1.4 | Folder without `.pck` | "LastLight.pck is missing..."; Play refused | | | | |
| W1.5 | Play once only | one `LastLight.exe`; "Playing..." | | | | |
| W1.6 | 150% scaling, smallest window | readable, nothing cut off | | | | |
| W1.7 | Game started outside the launcher | "already running" (`tasklist`) | | | | |
| W2.1 | Signed update offered | latest 0.2.0, notes, Update enabled | | | | |
| W2.2 | Download, check, install | progress → "0.2.0 is installed" | | | | time taken |
| W2.3 | Files after install | hashes = manifest; backup = 0.1.0; no journal or temporary files | | | | |
| W2.4 | Play 0.2.0 | runs | | | | |
| W2.5 | Up to date | "latest version"; Update off | | | | |
| W2.6 | Cancel download | "cancelled"; nothing changed | | | | |
| W3.1 | Tampered, signatures required | "isn't signed ... ignored" | | | | |
| W3.2 | Tampered, shown | install refused (unsigned) | | | | |
| W3.3 | Unsigned | install refused | | | | |
| W3.4 | Wrong SHA-256 | checksum message; nothing changed | | | | |
| W3.5 | Not a ZIP | "not a valid ZIP"; nothing changed | | | | |
| W3.6 | Unexpected file (`install.bat`) | rejected; the script never runs | | | | |
| W3.7 | Nothing left behind | game unchanged; no staging or journal | | | | |
| W4.1 | Killed before any swap → restart | "stopped before it changed anything"; 0.1.0 | | | | |
| W4.2 | Killed after the `.pck` swap → restart | "previous version 0.1.0 was restored" | | | | |
| W4.3 | Killed after the `.exe` swap (both new) → restart | "finished ... It is complete"; 0.2.0 | | | | |
| W4.4 | Killed during rollback → restart | restored (or untouched); never broken with the journal gone | | | | what message? |
| W4.5 | Damaged backup → restart | "couldn't be restored automatically"; nothing more changed; journal kept | | | | |
| W4.6 | Update while a journal waits | "Restart the launcher..." | | | | |
| W5.1 | Brief real lock | retried, installs 0.2.0 | | | | extra seconds? |
| W5.2 | Persistent real lock | rolled back to 0.1.0 after about 13 s; Retry offered | | | | |
| W5.3 | Lock blocks rollback → restart | journal kept; restart restores 0.1.0 | | | | |
| W5.4 | Defender scanning, 5 installs | all clean (installed or rolled back) | | | | |
| W5.5 | Game running | "Last Light is running..."; nothing changed | | | | |
| W6.1 | Same disk, too little space | refused before download, with sizes | | | | free MB |
| W6.2 | Same disk, space gone after download | refused before unpacking | | | | |
| W6.3 | Game disk too small (VHD) | refused, "...in the game folder..." | | | | |
| W6.4 | Game on another disk, enough space | installs; backup on C: | | | | |
| W8 | Player data after every group | `SAME` each time; game still works, logged in | | | | |
| W9.1 | Direct launch after a kill before any swap | starts normally | | | | |
| W9.2 | Direct launch after a kill after the `.pck` swap (mixed) | **record behaviour** (limitation) | | | | |
| W9.3 | Direct launch after a kill after both swaps | starts as 0.2.0 | | | | |
| W9.4 | Launcher after W9.1–W9.3 | recovers as W4.1–W4.3 | | | | |
| W10.1 | Interrupted download → Retry | failure message, then installs | | | | |
| W10.2 | Server offline | "Couldn't reach the update server" | | | | |
| W11.1 | Release build given `--dev` | no TEST MODE; local http refused | | | | |

**Until these rows are filled in from real Windows runs, the launcher's Windows behaviour is unverified.**

---

## 5. Exact steps on your Windows PC

The short version, in order. Sections 2–3 above have the details.

1. **Make a safe place to test.** Preferably a Windows 10 VM and a Windows 11 VM with snapshots. On your own PC, at least make sure your real Last Light saves are backed up: copy `%APPDATA%\LastLight` somewhere safe.
2. **Install the tools:** Python 3, Node.js 18+, the Godot 4.4.1 Windows editor (the `win64_console.exe`), and a copy of the repository.
3. **Make the folders** `C:\LLTest\{game, game0, launcher, server, keys, repo, results, staging}`. Then fill them:
   - the 0.1.0 `LastLight.exe` + `LastLight.pck` → `game\` and `game0\`;
   - the launcher build → `launcher\`;
   - the repository's `last-light\launcher` and `last-light\tools` → `repo\`;
   - in `C:\LLTest\`, run `npm install resedit@2.0.3 pe-library@1.0.1`.
4. **Prepare the test material:** run the commands in **2.1** (key pair), **2.2** (the 0.2.0 package; also unpack it to `C:\LLTest\staging\` for W4), **2.3** (bad packages) and **2.4** (save `make_manifest.mjs`, then make the six manifests).
5. **Start the mock server** (2.5) in its own PowerShell window, and leave it running.
6. **Load the helpers:** paste the helper functions from **2.7** into a second PowerShell window.
7. **Create player data:** play Last Light 0.1.0 for a minute, set a setting, log in if you use an account, and quit. Then take the "before" snapshot:

   ```powershell
   Snap "$env:APPDATA\LastLight" C:\LLTest\results\player_before.csv
   ```

8. **Run W1:** W1.1–W1.7, in the order listed.
9. **Run W2** with the launcher command from **2.6** and `good.json`. After W2, take the W8 snapshot check.
10. **Run W3**, `ResetGame` before each; then the W8 check.
11. **Run W4**, `ResetGame` before each: W4.1, W4.2 and W4.3 with the Godot helper and `taskkill`, restarting the launcher after each. Then W4.5. Then W4.4, which uses the W5.3 watcher. Then the W8 check.
12. **Run W5:** W5.1, W5.2 and W5.3 with the PowerShell lock scripts, then W5.4 and W5.5. Then the W8 check.
13. **Run W6** (VM recommended): W6.1 and W6.2 with `fsutil` filler files on C:, then W6.3 and W6.4 with a small VHD as G:. Delete the fillers and detach the VHD afterwards. Then the W8 check.
14. **Run W9:** repeat the W4.1, W4.2 and W4.3 kills; after each, double-click `LastLight.exe` directly and record what happens; then start the launcher and record its recovery.
15. **Optionally, run W10.**
16. **Record the results:** fill in the results table (section 4) for ENV-10 and ENV-11, with `winver` builds, screenshots in `C:\LLTest\results\`, and notes. Send me the filled table, `results\*.csv` and any odd messages or screenshots.
17. **Clean up:** restore the VM snapshot, or delete `C:\LLTest`, `%APPDATA%\LastLightLauncher`, and the test key (`C:\LLTest\keys`). If you tested on your own PC, put your saved copy of `%APPDATA%\LastLight` back if anything looks wrong. W8 should show it never changed.
