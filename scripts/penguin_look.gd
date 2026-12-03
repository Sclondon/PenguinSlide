extends Node
## How a penguin looks: the only script that touches its meshes and effects. For a new
## model, change scenes/Penguin.tscn and this. penguin.gd (the physics) only says what the
## penguin is doing: face_dir, ground_normal, locked, finished, grounded, rough, steer, on_foot, braking, rev,
## tucked, flip_angle (radians), stunned, boosting, surge (0..1), and its skin.

const Looks := preload("res://scripts/looks.gd")
const Anim := preload("res://scripts/penguin_anim.gd")
const Items := preload("res://scripts/items.gd")
const LeanFold := preload("res://scripts/lean_fold.gd")
const Flap := preload("res://scripts/flap.gd")
const Juice := preload("res://scripts/penguin_juice.gd")
const ZapLook := preload("res://scripts/zap_look.gd")
const SharkRide := preload("res://scripts/shark_ride.gd")
const Fx := preload("res://scripts/fx.gd")
const SpeechBubble := preload("res://scripts/speech_bubble.gd")
const Cloth := preload("res://scripts/cloth.gd")
const ClothPieces := preload("res://scripts/cloth_pieces.gd")
const CourseWind := preload("res://scripts/course_wind.gd")
## Turns the moving cape, scarf and bobble off everywhere (they keep their own shapes).
static var cloth_on := true
const ICE_RATE := 2.0
const PEAKS_APART := 0.5
## A gentle wind for every course, until each has its own.
static var wind: Dictionary = CourseWind.BREEZE.duplicate()
## Everything that's different about each kind (in Looks.KINDS' order): its files' name, its
## name for the cloth, zap and jellies, how far below the body its tricks reach, the line it
## leans round, and where its ice crown goes on its head bone: y, z and its scale.
const KINDS := [
	{"file": "gentoo", "cloth": "gentoo", "trick_reach": 0.28, "lean_axis": 0.250, "crown": Vector3(0.4791, -0.3152, 1.0)},
	{"file": "emperor", "cloth": "emperor", "trick_reach": 0.38, "lean_axis": 0.268, "crown": Vector3(0.5234, -0.2825, 0.791)},
	{"file": "magellanic", "cloth": "magellanic", "trick_reach": 0.28, "lean_axis": 0.325, "crown": Vector3(0.4439, -0.2657, 0.862)},
	{"file": "macaroni", "cloth": "macaroni", "trick_reach": 0.32, "lean_axis": 0.233, "crown": Vector3(0.4005, -0.3312, 0.954)},
	{"file": "chinstrap", "cloth": "chinstrap", "trick_reach": 0.28, "lean_axis": 0.308, "crown": Vector3(0.4453, -0.2786, 0.876)},
	{"file": "adelie", "cloth": "adelie", "trick_reach": 0.28, "lean_axis": 0.300, "crown": Vector3(0.4460, -0.2800, 0.880)},
	{"file": "little_blue", "cloth": "little_blue", "trick_reach": 0.24, "lean_axis": 0.290, "crown": Vector3(0.3900, -0.2600, 0.820)},
	{"file": "king", "cloth": "king", "trick_reach": 0.36, "lean_axis": 0.270, "crown": Vector3(0.5100, -0.2850, 0.800)},
	{"file": "royal", "cloth": "royal", "trick_reach": 0.32, "lean_axis": 0.233, "crown": Vector3(0.4005, -0.3312, 0.954)},
]
## The macaroni's crest, one for each kind of headwear. They wear the body's colours.
const CRESTS: Array[StringName] = [&"crest", &"crest_tucked_hat", &"crest_tucked_band"]
const COLOUR_PATH := "res://models/penguin/%s.png"
## From the capsule's centre to the middle of its round end.
const CAPSULE_HALF := 0.25
## From the capsule's centre to the ground under it.
const GROUND := 0.7

@export var prone_lean_deg: float = 0.0
@export var prone_drop: float = 0.0
@export var tuck_drop: float = 0.0
## How quickly the sliding clips' own lean follows the stick.
@export var lean_smooth: float = 10.0
@export_group("Leaning into turns")
## The furthest the body rolls towards the inside of a turn, counting the clips' own lean
## (degrees), and how much of it is already in the clips at full steering. Only how it looks.
@export var lean_most: float = 50.0
@export var clip_lean: float = 17.6
## How much the stick counts, and how much really changing direction does.
@export var lean_by_steer: float = 0.5
@export var lean_by_turn: float = 0.5
## The share of it there is when slow, growing to all of it at lean_full_speed (m/s).
@export var lean_slow: float = 0.75
@export var lean_full_speed: float = 18.0
## How long it takes to lean, and to come back (seconds), without ever going past.
@export var lean_in_time: float = 0.2
@export var lean_out_time: float = 0.25
## The share of it while tucked, and the furthest it leans on foot (degrees).
@export var lean_tuck: float = 0.65
@export var lean_foot: float = 14.0
## It rolls round a line this far below the body's middle when lying down, and from where it
## touches the ground when it isn't (metres). It's raised a little as it leans, lying, on
## its butt and on foot, so nothing goes into the ground (metres, at a right angle).
@export var lean_axis: float = 0.25
@export var lean_base: float = 0.70
@export var lean_lift: float = 0.06
@export var lean_base_lift: float = 0.36
@export var lean_foot_lift: float = 0.38
## How far the flipper on the inside folds up, against how far the body is rolled.
@export var lean_fold: float = 1.6
## How far the cloth's floor is raised as it leans on its butt, for the cape's hem (metres,
## at a right angle).
@export var cape_rise: float = 0.2
@export_group("Flapping")
## While sliding: how far the flippers flap each way (degrees), and how often, at
## sweep_from and slower and at sweep_full and faster (flaps a second).
@export var flap_size: float = 8.0
@export var flap_rate_slow: float = 4.0
@export var flap_rate_fast: float = 1.0
## They point further back the faster it goes: from this speed, to all the way at this one
## (m/s), by this much (degrees).
@export var sweep_from: float = 8.0
@export var sweep_full: float = 45.0
@export var sweep_most: float = 45.0
## The share of both on its butt, and of the flap in the hardest turns.
@export var flap_butt: float = 0.5
@export var flap_turn: float = 0.5
## How long both take to start and stop, and the sweep to follow its speed (seconds).
@export var flap_ease: float = 0.15
@export var sweep_time: float = 0.25
@export_group("")
## Changing between its butt and its belly happens in a small hop, so its feet clear the
## ground. Only how it's drawn: the physics doesn't hop.
@export var hop_time: float = 0.32
@export var hop_height: float = 0.38
## Tricks reach this far below where the body would be lying: near the ground it's drawn
## that much higher.
@export var trick_reach: float = 0.28
## The flash while it's protected: flashes a second at most, the share of pixels gone while
## blinked on, and the share of each cycle that is dithered (the rest is completely solid).
@export var flash_rate: float = 2.8
@export var flash_peak: float = 0.5
@export var flash_share: float = 0.45
## Over this long at the end it can only get more solid (seconds).
@export var flash_end: float = 0.12
@export var clip_blend: float = 0.15
## Into and out of the brake, where the flippers move furthest.
@export var brake_blend: float = 0.22
## The ground speed each clip's feet match at normal playback (m/s).
@export var walk_clip_speed: float = 1.15
@export var run_clip_speed: float = 2.45
## It walks up to this speed and runs above it, with a margin so it can't flicker.
@export var run_from: float = 1.5
@export var run_margin: float = 0.2
## On the belly: enters the dive pose above this speed and returns to the flapping belly
## pose below it, with a margin so it can't flicker (m/s).
@export var dive_pose_speed: float = 26.0
@export var dive_pose_margin: float = 2.0
## The fastest the legs play, so they never blur.
@export var max_playback: float = 1.95
## Waiting on the start line: how far it rocks once the button is held too long.
@export var wobble: float = 0.22
@export var turn_smooth: float = 12.0
@export var spray_min_speed: float = 3.0
@export var spray_full_speed: float = 35.0

var body: RigidBody3D
var pivot: Node3D
var model: Node3D
var spray: CPUParticles3D

var _face_dir := Vector3.FORWARD
var _lean := 1.0
var _tuck := 0.0
var _spin := 0.0
var anim: RefCounted
var _turn := 0.0
## The whole lean wanted and how fast it's changing, and the part the clips are showing
## (degrees, + to the right).
var _tilt := 0.0
var _tilt_rate := 0.0
var _clip_tilt := 0.0
var _turning := 0.0
var _last_way := Vector3.ZERO
## 0 rolling round its middle, 1 round where it touches the ground.
var _on_base := 0.0
var _tilt_lift := 0.0
var _hop := 0.0
var cloth: SkeletonModifier3D
var _fold: SkeletonModifier3D
var _flap: SkeletonModifier3D
var _juice: SkeletonModifier3D
var _flap_phase := 0.0
var _flap_share := 0.0
var _flap_butt := 0.0
var _flap_speed := 0.0
## Volume-preserving squash & stretch spring (-0.35 squash to +0.35 stretch) and secondary momentum.
var _sq := 0.0
var _sq_v := 0.0
var _speed_stretch := 0.0
var _mom_pitch := 0.0
var _mom_pitch_v := 0.0
var _mom_yaw := 0.0
var _mom_yaw_v := 0.0
var _last_speed := 0.0
var _last_steer := 0.0
var _was_grounded := true
var _was_air := 0.0
var _idle_time := 0.0
var _done_time := 0.0
var _sleep_puff := 0.0
var _was_sleeping := false
## Live per-penguin body material for independent eye expressions, blinking, and opening beak.
var _face_mat: ShaderMaterial
var _beak_open := 0.0
var _chirp_left := 0.0
var _blink_wait := 2.4
var _blink_t := 0.0
var _pop_scale := 0.0
var _was_tricking := false
## The way up it was last posed by, for the cloth too.
var _up := Vector3.UP
var _wind := Vector3.ZERO
var _wind_in := 0
var _worn := ""
## How many flashes so far; the middle of each is at a half.
var _flash_phase := 0.0
var _ice_phase := 0.0
## Seconds since the middle of the last flash of either kind.
var _since_peak := 10.0
## The share of pixels left out just now.
var flash := 0.0
var _raise := 0.0
var zap: RefCounted
## This sting's X-ray has been dealt with, shown or not.
var _zap_begun := false
## How long the flash while it is protected still has to wait, whatever cuts the zap short.
var _flash_wait := 0.0
## How long ago each flash of any kind in the last second was.
var _peaks: Array[float] = []
var _crown: MeshInstance3D
## Every shark in the race (race_items.gd sets this), and the one it's on.
var sharks: Array = []
var shark: Node3D
var _last_flip := 0.0
var _hidden := false
var _wobble_clock := 0.0
var _waddle_phase := 0.0
var _waddle_amp := 0.0
const FLASH := preload("res://shaders/flash.gdshader")
const CEL := preload("res://shaders/penguin_cel.gdshader")
const GOGGLES_CEL := preload("res://shaders/goggles_cel.gdshader")

## 1.0 = crisp cel shading, 0.0 = upgraded smooth stylized shading.
static var cel_shading := true
static var _stage_shade := Color(0.54, 0.60, 0.78)
static var _stage_rim := Color(0.95, 0.98, 1.0)
## Every ShaderMaterial created with CEL, GOGGLES_CEL or FLASH, so stage lighting & cel toggle update them all.
static var _cel_mats: Array[ShaderMaterial] = []

## By kind * 100 + colour.
static var _colour_made := {}
static var _clothes: Material
## Recoloured clothes materials by clothes_colour index (0..5), and see-through goggles by index.
static var _clothes_made := {}
static var _goggles_made := {}
## The flashing version of each normal material (they share one program).
static var _flash_made := {}
var _label: Label3D
var _flame: CPUParticles3D
## For the dust (fx.gd): how long it has been off the ground, whether it was boosting, and how
## long until a tumble's next puffs.
var _air_for := 0.0
var _was_boosting := false
var _tumble_puff := 0.0

static var _puff_quad: QuadMesh


func setup(penguin: RigidBody3D) -> void:
	body = penguin
	pivot = body.get_node("MeshPivot")
	model = body.get_node("MeshPivot/Model")
	var kind := Looks.kind(body.skin)
	if kind > 0:
		var other := new_model(body.skin)
		other.transform = model.transform
		model.free()
		other.name = "Model"
		pivot.add_child(other)
		model = other
	trick_reach = KINDS[kind]["trick_reach"]
	lean_axis = KINDS[kind]["lean_axis"]
	spray = body.get_node("SnowSpray")
	spray.mesh = _soft_quad()
	spray.amount = 30
	spray.lifetime = 0.45
	_dress()
	_flap = Flap.new()
	_flap_phase = float(body.racer_id) * 1.7
	model.get_node("penguin_rig/Skeleton3D").add_child(_flap)
	_fold = LeanFold.new()
	model.get_node("penguin_rig/Skeleton3D").add_child(_fold)
	_juice = Juice.new()
	model.get_node("penguin_rig/Skeleton3D").add_child(_juice)
	cloth = add_cloth(model, body.skin, body.controls != null, body.racer_id)
	if not body.did.is_connected(_on_did):
		body.did.connect(_on_did)
	anim = Anim.new()
	anim.setup(model)
	anim.play("stand")
	zap = ZapLook.new()
	zap.setup(model.get_node("penguin_rig/Skeleton3D/skeleton"), meshes_of(model))
	for mesh in meshes_of(model):
		mesh.layers = 3
	(model.get_node("penguin_rig/Skeleton3D/skeleton") as MeshInstance3D).layers = 3
	var head := BoneAttachment3D.new()
	model.get_node("penguin_rig/Skeleton3D").add_child(head)
	head.bone_name = "head"
	var crown_at: Vector3 = KINDS[kind]["crown"]
	_crown = MeshInstance3D.new()
	_crown.mesh = Items.mesh("ice_crown_worn")
	_crown.layers = 3
	_crown.transform = Transform3D(Basis.from_scale(Vector3.ONE * crown_at.z), Vector3(0.0, crown_at.x, crown_at.y))
	_crown.visible = false
	head.add_child(_crown)
	face(body.face_dir)


## A model of the kind of penguin a look is. dress_model() still has to dress it.
static func new_model(id: String) -> Node3D:
	var kind := Looks.kind(id)
	var file: String = KINDS[kind]["file"]
	var made: Node3D = (load("res://models/penguin/penguin%s.glb" % ("" if file == "" else "_" + file)) as PackedScene).instantiate()
	made.set_meta(&"kind", kind)
	return made


static func kind_of(penguin_model: Node3D) -> int:
	return int(penguin_model.get_meta(&"kind", 0))


static func is_body(mesh: Node) -> bool:
	return mesh.name == &"penguin" or CRESTS.has(mesh.name)


static func ice_for(mesh: Node, kind: int) -> Material:
	return Items.ice(is_body(mesh), KINDS[kind]["file"])


## Loops the clips (they come in without it).
static func prepare(penguin_model: Node3D) -> void:
	var player: AnimationPlayer = penguin_model.get_node("AnimationPlayer")
	for clip in player.get_animation_list():
		player.get_animation(clip).loop_mode = Animation.LOOP_NONE if Anim.ONCE.has(clip) else Animation.LOOP_LINEAR


## Creates a stylized cel/smooth ShaderMaterial (shared shader program, no instance uniforms).
static func make_cel_material(tex: Texture2D, is_clothes := false, style_idx := 0, piece_name := "") -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = CEL
	if tex != null:
		m.set_shader_parameter(&"albedo_tex", tex)
	var st: Dictionary = Looks.style_of(piece_name, style_idx) if is_clothes else Looks.ACCESSORY_STYLES[0]
	var alt := str(st.get("alt", ""))
	m.set_shader_parameter(&"pattern_kind", int(st["pattern"]) if is_clothes else 0)
	m.set_shader_parameter(&"primary_col", st["primary"] as Color)
	m.set_shader_parameter(&"accent_col", st["accent"] as Color)
	var is_glossy := alt in ["puffer", "headphones", "cap_back"]
	m.set_shader_parameter(&"fuzz_amount", 0.0 if is_glossy else (0.04 if is_clothes else 0.065))
	m.set_shader_parameter(&"cel_mode", 1.0 if cel_shading else 0.0)
	m.set_shader_parameter(&"shade", _stage_shade)
	m.set_shader_parameter(&"rim_color", _stage_rim)
	m.set_shader_parameter(&"highlight", 0.24 if is_glossy else (0.03 if is_clothes else 0.08))
	m.set_shader_parameter(&"gloss", 34.0 if is_glossy else (20.0 if is_clothes else 28.0))
	m.set_shader_parameter(&"rim_gain", 0.22 if is_glossy else (0.14 if is_clothes else 0.24))
	m.set_shader_parameter(&"core_gain", 0.06 if is_clothes else 0.09)
	m.set_shader_parameter(&"outline", 0.18 if is_clothes else 0.32)
	_cel_mats.append(m)
	return m


## Creates a translucent-lens or shaded-sunglasses cel ShaderMaterial for goggles.
static func _make_goggles_material(tex: Texture2D, style_idx := 0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = GOGGLES_CEL
	if tex != null:
		m.set_shader_parameter(&"albedo_tex", tex)
	var st: Dictionary = Looks.style_of("goggles", style_idx)
	var alt := str(st.get("alt", ""))
	m.set_shader_parameter(&"pattern_kind", int(st["pattern"]))
	m.set_shader_parameter(&"primary_col", st["primary"] as Color)
	m.set_shader_parameter(&"accent_col", st["accent"] as Color)
	var op := 0.26
	var lt: Color = st["accent"] as Color
	if alt == "sunglasses":
		op = 0.90
		lt = Color(0.05, 0.06, 0.09)
	elif alt == "rose_shades":
		op = 0.74
		lt = Color(0.94, 0.40, 0.56)
	elif alt == "cyber_visor":
		op = 0.68
		lt = Color(0.16, 0.96, 0.90)
	m.set_shader_parameter(&"lens_opacity", op)
	m.set_shader_parameter(&"lens_tint", lt)
	m.set_shader_parameter(&"cel_mode", 1.0 if cel_shading else 0.0)
	m.set_shader_parameter(&"shade", _stage_shade)
	m.set_shader_parameter(&"rim_color", _stage_rim)
	_cel_mats.append(m)
	return m


## Switches between crisp cel shading (true) and upgraded smooth stylized shading (false).
static func set_cel_shading(on: bool) -> void:
	cel_shading = on
	var v := 1.0 if on else 0.0
	var live: Array[ShaderMaterial] = []
	for m: ShaderMaterial in _cel_mats:
		if is_instance_valid(m):
			m.set_shader_parameter(&"cel_mode", v)
			live.append(m)
	_cel_mats = live


## Harmonizes the cool painted shadow tint and rim colour with the current stage skybox.
static func set_stage_light(shadow_col: Color, rim_col: Color) -> void:
	_stage_shade = shadow_col
	_stage_rim = rim_col
	var live: Array[ShaderMaterial] = []
	for m: ShaderMaterial in _cel_mats:
		if is_instance_valid(m):
			m.set_shader_parameter(&"shade", shadow_col)
			m.set_shader_parameter(&"rim_color", rim_col)
			live.append(m)
	_cel_mats = live


## One copy of the body's material for each colour, shared by every penguin of it. Called
## while the game loads, so nothing is read during a race.
static func load_colours() -> void:
	if not _colour_made.is_empty():
		return
	var sample: Node = preload("res://models/penguin/penguin.glb").instantiate()
	var base: BaseMaterial3D = sample.get_node("penguin_rig/Skeleton3D/penguin").mesh.surface_get_material(0)
	for k in Looks.COLOURS.size():
		var file_name := "penguin_gentoo" + Looks.COLOURS[k].trim_prefix("penguin")
		var path := COLOUR_PATH % file_name
		var tex: Texture2D = load(path) if ResourceLoader.exists(path) else base.albedo_texture
		_colour_made[k] = make_cel_material(tex, false)
	for k: int in _colour_made:
		_flash_for(_colour_made[k])
	for mesh in meshes_of(sample):
		var orig: Material = mesh.mesh.surface_get_material(0)
		if mesh.name == &"hat":
			var ctex: Texture2D = (orig as BaseMaterial3D).albedo_texture if orig is BaseMaterial3D else null
			for piece_name: String in ["hat", "earmuffs", "scarf", "jumper", "cape"]:
				var styles: Array = Looks.styles_for(piece_name)
				for c in styles.size():
					var cm := make_cel_material(ctex, true, c, piece_name)
					_clothes_made["%s_%d" % [piece_name, c]] = cm
					_flash_for(cm)
			var g_styles: Array = Looks.styles_for("goggles")
			for c in g_styles.size():
				var gm := _make_goggles_material(ctex, c)
				_goggles_made[c] = gm
				_flash_for(gm)
			_clothes = _clothes_made["hat_0"]
		else:
			_flash_for(orig)
	sample.free()


## The same for another kind, the first time one is dressed (before a race, or in the
## wardrobe). Their models come without pictures: their clothes wear our clothes' material.
static func _load_kind(kind: int) -> void:
	if _colour_made.has(kind * 100):
		return
	var file := "penguin_" + str(KINDS[kind]["file"])
	for k in Looks.COLOURS.size():
		var tex: Texture2D = load(COLOUR_PATH % (file + Looks.COLOURS[k].trim_prefix("penguin")))
		var material := make_cel_material(tex, false)
		_colour_made[kind * 100 + k] = material
		_flash_for(material)
	_flash_for(Items.ice(true, KINDS[kind]["file"]))


## The flashing version of a normal material: the same picture and cel lighting.
static func _flash_for(material: Material) -> ShaderMaterial:
	if not _flash_made.has(material):
		var made := ShaderMaterial.new()
		made.shader = FLASH
		if material is ShaderMaterial:
			var sm := material as ShaderMaterial
			made.set_shader_parameter(&"albedo_tex", sm.get_shader_parameter(&"albedo_tex"))
			made.set_shader_parameter(&"pattern_kind", sm.get_shader_parameter(&"pattern_kind"))
			made.set_shader_parameter(&"primary_col", sm.get_shader_parameter(&"primary_col"))
			made.set_shader_parameter(&"accent_col", sm.get_shader_parameter(&"accent_col"))
			made.set_shader_parameter(&"highlight", sm.get_shader_parameter(&"highlight"))
			made.set_shader_parameter(&"gloss", sm.get_shader_parameter(&"gloss"))
			made.set_shader_parameter(&"rim_gain", sm.get_shader_parameter(&"rim_gain"))
			made.set_shader_parameter(&"two_sided", true)
		elif material is BaseMaterial3D:
			var bm := material as BaseMaterial3D
			made.set_shader_parameter(&"albedo_tex", bm.albedo_texture)
			made.set_shader_parameter(&"two_sided", bm.cull_mode == BaseMaterial3D.CULL_DISABLED)
		made.set_shader_parameter(&"cel_mode", 1.0 if cel_shading else 0.0)
		made.set_shader_parameter(&"shade", _stage_shade)
		made.set_shader_parameter(&"rim_color", _stage_rim)
		_cel_mats.append(made)
		_flash_made[material] = made
	return _flash_made[material]


## The flashing version of whatever a mesh normally wears.
static func flash_material(mesh: MeshInstance3D) -> ShaderMaterial:
	var own: Material = mesh.get_surface_override_material(0)
	return _flash_for(own if own != null else mesh.mesh.surface_get_material(0))


## The body and every piece of clothing (the skeleton has other things under it).
static func meshes_of(penguin_model: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for node in penguin_model.get_node("penguin_rig/Skeleton3D").get_children():
		if node is MeshInstance3D and node.name != &"skeleton":
			out.append(node)
	return out


## Makes what the model wears move. `main` for the player's own; `number` keeps penguins
## from all working theirs out on the same frame. Null if it's turned off.
static func add_cloth(penguin_model: Node3D, id: String, main: bool, number := 0) -> SkeletonModifier3D:
	if not cloth_on:
		return null
	var kind := ClothPieces.of(KINDS[kind_of(penguin_model)]["cloth"])
	var made: SkeletonModifier3D = Cloth.new()
	penguin_model.get_node("penguin_rig/Skeleton3D").add_child(made)
	made.setup(kind["table"], kind["shapes"], kind["feet"], main, number)
	wear_cloth(made, id)
	return made


## Call with dress_model whenever the clothes change.
static func wear_cloth(made: SkeletonModifier3D, id: String) -> void:
	if made != null:
		var look := Looks.read(id)
		var worn: Array = [Looks.HEADS[look[1]], Looks.BODIES[look[2]]]
		# only the loose crest moves, never a tucked one
		if look[1] == 0 and made.get_parent().has_node("crest"):
			worn.append("crest")
		made.wear(worn)
		made.reset()


## Makes the cloth again, after its numbers have changed.
func rebuild_cloth() -> void:
	if cloth != null:
		cloth.wear([])
		cloth.queue_free()
	cloth = add_cloth(model, body.skin, body.controls != null, body.racer_id)


## It has been put somewhere else.
func reset_cloth() -> void:
	if cloth != null:
		cloth.reset()


## Puts the colour and clothes of a look (see looks.gd) on a model.
static func dress_model(penguin_model: Node3D, id: String) -> void:
	load_colours()
	var look := Looks.read(id)
	var skeleton := penguin_model.get_node("penguin_rig/Skeleton3D")
	var kind := kind_of(penguin_model)
	var hs := Looks.head_style(id)
	var bs := Looks.body_style(id)
	var head_piece: String = Looks.HEADS[look[1]]
	var body_piece: String = Looks.BODIES[look[2]]
	var goggles_mat: Material = _goggles_made.get(hs, _clothes)
	skeleton.get_node("skeleton").visible = false
	if kind > 0:
		_load_kind(kind)
	var body_mat: Material = _colour_made[kind * 100 + look[0]] if kind > 0 else _colour_made[look[0]]
	for mesh in meshes_of(penguin_model):
		if is_body(mesh):
			mesh.set_surface_override_material(0, body_mat)
		elif mesh.name == &"goggles":
			mesh.set_surface_override_material(0, goggles_mat)
		elif mesh.name in [&"hat", &"earmuffs"]:
			mesh.set_surface_override_material(0, _clothes_made.get("%s_%d" % [String(mesh.name), hs], _clothes))
		else:
			mesh.set_surface_override_material(0, _clothes_made.get("%s_%d" % [String(mesh.name), bs], _clothes))
	# Backwards snapback cap 3D brim on head bone when hat is wearing a cap_back style!
	var cap_st: Dictionary = Looks.style_of("hat", hs)
	var want_cap_brim := head_piece == "hat" and str(cap_st.get("alt", "")) == "cap_back"
	var brim_node := skeleton.get_node_or_null("CapBrimAttach") as BoneAttachment3D
	if want_cap_brim and brim_node == null:
		brim_node = BoneAttachment3D.new()
		brim_node.name = "CapBrimAttach"
		brim_node.bone_name = "head"
		skeleton.add_child(brim_node)
		var brim_mesh := MeshInstance3D.new()
		brim_mesh.name = "Brim"
		var box := BoxMesh.new()
		box.size = Vector3(0.46, 0.05, 0.34)
		brim_mesh.mesh = box
		brim_mesh.layers = 3
		var crown_at: Vector3 = KINDS[kind]["crown"]
		brim_mesh.position = Vector3(0.0, crown_at.x - 0.06, -crown_at.y + 0.14)
		brim_mesh.rotation.x = 0.18
		brim_node.add_child(brim_mesh)
	if brim_node != null:
		brim_node.visible = want_cap_brim
		if want_cap_brim:
			var bm := brim_node.get_node("Brim") as MeshInstance3D
			var mat := StandardMaterial3D.new()
			mat.albedo_color = cap_st["accent"] as Color
			mat.roughness = 0.65
			bm.material_override = mat
	if body_piece == "jumper" and str(Looks.style_of("jumper", bs).get("alt", "")) == "puffer":
		var jm := skeleton.get_node_or_null("jumper") as Node3D
		if jm != null:
			jm.scale = Vector3(1.06, 1.03, 1.07)
	else:
		var jm := skeleton.get_node_or_null("jumper") as Node3D
		if jm != null:
			jm.scale = Vector3.ONE
	if skeleton.has_node("crest"):
		skeleton.get_node("crest").visible = look[1] == 0
		skeleton.get_node("crest_tucked_hat").visible = Looks.HEADS[look[1]] == "hat"
		skeleton.get_node("crest_tucked_band").visible = Looks.HEADS[look[1]] in ["goggles", "earmuffs"]
	for piece in Looks.HEADS:
		if piece != "":
			skeleton.get_node(piece).visible = piece == Looks.HEADS[look[1]]
	for piece in Looks.BODIES:
		if piece != "":
			skeleton.get_node(piece).visible = piece == Looks.BODIES[look[2]]


## Out of sight, with its name and its effects: it would cover the screen (chase_cam.gd).
func set_in_the_way(on: bool) -> void:
	if on == _hidden:
		return
	_hidden = on
	pivot.visible = not on
	spray.visible = not on
	_flame.visible = not on


func in_the_way() -> bool:
	return _hidden


## Whether the name shows. The player's own never does.
func show_tag(on: bool) -> void:
	_label.visible = on and body.controls == null


func tag_position() -> Vector3:
	return _label.global_position


## Snap to a direction (the grid, a respawn).
func face(direction: Vector3) -> void:
	_face_dir = direction
	_spin = 0.0
	_pose()
	reset_cloth()


## Elastic volume-preserving squash (-0.35) or stretch (+0.35) impulse.
func pulse_squash(amount: float) -> void:
	_sq_v += amount * 14.0
	_sq = clampf(_sq + amount * 0.35, -0.35, 0.38)


func _on_did(what: String) -> void:
	match what:
		"jump":
			pulse_squash(0.28)
			_mom_pitch_v += 3.2
			_chirp_left = maxf(_chirp_left, 0.28)
		"dive":
			pulse_squash(0.24)
			_mom_pitch_v -= 3.5
		"launched":
			pulse_squash(0.32)
			_mom_pitch_v += 4.0
			_chirp_left = maxf(_chirp_left, 0.55)
		"belly":
			pulse_squash(-0.18)
		"trick":
			pulse_squash(0.34)
			_pop_scale = 0.28
			_mom_pitch_v += 3.0
			_chirp_left = maxf(_chirp_left, 0.45)
			_burst_trick_sparkles()
			if randf() < 0.45:
				SpeechBubble.say_event(body, "trick")
		"boost", "start_boost", "edge":
			pulse_squash(0.24)
			_mom_pitch_v += 2.6
			_chirp_left = maxf(_chirp_left, 0.35)
			if randf() < 0.32:
				SpeechBubble.say_event(body, "boost")
		"use":
			if randf() < 0.55:
				SpeechBubble.say_event(body, "item")
		"flip":
			pulse_squash(0.30)
			_pop_scale = 0.24
			_mom_pitch_v += 2.8
			_chirp_left = maxf(_chirp_left, 0.45)
			_burst_trick_sparkles()
		"fish":
			_chirp_left = maxf(_chirp_left, 0.22)
		"hit", "botch":
			pulse_squash(-0.34)
			_mom_pitch_v -= 4.5
			_chirp_left = maxf(_chirp_left, 0.5)
			if randf() < 0.65:
				SpeechBubble.say_event(body, "hit")
		"bonk":
			pulse_squash(-0.32)
			_mom_yaw_v += 5.5 * (1.0 if randf() < 0.5 else -1.0)
			_chirp_left = maxf(_chirp_left, 0.45)
			if randf() < 0.60:
				SpeechBubble.say_event(body, "hit")
		"cheer":
			pulse_squash(-0.18)
			_chirp_left = maxf(_chirp_left, 0.55)
			if randf() < 0.55:
				SpeechBubble.say_event(body, "pass" if body.cheer_style % 2 == 0 else "cheer")


func _burst_trick_sparkles() -> void:
	if _hidden or not is_instance_valid(Fx.shared):
		return
	var pos: Vector3 = body.get_global_transform_interpolated().origin
	var v: Vector3 = body.velocity()
	Fx.shared.burst("trick_pop", pos, _up, body.controls != null, "light", v, body.size, _up)


func update(delta: float) -> void:
	var v: Vector3 = body.velocity()
	var speed_3d := v.length()
	var speed_h := Vector2(v.x, v.z).length()
	_face_dir = _face_dir.lerp(body.face_dir, clampf(delta * turn_smooth, 0.0, 1.0)).normalized()
	# Up on its feet on the grid, grinding rails, and after the finish; belly/butt down to race.
	var standing: bool = body.locked or body.on_foot or body.grinding or (body.finished and speed_3d < 2.0)
	_wobble_clock += delta
	_lean = lerpf(_lean, 0.0 if standing else 1.0, clampf(delta * 7.0, 0.0, 1.0))
	_turn = lerpf(_turn, body.steer, clampf(delta * lean_smooth, 0.0, 1.0))
	var prev_hop := _hop
	_hop = maxf(0.0, _hop - delta / maxf(0.01, hop_time))
	if prev_hop > 0.78 and _hop <= 0.78:
		# Snap from brief anticipation crouch into upward stretch at hop launch.
		pulse_squash(0.18)
	elif prev_hop > 0.0 and _hop <= 0.0:
		# Elastic landing squash at the end of a butt <-> belly hop.
		pulse_squash(-0.15)
	if body.stunned > 0.0 and not body.tumbling:
		_spin += delta * 14.0
	else:
		_spin = lerpf(wrapf(_spin, -PI, PI), 0.0, clampf(delta * 10.0, 0.0, 1.0))
	_update_juice(v, speed_3d, speed_h, standing, delta)
	_update_face(delta)
	_pop_scale = move_toward(_pop_scale, 0.0, delta * 1.65)
	_move_zap()
	_play(standing, speed_h, delta)
	_tuck = lerpf(_tuck, 1.0 if anim.clip == "tuck" else 0.0, clampf(delta * 12.0, 0.0, 1.0))
	anim.lean(_turn)
	_tilt_over(v, standing, delta)
	_flap_flippers(v, delta)
	_move_flash(delta)
	_wear()
	zap.update(body.zapped_ago)
	var want := clampf(trick_reach - body.ground_clear, 0.0, trick_reach) if anim.clip.begins_with("trick") and anim.tricks else 0.0
	_raise = move_toward(_raise, want, delta * 4.0)
	_pose()
	_ride_shark(v)
	_move_cloth(v)
	_update_dust(v, delta)


## Updates volume-preserving squash & stretch, anticipation crouch, overlapping-action momentum,
## and chooses extra poses (wave, celebrate, dizzy, sleep, look-back jump cheers).
func _update_juice(_v: Vector3, speed_3d: float, speed_h: float, standing: bool, delta: float) -> void:
	var dt := minf(delta, 0.05)
	# Landing impact squash proportional to air time.
	if body.grounded and not _was_grounded and _was_air > 0.14:
		var hit_sq := -clampf(0.16 + _was_air * 0.24, 0.16, 0.38)
		pulse_squash(hit_sq)
		_mom_pitch_v -= clampf(_was_air * 4.0, 1.2, 4.5)
	if body.grounded:
		_was_air = 0.0
	else:
		_was_air += dt
	_was_grounded = body.grounded

	# Forward acceleration / braking secondary momentum + steering follow-through.
	var accel := clampf((speed_3d - _last_speed) / maxf(dt, 0.001), -40.0, 40.0)
	_last_speed = speed_3d
	var d_steer := clampf((body.steer - _last_steer) / maxf(dt, 0.001), -25.0, 25.0)
	_last_steer = body.steer

	# Target squash: anticipation crouch while revving, cute bouncy waddle hop while walking/running!
	var waddling: bool = standing and bool(body.grounded) and speed_h > 0.25 and not bool(body.locked) and not bool(body.grinding)
	var want_amp := clampf((speed_h - 0.2) / 2.2, 0.35, 1.0) if waddling else 0.0
	_waddle_amp = lerpf(_waddle_amp, want_amp, 1.0 - exp(-10.0 * dt))
	if _waddle_amp > 0.01:
		var cadence := lerpf(5.6, 8.8, clampf(speed_h / 3.4, 0.0, 1.0))
		_waddle_phase = fmod(_waddle_phase + dt * cadence, TAU)
	var target_sq := 0.0
	var rev_share := clampf(body.rev / maxf(0.01, body.start_late), 0.0, 1.0) if (body.locked and body.rev > 0.0) else 0.0
	if rev_share > 0.0:
		target_sq = -0.22 * rev_share
	elif _hop > 0.78:
		target_sq = -0.16
	elif _waddle_amp > 0.02:
		# Soft plant squash at footfall, perky stretch at the peak of each little waddle bounce!
		target_sq = (absf(sin(_waddle_phase)) - 0.42) * 0.16 * _waddle_amp
	var sq_force := (target_sq - _sq) * 190.0 - _sq_v * 14.0
	_sq_v += sq_force * dt
	_sq = clampf(_sq + _sq_v * dt, -0.36, 0.38)

	# Sleek forward elongation while boosting or in the high-speed dive pose.
	var want_fwd := 0.13 if body.boosting > 0.0 else (0.07 if anim != null and anim.clip == "tuck" else 0.0)
	_speed_stretch = lerpf(_speed_stretch, want_fwd, 1.0 - exp(-8.0 * dt))

	# Underdamped springs for secondary head/torso follow-through.
	var target_pitch := clampf(accel * 0.007 - body.braking * 0.22, -0.28, 0.24)
	_mom_pitch_v += ((target_pitch - _mom_pitch) * 120.0 - _mom_pitch_v * 12.0) * dt
	_mom_pitch = clampf(_mom_pitch + _mom_pitch_v * dt, -0.35, 0.35)

	var target_yaw := clampf(-body.steer * 0.22 - d_steer * 0.014, -0.38, 0.38)
	_mom_yaw_v += ((target_yaw - _mom_yaw) * 110.0 - _mom_yaw_v * 11.0) * dt
	_mom_yaw = clampf(_mom_yaw + _mom_yaw_v * dt, -0.45, 0.45)

	if _juice == null:
		return
	_juice.standing = 1.0 - _lean
	_juice.crouch = rev_share
	_juice.lag_pitch = _mom_pitch
	_juice.lag_yaw = _mom_yaw
	_juice.lag_roll = clampf(-d_steer * 0.012 + sin(_waddle_phase) * 0.14 * _waddle_amp, -0.30, 0.30)

	# Pick active extra pose: dizzy, sliding jump-cheer, celebrate, wave, or sleep.
	var want_mode := ""
	if _on_shark() or _is_zapped() or body.tumbling or absf(body.flip_angle) > 0.05:
		_idle_time = 0.0
	elif body.stunned > 0.0:
		want_mode = "dizzy"
		_idle_time = 0.0
	elif body.cheer_left > 0.0 and not standing:
		want_mode = "cheer"
		_juice.cheer_style = int(body.cheer_style)
		_juice.cheer_t = 1.0 - clampf(body.cheer_left / maxf(0.01, body.cheer_time), 0.0, 1.0)
		_idle_time = 0.0
	elif not body.grounded and not body.grinding and not body.locked and _was_air > 0.12:
		# Situational mid-air animations (still yields immediately whenever a trick spin starts!).
		_idle_time = 0.0
		if body.arc or body.boosting > 0.0 or _v.y > 7.5:
			want_mode = "air_star"
		elif body.safe_left > 0.0 or body.ground_clear > 10.0 or _v.y < -14.0:
			want_mode = "air_panic"
		elif not body.on_butt and speed_3d > 22.0:
			want_mode = "air_focus"
		else:
			want_mode = "air_idle"
	elif standing:
		if rev_share > 0.0:
			_idle_time = 0.0
		elif body.finished and speed_3d < 1.5:
			_done_time += dt
			want_mode = "sleep" if _done_time > 10.0 else "celebrate"
		elif body.locked:
			# Wave cheerfully on the start grid before revving!
			want_mode = "wave"
			_idle_time = 0.0
		elif speed_h < 0.25 and body.grounded:
			_idle_time += dt
			if _idle_time > 6.5:
				want_mode = "sleep"
			elif _idle_time > 2.2 and _idle_time < 4.4:
				want_mode = "wave"
		else:
			if _was_sleeping:
				pulse_squash(0.24)
			_idle_time = 0.0
	else:
		_idle_time = 0.0
		_done_time = 0.0
	if _was_sleeping and want_mode != "sleep":
		pulse_squash(0.22)
	_was_sleeping = want_mode == "sleep"
	_juice.mode = want_mode


## Gives this penguin its own body ShaderMaterial so its eyes and beak animate independently.
func _bind_face_mat() -> void:
	if model == null:
		return
	var skel := model.get_node_or_null("penguin_rig/Skeleton3D")
	if skel == null:
		return
	var body_mesh := skel.get_node_or_null("penguin") as MeshInstance3D
	if body_mesh == null:
		return
	var cur := body_mesh.get_surface_override_material(0) as ShaderMaterial
	if cur == null:
		return
	if _face_mat == null or _face_mat.get_shader_parameter(&"albedo_tex") != cur.get_shader_parameter(&"albedo_tex"):
		_face_mat = cur.duplicate() as ShaderMaterial
		_face_mat.set_shader_parameter(&"has_face", true)
		_cel_mats.append(_face_mat)
	body_mesh.set_surface_override_material(0, _face_mat)


## Drives live cartoon eye expressions, natural blinking, and 3D opening beak from gameplay state.
func _update_face(delta: float) -> void:
	if _face_mat == null or not is_instance_valid(_face_mat):
		return
	_chirp_left = maxf(0.0, _chirp_left - delta)
	var mode: String = _juice.mode if _juice != null else ""
	var tricking: bool = not body.grounded and absf(body.flip_angle) > 0.05
	var expr := 0
	var want_beak := 0.0
	if _was_sleeping or mode == "sleep":
		expr = 4
		# Gentle rhythmic snore breath
		want_beak = maxf(0.0, sin(_wobble_clock * 1.65)) * 0.38
	elif body.stunned > 0.0 or body.tumbling or mode == "dizzy" or mode == "air_panic":
		expr = 3
		# Wide-eyed panic squawk!
		want_beak = 0.72 + 0.28 * absf(sin(_wobble_clock * 13.0))
	elif tricking or mode == "cheer" or mode == "celebrate" or mode == "wave" or mode == "air_star" or body.boosting > 0.0:
		expr = 1
		# Joyful open-beak cheer / trick shout!
		if mode == "cheer" or mode == "celebrate" or tricking:
			want_beak = 0.65 + 0.30 * absf(sin(_wobble_clock * 11.0))
		elif mode == "wave":
			want_beak = 0.42 + 0.22 * absf(sin(_wobble_clock * 7.5))
		else:
			want_beak = 0.58
	elif mode == "air_focus" or (body.locked and body.rev > 0.0) or (anim != null and anim.clip == "tuck"):
		expr = 2
		want_beak = 0.16 if (body.locked and body.rev > body.start_late * 0.5) else 0.0
	else:
		expr = 0
		want_beak = 0.0
	if _chirp_left > 0.0:
		want_beak = maxf(want_beak, clampf(_chirp_left * 3.2, 0.0, 0.88))
	_beak_open = lerpf(_beak_open, want_beak, clampf(delta * 18.0, 0.0, 1.0))

	# Natural randomized blinking when eyes are in normal mode.
	var blink_val := 0.0
	if expr == 0:
		if _blink_t > 0.0:
			_blink_t = maxf(0.0, _blink_t - delta)
			var u := 1.0 - _blink_t / 0.14
			blink_val = sin(clampf(u, 0.0, 1.0) * PI)
		else:
			_blink_wait -= delta
			if _blink_wait <= 0.0:
				_blink_t = 0.14
				_blink_wait = 2.2 + fposmod(float(body.racer_id) * 1.37 + _wobble_clock * 0.91, 3.4)
	_face_mat.set_shader_parameter(&"eye_expr", expr)
	_face_mat.set_shader_parameter(&"blink", blink_val)
	_face_mat.set_shader_parameter(&"beak_open", _beak_open)


func _pose() -> void:
	# Blend "up" from world-up (standing) toward the ground normal (prone), or follow tunnel/rail up.
	var g_up: Vector3 = body.tunnel_up if body.in_tunnel else body.ground_normal
	var up := (g_up if (body.in_tunnel or body.grinding) else Vector3.UP.lerp(g_up, _lean))
	up = up.normalized() if up.length() > 0.01 else Vector3.UP
	_up = up
	var forward := _face_dir - up * _face_dir.dot(up)
	if forward.length() < 0.01:
		forward = _face_dir
	var spin_total: float = _spin + (float(_juice.extra_spin) if _juice != null else 0.0)
	forward = forward.normalized().rotated(up, spin_total)
	# the clips lay the penguin down: this only lines it up with the ground, and flips it
	var look := Basis.looking_at(forward, up)
	var pose := look.rotated(look.x, -_lean * deg_to_rad(prone_lean_deg) - (0.0 if anim != null and anim.tricks else body.flip_angle))
	if body.rev > body.start_late:
		pose = pose.rotated(forward, sin(_wobble_clock * 22.0) * wobble)
	# the rest of the lean, round the line it rests on, so it doesn't swing to the side
	var tilt := deg_to_rad(_tilt - _clip_tilt)
	var axis: Vector3 = -up * lerpf(lean_axis, lean_base, _on_base) * body.size
	var shift: Vector3 = axis - axis.rotated(forward, tilt)
	var side := absf(sin(tilt))
	shift += up * lerpf(lean_lift * side, lerpf(lean_foot_lift * side, lean_base_lift * side * side, _lean), _on_base) * body.size
	# how far that leaves its middle from where it would be, for the cloth
	_tilt_lift = shift.dot(up)
	_fold.fold = 0.0 if _on_shark() else tilt * lean_fold * (1.0 - _on_base)
	pose = pose.rotated(forward, tilt)
	if _waddle_amp > 0.01:
		# Playful side-to-side penguin waddle rock + tiny forward bob synchronized with each step!
		pose = pose.rotated(forward, sin(_waddle_phase) * 0.15 * _waddle_amp)
		pose = pose.rotated(pose.x, (absf(sin(_waddle_phase)) - 0.5) * 0.08 * _waddle_amp)
	# Volume-preserving squash & stretch (anchored so feet/belly stay grounded as it squashes).
	var body_size: float = float(body.size)
	var sq_total := clampf(_sq + (float(_juice.extra_squash) if _juice != null else 0.0), -0.36, 0.40)
	var sy := clampf(1.0 + sq_total, 0.66, 1.40)
	var sxz := 1.0 / sqrt(sy)
	var fwd_s := 1.0 + _speed_stretch
	var pop_s := 1.0 + _pop_scale * sin(clampf(_pop_scale / 0.28, 0.0, 1.0) * PI * 0.85)
	var scale_vec := Vector3(sxz / sqrt(fwd_s), sy, sxz * fwd_s) * (body_size * pop_s)
	pivot.global_basis = pose.orthonormalized().scaled_local(scale_vec)
	# Hop arc with brief anticipation dip during the first 22% of a butt <-> belly hop.
	var hop_lift := 0.0
	if _hop > 0.78:
		hop_lift = -0.05 * sin((1.0 - _hop) / 0.22 * PI)
	elif _hop > 0.0:
		hop_lift = sin((_hop / 0.78) * PI) * hop_height
	hop_lift += (float(_juice.extra_hop) if _juice != null else 0.0) * body_size
	if _waddle_amp > 0.01:
		# Cute bouncy lift on every footstep!
		hop_lift += absf(sin(_waddle_phase)) * 0.085 * _waddle_amp * body_size
	var sq_anchor := GROUND * (sy - 1.0) * 0.48 * body_size
	# on a slope the capsule's round end sits nearer the surface than its length
	pivot.position = up * (CAPSULE_HALF * (1.0 - up.y) - (prone_drop + tuck_drop * _tuck) * _lean + _raise + hop_lift + sq_anchor
			# however big it is drawn, it lies on the ground
			+ _zap_lift() - GROUND * (1.0 - body.size)) + shift


## Both only while it slides on its belly or butt, with the flippers out to the sides.
func _flap_flippers(v: Vector3, delta: float) -> void:
	_flap_speed = lerpf(_flap_speed, v.length(), 1.0 - exp(-2.0 * delta / maxf(0.01, sweep_time)))
	var sliding: bool = (anim.clip == "slide" or anim.clip == "butt_slide") and body.grounded and body.stunned <= 0.0 \
			and not body.on_foot and not body.locked and body.braking <= 0.1 and (_juice == null or not _juice.suppress_flap)
	var step := delta / maxf(0.01, flap_ease)
	_flap_share = move_toward(_flap_share, smoothstep(0.5, 2.0, _flap_speed) if sliding else 0.0, step)
	_flap_butt = move_toward(_flap_butt, 1.0 if body.on_butt else 0.0, step)
	var fast := clampf((_flap_speed - sweep_from) / maxf(0.1, sweep_full - sweep_from), 0.0, 1.0)
	# a little uneven, and no two racers the same
	var own := float(body.racer_id) * 2.3
	var rate := lerpf(flap_rate_slow, flap_rate_fast, fast) * (1.0 + 0.1 * sin(_wobble_clock * 1.3 + own))
	_flap_phase = fmod(_flap_phase + rate * TAU * delta, TAU)
	var share := _flap_share * lerpf(1.0, flap_butt, _flap_butt)
	var size := flap_size * (1.0 + 0.15 * sin(_wobble_clock * 0.9 + own))
	var turning := clampf(absf(_tilt) / maxf(1.0, lean_most), 0.0, 1.0)
	_flap.flap = deg_to_rad(size) * share * lerpf(1.0, flap_turn, turning) * sin(_flap_phase)
	# quickly at first, then less
	_flap.sweep = deg_to_rad(sweep_most) * share * pow(fast, 0.75)


## How far it leans into the turn it's making: by the stick, and by how fast it's really
## changing direction. Every copy works it out from what it already knows.
func _tilt_over(v: Vector3, standing: bool, delta: float) -> void:
	var way := Vector3(v.x, 0.0, v.z)
	var speed := way.length()
	var turn := 0.0
	if speed > 1.0 and _last_way.length() > 1.0:
		turn = -_last_way.signed_angle_to(way, Vector3.UP) / maxf(delta, 0.001)
	_last_way = way
	# a knock or being put somewhere else isn't a turn
	_turning = lerpf(_turning, clampf(turn, -6.0, 6.0), clampf(delta * 18.0, 0.0, 1.0))
	var want := 0.0
	var able: bool = body.stunned <= 0.0 and not body.tumbling and absf(body.flip_angle) < 0.05 and not body.locked \
			and not _is_zapped() and not _on_shark()
	if able and standing:
		want = lean_foot * clampf(_turning / 3.0, -1.0, 1.0) * clampf(speed / 3.0, 0.0, 1.0)
	elif able:
		# another copy's steering is already worked out from how it turns
		var real: float = body.steer if body.remote else _turning / maxf(body.turn_rate, 0.1)
		var share := clampf(lean_by_steer * body.steer + lean_by_turn * clampf(real, -1.0, 1.0), -1.0, 1.0)
		want = lean_most * share * lerpf(lean_slow, 1.0, smoothstep(4.0, maxf(4.1, lean_full_speed), speed)) * (lean_tuck if anim.clip == "tuck" else 1.0)
	# as quick as it can be without going past and swinging back
	var quick := 3.9 / maxf(0.02, lean_in_time if absf(want) > absf(_tilt) else lean_out_time)
	var off := _tilt - want
	var step := (_tilt_rate + quick * off) * delta
	var fade := exp(-quick * delta)
	_tilt_rate = (_tilt_rate - quick * step) * fade
	_tilt = want + (off + step) * fade
	# the clips only lean while it's sliding on its belly
	var shown := clip_lean * _turn if anim.leans and anim.clip == "slide" else 0.0
	_clip_tilt = shown if anim.clip == "slide" and absf(shown - _clip_tilt) < 1.0 else move_toward(_clip_tilt, shown, delta * clip_lean / maxf(clip_blend, 0.01))
	var base: bool = standing or body.on_butt
	_on_base = move_toward(_on_base, 1.0 if base else 0.0, delta * 5.0)


## Being stung is all over at once if it turns to ice, is put back on the track or finishes.
func _is_zapped() -> bool:
	return body.zapped_ago >= 0.0 and body.zapped_ago < body.zap_time and body.ice_left <= 0.0 and not body.finished


## Its X-ray flashes twice. If it has just been flashing for another reason, it's one steady
## X-ray, or none, so there are never more than 3 flashes in any second.
func _move_zap() -> void:
	if not _is_zapped():
		zap.stop()
		_zap_begun = false
	elif not _zap_begun and body.zapped_ago < ZapLook.TIME:
		_zap_begun = true
		_flash_wait = ZapLook.TIME - body.zapped_ago
		# (one steady X-ray is one flash: with two in the last second it's still no more than 3)
		if _peaks.size() < 3:
			zap.start(body.zap_time, not _peaks.is_empty())
			# the last of them is over this long from now
			_since_peak = minf(0.0, body.zapped_ago - ZapLook.FLASHES[-1].y)
			_peaks.append(0.0)


func _zap_lift() -> float:
	return ZapLook.lift(body.zapped_ago, body.zap_time, KINDS[kind_of(model)]["cloth"]) * body.size if _is_zapped() else 0.0


func _on_shark() -> bool:
	return shark != null and shark.wants_ride()


## It comes when the racer starts riding, and leaves by itself when that ends for any reason.
func _ride_shark(v: Vector3) -> void:
	if shark != null and (not is_instance_valid(shark) or not shark.busy() or shark.rider != self):
		shark = null
	if body.riding and shark == null and not sharks.is_empty():
		shark = SharkRide.free_one(sharks)
		if shark != null:
			shark.start(self, Transform3D(Basis(Quaternion(Vector3.UP, _up)), body.global_position - _up * GROUND))
	elif not body.riding and shark != null:
		shark.stop("toss")
	if shark == null:
		return
	var forward := v.normalized() if v.length() > 1.0 else _face_dir
	var up := _up
	if body.track_up.is_equal_approx(Vector3.UP) and not body.grounded:
		up = (Vector3.UP - forward * forward.y).normalized()
	shark.place(body.global_position, forward, up, v.length(), body.steer, body.size)
	pivot.global_transform = shark.pose(pivot.global_transform)


## Cut short: it's being put somewhere else.
func end_shark() -> void:
	if shark != null and is_instance_valid(shark) and shark.rider == self:
		shark.stop("dive")


func _play(standing: bool, speed: float, delta: float) -> void:
	var was: String = anim.clip
	var clip := "slide"
	var rate := 1.0
	var blend := clip_blend
	if _on_shark():
		clip = "ride"
	elif _is_zapped():
		clip = "zapped"
		rate = anim.length(clip) / body.zap_time
		blend = 0.1
	elif body.tumbling:
		clip = "tumble"
		rate = anim.length(clip) / body.tumble_time if anim.source(clip) != "tumble" else 1.0
	elif body.stunned > 0.0:
		var upright: bool = body.on_foot or body.locked
		clip = "spin_out_stand" if upright else "spin_out"
		rate = anim.length(clip) / (body.start_spin_time if upright else body.stun_time)
	elif not body.grounded and absf(body.flip_angle) > 0.05:
		clip = "trick_%d" % (body.trick + 1)
		# the clip keeps step with the flip: forward while held, and on (or back) to level
		rate = (body.flip_angle - _last_flip) / maxf(delta, 0.001) / TAU * anim.length(clip)
	elif body.cheer_left > 0.0 and standing:
		clip = "cheer_stand"
	elif standing:
		clip = "stand"
		var line := run_from + (-run_margin if was == "run" else run_margin)
		if body.locked and body.rev > 0.0:
			# on the spot, faster and faster
			clip = "run"
			rate = lerpf(1.0, max_playback, clampf(body.rev / body.start_late, 0.0, 1.0))
		elif not body.locked and speed > 0.2:
			clip = "run" if speed > line else "walk"
			rate = speed / (run_clip_speed if clip == "run" else walk_clip_speed)
			if not body.grounded:
				rate *= 0.4
			rate = clampf(rate, 0.1, max_playback)
	elif body.on_butt:
		clip = "butt_slide" if body.grounded else "butt_air"
	elif body.braking > 0.1 and body.grounded:
		clip = "brake"
	else:
		var dive_line := dive_pose_speed + (-dive_pose_margin if was == "tuck" else dive_pose_margin)
		clip = "tuck" if speed > dive_line else "slide"
	if clip == "brake" or was == "brake":
		blend = brake_blend
	if body.grounded and ((was.begins_with("butt") and clip in ["slide", "tuck", "brake"]) \
			or (was in ["slide", "tuck", "brake"] and clip == "butt_slide")):
		_hop = 1.0
		blend = hop_time * 0.8
	if was == "tumble" and standing:
		blend = 0.06
	_last_flip = body.flip_angle
	anim.play(clip, rate, blend)
	if clip == "zapped" and was != clip and body.zapped_ago > 0.1:
		anim.seek_zapped(body.zapped_ago * rate)


## The racer's dust. It all starts from the ground, its slope and the way it's going, never from
## the model, so it doesn't lean with it.
func _update_dust(v: Vector3, delta: float) -> void:
	if not is_instance_valid(Fx.shared):
		return
	var fx: Node3D = Fx.shared
	var mine: bool = body.controls != null
	var up: Vector3 = body.ground_normal.normalized() if body.grounded else Vector3.UP
	var flat := v.slide(up)
	var speed := flat.length()
	var ahead := (flat if speed > 0.5 else _face_dir.slide(up)).normalized()
	var back := -ahead
	var right := ahead.cross(up).normalized()
	var size: float = body.size
	var feet: Vector3 = body.get_global_transform_interpolated().origin - up * GROUND * size
	var surf_look := str(body.surface.get("look", "track_ice"))
	var kind: String = Fx.kind_of(surf_look)
	# Dynamic surface override: moving water conveyor belts & themed stage decks throw water/sand/wood/aurora!
	if body.course != null and body.course.has_method("get_node_or_null"):
		var feats: Node = body.course.get_node_or_null("Features")
		if feats != null and feats.has_method("water_belt_at"):
			var piece_i: int = int(body.track_piece) if "track_piece" in body else 0
			if not feats.water_belt_at(piece_i, body.track_s, body.track_lat).is_empty():
				kind = "water"
	if kind == "ice" and body.course != null and "data" in body.course and body.course.data != null:
		var cid := str(body.course.data.id)
		if cid == "beach":
			kind = "water" if surf_look == "wet_chute" else "sand"
		elif cid == "pirate_ship":
			kind = "wood"
		elif cid == "underwater":
			kind = "under"
		elif cid == "aurora_highway":
			kind = "light"
	var air := _air_for
	_air_for = 0.0 if body.grounded else _air_for + delta
	var boosting: bool = body.boosting > 0.0
	var boost_started := boosting and not _was_boosting
	_was_boosting = boosting
	if shark != null and is_instance_valid(shark):
		var points: Array[Dictionary] = shark.wake_points()
		if points.size() == 3 and float(points[2]["power"]) > 0.0:
			fx.spray(1000 + body.racer_id, "shark", points[2]["at"], points[2]["way"], v, points[2]["power"], mine, kind,
					(points[0]["at"] - points[1]["at"]) * 0.5, up, INF, Callable(), size)
		return
	if _hidden or _is_zapped() or body.riding:
		return
	if body.stunned > 0.0 and not body.tumbling:
		fx.dizzy(body.racer_id, feet + up * 1.45 * size, mine)
	if _was_sleeping:
		_sleep_puff -= delta
		if _sleep_puff <= 0.0:
			_sleep_puff = 1.9
			fx.puffs.puff(feet + up * 1.28 * size + ahead * 0.28 * size, up * 0.45 + ahead * 0.12, 0.14 * size,
					Color(0.92, 0.96, 1.0), up, Vector3.ZERO, mine, 0.0, 1.35, 0)
	if body.locked:
		if body.rev > 0.0:
			fx.spray(body.racer_id, "rev", feet + back * 0.3 * size, back + up * 0.5, Vector3.ZERO,
					clampf(body.rev / body.start_late, 0.1, 1.0), mine, kind, right * 0.15 * size, up)
		return
	if body.grounded and air > 0.25:
		fx.burst("land", feet, up, mine, kind, flat, clampf(0.6 + air * 0.4, 0.6, 1.3) * size, up)
	_tumble_puff = maxf(0.0, _tumble_puff - delta) if body.tumbling else 0.0
	if body.tumbling and body.grounded and _tumble_puff <= 0.0:
		_tumble_puff = 0.25
		fx.burst("bump", feet, up, mine, kind, flat, size, up)
	if body.grinding:
		fx.spray(body.racer_id, "boost", feet + back * 0.2 * size, back * 0.8 + up * 0.4, flat, 1.0, mine, "light", right * 0.18 * size, up)
		return
	var tricking: bool = not body.grounded and absf(body.flip_angle) > 0.05
	if tricking and not _was_tricking and body.remote:
		_pop_scale = 0.26
		_burst_trick_sparkles()
	_was_tricking = tricking
	if tricking:
		fx.spray(2000 + body.racer_id, "trick_sparkle", body.get_global_transform_interpolated().origin,
				up * 0.5 + back * 0.5, v, 1.0, mine, "light", right * 0.32 * size, up)
	if boosting:
		if boost_started:
			fx.burst("boost_on", feet + back * 0.6 * size, up, mine, kind, flat, size, up)
		if body.grounded:
			fx.spray(body.racer_id, "boost", feet + back * 0.6 * size, back + up * 0.3, flat, 1.0, mine, kind, right * 0.3 * size, up)
	if not body.grounded or speed < (1.0 if body.on_foot else spray_min_speed):
		return
	if body.on_foot:
		if body.dashing:
			fx.spray(body.racer_id, "rev", feet + back * 0.3 * size, back + up * 0.5, flat, 0.5, mine, kind, right * 0.15 * size, up)
		return
	if not boosting:
		var style := "slide" if body.on_butt else "tuck"
		var width := 0.16 if body.on_butt else 0.58
		fx.spray(body.racer_id, style, feet + back * 0.25 * size, back * 0.6 + up * 0.35, flat, speed / spray_full_speed, mine, kind,
				right * width * size, up)
	if body.braking > 0.1:
		fx.spray(body.racer_id, "brake", feet + back * 0.2 * size, back * 0.2 + up * 0.5, flat, body.braking, mine, kind,
				right * 0.7 * size, up)
	elif absf(body.steer) > 0.6 and speed > 8.0:
		# off the outside of the turn
		var out: Vector3 = right * -signf(body.steer)
		fx.spray(body.racer_id, "turn", feet + out * 0.6 * size + back * 0.45 * size, out + back * 0.35 + up * 0.5, flat,
				absf(body.steer), mine, kind, Vector3.ZERO, up)


## What the cloth needs, every physics step (see cloth.gd's feed). Distant rivals skip cloth
## simulation so 12-player races stay smooth on phones.
func _move_cloth(v: Vector3) -> void:
	if cloth == null:
		return
	if body.controls == null:
		var cam := body.get_viewport().get_camera_3d()
		if cam != null and body.global_position.distance_squared_to(cam.global_position) > 784.0:
			return
	_wind_in -= 1
	if _wind_in <= 0:
		_wind_in = 3
		_wind = CourseWind.at(wind, body.global_position, Time.get_ticks_msec() * 0.001)
	var gap := 0.0 if body.grounded else maxf(0.0, body.ground_clear)
	# on its butt or on foot the cape hangs to the ground: its floor is raised as it leans
	gap -= cape_rise * _on_base * absf(sin(deg_to_rad(_tilt - _clip_tilt))) * body.size
	if shark != null:
		cloth.feed(v, _wind, body.size, pivot.global_basis.y.normalized(), 0.0)
	else:
		var puff := ZapLook.puff(body.zapped_ago, _up) if _is_zapped() else Vector3.ZERO
		cloth.feed(v, _wind + puff, body.size, _up, gap + _zap_lift() + _raise + _tilt_lift + sin(_hop * PI) * hop_height)
	# (not the flicker near its end, or it would loosen and stiffen)
	cloth.set_ice(body.ice_left > 0.0)


## Keeps the flashes even and no faster than flash_rate, and ends on a solid one just as the
## protection ends, whatever is said meanwhile about how long is left.
##
## Ice near its end fades in and out the same way, at most ICE_RATE times a second. Neither
## starts within PEAKS_APART of the other's last one, so both together are never more than
## 3 in any second.
func _move_flash(delta: float) -> void:
	_since_peak += delta
	_flash_wait = maxf(0.0, _flash_wait - delta)
	for k in range(_peaks.size() - 1, -1, -1):
		_peaks[k] += delta
		if _peaks[k] > 1.2:
			_peaks.remove_at(k)
	if body.ice_left > 0.0:
		# a flash it was in the middle of finishes on the ice: cutting it off is another flash
		if _pulse(_flash_phase) > 0.0 and fposmod(_flash_phase, 1.0) > 0.0:
			var was := _flash_phase
			_flash_phase += flash_rate * delta
			_note_peak(was, _flash_phase)
			flash = flash_peak * _pulse(_flash_phase)
			return
		_flash_phase = 0.0
		_move_ice_flash(delta)
		return
	_ice_phase = 0.0
	var left: float = body.safe_left
	# (after a sting it starts from nothing, once the X-ray's time is up, so the two never
	# flash too fast together)
	if left <= 0.0 or _flash_wait > 0.0 or body.riding:
		_flash_phase = 0.0
		flash = 0.0
		return
	if _flash_phase == 0.0 and _since_peak < PEAKS_APART - 0.5 / maxf(flash_rate, 0.1):
		flash = 0.0
		return
	var whole := floorf(_flash_phase + left * flash_rate)
	var rate := flash_rate
	if whole > _flash_phase:
		rate = minf(flash_rate, (whole - _flash_phase) / left)
	var before := _flash_phase
	_flash_phase += rate * delta
	_note_peak(before, _flash_phase)
	flash = flash_peak * _pulse(_flash_phase) if left > flash_end else 0.0


func _move_ice_flash(delta: float) -> void:
	flash = 0.0
	if body.ice_left >= body.ice_warning:
		_ice_phase = 0.0
		return
	var count := maxf(1.0, floorf(body.ice_warning * ICE_RATE))
	var rate := minf(ICE_RATE, count / maxf(body.ice_warning, 0.1))
	if _ice_phase == 0.0 and _since_peak < PEAKS_APART - 0.5 / rate:
		return
	var before := _ice_phase
	# another copy only knows that it's ending, not when: it stays solid after the last one
	_ice_phase = minf(count, _ice_phase + rate * delta)
	_note_peak(before, _ice_phase)
	flash = flash_peak * _pulse(_ice_phase)


func _pulse(phase: float) -> float:
	return 1.0 if absf(fposmod(phase, 1.0) - 0.5) < flash_share * 0.5 else 0.0


func _note_peak(before: float, now: float) -> void:
	if floorf(now - 0.5) > floorf(before - 0.5):
		_since_peak = 0.0
		_peaks.append(0.0)


## Ice over everything, fading in and out near its end; or else the flash while it's protected; or
## else just its own colour and clothes, which stay on underneath.
func _wear() -> void:
	var want := ""
	if body.ice_left > 0.0:
		want = "ice" if flash <= 0.0 else "ice_flash"
	elif zap.playing():
		want = "zap"
	elif body.safe_left > 0.0 and not body.riding and flash > 0.0:
		want = "flash"
	var meshes := meshes_of(model)
	if want != _worn:
		_worn = want
		_wear_crown(want.begins_with("ice"))
		for mesh: MeshInstance3D in meshes:
			match want:
				"ice":
					mesh.material_override = ice_for(mesh, kind_of(model))
				"ice_flash":
					mesh.material_override = _flash_for(ice_for(mesh, kind_of(model)))
				"zap":
					mesh.material_override = zap.material_for(mesh)
				"flash":
					mesh.material_override = flash_material(mesh)
				_:
					mesh.material_override = null
	if want == "flash" or want == "ice_flash":
		for mesh: MeshInstance3D in meshes:
			if mesh.visible and mesh.material_override is ShaderMaterial:
				(mesh.material_override as ShaderMaterial).set_shader_parameter(&"flash", flash_peak)


## While it's ice, instead of whatever is on its head.
func _wear_crown(on: bool) -> void:
	if on == _crown.visible:
		return
	_crown.visible = on
	dress_model(model, body.skin)
	_bind_face_mat()
	if not on:
		return
	var skeleton := model.get_node("penguin_rig/Skeleton3D")
	for piece in Looks.HEADS:
		if piece != "":
			skeleton.get_node(piece).visible = false
	for crest in CRESTS:
		if skeleton.has_node(NodePath(crest)):
			skeleton.get_node(NodePath(crest)).visible = crest == &"crest_tucked_hat"


## A soft round puff for the snow spray: a billboard with a radial fade.
static func _soft_quad() -> QuadMesh:
	if _puff_quad == null:
		var fade := Gradient.new()
		fade.set_color(0, Color(1, 1, 1, 0.9))
		fade.set_color(1, Color(1, 1, 1, 0.0))
		var texture := GradientTexture2D.new()
		texture.gradient = fade
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(1.0, 0.5)
		texture.width = 48
		texture.height = 48
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		material.albedo_texture = texture
		material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		material.billboard_keep_scale = true
		_puff_quad = QuadMesh.new()
		_puff_quad.size = Vector2(1.6, 1.6)
		_puff_quad.material = material
	return _puff_quad


## The clothes, a name over its head, a flame for the boost.
func _dress() -> void:
	prepare(model)
	dress_model(model, body.skin)
	_bind_face_mat()

	_label = Label3D.new()
	_label.text = body.display_name
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0014
	_label.font_size = 30
	_label.outline_size = 9
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.position = Vector3(0, 1.5, 0)
	_label.visible = body.controls == null
	body.add_child(_label)

	_flame = CPUParticles3D.new()
	_flame.emitting = false
	_flame.amount = 40
	_flame.lifetime = 0.35
	_flame.local_coords = false
	_flame.mesh = _soft_quad()
	_flame.spread = 12.0
	_flame.initial_velocity_min = 2.0
	_flame.initial_velocity_max = 5.0
	_flame.gravity = Vector3.ZERO
	_flame.scale_amount_min = 0.25
	_flame.scale_amount_max = 0.5
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.95, 0.5))
	ramp.set_color(1, Color(1.0, 0.3, 0.05, 0.0))
	_flame.color_ramp = ramp
	_flame.position = Vector3(0, -0.4, 0)
	body.add_child(_flame)


