extends RefCounted
## What a penguin can look like, and the short id that stands for one look.
## Format: l_<coat>_<head>_<body>[_<kind>[_<head_style>[_<body_style>]]]
## Backwards-compatible with older 4-, 5-, and 6-part ids (max 13 chars, <= 24 char server limit).

## The body's textures; "" is the Gentoo base coat. Index 5 is Purple!
const COLOURS: Array[String] = ["", "penguin_blue_1", "penguin_blue_2", "penguin_green_1", "penguin_teal_1", "penguin_purple_1"]
## Mesh names; "" is nothing.
const HEADS: Array[String] = ["", "hat", "goggles", "earmuffs"]
const BODIES: Array[String] = ["", "scarf", "jumper", "cape"]
const KINDS: Array[String] = ["ours", "emperor", "magellanic", "macaroni", "chinstrap"]
## Exact per-accessory colour/pattern options (independent for head vs body!).
## pattern: 0=Classic original, 1=Solid basic colour, 2=Horizontal stripes, 3=Nordic diamonds, 4=Polka dots
const ACCESSORY_STYLES := [
	{"pattern": 0, "primary": Color(0.95, 0.78, 0.22), "accent": Color(0.86, 0.28, 0.24)},  # 0: Classic
	{"pattern": 1, "primary": Color(0.88, 0.22, 0.24), "accent": Color(0.88, 0.22, 0.24)},  # 1: Basic Red
	{"pattern": 1, "primary": Color(0.20, 0.56, 0.92), "accent": Color(0.20, 0.56, 0.92)},  # 2: Basic Blue
	{"pattern": 1, "primary": Color(0.96, 0.78, 0.18), "accent": Color(0.96, 0.78, 0.18)},  # 3: Basic Gold
	{"pattern": 2, "primary": Color(0.88, 0.22, 0.26), "accent": Color(0.98, 0.95, 0.88)},  # 4: Candy Stripes
	{"pattern": 3, "primary": Color(0.14, 0.54, 0.62), "accent": Color(0.94, 0.97, 1.0)},   # 5: Nordic Diamonds
	{"pattern": 4, "primary": Color(0.56, 0.24, 0.74), "accent": Color(0.98, 0.84, 0.24)},  # 6: Starry Dots
]
const PLAIN := "l_0_0_0"
const OLD := {
	"classic": [0, 1], "blue": [1, 0], "green": [2, 0], "yellow": [0, 2],
	"pink": [3, 0], "purple": [0, 3], "orange": [0, 0], "teal": [1, 1],
}


static func make(colour: int, head: int, body: int, which := 0, head_style := 0, body_style := 0) -> String:
	var hs := clampi(head_style, 0, ACCESSORY_STYLES.size() - 1)
	var bs := clampi(body_style, 0, ACCESSORY_STYLES.size() - 1)
	if bs > 0:
		return "l_%d_%d_%d_%d_%d_%d" % [colour, head, body, which, hs, bs]
	if hs > 0:
		return "l_%d_%d_%d_%d_%d" % [colour, head, body, which, hs]
	return "l_%d_%d_%d" % [colour, head, body] + ("_%d" % which if which > 0 else "")


static func kind(id: String) -> int:
	var parts := id.split("_")
	if parts.size() < 5 or parts.size() > 7 or parts[0] != "l" or parts[4].length() > 2 or not parts[4].is_valid_int():
		return 0
	return int(parts[4]) if int(parts[4]) > 0 and int(parts[4]) < KINDS.size() else 0


static func head_style(id: String) -> int:
	var parts := id.split("_")
	if parts.size() < 6 or parts.size() > 7 or parts[0] != "l" or parts[5].length() > 2 or not parts[5].is_valid_int():
		return 0
	return int(parts[5]) if int(parts[5]) >= 0 and int(parts[5]) < ACCESSORY_STYLES.size() else 0


static func body_style(id: String) -> int:
	var parts := id.split("_")
	if parts.size() == 7 and parts[0] == "l" and parts[6].length() <= 2 and parts[6].is_valid_int():
		return int(parts[6]) if int(parts[6]) >= 0 and int(parts[6]) < ACCESSORY_STYLES.size() else 0
	if parts.size() == 6:
		return head_style(id)
	return 0


static func read(id: String) -> Array:
	if OLD.has(id):
		return [0, OLD[id][0], OLD[id][1]]
	var parts := id.split("_")
	if parts.size() < 4 or parts.size() > 7 or parts[0] != "l":
		return [0, 0, 0]
	var out: Array = []
	var sizes := [COLOURS.size(), HEADS.size(), BODIES.size()]
	for k in 3:
		var part := parts[k + 1]
		if part.length() > 2 or not part.is_valid_int() or int(part) < 0 or int(part) >= sizes[k]:
			return [0, 0, 0]
		out.append(int(part))
	return out


static func clean(id: String) -> String:
	var look := read(id)
	return make(look[0], look[1], look[2], kind(id), head_style(id), body_style(id))


static func random() -> String:
	return make(randi() % COLOURS.size(), randi() % HEADS.size(), randi() % BODIES.size(), 0,
			randi() % ACCESSORY_STYLES.size(), randi() % ACCESSORY_STYLES.size())


static func from_save(id: String) -> String:
	if OLD.has(id):
		return make(randi() % COLOURS.size(), OLD[id][0], OLD[id][1])
	return clean(id)


static func with_colour(id: String, colour: int) -> String:
	var look := read(id)
	return make(clampi(colour, 0, COLOURS.size() - 1), look[1], look[2], kind(id), head_style(id), body_style(id))


static func toggled(id: String, group: int, piece: int) -> String:
	var look := read(id)
	look[group] = 0 if look[group] == piece else piece
	return clean(make(look[0], look[1], look[2], kind(id), head_style(id), body_style(id)))


static func with_kind(id: String, which: int) -> String:
	var look := read(id)
	return clean(make(look[0], look[1], look[2], which, head_style(id), body_style(id)))


static func for_bots(count: int, taken: Array) -> Array:
	var used := {}
	var times: Array = []
	times.resize(COLOURS.size())
	times.fill(0)
	var kinds: Array = []
	kinds.resize(KINDS.size())
	kinds.fill(0)
	for id: String in taken:
		used[clean(id)] = true
		kinds[kind(id)] += 1
		times[read(id)[0]] += 1
	var out: Array = []
	for i in count:
		var fewest: int = times.min()
		var colours: Array = range(COLOURS.size()).filter(func(c: int) -> bool: return times[c] == fewest)
		var colour: int = colours.pick_random()
		var rarest: int = kinds.min()
		var which: int = range(KINDS.size()).filter(func(k: int) -> bool: return kinds[k] == rarest).pick_random()
		kinds[which] += 1
		var id := ""
		while id == "" or used.has(id):
			id = make(colour, randi() % HEADS.size(), randi() % BODIES.size(), which,
					randi() % ACCESSORY_STYLES.size(), randi() % ACCESSORY_STYLES.size())
		used[id] = true
		times[colour] += 1
		out.append(id)
	return out
