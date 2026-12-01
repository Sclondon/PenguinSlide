extends RefCounted
## A course's wind: four numbers, the same on every copy of the game. The gusts are noise that
## rolls downwind, from GameCommon's godot/wind (wind_field.gd: gust(), _noise() and _hash(),
## 2026-11-21). Only the cloth reads it: it never moves a penguin.
##
##   to      the way it blows, in degrees (0 is +x, 90 is +z)
##   speed   its middle strength (m/s)
##   gusts   0 a steady wind, 1 all in gusts
##   size    how wide a gust is (m)

const NONE := {"to": 0.0, "speed": 0.0, "gusts": 0.0, "size": 20.0}
const BREEZE := {"to": 45.0, "speed": 3.0, "gusts": 0.6, "size": 18.0}


## The air's speed and direction at `point` (m/s). `time` is any clock that keeps going (s);
## `shelter` is 1 in a cavern or below deck and 0 in the open.
static func at(wind: Dictionary, point: Vector3, time: float, shelter := 0.0) -> Vector3:
	var speed: float = wind["speed"] * (1.0 - shelter)
	if speed <= 0.0:
		return Vector3.ZERO
	var angle := deg_to_rad(float(wind["to"]))
	var dir := Vector2(cos(angle), sin(angle))
	var g := (Vector2(point.x, point.z) - dir * time * (2.0 + speed * 0.6)) / float(wind["size"])
	var gust := smoothstep(0.25, 0.85, _noise(g) * 0.65 + _noise(g * 2.3 + Vector2(7, 7)) * 0.35)
	var gusts: float = wind["gusts"]
	return Vector3(dir.x, 0.0, dir.y) * speed * (1.0 - gusts + gusts * 2.2 * gust)


static func _hash(p: Vector2) -> float:
	var q := Vector3(p.x, p.y, p.x) * 0.1031
	q = Vector3(fposmod(q.x, 1.0), fposmod(q.y, 1.0), fposmod(q.z, 1.0))
	var d := q.dot(Vector3(q.y, q.z, q.x) + Vector3.ONE * 33.33)
	q += Vector3.ONE * d
	return fposmod((q.x + q.y) * q.z, 1.0)


static func _noise(p: Vector2) -> float:
	var whole := p.floor()
	var part := p - whole
	part = part * part * (Vector2(3, 3) - 2.0 * part)
	return lerpf(lerpf(_hash(whole), _hash(whole + Vector2(1, 0)), part.x),
		lerpf(_hash(whole + Vector2(0, 1)), _hash(whole + Vector2(1, 1)), part.x), part.y)
