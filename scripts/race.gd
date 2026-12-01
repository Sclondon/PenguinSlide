extends Node3D
## One race on one course: the racers, where each is on the track, who is ahead, the
## start, the finish and the results.
##
## A racer is run by exactly one machine. Here that means: mine (`my_id`), or a computer
## racer when this machine is the host (`is_host`; always true alone). Everyone else's is a
## picture fed by scripts/netsync.gd. `apply_roles()` re-sorts that whenever it changes (a
## player leaves and the computer takes their penguin; the host leaves and this machine
## takes over the computer's).
##
## Fish, snowmen and thrown snowballs live in track coordinates (metres along, metres
## across), which every machine works out the same way. Items are race_items.gd's. The machine that runs a racer
## decides what that racer picks up or is hit by, and tells the others ("take",
## "ball_gone"), so a pickup or a snowball goes away for everyone or for no one.

const PenguinScene := preload("res://scenes/Penguin.tscn")
const AiBrain := preload("res://scripts/ai_brain.gd")
const Mats := preload("res://scripts/mats.gd")
const RaceItems := preload("res://scripts/race_items.gd")

enum Phase { GRID, COUNTDOWN, RACING, OVER }

## Once the first racer is home, the rest have this long.
const FINISH_WINDOW := 40.0
## Alone, the race is called this long after you finish (the computer's times are worked out).
const SOLO_WRAP := 2.5
const OFF_COURSE_AFTER := 1.3
const STUCK_AFTER := 2.5
## A computer racer on foot that gets no further for this long is put back (seconds).
const BOT_LOST_AFTER := 6.0

## A rival this far ahead (metres along), and this close across, gives a slipstream.
@export var slip_near: float = 2.0
@export var slip_far: float = 14.0
@export var slip_lane: float = 2.2

## kind: count {n}, go, checkpoint {index, time}, finish {id, time}, ball {a thrown ball},
## ball_gone {id, n}, take {id, kind, i}, over {rows}, and what the player's penguin did
## (see "did" in penguin.gd).
signal event(kind: String, data: Dictionary)

var course: Node3D
## Everything to do with items (race_items.gd).
var items: Node3D
var controls: Node
var racers: Array = []
var phase: int = Phase.GRID
## Seconds since GO.
var clock := 0.0
var countdown := 0.0
var my_id := -1
var is_host := true
var solo := true
var difficulty := "normal"
var first_finish := -1.0
var results: Array = []
## Seats whose player's connection has dropped: the race doesn't wait for them.
var away_seats := {}
## Tests: the computer drives the player's penguin too.
var autopilot := false

var _balls: Array = []
var _ball_seq := 0
var _count_shown := 99
var _mine_done_at := -1.0


## `grid` is [{id, seat, name, skin, bot}] in start order. seat is -1 for a computer racer.
func setup(course_node: Node3D, grid: Array, mine_id: int, host: bool, alone: bool, level: String, input: Node) -> void:
	course = course_node
	my_id = mine_id
	is_host = host
	solo = alone
	difficulty = level
	controls = input
	var bots := 0
	for entry: Dictionary in grid:
		if bool(entry.get("bot", false)):
			bots += 1
	var bot_index := 0
	for slot in grid.size():
		var entry: Dictionary = grid[slot]
		var node: RigidBody3D = PenguinScene.instantiate()
		node.racer_id = int(entry["id"])
		node.display_name = str(entry["name"])
		node.skin = str(entry["skin"])
		if node.racer_id == my_id:
			node.controls = controls
		node.course = course
		add_child(node)
		node.place(course.grid_transform(slot))
		node.stand()
		node.set_locked(true)
		var row := {
			"id": node.racer_id, "seat": int(entry.get("seat", -1)), "name": node.display_name, "skin": node.skin,
			"bot": bool(entry.get("bot", false)), "node": node, "slot": slot,
			"index": course.locate(node.global_position), "s": 0.0, "lat": 0.0, "height": 0.0,
			"finished": false, "time": -1.0, "est": false, "cp": 0, "place": slot + 1, "off": 0.0, "stuck": 0.0, "pad": 0.0, "far": 0.0, "lost": 0.0,
			# spread the computer racers from the back marker to the one to beat
			"skill": 0.5,
		}
		if row["bot"]:
			row["skill"] = 1.0 - float(bot_index) / maxf(1.0, float(bots - 1)) if bots > 1 else 0.6
			bot_index += 1
		racers.append(row)
		node.did.connect(_on_did.bind(row))
	items = RaceItems.new()
	add_child(items)
	items.setup(self)
	apply_roles()
	_track_racers(0.0)


func racer(id: int) -> Dictionary:
	for r: Dictionary in racers:
		if int(r["id"]) == id:
			return r
	return {}


func mine() -> Dictionary:
	return racer(my_id)


func is_local(r: Dictionary) -> bool:
	return int(r["id"]) == my_id or (bool(r["bot"]) and is_host)


## Sorts out which racers this machine runs. Call after is_host or a racer's `bot` changes.
func apply_roles() -> void:
	for r: Dictionary in racers:
		var node: RigidBody3D = r["node"]
		var local := is_local(r)
		var driven := bool(r["bot"]) or (autopilot and int(r["id"]) == my_id)
		if local and driven and node.brain == null:
			var brain: Node = AiBrain.new()
			brain.setup(float(r["skill"]), difficulty, self)
			node.add_child(brain)
			node.brain = brain
			node.drag_scale = brain.pace()
		elif not (local and driven) and node.brain != null:
			node.brain.queue_free()
			node.brain = null
		node.set_remote(not local)
		if local:
			node.finished = bool(r["finished"])
			node.set_locked(phase == Phase.GRID or phase == Phase.COUNTDOWN)


## A player has gone for good: the computer finishes their race.
func make_bot(seat: int) -> void:
	for r: Dictionary in racers:
		if int(r["seat"]) == seat and not bool(r["bot"]):
			r["bot"] = true
			r["seat"] = -1
			items.clear_from(int(r["id"]))
	apply_roles()


func start_countdown(seconds := 3.0) -> void:
	phase = Phase.COUNTDOWN
	countdown = seconds
	_count_shown = 99


func _process(delta: float) -> void:
	if phase == Phase.COUNTDOWN:
		countdown -= delta
		var n := int(ceil(countdown))
		if n != _count_shown and n > 0 and n <= 3:
			_count_shown = n
			event.emit("count", {"n": n})
		if countdown <= 0.0:
			phase = Phase.RACING
			clock = -countdown
			for r: Dictionary in racers:
				if is_local(r):
					(r["node"] as RigidBody3D).launch()
			event.emit("go", {})
	elif phase == Phase.RACING:
		clock += delta
		_check_end()


func _physics_process(delta: float) -> void:
	if course == null:
		return
	_track_racers(delta)
	items.step(delta)
	_move_balls(delta)
	_rank()


func _track_racers(delta: float) -> void:
	var limit: float = course.half_width + course.LIP_WIDTH + course.RIM_WIDTH + 1.5
	var best_human := -INF
	for r: Dictionary in racers:
		if not bool(r["bot"]):
			best_human = maxf(best_human, float(r["s"]))
	for r: Dictionary in racers:
		var node: RigidBody3D = r["node"]
		var position := node.global_position
		var found: Dictionary = course.where(position, int(r["index"]))
		var index := int(found["index"])
		var at := Vector3(float(found["s"]), float(found["lat"]), float(found["height"]))
		r["index"] = index
		r["s"] = at.x
		r["lat"] = at.y
		r["height"] = at.z
		node.track_forward = course.tangents[index]
		node.track_up = course.ups[index]
		node.track_s = at.x
		node.track_lat = at.y
		node.track_side = at.y / course.half_width
		node.track_bend = course.curvature[index]
		node.track_walk = course.walkable(index)
		node.ground_clear = at.z - course.profile(at.y, course.flatness[index]) - 0.7
		node.edge_gap = course.platform_edge - at.x
		var local := is_local(r)
		if phase != Phase.RACING:
			continue
		if not local:
			continue
		node.slipstream = 0.0
		if bool(r["finished"]):
			continue
		for i in course.snowmen.size():
			var item: Dictionary = course.snowmen[i]
			if node.safe_left <= 0.0 and float(item["back"]) <= 0.0 and absf(float(item["s"]) - at.x) < 3.0 and absf(float(item["lat"]) - at.y) < 1.7 and at.z < 4.5:
				_take(r, "snowman", i)
				node.spin_out()
		node.slipstream = _slipstream(r)
		r["pad"] = maxf(0.0, float(r["pad"]) - delta)
		if node.grounded and not node.on_foot and float(r["pad"]) <= 0.0:
			for pad: Dictionary in course.pads:
				if absf(float(pad["s"]) - at.x) < 5.0 and absf(float(pad["lat"]) - at.y) < 2.5:
					node.start_boost(node.pad_time)
					r["pad"] = 1.5
		if int(r["cp"]) < course.checkpoints.size() and at.x >= float(course.checkpoints[int(r["cp"])]):
			r["cp"] = int(r["cp"]) + 1
			if int(r["id"]) == my_id:
				event.emit("checkpoint", {"index": int(r["cp"]), "time": clock})
		if at.x >= course.finish_s:
			var speed := maxf(node.get_speed(), 1.0)
			_finish(r, maxf(0.0, clock - (at.x - course.finish_s) / speed))
			continue
		# off the course, or going nowhere: back onto the ice where it left it
		var lost: bool = absf(at.y) > limit or at.z < -6.0 or at.z > 40.0 or position.y < course.SEA_LEVEL + 0.5
		r["off"] = float(r["off"]) + delta if lost else 0.0
		r["stuck"] = float(r["stuck"]) + delta if node.get_speed() < 1.5 and not node.on_foot and node.braking <= 0.0 and node.stunned <= 0.0 else 0.0
		if bool(r["bot"]):
			r["lost"] = 0.0 if absf(at.x - float(r["far"])) > 1.0 else float(r["lost"]) + delta
			if float(r["lost"]) == 0.0:
				r["far"] = at.x
			if float(r["lost"]) > BOT_LOST_AFTER:
				r["lost"] = 0.0
				r["stuck"] = STUCK_AFTER + 1.0
		if float(r["off"]) > OFF_COURSE_AFTER or float(r["stuck"]) > STUCK_AFTER:
			respawn(r)
		# computer racers ease off out in front of the players and dig in behind them
		if bool(r["bot"]) and node.brain != null and best_human > -INF:
			var gap := at.x - best_human
			node.drag_scale = node.brain.pace() * (1.0 + clampf(gap / 220.0, -0.25, 1.0) * node.brain.catch_up())


func _take(r: Dictionary, kind: String, i: int) -> void:
	course.take(kind, i)
	event.emit("take", {"id": int(r["id"]), "kind": kind, "i": i})


## 0..1: how well this racer is tucked in behind a rival.
func _slipstream(r: Dictionary) -> float:
	var best := 0.0
	for other: Dictionary in racers:
		var gap := float(other["s"]) - float(r["s"])
		if gap < slip_near or gap > slip_far or bool(other["finished"]) or absf(float(other["height"]) - float(r["height"])) > 4.0:
			continue
		var across := 1.0 - absf(float(other["lat"]) - float(r["lat"])) / slip_lane
		best = maxf(best, clampf(across * 2.0, 0.0, 1.0) * clampf((slip_far - gap) / 4.0, 0.0, 1.0))
	return best


func respawn(r: Dictionary) -> void:
	var node: RigidBody3D = r["node"]
	var s := clampf(float(r["s"]), course.grid_s, course.finish_s + 20.0)
	var standing: bool = course.walkable(course.index_at(s))
	var lat := clampf(float(r["lat"]), -course.half_width * 0.5, course.half_width * 0.5)
	var forward: Vector3 = course.forward_at(s)
	node.place(Transform3D(Basis.looking_at(forward, Vector3.UP), course.surface_point(s, lat, 1.0)), 0.0 if standing else 9.0)
	if standing:
		node.stand()
	node.boosting = 0.0
	r["index"] = course.index_at(s)
	r["off"] = 0.0
	r["stuck"] = 0.0
	if int(r["id"]) == my_id:
		event.emit("respawn", {})


func _on_did(what: String, r: Dictionary) -> void:
	if what == "use" and is_local(r):
		if not items.use(r) and int(r["id"]) == my_id:
			event.emit("item_not", {})
		return
	if int(r["id"]) == my_id:
		event.emit(what, {})
	elif what == "hit":
		event.emit("rival_hit", {"id": int(r["id"])})


## The player asked to be put back on the track (from the pause menu).
func reset_mine() -> void:
	var r := mine()
	if not r.is_empty() and phase == Phase.RACING and not bool(r["finished"]):
		respawn(r)


func _finish(r: Dictionary, time: float) -> void:
	r["finished"] = true
	r["time"] = time
	(r["node"] as RigidBody3D).finished = true
	if first_finish < 0.0:
		first_finish = clock
	_rank()
	event.emit("finish", {"id": int(r["id"]), "time": time, "place": int(r["place"]), "local": true})


## Someone else's machine says its racer is home.
func remote_finish(id: int, time: float) -> void:
	var r := racer(id)
	if r.is_empty() or bool(r["finished"]):
		return
	r["finished"] = true
	r["time"] = time
	if first_finish < 0.0:
		first_finish = clock
	_rank()
	event.emit("finish", {"id": id, "time": time, "place": int(r["place"]), "local": false})


## Is this a good moment to hold the button on the hills? On the ground, going down into a
## dip. In the air, when coming down sooner would meet a downhill side better than flying
## on. `ahead` judges from that many seconds further along.
func hold_now(node: Node3D, ahead := 0.0) -> bool:
	if not node.waving:
		return false
	var s: float = node.track_s + ahead * node.get_speed()
	# a skip too short to steer is as good as the ground
	if not node._flying or (node.air_time < 0.1 and node.time_to_land() < node.wave_min_air):
		return course.wave_shape(s).y < -0.02
	var heavy := _meets(node, s, node.wave_fly_heavy)
	var light := _meets(node, s, node.wave_fly_light)
	return heavy < light


## How badly a flight at this weight would line up where it comes down (radians; a lot worse
## on anything but a downhill side). Worked out along the middle of the stretch.
func _meets(node: Node3D, from: float, weight: float) -> float:
	var v: Vector3 = node.velocity()
	var along := v.dot(node.track_forward)
	var up := v.dot(node.track_up)
	var s := from
	var high: float = course.wave_shape(node.track_s).x + node.ground_clear
	const DT := 1.0 / 40.0
	for k in 100:
		up -= node.gravity * weight * node.track_up.y * DT
		along -= node.gravity * node.track_forward.y * DT
		s += along * DT
		high += up * DT
		var shape: Vector3 = course.wave_shape(s)
		if high <= shape.x:
			return absf(atan2(up, along) - atan(shape.y)) + (0.0 if shape.y < -0.02 else 1.0)
	return 2.0



## Seconds until the race is called, or -1 while nobody has finished.
func closing_in() -> float:
	if first_finish < 0.0 or phase != Phase.RACING:
		return -1.0
	return maxf(0.0, FINISH_WINDOW - (clock - first_finish))


func _check_end() -> void:
	if not is_host:
		return
	var everyone := true
	var players := false
	for r: Dictionary in racers:
		if not bool(r["bot"]):
			players = true
	for r: Dictionary in racers:
		if bool(r["finished"]):
			continue
		everyone = false
		if not bool(r["bot"]) and not away_seats.has(int(r["seat"])):
			players = false
	if players and _mine_done_at < 0.0:
		_mine_done_at = clock
	if everyone or (players and clock - _mine_done_at > SOLO_WRAP) or (first_finish >= 0.0 and clock - first_finish > FINISH_WINDOW):
		end_race()


## Host: call the race. Computer racers still out get the time they were on for; players
## still out did not finish, ranked by how far they got.
func end_race() -> void:
	for r: Dictionary in racers:
		if bool(r["finished"]) or not bool(r["bot"]):
			continue
		var speed := maxf((r["node"] as RigidBody3D).get_speed(), 16.0)
		r["time"] = clock + maxf(0.0, course.finish_s - float(r["s"])) / speed
		r["est"] = true
	var order := racers.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := float(a["time"])
		var tb := float(b["time"])
		if (ta >= 0.0) != (tb >= 0.0):
			return ta >= 0.0
		if ta >= 0.0:
			return ta < tb
		return float(a["s"]) > float(b["s"]))
	var rows: Array = []
	for r: Dictionary in order:
		rows.append({"id": int(r["id"]), "name": str(r["name"]), "skin": str(r["skin"]), "time": snappedf(float(r["time"]), 0.001), "bot": bool(r["bot"])})
	show_results(rows)


## The results are in (from end_race here, or from the host).
func show_results(rows: Array) -> void:
	if phase == Phase.OVER:
		return
	phase = Phase.OVER
	items.clear_puffers()
	results = rows
	for r: Dictionary in racers:
		(r["node"] as RigidBody3D).finished = true
	event.emit("over", {"rows": rows})


func _rank() -> void:
	var order := racers.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a["finished"]) != bool(b["finished"]):
			return bool(a["finished"])
		if bool(a["finished"]):
			return float(a["time"]) < float(b["time"])
		return float(a["s"]) > float(b["s"]))
	for i in order.size():
		order[i]["place"] = i + 1


## Racers best first.
func standings() -> Array:
	var order := racers.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["place"]) < int(b["place"]))
	return order


## The nearest racer in front of `id`, within `reach` metres along and `lane` metres across.
func racer_ahead(id: int, reach: float, lane: float) -> Dictionary:
	var me := racer(id)
	var found := {}
	var nearest := reach
	for r: Dictionary in racers:
		var gap := float(r["s"]) - float(me["s"])
		if int(r["id"]) != id and not bool(r["finished"]) and gap > 5.0 and gap < nearest and absf(float(r["lat"]) - float(me["lat"])) < lane:
			nearest = gap
			found = r
	return found


# ---------------------------------------------------------------- snowballs

func throw_ball(r: Dictionary) -> void:
	_ball_seq += 1
	var node: RigidBody3D = r["node"]
	var ball := {
		"n": int(r["id"]) * 1000 + _ball_seq, "owner": int(r["id"]),
		"pos": RaceItems._pack(course.surface_point(float(r["s"]) + 2.5, clampf(float(r["lat"]), -course.half_width * 0.75, course.half_width * 0.75))),
		"speed": snappedf(maxf(node.get_speed(), 16.0) + 24.0, 0.01),
	}
	add_ball(ball)
	event.emit("ball", ball)


## A snowball, thrown here or reported by another machine. It runs down the track in its
## lane, faster than whoever threw it.
func add_ball(ball: Dictionary) -> void:
	var at: Dictionary = course.where(RaceItems._unpack(ball.get("pos")))
	var node := MeshInstance3D.new()
	node.mesh = RaceItems.Items.mesh("snowball")
	add_child(node)
	node.global_position = course.surface_point(float(at["s"]), float(at["lat"]), 0.6)
	_balls.append({"n": int(ball["n"]), "owner": int(ball["owner"]), "s": float(at["s"]), "lat": float(at["lat"]), "speed": float(ball["speed"]), "life": 3.2, "node": node})


func _move_balls(delta: float) -> void:
	for ball: Dictionary in _balls.duplicate():
		ball["s"] = float(ball["s"]) + float(ball["speed"]) * delta
		ball["life"] = float(ball["life"]) - delta
		var node: MeshInstance3D = ball["node"]
		node.global_position = course.surface_point(float(ball["s"]), float(ball["lat"]), 0.6)
		node.rotate_x(-delta * 14.0)
		var gone: bool = float(ball["life"]) <= 0.0 or float(ball["s"]) > course.finish_s + 40.0
		for r: Dictionary in racers:
			if int(r["id"]) == int(ball["owner"]) or bool(r["finished"]) or not is_local(r) or r["node"].safe_left > 0.0:
				continue
			if absf(float(r["s"]) - float(ball["s"])) < 2.6 and absf(float(r["lat"]) - float(ball["lat"])) < 1.9 and float(r["height"]) < 5.0:
				gone = true
				var hurt: bool = r["node"].spin_out()
				event.emit("ball_gone", {"id": int(r["id"]), "n": int(ball["n"]), "by": int(ball["owner"]), "hurt": hurt})
				if hurt:
					items.cheer_for("ball%d" % int(ball["n"]), int(ball["owner"]), int(r["id"]))
				break
		if gone:
			_burst(ball)


func _burst(ball: Dictionary) -> void:
	var node: MeshInstance3D = ball["node"]
	course.puff(node.global_position, 0.9)
	node.queue_free()
	_balls.erase(ball)


## Another machine says this snowball hit its racer.
func remove_ball(n: int) -> void:
	for ball: Dictionary in _balls.duplicate():
		if int(ball["n"]) == n:
			_burst(ball)
