extends Node
## A simple AI racer. It does NOT move a penguin directly — it produces the same input a player
## would, and the penguin's own controller and physics do the rest. So the AI slides, jumps and
## crashes under exactly the same rules as you, and when peer-to-peer arrives a remote player
## slots in here the same way with no change to the controller.
##
## Steering is deliberately plain: look ahead along the track's curve, work out whether that
## point is to our left or right, and push the stick that way. Everything else — friction,
## banking, momentum up the trough walls — falls out of the existing physics for free.

## The Track (a Path3D) to follow. Its Curve3D is the racing line.
@export var track: Path3D
## How far ahead along the curve to aim, in meters. Larger = smoother, lazier lines that cut
## corners; smaller = twitchier and hugs the curve harder.
@export var lookahead: float = 14.0
## Extra lookahead per unit of speed, so it plans further ahead the faster it goes.
@export var lookahead_per_speed: float = 0.55
## Steering output is proportional to the heading error, saturating at this angle (degrees).
## Below it the AI eases off instead of sawing the stick left and right.
@export var steer_full_angle_deg: float = 35.0
## Clamp on the steering magnitude, so the AI can be made deliberately worse than a player.
@export_range(0.0, 1.0) var steer_limit: float = 1.0
## Belly-slide as soon as the race starts. Off makes it walk, which it is much worse at.
@export var slide_from_start: bool = true
## Hold the dive button once at this speed to get a fast start. 0 disables.
@export var launch_dive_speed: float = 2.0
## Set false to park the AI (it will produce no input at all).
@export var active: bool = true

var _slide_sent: bool = false
var _dive_sent: bool = false
## Cached curve offset, so each step searches forward from the last one instead of re-scanning
## the whole curve. Also stops the AI cutting backwards across a hairpin.
var _offset: float = 0.0
var _primed: bool = false

## Called by penguin.gd each physics step. Returns one frame of intent.
func poll(penguin: Node3D, _delta: float) -> Dictionary:
	var cmd := {
		"move": Vector2.ZERO,
		"jump": false,
		"dive": false,
		"slide": false,
		"reset": false,
	}
	if not active or track == null or track.curve == null or track.curve.point_count < 2:
		return cmd

	var curve: Curve3D = track.curve
	var here: Vector3 = penguin.global_position

	# Where are we along the line? Seed once from the true closest point, then only ever walk
	# forward, so a track that doubles back can't teleport our target behind us.
	if not _primed:
		_offset = curve.get_closest_offset(track.to_local(here))
		_primed = true
	else:
		_offset = maxf(_offset, curve.get_closest_offset(track.to_local(here)))

	var speed: float = (penguin.linear_velocity as Vector3).length()
	var aim_offset: float = minf(_offset + lookahead + speed * lookahead_per_speed, curve.get_baked_length())
	var aim: Vector3 = track.to_global(curve.sample_baked(aim_offset))

	# Signed heading error about world up: positive means the target is to our right.
	var to_aim: Vector3 = aim - here
	to_aim.y = 0.0
	if to_aim.length() < 0.01:
		return cmd
	to_aim = to_aim.normalized()

	# Steer relative to where we are actually travelling, not where the mesh happens to face —
	# on ice those differ a lot, and travel direction is what we need to correct.
	var heading: Vector3 = Vector3(penguin.linear_velocity.x, 0.0, penguin.linear_velocity.z)
	if heading.length() < 0.5:
		heading = -penguin.global_transform.basis.z
		heading.y = 0.0
	if heading.length() < 0.01:
		return cmd
	heading = heading.normalized()

	var err: float = atan2(heading.cross(to_aim).y, heading.dot(to_aim))
	var full: float = deg_to_rad(maxf(1.0, steer_full_angle_deg))
	# Negated because the penguin's slide steering treats +x as turning the heading left.
	var steer: float = clampf(-err / full, -1.0, 1.0) * steer_limit

	# Forward is held so the flipper push keeps it moving when it bogs down on the flat.
	cmd["move"] = Vector2(steer, -1.0)

	if slide_from_start and not _slide_sent:
		_slide_sent = true
		cmd["slide"] = true
	elif launch_dive_speed > 0.0 and not _dive_sent and speed >= launch_dive_speed:
		_dive_sent = true
		cmd["dive"] = true
	return cmd

## Put the AI back at the start of the line. Called by the race manager on a restart.
func reset() -> void:
	_slide_sent = false
	_dive_sent = false
	_primed = false
	_offset = 0.0
