extends "res://tests/items_test.gd"
## Being protected after a hit, and the flash that shows it, on the same small map:
##
##     godot --headless --audio-driver Dummy --fixed-fps 60 --path . -s res://tests/flash_test.gd

const Look := preload("res://scripts/penguin_look.gd")

## Whether flashing and being protected ever disagreed, while `watch` was on.
var mixed_up: Array = []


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
	await _each_hit()
	await _blocked()
	await _special()
	await _rate()
	await _between_copies()
	print("FLASH: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(1 if failed > 0 else 0)


## Steps on, checking every step that it flashes exactly when it's protected (and not ice).
func steps(r: Dictionary, n: int) -> void:
	for i in n:
		await physics_frame
		var p: Node3D = r["node"]
		var should: bool = p.safe_left > 0.0 and not p.is_ice()
		# what it wears is set at the end of its own step: look at the step just done
		await process_frame
		if (p.look._worn == "flash") != (p.safe_left > 0.0 and not p.is_ice()) and (p.look._worn == "flash") != should:
			mixed_up.append("%.2f s left, wearing '%s'" % [p.safe_left, p.look._worn])


func pose(r: Dictionary, which: String) -> void:
	put_racer(r, HALFWAY if which == "foot" else 205.0, 0.0, 0.0 if which == "foot" else 8.0)
	r["node"].stunned = 0.0
	r["node"].tumbling = false
	r["node"].ice_left = 0.0
	r["node"].small_left = 0.0
	r["node"].on_butt = which == "butt"
	await frames(4)


## Tries each kind of damage on a racer where it is. Says which ones worked.
func hurt_with(r: Dictionary, kind: String) -> bool:
	var p: Node3D = r["node"]
	var before: bool = p.stunned > 0.0
	var was: float = p.safe_left
	match kind:
		"spin":
			return p.spin_out()
		"blast":
			return p.knock_over()
		"slick":
			race.items._add_slick(0, "s%d" % Engine.get_physics_frames(), p.global_position)
			race.items.slicks[-1]["clear"] = true
			p.grounded = true
			race.items._touch_slicks(r)
		"ice":
			var other: Node3D = race.racers[2]["node"]
			other.global_position = p.global_position + Vector3(0.6, 0.0, 0.0)
			other.ice_left = 1.0
			race.items._touch_ice(r)
			other.ice_left = 0.0
	return p.safe_left > was or (p.stunned > 0.0 and not before)


func _each_hit() -> void:
	await begin(3)
	var r: Dictionary = race.racers[1]
	put_racer(race.racers[2], 20.0)
	for which: String in ["foot", "butt", "belly"]:
		for kind: String in ["spin", "blast", "slick", "ice"]:
			await pose(r, which)
			r["node"].safe_left = 0.0
			for slick: Dictionary in race.items.slicks.duplicate():
				race.items._remove_slick(slick)
			var worked := hurt_with(r, kind)
			put_racer_away()
			await steps(r, 2)
			var at_once: bool = r["node"].look._worn == "flash"
			var whole: float = r["node"].safe_left
			var down := 0
			while r["node"].stunned > 0.0 and down < 120:
				await steps(r, 1)
				down += 1
			var after: float = r["node"].safe_left
			var left := 0
			while r["node"].safe_left > 0.0 and left < 200:
				await steps(r, 1)
				left += 1
			await steps(r, 2)
			check("%s on its %s: flashes from the hit, through being down, and 2 s more" % [kind, which], worked and at_once and absf(after - 2.0) < 0.08 and r["node"].look._worn == "" and r["node"].look.flash == 0.0, "%.2f s in all, %.2f s after" % [whole, after])
	check("it flashes exactly when it's protected, every step", mixed_up.is_empty(), str(mixed_up.slice(0, 3)))
	# a hard bump, and a snowman
	await pose(r, "butt")
	put_racer(r, 97.0, 0.0, 14.0)
	r["node"].on_butt = true
	r["node"]._belly_left = 5.0
	for i in 40:
		await physics_frame
		if r["node"].tumbling:
			break
	check("a hard bump protects and flashes too", r["node"].tumbling and r["node"].safe_left > 2.0)
	# botched trick
	await frames(220)
	put_racer(r, 205.0, 0.0, 8.0)
	r["node"].flip_angle = 2.5
	r["node"]._hold = "flip"
	r["node"].air_time = 0.8
	r["node"]._jumped = true
	r["node"]._land()
	await frames(2)
	check("so does a botched trick", r["node"].tumbling and r["node"].safe_left > 2.0 and r["node"].look._worn == "flash")
	# the countdown spin-out doesn't
	await begin(2)
	new_race(1)
	race.start_countdown(2.5)
	hands.held = true
	while race.phase != race.Phase.RACING:
		await physics_frame
	await frames(5)
	check("the spin-out from the countdown doesn't", node.stunned > 0.0 and node.safe_left <= 0.0 and node.look._worn == "")
	hands.held = false


func put_racer_away() -> void:
	put_racer(race.racers[2], 20.0)


func _blocked() -> void:
	await begin(3)
	var r: Dictionary = race.racers[1]
	var p: Node3D = r["node"]
	put_racer(race.racers[2], 20.0)
	for moment: float in [1.5, 0.5, 0.02]:
		var let_in: Array = []
		var kept := false
		for kind: String in ["spin", "blast", "slick", "ice"]:
			await pose(r, "belly")
			p.safe_left = moment
			if hurt_with(r, kind):
				let_in.append(kind)
			# counted at once, and cleared: the next one would be put down on it unprotected
			if kind == "slick":
				kept = race.items.slicks.size() == 1
				race.items._remove_slick(race.items.slicks[0])
			put_racer_away()
		check("with %.2f s left nothing gets through, and slicks aren't used up" % moment, let_in.is_empty() and kept, str(let_in))
		for slick: Dictionary in race.items.slicks.duplicate():
			race.items._remove_slick(slick)
	var still: Array = []
	for kind: String in ["spin", "blast", "slick", "ice"]:
		await pose(r, "belly")
		p.safe_left = 0.0
		if not hurt_with(r, kind):
			still.append(kind)
		put_racer_away()
		for slick: Dictionary in race.items.slicks.duplicate():
			race.items._remove_slick(slick)
	check("the moment it ends, everything works again", still.is_empty(), str(still))

	# a snowball passes through; a pufferfish waits for its timer; nobody cheers
	await frames(240)
	put_racer(r, 230.0)
	p.safe_left = 5.0
	put_racer(row, 205.0, 0.0, 6.0)
	await frames(3)
	node.cheer_left = 0.0
	node.give_item("snowball", 1)
	press_item()

	var passed := false
	for i in 60:
		await physics_frame
		p.safe_left = 5.0
		if race._balls.is_empty():
			break
		if float(race._balls[0]["s"]) > float(r["s"]) + 4.0:
			passed = true
			break
	check("a snowball passes through a flashing racer", passed and p.stunned <= 0.0 and node.cheer_left <= 0.0)
	put_racer(r, HALFWAY)
	p.safe_left = 5.0
	race.items._add_puffer(node.racer_id, "wait", p.global_position + Vector3.UP, p.global_position)
	var early := false
	for i in int(60.0 * (race.items.puff_flight + race.items.puff_time)) - 4:
		await physics_frame
		p.safe_left = 5.0
		early = early or race.items.puffers.is_empty()
	for i in 12:
		await physics_frame
		p.safe_left = 5.0
	check("a pufferfish bursts on its timer, and spares a flashing racer", not early and race.items.puffers.is_empty() and p.stunned <= 0.0 and node.cheer_left <= 0.0)


func _special() -> void:
	await begin(3)
	var r: Dictionary = race.racers[1]
	var p: Node3D = r["node"]
	put_racer(race.racers[2], 20.0)
	# shrimp
	await pose(r, "belly")
	p.spin_out()
	node.give_item("shrimp", 1)
	heard = []
	press_item()
	await frames(2)
	check("a shrimp leaves a flashing racer alone, and the host says so", p.small_left <= 0.0 and told("shrink").size() == 1 and (told("shrink")[0][1]["spared"] as Array).has(int(r["id"])))
	check("but still shrinks the others", race.racers[2]["node"].small_left > 0.0)
	await pose(r, "belly")
	p.safe_left = 0.0
	p.shrink(4.0)
	check("being shrunk isn't a hit", p.small_left > 3.0 and p.safe_left <= 0.0)
	p.spin_out()
	await frames(10)
	check("hit while small: flashes, and stays small until that wears off", p.safe_left > 2.0 and p.small_left > 3.0 and p.look._worn == "flash" and absf(p.look.pivot.global_basis.get_scale().x - p.size) < 0.02)

	# ice
	await pose(r, "belly")
	p.safe_left = 3.0
	await frames(3)
	p.turn_to_ice(1.6)
	await frames(2)
	var solid: bool = p.look._worn == "ice" and p.look.model.get_node("penguin_rig/Skeleton3D/penguin").material_override == Items.ice(true)
	await frames(100)
	var back: bool = p.look._worn == "flash" and p.safe_left > 0.5
	check("ice goes over the flash, and what's left of it comes back after", solid and back, "%s, %.2f s left" % [p.look._worn, p.safe_left])

	# a botched trick while flashing, and while ice
	await pose(r, "belly")
	p.safe_left = 1.4
	p._tumble(p.botch_keep)
	p._protect(p.tumble_time)
	check("a botched trick while flashing tumbles but gives no more time", p.tumbling and p.safe_left <= 1.4)
	await frames(90)
	check("and when that ends it can be hit, and isn't flashing", p.look._worn == "" and p.spin_out())
	await frames(260)
	put_racer(r, HALFWAY)
	p.safe_left = 0.9
	p._tumble(0.1)
	p._protect(p.tumble_time)
	var most := 0.0
	for i in 70:
		await physics_frame
		most = maxf(most, p.safe_left)
	check("getting up early from one doesn't give more either", most <= 0.9 and p.on_foot, "%.2f s" % most)
	await pose(r, "belly")
	p.safe_left = 0.0
	p.turn_to_ice(1.5)
	p._tumble(p.botch_keep)
	p._protect(p.tumble_time)
	await frames(3)
	var iced: bool = p.tumbling and p.look._worn == "ice"
	await frames(100)
	check("botched while ice: tumbles as ice, then flashes for what's left", iced and not p.is_ice() and p.look._worn == "flash")

	# back to the track, and the finish
	await pose(r, "belly")
	p.safe_left = 0.0
	p.spin_out()
	await frames(5)
	var before: float = p.safe_left
	race.respawn(r)
	await frames(3)
	check("put back on the track: the same protection, still flashing", p.safe_left > before - 0.2 and p.safe_left <= before and p.look._worn == "flash")
	p.finished = true
	var ended := true
	for i in 260:
		await physics_frame
	ended = p.look._worn == "" and p.look.flash == 0.0
	check("finished while flashing: it ends by itself, solid", ended)
	# the normal clothes are back on underneath
	var skeleton: Node = p.look.model.get_node("penguin_rig/Skeleton3D")
	var clean := true
	for mesh: GeometryInstance3D in skeleton.get_children():
		clean = clean and mesh.material_override == null
	check("its own colour and clothes are back", clean and skeleton.get_node("scarf").visible)
	p.finished = false


## Counts the flashes in a hit's whole protection, whatever happens to it meanwhile.
func _rate() -> void:
	await begin(2)
	var r: Dictionary = race.racers[1]
	var p: Node3D = r["node"]
	for how: String in ["a hit", "standing up early", "told a little differently each packet"]:
		put_racer(r, 205.0 if how != "standing up early" else HALFWAY, 0.0, 8.0 if how != "standing up early" else 0.0)
		p.stunned = 0.0
		p.safe_left = 0.0
		await frames(3)
		p.spin_out()
		var peaks: Array = []
		var was := 0.0
		var rising := false
		var most := 0.0
		var jump := 0.0
		var t := 0.0
		for i in 60 * 5:
			await physics_frame
			if how.begins_with("told") and i % 4 == 0 and p.safe_left > 0.1:
				p.safe_left += 0.02 if (i / 4) % 2 == 0 else -0.02
			t += 1.0 / 60.0
			var now: float = p.look.flash
			most = maxf(most, now)
			jump = maxf(jump, absf(now - was))
			if now > was + 0.0001:
				rising = true
			elif now < was - 0.0001 and rising:
				rising = false
				peaks.append(t)
			was = now
			if p.safe_left <= 0.0:
				break
		var closest := INF
		for k in range(1, peaks.size()):
			closest = minf(closest, float(peaks[k]) - float(peaks[k - 1]))
		var busiest := 0
		for start: float in peaks:
			busiest = maxi(busiest, peaks.filter(func(at: float) -> bool: return at >= start and at < start + 1.0).size())
		await frames(2)
		check("%s: at most 3 flashes in any second, half gone at the peak, and solid at the end" % how, peaks.size() >= 5 and busiest <= 3 and closest > 0.3 and most > 0.42 and most <= 0.5 and was < 0.1 and p.look.flash == 0.0 and jump < 0.12, "%d flashes, %d in the busiest second, at least %.2f s apart, peak %.2f, biggest step %.2f, last %.2f" % [peaks.size(), busiest, closest, most, jump, was])


func _between_copies() -> void:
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
		one.clock = 40.0
		for r: Dictionary in one.racers:
			r["node"].set_locked(false)
		both.append(one)
	var host: Node = both[0]
	var guest: Node = both[1]
	var real: Node3D = guest.mine()["node"]
	var shown: Node3D = host.racers[1]["node"]
	var packet := func() -> Array:
		return [real.global_position, Vector3.ZERO, real.net_flags(), real.net_moves(), real.net_extra(), real.net_held(), real.net_safe()]
	real.spin_out()
	var first: Array = packet.call()
	shown.net_update(first[0], first[1], first[2], first[3], first[4], first[5], first[6])
	await frames(2)
	check("hit on one copy: the other shows the flash, with the same time left", shown.look._worn == "flash" and absf(shown.safe_left - real.safe_left) < 0.06, "%.2f and %.2f s" % [shown.safe_left, real.safe_left])
	# the host turns down a shrink on it
	host.mine()["node"].give_item("shrimp", 1)
	host.items.use(host.mine())
	for m: Dictionary in out_box[0]:
		guest.items.receive(m)
	check("a shrimp on the host spares it on both copies", real.small_left <= 0.0 and (out_box[0][0]["spared"] as Array).size() == 1)
	var ends: Array = [0, 0]
	for i in 260:
		await physics_frame
		if i % 4 == 0:
			var now: Array = packet.call()
			shown.net_update(now[0], now[1], now[2], now[3], now[4], now[5], now[6])
		if real.safe_left > 0.0:
			ends[0] = i
		if shown.safe_left > 0.0:
			ends[1] = i
	check("it ends on both within a packet of each other", absi(int(ends[0]) - int(ends[1])) <= 5 and shown.look._worn == "", "%d and %d steps" % ends)
	var late: Array = packet.call()
	shown.net_update(late[0], late[1], late[2], late[3], late[4], late[5], late[6])
	for m: Dictionary in out_box[0]:
		guest.items.receive(m)
	await frames(2)
	check("nothing repeated starts it again", shown.safe_left <= 0.0 and real.safe_left <= 0.0 and shown.look._worn == "")
	# the racer changes hands partway through
	real.spin_out()
	await frames(20)
	var mid: Array = packet.call()
	shown.net_update(mid[0], mid[1], mid[2], mid[3], mid[4], mid[5], mid[6])
	shown.set_remote(false)
	await frames(3)
	check("taken over by another copy: it carries on from what was left", absf(shown.safe_left - real.safe_left) < 0.15 and shown.look._worn == "flash", "%.2f and %.2f s" % [shown.safe_left, real.safe_left])
	host.free()
	guest.free()
