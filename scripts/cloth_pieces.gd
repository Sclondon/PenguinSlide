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
##   extra   pieces only this kind has, as in TABLE (the macaroni's crest)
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
"tips": {"cape_l": 0.1932, "cape_m": 0.2313, "cape_r": 0.1932, "scarf_a": 0.1305, "scarf_b": 0.1966, "bobble": 0.1088},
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
},
"emperor": {
"feet": 0.70,
"pins": {
	"cape_l": {"body": 0.031, "neck": 0.154, "head": 0.191, "nape": 0.624},
	"cape_m": {"body": 0.028, "neck": 0.139, "head": 0.173, "nape": 0.66},
	"cape_r": {"body": 0.031, "neck": 0.154, "head": 0.191, "nape": 0.624},
	"scarf_a": {"body": 0.082, "neck": 0.408, "head": 0.51},
	"scarf_b": {"body": 0.022, "neck": 0.129, "head": 0.189, "nape": 0.66},
	"bobble": {"head": 1.0},
},
"tips": {"cape_l": 0.2276, "cape_m": 0.2748, "cape_r": 0.2276, "scarf_a": 0.1787, "scarf_b": 0.2703, "bobble": 0.1015},
"limits": {"cape": {"thick": 0.075}},
"shapes": {
	"body": {"bone": "body", "a": Vector3(0.000, -0.051, 0.000), "b": Vector3(0.000, 0.320, 0.000), "ra": 0.452, "rb": 0.430},
	"chest": {"bone": "neck", "a": Vector3(0.000, 0.320, 0.000), "b": Vector3(0.000, 0.679, 0.000), "ra": 0.426, "rb": 0.350},
	"nape": {"bone": "nape", "a": Vector3(0.000, 0.523, 0.079), "b": Vector3(0.000, 0.835, 0.068), "ra": 0.292, "rb": 0.242},
	"back": {"bone": "body", "a": Vector3(0.000, 0.138, 0.146), "bone_b": "nape", "b": Vector3(0.000, 0.713, 0.095), "ra": 0.352, "rb": 0.284},
	"rump": {"bone": "body", "a": Vector3(0.000, -0.137, 0.349), "b": Vector3(0.000, -0.448, 0.358), "ra": 0.165, "rb": 0.169},
	"hips": {"bone": "body", "a": Vector3(-0.155, -0.215, 0.281), "b": Vector3(0.155, -0.215, 0.281), "ra": 0.223, "rb": 0.223},
	"tail": {"bone": "tail", "a": Vector3(-0.059, -0.322, 0.520), "b": Vector3(0.059, -0.322, 0.520), "ra": 0.142, "rb": 0.142},
	"flipper_l": {"bone": "flipper_l", "a": Vector3(-0.388, 0.445, 0.068), "b": Vector3(-0.571, -0.112, 0.086), "ra": 0.112, "rb": 0.086},
	"flipper_r": {"bone": "flipper_r", "a": Vector3(0.388, 0.445, 0.068), "b": Vector3(0.571, -0.112, 0.086), "ra": 0.112, "rb": 0.086},
	"foot_l": {"bone": "foot_l", "a": Vector3(-0.194, -0.627, 0.027), "b": Vector3(-0.267, -0.659, -0.167), "ra": 0.087, "rb": 0.074},
	"foot_r": {"bone": "foot_r", "a": Vector3(0.194, -0.627, 0.027), "b": Vector3(0.267, -0.659, -0.167), "ra": 0.087, "rb": 0.074},
},
},
"magellanic": {
"feet": 0.70,
"pins": {
	"cape_l": {"body": 0.031, "neck": 0.154, "head": 0.191, "nape": 0.624},
	"cape_m": {"body": 0.028, "neck": 0.139, "head": 0.173, "nape": 0.66},
	"cape_r": {"body": 0.031, "neck": 0.154, "head": 0.191, "nape": 0.624},
	"scarf_a": {"body": 0.082, "neck": 0.408, "head": 0.51},
	"scarf_b": {"body": 0.022, "neck": 0.129, "head": 0.189, "nape": 0.66},
	"bobble": {"head": 1.0},
},
"tips": {"cape_l": 0.2063, "cape_m": 0.2517, "cape_r": 0.2063, "scarf_a": 0.1061, "scarf_b": 0.1648, "bobble": 0.103},
"limits": {},
"shapes": {
	"body": {"bone": "body", "a": Vector3(0.000, -0.170, 0.000), "b": Vector3(0.000, 0.050, 0.000), "ra": 0.395, "rb": 0.378},
	"chest": {"bone": "neck", "a": Vector3(0.000, 0.050, 0.000), "b": Vector3(0.000, 0.251, 0.000), "ra": 0.375, "rb": 0.335},
	"nape": {"bone": "nape", "a": Vector3(0.000, 0.165, 0.071), "b": Vector3(0.000, 0.353, 0.071), "ra": 0.263, "rb": 0.250},
	"back": {"bone": "body", "a": Vector3(0.000, -0.056, 0.127), "bone_b": "nape", "b": Vector3(0.000, 0.271, 0.093), "ra": 0.279, "rb": 0.252},
	"rump": {"bone": "body", "a": Vector3(0.000, -0.223, 0.307), "b": Vector3(0.000, -0.474, 0.334), "ra": 0.145, "rb": 0.158},
	"hips": {"bone": "body", "a": Vector3(-0.138, -0.276, 0.250), "b": Vector3(0.138, -0.276, 0.250), "ra": 0.198, "rb": 0.198},
	"tail": {"bone": "tail", "a": Vector3(-0.054, -0.360, 0.474), "b": Vector3(0.054, -0.360, 0.474), "ra": 0.130, "rb": 0.130},
	"flipper_l": {"bone": "flipper_l", "a": Vector3(-0.338, 0.133, 0.055), "b": Vector3(-0.501, -0.241, 0.069), "ra": 0.090, "rb": 0.069},
	"flipper_r": {"bone": "flipper_r", "a": Vector3(0.338, 0.133, 0.055), "b": Vector3(0.501, -0.241, 0.069), "ra": 0.090, "rb": 0.069},
	"foot_l": {"bone": "foot_l", "a": Vector3(-0.178, -0.637, 0.024), "b": Vector3(-0.244, -0.665, -0.153), "ra": 0.080, "rb": 0.068},
	"foot_r": {"bone": "foot_r", "a": Vector3(0.178, -0.637, 0.024), "b": Vector3(0.244, -0.665, -0.153), "ra": 0.080, "rb": 0.068},
},
},
"macaroni": {
"feet": 0.70,
"pins": {
	"cape_l": {"body": 0.031, "neck": 0.154, "head": 0.191, "nape": 0.624},
	"cape_m": {"body": 0.028, "neck": 0.139, "head": 0.173, "nape": 0.66},
	"cape_r": {"body": 0.031, "neck": 0.154, "head": 0.191, "nape": 0.624},
	"scarf_a": {"body": 0.082, "neck": 0.408, "head": 0.51},
	"scarf_b": {"body": 0.022, "neck": 0.129, "head": 0.189, "nape": 0.66},
	"bobble": {"head": 1.0},
	"crest_r": {"head": 1.0},
	"crest_l": {"head": 1.0},
},
"tips": {"cape_l": 0.2184, "cape_m": 0.2614, "cape_r": 0.2184, "scarf_a": 0.116, "scarf_b": 0.1787, "bobble": 0.095, "crest_r": 0.1946, "crest_l": 0.1946},
"limits": {},
"extra": {"crest": {"gravity": 0.0, "face": 0.0, "skin": 0.06, "flutter": 0.12, "damping": 14.0, "spring": 900.0, "swing": 6.0, "thick": 0.0, "passes": 1, "carry": 0.88, "chains": [{"name": "crest_l", "bones": ["crest_l_1"], "touch": [[]]}, {"name": "crest_r", "bones": ["crest_r_1"], "touch": [[]]}]}},
"shapes": {
	"body": {"bone": "body", "a": Vector3(0.000, -0.145, 0.000), "b": Vector3(0.000, 0.095, 0.000), "ra": 0.485, "rb": 0.463},
	"chest": {"bone": "neck", "a": Vector3(0.000, 0.095, 0.000), "b": Vector3(0.000, 0.300, 0.000), "ra": 0.459, "rb": 0.417},
	"nape": {"bone": "nape", "a": Vector3(0.000, 0.217, 0.087), "b": Vector3(0.000, 0.391, 0.086), "ra": 0.324, "rb": 0.303},
	"back": {"bone": "body", "a": Vector3(0.000, -0.022, 0.156), "bone_b": "nape", "b": Vector3(0.000, 0.319, 0.115), "ra": 0.343, "rb": 0.313},
	"rump": {"bone": "body", "a": Vector3(0.000, -0.203, 0.376), "b": Vector3(0.000, -0.471, 0.397), "ra": 0.177, "rb": 0.188},
	"hips": {"bone": "body", "a": Vector3(-0.169, -0.260, 0.306), "b": Vector3(0.169, -0.260, 0.306), "ra": 0.243, "rb": 0.243},
	"tail": {"bone": "tail", "a": Vector3(-0.065, -0.352, 0.574), "b": Vector3(0.065, -0.352, 0.574), "ra": 0.157, "rb": 0.157},
	"flipper_l": {"bone": "flipper_l", "a": Vector3(-0.422, 0.180, 0.062), "b": Vector3(-0.612, -0.209, 0.077), "ra": 0.101, "rb": 0.077},
	"flipper_r": {"bone": "flipper_r", "a": Vector3(0.422, 0.180, 0.062), "b": Vector3(0.612, -0.209, 0.077), "ra": 0.101, "rb": 0.077},
	"foot_l": {"bone": "foot_l", "a": Vector3(-0.214, -0.630, 0.030), "b": Vector3(-0.295, -0.660, -0.185), "ra": 0.096, "rb": 0.082},
	"foot_r": {"bone": "foot_r", "a": Vector3(0.214, -0.630, 0.030), "b": Vector3(0.295, -0.660, -0.185), "ra": 0.096, "rb": 0.082},
},
},
"chinstrap": {
"feet": 0.70,
"pins": {
	"cape_l": {"body": 0.031, "neck": 0.154, "head": 0.191, "nape": 0.624},
	"cape_m": {"body": 0.028, "neck": 0.139, "head": 0.173, "nape": 0.66},
	"cape_r": {"body": 0.031, "neck": 0.154, "head": 0.191, "nape": 0.624},
	"scarf_a": {"body": 0.082, "neck": 0.408, "head": 0.51},
	"scarf_b": {"body": 0.022, "neck": 0.129, "head": 0.189, "nape": 0.66},
	"bobble": {"head": 1.0},
},
"tips": {"cape_l": 0.2352, "cape_m": 0.2856, "cape_r": 0.2352, "scarf_a": 0.1107, "scarf_b": 0.1847, "bobble": 0.1008},
"limits": {},
"shapes": {
	"body": {"bone": "body", "a": Vector3(0.000, -0.105, 0.000), "b": Vector3(0.000, 0.126, 0.000), "ra": 0.412, "rb": 0.390},
	"chest": {"bone": "neck", "a": Vector3(0.000, 0.126, 0.000), "b": Vector3(0.000, 0.336, 0.000), "ra": 0.386, "rb": 0.351},
	"nape": {"bone": "nape", "a": Vector3(0.000, 0.241, 0.074), "b": Vector3(0.000, 0.439, 0.074), "ra": 0.273, "rb": 0.260},
	"back": {"bone": "body", "a": Vector3(0.000, 0.019, 0.131), "bone_b": "nape", "b": Vector3(0.000, 0.358, 0.097), "ra": 0.288, "rb": 0.264},
	"rump": {"bone": "body", "a": Vector3(0.000, -0.167, 0.321), "b": Vector3(0.000, -0.453, 0.356), "ra": 0.151, "rb": 0.168},
	"hips": {"bone": "body", "a": Vector3(-0.145, -0.227, 0.263), "b": Vector3(0.145, -0.227, 0.263), "ra": 0.208, "rb": 0.208},
	"tail": {"bone": "tail", "a": Vector3(-0.057, -0.326, 0.500), "b": Vector3(0.057, -0.326, 0.500), "ra": 0.137, "rb": 0.137},
	"flipper_l": {"bone": "flipper_l", "a": Vector3(-0.355, 0.213, 0.059), "b": Vector3(-0.524, -0.184, 0.073), "ra": 0.096, "rb": 0.073},
	"flipper_r": {"bone": "flipper_r", "a": Vector3(0.355, 0.213, 0.059), "b": Vector3(0.524, -0.184, 0.073), "ra": 0.096, "rb": 0.073},
	"foot_l": {"bone": "foot_l", "a": Vector3(-0.192, -0.632, 0.026), "b": Vector3(-0.264, -0.662, -0.165), "ra": 0.086, "rb": 0.073},
	"foot_r": {"bone": "foot_r", "a": Vector3(0.192, -0.632, 0.026), "b": Vector3(0.264, -0.662, -0.165), "ra": 0.086, "rb": 0.073},
},
},
}


## Everything cloth.gd's setup() needs for one kind: {"table", "shapes", "feet"}. Call it while loading.
static func of(id: String) -> Dictionary:
	var kind: Dictionary = KINDS[id]
	var table := TABLE.duplicate(true)
	table.merge((kind.get("extra", {}) as Dictionary).duplicate(true))
	for piece: String in table:
		(table[piece] as Dictionary).merge(kind["limits"].get(piece, {}), true)
		for chain: Dictionary in table[piece]["chains"]:
			chain["pins"] = kind["pins"][chain["name"]]
			chain["tip"] = kind["tips"][chain["name"]]
	return {"table": table, "shapes": kind["shapes"], "feet": kind["feet"]}
