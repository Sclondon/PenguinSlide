extends SceneTree
## Saves every course, unchanged, the way the level editor saves (tools/courses/<id>.json), so
## `node tools/make_courses.mjs` can be run after it and its output compared with what was there.
## Move the files out of tools/courses/ afterwards.
##   godot --headless --path . -s res://level_editor/tests/roundtrip.gd

const Plan := preload("res://level_editor/plan.gd")


func _initialize() -> void:
	for entry: Dictionary in Plan.sources():
		# through JSON text and back, as opening and undoing do
		var c: Dictionary = JSON.parse_string(JSON.stringify(entry["course"], "", false))
		print("SAVED ", entry["id"], " ", Plan.save(c))
	quit()
