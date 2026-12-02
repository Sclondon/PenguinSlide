class_name CloudPuffs
extends Node3D
## Dust as little 3D cloud blobs: each a lump of balls that puffs up fast, drifts, and shrinks away.
## GameCommon's `godot/cloud-dust` (from Ringtail's foot dust; the user, 2026-11-01: "your foot dust particles should
## be 3d cloud blobs rather than just simple star texture"; "shouldnt just be a perfect sphere, but a cluster of them
## like a little clouds"; "it should spawn in little rings where you step"). The game says when a foot lands (`ring`),
## when to leave a trail (`puff`), and how big its world is (sizes and speeds are in the game's own units).
##
## Add one as a child of anything (it draws in world space); call `puff` or `ring`. Four lumps, each one MultiMesh,
## so it's at most four draws however many puffs there are; one material, no textures.
##
## Changed for Fish & Slips, 2026-12-01: hundreds of puffs, so the shader moves them (fx_puff.gdshader) and the script
## only writes each one once (moving them here cost 0.7 us each, every frame, on a fast PC). Each lump is now one soft
## skin, not separate balls. A game's own `material` has to be a
## ShaderMaterial that moves them the same way. Every new argument is optional.

const CLUSTERS := 4
## How many `hold` can show in a frame.
const HELD := 12
## Floats in an instance: 12 for the transform, 4 for the colour and size, 4 of its own.
const STRIDE := 20

## How many blobs there can be at once. A ring is 3 to 9 of them and each lives `life` seconds, so 90 covers a
## fast walker; a crowd needs more. When all are in use the oldest is taken.
@export_range(8, 2000) var blobs := 90
## How many of those only calls with `first` can use. Those can use any of the others too.
@export_range(0, 2000) var kept := 0
## The most there will ever be. Made at the start, so `limit` can change `blobs` later (0: as many as `blobs`).
@export_range(0, 4000) var most := 0
## How long a puff lives, in seconds: 0.55 is a quick scuff; 1.5 hangs in the air like smoke.
@export_range(0.1, 5.0, 0.01) var life := 0.55
## Its colour: pale dust by default.
@export var colour := Color(0.93, 0.89, 0.82)
## How flat a puff is: 1 a round cloud, 0.8 settled on the ground, 0.3 a low smear.
@export_range(0.1, 1.5, 0.01) var flat := 0.8
## How quickly the velocity a puff was given dies down (a second).
@export_range(0.0, 10.0, 0.01) var carry_drag := 0.7
## What they're drawn with: a ShaderMaterial that moves them as fx_puff.gdshader does (left empty: that one). Set it
## before the node enters the tree.
@export var material: Material

var _draws: Array[MultiMeshInstance3D] = []
var _buffers: Array[PackedFloat32Array] = []
var _dirty := [false, false, false, false]
## When each one's over.
var _dies := PackedFloat32Array()
var _born := PackedFloat32Array()
var _first := PackedByteArray()
var _trail := PackedByteArray()
## Nothing below this one is free.
var _low := 0
## One past the last one in use, and how many without `first` are.
var _top := 0
var _others := 0
var _clock := 1.0
var _held := 0
var _held_at := PackedVector3Array()
var _held_size := PackedFloat32Array()
var _held_colour := PackedColorArray()


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	global_transform = Transform3D.IDENTITY
	most = maxi(most, blobs)
	_dies.resize(most)
	_born.resize(most)
	_first.resize(most)
	_trail.resize(most)
	_held_at.resize(HELD)
	_held_size.resize(HELD)
	_held_colour.resize(HELD)
	if material == null:
		material = ShaderMaterial.new()
		(material as ShaderMaterial).shader = load("res://shaders/fx_puff.gdshader")
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter(&"flat_by", flat)
	for k in CLUSTERS:
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_colors = true
		many.use_custom_data = true
		many.mesh = cluster(k)
		many.instance_count = ceili(float(most) / CLUSTERS) + ceili(float(HELD) / CLUSTERS)
		many.visible_instance_count = 0
		# wide enough for any track, and nothing to work out each frame
		many.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
		var draw := MultiMeshInstance3D.new()
		draw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		draw.multimesh = many
		draw.material_override = material
		draw.layers = 3
		draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		draw.visible = false
		add_child(draw)
		_draws.append(draw)
		var buffer := PackedFloat32Array()
		buffer.resize(many.instance_count * STRIDE)
		_buffers.append(buffer)


## A little cloud: a few uneven lumps blended into one soft skin, low and wide. About 1 unit across before scaling,
## its bottom at 0. (Separate balls poking through each other looked like popcorn once there were a lot of them.)
static func cluster(variant: int) -> Mesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 + variant * 31
	var lumps: Array[Vector4] = [Vector4(0.0, 0.03, 0.0, 0.3)]
	var round_it := 4 + variant % 2
	for i in round_it:
		var a := TAU * i / round_it + rng.randf_range(-0.45, 0.45)
		var far := rng.randf_range(0.26, 0.33)
		lumps.append(Vector4(cos(a) * far, rng.randf_range(-0.07, 0.05), sin(a) * far, rng.randf_range(0.16, 0.235)))
	var lean := rng.randf() * TAU
	lumps.append(Vector4(cos(lean) * 0.14, 0.17, sin(lean) * 0.14, rng.randf_range(0.18, 0.22)))
	var middle := Vector3(0.0, 0.25, 0.0)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corners: Array in _ball(2):
		var points: Array[Vector3] = []
		for corner: Vector3 in corners:
			points.append(middle + corner * _reach(corner, lumps))
		if maxf(points[0].y, maxf(points[1].y, points[2].y)) < 0.07:
			continue		# nothing sees them from below
		for k in 3:
			# the way the skin faces, from two points beside it
			var way: Vector3 = corners[k]
			var side := way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized()
			var over := side.cross(way)
			var by := 0.035
			var one := (way + side * by).normalized()
			var two := (way + over * by).normalized()
			var here := way * _reach(way, lumps)
			var normal := (one * _reach(one, lumps) - here).cross(two * _reach(two, lumps) - here).normalized()
			if normal.dot(way) < 0.0:
				normal = -normal
			tool.set_normal(normal.lerp(way, 0.2).normalized())
			tool.add_vertex(Vector3(points[k].x, maxf(points[k].y, 0.0), points[k].z))
	tool.index()
	return tool.commit()


## How far the skin is from the middle, this way: the farthest lump's, blended softly with the others'.
static func _reach(way: Vector3, lumps: Array[Vector4]) -> float:
	const SOFT := 0.011
	var total := 0.0
	for lump in lumps:
		var at := Vector3(lump.x, lump.y, lump.z)
		var along := way.dot(at)
		var under := lump.w * lump.w - at.length_squared() + along * along
		if under > 0.0:
			total += exp((along + sqrt(under)) / SOFT)
	return SOFT * log(maxf(total, 1.0001))


## A ball's triangles: an icosahedron with each side cut in four, this many times.
static func _ball(times: int) -> Array:
	var g := (1.0 + sqrt(5.0)) / 2.0
	var p: Array[Vector3] = []
	for v: Vector3 in [Vector3(-1, g, 0), Vector3(1, g, 0), Vector3(-1, -g, 0), Vector3(1, -g, 0), Vector3(0, -1, g), Vector3(0, 1, g),
			Vector3(0, -1, -g), Vector3(0, 1, -g), Vector3(g, 0, -1), Vector3(g, 0, 1), Vector3(-g, 0, -1), Vector3(-g, 0, 1)]:
		p.append(v.normalized())
	var out := []
	for f: Array in [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
			[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]:
		# Godot's front faces go clockwise
		out.append([p[f[0]], p[f[2]], p[f[1]]])
	for again in times:
		var finer := []
		for c: Array in out:
			var ab: Vector3 = (c[0] + c[1]).normalized()
			var bc: Vector3 = (c[1] + c[2]).normalized()
			var ca: Vector3 = (c[2] + c[0]).normalized()
			finer.append_array([[c[0], ab, ca], [c[1], bc, ab], [c[2], ca, bc], [ab, bc, ca]])
		out = finer
	return out


## One puff at `at` (its bottom, in world space), drifting `drift` (units a second, slowing as it ages), `size`
## across at its fullest. `tint` is its colour (none: `colour`), `up` the way the ground faces, and `carried` a
## velocity it keeps most of, like a racer's. `first` can use the ones that are `kept`. `ago` is how long ago it was
## let go, `lasts` is used instead of `life`, and `trail` is for the material's shader.
func puff(at: Vector3, drift: Vector3, size: float, tint := Color(0, 0, 0, 0), up := Vector3.UP,
		carried := Vector3.ZERO, first := false, ago := 0.0, lasts := 0.0, trail := 0) -> void:
	if _dies.is_empty() or (not first and _others >= blobs - kept):
		return
	var k := _low
	while k < blobs and _dies[k] > 0.0:
		k += 1
	_low = k + 1
	if k >= blobs:
		# all in use: the oldest goes
		k = 0
		for other in blobs:
			if _born[other] < _born[k]:
				k = other
		_low = blobs
		_others -= int(_first[k] == 0)
	lasts = (lasts if lasts > 0.0 else life)
	_born[k] = _clock - ago
	_dies[k] = _born[k] + lasts
	_first[k] = int(first)
	_trail[k] = trail
	_others += int(not first)
	_top = maxi(_top, k + 1)
	_write(k, at, drift, carried, up, _born[k], size * randf_range(0.8, 1.2), colour if tint.a == 0.0 else tint, lasts, trail)


## A ring of `count` puffs on the ground round `at`, spreading outward at `speed` and lifting by `lift`: a foot
## coming down (3 to 5 small ones), a jump or a landing (6 to 9 bigger ones). `spread` is how far out they start.
func ring(at: Vector3, count: int, speed: float, size: float, lift := 0.25, spread := 0.0,
		tint := Color(0, 0, 0, 0), up := Vector3.UP, carried := Vector3.ZERO, first := false) -> void:
	var side := up.cross(Vector3.BACK if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var ahead := side.cross(up)
	for k in count:
		var a := TAU * k / count + randf() * 0.5
		var out := side * cos(a) + ahead * sin(a)
		puff(at + out * (spread if spread > 0.0 else size * 0.6), out * speed * randf_range(0.7, 1.1) + up * lift * speed,
				size, tint, up, carried, first)


## Shows one puff for this frame only: call it every frame, for one that's moved by the game.
func hold(at: Vector3, size: float, tint := Color(0, 0, 0, 0)) -> void:
	if _held >= HELD or _draws.is_empty():
		return
	# these come straight after the last one in use
	_held_at[_held] = at
	_held_size[_held] = size
	_held_colour[_held] = colour if tint.a == 0.0 else tint
	_held += 1


## Uses this many of the `most` that were made. It takes every puff away.
func limit(total: int, first_only: int) -> void:
	blobs = clampi(total, 1, most)
	kept = clampi(first_only, 0, blobs)
	clear()


## Takes them all away. `trail` above 0: only the ones on that trail.
func clear(trail := 0) -> void:
	for k in _top:
		if _dies[k] > 0.0 and (trail == 0 or _trail[k] == trail):
			_free(k)
	if trail == 0:
		_held = 0
		_clock = 1.0		# so the numbers stay small, and exact


## How many there are now.
func live() -> int:
	var total := 0
	for k in _top:
		total += int(_dies[k] > 0.0)
	return total


## How many triangles each lump has.
func triangles() -> PackedInt32Array:
	var out := PackedInt32Array()
	for draw in _draws:
		out.append(draw.multimesh.mesh.surface_get_array_index_len(0) / 3)
	return out


func _process(delta: float) -> void:
	_clock += delta
	for k in _top:
		if _dies[k] > 0.0 and _dies[k] <= _clock:
			_free(k)
	while _top > 0 and _dies[_top - 1] <= 0.0:
		_top -= 1
	# the held ones go after them, and are cleared the frame after
	for k in _held:
		_write(_top + k, _held_at[k], Vector3.ZERO, Vector3.ZERO, Vector3.UP, _clock, _held_size[k], _held_colour[k], -1.0, 0)
	var last := _top + _held
	if last > 0 and material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter(&"now", _clock)
	for c in CLUSTERS:
		var count := (last - c + CLUSTERS - 1) / CLUSTERS
		_draws[c].visible = count > 0
		if count <= 0:
			continue
		if _dirty[c]:
			_draws[c].multimesh.buffer = _buffers[c]
			_dirty[c] = false
		_draws[c].multimesh.visible_instance_count = count
	# a new puff may take a held one's place, and writes over it; any other is left beyond the end
	_held = 0


func _free(k: int) -> void:
	_dies[k] = 0.0
	_born[k] = 0.0
	_others -= int(_first[k] == 0)
	_low = mini(_low, k)
	_buffers[k % CLUSTERS][k / CLUSTERS * STRIDE + 15] = 0.0		# its size
	_dirty[k % CLUSTERS] = true


func _write(k: int, at: Vector3, drift: Vector3, carried: Vector3, up: Vector3, born: float, size: float, tint: Color,
		lasts: float, trail: int) -> void:
	var b := _buffers[k % CLUSTERS]
	var i := k / CLUSTERS * STRIDE
	if i + STRIDE > b.size():
		return
	b[i] = drift.x
	b[i + 1] = carried.x
	b[i + 2] = up.x
	b[i + 3] = at.x
	b[i + 4] = drift.y
	b[i + 5] = carried.y
	b[i + 6] = up.z
	b[i + 7] = at.y
	b[i + 8] = drift.z
	b[i + 9] = carried.z
	b[i + 10] = born if up.y >= 0.0 else -born
	b[i + 11] = at.z
	b[i + 12] = tint.r
	b[i + 13] = tint.g
	b[i + 14] = tint.b
	b[i + 15] = size
	b[i + 16] = lasts
	b[i + 17] = randf() * TAU if lasts > 0.0 else k * 2.1
	b[i + 18] = carry_drag
	b[i + 19] = trail
	_buffers[k % CLUSTERS] = b
	_dirty[k % CLUSTERS] = true

