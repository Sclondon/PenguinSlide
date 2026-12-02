extends "res://scripts/ui/screen.gd"
## Home screen: the sign, your 3D penguin, and strictly 3 labeled buttons:
## PLAY (opens the rooms/play hub), LEADERBOARD, and EDIT PENGUIN (shows your penguin instead of a sweater).

const Sign := preload("res://scripts/ui/sign.gd")
const Stage := preload("res://scripts/ui/stage.gd")

signal play_pressed
signal leaderboard_pressed
signal wardrobe_pressed

var sign: Sign
var stage: Stage
var ledge: Plate
var name_sign: Plate
var play: UiButton
var leaderboard: UiButton
var wardrobe: UiButton

var _look := {"kind": "ours", "colour": 0, "head": "", "body": ""}


func build() -> void:
	ledge = Plate.new()
	ledge.board = "ledge"
	ledge.long = false
	add_child(ledge)
	stage = Stage.new()
	stage.snug = true
	stage.framed.connect(_put_ledge)
	add_child(stage)
	sign = Sign.new()
	sign.snow_marks = [Vector3(0.33, 0.045, 0.5), Vector3(0.87, 0.5, 0.2)]
	add_child(sign)

	play = button("play", "i_play", func() -> void: play_pressed.emit())
	play.icon_size = 0.54
	play.icon_move = Vector2(8, 0)
	play.label = "PLAY"
	play.label_size = 20.0
	play.loop_room = 2.0
	play.snowy = true
	play.snow_at = Vector3(0.62, 0.09, 0.40)

	leaderboard = button("wide_a", "i_cup", func() -> void: leaderboard_pressed.emit())
	leaderboard.icon_size = 0.72
	leaderboard.label = "LEADERBOARD"
	leaderboard.label_size = 14.0
	leaderboard.snowy = true
	leaderboard.snow_at = Vector3(0.5, 0.10, 0.82)

	wardrobe = button("wide_b", "", func() -> void: wardrobe_pressed.emit())
	wardrobe.paint = _paint_penguin_button
	wardrobe.label = "PENGUIN"
	wardrobe.label_size = 14.0
	wardrobe.snowy = true
	wardrobe.snow_at = Vector3(0.5, 0.10, 0.82)

	name_sign = Plate.new()
	name_sign.board = "shelf"
	name_sign.text_size = 20.0
	name_sign.text_pad = Vector2(12, 12)
	name_sign.text_color = Kit.PALE
	name_sign.text_edge = Kit.DARK
	add_child(name_sign)
	set_player_name("")
	first = play


func set_player_name(now: String) -> void:
	name_sign.set_text(now.strip_edges() if now.strip_edges() != "" else "Guest")
	_put_ledge()


func set_look(look: Dictionary) -> void:
	_look = look.duplicate()
	if wardrobe != null:
		wardrobe.queue_redraw()


func _paint_penguin_button(on: UiButton) -> void:
	var side := minf(on.size.x, on.size.y) * 0.52
	Kit.face(on, _look, Vector2(0.0, -9.0 * u), side, Kit.PALE)


func arrange() -> void:
	var middle := whole.x * 0.5
	if wide:
		var left := area.size.x * 0.37
		var k := minf(1.0, left / 340.0)
		var sign_top := maxf(area.position.y, whole.y * 0.09)
		place(sign, area.position.x, sign_top, 340 * k, 206 * k)
		sign.cord_up = sign_top + 10.0
		var col_w := 236.0
		var right := area.end.x - col_w
		place(stage, area.position.x + left - 10, area.position.y + 2, right - area.position.x - left + 16, area.size.y - 92)
		var top := area.position.y + (area.size.y - 210.0) * 0.5
		place(play, right, top, col_w, 114)
		var gap := 10.0
		var half := (col_w - gap) * 0.5
		place(leaderboard, right, top + 126.0, half, 84)
		place(wardrobe, right + half + gap, top + 126.0, half, 84)
		return
	var tight := whole.y < 720.0
	var k := 0.80 if tight else 1.0
	var sign_top := area.position.y + (6.0 if tight else whole.y * 0.025)
	place(sign, middle - 170 * k, sign_top, 340 * k, 206 * k)
	sign.cord_up = sign_top + 10.0
	var row_h := 82.0 if tight else 90.0
	var row_y := area.end.y - row_h - 4.0
	var row_w := 312.0
	var gap := 12.0
	var half := (row_w - gap) * 0.5
	place(leaderboard, middle - row_w * 0.5, row_y, half, row_h)
	place(wardrobe, middle + gap * 0.5, row_y, half, row_h)
	var play_y := row_y - (116.0 if tight else 124.0)
	place(play, middle - 114, play_y, 228, 110)
	var stage_top := sign_top + 206.0 * k - 10.0
	place(stage, 0, stage_top, whole.x, play_y - (68.0 if tight else 82.0) - stage_top)


## Under the penguin's feet, with the name hanging below it.
func _put_ledge() -> void:
	if name_sign == null or ledge == null or stage.size.y < 2.0:
		return
	var k := stage.metre() / 150.0 / u
	var feet := stage.ground() / u
	place(ledge, feet.x - 135.0 * k, feet.y - 39.0 * k, 270.0 * k, 96.0 * k)
	var across := clampf(Kit.font().get_string_size(name_sign.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 48.0, 110.0, 230.0)
	place(name_sign, feet.x - across * 0.5, feet.y + 40.0 * k, across, 34)
