extends CanvasLayer
## Paper-Mario / Hemlock's Tower / Gulp-style animated speech bubbles for penguins!
## - Smooth character-by-character typewriter reveal with bouncy pop-in
## - Inline word effects & colors: [wave], [shake], [big], [c=#rrggbb]
## - Tracks speaking penguins in 3D screen space with a clean pointer tail
## - Smart cooldowns & max 2 simultaneous bubbles so races stay crisp and readable.

const Kit := preload("res://scripts/ui/kit.gd")

static var shared: CanvasLayer

const MAX_ACTIVE := 2
const CHARS_PER_SEC := 34.0
const HOLD_TIME := 1.65
const FADE_TIME := 0.24

const LINES := {
	"pass": [
		"SEE YA!",
		"[wave][c=#0e9f6e]ZOOM!![/c][/wave]",
		"COMING [big]THROUGH![/big]",
		"[wave]BYE-BYE![/wave]",
		"TOO [c=#f59e0b]SLOW![/c]",
	],
	"item": [
		"EAT [c=#0284c7][shake]SNOW![/shake][/c]",
		"[wave][c=#d97706]SPECIAL DELIVERY![/c][/wave]",
		"[big]HEADS UP![/big]",
		"CATCH [c=#e11d48][shake]THIS![/shake][/c]",
	],
	"hit": [
		"[shake][c=#dc2626]WHOA!![/c][/shake]",
		"[shake]MY FEATHERS![/shake]",
		"[c=#ea580c][shake]HEY!![/shake][/c]",
		"[shake]NOT COOL![/shake]",
	],
	"trick": [
		"[wave][c=#d97706]WOOHOO![/c][/wave]",
		"CHECK THIS [big]OUT![/big]",
		"[wave][c=#db2777]STYLE![/c][/wave]",
		"[c=#0284c7][wave]WHEEE![/wave][/c]",
	],
	"boost": [
		"[c=#d97706][big]NYOOOOM![/big][/c]",
		"[wave][c=#0284c7]SO FAST![/c][/wave]",
		"[big]TURBO![/big]",
	],
	"cheer": [
		"[wave][c=#d97706]YEAH!![/c][/wave]",
		"[wave]NAILED IT![/wave]",
		"[c=#0e9f6e][wave]FEELING GOOD![/wave][/c]",
	],
	"lobby": [
		"HI THERE!",
		"[wave]READY TO SLIDE?[/wave]",
		"[c=#0e9f6e]NICE FIT![/c]",
		"LET'S [big]RACE![/big]",
		"[wave]BEEP BOOP![/wave]",
	],
}

## [{target: Node3D, tokens: Array, shown: float, total: int, hold: float, age: float, closing: bool, close_t: float}]
var _bubbles: Array[Dictionary] = []
var _canvas: Control
var _cooldowns := {}
var _global_cool := 0.0
var _clock := 0.0


static func ensure(parent: Node) -> CanvasLayer:
	if is_instance_valid(shared):
		return shared
	var node: CanvasLayer = (load("res://scripts/speech_bubble.gd") as GDScript).new()
	node.name = "SpeechBubbles"
	parent.get_tree().root.add_child.call_deferred(node)
	shared = node
	return node


static func say_event(target: Node3D, event_name: String, force := false) -> void:
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		return
	var mgr := ensure(target)
	if not LINES.has(event_name):
		return
	var arr: Array = LINES[event_name]
	var line: String = arr[randi() % arr.size()]
	mgr.speak(target, line, force)


func _ready() -> void:
	layer = 7
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_bubbles)
	add_child(_canvas)


func speak(target: Node3D, raw_text: String, force := false) -> void:
	var tid := target.get_instance_id()
	if not force:
		if _global_cool > 0.0 or float(_cooldowns.get(tid, 0.0)) > 0.0:
			return
		if _bubbles.size() >= MAX_ACTIVE:
			return
	# Replace existing bubble for same penguin
	for i in range(_bubbles.size() - 1, -1, -1):
		if _bubbles[i]["target"] == target:
			_bubbles.remove_at(i)
	if _bubbles.size() >= MAX_ACTIVE:
		_bubbles.remove_at(0)
	var parsed := _parse(raw_text)
	_bubbles.append({
		"target": target,
		"chars": parsed,
		"shown": 0.0,
		"total": parsed.size(),
		"hold": HOLD_TIME,
		"age": 0.0,
		"closing": false,
		"close_t": 0.0,
	})
	_cooldowns[tid] = 4.2
	_global_cool = 1.6


## Parses Paper-Mario markup ([wave], [shake], [big], [c=#hex]) into per-character descriptors.
func _parse(raw: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var wave := false
	var shake := false
	var big := false
	var col := Color("3b2217")
	var i := 0
	var n := raw.length()
	while i < n:
		if raw[i] == "[":
			var close := raw.find("]", i)
			if close > i:
				var tag := raw.substr(i + 1, close - i - 1)
				if tag == "wave":
					wave = true
				elif tag == "/wave":
					wave = false
				elif tag == "shake":
					shake = true
				elif tag == "/shake":
					shake = false
				elif tag == "big":
					big = true
				elif tag == "/big":
					big = false
				elif tag.begins_with("c="):
					col = Color.from_string(tag.substr(2), Color("3b2217"))
				elif tag == "/c":
					col = Color("3b2217")
				i = close + 1
				continue
		out.append({"ch": raw[i], "wave": wave, "shake": shake, "big": big, "col": col})
		i += 1
	return out


func _process(delta: float) -> void:
	_clock += delta
	_global_cool = maxf(0.0, _global_cool - delta)
	for tid: int in _cooldowns.keys():
		var left := float(_cooldowns[tid]) - delta
		if left <= 0.0:
			_cooldowns.erase(tid)
		else:
			_cooldowns[tid] = left

	for i in range(_bubbles.size() - 1, -1, -1):
		var b: Dictionary = _bubbles[i]
		var t: Variant = b["target"]
		if not is_instance_valid(t) or not (t as Node3D).is_inside_tree():
			_bubbles.remove_at(i)
			continue
		b["age"] = float(b["age"]) + delta
		if not bool(b["closing"]):
			b["shown"] = minf(float(b["total"]), float(b["shown"]) + delta * CHARS_PER_SEC)
			if float(b["shown"]) >= float(b["total"]):
				b["hold"] = float(b["hold"]) - delta
				if float(b["hold"]) <= 0.0:
					b["closing"] = true
		else:
			b["close_t"] = float(b["close_t"]) + delta / FADE_TIME
			if float(b["close_t"]) >= 1.0:
				_bubbles.remove_at(i)
	if _canvas != null:
		_canvas.queue_redraw()


func _draw_bubbles() -> void:
	if _bubbles.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var vp_size := get_viewport().get_visible_rect().size
	var f := Kit.font()
	var base_sz := int(clampf(minf(vp_size.x, vp_size.y) * 0.036, 16.0, 24.0))

	for b: Dictionary in _bubbles:
		var t_raw: Variant = b["target"]
		if not is_instance_valid(t_raw):
			continue
		var target := t_raw as Node3D
		var world_pos := target.global_position + Vector3.UP * 1.65
		if cam.is_position_behind(world_pos):
			continue
		var screen_pos := cam.unproject_position(world_pos)
		if screen_pos.x < -80.0 or screen_pos.x > vp_size.x + 80.0 or screen_pos.y < -60.0 or screen_pos.y > vp_size.y + 60.0:
			continue

		# Bouncy pop-in / shrink-out scale
		var age := float(b["age"])
		var pop := 1.0
		if bool(b["closing"]):
			pop = maxf(0.0, 1.0 - smoothstep(0.0, 1.0, float(b["close_t"])))
		elif age < 0.22:
			var u := age / 0.22
			pop = sin(u * PI * 0.5) + sin(u * PI) * 0.22
		if pop <= 0.02:
			continue

		var chars: Array = b["chars"]
		var count := mini(chars.size(), int(ceilf(float(b["shown"]))))
		if count <= 0:
			continue

		# Measure total width of the full line so the bubble doesn't jitter as letters type in
		var widths: Array[float] = []
		var total_w := 0.0
		for ci in chars.size():
			var c: Dictionary = chars[ci]
			var sz := int(roundf(float(base_sz) * (1.28 if bool(c["big"]) else 1.0)))
			var w := f.get_string_size(str(c["ch"]), HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
			widths.append(w)
			total_w += w

		var pad_x := 16.0
		var pad_y := 10.0
		var bw := (total_w + pad_x * 2.0) * pop
		var bh := (float(base_sz) * 1.45 + pad_y * 2.0) * pop
		var bx := clampf(screen_pos.x - bw * 0.5, 14.0, vp_size.x - bw - 14.0)
		var by := clampf(screen_pos.y - bh - 18.0, 14.0, vp_size.y - bh - 26.0)
		var rect := Rect2(bx, by, bw, bh)

		# Rounded cream speech bubble with thick cocoa outline + pointer tail
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1.0, 0.98, 0.92, 0.97)
		sb.border_color = Color("3b2217")
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(int(bh * 0.42))
		sb.shadow_color = Color(0.08, 0.12, 0.22, 0.28)
		sb.shadow_size = 5
		sb.shadow_offset = Vector2(0, 3)
		_canvas.draw_style_box(sb, rect)

		var tail_x := clampf(screen_pos.x, bx + 18.0, bx + bw - 18.0)
		var tail := PackedVector2Array([
			Vector2(tail_x - 8.0 * pop, by + bh - 2.0),
			Vector2(tail_x + 8.0 * pop, by + bh - 2.0),
			Vector2(tail_x, by + bh + 11.0 * pop),
		])
		_canvas.draw_colored_polygon(tail, Color(1.0, 0.98, 0.92, 0.97))
		_canvas.draw_polyline(PackedVector2Array([tail[0], tail[2], tail[1]]), Color("3b2217"), 3.0)

		# Draw each revealed character with Paper-Mario wave / shake / pop-in / color!
		var cx := bx + pad_x * pop
		var baseline := by + bh * 0.5 + float(base_sz) * 0.36 * pop
		for ci in count:
			var c: Dictionary = chars[ci]
			var sz := maxi(8, int(roundf(float(base_sz) * (1.28 if bool(c["big"]) else 1.0) * pop)))
			var ox := 0.0
			var oy := 0.0
			if bool(c["wave"]):
				oy += sin(_clock * 9.5 + float(ci) * 0.65) * 4.2 * pop
			if bool(c["shake"]):
				ox += sin(_clock * 46.0 + float(ci) * 3.1) * 2.1 * pop
				oy += cos(_clock * 52.0 + float(ci) * 2.7) * 2.1 * pop
			# Subtle pop-in bounce for the newest character
			var just_in := clampf(float(b["shown"]) - float(ci), 0.0, 1.0)
			oy -= sin(just_in * PI) * 4.0 * pop
			_canvas.draw_string(f, Vector2(cx + ox, baseline + oy), str(c["ch"]), HORIZONTAL_ALIGNMENT_LEFT, -1, sz, c["col"] as Color)
			cx += widths[ci] * pop
