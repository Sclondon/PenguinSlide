@tool
extends Path3D
## A self-contained half-pipe track. This Path3D holds the route — edit its Curve3D directly
## in the viewport — and the cross-section params below; the child CSGPolygon3D "Pipe" extrudes
## the trough along it. Instance this scene (Track.tscn) to add more tracks.

@export_group("Cross-section")
## Width of the trough opening (rim to rim).
@export var track_width: float = 12.0: set = _set_width
## Depth of the trough (rim height above the bottom).
@export var track_depth: float = 3.0: set = _set_depth
## Wall shape: 1 = straight-V, 2 = parabolic U, higher = flat bottom with steep walls.
@export_range(1.0, 15.0, 0.1) var wall_steepness: float = 2.0: set = _set_steep
## Flat rim ledge width on each side.
@export var border_width: float = 2.0: set = _set_border
## Solid thickness kept below the trough bottom.
@export var base_thickness: float = 1.0: set = _set_base
## Segments across each half of the trough curve (resolution).
@export_range(2, 60) var wall_segments: int = 12: set = _set_seg

func _set_width(v: float) -> void: track_width = maxf(0.2, v); _rebuild()
func _set_depth(v: float) -> void: track_depth = maxf(0.0, v); _rebuild()
func _set_steep(v: float) -> void: wall_steepness = maxf(0.1, v); _rebuild()
func _set_border(v: float) -> void: border_width = maxf(0.0, v); _rebuild()
func _set_base(v: float) -> void: base_thickness = maxf(0.0, v); _rebuild()
func _set_seg(v: int) -> void: wall_segments = maxi(2, v); _rebuild()

func _ready() -> void:
	_rebuild()

func _rebuild() -> void:
	var pipe := get_node_or_null(^"Pipe") as CSGPolygon3D
	if pipe == null:
		return  # children not ready yet (setters during load); _ready() rebuilds once
	var hw: float = track_width * 0.5
	if hw <= 0.0:
		return
	var outer: float = hw + border_width
	var pts := PackedVector2Array()
	pts.append(Vector2(-outer, -base_thickness))   # base bottom-left
	pts.append(Vector2(-outer, track_depth))        # left rim outer (ledge)
	for i in wall_segments + 1:                      # trough surface, left rim -> bottom -> right rim
		var x: float = lerpf(-hw, hw, float(i) / float(wall_segments))
		var y: float = track_depth * pow(absf(x) / hw, wall_steepness)
		pts.append(Vector2(x, y))
	pts.append(Vector2(outer, track_depth))         # right rim outer (ledge)
	pts.append(Vector2(outer, -base_thickness))     # base bottom-right
	pipe.polygon = pts
