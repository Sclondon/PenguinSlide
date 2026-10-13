extends Node
## A computer racer. It does NOT move a penguin: it produces the same input a player would,
## and the penguin's own controller and physics do the rest, so it slides, jumps and crashes
## under exactly the same rules as you.
##
## Steering is plain: pick a point on the track some way ahead (further at speed), in the
## lane it wants, and push the stick toward it. The lane leans to the inside of the bend
## coming up, drifts onto fish and sidesteps snowmen. It brakes into bends it is going too fast for, spends
## fish on straights, and throws at whoever is right in front.

const LEVELS := {
	"easy": {"pace": [1.5, 1.2], "grip": 28.0, "wobble": 0.5, "items": 0.4, "catch_up": 1.0},
	"normal": {"pace": [1.2, 0.98], "grip": 40.0, "wobble": 0.3, "items": 0.7, "catch_up": 0.8},
	"hard": {"pace": [1.02, 0.86], "grip": 55.0, "wobble": 0.15, "items": 1.0, "catch_up": 0.4},
}

## 0 (the back marker) to 1 (the one to beat): spreads the field out.
var skill := 0.5
var level := "normal"
## The race, for finding who is in front.
var race: Node

var _lane := 0.0
var _lane_clock := 0.0
var _item_clock := 2.0
var _seed := 0.0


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


## Called by penguin.gd each physics step. Returns one frame of intent.
func poll(penguin: Node3D, delta: float) -> Dictionary:
	var cmd := {"move": Vector2.ZERO, "jump": false, "boost": false, "throw": false}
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

	# Lane: wander a little, lean inside the bend, step round a snowman.
	_lane_clock -= delta
	if _lane_clock <= 0.0:
		_lane_clock = 2.0 + fmod(_seed + s * 0.013, 2.0)
		_lane = sin(_seed * 3.0 + s * 0.021) * float(settings["wobble"]) + (skill - 0.5) * 0.3
	var lane := clampf(_lane + clampf(bend * 45.0, -0.45, 0.45), -0.6, 0.6) * half
	# go for fish that are nearly in its path
	if penguin.fish < 3:
		for item: Dictionary in course.fish:
			var gap: float = float(item["s"]) - s
			if gap > 4.0 and gap < 50.0 and float(item["back"]) <= 0.0 and absf(float(item["lat"]) - lane) < half * 0.6:
				lane = float(item["lat"])
				break
	for item: Dictionary in course.snowmen:
		var gap: float = float(item["s"]) - s
		if gap > 2.0 and gap < 16.0 + speed * 0.9 and float(item["back"]) <= 0.0 and absf(float(item["lat"]) - lane) < 2.6:
			lane = float(item["lat"]) + (2.9 if penguin.track_lat >= float(item["lat"]) else -2.9)
	lane = clampf(lane, -half * 0.7, half * 0.7)

	var aim: Vector3 = course.surface_point(s + ahead, lane)
	var to_aim: Vector3 = aim - penguin.global_position
	to_aim.y = 0.0
	var v: Vector3 = penguin.linear_velocity
	var heading := Vector3(v.x, 0.0, v.z)
	if heading.length() < 1.5:
		heading = Vector3(penguin.track_forward.x, 0.0, penguin.track_forward.z)
	if to_aim.length() < 0.01 or heading.length() < 0.01:
		return cmd
	# Signed heading error about world up: negative means the aim point is to our right.
	var err := atan2(heading.cross(to_aim).y, heading.dot(to_aim))
	var steer := clampf(-err / deg_to_rad(22.0), -1.0, 1.0)

	# Brake when the bend ahead needs more sideways grip than this racer trusts.
	var brake := 0.0
	if absf(bend) > 0.001 and speed * speed * absf(bend) > float(settings["grip"]):
		brake = 0.8
	cmd["move"] = Vector2(steer, brake)

	_item_clock -= delta
	if penguin.fish > 0 and _item_clock <= 0.0 and race != null:
		var target: Dictionary = race.racer_ahead(penguin.racer_id, 45.0, 2.4)
		if not target.is_empty() and randf() < float(settings["items"]):
			cmd["throw"] = true
			_item_clock = 3.0
		elif absf(bend) < 0.004 and brake == 0.0 and randf() < float(settings["items"]) * 0.5:
			cmd["boost"] = true
			_item_clock = 2.5
		else:
			_item_clock = 0.6
	return cmd
