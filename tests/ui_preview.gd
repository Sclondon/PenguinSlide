extends SceneTree
## The UI screens with made-up data, for looking at and trying.
##
##     godot --path . --audio-driver Dummy --position 400,1500 --resolution 480x860 \
##         -s res://tests/ui_preview.gd -- --out=<folder> [--screens=race,title] \
##         [--sizes=390x844,844x390] [--back=snow,beach,night] [--scale=3] [--sheet=<file.png>]
##     godot --path . -s res://tests/ui_preview.gd -- --show=wardrobe     (to play with one)
##
## Screens are race, title, wardrobe and any others in scripts/ui. Add a colon and a number
## for another set of data: race:0 to race:9. --sheet puts the pictures side by side.

const Kit := preload("res://scripts/ui/kit.gd")
const FOLDER := "res://scripts/ui/%s.gd"
const MODEL := "res://models/penguin/penguin.glb"
const ITEMS: Array[String] = ["mackerel", "sardines", "squid", "snowball", "pufferfish", "shrimp", "ice_crystal"]
const COLOURS: Array[String] = ["", "penguin_blue_1", "penguin_blue_2", "penguin_green_1", "penguin_teal_1"]
const SKIES := {"snow": "shiverstone_peak", "beach": "beach", "night": "aurora_highway"}

const LOOKS: Array = [
	{"kind": "ours", "colour": 1, "head": "", "body": "scarf"},
	{"kind": "ours", "colour": 0, "head": "hat", "body": ""},
	{"kind": "ours", "colour": 3, "head": "", "body": "cape"},
	{"kind": "emperor", "colour": 4, "head": "goggles", "body": "jumper"},
	{"kind": "chinstrap", "colour": 2, "head": "earmuffs", "body": ""},
	{"kind": "macaroni", "colour": 0, "head": "", "body": "cape"},
	{"kind": "magellanic", "colour": 3, "head": "", "body": "scarf"},
	{"kind": "ours", "colour": 1, "head": "earmuffs", "body": "jumper"},
]
const NAMES: Array[String] = ["Waddlesworth", "Kipper", "Zoë Müller-Ø", "Pebble", "Łukasz Żółć", "Пингвин", "WWWWWWWWWWWW", "Flops"]

var _args := {}


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var bits := arg.trim_prefix("--").split("=", true, 1)
		_args[bits[0]] = bits[1] if bits.size() > 1 else "1"
	if _args.has("show"):
		_show.call_deferred(_args["show"])
	else:
		_run.call_deferred()


static func canvas_for(size: Vector2) -> Vector2:
	var base := Vector2(648, 1152) if size.y > size.x else Vector2(1152, 648)
	return (size / minf(size.x / base.x, size.y / base.y)).round()


## The game's own rule for its canvas.
func _fit() -> void:
	root.content_scale_size = Vector2i(648, 1152) if root.size.y > root.size.x else Vector2i(1152, 648)


func _show(what: String) -> void:
	root.size_changed.connect(_fit)
	_fit()
	if what.begins_with("race"):
		root.add_child(backdrop(_args.get("back", "snow"), true))
	elif what != "wardrobe":
		root.add_child(backdrop(_args.get("back", "snow"), false))
	root.add_child(make(what))


func _run() -> void:
	var out: String = _args.get("out", "user://ui")
	DirAccess.make_dir_recursive_absolute(out)
	var scale := float(_args.get("scale", "2"))
	var sheet: Array[Image] = []
	for back: String in (_args.get("back", "snow") as String).split(","):
		for size_text: String in (_args.get("sizes", "390x844") as String).split(","):
			var bits := size_text.split("x")
			var size := Vector2(float(bits[0]), float(bits[1]))
			Kit.phone = 0 if size.x > 1000.0 else 1
			Kit.insets = Vector4.ZERO
			if size == Vector2(390, 844):
				Kit.insets = Vector4(0, 47.0 / 844.0, 0, 34.0 / 844.0)
			elif size == Vector2(844, 390):
				Kit.insets = Vector4(47.0 / 844.0, 0, 47.0 / 844.0, 21.0 / 390.0)
			Kit.snow = back != "beach"
			for what: String in (_args.get("screens", "race,title,wardrobe") as String).split(","):
				var view := SubViewport.new()
				view.size = Vector2i(size * scale)
				view.size_2d_override = Vector2i(canvas_for(size))
				view.size_2d_override_stretch = true
				view.own_world_3d = true
				view.msaa_3d = Viewport.MSAA_4X
				view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				root.add_child(view)
				view.add_child(backdrop(back, what.begins_with("race")))
				view.add_child(make(what))
				for k in 40:
					await process_frame
				await RenderingServer.frame_post_draw
				var picture := view.get_texture().get_image()
				picture.convert(Image.FORMAT_RGBA8)
				var file := "%s/%s_%s_%s.png" % [out, what.replace(":", "_"), size_text, back]
				picture.save_png(file)
				print("SAVED ", file)
				sheet.append(picture)
				view.queue_free()
	if _args.has("sheet"):
		var gap := int(24 * scale)
		var wide := gap
		var tall := 0
		for picture in sheet:
			wide += picture.get_width() + gap
			tall = maxi(tall, picture.get_height())
		var all := Image.create(wide, tall + gap * 2, false, Image.FORMAT_RGBA8)
		all.fill(Color("20303a"))
		var x := gap
		for picture in sheet:
			all.blit_rect(picture, Rect2i(Vector2i.ZERO, picture.get_size()), Vector2i(x, gap))
			x += picture.get_width() + gap
		all.save_png(_args["sheet"])
		print("SHEET ", _args["sheet"])
	print("DONE")
	quit()


# ---------------------------------------------------------------- made-up data

static func icon(name: String) -> Texture2D:
	return load("res://models/items/icon_%s.png" % name)


static func jelly(triple := false) -> Texture2D:
	return icon("jelly_triple" if triple else "jelly")


static func shark() -> Texture2D:
	return icon("shark")


## What a penguin of one kind is made from. Kinds that aren't in models/penguin yet show as ours.
static func model_path(look: Dictionary) -> String:
	var path := "res://models/penguin/penguin_%s.glb" % look.get("kind", "ours")
	return path if ResourceLoader.exists(path) else MODEL


static func dress(model: Node3D, look: Dictionary) -> void:
	var bones := model.get_node("penguin_rig/Skeleton3D")
	var kind: String = model.get_meta("kind", "ours")
	var clothes: Material = null
	if kind != "ours":
		var sample: Node = (load(MODEL) as PackedScene).instantiate()
		clothes = sample.get_node("penguin_rig/Skeleton3D/hat").mesh.surface_get_material(0)
		sample.free()
	for part: Node3D in bones.get_children():
		if part.name != &"penguin":
			part.visible = str(part.name) in [look["head"], look["body"]]
			if clothes != null and part is MeshInstance3D:
				part.set_surface_override_material(0, clothes)
	var body: MeshInstance3D = bones.get_node("penguin")
	var skin: BaseMaterial3D = body.mesh.surface_get_material(0)
	if kind != "ours":
		skin = skin.duplicate()
		skin.albedo_texture = load("res://models/penguin/%s.png" % (COLOURS[look["colour"]].replace("penguin_", "penguin_%s_" % kind) if int(look["colour"]) > 0 else "penguin_" + kind))
		var crest := "crest_tucked_hat" if look["head"] == "hat" else ("crest" if look["head"] == "" else "crest_tucked_band")
		for name: String in ["crest", "crest_tucked_hat", "crest_tucked_band"]:
			if bones.has_node(name):
				bones.get_node(name).visible = name == crest
				bones.get_node(name).set_surface_override_material(0, skin)
	elif int(look["colour"]) > 0:
		skin = skin.duplicate()
		skin.albedo_texture = load("res://models/penguin/%s.png" % COLOURS[look["colour"]])
	body.set_surface_override_material(0, skin)


static func penguin(look: Dictionary, clip: String) -> Node3D:
	var model: Node3D = (load(model_path(look)) as PackedScene).instantiate()
	model.set_meta("kind", look.get("kind", "ours") if model_path(look) != MODEL else "ours")
	dress(model, look)
	var player: AnimationPlayer = model.get_node("AnimationPlayer")
	if player.has_animation(clip):
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		player.play(clip)
	return model


## A made-up map: a loop with a split, a crossing with a gap, and a launch.
static func course() -> Dictionary:
	var loop := PackedVector2Array()
	for k in 61:
		var t := TAU * k / 60.0
		loop.append(Vector2(50.0 + 44.0 * sin(t) * (1.0 + 0.25 * cos(2.0 * t)), 70.0 - 58.0 * cos(t) + 14.0 * sin(3.0 * t)))
	var low := loop.slice(0, 22)
	var gap_side := loop.slice(22, 41)
	var rest := loop.slice(47, 61)
	var split := PackedVector2Array()
	for k in 13:
		var t := k / 12.0
		split.append(loop[24].lerp(loop[38], t) + Vector2(0, -26.0 * sin(t * PI)))
	var dots := PackedVector2Array()
	for k in range(1, 6):
		dots.append(loop[40].lerp(loop[47], k / 6.0) + Vector2(-5, 0) * sin(k / 6.0 * PI))
	return {"lines": [low, gap_side, split, rest], "dots": dots, "start": {"at": loop[4], "way": loop[5] - loop[3]}, "loop": loop}


static func racers(count := 8) -> Array:
	var loop: PackedVector2Array = course()["loop"]
	var out: Array = []
	var spots := [36, 34, 31, 12, 11, 10, 55, 50]
	for k in count:
		out.append({"at": loop[spots[k]], "look": LOOKS[k], "me": k == 2})
	out[2]["look"] = LOOKS[0]
	out[0]["look"] = LOOKS[2]
	return out


## The eight place signs in a row, over whatever is behind.
static func places() -> Control:
	var out := Control.new()
	out.set_anchors_preset(Control.PRESET_FULL_RECT)
	out.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	out.resized.connect(func() -> void:
		if out.get_child_count() > 0:
			return
		var u := out.size.x / 480.0
		for k in 8:
			var one: Control = load(FOLDER % "plate").new()
			one.u = u
			one.long = false
			one.number_size = 0.74
			one.number_move = Vector2(0, 1)
			one.snowy = true
			one.snow_at = Vector3(0.5, 0.10, 0.84)
			one.size = Vector2(109, 94) * u
			one.position = Vector2(8 + (k % 4) * 118, 12 + (k / 4) * 106) * u
			out.add_child(one)
			one.set_place(k + 1))
	return out


## A jelly, three jellies and the shark on their buttons, big, then 48 points wide.
static func new_items() -> Control:
	var out := Control.new()
	out.set_anchors_preset(Control.PRESET_FULL_RECT)
	out.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	out.resized.connect(func() -> void:
		if out.get_child_count() > 0:
			return
		var u := out.size.x / 360.0
		for k in 6:
			var small := k > 2
			var one: Control = load(FOLDER % "item_button").new()
			one.u = u * (48.0 / 84.0 if small else 1.0)
			one.size = Vector2(84, 84) * one.u
			one.position = Vector2(62 + (k % 3) * 118, 172 if small else 66) * u - one.size * 0.5
			out.add_child(one)
			one.set_item([jelly(), jelly(true), shark()][k % 3], [1, 3, 0][k % 3], 1.0, k % 3 < 2)
			one.set_hold(k % 3 == 2))
	return out


## Every action button and item button in two rows, for the pictures.
static func gallery() -> Control:
	var out := Control.new()
	out.set_anchors_preset(Control.PRESET_FULL_RECT)
	out.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	out.resized.connect(func() -> void:
		if out.get_child_count() > 0:
			return
		var actions := ["tuck", "jump", "dive", "trick"]
		var u := out.size.x / 700.0
		for k in 4:
			var one: Control = load(FOLDER % "action_button").new()
			one.u = u
			one.size = Vector2(124, 124) * u
			one.position = Vector2(58 + k * 153, 8) * u
			out.add_child(one)
			one.set_state(actions[k])
		for k in ITEMS.size():
			var one: Control = load(FOLDER % "item_button").new()
			one.u = u
			one.size = Vector2(84, 84) * u
			one.position = Vector2(12 + k * 98.5, 146) * u
			out.add_child(one)
			one.set_item(icon(ITEMS[k]), 3 if ITEMS[k] == "sardines" else 0, 0.55 if ITEMS[k] == "shrimp" else 1.0))
	return out


static func make(what: String) -> Control:
	if what == "places":
		return places()
	if what == "new_items":
		return new_items()
	if what == "gallery":
		return gallery()
	var bits := what.split(":")
	var n := int(bits[1]) if bits.size() > 1 else 0
	var screen: Control = load(FOLDER % bits[0]).new()
	screen.ready.connect(func() -> void: fill(screen, bits[0], n))
	return screen


static func fill(screen: Control, what: String, n: int) -> void:
	match what:
		"race":
			var sets: Array = [
				{"place": 3, "lap": 2, "laps": 3, "action": "tuck", "item": icon("mackerel"), "link": ""},
				{"place": 1, "lap": 1, "laps": 3, "action": "jump", "on_foot": true, "item": icon("sardines"), "count": 3},
				{"place": 8, "lap": 3, "laps": 3, "action": "dive", "on_foot": true, "item": icon("shrimp"), "ready": 0.55, "link": "lost"},
				{"place": 5, "lap": 2, "laps": 3, "action": "trick", "item": icon("squid"), "link": "back"},
				{"place": 2, "lap": 2, "laps": 3, "action": "tuck", "item": icon("pufferfish"), "link": "wait"},
				{"place": 4, "lap": 1, "laps": 1, "action": "tuck", "held": true, "item": null},
				{"place": 7, "lap": 10, "laps": 10, "action": "jump", "item": icon("ice_crystal")},
				{"place": 6, "lap": 3, "laps": 3, "action": "jump", "item": icon("snowball")},
				{"place": 2, "lap": 2, "laps": 3, "action": "tuck", "item": jelly(true), "count": 3, "out": true, "can_throw_ahead": true},
				{"place": 2, "lap": 2, "laps": 3, "action": "jump", "item": jelly(), "count": 1, "out": true, "can_throw_ahead": true},
				{"place": 8, "lap": 1, "laps": 3, "action": "tuck", "item": shark(), "hold": true},
				{"place": 6, "lap": 1, "laps": 3, "action": "tuck", "item": shark(), "hold": true, "riding": true, "ride_left": 0.72},
				{"place": 5, "lap": 1, "laps": 3, "action": "jump", "item": shark(), "hold": true, "riding": true, "ride_left": 0.21},
				{"place": 4, "lap": 2, "laps": 3, "action": "tuck", "item": jelly()},
				{"place": 1, "lap": 3, "laps": 3, "action": "tuck", "item": icon("ice_crystal")},
				{"place": 3, "lap": 1, "laps": 3, "action": "jump", "item": icon("snowball")},
				{"place": 2, "lap": 1, "laps": 1, "action": "tuck", "item": null},
			]
			screen.show_race(sets[n % sets.size()])
			screen.map.set_course(course())
			screen.map.set_racers(racers())
			if n == 1:
				screen.big.show_text("3")
			elif n == 2:
				screen.big.show_text("GO")
			elif n in [3, 9, 12]:
				screen.set_swapped(true)
			elif n == 5:
				screen.finish(4)
			elif n == 16:
				screen.finish(2)
			if n in [7, 8, 9]:
				# as if a thumb were steering down and to the left
				var at: Vector2 = screen.steering.home + Vector2(20, -10) * screen.u
				screen.steering.press(0, at)
				screen.steering.drag(0, at + Vector2(-24, 34) * screen.u)
		"title":
			screen.stage.set_model(penguin(LOOKS[0], "stand"))
			screen.set_player_name(["Pebble", "", "Zoë Müller-Ø", "WWWWWWWWWWWWWWWWWWWWWWWW", "Пингвин"][n % 5])
			screen.show_grand_prix(n == 1)
		"wardrobe":
			var now: Dictionary = [{"kind": "ours", "colour": 1, "head": "hat", "body": "scarf"}, {"kind": "ours", "colour": 1, "head": "hat", "body": "scarf"},
				{"kind": "macaroni", "colour": 0, "head": "", "body": "cape"}, {"kind": "emperor", "colour": 2, "head": "goggles", "body": ""}, {"kind": "emperor", "colour": 3, "head": "hat", "body": "scarf"}][n % 5]
			screen.stage.set_model(penguin(now, "stand"))
			if n >= 1:
				screen.set_kinds(["ours", "emperor", "magellanic", "macaroni", "chinstrap"])
			screen.set_look(now)
			screen.changed.connect(func(look: Dictionary) -> void:
				if screen.stage.model.get_meta("kind", "ours") != look["kind"]:
					screen.stage.set_model(penguin(look, "stand"))
				else:
					dress(screen.stage.model, look))
		"course":
			screen.set_course({"name": ["Shiverstone Peak", "Glacial Pass", "", "Aurora Highway"][n % 4], "picture": null, "map": course(), "best": 83.42 if n != 1 else -1.0})
			screen.set_level(2)
		"friends":
			var rooms: Array = []
			for k in 4:
				rooms.append({"code": "ABC%d" % (k + 2), "host": NAMES[k + 1], "look": LOOKS[k], "course": ["Shiverstone Peak", "Glacial Pass", "Aurora Highway", ""][k], "players": k * 2 + 1, "max": 8, "racing": k == 1})
			screen.set_rooms([rooms, null, []][n % 3])
			screen.set_problem(["", "gone", "lost"][n % 3])
		"keypad":
			screen.open("K7Q")
			screen._type("2")
		"lobby":
			var players: Array = []
			for k in 8:
				players.append({"name": NAMES[k], "look": LOOKS[k], "host": k == 0, "me": k == (0 if n == 0 else 2), "ready": k in [1, 2, 4, 7], "away": k == 5})
			screen.set_room({"code": "K7Q2", "players": players, "host": n == 0, "open": true, "ready": n == 1, "racing": n == 2, "can_start": true, "course": "Shiverstone Peak", "level": 2})
		"pause":
			screen.set_state({"alone": n != 2, "grand_prix": n == 1, "swapped": n == 2})
		"dialog":
			screen.ask(["i_leave", "i_cup"])
		"results":
			var rows: Array = []
			for k in 8:
				rows.append({"name": NAMES[k], "look": LOOKS[k], "time": 81.37 + k * 1.93 if k < 7 else -1.0, "me": k == 2})
			screen.set_results({"rows": rows, "alone": n == 0, "host": n != 2})
		"grand_prix":
			if n == 0:
				var rows: Array = []
				for k in 8:
					rows.append({"name": NAMES[k], "look": LOOKS[k], "me": k == 2, "points": [10, 8, 6, 5, 4, 3, 2, 1][(k + 2) % 8], "total": 36 - k * 4, "was": (k + 1) % 8})
				screen.set_standings({"race": 3, "races": 4, "rows": rows})
			else:
				var three: Array = []
				for k in 3:
					three.append({"name": NAMES[k], "look": LOOKS[k], "model": penguin(LOOKS[k], "cheer_stand")})
				screen.set_podium(three)


# ---------------------------------------------------------------- something to put behind

## A sky and a bend of track. In a race there are penguins too, seen as in the game.
static func backdrop(kind: String, race: bool) -> Node3D:
	var out := Node3D.new()
	var air := Environment.new()
	var sky := Sky.new()
	var image := Image.load_from_file(ProjectSettings.globalize_path("res://art/ready/skies/textures/sky/%s.png" % SKIES[kind]))
	if image != null:
		var material := PanoramaSkyMaterial.new()
		material.panorama = ImageTexture.create_from_image(image)
		sky.sky_material = material
	else:
		sky.sky_material = ProceduralSkyMaterial.new()
	air.background_mode = Environment.BG_SKY
	air.sky = sky
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = {"snow": Color(0.85, 0.92, 1), "beach": Color(1, 0.95, 0.85), "night": Color(0.4, 0.5, 0.8)}[kind]
	air.ambient_light_energy = 0.7
	var holder := WorldEnvironment.new()
	holder.environment = air
	out.add_child(holder)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, -0.6, 0.0)
	sun.light_energy = 0.35 if kind == "night" else 0.9
	out.add_child(sun)
	var ground: Color = {"snow": Color(0.95, 0.97, 1.0), "beach": Color(0.96, 0.87, 0.62), "night": Color(0.16, 0.2, 0.36)}[kind]
	var ice: Color = {"snow": Color(0.36, 0.72, 0.76), "beach": Color(0.24, 0.72, 0.78), "night": Color(0.1, 0.3, 0.42)}[kind]
	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 60
	var shape := [Vector2(-40, 2.4), Vector2(-7, 2.0), Vector2(-5.6, 1.6), Vector2(-4.6, 0.5), Vector2(-2, 0), Vector2(2, 0), Vector2(4.6, 0.5), Vector2(5.6, 1.6), Vector2(7, 2.0), Vector2(40, 2.4)]
	for r in rows:
		for c in shape.size() - 1:
			var color := ground if c < 2 or c > 6 else ice
			for step: Array in [[0, 0], [1, 1], [0, 1], [0, 0], [1, 0], [1, 1]]:
				var z := -float(r + step[0]) * 2.0 + 8.0
				var p: Vector2 = shape[c + step[1]]
				road.set_color(color)
				road.add_vertex(Vector3(p.x + z * z * 0.0016, p.y + z * 0.17, z))
	road.generate_normals()
	var slope := MeshInstance3D.new()
	slope.mesh = road.commit()
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.roughness = 0.6
	slope.material_override = paint
	out.add_child(slope)
	var camera := Camera3D.new()
	camera.fov = 62.0
	camera.current = true
	out.add_child(camera)
	if race:
		camera.look_at_from_position(Vector3(0, 4.6, 7.0), Vector3(0, -0.2, -5.0))
		var spots := [Vector3(0, 0.55, 0), Vector3(-1.6, -1.1, -9), Vector3(1.8, -1.7, -13)]
		for k in 3:
			var model := penguin(LOOKS[k], "slide")
			model.position = spots[k]
			out.add_child(model)
	else:
		camera.look_at_from_position(Vector3(0, 5.2, 8.0), Vector3(0, 3.6, -8.0))
	return out
