extends CanvasLayer
## Every screen that isn't the race: title, online, lobby, results, pause, and the keypad
## used for a name or a room code (so a phone needs no keyboard). Built in code. Buttons are
## big enough for thumbs and can be walked with a keyboard or gamepad.

const Courses := preload("res://scripts/courses.gd")
const Penguin := preload("res://scripts/penguin.gd")
const PenguinModel := preload("res://models/penguin/penguin.glb")
const Look := preload("res://scripts/penguin_look.gd")
const Hud := preload("res://scripts/hud.gd")

const CODE_KEYS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const NAME_KEYS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
const INK := Color(0.93, 0.97, 1.0)
const GOLD := Color(1.0, 0.9, 0.35)
const WIDTH := 560.0

var main: Node
var screen := ""

var _root: Control
var _logo: Label
var _card: PanelContainer
var _box: VBoxContainer
var _toast: Label
var _toast_left := 0.0
var _error := ""
var _rooms: Array = []
var _rooms_known := false
var _results: Array = []
var _results_me := -1
var _keypad_for := ""
var _keypad_text := ""


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _theme()
	add_child(_root)
	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 10)
	_root.add_child(column)
	_logo = _label("PENGUIN SLIDE", 68, GOLD)
	_logo.add_theme_constant_override("outline_size", 16)
	_logo.add_theme_color_override("font_outline_color", Color(0.04, 0.16, 0.36))
	column.add_child(_logo)
	var centre := CenterContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(centre)
	_card = PanelContainer.new()
	_card.custom_minimum_size.x = WIDTH
	centre.add_child(_card)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 10)
	_card.add_child(_box)
	_toast = _label("", 26, Color(1.0, 0.85, 0.6))
	_toast.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_toast.position.y = 10.0
	_toast.visible = false
	_root.add_child(_toast)


func _process(delta: float) -> void:
	if _toast_left > 0.0:
		_toast_left -= delta
		_toast.modulate.a = clampf(_toast_left, 0.0, 1.0)
		_toast.visible = _toast_left > 0.0


func toast(text: String) -> void:
	_toast.text = text
	_toast_left = 4.0
	_toast.visible = true


# ---------------------------------------------------------------- look

func _theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 26
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.04, 0.13, 0.27, 0.82)
	panel.border_color = Color(0.55, 0.8, 1.0, 0.9)
	panel.set_border_width_all(3)
	panel.set_corner_radius_all(22)
	panel.set_content_margin_all(18)
	theme.set_stylebox("panel", "PanelContainer", panel)
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.16, 0.45, 0.85)
		box.set_corner_radius_all(14)
		box.set_content_margin_all(10)
		box.border_color = Color(0.75, 0.9, 1.0)
		box.set_border_width_all(2)
		box.border_width_bottom = 6
		match state:
			"hover": box.bg_color = Color(0.24, 0.55, 0.95)
			"pressed":
				box.bg_color = Color(0.1, 0.32, 0.65)
				box.border_width_bottom = 2
			"focus":
				box.bg_color = Color(0, 0, 0, 0)
				box.border_color = GOLD
				box.set_border_width_all(4)
			"disabled":
				box.bg_color = Color(0.2, 0.28, 0.4, 0.7)
				box.border_color = Color(0.4, 0.5, 0.6)
		theme.set_stylebox(state, "Button", box)
	theme.set_color("font_color", "Button", INK)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_focus_color", "Button", Color.WHITE)
	theme.set_color("font_color", "Label", INK)
	return theme


func _label(text: String, size := 26, color := INK) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.02, 0.06, 0.14, 0.9))
	label.add_theme_constant_override("outline_size", 6)
	return label


func _button(text: String, action: Callable, tall := 62.0, tint := Color(0, 0, 0, 0)) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(60, tall)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var press := func() -> void:
		main.sfx.play_event("click")
		action.call()
	button.pressed.connect(press)
	if tint.a > 0.0:
		for state: String in ["normal", "hover", "pressed"]:
			var box: StyleBoxFlat = _root.theme.get_stylebox(state, "Button").duplicate()
			box.bg_color = tint if state == "normal" else (tint.lightened(0.15) if state == "hover" else tint.darkened(0.25))
			button.add_theme_stylebox_override(state, box)
	return button


func _row(parts: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	for part: Control in parts:
		row.add_child(part)
	return row


## "< value >": steps through a list.
func _picker(text: String, step: Callable, enabled := true) -> HBoxContainer:
	var label := _label(text, 28)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	if not enabled:
		return _row([label])
	var before := _button("<", step.bind(-1), 56.0)
	var after := _button(">", step.bind(1), 56.0)
	before.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	after.size_flags_horizontal = Control.SIZE_SHRINK_END
	before.custom_minimum_size.x = 64
	after.custom_minimum_size.x = 64
	return _row([before, label, after])


## A button showing the player's penguin in its clothes. Press for the next outfit.
func _penguin_button() -> Button:
	var button := _button("", _cycle_skin, 190.0)
	var frame := SubViewportContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.stretch = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(frame)
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view.handle_input_locally = false
	view.gui_disable_input = true
	frame.add_child(view)
	var model: Node3D = PenguinModel.instantiate()
	Look.prepare(model)
	Look.dress_model(model, main.skin, main.menu_shade)
	model.rotation.y = PI + 0.5  # it faces -Z: turn it to the camera
	view.add_child(model)
	model.get_node("AnimationPlayer").play("stand")
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, 0.5, 0.0)
	sun.light_energy = 0.9
	view.add_child(sun)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.85, 0.9, 1.0)
	environment.ambient_light_energy = 0.6
	var holder := WorldEnvironment.new()
	holder.environment = environment
	view.add_child(holder)
	var camera := Camera3D.new()
	camera.position = Vector3(0.0, 0.3, 4.6)
	camera.fov = 28.0
	view.add_child(camera)
	return button


func _add(node: Control) -> Control:
	_box.add_child(node)
	return node


func _focus(button: Control) -> void:
	if not main.hud.touch:
		_grab.call_deferred(button)


func _grab(button: Variant) -> void:
	if is_instance_valid(button) and (button as Control).is_inside_tree():
		(button as Control).grab_focus()


# ---------------------------------------------------------------- screens

func show_screen(which: String) -> void:
	screen = which
	_keypad_for = ""
	refresh()


func show_error(message: String) -> void:
	_error = message
	_rooms_known = false
	if screen == "online" or screen == "keypad":
		screen = "online"
		_keypad_for = ""
		refresh()
	else:
		toast(message)


func set_rooms(rooms: Array) -> void:
	_rooms = rooms
	_rooms_known = true
	_error = ""
	if screen == "online":
		refresh()


func show_results(rows: Array, my_id: int) -> void:
	_results = rows
	_results_me = my_id
	show_screen("results")


func refresh() -> void:
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	_root.visible = screen != ""
	_logo.visible = screen == "title"
	_card.visible = screen != ""
	match screen:
		"title": _build_title()
		"online": _build_online()
		"lobby": _build_lobby()
		"results": _build_results()
		"pause": _build_pause()
		"keypad": _build_keypad()


func _course_line(id: String) -> String:
	var def: Dictionary = Courses.get_course(id)
	return str(def["name"])


func _build_title() -> void:
	var name_button := _button(main.player_name, _open_keypad.bind("name"), 56.0)
	name_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var outfit := _penguin_button()
	outfit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	outfit.custom_minimum_size.x = 170
	_add(_row([outfit, name_button]))
	_add(_picker(_course_line(main.course_id), _step_course))
	if main.best_times.has(main.course_id):
		_add(_label("Best " + Hud.clock_text(float(main.best_times[main.course_id])), 20, Color(0.75, 0.88, 1.0)))
	_add(_picker("Rivals: " + main.level.capitalize(), _step_level))
	var race := _button("RACE", main.start_solo, 76.0, Color(0.95, 0.5, 0.1))
	var online := _button("ONLINE", main.open_online, 76.0, Color(0.15, 0.62, 0.4))
	race.add_theme_font_size_override("font_size", 34)
	online.add_theme_font_size_override("font_size", 34)
	_add(_row([race, online]))
	_focus(race)


func _build_online() -> void:
	_add(_label("ONLINE RACE", 40, GOLD))
	if _error != "":
		_add(_label(_error, 24, Color(1.0, 0.55, 0.45)))
	var quick := _button("QUICK RACE", _quick, 68.0, Color(0.95, 0.5, 0.1))
	_add(quick)
	_add(_row([
		_button("MAKE A ROOM", _make_room),
		_button("JOIN BY CODE", _open_keypad.bind("code")),
	]))
	var heading := "Open rooms"
	if not _rooms_known and _error == "":
		heading = "Looking..."
	elif _rooms.is_empty():
		heading = "No open rooms"
	_add(_label(heading, 20, Color(0.75, 0.88, 1.0)))
	for room: Dictionary in _rooms.slice(0, 3):
		var text := "%s   %s   %d/%d   %s%s" % [str(room["code"]), str(room["host"]), int(room["players"]), int(room["max"]),
				_course_line(str(room["course"])), "  (racing)" if bool(room.get("racing", false)) else ""]
		_add(_button(text, main.net.join.bind(str(room["code"]), main.player_name, main.skin), 54.0))
	_add(_row([
		_button("REFRESH", _refresh_rooms, 54.0),
		_button("BACK", main.show_title, 54.0),
	]))
	_focus(quick)


func _build_lobby() -> void:
	var net: Node = main.net
	_add(_label("ROOM  " + net.code, 46, GOLD))
	if net.reconnecting:
		_add(_label("Reconnecting", 20, Color(0.75, 0.88, 1.0)))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 6)
	for p: Dictionary in net.players:
		var text := str(p["name"])
		if int(p["slot"]) == net.host_slot:
			text += " (host)"
		if bool(p.get("away", false)):
			text += " ..."
		var label := _label(text, 24, GOLD if int(p["slot"]) == net.slot else INK)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var entry := _row([label])
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(entry)
	_add(grid)
	_add(_label("%d/%d" % [net.players.size(), net.max_players], 18, Color(0.75, 0.88, 1.0)))
	_add(_picker(_course_line(main.course_id), _step_course, net.is_host))
	var first: Control
	if net.racing:
		_add(_label("Race in progress", 24, Color(1.0, 0.85, 0.6)))
	elif net.is_host:
		first = _add(_button("START RACE", _start_room_race, 72.0, Color(0.95, 0.5, 0.1)))
		_add(_button("PUBLIC" if net.is_public else "PRIVATE", _toggle_public, 50.0))
	else:
		var host: Dictionary = net.player(net.host_slot)
		_add(_label("Waiting for %s to start..." % str(host.get("name", "the host")), 24, Color(1.0, 0.85, 0.6)))
	var leave := _button("LEAVE", main.leave_room, 54.0)
	_add(leave)
	_focus(first if first else leave)


func _build_results() -> void:
	var mine := -1
	for i in _results.size():
		if int(_results[i]["id"]) == _results_me:
			mine = i
	var heading := "RESULTS"
	if mine == 0:
		heading = "YOU WON!"
	elif mine > 0:
		heading = "%s PLACE" % Hud.ordinal(mine + 1) if float(_results[mine]["time"]) >= 0.0 else "DID NOT FINISH"
	_add(_label(heading, 40, GOLD))
	for i in _results.size():
		var row: Dictionary = _results[i]
		var color := GOLD if i == mine else INK
		var place := _label(str(i + 1), 24, color)
		place.custom_minimum_size.x = 34
		var who := _label(str(row["name"]), 24, color)
		who.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		who.autowrap_mode = TextServer.AUTOWRAP_OFF
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var time := _label(Hud.clock_text(float(row["time"])) if float(row["time"]) >= 0.0 else "DNF", 24, color)
		time.autowrap_mode = TextServer.AUTOWRAP_OFF
		_add(_row([place, who, time]))
	var first: Control
	if main.net.active():
		if main.net.is_host:
			first = _button("RACE AGAIN", main.rematch, 62.0, Color(0.95, 0.5, 0.1))
			_add(_row([first, _button("LOBBY", main.sync.host_lobby)]))
		else:
			var host: Dictionary = main.net.player(main.net.host_slot)
			_add(_label("Waiting for %s..." % str(host.get("name", "the host")), 22, Color(1.0, 0.85, 0.6)))
		var leave := _button("LEAVE", main.leave_room, 54.0)
		_add(leave)
		if first == null:
			first = leave
	else:
		first = _button("RACE AGAIN", main.rematch, 62.0, Color(0.95, 0.5, 0.1))
		_add(_row([first, _button("NEXT COURSE", main.next_course)]))
		_add(_button("MENU", main.show_title, 54.0))
	_focus(first)


func _build_pause() -> void:
	_add(_label("PAUSED" if not main.net.active() else "MENU", 40, GOLD))
	var resume := _button("RESUME", main.set_paused.bind(false), 66.0, Color(0.95, 0.5, 0.1))
	_add(resume)
	if not main.net.active():
		_add(_button("RESTART", main.restart_race))
	_add(_button("BACK TO TRACK", main.reset_racer))
	_add(_button("LEAVE THE ROOM" if main.net.active() else "QUIT TO MENU", main.quit_race))
	_focus(resume)


func _cycle_skin() -> void:
	var at: int = Penguin.SKIN_ORDER.find(main.skin)
	main.set_player(main.player_name, Penguin.SKIN_ORDER[(at + 1) % Penguin.SKIN_ORDER.size()])
	refresh()


func _step_course(step: int) -> void:
	main.set_course(Courses.next_id(main.course_id, step))
	refresh()


func _step_level(step: int) -> void:
	var at: int = main.LEVELS.find(main.level)
	main.set_level(main.LEVELS[posmod(at + step, main.LEVELS.size())])
	refresh()


func _quick() -> void:
	_error = ""
	main.net.quick(main.player_name, main.skin)


func _make_room() -> void:
	_error = ""
	main.net.create(main.player_name, main.skin, main.course_id, false)


func _refresh_rooms() -> void:
	_error = ""
	_rooms_known = false
	main.net.list_rooms()
	refresh()


func _start_room_race() -> void:
	main.sync.host_start(main.course_id, main.level)


func _toggle_public() -> void:
	main.net.set_room({"public": not main.net.is_public})


func _keypad_delete() -> void:
	_keypad_text = _keypad_text.substr(0, maxi(0, _keypad_text.length() - 1))
	refresh()


func _keypad_cancel() -> void:
	show_screen("online" if _keypad_for == "code" else "title")


# ---------------------------------------------------------------- keypad

func _open_keypad(purpose: String) -> void:
	_keypad_for = purpose
	_keypad_text = "" if purpose == "code" else main.player_name.to_upper()
	screen = "keypad"
	refresh()


func _keypad_limit() -> int:
	return 4 if _keypad_for == "code" else 12


func _build_keypad() -> void:
	_add(_label("ROOM CODE" if _keypad_for == "code" else "YOUR NAME", 30, GOLD))
	var shown := _keypad_text
	if _keypad_for == "code":
		shown = _keypad_text.rpad(4, "_")
	_add(_label(shown if shown != "" else " ", 44))
	var keys := CODE_KEYS if _keypad_for == "code" else NAME_KEYS
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for i in keys.length():
		var key := _button(keys[i], _keypad_type.bind(keys[i]), 52.0)
		key.custom_minimum_size.x = 58
		grid.add_child(key)
	_add(grid)
	var done := _button("OK", _keypad_done, 60.0, Color(0.95, 0.5, 0.1))
	done.disabled = _keypad_for == "code" and _keypad_text.length() < 4
	_add(_row([
		_button("DELETE", _keypad_delete, 60.0),
		done,
		_button("CANCEL", _keypad_cancel, 60.0),
	]))


func _keypad_type(letter: String) -> void:
	if _keypad_text.length() < _keypad_limit():
		_keypad_text += letter
		refresh()


func _keypad_done() -> void:
	if _keypad_for == "code":
		if _keypad_text.length() == 4:
			_error = ""
			var code := _keypad_text
			show_screen("online")
			main.net.join(code, main.player_name, main.skin)
	else:
		main.set_player(_keypad_text.capitalize() if _keypad_text == _keypad_text.to_upper() else _keypad_text, main.skin)
		show_screen("title")


## A real keyboard types into the keypad too.
func _unhandled_key_input(event: InputEvent) -> void:
	if screen != "keypad" or not event.is_pressed():
		return
	var key := event as InputEventKey
	if key.keycode == KEY_BACKSPACE:
		_keypad_delete()
	elif key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		_keypad_done()
	elif key.keycode == KEY_ESCAPE:
		_keypad_cancel()
	elif key.unicode > 32:
		var letter := char(key.unicode).to_upper()
		if (CODE_KEYS if _keypad_for == "code" else NAME_KEYS).contains(letter):
			_keypad_type(letter)
	else:
		return
	get_viewport().set_input_as_handled()
