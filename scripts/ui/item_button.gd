extends Control
## The item you're holding, hidden when there's none. It takes any icon, with a number if
## it's given one. While it can't be used yet, its picture is dull and a cord fills up round
## it. race.gd hands it the touches.

const Kit := preload("res://scripts/ui/kit.gd")

signal used

const HIT := 45.0

var u := 1.0
## An icon or its file, or null or "" for no item. If the file is missing, the board is
## bare, but still works.
var item: Variant
## The number to show. 0 shows none.
var count := 0
## It's out (jellies round you), and a tap throws one: a curved arrow flies off it.
var out := false
## How ready it is, 0 to 1.
var ready_part := 1.0

var _picture: Texture2D
var _sunk := 0.0
var _arrive := 0.0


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
	out = is_out
	count = number
	ready_part = part
	visible = item != null
	queue_redraw()


## Whether a press there is for this button, even when it isn't ready.
func press(at: Vector2) -> bool:
	if not visible or at.distance_to(position + size * 0.5) > HIT * u:
		return false
	if ready_part >= 1.0:
		_sunk = 1.0
		set_process(true)
		used.emit()
	return true


func _process(delta: float) -> void:
	_sunk = move_toward(_sunk, 0.0, delta / 0.2)
	_arrive = move_toward(_arrive, 0.0, delta / 0.2)
	if _sunk <= 0.0 and _arrive <= 0.0:
		set_process(false)
	queue_redraw()


func _draw() -> void:
	if item == null:
		return
	var waiting := ready_part < 1.0
	draw_set_transform(size * 0.5 + Vector2(0.0, 3.0 * _sunk * u), 0.12 * _arrive, Vector2.ONE * (1.0 - 0.08 * _sunk - 0.3 * _arrive * _arrive))
	Kit.piece(self, "item", Vector2.ZERO, u, Color(0.66, 0.66, 0.68) if waiting else Color.WHITE)
	if waiting:
		Kit.cord(self, "cord_focus", Kit.round_path(Rect2(Vector2(-36, -35) * u, Vector2(72, 68) * u), 2.0), 8.0 * u, ready_part)
	else:
		Kit.snow_on(self, 0.0, -33.0 * u, 56.0 * u, u)
	var side := 58.0 * u
	if _picture != null:
		draw_texture_rect(_picture, Rect2(-side * 0.5, -side * 0.5 - 1.0 * u, side, side), false, Color(0.42, 0.42, 0.46, 0.9) if waiting else Color.WHITE)
	if out:
		Kit.piece(self, "mark_throw", Vector2(27, -30) * u, u * 0.95)
	if count > 0:
		# a small board hung off the corner, with the number carved on it
		Kit.piece(self, "key", Vector2(31, 27) * u, u * 0.72)
		Kit.number(self, str(count), Vector2(31, 26) * u, 24.0 * u)
