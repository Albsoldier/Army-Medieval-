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
| Seat kept after a drop | 30 s |
| Empty room removed after | 120 s |
| Ticket lifetime | 60 s, single use per room |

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

1. Set the ticket secret (at least 32 random characters):
   ```bash
   cd last-light/server && npx wrangler secret put MP_TICKET_SECRET
   ```
2. Deploy (CI does this on `main` when the Cloudflare secrets are set). The
   `mp1-rooms` migration creates the `GameRoom` class on first deploy:
   ```bash
   npx wrangler deploy
   ```
3. Run the same tests against the deployment (registers real test players
   through `/api/players`):
   ```bash
   node scripts/mp-load-test.mjs --url https://<your worker host> --deployed --out deployed.json
   ```
4. Play: open the game with `?mp=1&room=new`; share the address (it contains
   `room=CODE`) with up to seven others.

If step 1 is skipped, the deploy still succeeds and multiplayer answers
`multiplayer_off`; nothing else changes. `wrangler deploy --dry-run` with the
new binding passes here (bundle 207.6 KiB, 45.6 KiB gzip).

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
  within their 30 s grace. A room is not meant to outlive its players: after
  120 s empty it is removed, and its code stops working.
- **Persistent game data** (saves, progress) stays where it is: each player's own
  cloud save. Shared world persistence is a later phase's decision.

---

## 8. Test results

RESULTS_PLACEHOLDER

---

## 9. Latency and bandwidth

MEASURE_PLACEHOLDER

---

## 10. Known limitations and next steps

LIMITS_PLACEHOLDER
