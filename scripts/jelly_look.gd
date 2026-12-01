extends RefCounted
## What every jelly shares: its meshes, its materials, its settings and how it lands. Call
## load_all() while the game loads. Used by jelly_guard.gd (round a racer) and
## jelly_field.gd (on the track). bubble_mesh() is for an item bubble.

const MODEL := "res://models/items/moon_jelly.glb"
const Body := preload("res://scripts/jelly_node.gd")
const SHADER := preload("res://shaders/jelly.gdshader")
const ON_PENGUIN := preload("res://shaders/jelly_light.gdshader")
## The middle of the bell, above the model's origin (in bell radii).
const MIDDLE := 0.14
const ZAP_TIME := 0.35
const SPARKS := 8
## How far one on the track rises and sinks (in bell radii).
const BOB := 0.10
## What's in a bubble: each one's middle, size and tilt. A bubble's item has its -X side to the
## camera. At any beat, opening or sway, nothing is further than 1.49 from the middle. Only the fringe is
## shorter in there (BUBBLE_FRINGE of Gulp's length): the movement is the same.
const ONE := [[Vector3(0.0, 0.0, 0.0), 1.0, Vector3(0.0, 0.0, 0.35)]]
const THREE := [
	[Vector3(0.0, 0.72, 0.0), 0.5, Vector3(0.0, 0.0, 0.35)],
	[Vector3(0.0, -0.36, 0.62), 0.5, Vector3(0.0, 0.0, 0.35)],
	[Vector3(0.0, -0.36, -0.62), 0.5, Vector3(0.0, 0.0, 0.35)],
]
const BUBBLE_FRINGE := 0.4
const BUBBLE_MIDDLE := 0.22
## Their scales in a bubble (the "size" in items.gd): 0.64 m at most, and the film never comes
## nearer than 0.69.
const BUBBLE_ONE := 0.43
const BUBBLE_THREE := 0.43

## The look's settings: 1 is normal, 0 is off. Change them with set_look().
static var look := {&"glow": 1.0, &"beat": 1.0, &"ground": 1.0, &"penguin": 1.0}

static var _mesh: ArrayMesh
## Every jelly's own material (its arms need one each). They all share one program.
static var _skins: Array[WeakRef] = []
## The ones in the bubbles: every bubble shows the same ones, moved once a frame.
static var _bubble_bodies: Array[MeshInstance3D] = []
static var _bubbles := {}
static var _light := {}


static func load_all() -> void:
	if _mesh != null:
		return
	var scene: Node = (load(MODEL) as PackedScene).instantiate()
	_mesh = _with_glow((scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh)
	scene.free()
	_bubbles[1] = _bubble(ONE)
	_bubbles[3] = _bubble(THREE)
	(Engine.get_main_loop() as SceneTree).process_frame.connect(_move_bubbles)
	_send()


## One node, hidden, ready to be shown.
static func make_node(parent: Node) -> MeshInstance3D:
	load_all()
	var node: MeshInstance3D = Body.new()
	node.mesh = _mesh
	node.look_material = _make()
	node.material_override = node.look_material
	node.beat_strength = look[&"beat"]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.top_level = true
	# (the same all round, so it's sorted by its middle; wide enough for its light on the ground)
	node.custom_aabb = AABB(Vector3.ONE * -4.0, Vector3.ONE * 8.0)
	node.visible = false
	parent.add_child(node)
	node.start(Basis.IDENTITY)
	_send()
	return node


## For an item bubble: one jelly, or three (three draws). Give it to the bubble's own
## MeshInstance3D like any other item's mesh, with no material override. It beats by itself.
static func bubble_mesh(count: int) -> Mesh:
	load_all()
	return _bubbles[3 if count > 1 else 1]


## Any of "glow" (in and round each jelly), "beat" (how much its light moves with the
## beat), "ground" and "penguin" (its light on them).
static func set_look(values: Dictionary) -> void:
	for key: String in values:
		look[StringName(key)] = maxf(0.0, float(values[key]))
	_send()


## The same five as the bubbles'. Only how bright it is round them is used.
static func set_light(_sun_direction: Vector3, _sun_colour: Color, sky: Color, horizon: Color, ground: Color) -> void:
	var bright := maxf(maxf(sky.get_luminance(), horizon.get_luminance()), ground.get_luminance())
	_light = {
		&"night": 1.0 - smoothstep(0.22, 0.55, bright),
	}
	_send()


static func _send() -> void:
	var kept: Array[WeakRef] = []
	for skin in _skins:
		var material: ShaderMaterial = skin.get_ref()
		if material == null:
			continue
		kept.append(skin)
		material.set_shader_parameter(&"glow_amount", look[&"glow"])
		material.set_shader_parameter(&"beat_strength", look[&"beat"])
		material.set_shader_parameter(&"ground_light", look[&"ground"])
		for setting: StringName in _light:
			material.set_shader_parameter(setting, _light[setting])
	_skins = kept


static func send_state(node: MeshInstance3D, zap: float, solid: float, bob: float, pool: float) -> void:
	node.beat_strength = look[&"beat"]
	node.look_material.set_shader_parameter(&"zap", zap)
	node.look_material.set_shader_parameter(&"solid", solid)
	node.look_material.set_shader_parameter(&"bob", bob)
	node.look_material.set_shader_parameter(&"pool", pool)


## `point` is on the ground, or anywhere level with it. Call it after put().
static func send_ground(node: MeshInstance3D, up: Vector3, point: Vector3) -> void:
	node.look_material.set_shader_parameter(&"ground", Vector4(up.x, up.y, up.z, (node.global_position - point).dot(up)))


## Puts the middle of its bell at a point.
static func put(node: MeshInstance3D, at: Vector3, turn: Basis, size: float, squash := 1.0) -> void:
	var wide := 1.0 / sqrt(squash)
	node.global_transform = Transform3D(turn.scaled_local(Vector3(wide, squash, wide) * size),
			at - turn.y * MIDDLE * size * squash)


## Turned so that `up` is up, with the rest following `ahead`.
static func stand(up: Vector3, ahead: Vector3) -> Basis:
	var side := ahead.cross(up)
	if side.length() < 0.001:
		side = (Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.BACK).cross(up)
	side = side.normalized()
	return Basis(side, up, side.cross(up))


## After it lands: how far above its resting place it is (x, metres), and its squash (y).
static func bounce(time: float) -> Vector2:
	if time <= 0.0 or time >= 0.9:
		return Vector2(0.0, 1.0)
	var fade := exp(-5.0 * time) * (1.0 - smoothstep(0.6, 0.9, time))
	var squash := 1.0 - 0.26 * fade * cos(TAU * time / 0.26) * smoothstep(0.0, 0.05, time)
	return Vector2(0.24 * fade * absf(sin(PI * time / 0.26)), squash)


## Where something touches a jelly, for crackles to start from: {position, direction}, both in
## the world. The direction points from the jelly towards what it touched.
static func contact(at: Vector3, direction: Vector3, size: float) -> Dictionary:
	var way := direction.normalized() if direction.length() > 0.001 else Vector3.UP
	return {"position": at + way * size * 0.9, "direction": way}


# ---------------------------------------------------------------- making them

static func _make() -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = SHADER
	made.set_shader_parameter(&"place_turn", Basis.IDENTITY)
	_skins.append(weakref(made))
	return made


static func _bubble(spots: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for k in spots.size():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _mesh.surface_get_arrays(0))
		var body: MeshInstance3D = Body.new()
		body.look_material = _make()
		var turn := Basis.from_euler(spots[k][2])
		var size: float = spots[k][1]
		var at: Vector3 = (spots[k][0] as Vector3) - turn.y * BUBBLE_MIDDLE * size
		body.look_material.set_shader_parameter(&"place", Vector4(at.x, at.y, at.z, size))
		body.look_material.set_shader_parameter(&"place_turn", turn)
		body.look_material.set_shader_parameter(&"fringe", BUBBLE_FRINGE)
		body.look_material.set_shader_parameter(&"halo", 0.0)
		# always before the bubble, so both of its walls are drawn over it
		body.look_material.render_priority = k - 8
		body.start(Basis.IDENTITY)
		_bubble_bodies.append(body)
		mesh.surface_set_material(k, body.look_material)
	mesh.custom_aabb = AABB(Vector3.ONE * -2.0, Vector3.ONE * 4.0)
	return mesh


static func _move_bubbles() -> void:
	var delta := (Engine.get_main_loop() as SceneTree).root.get_process_delta_time()
	for body in _bubble_bodies:
		body.beat_strength = look[&"beat"]
		body.step(delta, Vector3.ZERO, Basis.IDENTITY)


## Gulp's mesh as it is (without the importer's simpler versions, which would lose its fringe), with
## the light on the ground and the glow before it and the sparks after it, as flat squares.
static func _with_glow(plain: Mesh) -> ArrayMesh:
	var arrays := plain.surface_get_arrays(0)
	var kept := []
	kept.resize(Mesh.ARRAY_MAX)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var more: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var flats: Array = [[Vector3.ZERO, 1.0, 0.0], [Vector3.ZERO, 0.5, 0.0]]
	for k in SPARKS:
		var turn := TAU * k / SPARKS + 0.3
		flats.append([Vector3(cos(turn), 0.35 * sin(turn * 2.0 + 1.0) + 0.25, sin(turn)).normalized(), 0.0, fmod(k * 0.37, 1.0)])
	var flat_order := PackedInt32Array()
	for flat: Array in flats:
		var first := points.size()
		for corner: Vector2 in [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]:
			points.append(flat[0])
			normals.append(Vector3.UP)
			uvs.append(corner)
			more.append(Vector2(flat[2], 0.0))
			colours.append(Color(1.0, flat[1], 1.0))
		flat_order.append_array([first, first + 1, first + 2, first, first + 2, first + 3])
	var order := flat_order.slice(0, 12)
	order.append_array(arrays[Mesh.ARRAY_INDEX])
	order.append_array(flat_order.slice(12))
	kept[Mesh.ARRAY_VERTEX] = points
	kept[Mesh.ARRAY_NORMAL] = normals
	kept[Mesh.ARRAY_TEX_UV] = uvs
	kept[Mesh.ARRAY_TEX_UV2] = more
	kept[Mesh.ARRAY_COLOR] = colours
	kept[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, kept)
	return mesh
