extends Node3D
## One course in the world: its data, its map (all the calls a race makes), and its plain
## meshes and collision. README.md beside this file lists the calls.

const TrackData := preload("res://scripts/track/track_data.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const TrackObjects := preload("res://scripts/track/track_objects.gd")
const TrackMesh := preload("res://scripts/track/track_mesh.gd")
const TrackFeatures := preload("res://scripts/track/track_features.gd")
const TrackScenery := preload("res://scripts/track/track_scenery.gd")
const SealHazard := preload("res://scripts/seal_hazard.gd")
const ChickScene := preload("res://scenes/chick.tscn")

## How far below the lowest track the plain sea is.
const SEA_BELOW := 14.0

var data: TrackData
var map: TrackMap
var sea_level := 0.0
## The item bubbles and boost pads (see track_objects.gd for what each has).
var bubbles: Array = []
var pads: Array = []
## Grind rails, 360-degree loop tunnels, elevated skinny shortcuts, and boosted jumps.
var features: Node3D
## Lounging and sliding spotted arctic seal stage hazards.
var seals: Node3D
## The baby penguin watching beside the track (null on dev/test tracks).
var chick: Node3D

var _mesh: TrackMesh
var _sea_mat: StandardMaterial3D


## [{id, name, fingerprint, playable, ready}] for each course the game may list, in order:
## only the ready ones. (TrackData.list() has them all, and any can be loaded by id.)
static func courses() -> Array:
	return TrackData.list().filter(func(c: Dictionary) -> bool: return c["ready"])


## The id of the first course (empty if there are none).
static func first_course() -> String:
	var all := courses()
	return str(all[0]["id"]) if not all.is_empty() else ""


## Loads and builds a course. False if there isn't one called that.
func build(course_id: String, path := TrackData.PATH) -> bool:
	data = TrackData.load_course(course_id, path)
	if data == null:
		return false
	map = TrackMap.new(data)
	_mesh = TrackMesh.new()
	_mesh.build(map, self)
	bubbles = TrackObjects.bubbles(map)
	pads = TrackObjects.pads(map)
	_mesh.add_pads(pads)
	features = TrackFeatures.new()
	features.name = "Features"
	add_child(features)
	features.build(map, bubbles.size())
	for extra: Dictionary in features.extra_bubbles:
		bubbles.append(extra)
	seals = SealHazard.new()
	seals.name = "Seals"
	add_child(seals)
	seals.build(map)
	var scenery := TrackScenery.new()
	scenery.name = "Scenery"
	add_child(scenery)
	scenery.build(map)
	sea_level = data.bounds.position.y - SEA_BELOW
	_add_sea()
	_add_chick()
	return true


## Everything the course covers.
func bounds() -> AABB:
	return data.bounds


## Opens or closes the slip road from the start platform (it starts open). Anyone
## map.behind_gate() is true for when it closes needs safe_place(), which then puts them
## just before the lap line.
func set_slip_open(open: bool) -> void:
	map.slip_closed = not open
	if _mesh.slip_gate != null:
		_mesh.slip_gate.set_deferred(&"disabled", open)


## A tuning course's sections, in order (none on a game course):
## [{number, name, piece, s, lat, transform, speed, steady, features}]. `transform` is a
## penguin's middle, facing forward; `speed` is a useful one to set off with, and `steady`
## what a tucked slide settles at on its slope (m/s, from the planner's sums; 0: not a slide).
func sections() -> Array:
	var out: Array = []
	for section: Dictionary in data.sections:
		var piece := int(section["piece"])
		var s := float(section["at"]) * data.pieces[piece].length
		var lat := float(section["lat"])
		var f := map._heading(data.pieces[piece], s)
		var forward := Vector3(f.x, 0.0, f.y).slide(map.normal(piece, s, lat)).normalized()
		out.append({"number": int(section["number"]), "name": str(section["name"]), "piece": piece, "s": s, "lat": lat,
				"transform": Transform3D(Basis.looking_at(forward, Vector3.UP), map.surface_point(piece, s, lat, TrackMap.Launch.BODY)),
				"speed": float(section["speed"]), "steady": float(section.get("steady", 0.0)), "features": PackedStringArray(section["features"])})
	return out


## The minimap's lines, lowest first, with the gaps where one passes under another:
## [{piece, points}], in pixels (data.mini has its size and marks). Made when it's asked for.
func mini_lines() -> Array:
	var out: Array = []
	for p in data.pieces:
		if p.launch >= 0 or not p.lap:
			continue
		var points := PackedVector2Array()
		for i in p.n:
			var cut := false
			for gap: Array in data.mini["gaps"]:
				cut = cut or (int(gap[0]) == p.index and i * p.step > float(gap[1]) and i * p.step < float(gap[2]))
			if not cut:
				points.append(p.mini[i])
			if (cut or i == p.n - 1) and points.size() > 1:
				out.append({"piece": p.index, "points": points})
			if cut:
				points = PackedVector2Array()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return data.pieces[a["piece"]].pos[0].y < data.pieces[b["piece"]].pos[0].y)
	return out


## Lines for a tool to draw. Each is worked out when it's asked for and not kept:
##   "centre", "best", "flights"   [{id, points}]
##   "gates"                       [{id, points}], each straight across from edge to edge
##   "edges"                       [{id, kind, points}], kind being wall, soft, rail or drop
func lines(kind: String) -> Array:
	var out: Array = []
	if kind == "flights":
		var flying := TrackMap.Launch.Flight.new()
		for k in data.launches.size():
			var points := PackedVector3Array()
			for step in 33:
				points.append(map.flight(k, 0.0, data.launches[k].time * step / 32.0, flying).position)
			out.append({"id": data.pieces[data.launches[k].piece].id, "points": points})
		return out
	for p in data.pieces:
		if p.launch >= 0:
			continue
		match kind:
			"centre", "best":
				var points := PackedVector3Array()
				for i in p.n:
					points.append(map.surface_point(p.index, i * p.step, p.best[i] if kind == "best" else 0.0, 0.15))
				out.append({"id": p.id, "points": points})
			"edges":
				for side: int in [-1, 1]:
					var points := PackedVector3Array()
					for i in p.n:
						var edge := p.floor_right[i] + p.soft_right[i] if side > 0 else p.floor_left[i] + p.soft_left[i]
						points.append(map.surface_point(p.index, i * p.step, edge * side, 0.3))
					out.append({"id": p.id, "kind": p.edge_right if side > 0 else p.edge_left, "points": points})
	if kind == "gates":
		for g in map.gates.size():
			var gate := map.gates[g]
			for p in data.pieces:
				if p.launch < 0 and p.lap and (p.index == gate.piece or (gate.piece < 0 and p.from == gate.joint)):
					var at := map.limits(p.index, gate.s)
					out.append({"id": g, "points": PackedVector3Array([map.surface_point(p.index, gate.s, at.x, 1.0), map.surface_point(p.index, gate.s, at.y, 1.0)])})
	return out


## [drawn, collision] triangles.
func triangles() -> Vector2i:
	return _mesh.triangles()


func set_sea_color(color: Color) -> void:
	if _sea_mat != null:
		_sea_mat.albedo_color = color


func watch_chick(racers: Array, my_id: int) -> void:
	if chick != null and is_instance_valid(chick):
		chick.call(&"watch", racers, my_id)


func forget_chick() -> void:
	if chick != null and is_instance_valid(chick):
		chick.call(&"forget")


## Scenic fly-around camera path for the pre-race track intro, finishing right behind the player on the grid.
func intro_shots(grid_pos: Vector3, grid_fwd: Vector3) -> Dictionary:
	var pts: Array[Vector3] = []
	var looks: Array[Vector3] = []
	var f := grid_fwd.normalized() if grid_fwd.length_squared() > 0.01 else Vector3.FORWARD
	var r := f.cross(Vector3.UP).normalized()
	# Highlight 1: swoop past a loop tunnel, shortcut, or first dramatic bend.
	if features != null and not features.tunnels.is_empty():
		var tun: Dictionary = features.tunnels[0]
		var tp := map.surface_point(int(tun["piece"]), (float(tun["from_s"]) + float(tun["to_s"])) * 0.5, 0.0, 4.0)
		pts.append(tp + Vector3(16.0, 12.0, 16.0))
		looks.append(tp)
	elif not data.lap.is_empty():
		var p0 := data.pieces[data.lap[mini(2, data.lap.size() - 1)]]
		var sp := map.surface_point(p0.index, p0.length * 0.5, 0.0, 1.0)
		pts.append(sp + Vector3(14.0, 14.0, 14.0))
		looks.append(sp)
	# Highlight 2: swing over a grind rail or elevated shortcut if present.
	if features != null and not features.shortcuts.is_empty():
		var sc: Dictionary = features.shortcuts[0]
		var sp := map.surface_point(int(sc["piece"]), (float(sc["from_s"]) + float(sc["to_s"])) * 0.5, float(sc["lat"]), float(sc["lift"]))
		pts.append(sp + Vector3(-12.0, 9.0, 12.0))
		looks.append(sp)
	elif features != null and not features.rails.is_empty():
		var rl: Dictionary = features.rails[0]
		var rpts: PackedVector3Array = rl["points"]
		var rp := rpts[rpts.size() / 2]
		pts.append(rp + Vector3(10.0, 8.0, -10.0))
		looks.append(rp)
	# Highlight 3: high hero overview gliding down onto the start platform.
	pts.append(grid_pos + f * 14.0 + r * 9.0 + Vector3.UP * 8.5)
	looks.append(grid_pos + Vector3.UP * 0.8)
	# Final spot: right behind the player on the starting grid!
	pts.append(grid_pos - f * 4.4 + Vector3.UP * 2.1)
	looks.append(grid_pos + f * 7.0 + Vector3.UP * 0.8)
	return {"points": pts, "looks": looks}


func _add_chick() -> void:
	if not data.sections.is_empty():
		return
	var pos := Vector3.ZERO
	var facing_rad := 0.0
	var placed := false
	if not data.chick.is_empty() and data.chick.has("pos"):
		var raw: Array = data.chick["pos"]
		if raw.size() >= 3:
			pos = Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
			facing_rad = -deg_to_rad(float(data.chick.get("facing", 0.0)))
			placed = true
	if not placed and not data.lap.is_empty():
		for pi: int in data.lap:
			var p := data.pieces[pi]
			if p.launch >= 0 or p.n < 2:
				continue
			var s := minf(12.0, p.length * 0.5)
			var idx := mini(p.n - 1, maxi(0, int(round(s / maxf(p.step, 0.01)))))
			var edge := p.floor_right[idx] + p.soft_right[idx] + 2.2
			pos = map.surface_point(p.index, s, edge, 0.0)
			var mid := map.surface_point(p.index, s, 0.0, 0.0)
			var to_track := mid - pos
			facing_rad = -atan2(to_track.x, -to_track.z)
			placed = true
			break
	if not placed:
		return
	# A plain little shelf under his feet while the stage art is still simple shapes.
	var stand := MeshInstance3D.new()
	stand.name = "ChickShelf"
	var box := BoxMesh.new()
	box.size = Vector3(2.2, 0.6, 2.2)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.76, 0.78, 0.82)
	mat.roughness = 0.85
	box.material = mat
	stand.mesh = box
	stand.position = pos + Vector3(0.0, -0.3, 0.0)
	stand.rotation.y = facing_rad
	add_child(stand)
	chick = ChickScene.instantiate()
	chick.name = "Chick"
	chick.position = pos
	chick.rotation.y = facing_rad
	add_child(chick)


func _add_sea() -> void:
	var sea := MeshInstance3D.new()
	sea.name = "Sea"
	var plane := PlaneMesh.new()
	plane.size = Vector2(3000, 3000)
	_sea_mat = StandardMaterial3D.new()
	_sea_mat.albedo_color = Color(0.1, 0.28, 0.42)
	plane.material = _sea_mat
	sea.mesh = plane
	var middle := data.bounds.get_center()
	sea.position = Vector3(middle.x, sea_level, middle.z)
	add_child(sea)
