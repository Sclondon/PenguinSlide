extends SceneTree
## Two copies of the game in one room, racing each other through a rooms server (the
## computer drives both players' penguins). Run by tools/online_test.sh, which starts:
##
##     godot --headless --path . -s res://tests/online_test.gd -- host  <code file> --server=http://127.0.0.1:3112
##     godot --headless --path . -s res://tests/online_test.gd -- guest <code file> --server=http://127.0.0.1:3112
##
## Race 1: the guest finds the room in the public list and joins by code; the host starts;
## the guest's connection drops for a moment mid-race and comes back; both finish and print
## the results table (the script checks the two copies printed the same one).
## Race 2 (a rematch): the host leaves mid-race; the guest becomes the host, takes over the
## computer racers and the leaver's penguin, and the race still finishes.

var main: Node3D
var role := "host"
var code_file := ""
var failed := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0]
	code_file = args[1]
	main = load("res://scenes/main.tscn").instantiate()
	main.autopilot = true
	root.add_child(main)
	if role == "host":
		_host()
	else:
		_guest()


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s: %s%s" % ["PASS" if ok else "FAIL", role, what, ("  (" + detail + ")") if detail != "" else ""])


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func until(what: String, test: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline and not test.call():
		await physics_frame
	check(what, test.call())
	return test.call()


func finish() -> void:
	print("ONLINE %s: %s" % [role, "ALL PASS" if failed == 0 else "%d FAILED" % failed])
	if main.net.active():
		main.net.leave()
	await frames(20)
	quit(1 if failed > 0 else 0)


func results_line(number: int) -> String:
	var line := "RESULTS %d:" % number
	for row: Dictionary in main.race.results:
		line += " %s=%.3f" % [row["name"], float(row["time"])]
	return line


## Every racer's look, for the script to compare between the copies.
func looks_line() -> String:
	var line := "LOOKS 1:"
	for r: Dictionary in main.race.racers:
		line += " %d=%s" % [int(r["id"]), r["node"].skin]
	return line


## Presses the button whenever `held`: stands in for controls.gd.
class Finger extends Node:
	var held := false
	func poll() -> Dictionary:
		return {"stick": Vector2.ZERO, "view": Vector3.FORWARD, "action": held, "throw": false, "cancel": false}


## Waits until this copy's own race clock says `t`: the two copies' clocks are never quite
## the same, which is part of what is being checked.
func at_clock(t: float) -> void:
	while main.race.clock < t and main.race.phase == main.race.Phase.RACING:
		await physics_frame


## Items between two copies, at set times on each one's clock. Both bots keep their hands
## off items meanwhile.
func item_checks(rival: Dictionary) -> void:
	var race: Node = main.race
	var items: Node = race.items
	var mine: Dictionary = race.mine()
	var node: Node3D = mine["node"]
	var line := "BUBBLES 1:"
	for b: int in [0, 5, 11, items.bubbles.size() - 1]:
		line += " %s/%s/%s" % [str((items.bubbles[b]["pos"] as Vector3).snapped(Vector3.ONE * 0.1)), items.bubbles[b]["set"], items.Items.showing(items.bubbles[b], 33.3)]
	print(line)
	check("the set spot is there", str(items.bubbles[items.bubbles.size() - 1]["set"]) == "crystal")

	# both reach one bubble at the same moment, each by its own clock
	await at_clock(13.0)
	node.brain._item_clock = 9999.0
	node.item = ""
	node.uses = 0
	items.pending.erase(race.my_id)
	var b := 14
	items.bubbles[b]["back_at"] = -1.0
	items._claim(mine, b)
	var saw: String = items.pending[race.my_id]["item"] if items.pending.has(race.my_id) else node.item
	await frames(90)
	var owner := int(items.bubbles[b].get("owner", -1))
	print("OWNER 1: %d %s" % [owner, items.bubbles[b].get("gave", "")])
	check("one bubble, two players: one owner, with the item they saw", (owner == race.my_id or owner == int(rival["id"])) and (owner != race.my_id or (node.item == saw and items.bubbles[b]["gave"] == saw)) and items.pending.is_empty(), "owner %d, saw %s, got %s" % [owner, saw, items.bubbles[b].get("gave", "")])

	# two shrimps at the same moment
	await at_clock(17.0)
	node.brain._item_clock = 9999.0
	node.asked_shrink = ""
	node.ice_left = 0.0
	node.give_item("shrimp", 1)
	items.use(mine)
	await frames(90)
	print("SHRINKS 1: %d by %d" % [items.shrinks, items.shrunk_by])
	check("two shrimps together: one counted, and only the other player shrank", items.shrinks == 1 and (node.item == "shrimp") == (items.shrunk_by != race.my_id) and (node.small_left > 0.0) == (items.shrunk_by != race.my_id), "%d, held %s, small %.1f" % [items.shrinks, node.item, node.small_left])
	node.item = ""
	node.uses = 0

	# the host drops a slick and the guest lands on it: the hit is the guest's, the cheer the host's
	await at_clock(22.0)
	if role == "host":
		var n: String = items._next(race.my_id)
		# behind everyone, so none of the computer racers gets to it first
		var hindmost := INF
		for r: Dictionary in race.racers:
			hindmost = minf(hindmost, float(r["s"]))
		var spot: Vector3 = main.course.surface_point(maxf(hindmost - 15.0, main.course.start_s + 5.0), 0.0)
		items._send({"k": "slick", "id": race.my_id, "n": n, "pos": items._pack(spot)})
		items._add_slick(race.my_id, n, spot)
		var cheered := false
		var gone := false
		# hands off, so nothing it does cuts the cheer short (steering and tucking do)
		var brain: Node = node.brain
		var usual: Node = node.controls
		var finger := Finger.new()
		node.add_child(finger)
		node.brain = null
		node.controls = finger
		for i in 60 * 5:
			await physics_frame
			cheered = cheered or node.cheer_left > 0.0 or items._cheered.has(n)
			if items.slicks.filter(func(s: Dictionary) -> bool: return s["n"] == n).is_empty():
				gone = true
				break
		await frames(60)
		node.controls = usual
		node.brain = brain
		finger.queue_free()
		check("its slick got the other player, went, and counted for a cheer", gone and items._cheered.has(n))
	else:
		var hit := false
		var saw_cheer := false
		var seen_number := ""
		for i in 60 * 6:
			await physics_frame
			for slick: Dictionary in items.slicks:
				if int(slick["owner"]) == int(rival["id"]) and seen_number == "":
					seen_number = slick["n"]
					node.safe_left = 0.0
					node.stunned = 0.0
					node.ice_left = 0.0
					node.place(Transform3D(Basis.IDENTITY, (slick["pos"] as Vector3) + Vector3.UP * 0.7), 0.0)
			if node.stunned > 0.0 and seen_number != "":
				hit = true
			if hit and rival["node"].cheer_left > 0.0:
				saw_cheer = true
				break
		check("the other player's slick gets mine here, and goes", hit and items.slicks.filter(func(s: Dictionary) -> bool: return s["n"] == seen_number).is_empty())
		check("sees the other player cheer for it", saw_cheer)

	# the guest throws two pufferfish at the host, who is ice for the first
	await at_clock(31.0)
	if role == "guest":
		for k in 2:
			await at_clock(31.0 + 5.0 * k)
			var n: String = items._next(race.my_id)
			var to: Vector3 = rival["node"].global_position
			items._send({"k": "puff", "id": race.my_id, "n": n, "from": items._pack(node.global_position), "to": items._pack(to)})
			items._add_puffer(race.my_id, n, node.global_position, to)
			var burst := false
			var toppled := false
			for i in 60 * 4:
				await physics_frame
				burst = burst or items.puffers.filter(func(p: Dictionary) -> bool: return p["n"] == n).is_empty()
				toppled = toppled or rival["node"].tumbling or rival["node"].stunned > 0.0
				if burst and toppled:
					break
			check("pufferfish %d: bursts, and is seen to knock the other player over only when they aren't ice" % (k + 1), burst and toppled == (k == 1) and (k == 0 or items._cheered.has(n)), "burst %s, down %s" % [burst, toppled])
	else:
		for k in 2:
			var found := ""
			var down := false
			for i in 60 * 5:
				await physics_frame
				for puffer: Dictionary in items.puffers:
					if int(puffer["owner"]) == int(rival["id"]):
						if found == "":
							found = puffer["n"]
							node.stunned = 0.0
							node.tumbling = false
							node.safe_left = 0.0
							node.ice_left = 0.0
							if k == 0:
								node.turn_to_ice(3.5)
						if float(puffer["age"]) > items.puff_flight:
							node.place(Transform3D(Basis.IDENTITY, (puffer["to"] as Vector3) + Vector3.UP * 0.6), 0.0)
				down = down or (found != "" and node.tumbling)
				if found != "" and items.puffers.is_empty() and (down or k == 0):
					break
			await frames(15)
			check("pufferfish %d here: %s" % [k + 1, "ice is safe" if k == 0 else "knocked over"], found != "" and down == (k == 1))
			if k == 0:
				await at_clock(35.0)
				node.ice_left = 0.0

	# a trick by the guest, seen by the host
	await at_clock(42.0)
	if role == "guest":
		var brain: Node = node.brain
		var finger := Finger.new()
		node.add_child(finger)
		var usual: Node = node.controls
		node.brain = null
		node.controls = finger
		node.place(Transform3D(Basis.IDENTITY, node.global_position + Vector3.UP * 12.0), 4.0)
		node.air_time = 0.5
		await frames(3)
		finger.held = true
		await frames(40)
		finger.held = false
		await frames(60)
		node.controls = usual
		node.brain = brain
		finger.queue_free()
	else:
		var seen := ""
		var agreed := false
		for i in 60 * 4:
			await physics_frame
			if rival["node"].look.anim.clip.begins_with("trick"):
				seen = rival["node"].look.anim.clip
				agreed = seen == "trick_%d" % (rival["node"]._net_trick + 1)
				break
		check("sees the other player's trick, and which one", agreed, seen)
	node.brain._item_clock = 1.0


## Follows another player's penguin off the start platform, as this copy sees it.
func watch_start(node: Node3D) -> void:
	var ran := false
	var left_ground := false
	var slid := false
	for i in 60 * 12:
		await physics_frame
		if node.on_foot and node.grounded and node.velocity().length() > 2.0:
			ran = true
		if ran and not node.grounded:
			left_ground = true
		if left_ground and node.grounded and not node.on_foot and node.velocity().length() > 5.0:
			slid = true
			break
	check("sees the other player run, jump off the platform and slide", ran and left_ground and slid, "ran %s, in the air %s, slid %s" % [ran, left_ground, slid])


## Watches one remote penguin for `seconds`: how far it went, and the biggest jump between
## two frames once the speed it was doing is taken off (a smooth picture has none).
func watch(node: Node3D, seconds: float) -> Dictionary:
	var travelled := 0.0
	var worst := 0.0
	var last := node.global_position
	for i in int(seconds * 60.0):
		await physics_frame
		var step := node.global_position.distance_to(last)
		last = node.global_position
		travelled += step
		worst = maxf(worst, step - node.velocity().length() / 60.0)
	return {"travelled": travelled, "worst": worst}


func _host() -> void:
	await process_frame
	var net: Node = main.net
	main.player_name = "Hosty"
	main.skin = "blue"
	main.course_id = "bunny"
	net.create("Hosty", "blue", "bunny", true)
	if not await until("makes a room", func() -> bool: return net.active() and net.is_host and main.state == "lobby" and net.code.length() == 4, 10.0):
		return finish()
	check("the room is public and waiting", net.is_public and not net.racing)
	var file := FileAccess.open(code_file, FileAccess.WRITE)
	file.store_string(net.code)
	file.close()
	if not await until("the guest arrives", func() -> bool: return net.players.size() == 2, 40.0):
		return finish()
	check("lobby lists both players", main.menus.screen == "lobby" and str(net.player(1).get("name")) == "Guesty")
	await frames(30)
	main.sync.host_start("bunny", "normal")
	if not await until("race 1 starts", func() -> bool: return main.state == "race" and main.race.phase == main.race.Phase.RACING, 20.0):
		return finish()
	var race: Node = main.race
	var bots_here := 0
	var remote_players := 0
	var rival: Dictionary = {}
	for r: Dictionary in race.racers:
		if bool(r["bot"]):
			if not r["node"].remote and r["node"].brain != null:
				bots_here += 1
		elif int(r["id"]) != race.my_id:
			rival = r
			if r["node"].remote:
				remote_players += 1
	check("six on the grid: two players, four computer racers run here", race.racers.size() == 6 and bots_here == 4 and remote_players == 1)
	check("the room says a race is on", net.racing)
	print(looks_line())
	await watch_start(rival["node"])
	await item_checks(rival)
	var seen: Dictionary = await watch(rival["node"], 6.0)
	check("the guest's penguin moves, smoothly", float(seen["travelled"]) > 40.0 and float(seen["worst"]) < 1.5, "%d m in 6 s, worst jump %.2f m" % [int(float(seen["travelled"])), float(seen["worst"])])
	var saw := {"away": false, "back": false}
	net.away.connect(func(_seat: int) -> void: saw["away"] = true)
	net.back.connect(func(_seat: int) -> void: saw["back"] = true)
	if not await until("race 1 ends", func() -> bool: return race.phase == race.Phase.OVER, 150.0):
		return finish()
	check("saw the guest drop and come back", saw["away"] and saw["back"])
	check("both players have a time", float(race.mine()["time"]) > 20.0 and float(rival["time"]) > 20.0, "%.2f and %.2f" % [float(race.mine()["time"]), float(rival["time"])])
	print(results_line(1))
	await until("results screen", func() -> bool: return main.state == "results" and not net.racing, 6.0)

	await frames(120)
	var first := race.get_instance_id()
	main.rematch()
	if not await until("race 2 starts", func() -> bool: return main.race.get_instance_id() != first and main.race.phase == main.race.Phase.RACING, 20.0):
		return finish()
	check("a new race number", main.sync.race_no == 2 and main.race.racers.size() == 6)
	await frames(60 * 14)
	check("under way in race 2", float(main.race.mine()["s"]) > main.course.start_s + 60.0)
	# and walks out mid-race (finish() leaves the room)
	finish()


func _guest() -> void:
	await process_frame
	var net: Node = main.net
	main.player_name = "Guesty"
	main.skin = "pink"
	var waited := 0.0
	while not FileAccess.file_exists(code_file) and waited < 40.0:
		await frames(10)
		waited += 10.0 / 60.0
	var code := FileAccess.get_file_as_string(code_file).strip_edges()
	var listed := {"rooms": []}
	net.rooms_listed.connect(func(rooms: Array) -> void: listed["rooms"] = rooms)
	main.open_online()
	var in_list := func() -> bool:
		for room: Dictionary in listed["rooms"]:
			if str(room["code"]) == code and str(room["host"]) == "Hosty" and int(room["players"]) == 1:
				return true
		return false
	await until("the public list shows the room", in_list, 10.0)
	net.join("zzzz", "Guesty", "pink")
	await until("a wrong code is refused with a message", func() -> bool: return main.menus._error.contains("no room"), 5.0)
	net.join(code.to_lower(), "Guesty", "pink")
	if not await until("joins by code", func() -> bool: return net.slot == 1 and not net.is_host and main.state == "lobby", 10.0):
		return finish()
	if not await until("race 1 starts", func() -> bool: return main.state == "race" and main.race.phase == main.race.Phase.RACING, 40.0):
		return finish()
	var race: Node = main.race
	var remote_bots := 0
	var host_racer: Dictionary = {}
	var a_bot: Dictionary = {}
	for r: Dictionary in race.racers:
		if bool(r["bot"]):
			a_bot = r
			if r["node"].remote and r["node"].brain == null:
				remote_bots += 1
		elif int(r["id"]) != race.my_id:
			host_racer = r
	check("six on the grid, the computer's run elsewhere, mine here", race.racers.size() == 6 and remote_bots == 4 and not race.mine().is_empty() and not race.mine()["node"].remote)
	check("same course as the host", main.course.id == "bunny")
	print(looks_line())
	await watch_start(host_racer["node"])
	await item_checks(host_racer)
	var seen: Dictionary = await watch(host_racer["node"], 5.0)
	check("the host's penguin moves, smoothly", float(seen["travelled"]) > 40.0 and float(seen["worst"]) < 1.5, "%d m in 5 s, worst jump %.2f m" % [int(float(seen["travelled"])), float(seen["worst"])])
	seen = await watch(a_bot["node"], 3.0)
	check("a computer racer moves, smoothly", float(seen["travelled"]) > 30.0 and float(seen["worst"]) < 1.5, "%d m in 3 s, worst jump %.2f m" % [int(float(seen["travelled"])), float(seen["worst"])])

	# the connection drops without a goodbye, and comes back by itself
	net.drop()
	await until("notices the dropped connection", func() -> bool: return net.reconnecting, 5.0)
	check("the race carries on meanwhile", race.phase == race.Phase.RACING and race.mine()["node"].get_speed() > 5.0)
	await until("gets its seat back", func() -> bool: return not net.reconnecting and net.slot == 1 and net.active(), 15.0)

	if not await until("race 1 ends", func() -> bool: return race.phase == race.Phase.OVER, 150.0):
		return finish()
	check("results came from the host", race.results.size() == 6 and float(race.mine()["time"]) > 20.0)
	print(results_line(1))
	await until("results screen", func() -> bool: return main.state == "results", 6.0)

	var first := race.get_instance_id()
	if not await until("race 2 starts (the host's rematch)", func() -> bool: return main.race.get_instance_id() != first and main.state == "race" and main.race.phase == main.race.Phase.RACING, 40.0):
		return finish()
	race = main.race
	for r: Dictionary in race.racers:
		if not bool(r["bot"]) and int(r["id"]) != race.my_id:
			host_racer = r
	var looks_before := looks_line()
	if not await until("the host leaves; this copy becomes the host", func() -> bool: return net.is_host and race.is_host, 40.0):
		return finish()
	await frames(30)
	var mine_now := 0
	for r: Dictionary in race.racers:
		if bool(r["bot"]) and not r["node"].remote and r["node"].brain != null:
			mine_now += 1
	check("it now runs the computer racers and the leaver's penguin", mine_now == 5 and bool(host_racer["bot"]) and net.players.size() == 1, "%d run here" % mine_now)
	var before := float(host_racer["s"])
	await frames(60 * 4)
	print(looks_line().replace("LOOKS 1", "LOOKS 2"))
	check("everyone still looks the same after the host left", looks_line() == looks_before)
	check("the leaver's penguin races on", float(host_racer["s"]) > before + 30.0, "%d m in 4 s" % int(float(host_racer["s"]) - before))
	if not await until("race 2 ends all the same", func() -> bool: return race.phase == race.Phase.OVER, 150.0):
		return finish()
	check("six results, and the room is free for another race", race.results.size() == 6 and float(race.mine()["time"]) > 20.0)
	print(results_line(2))
	await until("results screen offers the new host a rematch", func() -> bool: return main.state == "results" and main.menus.screen == "results" and not net.racing, 6.0)
	finish()
