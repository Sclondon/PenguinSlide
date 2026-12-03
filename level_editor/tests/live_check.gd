extends SceneTree
## Drags a joint of a course for a few seconds the way the mouse does (a small move every frame),
## then lets go: prints the frame times during the drag, how many live builds came back and how
## long each took, and the full build after. Saves a picture taken mid-drag.
##   godot --path . --audio-driver Dummy --position 400,1500 --resolution 1800x900 -s res://level_editor/tests/live_check.gd -- [--course=<id>] [--joint=<id>] [--out=<png>]

var _ed: Node
var _course := "shiverstone_peak"
var _joint := "T2"
var _out := "user://live_check.png"
var _frame := 0
var _start := Vector3.ZERO
var _times: Array[float] = []
var _last := 0
var _lives := 0
var _live_ms: Array[int] = []
var _released_at := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--course="):
			_course = a.trim_prefix("--course=")
		elif a.begins_with("--joint="):
			_joint = a.trim_prefix("--joint=")
		elif a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
	_ed = load("res://level_editor/level_editor.tscn").instantiate()
	root.add_child(_ed)


func _process(_delta: float) -> bool:
	_frame += 1
	var now := Time.get_ticks_usec()
	if _frame == 5:
		_ed.open_course(_course)
		_ed.select("joint", _joint)
		_ed.frame_selected()
		_start = _ed.Plan.vec(_ed.plan["joints"][_joint]["pos"])
	elif _frame > 20 and _frame <= 260:
		if _frame > 21:
			_times.append((now - _last) / 1000.0)
		if _frame == 21:
			_ed.begin_edit()
		var t := (_frame - 21) / 60.0
		_ed.Plan.move_joint(_ed.plan, _joint, _start + Vector3(sin(t * 2.0) * 12.0, sin(t * 3.0) * 3.0, cos(t * 1.5) * 8.0 - 8.0))
		_ed.refresh_lines_at_joint(_joint)
		_ed.live_edit()
		if _ed.live_ms != 0 and (_live_ms.is_empty() or _ed.live_ms != _live_ms[-1] or _ed._live.size() != _lives):
			_live_ms.append(_ed.live_ms)
			print("LIVE job ", _ed.live_ms, " ms: ", _ed.live_times, " placed in ", _ed.take_ms, " ms")
			_lives = _ed._live.size()
		if _frame == 200:
			root.get_texture().get_image().save_png(_out)
		if _frame == 260:
			_ed.end_edit()
			_released_at = Time.get_ticks_msec()
	elif _frame > 260:
		if _ed.full_ms != 0 and not _ed._builder.busy() and _ed._live.is_empty() and _ed._build_in < 0.0 and not _ed._full_wanted:
			_times.sort()
			var total := 0.0
			for x in _times:
				total += x
			print("LIVE frames=%d mean=%.1f ms median=%.1f p95=%.1f max=%.1f" % [_times.size(), total / _times.size(),
					_times[_times.size() / 2], _times[int(_times.size() * 0.95)], _times[-1]])
			print("LIVE builds seen=%d last_ms=%s" % [_live_ms.size(), str(_live_ms.slice(-5))])
			print("LIVE full after release: %d ms (job %d ms) placed in %.0f ms problems=%s" % [Time.get_ticks_msec() - _released_at, _ed.full_ms, _ed.take_ms, str(_ed._problems())])
			return true
		if Time.get_ticks_msec() - _released_at > 15000:
			print("LIVE full build never came back")
			return true
	_last = now
	return false
