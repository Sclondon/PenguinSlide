extends "res://tests/yard_test.gd"
## The rolling hills, on a small map of their own: a straight row and one on a gentle bend,
## with four scripted drivers (nothing held, held all the way, good timing, mashing).
##
##     godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s res://tests/waves_test.gd [-- numbers all]
##
## `numbers` prints every run. `all` adds what isn't checked as a rule yet: shrunk racers, the
## bend, presses a little early or late, and the rest of the special cases. Other frame
## rates (--fixed-fps 30 and 120) pass without `all`, and have not been tried with it.

const HILLS := {"waves": {"count": 6, "height": 2.2, "grow": 0.05, "broad": 0.1}}
const STRAIGHT := {"name": "Hills", "half_width": 8.0, "seed": 5, "segments": [[60, 0, 13], [135, 0, 13, HILLS], [150, 0, 13]], "ramps": [], "snowmen": 0}
const BENT := {"name": "Bent", "half_width": 8.0, "seed": 5, "segments": [[60, 0, 13], [135, 40, 13, HILLS], [150, 0, 13]], "ramps": [], "snowmen": 0}

var section := {}
## Each hill: where it starts in the row, its length and its height.
var hills: Array = []
var numbers := false
var everything := false


func _run() -> void:
	await process_frame
	numbers = OS.get_cmdline_user_args().has("numbers")
	everything = OS.get_cmdline_user_args().has("all")
	out = ""
	hands = Hands.new()
	root.add_child(hands)
	cam = ChaseCam.new()
	root.add_child(cam)
	cam.make_current()
	for map: Array in [["straight", STRAIGHT], ["on a bend", BENT]] if everything else [["straight", STRAIGHT]]:
		await _build(map[1])
		if map[0] == "straight":
			_shape()
		await _compare(map[0])
	await _build(STRAIGHT)
	await _button()
	print("WAVES: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed > 0 else 0)


func _build(def: Dictionary) -> void:
	if race != null:
		race.free()
		race = null
	if course != null:
		course.free()
	course = Course.new()
	root.add_child(course)
	course.build("hills", def)
	section = course.waves[0]
	hills = []
	var row_length := float(section["to"]) - float(section["from"])
	var at_hill := 0.0
	for k in int(section["count"]):
		hills.append(course.Waves.hill_at(at_hill + 0.01, row_length, section["count"], section["height"], section["grow"]))
		at_hill += hills[-1].y
	new_race(1)
	race.start_countdown(0.05)
	await frames(10)


func set_off(before: float, speed: float, small := false, which := "belly", lift := 0.0) -> void:
	hands.stick = Vector2.ZERO
	hands.held = false
	await frames(2)
	var s: float = float(section["from"]) - before
	node.small_left = 0.0
	node.size = 1.0
	node.place(Transform3D(Basis.looking_at(course.forward_at(s), Vector3.UP), course.surface_point(s, 0.0, 0.72 + lift)), speed)
	row["index"] = course.index_at(s)
	node.track_s = s
	node._flying = lift > 0.0
	node.air_time = 0.5 if lift > 0.0 else 0.0
	node.safe_left = 0.0
	node.on_butt = which == "butt"
	if which == "foot":
		node.stand()
	if small:
		node.small_left = 99.0
	did.clear()


## Keeps to the middle, as anyone would.
func keep_straight() -> void:
	var ahead: Vector3 = course.surface_point(node.track_s + 14.0, 0.0) - node.global_position
	var v: Vector3 = node.linear_velocity
	if Vector2(v.x, v.z).length() > 1.0:
		var off := atan2(Vector3(v.x, 0, v.z).cross(Vector3(ahead.x, 0, ahead.z)).y, Vector3(v.x, 0, v.z).dot(Vector3(ahead.x, 0, ahead.z)))
		hands.stick = Vector2(clampf(-off / 0.35, -1.0, 1.0), 0.0)


## One run through the hills and a little past. `late` shifts a well-timed driver (seconds).
func ride(driver: String, speed: float, small := false, late := 0.0, which := "belly") -> Dictionary:
	await set_off(3.0, speed, small, which)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11 + int(speed)
	var next_flip := 0.0
	var mash := false
	var r := {"time": 0.0, "crests": [], "air": 0.0, "best": 0, "slow": INF, "stood": false, "tumbled": false, "off": false, "back": false, "jolt": 0.0, "jumped": false, "rough": 0, "smooth": 0, "out": 0.0, "after": 0.0}
	var to := float(section["to"])
	var crest := 0
	var last_s := -INF
	var last_speed := speed
	var entered := false
	var begin: int = Engine.get_physics_frames()
	for i in 60 * 40:
		match driver:
			"nothing":
				hands.held = false
			"held":
				hands.held = true
			"timed":
				hands.held = race.hold_now(node, -late)
			"mash":
				next_flip -= 1.0 / 60.0
				if next_flip <= 0.0:
					mash = not mash
					next_flip = rng.randf_range(0.1, 0.6)
				hands.held = mash
		keep_straight()
		await physics_frame
		var s: float = node.track_s
		var now: float = node.get_speed()
		if not entered and s >= float(section["from"]):
			entered = true
			begin = Engine.get_physics_frames()
		if not entered:
			last_speed = now
			continue
		if s < last_s - 0.3:
			r["back"] = true
		last_s = s
		if node._flying:
			r["air"] += 1.0 / 60.0
		r["best"] = maxi(r["best"], node.smooth_run)
		r["slow"] = minf(r["slow"], now)
		r["stood"] = r["stood"] or (node.on_foot and which != "foot")
		r["tumbled"] = r["tumbled"] or node.tumbling or node.stunned > 0.0
		r["off"] = r["off"] or absf(float(row["lat"])) > course.half_width
		if not did.has("rough"):
			r["jolt"] = maxf(r["jolt"], last_speed - now)
		last_speed = now
		if crest < hills.size() and s >= float(section["from"]) + hills[crest].x + hills[crest].y - 0.5:
			r["crests"].append(snappedf(now, 0.1))
			crest += 1
		if s >= to and float(r["out"]) == 0.0:
			driver = "after"
			hands.held = false
			hands.cancel = true
			r["time"] = (Engine.get_physics_frames() - begin) / 60.0
			r["out"] = now
		if s >= to + 80.0:
			r["after"] = now
			r["whole"] = (Engine.get_physics_frames() - begin) / 60.0
			break
	r["jumped"] = did.has("jump")
	r["rough"] = did.count("rough")
	r["smooth"] = did.count("smooth")
	hands.held = false
	hands.cancel = true
	await frames(2)
	return r


func tell(name: String, r: Dictionary) -> void:
	if numbers:
		print("RUN %s: %.2f s (%.2f with 80 m after), crests %s, out %.1f, 80 m on %.1f; air %.1f s, %d smooth (%d in a row), %d rough; slowest %.1f, jolt %.1f%s%s%s%s" % [
			name, r["time"], r.get("whole", -1.0), str(r["crests"]), r["out"], r["after"], r["air"], r["smooth"], r["best"], r["rough"], r["slow"], r["jolt"],
			" STOOD" if r["stood"] else "", " TUMBLED" if r["tumbled"] else "", " OFF" if r["off"] else "", " BACK" if r["back"] else ""])


func sound(r: Dictionary) -> bool:
	return float(r["time"]) > 0.0 and not r["stood"] and not r["tumbled"] and not r["off"] and not r["back"] and float(r["slow"]) > 1.5


func _shape() -> void:
	var worst_slope := 0.0
	var worst_mesh := 0.0
	var worst_side := 0.0
	var space := course.get_world_3d().direct_space_state
	var before: Vector3 = course.normal_at(float(section["from"]) - 2.0, 0.0)
	var s := float(section["from"]) - 2.0
	while s < float(section["to"]) + 2.0:
		var normal: Vector3 = course.normal_at(s, 0.0)
		worst_slope = maxf(worst_slope, rad_to_deg(before.angle_to(normal)))
		before = normal
		for lat: float in [0.0, 4.0]:
			var point: Vector3 = course.surface_point(s, lat)
			var params := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 2.0, point - Vector3.UP * 2.0, 1)
			var hit := space.intersect_ray(params)
			var gap: float = absf((hit.position as Vector3).y - point.y) if not hit.is_empty() else 9.0
			if lat == 0.0:
				worst_mesh = maxf(worst_mesh, gap)
			else:
				worst_side = maxf(worst_side, gap)
		s += 0.1
	check("no kinks: the slope turns smoothly, in and out", worst_slope < 1.2, "at most %.2f degrees in 0.1 m" % worst_slope)
	check("the ground that is hit is the curve the physics uses", worst_mesh < 0.02, "within %.0f mm down the middle, %.0f mm halfway up the side" % [worst_mesh * 1000.0, worst_side * 1000.0])
	var lengths: Array = hills.map(func(h: Vector3) -> String: return "%.0f m, %.1f m" % [h.y, h.z])
	print("   hills: ", lengths)


func _compare(where: String) -> void:
	for small: bool in [false, true] if everything else [false]:
		for speed: float in [4.0, 20.0, 32.0]:
			var name := "%s, %s, from %d m/s" % [where, "small" if small else "normal size", int(speed)]
			var runs := {}
			# (from a near stop, just whether doing nothing gets through)
			for driver: String in ["nothing", "held", "timed", "mash"] if everything or speed > 10.0 else ["nothing"]:
				runs[driver] = await ride(driver, speed, small)
				tell("%s, %s" % [name, driver], runs[driver])
			var all_sound := true
			for driver: String in runs:
				all_sound = all_sound and sound(runs[driver])
			check("%s: everyone gets through, without stopping, standing, tumbling or leaving" % name, all_sound)
			if runs.size() == 1:
				continue
			var won: float = float(runs["nothing"]["time"]) - float(runs["timed"]["time"]) if all_sound else 0.0
			check("%s: timing beats nothing, mashing and holding, and holding loses to nothing" % name,
				all_sound and won > 0.2 and runs["timed"]["time"] < runs["mash"]["time"] - 0.1 and runs["held"]["time"] > runs["nothing"]["time"],
				"timing wins %.2f s; nothing %.2f, held %.2f, timed %.2f, mash %.2f" % [won, runs["nothing"]["time"], runs["held"]["time"], runs["timed"]["time"], runs["mash"]["time"]])
			if speed == 20.0 and not small:
				check("%s: a perfect run wins 1 to 1.5 s" % name, won >= 1.0 and won <= 1.5, "%.2f s" % won)
				var per_hill: float = float(runs["timed"]["time"]) / hills.size()
				check("%s: a hill takes 0.8 to 1.2 s, and good timing flies" % name, per_hill > 0.8 and per_hill < 1.2 and runs["timed"]["air"] > 0.5, "%.2f s a hill, %.1f s in the air" % [per_hill, runs["timed"]["air"]])
				check("%s: and it wears off smoothly after" % name, runs["timed"]["after"] < runs["timed"]["out"] and runs["timed"]["jolt"] < 2.5, "%.1f then %.1f m/s" % [runs["timed"]["out"], runs["timed"]["after"]])


func _button() -> void:
	var perfect := await ride("timed", 20.0)
	var nothing := await ride("nothing", 20.0)
	for late: float in [-0.12, -0.06, 0.06, 0.12] if everything else []:
		var r := await ride("timed", 20.0, false, late)
		tell("%.2f s %s" % [absf(late), "late" if late > 0.0 else "early"], r)
		check("pressing %.2f s %s is still clearly better than nothing" % [absf(late), "late" if late > 0.0 else "early"], sound(r) and float(nothing["time"]) - float(r["time"]) > (float(nothing["time"]) - float(perfect["time"])) * 0.5, "wins %.2f s of %.2f" % [float(nothing["time"]) - float(r["time"]), float(nothing["time"]) - float(perfect["time"])])

	# in holding, out holding
	await set_off(14.0, 18.0)
	hands.held = true
	await frames(10)
	var tucked_before: bool = node._hold == "tuck"
	while node.track_s < float(section["from"]) + 3.0:
		await physics_frame
	check("held on the way in: carries on as a hold, with no jump or trick", tucked_before and node._hold == "wave" and not did.has("jump") and node.flip_angle == 0.0)
	hands.held = false
	await frames(20)
	check("letting go on the hills doesn't jump", not did.has("jump"))
	await set_off(-115.0, 22.0)
	hands.held = true
	await frames(3)
	var most_up := 0.0
	var as_tuck := false
	for i in 240:
		keep_straight()
		await physics_frame
		if node.track_s > float(section["to"]):
			if node.grounded and not node._flying:
				as_tuck = as_tuck or node._hold == "tuck"
			else:
				most_up = maxf(most_up, node.flip_angle)
		if node.track_s > float(section["to"]) + 30.0:
			break
	var none_yet: bool = not did.has("jump")
	hands.held = false
	await frames(3)
	check("held on the way out: a tuck once it's down, no trick, and letting go then jumps", as_tuck and none_yet and most_up == 0.0 and did.has("jump"), "tuck %s, jumped early %s, turned %.1f, jumped %s" % [as_tuck, not none_yet, most_up, did.has("jump")])

	# in the air: heavier comes down sooner
	var falls: Array = []
	for held: bool in [false, true]:
		await set_off(-50.0, 18.0, false, "belly", 4.0)
		await frames(4)
		hands.held = held
		var t := 0
		while not (node.grounded and not node._flying) and t < 200:
			await physics_frame
			t += 1
		falls.append(t / 60.0)
		hands.held = false
		hands.cancel = true
		await frames(3)
	check("held in the air: down sooner, and no trick", falls[1] < falls[0] * 0.8 and node.flip_angle == 0.0 and not did.has("flip"), "%.2f against %.2f s" % [falls[1], falls[0]])

	# a trick under way on the way in is still a trick
	await set_off(8.0, 18.0, false, "belly", 7.0)
	await frames(3)
	hands.held = true
	await frames(14)
	var turning: bool = node.flip_angle > 1.0 and node._hold == "flip"
	while node.track_s < float(section["from"]) + 0.5 and not node.grounded:
		await physics_frame
	var still: bool = node._hold == "flip" and not node.waving
	await frames(14)
	hands.held = false
	for i in 120:
		await physics_frame
		if node.grounded and not node._flying:
			break
	await frames(3)
	check("a trick already under way carries on, and lands as a trick", turning and still and (did.has("flip") or did.has("botch")) and not did.has("smooth"), "%s %s %s" % [turning, still, str(did)])

	# butt and foot
	await set_off(3.0, 16.0, false, "butt")
	await frames(60)
	var sat: bool = node.on_butt and not node.waving and node._on_waves
	hands.held = true
	await frames(3)
	check("on its butt it stays so until the button, which then holds", sat and not node.on_butt and node._hold == "wave" and not did.has("jump"))
	hands.held = false
	await frames(30)
	var r := await ride("nothing", 16.0, false, 0.0, "butt")
	check("on its butt all the way it gets through", float(r["time"]) > 0.0 and not r["stood"] and not r["tumbled"] and node.on_butt, "%.1f s" % float(r["time"]))
	# just after a hit
	await set_off(-12.0, 9.0)
	node.spin_out()
	var slowest := INF
	for i in 60 * 14:
		keep_straight()
		await physics_frame
		slowest = minf(slowest, node.get_speed())
		if node.track_s > float(section["to"]):
			break
	check("hit in a dip at low speed: still gets out and through", node.track_s > float(section["to"]) and not node.on_foot, "slowest %.1f m/s" % slowest)
	# back to the track
	await set_off(-40.0, 18.0)
	await frames(5)
	race.reset_mine()
	await frames(40)
	check("put back on the hills: carries on from there", node.track_s > float(section["from"]) + 38.0 and node.track_s < float(section["from"]) + 70.0 and node.get_speed() > 4.0)

	await set_off(3.0, 16.0, false, "foot")
	hands.view = course.forward_at(float(section["from"]))
	hands.stick = Vector2(0, -1)
	for i in 120:
		await physics_frame
		if not node.on_foot:
			break
	check("on foot it isn't put on its belly, and the rules don't start", node.on_butt and not node.waving and not did.has("belly"))
	hands.stick = Vector2.ZERO
	for i in 60 * 14:
		keep_straight()
		await physics_frame
		if node.track_s > float(section["to"]):
			break
	check("and it still gets through", node.track_s > float(section["to"]))
	# slicks and bubbles sit on the slope
	var lies := true
	for k in 12:
		var s: float = float(section["from"]) + 8.0 + k * 12.0
		race.items._add_slick(0, "lie%d" % k, course.surface_point(s, 2.0))
		var slick: Dictionary = race.items.slicks[-1]
		var real: Vector3 = course.normal_at(float(course.where(slick["pos"])["s"]), 2.0)
		lies = lies and (slick["node"] as Node3D).global_basis.y.normalized().angle_to(real) < deg_to_rad(3.0)
	check("slicks lie along the hills", lies)
	var reach := 0.0
	var inside := 0
	for bubble: Dictionary in race.items.bubbles:
		if not course.waves_at(float(bubble["s"])).is_empty():
			inside += 1
			reach = maxf(reach, (bubble["pos"] as Vector3).distance_to(course.surface_point(float(bubble["s"]), float(bubble["lat"]), 0.7)))
	check("bubbles on the hills are in reach of someone rolling", inside > 0 and reach < race.items.touch_reach, "%d of them, %.2f m away" % [inside, reach])
