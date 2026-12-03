extends SceneTree
## Runs each of the editor's changes on a game course and on a new one, and has the converter
## and the game's track code take the result: prints the problems each leaves, and whether the
## track built.
##   godot --headless --path . --audio-driver Dummy -s res://level_editor/tests/ops_check.gd

const Plan := preload("res://level_editor/plan.gd")
const Convert := preload("res://level_editor/convert.gd")
const Track := preload("res://scripts/track/track.gd")
const TrackData := preload("res://scripts/track/track_data.gd")

var _bad := 0


func _initialize() -> void:
	var base: Dictionary = {}
	for e: Dictionary in Plan.sources():
		if e["id"] == "shiverstone_peak":
			base = e["course"]
	_try("unchanged", base, func(_c: Dictionary) -> void: pass)
	_try("move joint", base, func(c: Dictionary) -> void: Plan.move_joint(c, "T2", Plan.vec(c["joints"]["T2"]["pos"]) + Vector3(6, -1, 4)))
	_try("turn joint", base, func(c: Dictionary) -> void: Plan.turn_joint(c, "T2", float(c["joints"]["T2"]["heading"]) + 10.0))
	_try("widen joint", base, func(c: Dictionary) -> void: Plan.widen_joint(c, "T2", 15.0))
	_try("widen split joint", base, func(c: Dictionary) -> void: Plan.widen_joint(c, "S1", 16.0))
	_try("move point", base, func(c: Dictionary) -> void:
		var p := Plan.piece(c, "turn_1")
		Plan.move_point(c, p, 1, Plan.vec(p["points"][1]) + Vector3(2, 0, 2)))
	_try("relay", base, func(c: Dictionary) -> void: Plan.relay(c, Plan.piece(c, "main_2"), 60, 20, 12))
	_try("cut", base, func(c: Dictionary) -> void: Plan.cut(c, Plan.piece(c, "main_3")))
	_try("cut then join", base, func(c: Dictionary) -> void:
		Plan.cut(c, Plan.piece(c, "main_3"))
		Plan.join_next(c, Plan.piece(c, "main_3")))
	_try("split", base, func(c: Dictionary) -> void: Plan.make_split(c, Plan.piece(c, "main_6")))
	_try("unsplit", base, func(c: Dictionary) -> void: Plan.unsplit(c, "split_2"))
	_try("new", {}, func(c: Dictionary) -> void:
		c.merge(Plan.blank("ops_new", "Ops", "beach"), true)
		var p := Plan.piece(c, "piece_1")
		for step: Array in [[120, 180, 22], [110, 0, 20], [60, 180, 10]]:
			p = Plan.extend(c, p)
			Plan.relay(c, p, step[0], step[1], step[2])
		Plan.close_loop(c))
	_try("new, split, cut", {}, func(c: Dictionary) -> void:
		c.merge(Plan.blank("ops_new2", "Ops", "glacial_pass"), true)
		var p := Plan.piece(c, "piece_1")
		for step: Array in [[120, 180, 22], [110, 0, 20], [60, 180, 10]]:
			p = Plan.extend(c, p)
			Plan.relay(c, p, step[0], step[1], step[2])
		Plan.close_loop(c)
		Plan.make_split(c, Plan.piece(c, "piece_3"))
		Plan.cut(c, Plan.piece(c, "piece_2")))
	print("OPS_BAD ", _bad)
	quit()


func _try(what: String, base: Dictionary, change: Callable) -> void:
	var c: Dictionary = base.duplicate(true)
	change.call(c)
	var got := Convert.preview(c)
	var built := false
	if got["ok"]:
		TrackData._files[got["path"]] = [got["data"]]
		var t := Track.new()
		root.add_child(t)
		built = t.build(str(c["id"]), got["path"])
		t.free()
	var problems: Array = got.get("problems", [])
	var open := Plan.checks(c)
	if not got["ok"] or not built or not problems.is_empty() or not open.is_empty():
		_bad += 1
	print("OP %s: converted=%s built=%s problems=%s checks=%s" % [what, got["ok"], built, problems, open])
	if not got["ok"]:
		print(got["output"])
