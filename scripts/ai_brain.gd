extends Node
## A computer racer. It does NOT move a penguin: it produces the same input a player would
## (the stick, the button, throw), and the penguin's own controller and physics do the rest, so
## it slides, tucks, flips and crashes under exactly the same rules as you.
##
## It steers at a point some way down the track, in the lane it wants: the better racers go
## up the outside of a bend, the others cut inside. It aims for bubbles, steps
## round snowmen, tucks where the track is straight enough, flips when it is high enough,
## and throws at whoever is right in front.

## "aim" is how often it works out what a bubble will be showing when it gets there.
## "wave" is how far out its timing can be on the hills (seconds).
## "start" is the chance of a good start, and of one held too long.
const TrackMap := preload("res://scripts/track/track_map.gd")
const Items := preload("res://scripts/items.gd")

static var LEVELS := {
	"easy": {"pace": [1.5, 1.2], "grip": 5.0, "wobble": 0.5, "items": 0.4, "aim": 0.1, "wave": 0.22, "flips": 0.25, "start": [0.2, 0.15], "catch_up": 1.0},
	"normal": {"pace": [1.2, 0.98], "grip": 7.5, "wobble": 0.3, "items": 0.7, "aim": 0.5, "wave": 0.12, "flips": 0.5, "start": [0.4, 0.12], "catch_up": 0.8},
	"hard": {"pace": [1.02, 0.86], "grip": 10.0, "wobble": 0.15, "items": 1.0, "aim": 0.9, "wave": 0.04, "flips": 0.8, "start": [0.65, 0.06], "catch_up": 0.4},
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
var _spot := TrackMap.State.new()
var _frame := TrackMap.Frame.new()
var _blocks: Array[Vector3] = []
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
	var cmd := {"stick": Vector2.ZERO, "view": penguin.track_forward, "action": false, "throw": false, "hold": penguin.riding}
	if penguin.riding:
		return cmd
	if penguin.locked:
		cmd["action"] = race.phase == race.Phase.COUNTDOWN and race.countdown < _start_hold
		return cmd
	if race.course == null:
		return _on_track(penguin, delta, cmd)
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
	if penguin.item == "":
		lane = _bubble_lane(penguin, s, speed, half, lane)
	lane = _clear_lane(penguin, s, speed, lane)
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

	cmd["throw"] = _wants_to_use(penguin, delta, absf(bend))
	return cmd


## On a new track: picks a way at each split, and steers for the line to take, or a bubble.
func _on_track(penguin: Node3D, delta: float, cmd: Dictionary) -> Dictionary:
	var map: RefCounted = race.map
	var at: TrackMap.State = race.racer(penguin.racer_id)["at"]
	if at.launch >= 0:
		return cmd
	var split: Vector2 = map.next_split(at, 60.0)
	var side := INF
	if split.x >= 0.0:
		var n := int(split.x)
		var ways: Array = map.data.splits[n]["ways"]
		if at.route[n] < 0:
			# the better ones take the riskier ways more often
			var risky := ways.filter(func(w: Dictionary) -> bool: return str(w["risk"]) != "safe")
			var pool: Array = risky if not risky.is_empty() and randf() < skill * 0.5 else ways
			at.route[n] = ways.find(pool[randi() % pool.size()])
		if split.y > 0.0 and split.y < 45.0:
			side = map.data.pieces[ways[at.route[n]]["pieces"][0]].from_offset
	var speed: float = penguin.get_speed()
	var look := FOOT_AHEAD if penguin.on_foot else 8.0 + speed * 0.5
	map.ahead(at.piece, at.s, at.route, look, _spot)
	map.frame(_spot.piece, _spot.s, _frame)
	var bend: float = _frame.bend
	var lane: float = map.best_line(_spot.piece, _spot.s)
	map.obstacles_ahead(at.piece, at.s, at.route, 40.0, _blocks)
	if side != INF and _spot.piece == at.piece:
		lane = side
	elif _blocks.is_empty():
		_lane_clock -= delta
		if _lane_clock <= 0.0:
			_lane_clock = 2.0 + fmod(_seed, 2.0)
			_lane = randf_range(-0.5, 0.5) + (skill - 0.5) * 0.2
		lane += _lane * minf(_frame.left_width, _frame.right_width) * 0.7
		if penguin.item == "" and not penguin.on_foot:
			lane = _bubble_side(at, speed, lane)
	lane = clampf(lane, -_frame.left_width * 0.72, _frame.right_width * 0.72)
	var aim: Vector3 = map.surface_point(_spot.piece, _spot.s, lane)
	if map.data.pieces[_spot.piece].launch >= 0:
		# straight on, over the pad
		aim = penguin.global_position + penguin.track_forward * look
	var to_aim := Vector3(aim.x - penguin.global_position.x, 0.0, aim.z - penguin.global_position.z)
	var ahead := Vector3(penguin.track_forward.x, 0.0, penguin.track_forward.z).normalized()
	if penguin.on_foot:
		_holding = false
		_hold_clock = 1.0
		to_aim = to_aim.normalized()
		cmd["stick"] = Vector2(to_aim.dot(ahead.cross(Vector3.UP)), -to_aim.dot(ahead))
		_tap_left = maxf(0.0, _tap_left - delta)
		_tap_rest = maxf(0.0, _tap_rest - delta)
		var near_edge: bool = penguin.edge_gap > 0.0 and penguin.edge_gap < _edge_jump
		if _tap_rest <= 0.0 and penguin.grounded and (near_edge or map.next_step_up(at, STEP_JUMP) >= 0.0):
			_tap_left = TAP
			_tap_rest = TAP_REST
		cmd["action"] = _tap_left > 0.0
		cmd["throw"] = _wants_to_use(penguin, delta, 0.0)
		return cmd
	var v: Vector3 = penguin.linear_velocity
	var heading := Vector3(v.x, 0.0, v.z)
	if heading.length() < 1.5:
		heading = ahead
	if to_aim.length() > 0.01:
		var err := atan2(heading.cross(to_aim).y, heading.dot(to_aim))
		cmd["stick"] = Vector2(clampf(-err / deg_to_rad(22.0), -1.0, 1.0), 0.0)
	var settings: Dictionary = LEVELS[level]
	cmd["action"] = _button(penguin, delta, speed * speed * absf(bend) < float(settings["grip"]), settings)
	cmd["throw"] = _wants_to_use(penguin, delta, absf(bend))
	return cmd


## The side of the nearest bubble ahead on this piece that it can reach, or `lane`.
func _bubble_side(at: TrackMap.State, speed: float, lane: float) -> float:
	var least := INF
	for bubble: Dictionary in race.items.bubbles:
		if int(bubble.get("piece", -1)) != at.piece or not race.items.ready_at(bubble):
			continue
		var gap := float(bubble["s"]) - at.s
		var across := absf(float(bubble["lat"]) - at.lat)
		if gap > 4.0 and gap < 20.0 + speed and across < gap * 0.45 and across + gap * 0.1 < least:
			least = across + gap * 0.1
			lane = float(bubble["lat"])
	return lane


const WORTH := {"mackerel": 2.0, "sardines": 3.0, "squid": 1.5, "snowball": 2.0, "pufferfish": 2.0, "shrimp": 3.0, "crystal": 3.5, "jelly": 2.0, "jelly_triple": 3.0, "shark": 4.0}

## The lane of the bubble worth most that it can reach. Set spots are up where it's risky:
## only the better ones go for those, and only from nearby.
func _bubble_lane(penguin: Node3D, s: float, speed: float, half: float, lane: float) -> float:
	var best := 0.0
	var found := lane
	var careful := fmod(_seed * 7.3 + floorf(s / 110.0) * 0.37, 1.0) < float(LEVELS[level]["aim"])
	for bubble: Dictionary in race.items.bubbles:
		var gap: float = float(bubble["s"]) - s
		if gap < 5.0 or gap > 55.0 or not race.items.ready_at(bubble):
			continue
		var across := absf(float(bubble["lat"]) - penguin.track_lat)
		if str(bubble["set"]) != "" and (skill < 0.6 or across > half * 0.35):
			continue
		if across > gap * 0.45:
			continue
		var then: float = race.clock + (gap / maxf(speed, 8.0) if careful else 0.0)
		var value := float(WORTH[race.items.showing_for(bubble, then, race.racer(penguin.racer_id))]) if careful else 1.0
		value -= across * 0.25
		if value > best:
			best = value
			found = float(bubble["lat"])
	return found


## Round slicks, jellies, and pufferfish that are about to go off.
func _clear_lane(penguin: Node3D, s: float, speed: float, lane: float) -> float:
	if penguin.is_ice():
		return lane
	for slick: Dictionary in race.items.slicks:
		lane = _dodge(penguin, s, speed, slick["pos"], race.items.slick_radius + 1.2, lane)
	for jelly: Dictionary in race.items.jellies:
		lane = _dodge(penguin, s, speed, jelly["pos"], 2.0, lane)
	for puffer: Dictionary in race.items.puffers:
		lane = _dodge(penguin, s, speed, puffer["to"], race.items.puff_radius + 0.8, lane)
	return lane


func _dodge(penguin: Node3D, s: float, speed: float, at: Vector3, room: float, lane: float) -> float:
	# the worse ones often don't notice
	if fmod(absf(at.x) + _seed, 1.0) > float(LEVELS[level]["items"]):
		return lane
	var spot: Dictionary = race.course.where(at)
	var gap: float = float(spot["s"]) - s
	if gap > 1.0 and gap < 12.0 + speed and absf(float(spot["lat"]) - lane) < room:
		return float(spot["lat"]) + (room if penguin.track_lat >= float(spot["lat"]) else -room)
	return lane


## Looks now and then at whether this is a good moment for what it holds.
func _wants_to_use(penguin: Node3D, delta: float, bend: float) -> bool:
	_item_clock -= delta
	if penguin.item == "" or _item_clock > 0.0:
		return false
	_item_clock = 0.6 + (1.0 - skill) * 0.6
	if randf() > float(LEVELS[level]["items"]):
		return false
	var me: Dictionary = race.racer(penguin.racer_id)
	var behind := 0
	var close := 0
	for other: Dictionary in race.racers:
		if int(other["id"]) == penguin.racer_id or bool(other["finished"]):
			continue
		var gap: float = race.map.gap(me["at"], other["at"])
		if gap < 0.0 and gap > -16.0:
			behind += 1
		if absf(gap) < 7.0:
			close += 1
	match str(penguin.item):
		"jelly", "jelly_triple":
			# out at once, and then mostly kept as a guard
			return not penguin.jelly_out or (behind > 0 and randf() < 0.25)
		"shark":
			return true
		"mackerel", "sardines":
			return bend < 0.005 and penguin.boosting <= 0.0
		"squid":
			return behind > 0
		"snowball":
			return not race.racer_ahead(penguin.racer_id, 45.0, 2.4).is_empty()
		"pufferfish":
			# at someone far enough ahead not to be caught in it
			var reach: float = race.items.puff_throw + penguin.get_speed() * race.items.puff_flight
			var target: Dictionary = race.racer_ahead(penguin.racer_id, reach + 8.0, 5.0)
			return not target.is_empty() and race.map.gap(me["at"], target["at"]) > 8.0
		"shrimp":
			return int(me["place"]) > 2 and race.items.shrink_wait() <= 0.0
		"crystal":
			return close > 0 or penguin.small_left > 0.0 or bend > 0.008
	return false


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
	cmd["throw"] = _wants_to_use(penguin, delta, 0.0)
	return cmd


## Is the button held this step?
func _button(penguin: Node3D, delta: float, straight: bool, settings: Dictionary) -> bool:
	_hold_clock = maxf(0.0, _hold_clock - delta)
	if penguin.waving:
		# a new mistake, early or late, for each hill
		var hill := floorf(penguin.track_s / 20.0)
		var off := sin(hill * 12.9 + _seed * 4.1) * float(LEVELS[level]["wave"]) * (1.4 - skill * 0.8)
		return race.hold_now(penguin, off)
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
