## Phase 14B (GRAPHICS_PHASE_14B_ENTERABLE_BUILDINGS.md): the audit. Every
## building type's size as drawn before 14B (its model's bounds: width x depth
## x height, metres = tiles) and after (a building you walk into: its plan's
## footprint, ceiling and ridge), the survivor's size (their model's bounds,
## and the point they stand on), and each new model's triangles and meshes.
## Runs headless: godot --headless --path last-light/game --script res://tools/enterable_audit.gd
## Prints ENTER_AUDIT {json}.
extends SceneTree

const PerfBench = preload("res://scripts/perf_bench.gd")
const Structure = preload("res://scripts/structure.gd")
const Plans = preload("res://scripts/enterable_plans.gd")
const Models = preload("res://scripts/enterable_models.gd")


func _initialize() -> void:
	_run.call_deferred()


func _bounds(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		if g.mesh == null:
			continue
		var b: AABB = n.global_transform.affine_inverse() * g.global_transform * g.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	if main.hud.is_modal():
		main.hud._choose(0)
	main.bench_mode = true
	var bench = PerfBench.new()
	bench.main = main
	var spots: Dictionary = bench._find_spots()
	bench._go(spots["empty"])
	await process_frame
	var out := {"player": {}, "before": {}, "after": {}, "models": {}}
	var pb := _bounds(main.player)
	out["player"] = {"model_height": snappedf(pb.size.y, 0.01), "model_width": snappedf(maxf(pb.size.x, pb.size.z), 0.01),
		"collision": "a point (player.gd _can_be_at); 14B keeps walls and furniture %.2f m from it" % Plans.RADIUS,
		"speed_m_s": snappedf(main.player.SPEED / 16.0, 0.01), "eye_height": main.EYE_HEIGHT}
	var keep := Structure.use_enterable
	Structure.use_enterable = false
	var cell: Vector2i = main.world.cell_of(main.player.pos) + Vector2i(3, 3)
	for kind in Structure.ORDER:
		var s: Structure = Structure.new()
		s.setup(main.world, kind, cell)
		root.add_child(s)
		await process_frame
		var b := _bounds(s)
		out["before"][kind] = [snappedf(b.size.x, 0.01), snappedf(b.size.z, 0.01), snappedf(b.size.y, 0.01)]
		s.queue_free()
	Structure.use_enterable = keep
	for kind in Plans.PLANS:
		var p: Dictionary = Plans.plan(kind)
		out["after"][kind] = {"footprint": p["size"], "ceiling": p["height"], "ridge": p["ridge"], "door": [float(p["door"][1]) - float(p["door"][0]), Plans.DOOR_H]}
		var tris := 0
		var parts := {}
		for part in Models.meshes(kind):
			var m: ArrayMesh = Models.meshes(kind)[part]
			var n := 0
			for i in m.get_surface_count():
				n += m.surface_get_array_len(i) / 3
			parts[part] = n
			tris += n
		out["models"][kind] = {"triangles": tris, "by_part": parts}
	print("ENTER_AUDIT ", JSON.stringify(out))
	quit(0)
