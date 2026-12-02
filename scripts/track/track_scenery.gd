extends Node3D
## Cheap first-pass themed scenery for all 8 stages: uses GameCommon's PineTree (snowy low-poly
## MultiMesh forests) plus ultra-cheap batched MultiMeshInstance3D landmarks (3-5 draw calls per stage,
## zero textures, zero instance uniforms, shadows off on props) so mobile WebGL 2 stays fast.

const Pine := preload("res://scripts/pine_tree.gd")


func build(map: RefCounted) -> void:
	var data = map.data
	if data == null:
		return
	var stage_id := str(data.id)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(stage_id + "_scenery_v1")

	# Collect safe roadside anchor spots outside the track floor & overhead arch spots.
	var sides: Array[Dictionary] = []
	var arches: Array[Dictionary] = []
	for p in data.pieces:
		if p.launch >= 0 or p.n < 4 or p.length < 16.0:
			continue
		var step_s := 18.0
		var s := 8.0
		while s < float(p.length) - 6.0:
			var limits: Vector2 = map.limits(p.index, s)
			var h2: Vector2 = map._heading(p, s)
			var fwd := Vector3(h2.x, 0.0, h2.y).normalized()
			if fwd.length_squared() < 0.01:
				fwd = Vector3.FORWARD
			var right := fwd.cross(Vector3.UP).normalized()
			if p.roofs.is_empty():
				var center_pos: Vector3 = map.surface_point(p.index, s, 0.0, 0.0)
				arches.append({
					"pos": center_pos,
					"fwd": fwd,
					"right": right,
					"span": maxf(absf(limits.x), absf(limits.y)) + 2.2,
				})
			for side_dir: float in [-1.0, 1.0]:
				var edge_lat := (absf(limits.y) if side_dir > 0.0 else absf(limits.x)) + rng.randf_range(2.6, 7.5)
				var pos: Vector3 = map.surface_point(p.index, s, side_dir * edge_lat, 0.0)
				sides.append({
					"pos": pos,
					"fwd": fwd,
					"right": right,
					"side": side_dir,
					"edge": absf(limits.y) if side_dir > 0.0 else absf(limits.x),
					"center": map.surface_point(p.index, s, 0.0, 0.0),
				})
			s += step_s

	if sides.is_empty():
		return

	match stage_id:
		"shiverstone_peak":
			_build_shiverstone(sides, rng)
		"glacial_pass":
			_build_glacial(sides, arches, rng)
		"beach":
			_build_beach(sides, rng)
		"aurora_highway":
			_build_aurora(sides, rng)
		"underwater":
			_build_underwater(sides, rng)
		"whale":
			_build_whale(sides, arches, rng)
		"pirate_ship":
			_build_pirate(sides, arches, rng)
		"magic_castle":
			_build_castle(sides, arches, rng)
		_:
			_build_shiverstone(sides, rng)


# ---------------------------------------------------------------- per-stage builders

func _build_shiverstone(sides: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	# GameCommon PineTree snowy alpine pines (simple low-poly MultiMesh!)
	var tree_spots: Array[Dictionary] = _pick_every(sides, 2, 72, rng)
	var pine := Pine.new()
	pine.height = 10.5
	pine.droop = 0.65
	pine.snow = 0.85
	pine.whorls = 7
	pine.branches = 6
	pine.sprigs = 0
	pine.needles_inner = Color(0.10, 0.24, 0.20)
	pine.needles_outer = Color(0.20, 0.42, 0.32)
	pine.tips = Color(0.86, 0.94, 0.98)
	var pine_mesh := pine.simple().mesh(0)
	var pine_mat := Pine.needle_material()
	var pine_xforms: Array[Transform3D] = []
	for sp: Dictionary in tree_spots:
		var sc := rng.randf_range(0.75, 1.35)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc)
		pine_xforms.append(Transform3D(b, (sp["pos"] as Vector3) + Vector3.DOWN * 1.2))
	_add_multimesh("AlpinePines", pine_mesh, pine_mat, pine_xforms)

	# Snowy alpine boulders + warm slalom marker flags along bends
	var rocks: Array[Transform3D] = []
	var rock_cols: Array[Color] = []
	var flags: Array[Transform3D] = []
	var flag_cols: Array[Color] = []
	var flag_palette: Array[Color] = [Color(0.95, 0.34, 0.24), Color(0.98, 0.76, 0.22), Color(0.24, 0.68, 0.90)]
	for i in sides.size():
		var sp: Dictionary = sides[i]
		if i % 3 == 0:
			var sc := rng.randf_range(1.4, 3.4)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.65, 1.1), sc * 0.9))
			rocks.append(Transform3D(b, (sp["pos"] as Vector3) + Vector3.DOWN * 0.6))
			rock_cols.append(Color(0.86, 0.90, 0.96) if rng.randf() < 0.6 else Color(0.56, 0.60, 0.70))
		if i % 4 == 1:
			var edge_pos: Vector3 = (sp["center"] as Vector3) + (sp["right"] as Vector3) * float(sp["side"]) * (float(sp["edge"]) + 0.9)
			var b := Basis.looking_at(sp["fwd"] as Vector3, Vector3.UP)
			flags.append(Transform3D(b, edge_pos))
			flag_cols.append(flag_palette[i % flag_palette.size()])
	_add_multimesh("SnowBoulders", _rock_mesh(), _mat(Color.WHITE, 0.9, true), rocks, rock_cols)
	_add_multimesh("SlalomFlags", _flag_mesh(), _mat(Color.WHITE, 0.7, true), flags, flag_cols)


func _build_glacial(sides: Array[Dictionary], arches: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	# Frosted blue GameCommon spruce pines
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
	var pine_xforms: Array[Transform3D] = []
	for sp: Dictionary in _pick_every(sides, 4, 36, rng):
		var sc := rng.randf_range(0.7, 1.2)
		pine_xforms.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc), (sp["pos"] as Vector3) + Vector3.DOWN * 1.2))
	_add_multimesh("GlacierPines", pine.simple().mesh(1), Pine.needle_material(), pine_xforms)

	# Towering faceted glacier crystal spires
	var spires: Array[Transform3D] = []
	var spire_cols: Array[Color] = []
	for sp: Dictionary in _pick_every(sides, 2, 75, rng):
		var h := rng.randf_range(5.5, 15.0)
		var r := rng.randf_range(1.2, 3.0)
		var lean := Basis(Vector3.FORWARD, rng.randf_range(-0.22, 0.22)) * Basis(Vector3.RIGHT, rng.randf_range(-0.22, 0.22))
		var b := Basis(Vector3.UP, rng.randf() * TAU) * lean
		spires.append(Transform3D(b.scaled(Vector3(r, h, r)), (sp["pos"] as Vector3) + Vector3.DOWN * 1.5))
		spire_cols.append(Color(0.54, 0.86, 1.0).lerp(Color(0.86, 0.96, 1.0), rng.randf()))
	var crystal_mat := _mat(Color.WHITE, 0.22, true)
	crystal_mat.emission_enabled = true
	crystal_mat.emission = Color(0.24, 0.56, 0.82)
	crystal_mat.emission_energy_multiplier = 0.28
	_add_multimesh("IceSpires", _crystal_mesh(), crystal_mat, spires, spire_cols)

	# Overhead crystalline glacier arches
	var arch_xforms: Array[Transform3D] = []
	for i in range(0, arches.size(), 5):
		var a: Dictionary = arches[i]
		var span := float(a["span"])
		var b := Basis.looking_at(a["fwd"] as Vector3, Vector3.UP).scaled(Vector3(span, span * 0.72, 1.6))
		arch_xforms.append(Transform3D(b, (a["pos"] as Vector3) + Vector3.DOWN * 0.5))
	_add_multimesh("IceArches", _arch_mesh(), crystal_mat, arch_xforms)


func _build_beach(sides: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	# Curved tropical palm trunks + emerald frond crowns
	var trunks: Array[Transform3D] = []
	var crowns: Array[Transform3D] = []
	for sp: Dictionary in _pick_every(sides, 2, 64, rng):
		var sc := rng.randf_range(0.85, 1.45)
		var yaw := rng.randf() * TAU
		var lean := Basis(Vector3.RIGHT, rng.randf_range(0.12, 0.30))
		var b := Basis(Vector3.UP, yaw) * lean
		var base := (sp["pos"] as Vector3) + Vector3.DOWN * 0.8
		trunks.append(Transform3D(b.scaled(Vector3.ONE * sc), base))
		var top := base + b * Vector3(0.0, 6.8 * sc, 0.0)
		crowns.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), top))
	_add_multimesh("PalmTrunks", _palm_trunk_mesh(), _mat(Color(0.62, 0.44, 0.26), 0.88), trunks)
	_add_multimesh("PalmCrowns", _palm_crown_mesh(), _mat(Color(0.22, 0.68, 0.28), 0.75), crowns)

	# Colourful beach umbrellas + warm reef boulders
	var umb: Array[Transform3D] = []
	var umb_cols: Array[Color] = []
	var rocks: Array[Transform3D] = []
	var umb_pal: Array[Color] = [Color(0.98, 0.36, 0.32), Color(0.22, 0.78, 0.88), Color(0.98, 0.80, 0.22), Color(0.96, 0.46, 0.74)]
	for i in sides.size():
		var sp: Dictionary = sides[i]
		if i % 5 == 0:
			var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.FORWARD, rng.randf_range(-0.18, 0.18))
			umb.append(Transform3D(b.scaled(Vector3.ONE * rng.randf_range(1.1, 1.5)), (sp["pos"] as Vector3) + Vector3.DOWN * 0.3))
			umb_cols.append(umb_pal[i % umb_pal.size()])
		elif i % 3 == 1:
			var sc := rng.randf_range(1.3, 3.0)
			rocks.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * 0.65, sc)), (sp["pos"] as Vector3) + Vector3.DOWN * 0.6))
	_add_multimesh("BeachUmbrellas", _umbrella_mesh(), _mat(Color.WHITE, 0.6, true), umb, umb_cols)
	_add_multimesh("SandRocks", _rock_mesh(), _mat(Color(0.84, 0.72, 0.54), 0.9), rocks)


func _build_aurora(sides: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	# Floating celestial ice islands beside the skyway
	var islands: Array[Transform3D] = []
	var isl_cols: Array[Color] = []
	for sp: Dictionary in _pick_every(sides, 2, 56, rng):
		var sc := rng.randf_range(2.2, 5.4)
		var offset := (sp["right"] as Vector3) * float(sp["side"]) * rng.randf_range(3.0, 12.0) + Vector3.UP * rng.randf_range(-3.0, 5.0)
		islands.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * 0.8, sc)), (sp["pos"] as Vector3) + offset))
		isl_cols.append(Color(0.68, 0.86, 0.98).lerp(Color(0.56, 0.70, 0.98), rng.randf()))
	_add_multimesh("FloatingIslands", _island_mesh(), _mat(Color.WHITE, 0.55, true), islands, isl_cols)

	# Glowing translucent vertical aurora light curtains flanking the track
	var curtains: Array[Transform3D] = []
	var cur_cols: Array[Color] = []
	var a_pal: Array[Color] = [Color(0.24, 0.98, 0.78), Color(0.32, 0.76, 1.0), Color(0.70, 0.42, 1.0)]
	for i in range(0, sides.size(), 3):
		var sp: Dictionary = sides[i]
		var offset := (sp["right"] as Vector3) * float(sp["side"]) * rng.randf_range(4.0, 14.0) + Vector3.UP * rng.randf_range(4.0, 12.0)
		var b := Basis.looking_at(sp["fwd"] as Vector3, Vector3.UP).scaled(Vector3(1.0, rng.randf_range(12.0, 24.0), rng.randf_range(10.0, 18.0)))
		curtains.append(Transform3D(b, (sp["pos"] as Vector3) + offset))
		cur_cols.append(a_pal[i % a_pal.size()])
	var curtain_mat := StandardMaterial3D.new()
	curtain_mat.vertex_color_use_as_albedo = true
	curtain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	curtain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	curtain_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	curtain_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	curtain_mat.albedo_color = Color(1, 1, 1, 0.30)
	_add_multimesh("AuroraCurtains", _ribbon_mesh(), curtain_mat, curtains, cur_cols)

	# Luminous star-crystal pylons right along the edges
	var pylons: Array[Transform3D] = []
	var py_cols: Array[Color] = []
	for i in range(0, sides.size(), 4):
		var sp: Dictionary = sides[i]
		var edge_pos: Vector3 = (sp["center"] as Vector3) + (sp["right"] as Vector3) * float(sp["side"]) * (float(sp["edge"]) + 1.4)
		pylons.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(0.7, 3.8, 0.7)), edge_pos))
		py_cols.append(a_pal[(i + 1) % a_pal.size()])
	var py_mat := _mat(Color.WHITE, 0.25, true)
	py_mat.emission_enabled = true
	py_mat.emission = Color(0.45, 0.85, 0.95)
	py_mat.emission_energy_multiplier = 0.7
	_add_multimesh("AuroraPylons", _crystal_mesh(), py_mat, pylons, py_cols)


func _build_underwater(sides: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	# Tall swaying-style golden kelp ribbons
	var kelps: Array[Transform3D] = []
	var k_cols: Array[Color] = []
	for sp: Dictionary in _pick_every(sides, 2, 72, rng):
		var h := rng.randf_range(7.0, 16.0)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.1, h, 1.1))
		kelps.append(Transform3D(b, (sp["pos"] as Vector3) + Vector3.DOWN * 2.5))
		k_cols.append(Color(0.78, 0.68, 0.16).lerp(Color(0.32, 0.68, 0.34), rng.randf()))
	_add_multimesh("KelpStalks", _kelp_mesh(), _mat(Color.WHITE, 0.75, true), kelps, k_cols)

	# Bright branching reef corals
	var corals: Array[Transform3D] = []
	var c_cols: Array[Color] = []
	var c_pal: Array[Color] = [Color(0.98, 0.42, 0.48), Color(0.98, 0.62, 0.22), Color(0.74, 0.40, 0.94), Color(0.98, 0.84, 0.28)]
	for i in range(0, sides.size(), 2):
		var sp: Dictionary = sides[i]
		var sc := rng.randf_range(1.2, 2.8)
		corals.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc), (sp["pos"] as Vector3) + Vector3.DOWN * 0.4))
		c_cols.append(c_pal[i % c_pal.size()])
	_add_multimesh("ReefCorals", _coral_mesh(), _mat(Color.WHITE, 0.68, true), corals, c_cols)

	# Giant floating glowing reef bubbles hovering above
	var bubs: Array[Transform3D] = []
	for i in range(0, sides.size(), 3):
		var sp: Dictionary = sides[i]
		var sc := rng.randf_range(0.8, 2.4)
		bubs.append(Transform3D(Basis.from_scale(Vector3.ONE * sc), (sp["pos"] as Vector3) + Vector3.UP * rng.randf_range(3.0, 11.0)))
	var bub_mat := StandardMaterial3D.new()
	bub_mat.albedo_color = Color(0.74, 0.96, 1.0, 0.38)
	bub_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bub_mat.roughness = 0.08
	bub_mat.emission_enabled = true
	bub_mat.emission = Color(0.45, 0.86, 0.96)
	bub_mat.emission_energy_multiplier = 0.35
	_add_multimesh("ReefBubbles", _sphere_mesh(), bub_mat, bubs)


func _build_whale(sides: Array[Dictionary], arches: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	# Giant cozy creamy-ivory whale rib arches soaring overhead
	var ribs: Array[Transform3D] = []
	for i in range(0, arches.size(), 2):
		var a: Dictionary = arches[i]
		var span := float(a["span"]) + 1.5
		var b := Basis.looking_at(a["fwd"] as Vector3, Vector3.UP).scaled(Vector3(span, span * 0.82, 1.5))
		ribs.append(Transform3D(b, (a["pos"] as Vector3) + Vector3.DOWN * 0.8))
	_add_multimesh("WhaleRibs", _arch_mesh(), _mat(Color(0.96, 0.91, 0.84), 0.78), ribs)

	# Cute swallowed shipwreck barrels & floating warm plankton orbs
	var barrels: Array[Transform3D] = []
	var b_cols: Array[Color] = []
	var motes: Array[Transform3D] = []
	for i in range(0, sides.size(), 3):
		var sp: Dictionary = sides[i]
		var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.FORWARD, rng.randf_range(-0.35, 0.35))
		barrels.append(Transform3D(b.scaled(Vector3.ONE * rng.randf_range(1.1, 1.8)), (sp["pos"] as Vector3) + Vector3.UP * 0.4))
		b_cols.append(Color(0.72, 0.50, 0.32) if i % 2 == 0 else Color(0.86, 0.68, 0.30))
		var sc := rng.randf_range(0.45, 1.1)
		motes.append(Transform3D(Basis.from_scale(Vector3.ONE * sc), (sp["pos"] as Vector3) + Vector3.UP * rng.randf_range(3.0, 9.0)))
	_add_multimesh("SwallowedBarrels", _barrel_mesh(), _mat(Color.WHITE, 0.8, true), barrels, b_cols)
	var mote_mat := StandardMaterial3D.new()
	mote_mat.albedo_color = Color(1.0, 0.92, 0.62)
	mote_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_add_multimesh("PlanktonOrbs", _sphere_mesh(), mote_mat, motes)


func _build_pirate(sides: Array[Dictionary], arches: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	# Tall wooden ship masts with billowing cream canvas sails
	var masts: Array[Transform3D] = []
	var sails: Array[Transform3D] = []
	for i in range(0, sides.size(), 5):
		var sp: Dictionary = sides[i]
		var h := rng.randf_range(13.0, 20.0)
		var b := Basis.looking_at(sp["fwd"] as Vector3, Vector3.UP)
		var base := (sp["pos"] as Vector3) + Vector3.DOWN * 1.5
		masts.append(Transform3D(b.scaled(Vector3(0.55, h, 0.55)), base))
		sails.append(Transform3D(b.scaled(Vector3(6.0, h * 0.46, 1.0)), base + Vector3.UP * (h * 0.62)))
	_add_multimesh("ShipMasts", _pillar_mesh(), _mat(Color(0.46, 0.28, 0.16), 0.88), masts)
	_add_multimesh("ShipSails", _sail_mesh(), _mat(Color(0.96, 0.92, 0.82), 0.8), sails)

	# Stacked oak barrels along the deck edges + overhead colourful bunting arches
	var barrels: Array[Transform3D] = []
	var b_cols: Array[Color] = []
	for i in range(0, sides.size(), 2):
		var sp: Dictionary = sides[i]
		var edge_pos: Vector3 = (sp["center"] as Vector3) + (sp["right"] as Vector3) * float(sp["side"]) * (float(sp["edge"]) + 1.3)
		barrels.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.9, 1.4)), edge_pos + Vector3.UP * 0.45))
		b_cols.append(Color(0.58, 0.36, 0.20) if i % 3 != 0 else Color(0.86, 0.68, 0.24))
	_add_multimesh("DeckBarrels", _barrel_mesh(), _mat(Color.WHITE, 0.82, true), barrels, b_cols)

	var buntings: Array[Transform3D] = []
	var bun_cols: Array[Color] = []
	var bun_pal: Array[Color] = [Color(0.92, 0.28, 0.24), Color(0.98, 0.78, 0.20), Color(0.22, 0.68, 0.82), Color(0.96, 0.94, 0.88)]
	for i in range(0, arches.size(), 3):
		var a: Dictionary = arches[i]
		var span := float(a["span"])
		var b := Basis.looking_at(a["fwd"] as Vector3, Vector3.UP)
		for k in 5:
			var t := lerpf(-0.75, 0.75, float(k) / 4.0)
			var sag := (1.0 - t * t) * 1.4
			var pos: Vector3 = (a["pos"] as Vector3) + (a["right"] as Vector3) * (t * span) + Vector3.UP * (7.2 - sag)
			buntings.append(Transform3D(b.scaled(Vector3(1.1, 1.4, 1.0)), pos))
			bun_cols.append(bun_pal[(i + k) % bun_pal.size()])
	_add_multimesh("DeckBunting", _pennant_mesh(), _mat(Color.WHITE, 0.7, true), buntings, bun_cols)


func _build_castle(sides: Array[Dictionary], arches: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	# Storybook castle turrets (stone tower + conical royal blue/plum roof)
	var towers: Array[Transform3D] = []
	var roofs: Array[Transform3D] = []
	var roof_cols: Array[Color] = []
	var r_pal: Array[Color] = [Color(0.24, 0.36, 0.78), Color(0.56, 0.28, 0.74), Color(0.78, 0.26, 0.38)]
	for i in range(0, sides.size(), 3):
		var sp: Dictionary = sides[i]
		var h := rng.randf_range(9.0, 17.0)
		var r := rng.randf_range(2.2, 3.6)
		var base := (sp["pos"] as Vector3) + Vector3.DOWN * 2.0
		towers.append(Transform3D(Basis.from_scale(Vector3(r, h, r)), base))
		roofs.append(Transform3D(Basis.from_scale(Vector3(r * 1.25, r * 2.1, r * 1.25)), base + Vector3.UP * h))
		roof_cols.append(r_pal[i % r_pal.size()])
	_add_multimesh("CastleTowers", _pillar_mesh(), _mat(Color(0.84, 0.80, 0.76), 0.88), towers)
	_add_multimesh("CastleRoofs", _cone_mesh(), _mat(Color.WHITE, 0.65, true), roofs, roof_cols)

	# Floating warm glowing magic candles (inspired by GameCommon candle) + amethyst crystals
	var candles: Array[Transform3D] = []
	var flames: Array[Transform3D] = []
	for i in range(0, sides.size(), 2):
		var sp: Dictionary = sides[i]
		var edge_pos: Vector3 = (sp["center"] as Vector3) + (sp["right"] as Vector3) * float(sp["side"]) * (float(sp["edge"]) + 1.8) + Vector3.UP * rng.randf_range(2.8, 6.2)
		var h := rng.randf_range(1.2, 2.2)
		candles.append(Transform3D(Basis.from_scale(Vector3(0.28, h, 0.28)), edge_pos))
		flames.append(Transform3D(Basis.from_scale(Vector3(0.32, 0.62, 0.32)), edge_pos + Vector3.UP * (h + 0.32)))
	_add_multimesh("MagicCandles", _pillar_mesh(), _mat(Color(0.98, 0.94, 0.84), 0.7), candles)
	var flame_mat := StandardMaterial3D.new()
	flame_mat.albedo_color = Color(1.0, 0.82, 0.28)
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_add_multimesh("CandleFlames", _sphere_mesh(), flame_mat, flames)

	# Royal stone castle archways
	var arch_xforms: Array[Transform3D] = []
	for i in range(0, arches.size(), 5):
		var a: Dictionary = arches[i]
		var span := float(a["span"])
		var b := Basis.looking_at(a["fwd"] as Vector3, Vector3.UP).scaled(Vector3(span, span * 0.74, 1.7))
		arch_xforms.append(Transform3D(b, (a["pos"] as Vector3) + Vector3.DOWN * 0.5))
	_add_multimesh("CastleArches", _arch_mesh(), _mat(Color(0.78, 0.74, 0.82), 0.88), arch_xforms)


# ---------------------------------------------------------------- helpers & cheap primitive meshes

func _pick_every(src: Array[Dictionary], stride: int, cap: int, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(0, src.size(), maxi(1, stride)):
		if out.size() >= cap:
			break
		if rng.randf() < 0.85:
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
		# Front, back, inner, outer faces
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
	# Pole + triangular pennant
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
	# thin pole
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
