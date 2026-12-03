extends "res://scripts/ui/screen.gd"
## Play & Rooms hub (opened directly from PLAY on the home screen):
## Quick Play, Grand Prix, Tracks/Trial/KOTH, Create Room, Join by Code, and the live Open Rooms list.
## Every button has a clear text label.

const Row := preload("res://scripts/ui/row.gd")
const Sign := preload("res://scripts/ui/sign.gd")

signal quick_play_pressed
signal grand_prix_pressed
signal tracks_pressed
signal plaza_pressed
signal tundra_pressed
signal make_pressed
signal code_pressed
signal refresh_pressed
signal room_pressed(code: String)

var leave: UiButton
var header: Sign
var refresh: UiButton
var quick_play: UiButton
var grand_prix: UiButton
var tracks: UiButton
var plaza: UiButton
var tundra: UiButton
var make: UiButton
var code: UiButton

var _rows: Array[Row] = []
var _rooms: Variant = null
var _state: Plate
var _rooms_head: Plate
var _problem: Plate
var _problem_icon := ""


func build() -> void:
	leave = back_button()
	leave.label = "BACK"
	leave.label_size = 13.0

	header = Sign.new()
	header.art = "plate"
	header.cords = [0.2, 0.8]
	header.cord_up = 24.0
	header.text = "PLAY & ROOMS"
	header.text_size = 22.0
	add_child(header)

	refresh = button("block_a", "i_again", func() -> void: refresh_pressed.emit())
	refresh.icon_size = 0.62
	refresh.label = "REFRESH"
	refresh.label_size = 11.0

	quick_play = button("play", "i_play", func() -> void: quick_play_pressed.emit())
	quick_play.icon_size = 0.52
	quick_play.icon_move = Vector2(6, 0)
	quick_play.label = "QUICK PLAY"
	quick_play.label_size = 17.0
	quick_play.snowy = true
	quick_play.snow_at = Vector3(0.58, 0.09, 0.42)

	grand_prix = button("wide_b", "i_cup", func() -> void: grand_prix_pressed.emit())
	grand_prix.icon_size = 0.68
	grand_prix.label = "GRAND PRIX"
	grand_prix.label_size = 14.0
	grand_prix.snowy = true
	grand_prix.snow_at = Vector3(0.5, 0.10, 0.78)

	tracks = button("wide_a", "i_flag", func() -> void: tracks_pressed.emit())
	tracks.icon_size = 0.68
	tracks.label = "TRACKS & MORE"
	tracks.label_size = 13.0

	plaza = button("wide_b", "i_friends", func() -> void: plaza_pressed.emit())
	plaza.icon_size = 0.68
	plaza.label = "LOBBY PLAZA"
	plaza.label_size = 12.0

	tundra = button("wide_a", "i_play", func() -> void: tundra_pressed.emit())
	tundra.icon_size = 0.68
	tundra.label = "TUNDRA"
	tundra.label_size = 12.0

	make = button("wide_a", "i_make", func() -> void: make_pressed.emit())
	make.icon_size = 0.66
	make.label = "CREATE ROOM"
	make.label_size = 13.0

	code = button("block_d", "i_key", func() -> void: code_pressed.emit())
	code.icon_size = 0.66
	code.label = "JOIN CODE"
	code.label_size = 13.0

	_rooms_head = Plate.new()
	_rooms_head.board = "shelf"
	_rooms_head.text = "OPEN ROOMS"
	_rooms_head.text_size = 16.0
	_rooms_head.text_color = Kit.PALE
	_rooms_head.text_edge = Kit.DARK
	add_child(_rooms_head)

	_state = Plate.new()
	_state.board = "row_a"
	_state.text_size = 18.0
	_state.text_color = Kit.PALE
	_state.text_edge = Kit.DARK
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
	_problem.text_size = 14.0
	_problem.text_color = Kit.PALE
	_problem.text_edge = Kit.DARK
	add_child(_problem)

	first = quick_play
	set_rooms(null)


func set_rooms(rooms: Variant) -> void:
	_rooms = rooms
	_state.visible = rooms == null or (rooms as Array).is_empty()
	_state.set_text("LOADING ROOMS..." if rooms == null else "NO OPEN ROOMS YET")
	for n in _rows.size():
		if rooms != null and n < (rooms as Array).size():
			var room: Dictionary = rooms[n]
			_rows[n].fill({
				"name": room["host"],
				"look": room.get("look", {}),
				"note": room.get("course", ""),
				"side_number": "%d/%d" % [room["players"], room["max"]],
				"icons": ["i_flag"] if room.get("racing", false) else [],
				"dark": true,
			})
	measure()


func set_problem(what: String) -> void:
	_problem_icon = what
	var msg: String = str({"lost": "NO CONNECTION", "full": "ROOM FULL", "gone": "ROOM NOT FOUND"}.get(what, ""))
	_problem.visible = msg != ""
	_problem.set_text(msg)


func arrange() -> void:
	var x := area.position.x
	var y := area.position.y
	place(leave, x, y, 76, 58)
	place(refresh, area.end.x - 76, y, 76, 58)
	var head_w := minf(260.0, area.size.x - 168.0)
	place(header, x + (area.size.x - head_w) * 0.5, y + 4.0, head_w, 52)
	place(_problem, x + (area.size.x - 180.0) * 0.5, y + 58.0, 180, 34)

	var list: Rect2
	if wide:
		var left := area.size.x * 0.48
		var top := y + 70.0
		var gap := 8.0
		var usable_h := area.end.y - top - 6.0
		var r1_h := minf(98.0, usable_h * 0.36)
		var r2_h := minf(84.0, (usable_h - r1_h - gap * 2.0) * 0.5)
		var col_w := (left - 14.0 - gap) * 0.5
		var r2_col_w := (left - 14.0 - gap * 2.0) / 3.0
		place(quick_play, x + 4.0, top, col_w, r1_h)
		place(grand_prix, x + 4.0 + col_w + gap, top, col_w, r1_h)
		place(tracks, x + 4.0, top + r1_h + gap, r2_col_w, r2_h)
		place(plaza, x + 4.0 + r2_col_w + gap, top + r1_h + gap, r2_col_w, r2_h)
		place(tundra, x + 4.0 + (r2_col_w + gap) * 2.0, top + r1_h + gap, r2_col_w, r2_h)
		place(make, x + 4.0, top + r1_h + r2_h + gap * 2.0, col_w, r2_h)
		place(code, x + 4.0 + col_w + gap, top + r1_h + r2_h + gap * 2.0, col_w, r2_h)

		var rx := x + left + 4.0
		var rw := area.size.x - left - 4.0
		place(_rooms_head, rx, top, rw, 34.0)
		list = Rect2(rx, top + 40.0, rw, area.end.y - top - 44.0)
	else:
		var top := y + 68.0
		var gap := 8.0
		var w := area.size.x
		var half := (w - gap) * 0.5
		var r1_h := 88.0
		var r2_h := 72.0
		var r3_h := 72.0
		var third := (w - gap * 2.0) / 3.0
		place(quick_play, x, top, half, r1_h)
		place(grand_prix, x + half + gap, top, half, r1_h)
		place(tracks, x, top + r1_h + gap, third, r2_h)
		place(plaza, x + third + gap, top + r1_h + gap, third, r2_h)
		place(tundra, x + (third + gap) * 2.0, top + r1_h + gap, third, r2_h)
		place(make, x, top + r1_h + r2_h + gap * 2.0, half, r3_h)
		place(code, x + half + gap, top + r1_h + r2_h + gap * 2.0, half, r3_h)
		var list_head_y := top + r1_h + r2_h + r3_h + gap * 3.0 + 4.0
		place(_rooms_head, x, list_head_y, w, 32.0)
		var list_y := list_head_y + 36.0
		list = Rect2(x, list_y, w, area.end.y - list_y)

	var each := 56.0
	var room_cap := maxi(1, int(floor((list.size.y + 4.0) / (each + 4.0))))
	for n in _rows.size():
		_rows[n].visible = _rooms != null and n < (_rooms as Array).size() and n < room_cap
		if _rows[n].visible:
			place(_rows[n], list.position.x, list.position.y + n * (each + 4.0), list.size.x, each)
	place(_state, list.position.x + (list.size.x - minf(240.0, list.size.x)) * 0.5, list.position.y + 8.0, minf(240.0, list.size.x), 54)
