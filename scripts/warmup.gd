extends Node
## Draws every item, a bubble at rest, wobbling, as a set spot and popping, a pufferfish's
## burst and ring, and dressed penguins as ice and flashing, once each, behind a plain cover as the
## game opens. All of it close to the middle: what an upright phone can't see is never
## drawn, so it would be no use. A browser compiles a program
## the first time it draws with it, and that must not happen in a race. Then it removes
## itself.

const Items := preload("res://scripts/items.gd")
const BubbleScene := preload("res://scenes/item_bubble.tscn")
const RaceItems := preload("res://scripts/race_items.gd")
const Look := preload("res://scripts/penguin_look.gd")
const ZapLook := preload("res://scripts/zap_look.gd")
const SharkRide := preload("res://scripts/shark_ride.gd")
const JellyLook := preload("res://scripts/jelly_look.gd")
const Fx := preload("res://scripts/fx.gd")

const COVER := Color(0.05, 0.16, 0.24)
## Frames before the pop, and in all. The droplets need about half a second after it.
const POP_AT := 12
const FRAMES := 52

var _cover: CanvasLayer
var _stage: Node3D
var _bubbles: Array = []
var _shark: Node3D
var _jelly: MeshInstance3D
var _fx: Node3D
var _frame := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cover = CanvasLayer.new()
	_cover.layer = 100
	var sheet := ColorRect.new()
	sheet.color = COVER
	sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.add_child(sheet)
	add_child(_cover)


func _process(_delta: float) -> void:
	_frame += 1
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if _stage == null:
		_set_out()
	# held in front of the camera, wherever it is
	_stage.global_transform = cam.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -6.0))
	_shark.warm(_stage.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -1.0)))
	JellyLook.put(_jelly, _stage.global_transform * Vector3(0.3, 0.2, 0.5), Basis.IDENTITY, 0.3)
	if _frame % 8 == 1:
		_fx.warm(_stage.global_position)
	if _frame == POP_AT:
		_bubbles[1].jiggle(1.0)
		_bubbles[2].pop(Vector3.BACK)
		for id: String in [Items.SPIKE, Items.DROP]:
			_stage.add_child(RaceItems.spray(id, 10, 0.5, Vector3(0.0, 0.6, 0.0)))
	elif _frame >= FRAMES:
		queue_free()


func _set_out() -> void:
	_stage = Node3D.new()
	add_child(_stage)
	_fx = Fx.new()
	add_child(_fx)
	_fx.setup(Items.mesh(Items.SPIKE), 1.0)
	for k in 4:
		var bubble: Node3D = BubbleScene.instantiate()
		bubble.set("set_spot", k == 3)
		bubble.position = Vector3((k - 1.5) * 0.8, 0.8, 0.0)
		_stage.add_child(bubble)
		_bubbles.append(bubble)
	var meshes: Array = Items.IDS.duplicate()
	meshes.append_array([Items.PUFFED, Items.INK])
	for k in meshes.size():
		if Items.mesh(meshes[k]) != null:
			_show(Items.mesh(meshes[k]), k, null)
	var shark := SharkRide.item()
	shark.position = Vector3(0.0, 0.3, 0.5)
	_stage.add_child(shark)
	_shark = SharkRide.make_all(_stage, 1)[0]
	_jelly = JellyLook.make_node(_stage)
	JellyLook.send_state(_jelly, 0.3, 1.0, 0.0, 1.0)
	_jelly.visible = true
	var stung := _penguin(0, 0.6)
	ZapLook.warm(stung.get_node("penguin_rig/Skeleton3D/skeleton"), Look.meshes_of(stung))
	var penguin := _penguin(0, -0.6)
	for mesh in Look.meshes_of(penguin):
		mesh.material_override = Items.ice(mesh.name == &"penguin")
	for colour in Look.Looks.COLOURS.size():
		for mesh in Look.meshes_of(_penguin(colour, 0.25 * colour - 0.2)):
			mesh.material_override = Look.flash_material(mesh)
			mesh.set_instance_shader_parameter(&"flash", 0.3)
	var ring := TorusMesh.new()
	_show(ring, 10, RaceItems._ring_material(Color(1.0, 0.76, 0.8)))


## A penguin in every piece of clothing at once.
func _penguin(colour: int, x: float) -> Node3D:
	var model: Node3D = preload("res://models/penguin/penguin.glb").instantiate()
	model.position = Vector3(x, -0.9, -1.0)
	_stage.add_child(model)
	Look.dress_model(model, Look.Looks.make(colour, 0, 0))
	for mesh in Look.meshes_of(model):
		mesh.visible = true
	return model


func _show(mesh: Mesh, k: int, material: Material) -> void:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.scale = Vector3.ONE * 0.4
	node.position = Vector3((k - 5.0) * 0.24, -0.2 - 0.3 * (k % 2), 0.0)
	_stage.add_child(node)
