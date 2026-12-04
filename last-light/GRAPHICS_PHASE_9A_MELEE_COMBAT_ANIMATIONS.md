# Phase 9A: sword and melee combat animations

**Branch:** `claude/combat-9a-melee`
**Base commit:** `bf61b82` ("Merge pull request #69 from Albsoldier/claude/mouse-look-block"), the head of `main` when the phase started.

**Comparison switch:** `?combatAnimations=0` (or `--combatAnimations=0` natively) brings back the previous animation. The game's behaviour is identical in both modes; see "Gameplay values" below.

Nothing has been merged and there is no pull request. The work stops here for review.

---

## What was already there (inspected, not assumed)

| | What the game had |
|---|---|
| **Combat work on `main`** | 4E.1 swords (gladius, spatha), 4E.2 spears and shields, 4E.5 kit batching, 8F feedback (#68), and the right-mouse block (#69). All merged and present. |
| **Player** | The ranger model (`models/player/ranger.scn`). 65 bones: pelvis, spine_01–03, clavicle, upper and lower arm and hand on each side, plus fingers and legs. Six clips: Idle, Walk, Run, Punch_Right, **Sword_Slash** and Death. |
| **Player swing** | Every sword swing played the same **Sword_Slash**, a leaping spin with the feet off the ground, at 2.2× speed. Walk was never used: moving always played Run. |
| **Player weapon attachment** | The sword, axe and pickaxe followed the hand's **position** but kept a **fixed angle** (`turn * Basis(X, 0.7)`). They didn't turn with the wrist, so during a slash the blade stayed upright while the arm swung. |
| **Legionary, centurion** | The **same 65-bone rig** (`legionary.scn`, `centurion.scn`) with five clips. They carry a **spear and shield**, but every strike played **Sword_Slash**: they leapt and spun, and their shield and spear flew round (see the "before" strips). |
| **Archers, cavalry** | The adventurer model, a different 62-bone rig. Archers play the slash to loose an arrow. Cavalry thrust a lance procedurally, from the saddle. |
| **Raiders** | Their own rig (raider.glb). Its 24 clips include **Idle_Sword** and **HitRecieve**, which were unused. |
| **Combat events** | `main._attack()` (the player's blows, instant hits in reach), `soldier.tick()` → `_strike()`, `wolf.hurt()`, `raider.tick()`. Damage applies instantly when the blow is made, not on an animation frame. |
| **Multiplayer** | There is no real-time multiplayer. The island server stores saves, traces and runs, so animation isn't synchronised and doesn't need to be. |

---

## What was added and improved

### The method: clips baked on the shared rig (`scripts/combat_anims.gd`)

The rig came with only one sword animation. Rather than import a new animation set, which would mean new assets, new bones and more weight, seven clips are **made from the rig itself, once at startup**:

**How each frame is built**
1. **Start from the rig's own Idle:** legs and breathing.
2. **Shift the weight:** the pelvis moves down and forward.
3. **Turn and bend the torso:** spread over spine_01, spine_02 and spine_03 (30 / 35 / 35 %).
4. **Hold the head steady:** the neck takes back about 75 % of the twist and 70 % of the bend.
5. **Place both arms by two-bone IK:**
   - the hands follow authored paths, with the elbows kept toward natural poles (down, back, outward);
   - each hand is turned so its Z axis follows the **blade direction** authored for that moment;
   - the wrist continues the forearm.

**Timing:** the keys are eased (smoothstep), so the body has weight and nothing snaps.

**Result:** ordinary `Animation` resources (rotation tracks plus the pelvis's position) added to the rig's AnimationLibrary. **Every character on the rig shares them.** An AnimationPlayer plays them like any clip, so a crowd costs no more than before.

**Baking time:** 60–105 ms natively and 161 ms in the browser, once per session, the first time a character on the rig appears.

| Clip | Length | What it is |
|---|---|---|
| `combat_idle` | 2.5 s, loop | **Guard stance.** Knees eased and weight slightly forward. The blade is up in front of the body, tip toward the centre line, and the free fist guards the chest. It breathes with the rig's Idle. |
| `slash_h` | 0.62 s | **Horizontal cut.** The wind-up draws the blade back past the right shoulder, the torso turning 32° right. The hips and chest turn through as the blade sweeps across at chest height (+6° → +28°) and the weight drops forward 7 cm. Then it recovers to guard. |
| `slash_v` | 0.66 s | **Overhead cut.** The blade rises above the right shoulder, the torso leaning back 10°, then drives down through the front as the chest bends 22° into it and the hips sink. Then it recovers. |
| `slash_d` | 0.64 s | **Diagonal cut.** From high right (torso −28°, leaning right) to low left (torso +24°, bend 18°). Then it recovers. |
| `block` | 1.6 s, loop | **Block.** The blade held across at chin height, the free hand forward and the body leaning back a little. |
| `thrust` | 0.6 s | **Spear thrust.** Drawn back at the hip (torso −24°), then driven forward 60 cm with the hips (+14°, weight 9 cm forward), the shield arm up in front throughout. Then it recovers. |
| `spear_guard` | 2.5 s, loop | **Spear guard.** Spear drawn back at the right hip, the shield raised in front. |

Each attack has its **preparation (wind-up), strike and recovery** inside the clip, eased into one another.

Frame-by-frame strips, front three-quarter and side, are in `perf/combat/pose_*.jpg` (`tools/pose_lab.gd`):

![Horizontal cut](perf/combat/pose_ranger_slash_h_front.jpg)
![Overhead cut, side](perf/combat/pose_ranger_slash_v_side.jpg)
![Diagonal cut](perf/combat/pose_ranger_slash_d_front.jpg)
![Guard stance](perf/combat/pose_ranger_combat_idle_front.jpg)
![Block](perf/combat/pose_ranger_block_front.jpg)
![The old Sword_Slash, for comparison](perf/combat/pose_ranger_slash_front.jpg)
![Legionary thrust, side](perf/combat/pose_legionary_thrust_side.jpg)
![Legionary's old strike (the same spin), side](perf/combat/pose_legionary_slash_side.jpg)

### Part 1: the player (`scripts/player.gd`)

**Sword**
- Swings play the **three cuts in turn**: horizontal, then diagonal, then overhead.
- Each plays at speed 1.0, so 0.62–0.66 s, against 0.70 s for the old slash at 2.2×.
- A swing made during another restarts the clip, as before.

**Other weapons**
- **Spear:** the **thrust**.
- **Axe and pickaxe:** the **diagonal cut** as a chop (gathering too).
- **Fists:** the punch, as before.

**Guard stance**
- The player stands **on guard** when an enemy is within about 9 m (150 game pixels) or a blow was struck in the last 2.5 s.
- With a sword or fists it's `combat_idle`; with a spear it's `spear_guard`. Moving plays Run, as before.

**Blocking** (right mouse, from #69)
- Standing still plays the **block** pose.
- Moving while blocking plays **Walk**, the rig's own clip, used for the first time. Blocking already halves the pace.

**The blade turns with the hand in combat clips**
- The sword, axe and pickaxe follow the **hand bone's angle** with a grip offset (7 cm along the hand).
- They ease between the old fixed angle and the hand's over about 0.12 s as combat clips start and end. In walking and running they're held as before.

**No one-frame lag**
- The player's animation is now advanced by the game itself, after this frame's clip is chosen and **before the blade is placed**. The blade is read from this frame's skeleton pose, not from a bone attachment, which follows a frame behind.
- **Measured:** the grip sits **0.071 m from the hand bone on every frame** of the combat clips (39 frames: slashes, stance, block).
- Before this fix, at the software renderer's ~5 fps, a fast cut put the blade up to 0.8 m behind the hand.

**First person**
- The view's own sword follows the cut: **across** (right to left, the blade laid flat), **diagonal** (high right to low left), or **overhead** (the existing chop).

**Transitions**
- The existing crossfades stay: 0.1 s into a one-shot clip, 0.2 s between looping ones. The clips start and end on the guard pose, so a cut returns to the stance without a jump.
- The blade's alignment eases in and out separately, so it never jumps.

### Part 2: soldiers and NPCs

**Legionaries and centurions** (`scripts/soldier.gd`)
- They now **thrust with the spear behind the shield** instead of the leaping sword spin.
- They stand in **`spear_guard`**, shields up, while an enemy is in sight and they're not moving.
- At work they chop with the diagonal cut.
- Their kit is placed as before (fixed spear angle, shield at the left hand): the new poses bring the shield up in front and the spear forward.

**Raiders** (`scripts/raider.gd`)
- They use clips **their own rig already had**:
  - **Idle_Sword** as a guard stance when close to their target and not moving;
  - **HitRecieve** when a blow doesn't kill them.
- Damage and knock-back are `wolf.gd`'s, unchanged. The smoke test checks that a struck raider loses exactly the blow's damage and flinches.

**Archers and cavalry** (the adventurer rig) are unchanged: archers loose arrows, and cavalry fight from the saddle with a lance thrust.

### Part 3: quality

The quality goals are met through the method above:
- **Weight distribution:** the pelvis offset moves the weight into each strike and back.
- **Torso rotation:** up to 32° of twist, plus bend and lean, spread over three spine bones, with the head steadied.
- **Arm and shoulder movement:** IK with elbow poles.
- **Hands aligned with weapons:** the blade follows the hand's Z axis, measured at 0.071 m on every frame.
- **Easing:** keys eased, no snapping.

**Clipping**
- The authored hand paths keep the hand in front of or beside the torso: about 0.2 m or more from the spine at every key.
- I checked the frames from the front and side; no frame shows the blade through the torso.
- Brief overlaps with the free arm can happen at the far end of the horizontal cut.

### Part 4: integration

**Connected to the existing events:**

| Event | New animation |
|---|---|
| `player.swing()` (from `_attack`, `_interact`) | Picks the cut. |
| `_attack` | Starts the guard window. |
| Blocking from `main.gd` | The block pose. |
| `soldier._strike` | The thrust. |
| `soldier.tick` | Engaged → guard. |
| `raider.tick` and `raider.hurt` | Guard, flinch. |

**Timing and damage are untouched**, measured identical in both modes:

| | Damage | Cooldown | Stamina after one swing |
|---|---|---|---|
| Sword | 10 | 0.3 s | 94 |
| Spear | 3 | 0.45 s | 88 |
| Legionary | 1 | 0.8 s | |

**Hits are instant, as before:** animations don't decide when or whether a blow lands.

**Completion and interruption**
- A clip plays once and returns to guard, idle or run through the existing `_oneshot` timer.
- A new swing restarts the clip.
- Death plays the rig's Death as before.

**Multiplayer:** none in the game (see above).

---

## Files changed

| File | Change |
|---|---|
| `game/scripts/combat_anims.gd` | **New.** The seven clips: authored keys, IK baking, install. |
| `game/scripts/character_model.gd` | `set_manual()` and `advance()`: a model can be advanced by its owner. |
| `game/scripts/player.gd` | Cuts in turn, thrust, chop, guard, block and walk; the blade turning with the hand (eased, read from this frame's pose); first-person cut paths. |
| `game/scripts/soldier.gd` | The thrust, `spear_guard` when engaged, the chop at work (legionaries and centurions on the shared rig). |
| `game/scripts/raider.gd` | Idle_Sword guard and HitRecieve flinch (the rig's own clips). |
| `game/scripts/main.gd` | The switch. The player's combat state: enemy near, recent blow, blocking. |
| `game/scripts/perf_bench.gd` | `?combatbench=1`: thirty soldiers fighting held wolves, measured. |
| `game/tools/pose_lab.gd` | **New.** Clip strips, front and side, with real weapons. |
| `game/tools/combat_shots.gd` | **New.** In-game sequences, blade alignment, values, crowd performance. |
| `game/tools/smoke_test.gd` | 9A checks. |
| `perf/run_combat_test.cjs` | **New.** Browser test. |
| `perf/combat/` | Strips, comparisons, measurements, smoke, browser and benchmark results. |

**No model, skeleton, texture or weapon asset changed:** no new bones, no new meshes. The clips are generated at runtime from the rig's own data.

**Untouched:** weapon stats, damage, cooldowns, hit detection, AI, movement, saves, the backend and networking.

---

## Gameplay recordings and before/after comparisons

Each sequence is a strip of frames taken as the game plays (`tools/combat_shots.gd`), with before on top and after below:

- `perf/combat/compare_cuts.jpg`: three sword swings.
- `perf/combat/compare_soldiers.jpg`: eight legionaries and centurions fighting.
  - **Before:** leaping, sprawling and spinning, with shields and spears flying.
  - **After:** a line with shields up, thrusting.
- `perf/combat/compare_stance.jpg`: the guard near a wolf, with the sword, then fists.
- `perf/combat/compare_block.jpg`: blocking.
- `perf/combat/compare_spear.jpg`: spear thrusts.
- `perf/combat/compare_first_person.jpg`: first-person cuts.
- `perf/combat/compare_raiders.jpg`: a raider, then a blow. The soldiers left from earlier sequences crowd the frame here; the flinch is checked by the smoke test.

![Soldiers, before and after](perf/combat/compare_soldiers.jpg)
![Cuts, before and after](perf/combat/compare_cuts.jpg)

**Browser** (`perf/combat/browser-*.jpg`): idle, holding block, and a swing.

---

## Animation and model performance

All measurements are on the **software renderer** (llvmpipe), not a GPU.

### Native crowd (`perf/combat/crowd-perf.txt`)

Forty soldiers fighting twelve held wolves, all 40 engaged, two runs in each mode:

| | Process time, median | Process time, p90 | Draw calls, median |
|---|---|---|---|
| **New** (all 40 in combat clips) | 502 / 501 ms | 588 / 592 ms | 470 / 439 |
| **Before** (`?combatAnimations=0`) | 518 / 460 ms | 598 / 516 ms | 443 / 442 |

The differences are within run-to-run noise. The software renderer is dominated by drawing.

The clips are ordinary baked tracks on the same AnimationPlayer, with no per-frame scripting: **the per-soldier animation cost is the same as before**. The only per-frame work added is on the player alone: one manual `advance()` and one bone read.

### Model complexity

**Unchanged:** the same meshes, skeletons and bones. Each clip has one rotation track per bone the rig's Idle moves, plus the bones the clip turns, and one pelvis position track. That's 19–76 keys per track at 30 frames a second. The seven clips are held once and shared.

### Browser benchmark

Chromium, WebGL 2, software renderer (`perf/combat/web-bench-*.json`). It ran `?bench=1&combatbench=1`, the usual scenes plus `melee_30` (thirty soldiers fighting):

| Scene | New: frame ms avg / video memory | Before: frame ms avg / video memory |
|---|---|---|
| melee_30 | 777 / 52.3 MB | 695 / 52.3 MB |
| empty_area | 849 / 46.0 MB | 759 / 46.0 MB |
| village_30_soldiers | 962 / 65.3 MB | 803 / 65.3 MB |
| forest | 1280 / 46.2 MB | 1124 / 46.2 MB |

**Video memory is identical.** The whole "new" run was slower **in scenes without combat animation too**: empty_area +12 %, forest +14 %. The melee scene differs by the same +12 %, so the run-to-run drift at 1 fps on a shared software CPU explains the gap rather than the clips. Load time: 17.2 s against 17.7 s.

**A GPU benchmark wasn't possible here.**

### Download

`index.pck` gzipped is 9,220,462 B, about **+18 KB** against the 8F build. That's scripts only.

---

## Test results

### Smoke test

| Mode | Passed | New checks |
|---|---|---|
| Default | **374** | The sword's three cuts in turn (`Combat_slash_h`, `_d`, `_v`); a legionary's thrust; damage and cooldown unchanged; a raider takes its damage and flinches. |
| `--combatAnimations=0` | **374** | The old Sword_Slash, the same damage and cooldown; no flinch. |

In both modes the same **3 grass checks fail as on unchanged `main`**, as earlier phases showed. They predate this phase.

### Other native tests

| Test | Result |
|---|---|
| Every sword attack | The three cuts and the chop, in pose strips and in game. |
| Spear thrust | Player and soldiers. |
| Idle ↔ walk ↔ run ↔ guard ↔ block transitions | In the in-game sequences. Walking while blocking plays Walk. |
| Weapon alignment | **0.071 m on every combat-clip frame** (`perf/combat/after-blade-alignment.txt`). |
| Several soldiers fighting at once | 8 in the recording, 40 in the performance run. |
| Gameplay values, both modes | Identical (`perf/combat/after.txt`, `before.txt`, `COMBAT_VALUES`). |

### Browser (`perf/run_combat_test.cjs`)

- **WebGL 2:** the clips bake ("Combat clips baked: 7 in 161.4 ms").
- **Block pose:** shows with the right mouse held.
- **Swing:** plays.
- **Errors:** **0** in both modes.
- **Not reachable here:** a new game starts with no sword or soldiers, so those were tested natively.

### What wasn't tested

- **GPU frame rates:** there's no GPU here.
- **Multiplayer synchronisation:** the game has no real-time multiplayer.
- **The raider guard stance in a clear frame:** the raider capture was crowded by soldiers. The flinch is covered by the smoke test, and the guard by the code path (`Idle_Sword` exists in the rig).

---

## Known issues and limitations

- **Attacks play on the whole body.** As before, a one-shot clip plays full-body: swinging while running plants the feet for the 0.6 s of the cut. Upper-body-only layering would need an AnimationTree blend, which wasn't added to keep the crowd path unchanged.
- **Legionary and centurion kit isn't attached to the hand's angle.** Their spears keep their fixed forward angle (they thrust forward, so that reads correctly), and the shield follows the left hand's position. Turning a hundred soldiers' kit with their hands would cost a bone read each per frame. Their kit also follows a bone attachment, so in fast motion it trails by up to one frame, as it always did.
- **Archers and cavalry** (the adventurer rig) are unchanged.
- **The free arm** can briefly pass close to the blade at the end of the horizontal cut.
- **No new animation assets:** the clips are authored as keys over the rig's own Idle. They're more believable than the old spin, but not motion-captured.
- **Grass checks:** the 3 grass smoke checks fail on `main` too.

---

## How to compare

- **Browser:** add `?combatAnimations=0`, and add `&bench=1&combatbench=1` for the fight benchmark.
- **Native:** pass `--combatAnimations=0` after `--`.
- **Clip strips:**

```bash
xvfb-run -a -s "-screen 0 1920x1200x24" godot --path last-light/game --rendering-driver opengl3 --script res://tools/pose_lab.gd -- [--who=legionary]
```

- **In-game sequences and the crowd test:**

```bash
xvfb-run -a -s "-screen 0 1920x1200x24" godot --path last-light/game --rendering-driver opengl3 --script res://tools/combat_shots.gd -- [--combatAnimations=0] [--perf-only]
```
