extends Node3D
## Walkable 3D Winter Lobby Plaza!
## While waiting in an online room lobby, players can waddle, run, jump, belly-slide, and wave
## around a cozy snowy island hub with a glowing campfire, ice skating ring, and the other
## penguins in the room.

const PenguinScene := preload("res://scenes/Penguin.tscn")
const Pine := preload("res://scripts/pine_tree.gd")
const Looks := preload("res://scripts/looks.gd")
const Fx := preload("res://scripts/fx.gd")
const Items := preload("res://scripts/items.gd")
const SpeechBubble := preload("res://scripts/speech_bubble.gd")

const LAYER_WORLD := 1
const PLAZA_Y := 14.0
const PLAZA_R := 17.5
const WALK_LIMIT := 15.5

var controls: Node
var cam: Camera3D
var my_id := 0

var _my_penguin: RigidBody3D
var _others := {}		# id -> {node: RigidBody3D, target: Vector3, wait: float, speed: float, skin: String}
var _fx: Node3D
var _flame_light: OmniLight3D
var _clock := 0.0


func begin(peers: Array, player_id: int, my_skin: String, my_name: String, input_controls: Node, camera: Camera3D) -> void:
	my_id = player_id
	controls = input_controls
	cam = camera
	_build_plaza()
	_fx = Fx.new()
	add_child(_fx)
	_fx.setup(Items.mesh("puff_spike"), 1.0)
	Fx.shared = _fx

	_my_penguin = _spawn_penguin(my_id, my_name, my_skin, Vector3(0.0, PLAZA_Y + 0.85, 5.5), true)
	sync_players(peers)
	if cam != null and _my_penguin != null:
		cam.demo = false
		cam.follow(_my_penguin, false)


func _exit_tree() -> void:
	if Fx.shared == _fx:
		Fx.shared = null


func update_my_look(new_skin: String) -> void:
	if _my_penguin != null and is_instance_valid(_my_penguin):
		_my_penguin.skin = new_skin
		_my_penguin.look._dress()


func sync_players(peers: Array) -> void:
	var seen := {}
	var idx := 0
	for peer: Dictionary in peers:
		var pid := int(peer.get("id", -1))
		if pid == my_id or pid < 0:
			continue
		seen[pid] = true
		var pskin := str(peer.get("skin", Looks.PLAIN))
		var pname := str(peer.get("name", "Penguin"))
		if not _others.has(pid):
			var ang := float(idx) * 1.15 + 0.6
			var rad := 6.0 + fposmod(float(idx) * 2.1, 5.5)
			var pos := Vector3(cos(ang) * rad, PLAZA_Y + 0.85, sin(ang) * rad)
			var node := _spawn_penguin(pid, pname, pskin, pos, false)
			_others[pid] = {"node": node, "target": _random_spot(pid + 3), "wait": 0.8 + float(idx) * 0.4, "skin": pskin}
		else:
			var entry: Dictionary = _others[pid]
			if entry["skin"] != pskin:
				entry["skin"] = pskin
				var node: RigidBody3D = entry["node"]
				node.skin = pskin
				node.look._dress()
		idx += 1

	# If waiting alone in a room, add 4 friendly local hub penguins so the plaza feels lively!
	if seen.is_empty():
		var friendly := [
			{"id": -101, "name": "Mochi", "skin": Looks.make(0, 1, 2, 0, 3, 4)},
			{"id": -102, "name": "Pebble", "skin": Looks.make(2, 2, 1, 1, 4, 3)},
			{"id": -103, "name": "Pip", "skin": Looks.make(4, 3, 3, 2, 4, 3)},
			{"id": -104, "name": "Nori", "skin": Looks.make(5, 1, 2, 4, 5, 5)},
		]
		for k in friendly.size():
			var fp: Dictionary = friendly[k]
			var pid: int = fp["id"]
			seen[pid] = true
			if not _others.has(pid):
				var ang := float(k) * TAU / 4.0 + 0.4
				var pos := Vector3(cos(ang) * 7.5, PLAZA_Y + 0.85, sin(ang) * 7.5)
				var node := _spawn_penguin(pid, fp["name"], fp["skin"], pos, false)
				_others[pid] = {"node": node, "target": _random_spot(k + 11), "wait": 0.5 + float(k) * 0.5, "skin": fp["skin"]}

	for pid: int in _others.keys():
		if not seen.has(pid):
			var node: Node = _others[pid]["node"]
			if is_instance_valid(node):
				node.queue_free()
			_others.erase(pid)


func _spawn_penguin(pid: int, pname: String, pskin: String, pos: Vector3, is_mine: bool) -> RigidBody3D:
	var p: RigidBody3D = PenguinScene.instantiate()
	p.racer_id = pid
	p.display_name = pname
	p.skin = pskin
	p.controls = null
	p.locked = false
	p.on_foot = true
	p.position = pos
	add_child(p)
	p.global_position = pos
	var flat_to_center := Vector3(-pos.x, 0.0, -pos.z)
	p.face_dir = flat_to_center.normalized() if flat_to_center.length() > 0.5 else Vector3.FORWARD
	p.look.face(p.face_dir)
	p.look.show_tag(not is_mine)
	return p


func _physics_process(delta: float) -> void:
	_clock += delta
	if _flame_light != null:
		_flame_light.light_energy = 2.4 + 0.45 * sin(_clock * 11.0) + 0.25 * cos(_clock * 17.3)

	if _my_penguin != null and is_instance_valid(_my_penguin):
		if controls != null:
			var inp: Dictionary = controls.poll()
			var stick: Vector2 = inp.get("stick", Vector2.ZERO)
			var act: bool = bool(inp.get("action", false))
			var fwd := Vector3.FORWARD
			var right := Vector3.RIGHT
			if cam != null:
				fwd = Vector3(-cam.global_basis.z.x, 0.0, -cam.global_basis.z.z)
				fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
				right = Vector3(cam.global_basis.x.x, 0.0, cam.global_basis.x.z).normalized()
			var move := right * stick.x - fwd * stick.y
			var mag := minf(1.0, move.length())
			if mag > 0.08:
				var dir := move.normalized()
				var spd := 9.5 if act else 6.2
				_my_penguin.on_foot = not act
				_my_penguin.tucked = act
				_my_penguin.linear_velocity.x = lerpf(_my_penguin.linear_velocity.x, dir.x * spd * mag, clampf(delta * 10.0, 0.0, 1.0))
				_my_penguin.linear_velocity.z = lerpf(_my_penguin.linear_velocity.z, dir.z * spd * mag, clampf(delta * 10.0, 0.0, 1.0))
				_my_penguin.face_dir = _my_penguin.face_dir.lerp(dir, clampf(delta * 10.0, 0.0, 1.0)).normalized()
			else:
				_my_penguin.on_foot = true
				_my_penguin.tucked = false
				_my_penguin.linear_velocity.x = lerpf(_my_penguin.linear_velocity.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
				_my_penguin.linear_velocity.z = lerpf(_my_penguin.linear_velocity.z, 0.0, clampf(delta * 8.0, 0.0, 1.0))
				if act and _my_penguin.grounded:
					_my_penguin.linear_velocity.y = 6.2
		_keep_on_plaza(_my_penguin)

	for pid: int in _others:
		var entry: Dictionary = _others[pid]
		var p: RigidBody3D = entry["node"]
		if not is_instance_valid(p):
			continue
		_keep_on_plaza(p)
		var pos := p.global_position
		var tgt: Vector3 = entry["target"]
		var to_tgt := Vector3(tgt.x - pos.x, 0.0, tgt.z - pos.z)
		if float(entry["wait"]) > 0.0:
			entry["wait"] = float(entry["wait"]) - delta
			p.linear_velocity = Vector3(p.linear_velocity.x * 0.82, p.linear_velocity.y, p.linear_velocity.z * 0.82)
		elif to_tgt.length() < 1.8:
			entry["wait"] = randf_range(1.4, 3.6)
			entry["target"] = _random_spot(pid + int(_clock * 10.0))
			p.linear_velocity = Vector3(0.0, p.linear_velocity.y, 0.0)
			if _my_penguin != null and is_instance_valid(_my_penguin) and pos.distance_to(_my_penguin.global_position) < 9.5 and randf() < 0.45:
				SpeechBubble.say_event(p, "lobby")
		else:
			var dir := to_tgt.normalized()
			p.face_dir = p.face_dir.lerp(dir, clampf(delta * 5.0, 0.0, 1.0)).normalized()
			p.linear_velocity = Vector3(dir.x * 3.8, p.linear_velocity.y, dir.z * 3.8)


func _keep_on_plaza(p: RigidBody3D) -> void:
	var pos := p.global_position
	var flat := Vector2(pos.x, pos.z)
	if flat.length() > WALK_LIMIT:
		var back := flat.normalized() * WALK_LIMIT
		p.global_position = Vector3(back.x, maxf(pos.y, PLAZA_Y + 0.8), back.y)
		var inward := Vector3(-back.x, 0.0, -back.y).normalized()
		p.linear_velocity = inward * 2.5
	if pos.y < PLAZA_Y - 2.0:
		p.global_position = Vector3(0.0, PLAZA_Y + 1.2, 5.5)
		p.linear_velocity = Vector3.ZERO


func _random_spot(seed_val: int) -> Vector3:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 7919 + 13
	var ang := rng.randf() * TAU
	var rad := rng.randf_range(3.8, 13.5)
	return Vector3(cos(ang) * rad, PLAZA_Y + 0.8, sin(ang) * rad)


func _build_plaza() -> void:
	# 1. Cozy circular snowy island with an outer icy skating ring!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()
	const RINGS := 8
	const SEGS := 36
	for ri in RINGS:
		var r0 := PLAZA_R * float(ri) / float(RINGS)
		var r1 := PLAZA_R * float(ri + 1) / float(RINGS)
		var c0 := Color(0.92, 0.96, 1.0) if r0 < 10.5 else Color(0.68, 0.88, 0.98)
		var c1 := Color(0.92, 0.96, 1.0) if r1 < 10.5 else Color(0.68, 0.88, 0.98)
		for si in SEGS:
			var a0 := TAU * float(si) / float(SEGS)
			var a1 := TAU * float(si + 1) / float(SEGS)
			var p00 := Vector3(cos(a0) * r0, PLAZA_Y, sin(a0) * r0)
			var p01 := Vector3(cos(a1) * r0, PLAZA_Y, sin(a1) * r0)
			var p10 := Vector3(cos(a0) * r1, PLAZA_Y, sin(a0) * r1)
			var p11 := Vector3(cos(a1) * r1, PLAZA_Y, sin(a1) * r1)
			st.set_color(c0); st.add_vertex(p00)
			st.set_color(c1); st.add_vertex(p10)
			st.set_color(c0); st.add_vertex(p01)
			st.set_color(c1); st.add_vertex(p10)
			st.set_color(c1); st.add_vertex(p11)
			st.set_color(c0); st.add_vertex(p01)
			col_faces.append_array([p00, p10, p01, p10, p11, p01])
	# Snowy cliff skirt going down into the winter sea
	for si in SEGS:
		var a0 := TAU * float(si) / float(SEGS)
		var a1 := TAU * float(si + 1) / float(SEGS)
		var t0 := Vector3(cos(a0) * PLAZA_R, PLAZA_Y, sin(a0) * PLAZA_R)
		var t1 := Vector3(cos(a1) * PLAZA_R, PLAZA_Y, sin(a1) * PLAZA_R)
		var b0 := Vector3(cos(a0) * (PLAZA_R + 7.5), -10.0, sin(a0) * (PLAZA_R + 7.5))
		var b1 := Vector3(cos(a1) * (PLAZA_R + 7.5), -10.0, sin(a1) * (PLAZA_R + 7.5))
		st.set_color(Color(0.76, 0.84, 0.94)); st.add_vertex(t0)
		st.set_color(Color(0.32, 0.44, 0.62)); st.add_vertex(b0)
		st.set_color(Color(0.76, 0.84, 0.94)); st.add_vertex(t1)
		st.set_color(Color(0.32, 0.44, 0.62)); st.add_vertex(b0)
		st.set_color(Color(0.32, 0.44, 0.62)); st.add_vertex(b1)
		st.set_color(Color(0.76, 0.84, 0.94)); st.add_vertex(t1)
	st.generate_normals()
	var floor_mi := MeshInstance3D.new()
	floor_mi.mesh = st.commit()
	var fmat := StandardMaterial3D.new()
	fmat.vertex_color_use_as_albedo = true
	fmat.roughness = 0.72
	floor_mi.material_override = fmat
	add_child(floor_mi)

	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.set_meta(&"surface", {"walk": true, "friction": 0.06, "brake": 0.35, "foot_grip": 0.85, "look": "snow"})
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(col_faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)

	# 2. Central cozy campfire + warm glowing light + stone ring
	var fire_mat := StandardMaterial3D.new()
	fire_mat.albedo_color = Color(1.0, 0.64, 0.16)
	fire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var flame := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.06; cone.bottom_radius = 0.62; cone.height = 1.4
	flame.mesh = cone
	flame.material_override = fire_mat
	flame.position = Vector3(0.0, PLAZA_Y + 0.75, 0.0)
	add_child(flame)

	_flame_light = OmniLight3D.new()
	_flame_light.light_color = Color(1.0, 0.74, 0.38)
	_flame_light.light_energy = 2.5
	_flame_light.omni_range = 16.0
	_flame_light.position = Vector3(0.0, PLAZA_Y + 1.8, 0.0)
	add_child(_flame_light)

	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = Color(0.46, 0.50, 0.58)
	stone_mat.roughness = 0.9
	var stone_mesh := SphereMesh.new()
	stone_mesh.radius = 0.36; stone_mesh.height = 0.48; stone_mesh.radial_segments = 6; stone_mesh.rings = 3
	for i in 10:
		var a := TAU * float(i) / 10.0
		var smi := MeshInstance3D.new()
		smi.mesh = stone_mesh
		smi.material_override = stone_mat
		smi.position = Vector3(cos(a) * 1.15, PLAZA_Y + 0.16, sin(a) * 1.15)
		add_child(smi)

	# 3. Perimeter snowy GameCommon pines framing the hub
	var pine := Pine.new()
	pine.height = 8.5
	pine.droop = 0.7
	pine.snow = 0.9
	pine.whorls = 6
	pine.branches = 6
	pine.sprigs = 0
	var pmesh := pine.simple().mesh(0)
	var pmat := Pine.needle_material()
	for i in 12:
		var a := TAU * float(i) / 12.0 + 0.15
		var pmi := MeshInstance3D.new()
		pmi.mesh = pmesh
		pmi.material_override = pmat
		pmi.position = Vector3(cos(a) * 15.8, PLAZA_Y - 0.3, sin(a) * 15.8)
		pmi.rotation.y = a * 2.3
		pmi.scale = Vector3.ONE * (0.78 + 0.35 * sin(float(i) * 1.7))
		add_child(pmi)
