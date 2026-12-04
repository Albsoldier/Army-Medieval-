# Phase 9B: spear and shield combat animations

**Branch:** `claude/combat-9b-spear-shield`
**Base commit:** `68a5e1d` ("Merge pull request #70 from Albsoldier/claude/combat-9a-melee"), the head of `main` when the phase started. Phase 9A is merged into it (#70 merged), so this phase builds on 9A's baked clips rather than repeating them.

**Comparison switch:** `?spearShieldAnimations=0` (or `--spearShieldAnimations=0` natively) brings back the spear and shield exactly as 9A left them. `?combatAnimations=0` still turns off all combat clips (9A and 9B). The game's numbers are identical in every mode; see "Gameplay values".

Nothing has been merged and there is no pull request. The work stops here for review.

---

## What was already there (inspected, not assumed)

| | What the game had (9A, on `main`) |
|---|---|
| **Models** | Spears: `spear_pilum.res` (legionary), `spear_officer.res` (centurion), `spear_lance.res` (cavalry) and five player tiers (`spear_wooden` … `spear_gilded`). Each is one mesh along +Y, gripped at the origin: about 0.53 m behind the hand, 1.3 m ahead. Shields: `scutum.res`, `scutum_centurion.res`: 0.52 × 0.86 m, face toward +Z. **Not changed.** |
| **Skeletons** | Legionary, centurion and the player's ranger share the 65-bone humanoid rig. Archers and cavalry use the adventurer rig. **Not changed.** |
| **Attachment points** | The hands are `BoneAttachment3D` followers on `hand_r` / `hand_l` (aliased from `Palm.R` / `Palm.L`). **Kept as they are.** |
| **Spear and shield placement** | They followed the hands' **positions** but kept **fixed angles**: the spear always `turn * Basis(X, π/2 − 0.3)`, tipped 17° up; the shield always `turn * Basis(Y, 0.35)`, or square in a shield wall. During 9A's thrust the arm moved but the spear stayed parallel to itself, and the shield never turned. |
| **9A spear clips** | `thrust` and `spear_guard` on the shared rig, used by legionaries and centurions (and by the player with a spear, the left fist in front as if holding a shield, though the player carries none). |
| **Soldier combat events** | `soldier.tick()` → `_strike()` (damage applied instantly), `soldier.hurt()` (a wolf's bite), `_engaged` (a target in sight). Soldiers have no blocking mechanic: a bite always does its harm. |
| **Player** | Right mouse blocks (#69): a frontal blow costs stamina instead of health. The player has a spear but no shield. With the spear, the guard pose was 9A's `spear_guard` and the block pose was the sword's `block`. |
| **Multiplayer** | None: there is no real-time multiplayer to keep in step. |

---

## What was added

### Spear and shield clips (`scripts/combat_anims.gd`)

Eleven more clips are baked by 9A's method on the shared rig: the rig's Idle, weight on the pelvis, torso twist, bend and lean through the spine, the head held steady, and two-bone IK for each arm. They're baked once and shared by every character on the rig. They're ordinary `Animation` resources in the same AnimationLibrary.

**What's new in the clips:** each key also says which way the **spear** points (the right hand's Z) and which way the **shield** faces (the left hand's Z). The game then hangs the spear and shield on the hands, so they move with the arms (see "Attachment").

Legionaries and centurions (spear and shield):

| Clip | Length | What it is |
|---|---|---|
| `ss_guard` | 2.5 s, loop | **Defensive stance.** Shield up in front of the chest, a little turned (face 17° to the left), knees eased, weight down 5 cm. Spear at the right hip pointing forward, tipped 17° up, past the shield's right edge. It breathes with the rig's Idle. |
| `ss_wall` | 2.5 s, loop | **Shield-wall stance.** Square on, lower and tighter (weight down 7 cm). The spear is more level (9° up). Used when the group's formation is "shield wall", as 9A squared the shield then. |
| `ss_thrust` | 0.6 s | **Underarm thrust.** Preparation: drawn back 20 cm at the hip, torso turned −24°. Strike: driven 76 cm forward with the hips (torso +16°, weight 9 cm forward), the spear levelling to 7°. The **shield turns aside** (its face from 17° to 30° left) and eases outward to open the line. Then recovery to guard. |
| `ss_thrust_high` | 0.66 s | **Overhand thrust** (the alternate). Preparation: the spear raised above the right shoulder, level. Strike: driven down and forward over the shield's rim (19° down), the chest bending 12° into it. The shield stays up. Then recovery. |
| `ss_block` | 0.5 s | **A blow on the shield.** The shield is knocked back and up toward the body (torso −16°, leaning back 6°, weight back 6 cm), then braced forward, then back to guard. |
| `ss_raise` | 0.45 s | **Shield raise.** From the march (the rig's Idle arms) to the guard. The shield lifts a little past the guard height, then settles. |
| `ss_lower` | 0.45 s | **Shield lower.** From the guard back to the march. |

The player (a spear in **both hands**, no shield). The left hand is worked out from the right: on the haft, 36 cm ahead of the right hand's grip.

| Clip | Length | What it is |
|---|---|---|
| `sp2_guard` | 2.5 s, loop | Spear held across the body in both hands, the point forward-left and up. |
| `sp2_thrust` | 0.6 s | Drawn back at the hip, then driven forward with both hands and the hips. |
| `sp2_thrust_high` | 0.66 s | Raised over the right shoulder, then driven down and forward. |
| `sp2_block` | 1.6 s, loop | The haft held across at chin height in both hands, the body leaning back. |

**Weight (`"w"`).** The raise and lower blend each key with the rig's own Idle (0 → 1 → 0). The arms come up from where the march holds them, not from a pose they jump into.

### How the game plays them

| Who | When | Clip |
|---|---|---|
| Legionary, centurion | An enemy in sight and standing still, coming from the march | `ss_raise`, then `ss_guard` (or `ss_wall` in a shield-wall formation) |
| | Striking (the existing `_strike`, same moment, same damage) | `ss_thrust` and `ss_thrust_high` **in turn** |
| | Bitten (the existing `hurt`, same damage), standing | `ss_block`, the blow taken on the shield (look only: the harm is unchanged) |
| | The fight over, standing | `ss_lower`, then Idle |
| | Moving | Run as before. The spear and shield ease back to their usual angles. |
| Player with a spear | Near a fight, standing | `sp2_guard` |
| | Attacking (the existing `swing`) | `sp2_thrust` and `sp2_thrust_high` in turn |
| | Blocking (right mouse, the existing block), standing | `sp2_block`. Walking while blocking plays Walk, as in 9A. |
| Cavalry, archers | — | Unchanged. They're on the other rig; the cavalry lance is procedural, from the saddle. |
| Raiders | — | Unchanged: their own rig, and they carry no spear and shield. |

### Attachment: spear and shield on the hands

- **Spear:** `CombatAnims.spear_basis(hand)` lays the haft along the hand's Z. That's the same convention the player's sword uses in 9A, so the haft runs through the fist. Soldiers place it at the hand follower's position, as before. The player uses 9A's grip (`_hand_grip()`, read from this frame's skeleton pose).
- **Shield:** `CombatAnims.shield_hold(hand, offset)` faces the shield along the left hand's Z, flattened to stay near upright. It keeps the **same offset from the hand that 9A used** (5 cm aside, 21 cm up, 14 cm forward), now in the shield's own axes.
- **Easing:** `CombatAnims.hold_weight(clip, time)` says how much the pieces hang on the hands (1) or at their old angles (0). It's 1 throughout these clips, rises through the raise and falls through the lower, matching the arms. Each soldier eases toward it at 6 per second, so moving off or stopping blends instead of snapping.
- **Outside these clips:** (idle, run, work, cavalry, archers) the spear and shield are placed **exactly as before**. With `?spearShieldAnimations=0`, always as before.

**No model was changed and no attachment point was corrected.** The existing bone followers and offsets were enough.

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/combat_anims.gd` | The `SS_CLIPS` (11 clips) and their guards. The `spear_shield` switch. `has_spear_shield`, `spear_basis`, `shield_hold`, `hold_weight` (cached per clip), `hold_moves`, `blend`, `SHIELD_OFFSET`. The baking takes a two-handed grip (`"two"`) and the Idle weight (`"w"`). The cache key includes the switch. **The 9A clips are unchanged.** |
| `game/scripts/soldier.gd` | `_ss`, `_hold` and `_strikes`. `_strike` alternates the thrusts. `hurt` plays the blow on the shield. `_animate_spear_shield` handles raise, guard or wall, and lower. Spear and shield are hung on the hands as `_hold` says. **Damage, cooldowns, targeting and movement are untouched.** |
| `game/scripts/player.gd` | `_ss` and `_thrusts`. The spear guard, the two thrusts in turn and the spear block. The spear on the grip (eased by 9A's `_align`). |
| `game/scripts/main.gd` | The `?spearShieldAnimations=0` switch (URL or command line), set before any character is made. |
| `game/tools/pose_lab.gd` | The 9B clips for `--who=legionary` and `--who=spear` (the player). The animation is now **held still while a frame is drawn**: before, the clip kept playing between the seek and the capture, so the body could be drawn a few frames later than the weapon was placed. `--measure` adds the CLIP check (haft through the shield, shield in front of the chest). |
| `game/tools/combat_shots.gd` | New sequences: `spear_block`, `legionary_duel`, `shield_hit`, `shield_wall` and `raise_lower`. `--only=` runs just the named sequences. The soldiers' close-ups are filmed in the open, held where they're put, with the camera on them. The player spear shot is side-on with no one in front. |
| `game/tools/smoke_test.gd` | The 9B checks in both modes. The 9A legionary check accepts 9B's thrust names. |
| `perf/spear_shield/` | Evidence: pose strips, before/after sequences and comparisons, close-ups, browser screenshots and results, the web benchmark. |

---

## Screenshots and recordings

Each "recording" is a strip of frames taken from the running game, left to right and top to bottom. Pose strips are in `perf/spear_shield/pose_*`; in-game sequences are `after_*` / `before_*`, and `compare_*` puts **before (top) over after (bottom)**.

| What | Files |
|---|---|
| Legionary guard, thrust, overhand thrust, wall, block, raise, lower (front ¾ and side) | `pose_legionary_ss_*_front.jpg`, `pose_legionary_ss_*_side.jpg` |
| 9A's legionary `thrust` and `spear_guard`, for comparison | `pose_legionary_thrust_*.jpg`, `pose_legionary_spear_guard_*.jpg` |
| Player two-handed spear: guard, thrust, overhand thrust, block | `pose_spear_sp2_*_front.jpg`, `pose_spear_sp2_*_side.jpg` (9A: `pose_spear_thrust_*`, `pose_spear_spear_guard_*`) |
| A legionary fighting a wolf (three seconds, thrusts low and high) | `compare_legionary_duel.jpg`; close-ups `before_/after_legionary_duel_closeup.jpg` |
| A blow on a centurion's shield | `compare_shield_hit.jpg` |
| A shield wall of five facing wolves | `compare_shield_wall.jpg` |
| Shield raised as a wolf comes, lowered when it's gone | `compare_raise_lower.jpg` |
| The player's spear thrusts and spear block | `compare_spear.jpg`, `compare_spear_block.jpg` |
| Eight soldiers fighting three wolves (9A's sequence) | `compare_soldiers.jpg` |
| Browser (WebGL 2) | `browser-new-*.jpg`, `browser-old-*.jpg` |

### Before and after

- **Before (9A):** during the thrust the arm moves and the spear slides with it, always parallel to itself, tipped 17° up. It never levels for the strike or points where it's driven. The shield keeps one angle whatever the arm does. Every strike is the same underarm thrust. A bite plays nothing. Standing to fight is a cut from the march straight into the guard.
- **After (9B):**
  - The spear lies along the hand: it levels as it's driven, and in the overhand thrust it's raised level over the shoulder and driven down over the shield's rim.
  - The shield faces where the forearm turns it: it opens aside as the spear goes through, jolts back when bitten, and squares up in the wall.
  - The strikes alternate low and high.
  - The shield is raised when a fight starts and lowered when it ends.
  - The player holds the spear in both hands and blocks with the haft across.

---

## Performance

All measurements are on this machine's **llvmpipe, a software renderer, not a GPU**. Absolute frame times are far slower than on any graphics card; the comparisons between modes are what count. **A GPU benchmark wasn't possible here.**

### Per-soldier cost (script)

9B adds a little script work per soldier per frame: choosing the clip and hanging the spear and shield on the hands (one basis built, one `looking_at`, a blend while easing). `soldier._animate` was timed directly with 40 legionaries and centurions on guard: the best of 5 × 50 frames, three runs each (`perf/spear_shield/anim-cost.txt`).

| Mode | µs per soldier per frame |
|---|---|
| 9B | 8.6 / 7.2 / 7.3 |
| `?spearShieldAnimations=0` (9A) | 4.8 / 4.6 / 4.5 |

That's **about +3 µs per soldier**: roughly 0.1–0.15 ms per frame for 40 soldiers natively, and perhaps two to three times that in the browser's GDScript.

A first version cost 8–14 µs. The clip-name test is now looked up once per clip, and the playback position is read only during the raise and the lower.

### A fight of 40 soldiers

`tools/combat_shots.gd --perf-only`: 40 legionaries and centurions all fighting 12 wolves, all 40 in combat clips. Two runs per mode, alternated (`perf/spear_shield/crowd-perf.txt`).

| Mode | Process ms (median / p90) | Draw calls (median) |
|---|---|---|
| 9B | 468 / 508, 487 / 532 | 461, 430 |
| `?spearShieldAnimations=0` | 496 / 553, 532 / 591 | 443, 475 |

**Within run-to-run noise.** The software renderer is dominated by drawing. Draw calls are unchanged: the spear and shield are still drawn by 4E.5's KitBatcher, one MultiMesh per kind of piece. Moving them on the hands changes only the transforms the batcher reads.

### Baking (load time)

The clips are baked once per session, the first time a character on the rig appears.

| | 9B (18 clips) | 9A (7 clips) |
|---|---|---|
| Native | 176–223 ms | 63–86 ms |
| Browser (WebGL 2, software) | 216.9 ms | 93.3 ms |

That's **about +120–140 ms, once**, during loading.

### Memory and model complexity

- **Unchanged:** meshes, skeletons, bones, materials and draw calls.
- **Added:** eleven more baked clips, held once per rig and shared by every character on it. Each has one rotation track per bone the rig's Idle moves or the clip turns, plus the pelvis's position track, at 30 frames a second.
- **Video memory:** the browser benchmark reports identical video memory in every scene (below).

### Browser benchmark

Chromium, WebGL 2 over ANGLE on llvmpipe (software). It ran `?bench=1&combatbench=1`: the usual scenes plus `melee_30`, thirty soldiers fighting (`perf/spear_shield/web-bench-*.json`).

| Scene | 9B: frame ms avg / video memory | 9A mode: frame ms avg / video memory |
|---|---|---|
| melee_30 | 729 / 56.4 MB | 686 / 56.4 MB |
| empty_area | 801 / 50.1 MB | 740 / 50.1 MB |
| forest | 1078 / 50.2 MB | 1121 / 50.2 MB |
| village_30_soldiers | 856 / 69.4 MB | 825 / 69.4 MB |
| night_village_30_soldiers | 955 / 69.4 MB | 889 / 69.4 MB |
| area_transitions | 907 / 58.5 MB | 941 / 58.4 MB |

- **melee_30:** +6 %.
- **empty_area** (no soldiers at all): +8 %.
- **forest** and **area_transitions:** faster with 9B.

So the differences are the drift of a ~1 fps software run, not the clips. **Video memory is identical.** Load time was 18.2 s against 18.8 s.

### Download

`index.pck` gzipped is **9,228,655 B**, about **+8 KB** against 9A's build (9,220,462 B). That's scripts only.

---

## Test results

### Smoke test (`tools/smoke_test.gd`)

| Mode | Passed | 9B checks |
|---|---|---|
| Default | **378 of 378** | Player spear: `sp2_thrust` and `sp2_thrust_high` in turn. Legionary: `ss_thrust` and `ss_thrust_high` in turn. A bite plays `ss_block` and does **exactly the harm it did** (0.5 of 0.5). On guard, the spear lies along the hand (0.999 of 1). Spear damage and cooldown unchanged. |
| `--spearShieldAnimations=0` | **378 of 378** | The 9A thrust for both, no spear-and-shield clips on the rig, the same damage and harm. |
| `--combatAnimations=0` | **377 of 377** | As before 9A: the old slash, no flinch. The 9B check is skipped, as there are no combat clips. |

The three grass checks that failed on `main` in 9A's runs passed in these runs.

### Gameplay values

The same blows were measured in the game in both modes (`perf/spear_shield/after-values.txt`, `before-values.txt`). They are **identical**:

| | 9B | `?spearShieldAnimations=0` |
|---|---|---|
| Player spear | damage 3, cooldown 0.45 s, stamina 100 → 88 | the same |
| Player sword | damage 10, cooldown 0.3 s, stamina 100 → 94 | the same |
| Legionary strike | damage 1, cooldown 0.8 s | the same |

Hits stay instant and in reach (`main._attack`, `soldier.tick`). Blocking (`main._block`) wasn't touched. AI, movement, saves, the backend and networking weren't touched.

### Clipping and hand alignment

`tools/pose_lab.gd --who=legionary --measure` checks every sampled frame of every clip (`perf/spear_shield/clip-check.txt`):

- **The spear never passes through the shield:** 0 of 40 points along the haft are inside the board in any frame.
- **The chest stays behind the shield:** 0.26–0.40 m behind the board in all 9B clips.
- **The spear is along the hand:** the haft's direction matches the right hand's Z (0.999, smoke check). The skeleton pose and the bone follower agree exactly (`follower_z` = `skeleton_z`, checked while debugging).
- **The shield keeps 9A's offset** from the left hand.

The pose strips show no clipping from the front three-quarter or the side. The two-handed player clips keep both fists on the haft.

### Transitions

A soldier made to engage, then disengage, plays `ss_raise`, `ss_guard`, `ss_lower` and then `Idle`. Meanwhile the spear and shield's hold goes 0 → 0.31 → 0.83 → 1.00 and back 1.00 → 0.69 → 0.17 → 0, with no jump.

In the in-game sequences the following were all seen without snapping:
- guard ↔ thrust ↔ overhand thrust;
- a bite ↔ guard;
- march ↔ raise ↔ guard ↔ lower;
- standing ↔ running: Run, the pieces easing back to their usual angles.

### NPCs and crowds

- **Legionaries and centurions:** both get the clips. The centurion was checked in `shield_hit` and the wall.
- **The rest:** cavalry, archers and raiders are unchanged.
- **Crowds:** 40 soldiers all in 9B clips were measured above; eight fighting three wolves are in `compare_soldiers.jpg`.

### Browser

The game was exported for the web (`--export-release "Web"`) and run in Chromium on WebGL 2 (software renderer) through `perf/run_combat_test.cjs`, in both modes. Screenshots are `perf/spear_shield/browser-*.jpg`.

- **The game starts** and bakes its clips: "Combat clips baked: 18 in 216.9 ms" (9A mode: 7 in 93.3 ms).
- **Block and swing work.** A new game has no spear or soldiers yet, so the spear and shield clips themselves were checked natively.
- **One console error in both modes:** a 404 for `wasm-gz.js`. That's the loader CI copies next to the export, and my local test server didn't have it. It's not from the game and the same with 9B off.

### Multiplayer

The game has no real-time multiplayer, so there's nothing to keep in step.

---

## Known issues

1. **Holding soldiers turn back to their ordered facing between blows.** This is existing AI behaviour (`_move_toward` in "hold" mode), not changed here. A held group attacked from the side faces its order between thrusts. Their shields turn with them, so the shield isn't always toward the enemy.
2. **The blow on the shield is a look, not a block.** Soldiers have no blocking mechanic and the brief forbids new mechanics, so a bitten soldier raises the shield (`ss_block`) **and still takes the full harm**. It plays only when standing and not mid-attack.
3. **Moving soldiers don't keep the shield up.** Running plays the rig's Run, and the spear and shield ease back to their march angles. An advance with the shield raised would need a new upper-body layer or clip.
4. **Grip details at close range:**
   - In the overhand thrust the point leaves the fist on the thumb side, as in the underhand grip. A real overhand grip has it on the little-finger side.
   - The left hand behind the shield is turned to face the shield, not modelled gripping its handle. It's hidden by the board from most angles.
   - At game camera distances neither shows.
5. **The player has no shield.** That's unchanged by design: the player's spear is two-handed instead. First person still shows 9A's procedural spear thrust.
6. **Load time:** baking adds about 120–140 ms once per session (above).
7. **9A's published pose strips were drawn a few frames late.** The pose tool now holds the animation still while each frame is drawn. Before this phase the clip kept playing between the seek and the capture, so 9A's published strips (`perf/combat/pose_*`) can show the body a few frames later than the weapon placed on it. The game was never affected. The 9B strips use the fix.
8. **Software rendering only:** all performance figures are from llvmpipe; there was no GPU to test on.
