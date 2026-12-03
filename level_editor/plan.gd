extends RefCounted
## The level editor's course: one course in the planner's own format (art/courses/courses.json,
## format notes at its top), kept as the Dictionary JSON gives. tools/make_courses.mjs turns it
## into the data the game reads, so the editor never has a format of its own.
##
## Every change is made here, on that Dictionary. Joints are where pieces meet; a piece's line
## runs through its `points` from one joint to the next, ends set to the joints' heading and slope.

const PLANNER := "res://art/courses/courses.json"
const MORE := "res://tools/more_courses.json"
## Where the editor saves: one file a course, `{"courses": [course]}`. make_courses.mjs reads them
## after the others, and one replaces the course of the same id.
const SAVED := "res://tools/courses"
const RAD := PI / 180.0
## A new piece's length, and a landing's run in to the lap line (metres).
const NEW_LENGTH := 40.0
const LAND := 40.0
## How fast a launch carries you along, to work out its time (metres a second).
const LAUNCH_ALONG := 25.0
## The stages whose look (palette, scenery, sky) a course can wear.
const STAGES: Array[String] = ["shiverstone_peak", "glacial_pass", "beach", "aurora_highway", "underwater", "whale",
		"pirate_ship", "magic_castle"]

static var _planner := {}


# ---------------------------------------------------------------- files

static func abs_path(res: String) -> String:
	return ProjectSettings.globalize_path(res)


static func read_json(res_or_abs: String) -> Variant:
	var path := abs_path(res_or_abs) if res_or_abs.begins_with("res://") or res_or_abs.begins_with("user://") else res_or_abs
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return null
	return JSON.parse_string(text)


## The planner's file: its numbers and surfaces are shared by every course.
static func planner() -> Dictionary:
	if _planner.is_empty():
		var got: Variant = read_json(PLANNER)
		_planner = got if got is Dictionary else {"courses": [], "surfaces": {}, "numbers": {}}
	return _planner


static func gravity() -> float:
	var n: Dictionary = planner().get("numbers", {})
	return float(n["gravity"]["value"]) if n.has("gravity") else 19.0


## Every course make_courses.mjs would read, in its order: [{id, name, from, course}], `from`
## being "planner", "more" or "editor".
static func sources() -> Array:
	var out: Array = []
	for c: Dictionary in planner().get("courses", []):
		out.append({"id": str(c["id"]), "name": str(c.get("name", c["id"])), "from": "planner", "course": c})
	var more: Variant = read_json(MORE)
	if more is Dictionary:
		for c: Dictionary in more.get("courses", []):
			if not out.any(func(e: Dictionary) -> bool: return e["id"] == str(c["id"])):
				out.append({"id": str(c["id"]), "name": str(c.get("name", c["id"])), "from": "more", "course": c})
	var dir := DirAccess.open(abs_path(SAVED))
	if dir != null:
		var files := Array(dir.get_files()).filter(func(f: String) -> bool: return f.ends_with(".json"))
		files.sort()
		for f: String in files:
			var got: Variant = read_json(abs_path(SAVED).path_join(f))
			if not got is Dictionary:
				continue
			for c: Dictionary in got.get("courses", []):
				var entry := {"id": str(c["id"]), "name": str(c.get("name", c["id"])), "from": "editor", "course": c}
				var at := -1
				for k in out.size():
					if out[k]["id"] == entry["id"]:
						at = k
				if at >= 0:
					out[at] = entry
				else:
					out.append(entry)
	return out


static func save_path(id: String) -> String:
	return abs_path(SAVED).path_join(id + ".json")


static func save(c: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(abs_path(SAVED))
	var file := FileAccess.open(save_path(str(c["id"])), FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"courses": [c]}, " ", false) + "\n")
	file.close()
	return OK


## Surfaces a piece of this course may use: the planner's and the course's own.
static func surface_table(c: Dictionary) -> Dictionary:
	var out: Dictionary = (planner().get("surfaces", {}) as Dictionary).duplicate(true)
	out.merge(c.get("surfaces", {}), true)
	return out


static func stage_of(c: Dictionary) -> String:
	return str(c.get("stage", c["id"]))


# ---------------------------------------------------------------- reading a course

static func piece(c: Dictionary, id: String) -> Dictionary:
	for p: Dictionary in c["pieces"]:
		if str(p["id"]) == id:
			return p
	return {}


static func pieces_at(c: Dictionary, joint: String) -> Array:
	return (c["pieces"] as Array).filter(func(p: Dictionary) -> bool:
		return str(p["from"]["joint"]) == joint or str(p["to"]["joint"]) == joint)


static func dir(h: float) -> Vector2:
	return Vector2(sin(h * RAD), -cos(h * RAD))


static func right_of(h: float) -> Vector2:
	return Vector2(cos(h * RAD), sin(h * RAD))


static func vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func arr(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]


## One end of a piece: {pos, heading, slope} from its joint and its sideways offset there.
static func end_of(c: Dictionary, e: Dictionary) -> Dictionary:
	var j: Dictionary = c["joints"][str(e["joint"])]
	var h := float(j["heading"])
	var r := right_of(h)
	var o := float(e.get("offset", 0.0))
	var p := vec(j["pos"])
	return {"pos": Vector3(p.x + r.x * o, p.y, p.z + r.y * o), "heading": h, "slope": float(e.get("slope", j["slope"]))}


static func table(t: Variant, u: float) -> float:
	if not t is Array:
		return float(t)
	var rows: Array = t
	for i in range(1, rows.size()):
		if u <= float(rows[i][0]):
			var a: Array = rows[i - 1]
			var b: Array = rows[i]
			var span := float(b[0]) - float(a[0])
			var k := clampf((u - float(a[0])) / span, 0.0, 1.0) if span > 0.0 else 1.0
			return lerpf(float(a[1]), float(b[1]), k)
	return float(rows[rows.size() - 1][1])


## Cubic spline through (t, v) with both end slopes given (course_lib.mjs spline()).
class Spline extends RefCounted:
	var t := PackedFloat64Array()
	var v := PackedFloat64Array()
	var m := PackedFloat64Array()
	var h := PackedFloat64Array()

	func _init(ts: PackedFloat64Array, vs: PackedFloat64Array, m0: float, m1: float) -> void:
		t = ts
		v = vs
		var n := t.size()
		for i in n - 1:
			h.append(maxf(t[i + 1] - t[i], 0.0001))
		var a := PackedFloat64Array()
		var b := PackedFloat64Array()
		var cc := PackedFloat64Array()
		var d := PackedFloat64Array()
		a.resize(n)
		b.resize(n)
		cc.resize(n)
		d.resize(n)
		m.resize(n)
		for i in n:
			if i == 0:
				b[0] = 2.0 * h[0]
				cc[0] = h[0]
				d[0] = 6.0 * ((v[1] - v[0]) / h[0] - m0)
			elif i == n - 1:
				a[i] = h[i - 1]
				b[i] = 2.0 * h[i - 1]
				d[i] = 6.0 * (m1 - (v[i] - v[i - 1]) / h[i - 1])
			else:
				a[i] = h[i - 1]
				b[i] = 2.0 * (h[i - 1] + h[i])
				cc[i] = h[i]
				d[i] = 6.0 * ((v[i + 1] - v[i]) / h[i] - (v[i] - v[i - 1]) / h[i - 1])
		for i in range(1, n):
			var w := a[i] / b[i - 1]
			b[i] -= w * cc[i - 1]
			d[i] -= w * d[i - 1]
		m[n - 1] = d[n - 1] / b[n - 1]
		for i in range(n - 2, -1, -1):
			m[i] = (d[i] - cc[i] * m[i + 1]) / b[i]

	func at(x: float) -> float:
		var i := 0
		while i < t.size() - 2 and x > t[i + 1]:
			i += 1
		var A := (t[i + 1] - x) / h[i]
		var B := (x - t[i]) / h[i]
		return A * v[i] + B * v[i + 1] + ((A * A * A - A) * m[i] + (B * B * B - B) * m[i + 1]) * h[i] * h[i] / 6.0


## A piece's line, about every `step` metres seen from above: [{pos, heading (deg), hw, u}].
## The same curve the converter makes, without its metre-exact spacing.
static func line(c: Dictionary, p: Dictionary, step := 2.0) -> Array:
	var out: Array = []
	if str(p["type"]) == "launch":
		var A := arc(c, p)
		if A.is_empty():
			return out
		var count := 30
		for i in count + 1:
			var time := float(A["T"]) * i / count
			out.append({"pos": flight_point(A, time), "heading": float(A["heading"]), "hw": 2.0, "u": float(i) / count})
		return out
	var P: Array = p["points"]
	if P.size() < 2:
		return out
	var a := end_of(c, p["from"])
	var b := end_of(c, p["to"])
	var ts := PackedFloat64Array([0.0])
	var xs := PackedFloat64Array()
	var ys := PackedFloat64Array()
	var zs := PackedFloat64Array()
	for i in P.size():
		var q := vec(P[i])
		if i > 0:
			var r := vec(P[i - 1])
			ts.append(ts[i - 1] + maxf(Vector2(q.x - r.x, q.z - r.z).length(), 0.001))
		xs.append(q.x)
		ys.append(q.y)
		zs.append(q.z)
	var da := dir(float(a["heading"]))
	var db := dir(float(b["heading"]))
	var X := Spline.new(ts, xs, da.x, db.x)
	var Z := Spline.new(ts, zs, da.y, db.y)
	var Y := Spline.new(ts, ys, -tan(float(a["slope"]) * RAD), -tan(float(b["slope"]) * RAD))
	var T := ts[ts.size() - 1]
	var n := maxi(2, int(ceil(T / step)))
	for i in n + 1:
		var x := T * i / n
		out.append({"pos": Vector3(X.at(x), Y.at(x), Z.at(x)), "u": float(i) / n})
	for i in out.size():
		var q: Vector3 = out[maxi(0, i - 1)]["pos"]
		var r: Vector3 = out[mini(out.size() - 1, i + 1)]["pos"]
		out[i]["heading"] = atan2(r.x - q.x, -(r.z - q.z)) / RAD
		out[i]["hw"] = table(p.get("half_width", 6.0), float(out[i]["u"]))
	return out


## Seen-from-above length of a piece's line.
static func length_of(c: Dictionary, p: Dictionary) -> float:
	var pts := line(c, p, 1.0)
	var total := 0.0
	for i in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]["pos"]
		var b: Vector3 = pts[i]["pos"]
		total += Vector2(b.x - a.x, b.z - a.z).length()
	return total


## A launch's arc (course_lib.mjs arc()), or {} if it can't be worked out.
static func arc(c: Dictionary, p: Dictionary) -> Dictionary:
	if not c["joints"].has(str(p["from"]["joint"])) or not c["joints"].has(str(p["to"]["joint"])):
		return {}
	var g := gravity()
	var a := vec(c["joints"][str(p["from"]["joint"])]["pos"])
	var b := vec(c["joints"][str(p["to"]["joint"])]["pos"])
	var T := maxf(0.1, float(p.get("launch", {}).get("time", 1.0)))
	var dx := b.x - a.x
	var dz := b.z - a.z
	var D := Vector2(dx, dz).length()
	return {"from": a, "T": T, "vy": (b.y - a.y) / T + g * T / 2.0, "vh": D / T, "heading": atan2(dx, -dz) / RAD, "g": g}


static func flight_point(A: Dictionary, time: float) -> Vector3:
	var d := dir(float(A["heading"]))
	var along := float(A["vh"]) * time
	var from: Vector3 = A["from"]
	return from + Vector3(d.x * along, float(A["vy"]) * time - float(A["g"]) * time * time / 2.0, d.y * along)


## Where the lap runs, as piece ids in order (the first way of each split).
static func lap_ids(c: Dictionary) -> Array:
	var out: Array = []
	for step: Variant in c.get("lap", []):
		if step is String:
			out.append(step)
		else:
			var sp := split_of(c, str(step["split"]))
			if not sp.is_empty():
				out.append_array(sp["ways"][0]["pieces"])
	return out


static func split_of(c: Dictionary, id: String) -> Dictionary:
	for sp: Dictionary in c.get("splits", []):
		if str(sp["id"]) == id:
			return sp
	return {}


## The split and way a piece is on: [split id, way index], or ["", -1].
static func way_of(c: Dictionary, pid: String) -> Array:
	for sp: Dictionary in c.get("splits", []):
		for w in (sp["ways"] as Array).size():
			if (sp["ways"][w]["pieces"] as Array).has(pid):
				return [str(sp["id"]), w]
	return ["", -1]


## The list a piece's id sits in (the lap, a way's pieces or the start), or null.
static func list_holding(c: Dictionary, pid: String) -> Variant:
	if (c.get("lap", []) as Array).has(pid):
		return c["lap"]
	if (c.get("start", []) as Array).has(pid):
		return c["start"]
	var w := way_of(c, pid)
	if w[1] >= 0:
		return split_of(c, w[0])["ways"][w[1]]["pieces"]
	return null


## What's wrong that the converter won't say: [text].
static func checks(c: Dictionary) -> Array:
	var out: Array = []
	var lap: Array = c.get("lap", [])
	var line_joint := str(c.get("lap_line", {}).get("joint", ""))
	if lap.is_empty():
		out.append("no lap")
		return out
	var last: Variant = lap[lap.size() - 1]
	var end_joint := ""
	if last is String:
		var p := piece(c, last)
		end_joint = str(p["to"]["joint"]) if not p.is_empty() else ""
	else:
		end_joint = str(split_of(c, str(last["split"])).get("to", ""))
	if end_joint != line_joint:
		out.append("open")
	return out


# ---------------------------------------------------------------- names

static func new_joint_id(c: Dictionary) -> String:
	var k := 1
	while c["joints"].has("e%d" % k):
		k += 1
	return "e%d" % k


static func new_piece_id(c: Dictionary, base := "piece") -> String:
	var k := 1
	while not piece(c, "%s_%d" % [base, k]).is_empty():
		k += 1
	return "%s_%d" % [base, k]


# ---------------------------------------------------------------- changes

## Moves the ends of every piece at a joint to where the joint now puts them, bending each
## line's inside points along by the same amount, fading out towards its other end.
static func follow_joint(c: Dictionary, joint: String, before: Dictionary) -> void:
	var was := c.duplicate()
	was["joints"] = (c["joints"] as Dictionary).duplicate()
	was["joints"][joint] = before
	for p: Dictionary in pieces_at(c, joint):
		if str(p["type"]) == "launch" or not p.has("points"):
			continue
		var d0 := Vector3.ZERO
		var d1 := Vector3.ZERO
		if str(p["from"]["joint"]) == joint:
			d0 = (end_of(c, p["from"])["pos"] as Vector3) - (end_of(was, p["from"])["pos"] as Vector3)
		if str(p["to"]["joint"]) == joint:
			d1 = (end_of(c, p["to"])["pos"] as Vector3) - (end_of(was, p["to"])["pos"] as Vector3)
		_bend(p, d0, d1)
		_pin_ends(c, p)


static func _bend(p: Dictionary, d0: Vector3, d1: Vector3) -> void:
	var P: Array = p["points"]
	var along := PackedFloat64Array([0.0])
	for i in range(1, P.size()):
		var a := vec(P[i - 1])
		var b := vec(P[i])
		along.append(along[i - 1] + Vector2(b.x - a.x, b.z - a.z).length())
	var total := maxf(along[along.size() - 1], 0.001)
	for i in P.size():
		var t := along[i] / total
		var s := t * t * (3.0 - 2.0 * t)
		P[i] = arr(vec(P[i]) + d0 * (1.0 - s) + d1 * s)


## Puts a line's first and last points exactly on its joints.
static func _pin_ends(c: Dictionary, p: Dictionary) -> void:
	var P: Array = p["points"]
	P[0] = arr(end_of(c, p["from"])["pos"])
	P[P.size() - 1] = arr(end_of(c, p["to"])["pos"])


static func move_joint(c: Dictionary, joint: String, pos: Vector3) -> void:
	var before: Dictionary = (c["joints"][joint] as Dictionary).duplicate(true)
	c["joints"][joint]["pos"] = arr(pos)
	follow_joint(c, joint, before)


static func turn_joint(c: Dictionary, joint: String, heading: float) -> void:
	var before: Dictionary = (c["joints"][joint] as Dictionary).duplicate(true)
	c["joints"][joint]["heading"] = snappedf(heading, 0.01)
	follow_joint(c, joint, before)


## A joint's half width: every piece meeting it is widened or narrowed to match, ways side by
## side keeping their shares of it.
static func widen_joint(c: Dictionary, joint: String, half: float) -> void:
	half = maxf(half, 1.0)
	var before: Dictionary = (c["joints"][joint] as Dictionary).duplicate(true)
	var k := half / maxf(float(before["half_width"]), 0.01)
	c["joints"][joint]["half_width"] = snappedf(half, 0.01)
	for p: Dictionary in pieces_at(c, joint):
		if str(p["type"]) == "launch":
			continue
		for side: String in ["from", "to"]:
			if str(p[side]["joint"]) != joint:
				continue
			var e: Dictionary = p[side]
			if e.has("offset"):
				e["offset"] = snappedf(float(e["offset"]) * k, 0.001)
				set_end_width(p, side == "from", table(p.get("half_width", half), 0.0 if side == "from" else 1.0) * k)
			else:
				set_end_width(p, side == "from", half)
	follow_joint(c, joint, before)


static func set_end_width(p: Dictionary, at_start: bool, value: float) -> void:
	value = snappedf(value, 0.01)
	var t: Variant = p.get("half_width", value)
	if not t is Array:
		if is_equal_approx(float(t), value):
			return
		t = [[0, float(t)], [1, float(t)]]
	var rows: Array = t
	rows[0 if at_start else rows.size() - 1][1] = value
	p["half_width"] = rows


static func set_joint(c: Dictionary, joint: String, key: String, value: float) -> void:
	match key:
		"x", "y", "z":
			var pos := vec(c["joints"][joint]["pos"])
			pos[["x", "y", "z"].find(key)] = value
			move_joint(c, joint, pos)
		"heading":
			turn_joint(c, joint, value)
		"half_width":
			widen_joint(c, joint, value)
		"slope":
			c["joints"][joint]["slope"] = snappedf(value, 0.01)


## The piece's Length, Turn and Drop as the editor shows them.
static func measure(c: Dictionary, p: Dictionary) -> Dictionary:
	var a := end_of(c, p["from"])
	var b := end_of(c, p["to"])
	# the turn is added up along the line, so a hairpin reads as 180, not -180
	var pts := line(c, p, 1.0)
	var turn := 0.0
	for i in range(1, pts.size()):
		turn += wrapf(float(pts[i]["heading"]) - float(pts[i - 1]["heading"]), -180.0, 180.0)
	if absf(turn - wrapf(float(b["heading"]) - float(a["heading"]), -180.0, 180.0)) < 20.0:
		turn = wrapf(float(b["heading"]) - float(a["heading"]), -180.0, 180.0)
	return {"length": length_of(c, p), "turn": turn,
			"drop": (a["pos"] as Vector3).y - (b["pos"] as Vector3).y}


## Lays a piece out again as one even bend from its start: `length` metres seen from above,
## turning `turn` degrees and dropping `drop` metres. Its end joint moves to suit, and the
## pieces beyond it bend to follow.
static func relay(c: Dictionary, p: Dictionary, length: float, turn: float, drop: float) -> void:
	length = maxf(length, 2.0)
	var a := end_of(c, p["from"])
	var start: Vector3 = a["pos"]
	var h0 := float(a["heading"])
	var to_joint := str(p["to"]["joint"])
	var j: Dictionary = c["joints"][to_joint]
	var before: Dictionary = j.duplicate(true)
	var count := maxi(3, int(round(length / 7.0)))
	var pts: Array = []
	var s0 := tan(float(a["slope"]) * RAD)
	var s1 := tan(float(j["slope"]) * RAD)
	for i in count + 1:
		var t := float(i) / count
		var flat := _arc_point(h0, turn, length, t)
		pts.append(Vector3(start.x + flat.x, start.y - _hermite_drop(t, drop, s0 * length, s1 * length), start.z + flat.y))
	var end_pos: Vector3 = pts[count]
	var h1 := h0 + turn
	var o := float(p["to"].get("offset", 0.0))
	var r := right_of(h1)
	j["pos"] = arr(end_pos - Vector3(r.x * o, 0.0, r.y * o))
	j["heading"] = snappedf(h1, 0.01)
	p["points"] = pts.map(func(v: Vector3) -> Array: return arr(v))
	_pin_ends(c, p)
	for q: Dictionary in pieces_at(c, to_joint):
		if q != p and str(q["type"]) != "launch" and q.has("points"):
			var was := c.duplicate()
			was["joints"] = (c["joints"] as Dictionary).duplicate()
			was["joints"][to_joint] = before
			var d0 := Vector3.ZERO
			var d1 := Vector3.ZERO
			if str(q["from"]["joint"]) == to_joint:
				d0 = (end_of(c, q["from"])["pos"] as Vector3) - (end_of(was, q["from"])["pos"] as Vector3)
			if str(q["to"]["joint"]) == to_joint:
				d1 = (end_of(c, q["to"])["pos"] as Vector3) - (end_of(was, q["to"])["pos"] as Vector3)
			_bend(q, d0, d1)
			_pin_ends(c, q)


static func _arc_point(h0: float, turn: float, length: float, t: float) -> Vector2:
	var f := dir(h0)
	var r := right_of(h0)
	if absf(turn) < 0.01:
		return f * length * t
	var R := length / (turn * RAD)
	var ang := turn * RAD * t
	return f * R * sin(ang) + r * R * (1.0 - cos(ang))


## Height fallen by t along a run that drops `drop` in all, leaving at slope s0 and arriving at
## s1 (both as metres fallen over the whole run).
static func _hermite_drop(t: float, drop: float, s0: float, s1: float) -> float:
	var t2 := t * t
	var t3 := t2 * t
	return (-2.0 * t3 + 3.0 * t2) * drop + (t3 - 2.0 * t2 + t) * s0 + (t3 - t2) * s1


static func move_point(c: Dictionary, p: Dictionary, i: int, pos: Vector3) -> void:
	var P: Array = p["points"]
	if i <= 0 or i >= P.size() - 1:
		return
	P[i] = arr(pos)


## Adds a point in the middle of the longest gap, on the curve. Returns its number.
static func add_point(c: Dictionary, p: Dictionary) -> int:
	var P: Array = p["points"]
	var best := 0
	var most := -1.0
	for i in P.size() - 1:
		var gap := vec(P[i]).distance_to(vec(P[i + 1]))
		if gap > most:
			most = gap
			best = i
	var pts := line(c, p, 0.5)
	var mid := (vec(P[best]) + vec(P[best + 1])) * 0.5
	var near := mid
	var closest := INF
	for q: Dictionary in pts:
		var d := (q["pos"] as Vector3).distance_to(mid)
		if d < closest:
			closest = d
			near = q["pos"]
	P.insert(best + 1, arr(near))
	return best + 1


static func remove_point(p: Dictionary, i: int) -> void:
	var P: Array = p["points"]
	if i > 0 and i < P.size() - 1:
		P.remove_at(i)


## A plain piece from an open end: `length` metres straight on at the joint's slope. Its look is
## copied from the piece before. Returns the new piece.
static func extend(c: Dictionary, from_piece: Dictionary) -> Dictionary:
	var joint := str(from_piece["to"]["joint"])
	var j: Dictionary = c["joints"][joint]
	var id := new_piece_id(c)
	var next_joint := new_joint_id(c)
	var h := float(j["heading"])
	var slope := float(j["slope"])
	c["joints"][next_joint] = {"pos": [0, 0, 0], "heading": h, "slope": slope, "half_width": j["half_width"]}
	var p := _style_of(from_piece)
	p["id"] = id
	p["type"] = "slide"
	p["from"] = {"joint": joint}
	p["to"] = {"joint": next_joint}
	p["half_width"] = j["half_width"]
	p["checkpoints"] = []
	p["points"] = [j["pos"], j["pos"]]
	(c["pieces"] as Array).append(p)
	relay(c, p, NEW_LENGTH, 0.0, tan(slope * RAD) * NEW_LENGTH)
	var list: Variant = list_holding(c, str(from_piece["id"]))
	var holder: Array = list if list != null else c["lap"]
	var w := way_of(c, str(from_piece["id"]))
	if w[1] >= 0:
		holder = c["lap"]
		var at := _lap_index_of_split(c, w[0])
		c["lap"].insert(at + 1, id)
	else:
		holder.insert(holder.find(str(from_piece["id"])) + 1, id)
	return p


static func _lap_index_of_split(c: Dictionary, split_id: String) -> int:
	var lap: Array = c["lap"]
	for i in lap.size():
		if lap[i] is Dictionary and str(lap[i]["split"]) == split_id:
			return i
	return lap.size() - 1


## Everything about how a piece looks and behaves, but not where it is.
static func _style_of(p: Dictionary) -> Dictionary:
	var out := {}
	for key: String in ["surface", "bank", "profile", "profile_numbers", "bank_side", "edge_left", "edge_right"]:
		if p.has(key):
			out[key] = p[key].duplicate(true) if p[key] is Dictionary or p[key] is Array else p[key]
	if not out.has("surface"):
		out["surface"] = "slide"
	return out


## Cuts a piece in two at the middle, with a new joint there. Returns the second half.
static func cut(c: Dictionary, p: Dictionary, at_u: float = 0.5) -> Dictionary:
	if str(p["type"]) == "launch":
		return {}
	var pts := line(c, p, 0.5)
	var mid_idx := clampi(int(round(clampf(at_u, 0.05, 0.95) * float(pts.size() - 1))), 1, maxi(1, pts.size() - 2))
	var mid: Dictionary = pts[mid_idx]
	var u := float(mid["u"])
	var joint := new_joint_id(c)
	var b_pos: Vector3 = mid["pos"]
	var q: Vector3 = pts[maxi(0, mid_idx - 1)]["pos"]
	var r: Vector3 = pts[mini(pts.size() - 1, mid_idx + 1)]["pos"]
	var slope := atan2(q.y - r.y, Vector2(r.x - q.x, r.z - q.z).length()) / RAD
	var hw := table(p.get("half_width", 6.0), u)
	c["joints"][joint] = {"pos": arr(b_pos), "heading": snappedf(float(mid["heading"]), 0.01), "slope": snappedf(slope, 0.01),
			"half_width": snappedf(hw, 0.01)}
	var second: Dictionary = p.duplicate(true)
	second["id"] = new_piece_id(c, str(p["id"]))
	second["from"] = {"joint": joint}
	p["to"] = {"joint": joint}
	# points: each half keeps the ones on its side of the cut
	var P: Array = p["points"]
	var along := PackedFloat64Array([0.0])
	for i in range(1, P.size()):
		along.append(along[i - 1] + Vector2(vec(P[i]).x - vec(P[i - 1]).x, vec(P[i]).z - vec(P[i - 1]).z).length())
	var total := maxf(along[along.size() - 1], 0.001)
	var first_pts: Array = []
	var second_pts: Array = [arr(b_pos)]
	for i in P.size():
		var share := along[i] / total
		if share < u - 0.05:
			first_pts.append(P[i])
		elif share > u + 0.05:
			second_pts.append(P[i])
	first_pts.append(arr(b_pos))
	if second_pts.size() < 2:
		second_pts.append(second["points"][second["points"].size() - 1])
	p["points"] = first_pts
	second["points"] = second_pts
	_split_table(p, second, u)
	for key: String in ["bubbles", "relief", "obstacles", "jumps", "pads", "features"]:
		_split_rows(p, second, key, "at", u)
	for key: String in ["roof", "patches"]:
		_split_spans(p, second, key, u)
	_split_shares(p, second, "checkpoints", u)
	second.erase("waves")
	if str(second.get("type", "")) == "wave":
		second["type"] = "slide"
	second.erase("set_piece")
	(c["pieces"] as Array).insert((c["pieces"] as Array).find(p) + 1, second)
	var list: Variant = list_holding(c, str(p["id"]))
	if list != null:
		(list as Array).insert((list as Array).find(str(p["id"])) + 1, str(second["id"]))
	_pin_ends(c, p)
	_pin_ends(c, second)
	return second


static func _split_table(a: Dictionary, b: Dictionary, u: float) -> void:
	var t: Variant = a.get("half_width", 6.0)
	if not t is Array:
		return
	var mid := table(t, u)
	var first: Array = [[0, table(t, 0.0)]]
	var second: Array = [[0, mid]]
	for row: Array in t:
		var at := float(row[0])
		if at > 0.0 and at < u:
			first.append([snappedf(at / u, 0.0001), row[1]])
		elif at > u and at < 1.0:
			second.append([snappedf((at - u) / (1.0 - u), 0.0001), row[1]])
	first.append([1, mid])
	second.append([1, table(t, 1.0)])
	a["half_width"] = first
	b["half_width"] = second


static func _split_rows(a: Dictionary, b: Dictionary, key: String, field: String, u: float) -> void:
	if not a.has(key) or not a[key] is Array:
		return
	var first: Array = []
	var second: Array = []
	for row: Variant in a[key]:
		if not row is Dictionary or not row.has(field):
			first.append(row)
			continue
		var at := float(row[field])
		var copy: Dictionary = row.duplicate(true)
		if at < u:
			copy[field] = snappedf(at / u, 0.0001)
			first.append(copy)
		else:
			copy[field] = snappedf((at - u) / (1.0 - u), 0.0001)
			second.append(copy)
	a[key] = first
	b[key] = second


static func _split_spans(a: Dictionary, b: Dictionary, key: String, u: float) -> void:
	if not a.has(key) or not a[key] is Array:
		return
	var first: Array = []
	var second: Array = []
	for row: Variant in a[key]:
		if not row is Dictionary:
			continue
		var f := float(row.get("from", 0.0))
		var t := float(row.get("to", 1.0))
		if f < u:
			var copy: Dictionary = row.duplicate(true)
			copy["from"] = snappedf(f / u, 0.0001)
			copy["to"] = snappedf(minf(t, u) / u, 0.0001)
			first.append(copy)
		if t > u:
			var copy: Dictionary = row.duplicate(true)
			copy["from"] = snappedf(maxf(f - u, 0.0) / (1.0 - u), 0.0001)
			copy["to"] = snappedf((t - u) / (1.0 - u), 0.0001)
			second.append(copy)
	a[key] = first
	b[key] = second


static func _split_shares(a: Dictionary, b: Dictionary, key: String, u: float) -> void:
	if not a.has(key) or not a[key] is Array:
		return
	var first: Array = []
	var second: Array = []
	for x: Variant in a[key]:
		var at := float(x)
		if at < u:
			first.append(snappedf(at / u, 0.0001))
		else:
			second.append(snappedf((at - u) / (1.0 - u), 0.0001))
	a[key] = first
	b[key] = second


## The piece that carries on from this one (sharing its end joint and nothing else meeting
## there), or {}.
static func next_of(c: Dictionary, p: Dictionary) -> Dictionary:
	var joint := str(p["to"]["joint"])
	var at := pieces_at(c, joint)
	if at.size() != 2 or str(p["type"]) == "launch" or p["to"].has("offset"):
		return {}
	for q: Dictionary in at:
		if q != p and str(q["from"]["joint"]) == joint and str(q["type"]) != "launch" and not q["from"].has("offset"):
			if list_holding(c, str(q["id"])) == list_holding(c, str(p["id"])):
				return q
	return {}


## Joins a piece with the one after it into one, taking the joint between them away.
static func join_next(c: Dictionary, p: Dictionary) -> bool:
	var q := next_of(c, p)
	if q.is_empty():
		return false
	var la := length_of(c, p)
	var lb := length_of(c, q)
	var u := la / maxf(la + lb, 0.001)
	var joint := str(p["to"]["joint"])
	var P: Array = p["points"]
	var Q: Array = q["points"]
	p["points"] = P.slice(0, P.size()) + Q.slice(1, Q.size())
	var wa: Variant = p.get("half_width", 6.0)
	var wb: Variant = q.get("half_width", 6.0)
	if not (wa is float and wb is float and is_equal_approx(float(wa), float(wb))):
		var rows: Array = []
		for row: Array in (wa if wa is Array else [[0, wa], [1, wa]]):
			rows.append([snappedf(float(row[0]) * u, 0.0001), row[1]])
		for row: Array in (wb if wb is Array else [[0, wb], [1, wb]]):
			if float(row[0]) > 0.0:
				rows.append([snappedf(u + float(row[0]) * (1.0 - u), 0.0001), row[1]])
		p["half_width"] = rows
	for key: String in ["bubbles", "relief", "obstacles", "jumps", "pads"]:
		_join_rows(p, q, key, "at", u)
	for key: String in ["roof", "patches"]:
		_join_spans(p, q, key, u)
	var cps: Array = []
	for x: Variant in p.get("checkpoints", []):
		cps.append(snappedf(float(x) * u, 0.0001))
	for x: Variant in q.get("checkpoints", []):
		cps.append(snappedf(u + float(x) * (1.0 - u), 0.0001))
	p["checkpoints"] = cps
	p["to"] = q["to"].duplicate(true)
	(c["pieces"] as Array).erase(q)
	var list: Variant = list_holding(c, str(q["id"]))
	if list != null:
		(list as Array).erase(str(q["id"]))
	c["joints"].erase(joint)
	_pin_ends(c, p)
	return true


static func _join_rows(a: Dictionary, b: Dictionary, key: String, field: String, u: float) -> void:
	var out: Array = []
	for row: Variant in a.get(key, []):
		if row is Dictionary and row.has(field):
			var copy: Dictionary = row.duplicate(true)
			copy[field] = snappedf(float(row[field]) * u, 0.0001)
			out.append(copy)
		else:
			out.append(row)
	for row: Variant in b.get(key, []):
		if row is Dictionary and row.has(field):
			var copy: Dictionary = row.duplicate(true)
			copy[field] = snappedf(u + float(row[field]) * (1.0 - u), 0.0001)
			out.append(copy)
	if not out.is_empty():
		a[key] = out


static func _join_spans(a: Dictionary, b: Dictionary, key: String, u: float) -> void:
	var out: Array = []
	for row: Variant in a.get(key, []):
		var copy: Dictionary = row.duplicate(true)
		copy["from"] = snappedf(float(row.get("from", 0.0)) * u, 0.0001)
		copy["to"] = snappedf(float(row.get("to", 1.0)) * u, 0.0001)
		out.append(copy)
	for row: Variant in b.get(key, []):
		var copy: Dictionary = row.duplicate(true)
		copy["from"] = snappedf(u + float(row.get("from", 0.0)) * (1.0 - u), 0.0001)
		copy["to"] = snappedf(u + float(row.get("to", 1.0)) * (1.0 - u), 0.0001)
		out.append(copy)
	if not out.is_empty():
		a[key] = out


## Takes away the last piece of the lap (and any joint nothing meets any more).
static func remove_last(c: Dictionary) -> bool:
	var lap: Array = c["lap"]
	if lap.size() < 2 or not lap[lap.size() - 1] is String:
		return false
	var pid := str(lap[lap.size() - 1])
	var p := piece(c, pid)
	lap.remove_at(lap.size() - 1)
	(c["pieces"] as Array).erase(p)
	_drop_lonely_joints(c)
	return true


static func _drop_lonely_joints(c: Dictionary) -> void:
	var line_joint := str(c.get("lap_line", {}).get("joint", ""))
	for j: String in (c["joints"] as Dictionary).keys():
		if j != line_joint and pieces_at(c, j).is_empty() and not (c.get("splits", []) as Array).any(
				func(sp: Dictionary) -> bool: return str(sp["from"]) == j or str(sp["to"]) == j):
			c["joints"].erase(j)


## Turns a plain lap piece into a split: two ways side by side, bowing apart in the middle.
static func make_split(c: Dictionary, p: Dictionary, swing := 8.0) -> String:
	var lap: Array = c["lap"]
	var at := lap.find(str(p["id"]))
	if at < 0 or str(p["type"]) == "launch" or p["from"].has("offset") or p["to"].has("offset"):
		return ""
	var S := str(p["from"]["joint"])
	var R := str(p["to"]["joint"])
	var ws := float(c["joints"][S]["half_width"])
	var wr := float(c["joints"][R]["half_width"])
	var pts := line(c, p, 1.0)
	var k := 1
	while not split_of(c, "split_%d" % k).is_empty():
		k += 1
	var sid := "split_%d" % k
	var ways: Array = []
	for i in 2:
		var sgn := -1.0 if i == 0 else 1.0
		var wp := _style_of(p)
		wp["id"] = "%s_%s" % [sid, "a" if i == 0 else "b"]
		wp["type"] = "slide"
		wp["from"] = {"joint": S, "offset": snappedf(sgn * ws / 2.0, 0.001)}
		wp["to"] = {"joint": R, "offset": snappedf(sgn * wr / 2.0, 0.001)}
		wp["half_width"] = [[0, snappedf(ws / 2.0, 0.01)], [1, snappedf(wr / 2.0, 0.01)]] if not is_equal_approx(ws, wr) else snappedf(ws / 2.0, 0.01)
		wp["checkpoints"] = [0.4, 0.6]
		var out: Array = []
		var picks := clampi(int(pts.size() / 8), 2, 6)
		for n in picks + 1:
			var q: Dictionary = pts[int(round(float(n) / picks * (pts.size() - 1)))]
			var u := float(q["u"])
			var r := right_of(float(q["heading"]))
			var side := sgn * (table(wp["half_width"], u) + swing * pow(sin(PI * u), 2.0))
			var pos: Vector3 = q["pos"]
			out.append(arr(pos + Vector3(r.x * side, 0.0, r.y * side)))
		wp["points"] = out
		(c["pieces"] as Array).insert((c["pieces"] as Array).find(p) + i, wp)
		ways.append({"id": "a" if i == 0 else "b", "pieces": [wp["id"]], "risk": "safe"})
	(c["pieces"] as Array).erase(p)
	if not c.has("splits"):
		c["splits"] = []
	(c["splits"] as Array).append({"id": sid, "from": S, "to": R, "ways": ways})
	lap[at] = {"split": sid}
	for wp_id: String in [ways[0]["pieces"][0], ways[1]["pieces"][0]]:
		_pin_ends(c, piece(c, wp_id))
	return sid


## Back to one piece: the first way's line, brought into the middle.
static func unsplit(c: Dictionary, sid: String) -> String:
	var sp := split_of(c, sid)
	if sp.is_empty() or sp["ways"][0]["pieces"].size() != 1:
		return ""
	var first := piece(c, str(sp["ways"][0]["pieces"][0]))
	var p := _style_of(first)
	p["id"] = new_piece_id(c, sid)
	p["type"] = "slide"
	p["from"] = {"joint": str(sp["from"])}
	p["to"] = {"joint": str(sp["to"])}
	p["half_width"] = c["joints"][str(sp["from"])]["half_width"]
	set_end_width(p, false, float(c["joints"][str(sp["to"])]["half_width"]))
	p["checkpoints"] = []
	var a: Vector3 = end_of(c, p["from"])["pos"]
	var b: Vector3 = end_of(c, p["to"])["pos"]
	p["points"] = [arr(a), arr(a.lerp(b, 0.5)), arr(b)]
	var lap: Array = c["lap"]
	for i in lap.size():
		if lap[i] is Dictionary and str(lap[i]["split"]) == sid:
			lap[i] = p["id"]
	var at := (c["pieces"] as Array).find(first)
	for way: Dictionary in sp["ways"]:
		for wid: String in way["pieces"]:
			(c["pieces"] as Array).erase(piece(c, wid))
	(c["pieces"] as Array).insert(clampi(at, 0, (c["pieces"] as Array).size()), p)
	(c["splits"] as Array).erase(sp)
	var m := measure(c, p)
	relay(c, p, float(m["length"]), float(m["turn"]), float(m["drop"]))
	_pin_ends(c, p)
	return str(p["id"])


## Moves the starting platform, drop-in slip road, and lap line to any spot along the track.
## If `at_u` is in the middle of a lap piece, splits that piece cleanly at `at_u` first.
static func move_start_to(c: Dictionary, pid: String, at_u: float = 0.0) -> bool:
	var p := piece(c, pid)
	if p.is_empty():
		return false
	var lap: Array = c.get("lap", [])
	var target_p := p
	var lap_idx := lap.find(pid)
	if lap_idx < 0:
		return false
	if at_u > 0.08 and at_u < 0.92 and str(p.get("type", "slide")) != "launch":
		var second := cut(c, p, at_u)
		if not second.is_empty():
			target_p = second
			lap_idx = lap.find(str(second["id"]))
	var target_joint := str(target_p["from"]["joint"])
	if not (c["joints"] as Dictionary).has(target_joint):
		return false
	# Rotate the lap array if the track is a closed loop so target_p becomes lap[0]
	var old_line := str(c.get("lap_line", {}).get("joint", ""))
	if lap_idx > 0 and lap.size() > 1:
		var last_step: Variant = lap[lap.size() - 1]
		var last_to := ""
		if last_step is String:
			var lp := piece(c, str(last_step))
			if not lp.is_empty():
				last_to = str(lp["to"]["joint"])
		if last_to == old_line and old_line != "":
			c["lap"] = lap.slice(lap_idx) + lap.slice(0, lap_idx)
	c["lap_line"] = {"joint": target_joint}

	# Relocate starting platform + drop-in slip road cleanly into target_joint's local frame
	var mj: Dictionary = c["joints"][target_joint]
	var m_pos := vec(mj["pos"])
	var m_head := float(mj.get("heading", 0.0))
	var m_slope := clampf(float(mj.get("slope", 12.0)), 4.0, 28.0)
	var m_hw := clampf(float(mj.get("half_width", 12.0)), 6.0, 20.0)
	var fwd := dir(m_head)
	var right := right_of(m_head)
	var R := 34.0
	var side := -1.0
	var slip: Array = []
	for i in 9:
		var a := (1.0 - float(i) / 8.0) * PI * 0.5
		var local_right := side * R * (1.0 - cos(a))
		var local_back := R * sin(a)
		var local_y := local_back * tan(maxf(m_slope, 10.0) * RAD)
		var wp := Vector3(
			m_pos.x + right.x * local_right - fwd.x * local_back,
			m_pos.y + local_y,
			m_pos.z + right.y * local_right - fwd.y * local_back
		)
		slip.append(arr(wp))
	var s0 := vec(slip[0])
	var start_heading := fposmod(m_head - 90.0 * side, 360.0)
	var p1_pos := Vector3(s0.x, s0.y + 1.6, s0.z)
	var p0_pos := Vector3(s0.x + right.x * (12.0 * side), s0.y + 1.6, s0.z + right.y * (12.0 * side))
	var pmid_pos := p0_pos.lerp(p1_pos, 0.5)

	var joints: Dictionary = c["joints"]
	joints["D0"] = {"pos": arr(s0), "heading": snappedf(start_heading, 0.01), "slope": 1, "half_width": 9}
	joints["P1"] = {"pos": arr(p1_pos), "heading": snappedf(start_heading, 0.01), "slope": 0, "half_width": 9}
	joints["P0"] = {"pos": arr(p0_pos), "heading": snappedf(start_heading, 0.01), "slope": 0, "half_width": 9}

	var plat := piece(c, "platform")
	var drop := piece(c, "drop_in")
	var flat := {"profile": "flat", "profile_numbers": {"start": {"cross_deg": 0, "side_height": 0, "curve": 2},
			"middle": {"cross_deg": 0, "side_height": 0, "curve": 2}, "end": {"cross_deg": 0, "side_height": 0, "curve": 2}}}
	if plat.is_empty():
		plat = {"id": "platform", "type": "start", "surface": "ledge", "from": {"joint": "P0"}, "to": {"joint": "P1"},
				"half_width": 9, "once": true, "checkpoints": [], "points": [arr(p0_pos), arr(pmid_pos), arr(p1_pos)]}
		plat.merge(flat.duplicate(true))
		(c["pieces"] as Array).insert(0, plat)
	else:
		plat["from"] = {"joint": "P0"}
		plat["to"] = {"joint": "P1"}
		plat["points"] = [arr(p0_pos), arr(pmid_pos), arr(p1_pos)]
	if drop.is_empty():
		drop = {"id": "drop_in", "type": "slide", "surface": "slide", "from": {"joint": "D0"}, "to": {"joint": target_joint},
				"half_width": [[0, 9], [1, m_hw]], "bank": {"gain": 0, "max_deg": 0}, "once": true, "checkpoints": [], "points": slip}
		drop.merge(flat.duplicate(true))
		(c["pieces"] as Array).insert(1, drop)
	else:
		drop["from"] = {"joint": "D0"}
		drop["to"] = {"joint": target_joint}
		drop["half_width"] = [[0, 9], [1, m_hw]]
		drop["points"] = slip
	c["start"] = ["platform", "drop_in"]
	return true


## Turns a solid lap piece into a Break / Jump Gap (a launch arc across open air), or turns a
## launch gap back into solid track between its two joints.
static func toggle_gap(c: Dictionary, p: Dictionary) -> void:
	if p.is_empty():
		return
	var a := end_of(c, p["from"])
	var b := end_of(c, p["to"])
	if str(p["type"]) == "launch":
		p["type"] = "slide"
		p["surface"] = "slide"
		p.erase("launch")
		var pa: Vector3 = a["pos"]
		var pb: Vector3 = b["pos"]
		var pts: Array = []
		for i in 5:
			pts.append(arr(pa.lerp(pb, float(i) / 4.0)))
		p["points"] = pts
		var hw := float(c["joints"][str(p["from"]["joint"])].get("half_width", 9.0))
		p["half_width"] = [[0, hw], [1, hw]]
		p["bank"] = {"gain": 0, "max_deg": 0}
		p["edges"] = {"left": "wall", "right": "wall"}
	else:
		var flat := Vector2((b["pos"] as Vector3).x - (a["pos"] as Vector3).x, (b["pos"] as Vector3).z - (a["pos"] as Vector3).z).length()
		var time := clampf(flat / LAUNCH_ALONG, 0.7, 5.0)
		p["type"] = "launch"
		p["launch"] = {"how": "catapult", "time": snappedf(time, 0.01)}
		p["checkpoints"] = [0, 1]
		for k: String in ["points", "surface", "half_width", "bank", "edges", "profile", "profile_numbers", "waves", "bubbles", "pads", "set_piece", "set_place", "features", "props"]:
			p.erase(k)


## Closes an open lap: a launch from its end up to a new landing behind the lap line, and a
## straight run from there onto the line.
static func close_loop(c: Dictionary) -> bool:
	if not checks(c).has("open"):
		return false
	var lap: Array = c["lap"]
	var last: Variant = lap[lap.size() - 1]
	if not last is String:
		return false
	var end_joint := str(piece(c, last)["to"]["joint"])
	var line_joint := str(c["lap_line"]["joint"])
	var M: Dictionary = c["joints"][line_joint]
	var m_pos := vec(M["pos"])
	var h := float(M["heading"])
	var d := dir(h)
	var rise := tan(float(M["slope"]) * RAD) * LAND
	var landing := new_joint_id(c)
	c["joints"][landing] = {"pos": arr(m_pos - Vector3(d.x, 0.0, d.y) * LAND + Vector3.UP * rise), "heading": h,
			"slope": M["slope"], "half_width": M["half_width"]}
	var e := vec(c["joints"][end_joint]["pos"])
	var l_pos := vec(c["joints"][landing]["pos"])
	var flat := Vector2(l_pos.x - e.x, l_pos.z - e.z).length()
	var time := clampf(flat / LAUNCH_ALONG, 1.2, 6.0)
	var launch_id := new_piece_id(c, "launch")
	(c["pieces"] as Array).append({"id": launch_id, "type": "launch", "from": {"joint": end_joint}, "to": {"joint": landing},
			"launch": {"how": "catapult", "time": snappedf(time, 0.01)}, "checkpoints": [0, 1]})
	var land_id := new_piece_id(c, "land")
	var land := _style_of(piece(c, last))
	land["id"] = land_id
	land["type"] = "slide"
	land["from"] = {"joint": landing}
	land["to"] = {"joint": line_joint}
	land["half_width"] = M["half_width"]
	land["checkpoints"] = [0.5]
	land["points"] = [arr(l_pos), arr(l_pos.lerp(m_pos, 0.5)), arr(m_pos)]
	(c["pieces"] as Array).append(land)
	lap.append(launch_id)
	lap.append(land_id)
	return true


## A new course: the start (a platform and a slip road onto the lap line, as
## tools/make_more_courses.mjs makes them) and one plain piece to build on from.
static func blank(id: String, name: String, stage: String) -> Dictionary:
	var k := 1.0
	var R := 34.0
	var side := -k
	var slip: Array = []
	for i in 9:
		var a := (1.0 - i / 8.0) * PI / 2.0
		var zz := R * sin(a)
		slip.append([snappedf(side * R * (1.0 - cos(a)), 0.0001), snappedf(zz * tan(13.0 * RAD), 0.0001), snappedf(zz, 0.0001)])
	var s0: Array = slip[0]
	var heading := -90.0 * side
	var joints := {
		"M": {"pos": [0, 0, 0], "heading": 0, "slope": 12, "half_width": 12, "progress": 0},
		"D0": {"pos": s0, "heading": heading, "slope": 1, "half_width": 9},
		"P1": {"pos": [s0[0], snappedf(float(s0[1]) + 1.6, 0.0001), s0[2]], "heading": heading, "slope": 0, "half_width": 9},
		"P0": {"pos": [snappedf(float(s0[0]) + 12.0 * side, 0.0001), snappedf(float(s0[1]) + 1.6, 0.0001), s0[2]], "heading": heading, "slope": 0, "half_width": 9},
	}
	var flat := {"profile": "flat", "profile_numbers": {"start": {"cross_deg": 0, "side_height": 0, "curve": 2},
			"middle": {"cross_deg": 0, "side_height": 0, "curve": 2}, "end": {"cross_deg": 0, "side_height": 0, "curve": 2}}}
	var platform := {"id": "platform", "type": "start", "surface": "ledge", "from": {"joint": "P0"}, "to": {"joint": "P1"}, "half_width": 9,
			"once": true, "checkpoints": [], "points": [joints["P0"]["pos"], [snappedf(float(s0[0]) + 6.0 * side, 0.0001), joints["P1"]["pos"][1], s0[2]], joints["P1"]["pos"]]}
	platform.merge(flat.duplicate(true))
	var drop_in := {"id": "drop_in", "type": "slide", "surface": "slide", "from": {"joint": "D0"}, "to": {"joint": "M"},
			"half_width": [[0, 9], [1, 12]], "bank": {"gain": 0, "max_deg": 0}, "once": true, "checkpoints": [], "points": slip}
	drop_in.merge(flat.duplicate(true))
	var first := {"id": "piece_1", "type": "slide", "surface": "slide", "from": {"joint": "M"}, "to": {"joint": "e1"},
			"half_width": 12, "bank": {"gain": 0, "max_deg": 0}, "checkpoints": [], "points": [[0, 0, 0], [0, 0, 0]]}
	first.merge(flat.duplicate(true))
	joints["e1"] = {"pos": [0, 0, 0], "heading": 0, "slope": 12, "half_width": 12}
	var c := {"id": id, "name": name, "stage": stage, "playable": true, "laps": 3, "variety": false, "joints": joints,
			"surfaces": {"ledge": {"walk": true, "friction": 0.8, "brake": 0.35, "foot_grip": 1, "look": "snow"}},
			"pieces": [platform, drop_in, first], "splits": [], "lap": ["piece_1"], "start": ["platform", "drop_in"],
			"lap_line": {"joint": "M"}}
	relay(c, first, 80.0, 0.0, tan(12.0 * RAD) * 80.0)
	return c


## Each lap joint's share of a lap, from the converter's seconds for each piece (as
## tools/make_more_courses.mjs works them out). `seconds` is {piece id: seconds}.
static func set_progress(c: Dictionary, seconds: Dictionary) -> void:
	var at := {}
	var t := 0.0
	for step: Variant in c.get("lap", []):
		if step is String:
			var p := piece(c, step)
			if p.is_empty():
				continue
			at[str(p["from"]["joint"])] = t
			t += float(seconds.get(step, 0.0))
		else:
			var sp := split_of(c, str(step["split"]))
			if sp.is_empty():
				continue
			at[str(sp["from"])] = t
			var sum := 0.0
			for way: Dictionary in sp["ways"]:
				var way_t := 0.0
				for wid: String in way["pieces"]:
					way_t += float(seconds.get(wid, 0.0))
				sum += way_t
			t += sum / maxf(1.0, (sp["ways"] as Array).size())
	if t <= 0.0:
		return
	for j: String in at:
		if c["joints"].has(j):
			c["joints"][j]["progress"] = snappedf(float(at[j]) / t, 0.0001)
