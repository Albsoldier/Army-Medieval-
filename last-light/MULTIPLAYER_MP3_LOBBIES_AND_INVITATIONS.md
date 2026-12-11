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

SHOTS_PLACEHOLDER

---

## 10. Tests with 2, 4 and 8 players

TESTS_PLACEHOLDER

---

## 11. Security and performance results

PERF_PLACEHOLDER

---

## 12. Known limitations

LIMITS_PLACEHOLDER

---

## 13. MP4 integration recommendations

NEXT_PLACEHOLDER
