extends RigidBody3D
## A racing penguin, belly down. Physics-based (a RigidBody3D on Jolt with rotation locked):
## a thin control layer shapes linear_velocity each step, and the engine resolves the walls.
## How it looks is all in penguin_look.gd.
##
## Our own gravity pulls the penguin down the fall line of whatever it is lying on, friction
## and air drag hold it back, and steering turns its heading within the surface.
##
## On gentle ground that can be walked on (its surface says so, see surfaces.gd) a penguin
## that has slowed down gets up. On foot nothing moves it but the stick, in any direction as
## the camera sees it. Steep ground, or a surface that can't be walked on, puts it on its
## butt at the speed it had. It only ever gets onto its belly by choice (the button, a dive,
## a running jump off the start platform) or by tumbling there, and it lands the way it was
## in the air. Pulling the stick down while sliding is the brake.
##
## One button does the rest:
##   held on the ice      tuck: less drag, less grip
##   let go on the ice    jump
##   pressed on its butt  onto the belly and into a tuck (letting go doesn't jump)
##   held in the air      a trick, and then the next; let go before landing
##   tapped on foot       jump
##   held while running   dive onto the belly when let go
##   held for the start   a press of the right length at GO is a burst of speed; one held
##                        too long is a spin-out (see launch)
## Speed comes from riding high on the outside of a bend, from close behind a rival, from
## clean landings (more with flips), and a little from each fish. A flip that is still
## turning at the landing costs speed.
##
## On a row of hills (course.gd, "waves") the button does something else, and only there:
##   held      heavier: the hills' rise and fall pulls harder. Down a hill that is speed; up
##             one it costs a little more than it gave. In the air it comes down sooner.
##   let go    lighter: it keeps more speed up a hill, and flies further off the top
## Nothing is given for a press. It leaves the ground when it is too fast to follow a crest,
## and how well it lines up with the slope it comes down on decides what speed it keeps.
##
## Who drives it is one of three things:
##   controls  the player at this machine (scripts/controls.gd)
##   brain     a computer racer (scripts/ai_brain.gd)
##   remote    another machine: no physics here, just its last report, smoothed

const Look := preload("res://scripts/penguin_look.gd")
const Items := preload("res://scripts/items.gd")

const TRICKS := 3
const LAYER_WORLD := 1
const LAYER_PENGUIN := 2
## The unseen fences along the track (see course.gd).
const LAYER_FENCE := 4

@export_group("Slide")
## Downward acceleration (units/s^2).
@export var gravity: float = 19.0
## (Each surface's friction, brake and foot grip are in surfaces.gd.)
## The share of its speed it loses each second, on top of drag and friction: the physics
## engine's own damping. Replaces the project's default (the same 0.1) instead of adding to
## it, and nothing else uses it.
@export var air_slow: float = 0.1:
	set(value):
		air_slow = value
		linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		linear_damp = value
## Air drag: deceleration = drag * speed^2. Sets the top speed a slope can give.
@export var drag: float = 0.0048
## How fast the heading turns at full stick on your butt (radians/sec).
@export var turn_rate: float = 1.72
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

@export_group("Brake")
## How far down the stick is pulled before it brakes (0..1).
@export var brake_dead: float = 0.35
## The brake, full on, also takes off this share of the speed each second. Friction alone
## (the surface's "brake") is what can hold a penguin still, so steep ice only slows it.
@export var brake_drag: float = 0.45

@export_group("On foot")
## A full push runs at run_speed, a part push in proportion.
@export var run_speed: float = 3.4
@export var stick_dead: float = 0.15
## How quickly feet reach the speed asked for, stop, and steer a jump (m/s^2).
@export var foot_accel: float = 14.0
@export var foot_stop: float = 20.0
@export var foot_air_accel: float = 6.0
@export var foot_jump_height: float = 1.2
## The button let go within this long is a jump; held longer while moving at least
## dive_min_speed, a dive (seconds).
@export var tap_time: float = 0.22
@export var dive_min_speed: float = 1.8
@export var dive_speed: float = 6.5
@export var dive_hop: float = 2.4
## How long a dive keeps it on its belly, and any other fall onto it.
@export var dive_time: float = 0.9
@export var belly_time: float = 0.4

@export_group("Getting up and down")
## It gets up on slopes under stand_slope_deg below stand_speed, and goes down on slopes
## over slide_slope_deg or past drop_speed. The gaps between them stop it flickering.
@export var stand_slope_deg: float = 13.0
@export var slide_slope_deg: float = 19.0
@export var stand_speed: float = 2.4
@export var drop_speed: float = 8.0
## ...and only once it has been so for this long (seconds).
@export var stand_delay: float = 0.15
@export var slip_delay: float = 0.1
## In the air this long over ground that can't be walked on, it goes onto its belly.
@export var fall_delay: float = 0.2
## After a change, a stick still pulled down does nothing until it comes back past this,
## and walking fades in over foot_blend seconds.
@export var stick_release: float = 0.2
@export var foot_blend: float = 0.3

@export_group("Waves")
## How hard the hills' rise and fall pulls (1 is as it really would), let go, and held going
## down and up. The slope of the whole stretch always pulls as usual. Held the whole way must
## come out worse than never: wave_up must be more than wave_down.
@export var wave_light: float = 0.85
@export var wave_down: float = 1.7
@export var wave_up: float = 2.45
## Gravity in the air, let go and held. This only decides where it comes down: what it
## gains or loses on the way is kept the same as on the ground (see _fall).
@export var wave_fly_light: float = 0.85
@export var wave_fly_heavy: float = 2.4
## It follows a crest as long as that takes no more than gravity and this (m/s^2), so slow
## racers roll over every hill.
@export var wave_stick: float = 7.0
## Coming down within this angle of a downhill slope is a smooth landing (degrees). It is
## judged at its best within wave_margin seconds either way; nothing is moved.
@export var wave_smooth_deg: float = 14.0
@export var wave_margin: float = 0.12
## A smooth landing keeps all the speed. If the button was pressed since the one before, it
## also adds this for each such landing in a row, up to the cap: that is the rhythm, so
## holding all the way, or never, earns nothing.
## Any other keeps what lines up with the slope, between these shares, and starts again.
@export var wave_bonus: float = 0.3
@export var wave_cap: int = 4
## ...and only after a real flight, not a skip: at least this long (seconds).
@export var wave_min_air: float = 0.2
@export var wave_keep_most: float = 0.95
@export var wave_keep_least: float = 0.88
## A new press in the air only starts a trick this far past the last hill (metres).
@export var wave_past: float = 6.0

@export_group("Butt, tumbles and cheers")
## Drag while on its butt, against the belly's.
@export var butt_drag: float = 1.15
## A tumble ends on the belly; or, if it is slow on ground it could stand on tumble_up_at
## seconds in (when the clip is upright), standing there and then.
@export var tumble_time: float = 0.917
@export var tumble_up_at: float = 0.583
## Losing more than this much speed at once to something solid, on foot or on its butt, is
## a tumble. Well above a run or a step.
@export var bump_speed: float = 9.0
## A hit, or a botched trick, protects it until this long after it is back in control. It
## flashes all that time, and only then (penguin_look.gd).
@export var safe_time: float = 2.0
@export var cheer_time: float = 1.05
## Steering harder than this cuts a cheer short.
@export var cheer_steer: float = 0.35

@export_group("Start")
## How long the button has been held at GO: from start_early to start_late is a burst of
## speed (the best is halfway), longer is a spin-out (seconds).
@export var start_early: float = 0.5
@export var start_late: float = 1.3
## The burst's running speed and length, at the ends of the window and at its best.
@export var dash_speed_low: float = 4.2
@export var dash_speed_high: float = 5.4
@export var dash_time_low: float = 0.8
@export var dash_time_high: float = 1.5
@export var start_spin_time: float = 1.0
## A jump this close to the platform's edge (metres), landed cleanly, adds up to edge_kick.
@export var edge_near: float = 1.8
@export var edge_kick: float = 8.0

@export_group("Paddle")
## Below paddle_speed the penguin pushes itself along the track, so nobody gets stuck.
@export var paddle_accel: float = 11.0
@export var paddle_speed: float = 10.0

@export_group("Tuck and jump")
## Belly slide (button held): drag, turning, friction (slickness) and extra acceleration.
@export var tuck_drag: float = 0.62
@export var tuck_turn: float = 0.22
@export var belly_slip: float = 0.45
@export var belly_accel: float = 3.2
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
## Speed kept after a botched trick.
@export var botch_keep: float = 0.6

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
## How steeply the ground must rise toward the outside of the bend (degrees): where the
## boost starts, and where it is full.
@export var bank_low_deg: float = 19.0
@export var bank_high_deg: float = 31.0
@export var bank_min_bend: float = 0.003
@export var bank_full_bend: float = 0.012
@export var bank_min_speed: float = 10.0
## Close behind a rival (race.gd says when): acceleration.
@export var slipstream_accel: float = 4.5

@export_group("Items")
## A dash on foot: how fast, and how long for each second of a dash.
@export var foot_dash_speed: float = 6.2
@export var foot_dash_share: float = 1.4
## Small: the size it is drawn, its top speed against the usual, and how long it takes to
## change size (seconds). Its body in the physics stays the same, so it can never grow into
## the ground or a wall.
@export var small_scale: float = 0.5
@export var small_speed: float = 0.8
@export var size_time: float = 0.3
## Ice: drag, belly friction, turning, running speed and foot grip against the usual.
@export var ice_drag: float = 0.7
@export var ice_slip: float = 0.4
@export var ice_turn: float = 0.82
@export var ice_run: float = 1.4
@export var ice_grip: float = 0.6
## It flickers for this long before it ends.
@export var ice_warning: float = 1.2

@export_group("Launches")
## A launch is a set arc. It eases onto it over this long (seconds), and the stick moves it
## sideways this fast (m/s).
@export var arc_blend_time: float = 0.15
@export var arc_steer_speed: float = 4.0
## The share of the landing's set speed it lands with.
@export var arc_land_share: float = 1.0

@export_group("Timed jumps")
## On the new tracks, letting go on the slide jumps only this long before a small jump's edge
## to this long after it (seconds). Too early within that, and it waits for the edge.
@export var jump_early: float = 0.15
@export var jump_late: float = 0.08

@export_group("Boost pads")
@export var boost_accel: float = 20.0
@export var boost_max_speed: float = 64.0
@export var pad_time: float = 1.1

@export_group("Spin-out")
@export var stun_time: float = 1.333
## Speed kept when a snowball or a snowman gets you.
@export var zap_time: float = 0.917
## A circling jelly that takes a hit also keeps off others for this long (seconds).
@export var block_time: float = 0.6
## Protected for this long after getting off a shark (seconds).
@export var shark_safe: float = 1.0
@export var stun_keep: float = 0.5

@onready var ground_cast: RayCast3D = $GroundCast

# --- who and where (set by race.gd) ---
var racer_id := 0
var display_name := ""
## Its look: an id from looks.gd.
var skin := "l_0_0_0"
var controls: Node
var brain: Node
var remote := false
## Held on the grid until the start.
var locked := false
var finished := false
## The course's direction of travel here, its surface normal, its bend (1/m, + to the
## right), where we are on it, and how steeply the ground under us rises to the left
## (degrees, below 0 to the right).
var track_forward := Vector3.FORWARD
var track_up := Vector3.UP
var track_bend := 0.0
var track_s := 0.0
var track_lat := 0.0
var track_rise := 0.0
## Whether the ground here is a kind that can be walked on, and how far off the edge of the
## start platform is (metres, less than 0 past it).
var track_walk := false
var edge_gap := -INF
## 0..1: how well placed we are behind a rival.
var slipstream := 0.0
## Multiplies drag: a computer racer's pace, and the catch-up that keeps a race close.
var drag_scale := 1.0

# --- state ---
## What it holds (see items.gd; "" is nothing) and how many uses are left.
var item := ""
var uses := 0
## The number of the shrimp it is waiting to hear about, or "".
var asked_shrink := ""
var small_left := 0.0
var ice_left := 0.0
## Its jellies are out, circling it: `uses` is how many.
var jelly_out := false
## A jelly has just taken a hit for it, and whether one took the last.
var guard_left := 0.0
var blocked := false
## Seconds since a jelly stung it. Only the first zap_time of that shows; -1 is long ago.
var zapped_ago := -1.0
## On a shark: race_items.gd moves it. For how long, and whether it has held on all along.
var riding := false
var ride_age := 0.0
var ride_held := false
## Grinding on a track rail (scripts/track/track_features.gd).
var grinding := false
var _rail := {}
var _rail_s := 0.0
var _rail_speed := 0.0
var _rail_cool := 0.0
var _rail_features: Node3D
## Inside a 360-degree loop tunnel (can steer all the way around walls & ceiling).
var in_tunnel := false
var tunnel_up := Vector3.UP
var _tunnel := {}
var _tunnel_ang := 0.0
var _tunnel_ang_v := 0.0
var _boost_jump_cool := 0.0
## The stick was up at the last step: a thrown jelly goes ahead.
var aim_ahead := false
## How big it is drawn, 1 being the usual.
var size := 1.0
var boosting := 0.0
var stunned := 0.0
var grounded := false
## The settings of the surface underneath (surfaces.gd), and whether it's a rough one.
var surface: Dictionary = {"walk": false, "friction": 0.035, "brake": 0.25, "foot_grip": 0.5}
var rough := false
var on_foot := false
## The course, for the shape of its hills (set by race.gd).
var course: Node3D
## The button is working the hills.
var waving := false
## Smooth landings in a row.
var smooth_run := 0
## The last landing on the hills: how far off the slope (degrees), and what it kept.
var last_landing := Vector2.ZERO
var on_butt := false
var tumbling := false
## Which of the three tricks, while flip_angle is turning.
var trick := 0
var cheer_left := 0.0
## Which jump-cheer look-back variation is playing (0..3).
var cheer_style := 0
var _last_cheer_style := -1
## Protected for this long (seconds): the one thing that decides it, and what the flash
## shows.
var safe_left := 0.0
## Riding a launch's set arc, and how long is left of it (seconds).
var arc := false
var arc_left := 0.0
var _arc_time := 0.0
var _arc_off := Vector3.ZERO
## How high the body is above the ground here (set by race.gd).
var ground_clear := 0.0
## 0..1, sliding only.
var braking := 0.0
## How long the button has been held on the start line.
var rev := 0.0
## The start's burst of speed.
var dashing := false
var air_time := 0.0
var tucked := false
var flip_angle := 0.0
## Level flips so far in this jump, and target angle for tap-to-trick spins.
var flips := 0
var _trick_target := 0.0
## 0..1: gaining speed just now (a bank, a slipstream, a landing, a fish).
var surge := 0.0
var steer := 0.0
var face_dir := Vector3.FORWARD
var ground_normal := Vector3.UP
## Something happened this step, for the race, the sound and the HUD: fish, item,
## boost, hit, jump, land, flip, botch, use (the item button), dive, ice, start_boost, slip (a start held too
## long), edge (the jump off the platform), belly (chosen, from its butt), smooth and
## rough (landings on the hills), crest (leaving one).
signal did(what: String)

## penguin_look.gd
var look: Node
var _kick := 0.0
var _surge_left := 0.0
var _jumped := false
## What the button is doing: "", "tuck", "flip", "foot" (a jump or a dive), "carried" (the
## press that took it from its butt to its belly: a tuck, but no jump), "wave" (heavier, on the
## hills), or "spent" (nothing until it is let go).
var _hold := ""
var _hold_time := 0.0
var _mode_clock := 0.0
var _belly_left := 0.0
var _down_blocked := false
var _foot_share := 0.0
var _dash_left := 0.0
var _dash_speed := 0.0
var _slip_left := 0.0
var _edge_share := 0.0
var _rev_on := false
var _tumble_judged := false
## On the hills' surface rules, and off the ground by them; the velocity last asked for.
var _on_waves := false
var _flying := false
var _last_v := Vector3.ZERO
var _wave_pressed := false
var _finish_cheered := false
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
var _net_trick := 0
var _net_surge := false
var _net_turn := 0.0
var _last_heading := Vector3.ZERO


func _ready() -> void:
	add_to_group(&"penguin")
	air_slow = air_slow  # (its first value doesn't go through the setter)
	gravity_scale = 0.0
	lock_rotation = true
	can_sleep = false
	# CCD makes a fast body snag on convex lips; not needed at these speeds.
	continuous_cd = false
	collision_layer = LAYER_PENGUIN
	collision_mask = LAYER_WORLD | LAYER_PENGUIN | LAYER_FENCE
	ground_cast.collision_mask = LAYER_WORLD
	face_dir = -global_transform.basis.z
	look = Look.new()
	add_child(look)
	look.setup(self)


## Hand this penguin to another machine, or take it back. A remote penguin is a picture:
## frozen, and nothing can bump into it.
func set_remote(on: bool) -> void:
	if on == remote:
		return
	if riding:
		riding = false
		if not on:
			spend_item()
	remote = on
	asked_shrink = ""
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
	var ghost := remote or arc or riding or grinding
	freeze = remote or locked or _slip_left > 0.0
	collision_layer = 0 if ghost else LAYER_PENGUIN
	collision_mask = 0 if ghost else (LAYER_WORLD | LAYER_PENGUIN | LAYER_FENCE)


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
	_slip_left = 0.0
	_dash_left = 0.0
	if riding:
		riding = false
		spend_item()
	look.end_shark()
	if zapped_ago >= 0.0:
		zapped_ago = maxf(zapped_ago, zap_time)
	arc = false
	on_foot = false
	on_butt = true
	cheer_left = 0.0
	_mode_clock = 0.0
	_down_blocked = false
	_end_move()
	_refresh_body()
	# or for one step it would still go by the ground it was on before
	ground_cast.force_raycast_update()
	_update_ground()
	reset_physics_interpolation()
	look.face(face_dir)


## Drops whatever the button was doing.
func _end_move() -> void:
	tucked = false
	flip_angle = 0.0
	flips = 0
	_trick_target = 0.0
	tumbling = false
	if grinding:
		grinding = false
		_rail = {}
		_rail_cool = 0.5
	in_tunnel = false
	tunnel_up = Vector3.UP
	_tunnel = {}
	_tunnel_ang = 0.0
	_tunnel_ang_v = 0.0
	smooth_run = 0
	_flying = false
	_on_waves = false
	_jumped = false
	_edge_share = 0.0
	_net_flip = false
	_hold = "spent" if _was_held else ""


## Launched. race.gd says where it is every step with follow_arc(), until end_arc(). It
## can't be pushed on the way, and it's on its butt if it was on foot.
func begin_arc(at: Vector3) -> void:
	_arc_off = global_position - at
	_arc_time = 0.0
	arc = true
	if on_foot:
		on_foot = false
		on_butt = true
		_mode_clock = 0.0
	tucked = false
	flip_angle = 0.0
	flips = 0
	_flying = false
	_on_waves = false
	waving = false
	_jumped = true
	_edge_share = 0.0
	_jump_lock = 0.0
	_hold = "spent" if _was_held else ""
	_refresh_body()
	did.emit("launched")


func follow_arc(at: Vector3, speed: Vector3, left: float, delta: float) -> void:
	_arc_time += delta
	arc_left = left
	global_position = at + _arc_off * (1.0 - smoothstep(0.0, 1.0, _arc_time / maxf(0.01, arc_blend_time)))
	linear_velocity = speed


## Down: it carries on along the ground, and an unfinished trick is judged as usual.
func end_arc(at: Vector3, speed: Vector3, up: Vector3) -> void:
	arc = false
	arc_left = 0.0
	speed *= arc_land_share
	global_position = at
	linear_velocity = speed
	ground_normal = up
	_prev_intended_h = Vector3(speed.x, 0.0, speed.z)
	_last_v = speed
	_refresh_body()
	ground_cast.force_raycast_update()


func _ride_arc(delta: float) -> void:
	grounded = false
	air_time += delta
	_dash_left = 0.0
	dashing = false
	_end_tumble(false)
	var cmd := _poll(delta)
	var able := stunned <= 0.0 and not finished and not is_zapped()
	aim_ahead = (cmd.get("stick", Vector2.ZERO) as Vector2).y < -0.5
	_use_button(bool(cmd.get("action", false)), bool(cmd.get("cancel", false)), false, able, delta)
	steer = clampf(_read_stick(cmd).x, -1.0, 1.0) if able else 0.0
	braking = 0.0
	if able and bool(cmd.get("throw", false)) and item != "":
		did.emit("use")
	_turn_flip(_hold == "flip", delta)
	surge = move_toward(surge, 0.0, delta * 4.0)
	_kick = 0.0
	_face(delta)


## On its feet at once (the start, or put back on the track somewhere flat).
func stand() -> void:
	on_foot = true
	on_butt = false
	tumbling = false
	braking = 0.0
	_mode_clock = 0.0
	_foot_share = 1.0


## GO. What happens depends on how long the button has been held.
func launch() -> void:
	var held := rev
	rev = 0.0
	_rev_on = false
	_hold = "spent" if _was_held else ""
	if held > start_late:
		# slipping on the spot: it can't be pushed, or push anyone
		_slip_left = start_spin_time
		stunned = start_spin_time
		set_locked(false)
		did.emit("slip")
		return
	set_locked(false)
	if held >= start_early:
		var best := 1.0 - absf(held - (start_early + start_late) * 0.5) / maxf(0.01, (start_late - start_early) * 0.5)
		_dash_speed = lerpf(dash_speed_low, dash_speed_high, best)
		_dash_left = lerpf(dash_time_low, dash_time_high, best)
		did.emit("start_boost")


func velocity() -> Vector3:
	return _net_vel if remote else linear_velocity


func get_speed() -> float:
	return velocity().length()


func give_item(id: String, count: int) -> void:
	item = id
	uses = count
	jelly_out = false
	asked_shrink = ""
	did.emit("item")
	cheer()


## One use gone, and the item with the last.
func spend_item() -> void:
	uses -= 1
	if uses <= 0:
		uses = 0
		item = ""
		jelly_out = false
		asked_shrink = ""


## A burst of speed the way it is going; running, if it is on foot.
func dash(seconds: float) -> void:
	if on_foot:
		_dash_speed = foot_dash_speed
		_dash_left = maxf(_dash_left, seconds * foot_dash_share)
		did.emit("boost")
	else:
		start_boost(seconds)


func is_ice() -> bool:
	return ice_left > 0.0


func can_shrink() -> bool:
	return not finished and not riding and ice_left <= 0.0 and small_left <= 0.0 and safe_left <= 0.0


## Half size for a while. Not if it's ice or protected, and one that's already small gets
## no longer. It isn't a hit, so it protects from nothing.
func shrink(seconds: float) -> void:
	if can_shrink():
		small_left = seconds
		did.emit("small")


func turn_to_ice(seconds: float) -> void:
	small_left = 0.0
	ice_left = seconds
	did.emit("ice")


## A pufferfish's blast, or an ice racer: over it goes, unless it's ice, down or safe.
func knock_over() -> bool:
	if not _can_be_hit() or _block():
		return false
	_tumble(stun_keep)
	_protect(tumble_time)
	did.emit("hit")
	return true


func start_boost(seconds: float) -> void:
	boosting = maxf(boosting, seconds)
	did.emit("boost")


func _add_speed(amount: float) -> void:
	_kick += amount
	_surge_left = 0.6


## Something got us. False if it couldn't. On the belly it spins there; on foot or on its
## butt it tumbles. Jellies don't help against what's part of the track (`stoppable` false).
func spin_out(stoppable := true) -> bool:
	if not _can_be_hit() or (stoppable and _block()):
		return false
	if on_foot or on_butt:
		_tumble(stun_keep)
		_protect(tumble_time)
	else:
		_lose_speed(stun_time, stun_keep)
		_protect(stun_time)
	did.emit("hit")
	return true


## Stung by a jelly. It keeps the pose it was in, and is protected from now on. False if
## it couldn't be.
func zap() -> bool:
	if not _can_be_hit() or _block():
		return false
	_lose_speed(0.0, stun_keep)
	cheer_left = 0.0
	zapped_ago = 0.0
	safe_left = zap_time + safe_time
	did.emit("hit")
	return true


func is_zapped() -> bool:
	return zapped_ago >= 0.0 and zapped_ago < zap_time


## A circling jelly takes the hit.
func _block() -> bool:
	blocked = jelly_out and uses > 0
	if blocked:
		spend_item()
		guard_left = block_time
		did.emit("blocked")
	return blocked


## Can anything hit it at all just now? (For whoever asks before touching it.)
func can_be_hit() -> bool:
	return _can_be_hit()


## Onto a shark. Nothing can hurt it until after end_ride().
func start_ride() -> void:
	_end_move()
	boosting = 0.0
	_dash_left = 0.0
	dashing = false
	braking = 0.0
	cheer_left = 0.0
	waving = false
	riding = true
	ride_age = 0.0
	ride_held = true
	_refresh_body()
	did.emit("shark")


## Off it, at the speed it's going and the way it was before: never onto its belly by itself.
func end_ride() -> void:
	if not riding:
		return
	riding = false
	spend_item()
	if on_foot and (linear_velocity.length() > drop_speed or not bool(surface["walk"])):
		on_foot = false
		on_butt = true
	safe_left = maxf(safe_left, shark_safe)
	_jumped = false
	_jump_lock = 0.0
	air_time = 0.0
	_mode_clock = 0.0
	_belly_left = belly_time
	_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	_last_v = linear_velocity
	_refresh_body()


func _on_shark(delta: float) -> void:
	var cmd := _poll(delta)
	_was_held = bool(cmd.get("action", false))
	_hold = "spent" if _was_held else ""
	# once it has let go, it can't get back on
	ride_held = ride_held and bool(cmd.get("hold", false))
	air_time = 0.0
	_dash_left = 0.0
	surge = move_toward(surge, 1.0, delta * 4.0)
	_face(delta)


func _can_be_hit() -> bool:
	return not riding and guard_left <= 0.0 and safe_left <= 0.0 and ice_left <= 0.0 and not finished and not locked and _slip_left <= 0.0


## Protected from a hit that puts it down for `down` seconds. Protection it already has is
## never made longer, so a botched trick can't be used to keep it.
func _protect(down: float) -> void:
	if safe_left <= 0.0:
		safe_left = down + safe_time


## Rolls over, keeping `keep` of its speed. That is all a tumble costs.
func _tumble(keep: float) -> void:
	_lose_speed(tumble_time, keep)
	on_foot = false
	on_butt = false
	tumbling = true
	_tumble_judged = false


## A quick joyful jump-cheer (with 4 look-back variations while sliding). Changes nothing about physics.
func cheer() -> void:
	if stunned <= 0.0 and not tumbling and not is_zapped() and not riding and not locked:
		var pick := randi() % 4
		if pick == _last_cheer_style:
			pick = (pick + 1 + randi() % 3) % 4
		_last_cheer_style = pick
		cheer_style = pick
		cheer_left = cheer_time
		did.emit("cheer")


## Snap onto a grind rail (called by race.gd when passing near one).
func start_grind(features: Node3D, rail: Dictionary, along: float) -> void:
	if grinding or _rail_cool > 0.0 or locked or finished or arc or riding or tumbling or stunned > 0.0 or is_zapped():
		return
	_end_move()
	grinding = true
	on_foot = false
	on_butt = false
	_rail_features = features
	_rail = rail
	_rail_s = along
	_rail_speed = clampf(maxf(linear_velocity.length() + 4.0, 28.0), 26.0, 48.0)
	_refresh_body()
	did.emit("edge")


func _ride_rail(delta: float) -> void:
	if _rail_features == null or _rail.is_empty():
		_leave_rail(false)
		return
	var cmd := _poll(delta)
	var held := bool(cmd.get("action", false))
	var pressed := held and not _was_held
	_was_held = held
	var stick := _read_stick(cmd)
	steer = clampf(stick.x, -1.0, 1.0)
	braking = 0.0
	_rail_speed = minf(_rail_speed + 9.5 * delta, 48.0)
	_rail_s += _rail_speed * delta
	var sample: Dictionary = _rail_features.sample_rail(_rail, _rail_s)
	var rpos: Vector3 = sample["pos"]
	var rfwd: Vector3 = sample["forward"]
	var rup: Vector3 = sample["up"]
	global_position = rpos + rup * 0.72
	linear_velocity = rfwd * _rail_speed
	_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	_last_v = linear_velocity
	grounded = true
	ground_normal = rup
	face_dir = rfwd
	surge = move_toward(surge, 1.0, delta * 5.0)
	if pressed or bool(sample["done"]):
		_leave_rail(true)


func _leave_rail(with_hop: bool) -> void:
	var rfwd := face_dir
	var rup := ground_normal
	var spd := maxf(_rail_speed, 24.0)
	grinding = false
	_rail = {}
	_rail_cool = 0.55
	on_butt = true
	_refresh_body()
	if with_hop:
		linear_velocity = rfwd * (spd + 4.0) + rup * 8.2
		_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		_jumped = true
		_jump_lock = 0.22
		grounded = false
		_add_speed(3.5)
		did.emit("jump")
		cheer()


## Driven by race.gd each physics step inside a 360-degree loop tunnel.
func update_tunnel(features: Node3D, tunnel: Dictionary, s: float, delta: float) -> void:
	if tunnel.is_empty() or grinding or arc or riding or locked or on_foot:
		if in_tunnel:
			in_tunnel = false
			tunnel_up = Vector3.UP
			_tunnel = {}
			_tunnel_ang = 0.0
			_tunnel_ang_v = 0.0
		return
	var speed := linear_velocity.length()
	if not in_tunnel:
		in_tunnel = true
		_tunnel = tunnel
		var radius := float(tunnel["radius"])
		_tunnel_ang = clampf(asin(clampf(track_lat / maxf(radius, 1.0), -0.92, 0.92)), -1.1, 1.1)
		_tunnel_ang_v = 0.0
	var want_v := steer * (2.6 if on_butt else 1.7) * clampf(speed / 12.0, 0.0, 1.25)
	# If too slow near the ceiling, gently slide back toward the bottom so you never get stuck!
	if speed < 14.0 and absf(_tunnel_ang) > 0.7:
		want_v -= sin(_tunnel_ang) * 2.2
	_tunnel_ang_v = lerpf(_tunnel_ang_v, want_v, clampf(delta * 7.0, 0.0, 1.0))
	_tunnel_ang = wrapf(_tunnel_ang + _tunnel_ang_v * delta, -PI, PI)
	var frame: Dictionary = features.tunnel_frame(tunnel, s, _tunnel_ang, 0.72)
	var t_up: Vector3 = frame["up"]
	var t_pos: Vector3 = frame["pos"]
	var t_fwd: Vector3 = frame["forward"]
	tunnel_up = t_up
	if absf(_tunnel_ang) > 0.16 and not _jumped and _jump_lock <= 0.0:
		# Smoothly hug the cylindrical tunnel wall/ceiling all the way 360 degrees around!
		global_position = global_position.lerp(t_pos, clampf(delta * 18.0, 0.0, 1.0))
		ground_normal = t_up
		grounded = true
		var fwd_spd := maxf(linear_velocity.dot(t_fwd), 16.0)
		if not on_butt:
			fwd_spd = minf(fwd_spd + (belly_accel + 2.0) * delta, max_speed)
		linear_velocity = t_fwd * fwd_spd + (frame["right"] as Vector3) * (_tunnel_ang_v * float(tunnel["radius"]) * 0.45)
		_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		_last_v = linear_velocity


## Big arcade jump ramp launch (high sweeping air for chaining tricks!).
func boost_jump(fwd: Vector3, up: Vector3, launch_v: float, kick_v: float, boost_secs: float) -> void:
	if _boost_jump_cool > 0.0 or locked or arc or riding or grinding:
		return
	_boost_jump_cool = 0.65
	var f := fwd.normalized()
	var u := up.normalized()
	var spd := maxf(linear_velocity.length() + kick_v, 34.0)
	# Lift slightly off the ramp deck so floor adhesion never eats the takeoff impulse!
	global_position += u * 0.45
	linear_velocity = f * minf(spd, boost_max_speed + 6.0) + u * launch_v
	_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	_last_v = linear_velocity
	grounded = false
	on_foot = false
	_jumped = true
	_jump_lock = 0.36
	start_boost(boost_secs)
	did.emit("launched")
	cheer()


## Floating boost ring turbo surge (works in mid-air or on the ground!).
func boost_ring(fwd: Vector3, kick_v: float, boost_secs: float) -> void:
	if locked or arc or riding:
		return
	var f := fwd.normalized() if fwd.length_squared() > 0.01 else face_dir
	var cur := linear_velocity
	var horiz := cur.slide(Vector3.UP)
	var spd := clampf(horiz.length() + kick_v, 32.0, boost_max_speed + 8.0)
	linear_velocity = f * spd + Vector3.UP * maxf(cur.y, 2.5 if not grounded else 0.0)
	_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	_last_v = linear_velocity
	start_boost(boost_secs)
	did.emit("boost")
	cheer()


## Moving water current / conveyor belt push along the track.
func push_current(fwd: Vector3, accel: float, delta: float) -> void:
	if locked or arc or riding or grinding or not grounded:
		return
	var f := fwd.normalized()
	linear_velocity += f * accel * delta
	var h := linear_velocity.slide(ground_normal)
	var cap := boost_max_speed + 4.0
	if h.length() > cap:
		linear_velocity = h.normalized() * cap + ground_normal * linear_velocity.dot(ground_normal)
	_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	surge = move_toward(surge, 0.85, delta * 4.0)


## Bonked sideways out of the way by a much faster racer passing close by.
func bonk(push: Vector3, power := 1.0) -> void:
	if locked or finished or arc or riding or is_zapped():
		return
	var up := ground_normal if grounded else Vector3.UP
	var shove := push.slide(up)
	if shove.length_squared() < 0.01:
		shove = push
	linear_velocity += shove + up * lerpf(1.6, 2.6, clampf(power, 0.0, 1.0))
	_prev_intended_h = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	did.emit("bonk")


## Seconds until it comes down, if it is in the air.
func time_to_land() -> float:
	if arc:
		return arc_left
	var up := velocity().dot(track_up)
	var pull := maxf(gravity * track_up.y, 1.0)
	return (up + sqrt(maxf(0.0, up * up + 2.0 * pull * maxf(ground_clear, 0.0)))) / pull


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
	safe_left = maxf(0.0, safe_left - delta)
	cheer_left = maxf(0.0, cheer_left - delta)
	guard_left = maxf(0.0, guard_left - delta)
	if zapped_ago >= 0.0:
		# kept for longer than it shows, so nothing that arrives late can start it again
		zapped_ago += delta
		if zapped_ago > zap_time + safe_time:
			zapped_ago = -1.0
	if not remote:
		small_left = maxf(0.0, small_left - delta)
		ice_left = maxf(0.0, ice_left - delta)
	size = move_toward(size, small_scale if small_left > 0.0 else 1.0, delta * (1.0 - small_scale) / maxf(0.01, size_time))
	if remote:
		_apply_net(delta)
		return
	_update_ground()
	if riding:
		_on_shark(delta)
		return
	if arc:
		_ride_arc(delta)
		return
	if locked or _slip_left > 0.0:
		_wait(delta)
		return

	_jump_lock = maxf(0.0, _jump_lock - delta)
	_rail_cool = maxf(0.0, _rail_cool - delta)
	_boost_jump_cool = maxf(0.0, _boost_jump_cool - delta)
	if grinding:
		_ride_rail(delta)
		return
	_belly_left = maxf(0.0, _belly_left - delta)
	_dash_left = maxf(0.0, _dash_left - delta)
	dashing = _dash_left > 0.0 and on_foot
	var riding := grounded and _jump_lock <= 0.0
	_enter_waves()
	if _on_waves:
		riding = _touching_wave(riding, delta)
	if not riding:
		air_time += delta
	_end_tumble(riding)
	_change_mode(delta, riding)
	if riding:
		if _jumped or air_time > 0.4:
			_land()
		air_time = 0.0
		_jumped = false

	var cmd := _poll(delta)
	var able := stunned <= 0.0 and not finished and not is_zapped()
	aim_ahead = (cmd.get("stick", Vector2.ZERO) as Vector2).y < -0.5
	var stick := _read_stick(cmd) if able else Vector2.ZERO
	var press := _use_button(bool(cmd.get("action", false)), bool(cmd.get("cancel", false)), riding, able, delta)
	steer = 0.0 if on_foot else clampf(stick.x, -1.0, 1.0)
	braking = 0.0 if on_foot else clampf((stick.y - brake_dead) / (1.0 - brake_dead), 0.0, 1.0)
	if able and bool(cmd.get("throw", false)) and item != "":
		did.emit("use")
		if riding:
			return
	if riding and not on_foot and able and not tumbling:
		if _hold == "tuck" or _hold == "wave":
			on_butt = false
		elif _belly_left <= 0.0:
			on_butt = true
	tucked = not on_foot and not on_butt and (_hold == "tuck" or _hold == "carried" or _hold == "wave")
	if not riding:
		_turn_flip(_hold == "flip", delta)
	if stunned > 0.0 or tumbling or _hold == "flip" or is_zapped():
		cheer_left = 0.0
	if finished and not _finish_cheered and linear_velocity.length() < 0.5:
		_finish_cheered = true
		cheer_left = cheer_time

	var v := linear_velocity
	# Anti-snag: if an edge just ate our horizontal momentum (a big single-step drop while
	# grounded and moving fast) and there's no real wall ahead, restore it.
	var cur_h := Vector3(v.x, 0.0, v.z)
	if (on_foot or on_butt) and stunned <= 0.0 and not finished and safe_left <= 0.0 and ice_left <= 0.0 \
			and _prev_intended_h.length() - cur_h.length() > bump_speed and _wall_ahead(_prev_intended_h):
		_tumble(1.0)
		_protect(tumble_time)
		did.emit("hit")
	elif grounded and not on_foot and not _on_waves and stunned <= 0.0 and _prev_intended_h.length() > 3.0 \
			and cur_h.length() < _prev_intended_h.length() * 0.55 \
			and not _wall_ahead(_prev_intended_h):
		v.x = _prev_intended_h.x
		v.z = _prev_intended_h.z

	if _on_waves and riding:
		v = _follow_wave(v, delta)
	elif _on_waves or _hold == "wave":
		v = _fall(v, delta)
	else:
		v.y -= gravity * delta
	var bank := 0.0
	if press == "jump" and on_foot:
		v.y = sqrt(2.0 * gravity * foot_jump_height)
		_jump_lock = 0.18
		_jumped = true
		# the nearer the platform's edge, the more a clean landing is worth
		_edge_share = clampf(1.0 - edge_gap / edge_near, 0.0, 1.0) if edge_gap > -0.8 and edge_gap < edge_near else 0.0
		did.emit("jump")
		# off the edge of the start platform at a run, it's a dive
		if _edge_share > 0.0 and Vector2(v.x, v.z).length() > dive_min_speed:
			_go_down(belly_time)
	elif press == "dive":
		_go_down(dive_time)
		var ahead := Vector3(v.x, 0.0, v.z).normalized() * maxf(dive_speed, Vector2(v.x, v.z).length())
		v = ahead + Vector3.UP * dive_hop
		_jump_lock = 0.18
		did.emit("dive")
	elif press == "jump":
		v += (ground_normal * 0.5 + Vector3.UP * 0.5).normalized() * sqrt(2.0 * gravity * jump_height)
		_jump_lock = 0.18
		_jumped = true
		did.emit("jump")
	elif on_foot:
		v = _walk(delta, v, stick, cmd.get("view", track_forward), riding)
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
	var slip := slipstream if able and not on_foot else 0.0
	if on_foot:
		_kick = 0.0
	if speed > 0.1:
		var push := v / speed
		v += push * (bank * bank_accel + slip * slipstream_accel) * delta
		v += push * _kick
		if boosting > 0.0:
			v += (track_forward if speed < 4.0 else push) * boost_accel * delta
	_kick = 0.0
	surge = move_toward(surge, 1.0 if _surge_left > 0.0 else maxf(bank, slip), delta * 4.0)
	var k := drag * drag_scale * (butt_drag if on_butt else 1.0) * (ice_drag if ice_left > 0.0 else 1.0) \
			* (1.0 / (small_speed * small_speed) if small_left > 0.0 else 1.0) * (0.35 if boosting > 0.0 else (tuck_drag if not on_butt and _hold != "wave" else 1.0))
	v -= v * minf(k * speed * delta, 0.5)
	v -= v * minf(braking * brake_drag * delta, 0.5) * (1.0 if riding else 0.0)
	var limit := boost_max_speed if boosting > 0.0 else max_speed
	if v.length() > limit:
		v = v.normalized() * limit

	_prev_intended_h = Vector3(v.x, 0.0, v.z)
	_last_v = v
	linear_velocity = v
	_face(delta)


## Works out whether the hills' rules are on. The button's only start on the belly, once any
## trick is over; a button already held just carries on, as a hold instead of a tuck.
func _enter_waves() -> void:
	var here: bool = course != null and not course.waves_at(track_s).is_empty()
	var was := _on_waves
	# a flight that began on the hills ends by their rules, wherever it comes down
	_on_waves = (here or (was and _flying)) and not on_foot
	if _on_waves and not was:
		_flying = not grounded
	if not _on_waves and (grounded or on_foot):
		_flying = false
	var free := absf(flip_angle) < 0.05 and _hold != "flip"
	waving = _on_waves and here and not tumbling and free
	if waving and (_hold == "tuck" or _hold == "carried"):
		_hold = "wave"
	if not here:
		if _hold == "wave" and (on_foot or (grounded and not _flying and _jump_lock <= 0.0)):
			# back on the ordinary slide: an ordinary tuck, so letting go now would jump
			_hold = "tuck" if not on_foot else "spent"
		if grounded and not _flying:
			smooth_run = 0


## On the hills: is it on the ground? It leaves when following the crest would take more
## than gravity (and a little grip), and lands when it would otherwise go through.
func _touching_wave(near: bool, delta: float) -> bool:
	if grounded:
		# the real curve, not the flat pieces of the mesh under the ray
		ground_normal = course.normal_at(track_s, track_lat)
		_ground_gap = (global_position - Vector3.UP * 0.25 - ground_cast.get_collision_point()).dot(ground_normal) - 0.45
	if _flying:
		if not near or _last_v.dot(ground_normal) > 0.0 or _ground_gap + _last_v.dot(ground_normal) * delta > 0.03:
			return false
		_flying = false
		if absf(flip_angle) < 0.05 and _hold != "flip":
			_land_on_wave()
			air_time = 0.0
			_jumped = false
		return true
	if not near:
		_flying = true
		return false
	var along := linear_velocity.slide(ground_normal)
	var ahead := along.dot(track_forward)
	var shape: Vector3 = course.wave_shape(track_s)
	var needed := ahead * ahead * -shape.z / pow(1.0 + shape.y * shape.y, 1.5)
	if needed > gravity * _wave_weight(-1.0) * ground_normal.y + wave_stick:
		_flying = true
		did.emit("crest")
		return false
	return true


## How hard the hills pull, going down (1) or up (-1).
func _wave_weight(way: float) -> float:
	if not waving:
		return 1.0
	if _hold != "wave":
		return wave_light
	return wave_down if way > 0.0 else wave_up


## On the ground: turned along the curve with no loss, and pulled by gravity along it. Only
## the part that comes from the hills, not the slope of the whole stretch, is made stronger
## or weaker.
func _follow_wave(v: Vector3, delta: float) -> Vector3:
	var n := ground_normal
	var along := v.slide(n)
	if along.length() > 0.1:
		v = along.normalized() * v.length()
	else:
		v = along
	var pull := (Vector3.DOWN * gravity).slide(n)
	var heading := track_forward.slide(n).normalized()
	var level := heading.slide(track_up).normalized()
	var hill := Vector3.DOWN.dot(heading) * gravity - Vector3.DOWN.dot(level) * gravity
	var facing := signf(v.dot(heading)) if absf(v.dot(heading)) > 0.1 else 1.0
	return v + (pull + heading * hill * (_wave_weight(hill * facing) - 1.0)) * delta


## In the air. Heavier or lighter moves where it comes down, but it must not be a way to get
## more out of the slope of the whole stretch, or out of a hill, than the ground gives. So
## whatever the changed weight would add or take beyond that is put right along the way it's
## going, which leaves its direction alone.
func _fall(v: Vector3, delta: float) -> Vector3:
	var heavy := _hold == "wave"
	if not waving and not heavy:
		return v + Vector3.DOWN * gravity * delta
	var weight := wave_fly_heavy if heavy else wave_fly_light
	var speed := v.length()
	if speed > 1.0:
		var stretch := v.dot(track_forward) * track_forward.y
		var hill := v.y - stretch
		var worth := (wave_down if hill < 0.0 else wave_up) if heavy else wave_light
		v += v / speed * (gravity * (weight * v.y - stretch - worth * hill) / speed) * delta
	return v + Vector3.DOWN * gravity * weight * delta


## Lands on the hills with the velocity it had in the air. Never a tumble.
func _land_on_wave() -> void:
	var speed := _last_v.length()
	if speed < 0.5:
		return
	var off := rad_to_deg(asin(clampf(-_last_v.dot(ground_normal) / speed, -1.0, 1.0)))
	var best := INF
	# past the last hill there is no right side to land on: lining up is enough
	var past: bool = course.waves_at(track_s).is_empty()
	for late: float in [0.0, -1.0, -0.5, 0.5, 1.0]:
		var spot: float = track_s + late * wave_margin * speed
		if past or course.wave_shape(spot).y < -0.02:
			best = minf(best, absf(rad_to_deg(asin(clampf(-_last_v.dot(course.normal_at(spot, track_lat)) / speed, -1.0, 1.0)))))
	var keep := 1.0
	if best <= wave_smooth_deg:
		var earned := _wave_pressed and waving and not past and air_time >= wave_min_air
		if earned:
			smooth_run = mini(smooth_run + 1, wave_cap)
		# (only ever up to what a boost can reach)
		speed = minf(speed + (wave_bonus * smooth_run if earned else 0.0), maxf(speed, boost_max_speed))
		if earned:
			did.emit("smooth")
			_wave_pressed = false
	else:
		smooth_run = 0
		_wave_pressed = false
		keep = clampf(cos(deg_to_rad(off)), wave_keep_least, wave_keep_most)
		did.emit("rough")
	last_landing = Vector2(off, keep)
	var along := _last_v.slide(ground_normal)
	if along.length() > 0.1:
		linear_velocity = along.normalized() * speed * keep
	if keep == 1.0 and smooth_run > 0:
		_surge_left = 0.5


## Held on the start line (or slipping there): only the button is watched.
func _wait(delta: float) -> void:
	var cmd := _poll(delta)
	var held := bool(cmd.get("action", false))
	steer = 0.0
	braking = 0.0
	if locked:
		if bool(cmd.get("cancel", false)) or not held:
			_rev_on = false
		elif not _was_held:
			_rev_on = true
		rev = rev + delta if _rev_on else 0.0
	else:
		_slip_left -= delta
		if not held:
			_hold = ""
		if _slip_left <= 0.0:
			_refresh_body()
			linear_velocity = Vector3.ZERO
	_was_held = held
	_face(delta)


## The stick (x right, y down). One still pulled down after getting up or going down is
## ignored until it comes back, so it can't brake or walk backward by accident.
func _read_stick(cmd: Dictionary) -> Vector2:
	var stick: Vector2 = cmd.get("stick", Vector2.ZERO)
	if _down_blocked:
		if stick.y < stick_release:
			_down_blocked = false
		else:
			stick.y = 0.0
	return stick


## Gets up, or sits down, when the ground and the speed call for it. Never onto the belly.
func _change_mode(delta: float, riding: bool) -> void:
	var speed := linear_velocity.length()
	var change := false
	var wait := 0.0
	if on_foot:
		change = riding and (ground_normal.y < cos(deg_to_rad(slide_slope_deg)) or speed > drop_speed or not bool(surface["walk"]))
		wait = slip_delay if bool(surface["walk"]) else 0.0
	else:
		change = riding and stunned <= 0.0 and not finished and _belly_left <= 0.0 and speed < stand_speed and _can_stand()
		wait = stand_delay
	_mode_clock = _mode_clock + delta if change else 0.0
	if not change or _mode_clock < wait:
		return
	if on_foot:
		on_foot = false
		on_butt = true
		_belly_left = belly_time
		_dash_left = 0.0
	else:
		_get_up()
	_mode_clock = 0.0
	_down_blocked = true
	if _was_held and _hold != "flip":
		_hold = "spent"


func _can_stand() -> bool:
	return bool(surface["walk"]) and ground_normal.y > cos(deg_to_rad(stand_slope_deg))


func _get_up() -> void:
	on_foot = true
	on_butt = false
	boosting = 0.0
	_foot_share = 0.0
	_down_blocked = true


## A tumble ends on its feet if it can, halfway through, or on its belly.
func _end_tumble(riding: bool) -> void:
	if not tumbling:
		return
	if not _tumble_judged and tumble_time - stunned >= tumble_up_at:
		_tumble_judged = true
		if riding and _can_stand() and linear_velocity.length() < stand_speed:
			tumbling = false
			stunned = 0.0
			# back in control early: what is left counts from now, and never gets longer
			safe_left = minf(safe_left, safe_time)
			_get_up()
			return
	if stunned <= 0.0:
		tumbling = false
		_belly_left = belly_time


func _go_down(seconds: float) -> void:
	on_foot = false
	on_butt = false
	_belly_left = seconds
	_mode_clock = 0.0
	_down_blocked = true
	_dash_left = 0.0


## On foot: toward the speed and direction asked for, as the camera (`view`) sees it.
func _walk(delta: float, v: Vector3, stick: Vector2, view: Vector3, riding: bool) -> Vector3:
	_foot_share = move_toward(_foot_share, 1.0, delta / maxf(0.01, foot_blend))
	var ahead := Vector3(view.x, 0.0, view.z).normalized()
	var push := stick.limit_length(1.0)
	var amount := clampf((push.length() - stick_dead) / (1.0 - stick_dead), 0.0, 1.0)
	var top := run_speed
	if _dash_left > 0.0:
		top = lerpf(run_speed, _dash_speed, clampf(_dash_left / 0.4, 0.0, 1.0))
	top *= (ice_run if ice_left > 0.0 else 1.0) * (small_speed if small_left > 0.0 else 1.0)
	var want := Vector3.ZERO
	if amount > 0.0:
		want = (ahead.cross(Vector3.UP) * push.x - ahead * push.y).normalized() * amount * top * _foot_share
	if not riding:
		if amount > 0.0:
			var h := Vector3(v.x, 0.0, v.z).move_toward(want, foot_air_accel * delta)
			v.x = h.x
			v.z = h.z
		return v
	var n := ground_normal
	var flat := v.slide(n)
	if want.length() > 0.01:
		want = want.slide(n).normalized() * want.length()
	var rate := foot_accel if want.length() > flat.length() - 0.1 else foot_stop
	v = flat.move_toward(want, rate * float(surface["foot_grip"]) * (ice_grip if ice_left > 0.0 else 1.0) * delta)
	if _ground_gap > 0.02:
		v -= n * minf(_ground_gap * 12.0, 3.0)
	return v


## Seconds until a jump let go of a little early takes off at the edge (below 0: none).
var _edge_wait := -1.0


## Letting go of a belly slide: is that a jump? Only at a marked small jump, with good timing.
func _timed_jump() -> bool:
	if course == null or not course.has_method("next_jump"):
		return false
	var found: Vector2 = course.next_jump()
	if found.x < 0.0:
		return false
	var seconds := found.y / maxf(linear_velocity.length(), 1.0)
	if seconds > jump_early or seconds < -jump_late:
		return false
	if seconds > 0.0:
		_edge_wait = seconds
		return false
	return true


## Works out what the button is doing. "jump" or "dive" when the penguin should.
func _use_button(held: bool, cancelled: bool, riding: bool, able: bool, delta: float) -> String:
	var pressed := held and not _was_held
	var released := _was_held and not held
	_was_held = held
	if cancelled or not able:
		_hold = "spent" if held else ""
		_edge_wait = -1.0
		if not on_foot and riding and not tumbling:
			on_butt = true
		return ""
	if _edge_wait >= 0.0:
		_edge_wait -= delta
		if _edge_wait < 0.0 and not on_foot and not waving and not _jumped and (riding or air_time < coyote_time):
			return "jump"
	_hold_time += delta
	if pressed:
		_hold_time = 0.0
		# on the hills, and in the air just past them, it's only ever heavier
		if waving or (_hold != "flip" and not on_foot and not riding and course != null \
				and not course.waves_at(track_s, wave_past).is_empty() and absf(flip_angle) < 0.05 and _flying):
			_hold = "wave"
			_wave_pressed = true
			if not on_foot:
				on_butt = false
		# a bump underfoot isn't a jump: pressing there is still a belly slide
		elif not riding and (_jumped or air_time > coyote_time):
			# Tap-to-trick: each tap commits one full 360-degree trick; tapping again queues another.
			if _trick_target <= flip_angle + 0.35:
				trick = (trick + 1) % TRICKS
				_trick_target = (floorf(flip_angle / TAU) + 1.0) * TAU
				did.emit("trick")
			elif _trick_target - flip_angle < TAU * 1.15:
				_trick_target += TAU
				did.emit("trick")
			_hold = "flip"
		elif on_foot:
			_hold = "foot"
		else:
			if on_butt:
				on_butt = false
				did.emit("belly")
			_hold = "tuck"
	if released:
		var was := _hold
		_hold = ""
		if (was == "tuck" or was == "wave") and not on_foot:
			on_butt = true
		if _jump_lock > 0.0 or _jumped or not (riding or air_time < coyote_time):
			return ""
		if was == "foot" and on_foot:
			return "dive" if riding and _hold_time > tap_time and linear_velocity.length() > dive_min_speed else "jump"
		if was == "tuck" and not on_foot and _timed_jump():
			return "jump"
	return ""


## Tap-to-trick: each tap commits a full 360-degree spin; once complete it levels cleanly.
func _turn_flip(_turning: bool, delta: float) -> void:
	if _trick_target > flip_angle + 0.001:
		var before := int(flip_angle / TAU)
		flip_angle = move_toward(flip_angle, _trick_target, flip_rate * delta)
		if int(flip_angle / TAU) > before:
			trick = (trick + 1) % TRICKS
	else:
		flip_angle = move_toward(flip_angle, roundf(flip_angle / TAU) * TAU, flip_level_rate * delta)
	flips = int(roundf(flip_angle / TAU))


func _land() -> void:
	var off := absf(flip_angle - roundf(flip_angle / TAU) * TAU)
	var turning := _hold == "flip" or _trick_target > flip_angle + 0.05
	var done := flips
	if turning and flip_angle < flip_grace:
		# tapped just before touching down: graceful press into belly slide instead of botch
		_hold = "spent" if on_foot else ("tuck" if _was_held else "")
		if _was_held and not on_foot:
			on_butt = false
		done = 0
	elif off > land_tolerance:
		_tumble(botch_keep)
		_protect(tumble_time)
		did.emit("botch")
		return
	flip_angle = 0.0
	flips = 0
	_trick_target = 0.0
	var edge := _edge_share
	_edge_share = 0.0
	if stunned > 0.0 or finished:
		return
	if done > 0:
		cheer()
	if on_foot:
		did.emit("land")
		return
	if edge > 0.0 and not on_butt and not bool(surface["walk"]):
		_add_speed(edge_kick * edge)
		did.emit("edge")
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
	var on_belly := not on_butt
	var speed := v.length()
	if speed > 0.2:
		var authority := clampf(speed / steer_ramp_speed, 0.0, 1.0) * (tuck_turn if on_belly else 1.0) * (ice_turn if ice_left > 0.0 else 1.0)
		v = v.rotated(n, -_steer(v, n, steer) * turn_rate * authority * delta)
	# The paddle fades out as we reach paddle_speed: it gets a racer going (and back out of
	# a snowbank) without powering anyone along.
	var forward := track_forward.slide(n)
	# (on the hills, even just after a hit: nobody may be left in a dip)
	if forward.length() > 0.01 and (stunned <= 0.0 or _on_waves) and not finished and braking <= 0.0 and not bool(surface["walk"]):
		forward = forward.normalized()
		var along := v.dot(forward)
		if along < paddle_speed:
			v += forward * paddle_accel * (1.0 - maxf(along, 0.0) / paddle_speed) * delta
		if on_belly and stunned <= 0.0 and not rough:
			var dir := v.normalized() if v.length() > 1.0 else forward
			v += dir * belly_accel * delta
	var mu := float(surface["friction"])
	# Ground that could be walked on but is too steep to get up on must not hold a penguin
	# still on its belly, or it could do neither: there it always slides.
	if bool(surface["walk"]) and n.y < cos(deg_to_rad(stand_slope_deg)):
		mu = minf(mu, tan(deg_to_rad(stand_slope_deg)) * 0.6)
	if on_belly:
		mu *= belly_slip
	if ice_left > 0.0:
		mu *= ice_slip
	mu += float(surface["brake"]) * braking
	if finished:
		mu += finish_friction
	if stunned > 0.0 and not _on_waves:
		mu += 0.25
	var cos_t := clampf(n.dot(Vector3.UP), 0.0, 1.0)
	return v.move_toward(Vector3.ZERO, mu * gravity * cos_t * delta)


## 0..1: how much this bend is paying for where we are on its outside wall.
func _bank_share(speed: float) -> float:
	if rough or on_foot or stunned > 0.0 or finished or speed < bank_min_speed or absf(track_bend) < bank_min_bend:
		return 0.0
	return smoothstep(bank_low_deg, bank_high_deg, signf(track_bend) * track_rise) * clampf(absf(track_bend) / bank_full_bend, 0.0, 1.0)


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
			var under := ground_cast.get_collider()
			if under != null and under.has_meta(&"surface"):
				surface = under.get_meta(&"surface")
				rough = float(surface["friction"]) > 0.2
			return
	grounded = false
	ground_normal = ground_normal.lerp(track_up, 0.1).normalized()


## True only if a near-vertical surface (a real wall) is right ahead in the given direction.
func _wall_ahead(hv: Vector3) -> bool:
	if hv.length() < 0.1:
		return false
	# at the middle, and low down for a step
	for low: float in [0.0, 0.4]:
		var from := global_position + Vector3.DOWN * low
		var params := PhysicsRayQueryParameters3D.create(from, from + hv.normalized() * 0.65)
		params.exclude = [get_rid()]
		params.collision_mask = LAYER_WORLD | LAYER_FENCE
		var hit := get_world_3d().direct_space_state.intersect_ray(params)
		if not hit.is_empty() and absf((hit.normal as Vector3).y) < 0.5:
			return true
	return false


func _face(delta: float) -> void:
	var v := velocity()
	var flat := Vector3(v.x, 0.0, v.z)
	if flat.length() > (0.3 if on_foot else 1.0):
		face_dir = flat.normalized()
	elif locked:
		var along := Vector3(track_forward.x, 0.0, track_forward.z)
		if along.length() > 0.5:
			face_dir = along.normalized()
	look.update(delta)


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


const NET_FOOT := 1
const NET_BRAKE := 2
const NET_DASH := 4

## A second byte: on foot, braking, the start's burst, and (in the top four bits) how long
## the button has been held on the start line, in twelfths of start_late.
func net_moves() -> int:
	return (NET_FOOT if on_foot else 0) | (NET_BRAKE if braking > 0.1 else 0) | (NET_DASH if dashing else 0) \
			| (clampi(ceili(rev / start_late * 12.0 - 0.001), 0, 15) << 4)


const NET_BUTT := 1
const NET_TUMBLE := 2
const NET_CHEER := 4
const NET_SMALL := 32
const NET_ICE := 64
const NET_ICE_ENDING := 128

## A third byte: how it is lying, tumbling, cheering, which trick (two bits), and whether
## it is small, ice, or about to stop being ice.
func net_extra() -> int:
	return (NET_BUTT if on_butt else 0) | (NET_TUMBLE if tumbling else 0) | (NET_CHEER if cheer_left > 0.0 else 0) | (trick << 3) \
			| (NET_SMALL if small_left > 0.0 else 0) | (NET_ICE if ice_left > 0.0 else 0) \
			| (NET_ICE_ENDING if ice_left > 0.0 and ice_left < ice_warning else 0)


const SAFE_STEP := 0.02

## A fifth: how long it is protected for, in fiftieths of a second. It goes in every packet,
## not just with the hit, so after a lost connection or a change of host it is still right,
## and nothing that arrives late can start it again.
func net_safe() -> int:
	return clampi(ceili(safe_left / SAFE_STEP), 0, 255)


## A fourth: the item it holds, and how many uses are left.
func net_held() -> int:
	return Items.number(item) | (uses << 4)


const NET_JELLIES := 1
const NET_RIDING := 2

## A sixth: whether its jellies are out, and whether it's on a shark.
func net_more() -> int:
	return (NET_JELLIES if jelly_out else 0) | (NET_RIDING if riding else 0)


## A seventh: how long ago it was stung, in fiftieths of a second from 1, while that shows.
func net_zap() -> int:
	return clampi(roundi(zapped_ago / SAFE_STEP) + 1, 1, 255) if is_zapped() else 0


## A report from the machine that runs this penguin.
func net_update(position: Vector3, vel: Vector3, flags: int, moves: int, extra: int, held: int, safe: int, more := 0, zapped := 0) -> void:
	jelly_out = more & NET_JELLIES != 0
	riding = more & NET_RIDING != 0
	# heard of once, and then it runs by itself, so it never flickers back
	if zapped > 0 and zapped_ago < 0.0:
		zapped_ago = float(zapped - 1) * SAFE_STEP
		did.emit("hit")
	safe_left = float(safe) * SAFE_STEP
	small_left = 0.3 if extra & NET_SMALL != 0 else 0.0
	ice_left = 0.0
	if extra & NET_ICE != 0:
		ice_left = ice_warning * 0.5 if extra & NET_ICE_ENDING != 0 else ice_warning * 2.0
	item = Items.from_number(held & 15)
	uses = held >> 4
	on_butt = extra & NET_BUTT != 0
	tumbling = extra & NET_TUMBLE != 0
	if extra & NET_CHEER != 0 and cheer_left <= 0.0:
		cheer_left = 0.3
	elif extra & NET_CHEER != 0:
		cheer_left = maxf(cheer_left, 0.2)
	_net_trick = (extra >> 3) & 3
	on_foot = moves & NET_FOOT != 0
	braking = 1.0 if moves & NET_BRAKE != 0 else 0.0
	dashing = moves & NET_DASH != 0
	rev = float(moves >> 4) / 12.0 * start_late
	_net_pos = position
	_net_vel = vel
	_net_age = 0.0
	if not _net_fresh or global_position.distance_to(position) > 30.0:
		global_position = position  # first report, or a respawn: don't glide there
		look.reset_cloth()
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


## Between reports the penguin carries on at its last known velocity, and what's drawn
## eases toward that: a steady stream looks smooth, a late packet doesn't make it stop.
func _apply_net(delta: float) -> void:
	_net_age += delta
	if _net_age > 2.0:
		riding = false
	var target := _net_pos + _net_vel * minf(_net_age, 0.35)
	global_position = global_position.lerp(target, 1.0 - exp(-16.0 * delta))
	ground_normal = ground_normal.lerp(track_up, clampf(delta * 8.0, 0.0, 1.0)).normalized()
	if grounded or stunned > 0.0:
		flip_angle = 0.0
	else:
		_turn_flip(_net_flip, delta)
		trick = _net_trick
	# how hard it is turning, from how its heading changes
	var heading := Vector3(_net_vel.x, 0.0, _net_vel.z)
	if heading.length() > 3.0 and grounded and not on_foot and _last_heading.length() > 3.0:
		_net_turn = lerpf(_net_turn, clampf(-_last_heading.signed_angle_to(heading, Vector3.UP) / maxf(delta, 0.001) / turn_rate, -1.0, 1.0), clampf(delta * 3.0, 0.0, 1.0))
	else:
		_net_turn = move_toward(_net_turn, 0.0, delta * 2.0)
	_last_heading = heading
	steer = _net_turn
	surge = move_toward(surge, 1.0 if _net_surge else 0.0, delta * 4.0)
	_face(delta)
