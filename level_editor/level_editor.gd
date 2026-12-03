extends Node3D
## The PC level editor. It edits the game's own courses in the planner's format (plan.gd), has
## tools/make_courses.mjs turn them into data (convert.gd), and shows them built by the game's own
## track code (scripts/track/), so what you see is what races. README.md has its controls.

const Plan := preload("res://level_editor/plan.gd")
const Convert := preload("res://level_editor/convert.gd")
const Look := preload("res://level_editor/look.gd")
const W := preload("res://level_editor/widgets.gd")
const Overlay := preload("res://level_editor/overlay.gd")
const Track := preload("res://scripts/track/track.gd")
const TrackData := preload("res://scripts/track/track_data.gd")
const TrackMesh := preload("res://scripts/track/track_mesh.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const TrackFeatures := preload("res://scripts/track/track_features.gd")
const TrackScenery := preload("res://scripts/track/track_scenery.gd")
const World := preload("res://scripts/world.gd")
const Builder := preload("res://level_editor/builder.gd")

const TOP_H := 58.0
const LEFT_W := 250.0
const RIGHT_W := 340.0
const BOTTOM_H := 34.0
const UNDO_MOST := 120
## How high each kind of edge stands (its lip, metres): tools/course_shape.mjs, EDGES.
const EDGE_LIP := {"wall": 1.3, "soft": 0.4, "rail": 0.7, "drop": 0.0}

## The course being edited, in the planner's format.
var plan := {}
var source := ""
var _saved_text := ""
var _undo: Array[String] = []
var _redo: Array[String] = []
var _in_edit := false
## {kind: "", "piece", "joint", "point", "prop" or "feature", id, point}
var sel := {"kind": "", "id": "", "point": -1}
## When non-empty, clicking anywhere on the track drops a feature of this kind right there.
var place_kind := ""
## Piece lines for drawing: {piece id: Plan.line()}
var lines := {}
var preview := {}
var track: Node3D
var world: Node3D
var cam: Camera3D
var _moved := false
var _build_in := -1.0
var _building := false
var _drive_pid := -1
var _drive_extra: PackedStringArray = []
var _geometry_changed := false
## Builds on a worker thread: live previews while dragging, the whole track after.
var _builder := Builder.new()
var _live_wanted := false
var _full_wanted := false
## Piece number -> the Node3D holding its live-built meshes (the track's own are hidden).
var _live := {}
## Milliseconds of the last live and full jobs, for the status tooltip and checks.
var live_ms := 0
var full_ms := 0
var live_times := ""
var take_ms := 0.0

# camera
var pivot := Vector3.ZERO
var yaw := 0.6
var pitch := -0.6
var dist := 160.0
var _top_saved := Vector3.ZERO
var _top := false

# ui
var ui: CanvasLayer
var overlay: Control
var _course_button: W.Sym
var _tools := {}
var _outline: VBoxContainer
var _inspector: VBoxContainer
var _status_warn: W.Sym
var _status_text: Label
var _status_busy: Label
var _picker: PopupPanel
var _problems_popup: PopupPanel
var _drive_button: W.Sym
var _show_lines := true
var _show_death := false


func _ready() -> void:
	get_tree().auto_accept_quit = false
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	world = World.new()
	add_child(world)
	cam = Camera3D.new()
	cam.fov = 55.0
	cam.near = 0.3
	cam.far = 6000.0
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	cam.make_current()
	_build_ui()
	var first := ""
	for entry: Dictionary in Plan.sources():
		first = entry["id"]
		break
	if first != "":
		open_course(first)


func _process(delta: float) -> void:
	if _build_in >= 0.0:
		_build_in -= delta
		if _build_in < 0.0:
			_build_in = -1.0
			_full_wanted = true
	var done := _builder.poll()
	if not done.is_empty():
		_take(done)
	if not _builder.busy() and not plan.is_empty():
		if _full_wanted and not _in_edit:
			_full_wanted = false
			_live_wanted = false
			_start_job("full")
		elif _live_wanted:
			_live_wanted = false
			_start_job("live")
	if _drive_pid >= 0 and not OS.is_process_running(_drive_pid):
		_drive_pid = -1
		_drive_button.sym = "play"
		_drive_button.queue_redraw()


func _exit_tree() -> void:
	_builder.wait()
	Convert.stop()
	if _drive_pid >= 0 and OS.is_process_running(_drive_pid):
		OS.kill(_drive_pid)


# ---------------------------------------------------------------- courses

func open_course(id: String) -> void:
	for entry: Dictionary in Plan.sources():
		if entry["id"] == id:
			_set_plan((entry["course"] as Dictionary).duplicate(true), entry["from"])
			return


func _set_plan(c: Dictionary, from: String, saved := true) -> void:
	plan = c
	source = from
	_saved_text = JSON.stringify(plan, "", false) if saved else ""
	_undo.clear()
	_redo.clear()
	sel = {"kind": "", "id": "", "point": -1}
	_geometry_changed = false
	_refresh_lines()
	_build_now()
	frame_all()
	_refresh_ui()


func new_course() -> void:
	var id := _free_id("course")
	_set_plan(Plan.blank(id, "Course", "shiverstone_peak"), "new", false)
	_geometry_changed = true
	_schedule_build()


func duplicate_course() -> void:
	var c := plan.duplicate(true)
	c["id"] = _free_id(str(plan["id"]))
	c["name"] = "%s 2" % str(plan.get("name", plan["id"]))
	if not c.has("stage"):
		c["stage"] = Plan.stage_of(plan)
	_set_plan(c, "new", false)


func _free_id(base: String) -> String:
	var taken := Plan.sources().map(func(e: Dictionary) -> String: return e["id"])
	var k := 2
	var id := base + "_2" if taken.has(base) or base == "course" else base
	while taken.has(id):
		k += 1
		id = "%s_%d" % [base, k]
	return id


func is_unsaved() -> bool:
	return JSON.stringify(plan, "", false) != _saved_text


func save() -> void:
	if plan.is_empty():
		return
	if _geometry_changed:
		_update_progress()
	var err := Plan.save(plan)
	if err != OK:
		_set_status("can't save (%s)" % error_string(err))
		return
	var got := Convert.all()
	_saved_text = JSON.stringify(plan, "", false)
	source = "editor"
	_set_status("" if got["code"] == 0 else "make_courses.mjs failed")
	_build_now()
	_refresh_ui()


# ---------------------------------------------------------------- editing and undo

## Call before changing the plan; the first call of a change keeps the undo step.
func begin_edit() -> void:
	if _in_edit:
		return
	_in_edit = true
	_undo.append(JSON.stringify(plan, "", false))
	if _undo.size() > UNDO_MOST:
		_undo.remove_at(0)
	_redo.clear()


## Call when a change is finished: the course is built again.
func end_edit(geometry := true) -> void:
	_in_edit = false
	if geometry:
		_geometry_changed = true
	_refresh_lines()
	_schedule_build()
	_refresh_ui()


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(JSON.stringify(plan, "", false))
	plan = JSON.parse_string(_undo.pop_back())
	_after_history()


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(JSON.stringify(plan, "", false))
	plan = JSON.parse_string(_redo.pop_back())
	_after_history()


func _after_history() -> void:
	_in_edit = false
	_geometry_changed = true
	if sel["kind"] in ["piece", "point", "prop", "feature"] and Plan.piece(plan, sel["id"]).is_empty():
		select("", "")
	if sel["kind"] == "joint" and not plan["joints"].has(sel["id"]):
		select("", "")
	_refresh_lines()
	_schedule_build()
	_refresh_ui()


func select(kind: String, id: String, point := -1) -> void:
	sel = {"kind": kind, "id": id, "point": point}
	_refresh_ui()


func selected_piece() -> Dictionary:
	if sel["kind"] in ["piece", "point", "prop", "feature"]:
		return Plan.piece(plan, sel["id"])
	return {}


func _refresh_lines(only: Array = []) -> void:
	if only.is_empty():
		lines.clear()
		for p: Dictionary in plan.get("pieces", []):
			lines[str(p["id"])] = Plan.line(plan, p)
	else:
		for p: Dictionary in only:
			lines[str(p["id"])] = Plan.line(plan, p)
	if overlay != null:
		overlay.queue_redraw()


func refresh_lines_at_joint(joint: String) -> void:
	_refresh_lines(Plan.pieces_at(plan, joint))


# ---------------------------------------------------------------- actions (the toolbar)

func can(action: String) -> bool:
	var p := selected_piece()
	var lap: Array = plan.get("lap", [])
	var is_last: bool = not p.is_empty() and not lap.is_empty() and lap[lap.size() - 1] is String and lap[lap.size() - 1] == p["id"]
	match action:
		"extend":
			return is_last and Plan.checks(plan).has("open") and str(p["type"]) != "launch"
		"cut":
			return not p.is_empty() and str(p["type"]) != "launch"
		"join":
			return not p.is_empty() and not Plan.next_of(plan, p).is_empty()
		"split":
			return not p.is_empty() and lap.has(p["id"]) and str(p["type"]) != "launch" and not p["from"].has("offset")
		"unsplit":
			return not p.is_empty() and Plan.way_of(plan, p["id"])[1] >= 0
		"loop":
			return is_last and Plan.checks(plan).has("open") and str(p["type"]) != "launch"
		"gap":
			return not p.is_empty() and not (plan.get("start", []) as Array).has(p["id"]) and not p["from"].has("offset") and not p["to"].has("offset")
		"delete":
			if sel["kind"] in ["point", "prop", "feature"]:
				return true
			return is_last and lap.size() > 1
	return false


func act(action: String) -> void:
	if not can(action):
		return
	var p := selected_piece()
	begin_edit()
	match action:
		"extend":
			var q := Plan.extend(plan, p)
			sel = {"kind": "piece", "id": q["id"], "point": -1}
		"cut":
			Plan.cut(plan, p)
		"join":
			Plan.join_next(plan, p)
		"split":
			var sid := Plan.make_split(plan, p)
			if sid != "":
				sel = {"kind": "piece", "id": Plan.split_of(plan, sid)["ways"][0]["pieces"][0], "point": -1}
		"unsplit":
			var id := Plan.unsplit(plan, Plan.way_of(plan, p["id"])[0])
			sel = {"kind": "piece", "id": id, "point": -1}
		"loop":
			Plan.close_loop(plan)
		"gap":
			Plan.toggle_gap(plan, p)
			sel = {"kind": "piece", "id": p["id"], "point": -1}
		"delete":
			if sel["kind"] == "feature":
				var feats: Array = p.get("features", [])
				var idx := int(sel["point"])
				if idx >= 0 and idx < feats.size():
					feats.remove_at(idx)
					if feats.is_empty():
						p.erase("features")
				elif p.has("set_piece"):
					p.erase("set_piece")
					p.erase("set_place")
				sel = {"kind": "piece", "id": p["id"], "point": -1}
			elif sel["kind"] == "prop":
				var props: Array = p.get("props", [])
				if int(sel["point"]) < props.size():
					props.remove_at(int(sel["point"]))
				if props.is_empty():
					p.erase("props")
				sel = {"kind": "piece", "id": p["id"], "point": -1}
			elif sel["kind"] == "point":
				Plan.remove_point(p, int(sel["point"]))
				sel = {"kind": "piece", "id": p["id"], "point": -1}
			else:
				Plan.remove_last(plan)
				var lap: Array = plan["lap"]
				sel = {"kind": "piece", "id": lap[lap.size() - 1], "point": -1} if lap[lap.size() - 1] is String else {"kind": "", "id": "", "point": -1}
	end_edit()


# ---------------------------------------------------------------- building

func _schedule_build() -> void:
	_build_in = 0.2
	_status_busy.text = "…"


func _update_progress() -> void:
	var got := Convert.preview(plan)
	if got["ok"]:
		Plan.set_progress(plan, Convert.seconds(got["data"]))


func _build_now() -> void:
	_build_in = -1.0
	_builder.wait()
	_live_wanted = false
	_full_wanted = false
	if plan.is_empty():
		return
	_status_busy.text = "…"
	if _geometry_changed:
		_update_progress()
	preview = Convert.preview(plan)
	if track != null:
		track.queue_free()
		track = null
	if preview["ok"]:
		# hand the data straight to the game's loader, so nothing stale is read back
		TrackData._files[preview["path"]] = [preview["data"]]
		track = Track.new()
		track.name = "Track"
		add_child(track)
		if not track.build(str(plan["id"]), preview["path"]):
			track.queue_free()
			track = null
	_clear_live()
	if preview.get("ok", false):
		_builder.seen(preview["data"], track)
	if track != null:
		world.hide_far()
		world.set_sky(track.data.stage, track)
		_lines_from_track()
	_status_busy.text = ""
	_refresh_status()


## The plan changed and isn't finished changing (a drag, a slider held): the pieces it moved are
## built again on the worker as soon as it's free, and shown in place of the track's own.
func live_edit() -> void:
	_live_wanted = true
	_build_in = -1.0


func _start_job(kind: String) -> void:
	_status_busy.text = "…"
	_builder.start({"plan": plan.duplicate(true), "kind": kind, "progress": kind == "full" and _geometry_changed,
			"text": JSON.stringify(plan, "", false), "started": Time.get_ticks_msec()})


## A job finished on the worker: put what it made in the scene.
func _take(done: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	var ms := Time.get_ticks_msec() - int(done["started"])
	var got: Dictionary = done.get("preview", {})
	if not got.get("ok", false):
		preview = got
		_status_busy.text = ""
		_refresh_status()
		return
	if done["kind"] == "live":
		live_ms = ms
		live_times = str(done.get("times", ""))
		preview = got
		var meshes: Array = done.get("meshes", [])
		if not meshes.is_empty():
			for i in meshes.size():
				var k: int = done["only"][i]
				if _live.has(k):
					(_live[k] as Node3D).free()
				var own := Node3D.new()
				own.name = "Live_%d" % k
				add_child(own)
				(meshes[i] as TrackMesh).place(own, true)
				_live[k] = own
			if track != null:
				for m: Node in track.get_children():
					if m is MeshInstance3D and m.has_meta(&"piece"):
						m.visible = not _live.has(int(m.get_meta(&"piece")))
		if done.has("data"):
			_redress(done["data"])
	else:
		full_ms = ms
		var seconds: Dictionary = done.get("seconds", {})
		if not seconds.is_empty() and JSON.stringify(plan, "", false) == str(done.get("text", "")):
			Plan.set_progress(plan, seconds)
			_geometry_changed = false
		preview = got
		if track != null:
			track.queue_free()
			track = null
		var t := Track.new()
		t.name = "Track"
		add_child(t)
		if t.build_from(done.get("prepared", {})):
			track = t
		else:
			t.queue_free()
		_clear_live()
		if track != null:
			world.hide_far()
			world.set_sky(track.data.stage, track)
			_lines_from_track()
	if not _builder.busy() and not _live_wanted and not _full_wanted:
		_status_busy.text = ""
	_refresh_status()
	take_ms = (Time.get_ticks_usec() - t0) / 1000.0


func _clear_live() -> void:
	for k: Variant in _live:
		(_live[k] as Node3D).queue_free()
	_live.clear()


# ---------------------------------------------------------------- test drive

func drive() -> void:
	if _drive_pid >= 0 and OS.is_process_running(_drive_pid):
		OS.kill(_drive_pid)
		_drive_pid = -1
		_drive_button.sym = "play"
		_drive_button.queue_redraw()
		return
	if _build_in >= 0.0:
		_build_now()
	if not preview.get("ok", false):
		_set_status("can't drive: the course didn't build")
		return
	var file := ProjectSettings.globalize_path("user://editor/drive.json")
	DirAccess.copy_absolute(preview["path"], file)
	var args := PackedStringArray(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(_drive_extra)
	args.append_array(["--", "--drive=" + file, "--course=" + str(plan["id"])])
	_drive_pid = OS.create_process(OS.get_executable_path(), args)
	if _drive_pid > 0:
		_drive_button.sym = "close"
		_drive_button.queue_redraw()


# ---------------------------------------------------------------- camera

func _update_cam() -> void:
	pitch = clampf(pitch, -1.55, -0.05)
	dist = clampf(dist, 4.0, 4000.0)
	var offset := Vector3(sin(yaw) * cos(pitch), -sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.position = pivot + offset
	cam.look_at(pivot, Vector3.UP if absf(pitch) < 1.54 else Vector3(-sin(yaw), 0, -cos(yaw)))
	# keep the pivot in the middle of the part of the view the panels leave open
	var per_px := 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5) / maxf(get_viewport().get_visible_rect().size.y, 1.0)
	cam.h_offset = (RIGHT_W - LEFT_W) * 0.5 * per_px
	cam.v_offset = (TOP_H - BOTTOM_H) * 0.5 * per_px
	if overlay != null:
		overlay.queue_redraw()


func orbit(by: Vector2) -> void:
	yaw -= by.x * 0.006
	pitch -= by.y * 0.006
	_top = false
	_update_cam()


func pan(by: Vector2) -> void:
	var k := dist * 0.0016
	var right := cam.global_basis.x
	var up := cam.global_basis.y
	pivot += (-right * by.x + up * by.y) * k
	_update_cam()


func zoom(steps: float) -> void:
	dist *= pow(1.15, steps)
	_update_cam()


func frame_points(points: PackedVector3Array) -> void:
	if points.is_empty():
		return
	var box := AABB(points[0], Vector3.ZERO)
	for v in points:
		box = box.expand(v)
	pivot = box.get_center()
	dist = maxf(box.size.length() * 0.9, 12.0)
	_update_cam()


func frame_all() -> void:
	var pts := PackedVector3Array()
	for id: String in lines:
		for q: Dictionary in lines[id]:
			pts.append(q["pos"])
	frame_points(pts)


func frame_selected() -> void:
	var pts := PackedVector3Array()
	match sel["kind"]:
		"piece", "point", "prop", "feature":
			for q: Dictionary in lines.get(sel["id"], []):
				pts.append(q["pos"])
		"joint":
			var j: Dictionary = plan["joints"][sel["id"]]
			var c := Plan.vec(j["pos"])
			var w := float(j["half_width"]) * 2.5
			pts.append_array([c - Vector3(w, w, w), c + Vector3(w, w, w)])
	if pts.is_empty():
		frame_all()
	else:
		frame_points(pts)


func toggle_top() -> void:
	if _top:
		yaw = _top_saved.x
		pitch = _top_saved.y
		_top = false
	else:
		_top_saved = Vector3(yaw, pitch, 0)
		pitch = -1.55
		_top = true
	_update_cam()
	_tools["top"].set_pressed_no_signal(_top)


## The piece under a point on screen, from the track's own collision and the game's map; then
## the nearest line on screen. "" if none.
func hit_track_at(at: Vector2) -> Dictionary:
	if track != null and track.map != null:
		var from := cam.project_ray_origin(at)
		var to := from + cam.project_ray_normal(at) * 5000.0
		var q := PhysicsRayQueryParameters3D.create(from, to, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var state = track.map.where(hit["position"])
			if state != null and state.piece >= 0 and state.piece < track.data.pieces.size():
				var built = track.data.pieces[state.piece]
				var pid: String = built.id
				if not Plan.piece(plan, pid).is_empty():
					var u := clampf(float(state.s) / maxf(float(built.length), 0.01), 0.02, 0.98)
					return {"id": pid, "at": snappedf(u, 0.001), "lat": snappedf(float(state.lat), 0.1), "world": hit["position"]}
	return {}


func set_place_kind(kind: String) -> void:
	place_kind = "" if place_kind == kind else kind
	if _tools.has("move_start"):
		_tools["move_start"].set_pressed_no_signal(place_kind == "move_start")
	_fill_inspector()
	if overlay != null:
		overlay.queue_redraw()


func place_feature_at(hit: Dictionary, kind: String) -> void:
	var pid: String = str(hit.get("id", ""))
	var p := Plan.piece(plan, pid)
	if p.is_empty() or kind == "":
		return
	if kind == "move_start":
		begin_edit()
		if Plan.move_start_to(plan, pid, float(hit.get("at", 0.0))):
			place_kind = ""
			if _tools.has("move_start"):
				_tools["move_start"].set_pressed_no_signal(false)
			end_edit(true)
			_set_status("Moved Starting Platform to %s" % pid)
		else:
			_undo.pop_back()
			_set_status("Click any main lap piece to move the Starting Platform")
		return
	begin_edit()
	var list := _ensure_features_list(p)
	var entry := _default_feature(p, kind, float(hit.get("at", 0.5)), float(hit.get("lat", 0.0)))
	list.append(entry)
	p["features"] = list
	sel = {"kind": "feature", "id": pid, "point": list.size() - 1}
	end_edit(kind == "pad")


func piece_at_screen(at: Vector2) -> String:
	if track != null and track.map != null:
		var from := cam.project_ray_origin(at)
		var to := from + cam.project_ray_normal(at) * 5000.0
		var q := PhysicsRayQueryParameters3D.create(from, to, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var state = track.map.where(hit["position"])
			if state != null and state.piece >= 0 and state.piece < track.data.pieces.size():
				var pid: String = track.data.pieces[state.piece].id
				if not Plan.piece(plan, pid).is_empty():
					return pid
	var best := ""
	var near := 18.0
	for id: String in lines:
		var prev := Vector2.INF
		for q: Dictionary in lines[id]:
			var v: Vector3 = q["pos"]
			if cam.is_position_behind(v):
				prev = Vector2.INF
				continue
			var s := cam.unproject_position(v)
			if prev != Vector2.INF:
				var d := Geometry2D.get_closest_point_to_segment(at, prev, s).distance_to(at)
				if d < near:
					near = d
					best = id
			prev = s
	return best


# ---------------------------------------------------------------- keys

func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var k := event as InputEventKey
	var ctrl := k.ctrl_pressed or k.meta_pressed
	var handled := true
	match k.keycode:
		KEY_Z when ctrl and k.shift_pressed:
			redo()
		KEY_Z when ctrl:
			undo()
		KEY_Y when ctrl:
			redo()
		KEY_S when ctrl:
			save()
		KEY_F:
			frame_selected()
		KEY_HOME:
			frame_all()
		KEY_T:
			toggle_top()
		KEY_DELETE, KEY_BACKSPACE:
			act("delete")
		KEY_ESCAPE:
			if place_kind != "":
				set_place_kind("")
			else:
				select("", "")
		KEY_F5:
			drive()
		_:
			handled = false
	if handled:
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- the UI

func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Look.theme()
	ui.add_child(root)

	overlay = Overlay.new()
	overlay.editor = self
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(overlay)

	# top bar
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", _bar_box(Vector4(14, 9, 14, 9)))
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.custom_minimum_size.y = TOP_H
	root.add_child(top)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	top.add_child(row)
	_course_button = W.Sym.new("track", "Courses: open any course, start a new one or copy this one", "", false)
	_course_button.plate = Look.WOOD_3
	_course_button.pressed.connect(_open_picker)
	row.add_child(_course_button)
	_tools["save"] = _tool(row, "save", "Save (Ctrl+S). Writes tools/courses/<id>.json and the game's course data, so the game can race it", save)
	_tools["undo"] = _tool(row, "undo", "Undo (Ctrl+Z)", undo)
	_tools["redo"] = _tool(row, "redo", "Redo (Ctrl+Y)", redo)
	row.add_child(_gap(18))
	_tools["extend"] = _tool(row, "extend", "Add a piece after this one (only at the open end of an unfinished lap). 40 m straight on, looking like this one", act.bind("extend"))
	_tools["cut"] = _tool(row, "cut", "Cut this piece in two at its middle, with a new joint there to shape it by", act.bind("cut"))
	_tools["join"] = _tool(row, "join", "Join this piece with the one after it, taking the joint between them away", act.bind("join"))
	_tools["split"] = _tool(row, "split", "Make this piece a split: two ways side by side that bow apart and meet again at its ends", act.bind("split"))
	_tools["unsplit"] = _tool(row, "unsplit", "Undo the split this piece is on: one plain piece between its ends again", act.bind("unsplit"))
	_tools["loop"] = _tool(row, "loop", "Close the lap: a launch from this open end up to a landing just before the lap line", act.bind("loop"))
	_tools["gap"] = _tool(row, "gap", "Break / Jump Gap: turn the selected piece into an open jump gap (or back into solid track)", act.bind("gap"))
	_tools["move_start"] = _tool(row, "track", "Move Start Platform: click anywhere on the track to move the starting platform and finish line there", func() -> void: set_place_kind("move_start"), true)
	_tools["move_start"].accent = Look.MUSTARD
	_tools["delete"] = _tool(row, "delete", "Delete (Del): the selected feature, prop, point, or last piece of the lap", act.bind("delete"))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	_tools["death"] = _tool(row, "death", "Show death planes (red out-of-bounds floor and side walls where racers get rescued)", func() -> void:
		_show_death = _tools["death"].button_pressed
		_rebuild_death_planes(), true)
	_tools["death"].accent = Look.CORAL
	_tools["lines"] = _tool(row, "lines", "Show every piece's middle line and joints over the track", func() -> void:
		_show_lines = _tools["lines"].button_pressed
		overlay.queue_redraw(), true)
	_tools["lines"].set_pressed_no_signal(true)
	_tools["top"] = _tool(row, "top", "Look straight down (T); again to go back", toggle_top, true)
	_tools["frame"] = _tool(row, "frame", "Frame the selection (F), or the whole course with nothing selected (Home)", frame_selected)
	row.add_child(_gap(10))
	_drive_button = W.Sym.new("play", "Test drive (F5): race this course in the game, as it is now. Press again to stop", "", false)
	_drive_button.plate = Look.CORAL.darkened(0.15)
	_drive_button.custom_minimum_size = Vector2(64, 40)
	_drive_button.pressed.connect(drive)
	row.add_child(_drive_button)

	# left: the pieces
	var left := PanelContainer.new()
	left.add_theme_stylebox_override("panel", _bar_box(Vector4(10, 10, 10, 10)))
	left.anchor_bottom = 1.0
	left.offset_top = TOP_H
	left.offset_bottom = -BOTTOM_H
	left.offset_right = LEFT_W
	root.add_child(left)
	var lscroll := ScrollContainer.new()
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(lscroll)
	_outline = VBoxContainer.new()
	_outline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_outline.add_theme_constant_override("separation", 3)
	lscroll.add_child(_outline)

	# right: the selection
	var right := PanelContainer.new()
	right.add_theme_stylebox_override("panel", _bar_box(Vector4(14, 12, 10, 12)))
	right.anchor_left = 1.0
	right.anchor_right = 1.0
	right.anchor_bottom = 1.0
	right.offset_left = -RIGHT_W
	right.offset_top = TOP_H
	right.offset_bottom = -BOTTOM_H
	root.add_child(right)
	var rscroll := ScrollContainer.new()
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(rscroll)
	_inspector = VBoxContainer.new()
	_inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector.add_theme_constant_override("separation", 10)
	rscroll.add_child(_inspector)

	# bottom: what's wrong, and the lap
	var bottom := PanelContainer.new()
	bottom.add_theme_stylebox_override("panel", _bar_box(Vector4(10, 3, 14, 3)))
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -BOTTOM_H
	root.add_child(bottom)
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 10)
	bottom.add_child(brow)
	_status_warn = W.Sym.new("warn", "", "0", false)
	_status_warn.custom_minimum_size = Vector2(56, 28)
	_status_warn.plate = Look.WOOD
	_status_warn.pressed.connect(_open_problems)
	brow.add_child(_status_warn)
	_status_text = Label.new()
	_status_text.add_theme_color_override("font_color", Look.DIM)
	_status_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brow.add_child(_status_text)
	_status_busy = Label.new()
	_status_busy.add_theme_color_override("font_color", Look.MUSTARD)
	brow.add_child(_status_busy)

	_picker = PopupPanel.new()
	root.add_child(_picker)
	_problems_popup = PopupPanel.new()
	root.add_child(_problems_popup)


func _bar_box(pad: Vector4) -> StyleBoxFlat:
	var b := Look.box(Look.WOOD, 0)
	b.content_margin_left = pad.x
	b.content_margin_top = pad.y
	b.content_margin_right = pad.z
	b.content_margin_bottom = pad.w
	b.shadow_color = Color(0, 0, 0, 0.35)
	b.shadow_size = 6
	return b


func _tool(row: Control, sym: String, tip: String, call: Callable, toggle := false) -> W.Sym:
	var b := W.Sym.new(sym, tip, "", toggle)
	if toggle:
		b.toggled.connect(func(_on: bool) -> void: call.call())
	else:
		b.pressed.connect(call)
	row.add_child(b)
	return b


func _gap(wide: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.x = wide
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _set_status(text: String) -> void:
	_status_text.text = text


func _refresh_ui() -> void:
	if _course_button == null:
		return
	var name := str(plan.get("name", plan.get("id", "")))
	_course_button.words = name + ("  •" if is_unsaved() else "")
	_course_button.custom_minimum_size.x = 50 + Look.Kit.font().get_string_size(_course_button.words, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 12
	_course_button.queue_redraw()
	_tools["save"].disabled = not is_unsaved()
	_tools["undo"].disabled = _undo.is_empty()
	_tools["redo"].disabled = _redo.is_empty()
	for a: String in ["extend", "cut", "join", "split", "unsplit", "loop", "gap", "delete"]:
		_tools[a].disabled = not can(a)
	for b: Control in _tools.values():
		b.queue_redraw()
	_fill_outline()
	_fill_inspector()
	_refresh_status()
	overlay.queue_redraw()


func _refresh_status() -> void:
	var problems := _problems()
	_status_warn.words = str(problems.size())
	_status_warn.plate = Look.CORAL.darkened(0.2) if not problems.is_empty() else Look.WOOD
	_status_warn.tooltip_text = "Nothing wrong" if problems.is_empty() else "What stops it racing:\n" + "\n".join(problems)
	_status_warn.queue_redraw()
	var parts: Array[String] = []
	if preview.get("ok", false):
		var data: Dictionary = preview["data"]
		var metres := 0.0
		for p: Dictionary in data["pieces"]:
			if p.get("lap", false) and int(p.get("way", -1)) <= 0:
				metres += float(p.get("length", 0.0))
		parts.append("%d m" % metres)
		parts.append("%.1f s" % float(data.get("lap_time", 0.0)))
		parts.append("× %d" % int(data.get("laps", 3)))
	if _status_text.text == "" or not _status_text.text.begins_with("can"):
		_status_text.text = "   ".join(parts)


func _problems() -> Array:
	var out: Array = []
	if Plan.checks(plan).has("open"):
		out.append("The lap isn't closed: select its last piece and add pieces, or close it with a launch")
	if Plan.checks(plan).has("no lap"):
		out.append("There's no lap")
	if not preview.get("ok", false):
		out.append("The converter failed: " + str(preview.get("output", "")).strip_edges().get_slice("\n", 0))
	for p: Variant in preview.get("problems", []):
		out.append(str(p))
	return out


func _open_problems() -> void:
	for c in _problems_popup.get_children():
		c.queue_free()
	var box := VBoxContainer.new()
	var problems := _problems()
	if problems.is_empty():
		return
	for text: String in problems:
		var l := Label.new()
		l.text = text
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 560
		box.add_child(l)
	_problems_popup.add_child(box)
	_problems_popup.popup(Rect2i(Vector2i(12, int(get_viewport().get_visible_rect().size.y - BOTTOM_H - 40 - problems.size() * 26)), Vector2i(600, 10)))


# ---------------------------------------------------------------- the course picker

func _open_picker() -> void:
	for c in _picker.get_children():
		c.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.custom_minimum_size.x = 300
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	var b_new := W.Sym.new("new", "A new course: the start and one piece to build on", "", false)
	b_new.pressed.connect(func() -> void:
		_picker.hide()
		_leave_then(new_course))
	actions.add_child(b_new)
	var b_copy := W.Sym.new("copy", "Copy this course under a new id, to change without touching the original", "", false)
	b_copy.pressed.connect(func() -> void:
		_picker.hide()
		duplicate_course())
	actions.add_child(b_copy)
	box.add_child(actions)
	box.add_child(HSeparator.new())
	for entry: Dictionary in Plan.sources():
		var b := W.Sym.new("", "%s (%s)" % [entry["id"], {"planner": "art/courses/courses.json", "more": "tools/more_courses.json",
				"editor": "tools/courses/"}.get(entry["from"], "")], entry["name"], false)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.plate = Look.WOOD_3 if entry["id"] == plan.get("id", "") else Look.WOOD_2
		var id: String = entry["id"]
		b.pressed.connect(func() -> void:
			_picker.hide()
			_leave_then(open_course.bind(id)))
		box.add_child(b)
	_picker.add_child(box)
	_picker.popup(Rect2i(Vector2i(12, int(TOP_H) + 4), Vector2i(320, 10)))


# ---------------------------------------------------------------- the outline (left)

func _fill_outline() -> void:
	for c in _outline.get_children():
		c.queue_free()
	if plan.is_empty():
		return
	_outline.add_child(W.heading("START"))
	for pid: String in plan.get("start", []):
		_outline_row(pid, 0)
	_outline.add_child(W.heading("LAP"))
	var first := true
	for step: Variant in plan.get("lap", []):
		if step is String:
			_outline_row(step, 0, "lap" if first else "")
		else:
			var sp := Plan.split_of(plan, str(step["split"]))
			var head := W.Sym.new("split", "", str(step["split"]), false)
			head.plate = Color(0, 0, 0, 0)
			head.custom_minimum_size.y = 30
			head.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_outline.add_child(head)
			for way: Dictionary in sp.get("ways", []):
				for wid: String in way["pieces"]:
					_outline_row(wid, 1)
		first = false
	if Plan.checks(plan).has("open"):
		var open := Label.new()
		open.text = "  …"
		open.add_theme_color_override("font_color", Look.CORAL)
		open.tooltip_text = "The lap isn't closed yet"
		open.mouse_filter = Control.MOUSE_FILTER_PASS
		_outline.add_child(open)


func _outline_row(pid: String, indent: int, mark := "") -> void:
	var p := Plan.piece(plan, pid)
	if p.is_empty():
		return
	var sym := mark
	if sym == "":
		sym = {"launch": "loop", "wave": "waves", "start": "flag"}.get(str(p["type"]), "")
	if sym == "" and p.has("waves"):
		sym = "waves"
	var b := W.Sym.new(sym, "", pid, false)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 32
	var on: bool = sel["id"] == pid and sel["kind"] in ["piece", "point", "prop", "feature"]
	b.plate = Look.TEAL.darkened(0.25) if on else Color(Look.WOOD_2, 0.6)
	if indent > 0:
		var holder := MarginContainer.new()
		holder.add_theme_constant_override("margin_left", 16 * indent)
		holder.add_child(b)
		_outline.add_child(holder)
	else:
		_outline.add_child(b)
	b.pressed.connect(func() -> void:
		select("piece", pid)
		frame_selected())


# ---------------------------------------------------------------- the inspector (right)

func _fill_inspector() -> void:
	for c in _inspector.get_children():
		c.queue_free()
	if plan.is_empty():
		return
	match sel["kind"]:
		"joint":
			_joint_panel(sel["id"])
		"piece", "point", "prop", "feature":
			var p := selected_piece()
			if not p.is_empty():
				_piece_panel(p)
		_:
			_course_panel()


func _title(sym: String, text: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var icon := W.Sym.new(sym, "", "", false)
	icon.disabled = false
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.plate = Look.WOOD_3
	row.add_child(icon)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 19)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	_inspector.add_child(row)


func _field(label: String, tip: String, from: float, to: float, value: float, apply: Callable, step := 0.1,
		hard_low := -INF, hard_high := INF, geometry := true) -> W.Field:
	var f := W.Field.new(label, tip, from, to, step, hard_low, hard_high)
	f.set_value(value)
	f.changed.connect(func(v: float, done: bool) -> void:
		begin_edit()
		apply.call(v)
		_refresh_lines()
		if done:
			end_edit(geometry)
		elif geometry:
			live_edit())
	_inspector.add_child(f)
	return f


func _course_panel() -> void:
	_title("settings", str(plan.get("name", plan["id"])))
	var name_box := LineEdit.new()
	name_box.text = str(plan.get("name", ""))
	name_box.tooltip_text = "The course's name, as the game shows it (its id, %s, stays)" % str(plan["id"])
	name_box.text_submitted.connect(func(t: String) -> void: _rename(t))
	name_box.focus_exited.connect(func() -> void: _rename(name_box.text))
	_inspector.add_child(name_box)
	_field("Laps", "How many laps a race is. Default 3", 1, 9, float(plan.get("laps", 3)),
			func(v: float) -> void: plan["laps"] = int(round(v)), 1.0, 1, 99, false)
	_inspector.add_child(W.heading("STAGE"))
	var stage := OptionButton.new()
	stage.tooltip_text = "Which stage's look it wears: track colours, scenery round it and sky"
	var names := {}
	for e: Dictionary in Plan.sources():
		names[e["id"]] = e["name"]
	for s: String in Plan.STAGES:
		stage.add_item(str(names.get(s, s)))
		if s == Plan.stage_of(plan):
			stage.select(stage.item_count - 1)
	stage.item_selected.connect(func(i: int) -> void:
		begin_edit()
		plan["stage"] = Plan.STAGES[i]
		end_edit(false))
	_inspector.add_child(stage)
	var playable := W.Sym.new("ok", "On: the game lists it with its other courses, once nothing is wrong with it. Off: only the test drive races it", "Listed", true)
	playable.accent = Look.TEAL
	playable.set_pressed_no_signal(bool(plan.get("playable", false)))
	playable.toggled.connect(func(on: bool) -> void:
		begin_edit()
		plan["playable"] = on
		end_edit(false))
	_inspector.add_child(playable)
	var variety := W.Sym.new("auto", "On: as the game loads the course it reshapes pieces for variety (wider, narrower, banked; split ways pushed apart, up and down), so they race differently from how they're drawn here. Off: it races exactly as drawn. The game's courses have it on; new ones start with it off", "Variety", true)
	variety.accent = Look.TEAL
	variety.set_pressed_no_signal(bool(plan.get("variety", true)))
	variety.toggled.connect(func(on: bool) -> void:
		begin_edit()
		if on:
			plan.erase("variety")
		else:
			plan["variety"] = false
		end_edit())
	_inspector.add_child(variety)


func _joint_panel(jid: String) -> void:
	var j: Dictionary = plan["joints"][jid]
	var is_line := jid == str(plan.get("lap_line", {}).get("joint", ""))
	_title("lap" if is_line else "point", jid)
	var pos := Plan.vec(j["pos"])
	_inspector.add_child(W.heading("PLACE"))
	for axis: int in 3:
		var key: String = ["x", "y", "z"][axis]
		_field(key.to_upper(), "Where the joint is, in metres (Y is height). The pieces meeting here bend to follow",
				pos[axis] - 200.0, pos[axis] + 200.0, pos[axis], func(v: float) -> void: Plan.set_joint(plan, jid, key, v))
	_inspector.add_child(W.heading("SHAPE"))
	_field("Heading", "Which way the track runs through the joint, in degrees: 0 is up the map, 90 is right",
			-360, 360, float(j["heading"]), func(v: float) -> void: Plan.set_joint(plan, jid, "heading", v), 0.5)
	_field("Slope", "How steeply the track falls through the joint, in degrees (+ is downhill). Default %s. Steeper is faster; over 45 can't be built" % str(j["slope"]),
			-30, 45, float(j["slope"]), func(v: float) -> void: Plan.set_joint(plan, jid, "slope", v), 0.5, -45, 45)
	_field("Width", "Half the track's width here, in metres (middle to edge). Every piece meeting here matches it",
			1, 40, float(j["half_width"]), func(v: float) -> void: Plan.set_joint(plan, jid, "half_width", v), 0.5, 1, 200)


func _piece_panel(p: Dictionary) -> void:
	var kind := str(p["type"])
	_title({"launch": "loop", "start": "flag", "wave": "waves"}.get(kind, "track"), str(p["id"]))
	var ends := HBoxContainer.new()
	ends.add_theme_constant_override("separation", 6)
	for side: String in ["from", "to"]:
		var jid := str(p[side]["joint"])
		var b := W.Sym.new("point", "The joint at its %s: select it to move, turn or widen it" % ("start" if side == "from" else "end"),
				("→ " if side == "to" else "") + jid, false)
		b.pressed.connect(func() -> void: select("joint", jid))
		ends.add_child(b)
	_inspector.add_child(ends)
	if kind == "launch":
		var A := Plan.arc(plan, p)
		_inspector.add_child(W.heading("FLIGHT"))
		_field("Time", "Seconds in the air, from take-off to landing. Longer flies higher. Default %s" % str(p["launch"].get("time", 2)),
				0.5, 8, float(p["launch"].get("time", 2.0)), func(v: float) -> void: p["launch"]["time"] = snappedf(v, 0.01), 0.05, 0.1, 30)
		if not A.is_empty():
			var top := float(A["vy"]) * float(A["vy"]) / (2.0 * float(A["g"]))
			var info := Label.new()
			info.text = "↑ %d m   → %d m" % [int(top), int(float(A["vh"]) * float(A["T"]))]
			info.add_theme_color_override("font_color", Look.DIM)
			info.tooltip_text = "How high it flies above take-off, and how far it goes"
			_inspector.add_child(info)
		return
	var m := Plan.measure(plan, p)
	_inspector.add_child(W.heading("RUN"))
	var lay := func(key: String, v: float) -> void:
		var now := Plan.measure(plan, p)
		now[key] = v
		Plan.relay(plan, p, float(now["length"]), float(now["turn"]), float(now["drop"]))
	_field("Length", "How long the piece is, in metres seen from above. Changing it lays the piece out again as one even bend, and moves the joint at its end",
			5, 300, float(m["length"]), func(v: float) -> void: lay.call("length", v), 1.0, 2, 5000)
	_field("Turn", "How far it turns, in degrees: + right, − left. Lays it out again as one even bend",
			-180, 180, float(m["turn"]), func(v: float) -> void: lay.call("turn", v), 1.0, -340, 340)
	_field("Drop", "How far it falls from start to end, in metres (− climbs). Lays it out again",
			-20, 80, float(m["drop"]), func(v: float) -> void: lay.call("drop", v), 0.5, -500, 1000)
	var points := HBoxContainer.new()
	points.add_theme_constant_override("separation", 6)
	var add := W.Sym.new("plus", "Add a shaping point to the line, in its longest gap. Drag points in the view", "", false)
	add.pressed.connect(func() -> void:
		begin_edit()
		var i := Plan.add_point(plan, p)
		sel = {"kind": "point", "id": p["id"], "point": i}
		end_edit())
	points.add_child(add)
	var take := W.Sym.new("minus", "Take the selected shaping point away (Del)", "", false)
	take.disabled = sel["kind"] != "point"
	take.pressed.connect(act.bind("delete"))
	points.add_child(take)
	var count := Label.new()
	count.text = "%d" % ((p["points"] as Array).size() - 2)
	count.add_theme_color_override("font_color", Look.DIM)
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count.tooltip_text = "Shaping points between its two joints"
	count.mouse_filter = Control.MOUSE_FILTER_PASS
	points.add_child(count)
	_inspector.add_child(points)

	# the cross-section
	_inspector.add_child(W.heading("SHAPE"))
	var shapes := W.Choice.new([
		["trough", "trough", "Trough: a gentle U, the usual shape"],
		["halfpipe", "halfpipe", "Halfpipe: tall, steep sides to ride up"],
		["flat", "flat", "Flat across"],
		["bank", "bank", "Banked: one side raised (the side is set below)"],
		["ridge", "ridge", "Ridge: higher in the middle, falling away to both sides"],
		["sheet", "sheet", "Sheet: wide and nearly flat, sides just lifting"],
	])
	shapes.set_picked(_shape_of(p))
	shapes.picked.connect(func(key: String) -> void:
		begin_edit()
		_set_shape(p, key)
		end_edit())
	_inspector.add_child(shapes)
	var mid: Dictionary = _numbers(p)["middle"]
	_field("Sides", "How high the sides stand above the middle at the edge, in metres (− below). 0 is flat across",
			-4, 12, float(mid["side_height"]), func(v: float) -> void: _set_middle(p, "side_height", v), 0.1, -50, 50)
	_field("Curve", "How the sides rise: 1 is straight up from the middle, 2 to 3 a round U, higher keeps the middle flat and the rise at the edge",
			1, 6, float(mid["curve"]), func(v: float) -> void: _set_middle(p, "curve", v), 0.1, 0.3, 20)
	_field("Tilt", "Tilts the whole floor across, in degrees: + falls to the right. Every piece starts and ends level",
			-20, 20, float(mid["cross_deg"]), func(v: float) -> void: _set_middle(p, "cross_deg", v), 0.5, -40, 40)
	var hw_mid := Plan.table(p.get("half_width", 9.0), 0.5)
	for side: String in ["left", "right"]:
		var more := float((p.get("widen", {}) as Dictionary).get(side, 0.0))
		_field("Left width" if side == "left" else "Right width",
				"How wide the %s half of the track is in the middle of the piece, in metres from the centre line. It goes back to the joints' width over 20 m at each end, so pieces still meet. Default %s (the joints' width)" % [side, str(snappedf(hw_mid, 0.1))],
				1, maxf(40.0, hw_mid * 3.0), hw_mid + more, func(v: float) -> void:
					var widen: Dictionary = p.get("widen", {})
					widen[side] = snappedf(v - hw_mid, 0.1)
					if is_zero_approx(float(widen.get("left", 0.0))) and is_zero_approx(float(widen.get("right", 0.0))):
						p.erase("widen")
					else:
						p["widen"] = widen, 0.1, 0.5, 400)
	if str(p.get("profile", "")) == "bank":
		var sides := W.Choice.new([["left", "bank", "The left side is the raised one"], ["right", "bank", "The right side is the raised one"]])
		(sides.buttons["right"] as W.Sym).sym = "bank"
		sides.set_picked(str(p.get("bank_side", "left")))
		sides.picked.connect(func(key: String) -> void:
			begin_edit()
			p["bank_side"] = key
			end_edit())
		(sides.buttons["left"] as W.Sym).words = "L"
		(sides.buttons["right"] as W.Sym).words = "R"
		for b: W.Sym in sides.buttons.values():
			b.custom_minimum_size.x = 62
		_inspector.add_child(sides)
	var bank: Dictionary = p.get("bank", {"gain": 0, "max_deg": 0})
	_field("Banking", "Leans the track into its bends: degrees of lean for each unit of bend. 0 is none", 0, 400,
			float(bank.get("gain", 0)), func(v: float) -> void:
				if not p.has("bank"):
					p["bank"] = {"gain": 0, "max_deg": 0}
				p["bank"]["gain"] = snappedf(v, 0.1), 1.0, 0, 5000)
	_field("Lean most", "The most it may lean in a bend, in degrees", 0, 40, float(bank.get("max_deg", 0)),
			func(v: float) -> void:
				if not p.has("bank"):
					p["bank"] = {"gain": 0, "max_deg": 0}
				p["bank"]["max_deg"] = snappedf(v, 0.5), 0.5, 0, 80)
	var cover := HBoxContainer.new()
	cover.add_theme_constant_override("separation", 6)
	var roofed := W.Sym.new("roof", "Tunnel: a roof over it", "", true)
	roofed.accent = Look.TEAL
	roofed.set_pressed_no_signal(not (p.get("roof", []) as Array).is_empty())
	roofed.toggled.connect(func(on: bool) -> void:
		begin_edit()
		if on:
			p["roof"] = [{"from": 0.1, "to": 0.9, "height": 8.5}]
		else:
			p.erase("roof")
		end_edit())
	cover.add_child(roofed)
	var raised := W.Sym.new("posts", "Bridge: on posts, with open air below", "", true)
	raised.accent = Look.TEAL
	raised.set_pressed_no_signal(bool(p.get("raised", false)))
	raised.toggled.connect(func(on: bool) -> void:
		begin_edit()
		if on:
			p["raised"] = true
		else:
			p.erase("raised")
		end_edit())
	cover.add_child(raised)
	_inspector.add_child(cover)
	if not (p.get("roof", []) as Array).is_empty():
		var roof: Dictionary = p["roof"][0]
		_field("Roof", "How high the roof is above the middle of the floor, in metres", 3, 20, float(roof.get("height", 8.5)),
				func(v: float) -> void: roof["height"] = snappedf(v, 0.1), 0.1, 2.5, 100)

	# edges
	_inspector.add_child(W.heading("EDGES"))
	for side: String in ["left", "right"]:
		var open := str(p.get("open_edge", "")) in [side, "both"]
		var e: Dictionary = p["edge_" + side] if p.get("edge_" + side) is Dictionary else {"type": "drop" if open else "wall"}
		var choice := W.Choice.new([
			["wall", "wall", "%s: a lip and rim to keep you on" % side.capitalize()],
			["soft", "soft", "%s: deep snow or sand that slows you, then a fence" % side.capitalize()],
			["rail", "rail", "%s: a rail" % side.capitalize()],
			["drop", "drop", "%s: open, a drop you can fall off" % side.capitalize()],
		])
		var tag := Label.new()
		tag.text = "L" if side == "left" else "R"
		tag.add_theme_color_override("font_color", Look.DIM)
		tag.custom_minimum_size = Vector2(16, 38)
		tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		choice.add_child(tag)
		choice.move_child(tag, 0)
		choice.set_picked(str(e.get("type", "wall")))
		var key := "edge_" + side
		choice.picked.connect(func(t: String) -> void:
			begin_edit()
			p[key] = {"type": t, "width": 4} if t == "soft" else {"type": t}
			end_edit())
		_inspector.add_child(choice)
		if str(e.get("type", "")) == "soft":
			_field("Soft", "How wide the slow snow or sand beside the %s edge is, in metres" % side, 1, 12, float(e.get("width", 4)),
					func(v: float) -> void: p[key]["width"] = snappedf(v, 0.1), 0.1, 0.5, 60)
		var own_lip: float = EDGE_LIP.get(str(e.get("type", "wall")), 1.3)
		_field("Wall", "How high the %s edge stands above the floor, in metres: the lip you bump against. 0 is level with the floor. Default %s for this kind of edge" % [side, str(own_lip)],
				0, 6, float(e.get("height", own_lip)), func(v: float) -> void:
					if not p.get(key) is Dictionary:
						p[key] = e.duplicate()
					p[key]["height"] = snappedf(v, 0.05), 0.05, 0, 40)

	# ground
	_inspector.add_child(W.heading("GROUND"))
	var table := Plan.surface_table(plan)
	var options: Array = []
	for s: String in table:
		options.append([s, "", _surface_tip(s, table[s]), s])
	var ground := W.Choice.new(options)
	for s: String in ground.buttons:
		(ground.buttons[s] as W.Sym).plate = _surface_colour(table[s]).darkened(0.45)
		(ground.buttons[s] as W.Sym).custom_minimum_size.y = 32
	ground.set_picked(str(p.get("surface", "slide")))
	ground.picked.connect(func(s: String) -> void:
		begin_edit()
		p["surface"] = s
		end_edit())
	_inspector.add_child(ground)

	# on the track (hand-place any number of ramps, rings, boost pads, rails, belts, shortcuts, loops!)
	_inspector.add_child(W.heading("PLACE ON TRACK (CLICK TO DROP)"))
	var place_row := HFlowContainer.new()
	place_row.add_theme_constant_override("h_separation", 5)
	place_row.add_theme_constant_override("v_separation", 5)
	var place_defs := [
		["ramp", "sp_ramp", "Ramp", "Click anywhere on the track to place a Jump Ramp"],
		["ring", "sp_ring", "Ring", "Click anywhere on the track to place a Boost Ring"],
		["pad", "sp_pad", "Pad", "Click anywhere on the track to place a Boost Pad"],
		["rail_left", "sp_rail_left", "L Rail", "Click anywhere on the track to place a Left Grind Rail"],
		["rail_right", "sp_rail_right", "R Rail", "Click anywhere on the track to place a Right Grind Rail"],
		["belt", "sp_belt", "Belt", "Click anywhere on the track to place a Water Conveyor Belt"],
		["shortcut", "sp_shortcut", "Shortcut", "Click anywhere on the track to place a Raised Shortcut"],
		["loop", "sp_loop", "Loop", "Click anywhere on the track to place a 360 Loop Tunnel"],
		["move_start", "track", "Move Start", "Click anywhere on the track to move the Starting Platform & Start/Finish line there"],
	]
	for pd: Array in place_defs:
		var pk: String = pd[0]
		var pb := W.Sym.new(pd[1], pd[3], pd[2], true)
		pb.accent = Look.MUSTARD
		pb.set_pressed_no_signal(place_kind == pk)
		pb.pressed.connect(set_place_kind.bind(pk))
		place_row.add_child(pb)
	_inspector.add_child(place_row)
	if place_kind != "":
		var hint := Label.new()
		hint.text = "Click track to drop %s  •  Esc to stop" % place_kind.replace("_", " ")
		hint.add_theme_color_override("font_color", Look.MUSTARD)
		hint.add_theme_font_size_override("font_size", 12)
		_inspector.add_child(hint)
	_features_list_section(p)
	var extras := HBoxContainer.new()
	extras.add_theme_constant_override("separation", 6)
	var waves := W.Sym.new("waves", "Hills: a row of rolling hills to time your jumps on", "", true)
	waves.accent = Look.TEAL
	waves.set_pressed_no_signal(p.has("waves"))
	waves.toggled.connect(func(on: bool) -> void:
		begin_edit()
		if on:
			p["waves"] = {"count": 4, "height": 1.8, "grow": 0, "broad": 0.1}
		else:
			p.erase("waves")
		end_edit())
	extras.add_child(waves)
	var items := W.Sym.new("items", "Item bubbles: a row across the middle of the piece", "", true)
	items.accent = Look.TEAL
	items.set_pressed_no_signal(not (p.get("bubbles", []) as Array).is_empty())
	items.toggled.connect(func(on: bool) -> void:
		begin_edit()
		if on:
			p["bubbles"] = [{"row": "row_" + str(p["id"]), "at": 0.5, "lats": [-6, -2, 2, 6], "strong_lats": []}]
		else:
			p.erase("bubbles")
		end_edit(false))
	extras.add_child(items)
	_inspector.add_child(extras)
	if p.has("waves"):
		var wv: Dictionary = p["waves"]
		_field("Hills", "How many hills", 1, 12, float(wv.get("count", 4)), func(v: float) -> void: wv["count"] = int(round(v)), 1.0, 1, 60)
		_field("Height", "How tall the hills are, in metres. Default 1.8", 0.2, 5, float(wv.get("height", 1.8)),
				func(v: float) -> void: wv["height"] = snappedf(v, 0.05), 0.05, 0.05, 30)
	_props_section(p)


func _surface_tip(s: String, t: Dictionary) -> String:
	var how := "slippery" if float(t.get("friction", 0.035)) < 0.1 else "slow, grippy"
	return "%s: %s%s" % [s, how, ", you can walk on it" if bool(t.get("walk", false)) else ""]


func _surface_colour(t: Dictionary) -> Color:
	var pal: Dictionary = TrackMesh.PALETTES.get(Plan.stage_of(plan), {})
	if bool(t.get("walk", false)):
		return pal.get("walk", TrackMesh.WALK)
	if float(t.get("friction", 0.0)) > 0.2:
		return pal.get("rough", TrackMesh.ROUGH)
	return pal.get("ice", TrackMesh.ICE)


func _numbers(p: Dictionary) -> Dictionary:
	if not p.get("profile_numbers") is Dictionary:
		var none := {"cross_deg": 0, "side_height": 3.2, "curve": 2.6}
		p["profile_numbers"] = {"start": {"cross_deg": 0, "side_height": 0, "curve": 2.6}, "middle": none,
				"end": {"cross_deg": 0, "side_height": 0, "curve": 2.6}}
		if not p.has("profile"):
			p["profile"] = "trough"
	return p["profile_numbers"]


func _set_middle(p: Dictionary, key: String, v: float) -> void:
	_numbers(p)["middle"][key] = snappedf(v, 0.01)


func _shape_of(p: Dictionary) -> String:
	var prof := str(p.get("profile", "trough"))
	if prof == "trough" and p.get("profile_numbers") is Dictionary and float(p["profile_numbers"]["middle"]["side_height"]) >= 4.0:
		return "halfpipe"
	if prof in ["slope", "tunnel_floor"]:
		return "trough"
	return prof


func _set_shape(p: Dictionary, key: String) -> void:
	var n := _numbers(p)
	var mid: Dictionary = n["middle"]
	var presets := {"trough": ["trough", 2.4, 2.6], "halfpipe": ["trough", 5.0, 2.0], "flat": ["flat", 0.0, 2.0],
			"bank": ["bank", 3.0, 2.6], "ridge": ["ridge", -0.6, 2.0], "sheet": ["sheet", 1.0, 2.0]}
	var got: Array = presets[key]
	p["profile"] = got[0]
	mid["side_height"] = got[1]
	mid["curve"] = got[2]
	if key == "bank" and not p.has("bank_side"):
		p["bank_side"] = "left"


func _rename(text: String) -> void:
	text = text.strip_edges()
	if text == "" or text == str(plan.get("name", "")):
		return
	begin_edit()
	plan["name"] = text
	end_edit(false)


## The lines as the game built them (its variety pass may have moved them off the plan's).
func _lines_from_track() -> void:
	for p in track.data.pieces:
		if p.launch >= 0 or not lines.has(p.id):
			continue
		var pts: Array = []
		var every := maxi(1, int(round(2.0 / maxf(p.step, 0.01))))
		for i in range(0, p.n, every):
			pts.append({"pos": p.pos[i], "heading": rad_to_deg(p.heading[i]), "hw": (p.half_left[i] + p.half_right[i]) * 0.5,
					"u": float(i) / maxf(p.n - 1, 1)})
		if (p.n - 1) % every != 0:
			var i: int = p.n - 1
			pts.append({"pos": p.pos[i], "heading": rad_to_deg(p.heading[i]), "hw": (p.half_left[i] + p.half_right[i]) * 0.5, "u": 1.0})
		lines[p.id] = pts
	_rebuild_death_planes()
	overlay.queue_redraw()


## Draws the exact TrackMap.is_off() death floor (-2.5 m below track) and side walls in translucent red.
func _rebuild_death_planes() -> void:
	if track == null:
		return
	var old := track.get_node_or_null("DeathPlanes")
	if old != null:
		track.remove_child(old)
		old.queue_free()
	if not _show_death or track.map == null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var floor_col := Color(0.95, 0.16, 0.18, 0.28)
	var wall_col := Color(0.98, 0.28, 0.18, 0.18)
	for p in track.data.pieces:
		if p.launch >= 0 or p.n < 2:
			continue
		var step := maxi(1, int(round(3.0 / maxf(p.step, 0.01))))
		var idxs: Array[int] = []
		for i in range(0, p.n, step):
			idxs.append(i)
		if idxs[idxs.size() - 1] != p.n - 1:
			idxs.append(p.n - 1)
		var prev_l := Vector3.ZERO
		var prev_r := Vector3.ZERO
		var prev_lt := Vector3.ZERO
		var prev_rt := Vector3.ZERO
		for k in idxs.size():
			var s: float = float(idxs[k]) * float(p.step)
			var lim: Vector2 = track.map.limits(p.index, s)
			var bl: Vector3 = track.map.surface_point(p.index, s, lim.x, -2.5)
			var br: Vector3 = track.map.surface_point(p.index, s, lim.y, -2.5)
			var tl: Vector3 = track.map.surface_point(p.index, s, lim.x, 5.0)
			var tr: Vector3 = track.map.surface_point(p.index, s, lim.y, 5.0)
			if k > 0:
				# Bottom death floor (-2.5 m)
				st.set_color(floor_col)
				st.add_vertex(prev_l); st.add_vertex(prev_r); st.add_vertex(bl)
				st.add_vertex(prev_r); st.add_vertex(br); st.add_vertex(bl)
				# Left side death wall
				st.set_color(wall_col)
				st.add_vertex(prev_l); st.add_vertex(bl); st.add_vertex(prev_lt)
				st.add_vertex(bl); st.add_vertex(tl); st.add_vertex(prev_lt)
				# Right side death wall
				st.add_vertex(prev_r); st.add_vertex(prev_rt); st.add_vertex(br)
				st.add_vertex(br); st.add_vertex(prev_rt); st.add_vertex(tr)
			prev_l = bl; prev_r = br; prev_lt = tl; prev_rt = tr
	var mi := MeshInstance3D.new()
	mi.name = "DeathPlanes"
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = false
	mi.material_override = mat
	track.add_child(mi)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_leave_then(func() -> void: get_tree().quit())


## Does `then` straight away, or first asks what to do with unsaved changes: save them, drop
## them, or stay.
func _leave_then(then: Callable) -> void:
	if not is_unsaved():
		then.call()
		return
	var ask := PopupPanel.new()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var l := Label.new()
	l.text = "%s  •" % str(plan.get("name", plan.get("id", "")))
	l.add_theme_font_size_override("font_size", 18)
	box.add_child(l)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var keep := W.Sym.new("save", "Save the changes, then go on", "", false)
	keep.plate = Look.TEAL.darkened(0.2)
	keep.pressed.connect(func() -> void:
		ask.hide()
		save()
		then.call())
	row.add_child(keep)
	var drop := W.Sym.new("delete", "Drop the changes and go on", "", false)
	drop.plate = Look.CORAL.darkened(0.2)
	drop.pressed.connect(func() -> void:
		ask.hide()
		_saved_text = JSON.stringify(plan, "", false)
		then.call())
	row.add_child(drop)
	var stay := W.Sym.new("close", "Stay here, with the changes", "", false)
	stay.pressed.connect(ask.hide)
	row.add_child(stay)
	box.add_child(row)
	ask.add_child(box)
	ask.popup_hide.connect(ask.queue_free)
	ui.get_child(0).add_child(ask)
	ask.popup_centered()


# ---------------------------------------------------------------- set pieces and props

const FEATURE_OF_USE := {"tunnel": "loop", "shortcut": "shortcut", "jump": "ramp", "belt": "belt", "ring": "ring"}
const PROP_OF_STAGE := {"shiverstone_peak": "pine", "glacial_pass": "crystal", "beach": "palm", "aurora_highway": "crystal",
		"underwater": "kelp", "whale": "barrel", "pirate_ship": "barrel", "magic_castle": "tower"}


## The built piece of a plan piece, or null.
func built_piece(id: String) -> RefCounted:
	if track == null or track.data == null:
		return null
	for q in track.data.pieces:
		if q.id == id:
			return q
	return null


## The set piece on a plan piece: its own (set_piece), or the one the game picked; "" for none.
func feature_of(p: Dictionary) -> String:
	var own := str(p.get("set_piece", ""))
	if own == "none":
		return ""
	if own != "":
		return own
	var q := built_piece(str(p["id"]))
	if q == null or track.features == null or not track.features.used_pieces.has(q.index):
		return ""
	var used := str(track.features.used_pieces[q.index])
	if used == "rail":
		for rail: Dictionary in track.features.rails:
			if int(rail.get("piece", -1)) == q.index:
				return "rail_left" if float(rail.get("lat", 0.0)) < 0.0 else "rail_right"
		return "rail_right"
	return str(FEATURE_OF_USE.get(used, ""))


## Returns all hand-placed features on `p` (migrating legacy single `set_piece` transparently for reading).
func features_of(p: Dictionary) -> Array:
	var list: Array = p.get("features", [])
	if not list.is_empty():
		return list
	var sp := str(p.get("set_piece", ""))
	if sp != "" and sp != "none":
		var entry := feature_place(p, sp)
		entry["kind"] = sp
		return [entry]
	return []


func _ensure_features_list(p: Dictionary) -> Array:
	if p.has("features") and p["features"] is Array:
		return p["features"]
	var list: Array = []
	var sp := str(p.get("set_piece", ""))
	if sp != "" and sp != "none":
		var entry := feature_place(p, sp)
		entry["kind"] = sp
		list.append(entry)
		p.erase("set_piece")
		p.erase("set_place")
	p["features"] = list
	return list


func _default_feature(p: Dictionary, kind: String, u: float, lat: float) -> Dictionary:
	var entry := feature_place(p, kind)
	entry["kind"] = kind
	entry["at"] = snappedf(clampf(u, 0.02, 0.98), 0.001)
	if entry.has("lat") or kind == "pad":
		entry["lat"] = snappedf(lat, 0.1)
	return entry


## A set piece's place: {at, lat, length, height} that apply to its kind, its own numbers over the
## kind's (the same sums as TrackFeatures._place).
func feature_place(p: Dictionary, kind: String) -> Dictionary:
	var q := built_piece(str(p["id"]))
	var length := float(q.length) if q != null else Plan.length_of(plan, p)
	var min_w: float = track.features._min_half_width(q) if q != null and track.features != null else 6.0
	var own: Dictionary = {}
	match kind:
		"loop":
			own = {"at": 0.5, "length": clampf(length * 0.68, 22.0, 90.0), "height": clampf(min_w * 0.72, 6.2, 8.0)}
		"shortcut":
			own = {"at": 0.49, "lat": minf(min_w * 0.5, 5.0), "length": clampf(length * 0.6, 18.0, 90.0), "height": 3.6}
		"ramp":
			own = {"at": 0.42, "lat": 0.0, "length": 9.6, "height": 2.35}
		"rail_left", "rail_right":
			own = {"at": 0.49, "lat": (-1.0 if kind == "rail_left" else 1.0) * minf(min_w * 0.46, 4.4), "length": clampf(length * 0.5, 16.0, 80.0), "height": 0.92}
		"belt":
			var a := length * 0.16
			var b := minf(length * 0.84, a + 36.0)
			own = {"at": (a + b) * 0.5 / maxf(length, 0.01), "lat": 0.0, "length": b - a}
		"ring":
			own = {"at": 0.55, "lat": 0.0, "height": 2.5}
		"pad":
			own = {"at": 0.5, "lat": 0.0}
	if str(p.get("set_piece", "")) == kind:
		var put: Dictionary = p.get("set_place", {})
		for k: String in own:
			if put.has(k):
				own[k] = float(put[k])
	return own


## Changes one number of the piece's feature at index `idx` (or legacy set_piece).
func set_feature_at(p: Dictionary, idx: int, key: String, v: float) -> void:
	var list := _ensure_features_list(p)
	if idx < 0 or idx >= list.size():
		return
	var feat: Dictionary = list[idx]
	feat[key] = snappedf(v, 0.001 if key == "at" else 0.05)


## Backwards-compatible wrapper for single-feature callers.
func set_feature(p: Dictionary, kind: String, key: String, v: float) -> void:
	var list := _ensure_features_list(p)
	if list.is_empty():
		list.append(_default_feature(p, kind, 0.5, 0.0))
	set_feature_at(p, 0, key, v)


func _features_list_section(p: Dictionary) -> void:
	var feats := features_of(p)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	if feats.is_empty():
		var no_auto := W.Sym.new("none", "Keep this piece empty (stop the game auto-placing a feature here)", "Block auto", true)
		no_auto.accent = Look.TEAL
		no_auto.set_pressed_no_signal(str(p.get("set_piece", "")) == "none")
		no_auto.toggled.connect(func(on: bool) -> void:
			begin_edit()
			if on:
				p["set_piece"] = "none"
			else:
				p.erase("set_piece")
			end_edit(false))
		row.add_child(no_auto)
	for i in feats.size():
		var f: Dictionary = feats[i]
		var fk := str(f.get("kind", "ramp"))
		var b := W.Sym.new("sp_" + fk, "Select this %s (drag its diamond in 3D to move)" % fk, "%d %s" % [i + 1, fk.replace("_", " ")], true)
		b.accent = Look.MUSTARD
		b.set_pressed_no_signal(sel["kind"] == "feature" and int(sel["point"]) == i)
		b.pressed.connect(select.bind("feature", str(p["id"]), i))
		row.add_child(b)
	_inspector.add_child(row)
	if sel["kind"] != "feature":
		return
	var idx := int(sel["point"])
	if idx < 0 or idx >= feats.size():
		return
	var feat: Dictionary = feats[idx]
	var kind := str(feat.get("kind", "ramp"))
	var defaults := feature_place(p, kind)
	var length := Plan.length_of(plan, p)
	var tips := {
		"at": ["Along", "Where its middle is along the piece: 0 the start, 1 the end", 0.0, 1.0, 0.01, 0.0, 1.0],
		"lat": ["Side", "How far right of the middle it sits, in metres (− left)", -15.0, 15.0, 0.1, -100.0, 100.0],
		"length": ["Length", "How long it is along the track, in metres", 2.0, maxf(length, 10.0), 0.5, 0.5, 2000.0],
		"height": ["Size" if kind == "loop" else "Height",
				"The loop's radius, in metres" if kind == "loop" else "How high it stands or lifts you, in metres", 0.0, 12.0, 0.05, 0.0, 100.0],
	}
	for key: String in ["at", "lat", "length", "height"]:
		if not defaults.has(key) and not feat.has(key):
			continue
		var t: Array = tips[key]
		var cur_v := float(feat.get(key, defaults.get(key, 0.0)))
		_field(t[0], "%s. Default %s" % [t[1], str(snappedf(float(defaults.get(key, cur_v)), 0.01))], t[2], t[3], cur_v,
				func(v: float) -> void: set_feature_at(p, idx, key, v), t[4], t[5], t[6])
	var drop := W.Sym.new("delete", "Remove this %s (Del)" % kind, "Remove", false)
	drop.pressed.connect(act.bind("delete"))
	_inspector.add_child(drop)


func _props_section(p: Dictionary) -> void:
	_inspector.add_child(W.heading("PROPS"))
	var props: Array = p.get("props", [])
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	var add := W.Sym.new("plus", "Add a prop beside the track here; drag its square in the view to move it", "", false)
	add.pressed.connect(func() -> void:
		begin_edit()
		var list: Array = p.get("props", [])
		var hw := Plan.table(p.get("half_width", 9.0), 0.5)
		list.append({"kind": PROP_OF_STAGE.get(Plan.stage_of(plan), "pine"), "at": 0.5, "side": snappedf(hw + 8.0, 0.5) * (1 if list.size() % 2 == 0 else -1), "scale": 1.0, "yaw": 0})
		p["props"] = list
		sel = {"kind": "prop", "id": p["id"], "point": list.size() - 1}
		end_edit())
	row.add_child(add)
	for i in props.size():
		var b := W.Sym.new("scenery", "Select this prop", "%d %s" % [i + 1, str(props[i].get("kind", ""))], true)
		b.accent = Look.TEAL
		b.set_pressed_no_signal(sel["kind"] == "prop" and int(sel["point"]) == i)
		b.pressed.connect(select.bind("prop", str(p["id"]), i))
		row.add_child(b)
	_inspector.add_child(row)
	if sel["kind"] != "prop" or int(sel["point"]) >= props.size():
		return
	var prop: Dictionary = props[int(sel["point"])]
	var kinds := OptionButton.new()
	kinds.tooltip_text = "What the prop is"
	for k: String in TrackScenery.PROP_KINDS:
		kinds.add_item(k)
		if k == str(prop.get("kind", "")):
			kinds.select(kinds.item_count - 1)
	kinds.item_selected.connect(func(i: int) -> void:
		begin_edit()
		prop["kind"] = TrackScenery.PROP_KINDS[i]
		end_edit())
	_inspector.add_child(kinds)
	_field("Along", "Where it stands along the piece: 0 the start, 1 the end. Default 0.5", 0, 1, float(prop.get("at", 0.5)),
			func(v: float) -> void: prop["at"] = snappedf(v, 0.001), 0.01, 0, 1)
	_field("Side", "How far right of the middle it stands, in metres (− left). Off the track it gets a plinth down to the sea",
			-40, 40, float(prop.get("side", 0)), func(v: float) -> void: prop["side"] = snappedf(v, 0.1), 0.5, -500, 500)
	_field("Scale", "How big it is, times the stage's own size. Default 1", 0.1, 5, float(prop.get("scale", 1)),
			func(v: float) -> void: prop["scale"] = snappedf(v, 0.01), 0.05, 0.01, 50)
	_field("Turn", "How far it's turned from facing down the track, in degrees. Default 0", -180, 180, float(prop.get("yaw", 0)),
			func(v: float) -> void: prop["yaw"] = snappedf(v, 0.5), 1.0, -3600, 3600)
	var drop := W.Sym.new("delete", "Remove this prop (Del)", "", false)
	drop.pressed.connect(act.bind("delete"))
	_inspector.add_child(drop)


## Where a share `u` along a piece, `side` metres right of its middle, is (from its drawn line).
func place_on(id: String, u: float, side: float) -> Variant:
	var pts: Array = lines.get(id, [])
	if pts.is_empty():
		return null
	var k := 0
	while k < pts.size() - 2 and float(pts[k + 1]["u"]) < u:
		k += 1
	var a: Dictionary = pts[k]
	var b: Dictionary = pts[mini(k + 1, pts.size() - 1)]
	var span := float(b["u"]) - float(a["u"])
	var t := clampf((u - float(a["u"])) / span, 0.0, 1.0) if span > 0.0 else 0.0
	var pos: Vector3 = (a["pos"] as Vector3).lerp(b["pos"], t)
	var r := Plan.right_of(lerpf(float(a["heading"]), float(b["heading"]), t))
	return pos + Vector3(r.x, 0.0, r.y) * side


## The share along a piece and metres right of its middle nearest to `at` (a point in the world).
func place_of(id: String, at: Vector3) -> Vector2:
	var pts: Array = lines.get(id, [])
	var best := Vector2.ZERO
	var near := INF
	for k in pts.size() - 1:
		var a: Vector3 = pts[k]["pos"]
		var b: Vector3 = pts[k + 1]["pos"]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var t := clampf(Vector2(at.x - a.x, at.z - a.z).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var on := a.lerp(b, t)
		var d := Vector2(at.x - on.x, at.z - on.z)
		if d.length() < near:
			near = d.length()
			var r := Plan.right_of(lerpf(float(pts[k]["heading"]), float(pts[k + 1]["heading"]), t))
			best = Vector2(lerpf(float(pts[k]["u"]), float(pts[k + 1]["u"]), t), d.dot(r))
	return best


## The set pieces and scenery (props too) again, from a live build's data: they are quick to make
## (a few milliseconds), so they follow a drag; the floor's collision waits for the full build.
func _redress(data: RefCounted) -> void:
	if track == null:
		return
	var map := TrackMap.new(data)
	for title: String in ["Features", "Scenery"]:
		var old := track.get_node_or_null(title)
		if old != null:
			track.remove_child(old)
			old.queue_free()
	var f := TrackFeatures.new()
	f.name = "Features"
	track.add_child(f)
	f.build(map, track.bubbles.size())
	track.features = f
	var s := TrackScenery.new()
	s.name = "Scenery"
	track.add_child(s)
	s.build(map, f.used_pieces)
