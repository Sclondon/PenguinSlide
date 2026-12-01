extends Node
## The dev page: one track to try everything on, with a tuning panel (dev_panel.gd). main.gd
## makes this only in the dev page's own build, or with `-- --dev` on a PC; the real game's
## export leaves this whole folder out. Nothing here goes online or touches a player's save.
##
## It drives the same race.gd the game uses. Normally there's no countdown, lap limit or
## finish (the track's laps are set very high); "race from the start" puts them back.

const Settings := preload("res://scripts/dev/dev_settings.gd")
const DevPanel := preload("res://scripts/dev/dev_panel.gd")
const Lines := preload("res://scripts/dev/dev_lines.gd")
const TextBox := preload("res://scripts/dev/dev_text.gd")
const DummyBrain := preload("res://scripts/dev/dummy_brain.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const TrackData := preload("res://scripts/track/track_data.gd")
const Items := preload("res://scripts/items.gd")
const Look := preload("res://scripts/penguin_look.gd")

## The track it loads: the first of these that's there. Neither is ever in the game's list.
const COURSES := [["dev_track", "res://data/courses/dev_track.json"], ["small", "res://tests/small_course_data.json"]]
const ITEM_NAMES := {"mackerel": "Mackerel", "sardines": "Sardines", "squid": "Squid", "snowball": "Snowball",
	"pufferfish": "Pufferfish", "shrimp": "Shrimp", "crystal": "Ice crown", "jelly": "Jelly",
	"jelly_triple": "Three jellies", "shark": "Shark"}
## "normal" is the section's own speed, if it has one.
const SPEEDS := {"still": 0.0, "normal": 15.0, "fast": 35.0}
const ENDLESS := 100000
const DUMMY_MOST := 7
const READOUTS := {"speed": "Speed", "ground": "Ground", "air": "Air and landings", "waves": "Waves", "place": "Place and lap",
	"section": "Section time", "frames": "Frame rate"}

var player_file := Settings.file("player.cfg")
var view_file := Settings.file("view.json")
## Which course it's on: "" for the dev course, or one of the game's own.
var course_id := ""
var main: Node
var settings: Settings
var panel: Control
var text: CanvasLayer
var lines: Node3D

## What the panel's buttons change.
var from_start := false
var go_speed := "normal"
var unlimited := ""
var no_waits := false
var bubble_always := ""
var dummies := 0
var dummy_mode := "still"
var dummy_speed := 12.0
var slow := 1.0
var frozen := false
var show := {}

## The last place gone to: [piece, s, lat, speed], for the retry button.
var last_go: Array = []

var _laps := 0
var _ready_once := false
var _stepping := false
var _homes := {}
var _top := 0.0
var _air := 0.0
var _last_air := 0.0
var _landing := ""
var _wave := ""
var _wave_speed := 0.0
var _piece := -1
var _piece_began := 0.0
var _piece_fair := false
var _best := {}
var _section := ""
var _frames := PackedFloat32Array()
var _frame_at := 0
var _last_usec := 0
var _refused := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# after the race and the racers have moved
	process_physics_priority = 100
	_frames.resize(240)
	for key: String in READOUTS:
		show[key] = key in ["speed", "ground", "frames"]
	var kept: Variant = JSON.parse_string(FileAccess.get_file_as_string(view_file)) if FileAccess.file_exists(view_file) else null
	if kept is Dictionary:
		for key: String in READOUTS:
			show[key] = bool(kept.get(key, show[key]))
	lines = Lines.new()
	lines.dev = self
	add_child(lines)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	if settings != null:
		settings.save_now()
		settings.put_game_back()


func _notification(what: int) -> void:
	if settings != null and _ready_once and what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		settings.save_now()


## [id, file] of the track to load.
func course() -> Array:
	if course_id != "":
		return [course_id, TrackData.PATH]
	for which: Array in COURSES:
		if ResourceLoader.exists(which[1]):
			return which
	return COURSES[1]


func save_view() -> void:
	var file := FileAccess.open(view_file, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(show))
		file.close()


# ---------------------------------------------------------------- starting and restarting

## Starts again: on the open track, or a normal race. Also what Restart and Quit do here.
func begin() -> void:
	set_frozen(false)
	main.online = false
	main._ensure_course("")
	var data: RefCounted = main.track.data
	if _laps == 0:
		_laps = data.laps
	data.laps = _laps if from_start else ENDLESS
	var grid: Array = [{"id": 0, "seat": 0, "name": main.player_name, "skin": main.skin, "bot": false}]
	var bots: Array = main._bots(dummies, [main.skin])
	for k in dummies:
		bots[k]["id"] = k + 1
		grid.append(bots[k])
	main.state = "race"
	main._new_race(grid, 0, true, true, "normal")
	_homes.clear()
	_top = 0.0
	_piece = -1
	if not _ready_once:
		settings = Settings.new(main)
		settings.read_defaults()
		text = TextBox.new()
		add_child(text)
		panel = DevPanel.new()
		panel.dev = self
		main.hud.add_child(panel)
		_ready_once = true
	else:
		settings.apply_all()
	if bubble_always != "":
		var keep := bubble_always
		bubble_always = ""
		set_bubble_always(keep)
	lines.rebuild()
	for r: Dictionary in main.race.racers:
		if bool(r["bot"]):
			var node: Node3D = r["node"]
			if node.brain != null:
				node.brain.queue_free()
			var brain := DummyBrain.new()
			brain.mode = dummy_mode
			node.add_child(brain)
			node.brain = brain
			node.drag_scale = 1.0
	mine()["node"].did.connect(_on_did)
	main.hud.visible = true
	main.cam.demo = false
	main.menus.show_screen("")
	if from_start:
		main.race.start_countdown(3.9)
	else:
		main.race.start_countdown(0.0)
		main.race._process(0.0)
		main.hud.clear_message()
		if last_go.is_empty():
			_go_first()
		else:
			retry()
		if dummies > 0:
			gather(true)


func mine() -> Dictionary:
	return main.race.mine() if main.race != null else {}


func set_from_start(on: bool) -> void:
	from_start = on
	begin()


## The courses it can load: [id, name], the dev course first.
func courses() -> Array:
	var out: Array = [["", "Dev course"]]
	for which: Dictionary in main.Track.courses():
		out.append([which["id"], which["name"]])
	return out


func set_course(id: String) -> void:
	if id == course_id:
		return
	course_id = id
	last_go = []
	_best.clear()
	_section = ""
	set_frozen(false)
	lines.clear()
	main.race.free()
	main.race = null
	main.track.free()
	main.track = null
	_laps = 0
	begin()


func set_dummies(count: int) -> void:
	dummies = clampi(count, 0, DUMMY_MOST)
	var r := mine()
	if not r.is_empty() and not from_start and r["at"].launch < 0:
		last_go = [r["at"].piece, r["at"].s, r["at"].lat, r["node"].get_speed()]
	begin()


# ---------------------------------------------------------------- going to places

## Every place there's a button for: [name, piece, metres along it, to the side, speed].
func places() -> Array:
	var out: Array = []
	var marked: Array = main.track.sections()
	for section: Dictionary in marked:
		out.append([section["name"], section["piece"], section["s"], section["lat"], section["speed"]])
	if marked.is_empty():
		for p in main.track.data.pieces:
			if p.launch < 0:
				out.append([str(p.id).capitalize(), p.index, minf(2.0, p.length * 0.3), main.race.map.best_line(p.index, 2.0), 0.0])
	return out


func _go_first() -> void:
	go_to(main.track.data.lap[0], 2.0)


## `lat` is left out for the best line, and `own` is the place's own normal speed (0 for none).
func go_to(piece: int, s: float, lat := INF, own := 0.0) -> void:
	var speed: float = SPEEDS[go_speed]
	if go_speed == "normal" and own > 0.0:
		speed = own
	last_go = [piece, s, main.race.map.best_line(piece, s) if is_inf(lat) else lat, speed]
	retry()


func retry() -> void:
	if last_go.is_empty() or from_start:
		begin()
		return
	var r := mine()
	place(r, int(last_go[0]), float(last_go[1]), float(last_go[2]), float(last_go[3]))
	main.cam.follow(r["node"])
	_top = 0.0
	_piece = -1


## Puts a racer down somewhere, with its gates, lap and route as if it had got there itself.
func place(r: Dictionary, piece: int, s: float, lat: float, speed: float) -> void:
	var race: Node3D = main.race
	var map: RefCounted = race.map
	var data: RefCounted = map.data
	var p: Object = data.pieces[piece]
	var at: TrackMap.State = r["at"]
	s = clampf(s, 0.3, maxf(0.3, p.length - 0.5))
	at.copy(map.start(0))
	at.piece = piece
	at.s = s
	at.lat = race.inside(piece, s, lat)
	at.index = clampi(int(s / p.step), 0, p.n - 2)
	at.height = 0.72
	if p.lap:
		at.lap = 1
		at.gate = map.joint_gates[p.from]
		for k in map.piece_gates[piece]:
			if map.gates[k].s <= s:
				at.gate = k
		if p.split >= 0:
			at.route[p.split] = p.way
			# a gate can be on the way in: what counts is that the next one fits
	else:
		# back before the line: let it through the slip road again
		race.track.set_slip_open(true)
		race._slip_open = true
	at.safe_piece = piece
	at.safe_s = s
	at.safe_lat = at.lat
	r["index"] = at.index
	r["off"] = 0.0
	r["stuck"] = 0.0
	r["lost"] = 0.0
	r["far"] = s
	r["put_back"] = -INF
	var up: Vector3 = map.normal(piece, s, at.lat)
	var frame := TrackMap.Frame.new()
	map.frame(piece, s, frame)
	var forward := Vector3(frame.forward.x, 0.0, frame.forward.z).normalized()
	# the capsule's round end rests on the ground, whichever way that faces
	var middle: Vector3 = map.surface_point(piece, s, at.lat) + up * 0.47 + Vector3.UP * 0.25
	var node: RigidBody3D = r["node"]
	node.place(Transform3D(Basis.looking_at(forward.slide(up).normalized(), Vector3.UP), middle), speed)
	node.safe_left = 0.0
	if speed < 0.5 and bool(data.surfaces[map.surface_name(piece, s, at.lat)]["walk"]) and up.y > cos(deg_to_rad(13.0)):
		node.stand()
	elif speed > 0.5:
		node.linear_velocity = forward.slide(up).normalized() * speed
	race._note(r)


# ---------------------------------------------------------------- the player

## Starts again where you are as another kind of penguin, in the same colour and clothes.
func set_kind(which: int) -> void:
	var r := mine()
	if not r.is_empty() and not from_start and r["at"].launch < 0:
		last_go = [r["at"].piece, r["at"].s, r["at"].lat, r["node"].get_speed()]
	main.set_skin(Look.Looks.with_kind(main.skin, which))
	begin()


func pose(which: String) -> void:
	var node: RigidBody3D = mine()["node"]
	match which:
		"foot":
			node.stand()
		"belly":
			node.on_foot = false
			node.on_butt = false
			node._belly_left = 1.0
		"butt":
			node.on_foot = false
			node.on_butt = true
			node._belly_left = 1.0


func become(what: String) -> void:
	var node: RigidBody3D = mine()["node"]
	var items: Node3D = main.race.items
	match what:
		"small":
			if node.small_left > 0.0:
				node.small_left = 0.0
			else:
				node.safe_left = 0.0
				node.ice_left = 0.0
				node.shrink(items.small_time)
		"ice":
			if node.ice_left > 0.0:
				node.ice_left = 0.0
			else:
				node.turn_to_ice(items.ice_time)
		"flash":
			node.safe_left = 0.0 if node.safe_left > 0.0 else maxf(node.safe_time, 0.1) + 1.0
		"dizzy":
			node.ice_left = 0.0
			node.safe_left = 0.0
			node.spin_out()


func give(id: String) -> void:
	var node: Node3D = mine()["node"]
	node.give_item(id, int(Items.TABLE[id]["uses"]))


func set_unlimited(id: String) -> void:
	unlimited = "" if unlimited == id else id
	if unlimited != "":
		give(unlimited)


## A bubble this far ahead, showing one item for as long as it's there ("" for the usual mix).
func put_bubble(id: String) -> void:
	var r := mine()
	var map: RefCounted = main.race.map
	var at: TrackMap.State = r["at"]
	var spot := TrackMap.State.new()
	map.ahead(at.piece, at.s, at.route, 14.0 + r["node"].get_speed() * 0.6, spot)
	if map.data.pieces[spot.piece].launch >= 0:
		_say("There's no room for a bubble before the launch.")
		return
	var lat: float = main.race.inside(spot.piece, spot.s, at.lat)
	var ground: Vector3 = map.surface_point(spot.piece, spot.s, lat)
	var order: Array = Items.IDS.duplicate()
	var made: Dictionary = main.race.items.add_bubble({"piece": spot.piece, "s": spot.s, "lat": lat,
		"pos": ground + map.normal(spot.piece, spot.s, lat) * 1.1, "set": id if id != "" else bubble_always, "wait": 0.0,
		"order": order, "round": _round(order), "phase": 0.0})
	made["dev_set"] = id
	settings.apply_to_bubble(made["film"])


func _round(order: Array) -> float:
	var whole := 0.0
	for id: String in order:
		whole += float(Items.TABLE[id]["turn"])
	return whole


func set_bubble_always(id: String) -> void:
	bubble_always = "" if bubble_always == id else id
	for bubble: Dictionary in main.race.items.bubbles:
		if not bubble.has("own_set"):
			bubble["own_set"] = str(bubble.get("dev_set", bubble["set"]))
		if bubble["own_set"] == "":
			bubble["set"] = bubble_always


## Pops the nearest bubble, with nobody getting what's in it.
func pop_bubble() -> void:
	var items: Node3D = main.race.items
	var r := mine()
	var best := -1
	var nearest := INF
	for b in items.bubbles.size():
		var gap: float = r["node"].global_position.distance_to(items.bubbles[b]["pos"])
		if items.ready_at(items.bubbles[b]) and gap < nearest:
			nearest = gap
			best = b
	if best < 0:
		_say("There's no bubble to pop. Add one first.")
		return
	items._pop(best, r, Items.showing(items.bubbles[best], main.race.clock))


func clear_bubbles() -> void:
	for bubble: Dictionary in main.race.items.bubbles:
		bubble["holder"].queue_free()
	main.race.items.bubbles.clear()
	main.race.items.pending.clear()


## The real thing, coming at the player. From nobody, so nobody cheers.
func hit_me(what: String) -> void:
	var race: Node3D = main.race
	var items: Node3D = race.items
	var r := mine()
	var at: TrackMap.State = r["at"]
	var node: RigidBody3D = r["node"]
	if at.launch >= 0:
		_say("Not during a launch.")
		return
	node.safe_left = 0.0
	node.ice_left = 0.0
	match what:
		"snowball":
			var behind := TrackMap.State.new()
			race.map.ahead(at.piece, at.s, at.route, -10.0, behind)
			race._ball_seq += 1
			race.add_ball({"n": 900000 + race._ball_seq, "owner": -2, "speed": node.get_speed() + race.ball_faster,
				"pos": items._pack(race.map.surface_point(behind.piece, behind.s, at.lat)), "route": Array(at.route)})
		"squid":
			items._add_slick(-2, items._next(-2), race.point_ahead(at, 4.0 + node.get_speed() * 0.5, 0.0))
		"pufferfish":
			var to: Vector3 = race.point_ahead(at, node.get_speed() * (items.puff_flight + items.puff_time), 0.4)
			items._add_puffer(-2, items._next(-2), node.global_position + Vector3.UP, to)
		"shrimp":
			node.small_left = 0.0
			node.shrink(items.small_time)


# ---------------------------------------------------------------- dummies

func bots() -> Array:
	return main.race.racers.filter(func(r: Dictionary) -> bool: return bool(r["bot"]))


func set_dummy_mode(which: String) -> void:
	dummy_mode = which
	_homes.clear()
	for r: Dictionary in bots():
		r["node"].brain.mode = which


## Brings every dummy to just ahead of the player, or just behind.
func gather(ahead: bool) -> void:
	var me := mine()
	var at: TrackMap.State = me["at"]
	if at.launch >= 0:
		_say("Not during a launch.")
		return
	_homes.clear()
	var spot := TrackMap.State.new()
	var k := 0
	for r: Dictionary in bots():
		var row := 8.0 + 2.5 * float(k / 3)
		main.race.map.ahead(at.piece, at.s, at.route, row if ahead else -row, spot)
		if main.race.map.data.pieces[spot.piece].launch >= 0:
			_say("There's a launch in the way.")
			return
		place(r, spot.piece, spot.s, at.lat + (float(k % 3) - 1.0) * 2.2, me["node"].get_speed() if dummy_mode != "still" else 0.0)
		k += 1


## The first dummy uses an item on the player: from a useful place, for real.
func dummy_uses(id: String) -> void:
	var all := bots()
	if all.is_empty():
		_say("There are no dummies. Add one first.")
		return
	var me := mine()
	var at: TrackMap.State = me["at"]
	if at.launch >= 0:
		_say("Not during a launch.")
		return
	var r: Dictionary = all[0]
	var node: RigidBody3D = r["node"]
	var gap := -10.0
	match id:
		"squid":
			gap = 9.0
		"pufferfish":
			gap = -(main.race.items.puff_throw - me["node"].get_speed() * main.race.items.puff_time)
		"crystal":
			gap = -2.5
	var spot := TrackMap.State.new()
	main.race.map.ahead(at.piece, at.s, at.route, gap, spot)
	if main.race.map.data.pieces[spot.piece].launch >= 0:
		_say("There's a launch in the way.")
		return
	_homes.erase(int(r["id"]))
	place(r, spot.piece, spot.s, at.lat, me["node"].get_speed())
	me["node"].safe_left = 0.0
	me["node"].ice_left = 0.0
	if id == "shrimp":
		main.race.items.last_shrink = -INF
	node.give_item(id, 1)
	if not main.race.items.use(r):
		# most often because it isn't on the ground for a moment
		_say("It couldn't use that here. Try again on a smoother part.")
		node.spend_item()


func _carry_dummies(delta: float) -> void:
	var race: Node3D = main.race
	var map: RefCounted = race.map
	var me := mine()
	var k := 0
	for r: Dictionary in bots():
		var node: RigidBody3D = r["node"]
		var at: TrackMap.State = r["at"]
		var id := int(r["id"])
		k += 1
		r["stuck"] = 0.0
		r["lost"] = 0.0
		if node.locked or node.stunned > 0.0 or node.arc or node.ice_left > 0.0 or bool(r["finished"]) or race.phase != race.Phase.RACING:
			_homes.erase(id)
			continue
		if not _homes.has(id):
			if at.off or map.data.pieces[at.piece].launch >= 0 or at.height > 1.6:
				continue
			var home := TrackMap.State.new()
			home.piece = at.piece
			home.s = at.s
			home.lat = at.lat
			home.route = at.route.duplicate()
			_homes[id] = home
		var home: TrackMap.State = _homes[id]
		var speed := 0.0
		if dummy_mode == "follow":
			speed = dummy_speed
			map.ahead(home.piece, home.s, home.route, speed * delta, home)
		elif dummy_mode == "beside":
			var from: TrackMap.State = me["at"]
			if from.launch >= 0:
				continue
			speed = me["node"].get_speed()
			map.ahead(from.piece, from.s, from.route, -1.6 * float((k - 1) / 2), home)
			home.lat = from.lat + (1.0 if k % 2 == 1 else -1.0) * 2.0
		if map.data.pieces[home.piece].launch >= 0:
			_homes.erase(id)  # off the end on its own: the launch takes it
			node.linear_velocity = node.track_forward * maxf(speed, 8.0)
			continue
		home.lat = race.inside(home.piece, home.s, home.lat)
		var up: Vector3 = map.normal(home.piece, home.s, home.lat)
		node.global_position = map.surface_point(home.piece, home.s, home.lat) + up * 0.47 + Vector3.UP * 0.25
		node.linear_velocity = node.track_forward.slide(up).normalized() * speed


# ---------------------------------------------------------------- time

func set_slow(value: float) -> void:
	slow = clampf(value, 0.1, 1.0)
	if not frozen:
		Engine.time_scale = slow


func set_frozen(on: bool) -> void:
	frozen = on
	_stepping = false
	Engine.time_scale = 0.0 if on else slow


## One physics step, then still again.
func step() -> void:
	if not frozen:
		set_frozen(true)
	else:
		_stepping = true
		Engine.time_scale = 1.0


func _physics_process(delta: float) -> void:
	if not _ready_once or main.race == null or main.paused or main.state != "race":
		return
	_carry_dummies(delta)
	if _stepping:
		_stepping = false
		Engine.time_scale = 0.0
	var r := mine()
	if r.is_empty():
		return
	var node: Node3D = r["node"]
	if unlimited != "" and node.item == "" and node.asked_shrink == "":
		give(unlimited)
	if no_waits:
		main.race.items.last_shrink = -INF
		for bubble: Dictionary in main.race.items.bubbles:
			# long enough to see it pop
			if float(bubble["back_at"]) > main.race.clock + 0.6:
				bubble["back_at"] = main.race.clock + 0.6
				bubble["taken_until"] = bubble["back_at"]
	_watch(r, delta)


# ---------------------------------------------------------------- what the numbers show

func _watch(r: Dictionary, delta: float) -> void:
	var node: Node3D = r["node"]
	var at: TrackMap.State = r["at"]
	_top = maxf(_top, node.get_speed())
	if node.grounded:
		if _air > 0.0:
			_last_air = _air
		_air = 0.0
	else:
		_air += delta
	if at.piece != _piece:
		var now: float = main.race.clock
		if _piece >= 0 and _piece_fair:
			var took := now - _piece_began
			var id: String = main.track.data.pieces[_piece].id
			_section = "%s: %.2f s" % [id.capitalize(), took]
			if _best.has(id):
				_section += "  (%+.2f against last time)" % (took - float(_best[id]))
			_best[id] = took
		# only a piece ridden from its start counts
		_piece_fair = _piece >= 0 and at.s < 3.0
		_piece = at.piece
		_piece_began = now


func _on_did(what: String) -> void:
	var node: Node3D = mine()["node"]
	match what:
		"land":
			_landing = "clean, %.2f s in the air" % maxf(_air, _last_air)
		"flip":
			_landing = "clean, with a trick"
		"botch":
			_landing = "botched trick"
		"edge":
			_landing = "good edge jump"
		"crest":
			_wave_speed = node.get_speed()
		"smooth", "rough":
			_wave = "%s, %.0f° off, kept %d%%, %+.1f m/s; %d in a row; %s" % [what, node.last_landing.x, roundi(node.last_landing.y * 100.0),
				node.get_speed() - _wave_speed, node.smooth_run, _timing(node)]


## How far from the best moment it landed: early is still on the up side before a down side.
func _timing(node: Node3D) -> String:
	var ground: Node3D = node.course
	var speed := maxf(node.get_speed(), 3.0)
	if ground.wave_shape(node.track_s).y < -0.02:
		return "on a down side"
	for k in range(1, 40):
		var metres := k * 0.02 * speed
		if ground.wave_shape(node.track_s + metres).y < -0.02:
			return "%.2f s early" % (k * 0.02)
		if ground.wave_shape(node.track_s - metres).y < -0.02:
			return "%.2f s late" % (k * 0.02)
	return "no down side near"


## The speed it would settle at if this slope went on for ever, from the same numbers the
## penguin uses: gravity, friction, drag, air slowdown and the paddle.
func steady_speed() -> float:
	var r := mine()
	var node: RigidBody3D = r["node"]
	var n: Vector3 = node.ground_normal
	var down: float = -node.track_forward.slide(n).normalized().y
	var friction: float = float(node.surface["friction"]) * (node.ice_slip if node.ice_left > 0.0 else 1.0)
	var pull: float = node.gravity * (down - friction * n.y)
	var drag: float = node.drag * node.drag_scale * (node.butt_drag if node.on_butt else 1.0) * (node.ice_drag if node.ice_left > 0.0 else 1.0) \
			* (1.0 / (node.small_speed * node.small_speed) if node.small_left > 0.0 else 1.0) * (node.tuck_drag if node.tucked else 1.0)
	# slower than this it speeds up, faster and it slows down
	var low := 0.0
	var high := 150.0
	for k in 40:
		var v := (low + high) * 0.5
		var paddle: float = 0.0 if bool(node.surface["walk"]) or node.braking > 0.0 else node.paddle_accel
		var push: float = pull + paddle * clampf(1.0 - v / maxf(node.paddle_speed, 0.01), 0.0, 1.0)
		if push > drag * v * v + node.air_slow * v:
			low = v
		else:
			high = v
	return minf(low, node.max_speed)


func _process(delta: float) -> void:
	if not _ready_once:
		return
	var now := Time.get_ticks_usec()
	var real := (now - _last_usec) / 1000000.0 if _last_usec > 0 else 0.016
	_last_usec = now
	settings.tick(real)
	_frames[_frame_at] = real
	_frame_at = (_frame_at + 1) % _frames.size()
	if main.state == "results":
		begin()


## The lines of numbers on screen, for the ones that are switched on.
func readout() -> PackedStringArray:
	var out := PackedStringArray()
	var r := mine()
	if r.is_empty():
		return out
	var node: RigidBody3D = r["node"]
	var at: TrackMap.State = r["at"]
	var map: RefCounted = main.race.map
	var p: Object = map.data.pieces[at.piece]
	if show["speed"]:
		out.append("%.1f m/s, most %.1f" % [node.get_speed(), _top])
	if show["ground"]:
		var forward: Vector3 = node.track_forward
		if node.grounded:
			forward = forward.slide(node.ground_normal).normalized()
		var slope := -rad_to_deg(asin(clampf(forward.y, -1.0, 1.0)))
		out.append("%.1f° down, %s" % [slope, map.surface_name(at.piece, at.s, at.lat) if at.launch < 0 else "launch"])
		if node.grounded and not node.on_foot:
			out.append("Steady speed here %.1f m/s" % steady_speed())
		out.append("Air slowdown now %.3f" % PhysicsServer3D.body_get_direct_state(node.get_rid()).total_linear_damp)
	if show["air"]:
		out.append("Air %.2f s, last %.2f" % [_air, _last_air])
		out.append("Landing: %s" % (_landing if _landing != "" else "none yet"))
	if show["waves"]:
		out.append("Waves: %s" % (_wave if _wave != "" else "none yet"))
	if show["place"]:
		out.append("%s, %.0f m of %.0f, side %.1f" % [str(p.id).capitalize(), at.s, p.length, at.lat])
		var route := ""
		for k in at.route.size():
			if at.route[k] >= 0:
				route = "  way: %s" % str(map.data.splits[k]["ways"][at.route[k]]["id"])
		out.append("Lap %d%s" % [at.lap, route])
	if show["section"]:
		out.append(_section if _section != "" else "Section time: ride one from its start")
	if show["frames"]:
		var worst := 0.0
		for seconds in _frames:
			worst = maxf(worst, seconds)
		out.append("%d fps, worst frame %d ms" % [Engine.get_frames_per_second(), roundi(worst * 1000.0)])
	return out


func _say(message: String) -> void:
	panel.say(message)
