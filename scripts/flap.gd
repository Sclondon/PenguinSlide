extends SkeletonModifier3D
## Flaps the flippers up and down and sweeps them back, as turns from whatever pose the clip
## is in, so it suits every kind of penguin. It must come before lean_fold.gd, whose fold
## keeps the inside flipper out of the ground, and before the cloth.

const FLIPPERS: Array[String] = ["flipper_l", "flipper_r"]

## Up, and back towards the feet: the same for both flippers (radians).
var flap := 0.0
var sweep := 0.0

var _bones: Array[int] = []


func _ready() -> void:
	for id in FLIPPERS:
		_bones.append(get_skeleton().find_bone(id))


func _process_modification_with_delta(_delta: float) -> void:
	if absf(flap) < 0.001 and absf(sweep) < 0.001:
		return
	var skeleton := get_skeleton()
	for bone in _bones:
		if bone < 0:
			continue
		var pose := skeleton.get_bone_global_pose(bone)
		# in every clip the model faces along its own -Z
		var side := signf(pose.origin.x)
		var turned := pose.basis.rotated(Vector3.FORWARD, -side * flap).rotated(Vector3.UP, -side * sweep)
		skeleton.set_bone_global_pose(bone, Transform3D(turned, pose.origin))
