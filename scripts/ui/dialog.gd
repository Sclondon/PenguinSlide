extends "res://scripts/ui/screen.gd"
## A question asked with symbols, then a tick or a cross. ask(["i_leave", "i_cup"]) shows it.
## Escape is the cross.

signal answered(yes: bool)

var yes: UiButton
var no: UiButton

var _board: Plate
var _icons: Array = []


func build() -> void:
	_board = Plate.new()
	_board.board = "rail_b"
	_board.snowy = true
	_board.snow_at = Vector3(0.36, 0.07, 0.56)
	_board.paint = _paint_icons
	add_child(_board)
	no = button("block_b", "i_cross", func() -> void: answered.emit(false))
	yes = button("block_a", "i_tick", func() -> void: answered.emit(true))
	first = no


func ask(icons: Array) -> void:
	_icons = icons
	visible = true
	measure()
	if Kit.keys:
		no.grab_focus()


func arrange() -> void:
	var middle := whole * 0.5
	place(_board, middle.x - 130, middle.y - 116, 260, 116)
	place(no, middle.x - 100, middle.y + 12, 84, 84)
	place(yes, middle.x + 16, middle.y + 12, 84, 84)


func _paint_icons(_on: Plate) -> void:
	var side := 72.0 * u
	for n in _icons.size():
		var x := (n - (_icons.size() - 1) * 0.5) * side * 1.15
		Kit.fit(_board, _icons[n], Rect2(x - side * 0.5, -side * 0.5 - 2.0 * u, side, side))


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back.emit()
