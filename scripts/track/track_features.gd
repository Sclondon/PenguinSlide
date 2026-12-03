extends Node3D
## Extra track set-pieces layered cleanly onto the new looping stages:
## - Grind rails (elevated golden/cyan bars you snap onto, grind with sparks, and hop off)
## - Full 360-degree loop tunnels (cylindrical translucent tubes you can steer all the way around)
## - Elevated skinny risky shortcut paths (narrow guardrailless catwalks above the track with item bubbles)
## - Boosted jumps (glowing chevron launch ramps that give big air + speed burst for tricks)

const Items := preload("res://scripts/items.gd")
const CurrentBeltShader := preload("res://shaders/current_belt.gdshader")
const LAYER_WORLD := 1

## [{piece, from_s, to_s, lat, lift, points: PackedVector3Array, tangents: PackedVector3Array, ups: PackedVector3Array, length}]
var rails: Array[Dictionary] = []
## [{piece, from_s, to_s, radius}]
var tunnels: Array[Dictionary] = []
## [{piece, from_s, to_s, lat, lift, half_width}]
var shortcuts: Array[Dictionary] = []
## [{piece, s, lat, pos, forward, up, half_w, half_l, boost, launch, kick}]
var boost_jumps: Array[Dictionary] = []
## [{id, piece, s, lat, pos, forward, radius, boost, kick}]
var boost_rings: Array[Dictionary] = []
## [{piece, from_s, to_s, lat, half_w, accel}]
var water_belts: Array[Dictionary] = []
## Bonus item bubble dicts (same schema as track_objects.gd) to append to track.bubbles.
var extra_bubbles: Array = []

var _map: RefCounted
var _ring_nodes: Array[Node3D] = []
## Piece indices that already hold a set-piece (also read by track_scenery.gd to avoid overlaps).
var used_pieces := {}
var _next_bubble := 0


func _process(delta: float) -> void:
	for rn: Node3D in _ring_nodes:
		if is_instance_valid(rn):
			rn.rotate_object_local(Vector3.FORWARD, delta * 1.6)


func _piece_busy(pi: int, allow_adjacent := false) -> bool:
	if used_pieces.has(pi):
		return true
	if not allow_adjacent and (used_pieces.has(pi - 1) or used_pieces.has(pi + 1)):
		return true
	return false


## The set pieces a piece can be given by hand (a plan's `set_piece`, from the level editor).
## Any other piece is left to the automatic picks below, unless its `set_piece` is "none".
const KINDS: Array[String] = ["loop", "shortcut", "ramp", "rail_left", "rail_right", "belt", "ring"]


func build(map: RefCounted, next_bubble_id: int) -> void:
	_map = map
	var data = map.data
	used_pieces = {}
	_next_bubble = next_bubble_id
	# Set pieces placed by hand first, on whichever piece they were put on (multiple per piece supported!).
	for p in data.pieces:
		if p.launch >= 0 or p.n < 2:
			continue
		if not p.features.is_empty():
			for feat: Dictionary in p.features:
				var fk := str(feat.get("kind", ""))
				if fk in KINDS:
					_place(p, fk, feat)
		elif p.set_piece in KINDS:
			_place(p, p.set_piece)
	var first_lap_piece: int = int(data.lap[0]) if not data.lap.is_empty() else -1
	var candidates: Array = []
	for pi: int in data.lap:
		if pi == first_lap_piece:
			continue # Keep start line & opening stretch completely clean and readable.
		var p = data.pieces[pi]
		if p.launch >= 0 or p.wave_count > 0 or p.n < 6 or p.length < 34.0 or p.set_piece != "" or not p.features.is_empty():
			continue
		candidates.append(p)
	if candidates.is_empty():
		return

	# Spread selections evenly across the lap so features feel intentional and well-paced,
	# NEVER stacked on the same piece or clumped together.

	# 1. Full 360-degree loop tunnel (at most 1 per stage, on a wide open non-split piece).
	for p in candidates:
		if not p.roofs.is_empty() or p.split >= 0 or p.length < 44.0 or _piece_busy(p.index, true):
			continue
		if _min_half_width(p) < 8.5:
			continue
		if float(p.length) * 0.84 - float(p.length) * 0.16 < 28.0:
			continue
		_place(p, "loop")
		break

	# 2. Elevated skinny risky shortcut path (1 per stage on a long open piece).
	for p in candidates:
		if _piece_busy(p.index) or not p.roofs.is_empty() or p.split >= 0 or p.length < 48.0:
			continue
		if _min_half_width(p) < 7.8:
			continue
		_place(p, "shortcut")
		break

	# 3. Big sweeping arcade ski-jump ramps + 1 aligned aerial Boost Ring each (2 per stage, dedicated pieces).
	var jump_count := 0
	for p in candidates:
		if jump_count >= 2:
			break
		if _piece_busy(p.index) or not p.roofs.is_empty() or p.length < 40.0:
			continue
		if _min_half_width(p) < 6.5:
			continue
		_place(p, "ramp")
		jump_count += 1

	# 4. Grind rails (2 per stage, on dedicated pieces, cleanly off to one side).
	var rail_count := 0
	for p in candidates:
		if rail_count >= 2:
			break
		if _piece_busy(p.index) or p.length < 36.0:
			continue
		if _min_half_width(p) < 6.4:
			continue
		_place(p, "rail_left" if rail_count % 2 == 0 else "rail_right")
		rail_count += 1

	# 5. Moving Water Conveyor Belts (1-2 per stage, on dedicated wide open pieces).
	var belt_count := 0
	for p in candidates:
		if belt_count >= 2:
			break
		if _piece_busy(p.index, true) or p.length < 38.0:
			continue
		if _min_half_width(p) < 6.8:
			continue
		_place(p, "belt")
		belt_count += 1

	# 6. Track-level glowing Boost Rings (1-2 per stage, on dedicated open pieces only).
	var ground_rings := 0
	for p in candidates:
		if ground_rings >= 2:
			break
		if _piece_busy(p.index, true) or p.length < 34.0:
			continue
		_place(p, "ring")
		ground_rings += 1


## Upgrade the course's built-in small jump lips into real arcade launch triggers.
func _upgrade_jumps(data) -> void:
	for pi: int in data.lap:
		var p = data.pieces[pi]
		for j in p.jumps:
			var jpos: Vector3 = _map.surface_point(p.index, float(j.s), float(j.lat), 0.0)
			var jup: Vector3 = _map.normal(p.index, float(j.s), float(j.lat))
			var jh2: Vector2 = _map._heading(p, float(j.s))
			var jfwd := Vector3(jh2.x, 0.0, jh2.y).slide(jup).normalized()
			boost_jumps.append({"piece": p.index, "s": float(j.s), "lat": float(j.lat), "pos": jpos, "forward": jfwd,
					"up": jup, "half_w": float(j.half) + 0.8, "half_l": 3.5, "boost": 1.15, "launch": 15.0, "kick": 10.0})


## Puts one set piece of a kind (see KINDS) on a piece, sized to it, and marks the piece used.
## A hand-placed one (the piece's set_piece) takes any of its set_place numbers; the rest, and
## every automatic one, are the kind's own.
func _place(p, kind: String, custom_put: Variant = null) -> void:
	var data = _map.data
	var min_w := _min_half_width(p)
	var length := float(p.length)
	var put: Dictionary = custom_put if custom_put is Dictionary else (p.set_place if p.set_piece == kind else {})
	match kind:
		"loop":
			var span := _span(put, length, length * 0.16, length * 0.84)
			var from_s: float = span.x
			var to_s: float = span.y
			var radius := float(put.get("height", clampf(min_w * 0.72, 6.2, 8.0)))
			tunnels.append({"piece": p.index, "from_s": from_s, "to_s": to_s, "radius": radius})
			used_pieces[p.index] = "tunnel"
			_build_tunnel_mesh(p, from_s, to_s, radius)
			var mid_s: float = (from_s + to_s) * 0.5
			var c_pos := _tunnel_point(p.index, mid_s, PI, radius, 1.05)
			extra_bubbles.append(_make_bubble(data.id, _next_bubble + extra_bubbles.size(), p.index, mid_s, 0.0, c_pos, true))
		"shortcut":
			var lat := float(put.get("lat", minf(min_w * 0.50, 5.0)))
			var span := _span(put, length, length * 0.10, length * 0.88)
			var from_s: float = span.x
			var to_s: float = span.y
			var lift := float(put.get("height", 3.6))
			var half_w := 1.7
			shortcuts.append({"piece": p.index, "from_s": from_s, "to_s": to_s, "lat": lat, "lift": lift, "half_width": half_w})
			used_pieces[p.index] = "shortcut"
			_build_shortcut_mesh(p, from_s, to_s, lat, lift, half_w)
			for frac: float in [0.35, 0.68]:
				var bs := lerpf(from_s, to_s, frac)
				var bpos: Vector3 = _map.surface_point(p.index, bs, lat, lift + 1.15)
				extra_bubbles.append(_make_bubble(data.id, _next_bubble + extra_bubbles.size(), p.index, bs, lat, bpos, true))
			var end_pos: Vector3 = _map.surface_point(p.index, to_s - 2.0, lat, lift)
			var end_up: Vector3 = _map.normal(p.index, to_s - 2.0, lat)
			var h2: Vector2 = _map._heading(p, to_s - 2.0)
			var end_fwd := Vector3(h2.x, 0.0, h2.y).slide(end_up).normalized()
			boost_jumps.append({"piece": p.index, "s": to_s - 2.0, "lat": lat, "pos": end_pos, "forward": end_fwd,
					"up": end_up, "half_w": half_w * 1.15, "half_l": 4.2, "boost": 0.70, "launch": 10.5, "kick": 5.5})
			_build_boost_jump_mesh(end_pos, end_fwd, end_up, half_w * 1.9, 6.8, 1.55)
		"ramp":
			var js: float = clampf(float(put.get("at", 0.42)) * length, 0.0, length)
			var lat := float(put.get("lat", 0.0))
			var ramp_long := float(put.get("length", 9.6))
			var rise := float(put.get("height", 2.35))
			var pos: Vector3 = _map.surface_point(p.index, js, lat, 0.0)
			var up: Vector3 = _map.normal(p.index, js, lat)
			var h2: Vector2 = _map._heading(p, js)
			var fwd := Vector3(h2.x, 0.0, h2.y).slide(up).normalized()
			boost_jumps.append({"piece": p.index, "s": js + 2.2, "lat": lat, "pos": pos, "forward": fwd,
					"up": up, "half_w": 3.4, "half_l": ramp_long * 0.5, "boost": 0.75, "launch": 11.5, "kick": 6.0})
			_build_boost_jump_mesh(pos, fwd, up, 5.8, ramp_long, rise)
			var ring_s := minf(length - 5.0, js + 16.0)
			var rpos: Vector3 = _map.surface_point(p.index, ring_s, lat, 6.2)
			var rh2: Vector2 = _map._heading(p, ring_s)
			var rfwd := Vector3(rh2.x, 0.0, rh2.y).normalized()
			_add_boost_ring(p.index, ring_s, lat, rpos, rfwd, 3.3, 0.65, 5.0)
			used_pieces[p.index] = "jump"
		"rail_left", "rail_right":
			var side := -1.0 if kind == "rail_left" else 1.0
			var lat := float(put.get("lat", side * minf(min_w * 0.46, 4.4)))
			var span := _span(put, length, length * 0.16, length * 0.82)
			rails.append(_build_rail(p, span.x, span.y, lat, float(put.get("height", 0.92))))
			used_pieces[p.index] = "rail"
		"belt":
			var from_s: float = length * 0.16
			var span := _span(put, length, from_s, minf(length * 0.84, from_s + 36.0))
			var lat := float(put.get("lat", 0.0))
			var half_w := minf(2.9, min_w * 0.38)
			water_belts.append({"piece": p.index, "from_s": span.x, "to_s": span.y, "lat": lat, "half_w": half_w, "accel": 14.0})
			_build_water_belt_mesh(p, span.x, span.y, lat, half_w)
			used_pieces[p.index] = "belt"
		"ring":
			var rs: float = clampf(float(put.get("at", 0.55)) * length, 0.0, length)
			var lat := float(put.get("lat", 0.0))
			var rpos: Vector3 = _map.surface_point(p.index, rs, lat, float(put.get("height", 2.5)))
			var rh2: Vector2 = _map._heading(p, rs)
			var rfwd := Vector3(rh2.x, 0.0, rh2.y).normalized()
			_add_boost_ring(p.index, rs, lat, rpos, rfwd, 3.1, 0.70, 5.5)
			used_pieces[p.index] = "ring"


## From and to (metres) of a set piece along its piece: the kind's own unless `put` has its
## middle (`at`, a share of the length) or its `length`; kept on the piece.
static func _span(put: Dictionary, length: float, from_s: float, to_s: float) -> Vector2:
	if not put.has("at") and not put.has("length"):
		return Vector2(from_s, to_s)
	var mid := float(put.get("at", (from_s + to_s) * 0.5 / maxf(length, 0.001))) * length
	var half := float(put.get("length", to_s - from_s)) * 0.5
	var a := clampf(mid - half, 0.5, maxf(length - 1.5, 0.5))
	return Vector2(a, clampf(mid + half, a + 1.0, maxf(length - 0.5, a + 1.0)))


## Finds a grind rail close enough to snap onto (returns {rail, index, dist} or {}).
func find_rail(piece: int, pos: Vector3, reach := 1.45) -> Dictionary:
	var best := {}
	var best_d2 := reach * reach
	for r: Dictionary in rails:
		if int(r["piece"]) != piece:
			continue
		var pts: PackedVector3Array = r["points"]
		# Don't grab onto the very last 2 points (exit end).
		for i in range(0, maxi(1, pts.size() - 2)):
			var d2 := pos.distance_squared_to(pts[i])
			if d2 < best_d2:
				best_d2 = d2
				best = {"rail": r, "index": i, "s": float(i) * float(r["step"])}
	return best


## Samples a rail at distance `along` metres from its start -> {pos, forward, up, done}.
func sample_rail(rail: Dictionary, along: float) -> Dictionary:
	var pts: PackedVector3Array = rail["points"]
	var tangs: PackedVector3Array = rail["tangents"]
	var ups: PackedVector3Array = rail["ups"]
	var length := float(rail["length"])
	if along >= length:
		var last := pts.size() - 1
		return {"pos": pts[last], "forward": tangs[last], "up": ups[last], "done": true}
	var step := float(rail["step"])
	var f := clampf(along / maxf(step, 0.01), 0.0, float(pts.size() - 1))
	var i := mini(int(f), pts.size() - 2)
	var t := f - float(i)
	return {
		"pos": pts[i].lerp(pts[i + 1], t),
		"forward": tangs[i].lerp(tangs[i + 1], t).normalized(),
		"up": ups[i].lerp(ups[i + 1], t).normalized(),
		"done": false,
	}


## Returns the 360-degree tunnel dictionary if (piece, s) is inside one, or {}.
func tunnel_at(piece: int, s: float) -> Dictionary:
	for tun: Dictionary in tunnels:
		if int(tun["piece"]) == piece and s >= float(tun["from_s"]) and s <= float(tun["to_s"]):
			return tun
	return {}


## World point and inward normal on a 360-degree tunnel cylinder at angle `ang` (0 = floor, PI = ceiling).
func tunnel_frame(tunnel: Dictionary, s: float, ang: float, body_lift := 0.72) -> Dictionary:
	var piece := int(tunnel["piece"])
	var radius := float(tunnel["radius"])
	var p = _map.data.pieces[piece]
	var floor_mid: Vector3 = _map.surface_point(piece, s, 0.0, 0.0)
	var floor_up: Vector3 = _map.normal(piece, s, 0.0)
	var h2: Vector2 = _map._heading(p, s)
	var fwd := Vector3(h2.x, 0.0, h2.y).slide(floor_up).normalized()
	var right := fwd.cross(floor_up).normalized()
	var center := floor_mid + floor_up * radius
	var radial_out := right * sin(ang) - floor_up * cos(ang)
	var inward := -radial_out
	return {
		"pos": center + radial_out * (radius - body_lift),
		"up": inward,
		"forward": fwd,
		"right": fwd.cross(inward).normalized(),
		"center": center,
	}


## Checks whether a racer hit an arcade jump ramp (uses track coordinates + height so it always fires cleanly!).
func find_boost_jump(piece: int, s: float, lat: float, pos: Vector3) -> Dictionary:
	for j: Dictionary in boost_jumps:
		if int(j["piece"]) != piece:
			continue
		if absf(s - float(j["s"])) <= float(j["half_l"]) and absf(lat - float(j["lat"])) <= float(j["half_w"]):
			var dy := absf(pos.y - (j["pos"] as Vector3).y)
			if dy < 3.6:
				return j
	return {}


## Checks whether a racer flew or slid through a glowing Boost Ring.
func find_boost_ring(piece: int, pos: Vector3) -> Dictionary:
	for ring: Dictionary in boost_rings:
		if int(ring["piece"]) != piece:
			continue
		var r := float(ring["radius"])
		if pos.distance_squared_to(ring["pos"] as Vector3) <= r * r:
			return ring
	return {}


## Returns the moving water conveyor belt under (piece, s, lat), or {}.
func water_belt_at(piece: int, s: float, lat: float) -> Dictionary:
	for belt: Dictionary in water_belts:
		if int(belt["piece"]) != piece:
			continue
		if s >= float(belt["from_s"]) and s <= float(belt["to_s"]) and absf(lat - float(belt["lat"])) <= float(belt["half_w"]):
			return belt
	return {}


# ---------------------------------------------------------------- mesh builders

func _min_half_width(p) -> float:
	var best := INF
	for i in p.n:
		best = minf(best, minf(p.floor_left[i], p.floor_right[i]))
	return best


func _make_bubble(course_id: String, id: int, piece: int, s: float, lat: float, pos: Vector3, strong: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("%s extra_bubble %d" % [course_id, id]).hash()
	var order := Items.order(rng, strong)
	var whole := Items.round_time(order)
	return {
		"id": id, "piece": piece, "s": s, "lat": lat, "pos": pos,
		"set": "", "wait": 0.0, "order": order, "round": whole, "phase": rng.randf() * whole,
	}


func _tunnel_point(piece: int, s: float, ang: float, radius: float, inset: float) -> Vector3:
	var floor_mid: Vector3 = _map.surface_point(piece, s, 0.0, 0.0)
	var floor_up: Vector3 = _map.normal(piece, s, 0.0)
	var h2: Vector2 = _map._heading(_map.data.pieces[piece], s)
	var fwd := Vector3(h2.x, 0.0, h2.y).slide(floor_up).normalized()
	var right := fwd.cross(floor_up).normalized()
	var center := floor_mid + floor_up * radius
	var radial_out := right * sin(ang) - floor_up * cos(ang)
	return center + radial_out * (radius - inset)


func _build_rail(p, from_s: float, to_s: float, lat: float, lift: float) -> Dictionary:
	var length := to_s - from_s
	var segs := maxi(8, int(round(length / 1.8)))
	var step := length / float(segs)
	var pts := PackedVector3Array()
	var ups := PackedVector3Array()
	var tangs := PackedVector3Array()
	for i in segs + 1:
		var s := from_s + step * float(i)
		var up: Vector3 = _map.normal(p.index, s, lat)
		# Gentle entry & exit arch so rails look inviting and clean.
		var u := float(i) / float(segs)
		var arch := lift * (0.45 + 0.55 * smoothstep(0.0, 0.12, u) * (1.0 - 0.35 * smoothstep(0.9, 1.0, u)))
		pts.append(_map.surface_point(p.index, s, lat, arch))
		ups.append(up)
	for i in segs + 1:
		var prev := pts[maxi(0, i - 1)]
		var next := pts[mini(segs, i + 1)]
		tangs.append((next - prev).normalized())

	# Cylindrical gleaming gold/cyan rail tube + support posts.
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 8
	const RAD := 0.22
	var rail_col := Color(1.0, 0.82, 0.24)
	var stripe_col := Color(0.32, 0.94, 1.0)
	var post_col := Color(0.28, 0.34, 0.44)
	for i in segs:
		var c := rail_col if (i % 3 != 0) else stripe_col
		var r0 := tangs[i].cross(ups[i]).normalized()
		var r1 := tangs[i + 1].cross(ups[i + 1]).normalized()
		for k in SIDES:
			var a0 := TAU * float(k) / float(SIDES)
			var a1 := TAU * float(k + 1) / float(SIDES)
			var p00 := pts[i] + (r0 * cos(a0) + ups[i] * sin(a0)) * RAD
			var p01 := pts[i] + (r0 * cos(a1) + ups[i] * sin(a1)) * RAD
			var p10 := pts[i + 1] + (r1 * cos(a0) + ups[i + 1] * sin(a0)) * RAD
			var p11 := pts[i + 1] + (r1 * cos(a1) + ups[i + 1] * sin(a1)) * RAD
			_add_quad(tool, p00, p01, p10, p11, c)
		if i % 4 == 0 or i == segs - 1:
			var s_here := from_s + step * float(i)
			var base: Vector3 = _map.surface_point(p.index, s_here, lat, -0.2)
			_add_post(tool, base, pts[i], 0.14, post_col)
	tool.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "GrindRail_%d" % p.index
	mi.mesh = tool.commit()
	mi.material_override = _vertex_mat(0.35, false)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return {"piece": p.index, "from_s": from_s, "to_s": to_s, "lat": lat, "lift": lift,
			"points": pts, "tangents": tangs, "ups": ups, "length": length, "step": step}


func _build_tunnel_mesh(p, from_s: float, to_s: float, radius: float) -> void:
	var segs := maxi(10, int(round((to_s - from_s) / 2.6)))
	var step := (to_s - from_s) / float(segs)
	const RING := 20
	var shell := SurfaceTool.new()
	shell.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ribs := SurfaceTool.new()
	ribs.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segs:
		var s0 := from_s + step * float(i)
		var s1 := from_s + step * float(i + 1)
		var is_ring := (i % 3 == 0)
		for k in RING:
			var a0 := TAU * float(k) / float(RING)
			var a1 := TAU * float(k + 1) / float(RING)
			# Leave a shallow open strip at the very bottom where the real floor sits flush.
			var p00 := _tunnel_point(p.index, s0, a0, radius, 0.0)
			var p01 := _tunnel_point(p.index, s0, a1, radius, 0.0)
			var p10 := _tunnel_point(p.index, s1, a0, radius, 0.0)
			var p11 := _tunnel_point(p.index, s1, a1, radius, 0.0)
			var top_share := 0.5 - 0.5 * cos((a0 + a1) * 0.5)
			var c := Color(0.45, 0.84, 1.0, 0.34).lerp(Color(0.28, 0.58, 0.96, 0.48), top_share)
			if is_ring:
				var rc := Color(0.75, 0.97, 1.0, 0.85) if (k % 2 == 0) else Color(1.0, 0.86, 0.35, 0.85)
				_add_quad(ribs, p00, p01, p10, p11, rc)
			else:
				_add_quad(shell, p00, p01, p10, p11, c)
	shell.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "LoopTunnel_%d" % p.index
	mi.mesh = shell.commit()
	mi.material_override = _vertex_mat(0.25, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	ribs.generate_normals()
	var ri := MeshInstance3D.new()
	ri.name = "LoopTunnelRibs_%d" % p.index
	ri.mesh = ribs.commit()
	ri.material_override = _vertex_mat(0.2, true)
	ri.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ri)


func _build_shortcut_mesh(p, from_s: float, to_s: float, lat: float, lift: float, half_w: float) -> void:
	var length := to_s - from_s
	var segs := maxi(14, int(round(length / 2.0)))
	var step := length / float(segs)
	var ramp_len := minf(11.0, length * 0.28)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()

	var deck_col := Color(0.55, 0.92, 1.0)
	var edge_col := Color(1.0, 0.76, 0.22)
	var under_col := Color(0.32, 0.42, 0.56)
	var post_col := Color(0.38, 0.46, 0.58)
	const THICK := 0.42

	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_lb := Vector3.ZERO
	var prev_rb := Vector3.ZERO
	for i in segs + 1:
		var ds := step * float(i)
		var s := from_s + ds
		var h_frac := smoothstep(0.0, ramp_len, ds)
		var cur_lift := lift * h_frac
		var up: Vector3 = _map.normal(p.index, s, lat)
		var h2: Vector2 = _map._heading(p, s)
		var fwd := Vector3(h2.x, 0.0, h2.y).slide(up).normalized()
		var right := fwd.cross(up).normalized()
		var mid: Vector3 = _map.surface_point(p.index, s, lat, cur_lift)
		# Slightly wider entrance funnel on the entry ramp so it's fun and inviting to hit!
		var hw := lerpf(half_w * 1.45, half_w, h_frac)
		var l := mid - right * hw
		var r := mid + right * hw
		var lb := l - up * THICK
		var rb := r - up * THICK
		if i > 0:
			var band := deck_col if (i % 2 == 0) else deck_col.lightened(0.12)
			# Top drivable surface (CW from above so normals point +up; no side walls so you can slip off!)
			_add_quad(tool, prev_l, l, prev_r, r, band)
			col_faces.append_array([prev_l, l, prev_r, l, r, prev_r])
			# Bright gold trim sides + underside (CW from outside)
			_add_quad(tool, prev_lb, lb, prev_l, l, edge_col)
			_add_quad(tool, prev_r, r, prev_rb, rb, edge_col)
			_add_quad(tool, prev_rb, rb, prev_lb, lb, under_col)
			if i % 5 == 0 and h_frac > 0.7:
				var ground_at: Vector3 = _map.surface_point(p.index, s, lat, -0.2)
				_add_post(tool, ground_at, (lb + rb) * 0.5, 0.24, post_col)
		prev_l = l
		prev_r = r
		prev_lb = lb
		prev_rb = rb

	tool.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Shortcut_%d" % p.index
	mi.mesh = tool.commit()
	mi.material_override = _vertex_mat(0.55, false)
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "ShortcutBody_%d" % p.index
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	var slippy := PhysicsMaterial.new()
	slippy.friction = 0.0
	body.physics_material_override = slippy
	body.set_meta(&"surface", {"walk": false, "friction": 0.028, "brake": 0.25, "foot_grip": 0.5, "look": "track_ice"})
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(col_faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)


func _build_boost_jump_mesh(pos: Vector3, fwd: Vector3, up: Vector3, width: float, length := 9.6, rise := 2.35) -> void:
	var right := fwd.cross(up).normalized()
	var hw := width * 0.5
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()
	var steps := 5
	for i in steps:
		var t0 := float(i) / steps
		var t1 := float(i + 1) / steps
		# Curved arcade ski-jump kick profile (y = rise * t^1.45)
		var y0 := rise * pow(t0, 1.45) + 0.05
		var y1 := rise * pow(t1, 1.45) + 0.05
		var z0 := lerpf(-length * 0.5, length * 0.5, t0)
		var z1 := lerpf(-length * 0.5, length * 0.5, t1)
		var a0l := pos + fwd * z0 - right * hw + up * y0
		var a0r := pos + fwd * z0 + right * hw + up * y0
		var a1l := pos + fwd * z1 - right * hw + up * y1
		var a1r := pos + fwd * z1 + right * hw + up * y1
		var c := Color(1.0, 0.48, 0.08) if (i % 2 == 0) else Color(1.0, 0.92, 0.22)
		if i == steps - 1:
			c = Color(0.24, 0.96, 1.0)
		_add_quad(tool, a0l, a0r, a1l, a1r, c)
		col_faces.append_array([a0l, a1l, a0r, a0r, a1l, a1r])
		# Solid side walls + raised neon guard curbs
		var b0l := pos + fwd * z0 - right * hw - up * 0.2
		var b1l := pos + fwd * z1 - right * hw - up * 0.2
		var b0r := pos + fwd * z0 + right * hw - up * 0.2
		var b1r := pos + fwd * z1 + right * hw - up * 0.2
		_add_quad(tool, b0l, a0l, b1l, a1l, Color(0.95, 0.36, 0.08))
		_add_quad(tool, a0r, b0r, a1r, b1r, Color(0.95, 0.36, 0.08))
		# Bright rail strips on edges
		var rl0 := a0l + up * 0.32
		var rl1 := a1l + up * 0.32
		var rr0 := a0r + up * 0.32
		var rr1 := a1r + up * 0.32
		_add_quad(tool, a0l, rl0, a1l, rl1, Color(1.0, 0.96, 0.55))
		_add_quad(tool, a0r, rr0, a1r, rr1, Color(1.0, 0.96, 0.55))
	# Back vertical face under the launch lip
	var top_l := pos + fwd * (length * 0.5) - right * hw + up * (rise + 0.05)
	var top_r := pos + fwd * (length * 0.5) + right * hw + up * (rise + 0.05)
	var bot_l := pos + fwd * (length * 0.5) - right * hw - up * 0.2
	var bot_r := pos + fwd * (length * 0.5) + right * hw - up * 0.2
	_add_quad(tool, top_l, top_r, bot_l, bot_r, Color(0.18, 0.68, 0.92))
	tool.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = tool.commit()
	mi.material_override = _vertex_mat(0.30, false, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# Real physical ramp collision so penguins visibly ride up the ramp before launching!
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	var slippy := PhysicsMaterial.new()
	slippy.friction = 0.0
	body.physics_material_override = slippy
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(col_faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)


func _add_boost_ring(piece: int, s: float, lat: float, pos: Vector3, fwd: Vector3, radius: float, boost_secs: float, kick_v: float) -> void:
	var id := boost_rings.size()
	boost_rings.append({
		"id": id, "piece": piece, "s": s, "lat": lat, "pos": pos,
		"forward": fwd, "radius": radius + 0.35, "boost": boost_secs, "kick": kick_v,
	})
	var holder := Node3D.new()
	holder.position = pos
	var look_f := fwd.normalized() if fwd.length_squared() > 0.01 else Vector3.FORWARD
	var up_ref := Vector3.RIGHT if absf(look_f.y) > 0.98 else Vector3.UP
	holder.basis = Basis.looking_at(look_f, up_ref)
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.38
	torus.outer_radius = radius + 0.12
	torus.rings = 18
	torus.ring_segments = 8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.96, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.84, 0.22)
	mat.emission_energy_multiplier = 1.1
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.rotation.x = PI * 0.5
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi)
	add_child(holder)
	_ring_nodes.append(holder)


func _build_water_belt_mesh(p, from_s: float, to_s: float, lat: float, half_w: float) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := maxi(8, int((to_s - from_s) / 2.2))
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_v := 0.0
	for i in steps + 1:
		var s := lerpf(from_s, to_s, float(i) / steps)
		var lpos: Vector3 = _map.surface_point(p.index, s, lat - half_w, 0.09)
		var rpos: Vector3 = _map.surface_point(p.index, s, lat + half_w, 0.09)
		var v_coord := (s - from_s) * 0.25
		if i > 0:
			tool.set_uv(Vector2(0.0, prev_v)); tool.add_vertex(prev_l)
			tool.set_uv(Vector2(1.0, prev_v)); tool.add_vertex(prev_r)
			tool.set_uv(Vector2(0.0, v_coord)); tool.add_vertex(lpos)
			tool.set_uv(Vector2(1.0, prev_v)); tool.add_vertex(prev_r)
			tool.set_uv(Vector2(1.0, v_coord)); tool.add_vertex(rpos)
			tool.set_uv(Vector2(0.0, v_coord)); tool.add_vertex(lpos)
		prev_l = lpos
		prev_r = rpos
		prev_v = v_coord
	tool.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = tool.commit()
	var sm := ShaderMaterial.new()
	sm.shader = CurrentBeltShader
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _add_post(tool: SurfaceTool, bot: Vector3, top: Vector3, r: float, col: Color) -> void:
	for k in 4:
		var a0 := TAU * float(k) / 4.0
		var a1 := TAU * float(k + 1) / 4.0
		var o0 := Vector3(cos(a0) * r, 0.0, sin(a0) * r)
		var o1 := Vector3(cos(a1) * r, 0.0, sin(a1) * r)
		_add_quad(tool, bot + o0, bot + o1, top + o0, top + o1, col)


func _add_quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_add_tri(tool, a, b, c, col)
	_add_tri(tool, b, d, c, col)


func _add_tri(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	tool.set_color(col)
	tool.add_vertex(a)
	tool.set_color(col)
	tool.add_vertex(b)
	tool.set_color(col)
	tool.add_vertex(c)


static var _mats := {}

static func _vertex_mat(rough: float, alpha: bool, bright := false) -> StandardMaterial3D:
	var key := "%s_%s_%s" % [str(rough), str(alpha), str(bright)]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = rough
		if alpha:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		elif bright:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats[key] = m
	return _mats[key]
