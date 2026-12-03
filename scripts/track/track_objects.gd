extends RefCounted
## The item bubbles and boost pads on a course, from its data. Every copy makes the same
## ones: an id is its place in the list, and each bubble's order comes from its own seed.

const Items := preload("res://scripts/items.gd")

const BUBBLE_HEIGHT := 1.05
## The planner's names for items that the game calls something else.
const NAMES := {"ice_crystal": "crystal"}


## [{id, piece, s, lat, pos, set, wait, order, round, phase}], as items.gd and race_items.gd
## use them. `wait` is 0 (the item's usual wait) unless the data says.
static func bubbles(map: RefCounted) -> Array:
	var out: Array = []
	for p in map.data.pieces:
		for spot: Dictionary in p.bubbles:
			var s := float(spot["at"]) * float(p.length)
			var strong: Array = spot.get("strong_lats", [])
			var set_item := str(spot.get("set", ""))
			set_item = NAMES.get(set_item, set_item)
			if set_item != "" and not Items.TABLE.has(set_item):
				push_error("%s has a bubble of %s, which isn't an item" % [p.id, set_item])
				continue
			var lats: Array = [spot.get("lat", 0.0)] if set_item != "" else spot.get("lats", [])
			for k in lats.size():
				var lat := float(lats[k])
				var order: Array = []
				var whole := 1.0
				var phase := 0.0
				if set_item == "":
					var rng := RandomNumberGenerator.new()
					rng.seed = ("%s bubble %d" % [map.data.id, out.size()]).hash()
					order = Items.order(rng, strong.any(func(x: float) -> bool: return absf(x - lat) < 0.01))
					whole = Items.round_time(order)
					phase = whole * float(k) / lats.size() + rng.randf() * 0.5
				out.append({"id": out.size(), "piece": p.index, "s": s, "lat": lat,
						"pos": map.surface_point(p.index, s, lat) + map.normal(p.index, s, lat) * BUBBLE_HEIGHT,
						"set": set_item, "wait": float(spot.get("wait", 0.0)), "order": order, "round": whole, "phase": phase})
	return out


## [{id, piece, s, lat, pos}]: none on hills.
static func pads(map: RefCounted) -> Array:
	var out: Array = []
	for p in map.data.pieces:
		var all_pads: Array = []
		for spot: Dictionary in p.pads:
			all_pads.append(spot)
		for feat: Dictionary in p.features:
			if str(feat.get("kind", "")) == "pad":
				all_pads.append(feat)
		for spot: Dictionary in all_pads:
			var s := float(spot.get("at", 0.5)) * float(p.length)
			var lat := float(spot.get("lat", 0.0))
			if map.wave_at(p.index, s):
				push_error("%s has a boost pad on its hills" % p.id)
				continue
			out.append({"id": out.size(), "piece": p.index, "s": s, "lat": lat, "pos": map.surface_point(p.index, s, lat)})
	return out
