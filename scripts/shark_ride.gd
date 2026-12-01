extends Node3D
## The shark a racer rides: only how it looks. The game has the rules, the path and the speed.
##
##   SharkRide.make_all(parent, 4)    while loading: every shark there will ever be
##   SharkRide.free_one(sharks)       one that isn't busy, or null
##   start(racer_look, where)         it leaps out of the track. `where` is a Transform3D: a point
##                                    on the surface under the racer, with the surface's up as its Y
##   place(position, forward, up, speed, turn, scale)
##                                    every physics step until busy() is false. `position` is the
##                                    racer's own (GROUND above what it's on). On the ground, `up`
##                                    is the surface's. In the air, `forward` is the way it's
##                                    moving, and call set_surface() first. turn: -1 left, 1 right
##   pose(normal)                     where to draw the penguin: pass where it would be without
##                                    the shark. It blends there and back, so call it every step while
##                                    busy()
##   wants_ride()                     play the `ride` clip? When it's false, choose as usual, so
##                                    it goes back to its belly, its butt or its feet by itself
##   stop("toss") / stop("dive")      the item's over / it was cut short. After "dive" the penguin
##                                    drops to where it would normally be, or is there at once if
##                                    that's far away
##   clear()                          gone at once (between races)
##
## `grip_transform()` is where the penguin's model goes while it rides, the same for every kind:
## the `ride` clip puts the belly and flippers right. `grip_point()` is where they hold the fin.
##
## Everything moves in the physics step, like the penguin, so physics interpolation keeps them
## together. Call place() and then pose() in the same step.

## The shark has just come out of the track or gone into it: for a splash. `way` is up.
signal broke(point: Vector3, way: Vector3, coming_out: bool)

const SCENE := "res://models/items/shark.glb"
const SHADER := preload("res://shaders/shark.gdshader")
## From the racer's centre down to the ground.
const GROUND := 0.70
## The penguin's origin while it rides, above the ground. The belly of the shark is 0.10 clear.
const SEAT := 1.43
## Between the flippers, on the fin, from the penguin's origin (tools/penguin_ride.py).
const GRIP := Vector3(0.0, -0.43, -0.79)
## In a bubble: how big, and the middle of it, in the model's own metres.
const BUBBLE_SCALE := 0.345
const BUBBLE_MIDDLE := Vector3(0.0, -0.74, -0.30)
const BUBBLE_BEATS := 0.7
const BUBBLE_SWING := 0.75
## Its lowest points: belly, side fins, chin and tail. None of them may go into the ground.
const LOW: Array[Vector3] = [
	Vector3(0.0, -1.33, -0.75), Vector3(1.165, -1.15, -0.28), Vector3(-1.165, -1.15, -0.28),
	Vector3(0.0, -1.10, -1.74), Vector3(0.0, -1.29, 1.21),
]

## Further than this in one step (m), and the racer has been put somewhere else.
const MOVED := 4.0

@export var arrive_time := 0.5
@export var leave_time := 0.6
@export var dive_time := 0.4
## How far to one side it comes out and goes in (m).
@export var beside := 1.15
## How much it leans into a full turn, and rocks as it swims (degrees).
@export var lean_deg := 24.0
@export var rock_deg := 2.2
## Tail beats a second, standing still and at 50 m/s.
@export var slow_beats := 1.6
@export var fast_beats := 2.9
## How quickly it follows a new direction, and a turn (1 / seconds).
@export var follow := 16.0
@export var turn_follow := 8.0
## The least it's ever clear of the ground (m), and how fast it comes back down (m/s).
@export var clearance := 0.06
@export var settle := 2.0

enum {IDLE, ARRIVE, RIDE, TOSS, DIVE}

## Who's riding: what was given to start().
var rider: Object

var _state := IDLE
var _t := 0.0
var _ride_t := 0.0
var _side := 1.0			# which side it comes from: 1 right
var _fresh := true
var _at := Vector3.ZERO		# the racer
var _forward := Vector3.FORWARD
var _up := Vector3.UP
var _velocity := Vector3.ZERO
var _speed := 0.0
var _turn := 0.0
var _scale := 1.0
var _arch := 0.0
var _phase := 0.0
var _lift := 0.0
var _placed := false
var _ground_at := Vector3.ZERO
var _ground_up := Vector3.UP
var _ground_given := false
var _out := false
var _seat := Transform3D.IDENTITY		# where the penguin rides, without the shark's leap or dive
var _from := Transform3D.IDENTITY		# the penguin as last drawn, from where it would normally be
var _from_at := Vector3.ZERO
var _body: MeshInstance3D

## Optional: func(point: Vector3) -> Vector3, the nearest point of the surface below or above it
## (Vector3.INF for none). Then nothing goes into a dip, a ridge or a bank. It's called five
## times a step while it's busy. Left out, the ground is taken as flat.
var surface := Callable()

static var _mesh: Mesh
static var _material: ShaderMaterial


## Every shark there will ever be, hidden.
static func make_all(parent: Node, count := 4) -> Array:
	var out := []
	for k in count:
		var shark: Node3D = load("res://scripts/shark_ride.gd").new()
		parent.add_child(shark)
		out.append(shark)
	return out


static func free_one(sharks: Array) -> Node3D:
	for shark: Node3D in sharks:
		if not shark.busy():
			return shark
	return null


## The small one for a bubble: put this node at the bubble's middle. It swims by itself.
static func item() -> Node3D:
	var holder := Node3D.new()
	var mesh := _new_body()
	mesh.scale = Vector3.ONE * BUBBLE_SCALE
	mesh.position = -BUBBLE_MIDDLE * BUBBLE_SCALE
	holder.add_child(mesh)
	mesh.set_instance_shader_parameter(&"swim_speed", BUBBLE_BEATS)
	mesh.set_instance_shader_parameter(&"size", BUBBLE_SWING)
	return holder


static func _new_body() -> MeshInstance3D:
	if _mesh == null:
		var scene: Node = (load(SCENE) as PackedScene).instantiate()
		_mesh = (scene.find_child("shark", true, false) as MeshInstance3D).mesh
		scene.free()
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_material.set_shader_parameter(&"albedo_tex", (_mesh.surface_get_material(0) as BaseMaterial3D).albedo_texture)
	var body := MeshInstance3D.new()
	body.mesh = _mesh
	body.material_override = _material
	body.extra_cull_margin = 0.5		# it bends outside its box
	return body


func _ready() -> void:
	_body = _new_body()
	add_child(_body)
	top_level = true
	clear()


## Draws it for the warm-up. Call clear() after a few frames.
func warm(at: Transform3D) -> void:
	show()
	global_transform = at
	_body.set_instance_shader_parameter(&"cut", Vector4(0.0, 1.0, 0.0, -at.origin.y + 1.0))


func busy() -> bool:
	return _state != IDLE


## False if it's already busy.
func start(racer_look: Object, where: Transform3D, from_right := true) -> bool:
	if busy():
		return false
	rider = racer_look
	_state = ARRIVE
	_t = 0.0
	_ride_t = 0.0
	_side = 1.0 if from_right else -1.0
	_fresh = true
	_lift = 0.0
	_arch = 0.0
	_out = false
	_placed = false
	set_surface(where.origin, where.basis.y)
	return true


## Where the track's surface is, for going into it and coming out. Only needed in the air:
## otherwise it's GROUND below the racer.
func set_surface(point: Vector3, up: Vector3) -> void:
	_ground_at = point
	_ground_up = up.normalized()
	_ground_given = true


func place(at: Vector3, forward: Vector3, up: Vector3, speed: float, turn: float, scale_now := 1.0) -> void:
	if not busy():
		return
	var delta := get_physics_process_delta_time()
	var way := (forward - up * forward.dot(up)).normalized()
	if _fresh:
		_forward = way
		_up = up
		_turn = turn
	_velocity = way * speed
	_at = at
	_speed = speed
	_scale = scale_now
	_turn = lerpf(_turn, clampf(turn, -1.0, 1.0), 1.0 - exp(-turn_follow * delta))
	# how fast its nose drops, so it arches over the top of a leap
	var share := 1.0 - exp(-follow * delta)
	var before := _forward
	_forward = _forward.lerp(way, share).normalized()
	_up = _up.lerp(up, share)
	_up = (_up - _forward * _up.dot(_forward)).normalized()
	var dropping := -(_forward - before).dot(_up) / maxf(delta, 0.001)
	_arch = lerpf(_arch, clampf(dropping * 0.9, -0.6, 1.0), 1.0 - exp(-6.0 * delta))
	if not _ground_given:
		_ground_at = at - up * GROUND
		_ground_up = up
	_ground_given = false
	_placed = true
	_show(delta)


## "toss": it throws the penguin gently ahead and dives. Anything else: it only dives.
func stop(how := "toss") -> void:
	if _state == IDLE or _state == TOSS or _state == DIVE:
		return
	# (not yet on its back, so there's nothing to throw)
	_state = TOSS if how == "toss" and _state == RIDE else DIVE
	_t = 0.0


func clear() -> void:
	_state = IDLE
	rider = null
	_fresh = true
	_from = Transform3D.IDENTITY
	hide()


func wants_ride() -> bool:
	return _state == RIDE or (_state == ARRIVE and _t > arrive_time * 0.2) or (_state == TOSS and _t < leave_time * 0.15)


## Where the penguin's model goes while it rides.
func grip_transform() -> Transform3D:
	return global_transform


func grip_point() -> Vector3:
	return global_transform * GRIP


## Where to draw the penguin, if it would normally be at `normal`.
func pose(normal: Transform3D) -> Transform3D:
	var out := _pose(normal)
	if _state != DIVE:
		_from = normal.affine_inverse() * out
		_from_at = normal.origin
	return out


func _pose(normal: Transform3D) -> Transform3D:
	match _state:
		RIDE:
			return grip_transform()
		ARRIVE:
			# scooped up: it's lifted over the shark's back, then settles on it
			var u := clampf(_t / arrive_time, 0.0, 1.0)
			return _between(normal, _seat, smoothstep(0.02, 0.55, u), Vector3.UP * 0.55 * sin(PI * u))
		TOSS:
			var v := clampf(_t / leave_time, 0.0, 1.0)
			var hop := sin(PI * v)
			return _between(_seat, normal, smoothstep(0.1, 1.0, v), Vector3(0.0, 0.85 * hop, -1.15 * hop))
		DIVE:
			if normal.origin.distance_to(_from_at) > MOVED:
				_from = Transform3D.IDENTITY		# put somewhere else
			_from_at = normal.origin
			var d := clampf(_t / (dive_time * 0.8), 0.0, 1.0)
			return _between(normal * _from, normal, smoothstep(0.0, 1.0, d), Vector3.UP * 0.35 * sin(PI * d))
	return normal


## For the game's dust: {"at", "way" (backwards), "power" (0 to 1)}, under each side fin and the
## tail. Power is 0 in the air and while it's under the track.
func wake_points() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not busy():
		return out
	for low: Vector3 in [Vector3(0.55, -1.33, -0.5), Vector3(-0.55, -1.33, -0.5), Vector3(0.0, -1.33, 1.1)]:
		var point := global_transform * low
		var height := (point - _ground_at).dot(_ground_up)
		var power := clampf(1.0 - absf(height - 0.1) / 0.6, 0.0, 1.0) * clampf(_speed / 30.0, 0.2, 1.0)
		out.append({"at": point - _ground_up * height, "way": (-_forward + _ground_up * 0.4).normalized(), "power": power})
	return out


func _physics_process(delta: float) -> void:
	if _state == IDLE:
		return
	if not _placed and not _fresh:
		# the racer has gone: carry on the way it was going, and dive
		_at += _velocity * delta * 0.6
		_ground_at += _velocity * delta * 0.6
		_show(delta)
	_placed = false
	_t += delta
	_ride_t += delta
	if _state == ARRIVE and _t >= arrive_time:
		_state = RIDE
		_t = 0.0
	elif (_state == TOSS and _t >= leave_time) or (_state == DIVE and _t >= dive_time):
		clear()


func _show(delta: float) -> void:
	var beats := lerpf(slow_beats, fast_beats, clampf(_speed / 50.0, 0.0, 1.0))
	_phase = fposmod(_phase + delta * beats, 1.0)
	var swing := sin(TAU * _phase)
	# level with the ground under the racer, leaning into the turn and rocking as it swims
	var turned := Basis.looking_at(_forward, _up).rotated(_up, deg_to_rad(rock_deg) * swing)
	turned = turned.rotated(_forward, deg_to_rad(lean_deg) * _turn + deg_to_rad(rock_deg) * 0.8 * swing)
	var base := _at + _up * (SEAT * _scale - GROUND)
	_seat = Transform3D(turned.scaled(Vector3.ONE * _scale), base)

	var off := Vector3.ZERO			# right, up and forward, at full size
	var pitch := 0.0
	var roll := 0.0
	var arch := _arch
	var swing_size := 1.0
	var gap := maxf(0.0, (_at - _ground_at).dot(_ground_up) - GROUND) / maxf(_scale, 0.1)
	match _state:
		ARRIVE:
			var u := clampf(_t / arrive_time, 0.0, 1.0)
			var rise := 1.0 - pow(1.0 - u, 2.2)
			off = Vector3(_side * beside * (1.0 - smoothstep(0.05, 0.62, u)),
					-(1.95 + gap) * (1.0 - rise) - 0.10 * sin(PI * u), -0.5 * (1.0 - u) * (1.0 - u))
			pitch = 40.0 * (1.0 - smoothstep(0.2, 0.95, u))
			roll = -_side * 22.0 * (1.0 - smoothstep(0.1, 0.9, u))
			arch = 0.7 * sin(PI * u)
			swing_size = 0.6 + 0.4 * u
		RIDE:
			# it gives a little as the penguin lands on it
			off.y = -0.09 * sin(_t * 15.0) * exp(-_t * 6.0)
		TOSS:
			var v := clampf(_t / leave_time, 0.0, 1.0)
			off = Vector3(_side * 1.25 * smoothstep(0.2, 0.85, v),
					0.30 * sin(PI * minf(1.0, v * 1.7)) - (3.10 + gap) * pow(maxf(0.0, v - 0.22) / 0.76, 1.5), 0.8 * v)
			pitch = 16.0 * sin(PI * minf(1.0, v * 2.2)) - 52.0 * smoothstep(0.28, 0.85, v)
			roll = _side * 24.0 * smoothstep(0.15, 0.6, v)
			arch = sin(PI * v)
		DIVE:
			var d := clampf(_t / dive_time, 0.0, 1.0)
			off = Vector3(_side * 1.25 * smoothstep(0.0, 0.7, d), -(3.00 + gap) * pow(d, 1.35), 0.4 * d)
			pitch = -50.0 * smoothstep(0.0, 0.8, d)
			arch = 0.8 * sin(PI * d)
	var under := _state != RIDE
	var basis_now := turned.rotated(turned.x, deg_to_rad(pitch))
	basis_now = basis_now.rotated(_forward, deg_to_rad(roll))
	var level := Basis.looking_at(_forward, _up)
	var where := base + level * Vector3(off.x, off.y, -off.z) * _scale
	var shown := Transform3D(basis_now.scaled(Vector3.ONE * _scale), where)
	# kept clear of the ground, however it leans and whatever shape that is
	var need := _needed(shown if not under else _seat)
	_lift = need if need > _lift else move_toward(_lift, need, settle * delta)
	var share := 1.0
	if _state == TOSS:
		share = 1.0 - smoothstep(0.3, 0.7, _t / leave_time)
	elif _state == DIVE:
		share = 1.0 - smoothstep(0.0, 0.5, _t / dive_time)
	elif _state == ARRIVE:
		share = smoothstep(0.3, 1.0, _t / arrive_time)
	shown.origin += _ground_up * _lift * share
	_seat.origin += _ground_up * _lift
	global_transform = shown
	if _fresh:
		_fresh = false
		show()
		reset_physics_interpolation()
	_body.set_instance_shader_parameter(&"phase", _phase)
	_body.set_instance_shader_parameter(&"turn", _turn)
	_body.set_instance_shader_parameter(&"arch", arch)
	_body.set_instance_shader_parameter(&"size", swing_size)
	_body.set_instance_shader_parameter(&"cut",
			Vector4(_ground_up.x, _ground_up.y, _ground_up.z, -_ground_up.dot(_ground_at)) if under else Vector4.ZERO)
	_say_if_broke(under)


## How much higher it must be for nothing to go into the ground (m).
func _needed(at: Transform3D) -> float:
	var most := 0.0
	for low: Vector3 in LOW:
		var point := at * low
		var ground := _ground_at
		if surface.is_valid():
			var found: Vector3 = surface.call(point)
			if found.is_finite():
				ground = found
			else:
				continue
		elif (_at - _ground_at).dot(_ground_up) > GROUND + 0.3:
			continue		# well up in the air
		most = maxf(most, clearance * _scale - (point - ground).dot(_ground_up))
	return minf(most, 1.5)


func _say_if_broke(under: bool) -> void:
	var nose := global_transform * Vector3(0.0, -0.9, -1.2)
	var out_now := (nose - _ground_at).dot(_ground_up) > 0.0
	if under and out_now != _out:
		broke.emit(nose - _ground_up * (nose - _ground_at).dot(_ground_up), _ground_up, out_now)
	_out = out_now


## From one place to another, with a hop on top (right, up, back, in the racer's own size).
func _between(from: Transform3D, to: Transform3D, share: float, hop: Vector3) -> Transform3D:
	var out := from.interpolate_with(to, share)
	out.origin += Basis.looking_at(_forward, _up) * hop * _scale
	return out
