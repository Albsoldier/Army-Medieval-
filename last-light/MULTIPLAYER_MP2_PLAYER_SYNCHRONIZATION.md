# MP2: Player Synchronization

Branch `claude/multiplayer-mp2-player-sync`, from `main` at `dd731c4` (the merge
of MP1, PR #90).

Players in the same room now see one another:
- **Movement:** each other player moves, turns and switches between the idle,
  walk and run clips, with their name above them.
- **Look and gear:** they have their own look (hood, skin, outfit, backpack)
  and their own gear (which spear, sword, armour and shield), on their own horse
  or at the helm of their own raft or galley.
- **Joining and leaving:** they appear when they join (or when you join and
  they're already there) and disappear when they leave or lose their connection.

**One shared settlement per room: the host's** (the player who made the room).
- **Seeing it:** everyone sees and walks in the host's buildings.
- **Changing it:** guests can build and take down there; the host's game checks
  and does it, and everyone sees the change.
- **Guests' own settlements** are set aside, not lost. They are what the
  guest's game keeps saving, and they come back when the guest leaves the room.
- **The room checks the island's outline:** nobody can be shown walking on the
  open sea.

**Still not shared:** combat, enemies, trading, settlers and soldiers, chests'
contents, building improvements, and each player's own progress and inventory.
That's MP3 and later.

**Single player is unchanged**: nothing new happens without `?mp=1`.

**Not deployed.** The live Worker still runs MP1 and refuses movement messages
(checked; section 10). MP2 was tested against a local room server, plus the
deployed Worker for everything MP1 already provides. Deploying is the merge's
CI job, as for MP1.

---

## 1. MP1 integration audit

| Part | What MP1 provides (inspected) | MP2 use |
|---|---|---|
| Merged commit | `dd731c4` merges PR #90 into `main` | Branch base |
| Worker | `server/src/index.js` sends `/api/mp/*` to `mp_routes.js` (rooms, sockets) and `app.js` (`POST /api/mp/ticket`) | Unchanged |
| Room | `GameRoom` Durable Object (`server/src/room.js`), binding `ROOMS`, hibernating WebSockets, attachments per socket, members in storage, a 2.5 s sweep alarm, seating serialized | Extended: seat numbers, `mv` → `pm` relay, snapshot in the welcome |
| Tickets | HMAC-signed by the Worker after `auth()` checks the account token; the room trusts only the ticket's `pid` | Unchanged; identity for movement comes from the socket's attachment |
| Identity / membership | `members[pid] = {name, joined, away}`; one socket per `pid`; presence `join`/`away`/`back`/`leave`/`replaced` | Members get a small seat number `n` (1-8), kept while the seat is kept |
| Protocol | v1 JSON `{v, t, ...}`, validated by `parseMessage` (types, fields, size 2 KB, rate 20/s burst 40) | `mv` added (additive: an MP1 client never sends it) |
| Client | `net_client.gd`: tickets, socket, heartbeat, reconnect (timer-driven when frames stop), stats, signals | Extended: `send_move`, `pm` → `player_moved`, server-clock estimate, `states_received` |
| Debug panel | `hud_netdebug.gd`, `?netdebug=1`, debug builds only | Extended with the sync lines |
| Movement | `player.gd`: `pos` (Vector2, game pixels; 16 px = 1 m), `facing`, `move()` 95 px/s (×1.5 sprint, ×1.9 on horseback), `sail()`, `tick_visuals()` places the body (`ground_point()`, floors indoors) and plays `idle`/`run` (`walk` while blocking) | Not changed for your own survivor. A remote mode draws others |
| Animation | `CharacterModel` clips `idle`, `walk`, `run` (and combat clips) | The same clips, by name |
| World | One island for everyone (`WORLD_SEED`, 1024 m a side) | Positions mean the same place for everyone |
| MP1 tests | Report: 26/26 local room tests, 10/10 Godot, two browsers; the account path never run for real | Re-run (section 10); the account path now passes against the deployed Worker |

---

## 2. Architecture and authority decisions

### The decision: client-authoritative movement, checked and relayed by the room

Each player's own game decides where that player is, exactly as in single
player. It sends its position a few times a second; the room checks it and
passes it on to the others with the sender's seat number. Nobody else's game
can move you, and the room can refuse what isn't plausible.

**Why, given what exists:**

- **The simulation is GDScript in each browser.** Movement depends on that
  player's own world state (their buildings and floors, their boat, their
  horse, collisions). A server that decided movement would need all of that.
- **A Durable Object isn't a Godot server.** It runs JavaScript, handles one
  message at a time, and is billed while awake. It can check numbers and relay
  them cheaply (section 9), but it can't run Last Light's movement without
  rewriting it in JavaScript.
- **A separate authoritative server** (headless Godot per room) is possible
  later, but it would need hosting outside Cloudflare Workers (a VM or container
  service), a deployment pipeline, per-room process management, and costs that
  scale with rooms open rather than messages. It isn't needed for co-op
  movement, which MP2 is.
- **Co-op, not competitive.** A cheat could only lie about their own
  position, within limits, to friends who invited them.

**Trade-offs accepted:**

| | Client-authoritative + relay (chosen) | Authoritative simulation server |
|---|---|---|
| Your own movement | Instant, unchanged | Needs prediction and correction |
| Cheating | Can't move others; own position limited by bounds, speed and rate checks | Can't lie about position |
| Infrastructure | The existing Worker and room, no new service | A new server per room outside Workers |
| Cost | Per message (about 11 messages/s per moving player) | Per running server |
| Consistency | Others see what each game says, about 130-400 ms behind | One truth for everyone |

### What runs where

```
Your game (browser)                    GameRoom (Durable Object)                 Their game
player.gd (unchanged) ─position─▶ remote_players.gd ─mv─▶ validateMove ──pm(n)──▶ remote_players.gd
 moves you, no delay              12 Hz max, only on change   bounds, speed, rate,     buffer → interpolate
                                                              order; keeps last state  → player.gd (remote mode)
                                                              in the socket attachment
```

No movement goes to Turso or the room's storage. The last accepted state of
each player lives in their socket's attachment, so a newcomer can be told where
everyone is even after the room was evicted from memory between messages.

### The shared settlement: the host's game in charge

Each player's save holds their own settlement. For a room to share one, its
**host** (the player who made the room) has the only copy that counts:

- **The host's game** keeps building exactly as in single player. It sends its
  buildings to the room whenever they change. It's the only one that may, and
  the room keeps the latest copy for newcomers and for while the host is away.
- **A guest's game** shows that settlement in place of the guest's own:
  - the guest's own buildings, where they wake and their settlers are set
    aside, not deleted;
  - saving while in the room still writes the guest's own settlement;
  - leaving the room brings it back.
- **A guest building or taking something down** sends a request. The host's
  game checks the tile in its world, does it or says why not, and everyone sees
  the result in the next snapshot. The guest pays (or gets the refund) in their
  own game, as with everything in their inventory.

This uses the same server as movement (the room only checks and relays),
adds no simulation server, and keeps every player's save their own.

---

## 3. Files created and modified

| File | | Change |
|---|---|---|
| `server/src/mp.js` | changed (+55) | `mv` message type, a `vec3` field type, `validateMove()` and its limits |
| `server/src/room.js` | changed (+75) | Seat numbers; `onMove` (check, keep, relay as `pm`, serialized once); `states` and `you.n` in the welcome; seat number in presence |
| `server/test/mp.test.js` | changed (+42) | Movement message shape; validation rules |
| `server/scripts/mp-load-test.mjs` | changed (+159) | Movement with 2/4/8 players, snapshot, validation over the wire, flood |
| `game/scripts/remote_players.gd` | **new** (397) | Sending your movement; spawning, interpolating, animating and removing the others |
| `game/scripts/net_client.gd` | changed (+71) | `send_move`, `pm`, server-clock estimate, `states_received`, movement turned off against an older server |
| `game/scripts/player.gd` | changed (+34) | A remote mode (off by default): no lights, stands at a given point, plays a given clip |
| `game/scripts/main.gd` | changed (+12) | Creates the remote players with the connection (only with `?mp=1`) |
| `game/scripts/hud_netdebug.gd` | changed (+13) | Sync lines |
| `game/tools/sync_test.gd`, `sync_fake.gd` | **new** | Godot test: interpolation under jitter; looks, horses and boats; real rooms of 2, 4 and 8; events |
| `perf/run_mp_sync_test.cjs` | **new** | N players in N browsers |
| `server/src/island_mask.js` | **new** (generated) | The island's outline: 256 × 256 squares of 4 m (open sea, shallows, land), 22 KB |
| `game/tools/export_island_mask.gd` | **new** | Makes `island_mask.js` from the game's own world generation |
| `game/scripts/shared_world.gd` | **new** | The shared settlement: the host sends it when it changes; guests show it and send build requests |
| `game/tools/shared_test.gd` | **new** | Godot test: the game as host and as guest |

The fixes after review also touched `mp.js` (looks, world chunks, build requests,
the island check), `room.js` (their handling), `net_client.gd` (their signals),
`remote_players.gd` (looks, horses, boats) and `main.gd` (showing the host's
settlement, setting the guest's own aside, saving it, guest building).

Not changed: movement, combat, AI, world generation, the save format, Turso,
authentication, ticket signing, the deployment workflow. Building is unchanged
for single player and for the host; a guest's build goes through the host.

---

## 4. Player synchronization protocol

Additive to protocol v1 (an MP1 client never sends `mv`; an MP1 server answers
it with `unknown_type`, and the MP2 client then stops sending movement and keeps
the connection).

### Client → room: `mv`

```json
{"v":1,"t":"mv","p":[512.34,3.1,480.02],"y":1.571,"s":2,"f":258,"q":118}
```

| Field | Meaning | Checked |
|---|---|---|
| `p` | Position in metres: x and z from the island's corner, y height | Three finite numbers; x, z in −64…1088; y in −30…300 |
| `y` | Facing (radians) | Finite, \|y\| ≤ 7 (normalised to −π…π) |
| `s` | 0 idle, 1 walk, 2 run | Integer 0-2 |
| `f` | Flags: 1 sprint, 2 riding, 4 on a boat, 8 jump (teleport), 16 dead, 32 torch, 64 armour, 128 indoors; bits 8-10 what's held (0 hands, 1 spear, 2 axe, 3 pickaxe, 4 sword) | Integer 0…2047 |
| `q` | Sequence, from 1 for each connection | Integer, higher than the last accepted |

There is **no player id field**: any extra field (`n`, `pid`, `id2`, …) is
refused as `unknown_field`. A typical message is about 65 bytes.

### Room → others: `pm`

```json
{"v":1,"t":"pm","n":3,"p":[512.34,3.1,480.02],"y":1.571,"s":2,"f":258,"q":118,"st":1796973262118}
```

`n` is the sender's seat number, set by the room from the authenticated socket.
`st` is the room's clock when it accepted the move (for interpolation). Positions
are kept to the centimetre, facing to a thousandth of a radian. About 85 bytes.

### Joining and presence

- `welcome` now includes `you.n` (your seat), `n` on every member, `states`
  (everyone else's last accepted movement, `pm`-shaped), and `st`.
- `presence` events carry `who.n`, so a client removes the right character on
  `away` or `leave`.
- On (re)joining, a client sends its position at once (flagged as a jump), so
  the others see it immediately, even if it then stands still.

### Looks: `lk` → `pl`

Sent on joining and whenever it changes (checked once a second), never with
movement:

```json
{"v":1,"t":"lk","a":[1,2,0,1],"g":[2,1,1,0],"h":3}
```

- `a`: hood (0/1), skin (0-7), outfit (0-7), backpack (0/1).
- `g`: spear, sword, armour and shield tiers (−1 for none, up to 9).
- `h`: the horse's coat (0-15).

The room checks the ranges, keeps the look in the sender's socket attachment,
passes it on as `pl` with the sender's seat, and puts everyone's in the
welcome (`looks`). Which raft or galley someone is on travels in the movement
flags (bit 11: the galley).

### The shared settlement: `wd`, `bq`, `ba`

| Message | From → to | Content | Checked by the room |
|---|---|---|---|
| `wd` | Host → everyone | Chunk `i` of `of` of snapshot `s`: the host's buildings as the save stores them (`structures`, `facings`, `upgrades`), as JSON text | Only the host may send (else `not_host`); up to 16 KB a chunk, 48 chunks; the latest complete snapshot kept in the room's storage and sent to anyone who joins |
| `bq` | Guest → host | Build (`o` "b": kind `k`, tile `c`, facing `f`) or take down (`o` "d": tile `c`), request id `r` | Shape and ranges; the guest's seat added by the room; if the host isn't connected, the room answers `host_away` itself |
| `ba` | Host → that guest | `r`, `ok`, and why not (`w`) | Only the host may send; delivered only to the guest with seat `to` |

The host's game checks for changes to its buildings once a second and sends a
new snapshot only when something changed (built, taken down, damaged,
improved). A settlement of 400 walls is about 9.6 KB, one chunk.

### Refusals

A refused move is not relayed and doesn't count towards the socket's
bad-message limit. The sender gets `error bad_move` with the reason
(`out_of_bounds`, `bad_rotation`, `bad_state`, `bad_flags`, `stale`,
`too_often`, `too_fast`, `teleport_too_often`, `in_the_sea`), at most once a
second.

---

## 5. Position and rotation update rates

| | Value | Why |
|---|---|---|
| Send rate while moving | Up to **12 a second** (measured 10.8-11.2 in tests) | In the 10-20 Hz target; under the room's 20 messages/s limit with heartbeats |
| While standing still | **Nothing** after the last change | "Changed" means moved more than 2 cm, turned more than about 1°, or a new state or flags |
| On joining or reconnecting | One update at once | So others see you without waiting |
| Room's relay limit | At most one update every 40 ms per player (25/s), within the 20/s overall rate | Floods are cut off (tested: 120 at once, 2 relayed, socket closed) |
| Jumps | At most one every 2 s | Respawn, boarding, loading a save |

Position and facing travel together in each update; there's no separate rotation
message.

---

## 6. Interpolation implementation

`remote_players.gd` keeps a buffer of each other player's updates, stamped with
the room's clock (`st`). Each frame it draws them `delay_ms` behind the room's
clock (your game estimates that clock from the heartbeat's round trips, using
the quickest ones):

1. **Between two updates:** position interpolated linearly, facing by the
   shortest angle (`lerp_angle`), clip from the nearer update.
2. **Past the newest update** (late updates): carries on in the same direction
   at the same speed for up to 250 ms, then waits where that left it.
3. **A jump** (the jump flag, or more than 12 m between updates) is not walked:
   the character appears at the new place when its time comes.
4. **After standing still** (more than 300 ms between updates), the old place is
   held until just before the new update, so the character doesn't drift across
   the gap.
5. **Late, out-of-order updates** (older than the newest one) are dropped.
6. **The delay adapts:** an update's interval (83 ms) + 20 ms + how late updates
   arrive + twice how unevenly, between 130 ms and 400 ms, changing by at most
   60 ms a second so the drawn time never jumps. On a good connection it sits at
   130 ms; under heavy jitter it rises (321 ms in the jitter test).

Your own survivor is never delayed, predicted or corrected: it moves exactly as
in single player. Others' characters are drawn with player.gd in remote mode;
your own uses the same script with the mode off.

**Measured (Godot test, no network, a stand-in clock):** a player walking at
6 m/s, 12 updates/s, 10 % lost, 17 of 96 out of order, arrival jitter 25-230 ms:

| | Result |
|---|---|
| Distance from the true path | p50 0.135 m, p95 0.203 m, max 0.254 m |
| Largest movement in one frame | 0.161 m (a frame's walk is 0.100 m; no visible jumps) |
| Largest turn in one frame | 0.029 rad |
| Teleport of 200 m | Drawn at no point in between |
| Stopping | Exactly where they stopped, idle |
| Out-of-order updates | All 17 ignored |

Most of the remaining error is the room's timestamp: it marks when an update
arrived, not when it was sent, so the sender's own network jitter shows up as
position error.

---

## 7. Animation synchronization

| Your survivor (player.gd, unchanged) | Sent as `s` | Others see (same clip names) |
|---|---|---|
| Standing | 0 | `idle` |
| Moving while blocking (the slow guard walk) | 1 | `walk` |
| Moving (running; Shift sprints faster) | 2 (+ sprint flag) | `run` |
| Dead | flag 16 | Clips stop |

The clips are the existing `CharacterModel` clips, played by `player.gd`'s own
`tick_visuals()` in remote mode, which already blends between them. No
animation assets changed; no combat clips are sent.

---

## 8. Security validation

| Check | Where | Result |
|---|---|---|
| Authenticated identity | Room: only sockets that passed the ticket check can send `mv` | `move_before_auth_refused` |
| Impersonation | No id field in `mv`; any extra field refused; the room adds the sender's seat from the socket's attachment | `impersonation_field_refused`; `teleport_relayed_with_server_seat` |
| Room membership | A socket belongs to one room object; relays reach only authenticated sockets of that room | By construction |
| Position, rotation, state, flags | `validateMove`: bounds, finite numbers, ranges | Unit tests; `out_of_bounds_refused`, `bad_state_refused`, `nan_position_refused` |
| Speed / displacement | ≤ 25 m/s horizontally + 1.5 m slack (the fastest real movement is 16.9 m/s: a sprint on horseback); jumps only with the flag, one per 2 s | `too_fast_refused`; unit tests |
| Order | Sequence must increase | `stale_sequence_refused` |
| Frequency | ≤ 25 moves/s relayed; 20 messages/s overall (MP1), then closed | `move_flood_limited_then_closed` |
| Size | 2 KB per message (MP1) | MP1 tests |
| Malformed | `parseMessage` (MP1) plus `vec3` | Unit tests |
| Overwriting others | Each player's state lives in their own socket's attachment; nothing a client sends names another player | By construction |

| On the open sea without a boat | The island's outline (`island_mask.js`, made from the game's own world generation): a position whose 4 m square and the eight round it are all open sea is refused unless the boat flag is set | `open_sea_on_foot_refused`; `open_sea_in_a_boat_relayed`; unit tests |
| Looks | `validateLook`: four appearance values and four tiers in range, coat 0-15 | `bad_look_refused`; unit tests |
| The shared settlement | Only the host sends it and answers requests (`not_host` otherwise); answers reach only the asking guest; the guest's seat on a request is the room's | `guest_cannot_send_world`, `guest_cannot_answer`, `build_answer_to_that_guest_only` |
| Building in the host's settlement | The host's game checks the tile in its own world (free, room space, water for a dock, limits on torch posts and beacons); the guest's own game checks the guest's resources and unlocks and pays; a refusal refunds | Godot `shared_test` |

**What isn't checked:**
- **Walls:** the room doesn't know where the buildings are, so a modified
  game could still be shown walking through a wall, at walking speed.
- **Shallow water:** it's allowed on foot, because it freezes in winter.
- **A guest's resources** are checked by the guest's own game, as all of a
  player's inventory is today; a modified game could build without paying.

---

## 9. Performance measurements

Three sources, kept apart:

- **Room server, local:** Cloudflare's runtime (`workerd` via `wrangler dev`) on
  this machine, Node clients (`mp-load-test.mjs`). This measures the room's own
  cost and the protocol's size, not internet latency.
- **Godot clients, local:** the real `NetClient` + `remote_players.gd` in the
  engine (`sync_test.gd`).
- **The deployed Worker:** MP1 behaviour only (connections and round trips over
  the real internet), because MP2 isn't deployed.

### Messages and bandwidth (8 players all moving)

| | 2 players | 4 players | **8 players** |
|---|---|---|---|
| Moves sent per player (Godot client) | 11.1/s | 10.8/s | **10.9/s** |
| Moves received per player (Godot) | 11.2/s | 32.8/s | **76.0/s** |
| Upload per player (Godot, incl. heartbeat) | 770 B/s | 751 B/s | **757 B/s** |
| Download per player (Godot) | 1.0 KB/s | 3.0 KB/s | **7.1 KB/s** |
| Room: messages in / out (Node clients, 12/s each) | 22.8 / 22.8 | 45.6 / 136.8 | **91.2 / 638.4 per s** |
| Room: bytes in / out (Node clients) | 2.4 / 2.1 KB/s | 4.8 / 13.0 KB/s | **9.6 / 60.2 KB/s** |

A whole 8-player room moving all the time is about **6 KB/s in and 57 KB/s
out** with the Godot client's rounding: under 0.5 Mbit/s. Standing still costs
nothing beyond MP1's heartbeat (about 18 bytes/s per player), because no
movement is sent while nothing changes (tested: 0 sent in 1 s of standing).

Download grows with the number of others (n−1 updates each). Upload doesn't
grow.

### Latency

| | Result |
|---|---|
| Relay time sender → room → other player, local, 2 players | p50 1.6 ms, p95 2.6 ms, max 4.9 ms |
| Same, 4 players | p50 2.5 ms, p95 5.3 ms, max 8.1 ms |
| Same, **8 players** | **p50 6.3 ms, p95 12.2 ms, max 20.7 ms** |
| **Deployed Worker** round trip (MP1 ping/pong), 2 players | p50 36 ms, p95 40 ms, max 62 ms |
| **Deployed Worker**, 4 players | p50 36 ms, p95 47 ms, max 54 ms |
| **Deployed Worker**, 8 players | **p50 57 ms, p95 72 ms, max 124 ms** |
| Deployed: joining (ticket + socket + welcome), 8 players | p50 696 ms, max 1,000 ms |

The deployed figures go through this environment's outbound proxy, which adds
some time; a player's own connection may be faster or slower. A remote player
is drawn **delay_ms behind** on top of that: 130 ms on a good connection,
rising with jitter (321 ms in the jitter test, up to 800 ms on a very slow
machine).

### Interpolation behaviour

| Condition | Error vs where they really were | Other |
|---|---|---|
| Local room, 2 players (Godot) | p50 0.03 m, p95 0.03 m | delay 130 ms |
| Local room, 4 players | p50 0.10 m, p95 0.11 m | delay 130 ms |
| Local room, 8 players (8 clients in one engine) | p50 0.19 m, p95 0.22 m | delay 130 ms |
| Jitter 25-230 ms, 10 % lost, 18 % out of order | p50 0.14 m, p95 0.20 m, max 0.25 m | largest frame step 0.16 m (walk 0.10 m); delay settled at 321 ms |
| After stopping (all room sizes) | 0.006 m worst | idle clip |

### Room resource use (local, whole `workerd` process)

| Load | CPU | Memory |
|---|---|---|
| 2 players moving, 10.5 s | 38 ticks (~3.6 % of a core) | +0.1 MB |
| 4 players | 62 ticks (~5.9 %) | no change |
| **8 players** | **123 ticks (~11.7 % of a core)**: about 0.18 ms per message sent out, runtime included | +2.2 MB |

This is the whole local process (with wrangler around it), not Cloudflare's
per-object accounting. On Cloudflare, each update is a billed request to the
room (11 a second per moving player); the relay out isn't.

### In the browser (software renderer, not a GPU)

All the browser runs used a software renderer, with up to 8 browsers sharing 4
CPU cores. Frames took 0.7-3 s each, so these runs show that the sync is
correct even when frames are very slow, not how smooth it looks on a real
machine:

- Each extra player costs one character model with no lights of its own (no
  lanterns, torch lights or glow).
- With 8 players, player 1's view had 385 draw calls against 368 with 4.


---

## 10. Tests with 2, 4 and 8 players

**Local** means a room server in Cloudflare's runtime on this machine (the
MP2 server code). **Deployed** means the live Worker, which runs MP1, so only
MP1 behaviour could be tested there.

### Server unit tests: 53/53

The 49 from MP1 plus 4 for MP2:
- the movement message's shape, including that no player id can be sent;
- validation of moves: bounds, rotation, state, flags, order, rate, speed and
  jumps;
- the island's outline: land, shallows, open sea, and the shore never refused;
- looks and build requests, and the larger limit for world chunks only.

### Room server, local: 53/53

The 26 MP1 scenarios again, plus 27 for MP2 (the 16 below, the two sea
checks and 9 for the shared settlement):

| Scenario | Result |
|---|---|
| `movement_2_players` / `_4_` / `_8_`: all walking circles at 12 Hz for 10 s | 240/240, 1,440/1,440, **6,720/6,720** relayed |
| `snapshot_for_newcomer`: joining a room where two have moved | Both positions and clips in the welcome; seats 1, 2, 3 |
| `newcomer_state_reaches_others` | Relayed with the newcomer's seat |
| `leave_names_the_seat` | The leave carries the seat number |
| `impersonation_field_refused` (`n` in a move) | `unknown_field` |
| `out_of_bounds_refused`, `too_fast_refused`, `bad_state_refused`, `stale_sequence_refused`, `nan_position_refused` | Refused with the right reason |
| `refused_moves_not_relayed` | 0 relayed |
| `teleport_relayed_with_server_seat` | Relayed; seat set by the room |
| `move_before_auth_refused` | `not_authenticated` |
| `move_flood_limited_then_closed` (120 moves at once) | 2 relayed, socket closed 4429 |
| `open_sea_on_foot_refused` / `open_sea_in_a_boat_relayed` | `in_the_sea` on foot; relayed with the boat and galley flags |
| `look_relayed`, `bad_look_refused` | Relayed with the sender's seat; out of range refused |
| `host_world_relayed` (9.6 KB, 2 chunks) | Arrives intact |
| `guest_cannot_send_world`, `guest_cannot_answer` | `not_host` |
| `newcomer_gets_host_world` | The host's world, the host's seat and everyone's looks, straight after the welcome |
| `build_request_reaches_host` | With the guest's seat, set by the room |
| `build_answer_to_that_guest_only` | Only that guest gets it |
| `host_away_answered` | The room answers `host_away` |

### Godot client, local: 24/24 (`sync_test.gd`)

| Check | Result |
|---|---|
| Interpolation under jitter, loss and reordering | Within 0.25 m of the true path; no jumps; smooth turning; run clip |
| Late updates | All 17 out-of-order updates ignored |
| Teleport of 200 m | A jump, never drawn in between |
| Stop | Idle, exactly in place |
| Look, gear and horse | Their tiers (sword 1, armour 1, shield 0), held sword, on their horse |
| A galley | Under them, with them at its helm (within 5 cm); gone when ashore |
| Disconnect | Character removed, nothing left over |
| **2, 4 and 8 players** in a real room, all moving | Everyone sees the other n−1, within 0.03 / 0.10 / 0.19 m (p50), running; after stopping idle within 0.006 m; nothing sent while still |
| Newcomer joins players standing still | Sees both, exactly in place |
| Connection drop, then reconnect | Removed for the others, then back once: same seat, no duplicate node |
| A jump | Seen at the new place |
| A move the room refuses | Not shown |
| Leave | Removed for everyone |

### The shared settlement, local: 14/14 (`shared_test.gd`, the real game)

| Check | Result |
|---|---|
| **The game as host:** its buildings reach a guest | 2 of 2 |
| A guest's build request | Built by the host's game; seen by the guest |
| On a taken tile | Refused, with why |
| A guest's take-down request | Done; the guest's view updated |
| **The game as guest:** the host's settlement shown | Yes; own wall hidden; own settler set aside |
| Saving while there | The guest's own wall and settler in the save, not the host's |
| The host's chest | Not opened |
| Building | Paid at once (wood 40 → 36); the host gets the request with the guest's seat |
| Refused | Cost back (36 → 40) |
| Taking down | Refund only once the host says it's done (40 → 42) |
| The host's next snapshot | The wall gone for the guest too |
| The host away | Refused by the room, cost back |
| Leaving the room | The guest's own wall and settler back, the host's gone |

### Browsers, local: 2, 4 and 8 players, each in their own browser

Real Web exports (debug, plus release for 2 players). Player 1 makes the room;
the others join one by one (an empty room, then an occupied one). Everyone runs
a different way (player 2 sprinting), turns, then stops; then player 2
refreshes and the last player closes their browser.

| Step | 2 (debug) | 2 (release) | 4 | **8** | 8 (screenshot run) |
|---|---|---|---|---|---|
| Room made; all joined | Pass | Pass | Pass (joins 18-23 s) | **Pass** (joins 19-62 s) | Pass |
| Everyone sees everyone | Pass | Pass | Pass (3 each) | **Pass (7 each)** | Pass |
| Player 1 sees the others move and run | Pass (34 m) | Pass (32 m) | Pass (14-29 m) | **Pass (14-30 m, run 7/7)** | Moved 7/7, **run clip 0/7: fail** |
| Stopped: idle, where they say they are | Pass (0.00 m) | Pass | Pass (0.00 m) | **Pass (0.00 m)** | Pass |
| Every pair of players agrees (within 0.5 m) | 2/2 | 2/2 | 12/12 | **56/56** | 56/56 |
| Refresh: back once, no duplicates | Pass | Pass | Pass | **Pass** | Pass |
| A closed browser is removed for the others | — | — | Pass | **Pass** | Pass |

**After the review fixes** (shared settlement, looks, mounts, island check), on
fresh exports:

| Run | Result |
|---|---|
| 2 players, debug and release | Every step passed |
| 4 players | Every step passed |
| 8 players, first run | Refresh and close passed; player 1's three movement checks failed |
| 8 players, rerun with player 1's log kept | **Every step passed:** moved 7/7 (14-27 m), run clip 7/7, idle in place (0.00 m), 56/56 views agree, refresh without duplicates, close removed |

**The 8-player failures (twice) are timing in the test machine, not
synchronization.** In both, player 1's final view of all seven was correct. The
kept log shows why the checks can fail:
- **Each page logs every 2 s of its own game time.** With 8 software-rendered
  browsers on 4 cores, player 1 logged only once every 40-60 s of real time:
  its game ran about 25 times slower than real time.
- **The test's move lasts 13 s of real time.** Whether one of player 1's lines
  lands inside that window is luck.
- **Both failing runs show the same pattern:** the first, and the screenshot
  run before the review fixes.
- **On a real machine,** each player's own computer draws their own frames.

Console errors in every browser run were only the expected ones: the 404 for
the optional `wasm-gz.js`, and a 500 from `/api/players` (the local server has
no Turso database; the game shows "Offline" for it, as before).

### Deployed Worker (live, MP1): 24/24

With real accounts through `/api/players` and `/api/mp/ticket`, so **the
account → ticket → room path now works end to end on Cloudflare** (open since
MP1):
- 1, 2, 4 and **8 players** connected, all heard each other, every heartbeat
  answered;
- every refusal, the full room, the 12-at-once race, the socket cap,
  reconnects, the rate limit;
- the expired-ticket check was skipped (it needs the secret).

A direct check confirmed the live Worker answers `mv` with `unknown_type`: it
doesn't have MP2 yet.

These runs registered about 60 test players in the `players` table.

### Single player and regression

| Test | Result |
|---|---|
| Smoke test, default (single player) | 396/396 |
| Smoke test, `--mp=1` with no server (falls back to single player) | 396/396 |
| MP1 network test (Godot) | 10/10 |
| 16C dialogue test | 13/13 |
| Server unit tests | 53/53 |
| 14A building test (single player building) | 21/21 |


---

## 11. Screenshots

All taken in the browser test from player 1's view (debug export, software
renderer, 1280×720), in `perf/multiplayer_mp2/browser/`:

| File | Shows |
|---|---|
| `shots8-spread.jpg` | **8 players**: player 1 in the middle, the other 7 around with their names, after a short walk apart |
| `shots4-spread.jpg` | 4 players the same way (help panel hidden) |
| `dbg8-moving.jpg` | 8 players running off in their own directions, with the network panel: 8/8 in the room, 7 remote players, moves sent and received, interpolation state |
| `dbg2-moving.jpg` | 2 players: the other player moving off; the panel's MP2 lines |
| `dbg4-stopped.jpg` | 4 players after stopping |
| `rel2-together.jpg` | The release export (no network panel, as in production) |

Every remote player is the same survivor model as your own, with the same
jacket and appearance (appearance isn't sent yet).


---

## 12. Known limitations

- **Not deployed.** MP2 is tested locally; the live Worker refuses movement
  until this branch is merged and deployed. Until then an MP2 game connected to
  it simply doesn't send movement (it notices the refusal) and keeps working.
- **The shared settlement is buildings only.** Everyone sees the host's
  buildings, but not the host's settlers, soldiers or boats. Chests' contents
  stay the host's (guests can't open them), and improving buildings is the
  host's alone.
- **Guests' own soldiers come with them** into the host's settlement (they're
  part of the player, as before).
- **A guest's quests** count what they see: a quest asking for buildings could
  count the host's while visiting.
- **When the host leaves,** guests keep the last settlement they saw, but can't
  change it until the host is back. There's no handover to another player.
- **The room checks the island's outline, not walls**, and not shallow water,
  which is walkable in winter.
- **Timestamps are the room's:** the sender's own network jitter shows up as
  small position error (about 0.1-0.2 m).
- **Combat and blocking clips aren't sent:** a player who blocks while moving
  shows the walk clip; attacks aren't shown.
- **A player who dies** stops animating; no death clip.
- **Browser tests used a software renderer** on a shared 4-core machine. Not
  tested on a GPU, a phone, across real networks between players, or on the
  deployed Worker with MP2.

---

## 13. Recommended next steps for MP3

1. **Merge and deploy MP2**, then repeat the 2/4/8-player browser test against
   the live Worker (`run_mp_sync_test.cjs` with the deployed URL and real
   accounts, not `--dev`).
2. **Grow the shared settlement:** the host's settlers, soldiers and boats seen
   by everyone; chests and improvements usable by guests through the host's
   game; a handover when the host leaves.
3. **Combat-state sync** (attacks, blocks, hits, deaths) as events, separate
   from movement; any damage between players checked by the host.
4. **A lobby screen:** make or join a room from the title screen, see who is in
   it, copy the invite link.
5. **Cost:** at 11 updates a second per moving player, the room is billed per
   update. If needed, cut idle cost further and reduce the rate when far from
   others.

