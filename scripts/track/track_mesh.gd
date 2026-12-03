extends RefCounted
## Builds one course's plain meshes and its collision, piece by piece. The floor you see
## and the floor you slide on are the same triangles, and every corner's height comes from
## track_map.gd. Where ways share a floor, both use the same corners down the middle.

const TrackData := preload("res://scripts/track/track_data.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const Piece := TrackData.Piece

const LAYER_WORLD := 1
const LAYER_FENCE := 4
## Columns are at most this wide where the ground is straight across, and where it curves.
const STRAIGHT := 2.5
const COLUMN := 1.15
const FINE := 0.5
## How far a flat triangle may be from the curve it stands for, each way (metres).
const CLOSE := 0.004
const THICK := 1.2
const LIP := 0.6
const LEAN := 1.2
const ROOF_COLUMNS := 12
## Kept clear under anything that passes over a fence.
const FENCE_GAP := 1.5

const ICE := Color(0.3, 0.54, 0.7)
const ROUGH := Color(0.5, 0.42, 0.6)
const WALK := Color(0.68, 0.68, 0.66)
const HILLS := Color(0.26, 0.5, 0.72)
const EDGE := Color(0.5, 0.6, 0.7)
## Every other stretch this long is a little darker, to see speed and slopes by.
const BAND := 4.0
const UNDER := Color(0.42, 0.45, 0.52)
const ROOF := Color(0.45, 0.5, 0.62)
const BLOCK := Color(0.4, 0.36, 0.36)
const PAD := Color(0.98, 0.74, 0.16)
const LANDING := Color(0.5, 0.88, 0.6)
const JUMP := Color(0.95, 0.2, 0.6)
const LAP_LINE := Color(0.9, 0.18, 0.2)
## A stripe down both sides of each way of a split.
const WAYS: Array[Color] = [Color(0.95, 0.5, 0.2), Color(0.25, 0.7, 0.4), Color(0.6, 0.4, 0.85)]

## Per-stage colour palettes & architectural skirt styles matching each stage's concept art!
const PALETTES := {
	"shiverstone_peak": {
		"ice": Color(0.24, 0.72, 0.76), "rough": Color(0.68, 0.50, 0.34), "walk": Color(0.92, 0.95, 0.98),
		"hills": Color(0.22, 0.68, 0.78), "hills_dip": Color(0.14, 0.48, 0.60),
		"edge": Color(0.97, 0.98, 1.0), "under": Color(0.76, 0.56, 0.38), "cliff_bot": Color(0.46, 0.32, 0.22),
		"roof": Color(0.68, 0.52, 0.38), "cliff_drop": 30.0, "cliff_out": 4.2,
	},
	"glacial_pass": {
		"ice": Color(0.66, 0.90, 0.98), "rough": Color(0.34, 0.56, 0.80), "walk": Color(0.88, 0.96, 1.0),
		"hills": Color(0.52, 0.84, 0.98), "hills_dip": Color(0.26, 0.56, 0.86),
		"edge": Color(0.94, 0.98, 1.0), "under": Color(0.42, 0.72, 0.94), "cliff_bot": Color(0.16, 0.38, 0.68),
		"roof": Color(0.28, 0.44, 0.76), "cliff_drop": 32.0, "cliff_out": 4.6,
	},
	"beach": {
		"ice": Color(0.38, 0.84, 0.92), "rough": Color(0.92, 0.80, 0.52), "walk": Color(0.72, 0.52, 0.32),
		"hills": Color(0.32, 0.82, 0.90), "hills_dip": Color(0.18, 0.64, 0.78),
		"edge": Color(0.96, 0.42, 0.32), "edge_alt": Color(0.98, 0.80, 0.22),
		"under": Color(0.88, 0.46, 0.28), "cliff_bot": Color(0.72, 0.34, 0.22),
		"roof": Color(0.82, 0.60, 0.36), "cliff_drop": 0.0, "cliff_out": 0.0,
	},
	"aurora_highway": {
		"ice": Color(0.26, 0.86, 0.80), "rough": Color(0.48, 0.36, 0.78), "walk": Color(0.76, 0.88, 0.98),
		"hills": Color(0.42, 0.68, 0.96), "hills_dip": Color(0.52, 0.30, 0.80),
		"edge": Color(0.66, 0.96, 0.94), "under": Color(0.22, 0.24, 0.52), "cliff_bot": Color(0.12, 0.14, 0.32),
		"roof": Color(0.34, 0.40, 0.70), "glow": Color(0.14, 0.30, 0.34), "cliff_drop": 0.0, "cliff_out": 0.0,
	},
	"underwater": {
		"ice": Color(0.26, 0.78, 0.86), "rough": Color(0.82, 0.74, 0.54), "walk": Color(0.86, 0.80, 0.62),
		"hills": Color(0.22, 0.70, 0.84), "hills_dip": Color(0.10, 0.42, 0.60),
		"edge": Color(0.68, 0.90, 0.88), "under": Color(0.24, 0.46, 0.54), "cliff_bot": Color(0.12, 0.26, 0.36),
		"roof": Color(0.22, 0.52, 0.64), "cliff_drop": 22.0, "cliff_out": 3.5,
	},
	"whale": {
		"ice": Color(0.94, 0.72, 0.74), "rough": Color(0.80, 0.54, 0.58), "walk": Color(0.94, 0.86, 0.82),
		"hills": Color(0.96, 0.76, 0.78), "hills_dip": Color(0.76, 0.48, 0.56),
		"edge": Color(0.96, 0.90, 0.84), "under": Color(0.64, 0.36, 0.44), "cliff_bot": Color(0.42, 0.22, 0.30),
		"roof": Color(0.78, 0.52, 0.58), "cliff_drop": 18.0, "cliff_out": 2.8,
	},
	"pirate_ship": {
		"ice": Color(0.70, 0.48, 0.28), "rough": Color(0.50, 0.32, 0.18), "walk": Color(0.78, 0.58, 0.36),
		"hills": Color(0.64, 0.44, 0.26), "hills_dip": Color(0.44, 0.28, 0.16),
		"edge": Color(0.86, 0.68, 0.34), "under": Color(0.44, 0.28, 0.16), "cliff_bot": Color(0.26, 0.16, 0.10),
		"roof": Color(0.46, 0.32, 0.22), "cliff_drop": 22.0, "cliff_out": 1.6,
	},
	"magic_castle": {
		"ice": Color(0.80, 0.76, 0.90), "rough": Color(0.64, 0.56, 0.68), "walk": Color(0.88, 0.84, 0.78),
		"hills": Color(0.68, 0.60, 0.90), "hills_dip": Color(0.44, 0.34, 0.70),
		"edge": Color(0.90, 0.80, 0.58), "under": Color(0.56, 0.52, 0.64), "cliff_bot": Color(0.32, 0.28, 0.42),
		"roof": Color(0.46, 0.38, 0.62), "cliff_drop": 26.0, "cliff_out": 2.4,
	},
}

var _pal: Dictionary = {}


class Row extends RefCounted:
	var s := 0.0
	## The floor's side positions, left (below 0) to right, and its corners.
	var lats := PackedFloat32Array()
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	## Where the floor stops on each side, where it was worked out with another way.
	var seam_left := false
	var seam_right := false
	var seam_at_left := Vector3.ZERO
	var seam_at_right := Vector3.ZERO
	## Left and right: floor edge, lip top, rim, foot.
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	var roof := PackedVector3Array()


## Triangles with their own corners, one lot for each thing drawn together.
class Faces extends RefCounted:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()


var data: TrackData
var map: TrackMap
var parent: Node3D
## The fence across the slip road (its collision starts off).
var slip_gate: CollisionShape3D

var _drawn_points := 0
var _drawn := Faces.new()
var _roof_drawn := Faces.new()
## Surface name -> PackedVector3Array of floor triangles.
var _floors := {}
var _edges := PackedVector3Array()
var _fences := PackedVector3Array()
var _roofs := PackedVector3Array()
## The seam corners of each apron, one a row.
var _seams: Array[PackedVector3Array] = []
var _boxes: Array[AABB] = []
## How many columns each side of each piece has.
var _counts: Array[Vector2i] = []
## What shape() made, in order, for place(): {title, faces, roof, piece} or {gate: faces}.
var _held: Array[Dictionary] = []

static var _material: StandardMaterial3D
static var _roof_material: StandardMaterial3D


func build(track_map: TrackMap, node: Node3D) -> void:
	shape(track_map)
	place(node)


## The geometry only, kept for place(): it touches no node, material or server, so it can run on
## a worker thread (the level editor does, while a drag goes on). `only`: the piece numbers to
## make (the rest are left out); empty for all.
func shape(track_map: TrackMap, only: Array = []) -> void:
	map = track_map
	data = map.data
	_pal = PALETTES.get(data.stage, {})
	for p in data.pieces:
		var box := AABB()
		if p.n > 0 and not p.pos.is_empty():
			box = AABB(p.pos[0], Vector3.ZERO)
			for at in p.pos:
				box = box.expand(at)
		_boxes.append(box.grow(20.0))
	_count_columns()
	for apron in data.aprons:
		var corners := PackedVector3Array()
		for row: Array in apron.rows:
			corners.append(map.surface_point(apron.a, row[0], row[1]))
		_seams.append(corners)
	for p in data.pieces:
		if p.launch < 0 and (only.is_empty() or only.has(p.index)):
			_build_piece(p)


## Puts what shape() made under `node`: the drawn pieces, the slip gate, blocks, posts and the
## collision. `drawn_only`: just the drawn pieces (each MeshInstance3D has meta "piece").
func place(node: Node3D, drawn_only := false) -> void:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.9
		_roof_material = _material.duplicate()
		_roof_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	parent = node
	if _pal.has("glow"):
		var glow_mat: StandardMaterial3D = _material.duplicate()
		glow_mat.emission_enabled = true
		glow_mat.emission = _pal["glow"]
		glow_mat.emission_energy_multiplier = 0.75
		_material = glow_mat
		_roof_material = glow_mat.duplicate()
		_roof_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	else:
		_material.emission_enabled = false
		_roof_material.emission_enabled = false
	for held: Dictionary in _held:
		if held.has("gate"):
			if not drawn_only:
				var body := _body("SlipGate", [held["gate"]], "edge", LAYER_FENCE)
				slip_gate = body.get_child(0)
				slip_gate.disabled = true
		else:
			_draw(held["title"], held["faces"], _roof_material if held["roof"] else _material, held["piece"])
	if drawn_only:
		return
	for b in data.blocks:
		_add_block(b)
	for s: Dictionary in data.sections:
		_add_post(s)
	_finish()


## Enough columns to follow the curve across, and the same on both sides of a join that
## isn't flat across, so their corners meet.
func _count_columns() -> void:
	for p in data.pieces:
		var sides := Vector2i.ZERO
		if p.launch < 0:
			for side in 2:
				var wide := 0.0
				var most := 0.0
				var fan := 0.0
				for i in p.n:
					fan = maxf(fan, absf(p.grade[i] * p.bend[i]) * p.step)
					var half := p.half_right[i] if side == 1 else p.half_left[i]
					var high := absf(p.rise_right[i] if side == 1 else p.rise_left[i])
					wide = maxf(wide, p.floor_right[i] if side == 1 else p.floor_left[i])
					most = maxf(most, p.curve[i] * (p.curve[i] - 1.0) * high / (half * half))
				for lump in p.relief:
					most = maxf(most, 0.5 * PI * PI * absf(lump[4]) / (lump[3] * lump[3]))
				var gap := STRAIGHT if most < 0.0005 else clampf(sqrt(8.0 * CLOSE / most), 0.35, COLUMN)
				# the rows of a steep bend fan out, so its flat triangles need to be narrower too
				gap = minf(gap, maxf(0.8, 2.0 * CLOSE / maxf(fan, 0.0001)))
				if p.follows >= 0:
					gap = minf(gap, COLUMN)
				sides[side] = maxi(4, int(ceil(wide / gap)))
		_counts.append(sides)
	for again in 4:
		for p in data.pieces:
			for k in p.next:
				var q := data.pieces[k]
				if p.launch < 0 and q.launch < 0 and absf(p.rise_left[p.n - 1]) + absf(p.rise_right[p.n - 1]) > 0.02:
					_counts[p.index] = _counts[p.index].max(_counts[k])
					_counts[k] = _counts[p.index]


# ---------------------------------------------------------------- one piece

func _build_piece(p: Piece) -> void:
	var rows := _rows(p)
	var columns := _columns(p)
	for row in rows:
		_fill(p, row, columns)
	for k in rows.size() - 1:
		_floor_cells(p, rows[k], rows[k + 1])
		for side: int in [-1, 1]:
			_side_strip(p, rows[k], rows[k + 1], side)
			_fence(p, rows[k], rows[k + 1], side)
		_quad(_drawn, rows[k].left[3], rows[k].right[3], rows[k + 1].left[3], rows[k + 1].right[3], UNDER, true)
		_roof(p, rows[k], rows[k + 1])
	_ends(p, rows)
	if p.follows >= 0:
		_make_gate(p)
	# each piece is drawn on its own, so what's off screen isn't drawn
	_held.append({"title": "Drawn", "faces": _drawn, "roof": false, "piece": p.index})
	_held.append({"title": "Roofs", "faces": _roof_drawn, "roof": true, "piece": p.index})
	_drawn = Faces.new()
	_roof_drawn = Faces.new()


func _rows(p: Piece) -> Array[Row]:
	var at := {}
	for i in p.n:
		at[snappedf(i * p.step, 0.0001)] = true
	if p.wave_count > 0 or not p.relief.is_empty() or p.follows >= 0:
		# (hills bend most, and all at once at each crest)
		var fine := FINE * 0.5 if p.wave_count > 0 else FINE
		for k in int(p.length / fine):
			at[snappedf(k * fine, 0.0001)] = true
	else:
		# more rows where it bends up or down, or the sides rise or sink quickly
		for i in p.n - 1:
			var twist := CLOSE * (1.5 if absf(p.grade[i + 1] - p.grade[i]) > 0.012 else 0.0)
			for side in 2:
				var values := p.rise_right if side == 1 else p.rise_left
				var half := p.half_right[i] if side == 1 else p.half_left[i]
				twist = maxf(twist, absf(p.tilt[i + 1] - p.tilt[i]) * half / _counts[p.index][side] * 0.25)
				twist = maxf(twist, absf(values[i + 1] - values[i]) * p.curve[i] / half * half / _counts[p.index][side] * 0.25)
			for k in range(1, mini(4, int(ceil(twist / CLOSE)))):
				at[snappedf((i + float(k) / mini(4, int(ceil(twist / CLOSE)))) * p.step, 0.0001)] = true
	var must: Array[float] = [0.0, p.length]
	for box in p.steps:
		must.append_array([box[0], box[1]])
	for jump in p.jumps:
		must.append_array([jump.s - 0.9, jump.s])
		for k in int((jump.up + jump.down) / 0.25):
			at[snappedf(jump.s - jump.up + k * 0.25, 0.0001)] = true
	for patch: Dictionary in p.patches:
		must.append_array([float(patch["from"]), float(patch["to"])])
	for roof in p.roofs:
		must.append_array([roof.x, roof.y])
	# along a shared floor, this way's rows are where the corners down the middle are
	var seams := {}
	for share in p.shares:
		var mine := 0 if share.apron.a == p.index else 2
		for k in share.apron.rows.size():
			var s: float = share.apron.rows[k][mine]
			seams[s] = [share.side, _seams[share.apron.id][k]] + (seams[s] if seams.has(s) else [])
		for s: float in at.keys():
			if (s if share.at_start else p.length - s) <= share.reach + 0.05:
				at.erase(s)
	var all: Array[float] = []
	for s: float in seams:
		all.append(clampf(s, 0.0, p.length))
	for s in must:
		_add_apart(all, clampf(s, 0.0, p.length), 0.005)
	for s: float in at:
		_add_apart(all, clampf(s, 0.0, p.length), 0.12)
	all.sort()
	var rows: Array[Row] = []
	for s in all:
		var row := Row.new()
		row.s = s
		rows.append(row)
	for s: float in seams:
		for row in rows:
			if absf(row.s - clampf(s, 0.0, p.length)) < 0.0005:
				var found: Array = seams[s]
				for k in range(0, found.size(), 2):
					if int(found[k]) < 0:
						row.seam_left = true
						row.seam_at_left = found[k + 1]
					else:
						row.seam_right = true
						row.seam_at_right = found[k + 1]
	return rows


func _add_apart(all: Array[float], s: float, least: float) -> void:
	for other in all:
		if absf(other - s) < least:
			return
	all.append(s)


## The floor's columns: shares of the floor each way, then a soft strip if it has one, and
## the edges of any steps (as metres). Each is [kind, value].
func _columns(p: Piece) -> Array[Vector2]:
	var widest := Vector2.ZERO
	var soft := Vector2.ZERO
	for i in p.n:
		widest = widest.max(Vector2(p.floor_left[i], p.floor_right[i]))
		soft = soft.max(Vector2(p.soft_left[i], p.soft_right[i]))
	var out: Array[Vector2] = []
	var count_left := _counts[p.index].x
	var count_right := _counts[p.index].y
	for k in range(count_left, 0, -1):
		out.append(Vector2(0, -float(k) / count_left))
	for k in range(0, count_right + 1):
		out.append(Vector2(0, float(k) / count_right))
	for box in p.steps:
		for lat: float in [box[2], box[3]]:
			if lat > -widest.x + 0.05 and lat < widest.y - 0.05:
				out.append(Vector2(1, lat))
	for patch: Dictionary in p.patches:
		for lat: float in [patch["left"], patch["right"]]:
			if lat > -widest.x + 0.05 and lat < widest.y - 0.05:
				out.append(Vector2(1, lat))
	for jump in p.jumps:
		for k in 5:
			out.append(Vector2(1, jump.lat - jump.half - jump.side * k / 4.0))
			out.append(Vector2(1, jump.lat + jump.half + jump.side * k / 4.0))
	# closer together beside another way, where the two floors are joined
	for share in p.shares:
		for back: float in [0.25, 0.5, 0.8, 1.15, 1.6, 2.2]:
			out.append(Vector2(3, back * share.side))
	if soft.x > 0.05:
		for k in range(1, 4):
			out.append(Vector2(2, -k / 3.0))
	if soft.y > 0.05:
		for k in range(1, 4):
			out.append(Vector2(2, k / 3.0))
	return out


func _fill(p: Piece, row: Row, columns: Array[Vector2]) -> void:
	var s := row.s
	var left := map._read(p, p.floor_left, s)
	var right := map._read(p, p.floor_right, s)
	var soft_left := map._read(p, p.soft_left, s)
	var soft_right := map._read(p, p.soft_right, s)
	for column in columns:
		match int(column.x):
			0: row.lats.append(column.y * (left if column.y < 0.0 else right))
			1: row.lats.append(clampf(column.y, -left, right))
			3: row.lats.append(maxf(0.0, right - column.y) if column.y > 0.0 else minf(0.0, -left - column.y))
			2: row.lats.append(-left + column.y * soft_left if column.y < 0.0 else right + column.y * soft_right)
	row.lats.sort()
	for lat in row.lats:
		var at := map._spot(p, s, lat)
		at.y = map._ground(p, s, lat)
		row.points.append(at)
		row.normals.append(map.normal(p.index, clampf(s, 0.02, p.length - 0.02), lat))
	var last := row.points.size() - 1
	# (a soft strip that has shrunk to nothing has its corners there too)
	for j in row.points.size():
		if row.seam_left and row.lats[j] < row.lats[0] + 0.001:
			row.points[j] = row.seam_at_left
		if row.seam_right and row.lats[j] > row.lats[last] - 0.001:
			row.points[j] = row.seam_at_right
	var foot := minf(minf(row.points[0].y, row.points[last].y), map._ground(p, s, 0.0)) - THICK
	row.left = _side(p, row, -1, row.points[0], foot)
	row.right = _side(p, row, 1, row.points[last], foot)
	row.roof = _roof_row(p, row)


func _side(p: Piece, row: Row, side: int, edge: Vector3, foot: float) -> PackedVector3Array:
	var ahead := map._heading(p, row.s)
	var out := Vector3(-ahead.y, 0.0, ahead.x) * float(side)
	var rim := map._read(p, p.rim_right if side > 0 else p.rim_left, row.s)
	var lip := map._read(p, p.lip_right if side > 0 else p.lip_left, row.s)
	# a shared floor has no edge, right up to the wedge's tip (which is between two samples)
	if row.seam_right if side > 0 else row.seam_left:
		rim = 0.0
		lip = 0.0
	var top := edge + out * minf(LIP, rim * 0.5) + Vector3.UP * lip
	var rim_at := edge + out * rim + Vector3.UP * lip
	return PackedVector3Array([edge, top, rim_at, Vector3(rim_at.x, foot, rim_at.z)])


func _colour(p: Piece, s: float, lat: float, share: float) -> Color:
	if p.lap and p.from == data.lap_joint and s < 1.2:
		return LAP_LINE if posmod(int(floor(lat / 1.2)), 2) == 0 else Color.WHITE
	for jump in p.jumps:
		if s > jump.s - 0.9 and s < jump.s and absf(lat - jump.lat) < jump.half:
			return JUMP
	for k in p.next:
		if data.pieces[k].launch >= 0 and s > p.length - 4.0:
			return PAD
	for k in p.prev:
		if data.pieces[k].launch >= 0 and s < 8.0:
			return LANDING
	if p.split >= 0 and share > 0.86:
		return WAYS[p.way % WAYS.size()]
	var settings: Dictionary = data.surfaces[map.surface_name(p.index, s, lat)]
	if bool(settings["walk"]):
		return _pal.get("walk", WALK)
	if float(settings["friction"]) > 0.2:
		return _pal.get("rough", ROUGH)
	if p.wave_count > 0:
		var hc: Color = _pal.get("hills", HILLS)
		var hd: Color = _pal.get("hills_dip", Color(0.12, 0.28, 0.5))
		return hc.lerp(hd, map.wave_dip(p.index, s))
	return _pal.get("ice", ICE)


func _floor_cells(p: Piece, a: Row, b: Row) -> void:
	var s := (a.s + b.s) * 0.5
	var last := a.lats.size() - 1
	var was_lift := Vector2.ZERO
	var slip_side: Array = []
	for j in last:
		var lat := (a.lats[j] + a.lats[j + 1] + b.lats[j] + b.lats[j + 1]) * 0.25
		# steps are boxes: each cell is wholly in one or out of it
		var lift := Vector2.ZERO
		if not p.steps.is_empty():
			var middle := map.step_height(p, s, lat)
			lift = Vector2(middle - map._step_along * (s - a.s), middle + map._step_along * (b.s - s))
			if j > 0 and (absf(lift.x - was_lift.x) > 0.001 or absf(lift.y - was_lift.y) > 0.001):
				_upright(a.points[j], b.points[j], was_lift, lift)
			was_lift = lift
			_front(p, a, j, s, lat, lift.x)
		var corners := PackedVector3Array([a.points[j] + Vector3.UP * lift.x, a.points[j + 1] + Vector3.UP * lift.x,
				b.points[j] + Vector3.UP * lift.y, b.points[j + 1] + Vector3.UP * lift.y])
		var half := (absf(a.lats[0]) if lat < 0.0 else a.lats[last])
		var colour := _colour(p, s, lat, absf(lat) / maxf(half, 0.1))
		if posmod(int(floor(s / BAND)), 2) == 1:
			colour = colour.darkened(0.14)
		var surface := map.surface_name(p.index, s, lat)
		if not _floors.has(surface):
			_floors[surface] = PackedVector3Array()
		if p.follows >= 0 and a.s > p.follow_full - 4.0:
			slip_side = _outside(p, corners)
			for shape: PackedVector3Array in slip_side:
				_fan(p, shape, colour, surface)
			continue
		var normals := PackedVector3Array([a.normals[j], a.normals[j + 1], b.normals[j], b.normals[j + 1]])
		for k: int in [0, 2, 1, 1, 2, 3]:
			_drawn.points.append(corners[k])
			_drawn.normals.append(normals[k])
			_drawn.colours.append(colour)
			_floors[surface].append(corners[k])


## The upright face between two cells side by side at different heights.
func _upright(from: Vector3, to: Vector3, left: Vector2, right: Vector2) -> void:
	_quad_both(from + Vector3.UP * left.x, to + Vector3.UP * left.y, from + Vector3.UP * right.x, to + Vector3.UP * right.y)


## The upright face where a cell starts higher or lower than the one before it.
func _front(p: Piece, a: Row, j: int, s: float, lat: float, lift: float) -> void:
	var before := map.step_height(p, a.s - 0.01, lat) if a.s > 0.01 else lift
	before += map._step_along * 0.01 if a.s > 0.01 else 0.0
	if absf(before - lift) > 0.001 and s > a.s:
		_quad_both(a.points[j] + Vector3.UP * before, a.points[j + 1] + Vector3.UP * before,
				a.points[j] + Vector3.UP * lift, a.points[j + 1] + Vector3.UP * lift)


func _quad_both(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var ec: Color = _pal.get("edge", EDGE)
	_quad(_drawn, a, b, c, d, ec)
	_quad(_drawn, b, a, d, c, ec)
	_edges.append_array([a, c, b, b, c, d])


## What is left of a slip road's cell outside the piece of the loop it runs onto.
func _outside(p: Piece, corners: PackedVector3Array) -> Array:
	var host := data.pieces[p.follows]
	var flat := PackedVector2Array()
	for k: int in [0, 1, 3, 2]:
		flat.append(Vector2(corners[k].x, corners[k].z))
	var found: Array = []
	for shape in Geometry2D.clip_polygons(flat, _outline(host)):
		if shape.size() < 3 or absf(_area(shape)) < 0.0005:
			continue
		var made := PackedVector3Array()
		for at in shape:
			var spot := Vector3(at.x, 0.0, at.y)
			map._project(p, spot, map._index_at(p, p.length - 5.0))
			spot.y = map._ground(p, map._s, map._lat)
			made.append(spot)
		found.append(made)
	return found


var _outlines := {}

func _outline(p: Piece) -> PackedVector2Array:
	if not _outlines.has(p.index):
		var line := PackedVector2Array()
		for i in p.n:
			var at := map._spot(p, i * p.step, -p.floor_left[i])
			line.append(Vector2(at.x, at.z))
		# (a little past the joint, where both end)
		var left := map._spot(p, p.length + 0.05, -p.floor_left[p.n - 1])
		var right := map._spot(p, p.length + 0.05, p.floor_right[p.n - 1])
		line.append_array([Vector2(left.x, left.z), Vector2(right.x, right.z)])
		for k in p.n:
			var i := p.n - 1 - k
			var at := map._spot(p, i * p.step, p.floor_right[i])
			line.append(Vector2(at.x, at.z))
		_outlines[p.index] = line
	return _outlines[p.index]


func _area(shape: PackedVector2Array) -> float:
	var total := 0.0
	for k in shape.size():
		total += shape[k].cross(shape[(k + 1) % shape.size()])
	return total * 0.5


func _fan(p: Piece, shape: PackedVector3Array, colour: Color, surface: String) -> void:
	var flat := PackedVector2Array()
	for at in shape:
		flat.append(Vector2(at.x, at.z))
	var order := Geometry2D.triangulate_polygon(flat)
	for k in range(0, order.size(), 3):
		var a := shape[order[k]]
		var b := shape[order[k + 1]]
		var c := shape[order[k + 2]]
		# front faces wind clockwise as seen from above
		if (b - a).cross(c - a).y > 0.0:
			var swap := b
			b = c
			c = swap
		var up := (c - a).cross(b - a).normalized()
		for at: Vector3 in [a, b, c]:
			_drawn.points.append(at)
			_drawn.normals.append(up)
			_drawn.colours.append(colour)
			_floors[surface].append(at)


func _side_strip(p: Piece, a: Row, b: Row, side: int) -> void:
	var from := a.right if side > 0 else a.left
	var to := b.right if side > 0 else b.left
	var none := from[0].distance_squared_to(from[2]) < 0.0004 and to[0].distance_squared_to(to[2]) < 0.0004
	if none:
		return
	var edge_col: Color = _pal.get("edge", EDGE)
	if _pal.has("edge_alt") and (int(floorf((a.s + b.s) * 0.05)) % 2 == 1):
		edge_col = _pal["edge_alt"]
	for k in 3:
		var colour: Color = edge_col if k < 2 else _pal.get("under", UNDER)
		if side > 0:
			_quad(_drawn, from[k], from[k + 1], to[k], to[k + 1], colour)
		else:
			_quad(_drawn, from[k + 1], from[k], to[k + 1], to[k], colour)
		_edges.append_array([from[k], to[k], from[k + 1], from[k + 1], to[k], to[k + 1]])
	# Sculpted faceted cliff/iceberg/hull/viaduct wall plunging down from the track rim (concept art!).
	var drop := float(_pal.get("cliff_drop", 0.0))
	if drop > 1.0:
		var out_d := float(_pal.get("cliff_out", 3.0))
		var out_a := (from[2] - from[0])
		out_a.y = 0.0
		out_a = out_a.normalized() if out_a.length_squared() > 0.001 else Vector3.RIGHT * float(side)
		var out_b := (to[2] - to[0])
		out_b.y = 0.0
		out_b = out_b.normalized() if out_b.length_squared() > 0.001 else Vector3.RIGHT * float(side)
		# Subtle rocky faceting variation along the cliff face
		var fac_a := 1.0 + 0.24 * sin(a.s * 0.27 + float(p.index) * 1.9)
		var fac_b := 1.0 + 0.24 * sin(b.s * 0.27 + float(p.index) * 1.9)
		var mid_a := from[3] + out_a * (out_d * 0.55 * fac_a) + Vector3.DOWN * (drop * 0.42)
		var mid_b := to[3] + out_b * (out_d * 0.55 * fac_b) + Vector3.DOWN * (drop * 0.42)
		var bot_a := from[3] + out_a * (out_d * 1.15 * fac_a) + Vector3.DOWN * drop
		var bot_b := to[3] + out_b * (out_d * 1.15 * fac_b) + Vector3.DOWN * drop
		var c_top: Color = _pal.get("under", UNDER)
		var c_bot: Color = _pal.get("cliff_bot", c_top.darkened(0.35))
		if side > 0:
			_quad(_drawn, from[3], mid_a, to[3], mid_b, c_top)
			_quad(_drawn, mid_a, bot_a, mid_b, bot_b, c_bot)
		else:
			_quad(_drawn, mid_a, from[3], mid_b, to[3], c_top)
			_quad(_drawn, bot_a, mid_a, bot_b, mid_b, c_bot)


## An unseen fence on each lip, leaning in, that only racers meet. It stops below a roof,
## and below anything that passes over.
func _fence(p: Piece, a: Row, b: Row, side: int) -> void:
	var values := p.fence_right if side > 0 else p.fence_left
	var tall := Vector2(map._read(p, values, a.s), map._read(p, values, b.s))
	if minf(tall.x, tall.y) < 0.3:
		return
	var from := (a.right if side > 0 else a.left)[1]
	var to := (b.right if side > 0 else b.left)[1]
	var ends := PackedVector3Array()
	for k in 2:
		var row := a if k == 0 else b
		var base := from if k == 0 else to
		var height := minf(tall.x if k == 0 else tall.y, _headroom(p, row, base) - 0.1)
		if height < 0.2:
			return
		var ahead := map._heading(p, row.s)
		ends.append(base + Vector3.UP * height - Vector3(-ahead.y, 0.0, ahead.x) * float(side) * LEAN * height / 9.0)
	_fences.append_array([from, to, ends[0], ends[0], to, ends[1]])


## How much open space there is above a point beside a piece's track.
func _headroom(p: Piece, row: Row, at: Vector3) -> float:
	var most := INF
	for k in row.roof.size() - 1:
		var d := row.roof[k + 1] - row.roof[k]
		var along := Vector2(d.x, d.z)
		var t := Vector2(at.x - row.roof[k].x, at.z - row.roof[k].z).dot(along) / maxf(along.length_squared(), 0.0001)
		if t >= 0.0 and t <= 1.0:
			most = minf(most, row.roof[k].y + d.y * t - at.y)
	for q in data.pieces:
		if q == p:
			continue
		if q.launch >= 0:
			most = minf(most, _under_flight(data.launches[q.launch], at))
			continue
		if not _boxes[q.index].has_point(Vector3(at.x, _boxes[q.index].get_center().y, at.z)):
			continue
		var near := 0
		var nearest := INF
		for i in range(0, q.n, 6):
			var d := Vector2(q.pos[i].x - at.x, q.pos[i].z - at.z).length_squared()
			if d < nearest and q.pos[i].y > at.y - 4.0:
				nearest = d
				near = i
		map._project(q, at, near)
		var s := map._s
		var lat := map._lat
		if s < -1.0 or s > q.length + 1.0 or lat > map._read(q, q.floor_right, s) + 4.0 or lat < -map._read(q, q.floor_left, s) - 4.0:
			continue
		var over := map._ground(q, s, clampf(lat, -map._read(q, q.floor_left, s), map._read(q, q.floor_right, s))) - at.y
		if over > 4.0:
			most = minf(most, over - THICK - FENCE_GAP)
	return most


func _under_flight(L: TrackData.Launch, at: Vector3) -> float:
	var from: Vector3 = data.joints[L.pad]["pos"]
	var off := at - from
	var along := off.dot(L.direction)
	if along < 0.0 or along > L.distance:
		return INF
	var across := absf(off.x * -L.direction.z + off.z * L.direction.x)
	if across > TrackMap.Launch.MOST_SIDE + 4.0:
		return INF
	var t := along / L.along
	return maxf(0.0, from.y + L.up * t - data.gravity * t * t * 0.5 - at.y - FENCE_GAP * 2.0)


# ---------------------------------------------------------------- roofs

func _roof_at(p: Piece, s: float) -> float:
	for roof in p.roofs:
		if s >= roof.x - 0.001 and s <= roof.y + 0.001:
			return roof.z
	return 0.0


## A plain arch over the whole width. Over a shared floor it stays up at the line down the
## middle, where the other way's arch carries on.
func _roof_row(p: Piece, row: Row) -> PackedVector3Array:
	var out := PackedVector3Array()
	var high := _roof_at(p, row.s)
	if high <= 0.0:
		return out
	var crown := map._ground(p, row.s, 0.0) + high
	for k in range(-ROOF_COLUMNS / 2, ROOF_COLUMNS / 2 + 1):
		var u := absf(k) / (ROOF_COLUMNS / 2.0)
		# closer together near the foot, where it turns down
		u = 1.0 - (1.0 - u) * (1.0 - u)
		var foot := (row.right if k > 0 else row.left)[2]
		var joined := _joined(p, row, 1 if k > 0 else -1)
		var lat := u * (row.lats[row.lats.size() - 1] if k > 0 else -row.lats[0]) + u * Vector2(foot.x, foot.z).distance_to(
				Vector2((row.right if k > 0 else row.left)[0].x, (row.right if k > 0 else row.left)[0].z))
		var at := map._spot(p, row.s, lat if k > 0 else -lat)
		if joined > 0.0:
			at.y = lerpf(crown, joined, smoothstep(0.0, 1.0, u))
		else:
			at.y = foot.y + (crown - foot.y) * pow(maxf(0.0, 1.0 - u * u * u), 1.0 / 3.0)
		out.append(at)
	return out


## The height the roof meets another way's at on this side, or 0.
func _joined(p: Piece, row: Row, side: int) -> float:
	if not (row.seam_right if side > 0 else row.seam_left):
		return 0.0
	for share in p.shares:
		if share.side == side and (row.s if share.at_start else p.length - row.s) < share.reach - 0.01:
			var mine := 0 if share.apron.a == p.index else 2
			for found: Array in share.apron.rows:
				if absf(float(found[mine]) - row.s) < 0.001:
					var mate := data.pieces[share.mate]
					var there: float = found[2 - mine]
					if _roof_at(mate, there) > 0.0:
						return (map._ground(p, row.s, 0.0) + _roof_at(p, row.s) + map._ground(mate, there, 0.0) + _roof_at(mate, there)) * 0.5
	return 0.0


func _roof(p: Piece, a: Row, b: Row) -> void:
	if a.roof.is_empty() or b.roof.is_empty() or _roof_at(p, (a.s + b.s) * 0.5) <= 0.0:
		return
	var rc: Color = _pal.get("roof", ROOF)
	for k in a.roof.size() - 1:
		_quad(_roof_drawn, a.roof[k + 1], a.roof[k], b.roof[k + 1], b.roof[k], rc)
		_roofs.append_array([a.roof[k], b.roof[k], a.roof[k + 1], a.roof[k + 1], b.roof[k], b.roof[k + 1]])
	# where a shared roof comes apart, down to the ground either side of the wedge
	for side: int in [-1, 1]:
		if (_joined(p, a, side) > 0.0) != (_joined(p, b, side) > 0.0):
			var end := a.roof.size() - 1 if side > 0 else 0
			var foot_a := (a.right if side > 0 else a.left)[2]
			var foot_b := (b.right if side > 0 else b.left)[2]
			_quad(_roof_drawn, foot_a, a.roof[end], foot_b, b.roof[end], rc)
			_roofs.append_array([foot_a, foot_b, a.roof[end], a.roof[end], foot_b, b.roof[end]])


# ---------------------------------------------------------------- ends and things

func _ends(p: Piece, rows: Array[Row]) -> void:
	var first := rows[0]
	var last := rows[rows.size() - 1]
	var has_before := false
	for k in p.prev:
		has_before = has_before or (data.pieces[k].launch < 0 and data.pieces[k].to == p.from)
	var has_after := false
	for k in p.next:
		has_after = has_after or (data.pieces[k].launch < 0 and data.pieces[k].from == p.to)
	if not has_before:
		_cap(first, THICK, true)
	if not has_after:
		var deep := THICK
		for drop: Dictionary in data.drops:
			if int(drop["piece"]) == p.index:
				deep = float(drop["height"]) + THICK
		_cap(last, deep, false, p)
	if p.type == "start" and not has_before:
		var left := first.left[1]
		var right := first.right[1]
		var tall := Vector3.UP * 9.0
		_fences.append_array([left, right, left + tall, left + tall, right, right + tall])
		_quad_both(first.left[0], first.right[0], left, right)


func _cap(row: Row, deep: float, at_start: bool, p: Piece = null) -> void:
	for j in row.points.size() - 1:
		# (as high as any step that goes on to the end)
		var lift := 0.0 if p == null else map.step_height(p, row.s - 0.01, (row.lats[j] + row.lats[j + 1]) * 0.5)
		var a := row.points[j] + Vector3.UP * lift
		var b := row.points[j + 1] + Vector3.UP * lift
		var down := Vector3.DOWN * (deep + lift)
		var uc: Color = _pal.get("under", UNDER)
		if at_start:
			_quad(_drawn, a, b, a + down, b + down, uc, true)
		else:
			_quad(_drawn, a, b, a + down, b + down, uc)
		_edges.append_array([a, a + down, b, b, a + down, b + down])


## Across the slip road, just before it reaches the loop.
func _make_gate(p: Piece) -> void:
	var s := map.slip_gate_s
	# it follows the floor and goes on below it: a straight one leaves a gap under its middle
	var from := -map._read(p, p.floor_left, s) - LIP
	var to := map._read(p, p.floor_right, s) + LIP
	var faces := PackedVector3Array()
	for k in 12:
		var low_a := map.surface_point(p.index, s, lerpf(from, to, k / 12.0), -1.0)
		var low_b := map.surface_point(p.index, s, lerpf(from, to, (k + 1) / 12.0), -1.0)
		var tall := Vector3.UP * 10.0
		faces.append_array([low_a, low_b, low_a + tall, low_a + tall, low_b, low_b + tall])
	_held.append({"gate": faces})


func _add_block(b: TrackData.Block) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = b.radius
	shape.height = b.height + 2.0
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var body := StaticBody3D.new()
	body.name = "Block%d" % b.id
	body.collision_layer = LAYER_WORLD
	body.set_meta(&"surface", data.surfaces.get(b.surface, data.surfaces["ground"]))
	body.set_meta(&"kind", b.kind)
	var slippy := PhysicsMaterial.new()
	slippy.friction = 0.0
	body.physics_material_override = slippy
	body.add_child(collider)
	var drawn := MeshInstance3D.new()
	drawn.mesh = _block_mesh()
	drawn.scale = Vector3(b.radius, shape.height, b.radius)
	body.add_child(drawn)
	# sunk in, so there's no gap under it on a slope
	body.position = map.surface_point(b.piece, b.s, b.lat, b.height - shape.height * 0.5)
	parent.add_child(body)


## A section's number and name on a tuning course, over its right side and far enough on to
## be in view from where it starts.
func _add_post(section: Dictionary) -> void:
	var on := map.ahead(int(section["piece"]), float(section["at"]) * data.pieces[int(section["piece"])].length, PackedInt32Array(), 16.0, TrackMap.State.new())
	var piece := on.piece
	var p := data.pieces[piece]
	var s := on.s
	var lat := minf(map._read(p, p.floor_right, s), 6.0)
	var sign_post := Label3D.new()
	sign_post.text = "%d\n%s" % [int(section["number"]), str(section["name"]).to_upper()]
	sign_post.font_size = 128
	sign_post.outline_size = 40
	sign_post.pixel_size = 0.013
	sign_post.width = 620.0
	sign_post.autowrap_mode = TextServer.AUTOWRAP_WORD
	sign_post.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sign_post.modulate = Color(1.0, 0.9, 0.3)
	sign_post.position = map.surface_point(piece, s, lat, 5.5)
	parent.add_child(sign_post)


## Flat quads lying on the ground where the boost pads are.
func add_pads(pads: Array) -> void:
	for pad: Dictionary in pads:
		var up := map.normal(pad["piece"], pad["s"], pad["lat"])
		var f := map._heading(data.pieces[pad["piece"]], pad["s"])
		var along := Vector3(f.x, 0.0, f.y).slide(up).normalized()
		var quad := QuadMesh.new()
		quad.size = Vector2(4.4, 9.0)
		quad.material = _pad_material()
		var drawn := MeshInstance3D.new()
		drawn.mesh = quad
		drawn.transform = Transform3D(Basis(along.cross(up), along, up), (pad["pos"] as Vector3) + up * 0.06)
		parent.add_child(drawn)


static var _pads_drawn: StandardMaterial3D

static func _pad_material() -> StandardMaterial3D:
	if _pads_drawn == null:
		_pads_drawn = StandardMaterial3D.new()
		_pads_drawn.albedo_color = Color(1.0, 0.45, 0.1)
		_pads_drawn.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _pads_drawn


static var _block: CylinderMesh

static func _block_mesh() -> Mesh:
	if _block == null:
		_block = CylinderMesh.new()
		_block.top_radius = 1.0
		_block.bottom_radius = 1.0
		_block.height = 1.0
		_block.radial_segments = 10
		_block.rings = 1
		var material := StandardMaterial3D.new()
		material.albedo_color = BLOCK
		_block.material = material
	return _block


# ---------------------------------------------------------------- putting it together

## a and b are one edge, left to right; c and d the next. Seen from above going from a to c,
## this faces up (or, with `down`, down).
func _quad(to: Faces, a: Vector3, b: Vector3, c: Vector3, d: Vector3, colour: Color, down := false) -> void:
	var corners: Array[Vector3] = [a, c, b, b, c, d]
	if down:
		corners = [a, b, c, b, d, c]
	for k: int in [0, 3]:
		var normal := (corners[k + 2] - corners[k]).cross(corners[k + 1] - corners[k])
		if normal.length_squared() < 0.0000001:
			continue
		normal = normal.normalized()
		for j in 3:
			to.points.append(corners[k + j])
			to.normals.append(normal)
			to.colours.append(colour)


## Triangles: [drawn, collision].
func triangles() -> Vector2i:
	var solid := _edges.size() + _fences.size() + _roofs.size()
	for surface: String in _floors:
		solid += (_floors[surface] as PackedVector3Array).size()
	return Vector2i(_drawn_points, solid) / 3


func _finish() -> void:
	for surface: String in _floors:
		_body("Floor_" + surface, [_floors[surface]], surface, LAYER_WORLD)
	_body("Edges", [_edges], "edge", LAYER_WORLD)
	_body("Fences", [_fences], "edge", LAYER_FENCE)
	if not _roofs.is_empty():
		_body("Roof", [_roofs], "edge", LAYER_WORLD)


func _draw(title: String, faces: Faces, material: Material, piece := -1) -> void:
	if faces.points.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces.points
	arrays[Mesh.ARRAY_NORMAL] = faces.normals
	arrays[Mesh.ARRAY_COLOR] = faces.colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.name = title
	instance.mesh = mesh
	instance.add_to_group(&"track_drawn")
	instance.set_meta(&"piece", piece)
	parent.add_child(instance, true)
	_drawn_points += faces.points.size()


func _body(title: String, face_sets: Array, surface: String, layer: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = title
	body.collision_layer = layer
	body.collision_mask = 0
	body.set_meta(&"surface", data.surfaces[surface])
	var slippy := PhysicsMaterial.new()
	slippy.friction = 0.0
	body.physics_material_override = slippy
	for faces: PackedVector3Array in face_sets:
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
	parent.add_child(body)
	return body
