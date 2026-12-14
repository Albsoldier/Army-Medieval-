# MP6: Shared Building and Settlements

Branch `claude/multiplayer-mp6-shared-building`, from `main` at `2d22298` (the
merge of MP5, PR #94).

**What changed:** the room now keeps the settlement and decides every building
action. Before MP6, the host's game owned the settlement. It checked guests'
requests and sent its whole settlement to everyone whenever anything changed.
Guests also paid before the host's game answered, with only their own game
checking that they could afford it.

**Single player is unchanged.** None of this runs outside a session.

**Not deployed.** Everything here was tested against a local room server
(`wrangler dev --local`, the workerd runtime with Durable Objects). Nothing ran
against the live Worker or production data.

---

## 1. Integration status of MP1–MP5

| Phase | Status in `main` (inspected, not assumed) | Used by MP6 |
|---|---|---|
| Git | `main` at `2d22298` = PR #94 (MP5) merged. Branch made from it; nothing uncommitted. CI deployed `2d22298` successfully. | Base |
| MP1 | Rooms (`GameRoom` Durable Object, `env.ROOMS`), signed tickets (`POST /api/mp/ticket`, `MP_TICKET_SECRET`), seats, rate limits, reconnect with seat grace | Reused unchanged: identity is the ticket's, never the client's |
| MP2 | Movement relay; the host's settlement shared as whole snapshots (`wd`); guests' builds asked of the host's game (`bq`/`ba`) | Movement gives the room each player's position for the distance checks. `wd` now carries only chest contents and field growth when the room keeps the settlement (section 3.6). `bq` is refused in such a room. |
| MP3 | Lobbies, host and hand-over, kick, settings (`set`), phases | Host identity is the room's (`meta.host`). New setting `bm` (who may build). Kicked players are closed before they can act. |
| MP4 | Shared trees and rocks (the room's record of changed cells), room-computed yields, tool kit signed into tickets (`kitFromSave`), shared chests through the host's game | The room's prop record for "is the ground clear"; the ticket mechanism extended with the saved pack; yields, finds and chest moves credited to the new ledger |
| MP5 | Enemies run by the host's game, blows decided by the room, loot to the striker | Loot (players' and soldiers') credited to the ledger; enemies' damage to buildings reported by the host's game (section 3.5) |

Nothing needed was missing; MP6 builds on all five.

## 2. Existing building systems found

- **Kinds (`structure.gd`):** 18, each with its cost and health. These were already all the kinds; none was added.
- **Footprints (`enterable_plans.gd`, 14B):** buildings you walk into cover up to 48 tiles, turned with the facing. All other kinds cover one tile.
- **Placement rules (`main.gd` `_build_problem`, `_room_problem`):**
  - free, buildable ground;
  - a room's tiles and its door;
  - a dock at the water;
  - at most 24 torch posts and 4 beacons;
  - locked buildings (12D).
- **Upgrades (14C, `upgrades.gd`):** levels 1–3, with costs and work time (40 s and 75 s).
  - Each stroke of help with E takes 4 s off the work.
  - Health is scaled by level (×1, ×1.25, ×1.5).
- **Repairs (`_use_building`):** 1 wood (1 stone for a stone wall) restores 40% of full health, plus 10% per Mender rank.
- **Taking down (`_demolish`, `_refund`):** the full cost back within 60 s of building, half after that, plus upgrades paid and anything inside.
- **Damage:** raiders, wolves and fire in the host's game (MP5 runs the enemies there). At 0 health the building is removed.
- **Persistence:** the save's `structures`, `facings` and `upgrades`, saved locally every 6 s and to the cloud (Turso `saves`) every 15 s. No server-side building table existed.

## 3. Features implemented

### 3.1 The room keeps the settlement
- **When the record starts:** when a session starts, the room asks the host's game for its settlement (`bwq`). The game sends its buildings (`bw`, in chunks), and from then on the room's record is the settlement.
- **Ids:** every building gets a room id (1, 2, 3…), kept in the room's storage.
- **What the record holds:** each building's kind, anchor tile, facing, owner (player id), level, health, upgrade under way and time left.
- **Who sees it:**
  - Everyone who joins (or comes back) gets the whole record (`bs`), and their game makes its buildings match it, changing only what differs.
  - Every later change reaches everyone as a small delta (`bd`).
- **Ownership:** who built what is kept in the room, and in the host's save as `mp_owners`, so it survives a new room.

### 3.2 Actions through the room
Every building action goes to the room as `bb`, from the host's game too:

| Action | What it does |
|---|---|
| `b` | Build |
| `d` | Take down |
| `u` | Improve |
| `h` | Help with the work |
| `p` | Patch up |

- **Ordering:** the room checks the action, applies it and answers the asker (`br`) before telling everyone.
- **Paying:** the game pays (or gets its refund) only when that answer says yes. Nothing is paid or built before then.
- **Host confirmation:** building and taking down also need the host's game, which checks what only its world knows (`bc` → `bv`):
  - the slope;
  - a room's tiles and door;
  - the water's edge for a dock;
  - the purge;
  - what was inside, when taking down.
- **Without the host:** if the host's game is away, building and taking down are refused (`host_away`), but improving, helping and patching up carry on.

### 3.3 Construction progress
- **Starting work:** when work starts, everyone sees the scaffolding and the time left.
- **Help:** each stroke of help takes 4 s off, and everyone sees the time shorten.
- **Finishing:** the room finishes the work, either when help brings it to 0 or when the time runs out (checked every 2.5 s), and tells everyone the new level and health.
- **Local timers:** games no longer finish work on their own timers during a session.

### 3.4 Repairs
Patching up is the room's: it charges the material and works out the new health with the game's rule. That includes the player's Mender rank, taken from their save in the ticket. The new health is then sent to everyone.

### 3.5 Damage and destruction
- **Reporting:** the host's game, where the enemies are, compares each building's health with what the room last said, every 0.5 s. It reports only losses (`bdm`).
- **What the room accepts:** health reports only from the host, and only lower than its own record.
- **Destruction:** at 0 the building is destroyed and removed for everyone.

### 3.6 What the MP2 snapshot still carries
While the room keeps the settlement, the host's `wd` snapshot carries only chest contents and field growth. Those stay the host's game's (MP4 chests, its farmers), and other games apply them to the buildings they already show.

### 3.7 Permissions
- **The host's setting "Who builds"** (Lobby settings; `set {bm}`, checked by the room):
  - **Everyone** (default): anyone builds, improves, helps and patches up.
  - **Only the host:** guests can still help and patch up, but can't build, take down or improve.
- **Taking down** is always for the building's owner or the host.
- **Kicked or disconnected players** have no open connection, so they can't send actions.

### 3.8 Not invented
There are no new building kinds, costs, health values, rules or mechanics. All numbers come from the game: `tools/export_building_table.gd` writes `server/src/building_table.js` from `structure.gd`, `upgrades.gd`, the 14B plans and `main.gd`'s limits.

## 4. Files changed

| File | Change |
|---|---|
| `server/src/building.js` (new) | The room's building rules: footprints, refunds, repairs, upgrade work, the ledger |
| `server/src/building_table.js` (new, generated) | The game's building numbers |
| `server/src/room_building.js` (new) | The room's handlers: record, ledger, `bb`/`bv`/`bw`/`bdm`, permissions, idempotency, sweep, storage |
| `server/src/room.js` | Routes the new messages; ledger set from tickets; ledger credits on strikes, finds, loot and chests; `bm` setting; sweep; refuses MP2 `bq` once the room keeps the settlement |
| `server/src/mp.js` | Ticket carries the saved pack (`packFromSave`, `cleanPackSeed`, longest ticket 1,800 chars); message specs (`bb`, `bv`, `bw`, `bdm`, `set.bm`); `validateBuildAction` |
| `server/src/app.js` | `/api/mp/ticket` reads the pack from the same save read as the kit |
| `server/src/mp_routes.js` | Local dev tickets take a pack |
| `server/test/building.test.js` (new) | Unit tests for the rules, ticket and messages |
| `server/scripts/mp-load-test.mjs` | Room scenarios `build` (2/4/8), `brules`, `persist1`/`persist2` |
| `game/scripts/shared_building.gd` (new) | The game's side: requests, answers, applying the record and deltas, host checks, damage reports |
| `game/scripts/main.gd` | Building, take down, improve, help and repair go through the room in a session; applying decisions; host checks; `mp_owners` in the save; MP2 snapshot carries contents only; test hooks |
| `game/scripts/shared_world.gd` | Refuses MP2 build requests when the room keeps the settlement |
| `game/scripts/lobby_ui.gd` | "Who builds" in Lobby settings |
| `game/scripts/hud_netdebug.gd` | A settlement line in the developer network panel |
| `game/scripts/api.gd` | Local dev tickets carry the pack |
| `game/tools/export_building_table.gd` (new) | Writes the building table |
| `game/tools/settlement_test.gd` (new) | Real-game test, as host and as guest |
| `game/tools/shared_test.gd` | Host part updated for MP6 (old requests refused); a fresh save between parts |
| `perf/run_mp_build_test.cjs` (new) | Browser test, 2/4/8 players |

## 5. Server authority and validation

**What the room checks for every `bb`, in order:**
1. **Identity and membership:** from the ticket and the open seat, never the message. Only players in the room have a socket that can send it.
2. **Shape:** the action is known, the kind name is valid, and coordinates are 0–1023. Unknown fields are refused, so a client can't add a health or cost field.
3. **Repeats:**
   - Each player's requests are numbered upwards.
   - The same number again gets the stored answer, with nothing done twice. The last request and its answer are kept in storage, so this survives a reconnect or eviction.
   - An older number is refused.
   - A copy of a request still waiting for the host's game is ignored.
4. **Session:** the game has started and the settlement has loaded.
5. **Permissions:** the `bm` setting; for taking down, owner or host.
6. **Pace:** one action per 150 ms per player, one help per 300 ms.
7. **Position:** the player's last accepted movement (MP2-validated).
   - Building: within 8 tiles + 3 m.
   - Other actions: 12 m from the building; helping 9 m.
8. **Kind:** must be in the game's table. The facing is used only for kinds that turn.
9. **Ground:** every tile of the footprint:
   - inside the island;
   - not open sea (the island outline);
   - not under another building or a request waiting for the host;
   - not on a tree, rock or bush that's still there, according to the room's own MP4 record.
10. **Limits:** 24 torch posts, 4 beacons (requests waiting count), 1,500 buildings.
11. **State:**
    - Improving needs no work under way and a level below 3.
    - Helping needs work under way.
    - Patching up needs damage.
12. **Cost:** always the game's table, never the client's, charged against the player's ledger.

### The ledger (what the room counts in a player's pack)
- **Starting point:** the pack in the player's cloud save, read by the Worker when it issues the ticket and signed into it with `MP_TICKET_SECRET`. It includes the Mender rank and when that save was made.
- **What the room adds and subtracts:**
  - **Adds** what it gives: strike yields, finds, loot (the player's, and their soldiers'), chest takes, refunds.
  - **Subtracts** what it charges: buildings, upgrades, repairs, chest puts.
- **Holding the cost:** a build or take-down waiting for the host's game holds its cost and its tiles meanwhile, so the same wood can't pay twice and two players can't take one tile. A refusal gives the cost back.
- **Newer saves:** a fresh ticket (`kt`) from a newer save restarts the ledger from that save. One from an older save keeps the room's count, so refreshing with an old save doesn't restore spent wood.
- **Gains the room can't see:** crafting, eating, and the host taking from its own chests. If such a gain is needed, the room refuses with `not_enough`. The game then saves to the cloud, the room reads the new save, and the action is tried again once.
- **Upper bound only:** a player can't spend what the room hasn't seen them have, but the ledger isn't the game's pack itself (section 10).

### Host checks
The host's game answers `bc` with `bv`, saying yes or no with a reason.
- **Building:** the same checks it used for MP2 guests.
- **Taking down:** it also returns what was inside, and those items go to the asker's ledger.
- **Timeouts:** an answer that never comes is refused after 20 s (`host_slow`).
- **Host change:** a change of host refuses everything still waiting.

### Concurrency
Each building message runs inside `blockConcurrencyWhile`, the same as MP3 seating, so two requests never interleave.

## 6. Persistence and reconnection

- **Durable Object storage (the room's own):** each building `b:<id>`, the record's metadata `blm`, ledgers `lg:<pid>` and last requests `bq:<pid>`. Each action writes only the buildings it changed, in one `put`.
  - These survive the room being evicted from memory.
  - They survive a restart of the server: tested by stopping and restarting `wrangler dev` (section 9).
  - An empty room is deleted after its timeout, as before.
- **Turso: no new writes.** The settlement's durable copy is still the host's save:
  - The host's game applies every room decision to its own world and saves it, locally and to the cloud, as always.
  - When a room starts, its record comes from that save.
  - Who built what is saved with it (`mp_owners`).
- **Reconnecting or refreshing:**
  - The player is seated again (MP1) and gets the whole record (`bs`).
  - Their game removes what isn't in it, adds what is, and corrects levels, work and health.
  - Nothing is doubled: tested by a real game, at the room level, and in browsers.
  - Requests still waiting are sent again with their original numbers, and the room answers each once.
  - A client can't overwrite newer state: only the room writes the record, and its messages carry the record's version.
- **Interrupted construction:**
  - Work under way is stored with the time left, and it keeps running down while players are away.
  - A build waiting on the host's game is refused if the host's answer doesn't come, and its cost goes back to the ledger.
- **Guests' own settlements:** kept set aside as in MP2; they are what the guest's game saves, and they come back on leaving.
- **Host change:** the record carries on (the MP4 decision: the room's world carries on). The new host's game takes charge of it.

## 7. Security

- **Nothing from the client is trusted** for identity, owner, cost, balance, health or level. Every number the room acts on comes from the game's table, the signed ticket or the room's own record.
- **What a guest can't do:**
  - report damage;
  - patch something up without paying;
  - take down someone else's building;
  - build or improve under "Only the host";
  - act after being kicked;
  - repeat or replay a request to be charged once and get twice.
- **The host's game is trusted** for what only it knows:
  - the slope, rooms' doors and docks;
  - damage from the enemies it runs (only ever down);
  - what was inside a building it takes down: chest contents are its game's (MP4), so a modified host could inflate them.

  These are the limits of a host-run world (MP5's decision); a full server simulation would remove them (section 10).
- **Secrets:**
  - The ticket secret stays in the Worker.
  - The pack is signed into the ticket, so a client can't change it.
  - No secret is in the game, in client code or in files.

## 8. Performance impact

**Messages:**
- A build is one request, one answer and one delta of about 70 bytes to each player. Help, repair and upgrade deltas are about 40–60 bytes.
- The whole record is sent only on joining. A local test baseline was about 0.2 KB; a large settlement of 300 buildings would be about 14 KB (estimated at 45 bytes a row, not measured).
- Unchanged buildings are never sent.

**Damage reports:** every 0.5 s from the host's game, only when health dropped, at most 60 rows per message.

**In the games:** each delta changes one building through the game's own add, remove and level functions. Joining applies the record with the MP2 diff, which changes only what differs.

**Storage writes:** one storage put per action, writing only the buildings that changed, plus the player's ledger.

**Turso:** nothing new. The host's game still uploads its save every 15 s as before.

**Bandwidth measurements:** room tests, local, Node clients (section 9).

**Message sizes** (JSON, measured):

| Message | Bytes |
|---|---|
| Ask to build (`bb`) | 72 |
| The room's yes, to the asker (`br`) | 60 |
| The room's check, to the host's game (`bc`) | 73 |
| The host's game's yes (`bv`) | 31 |
| A new building, to everyone (`bd a`) | 99 |
| Work under way or helped (`bd w`) | 64 |
| Work finished (`bd l`) | 57 |
| Health changed (`bd h`, one building) | 53 |

So a build costs about 72 bytes up from the asker, about 104 bytes between the room and the host's game, and 99 bytes to each player (plus 60 to the asker). With 8 players, one build is about 0.9 KB of traffic in all.

**Room answer times** (local, Node clients, everyone building at once; results in `perf/multiplayer_mp6/local.json`):

| Players | Answer p50 | Answer max | Whole record to everyone on start |
|---|---|---|---|
| 2 | 14.3 ms | 14.3 ms | 98 ms |
| 4 | 16.5 ms | 18.5 ms | 106 ms |
| 8 | 29.8 ms | 37.8 ms | 156 ms |

These include the round trip to the stand-in host for the room's check. They are loopback times on one machine, not internet latency.

**Writes:**
- Each action makes one storage `put` (the changed buildings and the version), plus one for the player's ledger and one for their last request.
- No Turso writes beyond the saves the game already uploaded.

**Not measured:** live-Worker latency, and the time to apply the whole record for a large settlement in a browser.

## 9. Automated test results

All local (a `wrangler dev --local` room server). None against the live Worker.

| Suite | Result |
|---|---|
| Server unit tests (`npm test`; 8 new for MP6) | 73/73 |
| Room scenarios, MP1–MP6 (`mp-load-test.mjs`, everything) | 174/174 |
| Room restart: build, stop the server, start it again, rejoin | 2/2: 3/3 buildings back, the wall's work still under way (11.6 s left) |
| Game test as host and as guest (`settlement_test.gd`, new) | 15/15 (on the final code twice; one earlier run 14/15 from a timing race in the test itself, fixed) |
| MP2 shared-settlement test (`shared_test.gd`, updated) | 13/13 |
| MP5 combat, MP4 shared world, MP1 network, MP2 sync, MP3 lobby tests | 14/14, 15/15, 10/10, 24/24, 14/14 |
| Building tests: 14A, 14B walk-in, 14C upgrades, 14D defences, 14D wall-walk, 14E production | 21/21, 103/103, 43/43, 10/10, 12/12, 5/5 |
| Dialogue, objectives, progression | 13/13, 38/38, 61/61 |
| Smoke test, single player and multiplayer with no server | 396/396 each |
| Browsers, MP4 gather, MP5 combat, MP3 lobby (2 players) | all steps passed |
| Browsers, building (new), 2 / 4 players | every step passed (three times each across the runs) |
| Browsers, building (new), 8 players | **failed on this machine** (below) |

**The 8-player browser run:**
- **Setup:** eight software-rendered browsers on 4 cores ran at about one frame every 2–3 seconds.
- **What passed:** players 2–8 all built their walls through the room, and each saw the same 7 walls with the same ids. Answers took 10–37 s on these pages.
- **Where it fails:** the host's page fell so far behind that the room timed out its connection. While it was away, its own build was refused. In the last run it was refused with "Not connected": once the room keeps the settlement, building no longer falls back to the single-player rules (the fix above). The host's page didn't come back in time to see the others' walls, so the remaining steps fail with it.
- **What this does and doesn't show:**
  - Eight players building at once is shown at the room level (8/8 above, with Node clients).
  - In browsers it isn't shown on this machine. On real machines each player renders on their own computer.
- **Logs:** `perf/multiplayer_mp6/browser/build8.json` (last run), `build8_first_rerun.json` and `build8_first_run.log`.

**The room scenarios for this phase:**
- **2, 4 and 8 players:**
  - Everyone gets the host's settlement with the same ids.
  - Everyone builds at once and all see every building.
  - Everyone improves and helps, and all see level 2.
- **The rules:**
  - Two players on one tile at once: one gets it, the other is told `taken`.
  - Too little in the pack: refused.
  - Double spending: 8 wood, three walls of 4 asked for before any answer. Two are built and the third is refused.
  - The same request again: same answer, built once. An older request: refused.
  - A stranger can't take a building down; the host can, with the refund.
  - The host's game says no: refused, cost back.
  - Damage only from the host's game: a guest's report is refused, a rise is ignored. Patched up by a guest for 1 wood to 90 health (Mender 1). Destroyed at 0, then `gone`.
  - "Only the host" stops guests building, but they can still patch up.
  - A player away during construction comes back to the finished level.
  - A kicked player is closed.
  - With the host away, building is refused but improving goes on.

**The game test**, with real games:
- **Game as host:**
  - The room takes its settlement.
  - A guest's wall appears in the host's game.
  - The host's own build is paid for only after the room's yes.
  - Damage in the host's game reaches the guest.
  - The guest's repair, upgrade and help show in the host's game.
  - Taking down follows ownership.
  - A building removed in the host's game is gone for the guest.
  - The host's save has the guest's wall and `mp_owners`.
- **Game as guest:**
  - It shows the room's settlement, with its own set aside.
  - It pays only on yes.
  - When refused for want of stone that it had gained since its save, it saves, the room reads the new pack, and the torch post goes up.
  - After a dropped connection: same settlement, nothing doubled.
  - Leaving brings its own settlement back.

**Problems found and fixed while testing:**
- **Retry too fast:** the retry after a save came within the room's 150 ms limit and was refused, so it now waits 0.3 s.
- **Retry depended on the MP4 code:** the retry used the MP4 kit refresh, which didn't run when the room had no shared props. It now has its own ticket refresh.
- **The 8-player browser run:**
  - **Late answers dropped:** some answers took over 15 s on these very slow pages, and the game had given up on them. A late yes wouldn't have charged the player. The game now waits up to 3 minutes; the room always answers.
  - **The host's check timed out:** the host's page missed the room's 10 s limit for its check, so that is now 20 s.
  - **Test:** its screenshot step no longer fails the run.
- **Building while reconnecting (found by the second 8-player run):**
  - The host's page stalled long enough for the room to drop its connection. While it reconnected, building went the single-player way: the wall went up only in that game, outside the room's record.
  - Now, once a room keeps the settlement, building, improving, helping and patching up always go to the room. While reconnecting they're refused ("Not connected to the room"), never done locally.

## 10. Known limitations and remaining blockers

- **Not deployed, and no live building check exists yet.** The room checks pack each test player with materials through local test tickets. Against the live Worker, tickets carry the real cloud save, and new test accounts have none, so every build would be refused (`not_enough`). A live check needs test accounts with uploaded saves holding materials; that setup isn't written.
- **The ledger is an upper bound, not the pack.**
  - The room can't see crafting, eating, cooking, or the host taking from its own chests. Spending crafted items needs a cloud save first (the game does that and tries again by itself).
  - A modified game could still keep, in its own save, items it spent. The room makes sure it can't spend them in the room twice, but the cloud save's own checks (12A–12E) are what guard the save.
- **The host's game is trusted** for ground it alone knows, for damage from its enemies, and for chest contents.
- **The room's footprint is the full plan.** For an old save whose room didn't fit, 14B kept it as one tile; the room counts the full plan, so the tiles round it look taken in the room's record.
- **Not in the room:**
  - Settlers' and soldiers' homes, fields' growth and chests' contents stay the host's game's (MP4/MP5), shared through its snapshot.
  - Buildings that the host's game makes by itself without a player asking: none found in this audit, but they'd not be in the record.
- **Locks (12D) are checked by each game, not the room.** The room doesn't know a player's unlocks; the cost is still charged.
- **Host change:** as in MP4, a new host's world is the room's; its own settlement stays set aside in its save, and the original host's save keeps the settlement only as it was when they left.
- **Only "everyone" or "host only".** No per-player roles, as the brief asked.
- **Browser tests used software rendering**, not a GPU. Answer times in browsers are dominated by slow frames there.

## 11. Manual testing instructions

Local (no deploy needed). From `last-light/server`:

1. Start a local room server with a test secret and local tickets. `dev-secret-0123456789abcdef` is a local test value, never the real secret:

   ```bash
   npx wrangler dev --local --port 8787 --var MP_TICKET_SECRET:dev-secret-0123456789abcdef --var MP_DEV_TICKETS:1
   ```

2. Export or run the game, and open two browser windows. The first is the host; it shows an invitation link in the lobby screen:

   `…/index.html?api=http://127.0.0.1:8787&mpdev=1&mp=1&room=new&netdebug=1`

3. Open the invitation link in the second window. Both see the same settlement. The network panel (F4) shows "Settlement: N buildings".
4. In either window, build a wall (B, choose it, place it). It appears in both windows at once, and the cost leaves your pack only then.
5. Improve it (E on it with enough materials, then "Improve"): both see the scaffolding. Press E at it to help: the time drops for both, and at 0 both see level 2.
6. As the guest, try to take down a building the host built: refused ("Only whoever built it, or the host…"). As the host, take down the guest's: it goes for both, and the host gets the refund.
7. As the host, open Lobby settings and set "Who builds: Only you". The guest's build is refused; helping and patching up still work.
8. Refresh the guest's window: it comes back with the same settlement, nothing doubled.
9. Close the host's window: the guest's build is refused (host away), and improving and helping still work.
10. Leave the room as the guest: your own settlement comes back.

Automated, local. From `last-light/server`:

```bash
npm test
```

```bash
node scripts/mp-load-test.mjs --url http://127.0.0.1:8787 --secret dev-secret-0123456789abcdef --only build,brules
```

From `last-light/game`, with the server running:

```bash
godot --headless --script res://tools/settlement_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
```

Browsers, from `last-light/perf`, with an exported build served on port 8858:

```bash
node run_mp_build_test.cjs http://127.0.0.1:8858/index.html http://127.0.0.1:8787 out/build4 4 --dev
```

Restart persistence: run `--only persist1`, restart the `wrangler dev` server (same `--persist-to` folder), then run `--only persist2`.

After deploying (by you): the steps above work against the live Worker with real accounts whose saves hold materials. The automated building checks are local-only for now (section 10).
