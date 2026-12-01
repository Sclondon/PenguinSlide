extends SceneTree
## The dev page's tools in the real game. It keeps its own files, apart from anyone's:
##
##     godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s res://tests/dev_test.gd -- --dev --dev-test
##
## With a window instead of --headless, and a folder at the end, it also saves phone stills.

const Settings := preload("res://scripts/dev/dev_settings.gd")
const Items := preload("res://scripts/items.gd")

var main: Node3D
var dev: Node
var failed := 0
var shots := ""


func _initialize() -> void:
	for name in ["current.json", "presets.json", "player.cfg", "view.json"]:
		if FileAccess.file_exists(Settings.file(name)):
			FileAccess.open(Settings.file(name), FileAccess.WRITE).close()
	var last: String = OS.get_cmdline_user_args()[-1]
	shots = "" if last.begins_with("--") else last
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run()


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, "" if detail == "" else "  (%s)" % detail])


func frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame


## Real seconds, for what waits in real time.
func seconds(time: float) -> void:
	var until := Time.get_ticks_msec() + int(time * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame
	await physics_frame


func shot(file: String) -> void:
	if shots == "":
		return
	DirAccess.make_dir_recursive_absolute(shots)
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(shots + "/" + file + ".png")


func touch(index: int, at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = root.get_final_transform() * at
	event.pressed = down
	Input.parse_input_event(event)


func move(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = root.get_final_transform() * at
	Input.parse_input_event(event)


## A plain slide with nothing near: where most checks start.
func _home() -> void:
	for section: Dictionary in main.track.sections():
		if section["name"] == "Long slope":
			dev.go_to(section["piece"], section["s"], section["lat"])
			return
	dev.go_to(main.track.data.lap[1], 2.0)


func resize(size: Vector2i) -> void:
	if DisplayServer.get_name() == "headless":
		root.size = size
	else:
		DisplayServer.window_set_size(size)
	await frames(15)


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		await process_frame
		root.borderless = true
		DisplayServer.window_set_position(Vector2i(400, 1500))
	await frames(160)
	dev = main.dev
	check("it opens in dev mode, on a track, with nothing online", dev != null and dev.mine().size() > 0 and main.net.ws == null and not main.online, str(dev.course()))
	check("no countdown, lap limit or finish", main.race.phase == main.race.Phase.RACING and main.track.data.laps == dev.ENDLESS)
	check("every setting was found", dev.settings.order.size() > 150 and Settings.ROWS.all(func(row: Array) -> bool: return dev.settings.all.has(row[1])), "%d settings" % dev.settings.order.size())
	check("each has a tooltip and a real place in the game", dev.settings.order.all(func(k: String) -> bool: return str(dev.settings.all[k]["tip"]).length() > 15 and dev.settings._get_now(k) != null))
	var names := {}
	for key: String in dev.settings.order:
		names["%s / %s" % [dev.settings.all[key]["tab"], dev.settings.all[key]["label"]]] = true
	check("every tab has settings, and every name is different", Settings.TABS.all(func(t: String) -> bool: return dev.settings.order.any(func(k: String) -> bool: return dev.settings.all[k]["tab"] == t)) and names.size() == dev.settings.order.size(), "%d names" % names.size())
	await _live_settings()
	await _keeping()
	await _tools()
	await _fingers()
	await _pictures()
	dev.settings.reset_all()
	print("DEV: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed > 0 else 0)


func _live_settings() -> void:
	dev.set_dummies(1)
	await frames(10)
	var s: RefCounted = dev.settings
	var wrong: Array[String] = []
	for key: String in s.order:
		var row: Dictionary = s.all[key]
		var to: Variant = not row["default"] if row["default"] is bool else float(row["default"]) * 0.8 + 0.013
		s.put(key, to)
		var now: Variant = s._get_now(key)
		if key.begins_with("bubble."):
			continue  # a new bubble is asked, which starts with the game's own
		if (now != row["value"] if now is bool else not is_equal_approx(float(now), float(row["value"]))) or not s.is_changed(key):
			# whole numbers may round back to the default
			if not row["whole"]:
				wrong.append("%s is %s, not %s" % [key, str(now), str(row["value"])])
	check("every one changes the game's own number at once", wrong.is_empty(), str(wrong))
	var racers: Array = root.get_tree().get_nodes_in_group(&"penguin")
	check("for every racer", racers.size() == 2 and racers.all(func(n: Node) -> bool: return is_equal_approx(n.gravity, s.all["pen.gravity"]["value"])))
	var gravity: float = s.all["pen.gravity"]["value"]
	dev.begin()
	await frames(5)
	check("and it's still changed in the next race", is_equal_approx(dev.mine()["node"].gravity, gravity) and is_equal_approx(main.race.items.dash_time, s.all["items.dash_time"]["value"]))
	s.reset_all()
	await frames(40)
	var left: Array[String] = []
	for key: String in s.order:
		if not key.begins_with("bubble.") and (s.is_changed(key) or str(s._get_now(key)) != str(s._get_now(key)) or not _same(s._get_now(key), s.all[key]["default"])):
			left.append(key)
	check("Reset everything puts all of them back", left.is_empty(), str(left))
	# real effects, not just numbers
	dev.go_speed = "normal"
	_home()
	await frames(3)
	s.put("pen.air_slow", 0.0)
	await frames(2)
	var node: RigidBody3D = dev.mine()["node"]
	var at_none := PhysicsServer3D.body_get_direct_state(node.get_rid()).total_linear_damp
	var steady_none: float = dev.steady_speed()
	s.put("pen.air_slow", 0.1)
	await frames(2)
	var at_usual := PhysicsServer3D.body_get_direct_state(node.get_rid()).total_linear_damp
	check("Air slowdown reaches the body on the next step, and changes the steady speed", is_zero_approx(at_none) and is_equal_approx(at_usual, 0.1) and steady_none > dev.steady_speed() + 0.5, "0: %.1f m/s, 0.1: %.1f m/s" % [steady_none, dev.steady_speed()])
	var surface: String = main.track.data.surfaces.keys()[0]
	for id: String in main.track.data.surfaces:
		if main.track.data.surfaces[id] == node.surface:
			surface = id
	s.put("surf.%s.friction" % surface, 1.5)
	await frames(2)
	check("a surface's friction reaches the penguin sliding on it", is_equal_approx(float(node.surface["friction"]), 1.5), surface)
	s.reset("surf.%s.friction" % surface)
	s.put("cloth.on", false)
	await seconds(0.5)
	check("cloth turns off", node.look.cloth == null)
	s.put("cloth.on", true)
	await seconds(0.5)
	check("and on again", node.look.cloth != null)
	s.put("look.flash_rate", 50.0)
	check("flashes can't go over 3 a second", is_equal_approx(node.look.flash_rate, 3.0))
	s.put("pen.gravity", 120.0)
	check("a typed number can go past the slider's end", is_equal_approx(node.gravity, 120.0) and float(s.all["pen.gravity"]["most"]) < 120.0)
	s.reset_all()
	await frames(5)


func _same(a: Variant, b: Variant) -> bool:
	return a == b if a is bool or b is bool else is_equal_approx(float(a), float(b))


func _keeping() -> void:
	var s: RefCounted = dev.settings
	s.put("pen.gravity", 25.0)
	s.put("items.bubble_shadows", false)
	s.save_preset("Heavy")
	s.save_now()
	var text: String = s.as_text()
	check("the copied text has only what's changed, old and new", text.split("\n").size() == 3 and text.contains("Slide / Gravity: 19 -> 25 m/s²") and text.contains("Bubble shadows: on -> off"), text.replace("\n", " | "))
	s.reset_all()
	check("nothing is changed after a reset", s.count() == 0 and s.as_text().contains("Nothing has been changed"))
	var result: Dictionary = s.read_text(text)
	check("pasting it back loads it", int(result["used"]) == 2 and (result["skipped"] as Array).is_empty() and is_equal_approx(dev.mine()["node"].gravity, 25.0) and main.race.items.bubble_shadows == false)
	result = s.read_text("Slide / Gravity: 19 -> 22 m/s²\nSlide / Made up: 1 -> 2\nSlide / Air drag: 1 -> OS.crash(\"x\")\nhello\nSlide / Steering: 1.8 -> nan\nSlide / Top speed: 52 -> 1e999\nSlide / Top speed: 52 -> 9999")
	check("bad lines are skipped and listed, and good ones still load", int(result["used"]) == 2 and (result["skipped"] as Array).size() == 6 and is_equal_approx(dev.mine()["node"].gravity, 22.0) and is_equal_approx(dev.mine()["node"].max_speed, 150.0)
		and is_equal_approx(dev.mine()["node"].drag, s.all["pen.drag"]["default"]), "%d used; %s" % [int(result["used"]), " | ".join(PackedStringArray(result["skipped"]))])
	result = s.read_text("load(\"res://x\")\nquit()")
	check("text with nothing good in it changes nothing", int(result["used"]) == 0 and is_equal_approx(dev.mine()["node"].gravity, 22.0))
	s.load_preset("Heavy")
	check("a preset loads", is_equal_approx(dev.mine()["node"].gravity, 25.0))
	s.rename_preset("Heavy", "Very heavy")
	var again := Settings.new(main)
	again.presets = again._read(Settings.file("presets.json"))
	check("presets are kept in their file, under the new name", again.presets.has("Very heavy") and not again.presets.has("Heavy"))
	s.save_now()
	check("so are the current changes", s._read(Settings.file("current.json")).get("pen.gravity") == 25.0)
	s.delete_preset("Very heavy")
	check("a preset can be deleted", not s.presets.has("Very heavy"))
	s.reset_all()
	s.save_now()
	check("the dev page has its own player file", main.settings_path == Settings.file("player.cfg") and main.settings_path != main.SETTINGS)


func _tools() -> void:
	dev.set_dummies(0)
	await frames(5)
	var bad: Array[String] = []
	for spot: Array in dev.places():
		for speed: String in ["still", "fast"]:
			dev.go_speed = speed
			dev.go_to(spot[1], spot[2], spot[3], spot[4])
			await frames(8)
			var r: Dictionary = dev.mine()
			var at: Object = r["at"]
			var node: RigidBody3D = r["node"]
			var name: String = main.track.data.pieces[at.piece].id
			if at.off or at.missed or (at.launch < 0 and (at.height > 2.0 or at.height < 0.2)) or node.linear_velocity.dot(node.track_forward) < -1.0:
				bad.append("%s %s: now on %s %.0f m, height %.2f, off %s, missed %s, %.1f m/s" % [spot[0], speed, name, at.s, at.height, at.off, at.missed, node.get_speed()])
	check("every Go to puts you on the ground, facing the right way, with its gates right", bad.is_empty(), "%d places; %s" % [dev.places().size(), " | ".join(PackedStringArray(bad))])
	dev.go_speed = "normal"
	_home()
	await frames(60)
	dev.retry()
	await frames(2)
	check("Retry goes back at the same speed", absf(dev.mine()["at"].s - float(dev.last_go[1])) < 2.0 and absf(dev.mine()["node"].get_speed() - 15.0) < 2.0, "%.1f m, %.1f m/s" % [dev.mine()["at"].s, dev.mine()["node"].get_speed()])
	var node: RigidBody3D = dev.mine()["node"]
	for id in Items.IDS:
		dev.give(id)
		check("gives me the %s" % dev.ITEM_NAMES[id], node.item == id and node.uses == int(Items.TABLE[id]["uses"]))
	node.item = ""
	dev.set_unlimited("mackerel")
	await frames(3)
	main.race.items.use(dev.mine())
	await frames(3)
	check("never runs out", node.item == "mackerel")
	dev.set_unlimited("mackerel")
	node.item = ""
	dev.retry()
	await frames(5)
	dev.put_bubble("squid")
	await frames(10)
	var bubble: Dictionary = main.race.items.bubbles[-1]
	var away: float = node.global_position.distance_to(bubble["pos"])
	dev.pop_bubble()
	check("a bubble goes ahead, and pops", away > 5.0 and not main.race.items.ready_at(bubble) and node.item == "", "%.0f m ahead" % away)
	dev.clear_bubbles()
	for what: String in ["snowball", "squid", "pufferfish"]:
		_home()
		await frames(5)
		dev.hit_me(what)
		var hit := false
		for i in 150:
			await physics_frame
			hit = hit or dev.mine()["node"].stunned > 0.0
		check("hit me with the %s" % what, hit)
	_home()
	dev.hit_me("shrimp")
	await frames(3)
	check("be shrunk", dev.mine()["node"].small_left > 0.0)
	for state: String in ["small", "ice", "flash", "dizzy"]:
		dev.become(state)
		await frames(2)
	check("small, ice, flashing and dizzy all work", dev.mine()["node"].stunned > 0.0)

	dev.set_dummies(3)
	await frames(20)
	dev.go_speed = "normal"
	_home()
	for mode: String in ["still", "follow", "beside"]:
		dev.set_dummy_mode(mode)
		dev.gather(true)
		await frames(40)
		var rows: Array = dev.bots()
		var speed: float = rows[0]["node"].get_speed()
		var near: float = rows[0]["node"].global_position.distance_to(dev.mine()["node"].global_position)
		check("dummies: " + mode, rows.size() == 3 and rows.all(func(r: Dictionary) -> bool: return r["at"].height < 1.6 and not r["at"].off)
			and (speed < 1.5 if mode == "still" else (absf(speed - dev.dummy_speed) < 2.0 if mode == "follow" else near < 4.0)), "%.1f m/s, %.1f m away" % [speed, near])
	dev.set_dummy_mode("follow")
	for id: String in ["snowball", "squid", "pufferfish", "shrimp", "crystal"]:
		_home()
		await frames(5)
		dev.mine()["node"].small_left = 0.0
		dev.dummy_uses(id)
		var hurt := false
		for i in 160:
			await physics_frame
			hurt = hurt or dev.mine()["node"].stunned > 0.0 or dev.mine()["node"].small_left > 0.0
		check("a dummy's %s reaches me" % dev.ITEM_NAMES[id], hurt)

	dev.set_dummies(0)
	_home()
	await frames(5)
	dev.set_slow(0.1)
	var clock: float = main.race.clock
	for i in 60:
		await process_frame
	var slow_by: float = main.race.clock - clock
	dev.set_slow(1.0)
	dev.set_frozen(true)
	for i in 10:
		await process_frame
	var at_s: Vector3 = dev.mine()["node"].global_position
	for i in 30:
		await process_frame
	var still: bool = dev.mine()["node"].global_position.is_equal_approx(at_s)
	dev.step()
	for i in 30:
		await process_frame
	var one: float = dev.mine()["node"].global_position.distance_to(at_s)
	dev.set_frozen(false)
	check("slow motion", slow_by > 0.05 and slow_by < 0.2, "%.2f s of game time in 60 frames" % slow_by)
	check("pause holds everything still, and one step is one step", still and one > 0.1 and one < 0.6, "%.2f m at about 15 m/s" % one)
	check("turning it off puts time back to normal", Engine.time_scale == 1.0)
	for kind: String in dev.lines.KINDS:
		dev.lines.toggle(kind)
	await frames(5)
	for key: String in dev.READOUTS:
		dev.show[key] = true
	check("every line and number can be shown", dev.lines.on.values().all(func(v: bool) -> bool: return v) and dev.readout().size() >= 9, " | ".join(dev.readout()))
	for kind: String in dev.lines.KINDS:
		dev.lines.toggle(kind)
	for key: String in dev.READOUTS:
		dev.show[key] = key in ["speed", "ground", "frames"]
	if dev.courses().size() > 1:
		dev.set_course(dev.courses()[1][0])
		await frames(30)
		var on_peak: bool = main.track.data.id == dev.courses()[1][0] and not dev.mine()["at"].off and dev.mine()["at"].height < 2.0
		var here: Array = dev.places()
		dev.go_to(here[here.size() / 2][1], here[here.size() / 2][2], here[here.size() / 2][3])
		await frames(20)
		check("another course loads, with places to go to", on_peak and here.size() > 5 and not dev.mine()["at"].off and dev.settings.count() == 0, "%s, %d places, %d changed" % [main.track.data.name, here.size(), dev.settings.count()])
		dev.set_course("")
		await frames(30)
		check("and the dev course again", main.track.data.id == "dev_track" and dev.settings.count() == 0)
	dev.set_from_start(true)
	await frames(10)
	check("a normal race from the start", main.race.phase == main.race.Phase.COUNTDOWN and main.track.data.laps == 3)
	dev.set_from_start(false)
	await frames(10)
	check("and back to the open track", main.race.phase == main.race.Phase.RACING and main.track.data.laps == dev.ENDLESS)
	main.open_online()
	main.quit_race()
	await frames(5)
	check("Quit and online can't leave the dev page", main.state == "race" and main.net.ws == null and not main.online, main.state)


func _fingers() -> void:
	for size: Vector2i in [Vector2i(390, 844), Vector2i(360, 640), Vector2i(844, 390)]:
		await resize(size)
		dev.panel.open = true
		dev.panel._open_tab("Slide")
		_home()
		await frames(15)
		dev.panel.queue_redraw()
		await process_frame
		await process_frame
		var pad: Dictionary = main.hud.pad.layout(main.hud.screen_size())
		var panel: Rect2 = dev.panel.area()
		var clear := true
		for c: Array in [["action", "action_r", 1.25], ["item", "item_r", 1.15], ["pause", "pause_r", 1.15]]:
			var reach := float(pad[c[1]]) * float(c[2])
			clear = clear and not panel.grow(reach).has_point(pad[c[0]])
			for button: Rect2 in dev.panel._bar():
				clear = clear and not button.grow(reach).has_point(pad[c[0]])
		clear = clear and not panel.grow(float(pad["unit"]) * 1.1).has_point(pad["steer"])
		var share: float = panel.get_area() / (main.hud.screen_size().x * main.hud.screen_size().y)
		check("%dx%d: clear of every race control" % [size.x, size.y], clear and Rect2(Vector2.ZERO, main.hud.screen_size()).encloses(panel), "%d%% of the screen" % roundi(share * 100.0))
		if DisplayServer.get_name() == "headless":
			continue  # nothing is drawn, so there's nothing to touch
		# one thumb steers, the other presses, and a third finger moves a slider
		var s: RefCounted = dev.settings
		var slider: Array = []
		for spot: Array in dev.panel._list_spots:
			if spot[2] == "slide" and slider.is_empty():
				slider = spot
		var key: String = slider[3]
		var before: float = s.all[key]["value"]
		var stick: Vector2 = pad["steer"]
		touch(0, stick, true)
		move(0, stick + Vector2(70, 0))
		touch(1, pad["action"], true)
		await frames(4)
		var steer: Vector2 = main.controls.touch_stick
		var pressed: bool = main.controls.touch_action
		var middle: Vector2 = (slider[0] as Rect2).get_center()
		touch(2, middle, true)
		for k in 6:
			move(2, middle + Vector2(14.0 * (k + 1), 2.0))
			await frames(1)
		var after: float = s.all[key]["value"]
		var kept: bool = main.controls.touch_stick.is_equal_approx(steer) and main.controls.touch_action
		touch(2, middle + Vector2(84, 2), false)
		touch(1, pad["action"], false)
		touch(0, stick + Vector2(70, 0), false)
		await frames(4)
		check("%dx%d: steer, press and move a slider all at once" % [size.x, size.y], steer.x > 0.5 and pressed and kept and after > before, "%s %s to %s" % [key, Settings.show(before), Settings.show(after)])
		s.reset(key)
		# on its own, a finger on the panel never steers or presses
		touch(0, middle, true)
		for k in 5:
			move(0, middle + Vector2(20.0 * (k + 1), 0.0))
			await frames(1)
		var quiet: bool = main.controls.touch_stick == Vector2.ZERO and not main.controls.touch_action
		touch(0, middle + Vector2(100, 0), false)
		await frames(2)
		check("%dx%d: moving a slider never steers" % [size.x, size.y], quiet and float(s.all[key]["value"]) > before)
		s.reset(key)
		# up and down on a slider scrolls instead
		await frames(12)
		touch(0, middle, true)
		for k in 6:
			move(0, middle + Vector2(0.0, -16.0 * (k + 1)))
			await frames(1)
		touch(0, middle + Vector2(0, -96), false)
		await frames(2)
		check("%dx%d: up and down scrolls, and changes nothing" % [size.x, size.y], dev.panel._scroll > 30.0 and not s.is_changed(key), "%.0f" % dev.panel._scroll)
		dev.panel._scroll = 0.0
		await frames(12)
		for spot: Array in dev.panel._list_spots.duplicate():
			if spot[2] == "tap" and (spot[1] as Callable).get_method() == &"_show_tip":
				touch(0, (spot[0] as Rect2).get_center(), true)
				await frames(2)
				touch(0, (spot[0] as Rect2).get_center(), false)
				break
		await frames(12)
		check("%dx%d: ? opens its tooltip" % [size.x, size.y], dev.panel._tip == key, dev.panel._tip)
		await shot("tip_%dx%d" % [size.x, size.y])
		dev.panel._show_tip("")


## Every tab, at every size, to be looked at.
func _pictures() -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	dev.settings.put("pen.gravity", 25.0)
	dev.settings.put("pen.air_slow", 0.05)
	dev.settings.save_preset("Floaty")
	var tabs: Array = dev.panel.TOOLS + Settings.TABS
	for size: Vector2i in [Vector2i(390, 844), Vector2i(360, 640), Vector2i(844, 390)]:
		await resize(size)
		dev.panel.open = false
		_home()
		await frames(40)
		await shot("closed_%dx%d" % [size.x, size.y])
		dev.panel.open = true
		dev.panel._toggle_menu()
		await frames(14)
		await shot("menu_%dx%d" % [size.x, size.y])
		for name: String in tabs:
			dev.panel._open_tab(name)
			_home()
			await frames(30)
			await shot("tab_%02d_%dx%d" % [tabs.find(name), size.x, size.y])
	dev.settings.delete_preset("Floaty")
