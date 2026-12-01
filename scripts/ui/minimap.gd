extends Control
## The course map: one thick line with nothing behind it, and everyone's heads on top.
## It's given points and colours and works out nothing about the race.
##
## set_course({
##   "lines": [PackedVector2Array, ...],      lowest first, already cut where they cross
##   "dots": PackedVector2Array,              along the launches
##   "start": {"at": Vector2, "way": Vector2} the lap line, and which way you race
##   "finish": {"at": Vector2, "way": Vector2} on a course without laps, a bar with no arrow
##   "line", "edge", "dot", "mark": Color     optional
## }) in any units. set_racers() uses the same units, so a head is always on its line:
## set_racers([{"at": Vector2, "look": {...}, "me": bool, "rim": Color (optional)}, ...]),
## first place first.

const Kit := preload("res://scripts/ui/kit.gd")

const LINE := 5.0
const EDGE := 2.6
const RIVAL := 12.5
const ME := 19.0

var u := 1.0

## In the middle of its space, instead of at the top right.
var centred := false

var _course := {}
var _racers: Array = []
var _heads: Control
var _k := 1.0
var _move := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heads = Control.new()
	_heads.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heads.set_anchors_preset(Control.PRESET_FULL_RECT)
	_heads.draw.connect(_draw_heads)
	add_child(_heads)
	resized.connect(_fit)


func set_course(data: Dictionary) -> void:
	_course = data
	_racers = []
	_fit()


func set_racers(list: Array) -> void:
	_racers = list
	_heads.queue_redraw()


## Where one of the course's points is on this control.
func spot(at: Vector2) -> Vector2:
	return at * _k + _move


func _fit() -> void:
	if _course.is_empty():
		return
	var box := Rect2()
	var any := false
	for path: PackedVector2Array in _course["lines"] + [_course.get("dots", PackedVector2Array())]:
		for at in path:
			box = box.expand(at) if any else Rect2(at, Vector2.ZERO)
			any = true
	if not any:
		return
	var room := size - Vector2.ONE * ME * 1.25 * u
	_k = minf(room.x / maxf(box.size.x, 0.001), room.y / maxf(box.size.y, 0.001))
	# against the right edge and the top, where it's furthest from the track
	_move = Vector2(size.x - ME * 0.62 * u - box.end.x * _k, ME * 0.62 * u - box.position.y * _k)
	if centred:
		_move = size * 0.5 - box.get_center() * _k
	queue_redraw()
	_heads.queue_redraw()


func _draw() -> void:
	if _course.is_empty():
		return
	var cream: Color = _course.get("line", Kit.PALE)
	var dark: Color = _course.get("edge", Kit.DARK)
	var dot: Color = _course.get("dot", Kit.MUSTARD)
	var mark: Color = _course.get("mark", Kit.CORAL)
	var paths: Array = []
	for path: PackedVector2Array in _course["lines"]:
		var moved := PackedVector2Array()
		for at in path:
			moved.append(spot(at))
		paths.append(moved)
	var list: Array = []
	for path: PackedVector2Array in paths:
		list.append({"path": path, "wide": (LINE + EDGE * 2.0) * u, "color": dark})
	for path: PackedVector2Array in paths:
		list.append({"path": path, "wide": LINE * u, "color": cream})
	for at: Vector2 in _course.get("dots", PackedVector2Array()):
		list.append({"path": PackedVector2Array([spot(at)]), "wide": 7.4 * u, "color": dark})
		list.append({"path": PackedVector2Array([spot(at)]), "wide": 4.0 * u, "color": dot})
	if _course.has("start"):
		var middle := spot(_course["start"]["at"])
		var way: Vector2 = (_course["start"]["way"] as Vector2).normalized()
		var side := way.orthogonal() * 7.0 * u
		var bar := PackedVector2Array([middle - side, middle + side])
		var tip := middle + way * 11.0 * u
		var arrow := PackedVector2Array([tip - way * 5.0 * u + side * 0.8, tip, tip - way * 5.0 * u - side * 0.8])
		for path: PackedVector2Array in [bar, arrow]:
			list.append({"path": path, "wide": 6.6 * u, "color": dark})
		for path: PackedVector2Array in [bar, arrow]:
			list.append({"path": path, "wide": 3.4 * u, "color": mark})
	if _course.has("finish"):
		var middle := spot(_course["finish"]["at"])
		var side := (_course["finish"]["way"] as Vector2).normalized().orthogonal() * 7.0 * u
		var bar := PackedVector2Array([middle - side, middle + side])
		list.append({"path": bar, "wide": 6.6 * u, "color": dark})
		list.append({"path": bar, "wide": 3.4 * u, "color": mark})
	Kit.lines(self, list)


func _draw_heads() -> void:
	if _course.is_empty():
		return
	var plain := size.x < 94.0 * u
	# rivals are smaller where they bunch up, but never so small you lose them
	for k in range(_racers.size() - 1, -1, -1):
		var racer: Dictionary = _racers[k]
		if racer.get("me", false):
			continue
		var at := spot(racer["at"])
		var near := 99.0 * u
		for other: Dictionary in _racers:
			if other != racer:
				near = minf(near, at.distance_to(spot(other["at"])))
		var across := clampf(near * 1.25, RIVAL * 0.78 * u, RIVAL * u)
		Kit.face(_heads, racer["look"], at, across, racer.get("rim", Color.TRANSPARENT), plain)
	for racer: Dictionary in _racers:
		if racer.get("me", false):
			Kit.face(_heads, racer["look"], spot(racer["at"]), ME * u, Color.WHITE)
