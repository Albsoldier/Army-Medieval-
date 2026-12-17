# Last Light: rules for Claude Code

This repository holds **Last Light**, a Godot 4.4.1 game. It ships as:
- a browser game on Cloudflare Pages;
- a Windows desktop game, kept up to date by a launcher with a signed automatic update system.

The root `index.html`, `game.js` and `style.css` are a separate, older website. Leave them alone unless asked.

| Path | What it is |
|---|---|
| `last-light/game/` | the game (Godot project). Its version is `config/version` in `game/project.godot`. |
| `last-light/launcher/` | the Windows launcher and updater (separate Godot project, with its own version) |
| `last-light/launcher/keys/` | the **public** production signing key (`manifest_public.pem`) and its `key_id` |
| `last-light/server/` | the API Worker `last-light-api` (accounts, cloud saves, multiplayer); deployed by CI |
| `last-light/downloads/` | the read-only download Worker `last-light-downloads`, which serves releases from the private R2 bucket `last-light-releases`; deployed by hand |
| `last-light/tools/build_windows.sh` | builds `build/windows/LastLight.exe` + `LastLight.pck` |
| `last-light/tools/build_launcher_windows.sh` | builds the launcher |
| `last-light/tools/release/release.mjs` | `package`, `sign`, `verify`, `scan`, `check-key`, key tools |
| `last-light/LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md` | the full release guide (signing, R2, publishing, key rotation) |
| `.github/workflows/last-light.yml` | CI: server tests, game smoke test, web export, deploys to Cloudflare |

---

## 1. Development

- **What to build:** implement the requested gameplay features, graphics improvements, bug fixes and content.
- **Launcher compatibility:** keep the game compatible with the existing Windows launcher and updater. The launcher reads the game's version from `LastLight.exe`'s version stamp, so the Windows build must still set it.
- **Browser version:** keep it working; CI exports and deploys it.
- **Save data:** do **not** change save-data formats or locations without first discussing migration and backward compatibility. Player data must always stay intact:
  - Windows: `%APPDATA%\LastLight` for game saves and settings, `%APPDATA%\LastLightLauncher` for launcher data;
  - browser: local storage;
  - cloud saves.
- **Testing:** test changes before calling them complete. At least the checks CI runs:
  - the game smoke test: `godot --headless --path last-light/game --script res://tools/smoke_test.gd`, with no `SCRIPT ERROR`, `Parse Error` or `FAIL` lines;
  - `npm test` in `last-light/server`;
  - a successful web export.

  For release tooling, also run `node --test last-light/tools/release/release.test.mjs`. For the download Worker, run `npm test` in `last-light/downloads`.

### Do not change without an explicit request

- The launcher and updater (`last-light/launcher/`).
- The installer (`last-light/installer/`, `tools/build_installer.ps1`).
- The release scripts (`tools/release/`, `tools/build_windows.sh`, `tools/build_launcher_windows.sh`, `tools/package_windows.sh`).
- Signing keys and signing configuration (`launcher/keys/`; the signing code in the launcher and `release.mjs`).
- The Cloudflare Workers (`last-light/server/`, `last-light/downloads/`) and any R2 or Cloudflare settings.
- Save-data formats and locations (see above).

## 2. GitHub workflow

- **Branches:** work on a `claude/<topic>` branch made from the current `origin/main`. Never commit to `main` directly.
- **Commit, push and pull requests:**
  - commit and push only when asked;
  - pushing a new branch needs approval;
  - open a pull request only when asked;
  - never merge; the owner merges.
- **Show first:** show what will be committed, the branch and `git status`. Commit only the files that belong to the change.
- **Never commit:**
  - build output (`last-light/build/` is ignored);
  - `node_modules/`;
  - private keys, passphrases or credentials;
  - the Worker addresses that contain the Cloudflare account name. Write `<api worker host>` / `<downloads host>` instead, and give real values only at build time.
- **Scan before committing release-related work:** `node last-light/tools/release/release.mjs scan --tracked` must report `"found": []`.

## 3. Versioning

- **Current published game version: 0.1.1** (as stated by the owner; see section 7). **Next release: 0.1.2.**
- **Where to set it:** for a new release, set `config/version` in `last-light/game/project.godot`, through a reviewed and merged change. The Windows build writes it into `LastLight.exe`. `release.mjs package` refuses an `.exe` whose version differs from `--version`.
- **Format:** `MAJOR.MINOR.PATCH`, no leading zeros.
- **Never publish two different builds under the same version number.** A fix gets a new version.
- **Versions only go up.** Each release must be higher than the published one. The launcher only offers versions newer than the installed one, so a lower or equal version never reaches players.
- **The launcher's version is separate:** `config/version` in `last-light/launcher/project.godot`. It changes only when the launcher itself changes.

## 4. Security

- **Never read, print, log, commit or ask for:**
  - private signing keys or their passphrases;
  - Cloudflare or R2 credentials or tokens;
  - the contents of `%USERPROFILE%\.aws\` or the signing-key folder.
- **Never change the production signing configuration:** keys, `key_id`, what the launcher trusts.
- **Never upload or publish a release without the owner's explicit approval, given for that specific upload.**
- **Never deploy a Worker** without explicit approval.
- **Keep all player save data intact.**

## 5. Where the work happens: this cloud session vs the owner's PC

| Cloud session (Claude Code in the cloud) | Owner's Windows PC |
|---|---|
| development, tests, browser build, CI | the encrypted production private key (outside the repository), and **signing**: the owner types the passphrase in their own terminal |
| version bumps, branches, commits and pushes when asked | the R2 upload credentials (AWS CLI profile `last-light-releases`), and **all uploads** to R2 |
| read-only release checks: packaging dry runs, `verify`, `scan`, hash comparisons on files it has | the official Windows release build (Godot, export templates, `resedit`) |
| preparing the exact release commands for the owner | **testing** the update through the installed launcher, and all Windows testing |
| | deploying the download Worker (`npx wrangler deploy`) |

The cloud session can't reach the owner's PC, key or credentials, and must not try to.

- **The download Worker host is blocked** by the cloud session's network unless the owner allows it.
- **Signing never runs in a shell Claude controls.** The hidden prompt needs a real terminal, and passing the passphrase through an environment variable would expose it to Claude's process.
- **If Claude Code runs locally on the owner's PC:** keep `aws` and `wrangler deploy` commands on "ask", and deny reading the key folder and `%USERPROFILE%\.aws\`.

## 6. Windows release workflow (after development and testing)

Variables used below:
- `<v>`: the new version;
- `<ch>`: the channel, `stable`;
- `<downloads host>`: the download Worker's host;
- `$ep`: the R2 endpoint `https://<ACCOUNT_ID>.r2.cloudflarestorage.com`;
- `$prof`: `last-light-releases`.

Paths are relative to `last-light/`. The full commands are in `LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md` section 6.

1. **Pre-flight.**
   - The checkout is on `main` at the same commit as `origin/main`, with a clean working tree.
   - The version bump to `<v>` is merged.
   - The tests above pass.
2. **Check that `<v>` isn't published, and is higher than what is** (safeguards A and B below).
3. **Build:** `LAST_LIGHT_API_URL=https://<api worker host> GODOT=<godot> tools/build_windows.sh release`.
4. **Package:** `node tools/release/release.mjs package --version <v> --game-dir build/windows --notes <notes file> --out <release folder> --base-url https://<downloads host>/last-light/windows/<ch>`.
5. **Sign** (the owner, in their own terminal): `node tools/release/release.mjs sign --manifest <release folder>/manifest.json --key <path to the private key outside the repo> --production`.
6. **Verify the production signature:** `node tools/release/release.mjs verify --manifest <release folder>/manifest.json` must print `"ok": true` and `"environment": "production"`.
7. **Verify the ZIP against the manifest** (safeguard C).
8. **Scan the release folder:** `node tools/release/release.mjs scan <release folder>` must print `"found": []`.
9. **Upload the ZIP**, with explicit approval (safeguard E), to `last-light/windows/<ch>/<v>/LastLight-<v>-windows-x86_64.zip`, re-checking safeguard A just before.
10. **Download the ZIP back** through `https://<downloads host>/…` and compare its SHA-256 and size with the manifest.
11. **Upload `manifest.json.sig`, then `manifest.json` last** (safeguard D), with explicit approval, re-checking safeguard B just before.
12. **Verify what's public:**
    - download `manifest.json` and `manifest.json.sig` from the Worker into a separate folder and run `verify` on them;
    - check the published package hash and size match.
13. **Test the update** through the installed launcher on a Windows PC.

### Release safeguards (required)

These are rules for every release. `release.mjs` doesn't yet enforce A–C itself, so they are checked by these commands until a release script does.

- **A. Never overwrite a published version.** Before uploading, the version's ZIP key must not exist in the bucket:

  ```powershell
  aws s3api head-object --bucket last-light-releases --key last-light/windows/<ch>/<v>/LastLight-<v>-windows-x86_64.zip --endpoint-url $ep --profile $prof
  ```

  It must fail with **404 / Not Found**. If it exists, stop: pick a new version. Upload with `aws s3api put-object` to that exact key, never with a command that syncs or overwrites folders.
- **B. Versions only increase.** Fetch the published manifest:

  ```powershell
  curl.exe -fsS https://<downloads host>/last-light/windows/<ch>/manifest.json
  ```

  Its `version` must be **lower** than `<v>`. It's a 404 only before the very first release. Re-check right before step 11.
- **C. The ZIP matches the manifest.**
  - The ZIP's SHA-256 and size equal `package.sha256` and `package.size` (and `SHA256SUMS`).
  - After extracting it to a temporary folder, `LastLight.exe` and `LastLight.pck` match the `files[]` sizes and SHA-256 in the manifest.
  - The ZIP holds only the expected files (`LastLight.exe`, `LastLight.pck`, `README.txt`, in one top folder).
  - Repeat the ZIP hash check on the copy downloaded back in step 10.
- **D. The stable manifest is uploaded last.** Order: ZIP → verify the downloaded ZIP → `manifest.json.sig` → `manifest.json`. Players are only pointed at a release once its package is verified in place.
- **E. Explicit approval before every production upload.** Ask separately before uploading the ZIP and before publishing the signature and manifest. Show the exact command, key and file each time. Approval for one upload doesn't carry over to another.

## 7. Open finding: published 0.1.1 vs `main`

**Checked on 2026-12-17:**
- `main` at `54f4b6e` has `config/version="0.1.0"` in both `last-light/game/project.godot` and `last-light/launcher/project.godot`.
- The owner states that **0.1.1** is published.

**Evidence collected (read-only):**
- **No commit sets 0.1.1:** no commit in any branch or history sets `config/version="0.1.1"` (`git log --all -S`).
- **No remote branch has it:** no branch on GitHub has a game or launcher version other than 0.1.0.
- **No tags or releases:** the repository has no Git tags and no GitHub Releases.
- **No 0.1.1 anywhere in `main`:** no tracked file there mentions it.
- **Pull requests:** all recent ones are merged except `claude/windows-installer` (#110), which doesn't change any version.
- **Published release not inspected:** the cloud session's network blocks the download Worker's host, so the published `manifest.json` (its `version`, `released` date and package hashes) could not be read.

**Conclusion: unresolved.** The evidence rules out any commit or branch on GitHub as the source of 0.1.1. It doesn't show whether 0.1.1 was built from uncommitted local changes, a local-only branch or commit, or a version set some other way. Nothing here is a guess beyond that.

**To resolve before releasing 0.1.2:**
1. **Read the published `manifest.json`** (`version`, `released`, `package.sha256`, `files[]`) and keep a copy with the release records.
2. **Find what 0.1.1 was built from.** On the PC that built it, run `git status`, `git log -3` and `git stash list` in the repository, and look for uncommitted changes to `game/project.godot` or the game code.
3. **Get that source onto `main` through a reviewed PR,** so 0.1.2 is built from it plus the new work. This way no shipped change is lost and no version number is reused.
4. **Then set `config/version="0.1.2"`** for the next release.

Until this is resolved, don't build or publish 0.1.2.
