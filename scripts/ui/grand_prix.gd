extends "res://scripts/ui/screen.gd"
## The Grand Prix: points after each race, then the top three at the end.
##
## set_standings({race, races, rows: [{name, look, me, points, total, was}]}), in the new
## order. `was` is where each one was before (0 is first), and the rows slide from there.
## set_podium([{name, look, model: a dressed penguin}, ...]), first place first.
## set_can_go(false) hides the one button for people who wait for the host.

const Row := preload("res://scripts/ui/row.gd")
const Stage := preload("res://scripts/ui/stage.gd")
const SLIDE := 0.24

signal next_pressed

var next: UiButton
var leave: UiButton
var race_plate: Plate
var wait: Plate

var _rows: Array[Row] = []
var _from: Array = []
var _slide := 1.0
var _count := 0
var _podium: Array = []
var _stages: Array[Stage] = []
var _names: Array[Plate] = []
## Where each block's top is, for drawing: {x, y, w, h} in points.
var _blocks: Array[Rect2] = []
var _trophy := Rect2()


func build() -> void:
	race_plate = Plate.new()
	race_plate.board = "lap"
	race_plate.long = false
	race_plate.number_size = 0.6
	race_plate.number_move = Vector2(-4, -1)
	add_child(race_plate)
	for n in 8:
		var row := Row.new()
		row.still()
		add_child(row)
		_rows.append(row)
	for n in 3:
		var stage := Stage.new()
		add_child(stage)
		_stages.append(stage)
		var plate := Plate.new()
		plate.board = "row_c" if n == 0 else "row_b"
		plate.text_size = 19.0
		plate.text_pad = Vector2(8, 8)
		add_child(plate)
		_names.append(plate)
	next = button("block_a", "i_next", func() -> void: next_pressed.emit())
	next.icon_size = 0.7
	leave = button("block_b", "i_leave", func() -> void: back.emit())
	leave.icon_size = 0.66
	leave.visible = false
	wait = Plate.new()
	wait.board = "row_a"
	wait.icon = "i_bubble"
	wait.icon_size = 0.72
	wait.visible = false
	add_child(wait)
	first = next
	set_process(false)


func set_standings(data: Dictionary) -> void:
	_podium = []
	var rows: Array = data["rows"]
	_count = mini(rows.size(), _rows.size())
	race_plate.set_number("%d/%d" % [int(data["race"]), int(data["races"])])
	_from = []
	for n in _count:
		var row: Dictionary = rows[n]
		_rows[n].fill({"lead": n + 1, "name": row["name"], "look": row.get("look", {}), "me": row.get("me", false),
				"side_text": "+%d" % int(row["points"]), "side_number": str(int(row["total"])), "dark": true})
		_from.append(int(row.get("was", n)))
	_slide = 0.0
	set_process(true)
	_pick_parts()


func set_podium(three: Array) -> void:
	_podium = three
	_count = 0
	for n in mini(3, three.size()):
		_names[n].set_text(str(three[n]["name"]))
		if three[n].get("model") != null:
			_stages[n].set_model(three[n]["model"])
	_pick_parts()


func set_can_go(on: bool, show_leave := false) -> void:
	next.visible = on
	wait.visible = not on
	leave.visible = show_leave
	first = next if on else (leave if show_leave else null)


func _pick_parts() -> void:
	race_plate.visible = _podium.is_empty()
	for n in _rows.size():
		_rows[n].visible = n < _count
	for n in 3:
		_stages[n].visible = n < _podium.size()
		_names[n].visible = n < _podium.size()
	next.icon = "i_next" if _podium.is_empty() else "i_tick"
	measure()


func _process(delta: float) -> void:
	_slide = move_toward(_slide, 1.0, delta / SLIDE)
	if _slide >= 1.0:
		set_process(false)
	_put_rows()


func _put_rows() -> void:
	var x := area.position.x + (area.size.x * 0.1 if wide else 0.0)
	var across := area.size.x * (0.68 if wide else 1.0)
	var y := area.position.y + (0.0 if wide else 54.0)
	var room := area.size.y if wide else area.size.y - 54.0 - 88.0
	var tall := minf(64.0, room / 8.0)
	if not wide:
		y += maxf(0.0, (room - tall * _count) * 0.35)
	var part := 1.0 - (1.0 - _slide) * (1.0 - _slide)
	for n in _count:
		var spot := lerpf(float(_from[n]), float(n), part)
		place(_rows[n], x, y + spot * tall, across, tall - 2.0)


func arrange() -> void:
	if next == null:
		return
	place(leave, area.position.x, area.position.y, 64, 64)
	if wide:
		place(race_plate, area.end.x - 100, area.position.y + 4, 96, 44)
		place(next, area.end.x - 92, area.end.y - 88, 88, 84)
		place(wait, area.end.x - 150, area.end.y - 70, 150, 60)
	else:
		place(race_plate, whole.x * 0.5 - 48, area.position.y + 4, 96, 44)
		place(next, whole.x * 0.5 - 44, area.end.y - 84, 88, 84)
		place(wait, whole.x * 0.5 - 90, area.end.y - 72, 180, 62)
	if _podium.is_empty():
		_put_rows()
	else:
		_put_podium()
	queue_redraw()


func _put_podium() -> void:
	var across := minf(118.0, area.size.x / 3.0)
	var floor_y := area.end.y - (44.0 if wide else 146.0)
	var lift := 1.0 if not wide else 0.72
	_blocks = []
	for n in mini(3, _podium.size()):
		# second, first, third from left to right
		var x: float = whole.x * 0.5 + [0.0, -across, across][n]
		var tall: float = [168.0, 118.0, 84.0][n] * lift
		var block := Rect2(x - across * 0.5, floor_y - tall, across, tall)
		_blocks.append(block)
		var high := minf(across * 1.62, block.position.y - area.position.y + 8.0)
		place(_stages[n], x - across * 0.62, block.position.y - high + 8.0, across * 1.24, high)
		place(_names[n], x - across * 0.5, floor_y + 2.0, across, 40)
	var top := _blocks[0]
	# on the winner's block, or beside them all where the blocks are short
	_trophy = Rect2(top.get_center().x - 34.0, top.end.y - 78.0, 68.0, 74.0)
	if wide:
		_trophy = Rect2(whole.x * 0.5 - across * 2.6, floor_y - 108.0, 100.0, 108.0)


func _draw() -> void:
	if _podium.is_empty():
		return
	for n in _blocks.size():
		var block := _blocks[n]
		var box := Rect2(block.position * u, block.size * u)
		var p: Array = Kit.Atlas.PIECES["ice_block"]
		# blocks of ice stacked up, each about as tall as the picture
		var layers := maxi(1, int(round(block.size.y / (block.size.x * 0.72))))
		for k in layers:
			var each := box.size.y / layers
			draw_texture_rect_region(Kit.PAGES[p[0]], Rect2(box.position.x, box.position.y + each * k, box.size.x, each),
					Rect2(p[1], p[2], p[3], p[4]))
		Kit.place(self, n + 1, Vector2(box.get_center().x, box.position.y + 32.0 * u), 48.0 * u)
		Kit.snow_on(self, box.position.x + box.size.x * 0.5, box.position.y + 4.0 * u, box.size.x * 0.86, u)
	Kit.fit(self, "trophy", Rect2(_trophy.position * u, _trophy.size * u))
