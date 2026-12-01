extends Node
## A dummy racer on the dev page: it stands still, follows the track at a set speed, or stays
## beside the player. dev_mode.gd carries it along the ground, and lets go of it while it is
## hit, launched or knocked over, so hits on it are real ones.

## "still", "follow" or "beside".
var mode := "still"


## What race.gd asks of every computer racer.
func pace() -> float:
	return 1.0


func catch_up() -> float:
	return 0.0


func poll(penguin: Node3D, _delta: float) -> Dictionary:
	return {"stick": Vector2.ZERO, "view": penguin.track_forward, "action": false, "throw": false, "hold": true}
