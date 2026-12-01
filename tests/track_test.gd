extends SceneTree
## The track core (scripts/track): the small made-up course, then every course in the game.
##
##     godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s res://tests/track_test.gd -- small
##
## `wedges` only runs the wedges (every lane, at four speeds). `landings` only runs the hills, and prints a LANDING line for each.
## After the `--`: `small`, `all`, or a course id (as many as you like). `map` leaves out the
## rolling bodies, and `penguin` adds one real penguin. `shots=<dir>`
## (without --headless) only takes pictures.

const Track := preload("res://scripts/track/track.gd")
const TrackData := preload("res://scripts/track/track_data.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const Launch := preload("res://scripts/track/launch.gd")
const SMALL := "res://tests/small_course_data.json"

var failed := 0
var track: Node3D
var map: TrackMap
var data: TrackData
var space: PhysicsDirectSpaceState3D
var now_testing := ""


func _initialize() -> void:
	_run()


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s: %s%s" % ["PASS" if ok else "FAIL", now_testing, what, ("  (" + detail + ")") if detail != "" else ""])


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var shots := ""
	var which: Array = []
	for a in args:
		if a.begins_with("shots="):
			shots = a.substr(6)
		elif a == "small":
			which.append(["small", SMALL])
		elif a == "all":
			for c: Dictionary in TrackData.list():
				which.append([c["id"], TrackData.PATH])
		elif not a in ["map", "penguin", "record", "landings", "listed", "wedges"]:
			which.append([a, TrackData.PATH])
	if which.is_empty():
		which.append(["small", SMALL])
	for one: Array in which:
		await _course(one[0], one[1], shots, not args.has("map"), args.has("penguin"))
	print("TRACK: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed > 0 else 0)


func _course(id: String, path: String, shots: String, bodies: bool, penguin: bool) -> void:
	now_testing = id
	if track != null:
		track.free()
	var began := Time.get_ticks_msec()
	track = Track.new()
	root.add_child(track)
	if not track.build(id, path):
		check("loads", false)
		return
	map = track.map
	data = track.data
	print("---- %s (%s): built in %d ms, %d gates, %d triangles drawn and %d solid; missing: %s" % [id, data.fingerprint, Time.get_ticks_msec() - began, map.gates.size(), track.triangles().x, track.triangles().y, ", ".join(data.missing)])
	check("no problems in the data", data.problems.is_empty())
	for problem in data.problems:
		print("  data problem: ", problem)
	for i in 3:
		await physics_frame
	space = track.get_world_3d().direct_space_state
	if shots != "":
		await _shots(shots)
		return
	if OS.get_cmdline_user_args().has("wedges"):
		await _wedges()
		return
	if OS.get_cmdline_user_args().has("landings"):
		await _over_hills()
		return
	_places()
	_laps()
	_wrong_ways()
	_resets()
	_flights()
	_looking_ahead()
	_timing()
	_rays()
	_winding()
	_objects()
	_minimap()
	if bodies:
		await _roll_all()
	if penguin:
		await _penguin()


# ---------------------------------------------------------------- the map

func _track_pieces() -> Array:
	return data.pieces.filter(func(p: TrackData.Piece) -> bool: return p.launch < 0)


func _in_share(p: TrackData.Piece, s: float, more := 1.0) -> bool:
	for share in p.shares:
		if (s if share.at_start else p.length - s) <= share.reach + more:
			return true
	return p.follows >= 0


func _is_host(p: TrackData.Piece) -> bool:
	for q in data.pieces:
		if q.follows == p.index:
			return true
	return false


func _places() -> void:
	var worst := 0.0
	var worst_at := ""
	var lost := 0
	var lost_at := ""
	var searched := 0
	var wrong := 0
	var wrong_at := ""
	var hint := TrackMap.State.new()
	var got := TrackMap.State.new()
	for p: TrackData.Piece in _track_pieces():
		for k in range(1, int(p.length / 2.0)):
			var s := k * 2.0
			for side: float in [-0.95, -0.5, 0.0, 0.5, 0.95]:
				var lat := side * map._read(p, p.floor_right if side > 0.0 else p.floor_left, s)
				for lift: float in [0.72, 5.0]:
					var at := map.surface_point(p.index, s, lat, lift)
					hint.piece = p.index
					hint.s = s - 1.0
					hint.index = map._index_at(p, s - 1.0)
					map.where(at, hint, Vector3.ZERO, got)
					if got.piece != p.index:
						lost += 1
						lost_at = "%s %.0f m, side %.1f gave %s" % [p.id, s, lat, data.pieces[got.piece].id]
					else:
						var off := maxf(absf(got.s - s), absf(got.lat - lat))
						if off > worst:
							worst = off
							worst_at = "%s %.0f m, side %.1f" % [p.id, s, lat]
				# with nothing to go on
				if not _in_share(p, s) and not _is_host(p):
					var f := map._heading(p, s)
					searched += 1
					map.where(map.surface_point(p.index, s, lat, 0.72), null, Vector3(f.x, 0, f.y) * 10.0, got)
					if got.piece != p.index or absf(got.s - s) > 0.5:
						wrong += 1
						wrong_at = "%s %.0f m, side %.1f gave %s %.0f m" % [p.id, s, lat, data.pieces[got.piece].id, got.s]
	check("places come back the same", worst < 0.05 and lost == 0, "worst %.3f m at %s; %d lost %s" % [worst, worst_at, lost, lost_at])
	check("places found with no hint", wrong == 0, "%d of %d wrong %s" % [wrong, searched, wrong_at])
	# all along and across whatever passes over or under something else, at several heights,
	# going both ways, with a hint and without
	var crossings := 0
	var stolen := 0
	var blind := 0
	var pairs := {}
	for p: TrackData.Piece in _track_pieces():
		for q: TrackData.Piece in _track_pieces():
			if q == p or q.next.has(p.index) or p.next.has(q.index) or not _box(p).intersects(_box(q)):
				continue
			var over_box := _box(q)
			var s := 0.5
			while s < p.length:
				for share: float in [-0.9, -0.45, 0.0, 0.45, 0.9]:
					var lat := share * map._read(p, p.floor_right if share > 0.0 else p.floor_left, s)
					var ground := map.surface_point(p.index, s, lat)
					if not over_box.has_point(ground):
						continue
					map._project(q, ground, map._index_at(q, _nearest(q, ground)))
					var there := map._s
					if there < 0.0 or there > q.length or absf(map._lat) > map._read(q, q.floor_right, there):
						continue
					var over := map.surface_height(q.index, there, map._lat) - ground.y
					if absf(over) < 3.0:
						continue
					pairs["%s/%s" % [p.id, q.id]] = minf(absf(over), pairs.get("%s/%s" % [p.id, q.id], INF))
					for lift: float in [0.72, 2.5, 5.0]:
						if over > 0.0 and lift > over - 2.0:
							continue
						for way: float in [-12.0, 0.0, 12.0]:
							var f := map._heading(p, s) * way
							crossings += 1
							hint.piece = p.index
							hint.s = s
							hint.index = map._index_at(p, s)
							var at := ground + Vector3.UP * lift
							if map.where(at, hint, Vector3(f.x, 0, f.y), got).piece != p.index:
								stolen += 1
							if map.where(at, null, Vector3(f.x, 0, f.y), got).piece == q.index:
								blind += 1
				s += 1.0
	var apart := ""
	for pair: String in pairs:
		apart += "%s %.1f m  " % [pair, pairs[pair]]
	check("places above and below crossings", stolen == 0 and blind == 0, "%d places, %d wrong with a hint and %d without; nearest: %s" % [crossings, stolen, blind, apart])


var _boxes := {}

## Everywhere that is over or under a piece.
func _box(p: TrackData.Piece) -> AABB:
	var key := p.get_instance_id()
	if not _boxes.has(key):
		var box := AABB(p.pos[0], Vector3.ZERO)
		for at in p.pos:
			box = box.expand(at)
		box = box.grow(20.0)
		box.position.y -= 1000.0
		box.size.y += 2000.0
		_boxes[key] = box
	return _boxes[key]


func _nearest(p: TrackData.Piece, at: Vector3) -> float:
	var best := 0
	for i in p.n:
		if Vector2(p.pos[i].x - at.x, p.pos[i].z - at.z).length_squared() < Vector2(p.pos[best].x - at.x, p.pos[best].z - at.z).length_squared():
			best = i
	return best * p.step


## Every way of choosing a way at each split.
func _routes() -> Array:
	var out: Array = [PackedInt32Array()]
	for split: Dictionary in data.splits:
		var more: Array = []
		for route: PackedInt32Array in out:
			for w in (split["ways"] as Array).size():
				var longer := route.duplicate()
				longer.append(w)
				more.append(longer)
		out = more
	return out


func _lap_length() -> float:
	var total := 0.0
	for p in data.pieces:
		total += p.length
	return total


## Enough routes for every way of every split to be taken once.
func _each_way() -> Array:
	var most := 1
	for split: Dictionary in data.splits:
		most = maxi(most, (split["ways"] as Array).size())
	var out: Array = []
	for w in most:
		var route := PackedInt32Array()
		for split: Dictionary in data.splits:
			route.append(w % (split["ways"] as Array).size())
		out.append(route)
	return out


class Walker:
	var st: TrackMap.State
	var piece := 0
	var s := 0.0
	var laps := 0
	var gates := 0
	var events := 0
	var launches := 0
	var landings := 0
	var lowest_step := INF
	var last := -INF


## Moves a pretend racer `metres` along a route in small steps (backward below 0).
func _walk(w: Walker, route: PackedInt32Array, metres: float, side := 0.0, skip := 0.0) -> int:
	var all := 0
	var place := TrackMap.State.new()
	var going := signf(metres)
	var left := absf(metres)
	while left > 0.0 and not w.st.finished:
		if w.st.launch >= 0:
			all |= _note(w, map.advance(w.st, Vector3.ZERO, Vector3.ZERO, 1.0 / 60.0))
			w.piece = w.st.piece
			w.s = w.st.s
			if w.st.launch < 0:
				left -= data.pieces[data.pieces[w.piece].prev[0]].length
			continue
		left -= 0.5
		map.ahead(w.piece, w.s, route, 0.5 * going, place)
		if data.pieces[place.piece].launch >= 0:
			if going < 0.0:
				return all
			place.piece = w.piece
			place.s = data.pieces[w.piece].length - 0.05
		w.piece = place.piece
		w.s = place.s
		var p := data.pieces[w.piece]
		var lat := side * minf(map._read(p, p.floor_right, w.s), map._read(p, p.floor_left, w.s))
		if skip != 0.0:
			lat = skip
		var f := map._heading(p, w.s) * 15.0 * going
		all |= _note(w, map.advance(w.st, map.surface_point(w.piece, w.s, lat, 0.72), Vector3(f.x, 0, f.y), 1.0 / 60.0))
	return all


func _note(w: Walker, did: int) -> int:
	w.events |= did
	if did & TrackMap.LAP:
		w.laps += 1
	if did & TrackMap.GATE:
		w.gates += 1
	if did & TrackMap.LAUNCH:
		w.launches += 1
	if did & TrackMap.LANDED:
		w.landings += 1
	var at := map.progress(w.st)
	if w.last > -INF:
		w.lowest_step = minf(w.lowest_step, at - w.last)
	w.last = at
	return did


func _begin() -> Walker:
	var w := Walker.new()
	w.st = map.start(3)
	w.piece = w.st.piece
	w.s = w.st.s
	return w


func _laps() -> void:
	var bad := ""
	var count := 0
	for route: PackedInt32Array in _routes():
		count += 1
		var w := _begin()
		_walk(w, route, _lap_length() * (data.laps + 1.0))
		if not w.st.finished or w.laps != data.laps or w.launches != w.landings or w.lowest_step < -0.002 or absf(map.progress(w.st) - data.laps) > 0.001 or w.st.missed:
			bad += "%s: finished %s, %d laps, %d launches and %d landings, progress %.3f, biggest drop %.4f; " % [
					str(route), w.st.finished, w.laps, w.launches, w.landings, map.progress(w.st), -w.lowest_step]
	check("three laps on every route", bad == "", "%d routes; %s" % [count, bad])


func _wrong_ways() -> void:
	var route := PackedInt32Array()
	for split in data.splits:
		route.append(0)
	# over the line, back over it, and over it again
	var w := _begin()
	var slip := data.pieces[data.start[data.start.size() - 1]]
	var first := 0.0
	for k in data.start:
		first += data.pieces[k].length
	first -= w.s
	var before := map.progress(w.st)
	_walk(w, route, first + 10.0)
	var on_lap := w.st.lap
	var ahead_of_line := map.progress(w.st)
	_walk(w, route, -18.0)
	var behind := map.progress(w.st)
	var lap_behind := w.st.lap
	var back_on := data.pieces[w.st.piece].id
	_walk(w, route, 18.0)
	check("back and forward over the lap line", before < 0.0 and on_lap == 1 and ahead_of_line > 0.0 and behind < 0.0 and lap_behind == 1
			and w.st.lap == 1 and w.laps == 1 and absf(map.progress(w.st) - ahead_of_line) < 0.01,
			"progress %.3f, %.3f, back on %s %.3f, then %.3f; %s" % [before, ahead_of_line, back_on, behind, map.progress(w.st), slip.id])
	# a whole lap, then back over the line and on again: one lap only
	w = _begin()
	for hop in int(_lap_length() * 2.0):
		_walk(w, route, 1.0)
		if w.laps == 2:
			break
	_walk(w, route, 3.0)
	_walk(w, route, -14.0)
	var low := map.progress(w.st)
	_walk(w, route, 14.0)
	check("a lap counts once", w.laps == 2 and w.st.lap == 2 and low < 1.0 and low > 0.9 and map.progress(w.st) > 1.0, "%d laps, %.3f behind the line, then %.3f" % [w.laps, low, map.progress(w.st)])
	# going round outside the limits misses a gate, and holds progress there
	w = _begin()
	_walk(w, route, first + 2.0)
	var gates_then := w.gates
	var held := 0
	# (on the outside of the bend, where distances don't fold back on themselves)
	var lap_first := data.pieces[data.lap[0]]
	var outside := -24.0 if lap_first.bend[lap_first.n - 3] >= 0.0 else 24.0
	for k in 60:
		held |= _walk(w, route, 2.0, 0.0, outside)
		if held & TrackMap.MISSED:
			break
	var capped := map.progress(w.st)
	var spot := map.safe_place(w.st)
	check("a missed gate holds progress and puts them back", held & TrackMap.MISSED != 0 and w.gates <= gates_then + 1 and capped < 0.2 and not w.st.missed and not w.st.off
			and spot.transform.origin.is_finite(), "events %d, %d gates then %d, off %s; progress held at %.3f; put back on %s at %.1f m" % [held, gates_then, w.gates, w.st.off, capped, data.pieces[w.st.piece].id, w.st.s])
	# both sides of every wedge, and changing your mind before it
	var wedges := ""
	for apron in data.aprons:
		if apron.slip or not apron.at_start:
			continue
		for pair: Array in [[apron.a, apron.decide.x, apron.side], [apron.b, apron.decide.y, -apron.side]]:
			var p := data.pieces[pair[0]]
			var st := map.start(0)
			st.piece = p.prev[0]
			st.s = data.pieces[st.piece].length - 0.5
			st.index = data.pieces[st.piece].n - 2
			var chose := -1.0
			var s := 0.25
			while s < float(pair[1]) + 6.0:
				var lat := map._read(p, p.floor_right if int(pair[2]) > 0 else p.floor_left, s) * float(pair[2]) * 0.9
				var did := map.advance(st, map.surface_point(p.index, s, lat, 0.72), Vector3.ZERO, 1.0 / 60.0)
				if did & TrackMap.SPLIT:
					chose = s
				if st.piece != p.index or ((st.split >= 0) != (s < float(pair[1]))):
					wedges += "%s at %.1f m: on %s, split %d; " % [p.id, s, data.pieces[st.piece].id, st.split]
					break
				s += 0.5
			if chose < 0.0 or st.route[p.split] != p.way:
				wedges += "%s never chosen; " % p.id
		# across the shared floor from one to the other
		var a := data.pieces[apron.a]
		var st := map.start(0)
		st.piece = a.index
		st.s = minf(apron.nose.x, apron.decide.x) * 0.6
		st.index = map._index_at(a, st.s)
		var at := map.surface_point(a.index, st.s, 0.0, 0.72)
		var b := data.pieces[apron.b]
		map._project(b, at, map._index_at(b, st.s))
		var to := map.surface_point(b.index, map._s, 0.0, 0.72)
		for k in 21:
			map.advance(st, at.lerp(to, k / 20.0), Vector3.ZERO, 1.0 / 60.0)
		if st.piece != b.index:
			wedges += "crossing from %s ended on %s; " % [a.id, data.pieces[st.piece].id]
	check("both sides of each wedge", wedges == "", wedges)


func _resets() -> void:
	var bad := ""
	var count := 0
	var hops := int(_lap_length() / 3.0)
	for route: PackedInt32Array in _routes():
		var w := _begin()
		for hop in hops:
			_walk(w, route, 7.0)
			if w.st.lap > 1 or w.st.finished:
				break
			for further: bool in [false, true]:
				count += 1
				var st := TrackMap.State.new().copy(w.st)
				var was := map.progress(st)
				var gate := st.gate
				var place := map.safe_place(st, further)
				var p := data.pieces[st.piece]
				var here := place.transform.origin
				var got := map.where(here)
				if st.lap != w.st.lap or st.gate != gate or map.progress(st) > was + 0.002 or p.launch >= 0 or got.off or not map._clear(p, st.s, st.lat):
					bad += "%s %s %.1f m -> %s %.1f, side %.1f (%.3f to %.3f, clear %s); " % ["far" if further else "near", data.pieces[w.st.piece].id, w.st.s, p.id, st.s, st.lat, was, map.progress(st), map._clear(p, st.s, st.lat)]
	check("put-back places", bad == "", "%d; %s" % [count, bad.left(400)])


func _flights() -> void:
	var f := Launch.Flight.new()
	for L in data.launches:
		var bad := ""
		var close := {}
		for k in 8:
			var side := clampf((k - 3.5) * 1.6, -Launch.KEEP_SIDE, Launch.KEEP_SIDE)
			for more: float in [-2.0, 0.0, 2.0]:
				var at_side := clampf(side + more, -Launch.MOST_SIDE, Launch.MOST_SIDE)
				map.flight(k * 0 + data.pieces[L.piece].launch, at_side, 0.0, f)
				var from := f.position
				var round_it := SphereShape3D.new()
				round_it.radius = 1.5
				var near := PhysicsShapeQueryParameters3D.new()
				near.shape = round_it
				near.collision_mask = 1 | 4
				for step in range(1, 61):
					var seconds: float = L.time * step / 60.0
					if seconds > 0.6 and seconds < L.time - 0.35:
						map.flight(data.pieces[L.piece].launch, at_side, seconds, f)
						near.transform = Transform3D(Basis.IDENTITY, f.position)
						for found: Dictionary in space.intersect_shape(near, 2):
							close[(found["collider"] as Node).name] = "%.1f m aside, %.1f s in" % [at_side, seconds]
				for step in range(1, 61):
					map.flight(data.pieces[L.piece].launch, at_side, L.time * step / 60.0, f)
					var query := PhysicsRayQueryParameters3D.create(from, f.position, 1 | 4)
					var hit := space.intersect_ray(query)
					if not hit.is_empty():
						bad = "side %.1f hits %s %.1f s in, at %s" % [at_side, hit["collider"].name, L.time * step / 60.0, hit["position"]]
					from = f.position
				if absf(f.position.y - map.surface_height(L.onto, 0.0, at_side) - Launch.BODY) > 0.02 or not f.landed or absf(f.velocity.length() - L.land_speed) > 0.01:
					bad += " lands %.3f m off the ground at %.1f m/s;" % [f.position.y - map.surface_height(L.onto, 0.0, at_side) - Launch.BODY, f.velocity.length()]
		check("flight %s" % data.pieces[L.piece].id, bad == "" and close.is_empty(), "%.2f s, %.0f m; within 1.5 m: %s; %s" % [L.time, L.distance, close, bad])


func _looking_ahead() -> void:
	var bad := ""
	var out := TrackMap.State.new()
	var back := TrackMap.State.new()
	for route: PackedInt32Array in _routes():
		for k in data.lap:
			var p := data.pieces[k]
			if p.split >= 0:
				continue
			for metres: float in [5.0, 60.0, 250.0]:
				map.ahead(k, p.length * 0.4, route, metres, out)
				map.ahead(out.piece, out.s, route, -metres, back)
				if back.piece != k or absf(back.s - p.length * 0.4) > 0.01:
					bad = "%s + %.0f and back gave %s %.1f" % [p.id, metres, data.pieces[back.piece].id, back.s]
				var a := TrackMap.State.new()
				a.piece = k
				a.s = p.length * 0.4
				if metres < 70.0 and (absf(map.gap(a, out) - metres) > 0.01 or absf(map.gap(out, a) + metres) > 0.01):
					bad = "gap from %s by %.0f gave %.1f and %.1f" % [p.id, metres, map.gap(a, out), map.gap(out, a)]
	check("ahead and back, and gaps", bad == "", bad)
	var st := map.start(0)
	st.piece = data.lap[0]
	st.s = 0.0
	var split := map.next_split(st, _lap_length())
	var launch := map.next_launch(st, _lap_length())
	check("next split and launch", (split.x >= 0.0) == (data.splits.size() > 0) and (launch.x >= 0.0) == (data.launches.size() > 0), "split %s, launch %s" % [split, launch])


func _timing() -> void:
	var racers: Array[TrackMap.State] = []
	var spots: Array[PackedVector3Array] = []
	var place := TrackMap.State.new()
	for k in 8:
		var st := map.start(k)
		st.piece = data.lap[0]
		st.s = 1.0 + k
		st.lat = (k - 3.5) * 1.6
		racers.append(st)
		var line := PackedVector3Array()
		var at := TrackMap.State.new()
		at.piece = st.piece
		at.s = st.s
		for step in 600:
			map.ahead(at.piece, at.s, PackedInt32Array(), 0.35, at)
			if data.pieces[at.piece].launch >= 0:
				break
			line.append(map.surface_point(at.piece, at.s, clampf(st.lat, -3.0, 3.0), 0.72))
		spots.append(line)
	var steps := spots[0].size()
	for k in 8:
		steps = mini(steps, spots[k].size())
	var frame := TrackMap.Frame.new()
	var total := 0
	var slowest := 0
	for step in steps:
		var began := Time.get_ticks_usec()
		for k in 8:
			if racers[k].launch < 0:
				map.advance(racers[k], spots[k][step], Vector3.FORWARD, 1.0 / 60.0)
		var took := Time.get_ticks_usec() - began
		total += took
		slowest = maxi(slowest, took)
	var began := Time.get_ticks_usec()
	for step in 1000:
		map.frame(racers[0].safe_piece, 5.0, frame)
		map.normal(racers[0].safe_piece, 5.0, 1.0)
		map.progress(racers[0])
		map.ahead(racers[0].safe_piece, 5.0, racers[0].route, 20.0, place)
		map.surface_point(place.piece, place.s, 1.0)
	var rest := (Time.get_ticks_usec() - began) / 1000.0
	print("TIME  %s: advance() for 8 racers %.0f us a step on average, %d at most (%d steps); frame, normal, progress, ahead and surface_point together %.0f us a racer" % [
			now_testing, float(total) / steps, slowest, steps, rest])
	check("advance() is quick enough", float(total) / steps < 1500.0)


# ---------------------------------------------------------------- the surface

func _ray(at: Vector3, up := 1.2, down := 2.5) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * up, at - Vector3.UP * down, 1))


func _rays() -> void:
	# the whole floor, against what the map says
	var worst := 0.0
	var worst_at := ""
	var gaps := 0
	var gap_at := ""
	var count := 0
	var by_piece := {}
	for p: TrackData.Piece in _track_pieces():
		var s := 0.03
		while s < p.length:
			var left := map._read(p, p.floor_left, s) + map._read(p, p.soft_left, s)
			var right := map._read(p, p.floor_right, s) + map._read(p, p.soft_right, s)
			for k in 24:
				var lat := lerpf(-left + 0.02, right - 0.02, (k + 0.37 * fmod(s, 1.0)) / 23.5)
				if lat > right - 0.02 or _near_tip(p, s, lat) or _near_block(p, s, lat) or _near_step(p, s, lat):
					continue
				count += 1
				var want := map.surface_point(p.index, s, lat)
				var hit := _ray(want)
				if hit.is_empty():
					gaps += 1
					gap_at += "%s %.1f m, side %.1f; " % [p.id, s, lat] if gap_at.length() < 200 else ""
					continue
				var off := absf((hit["position"] as Vector3).y - want.y)
				if off > float((by_piece.get(p.id, [0.0]) as Array)[0]):
					by_piece[p.id] = [off, s, lat, (hit["collider"] as Node).name]
				if off > worst:
					worst = off
					worst_at = "%s %.1f m, side %.1f" % [p.id, s, lat]
			s += 0.47
	check("no holes in the floor", gaps == 0, "%d rays, %d missed: %s" % [count, gaps, gap_at])
	var rough := ""
	for id: String in by_piece:
		if float(by_piece[id][0]) > 0.03:
			rough += "%s %.2f (%.1f m, side %.1f, %s)  " % [id, by_piece[id][0], by_piece[id][1], by_piece[id][2], by_piece[id][3]]
	check("the collision matches the map", worst <= 0.03, "worst %.3f m at %s; over 0.03: %s" % [worst, worst_at, rough])
	_joins()
	_kinks()


func _near_step(p: TrackData.Piece, s: float, lat: float) -> bool:
	for box in p.steps:
		for edge: float in [box[0], box[1]]:
			if absf(s - edge) < 0.08:
				return true
		if s > box[0] and s < box[1] and (absf(lat - box[2]) < 0.08 or absf(lat - box[3]) < 0.08):
			return true
	return false


## On the edge of the floor in the first metre past a wedge's tip, where the two ways' lips
## start from one point (a fence stands there, so nobody gets to it).
func _near_tip(p: TrackData.Piece, s: float, lat: float) -> bool:
	for share in p.shares:
		var past := (s if share.at_start else p.length - s) - share.reach
		var edge := map._read(p, p.floor_right if share.side > 0 else p.floor_left, s)
		if not share.apron.whole and past > -0.3 and past < 1.0 and lat * share.side > edge - 0.3:
			return true
	return false


func _near_block(p: TrackData.Piece, s: float, lat: float) -> bool:
	var at := map.surface_point(p.index, s, lat)
	for b in data.blocks:
		var middle := map.surface_point(b.piece, b.s, b.lat)
		if Vector2(at.x - middle.x, at.z - middle.z).length() < b.radius + 0.3:
			return true
	return false


## Along the track over every join, and across every shared floor, every 5 cm: the biggest
## sudden change of height (how far a point is off the line through the two beside it).
func _joins() -> void:
	var worst := 0.0
	var worst_at := ""
	var holes := 0
	var hole_at := ""
	var joins := 0
	for p: TrackData.Piece in _track_pieces():
		for k in p.next:
			var q := data.pieces[k]
			if q.launch >= 0 or q.from != p.to:
				continue
			joins += 1
			for j in 25:
				var share := -0.963 + 1.94 * j / 24.0
				var lat := share * minf(map._read(q, q.floor_right, 0.0), map._read(q, q.floor_left, 0.0))
				var line := PackedVector3Array()
				for step in range(-20, 21):
					var off := step * 0.05 + 0.012
					line.append(map.surface_point(q.index, off, lat) if off >= 0.0 else map.surface_point(p.index, p.length + off, lat + q.from_offset - p.to_offset))
				var got := _bumps(line)
				if got.x > worst:
					worst = got.x
					worst_at = "%s to %s, side %.1f" % [p.id, q.id, lat]
				if got.y > 0.0:
					holes += int(got.y)
					hole_at = "%s to %s, side %.1f" % [p.id, q.id, lat]
	check("nothing sticks up at a join", worst < 0.03 and holes == 0, "%d joins; worst %.3f m at %s; %d holes %s" % [joins, worst, worst_at, holes, hole_at])
	worst = 0.0
	holes = 0
	hole_at = ""
	worst_at = ""
	for apron in data.aprons:
		var a := data.pieces[apron.a]
		var b := data.pieces[apron.b]
		var s := 0.3
		while s < apron.nose.x - 0.3:
			var on := s if apron.at_start else a.length - s
			# level lines from well inside one to well inside the other
			var line := PackedVector3Array()
			var from := -map._read(a, a.floor_left, on) + 0.4 if apron.slip else 0.0
			var to := map._read(a, a.floor_right, on) - 0.4
			if not apron.slip:
				to = float(apron.side) * (map._half(a, on, apron.side) + 3.0)
			var steps := int(absf(to - from) / 0.05)
			for k in steps + 1:
				var lat := lerpf(from, to, float(k) / steps)
				var spot := map.surface_point(a.index, on, lat)
				if _near_block(a, on, lat):
					break
				line.append(spot)
			if line.size() > 3:
				var got := _bumps(line)
				if got.x > worst:
					worst = got.x
					worst_at = "%s and %s, %.1f m along" % [a.id, b.id, on]
				if got.y > 0.0:
					holes += int(got.y)
					hole_at = "%s and %s, %.1f m along" % [a.id, b.id, on]
			s += 0.7
	# and along the slip road itself, over where it runs onto the loop
	for apron in data.aprons:
		if apron.slip:
			var p := data.pieces[apron.b]
			for j in 15:
				var line := PackedVector3Array()
				var s := 0.3
				while s < p.length - 0.05:
					var share := -0.95 + 1.9 * j / 14.0
					line.append(map.surface_point(p.index, s, share * map._read(p, p.floor_right, s)))
					s += 0.05
				var got := _bumps(line)
				if got.x > worst:
					worst = got.x
					worst_at = "along %s" % p.id
				if got.y > 0.0:
					holes += int(got.y)
					hole_at = "along %s" % p.id
	check("shared floors are one smooth floor", worst < 0.03 and holes == 0, "%d of them; worst %.3f m at %s; %d holes %s" % [data.aprons.size(), worst, worst_at, holes, hole_at])


## How sharply the ground turns along the way racers go, on every piece and over every join
## (but for steps): the angle between one half metre and the next, and how much more that
## is than the map says its curve is there (which is what flat triangles add).
func _kinks() -> void:
	var worst := {"added by flat triangles": [0.0, ""], "in the middle": [0.0, ""], "near the sides": [0.0, ""]}
	for p: TrackData.Piece in _track_pieces():
		for k in p.next:
			var q := data.pieces[k]
			var joined := q.launch < 0 and q.from == p.to
			for share: float in [-0.95, -0.75, -0.5, -0.25, 0.0, 0.25, 0.5, 0.75, 0.95]:
				var widest := 0.0
				for i in p.n:
					widest = maxf(widest, p.floor_right[i] if share > 0.0 else p.floor_left[i])
				var fixed := share * widest
				var last := p.length + (2.0 if joined else 0.0)
				var heights: Array[float] = []
				var spots: Array[Vector3] = []
				var s := 1.0
				while s < last:
					var lat := fixed
					var at: Vector3
					var on := p
					if s <= p.length:
						at = map.surface_point(p.index, s, lat)
					else:
						lat += p.to_offset - q.from_offset
						at = map.surface_point(q.index, s - p.length, lat)
						on = q
					var hit := _ray(at)
					heights.append(NAN if hit.is_empty() or lat > map._read(on, on.floor_right, s if on == p else 0.0) - 0.4 or -lat > map._read(on, on.floor_left, s if on == p else 0.0) - 0.4 or _near_block(p, minf(s, p.length), lat) else (hit["position"] as Vector3).y)
					spots.append(at)
					s += 0.5
				for j in range(1, heights.size() - 1):
					var here := 1.0 + j * 0.5
					if is_nan(heights[j - 1] + heights[j] + heights[j + 1]) or _stepped(p, here) or _near_tip(p, minf(here, p.length), fixed):
						continue
					var a := atan2(heights[j] - heights[j - 1], Vector2(spots[j].x - spots[j - 1].x, spots[j].z - spots[j - 1].z).length())
					var b := atan2(heights[j + 1] - heights[j], Vector2(spots[j + 1].x - spots[j].x, spots[j + 1].z - spots[j].z).length())
					var c := atan2(spots[j].y - spots[j - 1].y, Vector2(spots[j].x - spots[j - 1].x, spots[j].z - spots[j - 1].z).length())
					var d := atan2(spots[j + 1].y - spots[j].y, Vector2(spots[j + 1].x - spots[j].x, spots[j + 1].z - spots[j].z).length())
					var kind := "near the sides" if absf(fixed) > 0.65 * map._read(p, p.floor_right if fixed > 0.0 else p.floor_left, minf(here, p.length)) else "in the middle"
					var at := "%s to %s, %.1f of %.1f m, side %.1f" % [p.id, q.id, here, p.length, fixed]
					var turn := absf(rad_to_deg(b - a))
					var added := absf(rad_to_deg((b - a) - (d - c)))
					if added > float(worst["added by flat triangles"][0]):
						worst["added by flat triangles"] = [added, at]
					if turn > float(worst[kind][0]) and (p.wave_count == 0 or here > p.length - 0.6):
						worst[kind] = [turn, at]
	check("flat triangles don't add bumps", float(worst["added by flat triangles"][0]) < 2.0, "at most %.1f degrees in half a metre, %s" % worst["added by flat triangles"])
	# how sharply the layout itself curves: for whoever designs it, not a pass or fail
	for kind: String in ["in the middle", "near the sides"]:
		print("NOTE  %s: the layout's own sharpest curve %s is %.1f degrees in half a metre, %s" % ([now_testing, kind] + worst[kind]))
	# a corner right at a join is different: there the slope itself jumps
	var jump := 0.0
	var jump_at := ""
	var aside := 0.0
	var aside_at := ""
	for p: TrackData.Piece in _track_pieces():
		for k in p.next:
			var q := data.pieces[k]
			if q.launch >= 0 or q.from != p.to or absf(q.grade[0] - p.grade[p.n - 1]) > 0.02:
				continue
			for share: float in [-0.8, -0.4, 0.0, 0.4, 0.8]:
				var lat := share * map._read(q, q.floor_right if share > 0.0 else q.floor_left, 0.0)
				var other := lat + q.from_offset - p.to_offset
				var a := map.surface_point(p.index, p.length - 0.06, other) - map.surface_point(p.index, p.length - 0.01, other)
				var b := map.surface_point(q.index, 0.01, lat) - map.surface_point(q.index, 0.06, lat)
				var turn := absf(rad_to_deg(atan2(a.y, Vector2(a.x, a.z).length()) - atan2(b.y, Vector2(b.x, b.z).length())))
				if share != 0.0 or p.to_offset != q.from_offset:
					# (to the side it does where a bend starts all at once, as its inside is steeper)
					if turn > aside:
						aside = turn
						aside_at = "%s to %s, side %.1f, where the bend goes from %.3f to %.3f" % [p.id, q.id, lat, p.bend[p.n - 1], q.bend[0]]
				elif p.to_offset == q.from_offset and turn > jump:
					jump = turn
					jump_at = "%s to %s, side %.1f" % [p.id, q.id, lat]
	print("NOTE  %s: the biggest jump in slope at a join, away from the middle, is %.1f degrees, %s" % [now_testing, aside, aside_at])
	check("the slope doesn't jump at a join, down the middle", jump < 1.5, "at most %.2f degrees, %s" % [jump, jump_at])


func _stepped(p: TrackData.Piece, s: float) -> bool:
	for box in p.steps:
		if s > box[0] - 1.0 and s < box[1] + 1.0:
			return true
	return false


func _bumps(line: PackedVector3Array) -> Vector2:
	var worst := 0.0
	var holes := 0
	var heights := PackedFloat32Array()
	for at in line:
		var hit := _ray(at)
		if hit.is_empty():
			holes += 1
			heights.append(NAN)
		else:
			heights.append((hit["position"] as Vector3).y)
	for k in range(1, heights.size() - 1):
		var off := absf(heights[k] - (heights[k - 1] + heights[k + 1]) * 0.5)
		if not is_nan(off):
			worst = maxf(worst, off)
	return Vector2(worst, holes)


## Every triangle drawn has to face the way its normals do.
func _winding() -> void:
	var wrong := 0
	var where_wrong := ""
	var biggest_wrong := 0.0
	var count := 0
	for node: MeshInstance3D in track.find_children("*", "MeshInstance3D", false, false):
		if not node.is_in_group(&"track_drawn"):
			continue
		var arrays := node.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for k in range(0, points.size(), 3):
			var face := (points[k + 2] - points[k]).cross(points[k + 1] - points[k])
			if face.length() > 0.0005:
				count += 1
				if face.dot(normals[k]) < 0.0:
					wrong += 1
					biggest_wrong = maxf(biggest_wrong, face.length() * 0.5)
					var at := map.where(points[k])
					where_wrong = "%s %.1f m, side %.1f, %.4f m2" % [data.pieces[at.piece].id, at.s, at.lat, face.length() * 0.5]
	check("no inside-out faces", wrong == 0, "%d of %d, the biggest %.4f m2; %s" % [wrong, count, biggest_wrong, where_wrong])


## Every way and flight: each point on the minimap's line, inside its box, and the line whole
## except for its gaps.
func _minimap() -> void:
	var furthest := 0.0
	var out := 0
	var st := map.start(0)
	var box := Rect2(0, 0, float(data.mini["width"]), float(data.mini["height"]))
	var loose := ""
	for p in data.pieces:
		for k in 21:
			st.piece = p.index
			st.s = p.length * k / 20.0
			var at := map.mini_point(st)
			if not box.has_point(at) and p.launch < 0:
				out += 1
			var near := INF
			for i in p.n - 1:
				near = minf(near, at.distance_to(Geometry2D.get_closest_point_to_segment(at, p.mini[i], p.mini[i + 1])))
			if p.lap:
				furthest = maxf(furthest, near)
		for k in p.next:
			if p.lap and p.mini[p.n - 1].distance_to(data.pieces[k].mini[0]) > 1.0:
				loose += "%s to %s %.1f; " % [p.id, data.pieces[k].id, p.mini[p.n - 1].distance_to(data.pieces[k].mini[0])]
	check("the minimap", furthest < 0.05 and out == 0 and loose == "", "%d x %d, %d lines, %d gaps, %d launches; at most %.3f px off the line; %d outside; not joined: %s" % [
			box.size.x, box.size.y, track.mini_lines().size(), data.mini["gaps"].size(), data.mini["launches"].size(), furthest, out, loose])


## Bubbles, boost pads, the line to aim for, and where each section starts.
func _objects() -> void:
	var bad := ""
	var steepest := 0.0
	for p: TrackData.Piece in _track_pieces():
		for i in p.n:
			if _near_block(p, i * p.step, p.best[i]):
				bad += "%s %.0f m, side %.1f; " % [p.id, i * p.step, p.best[i]]
			if i > 0:
				steepest = maxf(steepest, absf(p.best[i] - p.best[i - 1]) / p.step)
	check("best_line keeps clear, without jumps", bad == "" and steepest < 1.5, "at most %.2f m aside a metre; %s" % [steepest, bad.left(300)])
	bad = ""
	for group: Array in [track.bubbles, track.pads]:
		for k in group.size():
			var one: Dictionary = group[k]
			var p := data.pieces[one["piece"]]
			if one["id"] != k or _near_block(p, one["s"], one["lat"]) or absf(map.step_height(p, one["s"], one["lat"])) > 0.01 or map.is_off(one["piece"], one["s"], one["lat"], 0.5):
				bad += "%s %.0f m, side %.1f; " % [p.id, one["s"], one["lat"]]
			if one.has("order") and (one["order"] as Array).is_empty() == (one["set"] == ""):
				bad += "an order for %s; " % one["set"]
	var again := TrackMap.new(data)
	var same := str(track.TrackObjects.bubbles(again)) == str(track.bubbles)
	check("bubbles and boost pads", bad == "" and same, "%d bubbles, %d pads, the same twice: %s; not clear: %s" % [track.bubbles.size(), track.pads.size(), same, bad])
	if track.sections().is_empty():
		return
	bad = ""
	for section: Dictionary in track.sections():
		var at: Transform3D = section["transform"]
		var p := data.pieces[section["piece"]]
		var hit := _ray(at.origin, 0.2, 2.0)
		var got := map.where(at.origin)
		var f := map._heading(p, section["s"])
		if hit.is_empty() or absf((at.origin.y - (hit["position"] as Vector3).y) - Launch.BODY) > 0.05 or got.piece != p.index or got.off \
				or Vector2(-at.basis.z.x, -at.basis.z.z).normalized().dot(f) < 0.999 or not map._clear(p, section["s"], section["lat"]):
			bad += "%d %s on %s; " % [section["number"], section["name"], p.id]
	var kinds := ""
	for kind: String in ["centre", "best", "gates", "edges", "flights"]:
		kinds += "%d %s  " % [track.lines(kind).size(), kind]
	check("where each section starts", bad == "", "%d; lines: %s; wrong: %s" % [track.sections().size(), kinds, bad])


# ---------------------------------------------------------------- rolling

class Ball extends RigidBody3D:
	var st: TrackMap.State
	var route := PackedInt32Array()
	var want := 15.0
	var lane := 0.0
	var launches := 0
	var laps := 0
	var trouble := ""
	var stuck := 0
	var off := 0
	## The last few sudden stops: where, how much speed went, and what it was touching.
	var hits: Array[String] = []
	var was := 0.0
	var aim := TrackMap.State.new()
	var flying := Launch.Flight.new()


func _ball(slot: int, route: PackedInt32Array, speed: float, lane: float) -> Ball:
	var ball := Ball.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.45
	var collider := CollisionShape3D.new()
	collider.shape = shape
	ball.add_child(collider)
	var slippy := PhysicsMaterial.new()
	slippy.friction = 0.0
	ball.physics_material_override = slippy
	ball.gravity_scale = 19.0 / float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	ball.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	ball.linear_damp = 0.0
	ball.continuous_cd = true
	ball.can_sleep = false
	ball.contact_monitor = true
	ball.max_contacts_reported = 4
	ball.collision_layer = 2
	ball.collision_mask = 1 | 4
	ball.st = map.start(slot)
	ball.route = route
	ball.want = speed
	ball.lane = lane
	track.add_child(ball)
	ball.global_position = map.grid_place(slot).origin
	return ball


## One step of a ball: told its speed, it steers for a point ahead.
func _drive(ball: Ball) -> int:
	var st := ball.st
	if st.launch >= 0:
		var number := st.launch
		var done := map.advance(st, ball.global_position, ball.linear_velocity, 1.0 / 60.0)
		map.flight(number, ball.st.side, st.flight_time if st.launch >= 0 else 99.0, ball.flying)
		ball.global_position = ball.flying.position - Vector3.UP * (Launch.BODY - 0.5)
		ball.linear_velocity = ball.flying.velocity
		if done & TrackMap.LANDED:
			ball.launches += 1
		return done
	var did := map.advance(st, ball.global_position, ball.linear_velocity, 1.0 / 60.0)
	if did & TrackMap.LAP:
		ball.laps += 1
	if st.launch >= 0:
		return did
	var lost := ball.was - ball.linear_velocity.length()
	if lost > 4.0:
		var touching := ""
		for body in ball.get_colliding_bodies():
			touching += " " + str(body.name)
		ball.hits.append("lost %.0f m/s at %s %.1f m, side %.1f, height %.1f, on%s" % [lost, data.pieces[st.piece].id, st.s, st.lat, st.height, touching])
		if ball.hits.size() > 4:
			ball.hits.pop_front()
	ball.off = ball.off + 1 if st.off else 0
	ball.stuck = ball.stuck + 1 if ball.linear_velocity.length() < 0.8 else 0
	if (ball.off > 30 or ball.stuck > 120 or st.missed) and ball.trouble == "":
		ball.trouble = "%s on %s at %.1f m, side %.1f, height %.1f" % ["off" if ball.off > 30 else "stuck" if ball.stuck > 120 else "missed a gate", data.pieces[st.piece].id, st.s, st.lat, st.height]
		var against := ""
		for body in ball.get_colliding_bodies():
			against += " " + str(body.name)
		ball.trouble += ", touching%s (before that: %s)" % [against, "; ".join(ball.hits)]
	var want: float = ball.want if ball.want > 0.0 else float(_fastest().get(st.piece, 12.0))
	# (not so far ahead near things in the way, or it cuts the corner into them)
	var look := 2.0 + want * 0.35
	for b in data.pieces[st.piece].blocks:
		if b.s > st.s - 3.0 and b.s < st.s + look + 3.0:
			look = minf(look, 2.5 + want * 0.1)
	map.ahead(st.piece, st.s, ball.route, look, ball.aim)
	var target := map.surface_point(ball.aim.piece, ball.aim.s, 0.0)
	if data.pieces[ball.aim.piece].launch < 0:
		var p := data.pieces[ball.aim.piece]
		var lane := ball.lane * minf(map._half(p, ball.aim.s, 1), map._half(p, ball.aim.s, -1))
		if not p.blocks.is_empty():
			lane = map.best_line(p.index, ball.aim.s)
		target = map.surface_point(p.index, ball.aim.s, lane)
	else:
		target = ball.global_position + Vector3(map._heading(data.pieces[st.piece], st.s).x, 0, map._heading(data.pieces[st.piece], st.s).y)
	if st.height < 1.3:
		var up := map.normal(st.piece, st.s, st.lat)
		var to := (target - ball.global_position).slide(up).normalized()
		# (no racer turns further than this from the way the track goes. Its lane is a share of
		# the width, so at a rejoin the next piece's can be far off to one side)
		var course := map._heading(data.pieces[st.piece], st.s)
		var straight := Vector3(course.x, 0.0, course.y).slide(up).normalized()
		var bend := straight.signed_angle_to(to, up)
		to = straight.rotated(up, clampf(bend, -MOST_TURN, MOST_TURN))
		var v := ball.linear_velocity
		var speed := move_toward(v.dot(to), want, 0.5)
		# (jumps the step, as a racer on foot would)
		var step := map.next_step_up(st, 1.0)
		ball.linear_velocity = to * speed + up * v.dot(up)
		if step >= 0.0:
			ball.linear_velocity.y = 6.0
	# (what it was told to do isn't a stop)
	ball.was = ball.linear_velocity.length()
	return did


## How far a test body may turn from the way the track goes (30 degrees).
const MOST_TURN := 0.52
## Drag on a tucked slide, as in penguin.gd (drag x tuck_drag).
const DRAG := 0.0048 * 0.66

var _speeds := {}

## The fastest a tucked slide can be at the end of each piece, going round until it settles:
## gravity, friction and drag as in the planner's numbers, and `damp` (penguin.gd's air
## slowdown, 0 for the fastest anyone could be).
func _fastest(damp := 0.0) -> Dictionary:
	var key := "%s %.2f" % [now_testing, damp]
	if _speeds.has(key):
		return _speeds[key]
	var leaving := {}
	for again in 4:
		for k in data.pieces.size():
			var p := data.pieces[k]
			if p.launch >= 0:
				leaving[k] = data.launches[p.launch].land_speed
				continue
			var v := 0.0
			for b in p.prev:
				v = maxf(v, float(leaving.get(b, 0.0)))
			for i in p.n - 1:
				var slope := atan(-p.grade[i])
				var friction := float(data.surfaces[map.surface_name(k, i * p.step)]["friction"])
				var a := 19.0 * (sin(slope) - friction * cos(slope)) - DRAG * v * v - damp * v
				v = sqrt(maxf(1.0, v * v + 2.0 * a * p.step))
			leaving[k] = minf(v, 52.0)
	var at := {}
	for k: int in leaving:
		if data.pieces[k].launch < 0:
			at[k] = maxf(8.0, leaving[k])
	_speeds[key] = at
	return at


func _roll_all() -> void:
	var lines := ""
	# (0: as fast as anyone could be there with no damping, see _fastest)
	for speed: float in [8.0, 24.0, 0.0]:
		var balls: Array[Ball] = []
		var slot := 0
		for route: PackedInt32Array in _each_way():
			for lane: float in [-0.5, 0.0, 0.5]:
				balls.append(_ball(slot % 8, route, speed, lane))
				slot += 1
		var limit := int(60.0 * (data.bounds.size.length() * 12.0 / maxf(speed, 12.0) + 60.0))
		for frame in limit:
			await physics_frame
			var going := false
			for ball in balls:
				if ball.laps < 2 and ball.trouble == "":
					_drive(ball)
					going = true
				elif not ball.freeze:
					ball.freeze = true
			if not going:
				break
		var bad := ""
		for ball in balls:
			if ball.trouble != "" or ball.laps < 2:
				bad += "route %s lane %.1f: %s; " % [str(ball.route), ball.lane, ball.trouble if ball.trouble != "" else "only %d laps, on %s" % [ball.laps, data.pieces[ball.st.piece].id]]
			ball.queue_free()
		check("%d bodies once round at %s" % [balls.size(), "%.0f m/s" % speed if speed > 0.0 else "each piece's fastest with no damping (up to %.0f m/s)" % _fastest().values().max()], bad == "", bad)
		lines += bad
	await _land_eight()
	await _gate()
	await _wedges()
	await _over_hills()
	if now_testing == "small":
		await _slopes()


func _land_eight() -> void:
	for L in data.launches:
		var balls: Array[Ball] = []
		var route := PackedInt32Array()
		for split in data.splits:
			route.append(0)
		var before := data.pieces[L.before]
		for k in 8:
			var ball := _ball(k, route, 16.0, 0.0)
			ball.collision_mask = 1 | 4 | 2
			ball.st.piece = before.index
			ball.st.s = before.length - 0.2
			ball.st.index = before.n - 2
			ball.st.lap = 1
			ball.st.gate = map.joint_gates[before.from]
			ball.global_position = map.surface_point(before.index, before.length - 0.2, (k - 3.5) * 1.6, 0.5)
			ball.lane = (k - 3.5) / 6.0
			balls.append(ball)
		var landed := 0
		var again := 0
		var worst := 0.0
		for frame in int((L.time + 1.2) * 60.0):
			await physics_frame
			for ball in balls:
				var did := _drive(ball)
				if did & TrackMap.LANDED:
					landed += 1
				if did & TrackMap.LAUNCH and ball.launches > 0:
					again += 1
				if ball.launches > 0:
					worst = maxf(worst, absf(ball.st.lat))
		var bad := ""
		for ball in balls:
			if ball.st.piece != L.onto and not data.pieces[L.onto].next.has(ball.st.piece) or ball.st.off:
				bad += "one on %s, side %.1f, height %.1f; " % [data.pieces[ball.st.piece].id, ball.st.lat, ball.st.height]
			ball.queue_free()
		check("eight land side by side from %s" % data.pieces[L.piece].id, landed == 8 and again == 0 and bad == "", "%d landed, %d set off again, up to %.1f m to the side; %s" % [landed, again, worst, bad])


## Every split's and rejoin's wedge, hard: bodies side by side across the whole width, at four
## speeds, for each way. At a split they start anywhere on the piece before, so some have to
## cross in front of the tip. At a rejoin they start 25 m before it, some right along the edge.
func _wedges() -> void:
	var count := 0
	var bad := ""
	var failures := 0
	for apron in data.aprons:
		if apron.slip:
			continue
		for k: int in [apron.a, apron.b]:
			var p := data.pieces[k]
			var reach := apron.nose.x if k == apron.a else apron.nose.y
			var from := p
			var s := p.length - reach - 25.0
			if apron.at_start:
				from = data.pieces[p.prev[0]]
				s = from.length - 12.0
			s = clampf(s, 0.5, from.length - 0.5)
			var route := PackedInt32Array()
			for n in data.splits.size():
				route.append(p.way if n == p.split else data.usual[n])
			for speed: float in [8.0, 16.0, 26.0, float(_fastest().get(from.index, 26.0))]:
				var balls: Array[Ball] = []
				for j in 9:
					var share := -0.92 + 0.23 * j
					var ball := _ball(0, route, speed, share * 0.7)
					ball.st.piece = from.index
					ball.st.s = s
					ball.st.index = map._index_at(from, s)
					ball.st.lap = 1
					ball.st.gate = map.joint_gates[from.from]
					var lat := share * map._read(from, from.floor_right if share > 0.0 else from.floor_left, s)
					ball.global_position = map.surface_point(from.index, s, lat, 0.5)
					ball.linear_velocity = map.frame(from.index, s, TrackMap.Frame.new()).forward * speed
					balls.append(ball)
				var metres := (40.0 + reach) if apron.at_start else (45.0 + reach)
				for frame in int(60.0 * (metres / speed + 3.0)):
					await physics_frame
					for ball in balls:
						if ball.trouble == "":
							_drive(ball)
				for ball in balls:
					count += 1
					# (a missed gate here only means it began past one)
					if ball.trouble.begins_with("off") or ball.trouble.begins_with("stuck") or (ball.trouble == "" and ball.linear_velocity.length() < 1.5 and ball.st.launch < 0):
						failures += 1
						if bad.length() < 900:
							bad += "%s %s at %.0f m/s: %s; " % [p.id, "split" if apron.at_start else "rejoin", speed, ball.trouble if ball.trouble != "" else "stopped on %s %.1f m, side %.1f, height %.1f (before that: %s)" % [data.pieces[ball.st.piece].id, ball.st.s, ball.st.lat, ball.st.height, "; ".join(ball.hits)]]
					ball.queue_free()
	check("every wedge, every lane, four speeds", failures == 0, "%d bodies, %d stopped or went off: %s" % [count, failures, bad])


## Off the hills at the fastest anyone could reach them, at each of the three air slowdowns
## being compared. Steered along the track on the ground, never holding the button. Says where
## each body first comes down past the hills, and how much straight track is left there.
func _over_hills() -> void:
	for p: TrackData.Piece in _track_pieces():
		if p.wave_count > 0:
			for damp: float in [0.0, 0.05, 0.1]:
				await _off_the_hills(p, damp)


func _off_the_hills(p: TrackData.Piece, damp: float) -> void:
	var speed := 0.0
	for b in p.prev:
		speed = maxf(speed, float(_fastest(damp).get(b, 0.0)))
	var run_out := _straight_after(p)
	var furthest := -1.0
	var longest := 0.0
	var bad := ""
	for share: float in [-0.6, 0.0, 0.6]:
		var ball := _ball(0, PackedInt32Array(), speed, 0.0)
		ball.linear_damp = damp
		var lat := share * map._half(p, 0.5, 1 if share > 0.0 else -1)
		ball.st.piece = p.index
		ball.st.s = 0.5
		ball.st.index = 0
		ball.global_position = map.surface_point(p.index, 0.5, lat, 0.47)
		ball.linear_velocity = map.frame(p.index, 0.5, TrackMap.Frame.new()).forward * speed
		var in_air := 0
		var left_at := 0.0
		var was := ball.linear_velocity
		for frame in 900:
			await physics_frame
			map.advance(ball.st, ball.global_position, ball.linear_velocity, 1.0 / 60.0)
			var on := _metres_past(p, ball.st)
			var v := ball.linear_velocity
			if on < 0.0 or ball.st.launch >= 0 or ball.st.off:
				bad += "from side %.1f, %s at %s %.0f m, side %.1f; " % [lat, "off" if ball.st.off else "reached a launch", data.pieces[ball.st.piece].id, ball.st.s, ball.st.lat]
				break
			var lost := Vector2(v.x - was.x, v.z - was.z).length()
			if lost > 6.0:
				bad += "from side %.1f, lost %.1f m/s at once at %s %.0f m, side %.1f; " % [lat, lost, data.pieces[ball.st.piece].id, ball.st.s, ball.st.lat]
			v -= v * DRAG * v.length() / 60.0
			if ball.st.height > 1.0:
				if in_air == 0:
					left_at = on
				in_air += 1
			else:
				if in_air > 6:
					longest = maxf(longest, on - left_at)
					if on > p.length:
						furthest = maxf(furthest, on - p.length)
				in_air = 0
				# steers along the track, as fast as a racer can, with the belly's friction
				var along := map._heading(data.pieces[ball.st.piece], ball.st.s)
				v = v.rotated(Vector3.UP, -clampf(Vector2(v.x, v.z).angle_to(along), -0.03, 0.03))
				var friction := float(data.surfaces[map.surface_name(ball.st.piece, ball.st.s, ball.st.lat)]["friction"])
				v = v.move_toward(Vector3.ZERO, friction * data.gravity / 60.0)
			ball.linear_velocity = v
			was = v
			if on > p.length + 3.0 and in_air == 0:
				break
		ball.queue_free()
	var past := furthest > run_out
	print("LANDING  %s %s, air slowdown %.2f: in at %.1f m/s, longest jump %.0f m, furthest down %s; run-out %.1f m%s" % [
			now_testing, p.id, damp, speed, longest, "%.1f m past the hills" % furthest if furthest >= 0.0 else "on the hills",
			run_out, ", %.1f m left" % (run_out - maxf(furthest, 0.0))])
	check("hills %s at %.1f m/s (%.2f)" % [p.id, speed, damp], bad == "" and not past, ("came down past the run-out; " if past else "") + bad.left(500))


## Straight track after a piece (no real bend, split or launch), in metres.
func _straight_after(p: TrackData.Piece) -> float:
	var metres := 0.0
	var k := p.index
	for hop in 8:
		if data.pieces[k].next.size() != 1:
			return metres
		k = data.pieces[k].next[0]
		var q := data.pieces[k]
		if q.launch >= 0:
			return metres
		for i in q.n:
			if absf(q.bend[i]) > 0.005:
				return metres + i * q.step
		metres += q.length
	return metres


## Metres from the start of a piece to a state on it or one of the next few, or -1.
func _metres_past(p: TrackData.Piece, st: TrackMap.State) -> float:
	var metres := 0.0
	var k := p.index
	for hop in 6:
		if st.piece == k:
			return metres + st.s
		metres += data.pieces[k].length
		k = map.next_piece(k, st.route)
		if data.pieces[k].launch >= 0:
			return -1.0
	return -1.0


## The slip road's fence: open, closed, and closed with someone still behind it.
func _gate() -> void:
	if map.slip_piece < 0:
		return
	var p := data.pieces[map.slip_piece]
	var route := PackedInt32Array()
	for split in data.splits:
		route.append(0)
	var said := ""
	var ok := true
	for test: String in ["open", "closed from behind", "closed, then put back", "closed from the loop"]:
		track.set_slip_open(test == "open")
		await physics_frame
		await physics_frame
		var ball := _ball(3, route, 12.0, 0.0)
		ball.st.piece = p.index
		ball.st.s = maxf(0.6, map.slip_gate_s - 5.0)
		ball.st.index = map._index_at(p, ball.st.s)
		if test == "closed from the loop":
			# already past the fence: it mustn't hold anyone
			ball.st.s = map.slip_gate_s + 1.6
		ball.global_position = map.surface_point(p.index, ball.st.s, 0.0, 0.5)
		if test == "closed, then put back":
			ok = ok and map.behind_gate(ball.st)
			var place := map.safe_place(ball.st)
			ball.global_position = place.transform.origin
			ok = ok and data.pieces[ball.st.piece].lap and ball.st.lap == 0 and map.progress(ball.st) < 0.0
		var crossed := false
		for frame in 360:
			await physics_frame
			if _drive(ball) & TrackMap.LAP:
				crossed = true
				break
		ok = ok and crossed == (test != "closed from behind")
		said += "%s: %s; " % [test, "crosses the line" if crossed else "stopped at %.1f m (the fence is at %.1f), behind_gate %s" % [ball.st.s, map.slip_gate_s, map.behind_gate(ball.st)]]
		ball.queue_free()
	track.set_slip_open(true)
	await physics_frame
	check("the slip road's fence", ok, said)


## On the wide slope: rolling with no steering, going from side to side, and riding the bank.
func _slopes() -> void:
	for p: TrackData.Piece in _track_pieces():
		if p.id != "open_slope" and p.id != "bank_turn":
			continue
		var bank := p.id == "bank_turn"
		for test in (1 if bank else 2):
			var ball := _ball(0, PackedInt32Array(), 14.0, 0.0)
			ball.st.piece = p.index
			ball.st.s = 34.0
			ball.st.index = map._index_at(p, 34.0)
			ball.global_position = map.surface_point(p.index, 34.0, 10.0 if test == 1 else 0.0, 0.5)
			var f := map._heading(p, 34.0)
			ball.linear_velocity = Vector3(f.x, 0, f.y) * 14.0
			var most := 0.0
			var least := 0.0
			var off := false
			var seconds := 0.0
			for frame in 240:
				await physics_frame
				map.advance(ball.st, ball.global_position, ball.linear_velocity, 1.0 / 60.0)
				if ball.st.piece != p.index:
					break
				seconds += 1.0 / 60.0
				most = maxf(most, ball.st.lat)
				least = minf(least, ball.st.lat)
				off = off or ball.st.off
				if test == 1:
					var along := map._heading(p, ball.st.s)
					ball.linear_velocity += Vector3(along.y, 0, -along.x) * (0.5 if ball.st.lat > 0.0 else -0.3)
			if bank:
				check("riding the bank", not off and least < -4.0, "from the middle at 14 m/s with no steering: %.1f to %.1f m to the side in %.1f s" % [least, most, seconds])
			elif test == 0:
				check("rolling down the slope", not off, "no steering from 14 m/s: drifts from 0 to %.1f to %.1f m in %.1f s; sideways pull in the middle %.2f m/s2" % [least, most, seconds, map.gravity_side(p.index, 60.0, 0.0)])
			else:
				check("from side to side", not off and least < -5.0, "%.1f to %.1f m" % [least, most])
			ball.queue_free()


# ---------------------------------------------------------------- one real penguin

## Stands in for course.gd where penguin.gd asks about hills.
class Hills extends Node3D:
	var map: TrackMap
	var st: TrackMap.State
	func waves_at(s: float, past := 0.0) -> Dictionary:
		return {"on": true} if map.wave_at(st.piece, s, past) else {}
	func wave_shape(s: float) -> Vector3:
		return map.wave_shape(st.piece, s)
	func normal_at(s: float, lat: float) -> Vector3:
		return map.normal(st.piece, s, lat)


## Stands in for a player: steers for the line ahead, and jumps gaps and steps.
class Hands extends Node:
	var stick := Vector2.ZERO
	var view := Vector3.FORWARD
	var held := false
	func poll() -> Dictionary:
		return {"stick": stick, "view": view, "action": held, "throw": false, "cancel": false}


## One penguin from penguin.gd, unchanged, round two laps. This does only what race.gd would.
func _penguin() -> void:
	var node: RigidBody3D = load("res://scenes/Penguin.tscn").instantiate()
	var hands := Hands.new()
	var hills := Hills.new()
	track.add_child(hands)
	track.add_child(hills)
	hills.map = map
	hills.st = map.start(3)
	node.controls = hands
	node.course = hills
	track.add_child(node)
	node.place(map.grid_place(3))
	node.stand()
	var st := hills.st
	var frame := TrackMap.Frame.new()
	var flying := Launch.Flight.new()
	var aim := TrackMap.State.new()
	var off := 0
	var slow := 0
	var resets := ""
	var laps := PackedFloat32Array()
	var seconds := 0.0
	var spent := {}
	var tap := 0
	var number := -1
	for step in int(60.0 * (60.0 + data.lap_time * 2.6)):
		await physics_frame
		seconds += 1.0 / 60.0
		if st.launch >= 0:
			number = st.launch
		var did := map.advance(st, node.global_position, node.linear_velocity, 1.0 / 60.0)
		if laps.size() == 2:
			var p := data.pieces[st.piece]
			var row: Array = spent.get(p.id, [0.0, p.seconds, node.get_speed(), 0.0])
			row[0] = float(row[0]) + 1.0 / 60.0
			row[3] = node.get_speed()
			spent[p.id] = row
		if did & TrackMap.LAP:
			laps.append(seconds)
			if laps.size() == 3:
				break
		if st.launch >= 0 or did & TrackMap.LANDED:
			map.flight(number if did & TrackMap.LANDED else st.launch, st.side, 99.0 if did & TrackMap.LANDED else st.flight_time, flying)
			node.place(Transform3D(Basis.looking_at(Vector3(flying.velocity.x, 0, flying.velocity.z)), flying.position))
			node.linear_velocity = flying.velocity
			continue
		map.frame(st.piece, st.s, frame)
		node.track_forward = frame.forward
		node.track_up = frame.up
		node.track_s = st.s
		node.track_lat = st.lat
		node.track_bend = frame.bend
		node.track_walk = frame.walkable
		node.ground_clear = st.height - Launch.BODY
		node.edge_gap = map.platform_gap(st)
		off = off + 1 if st.off or st.missed else 0
		slow = slow + 1 if node.get_speed() < 0.6 else 0
		if off > 78 or slow > 240:
			resets += "%s at %s %.0f m, side %.1f; " % ["off" if off > 78 else "stuck", data.pieces[st.piece].id, st.s, st.lat]
			var place := map.safe_place(st)
			node.place(place.transform, place.speed)
			if place.standing:
				node.stand()
			off = 0
			slow = 0
			continue
		map.ahead(st.piece, st.s, st.route, 5.0 + node.get_speed() * 0.5, aim)
		var target := map.surface_point(aim.piece, aim.s, map.best_line(aim.piece, aim.s))
		if data.pieces[aim.piece].launch >= 0:
			target = node.global_position + frame.forward * 5.0
		var to := (target - node.global_position)
		hands.view = Vector3(frame.forward.x, 0, frame.forward.z).normalized()
		var aside := Vector2(to.dot(hands.view.cross(Vector3.UP)), to.dot(hands.view))
		if node.on_foot:
			hands.stick = Vector2(aside.x, -aside.y).normalized()
		else:
			var v := Vector3(node.linear_velocity.x, 0, node.linear_velocity.z).normalized()
			hands.stick = Vector2(clampf(-v.cross(Vector3(to.x, 0, to.z).normalized()).y * 4.0, -1.0, 1.0), 0.0)
		# a tap, as the computer racers do
		tap -= 1
		if tap < -40 and node.on_foot and node.grounded and (map.next_step_up(st, 1.3) >= 0.0 or (map.platform_gap(st) > 0.0 and map.platform_gap(st) < 1.0)):
			tap = 5
		hands.held = tap > 0
	check("one real penguin, two laps", laps.size() == 3 and resets.count(";") <= 1, "over the lap line at %s s; put back: %s; on %s %.0f m, side %.1f, height %.1f" % [str(laps), resets if resets != "" else "never", data.pieces[st.piece].id, st.s, st.lat, st.height])
	for id: String in spent:
		print("  %-12s %5.1f s, the sums say %5.1f; %4.1f m/s in, %4.1f out" % ([id] + spent[id]))
	node.queue_free()


func _shots(dir: String) -> void:
	dir = dir.path_join(now_testing)
	DirAccess.make_dir_recursive_absolute(dir)
	root.borderless = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52, 35, 0)
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 250.0
	track.add_child(light)
	var around := WorldEnvironment.new()
	around.environment = Environment.new()
	around.environment.background_mode = Environment.BG_COLOR
	around.environment.background_color = Color(0.9, 0.75, 0.85)
	around.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	around.environment.ambient_light_color = Color(0.8, 0.85, 0.95)
	around.environment.ambient_light_energy = 0.55
	track.add_child(around)
	var cam := Camera3D.new()
	cam.far = 4000.0
	track.add_child(cam)
	cam.make_current()
	var box := data.bounds
	DisplayServer.window_set_size(Vector2i(1400, 850))
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(box.size.z, box.size.x / 1.6) * 1.12
	cam.global_transform = Transform3D(Basis.looking_at(Vector3(0, -1, -0.0001), Vector3(0, 0, -1)), box.get_center() + Vector3.UP * 600.0)
	if box.size.x < box.size.z * 0.8:
		cam.size = maxf(box.size.x, box.size.z / 1.6) * 1.12
		cam.global_transform = Transform3D(Basis.looking_at(Vector3(0, -1, 0), Vector3(1, 0, 0)), box.get_center() + Vector3.UP * 600.0)
	await _snap(dir, "above")
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 70.0
	DisplayServer.window_set_size(Vector2i(390, 844))
	# [name, piece, distance]: one of each kind of join, or each section
	var spots: Array = []
	if not track.sections().is_empty():
		for section: Dictionary in track.sections():
			spots.append(["section_%02d_%s" % [section["number"], data.pieces[section["piece"]].id], section["piece"], section["s"]])
	var kinds := {}
	for p: TrackData.Piece in _track_pieces():
		for share in p.shares:
			_spot_once(kinds, "outcrop" if share.apron.whole else ("split" if share.at_start else "rejoin"), p.index, (p.length * 0.3 if share.apron.whole else 0.0) if share.at_start else p.length - share.reach - 12.0)
		if p.follows >= 0:
			_spot_once(kinds, "slip_road", p.follows, 2.0)
			_spot_once(kinds, "start", p.prev[0] if not p.prev.is_empty() else p.index, 4.0)
		if not p.roofs.is_empty():
			_spot_once(kinds, "cave", p.index, p.roofs[0].x - 4.0)
			_spot_once(kinds, "in_cave", p.index, p.roofs[0].x + 14.0)
		if p.wave_count > 0:
			_spot_once(kinds, "hills", p.index, 1.0)
		if not p.steps.is_empty():
			_spot_once(kinds, "step", p.index, maxf(0.0, p.steps[0][0] - 9.0))
		if not p.blocks.is_empty():
			_spot_once(kinds, "obstacles", p.index, maxf(0.0, p.blocks[0].s - 18.0))
		if p.rise_left[p.n / 2] != p.rise_right[p.n / 2]:
			_spot_once(kinds, "bank", p.index, p.length * 0.3)
	for L in data.launches:
		_spot_once(kinds, "launch", L.before, data.pieces[L.before].length - 14.0)
	if not data.launches.is_empty():
		var flying := Launch.Flight.new()
		var last := data.launches[data.launches.size() - 1]
		map.flight(data.launches.size() - 1, 0.0, last.time - 0.35, flying)
		cam.look_at_from_position(flying.position - flying.velocity.normalized() * 7.0 + Vector3.UP * 2.0, flying.position + flying.velocity.normalized() * 8.0)
		await _snap(dir, "landing_from_the_air")
		_spot_once(kinds, "landing", last.onto, 1.0)
	for kind: String in kinds:
		spots.append([kind, kinds[kind].x, kinds[kind].y])
	var back := TrackMap.State.new()
	for spot: Array in spots:
		var p := data.pieces[spot[1]]
		var s := clampf(spot[2], 0.0, p.length)
		# about where the race camera is: 6.5 m back and 3.2 m up, looking down the track
		var f := map._heading(p, s)
		var at := map.surface_point(p.index, s, 0.0)
		map.ahead(p.index, s, PackedInt32Array(), 14.0, back)
		var to := map.surface_point(back.piece, back.s, 0.0) if data.pieces[back.piece].launch < 0 else at + Vector3(f.x, 0, f.y) * 14.0
		cam.look_at_from_position(at - Vector3(f.x, 0, f.y) * 6.5 + Vector3.UP * (3.2 + maxf(0.0, map._read(p, p.grade, s) * -6.5)), to)
		await _snap(dir, spot[0])
	print("pictures in ", dir)


func _spot_once(kinds: Dictionary, kind: String, piece: int, s: float) -> void:
	if not kinds.has(kind):
		kinds[kind] = Vector2(piece, s)


func _snap(dir: String, file: String) -> void:
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(dir.path_join(file + ".png"))
