extends CanvasLayer
## Touch-friendly on-the-go Custom Track Maker!
## Build courses piece-by-piece with a live top-down preview, save/load to user://custom_track.json,
## copy JSON to clipboard, and jump straight into a live 3D Test Drive!

signal closed
signal test_drive(course_def: Dictionary)

const Kit := preload("res://scripts/ui/kit.gd")
const SAVE_PATH := "user://custom_track.json"

var _segments: Array = [
	[90.0, 0.0, 12.0],
	[80.0, 45.0, 13.0],
	[85.0, -45.0, 14.0],
	[90.0, 0.0, 15.0],
]
var _ramps: Array = [[150.0, 3.2]]
var _half_width := 8.5
var _snowmen := 3

var _preview: Control
var _info_lbl: Label
var _status_lbl: Label


func _ready() -> void:
	layer = 12
	_load_saved()
	_build_ui()
	_refresh()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.08, 0.13, 0.22, 0.94)
	add_child(bg)

	var root_box := VBoxContainer.new()
	root_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_box.add_theme_constant_override("separation", 8)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 12)
	add_child(margin)
	margin.add_child(root_box)

	# Top bar: Back, Title, Save, Load, Copy JSON, Test Drive!
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	root_box.add_child(top)
	top.add_child(_mk_btn("BACK", Color(0.55, 0.28, 0.28), func() -> void: closed.emit()))
	var title := Label.new()
	title.text = "TRACK MAKER"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", Kit.font())
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72))
	top.add_child(title)
	top.add_child(_mk_btn("SAVE", Color(0.24, 0.48, 0.68), _save_track))
	top.add_child(_mk_btn("COPY", Color(0.32, 0.42, 0.58), _copy_json))
	top.add_child(_mk_btn("TEST DRIVE!", Color(0.20, 0.68, 0.36), _emit_test_drive))

	# Live info bar
	var info_row := HBoxContainer.new()
	root_box.add_child(info_row)
	_info_lbl = Label.new()
	_info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_lbl.add_theme_font_override("font", Kit.font())
	_info_lbl.add_theme_font_size_override("font_size", 16)
	_info_lbl.add_theme_color_override("font_color", Color(0.84, 0.93, 1.0))
	info_row.add_child(_info_lbl)
	_status_lbl = Label.new()
	_status_lbl.add_theme_font_override("font", Kit.font())
	_status_lbl.add_theme_font_size_override("font_size", 15)
	_status_lbl.add_theme_color_override("font_color", Color(0.98, 0.84, 0.32))
	info_row.add_child(_status_lbl)

	# Live interactive 2D top-down track preview
	_preview = Control.new()
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.draw.connect(_draw_preview)
	root_box.add_child(_preview)

	# Row 1 of builder buttons (add track segments)
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	root_box.add_child(row1)
	row1.add_child(_mk_btn("+ STRAIGHT", Color(0.22, 0.50, 0.76), func() -> void: _add_seg([85.0, 0.0, 12.0])))
	row1.add_child(_mk_btn("+ LEFT", Color(0.24, 0.56, 0.66), func() -> void: _add_seg([75.0, -45.0, 12.0])))
	row1.add_child(_mk_btn("+ RIGHT", Color(0.24, 0.56, 0.66), func() -> void: _add_seg([75.0, 45.0, 12.0])))
	row1.add_child(_mk_btn("+ STEEP", Color(0.76, 0.38, 0.22), func() -> void: _add_seg([90.0, 0.0, 21.0])))
	row1.add_child(_mk_btn("+ WAVES", Color(0.46, 0.36, 0.78), func() -> void: _add_seg([110.0, 0.0, 13.0, {"waves": {"count": 4, "height": 2.2}}])))

	# Row 2 of builder buttons (ramps, width, undo, clear)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	root_box.add_child(row2)
	row2.add_child(_mk_btn("+ JUMP RAMP", Color(0.86, 0.58, 0.16), _add_ramp))
	row2.add_child(_mk_btn("WIDER", Color(0.28, 0.42, 0.54), func() -> void:
		_half_width = minf(14.0, _half_width + 1.0); _refresh("Width: %.0fm" % (_half_width * 2.0))))
	row2.add_child(_mk_btn("NARROWER", Color(0.28, 0.42, 0.54), func() -> void:
		_half_width = maxf(5.5, _half_width - 1.0); _refresh("Width: %.0fm" % (_half_width * 2.0))))
	row2.add_child(_mk_btn("UNDO", Color(0.56, 0.38, 0.24), _undo))
	row2.add_child(_mk_btn("CLEAR", Color(0.62, 0.22, 0.24), _clear))


func _mk_btn(txt: String, col: Color, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 44)
	b.add_theme_font_override("font", Kit.font())
	b.add_theme_font_size_override("font_size", 15)
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(8)
	sb.border_color = Color(1, 1, 1, 0.25)
	sb.set_border_width_all(2)
	b.add_theme_stylebox_override("normal", sb)
	var sb_h := sb.duplicate() as StyleBoxFlat
	sb_h.bg_color = col.lightened(0.14)
	b.add_theme_stylebox_override("hover", sb_h)
	b.pressed.connect(cb)
	return b


func _total_length() -> float:
	var total := 0.0
	for seg: Array in _segments:
		total += float(seg[0])
	return total


func _add_seg(seg: Array) -> void:
	if _segments.size() >= 28:
		_refresh("Max 28 segments reached!")
		return
	_segments.append(seg)
	_refresh("Added segment #%d" % _segments.size())


func _add_ramp() -> void:
	var total := _total_length()
	if total < 40.0:
		_refresh("Add a segment first!")
		return
	var at := maxf(30.0, total - 25.0)
	_ramps.append([at, 3.2])
	_refresh("Added Jump Ramp at %dm" % int(at))


func _undo() -> void:
	if not _segments.is_empty():
		_segments.pop_back()
		var total := _total_length()
		_ramps = _ramps.filter(func(r: Array) -> bool: return float(r[0]) <= total)
		_refresh("Undid last segment")


func _clear() -> void:
	_segments = [[90.0, 0.0, 12.0]]
	_ramps = []
	_refresh("Reset track")


func build_course_def() -> Dictionary:
	var segs: Array = _segments.duplicate(true)
	if segs.is_empty():
		segs = [[120.0, 0.0, 12.0]]
	return {
		"name": "Custom Track",
		"seed": 77,
		"half_width": _half_width,
		"snowmen": _snowmen,
		"ramps": _ramps.duplicate(true),
		"segments": segs,
	}


func _save_track() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(build_course_def(), "\t"))
		f.close()
		_refresh("Saved custom track!")


func _load_saved() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var text := FileAccess.get_file_as_string(SAVE_PATH)
	var data: Variant = JSON.parse_string(text)
	if data is Dictionary and data.has("segments") and data["segments"] is Array and not (data["segments"] as Array).is_empty():
		_segments = data["segments"]
		_ramps = data.get("ramps", [])
		_half_width = float(data.get("half_width", 8.5))


func _copy_json() -> void:
	DisplayServer.clipboard_set(JSON.stringify(build_course_def()))
	_refresh("Copied track JSON!")


func _emit_test_drive() -> void:
	_save_track()
	test_drive.emit(build_course_def())


func _refresh(msg := "") -> void:
	if _info_lbl != null:
		_info_lbl.text = "%d pieces  |  Length: %dm  |  Width: %.0fm  |  Ramps: %d" % [
			_segments.size(), int(_total_length()), _half_width * 2.0, _ramps.size()]
	if _status_lbl != null and msg != "":
		_status_lbl.text = msg
	if _preview != null:
		_preview.queue_redraw()


func _draw_preview() -> void:
	var sz := _preview.size
	_preview.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.05, 0.09, 0.16, 0.9))
	_preview.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.32, 0.56, 0.78, 0.5), false, 2.0)

	# Trace the 2D centerline from _segments
	var pts := PackedVector2Array([Vector2.ZERO])
	var colors: Array[Color] = []
	var yaw := -PI * 0.5
	var pos := Vector2.ZERO
	for seg: Array in _segments:
		var length := float(seg[0])
		var turn := deg_to_rad(float(seg[1]))
		var slope := float(seg[2])
		var opts: Dictionary = seg[3] if seg.size() > 3 and seg[3] is Dictionary else {}
		var col := Color(0.56, 0.44, 0.96) if opts.has("waves") else (Color(0.96, 0.52, 0.28) if slope >= 18.0 else Color(0.38, 0.82, 0.98))
		var steps := maxi(4, int(length / 12.0))
		for k in steps:
			yaw += turn / float(steps)
			pos += Vector2(cos(yaw), sin(yaw)) * (length / float(steps))
			pts.append(pos)
			colors.append(col)

	if pts.size() < 2:
		return
	var mn := pts[0]
	var mx := pts[0]
	for p: Vector2 in pts:
		mn = mn.min(p)
		mx = mx.max(p)
	var span := (mx - mn).max(Vector2(60.0, 60.0))
	var sc := minf((sz.x - 50.0) / span.x, (sz.y - 50.0) / span.y)
	var mid := (mn + mx) * 0.5
	var to_screen := func(p: Vector2) -> Vector2: return sz * 0.5 + (p - mid) * sc

	var road_w := clampf(_half_width * 2.0 * sc, 6.0, 26.0)
	for i in pts.size() - 1:
		var a: Vector2 = to_screen.call(pts[i])
		var b: Vector2 = to_screen.call(pts[i + 1])
		_preview.draw_line(a, b, Color(0.95, 0.98, 1.0, 0.35), road_w + 4.0)
		_preview.draw_line(a, b, colors[i], road_w)

	# Start (green) & Finish (checkered gold) dots
	_preview.draw_circle(to_screen.call(pts[0]), 9.0, Color(0.24, 0.90, 0.42))
	_preview.draw_circle(to_screen.call(pts[pts.size() - 1]), 9.0, Color(1.0, 0.82, 0.22))
