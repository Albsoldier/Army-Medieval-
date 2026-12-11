## MP4: writes server/src/world_table.js, the island's gatherable things and
## places for the room server, which can't run the game's world generation.
## The island never changes (main.gd WORLD_SEED), so this is made once and
## committed, like MP2's island_mask.js.
##   godot --headless --path game --script res://tools/export_world_table.gd
##
## Props: every cell's starting prop (tree, bush, rock, iron or gold rock), in
## row order (x east, z south): for each prop, the gap since the last one
## (varint) and its kind (one byte). Base64.
## Places: id, kind, cell (for discoveries and finds), as JSON.
extends SceneTree

const World = preload("res://scripts/world.gd")
const Main = preload("res://scripts/main.gd")
const KINDS := ["", "tree", "bush", "rock", "iron_rock", "gold_rock"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world: World = World.new()
	root.add_child(world)
	world.generate(Main.WORLD_SEED)
	var cells := {}   # index -> kind code
	for cz in World.CHUNKS:
		for cx in World.CHUNKS:
			var props: Dictionary = world._chunk_props(Vector2i(cx, cz))
			for cell in props:
				var code := KINDS.find(str(props[cell]))
				if code > 0:
					cells[cell.y * World.SIZE + cell.x] = code
	var idx := cells.keys()
	idx.sort()
	var bytes := PackedByteArray()
	var last := -1
	var counts := {}
	var h := 0
	for i in idx:
		var gap: int = int(i) - last
		last = int(i)
		while gap >= 128:
			bytes.append((gap & 127) | 128)
			gap >>= 7
		bytes.append(gap)
		var code: int = cells[i]
		bytes.append(code)
		counts[KINDS[code]] = int(counts.get(KINDS[code], 0)) + 1
		h = (h * 31 + int(i) * 7 + code) % 2147483647
	var places := []
	for d in world.pois:
		places.append([str(d["id"]), str(d["type"]), int(d["cell"].x), int(d["cell"].y)])
	var b64 := Marshalls.raw_to_base64(bytes)
	var js := """// MP4 (MULTIPLAYER_MP4_SHARED_WORLD_INTERACTION.md): the island's starting
// trees, bushes and rocks, and its places, made by game/tools/export_world_table.gd
// from the game's own world generation (seed %d). Do not edit: run the tool again
// if the island's generation ever changes.
// PROPS_B64: for each prop in row order (index = z * %d + x), the gap from the
// previous index as a varint, then its kind: %s.
export const WORLD_SEED = %d;
export const WORLD_SIZE = %d;
export const PROP_KINDS = %s;
export const PROP_COUNT = %d;
export const PROP_HASH = %d;
export const PROPS_B64 =
  "%s";
export const PLACES = %s;
""" % [Main.WORLD_SEED, World.SIZE, ", ".join(KINDS.slice(1)), Main.WORLD_SEED, World.SIZE,
		JSON.stringify(KINDS), idx.size(), h, b64, JSON.stringify(places)]
	var out := ProjectSettings.globalize_path("res://").path_join("../server/src/world_table.js")
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(js)
	f.close()
	print("WORLD_TABLE %s: %d props %s, hash %d, %d places; %d bytes base64" % [out, idx.size(), counts, h, places.size(), b64.length()])
	quit(0)
