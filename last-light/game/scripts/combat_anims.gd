## Phase 9A (GRAPHICS_PHASE_9A_MELEE_COMBAT_ANIMATIONS.md): melee combat
## clips for the humanoid rig the player's ranger, the legionary and the
## centurion share (65 bones: pelvis, spine_01-03, clavicle/upperarm/lowerarm/
## hand). The rig came with one sword slash; these are made from it here, once,
## and shared by every character on that rig:
##
##   combat_idle   a guard stance: knees eased, weight forward, the blade up in
##                 front, the free hand guarding (breathes with the rig's Idle)
##   slash_h       a horizontal cut: wind up to the right, the hips and chest
##                 turn through, the blade sweeps across at chest height
##   slash_v       an overhead cut: raised above the right shoulder, down through
##                 the front, the chest bending into it
##   slash_d       a diagonal cut: from high right to low left
##   block         the blade held across, high in front, the body leaning back
##   thrust        a spear thrust: drawn back at the hip, driven forward with
##                 the hips; the shield arm forward (legionaries, centurions)
##   spear_guard   the spear drawn back, the shield up in front
##
## Each is the rig's own Idle (legs, breathing) with the arms placed by two-bone
## IK along authored hand paths, the blade (the hand's Z axis) pointed along
## authored directions, the torso twisted and bent through the spine, the head
## held steady, and the pelvis shifting the weight. Every attack has its wind-
## up, strike and recovery in one clip. Baked to ordinary Animation resources:
## the AnimationPlayer plays them as it plays any clip, so a hundred soldiers
## cost no more than before.
##
## Skeleton space: +Z forward, +Y up, the character's right is -X.
extends RefCounted

const FPS := 30.0
## Which bones the rig must have.
const NEEDS := ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head",
	"clavicle_r", "upperarm_r", "lowerarm_r", "hand_r", "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l"]

## The clips: length, loop, and keys. A key: time (0-1 of the clip), right hand
## position "r" and blade direction "b", left hand "l" (and its back-of-hand
## direction "lb"), torso "twist" (degrees, + turns left), "bend" (+ forward),
## "lean" (+ to the left), pelvis offset "hips" (metres).
const CLIPS := {
	"combat_idle": {"length": 2.5, "loop": true, "keys": [
		{"t": 0.0, "r": Vector3(-0.2, 1.17, 0.3), "b": Vector3(0.18, 0.78, 0.6), "l": Vector3(0.12, 1.2, 0.26), "lb": Vector3(0, 1, 0.3),
			"twist": -8.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.035, 0.02)},
		{"t": 0.5, "r": Vector3(-0.2, 1.19, 0.31), "b": Vector3(0.2, 0.8, 0.57), "l": Vector3(0.12, 1.22, 0.27), "lb": Vector3(0, 1, 0.3),
			"twist": -6.0, "bend": 5.0, "lean": 0.0, "hips": Vector3(0, -0.03, 0.02)},
		{"t": 1.0, "r": Vector3(-0.2, 1.17, 0.3), "b": Vector3(0.18, 0.78, 0.6), "l": Vector3(0.12, 1.2, 0.26), "lb": Vector3(0, 1, 0.3),
			"twist": -8.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.035, 0.02)}]},
	"slash_h": {"length": 0.62, "loop": false, "keys": [
		{"t": 0.0, "r": Vector3(-0.2, 1.17, 0.3), "b": Vector3(0.18, 0.78, 0.6), "l": Vector3(0.12, 1.2, 0.26), "lb": Vector3(0, 1, 0.3),
			"twist": -8.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.035, 0.02)},
		{"t": 0.3, "r": Vector3(-0.48, 1.32, -0.02), "b": Vector3(-0.55, 0.35, -0.75), "l": Vector3(0.2, 1.22, 0.3), "lb": Vector3(0, 1, 0.3),
			"twist": -32.0, "bend": 2.0, "lean": -4.0, "hips": Vector3(-0.02, -0.03, -0.02)},
		{"t": 0.48, "r": Vector3(-0.05, 1.28, 0.55), "b": Vector3(0.1, 0.12, 1.0), "l": Vector3(0.22, 1.12, 0.12), "lb": Vector3(0, 1, 0),
			"twist": 6.0, "bend": 8.0, "lean": 0.0, "hips": Vector3(0.0, -0.06, 0.07)},
		{"t": 0.62, "r": Vector3(0.38, 1.2, 0.26), "b": Vector3(0.95, 0.05, -0.1), "l": Vector3(0.26, 1.08, -0.02), "lb": Vector3(0, 1, 0),
			"twist": 28.0, "bend": 8.0, "lean": 3.0, "hips": Vector3(0.02, -0.06, 0.07)},
		{"t": 1.0, "r": Vector3(-0.2, 1.17, 0.3), "b": Vector3(0.18, 0.78, 0.6), "l": Vector3(0.12, 1.2, 0.26), "lb": Vector3(0, 1, 0.3),
			"twist": -8.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.035, 0.02)}]},
	"slash_v": {"length": 0.66, "loop": false, "keys": [
		{"t": 0.0, "r": Vector3(-0.2, 1.17, 0.3), "b": Vector3(0.18, 0.78, 0.6), "l": Vector3(0.12, 1.2, 0.26), "lb": Vector3(0, 1, 0.3),
			"twist": -8.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.035, 0.02)},
		{"t": 0.32, "r": Vector3(-0.2, 1.78, -0.02), "b": Vector3(0.05, 0.45, -0.9), "l": Vector3(0.14, 1.32, 0.3), "lb": Vector3(0, 1, 0.3),
			"twist": -14.0, "bend": -10.0, "lean": 0.0, "hips": Vector3(0, -0.01, -0.03)},
		{"t": 0.5, "r": Vector3(-0.1, 1.42, 0.52), "b": Vector3(0.05, 0.6, 0.8), "l": Vector3(0.18, 1.12, 0.16), "lb": Vector3(0, 1, 0),
			"twist": -4.0, "bend": 14.0, "lean": 0.0, "hips": Vector3(0, -0.07, 0.07)},
		{"t": 0.64, "r": Vector3(-0.08, 1.02, 0.48), "b": Vector3(0.05, -0.55, 0.85), "l": Vector3(0.2, 1.05, 0.08), "lb": Vector3(0, 1, 0),
			"twist": 0.0, "bend": 22.0, "lean": 0.0, "hips": Vector3(0, -0.09, 0.08)},
		{"t": 1.0, "r": Vector3(-0.2, 1.17, 0.3), "b": Vector3(0.18, 0.78, 0.6), "l": Vector3(0.12, 1.2, 0.26), "lb": Vector3(0, 1, 0.3),
			"twist": -8.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.035, 0.02)}]},
	"slash_d": {"length": 0.64, "loop": false, "keys": [
		{"t": 0.0, "r": Vector3(-0.2, 1.17, 0.3), "b": Vector3(0.18, 0.78, 0.6), "l": Vector3(0.12, 1.2, 0.26), "lb": Vector3(0, 1, 0.3),
			"twist": -8.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.035, 0.02)},
		{"t": 0.3, "r": Vector3(-0.42, 1.68, -0.02), "b": Vector3(-0.45, 0.6, -0.65), "l": Vector3(0.16, 1.26, 0.3), "lb": Vector3(0, 1, 0.3),
			"twist": -28.0, "bend": -4.0, "lean": -6.0, "hips": Vector3(-0.02, -0.02, -0.02)},
		{"t": 0.48, "r": Vector3(-0.1, 1.36, 0.55), "b": Vector3(0.45, 0.25, 0.85), "l": Vector3(0.22, 1.12, 0.14), "lb": Vector3(0, 1, 0),
			"twist": 2.0, "bend": 12.0, "lean": 0.0, "hips": Vector3(0, -0.07, 0.07)},
		{"t": 0.63, "r": Vector3(0.28, 1.0, 0.36), "b": Vector3(0.75, -0.45, 0.45), "l": Vector3(0.26, 1.06, 0.0), "lb": Vector3(0, 1, 0),
			"twist": 24.0, "bend": 18.0, "lean": 5.0, "hips": Vector3(0.02, -0.08, 0.08)},
		{"t": 1.0, "r": Vector3(-0.2, 1.17, 0.3), "b": Vector3(0.18, 0.78, 0.6), "l": Vector3(0.12, 1.2, 0.26), "lb": Vector3(0, 1, 0.3),
			"twist": -8.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.035, 0.02)}]},
	"block": {"length": 1.6, "loop": true, "keys": [
		{"t": 0.0, "r": Vector3(-0.14, 1.42, 0.42), "b": Vector3(0.97, 0.2, 0.12), "l": Vector3(0.16, 1.4, 0.4), "lb": Vector3(0, 0.3, 1),
			"twist": -4.0, "bend": -6.0, "lean": 0.0, "hips": Vector3(0, -0.06, -0.03)},
		{"t": 0.5, "r": Vector3(-0.14, 1.44, 0.42), "b": Vector3(0.97, 0.22, 0.12), "l": Vector3(0.16, 1.42, 0.4), "lb": Vector3(0, 0.3, 1),
			"twist": -3.0, "bend": -5.0, "lean": 0.0, "hips": Vector3(0, -0.055, -0.03)},
		{"t": 1.0, "r": Vector3(-0.14, 1.42, 0.42), "b": Vector3(0.97, 0.2, 0.12), "l": Vector3(0.16, 1.4, 0.4), "lb": Vector3(0, 0.3, 1),
			"twist": -4.0, "bend": -6.0, "lean": 0.0, "hips": Vector3(0, -0.06, -0.03)}]},
	"thrust": {"length": 0.6, "loop": false, "keys": [
		{"t": 0.0, "r": Vector3(-0.22, 1.2, 0.08), "b": Vector3(0, 1, 0.1), "l": Vector3(0.2, 1.24, 0.3), "lb": Vector3(0, 1, 0.2),
			"twist": -10.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.04, 0.0)},
		{"t": 0.3, "r": Vector3(-0.26, 1.24, -0.12), "b": Vector3(0, 1, 0.1), "l": Vector3(0.2, 1.26, 0.32), "lb": Vector3(0, 1, 0.2),
			"twist": -24.0, "bend": 2.0, "lean": 0.0, "hips": Vector3(0, -0.04, -0.04)},
		{"t": 0.48, "r": Vector3(-0.12, 1.3, 0.6), "b": Vector3(0, 1, 0.1), "l": Vector3(0.2, 1.22, 0.24), "lb": Vector3(0, 1, 0.2),
			"twist": 14.0, "bend": 12.0, "lean": 0.0, "hips": Vector3(0, -0.07, 0.09)},
		{"t": 0.62, "r": Vector3(-0.12, 1.29, 0.56), "b": Vector3(0, 1, 0.1), "l": Vector3(0.2, 1.22, 0.24), "lb": Vector3(0, 1, 0.2),
			"twist": 12.0, "bend": 12.0, "lean": 0.0, "hips": Vector3(0, -0.07, 0.08)},
		{"t": 1.0, "r": Vector3(-0.22, 1.2, 0.08), "b": Vector3(0, 1, 0.1), "l": Vector3(0.2, 1.24, 0.3), "lb": Vector3(0, 1, 0.2),
			"twist": -10.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.04, 0.0)}]},
	"spear_guard": {"length": 2.5, "loop": true, "keys": [
		{"t": 0.0, "r": Vector3(-0.22, 1.2, 0.08), "b": Vector3(0, 1, 0.1), "l": Vector3(0.2, 1.24, 0.3), "lb": Vector3(0, 1, 0.2),
			"twist": -10.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.04, 0.0)},
		{"t": 0.5, "r": Vector3(-0.22, 1.22, 0.09), "b": Vector3(0, 1, 0.1), "l": Vector3(0.2, 1.26, 0.31), "lb": Vector3(0, 1, 0.2),
			"twist": -8.0, "bend": 5.0, "lean": 0.0, "hips": Vector3(0, -0.035, 0.0)},
		{"t": 1.0, "r": Vector3(-0.22, 1.2, 0.08), "b": Vector3(0, 1, 0.1), "l": Vector3(0.2, 1.24, 0.3), "lb": Vector3(0, 1, 0.2),
			"twist": -10.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.04, 0.0)}]},
}

## Phase 9B (GRAPHICS_PHASE_9B_SPEAR_SHIELD_COMBAT_ANIMATIONS.md): spear and
## shield. In these the right hand's Z is the spear's line (the haft runs
## through the fist, the point ahead) and the left hand's Z is the way the
## shield faces, so the game can hang the spear and shield on the hands and
## they move with the arms (spear_basis, shield_hold). Legionaries and
## centurions (spear and shield):
##
##   ss_guard        a defensive stance: the shield up in front, a little
##                   turned, the spear at the hip pointing past its right edge
##   ss_wall         the same, square on, lower and tighter (a shield wall)
##   ss_thrust       an underarm thrust: drawn back, driven forward with the
##                   hips; the shield turns aside to let the spear through
##   ss_thrust_high  an overhand thrust: raised above the shoulder, driven down
##                   and forward over the shield's rim
##   ss_block        a blow taken on the shield: knocked back, braced, recover
##   ss_raise        the shield brought up from the march to the guard
##   ss_lower        and down again
##
## The player (a spear, no shield) holds it in both hands, the left on the
## haft ahead of the right (worked out from the right hand: "two"):
##
##   sp2_guard, sp2_thrust, sp2_thrust_high, sp2_block (the haft across)
##
## "w" (0-1, default 1) is how much of the pose is the key's rather than the
## rig's Idle (the raise and lower start and end on the Idle's arms).
const SS_GUARD := {"r": Vector3(-0.24, 1.14, 0.04), "b": Vector3(-0.04, 0.3, 1.0), "l": Vector3(0.1, 1.14, 0.3), "lb": Vector3(0.3, 0.0, 0.95),
	"twist": -12.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.05, 0.0)}
const SP2_GUARD := {"r": Vector3(-0.2, 1.12, -0.06), "b": Vector3(0.12, 0.3, 0.95),
	"twist": -14.0, "bend": 6.0, "lean": 0.0, "hips": Vector3(0, -0.04, 0.0)}

const SS_CLIPS := {
	"ss_guard": {"length": 2.5, "loop": true, "keys": [
		{"t": 0.0},
		{"t": 0.5, "r": Vector3(-0.24, 1.16, 0.05), "l": Vector3(0.1, 1.16, 0.31), "twist": -10.0, "bend": 5.0, "hips": Vector3(0, -0.045, 0.0)},
		{"t": 1.0}]},
	"ss_wall": {"length": 2.5, "loop": true, "keys": [
		{"t": 0.0, "r": Vector3(-0.26, 1.18, 0.0), "b": Vector3(-0.02, 0.16, 1.0), "l": Vector3(0.04, 1.1, 0.32), "lb": Vector3(0.0, 0.0, 1.0),
			"twist": -6.0, "bend": 8.0, "hips": Vector3(0, -0.07, 0.01)},
		{"t": 0.5, "r": Vector3(-0.26, 1.19, 0.01), "b": Vector3(-0.02, 0.16, 1.0), "l": Vector3(0.04, 1.11, 0.33), "lb": Vector3(0.0, 0.0, 1.0),
			"twist": -5.0, "bend": 7.0, "hips": Vector3(0, -0.065, 0.01)},
		{"t": 1.0, "r": Vector3(-0.26, 1.18, 0.0), "b": Vector3(-0.02, 0.16, 1.0), "l": Vector3(0.04, 1.1, 0.32), "lb": Vector3(0.0, 0.0, 1.0),
			"twist": -6.0, "bend": 8.0, "hips": Vector3(0, -0.07, 0.01)}]},
	"ss_thrust": {"length": 0.6, "loop": false, "keys": [
		{"t": 0.0},
		{"t": 0.28, "r": Vector3(-0.3, 1.12, -0.16), "b": Vector3(-0.04, 0.32, 1.0), "l": Vector3(0.12, 1.15, 0.32), "lb": Vector3(0.28, 0.0, 0.96),
			"twist": -24.0, "bend": 3.0, "hips": Vector3(0, -0.05, -0.04)},
		{"t": 0.46, "r": Vector3(-0.1, 1.2, 0.6), "b": Vector3(-0.02, 0.12, 1.0), "l": Vector3(0.18, 1.12, 0.26), "lb": Vector3(0.5, 0.0, 0.87),
			"twist": 16.0, "bend": 12.0, "hips": Vector3(0, -0.08, 0.09)},
		{"t": 0.6, "r": Vector3(-0.1, 1.19, 0.57), "b": Vector3(-0.02, 0.12, 1.0), "l": Vector3(0.18, 1.12, 0.26), "lb": Vector3(0.48, 0.0, 0.88),
			"twist": 14.0, "bend": 12.0, "hips": Vector3(0, -0.08, 0.08)},
		{"t": 1.0}]},
	"ss_thrust_high": {"length": 0.66, "loop": false, "keys": [
		{"t": 0.0},
		{"t": 0.3, "r": Vector3(-0.26, 1.6, -0.1), "b": Vector3(0.0, -0.1, 1.0), "l": Vector3(0.1, 1.22, 0.32), "lb": Vector3(0.25, 0.05, 0.97),
			"twist": -20.0, "bend": -4.0, "hips": Vector3(0, -0.03, -0.03)},
		{"t": 0.48, "r": Vector3(-0.12, 1.48, 0.52), "b": Vector3(0.0, -0.32, 0.95), "l": Vector3(0.12, 1.18, 0.3), "lb": Vector3(0.3, 0.0, 0.95),
			"twist": 12.0, "bend": 12.0, "hips": Vector3(0, -0.07, 0.08)},
		{"t": 0.62, "r": Vector3(-0.12, 1.46, 0.5), "b": Vector3(0.0, -0.3, 0.95), "l": Vector3(0.12, 1.18, 0.3), "lb": Vector3(0.3, 0.0, 0.95),
			"twist": 11.0, "bend": 12.0, "hips": Vector3(0, -0.07, 0.08)},
		{"t": 1.0}]},
	"ss_block": {"length": 0.5, "loop": false, "keys": [
		{"t": 0.0},
		{"t": 0.2, "r": Vector3(-0.26, 1.16, -0.02), "l": Vector3(0.06, 1.24, 0.22), "lb": Vector3(0.15, 0.15, 1.0),
			"twist": -16.0, "bend": -6.0, "hips": Vector3(0, -0.08, -0.06)},
		{"t": 0.45, "r": Vector3(-0.25, 1.15, 0.02), "l": Vector3(0.08, 1.18, 0.34), "lb": Vector3(0.25, 0.05, 0.97),
			"twist": -12.0, "bend": 8.0, "hips": Vector3(0, -0.07, 0.02)},
		{"t": 1.0}]},
	"ss_raise": {"length": 0.45, "loop": false, "keys": [
		{"t": 0.0, "w": 0.0, "twist": 0.0, "bend": 0.0, "hips": Vector3.ZERO},
		{"t": 0.6, "w": 0.85, "l": Vector3(0.1, 1.22, 0.28), "lb": Vector3(0.3, 0.1, 0.95)},
		{"t": 1.0, "w": 1.0}]},
	"ss_lower": {"length": 0.45, "loop": false, "keys": [
		{"t": 0.0, "w": 1.0},
		{"t": 1.0, "w": 0.0, "twist": 0.0, "bend": 0.0, "hips": Vector3.ZERO}]},
	"sp2_guard": {"length": 2.5, "loop": true, "two": true, "keys": [
		{"t": 0.0},
		{"t": 0.5, "r": Vector3(-0.2, 1.14, -0.05), "twist": -12.0, "bend": 5.0, "hips": Vector3(0, -0.035, 0.0)},
		{"t": 1.0}]},
	"sp2_thrust": {"length": 0.6, "loop": false, "two": true, "keys": [
		{"t": 0.0},
		{"t": 0.28, "r": Vector3(-0.26, 1.1, -0.2), "b": Vector3(0.1, 0.25, 0.96), "twist": -26.0, "bend": 3.0, "hips": Vector3(0, -0.04, -0.04)},
		{"t": 0.46, "r": Vector3(-0.12, 1.2, 0.22), "b": Vector3(0.04, 0.1, 1.0), "twist": 10.0, "bend": 12.0, "hips": Vector3(0, -0.07, 0.09)},
		{"t": 0.6, "r": Vector3(-0.12, 1.19, 0.2), "b": Vector3(0.04, 0.1, 1.0), "twist": 9.0, "bend": 12.0, "hips": Vector3(0, -0.07, 0.08)},
		{"t": 1.0}]},
	"sp2_thrust_high": {"length": 0.66, "loop": false, "two": true, "keys": [
		{"t": 0.0},
		{"t": 0.3, "r": Vector3(-0.24, 1.5, -0.14), "b": Vector3(0.08, -0.05, 1.0), "twist": -18.0, "bend": -4.0, "hips": Vector3(0, -0.03, -0.03)},
		{"t": 0.48, "r": Vector3(-0.14, 1.42, 0.2), "b": Vector3(0.04, -0.28, 0.96), "twist": 10.0, "bend": 12.0, "hips": Vector3(0, -0.07, 0.08)},
		{"t": 0.62, "r": Vector3(-0.14, 1.41, 0.19), "b": Vector3(0.04, -0.27, 0.96), "twist": 9.0, "bend": 12.0, "hips": Vector3(0, -0.07, 0.08)},
		{"t": 1.0}]},
	"sp2_block": {"length": 1.6, "loop": true, "two": true, "keys": [
		{"t": 0.0, "r": Vector3(-0.24, 1.36, 0.32), "b": Vector3(1.0, 0.12, 0.08), "twist": -4.0, "bend": -6.0, "hips": Vector3(0, -0.06, -0.03)},
		{"t": 0.5, "r": Vector3(-0.24, 1.38, 0.32), "b": Vector3(1.0, 0.14, 0.08), "twist": -3.0, "bend": -5.0, "hips": Vector3(0, -0.055, -0.03)},
		{"t": 1.0, "r": Vector3(-0.24, 1.36, 0.32), "b": Vector3(1.0, 0.12, 0.08), "twist": -4.0, "bend": -6.0, "hips": Vector3(0, -0.06, -0.03)}]},
}

## Developers: ?combatAnimations=0 (or --combatAnimations=0) is the combat
## animation as before (set by main.gd before any character is made).
static var enabled := true
## Developers: ?spearShieldAnimations=0 (or --spearShieldAnimations=0) is the
## spear and shield as in 9A (the ss_ and sp2_ clips are not made; the spear and
## shield keep their fixed angles).
static var spear_shield := true

## Baked clips, by rig (the skeleton's bone list), shared by every character on it.
static var _baked: Dictionary = {}
static var bake_ms := 0.0   # how long the baking took (once per rig, at the first character)


## Adds the combat clips to a character on this rig and maps its actions to
## them ("combat_idle", "slash_h", ...). Returns false (adding nothing) for a
## model on another rig.
static func install(body) -> bool:
	var sk: Skeleton3D = body.skeleton
	var ap: AnimationPlayer = body.anim
	if sk == null or ap == null or not ap.has_animation("Idle"):
		return false
	for b in NEEDS:
		if sk.find_bone(b) < 0:
			return false
	var key := "%d:%s:%s" % [sk.get_bone_count(), sk.get_bone_name(sk.get_bone_count() - 1), spear_shield]
	if not _baked.has(key):
		var t0 := Time.get_ticks_usec()
		var base: Animation = ap.get_animation("Idle")
		var clips := {}
		for name in CLIPS:
			clips[name] = _bake(sk, base, CLIPS[name])
		if spear_shield:
			for name in SS_CLIPS:
				clips[name] = _bake(sk, base, _filled(SS_CLIPS[name]))
		_baked[key] = clips
		bake_ms += (Time.get_ticks_usec() - t0) / 1000.0
		print("Combat clips baked: %d in %.1f ms" % [clips.size(), bake_ms])
	var lib: AnimationLibrary = ap.get_animation_library(&"")
	for name in _baked[key]:
		var full := "Combat_%s" % name
		if not lib.has_animation(full):
			lib.add_animation(full, _baked[key][name])
		body._actions[name] = full
	return true


## Whether this character has the 9B spear and shield clips.
static func has_spear_shield(body) -> bool:
	return body._actions.has("ss_guard")


## The spear in a hand posed by these clips: the haft along the hand's Z (as a
## blade), from the hand's global transform (a bone attachment's).
static func spear_basis(hand: Basis) -> Basis:
	return hand.orthonormalized() * Basis(Vector3.RIGHT, PI / 2)


## The shield on a forearm posed by these clips: facing along the hand's Z,
## kept upright; `offset` (in the shield's own axes: x to its left, y up, z
## out of its face) from the hand to the shield's middle.
## How much the spear and shield hang on the hands (1) rather than at their
## fixed angles (0), playing `anim_name` at `at` seconds: all through these
## clips, but rising through the raise and falling through the lower, with the
## arms. The game eases toward it (so other clips ease out).
static func hold_weight(anim_name: String, at: float) -> float:
	if anim_name == "Combat_ss_raise" or anim_name == "Combat_ss_lower":
		var u := clampf(at / float(SS_CLIPS["ss_raise"]["length"]), 0.0, 1.0)
		u = u * u * (3.0 - 2.0 * u)
		return u if anim_name == "Combat_ss_raise" else 1.0 - u
	if not _held_by_clip.has(anim_name):
		_held_by_clip[anim_name] = 1.0 if anim_name.begins_with("Combat_ss_") or anim_name.begins_with("Combat_sp2_") else 0.0
	return _held_by_clip[anim_name]


## Whether the pieces hang on the hands in a clip, by its name (worked out once).
static var _held_by_clip := {}


## Whether a clip's hold changes as it plays (the raise and the lower).
static func hold_moves(anim_name: String) -> bool:
	return anim_name == "Combat_ss_raise" or anim_name == "Combat_ss_lower"


## Between where a piece was held (`a`) and where the hand holds it (`b`).
static func blend(a: Transform3D, b: Transform3D, w: float) -> Transform3D:
	if w <= 0.0:
		return a
	if w >= 1.0:
		return b
	var q := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), w)
	return Transform3D(Basis(q), a.origin.lerp(b.origin, w))


## From the left hand to the shield's middle (as soldier.gd held it, 9A).
const SHIELD_OFFSET := Vector3(0.05, 0.21, 0.14)


static func shield_hold(hand: Transform3D, offset: Vector3) -> Transform3D:
	var face := hand.basis.orthonormalized().z
	face.y *= 0.35   # (a shield stays near upright, whichever way the wrist turns)
	if face.length() < 0.05:
		face = Vector3.FORWARD
	var basis := Basis.looking_at(face.normalized(), Vector3.UP, true)
	return Transform3D(basis, hand.origin + basis * offset)


## Fills each key's missing fields from the guard it starts and ends on (the
## spear-and-shield clips are written as changes from their guard).
static func _filled(spec: Dictionary) -> Dictionary:
	var guard: Dictionary = SP2_GUARD if spec.get("two", false) else SS_GUARD
	var out := spec.duplicate()
	var keys := []
	for k in spec["keys"]:
		var full := guard.duplicate()
		full["w"] = 1.0
		if not full.has("l"):
			full["l"] = Vector3.ZERO   # (worked out from the right hand)
			full["lb"] = Vector3.FORWARD
		full.merge(k, true)
		keys.append(full)
	out["keys"] = keys
	return out


# ---------- Baking ----------

static func _bake(sk: Skeleton3D, base: Animation, spec: Dictionary) -> Animation:
	var n := sk.get_bone_count()
	var length: float = spec["length"]
	var keys: Array = spec["keys"]
	# The base clip's tracks, by bone.
	var rot_track := {}
	var pos_track := {}
	var path_of := {}
	for t in base.get_track_count():
		var path := base.track_get_path(t)
		var bone := sk.find_bone(path.get_concatenated_subnames())
		if bone < 0:
			continue
		path_of[bone] = path
		match base.track_get_type(t):
			Animation.TYPE_ROTATION_3D:
				rot_track[bone] = t
			Animation.TYPE_POSITION_3D:
				pos_track[bone] = t
	var prefix := str(path_of[sk.find_bone("pelvis")]).get_slice(":", 0)
	var anim := Animation.new()
	anim.length = length
	anim.loop_mode = Animation.LOOP_LINEAR if spec["loop"] else Animation.LOOP_NONE
	# One rotation track per bone the base moves or this changes; the pelvis's position.
	var touched := {}
	for b in NEEDS:
		touched[sk.find_bone(b)] = true
	for b in rot_track:
		touched[b] = true
	var out_rot := {}
	for b in touched:
		var idx := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(idx, NodePath(path_of.get(b, "%s:%s" % [prefix, sk.get_bone_name(b)])))
		out_rot[b] = idx
	var pelvis := sk.find_bone("pelvis")
	var out_pos := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(out_pos, NodePath(path_of.get(pelvis, "%s:pelvis" % prefix)))
	var frames := maxi(int(round(length * FPS)), 2)
	for f in frames + 1:
		var time := length * f / frames
		var k := _key_at(keys, float(f) / frames)
		var base_t := fmod(time, base.length) if spec["loop"] else fmod(time * 0.5, base.length)
		var pose := _pose(sk, base, rot_track, pos_track, base_t, k, spec.get("two", false))
		for b in out_rot:
			anim.rotation_track_insert_key(out_rot[b], time, (pose["local"][b] as Transform3D).basis.get_rotation_quaternion())
		anim.position_track_insert_key(out_pos, time, (pose["local"][pelvis] as Transform3D).origin)
	return anim


## The key at `u` (0-1): authored keys eased into one another.
static func _key_at(keys: Array, u: float) -> Dictionary:
	var a: Dictionary = keys[0]
	var b: Dictionary = keys[-1]
	for i in keys.size() - 1:
		if u >= float(keys[i]["t"]) and u <= float(keys[i + 1]["t"]):
			a = keys[i]
			b = keys[i + 1]
			break
	var span := maxf(float(b["t"]) - float(a["t"]), 0.0001)
	var s := clampf((u - float(a["t"])) / span, 0.0, 1.0)
	s = s * s * (3.0 - 2.0 * s)   # ease in and out: weight, not snapping
	var out := {}
	for field in a:
		if field == "t":
			continue
		var va = a[field]
		var vb = b[field]
		if va is Vector3 and field in ["b", "lb"]:
			out[field] = (va as Vector3).normalized().slerp((vb as Vector3).normalized(), s)
		else:
			out[field] = lerp(va, vb, s)
	return out


## The pose at one moment: the base clip's, then the key applied. Returns
## {"local": Array[Transform3D] by bone}.
static func _pose(sk: Skeleton3D, base: Animation, rot_track: Dictionary, pos_track: Dictionary, t: float, k: Dictionary, two := false) -> Dictionary:
	var n := sk.get_bone_count()
	var local := []
	local.resize(n)
	for i in n:
		var rest := sk.get_bone_rest(i)
		var q: Quaternion = base.rotation_track_interpolate(rot_track[i], t) if rot_track.has(i) else rest.basis.get_rotation_quaternion()
		var p: Vector3 = base.position_track_interpolate(pos_track[i], t) if pos_track.has(i) else rest.origin
		local[i] = Transform3D(Basis(q), p)
	var idle := local.duplicate()
	var b := func(name: String) -> int: return sk.find_bone(name)
	# Weight: the pelvis shifts (in its parent's space, which is the model's here).
	var pelvis: int = b.call("pelvis")
	local[pelvis] = Transform3D(local[pelvis].basis, local[pelvis].origin + (k["hips"] as Vector3))
	var g := _globals(sk, local)
	# The torso: twist (about up), bend (about the side), lean, shared over the spine.
	var twist := deg_to_rad(float(k["twist"]))
	var bend := deg_to_rad(float(k["bend"]))
	var lean := deg_to_rad(float(k["lean"]))
	for pair in [["spine_01", 0.3], ["spine_02", 0.35], ["spine_03", 0.35]]:
		var bone: int = b.call(pair[0])
		var share: float = pair[1]
		var r := Basis(Vector3.UP, twist * share) * Basis(Vector3.RIGHT, bend * share) * Basis(Vector3.FORWARD, -lean * share)
		_rotate_in_model(sk, local, g, bone, r)
		g = _globals(sk, local)
	# The head stays on what it watches: most of the twist and bend undone at the neck.
	_rotate_in_model(sk, local, g, b.call("neck_01"), Basis(Vector3.RIGHT, -bend * 0.7) * Basis(Vector3.UP, -twist * 0.75))
	g = _globals(sk, local)
	# The arms, by IK: the right hand to "r" with the blade along "b"; the left to "l".
	_arm(sk, local, g, "_r", k["r"], k["b"], Vector3(-0.35, -0.55, -0.3))
	g = _globals(sk, local)
	if two:
		# Phase 9B: the left hand on the haft, ahead of the right (both grips
		# 0.07 along their hand from the bone, as the game holds the spear).
		var hr: Transform3D = g[b.call("hand_r")]
		var grip_r := hr.origin + hr.basis.orthonormalized().y * 0.07
		var blade := (k["b"] as Vector3).normalized()
		var target := grip_r + blade * 0.36
		_arm(sk, local, g, "_l", target, blade, Vector3(0.35, -0.6, -0.2))
		g = _globals(sk, local)
		var hl: Transform3D = g[b.call("hand_l")]
		_arm(sk, local, g, "_l", target - hl.basis.orthonormalized().y * 0.07, blade, Vector3(0.35, -0.6, -0.2))
	else:
		_arm(sk, local, g, "_l", k["l"], k["lb"], Vector3(0.35, -0.6, -0.2))
	# Phase 9B: part way from the rig's Idle (a raise, a lower).
	var w: float = k.get("w", 1.0)
	if w < 1.0:
		for i in local.size():
			var a: Transform3D = idle[i]
			var c: Transform3D = local[i]
			local[i] = Transform3D(Basis(a.basis.get_rotation_quaternion().slerp(c.basis.get_rotation_quaternion(), w)), a.origin.lerp(c.origin, w))
	return {"local": local}


static func _globals(sk: Skeleton3D, local: Array) -> Array:
	var n := sk.get_bone_count()
	var g := []
	g.resize(n)
	for i in n:
		var parent := sk.get_bone_parent(i)
		g[i] = (g[parent] as Transform3D) * (local[i] as Transform3D) if parent >= 0 else local[i]
	return g


## Turns a bone (and so everything below it) by `r`, given in model space, about its own joint.
static func _rotate_in_model(sk: Skeleton3D, local: Array, g: Array, bone: int, r: Basis) -> void:
	var gb: Basis = (g[bone] as Transform3D).basis.orthonormalized()
	var parent := sk.get_bone_parent(bone)
	var pb: Basis = (g[parent] as Transform3D).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var new_global := r * gb
	local[bone] = Transform3D((pb.inverse() * new_global).orthonormalized(), (local[bone] as Transform3D).origin)


## Two-bone IK for one arm: the hand to `target`, the elbow toward `pole`
## (an offset from the shoulder), the hand's Z (the blade, the shield face)
## along `blade`. Bones point along their own Y.
static func _arm(sk: Skeleton3D, local: Array, g: Array, side: String, target: Vector3, blade: Vector3, pole: Vector3) -> void:
	var up := sk.find_bone("upperarm" + side)
	var lo := sk.find_bone("lowerarm" + side)
	var hand := sk.find_bone("hand" + side)
	var s: Vector3 = (g[up] as Transform3D).origin
	var l1: float = ((g[lo] as Transform3D).origin - s).length()
	var l2: float = ((g[hand] as Transform3D).origin - (g[lo] as Transform3D).origin).length()
	var to := target - s
	var d := clampf(to.length(), absf(l1 - l2) + 0.01, (l1 + l2) * 0.985)
	var dir := to.normalized()
	# The elbow: on the circle of reach, toward the pole.
	var a := (l1 * l1 + d * d - l2 * l2) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pole_dir := (pole - dir * pole.dot(dir)).normalized()
	var elbow := s + dir * a + pole_dir * h
	var hand_at := s + dir * d
	# Upper arm toward the elbow.
	_aim(sk, local, g, up, elbow - s)
	g = _globals(sk, local)
	# Forearm toward the hand.
	_aim(sk, local, g, lo, hand_at - (g[lo] as Transform3D).origin)
	g = _globals(sk, local)
	# The hand: its Y continues the forearm (bent at the wrist as the blade needs), its Z along the blade.
	var z := blade.normalized()
	var fore := (hand_at - elbow).normalized()
	var y := fore - z * z.dot(fore)
	if y.length() < 0.05:
		y = Vector3.UP - z * z.dot(Vector3.UP)
	y = y.normalized()
	var x := y.cross(z).normalized()
	var want := Basis(x, y, z)
	var pb: Basis = (g[lo] as Transform3D).basis.orthonormalized()
	local[hand] = Transform3D((pb.inverse() * want).orthonormalized(), (local[hand] as Transform3D).origin)


## Turns a bone so its Y (its length) points along `dir`, by the shortest turn.
static func _aim(sk: Skeleton3D, local: Array, g: Array, bone: int, dir: Vector3) -> void:
	var gb: Basis = (g[bone] as Transform3D).basis.orthonormalized()
	var from := gb.y.normalized()
	var to := dir.normalized()
	var axis := from.cross(to)
	if axis.length() < 1e-5:
		return
	var r := Basis(axis.normalized(), from.angle_to(to))
	_rotate_in_model(sk, local, g, bone, r)
