# MP3: Lobbies and Invitations

Branch `claude/multiplayer-mp3-lobbies`, from `main` at `7cfc58c` (the merge of
MP2, PR #91).

Players can now:
- **make a lobby**, private or public, with a name and settings;
- **invite friends** with a code (or a link) that only the server makes, and
  that the host can renew or cancel;
- **find public lobbies** in a browser;
- **see who's there**: host, ready, away;
- **get ready** and wait for the host to **start**.

The host can remove players, hand the lobby over, change its settings and close
it. Every one of those actions is checked by the room, not the player's game.
Starting turns on MP2's movement and shared settlement for everyone at once.

**Single player is unchanged:** nothing happens until you open Multiplayer.

**Not deployed.** MP3 is tested against a local room server. The live Worker now
runs MP2 (its deploy finished during this phase) and was tested for that
(section 10).

---

## 1. Existing multiplayer integration audit

| Part | Found (inspected) | MP3 use |
|---|---|---|
| Git | `main` at `7cfc58c` = PR #91 (MP2) merged; the branch made from it; nothing uncommitted | Base |
| MP1 | Worker routes (`mp_routes.js`), ticket endpoint (`app.js`, account token checked against Turso), `GameRoom` Durable Object, protocol v1, `net_client.gd` | Reused: tickets, sockets, seats, reconnect, rate limits |
| **MP2: merged?** | **Yes**: PR #91 merged; CI's deploy job finished partway through this phase. Checked live: the Worker now gives seat numbers and accepts movement | Reused: movement, looks, the shared settlement. **Now switched on only once the lobby starts** |
| Room creation | `POST /api/mp/rooms` with a ticket: a room code; anyone with the code and an account could join | Extended: settings, an invitation; private rooms need it |
| Identity | Account tokens (Turso `players`, `sessions`); tickets carry the account's own id and name; seats keyed by account id | Unchanged |
| `GameRoom` | Members, seats, grace, sweep, MP2 relays, host = the creator (fixed) | Lobby phase and settings, a host who can change, invitations, guess limits, ready, host actions, the directory |
| Protocol | v1 JSON: auth, ping, status, leave, mv, lk, wd, bq, ba | Added: `inv` on auth; rd, go, kick, host, close, set, inv; `lobby` from the room |
| Menus | `hud_menus.gd` (8E): title, pause, settings, saves, confirm, all drawn from `main.gd` models | Two new screens in the same style: `mp` and `lobby` |
| Turso | `players`, `sessions`, saves, runs, traces | **Unchanged**: no lobby data is written to the database |

---

## 2. Lobby architecture

```
 Game (lobby_ui.gd + hud_menus.gd)         Worker                         GameRoom (one per lobby)
 Multiplayer menu ─ Create ─────── POST /api/mp/rooms {ticket, name, public, min, join_in_game}
                                       └─▶ /init ───────────────────────▶ meta: name, pv, min, jig,
                                                                          phase "lobby", host, invite
 Join (invitation / public / code) ─ GET /api/mp/rooms/CODE/ws ─────────▶ auth {ticket, inv}: seat?
 Lobby screen ◀──────────── "lobby" {phase, name, host, invite, members: n, name, ready, away, host}
 Ready / Start / host buttons ── rd, go, kick, host, close, set, inv ───▶ checked here, then "lobby"
 Public lobbies ── GET /api/mp/lobbies?after= ─▶ GameRoom "~directory" ◀── rooms' summaries
```

- **A lobby is the MP1 room.** Same Durable Object, same code, same seats,
  same reconnect. MP3 adds to its `meta`: a name, public or private, the
  fewest players to start (`min`), whether newcomers may join once started
  (`jig`), a `phase` (`lobby` → `playing`), a `host` (the creator to begin
  with), an invitation and its expiry, and a list of removed players.
- **The room tells everyone the lobby's state** (`lobby` message) whenever it
  changes: someone joins, leaves, drops, comes back, is ready, is removed;
  settings, host, invitation or phase change. It's serialized once and sent to
  all, and nothing polls.
- **The game** shows it on the lobby screen and reacts to the phase: on
  `playing`, the menu closes and the game starts (or carries on).
- **"Quick" rooms** (`quick: true`) start at once, with no lobby. They're used
  for MP2's existing `?mp=1&room=new` links and by tests.

Lobby settings and their limits:

| Setting | Values | Default |
|---|---|---|
| Name | 1-32 printable characters | "<host>'s lobby" |
| Public | private (invitation only) / public (listed, open) | private |
| Players needed to start | 1-8 | 1 |
| Join after the start | yes / no | yes |
| Capacity | 8 (fixed) | 8 |

---

## 3. Invitation-code security

- **Made by the room, never by a client.**
  - Form: `ABC234-K7QX9MPT2W`, the lobby's code and a 10-character secret from
    31 letters and digits (about 8 × 10¹⁴ possibilities).
  - The secret is drawn with rejection sampling, so no letter is more likely
    than another (unit-tested over 2,000 codes).
- **Checked by the room** when someone without a seat joins a private lobby:
  - the right secret, not expired (24 h), not cancelled;
  - else refused with `bad_invite`, `invite_expired` or `invite_revoked`.
- **Renew or cancel (host only).** "New invitation" makes a fresh secret, and
  the old one stops working at once. "Cancel invitation" leaves none, so nobody
  new can join until there's a new one.
- **Guessing is limited** per lobby:
  - 5 wrong tries per player, then that player is refused for 10 minutes, even
    with the right code;
  - 30 wrong tries from everyone, then the lobby takes no newcomers for 10
    minutes.
  - Each try also needs a fresh ticket, which needs a real account and a call to
    the Worker.
- **Who doesn't need it:** the host, and players who already have a seat
  (coming back after a refresh or a dropped connection, within the 60 s seat
  grace). A removed player is refused even with a valid invitation, for the
  lobby's lifetime.
- **Sharing:** "Copy invitation" puts a link on the clipboard
  (`…?mp=1&invite=ABC234-K7QX9MPT2W`) that opens the game straight into the
  lobby. Every member can copy it; only the host can renew or cancel it.
- **Public lobbies** don't need an invitation; their invitation still works.

---

## 4. Public lobby discovery

- **No scanning.** One more instance of the same `GameRoom` class, under a
  reserved name (`~directory`), keeps a short entry per public lobby: code,
  name, host's name, players here, capacity, phase, whether it takes
  newcomers once started.
  - No new class, binding, Worker or database.
  - The Worker's route can only read it (`GET /api/mp/lobbies`).
- **Rooms tell it** when their summary changes: made, someone joins or leaves,
  settings, start, close. Nothing is sent if the summary is the same, and
  rooms refresh their entry every 2 minutes. An entry not refreshed for 6
  minutes is dropped when the directory is next read (an abandoned room).
- **Private lobbies are never listed.** Making a public lobby private removes
  it.
- **Bounded:** 20 a page, with `next` for the following page. The game fetches
  a page when you open or refresh the browser; it never polls.
- **Each entry shows** the name, host, players, seats left and status: open,
  full, in game, or in game and open to latecomers.
- **Not listed:** the lobby's members, ids, or invitation.

---

## 5. Player list and readiness

- **Each player's row** shows their seat number, name ("(you)" for yours), a
  short id tag (the last 6 characters of their account id, to tell players
  with the same name apart), Host, and status: Ready, Not ready, Away
  (connection lost, seat kept) or Playing.
- **Ready / Not ready** (`rd`): anyone may set their own. The host needs no
  "ready": they start it.
- **Disconnecting** marks you away and not ready. Starting counts only players
  who are here.
- **Start is allowed** when the players here are at least the minimum and every
  one of them (except the host) is ready. The room checks this again whatever
  the game's button shows: `not_enough_players` and `not_ready` say who it's
  waiting for.

---

## 6. Host permissions

The room keeps who the host is (`meta.host`); every action below is refused
(`not_host`) unless the socket sending it belongs to that account. No message
field can claim it: unknown fields are refused (tested: `{"t":"go","host":true}`).

| Action | Message | Checks |
|---|---|---|
| Start | `go` | Lobby phase; enough players here; all ready |
| Remove a player | `kick {n}` | They exist; not yourself. They're told `kicked` (4411), removed, and barred from this lobby |
| Hand over | `host {n}` | They're here (not away); not yourself. The shared settlement becomes theirs (MP2) |
| Settings | `set {name, pv, min, jig}` | Ranges; name cleaned |
| Invitation | `inv {o: new / revoke}` | — |
| Close | `close` | Everyone told `room_closed`; the lobby deleted and unlisted |

**When the host leaves for good** (or their seat's grace runs out), the lobby
passes to whoever has been in it longest, connected players first. A host whose
connection drops keeps the lobby for the 60 s grace.

---

## 7. Session launch flow

1. **The host presses Start;** the room checks the host, membership and
   readiness.
2. **The room** sets `phase: "playing"` and turns on the relay for MP2 messages
   (until then `mv`, `wd` and `bq` are refused with `not_started`). It then
   sends everyone the new lobby state.
3. **Each game** closes the lobby screen. If it was on the title screen, it
   starts the game (a new player gets the name "Wanderer").
4. **MP2 starts:** movement and looks are sent, and the host's game sends its
   settlement, which guests see in place of their own.
5. **Seats, seat numbers and identities are unchanged.** Latecomers can join if
   the host allows it; otherwise they're refused with `in_game`.

In the game, the pause menu's **Party** opens the same screen: players, the
invitation, and the host's controls (without Ready and Start).

---

## 8. Reconnection handling

| Case | What happens |
|---|---|
| **Browser refresh** | The page's address keeps the invitation (or the public lobby's code). The game rejoins with a fresh ticket for the same account, so it gets the same seat (no invitation needed with a seat) and replaces the old connection |
| Connection lost | MP1's reconnect with backoff; marked away (and not ready) meanwhile; the seat kept 60 s |
| Seat lost (over 60 s) | Needs the invitation again (the address still has it), unless the lobby is public |
| Someone else's identity | Impossible: seats are keyed by the account in the ticket the Worker signs |
| Removed | `kicked`: no reconnect, refused even with a fresh invitation |
| Invitation cancelled meanwhile | Players with a seat still come back; newcomers can't |
| Lobby closed | `room_closed`, or `no_such_room` once it's gone; the menu says so |
| Expired invitation | `invite_expired`; the menu suggests asking for a new one |

---

## 9. UI screenshots

All taken in the browser build (release export, software renderer, not a GPU),
against the local room server. Files are in `perf/multiplayer_mp3/browser/`.

| Screen | Desktop | Phone |
|---|---|---|
| Multiplayer menu | `menu-menu-desktop.png` | `menu-menu-phone.png` |
| Create lobby | `menu-create-desktop.png` | `menu-create-phone.png` |
| Join by invitation | `menu-join-desktop.png` | `menu-join-phone.png` |
| Public lobbies (3 seeded lobbies) | `menu-browse-desktop.png` | `menu-browse-phone.png` |
| Lobby, host alone (invitation and Copy) | `lobby4-host-alone.png` | |
| Lobby, 4 players, guests not yet ready | `lobby4-host-full.png` | `lobby4-phone-sideways.png` (844×390) |
| Lobby, everyone ready, Start enabled | `lobby4-host-all-ready.png` | `lobby4-phone-upright.png` (390×844) |
| In the game after Start, 4 players together | `lobby4-in-game.png` | |
| In the game, 8 players together | `lobby8b-in-game.png` | |

The phone shots are the same browser at a phone's size, not a real phone.
Upright, the whole game (its existing HUD too) is scaled down to fit the
narrow width, so the lobby is small but complete; sideways it is readable
(section 12).

---

## 10. Tests with 2, 4 and 8 players

Local means the room server running on this machine (`wrangler dev --local`,
the same code as the Worker). Deployed means the live Worker on Cloudflare.
**MP3 itself is not deployed, so every lobby result below is local.**

### 10.1 Room server (Node clients, local)

`server/scripts/mp-load-test.mjs`, results in `perf/multiplayer_mp3/server/`.

| Run | Result |
|---|---|
| Server unit tests (`npm test`) | **55/55** (2 new: invitations, settings and host claims) |
| Full suite, normal timings | **93/93** (53 from MP1/MP2 plus 40 MP3) |
| Short timings (timeouts, empty room, expired invitation, 3 s lifetime) | **5/5** |

The MP3 checks, by brief item:

| Brief item | Check | Result |
|---|---|---|
| Create private lobby | `private_lobby_created`, `host_in_lobby` | PASS (phase lobby, name, min 2) |
| Create public lobby | `public_lobby_listed_2/4/8` | PASS |
| Join with invitation | `join_with_invite` | PASS |
| Invalid invitation | `join_without_invite_refused`, `wrong_invite_refused` | PASS (`bad_invite`) |
| Expired invitation | `expired_invite_refused` (short timings) | PASS (`invite_expired`) |
| Revoked invitation | `revoked_invite_refused`, `renewed_invite_replaces_old` | PASS |
| Private lobbies hidden | `private_not_listed` | PASS |
| Eight players / ninth refused | `public_lobby_8_players`, `lobby_ninth_refused`, `listing_shows_full` | PASS (8/8 in; `room_full`; listing says full, 0 seats) |
| Duplicate join | `duplicate_join_replaces_old_session`, `simultaneous_joins_never_exceed_8` (MP1) | PASS |
| Public discovery and join | `public_lobby_N_players` for 2, 4, 8 | PASS |
| Ready / not ready | `ready_and_not_ready`, `lobby_shows_players` | PASS |
| Start rules | `start_waits_for_ready`, `start_needs_minimum` | PASS ("Waiting for LGuest1.", "3 needed, 2 here.") |
| Unauthorized start / settings | `guest_cannot_start`, `guest_cannot_change_settings` | PASS (`not_host`) |
| Launch | `host_starts_session`, `public_lobby_N_launch` | PASS (everyone told within 40 ms for 2, 4 and 8) |
| No movement before the start | `no_movement_before_start`, `movement_after_start` | PASS |
| Late join after the start | `late_join_refused_in_game_N` | PASS (`in_game`, when the lobby says so) |
| Kick | `kick_removes_and_bars` | PASS (barred even with a fresh ticket) |
| Host handover / host leaves | `host_handover`, `host_leaving_passes_lobby_on` | PASS |
| Reconnect | `member_reconnects_without_invite` | PASS (same seat, no invitation needed) |
| Close | `close_lobby`, `closed_lobby_unlisted_N` | PASS |
| Guessing | `invite_guessing_limited` | PASS (5 wrong, then `too_many_attempts`, even for the right code) |

### 10.2 The game (Godot, native, against the local server)

| Test | Result |
|---|---|
| New lobby test (`tools/lobby_test.gd`): the real menus and lobby screen, three games | **14/14** |
| MP1 network test | 10/10 |
| MP2 sync test | 24/24 |
| MP2 shared settlement test (now with a lobby handover check) | 15/15 |
| Dialogue test | 13/13 |
| Smoke test, single player | 396/396 (the first run 395/396: the known flaky spear thrust check; rerun 396/396) |
| Smoke test, `--mp=1` with no server | 396/396 |

The lobby test covers: create private, guests join with the invitation, Start
held until everyone is ready, a guest can't start, Start enters the game and
closes the menu, kick, the host leaving, a wrong or malformed invitation
explained in words, the public browser listing and joining, ready from the
lobby screen, and the shared settlement passing to the new host.

### 10.3 Browsers: 2, 4 and 8 players (local)

`perf/run_mp_lobby_test.cjs`: each player is a separate headless Chromium page
running the release web build. Player 1 creates a private lobby through the
menus; the others join with its invitation link; everyone gets ready; the host
starts; then one guest refreshes the page.

| Players | Lobby made | All in lobby | All ready | Start → all playing | All see each other | Refresh returns once |
|---|---|---|---|---|---|---|
| 2 | PASS | PASS | PASS | PASS (2.4 s) | PASS | PASS |
| 4 | PASS | PASS | PASS | PASS (4.2 s; 6.4 s in the repeat) | PASS | PASS |
| 8, first run | PASS | PASS | PASS | PASS (18.7 s) | PASS (7 each) | **FAIL**: the test read the host's view before it updated |
| 8, rerun after fixing the test | PASS | PASS | PASS | PASS (9.5 s) | PASS (7 each) | PASS |

- The 4-player run was repeated after the last UI fixes, for the screenshots;
  every step passed again (`lobby4.json`; the first run is `lobby4-first.json`).
- The "Offline: couldn't reach the island server" line in the in-game shots is
  the cloud save, which needs Turso and so is off against the local server.
- The start-to-playing times are the slowest page reaching the game on this
  4-core machine drawing 8 software-rendered games at once; the room tells
  everyone within 40 ms (10.1).
- The only console messages were the known 404 for the optional `wasm-gz.js`
  and 500s from `/api/players`, which needs Turso; the local server has none,
  so the browsers used local test tickets.
- MP2's 2-browser movement test, now going through an invitation: PASS.

### 10.4 Deployed (the live Worker, MP2 only)

MP3 isn't deployed, so nothing lobby-related could be checked live. MP2 is
deployed, and the same script ran against it with real accounts (registered in
your `players` table, with real tickets from `POST /api/mp/ticket`):
**31/31**, including 1, 2, 4 and 8 connections and movement for 2, 4 and 8
players (`perf/multiplayer_mp3/server/deployed_mp2.json`).

| Deployed, MP2 | Relayed | Latency p50 / p95 / max |
|---|---|---|
| 2 players | 240/240 | 36 / 44 / 78 ms |
| 4 players | 1440/1440 | 47 / 58 / 145 ms |
| 8 players | 6720/6720 | 57 / 77 / 113 ms |

These include this environment's outbound proxy.

---

## 11. Security and performance results

### Security

| Brief item | How | Tested by |
|---|---|---|
| All lobby actions checked server-side | Every `rd/go/kick/host/close/set/inv` is handled in `GameRoom`; host actions compare the sender's seat with `meta.host`; nothing the client says about itself is used | `guest_cannot_start`, `guest_cannot_change_settings`, unit test "no host claim" |
| Eight maximum | Seats are counted in the room, one join at a time (`blockConcurrencyWhile`) | `lobby_ninth_refused`, `simultaneous_joins_never_exceed_8` |
| Invitation guessing | 5 wrong tries per player and 30 per room in 10 minutes, then refused even for the right code. A secret has 31^10 ≈ 8×10^14 values | `invite_guessing_limited` |
| Invitations made by the server only | `crypto.getRandomValues`, rejection sampling; the client can't name one | unit test: 2000 unique, unbiased |
| Expiry and cancelling | 24 h by default; renewing replaces the old; cancelling refuses newcomers | `expired_invite_refused`, `revoked_invite_refused`, `renewed_invite_replaces_old` |
| Duplicate membership | One seat per account; a second connection replaces the first | `duplicate_join_replaces_old_session` |
| No tokens exposed | The lobby message carries seat, name, ready, away and host only: no account ids, tokens or tickets. The public listing shows name, host name, counts and status | inspected; `lobby_shows_players` |
| Database writes | None: lobbies live in the Durable Object's memory and storage; Turso is only read when a ticket is issued, as in MP1 | code |
| Abandoned rooms | MP1's empty-room sweep, now also removing the directory entry; entries not refreshed for 6 minutes drop out of the list | `empty_room_is_removed`, `closed_lobby_unlisted_N` |
| Secrets | `MP_TICKET_SECRET` stays a Worker secret; the tests use a local-only dev value; the web build contains neither | inspected |

### Performance

| Measure | Result (local unless marked) |
|---|---|
| Launch: room tells all players | 40 ms for 2, 4 and 8 |
| Launch: slowest browser in the game | 2.4 s (2), 4.2–6.4 s (4), 9.5 s (8), software renderer, all pages on one 4-core machine |
| Lobby updates | Sent only when something changes (join, leave, ready, settings); no polling |
| Public listing | One request when the browser opens or Refresh is pressed; 20 a page; rooms refresh their entry every 2 minutes, not per change of every player |
| Movement after start | Unchanged from MP2: 8 players relayed 6720/6720, p50 5.5 ms local, 57 ms deployed |
| Server memory, 8 connected | about 388 MB for the whole local `wrangler dev` process, flat across 1–8 players (not a Cloudflare measurement) |
| Download size | Web package 11.651 MB → 11.675 MB (+24 KB) |
| Single player | No network code runs until Multiplayer is opened; smoke test 396/396 |

---

## 12. Known limitations

- **Not deployed.** Every MP3 result is local. Once merged, CI deploys it; the
  lobby checks should then be run against the live Worker (`--deployed --only
  lobby,public,guess`).
- **No real accounts locally.** The local server has no Turso, so the game used
  local test tickets. The account path itself was checked on the deployed Worker
  for MP2.
- **Phone upright:** the game's existing scaling makes the whole screen,
  including the lobby, small at 390×844. Sideways it's fine. Changing the
  game-wide stretch setting was out of scope.
- **Copy uses the clipboard API,** which browsers allow only on a secure page
  (https) after a click. The code is also shown on screen to read out.
- **The directory can lag** by up to about 2 minutes for player counts, and a
  crashed room's entry stays up to 6 minutes; joining always asks the room
  itself, so a stale entry can't let anyone into a full or private room.
- **Guess limits are per room and per account,** not per IP: someone with many
  accounts gets 5 tries each, up to 30 per room in 10 minutes.
- **The host's game is still the shared settlement's authority** (MP2). When
  the host leaves, the new host's own settlement becomes the shared one.
- **Starting is one-way:** a started session can't go back to the lobby.
- **Software renderer only,** no real GPU or phone; the 8-browser timings are
  limited by this machine.

---

## 13. MP4 integration recommendations

1. **Deploy and verify:** merge, let CI deploy, then run the lobby, public and
   guess scenarios against the live Worker with real accounts.
2. **Session state for MP4:** use the `phase` and `host` the lobby already
   keeps. MP4 features should check `phase === "playing"` on the server, as
   movement and building now do.
3. **Who decides for co-op actions:** the host's game is the authority for the
   settlement (MP2/MP3). Shared combat or enemies would need the same: the host
   runs the enemies and the room relays, with server-side checks like MP2's.
4. **Back to the lobby** after a session ends, if MP4 wants rounds.
5. **Friends list** if wanted: today invitations are codes and links only.
6. **Phone layout:** a narrower lobby layout for upright phones.
