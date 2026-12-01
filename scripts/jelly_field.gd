extends Node3D
## Draws the jellies lying in wait on the track: one for the whole race, up to 16, all made while
## the game loads. It only draws. They stay until they're used.
##
##   put_down(id, position, up)   position is on the ground. If a thrown jelly is on its way to within
##                                a metre, or has landed there, this one takes over from it without a
##                                gap, so it can be called when it's thrown or when it lands.
##   put_down_all(list)           for a reconnect: exactly these, in place at once. Each is {id, position, up}.
##   use_down(id, direction)      it's been touched: the same zap as a circling one
##   zap_point(id, direction)     where they touch: {position, direction}, as in jelly_guard.gd
##   clear_down()                 they all fade away
##
## A racer touches one if it's within HIT_RADIUS of it, measured along the ground from the middle
## of its body, and less than HIT_HEIGHT off the ground. touches() works that out.

const Look := preload("res://scripts/jelly_look.gd")
const Guard := preload("res://scripts/jelly_guard.gd")
const MOST := 16
## The bell is 0.50 in radius, and a penguin is about 0.50 from its middle to its side
## (flippers not counted), so they overlap by about 10 cm when they touch side by side.
const HIT_RADIUS := 0.90
const HIT_HEIGHT := 0.85

## The arms stay in their resting place past this, then it's faded out between the next two.
@export var detail_far := 24.0
@export var fade_from := 110.0
@export var fade_to := 130.0

enum Mode { OFF, WAITING, DOWN, ZAP, FADE }

var _all: Array[Dictionary] = []
var _by_id := {}


## `gap` is how far the racer is off the ground (metres), and `centre` is the middle of its body.
static func touches(centre: Vector3, gap: float, position: Vector3, up: Vector3) -> bool:
	return gap < HIT_HEIGHT and absf((centre - position).dot(up)) < HIT_HEIGHT + 1.2 \
			and (centre - position).slide(up).length() < HIT_RADIUS


## The middle of its bell.
static func middle(position: Vector3, up: Vector3) -> Vector3:
	return position + up * Guard.TRACK_HOVER


func _ready() -> void:
	top_level = true
	for k in MOST:
		_all.append({"node": Look.make_node(self), "mode": Mode.OFF, "t": 0.0, "age": 0.0, "id": null})
	set_process(false)


func put_down(id: Variant, position: Vector3, up: Vector3) -> void:
	var j := _take_node(id)
	_lie(j, id, position, up)
	j["age"] = 0.0
	for flying in Guard.thrown:
		if not flying["taken"] and (flying["land"] as Vector3).distance_to(position) < 1.0:
			flying["taken"] = true
			j["flying"] = flying
			j["slip"] = (flying["land"] as Vector3) - position
			j["mode"] = Mode.WAITING
			j["node"].visible = false
			break
	_update(j, 0.0, _eye())


func put_down_all(list: Array) -> void:
	for j in _all:
		_hide(j)
	_by_id.clear()
	for one: Dictionary in list:
		put_down(one["id"], one["position"], one["up"])
	for j in _all:
		if j["mode"] == Mode.DOWN:
			j["age"] = 10.0


func zap_point(id: Variant, direction := Vector3.UP) -> Dictionary:
	if not _by_id.has(id):
		return {}
	var j: Dictionary = _by_id[id]
	return Look.contact(middle(j["position"], j["up"]), direction, Guard.TRACK_SIZE)


func use_down(id: Variant, direction := Vector3.UP) -> Dictionary:
	var point := zap_point(id, direction)
	if point.is_empty():
		return point
	var j: Dictionary = _by_id[id]
	_by_id.erase(id)
	_land(j)
	j["mode"] = Mode.ZAP
	j["t"] = 0.0
	j["away"] = point["direction"]
	return point


func clear_down() -> void:
	for j in _all:
		if j["mode"] == Mode.WAITING or j["mode"] == Mode.DOWN:
			_land(j)
			j["mode"] = Mode.FADE
			j["t"] = 0.0
	_by_id.clear()


func _process(delta: float) -> void:
	var eye := _eye()
	var busy := false
	for j in _all:
		if j["mode"] != Mode.OFF:
			busy = true
			_update(j, delta, eye)
	if not busy:
		set_process(false)


func _update(j: Dictionary, delta: float, eye: Vector3) -> void:
	if j["mode"] == Mode.WAITING:
		var flying: Dictionary = j["flying"]
		if flying["mode"] == Guard.Mode.THROW and flying["t"] < flying["time"] and is_instance_valid(flying["node"]):
			return
		_land(j)
	j["age"] += delta
	j["t"] += delta
	var mode: Mode = j["mode"]
	var up: Vector3 = j["up"]
	var node: MeshInstance3D = j["node"]
	j["slip"] = (j["slip"] as Vector3) * exp(-10.0 * delta)
	var hop := Look.bounce(j["age"])
	var at: Vector3 = middle(j["position"], up) + up * hop.x + j["slip"]
	var gap := eye.distance_to(at)
	var solid := 1.0 - smoothstep(fade_from, fade_to, gap)
	var zap := 0.0
	if mode == Mode.ZAP:
		zap = minf(1.0, j["t"] / Look.ZAP_TIME)
		at += j["away"] * 0.3 * smoothstep(0.25, 1.0, zap)
	elif mode == Mode.FADE:
		solid *= 1.0 - minf(1.0, j["t"] / Guard.FADE)
	if zap >= 1.0 or mode == Mode.FADE and j["t"] >= Guard.FADE:
		_hide(j)
		return
	node.visible = solid > 0.004
	if not node.visible:
		return
	node.step(delta, Vector3.ZERO, j["turn"], gap < detail_far)
	Look.put(node, at, j["turn"], Guard.TRACK_SIZE, hop.y)
	Look.send_state(node, zap, solid, Look.BOB * clampf(float(j["age"]) / 0.9, 0.0, 1.0), Guard.TRACK_POOL)
	Look.send_ground(node, up, j["position"])


func _lie(j: Dictionary, id: Variant, position: Vector3, up: Vector3) -> void:
	_by_id[id] = j
	j["id"] = id
	j["mode"] = Mode.DOWN
	j["t"] = 0.0
	j["position"] = position
	j["up"] = up.normalized()
	j["turn"] = Look.stand(j["up"], Vector3.FORWARD)
	j["slip"] = Vector3.ZERO
	j["node"].start(j["turn"])
	set_process(true)


## Takes over from the thrown one, at the same point in its bounce.
func _land(j: Dictionary) -> void:
	if j["mode"] != Mode.WAITING:
		return
	var flying: Dictionary = j["flying"]
	j["age"] = maxf(0.0, flying["t"] - flying["time"])
	j["mode"] = Mode.DOWN
	j.erase("flying")
	if flying["mode"] == Guard.Mode.THROW:
		if is_instance_valid(flying["node"]):
			j["node"].copy_from(flying["node"])
		Guard.take(flying)


## The one with this id, a free one, one that's going anyway, or the oldest.
func _take_node(id: Variant) -> Dictionary:
	if _by_id.has(id):
		_land(_by_id[id])
		return _by_id[id]
	for mode: Mode in [Mode.OFF, Mode.FADE, Mode.ZAP]:
		for j in _all:
			if j["mode"] == mode:
				return j
	var oldest := _all[0]
	for j in _all:
		if j["age"] > oldest["age"]:
			oldest = j
	_land(oldest)
	_by_id.erase(oldest["id"])
	return oldest


func _hide(j: Dictionary) -> void:
	_land(j)
	j["mode"] = Mode.OFF
	j["node"].visible = false


func _eye() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	return cam.global_position if cam != null else Vector3.ZERO
