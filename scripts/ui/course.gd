extends "res://scripts/ui/screen.gd"
## Picking a course and how fast the rivals are, for a race on your own.
##
## set_course({name, picture: Texture2D (leave it out for a large map instead), map: a minimap course, best: seconds or -1}).
## The caller answers stepped(-1 or 1) with another set_course(). set_level(1 to 3).

const Sign := preload("res://scripts/ui/sign.gd")
const Minimap := preload("res://scripts/ui/minimap.gd")
const Levels := preload("res://scripts/ui/levels.gd")

signal stepped(by: int)
signal level_picked(level: int)
signal play_pressed
signal trial_pressed
signal koth_pressed
signal maker_pressed

var leave: UiButton
var name_sign: Sign
var map: Minimap
var best: Plate
var levels: Levels
var before: UiButton
var after: UiButton
var play: UiButton
var trial: UiButton
var koth: UiButton
var maker: UiButton

var _picture: Texture2D
var _frame := Rect2()


func build() -> void:
	name_sign = Sign.new()
	name_sign.art = "plate"
	name_sign.cords = [0.2, 0.8]
	name_sign.cord_up = 24.0
	name_sign.text_size = 25.0
	add_child(name_sign)
	map = Minimap.new()
	add_child(map)
	best = Plate.new()
	best.board = "row_b"
	best.icon = "i_clock"
	best.icon_x = 0.17
	best.icon_size = 0.74
	best.text_pad = Vector2(46, 12)
	best.text_size = 23.0
	add_child(best)
	levels = Levels.new()
	levels.picked.connect(func(now: int) -> void: level_picked.emit(now))
	add_child(levels)
	before = button("block_c", "", func() -> void: stepped.emit(-1))
	before.paint = _paint_arrow.bind(true)
	after = button("block_c", "", func() -> void: stepped.emit(1))
	after.paint = _paint_arrow.bind(false)
	play = button("play", "i_play", func() -> void: play_pressed.emit())
	play.icon_size = 0.50
	play.icon_move = Vector2(6, 0)
	play.label = "RACE"
	play.label_size = 17.0
	trial = button("block_d", "i_clock", func() -> void: trial_pressed.emit())
	trial.icon_size = 0.60
	trial.label = "TRIAL"
	trial.label_size = 12.0
	koth = button("block_a", "i_cup", func() -> void: koth_pressed.emit())
	koth.icon_size = 0.60
	koth.label = "BRAWL"
	koth.label_size = 12.0
	maker = button("block_c", "", func() -> void: maker_pressed.emit())
	maker.label = "MAKER"
	maker.label_size = 12.0
	leave = back_button()
	leave.label = "BACK"
	leave.label_size = 13.0
	first = play


static func paint_arrow(on: UiButton, flip: bool, points: float) -> void:
	var side := on.size.y * 0.62
	if flip:
		on.draw_set_transform(on.size * 0.5 + Vector2(0.0, on.sink() * 3.0 * points), 0.0, Vector2(-1.0, 1.0))
	Kit.fit(on, "i_next", Rect2(-side * 0.5, -side * 0.5 - 2.0 * points, side, side))
	if flip:
		on.draw_set_transform(on.size * 0.5)


func _paint_arrow(on: UiButton, flip: bool) -> void:
	paint_arrow(on, flip, u)


func set_course(data: Dictionary) -> void:
	name_sign.text = str(data.get("name", ""))
	name_sign.visible = name_sign.text != ""
	name_sign.queue_redraw()
	_picture = data.get("picture")
	map.set_course(data.get("map", {}))
	map.queue_redraw()
	var time := float(data.get("best", -1.0))
	best.visible = time >= 0.0
	best.set_text(Kit.clock(time))
	measure()


func set_level(now: int) -> void:
	levels.set_level(now)


func arrange() -> void:
	var x := area.position.x
	var y := area.position.y
	place(leave, x, y, 72, 60)
	map.centred = _picture == null
	if _picture == null:
		_arrange_map(x, y)
		return
	if wide:
		var tall := area.size.y
		var left := area.size.x * 0.47
		place(name_sign, x + 80, y + 8, left - 80, 54)
		_frame = Rect2(x + 4, y + 72, left - 8, tall - 76)
		var from := x + left + 14.0
		var room := area.end.x - from
		place(map, from, y + 2, room - 182.0, tall - 122.0)
		place(best, area.end.x - 168, y + 12, 168, 50)
		place(levels, area.end.x - 168, y + 72, 168, 62)
		place(maker, area.end.x - 168, y + 144, 168, 52)
		_play_row(from + (room - 352.0) * 0.5 if room > 352.0 else from, area.end.y - 100.0, minf(room, 352.0))
	else:
		place(maker, area.end.x - 84, y + 4, 84, 54)
		place(name_sign, x + 78, y + 6, area.size.x - 168, 54)
		var spare := clampf((area.size.y - 645.0) / 160.0, 0.0, 1.0)
		var frame_y := y + 76.0 + spare * 14.0
		_frame = Rect2(x + 4, frame_y, area.size.x - 8, 216.0 + spare * 60.0)
		var low := _frame.end.y + 16.0 + spare * 14.0
		var play_y := area.end.y - 112.0
		var map_room := play_y - low - 10.0
		place(map, x + 16, low, 140, minf(map_room, 220.0))
		place(best, area.end.x - 180, low + 12, 176, 54)
		place(levels, area.end.x - 180, low + 84, 176, 64)
		_play_row(x, play_y, area.size.x)


## With no picture, the route has the space.
func _arrange_map(x: float, y: float) -> void:
	if wide:
		var left := area.size.x * 0.52
		place(name_sign, x + 80, y + 8, left - 80, 54)
		place(map, x, y + 70, left, area.size.y - 74)
		var from := x + left + 8.0
		var room := area.end.x - from
		var middle := from + room * 0.5
		place(best, middle - 92, y + 12, 184, 54)
		place(levels, middle - 92, y + 78, 184, 62)
		place(maker, middle - 92, y + 150, 184, 52)
		_play_row(middle - minf(room, 352.0) * 0.5, area.end.y - 112.0, minf(room, 352.0))
		return
	place(maker, area.end.x - 84, y + 4, 84, 54)
	place(name_sign, x + 78, y + 6, area.size.x - 168, 54)
	var play_y := area.end.y - 112.0
	var low := play_y - 84.0
	place(map, x + 12, y + 84, area.size.x - 24, low - y - 96.0)
	if best.visible:
		place(best, x + 2, low, 168, 60)
		place(levels, area.end.x - 174, low, 172, 64)
	else:
		place(levels, whole.x * 0.5 - 100, low, 200, 66)
	_play_row(x, play_y, area.size.x)


func _play_row(x: float, y: float, across: float) -> void:
	var side := minf(56.0, across * 0.15)
	var extra_w := minf(62.0, across * 0.17)
	var fish := across - side * 2.0 - extra_w * 2.0 - 18.0
	place(before, x, y + 16, side, 72)
	place(play, x + side + 4, y, fish, 102)
	place(trial, x + side + fish + 8, y + 14, extra_w, 76)
	place(koth, x + side + fish + extra_w + 12, y + 14, extra_w, 76)
	place(after, x + across - side, y + 16, side, 72)


func _draw() -> void:
	if _picture == null:
		return
	var box := Rect2(_frame.position * u, _frame.size * u)
	var edge := 16.0 * u
	var inside := box.grow(-edge * 0.7)
	var shape := _picture.get_size()
	var k := minf(shape.x / inside.size.x, shape.y / inside.size.y)
	var part := inside.size * k
	draw_texture_rect_region(_picture, inside, Rect2((shape - part) * 0.5, part))
	# four boards crossing at the corners
	var wood := edge * 1.5
	for right: bool in [false, true]:
		draw_set_transform(Vector2(box.end.x - edge * 0.5 if right else box.position.x + edge * 0.5, box.get_center().y), PI * 0.5 + (0.012 if right else -0.01))
		Kit.board(self, "shelf", Rect2(-box.size.y * 0.5 - 4.0 * u, -wood * 0.5, box.size.y + 8.0 * u, wood))
	for low: bool in [false, true]:
		draw_set_transform(Vector2(box.get_center().x, box.end.y - edge * 0.5 if low else box.position.y + edge * 0.5), 0.008 if low else -0.008)
		Kit.board(self, "shelf", Rect2(-box.size.x * 0.5 - 5.0 * u, -wood * 0.5, box.size.x + 10.0 * u, wood))
	draw_set_transform(Vector2.ZERO)
	Kit.snow_on(self, box.position.x + box.size.x * 0.68, box.position.y + 1.0 * u, box.size.x * 0.45, u)
