extends RefCounted
## Where everything is on a course: which piece a racer is on, how far along and to the
## side, the ground there, laps, gates, splits and what is ahead. README.md beside this file
## lists the calls.
##
## Every piece is cut across by upright slices, one for each distance, so a place seen from
## above has one distance and one side position on it. All the ground's height comes from
## _ground(): the mesh, the collision and every question about the ground use it.
##
## The calls a racer makes every step make no new objects: they fill in one passed to them.

const TrackData := preload("res://scripts/track/track_data.gd")
const Launch := preload("res://scripts/track/launch.gd")
const Waves := preload("res://scripts/waves.gd")
const Piece := TrackData.Piece
const Flight := Launch.Flight

## What advance() reports, added together.
const GATE := 1
const LAP := 2
const SPLIT := 4
const LAUNCH := 8
const LANDED := 16
const MISSED := 32
const FINISH := 64

const WEDGE_APART := 1.2
## Sharing a floor fades out over this far past the wedge's tip.
const SHARE_FADE := 6.0
## A slip road's floor bends to the loop's over this far before they meet.
const FOLLOW_NEAR := 14.0
## Nobody really moves further than this in one step, so anything more passes no gate.
const MOST_STEP := 10.0
const GRID_BACK := 8.0
const GRID_SPACING := 1.6
## Racers are put back this far before where they were last safe, and no nearer than
## CLEAR_OF to anything they could be put back onto.
const PUT_BACK := 3.0
const CLEAR_OF := 4.0
const PUT_BACK_SPEED := 9.0


## Where something is, and how a racer is getting on. Online copies send piece, lap, gate,
## launch, flight_time and side.
class State extends RefCounted:
	var piece := -1
	var s := 0.0
	var lat := 0.0
	## Metres from the ground, straight out from it (advance() and where() set it).
	var height := 0.0
	## The sample it was last near (a hint, so nothing has to be searched for).
	var index := 0
	## 0 before the lap line is first crossed, then 1 to the number of laps.
	var lap := 0
	## The last gate passed (-1 before the first).
	var gate := -1
	## The split whose ways aren't apart yet, or -1; and the floor being shared, or -1.
	var split := -1
	var apron := -1
	## The way taken at each split (-1 if not yet). Set it to say which way to look ahead.
	var route := PackedInt32Array()
	## The launch being flown, or -1; for how long; and how far to the side.
	var launch := -1
	var flight_time := 0.0
	var side := 0.0
	var off := false
	var missed := false
	var finished := false
	## The last good place on its own way.
	var safe_piece := 0
	var safe_s := 0.0
	var safe_lat := 0.0

	func copy(from: State) -> State:
		for key: String in ["piece", "s", "lat", "height", "index", "lap", "gate", "split", "apron", "launch",
				"flight_time", "side", "off", "missed", "finished", "safe_piece", "safe_s", "safe_lat"]:
			set(key, from.get(key))
		route = from.route.duplicate()
		return self


class Frame extends RefCounted:
	## Which way the piece goes and its overall up (no cross-slope, mounds or hills).
	var forward := Vector3.FORWARD
	var up := Vector3.UP
	var right := Vector3.RIGHT
	## 1/m, + turns right.
	var bend := 0.0
	## How far it can be ridden each way: the half widths, with any soft strip.
	var left_width := 8.0
	var right_width := 8.0
	## Its surface's name and settings in the middle, and whether that can be stood on.
	var surface := ""
	var settings := {}
	var walkable := false


class Place extends RefCounted:
	var transform := Transform3D.IDENTITY
	var standing := false
	var speed := 0.0


class Gate extends RefCounted:
	## The piece and distance, or -1 and 0 at a joint.
	var piece := -1
	var s := 0.0
	var joint := -1
	var progress := 0.0
	var split := -1
	var first := false
	var next := PackedInt32Array()


var data: TrackData
## Whether the slip road's fence is closed (track.gd sets it), and where it is.
var slip_closed := false
var slip_piece := -1
var slip_gate_s := 0.0
var gates: Array[Gate] = []
## The gate of each joint on the lap (-1 if it has none), and of each piece's own gates.
var joint_gates := PackedInt32Array()
var piece_gates: Array[PackedInt32Array] = []
var lap_gate := 0

## Answers from the private calls below, kept here so they don't make new objects.
var _s := 0.0
var _lat := 0.0
var _index := 0
var _height := 0.0
var _across := 0.0
var _along := 0.0
var _step_along := 0.0
var _scratch := State.new()
var _flight := Flight.new()


func _init(course: TrackData) -> void:
	data = course
	for p in data.pieces:
		if p.follows >= 0:
			slip_piece = p.index
			slip_gate_s = maxf(1.0, p.follow_full - 2.0)
	_make_gates()


# ---------------------------------------------------------------- the ground

## The cross-section at one sample: height above the centre line, and the slope across.
func _section(p: Piece, i: int, lat: float) -> void:
	var out := absf(lat)
	var sign_side := 1.0
	var half: float
	var high: float
	var most: float
	if lat >= 0.0:
		half = p.half_right[i]
		high = p.rise_right[i]
		most = p.floor_right[i] + p.soft_right[i]
	else:
		sign_side = -1.0
		half = p.half_left[i]
		high = p.rise_left[i]
		most = p.floor_left[i] + p.soft_left[i]
	var rise := 0.0
	_height = 0.0
	if high != 0.0:
		var u := minf(out / half, 1.0)
		rise = p.curve[i] * high * pow(u, p.curve[i] - 1.0) / half
		_height = high * pow(u, p.curve[i])
	# past the half width (a soft strip) it carries straight on, then stays level
	_height += rise * clampf(out - half, 0.0, maxf(0.0, most - half)) + p.tilt[i] * lat
	_across = rise * sign_side + p.tilt[i]
	if out > most + 0.01 and out > half:
		_across = p.tilt[i]


## The centre line's height between two samples, smooth in slope as well.
func _centre(p: Piece, i: int, t: float) -> float:
	var a := p.grade[i]
	var b := p.grade[i + 1]
	var from := p.pos[i].y
	var to := p.pos[i + 1].y
	return _hermite(from, to, a * p.step / sqrt(1.0 + a * a), b * p.step / sqrt(1.0 + b * b), t)


func _hermite(from: float, to: float, leaving: float, arriving: float, t: float) -> float:
	var t2 := t * t
	var t3 := t2 * t
	return from * (2.0 * t3 - 3.0 * t2 + 1.0) + leaving * (t3 - 2.0 * t2 + t) + to * (3.0 * t2 - 2.0 * t3) + arriving * (t3 - t2)


## The ground of one piece on its own, without steps: its height in the world. Also leaves
## its slope across in _across, and (but for the centre line's own) along in _along.
func _own(p: Piece, s: float, lat: float) -> float:
	var f := clampf(s / p.step, 0.0, float(p.n - 1))
	var i := mini(int(f), p.n - 2)
	var t := f - float(i)
	var y := _centre(p, i, t)
	if s < 0.0:
		y += s * p.grade[0] / sqrt(1.0 + p.grade[0] * p.grade[0])
	elif s > p.length:
		var last := p.grade[p.n - 1]
		y += (s - p.length) * last / sqrt(1.0 + last * last)
	_section(p, i, lat)
	var h := _height
	var across := _across
	_section(p, i + 1, lat)
	_along = (_height - h) / p.step
	_across = lerpf(across, _across, t)
	y += lerpf(h, _height, t)
	if p.wave_count > 0:
		var wave: Vector3 = Waves.shape(s, p.length, p.wave_count, p.wave_height, p.wave_grow, p.wave_broad)
		y += wave.x
		_along += wave.y
	for lump in p.relief:
		var ds := (s - lump[0]) / lump[2]
		var dl := (lat - lump[1]) / lump[3]
		var r := ds * ds + dl * dl
		if r < 1.0:
			# a raised cosine: level on top and all round its edge
			r = sqrt(r)
			y += lump[4] * 0.5 * (1.0 + cos(PI * r))
			if r > 0.0001:
				var k := -lump[4] * 0.5 * PI * sin(PI * r) / r
				_along += k * ds / lump[2]
				_across += k * dl / lump[3]
	for jump in p.jumps:
		var before := s - jump.s
		var aside := absf(lat - jump.lat) - jump.half
		if before > -jump.up and before < jump.down and aside < jump.side:
			var long := jump.up if before < 0.0 else jump.down
			var a := 1.0 - absf(before) / long
			var b := clampf(1.0 - aside / jump.side, 0.0, 1.0)
			var rise := a * a * (3.0 - 2.0 * a)
			var wide := b * b * (3.0 - 2.0 * b)
			y += jump.height * rise * wide
			_along -= jump.height * wide * 6.0 * a * (1.0 - a) / long * signf(before)
			_across -= jump.height * rise * 6.0 * b * (1.0 - b) / jump.side * signf(lat - jump.lat)
	return y


## The height of the ground in the world, without steps: every piece's, joined smoothly
## where it shares its floor. (surface_height adds the steps.)
func _ground(p: Piece, s: float, lat: float) -> float:
	var y := _own(p, s, lat)
	if p.shares.is_empty() and p.follows < 0:
		return y
	var across := _across
	var along := _along
	for share in p.shares:
		if signf(lat) != float(share.side):
			continue
		var out := absf(lat) - _half(p, s, share.side)
		var past := (s if share.at_start else p.length - s) - share.reach
		if out < -4.0 or past > SHARE_FADE:
			continue
		var mate := data.pieces[share.mate]
		var spot := _spot(p, s, lat)
		_project(mate, spot, _index_at(mate, s if share.at_start else mate.length - (p.length - s)))
		var other := _lat * float(-share.side) - _half(mate, _s, -share.side)
		var reach := WEDGE_APART + maxf(0.0, WEDGE_APART - out - other)
		var mine := smoothstep(0.0, 1.0, 0.5 + 0.5 * (other - out) / reach)
		if mine < 1.0:
			var theirs := _own(mate, _s, _lat)
			y = lerpf(y, lerpf(theirs, y, mine), 1.0 - smoothstep(0.0, SHARE_FADE, past))
	if p.follows >= 0:
		var host := data.pieces[p.follows]
		var spot := _spot(p, s, lat)
		_project(host, spot, _index_at(host, host.length - (p.length - s)))
		# the slip road bends to the loop's floor as it gets near it
		var away := Vector2(maxf(0.0, -_s), maxf(0.0, absf(_lat) - _half(host, _s, 1 if _lat > 0.0 else -1))).length()
		if away < FOLLOW_NEAR:
			y = lerpf(_own(host, _s, _lat), y, smoothstep(0.0, FOLLOW_NEAR, away))
	_across = across
	_along = along
	return y


## How far a step, gap or ramp raises the ground (or lowers it).
func step_height(p: Piece, s: float, lat: float) -> float:
	_step_along = 0.0
	for box in p.steps:
		if s >= box[0] and s < box[1] and lat >= box[2] and lat <= box[3]:
			_step_along = (box[5] - box[4]) / (box[1] - box[0])
			return lerpf(box[4], box[5], (s - box[0]) / (box[1] - box[0]))
	return 0.0


## The ground's height in the world, with everything.
func surface_height(piece: int, s: float, lat: float) -> float:
	var p := data.pieces[piece]
	return _ground(p, s, lat) + (step_height(p, s, lat) if not p.steps.is_empty() else 0.0)


## A point on the ground, or `lift` metres straight above it. On a launch, a point on its arc.
func surface_point(piece: int, s: float, lat: float, lift := 0.0) -> Vector3:
	var p := data.pieces[piece]
	if p.launch >= 0:
		Launch.at(self, p.launch, lat, s / p.length * data.launches[p.launch].time, _flight)
		return _flight.position + Vector3.UP * (lift - Launch.BODY)
	var spot := _spot(p, s, lat)
	spot.y = surface_height(piece, s, lat) + lift
	return spot


## Which way the ground itself faces, with the cross-slope, mounds, hills and ramps.
func normal(piece: int, s: float, lat: float) -> Vector3:
	var p := data.pieces[piece]
	if p.launch >= 0:
		return Vector3.UP
	if _shared_near(p, s, lat):
		var here := surface_point(piece, s, lat)
		var on := surface_point(piece, s + 0.25, lat) - here
		var side := surface_point(piece, s, lat + 0.25) - here
		return side.cross(on).normalized()
	_own(p, s, lat)
	var across := _across
	var along := _along
	if not p.steps.is_empty():
		step_height(p, s, lat)
		along += _step_along
	var f := clampf(s / p.step, 0.0, float(p.n - 1))
	var i := mini(int(f), p.n - 2)
	var t := f - float(i)
	var ahead := p.ahead[i].lerp(p.ahead[i + 1], t).normalized()
	var grade := lerpf(p.grade[i], p.grade[i + 1], t)
	var level := 1.0 / sqrt(1.0 + grade * grade)
	# the inside of a bend is shorter, so the same drop is steeper there
	var stretch := maxf(0.2, 1.0 - lat * lerpf(p.bend[i], p.bend[i + 1], t))
	var forward := Vector3(ahead.x * level * stretch, grade * level + along, ahead.y * level * stretch)
	return Vector3(-ahead.y, across, ahead.x).cross(forward).normalized()


## How hard the ground pulls sideways there (m/s2, + to the right) as it slopes across.
func gravity_side(piece: int, s: float, lat: float) -> float:
	var n := normal(piece, s, lat)
	var f := _heading(data.pieces[piece], s)
	# gravity along the ground, on the level line to the right
	return data.gravity * n.y * (n.x * -f.y + n.z * f.x)


## Where to aim for (metres to the side): the data's, or the middle of the widest clear gap.
func best_line(piece: int, s: float) -> float:
	var p := data.pieces[piece]
	return 0.0 if p.launch >= 0 else _read(p, p.best, s)


func surface_name(piece: int, s: float, lat := 0.0) -> String:
	var p := data.pieces[piece]
	if p.launch < 0:
		if lat > 0.0 and _read(p, p.soft_right, s) > 0.2 and lat > _read(p, p.floor_right, s):
			return "edge"
		if lat < 0.0 and _read(p, p.soft_left, s) > 0.2 and -lat > _read(p, p.floor_left, s):
			return "edge"
	for patch: Dictionary in p.patches:
		if s >= float(patch["from"]) and s < float(patch["to"]) and lat >= float(patch["left"]) and lat <= float(patch["right"]):
			return patch["surface"]
	return p.surface


func frame(piece: int, s: float, out: Frame) -> Frame:
	var p := data.pieces[piece]
	if p.launch >= 0:
		Launch.at(self, p.launch, 0.0, s / p.length * data.launches[p.launch].time, _flight)
		out.forward = _flight.velocity.normalized()
		out.right = out.forward.cross(Vector3.UP).normalized()
		out.up = out.right.cross(out.forward)
		out.bend = 0.0
		out.left_width = Launch.MOST_SIDE
		out.right_width = Launch.MOST_SIDE
		out.surface = ""
		out.settings = {}
		out.walkable = false
		return out
	var f := clampf(s / p.step, 0.0, float(p.n - 1))
	var i := mini(int(f), p.n - 2)
	var t := f - float(i)
	var ahead := p.ahead[i].lerp(p.ahead[i + 1], t).normalized()
	var grade := lerpf(p.grade[i], p.grade[i + 1], t)
	out.forward = Vector3(ahead.x, grade, ahead.y).normalized()
	out.right = Vector3(-ahead.y, 0.0, ahead.x)
	out.up = out.right.cross(out.forward)
	out.bend = lerpf(p.bend[i], p.bend[i + 1], t)
	out.left_width = lerpf(p.floor_left[i] + p.soft_left[i], p.floor_left[i + 1] + p.soft_left[i + 1], t)
	out.right_width = lerpf(p.floor_right[i] + p.soft_right[i], p.floor_right[i + 1] + p.soft_right[i + 1], t)
	out.surface = surface_name(piece, s)
	out.settings = data.surfaces[out.surface]
	out.walkable = bool(out.settings["walk"])
	return out


## How far `position` is from the ground at a state's place, straight out from the ground.
func clearance(state: State, position: Vector3) -> float:
	var up := normal(state.piece, state.s, state.lat)
	return (position.y - surface_height(state.piece, state.s, state.lat)) * up.y


## How high the roof is above the middle of the track there, or INF in the open.
func roof_height(piece: int, s: float) -> float:
	for roof in data.pieces[piece].roofs:
		if s >= roof.x and s <= roof.y:
			return roof.z
	return INF


## The side positions (left is below 0) past which a racer is off the course.
func limits(piece: int, s: float) -> Vector2:
	var p := data.pieces[piece]
	if p.launch >= 0:
		return Vector2(-20.0, 20.0)
	return Vector2(-_limit(p, s, -1), _limit(p, s, 1))


func _limit(p: Piece, s: float, side: int) -> float:
	var right := side > 0
	var floor_out := _read(p, p.floor_right if right else p.floor_left, s)
	var open := p.open_right if right else p.open_left
	if not open.is_empty() and _read(p, open, s) > 0.0:
		return floor_out + 14.0
	if (p.edge_right if right else p.edge_left) == "drop":
		return floor_out + 2.0
	return floor_out + _read(p, p.soft_right if right else p.soft_left, s) + _read(p, p.rim_right if right else p.rim_left, s) + 1.5


## Is a place on this piece off the course, as far as its edges, roof and ground go?
func is_off(piece: int, s: float, lat: float, height: float) -> bool:
	var p := data.pieces[piece]
	if p.launch >= 0:
		return false
	if lat > _limit(p, s, 1) or lat < -_limit(p, s, -1) or height < -2.5 or height > minf(40.0, roof_height(piece, s) + 2.0):
		return true
	# over a drop's edge: as soon as it's below it
	if height < -0.6 and absf(lat) > _half(p, s, 1 if lat > 0.0 else -1):
		return true
	return s < -1.5 or s > p.length + 1.5


# ---------------------------------------------------------------- hills

## Is this on a row of hills, or within `past` metres after one? (It looks back over a join.)
func wave_at(piece: int, s: float, past := 0.0) -> bool:
	var p := data.pieces[piece]
	if p.wave_count > 0 and s >= 0.0 and s < p.length + past:
		return true
	if past > 0.0 and s < past:
		for k in p.prev:
			if data.pieces[k].wave_count > 0:
				return true
	return false


## [height, slope, curve] of the hills there, all 0 off them (see scripts/waves.gd).
func wave_shape(piece: int, s: float) -> Vector3:
	var p := data.pieces[piece]
	if p.wave_count == 0:
		return Vector3.ZERO
	return Waves.shape(s, p.length, p.wave_count, p.wave_height, p.wave_grow, p.wave_broad)


func wave_dip(piece: int, s: float) -> float:
	var p := data.pieces[piece]
	return 0.0 if p.wave_count == 0 else Waves.dip(s, p.length, p.wave_count, p.wave_height, p.wave_grow, p.wave_broad)


# ---------------------------------------------------------------- finding places

func _read(p: Piece, values: PackedFloat32Array, s: float) -> float:
	var f := clampf(s / p.step, 0.0, float(p.n - 1))
	var i := mini(int(f), p.n - 2)
	return lerpf(values[i], values[i + 1], f - float(i))


func _half(p: Piece, s: float, side: int) -> float:
	return _read(p, p.half_right if side > 0 else p.half_left, s)


func _index_at(p: Piece, s: float) -> int:
	return clampi(int(s / p.step), 0, p.n - 2)


func _heading(p: Piece, s: float) -> Vector2:
	if p.launch >= 0:
		var d: Vector3 = data.launches[p.launch].direction
		return Vector2(d.x, d.z)
	var f := clampf(s / p.step, 0.0, float(p.n - 1))
	var i := mini(int(f), p.n - 2)
	return p.ahead[i].lerp(p.ahead[i + 1], f - float(i)).normalized()


## A point on a piece seen from above (its height is the centre line's).
func _spot(p: Piece, s: float, lat: float) -> Vector3:
	var f := clampf(s / p.step, 0.0, float(p.n - 1))
	var i := mini(int(f), p.n - 2)
	var t := f - float(i)
	var ahead := p.ahead[i].lerp(p.ahead[i + 1], t).normalized()
	var at := p.pos[i].lerp(p.pos[i + 1], t)
	if s < 0.0 or s > p.length:
		var grade := p.grade[0 if s < 0.0 else p.n - 1]
		var past := (s if s < 0.0 else s - p.length) / sqrt(1.0 + grade * grade)
		at += Vector3(ahead.x * past, grade * past, ahead.y * past)
	return at + Vector3(-ahead.y * lat, 0.0, ahead.x * lat)


## Finds _s, _lat and _index of a position on one piece, starting at a sample near it. Past
## either end, _s goes on below 0 or above the length.
func _project(p: Piece, position: Vector3, hint: int) -> void:
	var i := clampi(hint, 0, p.n - 2)
	var moved := 0
	var a := 0.0
	var b := 0.0
	for k in p.n:
		var from := p.pos[i]
		var to := p.pos[i + 1]
		var d := p.ahead[i]
		var e := p.ahead[i + 1]
		a = (position.x - from.x) * d.x + (position.z - from.z) * d.y
		b = (position.x - to.x) * e.x + (position.z - to.z) * e.y
		if a < 0.0 and i > 0 and moved <= 0:
			i -= 1
			moved = -1
		elif b > 0.0 and i < p.n - 2 and moved >= 0:
			i += 1
			moved = 1
		else:
			break
	var t := 0.0
	if b > 0.0:
		t = 1.0
	elif a > 0.0 and a - b > 0.000001:
		t = a / (a - b)
	_index = i
	_s = (float(i) + t) * p.step
	if a < 0.0 and i == 0:
		_s = a * sqrt(1.0 + p.grade[0] * p.grade[0])
	elif b > 0.0 and i == p.n - 2:
		_s = p.length + b * sqrt(1.0 + p.grade[p.n - 1] * p.grade[p.n - 1])
	var ahead := p.ahead[i].lerp(p.ahead[i + 1], t).normalized()
	var middle := p.pos[i].lerp(p.pos[i + 1], t)
	_lat = (position.z - middle.z) * ahead.x - (position.x - middle.x) * ahead.y


func _shared_near(p: Piece, s: float, lat: float) -> bool:
	if p.follows >= 0:
		return true
	for share in p.shares:
		if signf(lat) == float(share.side) and absf(lat) - _half(p, s, share.side) > -4.0 \
				and (s if share.at_start else p.length - s) - share.reach < SHARE_FADE:
			return true
	return false


## How badly a position fits the piece it would move onto (0 is on its floor). Leaves where
## it is there in _s, _lat and _index.
func _misfit(k: int, position: Vector3, velocity: Vector3, at_start: bool) -> float:
	var p := data.pieces[k]
	_project(p, position, 0 if at_start else p.n - 2)
	var keep_s := _s
	var keep_lat := _lat
	var keep_index := _index
	var out := maxf(0.0, maxf(_lat - _read(p, p.floor_right, _s) - _read(p, p.soft_right, _s),
			-_lat - _read(p, p.floor_left, _s) - _read(p, p.soft_left, _s)))
	var drop := position.y - _ground(p, keep_s, keep_lat)
	if drop < -1.5:
		out += -drop * 2.0
	elif drop > 6.0:
		out += (drop - 6.0) * 0.5
	var ahead := _heading(p, keep_s)
	if velocity.x * ahead.x + velocity.z * ahead.y < -1.0 and at_start:
		out += 0.5
	if not p.lap and not at_start:
		# going back down the loop, not up the slip road, where either would do
		out += 0.5
	_s = keep_s
	_lat = keep_lat
	_index = keep_index
	return out


## Moves a state to where `position` is now, from its last piece and the pieces joined to
## it. With `counts`, gates on the way are passed; what happened is returned.
func _follow(st: State, position: Vector3, velocity: Vector3, counts: bool) -> int:
	var did := 0
	var p := data.pieces[st.piece]
	var from := clampf(st.s, 0.0, p.length)
	_project(p, position, st.index)
	var going := 0
	for hop in 4:
		var on := p.next if _s > p.length else p.prev
		if (_s >= 0.0 and _s <= p.length) or (_s > p.length and going < 0) or (_s < 0.0 and going > 0):
			break
		going = 1 if _s > p.length else -1
		var keep_s := _s
		var keep_lat := _lat
		var keep_index := _index
		var best := -1
		var least := INF
		for k in on:
			if data.pieces[k].launch < 0:
				var misfit := _misfit(k, position, velocity, going > 0)
				if misfit < least:
					least = misfit
					best = k
		if best < 0 or least > 12.0:
			_s = keep_s
			_lat = keep_lat
			_index = keep_index
			break
		if going > 0 and counts:
			if keep_s - from < MOST_STEP:
				did |= _pass_between(st, p.index, from, p.length + 0.001)
				did |= _pass(st, joint_gates[p.to])
			from = 0.0
		p = data.pieces[best]
		_project(p, position, 0 if going > 0 else p.n - 2)
	if counts and going >= 0 and _s > from and _s - from < MOST_STEP:
		did |= _pass_between(st, p.index, from, _s)
	st.piece = p.index
	st.s = _s
	st.lat = _lat
	st.index = _index
	# past the line down the middle of a shared floor: it's the other way's
	st.apron = -1
	st.split = -1
	for share in p.shares:
		var out := _read(p, p.floor_right if share.side > 0 else p.floor_left, st.s)
		var near := (st.s if share.at_start else p.length - st.s) <= share.reach
		if near and st.lat * float(share.side) > out + 0.2:
			var mate := data.pieces[share.mate]
			var hint := st.s if share.at_start else mate.length - (p.length - st.s)
			_project(mate, position, _index_at(mate, hint))
			st.piece = mate.index
			st.s = _s
			st.lat = _lat
			st.index = _index
			p = mate
			break
	for share in p.shares:
		if (st.s if share.at_start else p.length - st.s) <= share.reach:
			st.apron = share.apron.id
		if share.at_start and st.s < share.decided:
			st.split = p.split
	return did


## Where a position is. With `hint`, only what is joined to that state's piece is looked at;
## without one (or when nothing near it fits), the whole course is, by side position,
## height and, with a `velocity`, direction. The hint isn't changed. Only `out` is made new,
## and only if it isn't given.
func where(position: Vector3, hint: State = null, velocity := Vector3.ZERO, out: State = null) -> State:
	if out == null:
		out = State.new()
	if hint != null and hint.piece >= 0 and data.pieces[hint.piece].launch < 0:
		out.piece = hint.piece
		out.s = hint.s
		out.index = hint.index
		_follow(out, position, velocity, false)
	else:
		_search(out, position, velocity)
	_measure(out, position)
	return out


## Could this position be on this piece? (For a piece received online.) If so `out` is there.
func fits(piece: int, s: float, position: Vector3, out: State) -> bool:
	if piece < 0 or piece >= data.pieces.size() or data.pieces[piece].launch >= 0:
		return false
	var p := data.pieces[piece]
	_project(p, position, _index_at(p, s))
	out.piece = piece
	out.s = _s
	out.lat = _lat
	out.index = _index
	_measure(out, position)
	return out.s > -4.0 and out.s < p.length + 4.0 and not is_off(piece, clampf(out.s, 0.0, p.length), out.lat, out.height)


func _search(st: State, position: Vector3, velocity: Vector3) -> void:
	var least := INF
	for p in data.pieces:
		if p.launch >= 0:
			continue
		var near := 0
		var nearest := INF
		for i in range(0, p.n, 6):
			var d := position.distance_squared_to(p.pos[i])
			if d < nearest:
				nearest = d
				near = i
		_project(p, position, near)
		var s := _s
		var lat := _lat
		var index := _index
		var drop := position.y - _ground(p, s, lat)
		var ahead := _heading(p, s)
		var score := absf(drop) * (3.0 if drop < -1.0 else 1.0) + maxf(0.0, maxf(-s, s - p.length)) * 3.0 \
				+ maxf(0.0, absf(lat) - _read(p, p.floor_right if lat > 0.0 else p.floor_left, s)) * 2.0
		if Vector2(velocity.x, velocity.z).dot(ahead) < -1.0:
			score += 4.0
		if not p.lap:
			score += 0.1
		if score < least:
			least = score
			st.piece = p.index
			st.s = s
			st.lat = lat
			st.index = index


func _measure(st: State, position: Vector3) -> void:
	st.height = clearance(st, position)
	st.off = is_off(st.piece, st.s, st.lat, st.height)


# ---------------------------------------------------------------- racing

## The state of the racer in grid place `slot` (up to 16, arranged in staggered rows of 6).
func start(slot: int) -> State:
	var st := State.new()
	st.route.resize(data.splits.size())
	st.route.fill(-1)
	var p := data.pieces[data.start[0] if not data.start.is_empty() else data.lap[0]]
	var row := slot / 6
	var col := slot % 6
	st.piece = p.index
	st.s = maxf(0.5, p.length - GRID_BACK - float(row) * 2.0)
	st.lat = (float(col) - 2.5) * GRID_SPACING + (0.55 if (row % 2 == 1) else 0.0)
	st.index = _index_at(p, st.s)
	_make_safe(st)
	return st


func grid_place(slot: int) -> Transform3D:
	var st := start(slot)
	var f := _heading(data.pieces[st.piece], st.s)
	return Transform3D(Basis.looking_at(Vector3(f.x, 0.0, f.y), Vector3.UP), surface_point(st.piece, st.s, st.lat, Launch.BODY))


## How far it is to where racers jump down off the start platform, or -INF anywhere else.
func platform_gap(state: State) -> float:
	for drop: Dictionary in data.drops:
		if int(drop["piece"]) == state.piece:
			return data.pieces[state.piece].length - state.s
	return -INF


## Is this racer still behind the slip road's fence (or too near it to close it on them)?
func behind_gate(state: State) -> bool:
	var p := data.pieces[state.piece]
	return state.launch < 0 and not p.lap and (state.piece != slip_piece or state.s < slip_gate_s + 1.5)


## Call once a physics step for every racer. Follows it to `position`, and returns what
## happened (GATE, LAP and so on, added together); `off` and `missed` are in the state.
## In a launch (state.launch is 0 or more) `position` isn't used: the race puts the racer
## where flight() says, and may move state.side. It ends by itself.
func advance(state: State, position: Vector3, velocity: Vector3, delta: float) -> int:
	if state.launch >= 0:
		return _fly(state, delta)
	var was_missed := state.missed
	var decided := state.split
	var was_split := data.pieces[state.piece].split
	var did := _follow(state, position, velocity, not state.off)
	_measure(state, position)
	var p := data.pieces[state.piece]
	if p.split >= 0 and state.split < 0 and state.route[p.split] != p.way:
		var past_start := true
		for share in p.shares:
			past_start = past_start and not (share.at_start and state.s < share.decided)
		if past_start:
			state.route[p.split] = p.way
			did |= SPLIT
	elif decided >= 0 and state.split < 0 and p.split == decided:
		did |= SPLIT
	if was_split >= 0 and p.split != was_split:
		state.route[was_split] = -1
	for k in p.next:
		var launch := data.pieces[k].launch
		if launch >= 0 and state.s > p.length - 0.3 and not state.off and state.height < minf(12.0, roof_height(state.piece, state.s)):
			did |= _pass_between(state, state.piece, state.s - 1.0, p.length + 0.001) | _pass(state, joint_gates[p.to])
			state.launch = launch
			state.flight_time = 0.0
			state.side = clampf(state.lat, -Launch.KEEP_SIDE, Launch.KEEP_SIDE)
			state.piece = k
			state.s = 0.0
			state.lat = state.side
			return did | LAUNCH
	if did & LAP and state.lap > data.laps:
		state.lap = data.laps
		state.finished = true
		did = (did & ~LAP) | FINISH
	if state.finished:
		did &= FINISH
		state.missed = false
	else:
		state.missed = _held(state) > 0.3
		if state.missed and not was_missed:
			did |= MISSED
	if not state.off and not state.missed and state.split < 0 and state.height > -0.3 and state.height < 1.5 and _clear(p, state.s, state.lat):
		_make_safe(state)
	return did


func _fly(state: State, delta: float) -> int:
	var L := data.launches[state.launch]
	state.flight_time += delta
	state.side = clampf(state.side, -Launch.MOST_SIDE, Launch.MOST_SIDE)
	state.lat = state.side
	state.height = 0.0
	state.off = false
	state.s = minf(state.flight_time / L.time, 1.0) * data.pieces[L.piece].length
	if state.flight_time < L.time:
		return 0
	var did := _pass(state, joint_gates[L.landing]) | LANDED
	state.launch = -1
	state.flight_time = 0.0
	state.piece = L.onto
	state.s = 0.0
	state.index = 0
	_make_safe(state)
	return did


func _make_safe(st: State) -> void:
	st.safe_piece = st.piece
	st.safe_s = st.s
	st.safe_lat = st.lat


## Laps done, plus the share of this one by expected time: below 0 before the lap line,
## `laps` at the finish, and never past a gate that hasn't been passed.
func progress(state: State) -> float:
	if state.finished:
		return float(data.laps)
	if state.lap == 0:
		return minf(0.0, _past_gate(state))
	return float(state.lap - 1) + _gate_progress(state) + minf(_past_gate(state), _to_next(state))


## The shared 0-to-1 scale: how much of a lap's expected time is behind this place. Below 0
## on the way to the lap line for the first time.
func share_of_lap(piece: int, s: float) -> float:
	var p := data.pieces[piece]
	var done := _read(p, p.clock, s)
	if p.lap:
		return lerpf(p.progress.x, p.progress.y, done)
	var left := p.seconds * (1.0 - done)
	var at := data.start.find(piece)
	for k in range(at + 1, data.start.size()):
		left += data.pieces[data.start[k]].seconds
	return -left / data.lap_time


func _gate_progress(st: State) -> float:
	return 0.0 if st.gate < 0 else gates[st.gate].progress


func _past_gate(st: State) -> float:
	var ahead := share_of_lap(st.piece, st.s) - _gate_progress(st)
	if not data.pieces[st.piece].lap:
		return ahead
	if st.lap == 0:
		return fposmod(ahead, 1.0) - 1.0
	# the quicker way round, so going back over the lap line counts as going back
	return fposmod(ahead + 0.5, 1.0) - 0.5


func _to_next(st: State) -> float:
	var most := 0.0
	if st.gate < 0:
		return 0.0
	for k in gates[st.gate].next:
		most = maxf(most, fposmod(gates[k].progress - gates[st.gate].progress, 1.0))
	return most


## Seconds past a gate that should have been passed.
func _held(st: State) -> float:
	if st.lap == 0:
		return 0.0
	return (_past_gate(st) - _to_next(st)) * data.lap_time


func _make_gates() -> void:
	joint_gates.resize(data.joints.size())
	joint_gates.fill(-1)
	for p in data.pieces:
		var own := PackedInt32Array()
		if p.lap:
			if joint_gates[p.from] < 0:
				var joint := Gate.new()
				joint.joint = p.from
				joint.progress = fposmod(p.progress.x, 1.0)
				joint_gates[p.from] = gates.size()
				gates.append(joint)
			for s in p.gates:
				var gate := Gate.new()
				gate.piece = p.index
				gate.s = s
				gate.progress = share_of_lap(p.index, s)
				gate.split = p.split
				own.append(gates.size())
				gates.append(gate)
		piece_gates.append(own)
	for p in data.pieces:
		if not p.lap:
			continue
		var own := piece_gates[p.index]
		if own.is_empty():
			gates[joint_gates[p.from]].next.append(joint_gates[p.to])
			continue
		gates[joint_gates[p.from]].next.append(own[0])
		gates[own[0]].first = p.split >= 0 and data.splits[p.split]["from"] == p.from
		for k in own.size():
			gates[own[k]].next.append(own[k + 1] if k + 1 < own.size() else joint_gates[p.to])
	lap_gate = joint_gates[data.lap_joint]


func _pass_between(st: State, piece: int, from: float, to: float) -> int:
	var did := 0
	for k in piece_gates[piece]:
		if gates[k].s > from and gates[k].s <= to:
			did |= _pass(st, k)
	return did


## Passes a gate if it's the one that comes next (or the first on another of a split's ways,
## for someone who went back and changed their mind).
func _pass(st: State, k: int) -> int:
	if k < 0 or st.finished:
		return 0
	if st.gate < 0:
		if k != lap_gate:
			return 0
	elif not gates[st.gate].next.has(k):
		if not (gates[k].first and gates[k].split == gates[st.gate].split):
			return 0
	st.gate = k
	if k == lap_gate:
		st.lap += 1
		return GATE | LAP
	return GATE


## Nothing here, or just after here, that a racer mustn't be put back onto.
func _clear(p: Piece, s: float, lat: float) -> bool:
	if lat > _half(p, s, 1) - 0.8 or lat < -_half(p, s, -1) + 0.8:
		return false
	for box in p.steps:
		if s > box[0] - CLEAR_OF and s < box[1] + 1.0:
			return false
	for jump in p.jumps:
		if s > jump.s - jump.up - 2.0 and s < jump.s + jump.down:
			return false
	for b in p.blocks:
		if s > b.s - CLEAR_OF - b.radius and s < b.s + b.radius + 1.0 and absf(lat - b.lat) < b.radius + 1.2:
			return false
	return true


## Where to put a racer back, and moves its state there: its last good place, never past a
## gate it hasn't passed and never another lap. In a flight, that's back before the launch.
## `further` is for someone who keeps coming back to the same trouble: its last gate.
func safe_place(state: State, further := false, out: Place = null) -> Place:
	if out == null:
		out = Place.new()
	var piece := state.safe_piece
	var s := state.safe_s - PUT_BACK
	var lat := state.safe_lat
	if state.launch >= 0:
		piece = data.launches[state.launch].before
		s = data.pieces[piece].length - 6.0
		lat = 0.0
	elif slip_closed and not data.pieces[piece].lap and (piece != slip_piece or s < slip_gate_s + 1.5):
		# shut in behind the slip road's fence: just before the lap line, still to cross it
		piece = data.pieces[slip_piece].follows
		s = data.pieces[piece].length - CLEAR_OF
		lat = 0.0
	elif further and state.gate >= 0:
		var gate := gates[state.gate]
		lat = 0.0
		if gate.piece >= 0:
			piece = gate.piece
			s = gate.s + 0.5
		else:
			s = 0.5
			for p in data.pieces:
				if p.lap and p.launch < 0 and p.from == gate.joint and (p.split < 0 or state.route[p.split] < 0 or state.route[p.split] == p.way):
					piece = p.index
					break
			for L in data.launches:
				if L.pad == gate.joint:
					piece = L.before
					s = data.pieces[piece].length - 6.0
		lat = best_line(piece, s)
	var p := data.pieces[piece]
	s = clampf(s, minf(0.5, p.length * 0.5), maxf(p.length - 1.0, p.length * 0.5))
	lat = clampf(lat, -_half(p, s, -1) * 0.6, _half(p, s, 1) * 0.6)
	# off anything in the way: back up the piece, or across to the clear line
	if not _clear(p, s, lat):
		lat = clampf(best_line(piece, s), -_half(p, s, -1) + 0.9, _half(p, s, 1) - 0.9)
		for tries in 12:
			if _clear(p, s, lat) or s <= 1.5:
				break
			s -= 1.0
	state.piece = piece
	state.s = s
	state.lat = lat
	state.index = _index_at(p, s)
	state.launch = -1
	state.flight_time = 0.0
	state.off = false
	state.missed = false
	state.height = Launch.BODY
	_make_safe(state)
	var up := normal(piece, s, lat)
	var f := _heading(p, s)
	out.standing = bool(data.surfaces[surface_name(piece, s, lat)]["walk"]) and up.y > cos(deg_to_rad(13.0))
	out.speed = 0.0 if out.standing else PUT_BACK_SPEED
	var forward := Vector3(f.x, 0.0, f.y).slide(up).normalized()
	out.transform = Transform3D(Basis.looking_at(forward, Vector3.UP), surface_point(piece, s, lat, 1.0))
	return out


## Where a racer in launch number `launch` is (see launch.gd). Fills in `out`.
func flight(launch: int, side: float, time: float, out: Flight) -> Flight:
	return Launch.at(self, launch, side, time, out)


## Where a state is on the minimap (pixels from its top left), always exactly on the line.
## On the way to the lap line for the first time, it waits just before it.
func mini_point(state: State) -> Vector2:
	var p := data.pieces[state.piece]
	var s := state.s
	if not p.lap:
		p = data.pieces[data.lap[data.lap.size() - 1]]
		s = p.length - 3.0
	var f := clampf(s / p.step, 0.0, float(p.n - 1))
	var i := mini(int(f), p.n - 2)
	return p.mini[i].lerp(p.mini[i + 1], f - float(i))


# ---------------------------------------------------------------- looking ahead

## The piece after this one, on a route (an empty one, or -1, is each split's usual way).
func next_piece(piece: int, route: PackedInt32Array) -> int:
	var p := data.pieces[piece]
	if p.next.size() == 1:
		return p.next[0]
	return _on_route(p.next, route)


func _on_route(choices: PackedInt32Array, route: PackedInt32Array) -> int:
	for k in choices:
		var q := data.pieces[k]
		if q.split < 0:
			if q.lap:
				return k
			continue
		var way := route[q.split] if q.split < route.size() else -1
		if q.way == (way if way >= 0 else data.usual[q.split]):
			return k
	return choices[0] if not choices.is_empty() else -1


## The place `metres` on from here (or back, below 0) along a route: piece, s and index.
## A launch counts as the level distance it covers. The side position is left as it was.
func ahead(piece: int, s: float, route: PackedInt32Array, metres: float, out: State) -> State:
	s += metres
	for hop in 30:
		var p := data.pieces[piece]
		if s > p.length:
			var on := next_piece(piece, route)
			if on < 0:
				break
			s -= p.length
			piece = on
		elif s < 0.0:
			var back := _on_route(p.prev, route)
			if back < 0:
				break
			piece = back
			s += data.pieces[piece].length
		else:
			break
	out.piece = piece
	out.s = clampf(s, 0.0, data.pieces[piece].length)
	out.index = _index_at(data.pieces[piece], out.s)
	return out


## How many metres `b` is ahead of `a` (below 0 is behind), along the route `a` would need
## to get there, or INF if that's more than `reach` or they're on different ways. Racers
## beside each other on a shared floor count as being on the same way.
func gap(a: State, b: State, reach := 80.0) -> float:
	if a.piece == b.piece:
		return b.s - a.s if absf(b.s - a.s) <= reach else INF
	if a.apron >= 0 and a.apron == b.apron:
		for share in data.pieces[a.piece].shares:
			if share.mate == b.piece:
				var spot := _spot(data.pieces[b.piece], b.s, b.lat)
				var p := data.pieces[a.piece]
				_project(p, spot, _index_at(p, b.s if share.at_start else p.length - (data.pieces[b.piece].length - b.s)))
				return _s - a.s
	var on := _reach(a.piece, data.pieces[a.piece].length - a.s, b, reach)
	if on < INF:
		return on
	var back := _reach(b.piece, data.pieces[b.piece].length - b.s, a, reach)
	return -back if back < INF else INF


func _reach(piece: int, metres: float, to: State, reach: float) -> float:
	for hop in 12:
		if metres > reach:
			return INF
		var p := data.pieces[piece]
		if p.next.has(to.piece):
			return metres + to.s if metres + to.s <= reach else INF
		piece = p.next[0]
		# at a split, the way that has it
		var target := data.pieces[to.piece]
		for k in p.next:
			if target.split >= 0 and data.pieces[k].split == target.split and data.pieces[k].way == target.way:
				piece = k
		metres += data.pieces[piece].length
	return INF


## [number, metres] of the next split ahead within `reach`, or [-1, 0]. data.splits has its
## ways. While its ways aren't apart yet, the split is 0 metres ahead.
func next_split(state: State, reach := 120.0) -> Vector2:
	if state.split >= 0:
		return Vector2(state.split, 0.0)
	var metres := data.pieces[state.piece].length - state.s
	var piece := state.piece
	for hop in data.pieces.size() + 1:
		var p := data.pieces[piece]
		if metres > reach:
			break
		if p.next.size() > 1:
			return Vector2(data.pieces[p.next[0]].split, metres)
		piece = next_piece(piece, state.route)
		metres += data.pieces[piece].length
	return Vector2(-1.0, 0.0)


## [number, metres] of the next launch ahead within `reach`, or [-1, 0].
func next_launch(state: State, reach := 120.0) -> Vector2:
	var metres := data.pieces[state.piece].length - state.s
	var piece := state.piece
	for hop in data.pieces.size() + 1:
		if metres > reach:
			break
		piece = next_piece(piece, state.route)
		if data.pieces[piece].launch >= 0:
			return Vector2(data.pieces[piece].launch, metres)
		metres += data.pieces[piece].length
	return Vector2(-1.0, 0.0)


## [number in data.jumps, metres to its edge] of the next small jump on this racer's way and
## side, or [-1, 0]. Just past an edge the metres are below 0, down to -`past`.
func next_jump(state: State, reach := 60.0, past := 6.0) -> Vector2:
	if state.launch >= 0:
		return Vector2(-1.0, 0.0)
	var metres := -state.s
	var piece := state.piece
	for hop in 6:
		if metres > reach:
			break
		var nearest := Vector2(-1.0, reach)
		for jump in data.pieces[piece].jumps:
			var off := metres + jump.s
			if off > -past and off < nearest.y and absf(state.lat - jump.lat) < jump.half + jump.side * 0.5:
				nearest = Vector2(jump.id, off)
		if nearest.x >= 0.0:
			return nearest
		metres += data.pieces[piece].length
		piece = next_piece(piece, state.route)
		if data.pieces[piece].launch >= 0:
			break
	return Vector2(-1.0, 0.0)


## How far it is to the next sharp step up at this side position, or -1.
func next_step_up(state: State, reach: float) -> float:
	var metres := -state.s
	var piece := state.piece
	var nearest := -1.0
	for hop in 4:
		var p := data.pieces[piece]
		if metres > reach or nearest >= 0.0:
			break
		for box in p.steps:
			for k in 2:
				var off := metres + box[k]
				if off > 0.0 and off < reach and (nearest < 0.0 or off < nearest) \
						and step_height(p, box[k] + 0.02, state.lat) - step_height(p, box[k] - 0.02, state.lat) > 0.1:
					nearest = off
		metres += p.length
		piece = next_piece(piece, state.route)
	return nearest


## Fills `found` with [number in data.blocks, metres ahead, side] for what stands in the way.
func obstacles_ahead(piece: int, s: float, route: PackedInt32Array, reach: float, found: Array[Vector3]) -> void:
	found.clear()
	var metres := -s
	for hop in 6:
		if metres > reach:
			return
		var p := data.pieces[piece]
		for b in p.blocks:
			var off := metres + b.s
			if off > -b.radius and off < reach:
				found.append(Vector3(b.id, off, b.lat))
		metres += p.length
		piece = next_piece(piece, route)
