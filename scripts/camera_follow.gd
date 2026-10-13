extends Camera3D
## Chase camera with player control and obstruction avoidance.
##
## Runs top_level so it ignores the (non-rotating) parent body and is driven entirely here.
## Yaw/pitch come from the mouse or the right stick; when the player stops steering it, the
## camera eases back behind the direction of travel, so the old hands-off chase feel returns
## on its own.
##
## Two things keep it out of the ground. The boom is placed rigidly off a *smoothed pivot*
## rather than lerping the camera position itself, so the camera can never lag through a
## surface while catching up. And a ray from the penguin out to the boom tip pulls the
## camera in whenever the hillside is in the way — which is what used to put it underground
## on steep slopes, where the boom pointed straight into the hill behind you.

@export_group("Follow")
## Boom length behind the penguin at neutral pitch.
@export var distance: float = 6.5
## Boom height above the penguin at neutral pitch. Together with distance this sets the
## resting pitch, so the default framing matches the old fixed chase camera.
@export var height: float = 3.2
## How far above the penguin's origin the camera aims.
@export var look_height: float = 0.8
## How quickly the camera's pivot catches up to the penguin.
@export var follow_lerp: float = 6.0

@export_group("Look")
@export var mouse_sensitivity: float = 0.0032
@export var stick_sensitivity: float = 2.6
## Lowest the boom can swing (negative = below the penguin, looking up at it).
@export var min_pitch_deg: float = -25.0
## Highest the boom can swing (looking down on the penguin from above).
@export var max_pitch_deg: float = 70.0
## Grab the mouse on start. Esc releases it, clicking the window grabs it again.
@export var capture_mouse: bool = true

@export_group("Auto-follow")
## Turn off to keep full manual control of the yaw.
@export var auto_follow: bool = true
## Seconds of no look input before the camera starts drifting back behind the penguin.
@export var auto_follow_delay: float = 1.5
## Approach rate toward the travel direction. This shapes the ease; the degrees/sec cap below
## is what actually bounds it.
@export var rotate_lerp: float = 2.5
## Auto-follow ignores anything slower than this. Walking tops out at the penguin's
## walk_speed, so keeping this above that is the single biggest part of not whipping.
@export var auto_follow_min_speed: float = 9.0
## Hard ceiling on how fast auto-follow may swing the view. Nothing — not a 180, not a wall
## bounce — turns the camera faster than this.
@export var auto_follow_max_deg_per_sec: float = 60.0
## Auto-follow does nothing until the view is off by more than this, so it stops micro-
## correcting against physics-solver noise while you hold a straight line.
@export var auto_follow_deadzone_deg: float = 12.0
## Seconds for auto-follow to fade from nothing to full authority when it takes over (and to
## fade back out). Kills the lurch on the frame it engages.
@export var auto_follow_ramp: float = 0.6
## Low-pass on the travel direction before the camera chases it: linear_velocity is rewritten
## every physics step and nudged by the solver, so its raw heading jitters.
@export var travel_smooth: float = 3.0
## Let auto-follow run while the penguin is steering FROM the camera (walking, or air control).
## Leave this off — that path is a feedback loop, not a camera behaviour.
@export var auto_follow_while_steering: bool = false

@export_group("Obstruction")
## Keep the camera at least this far off whatever the boom hits.
@export var collision_margin: float = 0.35
## Never pull closer to the penguin than this.
@export var min_distance: float = 1.2
## How fast the boom extends again once it's clear. Pulling IN is instant, so the camera
## never spends a frame inside a surface.
@export var recover_speed: float = 8.0

var _target: RigidBody3D
## Duck-typed handle on the penguin's is_camera_steering(). Bound as a Callable rather than
## calling through a typed reference, because typing _target as the penguin's script class
## would need a global class_name — and that only resolves once the EDITOR has scanned the
## project, so headless runs would fail to parse.
var _steer_check: Callable = Callable()
var _yaw: float = 0.0
var _pitch: float = 0.0
var _boom: float = 7.0
var _dist: float = 7.0
var _pivot: Vector3 = Vector3.ZERO
var _look_idle: float = 0.0
var _auto_weight: float = 0.0          # 0..1 ease-in of auto-follow authority
var _travel_dir: Vector3 = Vector3.FORWARD  # smoothed heading the camera chases

func _ready() -> void:
	top_level = true
	_target = get_parent() as RigidBody3D
	# Every penguin carries a Camera3D from the shared scene — AI rivals and remote players
	# included. Only the one this machine actually drives may run, or the last camera to load
	# steals `current` and we watch the race through a rival, mouse capture and all.
	var not_ours: bool = _target != null and _target.has_method(&"is_locally_controlled") and not _target.is_locally_controlled()
	if not_ours:
		current = false
		set_process(false)
		set_physics_process(false)
		set_process_unhandled_input(false)
		return
	current = true
	if _target != null and _target.has_method(&"is_camera_steering"):
		_steer_check = Callable(_target, &"is_camera_steering")
	# Fold the distance/height pair into a boom length and a resting pitch, so pitching the
	# camera swings it along an arc instead of sliding it around.
	_boom = maxf(0.1, Vector2(distance, height).length())
	_pitch = atan2(height, maxf(0.01, distance))
	_dist = _boom
	if _target:
		var back: Vector3 = _target.global_transform.basis.z  # +z is behind a -z forward
		_yaw = atan2(back.x, back.z)
		_pivot = _target.global_position + Vector3.UP * look_height
		_travel_dir = -_target.global_transform.basis.z
	if capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		# Mouse right turns the view right, which swings the boom the other way around us.
		_yaw -= mm.relative.x * mouse_sensitivity
		_pitch += mm.relative.y * mouse_sensitivity
		_clamp_pitch()
		_look_idle = 0.0
		return
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	if _target == null:
		return

	var look: Vector2 = Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if look.length() > 0.01:
		_yaw -= look.x * stick_sensitivity * delta
		_pitch += look.y * stick_sensitivity * delta
		_clamp_pitch()
		_look_idle = 0.0
	else:
		_look_idle += delta

	_auto_follow_step(delta)

	# Smooth the pivot (not the camera), then hang the boom off it rigidly.
	var pivot: Vector3 = _target.global_position + Vector3.UP * look_height
	_pivot = _pivot.lerp(pivot, clampf(delta * follow_lerp, 0.0, 1.0))

	var dir: Vector3 = _boom_dir()
	_dist = _clear_distance(_pivot, dir, delta)
	global_position = _pivot + dir * _dist
	look_at(_pivot, Vector3.UP)

## Is the penguin currently deriving its heading from the camera? False if the target doesn't
## expose the hook, which just means auto-follow behaves as it did before.
func _is_camera_steering() -> bool:
	return _steer_check.is_valid() and bool(_steer_check.call())

## Ease the view back behind the direction of travel once the player stops steering it.
##
## Four independent brakes, because any one alone still whips: a speed gate, an angular
## deadzone, an ease-in weight, and a hard degrees/sec cap. The fifth and most important
## guard is the `is_camera_steering()` test — while WALK or air control are deriving the
## penguin's heading from the camera basis, chasing the resulting velocity is a closed loop.
func _auto_follow_step(delta: float) -> void:
	var flat: Vector3 = Vector3(_target.linear_velocity.x, 0.0, _target.linear_velocity.z)
	var speed: float = flat.length()
	var blocked: bool = not auto_follow \
			or _look_idle < auto_follow_delay \
			or speed < auto_follow_min_speed \
			or (not auto_follow_while_steering and _is_camera_steering())

	var ramp: float = 1.0 / maxf(0.05, auto_follow_ramp)
	if blocked:
		_auto_weight = maxf(0.0, _auto_weight - delta * ramp)
		return
	_auto_weight = minf(1.0, _auto_weight + delta * ramp)

	# Smooth the direction rather than the yaw: filtering the vector avoids taking atan2 of a
	# jittering near-zero heading, and keeps the filter frame-rate independent.
	_travel_dir = _travel_dir.lerp(flat / speed, clampf(delta * travel_smooth, 0.0, 1.0))
	if _travel_dir.length() < 0.001:
		return
	_travel_dir = _travel_dir.normalized()

	# Boom sits behind the penguin, so the target yaw looks back down the travel direction.
	var target_yaw: float = atan2(-_travel_dir.x, -_travel_dir.z)
	var err: float = angle_difference(_yaw, target_yaw)  # signed, shortest way round
	var dead: float = deg_to_rad(auto_follow_deadzone_deg)
	if absf(err) <= dead:
		return

	# Subtract the deadzone instead of clamping to it, so correction eases in from zero at the
	# boundary rather than snapping to full strength the moment you cross it.
	var corr: float = (absf(err) - dead) * signf(err)
	var step: float = corr * clampf(delta * rotate_lerp, 0.0, 1.0) * _auto_weight
	var cap: float = deg_to_rad(auto_follow_max_deg_per_sec) * delta * _auto_weight
	_yaw += clampf(step, -cap, cap)

## Unit vector from the penguin out to the camera, from the current yaw/pitch.
func _boom_dir() -> Vector3:
	var cp: float = cos(_pitch)
	return Vector3(sin(_yaw) * cp, sin(_pitch), cos(_yaw) * cp)

## How far the boom can extend before it hits the world. Pulls in immediately and eases
## back out, so a brush past terrain doesn't snap the camera.
func _clear_distance(pivot: Vector3, dir: Vector3, delta: float) -> float:
	var allowed: float = _boom
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var params := PhysicsRayQueryParameters3D.create(pivot, pivot + dir * _boom)
	params.exclude = [_target.get_rid()]
	var hit: Dictionary = space.intersect_ray(params)
	if not hit.is_empty():
		allowed = clampf(pivot.distance_to(hit.position) - collision_margin, min_distance, _boom)
	if allowed < _dist:
		return allowed
	return move_toward(_dist, allowed, recover_speed * delta)

func _clamp_pitch() -> void:
	_pitch = clampf(_pitch, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))
