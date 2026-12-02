extends CanvasLayer
## Connects the race to its screen (scripts/ui/race.gd): tells it what to show each frame, and
## passes its touches on to controls.gd. The only drawing here is the faint lines for speed.

const RaceScreen := preload("res://scripts/ui/race.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const Features := preload("res://scripts/features.gd")
const Link := preload("res://scripts/ui_link.gd")
const Flags := preload("res://scripts/flags.gd")
const Items := preload("res://scripts/items.gd")

## More laps than this is the dev page's open track, which shows none.
const MOST_LAPS := 99


## Where the controls are, for the dev panel and the tests.
class Pad extends RefCounted:
	var hud: CanvasLayer
	## A new finger that starts on any of these does nothing in the race (the dev panel).
	var keep_off: Array[Rect2] = []:
		set(value):
			keep_off = value
			hud.screen.keep_off = value

	## Middles and sizes, in canvas units. `signs` is how far right the place and lap go.
	func layout(_size := Vector2.ZERO) -> Dictionary:
		var s: RaceScreen = hud.screen
		return {
			"unit": 71.0 * s.u,
			"action": s.action.position + s.action.size * 0.5, "action_r": 66.0 * s.u / 1.25,
			"item": s.item.position + s.item.size * 0.5, "item_r": 45.0 * s.u / 1.15,
			"steer": s.steering.home,
			"pause": s.pause.position + s.pause.size * 0.5, "pause_r": 34.0 * s.u / 1.15,
			"signs": maxf(s.place_sign.position.x + s.place_sign.size.x, s.lap_sign.position.x + s.lap_sign.size.x),
		}

	## Forget every finger, without a jump.
	func clear() -> void:
		hud.screen.let_go()
		if hud.main != null and hud.main.controls != null:
			hud.main.controls.release_all()


var main: Node
var race: Node
var pad: Pad
var screen: RaceScreen
## Use phone sizes, for tests and the `touch` flag. Otherwise it's worked out.
var touch := false:
	set(value):
		touch = value
		Kit.phone = 1 if value else -1

var _board: Control
var _map := {}
var _map_of := 0
var _streaks := 0.0
var _clock := 0.0


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	touch = Flags.value("touch") == "1"
	_board = Control.new()
	_board.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.draw.connect(_draw_streaks)
	add_child(_board)
	screen = RaceScreen.new()
	add_child(screen)
	pad = Pad.new()
	pad.hud = self
	var controls: Node = main.controls
	screen.steered.connect(func(push: Vector2) -> void: controls.touch_stick = push)
	screen.action_pressed.connect(func() -> void:
		controls.touch_action = true
		controls.touch_tap = true)
	screen.action_released.connect(func() -> void: controls.touch_action = false)
	screen.action_cancelled.connect(func() -> void: controls.cancel_action())
	screen.item_used.connect(func() -> void: controls.touch_throw = true)
	screen.item_hold_started.connect(func() -> void:
		controls.touch_throw = true
		controls.item_hold = true)
	screen.item_hold_ended.connect(func() -> void: controls.item_hold = false)
	screen.pause_pressed.connect(func() -> void: main.set_paused(true))
	screen.set_swapped(main.swapped)


func screen_size() -> Vector2:
	return _board.size


func set_race(node: Node) -> void:
	race = node
	_streaks = 0.0
	pad.clear()
	clear_message()
	screen.place_sign.place = 0
	var ground: Node3D = main.track if main.track != null else main.course
	if ground != null and ground.get_instance_id() != _map_of:
		_map_of = ground.get_instance_id()
		_map = Link.course_map(ground)
		screen.map.set_course(_map)
	_show()


## Takes away the countdown or the finishing place.
func clear_message() -> void:
	screen.clear_finish()


func _process(delta: float) -> void:
	if Input.is_action_just_released("throw"):
		screen.item_key(false)
	elif main.controls.item_key_down():
		screen.item_key(true)
	if not visible or race == null or not is_instance_valid(race):
		return
	_clock += delta
	var mine: Dictionary = race.mine()
	var surge: float = 0.0 if mine.is_empty() else mine["node"].surge
	var before := _streaks
	_streaks = lerpf(_streaks, surge, clampf(delta * 8.0, 0.0, 1.0))
	if maxf(before, _streaks) > 0.05:
		_board.queue_redraw()
	if screen.visible == main.paused:
		screen.visible = not main.paused
	_show()


func _show() -> void:
	var mine: Dictionary = race.mine()
	screen.set_watching(mine.is_empty())
	if not _map.is_empty():
		var heads: Array = []
		for r: Dictionary in race.standings():
			heads.append({"at": Link.spot(race, r, _map), "look": Link.look_of(str(r["skin"])), "me": int(r["id"]) == race.my_id})
		screen.map.set_racers(heads)
	var link := ""
	if main.net.reconnecting:
		link = "back"
	elif race.phase == race.Phase.GRID and main.online:
		link = "wait"
	if mine.is_empty():
		screen.show_race({"link": link})
		return
	var node: Node3D = mine["node"]
	var laps: int = race.map.data.laps
	var item: Variant = null
	if Features.item_shown(node.item):
		# once they're out, each is one jelly
		item = Items.icon("jelly" if node.jelly_out else node.item)
		if item == null:
			# a bare board that still works
			item = Items.ICON % Items.TABLE[node.item]["icon"]
	screen.show_race({
		"place": int(mine["place"]),
		"lap": clampi(mine["at"].lap, 1, laps), "laps": laps if laps <= MOST_LAPS else 1,
		"action": _next_action(node), "held": node.tucked or node.rev > 0.0,
		"on_foot": node.on_foot,
		"item": item, "count": node.uses if node.item == "sardines" or node.jelly_out else 0,
		"out": node.jelly_out, "can_throw_ahead": node.jelly_out,
		"hold": node.item == "shark", "riding": node.riding,
		"ride_left": 1.0 - node.ride_age / maxf(0.1, race.items.shark_most) if node.riding else 1.0,
		"ready": 1.0 - race.items.shrink_wait() / race.items.shrink_gap if node.item == "shrimp" else 1.0,
		"link": link,
		"speed": node.get_speed() * 3.6 if _dial_shown(mine) else -1.0, "boost": node.boosting > 0.0,
	})


## Not in the countdown or after the finish, or while the dev panel is open.
func _dial_shown(mine: Dictionary) -> bool:
	if race.phase != race.Phase.RACING or bool(mine["finished"]):
		return false
	return main.dev == null or main.dev.panel == null or not main.dev.panel.open


## What the big button does next. On the waves, it's always the usual tuck, and so it is on
## the new tracks' slides, where letting go only jumps at a marked jump.
func _next_action(node: Node3D) -> String:
	if node.waving or (node._flying and not node.on_foot and not node.course.waves_at(node.track_s, node.wave_past).is_empty()):
		return "tuck"
	if not node.grounded and not node.tucked:
		return "trick"
	if node.tucked:
		return "jump" if race.track == null else "tuck"
	if node.on_foot:
		var held: bool = node.rev > 0.0 or screen.action.busy()
		return "dive" if held and node.get_speed() > node.dive_min_speed else "jump"
	return "tuck"


## Faint lines rushing out from the middle while we are gaining speed.
func _draw_streaks() -> void:
	if _streaks <= 0.05:
		return
	var size := _board.size
	var centre := size * Vector2(0.5, 0.45)
	var reach := size.length() * 0.5
	for k in 18:
		var angle := TAU * (float(k) + 0.3 * sin(float(k) * 7.0)) / 18.0
		var t := fposmod(_clock * 2.2 + float(k) * 0.37, 1.0)
		var out := Vector2.from_angle(angle)
		var start := centre + out * reach * (0.6 + 0.4 * t)
		_board.draw_line(start, start + out * reach * 0.12, Color(1, 1, 1, 0.35 * _streaks * (1.0 - t)), 3.0, true)
