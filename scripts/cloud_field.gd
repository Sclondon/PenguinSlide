extends MultiMeshInstance3D
## A drifting field of fluffy clouds, each one a cluster of spheres.
##
## The whole sky is a single MultiMesh — one draw call for every puff of every cloud — and the
## per-frame work is just rewriting instance transforms, which is trivial at this scale
## (20 clouds x 7 puffs is 140 instances, tens of microseconds).
##
## Clouds drift on the wind and WRAP inside a box rather than despawning at the edge, which
## keeps the density constant for free with no spawn bookkeeping. A cloud reshuffles its puffs
## when it wraps, so the same silhouette never comes back around.
##
## Everything under Shape, Motion, Reshape and Shading is read fresh every frame, so it can be
## tuned live while the game runs. Only the structural values rebuild the buffer.

# 12 floats of 3x4 transform + 4 floats of colour, per instance.
const STRIDE: int = 16

@export_group("Field")
@export var cloud_count: int = 20: set = _set_cloud_count
@export var puffs_per_cloud: int = 7: set = _set_puffs
## Centre of the wrap box, in world space. The course sits at y 0..49, z -40..245.
@export var field_center: Vector3 = Vector3(0.0, 95.0, 100.0)
## Size of the wrap box. Keep x/z wider than the fog distance so clouds never pop at the edge.
@export var field_size: Vector3 = Vector3(900.0, 26.0, 900.0)
@export var random_seed: int = 20260904: set = _set_seed
## Sphere used for each puff. Carries the cloud material.
@export var puff_mesh: Mesh: set = _set_puff_mesh

@export_group("Shape")
## Overall radius of a cloud; puffs are sized as fractions of this.
@export var cloud_radius: float = 14.0
@export_range(0.0, 1.0) var cloud_radius_variance: float = 0.45
## Per-axis squash of the puff cluster. Flat-ish in y is what reads as a cloud rather than a
## ball of spheres.
@export var puff_spread: Vector3 = Vector3(1.0, 0.35, 0.85)
## Puff size at the cluster's centre and at its rim. Big in the middle, small at the edges —
## that gradient is what gives the cluster a cumulus silhouette.
@export var puff_radius_center: float = 0.75
@export var puff_radius_edge: float = 0.38

@export_group("Motion")
## Wind, in units/sec. Clouds wrap inside the box, so any direction works.
@export var wind: Vector3 = Vector3(1.8, 0.0, 0.6)
@export_range(0.0, 1.0) var wind_variance: float = 0.35

@export_group("Reshape")
## Breathing rate of the puffs. Slow reads as weather; fast reads as jelly.
@export var reshape_speed: float = 0.25
## How far a puff wanders from its rest offset, as a fraction of cloud_radius.
@export_range(0.0, 1) var reshape_amount: float = 0.18
## Fractional radius pulse per puff.
@export_range(0.0, 1) var reshape_scale: float = 0.15

@export_group("Shading")
## Per-cloud brightness jitter, so a bank of clouds isn't uniformly bright.
@export_range(0.0, 0.3) var tint_variance: float = 0.06

var _rng := RandomNumberGenerator.new()
var _buf: PackedFloat32Array = PackedFloat32Array()
var _t: float = 0.0

# Per cloud.
var _cloud_pos: PackedVector3Array = PackedVector3Array()
var _cloud_vel: PackedVector3Array = PackedVector3Array()
var _cloud_scale: PackedFloat32Array = PackedFloat32Array()
var _cloud_tint: PackedFloat32Array = PackedFloat32Array()
# Per puff, indexed c * puffs_per_cloud + j.
var _puff_offset: PackedVector3Array = PackedVector3Array()
var _puff_radius: PackedFloat32Array = PackedFloat32Array()
var _puff_phase: PackedFloat32Array = PackedFloat32Array()
var _puff_axis: PackedVector3Array = PackedVector3Array()

func _set_cloud_count(v: int) -> void:
	cloud_count = maxi(1, v)
	_rebuild_if_ready()

func _set_puffs(v: int) -> void:
	puffs_per_cloud = maxi(1, v)
	_rebuild_if_ready()

func _set_seed(v: int) -> void:
	random_seed = v
	_rebuild_if_ready()

func _set_puff_mesh(v: Mesh) -> void:
	puff_mesh = v
	_rebuild_if_ready()

func _rebuild_if_ready() -> void:
	if is_node_ready():
		_rebuild()

func _ready() -> void:
	_rebuild()

func _rebuild() -> void:
	var total: int = cloud_count * puffs_per_cloud
	_rng.seed = random_seed

	var mm := MultiMesh.new()
	# Format flags must all be set BEFORE instance_count: setting the count allocates the
	# buffer, and changing a format afterwards is an error.
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = puff_mesh if puff_mesh != null else _default_puff_mesh()
	mm.instance_count = total
	multimesh = mm

	_buf.resize(total * STRIDE)
	_cloud_pos.resize(cloud_count)
	_cloud_vel.resize(cloud_count)
	_cloud_scale.resize(cloud_count)
	_cloud_tint.resize(cloud_count)
	_puff_offset.resize(total)
	_puff_radius.resize(total)
	_puff_phase.resize(total)
	_puff_axis.resize(total)

	var lo: Vector3 = field_center - field_size * 0.5
	for c in cloud_count:
		_cloud_pos[c] = Vector3(
			lo.x + _rng.randf() * field_size.x,
			lo.y + _rng.randf() * field_size.y,
			lo.z + _rng.randf() * field_size.z)
		_reseed_cloud(c)
	_write_buffer()

func _default_puff_mesh() -> Mesh:
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	s.radial_segments = 12
	s.rings = 6
	return s

## Give a cloud a fresh drift, size, tint and puff layout — but not a new position.
func _reseed_cloud(c: int) -> void:
	_cloud_vel[c] = wind * (1.0 + _rng.randf_range(-wind_variance, wind_variance))
	_cloud_scale[c] = cloud_radius * (1.0 + _rng.randf_range(-cloud_radius_variance, cloud_radius_variance))
	_cloud_tint[c] = 1.0 + _rng.randf_range(-tint_variance, tint_variance)
	for j in puffs_per_cloud:
		var i: int = c * puffs_per_cloud + j
		# Squashed ellipsoid. pow(randf(), 0.65) biases puffs outward so the cluster fills out
		# rather than piling everything at the centre.
		var dir := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-0.30, 0.55),
			_rng.randf_range(-1.0, 1.0))
		if dir.length() < 0.01:
			dir = Vector3.UP
		dir = dir.normalized()
		var d: float = pow(_rng.randf(), 0.65)
		_puff_offset[i] = Vector3(dir.x * puff_spread.x, dir.y * puff_spread.y, dir.z * puff_spread.z) * d
		_puff_radius[i] = lerpf(puff_radius_center, puff_radius_edge, d)
		_puff_phase[i] = _rng.randf() * TAU
		var ax := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-0.5, 1.0),
			_rng.randf_range(-1.0, 1.0))
		_puff_axis[i] = ax.normalized() if ax.length() > 0.01 else Vector3.UP

func _process(delta: float) -> void:
	_t += delta
	var lo: Vector3 = field_center - field_size * 0.5
	for c in cloud_count:
		var p: Vector3 = _cloud_pos[c] + _cloud_vel[c] * delta
		# Wrap inside the box. fposmod handles negative drift correctly, unlike fmod.
		var wrapped := Vector3(
			lo.x + fposmod(p.x - lo.x, field_size.x),
			lo.y + fposmod(p.y - lo.y, field_size.y),
			lo.z + fposmod(p.z - lo.z, field_size.z))
		if not wrapped.is_equal_approx(p):
			_cloud_pos[c] = wrapped
			# Reshuffling on wrap is what makes wrap-around beat respawning at the edge: you
			# never see the same cloud come back around the other side.
			_reseed_cloud(c)
		else:
			_cloud_pos[c] = wrapped
	_write_buffer()

func _write_buffer() -> void:
	if _buf.is_empty():
		return
	for c in cloud_count:
		var centre: Vector3 = _cloud_pos[c]
		var cr: float = _cloud_scale[c]
		var tint: float = _cloud_tint[c]
		for j in puffs_per_cloud:
			var i: int = c * puffs_per_cloud + j
			# Two sines at an irrational-ish ratio, so the breathing never visibly loops.
			var ph: float = _puff_phase[i]
			var wob: float = sin(_t * reshape_speed + ph) * 0.6 \
					+ sin(_t * reshape_speed * 0.61 + ph * 1.7) * 0.4
			var pos: Vector3 = centre + (_puff_offset[i] + _puff_axis[i] * wob * reshape_amount) * cr
			var r: float = _puff_radius[i] * cr * (1.0 + wob * reshape_scale)

			# Puffs are spheres, so they never need rotating — the transform is just a uniform
			# scale plus a translation, stored as a 3x4 matrix in ROW order.
			var o: int = i * STRIDE
			_buf[o + 0] = r
			_buf[o + 1] = 0.0
			_buf[o + 2] = 0.0
			_buf[o + 3] = pos.x
			_buf[o + 4] = 0.0
			_buf[o + 5] = r
			_buf[o + 6] = 0.0
			_buf[o + 7] = pos.y
			_buf[o + 8] = 0.0
			_buf[o + 9] = 0.0
			_buf[o + 10] = r
			_buf[o + 11] = pos.z
			_buf[o + 12] = tint
			_buf[o + 13] = tint
			_buf[o + 14] = tint
			_buf[o + 15] = 1.0
	# One assignment for the whole field beats a set_instance_transform() call per puff.
	multimesh.buffer = _buf
