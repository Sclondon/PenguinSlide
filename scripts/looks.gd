extends RefCounted
## What a penguin can look like, and the short id that stands for one look. No drawing here:
## penguin_look.gd dresses a model, wardrobe.gd is the screen.
##
## A look is a body colour, at most one thing on the head and at most one on the body. Its id
## is "l_<colour>_<head>_<body>", such as l_2_1_3. Ids are saved and sent online, and the
## server only takes up to 24 lowercase letters, numbers and underscores. So the numbers must
## always mean the same thing: add to the ends of these lists, never reorder them.

## The body's textures; "" is the model's own.
const COLOURS: Array[String] = ["", "penguin_blue_1", "penguin_blue_2", "penguin_green_1", "penguin_teal_1"]
## Mesh names; "" is nothing.
const HEADS: Array[String] = ["", "hat", "goggles", "earmuffs"]
const BODIES: Array[String] = ["", "scarf", "jumper", "cape"]
## The kinds of penguin. Ours is never written in an id; the others are a fifth number, as in
## l_2_1_3_4. A copy from before there were kinds reads those as the plain penguin. Only add
## to the end.
const KINDS: Array[String] = ["ours", "emperor", "magellanic", "macaroni", "chinstrap"]
## Outfit recolour swatches: [hue_shift, sat_mult, val_mult, preview_color]
const CLOTHES_COLOURS := [
	{"hue": 0.0, "sat": 1.0, "val": 1.0, "swatch": Color(0.92, 0.34, 0.28)},   # 0: Classic
	{"hue": 0.18, "sat": 1.05, "val": 1.0, "swatch": Color(0.22, 0.72, 0.88)}, # 1: Ocean
	{"hue": 0.38, "sat": 1.05, "val": 1.0, "swatch": Color(0.76, 0.36, 0.86)}, # 2: Berry
	{"hue": 0.58, "sat": 1.08, "val": 1.02, "swatch": Color(0.98, 0.58, 0.24)},# 3: Sunset
	{"hue": 0.78, "sat": 1.02, "val": 1.02, "swatch": Color(0.32, 0.84, 0.56)},# 4: Mint
	{"hue": 0.0, "sat": 0.14, "val": 1.28, "swatch": Color(0.90, 0.94, 0.98)}, # 5: Frost
]
const PLAIN := "l_0_0_0"
## The ids used before this, as [head, body]. The server still gives "classic" to anyone
## whose id it can't take, so every copy must read these the same way: always colour 0.
const OLD := {
	"classic": [0, 1], "blue": [1, 0], "green": [2, 0], "yellow": [0, 2],
	"pink": [3, 0], "purple": [0, 3], "orange": [0, 0], "teal": [1, 1],
}


static func make(colour: int, head: int, body: int, which := 0, clothes_col := 0) -> String:
	var c := clampi(clothes_col, 0, CLOTHES_COLOURS.size() - 1)
	if c > 0:
		return "l_%d_%d_%d_%d_%d" % [colour, head, body, which, c]
	return "l_%d_%d_%d" % [colour, head, body] + ("_%d" % which if which > 0 else "")


## Which of KINDS an id is: ours if it's old, or can't be read.
static func kind(id: String) -> int:
	var parts := id.split("_")
	if (parts.size() != 5 and parts.size() != 6) or parts[0] != "l" or parts[4].length() > 2 or not parts[4].is_valid_int():
		return 0
	return int(parts[4]) if int(parts[4]) > 0 and int(parts[4]) < KINDS.size() else 0


## Which outfit recolour index an id uses (0 = classic).
static func clothes_colour(id: String) -> int:
	var parts := id.split("_")
	if parts.size() != 6 or parts[0] != "l" or parts[5].length() > 2 or not parts[5].is_valid_int():
		return 0
	return int(parts[5]) if int(parts[5]) >= 0 and int(parts[5]) < CLOTHES_COLOURS.size() else 0


## [colour, head, body] for any id at all. One that can't be read is the plain penguin.
static func read(id: String) -> Array:
	if OLD.has(id):
		return [0, OLD[id][0], OLD[id][1]]
	var parts := id.split("_")
	if (parts.size() != 4 and parts.size() != 5 and parts.size() != 6) or parts[0] != "l":
		return [0, 0, 0]
	var out: Array = []
	var sizes := [COLOURS.size(), HEADS.size(), BODIES.size()]
	for k in 3:
		var part := parts[k + 1]
		if part.length() > 2 or not part.is_valid_int() or int(part) < 0 or int(part) >= sizes[k]:
			return [0, 0, 0]
		out.append(int(part))
	return out


## The same look as a tidy id.
static func clean(id: String) -> String:
	var look := read(id)
	return make(look[0], look[1], look[2], kind(id), clothes_colour(id))


static func random() -> String:
	return make(randi() % COLOURS.size(), randi() % HEADS.size(), randi() % BODIES.size(), 0, randi() % CLOTHES_COLOURS.size())


## The look a save should have from now on: an old id keeps its clothes and gets a colour.
static func from_save(id: String) -> String:
	if OLD.has(id):
		return make(randi() % COLOURS.size(), OLD[id][0], OLD[id][1])
	return clean(id)


static func with_colour(id: String, colour: int) -> String:
	var look := read(id)
	return make(clampi(colour, 0, COLOURS.size() - 1), look[1], look[2], kind(id), clothes_colour(id))


## Puts a piece on, or takes it off if it is being worn. `group` is 1 (head) or 2 (body).
static func toggled(id: String, group: int, piece: int) -> String:
	var look := read(id)
	look[group] = 0 if look[group] == piece else piece
	return clean(make(look[0], look[1], look[2], kind(id), clothes_colour(id)))


## The same colour and clothes on another kind.
static func with_kind(id: String, which: int) -> String:
	var look := read(id)
	return clean(make(look[0], look[1], look[2], which, clothes_colour(id)))


## Looks for `count` computer racers beside the players' looks in `taken`. Colours nobody has
## come first, and none of them is the same as anyone else's. One copy picks them (the host,
## online) and sends them with the grid, so they never differ or change.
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
			id = make(colour, randi() % HEADS.size(), randi() % BODIES.size(), which, randi() % CLOTHES_COLOURS.size())
		used[id] = true
		times[colour] += 1
		out.append(id)
	return out
