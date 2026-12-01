extends "res://tests/yard_test.gd"
## Items, on the same small map as yard_test.gd: what bubbles show, every item, effects that
## overlap, and a host and a guest side by side with their messages passed by hand.
##
##     godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s res://tests/items_test.gd

const Items := preload("res://scripts/items.gd")
const Looks := preload("res://scripts/looks.gd")

var heard: Array = []


func _run() -> void:
	await process_frame
	course = Course.new()
	root.add_child(course)
	course.build("yard", YARD)
	hands = Hands.new()
	root.add_child(hands)
	cam = ChaseCam.new()
	root.add_child(cam)
	cam.make_current()
	_orders()
	await _bubbles()
	await _uses()
	await _small_and_ice()
	await _puffer()
	await _online()
	print("ITEMS: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed > 0 else 0)


## A race under way, nobody driving but the player; the rest stand about `apart` up the hill.
func begin(count: int) -> void:
	new_race(count)
	for r: Dictionary in race.racers:
		if r["node"].brain != null:
			r["node"].brain.queue_free()
			r["node"].brain = null
	race.start_countdown(0.05)
	await frames(10)
	heard = []
	race.event.connect(func(kind: String, data: Dictionary) -> void: heard.append([kind, data]))


func told(kind: String) -> Array:
	return heard.filter(func(e: Array) -> bool: return e[0] == "item_msg" and str(e[1].get("k", "")) == kind)


func put_racer(r: Dictionary, spot: float, lat := 0.0, speed := 0.0, up := 0.0) -> void:
	var s: float = course.start_s + spot
	r["node"].place(Transform3D(Basis.looking_at(course.forward_at(s), Vector3.UP), course.surface_point(s, lat, 0.72 + up)), speed)
	if speed <= 0.0 and course.walkable(course.index_at(s)):
		r["node"].stand()
	r["index"] = course.index_at(s)
	r["node"].safe_left = 0.0


func press_item() -> void:
	node.did.emit("use")


func _orders() -> void:
	var rng := RandomNumberGenerator.new()
	var again := RandomNumberGenerator.new()
	rng.seed = 5
	again.seed = 5
	check("the same seed gives the same order", Items.order(rng, true) == Items.order(again, true))
	var counts := {}
	var doubles := 0
	for k in 100:
		var order := Items.order(rng, true)
		for i in order.size():
			counts[order[i]] = int(counts.get(order[i], 0)) + 1
			if order[i] == order[i - 1]:
				doubles += 1
	check("strong items come up once, pufferfish twice, the rest four times, none twice running", counts["shrimp"] == 100 and counts["crystal"] == 100 and counts["pufferfish"] == 200 and counts["mackerel"] == 400 and doubles == 0, "%s, %d doubles" % [counts, doubles])
	var bubble := {"set": "", "order": Items.order(rng, true), "phase": 0.0}
	bubble["round"] = Items.round_time(bubble["order"])
	var time := {}
	for k in 20000:
		var id := Items.showing(bubble, k * 0.01)
		time[id] = float(time.get(id, 0.0)) + 0.01
	check("over a long run each shows for its share", absf(time["shrimp"] / time["mackerel"] - 0.125) < 0.03 and absf(time["pufferfish"] / time["mackerel"] - 0.5) < 0.08, str(time))
	var edge: float = Items.TABLE[bubble["order"][0]]["turn"]
	check("it changes exactly on time", Items.showing(bubble, edge - 0.001) == bubble["order"][0] and Items.showing(bubble, edge + 0.001) == bubble["order"][1])
	var fixed := {"set": "crystal", "order": [], "phase": 0.0, "round": 1.0}
	var steady := true
	for k in 500:
		steady = steady and Items.showing(fixed, k * 0.13) == "crystal"
	check("a set spot never changes", steady and not Items.could_show(fixed, "shrimp", 10.0, 1.5))
	var missing: Array = Items.IDS.filter(func(id: String) -> bool: return Items.icon(id) == null or Items.mesh(id) == null)
	check("every item has its model and icon", missing.is_empty(), str(missing))


func _bubbles() -> void:
	await begin(2)
	var first_s := INF
	for b: Dictionary in race.items.bubbles:
		first_s = minf(first_s, float(b["s"]))
	var weak := true
	for b: Dictionary in race.items.bubbles:
		if float(b["s"]) < first_s + 1.0:
			weak = weak and not b["order"].has("shrimp") and not b["order"].has("crystal")
	check("no strong items in the first row", weak)
	var bubble: Dictionary = race.items.bubbles[1]
	var spot: float = float(bubble["s"]) - course.start_s
	put_racer(race.racers[1], spot + 40.0)
	put_racer(row, spot - 4.0, float(bubble["lat"]))
	var want := ""
	hands.stick = Vector2(0, -1)
	hands.view = course.forward_at(float(bubble["s"]))
	for i in 240:
		want = Items.showing(bubble, race.clock)
		await physics_frame
		if node.item != "":
			break
	hands.stick = Vector2.ZERO
	check("running through one gives the item it was showing", node.item == want and node.uses == int(Items.TABLE[want]["uses"]), "%s, %s" % [node.item, want])
	check("it popped once, and is away", bool(bubble.get("away", false)) and not race.items.ready_at(bubble) and heard.filter(func(e: Array) -> bool: return e[0] == "item_pop").size() == 1)
	var other: Dictionary = race.items.bubbles[2]
	var held: String = node.item
	put_racer(row, float(other["s"]) - course.start_s - 2.6, float(other["lat"]))
	hands.stick = Vector2(0, -1)
	await frames(60)
	hands.stick = Vector2.ZERO
	check("hands full: nothing popped or changed", node.item == held and race.items.ready_at(other))
	put_racer(row, float(other["s"]) - course.start_s - 8.0, float(other["lat"]), 14.0)
	other["passed"].clear()
	var wobbled := 0.0
	for i in 60:
		await physics_frame
		wobbled = maxf(wobbled, float(other["film"]._kick))
	check("rushing past one with hands full makes it wobble", wobbled > 0.6, "%.2f" % wobbled)
	var away: float = race.clock
	for i in 60 * 6:
		await physics_frame
		if race.items.ready_at(bubble):
			break
	check("back after its wait, in step with the clock", float(bubble["back_at"]) - away < race.items.wait_usual + 0.1 and race.items.ready_at(bubble))
	# a strong item keeps its bubble away for longer
	var strong: Dictionary = race.items.bubbles[5]
	strong["set"] = "shrimp"
	node.item = ""
	node.uses = 0
	put_racer(row, float(strong["s"]) - course.start_s, float(strong["lat"]))
	await frames(20)
	check("a strong item's bubble stays away longer", node.item == "shrimp" and float(strong["back_at"]) - race.clock > 20.0, node.item)


func _uses() -> void:
	await begin(2)
	var rival: Dictionary = race.racers[1]
	put_racer(rival, 10.0)
	put_racer(row, 205.0, 0.0, 10.0)
	await frames(10)
	node.give_item("mackerel", 1)
	var before: float = node.get_speed()
	press_item()
	await frames(30)
	check("mackerel: one dash, then empty-handed", node.item == "" and node.get_speed() > before + 4.0, "%.1f then %.1f m/s" % [before, node.get_speed()])
	put_racer(row, 205.0, 0.0, 10.0)
	node.give_item("sardines", 3)
	var counts: Array = []
	for k in 3:
		press_item()
		counts.append(node.uses)
		await frames(4)
	check("sardines: three, one at a time", counts == [2, 1, 0] and node.item == "" and node.get_speed() <= node.boost_max_speed, str(counts))
	put_racer(row, HALFWAY)
	await frames(5)
	node.give_item("mackerel", 1)
	hands.stick = Vector2(0, -1)
	await frames(10)
	press_item()
	await frames(20)
	check("on foot, a dash is a burst of running", node.on_foot and flat_speed() > 4.5, "%.1f m/s" % flat_speed())
	hands.stick = Vector2.ZERO

	# squid
	put_racer(row, 205.0, 0.0, 10.0, 4.0)
	node.air_time = 0.3
	await frames(3)
	node.give_item("squid", 1)
	press_item()
	var kept: bool = node.item == "squid"
	put_racer(row, 205.0, 0.0, 10.0)
	await frames(5)
	press_item()
	check("squid waits for the ground, then drops one slick", kept and node.item == "" and race.items.slicks.size() == 1)
	var slick: Dictionary = race.items.slicks[0]
	node.global_position = node.global_position
	await frames(3)
	check("it doesn't get its owner straight away", node.stunned <= 0.0)
	await frames(60)
	check("once its owner has been clear of it, it can", bool(slick["clear"]))
	rival["node"].spin_out()
	await frames(5)
	rival["node"].safe_left = 0.0
	rival["node"].stunned = 0.0
	var where: Dictionary = course.where(slick["pos"])
	put_racer(rival, float(where["s"]) - course.start_s, float(where["lat"]))
	heard = []
	await frames(8)
	check("a rival on it goes down once, it's gone, and its owner cheers", rival["node"].stunned > 0.0 and race.items.slicks.is_empty() and told("hurt").size() == 1 and node.cheer_left > 0.0)
	node.cheer_left = 0.0
	race.items.cheer_for(str(slick["n"]), node.racer_id, int(rival["id"]))
	check("only one cheer for it", node.cheer_left <= 0.0)
	for k in race.items.slick_cap + 4:
		race.items._add_slick(1, "cap%d" % k, course.surface_point(course.start_s + 220.0 + k, 0.0))
	check("no more slicks than the cap", race.items.slicks.size() == race.items.slick_cap)
	for s: Dictionary in race.items.slicks:
		s["age"] = race.items.slick_life - 0.1
	put_racer(row, 10.0)
	await frames(15)
	check("slicks clear themselves", race.items.slicks.is_empty())

	# the snowball, and one that can't be used
	put_racer(rival, 230.0)
	put_racer(row, 205.0, 0.0, 8.0)
	await frames(3)
	node.give_item("snowball", 1)
	node.cheer_left = 0.0
	press_item()
	for i in 90:
		await physics_frame
		if rival["node"].stunned > 0.0:
			break
	check("the snowball is thrown ahead, hits, and its thrower cheers", node.item == "" and rival["node"].stunned > 0.0 and node.cheer_left > 0.0)
	await frames(100)
	node.give_item("mackerel", 1)
	put_racer(row, 205.0, 0.0, 8.0)
	node.spin_out()
	hands.held = false
	await frames(2)
	var during: bool = node.stunned > 0.0 and node.item == "mackerel"
	check("nothing is used while down", during)
	await frames(100)


func _small_and_ice() -> void:
	await begin(3)
	var a: Dictionary = race.racers[1]
	var b: Dictionary = race.racers[2]
	put_racer(row, HALFWAY)
	put_racer(a, 205.0, 0.0, 8.0)
	put_racer(b, 215.0, 5.5, 8.0)
	b["node"].turn_to_ice(6.0)
	await frames(3)
	node.give_item("shrimp", 1)
	press_item()
	await frames(2)
	check("shrimp: the others shrink, but not the ice one or the user", a["node"].small_left > 3.0 and b["node"].small_left <= 0.0 and node.small_left <= 0.0 and node.item == "")
	check("its user cheers, and nobody tumbles", node.cheer_left > 0.0 and a["node"].stunned <= 0.0 and a["node"].safe_left <= 0.0)
	await frames(25)
	check("drawn at half size, lying on the ground", absf(a["node"].size - 0.5) < 0.02 and absf(a["node"].look.pivot.global_basis.get_scale().x - 0.5) < 0.03)
	var first_left: float = a["node"].small_left
	node.give_item("shrimp", 1)
	heard = []
	press_item()
	await frames(2)
	check("too soon: refused, and still held", node.item == "shrimp" and race.items.shrink_wait() > 15.0 and told("shrink").is_empty() and node.asked_shrink == "" and a["node"].small_left < first_left)
	a["node"].shrink(9.0)
	check("a small one gets no longer", a["node"].small_left < 4.0)
	a["node"].turn_to_ice(6.0)
	await frames(30)
	check("small, then ice: back to full size", a["node"].small_left <= 0.0 and absf(a["node"].size - 1.0) < 0.02 and a["node"].is_ice())
	a["node"].shrink(4.0)
	check("ice, then shrimp: nothing", a["node"].small_left <= 0.0)

	# ice against everything
	put_racer(a, 205.0, 0.0, 8.0)
	a["node"].turn_to_ice(6.0)
	var held_off: bool = not a["node"].spin_out() and not a["node"].knock_over()
	race.items._add_slick(0, "ice", a["node"].global_position)
	race.items.slicks[0]["clear"] = true
	await frames(4)
	check("ice: hits, blasts and slicks do nothing, and the slick stays", held_off and a["node"].stunned <= 0.0 and race.items.slicks.size() == 1)
	race.items._remove_slick(race.items.slicks[0])
	put_racer(a, 97.0, 0.0, 14.0)
	a["node"].on_butt = true
	a["node"]._belly_left = 5.0
	await frames(30)
	check("ice: a hard bump does nothing", not a["node"].tumbling and a["node"].stunned <= 0.0)
	put_racer(a, 205.0, 0.0)
	a["node"].turn_to_ice(6.0)
	put_racer(b, 205.6, 0.6)
	b["node"].ice_left = 0.0
	await frames(3)
	check("a racer touching an ice one tumbles", b["node"].tumbling)
	for pose: String in ["foot", "butt", "belly"]:
		put_racer(b, HALFWAY if pose == "foot" else 225.0, 3.0, 0.0 if pose == "foot" else 8.0)
		b["node"].stunned = 0.0
		b["node"].tumbling = false
		b["node"].on_butt = pose == "butt"
		await frames(3)
		b["node"].turn_to_ice(0.4)
		await frames(3)
		var iced: Node3D = b["node"].look.model.get_node("penguin_rig/Skeleton3D")
		var body_ice: bool = iced.get_node("penguin").material_override == Items.ice(true) and iced.get_node("scarf").material_override == Items.ice(false)
		await frames(40)
		var clear := true
		for mesh: GeometryInstance3D in iced.find_children("*", "MeshInstance3D", false):
			clear = clear and mesh.material_override == null
		var colour: String = iced.get_node("penguin").get_surface_override_material(0).albedo_texture.resource_path
		check("ice ends on the %s: still so, in its own colours and clothes" % pose, body_ice and clear and not b["node"].is_ice() and iced.get_node("scarf").visible and colour.contains("penguin_penguin_albedo") and (b["node"].on_foot == (pose == "foot")) and (b["node"].on_butt == (pose == "butt")), "on foot %s, butt %s" % [b["node"].on_foot, b["node"].on_butt])

	# growing back by the wall, in the air and on foot
	var sound := true
	for c: Array in [[205.0, 7.4, 8.0, 0.0], [205.0, -7.4, 8.0, 0.0], [205.0, 0.0, 8.0, 3.0], [HALFWAY, 7.6, 0.0, 0.0]]:
		put_racer(a, c[0], c[1], c[2], c[3])
		a["node"].ice_left = 0.0
		await frames(2)
		a["node"].shrink(0.5)
		await frames(70)
		var at_place: Dictionary = course.where(a["node"].global_position)
		sound = sound and absf(a["node"].size - 1.0) < 0.01 and float(at_place["height"]) > course.profile(float(at_place["lat"]), course.flatness[int(at_place["index"])]) + 0.3 and absf(float(at_place["lat"])) < course.half_width + 1.5
	check("growing back by the walls, in the air and on foot leaves nobody in the ground", sound)
	put_racer(a, 205.0, 0.0, 8.0)
	a["node"].spin_out()
	a["node"].shrink(1.0)
	await frames(10)
	check("a hit and then a shrimp: it is protected, so it stays its size", a["node"].stunned > 0.0 and a["node"].small_left <= 0.0)
	await frames(90)


func _puffer() -> void:
	await begin(4)
	var near: Dictionary = race.racers[1]
	var edge_in: Dictionary = race.racers[2]
	var edge_out: Dictionary = race.racers[3]
	put_racer(row, 205.0, 0.0, 2.0)
	put_racer(near, 10.0)
	await frames(3)
	node.give_item("pufferfish", 1)
	press_item()
	check("pufferfish: tossed, and gone from the hand", node.item == "" and race.items.puffers.size() == 1)
	var puffer: Dictionary = race.items.puffers[0]
	var to: Vector3 = puffer["to"]
	check("it lands a short way ahead on the track", node.global_position.distance_to(to) > 10.0 and node.global_position.distance_to(to) < 22.0)
	var jump := 0.0
	var was := 0.0
	var swapped := false
	while race.items.puffers.has(puffer) and float(puffer["age"]) < race.items.puff_flight + race.items.puff_time - 0.06:
		var body: MeshInstance3D = puffer["node"]
		var wide: float = body.mesh.get_aabb().size.x * body.scale.x
		if float(puffer["age"]) > race.items.puff_flight + 0.1:
			if was > 0.0:
				jump = maxf(jump, absf(wide - was) / was)
			was = wide
		swapped = swapped or bool(puffer["puffed"])
		await physics_frame
	check("it grows and changes to the big model without a jump in size", swapped and jump < 0.12, "%.0f%%" % (jump * 100.0))
	for c: Array in [[near, 0.0], [edge_in, 3.5], [edge_out, 4.9]]:
		c[0]["node"].place(Transform3D(Basis.IDENTITY, to + Vector3.UP * 0.5 + course.rights[course.locate(to)] * float(c[1])), 0.0)
		c[0]["node"].safe_left = 0.0
		c[0]["index"] = course.locate(to)
	put_racer(row, 10.0)
	node.cheer_left = 0.0
	heard = []
	await frames(10)
	check("the blast gets those within reach and nobody further", near["node"].tumbling and edge_in["node"].tumbling and not edge_out["node"].tumbling and race.items.puffers.is_empty(), "%s %s %s" % [near["node"].tumbling, edge_in["node"].tumbling, edge_out["node"].tumbling])
	check("one cheer for it", node.cheer_left > 0.0 and told("hurt").size() == 2, "%d hurt" % told("hurt").size())

	# its own thrower, and a direct hit
	put_racer(near, 10.0)
	put_racer(edge_in, 14.0)
	put_racer(edge_out, 18.0)
	put_racer(row, HALFWAY)
	await frames(5)
	node.cheer_left = 0.0
	race.items._add_puffer(node.racer_id, "own", node.global_position, node.global_position + Vector3(1.5, -0.3, 0.0))
	await frames(int(60.0 * (race.items.puff_flight + race.items.puff_time)) + 6)
	check("it gets its own thrower, who doesn't cheer", node.tumbling and node.cheer_left <= 0.0)
	await frames(140)
	put_racer(near, HALFWAY + 6.0)
	await frames(3)
	heard = []
	race.items._add_puffer(node.racer_id, "direct", near["node"].global_position + Vector3(0, 3.0, 0), near["node"].global_position)
	for i in 40:
		await physics_frame
		if race.items.puffers.is_empty():
			break
	check("a direct hit sets it off at once", near["node"].tumbling and race.items.puffers.is_empty() and told("burst").size() == 1, "tumbling %s, %d left, %d bursts, safe %.1f, stunned %.1f" % [near["node"].tumbling, race.items.puffers.size(), told("burst").size(), near["node"].safe_left, near["node"].stunned])
	for k in race.items.puff_cap + 3:
		race.items._add_puffer(0, "cap%d" % k, Vector3(0, 500, 0), Vector3(0, 500, 0))
	check("no more pufferfish than the cap", race.items.puffers.size() == race.items.puff_cap)
	race.items.clear_from(0)
	check("they go when their thrower leaves", race.items.puffers.is_empty())


## A host's race and a guest's race of the same two players, with messages passed by hand.
func _online() -> void:
	race.free()
	race = null
	var both: Array = []
	var out_box: Array = [[], []]
	for side in 2:
		var one: Node = Race.new()
		root.add_child(one)
		var grid: Array = []
		for i in 2:
			grid.append({"id": i, "seat": i, "name": "P%d" % i, "skin": "l_0_0_1", "bot": false})
		one.setup(course, grid, side, side == 0, false, "normal", hands)
		one.event.connect(func(kind: String, data: Dictionary) -> void:
			if kind == "item_msg":
				out_box[side].append(JSON.parse_string(JSON.stringify(data))))
		one.phase = one.Phase.RACING
		both.append(one)
	var host: Node = both[0]
	var guest: Node = both[1]
	host.clock = 30.0
	for r: Dictionary in host.racers:
		r["node"].set_locked(false)
	for r: Dictionary in guest.racers:
		r["node"].set_locked(false)

	# clocks 0.4 s apart, and both reach one bubble near a swap
	var bubble: Dictionary = host.items.bubbles[5]
	var t := 30.0
	while Items.showing(bubble, t) == Items.showing(bubble, t + 0.02):
		t += 0.02
	host.clock = t + 0.1
	guest.clock = t - 0.3
	var host_saw := Items.showing(host.items.bubbles[5], host.clock)
	var guest_saw := Items.showing(guest.items.bubbles[5], guest.clock)
	guest.items._claim(guest.mine(), 5)
	var guest_node: Node3D = guest.mine()["node"]
	check("the guest can't use what isn't confirmed", guest_node.item == "" and guest.items.pending.size() == 1 and not guest.items.use(guest.mine()))
	for m: Dictionary in out_box[1]:
		host.items.receive(m)
	host.items._claim(host.mine(), 5)
	for m: Dictionary in out_box[0]:
		guest.items.receive(m)
	check("near a swap, the guest asked first and keeps what it saw", host_saw != guest_saw and guest_node.item == guest_saw and host.mine()["node"].item == "", "guest saw %s, host saw %s" % [guest_saw, host_saw])
	check("popped once on each copy", bool(host.items.bubbles[5]["away"]) and bool(guest.items.bubbles[5]["away"]) and host.items.pending.is_empty() and guest.items.pending.is_empty())
	var old: Array = out_box[0].duplicate()
	guest_node.item = ""
	guest_node.uses = 0
	for m: Dictionary in old:
		guest.items.receive(m)
	check("the same answer arriving again gives nothing more", guest_node.item == "")

	# the host first, then the guest: the guest's is taken back
	out_box[0].clear()
	out_box[1].clear()
	guest.items._claim(guest.mine(), 6)
	host.items._claim(host.mine(), 6)
	for m: Dictionary in out_box[1]:
		host.items.receive(m)
	for m: Dictionary in out_box[0]:
		guest.items.receive(m)
	check("the host was first: one owner, and the guest's is taken back", host.mine()["node"].item != "" and guest_node.item == "" and guest.items.pending.is_empty())

	# a claim that couldn't have been showing
	out_box[0].clear()
	host.items.receive({"k": "want", "id": 1, "b": 7, "item": "nonsense", "n": "1.1.900"})
	check("an item it couldn't have shown is refused", out_box[0].size() == 1 and out_box[0][0]["k"] == "no")

	# the host goes while the guest waits
	out_box[0].clear()
	out_box[1].clear()
	guest.items._claim(guest.mine(), 4)
	var waiting: Dictionary = guest.items.pending[1].duplicate()
	guest.is_host = true
	guest.items.host_changed()
	check("the host left first: the guest, now host, still gets it", guest_node.item == waiting["item"] and guest.items.pending.is_empty())
	guest.is_host = false

	# a new host gives a claim that was already granted the same answer
	out_box[1].clear()
	guest.is_host = true
	guest.items.receive({"k": "want", "id": 1, "b": 4, "item": waiting["item"], "n": waiting["n"]})
	check("asked again after a change of host: the same answer", out_box[1].size() == 1 and out_box[1][0]["k"] == "got")
	guest.is_host = false

	# two shrimps at once: one counts
	out_box[0].clear()
	out_box[1].clear()
	host.mine()["node"].give_item("shrimp", 1)
	guest_node.give_item("shrimp", 1)
	guest.items.use(guest.mine())
	host.items.use(host.mine())
	for m: Dictionary in out_box[1]:
		host.items.receive(m)
	for m: Dictionary in out_box[0]:
		guest.items.receive(m)
	check("two shrimps together: the host's counts, the guest keeps theirs", host.mine()["node"].item == "" and guest_node.item == "shrimp" and guest_node.asked_shrink == "" and guest_node.small_left > 3.0)
	check("both copies know how long until the next", absf(host.items.shrink_wait() - 20.0) < 1.0 and absf(guest.items.shrink_wait() - 20.0) < 1.0)
	guest_node.small_left = 0.0
	for m: Dictionary in out_box[0]:
		guest.items.receive(m)
	check("a late copy of it doesn't bring it back", guest_node.small_left <= 0.0)

	# a slick from one copy, hit on the other
	out_box[0].clear()
	out_box[1].clear()
	var spot: Vector3 = course.surface_point(course.start_s + 205.0, 0.0)
	host.items._send({"k": "slick", "id": 0, "n": "0.0.950", "pos": host.items._pack(spot)})
	host.items._add_slick(0, "0.0.950", spot)
	for m: Dictionary in out_box[0]:
		guest.items.receive(m)
	guest.items.slicks[0]["clear"] = true
	var matched: bool = guest.items.slicks[0]["pos"].distance_to(host.items.slicks[0]["pos"]) < 0.1
	guest_node.place(Transform3D(Basis.IDENTITY, spot + Vector3.UP * 0.72), 0.0)
	guest_node.safe_left = 0.0
	guest.mine()["index"] = course.locate(spot)
	for i in 10:
		await physics_frame
		guest_node.grounded = true
		guest.items._touch_slicks(guest.mine())
		if guest_node.stunned > 0.0:
			break
	for m: Dictionary in out_box[1]:
		host.items.receive(m)
	check("a slick dropped on one copy gets a racer on the other, and goes from both", matched and guest_node.stunned > 0.0 and host.items.slicks.is_empty() and guest.items.slicks.is_empty())
	check("and its owner cheers", host.mine()["node"].cheer_left > 0.0)

	# what the state packet carries
	var sender: Node3D = guest_node
	var shown: Node3D = host.racers[1]["node"]
	sender.stunned = 0.0
	sender.small_left = 0.0
	sender.give_item("sardines", 3)
	sender.spend_item()
	sender.turn_to_ice(0.6)
	sender.trick = 2
	sender.on_butt = true
	shown.net_update(sender.global_position, Vector3.ZERO, sender.net_flags(), sender.net_moves(), sender.net_extra(), sender.net_held(), sender.net_safe())
	check("the other copy is told the item, the uses, ice about to end, the trick and the pose", shown.item == "sardines" and shown.uses == 2 and shown.ice_left > 0.0 and shown.ice_left < shown.ice_warning and shown._net_trick == 2 and shown.on_butt)
	sender.ice_left = 0.0
	sender.safe_left = 0.0
	sender.shrink(2.0)
	shown.net_update(sender.global_position, Vector3.ZERO, sender.net_flags(), sender.net_moves(), sender.net_extra(), sender.net_held(), sender.net_safe())
	check("and then small, not ice", shown.small_left > 0.0 and not shown.is_ice())
	host.free()
	guest.free()
