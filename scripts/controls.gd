extends Node
## The player's input, from whatever they are holding: keyboard, gamepad, or the touch
## pad (scripts/touch_pad.gd writes into `touch_*`). A penguin asks for one frame of intent
## with poll(), the same shape the computer racers produce.
##
##   steer   A/D, arrows, left stick, touch drag        brake   S, down, stick back
##   jump    Space, pad A                               boost   Shift, Enter, pad X or RT
##   throw   E, F, Ctrl, pad B or RB                    reset   R, pad Back

var touch_move := Vector2.ZERO
var touch_jump := false
var touch_boost := false
var touch_throw := false
var touch_reset := false
## Off while a menu is up.
var enabled := true


func _ready() -> void:
	_action("boost", [KEY_SHIFT, KEY_ENTER], [JOY_BUTTON_X], [JOY_AXIS_TRIGGER_RIGHT])
	_action("throw", [KEY_E, KEY_F, KEY_CTRL], [JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER], [])
	_action("pause", [KEY_ESCAPE, KEY_P], [JOY_BUTTON_START], [])


func _action(action: String, keys: Array, buttons: Array, axes: Array) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action, 0.4)
	for key: int in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key as Key
		InputMap.action_add_event(action, event)
	for button: int in buttons:
		var event := InputEventJoypadButton.new()
		event.button_index = button as JoyButton
		InputMap.action_add_event(action, event)
	for axis: int in axes:
		var event := InputEventJoypadMotion.new()
		event.axis = axis as JoyAxis
		event.axis_value = 1.0
		InputMap.action_add_event(action, event)


func poll() -> Dictionary:
	if not enabled:
		_clear_touch()
		return {}
	# There is no "forward": the penguin paddles by itself. Back is the brake.
	var steer := Input.get_axis("move_left", "move_right")
	var brake := Input.get_action_strength("move_back")
	var move := Vector2(steer, brake) + touch_move
	move.x = clampf(move.x, -1.0, 1.0)
	move.y = clampf(move.y, 0.0, 1.0)
	var cmd := {
		"move": move,
		"jump": Input.is_action_just_pressed("jump") or touch_jump,
		"boost": Input.is_action_just_pressed("boost") or touch_boost,
		"throw": Input.is_action_just_pressed("throw") or touch_throw,
		"reset": Input.is_action_just_pressed("reset") or touch_reset,
	}
	_clear_touch()
	return cmd


func _clear_touch() -> void:
	touch_jump = false
	touch_boost = false
	touch_throw = false
	touch_reset = false
