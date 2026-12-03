extends RefCounted
## The level editor's controls, drawn in look.gd's style.

const Look := preload("res://level_editor/look.gd")


## A button that shows a symbol (Look.symbol) and, if given, a few words beside it.
class Sym extends Button:
	var sym := ""
	var words := ""
	var accent := Look.CORAL
	var plate := Look.WOOD_2
	var big := false

	func _init(symbol_name := "", tip := "", label := "", is_toggle := false) -> void:
		sym = symbol_name
		words = label
		tooltip_text = tip
		toggle_mode = is_toggle
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(38, 38)
		if label != "":
			var f := Look.Kit.font()
			custom_minimum_size.x = 40 + f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 12
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		toggled.connect(func(_on: bool) -> void: queue_redraw())

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var on := button_pressed if toggle_mode else is_pressed()
		var fill := accent if on else plate
		if not disabled and is_hovered() and not on:
			fill = Look.WOOD_3
		if disabled:
			fill = Color(plate, 0.5)
		if plate.a > 0.01 or on:
			draw_style_box(Look.box(Look.INK, 9), Rect2(r.position + Vector2(0, 2), r.size))
			draw_style_box(Look.box(fill, 9, Look.GRAIN if not on else fill.lightened(0.25), 1), r)
		var tint := Look.CREAM if not disabled else Color(Look.DIM, 0.45)
		var icon_box := Rect2(Vector2(5, 5), Vector2(size.y - 10, size.y - 10))
		if words == "":
			icon_box.position.x = (size.x - icon_box.size.x) * 0.5
		if sym != "":
			Look.symbol(self, sym, icon_box, tint)
		if words != "":
			var f := Look.Kit.font()
			var at := Vector2(icon_box.end.x + 6 if sym != "" else 12, size.y * 0.5 + 6)
			draw_string(f, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, tint)


## A number: a short name, a slider for the usual range and a box to type any value in.
## `changed(value, done)`: done is false while a slider is being dragged.
class Field extends HBoxContainer:
	signal changed(value: float, done: bool)
	var slider := HSlider.new()
	var box := LineEdit.new()
	var low := -INF
	var high := INF
	var _quiet := false
	var _step := 0.1
	var _value := 0.0
	var _dragging := false

	func _init(label: String, tip: String, from: float, to: float, step := 0.1, hard_low := -INF, hard_high := INF) -> void:
		low = hard_low
		high = hard_high
		_step = step
		tooltip_text = tip
		add_theme_constant_override("separation", 8)
		var name_label := Label.new()
		name_label.text = label
		name_label.custom_minimum_size.x = 74
		name_label.add_theme_color_override("font_color", Look.DIM)
		name_label.mouse_filter = Control.MOUSE_FILTER_PASS
		name_label.tooltip_text = tip
		add_child(name_label)
		slider.min_value = from
		slider.max_value = to
		slider.step = step
		slider.allow_greater = false
		slider.allow_lesser = false
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.focus_mode = Control.FOCUS_NONE
		slider.tooltip_text = tip
		add_child(slider)
		box.custom_minimum_size.x = 64
		box.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		box.tooltip_text = tip
		box.select_all_on_focus = true
		add_child(box)
		slider.drag_started.connect(func() -> void: _dragging = true)
		slider.value_changed.connect(func(v: float) -> void:
			if not _quiet:
				_value = v
				_show(v)
				changed.emit(v, not _dragging))
		slider.drag_ended.connect(func(moved: bool) -> void:
			_dragging = false
			if moved:
				changed.emit(slider.value, true))
		box.text_submitted.connect(func(_t: String) -> void: _typed())
		box.focus_exited.connect(_typed)

	func set_value(v: float) -> void:
		_value = v
		_quiet = true
		slider.value = v
		_quiet = false
		_show(v)

	func _show(v: float) -> void:
		box.text = String.num(v, 0 if _step >= 1.0 else (1 if _step >= 0.1 else 2))

	func _typed() -> void:
		var t := box.text.strip_edges()
		if not t.is_valid_float():
			_show(slider.value)
			return
		var v := clampf(t.to_float(), low, high)
		if is_equal_approx(v, _value):
			_show(v)
			return
		set_value(v)
		changed.emit(v, true)


## A row of symbols, one of which is picked. `picked(key)`.
class Choice extends HFlowContainer:
	signal picked(key: String)
	var buttons := {}

	func _init(options: Array) -> void:
		add_theme_constant_override("h_separation", 6)
		add_theme_constant_override("v_separation", 6)
		var group := ButtonGroup.new()
		for o: Array in options:
			var b := Sym.new(o[1], o[2], o[3] if o.size() > 3 else "", true)
			b.button_group = group
			b.accent = Look.TEAL
			var key: String = o[0]
			b.pressed.connect(func() -> void: picked.emit(key))
			buttons[key] = b
			add_child(b)

	func set_picked(key: String) -> void:
		for k: String in buttons:
			(buttons[k] as Button).set_pressed_no_signal(k == key)
			(buttons[k] as Button).queue_redraw()


## A small heading over a group of controls.
static func heading(text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Look.MUSTARD)
	l.add_theme_font_size_override("font_size", 13)
	row.add_child(l)
	var line := ColorRect.new()
	line.color = Look.WOOD_3
	line.custom_minimum_size.y = 2
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	return row
