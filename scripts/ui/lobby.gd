extends "res://scripts/ui/screen.gd"
## A room: its code, who's in it, and what the host has picked.
##
## set_room({code, players: [{name, look, host, me, ready, away}], host: bool (you are),
##   open: bool, ready: bool (you are), racing: bool, can_start: bool, can_ready: bool (no to show waiting instead), course: String,
##   level: 1 to 3}). Leaving is `back`.

const Row := preload("res://scripts/ui/row.gd")
const Sign := preload("res://scripts/ui/sign.gd")
const Levels := preload("res://scripts/ui/levels.gd")
const Course := preload("res://scripts/ui/course.gd")

signal start_pressed
signal ready_changed(on: bool)
signal open_changed(on: bool)
signal grand_prix_toggled(on: bool)
signal course_stepped(by: int)
signal level_picked(level: int)
signal wardrobe_pressed

var leave: UiButton
var wardrobe: UiButton
var code_sign: Sign
var start: UiButton
var ready_button: UiButton
var cup: UiButton
var door: UiButton
var before: UiButton
var after: UiButton
var course_plate: Plate
var levels: Levels
var wait: Plate

var _rows: Array[Row] = []
var _room := {}


func build() -> void:
	code_sign = Sign.new()
	code_sign.art = "plate"
	code_sign.cords = [0.2, 0.8]
	code_sign.cord_up = 24.0
	code_sign.text_size = 36.0
	add_child(code_sign)
	for n in 8:
		var row := Row.new()
		row.still()
		add_child(row)
		_rows.append(row)
	course_plate = Plate.new()
	course_plate.board = "row_b"
	course_plate.text_size = 23.0
	add_child(course_plate)
	before = button("block_c", "", func() -> void: course_stepped.emit(-1))
	before.paint = func(on: UiButton) -> void: Course.paint_arrow(on, true, u)
	after = button("block_c", "", func() -> void: course_stepped.emit(1))
	after.paint = func(on: UiButton) -> void: Course.paint_arrow(on, false, u)
	levels = Levels.new()
	levels.picked.connect(func(now: int) -> void: level_picked.emit(now))
	add_child(levels)
	cup = button("block_d", "i_cup", func() -> void: grand_prix_toggled.emit(not _room.get("grand_prix", false)))
	cup.icon_size = 0.7
	cup.visible = false
	door = button("block_d", "i_open", func() -> void: open_changed.emit(not _room.get("open", false)))
	door.icon_size = 0.7
	start = button("play", "i_play", func() -> void: start_pressed.emit())
	start.icon_size = 0.56
	start.icon_move = Vector2(14, 0)
	ready_button = button("wide_b", "i_tick", func() -> void: ready_changed.emit(not _room.get("ready", false)))
	ready_button.icon_size = 0.68
	wait = Plate.new()
	wait.board = "row_a"
	wait.icon = "i_flag"
	wait.icon_size = 0.72
	add_child(wait)
	leave = button("block_b", "i_leave", func() -> void: back.emit())
	leave.icon_size = 0.66
	wardrobe = button("block_a", "i_jumper", func() -> void: wardrobe_pressed.emit())
	wardrobe.icon_size = 0.74
	first = start


func set_room(room: Dictionary) -> void:
	_room = room
	code_sign.text = str(room.get("code", ""))
	code_sign.queue_redraw()
	var players: Array = room.get("players", [])
	for n in _rows.size():
		_rows[n].visible = n < players.size()
		if n < players.size():
			var p: Dictionary = players[n]
			var icons: Array = []
			if p.get("away", false):
				icons.append("i_bubble")
			elif p.get("ready", false):
				icons.append("i_tick")
			if p.get("host", false):
				icons.append("i_home")
			_rows[n].fill({"name": p["name"], "look": p.get("look", {}), "me": p.get("me", false),
					"away": p.get("away", false), "icons": icons, "dark": true})
	var host: bool = room.get("host", false)
	var racing: bool = room.get("racing", false)
	course_plate.set_text(str(room.get("course", "")))
	levels.set_level(int(room.get("level", 2)))
	levels.set_fixed(not host or racing)
	for part: UiButton in [before, after]:
		part.visible = host and not racing
	cup.visible = host and not racing and bool(room.get("can_grand_prix", false))
	cup.set_picked(bool(room.get("grand_prix", false)))
	door.icon = "i_open" if room.get("open", false) else "i_lock"
	door.visible = host
	start.visible = host and not racing
	start.disabled = not room.get("can_start", true)
	start.focus_mode = Control.FOCUS_NONE if start.disabled else Control.FOCUS_ALL
	var can_ready: bool = room.get("can_ready", true)
	ready_button.visible = not host and not racing and can_ready
	ready_button.set_picked(room.get("ready", false))
	# a picked button still changes when it's pressed
	wait.visible = racing or (not host and not can_ready)
	wait.icon = "i_flag" if racing else "i_bubble"
	wait.queue_redraw()
	levels.visible = host or can_ready
	first = start if start.visible and not start.disabled else (ready_button if ready_button.visible else leave)
	if _rows[0].is_inside_tree():
		measure()


func arrange() -> void:
	var x := area.position.x
	var y := area.position.y
	place(leave, x, y, 64, 64)
	var host: bool = _room.get("host", false)
	if wide:
		var left := area.size.x * 0.57
		place(code_sign, x + 72, y + 6, left - 148, 56)
		place(wardrobe, x + left - 70, y, 64, 64)
		var tall := minf(60.0, (area.size.y - 74.0) / 4.0)
		_put_rows(x, y + 74.0, left - 6.0, tall)
		_put_choices(x + left + 8.0, y + 4.0, area.size.x - left - 8.0, host)
		_put_go(x + left + 8.0 + (area.size.x - left - 8.0) * 0.5, area.end.y - 112.0)
	else:
		var spare := clampf((area.size.y - 645.0) / 160.0, 0.0, 1.0)
		place(code_sign, x + 74, y + 6, area.size.x - 148, 58)
		place(wardrobe, area.end.x - 64, y, 64, 64)
		var rows_y := y + 82.0 + spare * 16.0
		_put_rows(x, rows_y, area.size.x, 56.0 + spare * 4.0)
		_put_choices(x, rows_y + 4.0 * (56.0 + spare * 4.0) + 16.0 + spare * 20.0, area.size.x, host)
		_put_go(whole.x * 0.5, area.end.y - 114.0 - spare * 8.0)


func _put_rows(x: float, y: float, across: float, tall: float) -> void:
	var each := across * 0.5
	for n in _rows.size():
		place(_rows[n], x + (n % 2) * each, y + (n / 2) * tall, each - 3.0, tall - 3.0)


func _put_choices(x: float, y: float, across: float, host: bool) -> void:
	var side := 64.0
	place(before, x, y, side, side)
	place(after, x + across - side, y, side, side)
	var room := side + 4.0 if host else 10.0
	place(course_plate, x + room, y + 4.0, across - room * 2.0, 56)
	if host:
		if cup.visible:
			place(levels, x + 12, y + 76, across - 172, 62)
			place(cup, x + across - 154, y + 72, 70, 70)
			place(door, x + across - 78, y + 72, 70, 70)
		else:
			place(levels, x + 20, y + 76, across - 124, 62)
			place(door, x + across - 88, y + 72, 70, 70)
	else:
		place(levels, x + (across - 190.0) * 0.5, y + 76, 190, 62)


func _put_go(middle: float, y: float) -> void:
	place(start, middle - 104, y, 208, 110)
	place(ready_button, middle - 78, y, 156, 102)
	place(wait, middle - 90, y + 20, 180, 64)
