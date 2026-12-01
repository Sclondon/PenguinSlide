extends Node3D
## The soap bubble round a race item (models/items/bubble.gdshader does the drawing).
## It never touches the item: put that beside or under this node, at its middle.
##
##   jiggle(1.0)            a strong wobble that dies away
##   pop(direction)         plays the pop, 0.25 s; direction is in world space, from the middle
##                          of the bubble towards what hit it (its droplets last 0.2 s longer)
##   reset()                whole and still again, ready to be used once more
##   set_spot = true        the second ring
##
## Every bubble shares the scene's one material; what differs is kept in instance uniforms.
## It only runs _process while it jiggles or pops.

const ITEMS := "res://models/items/items.glb"

@export var set_spot := false:
	set(value):
		set_spot = value
		_send(&"set_spot", 1.0 if value else 0.0)
@export var pop_time := 0.25
## How fast a jiggle dies away: at 3 it is down to a third in 0.37 s.
@export var jiggle_fade := 3.0

static var _mesh: Mesh

var _kick := 0.0
var _jiggle := 0.0
var _pop := -1.0		# below 0: not popping

@onready var _film: MeshInstance3D = $Film
@onready var _drops: CPUParticles3D = $Drops


func _ready() -> void:
	if _mesh == null:
		var items: Node = (load(ITEMS) as PackedScene).instantiate()
		_mesh = (items.find_child("bubble", true, false) as MeshInstance3D).mesh
		items.free()
	_film.mesh = _mesh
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
