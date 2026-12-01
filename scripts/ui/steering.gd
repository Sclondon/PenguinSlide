extends Control
## The steering: a wooden dish with a wool knob, worked with one finger or the mouse. Its
## middle jumps to wherever the thumb lands in `zone`. It gives a push from -1 to 1 each way
## (down is the brake). race.gd hands it the touches, so other fingers never interrupt it.

const Kit := preload("res://scripts/ui/kit.gd")

signal moved(push: Vector2)

## Points from the middle for a full push, and how far past that the middle follows.
const REACH := 40.0
const SLACK := 1.2

var u := 1.0
## Where it rests (its middle) and where a thumb can start, in canvas units.
var home := Vector2.ZERO
var zone := Rect2()
## On foot, down is only backwards. While sliding it's the brake.
var sliding := true
## Pushing up throws a jelly ahead. It's only a mark: steering stays the same.
var can_throw_ahead := false

var _finger := -1
var _from := Vector2.ZERO
var _at := Vector2.ZERO
var _push := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_sliding(now: bool) -> void:
	if now != sliding:
		sliding = now
		queue_redraw()


func set_throw_ahead(now: bool) -> void:
	if now != can_throw_ahead:
		can_throw_ahead = now
		queue_redraw()


func busy() -> bool:
	return _finger != -1


func press(finger: int, at: Vector2) -> bool:
	if _finger != -1 or not zone.has_point(at):
		return false
	_finger = finger
	_from = at
	_move_to(at)
	return true


func drag(finger: int, at: Vector2) -> void:
	if finger == _finger:
		_move_to(at)


func lift(finger: int) -> void:
	if finger == _finger:
		let_go()


func let_go() -> void:
	_finger = -1
	if _push != Vector2.ZERO:
		_push = Vector2.ZERO
		moved.emit(_push)
	queue_redraw()


func _move_to(at: Vector2) -> void:
	_at = at
	var pull := (_at - _from) / (REACH * u)
	# the middle follows a long drag, so turning back is never a long way
	if pull.length() > SLACK:
		_from = _at - pull.normalized() * SLACK * REACH * u
		pull = pull.normalized() * SLACK
	_push = pull.clamp(-Vector2.ONE, Vector2.ONE)
	moved.emit(_push)
	queue_redraw()


func _draw() -> void:
	var middle := _from if _finger != -1 else home
	Kit.piece(self, "dish", middle, u)
	if sliding:
		Kit.piece(self, "mark_brake", middle + Vector2(0.0, 57.0) * u, u * (0.9 if _push.y > 0.35 else 0.76),
				Color.WHITE if _push.y > 0.35 or _finger == -1 else Color(0.93, 0.9, 0.88))
	else:
		Kit.piece(self, "mark_down", middle + Vector2(0.0, 61.0) * u, u)
	if can_throw_ahead:
		Kit.piece(self, "mark_jelly", middle + Vector2(0.0, -89.0) * u, u)
	var knob := middle
	if _finger != -1:
		knob += (_at - _from).limit_length(REACH * u)
	Kit.piece(self, "knob", knob, u * (0.95 if _finger != -1 else 0.9))
