# MP1: Multiplayer Networking Foundation

Branch `claude/multiplayer-mp1-networking`, from `main` at `55e3c8d` (16C merged).

MP1 builds the connection layer for cooperative play with up to **8 players a
room**: secure WebSockets, rooms run by Cloudflare Durable Objects, join tickets
issued against the existing accounts, a versioned and validated message
protocol, reconnecting, and a developer network panel. **Nothing in the world is
shared yet**: players in a room see each other's presence (joined, away, back,
left) and nothing else. That is MP2's job, and MP1's pieces are built so MP2 adds
message types rather than rewriting anything.

**Single player is unchanged.** Multiplayer only exists when the page is opened
with `?mp=1`. Without it the game creates no connection object at all.

**Tested:** locally only, against Cloudflare's own runtime (`workerd`, through
`wrangler dev --local`). **It has not been deployed to Cloudflare**, because this
environment has no Cloudflare credentials, so nothing here claims a deployed
result. Section 6 has the steps to deploy and to run the same tests against the
deployed server.

---

## 0. Infrastructure audit and activation status (review of 2026-12-10)

This section answers the review brief: what of the multiplayer infrastructure
really exists, whether it works for 4-8 players, what is missing, and what is
needed to switch it on. It was checked against the code, local runs and the
live deployment, not assumed.

### 0.1 Existing infrastructure confirmed

| Component | Where it exists | On `main` | Deployed |
|---|---|---|---|
| Worker `last-light-api` (`last-light/server`) | `main` and this branch | Yes | **Yes**: CI's last deploy (`55e3c8d`) uploaded it; the existing API answers (e.g. the leaderboard route, 200) |
| Durable Object class `GameRoom` | `server/src/room.js`, this branch | **No** | **No** |
| Binding `env.ROOMS` + migration `mp1-rooms` | `server/wrangler.toml`, this branch | **No** | **No** (`wrangler deploy --dry-run` on this branch lists `env.ROOMS (GameRoom) Durable Object`) |
| Secret `MP_TICKET_SECRET` | Read by `src/app.js`, `src/mp_routes.js`, `src/room.js`, this branch | Not referenced | Unknown (secrets can't be read back; it does nothing until the branch is deployed) |
| `POST /api/mp/ticket` | `src/app.js`, this branch | **No** | **No**: the live Worker answers `404 {"error":"not_found"}` |
| `POST /api/mp/rooms`, `GET /api/mp/rooms/CODE/ws` | `src/mp_routes.js`, this branch | **No** | **No**: both 404 live |
| Godot client (`net_client.gd`, `api.gd` calls, panel, `?mp=1`) | `game/`, this branch | **No** | Not in the deployed game |
| `LAST_LIGHT_API_URL` → the game's server address | Repository variable, used by CI | Yes | Yes |
| CI deploy (`wrangler deploy` when the Cloudflare secrets are set) | `.github/workflows/last-light.yml` | Yes | Ran on the last `main` push |

**The multiplayer infrastructure named in the brief is the MP1 work on this
branch** (`claude/multiplayer-mp1-networking`, 10 commits ahead of `main`). None
of it is on `main` or deployed yet. The live Worker was checked directly: its
existing API works, and every multiplayer route (`/api/mp/ticket`,
`/api/mp/rooms`, a room's `/ws`, `/api/mp/dev-ticket`) answers 404. So **setting
`MP_TICKET_SECRET` on Cloudflare today would have no effect**: the code that reads
it isn't deployed. Nothing was merged or deployed for this review, and no secret
was created, read or printed.

### 0.2 Already implemented (on this branch)

- **Connections:** secure WebSocket per player; ticket auth as the first message
  (10 s limit); heartbeat (5 s), silence timeout (20 s); `bye` before every
  server close.
- **Rooms:** codes made by the server; up to 8 seats; a 9th refused; one seat per
  account (a second connection replaces the first); a dropped player's seat
  kept 60 s; empty rooms removed after 120 s; membership and presence
  (`join`/`away`/`back`/`leave`/`replaced`) broadcast.
- **Validation:** versioned protocol; message size (2 KB), type, field and rate
  (20/s, burst 40) checks; repeated offenders closed.
- **Reconnection (client):** automatic, fresh ticket each try, backoff 1→15 s
  with jitter, 8 tries; gives up at once on final reasons (room full, replaced,
  no such room); keeps working when the tab is hidden or frames stall.
- **Security:** tickets signed by the server only, after `auth()` on the account
  token; identity never taken from the client; single-use tickets; signing key
  only in the Worker's secrets.
- **Single player:** no connection object without `?mp=1`.

### 0.3 Found missing or weak in this review, and changed

| Finding | Risk | Change |
|---|---|---|
| Seating read and rewrote the member list after an `await` on the signature check, so two joins could in principle interleave | Two players racing for the last seat could both get in (9 in a room) | Seating, drops, leaves and the sweep now run one at a time (`state.blockConcurrencyWhile`). A new test has 12 players join at the same instant: 8 seated, 4 refused. **The old code also passed that test locally** (the runtime's storage ordering covered it here), so this is a guarantee rather than a fix for an observed failure |
| No limit on sockets a room accepts before they authenticate | Many unauthenticated sockets could be held open for 10 s each | A room accepts at most 24 open sockets (3 per seat); beyond that `503 room_busy`. Tested: the 25th is refused |
| The load test's `--deployed` mode asked the server for its "forged" and "expired" tickets, so it would have reported failures against a correct server | False failures on the first deployed run | Bad tickets are now made by the test itself; the expired-ticket check needs `--secret` and is skipped without it |

### 0.4 Still missing (not built in MP1)

- **Deployment.** The branch isn't merged or deployed, so multiplayer has never
  run on Cloudflare.
- **The account path end to end.** Locally there is no Turso database, so the
  Godot and browser tests used dev tickets. `POST /api/mp/ticket` with a real
  account token is covered by unit tests (in-memory database) but has never run
  against Turso; the first deployed test is that check.
- **A lobby.** Rooms are made and joined only through the address.
- **Shared play.** No positions, world or combat are exchanged (MP2).
- **Host/private rooms, kicking, per-account limits on making rooms.**

### 0.5 Required Cloudflare setup

1. **Merge this branch into `main`** (after review). Until then nothing below
   can work, because the deployed Worker doesn't contain the multiplayer code.
2. **`MP_TICKET_SECRET`** on the `last-light-api` Worker: a random value, e.g.
   from `openssl rand -hex 32`, stored with `npx wrangler secret put
   MP_TICKET_SECRET` or in the dashboard. It must never go in Godot, JavaScript,
   client configuration, the repository or a committed env file. If one was
   already stored, keep it; nothing here creates or replaces it.
3. **Deploy** through the existing CI job (on the merge) or `npx wrangler
   deploy`. The first deploy creates `GameRoom` through the `mp1-rooms`
   migration; no workflow change is needed.
4. **Nothing else:** no new database, account system, service or variable. The
   game reaches the server through the existing `LAST_LIGHT_API_URL`.
   `MP_DEV_TICKETS` must **not** be set in production (it isn't in
   `wrangler.toml`).

### 0.6 Deployment and activation verification

After the merge and deploy, in this order (details in section 6):

| Check | Expected | Meaning if not |
|---|---|---|
| Deploy output lists `env.ROOMS (GameRoom) Durable Object` | Present | The deploy didn't include this branch |
| `curl -X POST https://<worker host>/api/mp/ticket` | `401 {"error":"unauthorized"}` | `503 multiplayer_off`: the secret isn't set. `404`: the deployed code is old |
| `curl -X POST https://<worker host>/api/mp/dev-ticket` | `404` | Anything else: dev tickets are enabled in production; remove `MP_DEV_TICKETS` |
| `node scripts/mp-load-test.mjs --url https://<worker host> --deployed --only conn` | `connections_2`, `connections_4`, then `connections_8` pass | Read the failing scenario's detail line |
| Full `--deployed` run (security, full room, race, cap, reconnect, rate) | All pass (expired-ticket check skipped without `--secret`) | — |
| Two people open `?mp=1&room=new` and the shared address | Both see each other join | — |

**Current state of these checks:** the first two were run against the live
Worker for this review: `/api/mp/ticket` gives `404`, so it is not activated
(the code isn't deployed). The rest can only run after the merge.

### 0.7 Security findings

| Area | Finding |
|---|---|
| Secret storage | `MP_TICKET_SECRET` is read only from the Worker's environment. Not in `wrangler.toml`, the workflow, the Godot project or any committed file; `server/.dev.vars` is gitignored. The local test secret was passed on the command line and is not committed. The exported web build (`index.pck`) was searched: no secret name or value |
| Ticket signing | Only server code signs. `POST /api/mp/ticket` needs a valid account token and puts the account's own id and name in the ticket; anything the client sends for identity is ignored (unit-tested) |
| Dev tickets | `POST /api/mp/dev-ticket` signs without an account, for local testing. It needs **both** `MP_DEV_TICKETS=1` and a request to `localhost`/`127.0.0.1`; neither holds in production, and the live Worker returns 404 for it (as it does for all MP routes today). Recommend keeping `MP_DEV_TICKETS` out of every deployed environment |
| Ticket validation | Signature, expiry (60 s), room, single use per room: all checked by the room itself. Forged, altered, expired, wrong-room, garbage and replayed tickets refused (tested) |
| Membership | Only authenticated sockets can do anything; at most 8 seats; one seat per account |
| Abuse limits | Size 2 KB, 20 msg/s (burst 40), 5 bad messages, 10 s to authenticate, 24 open sockets per room |
| Origins | Any origin may open a socket (`ALLOWED_ORIGIN = "*"`, as for the existing API). Acceptable because joining needs a ticket, not a cookie |
| Room codes | Invitations, not secrets: anyone with an account and a code can join. Codes are not guessable in practice (31⁶ ≈ 887 million), but there's no per-account limit on joins or room creation yet |
| Existing auth | Unchanged: `auth()`, tokens and accounts are used as they were |

### 0.8 2-, 4- and 8-player results (local, after this review's changes)

All local (Cloudflare's runtime on this machine); none on Cloudflare.

| Players | Result | Connect + join p50 | Round trip p50 / p95 |
|---|---|---|---|
| 2 | Pass: both welcomed, presence heard, 80/80 pongs | 12.2 ms | 1.9 / 5.7 ms |
| 4 | Pass: 4/4, 160/160 pongs | 21.7 ms | 2.0 / 6.9 ms |
| 8 | Pass: 8/8, 320/320 pongs | 9.1 ms | 1.8 / 6.0 ms |
| 9th player | Refused `room_full` | — | — |
| 12 at once for 8 seats | 8 seated, 4 refused | — | — |
| 8 × 15 msg/s for 10 s | 1,200/1,200 answered, none limited | — | — |

The full server suite is **26/26**. The Godot client test is **10/10** (2
players, then 8 plus a refused 9th, in the engine). Earlier in MP1, two real
browsers passed every step (section 8). One 2-player round trip spiked to
144 ms (one of 80); the others were under 6 ms. Local timing noise, not
investigated further.

### 0.9 Remaining blockers for MP2

1. **Merge and deploy MP1, then run the deployed checks in 0.6.** MP2 should
   start only once 2, 4 and 8 players pass against the real Worker.
2. **Run the account path end to end** (a real token → ticket → room) on the
   deployment.
3. **Choose the authority model** for the shared world: host-authoritative with
   room-side checks (recommended first, no new server) or a simulation server
   (section 2).
4. **Define MP2's message types and their limits** (movement rates, sizes)
   before building them; the room's per-socket rate limit (20/s) must fit the
   chosen update rate (e.g. 10 Hz movement plus events).
5. **Confirm the Durable Object limits** in section 6 against Cloudflare's
   current documentation (not reachable from this environment).

---

## 1. Existing networking audit

| Area | What was there | Used by MP1 |
|---|---|---|
| Game ↔ server | `game/scripts/api.gd`: HTTPS JSON calls (`HTTPRequest`) to the Worker. Offline if `last_light/api/base_url` is empty (the default; CI sets it from `LAST_LIGHT_API_URL`). `?api=https://...` overrides it on the web | Yes: ticket and room calls added to it |
| Server | `server/`: one Cloudflare Worker (`last-light-api`), `src/app.js` routes, Turso through `@libsql/client/web` | Yes: one route added, the Worker exports the room class |
| Accounts / identity | `POST /api/players` gives a browser a random 64-hex bearer token (stored as a hash in `players.token_hash`); optional username/password accounts (`/api/account`, `/api/login`, `sessions` table). `auth(ctx)` in `app.js` resolves a token to a player | Yes: tickets are only issued to a token `auth()` accepts |
| Persistence | Turso: players, runs, traces, cloud saves, server-side checks of progression/quests/rewards/upgrades | Only to check the token when issuing a ticket |
| Real-time networking | **None.** No WebSocket, no `MultiplayerPeer`, no rooms, no presence. The "multiplayer" in earlier reports was shared traces (graves, stashes) through HTTP and Turso | — |
| Browser export | Godot 4.4.1 Web export, Compatibility renderer. `WebSocketPeer` works on the web (it uses the browser's WebSocket); `wss://` is required from an `https://` page | Yes |
| CI / deploy | `.github/workflows/last-light.yml`: server tests and `wrangler deploy --dry-run`; on `main`, `wrangler deploy` if the Cloudflare secrets are set | Dry run passes with the new Durable Object binding |

**Conclusion:** no multiplayer existed; there was an account system to reuse and
a Worker to extend. MP1 adds no second account system, database or server.

---

## 2. Architecture and technical decisions

```
 Browser (Godot Web)                       Cloudflare
 ┌──────────────────────┐   HTTPS   ┌────────────────────────────────┐   Turso
 │ api.gd               │──────────▶│ Worker last-light-api          │──────────▶ players /
 │  mp_ticket(room)     │  bearer   │  POST /api/mp/ticket  (auth)   │  token      sessions
 │  mp_create_room(t)   │  token    │  POST /api/mp/rooms   (ticket) │  check
 │                      │           │  GET  /api/mp/rooms/CODE/ws ───┼──┐
 │ net_client.gd        │   WSS     │                                │  │ idFromName(CODE)
 │  state machine,      │◀═════════▶│  Durable Object GameRoom ◀─────┼──┘
 │  heartbeat,          │ protocol  │   one per room, ≤ 8 sockets,   │
 │  reconnect           │   v1      │   hibernating WebSockets,      │
 │ hud_netdebug.gd (dev)│           │   members + nonces in its own  │
 └──────────────────────┘           │   storage, alarm every 2.5 s   │
                                    └────────────────────────────────┘
```

### Decisions

1. **One Durable Object per room, as coordinator and relay — not as the game
   simulation.** The room object accepts the sockets, checks tickets, keeps the
   member list, enforces limits and timeouts, and will relay MP2's messages.
   It does not run the game.
   - The game's rules are GDScript; a Durable Object runs JavaScript/Wasm.
     Running Last Light's simulation there would mean rewriting it.
   - A Durable Object is single-threaded with limited CPU per event and memory
     shared with other objects in its isolate (section 6). A fixed-rate world
     tick would keep the object awake the whole time (no hibernation, billed
     continuously) and compete with message handling.
   - It is a very good fit for what a room needs now: one strongly consistent
     place per room that all 8 sockets reach, with its own storage and alarms.
2. **The WebSocket Hibernation API** (`state.acceptWebSocket`, attachments,
   `webSocketMessage`/`webSocketClose`). Idle rooms can be evicted from memory
   with their sockets kept open, so a quiet room costs little. What a socket
   needs to survive eviction (who it is, when it last spoke, its bad-message
   count) is kept in the socket's attachment. The rate-limit buckets are kept in
   memory only, so after an eviction they start full again.
3. **Signed join tickets instead of sending the account token to the room.** The
   Worker checks the bearer token against Turso once and signs a 60-second
   ticket naming the account's own id and name. The room checks the signature
   with no database access, so a WebSocket join never touches Turso.
4. **JSON text messages, versioned, ≤ 2 KB.** Easy to read in the panel and in
   logs; MP2 can add a compact binary format for movement later behind a new
   protocol version (the negotiation is already there).
5. **The client is polled, never blocking.** `NetClient` polls its
   `WebSocketPeer` in `_process`; HTTP calls are async `HTTPRequest`s. It knows
   nothing about the world, the HUD or rendering: the game listens to its
   signals.
6. **No new server dependency.** MP1 adds no service outside Cloudflare.

### The future authoritative simulation server (not built)

When MP2+ needs the world itself to be authoritative (shared combat, enemies,
building), there are two paths. Recommended order:

- **MP2: host-authoritative world, server-checked relay.** One player's game
  (the room's host) runs the simulation as today; the room relays state and
  inputs, and checks what it can cheaply (message types, sizes, rates, that a
  player only moves itself, plausible speeds). This keeps the Durable Object as
  it is, adds no server, and suits cooperative (not competitive) play. If the
  host leaves, the room picks another member as host (the room already knows
  who is connected).
- **Later, if needed: a headless Godot server per room.** Godot runs headless on
  a normal Linux machine or container (not on Workers). The room object stays
  the front door: it authenticates, then hands the client a ticket for the
  simulation server and the server's address; the sim server checks the same
  ticket signature. The protocol envelope (`{v, t, ...}`) and close codes stay
  the same, so `NetClient` only changes the URL it connects to. Where it runs
  (a container service, a VM) is a later decision; MP1 does not depend on it.

---

## 3. Files created and modified

**Server (`last-light/server/`)**

| File | | What |
|---|---|---|
| `src/mp.js` | new | Protocol constants and limits, close codes, room codes, ticket signing/checking (HMAC-SHA256), message validation, rate-limit bucket, version negotiation. Pure functions, no I/O |
| `src/room.js` | new | `GameRoom` Durable Object: sockets, auth, members, presence, heartbeat answers, timeouts, seat grace, empty-room removal |
| `src/mp_routes.js` | new | Worker routes that need no database: make a room, open a room's socket, local dev tickets |
| `src/app.js` | changed (+18) | `POST /api/mp/ticket`: issues a ticket to an authenticated player |
| `src/index.js` | changed (+9) | Exports `GameRoom`; sends `/api/mp/*` to the multiplayer routes first |
| `wrangler.toml` | changed (+11) | `ROOMS` Durable Object binding and its migration (`new_sqlite_classes`) |
| `test/mp.test.js` | new | 7 unit tests (tickets, validation, limits, routes, ticket endpoint) |
| `scripts/mp-load-test.mjs` | new | Integration and load harness: 1/2/4/8 connections, security cases, reconnects, rates, bandwidth; `--deployed` for a real deployment |

**Game (`last-light/game/`)**

| File | | What |
|---|---|---|
| `scripts/net_client.gd` | new | The connection manager: tickets, socket, auth, heartbeat, round trips, reconnect with backoff, signals, stats |
| `scripts/hud_netdebug.gd` | new | The developer network panel |
| `scripts/api.gd` | changed (+61) | `mp_ticket`, `mp_create_room`; local `http://127.0.0.1`/`localhost` servers allowed for development; `--api=` for native test runs; dev tickets (`?mpdev=1`, localhost only) |
| `scripts/main.gd` | changed (+78) | `_setup_multiplayer()` behind `?mp=1`; join/presence notices; the room code written into the page address |
| `tools/net_test.gd` | new | Godot test against a local room server (10 checks) |

**Other:** `perf/run_mp_test.cjs` (two browsers in one room), this report, and
results in `perf/multiplayer_mp1/`.

Nothing in movement, combat, AI, world generation, building or the save format
changed.

---

## 4. Message protocol (v1)

Every message is one JSON text frame, at most **2,048 bytes**, with `v` (the
protocol version) and `t` (the type). Binary frames are refused.

### Client → room

| `t` | Fields | When |
|---|---|---|
| `auth` | `ticket` (string), `min`, `max` (versions the client speaks, optional) | First message; must arrive within 10 s |
| `ping` | `seq` (int), `ts` (optional) | Heartbeat, every 5 s (the room says how often in `welcome.hb`) |
| `status` | — | Ask for the room's state |
| `leave` | — | Leave and give up the seat at once |

Unknown types, unknown fields, wrong field types, a missing `v`, an unsupported
`v` and oversized or non-JSON frames are refused with an `error`. Anything other
than `auth` before authenticating closes the socket (4401).

### Room → client

| `t` | Fields | Meaning |
|---|---|---|
| `welcome` | `room`, `you {id, name}`, `members [{id, name, away}]`, `max`, `hb`, `timeout`, `grace` (ms), `v` | Joined |
| `pong` | `seq`, `ts`, `st` (server time) | Heartbeat answer; the client measures the round trip |
| `room` | `room`, `members`, `max`, `created`, `uptime` | Answer to `status` |
| `presence` | `event` (`join`, `away`, `back`, `leave`, `replaced`), `who {id, name}`, `members` | Someone's state changed |
| `ack` | `ref` | Reserved for MP2 messages that need confirming |
| `error` | `code`, `ref?`, `msg?` | A message was refused; the socket may stay open |
| `bye` | `code`, `reason` | The room is closing this socket (sent just before the close) |

### Version negotiation

The client sends the range it speaks (`min`..`max`); the room picks the highest
version both support and returns it in `welcome.v`. With no overlap: `error
unsupported_version` and close 4400. Today both sides speak only v1.

### Close codes

| Code | Reason | Client reconnects? |
|---|---|---|
| 1000 | `left` | No |
| 4400 | `bad_message`, `unsupported_version` | Yes / No |
| 4401 | `unauthenticated` (bad, expired, used or wrong-room ticket; auth timeout) | Yes with a fresh ticket, unless the ticket was refused outright |
| 4403 | `room_full` | No |
| 4404 | `no_such_room` | No |
| 4408 | `timeout` (silent for 20 s) | Yes |
| 4409 | `replaced` (the same player joined from elsewhere) | No |
| 4410 | `room_closed` | No |
| 4429 | `rate_limited` | Yes, after backoff |

### Limits

| | Value |
|---|---|
| Players per room | 8 |
| Message size | 2,048 bytes |
| Rate | 20 messages/s sustained, bursts of 40 (token bucket per socket); over it: `error rate_limited`, and repeated offences close the socket |
| Bad messages before close | 5 |
| Authenticate within | 10 s |
| Silent for | 20 s → closed |
| Seat kept after a drop | 60 s |
| Empty room removed after | 120 s |
| Ticket lifetime | 60 s, single use per room |
| Open sockets per room | 24 (3 per seat); more: `503 room_busy` |

### HTTP routes

| Route | Body | Answer |
|---|---|---|
| `POST /api/mp/ticket` | `{room}` (code or `"*"`), bearer token | `{ticket, expires_in}`; 401 without a valid token |
| `POST /api/mp/rooms` | `{ticket}` | 201 `{room, max}` |
| `GET /api/mp/rooms/CODE/ws` | WebSocket upgrade | 400 bad code, 426 without upgrade |
| `POST /api/mp/dev-ticket` | `{name, room, pid}` | Only when `MP_DEV_TICKETS=1` **and** the request is to localhost; 404 otherwise |

---

## 5. Authentication and security

**How a player gets in:**

1. The game already has a bearer token from `/api/players` (or a login).
2. `POST /api/mp/ticket {room}` with that token. The Worker checks it with the
   existing `auth()` (Turso). **Any id or name the client sends is ignored**: the
   ticket carries the account's own id and name from the database.
3. The ticket is `base64url(payload).base64url(HMAC-SHA256(secret, payload))`,
   payload `{v:1, pid, name, room, exp, n}`: room is the code or `"*"` (any
   room, used to make one), `exp` is 60 s ahead, `n` is a random nonce.
4. The client opens the room's socket and sends `{t:"auth", ticket}`.
5. The room verifies the signature and expiry, that the ticket is for this room
   (or `*`), and that its nonce hasn't been used in this room (nonces are kept
   until they expire). Then it seats the player under the ticket's `pid`.

**Rules this gives:**

- **The client never chooses its identity.** The room only trusts the signed
  `pid`; a forged, altered, expired, replayed or other-room ticket is refused
  (all tested).
- **Membership is checked by the room itself** on every socket. A socket that
  hasn't authenticated can do nothing but authenticate.
- **One seat per player.** The same `pid` joining again (a refresh, a second tab)
  replaces the old socket, which is told `replaced` and closed.
- **Room codes are invitations, not passwords.** Six characters from 31
  (about 887 million codes, without 0/O/1/I/L). Anyone with an account and the
  code can join, which is the intended co-op invite. Private or host-approved
  rooms can be added later in the room object.
- **Limits:** size, rate, bad-message and auth-time limits as above, so a socket
  can't flood the room or sit unauthenticated.
- **Secrets stay on the server.** `MP_TICKET_SECRET`, `TURSO_DATABASE_URL` and
  `TURSO_AUTH_TOKEN` are Worker secrets. The Godot project and web export
  contain no secret; the only server value in the game is the public API URL.
  Locally the dev secret is passed on the `wrangler dev` command line, and
  `.dev.vars` is gitignored.
- **Dev tickets can't reach production.** They need `MP_DEV_TICKETS=1` (not set
  in `wrangler.toml`) and a request to `localhost`/`127.0.0.1`, and the game
  only asks for them when its own server address is local.
- **Without the secret, multiplayer is off.** If `MP_TICKET_SECRET` or the
  `ROOMS` binding is missing, every multiplayer route answers 503
  `multiplayer_off`; the rest of the API is unaffected.
- **Important game actions stay server-checked.** MP1 adds no game actions. The
  existing server checks (saves, progression, quests, rewards, upgrades) are
  untouched.

**Not covered yet:** a ticket's 60 s window means a leaked ticket could be used
once within that minute for that player; the long-lived account token itself is
as before (stored in the browser profile).

---

## 6. Cloudflare deployment requirements

### Durable Object limits (to verify)

`developers.cloudflare.com` couldn't be reached from this environment, so these
are **from my knowledge, not checked against current documentation**. Please
confirm them before relying on them:

| Limit | Value as I understand it | Effect on MP1 |
|---|---|---|
| Plans | Durable Objects on the Free plan need SQLite-backed classes | The migration uses `new_sqlite_classes` |
| Threading | One thread per object; requests and messages handled one at a time | 8 players × 20 msg/s worst case is 160 messages/s per room, low |
| CPU | 30 s of CPU per request/event by default | Each message takes well under a millisecond here |
| Memory | 128 MB per isolate, shared by objects in it | A room holds 8 small attachments and a member list |
| WebSocket messages | Each incoming message counts as a request (billed at a reduced ratio); hibernated time isn't billed as duration | The 5 s heartbeat and the 2.5 s alarm are what keep a room awake; see limitations |
| Storage | Per-object SQLite storage, in GB | MP1 stores a few KB per room |

### To deploy

**What you need:** the Cloudflare account the game already deploys to, and either
the GitHub repository secrets CI uses (`CLOUDFLARE_API_TOKEN`,
`CLOUDFLARE_ACCOUNT_ID`) or `wrangler` logged in on your own computer
(`npx wrangler login`). Nothing new to sign up for: Durable Objects come with
Workers, and the room class is SQLite-backed, which the Free plan allows.

**Step 1: give the server its ticket secret (once).** This is the key that
signs join tickets. Only the server ever has it; it never goes in the game or
the repository. Make a random one:

```bash
openssl rand -hex 32
```

Then store it on the Worker, from `last-light/server` (it asks you to paste the
value):

```bash
npx wrangler secret put MP_TICKET_SECRET
```

Or in the Cloudflare dashboard: Workers & Pages → `last-light-api` → Settings
→ Variables and Secrets → Add → type *Secret*, name `MP_TICKET_SECRET`.
Keep a copy somewhere safe; changing it later only cancels tickets less than a
minute old.

**Step 2: deploy the server.** Either:

- **Merge the branch into `main`.** CI's *Deploy to Cloudflare* job runs
  `wrangler deploy` when the Cloudflare secrets are set, exactly as for earlier
  phases. Nothing in the workflow needs changing.
- **Or deploy by hand**, from `last-light/server`:

  ```bash
  npx wrangler deploy
  ```

On this first deploy, Cloudflare creates the `GameRoom` Durable Object class
(the `mp1-rooms` migration in `wrangler.toml`). The output should list
`env.ROOMS (GameRoom) Durable Object` among the bindings.

**Order doesn't matter:** deployed without the secret, everything else works as
before and the multiplayer routes answer `503 multiplayer_off` until it's set.
Setting the secret takes effect immediately, with no redeploy.

**Step 3: check it's on.** With your Worker's address (the one in the
`LAST_LIGHT_API_URL` repository variable the game build uses):

```bash
curl -s -X POST https://<worker host>/api/mp/ticket
```

`{"error":"unauthorized"}` (401) means multiplayer is on: it wants an account
token. `{"error":"multiplayer_off"}` (503) means the secret isn't set.

**Step 4: play.** Open the deployed game with `?mp=1&room=new` added to its
address (for example `https://<your game site>/?mp=1&room=new`). After a moment
the notice "Room ABC234: 1 of 8 here" appears and the address changes to
`...&room=ABC234`. Send that address to up to seven others; when they open it
you each see "... joined". The game must be built with the server address set
(the `LAST_LIGHT_API_URL` variable), as it is for cloud saves; without it you see
"Multiplayer needs the island server" and play alone.

**Step 5 (optional): measure the real thing.** From `last-light/server` on any
computer with Node 22:

```bash
node scripts/mp-load-test.mjs --url https://<worker host> --deployed --out deployed.json
```

It runs the same scenarios as the local tests (1/2/4/8 players, refusals, full
room, reconnects, rates, bandwidth) against Cloudflare, and writes connect times
and round trips to `deployed.json`. Add `--secret <MP_TICKET_SECRET>` to include
the expired-ticket check; without it that one check is skipped. Note that it
registers about 40 test players through `/api/players`, so they appear as rows
in the `players` table. Run it from where your players are to get realistic
round trips.

**Undo:** to switch multiplayer off without a redeploy, delete the
`MP_TICKET_SECRET` secret (`npx wrangler secret delete MP_TICKET_SECRET`).

---

## 7. Turso integration

- **Read:** only `POST /api/mp/ticket`, through the existing `auth()`, to turn the
  bearer token into the account's id and name.
- **Written:** nothing. No movement, presence, pings or other transient traffic
  goes to Turso.
- **Room state** (members, seat grace, used nonces) lives in the room's own
  Durable Object storage and is deleted when the room empties.
- **Recovery:** if a room object restarts or is evicted, its members and their
  away/back state come back from its storage, and each socket's identity from
  its attachment; clients that lost their socket reconnect with a fresh ticket
  within their 60 s grace. A room is not meant to outlive its players: after
  120 s empty it is removed, and its code stops working.
- **Persistent game data** (saves, progress) stays where it is: each player's own
  cloud save. Shared world persistence is a later phase's decision.

---

## 8. Test results

**Everything here ran locally**: the room server in Cloudflare's runtime
(`workerd`, through `wrangler dev --local`) on this machine, clients on the same
machine. **No deployed Cloudflare test was run** (no credentials here), so no
result below is a deployed result. Browser runs used a software renderer, not a
GPU.

### Server unit tests (`npm test`)

49/49 pass: the 42 existing tests and 7 new ones (tickets, validation, rate
limit, version negotiation, the ticket endpoint, the routes).

### Room server integration (`scripts/mp-load-test.mjs`, Node clients)

**26/26** with normal timings, plus **4/4** with short timings (a second local
server with 3-4 s timeouts, so the timeout paths can be watched in seconds).

| Area | Scenario | Result |
|---|---|---|
| Connections | 1, 2, 4 and **8** players in one room: all welcomed, all hear each other's joins, 40 pings each answered | Pass (8/8 welcomed, 320/320 pongs) |
| Auth | Forged signature, expired ticket, ticket for another room, garbage ticket | Refused, close 4401 |
| Auth | The same ticket used twice | Refused (`ticket_used`) |
| Auth | A message before authenticating; protocol v99 | Refused, socket closed |
| Rooms | Malformed room code; a well-formed code with no room; making a room without a ticket | 400 / `no_such_room` (4404) / 401 |
| Full room | A 9th player | Refused (`room_full`, 4403) |
| Duplicate join | The same player from a second connection | New one seated, old one closed 4409, still 8 members |
| Race | 12 players authenticate at the same instant for 8 seats | 8 seated, 4 refused, room has 8 |
| Socket cap | 30 sockets opened without authenticating | The 25th is refused |
| Reconnect | Disconnect, then rejoin | Seen as `away`, then `back`, same seat |
| Refresh | The same player reconnects while the old socket is still open | Takes the seat, old socket closed 4409 |
| Interruption | Abnormal close (no goodbye), then rejoin | `away`, then back in |
| Malformed | Non-JSON, unknown type, wrong field type, unknown field | Each refused with its own error |
| Size | A 3 KB message | Refused (`too_large`) |
| Abuse | 5 bad messages | Socket closed (4400) |
| Rate | 200 pings at once | 39 answered, the rest `rate_limited`, then closed (4429) |
| Throughput | 8 players × 15 messages/s for 10 s | 1,200/1,200 answered, none limited |
| Timeouts (short) | A socket that never authenticates | Closed (4401) |
| Timeouts (short) | A player who goes silent | Closed (4408), shown `away`, seat removed after the grace (`leave`) |
| Timeouts (short) | `leave` | Clean close (1000) |
| Timeouts (short) | The last player leaves | Room removed (its code answers `no_such_room`) |

### Godot client (`tools/net_test.gd`, real `NetClient`s in the engine)

**10/10** with multiplayer on, and **10/10** in a run without `--mp`:

| Check | Result |
|---|---|
| Host | Room made and joined in 200-209 ms; valid code; 1 member |
| Join | Second player joins (code typed in lower case); both see 2; `join` presence |
| Ping / status | Round trips measured; `status` answered |
| Drop | Socket dropped without goodbye: other sees `away`; it reconnects with a fresh ticket; other sees `back` |
| Replace | Same player joins again: new one in, old one closed `replaced`, no reconnect loop |
| Bad codes | Malformed code refused before any request; unknown room refused by the server, no retries |
| Eight | 8 players in the room; a 9th refused `room_full` |
| Leave | Seat given up; others see `leave` |
| Panel | Every field present; shown only when asked for; allowed only in a debug build |
| Game | With `--mp=1` the real game joins a room, shows the notice and the panel. **Without it, the game creates no connection (single player)** |

### Two players in real browsers (`perf/run_mp_test.cjs`, Web export, WebGL 2)

Each player in a separate browser, as two people on two computers. Run on both
the **release** export (what players get) and a **debug** export. **Every step
passed on both:**

| Step | Release | Debug |
|---|---|---|
| A makes a room; the code is written into A's address (`room=CODE`) | Pass | Pass |
| B joins with the code; A sees B join (2 of 8) | Pass | Pass |
| **A's frames stopped for 30 s** (as a browser does to a hidden tab): A keeps its seat, nobody sees it leave | Pass | Pass |
| **B refreshes the page**: B is back in the same room (A sees `away`, then `back`) | Pass (20.1 s, mostly the page loading) | Pass (22.1 s) |
| **B's connection cut for 30 s**: A sees B `away` | Pass (after 21.4 s) | Pass (20.9 s) |
| B's connection restored: B rejoins by itself; A sees `back` | Pass (6.5 s) | Pass (6.8 s) |
| B closes the page: A sees B `away` | Pass | Pass |
| A never had to reconnect | Pass (0) | Pass (0) |
| Network panel with `?netdebug=1` | **Not shown** (release build) | Shown |

Console errors in both: the expected 404 for the optional `wasm-gz.js`, and a
500 from `/api/players` (the local server has no Turso database, so the
existing registration fails; the game shows "Offline" for that as before and
multiplayer is unaffected because local runs use dev tickets).

**What this test found and what was fixed:**

1. **A heartbeat that depended on frames.** In the first run player A was
   dropped and reconnected four times though nothing happened to it: while B
   loaded, A's frames stalled for over 20 s. A real player would hit the same
   thing by switching tabs, since browsers stop drawing a hidden tab. Fixed: on
   the web a one-second browser timer services the connection whenever frames
   stop.
2. **A heartbeat that ran slow on slow frames.** At about one frame a second, A
   still timed out: the engine caps a frame's delta, so the heartbeat, counted
   from deltas, fell behind. Fixed: the connection is timed by the real clock.
3. **Refreshes on a slow machine.** A refresh took 72-87 s on this software
   renderer when two pages shared it, longer than the first 30 s seat grace.
   The grace is now 60 s. (With a browser each, a refresh takes about 20 s.)
4. **The test itself:** Playwright's offline mode doesn't cut an already open
   WebSocket, so the first outage step tested nothing. The test now cuts the
   page's socket traffic for 30 s.

### Single player and regression

| Test | Result |
|---|---|
| Smoke test, default (single player) | 396/396 |
| Smoke test with `--mp=1` and no server (falls back to single player with a notice) | 396/396 |
| 16C dialogue test / 16A story test (they start the whole game) | 13/13 / 11/11 |
| Single-player browser test on the release export (16C's conversation test) | Passed (loaded in 13.2 s) |
| `wrangler deploy --dry-run` with the new Durable Object | Passes |


---

## 9. Latency and bandwidth

All local (same machine, loopback), so these show the room server's own cost
and the protocol's size, **not real internet latency**. Server figures are for
the whole local `workerd` process (with wrangler around it), not a Cloudflare
per-object figure. CPU ticks are 1/100 s.

### Connection and round trip (Node clients, `connections_N`)

| Players | Connect + join, p50 (max) | Round trip p50 / p95 / max | Server memory before → during |
|---|---|---|---|
| 1 | 19.8 ms | 1.75 / 2.52 / 4.90 ms | 273.9 → 274.5 MB |
| 2 | 8.4 ms (9.1) | 1.70 / 2.64 / 3.91 ms | 274.8 → 276.1 MB |
| 4 | 9.4 ms (11.7) | 1.91 / 3.24 / 5.54 ms | 276.6 → 280.5 MB |
| **8** | **9.6 ms (11.4)** | **2.00 / 4.27 / 6.64 ms** | 281.3 → 292.6 MB |

Connect + join covers opening the socket, sending the ticket, its check and the
`welcome`. The first connection includes the local runtime starting the object.

**In the Godot client** the measured round trip is about 7 ms, because replies
are only read once per frame (`_process`). In the browser runs it showed about
1,100 ms, because the software renderer drew about one frame a second: that is
frame time, not network time. With a GPU at 60 fps the frame adds up to 17 ms.

### Bandwidth and rate

| Load | Per player up / down | Server |
|---|---|---|
| **Idle: 8 players, heartbeat only**, 30 s | **7.3 / 10.5 bytes/s** | 11 ticks in 30 s (~0.4 % of a core) |
| **Busy: 8 players × 15 messages/s**, 10.5 s | **698 / 969 bytes/s** | 114.2 messages/s in and out; 95 ticks (~9 % of a core, ~0.8 ms per message including the runtime) |

One heartbeat is about 36 bytes up and 52 down (ping and pong as JSON). A room of
8 players idling costs about 140 bytes/s in total.

### Room memory

Measured as the whole local process: about +11 MB from 1 to 8 players, and +17 MB
under the busy load. In the room object itself the state is small: 8 member
entries and 8 socket attachments of under 200 bytes each, plus used ticket
nonces (one per join, dropped after 60 s).

**Not measured:** any of this on Cloudflare's network (real latency by region,
cold starts, the objects' real CPU and memory accounting, billing). Section 6
has the command to measure it after deploying.


---

## 10. Known limitations and next steps

### Limitations

- **Not deployed or tested on Cloudflare.** All results are local (section 8).
  The Durable Object limits in section 6 are unverified.
- **No shared world yet.** Players in a room see who is there; positions,
  building, combat and enemies are not shared (MP2 and later). Each player plays
  their own island and save as before.
- **Room codes are invitations.** Anyone with an account and the code can join;
  there are no private rooms, kicking or host controls yet.
- **No lobby UI.** A room is made or joined through the address
  (`?mp=1&room=new` or `?mp=1&room=CODE`). There is no in-game menu for it yet.
- **Rate buckets live in memory.** After the room object is evicted, a
  socket's bucket starts full again.
- **The room's alarm runs every 2.5 s while anyone is in it** (to time out silent
  sockets and seats). That keeps the object awake, so hibernation only saves
  cost when a room is empty. Cloudflare's automatic ping/pong replies could
  replace part of this later.
- **Close frames after a server-side close** weren't always delivered to the
  client in local `workerd` (seen on sockets that never authenticated). The room
  sends `bye` before every close and both clients treat `bye` as the close, so
  nothing depends on the close frame.
- **Background tabs:** the connection is kept by a once-a-second browser timer.
  Browsers can slow timers further in tabs hidden for a long time. This was
  tested by stopping frames for 30 s, not by leaving a real tab hidden for
  several minutes.
- **Godot's round trip includes up to a frame** (replies are read once per
  frame).
- **Dev tickets** (`?mpdev=1`) exist for local testing only and are refused
  unless the server is on localhost with `MP_DEV_TICKETS=1`.

### Recommended next steps

1. **Deploy and measure:** set `MP_TICKET_SECRET`, deploy, run
   `mp-load-test.mjs --deployed` from two or three regions, and confirm the
   Durable Object limits against the current documentation.
2. **MP2, player synchronization:** add `move`/`state` message types (rate
   limited per type), relay them through the room to the other members, and
   interpolate other players' characters on the client. Use the existing
   `ack` for messages that need confirming.
3. **Decide the authority model for the shared world** before shared building
   or combat: host-authoritative with server checks (no new servers) or a
   headless Godot simulation server per room (section 2).
4. **A small lobby:** make/join a room from the title screen, show the code
   with a copy button, and list who is in the room.
5. **Cut idle cost:** replace the 2.5 s alarm with Cloudflare's automatic
   ping/pong replies plus a longer sweep, so idle rooms can hibernate.

