extends SkeletonModifier3D
## Folds the flipper on the inside of a turn up, so a penguin leaning over doesn't push it
## into the ground. It must come before the cloth under the skeleton, so the cloth sees it.

const FLIPPERS: Array[String] = ["flipper_l", "flipper_r"]

## How far to fold it (radians): + for the right-hand one.
var fold := 0.0

var _bones: Array[int] = []


func _ready() -> void:
	for id in FLIPPERS:
		_bones.append(get_skeleton().find_bone(id))


func _process_modification_with_delta(_delta: float) -> void:
	if absf(fold) < 0.01:
		return
	var skeleton := get_skeleton()
	for bone in _bones:
		if bone < 0:
			continue
		var pose := skeleton.get_bone_global_pose(bone)
		# in every clip the model faces along its own -Z
		if signf(pose.origin.x) == signf(fold):
			skeleton.set_bone_global_pose(bone, Transform3D(pose.basis.rotated(Vector3.FORWARD, -fold), pose.origin))
