extends SceneTree
## Every look a penguin can have, how ids are read, and the computer racers' looks:
##
##     godot --headless --audio-driver Dummy --path . -s res://tests/looks_test.gd

const Looks := preload("res://scripts/looks.gd")
const Look := preload("res://scripts/penguin_look.gd")

var failed := 0


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, ("  (" + detail + ")") if detail != "" else ""])


func _initialize() -> void:
	var model: Node3D = load("res://models/penguin/penguin.glb").instantiate()
	var skeleton := model.get_node("penguin_rig/Skeleton3D")
	var wrong: Array = []
	var textures := {}
	for colour in Looks.COLOURS.size():
		for head in Looks.HEADS.size():
			for body in Looks.BODIES.size():
				var id := Looks.make(colour, head, body)
				Look.dress_model(model, id)
				var shown: Array = []
				for mesh: Node3D in skeleton.get_children():
					if mesh.visible:
						shown.append(str(mesh.name))
				var want: Array = ["penguin", Looks.HEADS[head], Looks.BODIES[body]].filter(func(n: String) -> bool: return n != "")
				shown.sort()
				want.sort()
				var texture: String = skeleton.get_node("penguin").get_surface_override_material(0).albedo_texture.resource_path
				textures[texture] = true
				var named := Looks.COLOURS[colour] if Looks.COLOURS[colour] != "" else "penguin_penguin_albedo"
				if shown != want or not texture.contains(named) or Looks.read(id) != [colour, head, body] or id.length() > 24:
					wrong.append(id)
	check("all 80 looks show the right pieces and texture", wrong.is_empty() and textures.size() == 5, str(wrong.slice(0, 5)))

	var old_ok := true
	for id: String in Looks.OLD:
		var seen := Looks.read(id)
		var kept := Looks.read(Looks.from_save(id))
		if seen[0] != 0 or kept[1] != seen[1] or kept[2] != seen[2]:
			old_ok = false
	check("old ids keep their clothes: a colour from a save, always neutral when received", old_ok and Looks.read("classic") == [0, 0, 1])
	var bad_ok := true
	for id: String in ["", "l", "l_", "l_9_0_0", "l_0_-1_0", "l_0_0_0_0", "l_a_b_c", "l_0_0_99999999999999999999", "x_1_1_1", "l_1_1", "l_+1_0_0", "l__1_1"]:
		if Looks.read(id) != [0, 0, 0] and Looks.read(id) != [1, 0, 0] or Looks.clean(id).length() > 24:
			bad_ok = false
			print("   read ", id, " as ", Looks.read(id))
	check("anything else is safe", bad_ok)
	check("putting on, swapping and taking off", Looks.toggled("l_2_0_0", 1, 3) == "l_2_3_0" and Looks.toggled("l_2_3_1", 1, 2) == "l_2_2_1" and Looks.toggled("l_2_2_1", 1, 2) == "l_2_0_1" and Looks.toggled("l_2_0_1", 2, 1) == "l_2_0_0" and Looks.with_colour("l_0_1_2", 4) == "l_4_1_2")

	var bots_ok := true
	for trial in 200:
		var taken: Array = [Looks.random(), Looks.random()]
		if trial % 2 == 0:
			taken = ["classic"]
		var all: Array = taken.map(func(id: String) -> String: return Looks.clean(id))
		var players := {}
		for id: String in all:
			players[Looks.read(id)[0]] = true
		var bots := Looks.for_bots(7, taken)
		var fresh := {}
		for k in 5 - players.size():
			fresh[Looks.read(bots[k])[0]] = true
		for id: String in bots:
			if all.has(id):
				bots_ok = false
			all.append(id)
		for colour: int in players:
			if fresh.has(colour):
				bots_ok = false
		if fresh.size() != 5 - players.size():
			bots_ok = false
	check("computer racers: unused colours first, and nobody's double", bots_ok)

	# a save keeps its look, and an old one is only given a colour once
	var path := "user://looks_test.cfg"
	var file := ConfigFile.new()
	var first := Looks.from_save("teal")
	file.set_value("player", "skin", first)
	file.save(path)
	var again := ConfigFile.new()
	again.load(path)
	check("a saved look comes back the same", Looks.from_save(str(again.get_value("player", "skin"))) == first and Looks.read(first)[1] == 1)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	model.free()
	print("LOOKS: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(failed)
