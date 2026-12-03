extends RefCounted
## One course's data, read once from data/courses/courses.json (made by
## tools/make_courses.mjs) into arrays that are quick to look things up in. Nothing here
## depends on which courses there are. See README.md beside this file.

const PATH := "res://data/courses/courses.json"
## Courses kept apart from the game's: never listed, only loaded by id.
const APART := {"dev_track": "res://data/courses/dev_track.json"}
const Surfaces := preload("res://scripts/surfaces.gd")

static var _files := {}


## A launch's numbers (a set arc, see launch.gd).
class Launch extends RefCounted:
	var piece := -1
	## The joints it leaves from and lands on, and the piece it lands on.
	var pad := -1
	var landing := -1
	var onto := -1
	## The piece that runs up to it.
	var before := -1
	var how := ""
	var time := 1.0
	var up := 0.0
	var along := 0.0
	var direction := Vector3.FORWARD
	var distance := 0.0
	var land_speed := 0.0


## Something standing on the track to steer round.
class Block extends RefCounted:
	var id := 0
	var kind := ""
	var surface := "ground"
	var piece := 0
	var s := 0.0
	var lat := 0.0
	var radius := 1.0
	var height := 2.0


## Where two pieces share one floor.
class Apron extends RefCounted:
	var id := 0
	## "ways" side by side (a and b), or a "slip" road (b) running onto the loop (a).
	var slip := false
	var at_start := true
	var a := 0
	var b := 0
	## Which side of `a` the other is on.
	var side := 1
	## [distance on a, side on a, distance on b, side on b] along the line down the middle.
	var rows: Array = []
	var whole := false
	var decide := Vector2.ZERO
	## How far from the joint each of the two is shared.
	var nose := Vector2.ZERO


## A stretch of one side of a piece that shares its floor with another piece.
class Share extends RefCounted:
	var apron: Apron
	var mate := 0
	var side := 1
	var at_start := true
	var reach := 0.0
	## Past this distance a racer is on this way for good.
	var decided := 0.0


## A small jump: a smooth bump in the ground, with a marked edge across its top.
class Jump extends RefCounted:
	var id := 0
	var piece := 0
	## Where its edge is, its middle, half its flat width, how long it rises and comes down
	## for, how tall it is and how wide the slope down each side is (metres).
	var s := 0.0
	var lat := 0.0
	var half := 3.0
	var up := 6.0
	var down := 3.0
	var height := 0.5
	var side := 2.0


class Piece extends RefCounted:
	var index := 0
	var id := ""
	var type := "slide"
	## A set piece chosen in the level editor: "" lets track_features.gd choose, "none" keeps the
	## piece clear, or one of TrackFeatures.KINDS.
	var set_piece := ""
	## Where and how big a hand-placed set piece is (the level editor's): {at (share of the
	## length, its middle), lat, length, height (metres)}; any left out are the kind's own.
	var set_place := {}
	## Hand-placed set pieces (any number per piece): [{kind, at, lat, length, height}].
	var features: Array = []
	## Props put by hand beside it (the level editor's): [{kind, at (share), side (metres right of
	## the middle), scale, yaw (degrees)}]. TrackScenery draws them.
	var props: Array = []
	var lap := true
	var launch := -1
	var next := PackedInt32Array()
	var prev := PackedInt32Array()
	var from := 0
	var to := 0
	var from_offset := 0.0
	var to_offset := 0.0
	var split := -1
	var way := -1
	var progress := Vector2.ZERO
	var seconds := 0.0
	var clock := PackedFloat32Array()
	var length := 1.0
	var surface := ""
	var n := 0
	var step := 1.0
	## The centre line at each sample: place, level direction (x, z), heading, rise per
	## level metre, bend (1/m, + right).
	var pos := PackedVector3Array()
	var ahead := PackedVector2Array()
	var heading := PackedFloat32Array()
	var grade := PackedFloat32Array()
	var bend := PackedFloat32Array()
	## The cross-section (tools/course_shape.mjs has what each number does).
	var tilt := PackedFloat32Array()
	var rise_left := PackedFloat32Array()
	var rise_right := PackedFloat32Array()
	var curve := PackedFloat32Array()
	var half_left := PackedFloat32Array()
	var half_right := PackedFloat32Array()
	## How far the floor goes each way (more or less than the half width beside another way),
	## then the soft strip, then the edge.
	var floor_left := PackedFloat32Array()
	var floor_right := PackedFloat32Array()
	var soft_left := PackedFloat32Array()
	var soft_right := PackedFloat32Array()
	var lip_left := PackedFloat32Array()
	var lip_right := PackedFloat32Array()
	var rim_left := PackedFloat32Array()
	var rim_right := PackedFloat32Array()
	var fence_left := PackedFloat32Array()
	var fence_right := PackedFloat32Array()
	## 1 where a slip road or the loop carries the floor on past this side (may be empty).
	var open_left := PackedFloat32Array()
	var open_right := PackedFloat32Array()
	var edge_left := "wall"
	var edge_right := "wall"
	var patches: Array = []
	## [from, to (metres), height] of each roofed stretch.
	var roofs: Array[Vector3] = []
	var raised := false
	var gates := PackedFloat32Array()
	var bubbles: Array = []
	var pads: Array = []
	var waves := {}
	var wave_count := 0
	var wave_height := 0.0
	var wave_grow := 0.0
	var wave_broad := 0.0
	## Raised or lowered boxes: [from, to, left, right (metres), height at each end].
	var steps: Array[PackedFloat32Array] = []
	## Mounds, dips and rolls: [distance, side, half length, half width, height].
	var relief: Array[PackedFloat32Array] = []
	var blocks: Array[Block] = []
	var jumps: Array[Jump] = []
	var shares: Array[Share] = []
	## The piece of the loop a slip road runs onto (or -1), and about where they meet.
	var follows := -1
	var follow_full := 0.0
	## Its line on the minimap, one point for each sample (pixels from the top left).
	var mini := PackedVector2Array()
	## Where to aim for at each sample (metres to the side).
	var best := PackedFloat32Array()


var id := ""
var name := ""
## Which stage look (palette, scenery, sky) it wears: its own id unless the plan names another.
var stage := ""
var laps := 3
var lap_time := 1.0
var gravity := 19.0
var fingerprint := ""
var playable := false
var surfaces := {}
## [{id, pos, heading, grade, half_width, progress}]
var joints: Array = []
var lap_joint := 0
var lap := PackedInt32Array()
var start := PackedInt32Array()
## [{piece, next, height}]: where racers jump down from one piece to the next.
var drops: Array = []
## [{id, from, to, ways: [{id, risk, pieces, seconds, metres, width, surfaces}]}]
var splits: Array = []
## The way each split's route is taken to be when nobody has said.
var usual := PackedInt32Array()
var pieces: Array[Piece] = []
var launches: Array[Launch] = []
var blocks: Array[Block] = []
var jumps: Array[Jump] = []
var aprons: Array[Apron] = []
## As the planner wrote it ({} if there isn't one yet).
var chick := {}
## The minimap: {width, height, line, edge (pixels), gaps: [[piece, from, to (metres)]],
## launches: [[x, y]], lap: [x, y, dx, dy]}.
var mini := {}
## A tuning course's sections, as its data has them (none on the others).
var sections: Array = []
var missing := PackedStringArray()
var problems := PackedStringArray()
var bounds := AABB()


## [{id, name, fingerprint, playable, ready}] for every course in the file, in its order.
## `ready` means the game may list it: its data converted with no problems.
static func list(path := PATH) -> Array:
	var out: Array = []
	for c: Dictionary in _read(path):
		out.append({"id": c["id"], "name": c["name"], "fingerprint": c["fingerprint"], "playable": c.get("playable", false),
				"ready": (c["problems"] as Array).is_empty()})
	return out


static func from_dict(c: Dictionary) -> RefCounted:
	var made: RefCounted = new()
	made._fill(c)
	return made


static func load_course(course_id: String, path := PATH) -> RefCounted:
	if path == PATH and APART.has(course_id):
		path = APART[course_id]
	for c: Dictionary in _read(path):
		if str(c["id"]) == course_id:
			var made: RefCounted = new()
			made._fill(c)
			return made
	push_error("No course called %s in %s" % [course_id, path])
	return null


static func _read(path: String) -> Array:
	if not _files.has(path):
		var json := load(path) as JSON
		_files[path] = json.data["courses"] if json != null and json.data is Dictionary else []
		if (_files[path] as Array).is_empty():
			push_error("No courses in %s: run tools/make_courses.mjs" % path)
	return _files[path]


func _fill(c: Dictionary) -> void:
	id = c["id"]
	name = c["name"]
	stage = str(c.get("stage", id))
	laps = int(c["laps"])
	lap_time = float(c["lap_time"])
	gravity = float(c["gravity"])
	fingerprint = c["fingerprint"]
	playable = c.get("playable", false)
	surfaces = Surfaces.merged(c["surfaces"])
	for j: Dictionary in c["joints"]:
		joints.append({"id": j["id"], "pos": Vector3(j["pos"][0], j["pos"][1], j["pos"][2]), "heading": float(j["heading"]),
				"grade": float(j["grade"]), "half_width": float(j["half_width"]), "progress": float(j["progress"])})
	lap_joint = int(c["lap_joint"])
	lap = PackedInt32Array(c["lap"])
	start = PackedInt32Array(c["start"])
	for d: Dictionary in c["drops"]:
		drops.append({"piece": int(d["piece"]), "next": int(d["next"]), "height": float(d["height"])})
	mini = c["mini"]
	sections = c.get("sections", [])
	chick = c["chick"] if c["chick"] is Dictionary else {}
	missing = PackedStringArray(c["missing"])
	problems = PackedStringArray(c["problems"])
	for p: Dictionary in c["pieces"]:
		_add_piece(p)
	for p in pieces:
		for k in p.next:
			pieces[k].prev.append(p.index)
	for L in launches:
		L.onto = pieces[L.piece].next[0]
		L.before = pieces[L.piece].prev[0]
	_add_aprons(c["aprons"])
	_add_splits(c["splits"])
	# the variety pass reshapes pieces as they load; a plan can turn it off ("variety": false, as
	# the level editor's new courses do) to race exactly as drawn
	if sections.is_empty() and c.get("variety", true):
		_diversify_course()
	for p in pieces:
		if p.launch < 0:
			_find_best(p)


func _add_piece(d: Dictionary) -> void:
	var p := Piece.new()
	p.index = pieces.size()
	for key: String in ["id", "type", "surface"]:
		p.set(key, str(d[key]))
	p.lap = d["lap"]
	p.set_piece = str(d.get("set_piece", ""))
	p.set_place = d.get("set_place", {})
	p.features = d.get("features", [])
	p.props = d.get("props", [])
	p.next = PackedInt32Array(d["next"])
	for key: String in ["from", "to", "split", "way"]:
		p.set(key, int(d[key]))
	p.from_offset = d["from_offset"]
	p.to_offset = d["to_offset"]
	if not (d["progress"] as Array).is_empty():
		p.progress = Vector2(d["progress"][0], d["progress"][1])
	p.seconds = d["seconds"]
	p.clock = PackedFloat32Array(d["clock"])
	p.length = d["length"]
	for share: float in d["gates"]:
		p.gates.append(share * p.length)
	pieces.append(p)
	p.n = p.clock.size()
	p.step = p.length / float(p.n - 1)
	for i in p.n:
		p.mini.append(Vector2(d["mini"][i * 2], d["mini"][i * 2 + 1]))
	if p.type == "launch":
		p.launch = launches.size()
		var L := Launch.new()
		L.piece = p.index
		L.pad = p.from
		L.landing = p.to
		L.how = d["launch"]["how"]
		L.time = maxf(0.1, float(d["launch"]["time"]))
		L.up = d["launch"]["up"]
		L.along = d["launch"]["along"]
		L.distance = p.length
		L.land_speed = d["launch"]["land_speed"]
		var turn := float(d["launch"]["heading"])
		L.direction = Vector3(sin(turn), 0.0, -cos(turn))
		launches.append(L)
		return
	for key: String in ["heading", "grade", "bend", "half_left", "half_right", "floor_left", "floor_right",
			"soft_left", "soft_right", "lip_left", "lip_right", "rim_left", "rim_right",
			"fence_left", "fence_right", "open_left", "open_right"]:
		p.set(key, PackedFloat32Array(d[key]))
	for key: String in d["shape"]:
		p.set(key, PackedFloat32Array(d["shape"][key]))
	var flat := PackedFloat32Array(d["pos"])
	p.pos.resize(p.n)
	p.ahead.resize(p.n)
	for i in p.n:
		p.pos[i] = Vector3(flat[i * 3], flat[i * 3 + 1], flat[i * 3 + 2])
		p.ahead[i] = Vector2(sin(p.heading[i]), -cos(p.heading[i]))
		if bounds.size == Vector3.ZERO and bounds.position == Vector3.ZERO:
			bounds = AABB(p.pos[i], Vector3.ONE * 0.01)
		bounds = bounds.expand(p.pos[i])
	p.edge_left = d["edge_left"]
	p.edge_right = d["edge_right"]
	for patch: Dictionary in d["patches"]:
		p.patches.append({"from": float(patch["from"]) * p.length, "to": float(patch["to"]) * p.length, "surface": str(patch["surface"]),
				"left": float(patch["lat"][0]) if patch.has("lat") else -INF, "right": float(patch["lat"][1]) if patch.has("lat") else INF})
	for roof: Dictionary in d["roof"]:
		p.roofs.append(Vector3(float(roof["from"]) * p.length, float(roof["to"]) * p.length, float(roof["height"])))
	p.raised = d["raised"]
	p.bubbles = d["bubbles"]
	p.pads = d["pads"]
	if d["waves"] is Dictionary:
		p.waves = d["waves"]
		p.wave_count = int(p.waves.get("count", 0))
		p.wave_height = float(p.waves.get("height", 0.0))
		p.wave_grow = float(p.waves.get("grow", 0.0))
		p.wave_broad = float(p.waves.get("broad", 0.0))
	for box: Array in d["steps"]:
		p.steps.append(PackedFloat32Array(box))
	for lump: Array in d["relief"]:
		p.relief.append(PackedFloat32Array(lump))
	for b: Dictionary in d["blocks"]:
		var block := Block.new()
		block.id = blocks.size()
		block.piece = p.index
		for key: String in ["kind", "surface", "s", "lat", "radius", "height"]:
			block.set(key, b[key])
		p.blocks.append(block)
		blocks.append(block)
	for j: Array in d.get("small", []):
		var jump := Jump.new()
		jump.id = jumps.size()
		jump.piece = p.index
		var keys: Array[String] = ["s", "lat", "half", "up", "down", "height", "side"]
		for k in keys.size():
			jump.set(keys[k], float(j[k]))
		p.jumps.append(jump)
		jumps.append(jump)
	if d["best_line"] is Array:
		for i in p.n:
			p.best.append(_table(d["best_line"], float(i) / float(p.n - 1)))


## [[share of the length, value], ...], straight between entries.
func _table(entries: Array, u: float) -> float:
	for i in range(1, entries.size()):
		if u <= float(entries[i][0]):
			return lerpf(entries[i - 1][1], entries[i][1], clampf(inverse_lerp(entries[i - 1][0], entries[i][0], u), 0.0, 1.0))
	return float(entries[entries.size() - 1][1])


func _add_aprons(list_of: Array) -> void:
	for d: Dictionary in list_of:
		var apron := Apron.new()
		apron.id = int(d["id"])
		apron.slip = str(d["kind"]) == "slip"
		apron.at_start = str(d["end"]) == "from"
		apron.a = int(d["a"])
		apron.b = int(d["b"])
		apron.side = int(d["side"])
		apron.rows = d["rows"]
		apron.whole = d["whole"]
		apron.nose = Vector2(d["nose"][0], d["nose"][1])
		if not (d["decide"] as Array).is_empty():
			apron.decide = Vector2(d["decide"][0], d["decide"][1])
		aprons.append(apron)
		if apron.slip:
			var slip := pieces[apron.b]
			slip.follows = apron.a
			slip.follow_full = maxf(0.0, slip.length - apron.nose.y - 1.0)
			continue
		_share(apron, apron.a, apron.b, apron.side, apron.nose.x, apron.decide.x)
		_share(apron, apron.b, apron.a, -apron.side, apron.nose.y, apron.decide.y)


func _share(apron: Apron, me: int, mate: int, side: int, reach: float, decided: float) -> void:
	var share := Share.new()
	share.apron = apron
	share.mate = mate
	share.side = side
	share.at_start = apron.at_start
	share.reach = reach
	share.decided = decided
	var p := pieces[me]
	p.shares.append(share)
	# a gate where racers can still change ways could be missed by doing so: move it out
	for k in p.gates.size():
		if share.at_start and p.gates[k] < decided + 2.0:
			p.gates[k] = minf(decided + 2.0 + k, p.length - 1.0)
		elif not share.at_start and p.gates[k] > p.length - reach - 2.0:
			p.gates[k] = maxf(p.length - reach - 2.0 - (p.gates.size() - k), 1.0)


func _add_splits(list_of: Array) -> void:
	for d: Dictionary in list_of:
		var ways: Array = []
		var best := 0
		for w: Dictionary in d["ways"]:
			var made := {"id": w["id"], "risk": w["risk"], "pieces": PackedInt32Array(w["pieces"]), "seconds": 0.0, "metres": 0.0, "width": INF, "surfaces": PackedStringArray()}
			for k: int in made["pieces"]:
				var p := pieces[k]
				made["seconds"] = float(made["seconds"]) + p.seconds
				made["metres"] = float(made["metres"]) + p.length
				if p.launch >= 0:
					continue
				for i in p.n:
					made["width"] = minf(float(made["width"]), p.half_left[i] + p.half_right[i])
				var seen: PackedStringArray = made["surfaces"]
				for surface: String in [p.surface] + p.patches.map(func(patch: Dictionary) -> String: return patch["surface"]):
					if not seen.has(surface):
						seen.append(surface)
				made["surfaces"] = seen
			if str(made["risk"]) == "safe" and (str((ways[best] as Dictionary)["risk"]) if not ways.is_empty() else "") != "safe":
				best = ways.size()
			ways.append(made)
		splits.append({"id": d["id"], "from": int(d["from"]), "to": int(d["to"]), "ways": ways})
		usual.append(best)


## Where the data doesn't say: down the middle, and through a clear gap in each row of things
## in the way. It stays in a gap until it's past the row, then eases across to the next.
func _find_best(p: Piece) -> void:
	if not p.best.is_empty():
		return
	# [from, to (metres along), side] of each row: things less than 5 m apart along the way
	var rows: Array[Vector3] = []
	var order := p.blocks.duplicate()
	order.sort_custom(func(a: Block, b: Block) -> bool: return a.s < b.s)
	var last := (p.half_right[0] - p.half_left[0]) * 0.5
	var k := 0
	while k < order.size():
		var row: Array[Block] = [order[k]]
		k += 1
		while k < order.size() and order[k].s - row[row.size() - 1].s < 5.0:
			row.append(order[k])
			k += 1
		last = _gap_in(p, row, last)
		rows.append(Vector3(row[0].s - row[0].radius - 2.0, row[row.size() - 1].s + row[row.size() - 1].radius + 1.5, last))
	for i in p.n:
		var s := i * p.step
		var middle := (p.half_right[i] - p.half_left[i]) * 0.5
		var from := Vector2(0.0, (p.half_right[0] - p.half_left[0]) * 0.5)
		var to := Vector2(p.length, (p.half_right[p.n - 1] - p.half_left[p.n - 1]) * 0.5)
		var at := INF
		for row in rows:
			if s >= row.x and s <= row.y:
				at = row.z
			elif s > row.y:
				from = Vector2(row.y, row.z)
			elif s < row.x:
				to = Vector2(row.x, row.z)
				break
		if rows.is_empty():
			at = middle
		p.best.append(at if at < INF else lerpf(from.y, to.y, smoothstep(from.x, maxf(to.x, from.x + 0.1), s)))


## A place in the middle half of a gap in a row, as near to `near` as there is. Only gaps at
## least three quarters as wide as the widest count.
func _gap_in(p: Piece, row: Array[Block], near: float) -> float:
	var at := clampi(int(row[0].s / p.step), 0, p.n - 1)
	var from := -p.half_left[at] + 0.6
	var to := p.half_right[at] - 0.6
	var edges: Array[Vector2] = []
	for b in row:
		edges.append(Vector2(b.lat - b.radius - 0.6, b.lat + b.radius + 0.6))
	edges.sort()
	edges.append(Vector2(to, to))
	var gaps: Array[Vector2] = []
	var widest := 0.0
	for e in edges:
		var wide := minf(e.x, to) - from
		if wide > 0.0:
			gaps.append(Vector2(from + wide * 0.5, wide))
			widest = maxf(widest, wide)
		from = maxf(from, e.y)
	var best := near
	var least := INF
	for gap in gaps:
		var place := clampf(near, gap.x - gap.y * 0.25, gap.x + gap.y * 0.25)
		if gap.y >= widest * 0.75 and absf(place - near) < least:
			least = absf(place - near)
			best = place
	return best



## Diversifies each course's widths, banking styles, and split routes deterministically while
## preserving every joint, apron seam, and overall stage layout.
func _diversify_course() -> void:
	for p in pieces:
		if p.launch >= 0 or p.n < 8 or p.type == "start" or p.length < 22.0:
			continue
		# Respect any shared apron zone at the start or end of the piece so seams stay watertight.
		var start_guard := 4.0
		var end_guard := 4.0
		for sh in p.shares:
			if sh.at_start:
				start_guard = maxf(start_guard, sh.reach + 3.0)
			else:
				end_guard = maxf(end_guard, sh.reach + 3.0)
		var span := p.length - start_guard - end_guard
		if span < 12.0:
			continue

		if p.split >= 0:
			# Split sections: separate branches far apart laterally + distinct heights & widths
			# so splits feel like genuinely different routes rather than a narrow median!
			var dir := -1.0 if (p.way % 2 == 0) else 1.0
			var lat_bow := clampf(span * 0.22, 8.0, 15.0) * dir
			var y_lift := 4.4 if p.way == 0 else (-2.6 if p.way == 1 else 2.2)
			var w_mult := 0.74 if p.way == 0 else (1.38 if p.way == 1 else 1.0)
			var rise_mult := 1.45 if p.way == 0 else 1.2
			for i in p.n:
				var s := float(i) * p.step
				if s <= start_guard or s >= p.length - end_guard:
					continue
				var u := (s - start_guard) / span
				var env := pow(sin(PI * u), 1.2)
				var ah := p.ahead[i]
				var right := Vector3(-ah.y, 0.0, ah.x)
				var pt := p.pos[i] + right * (lat_bow * env) + Vector3.UP * (y_lift * env)
				p.pos[i] = pt
				bounds = bounds.expand(pt)
				var wm := lerpf(1.0, w_mult, env)
				p.half_left[i] = maxf(4.8, p.half_left[i] * wm)
				p.half_right[i] = maxf(4.8, p.half_right[i] * wm)
				p.floor_left[i] = maxf(4.6, p.floor_left[i] * wm)
				p.floor_right[i] = maxf(4.6, p.floor_right[i] * wm)
				p.rise_left[i] *= lerpf(1.0, rise_mult, env)
				p.rise_right[i] *= lerpf(1.0, rise_mult, env)
				p.tilt[i] += (-0.11 * dir) * env
			# Recompute smooth headings along the newly separated centerline.
			for i in range(1, p.n - 1):
				var s := float(i) * p.step
				if s <= start_guard or s >= p.length - end_guard:
					continue
				var d := p.pos[i + 1] - p.pos[i - 1]
				var flat := Vector2(d.x, d.z)
				if flat.length_squared() > 0.0001:
					flat = flat.normalized()
					p.ahead[i] = flat
					p.heading[i] = atan2(flat.x, -flat.y)
		else:
			# Non-split stretches: alternate distinct width & banking styles per piece!
			var style := posmod(hash(id) + p.index * 7, 4)
			var left_m := 1.0
			var right_m := 1.0
			var rise_m := 1.0
			var tilt_add := 0.0
			match style:
				0:  # Grand wide sweeping arena
					left_m = 1.52
					right_m = 1.52
					rise_m = 0.85
				1:  # Tight thrilling half-pipe bobsled chute
					left_m = 0.65
					right_m = 0.65
					rise_m = 1.62
				2:  # Banked sweeping bowl
					left_m = 1.22
					right_m = 1.22
					rise_m = 1.32
					tilt_add = 0.14 if (p.index % 2 == 0) else -0.14
				3:  # Asymmetric ridge (wide inside, tight banked wall outside)
					left_m = 1.44 if (p.index % 2 == 0) else 0.76
					right_m = 0.76 if (p.index % 2 == 0) else 1.44
					rise_m = 1.28
			for i in p.n:
				var s := float(i) * p.step
				if s <= start_guard or s >= p.length - end_guard:
					continue
				var u := (s - start_guard) / span
				var env := pow(sin(PI * u), 1.3)
				var lm := lerpf(1.0, left_m, env)
				var rm := lerpf(1.0, right_m, env)
				p.half_left[i] = clampf(p.half_left[i] * lm, 5.2, 20.0)
				p.half_right[i] = clampf(p.half_right[i] * rm, 5.2, 20.0)
				p.floor_left[i] = clampf(p.floor_left[i] * lm, 5.0, 19.5)
				p.floor_right[i] = clampf(p.floor_right[i] * rm, 5.0, 19.5)
				p.rise_left[i] *= lerpf(1.0, rise_m, env)
				p.rise_right[i] *= lerpf(1.0, rise_m, env)
				p.tilt[i] += tilt_add * env
