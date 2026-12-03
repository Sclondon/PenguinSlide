extends CanvasLayer
## Connects the game to every screen that isn't the race (scripts/ui): gives each one its
## data, and does what its signals ask for. Screens are made the first time they're shown.
##
##   title -> course -> a race alone          title -> online -> keypad or lobby
##   title or lobby -> wardrobe               pause, results

const Courses := preload("res://scripts/courses.gd")
const Features := preload("res://scripts/features.gd")
const Link := preload("res://scripts/ui_link.gd")
const Look := preload("res://scripts/penguin_look.gd")
const Looks := preload("res://scripts/looks.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const Plate := preload("res://scripts/ui/plate.gd")
const PushButton := preload("res://scripts/ui/button.gd")
const SCREENS := {
	"title": preload("res://scripts/ui/title.gd"),
	"course": preload("res://scripts/ui/course.gd"),
	"wardrobe": preload("res://scripts/ui/wardrobe.gd"),
	"online": preload("res://scripts/ui/friends.gd"),
	"keypad": preload("res://scripts/ui/keypad.gd"),
	"lobby": preload("res://scripts/ui/lobby.gd"),
	"results": preload("res://scripts/ui/results.gd"),
	"pause": preload("res://scripts/ui/pause.gd"),
	"grand_prix": preload("res://scripts/ui/grand_prix.gd"),
	"leaderboard": preload("res://scripts/ui/leaderboard.gd"),
}
## What notice() can show, as symbols.
const NOTICES := {"lost": "i_lost", "closed": "i_leave", "version": "i_again"}

var main: Node
## The one that's showing, or "" in a race.
var screen := ""
var _podium := false

var _made := {}
var _wardrobe_from := "title"
var _rooms: Variant = null
## Why joining a room didn't work, in the server's words. The screen shows a symbol for it.
var _error := ""
var _results: Array = []
var _results_me := -1
var _notice: Plate
var _notice_left := 0.0
## A big button, there until it's pressed or they leave: the room is on another version.
var _reload: PushButton
## The penguins on the title and in the wardrobe: {model, cloth, worn}, by screen.
var _penguins := {}


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_notice = Plate.new()
	_notice.board = "block_d"
	_notice.long = false
	_notice.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_notice.z_index = 10
	_notice.visible = false
	add_child(_notice)
	_reload = PushButton.new()
	_reload.icon = "i_again"
	_reload.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_reload.z_index = 11
	_reload.visible = false
	_reload.pressed.connect(func() -> void:
		_reload.visible = false
		main.reload())
	add_child(_reload)


func _process(delta: float) -> void:
	if _notice_left > 0.0:
		_notice_left -= delta
		_notice.visible = _notice_left > 0.0


## A light, steady breeze from in front, whichever way the penguin's turned.
func _physics_process(_delta: float) -> void:
	if _penguins.has(screen) and _penguins[screen]["cloth"] != null:
		var model: Node3D = _penguins[screen]["model"]
		_penguins[screen]["cloth"].feed(Vector3.ZERO, model.global_basis.orthonormalized() * Vector3(0.1, 0.0, 0.5), 1.0, Vector3.UP, 0.0)


## A symbol at the top for a few seconds (see NOTICES).
func toast(what: String) -> void:
	if what == "version":
		_show_reload()
		return
	_notice.icon = NOTICES.get(what, "i_lost")
	var size := get_viewport().get_visible_rect().size
	var u := Kit.unit(size)
	var side := 66.0 * u
	_notice.u = u
	_notice.size = Vector2.ONE * side
	_notice.position = Vector2((size.x - side) * 0.5, Kit.safe(size, u).position.y * u)
	_notice.queue_redraw()
	_notice.visible = true
	_notice_left = 4.0


func _show_reload() -> void:
	var size := get_viewport().get_visible_rect().size
	var u := Kit.unit(size)
	_reload.u = u
	_reload.size = Vector2.ONE * 150.0 * u
	_reload.position = (size - _reload.size) * 0.5
	_reload.queue_redraw()
	_reload.visible = true


# ---------------------------------------------------------------- showing

func show_screen(which: String) -> void:
	if which != "lobby":
		_reload.visible = false
	if which == screen and which != "":
		refresh()
		return
	screen = which
	for id: String in _made:
		if id != which:
			_made[id].visible = false
	if which == "":
		return
	if which == "online":
		_rooms = null
	if which == "keypad":
		_page("keypad").open()
	refresh()
	_page(which).visible = true


func show_error(message: String) -> void:
	_error = message
	if screen == "online" or screen == "keypad":
		_rooms = [] if _rooms == null else _rooms
		show_screen("online")
	else:
		toast("lost")


func set_rooms(rooms: Array) -> void:
	_rooms = rooms
	_error = ""
	if screen == "online":
		refresh()


func show_results(rows: Array, my_id: int) -> void:
	_results = rows
	_results_me = my_id
	show_screen("results")


## A Grand Prix's points after a race.
func show_standings(cup: RefCounted, my_id: int) -> void:
	_podium = false
	var on := _page("grand_prix")
	on.set_standings({"race": cup.done, "races": cup.courses.size(), "rows": cup.rows.map(func(row: Dictionary) -> Dictionary:
		return {"name": str(row["name"]), "look": Link.look_of(str(row["skin"])), "me": int(row["id"]) == my_id,
				"points": row["points"], "total": row["total"], "was": row["was"]})})
	on.set_can_go(not main.net.active() or main.net.is_host, main.net.active())
	show_screen("grand_prix")


## Its top three, cheering.
func show_podium(rows: Array) -> void:
	_podium = true
	var three: Array = []
	for row: Dictionary in rows:
		var model: Node3D = Look.new_model(str(row["skin"]))
		Look.prepare(model)
		Look.dress_model(model, str(row["skin"]))
		three.append({"name": str(row["name"]), "look": Link.look_of(str(row["skin"])), "model": model})
	var on := _page("grand_prix")
	on.set_podium(three)
	on.set_can_go(not main.net.active() or main.net.is_host, main.net.active())
	for one: Dictionary in three:
		(one["model"].get_node("AnimationPlayer") as AnimationPlayer).play("stand")
	show_screen("grand_prix")


func podium_shown() -> bool:
	return _podium


## Gives the showing screen its data again.
func refresh() -> void:
	if screen == "":
		return
	var on := _page(screen)
	var alone: bool = not main.net.active()
	match screen:
		"title":
			on.set_player_name(main.player_name)
			on.set_look(Link.look_of(main.skin))
			_dress("title")
		"wardrobe":
			on.set_look(Link.look_of(main.skin))
			on.set_cel_shading(main.cel_shading)
			_dress("wardrobe")
		"leaderboard":
			var entries: Array = []
			for cid: String in Courses.ORDER + Courses.new_tracks().keys():
				entries.append({
					"name": str(Courses.get_course(cid)["name"]),
					"best": float(main.best_times.get(cid, -1.0)),
				})
			on.set_entries(entries)
		"course":
			on.set_course({"name": Courses.get_course(main.course_id)["name"],
					"map": Link.course_map(main.track if main.track != null else main.course), "best": float(main.best_times.get(main.course_id, -1.0))})
			on.set_level(main.LEVELS.find(main.level) + 1)
		"online":
			on.set_rooms(null if _rooms == null else _rooms.map(func(room: Dictionary) -> Dictionary:
				return {"code": str(room["code"]), "host": str(room["host"]), "players": int(room["players"]), "max": int(room["max"]),
						"course": str(Courses.get_course(str(room["course"]))["name"]), "racing": bool(room.get("racing", false))}))
			on.set_problem(_problem())
		"lobby":
			_fill_lobby(on)
		"pause":
			on.set_state({"alone": alone, "grand_prix": main.grand_prix != null, "swapped": main.swapped})
		"results":
			on.set_results({"alone": alone, "host": alone or main.net.is_host, "rows": _results.map(func(row: Dictionary) -> Dictionary:
				return {"name": str(row["name"]), "look": Link.look_of(str(row["skin"])), "time": float(row["time"]), "me": int(row["id"]) == _results_me})})
		"grand_prix":
			on.set_can_go(alone or main.net.is_host, not alone)


func _problem() -> String:
	if _error == "":
		return ""
	var said := _error.to_lower()
	if said.contains("full"):
		return "full"
	return "gone" if said.contains("no room") else "lost"


func _fill_lobby(on: Control) -> void:
	var net: Node = main.net
	var players: Array = []
	for p: Dictionary in net.players:
		players.append({"name": str(p["name"]), "look": Link.look_of(str(p.get("skin", ""))), "host": int(p["slot"]) == net.host_slot,
				"me": int(p["slot"]) == net.slot, "away": bool(p.get("away", false))})
	# the server doesn't keep who's ready, and only the host knows how fast the rivals are
	on.set_room({"code": net.code, "players": players, "host": net.is_host, "open": net.is_public, "can_ready": false,
			"racing": net.racing, "grand_prix": main.lobby_grand_prix, "bots": main.lobby_bots,
			"can_grand_prix": Features.GRAND_PRIX and not Courses.new_tracks().is_empty(),
			"course": "Grand Prix" if main.lobby_grand_prix else Courses.get_course(main.course_id)["name"],
			"level": main.LEVELS.find(main.level) + 1})


## The player's own penguin, as it's dressed now, on that screen's stage.
func _dress(where: String) -> void:
	var stage: Control = _page(where).stage
	var old: Dictionary = _penguins.get(where, {})
	if old.is_empty() or Looks.kind(old["worn"]) != Looks.kind(main.skin):
		# another kind is another model
		var model: Node3D = Look.new_model(main.skin)
		Look.prepare(model)
		Look.dress_model(model, main.skin)
		stage.set_model(model)
		model.get_node("AnimationPlayer").play("stand")
		_penguins[where] = {"model": model, "cloth": Look.add_cloth(model, main.skin, true), "worn": main.skin}
		return
	var mine: Dictionary = _penguins[where]
	if mine["worn"] == main.skin:
		return
	mine["worn"] = main.skin
	Look.dress_model(mine["model"], main.skin)
	Look.wear_cloth(mine["cloth"], main.skin)
	stage.set_model(mine["model"])  # so it fits what it's wearing now


# ---------------------------------------------------------------- making and connecting

func _page(id: String) -> Control:
	if not _made.has(id):
		var on: Control = SCREENS[id].new()
		on.visible = false
		_made[id] = on
		add_child(on)
		call("_connect_" + id, on)
		for button: BaseButton in on.find_children("*", "BaseButton", true, false):
			button.pressed.connect(main.sfx.play_event.bind("click"))
	return _made[id]


func _open_wardrobe() -> void:
	_wardrobe_from = screen
	show_screen("wardrobe")


func _connect_title(on: Control) -> void:
	on.play_pressed.connect(main.open_online)
	on.leaderboard_pressed.connect(show_screen.bind("leaderboard"))
	on.wardrobe_pressed.connect(_open_wardrobe)


func _connect_leaderboard(on: Control) -> void:
	on.back.connect(show_screen.bind("title"))


func _connect_course(on: Control) -> void:
	on.stepped.connect(func(by: int) -> void:
		main.set_course(Courses.next_id(main.course_id, by))
		refresh())
	on.level_picked.connect(_pick_level)
	on.play_pressed.connect(main.start_solo)
	on.trial_pressed.connect(main.start_time_trial)
	on.koth_pressed.connect(main.start_koth)
	on.maker_pressed.connect(main.open_track_maker)
	on.back.connect(main.open_online)


func _pick_level(level: int) -> void:
	main.set_level(main.LEVELS[level - 1])


func _connect_wardrobe(on: Control) -> void:
	on.set_kinds(Features.KINDS)
	on.changed.connect(func(look: Dictionary) -> void:
		main.set_skin(Link.id_of(look))
		_dress("wardrobe"))
	on.cel_toggled.connect(main.set_cel_shading)
	on.back.connect(func() -> void: show_screen(_wardrobe_from))


func _connect_online(on: Control) -> void:
	on.quick_play_pressed.connect(main.start_solo)
	on.grand_prix_pressed.connect(main.start_grand_prix)
	on.tracks_pressed.connect(show_screen.bind("course"))
	on.plaza_pressed.connect(main.open_plaza)
	on.tundra_pressed.connect(main.open_tundra)
	on.make_pressed.connect(func() -> void:
		_error = ""
		main.net.create(main.player_name, main.skin, main.course_id, true))
	on.code_pressed.connect(show_screen.bind("keypad"))
	on.refresh_pressed.connect(func() -> void:
		_error = ""
		_rooms = null
		main.net.list_rooms()
		refresh())
	on.room_pressed.connect(func(code: String) -> void:
		_error = ""
		main.net.join(code, main.player_name, main.skin))
	on.back.connect(main.show_title)


func _connect_keypad(on: Control) -> void:
	on.done.connect(func(code: String) -> void:
		_error = ""
		show_screen("online")
		main.net.join(code, main.player_name, main.skin))
	on.back.connect(main.open_online)


func _connect_lobby(on: Control) -> void:
	on.start_pressed.connect(main.start_lobby_race)
	on.open_changed.connect(func(now: bool) -> void: main.net.set_room({"public": now}))
	on.grand_prix_toggled.connect(main.set_lobby_grand_prix)
	on.bots_toggled.connect(main.set_lobby_bots)
	on.course_stepped.connect(main.step_lobby_course)
	on.level_picked.connect(_pick_level)
	on.wardrobe_pressed.connect(_open_wardrobe)
	on.back.connect(main.leave_room)


func _connect_pause(on: Control) -> void:
	on.back.connect(main.set_paused.bind(false))
	on.track_pressed.connect(main.reset_racer)
	on.restart_pressed.connect(main.restart_race)
	on.leave_pressed.connect(main.quit_race)
	on.swap_changed.connect(main.set_swapped)


func _connect_grand_prix(on: Control) -> void:
	on.next_pressed.connect(main.next_in_grand_prix)
	on.back.connect(main.quit_race)


func _connect_results(on: Control) -> void:
	on.again_pressed.connect(main.rematch)
	on.lobby_pressed.connect(func() -> void: main.sync.host_lobby())
	on.next_pressed.connect(main.next_course)
	on.back.connect(main.quit_race)
