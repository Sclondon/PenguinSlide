extends SceneTree
## Runs the game's test drive the way the level editor starts it, lets the player's penguin race
## on autopilot for a while, and says how far it got (and saves a picture).
##   godot --path . --audio-driver Dummy --position 400,1500 --resolution 1280x720 -s res://level_editor/tests/drive_check.gd -- --drive=<data file> --course=<id> --out=<png>

var _main: Node
var _out := "user://drive_check.png"
var _t := 0.0
var _start := Vector3.INF
var _skipped := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
	_main = load("res://scenes/main.tscn").instantiate()
	_main.set("autopilot", true)
	root.add_child(_main)


func _process(delta: float) -> bool:
	_t += delta
	var race: Node = _main.get("race")
	if race == null:
		if _t > 10.0:
			print("DRIVE_CHECK no race started")
			return true
		return false
	if not _skipped and _t > 1.0:
		_skipped = true
		_main.get("cam").skip_intro()
	var mine: Dictionary = race.mine()
	if mine.is_empty():
		return false
	var node: Node3D = mine["node"]
	if _start == Vector3.INF:
		_start = node.global_position
		print("DRIVE_CHECK course=", _main.get("track").data.id, " stage=", _main.get("track").data.stage)
	if _t > 16.0:
		root.get_texture().get_image().save_png(_out)
		print("DRIVE_CHECK moved=%.1f m speed=%.1f lap=%s" % [node.global_position.distance_to(_start), node.get_speed(), str(mine.get("lap", "?"))])
		return true
	return false
