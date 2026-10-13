extends RigidBody3D
## A rollable snowball. It's a plain rigid body, so the penguin shoves it around and it rolls
## down the tracks on its own. Rolling over SNOW packs on more snow and it grows without
## limit; on ice it just rolls. Mass scales with volume, so a ball you've rolled around the
## plaza gets genuinely hard to shift — but gravity doesn't care how heavy it is, so you can
## still send a monster down a track. Hit a wall fast enough and it shatters.

@export_group("Growth")
@export var start_radius: float = 0.5
## Radius gained per meter rolled over snow. There is no size cap — growth self-limits
## because a heavier ball is harder to push, and the ice tracks don't pack on any snow.
@export var grow_per_meter: float = 0.02
## Mass at radius 1. Actual mass is base_mass * radius^mass_exponent.
@export var base_mass: float = 0.5
## 3.0 is true volume scaling. Dial toward ~2.2 if Jolt starts jittering under extreme
## penguin-to-ball mass ratios.
@export var mass_exponent: float = 3.0
## Below this speed the ball isn't really rolling, so it doesn't pick anything up.
@export var min_roll_speed: float = 0.15
## Surfaces in this group pack on more snow. Everything else (ice) just gets rolled over.
@export var snow_group: StringName = &"snow"
## Minimum radius change before the collision shape is rebuilt. Reshaping a rigid body every
## frame is wasteful and jitters the contact solver.
@export var shape_step: float = 0.03
## Extra rebuild hysteresis proportional to current radius, so a huge ball doesn't rebuild
## its shape every 3cm — this keeps the rebuild RATE roughly constant at any size.
@export_range(0.0, 0.25) var shape_step_ratio: float = 0.04

@export_group("Burst")
## Closing speed into a wall that shatters the ball.
@export var burst_speed: float = 9.0
## A contact only counts as a wall if its normal is this flat or flatter. The track troughs
## are gentler than they look — measured at the rim they are n.y 0.71 (straight), 0.57
## (slalom), 0.34 (plunge) — so 0.5 would only ever fire on the plunge track. Floors and
## trough bottoms sit at n.y = 1.0, and a ball rolling along a surface has almost no closing
## speed along its normal, so the speed gate does the rest of the work.
@export_range(0.0, 1.0) var wall_normal_max: float = 0.75
## Balls smaller than this just puff out instead of shattering. This, not a generation
## counter, is what terminates the chain: each shard is a fixed fraction of its parent, so
## the sequence hits this floor after a few bursts by construction.
@export var shatter_min_radius: float = 0.45
@export var shatter_min_pieces: int = 2
@export var shatter_max_pieces: int = 3
## Fraction of the parent's VOLUME that survives, split between the shards.
@export_range(0.1, 1.0) var shatter_volume_keep: float = 0.7
## How much of the bounced parent velocity each shard inherits.
@export var shatter_speed: float = 0.45
## Sideways fan on the shards, in degrees off the bounce direction.
@export var shatter_spread_deg: float = 35.0
## Seconds after spawning during which a ball cannot burst. Without this, a shard thrown
## along a wall bursts on its first frame and you get a chain reaction.
@export var burst_grace: float = 0.35
## Particle puff spawned on burst.
@export var burst_fx: PackedScene
## Scene used for shards. Left empty it reuses this ball's own scene — which cannot be wired
## in the Inspector, because a scene may not reference itself as a resource.
@export var shard_scene: PackedScene

@onready var mesh: MeshInstance3D = $Mesh
@onready var shape_node: CollisionShape3D = $Shape
@onready var ground_cast: RayCast3D = $GroundCast

var radius: float = 0.5

static var _own_scene: PackedScene = null

## Replicated host -> clients. Clients freeze the body and display these.
var net_position: Vector3 = Vector3.ZERO
var net_radius: float = 0.5
var _net_remote: bool = false

var _shape_radius: float = 0.0
var _bursting: bool = false
var _grace: float = 0.0
## Recent pre-impact velocities. Jolt records contacts DURING the simulation step, so by the
## time _integrate_forces sees them the velocity has already absorbed the collision response
## and reads near zero — exactly the case we need to catch. Keeping a few frames of history
## and taking the maximum recovers the real approach speed.
var _vel_ring: PackedVector3Array = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var _ring_i: int = 0

func _ready() -> void:
	add_to_group("snowball")
	# Contacts are only populated when the body is asked to report them. max_contacts_reported
	# is the flag the physics backends actually check; contact_monitor drives the scene-side
	# signal bookkeeping. Set both so this works on either backend.
	contact_monitor = true
	max_contacts_reported = 6
	# Own our shape outright — otherwise every snowball instance shares one SphereShape3D
	# resource and growing any of them resizes all of them.
	shape_node.shape = shape_node.shape.duplicate()
	radius = start_radius
	_shape_radius = 0.0
	_grace = burst_grace
	_commit_size(0.0)

func _physics_process(delta: float) -> void:
	# The host owns every snowball; clients only display them.
	var remote: bool = multiplayer.has_multiplayer_peer() and not multiplayer.is_server()
	if remote != _net_remote:
		_net_remote = remote
		freeze = remote
	if _net_remote:
		global_position = global_position.lerp(net_position, clampf(delta * 18.0, 0.0, 1.0))
		if not is_equal_approx(net_radius, radius):
			radius = net_radius
			_commit_size(0.0)
		return

	# Runs before the physics step, so this is the pre-impact velocity.
	_vel_ring[_ring_i] = linear_velocity
	_ring_i = (_ring_i + 1) % _vel_ring.size()
	_grace = maxf(0.0, _grace - delta)

	net_position = global_position
	net_radius = radius
	var speed: float = linear_velocity.length()
	if speed < min_roll_speed or not _on_snow():
		return
	_grow(grow_per_meter * speed * delta)
	net_position = global_position
	net_radius = radius

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _bursting or _grace > 0.0:
		return
	# Only the host bursts; the shards and puff it spawns replicate out from there.
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	for i in state.get_contact_count():
		var n: Vector3 = state.get_contact_local_normal(i)
		# Written sign-independently (abs on both tests), because the reported normal's
		# direction differs between physics backends.
		if absf(n.y) >= wall_normal_max:
			continue
		if _closing_speed(n) >= burst_speed:
			_burst(n)
			return

## Fastest we were moving along `axis` over the last few physics frames.
func _closing_speed(axis: Vector3) -> float:
	var best: float = 0.0
	for v in _vel_ring:
		best = maxf(best, absf(v.dot(axis)))
	return best

# --- Growth -------------------------------------------------------------------

func _on_snow() -> bool:
	if not ground_cast.is_colliding():
		return false
	var n := ground_cast.get_collider() as Node
	while n != null:
		if n.is_in_group(snow_group):
			return true
		n = n.get_parent()
	return false

func _grow(dr: float) -> void:
	if dr <= 0.0:
		return
	radius += dr
	mesh.scale = Vector3.ONE * radius
	var step: float = radius - _shape_radius
	if step >= maxf(shape_step, radius * shape_step_ratio):
		_commit_size(step)

## Push the current radius into the physics shape, mass and ground ray. The lift matches the
## radius gained since the last commit: the ball grows about its centre, so without it the
## new lower hemisphere would be buried in the ground and get kicked out by the solver.
func _commit_size(lift: float) -> void:
	_shape_radius = radius
	mesh.scale = Vector3.ONE * radius
	(shape_node.shape as SphereShape3D).radius = radius
	mass = maxf(0.01, base_mass * pow(radius, mass_exponent))
	ground_cast.target_position = Vector3(0.0, -(radius + 0.3), 0.0)
	if lift > 0.0:
		global_position.y += lift

# --- Bursting -----------------------------------------------------------------

func _burst(normal: Vector3) -> void:
	_bursting = true
	# Nothing may touch the scene tree from inside _integrate_forces — adding or removing
	# nodes mid-step corrupts the physics state. Defer the spawn; node deletion is flushed
	# after the deferred-call queue, so the callback still runs with a valid self.
	_spawn_debris.call_deferred(global_position, radius, linear_velocity, normal.normalized())
	queue_free()

func _spawn_debris(pos: Vector3, r: float, vel: Vector3, normal: Vector3) -> void:
	# Debris goes to the node the MultiplayerSpawner watches, so clients receive it too.
	var parent: Node = get_tree().get_first_node_in_group(&"debris_root")
	if parent == null:
		parent = get_parent()
	if parent == null:
		return

	if burst_fx != null:
		var fx := burst_fx.instantiate() as Node3D
		if fx != null:
			# Local position can be set before entering the tree; global_position cannot.
			fx.position = pos
			if fx.has_method(&"configure"):
				fx.call(&"configure", r)
			parent.add_child(fx)

	if r < shatter_min_radius:
		return
	var scene: PackedScene = _shard_scene()
	if scene == null:
		return

	var count: int = randi_range(shatter_min_pieces, shatter_max_pieces)
	# Split a fixed fraction of the parent's volume between the shards, so mass is roughly
	# conserved instead of multiplying with every burst.
	var child_r: float = r * pow(shatter_volume_keep / float(count), 1.0 / 3.0)
	# bounce() is the physical reflection off the wall plane, and is sign-independent in the
	# normal — which matters since backends disagree on the reported normal's direction.
	var base_vel: Vector3 = vel.bounce(normal) * shatter_speed
	for i in count:
		var shard := scene.instantiate() as RigidBody3D
		if shard == null:
			continue
		# Must be set before add_child: _ready() reads start_radius.
		shard.set(&"start_radius", child_r)
		shard.set(&"burst_fx", burst_fx)
		shard.set(&"shard_scene", shard_scene)
		shard.position = pos + normal * (child_r * 1.2)
		var axis := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
		if axis.length() < 0.01:
			axis = Vector3.UP
		var fan: Vector3 = base_vel.rotated(axis.normalized(),
				deg_to_rad(randf_range(-shatter_spread_deg, shatter_spread_deg)))
		shard.linear_velocity = fan + Vector3.UP * randf_range(1.5, 4.0)
		parent.add_child(shard)

## The scene to spawn shards from — an explicit override, else this ball's own scene.
## `scene_file_path` is set on any node instantiated from a scene, so this needs no hardcoded
## path and keeps working if the scene is renamed or moved.
func _shard_scene() -> PackedScene:
	if shard_scene != null:
		return shard_scene
	if _own_scene == null and not scene_file_path.is_empty():
		_own_scene = load(scene_file_path) as PackedScene
	return _own_scene
