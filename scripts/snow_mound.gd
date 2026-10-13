extends StaticBody3D
## A heaped mound of snow. Solid if you nudge it, but anything coming through fast enough —
## the penguin at speed, or a rolling snowball — smashes straight through and it explodes into
## a scatter of small snowballs you can then roll up again.
##
## The mound is static geometry with a detector volume inside it, rather than a rigid body:
## it should never drift, and the only interaction that matters is "was that fast enough".

@export_group("Smash")
## Speed a body needs to be doing to smash through. Below this the mound just blocks you.
@export var smash_speed: float = 11.0
## Only bodies in one of these groups can smash it. Anything else always bounces off.
@export var smash_groups: Array[StringName] = [&"penguin", &"snowball"]
## Snowballs left behind in the debris.
@export var shard_min_pieces: int = 3
@export var shard_max_pieces: int = 5
@export var shard_radius: float = 0.45
## Outward scatter speed of the debris.
@export var shard_scatter: float = 4.5
## Fraction of the smashing body's velocity the debris carries downrange.
@export_range(0.0, 1.0) var shard_inherit: float = 0.35
## Snowball scene for the debris.
@export var shard_scene: PackedScene
## Particle puff spawned on the smash.
@export var burst_fx: PackedScene
## Scales the puff. Roughly the mound's radius.
@export var burst_scale: float = 1.6

@onready var detector: Area3D = get_node_or_null(^"Detector")

var _smashed: bool = false

func _ready() -> void:
	add_to_group(&"snow_mound")
	if detector != null:
		detector.body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
	if _smashed or not _can_smash(body):
		return
	var vel: Vector3 = body.get(&"linear_velocity") if body.get(&"linear_velocity") != null else Vector3.ZERO
	if vel.length() < smash_speed:
		return
	# The host alone rules on a smash, so the debris is identical everywhere.
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	_smash(vel)

func _can_smash(body: Node3D) -> bool:
	for g in smash_groups:
		if body.is_in_group(g):
			return true
	return false

func _smash(hit_velocity: Vector3) -> void:
	_smashed = true
	# Spawning and freeing happen outside the physics step — the detector's body_entered fires
	# mid-step, and touching the tree there corrupts the physics state.
	_spawn_debris.call_deferred(global_position, hit_velocity)
	queue_free()

func _spawn_debris(pos: Vector3, hit_velocity: Vector3) -> void:
	# Debris goes to the node the MultiplayerSpawner watches, so clients receive it too.
	var parent: Node = get_tree().get_first_node_in_group(&"debris_root")
	if parent == null:
		parent = get_parent()
	if parent == null:
		return

	if burst_fx != null:
		var fx := burst_fx.instantiate() as Node3D
		if fx != null:
			fx.position = pos
			if fx.has_method(&"configure"):
				fx.call(&"configure", burst_scale)
			parent.add_child(fx)

	if shard_scene == null:
		return
	var carried: Vector3 = hit_velocity * shard_inherit
	var count: int = randi_range(shard_min_pieces, shard_max_pieces)
	for i in count:
		var ball := shard_scene.instantiate() as RigidBody3D
		if ball == null:
			continue
		# Must be set before add_child — the snowball reads start_radius in its _ready().
		ball.set(&"start_radius", shard_radius)
		# Fan the debris around a circle so it scatters instead of stacking on one spot.
		var a: float = TAU * float(i) / float(count) + randf_range(-0.3, 0.3)
		var out := Vector3(cos(a), 0.0, sin(a))
		ball.position = pos + out * (shard_radius * 2.0) + Vector3.UP * shard_radius
		ball.linear_velocity = carried + out * shard_scatter + Vector3.UP * randf_range(1.5, 3.5)
		parent.add_child(ball)
