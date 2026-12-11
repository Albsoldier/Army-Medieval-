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

## 5. Archery synchronization

The only bows are the soldier archers' (the player has none). An archer's hit is
instant in the game, and the arrow is drawn flying to its target.

- The host's archers' hits go to the room as blows (`ad`, source "archer", with
  where it was shot from), capped and numbered.
- The room applies each once. It tells everyone `eh` with the arrow's origin,
  and every game draws the arrow from there to the enemy.
- A copy (`r`) is applied once; a blow above the largest any soldier or defence
  can do is refused.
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
| Soldiers' and defences' blows | only from the host; at most 7 (the most the game can do); numbered | `bad_blow`, `not_host` |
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
| The host's soldiers or defences | the host, as alone (`_kill_wolf`: loot to the host, no experience) |
| After death | no more blows (`missed`); the death is told once; everyone plays its fall and removes it |

No new loot, experience or reward was added; these are the game's existing ones.

## 9. Performance measurements

PERF_PLACEHOLDER

## 10. Tests with 2, 4 and 8 players

TESTS_PLACEHOLDER

## 11. Screenshots

SHOTS_PLACEHOLDER

## 12. Known limitations

LIMITS_PLACEHOLDER

## 13. Recommendations for MP6

NEXT_PLACEHOLDER
