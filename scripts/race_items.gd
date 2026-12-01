extends Node3D
## Everything items do in one race: bubbles, what each one shows, who gets it, using items,
## slicks, pufferfish, shrinking, turning to ice, jellies and sharks. The items themselves are in items.gd.
##
## Who decides what, so every copy agrees:
##   a bubble      The racer's own copy says which item was showing when it was touched, and
##                 asks the host. The host gives it to whoever asks first, if the bubble could
##                 have shown that item about then. Until the answer comes the item is only
##                 held, not usable; if someone else was first it is taken back.
##   a shrink      The host, which also keeps the time between them.
##   a shark       The host says who can get one. Anyone else gets the slot's other item. The
##                 copy that runs the racer says where it goes and when it ends.
##   a jelly       The copy that runs the racer who threw it, or who was stung ("sting") or
##                 used it up some other way ("used").
##   what's left   Once a second the host says where the snowballs and jellies are ("sync").
##                 It says what a snowball has run into ("gone").
##   a hit         The copy that runs the racer who was hit. It tells the others ("hurt"),
##                 which take the slick away, and let whoever did it cheer once.
##   small, ice    The copy that runs the racer. It is in every state packet, so a late or
##                 repeated message can't bring an effect back.
## Every message has the racer's id and its own number, and the race's number is added by
## netsync.gd. Places are sent as world positions. A message seen before does nothing.

const Items := preload("res://scripts/items.gd")
const BubbleScene := preload("res://scenes/item_bubble.tscn")
const Look := preload("res://scripts/penguin_look.gd")
const JellyGuard := preload("res://scripts/jelly_guard.gd")
const JellyField := preload("res://scripts/jelly_field.gd")
const SharkRide := preload("res://scripts/shark_ride.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const Launch := preload("res://scripts/track/launch.gd")

@export_group("Bubbles")
## The soft shadow under each bubble. The first thing to turn off if a phone is slow.
@export var bubble_shadows := true
@export var touch_reach: float = 1.55
## How close a racer who can't take it must rush by to make it wobble, and how fast.
@export var jiggle_reach: float = 2.8
@export var jiggle_speed: float = 6.0
@export var swap_jiggle: float = 0.25
## The food swings this far each way from side-on to the camera (degrees), this often (Hz).
@export var swing_deg: float = 50.0
@export var swing_rate: float = 0.28
## How long a popped bubble stays away, and one a strong item was taken from (seconds).
@export var wait_usual: float = 5.0
@export var wait_strong: float = 25.0
@export var grow_time: float = 0.5
## Bubbles further off than this aren't drawn; they grow in over the last few metres.
@export var view_far: float = 85.0
@export var view_fade: float = 15.0
## How far out of step two copies' clocks may be when the host checks a claim (seconds).
@export var clock_slack: float = 1.5
## A claim with no answer is asked again after this long, and given up after that (seconds).
@export var ask_again: float = 1.5
@export var give_up: float = 6.0
@export var fly_time: float = 0.25

## How often the host says where everything on the track is (seconds).
@export var report_every: float = 1.0

@export_group("Dash")
@export var dash_time: float = 0.8

@export_group("Slick")
@export var slick_scale: float = 1.7
@export var slick_radius: float = 1.35
@export var slick_life: float = 25.0
@export var slick_cap: int = 12
@export var slick_behind: float = 1.8
## Its owner can be hit by it once they have been this far from it.
@export var slick_clear: float = 5.0

@export_group("Shrimp")
@export var small_time: float = 4.0
## The least time between two shrinks in a race.
@export var shrink_gap: float = 20.0

@export_group("Ice crystal")
@export var ice_time: float = 6.0
@export var ice_touch: float = 1.35

@export_group("Pufferfish")
@export var puff_throw: float = 15.0
@export var puff_flight: float = 0.6
@export var puff_arc: float = 2.4
@export var puff_time: float = 1.0
@export var puff_direct: float = 1.1
@export var puff_radius: float = 4.0
@export var puff_cap: int = 6
## How far into puffing up it is when the big model takes over (share), and the shake.
@export var puff_swap: float = 0.7
@export var puff_shake: float = 0.07
@export var burst_spikes: int = 22
@export var burst_drops: int = 26
@export var burst_time: float = 0.5

@export_group("Jellies")
## How long they take to go round once, and the least time between presses (seconds).
@export var jelly_round: float = 1.6
@export var jelly_wait: float = 0.25
## A circling one stings anyone this near it (metres). The same racer's can't sting twice
## within this long (seconds).
@export var jelly_touch: float = 0.9
@export var jelly_again: float = 0.4
## How far they're thrown (ahead, your speed for one second is added), and for how long.
@export var jelly_ahead: float = 12.0
@export var jelly_behind: float = 3.5
@export var jelly_time_ahead: float = 0.6
@export var jelly_time_behind: float = 0.35
## How many can be on the track (16 at most), and when the thrower can be stung by theirs.
@export var jelly_cap: int = 16
@export var jelly_clear_time: float = 1.0
@export var jelly_clear: float = 4.0

@export_group("Shark")
## It goes this much faster than normal top speed, this fast at most, and slows for bends
## as if it had this much grip (m/s, m/s and m/s each second).
@export var shark_normal: float = 30.0
@export var shark_faster: float = 1.35
@export var shark_fastest: float = 60.0
@export var shark_slowest: float = 18.0
@export var shark_grip: float = 30.0
@export var shark_accel: float = 30.0
@export var shark_across: float = 7.0
@export var shark_climb: float = 15.0
## A ride lasts at least and at most this long, and this much more to find a safe place to
## stop, with this much clear track ahead (seconds, metres).
@export var shark_least: float = 1.0
@export var shark_most: float = 5.0
@export var shark_late: float = 1.5
@export var shark_room: float = 25.0
@export var shark_touch: float = 2.2
## Who can get one: this far behind first (seconds), with more needed if there are only two
## or three racers. Not in the first part of the race, or the last part (seconds, laps).
@export var shark_gap: float = 4.0
@export var shark_gap_few: float = 5.0
@export var shark_after: float = 20.0
@export var shark_before_end: float = 0.25
## How long that lasts once it's true (seconds), and how many can be out at once.
@export var shark_keep: float = 2.0
@export var shark_cap: int = 2

var race: Node
var course: Node3D
## Clock time the last shrink happened, for the button and for whoever is host next.
var last_shrink := -INF
## How many shrinks there have been, and who did the last.
var shrinks := 0
var shrunk_by := -1

## racer id -> {bubble, item, claim, age, asked}: waiting for the host.
var pending := {}
var slicks: Array = []
var puffers: Array = []
var bubbles: Array = []
## Lying on the track: {n, owner, pos, up, age, lands, clear}.
var jellies: Array = []

var _known_jellies := {}
var _field: Node3D
var _offer_in := 0.0
var _spot := TrackMap.State.new()
var _frame := TrackMap.Frame.new()
var _blocks: Array[Vector3] = []
var _report_in := 0.0
var _number := 0
## "racer/claim" -> the answer given, so asking twice gets the same one.
var _answers := {}
## Message numbers already dealt with, and things that have already had their cheer.
var _seen := {}
var _cheered := {}
var _effects: Array = []


func setup(the_race: Node) -> void:
	race = the_race
	course = race.course
	_field = JellyField.new()
	add_child(_field)
	var sharks := SharkRide.make_all(self, 4)
	for shark: Node3D in sharks:
		shark.broke.connect(_shark_splash.bind(shark))
	for r: Dictionary in race.racers:
		r["node"].look.sharks = sharks
		var guard := JellyGuard.new()
		guard.radius = JellyGuard.RADII[_kind_name(r)]
		add_child(guard)
		r["guard"] = guard
		r["shown"] = 0
	for spot: Dictionary in (course.bubbles if course != null else race.track.bubbles):
		add_bubble(spot)


## `spot` is a bubble as course.gd makes them, with the piece it's on ("piece") on a new track.
func add_bubble(spot: Dictionary) -> Dictionary:
	var bubble := spot.duplicate()
	bubble["back_at"] = -1.0
	bubble["shown"] = ""
	bubble["passed"] = {}
	bubble["grow"] = 1.0
	var holder := Node3D.new()
	holder.position = bubble["pos"]
	add_child(holder)
	var film: Node3D = BubbleScene.instantiate()
	film.set("set_spot", str(bubble["set"]) != "")
	holder.add_child(film)
	var food := MeshInstance3D.new()
	food.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(food)
	bubble["holder"] = holder
	bubble["film"] = film
	bubble["food"] = food
	if (bubble["order"] as Array).has("shark"):
		_add_shark(bubble)
	bubble["ground"] = race.map.surface_point(int(spot.get("piece", 0)), float(spot["s"]), float(spot["lat"]))
	bubble["up"] = race.map.normal(int(spot.get("piece", 0)), float(spot["s"]), float(spot["lat"]))
	bubble["shadow"] = false
	bubbles.append(bubble)
	return bubble


func _add_shark(bubble: Dictionary) -> void:
	bubble["shark"] = SharkRide.item()
	bubble["shark"].visible = false
	bubble["holder"].add_child(bubble["shark"])


func _process(delta: float) -> void:
	_draw_bubbles(delta)
	_draw_effects(delta)
	_draw_jellies()


## Once a physics step, after the racers have been placed.
func step(delta: float) -> void:
	if race.phase != race.Phase.RACING:
		return
	_move_slicks(delta)
	_move_puffers(delta)
	_move_jellies(delta)
	_offer_sharks(delta)
	_move_sharks(delta)
	_report(delta)
	for r: Dictionary in race.racers:
		if bool(r["finished"]):
			continue
		_touch_bubbles(r)
		if race.is_local(r):
			_touch_slicks(r)
			_touch_ice(r)
			_touch_jellies(r)
			_touch_sharks(r)
	_wait_for_answers(delta)


# ---------------------------------------------------------------- messages

## Numbers are the racer's id and this copy's own count, with the copy's seat so that two
## copies that have both run the same racer can't reuse one.
func _next(id: int) -> String:
	_number += 1
	return "%d.%d.%d" % [id, race.my_id, _number]


func _send(message: Dictionary) -> void:
	race.event.emit("item_msg", message)


static func _pack(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


static func _unpack(v: Variant) -> Vector3:
	if v is Array and v.size() == 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO


## From another copy. netsync.gd has checked that the sender may say this.
func receive(message: Dictionary) -> void:
	var id := int(message.get("id", -1))
	var r: Dictionary = race.racer(id)
	if r.is_empty() or race.phase != race.Phase.RACING:
		return
	var kind := str(message.get("k", ""))
	var n := str(message.get("n", ""))
	# asking again is meant to be answered again; everything else happens once
	if kind != "want" and kind != "ask":
		if _seen.has(kind + n):
			return
		_seen[kind + n] = true
	match kind:
		"want":
			if race.is_host:
				_judge(r, int(message.get("b", -1)), str(message.get("item", "")), n)
		"ask":
			if race.is_host:
				_judge_shrink(r, n)
		"got":
			_got(r, int(message.get("b", -1)), str(message.get("item", "")), n)
		"no":
			_refused(r, n)
		"shrink":
			_shrink(r, n, bool(message.get("any", false)), message.get("spared", []))
		"notyet":
			_not_yet(r, n)
		"slick":
			_add_slick(id, n, _unpack(message.get("pos")))
		"puff":
			_add_puffer(id, n, _unpack(message.get("from")), _unpack(message.get("to")))
		"burst":
			_burst(str(message.get("what", "")), _unpack(message.get("pos")))
		"gone":
			_gone(message.get("whats"))
		"sync":
			race.correct_balls(_list(message.get("balls")))
			_correct_jellies(_list(message.get("jellies")))
		"jelly":
			_throw_jelly(r, n, _unpack(message.get("to")), float(message.get("time", 0.35)))
		"sting":
			_stung(str(message.get("what", "")), n, int(message.get("by", -1)), id)
		"used":
			_gone(message.get("whats"))
		"hurt":
			_hurt(str(message.get("what", "")), int(message.get("by", -1)), id)


# ---------------------------------------------------------------- bubbles

func ready_at(bubble: Dictionary) -> bool:
	return race.clock >= float(bubble["back_at"])


func _touch_bubbles(r: Dictionary) -> void:
	var node: Node3D = r["node"]
	var here := node.global_position
	for b in bubbles.size():
		var bubble: Dictionary = bubbles[b]
		var gap := here.distance_to(bubble["pos"])
		if gap > jiggle_reach:
			bubble["passed"].erase(r["id"])
			continue
		if not ready_at(bubble):
			continue
		if gap < touch_reach and race.is_local(r) and node.item == "" and not pending.has(int(r["id"])):
			_claim(r, b)
			return
		if not bubble["passed"].has(r["id"]) and node.get_speed() > jiggle_speed and (gap > touch_reach or node.item != ""):
			bubble["passed"][r["id"]] = true
			bubble["film"].jiggle(1.0)


func _claim(r: Dictionary, b: int) -> void:
	var id := int(r["id"])
	var item := showing_for(bubbles[b], race.clock, r)
	var n := _next(id)
	pending[id] = {"bubble": b, "item": item, "n": n, "age": 0.0, "asked": 0.0}
	_pop(b, r, item)
	if race.is_host:
		_judge(r, b, item, n)
	else:
		_send({"k": "want", "id": id, "b": b, "item": item, "n": n})


## Host: who gets it.
func _judge(r: Dictionary, b: int, item: String, n: String) -> void:
	var id := int(r["id"])
	var key := "%d/%s" % [id, n]
	if not _answers.has(key):
		var free: bool = b >= 0 and b < bubbles.size() and Items.TABLE.has(item) and not bool(r["finished"])
		if free:
			# popped for our own racer a moment ago is not the same as taken
			free = race.clock >= float(bubbles[b].get("taken_until", -1.0)) and Items.could_show(bubbles[b], item, race.clock, clock_slack)
		_answers[key] = free
		if free:
			_answers[key + "item"] = _allowed(r, bubbles[b], item)
	if _answers[key]:
		item = str(_answers.get(key + "item", item))
		_send({"k": "got", "id": id, "b": b, "item": item, "n": n})
		_got(r, b, item, n)
	else:
		_send({"k": "no", "id": id, "n": n})
		_refused(r, n)


func _got(r: Dictionary, b: int, item: String, n: String) -> void:
	var key := "%d/%s" % [int(r["id"]), n]
	if b < 0 or b >= bubbles.size() or not Items.TABLE.has(item):
		return
	# a new host must give the same answer if it is asked again
	if not _answers.has(key + "got"):
		_answers[key + "got"] = true
		_answers[key] = true
		_answers[key + "item"] = item
		var bubble: Dictionary = bubbles[b]
		_pop(b, r, item)
		var wait := float(bubble["wait"])
		if wait <= 0.0:
			wait = wait_strong if bool(Items.TABLE[item]["strong"]) else wait_usual
		bubble["back_at"] = race.clock + wait
		bubble["taken_until"] = bubble["back_at"]
		bubble["owner"] = int(r["id"])
		bubble["gave"] = item
	var waiting: Dictionary = pending.get(int(r["id"]), {})
	if race.is_local(r) and str(waiting.get("n", "")) == n:
		pending.erase(int(r["id"]))
		r["node"].give_item(item, int(Items.TABLE[item]["uses"]))


func _refused(r: Dictionary, n: String) -> void:
	var waiting: Dictionary = pending.get(int(r["id"]), {})
	if str(waiting.get("n", "")) == n:
		pending.erase(int(r["id"]))
		if int(r["id"]) == race.my_id:
			race.event.emit("item_lost", {})


## Once for each time it's taken: the film bursts and the food flies to whoever has it.
func _pop(b: int, r: Dictionary, item: String) -> void:
	var bubble: Dictionary = bubbles[b]
	if not ready_at(bubble):
		return
	# until the host says how long for
	bubble["back_at"] = race.clock + wait_usual
	bubble["grow"] = 0.0
	bubble["away"] = true
	var node: Node3D = r["node"]
	bubble["film"].pop((node.global_position - (bubble["pos"] as Vector3)).normalized())
	bubble["food"].visible = false
	if bubble.has("shark"):
		bubble["shark"].visible = false
	_fly(item, bubble["pos"], node, float(Items.TABLE[item]["size"]))
	if int(r["id"]) == race.my_id:
		race.event.emit("item_pop", {})


func _wait_for_answers(delta: float) -> void:
	for id: int in pending.keys():
		var waiting: Dictionary = pending[id]
		var r: Dictionary = race.racer(id)
		waiting["age"] = float(waiting["age"]) + delta
		waiting["asked"] = float(waiting["asked"]) + delta
		if r.is_empty() or not race.is_local(r) or float(waiting["age"]) > give_up:
			pending.erase(id)
			if id == race.my_id:
				race.event.emit("item_lost", {})
		elif float(waiting["asked"]) > ask_again:
			ask(id)


## Asks again: the answer was lost, or there is a new host (who may be us).
func ask(id: int) -> void:
	var waiting: Dictionary = pending.get(id, {})
	if waiting.is_empty():
		return
	waiting["asked"] = 0.0
	if race.is_host:
		_judge(race.racer(id), int(waiting["bubble"]), str(waiting["item"]), str(waiting["n"]))
	else:
		_send({"k": "want", "id": id, "b": waiting["bubble"], "item": waiting["item"], "n": waiting["n"]})


func host_changed() -> void:
	for id: int in pending.keys():
		ask(id)


func _draw_bubbles(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	var me: Dictionary = race.mine()
	for bubble: Dictionary in bubbles:
		var holder: Node3D = bubble["holder"]
		var film: Node3D = bubble["film"]
		var food: MeshInstance3D = bubble["food"]
		var gap := eye.distance_to(bubble["pos"])
		holder.visible = gap < view_far
		var back := ready_at(bubble)
		if back and bool(bubble.get("away", false)):
			bubble["away"] = false
			film.reset()
			film.jiggle(0.4)
			food.visible = true
			bubble["shown"] = ""
		if back:
			bubble["grow"] = minf(1.0, float(bubble["grow"]) + delta / grow_time)
		var item := showing_for(bubble, race.clock if race.phase != race.Phase.GRID else 0.0, me)
		if item != str(bubble["shown"]):
			if str(bubble["shown"]) != "" and holder.visible and back:
				film.jiggle(swap_jiggle)
			bubble["shown"] = item
			food.mesh = Items.mesh(item)
			if item == "shark" and not bubble.has("shark"):
				_add_shark(bubble)
			if bubble.has("shark"):
				bubble["shark"].visible = item == "shark" and not bool(bubble.get("away", false))
			bubble["swap"] = 0.0
		if not holder.visible:
			continue
		bubble["swap"] = minf(1.0, float(bubble.get("swap", 1.0)) + delta / 0.12)
		var near := clampf((view_far - gap) / view_fade, 0.01, 1.0)
		# the pop is drawn at full size; what comes back grows in
		holder.scale = Vector3.ONE * near
		film.scale = Vector3.ONE * maxf(0.01, smoothstep(0.0, 1.0, float(bubble["grow"])) if back else 1.0)
		# only at full size, and left alone while it pops
		var shadow: bool = bubble_shadows and (float(bubble["grow"]) >= 1.0 and near >= 1.0 if back else bool(bubble["shadow"]))
		if shadow != bool(bubble["shadow"]):
			bubble["shadow"] = shadow
			film.set_ground(bubble["ground"] if shadow else film.global_position, bubble["up"])
		food.scale = Vector3.ONE * float(Items.TABLE[item]["size"]) * maxf(0.01, float(bubble["grow"])) * lerpf(0.5, 1.0, float(bubble["swap"]))
		# side-on to the camera (the models are longest along Z), swinging a little
		var to_eye := eye - (bubble["pos"] as Vector3)
		var side := atan2(to_eye.x, to_eye.z) + PI * 0.5
		food.global_rotation = Vector3(0.0, side + deg_to_rad(swing_deg) * sin(TAU * swing_rate * (race.clock + float(bubble["phase"]))), 0.0)
		if item == "shark" and bubble.has("shark"):
			bubble["shark"].scale = food.scale
			bubble["shark"].global_rotation = food.global_rotation


# ---------------------------------------------------------------- using them

## Seconds until another shrimp can be used.
func shrink_wait() -> float:
	return maxf(0.0, last_shrink + shrink_gap - race.clock)


## The button. False, and nothing is used up, if it can't be used now.
func use(r: Dictionary) -> bool:
	var node: Node3D = r["node"]
	var id := int(r["id"])
	if race.phase != race.Phase.RACING or bool(r["finished"]) or pending.has(id):
		return false
	match str(node.item):
		"mackerel", "sardines":
			node.dash(dash_time)
		"squid":
			if not node.grounded or node.edge_gap > -2.0:
				return false
			var back: Vector3 = -node.velocity().normalized() if node.get_speed() > 1.0 else -node.face_dir
			var n := _next(id)
			var spot: Vector3 = node.global_position + back * slick_behind
			_send({"k": "slick", "id": id, "n": n, "pos": _pack(spot)})
			_add_slick(id, n, spot)
		"snowball":
			race.throw_ball(r)
		"jelly", "jelly_triple":
			return _use_jelly(r)
		"shark":
			return _start_shark(r)  # used up when the ride ends
		"pufferfish":
			if node.edge_gap > -2.0:
				return false
			var n := _next(id)
			var from: Vector3 = node.global_position + Vector3.UP * 0.5
			var to: Vector3 = race.point_ahead(r["at"], puff_throw + node.get_speed() * puff_flight, 0.4)
			_send({"k": "puff", "id": id, "n": n, "from": _pack(from), "to": _pack(to)})
			_add_puffer(id, n, from, to)
		"shrimp":
			if shrink_wait() > 0.0 or node.asked_shrink != "":
				return false
			var n := _next(id)
			node.asked_shrink = n
			if race.is_host:
				_judge_shrink(r, n)
			else:
				_send({"k": "ask", "id": id, "n": n})
			return true  # used up when the host says so
		"crystal":
			node.turn_to_ice(ice_time)
		_:
			return false
	node.spend_item()
	return true


# ---------------------------------------------------------------- slicks

func _add_slick(id: int, n: String, near: Vector3) -> void:
	var at: RefCounted = race.map.where(near)
	var lat: float = race.inside(at.piece, at.s, at.lat)
	var spot: Vector3 = race.map.surface_point(at.piece, at.s, lat, 0.03)
	var node := MeshInstance3D.new()
	node.mesh = Items.mesh(Items.INK)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	var up: Vector3 = race.map.normal(at.piece, at.s, lat)
	var along: Vector3 = race.map.frame(at.piece, at.s, race.TrackMap.Frame.new()).forward.slide(up).normalized()
	node.global_transform = Transform3D(Basis.looking_at(along, up).scaled_local(Vector3.ONE * slick_scale), spot)
	slicks.append({"n": n, "owner": id, "pos": spot, "age": 0.0, "clear": false, "node": node})
	while slicks.size() > slick_cap:
		_remove_slick(slicks[0])


func _remove_slick(slick: Dictionary) -> void:
	slick["node"].queue_free()
	slicks.erase(slick)


func _move_slicks(delta: float) -> void:
	for slick: Dictionary in slicks.duplicate():
		slick["age"] = float(slick["age"]) + delta
		var owner: Dictionary = race.racer(int(slick["owner"]))
		if not owner.is_empty() and owner["node"].global_position.distance_to(slick["pos"]) > slick_clear:
			slick["clear"] = true
		var left := slick_life - float(slick["age"])
		if left < 0.5:
			slick["node"].scale = Vector3.ONE * slick_scale * maxf(0.01, left * 2.0)
		if left <= 0.0:
			_remove_slick(slick)


func _touch_slicks(r: Dictionary) -> void:
	var node: Node3D = r["node"]
	if not node.grounded:
		return
	for slick: Dictionary in slicks.duplicate():
		if int(slick["owner"]) == int(r["id"]) and not bool(slick["clear"]):
			continue
		if node.global_position.distance_to(slick["pos"]) >= slick_radius + 0.6:
			continue
		if node.riding:
			_say_used(r, [slick["n"]])
		elif node.can_be_hit():
			if node.spin_out():
				_say_hurt(r, str(slick["n"]), int(slick["owner"]))
			elif node.blocked:
				_say_used(r, [slick["n"]])


# ---------------------------------------------------------------- what's on the track

static func _list(v: Variant) -> Array:
	return v if v is Array else []


## Host: where everything is, once a second. It puts right anything that has gone a different
## way, and anyone who has just come back.
func _report(delta: float) -> void:
	_report_in -= delta
	if race.solo or not race.is_host or _report_in > 0.0:
		return
	_report_in = report_every
	_send({"k": "sync", "id": int(race.racers[0]["id"]), "n": _next(-1), "balls": race.ball_report(), "jellies": _jelly_report()})


## The slicks, pufferfish and jellies a ball of this size has run into.
func things_near(here: Vector3, radius: float) -> Array:
	var out: Array = []
	for slick: Dictionary in slicks:
		if here.distance_to(slick["pos"]) < radius + slick_radius * 0.6 and float(slick["age"]) > 0.3:
			out.append(slick["n"])
	for puffer: Dictionary in puffers:
		if here.distance_to(puffer["node"].global_position) < radius + puff_direct * 0.5:
			out.append(puffer["n"])
	for jelly: Dictionary in jellies:
		if float(jelly["age"]) > 0.6 and here.distance_to(JellyField.middle(jelly["pos"], jelly["up"])) < radius + 0.5:
			out.append(jelly["n"])
	return out


## Host: these are used up, for everyone.
func say_gone(whats: Array) -> void:
	_send({"k": "gone", "id": int(race.racers[0]["id"]), "n": _next(-1), "whats": whats})
	_gone(whats)


func _gone(whats: Variant) -> void:
	for what: Variant in _list(whats):
		var id := str(what)
		if id.begins_with("ball"):
			race.remove_ball(int(id.trim_prefix("ball")))
		for slick: Dictionary in slicks.duplicate():
			if str(slick["n"]) == id:
				_remove_slick(slick)
		for puffer: Dictionary in puffers.duplicate():
			if str(puffer["n"]) == id:
				_burst(id, puffer["node"].global_position)
		for jelly: Dictionary in jellies.duplicate():
			if str(jelly["n"]) == id:
				_remove_jelly(jelly)


# ---------------------------------------------------------------- hits

## Our racer was hit by `what` (a slick's, a ball's or a pufferfish's number).
func _say_hurt(r: Dictionary, what: String, by: int) -> void:
	_send({"k": "hurt", "id": int(r["id"]), "n": _next(int(r["id"])), "what": what, "by": by})
	_hurt(what, by, int(r["id"]))


func _hurt(what: String, by: int, victim: int) -> void:
	for slick: Dictionary in slicks.duplicate():
		if str(slick["n"]) == what:
			_remove_slick(slick)
	cheer_for(what, by, victim)


## Whoever did it cheers: once for each item, and never for hitting themselves.
func cheer_for(what: String, by: int, victim: int) -> void:
	if by == victim or _cheered.has(what):
		return
	_cheered[what] = true
	var r: Dictionary = race.racer(by)
	if not r.is_empty() and race.is_local(r) and not bool(r["finished"]):
		r["node"].cheer()


# ---------------------------------------------------------------- shrinking

## Host: is it long enough since the last one?
func _judge_shrink(r: Dictionary, n: String) -> void:
	var id := int(r["id"])
	var key := "%d/%s" % [id, n]
	if not _answers.has(key):
		_answers[key] = shrink_wait() <= 0.0 and not bool(r["finished"])
		if _answers[key]:
			var any := false
			var spared: Array = []
			for other: Dictionary in race.racers:
				if int(other["id"]) == id:
					continue
				if other["node"].can_shrink():
					any = true
				elif other["node"].safe_left > 0.0:
					spared.append(int(other["id"]))
			_answers[key + "any"] = any
			_answers[key + "spared"] = spared
			_send({"k": "shrink", "id": id, "n": n, "any": any, "spared": spared})
			_shrink(r, n, any, spared)
			return
	elif _answers[key]:
		_send({"k": "shrink", "id": id, "n": n, "any": _answers.get(key + "any", false), "spared": _answers.get(key + "spared", [])})
		return
	_send({"k": "notyet", "id": id, "n": n})
	_not_yet(r, n)


## `spared` are the racers the host saw were protected.
func _shrink(r: Dictionary, n: String, any: bool, spared: Array) -> void:
	var key := "%d/%s" % [int(r["id"]), n]
	_answers[key] = true
	_answers[key + "any"] = any
	_answers[key + "spared"] = spared
	var left_alone := {}
	for id: Variant in spared:
		left_alone[int(id)] = true
	last_shrink = race.clock
	shrinks += 1
	shrunk_by = int(r["id"])
	for other: Dictionary in race.racers:
		if int(other["id"]) != int(r["id"]) and race.is_local(other) and not left_alone.has(int(other["id"])):
			other["node"].shrink(small_time)
	var node: Node3D = r["node"]
	if race.is_local(r) and str(node.asked_shrink) == n:
		node.asked_shrink = ""
		node.spend_item()
	if any:
		cheer_for(n, int(r["id"]), -1)
	_ring(node.global_position, Color(1.0, 0.76, 0.8), 30.0, 0.7)
	if int(r["id"]) == race.my_id or not race.mine().is_empty():
		race.event.emit("shrink", {})


func _not_yet(r: Dictionary, n: String) -> void:
	if str(r["node"].asked_shrink) == n:
		r["node"].asked_shrink = ""


# ---------------------------------------------------------------- ice

func _touch_ice(r: Dictionary) -> void:
	var node: Node3D = r["node"]
	if node.is_ice() or node.safe_left > 0.0:
		return
	for other: Dictionary in race.racers:
		if int(other["id"]) != int(r["id"]) and other["node"].is_ice() and not bool(other["finished"]) \
				and other["node"].global_position.distance_to(node.global_position) < ice_touch:
			node.knock_over()
			return


# ---------------------------------------------------------------- jellies

func _kind_name(r: Dictionary) -> String:
	return Look.KINDS[Look.Looks.kind(str(r["skin"]))]["cloth"]


## The middle of the circle round a racer, and the ways it lies: [centre, up, forward].
func _ring_place(node: Node3D, at: Vector3) -> Array:
	var up: Vector3 = node.ground_normal
	var ahead: Vector3 = (node.face_dir as Vector3).slide(up)
	if ahead.length() < 0.05:
		ahead = (node.track_forward as Vector3).slide(up)
	return [at - up * 0.70 * (1.0 - node.size), up, ahead.normalized()]


## Where the circles have got to: the same on every copy.
func _ring_angle() -> float:
	return fposmod(race.clock / maxf(0.1, jelly_round), 1.0) * TAU


## The button: the first press lets them out, and each one after that throws one.
func _use_jelly(r: Dictionary) -> bool:
	var node: Node3D = r["node"]
	if race.clock - float(r.get("threw", -INF)) < jelly_wait:
		return false
	if not node.jelly_out:
		node.jelly_out = true
		r["threw"] = race.clock
		return true
	var at: RefCounted = r["at"]
	if node.edge_gap > -2.0 or node.arc or at.off or node.ground_clear > 10.0:
		return false
	var metres: float = jelly_ahead + node.get_speed() if node.aim_ahead else -jelly_behind
	race.map.ahead(at.piece, at.s, at.route, metres, _spot)
	if race.track != null and race.map.data.pieces[_spot.piece].launch >= 0:
		return false
	r["threw"] = race.clock
	var to: Vector3 = race.map.surface_point(_spot.piece, _spot.s, race.inside(_spot.piece, _spot.s, at.lat))
	var id := int(r["id"])
	var n := _next(id)
	var time := jelly_time_ahead if node.aim_ahead else jelly_time_behind
	_send({"k": "jelly", "id": id, "n": n, "to": _pack(to), "time": time})
	_throw_jelly(r, n, to, time)
	return true


func _throw_jelly(r: Dictionary, n: String, to: Vector3, time: float) -> void:
	if _known_jellies.has(n):
		return
	var node: Node3D = r["node"]
	var at: RefCounted = race.map.where(to)
	var guard: Node3D = r["guard"]
	if int(r["shown"]) > 0:
		guard.throw_one(0, node.global_position, to, clampf(time, 0.1, 1.0), race.map.normal(at.piece, at.s, at.lat))
		r["shown"] = int(r["shown"]) - 1
	if node.jelly_out:
		node.spend_item()
	_put_jelly(int(r["id"]), n, to, time)


func _put_jelly(id: int, n: String, to: Vector3, time: float) -> void:
	if _known_jellies.has(n):
		return
	_known_jellies[n] = true
	while jellies.size() >= jelly_cap:
		_remove_jelly(jellies[0])
	var at: RefCounted = race.map.where(to)
	var up: Vector3 = race.map.normal(at.piece, at.s, at.lat)
	jellies.append({"n": n, "owner": id, "pos": to, "up": up, "age": 0.0, "lands": time, "clear": false})
	_field.put_down(n, to, up)


func _remove_jelly(jelly: Dictionary) -> void:
	_field.use_down(jelly["n"])
	jellies.erase(jelly)


func clear_jellies() -> void:
	for jelly: Dictionary in jellies.duplicate():
		_remove_jelly(jelly)
	for r: Dictionary in race.racers:
		r["node"].jelly_out = false


func _jelly_report() -> Array:
	return jellies.map(func(jelly: Dictionary) -> Array: return [jelly["n"], jelly["owner"], _pack(jelly["pos"])])


## Exactly the ones the host has, apart from any just thrown or used here.
func _correct_jellies(report: Array) -> void:
	var there := {}
	for sent: Variant in report:
		if sent is Array and sent.size() == 3:
			there[str(sent[0])] = true
			_put_jelly(int(sent[1]), str(sent[0]), _unpack(sent[2]), 0.0)
	for jelly: Dictionary in jellies.duplicate():
		if not there.has(str(jelly["n"])) and float(jelly["age"]) > 2.0:
			_remove_jelly(jelly)


func _move_jellies(delta: float) -> void:
	for jelly: Dictionary in jellies:
		jelly["age"] = float(jelly["age"]) + delta
		var owner: Dictionary = race.racer(int(jelly["owner"]))
		if float(jelly["age"]) > jelly_clear_time and (owner.is_empty() or owner["node"].global_position.distance_to(jelly["pos"]) > jelly_clear):
			jelly["clear"] = true


## On the track, and circling rivals.
func _touch_jellies(r: Dictionary) -> void:
	var node: Node3D = r["node"]
	var id := int(r["id"])
	var here := node.global_position
	for jelly: Dictionary in jellies.duplicate():
		if float(jelly["age"]) < float(jelly["lands"]) or (int(jelly["owner"]) == id and not bool(jelly["clear"])):
			continue
		if not JellyField.touches(here, maxf(0.0, node.ground_clear), jelly["pos"], jelly["up"]):
			continue
		if node.is_ice() or node.riding:
			_say_used(r, [jelly["n"]])
		elif node.can_be_hit():
			if node.zap():
				_say_sting(r, str(jelly["n"]), int(jelly["owner"]))
			elif node.blocked:
				_say_used(r, [jelly["n"]])
	if not node.can_be_hit():
		return
	for other: Dictionary in race.racers:
		var rival: Node3D = other["node"]
		if other == r or not rival.jelly_out or rival.uses <= 0 or bool(other["finished"]) \
				or race.clock - float(other.get("stung", -INF)) < jelly_again \
				or rival.global_position.distance_to(here) > 4.0:
			continue
		var place := _ring_place(rival, rival.global_position)
		for k in rival.uses:
			var point := JellyGuard.orbit_point(k, rival.uses, _ring_angle(), place[0], place[1], place[2], rival.size, JellyGuard.RADII[_kind_name(other)])
			if point.distance_to(here) < jelly_touch:
				other["stung"] = race.clock
				# with jellies of its own, each of them loses one: its own takes the hit
				if node.zap():
					_say_sting(r, "ring", int(other["id"]))
				return


func _say_sting(r: Dictionary, what: String, by: int) -> void:
	var n := _next(int(r["id"]))
	_send({"k": "sting", "id": int(r["id"]), "n": n, "what": what, "by": by})
	_stung(what, n, by, int(r["id"]))


func _stung(what: String, n: String, by: int, victim: int) -> void:
	if what == "ring":
		var r: Dictionary = race.racer(by)
		if not r.is_empty():
			r["stung"] = race.clock
			# the others see it go in the owner's next report
			if race.is_local(r) and r["node"].jelly_out:
				r["node"].spend_item()
	else:
		_gone([what])
	cheer_for(n if what == "ring" else what, by, victim)


## Our racer has used these up, without being hurt.
func _say_used(r: Dictionary, whats: Array) -> void:
	_send({"k": "used", "id": int(r["id"]), "n": _next(int(r["id"])), "whats": whats})
	_gone(whats)


func _draw_jellies() -> void:
	var angle := _ring_angle()
	for r: Dictionary in race.racers:
		var node: Node3D = r["node"]
		var guard: Node3D = r["guard"]
		var count: int = node.uses if node.jelly_out else 0
		var shown := int(r["shown"])
		guard.set_angle(angle)
		var place := _ring_place(node, node.get_global_transform_interpolated().origin)
		guard.place(place[0], place[1], place[2], node.velocity(), node.size, 0.0 if node.grounded else maxf(0.0, node.ground_clear))
		if count > shown:
			guard.show_count(count)
		elif shown - count == 1 or (race.phase == race.Phase.RACING and count < shown):
			for k in shown - count:
				guard.use_one(0)
		elif count < shown:
			guard.clear()
		r["shown"] = count


# ---------------------------------------------------------------- sharks

## Is this racer near enough the back? The last third still racing and well behind first, or
## last of two or three.
func _near_back(r: Dictionary) -> bool:
	if race.clock < shark_after or race.first_finish >= 0.0 or bool(r["finished"]):
		return false
	var most: float = -INF
	for other: Dictionary in race.racers:
		most = maxf(most, float(other["progress"]))
	if most > race.map.data.laps - shark_before_end or float(r["progress"]) > race.map.data.laps - shark_before_end:
		return false
	var count: int = race.racers.size()
	var few := count <= 3
	if count < 2 or int(r["place"]) <= count - (1 if few else ceili(count / 3.0)):
		return false
	return (most - float(r["progress"])) * race.map.data.lap_time >= (shark_gap_few if few else shark_gap)


## How many are held or being ridden, and any just given out that we haven't heard back about.
func _sharks_out() -> int:
	var out := 0
	for r: Dictionary in race.racers:
		if not bool(r["finished"]) and (str(r["node"].item) == "shark" or race.clock - float(r.get("shark_given", -INF)) < 1.5):
			out += 1
	return out


func shark_open(r: Dictionary) -> bool:
	return not r.is_empty() and race.clock < float(r.get("shark_until", -INF)) and _sharks_out() < shark_cap


func showing_for(bubble: Dictionary, clock: float, r: Dictionary) -> String:
	return Items.showing(bubble, clock, shark_open(r))


func _offer_sharks(delta: float) -> void:
	_offer_in -= delta
	if _offer_in > 0.0:
		return
	_offer_in = 0.5
	for r: Dictionary in race.racers:
		if _near_back(r):
			r["shark_until"] = race.clock + shark_keep


## Host: what a claim really gets. A bit of time is allowed for the connection.
func _allowed(r: Dictionary, bubble: Dictionary, item: String) -> String:
	if item != "shark" or str(bubble["set"]) != "":
		return item
	if race.clock < float(r.get("shark_until", -INF)) + clock_slack and _sharks_out() < shark_cap:
		r["shark_given"] = race.clock
		return item
	return Items.instead(bubble)


func _start_shark(r: Dictionary) -> bool:
	var node: Node3D = r["node"]
	if node.arc or node.edge_gap > -2.0 or r["at"].off or r["at"].missed or node.ground_clear > 3.0:
		return false
	r["late"] = 0.0
	r["ride_speed"] = node.get_speed()
	node.start_ride()
	return true


## Along the usual way, on the racing line, round what's in the way. Launches carry it as
## they do anyone, and race.gd still counts every gate and lap from where it is.
func _move_sharks(delta: float) -> void:
	for r: Dictionary in race.racers:
		var node: Node3D = r["node"]
		if not node.riding:
			r["rammed"] = {}
			continue
		if not race.is_local(r):
			continue
		var at: RefCounted = r["at"]
		node.ride_age += delta
		if bool(r["finished"]):
			node.end_ride()
			continue
		if at.launch >= 0:
			continue
		var done: bool = node.ride_age >= shark_most or (node.ride_age >= shark_least and (not node.ride_held or int(r["place"]) == 1))
		if done:
			r["late"] = float(r["late"]) + delta
			if _safe_to_stop(r) or float(r["late"]) > shark_late:
				node.end_ride()
				continue
		_drive_shark(r, delta)


func _safe_to_stop(r: Dictionary) -> bool:
	var at: RefCounted = r["at"]
	if at.off or at.missed or race.map.next_launch(at, shark_room).x >= 0.0 or race.map.wave_at(at.piece, at.s):
		return false
	if race.course != null and (race.course._near_ramp(at.s, 12.0) or race.course._near_break(at.s, 8.0)):
		return false
	race.map.obstacles_ahead(at.piece, at.s, at.route, shark_room, _blocks)
	for block in _blocks:
		if absf(block.z - at.lat) < race.map.data.blocks[int(block.x)].radius + 1.5:
			return false
	return true


func _drive_shark(r: Dictionary, delta: float) -> void:
	var node: Node3D = r["node"]
	var at: RefCounted = r["at"]
	var map: RefCounted = race.map
	var speed := float(r["ride_speed"])
	# as fast as the bends coming up allow
	var want := minf(shark_normal * shark_faster, shark_fastest)
	var bend := 0.0
	for k in 4:
		map.ahead(at.piece, at.s, at.route, speed * 0.25 * k, _spot)
		map.frame(_spot.piece, _spot.s, _frame)
		want = minf(want, maxf(shark_slowest, sqrt(shark_grip / maxf(absf(_frame.bend), 0.0001))))
		if k == 1:
			bend = _frame.bend
	speed = move_toward(speed, want, shark_accel * delta)
	r["ride_speed"] = speed
	map.frame(at.piece, at.s, _frame)
	var forward := _frame.forward
	map.ahead(at.piece, at.s, at.route, speed * delta, _spot)
	var step := forward * speed * delta
	if race.track == null or map.data.pieces[_spot.piece].launch < 0:
		var lat: float = race.inside(_spot.piece, _spot.s, map.best_line(_spot.piece, _spot.s))
		map.obstacles_ahead(_spot.piece, _spot.s, at.route, speed + 8.0, _blocks)
		for block in _blocks:
			var room: float = map.data.blocks[int(block.x)].radius + 2.0
			if absf(block.z - lat) < room:
				var left: float = race.inside(_spot.piece, _spot.s, block.z - room)
				var right: float = race.inside(_spot.piece, _spot.s, block.z + room)
				# the side it's on already, if there's room there
				var go_right: bool = at.lat >= block.z
				if absf((right if go_right else left) - block.z) < room - 0.5:
					go_right = not go_right
				lat = right if go_right else left
				break
		lat = move_toward(at.lat, lat, shark_across * delta)
		var to: Vector3 = map.surface_point(_spot.piece, _spot.s, lat) + map.normal(_spot.piece, _spot.s, lat) * Launch.BODY
		step = to - node.global_position
		# no sudden jumps up or down where the ground has a step
		var up := _frame.up
		var high := step.dot(up)
		step += up * (clampf(high, -shark_climb * delta, shark_climb * delta) - high)
	node.linear_velocity = (step / maxf(delta, 0.0001)).limit_length(shark_fastest + shark_climb)
	node.steer = clampf(bend * 30.0, -1.0, 1.0)


## A rival on a shark knocks us over, once for each ride.
func _touch_sharks(r: Dictionary) -> void:
	var node: Node3D = r["node"]
	for other: Dictionary in race.racers:
		if other == r or not other["node"].riding or bool(other["finished"]):
			continue
		var rammed: Dictionary = other.get("rammed", {})
		if not rammed.has(r["id"]) and node.can_be_hit() and other["node"].global_position.distance_to(node.global_position) < shark_touch:
			rammed[r["id"]] = true
			other["rammed"] = rammed
			if node.knock_over():
				_say_hurt(r, _next(int(r["id"])), int(other["id"]))


# ---------------------------------------------------------------- pufferfish

func _add_puffer(id: int, n: String, from: Vector3, to: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = Items.mesh("pufferfish")
	add_child(node)
	node.global_position = from
	puffers.append({"n": n, "owner": id, "from": from, "to": to, "age": 0.0, "node": node, "puffed": false})
	while puffers.size() > puff_cap:
		_remove_puffer(puffers[0])


func _remove_puffer(puffer: Dictionary) -> void:
	puffer["node"].queue_free()
	puffers.erase(puffer)


func _move_puffers(delta: float) -> void:
	for puffer: Dictionary in puffers.duplicate():
		puffer["age"] = float(puffer["age"]) + delta
		var age := float(puffer["age"])
		var node: MeshInstance3D = puffer["node"]
		if age < puff_flight:
			var t := age / puff_flight
			node.global_position = (puffer["from"] as Vector3).lerp(puffer["to"], t) + Vector3.UP * 4.0 * puff_arc * t * (1.0 - t)
		else:
			var t := clampf((age - puff_flight) / puff_time, 0.0, 1.0)
			# the shake goes on right through the swap, so the spikes don't just appear
			node.global_position = (puffer["to"] as Vector3) + Vector3(sin(age * 60.0), 0.4 * sin(age * 71.0), cos(age * 53.0)) * puff_shake * t
			if t < puff_swap:
				node.scale = Vector3.ONE.lerp(Items.PUFFED_SCALE, t / puff_swap)
			elif not bool(puffer["puffed"]):
				puffer["puffed"] = true
				node.mesh = Items.mesh(Items.PUFFED)
				node.scale = Vector3.ONE
		# a racer who is run here and is touching it sets it off for everyone
		for r: Dictionary in race.racers:
			if int(r["id"]) == int(puffer["owner"]) or bool(r["finished"]) or not race.is_local(r) or r["node"].safe_left > 0.0:
				continue
			if r["node"].global_position.distance_to(node.global_position) < puff_direct + 0.5:
				_send({"k": "burst", "id": int(r["id"]), "n": _next(int(r["id"])), "what": puffer["n"], "pos": _pack(node.global_position)})
				_burst(str(puffer["n"]), node.global_position)
				break
		if puffers.has(puffer) and age >= puff_flight + puff_time:
			_burst(str(puffer["n"]), puffer["to"])


func _shark_splash(point: Vector3, way: Vector3, _coming_out: bool, shark: Node3D) -> void:
	var rider: Object = shark.rider
	var mine: bool = is_instance_valid(rider) and rider.body.controls != null
	race.fx.burst("shark_splash", point, way, mine, "snow", Vector3.ZERO, 1.0, way, 1.0)


func _burst(what: String, at: Vector3) -> void:
	for puffer: Dictionary in puffers.duplicate():
		if str(puffer["n"]) != what:
			continue
		var by := int(puffer["owner"])
		_remove_puffer(puffer)
		_ring(at, Color(0.7, 0.92, 1.0), puff_radius, 0.35)
		add_child(spray(Items.SPIKE, burst_spikes, burst_time, at))
		add_child(spray(Items.DROP, burst_drops, burst_time, at))
		race.event.emit("puff_burst", {})
		for jelly: Dictionary in jellies.duplicate():
			if (jelly["pos"] as Vector3).distance_to(at) < puff_radius:
				_remove_jelly(jelly)
		for r: Dictionary in race.racers:
			if race.is_local(r) and not bool(r["finished"]) and r["node"].global_position.distance_to(at) < puff_radius and r["node"].knock_over():
				_say_hurt(r, what, by)


## A racer's player has gone: their pufferfish go too.
func clear_from(id: int) -> void:
	for puffer: Dictionary in puffers.duplicate():
		if int(puffer["owner"]) == id:
			_remove_puffer(puffer)


func clear_puffers() -> void:
	for puffer: Dictionary in puffers.duplicate():
		_remove_puffer(puffer)


# ---------------------------------------------------------------- effects

## Spikes or drops flying outward, pointing the way they go. Removes itself.
static func spray(id: String, amount: int, seconds: float, at: Vector3) -> CPUParticles3D:
	var out := CPUParticles3D.new()
	out.mesh = Items.mesh(id)
	out.amount = amount
	out.lifetime = seconds
	out.one_shot = true
	out.explosiveness = 1.0
	out.local_coords = false
	out.particle_flag_align_y = true
	out.direction = Vector3.UP
	out.spread = 85.0
	out.initial_velocity_min = 5.0
	out.initial_velocity_max = 10.0
	out.gravity = Vector3(0, -12, 0)
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.position = at
	out.emitting = true
	out.finished.connect(out.queue_free)
	return out


func _ring(at: Vector3, color: Color, reach: float, seconds: float) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.0
	torus.rings = 32
	torus.ring_segments = 5
	var node := MeshInstance3D.new()
	node.mesh = torus
	node.material_override = _ring_material(color)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.global_position = at
	_effects.append({"node": node, "age": 0.0, "time": seconds, "reach": reach, "to": null})


static var _ring_materials := {}

static func _ring_material(color: Color) -> StandardMaterial3D:
	if not _ring_materials.has(color):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		_ring_materials[color] = material
	return _ring_materials[color]


func _fly(item: String, from: Vector3, to: Node3D, size: float) -> void:
	var node: Node3D
	if item == "shark":
		node = SharkRide.item()
	else:
		var shown := MeshInstance3D.new()
		shown.mesh = Items.mesh(item)
		shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node = shown
	add_child(node)
	node.global_position = from
	_effects.append({"node": node, "age": 0.0, "time": fly_time, "reach": size, "to": to, "from": from})


func _draw_effects(delta: float) -> void:
	for effect: Dictionary in _effects.duplicate():
		effect["age"] = float(effect["age"]) + delta
		var t := clampf(float(effect["age"]) / float(effect["time"]), 0.0, 1.0)
		var node: Node3D = effect["node"]
		if effect["to"] == null:
			node.scale = Vector3(1.0, 1.0, 1.0) * maxf(0.05, t * float(effect["reach"]))
			node.scale.y = maxf(0.05, (1.0 - t) * 2.0)
		elif is_instance_valid(effect["to"]):
			node.global_position = (effect["from"] as Vector3).lerp((effect["to"] as Node3D).get_global_transform_interpolated().origin, t * t)
			node.scale = Vector3.ONE * float(effect["reach"]) * maxf(0.05, 1.0 - t * 0.7)
		if t >= 1.0:
			node.queue_free()
			_effects.erase(effect)
