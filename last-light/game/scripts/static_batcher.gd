## Phase 5E.1 (GRAPHICS_PHASE_5E1_RENDERING_OPTIMIZATION.md): casts the
## buildings' shadows with one shadow-only MultiMesh per kind of mesh per area,
## instead of each building drawing itself into every shadow pass. Twenty wall
## sections then cost one draw call per shadow pass, not twenty. This reuses
## the idea of kit_batcher.gd (phase 4E.5), but for things that stand still: a
## batch is only redrawn when one of its buildings moves, which is rare (hit,
## damaged, turned to line up, removed).
##
## Only the shadows are batched. Each building is still drawn on its own in the
## colour pass, so it is lit exactly as before: the Compatibility renderer
## gives each drawn object its own few nearest lights (torches, fires), which
## a batch across the village would not get the same way. Each mesh instance
## stops casting its own shadow; the batch casts the same shadow from the same
## mesh at the same place. Batches are grouped by area (REGION metres), so a
## batch is still culled when its part of the island is out of view.
## Build previews (make_ghost) are never batched, nor imported models, whose
## detail levels are chosen per building.
##
## Off with ?renderOpt=0 (or --renderOpt=0), to compare.
extends Node3D

static var enabled := true
## The batcher of the running game (main.gd makes it), or null.
static var current: Node3D

const REGION := 48.0

## key -> {"mmi": MultiMeshInstance3D, "items": Array of MeshInstance3D}
var _groups := {}
## owner instance id -> keys of the groups its meshes are in
var _owner_keys := {}
var _dirty := {}


func _ready() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


## Draws a building's meshes (its direct MeshInstance3D children) in the
## batches. Does nothing when batching is off or there is no running game.
static func adopt(owner_node: Node3D) -> void:
	if not enabled or current == null or owner_node == null:
		return
	current.call("_adopt", owner_node)


## Something about `owner_node` changed (moved, turned, scaled, shown, hidden or
## removed): its batches are redrawn at the end of the frame.
static func touch(owner_node: Node3D) -> void:
	if current == null or owner_node == null:
		return
	current.call("_touch", owner_node)


func _adopt(owner_node: Node3D) -> void:
	var at := owner_node.global_position
	var region := Vector2i(floori(at.x / REGION), floori(at.z / REGION))
	var keys: Array = []
	for child in owner_node.get_children():
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null or not mi.visible or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		if mi.mesh.resource_path != "":
			# An imported model (cottage, barracks, tower...): it has detail
			# levels (LODs) picked per instance by distance, which a batch would
			# pick once for all of them. Left as it is.
			continue
		var key := "%d:%d:%d:%d:%d" % [mi.mesh.get_instance_id(),
			mi.material_override.get_instance_id() if mi.material_override else 0, mi.cast_shadow, region.x, region.y]
		if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED:
			continue  # there is no double-sided shadows-only setting: left as it is
		if not _groups.has(key):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mi.mesh
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Static%d" % _groups.size()
			mmi.multimesh = mm
			mmi.material_override = mi.material_override
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			add_child(mmi)
			_groups[key] = {"mmi": mmi, "items": []}
		(_groups[key]["items"] as Array).append(mi)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # the batch casts it now
		if not key in keys:
			keys.append(key)
		_dirty[key] = true
	if keys.is_empty():
		return
	# (Phase 14C: adopted again at a new level, its new meshes join its batches.)
	var all: Array = _owner_keys.get(owner_node.get_instance_id(), [])
	for k in keys:
		if not k in all:
			all.append(k)
	_owner_keys[owner_node.get_instance_id()] = all
	var touch := _touch.bind(owner_node)
	if not owner_node.visibility_changed.is_connected(touch):
		owner_node.visibility_changed.connect(touch)
		owner_node.tree_exiting.connect(touch)
	set_process(true)


func _touch(owner_node: Node3D) -> void:
	for key in _owner_keys.get(owner_node.get_instance_id(), []):
		_dirty[key] = true
	set_process(true)


func _process(_delta: float) -> void:
	for key in _dirty:
		if _groups.has(key):
			_redraw(key)
	_dirty.clear()
	set_process(false)


func _redraw(key: String) -> void:
	var group: Dictionary = _groups[key]
	var items: Array = group["items"]
	var keep: Array = []
	var shown: Array[Transform3D] = []
	for mi in items:
		if not is_instance_valid(mi) or (mi as Node).is_queued_for_deletion() or not (mi as Node).is_inside_tree():
			continue
		var owner_node := (mi as Node).get_parent() as Node3D
		if owner_node == null or owner_node.is_queued_for_deletion() or not owner_node.is_inside_tree():
			continue
		keep.append(mi)
		if owner_node.is_visible_in_tree():
			shown.append((mi as MeshInstance3D).global_transform)
	group["items"] = keep
	var mmi: MultiMeshInstance3D = group["mmi"]
	if keep.is_empty():
		# No building uses this mesh here any more.
		mmi.queue_free()
		_groups.erase(key)
		return
	var mm := mmi.multimesh
	mm.instance_count = shown.size()
	for i in shown.size():
		mm.set_instance_transform(i, shown[i])
	mmi.visible = not shown.is_empty()
