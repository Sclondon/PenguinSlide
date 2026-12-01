extends Node
## A computer racer. It does NOT move a penguin: it produces the same input a player would
## (the stick, the button, throw), and the penguin's own controller and physics do the rest, so
## it slides, tucks, flips and crashes under exactly the same rules as you.
##
## It steers at a point some way down the track, in the lane it wants: the better racers go
## up the outside of a bend, the others cut inside. It drifts onto fish and snowballs, steps
## round snowmen, tucks where the track is straight enough, flips when it is high enough,
## and throws at whoever is right in front.

## "start" is the chance of a good start, and of one held too long.
const LEVELS := {
	"easy": {"pace": [1.5, 1.2], "grip": 5.0, "wobble": 0.5, "items": 0.4, "flips": 0.25, "start": [0.2, 0.15], "catch_up": 1.0},
	"normal": {"pace": [1.2, 0.98], "grip": 7.5, "wobble": 0.3, "items": 0.7, "flips": 0.5, "start": [0.4, 0.12], "catch_up": 0.8},
	"hard": {"pace": [1.02, 0.86], "grip": 10.0, "wobble": 0.15, "items": 1.0, "flips": 0.8, "start": [0.65, 0.06], "catch_up": 0.4},
}
## A trick is let go after this long, and only started with this long to spare after the
## time it takes (seconds).
const FLIP_HOLD := 0.36
const FLIP_SPARE := 0.25
## How long it stays on its butt before choosing its belly: this, up to twice as long for
## the worst (seconds).
const BUTT_WAIT := 0.5
## On foot: aim this far ahead, jump a step when this near, tap for this long, and wait
## this long before another jump.
const FOOT_AHEAD := 5.0
const STEP_JUMP := 1.3
const TAP := 0.1
const TAP_REST := 0.9
## The platform jump: this far from its edge, between the best and the worst (metres).
const EDGE_JUMP := [0.35, 1.5]
const TUCK_MIN := 1.2
const TUCK_REST := 1.6

## 0 (the back marker) to 1 (the one to beat): spreads the field out.
var skill := 0.5
var level := "normal"
## The race, for finding who is in front.
var race: Node

var _lane := 0.0
var _lane_clock := 0.0
var _item_clock := 2.0
var _seed := 0.0
var _holding := false
var _hold_clock := 1.0
var _tried_flip := false
var _start_hold := 0.0
var _edge_jump := 0.8
var _tap_left := 0.0
var _tap_rest := 0.0
var _butt_clock := 0.0


func setup(racer_skill: float, difficulty: String, race_node: Node) -> void:
	skill = racer_skill
	level = difficulty if LEVELS.has(difficulty) else "normal"
	race = race_node
	_seed = racer_skill * 37.0
	_lane = sin(_seed * 5.0) * 0.4
	var chances: Array = LEVELS[level]["start"]
	var roll := randf()
	if roll < float(chances[0]):
		_start_hold = randf_range(0.6, 1.2)
	elif roll < float(chances[0]) + float(chances[1]):
		_start_hold = randf_range(1.5, 1.9)
	_edge_jump = lerpf(EDGE_JUMP[1], EDGE_JUMP[0], clampf(skill + randf_range(-0.3, 0.3), 0.0, 1.0))


## The drag multiplier this racer runs at (see penguin.gd drag_scale): its pace.
func pace() -> float:
	var span: Array = LEVELS[level]["pace"]
	return lerpf(float(span[0]), float(span[1]), skill)


## How hard this racer eases off when it is ahead of the players, and digs in behind them.
func catch_up() -> float:
	return float(LEVELS[level]["catch_up"])


## Called by penguin.gd each physics step. Returns one step of intent.
func poll(penguin: Node3D, delta: float) -> Dictionary:
	var cmd := {"stick": Vector2.ZERO, "view": penguin.track_forward, "action": false, "throw": false}
	if race.course == null:
		return cmd
	if penguin.locked:
		cmd["action"] = race.phase == race.Phase.COUNTDOWN and race.countdown < _start_hold
		return cmd
	if penguin.on_foot:
		return _on_foot(penguin, delta, cmd)
	var course: Node = race.course
	var settings: Dictionary = LEVELS[level]
	var s: float = penguin.track_s
	var speed: float = penguin.get_speed()
	var half: float = course.half_width

	# The bend coming up: the sharpest curvature over the next second and a bit.
	var ahead := 12.0 + speed * 0.5
	var bend := 0.0
	for k in 5:
		var c: float = course.curvature[course.index_at(s + ahead * (0.4 + 0.3 * k))]
		if absf(c) > absf(bend):
			bend = c

	# Lane: wander a little, take the bend high or low, go for what's nearly in the way.
	_lane_clock -= delta
	if _lane_clock <= 0.0:
		_lane_clock = 2.0 + fmod(_seed + s * 0.013, 2.0)
		_lane = sin(_seed * 3.0 + s * 0.021) * float(settings["wobble"]) + (skill - 0.5) * 0.3
	var lean := clampf(bend * 60.0, -0.65, 0.65) * (-1.0 if skill > 0.45 else 0.7)
	var lane := clampf(_lane * (1.0 - absf(lean)) + lean, -0.7, 0.7) * half
	var wanted: Array = [course.fish] if penguin.snowballs > 0 else [course.snowballs, course.fish]
	for group: Array in wanted:
		var found := false
		for item: Dictionary in group:
			var gap: float = float(item["s"]) - s
			if gap > 4.0 and gap < 45.0 and float(item["back"]) <= 0.0 and absf(float(item["lat"]) - lane) < half * 0.5:
				lane = float(item["lat"])
				found = true
				break
		if found:
			break
	for item: Dictionary in course.snowmen:
		var gap: float = float(item["s"]) - s
		if gap > 2.0 and gap < 16.0 + speed * 0.9 and float(item["back"]) <= 0.0 and absf(float(item["lat"]) - lane) < 2.6:
			lane = float(item["lat"]) + (2.9 if penguin.track_lat >= float(item["lat"]) else -2.9)
	lane = clampf(lane, -half * 0.72, half * 0.72)

	var aim: Vector3 = course.surface_point(s + ahead, lane)
	var to_aim: Vector3 = aim - penguin.global_position
	to_aim.y = 0.0
	var v: Vector3 = penguin.linear_velocity
	var heading := Vector3(v.x, 0.0, v.z)
	if heading.length() < 1.5:
		heading = Vector3(penguin.track_forward.x, 0.0, penguin.track_forward.z)
	if to_aim.length() > 0.01 and heading.length() > 0.01:
		# Signed heading error about world up: negative means the aim point is to our right.
		var err := atan2(heading.cross(to_aim).y, heading.dot(to_aim))
		cmd["stick"] = Vector2(clampf(-err / deg_to_rad(22.0), -1.0, 1.0), 0.0)

	cmd["action"] = _button(penguin, delta, speed * speed * absf(bend) < float(settings["grip"]), settings)

	_item_clock -= delta
	if penguin.snowballs > 0 and _item_clock <= 0.0:
		_item_clock = 0.8
		var target: Dictionary = race.racer_ahead(penguin.racer_id, 45.0, 2.4)
		if not target.is_empty() and randf() < float(settings["items"]):
			cmd["throw"] = true
	return cmd


## Runs along the track, jumps off the start platform near its edge, and jumps up steps.
func _on_foot(penguin: Node3D, delta: float, cmd: Dictionary) -> Dictionary:
	_holding = false
	_hold_clock = 1.0
	var course: Node = race.course
	var lat := clampf(penguin.track_lat, -course.half_width * 0.75, course.half_width * 0.75)
	var to_aim: Vector3 = course.surface_point(penguin.track_s + FOOT_AHEAD, lat) - penguin.global_position
	var ahead := Vector3(penguin.track_forward.x, 0.0, penguin.track_forward.z).normalized()
	to_aim.y = 0.0
	to_aim = to_aim.normalized()
	cmd["stick"] = Vector2(to_aim.dot(ahead.cross(Vector3.UP)), -to_aim.dot(ahead))
	_tap_left = maxf(0.0, _tap_left - delta)
	_tap_rest = maxf(0.0, _tap_rest - delta)
	if _tap_rest <= 0.0 and penguin.grounded:
		var near_edge: bool = penguin.edge_gap > 0.0 and penguin.edge_gap < _edge_jump
		if near_edge or course.step_up_ahead(penguin.track_s, STEP_JUMP) >= 0.0:
			_tap_left = TAP
			_tap_rest = TAP_REST
	cmd["action"] = _tap_left > 0.0
	return cmd


## Is the button held this step?
func _button(penguin: Node3D, delta: float, straight: bool, settings: Dictionary) -> bool:
	_hold_clock = maxf(0.0, _hold_clock - delta)
	if penguin.stunned > 0.0:
		_holding = false
		_hold_clock = 1.0
		return false
	if not penguin.grounded and not penguin.tucked:
		if _holding:
			if _hold_clock <= 0.0:
				_holding = false
		elif not _tried_flip and penguin.air_time > 0.2:
			if penguin.time_to_land() > TAU / penguin.flip_rate + FLIP_SPARE:
				_tried_flip = true
				if randf() < float(settings["flips"]):
					_holding = true
					_hold_clock = FLIP_HOLD
		return _holding
	_tried_flip = false
	if penguin.on_butt:
		_holding = false
		_hold_clock = 0.0
		_butt_clock += delta
		if _butt_clock > BUTT_WAIT * (2.0 - skill) * (1.0 + 0.3 * sin(_seed)):
			_butt_clock = 0.0
			_holding = true
			_hold_clock = TUCK_MIN
		return _holding
	_butt_clock = 0.0
	if _hold_clock <= 0.0 and _holding != straight:
		_holding = straight
		_hold_clock = TUCK_MIN if straight else TUCK_REST
	return _holding
