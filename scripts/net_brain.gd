extends Node
## Routes one player's input across the network, host-authoritative.
##
## This is the whole reason penguin.gd was made input-driven: the controller and physics are
## identical for everyone, and only the SOURCE of the input changes. A client reads its own
## device and ships the result to the host; the host feeds it into that player's penguin and
## simulates. Nothing in the movement code knows the difference.
##
##   client  --(input)-->  host  --(physics)-->  host  --(state)-->  clients
##
## Inputs are sent unreliably and unordered: a dropped frame of input is worth far less than
## the latency of retransmitting it, and the next packet is along in ~16ms anyway.

## Peer id of the player who controls this penguin. 1 is the host.
@export var controller_peer: int = 1

## Last input received from the controlling client, held on the host between packets so a
## dropped packet coasts on the previous frame rather than stalling the penguin.
var _remote: Dictionary = _blank()
## Buttons are edges, so a press must survive until the host actually consumes it — otherwise
## a jump sent between two host frames is silently dropped.
var _pending_jump: bool = false
var _pending_dive: bool = false
var _pending_slide: bool = false
var _pending_reset: bool = false

func _blank() -> Dictionary:
	return {"move": Vector2.ZERO, "jump": false, "dive": false, "slide": false, "reset": false}

## Called by penguin.gd every physics step.
func poll(_penguin: Node3D, _delta: float) -> Dictionary:
	# No session: behave exactly like a local single-player brain.
	if not multiplayer.has_multiplayer_peer():
		return _read_device()

	var me: int = multiplayer.get_unique_id()
	var host: bool = multiplayer.is_server()

	if host:
		if controller_peer == 1:
			return _read_device()          # the host's own penguin
		return _take_remote()              # a client's penguin, driven by their packets
	# On a client, only our own penguin produces input, and it goes to the host. The penguin
	# itself is frozen here and driven by replicated state, so what we return is irrelevant.
	if controller_peer == me:
		var cmd: Dictionary = _read_device()
		_submit.rpc_id(1, cmd["move"], cmd["jump"], cmd["dive"], cmd["slide"], cmd["reset"])
	return _blank()

func _read_device() -> Dictionary:
	return {
		"move": Input.get_vector("move_left", "move_right", "move_forward", "move_back"),
		"jump": Input.is_action_just_pressed("jump"),
		"dive": Input.is_action_just_pressed("dive"),
		"slide": Input.is_action_just_pressed("slide"),
		"reset": Input.is_action_just_pressed("reset"),
	}

## Consume the buffered remote input, clearing the button edges so each press fires once.
func _take_remote() -> Dictionary:
	var cmd: Dictionary = {
		"move": _remote["move"],
		"jump": _pending_jump,
		"dive": _pending_dive,
		"slide": _pending_slide,
		"reset": _pending_reset,
	}
	_pending_jump = false
	_pending_dive = false
	_pending_slide = false
	_pending_reset = false
	return cmd

## Client -> host. Sent every physics frame, so unreliable/unordered is the right trade.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func _submit(move: Vector2, jump: bool, dive: bool, slide: bool, reset: bool) -> void:
	if not multiplayer.is_server():
		return
	# Only the player this penguin belongs to may drive it — otherwise any peer could puppet
	# anyone else's racer.
	if multiplayer.get_remote_sender_id() != controller_peer:
		return
	_remote["move"] = move
	# OR the edges in rather than overwriting, so a press is never lost between host frames.
	_pending_jump = _pending_jump or jump
	_pending_dive = _pending_dive or dive
	_pending_slide = _pending_slide or slide
	_pending_reset = _pending_reset or reset
