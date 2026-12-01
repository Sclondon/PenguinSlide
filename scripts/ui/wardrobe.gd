extends "res://scripts/ui/screen.gd"
## The wardrobe: your penguin outside its hut (drag to turn it), then its kind, its colour,
## and three things for its head and three for its body. Tapping what it's wearing takes it
## off, and tapping another swaps.
##
## set_kinds(["ours", ...]) and set_look({kind, colour, head, body}) say what's there.
## changed(look) gives the whole new look. The caller dresses stage.model to match.
##
## The hut is a picture with its own camera, the same as the stage's, so the penguin stands
## in it whatever the screen's shape. It's only loaded while this screen shows.

const Stage := preload("res://scripts/ui/stage.gd")

const PICTURE := "res://textures/ui/wardrobe_%s.png"

signal changed(look: Dictionary)

const HEADS: Array[String] = ["hat", "goggles", "earmuffs"]
const BODIES: Array[String] = ["scarf", "jumper", "cape"]

var look := {"kind": "ours", "colour": 0, "head": "", "body": ""}
var stage: Stage
var leave: UiButton

var _kinds: Array = ["ours"]
## [{part, boards: String, buttons: [{value, button}]}]
var _rows: Array = []
var _turn_spot := Vector2.ZERO
var _picture: Texture2D
var _picture_name := ""


func build() -> void:
	stage = Stage.new()
	stage.can_turn = true
	stage.cosy = true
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
		_add_row("kind", "row_a", _kinds)
	_add_row("colour", "row_b", [0, 1, 2, 3, 4])
	_add_row("head", "rail_a", HEADS)
	_add_row("body", "rail_b", BODIES)
	first = _rows[0]["buttons"][0]["button"]
	_mark(true)


func _add_row(part: String, board: String, values: Array) -> void:
	var made: Array = []
	for value: Variant in values:
		var spot := button("", "", _press.bind(part, value))
		spot.paint = _paint.bind(part, value)
		spot.loop_room = -3.0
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
		Kit.face(on, {"kind": value, "colour": look["colour"]}, Vector2(0.0, 5.0 * u), side * 0.60)
	elif part == "colour":
		Kit.fit(on, "coat_%d" % int(value), Rect2(-side * 0.6, -side * 0.6, side * 1.2, side * 1.2))
	else:
		Kit.fit(on, "wear_" + str(value), Rect2(-side * 0.5, -side * 0.5, side, side))


func _tall(part: String, clothes: float) -> float:
	return clothes if part in ["head", "body"] else 64.0


func arrange() -> void:
	var gap := 3.0
	var clothes := 96.0 if whole.y < 720.0 else 112.0
	var all := -gap
	for row: Dictionary in _rows:
		all += _tall(row["part"], clothes) + gap
	if wide:
		clothes = minf(122.0, clothes - (all - area.size.y) * 0.5)
		all = -gap
		for row: Dictionary in _rows:
			all += _tall(row["part"], clothes) + gap
	var across := minf(370.0, area.size.x * 0.52) if wide else area.size.x
	var box := Rect2(area.end.x - across, area.end.y - all, across, all)
	# where its feet are, and how many points a metre is there
	var feet: Vector2
	var metre: float
	if wide:
		box.position.y = area.position.y + (area.size.y - all) * 0.5
		feet = Vector2((area.position.x + box.position.x) * 0.5, area.end.y - 10.0)
		metre = minf((feet.y - 3.0) / 2.36, (box.position.x - area.position.x) / 1.6)
		_turn_spot = Vector2(box.position.x - 32.0, area.end.y - 30.0)
	else:
		feet = Vector2(whole.x * 0.5, box.position.y - (34.0 if whole.y < 720.0 else 44.0))
		# clear of a notch, except for the emperor's hat
		metre = minf(minf((feet.y - area.position.y + 4.0) / 2.06, (feet.y - 3.0) / 2.36), whole.x / 2.08)
		_turn_spot = Vector2(area.end.x - 30.0, feet.y - 18.0)
	# always the hut's own frame (STAGE_HALF and STAGE_LOW in tools/build_ui.py)
	place(stage, feet.x - metre, feet.y - metre * 2.42, metre * 2.0, metre * 2.52)
	place(leave, area.position.x, area.position.y, 72, 60)
	var y := box.position.y
	for row: Dictionary in _rows:
		var tall := _tall(row["part"], clothes)
		row["box"] = Rect2(box.position.x, y, box.size.x, tall)
		var buttons: Array = row["buttons"]
		var pad := 14.0
		var each := (box.size.x - pad * 2.0) / buttons.size()
		var room := minf(each, tall * 1.2)
		for k in buttons.size():
			place(buttons[k]["button"], box.position.x + pad + each * k + (each - room) * 0.5, y, room, tall - 3.0)
		y += tall + gap
	_load_picture()
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_inside_tree():
		_load_picture()


func _load_picture() -> void:
	var name_now := ("wide" if wide else "tall") if is_visible_in_tree() else ""
	if name_now != _picture_name:
		_picture_name = name_now
		_picture = load(PICTURE % name_now) if name_now != "" else null


func _draw() -> void:
	if _picture == null or _rows.is_empty():
		return
	var scene: Array = Kit.Atlas.SCENES[_picture_name]
	var metre := stage.metre()
	var corner := stage.ground() + Vector2(scene[0], -scene[1]) * metre
	draw_texture_rect(_picture, Rect2(corner, Vector2(scene[2], scene[3]) * metre), false)
	if wide:
		# a rack for the rails, since there's no wall behind them
		var top: Rect2 = _rows[0]["box"]
		var low: Rect2 = _rows[-1]["box"]
		for x: float in [top.position.x + top.size.x * 0.12, top.position.x + top.size.x * 0.88]:
			var long := (whole.y - top.position.y + 14.0) * u
			draw_set_transform(Vector2(x, top.position.y - 8.0) * u, PI * 0.5)
			Kit.board(self, "shelf", Rect2(0.0, -13.0 * u, long, 26.0 * u))
		draw_set_transform(Vector2.ZERO)
	for row: Dictionary in _rows:
		var box: Rect2 = row["box"]
		Kit.board(self, row["board"], Rect2(box.position * u, box.size * u))
	var side := 44.0 * u
	Kit.fit(self, "i_turn", Rect2(_turn_spot * u - Vector2.ONE * side * 0.5, Vector2.ONE * side))
