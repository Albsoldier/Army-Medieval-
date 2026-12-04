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
| `game/scripts/combat_anims.gd` | The `SS_CLIPS` (11 clips) and their guards. The `spear_shield` switch. `has_spear_shield`, `spear_basis`, `shield_hold`, `hold_weight`, `blend`, `SHIELD_OFFSET`. The baking takes a two-handed grip (`"two"`) and the Idle weight (`"w"`). The cache key includes the switch. **The 9A clips are unchanged.** |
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

PERF_PLACEHOLDER

---

## Test results

TESTS_PLACEHOLDER

---

## Known issues

ISSUES_PLACEHOLDER
