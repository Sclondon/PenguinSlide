extends Node
## How a penguin looks: the only script that touches its meshes and effects. For a new
## model, change scenes/Penguin.tscn and this. penguin.gd (the physics) only says what the
## penguin is doing: face_dir, ground_normal, locked, finished, grounded, on_snow, steer,
## tucked, flip_angle (radians), stunned, boosting, surge (0..1), and its skin.

const Mats := preload("res://scripts/mats.gd")

@export var prone_lean_deg: float = 90.0
@export var head_counter_deg: float = 80.0
@export var prone_drop: float = 0.3
@export var tuck_drop: float = 0.08
@export var turn_smooth: float = 12.0
@export var spray_min_speed: float = 3.0
@export var spray_full_speed: float = 30.0

var body: RigidBody3D
var pivot: Node3D
var neck: Node3D
var wing_l: Node3D
var wing_r: Node3D
var spray: CPUParticles3D

var _face_dir := Vector3.FORWARD
var _lean := 1.0
var _air := 0.0
var _tuck := 0.0
var _spin := 0.0
var _label: Label3D
var _flame: CPUParticles3D

static var _puff_quad: QuadMesh


func setup(penguin: RigidBody3D) -> void:
	body = penguin
	pivot = body.get_node("MeshPivot")
	neck = body.get_node("MeshPivot/Neck")
	wing_l = body.get_node("MeshPivot/WingL")
	wing_r = body.get_node("MeshPivot/WingR")
	spray = body.get_node("SnowSpray")
	spray.mesh = _soft_quad()
	spray.amount = 30
	spray.lifetime = 0.45
	_dress()
	face(body.face_dir)


## Snap to a direction (the grid, a respawn).
func face(direction: Vector3) -> void:
	_face_dir = direction
	_spin = 0.0
	_pose()


func update(delta: float) -> void:
	var v: Vector3 = body.velocity()
	_face_dir = _face_dir.lerp(body.face_dir, clampf(delta * turn_smooth, 0.0, 1.0)).normalized()
	# Up on its feet on the grid and after the finish; belly down to race.
	var standing: bool = body.locked or (body.finished and v.length() < 2.0)
	_lean = lerpf(_lean, 0.0 if standing else 1.0, clampf(delta * 7.0, 0.0, 1.0))
	_air = lerpf(_air, 0.0 if body.grounded else 1.0, clampf(delta * 9.0, 0.0, 1.0))
	_tuck = lerpf(_tuck, 1.0 if body.tucked else 0.0, clampf(delta * 12.0, 0.0, 1.0))
	if body.stunned > 0.0:
		_spin += delta * 14.0
	else:
		_spin = lerpf(wrapf(_spin, -PI, PI), 0.0, clampf(delta * 10.0, 0.0, 1.0))
	_flame.emitting = body.boosting > 0.0
	if _flame.emitting:
		_flame.direction = -_face_dir
	_pose()
	_update_spray(v)


func _pose() -> void:
	# Blend "up" from world-up (standing) toward the ground normal (prone) so the belly lies
	# flat along the slope, then pitch forward onto it.
	var up := Vector3.UP.lerp(body.ground_normal, _lean)
	up = up.normalized() if up.length() > 0.01 else Vector3.UP
	var forward := _face_dir - up * _face_dir.dot(up)
	if forward.length() < 0.01:
		forward = _face_dir
	forward = forward.normalized().rotated(up, _spin)
	var look := Basis.looking_at(forward, up)
	var pose := look.rotated(look.x, -_lean * deg_to_rad(prone_lean_deg) - body.flip_angle)
	pose = pose.rotated(forward, -body.steer * 0.35 * _lean)
	pivot.global_basis = pose.orthonormalized()
	pivot.position.y = -(prone_drop + tuck_drop * _tuck) * _lean
	neck.rotation.x = _lean * deg_to_rad(head_counter_deg) * (1.0 - 0.45 * _tuck)
	# flippers out in the air and when steering, flat to the sides in a tuck
	var spread := 0.35 + 0.9 * _air + (0.5 if body.stunned > 0.0 else 0.0)
	var reach := 1.0 - _tuck
	spread = lerpf(spread, 0.05, _tuck)
	wing_l.rotation.z = -spread - maxf(0.0, -body.steer) * 0.5 * reach
	wing_r.rotation.z = spread + maxf(0.0, body.steer) * 0.5 * reach


func _update_spray(v: Vector3) -> void:
	var flat := Vector3(v.x, 0.0, v.z)
	var speed := flat.length()
	var on: bool = body.grounded and speed > spray_min_speed and not body.locked
	spray.emitting = on
	if not on:
		return
	var t := clampf((speed - spray_min_speed) / maxf(0.1, spray_full_speed - spray_min_speed), 0.0, 1.0)
	var kick: float = (1.5 if body.on_snow else 0.7) + body.surge * 0.6
	var back := -flat.normalized()
	spray.position = back * 0.35 + Vector3(0.0, -0.55, 0.0)
	spray.direction = (back + body.ground_normal * 0.5).normalized()
	spray.initial_velocity_min = 1.0 + 4.0 * t * kick
	spray.initial_velocity_max = 2.5 + 8.0 * t * kick
	spray.scale_amount_min = 0.1 + 0.12 * t
	spray.scale_amount_max = 0.15 + 0.2 * t * kick


## A soft round puff for the snow spray: a billboard with a radial fade.
static func _soft_quad() -> QuadMesh:
	if _puff_quad == null:
		var fade := Gradient.new()
		fade.set_color(0, Color(1, 1, 1, 0.9))
		fade.set_color(1, Color(1, 1, 1, 0.0))
		var texture := GradientTexture2D.new()
		texture.gradient = fade
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(1.0, 0.5)
		texture.width = 48
		texture.height = 48
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		material.albedo_texture = texture
		material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		material.billboard_keep_scale = true
		_puff_quad = QuadMesh.new()
		_puff_quad.size = Vector2(1.6, 1.6)
		_puff_quad.material = material
	return _puff_quad


## Scarf and hat in the racer's colour, a name over its head, a flame for the boost.
func _dress() -> void:
	var color: Color = body.SKINS.get(body.skin, body.SKINS["classic"])
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = color
	cloth.roughness = 0.8
	var scarf := CylinderMesh.new()
	scarf.top_radius = 0.33
	scarf.bottom_radius = 0.37
	scarf.height = 0.16
	scarf.material = cloth
	var ring := MeshInstance3D.new()
	ring.mesh = scarf
	ring.position = Vector3(0, 0.02, 0)
	neck.add_child(ring)
	var tail := BoxMesh.new()
	tail.size = Vector3(0.14, 0.42, 0.06)
	tail.material = cloth
	var end := MeshInstance3D.new()
	end.mesh = tail
	end.position = Vector3(0.2, -0.2, 0.3)
	end.rotation = Vector3(0.5, 0, 0)
	neck.add_child(end)
	var hat := SphereMesh.new()
	hat.radius = 0.3
	hat.height = 0.36
	hat.is_hemisphere = true
	hat.material = cloth
	var cap := MeshInstance3D.new()
	cap.mesh = hat
	cap.position = Vector3(0, 0.3, 0.02)
	neck.add_child(cap)
	var bobble := SphereMesh.new()
	bobble.radius = 0.09
	bobble.height = 0.18
	bobble.material = Mats.flat(Color(1, 1, 1), 0.9)
	var top := MeshInstance3D.new()
	top.mesh = bobble
	top.position = Vector3(0, 0.66, 0.02)
	neck.add_child(top)

	_label = Label3D.new()
	_label.text = body.display_name
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0014
	_label.font_size = 30
	_label.outline_size = 9
	_label.modulate = color.lightened(0.45)
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.position = Vector3(0, 1.5, 0)
	_label.visible = body.controls == null
	body.add_child(_label)

	_flame = CPUParticles3D.new()
	_flame.emitting = false
	_flame.amount = 40
	_flame.lifetime = 0.35
	_flame.local_coords = false
	_flame.mesh = _soft_quad()
	_flame.spread = 12.0
	_flame.initial_velocity_min = 2.0
	_flame.initial_velocity_max = 5.0
	_flame.gravity = Vector3.ZERO
	_flame.scale_amount_min = 0.25
	_flame.scale_amount_max = 0.5
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.95, 0.5))
	ramp.set_color(1, Color(1.0, 0.3, 0.05, 0.0))
	_flame.color_ramp = ramp
	_flame.position = Vector3(0, -0.4, 0)
	body.add_child(_flame)


