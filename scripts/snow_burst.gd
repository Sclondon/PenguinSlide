extends CPUParticles3D
## One-shot puff of snow, thrown when a snowball bursts. Sizes itself to whatever spawned it
## and frees itself once the last particle dies, so callers can fire and forget.

## Particle count at radius 1; scales with the burst radius.
@export var base_amount: int = 60
## Throw speed at radius 1; scales with the burst radius.
@export var base_speed: float = 6.0

func _ready() -> void:
	# `finished` fires once emission has stopped AND every particle has expired. The guard is
	# cheap insurance: if this build doesn't carry the signal on CPUParticles3D, fall back to
	# a timer rather than leaking a node into the scene forever.
	if has_signal(&"finished"):
		finished.connect(queue_free)
	else:
		get_tree().create_timer(lifetime * 2.0 + 0.5).timeout.connect(queue_free)

## Scale the burst to the ball that made it. Call before adding to the tree — setting
## `amount` restarts the system, which is harmless there and disruptive later.
func configure(r: float) -> void:
	var s: float = clampf(r, 0.2, 8.0)
	amount = int(base_amount * clampf(s, 0.5, 4.0))
	initial_velocity_min = base_speed * 0.4 * s
	initial_velocity_max = base_speed * 1.4 * s
	scale_amount_min = 0.12 * s
	scale_amount_max = 0.45 * s
