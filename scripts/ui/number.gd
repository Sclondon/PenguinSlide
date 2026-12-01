extends Control
## A big carved number (or GO) on its own, or your finishing place with a flag. show_text()
## pops it in, and it goes away by itself if it's given a time.

const Kit := preload("res://scripts/ui/kit.gd")

var text := ""
## A finishing place to show instead of `text`.
var place := 0
var tall := 120.0
var u := 1.0

var _pop := 0.0
var _left := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


## `seconds` of 0 keeps it up until clear().
func show_text(now: String, seconds := 0.0) -> void:
	text = now
	place = 0
	_pop = 1.0
	_left = seconds
	set_process(true)
	queue_redraw()


## A finishing place, with a flag, until clear().
func show_place(now: int) -> void:
	show_text("")
	place = now


func clear() -> void:
	text = ""
	place = 0
	_left = 0.0
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	_pop = move_toward(_pop, 0.0, delta / 0.2)
	if _left > 0.0:
		_left -= delta
		if _left <= 0.0:
			clear()
			return
	elif _pop <= 0.0:
		set_process(false)
	queue_redraw()


func _draw() -> void:
	if text == "" and place == 0:
		return
	var tint := Color(1, 1, 1, clampf(_left * 6.0, 0.0, 1.0) if _left > 0.0 else 1.0)
	draw_set_transform(size * 0.5, -0.03, Vector2.ONE * (1.0 + 0.35 * _pop * _pop))
	if place > 0:
		Kit.place(self, place, Vector2(-tall * 0.22 * u, 0.0), tall * 0.92 * u)
		var side := tall * 0.62 * u
		Kit.fit(self, "i_flag", Rect2(tall * 0.46 * u, -side * 0.5, side, side))
		return
	var big := true
	for letter in text:
		big = big and Kit.Atlas.PIECES.has("b_" + letter)
	Kit.number(self, text, Vector2.ZERO, tall * u, tint, big)
