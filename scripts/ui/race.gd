extends "res://scripts/ui/screen.gd"
## The race screen. It also looks after the fingers: one can steer while others press.
##
## Give it: show_race(data) whenever anything changes (every frame is fine, it only redraws
## what's different), map.set_course(), map.set_racers(), countdown(), finish(), and
## set_live(false) while paused. See README.md.

const Steering := preload("res://scripts/ui/steering.gd")
const ActionButton := preload("res://scripts/ui/action_button.gd")
const ItemButton := preload("res://scripts/ui/item_button.gd")
const Minimap := preload("res://scripts/ui/minimap.gd")
const BigNumber := preload("res://scripts/ui/number.gd")

signal steered(push: Vector2)
signal action_pressed
signal action_released
## The press was lost: the game should forget it, without jumping.
signal action_cancelled
signal item_used
signal pause_pressed

var place_sign: Plate
var lap_sign: Plate
var pause: UiButton
var map: Minimap
var steering: Steering
var action: ActionButton
var item: ItemButton
var big: BigNumber
var link: Plate

var _live := true
var _swapped := false


func build() -> void:
	place_sign = Plate.new()
	place_sign.board = "place"
	place_sign.long = false
	place_sign.number_size = 0.70
	place_sign.number_move = Vector2(1, 1)
	place_sign.snowy = true
	place_sign.snow_at = Vector3(0.5, 0.10, 0.84)
	add_child(place_sign)
	lap_sign = Plate.new()
	lap_sign.board = "lap"
	lap_sign.long = false
	lap_sign.number_size = 0.60
	lap_sign.number_move = Vector2(-4, -1)
	add_child(lap_sign)
	map = Minimap.new()
	add_child(map)
	pause = button("pause", "i_pause", func() -> void: pause_pressed.emit())
	pause.icon_size = 0.56
	pause.snowy = true
	pause.snow_at = Vector3(0.45, 0.14, 0.72)
	# race keys must not press it
	pause.focus_mode = Control.FOCUS_NONE
	pause.mouse_filter = Control.MOUSE_FILTER_IGNORE
	link = Plate.new()
	link.board = "block_d"
	link.long = false
	link.icon_size = 0.6
	link.visible = false
	add_child(link)
	big = BigNumber.new()
	add_child(big)
	steering = Steering.new()
	steering.moved.connect(func(push: Vector2) -> void: steered.emit(push))
	add_child(steering)
	item = ItemButton.new()
	item.used.connect(func() -> void: item_used.emit())
	add_child(item)
	action = ActionButton.new()
	action.pressed.connect(func() -> void: action_pressed.emit())
	action.released.connect(func() -> void: action_released.emit())
	action.cancelled.connect(func() -> void: action_cancelled.emit())
	add_child(action)
	visibility_changed.connect(let_go)
	get_tree().root.focus_exited.connect(let_go)


func arrange() -> void:
	let_go()
	var top := area.position.y
	var left := area.position.x
	place(place_sign, left, top, 90, 94)
	# beside it on a phone on its side, to leave room for the item button
	if whole.y < 460.0:
		place(lap_sign, left + 92, top + 4, 88, 40)
	else:
		place(lap_sign, left + 1, top + 96, 88, 40)
	place(pause, area.end.x - 58, top, 58, 58)

	# a left-handed player can swap these two ends
	var action_x := area.end.x - 62.0
	var dish_x := left + 76.0
	var side := 1.0
	if _swapped:
		action_x = left + 62.0
		dish_x = area.end.x - 76.0
		side = -1.0
	var action_at := Vector2(action_x, area.end.y - 62.0)
	place(action, action_at.x - 62, action_at.y - 62, 124, 124)
	var item_at := action_at + Vector2(side * 14.0, -62.0 - 12.0 - 45.0)
	place(item, item_at.x - 42, item_at.y - 42, 84, 84)
	place(steering, 0, 0, whole.x, whole.y)
	steering.home = Vector2(dish_x, area.end.y - 76.0) * u
	var half := size.x * 0.5
	steering.zone = Rect2(half if _swapped else 0.0, 0.0, half, size.y)

	# under pause if there's room above the item button, or beside it
	var map_y := top + 58.0 + 12.0
	var item_top := item_at.y - 57.0 if not _swapped else area.end.y - 166.0
	var map_x := area.end.x - 112.0
	var tall := minf(150.0, item_top - map_y)
	if tall < 120.0:
		map_x -= 64.0
		map_y = top
		tall = minf(130.0, item_top - top)
	place(map, map_x, map_y, 110, tall)
	place(link, whole.x * 0.5 - 30, top, 60, 60)
	place(big, 0, whole.y * (0.14 if wide else 0.18), whole.x, 130)
	big.tall = 104.0 if wide else 92.0


## data, all optional:
##   place, lap, laps (laps of 1 or less hides the lap)
##   action: "tuck", "jump", "dive", "trick" or "wave";  held, hold_now: bool
##   on_foot: bool
##   item: any icon or its file, or null;  count: a number to show, or 0;  ready: 0 to 1;
##       out: bool (a tap throws one)
##   can_throw_ahead: bool (pushing up throws one ahead)
##   link: "" (fine), "lost" or "back" (reconnecting), or "wait" (for the others)
func show_race(data: Dictionary) -> void:
	if data.has("place"):
		place_sign.set_number(str(data["place"]))
	if data.has("lap"):
		lap_sign.set_number("%d/%d" % [int(data["lap"]), int(data["laps"])])
		lap_sign.visible = int(data["laps"]) > 1
	if data.has("action"):
		action.set_state(data["action"], data.get("held", false), data.get("hold_now", false))
	if data.has("on_foot"):
		steering.set_sliding(not data["on_foot"])
	if data.has("item"):
		item.set_item(data["item"], int(data.get("count", 0)), float(data.get("ready", 1.0)), data.get("out", false))
	if data.has("can_throw_ahead"):
		steering.set_throw_ahead(data["can_throw_ahead"])
	if data.has("link"):
		var icons := {"lost": "i_lost", "back": "i_link", "wait": "i_bubble"}
		var icon: String = icons.get(data["link"], "")
		if icon != link.icon:
			link.icon = icon
			link.visible = icon != ""
			link.queue_redraw()


## 3, 2, 1, then 0 for GO.
func countdown(number: int) -> void:
	big.show_text(str(number) if number > 0 else "GO", 0.95)


## Your finishing place, until clear_finish() or the next countdown.
func finish(place_now: int) -> void:
	big.show_text(str(place_now), 0.0, "i_flag")


func clear_finish() -> void:
	big.clear()


## Whether the controls work. Turning them off lets go of everything.
func set_live(on: bool) -> void:
	_live = on
	let_go()


## For left-handed players: the two controls change sides.
func set_swapped(on: bool) -> void:
	if on != _swapped:
		_swapped = on
		measure()


## Forgets every finger, without a jump.
func let_go() -> void:
	if steering != null:
		steering.let_go()
	if action != null:
		action.let_go()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		let_go()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var at: Vector2 = (make_input_local(event) as InputEventScreenTouch).position
		if not event.pressed or event.canceled:
			# a finger going up always counts
			steering.lift(event.index)
			action.lift(event.index, event.canceled)
		elif _live and is_visible_in_tree():
			steering.lift(event.index)  # in case it went up without our hearing of it
			action.lift(event.index, true)
			_press(event.index, at)
	elif event is InputEventScreenDrag and _live and is_visible_in_tree():
		var at: Vector2 = (make_input_local(event) as InputEventScreenDrag).position
		steering.drag(event.index, at)
		action.drag(event.index, at)


func _press(finger: int, at: Vector2) -> void:
	if at.distance_to(pause.position + pause.size * 0.5) < 34.0 * u:
		pause_pressed.emit()
	elif item.press(at):
		pass
	elif not action.press(finger, at):
		steering.press(finger, at)


## Keys and gamepads are the game's own during a race.
func _unhandled_input(_event: InputEvent) -> void:
	pass
