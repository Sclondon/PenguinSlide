extends SceneTree
## The computer racers' names:
##
##     godot --headless --audio-driver Dummy --path . -s res://tests/names_test.gd

const BotNames := preload("res://scripts/bot_names.gd")

var failed := 0


func check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, ("  (" + detail + ")") if detail != "" else ""])


func _initialize() -> void:
	var main_script: GDScript = load("res://scripts/main.gd")
	var sync_script: GDScript = load("res://scripts/netsync.gd")
	var all := {}
	for id in BotNames.NAMES:
		all[id.to_lower()] = true
	check("sixteen different names", BotNames.NAMES.size() == 16 and all.size() == 16)
	var fine := true
	for trial in 500:
		var names := BotNames.pick(7, ["Someone", "PEBBLE", "  krill "])
		var seen := {}
		for id: String in names:
			seen[id] = true
			fine = fine and id != "Pebble" and id != "Krill"
		fine = fine and names.size() == 7 and seen.size() == 7
	check("no repeats, and never a player's name, whatever its capitals and spaces", fine)
	# a whole room of players who each have one of them
	var most := BotNames.pick(7, BotNames.NAMES.slice(0, 8))
	check("still enough with eight players using them", most.size() == 7)
	var old: Array = main_script.get_script_constant_map()["NEW_PLAYER_NAMES"]
	var shared := false
	for id: String in old:
		shared = shared or all.has(id.to_lower())
	check("the plain names are only what new players start with", not shared and old.size() == 12 and not sync_script.get_script_constant_map().has("BOT_NAMES"))
	var left: Array = []
	for dir: String in ["res://scripts", "res://tests"]:
		for file in DirAccess.get_files_at(dir):
			if file.ends_with(".gd") and file != "names_test.gd":
				for line in FileAccess.get_file_as_string(dir.path_join(file)).split("\n"):
					if not line.begins_with("const NEW_PLAYER_NAMES"):
						for id: String in old:
							if line.contains("\"%s\"" % id):
								left.append("%s: %s" % [file, id])
	check("nothing else uses the plain names", left.is_empty(), str(left))
	# the widest, against the longest name a player can have (12 letters), as tags and results
	var font := ThemeDB.fallback_font
	var widest := 0.0
	var which := ""
	for id in BotNames.NAMES:
		var wide := font.get_string_size(id, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		if wide > widest:
			widest = wide
			which = id
	# results: the name shares a card 560 wide (of 648 for a 360 wide phone) with a place and a time
	check("they fit the results and the tags on a phone 360 wide", widest < 330.0 and widest < font.get_string_size("MMMMMMMMMMMM", HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x, "%s is widest: %.0f of about 330" % [which, widest])
	print("NAMES: ", "ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(failed)
