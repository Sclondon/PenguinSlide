extends RefCounted
## A Grand Prix on your own: four different new tracks with the same racers, points after
## each, and the top three at the end. Nothing is saved.

const Courses := preload("res://scripts/courses.gd")

const RACES := 4
const POINTS: Array[int] = [15, 12, 10, 8, 7, 6, 5, 4, 3, 2, 1, 0]
## Plays a King of the Hill halftime break after race 2!
var koth_done := false

var courses: Array = []
## Everyone racing, as main.gd's grids are: the same in every race.
var grid: Array = []
## How many races are done.
var done := 0
## Racer id -> points so far.
var totals := {}
## The standings, best first: [{id, name, skin, points (this race), total, was}].
var rows: Array = []


func begin(field: Array) -> void:
	grid = field
	courses = Courses.pick_tracks(RACES)
	for entry: Dictionary in grid:
		totals[int(entry["id"])] = 0


func next_course() -> String:
	return str(courses[done])


func needs_koth() -> bool:
	return done == 2 and not koth_done


func over() -> bool:
	return done >= courses.size()


## Halftime King of the Hill minigame results: awards bonus GP points without advancing race count.
func add_koth(results: Array) -> void:
	koth_done = true
	var before := {}
	for k in rows.size():
		before[int(rows[k]["id"])] = k
	const KOTH_PTS: Array[int] = [8, 6, 5, 4, 3, 2, 1, 1, 0, 0, 0, 0]
	var now: Array = []
	for k in results.size():
		var id := int(results[k]["id"])
		var points := KOTH_PTS[k] if k < KOTH_PTS.size() else 0
		totals[id] = int(totals.get(id, 0)) + points
		now.append({"id": id, "name": results[k]["name"], "skin": results[k]["skin"], "points": points,
				"total": totals[id], "place": k, "was": int(before.get(id, k))})
	now.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["place"]) < int(b["place"]) if int(a["total"]) == int(b["total"]) else int(a["total"]) > int(b["total"]))
	rows = now


## A race's results, in order. A tie goes to the better place in this race, so in the end
## to the better place in the last one.
func add(results: Array) -> void:
	var before := {}
	for k in rows.size():
		before[int(rows[k]["id"])] = k
	done += 1
	var now: Array = []
	for k in results.size():
		var id := int(results[k]["id"])
		var points := POINTS[k] if k < POINTS.size() else 0
		totals[id] = int(totals.get(id, 0)) + points
		now.append({"id": id, "name": results[k]["name"], "skin": results[k]["skin"], "points": points,
				"total": totals[id], "place": k, "was": int(before.get(id, k))})
	now.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["place"]) < int(b["place"]) if int(a["total"]) == int(b["total"]) else int(a["total"]) > int(b["total"]))
	rows = now


## If a player leaves mid-Grand Prix, a bot keeps their seat for the rest of the cup.
func make_bot(seat: int) -> void:
	for entry: Dictionary in grid:
		if int(entry.get("seat", -1)) == seat and not bool(entry.get("bot", false)):
			entry["bot"] = true
			entry["seat"] = -1


## Plain JSON-safe snapshot sent by the host at the start of each online Grand Prix race.
func to_dict() -> Dictionary:
	var out_totals := {}
	for k in totals:
		out_totals[str(k)] = int(totals[k])
	return {"courses": courses.duplicate(), "done": done, "koth_done": koth_done, "totals": out_totals, "rows": rows.duplicate(true)}


static func from_dict(data: Dictionary, field: Array) -> RefCounted:
	var cup := new()
	cup.grid = field.duplicate(true)
	cup.courses = []
	for c in data.get("courses", []):
		cup.courses.append(str(c))
	cup.done = int(data.get("done", 0))
	cup.koth_done = bool(data.get("koth_done", false))
	cup.totals = {}
	var raw_totals: Variant = data.get("totals", {})
	if raw_totals is Dictionary:
		for k in raw_totals:
			cup.totals[int(k)] = int(raw_totals[k])
	for entry: Dictionary in cup.grid:
		var id := int(entry["id"])
		if not cup.totals.has(id):
			cup.totals[id] = 0
	cup.rows = []
	for row: Variant in data.get("rows", []):
		if row is Dictionary:
			cup.rows.append({
				"id": int(row.get("id", 0)),
				"name": str(row.get("name", "")),
				"skin": str(row.get("skin", "")),
				"points": int(row.get("points", 0)),
				"total": int(row.get("total", 0)),
				"place": int(row.get("place", 0)),
				"was": int(row.get("was", 0)),
			})
	return cup
