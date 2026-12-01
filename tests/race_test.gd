extends SceneTree
## The real race on the track core's small test course:
##
##     godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s res://tests/race_test.gd [-- solo numbers]
##
## `solo` is one penguin with a plain driver: three laps, a launch and a landing each lap,
## the finish, rolling on after it, and being put back from the ground, the air and an edge.
## `numbers` also prints where each lap's time goes.

const Race := preload("res://scripts/race.gd")
const Track := preload("res://scripts/track/track.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const COURSE := ["small", "res://tests/small_course_data.json"]
## `course=<id>` runs just the laps on one of the game's own courses, or the dev course.
const DEV_COURSE := ["dev_track", "res://data/courses/dev_track.json"]
const DT := 1.0 / 60.0

var track: Node3D
var race: Node3D
var hands: Hands
var failed := 0
var numbers := false
var heard := {}


class Hands extends Node:
	var stick := Vector2.ZERO
	var view := Vector3.FORWARD
	var held := false
	func poll() -> Dictionary:
		return {"stick": stick, "view": view, "action": held, "throw": false, "cancel": false}


## A plain driver: steers for the line, tucks where it's fairly straight, rides the hills,
## and taps to jump at the platform's edge and at steps. It is told which way to go.
class Driver:
	var race: Node3D
	var row: Dictionary
	var hands: Hands
	var aim := TrackMap.State.new()
	var tap := 0
	var tucks := true
	var way := 0
	func step() -> void:
		var map: RefCounted = race.map
		var node: Node3D = row["node"]
		var at: TrackMap.State = row["at"]
		for n in at.route.size():
			if at.route[n] < 0:
				at.route[n] = way
		map.ahead(at.piece, at.s, at.route, 5.0 + node.get_speed() * 0.5, aim)
		var forward: Vector3 = node.track_forward
		var flat := Vector3(forward.x, 0, forward.z).normalized()
		hands.view = flat
		var target: Vector3 = map.surface_point(aim.piece, aim.s, map.best_line(aim.piece, aim.s))
		if map.data.pieces[aim.piece].launch >= 0:
			target = node.global_position + flat * 5.0
		var to := target - node.global_position
		tap -= 1
		if node.on_foot:
			hands.stick = Vector2(to.dot(flat.cross(Vector3.UP)), -to.dot(flat)).normalized()
			if tap < -40 and node.grounded and (map.next_step_up(at, 1.3) >= 0.0 or (node.edge_gap > 0.0 and node.edge_gap < 1.0)):
				tap = 5
			hands.held = tap > 0
			return
		var v := Vector3(node.linear_velocity.x, 0, node.linear_velocity.z).normalized()
		hands.stick = Vector2(clampf(-v.cross(Vector3(to.x, 0, to.z).normalized()).y * 4.0, -1.0, 1.0), 0.0)
		if node.waving:
			hands.held = race.hold_now(node)
		else:
			# held only on the ground, so it never starts a trick
			hands.held = tucks and node.grounded and not node.arc


func _initialize() -> void:
	_run()


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, "" if detail == "" else "  (%s)" % detail])


func _new_race(count: int) -> void:
	if race != null:
		race.free()
	heard = {}
	race = Race.new()
	root.add_child(race)
	var grid: Array = []
	for i in count:
		grid.append({"id": i, "seat": 0 if i == 0 else -1, "name": "P%d" % i, "skin": "l_0_0_0", "bot": i > 0})
	race.setup(track, grid, 0, true, true, "normal", hands)
	race.event.connect(func(kind: String, _data: Dictionary) -> void: heard[kind] = int(heard.get(kind, 0)) + 1)
	race.start_countdown(0.2)


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	numbers = args.has("numbers")
	track = Track.new()
	root.add_child(track)
	var which: Array = COURSE
	for arg in args:
		if arg.begins_with("course="):
			var id := arg.get_slice("=", 1)
			which = DEV_COURSE if id == DEV_COURSE[0] else [id, "res://data/courses/courses.json"]
	track.build(which[0], which[1])
	hands = Hands.new()
	root.add_child(hands)
	for i in 5:
		await physics_frame
	await _laps()
	if which == COURSE:
		await _put_back()
	print("RACE: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed > 0 else 0)


func _laps() -> void:
	_new_race(1)
	var gate_seen := []
	var driver := Driver.new()
	driver.race = race
	driver.row = race.mine()
	driver.hands = hands
	var r: Dictionary = driver.row
	var at: TrackMap.State = r["at"]
	var node: RigidBody3D = r["node"]
	var laps: Array = []
	var lap := 0
	var last := race.clock as float
	var times := {}
	var ways := {}
	var flights := 0
	var jump := 0.0
	var landing_ok := true
	var landed_tumbling := 0
	var stood := 0.0
	var steepest := 0.0
	var bank := {}
	var before := node.global_position
	var was := -1
	var worst := ""
	var step := 0
	while step < 60 * 330 and not bool(r["finished"]):
		step += 1
		driver.way = at.lap % 2
		driver.step()
		await physics_frame
		var piece: Object = race.map.data.pieces[at.piece]
		var id: String = piece.id
		times[id] = float(times.get(id, 0.0)) + DT
		if race.map.data.pieces[at.piece].split >= 0:
			ways["%d:%s" % [at.lap, id]] = true
		if node.on_foot:
			stood += DT
		var moved := node.global_position.distance_to(before)
		if moved > jump and race.phase == Race.Phase.RACING and int(heard.get("respawn", 0)) == 0:
			jump = moved
			worst = "%s %.0f m" % [id, at.s]
		before = node.global_position
		if was >= 0 and at.launch < 0:
			flights += 1
			landed_tumbling += int(node.tumbling)
			landing_ok = landing_ok and node.collision_layer != 0 and not node.arc and node.get_speed() > 10.0
		was = at.launch
		if id == "bank_turn":
			bank["max"] = maxf(float(bank.get("max", 0.0)), absf(node.track_rise))
			bank["gap"] = maxf(float(bank.get("gap", -9.0)), node.ground_clear)
			bank["low"] = minf(float(bank.get("low", 9.0)), node.ground_clear)
			if not node.grounded:
				bank["air"] = int(bank.get("air", 0)) + 1
		if at.lap != lap:
			if lap > 0:
				laps.append(snappedf(race.clock - last, 0.01))
				if numbers:
					print("LAP %d: %.1f s  %s" % [lap, race.clock - last, _parts(times)])
			lap = at.lap
			last = race.clock
			times = {}
	if numbers:
		print("LAST: %.1f s  %s" % [race.clock - last, _parts(times)])
		print("on foot %.1f s in all; ways %s; heard %s; biggest step %.2f m at %s; bank turn %s" % [stood, str(ways.keys()), str(heard), jump, worst, str(bank)])
	check("finishes three laps", bool(r["finished"]) and at.lap == 3, "in %.1f s, laps %s; now on %s %.0f m, side %.1f, height %.1f, progress %.2f" % [race.clock, str(laps), race.map.data.pieces[at.piece].id, at.s, at.lat, at.height, float(r["progress"])])
	check("without being put back more than once", int(heard.get("respawn", 0)) <= 1, "%d times" % int(heard.get("respawn", 0)))
	check("a launch and a landing for each lap, upright and solid again", flights >= 2 and landing_ok and landed_tumbling == 0, "%d flights, %d landed tumbling" % [flights, landed_tumbling])
	check("the slip road opens at the start and closes after", race._slip_open == false and not track._mesh.slip_gate.disabled, "" if track._mesh.slip_gate != null else "no gate")
	var blocked := _gate()
	track.set_slip_open(true)
	for i in 3:
		await physics_frame
	var open := _gate()
	track.set_slip_open(false)
	check("the closed gate stops things and the open one doesn't", blocked.x == blocked.y and blocked.y > 0 and open.x == 0, "closed %s, open %s rays stopped" % [str(blocked), str(open)])
	if track.data.id == "small":
		check("both ways at the split get used", ways.keys().any(func(k: String) -> bool: return k.ends_with("b_left")) and ways.keys().any(func(k: String) -> bool: return k.ends_with("b_right")))
	# it rolls on, and nothing more is counted
	var from: float = at.s
	var piece_was := at.piece
	hands.held = false
	hands.stick = Vector2.ZERO
	for i in 120:
		await physics_frame
	check("it rolls on after the finish, and nothing more is counted", at.lap == 3 and float(r["progress"]) == 3.0 and (at.piece != piece_was or at.s > from + 5.0) and not at.off, "from %.0f to piece %s %.0f m" % [from, race.map.data.pieces[at.piece].id, at.s])


## [how many rays through the slip road's gate are stopped, how many were tried].
func _gate() -> Vector2i:
	var shape: CollisionShape3D = track._mesh.slip_gate
	var faces: PackedVector3Array = shape.shape.get_faces()
	var out := Vector2i.ZERO
	for k in range(0, faces.size() - 2, 3):
		var mid: Vector3 = shape.global_transform * ((faces[k] + faces[k + 1] + faces[k + 2]) / 3.0)
		var across: Vector3 = (faces[k + 1] - faces[k]).cross(faces[k + 2] - faces[k]).normalized()
		for side: float in [0.5, -0.5]:
			var ray := PhysicsRayQueryParameters3D.create(mid + across * side, mid - across * side, 4)
			ray.hit_back_faces = true
			out += Vector2i(0 if root.world_3d.direct_space_state.intersect_ray(ray).is_empty() else 1, 1)
	return out


func _parts(times: Dictionary) -> String:
	var out := ""
	for id: String in times:
		out += "%s %.1f  " % [id, float(times[id])]
	return out


## On to the main loop at one piece, sliding: for trying things in one place.
func _put(r: Dictionary, id: String, s: float, lat: float, speed: float, lift := 0.75) -> void:
	var at: TrackMap.State = r["at"]
	for p in race.map.data.pieces:
		if p.id == id:
			at.piece = p.index
	at.s = s
	at.lat = lat
	at.launch = -1
	at.index = race.map._index_at(race.map.data.pieces[at.piece], s)
	r["index"] = at.index
	at.safe_piece = at.piece
	at.safe_s = s
	at.safe_lat = lat
	var frame := TrackMap.Frame.new()
	race.map.frame(at.piece, s, frame)
	r["node"].place(Transform3D(Basis.looking_at(Vector3(frame.forward.x, 0, frame.forward.z).normalized(), Vector3.UP), race.map.surface_point(at.piece, s, lat, lift)), speed)
	r["node"].safe_left = 0.0


func _put_back() -> void:
	_new_race(1)
	var r: Dictionary = race.mine()
	var at: TrackMap.State = r["at"]
	var node: RigidBody3D = r["node"]
	for i in 30:
		await physics_frame
	hands.held = false
	hands.stick = Vector2.ZERO
	for trial: Array in [["from under the ground", -6.0, 0.0], ["from high in the air", 60.0, 0.0], ["from over an edge", 1.0, 30.0]]:
		_put(r, "open_slope", 60.0, 0.0, 12.0)
		for i in 30:
			await physics_frame
		var was := int(heard.get("respawn", 0))
		var good: Vector3 = race.map.surface_point(at.safe_piece, at.safe_s, at.safe_lat)
		var frame := TrackMap.Frame.new()
		race.map.frame(at.piece, at.s, frame)
		node.place(Transform3D(Basis.looking_at(Vector3(frame.forward.x, 0, frame.forward.z).normalized(), Vector3.UP), node.global_position + Vector3.UP * float(trial[1]) + frame.right * float(trial[2])), 2.0)
		var waited := 0
		while int(heard.get("respawn", 0)) == was and waited < 300:
			waited += 1
			await physics_frame
		var near := node.global_position.distance_to(good)
		for i in 40:
			await physics_frame
		check("put back " + str(trial[0]), int(heard.get("respawn", 0)) > was and near < 12.0 and not at.off and at.height < 2.0, "after %.1f s, %.1f m from its last good place; then height %.2f, %s %.0f m" % [waited * DT, near, at.height, race.map.data.pieces[at.piece].id, at.s])
		# let the 8 seconds go by, so the next isn't "again"
		race.clock += 9.0
	# in a launch it goes back before the launch
	for p in race.map.data.pieces:
		if p.launch >= 0:
			_put(r, race.map.data.pieces[race.map.data.launches[p.launch].before].id, race.map.data.pieces[race.map.data.launches[p.launch].before].length - 3.0, 0.0, 9.0)
	var waited := 0
	while at.launch < 0 and waited < 120:
		waited += 1
		hands.stick = Vector2(0, -1)
		hands.view = Vector3(node.track_forward.x, 0, node.track_forward.z).normalized()
		await physics_frame
	for i in 60:
		await physics_frame
	var flying: bool = at.launch >= 0 and node.arc
	race.reset_mine()
	for i in 20:
		await physics_frame
	check("put back in a launch, to before it", flying and at.launch < 0 and not node.arc and node.collision_layer != 0, "in the launch: %s; now on %s %.0f m" % [flying, race.map.data.pieces[at.piece].id, at.s])
