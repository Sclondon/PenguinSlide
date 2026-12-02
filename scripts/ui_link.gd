extends RefCounted
## Turns the game's own data into the plain data the screens in scripts/ui take, and back.

const Looks := preload("res://scripts/looks.gd")


## A look id as {kind, colour, head, body, head_style, body_style}.
static func look_of(id: String) -> Dictionary:
	var look := Looks.read(id)
	return {
		"kind": Looks.KINDS[Looks.kind(id)],
		"colour": look[0],
		"head": Looks.HEADS[look[1]],
		"body": Looks.BODIES[look[2]],
		"head_style": Looks.head_style(id),
		"body_style": Looks.body_style(id),
	}


static func id_of(look: Dictionary) -> String:
	return Looks.make(int(look["colour"]), maxi(0, Looks.HEADS.find(look["head"])), maxi(0, Looks.BODIES.find(look["body"])),
			maxi(0, Looks.KINDS.find(look.get("kind", "ours"))), int(look.get("head_style", 0)), int(look.get("body_style", 0)))


## The minimap of a track or one of the old courses, as scripts/ui/minimap.gd takes it.
static func course_map(ground: Node3D) -> Dictionary:
	if ground == null:
		return {}
	var lines: Array = []
	if ground.has_method("mini_lines"):
		var marks: Dictionary = ground.data.mini
		if marks.is_empty():
			return {}
		for line: Dictionary in ground.mini_lines():
			lines.append(line["points"])
		var dots := PackedVector2Array()
		for dot: Array in marks["launches"]:
			dots.append(Vector2(dot[0], dot[1]))
		var lap: Array = marks["lap"]
		return {"lines": lines, "dots": dots, "start": {"at": Vector2(lap[0], lap[1]), "way": Vector2(lap[2], lap[3])}}
	# an old course: its middle line, seen from above, turned if it's wider than it is tall
	var box := Rect2(_flat(ground.centers[0], false), Vector2.ZERO)
	for at: Vector3 in ground.centers:
		box = box.expand(_flat(at, false))
	var turned := box.size.x > box.size.y * 1.25
	var path := PackedVector2Array()
	for k in range(0, ground.centers.size(), 6):
		path.append(_flat(ground.centers[k], turned))
	# these aren't laps, so it marks the finish
	var last: int = clampi(ground.locate(ground.surface_point(ground.finish_s, 0.0)), 1, ground.centers.size() - 1)
	var here := _flat(ground.centers[last], turned)
	return {"lines": [path], "finish": {"at": here, "way": here - _flat(ground.centers[last - 1], turned)}, "turned": turned}


## Where a racer is on that map.
static func spot(race: Node, r: Dictionary, map: Dictionary) -> Vector2:
	if map.has("turned"):
		return _flat(r["node"].global_position, map["turned"])
	return race.map.mini_point(r["at"])


static func _flat(at: Vector3, turned: bool) -> Vector2:
	return Vector2(-at.z, at.x) if turned else Vector2(at.x, at.z)
