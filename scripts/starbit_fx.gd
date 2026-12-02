extends Node3D
## Starbit burst with glowing tapered ribbon line trails for high-speed penguin bonks.
## Built with plain StandardMaterial3D + ImmediateMesh (zero custom shaders, zero instance
## uniforms) so it renders reliably on every WebGL 2 browser and phone.

const COLORS: Array[Color] = [
	Color(1.0, 0.88, 0.22),		# sunny gold
	Color(0.28, 0.90, 1.0),		# sky cyan
	Color(1.0, 0.42, 0.72),		# coral pink
	Color(0.45, 1.0, 0.58),		# mint lime
	Color(0.76, 0.56, 1.0),		# lavender
	Color(1.0, 0.99, 0.92),		# star white
]
const TRAIL_STEPS := 8
const GRAVITY := 14.0

static var _star_mesh: ArrayMesh
static var _flash_mesh: ArrayMesh
static var _trail_mat: StandardMaterial3D
static var _flash_mat: StandardMaterial3D
static var _bit_mats: Array[StandardMaterial3D] = []

var _bits: Array[Dictionary] = []
var _flash: MeshInstance3D
var _trail_mesh: ImmediateMesh
var _trail_node: MeshInstance3D
var _age := 0.0
var _max_life := 0.75


static func spawn(parent: Node, at: Vector3, push: Vector3, carry: Vector3, power := 1.0) -> Node3D:
	var fx := new()
	parent.add_child(fx)
	fx.start(at, push, carry, power)
	return fx


func start(at: Vector3, push: Vector3, carry: Vector3, power := 1.0) -> void:
	_ensure_assets()
	top_level = true
	global_position = Vector3.ZERO

	# Crisp impact flash star right at the bonk point.
	_flash = MeshInstance3D.new()
	_flash.mesh = _flash_mesh
	_flash.material_override = _flash_mat
	_flash.layers = 3
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.position = at
	add_child(_flash)

	# One batched ImmediateMesh draws every starbit's glowing line trail in a single draw call.
	_trail_mesh = ImmediateMesh.new()
	_trail_node = MeshInstance3D.new()
	_trail_node.mesh = _trail_mesh
	_trail_node.material_override = _trail_mat
	_trail_node.layers = 3
	_trail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_trail_node)

	var dir := push.normalized() if push.length_squared() > 0.01 else Vector3.RIGHT
	var up := Vector3.UP
	var side := dir.cross(up)
	side = side.normalized() if side.length_squared() > 0.01 else Vector3.FORWARD
	var count := clampi(int(roundf(lerpf(10.0, 15.0, power))), 10, 15)
	_max_life = 0.0

	for k in count:
		var ang := TAU * float(k) / float(count) + randf_range(-0.22, 0.22)
		var ring := dir * cos(ang) + side * sin(ang)
		var kick := (ring * randf_range(0.65, 1.1) + dir * randf_range(0.25, 0.75) + up * randf_range(0.35, 1.05)).normalized()
		var spd := randf_range(6.5, 13.5) * lerpf(0.85, 1.25, power)
		var life := randf_range(0.48, 0.72)
		_max_life = maxf(_max_life, life)
		var ci := (k + randi()) % COLORS.size()
		var node := MeshInstance3D.new()
		node.mesh = _star_mesh
		node.material_override = _bit_mats[ci]
		node.layers = 3
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var start_pos := at + kick * randf_range(0.05, 0.22)
		node.position = start_pos
		node.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		add_child(node)
		var hist: Array[Vector3] = []
		for _h in TRAIL_STEPS:
			hist.append(start_pos)
		_bits.append({
			"node": node,
			"pos": start_pos,
			"vel": carry * 0.28 + kick * spd,
			"spin": Vector3(randf_range(-14.0, 14.0), randf_range(-14.0, 14.0), randf_range(-14.0, 14.0)),
			"size": randf_range(0.16, 0.28) * lerpf(0.9, 1.2, power),
			"life": life,
			"color": COLORS[ci],
			"hist": hist,
		})


func _process(delta: float) -> void:
	_age += delta
	if _age >= _max_life + 0.08:
		queue_free()
		return

	if _flash != null:
		var ft := clampf(_age / 0.14, 0.0, 1.0)
		if ft >= 1.0:
			_flash.visible = false
		else:
			var sc := lerpf(0.2, 1.35, smoothstep(0.0, 0.35, ft)) * (1.0 - smoothstep(0.45, 1.0, ft))
			_flash.scale = Vector3.ONE * maxf(sc, 0.001)
			_flash.rotate_y(delta * 10.0)
			_flash.rotate_z(delta * 7.0)

	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam != null else Vector3(0.0, 10.0, 10.0)

	_trail_mesh.clear_surfaces()
	var drew := false
	for b: Dictionary in _bits:
		var life := float(b["life"])
		var u := _age / life
		var node: MeshInstance3D = b["node"]
		var vel: Vector3 = b["vel"]
		vel.y -= GRAVITY * delta
		vel *= exp(-1.8 * delta)
		var pos: Vector3 = (b["pos"] as Vector3) + vel * delta
		b["vel"] = vel
		b["pos"] = pos
		var hist: Array = b["hist"]
		hist.push_front(pos)
		if hist.size() > TRAIL_STEPS:
			hist.pop_back()

		if u >= 1.0:
			node.visible = false
			continue
		var pop := smoothstep(0.0, 0.12, u) * (1.0 - smoothstep(0.58, 1.0, u))
		var sc := float(b["size"]) * pop
		node.visible = sc > 0.004
		node.position = pos
		node.rotation += (b["spin"] as Vector3) * delta
		node.scale = Vector3.ONE * maxf(sc, 0.001)

		var col: Color = b["color"]
		var head_w := float(b["size"]) * 0.42 * pop
		if head_w < 0.003:
			continue
		if not drew:
			_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			drew = true
		var n := hist.size()
		for i in range(n - 1):
			var p0: Vector3 = hist[i]
			var p1: Vector3 = hist[i + 1]
			var seg := p0 - p1
			if seg.length_squared() < 0.00001:
				continue
			var f0 := 1.0 - float(i) / float(n - 1)
			var f1 := 1.0 - float(i + 1) / float(n - 1)
			var view := (cam_pos - (p0 + p1) * 0.5).normalized()
			var side := seg.cross(view)
			if side.length_squared() < 0.00001:
				continue
			side = side.normalized()
			var w0 := head_w * f0
			var w1 := head_w * f1
			var c0 := col.lerp(Color.WHITE, 0.55 * f0)
			c0.a = 0.92 * f0 * (1.0 - smoothstep(0.65, 1.0, u))
			var c1 := col.lerp(Color.WHITE, 0.3 * f1)
			c1.a = 0.85 * f1 * f1 * (1.0 - smoothstep(0.65, 1.0, u))
			var a0 := p0 + side * w0
			var b0 := p0 - side * w0
			var a1 := p1 + side * w1
			var b1 := p1 - side * w1
			_trail_mesh.surface_set_color(c0)
			_trail_mesh.surface_add_vertex(a0)
			_trail_mesh.surface_set_color(c0)
			_trail_mesh.surface_add_vertex(b0)
			_trail_mesh.surface_set_color(c1)
			_trail_mesh.surface_add_vertex(a1)
			_trail_mesh.surface_set_color(c0)
			_trail_mesh.surface_add_vertex(b0)
			_trail_mesh.surface_set_color(c1)
			_trail_mesh.surface_add_vertex(b1)
			_trail_mesh.surface_set_color(c1)
			_trail_mesh.surface_add_vertex(a1)
	if drew:
		_trail_mesh.surface_end()


static func _ensure_assets() -> void:
	if _star_mesh != null:
		return
	_star_mesh = _make_star_mesh(5, 1.0, 0.44, 0.42)
	_flash_mesh = _make_star_mesh(4, 1.0, 0.22, 0.22)
	_trail_mat = StandardMaterial3D.new()
	_trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail_mat.vertex_color_use_as_albedo = true
	_trail_mat.no_depth_test = false
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.albedo_color = Color(1.0, 0.99, 0.9)
	for c: Color in COLORS:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = c
		_bit_mats.append(m)


## A chunky 3D faceted star crystal (like a classic starbit).
static func _make_star_mesh(points: int, outer_r: float, inner_r: float, thick: float) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring: Array[Vector3] = []
	for i in points * 2:
		var ang := TAU * float(i) / float(points * 2)
		var r := outer_r if (i % 2) == 0 else inner_r
		ring.append(Vector3(cos(ang) * r, sin(ang) * r, 0.0))
	var front := Vector3(0.0, 0.0, thick)
	var back := Vector3(0.0, 0.0, -thick)
	var n := ring.size()
	for i in n:
		var a := ring[i]
		var b := ring[(i + 1) % n]
		tool.add_vertex(front)
		tool.add_vertex(b)
		tool.add_vertex(a)
		tool.add_vertex(back)
		tool.add_vertex(a)
		tool.add_vertex(b)
	tool.generate_normals()
	return tool.commit()
