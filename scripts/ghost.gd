extends Node3D
## Time Trial ghost recorder and translucent playback penguin.
## Saves personal-best runs per course in user://ghosts/<course_id>.json (IndexedDB on web).

const Look := preload("res://scripts/penguin_look.gd")
const Anim := preload("res://scripts/penguin_anim.gd")

const DIR := "user://ghosts"
const SAMPLE_STEP := 0.067		# ~15 Hz

var course_id := ""
var best_time := -1.0
var recording := false

var _rec: Array = []
var _rec_clock := 0.0
var _play: Array = []
var _play_idx := 0
var _model: Node3D
var _anim: RefCounted
var _pivot: Node3D
var _ghost_mat: StandardMaterial3D


static func path_for(id: String) -> String:
	return "%s/%s.json" % [DIR, id.validate_filename()]


static func best_for(id: String) -> float:
	var p := path_for(id)
	if not FileAccess.file_exists(p):
		return -1.0
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return -1.0
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		return float(parsed.get("time", -1.0))
	return -1.0


func setup(id: String) -> void:
	course_id = id
	_rec = []
	_rec_clock = 0.0
	_play = []
	_play_idx = 0
	recording = true
	best_time = -1.0
	var p := path_for(id)
	if not FileAccess.file_exists(p):
		return
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return
	var samples: Variant = parsed.get("samples", [])
	if not (samples is Array) or (samples as Array).size() < 2:
		return
	best_time = float(parsed.get("time", -1.0))
	_play = samples
	_spawn_model(str(parsed.get("skin", "l_0_0_0")))


func _spawn_model(skin: String) -> void:
	_pivot = Node3D.new()
	add_child(_pivot)
	_model = Look.new_model(skin)
	Look.prepare(_model)
	Look.dress_model(_model, skin)
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.albedo_color = Color(0.52, 0.92, 1.0, 0.44)
	_ghost_mat.emission_enabled = true
	_ghost_mat.emission = Color(0.32, 0.82, 1.0)
	_ghost_mat.emission_energy_multiplier = 0.55
	_ghost_mat.roughness = 0.25
	for mesh: MeshInstance3D in Look.meshes_of(_model):
		mesh.material_override = _ghost_mat
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.layers = 3
	_pivot.add_child(_model)
	_anim = Anim.new()
	_anim.setup(_model)
	_anim.play("stand")


func step(clock: float, target: Node3D, delta: float) -> void:
	if recording and target != null and is_instance_valid(target):
		_rec_clock += delta
		if _rec.is_empty() or _rec_clock >= SAMPLE_STEP:
			_rec_clock = 0.0
			var p := target.global_position
			var d: Vector3 = target.face_dir
			var flags := (1 if target.on_foot else 0) | (2 if target.on_butt else 0) | (4 if target.tucked else 0)
			_rec.append([snappedf(clock, 0.001), snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01),
					snappedf(d.x, 0.01), snappedf(d.y, 0.01), snappedf(d.z, 0.01), flags])
	if _pivot == null or _play.size() < 2:
		return
	while _play_idx + 1 < _play.size() - 1 and float(_play[_play_idx + 1][0]) < clock:
		_play_idx += 1
	var a: Array = _play[_play_idx]
	var b: Array = _play[mini(_play_idx + 1, _play.size() - 1)]
	var t0 := float(a[0])
	var t1 := float(b[0])
	var u := clampf((clock - t0) / maxf(t1 - t0, 0.001), 0.0, 1.0)
	var pos := Vector3(lerpf(float(a[1]), float(b[1]), u), lerpf(float(a[2]), float(b[2]), u), lerpf(float(a[3]), float(b[3]), u))
	var fwd := Vector3(lerpf(float(a[4]), float(b[4]), u), lerpf(float(a[5]), float(b[5]), u), lerpf(float(a[6]), float(b[6]), u))
	if fwd.length_squared() < 0.001:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	_pivot.global_position = pos
	var up := Vector3.UP
	var look := Basis.looking_at(fwd, up)
	_pivot.global_basis = look.orthonormalized()
	var flags := int(a[7]) if a.size() > 7 else 0
	var clip := "stand" if (flags & 1) != 0 else ("butt_slide" if (flags & 2) != 0 else ("tuck" if (flags & 4) != 0 else "slide"))
	_anim.play(clip, 1.0, 0.14)


## Call on finish: saves the recorded ghost if it beats the previous best time. Returns true if new record.
func finish(time: float, skin: String) -> bool:
	recording = false
	if _rec.size() < 4:
		return false
	if best_time >= 0.0 and time >= best_time:
		return false
	best_time = time
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(path_for(course_id), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"time": snappedf(time, 0.001), "skin": skin, "samples": _rec}))
	return true
