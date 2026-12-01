extends Node
## Retired (2026-12-01): scripts/ui took its place. Nothing uses this.
##
## The on-screen controls: where they are and which finger is on what. It draws nothing
## (hud.gd does), so the look can change without touching this. The mouse works them too.
##
##   left half    a stick, centred wherever the thumb lands
##   action       one big button (see penguin.gd for what it does)
##   item         only while one is held
##   pause

## Sizes are in canvas units, as a fraction of the screen's short side.
@export var unit_fraction: float = 0.14
@export var unit_min: float = 64.0
@export var unit_max: float = 96.0
## How far a thumb travels for a full push, in units.
@export var steer_reach: float = 1.0
## A finger this far from the action button's centre (in radii) has slid off it.
@export var slide_off: float = 1.7

var main: Node
var hud: CanvasLayer
## A new finger that starts on any of these does nothing here (the dev panel).
var keep_off: Array[Rect2] = []

var steer_id := -1
var steer_from := Vector2.ZERO
var steer_at := Vector2.ZERO
var action_id := -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == NOTIFICATION_APPLICATION_PAUSED:
		clear()


## Centres and sizes of everything, for a screen of `size`.
func layout(size: Vector2) -> Dictionary:
	var unit := clampf(minf(size.x, size.y) * unit_fraction, unit_min, unit_max)
	var action := Vector2(size.x - unit * 1.6, size.y - unit * 1.8)
	return {
		"unit": unit,
		"action": action, "action_r": unit * 1.15,
		"item": action + Vector2(unit * 0.3, -unit * 2.3), "item_r": unit * 0.72,
		"steer": Vector2(unit * 1.9, size.y - unit * 1.8),
		"pause": Vector2(size.x - 50.0, 50.0), "pause_r": 36.0,
	}


## Forget every finger, without a jump.
func clear() -> void:
	steer_id = -1
	action_id = -1
	if main != null and main.controls != null:
		main.controls.release_all()


## The item the player can use, or "".
func holding() -> String:
	var race: Node = main.race
	if race == null or not is_instance_valid(race) or race.mine().is_empty():
		return ""
	return race.mine()["node"].item


func _live() -> bool:
	return hud.visible and main.state == "race" and not main.paused and main.race != null


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			hud.touch = true
		# a finger going up always counts, whatever screen is up
		if not event.pressed or event.canceled:
			_lift(event.index, event.canceled)
		elif _live():
			_press(event.index, event.position)
	elif event is InputEventScreenDrag and _live():
		if event.index == steer_id:
			_steer_to(event.position)
		elif event.index == action_id:
			var pad := layout(hud.screen_size())
			if event.position.distance_to(pad["action"]) > float(pad["action_r"]) * slide_off:
				action_id = -1
				main.controls.cancel_action()


func _press(index: int, at: Vector2) -> void:
	_lift(index, true)  # in case it went up without our hearing of it
	if keep_off.any(func(rect: Rect2) -> bool: return rect.has_point(at)):
		return
	var pad := layout(hud.screen_size())
	if at.distance_to(pad["pause"]) < float(pad["pause_r"]) * 1.15:
		main.set_paused(true)
	elif holding() != "" and at.distance_to(pad["item"]) < float(pad["item_r"]) * 1.15:
		main.controls.touch_throw = true
	elif at.distance_to(pad["action"]) < float(pad["action_r"]) * 1.25:
		if action_id == -1:
			action_id = index
			main.controls.touch_action = true
			main.controls.touch_tap = true
	elif at.x < hud.screen_size().x * 0.5 and steer_id == -1:
		steer_id = index
		steer_from = at
		_steer_to(at)


func _lift(index: int, cancelled: bool) -> void:
	if index == steer_id:
		steer_id = -1
		main.controls.touch_stick = Vector2.ZERO
	if index == action_id:
		action_id = -1
		if cancelled:
			main.controls.cancel_action()
		else:
			main.controls.touch_action = false


func _steer_to(at: Vector2) -> void:
	steer_at = at
	var reach := float(layout(hud.screen_size())["unit"]) * steer_reach
	var pull := (steer_at - steer_from) / reach
	# the centre follows a long drag, so turning back is never a long way to travel
	if pull.length() > 1.2:
		steer_from = steer_at - pull.normalized() * reach * 1.2
	main.controls.touch_stick = pull.clamp(-Vector2.ONE, Vector2.ONE)
