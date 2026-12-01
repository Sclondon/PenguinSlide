extends RefCounted
## A Grand Prix on your own: four different new tracks with the same racers, points after
## each, and the top three at the end. Nothing is saved.

const Courses := preload("res://scripts/courses.gd")

const RACES := 4
const POINTS: Array[int] = [10, 8, 6, 5, 4, 3, 2, 1]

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


func over() -> bool:
	return done >= courses.size()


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
