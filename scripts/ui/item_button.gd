extends Control
## The item you're holding, hidden when there's none. It takes any icon, with a number if
## it's given one. While it can't be used yet, its picture is dull and a cord fills up round
## it. race.gd hands it the touches.
##
## Some items are held (`hold`): a flipper grips the edge, and it says when it's pressed and
## when it's let go, always once each. While riding, it stays pressed in, and a mustard ring
## round it gets shorter. A thumb can slide off it: only lifting lets go.

const Kit := preload("res://scripts/ui/kit.gd")

signal used
signal hold_started
signal hold_ended

const HIT := 45.0
## The finger number a key or a gamepad button holds it with.
const KEY := -2
const NOBODY := -1

var u := 1.0
## An icon or its file, or null or "" for no item. If the file is missing, the board is
## bare, but still works.
var item: Variant
## The number to show. 0 shows none.
var count := 0
## It's out (jellies round you), and a tap throws one: a curved arrow flies off it.
var out := false
## It's held, not tapped. While riding, `left` is how much of the ride is left, 0 to 1.
var hold := false
var riding := false
var left := 1.0
## One tap starts it and another stops it, for people who can't hold.
var tap_to_hold := false
## How ready it is, 0 to 1.
var ready_part := 1.0

var _picture: Texture2D
var _sunk := 0.0
var _arrive := 0.0
var _holder := NOBODY
var _holding := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)
	visible = false


func set_item(now: Variant, number := 0, ready := 1.0, is_out := false) -> void:
	if now is String and now == "":
		now = null
	var part := snappedf(clampf(ready, 0.0, 1.0), 0.02)
	var changed: bool = typeof(now) != typeof(item) or now != item
	if not changed and number == count and part == ready_part and is_out == out:
		return
	if changed:
		_arrive = 1.0
		_sunk = 0.0
		set_process(true)
		_picture = now as Texture2D if now is Texture2D else null
		if now is String and ResourceLoader.exists(now):
			_picture = load(now) as Texture2D
	item = now
	if changed:
		let_go()
	out = is_out
	count = number
	ready_part = part
	visible = item != null
	queue_redraw()


func set_hold(now: bool, is_riding := false, part_left := 1.0) -> void:
	part_left = clampf(part_left, 0.0, 1.0)
	if now == hold and is_riding == riding and is_equal_approx(part_left, left):
		return
	# the end of the ride, or of the item, is the end of the hold
	if (riding and not is_riding) or (hold and not now):
		let_go()
	hold = now
	riding = is_riding
	left = part_left
	set_process(true)
	queue_redraw()


func holding() -> bool:
	return _holding


## Whether a press there is for this button, even when it isn't ready.
func press(finger: int, at: Vector2) -> bool:
	if not visible or at.distance_to(position + size * 0.5) > HIT * u:
		return false
	start(finger)
	return true


## The press itself, from a finger or a key.
func start(finger: int) -> void:
	if not visible or ready_part < 1.0:
		return
	if not hold:
		_sunk = 1.0
		set_process(true)
		used.emit()
	elif _holding:
		# another finger changes nothing, unless taps start and stop it
		if tap_to_hold:
			let_go()
	else:
		_holding = true
		_holder = finger
		set_process(true)
		hold_started.emit()


func lift(finger: int, lost := false) -> void:
	if _holding and finger == _holder:
		_holder = NOBODY
		if lost or not tap_to_hold:
			let_go()


func let_go() -> void:
	_holder = NOBODY
	if _holding:
		_holding = false
		set_process(true)
		hold_ended.emit()


func _process(delta: float) -> void:
	var want := 1.0 if _holding or riding else 0.0
	_sunk = move_toward(_sunk, want, delta / (0.05 if want > 0.0 else 0.2))
	_arrive = move_toward(_arrive, 0.0, delta / 0.2)
	if _sunk == want and _arrive <= 0.0:
		set_process(false)
	queue_redraw()


func _draw() -> void:
	if item == null:
		return
	var waiting := ready_part < 1.0
	draw_set_transform(size * 0.5 + Vector2(0.0, 3.0 * _sunk * u), 0.12 * _arrive, Vector2.ONE * (1.0 - 0.08 * _sunk - 0.3 * _arrive * _arrive))
	var held_shade := Color.WHITE.lerp(Color(0.84, 0.80, 0.78), _sunk if hold else 0.0)
	Kit.piece(self, "item", Vector2.ZERO, u, Color(0.66, 0.66, 0.68) if waiting else held_shade)
	if waiting:
		Kit.cord(self, "cord_focus", Kit.round_path(Rect2(Vector2(-36, -35) * u, Vector2(72, 68) * u), 2.0), 8.0 * u, ready_part)
	else:
		Kit.snow_on(self, 0.0, -33.0 * u, 56.0 * u, u)
	var side := 58.0 * u
	if _picture != null:
		draw_texture_rect(_picture, Rect2(-side * 0.5, -side * 0.5 - 1.0 * u, side, side), false, Color(0.42, 0.42, 0.46, 0.9) if waiting else Color.WHITE)
	if hold:
		Kit.piece(self, "mark_grip", Vector2(-37, 29) * u, u * 0.78)
	if riding:
		# wide enough to show round a thumb
		draw_set_transform(size * 0.5)
		var ring := Kit.round_path(Rect2(Vector2(-50, -50) * u, Vector2(100, 100) * u), 0.0, 60)
		Kit.lines(self, [{"path": ring, "wide": 5.0 * u, "color": Kit.DARK}])
		if left > 0.0:
			Kit.lines(self, [{"path": Kit.walk(ring, 2.0 * u, left), "wide": 15.0 * u, "color": Kit.DARK}])
			Kit.cord(self, "cord_hang", ring, 11.5 * u, left)
	if out:
		Kit.piece(self, "mark_throw", Vector2(27, -30) * u, u * 0.95)
	if count > 0:
		# a small board hung off the corner, with the number carved on it
		Kit.piece(self, "key", Vector2(31, 27) * u, u * 0.72)
		Kit.number(self, str(count), Vector2(31, 26) * u, 24.0 * u)
