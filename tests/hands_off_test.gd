extends SceneTree
## What a race is like for someone who barely steers. On each course the player's penguin is
## driven three ways: no input at all, the stick held hard left, and wild random steering
## with every button mashed. The course has to carry the first two to the finish, and the
## third at least three quarters of the way before the race is called, with no respawn loops.
##
##     godot --headless --fixed-fps 60 --path . -s res://tests/hands_off_test.gd [-- <course>]

const Courses := preload("res://scripts/courses.gd")

var main: Node3D
var failed := 0
var mode := "idle"
var clock := 0.0


## Stands in for scripts/controls.gd.
class Hands extends Node:
	var test: SceneTree
	func poll() -> Dictionary:
		match str(test.mode):
			"left":
				return {"stick": Vector2(-1.0, -1.0 if test.walking() else 0.0)}
			"wild":
				var t: float = test.clock
				return {"stick": Vector2(clampf(sin(t * 1.3) + sin(t * 3.7), -1.0, 1.0), -1.0 if test.walking() else 0.0), "action": sin(t * 2.3) > 0.2, "throw": randf() < 0.02}
		return {"stick": Vector2(0.0, -1.0 if test.walking() else 0.0)}


## On foot nobody gets anywhere without the stick: these hands push ahead there.
func walking() -> bool:
	return main.race.mine()["node"].on_foot


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	_run()


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, ("  (" + detail + ")") if detail != "" else ""])


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var courses: Array = Courses.ORDER if args.is_empty() else [args[0]]
	var hands := Hands.new()
	hands.test = self
	root.add_child(hands)
	for id: String in courses:
		for way: String in ["idle", "left", "wild"]:
			mode = way
			clock = 0.0
			main.course_id = id
			main.start_solo()
			await physics_frame
			var race: Node = main.race
			var mine: Dictionary = race.mine()
			# take the computer's hands off the player's penguin and put ours on
			mine["node"].brain.queue_free()
			mine["node"].brain = null
			mine["node"].controls = hands
			var respawns := [0]
			race.event.connect(func(kind: String, _data: Dictionary) -> void:
				if kind == "respawn":
					respawns[0] += 1)
			var left := 60 * 240
			while left > 0 and not bool(mine["finished"]) and race.phase != race.Phase.OVER:
				await physics_frame
				clock += 1.0 / 60.0
				left -= 1
			var winner := INF
			for r: Dictionary in race.racers:
				if bool(r["finished"]):
					winner = minf(winner, float(r["time"]))
			var done: float = (float(mine["s"]) - main.course.start_s) / main.course.race_length
			var far_enough: bool = bool(mine["finished"]) or (way == "wild" and done > 0.75)
			check("%s, %s: gets down the mountain" % [id, way], far_enough, "%s (winner %.1f s), %d respawns" % [("%.1f s" % float(mine["time"])) if bool(mine["finished"]) else ("%d%% of the way when the race was called" % int(done * 100.0)), winner, respawns[0]])
			check("%s, %s: few respawns" % [id, way], respawns[0] <= 6)
	print("HANDS OFF: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed > 0 else 0)
