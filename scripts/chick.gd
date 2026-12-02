extends Node3D
## The baby penguin who stands by the track and watches the race (scenes/chick.tscn).
##
## He is only for show. He has no body in the physics, changes nothing in the race, and is
## never sent online: each copy of the game plays its own from the racers it already knows
## about, so two players may see him do different things.
##
##   position and turn him    his origin is the ground between his feet, he faces -Z
##   watch(race.racers, race.my_id, s)    the race's own list (never changed here), whose
##                            player this is, and how far along the course he stands. Call it
##                            again for a new race; forget() before its racers are freed.
##
## He does one thing at a time. Each racer is thought about once each time it passes:
##   the player     a cheer, always, whatever the waits; only a flop in progress stops it
##   anyone else    if he has rested: sometimes a flop if it is very close and fast,
##                  otherwise sometimes a wave or a cheer
## Nobody sets him off who is hidden, finished, or on another part of the course.
##
## Far off or off the screen he is asleep: nothing is animated and no racer is looked at.
## He only checks now and then whether to wake.

signal reacted(what: String, racer_id: int, why: String)

@export var down_material: ShaderMaterial
## Shells of fluff, 0 for none. Set before he is added. Off for now: the edge of the first try
## broke up into dashes, and a second, shorter one hasn't been judged. 4 turns that one on.
@export_range(0, 12) var shells: int = 0

@export_group("Asleep")
## Further from the camera than this, he sleeps (metres). He wakes a little nearer.
@export var sleep_distance: float = 45.0
@export var wake_margin: float = 3.0
## How often he checks while asleep (seconds).
@export var wake_every: float = 0.2
## Asleep longer than this, he wakes standing still, not partway through something (seconds).
@export var forget_after: float = 0.5

@export_group("Who counts")
## A racer further than this from him along the course is on another part of it (metres).
## Not used when he isn't told where he stands.
@export var route_gap: float = 60.0
## ...and so is one this much higher or lower (metres).
@export var height_gap: float = 8.0
## Slower than this, a racer isn't going past anyone (m/s).
@export var min_speed: float = 1.5
## Once a racer is this far away again, its next pass is a new one (metres).
@export var new_pass: float = 30.0

@export_group("Looking")
## How far off he notices a racer coming his way, and how far past him he follows one (metres).
@export var look_distance: float = 34.0
@export var look_past: float = 6.0
## A racer this much nearer takes over from the one he is watching (metres).
@export var look_switch: float = 2.0
## How far his head turns and tips (degrees). Past the limit plus look_behind he gives up.
@export var look_limit: float = 62.0
@export var look_behind: float = 45.0
@export var look_tip: float = 14.0
## How quickly his head follows, and the fastest it turns (degrees a second).
@export var look_smooth: float = 7.0
@export var look_speed: float = 260.0
## Looking about by himself, when nobody is coming: seconds between.
@export var look_wait_min: float = 5.0
@export var look_wait_max: float = 11.0

@export_group("The player")
## How near the player has to pass for a cheer (metres), and how many times it plays.
@export var player_distance: float = 12.0
@export var player_cheers: int = 2

@export_group("Waves and cheers")
## How near a racer has to pass (metres), and how long before it does that he starts (seconds).
@export var greet_distance: float = 9.0
@export var greet_lead: float = 1.1
## The chance of doing anything, and the chance that it's a cheer and not a wave.
@export_range(0.0, 1.0) var greet_odds: float = 0.7
@export_range(0.0, 1.0) var cheer_odds: float = 0.35

@export_group("Flop")
## How near (metres) and how fast (m/s) a racer has to pass.
@export var flop_distance: float = 3.6
@export var flop_speed: float = 16.0
@export_range(0.0, 1.0) var flop_odds: float = 0.6
## He goes over this long before it's level with him (seconds).
@export var flop_lead: float = 0.12

@export_group("Waits")
## After anything he does for a racer, how long before another racer can set him off (the
## player always can), and how long between two flops (seconds).
@export var rest_time: float = 4.0
@export var flop_wait: float = 14.0
## Blending into a clip (seconds).
@export var clip_blend: float = 0.12

const IDLE := &"idle"
const LOOK := &"look"
const WAVE := &"wave"
const CHEER := &"cheer"
const FLOP := &"flop"
## A racer's pass: not thought about yet, waiting to come level for a flop, or done.
enum { NEW, FLOP_DUE, DONE }

static var _shell_meshes := {}

## What he is doing: "idle", or the name of a clip.
var doing := IDLE
var asleep := true

var _racers: Array = []
var _player_id := -1
var _s := -1.0
var _passes := {}
var _clock := 0.0
var _rest_until := 0.0
var _flop_after := 0.0
var _look_at := 0.0
var _slept_at := -1.0
var _check_in := 0.0
var _again := 0
var _target: Node3D
var _yaw := 0.0
var _tip := 0.0
var _gaze := 1.0
var _head := -1

@onready var _player: AnimationPlayer = $Model/AnimationPlayer
@onready var _skeleton: Skeleton3D = $Model.find_child("Skeleton3D", true, false)
@onready var _on_screen: VisibleOnScreenNotifier3D = $OnScreen


func _ready() -> void:
	_head = _skeleton.find_bone("head")
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	# so a clip cut short can't leave a bone where the next one doesn't move it
	_player.deterministic = true
	for id: String in _player.get_animation_list():
		_player.get_animation(id).loop_mode = Animation.LOOP_LINEAR if id == String(IDLE) else Animation.LOOP_NONE
	_dress()
	_look_at = randf_range(look_wait_min, look_wait_max)
	_player.play(IDLE)
	_player.advance(randf() * 2.0)
	set_process(false)


func watch(racers: Array, player_id: int, s := -1.0) -> void:
	_racers = racers
	_player_id = player_id
	_s = s
	_passes.clear()
	_target = null


func forget() -> void:
	watch([], -1)


## One mesh with every shell in it, made from the model's fluffy skin and shared by every chick.
func _dress() -> void:
	var down: MeshInstance3D = _skeleton.get_node("down")
	var body: MeshInstance3D = _skeleton.get_node("chick")
	body.layers = 3
	down.layers = 3
	body.lod_bias = 16.0		# he is small enough, and a thinned body wouldn't fit the fluff
	var paint: BaseMaterial3D = body.mesh.surface_get_material(0)
	if paint != null and paint.albedo_texture != null:
		var look_script := load("res://scripts/penguin_look.gd")
		if look_script != null:
			body.set_surface_override_material(0, look_script.make_cel_material(paint.albedo_texture, false))
	if shells <= 0 or down_material == null:
		down.hide()
		return
	down_material.set_shader_parameter("albedo_tex", paint.albedo_texture)
	down_material.set_shader_parameter("roughness_amount", paint.roughness)
	down_material.set_shader_parameter("specular_amount", paint.metallic_specular)
	if not _shell_meshes.has(shells):
		_shell_meshes[shells] = _make_shells(down.mesh, shells)
	down.mesh = _shell_meshes[shells]
	down.material_override = down_material
	down.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# it has shrunk to nothing before this; the rest is for the middle of it being higher up
	var gone: Variant = down_material.get_shader_parameter("fade_to")
	down.visibility_range_end = float(gone if gone != null else 13.0) + 1.0


static func _make_shells(skin: Mesh, count: int) -> ArrayMesh:
	var from := skin.surface_get_arrays(0)
	var points: PackedVector3Array = from[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = from[Mesh.ARRAY_INDEX]
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	var custom := PackedFloat32Array()
	var faces := PackedInt32Array()
	for kind: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		var joined: Variant = from[kind].duplicate()
		for k in count - 1:
			joined.append_array(from[kind])
		all[kind] = joined
	# the tips first: what they cover is then never drawn
	for k in count:
		var up := float(count - k) / float(count)
		for p in points:
			custom.append_array([p.x, p.y, p.z, up])
		for i in indices:
			faces.append(i + k * points.size())
	all[Mesh.ARRAY_CUSTOM0] = custom
	all[Mesh.ARRAY_INDEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh


# ---------------------------------------------------------------- asleep and awake

func _awake_now() -> bool:
	if not is_visible_in_tree() or not _on_screen.is_on_screen():
		return false
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return false
	return camera.global_position.distance_to(global_position) < sleep_distance - (wake_margin if asleep else 0.0)


func _physics_process(delta: float) -> void:
	_clock += delta
	if asleep:
		_check_in -= delta
		if _check_in > 0.0:
			return
		_check_in = wake_every
		if not _awake_now():
			return
		asleep = false
		if _clock - _slept_at > forget_after:
			_passes.clear()
			_settle()
		set_process(true)
	elif not _awake_now():
		asleep = true
		_slept_at = _clock
		# the checks are spread out, so a row of chicks doesn't make them all at once
		_check_in = randf() * wake_every
		set_process(false)
		return
	_notice()


func _settle() -> void:
	doing = IDLE
	_again = 0
	_target = null
	_yaw = 0.0
	_tip = 0.0
	_gaze = 1.0
	_look_at = maxf(_look_at, _clock + randf_range(1.0, look_wait_min))
	_player.play(IDLE, 0.0)
	_player.seek(0.0)


# ---------------------------------------------------------------- the racers

func _counts(r: Dictionary) -> bool:
	if bool(r["finished"]) or not is_instance_valid(r["node"]):
		return false
	var node: Node3D = r["node"]
	if not node.is_visible_in_tree() or absf(node.global_position.y - global_position.y) > height_gap:
		return false
	# the race hides a racer that is in the camera's way by its MeshPivot, not the whole of it
	var pivot := node.get_node_or_null(^"MeshPivot") as Node3D
	if pivot != null and not pivot.visible:
		return false
	return _s < 0.0 or not r.has("s") or absf(float(r["s"]) - _s) <= route_gap


func _notice() -> void:
	var best: Node3D = null
	var best_d := INF
	for r: Dictionary in _racers:
		if not _counts(r):
			continue
		var node: Node3D = r["node"]
		var id := int(r["id"])
		var away := node.global_position - global_position
		var going: Vector3 = node.call(&"velocity")
		var distance := away.length()
		var speed := going.length()
		var closing := -away.dot(going)
		var coming := closing > 0.0 and speed >= min_speed
		# carrying straight on, when is it nearest, and how near?
		var soon := closing / (speed * speed) if coming else 0.0
		var miss := (away + going * soon).length() if coming else distance
		if (coming and distance < look_distance) or (node == _target and distance < look_past):
			var d := distance - (look_switch if node == _target else 0.0)
			if d < best_d:
				best_d = d
				best = node
		if distance > new_pass:
			_passes.erase(id)
		elif speed >= min_speed:
			_consider(id, coming, soon, miss, distance, speed)
	_target = best


func _consider(id: int, coming: bool, soon: float, miss: float, distance: float, speed: float) -> void:
	var stage: int = _passes.get(id, NEW)
	if stage == DONE:
		return
	var why := "soon %.2f s, miss %.1f m, at %.1f m, %.0f m/s" % [soon, miss, distance, speed]
	if id == _player_id:
		if (distance <= player_distance or (coming and soon <= greet_lead and miss <= player_distance)) and doing != FLOP:
			_passes[id] = DONE
			_react(CHEER, id, "player: " + why, player_cheers)
		return
	var level := not coming or soon <= flop_lead
	if stage == FLOP_DUE:
		if level:
			_passes[id] = DONE
			if _rested() and minf(miss, distance) <= flop_distance and speed >= flop_speed:
				_react(FLOP, id, why)
		return
	if not ((coming and soon <= greet_lead and miss <= greet_distance) or distance <= greet_distance):
		return
	_passes[id] = DONE
	if not _rested():
		return
	if coming and miss <= flop_distance and speed >= flop_speed and _clock >= _flop_after and randf() < flop_odds:
		if level:
			_react(FLOP, id, why)
		else:
			_passes[id] = FLOP_DUE
	elif randf() < greet_odds:
		_react(CHEER if randf() < cheer_odds else WAVE, id, why)


func _rested() -> bool:
	return (doing == IDLE or doing == LOOK) and _clock >= _rest_until


func _react(what: StringName, id: int, why: String, times := 1) -> void:
	var length := _player.get_animation(what).length
	if what == CHEER and doing == CHEER:
		_again = maxi(_again, times)		# carry straight on with it
	else:
		_again = times - 1
		_start(what)
	_rest_until = _clock + length * float(_again + 1) + rest_time
	if what == FLOP:
		_flop_after = _clock + length + flop_wait
	reacted.emit(String(what), id, why)


# ---------------------------------------------------------------- moving

func _start(what: StringName) -> void:
	doing = what
	_player.play(what, clip_blend)
	_player.seek(0.0)


func _process(delta: float) -> void:
	_player.advance(delta)
	if doing != IDLE and not _player.is_playing():
		# every clip ends on idle's first frame, so it runs straight on
		if _again > 0:
			_again -= 1
			_player.play(doing, 0.0)
		else:
			doing = IDLE
			_player.play(IDLE, 0.0)
			_look_at = _clock + randf_range(look_wait_min, look_wait_max)
		_player.seek(0.0)
	elif doing == IDLE and _clock >= _look_at:
		if _target == null:
			_start(LOOK)
			reacted.emit("look", -1, "by himself")
		else:
			_look_at = _clock + randf_range(1.0, look_wait_min)
	_turn_head(delta)


## On top of whatever the clip does with his head. Left is positive.
func _turn_head(delta: float) -> void:
	var yaw := 0.0
	var tip := 0.0
	if is_instance_valid(_target):
		var at := to_local(_target.global_position) - _skeleton.get_bone_global_rest(_head).origin
		var flat := Vector2(at.x, at.z).length()
		yaw = atan2(-at.x, -at.z)
		if absf(yaw) > deg_to_rad(look_limit + look_behind) or flat < 0.2:
			yaw = 0.0
		else:
			yaw = clampf(yaw, -deg_to_rad(look_limit), deg_to_rad(look_limit))
			tip = clampf(atan2(at.y, flat), -deg_to_rad(look_tip), deg_to_rad(look_tip))
	var most := deg_to_rad(look_speed) * delta
	var ease_in := 1.0 - exp(-look_smooth * delta)
	_yaw += clampf((yaw - _yaw) * ease_in, -most, most)
	_tip += clampf((tip - _tip) * ease_in, -most, most)
	# his own look round and the flop do what they like with his head
	_gaze = move_toward(_gaze, 0.0 if doing == FLOP or doing == LOOK else 1.0, delta * 4.0)
	var turn := Quaternion(Vector3.UP, _yaw * _gaze) * Quaternion(Vector3.RIGHT, _tip * _gaze)
	_skeleton.set_bone_pose_rotation(_head, turn * _skeleton.get_bone_pose_rotation(_head))
