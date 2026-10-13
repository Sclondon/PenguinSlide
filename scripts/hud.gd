extends CanvasLayer
## The race display, drawn by hand on one Control: place, clock, speed, fish, the minimap,
## the running order, the big centre messages, and (on a touch screen) the touch pad.
##
## Touch: drag anywhere on the left half to steer (pull down to brake); JUMP, BOOST and
## THROW are on the right. The pad appears at the first touch, or with --touch.

const Penguin := preload("res://scripts/penguin.gd")
const Flags := preload("res://scripts/flags.gd")

var main: Node
var race: Node

var _board: Control
var _font: Font
var _flash_text := ""
var _flash_left := 0.0
var _flash_total := 1.0
var _flash_color := Color.WHITE
var _note_text := ""
var _note_left := 0.0
var _note_color := Color.WHITE
var _wrong_way := 0.0
var _outline := PackedVector2Array()
var _outline_box := Rect2()

var touch := false
var _stick_id := -1
var _stick_from := Vector2.ZERO
var _stick_at := Vector2.ZERO
var _held := {}  # touch index -> button name


static func ordinal(place: int) -> String:
	if place % 100 >= 11 and place % 100 <= 13:
		return "%dth" % place
	match place % 10:
		1: return "%dst" % place
		2: return "%dnd" % place
		3: return "%drd" % place
	return "%dth" % place


static func clock_text(seconds: float) -> String:
	if seconds < 0.0:
		return "--:--.--"
	var whole := int(seconds)
	return "%d:%02d.%02d" % [whole / 60, whole % 60, int((seconds - whole) * 100.0)]


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = ThemeDB.fallback_font
	_board = Control.new()
	_board.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.draw.connect(_draw_board)
	add_child(_board)
	touch = Flags.value("touch") == "1"


func set_race(node: Node) -> void:
	race = node
	_flash_left = 0.0
	_note_left = 0.0
	_wrong_way = 0.0
	_stick_id = -1
	_held = {}
	_outline = node.course.outline()
	_outline_box = Rect2(_outline[0], Vector2.ZERO)
	for point: Vector2 in _outline:
		_outline_box = _outline_box.expand(point)


## A big message in the middle of the screen, or (small) a line under the clock.
func flash(text: String, seconds: float, color: Color, small := false) -> void:
	if small:
		_note_text = text
		_note_left = seconds
		_note_color = color
	else:
		_flash_text = text
		_flash_left = seconds
		_flash_total = seconds
		_flash_color = color


func _process(delta: float) -> void:
	_flash_left = maxf(0.0, _flash_left - delta)
	_note_left = maxf(0.0, _note_left - delta)
	if visible and race != null and is_instance_valid(race):
		var mine: Dictionary = race.mine()
		if not mine.is_empty() and race.phase == race.Phase.RACING and not bool(mine["finished"]):
			var node: Node3D = mine["node"]
			var backwards: bool = node.velocity().dot(node.track_forward) < -4.0
			_wrong_way = _wrong_way + delta if backwards else 0.0
		else:
			_wrong_way = 0.0
		_feed_controls()
	_board.queue_redraw()


# ---------------------------------------------------------------- touch

func _pad() -> Dictionary:
	var size := _board.size
	var unit := clampf(minf(size.x, size.y) * 0.12, 60.0, 90.0)
	var right := size.x - unit * 1.35
	var bottom := size.y - unit * 1.5
	return {
		"unit": unit,
		"boost": Vector2(right, bottom),
		"jump": Vector2(right - unit * 2.3, bottom + unit * 0.25),
		"throw": Vector2(right - unit * 0.6, bottom - unit * 2.2),
		"pause": Vector2(size.x - 190.0, 38.0),
		"stick": Vector2(unit * 2.0, size.y - unit * 1.9),
	}


func _button_at(point: Vector2) -> String:
	var pad := _pad()
	var unit: float = pad["unit"]
	if point.distance_to(pad["pause"]) < 34.0:
		return "pause"
	for button: String in ["boost", "jump", "throw"]:
		var reach := unit * (1.25 if button == "boost" else 1.05)
		if point.distance_to(pad[button]) < reach:
			return button
	return ""


func _input(event: InputEvent) -> void:
	if not visible or race == null or main.paused or main.state != "race":
		return
	if event is InputEventScreenTouch:
		touch = true
		var at: Vector2 = event.position
		if event.pressed:
			var button := _button_at(at)
			if button == "pause":
				main.set_paused(true)
			elif button != "":
				_held[event.index] = button
				match button:
					"jump": main.controls.touch_jump = true
					"boost": main.controls.touch_boost = true
					"throw": main.controls.touch_throw = true
			elif at.x < _board.size.x * 0.55 and _stick_id == -1:
				_stick_id = event.index
				_stick_from = at
				_stick_at = at
		else:
			_held.erase(event.index)
			if event.index == _stick_id:
				_stick_id = -1
	elif event is InputEventScreenDrag and event.index == _stick_id:
		_stick_at = event.position


func _feed_controls() -> void:
	var move := Vector2.ZERO
	if _stick_id != -1:
		var reach: float = float(_pad()["unit"]) * 0.95
		var pull := (_stick_at - _stick_from) / reach
		move.x = clampf(pull.x, -1.0, 1.0)
		move.y = clampf((pull.y - 0.5) * 1.6, 0.0, 1.0)
		# the anchor follows a long drag, so reversing never needs the thumb to travel back
		if absf(pull.x) > 1.3:
			_stick_from.x = _stick_at.x - signf(pull.x) * reach * 1.3
	main.controls.touch_move = move


# ---------------------------------------------------------------- drawing

func _text(at: Vector2, text: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var origin := at
	if align == HORIZONTAL_ALIGNMENT_CENTER and width < 0.0:
		var measured := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
		origin.x -= measured.x * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT and width < 0.0:
		origin.x -= _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var mode := HORIZONTAL_ALIGNMENT_LEFT if width < 0.0 else align
	_board.draw_string_outline(_font, origin, text, mode, width, size, maxi(4, size / 5), Color(0.02, 0.06, 0.14, 0.85 * color.a))
	_board.draw_string(_font, origin, text, mode, width, size, color)


func _draw_board() -> void:
	if race == null or not is_instance_valid(race) or not visible:
		return
	var size := _board.size
	var tall := size.y > size.x
	var mine: Dictionary = race.mine()
	var racing: bool = race.phase == race.Phase.RACING
	var top := 14.0

	# place
	if not mine.is_empty():
		var place := ordinal(int(mine["place"]))
		_text(Vector2(18, top + 62), place, 68, Color(1, 0.92, 0.35))
		var wide := _font.get_string_size(place, HORIZONTAL_ALIGNMENT_LEFT, -1, 68).x
		_text(Vector2(26 + wide, top + 62), "/ %d" % race.racers.size(), 26, Color(0.9, 0.95, 1.0))
	else:
		_text(Vector2(18, top + 40), "WATCHING", 30, Color(0.9, 0.95, 1.0))

	# clock and speed
	var shown: float = race.clock if racing or race.phase == race.Phase.OVER else 0.0
	if not mine.is_empty() and bool(mine["finished"]):
		shown = float(mine["time"])
	_text(Vector2(size.x * 0.5, top + 40), clock_text(shown), 40, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var line := top + 72.0
	if not mine.is_empty():
		var speed: float = (mine["node"] as Node3D).get_speed() * 3.6
		_text(Vector2(size.x * 0.5, line), "%d km/h" % int(speed), 24, Color(0.75, 0.9, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
		line += 30.0
	var closing: float = race.closing_in()
	if closing >= 0.0 and (mine.is_empty() or not bool(mine["finished"])):
		_text(Vector2(size.x * 0.5, line), "Race ends in %d" % int(ceil(closing)), 24, Color(1.0, 0.6, 0.4), HORIZONTAL_ALIGNMENT_CENTER)
		line += 30.0
	if main.net.reconnecting:
		_text(Vector2(size.x * 0.5, line), "Reconnecting...", 24, Color(1.0, 0.6, 0.4), HORIZONTAL_ALIGNMENT_CENTER)
		line += 30.0
	if _note_left > 0.0:
		var fade := clampf(_note_left * 3.0, 0.0, 1.0)
		_text(Vector2(size.x * 0.5, line + 4.0), _note_text, 28, Color(_note_color, fade), HORIZONTAL_ALIGNMENT_CENTER)

	_draw_minimap(Rect2(size.x - 158.0, 12.0, 146.0, 146.0))
	_draw_order(Vector2(18, top + 96.0), 8 if not tall else 5, mine)
	if not mine.is_empty():
		_draw_fish(Vector2(size.x * 0.5, size.y - (150.0 if tall and touch else 44.0)), int((mine["node"] as Node3D).fish))

	if _flash_left > 0.0:
		var age := _flash_total - _flash_left
		var pop := 1.0 + maxf(0.0, 0.25 - age) * 2.0
		var fade := clampf(_flash_left * 3.0, 0.0, 1.0)
		var big := int((120.0 if _flash_text.length() <= 3 else 64.0) * pop * (0.8 if tall else 1.0))
		_text(Vector2(size.x * 0.5, size.y * 0.36), _flash_text, big, Color(_flash_color, fade), HORIZONTAL_ALIGNMENT_CENTER)
	if _wrong_way > 0.8 and int(_wrong_way * 3.0) % 2 == 0:
		_text(Vector2(size.x * 0.5, size.y * 0.5), "WRONG WAY", 52, Color(1.0, 0.3, 0.25), HORIZONTAL_ALIGNMENT_CENTER)
	if race.phase == race.Phase.GRID and main.online:
		_text(Vector2(size.x * 0.5, size.y * 0.36), "Waiting for everyone...", 34, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)

	if touch and not main.paused:
		_draw_pad(not mine.is_empty() and int((mine["node"] as Node3D).fish) > 0)
	elif not mine.is_empty() and race.phase <= race.Phase.COUNTDOWN and not tall:
		_text(Vector2(size.x * 0.5, size.y - 86.0), "A/D steer   S brake   SPACE jump   SHIFT boost   E throw   (each costs a fish)", 20, Color(0.9, 0.95, 1.0, 0.9), HORIZONTAL_ALIGNMENT_CENTER)


func _draw_minimap(box: Rect2) -> void:
	if _outline.size() < 2:
		return
	_board.draw_rect(box, Color(0.03, 0.1, 0.2, 0.7), true)
	var span := maxf(_outline_box.size.x, _outline_box.size.y)
	var scale := (box.size.x - 20.0) / maxf(span, 1.0)
	var centre := box.position + box.size * 0.5
	var middle := _outline_box.position + _outline_box.size * 0.5
	var points := PackedVector2Array()
	for point: Vector2 in _outline:
		points.append(centre + (point - middle) * scale)
	_board.draw_polyline(points, Color(0.8, 0.92, 1.0, 0.95), 3.0, true)
	_board.draw_circle(points[points.size() - 1], 4.0, Color(1, 0.3, 0.3))
	var order: Array = race.racers.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) != race.my_id and int(b["id"]) == race.my_id)
	for r: Dictionary in order:
		var position: Vector3 = (r["node"] as Node3D).global_position
		var dot := centre + (Vector2(position.x, position.z) - middle) * scale
		var color: Color = Penguin.SKINS.get(str(r["skin"]), Color.WHITE)
		if int(r["id"]) == race.my_id:
			_board.draw_circle(dot, 7.0, Color.WHITE)
			_board.draw_circle(dot, 5.0, color)
		else:
			_board.draw_circle(dot, 4.5, Color(0, 0, 0, 0.6))
			_board.draw_circle(dot, 3.5, color)


func _draw_order(at: Vector2, rows: int, mine: Dictionary) -> void:
	var order: Array = race.standings()
	var my_place := int(mine.get("place", 1))
	# on a short list, slide the window so the player's own row is always in it
	var first := clampi(my_place - rows + 1, 0, maxi(0, order.size() - rows))
	for i in range(first, mini(order.size(), first + rows)):
		var r: Dictionary = order[i]
		var y := at.y + float(i - first) * 25.0
		var is_me: bool = int(r["id"]) == race.my_id
		var color: Color = Penguin.SKINS.get(str(r["skin"]), Color.WHITE)
		_board.draw_circle(Vector2(at.x + 8.0, y - 7.0), 7.0, Color(0, 0, 0, 0.6))
		_board.draw_circle(Vector2(at.x + 8.0, y - 7.0), 5.5, color)
		var label := "%d  %s" % [i + 1, str(r["name"])]
		if bool(r["finished"]):
			label += "  " + clock_text(float(r["time"]))
		_text(Vector2(at.x + 22.0, y), label, 19, Color(1, 0.95, 0.5) if is_me else Color(0.92, 0.96, 1.0, 0.92))


func _fish_shape(centre: Vector2, size: float, color: Color) -> void:
	var body := PackedVector2Array()
	for k in 14:
		var a := TAU * float(k) / 14.0
		body.append(centre + Vector2(cos(a) * size, sin(a) * size * 0.55))
	_board.draw_colored_polygon(body, color)
	_board.draw_colored_polygon(PackedVector2Array([
		centre + Vector2(size * 0.8, 0), centre + Vector2(size * 1.5, -size * 0.55), centre + Vector2(size * 1.5, size * 0.55)]), color)


func _draw_fish(at: Vector2, count: int) -> void:
	for k in Penguin.MAX_FISH:
		var centre := at + Vector2((float(k) - 1.0) * 62.0, 0.0)
		_fish_shape(centre, 23.0, Color(0.02, 0.08, 0.18, 0.55))
		if k < count:
			_fish_shape(centre, 19.0, Color(0.42, 0.85, 1.0))
			_board.draw_circle(centre - Vector2(9.0, 3.0), 2.5, Color(0.03, 0.05, 0.1))


func _draw_pad(has_fish: bool) -> void:
	var pad := _pad()
	var unit: float = pad["unit"]
	var ink := Color(1, 1, 1, 0.85)
	for button: String in ["boost", "jump", "throw"]:
		var centre: Vector2 = pad[button]
		var radius := unit * (1.0 if button == "boost" else 0.82)
		var live := button == "jump" or has_fish
		var fill := Color(1.0, 0.55, 0.1, 0.5) if button == "boost" else (Color(0.3, 0.7, 1.0, 0.45) if button == "jump" else Color(0.95, 0.97, 1.0, 0.45))
		if not live:
			fill.a = 0.16
		if _held.values().has(button):
			fill = fill.lightened(0.35)
		_board.draw_circle(centre, radius, fill)
		_board.draw_arc(centre, radius, 0.0, TAU, 40, Color(ink, 0.9 if live else 0.3), 3.0, true)
		_text(centre + Vector2(0, 8), button.to_upper(), int(unit * 0.3), Color(ink, 1.0 if live else 0.4), HORIZONTAL_ALIGNMENT_CENTER)
	var stick: Vector2 = pad["stick"] if _stick_id == -1 else _stick_from
	var knob := stick
	if _stick_id != -1:
		knob = stick + (_stick_at - _stick_from).limit_length(unit * 0.95)
	_board.draw_arc(stick, unit * 1.05, 0.0, TAU, 40, Color(ink, 0.5), 3.0, true)
	_board.draw_circle(knob, unit * 0.5, Color(1, 1, 1, 0.32))
	if _stick_id == -1:
		_text(stick + Vector2(0, 8), "STEER", int(unit * 0.26), Color(ink, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
	var pause: Vector2 = pad["pause"]
	_board.draw_circle(pause, 22.0, Color(0.03, 0.1, 0.2, 0.5))
	_board.draw_rect(Rect2(pause + Vector2(-8, -9), Vector2(5, 18)), ink)
	_board.draw_rect(Rect2(pause + Vector2(3, -9), Vector2(5, 18)), ink)
