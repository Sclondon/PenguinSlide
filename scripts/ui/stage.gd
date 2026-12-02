extends Control
## Shows a penguin in 3D with nothing behind it. The caller gives it a dressed model
## (set_model), and can keep changing its clothes. It only lights and turns it.

const Kit := preload("res://scripts/ui/kit.gd")
const Juice := preload("res://scripts/penguin_juice.gd")

## Turns the model with a finger or the mouse.
@export var can_turn := false
@export var drag_turn := 0.012
## Where the model starts, so it looks a little to one side.
@export var start_turn := PI + 0.32
## The lowest and highest things to fit in: its feet, and its hat if it has one (metres).
@export var feet := -0.80
## (the emperor is the tallest: 1.62 with its hat on)
@export var top := 1.72
## Fits the model as it's dressed, instead of leaving room for a hat.
@export var snug := false

## Evening light with a lantern at the upper right, for the wardrobe.
@export var cosy := false

## It changed what it fits in.
signal framed

var u := 1.0
var model: Node3D

var _holder: SubViewportContainer
var _view: SubViewport
var _camera: Camera3D
var _turn := 0.0
var _drag := false
var _last := 0.0
var _half := 1.0
var _juice: SkeletonModifier3D
var _idle := 0.0
var _wave_left := 2.4
var _sq := 0.0
var _sq_v := 0.0
var _base_pos := Vector3.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if can_turn else Control.MOUSE_FILTER_IGNORE
	_holder = SubViewportContainer.new()
	_holder.stretch = true
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_holder)
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.gui_disable_input = true
	_view.msaa_3d = Viewport.MSAA_4X
	_holder.add_child(_view)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.62, -0.58, 0.0)
	sun.light_energy = 1.08
	sun.light_color = Color(1.0, 0.96, 0.90)
	_view.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation = Vector3(-0.35, 2.35, 0.0)
	rim.light_energy = 0.52
	rim.light_color = Color(0.76, 0.90, 1.0)
	_view.add_child(rim)
	if cosy:
		# the same lights as the hut's picture (tools/build_ui.py)
		sun.look_at_from_position(Vector3(-1.9, 5.0, 3.0), Vector3.ZERO)
		sun.light_color = Color(1.0, 0.86, 0.72)
		sun.light_energy = 0.95
		rim.light_color = Color(1.0, 0.78, 0.56)
		rim.light_energy = 0.45
		for spot: Array in [[Vector3(1.05, 1.05, 0.25), 1.5, Color(1.0, 0.62, 0.28)], [Vector3(1.5, 1.8, 1.9), 0.7, Color(1.0, 0.74, 0.48)]]:
			var lamp := OmniLight3D.new()
			lamp.position = spot[0]
			lamp.light_energy = spot[1]
			lamp.light_color = spot[2]
			lamp.omni_range = 4.0
			_view.add_child(lamp)
	var air := Environment.new()
	air.background_mode = Environment.BG_CLEAR_COLOR
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color(0.78, 0.86, 1.0)
	air.ambient_light_energy = 0.36 if cosy else 0.42
	if cosy:
		air.ambient_light_color = Color(0.96, 0.84, 0.78)
	var holder := WorldEnvironment.new()
	holder.environment = air
	_view.add_child(holder)
	_camera = Camera3D.new()
	_camera.fov = 24.0
	_view.add_child(_camera)
	resized.connect(_aim)
	_aim()
	if model != null:
		_put()


func set_model(now: Node3D) -> void:
	if model != null and model != now:
		model.queue_free()
	model = now
	if _view != null:
		_put()


func _put() -> void:
	if model.get_parent() == null:
		_view.add_child(model)
		_base_pos = model.position
		var skel := model.get_node_or_null("penguin_rig/Skeleton3D")
		if skel != null:
			_juice = Juice.new()
			skel.add_child(_juice)
	model.rotation.y = start_turn + _turn
	_idle = 0.0
	_wave_left = 2.4
	_sq_v += 3.2
	if snug:
		top = 0.5
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if mesh.visible:
				top = maxf(top, mesh.get_aabb().end.y + 0.06)
		_aim()


func _process(delta: float) -> void:
	if model == null or not is_instance_valid(model):
		return
	var dt := minf(delta, 0.05)
	_idle += dt
	_wave_left = maxf(0.0, _wave_left - dt)
	if _juice != null and is_instance_valid(_juice):
		_juice.standing = 1.0
		if _wave_left > 0.0:
			_juice.mode = "wave"
		elif _idle > 8.0:
			_juice.mode = "sleep"
		else:
			_juice.mode = ""
	var target_sq: float = float(_juice.extra_squash) if (_juice != null and is_instance_valid(_juice)) else 0.0
	_sq_v += ((target_sq - _sq) * 160.0 - _sq_v * 13.0) * dt
	_sq = clampf(_sq + _sq_v * dt, -0.25, 0.28)
	var sy := clampf(1.0 + _sq, 0.78, 1.28)
	var sxz := 1.0 / sqrt(sy)
	model.scale = Vector3(sxz, sy, sxz)
	var hop: float = float(_juice.extra_hop) if (_juice != null and is_instance_valid(_juice)) else 0.0
	model.position = _base_pos + Vector3(0.0, (sy - 1.0) * 0.35 + hop, 0.0)


func _aim() -> void:
	if size.y < 1.0:
		return
	# its feet are always at the bottom, whatever shape this is
	_half = maxf((top - feet) * 0.5, 0.78 * size.y / size.x)
	_camera.position = Vector3(0.0, feet + _half, _half / tan(deg_to_rad(12.0)))
	framed.emit()


## Canvas units for each metre, at the penguin.
func metre() -> float:
	return size.y / (_half * 2.0)


## Where the ground under its feet is on the parent, in canvas units.
func ground() -> Vector2:
	return position + Vector2(size.x * 0.5, size.y - (-0.70 - feet) * metre())


func turn(by: float) -> void:
	_turn += by
	if _idle > 8.0:
		_sq_v += 3.0
		_wave_left = 1.8
	_idle = 0.0
	if model != null:
		model.rotation.y = start_turn + _turn


func _gui_input(event: InputEvent) -> void:
	if not can_turn:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
		_last = event.position.x
	elif event is InputEventMouseMotion and _drag:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			turn((event.position.x - _last) * drag_turn / u * 1.6)
			_last = event.position.x
		else:
			_drag = false
