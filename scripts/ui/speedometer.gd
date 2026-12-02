extends Control
## A small round dial: a needle, ticks and the speed in km/h, with no words. The needle stops
## at TOP, but the number doesn't. A short coral mark lights at the top while boosting.
## Drawn from the item board and a few lines, so it needs nothing new in the atlas.

const Kit := preload("res://scripts/ui/kit.gd")
## Where the needle stops (km/h), and how far round the dial it goes (from lower left,
## over the top, to lower right).
const TOP := 220.0
const SWEEP := 270.0

var u := 1.0
var boosting := false

var _target := 0.0
var _needle := 0.0
var _shown := -1
var _since := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


## km/h, or below 0 to hide it.
func set_speed(kmh: float, boost: bool) -> void:
	visible = kmh >= 0.0
	if not visible:
		_shown = -1
		set_process(false)
		return
	_target = kmh
	if boost != boosting:
		boosting = boost
		queue_redraw()
	set_process(true)


func _process(delta: float) -> void:
	_since += delta
	var was := _needle
	_needle = lerpf(_needle, clampf(_target, 0.0, TOP), clampf(delta * 9.0, 0.0, 1.0))
	# the number changes at most a few times a second, and not for a flicker of 1
	var now := int(round(_target))
	if _shown < 0 or (now != _shown and (_since > 0.35 or (absi(now - _shown) >= 3 and _since > 0.12))):
		_shown = now
		_since = 0.0
		queue_redraw()
	elif absf(_needle - was) > 0.05:
		queue_redraw()


func _at(kmh: float, middle: Vector2, reach: float) -> Vector2:
	var angle := deg_to_rad(135.0 + SWEEP * clampf(kmh / TOP, 0.0, 1.0))
	return middle + Vector2(cos(angle), sin(angle)) * reach


func _draw() -> void:
	var reach := minf(size.x, size.y) * 0.5
	var middle := size * 0.5
	Kit.fit(self, "item", Rect2(middle - Vector2.ONE * reach, Vector2.ONE * reach * 2.0))
	var hub := middle + Vector2(0.0, -0.04 * reach)
	var list: Array = []
	var k := 0.0
	while k <= TOP + 0.1:
		var big := int(k) % 40 == 0
		list.append({"path": PackedVector2Array([_at(k, hub, reach * (0.50 if big else 0.56)), _at(k, hub, reach * 0.66)]),
				"wide": (3.2 if big else 2.0) * u, "color": Kit.DARK})
		k += 20.0
	if boosting:
		var mark := PackedVector2Array()
		for n in 7:
			mark.append(_at(TOP * (0.42 + 0.16 * n / 6.0), hub, reach * 0.75))
		list.append({"path": mark, "wide": 6.0 * u, "color": Kit.DARK})
		list.append({"path": mark, "wide": 3.6 * u, "color": Kit.CORAL})
	var tip := _at(_needle, hub, reach * 0.62)
	list.append({"path": PackedVector2Array([hub, tip]), "wide": 5.0 * u, "color": Kit.DARK})
	list.append({"path": PackedVector2Array([hub, tip]), "wide": 2.4 * u, "color": Kit.CORAL})
	list.append({"path": PackedVector2Array([hub]), "wide": 9.0 * u, "color": Kit.DARK})
	Kit.lines(self, list)
	if _shown >= 0:
		Kit.number(self, str(_shown), middle + Vector2(0.0, 0.46 * reach), reach * 0.40)
