extends Control
## A painted board with writing, a symbol or a carved number on it. It isn't pressed.

const Kit := preload("res://scripts/ui/kit.gd")

var board := "plate"
## Whether the board stretches along its grain.
var long := true
var text := ""
var text_size := 22.0
var text_color := Kit.DARK
var text_side := 0
var text_edge := Color.TRANSPARENT
var text_pad := Vector2(14.0, 18.0)
var number := ""
var number_size := 0.6
var number_move := Vector2(0.0, -2.0)
## A finishing place to show instead of a number (0 shows none). Its board changes with it.
var place := 0
var icon := ""
## Where the symbol's middle is across the board, and its size as part of the height.
var icon_x := 0.5
var icon_size := 0.6
var snowy := false
var snow_at := Vector3(0.5, 0.12, 0.8)
var tilt := 0.0
var u := 1.0
## Called as paint.call(plate) after everything else, with the middle of the plate at zero.
## (The draw signal comes before _draw, so it would be under the board.)
var paint := Callable()

var _bump := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


## Changes the carved number, with a short bump.
func set_number(now: String) -> void:
	if now == number:
		return
	if number != "":
		_bump = 1.0
		set_process(true)
	number = now
	queue_redraw()


## Changes the place and its gilding together, with one small bump of the whole sign. More
## changes during a bump only change the sign.
func set_place(now: int) -> void:
	if now == place:
		return
	if place != 0 and _bump <= 0.0:
		_bump = 1.0
		set_process(true)
	place = now
	board = Kit.place_board(now)
	queue_redraw()


func set_text(now: String) -> void:
	if now != text:
		text = now
		queue_redraw()


func _process(delta: float) -> void:
	_bump = move_toward(_bump, 0.0, delta / 0.2)
	if _bump <= 0.0:
		set_process(false)
	queue_redraw()


func _draw() -> void:
	var grow := 1.0 + 0.12 * sin(_bump * PI) if place > 0 else 1.0
	draw_set_transform(size * 0.5, tilt, Vector2.ONE * grow)
	var box := Rect2(-size * 0.5, size)
	if board != "" and long:
		Kit.board(self, board, box)
	elif board != "":
		Kit.fit(self, board, box)
	if snowy:
		Kit.snow_on(self, box.position.x + size.x * snow_at.x, box.position.y + size.y * snow_at.y, size.x * snow_at.z, u)
	if icon != "":
		var side := size.y * icon_size
		Kit.fit(self, icon, Rect2(box.position.x + size.x * icon_x - side * 0.5, -side * 0.5 - 2.0 * u, side, side))
	if text != "":
		Kit.write(self, text, Rect2(box.position + Vector2(text_pad.x * u, -2.0 * u), size - Vector2((text_pad.x + text_pad.y) * u, 0.0)),
				text_size * u, text_color, text_side, text_edge)
	if place > 0:
		Kit.place(self, place, number_move * u, size.y * number_size)
	elif number != "":
		var tall := size.y * number_size
		tall *= minf(1.0, size.x * 0.8 / Kit.number_width(number, tall))
		Kit.number(self, number, number_move * u, tall * (1.0 + 0.22 * sin(_bump * PI)))
	if paint.is_valid():
		paint.call(self)
