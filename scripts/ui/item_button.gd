extends Control
## The item you're holding, hidden when there's none. Dots show how many uses are left when
## there's more than one. While it can't be used yet, its picture is dull and a cord fills
## up round it. race.gd hands it the touches.

const Kit := preload("res://scripts/ui/kit.gd")

signal used

const HIT := 45.0

var u := 1.0
var picture: Texture2D
var count := 1
## How ready it is, 0 to 1.
var ready_part := 1.0

var _sunk := 0.0
var _arrive := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)
	visible = false


func set_item(now: Texture2D, uses := 1, ready := 1.0) -> void:
	var part := snappedf(clampf(ready, 0.0, 1.0), 0.02)
	if now == picture and uses == count and part == ready_part:
		return
	if now != picture:
		_arrive = 1.0
		_sunk = 0.0
		set_process(true)
	picture = now
	count = uses
	ready_part = part
	visible = picture != null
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
	if picture == null:
		return
	var waiting := ready_part < 1.0
	draw_set_transform(size * 0.5 + Vector2(0.0, 3.0 * _sunk * u), 0.12 * _arrive, Vector2.ONE * (1.0 - 0.08 * _sunk - 0.3 * _arrive * _arrive))
	Kit.piece(self, "item", Vector2.ZERO, u, Color(0.66, 0.66, 0.68) if waiting else Color.WHITE)
	if waiting:
		Kit.cord(self, "cord_focus", Kit.round_path(Rect2(Vector2(-36, -35) * u, Vector2(72, 68) * u), 2.0), 8.0 * u, ready_part)
	else:
		Kit.snow_on(self, 0.0, -33.0 * u, 56.0 * u, u)
	var side := 58.0 * u
	draw_texture_rect(picture, Rect2(-side * 0.5, -side * 0.5 - 1.0 * u, side, side), false, Color(0.42, 0.42, 0.46, 0.9) if waiting else Color.WHITE)
	if count > 1:
		# a small board hung off the corner, with the number carved on it
		Kit.piece(self, "key", Vector2(31, 27) * u, u * 0.72)
		Kit.number(self, str(count), Vector2(31, 26) * u, 24.0 * u)
