extends "res://scripts/ui/screen.gd"
## A room: its code, who's in it, and clearly labeled host controls for
## Mode (Single Race / Grand Prix), Course, Bots (ON / OFF), Bot Difficulty, and Public / Private.

const Row := preload("res://scripts/ui/row.gd")
const Sign := preload("res://scripts/ui/sign.gd")
const Levels := preload("res://scripts/ui/levels.gd")
const Course := preload("res://scripts/ui/course.gd")

signal start_pressed
signal ready_changed(on: bool)
signal open_changed(on: bool)
signal grand_prix_toggled(on: bool)
signal bots_toggled(on: bool)
signal course_stepped(by: int)
signal level_picked(level: int)
signal wardrobe_pressed

var leave: UiButton
var walk_btn: UiButton
var wardrobe: UiButton
var _walking := false
var code_sign: Sign
var start: UiButton
var ready_button: UiButton
var mode_btn: UiButton
var bots_btn: UiButton
var door: UiButton
var before: UiButton
var after: UiButton
var course_plate: Plate
var levels: Levels
var wait: Plate

var _rows: Array[Row] = []
var _room := {}
var _look := {"kind": "ours", "colour": 0, "head": "", "body": ""}


func build() -> void:
	code_sign = Sign.new()
	code_sign.art = "plate"
	code_sign.cords = [0.2, 0.8]
	code_sign.cord_up = 24.0
	code_sign.text_size = 32.0
	add_child(code_sign)

	for n in 12:
		var row := Row.new()
		row.still()
		add_child(row)
		_rows.append(row)

	course_plate = Plate.new()
	course_plate.board = "row_b"
	course_plate.text_size = 21.0
	add_child(course_plate)

	before = button("block_c", "", func() -> void: course_stepped.emit(-1))
	before.paint = func(on: UiButton) -> void: Course.paint_arrow(on, true, u)
	after = button("block_c", "", func() -> void: course_stepped.emit(1))
	after.paint = func(on: UiButton) -> void: Course.paint_arrow(on, false, u)

	levels = Levels.new()
	levels.picked.connect(func(now: int) -> void: level_picked.emit(now))
	add_child(levels)

	mode_btn = button("wide_a", "i_cup", func() -> void: grand_prix_toggled.emit(not _room.get("grand_prix", false)))
	mode_btn.icon_size = 0.56
	mode_btn.label = "SINGLE RACE"
	mode_btn.label_size = 13.0

	bots_btn = button("block_c", "", func() -> void: bots_toggled.emit(not _room.get("bots", true)))
	bots_btn.label = "BOTS: ON"
	bots_btn.label_size = 14.0

	door = button("block_d", "i_open", func() -> void: open_changed.emit(not _room.get("open", false)))
	door.icon_size = 0.58
	door.label = "PRIVATE"
	door.label_size = 12.0

	start = button("play", "i_play", func() -> void: start_pressed.emit())
	start.icon_size = 0.50
	start.icon_move = Vector2(6, 0)
	start.label = "START RACE"
	start.label_size = 18.0

	ready_button = button("wide_b", "i_tick", func() -> void: ready_changed.emit(not _room.get("ready", false)))
	ready_button.icon_size = 0.60
	ready_button.label = "READY"
	ready_button.label_size = 16.0

	wait = Plate.new()
	wait.board = "row_a"
	wait.text = "WAITING FOR HOST"
	wait.text_size = 16.0
	wait.text_color = Kit.PALE
	wait.text_edge = Kit.DARK
	add_child(wait)

	leave = button("block_b", "i_leave", func() -> void: back.emit())
	leave.icon_size = 0.58
	leave.label = "LEAVE"
	leave.label_size = 12.0

	walk_btn = button("block_c", "", _toggle_walk)
	walk_btn.label = "WALK"
	walk_btn.label_size = 12.0

	wardrobe = button("block_a", "", func() -> void: wardrobe_pressed.emit())
	wardrobe.paint = _paint_penguin
	wardrobe.label = "EDIT"
	wardrobe.label_size = 12.0

	first = start


func _paint_penguin(on: UiButton) -> void:
	var side := minf(on.size.x, on.size.y) * 0.48
	Kit.face(on, _look, Vector2(0.0, -8.0 * u), side, Kit.PALE)


func set_room(room: Dictionary) -> void:
	_room = room
	code_sign.text = "ROOM " + str(room.get("code", ""))
	code_sign.queue_redraw()
	var players: Array = room.get("players", [])
	for n in _rows.size():
		_rows[n].visible = n < players.size()
		if n < players.size():
			var p: Dictionary = players[n]
			if p.get("me", false) and p.has("look"):
				_look = p["look"]
				wardrobe.queue_redraw()
			var icons: Array = []
			if p.get("away", false):
				icons.append("i_bubble")
			elif p.get("ready", false):
				icons.append("i_tick")
			if p.get("host", false):
				icons.append("i_home")
			_rows[n].fill({
				"name": p["name"],
				"look": p.get("look", {}),
				"me": p.get("me", false),
				"away": p.get("away", false),
				"icons": icons,
				"dark": true,
			})
	var host: bool = room.get("host", false)
	var racing: bool = room.get("racing", false)
	var is_gp: bool = bool(room.get("grand_prix", false))
	var with_bots: bool = bool(room.get("bots", true))
	var is_open: bool = bool(room.get("open", false))

	course_plate.set_text("4 RANDOM TRACKS" if is_gp else str(room.get("course", "")))
	levels.set_level(int(room.get("level", 2)))
	levels.set_fixed(not host or racing)
	levels.visible = with_bots and (host or bool(room.get("can_ready", true)))

	for part: UiButton in [before, after]:
		part.visible = host and not racing and not is_gp

	mode_btn.visible = host and not racing and bool(room.get("can_grand_prix", false))
	mode_btn.icon = "i_cup" if is_gp else "i_flag"
	mode_btn.label = "GRAND PRIX" if is_gp else "SINGLE RACE"
	mode_btn.set_picked(is_gp)
	mode_btn.queue_redraw()

	bots_btn.visible = host and not racing
	bots_btn.label = "BOTS: ON" if with_bots else "BOTS: OFF"
	bots_btn.set_picked(with_bots)
	bots_btn.queue_redraw()

	door.icon = "i_open" if is_open else "i_lock"
	door.label = "PUBLIC" if is_open else "PRIVATE"
	door.visible = host
	door.queue_redraw()

	start.visible = host and not racing
	start.disabled = not room.get("can_start", true)
	start.focus_mode = Control.FOCUS_NONE if start.disabled else Control.FOCUS_ALL
	var can_ready: bool = room.get("can_ready", true)
	ready_button.visible = not host and not racing and can_ready
	ready_button.set_picked(room.get("ready", false))
	wait.visible = racing or (not host and not can_ready)
	wait.set_text("RACE IN PROGRESS" if racing else "WAITING FOR HOST")
	first = start if start.visible and not start.disabled else (ready_button if ready_button.visible else leave)
	if _rows[0].is_inside_tree():
		measure()


func _toggle_walk() -> void:
	_walking = not _walking
	walk_btn.label = "MENU" if _walking else "WALK"
	walk_btn.queue_redraw()
	var show_ui := not _walking
	for row: Row in _rows:
		row.visible = show_ui
	code_sign.visible = show_ui
	course_plate.visible = show_ui
	before.visible = show_ui and _room.get("host", false)
	after.visible = show_ui and _room.get("host", false)
	levels.visible = show_ui
	mode_btn.visible = show_ui and _room.get("host", false)
	bots_btn.visible = show_ui and _room.get("host", false)
	door.visible = show_ui and _room.get("host", false)
	start.visible = show_ui and _room.get("host", false)
	ready_button.visible = show_ui and not _room.get("host", false)
	wait.visible = show_ui and not _room.get("host", false) and _room.get("racing", false)


func arrange() -> void:
	var x := area.position.x
	var y := area.position.y
	place(leave, x, y, 72, 62)
	place(walk_btn, x + 76, y, 66, 54)
	var host: bool = _room.get("host", false)
	if wide:
		var left := area.size.x * 0.54
		place(code_sign, x + 78, y + 6, left - 156, 54)
		place(wardrobe, x + left - 74, y, 70, 62)
		var tall := minf(48.0, (area.size.y - 74.0) / 6.0)
		_put_rows(x, y + 74.0, left - 6.0, tall)
		_put_choices(x + left + 8.0, y + 4.0, area.size.x - left - 8.0, host)
		_put_go(x + left + 8.0 + (area.size.x - left - 8.0) * 0.5, area.end.y - 104.0)
	else:
		var spare := clampf((area.size.y - 645.0) / 160.0, 0.0, 1.0)
		place(code_sign, x + 78, y + 6, area.size.x - 156, 56)
		place(wardrobe, area.end.x - 72, y, 72, 62)
		var rows_y := y + 70.0 + spare * 8.0
		var row_h := 38.0 + spare * 3.0
		_put_rows(x, rows_y, area.size.x, row_h)
		_put_choices(x, rows_y + 6.0 * row_h + 8.0 + spare * 10.0, area.size.x, host)
		_put_go(whole.x * 0.5, area.end.y - 104.0 - spare * 6.0)


func _put_rows(x: float, y: float, across: float, tall: float) -> void:
	var each := across * 0.5
	for n in _rows.size():
		place(_rows[n], x + (n % 2) * each, y + (n / 2) * tall, each - 3.0, tall - 3.0)


func _put_choices(x: float, y: float, across: float, host: bool) -> void:
	var side := 58.0
	place(before, x, y, side, side)
	place(after, x + across - side, y, side, side)
	var show_arrows := before.visible
	var room := side + 4.0 if show_arrows else 4.0
	place(course_plate, x + room, y + 3.0, across - room * 2.0, 52)
	if host:
		var gap := 6.0
		var row_y := y + 64.0
		var count := (1 if mode_btn.visible else 0) + (1 if bots_btn.visible else 0) + (1 if door.visible else 0)
		if count > 0:
			var each := (across - gap * float(count - 1)) / float(count)
			var cx := x
			for btn: UiButton in [mode_btn, bots_btn, door]:
				if btn.visible:
					place(btn, cx, row_y, each, 64)
					cx += each + gap
		place(levels, x + 8.0, row_y + 72.0, across - 16.0, 56)
	else:
		place(levels, x + (across - 200.0) * 0.5, y + 68.0, 200, 58)


func _put_go(middle: float, y: float) -> void:
	place(start, middle - 108, y, 216, 100)
	place(ready_button, middle - 82, y, 164, 96)
	place(wait, middle - 110, y + 18, 220, 60)
