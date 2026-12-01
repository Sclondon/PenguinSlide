extends CanvasLayer
## The race display: place, how far down the course we are, pause, and the controls. Plain
## placeholder drawing on one Control. Where the controls are, and the fingers on them, is
## scripts/touch_pad.gd, so this look can be swapped without touching how it plays.

const TouchPad := preload("res://scripts/touch_pad.gd")
const Flags := preload("res://scripts/flags.gd")
const Items := preload("res://scripts/items.gd")

const INK := Color(1, 1, 1, 0.95)
const SHADE := Color(0.02, 0.14, 0.2, 0.5)
const WARM := Color(1.0, 0.78, 0.36)
## The button shows the wave from this far before the first hill (metres).
const WAVE_SIGN := 14.0

var main: Node
var race: Node
var pad: Node
## A real finger has touched the screen.
var touch := false

var _board: Control
var _font: Font
var _flash_text := ""
var _flash_left := 0.0
var _flash_total := 1.0
var _flash_color := Color.WHITE
var _streaks := 0.0
## Whether the big button glows softly when it's a good time to hold it on the hills.
@export var wave_pulse := true
var _glow := 0.0
var _glow_on := false
var _glow_kept := 0.0
## The glow stays on, or off, for at least this long: at 0.2 s it can't pulse 3 times in a
## second, whatever the timing.
@export var wave_pulse_hold := 0.2
var _clock := 0.0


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
	pad = TouchPad.new()
	pad.main = main
	pad.hud = self
	add_child(pad)
	_board.resized.connect(pad.clear)
	touch = Flags.value("touch") == "1"


func screen_size() -> Vector2:
	return _board.size


func set_race(node: Node) -> void:
	race = node
	_flash_left = 0.0
	_streaks = 0.0
	pad.clear()


## A big message in the middle of the screen.
func flash(text: String, seconds: float, color: Color) -> void:
	_flash_text = text
	_flash_left = seconds
	_flash_total = seconds
	_flash_color = color


func _process(delta: float) -> void:
	if not visible:
		return
	_flash_left = maxf(0.0, _flash_left - delta)
	_clock += delta
	var surge := 0.0
	if race != null and is_instance_valid(race) and not race.mine().is_empty():
		surge = race.mine()["node"].surge
	var good := 0.0
	if race != null and is_instance_valid(race) and not race.mine().is_empty():
		good = 1.0 if race.hold_now(race.mine()["node"]) else 0.0
	_glow_kept += delta
	if (good > 0.5) != _glow_on and _glow_kept >= wave_pulse_hold:
		_glow_on = not _glow_on
		_glow_kept = 0.0
	_glow = lerpf(_glow, 1.0 if _glow_on else 0.0, clampf(delta * 7.0, 0.0, 1.0))
	_streaks = lerpf(_streaks, surge, clampf(delta * 8.0, 0.0, 1.0))
	_board.queue_redraw()


# ---------------------------------------------------------------- drawing

func _text(at: Vector2, text: String, size: int, color: Color, centred := false) -> void:
	var origin := at
	if centred:
		origin.x -= _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x * 0.5
	_board.draw_string_outline(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(4, size / 6), Color(0.02, 0.1, 0.16, 0.8 * color.a))
	_board.draw_string(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _draw_board() -> void:
	if race == null or not is_instance_valid(race) or not visible:
		return
	var size := _board.size
	var mine: Dictionary = race.mine()
	if _streaks > 0.05:
		_draw_streaks(size)
	if not mine.is_empty():
		_text(Vector2(22, 78), ordinal(int(mine["place"])), 70, INK)
		_draw_progress(size, mine)

	if _flash_left > 0.0:
		var age := _flash_total - _flash_left
		var pop := 1.0 + maxf(0.0, 0.25 - age) * 2.0
		_text(Vector2(size.x * 0.5, size.y * 0.34), _flash_text, int(170.0 * pop), Color(_flash_color, clampf(_flash_left * 3.0, 0.0, 1.0)), true)
	if main.net.reconnecting:
		_text(Vector2(size.x * 0.5, 130.0), "Reconnecting", 26, WARM, true)
	elif race.phase == race.Phase.GRID and main.online:
		_text(Vector2(size.x * 0.5, 130.0), "Waiting", 26, WARM, true)
	if not main.paused:
		_draw_pad(mine)


## How far down the course we are: a line, a bead and the finish.
func _draw_progress(size: Vector2, mine: Dictionary) -> void:
	var done := clampf(float(mine["progress"]) / race.map.data.laps, 0.0, 1.0)
	if race.map.data.laps > 1 and race.map.data.laps < 100:
		_text(Vector2(size.x * 0.5, 96.0), "%d/%d" % [clampi(mine["at"].lap, 1, race.map.data.laps), race.map.data.laps], 30, INK, true)
	var from := Vector2(size.x * 0.5 - minf(size.x * 0.17, 130.0), 50.0)
	var to := Vector2(size.x - from.x, 50.0)
	_board.draw_line(from, to, SHADE, 12.0, true)
	_board.draw_line(from, from.lerp(to, done), WARM, 6.0, true)
	_board.draw_line(to + Vector2(0, 10), to - Vector2(0, 18), INK, 3.0, true)
	_board.draw_colored_polygon(PackedVector2Array([to - Vector2(0, 18), to + Vector2(15, -12), to - Vector2(0, 6)]), INK)
	_board.draw_circle(from.lerp(to, done), 10.0, INK)


## Faint lines rushing out from the middle while we are gaining speed.
func _draw_streaks(size: Vector2) -> void:
	var centre := size * Vector2(0.5, 0.45)
	var reach := size.length() * 0.5
	for k in 18:
		var angle := TAU * (float(k) + 0.3 * sin(float(k) * 7.0)) / 18.0
		var t := fposmod(_clock * 2.2 + float(k) * 0.37, 1.0)
		var out := Vector2.from_angle(angle)
		var start := centre + out * reach * (0.6 + 0.4 * t)
		_board.draw_line(start, start + out * reach * 0.12, Color(1, 1, 1, 0.35 * _streaks * (1.0 - t)), 3.0, true)


func _draw_pad(mine: Dictionary) -> void:
	var at: Dictionary = pad.layout(_board.size)
	var unit: float = at["unit"]

	var pause: Vector2 = at["pause"]
	_board.draw_circle(pause, float(at["pause_r"]) * 0.8, SHADE)
	_board.draw_rect(Rect2(pause + Vector2(-10, -11), Vector2(7, 22)), INK)
	_board.draw_rect(Rect2(pause + Vector2(3, -11), Vector2(7, 22)), INK)
	if mine.is_empty():
		return

	# the stick: a ring and a knob, arrows for steering and the brake (and, on foot, ahead)
	var steering: bool = pad.steer_id != -1
	var base: Vector2 = pad.steer_from if steering else at["steer"]
	var reach: float = unit * pad.steer_reach
	_board.draw_circle(base, reach * 1.1, SHADE)
	var ways: Array = [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]
	if mine["node"].on_foot:
		ways.append(Vector2.UP)
	for way: Vector2 in ways:
		_chevron(base + way * reach * 1.0, way, unit * 0.2, Color(INK, 0.8))
	var knob := base
	if steering:
		knob += (pad.steer_at - pad.steer_from).limit_length(reach)
	_board.draw_circle(knob, unit * 0.36, Color(INK, 0.9 if steering else 0.55))

	# the big button shows what it does next
	var node: Node3D = mine["node"]
	var centre: Vector2 = at["action"]
	var radius: float = at["action_r"]
	var held: bool = node.tucked or node.rev > 0.0 or pad.action_id != -1
	_board.draw_circle(centre, radius, Color(WARM, 0.85) if held else SHADE)
	_board.draw_arc(centre, radius, 0.0, TAU, 48, INK, 4.0, true)
	if node.waving or (not node.on_foot and not node.course.waves_at(node.track_s + WAVE_SIGN).is_empty()):
		if wave_pulse and not held:
			_board.draw_circle(centre, radius, Color(WARM, 0.45 * _glow))
		_wave_symbol(centre, radius * 0.6)
	elif not node.grounded and not node.tucked:
		_flip_symbol(centre, radius * 0.5)
	elif node.tucked or (node.on_foot and not (held and node.get_speed() > node.dive_min_speed)):
		_chevron(centre - Vector2(0, radius * 0.16), Vector2.UP, radius * 0.4, INK)
		_board.draw_line(centre - Vector2(0, radius * 0.16), centre + Vector2(0, radius * 0.45), INK, 7.0, true)
	else:
		for k in 2:
			_chevron(centre + Vector2(0, radius * (0.36 * k)), Vector2.DOWN, radius * 0.36, INK)

	if pad.holding() != "":
		_draw_item(at["item"], float(at["item_r"]), node)


## What is held, a dot for each use left, and while it can't be used yet, a dimmed picture
## with a ring that fills up.
func _draw_item(middle: Vector2, radius: float, node: Node3D) -> void:
	_board.draw_circle(middle, radius, SHADE)
	var wait: float = race.items.shrink_wait() if node.item == "shrimp" else 0.0
	var fade := 0.35 if wait > 0.0 else 1.0
	var icon := Items.icon(node.item)
	if icon != null:
		_board.draw_texture_rect(icon, Rect2(middle - Vector2.ONE * radius * 0.85, Vector2.ONE * radius * 1.7), false, Color(1, 1, 1, fade))
	if wait > 0.0:
		_board.draw_arc(middle, radius, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - wait / race.items.shrink_gap), 36, WARM, 5.0, true)
	else:
		_board.draw_arc(middle, radius, 0.0, TAU, 36, INK, 3.0, true)
	if node.uses > 1:
		for k in node.uses:
			_board.draw_circle(middle + Vector2((k - (node.uses - 1) * 0.5) * radius * 0.42, radius * 1.02), radius * 0.15, WARM)


## A chevron with its point at `tip`, pointing along `dir`.
func _chevron(tip: Vector2, dir: Vector2, size: float, color: Color) -> void:
	var side := dir.orthogonal() * size
	_board.draw_polyline(PackedVector2Array([tip - dir * size + side, tip, tip - dir * size - side]), color, maxf(4.0, size * 0.22), true)


func _wave_symbol(centre: Vector2, reach: float) -> void:
	for row in 2:
		var points := PackedVector2Array()
		for k in 25:
			var x := lerpf(-1.0, 1.0, k / 24.0)
			points.append(centre + Vector2(x * reach, (row - 0.5) * reach * 0.7 - sin(x * TAU) * reach * 0.2))
		_board.draw_polyline(points, INK, 6.0, true)


func _flip_symbol(centre: Vector2, radius: float) -> void:
	_board.draw_arc(centre, radius, -0.3, TAU - 1.3, 32, INK, 7.0, true)
	var tip := centre + Vector2.from_angle(TAU - 1.3) * radius
	_chevron(tip + Vector2(8, 2), Vector2.from_angle(TAU - 1.3 + PI * 0.5), radius * 0.4, INK)
