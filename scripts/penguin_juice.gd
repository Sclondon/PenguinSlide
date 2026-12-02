extends SkeletonModifier3D
## Procedural animation juice and extra poses for all five penguin kinds:
## - Overlapping action & follow-through (head/neck lag on turns, landings, and breathing)
## - New standing/idle animations: waving, celebrating, dizzy, sleeping
## - Sliding jump-up & look-back cheer variations (4 distinct styles looking at the camera)
##
## Works purely on shared skeleton bone names (body, neck, head, flipper_l, flipper_r,
## foot_l, foot_r, tail) in model space (-Z forward, +Y up, +X right), so it suits every
## kind of penguin and feeds cleanly into cloth.gd right after it.

const BONES := ["body", "neck", "head", "flipper_l", "flipper_r", "foot_l", "foot_r", "tail"]

## Current extra pose: "", "wave", "celebrate", "dizzy", "sleep", "cheer".
var mode := ""
## 0..3: which look-back jump-cheer variation is active when mode == "cheer".
var cheer_style := 0
## 0..1 normalized progress through the current cheer jump.
var cheer_t := 0.0
## 1 when standing upright, 0 when lying prone on belly/butt.
var standing := 1.0
## Subtle overlapping-action impulses driven by penguin_look.gd (radians).
var lag_yaw := 0.0
var lag_pitch := 0.0
var lag_roll := 0.0
## 0..1 idle breathing/anticipation crouch (e.g. revving on the grid).
var crouch := 0.0

## Extra visual hop height (m) and extra spin (radians) exported back to penguin_look.gd.
var extra_hop := 0.0
var extra_spin := 0.0
var extra_squash := 0.0
var suppress_flap := false

var _ids := {}
var _clock := 0.0
var _mode_clock := 0.0
var _last_mode := ""
var _blend := 0.0
var _active_mode := ""


func _ready() -> void:
	var skel := get_skeleton()
	if skel == null:
		return
	for name_str: String in BONES:
		_ids[name_str] = skel.find_bone(name_str)


func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or _ids.is_empty():
		return
	_clock += delta
	if mode != _last_mode:
		_last_mode = mode
		if mode != "":
			_active_mode = mode
			_mode_clock = 0.0
	if mode != "":
		_mode_clock += delta
		var rate := 16.0 if mode == "cheer" else 8.0
		_blend = move_toward(_blend, 1.0, delta * rate)
	else:
		_blend = move_toward(_blend, 0.0, delta * 7.0)
		if _blend <= 0.001:
			_active_mode = ""

	extra_hop = 0.0
	extra_spin = 0.0
	extra_squash = 0.0
	suppress_flap = false

	# Subtle living idle breathing + anticipation crouch + overlapping-action follow-through.
	var breath := sin(_clock * 2.6) * 0.035 * standing * (1.0 - _blend * 0.7)
	var body_pitch := breath - crouch * 0.28 + lag_pitch * 0.45
	var body_roll := lag_roll * 0.35
	var body_yaw := 0.0
	var neck_pitch := breath * 0.6 + crouch * 0.14 + lag_pitch * 0.5
	var neck_yaw := lag_yaw * 0.45
	var neck_roll := lag_roll * 0.3
	var head_pitch := crouch * 0.22 + lag_pitch * 0.75
	var head_yaw := lag_yaw * 0.85
	var head_roll := lag_roll * 0.45
	var fl_up := crouch * 0.35
	var fl_fwd := -crouch * 0.45
	var fr_up := crouch * 0.35
	var fr_fwd := -crouch * 0.45
	var foot_l_pitch := 0.0
	var foot_r_pitch := 0.0
	var tail_pitch := breath * 1.4
	var tail_yaw := 0.0

	if _blend > 0.001 and _active_mode != "":
		var w := smoothstep(0.0, 1.0, _blend)
		var t := _mode_clock
		match _active_mode:
			"wave":
				suppress_flap = true
				# Friendly high right-flipper wave, counter-lean, warm head tilt, happy bounce.
				var wag := sin(t * 11.5)
				var bounce := absf(sin(t * 5.75))
				body_roll += -0.14 * w
				body_pitch += (0.06 * bounce) * w
				head_roll += (-0.18 + 0.08 * wag) * w
				head_pitch += 0.12 * w
				head_yaw += -0.12 * w
				fr_up += (1.75 + 0.38 * wag) * w
				fr_fwd += (0.28 + 0.12 * cos(t * 11.5)) * w
				fl_up += (-0.25 + 0.08 * bounce) * w
				tail_yaw += 0.35 * sin(t * 11.5) * w
				extra_squash = (bounce * 0.08 - 0.03) * w

			"celebrate":
				suppress_flap = true
				# Joyful victory dance: squash-stretch bounces, alternating high wing pumps, tail wag.
				var phase := fposmod(t * 2.15, 1.0)
				var hop_u := clampf((phase - 0.18) / 0.68, 0.0, 1.0)
				var air := sin(hop_u * PI) if (phase > 0.18 and phase < 0.86) else 0.0
				var antic := sin(phase / 0.18 * PI) if phase <= 0.18 else 0.0
				var land := sin((phase - 0.86) / 0.14 * PI) if phase >= 0.86 else 0.0
				extra_hop = air * 0.34 * w
				extra_squash = (air * 0.18 - antic * 0.16 - land * 0.18) * w
				var alt := sin(t * 6.8)
				var pump := 0.5 + 0.5 * sin(t * 13.6)
				body_roll += 0.18 * alt * w
				body_pitch += (0.14 * air - 0.12 * antic) * w
				head_pitch += (0.22 * air + 0.08 * pump) * w
				head_roll += -0.22 * alt * w
				fl_up += (1.45 + 0.45 * sin(t * 13.6)) * w
				fr_up += (1.45 + 0.45 * sin(t * 13.6 + PI * 0.65)) * w
				fl_fwd += 0.25 * w
				fr_fwd += 0.25 * w
				foot_l_pitch += -0.35 * air * w
				foot_r_pitch += -0.35 * air * w
				tail_yaw += 0.55 * sin(t * 18.0) * w

			"dizzy":
				suppress_flap = true
				# Woozy circling head & swaying body, out-of-phase flailing flippers.
				var swirl := t * 5.2
				body_roll += 0.22 * sin(swirl) * w
				body_pitch += 0.16 * cos(swirl) * w
				neck_roll += 0.18 * sin(swirl - 0.6) * w
				neck_pitch += 0.14 * cos(swirl - 0.6) * w
				head_yaw += 0.42 * sin(swirl * 0.85) * w
				head_roll += 0.32 * cos(swirl - 1.0) * w
				head_pitch += (0.18 * sin(swirl * 1.3) - 0.1) * w
				fl_up += (0.55 + 0.5 * sin(swirl * 1.7)) * w
				fr_up += (0.55 + 0.5 * sin(swirl * 1.7 + PI)) * w
				fl_fwd += 0.35 * cos(swirl * 1.7) * w
				fr_fwd += -0.35 * cos(swirl * 1.7) * w
				extra_squash = 0.06 * sin(swirl * 2.0) * w

			"sleep":
				suppress_flap = true
				# Gentle dozing breath, heavy drooping head, periodic cartoon nod-and-jerk-up.
				var breath_slow := sin(t * 1.65)
				var nod_cycle := fposmod(t, 3.4)
				var nod_drop := 0.0
				if nod_cycle < 2.6:
					# Slowly nods lower and lower...
					nod_drop = smoothstep(0.0, 2.6, nod_cycle) * 0.34
				else:
					# ...then suddenly jerks partway back up before drifting off again!
					var jerk := (nod_cycle - 2.6) / 0.8
					nod_drop = lerpf(0.34, 0.04, smoothstep(0.0, 0.35, jerk))
				body_pitch += (-0.08 + 0.05 * breath_slow) * w
				neck_pitch += (-0.14 - nod_drop * 0.32 + 0.04 * breath_slow) * w
				head_pitch += (-0.22 - nod_drop * 0.55 + 0.05 * breath_slow) * w
				head_roll += (0.14 + 0.06 * sin(t * 0.9)) * w
				fl_up += (-0.22 + 0.05 * breath_slow) * w
				fr_up += (-0.22 + 0.05 * breath_slow) * w
				fl_fwd += 0.10 * w
				fr_fwd += 0.10 * w
				extra_squash = (0.045 * breath_slow - 0.04) * w

			"cheer":
				suppress_flap = true
				# 4 distinct sliding jump-up & look-back-at-camera cheer variations!
				var u := clampf(cheer_t, 0.0, 1.0)
				# Anticipation (0..0.11) -> Air hop (0.11..0.87) -> Landing squash (0.87..1.0)
				var antic := sin(u / 0.11 * PI) if u < 0.11 else 0.0
				var air_u := clampf((u - 0.11) / 0.76, 0.0, 1.0)
				var in_air := u >= 0.11 and u <= 0.87
				var arc := sin(air_u * PI) if in_air else 0.0
				var land := sin((u - 0.87) / 0.13 * PI) if u > 0.87 else 0.0
				# Smooth envelope for the look-back pose during the jump.
				var pose_w := smoothstep(0.06, 0.22, u) * (1.0 - smoothstep(0.76, 0.94, u)) * w
				match cheer_style % 4:
					0:
						# Variation 0: Look-Back Double Fist-Pump!
						extra_hop = arc * 0.68 * w
						extra_squash = (sin(air_u * PI) * 0.22 * (1.0 - 0.5 * air_u) - antic * 0.20 - land * 0.24) * w
						var pump := sin(air_u * TAU * 2.0)
						body_pitch += (0.34 * pose_w - 0.16 * antic * w)
						# Twist neck & head back over right shoulder to beam at the chase camera
						neck_yaw += -0.68 * pose_w
						head_yaw += -1.32 * pose_w
						head_pitch += (0.26 + 0.12 * pump) * pose_w
						head_roll += 0.22 * pose_w
						fl_up += (1.55 + 0.42 * pump) * pose_w
						fr_up += (1.55 + 0.42 * pump) * pose_w
						fl_fwd += 0.35 * pose_w
						fr_fwd += 0.35 * pose_w
						tail_yaw += 0.55 * sin(air_u * TAU * 3.0) * pose_w
					1:
						# Variation 1: 360-degree Joy Spin-Hop + Look-Back!
						extra_hop = arc * 0.76 * w
						extra_squash = (arc * 0.24 - antic * 0.22 - land * 0.26) * w
						var spin_ease := smoothstep(0.0, 0.85, air_u)
						extra_spin = spin_ease * TAU * (1.0 if in_air else 0.0) * w
						var end_look := smoothstep(0.42, 0.72, air_u) * (1.0 - smoothstep(0.84, 1.0, air_u)) * w
						body_pitch += 0.22 * pose_w
						neck_yaw += -0.58 * end_look
						head_yaw += -1.25 * end_look
						head_pitch += 0.28 * end_look
						fl_up += 1.25 * pose_w
						fr_up += 1.25 * pose_w
						fl_fwd += -0.25 * pose_w
						fr_fwd += -0.25 * pose_w
						foot_l_pitch += -0.3 * pose_w
						foot_r_pitch += -0.3 * pose_w
					2:
						# Variation 2: One-Wing Salute & Jaunty Side-Tilt Look-Back!
						extra_hop = arc * 0.62 * w
						extra_squash = (arc * 0.18 - antic * 0.18 - land * 0.22) * w
						var wave := sin(air_u * TAU * 2.5)
						body_roll += -0.42 * pose_w
						body_pitch += 0.28 * pose_w
						# Look back over left shoulder with a cheeky tilt
						neck_yaw += 0.68 * pose_w
						head_yaw += 1.32 * pose_w
						head_roll += (-0.28 + 0.1 * wave) * pose_w
						head_pitch += 0.24 * pose_w
						fr_up += (1.75 + 0.42 * wave) * pose_w
						fr_fwd += 0.3 * pose_w
						fl_up += -0.2 * pose_w
						foot_l_pitch += 0.35 * sin(air_u * TAU * 3.0) * pose_w
						foot_r_pitch += -0.35 * sin(air_u * TAU * 3.0) * pose_w
					_:
						# Variation 3: Starfish Belly-Pop + Look-Back!
						extra_hop = arc * 0.80 * w
						extra_squash = (arc * 0.28 - antic * 0.24 - land * 0.28) * w
						body_pitch += 0.45 * pose_w
						neck_pitch += 0.22 * pose_w
						neck_yaw += -0.62 * pose_w
						head_yaw += -1.28 * pose_w
						head_pitch += 0.32 * pose_w
						fl_up += 1.65 * pose_w
						fr_up += 1.65 * pose_w
						fl_fwd += -0.45 * pose_w
						fr_fwd += -0.45 * pose_w
						foot_l_pitch += -0.55 * pose_w
						foot_r_pitch += -0.55 * pose_w
						tail_pitch += 0.45 * pose_w
						tail_yaw += 0.65 * sin(air_u * TAU * 4.0) * pose_w

			"air_star":
				suppress_flap = true
				# Looking up & spinning joyfully like a shooting star (big jumps / launches / boost air!).
				var spin_ang := fposmod(t * 5.8, TAU)
				extra_spin = spin_ang * w
				body_pitch += 0.36 * w
				neck_pitch += 0.34 * w
				head_pitch += 0.46 * w
				head_roll += 0.14 * sin(t * 6.0) * w
				fl_up += (1.35 + 0.18 * sin(t * 10.0)) * w
				fr_up += (1.35 + 0.18 * cos(t * 10.0)) * w
				fl_fwd += -0.35 * w
				fr_fwd += -0.35 * w
				foot_l_pitch += (-0.42 + 0.18 * sin(t * 9.0)) * w
				foot_r_pitch += (-0.42 - 0.18 * sin(t * 9.0)) * w
				tail_pitch += 0.32 * w
				extra_squash = 0.08 * sin(t * 8.0) * w

			"air_panic":
				suppress_flap = true
				# Panicking & wiggling (bonked, seal-bounced, hit, or falling off stage!).
				var flail := sin(t * 25.0)
				var kick := sin(t * 21.0)
				body_roll += 0.24 * sin(t * 14.0) * w
				body_pitch += (-0.18 + 0.14 * cos(t * 16.0)) * w
				neck_yaw += 0.32 * sin(t * 13.0) * w
				head_yaw += 0.55 * sin(t * 15.0) * w
				head_pitch += (0.20 + 0.18 * sin(t * 19.0)) * w
				head_roll += 0.28 * cos(t * 17.0) * w
				fl_up += (1.15 + 0.65 * flail) * w
				fr_up += (1.15 - 0.65 * flail) * w
				fl_fwd += (0.38 * cos(t * 25.0)) * w
				fr_fwd += (-0.38 * cos(t * 25.0)) * w
				foot_l_pitch += 0.68 * kick * w
				foot_r_pitch += -0.68 * kick * w
				tail_yaw += 0.72 * flail * w

			"air_focus":
				suppress_flap = true
				# Focusing & spinning cleanly (fast belly-dive / high-speed ramp air!).
				var drill := fposmod(t * 8.5, TAU)
				body_roll += drill * w
				body_pitch += -0.10 * w
				neck_pitch += 0.14 * w
				head_pitch += 0.16 * w
				fl_up += -0.35 * w
				fr_up += -0.35 * w
				fl_fwd += -0.62 * w
				fr_fwd += -0.62 * w
				foot_l_pitch += -0.55 * w
				foot_r_pitch += -0.55 * w
				extra_squash = 0.14 * w

			"air_idle":
				suppress_flap = true
				# Casual bean-bag toss idle (loose, relaxed floppy float for normal hops!).
				var sway := sin(t * 4.2)
				var bob := cos(t * 3.1)
				body_pitch += (0.14 * sway) * w
				body_roll += (0.18 * bob) * w
				neck_pitch += (0.12 * cos(t * 4.2)) * w
				head_pitch += (0.18 * sway) * w
				head_roll += (-0.22 * bob) * w
				fl_up += (0.55 + 0.32 * sin(t * 4.6)) * w
				fr_up += (0.55 + 0.32 * cos(t * 4.6)) * w
				fl_fwd += 0.18 * bob * w
				fr_fwd += -0.18 * bob * w
				foot_l_pitch += (0.28 * sin(t * 5.2)) * w
				foot_r_pitch += (-0.28 * sin(t * 5.2 + 0.9)) * w
				tail_pitch += 0.22 * sway * w

	# Apply top-down in local bone space so child bones (and cloth) inherit every motion cleanly.
	_turn_euler(skel, _ids.get("body", -1), body_pitch, body_yaw, body_roll)
	_turn_euler(skel, _ids.get("neck", -1), neck_pitch, neck_yaw, neck_roll)
	_turn_euler(skel, _ids.get("head", -1), head_pitch, head_yaw, head_roll)
	_turn_flipper(skel, _ids.get("flipper_l", -1), -1.0, fl_up, fl_fwd)
	_turn_flipper(skel, _ids.get("flipper_r", -1), 1.0, fr_up, fr_fwd)
	_turn_euler(skel, _ids.get("foot_l", -1), foot_l_pitch, 0.0, 0.0)
	_turn_euler(skel, _ids.get("foot_r", -1), foot_r_pitch, 0.0, 0.0)
	_turn_euler(skel, _ids.get("tail", -1), tail_pitch, tail_yaw, 0.0)


func _turn_euler(skel: Skeleton3D, bone: int, pitch: float, yaw: float, roll: float) -> void:
	if bone < 0 or (absf(pitch) < 0.0005 and absf(yaw) < 0.0005 and absf(roll) < 0.0005):
		return
	var q_model := Quaternion(Vector3.UP, yaw) * Quaternion(Vector3.RIGHT, pitch) * Quaternion(Vector3.FORWARD, roll)
	_apply_model_rot(skel, bone, q_model)


func _turn_flipper(skel: Skeleton3D, bone: int, side: float, up_ang: float, fwd_ang: float) -> void:
	if bone < 0 or (absf(up_ang) < 0.0005 and absf(fwd_ang) < 0.0005):
		return
	var q_model := Quaternion(Vector3.UP, side * fwd_ang) * Quaternion(Vector3.FORWARD, -side * up_ang)
	_apply_model_rot(skel, bone, q_model)


func _apply_model_rot(skel: Skeleton3D, bone: int, q_model: Quaternion) -> void:
	var parent := skel.get_bone_parent(bone)
	var parent_q := skel.get_bone_global_pose(parent).basis.orthonormalized().get_rotation_quaternion() if parent >= 0 else Quaternion.IDENTITY
	var q_local := parent_q.inverse() * q_model * parent_q
	skel.set_bone_pose_rotation(bone, (q_local * skel.get_bone_pose_rotation(bone)).normalized())
