extends RefCounted
## The computer racers' names. Only ever for show: nothing is looked up by one.

const NAMES: Array[String] = [
	"Pebble", "Waddle", "Kipper", "Flops", "Puddle", "Slushy", "Sprat", "Wobble",
	"Nipper", "Flurry", "Pudge", "Splosh", "Bobble", "Squeak", "Krill", "Huddle",
]


## `count` different names, none of them a player's (capitals and extra spaces aside). One
## copy picks them, the host online, and sends them with the grid, so they never differ or
## change. Whatever players do later in a race, nobody is renamed.
static func pick(count: int, players: Array) -> Array:
	var taken := {}
	for player: Variant in players:
		taken[_plain(str(player))] = true
	var free: Array = NAMES.filter(func(id: String) -> bool: return not taken.has(_plain(id)))
	free.shuffle()
	return free.slice(0, count)


static func _plain(id: String) -> String:
	return " ".join(id.to_lower().split(" ", false))
