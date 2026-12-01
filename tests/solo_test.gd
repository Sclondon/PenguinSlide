extends SceneTree
## A whole race alone, with the computer driving the player's penguin too:
##
##     godot --headless --fixed-fps 60 --path . -s res://tests/solo_test.gd [-- <course> <level>]
##
## Checks the course is sound (no part of the track runs into another), the grid, the
## countdown, that everybody gets down the mountain in a sensible time without leaving the
## track much, the results table, and a rematch.

const Courses := preload("res://scripts/courses.gd")

var main: Node3D
var failed := 0
var course_id := "bunny"
var level := "normal"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		course_id = args[0]
	if args.size() > 1:
		level = args[1]
	main = load("res://scenes/main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	_run()


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, ("  (" + detail + ")") if detail != "" else ""])


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func until(what: String, test: Callable, seconds: float) -> bool:
	var left := int(seconds * 60.0)
	while left > 0 and not test.call():
		await physics_frame
		left -= 1
	check(what, test.call())
	return test.call()


func finish() -> void:
	print("SOLO %s: %s" % [course_id, "ALL PASS" if failed == 0 else "%d FAILED" % failed])
	quit(1 if failed > 0 else 0)


func _run() -> void:
	await process_frame
	check("title screen with a demo race behind it", main.state == "title" and main.menus.screen == "title" and main.race != null and main.race.my_id == -1)
	main.course_id = course_id
	main.level = level
	main.start_solo()
	await frames(2)
	var race: Node = main.race
	var course: Node = main.course
	check("course built", course.id == course_id and course.race_length > 800.0, "%d m, drop %d m" % [int(course.race_length), int(course.centers[0].y - course.centers[course.count - 1].y)])

	# no stretch of track within 40 m of another (other than its own neighbours)
	var closest := INF
	for i in range(0, course.count, 4):
		for j in range(i + 60, course.count, 4):
			closest = minf(closest, course.centers[i].distance_to(course.centers[j]))
	check("the track never runs into itself", closest > 40.0, "closest approach %d m" % int(closest))

	check("eight on the grid, the player among them", race.racers.size() == 8 and not race.mine().is_empty())
	check("held on the grid", race.phase == race.Phase.COUNTDOWN and race.mine()["node"].freeze)
	var start: Vector3 = race.mine()["node"].global_position
	await frames(120)
	check("nobody moves before GO", race.mine()["node"].global_position.distance_to(start) < 0.2 and race.phase == race.Phase.COUNTDOWN)
	if not await until("GO", func() -> bool: return race.phase == race.Phase.RACING, 5.0):
		return finish()

	var top := [0.0]
	var respawns := [0]
	var did := {"item": 0, "boost": 0, "jump": 0, "land": 0, "flip": 0, "botch": 0, "edge": 0, "start_boost": 0, "slip": 0}
	var seen := {"tuck": 0, "surge": 0, "foot": 0, "used": 0}
	var held := [0]
	race.event.connect(func(kind: String, _data: Dictionary) -> void:
		if kind == "respawn": respawns[0] += 1
		if did.has(kind): did[kind] += 1)
	var places := {}
	var done := func() -> bool:
		top[0] = maxf(top[0], race.mine()["node"].get_speed())
		places[int(race.mine()["place"])] = true
		seen["tuck"] += 1 if race.mine()["node"].tucked else 0
		var uses: int = race.mine()["node"].uses
		if uses < held[0]:
			seen["used"] += held[0] - uses
		held[0] = uses
		seen["foot"] += 1 if race.mine()["node"].on_foot else 0
		seen["surge"] += 1 if race.mine()["node"].surge > 0.3 else 0
		return race.phase == race.Phase.OVER
	await frames(60 * 10)
	check("under way after ten seconds", float(race.mine()["s"]) > course.start_s + 40.0, "%d m, %d km/h" % [int(float(race.mine()["s"]) - course.start_s), int(race.mine()["node"].get_speed() * 3.6)])
	if not await until("the race ends", done, 240.0):
		for r: Dictionary in race.racers:
			print("   ", r["name"], " s=", int(r["s"]), " lat=", snappedf(r["lat"], 0.1), " h=", snappedf(r["height"], 0.1), " v=", snappedf(r["node"].get_speed(), 0.1), " fin=", r["finished"])
		return finish()
	var mine: Dictionary = race.mine()
	check("the player finished", bool(mine["finished"]) and float(mine["time"]) > 55.0 and float(mine["time"]) < 95.0, "%.2f s, top %d km/h, %d respawns" % [float(mine["time"]), int(top[0] * 3.6), respawns[0]])
	print("   did: ", did, "  seconds: tuck %.1f, gaining %.1f, on foot %.1f (after the first 10 s)" % [seen["tuck"] / 60.0, seen["surge"] / 60.0, seen["foot"] / 60.0])
	check("stayed on the track", respawns[0] <= 2, "%d respawns" % respawns[0])
	check("tucked", seen["tuck"] > 60, "%.1f s" % (seen["tuck"] / 60.0))
	check("jumped", did["jump"] >= 1, str(did["jump"]))
	check("got an item from a bubble", did["item"] >= 1, str(did["item"]))
	check("used an item", seen["used"] >= 1, str(seen["used"]))
	check("gained speed from banks, rivals or landings", seen["surge"] > 60)
	check("held more than one place during the race", places.size() >= 2, str(places.keys()))
	var rows: Array = race.results
	var sorted := true
	for i in range(1, rows.size()):
		if float(rows[i]["time"]) < float(rows[i - 1]["time"]):
			sorted = false
	check("results: eight rows in time order", rows.size() == 8 and sorted)
	var line := ""
	for row: Dictionary in rows:
		line += "%s %.2f  " % [row["name"], float(row["time"])]
	print("   results: ", line)
	check("the field finished within 25 s of the winner", float(rows[7]["time"]) - float(rows[0]["time"]) < 25.0, "%.1f s spread" % (float(rows[7]["time"]) - float(rows[0]["time"])))
	await until("results screen", func() -> bool: return main.state == "results" and main.menus.screen == "results", 4.0)
	check("best time saved", main.best_times.has(course_id))

	var first := race.get_instance_id()
	main.rematch()
	await frames(5)
	check("rematch: a new race on the grid", main.state == "race" and main.race.get_instance_id() != first and main.race.phase == main.race.Phase.COUNTDOWN and main.race.racers.size() == 8)
	main.set_paused(true)
	await process_frame
	check("pause stops the world alone", paused and main.menus.screen == "pause")
	main.quit_race()
	await frames(5)
	check("back to the title", main.state == "title" and not paused)
	finish()
