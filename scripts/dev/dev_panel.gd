extends Control
## The dev page's panel and its numbers on screen. It's drawn and worked by hand, because
## Godot's own buttons and sliders only follow the first finger: here each finger is
## followed separately, so one thumb can steer while another finger moves a slider. A finger
## that starts here never reaches the race controls, and the other way round.
##
## On an upright phone it's a strip across the upper half; sideways, the top left. Both stay
## clear of the stick, the big button, the item button and pause (touch_pad.gd's layout()).

const Settings := preload("res://scripts/dev/dev_settings.gd")
const Items := preload("res://scripts/items.gd")
const Looks := preload("res://scripts/looks.gd")

const TOOLS: Array[String] = ["Go to", "Me", "Item tools", "Dummies", "Time and race", "Numbers and lines", "Presets"]
const BACK := Color(0.04, 0.14, 0.21, 0.9)
const CARD := Color(0.10, 0.27, 0.38, 0.95)
const ON := Color(0.95, 0.62, 0.2)
const INK := Color(1, 1, 1)
const DIM := Color(0.72, 0.84, 0.92)
const EDGE := 12.0
const BAR := Vector2(112, 62)
const HEAD := 64.0
const ROW := 112.0
const BUTTON := 62.0
## A finger that moves further than this isn't a tap.
const TAP := 14.0

var dev: Node
var open := false
var tab := "Slide"

var _font: Font
var _menu := false
var _tip := ""
var _scroll := 0.0
var _most_scroll := 0.0
var _said := ""
var _said_until := 0.0
## What can be touched, as drawn: [area, what it does, kind, setting].
var _spots: Array = []
var _list_spots: Array = []
## The list cuts off whatever is outside it; messages go on top of everything.
var _inner: Control
var _over: Control
## What is being drawn on.
var _ink: CanvasItem
var _fingers := {}
var _redraw_at := 0.0
var _delete := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	_font = ThemeDB.fallback_font
	_ink = self
	_inner = _layer(_draw_list)
	_inner.clip_contents = true
	_over = _layer(_draw_message)
	_over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	draw.connect(func() -> void:
		_inner.queue_redraw()
		_over.queue_redraw())
	resized.connect(func() -> void:
		_fingers.clear()
		queue_redraw())


func _layer(what: Callable) -> Control:
	var out := Control.new()
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(out)
	out.draw.connect(what)
	return out


func _live() -> bool:
	return visible and dev.main.state == "race" and not dev.main.paused and not dev.text.is_open()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec() * 0.001
	if not _live():
		_fingers.clear()
	visible = dev.main.state == "race" and not dev.main.paused
	# the picture moves over, so the penguin isn't behind the panel
	var cam: Camera3D = dev.main.cam
	cam.v_offset = 2.3 if open and size.y > size.x else 0.0
	cam.h_offset = -1.3 if open and size.x > size.y else 0.0
	_inner.visible = open
	if open:
		_inner.position = _list().position
		_inner.size = _list().size
	var off: Array[Rect2] = _bar()
	if open:
		off.append(area())
	dev.main.hud.pad.keep_off = off if visible else ([] as Array[Rect2])
	if now > _redraw_at:
		_redraw_at = now + 0.16
		queue_redraw()


func say(message: String) -> void:
	_said = message
	_said_until = Time.get_ticks_msec() * 0.001 + 4.0
	queue_redraw()


# ---------------------------------------------------------------- where things are

func _bar() -> Array[Rect2]:
	# beside the place and lap
	var from := Vector2(float(dev.main.hud.pad.layout(size)["signs"]) + EDGE, EDGE)
	return [Rect2(from, BAR), Rect2(from + Vector2(BAR.x + 10.0, 0.0), BAR)]


## Where the panel is when it's open.
func area() -> Rect2:
	var pad: Dictionary = dev.main.hud.pad.layout(size)
	var top: float = _bar()[0].end.y + 8.0
	if size.y > size.x:
		# above the item button, and at most half the screen
		top = maxf(top, pad["pause"].y + float(pad["pause_r"]) * 1.15 + 8.0)
		var low: float = pad["item"].y - float(pad["item_r"]) * 1.15 - 8.0
		return Rect2(0.0, top, size.x, minf(size.y * 0.5, low - top))
	var above: float = pad["steer"].y - float(pad["unit"]) * 1.1 - 8.0
	return Rect2(0.0, top, size.x * 0.5, above - top)


func _list() -> Rect2:
	var all := area()
	return Rect2(all.position + Vector2(0.0, HEAD), all.size - Vector2(0.0, HEAD))


# ---------------------------------------------------------------- fingers

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _live():
			var here: Vector2 = event.position
			if not (_bar().any(func(r: Rect2) -> bool: return r.has_point(here)) or (open and area().has_point(here))):
				return
			_fingers[event.index] = {"from": here, "last": here, "spot": _spot_at(here), "moved": ""}
			accept()
		elif _fingers.has(event.index):
			var finger: Dictionary = _fingers[event.index]
			_fingers.erase(event.index)
			if finger["moved"] == "" and not event.canceled and not (finger["spot"] as Array).is_empty() and finger["spot"][2] == "tap":
				(finger["spot"][1] as Callable).call()
			accept()
			queue_redraw()
	elif event is InputEventScreenDrag and _fingers.has(event.index):
		_drag(_fingers[event.index], event.position)
		accept()
		queue_redraw()
	elif event is InputEventMouseButton and open and _live() and event.pressed and area().has_point(event.position) \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_scroll = clampf(_scroll + (70.0 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -70.0), 0.0, _most_scroll)
		queue_redraw()


func accept() -> void:
	get_viewport().set_input_as_handled()


func _spot_at(here: Vector2) -> Array:
	if open and _list().has_point(here):
		for k in range(_list_spots.size() - 1, -1, -1):
			if (_list_spots[k][0] as Rect2).has_point(here):
				return _list_spots[k]
		return []
	# later ones are drawn on top
	for k in range(_spots.size() - 1, -1, -1):
		if (_spots[k][0] as Rect2).has_point(here):
			return _spots[k]
	return []


func _drag(finger: Dictionary, here: Vector2) -> void:
	var far: Vector2 = here - finger["from"]
	if finger["moved"] == "":
		if far.length() < TAP:
			return
		# across a slider changes it; anything else scrolls the list
		var spot: Array = finger["spot"]
		var slides: bool = not spot.is_empty() and spot[2] == "slide" and absf(far.x) > absf(far.y)
		finger["moved"] = "slide" if slides else "scroll"
		finger["last"] = here
		if slides:
			finger["value"] = float(dev.settings.all[spot[3]]["value"])
		return
	if finger["moved"] == "scroll":
		_scroll = clampf(_scroll - (here.y - finger["last"].y), 0.0, _most_scroll)
	else:
		# from where it was, not jumping to the finger
		var key: String = finger["spot"][3]
		var most: float = dev.settings.all[key]["most"]
		var width: float = (finger["spot"][0] as Rect2).size.x
		finger["value"] = maxf(0.0, float(finger["value"]) + (here.x - finger["last"].x) / width * most)
		# to a round number, in about 400 steps or more
		var step := pow(10.0, floorf(log(most / 400.0) / log(10.0)))
		dev.settings.put(key, snappedf(minf(finger["value"], maxf(most, float(dev.settings.all[key]["value"]))), step))
	finger["last"] = here


# ---------------------------------------------------------------- what's in each tab

## The rows of the tab that's open. A row is ["set", key], ["note", text], or
## ["buttons", how many across, [[words, what it does, is it on, can it be used], ...]].
func _rows() -> Array:
	var out: Array = []
	var d := dev
	if _menu:
		var tabs: Array = []
		for name: String in Settings.TABS:
			var n: int = d.settings.count(name)
			tabs.append([name + ("" if n == 0 else "  (%d)" % n), _open_tab.bind(name), name == tab, true])
		var tools: Array = []
		for name in TOOLS:
			tools.append([name, _open_tab.bind(name), name == tab, true])
		out.append(["note", "Tools"])
		out.append(["buttons", 2, tools])
		out.append(["note", "Settings (the number is how many are changed)"])
		out.append(["buttons", 2, tabs])
		return out
	match tab:
		"Go to":
			out.append(["note", "Course (changing it can take a few seconds)"])
			var tracks: Array = []
			for which: Array in d.courses():
				tracks.append([which[1], d.set_course.bind(which[0]), which[0] == d.course_id, true])
			out.append(["buttons", 2, tracks])
			out.append(["note", "How fast to arrive. “Normal” is each place's own speed. Retry, beside the Panel button, goes back to the last place at the same speed."])
			out.append(["buttons", 3, _choices({"still": "Still", "normal": "Normal", "fast": "Fast"}, d.go_speed, func(v: String) -> void: d.go_speed = v)])
			var all: Array = []
			for spot: Array in d.places():
				all.append([spot[0], d.go_to.bind(spot[1], spot[2], spot[3], spot[4]), false, not d.from_start])
			if d.from_start:
				out.append(["note", "These don't work during a race. Turn off “Race from the start” in Time and race."])
			out.append(["buttons", 2, all])
		"Me":
			out.append(["note", "Kind of penguin (changing it starts again where you are)"])
			var kinds: Array = []
			for k in Looks.KINDS.size():
				kinds.append([Looks.KINDS[k].capitalize(), d.set_kind.bind(k), Looks.kind(d.main.skin) == k, true])
			out.append(["buttons", 2, kinds])
			out.append(["note", "Pose. The game's own rules still apply: it may stand up or slip over again."])
			out.append(["buttons", 3, [["Belly", d.pose.bind("belly"), false, true], ["Butt", d.pose.bind("butt"), false, true], ["On foot", d.pose.bind("foot"), false, true]]])
			out.append(["note", "State. Small, ice and flashing end as usual, or with another tap."])
			out.append(["buttons", 2, [["Small", d.become.bind("small"), d.mine()["node"].small_left > 0.0, true], ["Ice", d.become.bind("ice"), d.mine()["node"].ice_left > 0.0, true],
				["Flashing", d.become.bind("flash"), d.mine()["node"].safe_left > 0.0, true], ["Dizzy", d.become.bind("dizzy"), false, true]]])
			out.append(["note", "Hit me. These come at you for real. Stay still or go straight, or they may miss. Being small works straight away."])
			out.append(["buttons", 2, [["Snowball", d.hit_me.bind("snowball"), false, true], ["Squid ink", d.hit_me.bind("squid"), false, true],
				["Pufferfish", d.hit_me.bind("pufferfish"), false, true], ["Be shrunk", d.hit_me.bind("shrimp"), false, true]]])
		"Item tools":
			out.append(["note", "Give me one"])
			out.append(["buttons", 2, _items(d.give, "")])
			out.append(["note", "Never run out of"])
			out.append(["buttons", 2, _items(d.set_unlimited, d.unlimited)])
			out.append(["buttons", 1, [["No waiting (bubbles and shrimp)", func() -> void: d.no_waits = not d.no_waits, d.no_waits, true]]])
			out.append(["note", "Put a bubble ahead. “Mixed” changes item as usual; the others show one item, with a set spot's band."])
			out.append(["buttons", 2, [["Mixed", d.put_bubble.bind(""), false, true]] + _items(d.put_bubble, "")])
			out.append(["buttons", 2, [["Pop the nearest", d.pop_bubble, false, true], ["Remove bubbles", d.clear_bubbles, false, true]]])
			out.append(["note", "Mixed bubbles always show"])
			out.append(["buttons", 2, _items(d.set_bubble_always, d.bubble_always)])
			out.append(["note", "Not ready yet: the jellies, the shark, the new bouncing snowball, and wearing the ice crown. Removed bubbles come back with the next restart."])
		"Dummies":
			out.append(["note", "How many dummies (changing this starts again where you are)"])
			out.append(["buttons", 3, [["Fewer", func() -> void: d.set_dummies(d.dummies - 1), false, d.dummies > 0], [str(d.dummies), func() -> void: pass, false, false],
				["More", func() -> void: d.set_dummies(d.dummies + 1), false, d.dummies < d.DUMMY_MOST]]])
			out.append(["note", "What they do"])
			out.append(["buttons", 2, _choices({"still": "Stand still", "follow": "Follow the track", "beside": "Stay beside me"}, d.dummy_mode, d.set_dummy_mode)
				+ [["Race (not ready)", func() -> void: say("Computer racers don't work on the new track yet."), false, false]]])
			out.append(["note", "Speed when following the track: %.0f m/s" % d.dummy_speed])
			out.append(["buttons", 2, [["Slower", func() -> void: d.dummy_speed = maxf(0.0, d.dummy_speed - 2.0), false, true], ["Faster", func() -> void: d.dummy_speed = minf(60.0, d.dummy_speed + 2.0), false, true]]])
			out.append(["buttons", 2, [["Put them ahead", d.gather.bind(true), false, d.dummies > 0], ["Put them behind", d.gather.bind(false), false, d.dummies > 0]]])
			out.append(["note", "A dummy uses an item on you. It's moved to a good spot first. Mackerel and sardines only make it go faster."])
			out.append(["buttons", 2, _items(d.dummy_uses, "", d.dummies > 0)])
		"Time and race":
			out.append(["buttons", 2, [["Play" if d.frozen else "Pause", func() -> void: d.set_frozen(not d.frozen), d.frozen, true], ["One step", d.step, false, true]]])
			out.append(["note", "Game speed: %.1fx" % d.slow])
			var speeds: Array = []
			for value: float in [0.1, 0.2, 0.3, 0.5, 0.75, 1.0]:
				speeds.append(["%sx" % String.num(value, 2), d.set_slow.bind(value), is_equal_approx(d.slow, value), true])
			out.append(["buttons", 3, speeds])
			out.append(["note", "A normal race: countdown, three laps and a finish. Turn it off to go back to the open track."])
			out.append(["buttons", 1, [["Race from the start", func() -> void: d.set_from_start(not d.from_start), d.from_start, true]]])
		"Numbers and lines":
			out.append(["note", "Numbers on screen"])
			var numbers: Array = []
			for key: String in d.READOUTS:
				numbers.append([d.READOUTS[key], _toggle_number.bind(key), d.show[key], true])
			out.append(["buttons", 2, numbers])
			out.append(["note", "Lines in the world. Edges: blue wall, yellow soft, pink rail, red drop. Ground: pink is what the penguin feels, yellow is the true curve."])
			var kinds: Array = []
			for kind: String in d.lines.KINDS:
				kinds.append([d.lines.KINDS[kind], d.lines.toggle.bind(kind), d.lines.on[kind], true])
			out.append(["buttons", 2, kinds])
		"Presets":
			var n: int = d.settings.count()
			out.append(["note", "%s. Changes stay on this device after you close the page." % ("Nothing is changed" if n == 0 else ("1 setting is changed" if n == 1 else "%d settings are changed" % n))])
			out.append(["buttons", 2, [["Copy changes", _copy, false, true], ["Paste changes", _paste, false, true],
				["Save as a preset", _save_preset, false, true], ["Reset everything", _reset_all, _delete == "everything", true]]])
			for name: String in d.settings.presets:
				out.append(["note", name])
				out.append(["buttons", 3, [["Load", _load_preset.bind(name), false, true], ["Rename", _rename_preset.bind(name), false, true],
					["Sure?" if _delete == "preset " + name else "Delete", _delete_preset.bind(name), _delete == "preset " + name, true]]])
		_:
			if tab == "Computer racers":
				out.append(["note", "Computer racers don't work on the new track yet, so you can't try these here for now."])
			for key: String in d.settings.order:
				if d.settings.all[key]["tab"] == tab:
					out.append(["set", key])
					if key == "pen.air_slow":
						var quick: Array = []
						for value: float in [0.0, 0.05, 0.1]:
							quick.append([Settings.show(value), d.settings.put.bind(key, value), is_equal_approx(float(d.settings.all[key]["value"]), value), true])
						out.append(["buttons", 3, quick])
						if not d.mine().is_empty() and d.mine()["node"].grounded and not d.mine()["node"].on_foot:
							out.append(["note", "Steady speed on this slope: %.1f m/s" % d.steady_speed()])
						else:
							out.append(["note", "The steady speed shows here while you're sliding."])
	return out


func _choices(names: Dictionary, now: String, act: Callable) -> Array:
	var out: Array = []
	for id: String in names:
		out.append([names[id], act.bind(id), id == now, true])
	return out


func _items(act: Callable, now: String, can := true) -> Array:
	var out: Array = []
	for id in Items.IDS:
		out.append([dev.ITEM_NAMES[id], act.bind(id), id == now, can])
	return out


func _open_tab(name: String) -> void:
	tab = name
	_menu = false
	_tip = ""
	_scroll = 0.0
	_delete = ""


func _step_tab(by: int) -> void:
	var all: Array[String] = TOOLS + Settings.TABS
	_open_tab(all[posmod(all.find(tab) + by, all.size())])


func _toggle_open() -> void:
	open = not open
	_menu = false
	_tip = ""
	_delete = ""


func _toggle_menu() -> void:
	_menu = not _menu
	_tip = ""
	_scroll = 0.0


func _toggle_number(key: String) -> void:
	dev.show[key] = not dev.show[key]
	dev.save_view()


func _show_tip(key: String) -> void:
	_tip = key


func _type(key: String) -> void:
	var row: Dictionary = dev.settings.all[key]
	dev.text.ask("%s%s\nDefault %s. %s" % [row["label"], "" if row["unit"] == "" else " (%s)" % row["unit"], Settings.show(row["default"]), dev.settings.limit_text(key)],
		Settings.show(row["value"]), "Set", func(text: String) -> void:
			var word := text.strip_edges().replace(",", ".")
			if word.length() > 15 or not word.is_valid_float() or not is_finite(word.to_float()):
				say("“%s” isn't a number." % word.substr(0, 20))
				return
			dev.settings.put(key, word.to_float())
			if not is_equal_approx(float(row["value"]), word.to_float()):
				say(dev.settings.limit_text(key)), false, true)


func _flip(key: String) -> void:
	dev.settings.put(key, not dev.settings.all[key]["value"])


func _copy() -> void:
	dev.text.ask("What's changed, with the old and new numbers. Tap Copy, or select the text.", dev.settings.as_text(), "", func(_t: String) -> void: pass, true)


func _paste() -> void:
	dev.text.ask("Paste changes here. Anything that isn't in the text goes back to its default.", "", "Load", func(text: String) -> void:
		var result: Dictionary = dev.settings.read_text(text)
		var skipped: Array = result["skipped"]
		if skipped.is_empty():
			say("Loaded. Settings read: %d" % int(result["used"]) if int(result["used"]) > 0 else "There were no settings in that, so nothing changed.")
			return
		var head := "Settings loaded: %d. These lines were skipped or changed:" % int(result["used"]) if int(result["used"]) > 0 else "Nothing was loaded, and nothing changed:"
		dev.text.ask.call_deferred(head, "\n".join(skipped), "", func(_t: String) -> void: pass, true), true)


func _save_preset() -> void:
	dev.text.ask("A name for this preset. The same name replaces the old one.", "Preset %d" % (dev.settings.presets.size() + 1), "Save", func(text: String) -> void:
		var name := _clean(text)
		if name != "":
			dev.settings.save_preset(name)
			say("Saved “%s”." % name))


func _load_preset(name: String) -> void:
	dev.settings.load_preset(name)
	say("Loaded “%s”." % name)


func _rename_preset(name: String) -> void:
	dev.text.ask("A new name for “%s”" % name, name, "Rename", func(text: String) -> void:
		var new_name := _clean(text)
		if new_name == "" or new_name == name:
			return
		if dev.settings.presets.has(new_name):
			say("There's already one called “%s”." % new_name)
			return
		dev.settings.rename_preset(name, new_name))


## A second tap, on the same thing, is the confirm.
func _delete_preset(name: String) -> void:
	if _delete != "preset " + name:
		_delete = "preset " + name
		return
	_delete = ""
	dev.settings.delete_preset(name)


func _reset_all() -> void:
	if _delete != "everything":
		_delete = "everything"
		say("Tap again to reset every setting. Presets are kept.")
		return
	_delete = ""
	dev.settings.reset_all()
	say("Everything is back to its default.")


func _clean(text: String) -> String:
	return text.strip_edges().replace("\n", " ").substr(0, 24)


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	_spots.clear()
	if dev.mine().is_empty():
		return
	var bar := _bar()
	if open:
		_draw_panel()
	_button(bar[0], "Close" if open else "Panel", _toggle_open, open, true)
	_button(bar[1], "Retry", dev.retry, false, true)
	_draw_numbers()


func _draw_message() -> void:
	if Time.get_ticks_msec() * 0.001 < _said_until:
		var wide := minf(size.x - 24.0, 620.0)
		var tall := _font.get_multiline_string_size(_said, HORIZONTAL_ALIGNMENT_LEFT, wide - 24.0, 24).y + 20.0
		var top: float = area().end.y - tall - 8.0 if open else _bar()[0].end.y + 10.0
		_over.draw_rect(Rect2(EDGE, top, wide, tall), Color(0.0, 0.0, 0.0, 0.9))
		_over.draw_multiline_string(_font, Vector2(EDGE + 12.0, top + 32.0), _said, HORIZONTAL_ALIGNMENT_LEFT, wide - 24.0, 24)


func _draw_numbers() -> void:
	var rows: PackedStringArray = dev.readout()
	var at := Vector2(EDGE, _bar()[0].end.y + 34.0)
	var wide := size.x - EDGE * 2.0
	var most := rows.size()
	if open:
		# beside it on a wide screen, under it on an upright one, clear of the controls
		if size.x > size.y:
			at = Vector2(area().end.x + 14.0, 130.0)
			wide = size.x - at.x - 200.0
		else:
			at = Vector2(EDGE, area().end.y + 28.0)
			wide = size.x * 0.66
		most = mini(most, 6)
	var widest := 0.0
	for k in most:
		widest = maxf(widest, minf(wide, _font.get_string_size(rows[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x))
	if most > 0:
		draw_rect(Rect2(at.x - 6.0, at.y - 24.0, widest + 12.0, most * 27.0 + 8.0), Color(0.02, 0.10, 0.16, 0.72))
	for k in most:
		draw_string(_font, at, rows[k], HORIZONTAL_ALIGNMENT_LEFT, wide, 20, INK)
		at.y += 27.0


func _draw_panel() -> void:
	var all := area()
	draw_rect(all, BACK)
	var list := _list()
	draw_rect(Rect2(all.position, Vector2(all.size.x, HEAD)), Color(BACK, 1.0))
	var line := Rect2(all.position + Vector2(4, 3), Vector2(BUTTON, HEAD - 6.0))
	if _tip != "":
		_button(Rect2(line.position, Vector2(all.size.x - 8.0, line.size.y)), "Back", _show_tip.bind(""), true, true)
	else:
		_button(line, "<", _step_tab.bind(-1), false, true)
		var n: int = dev.settings.count(tab) if tab in Settings.TABS else 0
		_button(Rect2(line.position + Vector2(BUTTON + 6.0, 0), Vector2(all.size.x - 20.0 - BUTTON * 2.0, line.size.y)),
			"Choose a tab" if _menu else (tab + ("" if n == 0 else "  (%d changed)" % n)), _toggle_menu, true, true)
		_button(Rect2(Vector2(all.end.x - BUTTON - 4.0, line.position.y), line.size), ">", _step_tab.bind(1), false, true)
	if _most_scroll > 0.0:
		var tall := list.size.y * list.size.y / (list.size.y + _most_scroll)
		draw_rect(Rect2(all.end.x - 5.0, list.position.y + (list.size.y - tall) * _scroll / _most_scroll, 5.0, tall), DIM)


func _draw_list() -> void:
	_list_spots.clear()
	if not open or dev.mine().is_empty():
		return
	var all := area()
	_ink = _inner
	_inner.draw_set_transform(-_list().position)
	var list := _list()
	if _tip != "":
		var row: Dictionary = dev.settings.all[_tip]
		var words := "%s\n\n%s\n\nDefault: %s%s. Now: %s. %s" % [row["label"], row["tip"], Settings.show(row["default"]),
			"" if row["unit"] == "" else " " + row["unit"], Settings.show(row["value"]), dev.settings.limit_text(_tip)]
		var tall := _font.get_multiline_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, all.size.x - 32.0, 24).y
		_most_scroll = maxf(0.0, tall + 40.0 - list.size.y)
		_scroll = minf(_scroll, _most_scroll)
		_ink.draw_multiline_string(_font, Vector2(16.0, list.position.y + 30.0 - _scroll), words, HORIZONTAL_ALIGNMENT_LEFT, all.size.x - 32.0, 24)
	else:
		var y := list.position.y - _scroll
		var began := y
		for row: Array in _rows():
			y += _draw_row(row, y, all.size.x, list)
		_most_scroll = maxf(0.0, y - began + 10.0 - list.size.y)
		_scroll = minf(_scroll, _most_scroll)
	_ink = self


## Draws one row if any of it is in the list, and gives back its height.
func _draw_row(row: Array, y: float, wide: float, list: Rect2) -> float:
	match row[0]:
		"note":
			var tall := _font.get_multiline_string_size(row[1], HORIZONTAL_ALIGNMENT_LEFT, wide - 28.0, 22).y + 14.0
			if _fits(y, tall, list):
				_ink.draw_multiline_string(_font, Vector2(14.0, y + 28.0), row[1], HORIZONTAL_ALIGNMENT_LEFT, wide - 28.0, 22, -1, DIM)
			return tall
		"buttons":
			var across: int = row[1]
			var each := (wide - 16.0) / across
			var lines := ceili((row[2] as Array).size() / float(across))
			for k in (row[2] as Array).size():
				var place := Rect2(8.0 + each * (k % across) + 3.0, y + 4.0 + (BUTTON + 6.0) * (k / across), each - 6.0, BUTTON)
				if _fits(place.position.y, BUTTON, list):
					var b: Array = row[2][k]
					_button(place, b[0], b[1], b[2], b[3], list)
			return (BUTTON + 6.0) * lines + 8.0
		"set":
			if _fits(y, ROW, list):
				_draw_setting(row[1], y, wide, list)
			return ROW + 6.0
	return 0.0


func _fits(y: float, tall: float, list: Rect2) -> bool:
	return y + tall > list.position.y and y < list.end.y


func _draw_setting(key: String, y: float, wide: float, list: Rect2) -> void:
	var row: Dictionary = dev.settings.all[key]
	var changed: bool = dev.settings.is_changed(key)
	var card := Rect2(8.0, y + 2.0, wide - 22.0, ROW)
	_ink.draw_rect(card, CARD)
	if changed:
		_ink.draw_rect(Rect2(card.position, Vector2(7.0, ROW)), ON)
	var shown := Settings.show(row["value"])
	var value := Rect2(card.end.x - 128.0, y + 6.0, 122.0, 44.0)
	_ink.draw_string(_font, Vector2(card.position.x + 16.0, y + 26.0), row["label"], HORIZONTAL_ALIGNMENT_LEFT, value.position.x - card.position.x - 24.0, 22, INK)
	var under: String = row["unit"]
	if changed:
		under = "was %s %s" % [Settings.show(row["default"]), row["unit"]]
	_ink.draw_string(_font, Vector2(card.position.x + 16.0, y + 48.0), under, HORIZONTAL_ALIGNMENT_LEFT, value.position.x - card.position.x - 24.0, 18, ON if changed else DIM)
	var is_switch: bool = row["default"] is bool
	_button(value, shown, _flip.bind(key) if is_switch else _type.bind(key), is_switch and row["value"], true, list)
	var low := y + 54.0
	var tip := Rect2(card.end.x - 62.0, low, 56.0, 54.0)
	var back := Rect2(card.end.x - 146.0, low, 80.0, 54.0)
	_button(tip, "?", _show_tip.bind(key), false, true, list)
	if changed:
		_button(back, "Reset", dev.settings.reset.bind(key), true, true, list)
	if is_switch:
		return
	var slide := Rect2(card.position.x + 18.0, low, back.position.x - card.position.x - 34.0, 54.0)
	var middle := slide.position.y + 27.0
	var most: float = row["most"]
	var x := slide.position.x + slide.size.x * clampf(float(row["value"]) / most, 0.0, 1.0)
	var normal := slide.position.x + slide.size.x * clampf(float(row["default"]) / most, 0.0, 1.0)
	_ink.draw_line(Vector2(slide.position.x, middle), Vector2(slide.end.x, middle), Color(0, 0, 0, 0.5), 10.0)
	_ink.draw_line(Vector2(slide.position.x, middle), Vector2(x, middle), ON if changed else DIM, 10.0)
	# the default
	_ink.draw_line(Vector2(normal, middle - 16.0), Vector2(normal, middle + 16.0), INK, 3.0)
	_ink.draw_circle(Vector2(x, middle), 17.0, INK)
	_list_spots.append([_cut(slide.grow_individual(14.0, 0.0, 0.0, 0.0), list), Callable(), "slide", key])


func _cut(rect: Rect2, list: Rect2) -> Rect2:
	return rect.intersection(list)


func _button(place: Rect2, words: String, act: Callable, on: bool, can: bool, list := Rect2()) -> void:
	var seen := place if list.size == Vector2.ZERO else _cut(place, list)
	if seen.size.y <= 0.0:
		return
	_ink.draw_rect(place, (ON if on else Color(0.16, 0.40, 0.55)) if can else Color(0.16, 0.24, 0.30))
	var font_size := 22
	while font_size > 13 and _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > place.size.x - 10.0:
		font_size -= 1
	var baseline := place.position.y + place.size.y * 0.5 + font_size * 0.36
	_ink.draw_string(_font, Vector2(place.position.x, baseline), words, HORIZONTAL_ALIGNMENT_CENTER, place.size.x, font_size, (Color(0.05, 0.12, 0.18) if on else INK) if can else Color(0.6, 0.66, 0.7))
	if can:
		(_spots if list.size == Vector2.ZERO else _list_spots).append([seen, act, "tap", ""])
