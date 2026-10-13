extends Node3D
## Scatters icebergs across the sea around the island.
##
## Bergs near the island get collision, so you can crash into them or ride a track off the edge
## and land on one; bergs further out are visuals only. That split is the whole point — the
## expensive ones are only where you can actually reach them.
##
## Placement rejects anything overlapping the island footprint, so bergs never grow up through
## the ice shelf or the course.

@export_group("Field")
@export var count: int = 26: set = _set_count
## Bergs are scattered between these distances from field_center, in world units.
@export var inner_radius: float = 190.0
@export var outer_radius: float = 1100.0
## Centre of the scatter ring. Defaults to the middle of the island.
@export var field_center: Vector3 = Vector3(0.0, 0.0, 102.5)
## Sea level. Bergs are positioned so their waterline ring sits here.
@export var water_level: float = -2.0
@export var random_seed: int = 7311: set = _set_seed

@export_group("Island exclusion")
## Keep-out rectangle in world XZ — must cover the island so bergs never spawn on the course.
@export var island_center: Vector2 = Vector2(0.0, 102.5)
@export var island_half: Vector2 = Vector2(80.0, 142.5)
## Extra clearance beyond the island edge.
@export var island_margin: float = 35.0

@export_group("Size")
@export var radius_min: float = 6.0
@export var radius_max: float = 26.0
## Height above the waterline, as a fraction of the berg's radius.
@export var height_ratio: float = 0.8
@export var depth_ratio: float = 0.5

@export_group("Collision")
## Bergs closer than this to field_center get collision; the rest are scenery.
@export var solid_within: float = 420.0

@export_group("Materials")
@export var ice_material: Material
@export var snow_material: Material
@export var iceberg_script: Script

func _set_count(v: int) -> void:
	count = maxi(0, v)
	if is_node_ready():
		rebuild()

func _set_seed(v: int) -> void:
	random_seed = v
	if is_node_ready():
		rebuild()

func _ready() -> void:
	rebuild()

func rebuild() -> void:
	for c in get_children():
		c.queue_free()
	if iceberg_script == null:
		push_warning("IcebergField: no iceberg_script assigned, nothing to spawn.")
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed

	var placed: int = 0
	var attempts: int = 0
	# Rejection sampling. The ring is far larger than the keep-out box, so this converges in a
	# couple of tries per berg; the attempt cap is only there so a misconfigured exclusion can
	# never hang the game.
	while placed < count and attempts < count * 40:
		attempts += 1
		var ang: float = rng.randf() * TAU
		# sqrt keeps the scatter even by area instead of bunching near the inner edge.
		var t: float = sqrt(rng.randf())
		var dist: float = lerpf(inner_radius, outer_radius, t)
		var pos := field_center + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
		if _inside_island(Vector2(pos.x, pos.z)):
			continue

		var r: float = rng.randf_range(radius_min, radius_max)
		var berg := Node3D.new()
		berg.set_script(iceberg_script)
		berg.name = "Iceberg%d" % placed
		berg.set(&"sides", rng.randi_range(5, 9))
		berg.set(&"radius", r)
		berg.set(&"radius_jitter", rng.randf_range(0.25, 0.5))
		berg.set(&"height", r * height_ratio * rng.randf_range(0.7, 1.3))
		berg.set(&"height_jitter", rng.randf_range(0.3, 0.6))
		berg.set(&"depth", r * depth_ratio)
		berg.set(&"taper", rng.randf_range(0.35, 0.7))
		berg.set(&"random_seed", rng.randi())
		berg.set(&"solid", field_center.distance_to(pos) <= solid_within)
		berg.set(&"ice_material", ice_material)
		berg.set(&"snow_material", snow_material)
		berg.position = Vector3(pos.x, water_level, pos.z)
		berg.rotation.y = rng.randf() * TAU
		add_child(berg)
		placed += 1

func _inside_island(p: Vector2) -> bool:
	var d: Vector2 = (p - island_center).abs() - (island_half + Vector2.ONE * island_margin)
	# 2D box SDF: negative means inside the keep-out rectangle.
	return (Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length() + minf(maxf(d.x, d.y), 0.0)) < 0.0
