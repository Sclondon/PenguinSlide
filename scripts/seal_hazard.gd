extends Node3D
## Chubby spotted arctic seal stage hazard: lounges on the ice or belly-slides sideways across
## wide lanes, puffing up startled and bouncing penguins skyward with stars when bumped!

const SealScene := preload("res://models/seal/seal.glb")
const SealTex := preload("res://models/seal/seal_albedo.png")
const PenguinLook := preload("res://scripts/penguin_look.gd")
const Fx := preload("res://scripts/fx.gd")

const BOUNCE_REACH := 1.65
const BOUNCE_COOLDOWN := 0.95

## [{node, piece, s, base_lat, span, speed, phase, sliding, pos, up, forward, right,
##   bounce_t, puff_t, base_scale}]
var seals: Array = []

var _map: RefCounted
var _clock := 0.0
var _cooldowns := {}
var _mat: ShaderMaterial


func build(map: RefCounted, busy_pieces: Dictionary = {}) -> void:
	_map = map
	var data = map.data
	if data == null:
		return
	_mat = PenguinLook.make_cel_material(SealTex, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(data.id) + "_seals")
	var first_lap: int = int(data.lap[0]) if not data.lap.is_empty() else -1
	var count := 0
	var last_pi := -10
	for pi: int in data.lap:
		if count >= 3:
			break
		if pi == first_lap or busy_pieces.has(pi) or (pi - last_pi) < 2:
			continue
		var p = data.pieces[pi]
		if p.launch >= 0 or p.wave_count > 0 or p.n < 6 or p.length < 36.0:
			continue
		var mid_s: float = float(p.length) * rng.randf_range(0.38, 0.62)
		var limits: Vector2 = map.limits(p.index, mid_s)
		var min_w := minf(absf(limits.x), absf(limits.y))
		if min_w < 6.0:
			continue
		last_pi = pi
		var sliding := (count % 2 == 0)
		var base_lat := 0.0 if sliding else rng.randf_range(-min_w * 0.42, min_w * 0.42)
		var span := minf(min_w * 0.58, 4.4) if sliding else 0.0
		var node: Node3D = SealScene.instantiate()
		node.name = "Seal_%d" % count
		for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			mesh.layers = 3
			mesh.set_surface_override_material(0, _mat)
		add_child(node)
		var pos: Vector3 = map.surface_point(p.index, mid_s, base_lat, 0.0)
		var up: Vector3 = map.normal(p.index, mid_s, base_lat)
		var h2: Vector2 = map._heading(p, mid_s)
		var fwd := Vector3(h2.x, 0.0, h2.y).slide(up).normalized()
		if fwd.length_squared() < 0.01:
			fwd = Vector3.FORWARD
		var right := fwd.cross(up).normalized()
		var scale_f := rng.randf_range(1.02, 1.18)
		var entry := {
			"node": node,
			"piece": p.index,
			"s": mid_s,
			"base_lat": base_lat,
			"span": span,
			"speed": rng.randf_range(1.15, 1.65),
			"phase": rng.randf_range(0.0, TAU),
			"sliding": sliding,
			"pos": pos,
			"up": up,
			"forward": fwd,
			"right": right,
			"look_dir": right if sliding else (fwd * 0.55 + right * (0.83 if (p.index % 2 == 0) else -0.83)).normalized(),
			"bounce_t": 0.0,
			"puff_t": 0.0,
			"scale": scale_f,
		}
		seals.append(entry)
		_place_seal(entry, 0.0)
		count += 1


func step(delta: float, racers: Array, fx: Node3D) -> void:
	if seals.is_empty():
		return
	_clock += delta
	for key: Variant in _cooldowns.keys():
		_cooldowns[key] = float(_cooldowns[key]) - delta
		if float(_cooldowns[key]) <= 0.0:
			_cooldowns.erase(key)

	for s_idx in seals.size():
		var entry: Dictionary = seals[s_idx]
		entry["bounce_t"] = maxf(0.0, float(entry["bounce_t"]) - delta * 1.9)
		_place_seal(entry, delta)
		if bool(entry["sliding"]) and fx != null:
			entry["puff_t"] = float(entry["puff_t"]) - delta
			if float(entry["puff_t"]) <= 0.0:
				entry["puff_t"] = 0.24
				var sp: Vector3 = entry["pos"]
				var sup: Vector3 = entry["up"]
				fx.puffs.puff(sp + sup * 0.14, sup * 0.5, 0.26, Color(0.92, 0.96, 1.0), sup, Vector3.ZERO, false, 0.0, 0.45, 0)

		var spos: Vector3 = entry["pos"]
		var sup: Vector3 = entry["up"]
		var reach_sq := BOUNCE_REACH * BOUNCE_REACH
		for r: Dictionary in racers:
			if bool(r.get("finished", false)):
				continue
			var rid := int(r["id"])
			var cd_key := s_idx * 100 + rid
			if _cooldowns.has(cd_key):
				continue
			var pnode: RigidBody3D = r["node"]
			var diff := pnode.global_position - (spos + sup * 0.45)
			if diff.length_squared() > reach_sq:
				continue
			_cooldowns[cd_key] = BOUNCE_COOLDOWN
			entry["bounce_t"] = 1.0
			# Launch the penguin skyward and outward off the seal's chubby belly!
			var away := diff.slide(sup)
			var push_dir := away.normalized() if away.length_squared() > 0.01 else (entry["forward"] as Vector3)
			var v := pnode.linear_velocity
			# Coming in from above vaults cleanly upward; low ramming adds extra lateral kick.
			var high_vault: bool = diff.dot(sup) > 0.35 or not bool(pnode.grounded)
			v = v * (0.85 if high_vault else 0.58) + push_dir * (6.0 if high_vault else 11.5) + sup * (13.5 if high_vault else 10.5)
			pnode.linear_velocity = v
			pnode.grounded = false
			pnode.did.emit("bonk")
			if pnode.look != null:
				pnode.look.pulse_squash(-0.34)
			if fx != null:
				fx.bonk(spos + sup * 0.65, push_dir, Vector3.ZERO, 0.95, pnode.controls != null)


func _place_seal(entry: Dictionary, delta: float) -> void:
	var piece := int(entry["piece"])
	var s := float(entry["s"])
	var lat := float(entry["base_lat"])
	var slide_vel := 0.0
	if bool(entry["sliding"]):
		var a := _clock * float(entry["speed"]) + float(entry["phase"])
		lat = float(entry["base_lat"]) + sin(a) * float(entry["span"])
		slide_vel = cos(a) * float(entry["speed"]) * float(entry["span"])
	var pos: Vector3 = _map.surface_point(piece, s, lat, 0.0)
	var up: Vector3 = _map.normal(piece, s, lat)
	var fwd: Vector3 = entry["forward"]
	var right: Vector3 = entry["right"]
	# Smoothly turn sliding seals into their belly-slide direction (no 180-deg snap!).
	var want_dir: Vector3 = (right * signf(slide_vel) if absf(slide_vel) > 0.15 else (entry["look_dir"] as Vector3)) if bool(entry["sliding"]) else (fwd * 0.55 + right * (0.83 if (piece % 2 == 0) else -0.83))
	want_dir = want_dir.slide(up).normalized()
	if want_dir.length_squared() < 0.01:
		want_dir = Vector3.FORWARD
	var cur_dir: Vector3 = (entry["look_dir"] as Vector3).slide(up).normalized()
	if cur_dir.length_squared() < 0.01 or delta <= 0.0:
		cur_dir = want_dir
	else:
		# Rotate smoothly through forward so a 180-deg turnaround arcs cleanly around the front.
		var blended := cur_dir.lerp(want_dir, clampf(delta * 6.5, 0.0, 1.0))
		if blended.length_squared() < 0.04:
			blended = fwd.slide(up)
		cur_dir = blended.normalized()
	entry["look_dir"] = cur_dir
	var z_axis := -cur_dir
	var x_axis := up.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	var base_basis := Basis(x_axis, y_axis, z_axis)

	var bt := float(entry["bounce_t"])
	var sc := float(entry["scale"])
	var breathe := sin(_clock * 2.6 + float(entry["phase"])) * 0.04
	var sx := sc * (1.0 - breathe * 0.5)
	var sy := sc * (1.0 + breathe)
	var sz := sc * (1.0 - breathe * 0.5)
	var hop := 0.0
	if bt > 0.0:
		# Startled elastic puff-and-wiggle reaction!
		var jiggle := sin(bt * PI * 3.5) * bt * 0.28
		sx = sc * (1.0 + jiggle + bt * 0.14)
		sy = sc * (1.0 - jiggle * 0.8 + bt * 0.18)
		sz = sc * (1.0 + jiggle * 0.6)
		hop = sin(bt * PI) * 0.55
		base_basis = base_basis * Basis(Vector3.FORWARD, sin(bt * TAU * 2.0) * 0.26 * bt)
	elif bool(entry["sliding"]):
		# Gentle playful belly-slide side-rock
		base_basis = base_basis * Basis(Vector3.FORWARD, sin(_clock * 5.0 + float(entry["phase"])) * 0.07)

	# seal.glb is authored with its belly along +Z and nose along -Y; rotate +90 deg around X
	# so it lies right-side-up on its chubby belly with its head facing cleanly forward (-Z)!
	var mesh_basis := base_basis.scaled_local(Vector3(sx, sy, sz)) * Basis(Vector3.RIGHT, PI * 0.5)
	entry["pos"] = pos
	entry["up"] = up
	var node: Node3D = entry["node"]
	node.transform = Transform3D(mesh_basis, pos + up * (0.04 + hop))
