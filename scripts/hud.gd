extends CanvasLayer
## On-screen readout: movement state, speed, slope grade and the surface underfoot, so the
## walk/slide/jump/dive behavior is measurable while tuning the feel. Also shows fish pickups
## and, once a race is running, the clock / place / checkpoint progress.
##
## Everything here is read-only polling — the HUD never drives anything, so nothing else has
## to know it exists.

@onready var label: Label = $Label

var _penguin: Node = null
var _race: Node = null
var _total_fish: int = -1

func _ready() -> void:
	_penguin = _find_local_penguin()

func _process(_delta: float) -> void:
	# Counted on the first frame rather than in _ready(), so every collectible has
	# already run its own _ready() and joined the group.
	if _total_fish < 0:
		_total_fish = get_tree().get_nodes_in_group("collectible").size()
	if _race == null or not is_instance_valid(_race):
		_race = get_tree().get_first_node_in_group("race_manager")

	# Re-resolve if our target went away OR stopped being ours — joining a session parks the
	# single-player penguin and hands control to a freshly spawned one.
	if _penguin == null or not is_instance_valid(_penguin) or not _still_ours(_penguin):
		_penguin = _find_local_penguin()
		if _penguin == null:
			return

	var state: String = _penguin.get_state_name()
	var surface: String = _penguin.get_surface_name()
	var speed: float = _penguin.get_speed()
	var grade: float = _penguin.current_grade_deg
	var got: int = _total_fish - get_tree().get_nodes_in_group("collectible").size()

	var text: String = "State: %s  (%s)\nSpeed: %5.1f\nGrade: %4.1f°\nFish:  %d / %d" \
			% [state, surface, speed, grade, got, _total_fish]
	text += _race_line()
	text += "\n\n[WASD / stick] move   [Space / A] jump\n[Ctrl / B] slide toggle   [Shift / X] dive\n[Mouse / right stick] look   [Esc] cursor   [R] reset"
	label.text = text

## The penguin this machine drives. In a session that is our spawned player, not the parked
## single-player one, so the readout follows whoever is actually holding the controller.
func _still_ours(p: Node) -> bool:
	var n := p as Node3D
	return n != null and n.visible and n.has_method(&"is_locally_controlled") and n.is_locally_controlled()

func _find_local_penguin() -> Node:
	for p in get_tree().get_nodes_in_group("penguin"):
		if _still_ours(p):
			return p
	return get_tree().get_first_node_in_group("penguin")

func _race_line() -> String:
	if _race == null or not _race.has_method(&"get_status"):
		return ""
	var s: Dictionary = _race.get_status(_penguin)
	if not bool(s.get("has_route", false)):
		return ""
	if not bool(s.get("racing", false)):
		return "\n\nRace:  cross the start pad to begin"
	var line: String = "\n\nTime:  %s   %s of %d" % [
		_format_time(float(s["time"])),
		_ordinal(int(s["place"])),
		int(s["racers"])]
	line += "\nCP:    %d / %d" % [int(s["checkpoint"]), int(s["checkpoint_total"])]
	if bool(s.get("finished", false)):
		line += "\nFINISHED"
	var best: float = float(s.get("best", 0.0))
	if best > 0.0:
		line += "\nBest:  %s" % _format_time(best)
	return line

func _format_time(t: float) -> String:
	var minutes: int = floori(t / 60.0)
	var seconds: float = t - float(minutes * 60)
	return "%d:%05.2f" % [minutes, seconds]

func _ordinal(n: int) -> String:
	if n <= 0:
		return "-"
	# 11/12/13 are the exceptions to the 1st/2nd/3rd pattern.
	var suffix: String = "th"
	if not (n % 100 >= 11 and n % 100 <= 13):
		match n % 10:
			1: suffix = "st"
			2: suffix = "nd"
			3: suffix = "rd"
	return "%d%s" % [n, suffix]
