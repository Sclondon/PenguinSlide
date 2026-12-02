extends BaseButton
## A carved board you press. It sinks and springs back, and a wool loop goes round it when
## it's picked (coral and cream) or has the keyboard's focus (blue and cream). Nothing waits
## for that: it acts straight away.
##
##   board   a piece name, or "" for nothing behind it
##   icon    a piece name, such as "i_play"
##   long    the board stretches (see Kit.board)

const Kit := preload("res://scripts/ui/kit.gd")
const Loop := preload("res://scripts/ui/loop.gd")
const DOWN := 0.05
const BACK := 0.18

var board := "block_a"
var icon := ""
var icon_size := 0.62
var icon_move := Vector2.ZERO
var long := false
var text := ""
var text_size := 22.0
var text_color := Kit.DARK
var text_side := 0
## Room left for something else, at the left and right of the text (points).
var text_pad := Vector2(12.0, 12.0)
## Crisp outlined label (bottom strip when paired with an icon/paint, or centred when alone).
var label := ""
var label_size := 15.0
var label_color := Kit.PALE
var label_edge := Kit.DARK
var snowy := false
## Where the snow sits: its middle, its top and its width, as parts of the size.
var snow_at := Vector3(0.5, 0.12, 0.8)
var tilt := 0.0
var u := 1.0
## How far outside the button its loop goes (points).
var loop_room := -2.0
## Called as paint.call(button) after the board, with the middle of the button at zero.
var paint := Callable()

var _pick := Loop.new()
var _focus := Loop.new()
var _sunk := 0.0


func _init() -> void:
	action_mode = ACTION_MODE_BUTTON_RELEASE
	focus_mode = Control.FOCUS_ALL
	set_process(false)


func _ready() -> void:
	for change: Signal in [button_down, button_up, focus_entered, focus_exited, mouse_entered, mouse_exited]:
		change.connect(wake)


func _notification(what: int) -> void:
	# a press never outlives its screen
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_inside_tree():
		_sunk = 0.0
		wake()


func wake() -> void:
	set_process(true)
	queue_redraw()


func set_picked(on: bool, at_once := false) -> void:
	if _pick.set_on(on, at_once):
		wake()


func is_picked() -> bool:
	return _pick.on


func is_down() -> bool:
	return not disabled and get_draw_mode() in [DRAW_PRESSED, DRAW_HOVER_PRESSED]


func _process(delta: float) -> void:
	var want := 1.0 if is_down() else 0.0
	_sunk = move_toward(_sunk, want, delta / (DOWN if want > 0.0 else BACK))
	_focus.set_on(Kit.keys and has_focus())
	var busy := _pick.move(delta)
	busy = _focus.move(delta) or busy
	if not busy and _sunk == want:
		set_process(false)
	queue_redraw()


## How far it's pressed in, going a little past level on the way back.
func sink() -> float:
	return _sunk if is_down() else _sunk * _sunk - sin(_sunk * PI) * 0.35


func _draw() -> void:
	var s := sink()
	var middle := size * 0.5
	draw_set_transform(middle + Vector2(0.0, s * 3.0 * u), tilt - s * 0.02, Vector2.ONE * (1.0 - 0.06 * s))
	var box := Rect2(-middle, size)
	var tint := Kit.OFF if disabled else Color.WHITE
	if board != "" and long:
		Kit.board(self, board, box, tint)
	elif board != "":
		Kit.fit(self, board, box, tint)
	if snowy:
		Kit.snow_on(self, box.position.x + size.x * snow_at.x, box.position.y + size.y * snow_at.y, size.x * snow_at.z, u)
	if icon != "":
		var has_lbl := label != ""
		var room := size * (icon_size * (0.74 if has_lbl else 1.0))
		var lift := -9.0 * u if has_lbl else -2.0 * u
		Kit.fit(self, icon, Rect2(icon_move * u - room * 0.5 + Vector2(0, lift), room), tint)
	if text != "":
		var inner := Rect2(box.position + Vector2(text_pad.x * u, -2.0 * u), size - Vector2((text_pad.x + text_pad.y) * u, 0.0))
		Kit.write(self, text, inner, text_size * u, text_color, text_side)
	if paint.is_valid():
		paint.call(self)
	if label != "":
		var has_art := icon != "" or paint.is_valid()
		var lbox := Rect2(box.position.x + 8.0 * u, box.position.y + size.y * 0.60, size.x - 16.0 * u, size.y * 0.36) if has_art else Rect2(box.position.x + 8.0 * u, box.position.y + 4.0 * u, size.x - 16.0 * u, size.y - 8.0 * u)
		Kit.write(self, label, lbox, label_size * u, label_color, 0, label_edge)
	_pick.draw(self, box.grow(loop_room * u), u)
	_focus.draw(self, box.grow((loop_room - (7.0 if _pick.part > 0.0 else 0.0)) * u), u, "cord_focus", 8.0)
