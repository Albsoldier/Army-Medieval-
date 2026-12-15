# MP8: Persistent multiplayer worlds and sessions

Branch `claude/multiplayer-mp8-persistent-worlds`, from `main` at `e061369` (MP7 and its save-reliability fix merged).
Not merged, not deployed, no pull request.

**What it does:** a party can now have a **world** that outlives its sessions. Its owner makes it once; whenever it's opened, the room loads it from Turso, keeps it while people play, and saves it back as it changes and when everyone has left. Felled trees, searched places, found places, the buildings (with levels, work and damage), what's in the chests and fields, and the world's day, season and clock all come back as they were.

All results below are **local** (wrangler dev / workerd, with a local stand-in for Turso); nothing here ran against the deployed Worker or production data. Browser numbers are from a **software renderer, not a GPU**.

Section numbers follow the brief's report list (1–11), plus section 12 on the MP7 save-reliability work it asked to fold in.

---

## 1. MP1–MP7 integration audit

All seven are merged on `main` and were read before building on them:

| Phase | What MP8 builds on | Verified by |
|---|---|---|
| MP1 | `GameRoom` Durable Object, `env.ROOMS`, signed tickets (`POST /api/mp/ticket`), heartbeats, reconnects | MP1 scenarios still pass (section 9) |
| MP2 | `wd` snapshots (here: chests and fields only), positions | sync test |
| MP3 | lobbies, invitations, host and host hand-over, `close`, the empty-room timer | lobby scenarios + `wlobby`, `whost`, `wclose` |
| MP4 | the room's changed cells (`p:<area>`), `wm` (day, season, clock, searched and found places), strikes decided by the room | gather scenarios + world scenarios |
| MP5 | enemies and soldiers (not persisted: see section 10) | combat scenarios |
| MP6 | the building registry (`b:<id>`, `blm`), ledgers, host verdicts | build scenarios + world scenarios |
| MP7 | trades and gifts; each player's pack in their own cloud save | trade scenarios, trade test |

**Before MP8, nothing about a shared world was durable on the server.** A room's world lived in the Durable Object's storage and was deleted with the room; its durable copy was the *host's own save*, so a session's world was really the host's world, and a guest's changes lived on only in the host's save.

## 2. Existing persistence architecture

| What | Where it lived | Changed by MP8? |
|---|---|---|
| A player's own game (pack, progress, own settlement, own felled trees) | the game's save (`user://save.json`, mirrored to localStorage on the web since MP7) and the cloud save (`saves` table, `PUT /api/save`) | **No**; a world never writes to it |
| Accounts | `players`, `sessions` | No |
| A session's shared world | the room's own Durable Object storage, deleted with the room | **Now loaded from and saved to Turso** for world rooms |
| Ordinary (non-world) rooms | as before | No |

## 3. World identity design

New table `worlds` (one row per world) and `world_members` (who may come in without an invitation, and whose list shows the world):

| Field | Meaning |
|---|---|
| `id` | `w_` + 16 random hex characters (server-made) |
| `owner_id` | the account that made it; only it can open the world |
| `name` | cleaned, at most 40 characters |
| `seed`, `island` | 20261119 and 1: the island every world is on (the game's `WORLD_SEED`, `ISLAND_ID`); the game checks it on joining |
| `format` | the state's format version (1); a later format would migrate on load |
| `created_at`, `saved_at` | ms timestamps |
| `version` | how many saves; each save must name the version it was made over |
| `state`, `state_hash`, `state_size` | the world as JSON, its SHA-256, its length |
| `room`, `lease_until` | which room holds the world, and until when (5 min, renewed while it runs) |

- **A world is not a lobby.** Each time a world is opened, it gets a **new** room code (a lobby, MP3) holding a lease on the world; `GET /api/mp/worlds` lists the live room, if any. Room codes never identify worlds.
- **The same state for everyone.** A world is only ever loaded by the room, from its row; every player in it, the host included, is sent the room's copy (MP4 `ps`, MP6 `bs`, MP2 `wd`, MP4 `tm`).

### Routes (Worker, `server/src/app.js`)

| Route | Who | Does |
|---|---|---|
| `POST /api/mp/worlds` `{name}` | signed in | makes a world (at most 10 per account) |
| `GET /api/mp/worlds` | signed in | your worlds and those you've played in (owner's name, last saved, version, live room) |
| `POST /api/mp/worlds/<id>/open` `{public, min, join_in_game, quick}` | the owner only | leases the world to a new room and makes it (the room loads the state); or, if a room holds it already, returns that room |

## 4. Saving and loading implementation

### Loading (opening a world)
1. The Worker checks the account token (`auth`), then that the caller owns the world (403 `not_owner`).
2. It takes the lease with one conditional `UPDATE ... WHERE room IS NULL OR lease_until <= now`. If a live room holds it, the caller is sent there instead.
3. It reads the row and makes the room (`/init` with the world). If the room can't take it (code taken, unreadable state), the lease is released and the error returned.
4. The room **checks** the stored state (`readState`): unknown building kinds, positions off the island, duplicate ids, levels and health out of range, bad cell changes are dropped. It then puts the state into its own storage as the shared world: changed cells, places, the day/season/clock (a new world starts on day 1 in spring, early morning), the buildings (work resumes from the load), and the chests' and fields' contents.
5. Each player who joins (or everyone, when a lobby starts) gets the world as any joiner does, plus `wi` (which world, its seed, its version, how many changed cells and buildings, whether contents follow).
6. **Confirmation:** each game answers `wk` with what it loaded. The room compares the counts with its own; on a mismatch it sends the world once more (a second mismatch is counted and reported: `wko bad`).

### Saving (the room only)
- **Never from a game.** In a world room, `pw` (a game's world) and `bw` (a game's settlement) are refused (`world_room`), and the room never asks for them (`wq`, `bwq`). The saved state is built by the room from its own storage (`buildState`).
- **When:** changes mark the world dirty (strikes, searches, finds, cleared ground, a new day or season, every building change, new chest contents). The room saves **at most every 20 s while dirty** (`SAVE_EVERY_MS`), checked after each 2.5 s sweep, and once more when everyone has left. Movement, enemies and anything cosmetic never mark it.
- **Outside the room's lock:** the snapshot is taken inside `blockConcurrencyWhile` (so no change lands half in it); the database write happens after, so a slow database never holds up play.
- **One statement:** `UPDATE worlds SET state, state_hash, state_size, version = version + 1, saved_at, lease_until WHERE id = ? AND version = ? AND room = ?`.
  - **Stale or second writer:** changes nothing; the room learns `conflict` (someone saved a newer version) or `lease_lost` (another room holds it now), stops saving, and tells the players (`wsv err`).
  - **Idempotent:** a save whose answer was lost but which went through is recognised by its hash: the next try finds the stored version is one past the one it saved over, with its hash, and carries on from it (`p.try`, kept in storage so a restart knows it too).
  - **Failures:** retried with growing gaps (5, 10, 20, 40, 60 s); the state stays in the room's storage meanwhile. Players are told once that saving is retrying.
- **Lease:** renewed by every save, and every 2 min when nothing changed.
- **Everyone gone:** after the room's empty wait (MP3, 2 min), the room shuts to newcomers (`closed`), saves, releases the lease, and only then deletes itself. If the save fails, it stays and tries again. The host's **Close lobby** does the same.

### What is saved (format 1)
`{f, day, se, clock, props: [[cell, type, hp, regrow_day]], lo: {place: who}, dc: {place: {n, name}}, next, b: [[id, kind, x, z, facing, level, hp, to, seconds_left, owner, built]], items}`.
`items` is the text of the host's game's last `wd` snapshot (what's in the world's chests and fields).

### What isn't (by design)
- **Players' packs, progress and own settlements:** they stay in each player's own save and cloud save, exactly as before. A world is a place you visit; your pack goes with you. This keeps one owner per piece of data and needs no change to the save format.
- **Enemies, soldiers in the field, positions:** transient; the host's game runs them (MP5) and they start fresh.

### The game (`game/scripts/`)
- **Everyone visits a world, the host too** (`main.mp_world_bound()`): your own buildings, felled trees, searched places and day are set aside and are what your own save keeps; they come back when you leave. The host follows the world's time and contents, and only shares its view of the chests once it shows the world's buildings and has the room's copy of their contents (`shared_world.items_ready`), so a host's own chests can never be saved into a world.
- **`world_session.gd`:** reads `wi`, checks the seed, sends `wk`, and turns `wsv` into notices (a world can't be saved right now; or someone else's newer save means changes here won't be kept).
- **Menus:** Multiplayer → **Your worlds** (yours to open; others' to join while live) → **New world**. A world opens as your private lobby, with its invitation to share; the lobby shows the world's name.
- **Links and tests:** `?mp=1&world=new` (`&worldname=`) or `?world=<id>`.
- **Sign-up race fixed:** two sign-ups at once (the game's own at start and a world call) used to make two accounts; now later callers wait for the one under way.

## 5. Recovery and reconnection behaviour

| Situation | What happens | Tested by |
|---|---|---|
| Player disconnects and comes back (refresh, network) | MP1/MP3 seat and grace as before; the world is in the room; they get it again and confirm it | `world_players_*`, browser test |
| Host disconnects or leaves | MP3 hands the host on; the world is the room's, not the host's: nothing is asked of the new host's game, saving carries on | `host_leaves_world_carries_on` |
| All players leave | saved, lease released, room removed; reopened later: a new room with the saved state | `all_leave_world_saved_then_freed`, `world_restored_on_reopen`, browser |
| Room inactive | as all players leaving | same |
| Durable Object / workerd restart | the room's storage (with the unsaved change) survives; its alarm wakes it; it saves what wasn't saved (`worldUnsavedAtStart`), then carries on or lets go | `restart_change_kept_and_saved` |
| Database down during play | saves retried with backoff; play goes on | `db_errors_retried_then_saved` |
| Database down when everyone leaves | the room stays (still holding the world) until it can save | `room_waits_for_db_before_going` |
| Database down when opening | a clean 5xx; no room made, no lease left | `open_with_db_down_fails_cleanly` |
| Save's answer lost | recognised as done; not applied twice | `interrupted_save_applied_once` |
| Another writer's newer save | this room's save is refused; the newer state kept | `stale_save_rejected` |
| A world never regenerated | a world with a saved state always loads it; only a world with no state yet starts pristine | `world_restored_on_reopen`, Godot test |

**Host migration:** reused from MP3; safe here because the world no longer depends on any one game.

## 6. Database changes and migrations

`server/schema.sql` and `worlds.js` `WORLD_TABLES` (created on demand by the Worker's `ensureSchema`, as earlier tables are):
```sql
CREATE TABLE IF NOT EXISTS worlds (id TEXT PRIMARY KEY, owner_id TEXT NOT NULL REFERENCES players(id), name TEXT NOT NULL,
  seed INTEGER NOT NULL, island INTEGER NOT NULL, format INTEGER NOT NULL, created_at INTEGER NOT NULL,
  version INTEGER NOT NULL DEFAULT 0, saved_at INTEGER NOT NULL DEFAULT 0, state TEXT, state_hash TEXT,
  state_size INTEGER NOT NULL DEFAULT 0, room TEXT, lease_until INTEGER NOT NULL DEFAULT 0);
CREATE INDEX IF NOT EXISTS worlds_owner ON worlds(owner_id);
CREATE TABLE IF NOT EXISTS world_members (world_id TEXT NOT NULL REFERENCES worlds(id), player_id TEXT NOT NULL REFERENCES players(id),
  role TEXT NOT NULL CHECK (role IN ('owner','player')), added_at INTEGER NOT NULL, PRIMARY KEY (world_id, player_id));
CREATE INDEX IF NOT EXISTS world_members_player ON world_members(player_id);
```
- **Additive only:** no existing table or row changes. A unit test runs the schema twice over an existing database and checks rows survive.
- **Rollback:** the new code can be reverted without touching the tables (nothing else reads them). To remove them entirely: `DROP TABLE world_members; DROP TABLE worlds;`; this deletes the worlds and nothing else.
- **No new database, Worker or Durable Object class.** The room (`GameRoom`) now opens a Turso client with the Worker's existing `TURSO_DATABASE_URL` / `TURSO_AUTH_TOKEN` (the same binding values; nothing new to configure).
- **Data growth:** one row per world. A fresh world's state is about 150 bytes; each changed cell adds about 20, each building about 50. A heavily played world (thousands of felled trees, a few hundred buildings) stays well under 1 MB; the room refuses to load more than 8 MB. At most 10 worlds per account, 64 members each. Each save rewrites the row (so storage is the latest state only; there is no history).

## 7. Security protections

- **Identity:** every route checks the account token; rooms take the identity only from signed tickets (MP1). Clients never name themselves.
- **World access:** only the owner opens a world; members (players who have been in it) may come into its live room without an invitation; anyone else needs the room's invitation (MP3), and is then recorded as a member.
- **Cross-world:** a room holds exactly one world (from `/init`); a ticket for another room is refused (`wrong_room`); a room saves only its own world, only while it holds the lease.
- **Never trusting a client snapshot:** `pw`/`bw` refused in world rooms; the saved state is built by the room; the stored state is re-checked on load.
- **Rollback and stale overwrites:** versioned compare-and-set; a stale room can't overwrite a newer save (tested), and stops trying.
- **Duplicate rewards / inventory:** unchanged from MP4–MP7 (strikes, searches and finds decided once by the room; ledgers and trades per player). A felled tree or searched place stays so across sessions, so it can't be gathered again by reopening.
- **Concurrency:** saves never overlap within a room (`worldSaving`), snapshots are taken under the lock, and a lease stops two rooms holding a world. Joins during the last save are refused (`room_closed`).
- **Secrets:** none added; the room reuses the Worker's Turso binding. `dev-db.mjs` is a local test tool, never deployed.
- **Still trusted (as in MP6):** the contents of chests and fields come from the host's game's `wd` snapshot.

## 8. Performance impact

Local measurements (`server/scripts/mp-load-test.mjs --worlds`, local workerd and stand-in database):

| Measure | Result |
|---|---|
| Making and opening a world (create, lease, room made) | 76 ms |
| Rejoining a saved world, all players back and loaded | 2 players: 25 ms · 4: 63 ms · 8: 107 ms |
| A small world's saved state | 211 bytes (3 felled trees and a wall) |
| Shared-world snapshot sent to each rejoining player | 68 / 100 / 164 bytes (2 / 4 / 8 players' felled trees) |
| The whole world-scenario run against the stand-in database | 1,641 requests, 1,726 statements (44 failed and 2 dropped on purpose) |
| Database writes | one `UPDATE` per save, at most every 20 s while changed (2 s in the test server), plus one per new member and a lease renewal every 2 min when idle; nothing for movement |
| Database reads | one when a world is opened (row + members), one per list |
| Messages per player | `wi` and `wk`/`wko` once per join; `wsv` per save (a few dozen bytes) |
| Game side | no per-frame work; the world arrives as MP4/MP6 snapshots already did |

The full regression chain's numbers for MP1–MP7 are in section 9. Browser: software renderer, not a GPU.

## 9. Automated test results

All local (workerd via `wrangler dev`, the stand-in database for world tests). Logs: `perf/multiplayer_mp8/`.

### Server unit tests (`npm test`)
- `test/worlds.test.js` (new, 7): world creation and limits; leases (held, live room returned, lapse, release); saves (version check, a retried save known by its hash, stale save refused, a non-holder refused); state built and read back, nonsense dropped; routes (make, list, open by owner only, live world, members' list); a taken room code retried and a room that can't load the world freeing it; the schema re-run over existing rows.

### Room scenarios (`mp-load-test.mjs --worlds`, against workerd + `dev-db.mjs`)

| Scenario | Checks |
|---|---|
| `wbasic` | created with the seed; listed only for its owner; opened with a lease; a new world is pristine and shared; the host isn't asked for its world; client `pw`/`bw` refused; opening a live world returns its room; an empty world room saves and lets go |
| `wcycle` | changes made (3 strikes, a wall); saved while playing; all leave → saved with the last change, then freed; reopened in a new room, the guest comes in without an invitation, everything back, both games' loads confirmed |
| `wplayers` 2/4/8 | n players strike at once; saved and freed; reopened, all n back and loaded with every change; confirmations n/n |
| `wstale` | another writer's newer version: the room's save refused, the newer state kept; the room still lets go |
| `wdrop` | a save's answer lost: retried, applied once (version 1, not 2); later saves carry on |
| `wdberr` | 3 failures retried then saved; database down as everyone leaves: the room waits, then saves and frees; opening with the database down fails cleanly |
| `waccess` | open by a non-owner 403, without a token 401; a stranger needs an invitation; a ticket for another world's room refused |
| `whost` | the host leaves; the new host isn't asked for its world; saving carries on |
| `wlobby` | a world opened as a lobby: nothing sent before the start; at the start everyone gets the world, its time and buildings |
| `wclose` | the host closes the lobby: the world is saved first; the closed room refuses joins |
| `wrestart1/2` | a change made with the database down; workerd stopped and restarted; the room wakes, saves the change, lets go; reopened, the change is there |

### Godot (`game/tools/world_test.gd`, the real game, 8/8)
world made and listed (seed checked) · opened as host, load confirmed · the host visits the world (own settlement set aside; the world's day 1, own day 7 kept) · building in the world through the room · the room saves the world; **your own save still holds only your own settlement and day** · leaving brings your own back · reopened later as left · your save loads after a world session.

**World scenarios: 26/26** (the final chain ran 25/26; see "One fix to a test" below; `wdrop` then passed twice). **Restart pair: 2/2.**

### Browser (`perf/run_mp_world_test.cjs`, software renderer)
Steps: everyone loads the world (confirmed by the room) · everyone builds a wall, seen by all, and the room saves · everyone closes the tab; later player 1 opens the world in a new tab, the others come back by the room's code without an invitation; every game shows every wall and confirms the load.

| Players | Result |
|---|---|
| 2 | 3/3 passed |
| 4 | 3/3 passed (each game showed 4 of 4 walls after reopening) |

The screenshots (`browser/world*-built.png`, `-back.png`) caught the game's Save menu, opened by the test's Enter key, over the world; the one taken after reopening shows the player's **own** save at "buildings 0" while they stand in the world, which is the point of visiting.

Earlier browser runs failed and found two real problems, both fixed: two sign-ups at once made two accounts (the world's owner then didn't match); and test players without accounts couldn't be recorded as members. One run also showed that the test server's 3-second empty-room timer removed a world's room before a slow browser page connected; the browser runs use a 20-second timer (production: 2 minutes).

### Regression (the final chain, all on the final code)

| Test | Result |
|---|---|
| Server unit tests | 85/85 (78 before + 7 new) |
| MP1–MP7 room scenarios, local | 195/195 |
| MP6/MP7 persistence across a server restart | 4/4 |
| Short-timing scenarios (timeouts, invitation and trade expiry) | 6/6 |
| Smoke test, single player / multiplayer with no server | 396/396 / 396/396 |
| Godot: trade 13/13 · settlement 15/15 · shared world 13/13 · combat 14/14 · gathering 15/15 · network 10/10 · sync 24/24 · lobby 14/14 · building 21/21 · upgrades 43/43 · dialogue 13/13 · objectives 38/38 · progression 61/61 | all pass |
| Browser trade, 2 players (MP7, with the refresh) | 4/4 steps |

### One fix to a test
In the final chain, `interrupted_save_applied_once` failed: it expected the stored version to be exactly 1, but a new world's first automatic save had landed first. Fixed to compare with the version before the lost answer. The rerun then showed version +2. The room was right; the check was too strict:
1. The save whose answer was lost was stored (+1).
2. The retry was a new snapshot (the clock had moved on), so its hash differed.
3. The room recognised the stored version as its own lost save and saved the new state over it (+1).

The check now requires: no conflict, the room carries on, the row holds the change, and the version is +1 or +2. It passed twice.

## 10. Known limitations

- **Not deployed or tested against the live Worker or real Turso.** The local stand-in speaks the same protocol as Turso (the real `@libsql/client/web` talks to it) but isn't Turso.
- **Players' packs and progress stay per player** (their own saves), by design; a world doesn't keep what a player carried.
- **Enemies and soldiers in the field aren't saved.**
- **Chests' and fields' contents are as the host's game last reported** (trusted, as in MP6).
- **Only the owner opens a world.** Members can join it only while it's live.
- **Losing the lease:** if the database is unreachable for more than 5 minutes while a world is open, another room could open the older saved version; the first room's later save is then refused, so its unsaved changes are lost (never mixed). Players are told.
- **Database down as everyone leaves:** players opening the world meanwhile are sent to the old room, which refuses them (`room_closed`) until it has saved.
- **No world history or undo:** each save replaces the state.
- **No deleting or renaming worlds yet**, and no limit on members beyond 64.

## 11. Manual testing instructions

**Local (no deployment needed):**
1. From `last-light/server`, start the stand-in database:
   ```bash
   node scripts/dev-db.mjs --port 8799 --file /tmp/worlds.sqlite
   ```
2. Start the Worker against it:
   ```bash
   npx wrangler dev --local --port 8787 --var MP_TICKET_SECRET:dev-secret-0123456789abcdef --var MP_DEV_TICKETS:1 --var TURSO_DATABASE_URL:http://127.0.0.1:8799
   ```
3. Serve a web export of `last-light/game` and open it with `?api=http://127.0.0.1:8787&mpdev=1`.
4. Multiplayer → **Your worlds** → **New world**, name it, **Create**. You're in its lobby: **Copy invitation**, open a second browser (or profile) with the invitation link, join, Ready, **Start**.
5. Fell some trees and build. A "World: …" notice shows on joining.
6. Both players leave. After about 2 minutes (or start the Worker with `--var MP_EMPTY_ROOM_MS:5000`), check the row:
   ```bash
   curl -s -X POST http://127.0.0.1:8799/_sql -d '{"sql":"SELECT id, version, saved_at, room, state_size FROM worlds"}'
   ```
   `room` is null and `version` has gone up.
7. Player 1: Your worlds → the world → it opens in a new room with everything as left. Player 2: Your worlds shows it as **live now** → join (no invitation needed).
8. Check your own game is untouched: leave, and your own settlement and day are back.

**Failures on purpose:** `curl -X POST http://127.0.0.1:8799/_fail -d '{"mode":"error","n":3}'` (the next 3 database requests fail), `{"mode":"drop","n":1}` (done but the answer is lost), `{"mode":"off"}`.

**Clean-up:** the test data is all in the stand-in database file (delete it), the room storage under wrangler's `--persist-to` directory (delete it), and the browser's site data. Nothing touches production. If you ever run world tests against a deployed Worker, they register accounts and worlds; remove them with `DELETE FROM world_members WHERE world_id IN (...)` then `DELETE FROM worlds WHERE id IN (...)` (and the test players as for earlier phases).

**Deploying (not done):** merge, and CI deploys as before. The tables are created on first use; no new secrets or settings.

## 12. MP7 save reliability (the prerequisite, folded in as asked)

The full write-up, with every table, is `MULTIPLAYER_MP7_SAVE_RELIABILITY.md` (merged with PR #96). In short:

- **Cause, proven:** on the web, a save was **delayed**, not interrupted, overwritten or left unloaded. Godot copies `user://` to IndexedDB in the background; in this browser the copy arrived **18–32 s** after each save, and a reload or close before then lost it. The close-time save never arrived.
- **Investigation:** a test hook (`?savetest=1`), a browser driver that reads IndexedDB and localStorage directly (`perf/run_save_test.cjs`), and before/after captures in the trade test. No partial file was ever found (not interrupted); IndexedDB never held a newer save later replaced (not overwritten); the game always read what IndexedDB held (not unloaded).
- **Fix:** on the web, each save is also written synchronously to `localStorage`; loading takes the newer copy; "Start over" removes both; the close-time save also runs on `beforeunload`. Save format, cloud save and native games unchanged.
- **Results:**

| Test | Before the fix | After |
|---|---|---|
| Browser save cases (8: reload/close right after a save, reload after an unsaved change, the close handler, close the tab right after a save ×3) | 0/8 | 8/8 |
| 2-player browser trade, refresh 1 s after the gift | the original failure reproduced | passed, nothing re-applied |
| 4-player browser trade, same | not run | passed (IndexedDB held a stale copy; localStorage won) |
| Game trade test: rejoin with an up-to-date, stale or empty save | not run | 13/13, each exchange applied exactly once |
| Native smoke test | — | 396/396 |

- **Room reconciliation:** an empty or stale local save gets each missing exchange exactly once; an up-to-date one gets none (game test, above).
- **What's left:** a change made in the last few seconds before a tab is closed can still be lost on a page too busy for Chrome to run its close handler (seen on this software renderer). Trades and gifts are saved the moment they're applied, so they're never in that position.
