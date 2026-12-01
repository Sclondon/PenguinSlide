extends SceneTree
## The track core (scripts/track): the small made-up course, then every course in the game.
##
##     godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s res://tests/track_test.gd -- small
##
## After the `--`: `small`, `all`, or a course id (as many as you like). `map` leaves out the
## rolling bodies, and `penguin` adds one real penguin round the small course. `shots=<dir>`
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
		elif a != "map" and a != "penguin":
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
	print("---- %s: built in %d ms, %d gates; missing: %s" % [id, Time.get_ticks_msec() - began, map.gates.size(), ", ".join(data.missing)])
	for problem in data.problems:
		print("  data problem: ", problem)
	for i in 3:
		await physics_frame
	space = track.get_world_3d().direct_space_state
	if shots != "":
		await _shots(shots)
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
	return p.follows >= 0 and s > p.follow_from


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
	# above and below whatever crosses, with a hint
	var crossings := 0
	var stolen := 0
	for p: TrackData.Piece in _track_pieces():
		for k in range(1, int(p.length / 3.0)):
			var at := map.surface_point(p.index, k * 3.0, 0.0, 0.72)
			for q: TrackData.Piece in _track_pieces():
				if q == p or q.next.has(p.index) or p.next.has(q.index) or (p.split >= 0 and p.split == q.split) or not q.lap or not p.lap:
					continue
				if map.fits(q.index, _nearest(q, at), at, got) or absf(got.lat) > 4.0 or got.s < 0.0 or got.s > q.length:
					continue
				crossings += 1
				hint.piece = p.index
				hint.s = k * 3.0
				hint.index = map._index_at(p, hint.s)
				if map.where(at, hint).piece != p.index or map.where(at).piece != p.index:
					stolen += 1
	check("places above and below crossings", stolen == 0, "%d spots over or under another piece, %d wrong" % [crossings, stolen])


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
func _walk(w: Walker, route: PackedInt32Array, metres: float, side := 0.0, skip := -1.0) -> int:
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
		if skip > 0.0:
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
		_walk(w, route, 20000.0)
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
	for hop in 4000:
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
	for k in 60:
		held |= _walk(w, route, 2.0, 0.0, 60.0)
		if held & TrackMap.MISSED:
			break
	var capped := map.progress(w.st)
	var spot := map.safe_place(w.st)
	check("a missed gate holds progress and puts them back", held & TrackMap.MISSED != 0 and w.gates <= gates_then + 1 and capped < 0.2 and not w.st.missed and not w.st.off
			and spot.transform.origin.is_finite(), "progress held at %.3f; put back on %s at %.1f m" % [capped, data.pieces[w.st.piece].id, w.st.s])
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
	for route: PackedInt32Array in _routes():
		var w := _begin()
		for hop in 5000:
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
		for k in 8:
			var side := clampf((k - 3.5) * 1.6, -Launch.KEEP_SIDE, Launch.KEEP_SIDE)
			for more: float in [-2.0, 0.0, 2.0]:
				var at_side := clampf(side + more, -Launch.MOST_SIDE, Launch.MOST_SIDE)
				map.flight(k * 0 + data.pieces[L.piece].launch, at_side, 0.0, f)
				var from := f.position
				for step in range(1, 61):
					map.flight(data.pieces[L.piece].launch, at_side, L.time * step / 60.0, f)
					var query := PhysicsRayQueryParameters3D.create(from, f.position, 1 | 4)
					var hit := space.intersect_ray(query)
					if not hit.is_empty():
						bad = "side %.1f hits %s %.1f s in, at %s" % [at_side, hit["collider"].name, L.time * step / 60.0, hit["position"]]
					from = f.position
				if absf(f.position.y - map.surface_height(L.onto, 0.0, at_side) - Launch.BODY) > 0.02 or not f.landed or absf(f.velocity.length() - L.land_speed) > 0.01:
					bad += " lands %.3f m off the ground at %.1f m/s;" % [f.position.y - map.surface_height(L.onto, 0.0, at_side) - Launch.BODY, f.velocity.length()]
		check("flight %s" % data.pieces[L.piece].id, bad == "", "%.2f s, %.0f m; %s" % [L.time, L.distance, bad])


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
	var split := map.next_split(st, 2000.0)
	var launch := map.next_launch(st, 5000.0)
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
				if lat > right - 0.02 or _near_block(p, s, lat) or _near_step(p, s, lat):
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
		if float(by_piece[id][0]) > 0.06:
			rough += "%s %.2f (%.1f m, side %.1f, %s)  " % [id, by_piece[id][0], by_piece[id][1], by_piece[id][2], by_piece[id][3]]
	check("the collision matches the map", worst < 0.06, "worst %.3f m at %s; over 0.06: %s" % [worst, worst_at, rough])
	_joins()


func _near_step(p: TrackData.Piece, s: float, lat: float) -> bool:
	for box in p.steps:
		for edge: float in [box[0], box[1]]:
			if absf(s - edge) < 0.08:
				return true
		if s > box[0] and s < box[1] and (absf(lat - box[2]) < 0.08 or absf(lat - box[3]) < 0.08):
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
				var share := -0.97 + 1.94 * j / 24.0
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
				var s := p.follow_from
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
	var count := 0
	for title: String in ["Drawn", "Roofs"]:
		var node: MeshInstance3D = track.get_node_or_null(title)
		if node == null:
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
					var at := map.where(points[k])
					where_wrong = "%s %.1f m, side %.1f, %.4f m2" % [data.pieces[at.piece].id, at.s, at.lat, face.length() * 0.5]
	check("no inside-out faces", wrong == 0, "%d of %d %s" % [wrong, count, where_wrong])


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
	ball.off = ball.off + 1 if st.off else 0
	ball.stuck = ball.stuck + 1 if ball.linear_velocity.length() < 0.8 else 0
	if (ball.off > 30 or ball.stuck > 120 or st.missed) and ball.trouble == "":
		ball.trouble = "%s on %s at %.1f m, side %.1f, height %.1f" % ["off" if ball.off > 30 else "stuck" if ball.stuck > 120 else "missed a gate", data.pieces[st.piece].id, st.s, st.lat, st.height]
	map.ahead(st.piece, st.s, ball.route, 2.0 + ball.want * 0.35, ball.aim)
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
		var v := ball.linear_velocity
		var speed := move_toward(v.dot(to), ball.want, 0.5)
		# (jumps the step, as a racer on foot would)
		var step := map.next_step_up(st, 1.0)
		ball.linear_velocity = to * speed + up * v.dot(up)
		if step >= 0.0:
			ball.linear_velocity.y = 6.0
	return did


func _roll_all() -> void:
	var lines := ""
	for speed: float in [8.0, 24.0]:
		var balls: Array[Ball] = []
		var slot := 0
		for route: PackedInt32Array in _routes():
			for lane: float in ([-0.5, 0.0, 0.5] if _routes().size() < 5 else [0.0]):
				balls.append(_ball(slot % 8, route, speed, lane))
				slot += 1
		var limit := int(60.0 * (data.bounds.size.length() * 12.0 / speed + 60.0))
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
		check("%d bodies once round at %.0f m/s" % [balls.size(), speed], bad == "", bad)
		lines += bad
	await _land_eight()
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
	var tap := 0
	var number := -1
	for step in 60 * 260:
		await physics_frame
		seconds += 1.0 / 60.0
		if st.launch >= 0:
			number = st.launch
		var did := map.advance(st, node.global_position, node.linear_velocity, 1.0 / 60.0)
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
		node.track_side = st.lat / (frame.right_width if st.lat > 0.0 else frame.left_width)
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
	node.queue_free()


func _shots(_dir: String) -> void:
	pass
