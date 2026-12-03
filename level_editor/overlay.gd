extends Control
## The level editor's view: draws every piece's middle line, the joints and the handles of the
## selection over the 3D track, and turns the mouse into camera moves, picks and drags.
##
## Handles: a joint's yellow disc moves it across, its teal arrow raises or lowers it, its orange
## knob turns it and its pink knobs set its width. A piece's cream dots are its shaping points.

const Plan := preload("res://level_editor/plan.gd")
const Look := preload("res://level_editor/look.gd")

const REACH := 64.0
const GRAB := 11.0

var editor: Node
## [{kind, at (screen), r, id, point}] as last drawn, for picking.
var _handles: Array = []
var _drag := {}
var _orbiting := false
var _panning := false
var _press_at := Vector2.ZERO
var _hover := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK


func _p(v: Vector3) -> Variant:
	var cam: Camera3D = editor.cam
	if cam.is_position_behind(v):
		return null
	return cam.unproject_position(v)


func _draw() -> void:
	_handles.clear()
	if editor == null or editor.plan.is_empty():
		return
	var plan: Dictionary = editor.plan
	var sel: Dictionary = editor.sel
	var chosen := str(sel["id"]) if sel["kind"] in ["piece", "point"] else ""
	# lines
	for id: String in editor.lines:
		if not editor._show_lines and id != chosen:
			continue
		var p := Plan.piece(plan, id)
		var pts: Array = editor.lines[id]
		var launch := str(p.get("type", "")) == "launch"
		if id == chosen:
			for side: float in [-1.0, 1.0]:
				_poly(pts, func(q: Dictionary) -> Vector3:
					var r := Plan.right_of(float(q["heading"]))
					return (q["pos"] as Vector3) + Vector3(r.x, 0.0, r.y) * float(q["hw"]) * side, Look.MUSTARD, 3.0)
			_poly(pts, func(q: Dictionary) -> Vector3: return q["pos"], Look.CREAM, 3.0, launch)
		else:
			var w: int = Plan.way_of(plan, id)[1]
			var col := Color(Look.CREAM, 0.55) if w < 0 else Color(Look.H_WIDTH if w == 0 else Look.H_HEIGHT, 0.7)
			_poly(pts, func(q: Dictionary) -> Vector3: return q["pos"], col, 2.0, launch)
	# joints
	var line_joint := str(plan.get("lap_line", {}).get("joint", ""))
	var near_joints := {}
	if chosen != "":
		var p := Plan.piece(plan, chosen)
		near_joints[str(p["from"]["joint"])] = true
		near_joints[str(p["to"]["joint"])] = true
	for jid: String in plan["joints"]:
		if not editor._show_lines and not near_joints.has(jid) and not (sel["kind"] == "joint" and sel["id"] == jid):
			continue
		var at: Variant = _p(Plan.vec(plan["joints"][jid]["pos"]))
		if at == null:
			continue
		var big := near_joints.has(jid)
		var r := 7.0 if big else 5.0
		var fill := Look.CORAL if jid == line_joint else Look.CREAM
		draw_circle(at, r + 2.0, Look.INK)
		draw_circle(at, r, fill)
		_handles.append({"kind": "joint", "at": at, "r": maxf(r, 8.0), "id": jid})
	# the selected piece's shaping points
	if chosen != "":
		var p := Plan.piece(plan, chosen)
		var P: Array = p.get("points", [])
		for i in range(1, P.size() - 1):
			var at: Variant = _p(Plan.vec(P[i]))
			if at == null:
				continue
			var on: bool = sel["kind"] == "point" and int(sel["point"]) == i
			draw_circle(at, 8.0 if on else 6.5, Look.INK)
			draw_circle(at, 6.0 if on else 4.5, Look.MUSTARD if on else Look.H_POINT)
			_handles.append({"kind": "point", "at": at, "r": 9.0, "id": chosen, "point": i})
			if on:
				_arrow(at, Vector3.UP, Plan.vec(P[i]), Look.H_HEIGHT, "point_height", chosen, i)
	# the selected joint's handles
	if sel["kind"] == "joint" and plan["joints"].has(sel["id"]):
		var jid: String = sel["id"]
		var j: Dictionary = plan["joints"][jid]
		var c := Plan.vec(j["pos"])
		var at: Variant = _p(c)
		if at != null:
			var h := float(j["heading"])
			var f := Plan.dir(h)
			var r := Plan.right_of(h)
			var hw := float(j["half_width"])
			var lft: Variant = _p(c - Vector3(r.x, 0, r.y) * hw)
			var rgt: Variant = _p(c + Vector3(r.x, 0, r.y) * hw)
			if lft != null and rgt != null:
				draw_line(lft, rgt, Color(Look.H_WIDTH, 0.8), 2.5, true)
				for side: Array in [[lft, "width"], [rgt, "width"]]:
					_knob(side[0], Look.H_WIDTH, 7.0)
					_handles.append({"kind": side[1], "at": side[0], "r": GRAB, "id": jid})
			_arrow(at, Vector3(f.x, 0, f.y), c, Look.H_TURN, "turn", jid)
			_arrow(at, Vector3.UP, c, Look.H_HEIGHT, "height", jid)
			draw_circle(at, 12.0, Look.INK)
			draw_circle(at, 10.0, Look.H_MOVE)
			_handles.append({"kind": "joint", "at": at, "r": 13.0, "id": jid})
	if not _hover.is_empty() and _drag.is_empty():
		draw_arc(_hover["at"], float(_hover["r"]) + 5.0, 0.0, TAU, 32, Color(Look.CREAM, 0.9), 2.0, true)


func _poly(pts: Array, where: Callable, col: Color, width: float, dashed := false) -> void:
	var run := PackedVector2Array()
	for i in pts.size():
		var at: Variant = _p(where.call(pts[i]))
		if at == null or (dashed and i % 4 >= 2):
			if run.size() > 1:
				draw_polyline(run, col, width, true)
			run = PackedVector2Array()
			continue
		run.append(at)
	if run.size() > 1:
		draw_polyline(run, col, width, true)


## A handle sticking out REACH pixels from `at`, along `way` (a direction in the world).
func _arrow(at: Vector2, way: Vector3, from: Vector3, col: Color, kind: String, id: String, point := -1) -> void:
	var tip: Variant = _p(from + way * 2.0)
	if tip == null:
		return
	var d := (tip as Vector2) - at
	if d.length() < 0.5:
		return
	var end := at + d.normalized() * REACH
	draw_line(at, end, Look.INK, 6.0, true)
	draw_line(at, end, col, 3.0, true)
	_knob(end, col, 8.0)
	_handles.append({"kind": kind, "at": end, "r": GRAB, "id": id, "point": point})


func _knob(at: Vector2, col: Color, r: float) -> void:
	draw_circle(at, r + 2.0, Look.INK)
	draw_circle(at, r, col)


func _hit(at: Vector2) -> Dictionary:
	# the selection's own handles first: they're drawn last, on top
	for i in range(_handles.size() - 1, -1, -1):
		var h: Dictionary = _handles[i]
		if (h["at"] as Vector2).distance_to(at) <= float(h["r"]) + 3.0:
			return h
	return {}


func _gui_input(event: InputEvent) -> void:
	if editor == null:
		return
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		match b.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if b.pressed:
					editor.zoom(-1.0 * b.factor if b.factor > 0.0 else -1.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				if b.pressed:
					editor.zoom(1.0 * b.factor if b.factor > 0.0 else 1.0)
			MOUSE_BUTTON_RIGHT:
				_orbiting = b.pressed and not b.shift_pressed
				_panning = b.pressed and b.shift_pressed
			MOUSE_BUTTON_MIDDLE:
				_panning = b.pressed
			MOUSE_BUTTON_LEFT:
				if b.pressed and b.alt_pressed:
					_orbiting = true
				elif b.pressed:
					_press(b.position)
				else:
					_orbiting = false
					_release()
		accept_event()
	elif event is InputEventMouseMotion:
		var m := event as InputEventMouseMotion
		if _orbiting:
			editor.orbit(m.relative)
		elif _panning:
			editor.pan(m.relative)
		elif not _drag.is_empty():
			_move(m.position, m.shift_pressed)
		else:
			var h := _hit(m.position)
			if h.get("at") != _hover.get("at"):
				_hover = h
				mouse_default_cursor_shape = Control.CURSOR_ARROW if h.is_empty() else Control.CURSOR_DRAG
				queue_redraw()
		accept_event()


func _press(at: Vector2) -> void:
	_press_at = at
	var h := _hit(at)
	if not h.is_empty():
		var plan: Dictionary = editor.plan
		match str(h["kind"]):
			"joint":
				if editor.sel["kind"] != "joint" or editor.sel["id"] != h["id"]:
					editor.select("joint", h["id"])
			"point":
				editor.select("point", h["id"], int(h["point"]))
		_drag = h.duplicate()
		_drag["moved"] = false
		if str(h["kind"]) in ["point", "point_height"]:
			_drag["start"] = Plan.vec(Plan.piece(plan, h["id"])["points"][int(h["point"])])
		else:
			var j: Dictionary = plan["joints"][h["id"]]
			_drag["start"] = Plan.vec(j["pos"])
			_drag["heading"] = float(j["heading"])
		_drag["ground"] = _ground(at, (_drag["start"] as Vector3).y)
		return
	var pid: String = editor.piece_at_screen(at)
	editor.select("piece" if pid != "" else "", pid)


func _release() -> void:
	if not _drag.is_empty() and _drag.get("moved", false):
		editor.end_edit()
	_drag = {}


## Where the mouse's ray meets the level plane at `height`, or null.
func _ground(at: Vector2, height: float) -> Variant:
	var cam: Camera3D = editor.cam
	var plane := Plane(Vector3.UP, height)
	return plane.intersects_ray(cam.project_ray_origin(at), cam.project_ray_normal(at))


func _move(at: Vector2, fine: bool) -> void:
	if not _drag["moved"] and at.distance_to(_press_at) < 3.0:
		return
	if not _drag["moved"]:
		editor.begin_edit()
		_drag["moved"] = true
	var plan: Dictionary = editor.plan
	var start: Vector3 = _drag["start"]
	var id: String = _drag["id"]
	var kind: String = _drag["kind"]
	match kind:
		"joint", "point":
			var g0: Variant = _drag["ground"]
			var g1: Variant = _ground(at, start.y)
			if g0 == null or g1 == null:
				return
			var to: Vector3 = start + (g1 as Vector3) - (g0 as Vector3)
			if kind == "joint":
				Plan.move_joint(plan, id, to)
			else:
				Plan.move_point(plan, Plan.piece(plan, id), int(_drag["point"]), to)
		"height", "point_height":
			var cam: Camera3D = editor.cam
			var per_px := 2.0 * cam.global_position.distance_to(start) * tan(deg_to_rad(cam.fov) * 0.5) / maxf(size.y, 1.0)
			var to := start + Vector3.UP * (_press_at.y - at.y) * per_px
			if kind == "height":
				Plan.move_joint(plan, id, to)
			else:
				Plan.move_point(plan, Plan.piece(plan, id), int(_drag["point"]), to)
		"turn":
			var g: Variant = _ground(at, start.y)
			if g == null:
				return
			var d: Vector3 = (g as Vector3) - start
			var raw := rad_to_deg(atan2(d.x, -d.z))
			var was := float(_drag["heading"])
			var h := was + wrapf(raw - was, -180.0, 180.0)
			if fine:
				h = snappedf(h, 5.0)
			Plan.turn_joint(plan, id, h)
		"width":
			var g: Variant = _ground(at, start.y)
			if g == null:
				return
			var r := Plan.right_of(float(plan["joints"][id]["heading"]))
			var d: Vector3 = (g as Vector3) - start
			var hw := absf(d.x * r.x + d.z * r.y)
			if fine:
				hw = snappedf(hw, 0.5)
			Plan.widen_joint(plan, id, hw)
	if kind in ["point", "point_height"]:
		editor._refresh_lines([Plan.piece(plan, id)])
	else:
		editor.refresh_lines_at_joint(id)
	editor.live_edit()
