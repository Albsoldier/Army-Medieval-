# Last Light: production release guide (launcher updates)

**Stages 3 and 4 of the launcher:** production signing and release infrastructure (stage 3), and activating the production key (stage 4).

**Status (stage 4):**

| Step | State |
|---|---|
| Signing in the launcher and the release tool | built and tested (section 10) |
| Production key generated and backed up (section 2) | **waiting for you**, on your own PC |
| Public key installed in the launcher (section 3) | **not yet**: after you confirm the key is made and backed up |
| R2 bucket, domain, upload token (section 5) | not done |
| First release published (section 6) | not done |
| **Full Windows updater testing** | **skipped**: not run on Windows. Every test here ran on Linux; see `LAST_LIGHT_LAUNCHER_WINDOWS_TEST_PLAN.md`. |

Related: `LAST_LIGHT_LAUNCHER_STEP1_REPORT.md`, `LAST_LIGHT_LAUNCHER_STEP2_REPORT.md`, `LAST_LIGHT_LAUNCHER_WINDOWS_TEST_PLAN.md`.

---

## 1. How signing works

### 1.1 What is signed

| | |
|---|---|
| Files | `manifest.json` (the release description) and `manifest.json.sig` (its signature) |
| Algorithm | **RSA, PKCS#1 v1.5 padding, SHA-256** (Godot's `Crypto.verify(HASH_SHA256, ...)`; Node's `crypto.sign('sha256', ...)` with an RSA key) |
| Key size | production keys **3072 bits or more** (the tool refuses less) |
| Signed bytes | **the exact bytes of `manifest.json`**, as served. There is no canonicalisation: whitespace, key order and the final newline all count, and changing one byte breaks the signature. The tool writes the file as `JSON.stringify(m, null, 2) + "\n"` in UTF-8 and signs that. |
| Signature encoding | standard base64 of the raw signature, on one line, plus a newline, in `manifest.json.sig` |

### 1.2 Which key signed it

Every signed manifest names its key in a `signing` block, which is itself part of the signed bytes:

```json
"signing": {
  "environment": "production",
  "key_id": "<64 hex characters>"
}
```

- **`key_id`** is the SHA-256 (hex) of the public key's DER `SubjectPublicKeyInfo`: the bytes inside the `-----BEGIN PUBLIC KEY-----` PEM.
  - `node tools/release/release.mjs keyinfo --public <file>` prints it.
  - The launcher computes it with `Manifest.key_id()`.
- **`environment`** is `production` or `test`. Anything else is refused as an invalid manifest.

### 1.3 How the launcher decides

The decision is `check_signature()` in `launcher/scripts/launcher.gd`.

| Launcher build | Accepts | Refuses |
|---|---|---|
| **Release** export (what players get) | `environment: production` **and** a `key_id` matching a public key built into the launcher, **and** the signature verifies with that key | test-signed manifests (`test_signed`); unknown keys; manifests without a `signing` block; tampered bytes; missing `.sig`. `--dev` is **ignored** in release builds. |
| **Debug** export with `--dev` (testing only) | the above, plus `environment: test` (or an older manifest without a `signing` block) verified with the test key from `--public-key=<file>` | a test manifest naming a production `key_id`; the wrong test key |

**Installing always needs a verified signature** (unchanged since step 2). An unsigned manifest may at most be *shown*, and only when `require_signature` is off.

**Embedded keys** (both optional; packed into the launcher by the export filter `keys/*.pem`):
- `launcher/keys/manifest_public.pem`: the current production key.
- `launcher/keys/manifest_public_next.pem`: the next key, during a rotation (section 7).

A release launcher with no key embedded refuses every update.

A debug launcher in `--dev` shows **"TEST MODE (test keys, local servers)"** under its title, so a test build can't pass for a real one.

---

## 2. Making the production key (manual, on your Windows PC)

**Nothing here was done for you.**
- The private key is made only on your own PC, by you.
- It must never be in the repository, CI, GitHub, chat or a log.
- **Nobody, including Claude, needs your passphrase.** Never type it anywhere except the hidden prompt of `release.mjs` on your own PC.

**Before you start, you need:**
- **Node.js 18 or newer** (nodejs.org).
- **A clone of the repository**, up to date with `main`.
- **A password manager** (Bitwarden, 1Password, KeePassXC, ...).
- **Two USB drives** for the backups.

Use **PowerShell** (Windows Terminal or the PowerShell window), not PowerShell ISE: ISE can't show the hidden prompt.

### 2.1 Check the tools

In a PowerShell window, go to the repository's `last-light` folder (adjust the path to your clone):

```powershell
cd C:\src\Army-Medieval-\last-light
```

Make sure the clone is up to date:

```powershell
git pull
```

Check the Node.js version:

```powershell
node --version
```

It must print `v18` or higher. Then run the tool once:

```powershell
node tools\release\release.mjs
```

It should print a usage line listing `genkey`, `check-key` and the other commands, then stop.

### 2.2 Make the passphrase

- In the password manager, generate a passphrase: **at least 5 random words**, or **20+ random characters**.
- Save it as **"Last Light release key passphrase"**.
- Don't write it in a file, a note on the PC, an email or chat.

### 2.3 Make a protected folder outside the repository

Make the folder:

```powershell
New-Item -ItemType Directory "$env:USERPROFILE\LastLightSigning"
```

Limit it to your own account:

```powershell
icacls "$env:USERPROFILE\LastLightSigning" /inheritance:r /grant:r "${env:USERNAME}:(OI)(CI)F"
```

- `icacls` removes the inherited permissions, so only your account can open the folder. It should print `Successfully processed 1 files`.
- `%USERPROFILE%` itself is not synced by OneDrive; only its `Documents`, `Desktop` and `Pictures` folders may be.

Check the folder isn't inside OneDrive:

```powershell
"$env:USERPROFILE\LastLightSigning" -like "$env:OneDrive*"
```

It must print `False`. If it prints `True`, pick another folder outside OneDrive.

If your PC has BitLocker / Device encryption (Settings → Privacy & security → Device encryption), make sure it's **on**.

### 2.4 Generate the key pair

```powershell
node tools\release\release.mjs genkey --out-dir "$env:USERPROFILE\LastLightSigning"
```

**What happens:**
- It asks **"Passphrase (not shown):"**. Paste or type the passphrase from the password manager; nothing appears as you type. Press Enter.
- It asks **"Same passphrase again:"**. Enter it again.
- It refuses a passphrase under 12 characters, two passphrases that differ, a folder inside the repository, and overwriting an existing key.
- It writes two files and prints their names, the `key_id` and `bits: 3072`:
  - `last-light-release-private.pem`: RSA-3072, PKCS#8, **encrypted with AES-256 under your passphrase**;
  - `last-light-release-public.pem`.
- It never prints the key or the passphrase.

**Copy the printed `key_id`** (64 characters) into the password manager entry, next to the passphrase.

**If the hidden prompt doesn't work** in your terminal (this prompt hasn't been tested on Windows), use this instead. It also never shows the passphrase or stores it in your history.

Ask for the passphrase without echoing it:

```powershell
$s = Read-Host -AsSecureString "Passphrase"
```

Put it in a temporary environment variable:

```powershell
$env:LL_SIGN_PASS = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
```

Generate the key, reading the passphrase from that variable:

```powershell
node tools\release\release.mjs genkey --out-dir "$env:USERPROFILE\LastLightSigning" --passphrase-env LL_SIGN_PASS
```

Then remove the variable and the secure string:

```powershell
Remove-Item Env:LL_SIGN_PASS; Remove-Variable s
```

`--passphrase-env` only names the variable; the tool never prints its value. Type the passphrase carefully: this route asks only once.

### 2.5 Check the key

Confirm the private key file is encrypted:

```powershell
Select-String -Path "$env:USERPROFILE\LastLightSigning\last-light-release-private.pem" -Pattern "BEGIN ENCRYPTED PRIVATE KEY" -Quiet
```

It must print `True`. It reads only the header and prints nothing from the file.

Confirm the passphrase opens it:

```powershell
node tools\release\release.mjs check-key --key "$env:USERPROFILE\LastLightSigning\last-light-release-private.pem"
```

It asks for the passphrase (hidden), then prints `"ok": true`, the same `key_id`, `"bits": 3072`, `"encrypted": true` and `"embedded_in_launcher": null` (not installed yet).

Show the public key's details:

```powershell
node tools\release\release.mjs keyinfo --public "$env:USERPROFILE\LastLightSigning\last-light-release-public.pem"
```

It prints the same `key_id`.

### 2.6 Two offline backups

The backups are **copies of the encrypted private key file**. They are useless without the passphrase, which stays only in the password manager.

**1.** Plug in **both** USB drives and note their letters in File Explorer, e.g. `E:` and `F:`.

**2.** *(Optional, recommended, Windows Pro/Enterprise)* Encrypt each drive: right-click it in File Explorer → **Turn on BitLocker** → *Use a password to unlock the drive*. Use a different password from the key's passphrase, also stored in the password manager.

**3.** Copy the key files to both drives (change `E:` and `F:` to your letters):

```powershell
$src = "$env:USERPROFILE\LastLightSigning"
```

```powershell
foreach ($d in "E:\LastLightKeyBackup", "F:\LastLightKeyBackup") { New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item "$src\last-light-release-private.pem", "$src\last-light-release-public.pem" $d }
```

**4.** Check that the copies are identical:

```powershell
Get-FileHash "$src\last-light-release-private.pem", "E:\LastLightKeyBackup\last-light-release-private.pem", "F:\LastLightKeyBackup\last-light-release-private.pem" | Format-Table Hash, Path
```

All three hashes must be the same. (A hash of the encrypted file reveals nothing about the key.)

**5.** Check that each backup opens with your passphrase. Run this once for `E:`:

```powershell
node tools\release\release.mjs check-key --key "E:\LastLightKeyBackup\last-light-release-private.pem"
```

Then once for `F:`:

```powershell
node tools\release\release.mjs check-key --key "F:\LastLightKeyBackup\last-light-release-private.pem"
```

Each must print `"ok": true` and the same `key_id`.

**6.** Eject both drives (right-click → Eject).

**7.** Store them in **two different physical places**, e.g. one at home and one at a trusted relative's or in a safe. Not in the same bag as the PC.

**Rules for the backups:**
- **Never on the same drive as the passphrase.** The passphrase lives only in the password manager, and the password manager has its own backup or emergency kit.
- **Never in the repository, GitHub, OneDrive, Google Drive, email or chat.**
- **Check them about once a year**, with `check-key` on each drive.

### 2.7 (Recommended) A second, backup signing key

A second key built into the launcher means a **lost** primary key doesn't strand players (section 8).

**1.** Generate it into its own folder, with a **different passphrase**, also in the password manager as "Last Light release key passphrase (backup key)":

```powershell
New-Item -ItemType Directory "$env:USERPROFILE\LastLightSigning\next"
```

```powershell
node tools\release\release.mjs genkey --out-dir "$env:USERPROFILE\LastLightSigning\next"
```

**2.** Copy `next\last-light-release-private.pem` and `next\last-light-release-public.pem` to `E:\LastLightKeyBackup\next\` and `F:\LastLightKeyBackup\next\`. Check them as in 2.6, steps 4 and 5.

**3.** Keep `next\last-light-release-public.pem` on the PC: it gets installed in section 3. Then remove the backup **private** key from the PC; it lives only on the USB drives:

```powershell
Remove-Item "$env:USERPROFILE\LastLightSigning\next\last-light-release-private.pem"
```

### 2.8 Final check: nothing private in the repository

```powershell
node tools\release\release.mjs scan --tracked
```

It must report `"found": []`. Then:

```powershell
git status
```

It must show **no** `.pem` files.

**When this is done, tell Claude** that the key is made and backed up. Don't send the passphrase or the private key; the public key and `key_id` are fine to share. The next step is section 3.

---

## 3. Putting the public key into the launcher

Run from the repository:

```powershell
node tools\release\release.mjs install-public-key --public "$env:USERPROFILE\LastLightSigning\last-light-release-public.pem"
```

Then, if you made the backup key in section 2.7:

```powershell
node tools\release\release.mjs install-public-key --public "$env:USERPROFILE\LastLightSigning\next\last-light-release-public.pem" --next
```

- **Checks:** it accepts only public keys of 3072 bits or more, and refuses a file containing a private key.
- **Files written:** `launcher/keys/manifest_public.pem` (and `_next.pem`), plus `.key_id.txt` files for reviewers.
- **Commit** these public files.
- **Build:** `tools/build_launcher_windows.sh release` prints the embedded `key_id`. It warns if no key is present, and stops if a private key is anywhere in `launcher/`.

The public key is not secret. Anyone may see it; it can only *check* signatures.

**After installing, check:**

1. `node tools\release\release.mjs keyinfo --public launcher\keys\manifest_public.pem` prints your `key_id`, with `"committed"` set to the file.
2. `node tools\release\release.mjs check-key --key "$env:USERPROFILE\LastLightSigning\last-light-release-private.pem"` now reports `"embedded_in_launcher": "manifest_public.pem"`.
3. `git status` shows only `launcher/keys/manifest_public.pem` and `manifest_public.key_id.txt` (plus the `_next` pair if installed). **No private key.**
4. `node tools\release\release.mjs scan --tracked` reports `"found": []`.

---

## 4. Test releases vs production releases

| | Test | Production |
|---|---|---|
| Key | any throwaway key, unencrypted allowed, kept anywhere but the repository | the passphrase-protected production key, 3072+ bits |
| Command | `sign --test --key <test key>` | `sign --production --key <production key>` |
| `signing.environment` | `test` | `production` |
| Tool refuses | signing with a key that is one of the launcher's production keys | a key not embedded in the launcher; an unencrypted key; a placeholder or non-https package URL |
| Accepted by | **debug** launcher builds started with `--dev --public-key=<test public key>` only | every launcher with that key embedded |
| Hosting | local mock server (`launcher/tools/mock_update_server.py`) | the R2 bucket (section 5) |
| Shows | "TEST MODE" under the launcher title | nothing special |

**A test manifest can never install through a release launcher:**
- A release build ignores `--dev`.
- It refuses `environment: test`.
- Relabelling a test manifest as `production` breaks either the `key_id` match or the signature.

All of these were tested (section 10).

---

## 5. Cloudflare R2: setup (manual; not done)

**1. Create the bucket:**
- Cloudflare dashboard → **R2 Object Storage** → **Create bucket**.
- Name: **`last-light-releases`**. Location: Automatic. Default storage class: Standard.

**2. Public download address (HTTPS):**
- Bucket → **Settings** → **Custom Domains** → **Connect domain**.
- Use a subdomain of a domain on your Cloudflare account, e.g. **`downloads.<your domain>`**.
- Cloudflare creates the DNS record and the HTTPS certificate itself; HTTPS is automatic.
- Leave the **r2.dev** public URL **disabled**: it is rate-limited and meant for development only.
- Optional, under that domain's settings:
  - **SSL/TLS → Edge Certificates → Always Use HTTPS** on;
  - **Minimum TLS Version 1.2**.

**3. Layout in the bucket:**

```
last-light/windows/stable/manifest.json
last-light/windows/stable/manifest.json.sig
last-light/windows/stable/0.2.0/LastLight-0.2.0-windows-x86_64.zip
last-light/windows/stable/0.3.0/LastLight-0.3.0-windows-x86_64.zip
```

- Versioned ZIPs are never changed after upload. A fix gets a new version.
- The manifest and signature are replaced on each release.

**4. Point the launcher at it** when building a release launcher:

```bash
LAST_LIGHT_MANIFEST_URL=https://downloads.<your domain>/last-light/windows/stable/manifest.json \
LAST_LIGHT_DOWNLOAD_HOSTS=downloads.<your domain> \
GODOT=/path/to/godot tools/build_launcher_windows.sh release
```

Only those values are written into the build. Neither is a secret.

**5. An upload token scoped to this bucket only:**
- R2 → **Manage R2 API Tokens** (or **API** → *Manage API tokens* on the R2 page) → **Create API token**.
- Settings:
  - **Permissions:** **Object Read & Write** (not Admin Read & Write: it can't create or delete buckets);
  - **Specify bucket(s):** *Apply to specific buckets only* → `last-light-releases`;
  - **TTL:** your choice (shorter is safer);
  - **Client IP filtering:** optional, your own IP.
- Cloudflare shows an **Access Key ID** and **Secret Access Key** once. Put them straight into the AWS CLI's credential store (`%USERPROFILE%\.aws\credentials`), not in any project file:

```powershell
aws configure --profile lastlight-r2
```

Answer: the access key, the secret, region `auto`, output `json`.

- **Never** put these in the launcher, the repository, a manifest, CI logs or chat.
- The launcher needs no credentials at all: it only downloads public files.

---

## 6. Publishing a new version

These steps are run by you on your PC; nothing is automated. `<v>` is the new version, e.g. `0.2.0`; `<domain>` is your download domain. The `release.mjs` commands are written for PowerShell (on bash, use forward slashes).

**1. Build the game at that version.** Set `config/version="<v>"` in `game/project.godot`, then:

```bash
LAST_LIGHT_API_URL=https://<worker host> GODOT=/path/to/godot tools/build_windows.sh release
```

The package step refuses an exe whose version resource isn't `<v>`.

**2. Write the release notes** (plain text, at most 4000 characters), e.g. `notes-<v>.txt`.

**3. Package:**

```powershell
node tools\release\release.mjs package --version <v> --game-dir build\windows --notes notes-<v>.txt --out "$env:USERPROFILE\LastLightReleases\<v>" --base-url https://downloads.<domain>/last-light/windows/stable
```

- It writes `LastLight-<v>-windows-x86_64.zip`, `manifest.json` and `SHA256SUMS`.
- The ZIP is deterministic (same files, same ZIP), uses forward slashes, has one top folder, and holds only `LastLight.exe`, `LastLight.pck` and a `README.txt`, as the launcher's strict ZIP check expects.
- Without `--base-url`, the package address is a placeholder on `downloads.example.invalid`, which the production signer refuses. No real address is invented.

**4. Sign:**

```powershell
node tools\release\release.mjs sign --manifest "$env:USERPROFILE\LastLightReleases\<v>\manifest.json" --key "$env:USERPROFILE\LastLightSigning\last-light-release-private.pem" --production
```

- It asks for the passphrase and adds the `signing` block.
- It signs the final bytes, then **verifies the signature immediately**, with the key derived from the private key and with the committed `launcher/keys/manifest_public.pem`.
- If anything fails, nothing is written.

**5. Check:**

```powershell
node tools\release\release.mjs verify --manifest "$env:USERPROFILE\LastLightReleases\<v>\manifest.json"
```

It must print `"ok": true` and `"environment": "production"`. Then:

```powershell
node tools\release\release.mjs scan "$env:USERPROFILE\LastLightReleases\<v>"
```

It must print `"found": []`.

**6. Upload the ZIP first, and check it came through intact.** Set the endpoint once:

```powershell
$ep = "https://<ACCOUNT_ID>.r2.cloudflarestorage.com"
```

Upload the ZIP:

```powershell
aws s3 cp "$env:USERPROFILE\LastLightReleases\<v>\LastLight-<v>-windows-x86_64.zip" "s3://last-light-releases/last-light/windows/stable/<v>/" --endpoint-url $ep --profile lastlight-r2 --content-type application/zip --cache-control "public, max-age=31536000, immutable"
```

Download it back through the public address:

```powershell
curl.exe -fLo check.zip https://downloads.<domain>/last-light/windows/stable/<v>/LastLight-<v>-windows-x86_64.zip
```

Compare its hash with the `package.sha256` in the manifest (and in `SHA256SUMS`):

```powershell
Get-FileHash check.zip -Algorithm SHA256
```

**7. Then the signature and the manifest, back to back.** The signature first:

```powershell
aws s3 cp "$env:USERPROFILE\LastLightReleases\<v>\manifest.json.sig" "s3://last-light-releases/last-light/windows/stable/manifest.json.sig" --endpoint-url $ep --profile lastlight-r2 --content-type text/plain --cache-control "public, max-age=60"
```

Then the manifest:

```powershell
aws s3 cp "$env:USERPROFILE\LastLightReleases\<v>\manifest.json" "s3://last-light-releases/last-light/windows/stable/manifest.json" --endpoint-url $ep --profile lastlight-r2 --content-type application/json --cache-control "public, max-age=60"
```

- Between these two uploads, a launcher may see the new signature with the old manifest. It then says the update information isn't signed and ignores it until the next check.
- That is safe, but upload the two together.

**8. Check from a launcher.**
- Open a release launcher pointed at that address.
- It should show `<v>` as available and install it (on a test PC first).

**Rolling back** means publishing an older or fixed version's manifest, freshly signed with a **higher** version number. The launcher only offers versions newer than the installed one.

---

## 7. Rotating the signing key (planned)

**The launcher can't update itself.** A new trusted key only reaches players through a new launcher build that they download again.

1. Make the next key (section 2, step 5) if you haven't already.
2. Install it with `--next`, then build, test and distribute a launcher that trusts **both** keys.
3. Once most players have that launcher, sign releases with the next key.
4. Make the next key the current one:
   - `install-public-key --public <next>` (without `--next`);
   - remove `manifest_public_next.pem` and its `.key_id.txt`;
   - make a new next key and install it with `--next`;
   - ship that launcher.
5. Keep the retired private key offline until no supported launcher trusts it, then destroy it.

---

## 8. If the private key is lost or stolen

### Lost (file or passphrase gone, not stolen)

- **With a backup "next" key embedded:**
  - sign with the backup key from now on (`sign --production --key <next private>`); every launcher that has it accepts the result;
  - then rotate as in section 7, so a new backup key is embedded.
- **Without a backup key:**
  - no existing launcher can be given a release it will accept;
  - make a new key, build a launcher with it, and tell players to download the new launcher;
  - their game and saves are unaffected.

### Stolen or suspected stolen

Whoever has the key and its passphrase could sign a malicious update that **every launcher trusting that key would install**. There is **no remote revocation**: no revocation list exists yet, and the launcher can't update itself.

1. **Stop serving updates:**
   - replace the bucket's `manifest.json` with one signed by a trusted key at the current version (no update offered), or delete it (launchers then say "couldn't reach");
   - check the bucket for files you didn't upload.
2. **Revoke the R2 token** (R2 → Manage R2 API Tokens), and make a new one.
3. **Make new keys** (section 2) and build a launcher that embeds **only** the new key(s).
4. **Distribute the new launcher** through a channel players trust, and tell them to replace the old one.
5. **Look at what was published:**
   - compare R2 contents with your local release folders and `SHA256SUMS`;
   - if a malicious release was published, tell players what to remove.
6. **Afterwards**, consider launcher self-update and a signed revocation list, so a future compromise can be handled without new downloads.

Passphrase-only compromise (the encrypted file stayed safe) is less urgent; still, rotate as in section 7.

---

## 9. What this stage changed

| File | Change |
|---|---|
| `launcher/scripts/manifest.gd` | Documents the exact signing format. Parses and checks the optional `signing` block (bad environment or `key_id` → invalid manifest). Adds `key_id(pem)`. |
| `launcher/scripts/launcher.gd` | `--dev` works only in debug builds. Loads the embedded production key(s) (current + next) by `key_id`. Adds `check_signature()` (section 1.3), a clearer message for test-signed manifests, and a "TEST MODE" marker. |
| `launcher/export_presets.cfg` | `include_filter="keys/*.pem"`, so the public key file is packed into the export. Tested: an exported pack loads the key. |
| `tools/build_launcher_windows.sh` | Release builds print the embedded `key_id`, warn when no key is present, and stop if a private key is in `launcher/`. |
| `tools/release/release.mjs` (new) | `genkey`, `keyinfo`, `install-public-key`, `package`, `sign`, `verify`, `scan`. Stage 4 added `check-key`: opens a private key (e.g. a backup copy) with its passphrase and prints only its `key_id`. |
| `tools/release/release.test.mjs` (new) | Node tests of the tool, with disposable keys. Stage 4: a `check-key` test, and the fake R2 credential in the scanner test is now built at run time (the file used to trip its own repository scan once it was tracked). |
| `launcher/tools/signing_test.gd`, `run_signing_test.sh`, `make_signing_fixtures.mjs` (new) | Launcher tests on manifests signed by the real tool. |
| `launcher/keys/README.txt` | Points here. |
| `LAST_LIGHT_LAUNCHER_WINDOWS_TEST_PLAN.md` | `--dev` tests need a **debug** launcher build; adds W11 (a release build ignores `--dev`). |

**Unchanged:** the game, multiplayer, backend, save format, browser build, the update/install code (`updater.gd`), and the rule that installing needs a verified signature.

`tools/make_update_manifest.mjs` (step 1) still exists, but its output has no `signing` block, so release launchers refuse it. Use `tools/release/release.mjs` for real releases.

---

## 10. Tests (all on Linux; none on Windows)

### Stage 4 run (branch `claude/launcher-production-key`, from `main` at the merged stage 3)

| Suite | Result |
|---|---|
| `node --test tools/release/release.test.mjs` | **12/12**. On the first run, 10/11: the repository scan flagged the test file's own fake R2 access key, a test flaw, now fixed; plus the new `check-key` test. |
| `launcher/tools/run_signing_test.sh` | **20/20** |
| Launcher step 1 / update / reliability | **17/17, 35/35, 21/21** |

**Exported builds.** The launcher was exported with a throwaway stand-in production public key in `launcher/keys/` (removed afterwards; never committed). It was run on the Godot **linux_release** and **linux_debug** templates, each with and without `--dev --public-key=<test key>`, on manifests made by the real tool:

| Build | `--dev` | TEST MODE | production release | test-signed | tampered | unsigned | no `signing` block | test key relabelled | other key claiming the prod id | next key (not embedded) |
|---|---|---|---|---|---|---|---|---|---|---|
| release | no | no | **accepted** | refused | refused | refused | refused | refused | refused | refused |
| release | yes (ignored) | no | **accepted** | refused | refused | refused | refused | refused | refused | refused |
| debug | no | no | **accepted** | refused | refused | refused | refused | refused | refused | refused |
| debug | yes | **yes** | **accepted** | **accepted** | refused | refused | refused | refused | refused | refused |

**Secret scans:**

| Scanned | Files | Found |
|---|---|---|
| Tracked repository files | 3,388 | none |
| Test logs, exported launcher pack, `build/windows`, `build/launcher` | 4 | none |
| The temporary test fixtures (control) | | all 4 disposable test private keys found, as expected; then deleted |

`git status --ignored` showed no key files.

### Stage 3 run

| Suite | Result | What it covers |
|---|---|---|
| `node --test tools/release/release.test.mjs` | **11/11** | The `key_id` definition. Public-key install checks (no private keys, 3072+ bits). Deterministic packaging, sizes and hashes, placeholder URL, exe version check, standard unzip of the result. Production sign then verify, and re-signing. Sign refusals: no key, missing key, key inside the repo, unencrypted key, wrong or unset passphrase, unknown key, placeholder URL, nothing written on failure. Test signing: a production key refused for tests; test-signed refused by release verification; relabelled test manifest refused. Tampered (one character, a hash, one extra byte), unsigned and block-less manifests refused. `genkey` refuses repo folders and overwriting, and writes encrypted keys. CLI output never contains key material or the passphrase. Secret scan finds planted keys and R2 credentials, and nothing in generated public files or tracked files. |
| `launcher/tools/run_signing_test.sh` | **20/20** | `key_id` agrees between GDScript and Node. **Release mode**: the tool's production and next-key releases accepted; test-signed, unsigned, tampered, block-less, other key claiming the production `key_id`, other key's own id, test key relabelled as production, test block naming a production `key_id`, bad environment, bad `key_id` all refused. A release with the next key is refused until that key is embedded. With no key embedded, nothing is accepted. **Debug `--dev`**: test key accepted only for test manifests; wrong or missing test key refused. **Network flow**: an untrusted manifest ends in `signature_failed`; a production one is verified. |
| Release export vs `--dev` | **pass** | The launcher pack, exported and run with Godot's **linux_release** template plus `--dev`: `dev=false`, no TEST MODE. The **linux_debug** template: `dev=true`, TEST MODE shown. With a throwaway public key in `launcher/keys/` (removed afterwards), the release-exported pack loaded 1 production key. |
| Step 1 launcher tests | **17/17** | unchanged |
| Step 2 update tests | **35/35** | unchanged (they use a debug engine with a test key and legacy manifests) |
| Step 2 reliability tests | **21/21** | unchanged |

**Security checks run:**
- `release.mjs scan --tracked` over every tracked file: none found.
- A scan over the test logs: none found.
- The fixtures' disposable keys lived in a temporary folder outside the repository, deleted by the runners.
- `git status` showed no key files.

**Not tested:**
- **any Windows run** (the passphrase prompt in Windows terminals, `icacls`, the AWS CLI on Windows, the launcher itself);
- **real R2** (no bucket, no token, no upload);
- **the real production key** (not made).

---

## 11. Still to do by hand

1. **Now:**
   - make the production key and its two offline backups (sections 2.1–2.6), plus ideally a backup key (2.7), on your PC;
   - run the final check (2.8);
   - then tell Claude it's done. Never send the passphrase or private key.
2. Install the public key(s) (section 3) and commit them. This happens after step 1 is confirmed.
3. Create the R2 bucket, custom domain and scoped token (section 5).
4. Build a release launcher with the manifest address and download host, and run the Windows test plan, including the new W11.
5. Publish the first real release (section 6) to a test PC before telling players.
6. **Full Windows updater testing was skipped** in stages 1–4. Until the Windows test plan is run, the updater's behaviour on Windows is unverified, including:
   - file locks, antivirus and SmartScreen;
   - the hidden passphrase prompt;
   - `icacls`;
   - the AWS CLI.
