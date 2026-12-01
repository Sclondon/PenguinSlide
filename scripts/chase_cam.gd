extends Camera3D
## The race camera: low and close behind a penguin, looking down into the course.
##
## It hangs off the direction the penguin is travelling (blended with the direction the
## track runs, so a spin-out or a wall bounce doesn't whip it round), tilted with the slope.
## A ray from the penguin to the camera pulls it in when the mountain is in the way, and a
## second one under the camera keeps it off the ice. It widens and drops back a little with
## speed. An upright screen looks further down, so the course fills it and not the sky.
## `orbit` circles the penguin instead (after the finish).

const LAYER_WORLD := 1

@export var distance: float = 5.0
@export var height: float = 1.75
## Extra distance at full speed.
@export var fast_distance: float = 1.2
@export var look_ahead: float = 7.0
@export var turn_speed: float = 5.5
@export var base_fov: float = 66.0
@export var fast_fov: float = 92.0
@export var full_speed: float = 42.0
@export var surge_fov: float = 7.0
## Extra for an upright screen, whose view is narrow.
@export var portrait_fov: float = 8.0
## How far below the line of the track it looks (degrees), on a wide and an upright screen.
@export var tilt_deg: float = 4.0
@export var portrait_tilt_deg: float = 18.0
## Never closer to the ice than this.
@export var clearance: float = 0.8
## Behind the menus.
@export var demo_distance: float = 13.0
@export var demo_height: float = 5.5

var target: Node3D
var orbit := false
var demo := false

var _dir := Vector3.FORWARD
var _dist := 5.0
var _lift := 0.0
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
	var pivot := at + Vector3.UP * 0.8
	if orbit:
		_angle += delta * 0.35
		var out := Vector3(sin(_angle), 0.0, cos(_angle))
		global_position = _clear(pivot, pivot + out * 6.0 + Vector3.UP * 2.4, delta)
		look_at(pivot, Vector3.UP)
		fov = lerpf(fov, base_fov, clampf(delta * 3.0, 0.0, 1.0))
		_fresh = true
		return

	var v: Vector3 = target.velocity()
	var speed := v.length()
	var along: Vector3 = target.track_forward
	var want := along
	if speed > 5.0:
		want = (v / speed).lerp(along, 0.5).normalized()
	var fast := clampf(speed / full_speed, 0.0, 1.0)
	var reach := demo_distance if demo else distance + fast_distance * fast
	if _fresh:
		_dir = want
		_dist = reach + height
		_lift = 0.0
	_dir = _dir.lerp(want, 1.0 - exp(-turn_speed * delta)).normalized()

	var flat := Vector3(_dir.x, 0.0, _dir.z)
	flat = flat.normalized() if flat.length() > 0.01 else Vector3.FORWARD
	var pitch := asin(clampf(_dir.y, -1.0, 1.0)) * 0.9
	var forward := flat * cos(pitch) + Vector3.UP * sin(pitch)
	var up := Vector3.UP.slide(forward).normalized()
	var spot := _clear(pivot, pivot - forward * reach + up * (demo_height if demo else height), delta)
	global_position = _off_the_ice(spot, delta)
	look_at(pivot + forward * look_ahead, Vector3.UP)
	var view := get_viewport().get_visible_rect().size
	var upright := view.y > view.x
	if not demo:
		rotate_object_local(Vector3.RIGHT, -deg_to_rad(portrait_tilt_deg if upright else tilt_deg))
	var wide := lerpf(base_fov, fast_fov, fast) + surge_fov * maxf(target.surge, 1.0 if target.boosting > 0.0 else 0.0)
	if upright:
		wide += portrait_fov
	fov = wide if _fresh else lerpf(fov, wide, clampf(delta * 4.0, 0.0, 1.0))
	_fresh = false


## Where the camera can sit between `pivot` and `wanted` without the hill in the way.
func _clear(pivot: Vector3, wanted: Vector3, delta: float) -> Vector3:
	var boom := wanted - pivot
	var full := boom.length()
	var allowed := full
	var hit := _ray(pivot, wanted + boom.normalized() * 0.4)
	if not hit.is_empty():
		allowed = clampf(pivot.distance_to(hit.position) - 0.5, 1.5, full)
	_dist = allowed if allowed < _dist else move_toward(_dist, allowed, 10.0 * delta)
	_dist = minf(_dist, full)
	return pivot + boom.normalized() * _dist


## Raised at once when it is too near (or under) the surface, let down gently.
func _off_the_ice(spot: Vector3, delta: float) -> Vector3:
	var need := 0.0
	var hit := _ray(spot + Vector3.UP * 3.0, spot - Vector3.UP * clearance)
	if not hit.is_empty():
		need = clampf((hit.position as Vector3).y + clearance - spot.y, 0.0, 3.0 + clearance)
	_lift = need if need > _lift else lerpf(_lift, need, clampf(delta * 5.0, 0.0, 1.0))
	return spot + Vector3.UP * _lift


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var params := PhysicsRayQueryParameters3D.create(from, to)
	params.collision_mask = LAYER_WORLD
	return get_world_3d().direct_space_state.intersect_ray(params)
