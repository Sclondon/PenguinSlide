extends RigidBody3D
## Penguin movement controller — physics-based (RigidBody3D on Jolt).
##
## The body is a real rigid body (momentum, slope-sliding, and wall collisions are
## engine-resolved) with rotation locked so it can't tumble. A thin control layer in
## _physics_process shapes linear_velocity each step: WALK grips the ground, SLIDE/DIVE
## let gravity carry you down slopes with low friction, AIR falls with a little control.
## We apply our own gravity (body gravity_scale = 0) for a predictable feel.

enum State { WALK, SLIDE, AIR }

@export_group("Control")
## Supplies this penguin's input each physics step. Empty means "read the local player's
## device input". An AI brain plugs in here, and a network peer will plug in the same way
## later — everything below this line is identical no matter who is driving, so AI and remote
## racers run through the exact same physics and state machine as the player.
@export var brain: Node

@export_group("Walk")
@export var walk_speed: float = 7.0
@export var walk_accel: float = 60.0
@export var walk_friction: float = 60.0
## Ground steeper than this (degrees) makes the penguin slide instead of walk.
@export var walk_max_slope_deg: float = 32.0
## Hysteresis on that threshold: an involuntary slide only stands back up once the grade is
## this many degrees BELOW walk_max_slope_deg. Without it, ground hovering right at the
## limit flips between walking and sliding every frame.
@export var walk_slope_margin_deg: float = 4.0
## How quickly the mesh turns to face the travel direction.
@export var turn_smooth: float = 12.0

@export_group("Air")
## Downward acceleration (units/s^2). Sets fall speed / weight; jump height stays independent.
@export var gravity: float = 15.0
## How high the penguin jumps (meters). The launch velocity is derived from gravity, so the
## jump reaches this height no matter what gravity is set to.
@export var jump_height: float = 2.5
## How fast airborne steering redirects your existing momentum (it never adds speed → no flying).
@export var air_control: float = 10.0
## Grace window (sec) to still jump just after leaving the ground.
@export var coyote_time: float = 0.12

@export_group("Dive")
@export var dive_speed: float = 16.0
## Dive friction coefficient (mu) — much lower than ice_friction, so a dive glides far.
@export var dive_friction: float = 0.06
## A dive only ends (stand up) below this speed, and only on gentle ground.
@export var dive_stop_speed: float = 1.5
## Downward push when starting a dive while airborne.
@export var dive_down_speed: float = 6.0

@export_group("Slide")
@export var turn_rate: float = 2.8
## Steering reaches full authority at this speed and fades toward zero below it
## (so a near-stopped dive can't spin out).
@export var steer_ramp_speed: float = 6.0
## Ice friction coefficient (mu). Slide deceleration = ice_friction * gravity * cos(slope),
## so steeper slopes (less normal force) are slipperier — proper inclined-plane physics.
@export var ice_friction: float = 0.15
## Friction (mu) on packed snow — anything in the "snow" group. Much grippier than ice, so
## snow is where you slow down and steer, and ice is where you build speed.
@export var snow_friction: float = 0.55
## Dive friction (mu) on snow. Still slicker than a normal slide, but nothing like on ice.
@export var snow_dive_friction: float = 0.28
@export var max_speed: float = 42.0
@export var invert_steer: bool = false

@export_group("Slide push")
## While sliding slowly, the penguin can paddle itself along with its flippers. This is the
## push acceleration at a standstill; it fades to nothing as you approach push_max_speed.
@export var push_accel: float = 9.0
## Pushing stops helping once you're already sliding this fast — from there, gravity rules.
@export var push_max_speed: float = 6.0

@export_group("Pose")
## Forward lean (degrees) when fully prone (sliding/diving). ~90 lays the belly flat.
@export var prone_lean_deg: float = 90.0
## Head counter-rotation (degrees) so the face stays forward-ish when prone.
@export var head_counter_deg: float = 45.0
## How far to drop the mesh when prone so the belly meets the ground (visual only).
@export var prone_drop: float = 0.3

@export_group("Network")
## How fast a remotely-simulated penguin eases toward its replicated position. Purely cosmetic
## smoothing over the ~30Hz state stream — it never affects the authoritative simulation.
@export var net_smooth: float = 18.0

@export_group("Effects")
## Snow spray starts once you are moving this fast along the ground.
@export var spray_min_speed: float = 3.0
## Speed at which the spray reaches full intensity.
@export var spray_full_speed: float = 24.0
## How much weaker the spray is when walking rather than belly-sliding.
@export_range(0.0, 1.0) var spray_walk_scale: float = 0.35

@onready var mesh_pivot: Node3D = $MeshPivot
@onready var neck: Node3D = $MeshPivot/Neck
@onready var camera: Camera3D = $Camera3D
@onready var ground_cast: RayCast3D = $GroundCast
@onready var spray: CPUParticles3D = $SnowSpray

var state: int = State.WALK
var current_grade_deg: float = 0.0

var _diving: bool = false
## The player's standing/prone intent, flipped by the slide button. A slide no longer ends
## itself when you run out of speed — you stay on your belly until you toggle back up (or
## the ground gets too steep to stand on, which forces a slide regardless).
var _slide_mode: bool = false
var _coyote: float = 0.0
var _grounded: bool = false
var _ground_normal: Vector3 = Vector3.UP
## True when the surface under us is in the "snow" group; drives which friction mu we use.
var _ground_is_snow: bool = false
var _face_dir: Vector3 = Vector3.FORWARD
var _lean: float = 0.0  # 0 = upright, 1 = fully prone
var _start_transform: Transform3D
var _prev_intended_h: Vector3 = Vector3.ZERO  # horizontal velocity we set last frame
var _move_input: Vector2 = Vector2.ZERO  # raw stick/WASD this frame, for is_camera_steering()

## --- Replicated state (host -> clients, via the Sync node in Penguin.tscn) ------------------
## The host is authoritative over every penguin, so clients never simulate: they freeze the body
## and display what arrives here. Velocity is replicated rather than derived so the spray, the
## mesh facing and the HUD all keep working untouched on a frozen body.
var net_position: Vector3 = Vector3.ZERO
var net_velocity: Vector3 = Vector3.ZERO
var net_face: Vector3 = Vector3.FORWARD
var net_lean: float = 0.0
var net_state: int = State.WALK
var net_diving: bool = false
var net_grounded: bool = false
var net_ground_normal: Vector3 = Vector3.UP

## True when this penguin is simulated elsewhere (we are a client). Recomputed each step, so
## joining or leaving a session flips it without needing a reload.
var _net_remote: bool = false

func _ready() -> void:
	add_to_group("penguin")
	add_to_group(&"racer")
	_start_transform = global_transform
	_face_dir = -global_transform.basis.z
	# We drive gravity ourselves for a predictable feel; keep the body from tumbling/sleeping.
	gravity_scale = 0.0
	lock_rotation = true
	can_sleep = false
	# CCD makes a fast body snag on convex ramp lips; not needed at our speeds vs wall thickness.
	continuous_cd = false

func _physics_process(delta: float) -> void:
	# The host simulates every penguin; clients only display them. Freezing stops the physics
	# engine fighting the replicated transform.
	var remote: bool = multiplayer.has_multiplayer_peer() and not multiplayer.is_server()
	if remote != _net_remote:
		_net_remote = remote
		freeze = remote
	if _net_remote:
		_apply_net_state(delta)
		return

	var cmd: Dictionary = _poll_input(delta)
	if bool(cmd.get("reset", false)):
		_reset()
		return

	_update_ground()

	var input: Vector2 = cmd.get("move", Vector2.ZERO)
	_move_input = input
	var move_dir: Vector3 = _camera_relative(input)
	var wants_jump: bool = bool(cmd.get("jump", false))
	var wants_dive: bool = bool(cmd.get("dive", false))

	if bool(cmd.get("slide", false)):
		_toggle_slide()

	if _grounded:
		_coyote = coyote_time
	else:
		_coyote = maxf(0.0, _coyote - delta)

	var v: Vector3 = _velocity()

	# Anti-snag: if a ramp lip/edge just ate our horizontal momentum (big single-frame drop
	# while grounded and moving fast) and there's no real wall ahead, restore it.
	var cur_h: Vector3 = Vector3(v.x, 0.0, v.z)
	if _grounded and _prev_intended_h.length() > 3.0 \
			and cur_h.length() < _prev_intended_h.length() * 0.55 \
			and not _wall_ahead(_prev_intended_h):
		v.x = _prev_intended_h.x
		v.z = _prev_intended_h.z

	v.y -= gravity * delta  # our own gravity (body gravity_scale = 0)

	if wants_dive and not _diving:
		v = _start_dive(v)

	match state:
		State.WALK:
			v = _process_walk(delta, v, move_dir, input.x, wants_jump)
		State.SLIDE:
			v = _process_slide(delta, v, move_dir, input.x, wants_jump)
		State.AIR:
			v = _process_air(delta, v, move_dir)

	if v.length() > max_speed:
		v = v.normalized() * max_speed

	_prev_intended_h = Vector3(v.x, 0.0, v.z)
	linear_velocity = v
	_update_mesh(delta, move_dir)
	_update_spray()
	if multiplayer.has_multiplayer_peer():
		_publish_net_state()

# --- States -------------------------------------------------------------------

func _process_walk(delta: float, v: Vector3, move_dir: Vector3, steer: float, wants_jump: bool) -> Vector3:
	if not _grounded:
		state = State.AIR
		return v
	if current_grade_deg > walk_max_slope_deg:
		state = State.SLIDE
		return _process_slide(delta, v, move_dir, steer, wants_jump)
	if wants_jump and (_grounded or _coyote > 0.0):
		v.y = _jump_velocity()
		state = State.AIR
		return v

	# Grip: drive the horizontal velocity toward the target and hold it, so the solver's
	# downhill drift is overwritten each frame — no slipping while standing on a slope.
	var h: Vector3 = Vector3(v.x, 0.0, v.z)
	if move_dir.length() > 0.01:
		h = h.move_toward(move_dir * walk_speed, walk_accel * delta)
	elif _ground_ahead(h):
		h = h.move_toward(Vector3.ZERO, walk_friction * delta)
	# else: at an edge with no input — coast off keeping momentum (don't brake at the lip).
	v.x = h.x
	v.z = h.z
	return v

func _process_slide(delta: float, v: Vector3, move_dir: Vector3, steer: float, wants_jump: bool) -> Vector3:
	if wants_jump and (_grounded or _coyote > 0.0):
		v.y += _jump_velocity()  # leap out of the slide, keeping horizontal momentum
		state = State.AIR
		return v
	if not _grounded:
		state = State.AIR
		return v

	var n: Vector3 = _ground_normal
	# Keep velocity tangent to the slope; gravity in v.y then becomes downhill speed.
	v = v.slide(n)

	# Steering rotates the heading within the slope plane; authority grows with speed so a
	# near-stopped dive can't spin out.
	var s: float = -steer if invert_steer else steer
	var speed: float = v.length()
	if absf(s) > 0.01 and speed > 0.2:
		var authority: float = clampf(speed / steer_ramp_speed, 0.0, 1.0)
		v = v.rotated(n.normalized(), -s * turn_rate * authority * delta)

	# Flipper push: below push_max_speed the penguin can paddle itself along, so a slide on
	# flat ground isn't a dead end. Authority fades to zero at push_max_speed, which keeps
	# this a "get going again" move rather than a way to power along at speed. The push is
	# projected onto the slope so it can't shove us into or off the surface.
	if move_dir.length() > 0.01 and speed < push_max_speed and not _diving:
		var push_dir: Vector3 = move_dir.slide(n)
		if push_dir.length() > 0.01:
			var push_authority: float = 1.0 - speed / push_max_speed
			v += push_dir.normalized() * push_accel * push_authority * delta

	# Kinetic friction opposing motion, proportional to the slope's normal force
	# (mu * g * cos(theta)) — inclined-plane physics. Snow grips far harder than ice, and
	# a dive is slicker than a normal slide on either surface.
	var mu: float = _surface_friction()
	var cos_t: float = clampf(n.dot(Vector3.UP), 0.0, 1.0)
	v = v.move_toward(Vector3.ZERO, mu * gravity * cos_t * delta)

	if _diving:
		# Hold the dive until we've genuinely lost momentum on flattish ground. On any real
		# slope gravity keeps speed up, so the dive holds the whole way down.
		if v.length() < dive_stop_speed and current_grade_deg <= walk_max_slope_deg:
			_diving = false
			# Drop back to whatever the slide toggle says, rather than always standing up.
			if not _slide_mode:
				state = State.WALK
	elif not _slide_mode and current_grade_deg <= walk_max_slope_deg - walk_slope_margin_deg:
		# Stand up only because the player asked to (or never asked to slide) — never just
		# because we ran out of speed. The margin keeps us from flipping back to WALK on
		# ground that's hovering right at the walkable limit.
		state = State.WALK
	return v

## Friction coefficient for the surface we're currently on.
func _surface_friction() -> float:
	if _ground_is_snow:
		return snow_dive_friction if _diving else snow_friction
	return dive_friction if _diving else ice_friction

func _process_air(delta: float, v: Vector3, move_dir: Vector3) -> Vector3:
	# Only land when actually settling onto the ground (not the frame we jump up).
	if _grounded and v.y <= 0.1:
		_land()
		return v
	# Air steering only REDIRECTS existing horizontal momentum at constant speed — it never
	# adds speed and never touches the vertical, so you can't self-propel/fly through the air.
	if move_dir.length() > 0.01:
		var h: Vector3 = Vector3(v.x, 0.0, v.z)
		var speed: float = h.length()
		if speed > 0.1:
			h = h.move_toward(move_dir * speed, air_control * delta)
			v.x = h.x
			v.z = h.z
	return v

# --- Transitions --------------------------------------------------------------

## Launch velocity that reaches jump_height under the current gravity (decouples the jump
## from the gravity value, so changing gravity keeps jumps the same height).
func _jump_velocity() -> float:
	return sqrt(2.0 * gravity * maxf(0.0, jump_height))

## Flip between standing and prone. Sliding is a mode you hold until you leave it, so this
## works from a standstill — you can flop onto your belly and then paddle off.
func _toggle_slide() -> void:
	_slide_mode = not _slide_mode
	if _slide_mode:
		if state == State.WALK:
			state = State.SLIDE
	else:
		_diving = false
		# Refuse to stand up on ground too steep to stand on; the slide continues either way.
		if state == State.SLIDE and current_grade_deg <= walk_max_slope_deg:
			state = State.WALK

func _land() -> void:
	if _diving or _slide_mode or current_grade_deg > walk_max_slope_deg:
		state = State.SLIDE  # belly-slide out of a dive / onto steep ground / still in slide mode
	else:
		state = State.WALK
		_diving = false

func _start_dive(v: Vector3) -> Vector3:
	_diving = true
	var f: Vector3 = _face_dir
	if f.length() < 0.01:
		f = -global_transform.basis.z
	f = f.normalized()
	if _grounded:
		# Belly-flop forward and start sliding immediately.
		v = f * dive_speed
		state = State.SLIDE
	else:
		# Airborne dive: lunge forward and angle downward; _land() resumes the slide.
		v = f * dive_speed
		v.y = minf(v.y, -dive_down_speed)
		state = State.AIR
	return v

func _reset() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = _start_transform
	state = State.WALK
	_diving = false
	_slide_mode = false
	_lean = 0.0
	_face_dir = -global_transform.basis.z
	mesh_pivot.global_basis = Basis.looking_at(_face_dir, Vector3.UP)
	neck.rotation = Vector3.ZERO
	spray.emitting = false

# --- Presentation & helpers ---------------------------------------------------

func _update_ground() -> void:
	# Only treat floor-like hits as ground; a near-vertical lip/wall face (grazed by the
	# down-ray) must not count, or v.slide(n) would strip our forward momentum against it.
	if ground_cast.is_colliding():
		var n: Vector3 = ground_cast.get_collision_normal()
		if n.y > 0.1:
			_grounded = true
			_ground_normal = n
			current_grade_deg = _grade(n)
			_ground_is_snow = _is_snow(ground_cast.get_collider())
			return
	_grounded = false
	_ground_normal = Vector3.UP

## Surfaces opt into snow friction by joining the "snow" group; everything else is ice.
## Ancestors count too, so a whole group of meshes can be tagged from one parent node.
func _is_snow(collider: Object) -> bool:
	var n := collider as Node
	while n != null:
		if n.is_in_group(&"snow"):
			return true
		n = n.get_parent()
	return false

## True only if a near-vertical surface (a real wall) is right ahead in the given direction.
func _wall_ahead(hv: Vector3) -> bool:
	if hv.length() < 0.1:
		return false
	var dir: Vector3 = hv.normalized()
	var from: Vector3 = global_position
	var params := PhysicsRayQueryParameters3D.create(from, from + dir * 0.65)
	params.exclude = [get_rid()]
	params.collision_mask = collision_mask
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(params)
	if hit.is_empty():
		return false
	return absf((hit.normal as Vector3).y) < 0.5

## Is there solid ground a short distance ahead (in travel direction)? False = a ledge edge,
## so WALK stops braking and lets momentum carry the penguin off it.
func _ground_ahead(h: Vector3) -> bool:
	if h.length() < 0.5:
		return true  # basically stopped — brake/hold normally
	var dir: Vector3 = h.normalized()
	var origin: Vector3 = global_position + dir * 0.7
	var params := PhysicsRayQueryParameters3D.create(origin + Vector3(0.0, 0.3, 0.0), origin + Vector3(0.0, -1.3, 0.0))
	params.exclude = [get_rid()]
	params.collision_mask = collision_mask
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(params)
	if hit.is_empty():
		return false
	return (hit.normal as Vector3).y > 0.1

func _update_mesh(delta: float, move_dir: Vector3) -> void:
	var v: Vector3 = _velocity()
	# Face intended walk direction, else travel direction.
	var desired: Vector3 = _face_dir
	if state == State.WALK and move_dir.length() > 0.05:
		desired = move_dir.normalized()
	else:
		var flat: Vector3 = Vector3(v.x, 0.0, v.z)
		if flat.length() > 0.6:
			desired = flat.normalized()
	_face_dir = _face_dir.lerp(desired, clampf(delta * turn_smooth, 0.0, 1.0)).normalized()

	# Lean toward prone while sliding or diving, upright otherwise.
	var lean_target: float = 1.0 if (state == State.SLIDE or _diving) else 0.0
	_lean = lerpf(_lean, lean_target, clampf(delta * 8.0, 0.0, 1.0))

	_apply_pose()

## Build the mesh orientation from the current facing, lean and ground normal. Split out of
## _update_mesh so a remote penguin — whose facing and lean arrive over the network rather than
## being computed — poses itself through exactly the same code.
func _apply_pose() -> void:
	# Blend "up" from world-up (walking) toward the ground normal (prone) so the belly lies
	# flat along the actual floor/slope, then pitch forward onto it.
	var up_vec: Vector3 = Vector3.UP.lerp(_ground_normal, _lean)
	if up_vec.length() < 0.01:
		up_vec = Vector3.UP
	up_vec = up_vec.normalized()
	# Project the heading onto the slope plane so "forward" follows the surface pitch too —
	# otherwise the prone belly only matches the ground's roll (left/right), not forward/back.
	var fwd: Vector3 = _face_dir - up_vec * _face_dir.dot(up_vec)
	if fwd.length() < 0.01:
		fwd = _face_dir
	fwd = fwd.normalized()
	var look: Basis = Basis.looking_at(fwd, up_vec)
	var body: Basis = look.rotated(look.x, -_lean * deg_to_rad(prone_lean_deg))
	mesh_pivot.global_basis = body.orthonormalized()
	# Drop the mesh as it goes prone so the belly meets the ground (the tall collision
	# capsule keeps the body center high, which would otherwise leave the belly floating).
	mesh_pivot.position.y = -prone_drop * _lean
	neck.rotation.x = _lean * deg_to_rad(head_counter_deg)

## Kick up a plume of snow behind the penguin while moving along the ground. The
## particles use world coords (local_coords = false), so each puff is left behind
## and the trail hangs in the air where it was thrown.
func _update_spray() -> void:
	var flat: Vector3 = Vector3(_velocity().x, 0.0, _velocity().z)
	var speed: float = flat.length()
	var on: bool = _grounded and speed > spray_min_speed
	spray.emitting = on
	if not on:
		return

	var t: float = clampf((speed - spray_min_speed) / maxf(0.1, spray_full_speed - spray_min_speed), 0.0, 1.0)
	# A belly-slide scrapes up far more snow than webbed feet do.
	var kick: float = 1.0 if (state == State.SLIDE or _diving) else spray_walk_scale
	var back: Vector3 = -flat.normalized()

	# Emit just behind the body, at ground level. The root body never rotates
	# (lock_rotation), so local offsets and directions are already world-aligned.
	spray.position = back * 0.35 + Vector3(0.0, -0.55, 0.0)
	# Throw the snow backwards and up off the surface we're actually riding.
	spray.direction = (back + _ground_normal * 0.8).normalized()
	spray.initial_velocity_min = 1.0 + 4.0 * t * kick
	spray.initial_velocity_max = 2.5 + 9.0 * t * kick
	spray.scale_amount_min = 0.12 + 0.18 * t
	spray.scale_amount_max = 0.28 + 0.5 * t * kick
	spray.speed_scale = 1.0 + 0.6 * t

# --- Networking ---------------------------------------------------------------

## Velocity to read for presentation. A remote penguin is frozen, so its rigid body reports
## zero — the replicated value stands in, and everything downstream (spray, mesh facing, HUD)
## works without knowing the difference.
func _velocity() -> Vector3:
	return net_velocity if _net_remote else linear_velocity

## Host: copy the authoritative simulation into the replicated fields.
func _publish_net_state() -> void:
	net_position = global_position
	net_velocity = linear_velocity
	net_face = _face_dir
	net_lean = _lean
	net_state = state
	net_diving = _diving
	net_grounded = _grounded
	net_ground_normal = _ground_normal

## Client: display whatever the host last told us. Position is eased rather than snapped, so a
## ~30Hz stream still looks smooth; the rest is adopted directly since it is already smooth.
func _apply_net_state(delta: float) -> void:
	var t: float = clampf(delta * net_smooth, 0.0, 1.0)
	global_position = global_position.lerp(net_position, t)
	state = net_state
	_diving = net_diving
	_grounded = net_grounded
	_ground_normal = net_ground_normal
	if net_face.length() > 0.01:
		_face_dir = _face_dir.lerp(net_face, t).normalized()
	_lean = lerpf(_lean, net_lean, t)
	_apply_pose()
	_update_spray()

## Does the player at this machine drive this penguin? Decides who owns the camera and which
## penguin the HUD reports on. A brain answers for itself; no brain means a plain local player.
func is_locally_controlled() -> bool:
	if brain == null:
		return true
	if brain.has_method(&"is_local"):
		return bool(brain.call(&"is_local"))
	return false  # an AI brain, or anything else not driven from this machine

## One frame of intent: `move` (Vector2), and the `jump`/`dive`/`slide`/`reset` edges. Buttons
## are edges, not held states, so a brain reports each press exactly once.
func _poll_input(delta: float) -> Dictionary:
	if brain != null and brain.has_method(&"poll"):
		return brain.poll(self, delta)
	return {
		"move": Input.get_vector("move_left", "move_right", "move_forward", "move_back"),
		"jump": Input.is_action_just_pressed("jump"),
		"dive": Input.is_action_just_pressed("dive"),
		"slide": Input.is_action_just_pressed("slide"),
		"reset": Input.is_action_just_pressed("reset"),
	}

func _camera_relative(input: Vector2) -> Vector3:
	if input == Vector2.ZERO:
		return Vector3.ZERO
	# An AI or remotely-driven penguin has no active camera of its own, so fall back to its own
	# facing — otherwise "forward" would be measured from some other racer's viewpoint.
	var b: Basis = global_transform.basis
	if camera != null and camera.current:
		b = camera.global_transform.basis
	var fwd: Vector3 = -b.z
	fwd.y = 0.0
	if fwd.length() < 0.001:
		fwd = -global_transform.basis.z
		fwd.y = 0.0
	fwd = fwd.normalized()
	var right: Vector3 = b.x
	right.y = 0.0
	right = right.normalized()
	return (right * input.x + fwd * -input.y).limit_length(1.0)

func _grade(n: Vector3) -> float:
	return rad_to_deg(acos(clampf(n.dot(Vector3.UP), -1.0, 1.0)))

## Public API used by the HUD.
func get_speed() -> float:
	return _velocity().length()

## True while our heading is being derived FROM the camera basis — i.e. WALK (which drives
## horizontal velocity straight at `move_dir`) and AIR while a direction is held (air control
## redirects momentum toward `move_dir`). The chase camera suppresses auto-follow whenever
## this is true, because auto-following the resulting velocity closes a loop: the camera
## turns, which turns your heading, which turns the camera further, and it spirals.
## SLIDE is absent on purpose — it steers off raw `input.x`, not the camera, so it's safe.
func is_camera_steering() -> bool:
	return state == State.WALK or (state == State.AIR and _move_input != Vector2.ZERO)

## Which friction surface we're riding, for the HUD.
func get_surface_name() -> String:
	if not _grounded:
		return "air"
	return "snow" if _ground_is_snow else "ice"

func get_state_name() -> String:
	if _diving:
		return "DIVE"
	match state:
		State.WALK:
			return "WALK"
		State.SLIDE:
			return "SLIDE"
		State.AIR:
			return "AIR"
	return "?"
