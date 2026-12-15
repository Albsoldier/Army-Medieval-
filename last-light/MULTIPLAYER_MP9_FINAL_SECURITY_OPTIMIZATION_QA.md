# MP9: Final multiplayer security, optimisation and QA

Branch `claude/multiplayer-mp9-final-qa`, from `main` at `266daf6` (MP8 merged, PR #97). Not merged, not deployed, no pull request.

**In one line:** I found and fixed four confirmed security problems and one join race, then ran every MP1–MP8 test and three new scenario groups on the final code. All pass. No optimisation was justified by the measurements.

Each item below is marked:

| Mark | Meaning |
|---|---|
| **[tested]** | implemented and tested here (locally) |
| **[not prod-verified]** | implemented and tested locally, not yet run on the live Worker |
| **[not tested]** | blocked, or not tested |
| **[future]** | a recommended improvement, not done |

**Test machine:** 4 vCPUs (Intel Xeon @ 2.30 GHz), 15 GB RAM, Linux, no GPU.
- **Server:** Chromium and workerd via `wrangler dev --local`, with `server/scripts/dev-db.mjs` standing in for Turso.
- **Browsers:** software-rendered (SwiftShader-class GL) at about 1 frame a second, so browser numbers say nothing about real frame rates.

---

## 1. MP1–MP8 integration audit

All eight are merged on `main`. The CI deploy of MP8 (`266daf6`) **succeeded**: server tests, game smoke and web export, and the Cloudflare deploy.

**Live probe:** read-only, unauthenticated, no data created.

| Request | Answer | Meaning |
|---|---|---|
| `POST /api/mp/ticket` | 401 | multiplayer is on |
| `GET /api/mp/worlds` | 401 | MP8's routes are live |
| `POST /api/mp/worlds/<id>/open` | 401 | |
| `GET /api/mp/lobbies` | 200, empty | |
| `POST /api/mp/dev-ticket` | 404 | local test tickets are off in production |
| `GET /api/health` | 200 | |

| Phase | Feature | Merged | Deployed | Live-verified earlier |
|---|---|---|---|---|
| MP1 | rooms, tickets, WebSockets | yes | yes | yes (MP1/MP2 runs) |
| MP2 | movement sync | yes | yes | yes, 2/4/8 players moving |
| MP3 | lobbies, invitations | yes | yes | yes, 47/47 |
| MP4 | shared gathering | yes | yes | partly (MP4 checks run live after its deploy) |
| MP5 | cooperative combat | yes | yes | no (needs accounts whose cloud saves hold a sword) |
| MP6 | shared building | yes | yes | no (needs accounts with materials) |
| MP7 | trading | yes | yes | no |
| MP8 | persistent worlds | yes | yes (routes answer) | no (needs real accounts and worlds) |

**Technical debt and known limitations carried in from earlier reports:**
- **The host's game is trusted for:** enemy simulation, ground it clears for buildings and roads (`pk`), chest and field contents, and whether a building fits its ground.
- **Self-reported:** soldiers' positions.
- **Kit and pack timing:** a tool, skill or item gained since the last cloud save counts only after the game saves.

## 2. Security vulnerabilities discovered

I reviewed the code paths for: tickets, room creation, lobby permissions, the WebSocket lifecycle, movement, gathering, combat, building, chests, trading, world saves, reconnection, rate and size limits, replays, and cross-room and cross-world access.

| # | Finding | Severity | Status |
|---|---|---|---|
| V1 | **Join race:** a joiner's room settings (removed players, invitation, phase) were read **before** the join lock. A player removed by the host, or whose invitation had just been cancelled, could slip in during that window. | medium | fixed [tested by code review; the window can't be forced deterministically] |
| V2 | **Chest answers trusted for any amount:** the host's game could answer a guest's "take 5" with up to 100,000, and the room credited that to the guest's ledger. Answers to requests never made were forwarded too. | medium (host-trusted, and with MP8's hand-over a non-owner can be host of someone's world) | fixed [tested] |
| V3 | **World chest contents unchecked:** the host's game's chest snapshot was saved into the world as-is (any shape, names or counts). | medium (it persists, and any later host inherits it) | fixed [tested] |
| V4 | **World owner removable; removed players kept membership:** a non-owner host (after a hand-over) could remove the world's owner from its room. A removed player stayed a member and could come back next session without an invitation. | low–medium | fixed [tested] |
| V5 | **Unlimited room creation per account:** one account could create Durable Object rooms as fast as it could ask. This is a cost and abuse risk; no data is exposed. | low–medium | fixed [tested] |

**Checked with no problem found:**
- **Tickets and identity:**
  - Tickets are HMAC-signed with a 60 s life and good for one use per room. The room is checked unless the ticket is a room-creation `*` ticket.
  - A player's id and name come only from the account check on the server.
  - Kit and pack are signed into the ticket from the server's own read of the cloud save.
  - Local test tickets need `MP_DEV_TICKETS=1` **and** a localhost request; the live probe above confirms they're off.
- **Room endpoints:** the Worker forwards only `/ws` to rooms; `/init` and `/dir/*` can't be reached from outside.
- **Message limits:** messages up to 2 KB (world chunks 16 KB); 20 a second sustained, bursts of 40; 5 bad messages close the socket; at most 24 sockets per room; 10 s to authenticate.
- **Validation:** gathering, combat, building, trading and world saves are all checked by the room, with idempotent request numbers, kept answers and trade ids (MP4–MP8).
- **Cross-world access:** a room holds exactly one world; tickets are room-bound; saves are conditional on version and lease.
- **Secrets:** none in the game, the web export or logs. `dev-secret-…` is a local test value only. The Turso credentials stay in Worker secrets.

**Accepted risks (by design, unchanged, documented):** see section 11.

## 3. Security fixes implemented

| Fix | Where | Test |
|---|---|---|
| V1: the join re-reads the room's settings under its lock and refuses if the room is gone or closed | `room.js` `seat()` | code review; all join, invitation, kick and close scenarios pass |
| V2: chest answers are capped at the amount the guest asked; answers to nothing are dropped | `room.js` `onChestRequest`/`onChestAnswer` | `chest_answer_capped_and_unasked_dropped`: asked 5, host said 99,999, guest got 5; a stray answer never reached the guest |
| V3: in a world room, a chest snapshot is kept only if well-formed: only `items` and `growth`; tile keys; item names `[a-z_]`; counts 0–100,000; growth 0–1; at most 1,500 entries. Its chunks are held aside until the last arrives, and the whole snapshot is checked; only a good one replaces the kept one and is passed on to the other players. Otherwise `bad_world`, and the last good one stays. | `room_world.js` `onWorldItems`, `worldItemsOk` | `world_owner_not_removable_items_checked`, `removed_member_needs_invitation` (a good snapshot, then a bad one: the good one's contents are saved) |
| V4: the owner can't be removed from their world's room; a removed player stops being a member (in the room and in `world_members`) | `room.js` kick; `room_world.js` `worldForget`; `worlds.js` `removeMember` | `world_owner_not_removable_items_checked`, `removed_member_needs_invitation` |
| V5: at most 12 new rooms per account per 10 minutes, counted by the existing directory room (no new service), including rooms made by opening a world. Answers `429 too_many_rooms`; `MP_ROOMS_PER_WINDOW` can change it. If the directory can't be reached, room creation isn't blocked. | `mp_routes.js`, `app.js`, `room.js` `/dir/limit` | `room_creation_limited_per_account`: 12 made, 13th refused, another account unaffected |

V3 was first written to refuse snapshots naming a building the room didn't have. I loosened that before finishing: the game resends only when something changes, so refusing a snapshot that named a just-removed building could drop real chest updates. Stale tiles are harmless, because loading fills only buildings that exist.

### Review fix (before the pull request)
Reviewing the branch found a bug in the first version of V3:
- **The bug:** a refused snapshot's chunks were still written over the kept snapshot's chunks in room storage. The kept snapshot's record then pointed at chunks that no longer matched, so the next world save would have **dropped the chests' contents**. That contradicted "the last good one stays".
- **The fix:** in world rooms, chunks now go to a staging area (`wdn:<i>`). Only a complete, valid snapshot replaces the kept one (`wd:<i>`, `wd_meta`) and is passed on. Ordinary rooms are unchanged.
- **The test:** the scenario now sends a good snapshot in two chunks, then a bad one. It passes with the fix (2/2). Run against the code before the fix, it fails: the 7 wood was not in the saved world (1/2).
- **Logs:** `perf/multiplayer_mp9/review/`.

## 4. Server reliability improvements

**Reviewed:**
- Durable Object concurrency: joins, drops, leaves, sweeps and world snapshots under `blockConcurrencyWhile`; world database writes outside the lock.
- Room lifecycle and empty-room cleanup; heartbeats and timeouts; reconnect grace.
- World saves: version checks, leases, retries, recognising a save whose answer was lost, saving before deletion, recovery after a restart.

**Changes:**
- **V1 above** (the only race found). **[tested]**
- **Room cleanup can't destroy world data.** The room deletes itself only after its world has been saved and the lease released. If the save fails, it stays and retries, and joins are refused meanwhile. The world's row in Turso is never deleted by a room. Re-verified: `room_waits_for_db_before_going`, `close_saves_world_first`, restart scenarios. **[tested]**

**Not changed:** a lease could lapse if the database is unreachable for over 5 minutes while a world is open (MP8 limitation; see section 11).

## 5. Performance measurements

All local (one workerd process on this machine, loopback network), so these are server- and network-side costs with no internet latency. Full data: `perf/multiplayer_mp9/local.json` and `worlds.json`.

| Measure | 2 players | 4 players | 8 players |
|---|---|---|---|
| Connect (open to welcome), median | 9 ms | 10 ms | 6 ms |
| Round trip (ping), median / p95 | 1.7 / 2.9 ms | 1.5 / 2.9 ms | 1.5 / 3.3 ms |
| Movement at 12 Hz: relay latency median / p95 | 1.8 / 3.2 ms | 2.9 / 5.1 ms | 5.4 / 9.1 ms |
| Movement: per-player up / down | 1.2 / 1.1 KB/s | 1.2 / 3.3 KB/s | 1.2 / 7.6 KB/s |
| Strike answer, median | 2.9 ms | 3.7 ms | 5.7 ms |
| Combat strike answer, median | 4.0 ms | 4.8 ms | 8.2 ms |
| Build answer, median | 9 ms | 15 ms | 19 ms |
| Trade (confirm to done) | 180 ms | 182 ms | 183 ms |
| Lobby start reaches everyone | 41 ms | 41 ms | 41 ms |
| World rejoin, all back and loaded | 25 ms | 63 ms | 107 ms |

**Other measurements:**
- **Idle (8 players):** 7 B/s up, 10 B/s down per player.
- **Throughput:** 8 players × 15 messages a second = 114 messages a second in and out, none rate-limited.
- **Large world:** a 5,000-change world reaches a newcomer in 20 ms (85 KB).
- **Reconnect recovery:** 14 ms.
- **24 enemies:** about 5.2 KB/s down per player.
- **Database activity** (the whole world-scenario run): 499 requests, 536 statements; 17 failures and 1 lost answer were injected on purpose. Each save is one `UPDATE`; idle rooms renew their lease every 2 minutes; movement, combat and trades never touch the database.
- **Server memory:** the workerd process grew from about 700 MB to 890 MB over the whole MP1–MP7 run (many rooms). That's the process's total, not one room's; Cloudflare doesn't let a room's memory be measured locally.

**Browser (software renderer, not a GPU):**
- **Load:** about 8.5–11.4 s to a playable page.
- **Refresh:** a refreshed player is back in 22 s.
- **Network drop:** detected in 21 s; reconnected 5.8 s after the network returned.
- **Frame rate:** about 1 frame a second on this machine.

These are this machine's rendering limits, not the network's; the timings above are dominated by that frame rate.

**What I checked for:** unnecessary broadcasts, repeated serialisation (`broadcastRaw` already serialises once), oversized snapshots (chunked, at most 16 KB each), database chatter and unbounded room state. Rooms already cap enemies, soldiers, buildings, socket counts, used-ticket keys (expired ones swept) and directory entries. **No change was justified by these numbers**, so none was made. The only room state left growing was the new room-creation counts, which are swept.

**[not tested]** Server CPU and request duration on Cloudflare, and real frame rates on a GPU, a phone or another browser.

## 6. 2/4/8-player testing results

| Area | 2 | 4 | 8 | How |
|---|---|---|---|---|
| Joining at once, seat race (12 try, 8 seated) | ✓ | ✓ | ✓ | room scenarios |
| Movement | ✓ | ✓ | ✓ | room scenarios |
| Gathering, same tree at once | ✓ | ✓ | ✓ | room scenarios |
| Combat | ✓ | ✓ | ✓ | room scenarios |
| Building at once | ✓ | ✓ | ✓ | room scenarios |
| Trades at once | ✓ | ✓ | ✓ | room scenarios |
| Persistent world: leave, reopen, all back | ✓ | ✓ | ✓ | world scenarios |
| Reconnect, host leaving, cleanup, lost answers, database errors, restarts | ✓ | | | room and world scenarios |
| **Real browsers:** world (load, build, close, reopen) | ✓ 3/3 | ✓ 3/3 | not run | `run_mp_world_test.cjs` |
| **Real browsers:** trade with refresh | ✓ 4/4 | | | `run_mp_trade_test.cjs` |
| **Real browsers:** network (refresh, hidden tab, offline, close) | ✓ 9/9 | | | `run_mp_test.cjs` |

**8 players in real browsers is not validated here.** Earlier phases showed that eight software-rendered Chromium instances on 4 cores run at about one frame every 2–3 seconds, and the host page falls behind. 8 players **are** validated at the room level, with scripted connections.

## 7. Regression test results

After the review fix, the affected suites were run again on the final code, and all pass:
- server 85/85;
- MP1–MP7 room scenarios 197/197;
- world scenarios 28/28;
- restart 2/2;
- smoke 396/396 twice;
- Godot world 8/8, settlement 15/15, shared world 13/13, trade 13/13, lobby 14/14;
- browser world (2 players) 3/3.

The full run below is from before the review fix:

| Test | Result |
|---|---|
| Server unit tests | 85/85 |
| MP1–MP7 room scenarios (including the 2 new MP9 ones) | 197/197 |
| MP6/MP7 persistence across a server restart | 4/4 |
| Short-timing scenarios | 6/6 |
| MP8 world scenarios (including the 2 new MP9 ones) | 28/28 |
| World survives a room server restart | 2/2 |
| Godot: world 8/8 · trade 13/13 · settlement 15/15 · shared world 13/13 · combat 14/14 · gathering 15/15 · network 10/10 · sync 24/24 · lobby 14/14 · building 21/21 · upgrades 43/43 · dialogue 13/13 · objectives 38/38 · progression 61/61 | all pass |
| Browsers: world 2 and 4, trade 2, network 2 | all pass |

**Two stale checks fixed in `run_mp_test.cjs`.** This MP1-era browser test hadn't been run since MP3 and needed two updates:
- **How player B joins:** it used only the room code, which private rooms have refused since MP3. It now uses the invitation, like every later browser test.
- **What the address carries:** it expected the page address to contain `room=CODE`; since MP3 it carries `invite=CODE-…`. The check now accepts either.

No check was removed or weakened: all nine steps must pass, as before. Its console "errors" are a missing favicon and the expected 500s from a test server without a database; they don't affect the verdict, as before.

## 8. Single-player compatibility

- **Smoke tests:** 396/396 single player and 396/396 with multiplayer switched on but no server **[tested]**.
- **Game code:** one line: the lobby screen's plain message for the new room limit (`too_many_rooms`). Lobby test 14/14 after it. Everything else is on the server and in tests.
- **Saves:** no format changes; MP7's localStorage mirror and MP8's set-aside of your own settlement are unchanged and covered by the trade and world tests.

## 9. Browser compatibility

| Check | Result |
|---|---|
| WebGL2 + Godot Compatibility renderer (Chromium, software GL) | loads and plays **[tested]** |
| WebSocket connect, heartbeat, reconnect | ✓ **[tested]** |
| Network drop and return | rejoined in 5.8 s **[tested]** |
| Background (hidden) tab | seat kept while hidden: one frame in the hidden period, no disconnect **[tested]** |
| Refresh and session recovery | rejoined; world, trades and buildings as before **[tested]** |
| Tab close mid-session | others see the player leave; MP7's save mirror covers saves **[tested]** |
| Firefox, Safari, mobile browsers, a real GPU | **[not tested]**: none available here |

Nothing was removed from the web build; native Windows export is untouched.

## 10. Production readiness findings

Inspected; nothing changed or deployed.

| Item | Finding |
|---|---|
| Worker config (`wrangler.toml`) | `last-light-api`; `GameRoom` bound as `ROOMS`; one migration (`mp1-rooms`, SQLite-backed). MP9 adds no class, so **no new migration** is needed. |
| Secrets required | `TURSO_DATABASE_URL`, `TURSO_AUTH_TOKEN`, `MP_TICKET_SECRET` (all set: the live probe answers 401, not 503). Values never printed. |
| Variables | `ALLOWED_ORIGIN = "*"`. Safe because the API uses bearer tokens, not cookies. **Recommended [future]:** `https://last-light.pages.dev`; see "ALLOWED_ORIGIN" below. |
| Optional | `MP_ROOMS_PER_WINDOW` (MP9, default 12). Test-only: `MP_DEV_TICKETS` and the `MP_*_MS` timings. **None of these should be set in production.** |
| Database | MP8's tables are created on first use (additive); MP9 adds none. |
| CI | `.github/workflows/last-light.yml`: server tests, `wrangler deploy --dry-run`, game smoke test and web export. On `main`: `wrangler deploy` and Pages deploy, if Cloudflare credentials are present. |
| Logging and errors | Unexpected errors are logged with `console.error` and answered `500 server_error`, without detail to the client. |
| Version compatibility | The protocol version is negotiated (`v` 1). A newer server answers unknown messages from older games with `unknown_type`, and older rooms likewise; games fall back as each phase documented. A new deploy doesn't move live rooms to new code until they're recreated (Cloudflare's behaviour), so a session in progress may run the old room code until it empties. |
| Rollback | Revert the merge commit on `main` and push: CI redeploys. MP9 adds no tables or migrations, so rolling back needs nothing else. Room-creation counts live in the directory room's storage and are harmless if left. |

### ALLOWED_ORIGIN (pre-merge review)
- **How it works:** both `app.js` and `mp_routes.js` copy `ALLOWED_ORIGIN` as one value into `Access-Control-Allow-Origin`. Browsers accept only one origin, or `*`, there, so a comma-separated list would not work without a code change.
- **Frontends that call this API:** only the Cloudflare Pages project `last-light`, which CI deploys with `wrangler pages deploy --project-name last-light --branch main`. Its production address is `https://last-light.pages.dev`, unless Cloudflare gave the project a suffixed name: check the Pages dashboard.
- **Not callers:**
  - GitHub Pages (`https://albsoldier.github.io/Army-Medieval-/`) serves *Iron Crowns*, a separate plain-JavaScript game at the repository root that never calls this API.
  - Native builds and the Godot editor send no `Origin` header, so CORS doesn't apply to them.
- **Not needed in production:**
  - Pages preview addresses (`https://<hash>.last-light.pages.dev`). CI deploys only the production branch.
  - Local development. It runs its own Worker (`wrangler dev`), which keeps `*` from `wrangler.toml`.
- **Recommendation:** `ALLOWED_ORIGIN=https://last-light.pages.dev`, set for production only, for example as `--var ALLOWED_ORIGIN:https://last-light.pages.dev` on CI's `wrangler deploy`. `wrangler.toml` stays `*` for local runs. Changing `wrangler.toml` itself would make local browser tests (served from `127.0.0.1`) fail CORS.
- **If a custom domain is added later:** the server will need a small change to match the request's `Origin` against a list and echo it back (with `Vary: Origin`).
- **WebSockets:** CORS doesn't apply to them. The room's WebSocket doesn't check `Origin`, but it requires a signed ticket, which needs an account token. **[future]** An `Origin` check there too.


## 11. Known limitations and unresolved issues

**Accepted by design (host-trusted), unchanged:**
- **The host's game runs the enemies.** If the host lags or leaves, enemies pause until a new host's game takes them.
- **Ground clearing (`pk`):** the host says which ground it cleared for buildings and roads, and in a world this is saved. Limiting it to building footprints would break roads, so it's left as is. **[future]** A road registry on the server.
- **Chest moves:** the host's game decides what's in a chest; MP9 now bounds this to what the guest asked, and checks the shape of what's saved.
- **Soldiers:** each game reports its own soldiers' positions, at most 60 per player.

**Still open:**
- **Lease lapse (MP8):** if the database is unreachable for over 5 minutes while a world is open, it could be reopened elsewhere from its last save; the first room's later changes are then refused, never mixed in.
- **Room creation limit:** counted per account, not per IP address.
- **Not production-verified:** combat (MP5), building (MP6), trading (MP7) and worlds (MP8) have never run on the live Worker and real Turso. They need test accounts whose cloud saves hold materials and weapons; see section 12.
- **Not tested:** real GPU frame rates; Firefox, Safari and mobile; 8 real browsers; Cloudflare CPU, memory and request durations.

## 12. Recommended production deployment order

1. Review and merge this branch. CI runs the server tests, dry-run bundle and game smoke and export, then deploys.
2. Run the read-only probe (section 1) to confirm the routes still answer.
3. **Live verification with an approved test plan** (not done; it needs your approval because it creates accounts and worlds in production):
   - create 2–4 test accounts (`POST /api/players`);
   - play each briefly so their cloud saves hold materials and a sword;
   - run `server/scripts/mp-load-test.mjs --url <worker host> --deployed --only gather,rules,combat,build,trade`, and one world cycle by hand (section 13);
   - remove the test worlds and accounts afterwards.
4. **[future]** Set `ALLOWED_ORIGIN` to the game's origin.
5. Watch the Worker's error logs (`wrangler tail`) through the first sessions.

## 13. Final manual testing checklist

Two browsers (or two profiles), the deployed game:
- [ ] Both: Multiplayer opens; the account is created on first use.
- [ ] A: Create a lobby (private). Copy invitation. B: join with it. Both: ready; A: start.
- [ ] Both move; each sees the other walking and running, smoothly.
- [ ] Both strike the same tree: it gives out once, for both.
- [ ] Wolves at night: both fight the same wolves; health bars match; each kill counts once.
- [ ] B builds a wall; A sees it. B improves it; A helps; level 2 for both. A tries to take down B's wall (allowed as host); B tries A's (refused).
- [ ] B puts wood in a chest; A sees it; B takes 5 back: exactly 5.
- [ ] Trade: A offers wood for B's iron; both confirm; packs change once. Give a gift.
- [ ] B refreshes mid-session: back in, same pack, buildings and trades.
- [ ] B goes offline for 20 s and back: rejoins.
- [ ] A hands host to B; A leaves; B carries on (enemies resume, building works).
- [ ] Your worlds → New world. Build, fell trees, put things in a chest. Both leave. Wait 3 minutes. Open it again: everything as left; B rejoins it without an invitation.
- [ ] A removes B from the world's lobby: B can no longer rejoin without a new invitation.
- [ ] Leave multiplayer: your own settlement, trees and day are back.
- [ ] Single player: a new game, a save, a reload: unchanged.
- [ ] (Optional, abuse) Making many lobbies quickly: the 13th within 10 minutes is refused with a clear message.

---

Logs and results: `perf/multiplayer_mp9/` (`logs/`, `local.json`, `worlds.json`, `browser/`, `review/`).

Kept small for the repository (pre-merge review):
- **The two smoke logs:** 4,962 lines each of repeated headless dummy-renderer errors removed (noted at the top of each file). Every check line and the exit line are kept.
- **Five software-rendered browser screenshots (7 MB):** dropped. The report doesn't use them, the pass/fail evidence is in the JSON and logs beside them, and the browser scripts regenerate them.
