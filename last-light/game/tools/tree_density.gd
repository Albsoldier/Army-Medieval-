## PE1 step 1 (PE1_STEP1_TREE_DENSITY_REPORT.md): counts the world's starting
## props for several seeds, by kind and by the ground they stand on, and how
## open the forests are. Deterministic: the same seed always prints the same.
##   godot --headless --path game --script res://tools/tree_density.gd -- --out=res://../perf/pe1/after.json
## Seeds: the island (main.gd WORLD_SEED) and four others.
extends SceneTree

const World = preload("res://scripts/world.gd")
const Main = preload("res://scripts/main.gd")
const SEEDS := [Main.WORLD_SEED, 1, 42, 777, 123456]
const GROUND := ["deep", "water", "sand", "grass", "forest", "rock"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.trim_prefix("--out=")
	var result := {}
	for s in SEEDS:
		var world: World = World.new()
		root.add_child(world)
		world.generate(s)
		var kinds := {}
		var by_ground := {}          # ground -> {tiles, trees}
		var trees := {}              # cell -> true
		var forest_cells := []
		var blocks := {}             # 64x64 block -> [forest tiles, trees on forest]
		var hash_parts := PackedStringArray()
		var other_parts := PackedStringArray()   # everything but trees
		var tree_parts := PackedStringArray()
		for cz in World.CHUNKS:
			for cx in World.CHUNKS:
				var ck := Vector2i(cx, cz)
				var props: Dictionary = world._chunk_props(ck)
				var types: PackedByteArray = world._chunk_data(ck)["t"]
				for lz in World.CHUNK:
					for lx in World.CHUNK:
						var cell := Vector2i(cx * World.CHUNK + lx, cz * World.CHUNK + lz)
						var g: String = GROUND[types[lz * World.CHUNK + lx]]
						if not by_ground.has(g):
							by_ground[g] = {"tiles": 0, "trees": 0}
						by_ground[g]["tiles"] += 1
						var k: String = props.get(cell, "")
						if k != "":
							kinds[k] = int(kinds.get(k, 0)) + 1
							hash_parts.append("%d,%d,%s" % [cell.x, cell.y, k])
							if k == "tree":
								tree_parts.append("%d,%d" % [cell.x, cell.y])
							else:
								other_parts.append("%d,%d,%s" % [cell.x, cell.y, k])
						if k == "tree":
							by_ground[g]["trees"] += 1
							trees[cell] = true
						if g == "forest":
							forest_cells.append(cell)
							var b := Vector2i(cell.x / 64, cell.y / 64)
							if not blocks.has(b):
								blocks[b] = [0, 0]
							blocks[b][0] += 1
							if k == "tree":
								blocks[b][1] += 1
		# How open the forests are: forest tiles with no tree within 2 tiles (a clearing),
		# and the mean distance from a forest tile to its nearest tree (up to 6).
		var clear := 0
		var dist_sum := 0.0
		for c in forest_cells:
			var best := 7.0
			for dz in range(-6, 7):
				for dx in range(-6, 7):
					if trees.has(c + Vector2i(dx, dz)):
						best = minf(best, Vector2(dx, dz).length())
			if best > 2.0:
				clear += 1
			dist_sum += best
		# The thinnest forest areas: 64x64 blocks with at least 400 forest tiles.
		var dens := []
		for b in blocks:
			if blocks[b][0] >= 400:
				dens.append(float(blocks[b][1]) / blocks[b][0])
		dens.sort()
		var ground_out := {}
		for g in by_ground:
			ground_out[g] = {"tiles": by_ground[g]["tiles"], "trees": by_ground[g]["trees"],
				"trees_per_100_tiles": snappedf(100.0 * by_ground[g]["trees"] / maxf(1, by_ground[g]["tiles"]), 0.01)}
		var r := {"props": kinds, "trees": trees.size(), "by_ground": ground_out,
			"forest_clearings_pct": snappedf(100.0 * clear / maxf(1, forest_cells.size()), 0.1),
			"forest_mean_dist_to_tree": snappedf(dist_sum / maxf(1, forest_cells.size()), 0.01),
			"forest_blocks": dens.size(),
			"forest_block_density_min_p10_median": [snappedf(dens[0], 0.001) if dens.size() else 0.0,
				snappedf(dens[int(dens.size() * 0.1)], 0.001) if dens.size() else 0.0, snappedf(dens[dens.size() / 2], 0.001) if dens.size() else 0.0],
			"props_hash": "\n".join(hash_parts).hash(), "non_tree_hash": "\n".join(other_parts).hash()}
		if out_path != "":
			var tf := FileAccess.open(out_path.get_basename() + "_trees_%d.txt" % s, FileAccess.WRITE)
			tf.store_string("\n".join(tree_parts))
			tf.close()
		result[str(s)] = r
		print("TREE_DENSITY seed %d: trees %d, props %s, forest %s/100, grass %s/100, clearings %s%%, hash %d" % [s, r["trees"], JSON.stringify(kinds),
			ground_out.get("forest", {}).get("trees_per_100_tiles", 0), ground_out.get("grass", {}).get("trees_per_100_tiles", 0), r["forest_clearings_pct"], r["props_hash"]] + "; non-tree hash %d" % r["non_tree_hash"])
		world.queue_free()
		await process_frame
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(JSON.stringify(result, " "))
		f.close()
	print("TREE_DENSITY_DONE")
	quit(0)
