extends RigidBody3D
## A racing penguin, belly down. Physics-based (a RigidBody3D on Jolt with rotation locked):
## a thin control layer shapes linear_velocity each step, and the engine resolves the walls.
##
## The slide is the prototype's inclined-plane model: our own gravity pulls the penguin down
## the fall line of whatever it is lying on, kinetic friction (mu * g * cos slope) opposes it,
## and steering turns the heading within the surface. On top of that a race needs: air drag
## (so a long hill has a top speed), a flipper paddle (so nobody is ever stuck), fish to spend
## on a boost or a snowball, and a spin-out when one hits you.
##
## Who drives it is one of three things:
##   controls  the player at this machine (scripts/controls.gd)
##   brain     a computer racer (scripts/ai_brain.gd)
##   remote    someone else's machine: no physics here, just their last report, smoothed

const Mats := preload("res://scripts/mats.gd")

const SKINS := {
	"classic": Color(0.92, 0.2, 0.22), "blue": Color(0.2, 0.45, 0.95), "green": Color(0.2, 0.75, 0.35),
	"yellow": Color(0.98, 0.82, 0.15), "pink": Color(0.98, 0.45, 0.72), "purple": Color(0.6, 0.35, 0.9),
	"orange": Color(0.98, 0.55, 0.12), "teal": Color(0.1, 0.78, 0.78),
}
const SKIN_ORDER: Array[String] = ["classic", "blue", "green", "yellow", "pink", "purple", "orange", "teal"]
const MAX_FISH := 3
const LAYER_WORLD := 1
const LAYER_PENGUIN := 2
## The unseen fences along the track (see course.gd).
const LAYER_FENCE := 4

@export_group("Slide")
## Downward acceleration (units/s^2).
@export var gravity: float = 19.0
## Ice friction coefficient (mu). Slide deceleration = mu * gravity * cos(slope).
@export var ice_friction: float = 0.035
## Friction (mu) on snow: the banks and the mountainside. Much grippier than ice.
@export var snow_friction: float = 0.45
## Air drag: deceleration = drag * speed^2. Sets the top speed a slope can give.
@export var drag: float = 0.0034
## How fast the heading turns at full stick (radians/sec).
@export var turn_rate: float = 1.7
## Steering reaches full authority at this speed and fades toward zero below it.
@export var steer_ramp_speed: float = 6.0
## The furthest the stick can swing the heading off the way the track runs (degrees).
@export var steer_limit_deg: float = 55.0
## Steering in the air, as a fraction of turn_rate.
@export var air_steer: float = 0.35
@export var max_speed: float = 52.0
## Extra friction (mu) with the stick pulled all the way back.
@export var brake_friction: float = 0.55

@export_group("Paddle")
## Below paddle_speed the penguin pushes itself along the track with its flippers.
@export var paddle_accel: float = 11.0
@export var paddle_speed: float = 13.0

@export_group("Jump")
@export var jump_height: float = 1.5

@export_group("Boost")
@export var boost_time: float = 1.5
@export var boost_accel: float = 20.0
@export var boost_max_speed: float = 64.0
@export var pad_time: float = 1.1

@export_group("Spin-out")
@export var stun_time: float = 1.3
## Speed kept when a snowball or a snowman gets you.
@export var stun_keep: float = 0.5

@export_group("Pose")
@export var prone_lean_deg: float = 90.0
@export var head_counter_deg: float = 80.0
@export var prone_drop: float = 0.3
@export var turn_smooth: float = 12.0

@export_group("Effects")
@export var spray_min_speed: float = 3.0
@export var spray_full_speed: float = 30.0

@onready var mesh_pivot: Node3D = $MeshPivot
@onready var neck: Node3D = $MeshPivot/Neck
@onready var ground_cast: RayCast3D = $GroundCast
@onready var spray: CPUParticles3D = $SnowSpray
@onready var wing_l: Node3D = $MeshPivot/WingL
@onready var wing_r: Node3D = $MeshPivot/WingR

# --- who and where (set by race.gd) ---
var racer_id := 0
var display_name := ""
var skin := "classic"
var controls: Node
var brain: Node
var remote := false
## Held on the grid until the start.
var locked := false
var finished := false
## The course's direction of travel here, its surface normal, and where we are on it.
var track_forward := Vector3.FORWARD
var track_up := Vector3.UP
var track_s := 0.0
var track_lat := 0.0
## Multiplies drag: a computer racer's pace, and the catch-up that keeps a race close.
var drag_scale := 1.0

# --- state ---
var fish := 0
var boosting := 0.0
var stunned := 0.0
var grounded := false
var on_snow := false
var air_time := 0.0
## Set for one physics step when something happens, for the sound and the HUD.
signal did(what: String)

var _ground_normal := Vector3.UP
var _face_dir := Vector3.FORWARD
var _lean := 1.0
var _air_pose := 0.0
var _spin := 0.0
var _prev_intended_h := Vector3.ZERO
var _jump_lock := 0.0
var _ground_gap := 0.0
var _move := Vector2.ZERO
var _label: Label3D
var _flame: CPUParticles3D

# --- the last report of a remote penguin ---
var _net_pos := Vector3.ZERO
var _net_vel := Vector3.ZERO
var _net_age := 0.0
var _net_fresh := false


func _ready() -> void:
	add_to_group(&"penguin")
	gravity_scale = 0.0
	lock_rotation = true
	can_sleep = false
	# CCD makes a fast body snag on convex lips; not needed at these speeds.
	continuous_cd = false
	collision_layer = LAYER_PENGUIN
	collision_mask = LAYER_WORLD | LAYER_PENGUIN | LAYER_FENCE
	ground_cast.collision_mask = LAYER_WORLD
	_face_dir = -global_transform.basis.z
	spray.mesh = _soft_quad()
	spray.amount = 60
	_dress()
	_apply_pose()


static var _puff_quad: QuadMesh

## A soft round puff for the snow spray: a billboard with a radial fade.
static func _soft_quad() -> QuadMesh:
	if _puff_quad == null:
		var fade := Gradient.new()
		fade.set_color(0, Color(1, 1, 1, 0.9))
		fade.set_color(1, Color(1, 1, 1, 0.0))
		var texture := GradientTexture2D.new()
		texture.gradient = fade
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(1.0, 0.5)
		texture.width = 48
		texture.height = 48
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		material.albedo_texture = texture
		material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		material.billboard_keep_scale = true
		_puff_quad = QuadMesh.new()
		_puff_quad.size = Vector2(1.6, 1.6)
		_puff_quad.material = material
	return _puff_quad


## Scarf and hat in the racer's colour, a name over its head, a flame for the boost.
func _dress() -> void:
	var color: Color = SKINS.get(skin, SKINS["classic"])
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = color
	cloth.roughness = 0.8
	var scarf := CylinderMesh.new()
	scarf.top_radius = 0.33
	scarf.bottom_radius = 0.37
	scarf.height = 0.16
	scarf.material = cloth
	var ring := MeshInstance3D.new()
	ring.mesh = scarf
	ring.position = Vector3(0, 0.02, 0)
	neck.add_child(ring)
	var tail := BoxMesh.new()
	tail.size = Vector3(0.14, 0.42, 0.06)
	tail.material = cloth
	var end := MeshInstance3D.new()
	end.mesh = tail
	end.position = Vector3(0.2, -0.2, 0.3)
	end.rotation = Vector3(0.5, 0, 0)
	neck.add_child(end)
	var hat := SphereMesh.new()
	hat.radius = 0.3
	hat.height = 0.36
	hat.is_hemisphere = true
	hat.material = cloth
	var cap := MeshInstance3D.new()
	cap.mesh = hat
	cap.position = Vector3(0, 0.3, 0.02)
	neck.add_child(cap)
	var bobble := SphereMesh.new()
	bobble.radius = 0.09
	bobble.height = 0.18
	bobble.material = Mats.flat(Color(1, 1, 1), 0.9)
	var top := MeshInstance3D.new()
	top.mesh = bobble
	top.position = Vector3(0, 0.66, 0.02)
	neck.add_child(top)

	_label = Label3D.new()
	_label.text = display_name
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0014
	_label.font_size = 30
	_label.outline_size = 9
	_label.modulate = color.lightened(0.45)
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.position = Vector3(0, 1.5, 0)
	_label.visible = controls == null
	add_child(_label)

	_flame = CPUParticles3D.new()
	_flame.emitting = false
	_flame.amount = 40
	_flame.lifetime = 0.35
	_flame.local_coords = false
	var puff := SphereMesh.new()
	puff.radius = 0.5
	puff.height = 1.0
	puff.radial_segments = 6
	puff.rings = 3
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.vertex_color_use_as_albedo = true
	puff.material = glow
	_flame.mesh = puff
	_flame.spread = 12.0
	_flame.initial_velocity_min = 2.0
	_flame.initial_velocity_max = 5.0
	_flame.gravity = Vector3.ZERO
	_flame.scale_amount_min = 0.25
	_flame.scale_amount_max = 0.5
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.95, 0.5))
	ramp.set_color(1, Color(1.0, 0.3, 0.05, 0.0))
	_flame.color_ramp = ramp
	_flame.position = Vector3(0, -0.4, 0)
	add_child(_flame)


func set_label_visible(on: bool) -> void:
	if _label:
		_label.visible = on


## Hand this penguin to another machine, or take it back. A remote penguin is a picture:
## frozen, and nothing can bump into it.
func set_remote(on: bool) -> void:
	if on == remote:
		return
	remote = on
	if on:
		_net_pos = global_position
		_net_vel = linear_velocity
		_net_fresh = false
	_refresh_body()
	if not on:
		linear_velocity = _net_vel
		_prev_intended_h = Vector3(_net_vel.x, 0.0, _net_vel.z)


func set_locked(on: bool) -> void:
	locked = on
	_refresh_body()


func _refresh_body() -> void:
	freeze = remote or locked
	collision_layer = 0 if remote else LAYER_PENGUIN
	collision_mask = 0 if remote else (LAYER_WORLD | LAYER_PENGUIN | LAYER_FENCE)


## Put the penguin down on the track, facing along it.
func place(at: Transform3D, speed := 0.0) -> void:
	global_transform = Transform3D(Basis.IDENTITY, at.origin)
	_face_dir = -at.basis.z
	linear_velocity = _face_dir * speed
	angular_velocity = Vector3.ZERO
	_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	_net_pos = at.origin
	_net_vel = linear_velocity
	air_time = 0.0
	reset_physics_interpolation()
	_apply_pose()


func velocity() -> Vector3:
	return _net_vel if remote else linear_velocity


func get_speed() -> float:
	return velocity().length()


func add_fish() -> void:
	if fish < MAX_FISH:
		fish += 1
	did.emit("fish")


## A boost pad, or a fish spent.
func start_boost(seconds: float) -> void:
	boosting = maxf(boosting, seconds)
	did.emit("boost")


## A snowball or a snowman got us.
func spin_out() -> void:
	if stunned > 0.0 or finished:
		return
	stunned = stun_time
	boosting = 0.0
	if not remote:
		linear_velocity *= stun_keep
		_prev_intended_h *= stun_keep
	did.emit("hit")


func _physics_process(delta: float) -> void:
	boosting = maxf(0.0, boosting - delta)
	stunned = maxf(0.0, stunned - delta)
	if remote:
		_apply_net(delta)
		return
	_update_ground()
	if locked:
		_move = Vector2.ZERO
		_update_mesh(delta)
		spray.emitting = false
		return

	var cmd := _poll(delta)
	if bool(cmd.get("reset", false)):
		did.emit("reset")
	var input: Vector2 = cmd.get("move", Vector2.ZERO)
	if stunned > 0.0 or finished:
		input = Vector2(0.0, 1.0 if finished else 0.0)
	_move = input
	if not finished and stunned <= 0.0:
		if bool(cmd.get("boost", false)) and fish > 0 and boosting < 0.4:
			fish -= 1
			start_boost(boost_time)
		if bool(cmd.get("throw", false)) and fish > 0:
			fish -= 1
			did.emit("throw")

	var v := linear_velocity
	# Anti-snag: if an edge just ate our horizontal momentum (a big single-step drop while
	# grounded and moving fast) and there's no real wall ahead, restore it.
	var cur_h := Vector3(v.x, 0.0, v.z)
	if grounded and stunned <= 0.0 and _prev_intended_h.length() > 3.0 \
			and cur_h.length() < _prev_intended_h.length() * 0.55 \
			and not _wall_ahead(_prev_intended_h):
		v.x = _prev_intended_h.x
		v.z = _prev_intended_h.z

	v.y -= gravity * delta
	_jump_lock = maxf(0.0, _jump_lock - delta)
	var riding := grounded and _jump_lock <= 0.0
	if riding:
		if air_time > 0.45:
			did.emit("land")
		air_time = 0.0
		if bool(cmd.get("jump", false)) and stunned <= 0.0 and not finished:
			v += (_ground_normal * 0.5 + Vector3.UP * 0.5).normalized() * sqrt(2.0 * gravity * jump_height)
			_jump_lock = 0.18
			did.emit("jump")
		else:
			v = _slide(delta, v, input)
	else:
		air_time += delta
		# Air steering only turns the momentum we already have; it never adds any.
		var turn := _steer(v, Vector3.UP, input.x)
		if absf(turn) > 0.01:
			var h := Vector3(v.x, 0.0, v.z).rotated(Vector3.UP, -turn * turn_rate * air_steer * delta)
			v.x = h.x
			v.z = h.z

	var speed := v.length()
	if boosting > 0.0 and speed > 0.1:
		var push := v / speed
		if speed < 4.0:
			push = track_forward
		v += push * boost_accel * delta
	var k := drag * drag_scale * (0.35 if boosting > 0.0 else 1.0)
	v -= v * minf(k * speed * delta, 0.5)
	var limit := boost_max_speed if boosting > 0.0 else max_speed
	if v.length() > limit:
		v = v.normalized() * limit

	_prev_intended_h = Vector3(v.x, 0.0, v.z)
	linear_velocity = v
	_update_mesh(delta)
	_update_spray()


## Lying on a surface: gravity has already been added to `v`; keep it in the surface, steer,
## paddle, and take friction off.
func _slide(delta: float, v: Vector3, input: Vector2) -> Vector3:
	var n := _ground_normal
	v = v.slide(n)
	# The ray reaches a little further than the body: close the gap, or a penguin coming
	# down onto the ice would hover over it.
	if _ground_gap > 0.05:
		v -= n * minf(_ground_gap * 12.0, 4.0)
	var speed := v.length()
	if speed > 0.2:
		var authority := clampf(speed / steer_ramp_speed, 0.0, 1.0)
		v = v.rotated(n, -_steer(v, n, input.x) * turn_rate * authority * delta)
	# Flipper paddle along the course: fades out as we reach paddle_speed, so it gets a racer
	# going (and back out of a snowbank) without powering anyone along.
	var forward := track_forward.slide(n)
	if forward.length() > 0.01 and input.y < 0.3 and stunned <= 0.0:
		forward = forward.normalized()
		var along := v.dot(forward)
		if along < paddle_speed:
			v += forward * paddle_accel * (1.0 - maxf(along, 0.0) / paddle_speed) * delta
	var mu := snow_friction if on_snow else ice_friction
	mu += brake_friction * clampf(input.y, 0.0, 1.0)
	if stunned > 0.0:
		mu += 0.25
	var cos_t := clampf(n.dot(Vector3.UP), 0.0, 1.0)
	return v.move_toward(Vector3.ZERO, mu * gravity * cos_t * delta)


## The steering actually applied, -1..1. The stick can swing the heading up to steer_limit_deg
## off the way the track runs and no further, so holding it over never turns a penguin round
## to face uphill; and one that has been knocked right round is turned back by itself.
func _steer(v: Vector3, n: Vector3, stick: float) -> float:
	var forward := track_forward.slide(n)
	var heading := v.slide(n)
	if forward.length() < 0.01 or heading.length() < 0.5:
		return stick
	# + when heading to the right of the track's direction
	var off := -forward.signed_angle_to(heading, n)
	var limit := deg_to_rad(steer_limit_deg)
	if absf(off) > limit + 0.35 and not finished:
		return -signf(off)
	if stick * off > 0.0:
		return stick * clampf((limit - absf(off)) / 0.25, 0.0, 1.0)
	return stick


func _poll(delta: float) -> Dictionary:
	if brain != null:
		return brain.poll(self, delta)
	if controls != null:
		return controls.poll()
	return {}


func _update_ground() -> void:
	# Only floor-like hits count; a near-vertical face grazed by the down-ray must not, or
	# v.slide(n) would strip our forward momentum against it.
	if ground_cast.is_colliding():
		var n := ground_cast.get_collision_normal()
		if n.y > 0.1:
			grounded = true
			_ground_normal = n
			# from the capsule's lower end (0.25 below centre, radius 0.45) to the surface
			_ground_gap = (global_position - Vector3.UP * 0.25 - ground_cast.get_collision_point()).dot(n) - 0.45
			on_snow = _is_snow(ground_cast.get_collider())
			return
	grounded = false
	_ground_normal = _ground_normal.lerp(track_up, 0.1).normalized()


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
	var from := global_position
	var params := PhysicsRayQueryParameters3D.create(from, from + hv.normalized() * 0.65)
	params.exclude = [get_rid()]
	params.collision_mask = LAYER_WORLD | LAYER_FENCE
	var hit := get_world_3d().direct_space_state.intersect_ray(params)
	if hit.is_empty():
		return false
	return absf((hit.normal as Vector3).y) < 0.5


# ---------------------------------------------------------------- how it looks

func _update_mesh(delta: float) -> void:
	var v := velocity()
	var flat := Vector3(v.x, 0.0, v.z)
	var desired := _face_dir
	if flat.length() > 1.0:
		desired = flat.normalized()
	elif locked:
		desired = Vector3(track_forward.x, 0.0, track_forward.z).normalized()
	if desired.length() > 0.5:
		_face_dir = _face_dir.lerp(desired, clampf(delta * turn_smooth, 0.0, 1.0)).normalized()
	# Up on its feet on the grid and after the finish; belly down to race.
	var standing := locked or (finished and v.length() < 2.0)
	_lean = lerpf(_lean, 0.0 if standing else 1.0, clampf(delta * 7.0, 0.0, 1.0))
	_air_pose = lerpf(_air_pose, 0.0 if grounded else 1.0, clampf(delta * 9.0, 0.0, 1.0))
	if stunned > 0.0:
		_spin += delta * 14.0
	else:
		_spin = lerpf(wrapf(_spin, -PI, PI), 0.0, clampf(delta * 10.0, 0.0, 1.0))
	_flame.emitting = boosting > 0.0
	if _flame.emitting:
		_flame.direction = -_face_dir
	_apply_pose()


func _apply_pose() -> void:
	# Blend "up" from world-up (standing) toward the ground normal (prone) so the belly lies
	# flat along the slope, then pitch forward onto it.
	var up_vec := Vector3.UP.lerp(_ground_normal, _lean)
	if up_vec.length() < 0.01:
		up_vec = Vector3.UP
	up_vec = up_vec.normalized()
	var fwd := _face_dir - up_vec * _face_dir.dot(up_vec)
	if fwd.length() < 0.01:
		fwd = _face_dir
	fwd = fwd.normalized().rotated(up_vec, _spin)
	var look := Basis.looking_at(fwd, up_vec)
	var body := look.rotated(look.x, -_lean * deg_to_rad(prone_lean_deg))
	# lean into the turn a little
	body = body.rotated(fwd, -_move.x * 0.3 * _lean)
	mesh_pivot.global_basis = body.orthonormalized()
	mesh_pivot.position.y = -prone_drop * _lean
	neck.rotation.x = _lean * deg_to_rad(head_counter_deg)
	# flippers out in the air and when steering
	var spread := 0.25 + 0.9 * _air_pose + (0.5 if stunned > 0.0 else 0.0)
	wing_l.rotation.z = -spread - maxf(0.0, -_move.x) * 0.5
	wing_r.rotation.z = spread + maxf(0.0, _move.x) * 0.5


func _update_spray() -> void:
	var v := velocity()
	var flat := Vector3(v.x, 0.0, v.z)
	var speed := flat.length()
	var on := grounded and speed > spray_min_speed and not locked
	spray.emitting = on
	if not on:
		return
	var t := clampf((speed - spray_min_speed) / maxf(0.1, spray_full_speed - spray_min_speed), 0.0, 1.0)
	var kick := 1.6 if on_snow else 1.0
	var back := -flat.normalized()
	spray.position = back * 0.35 + Vector3(0.0, -0.55, 0.0)
	spray.direction = (back + _ground_normal * 0.8).normalized()
	spray.initial_velocity_min = 1.0 + 4.0 * t * kick
	spray.initial_velocity_max = 2.5 + 9.0 * t * kick
	spray.scale_amount_min = 0.12 + 0.18 * t
	spray.scale_amount_max = 0.28 + 0.5 * t * kick
	spray.speed_scale = 1.0 + 0.6 * t


# ---------------------------------------------------------------- remote penguins

const NET_GROUNDED := 1
const NET_BOOST := 2
const NET_STUN := 4
const NET_FINISHED := 8
const NET_LOCKED := 16

func net_flags() -> int:
	return (NET_GROUNDED if grounded else 0) | (NET_BOOST if boosting > 0.0 else 0) \
			| (NET_STUN if stunned > 0.0 else 0) | (NET_FINISHED if finished else 0) | (NET_LOCKED if locked else 0)


## A report from the machine that runs this penguin.
func net_update(position: Vector3, vel: Vector3, flags: int, fish_count: int) -> void:
	_net_pos = position
	_net_vel = vel
	_net_age = 0.0
	if not _net_fresh or global_position.distance_to(position) > 30.0:
		global_position = position  # first report, or a respawn: don't glide there
	_net_fresh = true
	grounded = flags & NET_GROUNDED != 0
	if flags & NET_BOOST != 0 and boosting <= 0.0:
		did.emit("boost")
	boosting = 0.3 if flags & NET_BOOST != 0 else 0.0
	if flags & NET_STUN != 0 and stunned <= 0.0:
		did.emit("hit")
	stunned = 0.3 if flags & NET_STUN != 0 else 0.0
	finished = flags & NET_FINISHED != 0
	locked = flags & NET_LOCKED != 0
	fish = fish_count


## Between reports the penguin carries on at its last known velocity, and what's drawn
## eases toward that: a steady stream looks smooth, a late packet doesn't make it stop.
func _apply_net(delta: float) -> void:
	_net_age += delta
	var target := _net_pos + _net_vel * minf(_net_age, 0.35)
	global_position = global_position.lerp(target, 1.0 - exp(-16.0 * delta))
	_ground_normal = _ground_normal.lerp(track_up, clampf(delta * 8.0, 0.0, 1.0)).normalized()
	_update_mesh(delta)
	_update_spray()
