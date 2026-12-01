extends RefCounted
## Answers the track core's calls (scripts/track/README.md) for one of the old courses
## (course.gd), so one copy of the race code runs on both. An old course is one piece, 0,
## and `s` is course.gd's own. It goes when the old courses do.

const TrackMap := preload("res://scripts/track/track_map.gd")
const Launch := preload("res://scripts/track/launch.gd")
const State := TrackMap.State
const Frame := TrackMap.Frame
const Place := TrackMap.Place

## What an expected time is worked out from (m/s).
const USUAL_SPEED := 22.0


class Data extends RefCounted:
	var laps := 1
	var lap_time := 60.0
	var launches: Array = []
	var splits: Array = []


var data := Data.new()
var course: Node3D


func _init(old: Node3D) -> void:
	course = old
	data.lap_time = maxf(1.0, course.race_length / USUAL_SPEED)


func start(slot: int) -> State:
	var st := State.new()
	var at := grid_place(slot).origin
	st.index = course.locate(at)
	_follow(st, at)
	return st


func grid_place(slot: int) -> Transform3D:
	return course.grid_transform(slot)


func advance(st: State, position: Vector3, _velocity: Vector3, _delta: float) -> int:
	_follow(st, position)
	var did := 0
	if not st.finished:
		if st.lap == 0 and st.s >= course.start_s:
			st.lap = 1
		while st.gate + 1 < course.checkpoints.size() and st.s >= float(course.checkpoints[st.gate + 1]):
			st.gate += 1
			did |= TrackMap.GATE
		if st.s >= course.finish_s:
			st.finished = true
			did |= TrackMap.FINISH
	return did


func where(position: Vector3, hint: State = null, _velocity := Vector3.ZERO, out: State = null) -> State:
	if out == null:
		out = State.new()
	out.index = course.locate(position, -1 if hint == null else hint.index)
	_follow(out, position)
	return out


func _follow(st: State, position: Vector3) -> void:
	var found: Dictionary = course.where(position, st.index)
	st.piece = 0
	st.index = int(found["index"])
	st.s = float(found["s"])
	st.lat = float(found["lat"])
	var high := float(found["height"])
	st.height = high - course.profile(st.lat, course.flatness[st.index]) - 0.7 + Launch.BODY
	var limit: float = course.half_width + course.LIP_WIDTH + course.RIM_WIDTH + 1.5
	st.off = absf(st.lat) > limit or high < -6.0 or high > 40.0 or position.y < course.SEA_LEVEL + 0.5


func progress(st: State) -> float:
	return 1.0 if st.finished else (st.s - course.start_s) / maxf(1.0, course.race_length)


func frame(_piece: int, s: float, out: Frame) -> Frame:
	var i: int = course.index_at(s)
	out.forward = course.tangents[i]
	out.up = course.ups[i]
	out.right = course.rights[i]
	out.bend = course.curvature[i]
	out.left_width = course.half_width
	out.right_width = course.half_width
	out.walkable = course.walkable(i)
	return out


func normal(_piece: int, s: float, lat: float) -> Vector3:
	return course.normal_at(s, lat)


func surface_point(_piece: int, s: float, lat: float, lift := 0.0) -> Vector3:
	return course.surface_point(s, lat, lift)


func limits(_piece: int, _s: float) -> Vector2:
	return Vector2(-course.half_width, course.half_width)


func gravity_side(_piece: int, _s: float, _lat: float) -> float:
	return 0.0


func best_line(_piece: int, _s: float) -> float:
	return 0.0


func obstacles_ahead(_piece: int, _s: float, _route: PackedInt32Array, _reach: float, found: Array[Vector3]) -> void:
	found.clear()


func ahead(_piece: int, s: float, _route: PackedInt32Array, metres: float, out: State) -> State:
	out.piece = 0
	out.s = s + metres
	out.index = course.index_at(out.s)
	return out


func gap(a: State, b: State, reach := 80.0) -> float:
	var metres := b.s - a.s
	return metres if absf(metres) <= reach else INF


func next_split(_st: State, _reach := 120.0) -> Vector2:
	return Vector2(-1, 0)


func next_launch(_st: State, _reach := 120.0) -> Vector2:
	return Vector2(-1, 0)


func next_step_up(st: State, reach: float) -> float:
	return course.step_up_ahead(st.s, reach)


func platform_gap(st: State) -> float:
	return course.platform_edge - st.s


func wave_at(_piece: int, s: float, past := 0.0) -> bool:
	return not course.waves_at(s, past).is_empty()


func wave_shape(_piece: int, s: float) -> Vector3:
	return course.wave_shape(s)


## Puts a racer back where it left, nearer the middle.
func safe_place(st: State, _further := false, out: Place = null) -> Place:
	if out == null:
		out = Place.new()
	st.s = clampf(st.s, course.grid_s, course.finish_s + 20.0)
	st.index = course.index_at(st.s)
	st.lat = clampf(st.lat, -course.half_width * 0.5, course.half_width * 0.5)
	st.off = false
	out.standing = course.walkable(st.index)
	out.speed = 0.0 if out.standing else 9.0
	out.transform = Transform3D(Basis.looking_at(course.forward_at(st.s), Vector3.UP), course.surface_point(st.s, st.lat, 1.0))
	return out
