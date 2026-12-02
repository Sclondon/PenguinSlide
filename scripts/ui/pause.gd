extends "res://scripts/ui/screen.gd"
## The pause screen: carry on, back to the track, start again (only on your own), leave, and
## which hand steers. set_state({alone: bool, grand_prix: bool, swapped: bool}).
##
## Carrying on is `back`. Leaving a Grand Prix asks first, because it ends it.

const Dialog := preload("res://scripts/ui/dialog.gd")

signal track_pressed
signal restart_pressed
signal leave_pressed
signal swap_changed(on: bool)

var play: UiButton
var to_track: UiButton
var again: UiButton
var leave: UiButton
var swap: UiButton
var dialog: Dialog

var _state := {}


func build() -> void:
	play = button("play", "i_play", func() -> void: back.emit())
	play.icon_size = 0.50
	play.icon_move = Vector2(6, 0)
	play.label = "RESUME"
	play.label_size = 17.0
	play.snowy = true
	play.snow_at = Vector3(0.62, 0.09, 0.40)
	to_track = button("block_a", "i_track", func() -> void: track_pressed.emit())
	to_track.label = "RESET"
	again = button("block_c", "i_again", func() -> void: restart_pressed.emit())
	again.label = "RESTART"
	leave = button("block_b", "i_leave", _leave)
	leave.label = "LEAVE"
	for part: UiButton in [to_track, again, leave]:
		part.icon_size = 0.62
		part.label_size = 12.0
	swap = button("row_b", "", _swap)
	swap.long = true
	swap.paint = _paint_swap
	dialog = Dialog.new()
	dialog.visible = false
	dialog.answered.connect(_answered)
	dialog.back.connect(_answered.bind(false))
	add_child(dialog)
	first = play


func set_state(state: Dictionary) -> void:
	_state = state.duplicate()
	_answered(false)
	again.visible = state.get("alone", true)
	if state.get("grand_prix", false):
		leave.set_meta("quiet", true)
	swap.queue_redraw()
	measure()


func _parts() -> Array:
	return [play, to_track, leave, swap]


func _leave() -> void:
	if not _state.get("grand_prix", false):
		leave_pressed.emit()
		return
	for part: UiButton in _parts() + [again]:
		part.visible = false
	dialog.ask(["i_leave", "i_cup"])


func _answered(yes: bool) -> void:
	var was := dialog.visible
	dialog.visible = false
	for part: UiButton in _parts():
		part.visible = true
	again.visible = _state.get("alone", true)
	if yes:
		leave_pressed.emit()
	elif was and Kit.keys:
		leave.grab_focus()


func _swap() -> void:
	_state["swapped"] = not _state.get("swapped", false)
	swap.queue_redraw()
	swap_changed.emit(_state["swapped"])


## The two controls themselves, small, on the sides they're on now.
func _paint_swap(on: UiButton) -> void:
	var side := -1.0 if _state.get("swapped", false) else 1.0
	var reach := on.size.x * 0.32
	var k := on.size.y / 156.0
	Kit.piece(on, "dish", Vector2(-side * reach, -3.0 * u), k * 0.80)
	Kit.piece(on, "knob", Vector2(-side * reach, -3.0 * u), k * 0.72)
	Kit.piece(on, "action", Vector2(side * reach, -3.0 * u), k * 0.92)
	Kit.piece(on, "i_tuck", Vector2(side * reach, -4.0 * u), k * 1.0)
	var turn := on.size.y * 0.52
	Kit.fit(on, "i_turn", Rect2(-turn * 0.5, -turn * 0.5 - 2.0 * u, turn, turn))


func arrange() -> void:
	var middle := whole.x * 0.5
	var total := 298.0 if wide else 350.0
	var y := area.position.y + (area.size.y - total) * 0.5
	place(play, middle - 114, y, 228, 120)
	var count := 3 if _state.get("alone", true) else 2
	var each := 92.0
	var gap := 12.0
	var left := middle - (each * count + gap * (count - 1)) * 0.5
	var row := [to_track, again, leave] if count == 3 else [to_track, leave]
	for n in count:
		place(row[n], left + n * (each + gap), y + (124.0 if wide else 142.0), each, 90)
	place(swap, middle - 116, y + (222.0 if wide else 256.0), 232, 76)


func _unhandled_input(event: InputEvent) -> void:
	if not dialog.visible:
		super(event)
