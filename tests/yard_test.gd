extends SceneTree
## The controls, on a small map of their own (not a course in the game): the start platform,
## slide, a flat with a step and a gap, a gentle slope to walk on, a steep one, more slide.
##
##     godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s res://tests/yard_test.gd
##
## Add `-- <out dir>` (and no --headless) for upright pictures of each move.

const Course := preload("res://scripts/course.gd")
const Race := preload("res://scripts/race.gd")
const Controls := preload("res://scripts/controls.gd")
const ChaseCam := preload("res://scripts/chase_cam.gd")

const YARD := {
	"name": "Yard", "half_width": 8.0, "seed": 5,
	"segments": [
		[60, 0, 9], [60, 0, 0, {"surface": "flat"}], [30, 0, 9, {"surface": "flat"}],
		[30, 0, 26, {"surface": "flat"}], [120, 0, 18], [40, 0, 9],
	],
	"ramps": [], "snowmen": 0,
	# metres from the start line; the flat runs from 68 to 128, the gentle slope to 158,
	# the steep one to 188
	"steps": [[100, 0.5]], "gaps": [[110, 4, 0.6]],
}
const HALFWAY := 90.0
const GENTLE := 146.0
const STEEP := 174.0

var course: Node3D
var race: Node
var cam: Camera3D
var hands: Hands
var node: Node3D
var row: Dictionary
var did: Array = []
var failed := 0
var out := ""


## Stands in for scripts/controls.gd.
class Hands extends Node:
	var stick := Vector2.ZERO
	var view := Vector3.FORWARD
	var held := false
	var cancel := false
	func poll() -> Dictionary:
		var cmd := {"stick": stick, "view": view, "action": held, "throw": false, "cancel": cancel}
		cancel = false
		return cmd


func _initialize() -> void:
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
		DirAccess.make_dir_recursive_absolute(out)
	_run()


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, ("  (" + detail + ")") if detail != "" else ""])


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func shot(file: String) -> void:
	if out == "":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(file + ".png"))


func new_race(count: int) -> void:
	if race != null:
		race.free()
	race = Race.new()
	root.add_child(race)
	var grid: Array = []
	for i in count:
		grid.append({"id": i, "seat": 0 if i == 0 else -1, "name": "P%d" % i, "skin": "l_0_0_1", "bot": i > 0})
	race.setup(course, grid, 0, true, true, "normal", hands)
	row = race.mine()
	node = row["node"]
	did = []
	node.did.connect(func(what: String) -> void: did.append(what))
	hands.stick = Vector2.ZERO
	hands.held = false
	hands.cancel = false
	cam.follow(node)


## Off the line at once, then put down at `at` metres past the start line.
func put(at: float, speed := 0.0, standing := false) -> void:
	hands.stick = Vector2.ZERO
	hands.held = false
	await frames(2)
	var s: float = course.start_s + at
	node.place(Transform3D(Basis.looking_at(course.forward_at(s), Vector3.UP), course.surface_point(s, 0.0, 0.72)), speed)
	if standing:
		node.stand()
	row["index"] = course.index_at(s)
	hands.view = course.forward_at(s)
	await frames(3)
	did.clear()


func at() -> float:
	return float(row["s"]) - course.start_s


func flat_speed() -> float:
	return Vector2(node.linear_velocity.x, node.linear_velocity.z).length()


## How many times it got up or went down over the next `n` steps.
func changes(n: int) -> int:
	var seen := 0
	var was: bool = node.on_foot
	for i in n:
		await physics_frame
		if node.on_foot != was:
			seen += 1
			was = node.on_foot
	return seen


func _run() -> void:
	await process_frame
	if out != "":
		root.borderless = true
		DisplayServer.window_set_size(Vector2i(390, 844))
		DisplayServer.window_set_position(Vector2i(400, 1500))
		root.add_child(load("res://scripts/world.gd").new())
	course = Course.new()
	root.add_child(course)
	course.build("yard", YARD)
	hands = Hands.new()
	root.add_child(hands)
	cam = ChaseCam.new()
	root.add_child(cam)
	cam.make_current()
	await _moves()
	await _margins()
	await _poses()
	await _camera()
	await _starts()
	await _full_grid()
	print("YARD: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed > 0 else 0)


func _moves() -> void:
	new_race(1)
	race.start_countdown(0.1)
	await frames(20)

	# brake on the slide: a gentle stretch stops, a steep one only slows
	await put(20.0, 16.0)
	hands.stick = Vector2(0, 1)
	await frames(45)
	await shot("brake")
	check("brakes on the slide, still on its belly", node.braking > 0.9 and not node.on_foot)
	await frames(120)
	check("braking stops it on gentle ice", node.get_speed() < 0.5 and not node.on_foot, "%.2f m/s" % node.get_speed())
	var stopped := at()
	await frames(200)
	check("holding the brake there is not taken for being stuck", absf(at() - stopped) < 1.0, "moved %.1f m" % (at() - stopped))
	await put(200.0, 20.0)
	hands.stick = Vector2(0, 1)
	await frames(100)
	check("braking on a steep slide only slows it", node.get_speed() > 2.0 and node.get_speed() < 16.0, "%.1f m/s" % node.get_speed())

	# a fast penguin slides on across the flat, then gets up
	await put(74.0, 14.0)
	await frames(20)
	check("fast onto the flat: still sliding", not node.on_foot and node.get_speed() > 6.0)
	for i in 240:
		await physics_frame
		if node.on_foot:
			break
	check("gets up once it has slowed", node.on_foot, "after %.1f m" % (at() - 74.0))

	# the brake held through getting up must not walk it backward
	await put(76.0, 8.0)
	hands.stick = Vector2(0, 1)
	for i in 180:
		await physics_frame
		if node.on_foot:
			break
	var up_at := at()
	await frames(60)
	check("a brake still held after getting up does nothing", node.on_foot and at() > up_at - 0.2, "%.2f m" % (at() - up_at))
	hands.stick = Vector2.ZERO
	await frames(5)
	hands.stick = Vector2(0, 1)
	await frames(40)
	check("pulled down again, it walks back", at() < up_at - 0.5, "%.2f m" % (at() - up_at))

	# every direction
	var ahead: Vector3 = course.forward_at(course.start_s + HALFWAY)
	var right := ahead.cross(Vector3.UP)
	for way: Array in [["ahead", Vector2(0, -1), ahead], ["back", Vector2(0, 1), -ahead], ["left", Vector2(-1, 0), -right], ["right", Vector2(1, 0), right], ["ahead and right", Vector2(0.7, -0.7), (ahead + right).normalized()]]:
		await put(HALFWAY, 0.0, true)
		var from := node.global_position
		hands.stick = way[1]
		await frames(50)
		var moved := node.global_position - from
		check("runs " + str(way[0]), moved.length() > 1.5 and moved.normalized().dot(way[2]) > 0.97, "%.1f m" % moved.length())
	await put(HALFWAY, 0.0, true)
	hands.stick = Vector2(0, -0.4)
	await frames(50)
	var walking := flat_speed()
	await shot("walk")
	var walk_clip: String = node.look.anim.clip
	hands.stick = Vector2(0, -1)
	await frames(30)
	var running := flat_speed()
	await shot("run")
	check("a small push walks and a full push runs", walk_clip == "walk" and node.look.anim.clip == "run" and walking < 1.6 and running > 3.0, "%.2f then %.2f m/s" % [walking, running])
	hands.stick = Vector2.ZERO
	await frames(25)
	check("letting go stops it", flat_speed() < 0.1)
	check("standing still is fine: no put-back", (await changes(240)) == 0 and not did.has("reset") and node.on_foot)

	# jump, the step, and the gap
	await put(HALFWAY, 0.0, true)
	var level := node.global_position.y
	hands.held = true
	await frames(6)
	hands.held = false
	var top := level
	for i in 60:
		await physics_frame
		top = maxf(top, node.global_position.y)
	check("a tap jumps", top - level > 0.9 and top - level < 1.5 and node.on_foot, "%.2f m" % (top - level))
	await put(97.0, 0.0, true)
	hands.stick = Vector2(0, -1)
	await frames(90)
	var blocked := at() < 100.0
	for k in 5:
		hands.held = true
		await frames(5)
		hands.held = false
		await frames(55)
		if at() > 101.0:
			break
	check("the step stops feet, and a jump clears it", blocked and at() > 100.5 and node.on_foot, "at %.1f m" % at())
	await put(111.5, 0.0, true)
	hands.stick = Vector2(0, -1)
	await frames(60)
	for k in 5:
		hands.held = true
		await frames(5)
		hands.held = false
		await frames(55)
		if at() > 115.0:
			break
	check("anyone in the gap can jump out", at() > 114.5 and node.on_foot, "at %.1f m" % at())

	# cancel, and a dive
	await put(HALFWAY, 0.0, true)
	hands.stick = Vector2(0, -1)
	await frames(30)
	hands.held = true
	await frames(25)
	hands.held = false
	hands.cancel = true
	await frames(30)
	check("sliding off the button: no jump, no dive", not did.has("jump") and not did.has("dive") and node.on_foot)
	hands.held = true
	await frames(25)
	hands.held = false
	await frames(12)
	await shot("dive")
	check("held while running, then let go: a dive", did.has("dive") and not did.has("jump") and not node.on_foot and node.get_speed() > 4.5, "%.1f m/s" % node.get_speed())
	await put(76.0, 0.0, true)
	hands.held = true
	await frames(30)
	hands.held = false
	await frames(5)
	check("held standing still, then let go: a jump, not a dive", did.has("jump") and not did.has("dive"))


func _margins() -> void:
	# the steep slope, reached on foot: down onto its belly, keeping its speed
	await put(153.0, 0.0, true)
	hands.stick = Vector2(0, -1)
	var before := 0.0
	for i in 300:
		before = node.get_speed()
		await physics_frame
		if not node.on_foot:
			break
	check("steep ground puts it on its butt, keeping its speed", node.on_butt and not node.on_foot and node.get_speed() > before - 0.5, "%.1f then %.1f m/s" % [before, node.get_speed()])
	check("and it stays down", (await changes(60)) == 0)

	# the button held across the change must not jump or dive
	await put(153.0, 0.0, true)
	hands.stick = Vector2(0, -1)
	await frames(10)
	hands.held = true
	for i in 300:
		await physics_frame
		if not node.on_foot:
			break
	await frames(10)
	var sat: bool = node.on_butt and not node.tucked
	hands.held = false
	await frames(20)
	check("a button held while it sits down does nothing, then or when let go", sat and node.on_butt and not did.has("jump") and not did.has("dive"))
	await put(76.0, 7.0)
	hands.held = true
	for i in 240:
		await physics_frame
		if node.on_foot:
			break
	await frames(5)
	hands.held = false
	await frames(20)
	check("a tuck held while it gets up does nothing when let go", node.on_foot and not did.has("jump") and not did.has("dive"))

	# still at the edges between the two
	await put(GENTLE, 0.0)
	var settling: int = await changes(60)
	check("a gentle slope: gets up once, then stands", node.on_foot and settling <= 1 and (await changes(180)) == 0, "%d at first" % settling)
	for spot: float in [66.0, 68.0, 70.0, 156.0, 158.0, 160.0, 162.0, 186.0, 188.0]:
		await put(spot, 0.0, true)
		var flips: int = await changes(240)
		check("no flicker standing at %d m" % int(spot), flips <= 2, "%d changes, ends %s" % [flips, "standing" if node.on_foot else "sliding"])

	# put down at rest on its belly, all over the places where the ground changes: wherever
	# it is, it must soon be up, or on its way down, by itself
	var held_up: Array = []
	for spot: int in [64, 66, 68, 70, 72, 74, 98, 99, 101, 102, 120, 124, 128, 132, 154, 156, 158, 160, 162, 182, 184, 186, 188, 190]:
		for lat: float in [-6.6, -5.0, -3.5, 0.0, 3.5, 5.0, 6.6]:
			hands.stick = Vector2.ZERO
			var s: float = course.start_s + spot
			node.place(Transform3D(Basis.looking_at(course.forward_at(s), Vector3.UP), course.surface_point(s, lat, 0.72)), 0.0)
			row["index"] = course.index_at(s)
			row["stuck"] = 0.0
			await frames(60)
			var rest := node.global_position
			await frames(60)
			if not node.on_foot and node.get_speed() < 0.6 and node.global_position.distance_to(rest) < 0.5:
				held_up.append("%d m, %.1f across, %d degrees" % [spot, lat, int(rad_to_deg(acos(clampf(node.ground_normal.y, -1.0, 1.0))))])
	check("nowhere holds a penguin still on its belly", held_up.is_empty(), "; ".join(held_up.slice(0, 6)) + (" and %d more" % (held_up.size() - 6) if held_up.size() > 6 else ""))

	# put back on the flat
	await put(HALFWAY, 0.0, true)
	race.reset_mine()
	await frames(30)
	check("put back on the flat: on its feet, where it was", node.on_foot and absf(at() - HALFWAY) < 1.5)


func pose_name() -> String:
	if node.tumbling:
		return "tumbling"
	return "foot" if node.on_foot else ("butt" if node.on_butt else "belly")


## Puts it `up` metres above the ground at `spot`, in a pose, and lets it fall.
func drop(spot: float, up: float, pose: String, speed := 0.0) -> void:
	hands.stick = Vector2.ZERO
	hands.held = false
	await frames(2)
	var s: float = course.start_s + spot
	node.place(Transform3D(Basis.looking_at(course.forward_at(s), Vector3.UP), course.surface_point(s, 0.0, 0.72 + up)), speed)
	row["index"] = course.index_at(s)
	hands.view = course.forward_at(s)
	node.safe_left = 0.0
	node.on_foot = pose == "foot"
	node.on_butt = pose == "butt"
	node.air_time = 0.3
	await frames(2)
	did.clear()


func _poses() -> void:
	# on its butt for a long time, and by the button onto its belly
	await put(153.0, 0.0, true)
	hands.stick = Vector2(0, -1)
	for i in 300:
		await physics_frame
		if node.on_butt:
			break
	hands.stick = Vector2.ZERO
	var stayed: bool = node.on_butt
	# ten seconds of it: put back up the long slope each time it nears the end
	for i in 600:
		await physics_frame
		if at() > 290.0:
			var keep: float = node.get_speed()
			node.place(Transform3D(Basis.looking_at(course.forward_at(course.start_s + 200.0), Vector3.UP), course.surface_point(course.start_s + 200.0, 0.0, 0.72)), minf(keep, 12.0))
			node.on_butt = true
			row["index"] = course.index_at(course.start_s + 200.0)
		if not node.on_butt:
			stayed = false
	check("stays on its butt for 10 s down a long slope", stayed, pose_name())
	await put(205.0, 10.0)
	node.on_butt = true
	await frames(10)
	var speed: float = node.get_speed()
	hands.held = true
	await frames(4)
	check("the button takes it from its butt to its belly and into a tuck, at the same speed", pose_name() == "belly" and node.tucked and absf(node.get_speed() - speed) < 1.0)
	var lifted := 0.0
	for i in 20:
		await physics_frame
		lifted = maxf(lifted, node.look._hop)
	hands.held = false
	await frames(10)
	check("letting go of that press doesn't jump, and the change is drawn as a hop", not did.has("jump") and lifted > 0.3 and node.grounded)
	hands.held = true
	await frames(10)
	hands.held = false
	await frames(4)
	check("the next press tucks and jumps as usual", did.has("jump"))

	# it lands the way it was in the air
	for c: Array in [["foot", HALFWAY, "foot"], ["foot", 205.0, "butt"], ["butt", 205.0, "butt"], ["belly", 205.0, "belly"], ["foot", STEEP, "butt"]]:
		await drop(c[1], 1.6, c[0])
		var seen_belly := false
		for i in 60:
			await physics_frame
			if c[0] != "belly" and pose_name() == "belly":
				seen_belly = true
		check("%s in the air, landing at %d m: %s" % [c[0], int(c[1]), c[2]], pose_name() == c[2] and not seen_belly, pose_name())
	for pose: String in ["butt", "belly"]:
		await drop(HALFWAY, 1.6, pose)
		node._belly_left = 5.0  # don't get up before it's looked at
		await frames(45)
		check("%s in the air, landing on the flat: still %s" % [pose, pose], pose_name() == pose, pose_name())
		node._belly_left = 0.0
		await frames(40)
		check("and, slow there, it gets up", pose_name() == "foot", pose_name())

	# tricks, finished and not, from each pose
	for pose: String in ["foot", "butt", "belly"]:
		await drop(205.0, 6.0, pose, 8.0)
		var first: int = node.trick
		hands.held = true
		await frames(24)
		var now: int = node.trick
		var clip: String = node.look.anim.clip
		hands.held = false
		for i in 120:
			await physics_frame
			if node.grounded:
				break
		await frames(3)
		check("a trick from the %s, landed clean: back as it was, with a cheer" % pose, did.has("flip") and not did.has("botch") and pose_name() == ("belly" if pose == "belly" else "butt") and node.cheer_left > 0.0, "%s, %s" % [pose_name(), str(did)])
		check("the next trick each time", now == (first + 1) % 3 and clip == "trick_%d" % (now + 1), clip)
		await drop(205.0, 1.6, pose, 8.0)
		hands.held = true
		for i in 90:
			await physics_frame
			if node.tumbling:
				break
		var after: float = node.get_speed()
		hands.held = false
		check("landed mid-trick from the %s: one tumble" % pose, node.tumbling and did.count("botch") == 1 and not did.has("hit") and after > 3.0, "%.1f m/s" % after)
		await frames(75)
		check("a tumble on a slope ends on its belly", pose_name() == "belly" and node.stunned <= 0.0, pose_name())
	await drop(205.0, 14.0, "belly", 8.0)
	var seen := {}
	hands.held = true
	for i in 100:
		await physics_frame
		seen[node.trick] = true
		if node.time_to_land() < 0.35:
			break
	hands.held = false
	check("held longer, it goes on to the next trick", seen.size() >= 2, str(seen.keys()))
	await frames(60)

	# hits in each pose, and the safe time after
	for pose: String in ["foot", "butt", "belly"]:
		await put(HALFWAY if pose == "foot" else 205.0, 0.0 if pose == "foot" else 10.0, pose == "foot")
		node.on_butt = pose == "butt"
		node.safe_left = 0.0
		var speed_before: float = node.get_speed()
		node.spin_out()
		await frames(2)
		var clip: String = node.look.anim.clip
		check("hit on its %s" % pose, node.stunned > 0.5 and node.tumbling == (pose != "belly") and clip == ("tumble" if pose != "belly" else "spin_out"), "%s, %.1f then %.1f m/s" % [clip, speed_before, node.get_speed()])
		check("and not knocked down again while down", not node.spin_out() and did.count("hit") == 1)
		await frames(84)
		var up_again := pose_name()
		check("ends %s, and is safe for a moment" % ("standing" if pose == "foot" else "on its belly"), up_again == ("foot" if pose == "foot" else "belly") and node.stunned <= 0.0 and not node.spin_out(), up_again)

	# knocks: a run into the step is nothing, a hard one is a tumble
	await put(97.0, 0.0, true)
	hands.stick = Vector2(0, -1)
	await frames(90)
	check("running into the step doesn't knock it over", node.on_foot and not did.has("hit"))
	await put(97.0, 14.0)
	node.safe_left = 0.0
	node.on_butt = true
	node._belly_left = 5.0
	for i in 40:
		await physics_frame
		if node.tumbling:
			break
	check("sliding hard into it on its butt does, once", node.tumbling and did.count("hit") == 1, pose_name())
	await frames(80)
	check("and it ends up able to go on", node.stunned <= 0.0 and not node.tumbling, pose_name())

	# cheers are cut short by anything
	await put(205.0, 10.0)
	node.cheer()
	var started: bool = node.cheer_left > 0.0
	hands.stick = Vector2(1, 0)
	await frames(3)
	check("steering cuts a cheer short", started and node.cheer_left <= 0.0)
	hands.stick = Vector2.ZERO
	await frames(20)
	node.cheer()
	hands.held = true
	await frames(3)
	check("so does a tuck", node.cheer_left <= 0.0)
	hands.held = false

	# a tuck turns less
	var turned: Array = []
	for tucking: bool in [false, true]:
		await put(205.0, 14.0)
		hands.held = tucking
		await frames(5)
		var from: Vector3 = node.linear_velocity
		hands.stick = Vector2(0.6, 0)
		await frames(15)
		turned.append(absf(from.signed_angle_to(node.linear_velocity, node.ground_normal)))
		hands.stick = Vector2.ZERO
		hands.cancel = true
		hands.held = false
	check("a tuck turns about half as much", turned[1] < turned[0] * 0.65 and turned[1] > turned[0] * 0.3, "%.2f against %.2f rad" % [turned[1], turned[0]])


## On foot the camera must not turn with the stick (the stick is read through it).
func _camera() -> void:
	await put(HALFWAY, 0.0, true)
	var real: Node = Controls.new()
	root.add_child(real)
	node.controls = real
	await frames(90)
	var yaw := cam.global_rotation.y
	var from := node.global_position
	var most := 0.0
	for way: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0.7, 0.7)]:
		real.touch_stick = way
		for i in 45:
			await physics_frame
			most = maxf(most, absf(angle_difference(yaw, cam.global_rotation.y)))
	check("the camera keeps still however the stick is pushed", most < deg_to_rad(3.0) and node.global_position.distance_to(from) > 0.5, "%.2f degrees" % rad_to_deg(most))
	node.controls = hands
	real.queue_free()


## One start: holds the button as `plan` says ([seconds before GO, down or up]...), then
## runs (or not) and jumps when `jump_at` metres from the edge (or not, if negative).
func _start(plan: Array, run := true, jump_at := -1.0, cancel_at := -1.0) -> Dictionary:
	new_race(1)
	await frames(5)
	race.start_countdown(3.0)
	hands.stick = Vector2(0, -1) if run else Vector2.ZERO
	var from := node.global_position
	var next := 0
	var moved := 0.0
	var revved := 0.0
	while race.phase != race.Phase.RACING:
		if next < plan.size() and race.countdown <= float(plan[next][0]):
			hands.held = bool(plan[next][1])
			next += 1
		if cancel_at > 0.0 and race.countdown <= cancel_at:
			cancel_at = -1.0
			hands.cancel = true
		await physics_frame
		moved = maxf(moved, node.global_position.distance_to(from))
		revved = maxf(revved, node.rev)
	var top := 0.0
	var still := 0.0
	var time := 0.0
	var edge := -1.0
	var left := 60 * 9
	var tapped := false
	var on_line := true
	while left > 0 and at() < 30.0:
		left -= 1
		await physics_frame
		time += 1.0 / 60.0
		if edge < 0.0 and node.edge_gap < 0.0:
			edge = time
			if tapped:
				await frames(6)
				time += 0.1
				await shot("off_the_edge")
		if node.on_foot:
			top = maxf(top, flat_speed())
		if on_line and node.global_position.distance_to(from) < 0.3:
			still = time
		else:
			on_line = false
		if not tapped and node.grounded and jump_at >= 0.0 and node.edge_gap < jump_at:
			tapped = true
			hands.held = true
		elif tapped and hands.held:
			hands.held = false
		if not run and time > 2.0:
			break
	var speed: float = node.get_speed()
	await frames(40)
	return {"did": did.duplicate(), "top": top, "still": still, "time": time, "edge": edge, "moved": moved, "rev": revved, "speed": speed, "later": node.get_speed(), "belly": not node.on_foot and not node.on_butt, "butt": node.on_butt, "at": at()}


func _starts() -> void:
	var r: Dictionary = await _start([])
	check("no hold: a normal run, about 2 to 3 s to the edge, held still before GO", r["top"] < 3.6 and r["edge"] > 2.0 and r["edge"] < 3.0 and r["moved"] < 0.1 and not r["did"].has("start_boost") and not r["did"].has("slip"), "%.1f s to the edge, %.1f m/s" % [r["edge"], r["top"]])
	check("no jump: drops onto the slide, on its butt, no edge boost", r["butt"] and not r["did"].has("edge") and not r["did"].has("jump") and r["later"] > 2.0, "%.1f m/s" % r["later"])
	var plain: float = r["time"]
	r = await _start([[0.3, true]])
	check("too short a hold: nothing", not r["did"].has("start_boost") and not r["did"].has("slip") and r["top"] < 3.6, "held %.2f s" % r["rev"])
	check("a button held through GO neither jumps nor dives", not r["did"].has("jump") and not r["did"].has("dive"))
	r = await _start([[0.9, true]])
	check("the best hold: a burst of running", r["did"].has("start_boost") and r["top"] > 4.8 and not r["did"].has("jump") and not r["did"].has("dive"), "held %.2f s, %.1f m/s" % [r["rev"], r["top"]])
	var best: float = r["top"]
	r = await _start([[0.6, true]])
	check("early in the window: a smaller one", r["did"].has("start_boost") and r["top"] > 3.6 and r["top"] < best, "%.1f m/s" % r["top"])
	r = await _start([[1.8, true]])
	check("too long: a spin-out on the spot for about a second, then it runs", r["did"].has("slip") and not r["did"].has("start_boost") and r["still"] > 0.8 and r["still"] < 1.6 and r["at"] > 2.0, "still for %.1f s" % r["still"])
	r = await _start([[2.5, true], [1.5, false], [0.9, true]])
	check("let go and pressed again: counts from the second press", r["did"].has("start_boost") and not r["did"].has("slip"))
	r = await _start([[0.9, true], [0.2, false]])
	check("let go before GO: nothing, and no jump", not r["did"].has("start_boost") and not r["did"].has("slip") and not r["did"].has("jump"))
	r = await _start([[1.8, true]], true, -1.0, 0.8)
	check("slid off the button before GO: nothing", not r["did"].has("start_boost") and not r["did"].has("slip"))
	r = await _start([], true, 0.6)
	check("a jump near the edge, landed: faster than dropping off", r["did"].has("jump") and r["did"].has("edge") and r["belly"] and r["time"] < plain - 0.1, "%.2f against %.2f s to 30 m" % [r["time"], plain])
	r = await _start([], true, 5.0)
	check("a jump too early: back on the platform, no edge boost", r["did"].has("jump") and not r["did"].has("edge") and r["butt"])
	r = await _start([], false)
	check("nobody has to go: standing on the platform is fine", node.on_foot and r["at"] < 0.0)
	hands.stick = Vector2(0, 1)
	await frames(200)
	check("backward: stopped by the back of the platform", float(row["s"]) > 0.0 and node.on_foot and node.grounded, "%.1f m from the back" % float(row["s"]))
	hands.stick = Vector2(1, 0)
	await frames(300)
	check("sideways: kept on the platform", absf(float(row["lat"])) < course.half_width + 1.2 and at() < 0.0 and node.get_speed() < 1.0, "%.1f m across" % float(row["lat"]))
	# a held button reads on the model
	new_race(1)
	race.start_countdown(3.0)
	hands.held = true
	await frames(70)
	check("holding it runs on the spot, faster and faster", node.look.anim.clip == "run" and node.look.anim.rate > 2.0)
	await shot("rev")
	await frames(40)
	await shot("rev_too_long")


func _full_grid() -> void:
	new_race(8)
	hands.stick = Vector2(0, -1)
	race.start_countdown(2.2)
	while race.phase != race.Phase.RACING:
		await physics_frame
	await frames(40)
	await shot("grid_run")
	var ids := {}
	var first := -1.0
	var last := -1.0
	for i in 60 * 10:
		await physics_frame
		for r: Dictionary in race.racers:
			if not ids.has(r["id"]) and float(r["s"]) > course.platform_edge + 2.0:
				ids[r["id"]] = true
				last = i / 60.0
				if first < 0.0:
					first = last
		if ids.size() == 8:
			break
	check("all eight get off the platform without jamming", ids.size() == 8, "%d off, from %.1f to %.1f s" % [ids.size(), first, last])
