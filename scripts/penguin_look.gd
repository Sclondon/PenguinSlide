extends Node
## How a penguin looks: the only script that touches its meshes and effects. For a new
## model, change scenes/Penguin.tscn and this. penguin.gd (the physics) only says what the
## penguin is doing: face_dir, ground_normal, locked, finished, grounded, rough, steer, on_foot, braking, rev,
## tucked, flip_angle (radians), stunned, boosting, surge (0..1), and its skin.

## What each skin id wears. The ids are saved and sent online, so they stay as they are.
const OUTFITS := {
	"classic": ["scarf"], "blue": ["hat"], "green": ["goggles"], "yellow": ["jumper"],
	"pink": ["earmuffs"], "purple": ["cape"], "orange": [], "teal": ["hat", "scarf"],
}
## The body's shades: the model's own texture, then slightly bluer and greener charcoals.
## Dealt at random each race (race.gd), whatever is worn.
const SHADES: Array[String] = ["", "penguin_blue_1", "penguin_blue_2", "penguin_green_1", "penguin_teal_1"]
const SHADE_PATH := "res://models/penguin/%s.png"
const CLOTHES: Array[String] = ["scarf", "hat", "goggles", "jumper", "earmuffs", "cape"]
## From the capsule's centre to the middle of its round end.
const CAPSULE_HALF := 0.25

@export var prone_lean_deg: float = 0.0
@export var prone_drop: float = 0.0
@export var tuck_drop: float = 0.0
@export var steer_roll: float = 0.35
@export var clip_blend: float = 0.15
## Into and out of the brake, where the flippers move furthest.
@export var brake_blend: float = 0.22
## The ground speed each clip's feet match at normal playback (m/s).
@export var walk_clip_speed: float = 0.6
@export var run_clip_speed: float = 1.344
## It walks up to this speed and runs above it, with a margin so it can't flicker.
@export var run_from: float = 1.5
@export var run_margin: float = 0.2
## The fastest the legs play, so they never blur.
@export var max_playback: float = 3.4
## Waiting on the start line: how far it rocks once the button is held too long.
@export var wobble: float = 0.22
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
var _clip := ""
var _wobble_clock := 0.0
static var _shade_made := {}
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
	_clip = "stand"
	face(body.face_dir)


## Loops the clips (they come in without it).
static func prepare(penguin_model: Node3D) -> void:
	var player: AnimationPlayer = penguin_model.get_node("AnimationPlayer")
	for clip in player.get_animation_list():
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR


## One copy of the body's material for each shade, shared by every penguin of it. Called
## while the game loads, so nothing is read during a race.
static func load_shades() -> void:
	if not _shade_made.is_empty():
		return
	var sample: Node = preload("res://models/penguin/penguin.glb").instantiate()
	var base: BaseMaterial3D = sample.get_node("penguin_rig/Skeleton3D/penguin").mesh.surface_get_material(0)
	for k in SHADES.size():
		var path := SHADE_PATH % SHADES[k]
		if SHADES[k] == "" or not ResourceLoader.exists(path):
			_shade_made[k] = base
			continue
		var material: BaseMaterial3D = base.duplicate()
		material.albedo_texture = load(path)
		_shade_made[k] = material
	sample.free()


static func dress_model(penguin_model: Node3D, skin: String, shade := 0) -> void:
	load_shades()
	var body_mesh: MeshInstance3D = penguin_model.get_node("penguin_rig/Skeleton3D/penguin")
	body_mesh.set_surface_override_material(0, _shade_made.get(shade, _shade_made[0]))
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
	var standing: bool = body.locked or body.on_foot or (body.finished and v.length() < 2.0)
	_wobble_clock += delta
	_lean = lerpf(_lean, 0.0 if standing else 1.0, clampf(delta * 7.0, 0.0, 1.0))
	_tuck = lerpf(_tuck, 1.0 if body.tucked else 0.0, clampf(delta * 12.0, 0.0, 1.0))
	if body.stunned > 0.0:
		_spin += delta * 14.0
	else:
		_spin = lerpf(wrapf(_spin, -PI, PI), 0.0, clampf(delta * 10.0, 0.0, 1.0))
	_flame.emitting = body.boosting > 0.0
	if _flame.emitting:
		_flame.direction = -_face_dir
	_play(standing, Vector2(v.x, v.z).length())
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
	if body.rev > body.start_late:
		pose = pose.rotated(forward, sin(_wobble_clock * 22.0) * wobble)
	pivot.global_basis = pose.orthonormalized()
	# on a slope the capsule's round end sits nearer the surface than its length
	pivot.position = up * (CAPSULE_HALF * (1.0 - up.y) - (prone_drop + tuck_drop * _tuck) * _lean)


func _play(standing: bool, speed: float) -> void:
	var clip := "slide"
	var rate := 1.0
	if not body.grounded and absf(body.flip_angle) > 0.05:
		clip = "flip"
	elif standing:
		clip = "stand"
		var line := run_from + (-run_margin if _clip == "run" else run_margin)
		if body.locked and body.rev > 0.0:
			# on the spot, faster and faster
			clip = "run"
			rate = lerpf(1.0, max_playback, clampf(body.rev / body.start_late, 0.0, 1.0))
		elif body.stunned <= 0.0 and not body.locked and speed > 0.2:
			clip = "run" if speed > line else "walk"
			rate = speed / (run_clip_speed if clip == "run" else walk_clip_speed)
			if not body.grounded:
				rate *= 0.4
	elif body.tucked:
		clip = "tuck"
	elif body.braking > 0.1 and body.grounded:
		clip = "brake"
	if not _player.has_animation(clip):
		clip = "stand" if standing else "slide"
		rate = 1.0
	_player.speed_scale = clampf(rate, 0.1, max_playback)
	if _clip != clip:
		_player.play(clip, brake_blend if clip == "brake" or _clip == "brake" else clip_blend)
		_clip = clip


func _update_spray(v: Vector3) -> void:
	var flat := Vector3(v.x, 0.0, v.z)
	var speed := flat.length()
	var back := -flat.normalized() if speed > 0.5 else -_face_dir
	var power := clampf((speed - spray_min_speed) / maxf(0.1, spray_full_speed - spray_min_speed), 0.0, 1.0)
	var kick: float = (1.5 if body.rough else 0.7) + body.surge * 0.6
	var on: bool = body.grounded and not body.locked and speed > (1.0 if body.on_foot else spray_min_speed)
	if body.locked:
		# kicked up behind while it runs on the spot
		power = clampf(body.rev / body.start_late, 0.0, 1.0) * 0.6
		on = body.rev > 0.0
	elif body.on_foot:
		power = 0.25 if body.dashing else 0.0
		on = on and body.dashing
	elif body.braking > 0.0:
		# thrown up ahead, and more of it
		back = -back
		power = maxf(power, 0.4) * lerpf(0.6, 1.4, body.braking)
		kick += 1.2 * body.braking
	spray.emitting = on
	if not on:
		return
	spray.position = back * 0.35 + Vector3(0.0, -0.55, 0.0)
	spray.direction = (back + body.ground_normal * 0.5).normalized()
	spray.initial_velocity_min = 1.0 + 4.0 * power * kick
	spray.initial_velocity_max = 2.5 + 8.0 * power * kick
	spray.scale_amount_min = 0.1 + 0.12 * power
	spray.scale_amount_max = 0.15 + 0.2 * power * kick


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
	dress_model(model, body.skin, body.shade)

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


