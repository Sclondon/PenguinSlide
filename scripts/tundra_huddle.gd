extends Node3D
## Windswept Antarctic Tundra Scene — Big groups of penguins huddling together against the wind and snow.
## Press C to cycle camera views, drag to orbit, scroll to zoom!

const Look := preload("res://scripts/penguin_look.gd")
const Looks := preload("res://scripts/looks.gd")
const PenguinScene := preload("res://scenes/Penguin.tscn")
const ChickScene := preload("res://scenes/chick.tscn")
const SpeechBubble := preload("res://scripts/speech_bubble.gd")

const WIND_DIR := Vector3(0.963, 0.0, 0.270)
const HUDDLE_CENTERS: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.0),
	Vector3(-15.5, 0.0, -11.0),
	Vector3(14.5, 0.0, -13.5),
]

var _cam: Camera3D
var _ext_cam := false
var _player: RigidBody3D
var _in_huddle := false
var _welcome_cool := 0.0
var _cam_mode := 0
var _cam_yaw := 0.52
var _cam_pitch := -0.22
var _cam_dist := 18.5
var _cam_pivot := Vector3(0.0, 1.3, 0.0)
var _orbiting := false
var _clock := 0.0
var _bubble_timer := 2.4

## [{node, base_pos, center, angle, ring, phase, species, is_chick}]
var _penguins: Array[Dictionary] = []
var _aurora_mesh: MeshInstance3D

const HUDDLE_LINES := [
	"Brrr! Stay close!",
	"So cozy in here!",
	"My turn in the middle!",
	"Wind's picking up!",
	"Warm flippers!",
	"Huddle tight!",
	"Snug as a chick!",
]


func _ready() -> void:
	_build_atmosphere()
	_build_tundra_terrain()
	_build_ice_outcrops()
	_build_aurora_ribbon()
	_build_blizzard_particles()
	_spawn_all_huddles()
	if not _ext_cam:
		_setup_camera()


## Launches playable Tundra Huddle hangout mode inside the main game!
func begin(my_skin: String, my_name: String, input_controls: Node, race_cam: Camera3D) -> void:
	_ext_cam = true
	if _cam != null and _cam != race_cam and is_instance_valid(_cam):
		_cam.queue_free()
	_cam = race_cam
	if _cam != null:
		_cam.set("target", null)
		_cam.make_current()
	if _player != null and is_instance_valid(_player):
		_player.queue_free()
	_player = PenguinScene.instantiate()
	_player.skin = my_skin
	_player.display_name = my_name
	_player.controls = input_controls
	_player.locked = false
	_player.on_foot = true
	_player.track_walk = true
	_player.track_forward = Vector3(0.0, 0.0, -1.0)
	_player.track_up = Vector3.UP
	add_child(_player)
	var sy := _terrain_height(0.0, 6.2)
	var xf := Transform3D(Basis.IDENTITY, Vector3(0.0, sy + 1.0, 6.2))
	_player.place(xf, 0.0)
	_player.stand()
	if _cam != null:
		_cam.look_at_from_position(Vector3(0.0, sy + 4.4, 13.5), Vector3(0.0, sy + 1.2, 2.0), Vector3.UP)


func _build_atmosphere() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var smat := ProceduralSkyMaterial.new()
	# Polar twilight: deep arctic indigo zenith, soft slate-blue mid sky, warm amber-peach low polar horizon!
	smat.sky_top_color = Color(0.07, 0.12, 0.24)
	smat.sky_horizon_color = Color(0.56, 0.62, 0.72)
	smat.ground_bottom_color = Color(0.18, 0.24, 0.34)
	smat.ground_horizon_color = Color(0.54, 0.60, 0.70)
	smat.sun_angle_max = 18.0
	smat.sun_curve = 0.09
	sky.sky_material = smat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.46, 0.58, 0.78)
	env.ambient_light_energy = 0.52
	# Sweeping blowing-snow twilight fog
	env.fog_enabled = true
	env.fog_light_color = Color(0.50, 0.60, 0.74)
	env.fog_density = 0.011
	env.fog_sky_affect = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	we.environment = env
	add_child(we)

	# Low polar golden-amber rim sun cutting across the snowdrifts
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-16.0, -58.0, 0.0)
	sun.light_color = Color(1.0, 0.82, 0.62)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	add_child(sun)

	# Cool arctic sky fill from opposite side
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-38.0, 125.0, 0.0)
	fill.light_color = Color(0.46, 0.66, 0.92)
	fill.light_energy = 0.38
	add_child(fill)


func _terrain_height(x: float, z: float) -> float:
	# Gentle windswept sastrugi snowdrifts — flat cozy bowl near the main huddle, rolling polar ridges far out
	var d := Vector2(x, z).length()
	var drift := (sin(x * 0.055 + z * 0.025) * 0.85 + cos(z * 0.075 - x * 0.03) * 0.55) * smoothstep(5.0, 22.0, d)
	var ridge := (sin(x * 0.018) * cos(z * 0.016) + 0.5 * sin((x - z) * 0.028)) * 11.0 * smoothstep(28.0, 95.0, d)
	var rim := maxf(0.0, d - 68.0) * 0.14
	return drift + ridge + rim


func _build_tundra_terrain() -> void:
	const N := 84
	const HALF := 160.0
	var pts: Array = []
	var cols: Array = []
	for iz in N + 1:
		var rp: Array[Vector3] = []
		var rc: Array[Color] = []
		var wz := lerpf(-HALF, HALF, float(iz) / float(N))
		for ix in N + 1:
			var wx := lerpf(-HALF, HALF, float(ix) / float(N))
			var wy := _terrain_height(wx, wz)
			rp.append(Vector3(wx, wy, wz))
			# Subtle wind-carved snow shading (warm sunlit crests, cool blue snow-shadow troughs)
			var crest := clampf((wy + 1.5) / 8.0, 0.0, 1.0)
			var ripple := 0.5 + 0.5 * sin(wx * 0.35 + wz * 0.12)
			var col := Color(0.58, 0.68, 0.82).lerp(Color(0.84, 0.88, 0.94), clampf(crest * 0.65 + ripple * 0.25, 0.0, 1.0))
			rc.append(col)
		pts.append(rp)
		cols.append(rc)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in N:
		for ix in N:
			var a: Vector3 = pts[iz][ix]
			var b: Vector3 = pts[iz][ix + 1]
			var c: Vector3 = pts[iz + 1][ix]
			var d: Vector3 = pts[iz + 1][ix + 1]
			# CW winding viewed from above (+Y normal)
			st.set_color(cols[iz][ix]); st.add_vertex(a)
			st.set_color(cols[iz][ix + 1]); st.add_vertex(b)
			st.set_color(cols[iz + 1][ix]); st.add_vertex(c)
			st.set_color(cols[iz][ix + 1]); st.add_vertex(b)
			st.set_color(cols[iz + 1][ix + 1]); st.add_vertex(d)
			st.set_color(cols[iz + 1][ix]); st.add_vertex(c)
	st.generate_normals()
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "TundraGround"
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.82
	mi.material_override = mat
	add_child(mi)

	# Walkable snow collider so the player penguin can waddle, jump, and slide across the tundra!
	var body := StaticBody3D.new()
	body.name = "TundraBody"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta(&"surface", {"walk": true, "friction": 0.35, "brake": 0.35, "foot_grip": 1.0, "look": "snow"})
	var cs := CollisionShape3D.new()
	var shape := mesh.create_trimesh_shape()
	if shape is ConcavePolygonShape3D:
		(shape as ConcavePolygonShape3D).backface_collision = true
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


func _build_ice_outcrops() -> void:
	# Sculpted blue-white glacial ice ridges and windbreak snow-rocks around the perimeter
	var rng := RandomNumberGenerator.new()
	rng.seed = 4207
	var ice_mat := StandardMaterial3D.new()
	ice_mat.albedo_color = Color(0.68, 0.85, 0.97)
	ice_mat.roughness = 0.28
	ice_mat.metallic = 0.05

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.32, 0.37, 0.46)
	rock_mat.roughness = 0.90

	for i in 24:
		var ang := float(i) / 24.0 * TAU + rng.randf_range(-0.14, 0.14)
		var dist := rng.randf_range(26.0, 82.0)
		var x := cos(ang) * dist
		var z := sin(ang) * dist
		var y := _terrain_height(x, z)
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		var base_r := rng.randf_range(4.0, 11.0)
		var h := rng.randf_range(4.0, 15.0)
		cm.bottom_radius = base_r
		cm.top_radius = rng.randf_range(0.4, base_r * 0.28)
		cm.height = h
		cm.radial_segments = rng.randi_range(5, 7)
		cm.rings = 1
		mi.mesh = cm
		mi.material_override = ice_mat if i % 3 != 0 else rock_mat
		mi.position = Vector3(x, y + h * 0.28, z)
		mi.rotation_degrees = Vector3(rng.randf_range(-12, 12), rng.randf_range(0, 360), rng.randf_range(-12, 12))
		mi.scale = Vector3(rng.randf_range(0.8, 1.4), 1.0, rng.randf_range(0.7, 1.3))
		add_child(mi)


func _build_aurora_ribbon() -> void:
	# Subtle translucent polar aurora curtain shimmering high over the tundra horizon
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEGS := 28
	for i in SEGS:
		var u0 := float(i) / float(SEGS)
		var u1 := float(i + 1) / float(SEGS)
		var x0 := lerpf(-130.0, 130.0, u0)
		var x1 := lerpf(-130.0, 130.0, u1)
		var z0 := -115.0 + sin(u0 * TAU * 1.4) * 24.0
		var z1 := -115.0 + sin(u1 * TAU * 1.4) * 24.0
		var y0 := 36.0 + cos(u0 * PI * 2.0) * 6.0
		var y1 := 36.0 + cos(u1 * PI * 2.0) * 6.0
		var fade0 := sin(u0 * PI)
		var fade1 := sin(u1 * PI)
		var bot0 := Color(0.18, 0.92, 0.68, 0.24 * fade0)
		var bot1 := Color(0.18, 0.92, 0.68, 0.24 * fade1)
		var top0 := Color(0.32, 0.44, 0.96, 0.0)
		var top1 := Color(0.32, 0.44, 0.96, 0.0)
		var a := Vector3(x0, y0, z0); var b := Vector3(x1, y1, z1)
		var c := Vector3(x0, y0 + 26.0, z0); var d := Vector3(x1, y1 + 26.0, z1)
		st.set_color(bot0); st.add_vertex(a)
		st.set_color(bot1); st.add_vertex(b)
		st.set_color(top0); st.add_vertex(c)
		st.set_color(bot1); st.add_vertex(b)
		st.set_color(top1); st.add_vertex(d)
		st.set_color(top0); st.add_vertex(c)
	_aurora_mesh = MeshInstance3D.new()
	_aurora_mesh.name = "PolarAurora"
	_aurora_mesh.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_aurora_mesh.material_override = mat
	add_child(_aurora_mesh)


func _build_blizzard_particles() -> void:
	# Layer 1: High-velocity blowing snow sweeping horizontally across the whole tundra
	var snow := CPUParticles3D.new()
	snow.name = "BlizzardSnow"
	snow.amount = 650
	snow.lifetime = 3.2
	snow.preprocess = 2.0
	snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	snow.emission_box_extents = Vector3(26.0, 12.0, 26.0)
	snow.position = Vector3(-12.0, 8.0, -4.0)
	snow.direction = Vector3(1.0, -0.24, 0.28).normalized()
	snow.spread = 14.0
	snow.initial_velocity_min = 12.0
	snow.initial_velocity_max = 19.0
	snow.gravity = Vector3(1.8, -1.6, 0.4)
	var flake := QuadMesh.new()
	flake.size = Vector2(0.14, 0.14)
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fmat.albedo_color = Color(0.96, 0.98, 1.0, 0.85)
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake.material = fmat
	snow.mesh = flake
	add_child(snow)

	# Layer 2: Low ground-hugging spindrift snow streaks whipping past the penguins' feet
	var drift := CPUParticles3D.new()
	drift.name = "GroundSpindrift"
	drift.amount = 240
	drift.lifetime = 2.1
	drift.preprocess = 1.5
	drift.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	drift.emission_box_extents = Vector3(22.0, 0.9, 22.0)
	drift.position = Vector3(-14.0, 0.9, -2.0)
	drift.direction = WIND_DIR
	drift.spread = 8.0
	drift.initial_velocity_min = 15.0
	drift.initial_velocity_max = 22.0
	drift.gravity = Vector3(0.0, -0.3, 0.0)
	var streak := QuadMesh.new()
	streak.size = Vector2(0.65, 0.08)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smat.albedo_color = Color(0.92, 0.96, 1.0, 0.42)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	streak.material = smat
	drift.mesh = streak
	add_child(drift)


func _spawn_all_huddles() -> void:
	# Main hero huddle in the foreground + 2 secondary background huddles across the snowy plain!
	_spawn_huddle(Vector3(0.0, 0.0, 0.0), [1, 7, 5, 6, 8, 0, 4, 2, 3], 22, 3, 101)
	_spawn_huddle(Vector3(-15.5, 0.0, -11.0), [1, 7, 5, 0, 4], 12, 2, 202)
	_spawn_huddle(Vector3(14.5, 0.0, -13.5), [6, 5, 8, 0, 1], 11, 2, 303)


func _spawn_huddle(center: Vector3, species_pool: Array, count: int, chick_count: int, seed_val: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val

	# Warm center: adorable fluffy baby chicks tucked safely inside the huddle!
	for c_i in chick_count:
		var ang := float(c_i) / maxf(1.0, float(chick_count)) * TAU + rng.randf_range(-0.3, 0.3)
		var rad := 0.48 if chick_count > 1 else 0.0
		var wx := center.x + cos(ang) * rad
		var wz := center.z + sin(ang) * rad
		var wy := _terrain_height(wx, wz)
		var chick := ChickScene.instantiate()
		chick.position = Vector3(wx, wy + 0.05, wz)
		chick.rotation.y = ang + PI
		add_child(chick)
		_penguins.append({
			"node": chick, "base_pos": chick.position, "center": center,
			"angle": ang, "ring": 0, "phase": rng.randf_range(0.0, TAU),
			"species": -1, "is_chick": true, "base_yaw": chick.rotation.y,
		})

	# Tight spiral rings of adult penguins leaning shoulder-to-shoulder against the wind!
	# Golden-angle phyllotaxis spiral gives a natural, organic wildlife-documentary huddle pack.
	const GOLDEN := 2.3999632
	for i in count:
		var r := 0.72 + sqrt(float(i) + 0.35) * 0.56
		var ang := float(i) * GOLDEN + rng.randf_range(-0.12, 0.12)
		var wx := center.x + cos(ang) * r
		var wz := center.z + sin(ang) * r
		var wy := _terrain_height(wx, wz)
		var sp: int = species_pool[i % species_pool.size()]
		var coat := 0
		var hat := 1 if (i % 6 == 0) else (3 if (i % 9 == 0) else 0)
		var scarf := 1 if (i % 4 == 0) else 0
		var lid := Looks.make(coat, hat, scarf, sp, i % 5, (i + 2) % 5)
		var m := Look.new_model(lid)
		m.position = Vector3(wx, wy + 0.70, wz)
		# Penguins face inward toward the warm center (with slight wind-shielding turn away from the gale!)
		var to_center := Vector2(center.x - wx, center.z - wz).normalized()
		var away_wind := Vector2(WIND_DIR.x, WIND_DIR.z).normalized()
		var face_2d := (to_center * 0.72 + away_wind * 0.28).normalized()
		var yaw := atan2(-face_2d.x, -face_2d.y)
		m.rotation.y = yaw
		add_child(m)
		Look.dress_model(m, lid)
		_penguins.append({
			"node": m, "base_pos": m.position, "center": center,
			"angle": ang, "ring": 1 if r < 2.6 else 2, "phase": rng.randf_range(0.0, TAU),
			"species": sp, "is_chick": false, "base_yaw": yaw,
		})


func _setup_camera() -> void:
	_cam = Camera3D.new()
	_cam.fov = 44.0
	_cam.far = 1200.0
	add_child(_cam)
	_cam.make_current()
	_apply_cam_preset(0)


func _apply_cam_preset(mode: int) -> void:
	_cam_mode = mode % 4
	match _cam_mode:
		0: # Hero 3/4 wide tundra view showing main huddle + distant huddles + aurora
			_cam_pivot = Vector3(0.0, 1.4, -1.5)
			_cam_yaw = 0.48; _cam_pitch = -0.22; _cam_dist = 15.5
		1: # Cozy close-up of the main penguin huddle
			_cam_pivot = Vector3(0.0, 1.1, 0.2)
			_cam_yaw = -0.35; _cam_pitch = -0.18; _cam_dist = 7.8
		2: # Dramatic low wind-level blizzard shot
			_cam_pivot = Vector3(0.0, 1.2, -1.0)
			_cam_yaw = 0.85; _cam_pitch = -0.08; _cam_dist = 11.5
		3: # Overhead spiral huddle view
			_cam_pivot = Vector3(0.0, 0.8, 0.0)
			_cam_yaw = 0.20; _cam_pitch = -0.95; _cam_dist = 14.0
	_update_cam()


func _update_cam() -> void:
	if _cam == null:
		return
	var off := Vector3(
		sin(_cam_yaw) * cos(_cam_pitch),
		-sin(_cam_pitch),
		cos(_cam_yaw) * cos(_cam_pitch)
	) * _cam_dist
	_cam.look_at_from_position(_cam_pivot + off, _cam_pivot, Vector3.UP)


func _process(delta: float) -> void:
	_clock += delta
	# Gentle polar gust factor
	var gust := 0.7 + 0.3 * sin(_clock * 1.15) + 0.15 * sin(_clock * 2.7)
	for entry: Dictionary in _penguins:
		var node: Node3D = entry["node"]
		if not is_instance_valid(node):
			continue
		var ph: float = entry["phase"]
		var ring: int = entry["ring"]
		var is_chick: bool = entry["is_chick"]
		# Synchronized warm huddle sway + slight shiver + lean into the wind on the outer rim
		var sway := sin(_clock * 1.8 + ph) * (0.055 if not is_chick else 0.08)
		var huddle_lean := (0.09 if ring == 2 else 0.04) * gust if not is_chick else 0.0
		var hop := absf(sin(_clock * 2.4 + ph)) * (0.035 if is_chick else 0.018)
		node.position = (entry["base_pos"] as Vector3) + Vector3(0.0, hop, 0.0)
		node.rotation = Vector3(huddle_lean + sin(_clock * 1.3 + ph) * 0.025, float(entry["base_yaw"]) + sway * 0.7, sway)

	# Gentle aurora shimmer
	if _aurora_mesh != null:
		_aurora_mesh.position.y = sin(_clock * 0.45) * 1.8

	# Occasional cozy speech bubbles from huddling penguins!
	_bubble_timer -= delta
	if _bubble_timer <= 0.0 and not _penguins.is_empty():
		_bubble_timer = randf_range(3.0, 5.2)
		var pick: Dictionary = _penguins[randi() % _penguins.size()]
		if not bool(pick["is_chick"]):
			SpeechBubble.ensure(self).speak(pick["node"], HUDDLE_LINES[randi() % HUDDLE_LINES.size()], true)

	# Playable mode: follow player penguin smoothly & trigger cozy huddle welcomes!
	if _player != null and is_instance_valid(_player):
		_welcome_cool = maxf(0.0, _welcome_cool - delta)
		var pp := _player.global_position
		# Keep player inside the playable tundra bowl
		if Vector2(pp.x, pp.z).length() > 48.0 or pp.y < -15.0:
			var sy := _terrain_height(0.0, 6.2)
			_player.place(Transform3D(Basis.IDENTITY, Vector3(0.0, sy + 1.0, 6.2)), 0.0)
			_player.stand()
			pp = _player.global_position
		# Check if player stepped into any penguin huddle!
		var now_in := false
		for hc: Vector3 in HUDDLE_CENTERS:
			if Vector2(pp.x - hc.x, pp.z - hc.z).length() < 4.4:
				now_in = true
				break
		if now_in and not _in_huddle and _welcome_cool <= 0.0:
			_welcome_cool = 5.0
			SpeechBubble.ensure(self).speak(_player, "So cozy in the huddle!", true)
		_in_huddle = now_in
		# Smooth chase camera behind player
		if _cam != null:
			var desired := pp + Vector3(sin(_cam_yaw) * 8.5, 4.2, cos(_cam_yaw) * 8.5)
			_cam.global_position = _cam.global_position.lerp(desired, clampf(delta * 5.0, 0.0, 1.0))
			_cam.look_at(pp + Vector3(0.0, 1.1, 0.0), Vector3.UP)
	elif not _orbiting:
		_cam_yaw += delta * 0.035
		_update_cam()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_C:
			_apply_cam_preset(_cam_mode + 1)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_orbiting = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_cam_dist = maxf(4.5, _cam_dist * 0.88); _update_cam()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_cam_dist = minf(42.0, _cam_dist * 1.14); _update_cam()
	elif event is InputEventMouseMotion and _orbiting:
		var mm := event as InputEventMouseMotion
		_cam_yaw -= mm.relative.x * 0.006
		_cam_pitch = clampf(_cam_pitch - mm.relative.y * 0.006, -1.35, -0.05)
		_update_cam()
