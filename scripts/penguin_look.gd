extends Node
## How a penguin looks: the only script that touches its meshes and effects. For a new
## model, change scenes/Penguin.tscn and this. penguin.gd (the physics) only says what the
## penguin is doing: face_dir, ground_normal, locked, finished, grounded, on_snow, steer,
## tucked, flip_angle (radians), stunned, boosting, surge (0..1), and its skin.

## What each skin id wears. The ids are saved and sent online, so they stay as they are.
const OUTFITS := {
	"classic": ["scarf"], "blue": ["hat"], "green": ["goggles"], "yellow": ["jumper"],
	"pink": ["earmuffs"], "purple": ["cape"], "orange": [], "teal": ["hat", "scarf"],
}
const CLOTHES: Array[String] = ["scarf", "hat", "goggles", "jumper", "earmuffs", "cape"]
## From the capsule's centre to the middle of its round end.
const CAPSULE_HALF := 0.25

@export var prone_lean_deg: float = 0.0
@export var prone_drop: float = 0.0
@export var tuck_drop: float = 0.0
@export var steer_roll: float = 0.35
@export var clip_blend: float = 0.15
@export var turn_smooth: float = 12.0
@export var spray_min_speed: float = 3.0
@export var spray_full_speed: float = 30.0

var body: RigidBody3D
var pivot: Node3D
var model: Node3D
var spray: CPUParticles3D

var _face_dir := Vector3.FORWARD
var _lean := 1.0
var _tuck := 0.0
var _spin := 0.0
var _player: AnimationPlayer
var _hidden := false
var _label: Label3D
var _flame: CPUParticles3D

static var _puff_quad: QuadMesh


func setup(penguin: RigidBody3D) -> void:
	body = penguin
	pivot = body.get_node("MeshPivot")
	model = body.get_node("MeshPivot/Model")
	_player = model.get_node("AnimationPlayer")
	spray = body.get_node("SnowSpray")
	spray.mesh = _soft_quad()
	spray.amount = 30
	spray.lifetime = 0.45
	_dress()
	_player.play("stand")
	face(body.face_dir)


## Loops the clips (they come in without it).
static func prepare(penguin_model: Node3D) -> void:
	var player: AnimationPlayer = penguin_model.get_node("AnimationPlayer")
	for clip in player.get_animation_list():
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR


static func dress_model(penguin_model: Node3D, skin: String) -> void:
	var worn: Array = OUTFITS.get(skin, OUTFITS["classic"])
	for piece in CLOTHES:
		penguin_model.get_node("penguin_rig/Skeleton3D/" + piece).visible = worn.has(piece)


## Out of sight, with its name and its effects: it would cover the screen (chase_cam.gd).
func set_in_the_way(on: bool) -> void:
	if on == _hidden:
		return
	_hidden = on
	pivot.visible = not on
	spray.visible = not on
	_flame.visible = not on


func in_the_way() -> bool:
	return _hidden


## Whether the name shows. The player's own never does.
func show_tag(on: bool) -> void:
	_label.visible = on and body.controls == null


func tag_position() -> Vector3:
	return _label.global_position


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
	_tuck = lerpf(_tuck, 1.0 if body.tucked else 0.0, clampf(delta * 12.0, 0.0, 1.0))
	if body.stunned > 0.0:
		_spin += delta * 14.0
	else:
		_spin = lerpf(wrapf(_spin, -PI, PI), 0.0, clampf(delta * 10.0, 0.0, 1.0))
	_flame.emitting = body.boosting > 0.0
	if _flame.emitting:
		_flame.direction = -_face_dir
	_play(standing)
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
	# the clips lay the penguin down: this only lines it up with the ground, and flips it
	var look := Basis.looking_at(forward, up)
	var pose := look.rotated(look.x, -_lean * deg_to_rad(prone_lean_deg) - body.flip_angle)
	pose = pose.rotated(forward, -body.steer * steer_roll * _lean)
	pivot.global_basis = pose.orthonormalized()
	# on a slope the capsule's round end sits nearer the surface than its length
	pivot.position = up * (CAPSULE_HALF * (1.0 - up.y) - (prone_drop + tuck_drop * _tuck) * _lean)


func _play(standing: bool) -> void:
	var clip := "slide"
	if standing:
		clip = "stand"
	elif not body.grounded and absf(body.flip_angle) > 0.05:
		clip = "flip"
	elif body.tucked:
		clip = "tuck"
	if _player.assigned_animation != clip:
		_player.play(clip, clip_blend)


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


## The clothes, a name over its head, a flame for the boost.
func _dress() -> void:
	prepare(model)
	dress_model(model, body.skin)

	_label = Label3D.new()
	_label.text = body.display_name
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0014
	_label.font_size = 30
	_label.outline_size = 9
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


