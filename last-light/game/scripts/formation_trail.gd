## Phase 10A (GRAPHICS_PHASE_10A_SOLDIER_FORMATIONS.md): the path the leader
## (you) walked, kept as a short trail of points. An army following you is laid
## out along it rather than straight behind where you face: a column snakes
## after you round trees and through gaps (ground you have just crossed, so
## ground that can be walked), a line wheels gradually when you turn, and
## turning on the spot doesn't swing the whole army round you.
##
## One trail for the army, updated once a frame (a point every few pixels you
## move); each soldier samples it by distance, a binary search.
extends RefCounted

## A new point every this many game pixels walked.
const STEP := 6.0
## Kept for this far back (the deepest formations of a hundred fit).
const LENGTH := 900.0
## A jump of more than this (a boat, a horse, a reload) starts a new trail.
const JUMP := 120.0

## Newest first. `_dist[i]` is how far along the trail point i is from the leader.
var _points := PackedVector2Array()
var _dist := PackedFloat32Array()
## The leader's facing when the trail is too short to say (just started).
var _facing := Vector2.DOWN
var _last := Vector2.ZERO


## Where the leader is now. Call once a frame.
func record(leader: Vector2, facing: Vector2) -> void:
	# The way the leader last walked (turning on the spot changes nothing).
	if facing.length() > 0.1 and (_points.is_empty() or leader.distance_to(_last) > 0.2):
		_facing = facing.normalized()
	_last = leader
	if _points.is_empty() or leader.distance_to(_points[0]) > JUMP:
		_points = PackedVector2Array([leader])
		_dist = PackedFloat32Array([0.0])
		return
	# Point 0 is always the leader; behind it, a crumb every STEP pixels.
	if _points.size() == 1:
		if leader.distance_to(_points[0]) > 0.01:
			_points.insert(0, leader)
	elif _points[0].distance_to(_points[1]) >= STEP:
		_points.insert(0, leader)   # (the old head stays behind as a crumb)
	else:
		_points[0] = leader
	# Distances along, from the leader back; drop what's past LENGTH.
	_dist.resize(_points.size())
	_dist[0] = 0.0
	var keep := _points.size()
	for i in range(1, _points.size()):
		_dist[i] = _dist[i - 1] + _points[i].distance_to(_points[i - 1])
		if _dist[i] > LENGTH:
			keep = i + 1
			break
	if keep < _points.size():
		_points.resize(keep)
		_dist.resize(keep)


func clear() -> void:
	_points = PackedVector2Array()
	_dist = PackedFloat32Array()


## How long the trail is (game pixels).
func length() -> float:
	return _dist[_dist.size() - 1] if not _dist.is_empty() else 0.0


## The point `d` pixels back along the trail, and the way "back" there (a unit
## vector pointing away from the leader). Past the trail's end, it carries on
## straight from its last stretch.
func sample(d: float) -> Array:
	var n := _points.size()
	if n == 0:
		return [Vector2.ZERO, -_facing]
	if n == 1:
		return [_points[0] - _facing * d, -_facing]
	if d >= _dist[n - 1]:
		var back := (_points[n - 1] - _points[n - 2]).normalized()
		if back.length() < 0.5:
			back = -_facing
		return [_points[n - 1] + back * (d - _dist[n - 1]), back]
	# Binary search for the stretch holding d.
	var lo := 0
	var hi := n - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if _dist[mid] <= d:
			lo = mid
		else:
			hi = mid
	var span := maxf(_dist[hi] - _dist[lo], 0.001)
	var at := _points[lo].lerp(_points[hi], (d - _dist[lo]) / span)
	# The way back, smoothed over a few stretches either side (no kinks at corners).
	var a := maxi(lo - 2, 0)
	var b := mini(hi + 2, n - 1)
	var back := (_points[b] - _points[a]).normalized()
	if back.length() < 0.5:
		back = -_facing
	return [at, back]
