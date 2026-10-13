extends Area3D
## A fish pickup. Spins and bobs in place until the penguin touches it, then pops
## and removes itself. Membership in the "collectible" group is the only bookkeeping:
## the HUD counts what's left in the group, so dropping more of these into a scene
## needs no wiring at all.

@export_group("Idle motion")
## Spin rate of the fish (radians/sec).
@export var spin_speed: float = 2.0
## How far the fish bobs above and below its placed height (meters).
@export var bob_height: float = 0.25
@export var bob_speed: float = 2.0

@export_group("Pickup")
## How long the collect flourish lasts before the fish disappears.
@export var pop_time: float = 0.28
## How far the fish rises as it pops.
@export var pop_rise: float = 1.4

@onready var visual: Node3D = $Visual

var _base_y: float = 0.0
var _t: float = 0.0
var _taken: bool = false

func _ready() -> void:
	add_to_group("collectible")
	_base_y = position.y
	# Desync the bob so a row of fish along a track doesn't pulse in lockstep.
	_t = randf() * TAU
	body_entered.connect(_on_body_entered)

func _process(delta: float) -> void:
	if _taken:
		return
	_t += delta
	visual.rotate_y(spin_speed * delta)
	position.y = _base_y + sin(_t * bob_speed) * bob_height

func _on_body_entered(body: Node3D) -> void:
	if _taken or not body.is_in_group("penguin"):
		return
	# In a session the host alone decides pickups, then tells everyone — otherwise each machine
	# would collect independently and the counts would drift apart.
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	_collect.rpc()

@rpc("authority", "call_local", "reliable")
func _collect() -> void:
	if _taken:
		return
	_taken = true
	# Leave the group immediately so the HUD's count updates on this frame, and stop
	# monitoring so a fast penguin can't trigger the pickup twice.
	remove_from_group("collectible")
	set_deferred("monitoring", false)

	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(visual, "scale", Vector3.ONE * 1.9, pop_time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "position:y", position.y + pop_rise, pop_time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.chain().tween_property(visual, "scale", Vector3.ZERO, 0.14) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(queue_free)
