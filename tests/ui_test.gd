extends SceneTree
## Fake fingers, keys and a gamepad on every UI screen. Needs a real window (headless moves
## touches out of place):
##
##     godot --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 \
##         -s res://tests/ui_test.gd

const Preview := preload("res://tests/ui_preview.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const MENUS: Array[String] = ["title:1", "wardrobe:1", "course", "friends", "lobby", "lobby:1", "pause", "pause:1",
	"results", "results:1", "keypad", "grand_prix", "grand_prix:1", "dialog"]
const SIZES: Array[Vector2i] = [Vector2i(390, 844), Vector2i(360, 640), Vector2i(844, 390), Vector2i(1152, 648)]

var failed := 0
var heard: Array = []
var screen: Control


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, ("  (" + detail + ")") if detail != "" and not ok else ""])


func _initialize() -> void:
	_run.call_deferred()


func frames(count := 3) -> void:
	for k in count:
		await process_frame


func resize(size: Vector2i) -> void:
	root.size = size
	root.content_scale_size = Vector2i(648, 1152) if size.y > size.x else Vector2i(1152, 648)
	Kit.phone = 0 if size.x > 1000 else 1
	await frames(4)


func open(what: String) -> void:
	if screen != null:
		screen.queue_free()
		await frames(2)
	Kit.keys = false
	heard = []
	screen = Preview.make(what)
	root.add_child(screen)
	await frames(4)
	for found: Dictionary in screen.get_signal_list():
		var script: Script = screen.get_script()
		var ours := false
		while script != null:
			for own: Dictionary in script.get_script_signal_list():
				ours = ours or own["name"] == found["name"]
			script = script.get_base_script()
		if not ours:
			continue
		var name: String = found["name"]
		match (found["args"] as Array).size():
			0: screen.connect(name, func() -> void: heard.append([name]))
			1: screen.connect(name, func(a: Variant) -> void: heard.append([name, a]))
			_: screen.connect(name, func(a: Variant, b: Variant) -> void: heard.append([name, a, b]))


func touch(finger: int, at: Vector2, down: bool, cancelled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = root.get_final_transform() * at
	event.pressed = down
	event.canceled = cancelled
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await frames(2)


func move(finger: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = finger
	event.position = root.get_final_transform() * at
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await frames(2)


func key(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await frames(2)


func pad_button(which: JoyButton) -> void:
	for down: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = which
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await frames(2)


func names() -> Array:
	return heard.map(func(entry: Array) -> String: return entry[0])


func middle(part: Control) -> Vector2:
	return part.get_global_rect().get_center()


func buttons() -> Array:
	return screen.find_children("*", "BaseButton", true, false).filter(func(b: BaseButton) -> bool:
		return b.is_visible_in_tree() and not b.disabled and b.focus_mode == Control.FOCUS_ALL)


func _run() -> void:
	await resize(SIZES[0])
	await _test_places()
	await _test_race()
	await _test_holding()
	for what in MENUS:
		if ResourceLoader.exists("res://scripts/ui/%s.gd" % what.split(":")[0]):
			await _test_menu(what)
	await _test_details()
	await _test_layouts()
	print("RESULT  %s" % ("all passed" if failed == 0 else "%d failed" % failed))
	quit(failed)


# ---------------------------------------------------------------- places

func _test_places() -> void:
	await open("race")
	var boards := ["place_gold", "place_silver", "place_bronze", "place", "place", "place", "place", "place"]
	var sign: Control = screen.place_sign
	var bad: Array = []
	for size in SIZES:
		await resize(size)
		var first_size := sign.size
		for n in range(1, 9):
			screen.show_race({"place": n})
			await frames(1)
			if sign.place != n or sign.board != boards[n - 1] or sign.size != first_size:
				bad.append([size, n, sign.board, sign.size])
			var art: Vector2 = Kit.size_of("p_%d" % n) * (sign.size.y * sign.number_size / 72.0)
			if art.x > sign.size.x or art.y / sign.u < 66.0 or Kit.size_of(sign.board) != Kit.size_of("place"):
				bad.append([size, n, art / sign.u])
	check("places: all eight have their own letters and gilding, on a sign that's always the same size", bad.is_empty(), str(bad.slice(0, 3)))
	await resize(SIZES[0])
	# the middle of a bump: another change mustn't start it again
	sign.set_place(4)
	sign._bump = 0.0
	screen.show_race({"place": 3})
	sign._bump = 0.4
	screen.show_race({"place": 2})
	screen.show_race({"place": 1})
	check("places: quick changes show the latest, and share one bump", sign.place == 1 and sign.board == "place_gold" and is_equal_approx(sign._bump, 0.4))
	sign._process(0.2)
	check("places: the bump is over in 0.2 s", sign._bump <= 0.0)
	screen.finish(3)
	check("places: the finish shows a place, and clears", screen.big.place == 3)
	screen.countdown(3)
	check("places: the countdown is still a plain number", screen.big.place == 0 and screen.big.text == "3")
	screen.clear_finish()
	check("places: the lap is still a plain number", screen.lap_sign.place == 0 and screen.lap_sign.number == "2/3")
	for what: String in ["results", "grand_prix"]:
		await open(what)
		var leads: Array = screen._rows.map(func(row: Control) -> int: return row.lead)
		check("places: %s lists 1st to 8th" % what, leads == [1, 2, 3, 4, 5, 6, 7, 8], str(leads))


# ---------------------------------------------------------------- the race

func _test_race() -> void:
	await open("race")
	var u: float = screen.u
	var action := middle(screen.action)
	var item := middle(screen.item)
	var steer: Vector2 = Vector2(90, 560) * u

	await touch(0, steer, true)
	check("race: a thumb lands anywhere on its side without a push", names() == ["steered"] and heard[0][1] == Vector2.ZERO, str(heard))
	heard = []
	await move(0, steer + Vector2(40, 0) * u)
	check("race: 40 points right is a full push", heard.size() == 1 and (heard[0][1] as Vector2).is_equal_approx(Vector2(1, 0)), str(heard))
	heard = []
	await touch(1, action, true)
	await touch(2, item, true)
	await touch(2, item, false)
	check("race: the action and an item with other fingers, once each", names() == ["action_pressed", "item_used"], str(heard))
	check("race: steering carries on meanwhile", screen.steering.busy())
	heard = []
	await move(0, steer + Vector2(40, 40) * u)
	check("race: it still moves, down is the brake", names() == ["steered"] and (heard[0][1] as Vector2).y > 0.6, str(heard))
	heard = []
	await touch(1, action, false)
	check("race: letting go of the action says so once", names() == ["action_released"], str(heard))
	heard = []
	await touch(0, steer, false)
	check("race: letting go of the steering centres it", names() == ["steered"] and heard[0][1] == Vector2.ZERO and not screen.steering.busy(), str(heard))

	heard = []
	await touch(0, action, true)
	await move(0, action + Vector2(-40, -10) * u)
	check("race: a small slide keeps the press", names() == ["action_pressed"], str(heard))
	await move(0, action + Vector2(-150, -10) * u)
	await touch(0, action + Vector2(-150, -10) * u, false)
	check("race: sliding off cancels it, once", names() == ["action_pressed", "action_cancelled"], str(heard))

	heard = []
	await touch(0, steer, true)
	await move(0, steer + Vector2(-60, 0) * u)
	await touch(1, action, true)
	heard = []
	screen.set_live(false)
	await frames()
	check("race: pausing lets go of both", names() == ["steered", "action_cancelled"] and heard[0][1] == Vector2.ZERO, str(heard))
	heard = []
	await touch(0, steer, false)
	await touch(1, action, false)
	await touch(0, action, true)
	await touch(0, action, false)
	check("race: nothing happens while paused, or when those fingers lift", heard.is_empty(), str(heard))
	screen.set_live(true)

	await touch(0, steer, true)
	await move(0, steer + Vector2(60, 0) * u)
	await touch(1, action, true)
	heard = []
	screen.visible = false
	await frames()
	check("race: hiding the screen lets go of both", "action_cancelled" in names() and not screen.steering.busy() and not screen.action.busy(), str(heard))
	await touch(0, steer, false)
	await touch(1, action, false)
	screen.visible = true
	await frames()

	await touch(1, action, true)
	heard = []
	await resize(SIZES[2])
	check("race: turning the phone lets go", names() == ["action_cancelled"], str(heard))
	await touch(1, action, false)
	await resize(SIZES[0])
	u = screen.u

	await touch(0, action, true)
	heard = []
	await touch(0, action, false, true)
	check("race: a touch the phone takes away cancels", names() == ["action_cancelled"], str(heard))
	heard = []
	await touch(3, action, true)
	await touch(3, action, true)
	check("race: a lost lift can't jam the button", names() == ["action_pressed", "action_cancelled", "action_pressed"], str(heard))
	await touch(3, action, false)

	heard = []
	await touch(0, middle(screen.pause), true)
	await touch(0, middle(screen.pause), false)
	check("race: pause, once", names() == ["pause_pressed"], str(heard))

	for state: String in ["jump", "dive", "trick", "wave", ""]:
		screen.show_race({"action": state, "hold_now": true})
		check("race: \"%s\" shows %s" % [state, screen.action.state], screen.action.state == (state if state in ["jump", "dive", "trick"] else "tuck")
				and Kit.Atlas.PIECES.has("i_" + screen.action.state))
	check("race: the wave picture is gone", not Kit.Atlas.PIECES.has("i_wave"))

	heard = []
	screen.show_race({"item": Preview.icon("shrimp"), "ready": 0.5})
	await frames()
	await touch(0, item, true)
	await touch(0, item, false)
	check("race: an item that isn't ready can't be used, and doesn't press anything else", heard.is_empty(), str(heard))
	screen.show_race({"item": null})
	await frames()
	check("race: no item, no button", not screen.item.visible)
	heard = []
	screen.show_race({"item": "res://models/items/not_made_yet.png"})
	await frames()
	await touch(0, item, true)
	await touch(0, item, false)
	check("race: an item whose picture is missing still works", screen.item.visible and names() == ["item_used"], str(heard))
	screen.show_race({"item": "res://models/items/icon_squid.png", "count": 2})
	await frames()
	check("race: an icon can be given as its file", screen.item._picture != null and screen.item.count == 2)
	heard = []
	screen.show_race({"item": Preview.jelly(), "count": 3, "out": true, "can_throw_ahead": true})
	await frames()
	await touch(0, steer, true)
	await move(0, steer + Vector2(0, -40) * u)
	await touch(1, item, true)
	await touch(1, item, false)
	check("race: with jellies out, up is still only a push, and each tap is one use", names() == ["steered", "steered", "item_used"]
			and (heard[1][1] as Vector2).is_equal_approx(Vector2(0, -1)) and screen.item.out and screen.steering.can_throw_ahead, str(heard))
	await touch(0, steer, false)
	screen.show_race({"item": "", "can_throw_ahead": false})
	await frames()
	check("race: the jelly mark goes away", not screen.steering.can_throw_ahead)
	check("race: an empty name is no item", not screen.item.visible)

	screen.set_swapped(true)
	await frames()
	heard = []
	await touch(0, Vector2(300, 560) * u, true)
	await touch(1, middle(screen.action), true)
	check("race: swapped, the sides change over", screen.steering.busy() and screen.action.busy() and middle(screen.action).x < screen.size.x * 0.5, str(heard))
	await touch(0, Vector2(300, 560) * u, false)
	await touch(1, middle(screen.action), false)
	heard = []
	await touch(0, Vector2(90, 400) * u, true)
	check("race: swapped, the other side doesn't steer", heard.is_empty() and not screen.steering.busy(), str(heard))
	await touch(0, Vector2(90, 400) * u, false)

	heard = []
	await key(KEY_RIGHT)
	await key(KEY_ENTER)
	await pad_button(JOY_BUTTON_A)
	check("race: keys and the gamepad are left to the game", heard.is_empty() and root.gui_get_focus_owner() == null, str(heard))

	for size in SIZES:
		for swapped: bool in [false, true]:
			await resize(size)
			screen.show_race({"item": Preview.icon("sardines"), "count": 3})
			screen.set_swapped(swapped)
			await frames()
			_check_race_gaps("race %s%s" % [size, " swapped" if swapped else ""])
	screen.set_swapped(false)
	await resize(SIZES[0])


## The shark: held, not tapped.
func _test_holding() -> void:
	await open("race")
	var u: float = screen.u
	var start := {"item": Preview.shark(), "hold": true}
	var ride := {"item": Preview.shark(), "hold": true, "riding": true, "ride_left": 0.8}
	screen.show_race(start)
	await frames()
	var item := middle(screen.item)
	var action := middle(screen.action)
	var steer: Vector2 = Vector2(90, 560) * u
	var pair := ["item_hold_started", "item_hold_ended"]

	await touch(0, steer, true)
	await move(0, steer + Vector2(40, 0) * u)
	await touch(1, item, true)
	heard = heard.filter(func(e: Array) -> bool: return e[0] != "steered")
	check("holding: one start, and it isn't a tap", names() == ["item_hold_started"], str(heard))
	heard = []
	screen.show_race(ride)
	await frames()
	check("holding: the ride lets go of the steering", names() == ["steered"] and heard[0][1] == Vector2.ZERO and not screen.steering.busy(), str(heard))
	heard = []
	await move(0, steer + Vector2(-20, 0) * u)
	await touch(2, action, true)
	await touch(2, action, false)
	await touch(2, item, true)
	await touch(2, item, false)
	await move(1, item + Vector2(-200, 150) * u)
	for part: float in [0.6, 0.4, 0.2]:
		ride["ride_left"] = part
		screen.show_race(ride)
		await frames()
	check("holding: the other controls and a second finger do nothing, and a thumb can slide off", heard.is_empty() and screen.item.holding(), str(heard))
	check("holding: the others look switched off", screen.steering.modulate.v < 0.7 and screen.action.modulate.v < 0.7 and screen.pause.modulate == Color.WHITE)
	await touch(1, item, false)
	check("holding: lifting says so once", names() == ["item_hold_ended"], str(heard))
	heard = []
	screen.show_race({"item": null})
	await frames()
	check("holding: afterwards a resting thumb steers again, from no push", screen.steering.busy() and names() == ["steered"] and heard[0][1] == Vector2.ZERO, str(heard))
	heard = []
	await move(0, steer + Vector2(20, 0) * u)
	check("holding: and it works at once", names() == ["steered"] and (heard[0][1] as Vector2).x > 0.9, str(heard))
	await touch(0, steer, false)

	# every other way it can end
	for way: String in ["time", "item gone", "taken away", "paused", "focus", "turned", "hidden", "lost lift"]:
		screen.show_race({"item": null})
		screen.show_race(start)
		await frames()
		item = middle(screen.item)
		heard = []
		await touch(1, item, true)
		ride["ride_left"] = 0.5
		screen.show_race(ride)
		match way:
			"time": screen.show_race({"item": Preview.icon("squid")})
			"item gone": screen.show_race({"item": null})
			"taken away": await touch(1, item, false, true)
			"paused":
				screen.set_live(false)
				screen.set_live(true)
			"focus": screen.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
			"turned":
				await resize(SIZES[2])
				await resize(SIZES[0])
			"hidden":
				screen.visible = false
				await frames()
				screen.visible = true
			"lost lift":
				# the same finger comes down somewhere else
				await touch(1, Vector2(300, 300) * u, true)
		await frames()
		await touch(1, item, false)
		check("holding: %s ends it, once" % way, names() == pair and not screen.item.holding(), str(heard))
	heard = []
	screen.show_race(start)
	await touch(1, item, true)
	screen.show_race(ride)
	await touch(2, middle(screen.pause), true)
	await touch(2, middle(screen.pause), false)
	check("holding: pause still works", names() == ["item_hold_started", "pause_pressed"], str(heard))
	await touch(1, item, false)
	screen.show_race({"item": null})

	# keys and the gamepad come from the game, and work like a finger
	screen.show_race(start)
	heard = []
	screen.item_key(true)
	screen.show_race(ride)
	await touch(1, item, true)
	await touch(1, item, false)
	check("holding: a key holds it, and a finger doesn't end that", names() == ["item_hold_started"], str(heard))
	screen.item_key(false)
	check("holding: letting the key go ends it", names() == pair, str(heard))
	screen.show_race({"item": null})
	screen.show_race(start)
	heard = []
	screen.item_key(true)
	screen.set_live(false)
	screen.item_key(false)
	screen.item_key(true)
	check("holding: pausing ends a key's hold, and keys do nothing while paused", names() == pair, str(heard))
	screen.set_live(true)
	screen.show_race({"item": Preview.icon("squid")})
	heard = []
	screen.item_key(true)
	screen.item_key(false)
	check("holding: a key uses any other item once", names() == ["item_used"], str(heard))

	# tap to start and tap to stop
	check("holding: tapping to hold is off at first", not screen.item.tap_to_hold)
	screen.set_tap_to_hold(true)
	for way: String in ["finger", "key"]:
		screen.show_race({"item": null})
		screen.show_race(start)
		heard = []
		for step in 2:
			if way == "finger":
				await touch(0, item, true)
				await touch(0, item, false)
			else:
				screen.item_key(true)
				screen.item_key(false)
			if step == 0:
				check("holding: a %s's first tap keeps it going" % way, names() == ["item_hold_started"] and screen.item.holding(), str(heard))
				screen.show_race(ride)
		check("holding: a %s's second tap stops it" % way, names() == pair, str(heard))
	screen.show_race({"item": null})
	screen.show_race(start)
	heard = []
	await touch(0, item, true)
	await touch(0, item, false)
	screen.show_race(ride)
	screen.show_race({"item": null})
	screen.show_race(start)
	await touch(0, item, true)
	await touch(0, item, false)
	check("holding: after a ride runs out, the next tap starts a new one", names() == pair + ["item_hold_started"], str(heard))
	screen.let_go()
	screen.set_tap_to_hold(false)

	for size in SIZES:
		for swapped: bool in [false, true]:
			await resize(size)
			screen.set_swapped(swapped)
			screen.show_race(ride)
			await frames()
			# the ring reaches 58 points from the middle
			var at: Vector2 = screen.item.position + screen.item.size * 0.5
			var ring := Rect2(at - Vector2(58, 58) * screen.u, Vector2(116, 116) * screen.u)
			var over := not Rect2(screen.area.position * screen.u, screen.area.size * screen.u).grow(1.0).encloses(ring)
			over = over or at.distance_to(screen.action.position + screen.action.size * 0.5) < 114.0 * screen.u
			over = over or ring.intersects(Rect2(screen.map.position, screen.map.size)) or ring.intersects(Rect2(screen.lap_sign.position, screen.lap_sign.size))
			check("holding %s%s: the ring is on the screen and clear of the rest" % [size, " swapped" if swapped else ""], not over, str(ring))
	screen.set_swapped(false)
	await resize(SIZES[0])


func _check_race_gaps(label: String) -> void:
	var u: float = screen.u
	var action: Vector2 = screen.action.position + screen.action.size * 0.5
	var item: Vector2 = screen.item.position + screen.item.size * 0.5
	var pause: Vector2 = screen.pause.position + screen.pause.size * 0.5
	var dish: Vector2 = screen.steering.home
	var gaps := {
		"action and item": action.distance_to(item) - (screen.ActionButton.HIT + screen.ItemButton.HIT) * u,
		"item and pause": item.distance_to(pause) - (screen.ItemButton.HIT + 34.0) * u,
		"action and dish": action.distance_to(dish) - (screen.ActionButton.HIT + 78.0) * u,
		"item and dish": item.distance_to(dish) - (screen.ItemButton.HIT + 78.0) * u,
	}
	var worst := ""
	for pair: String in gaps:
		if gaps[pair] < 0.0:
			worst += "%s %.0f " % [pair, gaps[pair] / u]
	check(label + ": the controls' touch areas don't meet", worst == "", worst)
	var map: Rect2 = Rect2(screen.map.position, screen.map.size)
	var parts := {
		"item": Rect2(screen.item.position, screen.item.size), "pause": Rect2(screen.pause.position, screen.pause.size),
		"place": Rect2(screen.place_sign.position, screen.place_sign.size), "dish": Rect2(dish - Vector2(78, 78) * u, Vector2(156, 156) * u),
		"lap": Rect2(screen.lap_sign.position, screen.lap_sign.size), "action": Rect2(screen.action.position, screen.action.size)}
	var over := ""
	for part: String in parts:
		if part != "pause" and map.intersects(parts[part]):
			over += part + " "
	for a: String in ["place", "lap"]:
		for b: String in ["item", "dish", "action"]:
			if (parts[a] as Rect2).intersects(parts[b]):
				over += a + "/" + b + " "
	check(label + ": nothing overlaps", over == "", over)


# ---------------------------------------------------------------- the menus

func _test_menu(what: String) -> void:
	await open(what)
	var count := buttons().size()
	var bad: Array = []
	for n in count:
		await open(what)
		var button: BaseButton = buttons()[n]
		var at := middle(button)
		# off it, then on it
		await touch(0, at, true)
		await move(0, Vector2(-50, -50))
		await touch(0, Vector2(-50, -50), false)
		if not heard.is_empty():
			bad.append("slid off %d: %s" % [n, heard])
		heard = []
		await touch(0, at, true)
		await touch(0, at, false)
		if heard.size() > 1:
			bad.append("tapped %d: %s" % [n, heard])
		elif heard.is_empty() and not _quiet(what, button):
			bad.append("tapped %d (%s %s): nothing" % [n, button.board, button.icon])
	check("%s: each of its %d buttons acts once, and not after sliding off" % [what, count], bad.is_empty(), str(bad.slice(0, 4)))

	await open(what)
	var held: BaseButton = buttons()[0]
	var spot := middle(held)
	await touch(0, spot, true)
	screen.visible = false
	await frames()
	await touch(0, spot, false)
	screen.visible = true
	await frames()
	check("%s: changing screens drops a press" % what, heard.is_empty() and not held.is_down(), str(heard))

	await open(what)
	await key(KEY_DOWN)
	var owner := root.gui_get_focus_owner()
	check("%s: the first key shows where you are" % what, owner != null and owner == screen.first and heard.is_empty())
	var seen := {}
	var look: Array = [screen.first]
	while not look.is_empty():
		var now: Control = look.pop_back()
		if now == null or seen.has(now):
			continue
		seen[now] = true
		for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			look.append(now.find_valid_focus_neighbor(side))
	var missed := buttons().filter(func(b: BaseButton) -> bool: return not seen.has(b))
	check("%s: the arrows can reach all %d buttons" % [what, buttons().size()], missed.is_empty(),
			str(missed.map(func(b: BaseButton) -> String: return "%s %s %s" % [b.board, b.icon, b.text])))

	for n in count:
		for way: String in ["key", "gamepad"]:
			await open(what)
			await key(KEY_DOWN)
			var button: BaseButton = buttons()[n]
			button.grab_focus()
			await frames()
			heard = []
			if way == "key":
				await key(KEY_ENTER)
			else:
				await pad_button(JOY_BUTTON_A)
			if heard.size() > 1 or (heard.is_empty() and not _quiet(what, button)):
				bad.append("%s on %d: %s" % [way, n, heard])
	check("%s: Enter and the gamepad's A press each one once" % what, bad.is_empty(), str(bad.slice(0, 4)))

	await open(what)
	await key(KEY_DOWN)
	heard = []
	await key(KEY_ESCAPE)
	check("%s: Escape goes back once" % what, names() == ["back"], str(heard))


## Presses that only change the screen itself, or choose what's already chosen.
func _quiet(what: String, button: BaseButton) -> bool:
	return button.has_meta("quiet") or (button.is_picked() and not (what.begins_with("wardrobe") and button.size.y > 70.0 * screen.u))


func tap(part: Control) -> void:
	await touch(0, middle(part), true)
	await touch(0, middle(part), false)


## What the buttons say, where pressing them once isn't enough to tell.
func _test_details() -> void:
	await open("pause:1")
	await tap(screen.leave)
	check("pause: leaving a Grand Prix asks first", screen.dialog.visible and heard.is_empty() and buttons().size() == 2, str(heard))
	await tap(screen.dialog.no)
	check("pause: the cross goes back to the buttons", not screen.dialog.visible and heard.is_empty() and buttons().size() == 5, str(heard))
	await tap(screen.leave)
	await key(KEY_ESCAPE)
	check("pause: Escape does the same, and doesn't unpause", not screen.dialog.visible and heard.is_empty(), str(heard))
	await tap(screen.leave)
	await tap(screen.dialog.yes)
	check("pause: the tick leaves, once", names() == ["leave_pressed"], str(heard))
	heard = []
	await tap(screen.swap)
	await tap(screen.swap)
	check("pause: the switch says which way it is now", heard == [["swap_changed", true], ["swap_changed", false]], str(heard))

	await open("keypad")
	screen.open()
	await frames()
	heard = []
	for code: Key in [KEY_K, KEY_7, KEY_X, KEY_BACKSPACE, KEY_Q, KEY_2]:
		var event := InputEventKey.new()
		event.keycode = code
		event.unicode = 0 if code == KEY_BACKSPACE else int(code)
		event.pressed = true
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await frames(2)
	await key(KEY_ENTER)
	check("keypad: a real keyboard types, and Enter is the tick", heard == [["done", "K7Q2"]], str(heard))

	await open("title")
	check("title: the name can't be pressed, or have the focus", screen.name_sign.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and screen.name_sign.focus_mode == Control.FOCUS_NONE and screen.name_sign.text == "Pebble")
	heard = []
	await tap(screen.name_sign)
	screen.set_player_name("  ")
	check("title: nobody signed in is a guest, and tapping the name does nothing", screen.name_sign.text == "Guest" and heard.is_empty(), str(heard))

	await open("wardrobe")
	var row: Array = screen._rows[1]["buttons"]
	check("wardrobe: no empty places", row.size() == 3 and screen._rows[2]["buttons"].size() == 3)
	await tap(row[1]["button"])
	await tap(row[1]["button"])
	check("wardrobe: putting goggles on, then taking them off", heard.size() == 2 and heard[0][1]["head"] == "goggles" and heard[1][1]["head"] == ""
			and heard[0][1]["body"] == "scarf", str(heard))
	var before: float = screen.stage.model.rotation.y
	var at := middle(screen.stage)
	await touch(0, at, true)
	for k in 5:
		await move(0, at + Vector2(20 * k, 0))
	await touch(0, at + Vector2(80, 0), false)
	check("wardrobe: dragging turns the penguin", absf(screen.stage.model.rotation.y - before) > 0.2, str(screen.stage.model.rotation.y - before))

	await open("lobby:1")
	await tap(screen.ready_button)
	check("lobby: pressing ready again takes it back", heard == [["ready_changed", false]], str(heard))
	await open("lobby")
	await tap(screen.door)
	check("lobby: the door says what it should change to", heard == [["open_changed", false]], str(heard))
	await open("friends")
	await tap(screen._rows[2])
	check("friends: a room gives its own code", heard == [["room_pressed", "ABC4"]], str(heard))
	await open("course")
	await tap(screen.levels._fish[2])
	check("course: the third fish is level 3", heard == [["level_picked", 3]] and screen.levels.level == 3, str(heard))


# ---------------------------------------------------------------- sizes

func _test_layouts() -> void:
	for size in SIZES:
		await resize(size)
		var bad: Array = []
		for what in MENUS:
			if not ResourceLoader.exists("res://scripts/ui/%s.gd" % what.split(":")[0]):
				continue
			await open(what)
			var found := buttons()
			var to_px := root.get_final_transform().get_scale().x
			var edge := Rect2(Vector2.ZERO, screen.size).grow(1.0)
			for k in found.size():
				var box: Rect2 = found[k].get_global_rect()
				if minf(box.size.x, box.size.y) * to_px < 47.9:
					bad.append("%s: %s %s is %d px" % [what, found[k].icon, found[k].text, minf(box.size.x, box.size.y) * to_px])
				if not edge.encloses(box):
					bad.append("%s: %s %s is off the screen" % [what, found[k].icon, found[k].text])
				for j in range(k + 1, found.size()):
					if box.grow(-1.0).intersects(found[j].get_global_rect().grow(-1.0)):
						bad.append("%s: %s%s and %s%s overlap" % [what, found[k].icon, found[k].text, found[j].icon, found[j].text])
		check("%s: every button is at least 48 px, on the screen and clear of the others" % size, bad.is_empty(), str(bad.slice(0, 8)))
