extends Node
## The connection to the Scareathon server's Penguin Slide rooms (/penguins/ws; see
## server/routes/penguins.js and server/penguins/rooms.js in scareathon-v3). WebSocket only,
## so it works the same in a browser. The server keeps the room (a four-letter code, up to
## eight players, public or not) and passes packets between the players.
##
## Packets: byte 0 is a seat (the sender writes who it's for, 255 = everyone else; the
## server rewrites it to who sent it), byte 1 the packet type, then data.
##
## A dropped socket doesn't end anything: the server holds the seat for a while, and this
## reconnects with backoff and takes it back with the token it was given.

const Flags := preload("res://scripts/flags.gd")

signal room_changed            # the roster, the host, the course or our seat changed
signal rooms_listed(rooms: Array)
signal closed(reason: String)  # the room is gone, or we gave up reconnecting
signal failed(message: String)
signal packet(from: int, kind: int, data: PackedByteArray)
signal left(slot: int)         # a player has gone for good
signal away(slot: int)         # a player's connection dropped; their seat is held
signal back(slot: int)
signal reconnected             # our own connection is back

const BROADCAST := 255
const K_JSON := 74  # J
const PATH := "/penguins/ws"
const DEFAULT_SERVER := "https://scareathon-v3-production.up.railway.app"
const GIVE_UP_AFTER := 40.0  # the server holds a seat for 45 s in a race

var ws: WebSocketPeer
var code := ""
var slot := -1
var token := ""
## This machine runs the computer racers and calls the start and the results.
var is_host := false
var host_slot := 0
## [{slot, name, skin, away}]
var players: Array = []
var is_public := false
var course := "bunny"
## A race is under way in the room.
var racing := false
var max_players := 12
var reconnecting := false

var _pending: Array = []
var _was_open := false
var _retry_in := 0.0
var _backoff := 0.5
var _down_for := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## In a room.
func active() -> bool:
	return slot >= 0


func server_name() -> String:
	return Flags.value("server", DEFAULT_SERVER)


func list_rooms() -> void:
	_request({"type": "list"})


func create(player_name: String, skin: String, course_id: String, open: bool) -> void:
	_request({"type": "create", "name": player_name, "skin": skin, "course": course_id, "public": open})


func join(room_code: String, player_name: String, skin: String) -> void:
	_request({"type": "join", "code": room_code, "name": player_name, "skin": skin})


func quick(player_name: String, skin: String) -> void:
	_request({"type": "quick", "name": player_name, "skin": skin})


## Name or colour (anyone); course, public, racing (host).
func set_room(values: Dictionary) -> void:
	var message := values.duplicate()
	message["type"] = "set"
	_send_text(message)


## Leaving on purpose: the seat is freed for good.
func leave() -> void:
	if ws:
		_send_text({"type": "leave"})
		ws.close()
	_reset()


## To one seat, or BROADCAST for everyone else in the room.
func send(to: int, kind: int, data: PackedByteArray) -> void:
	if ws == null or ws.get_ready_state() != WebSocketPeer.STATE_OPEN or reconnecting or slot < 0:
		return
	var out := PackedByteArray([to, kind])
	out.append_array(data)
	ws.send(out, WebSocketPeer.WRITE_MODE_BINARY)


## Small game messages as JSON inside a binary packet.
func send_json(to: int, message: Dictionary) -> void:
	send(to, K_JSON, JSON.stringify(message).to_utf8_buffer())


## Test hook: lose the connection without saying goodbye, as a dead phone would.
func drop() -> void:
	if ws:
		ws.close()


func _url() -> String:
	var base := server_name().trim_suffix("/")
	return base.replace("https://", "wss://").replace("http://", "ws://") + PATH


func _reset() -> void:
	ws = null
	code = ""
	slot = -1
	token = ""
	is_host = false
	players = []
	racing = false
	reconnecting = false
	_was_open = false
	_retry_in = 0.0
	_pending = []


## Sends now if the socket is up, or opens it and sends once it is.
func _request(message: Dictionary) -> void:
	if ws and ws.get_ready_state() == WebSocketPeer.STATE_OPEN and not reconnecting:
		_send_text(message)
		return
	_pending.append(message)
	if ws == null:
		_open()


func _open() -> void:
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 1 << 18
	ws.outbound_buffer_size = 1 << 18
	_was_open = false
	if ws.connect_to_url(_url()) != OK:
		ws = null
		if reconnecting:
			_schedule_retry()
		else:
			_pending = []
			failed.emit("Couldn't reach the race server.")


func _send_text(message: Dictionary) -> void:
	if ws and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(message))


func _schedule_retry() -> void:
	ws = null
	_retry_in = _backoff
	_backoff = minf(_backoff * 2.0, 5.0)


func _give_up(reason: String) -> void:
	_reset()
	closed.emit(reason)


func _process(delta: float) -> void:
	if reconnecting:
		_down_for += delta
		if _down_for > GIVE_UP_AFTER:
			_give_up("lost")
			return
		if ws == null:
			_retry_in -= delta
			if _retry_in <= 0.0:
				_pending = [{"type": "rejoin", "code": code, "token": token}]
				_open()
			return
	if ws == null:
		return
	ws.poll()
	var state := ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _was_open:
			_was_open = true
			for message: Dictionary in _pending:
				_send_text(message)
			_pending = []
		while ws and ws.get_available_packet_count() > 0:
			var data := ws.get_packet()
			if ws.was_string_packet():
				_on_text(data.get_string_from_utf8())
			elif data.size() >= 2:
				packet.emit(data[0], data[1], data.slice(2))
	elif state == WebSocketPeer.STATE_CLOSED:
		if slot >= 0 or reconnecting:
			# we had a seat: go and get it back
			if not reconnecting:
				reconnecting = true
				_down_for = 0.0
				_backoff = 0.5
				room_changed.emit()
			_schedule_retry()
		else:
			var opened := _was_open
			_reset()
			if not opened:
				failed.emit("Couldn't reach the race server.")


func _on_text(text: String) -> void:
	var message: Variant = JSON.parse_string(text)
	if not (message is Dictionary):
		return
	match str(message.get("type")):
		"room":
			var was_down := reconnecting
			code = str(message["code"])
			slot = int(message["slot"])
			token = str(message.get("token", token))
			is_host = bool(message["host"])
			host_slot = int(message.get("host_slot", 0))
			players = message["players"]
			is_public = bool(message.get("public", false))
			course = str(message.get("course", course))
			racing = bool(message.get("racing", false))
			max_players = int(message.get("max", 8))
			reconnecting = false
			room_changed.emit()
			if was_down:
				reconnected.emit()
		"rooms":
			rooms_listed.emit(message.get("rooms", []))
		"left":
			left.emit(int(message["slot"]))
		"away":
			away.emit(int(message["slot"]))
		"back":
			back.emit(int(message["slot"]))
		"closed":
			_give_up(str(message.get("reason", "")))
		"error":
			if str(message.get("code")) == "gone":
				_give_up("gone")
			else:
				failed.emit(str(message.get("message", "Something went wrong.")))


func player(seat: int) -> Dictionary:
	for p: Dictionary in players:
		if int(p["slot"]) == seat:
			return p
	return {}
