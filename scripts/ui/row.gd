extends "res://scripts/ui/button.gd"
## A row in a list: a place, a head, a name, then a time, points or symbols. Call still()
## if it isn't for pressing.

var lead := 0
var look := {}
## A smaller second line, under the name.
var note := ""
## Writing at the right, and a carved number or symbols to the right of that.
var side_text := ""
var side_number := ""
var icons: Array = []
var me := false
var away := false


func _init() -> void:
	super()
	long = true
	board = "row_b"
	paint = _paint_row
	loop_room = -1.0


func still() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func fill(data: Dictionary) -> void:
	lead = int(data.get("lead", 0))
	look = data.get("look", {})
	text = ""
	_name = str(data.get("name", ""))
	note = str(data.get("note", ""))
	side_text = str(data.get("side_text", ""))
	side_number = str(data.get("side_number", ""))
	icons = data.get("icons", [])
	me = data.get("me", false)
	away = data.get("away", false)
	board = "row_c" if me else ("row_a" if data.get("dark", false) else "row_b")
	queue_redraw()


var _name := ""


func _paint_row(_on: Control) -> void:
	var tall := size.y
	var left := -size.x * 0.5 + 12.0 * u
	var right := size.x * 0.5 - 17.0 * u
	var ink := Kit.PALE if board == "row_a" else Kit.DARK
	if lead > 0:
		Kit.place(self, lead, Vector2(left + tall * 0.42, -2.0 * u), tall * 0.64)
		left += tall * 0.92
	if not look.is_empty():
		Kit.face(self, look, Vector2(left + tall * 0.30, tall * 0.02), tall * 0.50)
		left += tall * 0.68
	for icon_name: String in icons:
		var side := tall * 0.48
		Kit.fit(self, icon_name, Rect2(right - side, -side * 0.5 - 2.0 * u, side, side))
		right -= side + 2.0 * u
	if side_number != "":
		var across := Kit.number_width(side_number, tall * 0.48)
		Kit.number(self, side_number, Vector2(right - across * 0.5, -2.0 * u), tall * 0.48)
		right -= across + 6.0 * u
	if side_text != "":
		var across := Kit.font().get_string_size(side_text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(tall * 0.38)).x
		Kit.write(self, side_text, Rect2(right - across - 2.0, -tall * 0.5 - 2.0 * u, across + 2.0, tall), tall * 0.38, ink, 1)
		right -= across + 6.0 * u
	var tint := Color(ink, 0.55) if away else ink
	var box := Rect2(left, -tall * 0.5 - 2.0 * u, right - left, tall)
	if note == "":
		Kit.write(self, _name, box, tall * 0.42, tint, -1)
	else:
		Kit.write(self, _name, Rect2(left, -tall * 0.42, right - left, tall * 0.46), tall * 0.38, tint, -1)
		Kit.write(self, note, Rect2(left, -tall * 0.06, right - left, tall * 0.42), tall * 0.28, tint, -1)
