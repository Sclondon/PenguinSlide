extends Node3D
## Penguin Slide: the game loop and its screens.
##
##   title -> RACE (alone, against computer penguins) -> race -> results -> again / next / menu
##   title -> ONLINE -> quick race / make a room / join with a code / pick a public room
##         -> lobby -> race -> results -> again (host) / lobby (host) / leave
##
## Behind the title, the online menu and the lobby, computer penguins race the chosen
## course (the "demo"). Everything is built in code; scenes/main.tscn is just this script.

const Courses := preload("res://scripts/courses.gd")
const Course := preload("res://scripts/course.gd")
const Race := preload("res://scripts/race.gd")
const World := preload("res://scripts/world.gd")
const ChaseCam := preload("res://scripts/chase_cam.gd")
const Controls := preload("res://scripts/controls.gd")
const Net := preload("res://scripts/net.gd")
const NetSync := preload("res://scripts/netsync.gd")
const Hud := preload("res://scripts/hud.gd")
const Menus := preload("res://scripts/menus.gd")
const Sfx := preload("res://scripts/sfx.gd")
const Penguin := preload("res://scripts/penguin.gd")
const Look := preload("res://scripts/penguin_look.gd")
const Looks := preload("res://scripts/looks.gd")
const BotNames := preload("res://scripts/bot_names.gd")
const Items := preload("res://scripts/items.gd")
const Warmup := preload("res://scripts/warmup.gd")
const Account := preload("res://scripts/account.gd")

const GrandPrix := preload("res://scripts/grand_prix.gd")
const Track := preload("res://scripts/track/track.gd")
const CustomTrackCompiler := preload("res://scripts/track/custom_track_compiler.gd")
const Koth := preload("res://scripts/koth.gd")
const LobbyPlaza := preload("res://scripts/lobby_plaza.gd")
const TundraHuddle := preload("res://scripts/tundra_huddle.gd")
const TrackMaker := preload("res://scripts/track_maker.gd")
const Ghost := preload("res://scripts/ghost.gd")
## With `track` after a `--` on the command line, only the track core's small test course.
const TEST_TRACK := ["small", "res://tests/small_course_data.json"]
const SETTINGS := "user://penguin_slide.cfg"
## Nobody can choose their name. It's the signed-in account's (set_account_name), or this.
const GUEST := "Guest"
## As much of a name as the rooms server keeps.
const NAME_MOST := 12
const LEVELS: Array[String] = ["easy", "normal", "hard"]
const SOLO_FIELD := 12
const LANDSCAPE := Vector2i(1152, 648)
const PORTRAIT := Vector2i(648, 1152)

## title, online, lobby, race, results
var state := "title"
## The race on screen is a room's (not a solo race, not the demo).
var online := false
var paused := false
## Tests: the computer drives the player's penguin.
var autopilot := false

var player_name := GUEST
## The player's look: an id from looks.gd.
var skin := Looks.PLAIN
var course_id := "bunny"
## Whether the online lobby is set to run a 4-race Grand Prix instead of a single course.
var lobby_grand_prix := false
## Whether the online room fills empty seats with bots.
var lobby_bots := true
## Penguin shading style: true = crisp cel shading, false = upgraded smooth stylized shading.
var cel_shading := true
var level := "normal"
## The race controls are the other way round, for left-handed players.
var swapped := false
var best_times := {}

var world: Node3D
var course: Node3D
## The dev page's tools (scripts/dev/), and nothing at all in the real game.
var dev: Node
var track: Node3D
## The Grand Prix being raced, or null.
var grand_prix: GrandPrix
var settings_path := SETTINGS
var race: Node3D
var koth: Node3D
var lobby_plaza: Node3D
var tundra: Node3D
var track_maker: CanvasLayer
## The level editor's test drive (`-- --drive=<course data file> --course=<id>`, not on the web): one
## solo race on that course from that file, and nothing saved to the player's settings.
var drive_file := ""
var drive_course := ""
var cam: Camera3D
var controls: Node
var net: Node
var sync: Node
var hud: CanvasLayer
var menus: CanvasLayer
var sfx: Node

var _results_in := -1.0
var _demo_again := -1.0
var _intro_waiting := false
var _time_trial := false
## The frame it was last paused or carried on in, so one key press can't do both.
var _paused_at := -1


## Only the dev page's own build, or `-- --dev` on a PC. Never a web address, so nobody
## can turn it on in the real game.
static func wants_dev() -> bool:
	return OS.has_feature("dev_page") or (not OS.has_feature("web") and OS.get_cmdline_user_args().has("--dev"))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if wants_dev():
		dev = load("res://scripts/dev/dev_mode.gd").new()
		dev.main = self
		settings_path = dev.player_file
	_load_settings()
	_read_drive()
	Look.load_colours()
	Items.load_all()
	add_child(Warmup.new())
	world = World.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	cam = ChaseCam.new()
	cam.far = 6000.0
	cam.near = 0.15
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	cam.make_current()
	controls = Controls.new()
	add_child(controls)
	net = Net.new()
	add_child(net)
	sync = NetSync.new()
	sync.main = self
	sync.net = net
	add_child(sync)
	sfx = Sfx.new()
	add_child(sfx)
	hud = Hud.new()
	hud.main = self
	add_child(hud)
	menus = Menus.new()
	menus.main = self
	add_child(menus)
	var account := Account.new()
	account.main = self
	add_child(account)
	net.room_changed.connect(_on_room_changed)
	net.failed.connect(func(message: String) -> void: menus.show_error(message))
	net.closed.connect(_on_room_closed)
	net.rooms_listed.connect(func(rooms: Array) -> void: menus.set_rooms(rooms))
	get_window().size_changed.connect(_fit_window)
	_fit_window()
	if dev != null:
		add_child(dev)
	if drive_file != "":
		_start_drive()
	else:
		show_title()


## Phones upright get a tall canvas, so the same font sizes stay readable.
func _fit_window() -> void:
	var size := get_window().size
	get_window().content_scale_size = PORTRAIT if size.y > size.x else LANDSCAPE


func _process(delta: float) -> void:
	if _intro_waiting:
		if controls != null and (controls.touch_tap or Input.is_action_just_pressed("action")):
			controls.touch_tap = false
			cam.skip_intro()
		if not cam.intro_active():
			_intro_waiting = false
			if race != null and race.phase == race.Phase.GRID:
				race.start_countdown(3.3)
	if _results_in >= 0.0:
		_results_in -= delta
		if _results_in < 0.0 and race != null and race.phase == race.Phase.OVER and state == "race":
			_show_results()
	if _demo_again >= 0.0:
		_demo_again -= delta
		if _demo_again < 0.0 and state != "race" and state != "results":
			_start_demo()
	if Input.is_action_just_pressed("pause") and state == "race" and _paused_at != Engine.get_process_frames():
		set_paused(not paused)
	var mine: Dictionary = race.mine() if race != null else {}
	if mine.is_empty() or state != "race" or paused:
		sfx.set_slide(0.0, false, delta)
		sfx.set_rev(0.0, false)
	else:
		var node: Node3D = mine["node"]
		sfx.set_slide(node.get_speed(), node.grounded and not node.on_foot, delta)
		sfx.set_rev(node.rev / node.start_late, node.rev > node.start_late)
	# the demo camera rides with whoever leads
	if race != null and race.my_id < 0 and race.phase == race.Phase.RACING and not race.racers.is_empty():
		var leader: Dictionary = race.standings()[0]
		if cam.target != leader["node"] and Engine.get_frames_drawn() % 240 == 0:
			cam.follow(leader["node"])


# ---------------------------------------------------------------- settings

func _load_settings() -> void:
	var file := ConfigFile.new()
	var saved := ""
	if file.load(settings_path) == OK:
		saved = str(file.get_value("player", "skin", ""))
		course_id = str(file.get_value("race", "course", course_id))
		level = str(file.get_value("race", "level", level))
		swapped = bool(file.get_value("controls", "swapped", false))
		cel_shading = bool(file.get_value("visual", "cel_shading", true))
		best_times = file.get_value("race", "best", {})
	Look.set_cel_shading(cel_shading)
	# someone new gets a random look, and a save from before colours gets a colour: once
	skin = Looks.random() if saved == "" else Looks.from_save(saved)
	if not Courses.has(course_id):
		course_id = "bunny"
	if not LEVELS.has(level):
		level = "normal"
	if skin != saved:
		save_settings()


func save_settings() -> void:
	if autopilot:
		return  # a test run leaves the player's settings alone
	var file := ConfigFile.new()
	file.load(settings_path)  # keeps anything it doesn't set, such as a name from before
	file.set_value("player", "skin", skin)
	file.set_value("race", "course", course_id)
	file.set_value("race", "level", level)
	file.set_value("race", "best", best_times)
	file.set_value("controls", "swapped", swapped)
	file.set_value("visual", "cel_shading", cel_shading)
	file.save(settings_path)


## The signed-in account's name, from the site. Empty (or nothing usable) is a guest.
func set_account_name(text: String) -> void:
	var clean := ""
	for letter in text:
		var code := letter.unicode_at(0)
		# no control characters, and no invisible ones that reorder or join text
		if code < 0x20 or (code >= 0x7f and code < 0xa0) or code == 0xad or code == 0xfeff \
				or (code >= 0x200b and code <= 0x200f) or (code >= 0x2028 and code <= 0x202e) or (code >= 0x2060 and code <= 0x206f):
			continue
		clean += letter
	clean = clean.strip_edges().left(NAME_MOST).strip_edges()
	player_name = clean if clean != "" else GUEST
	if net != null and net.active():
		net.set_room({"name": player_name, "skin": skin})
	if menus != null:
		menus.refresh()


func set_skin(new_skin: String) -> void:
	skin = Looks.clean(new_skin)
	save_settings()
	if net.active():
		net.set_room({"name": player_name, "skin": skin})


func set_swapped(on: bool) -> void:
	swapped = on
	hud.screen.set_swapped(on)
	save_settings()


func set_cel_shading(on: bool) -> void:
	cel_shading = on
	Look.set_cel_shading(on)
	save_settings()


func set_lobby_bots(on: bool) -> void:
	lobby_bots = on
	menus.refresh()


func set_course(id: String) -> void:
	course_id = id
	save_settings()
	if net.active() and net.is_host and not lobby_grand_prix:
		net.set_room({"course": id})
	if state != "race" and state != "results":
		_start_demo()


func set_lobby_grand_prix(on: bool) -> void:
	lobby_grand_prix = on and not Courses.new_tracks().is_empty()
	if net.active() and net.is_host:
		net.set_room({"course": Courses.GRAND_PRIX if lobby_grand_prix else course_id})
	menus.refresh()


func step_lobby_course(by: int) -> void:
	var cur := Courses.GRAND_PRIX if lobby_grand_prix else course_id
	var next := Courses.next_lobby_id(cur, by)
	if next == Courses.GRAND_PRIX:
		set_lobby_grand_prix(true)
	else:
		lobby_grand_prix = false
		set_course(next)
		menus.refresh()


func start_lobby_race() -> void:
	if lobby_grand_prix:
		sync.host_start_grand_prix(level, lobby_bots)
	else:
		sync.host_start(course_id, level, lobby_bots)


func set_level(value: String) -> void:
	level = value
	save_settings()


# ---------------------------------------------------------------- building a race

func on_new_track() -> bool:
	return dev != null or OS.get_cmdline_user_args().has("track")


func _ensure_course(id: String) -> void:
	if drive_file != "":
		if track == null:
			_clear_ground()
			track = Track.new()
			track.process_mode = Node.PROCESS_MODE_PAUSABLE
			add_child(track)
			track.build(drive_course, drive_file)
			world.hide_far()
			world.set_sky(track.data.stage, track)
		return
	if on_new_track():
		if track == null:
			track = Track.new()
			track.process_mode = Node.PROCESS_MODE_PAUSABLE
			add_child(track)
			var which: Array = dev.course() if dev != null else TEST_TRACK
			track.build(which[0], which[1])
			world.hide_far()
			world.set_sky(which[0], track)
		return
	if Courses.is_new(id):
		if track != null and track.data.id == id:
			world.set_sky(track.data.stage, track)
			return
		_clear_ground()
		track = Track.new()
		track.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(track)
		track.build(id)
		world.hide_far()
		world.set_sky(track.data.stage, track)
		return
	if course != null and course.id == id:
		world.set_sky("")
		for group: Array in [course.snowmen]:
			for item: Dictionary in group:
				item["back"] = 0.0
				(item["node"] as Node3D).visible = true
		return
	_clear_ground()
	course = Course.new()
	course.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(course)
	course.build(id, Courses.get_course(id))
	world.show_far()
	world.set_sky("")
	world.dress(course)


## Takes away the race and whatever it was on, old course or new track.
func _clear_ground() -> void:
	_intro_waiting = false
	if cam != null:
		cam.skip_intro()
	if koth != null:
		koth.free()
		koth = null
	if lobby_plaza != null:
		lobby_plaza.free()
		lobby_plaza = null
	if tundra != null:
		tundra.free()
		tundra = null
	if race != null:
		race.free()
		race = null
	if course != null:
		course.free()
		course = null
	if track != null:
		track.free()
		track = null


func _new_race(grid: Array, my_id: int, host: bool, alone: bool, race_level: String) -> void:
	if race != null:
		race.free()
	set_paused(false)
	race = Race.new()
	race.process_mode = Node.PROCESS_MODE_PAUSABLE
	race.autopilot = autopilot
	add_child(race)
	race.setup(track if track != null else course, grid, my_id, host, alone, race_level, controls)
	race.event.connect(_on_race_event)
	_results_in = -1.0
	_demo_again = -1.0
	var mine: Dictionary = race.mine()
	if mine.is_empty():
		cam.follow(race.racers[0]["node"])
	else:
		cam.follow(mine["node"])
	hud.set_race(race)


func _bots(count: int, taken: Array) -> Array:
	var names := BotNames.pick(count, [player_name])
	var looks := Looks.for_bots(count, taken)
	var bots: Array = []
	for i in count:
		bots.append({"seat": -1, "name": names[i], "skin": looks[i], "bot": true})
	return bots


## Computer penguins racing the chosen course, behind the menus.
func _start_demo() -> void:
	online = false
	_ensure_course(course_id)
	var grid := _bots(6, [])
	for i in grid.size():
		grid[i]["id"] = i
	_new_race(grid, -1, true, true, "normal")
	race.start_countdown(1.2)
	hud.visible = false
	cam.demo = true


func show_title() -> void:
	if dev != null:
		dev.begin()
		return
	grand_prix = null
	if not Courses.has(course_id):
		course_id = "bunny"
	if net.active() or net.ws != null:
		net.leave()
	state = "title"
	online = false
	_start_demo()
	menus.show_screen("title")


func open_online() -> void:
	if dev != null:
		return
	state = "online"
	menus.show_screen("online")
	net.list_rooms()


## Who races alone, and how everyone looks: the player mid-pack among computer racers.
func _solo_field() -> Array:
	var grid := _bots(SOLO_FIELD - 1, [skin])
	grid.insert(grid.size() / 2, {"seat": 0, "name": player_name, "skin": skin, "bot": false})
	for i in grid.size():
		grid[i]["id"] = i
	return grid


func start_grand_prix() -> void:
	if Courses.new_tracks().is_empty():
		return
	grand_prix = GrandPrix.new()
	grand_prix.begin(_solo_field())
	_start_alone(grand_prix.next_course(), grand_prix.grid.duplicate(true))


## The standings' one button: the next race, halftime King of the Hill after race 2, then podium.
func next_in_grand_prix() -> void:
	if net.active():
		if net.is_host:
			sync.host_next_grand_prix(level)
		return
	if grand_prix == null:
		show_title()
	elif grand_prix.needs_koth():
		start_koth(grand_prix.grid.duplicate(true))
	elif not grand_prix.over():
		_start_alone(grand_prix.next_course(), grand_prix.grid.duplicate(true))
	elif menus.podium_shown():
		show_title()
	else:
		menus.show_podium(grand_prix.rows.slice(0, 3))


func show_online_podium() -> void:
	if grand_prix == null:
		return
	state = "results"
	hud.visible = false
	menus.show_podium(grand_prix.rows.slice(0, 3))


func start_solo() -> void:
	if dev != null:
		dev.begin()
		return
	_time_trial = false
	_start_alone(course_id, _solo_field())


## Solo Time Trial run against your saved personal-best ghost penguin.
func start_time_trial() -> void:
	if dev != null:
		dev.begin()
		return
	grand_prix = null
	_time_trial = true
	var grid := [{"id": 0, "seat": 0, "name": player_name, "skin": skin, "bot": false}]
	_start_alone(course_id, grid, true)


## King of the Hill: Last One Standing on a slippery mountain top (standalone or GP halftime).
func start_koth(gp_field: Array = []) -> void:
	online = false
	_time_trial = false
	_clear_ground()
	world.hide_far()
	world.set_sky("shiverstone_peak")
	var field: Array = gp_field if not gp_field.is_empty() else _solo_field()
	var me := 0
	for entry: Dictionary in field:
		if int(entry.get("seat", -1)) == 0:
			me = int(entry["id"])
	state = "race"
	menus.show_screen("")
	koth = Koth.new()
	koth.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(koth)
	koth.finished.connect(_on_koth_finished.bind(me))
	koth.begin(field, me, controls, sfx, cam)
	hud.visible = true
	hud.set_free_mode("koth")


func _on_koth_finished(rows: Array, me: int) -> void:
	state = "results"
	hud.visible = false
	if grand_prix != null:
		grand_prix.add_koth(rows)
		menus.show_standings(grand_prix, me)
		return
	menus.show_results(rows, me)


## (A Grand Prix's courses aren't the one chosen on the course screen.)
func _start_alone(id: String, grid: Array, with_ghost := false) -> void:
	online = false
	if koth != null:
		koth.free()
		koth = null
	if lobby_plaza != null:
		lobby_plaza.free()
		lobby_plaza = null
	if tundra != null:
		tundra.free()
		tundra = null
	_ensure_course(id)
	var me := 0
	for entry: Dictionary in grid:
		if int(entry["seat"]) == 0:
			me = int(entry["id"])
	state = "race"
	_new_race(grid, me, true, true, level)
	if with_ghost:
		race.start_ghost(id)
	hud.visible = true
	cam.demo = false
	menus.show_screen("")
	_play_intro(me)


## Cinematic camera fly-around before countdown (tap Slide to skip).
func _play_intro(me: int) -> void:
	var mine: Dictionary = race.racer(me)
	if mine.is_empty() or dev != null:
		race.start_countdown(3.5)
		return
	var node: Node3D = mine["node"]
	var gpos := node.global_position
	var gfwd: Vector3 = node.face_dir
	if track != null:
		var shots: Dictionary = track.intro_shots(gpos, gfwd)
		cam.start_intro(shots["points"], shots["looks"], 4.6)
		_intro_waiting = true
	elif course != null:
		var f := gfwd.normalized() if gfwd.length_squared() > 0.01 else Vector3.FORWARD
		var r := f.cross(Vector3.UP).normalized()
		var down: Vector3 = course.surface_point(minf(course.start_s + 55.0, course.finish_s), 0.0, 2.0)
		var pts: Array[Vector3] = [down + Vector3(0.0, 22.0, 0.0) + r * 24.0, gpos + f * 20.0 - r * 16.0 + Vector3.UP * 14.0, gpos + f * 4.0 - r * 6.0 + Vector3.UP * 7.5, gpos - f * 4.5 + Vector3.UP * 2.15]
		var lks: Array[Vector3] = [down, gpos + f * 14.0 + Vector3.UP * 2.0, gpos + f * 2.0 + Vector3.UP * 1.4, gpos + f * 7.5 + Vector3.UP * 0.85]
		cam.start_intro(pts, lks, 4.4)
		_intro_waiting = true
	else:
		race.start_countdown(3.5)


## Called by netsync when the host's "start" arrives (and on the host itself).
func begin_online_race(message: Dictionary) -> void:
	var grid: Array = message["grid"]
	var my_id := -1
	for entry: Dictionary in grid:
		entry["id"] = int(entry["id"])
		entry["seat"] = int(entry["seat"])
		if int(entry["seat"]) == net.slot and not bool(entry["bot"]):
			my_id = int(entry["id"])
	var gp_data: Variant = message.get("gp", null)
	if gp_data is Dictionary:
		grand_prix = GrandPrix.from_dict(gp_data, grid)
	else:
		grand_prix = null
	var race_course := str(message.get("course", course_id))
	if not Courses.has(race_course):
		race_course = "bunny"
	if grand_prix == null:
		course_id = race_course
	_ensure_course(race_course)
	state = "race"
	_new_race(grid, my_id, net.is_host, false, str(message.get("level", "normal")))
	online = true
	race.event.connect(sync.on_race_event)
	hud.visible = true
	cam.demo = false
	menus.show_screen("")


func to_lobby() -> void:
	grand_prix = null
	state = "lobby"
	online = false
	lobby_grand_prix = net.course == Courses.GRAND_PRIX
	if not lobby_grand_prix and Courses.has(net.course):
		course_id = net.course
	_start_lobby_plaza()
	menus.show_screen("lobby")


func _start_lobby_plaza() -> void:
	_clear_ground()
	world.set_sky("shiverstone_peak")
	lobby_plaza = LobbyPlaza.new()
	lobby_plaza.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(lobby_plaza)
	var peers: Array = net.players if net.active() else []
	lobby_plaza.begin(peers, net.my_id if net.active() else 0, skin, player_name, controls, cam)


func open_plaza() -> void:
	grand_prix = null
	online = false
	_time_trial = false
	_start_lobby_plaza()
	state = "race"
	menus.show_screen("")
	hud.visible = true
	hud.set_free_mode("plaza")
	cam.demo = false


func open_tundra() -> void:
	grand_prix = null
	online = false
	_time_trial = false
	_clear_ground()
	world.hide_far()
	tundra = TundraHuddle.new()
	tundra.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(tundra)
	tundra.begin(skin, player_name, controls, cam)
	state = "race"
	menus.show_screen("")
	hud.visible = true
	hud.set_free_mode("plaza")
	cam.demo = false
	controls.enabled = true


func _read_drive() -> void:
	if OS.has_feature("web"):
		return
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--drive="):
			drive_file = arg.trim_prefix("--drive=")
		elif arg.begins_with("--course="):
			drive_course = arg.trim_prefix("--course=")
	if drive_file != "":
		settings_path = "user://editor_drive.cfg"


## The level editor's test drive: you alone on the course, straight away.
func _start_drive() -> void:
	grand_prix = null
	_time_trial = false
	course_id = drive_course
	_start_alone(drive_course, [{"id": 0, "seat": 0, "name": player_name, "skin": skin, "bot": false}])


func open_track_maker() -> void:
	if track_maker != null:
		return
	menus.show_screen("")
	_clear_ground()
	world.hide_far()
	track_maker = TrackMaker.new()
	add_child(track_maker)
	track_maker.closed.connect(func() -> void:
		if track_maker != null:
			track_maker.queue_free()
			track_maker = null
		cam.make_current()
		_start_demo()
		menus.show_screen("course"))
	track_maker.test_drive.connect(func(cdef: Dictionary) -> void:
		if track_maker != null:
			track_maker.queue_free()
			track_maker = null
		cam.make_current()
		_start_custom_test_drive(cdef))


func _start_custom_test_drive(cdef: Dictionary) -> void:
	grand_prix = null
	_time_trial = false
	_clear_ground()
	if cdef.has("pieces"):
		var data := CustomTrackCompiler.compile(cdef)
		track = Track.new()
		track.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(track)
		track.build_from(Track.prepare_data(data))
		world.hide_far()
		world.set_sky(track.data.stage, track)
	else:
		course = Course.new()
		course.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(course)
		course.build("custom", cdef)
		world.show_far()
		world.set_sky("")
		world.dress(course)
	state = "race"
	online = false
	var grid := [{"id": 0, "seat": 0, "name": player_name, "skin": skin, "bot": false}]
	_new_race(grid, 0, true, true, level)
	hud.visible = true
	cam.demo = false
	menus.show_screen("")
	race.start_countdown(2.0)


func rematch() -> void:
	if net.active():
		sync.host_start(course_id, level, lobby_bots)
	else:
		start_solo()


func next_course() -> void:
	course_id = Courses.next_id(course_id)
	save_settings()
	start_solo()


func leave_room() -> void:
	net.leave()
	show_title()


## A symbol for a few seconds, "lost" or "closed", or "version": a big reload button.
## Loads the game again, in the arcade's frame as well: only the game's own page.
func reload() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.location.reload()", true)


func notice(what: String) -> void:
	menus.toast(what)


func set_paused(on: bool) -> void:
	if on != paused:
		_paused_at = Engine.get_process_frames()
	paused = on
	hud.pad.clear()
	controls.enabled = not on
	# a room's race doesn't stop for anyone; alone, the world does
	get_tree().paused = on and not online and not net.active()
	if menus:
		menus.show_screen("pause" if on else ("" if state == "race" else menus.screen))


## Back onto the middle of the track, from the pause menu.
func reset_racer() -> void:
	set_paused(false)
	if race != null:
		race.reset_mine()


func restart_race() -> void:
	set_paused(false)
	if koth != null:
		start_koth(grand_prix.grid.duplicate(true) if grand_prix != null else [])
	elif _time_trial:
		start_time_trial()
	elif grand_prix != null:
		_start_alone(grand_prix.next_course(), grand_prix.grid.duplicate(true))
	else:
		start_solo()


func quit_race() -> void:
	set_paused(false)
	if net.active():
		leave_room()
	else:
		show_title()


# ---------------------------------------------------------------- events

func _on_race_event(kind: String, data: Dictionary) -> void:
	var playing: bool = race != null and race.my_id >= 0
	if not playing:
		if kind == "over":
			_demo_again = 2.5
		return
	# each smooth landing in a row sounds a little higher
	var mine: Dictionary = race.mine()
	sfx.play_event(kind, pow(1.122, mine["node"].smooth_run - 1) if kind == "smooth" and not mine.is_empty() else 1.0)
	match kind:
		"count":
			hud.screen.countdown(int(data["n"]))
		"go":
			hud.screen.countdown(0)
		"finish":
			if int(data["id"]) == race.my_id:
				hud.screen.finish(int(data["place"]))
				cam.follow(race.mine()["node"], true)
				_record_best(float(data["time"]))
		"over":
			_results_in = 1.6 if online or race.mine().is_empty() else 0.4


func _record_best(time: float) -> void:
	if grand_prix != null:
		return  # (a Grand Prix only keeps points)
	var key := course_id
	if not best_times.has(key) or time < float(best_times[key]):
		best_times[key] = snappedf(time, 0.001)
		save_settings()


func _show_results() -> void:
	state = "results"
	hud.visible = false
	if grand_prix != null:
		grand_prix.add(race.results)
		menus.show_standings(grand_prix, race.my_id)
		return
	menus.show_results(race.results, race.my_id)


func _on_room_changed() -> void:
	if not net.active():
		return
	if state == "online" or state == "title":
		to_lobby()
	elif state == "lobby":
		var wants_gp: bool = net.course == Courses.GRAND_PRIX
		lobby_grand_prix = wants_gp
		if not lobby_grand_prix and Courses.has(net.course) and net.course != course_id:
			course_id = net.course
		if lobby_plaza != null and is_instance_valid(lobby_plaza):
			lobby_plaza.sync_players(net.players)
			lobby_plaza.update_my_look(skin)
		menus.refresh()
	elif state == "results":
		menus.refresh()


func _on_room_closed(reason: String) -> void:
	show_title()
	notice("lost" if reason == "lost" or reason == "gone" else "closed")
