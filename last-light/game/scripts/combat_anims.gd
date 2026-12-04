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

## Developers: ?combatAnimations=0 (or --combatAnimations=0) is the combat
## animation as before (set by main.gd before any character is made).
static var enabled := true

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
	var key := "%d:%s" % [sk.get_bone_count(), sk.get_bone_name(sk.get_bone_count() - 1)]
	if not _baked.has(key):
		var t0 := Time.get_ticks_usec()
		var base: Animation = ap.get_animation("Idle")
		var clips := {}
		for name in CLIPS:
			clips[name] = _bake(sk, base, CLIPS[name])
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
		var pose := _pose(sk, base, rot_track, pos_track, base_t, k)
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
static func _pose(sk: Skeleton3D, base: Animation, rot_track: Dictionary, pos_track: Dictionary, t: float, k: Dictionary) -> Dictionary:
	var n := sk.get_bone_count()
	var local := []
	local.resize(n)
	for i in n:
		var rest := sk.get_bone_rest(i)
		var q: Quaternion = base.rotation_track_interpolate(rot_track[i], t) if rot_track.has(i) else rest.basis.get_rotation_quaternion()
		var p: Vector3 = base.position_track_interpolate(pos_track[i], t) if pos_track.has(i) else rest.origin
		local[i] = Transform3D(Basis(q), p)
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
	_arm(sk, local, g, "_l", k["l"], k["lb"], Vector3(0.35, -0.6, -0.2))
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
