# MP7 save reliability (prerequisite for MP8)

Branch `claude/mp7-save-reliability`, from `claude/multiplayer-mp7-inventory-trading`
(PR #96, open at the time).

**Problem:** in the MP7 two-player browser test, player 2 refreshed shortly after a trade and a gift. The page came back with its local save gone, so the room re-sent both exchanges and they were applied onto an empty pack.

**What this does:** finds and proves the cause, fixes it, and adds regression tests. This text goes into the MP8 report when MP8 starts.

---

## 1. Summary

- **Cause, proven:** on the web the save was **delayed**, not interrupted, overwritten or left unloaded.
  - **How the copy works:** Godot keeps the game's files (`user://`) in memory and copies them to the browser's storage (IndexedDB) later, in the background.
  - **How late it was:** in this browser the copy arrived **18–32 s** after each save. A reload or a closed tab before then lost everything since the previous copy.
  - **The close-time save:** the save the game makes as a page closes could never arrive at all.
- **The 2-player failure:** the refresh came 10 s after the trade (2 s in the first run), inside that window. The 4-player run happened to refresh after a copy had landed.
- **Fix:** on the web, each save is also written to the browser's **localStorage**, which is written synchronously, before the call returns. When loading, the game takes whichever copy is newer.
  - The save file is still written exactly as before.
  - Native games are unchanged, and so is the save format.
  - The page-close save now also runs on `beforeunload`.
- **Results** (controlled browser test, 8 cases; details in section 5):
  - **Without the fix:** all 8 fail.
  - **With the fix:** all 8 pass.
  - **Rejoining after a trade:** with an up-to-date, stale or empty local save, each exchange is applied exactly once (game test, 13/13).

## 2. The local save lifecycle (traced)

1. **Loading:** the game reads its save once, as the page starts (`main.gd` `_ready` → `SaveGame.read()`).
   - Before that, Godot has loaded `user://` from IndexedDB (`/userfs`) into memory.
   - When the game is online, it then compares its local save with the cloud save, and the newer one wins (`_on_cloud_checked`).
2. **Saving:** `save_game()` builds the save and calls `SaveGame.write()`, which writes `user://save.json`.
   - **When the game saves:**
     - every 6 s (`SAVE_INTERVAL`);
     - straight after important events: building, trades and gifts (MP7 saves the moment an exchange is applied);
     - when the page is hidden or closed (`pagehide` and `visibilitychange`).
   - **The cloud copy:** uploaded every 15 s, and straight away when asked (after an exchange, for example).
3. **Writing on the web:** the write goes to Godot's in-memory file system. Godot marks it as changed and, on a later frame of its main loop, starts copying the changed files to IndexedDB. That copy (Emscripten `FS.syncfs`) is asynchronous.
4. **Reloading or closing:** the browser runs the page's close handlers, but **never waits for an IndexedDB copy still in progress**. Whatever hadn't been copied is gone. On the next load the game reads the last copy that did arrive.
5. **Rejoining a room (MP7):**
   - The game joins with a ticket carrying the save's list of applied exchanges.
   - The room sends again any exchange that list doesn't include, and the game skips ids it already has.
   - So an **old** save gets its missing exchanges back. But whatever the lost save held besides exchanges (gathering, crafting) can't be rebuilt from them.

## 3. Investigation and proof

### Hypotheses
- **Interrupted:** a write cut off part-way, leaving a broken file.
- **Delayed:** the copy to browser storage comes too late.
- **Overwritten:** something writes an older or empty save over the good one.
- **Not loaded:** the save is there, but the game doesn't read it.

### Tools built for this (test-only, off unless asked for)
- **A page hook:** `?savetest=1` → `window.llSave("set wood N" | "save" | "start" | "inv")`.
  - `inv` prints:
    - the pack in memory;
    - the save as the game reads it, and from which copy;
    - whether Godot reports `user://` as persistent (`OS.is_userfs_persistent()`);
    - the save path, and the player's name.
- **`perf/run_save_test.cjs`:** drives a real browser with one profile kept on disk, so closing and reopening the browser is real. It reads the browser's storage directly: the IndexedDB copy, and the localStorage copy.
- **`perf/run_mp_trade_test.cjs`:** before and after player 2's reload, records what the browser holds, what the game read, and what it holds after rejoining.

### Findings
1. **Not "not loaded":** after a reload the game read exactly what IndexedDB held, every time. Godot reports `user://` as persistent, and the path is `/userfs/godot/app_userdata/Islander/save.json`.
2. **Not "overwritten":** IndexedDB never held a newer save that was later replaced. It simply didn't have the newest one yet.
3. **Not "interrupted":** no unreadable or partial file was ever found. Each copy is all or nothing.
4. **"Delayed": confirmed and measured.**

| Measurement | Result |
|---|---|
| Right after an explicit save | IndexedDB had **no** copy yet in every run |
| Time for an explicit save to reach IndexedDB | **18.5, 19.7, 20.6, 21.9, 23.8, 24.5, 26.2, 27.1, 27.6 and 31.4 s** (ten runs, as printed by each run; the last runs' files are in `perf/save_reliability/`) |
| Time for a change to reach IndexedDB via the 6 s timed saves | 56 s |
| Reload straight after a save (build without the fix) | the game came back with the **previous** copy (wood 0 instead of 111) |

5. **Why so slow here:** the copy is started from Godot's main loop, and on this machine's software renderer a frame takes 1–2 s. On a GPU it would be far quicker, but never instant. A reload or close straight after a save loses it on any machine.

### The close-time save, and a browser limit
- **Why it never arrived:** the save made as a page closes (`pagehide`/`visibilitychange`) was written to Godot's memory, and the page was gone before any copy could start. With the fix it goes into localStorage at once, and a reload kept it (case C).
- **Tab close on this machine:** closing a tab here didn't run the game's close handlers at all. A separate probe on a plain page, with no game, showed why:

| The page's main thread | `page.close()` took | Close events that ran |
|---|---|---|
| Idle | 4 ms | `pagehide`, `visibilitychange`, `unload` |
| Busy 300 ms at a time | 253 ms | the same three |
| Busy 1.5 s at a time | 503 ms | **none** |

  Chrome waits about half a second for a busy page, then closes it without running its handlers. The game's frames take 1–2 s on this renderer, so no close-time code can run here. On a normal machine they do (case C passes on reload).

  That's why closing a tab never relies on the close-time save for anything that matters. The game saves at the moment of an exchange, and that save is now kept at once.

### The original 2-player failure, explained
- **What happened:** player 2's trade and gift were applied and saved at once, but only into Godot's memory. The refresh came before the IndexedDB copy, so the reloaded page read an older copy from before the test hook gave it its materials.
- **What the room did:** it re-sent both exchanges, which that old save didn't list (as designed), and they were applied onto the old, nearly empty pack.
- **The 4-player run:** it got the newer copy, so only the gift needed re-sending, and the pack came out right.

## 4. The fix

`game/scripts/save_game.gd`:
- **`write()`:** on the web, first writes the save text to `localStorage["islander_save"]`, then writes the file as before. localStorage writes are synchronous. If localStorage is full, the file still stands, as before.
- **`read()`:** on the web, reads both copies and takes the one with the later `saved_at`. If one copy is missing or unreadable, it takes the other. `SaveGame.last_source` records which one was used, for tests.
- **`erase()`:** removes both copies, so "Start over" can't bring an old save back from localStorage.
- **Native:** unchanged; the localStorage paths run only on the web.

`game/scripts/main.gd`:
- The page-close save now also listens for `beforeunload`, as well as `pagehide` and `visibilitychange`.
- The test hook (`?savetest=1`) is added.

**What's unchanged:**
- **The save format:** the save file and the cloud save are as before.
- **The cloud checks:** the newest save still wins between this browser and the cloud.
- **Saves already on players' machines:** they're read as before, and the first save after the update creates the localStorage copy.
- **Size:** saves are at most 1 MB (the server's limit); browsers give each site about 5 MB of localStorage.

## 5. Regression tests

### Browser saves, before and after the fix (`perf/run_save_test.cjs`)
Software renderer; the "before" build is the same code with the original `save_game.gd`.

| Case | Before | After |
|---|---|---|
| A: save, reload at once | **FAIL**: read wood 0 (the previous copy) | PASS: read 111 (localStorage copy) |
| C: change without saving, reload (the close-time save) | **FAIL**: 222 | PASS: 333 |
| E: save, close the whole browser at once, open it again | **FAIL**: 222 | PASS: 555 |
| P: the game's close handler, given a `pagehide`, updates the copy | **FAIL**: no copy | PASS: 666 |
| F1–F3: save (as at an exchange), close the tab at once, close the browser, open again | **FAIL ×3**: 222 | PASS ×3: 777, 778, 779 |
| For the record (not pass/fail): a change never saved, then the tab closed | 222 | 779 (the change, 901, was lost: Chrome ran no close handler on this slow page, section 3) |

### Rejoining a room after a trade (`game/tools/trade_test.gd`, the real game, 13/13)
Each new game instance reads the save on disk, like a reopened tab, and is closed abruptly each time.

| Case | Result |
|---|---|
| Rejoin with the up-to-date save | nothing applied again; pack unchanged |
| Rejoin with a **stale** save (from before any exchange) | both exchanges applied **once each**: wood 30→25, iron 0→2, berries 2→5 |
| …and again, with the save that rejoin made | nothing applied again |
| Rejoin with an **empty** save (lost) | a new pack plus each exchange once: iron 2, berries 3, wood 0 (the 5 given can't go below 0); nothing doubled |

### Browser trading with a refresh 1 s after the gift (`perf/run_mp_trade_test.cjs`)
The refresh step now requires the right pack **and nothing applied again**.

| Run | Just before player 2's reload | What the reloaded game read | Refresh step |
|---|---|---|---|
| **Before the fix**, 2 players | IndexedDB: **no save at all** (the game's memory: wood 85, both exchanges) | nothing: a fresh pack; the room re-sent both exchanges onto it (wood 5, iron 0) | **FAIL**: the original failure, reproduced |
| After the fix, 2 players | IndexedDB: no save yet | the **localStorage copy**: wood 85 and both exchanges listed; nothing re-applied | PASS |
| After the fix, 4 players | IndexedDB: a **stale** copy (wood 80, no exchanges) | the localStorage copy (newer): wood 85, both listed; nothing re-applied | PASS |

The trading, gift and other steps passed in all three runs.

### Other checks run after the fix
- **Native smoke test:** 396/396.
- **The game trade test:** 13/13, including the four rejoin cases above.
- **Server:** no code changed in this fix.

Logs and results are in `perf/save_reliability/`.

### Room tests already covering this (MP7)
- An exchange the game didn't acknowledge is sent again on reconnecting, once.
- A save that doesn't list an exchange gets it again.
- A newer save without an exchange has it counted on top, and one with it doesn't count it twice.
- After a server restart, the exchange is sent again and the room's count is right.

## 6. What's left
- **Unsaved changes on close:** a change made since the last save (at most 6 s, or less after any important event) can still be lost when a tab is closed while the page is too busy for the browser to run its close handler. Exchanges are never in that position, since they're saved the moment they're applied.
- **Unsaved changes on reload:** with the fix, the close-time save on a reload is kept (case C).
- **Not tested:** a real GPU, Firefox and Safari (only Chromium here). localStorage is synchronous in all three.
