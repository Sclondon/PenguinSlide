extends "res://scripts/ui/screen.gd"
## Leaderboard / personal best times across every course.
## set_entries([{name: String, best: float}]) where best < 0 means no record yet.

const Row := preload("res://scripts/ui/row.gd")
const Sign := preload("res://scripts/ui/sign.gd")

const PER_PAGE := 6

var leave: UiButton
var header: Sign
var prev_btn: UiButton
var next_btn: UiButton
var page_plate: Plate

var _rows: Array[Row] = []
var _entries: Array = []
var _page := 0


func build() -> void:
	leave = back_button()
	leave.label = "BACK"
	leave.label_size = 13.0
	header = Sign.new()
	header.art = "plate"
	header.cords = [0.2, 0.8]
	header.cord_up = 24.0
	header.text = "LEADERBOARD"
	header.text_size = 24.0
	add_child(header)
	for n in PER_PAGE:
		var row := Row.new()
		row.still()
		add_child(row)
		_rows.append(row)
	prev_btn = button("block_c", "", func() -> void: _turn_page(-1))
	prev_btn.label = "PREV"
	prev_btn.label_size = 15.0
	next_btn = button("block_c", "", func() -> void: _turn_page(1))
	next_btn.label = "NEXT"
	next_btn.label_size = 15.0
	page_plate = Plate.new()
	page_plate.board = "row_b"
	page_plate.text_size = 18.0
	add_child(page_plate)
	first = leave


func set_entries(entries: Array) -> void:
	_entries = entries
	_page = clampi(_page, 0, maxi(0, _pages() - 1))
	_fill_page()
	measure()


func _pages() -> int:
	return maxi(1, int(ceil(float(_entries.size()) / float(PER_PAGE))))


func _turn_page(by: int) -> void:
	_page = posmod(_page + by, _pages())
	_fill_page()


func _fill_page() -> void:
	var start := _page * PER_PAGE
	for n in PER_PAGE:
		var idx := start + n
		_rows[n].visible = idx < _entries.size()
		if idx < _entries.size():
			var item: Dictionary = _entries[idx]
			var best := float(item.get("best", -1.0))
			_rows[n].fill({
				"lead": idx + 1,
				"name": str(item.get("name", "")),
				"side_text": Kit.clock(best) if best >= 0.0 else "--:--.--",
				"dark": true,
			})
	var total := _pages()
	prev_btn.visible = total > 1
	next_btn.visible = total > 1
	page_plate.visible = total > 1
	page_plate.set_text("PAGE %d / %d" % [_page + 1, total])


func arrange() -> void:
	var x := area.position.x
	var y := area.position.y
	place(leave, x, y, 78, 62)
	var head_w := minf(260.0, area.size.x - 94.0)
	place(header, x + (area.size.x - head_w) * 0.5 + 24.0, y + 4.0, head_w, 54)
	var list_top := y + 74.0
	var foot_h := 62.0 if _pages() > 1 else 8.0
	var avail := area.end.y - list_top - foot_h - 8.0
	var each := minf(64.0, avail / float(PER_PAGE))
	var list_w := minf(560.0, area.size.x)
	var list_x := x + (area.size.x - list_w) * 0.5
	for n in PER_PAGE:
		place(_rows[n], list_x, list_top + n * each, list_w, each - 4.0)
	if _pages() > 1:
		var fy := area.end.y - 58.0
		var mid := whole.x * 0.5
		place(prev_btn, mid - 156.0, fy, 92, 54)
		place(page_plate, mid - 58.0, fy + 4.0, 116, 46)
		place(next_btn, mid + 64.0, fy, 92, 54)
