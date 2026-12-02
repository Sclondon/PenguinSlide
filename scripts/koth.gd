extends Node3D
## King of the Hill: Last One Standing minigame!
## Slide and belly-ram rivals off a slippery domed icy mountain top. The safe zone shrinks over
## time so rounds stay fast and chaotic. Played standalone or as the halftime break after Race 2
## in a Grand Prix.

signal finished(rows: Array)

const PenguinScene := preload("res://scenes/Penguin.tscn")
const StarbitFx := preload("res://scripts/starbit_fx.gd")
const Fx := preload("res://scripts/fx.gd")
const Items := preload("res://scripts/items.gd")
const Kit := preload("res://scripts/ui/kit.gd")

const LAYER_WORLD := 1
const PEAK_BASE_Y := 22.0
const PEAK_RADIUS := 20.0
const PEAK_CROWN := 2.4
const FALL_Y := PEAK_BASE_Y - 8.5
const RING_START := 19.0
const RING_END := 7.5
const SHRINK_TIME := 45.0

var controls: Node
var sfx: Node
var cam: Camera3D
var my_id := 0

var _racers: Array[Dictionary] = []
var _eliminated: Array[Dictionary] = []
var _phase := "count"		# "count", "live", "over"
var _countdown := 3.2
var _count_shown := 99
var _clock := 0.0
var _over_wait := 0.0
var _bonk_cool := {}
var _ring_mesh: MeshInstance3D
var _ring_radius := RING_START
var _fx: Node3D
var _hud: CanvasLayer
var _alive_label: Label
var _banner_label: Label


func begin(grid: Array, player_id: int, input_controls: Node, audio: Node, camera: Camera3D) -> void:
	my_id = player_id
	controls = input_controls
	sfx = audio
	cam = camera
	_build_peak()
	_fx = Fx.new()
	add_child(_fx)
	_fx.setup(Items.mesh("puff_spike"), 1.0)
	Fx.shared = _fx
	_build_hud()
	_spawn_racers(grid)
	var mine := _racer(my_id)
	if not mine.is_empty() and cam != null:
		cam.demo = false
		cam.follow(mine["node"], false)
		cam.start_intro(
			[Vector3(24.0, PEAK_BASE_Y + 18.0, 24.0), Vector3(-16.0, PEAK_BASE_Y + 14.0, 22.0), (mine["node"] as Node3D).global_position + Vector3(0.0, 5.5, 9.0)],
			[Vector3(0.0, PEAK_BASE_Y + 1.5, 0.0), Vector3(0.0, PEAK_BASE_Y + 1.5, 0.0), Vector3(0.0, PEAK_BASE_Y + 1.2, 0.0)],
			2.4
		)


func _exit_tree() -> void:
	if Fx.shared == _fx:
		Fx.shared = null


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 6
	add_child(_hud)
	_alive_label = Label.new()
	_alive_label.position = Vector2(20, 18)
	_alive_label.add_theme_font_override("font", Kit.font())
	_alive_label.add_theme_font_size_override("font_size", 32)
	_alive_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.85))
	_alive_label.add_theme_color_override("font_outline_color", Color(0.08, 0.14, 0.24))
	_alive_label.add_theme_constant_override("outline_size", 7)
	_hud.add_child(_alive_label)

	_banner_label = Label.new()
	_banner_label.set_anchors_preset(Control.PRESET_CENTER)
	_banner_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_override("font", Kit.font())
	_banner_label.add_theme_font_size_override("font_size", 58)
	_banner_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.32))
	_banner_label.add_theme_color_override("font_outline_color", Color(0.08, 0.12, 0.22))
	_banner_label.add_theme_constant_override("outline_size", 10)
	_banner_label.text = "SUMMIT BRAWL!"
	_hud.add_child(_banner_label)


func _build_peak() -> void:
	# Slippery icy domed mountain peak with steep drop-off sides and snowy cliff skirt.
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()
	const RINGS := 14
	const SEGS := 36
	for r_i in RINGS:
		var r0 := PEAK_RADIUS * float(r_i) / float(RINGS)
		var r1 := PEAK_RADIUS * float(r_i + 1) / float(RINGS)
		var y0 := _peak_y(r0)
		var y1 := _peak_y(r1)
		var c0 := _peak_color(r0)
		var c1 := _peak_color(r1)
		for s_i in SEGS:
			var a0 := TAU * float(s_i) / float(SEGS)
			var a1 := TAU * float(s_i + 1) / float(SEGS)
			var p00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var p01 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
			var p10 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
			var p11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
			_quad(tool, p00, p01, p10, p11, c0, c1)
			col_faces.append_array([p00, p10, p01, p10, p11, p01])
	# Steep icy mountain cliff skirt plunging down into the winter sea.
	var cliff_top := _peak_y(PEAK_RADIUS)
	for s_i in SEGS:
		var a0 := TAU * float(s_i) / float(SEGS)
		var a1 := TAU * float(s_i + 1) / float(SEGS)
		var t0 := Vector3(cos(a0) * PEAK_RADIUS, cliff_top, sin(a0) * PEAK_RADIUS)
		var t1 := Vector3(cos(a1) * PEAK_RADIUS, cliff_top, sin(a1) * PEAK_RADIUS)
		var b0 := Vector3(cos(a0) * (PEAK_RADIUS + 14.0), -12.0, sin(a0) * (PEAK_RADIUS + 14.0))
		var b1 := Vector3(cos(a1) * (PEAK_RADIUS + 14.0), -12.0, sin(a1) * (PEAK_RADIUS + 14.0))
		_quad(tool, t0, t1, b0, b1, Color(0.45, 0.56, 0.72), Color(0.22, 0.30, 0.44))
	tool.generate_normals()

	var peak_mesh := MeshInstance3D.new()
	peak_mesh.name = "MountainPeak"
	peak_mesh.mesh = tool.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.4
	peak_mesh.material_override = mat
	add_child(peak_mesh)

	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	# Super slick peak ice!
	body.set_meta(&"surface", {"walk": false, "friction": 0.018, "brake": 0.14, "foot_grip": 0.25, "look": "track_ice"})
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(col_faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)

	# Glowing shrinking safe-zone danger ring.
	var torus := TorusMesh.new()
	torus.inner_radius = 0.96
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 8
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = Color(1.0, 0.38, 0.22)
	_ring_mesh = MeshInstance3D.new()
	_ring_mesh.mesh = torus
	_ring_mesh.material_override = rmat
	_ring_mesh.position = Vector3(0.0, _peak_y(RING_START) + 0.14, 0.0)
	_ring_mesh.scale = Vector3(RING_START, 0.35, RING_START)
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring_mesh)


static func _peak_y(r: float) -> float:
	var u := clampf(r / PEAK_RADIUS, 0.0, 1.0)
	return PEAK_BASE_Y + PEAK_CROWN * (1.0 - u * u * 1.15)


static func _peak_color(r: float) -> Color:
	var u := clampf(r / PEAK_RADIUS, 0.0, 1.0)
	if u > 0.86:
		return Color(0.95, 0.42, 0.36)		# icy danger lip
	return Color(0.84, 0.94, 1.0).lerp(Color(0.56, 0.80, 0.96), u)


func _spawn_racers(grid: Array) -> void:
	var count := grid.size()
	for i in count:
		var entry: Dictionary = grid[i]
		var node: RigidBody3D = PenguinScene.instantiate()
		node.racer_id = int(entry["id"])
		node.display_name = str(entry["name"])
		node.skin = str(entry["skin"])
		# koth.gd drives 360-degree camera-relative arena steering directly so touch & keys feel crisp.
		node.controls = null
		add_child(node)
		var ang := TAU * float(i) / float(maxi(1, count))
		var r_spawn := 10.5
		var pos := Vector3(cos(ang) * r_spawn, _peak_y(r_spawn) + 0.72, sin(ang) * r_spawn)
		var inward := Vector3(-cos(ang), 0.0, -sin(ang)).normalized()
		node.place(Transform3D(Basis.looking_at(inward, Vector3.UP), pos), 0.0)
		node.on_butt = true
		node.set_locked(true)
		_racers.append({
			"id": int(entry["id"]),
			"name": str(entry["name"]),
			"skin": str(entry["skin"]),
			"bot": bool(entry.get("bot", int(entry["id"]) != my_id)),
			"node": node,
			"alive": true,
			"seed": randf() * 100.0,
		})
	_update_alive_text()


func _racer(id: int) -> Dictionary:
	for r: Dictionary in _racers:
		if int(r["id"]) == id:
			return r
	return {}


func _process(delta: float) -> void:
	if cam != null and cam.intro_active():
		if controls != null and (controls.touch_tap or Input.is_action_just_pressed("action")):
			controls.touch_tap = false
			cam.skip_intro()
		return
	if _phase == "count":
		_countdown -= delta
		var n := int(ceil(_countdown))
		if n != _count_shown and n > 0 and n <= 3:
			_count_shown = n
			_banner_label.text = str(n)
			if sfx != null:
				sfx.play_event("count")
		if _countdown <= 0.0:
			_phase = "live"
			_banner_label.text = "PUSH THEM OFF!"
			if sfx != null:
				sfx.play_event("go")
			for r: Dictionary in _racers:
				var node: RigidBody3D = r["node"]
				node.set_locked(false)
				node.on_butt = true
	elif _phase == "live":
		_clock += delta
		if _clock > 1.4 and _banner_label.visible:
			_banner_label.visible = false
		_ring_radius = lerpf(RING_START, RING_END, clampf(_clock / SHRINK_TIME, 0.0, 1.0))
		_ring_mesh.scale = Vector3(_ring_radius, 0.35, _ring_radius)
		_ring_mesh.position.y = _peak_y(_ring_radius) + 0.12
	elif _phase == "over":
		_over_wait -= delta
		if _over_wait <= 0.0:
			_emit_results()


func _physics_process(delta: float) -> void:
	if _phase != "live":
		return
	for key: Variant in _bonk_cool.keys():
		var left := float(_bonk_cool[key]) - delta
		if left <= 0.0:
			_bonk_cool.erase(key)
		else:
			_bonk_cool[key] = left

	var alive_list: Array[Dictionary] = []
	for r: Dictionary in _racers:
		if not bool(r["alive"]):
			continue
		var node: RigidBody3D = r["node"]
		var pos := node.global_position
		var horiz := Vector2(pos.x, pos.z)
		var dist := horiz.length()
		# Give every penguin an outward track_forward along its current velocity (or inward if slow)
		# so penguin.gd's steering and belly-slide work smoothly in 360 degrees on the arena!
		var v_h := Vector3(node.linear_velocity.x, 0.0, node.linear_velocity.z)
		if v_h.length_squared() > 1.0:
			node.track_forward = v_h.normalized()
		elif dist > 0.5:
			node.track_forward = Vector3(-pos.x, 0.0, -pos.z).normalized()
		# Extra outward icy pull outside the shrinking safe ring!
		if dist > _ring_radius and node.grounded:
			var out_dir := Vector3(pos.x, 0.0, pos.z).normalized()
			node.linear_velocity += out_dir * (9.5 + (dist - _ring_radius) * 2.2) * delta
		if bool(r["bot"]):
			_drive_bot(r, delta)
		elif int(r["id"]) == my_id and controls != null:
			_drive_player(node, delta)
		if pos.y < FALL_Y or dist > PEAK_RADIUS + 4.5:
			r["alive"] = false
			node.visible = false
			node.set_locked(true)
			_eliminated.append(r)
			_update_alive_text()
			if int(r["id"]) == my_id:
				if sfx != null:
					sfx.play_event("hit")
				_banner_label.visible = true
				_banner_label.text = "KNOCKED OFF!"
				# Switch camera to orbit/watch the remaining crown fight!
				for other: Dictionary in _racers:
					if bool(other["alive"]) and cam != null:
						cam.follow(other["node"], true)
						break
			elif sfx != null:
				sfx.play_event("rival_hit")
			continue
		alive_list.append(r)

	# Heavy KOTH bonks: ramming rivals sends them flying toward the cliff with starbits!
	for i in alive_list.size():
		var ra := alive_list[i]
		var na: RigidBody3D = ra["node"]
		for j in range(i + 1, alive_list.size()):
			var rb := alive_list[j]
			var nb: RigidBody3D = rb["node"]
			var key := "%d:%d" % [int(ra["id"]), int(rb["id"])]
			if _bonk_cool.has(key):
				continue
			var diff_p := nb.global_position - na.global_position
			if diff_p.length_squared() > 1.75 * 1.75:
				continue
			_bonk_cool[key] = 0.45
			var sa := na.linear_velocity.length()
			var sb := nb.linear_velocity.length()
			var dir := Vector3(diff_p.x, 0.0, diff_p.z)
			dir = dir.normalized() if dir.length_squared() > 0.001 else Vector3.RIGHT
			var power_a := clampf((sa + (6.0 if not na.on_butt else 0.0)) / 18.0, 0.45, 1.4)
			var power_b := clampf((sb + (6.0 if not nb.on_butt else 0.0)) / 18.0, 0.45, 1.4)
			nb.bonk(dir * lerpf(9.5, 16.5, clampf(power_a, 0.0, 1.0)), power_a)
			na.bonk(-dir * lerpf(9.5, 16.5, clampf(power_b, 0.0, 1.0)), power_b)
			var mid := (na.global_position + nb.global_position) * 0.5 + Vector3.UP * 0.4
			StarbitFx.spawn(self, mid, dir, (na.linear_velocity + nb.linear_velocity) * 0.5, maxf(power_a, power_b))
			if (int(ra["id"]) == my_id or int(rb["id"]) == my_id) and sfx != null:
				sfx.play_event("bonk")

	if alive_list.size() <= 1:
		_phase = "over"
		_over_wait = 2.0
		_banner_label.visible = true
		if alive_list.size() == 1:
			var winner := alive_list[0]
			var win_node: RigidBody3D = winner["node"]
			win_node.finished = true
			win_node.cheer()
			_banner_label.text = "%s WINS!" % str(winner["name"]).to_upper()
			if cam != null:
				cam.follow(win_node, true)
		else:
			_banner_label.text = "DRAW!"
		if sfx != null:
			sfx.play_event("finish")


func _drive_player(node: RigidBody3D, delta: float) -> void:
	var inp: Dictionary = controls.poll()
	var stick: Vector2 = inp.get("stick", Vector2.ZERO)
	var charge: bool = bool(inp.get("action", false))
	var fwd := Vector3.FORWARD
	var right := Vector3.RIGHT
	if cam != null:
		fwd = Vector3(-cam.global_basis.z.x, 0.0, -cam.global_basis.z.z)
		if fwd.length_squared() > 0.001:
			fwd = fwd.normalized()
		else:
			fwd = Vector3.FORWARD
		right = Vector3(cam.global_basis.x.x, 0.0, cam.global_basis.x.z).normalized()
	var move_dir := right * stick.x - fwd * stick.y
	var mag := minf(1.0, move_dir.length())
	node.on_butt = not charge
	node.tucked = charge
	var flat_v := Vector3(node.linear_velocity.x, 0.0, node.linear_velocity.z)
	if mag > 0.06:
		var want := move_dir.normalized()
		var max_spd := 22.0 if charge else 15.0
		var accel := 24.0 if charge else 18.0
		var steered := flat_v.move_toward(want * max_spd * mag, accel * delta)
		node.linear_velocity.x = steered.x
		node.linear_velocity.z = steered.z
		node.face_dir = node.face_dir.lerp(want, clampf(delta * 9.0, 0.0, 1.0)).normalized()
	elif charge:
		# Holding action with no stick belly-charges straight ahead!
		var aim := Vector3(node.face_dir.x, 0.0, node.face_dir.z)
		if aim.length_squared() > 0.001:
			var steered := flat_v.move_toward(aim.normalized() * 20.0, 18.0 * delta)
			node.linear_velocity.x = steered.x
			node.linear_velocity.z = steered.z


func _drive_bot(r: Dictionary, delta: float) -> void:
	var node: RigidBody3D = r["node"]
	var pos := node.global_position
	var horiz := Vector3(pos.x, 0.0, pos.z)
	var dist := horiz.length()
	var want_dir := -horiz.normalized() if dist > 0.5 else Vector3.FORWARD
	var charge := false
	if dist < _ring_radius * 0.78:
		# Look for a rival to belly-ram off the edge!
		var best_d := 14.0
		for other: Dictionary in _racers:
			if other == r or not bool(other["alive"]):
				continue
			var opos: Vector3 = (other["node"] as Node3D).global_position
			var to_o := Vector3(opos.x - pos.x, 0.0, opos.z - pos.z)
			var d := to_o.length()
			if d < best_d and d > 0.5:
				best_d = d
				want_dir = to_o / d
				charge = d < 7.0
	else:
		# Urgent: carve hard back toward the safe peak center!
		charge = false
	var speed := node.linear_velocity.length()
	var accel := 15.0 if charge else 11.0
	node.on_butt = not charge
	node.tucked = charge
	var flat_v := Vector3(node.linear_velocity.x, 0.0, node.linear_velocity.z)
	var target_v := want_dir * (21.0 if charge else 13.5)
	var steered := flat_v.move_toward(target_v, accel * delta)
	node.linear_velocity.x = steered.x
	node.linear_velocity.z = steered.z
	if speed > 0.5:
		node.face_dir = Vector3(steered.x, 0.0, steered.z).normalized()


func _update_alive_text() -> void:
	var alive := 0
	for r: Dictionary in _racers:
		if bool(r["alive"]):
			alive += 1
	if _alive_label != null:
		_alive_label.text = "ALIVE: %d / %d" % [alive, _racers.size()]


func _emit_results() -> void:
	_phase = "done"
	# Survivors first, then eliminated in reverse order (last eliminated = 2nd place!).
	var rows: Array = []
	for r: Dictionary in _racers:
		if bool(r["alive"]):
			rows.append({"id": int(r["id"]), "name": str(r["name"]), "skin": str(r["skin"]), "time": snappedf(_clock, 0.001), "bot": bool(r["bot"])})
	for i in range(_eliminated.size() - 1, -1, -1):
		var e: Dictionary = _eliminated[i]
		rows.append({"id": int(e["id"]), "name": str(e["name"]), "skin": str(e["skin"]), "time": -1.0, "bot": bool(e["bot"])})
	finished.emit(rows)


func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, c0: Color, c1: Color) -> void:
	tool.set_color(c0); tool.add_vertex(a)
	tool.set_color(c1); tool.add_vertex(c)
	tool.set_color(c0); tool.add_vertex(b)
	tool.set_color(c1); tool.add_vertex(c)
	tool.set_color(c1); tool.add_vertex(d)
	tool.set_color(c0); tool.add_vertex(b)
