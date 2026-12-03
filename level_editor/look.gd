extends RefCounted
## The level editor's look: the game's palette (scripts/ui/kit.gd) and Fredoka, on dark carved
## wood, and every symbol it draws. Symbols are cream strokes with a dark outline, like the
## game's own painted ones (Kit's atlas), which it uses where one fits.

const Kit := preload("res://scripts/ui/kit.gd")

const WOOD := Color("2b1a12")
const WOOD_2 := Color("3a2418")
const WOOD_3 := Color("4d3122")
const GRAIN := Color("5e3d2a")
const INK := Color("1a0f0a")
const CREAM := Kit.PALE
const DIM := Color("b9a58e")
const CORAL := Kit.CORAL
const MUSTARD := Kit.MUSTARD
const TEAL := Color("3aa6a0")
const DEEP := Kit.DEEP
## Joint, point and handle colours in the view.
const H_MOVE := Color("ffd166")
const H_HEIGHT := Color("6ee7d8")
const H_TURN := Color("ff8a65")
const H_WIDTH := Color("f48fb1")
const H_POINT := Color("fff6df")


static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = Kit.font()
	t.default_font_size = 15
	for type: String in ["Label", "Button", "LineEdit", "CheckBox", "OptionButton", "ItemList", "TooltipLabel", "PopupMenu", "Tree"]:
		t.set_color("font_color", type, CREAM)
	t.set_color("font_color", "TooltipLabel", CREAM)
	t.set_font_size("font_size", "TooltipLabel", 14)
	t.set_stylebox("panel", "TooltipPanel", box(INK, 8, GRAIN, 1, 8))
	t.set_stylebox("panel", "Panel", box(WOOD, 0))
	t.set_stylebox("panel", "PanelContainer", box(WOOD, 0))
	t.set_stylebox("panel", "PopupPanel", box(WOOD_2, 12, GRAIN, 2, 10))
	t.set_stylebox("panel", "PopupMenu", box(WOOD_2, 10, GRAIN, 2, 6))
	t.set_stylebox("normal", "LineEdit", box(INK, 6, WOOD_3, 1, 6))
	t.set_stylebox("focus", "LineEdit", box(Color.TRANSPARENT, 6, MUSTARD, 2, 6))
	t.set_stylebox("read_only", "LineEdit", box(WOOD, 6, WOOD_3, 1, 6))
	t.set_color("font_color", "LineEdit", CREAM)
	t.set_color("caret_color", "LineEdit", MUSTARD)
	t.set_color("selection_color", "LineEdit", Color(MUSTARD, 0.4))
	t.set_color("font_placeholder_color", "LineEdit", DIM)
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		t.set_stylebox(state, "Button", StyleBoxEmpty.new())
	t.set_stylebox("slider", "HSlider", box(INK, 4, WOOD_3, 1, 0, 3))
	var fill := box(TEAL, 4, Color.TRANSPARENT, 0, 0, 3)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", box(TEAL.lightened(0.2), 4, Color.TRANSPARENT, 0, 0, 3))
	t.set_icon("grabber", "HSlider", knob(16, CREAM))
	t.set_icon("grabber_highlight", "HSlider", knob(16, MUSTARD))
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_stylebox("scroll", "VScrollBar", box(Color(INK, 0.5), 4))
	t.set_stylebox("grabber", "VScrollBar", box(WOOD_3, 4))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(GRAIN, 4))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(MUSTARD, 4))
	t.set_stylebox("separator", "HSeparator", box(WOOD_3, 1, Color.TRANSPARENT, 0, 0, 1))
	return t


static func box(fill: Color, radius := 8, border := Color.TRANSPARENT, border_w := 0, pad := 0, tall := -1) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = fill
	b.set_corner_radius_all(radius)
	b.border_color = border
	b.set_border_width_all(border_w)
	b.set_content_margin_all(pad)
	if tall >= 0:
		b.content_margin_top = tall
		b.content_margin_bottom = tall
	b.anti_aliasing = true
	return b


static func knob(size: int, color: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var r := size / 2.0
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - d, 0.0, 1.0)
			var col := INK if d > r - 2.5 else color
			img.set_pixel(x, y, Color(col, a))
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- symbols

## Draws symbol `name` in `box`. Unknown names draw nothing.
static func symbol(on: CanvasItem, name: String, box: Rect2, color := CREAM) -> void:
	var atlas := {"play": "i_play", "track": "i_track", "close": "i_cross", "ok": "i_tick", "flag": "i_flag", "jump": "i_jump"}
	if atlas.has(name):
		Kit.fit(on, atlas[name], box.grow(-box.size.x * 0.04), color if color != CREAM else Color.WHITE)
		return
	var s := minf(box.size.x, box.size.y)
	var o := box.get_center() - Vector2(s, s) * 0.5
	var k := s / 24.0
	var P := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * k
	var w := 2.6 * k
	var lines: Array = []   # [points, closed]
	var dots: Array = []    # [centre, radius, filled]
	match name:
		"save":
			lines.append([[P.call(12, 3), P.call(12, 14)], false])
			lines.append([[P.call(7, 10), P.call(12, 15), P.call(17, 10)], false])
			lines.append([[P.call(4, 15), P.call(4, 20), P.call(20, 20), P.call(20, 15)], false])
		"undo", "redo":
			var pts: Array = []
			for i in 13:
				var a := lerpf(PI * 1.05, PI * 2.1, i / 12.0)
				pts.append(P.call(13 + cos(a) * 7.5, 14 + sin(a) * 7.5))
			lines.append([pts, false])
			var tip: Vector2 = pts[0]
			lines.append([[tip + Vector2(-1, -6) * k, tip, tip + Vector2(5, -2) * k], false])
			if name == "redo":
				for l: Array in lines:
					var mirrored: Array = []
					for v: Vector2 in l[0]:
						mirrored.append(Vector2(box.get_center().x * 2.0 - v.x, v.y))
					l[0] = mirrored
		"frame":
			for c: Array in [[3, 8, 3, 3, 8, 3], [16, 3, 21, 3, 21, 8], [21, 16, 21, 21, 16, 21], [8, 21, 3, 21, 3, 16]]:
				lines.append([[P.call(c[0], c[1]), P.call(c[2], c[3]), P.call(c[4], c[5])], false])
			dots.append([P.call(12, 12), 2.4 * k, true])
		"top":
			lines.append([[P.call(4, 9), P.call(12, 4), P.call(20, 9), P.call(12, 14)], true])
			lines.append([[P.call(4, 14), P.call(12, 19), P.call(20, 14)], false])
		"lines":
			lines.append([[P.call(3, 19), P.call(8, 9), P.call(14, 15), P.call(21, 5)], false])
			dots.append([P.call(8, 9), 2.2 * k, true])
			dots.append([P.call(14, 15), 2.2 * k, true])
		"scenery":
			lines.append([[P.call(12, 3), P.call(6, 13), P.call(9, 13), P.call(5, 19), P.call(19, 19), P.call(15, 13), P.call(18, 13)], true])
		"extend":
			lines.append([[P.call(3, 12), P.call(13, 12)], false])
			lines.append([[P.call(17, 7), P.call(17, 17)], false])
			lines.append([[P.call(12, 12), P.call(22, 12)], false])
			dots.append([P.call(3, 12), 2.0 * k, true])
		"cut":
			dots.append([P.call(7, 17), 3.4 * k, false])
			dots.append([P.call(17, 17), 3.4 * k, false])
			lines.append([[P.call(9, 14), P.call(17, 3)], false])
			lines.append([[P.call(15, 14), P.call(7, 3)], false])
		"join":
			lines.append([[P.call(3, 12), P.call(10, 12)], false])
			lines.append([[P.call(14, 12), P.call(21, 12)], false])
			lines.append([[P.call(9, 6), P.call(12, 9), P.call(15, 6)], false])
			lines.append([[P.call(9, 18), P.call(12, 15), P.call(15, 18)], false])
		"split":
			lines.append([[P.call(12, 21), P.call(12, 13), P.call(5, 4)], false])
			lines.append([[P.call(12, 13), P.call(19, 4)], false])
		"unsplit":
			lines.append([[P.call(5, 21), P.call(12, 12), P.call(12, 3)], false])
			lines.append([[P.call(19, 21), P.call(12, 12)], false])
		"loop":
			var pts: Array = []
			for i in 15:
				var a := lerpf(PI, PI * 2.0, i / 14.0)
				pts.append(P.call(12 + cos(a) * 8, 17 + sin(a) * 11))
			lines.append([pts, false])
			lines.append([[P.call(17, 9), P.call(20, 17), P.call(23, 12)], false])
			dots.append([P.call(4, 17), 2.0 * k, true])
		"delete":
			lines.append([[P.call(5, 7), P.call(19, 7)], false])
			lines.append([[P.call(7, 7), P.call(8, 21), P.call(16, 21), P.call(17, 7)], false])
			lines.append([[P.call(10, 7), P.call(10, 4), P.call(14, 4), P.call(14, 7)], false])
		"plus":
			lines.append([[P.call(12, 4), P.call(12, 20)], false])
			lines.append([[P.call(4, 12), P.call(20, 12)], false])
		"minus":
			lines.append([[P.call(4, 12), P.call(20, 12)], false])
		"copy":
			lines.append([[P.call(8, 8), P.call(20, 8), P.call(20, 20), P.call(8, 20)], true])
			lines.append([[P.call(4, 15), P.call(4, 4), P.call(15, 4)], false])
		"new":
			lines.append([[P.call(5, 3), P.call(14, 3), P.call(19, 8), P.call(19, 21), P.call(5, 21)], true])
			lines.append([[P.call(12, 10), P.call(12, 18)], false])
			lines.append([[P.call(8, 14), P.call(16, 14)], false])
		"point":
			dots.append([P.call(12, 12), 5.0 * k, false])
			dots.append([P.call(12, 12), 1.8 * k, true])
		"settings":
			dots.append([P.call(12, 12), 4.0 * k, false])
			for i in 8:
				var a := i * TAU / 8.0
				lines.append([[P.call(12 + cos(a) * 7, 12 + sin(a) * 7), P.call(12 + cos(a) * 10, 12 + sin(a) * 10)], false])
		"warn":
			lines.append([[P.call(12, 3), P.call(22, 20), P.call(2, 20)], true])
			lines.append([[P.call(12, 9), P.call(12, 14)], false])
			dots.append([P.call(12, 17.5), 1.4 * k, true])
		# cross-sections, looking along the track
		"trough":
			lines.append([_curve(P, 3, 21, 6, 18, 2.6), false])
		"halfpipe":
			lines.append([_curve(P, 3, 21, 3, 19, 2.0), false])
		"flat":
			lines.append([[P.call(3, 16), P.call(21, 16)], false])
		"bank":
			lines.append([[P.call(3, 7), P.call(9, 15), P.call(21, 17)], false])
		"ridge":
			lines.append([[P.call(3, 17), P.call(12, 11), P.call(21, 17)], false])
		"sheet":
			lines.append([_curve(P, 3, 21, 12, 17, 2.0), false])
		"tunnel":
			lines.append([_curve(P, 3, 21, 8, 19, 2.4), false])
			var arch: Array = []
			for i in 11:
				var a := lerpf(PI, TAU, i / 10.0)
				arch.append(P.call(12 + cos(a) * 9, 10 + sin(a) * 6))
			lines.append([arch, false])
		"bridge":
			lines.append([[P.call(3, 9), P.call(21, 9)], false])
			lines.append([[P.call(7, 9), P.call(7, 21)], false])
			lines.append([[P.call(17, 9), P.call(17, 21)], false])
		# edges
		"wall":
			lines.append([[P.call(4, 18), P.call(14, 18), P.call(18, 6)], false])
		"soft":
			lines.append([[P.call(4, 18), P.call(13, 18)], false])
			for x: float in [15.0, 18.0, 21.0]:
				dots.append([P.call(x, 16), 1.3 * k, true])
		"rail":
			lines.append([[P.call(4, 18), P.call(18, 18)], false])
			lines.append([[P.call(16, 18), P.call(16, 8)], false])
			lines.append([[P.call(11, 9), P.call(21, 9)], false])
		"drop":
			lines.append([[P.call(4, 9), P.call(14, 9), P.call(14, 21)], false])
		# set pieces
		"auto":
			for i in 4:
				var a := i * TAU / 4.0
				lines.append([[P.call(12 + cos(a) * 3, 12 + sin(a) * 3), P.call(12 + cos(a) * 9, 12 + sin(a) * 9)], false])
		"none":
			dots.append([P.call(12, 12), 8.0 * k, false])
			lines.append([[P.call(6.5, 17.5), P.call(17.5, 6.5)], false])
		"sp_loop":
			dots.append([P.call(12, 11), 7.0 * k, false])
			lines.append([[P.call(2, 20), P.call(22, 20)], false])
		"sp_shortcut":
			lines.append([[P.call(2, 20), P.call(22, 20)], false])
			lines.append([[P.call(4, 12), P.call(20, 12)], false])
			lines.append([[P.call(7, 12), P.call(7, 20)], false])
			lines.append([[P.call(17, 12), P.call(17, 20)], false])
		"sp_ramp":
			lines.append([[P.call(2, 20), P.call(16, 20), P.call(20, 10)], false])
			lines.append([[P.call(9, 20), P.call(16, 14)], false])
		"sp_rail_left", "sp_rail_right":
			var x0 := 4.0 if name == "sp_rail_left" else 10.0
			lines.append([[P.call(x0, 10), P.call(x0 + 10, 10)], false])
			lines.append([[P.call(x0 + 2, 10), P.call(x0 + 2, 20)], false])
			lines.append([[P.call(x0 + 8, 10), P.call(x0 + 8, 20)], false])
			lines.append([[P.call(2, 20), P.call(22, 20)], false])
		"sp_belt":
			for y: float in [8.0, 14.0, 20.0]:
				lines.append([[P.call(3, y), P.call(7, y - 3), P.call(11, y), P.call(15, y - 3), P.call(19, y)], false])
		"sp_ring":
			dots.append([P.call(12, 12), 8.0 * k, false])
			dots.append([P.call(12, 12), 4.0 * k, false])
		"items":
			dots.append([P.call(8, 14), 4.0 * k, false])
			dots.append([P.call(16, 10), 3.0 * k, false])
		"waves":
			lines.append([[P.call(2, 16), P.call(6, 9), P.call(10, 16), P.call(14, 9), P.call(18, 16), P.call(22, 9)], false])
		"roof":
			lines.append([[P.call(3, 20), P.call(3, 9), P.call(12, 4), P.call(21, 9), P.call(21, 20)], false])
		"posts":
			lines.append([[P.call(3, 8), P.call(21, 8)], false])
			for x: float in [6.0, 12.0, 18.0]:
				lines.append([[P.call(x, 8), P.call(x, 21)], false])
		"lap":
			for i in 3:
				for j in 2:
					if (i + j) % 2 == 0:
						on.draw_rect(Rect2(P.call(4 + i * 5.3, 7 + j * 5), Vector2(5.3, 5) * k), color)
			lines.append([[P.call(4, 7), P.call(20, 7), P.call(20, 17), P.call(4, 17)], true])
	for l: Array in lines:
		var pts := PackedVector2Array(l[0])
		if l[1]:
			pts.append(pts[0])
		on.draw_polyline(pts, INK, w + 2.6 * k, true)
	for d: Array in dots:
		if d[2]:
			on.draw_circle(d[0], d[1] + 1.3 * k, INK)
		else:
			on.draw_arc(d[0], d[1], 0.0, TAU, 32, INK, w + 2.6 * k, true)
	for l: Array in lines:
		var pts := PackedVector2Array(l[0])
		if l[1]:
			pts.append(pts[0])
		on.draw_polyline(pts, color, w, true)
	for d: Array in dots:
		if d[2]:
			on.draw_circle(d[0], d[1], color)
		else:
			on.draw_arc(d[0], d[1], 0.0, TAU, 32, color, w, true)


static func _curve(P: Callable, x0: float, x1: float, top: float, bottom: float, power: float) -> Array:
	var out: Array = []
	for i in 13:
		var x := lerpf(-1.0, 1.0, i / 12.0)
		out.append(P.call(lerpf(x0, x1, i / 12.0), lerpf(bottom, top, pow(absf(x), power))))
	return out
