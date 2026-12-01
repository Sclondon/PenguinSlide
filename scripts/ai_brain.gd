extends Node
## A computer racer. It does NOT move a penguin: it produces the same input a player would
## (steer, the button, throw), and the penguin's own controller and physics do the rest, so
## it slides, tucks, flips and crashes under exactly the same rules as you.
##
## It steers at a point some way down the track, in the lane it wants: the better racers go
## up the outside of a bend, the others cut inside. It drifts onto fish and snowballs, steps
## round snowmen, tucks where the track is straight enough, flips when it is high enough,
## and throws at whoever is right in front.

const LEVELS := {
	"easy": {"pace": [1.5, 1.2], "grip": 5.0, "wobble": 0.5, "items": 0.4, "flips": 0.25, "catch_up": 1.0},
	"normal": {"pace": [1.2, 0.98], "grip": 7.5, "wobble": 0.3, "items": 0.7, "flips": 0.5, "catch_up": 0.8},
	"hard": {"pace": [1.02, 0.86], "grip": 10.0, "wobble": 0.15, "items": 1.0, "flips": 0.8, "catch_up": 0.4},
}
## A flip needs this much room under it (metres), and is let go after this long (seconds).
const FLIP_HEIGHT := 2.2
const FLIP_HOLD := 0.36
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


func setup(racer_skill: float, difficulty: String, race_node: Node) -> void:
	skill = racer_skill
	level = difficulty if LEVELS.has(difficulty) else "normal"
	race = race_node
	_seed = racer_skill * 37.0
	_lane = sin(_seed * 5.0) * 0.4


## The drag multiplier this racer runs at (see penguin.gd drag_scale): its pace.
func pace() -> float:
	var span: Array = LEVELS[level]["pace"]
	return lerpf(float(span[0]), float(span[1]), skill)


## How hard this racer eases off when it is ahead of the players, and digs in behind them.
func catch_up() -> float:
	return float(LEVELS[level]["catch_up"])


## Called by penguin.gd each physics step. Returns one step of intent.
func poll(penguin: Node3D, delta: float) -> Dictionary:
	var cmd := {"steer": 0.0, "action": false, "throw": false}
	if penguin.locked or race.course == null:
		return cmd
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
		cmd["steer"] = clampf(-err / deg_to_rad(22.0), -1.0, 1.0)

	cmd["action"] = _button(penguin, delta, speed * speed * absf(bend) < float(settings["grip"]), settings)

	_item_clock -= delta
	if penguin.snowballs > 0 and _item_clock <= 0.0:
		_item_clock = 0.8
		var target: Dictionary = race.racer_ahead(penguin.racer_id, 45.0, 2.4)
		if not target.is_empty() and randf() < float(settings["items"]):
			cmd["throw"] = true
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
			var height := float(race.racer(penguin.racer_id)["height"]) - float(race.course.profile(penguin.track_lat))
			if height > FLIP_HEIGHT:
				_tried_flip = true
				if randf() < float(settings["flips"]):
					_holding = true
					_hold_clock = FLIP_HOLD
		return _holding
	_tried_flip = false
	if _hold_clock <= 0.0 and _holding != straight:
		_holding = straight
		_hold_clock = TUCK_MIN if straight else TUCK_REST
	return _holding
