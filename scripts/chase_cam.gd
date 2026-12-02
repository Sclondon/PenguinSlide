extends Camera3D
## The race camera: low and close behind a penguin, looking down into the course.
##
## It hangs off the direction the penguin is travelling (blended with the direction the
## track runs, so a spin-out or a wall bounce doesn't whip it round), tilted with the slope.
## A ray from the penguin to the camera pulls it in when the mountain is in the way, and a
## second one under the camera keeps it off the ice. It widens and drops back a little with
## speed. On foot it only follows the way the track runs, never the way the penguin walks:
## the stick is read through the camera, so following it would feed back into the steering.
## It eases between the two. An upright screen looks further down, so the course fills it and not the sky.
## A rival behind you that comes near the camera, or between it and you, is hidden; nothing
## level with you or ahead ever is. Of names that overlap, only the nearest shows.
## On a launch it keeps fairly level, whatever the arc does, so the landing can be seen.
## `orbit` circles the penguin instead (after the finish).

const LAYER_WORLD := 1

@export var distance: float = 5.0
@export var height: float = 1.75
## On hills it only rises and falls this share of what they do, and looks this much further
## ahead (metres), to show the next dip and where it will come down.
@export var wave_follow: float = 0.45
@export var wave_look: float = 5.0
## On foot: closer and lower, so the start platform's edge and the drop can be seen.
@export var foot_distance: float = 4.4
@export var foot_height: float = 1.5
## How long it takes to ease between on foot and sliding (seconds), and the fastest it
## turns on foot (degrees a second).
@export var foot_ease: float = 0.9
@export var foot_turn_deg: float = 60.0
## The most it looks up and down on a launch (degrees).
@export var arc_up_deg: float = 12.0
@export var arc_down_deg: float = 38.0
## Extra distance at full speed, and extra pullback while boosting.
@export var fast_distance: float = 1.2
@export var boost_distance: float = 0.75
@export var look_ahead: float = 7.0
@export var turn_speed: float = 5.5
@export var base_fov: float = 62.0
@export var fast_fov: float = 95.0
@export var full_speed: float = 44.0
## Non-linear speed curve (> 1 keeps slow speeds calm and opens up dramatically at high speed).
@export var fov_curve: float = 1.4
## Extra FOV when belly-sliding fast, boosting / on the shark, surging, or accelerating hard.
@export var belly_fov: float = 4.5
@export var boost_fov: float = 13.0
@export var surge_fov: float = 7.5
@export var accel_fov: float = 4.5
## FOV snaps wide fast on speed bursts and relaxes smoothly when slowing down.
@export var fov_in_speed: float = 9.0
@export var fov_out_speed: float = 3.8
@export var max_fov: float = 112.0
## Extra for an upright screen, whose view is narrow.
@export var portrait_fov: float = 8.0
## How far below the line of the track it looks (degrees), on a wide and an upright screen.
@export var tilt_deg: float = 4.0
@export var portrait_tilt_deg: float = 18.0
## Never closer to the ice than this.
@export var clearance: float = 0.8
## A rival at least this far behind you (metres along the track) is hidden when it is this
## near the camera, or this near the line from the camera to you. Once hidden it stays so
## until it is `hide_margin` clear, so it doesn't flicker.
@export var hide_behind: float = 0.9
@export var hide_near: float = 3.6
@export var hide_line: float = 1.2
@export var hide_margin: float = 0.5
## How much of the screen a name takes up, for spotting overlaps.
@export var tag_size: Vector2 = Vector2(110, 30)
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
## 0 sliding, 1 on foot.
var _foot := 0.0
var _wave_rise := 0.0
var _wave_in := 0.0
var _last_speed := 0.0
var _accel_kick := 0.0
var _boost_reach := 0.0
var _cam_up := Vector3.UP
var _intro_pts: Array[Vector3] = []
var _intro_look: Array[Vector3] = []
var _intro_time := 0.0
var _intro_dur := 0.0
var _fresh := true


func start_intro(points: Array[Vector3], looks: Array[Vector3], duration := 3.2) -> void:
	_intro_pts = points
	_intro_look = looks
	_intro_time = 0.0
	_intro_dur = duration if points.size() >= 2 else 0.0


func skip_intro() -> void:
	_intro_dur = 0.0
	_intro_pts.clear()
	_intro_look.clear()


func intro_active() -> bool:
	return _intro_dur > 0.0 and _intro_time < _intro_dur


## Smooth Catmull-Rom cubic spline evaluation across control points (zero corner snapping).
static func _catmull(pts: Array[Vector3], u: float) -> Vector3:
	var n := pts.size()
	if n == 0:
		return Vector3.ZERO
	if n == 1:
		return pts[0]
	var segs := n - 1
	var f := clampf(u, 0.0, 1.0) * float(segs)
	var i := mini(int(f), segs - 1)
	var t := f - float(i)
	var p0 := pts[maxi(0, i - 1)]
	var p1 := pts[i]
	var p2 := pts[mini(n - 1, i + 1)]
	var p3 := pts[mini(n - 1, i + 2)]
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func follow(node: Node3D, circle := false) -> void:
	target = node
	orbit = circle
	_fresh = true


func _process(delta: float) -> void:
	if _intro_dur > 0.0 and _intro_pts.size() >= 2 and not demo:
		_intro_time += delta
		var u := clampf(_intro_time / _intro_dur, 0.0, 1.0)
		# Smooth cinematic S-curve with gentle ease-out descent onto the starting line.
		var eased_u := smoothstep(0.0, 1.0, u)
		eased_u = lerpf(eased_u, 1.0 - pow(1.0 - u, 2.4), 0.35)
		var p_pos := _catmull(_intro_pts, eased_u)
		var p_look := _catmull(_intro_look, eased_u)
		global_position = p_pos
		if p_pos.distance_squared_to(p_look) > 0.01:
			look_at(p_look, Vector3.UP)
		fov = lerpf(base_fov + 6.0, base_fov, smoothstep(0.0, 1.0, u))
		if u >= 1.0:
			skip_intro()
			_fresh = true
		return
	if target == null or not is_instance_valid(target):
		return
	var at: Vector3 = target.get_global_transform_interpolated().origin
	var pivot := at + Vector3.UP * 0.8
	var look := look_ahead
	if target.course != null and not orbit and not demo:
		# (a crest is 0, so this comes in and goes out smoothly at the ends)
		var section: Dictionary = target.course.waves_at(target.track_s)
		var inside := 0.0
		if not section.is_empty():
			inside = clampf(minf(target.track_s - float(section["from"]), float(section["to"]) - target.track_s) / 12.0, 0.0, 1.0)
			_wave_rise = lerpf(_wave_rise, -target.course.wave_height(target.track_s) * (1.0 - wave_follow), 1.0 - exp(-10.0 * delta))
		else:
			_wave_rise = lerpf(_wave_rise, 0.0, 1.0 - exp(-6.0 * delta))
		_wave_in = move_toward(_wave_in, inside, delta * 1.5)
		look += wave_look * _wave_in
	var lifted := Vector3.UP * _wave_rise
	if orbit:
		_angle += delta * 0.35
		var out := Vector3(sin(_angle), 0.0, cos(_angle))
		global_position = _clear(pivot, pivot + out * 6.0 + Vector3.UP * 2.4, delta)
		look_at(pivot, Vector3.UP)
		fov = lerpf(fov, base_fov, clampf(delta * 3.0, 0.0, 1.0))
		_fresh = true
		_tidy_rivals(pivot)
		return

	var v: Vector3 = target.velocity()
	var speed := v.length()
	var along: Vector3 = target.track_forward
	var foot_now: float = 1.0 if target.on_foot else 0.0
	_foot = foot_now if _fresh else move_toward(_foot, foot_now, delta / maxf(0.01, foot_ease))
	var eased := smoothstep(0.0, 1.0, _foot)
	var want := along
	if speed > 5.0:
		want = (v / speed).lerp(along, lerpf(0.5, 1.0, eased)).normalized()
	var fast := clampf(speed / full_speed, 0.0, 1.0)
	var boosting_now := 1.0 if (target.boosting > 0.0 or target.riding) else 0.0
	if _fresh:
		_last_speed = speed
		_accel_kick = 0.0
		_boost_reach = boosting_now
	else:
		var accel := maxf(0.0, (speed - _last_speed) / maxf(delta, 0.001))
		_last_speed = speed
		var want_kick := clampf((accel - 3.0) / 16.0, 0.0, 1.0) if not target.on_foot else 0.0
		var kick_rate := 10.0 if want_kick > _accel_kick else 4.0
		_accel_kick = lerpf(_accel_kick, want_kick, 1.0 - exp(-kick_rate * delta))
		var reach_rate := 8.0 if boosting_now > _boost_reach else 3.5
		_boost_reach = lerpf(_boost_reach, boosting_now, 1.0 - exp(-reach_rate * delta))
	var reach := demo_distance if demo else lerpf(distance + fast_distance * fast + boost_distance * _boost_reach, foot_distance, eased)
	# close enough to see a penguin that has been shrunk
	if not demo:
		reach *= lerpf(0.72, 1.0, clampf((target.size - 0.5) * 2.0, 0.0, 1.0))
	if target.arc:
		var level := Vector3(v.x, 0.0, v.z).normalized()
		var lean := clampf(asin(clampf(v.y / maxf(speed, 0.1), -1.0, 1.0)), -deg_to_rad(arc_down_deg), deg_to_rad(arc_up_deg))
		want = level * cos(lean) + Vector3.UP * sin(lean)
	if _fresh:
		_dir = want
		_dist = reach + height
		_lift = 0.0
	var turned := _dir.lerp(want, 1.0 - exp(-turn_speed * delta)).normalized()
	if target.on_foot:
		var by := _dir.angle_to(turned)
		var most := deg_to_rad(foot_turn_deg) * delta
		if by > most:
			turned = _dir.slerp(turned, most / by).normalized()
	_dir = turned

	var want_up: Vector3 = target.tunnel_up if (not demo and target.in_tunnel) else Vector3.UP
	_cam_up = want_up if _fresh else _cam_up.lerp(want_up, 1.0 - exp(-8.0 * delta)).normalized()
	if _cam_up.length_squared() < 0.01:
		_cam_up = Vector3.UP
	var flat := Vector3(_dir.x, 0.0, _dir.z)
	flat = flat.normalized() if flat.length() > 0.01 else Vector3.FORWARD
	var pitch := asin(clampf(_dir.y, -1.0, 1.0)) * 0.9
	var forward := flat * cos(pitch) + Vector3.UP * sin(pitch)
	var up := _cam_up.slide(forward).normalized()
	if up.length_squared() < 0.01:
		up = Vector3.UP.slide(forward).normalized()
	pivot += lifted
	var spot := _clear(pivot, pivot - forward * reach + up * (demo_height if demo else lerpf(height, foot_height, eased)), delta)
	global_position = spot if (not demo and target.in_tunnel) else _off_the_ice(spot, delta)
	look_at(pivot + forward * look, up)
	var view := get_viewport().get_visible_rect().size
	var upright := view.y > view.x
	if not demo:
		rotate_object_local(Vector3.RIGHT, -deg_to_rad(portrait_tilt_deg if upright else tilt_deg))
	var fast_curve := pow(fast, fov_curve)
	var belly_share := smoothstep(12.0, 26.0, speed) if (not target.on_butt and not target.on_foot) else 0.0
	var wide: float = lerpf(base_fov, fast_fov, fast_curve) \
			+ belly_fov * belly_share \
			+ boost_fov * boosting_now \
			+ surge_fov * float(target.surge) * (1.0 - 0.5 * boosting_now) \
			+ accel_fov * _accel_kick
	wide = minf(wide, max_fov)
	if upright:
		wide = minf(wide + portrait_fov, 118.0)
	var fov_rate := fov_in_speed if wide > fov else fov_out_speed
	fov = wide if _fresh else lerpf(fov, wide, 1.0 - exp(-fov_rate * delta))
	_fresh = false
	_tidy_rivals(pivot)


func _tidy_rivals(pivot: Vector3) -> void:
	var eye := global_position
	var sight := (pivot - eye).normalized()
	var seen: Array = []
	for rival: Node3D in get_tree().get_nodes_in_group(&"penguin"):
		var at: Vector3 = rival.get_global_transform_interpolated().origin
		var hide := false
		if rival != target and not orbit and not demo:
			var slack: float = hide_margin if rival.look.in_the_way() else 0.0
			var out := at - eye
			var along := out.dot(sight)
			var behind: bool = (target.global_position - rival.global_position).dot(target.track_forward) > hide_behind - slack * 0.5
			var across := (out - sight * along).length()
			hide = behind and (out.length() < hide_near + slack or (along > 0.0 and across < hide_line + slack))
		rival.look.set_in_the_way(hide)
		rival.look.show_tag(false)
		if not hide and rival != target and not is_position_behind(at):
			seen.append([eye.distance_squared_to(at), rival])
	seen.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var taken: Array = []
	for entry: Array in seen:
		var rect := Rect2(unproject_position(entry[1].look.tag_position()) - tag_size * 0.5, tag_size)
		if not taken.any(func(other: Rect2) -> bool: return other.intersects(rect)):
			taken.append(rect)
			entry[1].look.show_tag(true)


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
