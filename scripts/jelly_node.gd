extends MeshInstance3D
## One moon jelly: Gulp's mesh, with the movement from Gulp's scripts/moon_jelly.gd (its beat, how far
## each beat opens it, the four arms as rope chains, and the fringe's trail).
##
## Gulp's jelly swims at up to about 0.8 m/s. These go at 45, which would pull the arms out
## straight. So the chains are worked out in a space that moves along with the jelly, at Gulp's
## usual size, and only feel water going past at up to WATER. Everything else is Gulp's.

const SWING := 0.9
const LAG := 0.3
const CLOSING := 0.36
const ARMS := 4
const ARM_POINTS := 10
const ARM_ROOT := 0.07
const ARM_LONG := 0.85
const ARM_DRAG := 2.5
const ARM_SPRING := 70.0
const ARM_SINK := 0.05
## The bell's radius the chains are worked out at, and the fastest water they feel (m/s).
const SIM := 0.25
const WATER := 0.8
## Gulp's script's own brightness. Its sea uses 1.7, because its water is lighter; here that went white.
const GLOW := 0.75

var beat_seconds := randf_range(2.0, 2.9) * 1.18
var look_material: ShaderMaterial
var beat_strength := 1.0

var _clock := randf() * 30.0
var _beat := randf()
var _open := 0.3
var _open_goal := 0.3
var _trail := Vector3.ZERO
var _frame := Basis.IDENTITY
var _points := PackedVector3Array()
var _before := PackedVector3Array()
var _local := PackedVector3Array()


## Lays the arms where they belong. Call it when it's shown somewhere new.
func start(turned: Basis) -> void:
	_trail = Vector3.ZERO
	_frame = turned.scaled_local(Vector3.ONE * SIM)
	_lay()
	_send()


## Carries on exactly from another one.
func copy_from(other: MeshInstance3D) -> void:
	for id: StringName in [&"beat_seconds", &"_clock", &"_beat", &"_open", &"_open_goal", &"_trail", &"_frame"]:
		set(id, other.get(id))
	_points = other._points.duplicate()
	_before = other._before.duplicate()
	_send()


## Each frame. `turned` is how it's facing. Past `near`, its arms stay in their resting place.
func step(delta: float, velocity: Vector3, turned: Basis, near := true) -> void:
	delta = minf(delta, 0.05)
	if delta <= 0.0:
		return
	_frame = turned.scaled_local(Vector3.ONE * SIM)
	_clock = fposmod(_clock + delta, 3600.0)
	_open = lerpf(_open, _open_goal, 1.0 - exp(-1.6 * delta))
	_beat += delta / beat_seconds
	if _beat >= 1.0:
		_beat = fposmod(_beat, 1.0)
		# about one beat in three opens right out
		_open_goal = randf_range(0.95, 1.25) if randf() < 0.35 else randf_range(0.25, 0.45)
	var felt := velocity.limit_length(WATER)
	if near and not _points.is_empty():
		_arms(delta, felt)
	else:
		_lay()
	var back := -(turned.inverse() * felt) * 3.2
	_trail = _trail.lerp(back.limit_length(1.1), 1.0 - exp(-1.0 * delta))
	_send()


func _arms(delta: float, felt: Vector3) -> void:
	var piece := ARM_LONG * SIM / (ARM_POINTS - 1)
	var keep := exp(-ARM_DRAG * delta)
	var past := felt * delta * (1.0 - keep)
	for k in ARMS:
		var base := k * ARM_POINTS
		var root := _arm_rest(k, 0)
		_points[base] = root
		_before[base] = root
		for i in range(1, ARM_POINTS):
			var p := _points[base + i]
			var share := float(i) / (ARM_POINTS - 1)
			var pull := (_arm_rest(k, i) - p) * ARM_SPRING * lerpf(1.0, 0.0, smoothstep(0.72, 1.0, share))
			var stir := Vector3(sin(_clock * 0.7 + p.z * 2.1 + k), 0.0, cos(_clock * 0.6 + p.x * 1.9 + k * 2.0)) * 0.12 * share
			var moved := (p - _before[base + i]) * keep - past + (pull + stir + Vector3.DOWN * ARM_SINK) * delta * delta
			_before[base + i] = p
			_points[base + i] = p + moved
		for again in 3:
			for i in range(1, ARM_POINTS):
				var from := _points[base + i - 1]
				var to := _points[base + i] - from
				var long := to.length()
				if long > 0.00001:
					_points[base + i] = from + to * (piece / long)


func _lay() -> void:
	_points.resize(ARMS * ARM_POINTS)
	for k in ARMS:
		for i in ARM_POINTS:
			_points[k * ARM_POINTS + i] = _arm_rest(k, i)
	_before = _points.duplicate()


func _send() -> void:
	var to_local := _frame.inverse()
	_local.resize(_points.size())
	for i in _points.size():
		_local[i] = to_local * _points[i]
	look_material.set_shader_parameter(&"arm_pts", _local)
	look_material.set_shader_parameter(&"clock", _clock)
	look_material.set_shader_parameter(&"beat", _beat)
	look_material.set_shader_parameter(&"open", _open)
	look_material.set_shader_parameter(&"trail", _trail)
	look_material.set_shader_parameter(&"brightness", GLOW * (1.0 + 0.25 * beat_strength * _squeeze(_beat)))


func _squeeze(x: float) -> float:
	x = fposmod(x, 1.0)
	var through := 0.5 * x / CLOSING if x < CLOSING else 0.5 + 0.5 * (x - CLOSING) / (1.0 - CLOSING)
	return 0.5 - 0.5 * cos(through * TAU)


## A point of the bell as the beat has bent it: the same sums as `bend` in the shader.
func _bend(p: Vector3) -> Vector3:
	var reach := Vector2(p.x, p.z).length()
	var rim := smoothstep(0.12, 1.0, reach)
	var q := _squeeze(_beat - LAG * rim)
	var round_it := atan2(p.z, p.x)
	var lump := 1.0 + 0.07 * sin(round_it * 3.0 + _beat * TAU) + 0.04 * sin(round_it * 5.0 - _clock * 0.9)
	var swing := SWING * (q * (1.0 + _open) - _open) * rim * lump
	var arm := Vector2(reach - 0.25, p.y - 0.15)
	var swung := Vector2(arm.x * cos(swing) + arm.y * sin(swing), arm.y * cos(swing) - arm.x * sin(swing))
	var grown := (0.25 + swung.x) / maxf(reach, 0.0001)
	return Vector3(p.x * grown, 0.15 + swung.y + 0.07 * _squeeze(_beat) + 0.012 * sin(reach * 9.0 - _beat * TAU * 2.0) * rim * (0.4 + 0.6 * q), p.z * grown)


func _arm_rest(k: int, i: int) -> Vector3:
	var a := PI * 0.25 + k * PI * 0.5
	var reach := lerpf(ARM_ROOT, 0.86, float(i) / (ARM_POINTS - 1))
	var tilt := asin(pow(reach, 1.25))
	return _frame * _bend(Vector3(cos(a) * reach, 0.2 * pow(cos(tilt), 0.8) - 0.02, sin(a) * reach))
