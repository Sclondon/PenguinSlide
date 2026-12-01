extends Node
## The player's input: keyboard, gamepad, and the on-screen controls (scripts/hud.gd
## writes into `touch_*`). A penguin asks for one step of intent with poll(), the same shape
## the computer racers produce: {stick (x right, y down),
## view (which way the camera looks), action (held), throw (use the item), hold (the item's
## button is held), cancel}. The item's key and gamepad button work the one on the screen
## (hud.gd), so nothing is used twice.
##
##   stick   WASD, arrows, left stick     snowball   E, F, Ctrl, pad B or RB
##   action  Space, pad A                 pause      Esc, P, pad Start
##
## `cancel` means the button was let go of by something other than the player (a finger
## slid off, a pause, the window lost focus): the hold ends without a jump.

var touch_stick := Vector2.ZERO
var touch_action := false
## A tap that begins and ends between two physics steps still counts.
var touch_tap := false
var touch_throw := false
## An item that's held (the shark) is being held. Anything that lets go of it clears this.
var item_hold := false
## Off while a menu is up.
var enabled := true:
	set(value):
		enabled = value
		release_all()
		_quiet_until = Engine.get_physics_frames() + 2

var _cancel := false
## After a cancel, a button still held down does nothing until it is let go.
var _blocked := false
## The gamepad's B closes the pause screen and uses an item. This stops it doing both.
var _quiet_until := -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_action("throw", [KEY_E, KEY_F, KEY_CTRL], [JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER])
	_action("pause", [KEY_ESCAPE, KEY_P], [JOY_BUTTON_START])


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_PAUSED:
		release_all()


func _action(action: String, keys: Array, buttons: Array) -> void:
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


## Lets go of everything, without a jump.
func release_all() -> void:
	touch_stick = Vector2.ZERO
	touch_throw = false
	item_hold = false
	cancel_action()


## Lets go of the action button, without a jump.
func cancel_action() -> void:
	touch_action = false
	touch_tap = false
	_cancel = true


## The item's key or gamepad button has just gone down, and not to close the pause screen.
func item_key_down() -> bool:
	return enabled and Input.is_action_just_pressed("throw") and Engine.get_physics_frames() > _quiet_until


func poll() -> Dictionary:
	if not enabled:
		return {"cancel": true}
	var held := Input.is_action_pressed("jump") or Input.is_action_just_pressed("jump") or touch_action or touch_tap
	var cancelled := _cancel
	if _cancel:
		_cancel = false
		_blocked = held
	if _blocked:
		_blocked = held
		held = false
	var stick := Vector2(Input.get_axis("move_left", "move_right"), Input.get_axis("move_forward", "move_back")) + touch_stick
	var cam := get_viewport().get_camera_3d()
	var cmd := {
		"stick": stick.clamp(-Vector2.ONE, Vector2.ONE),
		"view": -cam.global_basis.z if cam != null else Vector3.FORWARD,
		"action": held,
		"throw": touch_throw,
		"hold": item_hold,
		"cancel": cancelled,
	}
	touch_tap = false
	touch_throw = false
	return cmd
