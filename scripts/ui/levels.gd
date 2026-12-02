extends Control
## How fast the rivals are, as one to three fish. Tap a fish to pick that many.

const Kit := preload("res://scripts/ui/kit.gd")
const UiButton := preload("res://scripts/ui/button.gd")

signal picked(level: int)

var u := 1.0:
	set(value):
		u = value
		for fish in _fish:
			fish.u = value
var level := 2

var _fish: Array[UiButton] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for n in 3:
		var fish := UiButton.new()
		fish.board = ""
		fish.paint = _paint.bind(n + 1)
		fish.pressed.connect(_pick.bind(n + 1))
		add_child(fish)
		_fish.append(fish)
	resized.connect(_arrange)
	set_level(2)


func set_level(now: int) -> void:
	level = now
	for n in 3:
		_fish[n].set_meta("quiet", true) if n + 1 == level else _fish[n].remove_meta("quiet")
		_fish[n].queue_redraw()


## Only shows it, for people who aren't the host.
func set_fixed(on: bool) -> void:
	for fish in _fish:
		fish.focus_mode = Control.FOCUS_NONE if on else Control.FOCUS_ALL
		fish.mouse_filter = Control.MOUSE_FILTER_IGNORE if on else Control.MOUSE_FILTER_STOP


func _pick(now: int) -> void:
	if now != level:
		set_level(now)
		picked.emit(now)


func _arrange() -> void:
	var each := (size.x - 16.0 * u) / 3.0
	for n in 3:
		_fish[n].position = Vector2(8.0 * u + each * n, 0.0)
		_fish[n].size = Vector2(each, size.y)


const NAMES: Array[String] = ["EASY", "NORMAL", "HARD"]

func _paint(on: UiButton, n: int) -> void:
	var side := minf(on.size.x, on.size.y) * 0.62
	Kit.fit(on, "i_fish", Rect2(-side * 0.5, -side * 0.5 - 8.0 * u, side, side),
			Color.WHITE if n <= level else Color(0.30, 0.42, 0.46, 0.75))


func _draw() -> void:
	Kit.board(self, "row_a", Rect2(Vector2.ZERO, size))
	var tag := NAMES[clampi(level - 1, 0, 2)]
	Kit.write(self, "BOTS: " + tag, Rect2(6.0 * u, size.y * 0.62, size.x - 12.0 * u, size.y * 0.34), 13.0 * u, Kit.PALE, 0, Kit.DARK)
