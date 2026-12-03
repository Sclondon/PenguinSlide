extends RefCounted
## Runs the game's own converter, tools/make_courses.mjs (Node), on the editor's course, so the
## preview, the test drive and the game all read data made the same way.

const Plan := preload("res://level_editor/plan.gd")
const SCRIPT := "res://tools/make_courses.mjs"
const NODES: Array[String] = ["node", "C:/Program Files/nodejs/node.exe"]

static var _count := 0
## The converter left running (make_courses.mjs --serve), so a preview skips Node's start:
## {stdio, stderr, pid}, or {} when it isn't (or couldn't be) started.
static var _server := {}
static var _server_failed := false


## One course into its own data file in user://. Returns {ok, path, data (its course entry),
## problems, missing, output}.
static func preview(c: Dictionary) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://editor"))
	_count += 1
	var plan_path := ProjectSettings.globalize_path("user://editor/plan.json")
	var out_path := ProjectSettings.globalize_path("user://editor/preview_%d.json" % (_count % 4))
	var file := FileAccess.open(plan_path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "output": "can't write %s" % plan_path, "problems": [], "missing": []}
	file.store_string(JSON.stringify({"courses": [c]}, "", false))
	file.close()
	var got := _serve(plan_path, out_path)
	if got.is_empty():
		got = _run([Plan.abs_path(SCRIPT), plan_path, out_path])
	var result := {"ok": false, "path": out_path, "output": got["output"], "problems": [], "missing": []}
	if got["code"] != 0:
		return result
	var made: Variant = Plan.read_json(out_path)
	if not made is Dictionary or (made["courses"] as Array).is_empty():
		return result
	var entry: Dictionary = made["courses"][0]
	result["ok"] = true
	result["data"] = entry
	result["problems"] = entry.get("problems", [])
	result["missing"] = entry.get("missing", [])
	return result


## The game's whole data file again, from every plan (the editor's saved ones included).
static func all() -> Dictionary:
	return _run([Plan.abs_path(SCRIPT)])


## {piece id: seconds} from a preview's data.
static func seconds(entry: Dictionary) -> Dictionary:
	var out := {}
	for p: Dictionary in entry.get("pieces", []):
		out[str(p["id"])] = float(p.get("seconds", 0.0))
	return out


static func _run(args: Array) -> Dictionary:
	for node: String in NODES:
		var output: Array = []
		var code := OS.execute(node, PackedStringArray(args), output, true)
		if code != -1:
			return {"code": code, "output": "\n".join(output)}
	return {"code": -1, "output": "Node.js wasn't found"}


## One preview through the running converter (started on first use): {code, output}, or {} if
## it can't be used (then the caller runs Node as usual).
static func _serve(plan_path: String, out_path: String) -> Dictionary:
	if _server_failed:
		return {}
	if _server.is_empty() or not OS.is_process_running(int(_server["pid"])):
		_server = {}
		for node: String in NODES:
			var started := OS.execute_with_pipe(node, PackedStringArray([Plan.abs_path(SCRIPT), "--serve"]), true)
			if not started.is_empty() and started.get("stdio") != null:
				_server = started
				break
		if _server.is_empty():
			_server_failed = true
			return {}
	var pipe: FileAccess = _server["stdio"]
	pipe.store_line(JSON.stringify({"plan": plan_path, "out": out_path}))
	pipe.flush()
	var line := pipe.get_line()
	if line == "done":
		return {"code": 0, "output": ""}
	if line.begins_with("fail "):
		return {"code": 1, "output": line.trim_prefix("fail ").replace(" | ", "
")}
	stop()
	return {}


## Stops the running converter (the editor calls it as it closes).
static func stop() -> void:
	if not _server.is_empty():
		if OS.is_process_running(int(_server["pid"])):
			OS.kill(int(_server["pid"]))
		_server = {}
