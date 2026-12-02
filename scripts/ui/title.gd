extends "res://scripts/ui/screen.gd"
## The title: the sign, your penguin, play, friends and the wardrobe. Your account's name is
## only shown. Nothing here can change it.
## stage.set_model(a dressed penguin), set_player_name("" for a guest), and
## show_grand_prix(true) once there is one.

const Sign := preload("res://scripts/ui/sign.gd")
const Stage := preload("res://scripts/ui/stage.gd")

signal play_pressed
signal friends_pressed
signal wardrobe_pressed
signal grand_prix_pressed
signal koth_pressed

var sign: Sign
var stage: Stage
var ledge: Plate
var name_sign: Plate
var play: UiButton
var friends: UiButton
var wardrobe: UiButton
var cup: UiButton
var koth: UiButton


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
	play.icon_size = 0.56
	play.icon_move = Vector2(16, 0)
	play.loop_room = 2.0
	play.snowy = true
	play.snow_at = Vector3(0.62, 0.09, 0.40)
	friends = button("wide_a", "i_friends", func() -> void: friends_pressed.emit())
	cup = button("block_d", "i_cup", func() -> void: grand_prix_pressed.emit())
	cup.visible = false
	koth = button("block_c", "", func() -> void: koth_pressed.emit())
	koth.paint = _paint_crown
	wardrobe = button("wide_b", "i_jumper", func() -> void: wardrobe_pressed.emit())
	for small: UiButton in [friends, wardrobe]:
		small.icon_size = 0.86
		small.snowy = true
		small.snow_at = Vector3(0.5, 0.10, 0.82)
	# bare wood and small, so it doesn't look like something to press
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


func show_grand_prix(on: bool) -> void:
	cup.visible = on
	measure()


func arrange() -> void:
	var middle := whole.x * 0.5
	if wide:
		var left := area.size.x * 0.385
		var k := minf(1.0, left / 340.0)
		var sign_top := maxf(area.position.y, whole.y * 0.09)
		place(sign, area.position.x, sign_top, 340 * k, 206 * k)
		sign.cord_up = sign_top + 10.0
		var right := area.end.x - 204.0
		place(stage, area.position.x + left - 10, area.position.y + 2, right - area.position.x - left + 16, area.size.y - 92)
		var top := area.position.y + (area.size.y - 188.0) * 0.5
		place(play, right, top, 204, 108)
		_row(right, top + 122.0, 204.0)
		return
	var tight := whole.y < 720.0
	var k := 0.80 if tight else 1.0
	var sign_top := area.position.y + (6.0 if tight else whole.y * 0.025)
	place(sign, middle - 170 * k, sign_top, 340 * k, 206 * k)
	sign.cord_up = sign_top + 10.0
	var row_y := area.end.y - (78.0 if tight else 86.0)
	_row(middle - 148.0, row_y, 296.0)
	var play_y := row_y - (115.0 if tight else 124.0)
	place(play, middle - 108, play_y, 216, 114)
	var stage_top := sign_top + 206.0 * k - 10.0
	place(stage, 0, stage_top, whole.x, play_y - (72.0 if tight else 88.0) - stage_top)


## Under the penguin's feet, with the name hanging below it.
func _put_ledge() -> void:
	if name_sign == null or ledge == null or stage.size.y < 2.0:
		return
	# the piece is 150 points to a metre, with the feet 135 across and 39 down
	var k := stage.metre() / 150.0 / u
	var feet := stage.ground() / u
	place(ledge, feet.x - 135.0 * k, feet.y - 39.0 * k, 270.0 * k, 96.0 * k)
	var across := clampf(Kit.font().get_string_size(name_sign.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 48.0, 110.0, 230.0)
	place(name_sign, feet.x - across * 0.5, feet.y + 40.0 * k, across, 34)


## Draws a chunky golden crown above an icy mountain peak for the King of the Hill button.
func _paint_crown(on: UiButton) -> void:
	var s := minf(on.size.x, on.size.y) * 0.34
	var peak := PackedVector2Array([Vector2(-s * 1.1, s * 0.9), Vector2(0.0, -s * 0.25), Vector2(s * 1.1, s * 0.9)])
	on.draw_colored_polygon(peak, Color(0.84, 0.94, 1.0))
	var crown := PackedVector2Array([
		Vector2(-s * 0.72, -s * 0.15), Vector2(-s * 0.85, -s * 0.92), Vector2(-s * 0.32, -s * 0.50),
		Vector2(0.0, -s * 1.02), Vector2(s * 0.32, -s * 0.50), Vector2(s * 0.85, -s * 0.92),
		Vector2(s * 0.72, -s * 0.15),
	])
	on.draw_colored_polygon(crown, Color(1.0, 0.82, 0.22))


## Friends, Grand Prix, King of the Hill, and Wardrobe.
func _row(x: float, y: float, across: float) -> void:
	if cup.visible:
		var small := clampf(across * 0.22, 46.0, 62.0)
		var each := (across - small * 2.0 - 12.0) * 0.5
		place(friends, x, y, each, 74)
		place(cup, x + each + 4, y, small, 74)
		place(koth, x + each + small + 8, y, small, 74)
		place(wardrobe, x + each + small * 2.0 + 12, y, each, 74)
	else:
		var small := clampf(across * 0.24, 52.0, 68.0)
		var each := (across - small - 12.0) * 0.5
		place(friends, x, y, each, 76)
		place(koth, x + each + 6, y, small, 76)
		place(wardrobe, x + each + small + 12, y, each, 76)
