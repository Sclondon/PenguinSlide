extends RefCounted
## What the UI may show. Turn each one on once the game itself has it and it works.

## The kinds of penguin to choose from. With only one, the wardrobe has no row for them.
const KINDS: Array[String] = ["ours", "emperor", "magellanic", "macaroni", "chinstrap", "adelie", "little_blue", "king", "royal"]
## The title's button (for a Grand Prix on your own; the trophy is still a stand-in).
const GRAND_PRIX := true
## Whether these items are in the game: in bubbles, and on the button.
const JELLIES := true
const SHARK := true


static func item_shown(id: String) -> bool:
	if id.begins_with("jelly"):
		return JELLIES
	return SHARK if id == "shark" else id != ""
