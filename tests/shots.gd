extends SceneTree
## Screenshots for eyeballing the game. Needs a window (no --headless):
##
##     godot --path . -s res://tests/shots.gd -- <out dir> [WIDTHxHEIGHT] [--touch] [course]
##
## Saves title, grid, several moments of a race (the computer drives), results, pause and
## the online menu. Give a size to see a phone (390x844 upright, 844x390 on its side);
## --touch draws the touch pad as a phone would.

var main: Node3D
var out_dir := "user://shots"
var window_size := Vector2i.ZERO
var course_id := "glacier"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	for arg: String in args.slice(1):
		if arg.contains("x") and arg[0].is_valid_int():
			var parts := arg.split("x")
			window_size = Vector2i(int(parts[0]), int(parts[1]))
		elif not arg.begins_with("--"):
			course_id = arg
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://scenes/main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	_run()


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join(file + ".png"))
	print("saved ", file, " state=", main.state, " screen=", main.menus.screen, " hud=", main.hud.visible)


func _run() -> void:
	await process_frame
	if window_size != Vector2i.ZERO:
		root.borderless = true  # a titled window cannot be made as narrow as a phone
		DisplayServer.window_set_size(window_size)
		DisplayServer.window_set_position(Vector2i(40, 40))
		await process_frame
		await process_frame
	if OS.get_cmdline_user_args().has("--touch"):
		main.hud.touch = true
	main.course_id = course_id
	main.show_title()
	await frames(240)
	await shot("title")
	main.start_solo()
	await frames(30)
	await shot("grid")
	var race: Node = main.race
	while race.phase != race.Phase.RACING:
		await physics_frame
	await frames(20)
	await shot("go")
	Engine.time_scale = 2.0
	var mine: Dictionary = race.mine()
	var next := 0
	var marks: Array = [150.0, 320.0, 500.0, 760.0, 1000.0]
	var ramp_shot := false
	while race.phase == race.Phase.RACING and not bool(mine["finished"]):
		await physics_frame
		var s: float = float(mine["s"]) - main.course.start_s
		if next < marks.size() and s > float(marks[next]):
			next += 1
			await shot("race%d" % next)
			if next == 2 and OS.get_cmdline_user_args().has("--quick"):
				quit()
				return
		if not ramp_shot and mine["node"].air_time > 0.5:
			ramp_shot = true
			await shot("air")
		if mine["node"].fish < 3 and s > 100.0 and s < 140.0:
			mine["node"].fish = 3
	Engine.time_scale = 1.0
	await frames(40)
	await shot("finish")
	while main.state != "results":
		await physics_frame
	await frames(20)
	await shot("results")
	main.rematch()
	await frames(60 * 6)
	main.set_paused(true)
	await frames(10)
	await shot("pause")
	main.quit_race()
	await frames(10)
	main.open_online()
	await frames(60 * 8)
	await shot("online")
	main.menus._open_keypad("code")
	await frames(10)
	await shot("keypad")
	quit()
