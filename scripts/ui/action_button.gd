extends Control
## The one big button: hold it, let it go. `state` is "tuck", "jump", "dive", "trick" or
## "wave" (what it does next). race.gd hands it the touches.

const Kit := preload("res://scripts/ui/kit.gd")
const Loop := preload("res://scripts/ui/loop.gd")

## The finger went down, came up, or the press was lost (slid off, paused, hidden).
signal pressed
signal released
signal cancelled

## How far from its middle counts as on it, and as having slid off it (points).
const HIT := 66.0
const SLID := 104.0

var u := 1.0
var state := "tuck"

var _finger := -1
var _held := false
var _now := Loop.new()
var _sunk := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


## `held` is whether the game is acting on it now, and `hold_now` whether it's a good time
## to hold it on the hills: a wool loop goes round it.
func set_state(now: String, held := false, hold_now := false) -> void:
	if now != state:
		state = now
		queue_redraw()
	if held != _held or _now.set_on(hold_now):
		_held = held
		set_process(true)


func busy() -> bool:
	return _finger != -1


func press(finger: int, at: Vector2) -> bool:
	if _finger != -1 or at.distance_to(position + size * 0.5) > HIT * u:
		return false
	_finger = finger
	set_process(true)
	pressed.emit()
	return true


func drag(finger: int, at: Vector2) -> void:
	if finger == _finger and at.distance_to(position + size * 0.5) > SLID * u:
		let_go()


func lift(finger: int, lost := false) -> void:
	if finger != _finger:
		return
	if lost:
		let_go()
		return
	_finger = -1
	set_process(true)
	released.emit()


func let_go() -> void:
	if _finger == -1:
		return
	_finger = -1
	set_process(true)
	cancelled.emit()


func _process(delta: float) -> void:
	var want := 1.0 if _finger != -1 or _held else 0.0
	_sunk = move_toward(_sunk, want, delta / (0.05 if want > 0.0 else 0.16))
	if not _now.move(delta) and _sunk == want:
		set_process(false)
	queue_redraw()


func _draw() -> void:
	var s := _sunk if _finger != -1 or _held else _sunk * _sunk - sin(_sunk * PI) * 0.35
	draw_set_transform(size * 0.5 + Vector2(0.0, 4.0 * s * u), 0.0, Vector2.ONE * (1.0 - 0.07 * s))
	var shade := Color.WHITE.lerp(Color(0.86, 0.82, 0.8), clampf(s, 0.0, 1.0))
	Kit.piece(self, "action", Vector2.ZERO, u, shade)
	Kit.snow_on(self, 2.0 * u, -50.0 * u, 92.0 * u, u)
	Kit.piece(self, "i_" + state, Vector2(0.0, -1.0) * u, u * 1.08)
	_now.draw(self, Rect2(Vector2(-57, -56) * u, Vector2(114, 112) * u), u, "cord_pick", 10.0)
