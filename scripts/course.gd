extends Node3D
## One course, built from its table in courses.gd: the ice trough, its snow banks, the
## mountain under it, and the gates, flags, fish, boost pads, ramps and snowmen on it.
##
## The track is a centre line sampled every STEP metres. Everything that needs to know
## where a racer is on the course (place, respawn, the AI, the camera, the minimap) asks
## for its (distance along, sideways offset, height) from that line, so there are no
## trigger volumes to miss at speed.

const Mats := preload("res://scripts/mats.gd")

const STEP := 2.0
## Trough shape: depth, wall exponent (2 = parabola, higher = flatter floor, steeper walls).
const DEPTH := 3.2
const WALL_POWER := 2.6
const TROUGH_COLUMNS := 14
## A snow lip on top of each wall, then a flat rim, then a bank falling away.
const LIP_HEIGHT := 1.3
const LIP_WIDTH := 0.6
const RIM_WIDTH := 2.2
const BANK_WIDTH := 11.0
const BANK_DROP := 8.0
## The grid stands on an apron before the start line; after the finish line the course
## levels out and curls up, so nobody slides off the end.
const APRON := [[34.0, 0.0, 4.0]]
const RUNOUT := [[90.0, 0.0, 0.0], [34.0, 0.0, -22.0]]
const START_S := 26.0
const RAMP_RUN := 16.0
const SEA_LEVEL := -2.0
const FENCE_HEIGHT := 9.0
const LAYER_FENCE := 4
const TERRAIN_CELL := 16.0
const TERRAIN_MARGIN := 190.0
## How long something that was taken stays away (seconds).
const COMES_BACK := {"fish": 2.0, "snowball": 5.0, "snowman": 9.0}
## Pickups and snowmen further off than this aren't drawn (metres).
const ITEM_VIEW := 170.0

var id := ""
var def := {}
var half_width := 8.0
var count := 0
var centers := PackedVector3Array()
var tangents := PackedVector3Array()
var rights := PackedVector3Array()
var ups := PackedVector3Array()
## Signed curvature (1/m, + turning right) at each sample: the AI and camera read ahead in it.
var curvature := PackedFloat32Array()
var start_s := START_S
var finish_s := 0.0
## Start line to finish line.
var race_length := 0.0
var checkpoints: Array[float] = []
## [{s, lat}] boost pads; [{s, lat, pos, node, back}] fish, snowballs to pick up, and snowmen.
var pads: Array = []
var fish: Array = []
var snowballs: Array = []
var snowmen: Array = []
var ramps: Array = []

var _terrain_origin := Vector2.ZERO
var _terrain_nx := 0
var _terrain_nz := 0
var _terrain_h := PackedFloat32Array()
var _terrain_d := PackedFloat32Array()
var _clock := 0.0


func build(course_id: String, course_def: Dictionary) -> void:
	id = course_id
	def = course_def
	half_width = float(def.get("half_width", 8.0))
	_lay_centre_line()
	_build_track()
	_build_terrain()
	_place_features()
	_build_decor()


func _process(delta: float) -> void:
	_clock += delta
	for item: Dictionary in fish:
		var node: Node3D = item["node"]
		if float(item["back"]) > 0.0:
			item["back"] = float(item["back"]) - delta
			if float(item["back"]) <= 0.0:
				node.visible = true
		node.rotation.y = _clock * 2.0 + float(item["s"])
		node.position = (item["pos"] as Vector3) + Vector3.UP * sin(_clock * 2.2 + float(item["s"])) * 0.18
	for group: Array in [snowballs, snowmen]:
		for item: Dictionary in group:
			if float(item["back"]) > 0.0:
				item["back"] = float(item["back"]) - delta
				if float(item["back"]) <= 0.0:
					(item["node"] as Node3D).visible = true


# ---------------------------------------------------------------- centre line

func _lay_centre_line() -> void:
	var segments: Array = APRON.duplicate()
	segments.append_array(def["segments"])
	var raced := 0.0
	for segment: Array in def["segments"]:
		raced += float(segment[0])
	finish_s = float(APRON[0][0]) + raced
	race_length = finish_s - start_s
	segments.append_array(RUNOUT)
	var total := 0.0
	for segment: Array in segments:
		total += float(segment[0])
	count = int(total / STEP) + 1

	var bend := PackedFloat32Array()
	var slope := PackedFloat32Array()
	bend.resize(count)
	slope.resize(count)
	var at := 0
	var edge := 0.0
	for i in count:
		var s := i * STEP
		while at < segments.size() - 1 and s >= edge + float(segments[at][0]):
			edge += float(segments[at][0])
			at += 1
		bend[i] = deg_to_rad(float(segments[at][1])) / float(segments[at][0])
		slope[i] = deg_to_rad(float(segments[at][2]))
	for pass_index in 2:
		bend = _smooth(bend, 7)
		slope = _smooth(slope, 5)
	curvature = bend

	# Height of the ramps: each rises over RAMP_RUN metres and stops dead at its lip.
	var bump := PackedFloat32Array()
	bump.resize(count)
	ramps = []
	for ramp: Array in def.get("ramps", []):
		var lip := start_s + float(ramp[0])
		ramps.append({"s": lip, "height": float(ramp[1])})
		for i in count:
			var t := (i * STEP - (lip - RAMP_RUN)) / RAMP_RUN
			if t > 0.0 and t <= 1.0:
				bump[i] = float(ramp[1]) * t * t

	centers.resize(count)
	tangents.resize(count)
	rights.resize(count)
	ups.resize(count)
	var yaw := 0.0
	var point := Vector3.ZERO
	for i in count:
		var forward := Vector3(sin(yaw), 0.0, -cos(yaw))
		var tangent := (forward * cos(slope[i]) + Vector3.DOWN * sin(slope[i])).normalized()
		var flat_right := tangent.cross(Vector3.UP).normalized()
		var flat_up := flat_right.cross(tangent).normalized()
		var bank := clampf(bend[i] * 9.0, -0.3, 0.3)
		centers[i] = point
		tangents[i] = tangent
		rights[i] = (flat_right * cos(bank) - flat_up * sin(bank)).normalized()
		ups[i] = (flat_up * cos(bank) + flat_right * sin(bank)).normalized()
		point += tangent * STEP
		yaw += bend[i] * STEP
	# Stand the whole course so its lowest point is a little above the sea.
	var lowest := INF
	for i in count:
		lowest = minf(lowest, centers[i].y)
	for i in count:
		centers[i] += Vector3.UP * (6.0 - lowest + bump[i])

	checkpoints = []
	for quarter: float in [0.25, 0.5, 0.75]:
		checkpoints.append(start_s + race_length * quarter)


func _smooth(values: PackedFloat32Array, radius: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(values.size())
	var sum := 0.0
	var n := values.size()
	for k in range(-radius, radius + 1):
		sum += values[clampi(k, 0, n - 1)]
	for i in n:
		out[i] = sum / float(radius * 2 + 1)
		sum += values[clampi(i + radius + 1, 0, n - 1)] - values[clampi(i - radius, 0, n - 1)]
	return out


# ---------------------------------------------------------------- queries

## Height of the trough above its centre line, `lat` metres to the side.
func profile(lat: float) -> float:
	return DEPTH * pow(minf(absf(lat) / half_width, 1.0), WALL_POWER)


## The sample nearest `position`. Searches near `hint` (where the racer was last frame), so a
## switchback passing close by can't steal it; pass -1 to search the whole course.
func locate(position: Vector3, hint := -1) -> int:
	var from := 0
	var to := count - 1
	if hint >= 0:
		from = maxi(0, hint - 10)
		to = mini(count - 1, hint + 30)
	var best := from
	var best_d := INF
	for i in range(from, to + 1):
		var d := position.distance_squared_to(centers[i])
		if d < best_d:
			best_d = d
			best = i
	return best


## (metres along the course, metres right of the centre line, metres above it) at sample `index`.
func coords(position: Vector3, index: int) -> Vector3:
	var offset := position - centers[index]
	return Vector3(index * STEP + offset.dot(tangents[index]), offset.dot(rights[index]), offset.dot(ups[index]))


func index_at(s: float) -> int:
	return clampi(int(round(s / STEP)), 0, count - 1)


## A point on the ice at `s` along and `lat` to the side, raised `lift` off the surface.
func surface_point(s: float, lat: float, lift := 0.0) -> Vector3:
	var f := clampf(s / STEP, 0.0, float(count - 1))
	var i := mini(int(f), count - 2)
	var t := f - float(i)
	var center := centers[i].lerp(centers[i + 1], t)
	# across a ramp's lip the centre line drops: don't blend the two sides of it
	if absf(centers[i + 1].y - centers[i].y) > 1.2 and tangents[i].y > -0.6:
		center = centers[i] if t < 0.5 else centers[i + 1]
	var right := rights[i].lerp(rights[i + 1], t).normalized()
	var up := ups[i].lerp(ups[i + 1], t).normalized()
	return center + right * lat + up * (profile(lat) + lift)


func forward_at(s: float) -> Vector3:
	return tangents[index_at(s)]


## Where racer number `slot` (0-7) lines up: two rows of four behind the start line.
func grid_transform(slot: int) -> Transform3D:
	var column := slot % 4
	var row := slot / 4
	var lat := (float(column) - 1.5) * minf(half_width * 0.36, 3.0) + (0.7 if row % 2 == 1 else 0.0)
	var s := start_s - 5.0 - float(row) * 5.0
	var forward := forward_at(s)
	forward.y = 0.0
	return Transform3D(Basis.looking_at(forward.normalized(), Vector3.UP), surface_point(s, lat, 0.85))


func terrain_height(x: float, z: float) -> float:
	if _terrain_nx == 0:
		return SEA_LEVEL
	var fx := clampf((x - _terrain_origin.x) / TERRAIN_CELL, 0.0, float(_terrain_nx - 1) - 0.001)
	var fz := clampf((z - _terrain_origin.y) / TERRAIN_CELL, 0.0, float(_terrain_nz - 1) - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var a := lerpf(_terrain_h[iz * _terrain_nx + ix], _terrain_h[iz * _terrain_nx + ix + 1], tx)
	var b := lerpf(_terrain_h[(iz + 1) * _terrain_nx + ix], _terrain_h[(iz + 1) * _terrain_nx + ix + 1], tx)
	return lerpf(a, b, tz)


## All of one kind of thing: "fish", "snowball" or "snowman".
func items(kind: String) -> Array:
	match kind:
		"fish": return fish
		"snowball": return snowballs
		"snowman": return snowmen
	return []


## A racer has run over something: it goes away, and comes back a few seconds later.
func take(kind: String, index: int) -> void:
	var group := items(kind)
	if index < 0 or index >= group.size():
		return
	var item: Dictionary = group[index]
	if float(item["back"]) > 0.0:
		return
	item["back"] = float(COMES_BACK[kind])
	(item["node"] as Node3D).visible = false
	if kind == "snowman":
		_puff(item["pos"], 1.4)


func _puff(at: Vector3, size: float) -> void:
	var puff := CPUParticles3D.new()
	puff.one_shot = true
	puff.explosiveness = 0.95
	puff.amount = 26
	puff.lifetime = 0.7
	puff.mesh = _puff_mesh()
	puff.direction = Vector3.UP
	puff.spread = 80.0
	puff.initial_velocity_min = 3.0 * size
	puff.initial_velocity_max = 8.0 * size
	puff.gravity = Vector3(0, -9, 0)
	puff.scale_amount_min = 0.25 * size
	puff.scale_amount_max = 0.6 * size
	add_child(puff)
	puff.global_position = at
	puff.emitting = true
	get_tree().create_timer(1.5).timeout.connect(puff.queue_free)


func puff(at: Vector3, size := 1.0) -> void:
	_puff(at, size)


static var _puff_quad: Mesh

func _puff_mesh() -> Mesh:
	if _puff_quad == null:
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		sphere.radial_segments = 6
		sphere.rings = 3
		sphere.material = Mats.flat(Color(1, 1, 1), 0.9)
		_puff_quad = sphere
	return _puff_quad


# ---------------------------------------------------------------- track mesh

## The cross-section, left to right: bank foot, rim, lip top, the trough, lip top, rim, bank foot.
func _section() -> PackedVector2Array:
	var points := PackedVector2Array()
	var top := DEPTH + LIP_HEIGHT
	var lip := half_width + LIP_WIDTH
	var rim := lip + RIM_WIDTH
	points.append(Vector2(-(rim + BANK_WIDTH), top - BANK_DROP))
	points.append(Vector2(-rim, top))
	points.append(Vector2(-lip, top))
	for j in TROUGH_COLUMNS + 1:
		var x := lerpf(-half_width, half_width, float(j) / float(TROUGH_COLUMNS))
		points.append(Vector2(x, profile(x)))
	points.append(Vector2(lip, top))
	points.append(Vector2(rim, top))
	points.append(Vector2(rim + BANK_WIDTH, top - BANK_DROP))
	return points


func _build_track() -> void:
	var section := _section()
	var columns := section.size()
	var grid := PackedVector3Array()
	grid.resize(count * columns)
	for i in count:
		for j in columns:
			grid[i * columns + j] = centers[i] + rights[i] * section[j].x + ups[i] * section[j].y
	var first_ice := 3
	var last_ice := 3 + TROUGH_COLUMNS
	var ice_mesh := ArrayMesh.new()
	_add_strip(ice_mesh, grid, columns, first_ice, last_ice, Mats.track_ice())
	var snow_mesh := ArrayMesh.new()
	_add_strip(snow_mesh, grid, columns, 0, first_ice, Mats.lip())
	_add_strip(snow_mesh, grid, columns, last_ice, columns - 1, Mats.lip())
	_add_body("Ice", ice_mesh, [_faces(grid, columns, first_ice, last_ice)], false)
	_add_body("Banks", snow_mesh, [_faces(grid, columns, 0, first_ice), _faces(grid, columns, last_ice, columns - 1)], true)
	# An unseen fence standing on each lip keeps a wild slide (or a boost into the wall) on
	# the course. Only penguins meet it: the camera and the ground rays look straight through.
	var fences: Array = []
	for column: int in [2, columns - 3]:
		var faces := PackedVector3Array()
		for i in count - 1:
			var a := grid[i * columns + column]
			var b := grid[(i + 1) * columns + column]
			var inward := -rights[i] * signf(section[column].x)
			var a_top := a + ups[i] * FENCE_HEIGHT + inward * 1.2
			var b_top := b + ups[i + 1] * FENCE_HEIGHT - rights[i + 1] * signf(section[column].x) * 1.2
			faces.append_array([a, b, a_top, a_top, b, b_top])
		fences.append(faces)
	var fence := _add_body("Fence", null, fences, false)
	fence.collision_layer = LAYER_FENCE
	fence.collision_mask = 0


func _add_strip(mesh: ArrayMesh, grid: PackedVector3Array, columns: int, from: int, to: int, material: Material) -> void:
	var width := to - from + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	vertices.resize(count * width)
	normals.resize(count * width)
	uvs.resize(count * width)
	for i in count:
		for j in width:
			var column := from + j
			var here := grid[i * columns + column]
			var along := grid[mini(i + 1, count - 1) * columns + column] - grid[maxi(i - 1, 0) * columns + column]
			var across := grid[i * columns + mini(column + 1, to)] - grid[i * columns + maxi(column - 1, from)]
			var normal := across.cross(along).normalized()
			if normal.dot(ups[i]) < 0.0:
				normal = -normal
			vertices[i * width + j] = here
			normals[i * width + j] = normal
			# -1..1 across the trough, metres along it (what the ice shader expects)
			uvs[i * width + j] = Vector2(lerpf(-1.0, 1.0, float(j) / float(width - 1)), float(i) * STEP)
	for i in count - 1:
		for j in width - 1:
			var a := i * width + j
			var b := a + 1
			var c := a + width
			var d := c + 1
			indices.append_array([a, c, b, b, c, d])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


func _faces(grid: PackedVector3Array, columns: int, from: int, to: int) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for i in count - 1:
		for column in range(from, to):
			var a := grid[i * columns + column]
			var b := grid[i * columns + column + 1]
			var c := grid[(i + 1) * columns + column]
			var d := grid[(i + 1) * columns + column + 1]
			faces.append_array([a, c, b, b, c, d])
	return faces


func _add_body(node_name: String, mesh: Mesh, face_sets: Array, is_snow: bool) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	if is_snow:
		body.add_to_group(&"snow")
	var material := PhysicsMaterial.new()
	material.friction = 0.0
	body.physics_material_override = material
	add_child(body)
	if mesh != null:
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		body.add_child(instance)
	for faces: PackedVector3Array in face_sets:
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
	return body


# ---------------------------------------------------------------- mountain

func _build_terrain() -> void:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for i in count:
		low = low.min(Vector2(centers[i].x, centers[i].z))
		high = high.max(Vector2(centers[i].x, centers[i].z))
	low -= Vector2.ONE * TERRAIN_MARGIN
	high += Vector2.ONE * TERRAIN_MARGIN
	_terrain_origin = low
	_terrain_nx = int(ceil((high.x - low.x) / TERRAIN_CELL)) + 1
	_terrain_nz = int(ceil((high.y - low.y) / TERRAIN_CELL)) + 1
	_terrain_h.resize(_terrain_nx * _terrain_nz)
	_terrain_d.resize(_terrain_nx * _terrain_nz)

	# Every eighth sample is enough to shape the mountain; the full line is only walked near
	# the track, where the ground has to stay out of the trough.
	var sparse := 8
	var sx := PackedFloat32Array()
	var sy := PackedFloat32Array()
	var sz := PackedFloat32Array()
	for i in range(0, count, sparse):
		sx.append(centers[i].x)
		sy.append(centers[i].y)
		sz.append(centers[i].z)
	var samples := sx.size()
	var noise := FastNoiseLite.new()
	noise.seed = int(def.get("seed", 1))
	noise.frequency = 0.012
	var near := half_width + LIP_WIDTH + RIM_WIDTH + 2.0
	for iz in _terrain_nz:
		var z := low.y + iz * TERRAIN_CELL
		for ix in _terrain_nx:
			var x := low.x + ix * TERRAIN_CELL
			var weight := 0.0
			var total := 0.0
			var closest := INF
			var closest_at := 0
			for k in samples:
				var dx := sx[k] - x
				var dz := sz[k] - z
				var d2 := dx * dx + dz * dz
				var w := 1.0 / ((d2 + 100.0) * (d2 + 100.0))
				weight += w
				total += w * sy[k]
				if d2 < closest:
					closest = d2
					closest_at = k
			var distance := sqrt(closest)
			if distance < 60.0:
				for i in range(maxi(0, (closest_at - 1) * sparse), mini(count, (closest_at + 1) * sparse + 1)):
					var d := Vector2(centers[i].x - x, centers[i].z - z).length()
					distance = minf(distance, d)
			var base := total / weight
			var rise := smoothstep(near, near + 16.0, distance)
			var rough := smoothstep(near + 6.0, near + 60.0, distance)
			var height := base - 2.5 + rise * (DEPTH + LIP_HEIGHT + 2.0)
			height += (noise.get_noise_2d(x, z) * 9.0 + noise.get_noise_2d(x * 3.1, z * 3.1) * 3.0) * rough
			height -= maxf(0.0, distance - 55.0) * 1.35
			if ix == 0 or iz == 0 or ix == _terrain_nx - 1 or iz == _terrain_nz - 1:
				height = SEA_LEVEL - 8.0
			_terrain_h[iz * _terrain_nx + ix] = maxf(height, SEA_LEVEL - 8.0)
			_terrain_d[iz * _terrain_nx + ix] = distance

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(_terrain_nx * _terrain_nz)
	normals.resize(_terrain_nx * _terrain_nz)
	for iz in _terrain_nz:
		for ix in _terrain_nx:
			var at := iz * _terrain_nx + ix
			vertices[at] = Vector3(low.x + ix * TERRAIN_CELL, _terrain_h[at], low.y + iz * TERRAIN_CELL)
			var hx := _terrain_h[iz * _terrain_nx + mini(ix + 1, _terrain_nx - 1)] - _terrain_h[iz * _terrain_nx + maxi(ix - 1, 0)]
			var hz := _terrain_h[mini(iz + 1, _terrain_nz - 1) * _terrain_nx + ix] - _terrain_h[maxi(iz - 1, 0) * _terrain_nx + ix]
			normals[at] = Vector3(-hx, 2.0 * TERRAIN_CELL, -hz).normalized()
	var faces := PackedVector3Array()
	for iz in _terrain_nz - 1:
		for ix in _terrain_nx - 1:
			var a := iz * _terrain_nx + ix
			var b := a + 1
			var c := a + _terrain_nx
			var d := c + 1
			# nothing to draw or stand on where all four corners are under the sea
			if maxf(maxf(_terrain_h[a], _terrain_h[b]), maxf(_terrain_h[c], _terrain_h[d])) <= SEA_LEVEL - 7.9:
				continue
			indices.append_array([a, b, c, b, d, c])
			faces.append_array([vertices[a], vertices[b], vertices[c], vertices[b], vertices[d], vertices[c]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, Mats.mountain())
	_add_body("Mountain", mesh, [faces], true)


# ---------------------------------------------------------------- things on the track

func _place_features() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(def.get("seed", 1))
	var lanes: Array[float] = [-0.5, 0.0, 0.5]
	# a boost pad on the run-up to every ramp, and one on each long straight
	for ramp: Dictionary in ramps:
		pads.append({"s": float(ramp["s"]) - 34.0, "lat": 0.0})
	var s := start_s + 120.0
	while s < finish_s - 80.0:
		var index := index_at(s)
		if absf(curvature[index]) < 0.003 and not _near_ramp(s, 60.0):
			pads.append({"s": s, "lat": lanes[rng.randi() % 3] * half_width * 0.8})
			s += 170.0 + rng.randf() * 60.0
		else:
			s += 12.0
	# fish in rows of three
	s = start_s + 60.0
	while s < finish_s - 40.0:
		if not _near_ramp(s + 7.0, 26.0):
			var lat := lanes[rng.randi() % 3] * half_width * 0.7
			for k in 3:
				var at := s + k * 7.0
				fish.append({"s": at, "lat": lat, "pos": surface_point(at, lat, 0.95), "back": 0.0})
		s += 80.0 + rng.randf() * 40.0
	# snowmen to steer round
	var wanted := int(def.get("snowmen", 0))
	var tries := 0
	while snowmen.size() < wanted and tries < 400:
		tries += 1
		var at := start_s + 140.0 + rng.randf() * (race_length - 220.0)
		var lat := (rng.randf() * 2.0 - 1.0) * half_width * 0.6
		if _near_ramp(at, 45.0) or _crowded(at, lat):
			continue
		snowmen.append({"s": at, "lat": lat, "pos": surface_point(at, lat, 0.0), "back": 0.0})
	# snowballs to pick up, two side by side
	s = start_s + 110.0
	while s < finish_s - 120.0:
		if not _near_ramp(s, 26.0):
			for lat: float in [-0.42 * half_width, 0.42 * half_width]:
				if not _crowded(s, lat, false):
					snowballs.append({"s": s, "lat": lat, "pos": surface_point(s, lat, 0.75), "back": 0.0})
		s += 130.0 + rng.randf() * 40.0

	var pad_mesh := QuadMesh.new()
	pad_mesh.size = Vector2(4.4, 9.0)
	pad_mesh.material = Mats.pad()
	for pad: Dictionary in pads:
		var index := index_at(float(pad["s"]))
		var instance := MeshInstance3D.new()
		instance.mesh = pad_mesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# lie the quad on the ice: its +Y (UV up) down the track, its face along the surface normal
		var lat := float(pad["lat"])
		var slope_across := DEPTH * WALL_POWER * pow(absf(lat) / half_width, WALL_POWER - 1.0) / half_width * signf(lat)
		var normal := (ups[index] - rights[index] * slope_across).normalized()
		var along := tangents[index].slide(normal).normalized()
		instance.transform = Transform3D(Basis(normal.cross(along), -along, normal), surface_point(float(pad["s"]), lat, 0.12))
		add_child(instance)
	for item: Dictionary in fish:
		var node := _fish_node()
		node.position = item["pos"]
		add_child(node)
		item["node"] = node
	for item: Dictionary in snowballs:
		var node := Node3D.new()
		_part(node, _sphere(Mats.snow_object()), Vector3.ZERO, Vector3.ONE * 1.3)
		node.position = item["pos"]
		add_child(node)
		item["node"] = node
	for item: Dictionary in snowmen:
		var node := _snowman_node()
		node.position = item["pos"]
		node.rotation.y = rng.randf() * TAU
		add_child(node)
		item["node"] = node
	for group: Array in [fish, snowballs, snowmen]:
		for item: Dictionary in group:
			for part: GeometryInstance3D in (item["node"] as Node3D).get_children():
				part.visibility_range_end = ITEM_VIEW


func _near_ramp(s: float, reach: float) -> bool:
	for ramp: Dictionary in ramps:
		if s > float(ramp["s"]) - reach and s < float(ramp["s"]) + reach + 30.0:
			return true
	return false


func _crowded(s: float, lat: float, leave_gap := true) -> bool:
	for group: Array in [pads, fish, snowmen]:
		for item: Dictionary in group:
			if absf(float(item["s"]) - s) < 14.0 and absf(float(item["lat"]) - lat) < 3.0:
				return true
	if not leave_gap:
		return false
	# never three abreast: leave a way through
	for item: Dictionary in snowmen:
		if absf(float(item["s"]) - s) < 30.0:
			return true
	return false


func _part(parent: Node3D, mesh: Mesh, at: Vector3, size := Vector3.ONE, turn := Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.scale = size
	instance.rotation = turn
	parent.add_child(instance)
	return instance


static var _ball: SphereMesh
static var _cone: CylinderMesh

func _sphere(material: Material) -> Mesh:
	if _ball == null:
		_ball = SphereMesh.new()
		_ball.radius = 0.5
		_ball.height = 1.0
		_ball.radial_segments = 12
		_ball.rings = 6
	var mesh: SphereMesh = _ball.duplicate()
	mesh.material = material
	return mesh


func _spike(material: Material) -> Mesh:
	if _cone == null:
		_cone = CylinderMesh.new()
		_cone.top_radius = 0.0
		_cone.bottom_radius = 0.5
		_cone.height = 1.0
		_cone.radial_segments = 6
		_cone.rings = 0
	var mesh: CylinderMesh = _cone.duplicate()
	mesh.material = material
	return mesh


func _fish_node() -> Node3D:
	var node := Node3D.new()
	var body := Mats.flat(Color(0.42, 0.85, 1.0), 0.25, 0.7)
	var fin := Mats.flat(Color(0.98, 0.62, 0.18), 0.35, 0.45)
	_part(node, _sphere(body), Vector3.ZERO, Vector3(0.6, 0.44, 0.95))
	_part(node, _spike(fin), Vector3(0, 0, 0.56), Vector3(0.5, 0.42, 0.14), Vector3(-PI / 2, 0, 0))
	_part(node, _sphere(Mats.flat(Color(0.04, 0.05, 0.08), 0.2)), Vector3(0.15, 0.08, -0.3), Vector3.ONE * 0.12)
	_part(node, _sphere(Mats.flat(Color(0.04, 0.05, 0.08), 0.2)), Vector3(-0.15, 0.08, -0.3), Vector3.ONE * 0.12)
	node.scale = Vector3.ONE * 1.35
	return node


func _snowman_node() -> Node3D:
	var node := Node3D.new()
	var white := Mats.snow_object()
	var coal := Mats.flat(Color(0.06, 0.06, 0.08), 0.6)
	_part(node, _sphere(white), Vector3(0, 0.7, 0), Vector3.ONE * 1.7)
	_part(node, _sphere(white), Vector3(0, 1.75, 0), Vector3.ONE * 1.2)
	_part(node, _sphere(white), Vector3(0, 2.5, 0), Vector3.ONE * 0.8)
	_part(node, _spike(Mats.flat(Color(0.98, 0.5, 0.1), 0.5)), Vector3(0, 2.5, -0.5), Vector3(0.16, 0.5, 0.16), Vector3(-PI / 2, 0, 0))
	_part(node, _sphere(coal), Vector3(0.16, 2.64, -0.34), Vector3.ONE * 0.1)
	_part(node, _sphere(coal), Vector3(-0.16, 2.64, -0.34), Vector3.ONE * 0.1)
	for k in 3:
		_part(node, _sphere(coal), Vector3(0, 1.5 + k * 0.28, -0.58 + absf(k - 1.0) * 0.04), Vector3.ONE * 0.11)
	var hat := CylinderMesh.new()
	hat.top_radius = 0.26
	hat.bottom_radius = 0.26
	hat.height = 0.42
	hat.material = coal
	_part(node, hat, Vector3(0, 3.05, 0))
	var brim := CylinderMesh.new()
	brim.top_radius = 0.42
	brim.bottom_radius = 0.42
	brim.height = 0.06
	brim.material = coal
	_part(node, brim, Vector3(0, 2.86, 0))
	return node


# ---------------------------------------------------------------- scenery

func _build_decor() -> void:
	_arch(start_s, "START", Color(0.15, 0.7, 0.3))
	_arch(finish_s, "FINISH", Color(0.9, 0.15, 0.2))
	for k in checkpoints.size():
		_arch(checkpoints[k], str(k + 1), Color(0.95, 0.75, 0.1), 0.6)
	_flags()
	_crowd()
	_rocks()


func _arch(s: float, text: String, color: Color, scale_y := 1.0) -> void:
	var index := index_at(s)
	var arch := Node3D.new()
	var side := half_width + LIP_WIDTH + RIM_WIDTH * 0.5
	var forward := tangents[index]
	forward.y = 0.0
	arch.transform = Transform3D(Basis.looking_at(forward.normalized(), Vector3.UP), centers[index] + Vector3.UP * (DEPTH + LIP_HEIGHT))
	add_child(arch)
	var post := CylinderMesh.new()
	post.top_radius = 0.28
	post.bottom_radius = 0.34
	post.height = 7.0
	post.material = Mats.flat(Color(0.85, 0.88, 0.95), 0.4)
	_part(arch, post, Vector3(-side, 2.5, 0))
	_part(arch, post, Vector3(side, 2.5, 0))
	var banner := BoxMesh.new()
	banner.size = Vector3(side * 2.0 + 0.8, 2.0 * scale_y, 0.3)
	banner.material = Mats.flat(color, 0.6, 0.25)
	_part(arch, banner, Vector3(0, 6.0 - scale_y, 0))
	for face: float in [-1.0, 1.0]:
		var label := Label3D.new()
		label.text = text
		label.font_size = 200
		label.pixel_size = 0.0075 * scale_y
		label.outline_size = 30
		label.modulate = Color(1, 1, 1)
		label.outline_modulate = Color(0, 0, 0, 0.6)
		label.position = Vector3(0, 6.0 - scale_y, 0.17 * face)
		label.rotation.y = 0.0 if face > 0.0 else PI
		arch.add_child(label)
	if text == "FINISH" or text == "START":
		# a checkered line across the ice
		var line := QuadMesh.new()
		line.size = Vector2(half_width * 1.6, half_width * 0.2)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(1, 1, 1, 0.85) if text == "FINISH" else Color(0.9, 0.2, 0.2, 0.7)
		if text == "FINISH":
			var squares := Image.create(16, 2, false, Image.FORMAT_RGBA8)
			for x in 16:
				for y in 2:
					squares.set_pixel(x, y, Color(0.06, 0.06, 0.1) if (x + y) % 2 == 0 else Color(0.97, 0.97, 1.0))
			material.albedo_texture = ImageTexture.create_from_image(squares)
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		line.material = material
		var stripe := MeshInstance3D.new()
		stripe.mesh = line
		stripe.transform = Transform3D(Basis(rights[index], tangents[index], ups[index]), centers[index] + ups[index] * 0.15)
		add_child(stripe)


func _multi(mesh: Mesh, transforms: Array, colors: Array = []) -> void:
	if transforms.is_empty():
		return
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = not colors.is_empty()
	multi.mesh = mesh
	multi.instance_count = transforms.size()
	for i in transforms.size():
		multi.set_instance_transform(i, transforms[i])
		if not colors.is_empty():
			multi.set_instance_color(i, colors[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multi
	add_child(instance)


## Slalom flags along both rims: red on the right, blue on the left.
func _flags() -> void:
	var poles: Array = []
	var cloths: Array = []
	var colors: Array = []
	var side := half_width + LIP_WIDTH + 0.5
	var k := 0
	for i in range(index_at(start_s + 20.0), index_at(finish_s), 12):
		k += 1
		var sign_side := 1.0 if k % 2 == 0 else -1.0
		var foot := centers[i] + rights[i] * side * sign_side + ups[i] * (DEPTH + LIP_HEIGHT)
		var forward := tangents[i]
		forward.y = 0.0
		var basis := Basis.looking_at(forward.normalized(), Vector3.UP)
		poles.append(Transform3D(basis, foot + Vector3.UP * 1.5))
		cloths.append(Transform3D(basis, foot + Vector3.UP * 2.55 + basis.z * 0.45))
		colors.append(Color(0.95, 0.15, 0.2) if sign_side > 0.0 else Color(0.15, 0.4, 0.95))
	var pole := CylinderMesh.new()
	pole.top_radius = 0.05
	pole.bottom_radius = 0.05
	pole.height = 3.0
	pole.radial_segments = 5
	pole.rings = 0
	pole.material = Mats.flat(Color(0.2, 0.2, 0.25), 0.5)
	_multi(pole, poles)
	var cloth := BoxMesh.new()
	cloth.size = Vector3(0.05, 0.6, 0.9)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.8
	cloth.material = material
	_multi(cloth, cloths, colors)


## Penguins watching from the rims at the start and the finish.
func _crowd() -> void:
	var bodies: Array = []
	var bellies: Array = []
	var beaks: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for stretch: Array in [[start_s - 14.0, start_s + 30.0], [finish_s - 40.0, finish_s + 40.0]]:
		var s: float = stretch[0]
		while s < float(stretch[1]):
			for sign_side: float in [-1.0, 1.0]:
				if rng.randf() < 0.25:
					continue
				var i := index_at(s)
				var out := half_width + LIP_WIDTH + 0.5 + rng.randf() * (RIM_WIDTH - 0.8)
				var foot := centers[i] + rights[i] * out * sign_side + ups[i] * (DEPTH + LIP_HEIGHT) + tangents[i] * rng.randf_range(-0.8, 0.8)
				var inward := -rights[i] * sign_side
				inward.y = 0.0
				var size := rng.randf_range(0.75, 1.1)
				var basis := Basis.looking_at(inward.normalized().rotated(Vector3.UP, rng.randf_range(-0.5, 0.5)), Vector3.UP).scaled(Vector3.ONE * size)
				bodies.append(Transform3D(basis, foot + Vector3.UP * 0.7 * size))
				bellies.append(Transform3D(basis, foot + Vector3.UP * 0.62 * size + basis.z * -0.2))
				beaks.append(Transform3D(basis, foot + Vector3.UP * 1.12 * size + basis.z * -0.34))
			s += 2.2
	var body := CapsuleMesh.new()
	body.radius = 0.38
	body.height = 1.4
	body.radial_segments = 10
	body.rings = 3
	body.material = Mats.flat(Color(0.09, 0.09, 0.13), 0.55)
	_multi(body, bodies)
	var belly := SphereMesh.new()
	belly.radius = 0.3
	belly.height = 0.85
	belly.radial_segments = 8
	belly.rings = 4
	belly.material = Mats.flat(Color(0.96, 0.97, 1.0), 0.5)
	_multi(belly, bellies)
	var beak := BoxMesh.new()
	beak.size = Vector3(0.14, 0.1, 0.26)
	beak.material = Mats.flat(Color(0.98, 0.55, 0.1), 0.5)
	_multi(beak, beaks)


## Rocks and ice spires on the mountainside, clear of the track.
func _rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(def.get("seed", 1)) + 5
	var rocks: Array = []
	var spires: Array = []
	var tries := 0
	while rocks.size() + spires.size() < 240 and tries < 3000:
		tries += 1
		var ix := rng.randi_range(1, _terrain_nx - 2)
		var iz := rng.randi_range(1, _terrain_nz - 2)
		var at := iz * _terrain_nx + ix
		var distance := _terrain_d[at]
		if distance < half_width + 22.0 or distance > 170.0 or _terrain_h[at] < SEA_LEVEL + 1.0:
			continue
		var x := _terrain_origin.x + (ix + rng.randf() - 0.5) * TERRAIN_CELL
		var z := _terrain_origin.y + (iz + rng.randf() - 0.5) * TERRAIN_CELL
		var foot := Vector3(x, terrain_height(x, z) - 0.6, z)
		var turn := Basis(Vector3.UP, rng.randf() * TAU)
		if rng.randf() < 0.45:
			var size := rng.randf_range(3.0, 9.0)
			spires.append(Transform3D(turn.scaled(Vector3(size * 0.5, size * rng.randf_range(1.2, 2.4), size * 0.5)), foot + Vector3.UP * size * 0.6))
		else:
			var size := rng.randf_range(2.5, 8.0)
			rocks.append(Transform3D(turn.scaled(Vector3(size, size * rng.randf_range(0.5, 0.9), size * rng.randf_range(0.7, 1.2))), foot + Vector3.UP * size * 0.15))
	var rock := SphereMesh.new()
	rock.radius = 0.5
	rock.height = 1.0
	rock.radial_segments = 7
	rock.rings = 4
	rock.material = Mats.flat(Color(0.3, 0.33, 0.4), 0.95)
	_multi(rock, rocks)
	_multi(_spike(Mats.berg_ice()), spires)
