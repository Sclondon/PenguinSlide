extends SceneTree
## A short trip through the real game's screens, by touch, keyboard and gamepad. It ends the
## race early, and never writes the player's save. Needs a window:
##
##     godot --path . --audio-driver Dummy --position 400,1500 --resolution 390x844 \
##         -s res://tests/ui_game_test.gd -- [--shots=<folder>]

var main: Node
var failed := 0
var shots := ""


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, "" if ok or detail == "" else "  (%s)" % detail])


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			shots = arg.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(shots)
	_run.call_deferred()


func frames(count := 4) -> void:
	for k in count:
		await process_frame


func seconds(time: float) -> void:
	await create_timer(time, true, false, true).timeout


func shot(file: String) -> void:
	if shots != "":
		await seconds(0.5)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [shots, file])


func send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await frames()


func touch(finger: int, at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = root.get_final_transform() * at
	event.pressed = down
	await send(event)


func drag(finger: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = finger
	event.position = root.get_final_transform() * at
	await send(event)


func tap(part: Control) -> void:
	await touch(0, part.get_global_rect().get_center(), true)
	await touch(0, part.get_global_rect().get_center(), false)


func key(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		await send(event)


func button(which: JoyButton) -> void:
	for down: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = which
		event.pressed = down
		await send(event)


func page() -> Control:
	return main.menus._made[main.menus.screen]


## A save from version 4, read and written by another copy of main.gd with its own file.
func _save_test() -> void:
	var file := ConfigFile.new()
	var path := "user://ui_game_test.cfg"
	file.set_value("player", "name", "Oldname")
	file.set_value("player", "skin", "l_2_1_3")
	file.set_value("race", "course", "summit")
	file.set_value("race", "level", "hard")
	file.set_value("race", "best", {"bunny": 61.25})
	file.save(path)
	var copy: Node = load("res://scripts/main.gd").new()
	copy.settings_path = path
	copy._load_settings()
	check("a version 4 save: its look, course, level and times are kept, and its name isn't used", copy.skin == "l_2_1_3" and copy.course_id == "summit"
			and copy.level == "hard" and copy.best_times == {"bunny": 61.25} and copy.player_name == "Guest" and not copy.swapped)
	copy.swapped = true
	copy.save_settings()
	var again := ConfigFile.new()
	again.load(path)
	check("and saving loses nothing", again.get_value("player", "name") == "Oldname" and again.get_value("player", "skin") == "l_2_1_3"
			and again.get_value("race", "best") == {"bunny": 61.25} and again.get_value("controls", "swapped"))
	copy.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.autopilot = true
	_save_test()
	root.add_child(main)
	main.hud.touch = true
	await seconds(2.0)
	check("it opens on the title, as a guest", main.menus.screen == "title" and page().name_sign.text == "Guest" and not page().cup.visible)
	await shot("1_title")

	for pair: Array in [["Sam", "Sam"], ["  A\nB\u202e\u200bC\u0007 ", "ABC"], ["", "Guest"], [" \t\u200b ", "Guest"], ["Zoë Müller-Østergård", "Zoë Müller-Ø"]]:
		main.set_account_name(pair[0])
		check("account name: \"%s\"" % pair[1], main.player_name == pair[1] and page().name_sign.text == pair[1], main.player_name)
	main.set_account_name("")

	var before: String = main.skin
	await tap(page().wardrobe)
	check("the wardrobe opens, with only our kind", main.menus.screen == "wardrobe" and page()._rows.size() == 3)
	for entry: Dictionary in page()._rows[1]["buttons"]:
		if not entry["button"].is_picked():
			await tap(entry["button"])
			break
	check("choosing something changes the player's look", main.skin != before and main.skin.begins_with("l_"), main.skin)
	await shot("2_wardrobe")
	await key(KEY_ESCAPE)
	check("Escape goes back to the title", main.menus.screen == "title")

	await button(JOY_BUTTON_DPAD_DOWN)
	await button(JOY_BUTTON_A)
	check("the gamepad's A chooses play", main.menus.screen == "course")
	var course: String = main.course_id
	await tap(page().after)
	check("the next course", main.course_id != course and main.menus.screen == "course")
	await seconds(0.5)
	await shot("3_course")
	await key(KEY_DOWN)
	page().play.grab_focus()
	await key(KEY_ENTER)
	check("Enter starts the race", main.state == "race" and main.menus.screen == "" and main.hud.visible)
	await seconds(1.3)
	check("the countdown shows", main.hud.screen.big.text in ["1", "2", "3"], main.hud.screen.big.text)
	await shot("4_countdown")
	await seconds(3.4)

	main.race.mine()["node"].item = "sardines"
	main.race.mine()["node"].uses = 3
	await frames()
	var s: Control = main.hud.screen
	check("the race shows the place, the map and the item", s.place_sign.place >= 1 and s.map._racers.size() == main.race.racers.size()
			and s.item.visible and s.item.count == 3)
	var stick: Vector2 = s.steering.home
	await touch(0, stick, true)
	await drag(0, stick + Vector2(40, 0) * s.u)
	await touch(1, s.action.position + s.action.size * 0.5, true)
	check("one thumb steers while the other holds the action", is_equal_approx(main.controls.touch_stick.x, 1.0) and main.controls.touch_action,
			str(main.controls.touch_stick))
	await shot("5_race")
	await touch(1, s.action.position + s.action.size * 0.5, false)
	await touch(0, stick, false)
	check("letting go lets go", main.controls.touch_stick == Vector2.ZERO and not main.controls.touch_action)

	await touch(0, s.pause.position + s.pause.size * 0.5, true)
	await touch(0, s.pause.position + s.pause.size * 0.5, false)
	check("the pause button pauses", main.paused and main.menus.screen == "pause" and not s.visible)
	await tap(page().swap)
	check("the controls can change sides", main.swapped and s._swapped)
	await shot("6_pause")
	await tap(page().swap)
	await tap(page().play)
	check("play carries on", not main.paused and s.visible and not s._swapped)
	await key(KEY_ESCAPE)
	check("Escape pauses", main.paused)
	await key(KEY_ESCAPE)
	check("and Escape carries on", not main.paused and main.menus.screen == "")
	await button(JOY_BUTTON_START)
	check("Start pauses", main.paused)
	await button(JOY_BUTTON_START)
	check("and Start carries on", not main.paused)
	main.race.mine()["node"].item = ""
	main.race.end_race()
	for k in 300:
		if main.state == "results":
			break
		await process_frame
	check("the results show", main.state == "results" and main.menus.screen == "results" and not main.hud.visible)
	await shot("7_results")
	await tap(page().next)
	check("the next course, as before", main.state == "race")
	main.race.end_race()
	for k in 300:
		if main.state == "results":
			break
		await process_frame
	for size: Vector2i in [Vector2i(844, 390)]:
		root.size = size
		await shot("8_results_wide")
		page().back.emit()
		await shot("9_title_wide")
		main.menus.show_screen("course")
		await shot("10_course_wide")
		main.start_solo()
		await seconds(4.5)
		await shot("11_race_wide")
		main.set_paused(true)
		await shot("12_pause_wide")
		main.quit_race()
	main.menus.show_screen("wardrobe")
	await button(JOY_BUTTON_B)
	check("the gamepad's B goes back to the title", main.state == "title" and main.menus.screen == "title")
	print("RESULT  %s" % ("all passed" if failed == 0 else "%d failed" % failed))
	main.free()
	quit(failed)
