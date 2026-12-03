extends RefCounted
## Pure-GDScript compiler for the online & mobile 3D Track Editor.
## Turns an editable course plan dictionary directly into a real TrackData object
## (no Node.js / make_courses.mjs required, 100% WebGL 2 & mobile browser compatible!).

const TrackData := preload("res://scripts/track/track_data.gd")

const STAGES: Array[String] = [
	"shiverstone_peak", "glacial_pass", "beach", "aurora_highway", "pirate_ship", "magic_castle",
]
const STAGE_LABELS := {
	"shiverstone_peak": "Shiverstone Peak",
	"glacial_pass": "Glacial Pass",
	"beach": "Sunny Beach",
	"aurora_highway": "Aurora Highway",
	"pirate_ship": "Pirate Ship",
	"magic_castle": "Magic Castle",
}
const EDGE_LIP := {"wall": 1.3, "soft": 0.4, "rail": 0.7, "drop": 0.0}
const SAMPLE_STEP := 2.0


static func default_plan() -> Dictionary:
	return {
		"id": "custom",
		"name": "My Track",
		"stage": "shiverstone_peak",
		"laps": 2,
		"close_loop": true,
		"pieces": [
			_make_piece("p1", 70.0, 0.0, 10.0, 9.0, 0.0, "slide", [{"kind": "pad", "at": 0.65, "lat": 0.0}]),
			_make_piece("p2", 85.0, 42.0, 14.0, 9.5, 10.0, "slide", [{"kind": "ramp", "at": 0.45, "lat": 0.0, "length": 9.6, "height": 2.35}]),
			_make_piece("p3", 80.0, -52.0, 13.0, 9.5, -10.0, "slide", [{"kind": "rail_right", "at": 0.5, "lat": 4.0, "length": 36.0, "height": 0.92}]),
			_make_piece("p4", 85.0, 35.0, 12.0, 9.0, 6.0, "slide", [{"kind": "ring", "at": 0.5, "lat": 0.0, "height": 2.5}]),
		],
	}


static func _make_piece(pid: String, length := 70.0, turn := 0.0, drop := 11.0, hw := 9.0, bank := 0.0, surf := "slide", feats: Array = []) -> Dictionary:
	return {
		"id": pid,
		"type": "slide",
		"length": length,
		"turn": turn,
		"drop": drop,
		"half_width": hw,
		"bank": bank,
		"surface": surf,
		"edge_l": "wall",
		"edge_r": "wall",
		"waves": false,
		"wave_count": 4,
		"wave_height": 1.8,
		"bubbles": false,
		"launch_time": 1.8,
		"features": feats.duplicate(true),
	}


static func compile(plan: Dictionary) -> RefCounted:
	return TrackData.from_dict(compile_dict(plan))


static func compile_dict(plan: Dictionary) -> Dictionary:
	var src_pieces: Array = plan.get("pieces", [])
	if src_pieces.is_empty():
		src_pieces = default_plan()["pieces"]
	var stage_id := str(plan.get("stage", "shiverstone_peak"))
	var cname := str(plan.get("name", "My Track"))
	var laps := clampi(int(plan.get("laps", 2)), 1, 5)
	var close_loop := bool(plan.get("close_loop", true))
	var gravity := 19.0

	var joints: Array = []
	var pieces: Array = []
	var start_idxs: Array = []
	var lap_idxs: Array = []
	var all_pos: Array[Vector3] = []

	# 1. Build Start Platform -> Drop-In -> Lap Line (joint 2 = M at origin, heading 0 = -Z)
	var j_start := _add_joint(joints, "S0", Vector3(0.0, 8.0, 44.0), 0.0, 0.0, 9.0, -0.10)
	var j_drop := _add_joint(joints, "D0", Vector3(0.0, 8.0, 26.0), 0.0, 0.0, 9.0, -0.05)
	var j_lap := _add_joint(joints, "M", Vector3(0.0, 0.0, 0.0), 0.0, -0.25, float(src_pieces[0].get("half_width", 9.0)), 0.0)

	var p_plat := _build_slide_piece(
		"platform", "start", "flat", false, j_start, j_drop,
		Vector3(0.0, 8.0, 44.0), 0.0, 18.0, 0.0, 0.0, 9.0, 9.0, 0.0,
		"wall", "wall", false, 0, 0.0, false, [], 0.0, 0.0, all_pos
	)
	var p_drop := _build_slide_piece(
		"drop_in", "slide", "slide", false, j_drop, j_lap,
		Vector3(0.0, 8.0, 26.0), 0.0, 26.0, 0.0, 8.0, 9.0, float(src_pieces[0].get("half_width", 9.0)), 0.0,
		"wall", "wall", false, 0, 0.0, false, [], 0.0, 0.0, all_pos
	)
	pieces.append(p_plat)
	pieces.append(p_drop)
	start_idxs = [0, 1]

	# 2. Chain all lap pieces cleanly from joint M
	var cur_pos := Vector3(0.0, 0.0, 0.0)
	var cur_head := 0.0 # radians, 0 = -Z
	var cur_joint := j_lap
	var total_len := 0.0
	for sp: Dictionary in src_pieces:
		total_len += maxf(14.0, float(sp.get("length", 70.0)))
	var loop_extra := 60.0 if close_loop else 0.0
	var denom := maxf(1.0, total_len + loop_extra)
	var run_len := 0.0

	for i in src_pieces.size():
		var sp: Dictionary = src_pieces[i]
		var pid := str(sp.get("id", "p%d" % (i + 1)))
		var ptype := str(sp.get("type", "slide"))
		var plen := maxf(14.0, float(sp.get("length", 70.0)))
		var pturn := deg_to_rad(float(sp.get("turn", 0.0)))
		var pdrop := float(sp.get("drop", 11.0))
		var hw := clampf(float(sp.get("half_width", 9.0)), 4.5, 18.0)
		var next_hw := hw
		if i + 1 < src_pieces.size():
			next_hw = clampf(float(src_pieces[i + 1].get("half_width", hw)), 4.5, 18.0)
		var prog0 := run_len / denom
		var prog1 := (run_len + plen) / denom
		run_len += plen

		if ptype == "launch":
			# Open break / jump gap in the track!
			var end_head := cur_head + pturn
			var mid_h := cur_head + pturn * 0.5
			var dir_v := Vector3(sin(mid_h), 0.0, -cos(mid_h))
			var end_pos := cur_pos + dir_v * plen + Vector3(0.0, -pdrop, 0.0)
			var j_next := _add_joint(joints, "J_%s" % pid, end_pos, end_head, -0.18, next_hw, prog1)
			var ltime := clampf(float(sp.get("launch_time", clampf(plen / 25.0, 0.7, 4.5))), 0.4, 6.0)
			var p_launch := _build_launch_piece(pid, cur_joint, j_next, cur_pos, end_pos, ltime, gravity, prog0, prog1)
			var idx := pieces.size()
			pieces.append(p_launch)
			lap_idxs.append(idx)
			cur_pos = end_pos
			cur_head = end_head
			cur_joint = j_next
		else:
			var bank := clampf(float(sp.get("bank", 0.0)), -32.0, 32.0)
			var surf := str(sp.get("surface", "slide"))
			var el := str(sp.get("edge_l", "wall"))
			var er := str(sp.get("edge_r", "wall"))
			var has_w := bool(sp.get("waves", false))
			var wc := clampi(int(sp.get("wave_count", 4)), 1, 10)
			var wh := clampf(float(sp.get("wave_height", 1.8)), 0.4, 4.5)
			var has_b := bool(sp.get("bubbles", false))
			var feats: Array = sp.get("features", [])
			var built := _build_slide_piece(
				pid, "slide", surf, true, cur_joint, -1,
				cur_pos, cur_head, plen, pturn, pdrop, hw, next_hw, bank,
				el, er, has_w, wc, wh, has_b, feats, prog0, prog1, all_pos
			)
			var end_p: Vector3 = built["_end_pos"]
			var end_h: float = built["_end_head"]
			built.erase("_end_pos")
			built.erase("_end_head")
			var grade := -pdrop / maxf(plen, 1.0)
			var j_next := _add_joint(joints, "J_%s" % pid, end_p, end_h, grade, next_hw, prog1)
			built["to"] = j_next
			var idx := pieces.size()
			pieces.append(built)
			lap_idxs.append(idx)
			cur_pos = end_p
			cur_head = end_h
			cur_joint = j_next

	# 3. Close the loop automatically with a launch arc back to a landing strip before M!
	if close_loop:
		var land_start := Vector3(0.0, 4.0, 22.0)
		var j_land := _add_joint(joints, "LAND", land_start, 0.0, -0.18, float(src_pieces[0].get("half_width", 9.0)), 0.96)
		var gap_d := Vector2(land_start.x - cur_pos.x, land_start.z - cur_pos.z).length()
		var ltime := clampf(gap_d / 28.0, 1.1, 4.8)
		var p_close := _build_launch_piece("loop_launch", cur_joint, j_land, cur_pos, land_start, ltime, gravity, run_len / denom, 0.96)
		var p_land := _build_slide_piece(
			"loop_land", "slide", "slide", true, j_land, j_lap,
			land_start, 0.0, 22.0, 0.0, 4.0, float(src_pieces[0].get("half_width", 9.0)), float(src_pieces[0].get("half_width", 9.0)), 0.0,
			"wall", "wall", false, 0, 0.0, false, [], 0.96, 1.0, all_pos
		)
		p_land.erase("_end_pos")
		p_land.erase("_end_head")
		var li := pieces.size()
		pieces.append(p_close)
		pieces.append(p_land)
		lap_idxs.append(li)
		lap_idxs.append(li + 1)

	# 4. Wire `next` pointers
	pieces[0]["next"] = [1]
	pieces[1]["next"] = [lap_idxs[0]]
	for k in lap_idxs.size():
		var cur_i: int = lap_idxs[k]
		var nxt_i: int = lap_idxs[(k + 1) % lap_idxs.size()]
		pieces[cur_i]["next"] = [nxt_i]

	# 5. Compute normalized minimap coordinates across all sampled points
	var min_x := INF; var max_x := -INF; var min_z := INF; var max_z := -INF
	for v: Vector3 in all_pos:
		min_x = minf(min_x, v.x); max_x = maxf(max_x, v.x)
		min_z = minf(min_z, v.z); max_z = maxf(max_z, v.z)
	var span := maxf(maxf(max_x - min_x, max_z - min_z), 10.0)
	var cx := (min_x + max_x) * 0.5
	var cz := (min_z + max_z) * 0.5
	for p: Dictionary in pieces:
		var flat: Array = p.get("pos", [])
		var m_arr: Array = []
		if p["type"] == "launch":
			var ja: Array = joints[int(p["from"])]["pos"]
			var jb: Array = joints[int(p["to"])]["pos"]
			m_arr = [(float(ja[0]) - cx) / span + 0.5, (float(ja[2]) - cz) / span + 0.5,
					(float(jb[0]) - cx) / span + 0.5, (float(jb[2]) - cz) / span + 0.5]
		else:
			for i in range(0, flat.size(), 3):
				m_arr.append((float(flat[i]) - cx) / span + 0.5)
				m_arr.append((float(flat[i + 2]) - cz) / span + 0.5)
		p["mini"] = m_arr

	var lap_time := maxf(18.0, (total_len + loop_extra) / 22.0)
	return {
		"id": str(plan.get("id", "custom")),
		"name": cname,
		"stage": stage_id,
		"laps": laps,
		"lap_time": lap_time,
		"gravity": gravity,
		"fingerprint": str(hash(JSON.stringify(plan))),
		"playable": true,
		"variety": false,
		"surfaces": {},
		"joints": joints,
		"lap_joint": j_lap,
		"lap": lap_idxs,
		"start": start_idxs,
		"drops": [],
		"mini": {"cx": cx, "cz": cz, "span": span},
		"sections": [],
		"chick": null,
		"missing": [],
		"problems": [],
		"pieces": pieces,
		"aprons": [],
		"splits": [],
	}


static func _add_joint(joints: Array, jid: String, pos: Vector3, heading: float, grade: float, hw: float, progress: float) -> int:
	var idx := joints.size()
	joints.append({
		"id": jid,
		"pos": [pos.x, pos.y, pos.z],
		"heading": heading,
		"grade": grade,
		"half_width": hw,
		"progress": progress,
	})
	return idx


static func _build_launch_piece(pid: String, from_j: int, to_j: int, a: Vector3, b: Vector3, time_s: float, g: float, prog0: float, prog1: float) -> Dictionary:
	var dx := b.x - a.x
	var dz := b.z - a.z
	var dist := maxf(1.0, Vector2(dx, dz).length())
	var heading := atan2(dx, -dz)
	var vh := dist / time_s
	var vy := (b.y - a.y + 0.5 * g * time_s * time_s) / time_s
	return {
		"id": pid,
		"type": "launch",
		"surface": "",
		"lap": true,
		"set_piece": "none",
		"set_place": {},
		"features": [],
		"props": [],
		"next": [],
		"from": from_j,
		"to": to_j,
		"split": -1,
		"way": -1,
		"from_offset": 0.0,
		"to_offset": 0.0,
		"progress": [prog0, prog1],
		"seconds": time_s,
		"clock": [0.0, time_s],
		"length": dist,
		"gates": [0.0, 1.0],
		"mini": [0.5, 0.5, 0.5, 0.5],
		"launch": {
			"how": "catapult",
			"time": time_s,
			"up": vy,
			"along": vh,
			"heading": heading,
			"land_speed": clampf(vh * 0.9, 14.0, 32.0),
		},
	}


static func _build_slide_piece(
	pid: String, ptype: String, surface: String, is_lap: bool, from_j: int, to_j: int,
	start_pos: Vector3, start_head: float, length: float, turn_rad: float, drop: float,
	hw0: float, hw1: float, bank_deg: float, edge_l: String, edge_r: String,
	has_waves: bool, wave_count: int, wave_height: float, has_bubbles: bool,
	features: Array, prog0: float, prog1: float, all_pos: Array[Vector3]
) -> Dictionary:
	var n := maxi(6, int(round(length / SAMPLE_STEP)) + 1)
	var step := length / float(n - 1)
	var pos_flat: Array = []
	var heading_arr: Array = []
	var grade_arr: Array = []
	var bend_arr: Array = []
	var hl: Array = []; var hr: Array = []
	var fl: Array = []; var fr: Array = []
	var sl: Array = []; var sr: Array = []
	var ll: Array = []; var lr: Array = []
	var rl: Array = []; var rr: Array = []
	var fcl: Array = []; var fcr: Array = []
	var ol: Array = []; var or_: Array = []
	var cross_arr: Array = []; var sh_arr: Array = []; var cv_arr: Array = []
	var clock_arr: Array = []

	var p := start_pos
	var h := start_head
	var lip_l := float(EDGE_LIP.get(edge_l, 1.3))
	var lip_r := float(EDGE_LIP.get(edge_r, 1.3))
	var fence_l := 2.6 if edge_l == "wall" else (1.4 if edge_l == "rail" else 0.0)
	var fence_r := 2.6 if edge_r == "wall" else (1.4 if edge_r == "rail" else 0.0)
	var open_l := 1.0 if edge_l == "drop" else 0.0
	var open_r := 1.0 if edge_r == "drop" else 0.0
	var secs := length / 22.0

	for i in n:
		var u := float(i) / float(n - 1)
		if i > 0:
			var h_mid := start_head + turn_rad * (u - 0.5 / float(n - 1))
			var dy := -drop / float(n - 1)
			p += Vector3(sin(h_mid) * step, dy, -cos(h_mid) * step)
			h = start_head + turn_rad * u
		var hw := lerpf(hw0, hw1, u)
		var bank_bell := sin(u * PI)
		var cur_bank := deg_to_rad(bank_deg * bank_bell)
		var side_h := 2.4 * (1.0 - 0.6 * maxf(open_l, open_r))
		pos_flat.append(p.x); pos_flat.append(p.y); pos_flat.append(p.z)
		all_pos.append(p)
		heading_arr.append(h)
		grade_arr.append(-drop / maxf(length, 1.0))
		bend_arr.append(turn_rad / maxf(length, 1.0))
		hl.append(hw); hr.append(hw)
		fl.append(hw); fr.append(hw)
		sl.append(0.8); sr.append(0.8)
		ll.append(lip_l); lr.append(lip_r)
		rl.append(hw + 1.2); rr.append(hw + 1.2)
		fcl.append(fence_l); fcr.append(fence_r)
		ol.append(open_l); or_.append(open_r)
		cross_arr.append(cur_bank)
		sh_arr.append(side_h)
		cv_arr.append(2.4)
		clock_arr.append(u * secs)

	var bubbles_arr: Array = []
	if has_bubbles:
		bubbles_arr.append({"row": "row_" + pid, "at": 0.5, "lats": [-5.0, -1.7, 1.7, 5.0], "strong_lats": []})
	var waves_val: Variant = {"count": wave_count, "height": wave_height, "grow": 0.0, "broad": 0.1} if has_waves else null

	return {
		"id": pid,
		"type": ptype,
		"surface": surface,
		"lap": is_lap,
		"set_piece": "none" if features.is_empty() else "",
		"set_place": {},
		"features": features.duplicate(true),
		"props": [],
		"next": [],
		"from": from_j,
		"to": to_j,
		"split": -1,
		"way": -1,
		"from_offset": 0.0,
		"to_offset": 0.0,
		"progress": [prog0, prog1] if is_lap else [],
		"seconds": secs,
		"clock": clock_arr,
		"length": length,
		"gates": [0.5] if is_lap else [],
		"mini": [],
		"pos": pos_flat,
		"heading": heading_arr,
		"grade": grade_arr,
		"bend": bend_arr,
		"half_left": hl, "half_right": hr,
		"floor_left": fl, "floor_right": fr,
		"soft_left": sl, "soft_right": sr,
		"lip_left": ll, "lip_right": lr,
		"rim_left": rl, "rim_right": rr,
		"fence_left": fcl, "fence_right": fcr,
		"open_left": ol, "open_right": or_,
		"shape": {"tilt": cross_arr, "rise_left": sh_arr, "rise_right": sh_arr, "curve": cv_arr},
		"edge_left": edge_l,
		"edge_right": edge_r,
		"patches": [],
		"roof": [],
		"raised": false,
		"bubbles": bubbles_arr,
		"pads": [],
		"waves": waves_val,
		"steps": [],
		"relief": [],
		"blocks": [],
		"small": [],
		"best_line": null,
		"_end_pos": p,
		"_end_head": h,
	}
