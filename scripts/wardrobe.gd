extends Control
## Retired (2026-12-01): scripts/ui took its place. Nothing uses this.
##
## The wardrobe screen: the penguin, large and turning (drag to turn it), five colours, then
## the things for its head and its body, as pictures of the real pieces. Symbols only.
## What a look is, and what a press does to it, is in looks.gd; this only draws and reports.
## Plain for now, in the menus' style: Style holds everything to restyle.

signal changed(look: String)
signal closed

const Looks := preload("res://scripts/looks.gd")
const Look := preload("res://scripts/penguin_look.gd")
const PenguinModel := preload("res://models/penguin/penguin.glb")

const Style := {
	"back": Color(0.04, 0.13, 0.27, 0.94), "ink": Color(0.93, 0.97, 1.0), "mark": Color(1.0, 0.9, 0.35),
	"mark_ink": Color(0.04, 0.13, 0.27), "gap": 10, "margin": 16, "tile": 96.0, "picture": 160,
}
## Radians a second when left alone, and for each canvas unit dragged.
@export var turn_speed: float = 0.5
@export var drag_turn: float = 0.012
## How long it waits after a drag before turning by itself again (seconds).
@export var turn_wait: float = 1.5

var look := Looks.PLAIN

var _model: Node3D
var _cloth: SkeletonModifier3D
var _tiles: Array = []
var _rest := 0.0
var _first: Button


## Shows the screen for `id`. Call once, after adding it.
func open(id: String) -> void:
	look = Looks.clean(id)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	resized.connect(_build)


func _process(delta: float) -> void:
	_rest = maxf(0.0, _rest - delta)
	if _model != null and _rest <= 0.0:
		_model.rotate_y(turn_speed * delta)


## A light, steady breeze from in front, whichever way it's turned.
func _physics_process(_delta: float) -> void:
	if _cloth != null:
		_cloth.feed(Vector3.ZERO, _model.global_basis.orthonormalized() * Vector3(0.1, 0.0, 0.5), 1.0, Vector3.UP, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


func _build() -> void:
	var turned := _model.rotation.y if _model != null else PI + 0.5
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_tiles = []
	var wide := size.x > size.y
	var back := ColorRect.new()
	back.color = Style["back"]
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, Style["margin"])
	add_child(margin)
	var parts: BoxContainer = HBoxContainer.new() if wide else VBoxContainer.new()
	parts.add_theme_constant_override("separation", Style["gap"])
	margin.add_child(parts)

	var stage := SubViewportContainer.new()
	stage.stretch = true
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.gui_input.connect(_on_stage_input)
	parts.add_child(stage)
	var view := _view(Vector3(0.0, 0.35, 5.2), 26.0)
	view.gui_disable_input = true
	stage.add_child(view)
	_model = _penguin(view, look)
	_model.rotation.y = turned
	_cloth = Look.add_cloth(_model, look, true)

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", Style["gap"])
	rows.alignment = BoxContainer.ALIGNMENT_CENTER
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parts.add_child(rows)
	_add_row(rows, 0, Looks.COLOURS.size(), 0)
	_add_row(rows, 1, Looks.HEADS.size(), 1)
	_add_row(rows, 2, Looks.BODIES.size(), 1)

	var leave := Button.new()
	leave.custom_minimum_size = Vector2(76, 76)
	leave.position = Vector2(Style["margin"], Style["margin"])
	leave.draw.connect(func() -> void:
		var middle := leave.size * 0.5
		leave.draw_polyline(PackedVector2Array([middle + Vector2(10, -20), middle + Vector2(-12, 0), middle + Vector2(10, 20)]), Style["ink"], 7.0, true))
	leave.pressed.connect(func() -> void: closed.emit())
	add_child(leave)
	_mark()
	if _first != null and is_inside_tree():
		_first.grab_focus.call_deferred()


func _add_row(rows: VBoxContainer, group: int, count: int, first: int) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", Style["gap"])
	rows.add_child(row)
	for value in range(first, count):
		var tile := Button.new()
		tile.custom_minimum_size = Vector2.ONE * float(Style["tile"])
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.pressed.connect(_press.bind(group, value))
		var picture := TextureRect.new()
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var view := _picture(group, value)
		tile.add_child(view)
		tile.add_child(picture)
		picture.texture = view.get_texture()
		# over the picture: a thick frame and a tick, so it isn't only a change of colour
		var mark := Control.new()
		mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.draw.connect(_draw_mark.bind(mark))
		tile.add_child(mark)
		row.add_child(tile)
		_tiles.append({"group": group, "value": value, "mark": mark, "button": tile})
		if group == 0 and value == 0:
			_first = tile


func _draw_mark(mark: Control) -> void:
	mark.draw_rect(Rect2(Vector2.ONE * 3.0, mark.size - Vector2.ONE * 6.0), Style["mark"], false, 6.0)
	var at := Vector2(mark.size.x - 18.0, 18.0)
	mark.draw_circle(at, 16.0, Style["mark"])
	mark.draw_polyline(PackedVector2Array([at + Vector2(-8, 0), at + Vector2(-2, 7), at + Vector2(8, -6)]), Style["mark_ink"], 4.0, true)


func _press(group: int, value: int) -> void:
	look = Looks.with_colour(look, value) if group == 0 else Looks.toggled(look, group, value)
	Look.dress_model(_model, look)
	Look.wear_cloth(_cloth, look)
	_mark()
	changed.emit(look)


func _mark() -> void:
	var now := Looks.read(look)
	for tile: Dictionary in _tiles:
		tile["mark"].visible = int(now[tile["group"]]) == int(tile["value"])


func _on_stage_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_model.rotate_y(event.relative.x * drag_turn)
		_rest = turn_wait


# ---------------------------------------------------------------- pictures

func _view(camera_at: Vector3, fov: float) -> SubViewport:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, 0.5, 0.0)
	sun.light_energy = 0.9
	view.add_child(sun)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.85, 0.9, 1.0)
	environment.ambient_light_energy = 0.6
	var holder := WorldEnvironment.new()
	holder.environment = environment
	view.add_child(holder)
	var camera := Camera3D.new()
	camera.position = camera_at
	camera.fov = fov
	view.add_child(camera)
	return view


func _penguin(view: SubViewport, id: String) -> Node3D:
	var model: Node3D = PenguinModel.instantiate()
	Look.prepare(model)
	Look.dress_model(model, id)
	view.add_child(model)
	model.get_node("AnimationPlayer").play("stand")
	return model


## Drawn once: a colour as the penguin's back, or one piece of clothing by itself.
func _picture(group: int, value: int) -> SubViewport:
	var view: SubViewport
	if group == 0:
		view = _view(Vector3(0.0, 0.25, 3.0), 28.0)
		_penguin(view, Looks.make(value, 0, 0))
	else:
		var piece: String = Looks.HEADS[value] if group == 1 else Looks.BODIES[value]
		var sample: Node3D = PenguinModel.instantiate()
		var box: AABB = sample.get_node("penguin_rig/Skeleton3D/" + piece).get_aabb()
		sample.free()
		var middle := box.get_center()
		var reach := maxf(box.size.x, box.size.y) * 0.5
		view = _view(Vector3(0.0, middle.y, reach * 4.6 + box.size.z * 0.5), 30.0)
		var model := _penguin(view, Looks.make(0, value if group == 1 else 0, value if group == 2 else 0))
		model.get_node("penguin_rig/Skeleton3D/penguin").visible = false
		# a cape is all at the back
		model.rotation.y = 0.0 if piece == "cape" else PI + 0.4
	view.size = Vector2i.ONE * int(Style["picture"])
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	return view
