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

## Files created and modified

| File | Change |
|---|---|
| `server/src/world.js` | **New.** The shared world's rules: decoding the island table, strikes, regrowth, places, reach |
| `server/src/world_table.js` | **New, generated.** The island's starting trees, bushes, rocks and places |
| `server/src/room.js` | The shared world in `GameRoom`: requests, answers, snapshots, storage, the host's world, day and cleared ground |
| `server/src/mp.js` | The new messages' validation |
| `server/test/world.test.js` | **New.** Unit tests |
| `server/scripts/mp-load-test.mjs` | Shared-world scenarios (gather 2/4/8, rules, big world) and measurements |
| `game/scripts/shared_props.gd` | **New.** The game's side: requests, answers, snapshots, the host's part |
| `game/scripts/main.gd` | E, searching and finding go through the room in a session; guests' own world set aside and saved; map marks; host's fields; the `?nettest` browser hook |
| `game/scripts/world.gd` | `set_change()`: a change from the room |
| `game/tools/export_world_table.gd` | **New.** Makes `world_table.js` from the game's generation |
| `game/tools/props_test.gd` | **New.** Godot test |
| `perf/run_mp_gather_test.cjs` | **New.** Browser test |

## 9. Performance measurements

All local measurements are on this machine (4 cores) against `wrangler dev --local`,
the Worker's own code in workerd, not Cloudflare. Browser figures are on a
software renderer, not a GPU.

### Messages and bandwidth

| Measure | 2 players | 4 players | 8 players |
|---|---|---|---|
| Strikes a second in the room (each player 3 strikes, ~0.36 s apart) | 5.5 | 11 | 21 |
| Up per player | 115 B/s | 115 B/s | 111 B/s |
| Down per player | 423 B/s | 663 B/s | 1,104 B/s |
| Room in / out | 231 / 846 B/s | 460 / 2,651 B/s | 887 / 8,829 B/s |
| Answer time (room server, local) p50 / max | 2.7 / 4.8 ms | 3.6 / 6.8 ms | 7.2 / 35 ms |
| Server CPU in that window (whole local process) | 20 ms | 20 ms | 90 ms |

- **A strike costs:** 48 B up; 72 B back to the striker; 44 B to each player
  (`pc`). Nothing is sent while nobody gathers; nothing per frame.
- **Worst case, 8 players all striking as fast as the game allows** (one every
  0.3 s): about 160 B/s up and 1.5 KB/s down per player, 12 KB/s out for the room.
  Worked out from the measured sizes, not measured.
- **Database writes: none.** Per strike, one Durable Object storage write (the
  changed area and the player's last request, together).

### Snapshots and recovery

| Measure | Result |
|---|---|
| Room's world to everyone, a fresh host world | 52 B, everyone within 2–8 ms |
| A busy settlement: 5,000 changes | 85 KB from the host in 8 chunks; 3 guests had it in 28 ms; a newcomer got it (85 KB, 8 chunks) in 15 ms |
| Reconnect (the rules test's room) | world back in 13 ms (106 B) |
| Browser refresh (2 / 4 / 8 players) | world back 18 / 26 / 45 s after the reload, almost all of it the page loading the game on a software renderer with 2–8 games on 4 cores |
| `world_table.js` in the Worker | 156 KB of base64 (1 MB decoded, once, when a room first needs it) |

### In the game

- **Answer time seen in the game, native:** 8 ms (Godot test, local).
- **In the browsers** the game handles network messages once a frame, and 2–8
  software-rendered games on 4 cores ran at about 1 frame a second or slower
  (frames of 1.5 s on the host's page), so the answer times the pages logged
  (p50 1.0 s with 2, 1.7 s with 4, 4.5 s with 8, worst 58 s) are this machine's
  frame times, not the network. The room answered in milliseconds throughout.
- **No per-frame cost:** strikes, searches and finds are sent only when they
  happen; the host checks for newly cleared ground and its day once a second.
- **Download:** the game gains one 11 KB script (`shared_props.gd`).

## 10. Tests with 2, 4 and 8 players

Local means the room server on this machine; deployed means the live Worker.
**MP4 isn't deployed, so every MP4 result is local** (10.4: what was checked live).

### 10.1 Room server (Node clients, local)

| Run | Result |
|---|---|
| Server unit tests (5 new for MP4: the island table's count and checksum, strike rules, regrowth, host changes and places, message validation) | **60/60** |
| Full suite, MP1–MP4 | **121/121** (93 from MP1–MP3, 28 new) |

| Brief item | Check | Result |
|---|---|---|
| Two players, same resource at once | `same_tree_at_once_2/4/8` | PASS: 2 / 3 / 3 got wood (a tree has 3 strikes), the rest `nothing_there`; everyone saw exactly those strikes |
| Different resources | `different_trees_2/4/8` | PASS: every player felled their own tree in 3 strikes; everyone saw all 2 / 4 / 8 fall |
| Depletion and regrowth | `felled_tree_grows_back_on_host_day`, `bushes_follow_the_season` | PASS: back on day 15 (felled day 10 + 5); no berries in winter, 5 in autumn |
| Duplicate requests | `duplicate_request_same_answer`, `older_request_refused` | PASS: same answer, nothing changed, no one told twice |
| Invalid distance | `strike_too_far_refused`, `place_search_checked` | PASS (`too_far` at 9.2 m) |
| Quantity manipulation | `made_up_amount_refused` | PASS (`unknown_field`) |
| Other invalid requests | `strikes_too_quick_refused`, `strike_on_nothing_refused`, `strike_off_the_island_refused`, `cleared_ground_not_gatherable` | PASS |
| Shared discovery | `find_told_once` | PASS: told once, even when reported three times |
| Searching once | `place_searched_once` | PASS: the second searcher `already_taken`; everyone told |
| World before it's ready | `strike_waits_for_world`, `guest_told_world_pending` | PASS |
| Reconnection and recovery | `reconnect_gets_current_world` | PASS: changes, searched places and finds back; nothing replayed |
| New host | `new_host_world_asked_for` | PASS |
| Large world | `big_world_reaches_everyone` | PASS (5,000 changes) |
| Full room, duplicate join, 8 players | MP1–MP3's checks in the same suite | PASS |

### 10.2 The game (Godot, native, against the local server)

| Test | Result |
|---|---|
| New shared-world test (`tools/props_test.gd`), the real game as host and as guest | **11/11** |
| MP1 network / MP2 sync / MP2 shared settlement / MP3 lobby | 10/10, 24/24, 15/15, 14/14 |
| Dialogue / objectives / progression (gathering feeds both) | 13/13, 38/38, 61/61 |
| Smoke test: single player; `--mp=1` with no server | 396/396 each |

The shared-world test checks:
- the host's world goes to the room when asked;
- a strike with E gives nothing until the room answers, then exactly 1 wood;
- the other side sees every strike;
- a guest's find reaches the host's map, still the host's own to find;
- cleared ground is told to the room;
- a guest is shown the room's world, its own set aside;
- **a guest's save keeps its own world** (felled trees and searched places), not the host's;
- a guest's strike, find and search go through the room, and the host's later search is refused;
- **leaving brings the guest's own world back.**

Found while testing, fixed: a find made right after a jump reached the room
before the jump's position did, and was refused as too far. Finds are now sent
a moment later and again until the room confirms them (the room now tells the
finder too).

### 10.3 Browsers: 2, 4 and 8 players (local)

`perf/run_mp_gather_test.cjs`, release web build, one headless Chromium per
player (software renderer, not a GPU). Player 1 makes the room; the others
join with its invitation. Gathering uses the game's own E, through a test-only
hook (`?nettest=1`: stand by the k-th tree, press E).

| Players | Shared world reaches all | Same tree at once | Own trees, 3 strikes each | Refresh |
|---|---|---|---|---|
| 2 | PASS | PASS: 2 got wood, everyone saw 2 strikes | PASS: everyone saw 2 of 2 felled | PASS: world back, nothing replayed |
| 4 | PASS | PASS: 3 got wood, 1 told it was gone | PASS: 4 of 4 seen by each | PASS |
| 8 | PASS | PASS: 3 got wood, 5 told it was gone | PASS: 8 of 8 seen by each | PASS |

All passed on their first run. MP2's 2-browser sync test and MP3's 2-browser
lobby test, on the same build: PASS. The only console errors were the known 404
for the optional `wasm-gz.js` and 500s from `/api/players`, which needs Turso
(none locally).

### 10.4 Deployed (the live Worker)

- **MP3 is now live** (CI deployed PR #92 during this phase). The lobby,
  public, guessing, connection and movement checks ran against it with real
  accounts: **47/47**, including 2/4/8-player lobbies (all told of the start in
  81 ms) and 8 players moving (p50 39 ms through this environment's proxy). This
  was MP3's open item. They registered more test players in your `players` table.
- **MP4 is not deployed.** A probe of the live room: a strike is answered
  `unknown_type`, the case where the game keeps gathering in each player's own
  world (as in MP3) rather than waiting.

## 11. Screenshots

In `perf/multiplayer_mp4/browser/` (browser, software renderer, debug overlay
on because the test runs with `?perf=1`):

| Screenshot | Shows |
|---|---|
| `gather4-felled.png` | Player 1 (the host) after the gathering: "+1" wood rising, "+3 wood", a party member's find ("Tester found Mara's Camp. It's on your map."), and the refusal from the shared tree |
| `gather4-too-late.png` | A player who reached the shared tree after its last strike: "Someone got there first: there's nothing left to take." |
| `gather8-felled.png`, `gather8-too-late.png` | The same with 8 players |
| `gather2-felled.png` | 2 players |

## 12. Known limitations

- **Not deployed.** Every MP4 result is local; merging deploys it (CI). The
  gathering checks should then be run against the live Worker
  (`--deployed --only gather,rules,bigworld`).
- **Tools and skills are each player's own.** The room decides a strike happened
  and its base yield; an axe's 20 wood and skill bonuses are added by the
  player's game, as alone. A modified game could inflate its own inventory (its
  own save), but can't take more from the shared world than the strikes the room
  grants. Checking tools server-side would need inventories on the server.
- **Discoveries are shared as news only** (section 4); whether a party should
  share one record is your decision.
- **Day and season are the host's** for regrowth and berries; the guests' own
  clocks, skies and seasons aren't synchronized yet.
- **Not shared yet:** chests and storage (still the host's, as in MP2), the
  host's fields (guests can't harvest them now), fires, notes and stashes (these
  use MP1's online traces), animals (none), and the hoard's raider guards (each
  game's own; the room doesn't check them).
- **A new host's world replaces the shared one.** Changes made in the room under
  the old host stay in the old host's save, not the new one's.
- **Rooms last while they're in use.** A room's changes are kept until it has
  been empty for 2 minutes; after that they live only in the host's save.
- **The browser hook** `window.llTest` exists only with `?nettest=1` (test
  builds); the room still checks every jump and strike made with it.
- **Software renderer only;** browser answer times are this machine's frame times.

## 13. Recommendations for MP5

1. **Deploy and verify:** merge, let CI deploy, run the gathering scenarios
   against the live Worker with real accounts.
2. **Shared time:** send the host's clock as well as its day, so everyone has
   the same time of day, season and weather.
3. **Shared storage:** chests and the host's fields through the room, the same
   way as strikes (request numbers, one answer).
4. **Co-op combat:** wolves and raiders run by the host's game, damage requests
   checked by the room with the reach and rate checks used here.
5. **Discovery records:** if wanted, credit the whole party at once.
6. **Server-side inventories** if tools and skills need checking.
