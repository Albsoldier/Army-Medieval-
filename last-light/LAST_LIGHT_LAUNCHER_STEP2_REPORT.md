# Last Light launcher, step 2: downloading and safe installation

Branch: `claude/last-light-launcher-step2`. Not merged, not deployed. No R2 bucket, no uploads, no production hosting. The game, its save format, the browser version and the backend are unchanged.

**Base:** this branch builds on `claude/last-light-update-launcher` (step 1), which isn't merged into `main` yet. A pull request from this branch will include step 1 unless step 1 is merged first.

## Summary

The launcher now downloads a release, checks it, and installs it with a backup and automatic rollback:

- **Download:** HTTPS only, from an approved host, with no redirects. It shows percentage, size and speed, and can be cancelled or retried.
- **Checks:** the package's size and SHA-256; a strict ZIP check; each unpacked file's size and SHA-256; and the new `LastLight.exe`'s own version.
- **Install:** staged. The current version is backed up outside the game folder, the new files are swapped in and checked, and any failure puts the old version back.
- **Signature required:** installing needs a release whose manifest signature verified. This can't be switched off.
- **Never touched:** player data (`%APPDATA%\LastLight`: saves, settings, account).

**Reliability update** (section 8a):
- **Interrupted installs:** a persistent install journal; recovery at launcher start, proved by really killing an install process part-way.
- **Disk space:** checked before downloading, before unpacking and before installing.
- **Memory:** streaming ZIP extraction. Peak memory while unpacking the real package fell from **144 MB to 6.6 MB**.
- **Windows file locks:** file operations are retried. Lock tests are **simulated on Linux, not run on Windows**.

**Testing:**

- **35/35 update tests** pass against a local mock server, with signatures required throughout.
- **21/21 reliability tests** pass.
- **The 17 step 1 tests** still pass.
- **A real-size run** on the actual 97 MB `LastLight.exe`.
- **Running it on Windows: NOT TESTED**, because this environment can't run Windows programs. That includes Windows file locking, antivirus scanning and SmartScreen.

## 1. Files changed

| File | Change |
|---|---|
| `launcher/scripts/updater.gd` (new) | download, checks, staging, backup, install, rollback |
| `launcher/scripts/launcher.gd` | uses the updater: progress, Cancel / Installing / Retry, messages, signature status, buttons disabled while updating |
| `launcher/tools/mock_update_server.py` (new) | local mock update server: normal, cut off once, always cut off, slow, redirect |
| `launcher/tools/make_test_packages.py` (new) | stand-in game files and 14 test packages (good and malicious) |
| `launcher/tools/update_test.gd`, `run_update_test.sh` (new) | the 35 update tests |
| `launcher/tools/real_size_test.gd` (new) | the steps on real-size files, timed |
| `launcher/tools/update_shots.gd` (new) | screenshots |
| `launcher/tools/reliability_test.gd`, `run_reliability_test.sh`, `crash_install.gd` (new) | the 21 reliability tests; `crash_install.gd` runs an install in its own process so a test can kill it part-way |
| `launcher/tools/memory_probe.gd` (new) | peak memory, whole-file vs streamed unpacking |
| `perf/launcher_step2/` | screenshots and test results |

**Not changed:** the game (`game/`), the browser build, the server and Worker, the save format, and the CI workflow.

## 2. Downloading

- **Only from the checked manifest:** the package address comes only from the manifest, which has already passed step 1's checks. The updater checks the address again before downloading: HTTPS, and a host on `allowed_hosts`. Plain `http://127.0.0.1` is allowed only in `--dev` mode, for local tests.
- **No redirects** (`max_redirects = 0`): a redirect could lead off the approved host, so it's treated as a failure. The R2 custom domain serves files directly, so none is needed.
- **Size limit:** the response may be at most the manifest's size plus one byte; anything bigger is cut off and rejected.
- **Where it goes:** streamed to disk, never into memory, at `%APPDATA%\LastLightLauncher\updates\download\<name>.zip.part`, the launcher's own data folder.
- **Progress** (every frame, speed averaged every half second):

  ```
  Downloading 0.2.0 · 1.4 MB of 41.1 MB · 0.4 MB/s · 3%
  ```

- **Cancel:** while downloading (and while checking), the Update button becomes **Cancel**. Cancelling stops the transfer and deletes the partial file; nothing else changes.
- **Failures:** each one gives a plain message ("the connection broke off after 2.6 of 5.3 MB", "can't connect to the server", "the server redirected elsewhere, which isn't allowed", "the server answered 404"). The partial file is deleted, and the button becomes **Retry update**. A stalled transfer (no data for 30 seconds) is stopped the same way.
- **Retry** starts the download again from the beginning; resuming isn't supported yet.
- **Nothing downloaded is ever run**, during downloading or at any other time.

## 3. Checking the download (`Updater.prepare_package`, on a background thread)

In order; any failure deletes the download and staging and changes nothing in the game folder:

1. **Complete:** the file's size equals the manifest's `package.size`. A cut-off download fails here ("incomplete").
2. **Checksum:** SHA-256 of the whole file equals `package.sha256`.
3. **A valid ZIP:** the launcher reads the ZIP's own directory itself (`Updater.zip_directory`). If it isn't one: "not a valid ZIP archive". Multi-part and ZIP64 archives are refused.
4. **Contents** (`Updater.zip_plan`, applied to every name in the archive):
   - **Allowed:** `LastLight.exe` and `LastLight.pck` (both required), plus an optional `README.txt` that is never installed. Either at the top of the archive or inside **one** folder, which is how `tools/package_windows.sh` makes it.
   - **Refused:**
     - any other file (`evil.dll`, `install.bat`, ...);
     - a second folder, or files both inside and outside the folder;
     - names given twice, control characters, or names over 260 characters;
     - `..` or `.` parts, absolute paths (`/x`), backslashes (`a\b`), drive letters (`C:/...`) and empty parts (`a//b`).
5. **Before unpacking anything:** each game file's size in the ZIP directory must equal the manifest's, which stops ZIP bombs. Encrypted entries are refused, and only "stored" and "deflate" compression are accepted.
6. **Unpack only the two allowed files**, by their allowed names, into the staging folder `%APPDATA%\LastLightLauncher\updates\staging\<version>\`. Nothing is unpacked from a path inside the archive, so a malicious name can't write anywhere.
   - **Streamed** (`Updater.extract_entry`), 1 MB at a time, hashing as it goes. The whole archive and the whole file are never in memory (section 8a).
   - Each entry's local header must agree with the directory.
   - A deflated file's CRC-32 is checked by zlib, and its size can't exceed the stated size.
7. Each staged file's **size and SHA-256** equal the manifest's `files` entry.
8. The staged `LastLight.exe`'s **own version** (from its version resource) equals the manifest's version.

## 4. Installing (`Updater.install_files`, on a background thread)

**Before installing:**

- **The game must not be running.** The check runs when Update is pressed, and again after the download has been checked, just before installing. If the game is running, installation is refused: "Last Light is running. Close the game, then press Update again." The launcher never closes the game itself.
- **Install can't be cancelled.** During install the button shows **Installing...** and is disabled. Install takes about 2 s on real files and always either finishes or rolls back; if the launcher is stopped part-way, recovery at its next start finishes or undoes it (section 8a).

**Disk space:** checked again here (section 8a).

**The steps:**

0. **Write the journal** (`%APPDATA%\LastLightLauncher\updates\journal.json`). It records the game folder, the old and new versions, the backup's place, and the SHA-256 of the old and the new files. It is written through a temporary file, then put in place, so a crash leaves either the old journal or the new one, never half of one. It's removed only once the install is complete or fully rolled back.
1. **Back up** the installed `LastLight.exe` and `LastLight.pck` to `%APPDATA%\LastLightLauncher\updates\backup\<old version>-<time>\`, outside the game folder, and check each copy's SHA-256 against the original. If the backup fails, nothing is changed.
2. **Copy** the staged files into the game folder as `LastLight.pck.update` and `LastLight.exe.update`, and check their SHA-256. If this fails, the temporary copies are removed and nothing is changed.
3. **Swap in** each file: remove the old one, then rename the `.update` copy into its place. Every file operation is retried with growing pauses, about 13 s in all, before it counts as a failure (section 8a).
4. **Check the installed files:** each SHA-256, and the version written in `LastLight.exe`.
5. **On any failure in steps 3–4: roll back.** The backup is copied back and checked against the original SHA-256s, and the temporary files are removed. Message: "The update couldn't be installed (...). Your previous version 0.1.0 was restored and still works." The restore puts each file back through a checked temporary copy (`.restore`), so a game file is only removed once its checked replacement is ready. If even the restore failed, the journal is **kept**, the message gives the backup's location, and the launcher tries again at its next start.
6. **On success, only then:**
   - the new version is recorded (`launcher.cfg [game] installed_version`);
   - staging and the download are removed;
   - the one backup of the previous version is kept, and older backups are removed.

**Where it writes:** in the game folder, only `LastLight.exe`, `LastLight.pck` and their temporary `.update` and `.restore` copies; everywhere else, only under the launcher's own `updates` folder.

## 5. Protecting player data

- **What the updater never opens, reads, writes, moves or deletes:**
  - anything in `%APPDATA%\LastLight\` (saves, `settings.cfg`, `profile.cfg` with the account token);
  - cloud save information;
  - any file in the game folder other than the two game files.
- **Tested:**
  - a stand-in `%APPDATA%\LastLight` (save, settings, a profile with a token) had identical SHA-256s after all 35 tests, through installs, rejections and a rollback;
  - this machine's real Last Light data folder was also unchanged (166 files);
  - a player's own files in the game folder (`my notes.txt`, `screenshots/shot1.png`) were kept.

## 6. The launcher window

Screenshots are in `perf/launcher_step2/`. They were taken on Linux with the same engine, during a real run against the mock server; the release notes in them are made up.

| Screenshot | |
|---|---|
| `1_update_ready.jpg` | a signed update offered: **Update to 0.2.0** |
| `2_downloading.jpg` | "Downloading 0.2.0 · 1.4 MB of 41.1 MB · 0.4 MB/s · 3%", **Cancel**; Play, Settings and Check again disabled |
| `3_cancelled.jpg` | "Download cancelled. Nothing was changed." |
| `4_checking.jpg` | "Checking the download (SHA-256) and the files inside..." |
| `5_installing.jpg` | "Installing: backing up your current version, then replacing ...", **Installing...** (disabled) |
| `6_installed.jpg` | installed 0.2.0, "Updated to 0.2.0. Ready to play.", **Play** enabled |
| `7_rejected_checksum.jpg` | "The download doesn't match the release's checksum (SHA-256). It was deleted; nothing was changed." |
| `8_rolled_back.jpg` | the rollback message, **Retry update** |
| `9_game_running.jpg` | "Last Light is running. Close the game, then press Update again." |

Only one update can run at a time. While one runs, the Update button is Cancel (or disabled while installing), and any other attempt to start an update is refused ("An update is already in progress").

## 7. Security

| Requirement | How |
|---|---|
| HTTPS only | the manifest and the package; no redirects; plain http only to 127.0.0.1 in `--dev` |
| Approved hosts only | `allowed_hosts`, checked when the manifest is read and again before downloading |
| SHA-256 | the package, and each installed file (staged, temporary copy, installed) |
| Strict allowlist | only `LastLight.exe` and `LastLight.pck` install; the manifest can't name any other path |
| Safe ZIP extraction | names checked first; files written only under their two allowed names |
| No commands, no downloaded scripts | the manifest has no such field and unknown fields are dropped; packages with scripts are refused; nothing downloaded is run |
| No credentials in the launcher | none; uploads (later) use a token kept outside the repository and the launcher |
| Signed manifests | **installing always needs a verified signature**, even when unsigned updates may be shown. There's no setting to turn this off, so until the public key is committed (step 1, section 5), no update can be installed. The tests sign with a throwaway key given to the launcher in `--dev` mode only (`--public-key` / `test_public_key` are ignored otherwise). |
| Windows security protections | none disabled or worked around: no elevation request, no SmartScreen or antivirus workarounds |

## 8. Tests

**How they were run:** Godot 4.4.1 on Linux, through the real launcher scene, against `launcher/tools/mock_update_server.py` (local only, never production), with **signatures required** (a throwaway key per run).

- **Packages:** 14, from `make_test_packages.py`. They use stand-in game files: a minimal Windows-program header with a version resource, padded to 3 MB, and random PCK data.
- **Command:** `launcher/tools/run_update_test.sh`.
- **Results:** `perf/launcher_step2/update_test.txt`.

**Your list:**

| # | Test | Result |
|---|---|---|
| 1 | Successful download (with progress "4.8 MB of 5.3 MB ... 90%") | PASS |
| 2 | Correct SHA-256: installed files match the release | PASS |
| 3 | Incorrect SHA-256: rejected, game untouched | PASS |
| 4 | Interrupted download: "connection broke off after 2.6 of 5.3 MB", **Retry update**, then success | PASS |
| 5 | Invalid ZIP: rejected | PASS |
| 6 | Unexpected files (`evil.dll`, `install.bat`): rejected | PASS |
| 7 | Path traversal (`../LastLight.exe`), absolute path, backslash path, drive letter: all rejected | PASS ×4 |
| 8 | Missing executable in the package: rejected | PASS |
| 9 | Missing PCK in the package: rejected | PASS |
| 10 | Successful installation: version recorded only after, Play enabled, one backup kept outside the game folder, no temporary files left | PASS ×4 |
| 11 | Failed installation part-way: **rolled back** to 0.1.0 (files byte-identical), version record unchanged, message says so, retry then succeeds | PASS ×3 |
| 12 | Game running: refused when Update is pressed, and also when the game starts during the download (refused before installing) | PASS ×2 |
| 13 | Existing saves unchanged (stand-in `%APPDATA%\LastLight`, this machine's real game data, the player's own files in the game folder) | PASS |
| 14 | Repeated attempts: a second update while one runs is refused; when up to date, nothing is done; retry after failures works | PASS ×2 |
| 15 | Offline server: "can't connect to the server", game untouched | PASS |

**Also covered:**

| Test | Result |
|---|---|
| Unsigned manifest when signatures are required: not offered | PASS |
| Unsigned update shown (signatures not required) but **refused for installing** | PASS |
| Package host not approved: refused | PASS |
| Redirect: refused | PASS |
| Download that is always cut off: rejected | PASS |
| Cancel during a download: partial file removed, nothing changed | PASS |
| ZIP with files at the top level (no folder) installs | PASS |
| `.exe` claiming the wrong version (hash listed in the manifest): rejected | PASS |
| A tampered file inside the ZIP: rejected | PASS |

**Total: 35/35.** The step 1 launcher tests still pass: 17/17.

**Real size** (`real_size_test.gd`, `perf/launcher_step2/real_size_test.txt`): the actual 97 MB `LastLight.exe` 0.1.0 and its `.pck` were installed, then a 43 MB package holding a copy relabelled 0.2.0 was checked and installed.

- Check, unpack and check: **0.9 s** (1.4 s after the reliability update, section 8a).
- Back up, install and check: **1.4 s** (1.9 s after the reliability update, section 8a).
- Version 0.1.0 → 0.2.0.

**Windows build:** `tools/build_launcher_windows.sh` builds `LastLightLauncher.exe` (97.5 MB) and `LastLightLauncher.pck` (188 KB) with the final step 2 code, including the reliability update. **Running it on Windows: NOT TESTED.**

## 8a. Reliability improvements

### Interrupted installs: the journal and recovery

**What's recorded:** before the backup starts, `install_files` writes `updates/journal.json`:

- the game folder;
- the old and new versions;
- the backup's place;
- the SHA-256 of the **original** files and of the **expected** new files;
- a state: `backing_up`, then `installing`; `rollback_failed` if a rollback couldn't finish.

The journal is replaced as a whole (a temporary file, then put in place). It's removed only when the install is complete and checked, or fully rolled back.

**At every launcher start** (`Updater.recover`, from `launcher.gd`), if a journal is present, the game files' **actual** SHA-256s decide what happened:

| The game files now | What recovery does | Message |
|---|---|---|
| both exactly the new version | **completes**: records the new version, removes temporary files and the journal | "...had finished installing before the launcher stopped. It is complete." |
| both exactly the old version | **leaves them**: removes temporary files and the journal | "...stopped before it changed anything." |
| anything else (one swapped, one missing, a temporary file left) | **restores** the backup, but only if every backed-up file matches the recorded original SHA-256. Each file goes back through a checked `.restore` copy, then the journal is removed | "...was interrupted while installing. Your previous version 0.1.0 was restored from its backup and works again." |
| as above, but the backup is missing or damaged | **changes nothing**, **keeps the journal**, gives the backup's place | "...couldn't be restored automatically. Nothing more was changed." |
| the journal can't be read | changes nothing | explains, gives the journal's place |

**Guarantees:**

- **The only valid copy is never deleted:** a game file is replaced only by a copy whose SHA-256 has just been checked.
- **Updates wait for recovery:** while a journal is present, a new update is refused ("An earlier update was interrupted. Restart the launcher...").
- **Player data:** recovery only touches the two game files, their temporary copies and the launcher's own `updates` folder.

### Disk space

`Updater.static_space_check` uses Godot's `DirAccess.get_space_left()`. It checks three times, and each time the update stops cleanly, before changing anything, with a message like:

> "Not enough free disk space for the update: it needs about 129 MB free, and there is 40 MB. Free some space and try again."

1. **Before downloading:** the launcher's data folder needs room for the package, the unpacked files and the backup; the game folder needs room for the new files' temporary copies. If both report the same free space (the same disk), the total of both is required. There's always 64 MB spare.
2. **After downloading, before unpacking:** room for the unpacked files and the backup.
3. **Before installing:** room for the backup and the temporary copies.

If the free space can't be read, the check doesn't block. Writes then fail safely, and a failed write changes nothing.

### Memory: streaming ZIP extraction

**Before:** Godot's `ZIPReader` can only read a whole entry into memory.

**Now:** the launcher reads the ZIP itself:

- the directory from the end of the file, then each entry's local header;
- stored data is copied in 1 MB pieces;
- deflated data goes through Godot's `StreamPeerGZIP`, fed as a gzip stream: a gzip header, the ZIP's raw deflate data, then a trailer of the ZIP directory's CRC-32 and size. zlib therefore also checks the CRC-32.
  - **Why gzip:** a zlib-header wrapper was tried first, and zlib then held back the last 9 bytes of a file (found by the tests).
- the output is hashed as it's written.

**Every security check is kept:**

- the same name rules (`zip_plan`);
- sizes are checked against the manifest before anything is unpacked;
- each local header must agree with the directory;
- encrypted, unknown-compression and ZIP64 entries are refused;
- output can't exceed the stated size;
- the SHA-256 of each file.

**Measured on the real 43 MB package** (the 97 MB `LastLight.exe` and 12 MB `.pck`; `memory_probe.gd`, each mode in its own process):

| | Peak memory over start | Time |
|---|---|---|
| Before (`ZIPReader`, whole files) | **144.0 MB** | 0.6 s |
| Now (streamed, 1 MB pieces) | **6.6 MB** | 1.1 s |

The unpacked files were byte-identical either way. With all checks, the whole real-size update now takes about 1.4 s to check and unpack, and 1.9 s to back up, install and check (`real_size_test.txt`; 0.1.0 → 0.2.0).

### Windows: replacing files and file locks (reviewed; tests simulated)

- **Replacing a file:** Godot's rename on Windows doesn't replace an existing file, so each swap removes the old file, then renames the checked `.update` copy into its place. The moment in between isn't atomic. A crash there leaves a missing or mixed file, which the journal and the checked backup cover (above).
  - A true atomic replace (Windows `ReplaceFileW` or `MoveFileExW` with `MOVEFILE_REPLACE_EXISTING`) isn't available from GDScript; it would need a GDExtension.
- **Locks:** Windows refuses to delete or replace a file that's open. That happens for a game still running (checked before installing), a game that has just closed, antivirus scanning the new `.exe`, or backup and indexing tools. Every copy, remove and rename is retried 8 times with pauses of 0.1, 0.2, 0.4 ... 6.4 s (about 13 s in all) before counting as a failure, and a failure rolls back.
- **What's simulated:** the tests make Godot's file operations fail on purpose, as a locked file would. That's **simulated Windows behaviour on Linux, not a test on Windows.** Real Windows locking, antivirus timing and SmartScreen remain untested.

### Reliability tests (`launcher/tools/run_reliability_test.sh`, Linux; `perf/launcher_step2/reliability_test.txt`)

| Test | Kind | Result |
|---|---|---|
| Install **killed (SIGKILL) after 1 of 2 files** swapped → recovery **restored** the old version, journal and temporary files gone, player's own file kept | real process kill | PASS |
| Install killed **after both files** swapped, before the end → recovery **completed** the new version | real process kill | PASS |
| Install killed **before any swap** → recovery found it **untouched** | real process kill | PASS |
| Killed install + **damaged backup** → recovery changes nothing, keeps the journal, names the backup | real kill + damaged file | PASS |
| Unreadable journal → nothing changed | | PASS |
| No journal → nothing to do | | PASS |
| **Launcher start after a killed install:** a new update is refused until recovery; the launcher restores at start, shows the message, and installed is 0.1.0 | real kill + real launcher | PASS |
| Free disk space read from the real disk | real | PASS |
| Disk space: too little on one disk; enough; too little in the game folder on another disk → the right messages | simulated free space | PASS |
| **Brief lock:** `LastLight.exe` can't be removed 3 times, then can → retried and installed | simulated Windows lock | PASS |
| **Held lock:** `LastLight.exe` never removable → rolled back, old version works | simulated Windows lock | PASS |
| A real failure writing into the game folder (a folder sits where the `.update` file must go) → nothing changed, no journal left | real failure | PASS |
| **Lock that also blocks the rollback** → `rollback_failed`, journal kept; next start (lock gone) → **restored** | simulated Windows lock + recovery | PASS |
| ZIP bomb (a 200 MB file of zeros in a 0.2 MB ZIP; the release says 2.3 MB) → refused in 1 ms, nothing unpacked | crafted archive | PASS |
| Local header disagrees with the directory → refused | crafted archive | PASS |
| Encrypted entry → refused | crafted archive | PASS |
| Unsupported compression (method 12) → refused | crafted archive | PASS |
| ZIP64 marker → refused | crafted archive | PASS |
| Wrong CRC-32 on a deflated file → refused (zlib) | crafted archive | PASS |
| Deflated good package → accepted, files exact | | PASS |
| Player data untouched | | PASS |
| **Total** | | **21/21** |

**Regression on the final code:**

- update tests **35/35** (signatures required, SHA-256, every rejection, rollback, saves);
- step 1 tests **17/17**;
- real size PASS;
- memory probe as above.

Mandatory signature verification, the SHA-256 checks, rollback and player-data protection are unchanged.

## 9. Remaining security concerns

- **Not run on Windows (the main gap):** real file locks, antivirus timing, the `tasklist` running check, SmartScreen and high-DPI scaling are untested. The lock handling was tested only by simulation.
- **Swap not atomic:** the swap is remove-then-rename. A crash in between is recovered at the next start from the journal and the checked backup, rather than being prevented. A true atomic replace needs a GDExtension (`ReplaceFileW`).
- **Recovery timing:** recovery runs when the launcher starts. Opening `LastLight.exe` directly after a crash, without the launcher, could meet a missing or mixed file until the launcher has been opened once.
- **No signing key yet:** installing needs a verified signature, so no update can install until a key pair exists and its public key is committed. The single-file signed manifest recommended in step 1 is still to do.
- **TLS:** the launcher relies on the certificate authorities built into Godot; there's no certificate pinning.
- **No resume:** interrupted downloads restart from zero.
- **No self-update for the launcher:** `min_launcher` only tells players a newer launcher is needed.

## 10. Remaining work

1. **Windows testing:** the launcher on Windows 10/11, end to end against a staging host, including locks and antivirus.
2. **Signing for real:** make the key pair offline, commit the public key, and move to a single signed file for the manifest.
3. **Hosting:** the R2 bucket and its custom domain; then set `manifest_url` and `allowed_hosts`, only when you decide to publish.
4. **Optional hardening:** an atomic replace through a small GDExtension; resumable downloads; the launcher updating itself.
