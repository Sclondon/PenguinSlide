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
var _free_mode := ""
var _streaks := 0.0
var _boost_fx := 0.0
var _steer_fx := 0.0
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
	_free_mode = ""
	race = node
	_streaks = 0.0
	_boost_fx = 0.0
	_steer_fx = 0.0
	pad.clear()
	clear_message()
	screen.place_sign.visible = true
	screen.map.visible = true
	screen.place_sign.place = 0
	var ground: Node3D = main.track if main.track != null else main.course
	if ground != null and ground.get_instance_id() != _map_of:
		_map_of = ground.get_instance_id()
		_map = Link.course_map(ground)
		screen.map.set_course(_map)
	_show()


## Shows only touch joystick, action button, and pause (for Summit Brawl & Walkable Lobby Plaza).
func set_free_mode(mode: String) -> void:
	_free_mode = mode
	race = null
	_streaks = 0.0
	_boost_fx = 0.0
	_steer_fx = 0.0
	pad.clear()
	clear_message()
	screen.set_watching(false)
	screen.set_live(true)
	screen.place_sign.visible = false
	screen.lap_sign.visible = false
	screen.map.visible = false
	screen.item.set_item(null)
	screen.speedo.set_speed(-1.0, false)
	screen.steering.set_sliding(mode == "koth")
	screen.steering.set_throw_ahead(false)
	screen.action.set_state("tuck" if mode == "koth" else "jump", false)
	screen.visible = not main.paused


## Takes away the countdown or the finishing place.
func clear_message() -> void:
	screen.clear_finish()


func _process(delta: float) -> void:
	if Input.is_action_just_released("throw"):
		screen.item_key(false)
	elif main.controls.item_key_down():
		screen.item_key(true)
	if not visible:
		return
	if _free_mode != "":
		if screen.visible == main.paused:
			screen.visible = not main.paused
		var held: bool = main.controls.touch_action or Input.is_action_pressed("jump")
		screen.action.set_state("tuck" if _free_mode == "koth" else "jump", held)
		return
	if race == null or not is_instance_valid(race):
		return
	_clock += delta
	var mine: Dictionary = race.mine()
	var want_streaks := 0.0
	var want_boost := 0.0
	var want_steer := 0.0
	if not mine.is_empty() and race.phase == race.Phase.RACING and not bool(mine["finished"]) and not main.paused:
		var node: Node3D = mine["node"]
		if not node.on_foot and not node.locked:
			var speed: float = node.get_speed()
			var speed_part := smoothstep(26.0, 46.0, speed) * 0.72
			var boosting_now := 1.0 if (node.boosting > 0.0 or node.riding) else 0.0
			var surge_part := maxf(float(node.surge) * 0.85, boosting_now)
			want_streaks = clampf(maxf(speed_part, surge_part), 0.0, 1.0)
			want_boost = boosting_now
			want_steer = float(node.steer)
	var before := _streaks
	var rate := 10.0 if want_streaks > _streaks else 4.5
	_streaks = lerpf(_streaks, want_streaks, 1.0 - exp(-rate * delta))
	_boost_fx = lerpf(_boost_fx, want_boost, 1.0 - exp(-8.0 * delta))
	_steer_fx = lerpf(_steer_fx, want_steer, 1.0 - exp(-6.0 * delta))
	if maxf(before, _streaks) > 0.02:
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


## What the big button does next. Holding slides on the belly, letting go hops back to the
## butt (and only jumps at a marked jump).
func _next_action(node: Node3D) -> String:
	if node.waving or (node._flying and not node.on_foot and not node.course.waves_at(node.track_s, node.wave_past).is_empty()):
		return "tuck"
	if not node.grounded and not node.tucked:
		return "trick"
	if node.on_foot:
		var held: bool = node.rev > 0.0 or screen.action.busy()
		return "dive" if held and node.get_speed() > node.dive_min_speed else "jump"
	return "tuck"


## Tapered radial speed lines around the edges of the screen at high speed and on boosts.
func _draw_streaks() -> void:
	if _streaks <= 0.02:
		return
	var size := _board.size
	if size.x < 10.0 or size.y < 10.0:
		return
	var centre := Vector2(size.x * (0.5 - _steer_fx * 0.045), size.y * 0.44)
	var rx := size.x * 0.56
	var ry := size.y * 0.56
	var px := clampf(minf(size.x, size.y) / 720.0, 0.6, 1.8)
	var core_tint := Color(1.0, 1.0, 1.0).lerp(Color(1.0, 0.96, 0.78), _boost_fx * 0.65)
	var edge_tint := Color(0.68, 0.9, 1.0).lerp(Color(1.0, 0.84, 0.42), _boost_fx * 0.55)
	const COUNT := 36
	for k in COUNT:
		var fk := float(k)
		var h1 := fposmod(sin(fk * 12.9898 + 4.1414) * 43758.5453, 1.0)
		var h2 := fposmod(sin(fk * 78.233 + 1.618) * 24634.6345, 1.0)
		var h3 := fposmod(sin(fk * 39.425 + 7.21) * 19283.7465, 1.0)
		var hero := (k % 3) == 0
		# Fade in more lines smoothly as intensity builds so lower speeds feel sleek, not busy.
		if not hero and h3 > _streaks * 1.15:
			continue
		var angle := TAU * (fk + (h1 - 0.5) * 0.55) / float(COUNT)
		var cycle_speed := lerpf(3.4, 6.4, h2) * (1.0 + 0.35 * _boost_fx)
		var t := fposmod(_clock * cycle_speed + h1 * 1.7 + h3, 1.0)
		var fade := sin(t * PI)
		if fade <= 0.02:
			continue
		var dir := Vector2.from_angle(angle)
		var rim := Vector2(dir.x * rx, dir.y * ry)
		var rim_len := rim.length()
		var out := rim / maxf(rim_len, 1.0)
		var perp := Vector2(-out.y, out.x)
		# Elliptical inner clear zone tightens slightly on boosts without covering the penguin.
		var inner_frac := lerpf(0.66, 0.54, _streaks) - 0.05 * _boost_fx + (0.04 if not hero else -0.02)
		var travel := t * t
		var tip_r := rim_len * (inner_frac + 0.52 * travel)
		var streak_len := rim_len * (lerpf(0.28, 0.46, h3) if hero else lerpf(0.18, 0.32, h2)) * (0.85 + 0.3 * _streaks + 0.15 * _boost_fx)
		var tail_r := tip_r + streak_len
		var tip := centre + out * tip_r
		var tail := centre + out * tail_r
		var half_w := (lerpf(3.2, 5.8, h2) if hero else lerpf(1.8, 3.4, h1)) * px * (0.75 + 0.4 * _streaks)
		var alpha := fade * _streaks * (0.48 if hero else 0.34) * (1.0 + 0.25 * _boost_fx)
		if hero:
			var halo_w := half_w * 1.65
			var halo_col := Color(edge_tint.r, edge_tint.g, edge_tint.b, alpha * 0.55)
			_board.draw_colored_polygon(PackedVector2Array([tip, tail + perp * halo_w, tail - perp * halo_w]), halo_col)
		var main_col := Color(core_tint.r, core_tint.g, core_tint.b, minf(alpha, 0.78))
		_board.draw_colored_polygon(PackedVector2Array([tip, tail + perp * half_w, tail - perp * half_w]), main_col)
