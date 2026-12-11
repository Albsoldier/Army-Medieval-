# MP2: Player Synchronization

Branch `claude/multiplayer-mp2-player-sync`, from `main` at `dd731c4` (the merge
of MP1, PR #90).

Players in the same room now see one another: each other player is drawn as a
survivor (the same model, jacket, held tool, torch and armour as your own),
moving, turning and switching between the idle, walk and run clips, with their
name above them. They appear when they join (or when you join and they're
already there) and disappear when they leave or lose their connection.

**Nothing else is shared.** No combat, trading, building, enemies or world
state: that's MP3 and later. Each player still has their own save, buildings
and progress on the same island.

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
| `game/tools/sync_test.gd`, `sync_fake.gd` | **new** | Godot test: interpolation under jitter; real rooms of 2, 4 and 8; events |
| `perf/run_mp_sync_test.cjs` | **new** | N players in N browsers |

Not changed: movement, combat, AI, world generation, building, saves, Turso,
authentication, ticket signing, the deployment workflow.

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

### Refusals

A refused move is not relayed and doesn't count towards the socket's
bad-message limit. The sender gets `error bad_move` with the reason
(`out_of_bounds`, `bad_rotation`, `bad_state`, `bad_flags`, `stale`,
`too_often`, `too_fast`, `teleport_too_often`), at most once a second.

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

**What isn't checked:** whether a position is reachable on the island (inside a
wall, on water without a boat). The room doesn't know the terrain. A modified
game could still walk through walls in the others' view, at walking speed.

---

## 9. Performance measurements

PERF_PLACEHOLDER

---

## 10. Tests with 2, 4 and 8 players

TESTS_PLACEHOLDER

---

## 11. Screenshots

SHOTS_PLACEHOLDER

---

## 12. Known limitations

LIMITS_PLACEHOLDER

---

## 13. Recommended next steps for MP3

NEXT_PLACEHOLDER
