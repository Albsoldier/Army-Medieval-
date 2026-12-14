# MP7: Shared Inventory and Trading

Branch `claude/multiplayer-mp7-inventory-trading`, from `main` at `eea57d6` (the
merge of MP6, PR #95).

**What this adds:** players in a multiplayer room can trade items with each
other and give items to each other.
- **The room runs it:** it checks every step against its own count of each
  player's pack.
- **Each exchange is all or nothing:** both packs change together in one storage
  write, or neither changes.
- **Each game applies an exchange exactly once**, saves it at once, and gets it
  back if it reconnects or loses its save.

**Single player is unchanged.** None of this runs outside a session.

**Not deployed.** Everything was tested against a local room server
(`wrangler dev --local`, the workerd runtime with Durable Objects). Nothing ran
against the live Worker or real players' data.

---

## 1. Integration status of MP1–MP6 (inspected)

| Phase | Status in `main` | Used by MP7 |
|---|---|---|
| Git | `main` at `eea57d6` = PR #95 (MP6) merged, nothing uncommitted; CI's deploy of it was in progress when this phase started | Base |
| MP1 | Rooms (`GameRoom`, `env.ROOMS`), signed tickets, seats, rate limits, reconnects | Identity is the ticket's; a trade partner must be seated in the same room |
| MP2 | Seats, movement | Seat numbers name trade partners |
| MP3 | Lobbies; the Party screen lists who's in the room | Trade and Give buttons beside each player there; kicked players are closed before they can act |
| MP4 | Room-decided gathering yields and finds; guests use the host's chests | Their yields and finds already count in the room's ledger. Shared chests stay the way to share settlement stores. |
| MP5 | Room-decided combat loot | Loot already counts in the ledger |
| MP6 | The room's **ledger**: each player's pack as the room counts it. It starts from their cloud save, signed into their join ticket by the Worker. It goes up with what the room gives and down with what it charges for building. | **The basis of MP7.** Trades and gifts move items between two ledgers. |

Every dependency MP7 needs is present.

## 2. Existing inventory systems found

- **The pack:** `player.gd` `inventory`, a dictionary of item to count, holding 15 items: wood, stone, berries, raw meat, cooked meat, smoked meat, stew, bread, wheat, iron ore, iron, steel, wolf hide, healing salve and gold. Item names are in `main.gd` `ITEM_NAMES`.
- **No stack limit and no pack capacity** exist in the game. Only a horse's saddlebags have a limit (300), and they aren't part of the pack.
- **Tools and gear** (axe, pickaxe, spear/sword/armour/shield tiers) aren't items in the pack; they're held as tools and tiers. They aren't traded (section 10).
- **Gold** is an ordinary pack item (the vault and the purge use it). It's tradeable like any other item; no currency or market was added.
- **Persistence:** the save's `player.inventory`, saved locally every 6 s and to the cloud (Turso `saves`) every 15 s. The server's cloud-save checks (12A–14C) don't cover the pack's counts.
- **Before MP7, the only sharing:** guests putting items into and taking items from the host's chests (MP4).

## 3. Features implemented

- **Trading:** ask a player, they accept or decline, each puts up an offer, and both confirm. The room then checks with each giver's game and exchanges both packs at once.
- **Giving:** one way, without the other having to accept.
- **Changed offers:** a changed offer unconfirms both sides, so nobody confirms something they haven't seen.
- **Ending a trade early:**
  - **Cancelled:** by either player, or by closing the trade screen.
  - **Declined:** by the player asked.
  - **Expired:** a request nobody answers ends after 30 s; a trade nobody touches ends after 3 minutes.
  - **No answer:** if the games' checks don't come within 15 s, it fails.
  - **A partner leaves:** the trade ends and the other player is told.
- **Your count:** each player's game gets its own count from the room on joining (`lg`) and with every exchange. Nobody else's pack is sent to anyone.
- **The interface** (the existing look, nothing redesigned):
  - **Party screen:** while a game is under way, each other player who's present has Trade and Give buttons. It opens from the pause menu.
  - **A request to you:** a dialog with Trade / Decline.
  - **The trade screen:** the existing storage screen. Your pack is on the left and your offer on the right. You add to your offer by dragging, double-clicking, or right-clicking to pick how many, and the counts update. It also shows their offer, who has confirmed, and Confirm / Cancel. The gift screen is the same with Give.
  - **Messages:** each outcome (done, declined, cancelled, expired, partner gone, refusals) has a plain message.
  - **Screen sizes:** the storage screen already scales for phone, tablet and desktop.
- **Retrying for you:**
  - If you offer something the room hasn't counted yet (you crafted or picked it up since your last cloud save), the game saves and tries once more by itself, as MP6 does for building.
  - A request refused only because it came within the room's 150 ms pace is sent again 0.25 s later.

### Resource sharing
The game already has cooperative sharing: guests use the host's chests (MP4), and building costs are paid from each player's own ledger (MP6). MP7 adds direct giving and trading between players. A transfer moves only what the giver's ledger holds and their game confirms it holds, so nothing is created and gathering rules can't be bypassed.

## 4. Files changed

| File | Change |
|---|---|
| `server/src/trade.js` (new) | Trade rules: offers checked against the game's items, totals, deltas, limits and timings |
| `server/src/item_table.js` (new, generated) | The game's 15 items |
| `server/src/room_trade.js` (new) | The room's handlers: trades, gifts, checks, the atomic exchange, journal, resends, expiry |
| `server/src/room.js` | Routes `tr`/`gv`/`tv`/`tk`; trades on joining and leaving; sweep; short timings for tests. Joining now brings the next sweep forward (fix, section 10). |
| `server/src/room_building.js` | A newer save squares the ledger with trades it doesn't include (section 8) |
| `server/src/mp.js` | Message specs; the ticket's pack also carries the save's applied trades and when the Worker stored it |
| `server/src/app.js` | `/api/mp/ticket` reads `updated_at` with the save |
| `server/test/trade.test.js` (new) | Unit tests |
| `server/scripts/mp-load-test.mjs` | Room scenarios `trade` (2/4/8), `trules`, `texpiry` (short timings), `tpersist1`/`tpersist2` (restart) |
| `game/scripts/shared_trade.gd` (new) | The game's side: requests, the trade screen, checks, applying exchanges once, saving |
| `game/scripts/main.gd` | Creates it in a session; `mp_trades` in the save; local dev tickets carry it; test hooks |
| `game/scripts/lobby_ui.gd`, `hud_menus.gd` | Trade and Give beside each player on the Party screen |
| `game/tools/export_item_table.gd` (new) | Writes the item table |
| `game/tools/trade_test.gd` (new) | Real-game test |
| `perf/run_mp_trade_test.cjs` (new) | Browser test, 2/4/8 players |

## 5. Inventory synchronization design

- **Ownership:** each player's pack is their own, kept by their game and their save as before. The room keeps its count of it (the MP6 ledger), tied to the player's id from their signed ticket.
- **Starting count:** the pack from their cloud save, read and signed by the Worker when the ticket is issued.
- **What changes the count:** what the room gives and charges (gathering, finds, loot, chests, building), and now trades and gifts.
- **Clients never set it.** The only messages that change a game's pack are the room's exchanges (`tx`), which say what to add and what to take away. They carry deltas, not whole packs.
- **Small updates:** a game is told its own count on joining (one small message, about 120 bytes) and with each exchange.
- **Nothing else is synchronized:** there are no stack limits or capacities in the game, and equipment isn't traded.
- **Stale clients can't overwrite newer state:**
  - The room's count changes only by the room's own decisions.
  - A ticket from an older save doesn't reset it; one from a newer save resets it and replays trades (section 8).
  - Cloud saves were already refused when older than the stored one.

## 6. Trade protocol and atomicity

**Messages, game → room:**
- `tr`, with `o` one of `ask` (seat `n`), `accept`, `decline`, `cancel`, `offer` (items `it`), `confirm` (the offers' version `ov`); each has the trade `id` (except `ask`) and a request number `r`.
- `gv {n, it, r}`: a gift.
- `tv {q, ok}`: "I hold my offer".
- `tk {x}`: "I've applied exchange `x`".

**Messages, room → game:**
- `ta {r, ok, w?}`: the answer to each request.
- `tw`: the trade's state, sent only to the two parties.
- `tc {q, it}`: "do you still hold this?".
- `tx {id, d, n, lg}`: what to add and take away, and your count.
- `lg {i}`: your count, sent on joining.

**Order of an exchange:**
1. Both parties confirm the same version of the offers.
2. The trade moves to "checking", and nothing can change it any more.
3. Each giver's game is asked whether it still holds its offer. If it says no, the trade goes back to open and both confirmations are cleared.
4. The room checks both counts again, since something may have been spent meanwhile (an MP6 build, say). It also checks neither pack would go past 1,000,000 of an item.
5. **One storage write** changes both counts, records the exchange in each player's journal, and marks the trade done. Durable Object storage applies a single `put` of several keys as a whole, so either both packs change or neither does.
6. Each game is sent `tx`, applies it, saves, and acknowledges.

**Gifts** follow steps 2–6 with one side.

**One trade at a time:** a player can't be in two trades at once, or give while trading. That, plus the re-check in step 4, stops the same items being traded twice.

**Where it all runs:**
- Each message runs inside `blockConcurrencyWhile`, so two requests never interleave.
- Trades under way are kept in the room's storage, so the room going to sleep between messages loses nothing.
- If the object stops between the write and the messages, the exchange is in the journals and is sent when each player next joins.

## 7. Server validation and anti-exploit protection

**Identity:**
- Who a player is comes from their signed ticket, never from the message.
- Partners must be seated in the same room and present; a seat that isn't in the room is refused.
- Trading with yourself is refused, and so is anything from a kicked player, whose connection is closed.

**Items:**
- Only the game's 15 items (`item_table.js`, exported from `ITEM_NAMES`) are accepted; anything else is `unknown_item`.
- Counts must be whole numbers from 0 to 1,000,000, and an offer may list at most 15 kinds.
- Unknown fields are refused, so a client can't add a count, a pack or a player id to a message.

**Balances:** the giver's ledger must hold the whole offer, both when it's offered and again at the exchange. The receiver mustn't go past 1,000,000 of an item.

**Order and state:**
- Each request must make sense for the trade's state.
- Only the player asked can accept or decline, and both confirm one version of the offers.
- Cancelling is refused once the exchange is under way.

**Pace:** one trade request per player per 150 ms, on top of the room's per-connection limit.

**Repeats:**
- Each player's requests are numbered upwards; the last one and its answer are kept in storage.
- The same number again gets the same answer, and nothing happens twice. An older number is refused.
- Each exchange has an id, and a game applies an id only once: it keeps the ids in its save as `mp_trades`.

**What can't happen through trading:** duplicating items, going negative, giving away what you don't have, double spending, two trades over the same items, replays, or trading with anyone outside the room.

## 8. Persistence and reconnection

**Saving an exchange:** the game saves locally and uploads to the cloud as soon as it has applied it. The save records the exchange's id in `mp_trades`, the last 16. The room's storage keeps each player's count and journal.
- Both survive the room being evicted from memory.
- Both survived a restart of the local server in testing.

**Reconnecting:**
- **What a game gets back on joining:** its count, plus every exchange it hasn't acknowledged and every exchange the save it joined with doesn't list.
- **Lost saves:** this covers a browser that closed before its save was kept, which happened in a browser test here. The game skips any id it already has.
- **Interrupted exchanges:**
  - If one is interrupted before the storage write, nothing changed for either side.
  - If it's interrupted after, both journals hold it and it's delivered once.
- **A newer save that lacks recent trades:** when a ticket carries a save newer than the room's count, the count restarts from that save. Trades from the room's journal that the save doesn't list (made within 2 minutes of the save's upload) are added again on top. So a save made just before a trade can't undo the trade in the room's count.

**Database writes:**
- Nothing per click goes to Turso. Requests, offers and confirmations stay in the room's own storage, deleted when the trade ends.
- The only Turso writes are the game's own cloud saves, as before; one is also uploaded right after each exchange.

## 9. Performance impact

**Message sizes:**
- Requests are about 60–110 bytes; a trade's state, sent to its two parties only, is about 200 bytes.
- An exchange is about 150 bytes to each party.
- A whole trade, counting every message both players sent and received, was about 3.1–3.7 KB in the measurement window (which also held one gift).
- Results are in `perf/multiplayer_mp7/local.json` (`trade_2`/`_4`/`_8`).

**Room timings** (local, Node clients):
- Pairs trading at once complete about 175–190 ms after the confirmations are sent (p50: 175 ms with 2 players, 180 ms with 4, 190 ms with 8).
- Almost all of that is the test's own 170 ms gap between one player's two requests. Locally the exchange itself takes a few milliseconds.
- In browsers on this machine's software renderer, a whole trade took 16–24 s, because the pages ran at under one frame a second.

**Nothing new per frame:** messages are sent only when a player acts. Other players in the room receive nothing about a trade they're not in.

**Storage writes:** a handful per trade (the trade's state on each change, one write for the exchange).

**Turso:** one cloud save per exchange per player.

## 10. Automated test results

All local (a `wrangler dev --local` room server); none against the live Worker.

| Suite | Result |
|---|---|
| Server unit tests (`npm test`; 5 new for MP7) | 78/78 |
| Room scenarios, MP1–MP7 (everything) | 195/195 |
| Room, short timings (MP1–MP3 timeouts, invitation expiry, and the new trade expiry) | 6/6 |
| Room restart: a trade done and not acknowledged, server stopped and started, player back | 2/2, plus MP6's 2/2: the count was right and the trade was sent again |
| Game test (`trade_test.gd`, new): the real game trading with a stand-in | 9/9 |
| MP6 settlement, MP2 shared settlement, MP5 combat, MP4 shared world, MP1 network, MP2 sync, MP3 lobby | 15/15, 13/13, 14/14, 15/15, 10/10, 24/24, 14/14 |
| Building tests (14A–14E) | 21/21, 103/103, 43/43, 10/10, 12/12, 5/5 |
| Dialogue, objectives, progression | 13/13, 38/38, 61/61 |
| Smoke test, single player and multiplayer with no server | 396/396 each |
| Browsers: MP6 building (2), MP4 gather (2), MP5 combat (2), MP3 lobby (2) | every step passed |
| Browsers, trading (new), 4 players | **every step passed** |
| Browsers, trading, 2 players | trade and gift passed; **the refresh step failed** (below) |
| Browsers, trading, 8 players | **failed on this machine** (below) |

**The room trade scenarios:**
- **2, 4 and 8 players:**
  - Each player is told its own count on joining.
  - Pairs trade 10 wood for 2 iron at once. Both sides change by exactly that, and nobody else hears of it.
  - A gift goes through.
- **The rules:**
  - Trading with a seat outside the room, or with yourself, is refused.
  - Declined and cancelled trades end for both.
  - One trade at a time: being asked or giving while in a trade is refused.
  - Unknown items, and more than the room counts, are refused.
  - A changed offer unconfirms both, and confirming the old one is refused.
  - The same request again gets the same answer; an older one is refused.
  - A game that no longer holds its offer sends the trade back to open, and nothing moves.
  - Wood spent on an MP6 wall while the games were being asked is caught at the exchange.
  - A gift past 1,000,000 is refused (`no_room`).
  - A partner leaving mid-trade is reported to the other.
  - An exchange the game didn't acknowledge is sent again on reconnecting (same id), and not again after it's acknowledged.
  - A save that lost it gets it again.
  - A newer save without the trade has it counted on top; one with it doesn't count it twice.
- **Short timings:** an unanswered request expires, an idle trade expires, and a check that never comes ends with nothing moved.

**The game test:**
- The room counts the game's pack.
- Ask and accept open the screen.
- An offer made through the screen and confirmed by both changes the pack by exactly the trade. The game is checked, the exchange is applied once and saved, and the screen closes.
- The same exchange again changes nothing.
- A gift arrives.
- A declined request clears the trade.
- Closing the screen cancels the trade.
- With its offer eaten meanwhile, the game says no and nothing changes.
- Offering something the room hasn't counted triggers a save, then the offer goes through.

**Browsers, 2 players:**
- **Trade and gift:** passed.
- **The refresh step:**
  - **What happened:** player 2's refreshed page came back with **no local save** (a fresh, empty pack and no trades listed). The same happened in the chain's run.
  - **What the room did:** sent both exchanges again, as it should for a save that doesn't list them, and the game applied them onto the empty pack (wood 5, iron 0).
  - **Why it's outside MP7:** losing the whole local save on a browser reload isn't a trading problem. The 4-player run's refreshed page kept its save, and only the missing gift was sent again (wood 85, iron 3, correct).
  - **Cause:** not established. A likely one is the save the game writes when the page closes being cut off part-way, which leaves the file unreadable.
  - **In production:** the cloud save is there as well.
  - **Suggested follow-up:** write saves to a temporary file and rename it into place.

**Browsers, 8 players:** 8 software-rendered pages on 4 cores. Three of the four pairs traded correctly. The host's page was too slow, as in MP6, so its pair didn't finish, and the gift and refresh steps, both run on that page, failed with it.

**Problems found and fixed while testing:**
- **Field name clash:** the offers' version was first sent as `v`, which is the protocol's own version field. It's now `ov`.
- **The `tk` id field:** its id field was also renamed (to `x`), because `id` is the protocol's request id.
- **Requests refused for pace:** a game sending its offer right after the trade opened was refused for pace. The game now sends it again a moment later. When a request was refused for pace and then for want of items, the save-and-retry didn't happen; the two retries are now tracked separately.
- **A room's first sweep (an issue from earlier phases):** it was scheduled for when an empty room would expire, and joining didn't bring it forward. So trades, MP6's upgrade work and the host's late answers weren't swept for up to 2 minutes in a new room. Joining now brings the next sweep forward to 2.5 s.
- **Two stray servers:** two local servers running at once (a leftover from a restart) made one browser test's join fail. All later runs used a single fresh server.

## 11. Known limitations and remaining blockers

- **Not deployed, and no live check exists yet.** Against the live Worker, tickets carry real cloud saves, and new test accounts have none, so trades would be refused for want of items. A live check needs test accounts whose saves hold items; that setup isn't written.
- **The room's count is an upper bound on the pack** (as in MP6):
  - It can't see crafting, eating, or taking from your own chests.
  - Offering something gained since the last save triggers a save and one retry.
  - A modified game could claim to still hold its offer. The room limits it to what its count allows, but items the room saw it gain and that it has since eaten could be given away. An honest game always checks its real pack.
- **No capacity or stack limits** exist in the game, so none are enforced beyond the 1,000,000-per-item guard.
- **Tools and gear aren't tradeable:** they aren't pack items. Making them tradeable would change how gear works (tiers, recipes, unlocks), which the brief excluded.
- **Trades are started from the Party screen**, not by walking up to a player in the world.
- **Requests while busy:** a request that arrives while another dialog is open replaces it.
- **On the web, a reload can lose the local save** (seen in the browser tests, section 10). The room re-sends exchanges the save doesn't list, but it can't restore what the lost save held besides trades. The cloud save is the safeguard there, and an atomic save write is the suggested follow-up.
- **Browser tests used software rendering**, not a GPU.

## 12. Manual testing instructions

Local (no deploy needed). From `last-light/server`:

1. Start a local room server. `dev-secret-0123456789abcdef` is a local test value, never the real secret:

   ```bash
   npx wrangler dev --local --port 8787 --var MP_TICKET_SECRET:dev-secret-0123456789abcdef --var MP_DEV_TICKETS:1
   ```

2. Open the exported game in two windows. The first makes the room:

   `…/index.html?api=http://127.0.0.1:8787&mpdev=1&mp=1&room=new`

   The second opens the invitation link from the first window's lobby screen.
3. In window 1, press Esc and open Party. Beside player 2, press **Trade**. Window 2 asks "… wants to trade": choose **Trade**.
4. Both see the trade screen. In window 1, double-click wood (or drag it) into "Your offer"; window 2 sees it under "… offers". In window 2, offer something too.
5. Change an offer after someone confirmed: both confirmations clear.
6. Both press **Confirm**. Each pack changes by exactly the trade, with a message saying what you gave and got.
7. **Give:** from Party, press **Give** beside a player, put items in, then press Give.
8. **Cancel:** start a trade and close the screen with Esc; the other side is told it was called off.
9. **Decline:** start a trade and choose Decline in the other window.
10. **Expiry:** start a trade and leave the request unanswered for 30 s.
11. **Refresh:** after a trade, refresh one window and rejoin. The pack still shows the trade, and nothing is applied twice.

Automated, local. From `last-light/server`:

```bash
npm test
```

```bash
node scripts/mp-load-test.mjs --url http://127.0.0.1:8787 --secret dev-secret-0123456789abcdef --only trade,trules
```

Short timings: start a server that also has `--var MP_TRADE_ASK_MS:3000 --var MP_TRADE_OPEN_MS:4000 --var MP_TRADE_CHECK_MS:3000`, then:

```bash
node scripts/mp-load-test.mjs --url http://127.0.0.1:8791 --secret dev-secret-0123456789abcdef --short --only texpiry
```

From `last-light/game`, with the server running:

```bash
godot --headless --script res://tools/trade_test.gd -- --api=http://127.0.0.1:8787 --mpdev=1
```

Browsers, from `last-light/perf`, with the export served on port 8858:

```bash
node run_mp_trade_test.cjs http://127.0.0.1:8858/index.html http://127.0.0.1:8787 out/trade4 4 --dev
```
