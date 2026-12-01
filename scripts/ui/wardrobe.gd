extends "res://scripts/ui/screen.gd"
## The wardrobe: your penguin, large (drag to turn it), then its kind, colour, and what's on
## its head and body. A bare peg is "nothing", and tapping what's on takes it off.
##
## set_kinds(["ours", ...]) and set_look({kind, colour, head, body}) say what's there.
## changed(look) gives the whole new look. The caller dresses stage.model to match.

const Stage := preload("res://scripts/ui/stage.gd")

signal changed(look: Dictionary)

const HEADS: Array[String] = ["", "hat", "goggles", "earmuffs"]
const BODIES: Array[String] = ["", "scarf", "jumper", "cape"]

var look := {"kind": "ours", "colour": 0, "head": "", "body": ""}
var stage: Stage
var leave: UiButton

var _kinds: Array = ["ours"]
## [{part, boards: String, buttons: [{value, button}]}]
var _rows: Array = []
var _turn_spot := Vector2.ZERO


func build() -> void:
	stage = Stage.new()
	stage.can_turn = true
	add_child(stage)
	leave = back_button()
	_make_rows()


## Which kinds of penguin can be picked. With only one, that row isn't there.
func set_kinds(kinds: Array) -> void:
	_kinds = kinds
	if is_node_ready():
		_make_rows()
		measure()


func set_look(now: Dictionary) -> void:
	look = now.duplicate()
	_mark(true)


func _make_rows() -> void:
	for row: Dictionary in _rows:
		for entry: Dictionary in row["buttons"]:
			entry["button"].queue_free()
	_rows = []
	if _kinds.size() > 1:
		_add_row("kind", "rail_b", _kinds)
	_add_row("colour", "rail_b" if _kinds.size() < 2 else "rail_a", [0, 1, 2, 3, 4])
	_add_row("head", "rail_a" if _kinds.size() < 2 else "rail_b", HEADS)
	_add_row("body", "rail_b" if _kinds.size() < 2 else "rail_a", BODIES)
	first = _rows[0]["buttons"][0]["button"]
	_mark(true)


func _add_row(part: String, board: String, values: Array) -> void:
	var made: Array = []
	for value: Variant in values:
		var spot := button("", "", _press.bind(part, value))
		spot.paint = _paint.bind(part, value)
		spot.loop_room = -4.0
		made.append({"value": value, "button": spot})
	_rows.append({"part": part, "board": board, "buttons": made, "box": Rect2()})


func _press(part: String, value: Variant) -> void:
	if part in ["head", "body"] and look[part] == value:
		value = ""
	if look[part] == value:
		return
	look[part] = value
	_mark(false)
	changed.emit(look.duplicate())


func _mark(at_once: bool) -> void:
	for row: Dictionary in _rows:
		for entry: Dictionary in row["buttons"]:
			entry["button"].set_picked(look[row["part"]] == entry["value"], at_once)


func _paint(on: UiButton, part: String, value: Variant) -> void:
	var side := minf(on.size.x, on.size.y)
	if part == "kind":
		Kit.face(on, {"kind": value, "colour": look["colour"]}, Vector2(0.0, 4.0 * u), side * 0.56)
	elif part == "colour":
		Kit.fit(on, "coat_%d" % int(value), Rect2(-side * 0.47, -side * 0.47, side * 0.94, side * 0.94))
	else:
		var peg := side * 0.24
		Kit.fit(on, "peg", Rect2(-peg * 0.5, -side * (0.16 if value == "" else 0.48), peg, peg * 1.1))
		if value != "":
			var room := side * (1.16 if value in ["scarf", "goggles"] else 0.98)
			Kit.fit(on, "wear_" + str(value), Rect2(-room * 0.5, -room * 0.46, room, room))


func arrange() -> void:
	var count := _rows.size()
	var tall := 84.0
	var gap := 4.0
	var box: Rect2
	if wide:
		var across := minf(440.0, area.size.x * 0.56)
		tall = minf(96.0, (area.size.y - gap * (count - 1)) / count)
		var all := tall * count + gap * (count - 1)
		box = Rect2(area.end.x - across, area.position.y + (area.size.y - all) * 0.5, across, all)
		place(stage, 0, area.position.y, box.position.x, area.size.y)
		_turn_spot = Vector2(box.position.x - 34.0, area.end.y - 40.0)
	else:
		if whole.y < 720.0:
			tall = 80.0 if count > 3 else 84.0
		elif count < 4:
			tall = 98.0
		var all := tall * count + gap * (count - 1)
		box = Rect2(area.position.x, area.end.y - all, area.size.x, all)
		place(stage, 0, area.position.y + 2.0, whole.x, box.position.y - area.position.y + 4.0)
		_turn_spot = Vector2(area.end.x - 34.0, box.position.y - 44.0)
	place(leave, area.position.x, area.position.y, 72, 60)
	for n in count:
		var row: Dictionary = _rows[n]
		var y := box.position.y + n * (tall + gap)
		row["box"] = Rect2(box.position.x, y, box.size.x, tall)
		var buttons: Array = row["buttons"]
		var pad := 12.0
		var each := (box.size.x - pad * 2.0) / buttons.size()
		for k in buttons.size():
			place(buttons[k]["button"], box.position.x + pad + each * k + maxf(0.0, (each - 96.0) * 0.5), y + 1.0, minf(each, 96.0), tall - 7.0)
	queue_redraw()


func _draw() -> void:
	_draw_wall()
	for row: Dictionary in _rows:
		var box: Rect2 = row["box"]
		Kit.board(self, row["board"], Rect2(box.position * u, box.size * u))
	if not _rows.is_empty():
		var top: Rect2 = _rows[0]["box"]
		Kit.snow_on(self, (top.position.x + top.size.x * 0.28) * u, (top.position.y + 5.0) * u, 170.0 * u, u)
		Kit.snow_on(self, (top.end.x - 62.0) * u, (top.position.y + 5.0) * u, 108.0 * u, u)
	var side := 44.0 * u
	Kit.fit(self, "i_turn", Rect2(_turn_spot * u - Vector2.ONE * side * 0.5, Vector2.ONE * side))


## Upright boards behind everything, each stretched along its grain.
func _draw_wall() -> void:
	var across := 64.0
	var count := int(ceil(whole.x / across))
	for k in count:
		var name := "wall_a" if (k * 7 + k / 2) % 3 != 1 else "wall_b"
		var p: Array = Kit.Atlas.PIECES[name]
		var shade := 0.94 + 0.06 * sin(k * 2.3)
		var step := whole.x / count
		draw_texture_rect_region(Kit.PAGES[p[0]], Rect2(k * step * u, 0.0, step * u + 0.5, size.y),
				Rect2(p[1], p[2], p[3], p[4]), Color(shade, shade, shade))
