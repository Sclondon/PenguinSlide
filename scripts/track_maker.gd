extends CanvasLayer
## Online & Mobile 3D Track Editor — works like the real PC Level Editor, 100% pure GDScript (WebGL 2 safe).
## Builds and edits real game Tracks (TrackMesh + TrackFeatures + TrackScenery + TrackObjects + Death Planes)
## with responsive Desktop side-panel + Mobile collapsible bottom-drawer UI and full multi-touch 3D controls!

signal closed
signal test_drive(plan: Dictionary)

const Kit := preload("res://scripts/ui/kit.gd")
const Track := preload("res://scripts/track/track.gd")
const Compiler := preload("res://scripts/track/custom_track_compiler.gd")

const SAVE_PATH := "user://custom_track_v2.json"
const UNDO_MAX := 50

const PLACE_ITEMS := [
	["ramp", "Ramp"],
	["ring", "Ring"],
	["pad", "Boost Pad"],
	["rail_left", "L Rail"],
	["rail_right", "R Rail"],
	["belt", "Water Belt"],
	["shortcut", "Shortcut"],
	["loop", "360 Loop"],
]

var _plan: Dictionary = {}
var _undo: Array[String] = []
var _redo: Array[String] = []
var _sel_piece := 0
var _sel_feat := -1
var _place_kind := ""
var _show_death := false
var _top_down := false
var _active_tab := "shape" # "pieces", "shape", "place", "course"
var _drawer_open := true
var _is_mobile_layout := false

# Live 3D scene nodes
var _scene_root: Node3D
var _track: Node3D
var _cam: Camera3D
var _pivot := Vector3(0.0, -10.0, -70.0)
var _yaw := 0.65
var _pitch := -0.58
var _dist := 145.0
var _saved_cam := Vector3.ZERO

# Interactive overlay & touch/mouse gesture state
var _overlay: Control
var _handles: Array = []
var _drag := {}
var _orbiting := false
var _panning := false
var _press_at := Vector2.ZERO
var _cursor := Vector2(-1.0, -1.0)
var _touches := {} # finger_id -> Vector2
var _pinch_dist := 0.0
var _pinch_mid := Vector2.ZERO
var _touch_moved := false

# UI references
var _root: Control
var _top_bar: PanelContainer
var _panel: PanelContainer
var _panel_scroll: ScrollContainer
var _panel_box: VBoxContainer
var _tab_bar: PanelContainer
var _place_banner: PanelContainer
var _place_lbl: Label
var _status_lbl: Label
var _death_btn: Button
var _top_btn: Button
var _tab_btns := {}


func _ready() -> void:
	layer = 12
	_load_saved()
	_setup_3d()
	_build_ui()
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	_rebuild_track(true)
	_refresh_panel()


func _exit_tree() -> void:
	if _scene_root != null and is_instance_valid(_scene_root):
		_scene_root.queue_free()


# ---------------------------------------------------------------- 3D Track & Camera

func _setup_3d() -> void:
	_scene_root = Node3D.new()
	_scene_root.name = "OnlineTrackEditor3D"
	get_parent().add_child(_scene_root)
	_cam = Camera3D.new()
	_cam.fov = 55.0
	_cam.near = 0.3
	_cam.far = 4500.0
	_scene_root.add_child(_cam)
	_cam.make_current()


func _update_cam() -> void:
	if _cam == null:
		return
	var off := Vector3(
		sin(_yaw) * cos(_pitch),
		-sin(_pitch),
		cos(_yaw) * cos(_pitch)
	) * _dist
	_cam.look_at_from_position(_pivot + off, _pivot, Vector3.UP)
	if _overlay != null:
		_overlay.queue_redraw()


func _frame_course() -> void:
	if _track != null and _track.data != null:
		var b: AABB = _track.data.bounds
		_pivot = b.get_center()
		_dist = clampf(b.size.length() * 0.85, 55.0, 520.0)
	_update_cam()


func _frame_selected() -> void:
	var p: Variant = _built_piece(_sel_piece)
	if p != null and p.n > 0:
		_pivot = p.pos[p.n / 2]
		_dist = clampf(p.length * 1.15, 45.0, 220.0)
	else:
		_frame_course()
		return
	_update_cam()


func _toggle_top_down() -> void:
	_top_down = not _top_down
	if _top_down:
		_saved_cam = Vector3(_yaw, _pitch, _dist)
		_pitch = -1.48
		_dist = maxf(_dist, 160.0)
	else:
		_yaw = _saved_cam.x
		_pitch = _saved_cam.y
		_dist = _saved_cam.z
	if _top_btn != null:
		_top_btn.text = "3D" if _top_down else "TOP"
	_update_cam()


func _rebuild_track(frame := false) -> void:
	if _track != null and is_instance_valid(_track):
		_track.queue_free()
		_track = null
	var data := Compiler.compile(_plan)
	_track = Track.new()
	_track.name = "EditorTrack"
	_scene_root.add_child(_track)
	_track.build_from(Track.prepare_data(data))
	var main := get_parent()
	if main != null and main.get("world") != null:
		main.world.hide_far()
		main.world.set_sky(_track.data.stage, _track)
	_rebuild_death_planes()
	if frame:
		_frame_course()
	else:
		_update_cam()
	if _overlay != null:
		_overlay.queue_redraw()


func _rebuild_death_planes() -> void:
	if _track == null:
		return
	var old := _track.get_node_or_null("DeathPlanes")
	if old != null:
		_track.remove_child(old)
		old.queue_free()
	if not _show_death or _track.map == null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var floor_col := Color(0.95, 0.16, 0.18, 0.28)
	var wall_col := Color(0.98, 0.28, 0.18, 0.18)
	for p in _track.data.pieces:
		if p.launch >= 0 or p.n < 2:
			continue
		var step := maxi(1, int(round(3.0 / maxf(p.step, 0.01))))
		var idxs: Array[int] = []
		for i in range(0, p.n, step):
			idxs.append(i)
		if idxs[idxs.size() - 1] != p.n - 1:
			idxs.append(p.n - 1)
		var prev_l := Vector3.ZERO; var prev_r := Vector3.ZERO
		var prev_lt := Vector3.ZERO; var prev_rt := Vector3.ZERO
		for k in idxs.size():
			var s: float = float(idxs[k]) * float(p.step)
			var lim: Vector2 = _track.map.limits(p.index, s)
			var bl: Vector3 = _track.map.surface_point(p.index, s, lim.x, -2.5)
			var br: Vector3 = _track.map.surface_point(p.index, s, lim.y, -2.5)
			var tl: Vector3 = _track.map.surface_point(p.index, s, lim.x, 5.0)
			var tr: Vector3 = _track.map.surface_point(p.index, s, lim.y, 5.0)
			if k > 0:
				st.set_color(floor_col)
				st.add_vertex(prev_l); st.add_vertex(prev_r); st.add_vertex(bl)
				st.add_vertex(prev_r); st.add_vertex(br); st.add_vertex(bl)
				st.set_color(wall_col)
				st.add_vertex(prev_l); st.add_vertex(bl); st.add_vertex(prev_lt)
				st.add_vertex(bl); st.add_vertex(tl); st.add_vertex(prev_lt)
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
	mi.material_override = mat
	_track.add_child(mi)


func _built_piece(plan_idx: int) -> Variant:
	if _track == null or _track.data == null:
		return null
	var pieces: Array = _plan.get("pieces", [])
	if plan_idx < 0 or plan_idx >= pieces.size():
		return null
	var pid := str(pieces[plan_idx].get("id", ""))
	for p in _track.data.pieces:
		if p.id == pid:
			return p
	return null


func _hit_track(screen_pt: Vector2) -> Dictionary:
	if _track == null or _track.map == null or _cam == null:
		return {}
	var from := _cam.project_ray_origin(screen_pt)
	var to := from + _cam.project_ray_normal(screen_pt) * 4000.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := _scene_root.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	var st = _track.map.where(hit["position"])
	if st == null or st.piece < 0 or st.piece >= _track.data.pieces.size():
		return {}
	var built = _track.data.pieces[st.piece]
	var plan_idx := _find_plan_piece(built.id)
	if plan_idx < 0:
		return {}
	var u := clampf(float(st.s) / maxf(float(built.length), 0.01), 0.02, 0.98)
	return {"plan_idx": plan_idx, "at": snappedf(u, 0.005), "lat": snappedf(float(st.lat), 0.1), "world": hit["position"]}


func _find_plan_piece(pid: String) -> int:
	var pieces: Array = _plan.get("pieces", [])
	for i in pieces.size():
		if str(pieces[i].get("id", "")) == pid:
			return i
	return -1


# ---------------------------------------------------------------- Plan Edits & Undo

func _push_undo() -> void:
	_undo.append(JSON.stringify(_plan))
	if _undo.size() > UNDO_MAX:
		_undo.remove_at(0)
	_redo.clear()


func _do_undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(JSON.stringify(_plan))
	var parsed: Variant = JSON.parse_string(_undo.pop_back())
	if parsed is Dictionary:
		_plan = parsed
		_clamp_sel()
		_rebuild_track()
		_refresh_panel()
		_toast("Undid last change")


func _do_redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(JSON.stringify(_plan))
	var parsed: Variant = JSON.parse_string(_redo.pop_back())
	if parsed is Dictionary:
		_plan = parsed
		_clamp_sel()
		_rebuild_track()
		_refresh_panel()
		_toast("Redid change")


func _clamp_sel() -> void:
	var pieces: Array = _plan.get("pieces", [])
	_sel_piece = clampi(_sel_piece, 0, maxi(0, pieces.size() - 1))
	if pieces.is_empty():
		_sel_feat = -1
		return
	var feats: Array = pieces[_sel_piece].get("features", [])
	if _sel_feat >= feats.size():
		_sel_feat = -1


func _cur_piece() -> Dictionary:
	var pieces: Array = _plan.get("pieces", [])
	if _sel_piece < 0 or _sel_piece >= pieces.size():
		return {}
	return pieces[_sel_piece]


func _add_piece() -> void:
	var pieces: Array = _plan.get("pieces", [])
	if pieces.size() >= 24:
		_toast("Max 24 pieces!")
		return
	_push_undo()
	var nid := "p%d" % (pieces.size() + 1)
	while _find_plan_piece(nid) >= 0:
		nid += "_"
	var prev := _cur_piece()
	var hw := float(prev.get("half_width", 9.0)) if not prev.is_empty() else 9.0
	pieces.insert(_sel_piece + 1, Compiler._make_piece(nid, 75.0, 0.0, 12.0, hw, 0.0, "slide", []))
	_sel_piece += 1
	_sel_feat = -1
	_rebuild_track()
	_refresh_panel()
	_frame_selected()
	_toast("Added piece %s" % nid)


func _cut_piece() -> void:
	var p := _cur_piece()
	var pieces: Array = _plan.get("pieces", [])
	if p.is_empty() or pieces.size() >= 24:
		return
	_push_undo()
	var half_len := maxf(20.0, float(p.get("length", 70.0)) * 0.5)
	var half_turn := float(p.get("turn", 0.0)) * 0.5
	var half_drop := float(p.get("drop", 12.0)) * 0.5
	p["length"] = snappedf(half_len, 1.0)
	p["turn"] = snappedf(half_turn, 1.0)
	p["drop"] = snappedf(half_drop, 0.5)
	var copy := p.duplicate(true)
	copy["id"] = str(p["id"]) + "b"
	copy["features"] = []
	pieces.insert(_sel_piece + 1, copy)
	_rebuild_track()
	_refresh_panel()
	_toast("Cut piece in two")


func _toggle_gap() -> void:
	var p := _cur_piece()
	if p.is_empty():
		return
	_push_undo()
	if str(p.get("type", "slide")) == "launch":
		p["type"] = "slide"
		_toast("Changed back to solid track")
	else:
		p["type"] = "launch"
		p["launch_time"] = snappedf(clampf(float(p.get("length", 50.0)) / 25.0, 0.7, 4.0), 0.05)
		p["features"] = []
		_sel_feat = -1
		_toast("Made Break / Jump Gap!")
	_rebuild_track()
	_refresh_panel()


func _delete_selected() -> void:
	var p := _cur_piece()
	if p.is_empty():
		return
	var feats: Array = p.get("features", [])
	if _sel_feat >= 0 and _sel_feat < feats.size():
		_push_undo()
		feats.remove_at(_sel_feat)
		_sel_feat = -1
		_rebuild_track()
		_refresh_panel()
		_toast("Removed feature")
		return
	var pieces: Array = _plan.get("pieces", [])
	if pieces.size() <= 2:
		_toast("Need at least 2 pieces")
		return
	_push_undo()
	pieces.remove_at(_sel_piece)
	_clamp_sel()
	_rebuild_track()
	_refresh_panel()
	_toast("Deleted piece")


func _set_place_kind(kind: String) -> void:
	_place_kind = "" if _place_kind == kind else kind
	if _place_kind != "" and _is_mobile_layout:
		_drawer_open = false # Give mobile users the FULL 3D screen to tap where to drop!
	_apply_responsive_layout()
	_refresh_panel()
	if _overlay != null:
		_overlay.queue_redraw()


func _move_start_to(idx: int, at_u: float = 0.0) -> void:
	var pieces: Array = _plan.get("pieces", [])
	if idx < 0 or idx >= pieces.size():
		return
	var p: Dictionary = pieces[idx]
	if str(p.get("type", "slide")) == "launch":
		_toast("Can't put the Start Platform on a jump gap!")
		return
	_push_undo()
	var target_idx := idx
	if at_u > 0.06 and at_u < 0.94:
		var u := clampf(at_u, 0.08, 0.92)
		var p2: Dictionary = p.duplicate(true)
		p2["id"] = "%s_s" % str(p["id"])
		var full_len := float(p.get("length", 70.0))
		var full_turn := float(p.get("turn", 0.0))
		var full_drop := float(p.get("drop", 11.0))
		p["length"] = snappedf(maxf(14.0, full_len * u), 0.5)
		p["turn"] = snappedf(full_turn * u, 0.5)
		p["drop"] = snappedf(full_drop * u, 0.5)
		p2["length"] = snappedf(maxf(14.0, full_len * (1.0 - u)), 0.5)
		p2["turn"] = snappedf(full_turn * (1.0 - u), 0.5)
		p2["drop"] = snappedf(full_drop * (1.0 - u), 0.5)
		var f1: Array = []
		var f2: Array = []
		for f: Dictionary in p.get("features", []):
			var fa := float(f.get("at", 0.5))
			var fc: Dictionary = f.duplicate(true)
			if fa < u:
				fc["at"] = snappedf(clampf(fa / u, 0.03, 0.97), 0.005)
				f1.append(fc)
			else:
				fc["at"] = snappedf(clampf((fa - u) / (1.0 - u), 0.03, 0.97), 0.005)
				f2.append(fc)
		p["features"] = f1
		p2["features"] = f2
		pieces.insert(idx + 1, p2)
		target_idx = idx + 1
	if target_idx > 0:
		_plan["pieces"] = pieces.slice(target_idx) + pieces.slice(0, target_idx)
	_sel_piece = 0
	_sel_feat = -1
	_place_kind = ""
	_rebuild_track()
	_frame_selected()
	_refresh_panel()
	_toast("Moved Starting Platform here!")


func _drop_feature_at(hit: Dictionary, kind: String) -> void:
	var idx: int = int(hit["plan_idx"])
	var pieces: Array = _plan.get("pieces", [])
	if idx < 0 or idx >= pieces.size():
		return
	if kind == "move_start":
		_move_start_to(idx, float(hit["at"]))
		return
	var p: Dictionary = pieces[idx]
	if str(p.get("type", "slide")) == "launch":
		_toast("Can't place on a jump gap!")
		return
	_push_undo()
	var feats: Array = p.get("features", [])
	var entry := _default_feature(kind, float(hit["at"]), float(hit["lat"]))
	feats.append(entry)
	p["features"] = feats
	_sel_piece = idx
	_sel_feat = feats.size() - 1
	_rebuild_track()
	_refresh_panel()
	_toast("Placed %s on %s" % [kind.replace("_", " "), str(p["id"])])


func _default_feature(kind: String, u: float, lat: float) -> Dictionary:
	var d := {"kind": kind, "at": snappedf(clampf(u, 0.03, 0.97), 0.005), "lat": snappedf(lat, 0.1)}
	match kind:
		"ramp":
			d["length"] = 9.6; d["height"] = 2.35
		"ring":
			d["height"] = 2.5
		"rail_left", "rail_right":
			d["length"] = 34.0; d["height"] = 0.92
		"belt":
			d["length"] = 32.0
		"shortcut":
			d["length"] = 42.0; d["height"] = 3.6
		"loop":
			d.erase("lat"); d["length"] = 48.0; d["height"] = 7.0
	return d


# ---------------------------------------------------------------- UI Construction & Responsive Layout

func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# Full-screen 3D interaction & overlay canvas behind all UI panels
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.draw.connect(_draw_overlay)
	_overlay.gui_input.connect(_on_overlay_input)
	_root.add_child(_overlay)

	# --- TOP BAR (48px) ---
	_top_bar = _panel_box_node(Color(0.10, 0.13, 0.19, 0.94))
	_top_bar.anchor_left = 0.0; _top_bar.anchor_right = 1.0; _top_bar.anchor_top = 0.0; _top_bar.anchor_bottom = 0.0
	_top_bar.offset_bottom = 50.0
	_root.add_child(_top_bar)
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 5)
	_top_bar.add_child(trow)
	trow.add_child(_btn("BACK", Color(0.54, 0.24, 0.24), func() -> void: closed.emit(), 62))
	trow.add_child(_btn("UNDO", Color(0.24, 0.30, 0.40), _do_undo, 56))
	trow.add_child(_btn("REDO", Color(0.24, 0.30, 0.40), _do_redo, 56))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trow.add_child(sp)
	_status_lbl = Label.new()
	_status_lbl.add_theme_font_override("font", Kit.font())
	_status_lbl.add_theme_font_size_override("font_size", 13)
	_status_lbl.add_theme_color_override("font_color", Color(0.98, 0.88, 0.48))
	trow.add_child(_status_lbl)
	_death_btn = _btn("DEATH", Color(0.32, 0.24, 0.28), func() -> void:
		_show_death = not _show_death
		_death_btn.modulate = Color(1.25, 0.72, 0.72) if _show_death else Color.WHITE
		_rebuild_death_planes(), 62)
	trow.add_child(_death_btn)
	_top_btn = _btn("TOP", Color(0.24, 0.34, 0.46), _toggle_top_down, 48)
	trow.add_child(_top_btn)
	trow.add_child(_btn("FIT", Color(0.24, 0.34, 0.46), _frame_course, 44))
	trow.add_child(_btn("PLAY!", Color(0.18, 0.66, 0.34), func() -> void:
		_save_track()
		test_drive.emit(_plan.duplicate(true)), 72))

	# --- FLOATING PLACE-MODE BANNER (great on mobile when drawer collapses!) ---
	_place_banner = _panel_box_node(Color(0.24, 0.18, 0.08, 0.94))
	_place_banner.anchor_left = 0.5; _place_banner.anchor_right = 0.5; _place_banner.anchor_top = 0.0; _place_banner.anchor_bottom = 0.0
	_place_banner.offset_left = -190; _place_banner.offset_right = 190; _place_banner.offset_top = 56; _place_banner.offset_bottom = 96
	_place_banner.visible = false
	_root.add_child(_place_banner)
	var pbr := HBoxContainer.new()
	pbr.alignment = BoxContainer.ALIGNMENT_CENTER
	pbr.add_theme_constant_override("separation", 10)
	_place_lbl = Label.new()
	_place_lbl.add_theme_font_override("font", Kit.font())
	_place_lbl.add_theme_font_size_override("font_size", 14)
	_place_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45))
	pbr.add_child(_place_lbl)
	pbr.add_child(_btn("DONE", Color(0.66, 0.26, 0.24), func() -> void: _set_place_kind(""), 64))
	_place_banner.add_child(pbr)

	# --- FLOATING 1-HANDED ZOOM PILLS (top-left below top bar) ---
	var zbox := VBoxContainer.new()
	zbox.anchor_left = 0.0; zbox.anchor_top = 0.0
	zbox.offset_left = 10; zbox.offset_top = 60; zbox.offset_right = 54; zbox.offset_bottom = 152
	zbox.add_theme_constant_override("separation", 6)
	_root.add_child(zbox)
	zbox.add_child(_btn("+", Color(0.14, 0.19, 0.28, 0.88), func() -> void: _dist = maxf(28.0, _dist * 0.80); _update_cam(), 42))
	zbox.add_child(_btn("-", Color(0.14, 0.19, 0.28, 0.88), func() -> void: _dist = minf(600.0, _dist * 1.25); _update_cam(), 42))

	# --- INSPECTOR DRAWER / SIDE PANEL ---
	_panel = _panel_box_node(Color(0.09, 0.12, 0.18, 0.94))
	_root.add_child(_panel)
	_panel_scroll = ScrollContainer.new()
	_panel_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(_panel_scroll)
	_panel_box = VBoxContainer.new()
	_panel_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_box.add_theme_constant_override("separation", 8)
	_panel_scroll.add_child(_panel_box)

	# --- BOTTOM / PANEL TAB BAR (52px tall for easy thumbs!) ---
	_tab_bar = _panel_box_node(Color(0.07, 0.10, 0.15, 0.97))
	_root.add_child(_tab_bar)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	_tab_bar.add_child(tabs)
	for td: Array in [["pieces", "PIECES"], ["shape", "SHAPE"], ["place", "PLACE"], ["course", "COURSE"]]:
		var tid: String = td[0]
		var tb := _btn(td[1], Color(0.20, 0.26, 0.36), func() -> void: _pick_tab(tid), 0)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(tb)
		_tab_btns[tid] = tb


func _pick_tab(tid: String) -> void:
	if _is_mobile_layout and _active_tab == tid:
		_drawer_open = not _drawer_open
	else:
		_active_tab = tid
		_drawer_open = true
	_apply_responsive_layout()
	_refresh_panel()


func _apply_responsive_layout() -> void:
	if _root == null:
		return
	var vp := get_viewport().get_visible_rect().size
	_is_mobile_layout = (vp.x < 920.0 or vp.y > vp.x)
	_place_banner.visible = (_place_kind != "")
	if _place_kind != "":
		_place_lbl.text = "Tap track to place %s" % _place_kind.replace("_", " ").to_upper()

	if _is_mobile_layout:
		# Mobile: 54px bottom tab bar + collapsible 38%-height bottom drawer
		_tab_bar.anchor_left = 0.0; _tab_bar.anchor_right = 1.0
		_tab_bar.anchor_top = 1.0; _tab_bar.anchor_bottom = 1.0
		_tab_bar.offset_left = 0.0; _tab_bar.offset_right = 0.0
		_tab_bar.offset_top = -54.0; _tab_bar.offset_bottom = 0.0

		var dh := clampf(vp.y * 0.38, 200.0, 340.0)
		_panel.visible = _drawer_open
		_panel.anchor_left = 0.0; _panel.anchor_right = 1.0
		_panel.anchor_top = 1.0; _panel.anchor_bottom = 1.0
		_panel.offset_left = 0.0; _panel.offset_right = 0.0
		_panel.offset_top = -54.0 - dh; _panel.offset_bottom = -54.0
	else:
		# Desktop: 340px right-side studio panel with top tab bar
		_tab_bar.anchor_left = 1.0; _tab_bar.anchor_right = 1.0
		_tab_bar.anchor_top = 0.0; _tab_bar.anchor_bottom = 0.0
		_tab_bar.offset_left = -340.0; _tab_bar.offset_right = 0.0
		_tab_bar.offset_top = 50.0; _tab_bar.offset_bottom = 100.0

		_panel.visible = true
		_panel.anchor_left = 1.0; _panel.anchor_right = 1.0
		_panel.anchor_top = 0.0; _panel.anchor_bottom = 1.0
		_panel.offset_left = -340.0; _panel.offset_right = 0.0
		_panel.offset_top = 100.0; _panel.offset_bottom = 0.0

	for tid: String in _tab_btns:
		var b: Button = _tab_btns[tid]
		var on := (_active_tab == tid) and (_drawer_open or not _is_mobile_layout)
		b.modulate = Color(1.2, 1.08, 0.72) if on else Color(0.85, 0.88, 0.94)


func _refresh_panel() -> void:
	for c in _panel_box.get_children():
		c.queue_free()
	match _active_tab:
		"pieces":
			_build_pieces_tab()
		"shape":
			_build_shape_tab()
		"place":
			_build_place_tab()
		"course":
			_build_course_tab()


func _build_pieces_tab() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 5)
	bar.add_child(_btn("+ ADD", Color(0.20, 0.54, 0.34), _add_piece, 0, true))
	bar.add_child(_btn("CUT", Color(0.26, 0.44, 0.62), _cut_piece, 0, true))
	bar.add_child(_btn("GAP", Color(0.68, 0.44, 0.16), _toggle_gap, 0, true))
	bar.add_child(_btn("START", Color(0.76, 0.56, 0.14), _set_place_kind.bind("move_start"), 0, true))
	bar.add_child(_btn("DEL", Color(0.64, 0.22, 0.24), _delete_selected, 0, true))
	_panel_box.add_child(bar)

	var pieces: Array = _plan.get("pieces", [])
	for i in pieces.size():
		var p: Dictionary = pieces[i]
		var is_gap := str(p.get("type", "slide")) == "launch"
		var fc := (p.get("features", []) as Array).size()
		var txt := "%d. %s  (%dm%s%s)" % [
			i + 1, str(p["id"]), int(p.get("length", 70)),
			" • GAP" if is_gap else "",
			" • %d feat" % fc if fc > 0 else "",
		]
		var col := Color(0.24, 0.56, 0.64) if i == _sel_piece else Color(0.16, 0.20, 0.28)
		var b := _btn(txt, col, func() -> void:
			_sel_piece = i; _sel_feat = -1
			_frame_selected(); _refresh_panel(), 0, true)
		_panel_box.add_child(b)


func _build_shape_tab() -> void:
	var p := _cur_piece()
	if p.is_empty():
		return
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 5)
	hdr.add_child(_lbl("Piece %d: %s" % [_sel_piece + 1, str(p["id"])], Color(1.0, 0.90, 0.52), 16))
	hdr.add_child(_btn("START", Color(0.76, 0.56, 0.14), func() -> void: _move_start_to(_sel_piece, 0.0), 68))
	hdr.add_child(_btn("GAP" if str(p.get("type", "slide")) != "launch" else "SOLID", Color(0.66, 0.42, 0.16), _toggle_gap, 68))
	_panel_box.add_child(hdr)

	if str(p.get("type", "slide")) == "launch":
		_slider("Gap Length", 15.0, 120.0, float(p.get("length", 45.0)), 1.0, func(v: float) -> void: p["length"] = v)
		_slider("Drop (m)", -15.0, 45.0, float(p.get("drop", 10.0)), 0.5, func(v: float) -> void: p["drop"] = v)
		_slider("Flight Time (s)", 0.5, 5.0, float(p.get("launch_time", 1.8)), 0.05, func(v: float) -> void: p["launch_time"] = v)
		return

	_slider("Length (m)", 20.0, 180.0, float(p.get("length", 70.0)), 2.0, func(v: float) -> void: p["length"] = v)
	_slider("Turn (deg)", -120.0, 120.0, float(p.get("turn", 0.0)), 2.0, func(v: float) -> void: p["turn"] = v)
	_slider("Drop (m)", -10.0, 45.0, float(p.get("drop", 12.0)), 0.5, func(v: float) -> void: p["drop"] = v)
	_slider("Half Width", 5.0, 16.0, float(p.get("half_width", 9.0)), 0.5, func(v: float) -> void: p["half_width"] = v)
	_slider("Bank (deg)", -28.0, 28.0, float(p.get("bank", 0.0)), 1.0, func(v: float) -> void: p["bank"] = v)

	# Edge style quick toggles
	var erow := HBoxContainer.new()
	erow.add_theme_constant_override("separation", 5)
	for ek: String in ["wall", "rail", "soft", "drop"]:
		var on := str(p.get("edge_l", "wall")) == ek and str(p.get("edge_r", "wall")) == ek
		erow.add_child(_btn(ek.to_upper(), Color(0.24, 0.54, 0.62) if on else Color(0.18, 0.22, 0.30), func() -> void:
			_push_undo(); p["edge_l"] = ek; p["edge_r"] = ek; _rebuild_track(); _refresh_panel(), 0, true))
	_panel_box.add_child(erow)

	# Waves & Item Bubbles toggles
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 6)
	var w_on := bool(p.get("waves", false))
	trow.add_child(_btn("WAVES: ON" if w_on else "WAVES: OFF", Color(0.42, 0.34, 0.72) if w_on else Color(0.18, 0.22, 0.30), func() -> void:
		_push_undo(); p["waves"] = not w_on; _rebuild_track(); _refresh_panel(), 0, true))
	var b_on := bool(p.get("bubbles", false))
	trow.add_child(_btn("ITEMS: ON" if b_on else "ITEMS: OFF", Color(0.20, 0.56, 0.62) if b_on else Color(0.18, 0.22, 0.30), func() -> void:
		_push_undo(); p["bubbles"] = not b_on; _rebuild_track(); _refresh_panel(), 0, true))
	_panel_box.add_child(trow)
	if w_on:
		_slider("Hill Count", 1.0, 10.0, float(p.get("wave_count", 4)), 1.0, func(v: float) -> void: p["wave_count"] = int(v))
		_slider("Hill Height", 0.5, 4.0, float(p.get("wave_height", 1.8)), 0.1, func(v: float) -> void: p["wave_height"] = v)


func _build_place_tab() -> void:
	_panel_box.add_child(_lbl("Tap a type, then tap anywhere on the 3D track to place:", Color(0.84, 0.92, 1.0), 13))
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for pd: Array in PLACE_ITEMS:
		var pk: String = pd[0]
		var on := (_place_kind == pk)
		var col := Color(0.76, 0.54, 0.14) if on else Color(0.20, 0.28, 0.40)
		grid.add_child(_btn(pd[1], col, _set_place_kind.bind(pk), 92))
	_panel_box.add_child(grid)

	var p := _cur_piece()
	if p.is_empty():
		return
	var feats: Array = p.get("features", [])
	_panel_box.add_child(_lbl("On %s (%d placed) — drag diamond in 3D:" % [str(p["id"]), feats.size()], Color(1.0, 0.90, 0.52), 13))
	var frow := HFlowContainer.new()
	frow.add_theme_constant_override("h_separation", 5)
	frow.add_theme_constant_override("v_separation", 5)
	for i in feats.size():
		var fk := str(feats[i].get("kind", "ramp"))
		var on := (i == _sel_feat)
		frow.add_child(_btn("%d %s" % [i + 1, fk.replace("_", " ")], Color(0.76, 0.54, 0.14) if on else Color(0.18, 0.24, 0.34), func() -> void:
			_sel_feat = i; _refresh_panel(); _overlay.queue_redraw(), 86))
	_panel_box.add_child(frow)

	if _sel_feat >= 0 and _sel_feat < feats.size():
		var f: Dictionary = feats[_sel_feat]
		_slider("Along (0..1)", 0.03, 0.97, float(f.get("at", 0.5)), 0.01, func(v: float) -> void: f["at"] = v)
		if f.has("lat"):
			_slider("Side (m)", -12.0, 12.0, float(f.get("lat", 0.0)), 0.2, func(v: float) -> void: f["lat"] = v)
		if f.has("length"):
			_slider("Length (m)", 4.0, 80.0, float(f.get("length", 20.0)), 1.0, func(v: float) -> void: f["length"] = v)
		if f.has("height"):
			_slider("Height (m)", 0.5, 10.0, float(f.get("height", 2.5)), 0.1, func(v: float) -> void: f["height"] = v)
		_panel_box.add_child(_btn("REMOVE FEATURE", Color(0.66, 0.22, 0.24), _delete_selected, 0, true))


func _build_course_tab() -> void:
	_panel_box.add_child(_lbl("STAGE THEME", Color(1.0, 0.90, 0.52), 14))
	var sgrid := HFlowContainer.new()
	sgrid.add_theme_constant_override("h_separation", 5)
	sgrid.add_theme_constant_override("v_separation", 5)
	var cur_st := str(_plan.get("stage", "shiverstone_peak"))
	for sid: String in Compiler.STAGES:
		var on := (sid == cur_st)
		sgrid.add_child(_btn(Compiler.STAGE_LABELS.get(sid, sid), Color(0.22, 0.54, 0.62) if on else Color(0.18, 0.23, 0.32), func() -> void:
			_push_undo(); _plan["stage"] = sid; _rebuild_track(); _refresh_panel(), 148))
	_panel_box.add_child(sgrid)

	_slider("Laps", 1.0, 5.0, float(_plan.get("laps", 2)), 1.0, func(v: float) -> void: _plan["laps"] = int(v))
	var cl := bool(_plan.get("close_loop", true))
	_panel_box.add_child(_btn("AUTO-CLOSE LOOP: ON" if cl else "AUTO-CLOSE LOOP: OFF", Color(0.22, 0.54, 0.38) if cl else Color(0.24, 0.28, 0.36), func() -> void:
		_push_undo(); _plan["close_loop"] = not cl; _rebuild_track(); _refresh_panel(), 0, true))

	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 6)
	srow.add_child(_btn("SAVE", Color(0.22, 0.48, 0.68), _save_track, 0, true))
	srow.add_child(_btn("COPY CODE", Color(0.30, 0.40, 0.56), _copy_share_code, 0, true))
	srow.add_child(_btn("RESET", Color(0.60, 0.24, 0.24), func() -> void:
		_push_undo(); _plan = Compiler.default_plan(); _sel_piece = 0; _sel_feat = -1
		_rebuild_track(true); _refresh_panel(); _toast("Reset to starter track"), 0, true))
	_panel_box.add_child(srow)


# ---------------------------------------------------------------- 3D Overlay Drawing & Touch/Mouse Controls

func _proj(v: Vector3) -> Variant:
	if _cam == null or _cam.is_position_behind(v):
		return null
	return _cam.unproject_position(v)


func _draw_overlay() -> void:
	_handles.clear()
	if _track == null or _track.data == null:
		return
	var sel_p: Variant = _built_piece(_sel_piece)
	# Draw subtle track centerlines
	for p in _track.data.pieces:
		if p.launch >= 0 or p.n < 2:
			continue
		var is_sel: bool = (sel_p != null and int(p.index) == int(sel_p.index))
		var col := Color(1.0, 0.88, 0.28, 0.92) if is_sel else Color(0.85, 0.92, 1.0, 0.32)
		var w := 3.2 if is_sel else 1.5
		var pts := PackedVector2Array()
		for i in range(0, p.n, 2):
			var sp: Variant = _proj(p.pos[i] + Vector3.UP * 0.4)
			if sp != null:
				pts.append(sp)
			elif pts.size() > 1:
				_overlay.draw_polyline(pts, col, w, true)
				pts = PackedVector2Array()
		if pts.size() > 1:
			_overlay.draw_polyline(pts, col, w, true)

	# Draw draggable diamond handles for every hand-placed feature on the selected piece
	var cur := _cur_piece()
	var sel_p2: Variant = _built_piece(_sel_piece)
	if not cur.is_empty() and sel_p2 != null and int(sel_p2.launch) < 0:
		var feats: Array = cur.get("features", [])
		for i in feats.size():
			var f: Dictionary = feats[i]
			var s: float = clampf(float(f.get("at", 0.5)), 0.0, 1.0) * float(sel_p2.length)
			var lat := float(f.get("lat", 0.0))
			var wp: Vector3 = _track.map.surface_point(int(sel_p2.index), s, lat, 1.2)
			var sp: Variant = _proj(wp)
			if sp == null:
				continue
			var on := (i == _sel_feat)
			var r := 14.0 if _is_mobile_layout else 10.5
			if not on:
				r *= 0.82
			var at: Vector2 = sp
			_overlay.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r - 2), at + Vector2(r + 2, 0), at + Vector2(0, r + 2), at + Vector2(-r - 2, 0)]), Color(0.06, 0.08, 0.12))
			_overlay.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)]), Color(1.0, 0.86, 0.20) if on else Color(0.96, 0.52, 0.20))
			_handles.append({"idx": i, "at": at, "r": r + 10.0, "world": wp})

	# Place-mode live target reticle
	if _place_kind != "" and _cursor.x >= 0.0:
		var hit := _hit_track(_cursor)
		var pt := _cursor
		var on_track := not hit.is_empty()
		if on_track:
			var pr: Variant = _proj(hit["world"])
			if pr != null:
				pt = pr
		var c := Color(1.0, 0.88, 0.22) if on_track else Color(1, 1, 1, 0.45)
		_overlay.draw_arc(pt, 15.0, 0.0, TAU, 28, Color(0, 0, 0, 0.8), 4.0, true)
		_overlay.draw_arc(pt, 15.0, 0.0, TAU, 28, c, 2.5, true)


func _hit_handle(at: Vector2) -> Dictionary:
	for i in range(_handles.size() - 1, -1, -1):
		var h: Dictionary = _handles[i]
		if (h["at"] as Vector2).distance_to(at) <= float(h["r"]):
			return h
	return {}


func _on_overlay_input(event: InputEvent) -> void:
	# --- MOBILE MULTI-TOUCH (1-finger tap/drag/orbit, 2-finger pinch-zoom + pan) ---
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touches[t.index] = t.position
			_cursor = t.position
			if _touches.size() == 1:
				_press_at = t.position
				_touch_moved = false
				var h := _hit_handle(t.position)
				if not h.is_empty():
					_sel_feat = int(h["idx"])
					_drag = {"idx": _sel_feat, "moved": false}
					_refresh_panel()
				else:
					_drag = {}
			elif _touches.size() == 2:
				_drag = {}
				var pts := _touches.values()
				_pinch_dist = maxf(10.0, (pts[0] as Vector2).distance_to(pts[1] as Vector2))
				_pinch_mid = ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
		else:
			var was_single := (_touches.size() == 1)
			_touches.erase(t.index)
			if was_single and not _touch_moved:
				_handle_tap(t.position)
			if not _drag.is_empty() and bool(_drag.get("moved", false)):
				_rebuild_track()
			_drag = {}
		_overlay.accept_event()
		return

	if event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_touches[d.index] = d.position
		_cursor = d.position
		if _touches.size() == 1:
			if d.position.distance_to(_press_at) > 8.0:
				_touch_moved = true
			if not _drag.is_empty():
				_drag_feature_to(d.position)
			elif _touch_moved:
				_orbit_by(d.relative)
		elif _touches.size() >= 2:
			_touch_moved = true
			var pts := _touches.values()
			var nd := maxf(10.0, (pts[0] as Vector2).distance_to(pts[1] as Vector2))
			var nm := ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
			if _pinch_dist > 10.0:
				_dist = clampf(_dist * (_pinch_dist / nd), 28.0, 600.0)
				_pan_by(nm - _pinch_mid)
			_pinch_dist = nd
			_pinch_mid = nm
			_update_cam()
		_overlay.accept_event()
		return

	# --- DESKTOP MOUSE ---
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		match b.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if b.pressed:
					_dist = maxf(28.0, _dist * 0.86); _update_cam()
			MOUSE_BUTTON_WHEEL_DOWN:
				if b.pressed:
					_dist = minf(600.0, _dist * 1.16); _update_cam()
			MOUSE_BUTTON_RIGHT:
				_orbiting = b.pressed and not b.shift_pressed
				_panning = b.pressed and b.shift_pressed
			MOUSE_BUTTON_MIDDLE:
				_panning = b.pressed
			MOUSE_BUTTON_LEFT:
				if b.pressed and b.alt_pressed:
					_orbiting = true
				elif b.pressed:
					_press_at = b.position
					var h := _hit_handle(b.position)
					if not h.is_empty() and _place_kind == "":
						_sel_feat = int(h["idx"])
						_drag = {"idx": _sel_feat, "moved": false}
						_refresh_panel()
					else:
						_drag = {}
						_handle_tap(b.position)
				else:
					_orbiting = false
					if not _drag.is_empty() and bool(_drag.get("moved", false)):
						_rebuild_track()
					_drag = {}
		_overlay.accept_event()
	elif event is InputEventMouseMotion:
		var m := event as InputEventMouseMotion
		_cursor = m.position
		if _orbiting:
			_orbit_by(m.relative)
		elif _panning:
			_pan_by(m.relative)
		elif not _drag.is_empty():
			_drag_feature_to(m.position)
		elif _place_kind != "":
			_overlay.queue_redraw()
		_overlay.accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.ctrl_pressed and k.keycode == KEY_Z:
			_do_undo(); get_viewport().set_input_as_handled()
		elif k.ctrl_pressed and k.keycode == KEY_Y:
			_do_redo(); get_viewport().set_input_as_handled()
		elif k.keycode == KEY_ESCAPE and _place_kind != "":
			_set_place_kind(""); get_viewport().set_input_as_handled()
		elif k.keycode == KEY_DELETE:
			_delete_selected(); get_viewport().set_input_as_handled()
		elif k.keycode == KEY_T:
			_toggle_top_down(); get_viewport().set_input_as_handled()
		elif k.keycode == KEY_F:
			_frame_selected(); get_viewport().set_input_as_handled()


func _handle_tap(at: Vector2) -> void:
	var hit := _hit_track(at)
	if _place_kind != "":
		if not hit.is_empty():
			_drop_feature_at(hit, _place_kind)
		return
	if not hit.is_empty():
		_sel_piece = int(hit["plan_idx"])
		_sel_feat = -1
		_refresh_panel()
		_overlay.queue_redraw()


func _drag_feature_to(at: Vector2) -> void:
	var hit := _hit_track(at)
	if hit.is_empty() or int(hit["plan_idx"]) != _sel_piece:
		return
	var p := _cur_piece()
	var feats: Array = p.get("features", [])
	var idx := int(_drag.get("idx", -1))
	if idx < 0 or idx >= feats.size():
		return
	if not bool(_drag.get("moved", false)):
		_push_undo()
		_drag["moved"] = true
	feats[idx]["at"] = float(hit["at"])
	if feats[idx].has("lat"):
		feats[idx]["lat"] = float(hit["lat"])
	_overlay.queue_redraw()


func _orbit_by(rel: Vector2) -> void:
	_top_down = false
	_yaw -= rel.x * 0.007
	_pitch = clampf(_pitch - rel.y * 0.007, -1.48, -0.08)
	_update_cam()


func _pan_by(rel: Vector2) -> void:
	var right := _cam.global_basis.x
	var fwd := Vector3(_cam.global_basis.z.x, 0.0, _cam.global_basis.z.z).normalized()
	var sc := _dist * 0.0018
	_pivot += (-right * rel.x - fwd * rel.y) * sc
	_update_cam()


# ---------------------------------------------------------------- Save / Load / Share

func _save_track() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_plan, "  "))
		f.close()
		_toast("Saved!")


func _load_saved() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
		if parsed is Dictionary and parsed.has("pieces") and not (parsed["pieces"] as Array).is_empty():
			_plan = parsed
			return
	_plan = Compiler.default_plan()


func _copy_share_code() -> void:
	DisplayServer.clipboard_set(JSON.stringify(_plan))
	_toast("Copied track JSON!")


func _toast(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg


# ---------------------------------------------------------------- Compact Widget Helpers

func _panel_box_node(col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_color = Color(0.32, 0.44, 0.60, 0.45)
	sb.set_border_width_all(1)
	sb.content_margin_left = 8; sb.content_margin_right = 8
	sb.content_margin_top = 6; sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb)
	return p


func _lbl(txt: String, col: Color, sz := 14) -> Label:
	var l := Label.new()
	l.text = txt
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_override("font", Kit.font())
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	return l


func _btn(txt: String, col: Color, cb: Callable, min_w := 0, expand := false) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(min_w, 40)
	if expand:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_override("font", Kit.font())
	b.add_theme_font_size_override("font_size", 13)
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(8)
	sb.border_color = Color(1, 1, 1, 0.22)
	sb.set_border_width_all(1)
	b.add_theme_stylebox_override("normal", sb)
	var sh := sb.duplicate() as StyleBoxFlat
	sh.bg_color = col.lightened(0.14)
	b.add_theme_stylebox_override("hover", sh)
	b.pressed.connect(cb)
	return b


func _slider(title: String, mn: float, mx: float, cur: float, step: float, setter: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := _lbl(title, Color(0.84, 0.92, 1.0), 13)
	l.custom_minimum_size.x = 96
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var val_lbl := _lbl(str(snappedf(cur, step)), Color(1.0, 0.92, 0.56), 13)
	val_lbl.custom_minimum_size.x = 46
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.size_flags_horizontal = Control.SIZE_SHRINK_END
	var sl := HSlider.new()
	sl.min_value = mn; sl.max_value = mx; sl.step = step; sl.value = cur
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.custom_minimum_size.y = 32
	sl.drag_started.connect(_push_undo)
	sl.value_changed.connect(func(v: float) -> void:
		val_lbl.text = str(snappedf(v, step))
		setter.call(v))
	sl.drag_ended.connect(func(_changed: bool) -> void: _rebuild_track())
	row.add_child(l)
	row.add_child(sl)
	row.add_child(val_lbl)
	_panel_box.add_child(row)
