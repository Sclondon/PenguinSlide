extends SceneTree
## Builds every course and checks its plan: no stretch of track may pass within 70 m of
## another when seen from above (the mountain under the higher one would bury the lower).
##
##     godot --headless --path . -s res://tests/course_check.gd

const Courses := preload("res://scripts/courses.gd")
const Course := preload("res://scripts/course.gd")


func _initialize() -> void:
	var bad := 0
	for id: String in Courses.ORDER:
		var course: Node3D = Course.new()
		root.add_child(course)
		var began := Time.get_ticks_msec()
		course.build(id, Courses.get_course(id))
		var took := Time.get_ticks_msec() - began
		var closest := INF
		var where := ""
		for i in range(0, course.count, 3):
			var a := Vector2(course.centers[i].x, course.centers[i].z)
			for j in range(i + 75, course.count, 3):
				var d := a.distance_to(Vector2(course.centers[j].x, course.centers[j].z))
				if d < closest:
					closest = d
					where = "%d m and %d m" % [i * 2 - 26, j * 2 - 26]
		var ok := closest > 70.0
		if not ok:
			bad += 1
		print("%s  %s: %d m, drop %d m, %d fish, %d snowballs, %d pads, %d snowmen, %d ramps, built in %d ms; closest pass %d m (%s)" % [
			"PASS" if ok else "FAIL", id, int(course.race_length), int(course.centers[0].y - course.centers[course.count - 1].y),
			course.fish.size(), course.snowballs.size(), course.pads.size(), course.snowmen.size(), course.ramps.size(), took, int(closest), where])
		course.free()
	print("COURSES: ", "ALL PASS" if bad == 0 else "%d FAILED" % bad)
	quit(bad)
