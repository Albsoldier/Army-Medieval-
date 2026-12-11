# MP5: Cooperative Combat

Branch `claude/multiplayer-mp5-cooperative-combat`, from `main` at `d39dc2e` (the
merge of MP4, PR #93).

Players in a room now fight the same enemies:
- **One set of enemies.** The host's game runs them, with the game's own code
  and AI (10B). Everyone else sees copies that move where the host's do, ten
  times a second.
- **Enemies hunt the whole party.** They go for whoever is closest, any player
  in the room, and spawn near party members too.
- **The room decides every blow.** It works out a player's strike from the
  weapon in their saved game, its reach and its timing; the host's soldiers'
  and defences' blows are capped. Each blow is applied once, and everyone sees
  the same health, flinches and falls.
- **A death is confirmed once**, and its loot goes to whoever struck it.
- **Bites** reach only the bitten player's game, which applies its own block and
  armour, as alone.
- **Everyone's soldiers are shared** (added after the first review): each
  player sees everyone's armies; a guest's soldiers fight the host's enemies
  (each blow checked by the room); the host's enemies attack anyone's soldiers.
- **Camps and purges are the party's** (added after the first review): a raider
  camp wakes when anyone comes near; clearing it is credited to everyone; any
  player can start the host's purge, and everyone hears its waves.
- **Players see each other fight:** swings, blocking, wounds (with health under
  the name) and falls.

**Single player is unchanged.** Nothing here runs without a session.

**Not deployed.** MP5 is tested against a local room server. MP4 is now live and
was checked live in this phase (section 10.4).

---

## 1. MP1–MP4 integration audit

| Part | Found (inspected) | MP5 use |
|---|---|---|
| Git | `main` at `d39dc2e` = PR #93 (MP4) merged; branch made from it; nothing uncommitted | Base |
| MP1 | Rooms, tickets, seats, rate limits, reconnect | Reused |
| MP2 | Movement (the room knows where each player is), looks, remote players drawn as full player bodies (with `swing()`, block pose, hurt flash) | Reach checks; players' swings, blocks and wounds shown on those bodies |
| MP3 | Lobbies, `phase`, host changes | Combat only while playing; a new host takes over the enemies |
| MP4 | **Merged and deployed** (checked live, section 10.4). Shared world; the kit (tools and skills from the cloud save, signed into tickets); the host's clock | The kit now also carries the spear's and sword's tiers and Quick Hands |
| Combat | `main.gd _attack`: one swing hits every enemy in reach for the weapon's damage (`player.gd`, `gear.gd`); `_block`; bites in `_tick_wolves` | Unchanged alone; in a session the swing becomes a request |
| Enemies | `wolf.gd` (grey, timber, dire) and `raider.gd` (raider, chief); spawned at night near you, at camps and in purges; 10B AI chooses targets (`_enemy_target`) | Run by the host's game only; the party added to the targets |
| Archery | **The player has no bow.** Soldier archers shoot (`soldier.gd _shoot`: a drawn arrow, an instant hit) | Their blows go through the room, and the arrow is drawn for everyone |
| Health and death | Each enemy's `hp`, `hurt`, `die`; `_kill_wolf` gives loot (to you, even for your soldiers' kills), experience for your own kills | Health in the room; loot and experience as before, to the right player |
| Authority before MP5 | Each game had its own enemies | – |

## 2. Combat authority architecture

**The room can't run the enemies.** The AI needs the game's world (ground,
walls, buildings, fires, paths) and runs every frame; a Durable Object can't run
Godot. So, like the settlement in MP2:

```
 Host's game (runs the AI)                  GameRoom                              Every game
 es: an enemy appears (id, kind, where) ──▶ registers it, its health ──────── es ─▶ a copy (guests)
 ev: where they are, 10 a second ─────────▶ keeps positions (for reach) ───── ev ─▶ copies move
 bt: enemy e bites player n ──────────────▶ alive? near n? not too often? ─── hb ─▶ only n: block, armour
 ad: a soldier's or trap's blow (capped) ─▶ applies it once ───────────────── eh ─▶ everyone (arrows drawn)
 Any player: at (weapon, targets) ────────▶ weapon from the saved kit, timing,
                                            reach; damage from the game's
                                            numbers; applied once ─── ar ─▶ the striker (loot if it fell)
                                                                    ─ eh ─▶ everyone else; ax: the swing
                                            a death once ────────────── ed ─▶ everyone: it falls
 cs: my health, blocking, down ───────────▶ ────────────────────────────── cp ─▶ shown on my body
```

- **Identity:** each enemy has the room's id, set by the host's game from its
  own range (seat × 10,000,000 + a counter, so a later host's never clash). The
  room refuses a second enemy with the same id or one that has died.
- **Health is the room's.** No game subtracts it itself in a session. The host's
  real enemies and the guests' copies take the room's results: health, the
  flinch and the knock-back.
- **The game's own numbers:** `game/tools/export_combat_table.gd` writes
  `server/src/combat_table.js` from `gear.gd`, `player.gd`, `wolf.gd`,
  `raider.gd`, `soldier.gd`, `upgrades.gd` and `progression.gd`: each weapon's
  damage, reach and time between strikes, each enemy's health, bite and loot.
- **Weapons from the saved kit:** the ticket's kit (MP4) now also carries the
  spear's and sword's tiers and Quick Hands, from the cloud save.
- **A host away, or a new host:** while the host is away the enemies stand
  still, and the room still decides strikes on them. A new host's game turns its
  copies into real enemies with the AI, and carries on (MP4: the world carries on).

## 3. Enemy synchronization

| What | How | Size |
|---|---|---|
| Appearing | `es [id, kind, x·10, z·10]` (positions in tenths of a metre) | 45 B |
| Moving | `ev [id, x·10, z·10, facing·100, state]` for those that moved or changed state, 10 a second | 49 B for one; 184 B for six |
| State | 0 standing (its place round its target), 1 moving, 2 biting (the bite clip plays) | – |
| Hit | `eh [id, damage, health]`: the flinch, knock-back and hurt flash | 51 B |
| Death | `ed id, seat` | 46 B |
| Gone without falling (daylight, far away) | `ex [ids]` | – |
| Joining or reconnecting | the room sends the live enemies with their health (`es … all`) | – |

Guests' copies are the game's own `Wolf` and `Raider`, with the AI off
(`net_proxy`). They glide to the host's positions, play its state, and keep
nothing of their own. Duplicates are prevented by the room's ids, and a guest's
own wolves are removed when the session starts.

## 4. Melee synchronization

1. You swing (`main.gd _attack`): the swing, sound and stamina are at once.
   Every enemy in your weapon's reach is listed. Nothing is subtracted yet.
2. `at {r, w, g}`: request number, weapon (hands, axe, spear, sword), targets.
3. The room checks:
   - you're seated and the session has started;
   - the weapon is in your saved kit;
   - it's not too soon after your last strike: the game's time between strikes
     with Quick Hands, less 30% for network jitter;
   - each target is alive and within the weapon's reach of where the room last
     had you (the game's reach plus 1.6 m).
4. Damage is the weapon's own (the game's table). The room applies it once per
   target.
5. `ar` to you: each hit (damage, health left, whether it fell) and the loot of
   any kill. `eh` goes to everyone else, and `ax` (your swing) shows on your body
   for everyone.
6. Your game shows the hit (number, marker) and adds the experience and the kill
   for your objectives, as alone.

**Blocking** stays each player's own. A bite passed to you is stopped by your
block and shield (`_block`, 12D shields included) and reduced by your armour,
exactly as alone; your block pose shows on your body for everyone (`cs`).

## 3b. Soldiers: everyone's armies, shared

| What | How |
|---|---|
| Seeing them | each player's game sends its own soldiers (`so`): those that moved, struck or were hurt, four times a second, and the whole army every two seconds. Each row: id, kind, place, facing, state (standing, moving, striking), health %. The room passes them on (`sp`) and keeps the latest, so a newcomer gets every army on joining; a player who leaves takes theirs with them |
| Drawn as | the game's own `Soldier` models with the AI off: they walk where their player's game says, strike when it does (the room's `eh` names the soldier), flinch when hurt |
| Fighting | a guest's soldiers go for the host's enemies (their copies) with the game's own soldier AI; each blow goes to the room (`ad`, naming the soldier), which checks it (6) and applies it once |
| Being attacked | the host's enemies choose between players and everyone's soldiers (the closest); a bite on a soldier is checked by the room against where that soldier is (`bt` with the soldier) and reaches only its player's game, which hurts it (it can fall, as alone) |
| Kills | a soldier's kill is its player's: the loot, as alone, and the kill counted for that soldier's rank |

## 5. Archery synchronization

The only bows are the soldier archers' (the player has none). An archer's hit is
instant in the game, and the arrow is drawn flying to its target.

- Archers' hits (anyone's: 3b) go to the room as blows (`ad`, source "archer",
  naming the archer and where it was shot from), checked and numbered.
- The room applies each once. It tells everyone `eh` with the arrow's origin,
  and every game draws the arrow from there to the enemy.
- A copy (`r`) is applied once; a blow above what that archer can do, from out
  of its reach, or sooner than it can shoot again is refused (6).
- Everyone sees the archer itself too (3b), drawing and loosing.
- There is no flying projectile to track: as in the game, the hit is instant.

## 6. Damage validation and security

| Check | How | Refusal |
|---|---|---|
| Authentication, membership, identity | MP1's seat; the attacker is the socket's player, never named in the message | – |
| Weapon availability | from the kit signed into the ticket (the cloud save) | `no_weapon` |
| Cooldown and timing | the game's time between strikes, with Quick Hands, less 30% | `too_soon` |
| Range | the weapon's reach + 1.6 m from the room's last position for you | target missed |
| Target identity | registered, alive | target missed |
| Damage | the room's (the weapon's); a player can't send one (`unknown_field`) | – |
| Enemy health | the room's; a dead enemy takes no more; a death once | – |
| Duplicate events | request numbers: the same again gets the same answer, an older one `old_request` | – |
| Bites | only from the host; the enemy alive, within 3 m of the player, at most every 0.9 s; the damage the enemy's own | `bite_too_far`, `bite_too_soon`, `not_host` |
| Soldiers' blows (anyone's) | from a soldier the room has seen in that player's army; no more than that kind can do (`soldier.gd`, with inspiration and rank); within its reach of the enemy (from where its player's game last said it was) + 2 m; no sooner than 60% of its time between strikes; numbered per player | `no_such_soldier`, `bad_blow`, `out_of_reach`, `too_soon` |
| Defences' blows (traps, boiling oil) | only from the host (they're the settlement's); at most 7 | `bad_blow` |
| Bites on soldiers | only from the host; that soldier within 3 m of the enemy; the enemy's own damage | `no_such_soldier`, `bite_too_far` |
| Party news | only from the host; known kinds only | `not_host`, `bad_news` |
| Another player's health | never changed by anyone else: a bite reaches only the bitten game | – |
| Enemy registry | only the host; at most 64 at once; no reused or dead ids | ignored |
| Players outside the room | can't send anything before authenticating (MP1) | – |

## 7. Enemy AI coordination

- **One AI.** Only the host's game runs it (10B, unchanged). A guest's game runs
  no enemies: its own are removed when the session starts and it spawns none.
- **The party as targets:** the host's AI adds the other players (where they
  are, whether down) to what each enemy chooses between, by the game's own
  rule (the closest).
- **Spawning:** half the night's wolves spawn near another player, so everyone
  meets them.
- **Camps:** a raider camp wakes (its guards come out) when anyone in the party
  comes within 56 m of it, not only the host, and goes back to sleep when
  everyone has gone. Spotting it (and its small experience) happens in the
  host's game only; the others are credited when it's cleared (8).
- **Purges:** any player can start one at the host's vault (the host's game
  checks the vault's gold and the once-a-day rule, as always); its waves come as
  ever, and everyone hears them (`nw`: begun, each wave and its side, the end).
- **Thinking near others:** enemies near any player think as often as those near
  the host (10F's far-away slow-down counts the party).
- **The host down:** its game keeps running the fight while its own survivor is
  dead or a menu is open, so the others aren't left with frozen enemies (found
  in the browser test, fixed). A dead host isn't a target.
- **Sent, not computed elsewhere:** only positions, facing, a three-value state,
  bites and blows go out, not the AI's internal choices.

## 8. Death and reward handling

| Case | Who gets what |
|---|---|
| A player's killing blow | that player: the enemy's own loot (from the room), its experience and the kill for objectives (from their game, as alone) |
| Two players' blows at once | the room applies them in turn; the one that brings it down is the killing blow; the other is told it missed (it was already down) |
| A player's soldiers | that player, as alone (the loot; no experience), and the kill counted for that soldier's rank |
| The host's defences | the host, as alone |
| A camp cleared | the whole party: each player's game credits it (the camp counted as cleared, its experience once a day, the quest's step), as when clearing it alone |
| A purge held | the host, as alone (the gold and spoils are the vault's); everyone is told |
| After death | no more blows (`missed`); the death is told once; everyone plays its fall and removes it |

No new loot, experience or reward was added; these are the game's existing ones.

## Files created and modified

| File | Change |
|---|---|
| `server/src/combat.js` | **New.** The room's combat rules |
| `server/src/combat_table.js` | **New, generated.** The game's weapons, enemies and loot |
| `server/src/room.js` | Enemy registry, strikes, bites, soldiers' blows, deaths once, combat states, snapshot on joining |
| `server/src/mp.js` | The combat messages' validation; the kit also carries the spear's and sword's tiers and Quick Hands |
| `server/test/combat.test.js` | **New.** Unit tests (and `world.test.js` updated for the longer kit) |
| `server/scripts/mp-load-test.mjs` | Combat scenarios (2/4/8 at once, rules, load) |
| `game/scripts/shared_combat.gd` | **New.** The game's side: the host's enemies registered and sent, guests' copies, strikes, results, bites, deaths, combat states, host changes |
| `game/scripts/main.gd` | Attacks through the room; the party as the enemies' targets; guests run no enemies; the host keeps running them when down; bites, kills and loot; the dev kit; test hooks |
| `game/scripts/wolf.gd`, `raider.gd` | The room's id; blows routed to the room and its results applied; a copy mode (no AI) |
| `game/scripts/soldier.gd` | An archer's blow marked as one (for the arrow); the striking soldier named; a copy mode (no AI) for others' soldiers |
| `game/scripts/shared_world.gd` | A guest's request to start the purge |
| `game/scripts/shared_props.gd` | The host's clock sent at once when it jumps |
| `game/tools/export_combat_table.gd` | **New.** Makes `combat_table.js` from the game |
| `game/tools/combat_test.gd` | **New.** Godot test |
| `perf/run_mp_combat_test.cjs` | **New.** Browser test |

## 9. Performance measurements

Local measurements are on this machine (4 cores) against `wrangler dev --local`,
the Worker's own code, not Cloudflare. Browser figures are on a software
renderer, not a GPU.

| Measure | Result |
|---|---|
| A strike's answer (room, local), p50 / max | 2 players 4.4 / 4.5 ms; 4 players 3.9 / 6.3 ms; 8 players 9.1 / 12 ms (all striking at once) |
| Enemy updates | 10 a second, only those that moved or changed state |
| 24 enemies moving, sent to 7 players | every update reached every player (30 of 30 in 3 s); **5.2 KB/s per player** |
| One enemy's update | 49 B (184 B for six in one message) |
| A strike | 55 B up; 66 B back; 51 B to each other player (`eh`) and 28 B for the swing (`ax`) |
| A death | 46 B to everyone, once |
| A bite | 35 B from the host; 47 B to that player only |
| A soldier's or trap's blow | 64 B from the host; 51 B (plus the arrow's origin) to everyone |
| A player's combat state | 35 B, only when health, blocking or being down changes, at most 4 a second |
| Database writes | none (enemies live in the room: in memory, and in its storage when they appear, are struck or die) |
| Enemies at once | up to 64 a room (the game spawns at most 6 wolves at night, plus camps and purges) |
| Download | one new script (`shared_combat.gd`, 14 KB) |

**Browser fights** (local, software renderer): one dire wolf brought down by 2, 4
and 8 players in one or two rounds. The pages ran at under a frame a second (8
software-rendered games on 4 cores), so in-game timings there are this
machine's frame times; the room answered in milliseconds throughout.

## 10. Tests with 2, 4 and 8 players

Local means the room server on this machine; deployed means the live Worker.
**MP5 isn't deployed, so every combat result is local** (10.4: what was checked
live).

### 10.1 Room server (Node clients, local)

| Run | Result |
|---|---|
| Server unit tests (3 new: weapons from the kit with the game's numbers, blows and deaths once, message validation) | **65/65** |
| Full suite, MP1–MP5 | **154/154** (127 from MP1–MP4, 27 new) |

| Brief item | Check | Result |
|---|---|---|
| 2 / 4 / 8 players on the same enemy at once | `same_enemy_at_once_2/4/8` | PASS: one killing blow, the others too late; the death told once to each; its loot once |
| Fighting together | `blows_add_up_2/4/8` | PASS: six spear blows of 5 for 26 health, with 2, 4 and 8 players |
| Enemy state to everyone | `enemy_reaches_everyone_N`, `enemy_moves_for_everyone_N` | PASS: health 10 for all; 10 of 10 updates to each |
| Sword, spear, axe, hands | `weapon_from_saved_kit` | PASS: sword −10; a spear and an axe not in the saved game refused |
| Cooldown, range, target | `strikes_checked` | PASS: too soon, 35 m away, no such enemy |
| Duplicate and invalid requests | `duplicate_and_forged_strikes` | PASS: the copy changed nothing; older refused; damage from a player refused |
| Enemy death | `no_blows_on_the_dead` | PASS |
| Player damage | `bites_checked` | PASS: the bite (14) to that player only; too soon, too far, a guest's: refused |
| Archery and defences | `soldiers_blows_checked` | PASS: the arrow's blow (3) with its origin; the copy not applied; 50 refused |
| Combat states | `combat_states_passed_on` | PASS |
| Reconnection during combat | `reconnect_mid_fight` | PASS: back with the live enemy at its health; the dead and gone not sent |
| Load | `enemy_stream_24_to_8` | PASS |
| Everyone's soldiers (added) | `soldiers_seen_by_everyone`, `soldiers_leave_with_their_player` | PASS: a player's army reaches the others and a newcomer; gone with its player |
| A guest's soldiers' blows (added) | `guest_soldiers_blows_checked` | PASS: a legionary's blow applied; too soon, out of its reach, more than an archer can do, an unknown soldier, a guest's "trap": refused |
| A soldier's kill (added) | `army_kill_is_its_owners` | PASS: told once to all, as that player's army's, naming the soldier |
| Bites on soldiers (added) | `host_enemies_bite_guest_soldiers` | PASS: to its player's game; too far refused |
| Party news and purge requests (added) | `party_news_and_purge_requests` | PASS |
| Full room, duplicate joins | MP1–MP3's checks in the same suite | PASS |

### 10.2 The game (Godot, native, against the local server)

| Test | Result |
|---|---|
| New combat test (`tools/combat_test.gd`), the real game as host and as guest | **14/14** |
| MP4 shared world / MP2 sync / MP2 shared settlement / MP1 network | 15/15, 24/24, 15/15, 10/10 |
| MP3 lobby | 14/14 (13/14 once in an earlier full run: below) |
| Dialogue / objectives / progression | 13/13, 38/38, 61/61 |
| Smoke test: single player; `--mp=1` with no server | 396/396 each |

The combat test checks:
- **The game as host:**
  - its dire wolf reaches the guest;
  - its own attack goes through the room (health 26 until the answer, then 16);
  - the guest's two sword blows bring the host's wolf down, once, with the loot to the guest and not the host;
  - a wolf beside the guest goes for the guest, and the bite (12) reaches the guest;
  - its archer's arrow is shown with its origin;
  - its health reaches the guest.
- **Soldiers, camps and purges (added):** the host's archer reaches the guest;
  the guest's soldier is shown in the host's game and the host's wolf goes for
  it (the bite reaches the guest); a raider camp 274 m from the host wakes when
  the guest comes near, its raiders sent to the guest; the guest's own legionary
  brings down the host's raider through the room (14 blows), with the loot to
  the guest and the kill counted for the legionary; a camp cleared by the party
  is credited in the guest's game.
- **The game as guest:**
  - its own wolves go when the session starts, and the host's enemy is shown and moves;
  - its sword kills it through the room, with loot and experience, and the host is told;
  - a raider's bite (14) hurts it;
  - holding block, a bite does no harm and costs stamina.

In an earlier full run, the lobby test's one failure was its public lobby missing from the first page of
the public list. The full room suite had just made dozens of public test rooms,
which stay listed for up to 6 minutes, 20 to a page. Run again on their own, it
passed both times. MP5 doesn't touch the lobby list.

### 10.3 Browsers: 2, 4 and 8 players (local)

`perf/run_mp_combat_test.cjs`: one headless Chromium per player, release web
build, software renderer. Player 1 makes the room (host); the others join with its
invitation. Through the test-only `?nettest=1` hook: swords, night, a wolf by the
host, step up to the nearest enemy, strike with the game's own attack.

| Players | Sword in everyone's kit | Dire wolf seen by all | Struck together: falls once | Host's wolf bites a guest | Refresh mid-fight |
|---|---|---|---|---|---|
| 2 | PASS | PASS | PASS: 3 blows over 2 rounds; fell once for both; loot to 1 | PASS | PASS |
| 4 | PASS | PASS | PASS: 3 blows in 1 round; fell once for all 4; loot to 1 | PASS | PASS |
| 8 | PASS | PASS | PASS: 3 blows in 1 round (the other 5 were too late); fell once for all 8; loot to 1 | PASS | PASS |

Run again after adding shared soldiers, camps and purges: every step passed for
2, 4 and 8 players, plus a new step: the host and player 2 each recruit a
soldier, and every player sees both (each sees the other's; everyone else both).

The 4-player run was repeated after the clock fix (below), passing every step.
MP4's gathering, MP2's sync and MP3's lobby browser tests, on the same build: PASS.

**Found by the browser tests, fixed:**
- **The host's death froze every enemy:** with the host's death screen up, its
  game stopped running the enemies for everyone. It now keeps running them while
  its survivor is down or a menu is open.
- **A guest's sword not yet in its kit:** the kit was refreshed before the shared
  world had arrived and the refresh was skipped. It no longer waits for that.
- **A sudden clock change reached guests up to 15 s late:** for example, night
  set straight after joining. The host now sends its clock at once when it jumps.

### 10.4 Deployed (the live Worker)

- **MP4 is now live** (PR #93 deployed). Its gathering checks ran against the
  live Worker with real accounts: **27/28** the first time. `place_searched_once`
  failed: the other players were told of the search, but neither searcher's own
  answer arrived within 5 s. Run again, the same scenario passed 15/15. The room
  sends the answer before telling the others, so I can't explain it from the
  logs; it was seen once and didn't recur. These runs registered more test
  players in your `players` table.
- **MP5 is not deployed**, so no combat was checked live.

## 11. Screenshots

In `perf/multiplayer_mp5/browser/` (browser, software renderer, `?perf=1` overlay
on). The fights are at night (wolves hunt only then), so the scenes are dark.

| Screenshot | Shows |
|---|---|
| `combat4b-host-fight.png` | The host (71/100 after the dire wolf's bites) with the party round the wolf, night |
| `combat4b-guest-fight.png` | A guest's view at the same moment: night too (the host's clock), another player's health under their name ("41%") |
| `combat4-host-after.png` | After the kill: "Tester brings down the dire wolf." on the others' screens |
| `combat8-host-fight.png` | 8 players: the dire wolf's bite on the host ("−30") |
| `combat2-*`, `combat8-host-after.png` | The same with 2 and 8 players |

## 12. Known limitations

- **Not deployed.** Every combat result is local; merging deploys it (CI).
- **The host's game runs the enemies.** If the host's connection is slow or
  drops, enemies stand still for everyone until it's back (strikes on them still
  work). A real fix is a server that runs the AI (13).
- **Each player's game says where its soldiers are.** The room checks their
  blows against those places, the soldiers' reach, timing and damage, but a
  modified game could misreport where its soldiers stand.
- **The purge's rewards stay the host's** (the vault's gold and spoils), as the
  vault is the host's settlement's; others are told and can fight.
- **Soldiers far from everyone** still walk with their player's game; only those
  in a session's armies (at most 60 per player) are shown.
- **No player bow:** the only archery is the soldiers'.
- **Blocking and armour are each player's own game's** (as health is): the room
  checks the bite, not whether a block was held.
- **The kit is as of the last cloud save** (as in MP4): a sword made since counts
  once the game has saved (it sends a fresh ticket then).
- **One live gathering check failed once** (10.4) and didn't recur.
- **Software renderer only;** in-game browser timings are this machine's frame times.

## 13. Recommendations for MP6

1. **Deploy and verify:** merge, let CI deploy, then run the combat scenarios
   against the live Worker. They need test accounts whose cloud saves hold a
   sword (on the live Worker the kit comes only from the save), so the script
   should upload such a save for each test account first; that isn't written yet.
2. **A dedicated simulation server**, if enemies must keep moving when the host
   drops: a headless Godot build of the game's AI, per room, on a container
   service (Cloudflare Containers or a small VM), with the Durable Object as the
   gate that checks players and relays, as now. It needs: a server build of the
   world and AI, about 50–100 MB of memory and part of a CPU core per busy
   room, and a way to start one per room.
3. **Show the room's numbers on screen** for everyone, not only the striker:
   damage on others' blows, enemy health bars.
