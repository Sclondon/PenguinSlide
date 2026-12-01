extends RefCounted
## A launch: one set arc, worked out from its data alone. The same launch, side position
## and time give the same answer on every copy.

## How high a penguin's middle is above the ground it stands or lies on.
const BODY := 0.72
## Racers keep up to this much of their side position, and may steer to a little past it.
const KEEP_SIDE := 5.0
const MOST_SIDE := 7.0


class Flight extends RefCounted:
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO
	var up := Vector3.UP
	var landed := false


## Where a racer is `time` seconds after the launch, `side` metres right of the middle.
## After the launch's own time it stays at the landing, moving along the ground.
static func at(map: RefCounted, launch: int, side: float, time: float, out: Flight) -> Flight:
	var data: RefCounted = map.data
	var L: RefCounted = data.launches[launch]
	var pad: Dictionary = data.joints[L.pad]
	var landing: Dictionary = data.joints[L.landing]
	var t := clampf(time, 0.0, L.time)
	var u: float = t / L.time
	side = clampf(side, -MOST_SIDE, MOST_SIDE)
	var right_from := _right(float(pad["heading"]))
	var right_to := _right(float(landing["heading"]))
	var from: Vector3 = pad["pos"]
	var to: Vector3 = landing["pos"]
	# the ground either end, at this side position (the same as the joint where it is level)
	var lift_from: float = map.surface_height(L.before, data.pieces[L.before].length, side) - from.y
	var lift_to: float = map.surface_height(L.onto, 0.0, side) - to.y
	out.position = from + L.direction * (L.along * t) + right_from.lerp(right_to, u) * side \
			+ Vector3.UP * (L.up * t - data.gravity * t * t * 0.5 + lerpf(lift_from, lift_to, u) + BODY)
	out.velocity = L.direction * L.along + (right_to - right_from) * (side / L.time) \
			+ Vector3.UP * (L.up - data.gravity * t + (lift_to - lift_from) / L.time)
	out.up = Vector3.UP
	out.landed = time >= L.time
	if out.landed:
		out.up = map.normal(L.onto, 0.0, side)
		var forward := Vector3(sin(landing["heading"]), 0.0, -cos(landing["heading"]))
		out.velocity = forward.slide(out.up).normalized() * L.land_speed
	return out


static func _right(heading: float) -> Vector3:
	return Vector3(cos(heading), 0.0, sin(heading))
