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
## `map` answers everything about the track (scripts/track/README.md), on a new track or,
## through old_map.gd, an old course. Each racer's row has its State as "at"; "s", "lat",
## "height" and "index" are copies of that. `course` is only set on an old one.
##
## Fish, snowmen and thrown snowballs live in track coordinates (metres along, metres
## across), which every machine works out the same way. Items are race_items.gd's. The machine that runs a racer
## decides what that racer picks up or is hit by, and tells the others ("take",
## "ball_gone"), so a pickup or a snowball goes away for everyone or for no one.

const PenguinScene := preload("res://scenes/Penguin.tscn")
const AiBrain := preload("res://scripts/ai_brain.gd")
const Mats := preload("res://scripts/mats.gd")
const RaceItems := preload("res://scripts/race_items.gd")
const Fx := preload("res://scripts/fx.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const Ghost := preload("res://scripts/ghost.gd")
const Seagull := preload("res://scripts/seagull.gd")
const Launch := preload("res://scripts/track/launch.gd")
const OldMap := preload("res://scripts/old_map.gd")
const RacerGround := preload("res://scripts/racer_ground.gd")

enum Phase { GRID, COUNTDOWN, RACING, OVER }

## Once the first racer is home, the rest have this long.
const FINISH_WINDOW := 40.0
## Alone, the race is called this long after you finish (the computer's times are worked out).
const SOLO_WRAP := 2.5
## A computer racer on foot that gets no further for this long is put back (seconds).
const BOT_LOST_AFTER := 6.0
## Put back twice within this long, it goes back to its last gate (seconds).
const AGAIN_WITHIN := 8.0
## Snowballs move in steps of this long on every copy (seconds).
const BALL_STEP := 1.0 / 60.0

## Off the course this long, or going nowhere this long, and a racer is put back (seconds).
@export var off_after: float = 1.3
@export var stuck_after: float = 2.5
## A snowball goes this much faster than whoever threw it, between these speeds (m/s).
@export var ball_faster: float = 12.0
@export var ball_least: float = 18.0
@export var ball_most: float = 45.0
## How much the stick sends it sideways, and the fastest it ever goes sideways (m/s).
@export var ball_aim: float = 6.0
@export var ball_side_most: float = 14.0
## The share of its sideways speed kept at a bounce, and how much a bend throws it wide.
@export var ball_bounce: float = 0.85
@export var ball_drift: float = 0.5
## Its radius at first, how much it grows for each metre, and the most (metres).
@export var ball_start: float = 0.55
@export var ball_grow: float = 0.005
@export var ball_biggest: float = 1.6
## It crumbles after this long (seconds), and the oldest does when there are more than this.
@export var ball_life: float = 12.0
@export var ball_cap: int = 8
## It bursts this near a racer, past its own size, and then reaches this much further (metres).
@export var ball_touch: float = 0.6
@export var ball_reach: float = 0.3
## It can't hit its thrower until after this long, and this far away (seconds, metres).
@export var ball_safe_time: float = 1.0
@export var ball_safe_gap: float = 5.0
## One this far from where the host has it is moved there (metres).
@export var ball_correct: float = 3.0
## A rival this far ahead (metres along), and this close across, gives a slipstream.
@export var slip_near: float = 2.0
@export var slip_far: float = 14.0
@export var slip_lane: float = 2.2
@export_group("Bonk")
## Passing this close at least bonk_min_diff m/s faster (or boosting) bonks the slower racer aside.
@export var bonk_reach: float = 1.7
@export var bonk_min_diff: float = 4.5
@export var bonk_min_speed: float = 13.0
@export var bonk_push_min: float = 6.5
@export var bonk_push_max: float = 11.5
@export var bonk_cooldown: float = 0.65

## kind: count {n}, go, checkpoint {index, time} (on a new track, each new lap), finish {id, time}, ball {a thrown ball},
## ball_gone {id, n}, take {id, kind, i}, over {rows}, and what the player's penguin did
## (see "did" in penguin.gd).
signal event(kind: String, data: Dictionary)

var course: Node3D
## The new track, or null on an old course.
var track: Node3D
var map: RefCounted
## The dust and puffs (fx.gd).
var fx: Node3D
## Everything to do with items (race_items.gd).
var items: Node3D
## Time Trial ghost recorder & translucent playback penguin (null in normal races).
var ghost: Node3D
## Wind Waker-style cartoon seagull (starting lights, final lap sign, off-stage rescue).
var seagull: Node3D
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
## The numbers of every ball there has been, so none is ever added twice.
var _ball_known := {}
var _count_shown := 99
var _mine_done_at := -1.0
var _frame := TrackMap.Frame.new()
var _flight := TrackMap.Flight.new()
var _place := TrackMap.Place.new()
var _slip_open := true
var _floor_frame := TrackMap.Frame.new()
var _spot := TrackMap.State.new()
var _blocks: Array[Vector3] = []
## Per-racer-pair cooldown so high-speed passes bonk cleanly once.
var _bonk_cool := {}


## `grid` is [{id, seat, name, skin, bot}] in start order. seat is -1 for a computer racer.
## `ground` is a new track (track.gd) or an old course (course.gd).
func setup(ground: Node3D, grid: Array, mine_id: int, host: bool, alone: bool, level: String, input: Node) -> void:
	if "map" in ground:
		track = ground
		map = track.map
		track.set_slip_open(true)
	else:
		course = ground
		map = OldMap.new(course)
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
		var at: TrackMap.State = map.start(slot)
		if track != null:
			var ground_here := RacerGround.new()
			ground_here.map = map
			ground_here.at = at
			node.add_child(ground_here)
			node.course = ground_here
		else:
			node.course = course
		add_child(node)
		node.place(map.grid_place(slot))
		node.stand()
		node.set_locked(true)
		var row := {
			"id": node.racer_id, "seat": int(entry.get("seat", -1)), "name": node.display_name, "skin": node.skin,
			"bot": bool(entry.get("bot", false)), "node": node, "slot": slot,
			"at": at, "index": at.index, "s": at.s, "lat": at.lat, "height": at.height, "progress": map.progress(at),
			"finished": false, "time": -1.0, "est": false, "place": slot + 1, "put_back": -INF, "off": 0.0, "stuck": 0.0, "pad": 0.0, "far": 0.0, "lost": 0.0,
			# spread the computer racers from the back marker to the one to beat
			"skill": 0.5,
		}
		if row["bot"]:
			row["skill"] = 1.0 - float(bot_index) / maxf(1.0, float(bots - 1)) if bots > 1 else 0.6
			bot_index += 1
		racers.append(row)
		node.did.connect(_on_did.bind(row))
	fx = Fx.new()
	add_child(fx)
	fx.setup(RaceItems.Items.mesh(RaceItems.Items.SPIKE))
	Fx.shared = fx
	items = RaceItems.new()
	add_child(items)
	items.setup(self)
	apply_roles()
	_track_racers(0.0)
	if track != null and track.has_method(&"watch_chick"):
		track.watch_chick(racers, my_id)


func _exit_tree() -> void:
	if track != null and is_instance_valid(track) and track.has_method(&"forget_chick"):
		track.forget_chick()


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
	if my_id >= 0:
		if seagull == null:
			seagull = Seagull.new()
			add_child(seagull)
		var m := mine()
		if not m.is_empty():
			var mn: RigidBody3D = m["node"]
			seagull.show_countdown(mn.global_position, mn.face_dir)


func start_ghost(course_id: String) -> void:
	if ghost != null:
		ghost.queue_free()
	ghost = Ghost.new()
	add_child(ghost)
	ghost.setup(course_id)


func _process(delta: float) -> void:
	if phase == Phase.COUNTDOWN:
		countdown -= delta
		var n := int(ceil(countdown))
		if n != _count_shown and n > 0 and n <= 3:
			_count_shown = n
			if seagull != null:
				seagull.set_light(n)
			event.emit("count", {"n": n})
		if countdown <= 0.0:
			phase = Phase.RACING
			clock = -countdown
			if seagull != null:
				seagull.set_light(-1)
			for r: Dictionary in racers:
				if is_local(r):
					(r["node"] as RigidBody3D).launch()
			event.emit("go", {})
	elif phase == Phase.RACING:
		clock += delta
		if ghost != null:
			var m := mine()
			ghost.step(clock, null if m.is_empty() else m["node"], delta)
		_check_end()


func _physics_process(delta: float) -> void:
	if map == null:
		return
	_track_racers(delta)
	if track != null and track.seals != null:
		track.seals.step(delta, racers if phase == Phase.RACING else [], fx)
	_check_bonks(delta)
	items.step(delta)
	_move_balls(delta)
	_rank()


## High-speed overtake bonk: speeding past another racer close by pushes the slower one aside
## with a starbit + line trail burst (and works both ways so you can get bonked too).
func _check_bonks(delta: float) -> void:
	for key: Variant in _bonk_cool.keys():
		var left := float(_bonk_cool[key]) - delta
		if left <= 0.0:
			_bonk_cool.erase(key)
		else:
			_bonk_cool[key] = left
	if phase != Phase.RACING:
		return
	var count := racers.size()
	for i in count:
		var ra: Dictionary = racers[i]
		var na: RigidBody3D = ra["node"]
		if bool(ra["finished"]) or na.locked or na.arc or na.riding or na.is_zapped():
			continue
		for j in range(i + 1, count):
			var rb: Dictionary = racers[j]
			var nb: RigidBody3D = rb["node"]
			if bool(rb["finished"]) or nb.locked or nb.arc or nb.riding or nb.is_zapped():
				continue
			var key := "%d:%d" % [int(ra["id"]), int(rb["id"])]
			if _bonk_cool.has(key):
				continue
			var delta_pos := nb.global_position - na.global_position
			var reach: float = bonk_reach * 0.5 * (float(na.size) + float(nb.size))
			if delta_pos.length_squared() > reach * reach:
				continue
			var va: Vector3 = na.velocity()
			var vb: Vector3 = nb.velocity()
			var sa := va.length()
			var sb := vb.length()
			var fast_r := ra if sa >= sb else rb
			var slow_r := rb if sa >= sb else ra
			var fast_n: RigidBody3D = fast_r["node"]
			var slow_n: RigidBody3D = slow_r["node"]
			var fast_s := maxf(sa, sb)
			var diff := absf(sa - sb)
			if fast_s < bonk_min_speed:
				continue
			if diff < bonk_min_diff and fast_n.boosting <= 0.0:
				continue
			_bonk_cool[key] = bonk_cooldown
			var power := clampf((diff - bonk_min_diff * 0.5) / 14.0 + (0.35 if fast_n.boosting > 0.0 else 0.0), 0.25, 1.0)
			var up: Vector3 = slow_n.ground_normal if slow_n.grounded else Vector3.UP
			var away := (slow_n.global_position - fast_n.global_position).slide(up)
			var right := (fast_n.track_forward as Vector3).cross(up)
			if right.length_squared() > 0.01:
				right = right.normalized()
			else:
				right = Vector3.RIGHT
			# Bias the push sideways off the faster racer's line so it shoves them cleanly out of the way.
			var lat_sign := signf(away.dot(right))
			if absf(lat_sign) < 0.5:
				lat_sign = 1.0 if (int(slow_r["id"]) % 2 == 0) else -1.0
			var push_dir := (away.normalized() * 0.45 + right * lat_sign * 0.85).normalized() if away.length_squared() > 0.001 else (right * lat_sign)
			var push := push_dir * lerpf(bonk_push_min, bonk_push_max, power)
			if is_local(slow_r):
				slow_n.bonk(push, power)
			else:
				slow_n.look.pulse_squash(-0.32)
			fast_n.look.pulse_squash(-0.16)
			var mid := (na.global_position + nb.global_position) * 0.5 + up * 0.35
			var mine := int(ra["id"]) == my_id or int(rb["id"]) == my_id
			if fx != null:
				fx.bonk(mid, push_dir, (va + vb) * 0.5, power, mine)
			if int(fast_r["id"]) == my_id or (int(slow_r["id"]) == my_id and not is_local(slow_r)):
				event.emit("bonk", {"by": int(fast_r["id"]), "victim": int(slow_r["id"])})


func _track_racers(delta: float) -> void:
	var best_human := -INF
	var all_away := true
	for r: Dictionary in racers:
		if not bool(r["bot"]):
			best_human = maxf(best_human, float(r["progress"]))
	for r: Dictionary in racers:
		var node: RigidBody3D = r["node"]
		var at: TrackMap.State = r["at"]
		var local := is_local(r)
		at.index = int(r["index"])
		var launch := at.launch
		var did: int = map.advance(at, node.global_position, node.velocity(), delta)
		if local and (launch >= 0 or at.launch >= 0):
			launch = _ride_launch(node, at, launch, did, delta)
		_note(r)
		all_away = all_away and at.lap > 0
		map.frame(at.piece, at.s, _frame)
		node.track_forward = _frame.forward
		# (the way up of a steep arc would tip it onto its back)
		node.track_up = Vector3.UP if at.launch >= 0 else _frame.up
		node.track_s = at.s
		node.track_lat = at.lat
		node.track_rise = 0.0 if at.launch >= 0 else rad_to_deg(asin(clampf(map.normal(at.piece, at.s, at.lat).dot(_frame.right), -1.0, 1.0)))
		node.track_bend = _frame.bend
		node.track_walk = _frame.walkable
		node.ground_clear = at.height - Launch.BODY
		node.edge_gap = map.platform_gap(at)
		if phase != Phase.RACING:
			continue
		if not local:
			continue
		node.slipstream = 0.0
		if bool(r["finished"]):
			continue
		if course != null:
			_old_features(r, delta)
		else:
			_touch_pads(r, delta)
			_touch_features(r, delta)
		node.slipstream = _slipstream(r)
		if int(r["id"]) == my_id and did & (TrackMap.GATE if course != null else TrackMap.LAP) and at.lap + (1 if course != null else 0) > 1:
			event.emit("checkpoint", {"index": at.gate if course != null else at.lap, "time": clock})
			if course == null and at.lap == map.laps and seagull != null:
				seagull.show_sign(node, "FINAL LAP!")
		if did & TrackMap.FINISH:
			var past: float = at.s - course.finish_s if course != null else clampf(at.s, 0.0, 1.0)
			_finish(r, maxf(0.0, clock - past / maxf(node.get_speed(), 1.0)))
			continue
		# off the course, past a gate it missed, or going nowhere: back to where it was all right
		var lost := at.launch < 0 and (at.off or at.missed)
		r["off"] = float(r["off"]) + delta if lost else 0.0
		r["stuck"] = float(r["stuck"]) + delta if at.launch < 0 and node.get_speed() < 1.5 and not node.on_foot and node.braking <= 0.0 and node.stunned <= 0.0 else 0.0
		if bool(r["bot"]):
			r["lost"] = 0.0 if absf(at.s - float(r["far"])) > 1.0 or at.launch >= 0 else float(r["lost"]) + delta
			if float(r["lost"]) == 0.0:
				r["far"] = at.s
			if float(r["lost"]) > BOT_LOST_AFTER:
				r["lost"] = 0.0
				r["stuck"] = stuck_after + 1.0
		if float(r["off"]) > off_after or float(r["stuck"]) > stuck_after:
			if int(r["id"]) == my_id and seagull != null and seagull.is_rescuing():
				pass
			else:
				respawn(r)
		# computer racers ease off out in front of the players and dig in behind them
		if bool(r["bot"]) and node.brain != null and best_human > -INF:
			var lead: float = (float(r["progress"]) - best_human) * map.data.lap_time
			node.drag_scale = node.brain.pace() * (1.0 + clampf(lead / 10.0, -0.25, 1.0) * node.brain.catch_up())
	# nobody needs the slip road once everyone is over the lap line
	if track != null and _slip_open and all_away and phase == Phase.RACING:
		_slip_open = false
		track.set_slip_open(false)
	# anyone who is behind it now can't get out
	if track != null and not _slip_open and phase == Phase.RACING:
		for r: Dictionary in racers:
			if is_local(r) and not bool(r["finished"]) and map.behind_gate(r["at"]):
				respawn(r)


## Copies where a racer is into its row.
func _note(r: Dictionary) -> void:
	var at: TrackMap.State = r["at"]
	r["index"] = at.index
	r["s"] = at.s
	r["lat"] = at.lat
	r["height"] = at.height
	r["progress"] = map.progress(at)


## Puts a racer on its launch's arc, along it, or down at the end of it. `was` is the
## launch it was in before this step (-1 if it wasn't).
func _ride_launch(node: RigidBody3D, at: TrackMap.State, was: int, did: int, delta: float) -> int:
	if did & TrackMap.LANDED:
		map.flight(was, at.lat, 99.0, _flight)
		node.end_arc(_flight.position, _flight.velocity, _flight.up)
		return -1
	if did & TrackMap.LAUNCH:
		map.flight(at.launch, at.side, 0.0, _flight)
		node.begin_arc(_flight.position)
	else:
		at.side = clampf(at.side + node.steer * node.arc_steer_speed * delta, -Launch.MOST_SIDE, Launch.MOST_SIDE)
	map.flight(at.launch, at.side, at.flight_time, _flight)
	node.follow_arc(_flight.position, _flight.velocity, map.data.launches[at.launch].time - at.flight_time, delta)
	return at.launch


## The track's boost pads: 4.4 m wide and 9 m long.
func _touch_pads(r: Dictionary, delta: float) -> void:
	var node: RigidBody3D = r["node"]
	var at: TrackMap.State = r["at"]
	r["pad"] = maxf(0.0, float(r["pad"]) - delta)
	if not node.grounded or node.on_foot or float(r["pad"]) > 0.0 or at.launch >= 0:
		return
	for pad: Dictionary in track.pads:
		if int(pad["piece"]) == at.piece and absf(float(pad["s"]) - at.s) < 5.0 and absf(float(pad["lat"]) - at.lat) < 2.5:
			node.start_boost(node.pad_time)
			r["pad"] = 1.5


## Checks grind rails, 360-degree loop tunnels, arcade jump ramps, boost rings, and moving water belts.
func _touch_features(r: Dictionary, delta: float) -> void:
	if track == null or track.features == null:
		return
	var features: Node3D = track.features
	var node: RigidBody3D = r["node"]
	var at: TrackMap.State = r["at"]
	var tunnel: Dictionary = features.tunnel_at(at.piece, at.s)
	node.update_tunnel(features, tunnel, at.s, delta)
	if not node.grinding and not node.in_tunnel and not node.arc and not node.riding:
		var found_rail: Dictionary = features.find_rail(at.piece, node.global_position, 1.45)
		if not found_rail.is_empty():
			node.start_grind(features, found_rail["rail"], float(found_rail["s"]))
			return
	if not node.grinding and not node.arc and not node.riding:
		var bjump: Dictionary = features.find_boost_jump(at.piece, at.s, at.lat, node.global_position)
		if not bjump.is_empty():
			node.boost_jump(bjump["forward"], bjump["up"], float(bjump["launch"]), float(bjump["kick"]), float(bjump["boost"]))
		var ring: Dictionary = features.find_boost_ring(at.piece, node.global_position)
		if not ring.is_empty():
			var rkey := "ring_%d" % int(ring["id"])
			if float(r.get(rkey, 0.0)) <= clock:
				r[rkey] = clock + 1.1
				node.boost_ring(ring["forward"], float(ring["kick"]), float(ring["boost"]))
				if fx != null:
					fx.bonk(ring["pos"], ring["forward"], node.velocity(), 0.75, int(r["id"]) == my_id)
		var belt: Dictionary = features.water_belt_at(at.piece, at.s, at.lat)
		if not belt.is_empty():
			node.push_current(node.track_forward, float(belt["accel"]), delta)


## The old courses' snowmen and boost pads.
func _old_features(r: Dictionary, delta: float) -> void:
	var node: RigidBody3D = r["node"]
	var at: TrackMap.State = r["at"]
	for i in course.snowmen.size():
		var item: Dictionary = course.snowmen[i]
		if node.safe_left <= 0.0 and float(item["back"]) <= 0.0 and absf(float(item["s"]) - at.s) < 3.0 and absf(float(item["lat"]) - at.lat) < 1.7 and at.height < 4.5:
			_take(r, "snowman", i)
			node.spin_out(false)
	r["pad"] = maxf(0.0, float(r["pad"]) - delta)
	if node.grounded and not node.on_foot and float(r["pad"]) <= 0.0:
		for pad: Dictionary in course.pads:
			if absf(float(pad["s"]) - at.s) < 5.0 and absf(float(pad["lat"]) - at.lat) < 2.5:
				node.start_boost(node.pad_time)
				r["pad"] = 1.5


func _take(r: Dictionary, kind: String, i: int) -> void:
	course.take(kind, i)
	event.emit("take", {"id": int(r["id"]), "kind": kind, "i": i})


## 0..1: how well this racer is tucked in behind a rival.
func _slipstream(r: Dictionary) -> float:
	var best := 0.0
	for other: Dictionary in racers:
		if other == r or bool(other["finished"]) or other["node"].arc or r["node"].arc:
			continue
		var gap: float = map.gap(r["at"], other["at"], slip_far)
		if gap < slip_near or gap > slip_far or absf(float(other["height"]) - float(r["height"])) > 4.0:
			continue
		var across := 1.0 - absf(side_gap(r, other)) / slip_lane
		best = maxf(best, clampf(across * 2.0, 0.0, 1.0) * clampf((slip_far - gap) / 4.0, 0.0, 1.0))
	return best


## How far `b` is to the right of `a`'s line (metres). Two ways that share a floor each have
## a middle of their own, so there it's the real distance.
func side_gap(a: Dictionary, b: Dictionary) -> float:
	var from: TrackMap.State = a["at"]
	var to: TrackMap.State = b["at"]
	if from.piece == to.piece or (from.apron < 0 and to.apron < 0):
		return to.lat - from.lat
	var ahead: Vector3 = a["node"].track_forward
	return (b["node"].global_position - a["node"].global_position).dot(ahead.cross(Vector3.UP).normalized())


func respawn(r: Dictionary) -> void:
	var node: RigidBody3D = r["node"]
	map.safe_place(r["at"], clock - float(r["put_back"]) < AGAIN_WITHIN, _place)
	r["put_back"] = clock
	r["off"] = 0.0
	r["stuck"] = 0.0
	if int(r["id"]) == my_id and seagull != null and not seagull.is_rescuing():
		var dest := _place.transform
		var spd := _place.speed
		var st := _place.standing
		seagull.rescue(node, dest, spd, st, func() -> void:
			_note(r)
			r["off"] = 0.0
			r["stuck"] = 0.0)
		event.emit("respawn", {})
		return
	node.place(_place.transform, _place.speed)
	if _place.standing:
		node.stand()
	_note(r)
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
	r["node"].end_ride()
	if first_finish < 0.0:
		first_finish = clock
	_rank()
	if ghost != null and int(r["id"]) == my_id:
		ghost.finish(time, str(r["skin"]))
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
	var course: Node3D = node.course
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
	var course: Node3D = node.course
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
		# at the pace it has kept so far
		var done := maxf(0.05, float(r["progress"]))
		var pace := clampf(clock / (done * map.data.lap_time), 0.6, 2.0)
		r["time"] = clock + maxf(0.0, map.data.laps - done) * map.data.lap_time * pace
		r["est"] = true
	var order := racers.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := float(a["time"])
		var tb := float(b["time"])
		if (ta >= 0.0) != (tb >= 0.0):
			return ta >= 0.0
		if ta >= 0.0:
			return ta < tb
		return float(a["progress"]) > float(b["progress"]))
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
	items.clear_jellies()
	for r: Dictionary in racers:
		if is_local(r):
			r["node"].end_ride()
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
		return float(a["progress"]) > float(b["progress"]))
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
		if int(r["id"]) == id or bool(r["finished"]):
			continue
		var gap: float = map.gap(me["at"], r["at"], reach)
		if gap > 5.0 and gap < nearest and absf(side_gap(me, r)) < lane:
			nearest = gap
			found = r
	return found


# ---------------------------------------------------------------- snowballs

func throw_ball(r: Dictionary) -> void:
	_ball_seq += 1
	var node: RigidBody3D = r["node"]
	var at: TrackMap.State = r["at"]
	map.frame(at.piece, at.s, _frame)
	var ball := {
		# (with this copy's own number, so two copies that run the same racer can't clash)
		"n": (my_id + 1) * 1000000 + _ball_seq, "owner": int(r["id"]),
		"pos": RaceItems._pack(point_ahead(at, 2.5, 0.0)), "route": Array(at.route),
		"speed": snappedf(clampf(node.get_speed() + ball_faster, ball_least, ball_most), 0.01),
		"side": snappedf(clampf(node.velocity().dot(_frame.right) + node.steer * ball_aim, -ball_side_most, ball_side_most), 0.01),
	}
	add_ball(ball)
	event.emit("ball", ball)


## A snowball, thrown here or reported by another machine. It rolls down the track in fixed
## steps, worked out only from what's sent, so every copy gets the same path.
func add_ball(ball: Dictionary) -> void:
	var n := int(ball["n"])
	if _ball_known.has(n):
		return
	_ball_known[n] = true
	var at: TrackMap.State = map.where(RaceItems._unpack(ball.get("pos")))
	at.route = _route(ball.get("route"))
	var node := MeshInstance3D.new()
	node.mesh = RaceItems.Items.mesh("snowball")
	add_child(node)
	_balls.append({"n": n, "owner": int(ball["owner"]), "at": at, "s": at.s, "lat": at.lat,
		"speed": clampf(float(ball["speed"]), ball_least, ball_most), "side": float(ball.get("side", 0.0)),
		"age": float(ball.get("age", 0.0)), "rolled": float(ball.get("rolled", 0.0)), "radius": ball_start,
		"owed": 0.0, "clear": false, "node": node, "turned": 0.0})
	_show_ball(_balls.back())
	while _balls.size() > ball_cap:
		_crumble(_balls[0])


func _route(sent: Variant) -> PackedInt32Array:
	var route := PackedInt32Array()
	route.resize(map.data.splits.size())
	route.fill(-1)
	if sent is Array:
		for k in mini(sent.size(), route.size()):
			route[k] = clampi(int(sent[k]), -1, map.data.splits[k]["ways"].size() - 1)
	return route


## Where every ball is, for the host to send.
func ball_report() -> Array:
	var out: Array = []
	for ball: Dictionary in _balls:
		var at: TrackMap.State = ball["at"]
		out.append({"n": ball["n"], "owner": ball["owner"], "pos": RaceItems._pack(map.surface_point(at.piece, at.s, at.lat)),
			"route": Array(at.route), "speed": ball["speed"], "side": snappedf(float(ball["side"]), 0.01),
			"age": snappedf(float(ball["age"]), 0.01), "rolled": snappedf(float(ball["rolled"]), 0.01)})
	return out


## The host's report: adds what's missing, and moves one that has gone a different way.
func correct_balls(report: Array) -> void:
	for sent: Variant in report:
		if not sent is Dictionary or not sent.has("n") or not sent.has("owner") or not sent.has("speed"):
			continue
		var found := {}
		for ball: Dictionary in _balls:
			if int(ball["n"]) == int(sent["n"]):
				found = ball
		if found.is_empty():
			add_ball(sent)
			continue
		# being a little ahead or behind on the same path is only the connection
		var place := RaceItems._unpack(sent.get("pos"))
		var at: TrackMap.State = found["at"]
		var late := absf(float(found["age"]) - float(sent.get("age", 0.0)))
		if late > 1.0 or place.distance_to(map.surface_point(at.piece, at.s, at.lat)) > ball_correct + float(found["speed"]) * late:
			found["at"] = map.where(place)
			found["at"].route = _route(sent.get("route"))
			for key: String in ["side", "age", "rolled"]:
				found[key] = float(sent.get(key, found[key]))


func _move_balls(delta: float) -> void:
	if phase != Phase.RACING:
		return
	for ball: Dictionary in _balls.duplicate():
		# (one may have gone off with another)
		if not _balls.has(ball):
			continue
		ball["owed"] = minf(float(ball["owed"]) + delta, 0.25)
		var how := ""
		while float(ball["owed"]) >= BALL_STEP - 0.0001 and how == "":
			ball["owed"] = float(ball["owed"]) - BALL_STEP
			how = _roll_ball(ball)
		if how == "crumble":
			_crumble(ball)
			continue
		_show_ball(ball)
		if how == "burst":
			_burst(ball)
		else:
			_ball_hits(ball)
	if is_host:
		_ball_clashes()


## One fixed step. "crumble" if it comes to a launch or the end, "burst" if it hits something.
func _roll_ball(ball: Dictionary) -> String:
	var at: TrackMap.State = ball["at"]
	var speed := float(ball["speed"])
	var step := speed * BALL_STEP
	ball["age"] = float(ball["age"]) + BALL_STEP
	ball["rolled"] = float(ball["rolled"]) + step
	if float(ball["age"]) > ball_life:
		return "crumble"
	var sides := _ball_sides(at.piece, at.s)
	var radius := minf(minf(ball_start + ball_grow * float(ball["rolled"]), ball_biggest), (sides.y - sides.x) * 0.25)
	ball["radius"] = radius
	map.obstacles_ahead(at.piece, at.s, at.route, step + radius, _blocks)
	for block in _blocks:
		if absf(block.z - at.lat) < map.data.blocks[int(block.x)].radius + radius:
			return "burst"
	if course != null:
		for item: Dictionary in course.snowmen:
			if float(item["back"]) <= 0.0 and absf(float(item["s"]) - at.s) < step + radius and absf(float(item["lat"]) - at.lat) < radius + 0.7:
				return "burst"
	map.frame(at.piece, at.s, _frame)
	var side: float = float(ball["side"]) + (map.gravity_side(at.piece, at.s, at.lat) - _frame.bend * speed * speed * ball_drift) * BALL_STEP
	side = clampf(side, -ball_side_most, ball_side_most)
	map.ahead(at.piece, at.s, at.route, step, at)
	if track != null and map.data.pieces[at.piece].launch >= 0:
		return "crumble"
	if course != null and at.s > course.finish_s:
		return "crumble"
	at.lat += side * BALL_STEP
	sides = _ball_sides(at.piece, at.s)
	if at.lat < sides.x + radius:
		at.lat = sides.x + radius
		ball["bounced"] = -1.0
		side = absf(side) * ball_bounce
	elif at.lat > sides.y - radius:
		at.lat = sides.y - radius
		ball["bounced"] = 1.0
		side = -absf(side) * ball_bounce
	ball["side"] = side
	ball["s"] = at.s
	ball["lat"] = at.lat
	ball["turned"] = fmod(float(ball["turned"]) + step / maxf(radius, 0.1), TAU)
	return ""


func _ball_sides(piece: int, s: float) -> Vector2:
	return map.limits(piece, s) if course != null else _floor(piece, s)


func _show_ball(ball: Dictionary) -> void:
	var at: TrackMap.State = ball["at"]
	var node: MeshInstance3D = ball["node"]
	var radius := float(ball["radius"])
	map.frame(at.piece, at.s, _frame)
	var up: Vector3 = map.normal(at.piece, at.s, at.lat)
	var ahead := _frame.forward.slide(up).normalized()
	var turned := Basis.looking_at(ahead, up).rotated(ahead.cross(up).normalized(), -float(ball["turned"]))
	var size: float = radius / maxf(0.05, node.mesh.get_aabb().size.x * 0.5)
	node.global_transform = Transform3D(turned.scaled(Vector3.ONE * size), map.surface_point(at.piece, at.s, at.lat) + up * radius)
	var mine := int(ball["owner"]) == my_id
	var right := ahead.cross(up).normalized()
	var moves := ahead * float(ball["speed"])
	ball["up"] = up
	fx.spray(int(ball["n"]), "ball_trail", node.global_position - up * radius, up * 0.3 - ahead, moves, 1.0, mine, "snow",
			right * radius * 0.7, up, INF, Callable(), radius)
	var bounced := float(ball.get("bounced", 0.0))
	if bounced != 0.0:
		ball["bounced"] = 0.0
		var wall := right * -bounced
		fx.burst("ball_bounce", node.global_position - wall * radius, wall, mine, "snow", moves, 1.0, wall, radius)


## A racer run here who is touching one sets it off, for everyone.
func _ball_hits(ball: Dictionary) -> void:
	var here: Vector3 = ball["node"].global_position
	var owner := racer(int(ball["owner"]))
	if not bool(ball["clear"]):
		ball["clear"] = owner.is_empty() or (float(ball["age"]) > ball_safe_time and owner["node"].global_position.distance_to(here) > ball_safe_gap)
	for r: Dictionary in racers:
		if bool(r["finished"]) or not is_local(r) or r["node"].safe_left > 0.0:
			continue
		if int(r["id"]) == int(ball["owner"]) and not bool(ball["clear"]):
			continue
		if r["node"].global_position.distance_to(here) < float(ball["radius"]) + ball_touch:
			event.emit("ball_gone", {"id": int(r["id"]), "n": int(ball["n"]), "pos": RaceItems._pack(here)})
			_burst(ball)
			return


## Host: two balls that touch, and anything left on the track that one runs into.
func _ball_clashes() -> void:
	var gone: Array = []
	for k in _balls.size():
		var here: Vector3 = _balls[k]["node"].global_position
		var radius := float(_balls[k]["radius"])
		for j in range(k + 1, _balls.size()):
			if _balls[j]["node"].global_position.distance_to(here) < radius + float(_balls[j]["radius"]):
				gone.append("ball%d" % int(_balls[k]["n"]))
				gone.append("ball%d" % int(_balls[j]["n"]))
		for what: String in items.things_near(here, radius):
			gone.append("ball%d" % int(_balls[k]["n"]))
			gone.append(what)
	if not gone.is_empty():
		items.say_gone(gone)


## A side position kept off the edges.
func inside(piece: int, s: float, lat: float) -> float:
	var sides: Vector2 = map.limits(piece, s) if course != null else _floor(piece, s)
	return clampf(lat, sides.x * 0.8, sides.y * 0.8)


func _floor(piece: int, s: float) -> Vector2:
	map.frame(piece, s, _floor_frame)
	return Vector2(-_floor_frame.left_width, _floor_frame.right_width)


## The ground this far ahead of a racer on its own way and side, or the end of the track
## before a launch.
func point_ahead(from: TrackMap.State, metres: float, lift: float) -> Vector3:
	map.ahead(from.piece, from.s, from.route, metres, _spot)
	if track != null and map.data.pieces[_spot.piece].launch >= 0:
		_spot.piece = map.data.launches[map.data.pieces[_spot.piece].launch].before
		_spot.s = map.data.pieces[_spot.piece].length - 0.5
	return map.surface_point(_spot.piece, _spot.s, inside(_spot.piece, _spot.s, from.lat), lift)


## Falls apart, and hits nobody.
func _crumble(ball: Dictionary, burst := false) -> void:
	var node: MeshInstance3D = ball["node"]
	var radius := float(ball["radius"])
	var up: Vector3 = ball.get("up", Vector3.UP)
	fx.burst("ball_hit" if burst else "ball_end", node.global_position - (Vector3.ZERO if burst else up * radius), up,
			int(ball["owner"]) == my_id, "snow", Vector3.ZERO, 1.0, up, radius)
	node.queue_free()
	_balls.erase(ball)


## Bursts. Each copy works out whether its own racers are close enough to be hit. The bigger
## it has grown, the further it reaches.
func _burst(ball: Dictionary) -> void:
	var here: Vector3 = ball["node"].global_position
	var reach := float(ball["radius"]) + ball_touch + ball_reach
	_crumble(ball, true)
	for r: Dictionary in racers:
		if bool(r["finished"]) or not is_local(r) or (int(r["id"]) == int(ball["owner"]) and not bool(ball["clear"])):
			continue
		if r["node"].global_position.distance_to(here) < reach and r["node"].spin_out():
			items._say_hurt(r, "ball%d" % int(ball["n"]), int(ball["owner"]))


## Another machine says this snowball has burst, and where.
func remove_ball(n: int, where: Variant = null) -> void:
	_ball_known[n] = true
	for ball: Dictionary in _balls.duplicate():
		if int(ball["n"]) == n:
			if where is Array:
				ball["node"].global_position = RaceItems._unpack(where)
			_burst(ball)
