extends Node3D
## The soap bubble round a race item (models/items/bubble.gdshader does the drawing).
## It never touches the item: put that beside or under this node, at its middle.
##
##   jiggle(1.0)            a burst on top of the wobble it always has, that dies away
##   pop(direction)         plays the pop, 0.25 s; direction is in world space, from the middle
##                          of the bubble towards what hit it (its droplets last 0.2 s longer)
##   reset()                whole and still again, ready to be used once more
##   set_spot = true        a band round the bubble
##   set_light(...)         the sun, sky, horizon and ground every bubble mirrors: one call for a
##                          whole course, on any bubble or on this script, before or after
##                          the bubbles are made. Left out, they mirror the sunset course.
##   set_ground(point, up)  puts a soft shadow on the ground there (world space). Left out: none.
##
## One draw each: the mesh holds a shadow disc, the sphere inside out (its far wall) and the
## sphere (its near wall), in the order they must be drawn.
## Every bubble shares the scene's one material; what differs is kept in instance uniforms.
## It only runs _process while it jiggles or pops: the wobble it always has is all in the shader.
## The shared material's wobble_amount, wobble_speed, wobble_variety and jiggle_strength (0 to 4,
## 1 as designed) turn it up and down for every bubble.

const ITEMS := "res://models/items/items.glb"

@export var set_spot := false:
	set(value):
		set_spot = value
		_send(&"set_spot", 1.0 if value else 0.0)
@export var pop_time := 0.25
## How fast a jiggle dies away: at 3 it is down to a third in 0.37 s.
@export var jiggle_fade := 3.0

static var _mesh: Mesh
static var _material: ShaderMaterial		# the one every bubble shares
static var _light := {}

## How far past the mesh the film can go (metres), so it isn't cut off at the screen's edge.
const ROOM := 1.2

var _kick := 0.0
var _jiggle := 0.0
var _pop := -1.0		# below 0: not popping

@onready var _film: MeshInstance3D = $Film
@onready var _drops: CPUParticles3D = $Drops


func _ready() -> void:
	if _mesh == null:
		var items: Node = (load(ITEMS) as PackedScene).instantiate()
		_mesh = _both_walls((items.find_child("bubble", true, false) as MeshInstance3D).mesh)
		items.free()
	_film.mesh = _mesh
	_film.extra_cull_margin = ROOM
	if _material != _film.material_override:
		_material = _film.material_override
		_show_light()
	_drops.finished.connect(_drops.hide)		# or they keep costing a draw
	_send(&"seed", randf() * 40.0)
	_send(&"set_spot", 1.0 if set_spot else 0.0)
	reset()


func jiggle(strength := 1.0) -> void:
	if _pop >= 0.0:
		return
	_kick = maxf(_kick, clampf(strength, 0.0, 1.0))
	set_process(true)


func pop(direction := Vector3.UP) -> void:
	if _pop >= 0.0:
		return
	var to_hit := (_film.global_basis.inverse() * direction).normalized()
	if to_hit == Vector3.ZERO:
		to_hit = Vector3.UP
	_send(&"pop_dir", to_hit)
	_pop = 0.0
	_drops.show()
	_drops.restart()
	set_process(true)


## What every bubble mirrors. sun_direction points towards the sun (or the moon).
static func set_light(sun_direction: Vector3, sun_colour: Color, sky: Color, horizon: Color, ground: Color) -> void:
	# the film has no light of its own: it dims with what is round it, but never out of sight
	var bright := maxf(maxf(sky.get_luminance(), horizon.get_luminance()), ground.get_luminance())
	_light = {
		&"sun_dir": sun_direction.normalized(), &"sun_colour": sun_colour, &"sky_colour": sky,
		&"horizon_colour": horizon, &"ground_colour": ground,
		&"film_light": clampf(0.80 + bright * 0.40, 0.80, 1.0),
	}
	_show_light()


static func _show_light() -> void:
	if _material != null:
		for setting: StringName in _light:
			_material.set_shader_parameter(setting, _light[setting])


## Where the ground under the bubble is, so its shadow can lie on it. Call it once the bubble
## is in place, and again if it moves.
func set_ground(point: Vector3, up := Vector3.UP) -> void:
	var turn := _film.global_basis.orthonormalized().inverse()
	var at := turn * (point - _film.global_position)
	_send(&"ground_at", at)
	_send(&"ground_up", (turn * up).normalized())
	_film.extra_cull_margin = maxf(ROOM, at.length() + 1.0)


func reset() -> void:
	_kick = 0.0
	_jiggle = 0.0
	_pop = -1.0
	_send(&"jiggle", 0.0)
	_send(&"pop", 0.0)
	_film.show()
	_drops.emitting = false
	_drops.hide()
	set_process(false)


func _process(delta: float) -> void:
	_kick *= exp(-delta * jiggle_fade)
	if _kick < 0.01:
		_kick = 0.0
	_jiggle = move_toward(_jiggle, _kick, delta * 12.0)		# no jump at the start
	_send(&"jiggle", _jiggle)
	if _pop >= 0.0:
		_pop = minf(1.0, _pop + delta / pop_time)
		_send(&"pop", _pop)
		if _pop >= 1.0:
			_film.hide()
			set_process(false)
	elif _jiggle == 0.0 and _kick == 0.0:
		set_process(false)


func _send(setting: StringName, value: Variant) -> void:
	if _film != null:
		_film.set_instance_shader_parameter(setting, value)


static func _both_walls(sphere: Mesh) -> ArrayMesh:
	var from := sphere.surface_get_arrays(0)
	var points: PackedVector3Array = from[Mesh.ARRAY_VERTEX]
	var corners: PackedInt32Array = from[Mesh.ARRAY_INDEX]
	var all := PackedVector3Array()
	var part := PackedVector2Array()
	var order := PackedInt32Array()
	# the disc, 1 across its radius, facing up
	all.append(Vector3.ZERO)
	for k in 16:
		all.append(Vector3(cos(TAU * k / 16.0), 0.0, sin(TAU * k / 16.0)))
	for k in 16:
		order.append_array([0, 1 + k, 1 + (k + 1) % 16])
	for k in 17:
		part.append(Vector2(2.0, 0.0))
	for wall in 2:
		var first := all.size()
		all.append_array(points)
		for k in points.size():
			part.append(Vector2(wall, 0.0))
		for k in range(0, corners.size(), 3):
			order.append(first + corners[k])
			order.append(first + corners[k + (2 if wall == 0 else 1)])		# turned over
			order.append(first + corners[k + (1 if wall == 0 else 2)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = all
	arrays[Mesh.ARRAY_TEX_UV] = part
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
