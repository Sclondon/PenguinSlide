@tool
extends Area3D
## One trigger volume on a race route: the start, a checkpoint, or the goal. All three behave
## the same way — detect a racer passing through and tell the RaceManager — so they share one
## script and one scene. Drop it in, set `kind` (and `index` for checkpoints), size the box.

enum Kind { START, CHECKPOINT, GOAL }

## What this volume does when a racer passes through it.
@export var kind: Kind = Kind.CHECKPOINT: set = _set_kind
## Order along the route, for checkpoints. Must be passed in ascending order; the numbers only
## need to sort correctly, so gaps are fine.
@export var index: int = 0
## Show the translucent marker box. Turn off once a course is dressed with real geometry.
@export var show_marker: bool = true: set = _set_show_marker

## Emitted when a racer passes through. The RaceManager listens; nothing else needs to.
signal racer_passed(racer: Node3D, area: Area3D)

const COLOR_START := Color(0.35, 0.95, 0.45, 0.25)
const COLOR_CHECKPOINT := Color(1.0, 0.85, 0.25, 0.22)
const COLOR_GOAL := Color(0.4, 0.7, 1.0, 0.3)

@onready var marker: MeshInstance3D = get_node_or_null(^"Marker")

func _set_kind(v: Kind) -> void:
	kind = v
	_refresh_marker()

func _set_show_marker(v: bool) -> void:
	show_marker = v
	_refresh_marker()

func _ready() -> void:
	add_to_group(&"race_area")
	_refresh_marker()
	if Engine.is_editor_hint():
		return
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group(&"racer"):
		racer_passed.emit(body, self)

func _refresh_marker() -> void:
	var m: MeshInstance3D = get_node_or_null(^"Marker")
	if m == null:
		return  # children not ready yet; _ready() refreshes once
	m.visible = show_marker
	var col := get_node_or_null(^"Shape") as CollisionShape3D
	if col != null and col.shape is BoxShape3D:
		# Unit BoxMesh scaled to the collision extents, so the volume you see is the volume that
		# actually triggers — size is authored once, on the shape.
		m.scale = (col.shape as BoxShape3D).size
	var mat := m.get_surface_override_material(0) as StandardMaterial3D
	if mat == null:
		return
	match kind:
		Kind.START:
			mat.albedo_color = COLOR_START
		Kind.GOAL:
			mat.albedo_color = COLOR_GOAL
		_:
			mat.albedo_color = COLOR_CHECKPOINT
