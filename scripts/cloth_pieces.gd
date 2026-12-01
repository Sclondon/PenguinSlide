extends RefCounted
## What cloth.gd moves on a penguin. The bones come from tools/build_penguin.py, which prints
## each chain's pins and tip ("CHAIN ...") when it runs: copy them here if its shapes change.
##
## TABLE is how each piece behaves, whatever kind of penguin wears it. KINDS has each kind's own
## measurements. Every other length comes from the model's own rest pose.
##
##   chains   side by side. bones from the top down; touch is, for each bone's far end, which of
##            the kind's shapes it can't go through
##   sheet    the chains are one cloth, tied across (across, slant: how firmly, 0 to 1)
##   gravity  1 is all of the game's
##   face     how hard air pushes square on to it (1/m); skin: how hard it drags along it
##   flutter  how much it ripples in the wind
##   damping  how fast any movement dies away (1/s); spring: how hard it goes back to its
##            own shape (1/s^2); bend: how stiff it is from one bone to the next, 0 to 1
##   swing    how far the first bone can turn from its own pose, and fold: each one after that
##            from the one above (degrees); rise: how far up toward the head any of it can go (m)
##   thick    how far its middle stays off everything (m); passes: how often the ties are
##            worked out each step; carry: how much of the body's own rocking and turning just
##            takes it along, 0 to 1

static var TABLE := {
	"cape": {
		"sheet": true, "across": 0.8, "slant": 0.45,
		"gravity": 0.8, "face": 2.2, "skin": 0.10, "flutter": 1.0, "damping": 3.0, "spring": 14.0, "bend": 0.12,
		"swing": 48.0, "fold": 30.0, "rise": 0.12, "thick": 0.035, "passes": 2, "carry": 0.6,
		"chains": [
			{"name": "cape_l", "bones": ["cape_l_1", "cape_l_2", "cape_l_3", "cape_l_4"], "touch": [
				["chest", "back", "flipper_l"], ["back", "body", "flipper_l"], ["body", "hips", "flipper_l"], ["body", "hips", "foot_l"]]},
			{"name": "cape_m", "bones": ["cape_m_1", "cape_m_2", "cape_m_3", "cape_m_4"], "touch": [
				["back", "nape"], ["back", "hips"], ["hips", "rump", "tail"], ["hips", "rump", "tail"]]},
			{"name": "cape_r", "bones": ["cape_r_1", "cape_r_2", "cape_r_3", "cape_r_4"], "touch": [
				["chest", "back", "flipper_r"], ["back", "body", "flipper_r"], ["body", "hips", "flipper_r"], ["body", "hips", "foot_r"]]},
		],
	},
	"scarf": {
		"gravity": 1.0, "face": 1.6, "skin": 0.12, "flutter": 0.9, "damping": 3.0, "spring": 8.0, "bend": 0.2,
		"swing": 75.0, "fold": 40.0, "rise": 0.10, "thick": 0.03, "passes": 1, "carry": 0.6,
		"chains": [
			{"name": "scarf_a", "bones": ["scarf_a_1", "scarf_a_2", "scarf_a_3"], "touch": [
				["chest", "flipper_l"], ["chest", "body", "flipper_l"], ["body", "flipper_l"]]},
			{"name": "scarf_b", "bones": ["scarf_b_1", "scarf_b_2", "scarf_b_3"], "touch": [
				["back", "nape"], ["back", "body"], ["body", "hips", "rump"]]},
		],
	},
	"hat": {
		"gravity": 0.3, "face": 0.0, "skin": 0.10, "flutter": 0.25, "damping": 4.5, "spring": 340.0,
		"swing": 30.0, "thick": 0.0, "passes": 1, "carry": 0.5,
		"chains": [{"name": "bobble", "bones": ["bobble_1"], "touch": [[]]}],
	},
}

## One row for each kind of penguin:
##   feet    from the model's middle down to the ground it stands or lies on (m)
##   pins    for each chain, the body's bones that carry its first joint, as the mesh there is
##   tips    for each chain, its last bone's length (m)
##   limits  anything in TABLE that this kind does differently, by piece
##   shapes  the body, as capsules: two points on the model as it is built (m), a radius at each,
##           and the bone that carries them (bone_b carries b if it is another one)
const KINDS := {"first": {
"feet": 0.70,
"pins": {
	"cape_l": {"nape": 0.624, "head": 0.191, "neck": 0.154, "body": 0.031},
	"cape_m": {"nape": 0.66, "head": 0.173, "neck": 0.139, "body": 0.028},
	"cape_r": {"nape": 0.624, "head": 0.191, "neck": 0.154, "body": 0.031},
	"scarf_a": {"head": 0.51, "neck": 0.408, "body": 0.082},
	"scarf_b": {"nape": 0.66, "head": 0.189, "neck": 0.129, "body": 0.022},
	"bobble": {"head": 1.0},
},
"tips": {"cape_l": 0.197, "cape_m": 0.2398, "cape_r": 0.197, "scarf_a": 0.1305, "scarf_b": 0.1966, "bobble": 0.1088},
"limits": {},
"shapes": {
	"body": {"bone": "body", "a": Vector3(0.0, -0.137, 0.0), "b": Vector3(0.0, 0.133, 0.0), "ra": 0.469, "rb": 0.443},
	"chest": {"bone": "neck", "a": Vector3(0.0, 0.133, 0.0), "b": Vector3(0.0, 0.377, 0.0), "ra": 0.439, "rb": 0.398},
	"nape": {"bone": "nape", "a": Vector3(0.0, 0.276, 0.083), "b": Vector3(0.0, 0.490, 0.083), "ra": 0.308, "rb": 0.293},
	"back": {"bone": "body", "a": Vector3(0.0, 0.00, 0.15), "bone_b": "nape", "b": Vector3(0.0, 0.40, 0.11), "ra": 0.33, "rb": 0.30},
	"rump": {"bone": "body", "a": Vector3(0.0, -0.200, 0.360), "b": Vector3(0.0, -0.460, 0.360), "ra": 0.170, "rb": 0.170},
	"hips": {"bone": "body", "a": Vector3(-0.16, -0.260, 0.290), "b": Vector3(0.16, -0.260, 0.290), "ra": 0.230, "rb": 0.230},
	"tail": {"bone": "tail", "a": Vector3(-0.06, -0.350, 0.530), "b": Vector3(0.06, -0.350, 0.530), "ra": 0.145, "rb": 0.145},
	"flipper_l": {"bone": "flipper_l", "a": Vector3(-0.413, 0.238, 0.060), "b": Vector3(-0.612, -0.186, 0.075), "ra": 0.098, "rb": 0.075},
	"flipper_r": {"bone": "flipper_r", "a": Vector3(0.413, 0.238, 0.060), "b": Vector3(0.612, -0.186, 0.075), "ra": 0.098, "rb": 0.075},
	"foot_l": {"bone": "foot_l", "a": Vector3(-0.218, -0.617, 0.030), "b": Vector3(-0.300, -0.655, -0.188), "ra": 0.098, "rb": 0.083},
	"foot_r": {"bone": "foot_r", "a": Vector3(0.218, -0.617, 0.030), "b": Vector3(0.300, -0.655, -0.188), "ra": 0.098, "rb": 0.083},
},
}}


## Everything cloth.gd's setup() needs for one kind: {"table", "shapes", "feet"}. Call it while loading.
static func of(id: String) -> Dictionary:
	var kind: Dictionary = KINDS[id]
	var table := TABLE.duplicate(true)
	for piece: String in table:
		(table[piece] as Dictionary).merge(kind["limits"].get(piece, {}), true)
		for chain: Dictionary in table[piece]["chains"]:
			chain["pins"] = kind["pins"][chain["name"]]
			chain["tip"] = kind["tips"][chain["name"]]
	return {"table": table, "shapes": kind["shapes"], "feet": kind["feet"]}
