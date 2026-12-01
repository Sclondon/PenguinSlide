extends "res://scripts/ui/screen.gd"
## Our own keys, for a name or a room code, so a phone needs no keyboard. A real keyboard
## types into it too.
##
## open("code" or "name", text). done(text) comes from the tick, and back from the arrow.

signal done(text: String)

const CODE_KEYS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const NAME_KEYS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
const CODE_LONG := 4
const NAME_LONG := 12

var leave: UiButton
var rub: UiButton
var tick: UiButton
var plate: Plate

var _for := "code"
var _text := ""
var _keys: Array[UiButton] = []
var _slots: Array[Plate] = []


func build() -> void:
	plate = Plate.new()
	plate.text_size = 32.0
	plate.text_pad = Vector2(16, 24)
	add_child(plate)
	for n in CODE_LONG:
		var slot := Plate.new()
		slot.board = "block_d"
		slot.long = false
		slot.text_size = 36.0
		slot.text_pad = Vector2(4, 4)
		slot.tilt = [-0.03, 0.02, -0.015, 0.03][n]
		add_child(slot)
		_slots.append(slot)
	leave = back_button()
	rub = button("block_c", "i_rub", _rub)
	rub.set_meta("quiet", true)
	tick = button("wide_b", "i_tick", func() -> void: done.emit(_text))
	open(_for, _text)


func open(what: String, text := "") -> void:
	_for = what
	_text = text
	for key in _keys:
		remove_child(key)
		key.queue_free()
	_keys = []
	for letter in (CODE_KEYS if what == "code" else NAME_KEYS):
		var key := button("key", "", _type.bind(letter))
		key.text = letter
		key.text_size = 27.0
		key.text_pad = Vector2(2, 2)
		key.tilt = 0.05 * sin(_keys.size() * 2.7)
		key.set_meta("quiet", true)
		_keys.append(key)
	first = _keys[0]
	_show()
	measure()


func _allowed() -> String:
	return CODE_KEYS if _for == "code" else NAME_KEYS


func _type(letter: String) -> void:
	if _text.length() < (CODE_LONG if _for == "code" else NAME_LONG):
		_text += letter
		_show()


func _rub() -> void:
	_text = _text.substr(0, maxi(0, _text.length() - 1))
	_show()


func _show() -> void:
	plate.visible = _for == "name"
	plate.set_text(_text)
	for n in _slots.size():
		_slots[n].visible = _for == "code"
		_slots[n].set_text(_text[n] if n < _text.length() else "")
	tick.disabled = _text.length() < (CODE_LONG if _for == "code" else 1)
	tick.focus_mode = Control.FOCUS_NONE if tick.disabled else Control.FOCUS_ALL
	tick.queue_redraw()


func arrange() -> void:
	var x := area.position.x
	var y := area.position.y
	place(leave, x, y, 72, 60)
	var cols := (12 if _for == "name" else 11) if wide else (6 if _for == "name" else 7)
	var rows := int(ceil(_keys.size() / float(cols)))
	var each := Vector2(minf(area.size.x / cols, 60.0), 58.0)
	var top: float
	if wide:
		each.y = minf(60.0, (area.size.y - 152.0) / rows)
		top = y + 72.0
		_put_text(whole.x * 0.5, y, 62.0)
		place(rub, whole.x * 0.5 - 130, area.end.y - 72, 72, 72)
		place(tick, whole.x * 0.5 - 20, area.end.y - 76, 120, 76)
	else:
		var spare := maxf(0.0, area.size.y - 645.0)
		each.y = minf(58.0 + spare * 0.04, 64.0)
		_put_text(whole.x * 0.5, y + 70.0 + spare * 0.2, 74.0)
		place(rub, whole.x * 0.5 - 136, area.end.y - 82, 78, 78)
		place(tick, whole.x * 0.5 - 22, area.end.y - 86, 136, 86)
		top = area.end.y - 98.0 - rows * each.y - spare * 0.15
	var left := (whole.x - each.x * cols) * 0.5
	for n in _keys.size():
		var in_row := mini(cols, _keys.size() - (n / cols) * cols)
		var shift := (cols - in_row) * each.x * 0.5
		place(_keys[n], left + shift + (n % cols) * each.x, top + (n / cols) * each.y, each.x, each.y)


func _put_text(middle: float, y: float, tall: float) -> void:
	place(plate, middle - 140, y + 4, 280, tall - 8.0)
	for n in _slots.size():
		place(_slots[n], middle + (n - 2) * (tall + 4.0) + 2.0, y, tall, tall)


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_pressed():
		return
	var key := event as InputEventKey
	var letter := char(key.unicode).to_upper() if key.unicode > 32 else ""
	if key.keycode == KEY_BACKSPACE:
		_rub()
	elif letter != "" and _allowed().contains(letter):
		_type(letter)
	else:
		return
	# so Enter is the tick next
	if not tick.disabled:
		tick.grab_focus()
	get_viewport().set_input_as_handled()
