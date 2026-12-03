extends Node3D
## Clean, grounded, collision-free themed scenery for all 8 stages:
## - Pre-samples every track piece (main lap, splits, launches) and rejects any prop or arch
##   that would clip or crowd ANY nearby track deck, split lane, hairpin, or overpass.
## - Places sculpted cliff/snow/sand/reef/stone plinths under roadside landmarks so nothing
##   floats in midair beside elevated tracks.
## - Uses GameCommon's PineTree plus batched MultiMeshInstance3D landmarks (zero instance uniforms,
##   shadows off on props) so mobile WebGL 2 stays fast while every stage looks cohesive and inviting.

const Pine := preload("res://scripts/pine_tree.gd")

var _track_pts: PackedVector3Array = PackedVector3Array()
var _track_r: PackedFloat32Array = PackedFloat32Array()
var _sea_y := -14.0


func build(map: RefCounted, busy_pieces: Dictionary = {}) -> void:
	var data = map.data
	if data == null:
		return
	var stage_id := str(data.stage)
	_sea_y = data.bounds.position.y - 16.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(stage_id + "_scenery_v3")
	_build_stage_base(stage_id, data.bounds)
	_build_props(map)

	# 1. Pre-sample EVERY track piece every 5m so we can guarantee zero clipping anywhere on the course.
	_track_pts = PackedVector3Array()
	_track_r = PackedFloat32Array()
	for p in data.pieces:
		if p.n < 2:
			continue
		var step := 5.0
		var s := 0.0
		while s <= float(p.length):
			var lim: Vector2 = map.limits(p.index, minf(s, float(p.length)))
			var hw := maxf(absf(lim.x), absf(lim.y))
			_track_pts.append(map.surface_point(p.index, minf(s, float(p.length)), 0.0, 0.0))
			_track_r.append(hw + 2.2)
			s += step

	# 2. Collect well-spaced, collision-checked roadside anchor spots and clean overhead arch spots.
	var sides: Array[Dictionary] = []
	var edges: Array[Dictionary] = []
	var arches: Array[Dictionary] = []
	for p in data.pieces:
		if p.launch >= 0 or p.n < 4 or p.length < 20.0:
			continue
		var is_busy: bool = busy_pieces.has(p.index)
		var step_s := 24.0
		var s := 12.0
		while s < float(p.length) - 10.0:
			var limits: Vector2 = map.limits(p.index, s)
			var h2: Vector2 = map._heading(p, s)
			var fwd := Vector3(h2.x, 0.0, h2.y).normalized()
			if fwd.length_squared() < 0.01:
				fwd = Vector3.FORWARD
			var right := fwd.cross(Vector3.UP).normalized()
			var center_pos: Vector3 = map.surface_point(p.index, s, 0.0, 0.0)
			var span := maxf(absf(limits.x), absf(limits.y)) + 2.4

			# Overhead arches ONLY on open pieces with no roofs, no tunnels/shortcuts/jumps, and clear headroom.
			if p.roofs.is_empty() and not is_busy and p.split < 0 and _arch_clear(center_pos, right, span, p.index):
				arches.append({
					"pos": center_pos,
					"fwd": fwd,
					"right": right,
					"span": span,
				})

			# Roadside landmarks & edge markers: must clear ALL track pieces (no split/hairpin clipping!).
			for side_dir: float in [-1.0, 1.0]:
				var edge_w := absf(limits.y) if side_dir > 0.0 else absf(limits.x)
				var edge_pos: Vector3 = center_pos + right * side_dir * (edge_w + 1.15)
				if _is_clear(edge_pos, 0.8, 3.5):
					edges.append({
						"pos": edge_pos,
						"fwd": fwd,
						"right": right,
						"side": side_dir,
					})
				var out_dist := edge_w + rng.randf_range(5.2, 10.5)
				var pos: Vector3 = center_pos + right * side_dir * out_dist
				if _is_clear(pos, 3.2, 12.0):
					sides.append({
						"pos": pos,
						"fwd": fwd,
						"right": right,
						"side": side_dir,
						"edge": edge_w,
						"center": center_pos,
					})
			s += step_s

	if sides.is_empty() and edges.is_empty():
		return

	match stage_id:
		"shiverstone_peak":
			_build_shiverstone(sides, edges, rng)
		"glacial_pass":
			_build_glacial(sides, edges, arches, rng)
		"beach":
			_build_beach(sides, edges, rng)
		"aurora_highway":
			_build_aurora(sides, edges, rng)
		"underwater":
			_build_underwater(sides, edges, rng)
		"whale":
			_build_whale(sides, edges, arches, rng)
		"pirate_ship":
			_build_pirate(sides, edges, arches, rng)
		"magic_castle":
			_build_castle(sides, edges, arches, rng)
		_:
			_build_shiverstone(sides, edges, rng)


## Returns true if `pos` keeps at least `radius` horizontal clearance from EVERY track ribbon
## within `vert_margin` above OR anywhere below `pos.y` (so tall plinths never poke through lower decks!).
func _is_clear(pos: Vector3, radius: float, vert_margin: float) -> bool:
	var n := _track_pts.size()
	for i in n:
		var tp := _track_pts[i]
		if tp.y > pos.y + vert_margin:
			continue
		var dx := pos.x - tp.x
		var dz := pos.z - tp.z
		var lim := _track_r[i] + radius
		if dx * dx + dz * dz < lim * lim:
			return false
	return true


## Checks both arch pillars and the overhead crown so an arch never clips a neighboring track deck.
func _arch_clear(center: Vector3, right: Vector3, span: float, _pi: int) -> bool:
	var left_foot := center - right * (span + 0.8)
	var right_foot := center + right * (span + 0.8)
	if not _is_clear(left_foot, 1.2, 6.0) or not _is_clear(right_foot, 1.2, 6.0):
		return false
	# Also ensure no overpass runs right through the arch ceiling
	var top := center + Vector3.UP * (span * 0.72)
	for i in _track_pts.size():
		var tp := _track_pts[i]
		if tp.y > center.y + 1.5 and tp.y < top.y + 3.0:
			var dx := top.x - tp.x
			var dz := top.z - tp.z
			var lim := _track_r[i] + span * 0.8
			if dx * dx + dz * dz < lim * lim:
				return false
	return true


## Builds a massive grounded island / mountain / iceberg base rising out of the sea beneath the course
## so stages sit on real worlds (like the concept art!) instead of floating over empty ocean.
func _build_stage_base(stage_id: String, bounds: AABB) -> void:
	if stage_id in ["aurora_highway", "underwater", "whale"]:
		return
	var mid := bounds.get_center()
	var rx := maxf(bounds.size.x * 0.56, 75.0)
	var rz := maxf(bounds.size.z * 0.56, 75.0)
	var base_y := bounds.position.y - 4.0
	var top_col := Color(0.92, 0.82, 0.56) # Golden beach sand
	var side_col := Color(0.76, 0.62, 0.40)
	var dome_h := 3.5
	if stage_id == "shiverstone_peak":
		top_col = Color(0.94, 0.96, 0.99)
		side_col = Color(0.72, 0.52, 0.36)
		dome_h = 6.0
	elif stage_id == "glacial_pass":
		top_col = Color(0.84, 0.94, 1.0)
		side_col = Color(0.32, 0.62, 0.88)
		dome_h = 7.0
	elif stage_id == "magic_castle":
		top_col = Color(0.46, 0.44, 0.56)
		side_col = Color(0.28, 0.26, 0.38)
		dome_h = 6.0
	elif stage_id == "pirate_ship":
		top_col = Color(0.46, 0.30, 0.18)
		side_col = Color(0.28, 0.18, 0.10)
		dome_h = 2.0

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEGS := 28
	var top_c := Vector3(mid.x, base_y + dome_h, mid.z)
	for i in SEGS:
		var a0 := float(i) / SEGS * TAU
		var a1 := float(i + 1) / SEGS * TAU
		var w0 := 0.92 + 0.12 * sin(a0 * 5.0) + 0.06 * cos(a0 * 3.0)
		var w1 := 0.92 + 0.12 * sin(a1 * 5.0) + 0.06 * cos(a1 * 3.0)
		var p0 := Vector3(mid.x + cos(a0) * rx * w0, base_y, mid.z + sin(a0) * rz * w0)
		var p1 := Vector3(mid.x + cos(a1) * rx * w1, base_y, mid.z + sin(a1) * rz * w1)
		var b0 := Vector3(mid.x + cos(a0) * rx * w0 * 1.18, _sea_y - 6.0, mid.z + sin(a0) * rz * w0 * 1.18)
		var b1 := Vector3(mid.x + cos(a1) * rx * w1 * 1.18, _sea_y - 6.0, mid.z + sin(a1) * rz * w1 * 1.18)
		st.set_color(top_col); st.add_vertex(p0)
		st.set_color(top_col); st.add_vertex(top_c)
		st.set_color(top_col); st.add_vertex(p1)
		st.set_color(side_col); st.add_vertex(p0)
		st.set_color(side_col); st.add_vertex(p1)
		st.set_color(side_col.darkened(0.25)); st.add_vertex(b0)
		st.set_color(side_col); st.add_vertex(p1)
		st.set_color(side_col.darkened(0.25)); st.add_vertex(b1)
		st.set_color(side_col.darkened(0.25)); st.add_vertex(b0)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "StageIslandBase"
	mi.mesh = st.commit()
	mi.material_override = _mat(Color.WHITE, 0.88, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _plinth_xform(base: Vector3, radius: float, yaw: float) -> Transform3D:
	# Always stretches solidly all the way down below sea level so no plinth EVER floats!
	var h := maxf(12.0, base.y - _sea_y + 6.0)
	return Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(radius, h, radius)), base + Vector3.DOWN * 0.35)


# ---------------------------------------------------------------- per-stage builders

func _build_shiverstone(sides: Array[Dictionary], edges: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	# Grounded snowy alpine cliff plinths under tree groves & chalets so nothing floats!
	var plinths: Array[Transform3D] = []
	var tree_xforms: Array[Transform3D] = []
	var rock_xforms: Array[Transform3D] = []
	var rock_cols: Array[Color] = []
	var cabin_walls: Array[Transform3D] = []
	var cabin_roofs: Array[Transform3D] = []

	var spots := _pick_every(sides, 2, 48, rng)
	for idx in spots.size():
		var sp: Dictionary = spots[idx]
		var base: Vector3 = sp["pos"] as Vector3
		var yaw := rng.randf() * TAU
		# Tall grounded snow-capped rock pillar reaching all the way down to sea level!
		var pr := rng.randf_range(4.8, 7.6)
		plinths.append(_plinth_xform(base, pr, yaw))

		if idx % 9 == 4:
			# Cozy alpine timber chalet with snow-dusted steep roof on scenic overlooks!
			var look_b := Basis.looking_at(-(sp["right"] as Vector3) * float(sp["side"]), Vector3.UP)
			cabin_walls.append(Transform3D(look_b.scaled(Vector3(4.8, 3.6, 4.0)), base + Vector3.UP * 1.4))
			cabin_roofs.append(Transform3D(look_b.scaled(Vector3(5.8, 2.8, 4.8)), base + Vector3.UP * 3.2))
		else:
			# Lush bold alpine pine grove (bigger, richer silhouettes!)
			var sc := rng.randf_range(1.25, 1.95)
			tree_xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), base + Vector3.DOWN * 0.5))
			if idx % 3 == 0:
				var off := (sp["fwd"] as Vector3) * rng.randf_range(-2.2, 2.2) + (sp["right"] as Vector3) * float(sp["side"]) * 1.4
				tree_xforms.append(Transform3D(Basis(Vector3.UP, yaw + 1.7).scaled(Vector3.ONE * sc * 0.72), base + off + Vector3.DOWN * 0.6))
			if idx % 2 == 0:
				var rsc := rng.randf_range(1.2, 2.4)
				var roff := (sp["fwd"] as Vector3) * rng.randf_range(-2.0, 2.0)
				rock_xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(rsc, rsc * 0.7, rsc * 0.9)), base + roff + Vector3.DOWN * 0.3))
				rock_cols.append(Color(0.88, 0.92, 0.97) if idx % 4 == 0 else Color(0.54, 0.59, 0.69))

	_add_multimesh("SnowPlinths", _plinth_mesh(), _mat(Color(0.76, 0.56, 0.38), 0.88), plinths)
	var pine := Pine.new()
	pine.height = 10.5
	pine.droop = 0.65
	pine.snow = 0.85
	pine.whorls = 7
	pine.branches = 6
	pine.sprigs = 0
	pine.needles_inner = Color(0.10, 0.24, 0.20)
	pine.needles_outer = Color(0.20, 0.42, 0.32)
	pine.tips = Color(0.88, 0.95, 0.99)
	_add_multimesh("AlpinePines", pine.simple().mesh(0), Pine.needle_material(), tree_xforms)
	_add_multimesh("SnowBoulders", _rock_mesh(), _mat(Color.WHITE, 0.88, true), rock_xforms, rock_cols)
	_add_multimesh("AlpineChalets", _box_mesh(), _mat(Color(0.58, 0.38, 0.22), 0.85), cabin_walls)
	_add_multimesh("ChaletRoofs", _roof_mesh(), _mat(Color(0.92, 0.95, 0.99), 0.78), cabin_roofs)

	# Cleanly spaced slalom flags framing the track edges
	var flags: Array[Transform3D] = []
	var flag_cols: Array[Color] = []
	var flag_pal: Array[Color] = [Color(0.95, 0.34, 0.24), Color(0.98, 0.76, 0.22), Color(0.24, 0.68, 0.90)]
	for i in range(0, edges.size(), 3):
		var ep: Dictionary = edges[i]
		flags.append(Transform3D(Basis.looking_at(ep["fwd"] as Vector3, Vector3.UP), ep["pos"] as Vector3))
		flag_cols.append(flag_pal[i % flag_pal.size()])
	_add_multimesh("SlalomFlags", _flag_mesh(), _mat(Color.WHITE, 0.68, true), flags, flag_cols)


func _build_glacial(sides: Array[Dictionary], edges: Array[Dictionary], arches: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var plinths: Array[Transform3D] = []
	var spires: Array[Transform3D] = []
	var spire_cols: Array[Color] = []
	var pine_xforms: Array[Transform3D] = []

	var spots := _pick_every(sides, 2, 46, rng)
	for idx in spots.size():
		var sp: Dictionary = spots[idx]
		var base: Vector3 = sp["pos"] as Vector3
		var yaw := rng.randf() * TAU
		var pr := rng.randf_range(4.8, 7.2)
		plinths.append(_plinth_xform(base, pr, yaw))

		if idx % 3 == 0:
			var sc := rng.randf_range(1.15, 1.75)
			pine_xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), base + Vector3.DOWN * 0.4))
		else:
			# Dramatic giant 3-shard glowing violet & sapphire crystal cluster!
			for k in 3:
				var h := rng.randf_range(9.5, 19.0) * (1.0 if k == 0 else rng.randf_range(0.50, 0.78))
				var r := rng.randf_range(1.6, 3.0) * (1.0 if k == 0 else 0.72)
				var ang := yaw + float(k) * 2.1
				var lean := Basis(Vector3.UP, ang) * Basis(Vector3.RIGHT, 0.06 if k == 0 else rng.randf_range(0.22, 0.40))
				var off := Vector3(cos(ang), 0.0, sin(ang)) * (0.0 if k == 0 else 1.2)
				spires.append(Transform3D(lean.scaled(Vector3(r, h, r)), base + off + Vector3.DOWN * 0.8))
				# Concept art 06_glacial_pass: dramatic glowing deep violet & sapphire crystal caverns!
				spire_cols.append(Color(0.58, 0.18, 1.0).lerp(Color(0.16, 0.46, 1.0), rng.randf()))

	_add_multimesh("GlacierPlinths", _plinth_mesh(), _mat(Color(0.68, 0.86, 0.98), 0.60), plinths)
	var pine := Pine.new()
	pine.height = 9.0
	pine.droop = 0.8
	pine.snow = 0.95
	pine.whorls = 6
	pine.branches = 5
	pine.sprigs = 0
	pine.needles_inner = Color(0.14, 0.32, 0.44)
	pine.needles_outer = Color(0.32, 0.58, 0.72)
	pine.tips = Color(0.90, 0.97, 1.0)
	_add_multimesh("GlacierPines", pine.simple().mesh(1), Pine.needle_material(), pine_xforms)

	var crystal_mat := _mat(Color.WHITE, 0.18, true)
	crystal_mat.emission_enabled = true
	crystal_mat.emission = Color(0.42, 0.24, 0.96)
	crystal_mat.emission_energy_multiplier = 0.55
	_add_multimesh("IceSpires", _crystal_mesh(), crystal_mat, spires, spire_cols)

	# Glowing crystal edge beacons along turns
	var beacons: Array[Transform3D] = []
	for i in range(0, edges.size(), 4):
		var ep: Dictionary = edges[i]
		beacons.append(Transform3D(Basis(Vector3.UP, float(i)).scaled(Vector3(0.55, 2.4, 0.55)), (ep["pos"] as Vector3) + Vector3.DOWN * 0.2))
	_add_multimesh("IceBeacons", _crystal_mesh(), crystal_mat, beacons)

	# Clean overhead crystal arches ONLY on verified clear open straights
	var arch_xforms: Array[Transform3D] = []
	for i in range(0, arches.size(), 4):
		var a: Dictionary = arches[i]
		var span := float(a["span"])
		var b := Basis.looking_at(a["fwd"] as Vector3, Vector3.UP).scaled(Vector3(span, span * 0.74, 1.6))
		arch_xforms.append(Transform3D(b, (a["pos"] as Vector3) + Vector3.DOWN * 0.5))
	_add_multimesh("IceArches", _arch_mesh(), crystal_mat, arch_xforms)


func _build_beach(sides: Array[Dictionary], edges: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var plinths: Array[Transform3D] = []
	var trunks: Array[Transform3D] = []
	var crowns: Array[Transform3D] = []
	var umb: Array[Transform3D] = []
	var umb_cols: Array[Color] = []
	var rocks: Array[Transform3D] = []
	var umb_pal: Array[Color] = [Color(0.98, 0.36, 0.32), Color(0.22, 0.78, 0.88), Color(0.98, 0.80, 0.22), Color(0.96, 0.46, 0.74)]

	var spots := _pick_every(sides, 2, 46, rng)
	for idx in spots.size():
		var sp: Dictionary = spots[idx]
		var base: Vector3 = sp["pos"] as Vector3
		var yaw := rng.randf() * TAU
		# Warm grounded sandbar pillar reaching all the way down to the island floor!
		var pr := rng.randf_range(4.8, 7.0)
		plinths.append(_plinth_xform(base, pr, yaw))

		if idx % 4 == 0:
			var b := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, rng.randf_range(-0.14, 0.14))
			umb.append(Transform3D(b.scaled(Vector3.ONE * rng.randf_range(1.5, 1.95)), base))
			umb_cols.append(umb_pal[idx % umb_pal.size()])
		else:
			var sc := rng.randf_range(1.35, 1.95)
			var lean := Basis(Vector3.RIGHT, rng.randf_range(0.12, 0.26))
			var b := Basis(Vector3.UP, yaw) * lean
			var tbase := base + Vector3.DOWN * 0.4
			trunks.append(Transform3D(b.scaled(Vector3.ONE * sc), tbase))
			crowns.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), tbase + b * Vector3(0.0, 6.8 * sc, 0.0)))
			if idx % 2 == 0:
				var rsc := rng.randf_range(1.1, 2.2)
				rocks.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(rsc, rsc * 0.55, rsc)), base + (sp["fwd"] as Vector3) * 1.8 + Vector3.DOWN * 0.2))

	_add_multimesh("SandMounds", _plinth_mesh(), _mat(Color(0.93, 0.83, 0.62), 0.9), plinths)
	_add_multimesh("PalmTrunks", _palm_trunk_mesh(), _mat(Color(0.62, 0.44, 0.26), 0.88), trunks)
	_add_multimesh("PalmCrowns", _palm_crown_mesh(), _mat(Color(0.22, 0.70, 0.28), 0.72), crowns)
	_add_multimesh("BeachUmbrellas", _umbrella_mesh(), _mat(Color.WHITE, 0.58, true), umb, umb_cols)
	_add_multimesh("SandRocks", _rock_mesh(), _mat(Color(0.80, 0.68, 0.50), 0.9), rocks)

	# Concept art 07_beach: sturdy wooden stilt pillars supporting the elevated waterslide chute!
	var stilts: Array[Transform3D] = []
	for i in range(0, edges.size(), 2):
		var ep: Dictionary = edges[i]
		var top: Vector3 = (ep["pos"] as Vector3) + Vector3.DOWN * 0.5
		stilts.append(Transform3D(Basis.from_scale(Vector3(0.45, 22.0, 0.45)), top + Vector3.DOWN * 22.0))
	_add_multimesh("BeachStilts", _pillar_mesh(), _mat(Color(0.56, 0.36, 0.20), 0.88), stilts)

	# Tropical tiki/wooden marker posts along edges
	var posts: Array[Transform3D] = []
	for i in range(0, edges.size(), 4):
		var ep: Dictionary = edges[i]
		posts.append(Transform3D(Basis.from_scale(Vector3(0.24, 1.8, 0.24)), (ep["pos"] as Vector3) + Vector3.DOWN * 0.2))
	_add_multimesh("BeachPosts", _pillar_mesh(), _mat(Color(0.58, 0.39, 0.22), 0.85), posts)


func _build_aurora(sides: Array[Dictionary], edges: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var islands: Array[Transform3D] = []
	var isl_cols: Array[Color] = []
	var curtains: Array[Transform3D] = []
	var cur_cols: Array[Color] = []
	var a_pal: Array[Color] = [Color(0.24, 0.98, 0.78), Color(0.32, 0.76, 1.0), Color(0.70, 0.42, 1.0)]

	for sp: Dictionary in _pick_every(sides, 2, 42, rng):
		var sc := rng.randf_range(2.4, 5.0)
		var offset := (sp["right"] as Vector3) * float(sp["side"]) * rng.randf_range(4.0, 12.0) + Vector3.UP * rng.randf_range(-2.5, 4.5)
		var at := (sp["pos"] as Vector3) + offset
		if _is_clear(at, sc + 2.0, 8.0):
			islands.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * 0.85, sc)), at))
			isl_cols.append(Color(0.68, 0.86, 0.98).lerp(Color(0.56, 0.70, 0.98), rng.randf()))

	for i in range(0, sides.size(), 4):
		var sp: Dictionary = sides[i]
		var offset := (sp["right"] as Vector3) * float(sp["side"]) * rng.randf_range(8.0, 18.0) + Vector3.UP * rng.randf_range(5.0, 12.0)
		var at := (sp["pos"] as Vector3) + offset
		if _is_clear(at, 4.0, 14.0):
			var b := Basis.looking_at(sp["fwd"] as Vector3, Vector3.UP).scaled(Vector3(1.0, rng.randf_range(12.0, 22.0), rng.randf_range(10.0, 16.0)))
			curtains.append(Transform3D(b, at))
			cur_cols.append(a_pal[i % a_pal.size()])

	_add_multimesh("FloatingIslands", _island_mesh(), _mat(Color.WHITE, 0.52, true), islands, isl_cols)
	var curtain_mat := StandardMaterial3D.new()
	curtain_mat.vertex_color_use_as_albedo = true
	curtain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	curtain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	curtain_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	curtain_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	curtain_mat.albedo_color = Color(1, 1, 1, 0.28)
	_add_multimesh("AuroraCurtains", _ribbon_mesh(), curtain_mat, curtains, cur_cols)

	var pylons: Array[Transform3D] = []
	var py_cols: Array[Color] = []
	for i in range(0, edges.size(), 3):
		var ep: Dictionary = edges[i]
		pylons.append(Transform3D(Basis(Vector3.UP, float(i)).scaled(Vector3(0.62, 3.4, 0.62)), ep["pos"] as Vector3))
		py_cols.append(a_pal[(i + 1) % a_pal.size()])
	var py_mat := _mat(Color.WHITE, 0.22, true)
	py_mat.emission_enabled = true
	py_mat.emission = Color(0.45, 0.85, 0.95)
	py_mat.emission_energy_multiplier = 0.7
	_add_multimesh("AuroraPylons", _crystal_mesh(), py_mat, pylons, py_cols)


func _build_underwater(sides: Array[Dictionary], edges: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var plinths: Array[Transform3D] = []
	var kelps: Array[Transform3D] = []
	var k_cols: Array[Color] = []
	var corals: Array[Transform3D] = []
	var c_cols: Array[Color] = []
	var bubs: Array[Transform3D] = []
	var c_pal: Array[Color] = [Color(0.98, 0.42, 0.48), Color(0.98, 0.62, 0.22), Color(0.74, 0.40, 0.94), Color(0.98, 0.84, 0.28)]

	var spots := _pick_every(sides, 2, 46, rng)
	for idx in spots.size():
		var sp: Dictionary = spots[idx]
		var base: Vector3 = sp["pos"] as Vector3
		var yaw := rng.randf() * TAU
		var pr := rng.randf_range(3.4, 5.0)
		plinths.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(pr, 9.5, pr)), base + Vector3.DOWN * 0.4))
		var h := rng.randf_range(7.0, 15.0)
		kelps.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(1.1, h, 1.1)), base + Vector3.DOWN * 1.2))
		k_cols.append(Color(0.78, 0.68, 0.18).lerp(Color(0.28, 0.70, 0.36), rng.randf()))
		var sc := rng.randf_range(1.2, 2.4)
		corals.append(Transform3D(Basis(Vector3.UP, yaw + 1.1).scaled(Vector3.ONE * sc), base + (sp["fwd"] as Vector3) * 1.4 + Vector3.DOWN * 0.2))
		c_cols.append(c_pal[idx % c_pal.size()])
		if idx % 2 == 0:
			var bsc := rng.randf_range(0.7, 1.8)
			bubs.append(Transform3D(Basis.from_scale(Vector3.ONE * bsc), base + Vector3.UP * rng.randf_range(3.5, 9.5)))

	_add_multimesh("ReefLedges", _plinth_mesh(), _mat(Color(0.32, 0.50, 0.56), 0.86), plinths)
	_add_multimesh("KelpStalks", _kelp_mesh(), _mat(Color.WHITE, 0.72, true), kelps, k_cols)
	_add_multimesh("ReefCorals", _coral_mesh(), _mat(Color.WHITE, 0.64, true), corals, c_cols)
	var bub_mat := StandardMaterial3D.new()
	bub_mat.albedo_color = Color(0.74, 0.96, 1.0, 0.36)
	bub_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bub_mat.roughness = 0.08
	bub_mat.emission_enabled = true
	bub_mat.emission = Color(0.45, 0.86, 0.96)
	bub_mat.emission_energy_multiplier = 0.35
	_add_multimesh("ReefBubbles", _sphere_mesh(), bub_mat, bubs)
	# Edge coral buds
	var edge_corals: Array[Transform3D] = []
	for i in range(0, edges.size(), 4):
		var ep: Dictionary = edges[i]
		edge_corals.append(Transform3D(Basis(Vector3.UP, float(i)).scaled(Vector3.ONE * 0.9), ep["pos"] as Vector3))
	_add_multimesh("EdgeCorals", _coral_mesh(), _mat(Color(0.98, 0.52, 0.58), 0.65), edge_corals)


func _build_whale(sides: Array[Dictionary], _edges: Array[Dictionary], arches: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var ribs: Array[Transform3D] = []
	for i in range(0, arches.size(), 2):
		var a: Dictionary = arches[i]
		var span := float(a["span"]) + 1.2
		var b := Basis.looking_at(a["fwd"] as Vector3, Vector3.UP).scaled(Vector3(span, span * 0.80, 1.4))
		ribs.append(Transform3D(b, (a["pos"] as Vector3) + Vector3.DOWN * 0.8))
	_add_multimesh("WhaleRibs", _arch_mesh(), _mat(Color(0.95, 0.90, 0.82), 0.78), ribs)

	var plinths: Array[Transform3D] = []
	var barrels: Array[Transform3D] = []
	var b_cols: Array[Color] = []
	var motes: Array[Transform3D] = []
	for i in range(0, sides.size(), 3):
		var sp: Dictionary = sides[i]
		var base: Vector3 = sp["pos"] as Vector3
		var yaw := rng.randf() * TAU
		plinths.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(3.2, 7.0, 3.2)), base + Vector3.DOWN * 0.5))
		var b := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, rng.randf_range(-0.28, 0.28))
		barrels.append(Transform3D(b.scaled(Vector3.ONE * rng.randf_range(1.1, 1.6)), base + Vector3.UP * 0.5))
		b_cols.append(Color(0.72, 0.50, 0.32) if i % 2 == 0 else Color(0.86, 0.68, 0.30))
		var sc := rng.randf_range(0.42, 0.95)
		motes.append(Transform3D(Basis.from_scale(Vector3.ONE * sc), base + Vector3.UP * rng.randf_range(3.5, 8.5)))
	_add_multimesh("WhaleLedges", _plinth_mesh(), _mat(Color(0.64, 0.38, 0.42), 0.85), plinths)
	_add_multimesh("SwallowedBarrels", _barrel_mesh(), _mat(Color.WHITE, 0.8, true), barrels, b_cols)
	var mote_mat := StandardMaterial3D.new()
	mote_mat.albedo_color = Color(1.0, 0.92, 0.62)
	mote_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_add_multimesh("PlanktonOrbs", _sphere_mesh(), mote_mat, motes)


func _build_pirate(sides: Array[Dictionary], edges: Array[Dictionary], arches: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var plinths: Array[Transform3D] = []
	var masts: Array[Transform3D] = []
	var sails: Array[Transform3D] = []
	for i in range(0, sides.size(), 4):
		var sp: Dictionary = sides[i]
		var base: Vector3 = sp["pos"] as Vector3
		var h := rng.randf_range(13.0, 19.0)
		var b := Basis.looking_at(sp["fwd"] as Vector3, Vector3.UP)
		plinths.append(Transform3D(b.scaled(Vector3(3.4, 9.0, 3.4)), base + Vector3.DOWN * 0.5))
		masts.append(Transform3D(b.scaled(Vector3(0.55, h, 0.55)), base + Vector3.DOWN * 1.0))
		sails.append(Transform3D(b.scaled(Vector3(5.6, h * 0.44, 1.0)), base + Vector3.UP * (h * 0.60)))
	_add_multimesh("HullSupports", _plinth_mesh(), _mat(Color(0.42, 0.26, 0.15), 0.88), plinths)
	_add_multimesh("ShipMasts", _pillar_mesh(), _mat(Color(0.48, 0.30, 0.17), 0.86), masts)
	_add_multimesh("ShipSails", _sail_mesh(), _mat(Color(0.96, 0.92, 0.82), 0.8), sails)

	var barrels: Array[Transform3D] = []
	var b_cols: Array[Color] = []
	var lanterns: Array[Transform3D] = []
	for i in range(0, edges.size(), 3):
		var ep: Dictionary = edges[i]
		var pos: Vector3 = ep["pos"] as Vector3
		barrels.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.9, 1.3)), pos + Vector3.UP * 0.45))
		b_cols.append(Color(0.58, 0.36, 0.20) if i % 3 != 0 else Color(0.86, 0.68, 0.24))
		if i % 6 == 0:
			lanterns.append(Transform3D(Basis.from_scale(Vector3.ONE * 0.52), pos + Vector3.UP * 1.45))
	_add_multimesh("DeckBarrels", _barrel_mesh(), _mat(Color.WHITE, 0.82, true), barrels, b_cols)
	var lan_mat := StandardMaterial3D.new()
	lan_mat.albedo_color = Color(1.0, 0.86, 0.40)
	lan_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_add_multimesh("DeckLanterns", _sphere_mesh(), lan_mat, lanterns)

	var buntings: Array[Transform3D] = []
	var bun_cols: Array[Color] = []
	var bun_pal: Array[Color] = [Color(0.92, 0.28, 0.24), Color(0.98, 0.78, 0.20), Color(0.22, 0.68, 0.82), Color(0.96, 0.94, 0.88)]
	for i in range(0, arches.size(), 3):
		var a: Dictionary = arches[i]
		var span := float(a["span"])
		var b := Basis.looking_at(a["fwd"] as Vector3, Vector3.UP)
		for k in 5:
			var t := lerpf(-0.72, 0.72, float(k) / 4.0)
			var sag := (1.0 - t * t) * 1.3
			var pos: Vector3 = (a["pos"] as Vector3) + (a["right"] as Vector3) * (t * span) + Vector3.UP * (7.2 - sag)
			buntings.append(Transform3D(b.scaled(Vector3(1.1, 1.4, 1.0)), pos))
			bun_cols.append(bun_pal[(i + k) % bun_pal.size()])
	_add_multimesh("DeckBunting", _pennant_mesh(), _mat(Color.WHITE, 0.7, true), buntings, bun_cols)


func _build_castle(sides: Array[Dictionary], edges: Array[Dictionary], arches: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var plinths: Array[Transform3D] = []
	var towers: Array[Transform3D] = []
	var roofs: Array[Transform3D] = []
	var roof_cols: Array[Color] = []
	var r_pal: Array[Color] = [Color(0.24, 0.36, 0.78), Color(0.56, 0.28, 0.74), Color(0.78, 0.26, 0.38)]
	for i in range(0, sides.size(), 3):
		var sp: Dictionary = sides[i]
		var base: Vector3 = sp["pos"] as Vector3
		var h := rng.randf_range(9.5, 16.5)
		var r := rng.randf_range(2.2, 3.4)
		plinths.append(Transform3D(Basis.from_scale(Vector3(r * 1.4, 11.0, r * 1.4)), base + Vector3.DOWN * 0.5))
		towers.append(Transform3D(Basis.from_scale(Vector3(r, h, r)), base + Vector3.DOWN * 1.5))
		roofs.append(Transform3D(Basis.from_scale(Vector3(r * 1.25, r * 2.1, r * 1.25)), base + Vector3.UP * (h - 1.5)))
		roof_cols.append(r_pal[i % r_pal.size()])
	_add_multimesh("CastleCrags", _plinth_mesh(), _mat(Color(0.52, 0.50, 0.60), 0.9), plinths)
	_add_multimesh("CastleTowers", _pillar_mesh(), _mat(Color(0.84, 0.80, 0.76), 0.86), towers)
	_add_multimesh("CastleRoofs", _cone_mesh(), _mat(Color.WHITE, 0.62, true), roofs, roof_cols)

	var candles: Array[Transform3D] = []
	var flames: Array[Transform3D] = []
	for i in range(0, edges.size(), 3):
		var ep: Dictionary = edges[i]
		var pos: Vector3 = (ep["pos"] as Vector3) + Vector3.UP * rng.randf_range(2.6, 5.4)
		var h := rng.randf_range(1.1, 2.0)
		candles.append(Transform3D(Basis.from_scale(Vector3(0.26, h, 0.26)), pos))
		flames.append(Transform3D(Basis.from_scale(Vector3(0.30, 0.58, 0.30)), pos + Vector3.UP * (h + 0.30)))
	_add_multimesh("MagicCandles", _pillar_mesh(), _mat(Color(0.98, 0.94, 0.84), 0.7), candles)
	var flame_mat := StandardMaterial3D.new()
	flame_mat.albedo_color = Color(1.0, 0.82, 0.28)
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_add_multimesh("CandleFlames", _sphere_mesh(), flame_mat, flames)

	var arch_xforms: Array[Transform3D] = []
	for i in range(0, arches.size(), 4):
		var a: Dictionary = arches[i]
		var span := float(a["span"])
		var b := Basis.looking_at(a["fwd"] as Vector3, Vector3.UP).scaled(Vector3(span, span * 0.74, 1.7))
		arch_xforms.append(Transform3D(b, (a["pos"] as Vector3) + Vector3.DOWN * 0.5))
	_add_multimesh("CastleArches", _arch_mesh(), _mat(Color(0.78, 0.74, 0.82), 0.86), arch_xforms)


# ---------------------------------------------------------------- helpers & stylized meshes

func _pick_every(src: Array[Dictionary], stride: int, cap: int, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(0, src.size(), maxi(1, stride)):
		if out.size() >= cap:
			break
		if rng.randf() < 0.88:
			out.append(src[i])
	return out


func _mat(col: Color, rough := 0.82, use_vcol := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.vertex_color_use_as_albedo = use_vcol
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _add_multimesh(title: String, mesh: Mesh, material: Material, xforms: Array[Transform3D], cols: Array[Color] = []) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not cols.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors and i < cols.size():
			mm.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.name = title
	mi.multimesh = mm
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Grounded sculpted cliff/mound plinth (completely flat top at y=0, broad solid base at y=-1)
## so scaling Y down to sea level NEVER creates upward spikes or floating cones!
func _plinth_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 8
	var top := Vector3(0.0, 0.0, 0.0)
	for i in segs:
		var a0 := float(i) / segs * TAU
		var a1 := float(i + 1) / segs * TAU
		var r0 := 0.94 + 0.12 * sin(a0 * 3.0)
		var r1 := 0.94 + 0.12 * sin(a1 * 3.0)
		var p0 := Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
		var p1 := Vector3(cos(a1) * r1, 0.0, sin(a1) * r1)
		var b0 := Vector3(cos(a0) * r0 * 1.38, -1.0, sin(a0) * r0 * 1.38)
		var b1 := Vector3(cos(a1) * r1 * 1.38, -1.0, sin(a1) * r1 * 1.38)
		st.add_vertex(p0); st.add_vertex(top); st.add_vertex(p1)
		st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(b0)
		st.add_vertex(p1); st.add_vertex(b1); st.add_vertex(b0)
	st.generate_normals()
	return st.commit()


func _box_mesh() -> Mesh:
	var m := BoxMesh.new()
	m.size = Vector3(1.0, 1.0, 1.0)
	return m


func _roof_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var f0 := Vector3(-0.5, 0.0, 0.5)
	var f1 := Vector3(0.5, 0.0, 0.5)
	var b0 := Vector3(-0.5, 0.0, -0.5)
	var b1 := Vector3(0.5, 0.0, -0.5)
	var rf := Vector3(0.0, 1.0, 0.5)
	var rb := Vector3(0.0, 1.0, -0.5)
	st.add_vertex(f0); st.add_vertex(rf); st.add_vertex(b0)
	st.add_vertex(b0); st.add_vertex(rf); st.add_vertex(rb)
	st.add_vertex(f1); st.add_vertex(b1); st.add_vertex(rf)
	st.add_vertex(b1); st.add_vertex(rb); st.add_vertex(rf)
	st.add_vertex(f0); st.add_vertex(f1); st.add_vertex(rf)
	st.add_vertex(b1); st.add_vertex(b0); st.add_vertex(rb)
	st.generate_normals()
	return st.commit()


func _rock_mesh() -> Mesh:
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 1.6
	m.radial_segments = 7
	m.rings = 3
	return m


func _sphere_mesh() -> Mesh:
	var m := SphereMesh.new()
	m.radius = 0.5
	m.height = 1.0
	m.radial_segments = 10
	m.rings = 5
	return m


func _pillar_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 8
	for i in segs:
		var a0 := float(i) / segs * TAU
		var a1 := float(i + 1) / segs * TAU
		var p0 := Vector3(cos(a0), 0.0, sin(a0))
		var p1 := Vector3(cos(a1), 0.0, sin(a1))
		var t0 := Vector3(cos(a0) * 0.92, 1.0, sin(a0) * 0.92)
		var t1 := Vector3(cos(a1) * 0.92, 1.0, sin(a1) * 0.92)
		st.add_vertex(p0); st.add_vertex(t0); st.add_vertex(p1)
		st.add_vertex(p1); st.add_vertex(t0); st.add_vertex(t1)
	st.generate_normals()
	return st.commit()


func _cone_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 8
	var tip := Vector3(0.0, 1.0, 0.0)
	for i in segs:
		var a0 := float(i) / segs * TAU
		var a1 := float(i + 1) / segs * TAU
		st.add_vertex(Vector3(cos(a0), 0.0, sin(a0)))
		st.add_vertex(tip)
		st.add_vertex(Vector3(cos(a1), 0.0, sin(a1)))
	st.generate_normals()
	return st.commit()


func _crystal_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 6
	var tip := Vector3(0.0, 1.0, 0.0)
	for i in segs:
		var a0 := float(i) / segs * TAU
		var a1 := float(i + 1) / segs * TAU
		var b0 := Vector3(cos(a0) * 0.75, 0.0, sin(a0) * 0.75)
		var b1 := Vector3(cos(a1) * 0.75, 0.0, sin(a1) * 0.75)
		var m0 := Vector3(cos(a0) * 0.55, 0.72, sin(a0) * 0.55)
		var m1 := Vector3(cos(a1) * 0.55, 0.72, sin(a1) * 0.55)
		st.add_vertex(b0); st.add_vertex(m0); st.add_vertex(b1)
		st.add_vertex(b1); st.add_vertex(m0); st.add_vertex(m1)
		st.add_vertex(m0); st.add_vertex(tip); st.add_vertex(m1)
	st.generate_normals()
	return st.commit()


func _arch_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 10
	var thick := 0.14
	for i in steps:
		var t0 := float(i) / steps * PI
		var t1 := float(i + 1) / steps * PI
		var r_in := 1.0 - thick
		var r_out := 1.0 + thick
		var i0 := Vector3(-cos(t0) * r_in, sin(t0) * r_in, 0.0)
		var i1 := Vector3(-cos(t1) * r_in, sin(t1) * r_in, 0.0)
		var o0 := Vector3(-cos(t0) * r_out, sin(t0) * r_out, 0.0)
		var o1 := Vector3(-cos(t1) * r_out, sin(t1) * r_out, 0.0)
		var dz := Vector3(0.0, 0.0, 0.5)
		st.add_vertex(i0 + dz); st.add_vertex(o0 + dz); st.add_vertex(i1 + dz)
		st.add_vertex(i1 + dz); st.add_vertex(o0 + dz); st.add_vertex(o1 + dz)
		st.add_vertex(i0 - dz); st.add_vertex(i1 - dz); st.add_vertex(o0 - dz)
		st.add_vertex(i1 - dz); st.add_vertex(o1 - dz); st.add_vertex(o0 - dz)
		st.add_vertex(i0 - dz); st.add_vertex(i0 + dz); st.add_vertex(i1 - dz)
		st.add_vertex(i1 - dz); st.add_vertex(i0 + dz); st.add_vertex(i1 + dz)
		st.add_vertex(o0 - dz); st.add_vertex(o1 - dz); st.add_vertex(o0 + dz)
		st.add_vertex(o1 - dz); st.add_vertex(o1 + dz); st.add_vertex(o0 + dz)
	st.generate_normals()
	return st.commit()


func _flag_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p := [Vector3(-0.08, 0, 0), Vector3(0.08, 0, 0), Vector3(0.06, 3.6, 0), Vector3(-0.06, 3.6, 0)]
	st.add_vertex(p[0]); st.add_vertex(p[3]); st.add_vertex(p[1])
	st.add_vertex(p[1]); st.add_vertex(p[3]); st.add_vertex(p[2])
	st.add_vertex(Vector3(0.06, 3.55, 0)); st.add_vertex(Vector3(1.5, 3.0, 0)); st.add_vertex(Vector3(0.06, 2.45, 0))
	st.generate_normals()
	return st.commit()


func _palm_trunk_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 6
	var rings := 5
	for r in rings:
		var t0 := float(r) / rings
		var t1 := float(r + 1) / rings
		var y0 := t0 * 7.0
		var y1 := t1 * 7.0
		var rad0 := lerpf(0.42, 0.18, t0)
		var rad1 := lerpf(0.42, 0.18, t1)
		for i in segs:
			var a0 := float(i) / segs * TAU
			var a1 := float(i + 1) / segs * TAU
			var v0 := Vector3(cos(a0) * rad0, y0, sin(a0) * rad0)
			var v1 := Vector3(cos(a1) * rad0, y0, sin(a1) * rad0)
			var v2 := Vector3(cos(a0) * rad1, y1, sin(a0) * rad1)
			var v3 := Vector3(cos(a1) * rad1, y1, sin(a1) * rad1)
			st.add_vertex(v0); st.add_vertex(v2); st.add_vertex(v1)
			st.add_vertex(v1); st.add_vertex(v2); st.add_vertex(v3)
	st.generate_normals()
	return st.commit()


func _palm_crown_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fronds := 7
	for f in fronds:
		var a := float(f) / fronds * TAU
		var dir := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-sin(a), 0.0, cos(a)) * 0.55
		var p0 := Vector3.ZERO
		var p1 := dir * 1.9 + Vector3.UP * 0.75
		var p2 := dir * 3.6 - Vector3.UP * 0.45
		st.add_vertex(p0); st.add_vertex(p1 - side); st.add_vertex(p1 + side)
		st.add_vertex(p1 - side); st.add_vertex(p2); st.add_vertex(p1 + side)
	st.generate_normals()
	return st.commit()


func _umbrella_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 8
	var top := Vector3(0.0, 2.8, 0.0)
	for i in segs:
		var a0 := float(i) / segs * TAU
		var a1 := float(i + 1) / segs * TAU
		st.add_vertex(Vector3(cos(a0) * 1.8, 2.1, sin(a0) * 1.8))
		st.add_vertex(top)
		st.add_vertex(Vector3(cos(a1) * 1.8, 2.1, sin(a1) * 1.8))
	st.add_vertex(Vector3(-0.07, 0, 0)); st.add_vertex(Vector3(-0.07, 2.6, 0)); st.add_vertex(Vector3(0.07, 0, 0))
	st.add_vertex(Vector3(0.07, 0, 0)); st.add_vertex(Vector3(-0.07, 2.6, 0)); st.add_vertex(Vector3(0.07, 2.6, 0))
	st.generate_normals()
	return st.commit()


func _island_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 7
	var top := Vector3(0.0, 0.45, 0.0)
	var bot := Vector3(0.0, -1.65, 0.0)
	for i in segs:
		var a0 := float(i) / segs * TAU
		var a1 := float(i + 1) / segs * TAU
		var r0 := Vector3(cos(a0), 0.1, sin(a0))
		var r1 := Vector3(cos(a1), 0.1, sin(a1))
		st.add_vertex(r0); st.add_vertex(top); st.add_vertex(r1)
		st.add_vertex(r0); st.add_vertex(r1); st.add_vertex(bot)
	st.generate_normals()
	return st.commit()


func _ribbon_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 6
	for i in segs:
		var z0 := lerpf(-0.5, 0.5, float(i) / segs)
		var z1 := lerpf(-0.5, 0.5, float(i + 1) / segs)
		var x0 := sin(z0 * TAU) * 1.4
		var x1 := sin(z1 * TAU) * 1.4
		st.add_vertex(Vector3(x0, -0.5, z0)); st.add_vertex(Vector3(x0, 0.5, z0)); st.add_vertex(Vector3(x1, -0.5, z1))
		st.add_vertex(Vector3(x1, -0.5, z1)); st.add_vertex(Vector3(x0, 0.5, z0)); st.add_vertex(Vector3(x1, 0.5, z1))
	st.generate_normals()
	return st.commit()


func _kelp_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 7
	for i in steps:
		var y0 := float(i) / steps
		var y1 := float(i + 1) / steps
		var x0 := sin(y0 * TAU * 1.5) * 0.25
		var x1 := sin(y1 * TAU * 1.5) * 0.25
		var w := lerpf(0.32, 0.12, y0)
		st.add_vertex(Vector3(x0 - w, y0, 0)); st.add_vertex(Vector3(x1 - w, y1, 0)); st.add_vertex(Vector3(x0 + w, y0, 0))
		st.add_vertex(Vector3(x0 + w, y0, 0)); st.add_vertex(Vector3(x1 - w, y1, 0)); st.add_vertex(Vector3(x1 + w, y1, 0))
	st.generate_normals()
	return st.commit()


func _coral_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var branches := [Vector3(0.0, 1.5, 0.0), Vector3(0.85, 1.15, 0.35), Vector3(-0.75, 1.25, -0.4), Vector3(0.25, 1.0, -0.8)]
	for tip: Vector3 in branches:
		var dir := tip.normalized()
		var side := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized() * 0.22
		var side2 := dir.cross(side).normalized() * 0.22
		var base := Vector3.ZERO
		for s: Vector3 in [side, side2, -side, -side2]:
			st.add_vertex(base + s); st.add_vertex(tip); st.add_vertex(base - s)
	st.generate_normals()
	return st.commit()


func _barrel_mesh() -> Mesh:
	var m := CylinderMesh.new()
	m.top_radius = 0.55
	m.bottom_radius = 0.55
	m.height = 1.2
	m.radial_segments = 8
	m.rings = 1
	return m


func _sail_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 4
	for r in rows:
		var y0 := lerpf(-0.5, 0.5, float(r) / rows)
		var y1 := lerpf(-0.5, 0.5, float(r + 1) / rows)
		var b0 := sin((y0 + 0.5) * PI) * 1.4
		var b1 := sin((y1 + 0.5) * PI) * 1.4
		st.add_vertex(Vector3(-0.5, y0, b0)); st.add_vertex(Vector3(-0.5, y1, b1)); st.add_vertex(Vector3(0.5, y0, b0))
		st.add_vertex(Vector3(0.5, y0, b0)); st.add_vertex(Vector3(-0.5, y1, b1)); st.add_vertex(Vector3(0.5, y1, b1))
	st.generate_normals()
	return st.commit()


func _pennant_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.add_vertex(Vector3(-0.5, 0.0, 0.0))
	st.add_vertex(Vector3(0.5, 0.0, 0.0))
	st.add_vertex(Vector3(0.0, -1.0, 0.0))
	st.generate_normals()
	return st.commit()


# ---------------------------------------------------------------- props put by hand

## The props a piece can be given by hand (its `props`, from the level editor), each drawn with
## one of the stages' own meshes.
const PROP_KINDS: Array[String] = ["pine", "rock", "cabin", "flag", "crystal", "arch", "palm", "umbrella", "kelp", "coral", "barrel", "tower"]


## Every piece's hand-put props: at its share `at` of the piece, `side` metres right of the middle,
## turned `yaw` degrees from the track's heading, `scale` times the stage's size. Off the floor,
## each stands on a plinth down to the sea, as the stages' own scenery does.
func _build_props(map: RefCounted) -> void:
	var groups := {}
	for p in map.data.pieces:
		if p.launch >= 0 or p.n < 2:
			continue
		for prop: Dictionary in p.props:
			var kind := str(prop.get("kind", "pine"))
			var s := clampf(float(prop.get("at", 0.5)), 0.0, 1.0) * float(p.length)
			var side := float(prop.get("side", 0.0))
			var sc := maxf(float(prop.get("scale", 1.0)), 0.05)
			var h2: Vector2 = map._heading(p, s)
			var fwd := Vector3(h2.x, 0.0, h2.y).normalized()
			if fwd.length_squared() < 0.01:
				fwd = Vector3.FORWARD
			var lim: Vector2 = map.limits(p.index, s)
			var base: Vector3
			if side >= lim.x and side <= lim.y:
				base = map.surface_point(p.index, s, side, 0.0)
			else:
				var right := fwd.cross(Vector3.UP).normalized()
				base = map.surface_point(p.index, s, 0.0, 0.0) + right * side
				_prop_part(groups, "plinth", _plinth_xform(base, 2.6 * sc, 0.0))
			var b := Basis.looking_at(fwd, Vector3.UP).rotated(Vector3.UP, deg_to_rad(float(prop.get("yaw", 0.0))))
			match kind:
				"pine":
					_prop_part(groups, "pine", Transform3D(b.scaled(Vector3.ONE * 1.5 * sc), base + Vector3.DOWN * 0.5))
				"rock":
					_prop_part(groups, "rock", Transform3D(b.scaled(Vector3(1.8, 1.3, 1.6) * sc), base + Vector3.DOWN * 0.3))
				"cabin":
					_prop_part(groups, "cabin", Transform3D(b.scaled(Vector3(4.8, 3.6, 4.0) * sc), base + Vector3.UP * 1.4 * sc))
					_prop_part(groups, "cabin_roof", Transform3D(b.scaled(Vector3(5.8, 2.8, 4.8) * sc), base + Vector3.UP * 3.2 * sc))
				"flag":
					_prop_part(groups, "flag", Transform3D(b.scaled(Vector3.ONE * sc), base))
				"crystal":
					_prop_part(groups, "crystal", Transform3D(b.scaled(Vector3(1.6, 6.0, 1.6) * sc), base + Vector3.DOWN * 0.8))
				"arch":
					_prop_part(groups, "arch", Transform3D(b.scaled(Vector3(9.0, 9.0, 1.5) * sc), base + Vector3.DOWN * 0.5))
				"palm":
					_prop_part(groups, "palm", Transform3D(b.scaled(Vector3.ONE * 1.4 * sc), base))
					_prop_part(groups, "palm_crown", Transform3D(b.scaled(Vector3.ONE * 1.4 * sc), base + Vector3.UP * 6.8 * 1.4 * sc))
				"umbrella":
					_prop_part(groups, "umbrella", Transform3D(b.scaled(Vector3.ONE * 1.7 * sc), base))
				"kelp":
					_prop_part(groups, "kelp", Transform3D(b.scaled(Vector3(1.1, 6.0, 1.1) * sc), base + Vector3.DOWN * 1.2))
				"coral":
					_prop_part(groups, "coral", Transform3D(b.scaled(Vector3.ONE * 1.6 * sc), base + Vector3.DOWN * 0.2))
				"barrel":
					_prop_part(groups, "barrel", Transform3D(b.scaled(Vector3.ONE * 1.3 * sc), base + Vector3.UP * 0.5 * sc))
				"tower":
					_prop_part(groups, "tower", Transform3D(b.scaled(Vector3(2.2, 12.0, 2.2) * sc), base + Vector3.DOWN * 1.5))
					_prop_part(groups, "tower_roof", Transform3D(b.scaled(Vector3(2.75, 4.6, 2.75) * sc), base + Vector3.UP * (12.0 * sc - 1.5)))
	if groups.is_empty():
		return
	var looks := {
		"plinth": [_plinth_mesh, _mat(Color(0.62, 0.52, 0.44), 0.9)],
		"rock": [_rock_mesh, _mat(Color(0.6, 0.63, 0.7), 0.88)],
		"cabin": [_box_mesh, _mat(Color(0.58, 0.38, 0.22), 0.85)],
		"cabin_roof": [_roof_mesh, _mat(Color(0.92, 0.95, 0.99), 0.78)],
		"flag": [_flag_mesh, _mat(Color(0.95, 0.34, 0.24), 0.68)],
		"crystal": [_crystal_mesh, _mat(Color(0.7, 0.9, 1.0), 0.4)],
		"arch": [_arch_mesh, _mat(Color(0.78, 0.74, 0.82), 0.86)],
		"palm": [_palm_trunk_mesh, _mat(Color(0.62, 0.44, 0.26), 0.88)],
		"palm_crown": [_palm_crown_mesh, _mat(Color(0.22, 0.70, 0.28), 0.72)],
		"umbrella": [_umbrella_mesh, _mat(Color(0.96, 0.42, 0.36), 0.58)],
		"kelp": [_kelp_mesh, _mat(Color(0.3, 0.62, 0.36), 0.72)],
		"coral": [_coral_mesh, _mat(Color(0.98, 0.52, 0.58), 0.65)],
		"barrel": [_barrel_mesh, _mat(Color(0.6, 0.4, 0.24), 0.8)],
		"tower": [_pillar_mesh, _mat(Color(0.84, 0.80, 0.76), 0.86)],
		"tower_roof": [_cone_mesh, _mat(Color(0.42, 0.46, 0.78), 0.62)],
	}
	for part: String in groups:
		var xforms: Array[Transform3D] = []
		xforms.assign(groups[part])
		if part == "pine":
			var pine := Pine.new()
			pine.height = 10.5
			pine.snow = 0.6
			_add_multimesh("Props_pine", pine.simple().mesh(0), Pine.needle_material(), xforms)
		else:
			var look: Array = looks[part]
			_add_multimesh("Props_" + part, (look[0] as Callable).call(), look[1], xforms)


static func _prop_part(groups: Dictionary, part: String, xform: Transform3D) -> void:
	if not groups.has(part):
		groups[part] = []
	(groups[part] as Array).append(xform)
