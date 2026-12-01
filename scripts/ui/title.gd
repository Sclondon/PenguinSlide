extends "res://scripts/ui/screen.gd"
## The title: the sign, your penguin, play, friends, the wardrobe and your name.
## stage.set_model(a dressed penguin), set_player_name(), and show_grand_prix(true) once
## there is one.

const Sign := preload("res://scripts/ui/sign.gd")
const Stage := preload("res://scripts/ui/stage.gd")

signal play_pressed
signal friends_pressed
signal wardrobe_pressed
signal name_pressed
signal grand_prix_pressed

var sign: Sign
var stage: Stage
var name_plate: UiButton
var play: UiButton
var friends: UiButton
var wardrobe: UiButton
var cup: UiButton


func build() -> void:
	stage = Stage.new()
	stage.snug = true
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
	wardrobe = button("wide_b", "i_jumper", func() -> void: wardrobe_pressed.emit())
	for small: UiButton in [friends, wardrobe]:
		small.icon_size = 0.74
		small.snowy = true
		small.snow_at = Vector3(0.5, 0.10, 0.82)
	name_plate = button("plate", "", func() -> void: name_pressed.emit())
	name_plate.long = true
	name_plate.text_pad = Vector2(16, 46)
	name_plate.paint = func(on: UiButton) -> void:
		var side := on.size.y * 0.62
		Kit.fit(on, "i_pencil", Rect2(on.size.x * 0.5 - side - 12.0 * u, -side * 0.5 - 2.0 * u, side, side))
	first = play


func set_player_name(now: String) -> void:
	name_plate.text = now
	name_plate.queue_redraw()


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
		var across := minf(230.0, left - 20.0)
		place(name_plate, area.position.x + (left - across) * 0.5, area.end.y - 56, across, 52)
		var right := area.end.x - 204.0
		place(stage, area.position.x + left - 10, area.position.y + 6, right - area.position.x - left + 16, area.size.y - 10)
		var top := area.position.y + (area.size.y - 188.0) * 0.5
		place(play, right, top, 204, 108)
		_row(right, top + 122.0, 204.0)
		return
	var tight := whole.y < 720.0
	var k := 0.86 if tight else 1.0
	var sign_top := area.position.y + (8.0 if tight else whole.y * 0.035)
	place(sign, middle - 170 * k, sign_top, 340 * k, 206 * k)
	sign.cord_up = sign_top + 10.0
	var row_y := area.end.y - (80.0 if tight else 90.0)
	_row(middle - 148.0, row_y, 296.0)
	var play_y := row_y - (115.0 if tight else 130.0)
	place(play, middle - 108, play_y, 216, 114)
	var name_y := play_y - (50.0 if tight else 60.0)
	place(name_plate, middle - 105, name_y, 210, 50)
	var stage_top := sign_top + 206.0 * k - 12.0
	place(stage, 0, stage_top, whole.x, name_y - stage_top + 8.0)


## Friends, the Grand Prix if it's there, and the wardrobe.
func _row(x: float, y: float, across: float) -> void:
	if cup.visible:
		var each := (across - 80.0) * 0.5
		place(friends, x, y, each, 74)
		place(cup, x + each + 4, y, 72, 74)
		place(wardrobe, x + each + 80, y, each, 74)
	else:
		var each := (across - 16.0) * 0.5
		var tall := minf(84.0, each * 0.7)
		place(friends, x, y, each, tall)
		place(wardrobe, x + each + 16, y, each, tall)
