extends Node
## Bridges the network session to this level: spawns a penguin per player when a session
## starts, and puts the level back to single-player when it ends.
##
## Spawning goes through a MultiplayerSpawner with a custom spawn function, so the host calls
## `spawn()` once and every client builds the identical node — including which peer controls
## it, which has to be known at construction time for input routing and camera ownership.

## Penguin variant carrying a net_brain — the networked player.
@export var player_scene: PackedScene
## Where spawned players are parented. Must match the spawner's spawn_path.
@export var players_root_path: NodePath = ^"../Players"
@export var spawner_path: NodePath = ^"../PlayerSpawner"
## The scene-placed single-player penguin, stood down while a session is running.
@export var solo_penguin_path: NodePath = ^"../Penguin"
## Spawn positions are laid out along this line, starting at the solo penguin's position.
@export var spawn_spacing: Vector3 = Vector3(4.5, 0.0, 0.0)

## Resolved from the paths above in _ready. Node-typed exports are NOT reliably resolved from
## hand-written NodePath values in a .tscn, so the paths are exported and looked up explicitly.
var players_root: Node3D = null
var spawner: MultiplayerSpawner = null
var solo_penguin: Node3D = null
var _net: Node = null
var _slots: Dictionary = {}  # peer id -> slot index
var _next_slot: int = 0

func _ready() -> void:
	players_root = get_node_or_null(players_root_path) as Node3D
	spawner = get_node_or_null(spawner_path) as MultiplayerSpawner
	solo_penguin = get_node_or_null(solo_penguin_path) as Node3D
	if spawner != null:
		spawner.spawn_function = _build_player
	var net: Node = get_node_or_null(^"/root/Net")
	_net = net
	if net == null:
		return
	net.session_started.connect(_on_session_started)
	net.session_ended.connect(_on_session_ended)
	net.peer_joined.connect(_on_peer_joined)
	net.peer_left.connect(_on_peer_left)

func _on_session_started(is_host: bool) -> void:
	_set_solo_active(false)
	_slots.clear()
	_next_slot = 0
	if is_host:
		# The host plays too, and is always peer 1.
		_spawn_for(1)

func _on_session_ended() -> void:
	if players_root != null:
		for c in players_root.get_children():
			c.queue_free()
	_slots.clear()
	_next_slot = 0
	_set_solo_active(true)

func _on_peer_joined(id: int) -> void:
	# Only the host spawns; the spawner replicates the result to everyone.
	if multiplayer.is_server():
		_spawn_for(id)

func _on_peer_left(id: int) -> void:
	if not multiplayer.is_server() or players_root == null:
		return
	var node: Node = players_root.get_node_or_null(NodePath(_player_name(id)))
	if node != null:
		node.queue_free()
	_slots.erase(id)

func _spawn_for(peer: int) -> void:
	if spawner == null or players_root == null:
		return
	if players_root.has_node(NodePath(_player_name(peer))):
		return
	var slot: int = _next_slot
	_next_slot += 1
	_slots[peer] = slot
	spawner.spawn({"peer": peer, "slot": slot})

## Runs on EVERY peer (the host through spawn(), clients through replication), so it must be
## deterministic and depend only on the data passed in.
func _build_player(data: Variant) -> Node:
	var info: Dictionary = data as Dictionary
	var peer: int = int(info.get("peer", 1))
	var slot: int = int(info.get("slot", 0))

	var penguin: Node3D = player_scene.instantiate() as Node3D
	penguin.name = _player_name(peer)

	# Tell the brain which player owns this penguin. This drives both input routing and, on
	# each machine, whether the camera attaches — so it must be set before the node is ready.
	var brain: Node = penguin.get_node_or_null(^"Brain")
	if brain != null:
		brain.set(&"controller_peer", peer)

	var base: Vector3 = solo_penguin.global_position if solo_penguin != null else Vector3.ZERO
	penguin.position = base + spawn_spacing * float(slot)
	return penguin

func _player_name(peer: int) -> String:
	return "Player_%d" % peer

## Park the single-player penguin while a session owns the level: hidden, not simulating, and
## not colliding, so it can't shove the networked racers around from where it sits.
func _set_solo_active(on: bool) -> void:
	if solo_penguin == null:
		return
	solo_penguin.visible = on
	solo_penguin.set_physics_process(on)
	solo_penguin.set_process(on)
	if solo_penguin is CollisionObject3D:
		(solo_penguin as CollisionObject3D).process_mode = \
			Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
