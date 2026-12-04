## Phase 9A: renders the combat clips on the shared rig, frame by frame, to
## review them (and the old Sword_Slash, for comparison): the ranger holding a
## gladius aligned to the hand, a legionary with spear and shield, from the
## front three-quarter and the side.
##   xvfb-run -s "-screen 0 1920x1200x24" godot --path last-light/game \
##       --rendering-driver opengl3 --script res://tools/pose_lab.gd [-- --clips=slash_h,block]
## Images (one strip per clip and view) go to $SHOT_DIR.
extends SceneTree

const CharacterModel = preload("res://scripts/character_model.gd")
const CombatAnims = preload("res://scripts/combat_anims.gd")
const STEPS := 6

var _dir := ""


func _initialize() -> void:
	_dir = OS.get_environment("SHOT_DIR")
	if _dir == "":
		_dir = OS.get_user_data_dir().path_join("pose_lab")
	DirAccess.make_dir_recursive_absolute(_dir)
	_run.call_deferred()


func _run() -> void:
	root.get_window().size = Vector2i(480, 560)
	var stage := Node3D.new()
	root.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.6, 0.66)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	env.environment.ambient_light_energy = 0.6
	stage.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	stage.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	(floor_mesh.mesh as PlaneMesh).size = Vector2(6, 6)
	stage.add_child(floor_mesh)
	var cam := Camera3D.new()
	stage.add_child(cam)
	cam.current = true
	cam.fov = 40.0

	var who := "ranger"
	var only := []
	for a in OS.get_cmdline_user_args():
		if a == "--spearShieldAnimations=0":
			CombatAnims.spear_shield = false
		if a.begins_with("--clips="):
			only = a.trim_prefix("--clips=").split(",")
		if a.begins_with("--who="):
			who = a.trim_prefix("--who=")
	var body = CharacterModel.new()
	stage.add_child(body)
	var scene: PackedScene = load("res://models/player/ranger.scn" if who != "legionary" else "res://models/soldiers/legionary.scn")
	body.build(scene, 1.62, false, {"idle": ["Idle"], "run": ["Run"], "slash": ["Sword_Slash"]})
	var ok: bool = CombatAnims.install(body)
	print("POSE install ", ok)
	var hand: Node3D = body.bone_follower("Palm.R")
	var lhand: Node3D = body.bone_follower("Palm.L")
	var weapon := MeshInstance3D.new()
	weapon.mesh = load("res://models/weapons/gladius.res" if who == "ranger" else ("res://models/weapons/spear_iron.res" if who == "spear" else "res://models/weapons/spear_pilum.res"))
	weapon.top_level = true
	stage.add_child(weapon)
	var shield: MeshInstance3D = null
	if who == "legionary":
		shield = MeshInstance3D.new()
		shield.mesh = load("res://models/weapons/scutum.res")
		shield.top_level = true
		stage.add_child(shield)
	if OS.get_cmdline_user_args().has("--marker"):
		var mark := MeshInstance3D.new()
		mark.mesh = SphereMesh.new()
		(mark.mesh as SphereMesh).radius = 0.05
		(mark.mesh as SphereMesh).height = 0.1
		var mm := StandardMaterial3D.new()
		mm.albedo_color = Color(1, 0, 0)
		mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mark.material_override = mm
		hand.add_child(mark)   # red ball: the RIGHT hand
	var clips := ["slash", "combat_idle", "slash_h", "slash_v", "slash_d", "block"] if who == "ranger" else ["slash", "spear_guard", "thrust"]
	if CombatAnims.spear_shield and who == "legionary":
		clips += ["ss_guard", "ss_wall", "ss_thrust", "ss_thrust_high", "ss_block", "ss_raise", "ss_lower"]
	if who == "spear":
		clips = ["spear_guard", "thrust"] + (["sp2_guard", "sp2_thrust", "sp2_thrust_high", "sp2_block"] if CombatAnims.spear_shield else [])
	var loops := ["combat_idle", "block", "spear_guard", "ss_guard", "ss_wall", "sp2_guard", "sp2_block"]
	for clip in clips:
		if not only.is_empty() and not clip in only:
			continue
		var anim_name: String = body._actions[clip]
		var length: float = body.anim.get_animation(anim_name).length
		for view in ["front", "side"]:
			if view == "front":
				cam.position = Vector3(-2.0, 1.35, 2.7)
			else:
				cam.position = Vector3(-3.3, 1.25, 0.15)
			cam.look_at(Vector3(0, 1.05, 0.15))
			var frames := []
			for i in STEPS:
				var t := length * i / (STEPS - 1) if not clip in loops else length * i / STEPS
				body.anim.play(anim_name, 0.0)
				body.anim.seek(minf(t, length - 0.001), true)
				body.anim.advance(0.0)
				body.anim.speed_scale = 0.0   # held at this moment while the frames below draw
				await process_frame
				await process_frame   # (bone attachments catch up a frame later)
				var hb: Basis = hand.global_transform.basis.orthonormalized()
				if view == "front" and OS.get_cmdline_user_args().has("--measure"):
					var sk: Skeleton3D = body.skeleton
					var hr: Vector3 = sk.get_bone_global_pose(sk.find_bone("hand_r")).origin
					var hl: Vector3 = sk.get_bone_global_pose(sk.find_bone("hand_l")).origin
					var zr: Vector3 = sk.get_bone_global_pose(sk.find_bone("hand_r")).basis.z.normalized()
					print("MEASURE %s t=%.2f hand_r=%s blade=%s hand_l=%s" % [clip, t, hr.snapped(Vector3.ONE * 0.01), zr.snapped(Vector3.ONE * 0.01), hl.snapped(Vector3.ONE * 0.01)])
				var nine_b: bool = clip.begins_with("ss_") or clip.begins_with("sp2_")
				if who == "ranger" or (who == "spear" and nine_b):
					weapon.global_transform = Transform3D(hb * Basis(Vector3.RIGHT, PI / 2), hand.global_position + hb.y * 0.07)
				elif nine_b:
					# Phase 9B: as the game holds them in these clips (soldier.gd).
					var w := CombatAnims.hold_weight(anim_name, t)
					weapon.global_transform = CombatAnims.blend(Transform3D(Basis(Vector3.RIGHT, PI / 2 - 0.3), hand.global_position),
						Transform3D(CombatAnims.spear_basis(hand.global_transform.basis), hand.global_position), w)
					shield.global_transform = CombatAnims.blend(Transform3D(Basis(Vector3.UP, 0.35), lhand.global_position + Vector3(0.05, 0.21, 0.14)),
						CombatAnims.shield_hold(lhand.global_transform, CombatAnims.SHIELD_OFFSET), w)
				elif who == "spear":
					weapon.global_transform = Transform3D(Basis(Vector3.RIGHT, PI / 2 - 0.3), hand.global_position)
				else:
					# Soldiers keep their spear pointing ahead (as the game holds it).
					weapon.global_transform = Transform3D(Basis(Vector3.RIGHT, PI / 2 - 0.3), hand.global_position)
					shield.global_transform = Transform3D(Basis(Vector3.UP, 0.35), lhand.global_position + Vector3(0.05, 0.21, 0.14))
				if OS.get_cmdline_user_args().has("--measure"):
					print("PLACED %s %s t=%.2f spear_y=%s" % [clip, view, t, weapon.global_transform.basis.y.normalized().snapped(Vector3.ONE * 0.01)])
				if shield and view == "front" and OS.get_cmdline_user_args().has("--measure"):
					# Phase 9B: clipping. Points along the haft inside the shield's
					# board, and how far the shield's face stands in front of the chest.
					var inv: Transform3D = shield.global_transform.affine_inverse()
					var box: AABB = shield.mesh.get_aabb()
					var through := 0
					for k in 40:
						var at: Vector3 = weapon.global_transform * Vector3(0, lerpf(-0.53, 1.3, k / 39.0), 0)
						if box.has_point(inv * at):
							through += 1
					var sk2: Skeleton3D = body.skeleton
					var chest: Vector3 = sk2.global_transform * sk2.get_bone_global_pose(sk2.find_bone("spine_03")).origin
					var gap: float = (inv * chest).z - box.position.z   # (behind the board: negative)
					print("CLIP %s t=%.2f haft_points_in_shield=%d chest_behind_board=%.3f m" % [clip, t, through, -gap])
				await RenderingServer.frame_post_draw
				frames.append(root.get_texture().get_image())
			var w: int = frames[0].get_width()
			var h: int = frames[0].get_height()
			var strip := Image.create(w * frames.size(), h, false, Image.FORMAT_RGBA8)
			for i in frames.size():
				var f: Image = frames[i]
				f.convert(Image.FORMAT_RGBA8)
				strip.blit_rect(f, Rect2i(0, 0, w, h), Vector2i(i * w, 0))
			strip.save_png(_dir.path_join("%s_%s_%s.png" % [who, clip, view]))
			print("POSE ", clip, " ", view)
	quit(0)
