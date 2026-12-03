extends RefCounted
## Builds the course on a worker thread, so the editor keeps drawing while it works: runs the
## game's converter and the track's shapes (Track.prepare), and hands them back for the main
## thread to put in the scene. One job at a time.
##   "live": only the pieces whose converted data changed since what's on screen, and their
##            neighbours (their joins are worked out together); drawn meshes only.
##   "full": the whole track (and the lap's timings first, when asked).

const Plan := preload("res://level_editor/plan.gd")
const Convert := preload("res://level_editor/convert.gd")
const Track := preload("res://scripts/track/track.gd")
const TrackData := preload("res://scripts/track/track_data.gd")
const TrackMap := preload("res://scripts/track/track_map.gd")
const TrackMesh := preload("res://scripts/track/track_mesh.gd")

var _thread: Thread
## What's on screen: piece id -> a hash of its converted data, and the ids in order.
var _sigs := {}
var _ids: Array = []
## Piece id -> its column counts (Vector2i), as on screen.
var _counts := {}


class Made extends RefCounted:
	var mesh: TrackMesh


func busy() -> bool:
	return _thread != null


## job: {plan (a copy the thread may change), kind "live" or "full", progress (bool)}.
func start(job: Dictionary) -> void:
	_thread = Thread.new()
	_thread.start(_run.bind(job))


## The finished job's result, or {} while it's still going (or none was started).
func poll() -> Dictionary:
	if _thread == null or _thread.is_alive():
		return {}
	return wait()


## Waits for the job, and returns its result ({} if there was none).
func wait() -> Dictionary:
	if _thread == null:
		return {}
	var got: Dictionary = _thread.wait_to_finish()
	_thread = null
	return got


## The main thread built `entry` (a converted course) itself, as `track`: that's what's on
## screen now.
func seen(entry: Dictionary, track: Node) -> void:
	_sigs = _signatures(entry)
	_ids = _order(entry)
	_counts = {} if track == null else _counts_of({"data": track.data, "mesh": track._mesh})


static func _counts_of(prepared: Dictionary) -> Dictionary:
	var out := {}
	if prepared.is_empty():
		return out
	for p in prepared["data"].pieces:
		out[p.id] = prepared["mesh"]._counts[p.index]
	return out


func _run(job: Dictionary) -> Dictionary:
	var c: Dictionary = job["plan"]
	var out := {"kind": job["kind"], "seconds": {}, "started": job.get("started", 0)}
	if job.get("progress", false):
		var first := Convert.preview(c)
		if first["ok"]:
			out["seconds"] = Convert.seconds(first["data"])
			Plan.set_progress(c, out["seconds"])
	var t0 := Time.get_ticks_msec()
	var got := Convert.preview(c)
	out["preview"] = got
	out["times"] = "convert %d" % (Time.get_ticks_msec() - t0)
	if not got["ok"]:
		return out
	TrackData._files[got["path"]] = [got["data"]]
	var sigs := _signatures(got["data"])
	var ids := _order(got["data"])
	var id := str(c["id"])
	if job["kind"] == "live" and ids == _ids:
		var loaded := TrackData.load_course(id, got["path"])
		if loaded == null:
			return out
		# column counts are matched across joins: a neighbour is made again only if its count moved
		var counter := TrackMesh.new()
		counter.map = TrackMap.new(loaded)
		counter.data = loaded
		counter._count_columns()
		var counts := {}
		for p in loaded.pieces:
			counts[p.id] = counter._counts[p.index]
		var only: Array = []
		for p in loaded.pieces:
			if sigs.get(p.id) != _sigs.get(p.id):
				only.append(p.index)
		var near := only.duplicate()
		for p in loaded.pieces:
			var linked: Array = []
			for k: int in p.next:
				linked.append([p.index, k])
			for pair: Array in linked:
				for side in 2:
					var a: int = pair[side]
					var b: int = pair[1 - side]
					var bid: String = loaded.pieces[b].id
					if only.has(a) and not near.has(b) and counts[bid] != _counts.get(bid):
						near.append(b)
		for p in loaded.pieces:
			for share in p.shares:
				for pair: Array in [[share.apron.a, share.apron.b], [share.apron.b, share.apron.a]]:
					if only.has(pair[0]) and not near.has(pair[1]):
						near.append(pair[1])
		out["only"] = near
		var t1 := Time.get_ticks_msec()
		# each piece on its own pool thread, with its own copy of the data (a map isn't shareable)
		var made: Array = []
		for k: int in near:
			made.append(Made.new())
		var task := WorkerThreadPool.add_group_task(func(i: int) -> void:
			var own := TrackData.load_course(id, got["path"])
			var shaped := TrackMesh.new()
			shaped.shape(TrackMap.new(own), [near[i]])
			(made[i] as Made).mesh = shaped, near.size())
		WorkerThreadPool.wait_for_group_task_completion(task)
		out["meshes"] = made.map(func(m: Made) -> TrackMesh: return m.mesh)
		out["times"] += " shape %d of %d pieces" % [Time.get_ticks_msec() - t1, near.size()]
		_counts = counts
	else:
		out["kind"] = "full"
		out["prepared"] = Track.prepare(id, got["path"])
		_counts = _counts_of(out["prepared"])
	_sigs = sigs
	_ids = ids
	return out


static func _signatures(entry: Dictionary) -> Dictionary:
	var out := {}
	for p: Dictionary in entry.get("pieces", []):
		var keep := p.duplicate()
		# timings and the minimap change all round the lap; the shape is the rest
		for k: String in ["seconds", "clock", "mini"]:
			keep.erase(k)
		out[str(p["id"])] = hash(JSON.stringify(keep, "", false))
	return out


static func _order(entry: Dictionary) -> Array:
	return (entry.get("pieces", []) as Array).map(func(p: Dictionary) -> String: return str(p["id"]))
