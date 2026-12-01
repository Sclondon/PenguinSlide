`extends RefCounted
`## The race items: one row each for its model, its icon and how often bubbles show it. What
`## using one does is in race_items.gd. To swap a placeholder for real art, give the mesh in
`## models/items/items.glb (or the icon file) the name in its row: both are found by name.
`##
`##   mesh    its mesh in items.glb, or a plain stand-in until there is one
`##   icon    models/items/<icon>.png, or a drawn stand-in until there is one
`##   uses    how many times it can be used
`##   often   how many turns it gets in a bubble's order
`##   turn    how long each of those lasts (seconds)
`##   strong  never in a course's first row, and its bubble takes far longer to come back
`##   size    its scale inside a bubble
`
`const TABLE := {
`	"mackerel": {"mesh": "mackerel", "icon": "icon_mackerel", "uses": 1, "often": 4, "turn": 1.0, "strong": false, "size": 1.0},
`	"sardines": {"mesh": "sardines", "icon": "icon_sardines", "uses": 3, "often": 4, "turn": 1.0, "strong": false, "size": 1.0},
`	"squid": {"mesh": "squid", "icon": "icon_squid", "uses": 1, "often": 4, "turn": 1.0, "strong": false, "size": 1.0},
`	"snowball": {"mesh": "snowball", "icon": "icon_snowball", "uses": 1, "often": 4, "turn": 1.0, "strong": false, "size": 0.8},
`	"pufferfish": {"mesh": "pufferfish", "icon": "icon_pufferfish", "uses": 1, "often": 2, "turn": 1.0, "strong": false, "size": 1.0},
`	"shrimp": {"mesh": "shrimp", "icon": "icon_shrimp", "uses": 1, "often": 1, "turn": 0.5, "strong": true, "size": 1.0},
`	"crystal": {"mesh": "crystal", "icon": "icon_crystal", "uses": 1, "often": 1, "turn": 0.5, "strong": true, "size": 1.0},
`}
`## Sent online as a number (place in this list + 1), so only ever add to the end.
`const IDS: Array[String] = ["mackerel", "sardines", "squid", "snowball", "pufferfish", "shrimp", "crystal"]
`const SCENE := "res://models/items/items.glb"
`const ICON := "res://models/items/%s.png"
`## The pufferfish puffed up, and the slick: not items of their own.
`const PUFFED := "pufferfish_puffed"
`const INK := "ink"
`
`static var _meshes := {}
`static var _icons := {}
`static var _ice: Material
`
`
`## Reads every model and icon. Called while the game loads, so nothing is read in a race.
`static func load_all() -> void:
`	if not _meshes.is_empty():
`		return
`	var scene: Node = (load(SCENE) as PackedScene).instantiate()
`	for found: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
`		_meshes[str(found.name)] = found.mesh
`	scene.free()
`	for id in IDS:
`		var path: String = ICON % TABLE[id]["icon"]
`		if ResourceLoader.exists(path):
`			_icons[id] = load(path)
`	if not _meshes.has("crystal"):
`		var crystal := CylinderMesh.new()
`		crystal.top_radius = 0.0
`		crystal.bottom_radius = 0.32
`		crystal.height = 1.0
`		crystal.radial_segments = 5
`		crystal.material = _flat(Color(0.62, 0.9, 1.0), 0.15)
`		_meshes["crystal"] = crystal
`	for id: String in ["pufferfish", PUFFED]:
`		if not _meshes.has(id):
`			var ball := SphereMesh.new()
`			ball.radius = 0.3 if id == "pufferfish" else 0.55
`			ball.height = ball.radius * 2.0
`			ball.radial_segments = 12
`			ball.rings = 6
`			ball.material = _flat(Color(0.95, 0.8, 0.4), 0.6)
`			_meshes[id] = ball
`
`
`static func _flat(color: Color, rough: float) -> StandardMaterial3D:
`	var material := StandardMaterial3D.new()
`	material.albedo_color = color
`	material.roughness = rough
`	return material
`
`
`static func mesh(id: String) -> Mesh:
`	load_all()
`	return _meshes[str(TABLE[id]["mesh"]) if TABLE.has(id) else id]
`
`
`## Null until the icon has been drawn.
`static func icon(id: String) -> Texture2D:
`	load_all()
`	return _icons.get(id)
`
`
`## What a penguin turned to ice is drawn with: one opaque material, shared by all of them.
`static func ice() -> Material:
`	if _ice == null:
`		var material := _flat(Color(0.6, 0.88, 0.98), 0.12)
`		material.emission_enabled = true
`		material.emission = Color(0.15, 0.4, 0.5)
`		material.emission_energy_multiplier = 0.4
`		_ice = material
`	return _ice
`
`
`static func number(id: String) -> int:
`	return IDS.find(id) + 1
`
`
`static func from_number(n: int) -> String:
`	return IDS[n - 1] if n > 0 and n <= IDS.size() else ""
`
`
`# ---------------------------------------------------------------- what a bubble shows
`
`## A shuffled order for one bubble, the same on every copy for the same \`rng\`. The same item
`## doesn't come up twice running.
`static func order(rng: RandomNumberGenerator, with_strong: bool) -> Array:
`	var pool: Array = []
`	for id in IDS:
`		if with_strong or not bool(TABLE[id]["strong"]):
`			for k in int(TABLE[id]["often"]):
`				pool.append(id)
`	for k in range(pool.size() - 1, 0, -1):
`		_swap(pool, k, rng.randi_range(0, k))
`	for tries in 4:
`		for k in pool.size():
`			if pool[k] == pool[k - 1]:
`				for other in pool.size():
`					var here: String = pool[other]
`					if here != pool[k] and pool[other - 1] != pool[k] and pool[(other + 1) % pool.size()] != pool[k] \
`							and here != pool[k - 1] and here != pool[(k + 1) % pool.size()]:
`						_swap(pool, k, other)
`						break
`	return pool
`
`
`static func _swap(pool: Array, a: int, b: int) -> void:
`	var kept: String = pool[a]
`	pool[a] = pool[b]
`	pool[b] = kept
`
`
`## How long once round an order takes.
`static func round_time(items: Array) -> float:
`	var total := 0.0
`	for id: String in items:
`		total += float(TABLE[id]["turn"])
`	return total
`
`
`## What a bubble shows at \`clock\`. Only the clock decides, so it keeps step while popped.
`static func showing(bubble: Dictionary, clock: float) -> String:
`	if str(bubble["set"]) != "":
`		return bubble["set"]
`	var items: Array = bubble["order"]
`	var t := fposmod(clock + float(bubble["phase"]), float(bubble["round"]))
`	for id: String in items:
`		t -= float(TABLE[id]["turn"])
`		if t < 0.0:
`			return id
`	return items.back()
`
`
`## Could it have shown \`id\` within \`slack\` seconds of \`clock\`?
`static func could_show(bubble: Dictionary, id: String, clock: float, slack: float) -> bool:
`	var t := clock - slack
`	while t <= clock + slack:
`		if showing(bubble, t) == id:
`			return true
`		t += 0.1
`	return false
