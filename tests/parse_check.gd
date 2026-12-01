extends SceneTree
## Loads every script, so a parse error shows up in seconds:
##     godot --headless --path . -s res://tests/parse_check.gd

func _initialize() -> void:
	var bad := 0
	for dir: String in ["res://scripts", "res://scripts/track", "res://scripts/ui", "res://scripts/dev", "res://tests"]:
		for file in DirAccess.get_files_at(dir):
			if file.ends_with(".gd") and file != "parse_check.gd":
				var script: Variant = load(dir.path_join(file))
				if script == null or not (script as GDScript).can_instantiate():
					bad += 1
					print("BAD ", file)
	print("PARSE: ", "ok" if bad == 0 else "%d bad" % bad)
	quit(bad)
