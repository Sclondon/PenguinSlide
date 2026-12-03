extends RefCounted
## How every UI part is drawn: the pieces in the atlases (tools/build_ui.py makes them), wool
## cords, carved numbers, penguin heads and lettering. Everything is laid out in points, where
## an upright phone is 375 points wide. A part's `u` is how many canvas units one point is.

const Atlas := preload("res://scripts/ui/atlas.gd")
const PAGES: Array[Texture2D] = [
	preload("res://textures/ui/atlas_0.png"), preload("res://textures/ui/atlas_1.png")]
const GENTOO_HEAD := preload("res://textures/ui/head_gentoo.png")
const EXTRA_HEADS := {
	"adelie": preload("res://textures/ui/head_adelie.png"),
	"little_blue": preload("res://textures/ui/head_little_blue.png"),
	"king": preload("res://textures/ui/head_king.png"),
	"royal": preload("res://textures/ui/head_royal.png"),
}
const FONT_FILE := preload("res://fonts/ui/Fredoka.ttf")

const DARK := Color("41261a")
const PALE := Color("fff6df")
const CORAL := Color("d9593c")
const MUSTARD := Color("e3a52f")
const DEEP := Color("2a6377")
const OFF := Color(0.62, 0.60, 0.58)

## The short side of an upright phone (or one on its side), and of a big screen, in points.
const PHONE := 375.0
const BIG := 520.0
## Snow on top of the boards. Turn it off for the sunny courses.
static var snow := true
## -1 works it out; 0 is a big screen, 1 is a phone (how big things are on a wide screen).
static var phone := -1
## Set these if the game knows about a notch: left, top, right, bottom, as parts of the screen.
static var insets := Vector4.ZERO
## Whether keys or a gamepad were used last, so the focus cord shows.
static var keys := false

static var _font: FontVariation


static func font() -> Font:
	if _font == null:
		_font = FontVariation.new()
		_font.base_font = FONT_FILE
		_font.variation_embolden = 0.9
		_font.fallbacks = [ThemeDB.fallback_font]
	return _font


static func unit(size: Vector2) -> float:
	var short := minf(size.x, size.y)
	if size.x <= size.y:
		return short / PHONE
	var small := phone == 1 or (phone == -1 and DisplayServer.is_touchscreen_available())
	return short / (PHONE if small else BIG)


## The part of a screen that is safe from notches and round corners, in points.
static func safe(size: Vector2, u: float) -> Rect2:
	var edge := insets * Vector4(size.x, size.y, size.x, size.y) / u
	if edge == Vector4.ZERO and OS.has_feature("mobile"):
		var window := Vector2(DisplayServer.window_get_size())
		var free := Rect2(DisplayServer.get_display_safe_area())
		if window.x > 0.0 and free.size.x > 0.0:
			var k := size / window / u
			edge = Vector4(free.position.x * k.x, free.position.y * k.y,
					maxf(0.0, window.x - free.end.x) * k.x, maxf(0.0, window.y - free.end.y) * k.y)
	var least := 10.0
	var from := Vector2(maxf(least, edge.x), maxf(least, edge.y))
	var to := size / u - Vector2(maxf(least, edge.z), maxf(least + 2.0, edge.w))
	return Rect2(from, to - from)


# ---------------------------------------------------------------- pieces

## A piece's whole size in points, before it was trimmed.
static func size_of(name: String) -> Vector2:
	var p: Array = Atlas.PIECES[name]
	return Vector2(p[7], p[8])


## Draws a piece with its middle at `middle`, `scale` canvas units for each point.
static func piece(on: CanvasItem, name: String, middle: Vector2, scale: float, tint := Color.WHITE) -> void:
	var p: Array = Atlas.PIECES[name]
	var k: float = scale / float(p[9])
	var from := middle + (Vector2(p[5], p[6]) - Vector2(p[7], p[8]) * 0.5) * scale
	on.draw_texture_rect_region(PAGES[p[0]], Rect2(from, Vector2(p[3], p[4]) * k), Rect2(p[1], p[2], p[3], p[4]), tint)


## Draws a piece as big as fits in `box`.
static func fit(on: CanvasItem, name: String, box: Rect2, tint := Color.WHITE) -> void:
	var whole := size_of(name)
	piece(on, name, box.get_center(), minf(box.size.x / whole.x, box.size.y / whole.y), tint)


## Draws a long board. Its height sets its scale. Only the middle stretches, along the grain,
## and the ends keep their shape.
static func board(on: CanvasItem, name: String, box: Rect2, tint := Color.WHITE) -> void:
	var p: Array = Atlas.PIECES[name]
	var scale := box.size.y / float(p[8])
	var k := scale / float(p[9])
	var end := minf(float(p[3]) * 0.3, box.size.x / k * 0.5)
	var top := box.position.y + float(p[6]) * scale
	var tall := float(p[4]) * k
	var left := box.position.x + float(p[5]) * scale
	var right := box.end.x - (float(p[7]) - float(p[5])) * scale + float(p[3]) * k
	var page := PAGES[p[0]]
	on.draw_texture_rect_region(page, Rect2(left, top, end * k, tall), Rect2(p[1], p[2], end, p[4]), tint)
	on.draw_texture_rect_region(page, Rect2(left + end * k, top, right - left - end * k * 2.0, tall),
			Rect2(p[1] + end, p[2], p[3] - end * 2.0, p[4]), tint)
	on.draw_texture_rect_region(page, Rect2(right - end * k, top, end * k, tall),
			Rect2(p[1] + p[3] - end, p[2], end, p[4]), tint)


## Snow along the top of something `wide` across, sitting on the line at `top`.
static func snow_on(on: CanvasItem, middle_x: float, top: float, wide: float, u: float) -> void:
	if not snow:
		return
	var name := "snow_s"
	if wide > 88.0 * u:
		name = "snow_m"
	if wide > 150.0 * u:
		name = "snow_l"
	var whole := size_of(name)
	var k := clampf(wide / whole.x, u * 0.5, u * 1.25)
	piece(on, name, Vector2(middle_x, top + (whole.y * 0.5 - 18.0) * k), k)


# ---------------------------------------------------------------- numbers and lettering

static func _digit(letter: String, big: bool) -> String:
	return ("b_" if big else "n_") + ("slash" if letter == "/" else letter)


## Draws a carved number (with / for "of") `tall` high, in the middle of a spot.
static func number(on: CanvasItem, text: String, middle: Vector2, tall: float, tint := Color.WHITE, big := false) -> void:
	var scale := tall / (103.0 if big else 68.0)
	var lap := (9.0 if big else 5.0) * scale
	var wide := lap
	for letter in text:
		wide += size_of(_digit(letter, big)).x * scale - lap
	var x := middle.x - wide * 0.5
	for letter in text:
		var name := _digit(letter, big)
		var across := size_of(name).x * scale
		piece(on, name, Vector2(x + across * 0.5, middle.y), scale, tint)
		x += across - lap


## A finishing place, such as 1st, `tall` high. 1st, 2nd and 3rd are gilded.
static func place(on: CanvasItem, number_now: int, middle: Vector2, tall: float, tint := Color.WHITE) -> void:
	if Atlas.PIECES.has("p_%d" % number_now):
		piece(on, "p_%d" % number_now, middle, tall / 72.0, tint)
	else:
		number(on, str(number_now), middle, tall * 0.94, tint)


## The place sign's board for a place.
static func place_board(number_now: int) -> String:
	return {1: "place_gold", 2: "place_silver", 3: "place_bronze"}.get(number_now, "place")


static func number_width(text: String, tall: float) -> float:
	var wide := 5.0
	for letter in text:
		wide += size_of(_digit(letter, false)).x - 5.0
	return wide * tall / 68.0


## Writes `text` inside `box`, smaller if it has to be, and cut short only if it still
## doesn't fit. `side` is -1 left, 0 middle, 1 right.
static func write(on: CanvasItem, text: String, box: Rect2, tall: float, color := DARK, side := 0, edge := Color.TRANSPARENT) -> void:
	if text == "" or box.size.x <= 0.0:
		return
	var f := font()
	var size := maxi(6, int(tall))
	var least := maxi(6, int(tall * 0.5))
	while size > least and f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > box.size.x:
		size -= 1
	var shown := text
	var keep := text.length()
	while keep > 1 and f.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > box.size.x:
		keep -= 1
		shown = text.substr(0, keep) + "…"
	var across := f.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := box.position.x + (box.size.x - across) * (float(side) + 1.0) * 0.5
	var y := box.position.y + (box.size.y - f.get_height(size)) * 0.5 + f.get_ascent(size)
	if edge.a > 0.0:
		on.draw_string_outline(f, Vector2(x, y), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(3, size / 5), edge)
	on.draw_string(f, Vector2(x, y), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func clock(seconds: float) -> String:
	if seconds < 0.0:
		return ""
	var hundredths := int(round(seconds * 100.0))
	return "%d:%02d.%02d" % [hundredths / 6000, hundredths / 100 % 60, hundredths % 100]


# ---------------------------------------------------------------- heads

## A racer's head. look: {kind: "ours", colour: 0..4, head: "hat" or "", body: "scarf" or ""}.
## `wide` is its face's width. `rim` puts a border round it. `plain` leaves out the clothes.
static func face(on: CanvasItem, look: Dictionary, middle: Vector2, wide: float, rim := Color.TRANSPARENT, plain := false) -> void:
	var kind: String = look.get("kind", "ours")
	if not Atlas.PIECES.has("head_%s_0" % kind) and not EXTRA_HEADS.has(kind):
		kind = "ours"
	var scale := wide / 30.0
	# the face is below the middle of its picture, which leaves room for a hat
	var at := middle - Vector2(0.0, 6.2 * scale)
	if rim.a > 0.0:
		piece(on, "dot", middle + Vector2(0.0, 0.5 * scale), (wide + 9.0 * scale) / 20.3, rim)
	var ci := clampi(int(look.get("colour", 0)), 0, 5)
	const HEAD_TINTS: Array[Color] = [
		Color.WHITE,
		Color(0.82, 0.90, 1.0),
		Color(0.76, 0.88, 1.0),
		Color(0.80, 0.96, 0.86),
		Color(0.76, 0.95, 0.96),
		Color(0.90, 0.76, 1.0),
	]
	if kind == "ours":
		var icon_sz := Vector2(wide, wide * 1.04)
		on.draw_texture_rect(GENTOO_HEAD, Rect2(middle - icon_sz * 0.5 + Vector2(0.0, 0.6 * scale), icon_sz), false, HEAD_TINTS[ci])
	elif EXTRA_HEADS.has(kind):
		var icon_sz := Vector2(wide * 1.04, wide * 1.04)
		on.draw_texture_rect(EXTRA_HEADS[kind], Rect2(middle - icon_sz * 0.5 + Vector2(0.0, 0.4 * scale), icon_sz), false, HEAD_TINTS[ci])
	else:
		var head_key := "head_%s_%d" % [kind, mini(ci, 4)]
		if Atlas.PIECES.has(head_key):
			var tint := Color(0.86, 0.68, 1.0) if ci == 5 else Color.WHITE
			piece(on, head_key, at, scale, tint)
		else:
			_draw_custom_head(on, kind, ci, middle, wide * 0.44)
	if plain:
		if Atlas.PIECES.has("on_%s_bare" % kind):
			piece(on, "on_%s_bare" % kind, at, scale)
		return
	# "bare" is what shows with nothing on the head: the macaroni's crest
	var on_head: String = look.get("head", "")
	for part: String in [look.get("body", ""), on_head if on_head != "" else "bare"]:
		var name := "on_%s_%s" % [kind, part]
		if Atlas.PIECES.has(name):
			piece(on, name, at, scale)


static func _draw_custom_head(on: CanvasItem, kind: String, ci: int, c: Vector2, r: float) -> void:
	var coat := Color(0.14, 0.14, 0.16)
	var beak := Color(0.24, 0.24, 0.28)
	if kind == "adelie":
		coat = Color(0.14, 0.14, 0.16); beak = Color(0.82, 0.34, 0.22)
	elif kind == "little_blue":
		coat = Color(0.35, 0.42, 0.54); beak = Color(0.26, 0.28, 0.32)
	elif kind == "king":
		coat = Color(0.13, 0.13, 0.15); beak = Color(0.20, 0.19, 0.22)
	elif kind == "royal":
		coat = Color(0.30, 0.27, 0.30); beak = Color(0.86, 0.45, 0.21)
	if ci == 1:
		coat = coat.lerp(Color(0.26, 0.38, 0.56), 0.38)
	elif ci == 2:
		coat = coat.lerp(Color(0.22, 0.36, 0.64), 0.45)
	elif ci == 3:
		coat = coat.lerp(Color(0.24, 0.42, 0.36), 0.40)
	elif ci == 4:
		coat = coat.lerp(Color(0.20, 0.42, 0.48), 0.42)
	elif ci == 5:
		coat = coat.lerp(Color(0.42, 0.28, 0.54), 0.42)
	# Head silhouette
	on.draw_circle(c, r * 1.06, DARK)
	on.draw_circle(c, r, coat)
	if kind == "royal":
		# White cheeks / face
		on.draw_circle(c + Vector2(-r * 0.30, r * 0.14), r * 0.48, Color(0.97, 0.96, 0.92))
		on.draw_circle(c + Vector2(r * 0.30, r * 0.14), r * 0.48, Color(0.97, 0.96, 0.92))
		on.draw_circle(c + Vector2(0.0, r * 0.32), r * 0.55, Color(0.97, 0.96, 0.92))
	elif kind == "little_blue":
		# Real-life Little Blue: slate-blue around eyes, soft white chin starting below the beak
		on.draw_circle(c + Vector2(0.0, r * 0.56), r * 0.52, Color(0.97, 0.96, 0.92))
	elif kind == "king":
		# Vivid tangerine-orange ear patches + golden throat
		on.draw_circle(c + Vector2(-r * 0.72, r * 0.10), r * 0.32, Color(0.98, 0.52, 0.14))
		on.draw_circle(c + Vector2(r * 0.72, r * 0.10), r * 0.32, Color(0.98, 0.52, 0.14))
		on.draw_circle(c + Vector2(0.0, r * 0.62), r * 0.44, Color(0.99, 0.74, 0.26))
	if kind == "royal":
		# Spiky golden-orange eyebrow crests
		for s: float in [-1.0, 1.0]:
			var pts := PackedVector2Array([
				c + Vector2(s * r * 0.08, -r * 0.22),
				c + Vector2(s * r * 0.75, -r * 0.92),
				c + Vector2(s * r * 1.12, -r * 0.46),
				c + Vector2(s * r * 0.52, -r * 0.34),
			])
			on.draw_colored_polygon(pts, Color(0.99, 0.72, 0.20))
	# Eyes (with bright white eye-ring for Adelie!)
	for s: float in [-1.0, 1.0]:
		var ep := c + Vector2(s * r * 0.38, -r * 0.04)
		if kind == "adelie":
			on.draw_circle(ep, r * 0.22, Color(0.98, 0.98, 0.96))
		on.draw_circle(ep, r * 0.13, Color(0.10, 0.09, 0.11) if kind != "royal" else Color(0.32, 0.07, 0.09))
	# Beak
	var bp := PackedVector2Array([
		c + Vector2(-r * 0.24, r * 0.14),
		c + Vector2(r * 0.24, r * 0.14),
		c + Vector2(0.0, r * 0.44),
	])
	on.draw_colored_polygon(bp, beak)
	if kind == "king":
		on.draw_circle(c + Vector2(-r * 0.12, r * 0.20), r * 0.07, Color(0.96, 0.46, 0.24))
		on.draw_circle(c + Vector2(r * 0.12, r * 0.20), r * 0.07, Color(0.96, 0.46, 0.24))


# ---------------------------------------------------------------- cords and lines

## Points round a soft, slightly uneven shape, starting at the top.
static func round_path(box: Rect2, seed := 0.0, steps := 40) -> PackedVector2Array:
	var out := PackedVector2Array()
	var middle := box.get_center()
	for k in steps + 1:
		var a := TAU * k / steps - PI * 0.5
		var way := Vector2(cos(a), sin(a))
		# between an oval and a box
		var reach := pow(pow(absf(way.x), 3.4) + pow(absf(way.y), 3.4), -1.0 / 3.4)
		var wobble := 1.0 + 0.018 * sin(a * 3.0 + seed) + 0.012 * sin(a * 5.0 + seed * 2.0)
		out.append(middle + way * reach * wobble * box.size * 0.5)
	return out


## Even points along a path, up to `part` (0 to 1) of its length.
static func walk(path: PackedVector2Array, gap: float, part := 1.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	var total := 0.0
	for k in path.size() - 1:
		total += path[k].distance_to(path[k + 1])
	if path.is_empty() or total <= 0.0 or part <= 0.0:
		return out
	var count := maxi(1, int(round(total / gap)))
	var step := total / count
	var leg := 0
	var before := 0.0
	for k in int(floor(count * part + 0.001)) + 1:
		var want := step * k
		var length := path[leg].distance_to(path[leg + 1])
		while before + length < want - 0.001 and leg < path.size() - 2:
			before += length
			leg += 1
			length = path[leg].distance_to(path[leg + 1])
		out.append(path[leg].lerp(path[leg + 1], clampf((want - before) / maxf(length, 0.001), 0.0, 1.0)))
	return out


static func _sides(points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var last := points.size() - 1
	var closed := last > 2 and points[0].distance_to(points[last]) < 0.5
	for k in points.size():
		var a := points[maxi(0, k - 1)]
		var b := points[mini(last, k + 1)]
		if closed and (k == 0 or k == last):
			a = points[last - 1]
			b = points[1]
		out.append((b - a).normalized().orthogonal())
	return out


## A knitted cord along a path, `across` wide. `part` is how much of it is drawn, for
## wrapping it round something.
static func cord(on: CanvasItem, name: String, path: PackedVector2Array, across: float, part := 1.0) -> void:
	var p: Array = Atlas.PIECES[name]
	var gap := across * float(p[3]) / float(p[4]) / 8.0
	var all := walk(path, gap)
	if all.size() < 2 or part <= 0.0:
		return
	# whole stitches, then a part of one, so it changes length smoothly
	var long := (all.size() - 1) * clampf(part, 0.0, 1.0)
	var whole_ones := int(long)
	var last := long - whole_ones
	var points := all.slice(0, whole_ones + 1)
	if last > 0.01 and whole_ones + 1 < all.size():
		points.append(all[whole_ones].lerp(all[whole_ones + 1], last))
	else:
		last = 1.0
	if points.size() < 2:
		return
	var page := PAGES[p[0]]
	var whole := Vector2(page.get_width(), page.get_height())
	var side := _sides(points)
	var corners := PackedVector2Array()
	var uvs := PackedVector2Array()
	var order := PackedInt32Array()
	var v0 := float(p[2]) / whole.y
	var v1 := float(p[2] + p[4]) / whole.y
	for k in points.size() - 1:
		# 8 stitches for each repeat of the picture, so it never runs off its end
		var u0 := (float(p[1]) + float(p[3]) * float(k % 8) / 8.0) / whole.x
		var much := last if k == points.size() - 2 else 1.0
		var u1 := (float(p[1]) + float(p[3]) * (float(k % 8) + much) / 8.0) / whole.x
		var n := corners.size()
		corners.append_array([points[k] + side[k] * across * 0.5, points[k + 1] + side[k + 1] * across * 0.5,
				points[k + 1] - side[k + 1] * across * 0.5, points[k] - side[k] * across * 0.5])
		uvs.append_array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)])
		order.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
	var white := PackedColorArray()
	white.resize(corners.size())
	white.fill(Color.WHITE)
	RenderingServer.canvas_item_add_triangle_array(on.get_canvas_item(), order, corners, white, uvs, [], [], page.get_rid())


## Several lines and dots in one drawing: [{path, wide, color}]. One path point is a dot.
static func lines(on: CanvasItem, list: Array) -> void:
	var p: Array = Atlas.PIECES["dot"]
	var page := PAGES[p[0]]
	var whole := Vector2(page.get_width(), page.get_height())
	# the disc is 61 pixels across; a little more than it, for its soft edge
	var centre := (Vector2(p[1], p[2]) + Vector2(p[3], p[4]) * 0.5) / whole
	var half := Vector2(31.0, 31.0) / whole
	var corners := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var order := PackedInt32Array()
	for item: Dictionary in list:
		var path: PackedVector2Array = item["path"]
		var reach: float = float(item["wide"]) * 0.5 * 31.0 / 30.5
		var color: Color = item["color"]
		var side := _sides(path) if path.size() > 1 else PackedVector2Array([Vector2.RIGHT])
		for k in path.size():
			if k < path.size() - 1:
				var n := corners.size()
				corners.append_array([path[k] + side[k] * reach, path[k + 1] + side[k + 1] * reach,
						path[k + 1] - side[k + 1] * reach, path[k] - side[k] * reach])
				for v: float in [-1.0, -1.0, 1.0, 1.0]:
					uvs.append(centre + Vector2(0.0, v) * half)
					colors.append(color)
				order.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
			if k == 0 or k == path.size() - 1:
				var n := corners.size()
				for way: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
					corners.append(path[k] + way * reach)
					uvs.append(centre + way * half)
					colors.append(color)
				order.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
	if not order.is_empty():
		RenderingServer.canvas_item_add_triangle_array(on.get_canvas_item(), order, corners, colors, uvs, [], [], page.get_rid())
