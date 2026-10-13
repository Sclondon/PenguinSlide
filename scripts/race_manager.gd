extends Node3D
## Runs a race over a route of RaceArea volumes.
##
## It knows nothing about who is racing: anything in the group "racer" is tracked, ranked and
## timed the same way. That is deliberate — the player, the AI, and later a network peer are
## all just racers, so adding rivals never means touching this file.
##
## Route discovery is automatic. Every RaceArea in the scene registers itself in the
## "race_area" group; this picks up the start, sorts the checkpoints by their `index`, and
## finds the goal. Add or remove a checkpoint in the editor and the route updates itself.

## Checkpoints must be passed in order, and the goal only counts once all of them are done.
## Off makes the goal finish the run regardless — handy for a plain sprint.
@export var require_all_checkpoints: bool = true
## Re-entering the start volume restarts that racer's run.
@export var restart_on_start_area: bool = true

signal race_started(racer: Node3D)
signal checkpoint_passed(racer: Node3D, index: int, split: float)
signal race_finished(racer: Node3D, time: float, place: int)

var _start: Area3D = null
var _goal: Area3D = null
var _checkpoints: Array[Area3D] = []
## racer -> run state. Keyed by the node itself, so a freed racer simply drops out.
var _runs: Dictionary = {}
## racer -> best time in seconds. Survives restarts within the session.
var _best: Dictionary = {}

func _ready() -> void:
	add_to_group(&"race_manager")
	# Deferred so every RaceArea has run its own _ready() and joined the group first.
	_collect_route.call_deferred()

func _collect_route() -> void:
	_start = null
	_goal = null
	_checkpoints.clear()
	for node in get_tree().get_nodes_in_group(&"race_area"):
		var area := node as Area3D
		if area == null:
			continue
		if not area.racer_passed.is_connected(_on_racer_passed):
			area.racer_passed.connect(_on_racer_passed)
		match area.get(&"kind"):
			0:  # START
				_start = area
			2:  # GOAL
				_goal = area
			_:
				_checkpoints.append(area)
	# Sort by the authored index, not by scene order, so reordering nodes can't break a route.
	_checkpoints.sort_custom(func(a: Area3D, b: Area3D) -> bool:
		return int(a.get(&"index")) < int(b.get(&"index")))

func _process(delta: float) -> void:
	for racer in _runs.keys():
		if not is_instance_valid(racer):
			_runs.erase(racer)
			continue
		var run: Dictionary = _runs[racer]
		if run["started"] and not run["finished"]:
			run["time"] = float(run["time"]) + delta

# --- Route events --------------------------------------------------------------

func _on_racer_passed(racer: Node3D, area: Area3D) -> void:
	if racer == null or not is_instance_valid(racer):
		return
	match area.get(&"kind"):
		0:
			_on_start(racer)
		2:
			_on_goal(racer)
		_:
			_on_checkpoint(racer, int(area.get(&"index")))

func _on_start(racer: Node3D) -> void:
	var run: Dictionary = _runs.get(racer, {})
	# Ignore re-entry mid-run unless restarting is allowed, so clipping the start pad on the
	# way past doesn't silently reset a good run.
	if not run.is_empty() and bool(run.get("started", false)) and not restart_on_start_area:
		return
	_runs[racer] = _new_run()
	race_started.emit(racer)

func _on_checkpoint(racer: Node3D, index: int) -> void:
	var run: Dictionary = _runs.get(racer, {})
	if run.is_empty() or not run["started"] or run["finished"]:
		return
	var expected: int = int(run["next_cp"])
	if expected >= _checkpoints.size():
		return
	# Out-of-order checkpoints are ignored rather than penalised — that way a racer bouncing
	# back through one they already took doesn't corrupt their progress.
	if int(_checkpoints[expected].get(&"index")) != index:
		return
	run["next_cp"] = expected + 1
	var split: float = float(run["time"])
	(run["splits"] as Array).append(split)
	checkpoint_passed.emit(racer, index, split)

func _on_goal(racer: Node3D) -> void:
	var run: Dictionary = _runs.get(racer, {})
	if run.is_empty() or not run["started"] or run["finished"]:
		return
	if require_all_checkpoints and int(run["next_cp"]) < _checkpoints.size():
		return
	run["finished"] = true
	var t: float = float(run["time"])
	run["finish_time"] = t
	if not _best.has(racer) or t < float(_best[racer]):
		_best[racer] = t
	race_finished.emit(racer, t, get_place(racer))

func _new_run() -> Dictionary:
	return {"started": true, "time": 0.0, "next_cp": 0, "finished": false,
			"finish_time": 0.0, "splits": []}

# --- Standings -----------------------------------------------------------------

## How far along the route a racer is. Higher is further. Checkpoints dominate, with distance
## to the next target breaking ties, so two racers between the same pair of gates are ordered
## by who is closer to the next one.
func _progress_of(racer: Node3D) -> float:
	var run: Dictionary = _runs.get(racer, {})
	if run.is_empty():
		return -INF
	var passed: int = int(run.get("next_cp", 0))
	var target: Area3D = _goal
	if passed < _checkpoints.size():
		target = _checkpoints[passed]
	var dist: float = 0.0
	if target != null:
		dist = racer.global_position.distance_to(target.global_position)
	return float(passed) * 1.0e6 - dist

## Every tracked racer, best-placed first. Finishers always outrank runners, and are ordered
## by finish time between themselves.
func get_standings() -> Array:
	var racers: Array = []
	for racer in _runs.keys():
		if is_instance_valid(racer):
			racers.append(racer)
	racers.sort_custom(_compare_racers)
	return racers

func _compare_racers(a: Node3D, b: Node3D) -> bool:
	var ra: Dictionary = _runs[a]
	var rb: Dictionary = _runs[b]
	var fa: bool = bool(ra.get("finished", false))
	var fb: bool = bool(rb.get("finished", false))
	if fa != fb:
		return fa
	if fa and fb:
		return float(ra["finish_time"]) < float(rb["finish_time"])
	return _progress_of(a) > _progress_of(b)

func get_place(racer: Node3D) -> int:
	var standings: Array = get_standings()
	var i: int = standings.find(racer)
	return i + 1 if i >= 0 else 0

## Everything the HUD needs about one racer, in one call.
func get_status(racer: Node3D) -> Dictionary:
	var run: Dictionary = _runs.get(racer, {})
	return {
		"racing": not run.is_empty() and bool(run.get("started", false)),
		"finished": bool(run.get("finished", false)),
		"time": float(run.get("time", 0.0)),
		"checkpoint": int(run.get("next_cp", 0)),
		"checkpoint_total": _checkpoints.size(),
		"place": get_place(racer),
		"racers": _runs.size(),
		"best": float(_best.get(racer, 0.0)),
		"has_route": _start != null and _goal != null,
	}

## Wipe every run and put the AI brains back to the top of their line.
func restart_all() -> void:
	_runs.clear()
	for node in get_tree().get_nodes_in_group(&"racer"):
		var brain: Variant = node.get(&"brain")
		if brain != null and (brain as Node).has_method(&"reset"):
			(brain as Node).call(&"reset")
