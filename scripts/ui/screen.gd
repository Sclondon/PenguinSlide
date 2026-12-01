extends Control
## What every screen shares: its size in points, the safe area, where parts go, and moving
## between buttons with keys or a gamepad. A screen overrides build() and arrange().
##
## Screens take plain data through their own functions and only give back signals. They
## never read the race, the network or the save.

const Kit := preload("res://scripts/ui/kit.gd")
const UiButton := preload("res://scripts/ui/button.gd")
const Plate := preload("res://scripts/ui/plate.gd")

signal back

## Canvas units for each point, then the whole screen and its safe part, both in points.
var u := 1.0
var whole := Vector2(375, 812)
var area := Rect2(10, 10, 355, 790)
var wide := false
## What gets the focus when a key or gamepad is first used.
var first: Control


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	process_mode = Node.PROCESS_MODE_ALWAYS


## Godot 4.7 has no gamepad buttons for choosing and going back, so add A and B.
static func add_pad_buttons() -> void:
	for pair: Array in [[&"ui_accept", JOY_BUTTON_A], [&"ui_cancel", JOY_BUTTON_B]]:
		var event := InputEventJoypadButton.new()
		event.button_index = pair[1]
		event.device = -1
		if not InputMap.action_has_event(pair[0], event):
			InputMap.action_add_event(pair[0], event)


func _ready() -> void:
	add_pad_buttons()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	build()
	resized.connect(measure)
	visibility_changed.connect(_on_shown)
	measure()
	_on_shown()


func _on_shown() -> void:
	if is_visible_in_tree():
		measure()
		if Kit.keys and first != null:
			first.grab_focus.call_deferred()


func measure() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	u = Kit.unit(size)
	whole = size / u
	area = Kit.safe(size, u)
	wide = size.x > size.y
	arrange()
	queue_redraw()


## Override: make the parts, once.
func build() -> void:
	pass


## Override: put the parts in their places. Called again whenever the size changes.
func arrange() -> void:
	pass


## Puts a part somewhere, in points.
func place(part: Control, x: float, y: float, w: float, h: float) -> void:
	if "u" in part:
		part.set("u", u)
	part.position = Vector2(x, y) * u
	part.size = Vector2(w, h) * u
	part.queue_redraw()


func button(board: String, icon: String, action: Callable, parent: Node = self) -> UiButton:
	var made := UiButton.new()
	made.board = board
	made.icon = icon
	made.pressed.connect(action)
	parent.add_child(made)
	return made


func back_button() -> UiButton:
	var made := button("back", "i_back", func() -> void: back.emit())
	made.icon_size = 0.58
	made.icon_move = Vector2(3, 0)
	made.snowy = true
	made.snow_at = Vector3(0.64, 0.14, 0.62)
	return made


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		Kit.keys = false
		var held := get_viewport().gui_get_focus_owner()
		if held is UiButton:
			held.wake()
		return
	var moving := false
	for action: String in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_focus_next", "ui_focus_prev", "ui_accept"]:
		moving = moving or event.is_action_pressed(action)
	if not moving:
		return
	var were := Kit.keys
	Kit.keys = true
	var now := get_viewport().gui_get_focus_owner()
	if first != null and (now == null or not is_ancestor_of(now)):
		# the first key only shows where you are
		first.grab_focus()
		get_viewport().set_input_as_handled()
	elif not were and now is UiButton:
		now.wake()


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back.emit()
