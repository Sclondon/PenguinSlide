extends RefCounted
## What the UI may show. Turn each one on once the game itself has it and it works.

## The kinds of penguin to choose from. With only one, the wardrobe has no row for them.
## The others: "emperor", "magellanic", "macaroni", "chinstrap".
const KINDS: Array[String] = ["ours"]
## The title's button. Its screens are in scripts/ui/grand_prix.gd, but nothing opens them
## yet, and the trophy there is still a stand-in.
const GRAND_PRIX := false
## Whether these items' buttons show if a racer has one. Nothing gives them out yet: the
## game has to add them to items.gd first. Then hud.gd has to send what their buttons need
## (see "Items" in scripts/ui/README.md).
const JELLIES := false
const SHARK := false


static func item_shown(id: String) -> bool:
	if id.begins_with("jelly"):
		return JELLIES
	return SHARK if id == "shark" else id != ""
