extends "res://scripts/ui/screen.gd"
## Racing with friends: a quick race, make a room, join one with its code, or pick an open
## room.
##
## set_rooms(null) while looking, or [{code, host, look, course, players, max, racing}].
## set_problem("", "lost", "full" or "gone") shows why joining didn't work.

const Row := preload("res://scripts/ui/row.gd")

signal quick_pressed
signal make_pressed
signal code_pressed
signal refresh_pressed
signal room_pressed(code: String)

var leave: UiButton
var refresh: UiButton
var quick: UiButton
var make: UiButton
var code: UiButton

var _rows: Array[Row] = []
var _rooms: Variant = null
var _state: Plate
var _problem: Plate
var _problem_icon := ""


func build() -> void:
	quick = button("wide_b", "i_quick", func() -> void: quick_pressed.emit())
	quick.icon_size = 0.84
	quick.snowy = true
	quick.snow_at = Vector3(0.5, 0.10, 0.8)
	make = button("wide_a", "i_make", func() -> void: make_pressed.emit())
	code = button("block_d", "i_key", func() -> void: code_pressed.emit())
	for small: UiButton in [make, code]:
		small.icon_size = 0.74
	refresh = button("block_a", "i_again", func() -> void: refresh_pressed.emit())
	_state = Plate.new()
	_state.board = "row_a"
	_state.icon_size = 0.66
	add_child(_state)
	for n in 5:
		var row := Row.new()
		row.pressed.connect(func() -> void: room_pressed.emit(str(_rooms[n]["code"])))
		add_child(row)
		_rows.append(row)
	_problem = Plate.new()
	_problem.board = "block_d"
	_problem.long = false
	_problem.visible = false
	_problem.paint = _paint_problem
	add_child(_problem)
	leave = back_button()
	first = quick
	leave.focus_neighbor_right = leave.get_path_to(refresh)
	refresh.focus_neighbor_left = refresh.get_path_to(leave)
	set_rooms(null)


func set_rooms(rooms: Variant) -> void:
	_rooms = rooms
	_state.visible = rooms == null or rooms.is_empty()
	_state.icon = "i_bubble" if rooms == null else "i_home"
	_state.queue_redraw()
	for n in _rows.size():
		if rooms != null and n < rooms.size():
			var room: Dictionary = rooms[n]
			_rows[n].fill({"name": room["host"], "look": room.get("look", {}), "note": room.get("course", ""),
					"side_number": "%d/%d" % [room["players"], room["max"]], "icons": ["i_flag"] if room.get("racing", false) else [], "dark": true})
	measure()


func set_problem(what: String) -> void:
	_problem_icon = {"lost": "i_lost", "full": "i_friends", "gone": "i_key"}.get(what, "")
	_problem.visible = _problem_icon != ""
	_problem.queue_redraw()


func _paint_problem(_on: Plate) -> void:
	if _problem_icon == "":
		return
	var side := _problem.size.y * 0.66
	Kit.fit(_problem, _problem_icon, Rect2(-side * 0.5, -side * 0.5 - 2.0 * u, side, side))
	if _problem_icon != "i_lost":
		Kit.fit(_problem, "i_cross", Rect2(side * 0.08, side * 0.0, side * 0.6, side * 0.6))


func arrange() -> void:
	var x := area.position.x
	var y := area.position.y
	place(leave, x, y, 72, 60)
	place(_problem, whole.x * 0.5 - 34, y, 68, 68)
	var list: Rect2
	if wide:
		var left := area.size.x * 0.42
		var top := y + 76.0
		var half := (area.size.y - 88.0) * 0.5
		place(quick, x + 8, top, left - 24, half)
		place(make, x + 8, top + half + 10, (left - 34) * 0.56, half)
		place(code, x + 18 + (left - 34) * 0.56, top + half + 10, (left - 34) * 0.44, half)
		list = Rect2(x + left, y + 70.0, area.size.x - left, area.size.y - 74.0)
		place(refresh, area.end.x - 62, y, 62, 62)
	else:
		var spare := clampf((area.size.y - 645.0) / 160.0, 0.0, 1.0)
		var top := y + 76.0 + spare * 10.0
		place(quick, whole.x * 0.5 - 98, top, 196, 120)
		place(make, whole.x * 0.5 - 148, top + 130, 160, 100)
		place(code, whole.x * 0.5 + 30, top + 130, 112, 100)
		var list_y := top + 254.0 + spare * 14.0
		list = Rect2(x, list_y, area.size.x, area.end.y - list_y)
		place(refresh, area.end.x - 62, y, 62, 62)
	var each := 60.0
	var room := int(floor((list.size.y + 4.0) / (each + 4.0)))
	for n in _rows.size():
		_rows[n].visible = _rooms != null and n < (_rooms as Array).size() and n < room
		if _rows[n].visible:
			place(_rows[n], list.position.x, list.position.y + n * (each + 4.0), list.size.x, each)
	place(_state, list.position.x + (list.size.x - 180.0) * 0.5, list.position.y + 8.0, 180, 60)
