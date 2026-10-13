extends Node
## Session management: hosting, joining, and finding games on the local network.
##
## Autoloaded as `Net`. Any player can host — Godot's high-level multiplayer is host-as-server,
## so the host is simply the peer with id 1 and also plays.
##
## TRANSPORT IS DELIBERATELY ISOLATED. Everything outside `_make_server_peer` /
## `_make_client_peer` uses only the transport-agnostic high-level API (spawners, synchronizers,
## RPCs), so supporting browsers later means swapping those two functions for WebSocket or
## WebRTC and changing nothing else. Note ENet cannot work in a web export at all — browsers
## have no raw UDP — and LAN discovery below is likewise desktop-only.

signal session_started(is_host: bool)
signal session_ended
signal peer_joined(id: int)
signal peer_left(id: int)
signal roster_changed
signal connection_failed(reason: String)

## Set true to print session events. Handy for headless two-instance testing.
@export var verbose: bool = false

const DEFAULT_PORT: int = 27015
## Separate port for the discovery beacon, so it never clashes with game traffic.
const DISCOVERY_PORT: int = 27016
const MAX_PLAYERS: int = 8
## Hosts announce themselves this often, in seconds.
const BEACON_INTERVAL: float = 1.0
## A discovered host disappears from the list this long after its last beacon.
const BEACON_TIMEOUT: float = 3.5

## peer id -> display name. Mirrored on every peer so the roster can be drawn anywhere.
var players: Dictionary = {}
var local_name: String = "Penguin"
var is_host: bool = false
var active: bool = false

var _beacon: PacketPeerUDP = null
var _listener: PacketPeerUDP = null
var _beacon_timer: float = 0.0
## Advertised host address -> {name, port, players, max, last_seen}
var _found: Dictionary = {}

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	# Quick playtesting: `godot -- --host` / `godot -- --join 10.0.0.5` skips the lobby, which
	# also makes a two-instance smoke test scriptable.
	_autostart.call_deferred()

func _autostart() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	verbose = args.has("--verbose")
	for i in args.size():
		match args[i]:
			"--host":
				host_game(_arg_or(args, i + 1, "Host"))
				return
			"--join":
				join_game(_arg_or(args, i + 1, "127.0.0.1"), _arg_or(args, i + 2, "Guest"))
				return

func _log(msg: String) -> void:
	if verbose:
		print("[net] ", msg)

func _arg_or(args: PackedStringArray, i: int, fallback: String) -> String:
	if i < args.size() and not args[i].begins_with("--"):
		return args[i]
	return fallback

func _process(delta: float) -> void:
	_pump_beacon(delta)
	_pump_listener()

# --- Session -------------------------------------------------------------------

func host_game(player_name: String, port: int = DEFAULT_PORT) -> bool:
	local_name = player_name
	var peer := _make_server_peer(port)
	if peer == null:
		return false
	multiplayer.multiplayer_peer = peer
	is_host = true
	active = true
	players = {1: player_name}
	_start_beacon(port)
	_log("hosting on port %d as '%s'" % [port, player_name])
	roster_changed.emit()
	session_started.emit(true)
	return true

func join_game(address: String, player_name: String, port: int = DEFAULT_PORT) -> bool:
	local_name = player_name
	var peer := _make_client_peer(address, port)
	if peer == null:
		return false
	multiplayer.multiplayer_peer = peer
	is_host = false
	active = true
	players.clear()
	return true

func leave() -> void:
	if not active:
		return
	_stop_beacon()
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	active = false
	is_host = false
	players.clear()
	roster_changed.emit()
	session_ended.emit()

## Transport seam #1. Swap for WebSocketMultiplayerPeer / WebRTCMultiplayerPeer to support
## other targets; nothing else in the project needs to change.
func _make_server_peer(port: int) -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	var err: int = peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		connection_failed.emit("Could not host on port %d (error %d). Is it already in use?" % [port, err])
		return null
	return peer

## Transport seam #2.
func _make_client_peer(address: String, port: int) -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	var err: int = peer.create_client(address, port)
	if err != OK:
		connection_failed.emit("Could not reach %s:%d (error %d)." % [address, port, err])
		return null
	return peer

# --- Roster --------------------------------------------------------------------

func _on_peer_connected(id: int) -> void:
	if not is_host:
		return
	# The host owns the roster. Send the newcomer the current list, then tell everyone about it.
	_push_roster.rpc_id(id, players)
	peer_joined.emit(id)

func _on_peer_disconnected(id: int) -> void:
	if players.has(id):
		players.erase(id)
	roster_changed.emit()
	peer_left.emit(id)
	if is_host:
		_push_roster.rpc(players)

func _on_connected() -> void:
	# We are a client and the handshake succeeded: introduce ourselves to the host.
	_log("connected to host as peer %d" % multiplayer.get_unique_id())
	_register_player.rpc_id(1, local_name)
	session_started.emit(false)

func _on_connection_failed() -> void:
	multiplayer.multiplayer_peer = null
	active = false
	connection_failed.emit("Connection refused or timed out.")

func _on_server_disconnected() -> void:
	multiplayer.multiplayer_peer = null
	active = false
	is_host = false
	players.clear()
	roster_changed.emit()
	session_ended.emit()

## Client -> host. `any_peer` because it is by definition called by someone who is not the host.
@rpc("any_peer", "call_remote", "reliable")
func _register_player(player_name: String) -> void:
	if not is_host:
		return
	var id: int = multiplayer.get_remote_sender_id()
	players[id] = player_name
	_log("player %d joined: %s (roster now %d)" % [id, player_name, players.size() + 0])
	roster_changed.emit()
	_push_roster.rpc(players)

## Host -> everyone. The host's copy is the only one that is ever authoritative.
@rpc("authority", "call_remote", "reliable")
func _push_roster(roster: Dictionary) -> void:
	players = roster
	roster_changed.emit()

# --- LAN discovery (desktop only; browsers cannot broadcast UDP) ----------------

func _start_beacon(port: int) -> void:
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	_beacon.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	_beacon_timer = 0.0

func _stop_beacon() -> void:
	if _beacon != null:
		_beacon.close()
		_beacon = null

func _pump_beacon(delta: float) -> void:
	if _beacon == null or not is_host:
		return
	_beacon_timer -= delta
	if _beacon_timer > 0.0:
		return
	_beacon_timer = BEACON_INTERVAL
	var payload := JSON.stringify({
		"game": "penguin-slide",
		"name": local_name,
		"port": DEFAULT_PORT,
		"players": players.size(),
		"max": MAX_PLAYERS,
	})
	_beacon.put_packet(payload.to_utf8_buffer())

## Start listening for hosts advertising on this network.
func start_browsing() -> void:
	if _listener != null:
		return
	_listener = PacketPeerUDP.new()
	_listener.bind(DISCOVERY_PORT)
	_found.clear()

func stop_browsing() -> void:
	if _listener != null:
		_listener.close()
		_listener = null
	_found.clear()

func _pump_listener() -> void:
	if _listener == null:
		return
	while _listener.get_available_packet_count() > 0:
		var raw: String = _listener.get_packet().get_string_from_utf8()
		var ip: String = _listener.get_packet_ip()
		var data: Variant = JSON.parse_string(raw)
		# Ignore anything that isn't one of our beacons — the port could be shared.
		if not (data is Dictionary) or data.get("game", "") != "penguin-slide":
			continue
		data["address"] = ip
		data["last_seen"] = Time.get_ticks_msec()
		_found[ip] = data
	# Drop hosts that have gone quiet.
	var now: int = Time.get_ticks_msec()
	for ip in _found.keys():
		if now - int(_found[ip]["last_seen"]) > int(BEACON_TIMEOUT * 1000.0):
			_found.erase(ip)

## Hosts seen on the local network, freshest data first.
func get_found_hosts() -> Array:
	return _found.values()
