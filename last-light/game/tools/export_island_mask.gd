## MP2: writes server/src/island_mask.js, the island's outline for the room
## server (which can't run the game's world generation). The island never
## changes shape (main.gd WORLD_SEED), so this is made once and committed.
##   godot --headless --path game --script res://tools/export_island_mask.gd
## Each 4 m square (4x4 tiles) is 2 if any of it is land (sand, grass, forest,
## rock), else 1 if any is shallow water, else 0: open sea. 256 x 256 squares,
## four to a byte, base64.
extends SceneTree

const World = preload("res://scripts/world.gd")
const Main = preload("res://scripts/main.gd")
const CELL := 4


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world: World = World.new()
	root.add_child(world)
	world.generate(Main.WORLD_SEED)
	var n := World.SIZE / CELL
	var bytes := PackedByteArray()
	bytes.resize(n * n / 4)
	var counts := [0, 0, 0]
	for by in n:
		for bx in n:
			var v := 0
			for dy in CELL:
				for dx in CELL:
					var t := world.terrain_at(Vector2i(bx * CELL + dx, by * CELL + dy))
					if t != World.DEEP and t != World.WATER:
						v = 2
					elif t == World.WATER and v < 1:
						v = 1
			counts[v] += 1
			var i := by * n + bx
			bytes[i >> 2] |= v << ((i & 3) * 2)
	var b64 := Marshalls.raw_to_base64(bytes)
	var js := """// MP2 (MULTIPLAYER_MP2_PLAYER_SYNCHRONIZATION.md): the island's outline, made by
// game/tools/export_island_mask.gd from the game's own world generation (seed %d).
// %d x %d squares of %d m; each 2 bits: 0 open sea, 1 shallow water, 2 land. Row by row
// from the island's north-west corner (x east, z south), four squares to a byte.
// Do not edit: run the tool again if the island's generation ever changes.
export const ISLAND_SEED = %d;
export const MASK_SIZE = %d;
export const MASK_CELL_M = %d;
export const MASK_B64 =
  "%s";
""" % [Main.WORLD_SEED, n, n, CELL, Main.WORLD_SEED, n, CELL, b64]
	var out := ProjectSettings.globalize_path("res://").path_join("../server/src/island_mask.js")
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(js)
	f.close()
	print("ISLAND_MASK %s: sea %d, shallow %d, land %d squares; %d bytes base64" % [out, counts[0], counts[1], counts[2], b64.length()])
	quit(0)
