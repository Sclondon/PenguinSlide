extends RefCounted
## Plays a penguin's clips through one AnimationTree: a Transition between the clips, each at
## its own speed, with the three sliding ones in a synced blend space so they can be mixed by
## how hard the penguin is turning. penguin_look.gd says which to play; a clip the model
## doesn't have is replaced by the first one in STAND_IN that it does.

const STAND_IN := {
	"stand": [], "walk": ["stand"], "run": ["walk", "stand"], "slide": [], "tuck": ["slide"], "brake": ["slide"],
	"butt_slide": ["slide"], "butt_air": ["butt_slide", "slide"], "tumble": ["spin_out", "slide"],
	"spin_out": ["slide"], "spin_out_stand": ["stand"], "cheer_stand": ["stand"], "cheer_slide": ["slide"],
	"zapped": ["trick_3", "slide"], "ride": ["slide"], "trick_1": ["flip"], "trick_2": ["flip"], "trick_3": ["flip"],
}
## These start from the beginning each time, and stop at the end.
const ONCE: Array[String] = ["tumble", "spin_out", "spin_out_stand", "cheer_stand", "cheer_slide", "trick_1", "trick_2", "trick_3", "zapped"]
const LEANS: Array[String] = ["slide_left", "slide", "slide_right"]

## What is playing, as asked for (not its stand-in), and how fast.
var clip := ""
var rate := 1.0
## The model's own lean clips are there, so nothing else needs to roll the body.
var leans := false
## The model's own tricks are there, so nothing else needs to turn it over.
var tricks := false

var _tree: AnimationTree
var _pick: AnimationNodeTransition
var _player: AnimationPlayer


func setup(model: Node3D) -> void:
	_player = model.get_node("AnimationPlayer")
	leans = LEANS.all(func(id: String) -> bool: return _player.has_animation(id))
	tricks = ["trick_1", "trick_2", "trick_3"].all(func(id: String) -> bool: return _player.has_animation(id))
	var graph := AnimationNodeBlendTree.new()
	_pick = AnimationNodeTransition.new()
	graph.add_node("pick", _pick)
	for id: String in STAND_IN:
		var index := _pick.get_input_count()
		_pick.add_input(id)
		_pick.set_input_reset(index, ONCE.has(id))
		graph.add_node("clip_" + id, _lean_space() if id == "slide" and leans else _clip_node(source(id)))
		graph.add_node("speed_" + id, AnimationNodeTimeScale.new())
		graph.connect_node("speed_" + id, 0, "clip_" + id)
		if id == "zapped":
			# (so a copy that hears of the sting late joins in at the right place)
			graph.add_node("seek_zapped", AnimationNodeTimeSeek.new())
			graph.connect_node("seek_zapped", 0, "speed_" + id)
			graph.connect_node("pick", index, "seek_zapped")
			continue
		graph.connect_node("pick", index, "speed_" + id)
	graph.connect_node("output", 0, "pick")
	_tree = AnimationTree.new()
	_tree.tree_root = graph
	model.add_child(_tree)
	_tree.anim_player = _tree.get_path_to(_player)
	_tree.active = true


## The clip really used for `id`.
func source(id: String) -> String:
	if _player.has_animation(id):
		return id
	for other: String in STAND_IN[id]:
		if _player.has_animation(other):
			return other
	return "stand"


func length(id: String) -> float:
	return _player.get_animation(source(id)).length


func play(id: String, speed := 1.0, blend := 0.15) -> void:
	if id != clip:
		_pick.xfade_time = blend
		_tree.set("parameters/pick/transition_request", id)
		clip = id
	rate = speed
	_tree.set("parameters/speed_%s/scale" % id, speed)


## Straight to this far into the zapped clip (seconds).
func seek_zapped(at: float) -> void:
	_tree.set("parameters/seek_zapped/seek_request", at)


## -1 hard left, 1 hard right. Only the sliding clips use it.
func lean(amount: float) -> void:
	if leans:
		_tree.set("parameters/clip_slide/blend_position", amount)


func _clip_node(id: String) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = id
	return node


func _lean_space() -> AnimationNodeBlendSpace1D:
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = -1.0
	space.max_space = 1.0
	space.sync = true
	for k in LEANS.size():
		space.add_blend_point(_clip_node(LEANS[k]), float(k - 1), -1, LEANS[k])
	return space
