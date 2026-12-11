# MP4: Shared World Interaction

Branch `claude/multiplayer-mp4-shared-world`, from `main` at `7b8715c` (the merge
of MP3, PR #92).

In a multiplayer session, everyone now gathers in the same world:
- **Chopping a tree, breaking a rock or ore, picking a bush** is a request to the
  room. The room decides, applies it once, and tells everyone. Two players on the
  last strike of a tree: one gets the wood, the other is told it's gone.
- **Searching a place** (a wreck, cave, ruins, lighthouse, camp or hoard) gives its
  finds to one player in the party, once.
- **Finding a place** is news for the party: the others are told who found it and
  it appears on their maps.
- **What's felled grows back** on the game's existing schedule (stumps 5 days,
  rubble 6, bushes 2), following the host's day; no berries in winter.
- **Rejoining** (a refresh, a dropped connection) brings the world as it is now.

**The room decides; the player's game never does.** The room knows what grew
where from the game's own world generation, exported to the server
(`world_table.js`), and keeps every change since.

**Single player is unchanged.** Nothing here runs without a multiplayer session.

**Not deployed.** MP4 is tested against a local room server (`wrangler dev
--local`, the Worker's own code). The live Worker runs MP3, checked live in this
phase (section 10.4). Against it, the game keeps gathering in each player's own
world, as in MP3 (tested: the live room answers a strike with `unknown_type`).

---

## 1. MP1–MP3 integration audit

| Part | Found (inspected) | MP4 use |
|---|---|---|
| Git | `main` at `7b8715c` = PR #92 (MP3) merged; branch made from it; nothing uncommitted | Base |
| MP1 | `GameRoom` Durable Object, tickets (account checked in Turso), protocol v1, `net_client.gd` | Reused: seats, identity, rate limits, reconnect |
| MP2 | **Merged and deployed.** Movement (`mv`, validated; the room keeps each player's last position), looks, the host's settlement (`wd`), build requests (`bq`/`ba`) | Reused: the room's copy of where each player is, for reach checks; the host's authority over its settlement |
| MP3 | **Merged (PR #92) and deployed** during this phase (CI finished; checked live, section 10.4). Lobbies, invitations, host changes, `phase` | Reused: shared-world messages need `phase === "playing"`; a new host means a new world |
| Gathering | `world.gd`: props from seeded noise (`_chunk_props`), `prop_changes` overlay (saved), `harvest()` (one strike), `regrow(day)`; `main.gd _interact` | Mirrored exactly on the server (`world.js`); `_interact` sends the strike to the room in a session |
| Places | `world.pois` (31, fixed), `poi_found` and `poi_looted` per save, `Poi.LOOT` | Searching through the room; finds shared as news |
| Persistence | Saves: `props`, `places.found/looted` in the save (local and cloud, Turso `saves`) | Host: unchanged (its world is the shared one). Guest: its own set aside and saved |
| Synchronized before MP4 | Positions, looks, the host's buildings, build requests | **Not**: trees, rocks, bushes, places, regrowth: each player's game had its own |

The island never changes shape (`WORLD_SEED`), so the server can know every
starting tree. MP2 already did this for the island's outline (`island_mask.js`).

---

## 2. Shared-world architecture

```
 Host's game                     GameRoom (one per room)                        Guests' games
 ── its world's changes (pw) ──▶ starts from them ────────── snapshot (ps) ───▶ shown; own set aside
 ── cleared ground (pk) ───────▶ ┐
 ── its day, season (dy) ──────▶ ┤ shared changes (storage, by 32x32 area)
 E on a tree ── ga {c, r} ─────▶ ┤ checks, strikes once (world.js) ──── pc ───▶ everyone
            ◀─ gr {ok, item} ─── ┘
 search ─ lt {p, r} ───────────▶ taken once ─────────────────────────── lx ───▶ everyone
 found ── dc {p} ──────────────▶ first finder kept ──────────────────── dx ───▶ everyone
```

- **What grew where:** `game/tools/export_world_table.gd` runs the game's own
  world generation and writes `server/src/world_table.js`: 58,223 props (45,437
  trees, 8,881 bushes, 3,214 rocks, 629 iron and 62 gold rocks) as
  delta-coded bytes (156 KB of base64; 1 MB in the room's memory once decoded) and
  the 31 places. The server's unit test checks the count and a checksum.
- **What changed since:** the host's world, as its game sends it when the room
  asks (`wq`, at the start of the session and when the host changes), then every
  change the room makes. Stored in the Durable Object's storage, one key per
  32 × 32 area.
- **Who is in charge:** the room, for every strike, search and find. The host's
  game remains in charge of its settlement (MP2): its buildings, the ground under
  them (`pk`), and its day and season (`dy`), which decide regrowth and berries.
- **A new host** (MP3 handover, or the host leaving): the room forgets the old
  host's changes and asks the new host's game for its world. Finds are kept: they
  are news, not world state.

## 3. Interaction message protocol

All protocol v1 JSON, validated by `parseMessage` (types, fields, sizes, no
unknown fields) before anything else. Sizes are the bytes on the wire.

| Message | From → to | Fields | Size | Meaning |
|---|---|---|---|---|
| `ga` | player → room | `c: [x, z]`, `r` | 48 B | strike the prop at cell c; request number r |
| `gr` | room → that player | `r, ok, i, a, c` or `r, ok: 0, w` | 72 / 61 B | the answer: item and amount, or why not |
| `pc` | room → everyone | `n`, `c: [[x, z, type, hp, regrow day], ...]` | 44 B (one cell) | cells changed (type −1: grown back) |
| `lt` | player → room | `p` (place id), `r` | 52 B | search a place |
| `lr` | room → that player | `r, ok, p, it` or `w` | 100 B | its finds, or why not |
| `lx` | room → everyone | `p, n` | 40 B | a place was searched |
| `dc` | player → room | `p` | 34 B | I found a place |
| `dx` | room → everyone | `p, n, name` | 54 B | who found it first (the finder too: their confirmation) |
| `pn` | room → everyone | – | | the shared world is on its way (gathering waits) |
| `wq` | room → host | – | | send your world's changes |
| `pw` | host → room | `s, i, of, d` (chunks of 12,000 chars) | | the host's world: changes, searched places, day, season |
| `pa` | room → host | `n` | | the room has it (n changes) |
| `ps` | room → player | `s, i, of, d` | | the room's world (joining, reconnecting, a new host's) |
| `pk` | host → room | `c: [[x, z], ...]` (≤ 200) | | ground the host's game cleared (buildings, its road) |
| `dy` | host → room | `d, se` | 30 B | the host's day and season |

`pw` may be larger than other messages, like MP2's `wd`. There is no amount, item
or result in anything a player sends.

## 4. Resource synchronization

| Existing activity | What the room does | Result |
|---|---|---|
| Chop a tree (3 strikes) | 1 wood a strike; the third leaves a stump, back after 5 days | `world.gd harvest()` exactly |
| Break a rock / iron rock / gold rock | 1 stone / ore / gold a strike; rubble after 3, back after 6 days | same |
| Pick a bush | 3 berries (5 in autumn), none in winter; bare for 2 days | same |
| Search a place | its `Poi.LOOT`, once for the whole party (shrines: nothing to take) | same items as alone |
| Find a place | first finder kept; everyone told | see below |
| Ground under buildings and the host's road | the host's game tells the room; nothing to gather there | |
| Fields (wheat) | the host's, as its buildings are (MP2): a guest can't harvest them | prevents wheat the host's game never lost |

- **Amounts:** the room decides the strike's yield (1 wood, 3 berries...). The
  player's own tool and skills multiply it on their side, exactly as alone (an axe
  gives 20 wood a strike; Woodcutter adds a share). Those belong to each player's
  own save and progression; the shared tree still loses exactly one strike.
- **Discoveries: shared news, personal records.** The game's design records what
  you found in your own save, with its experience and rewards (12A/12E). MP4 keeps
  that: when a party member finds a place, everyone hears it ("Wren found the
  Old Watchtower. It's on your map.") and it's marked on their maps, but it is
  still theirs to find, and be rewarded for, when they get there. The room keeps
  the first finder, so the news comes once. *Unresolved design question for you:
  whether a party should share one record (everyone credited at once).*
- **No false success:** pressing E swings and plays the sound at once; the
  wood and its "+1" appear only with the room's answer (about 3–6 ms locally,
  one round trip online). Refusals say why ("Someone got there first: there's
  nothing left to take.").
- **Respawning:** only the existing rules (`REGROW_DAYS`); the host's day drives
  them, so a guest's world grows back with the room, not its own clock.

## 5. Duplicate interaction protection

- **Requests are numbered upwards** by each player (`r`, from the clock, so a
  refreshed page starts above anything it sent before). The room keeps each
  player's last request number and its answer in storage, written together with
  the change itself.
- **The same number again** (a request resent after a reconnect, or doubled):
  the same answer, marked `again`, and nothing changes. Tested: the second copy
  changed nothing, and no one else saw a second change.
- **An older number:** `old_request`.
- **One request in flight** per player; resent after 4 s without an answer.
- **Simultaneous strikes** are handled one at a time (`blockConcurrencyWhile`),
  so the tree's last strike goes to exactly one player.
- **Searching:** a place is taken once; the second searcher gets `already_taken`.
- **Finds:** the first finder is kept; later reports of the same place change
  nothing.

## 6. Server-side validation

| Check | How | Refusal |
|---|---|---|
| Identity | the player is the socket's authenticated seat (MP1); nothing in the message names anyone | – |
| Room membership, session started | only seated players; `phase === "playing"` | `not_started` |
| World ready | the host's world has arrived | `world_loading` |
| Object identifiers | the cell is on the island (0–1023); the place is one of the 31 | `bad_cell`, `no_such_place` |
| Existence and availability | the cell's prop now (change, else what grew there) is gatherable | `nothing_there` |
| Season | no berries in winter (the host's season) | `winter` |
| Distance | from the player's last position the room accepted (MP2 `mv`): strike 3.5 m, search 5 m, find 14 m | `too_far` |
| Frequency | a strike at most every 200 ms per player (the game: 300 ms), within MP1's message rate limit | `too_fast` |
| Quantities | decided by the room; a player can't send one (`unknown_field`) | – |
| Duplicates | request numbers (section 5) | same answer / `old_request` |
| Host-only messages | `pw`, `pk`, `dy` only from the host; checked entries | `not_host`, `bad_world`, `bad_day` |

## 7. Persistence

- **Room state** lives in the Durable Object's storage: changes by 32 × 32 area,
  searched places, finds, the day and season, and each player's last request.
  It survives the object being evicted and players reconnecting, for as long as
  the room exists (MP1: removed after being empty for 2 minutes).
- **Turso: no new writes.** Nothing is written per strike, search or find, and no
  schema changed. The host's game applies every change to its own world, which its
  existing save (local, and the cloud save in Turso) keeps, as before.
- **Guests' saves:** a guest's own felled trees and searched places are set aside
  when the shared world arrives and are what its save keeps (tested). They come
  back when the guest leaves.
- **Old saves** load unchanged: no save format changed.

## 8. Reconnection and recovery

| Case | What happens |
|---|---|
| Refresh, dropped connection | MP1's rejoin; the room sends its world as it is now (`ps`): changes, searched places, finds |
| A strike in flight | resent with the same number on rejoining; the room answers once |
| Old events | not replayed: the snapshot is the current state, not a history |
| The host away | the room keeps deciding strikes (the world stays shared); regrowth waits for the host's day |
| A new host | its world becomes the shared one; others get it as a snapshot |
| An older room (before MP4) | no `pn`/`ps`/`wq` within 5 s, or `unknown_type`: gathering stays local, as in MP3 |

## 9. Performance measurements

PERF_PLACEHOLDER

## 10. Tests with 2, 4 and 8 players

TESTS_PLACEHOLDER

## 11. Screenshots

SHOTS_PLACEHOLDER

## 12. Known limitations

LIMITS_PLACEHOLDER

## 13. Recommendations for MP5

NEXT_PLACEHOLDER
