extends Camera3D
## The race camera: behind and above a penguin, looking down the track.
##
## It hangs off the direction the penguin is travelling (blended with the direction the
## track runs, so a spin-out or a wall bounce doesn't whip it round), tilted with the slope
## so a steep drop doesn't put the hill between camera and penguin. A ray from the penguin
## to the camera pulls it in when the mountain is in the way: in at once, back out gently.
## The view widens with speed. `orbit` circles the penguin instead (results, title).

const LAYER_WORLD := 1

@export var distance: float = 7.2
@export var height: float = 2.3
@export var look_ahead: float = 7.0
@export var turn_speed: float = 4.5
@export var base_fov: float = 68.0
@export var fast_fov: float = 94.0

var target: Node3D
var orbit := false
## Extra sideways look from the right stick or a drag, in radians; springs back.
var peek := 0.0

var _dir := Vector3.FORWARD
var _dist := 7.2
var _angle := 0.0
var _fresh := true


func follow(node: Node3D, circle := false) -> void:
	target = node
	orbit = circle
	_fresh = true


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var at: Vector3 = target.get_global_transform_interpolated().origin
	var pivot := at + Vector3.UP * 0.9
	if orbit:
		_angle += delta * 0.35
		var out := Vector3(sin(_angle), 0.0, cos(_angle))
		global_position = _clear(pivot, pivot + out * 7.5 + Vector3.UP * 3.0, delta)
		look_at(pivot, Vector3.UP)
		fov = lerpf(fov, base_fov, clampf(delta * 3.0, 0.0, 1.0))
		_fresh = true
		return

	var v: Vector3 = target.velocity()
	var speed := v.length()
	var along: Vector3 = target.track_forward
	var want := along
	if speed > 5.0:
		want = (v / speed).lerp(along, 0.45).normalized()
	if _fresh:
		_dir = want
		_dist = distance
		_fresh = false
	_dir = _dir.lerp(want, 1.0 - exp(-turn_speed * delta)).normalized()
	var stick := Input.get_axis("look_left", "look_right")
	peek = lerpf(peek, stick * 1.2, clampf(delta * 6.0, 0.0, 1.0))

	var flat := Vector3(_dir.x, 0.0, _dir.z)
	if flat.length() < 0.01:
		flat = Vector3.FORWARD
	flat = flat.normalized().rotated(Vector3.UP, -peek)
	var pitch := asin(clampf(_dir.y, -1.0, 1.0)) * 0.75
	var back := -(flat * cos(pitch) + Vector3.UP * sin(pitch))
	var up := Vector3.UP.slide(back).normalized()
	var boom := (back * distance + up * height)
	global_position = _clear(pivot, pivot + boom, delta)
	look_at(pivot + (flat * cos(pitch) + Vector3.UP * sin(pitch)) * look_ahead, Vector3.UP)
	var boost: float = 8.0 if target.boosting > 0.0 else 0.0
	fov = lerpf(fov, lerpf(base_fov, fast_fov, clampf(speed / 55.0, 0.0, 1.0)) + boost, clampf(delta * 4.0, 0.0, 1.0))


## Where the camera can actually sit between `pivot` and `wanted` without being in the hill.
func _clear(pivot: Vector3, wanted: Vector3, delta: float) -> Vector3:
	var boom := wanted - pivot
	var full := boom.length()
	var allowed := full
	var params := PhysicsRayQueryParameters3D.create(pivot, wanted + boom.normalized() * 0.4)
	params.collision_mask = LAYER_WORLD
	var hit := get_world_3d().direct_space_state.intersect_ray(params)
	if not hit.is_empty():
		allowed = clampf(pivot.distance_to(hit.position) - 0.5, 1.5, full)
	_dist = allowed if allowed < _dist else move_toward(_dist, allowed, 10.0 * delta)
	_dist = minf(_dist, full)
	return pivot + boom.normalized() * _dist
