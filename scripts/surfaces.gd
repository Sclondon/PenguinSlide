extends RefCounted
## What each kind of ground is like. What a penguin may do there comes only from these
## settings, never from what the ground is called or looks like. A course can change them,
## or add its own, with a "surfaces" table (see courses.gd).
##
##   walk        can be stood on (where it is gentle enough)
##   friction    on the belly (a coefficient)
##   brake       extra friction on the belly with the brake full on
##   foot_grip   how quickly feet can start, stop and turn (1 is firm ground)
##   look        which material from mats.gd draws it

const TABLE := {
	"slide": {"walk": false, "friction": 0.035, "brake": 0.25, "foot_grip": 0.5, "look": "track_ice"},
	"flat": {"walk": true, "friction": 0.35, "brake": 0.35, "foot_grip": 1.0, "look": "snow"},
	"edge": {"walk": false, "friction": 0.45, "brake": 0.35, "foot_grip": 1.0, "look": "lip"},
	"ground": {"walk": false, "friction": 0.45, "brake": 0.35, "foot_grip": 1.0, "look": "mountain"},
}


static func merged(changes: Dictionary) -> Dictionary:
	var out := TABLE.duplicate(true)
	for id: String in changes:
		var base: Dictionary = out.get(id, TABLE["slide"]).duplicate()
		base.merge(changes[id], true)
		out[id] = base
	return out
