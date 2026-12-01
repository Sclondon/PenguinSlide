extends RefCounted
## The race items: one row each for its model, its icon and how often bubbles show it. What
## using one does is in race_items.gd. To swap a placeholder for real art, give the mesh in
## models/items/items.glb (or the icon file) the name in its row: both are found by name.
##
##   mesh    its mesh in items.glb, or a plain stand-in until there is one
##   icon    models/items/<icon>.png, or a drawn stand-in until there is one
##   uses    how many times it can be used
##   often   how many turns it gets in a bubble's order
##   turn    how long each of those lasts (seconds)
##   strong  never in a course's first row, and its bubble takes far longer to come back
##   size    its scale inside a bubble

const Features := preload("res://scripts/features.gd")
const JellyLook := preload("res://scripts/jelly_look.gd")

const TABLE := {
	"mackerel": {"mesh": "mackerel", "icon": "icon_mackerel", "uses": 1, "often": 4, "turn": 1.0, "strong": false, "size": 1.0},
	"sardines": {"mesh": "sardines", "icon": "icon_sardines", "uses": 3, "often": 4, "turn": 1.0, "strong": false, "size": 1.0},
	"squid": {"mesh": "squid", "icon": "icon_squid", "uses": 1, "often": 4, "turn": 1.0, "strong": false, "size": 1.0},
	"snowball": {"mesh": "snowball", "icon": "icon_snowball", "uses": 1, "often": 4, "turn": 1.0, "strong": false, "size": 0.8},
	"pufferfish": {"mesh": "pufferfish", "icon": "icon_pufferfish", "uses": 1, "often": 2, "turn": 1.0, "strong": false, "size": 1.0},
	"shrimp": {"mesh": "shrimp", "icon": "icon_shrimp", "uses": 1, "often": 1, "turn": 0.5, "strong": true, "size": 1.0},
	"crystal": {"mesh": "ice_crystal", "icon": "icon_ice_crystal", "uses": 1, "often": 1, "turn": 0.5, "strong": true, "size": 1.0},
	"jelly": {"mesh": "jelly", "icon": "icon_jelly", "uses": 1, "often": 2, "turn": 1.0, "strong": false, "size": JellyLook.BUBBLE_ONE},
	"jelly_triple": {"mesh": "jelly_triple", "icon": "icon_jelly_triple", "uses": 3, "often": 1, "turn": 1.0, "strong": false, "size": JellyLook.BUBBLE_THREE},
	# it has no mesh here: SharkRide.item() is the one in bubbles. Only racers near the back see it.
	"shark": {"mesh": "", "icon": "icon_shark", "uses": 1, "often": 1, "turn": 1.0, "strong": true, "size": 1.0},
}
## Sent online as a number (place in this list + 1), so only ever add to the end.
const IDS: Array[String] = ["mackerel", "sardines", "squid", "snowball", "pufferfish", "shrimp", "crystal", "jelly", "jelly_triple", "shark"]
const SCENE := "res://models/items/items.glb"
const ICON := "res://models/items/%s.png"
## The pufferfish puffed up, and the slick: not items of their own.
const PUFFED := "pufferfish_big"
const SPIKE := "puff_spike"
const DROP := "puff_drop"
const INK := "ink"
## The small pufferfish grown to this is the same shape as the big one, so they can swap.
const PUFFED_SCALE := Vector3(1.86, 1.75, 1.41)
## A penguin turned to ice wears these: one material for the body and one for all clothes,
## each painted for the model's own texture layout. Plain until there are pictures.
const ICE_BODY := "res://models/penguin/penguin_ice.png"
const ICE_CLOTHES := "res://models/penguin/clothes_ice.png"

static var _meshes := {}
static var _icons := {}
static var _ice := {}


## Reads every model and icon. Called while the game loads, so nothing is read in a race.
static func load_all() -> void:
	if not _meshes.is_empty():
		return
	var scene: Node = (load(SCENE) as PackedScene).instantiate()
	for found: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		_meshes[str(found.name)] = found.mesh
	scene.free()
	JellyLook.load_all()
	_meshes["jelly"] = JellyLook.bubble_mesh(1)
	_meshes["jelly_triple"] = JellyLook.bubble_mesh(3)
	for id in IDS:
		var path: String = ICON % TABLE[id]["icon"]
		if ResourceLoader.exists(path):
			_icons[id] = load(path)
	ice(true)
	ice(false)


## Null for the shark.
static func mesh(id: String) -> Mesh:
	load_all()
	return _meshes.get(str(TABLE[id]["mesh"]) if TABLE.has(id) else id)


## Null until the icon has been drawn.
static func icon(id: String) -> Texture2D:
	load_all()
	return _icons.get(id)


## What a penguin turned to ice is drawn with: two opaque materials, shared by all of them.
## `kind` is another kind's file name ("" for ours): each body has its own picture.
static func ice(body: bool, kind := "") -> Material:
	var key := "body" + kind if body else "clothes"
	if not _ice.has(key):
		var material := StandardMaterial3D.new()
		material.roughness = 0.3
		material.metallic_specular = 0.5
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var path := ICE_CLOTHES
		if body:
			path = ICE_BODY if kind == "" else "res://models/penguin/penguin_%s_ice.png" % kind
		if ResourceLoader.exists(path):
			material.albedo_texture = load(path)
		else:
			material.albedo_color = Color(0.5, 0.8, 0.95) if body else Color(0.68, 0.9, 1.0)
		_ice[key] = material
	return _ice[key]


static func number(id: String) -> int:
	return IDS.find(id) + 1


static func from_number(n: int) -> String:
	return IDS[n - 1] if n > 0 and n <= IDS.size() else ""


# ---------------------------------------------------------------- what a bubble shows

## A shuffled order for one bubble, the same on every copy for the same \`rng\`. The same item
## doesn't come up twice running.
static func order(rng: RandomNumberGenerator, with_strong: bool) -> Array:
	var pool: Array = []
	for id in IDS:
		if Features.item_shown(id) and (with_strong or not bool(TABLE[id]["strong"])):
			for k in int(TABLE[id]["often"]):
				pool.append(id)
	for k in range(pool.size() - 1, 0, -1):
		_swap(pool, k, rng.randi_range(0, k))
	for tries in 4:
		for k in pool.size():
			if pool[k] == pool[k - 1]:
				for other in pool.size():
					var here: String = pool[other]
					if here != pool[k] and pool[other - 1] != pool[k] and pool[(other + 1) % pool.size()] != pool[k] \
							and here != pool[k - 1] and here != pool[(k + 1) % pool.size()]:
						_swap(pool, k, other)
						break
	return pool


static func _swap(pool: Array, a: int, b: int) -> void:
	var kept: String = pool[a]
	pool[a] = pool[b]
	pool[b] = kept


## How long once round an order takes.
static func round_time(items: Array) -> float:
	var total := 0.0
	for id: String in items:
		total += float(TABLE[id]["turn"])
	return total


## What a bubble shows at \`clock\`. Only the clock decides, so it keeps step while popped.
## `shark` is whether whoever is looking could get one. Everyone else sees another item.
static func showing(bubble: Dictionary, clock: float, shark := false) -> String:
	if str(bubble["set"]) != "":
		return bubble["set"]
	var found := _turn_at(bubble, clock)
	return instead(bubble) if found == "shark" and not shark else found


## What a bubble shows in the shark's turn to anyone who can't get one.
static func instead(bubble: Dictionary) -> String:
	var items: Array = bubble["order"]
	var at := items.find("shark")
	for k in range(2, items.size()):
		var id: String = items[(at + k) % items.size()]
		if not bool(TABLE[id]["strong"]):
			return id
	return "mackerel"


static func _turn_at(bubble: Dictionary, clock: float) -> String:
	var items: Array = bubble["order"]
	var t := fposmod(clock + float(bubble["phase"]), float(bubble["round"]))
	for id: String in items:
		t -= float(TABLE[id]["turn"])
		if t < 0.0:
			return id
	return items.back()


## Could it have shown \`id\` within \`slack\` seconds of \`clock\`?
static func could_show(bubble: Dictionary, id: String, clock: float, slack: float) -> bool:
	var t := clock - slack
	while t <= clock + slack:
		if showing(bubble, t) == id or showing(bubble, t, true) == id:
			return true
		t += 0.1
	return false
