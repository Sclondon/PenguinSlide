extends Node3D
## Wind Waker-style cartoon seagull:
## 1) Hovers in front of the starting grid flapping its wings while holding a dangling wooden
##    3-light starting stoplight sign (3 -> 2 -> 1 -> GO!), then swoops away cheerfully.
## 2) Swoops briefly beside the player holding a "FINAL LAP!" sign on the last lap.
## 3) Swoops in to carry your penguin safely back onto the track when you fall off stage!

const GullScene := preload("res://models/seagull/seagull.glb")
const GullTex := preload("res://models/seagull/seagull_albedo.png")
const PenguinLook := preload("res://scripts/penguin_look.gd")

var _model: Node3D
var _wing_l: Node3D
var _wing_r: Node3D
var _rope: Node3D
var _lights_board: Node3D
var _bulbs: Array[MeshInstance3D] = []
var _bulb_mats: Array[StandardMaterial3D] = []
var _sign_board: Node3D
var _sign_label: Label3D

var _mode := "hidden"  # hidden, countdown, flyaway, sign, rescue
var _clock := 0.0
var _flap_phase := 0.0
var _anchor := Vector3.ZERO
var _fwd := Vector3.FORWARD
var _fly_t := 0.0
var _sign_target: Node3D
var _sign_left := 0.0

## Rescue state
var _rescue_node: RigidBody3D
var _rescue_from := Vector3.ZERO
var _rescue_to := Transform3D.IDENTITY
var _rescue_speed := 0.0
var _rescue_stand := false
var _rescue_t := 0.0
var _rescue_dur := 1.15
var _rescue_done := Callable()


func _ready() -> void:
	_build_visuals()
	visible = false


func _build_visuals() -> void:
	_model = GullScene.instantiate()
	_model.scale = Vector3.ONE * 1.45
	var mat := PenguinLook.make_cel_material(GullTex, false)
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = 3
		mesh.set_surface_override_material(0, mat)
	add_child(_model)
	_wing_l = _model.find_child("wing_l", true, false)
	_wing_r = _model.find_child("wing_r", true, false)

	# Swinging rope hanging from the seagull's feet
	_rope = Node3D.new()
	_rope.position = Vector3(0.0, -0.45, 0.0)
	add_child(_rope)
	var cord := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.03
	cm.bottom_radius = 0.03
	cm.height = 1.05
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.84, 0.72, 0.48)
	cm.material = cmat
	cord.mesh = cm
	cord.position = Vector3(0.0, -0.52, 0.0)
	_rope.add_child(cord)

	# 1. Starting lights wooden board (3 glowing bulbs)
	_lights_board = Node3D.new()
	_lights_board.position = Vector3(0.0, -1.25, 0.0)
	_rope.add_child(_lights_board)
	var board_mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.85, 0.68, 0.16)
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.46, 0.28, 0.16)
	wood_mat.roughness = 0.85
	bm.material = wood_mat
	board_mi.mesh = bm
	board_mi.layers = 3
	_lights_board.add_child(board_mi)
	for i in 3:
		var sm := SphereMesh.new()
		sm.radius = 0.20
		sm.height = 0.40
		sm.radial_segments = 12
		sm.rings = 6
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(0.22, 0.20, 0.22)
		bmat.emission_enabled = true
		bmat.emission = Color.BLACK
		bmat.emission_energy_multiplier = 2.0
		var bmi := MeshInstance3D.new()
		bmi.mesh = sm
		bmi.material_override = bmat
		bmi.position = Vector3(lerpf(-0.56, 0.56, float(i) / 2.0), 0.0, 0.08)
		bmi.layers = 3
		_lights_board.add_child(bmi)
		_bulbs.append(bmi)
		_bulb_mats.append(bmat)

	# 2. Wooden announcement sign ("FINAL LAP!", etc.)
	_sign_board = Node3D.new()
	_sign_board.position = Vector3(0.0, -1.25, 0.0)
	_sign_board.visible = false
	_rope.add_child(_sign_board)
	var sbox := MeshInstance3D.new()
	var sbm := BoxMesh.new()
	sbm.size = Vector3(2.2, 0.72, 0.14)
	sbm.material = wood_mat
	sbox.mesh = sbm
	sbox.layers = 3
	_sign_board.add_child(sbox)
	_sign_label = Label3D.new()
	_sign_label.text = "FINAL LAP!"
	_sign_label.font_size = 64
	_sign_label.outline_size = 16
	_sign_label.pixel_size = 0.0065
	_sign_label.modulate = Color(1.0, 0.96, 0.78)
	_sign_label.position = Vector3(0.0, 0.0, 0.09)
	_sign_board.add_child(_sign_label)


func show_countdown(grid_pos: Vector3, grid_fwd: Vector3) -> void:
	_fwd = grid_fwd.normalized() if grid_fwd.length_squared() > 0.01 else Vector3.FORWARD
	_anchor = grid_pos + _fwd * 4.6 + Vector3.UP * 2.85
	_mode = "countdown"
	_clock = 0.0
	_rope.visible = true
	_lights_board.visible = true
	_sign_board.visible = false
	set_light(0)
	global_position = _anchor + Vector3.UP * 3.5
	# Face back toward the racers on the starting grid!
	look_at(grid_pos + Vector3.UP * 1.4, Vector3.UP)
	visible = true


## Lights up countdown bulbs: 3 -> 1 red, 2 -> 2 red/amber, 1 -> 3 amber, 0 -> off, -1 -> ALL GREEN + fly away!
func set_light(step: int) -> void:
	for i in 3:
		var m := _bulb_mats[i]
		if step == -1:
			m.albedo_color = Color(0.24, 1.0, 0.36)
			m.emission = Color(0.24, 1.0, 0.36)
		elif step == 3 and i == 0:
			m.albedo_color = Color(1.0, 0.22, 0.16)
			m.emission = Color(1.0, 0.22, 0.16)
		elif step == 2 and i <= 1:
			m.albedo_color = Color(1.0, 0.45, 0.12)
			m.emission = Color(1.0, 0.45, 0.12)
		elif step == 1:
			m.albedo_color = Color(1.0, 0.85, 0.16)
			m.emission = Color(1.0, 0.85, 0.16)
		else:
			m.albedo_color = Color(0.22, 0.20, 0.22)
			m.emission = Color.BLACK
	if step == -1 and _mode == "countdown":
		_mode = "flyaway"
		_fly_t = 0.0


func show_sign(target_node: Node3D, text: String, duration := 2.4) -> void:
	if _mode == "rescue":
		return
	_sign_target = target_node
	_sign_label.text = text
	_sign_left = duration
	_mode = "sign"
	_rope.visible = true
	_lights_board.visible = false
	_sign_board.visible = true
	visible = true


func is_rescuing() -> bool:
	return _mode == "rescue"


## Swoops in and carries the fallen penguin smoothly back onto the track!
func rescue(node: RigidBody3D, to_xform: Transform3D, to_speed: float, standing: bool, on_done: Callable) -> void:
	_rescue_node = node
	_rescue_from = node.global_position
	_rescue_to = to_xform
	_rescue_speed = to_speed
	_rescue_stand = standing
	_rescue_done = on_done
	_rescue_t = 0.0
	_mode = "rescue"
	_rope.visible = false
	_lights_board.visible = false
	_sign_board.visible = false
	node.freeze = true
	node.linear_velocity = Vector3.ZERO
	visible = true


func _process(delta: float) -> void:
	if not visible or _mode == "hidden":
		return
	_clock += delta
	var flap_spd := 11.5 if _mode == "rescue" else (9.5 if _mode == "flyaway" else 7.2)
	_flap_phase += delta * flap_spd
	var wing_ang := sin(_flap_phase) * (0.68 if _mode == "rescue" else 0.48)
	if _wing_l != null:
		_wing_l.rotation.z = -wing_ang
	if _wing_r != null:
		_wing_r.rotation.z = wing_ang
	if _rope != null:
		_rope.rotation.z = sin(_clock * 3.4) * 0.10
		_rope.rotation.x = cos(_clock * 2.7) * 0.06

	match _mode:
		"countdown":
			var bob := Vector3.UP * sin(_clock * 4.2) * 0.18
			global_position = global_position.lerp(_anchor + bob, clampf(delta * 5.5, 0.0, 1.0))
		"flyaway":
			_fly_t += delta
			var right := _fwd.cross(Vector3.UP).normalized()
			global_position += (_fwd * 10.0 + Vector3.UP * 8.5 + right * 6.0) * delta
			rotation.z = lerpf(rotation.z, -0.35, delta * 3.0)
			if _fly_t > 2.2:
				_mode = "hidden"
				visible = false
		"sign":
			_sign_left -= delta
			if _sign_target == null or not is_instance_valid(_sign_target) or _sign_left <= 0.0:
				_mode = "hidden"
				visible = false
				return
			var tfwd: Vector3 = _sign_target.face_dir if _sign_target.face_dir.length_squared() > 0.01 else Vector3.FORWARD
			var tright := tfwd.cross(Vector3.UP).normalized()
			var want := _sign_target.global_position + tfwd * 5.2 + tright * 1.4 + Vector3.UP * (3.0 + sin(_clock * 4.5) * 0.16)
			global_position = global_position.lerp(want, clampf(delta * 9.0, 0.0, 1.0))
			look_at(_sign_target.global_position + Vector3.UP * 1.2, Vector3.UP)
		"rescue":
			_step_rescue(delta)


func _step_rescue(delta: float) -> void:
	if _rescue_node == null or not is_instance_valid(_rescue_node):
		_mode = "hidden"
		visible = false
		return
	_rescue_t += delta / _rescue_dur
	var u := clampf(_rescue_t, 0.0, 1.0)
	var eased := smoothstep(0.0, 1.0, u)
	var arc_h := sin(eased * PI) * 5.5
	var p := _rescue_from.lerp(_rescue_to.origin + Vector3.UP * 0.35, eased) + Vector3.UP * arc_h
	_rescue_node.global_position = p
	global_position = p + Vector3.UP * 1.45
	var travel := _rescue_to.origin - _rescue_from
	travel.y = 0.0
	if travel.length_squared() > 0.05:
		look_at(global_position + travel.normalized() * 5.0, Vector3.UP)
	if u >= 1.0:
		_rescue_node.freeze = false
		_rescue_node.place(_rescue_to, _rescue_speed)
		if _rescue_stand:
			_rescue_node.stand()
		if _rescue_done.is_valid():
			_rescue_done.call()
		_rescue_node = null
		_mode = "flyaway"
		_fly_t = 0.4
