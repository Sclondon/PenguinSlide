extends Control
## A sign hung on knitted cords, which swings a little when it appears. "title" is the game's
## name, already carved. Any other sign is a board with writing.

const Kit := preload("res://scripts/ui/kit.gd")
const TIME := 0.24

var art := "title"
var text := ""
var text_size := 26.0
var text_color := Kit.DARK
var text_pad := Vector2(16.0, 20.0)
## Where the cords are tied, as parts of the width, how far down the sign, and how long
## they are (points).
var cords: Array[float] = [0.2, 0.56]
var cord_tie := 0.1
var cord_up := 60.0
## Snow: each one's middle, top and width, as parts of the size.
var snow_marks: Array[Vector3] = []
var u := 1.0

var _swing := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


func _ready() -> void:
	visibility_changed.connect(swing)
	swing()


func swing() -> void:
	if is_visible_in_tree():
		_swing = 1.0
		set_process(true)


func _process(delta: float) -> void:
	_swing = move_toward(_swing, 0.0, delta / TIME)
	if _swing <= 0.0:
		set_process(false)
	queue_redraw()


func _draw() -> void:
	var pin := Vector2(size.x * 0.5, -cord_up * u)
	draw_set_transform(pin, sin((1.0 - _swing) * TAU) * 0.05 * _swing)
	var box := Rect2(-pin, size)
	for x: float in cords:
		var tie := box.position + Vector2(size.x * x, size.y * cord_tie)
		Kit.cord(self, "cord_hang", PackedVector2Array([Vector2(tie.x, -30.0 * u), tie]), 9.0 * u)
	if art == "title":
		Kit.fit(self, art, box)
	else:
		Kit.board(self, art, box)
		Kit.write(self, text, Rect2(box.position + Vector2(text_pad.x * u, -2.0 * u),
				size - Vector2((text_pad.x + text_pad.y) * u, 0.0)), text_size * u, text_color)
	for mark in snow_marks:
		Kit.snow_on(self, box.position.x + size.x * mark.x, box.position.y + size.y * mark.y, size.x * mark.z, u)
