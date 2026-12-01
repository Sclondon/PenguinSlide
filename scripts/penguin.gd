extends RigidBody3D
## A racing penguin, belly down. Physics-based (a RigidBody3D on Jolt with rotation locked):
## a thin control layer shapes linear_velocity each step, and the engine resolves the walls.
## How it looks is all in penguin_look.gd.
##
## Our own gravity pulls the penguin down the fall line of whatever it is lying on, friction
## and air drag hold it back, and steering turns its heading within the surface.
##
## One button does the rest:
##   held on the ice      tuck: less drag, less grip
##   let go on the ice    jump
##   held in the air      flip; let go before landing
## Speed comes from riding high on the outside of a bend, from close behind a rival, from
## clean landings (more with flips), and a little from each fish. A flip that is still
## turning at the landing costs speed.
##
## Who drives it is one of three things:
##   controls  the player at this machine (scripts/controls.gd)
##   brain     a computer racer (scripts/ai_brain.gd)
##   remote    another machine: no physics here, just its last report, smoothed

const Look := preload("res://scripts/penguin_look.gd")

const SKINS := {
	"classic": Color(0.92, 0.2, 0.22), "blue": Color(0.2, 0.45, 0.95), "green": Color(0.2, 0.75, 0.35),
	"yellow": Color(0.98, 0.82, 0.15), "pink": Color(0.98, 0.45, 0.72), "purple": Color(0.6, 0.35, 0.9),
	"orange": Color(0.98, 0.55, 0.12), "teal": Color(0.1, 0.78, 0.78),
}
const SKIN_ORDER: Array[String] = ["classic", "blue", "green", "yellow", "pink", "purple", "orange", "teal"]
const MAX_SNOWBALLS := 1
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
@export var drag: float = 0.0048
## How fast the heading turns at full stick (radians/sec).
@export var turn_rate: float = 1.8
## Steering reaches full authority at this speed and fades toward zero below it.
@export var steer_ramp_speed: float = 6.0
## The furthest the stick can swing the heading off the way the track runs (degrees).
@export var steer_limit_deg: float = 65.0
## Past this far off (degrees) the penguin is facing back up the hill, and is turned round.
@export var turn_back_deg: float = 115.0
## Steering in the air, as a fraction of turn_rate.
@export var air_steer: float = 0.35
@export var max_speed: float = 52.0
## Friction (mu) that brings a penguin to a stop after the finish.
@export var finish_friction: float = 0.55

@export_group("Paddle")
## Below paddle_speed the penguin pushes itself along the track, so nobody gets stuck.
@export var paddle_accel: float = 11.0
@export var paddle_speed: float = 10.0

@export_group("Tuck and jump")
## Drag and turning while tucked, as fractions of the usual.
@export var tuck_drag: float = 0.66
@export var tuck_turn: float = 0.5
@export var jump_height: float = 1.8
## A button let go this soon after leaving the ice still jumps (seconds).
@export var coyote_time: float = 0.15

@export_group("Flips")
## How fast a held flip turns, and how fast it levels out once let go (radians/sec).
@export var flip_rate: float = 10.0
@export var flip_level_rate: float = 12.0
## A flip held for less than this (radians) at the landing becomes a tuck.
@export var flip_grace: float = 0.8
## How far from level a landing may be (radians).
@export var land_tolerance: float = 1.0
## Speed kept, and how long the tumble lasts, after a botched flip.
@export var botch_keep: float = 0.6
@export var botch_time: float = 0.7

@export_group("Speed")
## A clean landing adds this much speed, plus flip_kick for each flip. A short hop pays
## little: the share grows from nothing at land_min_air to all of it at land_full_air.
@export var land_kick: float = 2.0
@export var flip_kick: float = 3.5
@export var land_min_air: float = 0.6
@export var land_full_air: float = 1.5
@export var fish_kick: float = 1.4
## Riding high on the outside of a bend: acceleration at the best height on the tightest
## bend. Heights are fractions of the trough's half width.
@export var bank_accel: float = 5.0
@export var bank_low: float = 0.5
@export var bank_high: float = 0.72
@export var bank_min_bend: float = 0.003
@export var bank_full_bend: float = 0.012
@export var bank_min_speed: float = 10.0
## Close behind a rival (race.gd says when): acceleration.
@export var slipstream_accel: float = 4.5

@export_group("Boost pads")
@export var boost_accel: float = 20.0
@export var boost_max_speed: float = 64.0
@export var pad_time: float = 1.1

@export_group("Spin-out")
@export var stun_time: float = 1.3
## Speed kept when a snowball or a snowman gets you.
@export var stun_keep: float = 0.5

@onready var ground_cast: RayCast3D = $GroundCast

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
## The course's direction of travel here, its surface normal, its bend (1/m, + to the
## right), and where we are on it (lat as metres, and as a share of the half width).
var track_forward := Vector3.FORWARD
var track_up := Vector3.UP
var track_bend := 0.0
var track_s := 0.0
var track_lat := 0.0
var track_side := 0.0
## 0..1: how well placed we are behind a rival.
var slipstream := 0.0
## Multiplies drag: a computer racer's pace, and the catch-up that keeps a race close.
var drag_scale := 1.0

# --- state ---
var snowballs := 0
var boosting := 0.0
var stunned := 0.0
var grounded := false
var on_snow := false
var air_time := 0.0
var tucked := false
var flip_angle := 0.0
## Level flips so far in this jump.
var flips := 0
## 0..1: gaining speed just now (a bank, a slipstream, a landing, a fish).
var surge := 0.0
var steer := 0.0
var face_dir := Vector3.FORWARD
var ground_normal := Vector3.UP
## Something happened this step, for the race, the sound and the HUD: fish, snowball,
## boost, hit, jump, land, flip, botch, throw.
signal did(what: String)

var _look: Node
var _kick := 0.0
var _surge_left := 0.0
var _jumped := false
## What the button is doing: "", "tuck", "flip", or "spent" (nothing until it is let go).
var _hold := ""
var _was_held := false
var _prev_intended_h := Vector3.ZERO
var _jump_lock := 0.0
var _ground_gap := 0.0

# --- the last report of a remote penguin ---
var _net_pos := Vector3.ZERO
var _net_vel := Vector3.ZERO
var _net_age := 0.0
var _net_fresh := false
var _net_flip := false
var _net_surge := false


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
	face_dir = -global_transform.basis.z
	_look = Look.new()
	add_child(_look)
	_look.setup(self)


## Hand this penguin to another machine, or take it back. A remote penguin is a picture:
## frozen, and nothing can bump into it.
func set_remote(on: bool) -> void:
	if on == remote:
		return
	remote = on
	_end_move()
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
	face_dir = -at.basis.z
	linear_velocity = face_dir * speed
	angular_velocity = Vector3.ZERO
	_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	_net_pos = at.origin
	_net_vel = linear_velocity
	air_time = 0.0
	boosting = 0.0
	stunned = 0.0
	_kick = 0.0
	_end_move()
	reset_physics_interpolation()
	_look.face(face_dir)


## Drops whatever the button was doing.
func _end_move() -> void:
	tucked = false
	flip_angle = 0.0
	flips = 0
	_jumped = false
	_net_flip = false
	_hold = "spent" if _was_held else ""


func velocity() -> Vector3:
	return _net_vel if remote else linear_velocity


func get_speed() -> float:
	return velocity().length()


func eat_fish() -> void:
	_add_speed(fish_kick)
	did.emit("fish")


func add_snowball() -> void:
	snowballs = mini(snowballs + 1, MAX_SNOWBALLS)
	did.emit("snowball")


func start_boost(seconds: float) -> void:
	boosting = maxf(boosting, seconds)
	did.emit("boost")


func _add_speed(amount: float) -> void:
	_kick += amount
	_surge_left = 0.6


## A snowball or a snowman got us.
func spin_out() -> void:
	if stunned > 0.0 or finished:
		return
	_lose_speed(stun_time, stun_keep)
	did.emit("hit")


func _lose_speed(seconds: float, keep: float) -> void:
	stunned = seconds
	boosting = 0.0
	_kick = 0.0
	_surge_left = 0.0
	_end_move()
	linear_velocity *= keep
	_prev_intended_h *= keep


func _physics_process(delta: float) -> void:
	boosting = maxf(0.0, boosting - delta)
	stunned = maxf(0.0, stunned - delta)
	_surge_left = maxf(0.0, _surge_left - delta)
	if remote:
		_apply_net(delta)
		return
	_update_ground()
	if locked:
		steer = 0.0
		_poll(delta)
		_was_held = false
		_face(delta)
		return

	_jump_lock = maxf(0.0, _jump_lock - delta)
	var riding := grounded and _jump_lock <= 0.0
	if riding:
		if _jumped or air_time > 0.4:
			_land()
		air_time = 0.0
		_jumped = false
	else:
		air_time += delta

	var cmd := _poll(delta)
	var able := stunned <= 0.0 and not finished
	steer = float(cmd.get("steer", 0.0)) if able else 0.0
	var jump := _use_button(bool(cmd.get("action", false)), bool(cmd.get("cancel", false)), riding, able)
	if able and bool(cmd.get("throw", false)) and snowballs > 0:
		snowballs -= 1
		did.emit("throw")
	tucked = _hold == "tuck"
	if not riding:
		_turn_flip(_hold == "flip", delta)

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
	var bank := 0.0
	if jump:
		v += (ground_normal * 0.5 + Vector3.UP * 0.5).normalized() * sqrt(2.0 * gravity * jump_height)
		_jump_lock = 0.18
		_jumped = true
		did.emit("jump")
	elif riding:
		v = _slide(delta, v)
		bank = _bank_share(v.length())
	else:
		# Air steering only turns the momentum we already have; it never adds any.
		var turn := _steer(v, Vector3.UP, steer)
		if absf(turn) > 0.01:
			var h := Vector3(v.x, 0.0, v.z).rotated(Vector3.UP, -turn * turn_rate * air_steer * delta)
			v.x = h.x
			v.z = h.z

	var speed := v.length()
	var slip := slipstream if able else 0.0
	if speed > 0.1:
		var push := v / speed
		v += push * (bank * bank_accel + slip * slipstream_accel) * delta
		v += push * _kick
		if boosting > 0.0:
			v += (track_forward if speed < 4.0 else push) * boost_accel * delta
	_kick = 0.0
	surge = move_toward(surge, 1.0 if _surge_left > 0.0 else maxf(bank, slip), delta * 4.0)
	var k := drag * drag_scale * (0.35 if boosting > 0.0 else (tuck_drag if tucked else 1.0))
	v -= v * minf(k * speed * delta, 0.5)
	var limit := boost_max_speed if boosting > 0.0 else max_speed
	if v.length() > limit:
		v = v.normalized() * limit

	_prev_intended_h = Vector3(v.x, 0.0, v.z)
	linear_velocity = v
	_face(delta)


## Works out what the button is doing. True when the penguin should jump.
func _use_button(held: bool, cancelled: bool, riding: bool, able: bool) -> bool:
	var pressed := held and not _was_held
	var released := _was_held and not held
	_was_held = held
	if cancelled:
		_hold = "spent" if held else ""
		return false
	if not able:
		_hold = "spent" if held else ""
		return false
	if pressed:
		# a bump underfoot isn't a jump: pressing there is still a tuck
		_hold = "flip" if not riding and (_jumped or air_time > coyote_time) else "tuck"
	if released:
		var jump := _hold == "tuck" and _jump_lock <= 0.0 and not _jumped and (riding or air_time < coyote_time)
		_hold = ""
		return jump
	return false


## Held, a flip keeps turning; let go, it carries on (or falls back) to the nearest level.
func _turn_flip(turning: bool, delta: float) -> void:
	if turning:
		flip_angle += flip_rate * delta
	else:
		flip_angle = move_toward(flip_angle, roundf(flip_angle / TAU) * TAU, flip_level_rate * delta)
	flips = int(roundf(flip_angle / TAU))


func _land() -> void:
	var off := absf(flip_angle - roundf(flip_angle / TAU) * TAU)
	var turning := _hold == "flip"
	var done := flips
	if turning and flip_angle < flip_grace:
		# pressed just before touching down: that is a tuck
		_hold = "tuck"
		done = 0
	elif turning or off > land_tolerance:
		_lose_speed(botch_time, botch_keep)
		did.emit("botch")
		return
	flip_angle = 0.0
	flips = 0
	if stunned > 0.0 or finished:
		return
	var share := clampf((air_time - land_min_air) / maxf(0.01, land_full_air - land_min_air), 0.0, 1.0)
	if share > 0.0:
		_add_speed((land_kick + flip_kick * mini(done, 3)) * share)
	did.emit("flip" if done > 0 else "land")


## Lying on a surface: gravity has already been added to `v`; keep it in the surface, steer,
## paddle, and take friction off.
func _slide(delta: float, v: Vector3) -> Vector3:
	var n := ground_normal
	v = v.slide(n)
	# The ray reaches a little further than the body: close the gap, or a penguin coming
	# down onto the ice would hover over it.
	if _ground_gap > 0.05:
		v -= n * minf(_ground_gap * 12.0, 4.0)
	var speed := v.length()
	if speed > 0.2:
		var authority := clampf(speed / steer_ramp_speed, 0.0, 1.0) * (tuck_turn if tucked else 1.0)
		v = v.rotated(n, -_steer(v, n, steer) * turn_rate * authority * delta)
	# The paddle fades out as we reach paddle_speed: it gets a racer going (and back out of
	# a snowbank) without powering anyone along.
	var forward := track_forward.slide(n)
	if forward.length() > 0.01 and stunned <= 0.0 and not finished:
		forward = forward.normalized()
		var along := v.dot(forward)
		if along < paddle_speed:
			v += forward * paddle_accel * (1.0 - maxf(along, 0.0) / paddle_speed) * delta
	var mu := snow_friction if on_snow else ice_friction
	if finished:
		mu += finish_friction
	if stunned > 0.0:
		mu += 0.25
	var cos_t := clampf(n.dot(Vector3.UP), 0.0, 1.0)
	return v.move_toward(Vector3.ZERO, mu * gravity * cos_t * delta)


## 0..1: how much this bend is paying for where we are on its outside wall.
func _bank_share(speed: float) -> float:
	if on_snow or stunned > 0.0 or finished or speed < bank_min_speed or absf(track_bend) < bank_min_bend:
		return 0.0
	var up_the_wall := -signf(track_bend) * track_side
	return smoothstep(bank_low, bank_high, up_the_wall) * clampf(absf(track_bend) / bank_full_bend, 0.0, 1.0)


## The steering actually applied, -1..1. The stick can swing the heading up to
## steer_limit_deg off the way the track runs, so holding it over never turns a penguin
## round; one that has been knocked right round is turned back, so it can't get stuck.
func _steer(v: Vector3, n: Vector3, stick: float) -> float:
	var forward := track_forward.slide(n)
	var heading := v.slide(n)
	if forward.length() < 0.01 or heading.length() < 0.5:
		return stick
	# + when heading to the right of the track's direction
	var off := -forward.signed_angle_to(heading, n)
	if absf(off) > deg_to_rad(turn_back_deg) and not finished:
		return -signf(off)
	if stick * off > 0.0:
		return stick * clampf((deg_to_rad(steer_limit_deg) - absf(off)) / 0.25, 0.0, 1.0)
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
			ground_normal = n
			# from the capsule's lower end (0.25 below centre, radius 0.45) to the surface
			_ground_gap = (global_position - Vector3.UP * 0.25 - ground_cast.get_collision_point()).dot(n) - 0.45
			on_snow = _is_snow(ground_cast.get_collider())
			return
	grounded = false
	ground_normal = ground_normal.lerp(track_up, 0.1).normalized()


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


func _face(delta: float) -> void:
	var v := velocity()
	var flat := Vector3(v.x, 0.0, v.z)
	if flat.length() > 1.0:
		face_dir = flat.normalized()
	elif locked:
		var along := Vector3(track_forward.x, 0.0, track_forward.z)
		if along.length() > 0.5:
			face_dir = along.normalized()
	_look.update(delta)


# ---------------------------------------------------------------- remote penguins

const NET_GROUNDED := 1
const NET_BOOST := 2
const NET_STUN := 4
const NET_FINISHED := 8
const NET_LOCKED := 16
const NET_TUCK := 32
const NET_FLIP := 64
const NET_SURGE := 128

func net_flags() -> int:
	return (NET_GROUNDED if grounded else 0) | (NET_BOOST if boosting > 0.0 else 0) \
			| (NET_STUN if stunned > 0.0 else 0) | (NET_FINISHED if finished else 0) | (NET_LOCKED if locked else 0) \
			| (NET_TUCK if tucked else 0) | (NET_FLIP if _hold == "flip" else 0) | (NET_SURGE if surge > 0.3 else 0)


## A report from the machine that runs this penguin.
func net_update(position: Vector3, vel: Vector3, flags: int, balls: int) -> void:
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
	tucked = flags & NET_TUCK != 0
	_net_flip = flags & NET_FLIP != 0
	_net_surge = flags & NET_SURGE != 0
	snowballs = balls


## Between reports the penguin carries on at its last known velocity, and what's drawn
## eases toward that: a steady stream looks smooth, a late packet doesn't make it stop.
func _apply_net(delta: float) -> void:
	_net_age += delta
	var target := _net_pos + _net_vel * minf(_net_age, 0.35)
	global_position = global_position.lerp(target, 1.0 - exp(-16.0 * delta))
	ground_normal = ground_normal.lerp(track_up, clampf(delta * 8.0, 0.0, 1.0)).normalized()
	if grounded or stunned > 0.0:
		flip_angle = 0.0
	else:
		_turn_flip(_net_flip, delta)
	surge = move_toward(surge, 1.0 if _net_surge else 0.0, delta * 4.0)
	_face(delta)
