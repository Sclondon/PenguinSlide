extends Node3D
## What one racer on the new tracks knows about the hills, in the words penguin.gd and the
## camera use for a course: distances count along the racer's own way, on past the end of
## its piece. race.gd makes one for each racer and keeps `at` up to date. (On an old course
## they ask course.gd itself.)

const TrackMap := preload("res://scripts/track/track_map.gd")

var map: RefCounted
var at: TrackMap.State

var _spot := TrackMap.State.new()


## Is `s` on a row of hills, or within `past` metres after one? Empty if not.
func waves_at(s: float, past := 0.0) -> Dictionary:
	_find(s)
	if not map.wave_at(_spot.piece, _spot.s, past):
		return {}
	# (only exact while it's on the hills themselves)
	return {"from": s - _spot.s, "to": s - _spot.s + map.data.pieces[_spot.piece].length}


func wave_shape(s: float) -> Vector3:
	_find(s)
	return map.wave_shape(_spot.piece, _spot.s)


func wave_height(s: float) -> float:
	return wave_shape(s).x


func normal_at(s: float, lat: float) -> Vector3:
	_find(s)
	return map.normal(_spot.piece, _spot.s, lat)


## [number, metres to its edge] of the next small jump, or [-1, 0]. An old course has no such
## call: there, letting go always jumps.
func next_jump() -> Vector2:
	return map.next_jump(at)


func _find(s: float) -> void:
	if s >= 0.0 and s <= map.data.pieces[at.piece].length:
		_spot.piece = at.piece
		_spot.s = s
	else:
		map.ahead(at.piece, at.s, at.route, s - at.s, _spot)
