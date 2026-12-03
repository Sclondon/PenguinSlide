extends RefCounted
## The courses, as tables. A course is a run of segments laid end to end down a mountain:
##   [length m, turn in degrees over that length (+ right, - left), downhill slope in degrees]
## A fourth entry of {"surface": "flat"} makes that stretch flat across, on that surface (see
## surfaces.gd). Put it where the course is straight: 8 m at each end open out of the trough.
## {"waves": {"count": 6, "height": 2.4, "grow": 0.05, "broad": 0.1}} makes it a row of
## rolling hills instead, on top of its slope: how many, how tall, how much longer each is
## than the one before, and 0 (a plain wave) to 0.4 (broader dips). waves.gd has the shape.
## Give it a slope of about 13, and about 1 s a hill at the speed racers arrive with: six
## in 135 m suits 20 m/s.
## Also, for any course:
##   "steps": [[metres from the start line, height]]          up (+) or down (-); keep steps
##            up under 0.7 m, so a jump on foot can always clear them
##   "gaps": [[metres from the start line, length, depth]]    a drop to jump over; keep it
##            under 0.7 m deep, so anyone who falls in can jump out
##   "surfaces": {...}   changes to surfaces.gd for this course
##   "set_bubbles": [[metres from the start line, lane as a share of the half width, item,
##            seconds until it comes back]]   bubbles that always hold the same item
##   "platform": {...}   changes to the start platform (PLATFORM in course.gd)
## scripts/course.gd turns one into a track, a mountain and everything on it.
##
## `half_width` is the trough's half width, `ramps` are jumps ([metres from the start line,
## height]), and fish, boost pads and snowmen are scattered by `seed` (the same on every
## machine, so an online race agrees on where they are).

const ORDER: Array[String] = ["bunny", "glacier", "summit"]

const COURSES := {
	"bunny": {
		"name": "Bunny Hill",
		"half_width": 9.0,
		"seed": 11,
		"segments": [
			[90, 0, 13], [120, 60, 10], [80, 0, 12], [140, -90, 9], [100, 0, 14],
			[120, 80, 9], [60, 0, 12], [140, -100, 9], [100, 0, 13], [100, 50, 9],
			[110, 0, 12], [130, 80, 10], [110, 0, 13], [130, -80, 9], [90, 0, 10],
		],
		"ramps": [[500, 1.6], [1350, 1.8]],
		"set_bubbles": [[160, -0.84, "crystal", 25]],
		"snowmen": 5,
	},
	"glacier": {
		"name": "Glacier Gulch",
		"half_width": 8.0,
		"seed": 23,
		"segments": [
			[100, 0, 15], [150, 180, 8], [120, 0, 14], [60, -40, 10], [60, 40, 10],
			[150, -180, 8], [130, 0, 16], [110, 70, 10],
			[40, 0, 12], [30, 0, 0, {"surface": "flat"}], [40, 0, 12], [160, -170, 8],
			[110, 0, 15], [80, 60, 10], [80, -60, 10], [100, 0, 12],
		],
		"ramps": [[330, 1.8], [745, 2.4], [1230, 2.0]],
		"steps": [[950, 0.5]],
		"set_bubbles": [[190, -0.82, "crystal", 25]],
		"snowmen": 9,
	},
	"summit": {
		"name": "Summit Plunge",
		"half_width": 7.0,
		"seed": 37,
		"segments": [
			[80, 0, 20], [70, -45, 12], [70, 45, 12], [90, 0, 24], [140, 170, 8],
			[110, 0, 22], [60, -40, 12], [60, 40, 12], [150, -170, 9], [120, 0, 26],
			[150, 180, 9], [100, 0, 20], [130, -160, 8], [90, 0, 22], [120, 150, 10],
			[110, 0, 24], [120, -90, 10], [100, 0, 14],
		],
		"set_bubbles": [[385, -0.8, "crystal", 25]],
		"ramps": [[280, 2.2], [900, 2.8], [1160, 2.2], [1610, 2.6]],
		"snowmen": 12,
	},
}


const TrackData := preload("res://scripts/track/track_data.gd")
## The new looping tracks, after the old courses. (Turned off, they're gone from every list.)
const NEW_TRACKS := true
const LAST := "aurora_highway"
const GRAND_PRIX := "grand_prix"

static var _new := {}
static var _read := false


## {id: name} of the new tracks, in order.
static func new_tracks() -> Dictionary:
	if not _read:
		_read = true
		if NEW_TRACKS:
			for c: Dictionary in TrackData.list():
				if c["ready"] and c["playable"]:
					_new[str(c["id"])] = str(c["name"])
	return _new


static func is_new(id: String) -> bool:
	return new_tracks().has(id)


static func has(id: String) -> bool:
	return COURSES.has(id) or is_new(id)


## A course's table. A new track has only its name here: its data is its own.
static func get_course(id: String) -> Dictionary:
	if id == GRAND_PRIX:
		return {"name": "Grand Prix"}
	if is_new(id):
		return {"name": new_tracks()[id]}
	return COURSES[id] if COURSES.has(id) else COURSES["bunny"]


static func next_id(id: String, step := 1) -> String:
	var ids: Array = ORDER + new_tracks().keys()
	return ids[posmod(ids.find(id) + step, ids.size())]


static func next_lobby_id(id: String, step := 1) -> String:
	var ids: Array = ORDER + new_tracks().keys()
	if not new_tracks().is_empty():
		ids.append(GRAND_PRIX)
	var at := ids.find(id)
	if at < 0:
		at = 0
	return ids[posmod(at + step, ids.size())]


## A Grand Prix: `count` different new tracks, and Aurora Highway last if it's one of them.
static func pick_tracks(count: int) -> Array:
	var ids: Array = new_tracks().keys()
	ids.shuffle()
	ids = ids.slice(0, count)
	if ids.has(LAST):
		ids.erase(LAST)
		ids.append(LAST)
	return ids
