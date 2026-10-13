extends CanvasLayer
## Host / join UI, built entirely in code so it needs no scene wiring.
##
## Opens with F1 (and starts open), hides itself once you are in a session, and lists hosts
## found on the local network so joining is usually one click rather than typing an address.

const PANEL_WIDTH: int = 420

var _net: Node = null
var _root: PanelContainer
var _name_edit: LineEdit
var _ip_edit: LineEdit
var _status: Label
var _host_list: VBoxContainer
var _roster: Label
var _refresh_timer: float = 0.0

func _ready() -> void:
	layer = 10
	_net = get_node_or_null(^"/root/Net")
	_build_ui()
	if _net == null:
		_status.text = "Network autoload missing."
		return
	_net.session_started.connect(_on_session_started)
	_net.session_ended.connect(_on_session_ended)
	_net.roster_changed.connect(_refresh_roster)
	_net.connection_failed.connect(func(reason: String) -> void: _status.text = reason)
	_net.start_browsing()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == KEY_F1:
		_toggle()
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if not _root.visible or _net == null:
		return
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = 0.5
		_refresh_hosts()

func _toggle() -> void:
	_root.visible = not _root.visible
	# The chase camera holds the mouse captured; give it back while the lobby is up.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _root.visible else Input.MOUSE_MODE_CAPTURED
	if _root.visible and _net != null:
		_net.start_browsing()

# --- UI ------------------------------------------------------------------------

func _build_ui() -> void:
	_root = PanelContainer.new()
	_root.set_anchors_preset(Control.PRESET_CENTER)
	_root.position = Vector2(40, 40)
	_root.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	add_child(_root)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_root.add_child(col)

	col.add_child(_heading("Multiplayer   (F1 to toggle)"))

	var name_row := HBoxContainer.new()
	name_row.add_child(_label("Name"))
	_name_edit = LineEdit.new()
	_name_edit.text = "Penguin"
	_name_edit.custom_minimum_size = Vector2(220, 0)
	name_row.add_child(_name_edit)
	col.add_child(name_row)

	var host_btn := Button.new()
	host_btn.text = "Host a game"
	host_btn.pressed.connect(_on_host_pressed)
	col.add_child(host_btn)

	col.add_child(_heading("Games on this network"))
	_host_list = VBoxContainer.new()
	col.add_child(_host_list)

	var ip_row := HBoxContainer.new()
	ip_row.add_child(_label("or IP"))
	_ip_edit = LineEdit.new()
	_ip_edit.text = "127.0.0.1"
	_ip_edit.custom_minimum_size = Vector2(180, 0)
	ip_row.add_child(_ip_edit)
	var join_btn := Button.new()
	join_btn.text = "Join"
	join_btn.pressed.connect(func() -> void: _join(_ip_edit.text))
	ip_row.add_child(join_btn)
	col.add_child(ip_row)

	var leave_btn := Button.new()
	leave_btn.text = "Leave session"
	leave_btn.pressed.connect(func() -> void:
		if _net != null:
			_net.leave())
	col.add_child(leave_btn)

	col.add_child(_heading("Players"))
	_roster = _label("(not connected)")
	col.add_child(_roster)

	_status = _label("")
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(PANEL_WIDTH - 20, 0)
	col.add_child(_status)

func _heading(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 18)
	return l

func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l

# --- Actions -------------------------------------------------------------------

func _on_host_pressed() -> void:
	if _net == null:
		return
	_status.text = ""
	if _net.host_game(_name_edit.text):
		_status.text = "Hosting on UDP %d.
This machine: %s
Same network: they click your game above.
Over the internet: they need your PUBLIC IP (or a Tailscale/VPN address), and UDP %d must reach you." % [_net.DEFAULT_PORT, _local_addresses(), _net.DEFAULT_PORT]

func _join(address: String) -> void:
	if _net == null:
		return
	_status.text = "Connecting to %s..." % address
	_net.join_game(address.strip_edges(), _name_edit.text)

## Addresses this machine can be reached on. Covers LAN and any VPN adapter (Tailscale hands
## out 100.x, which is usually the easiest way to play with someone remote), but NOT the public
## IP -- that only the router knows.
func _local_addresses() -> String:
	var out: PackedStringArray = []
	for a in IP.get_local_addresses():
		var s := str(a)
		# IPv4 only, and skip loopback plus Windows link-local autoconfig noise.
		if s.contains(":") or s.begins_with("127.") or s.begins_with("169.254."):
			continue
		out.append(s)
	if out.is_empty():
		return "(none found)"
	return ", ".join(out)

func _refresh_hosts() -> void:
	for c in _host_list.get_children():
		c.queue_free()
	var hosts: Array = _net.get_found_hosts()
	if hosts.is_empty():
		_host_list.add_child(_label("  (searching...)"))
		return
	for h in hosts:
		var btn := Button.new()
		btn.text = "  %s   %d/%d   %s" % [
			str(h.get("name", "?")), int(h.get("players", 0)),
			int(h.get("max", 0)), str(h.get("address", ""))]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var addr: String = str(h.get("address", ""))
		btn.pressed.connect(func() -> void: _join(addr))
		_host_list.add_child(btn)

func _refresh_roster() -> void:
	if _net == null:
		return
	if not _net.active:
		_roster.text = "(not connected)"
		return
	var lines: PackedStringArray = []
	for id in _net.players:
		var tag: String = " (host)" if int(id) == 1 else ""
		var me: String = "  <- you" if int(id) == multiplayer.get_unique_id() else ""
		lines.append("  %s%s%s" % [str(_net.players[id]), tag, me])
	_roster.text = "\n".join(lines)

func _on_session_started(_is_host: bool) -> void:
	_refresh_roster()
	# Drop straight into the game; F1 brings the panel back.
	_root.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _net != null:
		_net.stop_browsing()

func _on_session_ended() -> void:
	_refresh_roster()
	_status.text = "Session ended."
	_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _net != null:
		_net.start_browsing()
