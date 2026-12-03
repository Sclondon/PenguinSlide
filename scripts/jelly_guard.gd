extends Node3D
## Draws 1 to 3 jellies circling one racer. It only draws: the game decides the rules, the hits and
## the angle. Make one for each racer while the game loads (three nodes each, and nothing is
## made later). It stays until it's used up: nothing here runs on a timer.
##
##   show_count(n)            n jellies float out from the racer (0: the same as clear())
##   set_angle(radians)       where the circle has got to, the same on every copy
##   place(centre, up, forward, velocity, scale, gap)
##                            every frame, from _process. centre is 0.70 m x scale above what it's lying
##                            on. Don't use MeshPivot: it swings as the penguin leans. up is the
##                            ground's, never the leaning body's, so the circle doesn't roll.
##                            gap is how far off the ground it is (metres).
##   use_one(index, direction)  it has been used on something that way: it opens out and fades, with no pulse
##   zap_point(index, direction)  where the two touch: {position, direction}. Call it before
##                            use_one(), or use what use_one() returns (the same thing).
##   throw_one(index, from, to, time, up)  it flies to the ground at `to`. It lands, and waits there
##                            for JellyField.put_down() at the same spot, before or after it lands.
##   clear()                  they all fade away
##   jelly_positions()        the middle of each bell as drawn, in the circle's order
##   light_body(meshes)       only for the player: its light on these meshes. [] turns it off at once:
##                            do that while the penguin flashes, is ice or is being zapped.
##   set_light(...), set_look({...})   for every jelly: see jelly_look.gd
##
## orbit_point() has no state, so it gives every copy the same answer. While the jellies arrive
## (0.4 s) or spread out again (0.5 s), only jelly_positions() is where they're drawn.

const Look := preload("res://scripts/jelly_look.gd")
const MOST := 3
## The bell's radius, the circle's, how high it is above centre, each jelly's gentle rise and
## fall, how much lower it goes behind the racer, where the camera is, and how much higher
## ahead, where the racer would hide it (metres, for a racer at full size).
const SIZE := 0.38
const RADIUS := 1.80
## Each kind's circle, wide enough to clear it, its clothes and its lean (metres). Set `radius`
## from this, and pass the same number to orbit_point().
const RADII := {"first": 1.80, "gentoo": 1.76, "emperor": 1.90, "magellanic": 1.65, "macaroni": 1.70, "chinstrap": 1.70, "adelie": 1.72, "little_blue": 1.55, "king": 1.88, "royal": 1.76}
const HEIGHT := -0.10
const BOB := 0.05
const DIP := 0.16
const LIFT := 0.30
## From the centre to the ground.
const STAND := 0.70
const ARRIVE := 0.4
const SPREAD := 0.5
const FADE := 0.25
## A landed jelly waits this long for put_down() before it fades.
const WAIT := 2.0
## How big its light on the ground is (metres), here and on the track.
const POOL := 0.95
const TRACK_POOL := 1.5
const TRACK_SIZE := 0.50
const TRACK_HOVER := 0.52

## The arms stay in their resting place past this, then it's faded out between the next two (metres from the camera).
## Its circle: RADII[kind].
var radius := RADIUS
@export var detail_far := 18.0
@export var fade_from := 65.0
@export var fade_to := 85.0
## How see-through a jelly gets between the racer and the camera (0 doesn't change it).
@export var near_dim := 0.35

enum Mode { OFF, RING, ZAP, THROW, FADE }

## Thrown jellies that nobody has put down yet, from every guard (jelly_field.gd reads it).
static var thrown: Array[Dictionary] = []

var _all: Array[Dictionary] = []
## The circling ones, in order.
var _ring: Array[Dictionary] = []
var _angle := 0.0
var _angle_before := 0.0
var _turning := TAU / 1.6
var _scale := 1.0
var _up := Vector3.UP
var _forward := Vector3.FORWARD
var _velocity := Vector3.ZERO
var _lean := 0.0
var _placed := -1
var _centre := Vector3.ZERO
var _lit: Array[MeshInstance3D] = []
var _body_light: ShaderMaterial
var _body_in := 0.0


## Where a jelly is: `index` of `count`, spaced evenly. The only sums for the circle.
static func orbit_point(index: float, count: float, angle: float, centre: Vector3, up: Vector3, forward: Vector3, scale: float, radius := RADIUS) -> Vector3:
	var share := index / maxf(count, 1.0)
	var a := angle + TAU * share
	var side := forward.cross(up).normalized()
	var ahead := up.cross(side)
	var rise := HEIGHT + BOB * sin(angle - TAU * share) - DIP * smoothstep(0.1, 1.0, -sin(a)) + LIFT * smoothstep(0.0, 1.0, sin(a))
	return centre + ((side * cos(a) + ahead * sin(a)) * radius + up * rise) * scale


func _ready() -> void:
	top_level = true
	for k in MOST:
		var node := Look.make_node(self)
		_all.append({"node": node, "mode": Mode.OFF, "t": 0.0, "share": 0.0, "from": 0.0, "to": 0.0,
				"move": 1.0, "out": 0.0, "at": Vector3.ZERO, "near": true, "turn": Basis.IDENTITY, "size": SIZE, "solid": 1.0})
	set_process(false)


func _exit_tree() -> void:
	for j in _all:
		_let_go(j)
	_drop_light()


func show_count(n: int) -> void:
	n = clampi(n, 0, MOST)
	if n == 0:
		clear()
		return
	while _ring.size() > n:
		_start(_ring.pop_back(), Mode.FADE)
	# an idle one first, then one that's fading, popping, and last of all flying
	for mode: Mode in [Mode.OFF, Mode.FADE, Mode.ZAP, Mode.THROW]:
		for j in _all:
			if _ring.size() < n and j["mode"] == mode:
				_let_go(j)
				_start(j, Mode.RING)
				j["out"] = 0.0
				j["size"] = SIZE * _scale
				j["node"].start(Basis.IDENTITY)
				j["at"] = _centre
				j["move"] = -1.0		# new: it goes straight to its place
				_ring.append(j)
	_spread()


func set_angle(radians: float) -> void:
	_angle = radians


func clear() -> void:
	for j in _ring:
		_start(j, Mode.FADE)
	_ring.clear()


func jelly_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	for j in _ring:
		out.append(j["at"])
	return out


## `direction` points from the jelly to what it's touching. Left out, it's straight out from the racer.
func zap_point(index: int, direction := Vector3.ZERO) -> Dictionary:
	if index < 0 or index >= _ring.size():
		return {}
	var at: Vector3 = _ring[index]["at"]
	return Look.contact(at, direction if direction != Vector3.ZERO else at - _centre, SIZE * _scale)


func use_one(index: int, direction := Vector3.ZERO) -> Dictionary:
	var point := zap_point(index, direction)
	if point.is_empty():
		return point
	var j := _ring[index]
	_ring.remove_at(index)
	_start(j, Mode.ZAP)
	# it goes along with the racer as it pops
	j["away"] = point["direction"]
	_spread()
	return point


## `from` is where the game's throw starts, `to` is on the ground and `up` is the ground's.
func throw_one(index: int, from: Vector3, to: Vector3, time: float, up := Vector3.UP) -> void:
	if index < 0 or index >= _ring.size():
		return
	var j := _ring[index]
	_ring.remove_at(index)
	_start(j, Mode.THROW)
	j["start"] = j["at"]
	j["begin"] = from
	j["land"] = to
	j["land_up"] = up.normalized()
	j["time"] = maxf(0.05, time)
	j["big"] = j["size"]
	j["flow"] = _velocity
	j["taken"] = false
	thrown.append(j)
	_spread()


## Call with the penguin's body and what it's wearing (one extra draw each), and again when its
## clothes change. It comes in softly.
func light_body(meshes: Array) -> void:
	_drop_light()
	for mesh: MeshInstance3D in meshes:
		_lit.append(mesh)
	_body_in = 0.0


static func set_light(sun_direction: Vector3, sun_colour: Color, sky: Color, horizon: Color, ground: Color) -> void:
	Look.set_light(sun_direction, sun_colour, sky, horizon, ground)


static func set_look(values: Dictionary) -> void:
	Look.set_look(values)


func place(centre: Vector3, up: Vector3, forward: Vector3, velocity: Vector3, scale := 1.0, gap := 0.0) -> void:
	var frame := Engine.get_process_frames()
	var delta := 0.0 if frame == _placed else get_process_delta_time()
	_placed = frame
	_centre = centre
	_scale = scale
	_up = up.normalized()
	_forward = forward
	if delta > 0.0:
		# how hard it's turning, for the lean: 1 is hard right
		var bend := 0.0
		if velocity.length() > 2.0 and _velocity.length() > 2.0:
			bend = -_velocity.signed_angle_to(velocity, _up) / delta
		_lean = lerpf(_lean, clampf(bend * 0.8, -1.0, 1.0), 1.0 - exp(-6.0 * delta))
		_turning = lerpf(_turning, clampf(wrapf(_angle - _angle_before, -PI, PI) / delta, -8.0, 8.0), 1.0 - exp(-8.0 * delta))
	_angle_before = _angle
	_velocity = velocity
	var eye := _eye()
	var lamps: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
	for k in _ring.size():
		var j := _ring[k]
		j["out"] = minf(1.0, j["out"] + delta / ARRIVE)
		j["move"] = minf(1.0, j["move"] + delta / SPREAD)
		j["share"] = lerpf(j["from"], j["to"], smoothstep(0.0, 1.0, j["move"]))
		var count := float(_ring.size())
		var point := orbit_point(j["share"] * count, count, _angle, centre, _up, forward, scale, radius)
		var out := 1.0 - pow(1.0 - float(j["out"]), 3.0)
		j["at"] = centre.lerp(point, out)
		j["size"] = SIZE * scale * lerpf(0.25, 1.0, out)
		# bell up, leaning into the circle, the way it's going and the racer's own turn
		var away := (point - centre).slide(_up).normalized()
		var along := _up.cross(away) * signf(_turning)
		var bell := (_up - away * 0.22 + along * 0.26 + forward.cross(_up).normalized() * _lean * 0.35).normalized()
		_draw(j, bell, velocity + along * absf(_turning) * radius * scale * out, delta)
		# between the racer and the camera, it's a little more see-through
		var between := (point - centre).normalized().dot((eye - centre).normalized())
		j["solid"] = _seen(j, eye) * out * (1.0 - near_dim * smoothstep(0.45, 0.95, between))
		Look.send_state(j["node"], 0.0, j["solid"], 0.0, POOL * scale)
		Look.send_ground(j["node"], _up, centre - _up * (STAND * scale + gap))
		var lamp: Vector3 = j["at"]
		lamps[k] = Vector4(lamp.x, lamp.y, lamp.z, out)
	for j in _all:
		if j["mode"] == Mode.ZAP or j["mode"] == Mode.FADE:
			_go(j)
	_move_light(lamps, delta)


func _process(delta: float) -> void:
	var busy := false
	var eye := _eye()
	for j in _all:
		var mode: Mode = j["mode"]
		if mode == Mode.OFF or mode == Mode.RING:
			continue
		busy = true
		j["t"] += delta
		if mode == Mode.THROW:
			_fly(j, j["t"], delta, eye)
		else:
			_go(j)
	if not busy:
		set_process(false)


## Popping or fading: it goes along with the racer.
func _go(j: Dictionary) -> void:
	var node: MeshInstance3D = j["node"]
	var at: Vector3 = j["offset"] + (Vector3.ZERO if j["loose"] else _centre)
	if j["mode"] == Mode.ZAP:
		var u := minf(1.0, j["t"] / Look.ZAP_TIME)
		Look.put(node, at + j["away"] * 0.22 * smoothstep(0.25, 1.0, u) * _scale, j["turn"], j["size"])
		Look.send_state(node, u, j["solid"], 0.0, POOL * _scale)
		if u >= 1.0:
			_hide(j)
	else:
		Look.put(node, at, j["turn"], j["size"])
		Look.send_state(node, 0.0, j["solid"] * (1.0 - minf(1.0, j["t"] / FADE)), 0.0, TRACK_POOL if j["loose"] else POOL * _scale)
		if j["t"] >= FADE:
			_hide(j)


func _fly(j: Dictionary, t: float, delta: float, eye: Vector3) -> void:
	var up: Vector3 = j["land_up"]
	var rest: Vector3 = j["land"] + up * TRACK_HOVER
	var begin: Vector3 = j["begin"]
	var u := minf(1.0, t / j["time"])
	var was: Vector3 = j["at"]
	# it peels away from where it was in the circle and on to the arc
	var spot: Vector3 = begin.lerp(rest, u) + up * clampf(begin.distance_to(rest) * 0.12, 0.35, 1.6) * 4.0 * u * (1.0 - u)
	spot += ((j["start"] as Vector3) - begin) * (1.0 - smoothstep(0.0, 0.7, u))
	j["size"] = lerpf(j["big"], TRACK_SIZE, smoothstep(0.1, 1.0, u))
	var hop := Look.bounce(t - j["time"])
	j["at"] = spot + up * hop.x
	var speed: Vector3 = ((j["at"] as Vector3) - was) / maxf(delta, 0.001)
	if u >= 1.0:
		speed = Vector3.ZERO
	# the bell tips towards where it's going, and comes upright as it lands
	var tip := (1.0 - smoothstep(0.6, 1.0, u)) * smoothstep(0.0, 0.25, u)
	_draw(j, (up + speed.limit_length(1.0) * 0.6 * tip).normalized(), speed, delta, hop.y)
	j["solid"] = move_toward(float(j["solid"]), _seen(j, eye), delta * 3.0)
	var settled := clampf((t - j["time"]) / 0.9, 0.0, 1.0)
	Look.send_state(j["node"], 0.0, j["solid"], Look.BOB * settled, lerpf(POOL, TRACK_POOL, u))
	Look.send_ground(j["node"], up, j["land"])
	if t > j["time"] + WAIT:
		_let_go(j)
		_start(j, Mode.FADE)
		j["loose"] = true
		j["offset"] = j["at"]


## Turns it, sweeps its arms back, and puts it in place. `speed` is how it's moving.
func _draw(j: Dictionary, bell: Vector3, speed: Vector3, delta: float, squash := 1.0) -> void:
	var node: MeshInstance3D = j["node"]
	j["turn"] = Look.stand(bell, _forward)
	node.step(delta, speed, j["turn"], j["near"])
	Look.put(node, j["at"], j["turn"], j["size"], squash)
	node.visible = float(j["solid"]) > 0.004 or j["mode"] == Mode.RING and float(j["out"]) < 1.0


## 1 near, 0 once it's too far away to see. Also says whether its arms move.
func _seen(j: Dictionary, eye: Vector3) -> float:
	var gap := eye.distance_to(j["at"])
	j["near"] = gap < detail_far
	return 1.0 - smoothstep(fade_from, fade_to, gap)


func _eye() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	return cam.global_position if cam != null else _centre


func _start(j: Dictionary, mode: Mode) -> void:
	j["mode"] = mode
	j["t"] = 0.0
	j["loose"] = false
	j["offset"] = (j["at"] as Vector3) - _centre
	if mode != Mode.RING:
		set_process(true)


func _hide(j: Dictionary) -> void:
	j["mode"] = Mode.OFF
	j["node"].visible = false
	Look.send_state(j["node"], 0.0, 1.0, 0.0, 0.0)


## Nobody has to wait for it to land any more.
func _let_go(j: Dictionary) -> void:
	if j["mode"] == Mode.THROW:
		j["t"] = maxf(j["t"], j["time"])
		thrown.erase(j)


## jelly_field.gd has put this one down, and draws it from now on.
static func take(j: Dictionary) -> void:
	thrown.erase(j)
	j["mode"] = Mode.OFF
	if is_instance_valid(j["node"]):
		j["node"].visible = false


## Sends each one the short way to its place, without changing their order round the circle.
func _spread() -> void:
	var n := _ring.size()
	if n == 0:
		return
	var old := _ring.filter(func(j: Dictionary) -> bool: return j["move"] >= 0.0)
	if old.size() == n:
		var best := 0
		var least := INF
		for first in n:
			var moved := 0.0
			for k in n:
				moved += pow(wrapf(float(k) / n - _ring[(k + first) % n]["share"], -0.5, 0.5), 2.0)
			if moved < least - 0.0001:
				least = moved
				best = first
		_ring = _ring.slice(best) + _ring.slice(0, best)
	for k in n:
		var j := _ring[k]
		var share := float(k) / n
		if j["move"] < 0.0:
			j["from"] = share
			j["to"] = share
			j["move"] = 1.0
		else:
			j["from"] = share + wrapf(j["share"] - share, -0.5, 0.5)
			j["to"] = share
			j["move"] = 0.0
		j["share"] = j["from"]


func _move_light(lamps: Array[Vector4], delta: float) -> void:
	if _lit.is_empty():
		return
	var on := not _ring.is_empty() and float(Look.look[&"penguin"]) > 0.0
	_body_in = move_toward(_body_in, 1.0 if on else 0.0, delta / 0.3)
	if _body_in <= 0.0:
		_overlay(null)
		return
	if _body_light == null:
		_body_light = ShaderMaterial.new()
		_body_light.shader = Look.ON_PENGUIN
	_body_light.set_shader_parameter(&"lamps", lamps)
	_body_light.set_shader_parameter(&"amount", float(Look.look[&"penguin"]) * _body_in)
	_overlay(_body_light)


func _overlay(material: Material) -> void:
	for mesh in _lit:
		if is_instance_valid(mesh) and mesh.material_overlay != material:
			mesh.material_overlay = material


func _drop_light() -> void:
	_overlay(null)
	_lit.clear()
