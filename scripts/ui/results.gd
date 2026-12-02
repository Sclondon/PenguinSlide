extends "res://scripts/ui/screen.gd"
## Who finished where. set_results({rows: [{name, look, time (seconds, or -1), me}],
##   alone: bool, host: bool}). The next course is only for a race on your own. Home (or leaving the room) is `back`.

const Row := preload("res://scripts/ui/row.gd")

signal again_pressed
signal lobby_pressed
signal next_pressed

var again: UiButton
var lobby: UiButton
var next: UiButton
var leave: UiButton
var wait: Plate

var _rows: Array[Row] = []
var _count := 8
var _alone := true
var _host := true


func build() -> void:
	for n in 12:
		var row := Row.new()
		row.still()
		add_child(row)
		_rows.append(row)
	again = button("wide_b", "i_again", func() -> void: again_pressed.emit())
	again.icon_size = 0.62
	again.label = "AGAIN"
	again.label_size = 14.0
	lobby = button("wide_a", "i_friends", func() -> void: lobby_pressed.emit())
	lobby.icon_size = 0.64
	lobby.label = "LOBBY"
	lobby.label_size = 14.0
	next = button("block_c", "i_next", func() -> void: next_pressed.emit())
	next.icon_size = 0.58
	next.label = "NEXT"
	next.label_size = 13.0
	leave = button("block_d", "i_home", func() -> void: back.emit())
	leave.icon_size = 0.62
	leave.label = "HOME"
	leave.label_size = 13.0
	wait = Plate.new()
	wait.board = "row_a"
	wait.icon = "i_bubble"
	wait.icon_size = 0.72
	add_child(wait)
	first = again


func set_results(data: Dictionary) -> void:
	var rows: Array = data["rows"]
	_count = mini(rows.size(), _rows.size())
	for n in _rows.size():
		_rows[n].visible = n < _count
		if n < _count:
			var time := float(rows[n].get("time", -1.0))
			_rows[n].fill({"lead": n + 1, "name": rows[n]["name"], "look": rows[n].get("look", {}), "me": rows[n].get("me", false),
					"side_text": Kit.clock(time), "icons": [] if time >= 0.0 else ["i_cross"], "dark": true})
	_alone = data.get("alone", true)
	_host = data.get("host", true)
	again.visible = _alone or _host
	lobby.visible = not _alone and _host
	next.visible = _alone
	wait.visible = not again.visible
	leave.icon = "i_home" if _alone else "i_leave"
	first = again if again.visible else leave
	measure()


func arrange() -> void:
	var x := area.position.x
	var y := area.position.y
	if wide:
		var left := area.size.x * 0.64
		var tall := minf(58.0, area.size.y / _count)
		for n in _rows.size():
			place(_rows[n], x, y + (area.size.y - tall * _count) * 0.5 + n * tall, left, tall - 2.0)
		var middle := (x + left + area.end.x) * 0.5
		var across := minf(140.0, area.end.x - x - left - 16.0)
		var shown: Array = [again, next, lobby, leave].filter(func(part: Control) -> bool: return part.visible)
		if wait.visible:
			shown = [wait, leave]
		var step := minf(106.0, area.size.y / shown.size())
		var top := y + (area.size.y - step * shown.size()) * 0.5
		for n in shown.size():
			place(shown[n], middle - across * 0.5, top + n * step, across, minf(92.0, step - 8.0) if shown[n] != wait else 60.0)
		return
	var low := area.end.y - 92.0
	var tall := minf(64.0, (low - y - 22.0) / 8.0)
	var top := y + maxf(6.0, (low - y - tall * _count) * 0.4)
	for n in _rows.size():
		place(_rows[n], x, top + n * tall, area.size.x, tall - 3.0)
	var middle := whole.x * 0.5
	if wait.visible:
		place(wait, middle - 140, low + 12, 180, 62)
		place(leave, middle + 56, low, 84, 84)
	elif lobby.visible:
		place(again, x, low, 126, 84)
		place(lobby, x + 132, low, 126, 84)
		place(leave, area.end.x - 84, low, 84, 84)
	else:
		place(again, x + 4, low, 140, 84)
		place(next, x + 156, low, 84, 84)
		place(leave, area.end.x - 88, low, 84, 84)
