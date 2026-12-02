extends Node
## What the players' machines tell each other in an online race.
##
## Each machine runs its own penguin; the host's also runs the computer racers. Fifteen
## times a second each sends where the racers it runs are:
##   S  race number, then per racer: id, flags, moves, extra, item held, protection left, jellies and shark, sting, position (3 floats), velocity (3 x 16 bit)
## Everything else is a small JSON message (J):
##   start   host: the course and the grid, with everyone's look; everyone builds it and answers
##   loaded  ...with this, so the host can start the countdown when all are ready
##   go      host: the countdown starts now
##   fin     a racer is home (from the machine that runs it), with its time
##   ball    a snowball was thrown
##   gone    a snowball burst on a racer (from the machine that runs that racer)
##   take    a racer hit a snowman (from the same)
##   item    anything to do with items; race_items.gd says who decides what
##   over    host: the results table; everyone shows the same one
##   lobby   host: back to the lobby
##   hello   a player whose connection came back says where it thinks things are;
##           the host answers with go / over / lobby if it missed one
##
## Race time is each machine's own, counted from its own GO, so a slow connection costs
## nobody time; the host only collects the times.

const Looks := preload("res://scripts/looks.gd")
const Courses := preload("res://scripts/courses.gd")
const GrandPrix := preload("res://scripts/grand_prix.gd")

const K_STATE := 83  # S
const K_JSON := 74   # J
const SEND_EVERY := 1.0 / 15.0
## A race is filled with computer racers up to this many.
const FIELD := 12
## Bump when the packets, the courses or the rules of a race change, so a player on an old
## page is told to reload.
const PROTOCOL := 8
## The host starts the countdown without a machine that hasn't built the course by now.
const LOAD_WAIT := 10.0

const BotNames := preload("res://scripts/bot_names.gd")

var main: Node
var net: Node
## Counts the races in this room; packets from another race are ignored.
var race_no := 0

var _clock := 0.0
var _loaded := {}
var _load_wait := 0.0
var _go_sent := true
var _was_host := false


func _ready() -> void:
	net.packet.connect(_on_packet)
	net.room_changed.connect(_on_room_changed)
	net.left.connect(_on_left)
	net.away.connect(func(seat: int) -> void:
		if _race():
			_race().away_seats[seat] = true)
	net.back.connect(func(seat: int) -> void:
		if _race():
			_race().away_seats.erase(seat))
	net.reconnected.connect(func() -> void:
		var race := _race()
		net.send_json(net.BROADCAST, {"t": "hello", "n": race_no, "phase": race.phase if race else -1, "proto": PROTOCOL}))
	_was_host = net.is_host


func _race() -> Node:
	var race: Node = main.race
	if race != null and is_instance_valid(race) and main.online:
		return race
	return null


func _process(delta: float) -> void:
	if not net.active():
		return
	var race := _race()
	if race == null:
		return
	if net.is_host and not _go_sent:
		_load_wait += delta
		var ready := true
		for r: Dictionary in race.racers:
			var seat := int(r["seat"])
			if seat >= 0 and seat != net.slot and not _loaded.has(seat) and not race.away_seats.has(seat):
				ready = false
		if ready or _load_wait > LOAD_WAIT:
			_send_go()
	_clock += delta
	if _clock >= SEND_EVERY:
		_clock = fmod(_clock, SEND_EVERY)
		_send_state(race)


# ---------------------------------------------------------------- host

## Who races, and how everyone looks: the room's players, optionally filled out with bots.
func pick_field(with_bots := true) -> Array:
	var grid: Array = []
	var looks: Array = []
	var seats: Array = net.players.duplicate()
	seats.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["slot"]) < int(b["slot"]))
	for p: Dictionary in seats:
		grid.append({"seat": int(p["slot"]), "name": str(p["name"]), "skin": str(p["skin"]), "bot": false})
		looks.append(str(p["skin"]))
	if with_bots:
		var names := BotNames.pick(FIELD, grid.map(func(entry: Dictionary) -> String: return entry["name"]))
		var bot_looks := Looks.for_bots(FIELD, looks)
		while grid.size() < FIELD:
			grid.append({"seat": -1, "name": names.pop_back(), "skin": bot_looks.pop_back(), "bot": true})
	grid.shuffle()
	for i in grid.size():
		grid[i]["id"] = i
	return grid


## Host: start a race for everyone in the room, optionally filled out with computer racers.
func host_start(course_id: String, level: String, with_bots := true) -> void:
	if not net.is_host:
		return
	if course_id == Courses.GRAND_PRIX:
		host_start_grand_prix(level, with_bots)
		return
	var grid := pick_field(with_bots)
	race_no = (race_no + 1) % 250
	var message := {"t": "start", "n": race_no, "course": course_id, "level": level, "grid": grid, "proto": PROTOCOL}
	net.set_room({"racing": true, "course": course_id})
	net.send_json(net.BROADCAST, message)
	_start(message)


## Host: start a 4-race online Grand Prix for everyone in the room.
func host_start_grand_prix(level: String, with_bots := true) -> void:
	if not net.is_host or Courses.new_tracks().is_empty():
		return
	var cup := GrandPrix.new()
	cup.begin(pick_field(with_bots))
	_host_send_gp_race(cup, level)


func _host_send_gp_race(cup: RefCounted, level: String) -> void:
	var next_id: String = cup.next_course()
	var grid: Array = cup.grid.duplicate(true)
	race_no = (race_no + 1) % 250
	var message := {
		"t": "start", "n": race_no, "course": next_id, "level": level,
		"grid": grid, "proto": PROTOCOL, "gp": cup.to_dict(),
	}
	net.set_room({"racing": true, "course": Courses.GRAND_PRIX})
	net.send_json(net.BROADCAST, message)
	_start(message)


## Host: advance an online Grand Prix from standings to next race, podium, or back to lobby.
func host_next_grand_prix(level: String) -> void:
	if not net.is_host:
		return
	if main.grand_prix == null:
		host_lobby()
	elif not main.grand_prix.over():
		_host_send_gp_race(main.grand_prix, level)
	elif main.menus.podium_shown():
		host_lobby()
	else:
		net.send_json(net.BROADCAST, {"t": "gp_podium", "n": race_no})
		main.show_online_podium()


func _start(message: Dictionary) -> void:
	race_no = int(message["n"])
	_loaded = {}
	_load_wait = 0.0
	_go_sent = false
	main.begin_online_race(message)
	if not net.is_host:
		net.send_json(net.BROADCAST, {"t": "loaded", "n": race_no})


func _send_go() -> void:
	_go_sent = true
	net.send_json(net.BROADCAST, {"t": "go", "n": race_no, "in": 3.5})
	var race := _race()
	if race and race.phase == race.Phase.GRID:
		race.start_countdown(3.5)


## Host: everyone back to the lobby (to change course, or wait for friends).
func host_lobby() -> void:
	if not net.is_host:
		return
	net.set_room({"racing": false})
	net.send_json(net.BROADCAST, {"t": "lobby"})
	main.to_lobby()


## Hooked to the race's `event` signal by main.
func on_race_event(kind: String, data: Dictionary) -> void:
	if not net.active():
		return
	match kind:
		"finish":
			if bool(data.get("local", false)):
				net.send_json(net.BROADCAST, {"t": "fin", "n": race_no, "id": data["id"], "time": data["time"]})
		"ball":
			net.send_json(net.BROADCAST, {"t": "ball", "n": race_no, "ball": data})
		"ball_gone":
			net.send_json(net.BROADCAST, {"t": "gone", "n": race_no, "id": data["id"], "ball": data["n"], "pos": data["pos"]})
		"item_msg":
			var message := {"t": "item", "race": race_no, "e": data}
			# only the host answers these, so only the host needs them
			net.send_json(net.host_slot if data["k"] in ["want", "ask"] else net.BROADCAST, message)
		"take":
			net.send_json(net.BROADCAST, {"t": "take", "n": race_no, "id": data["id"], "kind": data["kind"], "i": data["i"]})
		"over":
			if net.is_host:
				net.send_json(net.BROADCAST, {"t": "over", "n": race_no, "rows": data["rows"]})
				if main.grand_prix == null:
					net.set_room({"racing": false})


func _on_room_changed() -> void:
	var race := _race()
	if race and race.is_host != net.is_host and not net.reconnecting:
		# The host has gone and it's us now (or we were the host, dropped, and came back
		# as a guest): take over, or hand back, the computer racers.
		race.is_host = net.is_host
		race.apply_roles()
		race.items.host_changed()
		if net.is_host:
			if race.phase == race.Phase.GRID:
				_go_sent = false
				_load_wait = LOAD_WAIT - 2.0
			elif race.phase == race.Phase.OVER and main.grand_prix == null:
				net.set_room({"racing": false})
	_was_host = net.is_host


func _on_left(seat: int) -> void:
	var race := _race()
	if race:
		race.away_seats.erase(seat)
		race.make_bot(seat)
	if main.grand_prix != null:
		main.grand_prix.make_bot(seat)


# ---------------------------------------------------------------- packets

func _send_state(race: Node) -> void:
	var out := StreamPeerBuffer.new()
	out.put_u8(race_no)
	var count := 0
	var body := StreamPeerBuffer.new()
	for r: Dictionary in race.racers:
		if not race.is_local(r):
			continue
		var node: RigidBody3D = r["node"]
		var position := node.global_position
		var v := node.linear_velocity
		body.put_u8(int(r["id"]))
		body.put_u8(node.net_flags())
		body.put_u8(node.net_moves())
		body.put_u8(node.net_extra())
		body.put_u8(node.net_held())
		body.put_u8(node.net_safe())
		body.put_u8(node.net_more())
		body.put_u8(node.net_zap())
		body.put_float(position.x)
		body.put_float(position.y)
		body.put_float(position.z)
		body.put_16(clampi(int(round(v.x * 100.0)), -32767, 32767))
		body.put_16(clampi(int(round(v.y * 100.0)), -32767, 32767))
		body.put_16(clampi(int(round(v.z * 100.0)), -32767, 32767))
		count += 1
	if count == 0:
		return
	out.put_u8(count)
	out.put_data(body.data_array)
	net.send(net.BROADCAST, K_STATE, out.data_array)


func _on_packet(from: int, kind: int, data: PackedByteArray) -> void:
	if kind == K_STATE:
		_read_state(from, data)
	elif kind == K_JSON:
		var message: Variant = JSON.parse_string(data.get_string_from_utf8())
		if message is Dictionary:
			_on_message(from, message)


func _read_state(from: int, data: PackedByteArray) -> void:
	var race := _race()
	if race == null or data.size() < 2:
		return
	var buffer := StreamPeerBuffer.new()
	buffer.data_array = data
	if buffer.get_u8() != race_no:
		return
	var count := buffer.get_u8()
	for i in count:
		if buffer.get_available_bytes() < 26:
			return
		var id := buffer.get_u8()
		var flags := buffer.get_u8()
		var moves := buffer.get_u8()
		var extra := buffer.get_u8()
		var held := buffer.get_u8()
		var safe := buffer.get_u8()
		var more := buffer.get_u8()
		var zapped := buffer.get_u8()
		var position := Vector3(buffer.get_float(), buffer.get_float(), buffer.get_float())
		var v := Vector3(buffer.get_16(), buffer.get_16(), buffer.get_16()) / 100.0
		var r: Dictionary = race.racer(id)
		if r.is_empty() or race.is_local(r):
			continue
		if _runs(from, r):
			(r["node"] as RigidBody3D).net_update(position, v, flags, moves, extra, held, safe, more, zapped)


## A player may only speak for their own penguin; the host speaks for the computer's.
func _runs(from: int, r: Dictionary) -> bool:
	return not r.is_empty() and from == (net.host_slot if bool(r["bot"]) else int(r["seat"]))


func _on_message(from: int, message: Dictionary) -> void:
	var kind := str(message.get("t"))
	var race := _race()
	if kind == "start":
		if from == net.host_slot:
			if int(message.get("proto", PROTOCOL)) != PROTOCOL:
				main.notice("version")
				return
			_start(message)
		return
	if kind == "lobby":
		if from == net.host_slot:
			main.to_lobby()
		return
	if kind == "hello":
		if net.is_host:
			_answer_hello(from, message)
		return
	if race == null or int(message.get("race", message.get("n", -1))) != race_no:
		return
	match kind:
		"loaded":
			_loaded[from] = true
		"go":
			if from == net.host_slot and race.phase == race.Phase.GRID:
				_go_sent = true
				race.start_countdown(float(message.get("in", 3.5)))
		"fin":
			var r: Dictionary = race.racer(int(message.get("id", -1)))
			if not r.is_empty() and not race.is_local(r):
				race.remote_finish(int(message["id"]), float(message.get("time", 0.0)))
		"ball":
			var ball: Variant = message.get("ball")
			if ball is Dictionary and race.phase == race.Phase.RACING:
				race.add_ball(ball)
		"gone":
			if _runs(from, race.racer(int(message.get("id", -1)))):
				race.remove_ball(int(message.get("ball", -1)), message.get("pos"))
		"item":
			var e: Variant = message.get("e")
			if e is Dictionary:
				# some things only the host may say; the rest, whoever runs that racer
				var allowed: bool = from == net.host_slot if str(e.get("k", "")) in ["got", "no", "shrink", "notyet", "gone", "sync"] \
						else _runs(from, race.racer(int(e.get("id", -1))))
				if allowed:
					race.items.receive(e)
		"take":
			if _runs(from, race.racer(int(message.get("id", -1)))):
				race.course.take(str(message.get("kind", "")), int(message.get("i", -1)))
		"over":
			if from == net.host_slot:
				race.show_results(message.get("rows", []))
		"gp_podium":
			if from == net.host_slot:
				main.show_online_podium()


## A player is back after a dropped connection: tell them what they missed.
func _answer_hello(seat: int, message: Dictionary) -> void:
	var race := _race()
	if race == null:
		if int(message.get("phase", -1)) >= 0:
			net.send_json(seat, {"t": "lobby"})
		return
	if int(message.get("n", -1)) != race_no:
		net.send_json(seat, {"t": "lobby"})
	elif race.phase == race.Phase.OVER:
		if main.grand_prix != null and main.menus.podium_shown():
			net.send_json(seat, {"t": "gp_podium", "n": race_no})
		else:
			net.send_json(seat, {"t": "over", "n": race_no, "rows": race.results})
	elif race.phase >= race.Phase.COUNTDOWN and int(message.get("phase", 0)) == race.Phase.GRID:
		net.send_json(seat, {"t": "go", "n": race_no, "in": maxf(0.0, race.countdown)})
