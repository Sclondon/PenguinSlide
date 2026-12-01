extends RefCounted
## A wool loop that wraps round something when it is picked. Its owner calls move() from
## _process while it is busy, and draw() from its _draw.

const Kit := preload("res://scripts/ui/kit.gd")
const TIME := 0.2

var on := false
var part := 0.0


func set_on(now: bool, at_once := false) -> bool:
	var changed := now != on
	on = now
	if at_once:
		part = 1.0 if on else 0.0
	return changed


## Returns true while it is still moving.
func move(delta: float) -> bool:
	part = move_toward(part, 1.0 if on else 0.0, delta / (TIME if on else TIME * 0.5))
	return part != (1.0 if on else 0.0)


func draw(item: CanvasItem, box: Rect2, u: float, cord := "cord_pick", across := 9.0) -> void:
	if part > 0.0:
		Kit.cord(item, cord, Kit.round_path(box, box.size.x), across * u, 1.0 - (1.0 - part) * (1.0 - part))
