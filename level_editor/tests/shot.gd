extends SceneTree
## Opens the level editor, lets it build, and saves a picture of it.
##   godot --path . --audio-driver Dummy --position 400,1500 --resolution 1800x900 -s res://level_editor/tests/shot.gd -- --out=<png> [--course=<id>] [--select=<piece id>|joint:<id>]

var _ed: Node
var _out := "user://editor_shot.png"
var _course := ""
var _select := ""
var _frames := 0
var _do: Array = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a.begins_with("--course="):
			_course = a.trim_prefix("--course=")
		elif a.begins_with("--select="):
			_select = a.trim_prefix("--select=")
		elif a.begins_with("--do="):
			_do = Array(a.trim_prefix("--do=").split(","))
	_ed = load("res://level_editor/level_editor.tscn").instantiate()
	root.add_child(_ed)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 5:
		if _course != "":
			_ed.open_course(_course)
		if _select.begins_with("joint:"):
			_ed.select("joint", _select.trim_prefix("joint:"))
			_ed.frame_selected()
		elif _select != "":
			_ed.select("piece", _select)
			_ed.frame_selected()
		for step: String in _do:
			var bits := step.split(":")
			match bits[0]:
				"new":
					_ed.new_course()
				"piece":
					_ed.select("piece", bits[1])
				"joint":
					_ed.select("joint", bits[1])
				"act":
					_ed.act(bits[1])
				"last":
					_ed.select("piece", str(_ed.plan["lap"][_ed.plan["lap"].size() - 1]))
				"relay":
					_ed.begin_edit()
					var p: Dictionary = _ed.selected_piece()
					_ed.Plan.relay(_ed.plan, p, float(bits[1]), float(bits[2]), float(bits[3]))
					_ed.end_edit()
				"build":
					_ed._build_now()
				"drivefile":
					_ed._build_now()
					DirAccess.copy_absolute(_ed.preview["path"], ProjectSettings.globalize_path("user://editor/drive.json"))
					print("DRIVEFILE ", _ed.plan["id"])
				"picker":
					_ed._open_picker()
				"problems":
					_ed._open_problems()
				"all":
					_ed.select("", "")
					_ed.frame_all()
			print("DO ", step, " problems=", _ed._problems())
	if _frames == 40:
		root.get_texture().get_image().save_png(_out)
		print("SHOT ", _out)
		return true
	return false
