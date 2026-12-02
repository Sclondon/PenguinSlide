extends Node
## Sound, all of it synthesised at start-up into short AudioStreamWAVs (no audio files):
## beeps for the countdown, blips for fish and checkpoints, noise for snow. The slide itself
## is a loop of filtered noise whose pitch and volume follow the player's speed.

const RATE := 22050

var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _slide: AudioStreamPlayer
var _rev: AudioStreamPlayer
var _slide_level := 0.0
var muted := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	muted = DisplayServer.get_name() == "headless"
	if muted:
		return
	_sounds = {
		"click": _tone([[660, 0.05]], 0.25),
		"count": _tone([[440, 0.16]], 0.5),
		"go": _tone([[880, 0.4]], 0.5),
		"fish": _tone([[880, 0.06], [1320, 0.1]], 0.4),
		"boost": _sweep(220.0, 880.0, 0.45, 0.4, 0.5),
		"jump": _sweep(300.0, 620.0, 0.16, 0.35, 0.0),
		"land": _noise(0.16, 0.5, 0.25),
		"hit": _noise(0.4, 0.7, 0.5),
		"smooth": _tone([[587, 0.07], [784, 0.09]], 0.3),
		"rough": _noise(0.12, 0.35, 0.3),
		"slip": _noise(0.6, 0.7, 0.3),
		"dive": _sweep(500.0, 240.0, 0.18, 0.35, 0.3),
		"start_boost": _sweep(260.0, 900.0, 0.4, 0.45, 0.3),
		"edge": _sweep(440.0, 1100.0, 0.25, 0.4, 0.1),
		"botch": _noise(0.4, 0.7, 0.5),
		"trick": _tone([[740, 0.04], [1110, 0.05], [1480, 0.085]], 0.42),
		"flip": _sweep(480.0, 1180.0, 0.28, 0.44, 0.14),
		"item": _tone([[520, 0.06], [660, 0.08]], 0.35),
		"item_pop": _sweep(950.0, 420.0, 0.09, 0.3, 0.35),
		"item_lost": _sweep(420.0, 260.0, 0.16, 0.25, 0.1),
		"item_not": _tone([[230, 0.07]], 0.2),
		"shrink": _sweep(760.0, 300.0, 0.4, 0.3, 0.1),
		"ice": _tone([[1180, 0.05], [1570, 0.12]], 0.3),
		"puff_burst": _noise(0.3, 0.5, 0.45),
		"rival_hit": _noise(0.2, 0.3, 0.5),
		"bonk": _tone([[290, 0.045], [680, 0.055], [1160, 0.08]], 0.44),
		"ball": _sweep(700.0, 260.0, 0.2, 0.35, 0.3),
		"checkpoint": _tone([[660, 0.08], [880, 0.08], [1100, 0.14]], 0.4),
		"finish": _tone([[523, 0.12], [659, 0.12], [784, 0.12], [1047, 0.35]], 0.5),
		"respawn": _sweep(500.0, 250.0, 0.25, 0.3, 0.0),
		"over": _tone([[784, 0.1], [1047, 0.25]], 0.35),
	}
	_sounds["blocked"] = _sounds["puff_burst"]
	_sounds["shark"] = _sounds["start_boost"]
	for i in 6:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_players.append(player)
	_slide = AudioStreamPlayer.new()
	_slide.stream = _noise(1.0, 0.5, 0.12, true)
	_slide.volume_db = -60.0
	add_child(_slide)
	_rev = AudioStreamPlayer.new()
	var hum := PackedFloat32Array()
	for i in RATE / 10:
		hum.append(0.22 * (sin(TAU * 220.0 * i / RATE) + 0.4 * sin(TAU * 440.0 * i / RATE)))
	_rev.stream = _wav(hum, true)
	add_child(_rev)


func play_event(kind: String, pitch := 1.0) -> void:
	if muted or not _sounds.has(kind):
		return
	var player := _players[_next]
	_next = (_next + 1) % _players.size()
	player.stream = _sounds[kind]
	player.pitch_scale = pitch
	player.play()


## The hiss of the slide: louder and higher the faster the player's penguin goes on the ice.
func set_slide(speed: float, on_ground: bool, delta: float) -> void:
	if muted:
		return
	var want := clampf(speed / 45.0, 0.0, 1.0) if on_ground else 0.0
	_slide_level = lerpf(_slide_level, want, clampf(delta * 8.0, 0.0, 1.0))
	if _slide_level < 0.02:
		if _slide.playing:
			_slide.stop()
		return
	if not _slide.playing:
		_slide.play()
	_slide.volume_db = linear_to_db(_slide_level * 0.5)
	_slide.pitch_scale = 0.6 + _slide_level * 0.9


## The rising note while the button is held on the start line; it warbles once too long.
func set_rev(amount: float, too_long: bool) -> void:
	if muted:
		return
	if amount <= 0.0:
		if _rev.playing:
			_rev.stop()
		return
	if not _rev.playing:
		_rev.play()
	_rev.pitch_scale = 0.7 + minf(amount, 1.0) * 1.3 + (0.25 * sin(Time.get_ticks_msec() * 0.04) if too_long else 0.0)


func _wav(samples: PackedFloat32Array, looped := false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	if looped:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = samples.size()
	return wav


## A run of notes: [[hertz, seconds], ...], soft-edged.
func _tone(notes: Array, volume: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	for note: Array in notes:
		var count := int(float(note[1]) * RATE)
		for i in count:
			var t := float(i) / RATE
			var envelope := minf(1.0, minf(float(i) / 80.0, float(count - i) / (count * 0.5)))
			var wave := sin(TAU * float(note[0]) * t) + 0.3 * sin(TAU * float(note[0]) * 2.0 * t)
			samples.append(wave * envelope * volume * 0.7)
	return _wav(samples)


func _sweep(from: float, to: float, seconds: float, volume: float, hiss: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	var count := int(seconds * RATE)
	var phase := 0.0
	var low := 0.0
	for i in count:
		var k := float(i) / count
		phase += TAU * lerpf(from, to, k) / RATE
		low = lerpf(low, randf() * 2.0 - 1.0, 0.3)
		var envelope := minf(1.0, minf(float(i) / 100.0, (1.0 - k) * 3.0))
		samples.append((sin(phase) * (1.0 - hiss) + low * hiss) * envelope * volume)
	return _wav(samples)


## Low-passed noise: `soft` nearer 0 is duller. Looped noise is cross-faded at its seam.
func _noise(seconds: float, volume: float, soft: float, looped := false) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	var count := int(seconds * RATE)
	var low := 0.0
	for i in count:
		low = lerpf(low, randf() * 2.0 - 1.0, soft)
		var envelope := 1.0 if looped else pow(1.0 - float(i) / count, 2.0)
		samples.append(low * envelope * volume * 2.0)
	if looped:
		var blend := RATE / 10
		for i in blend:
			var k := float(i) / blend
			samples[count - blend + i] = lerpf(samples[count - blend + i], samples[i], k)
	return _wav(samples, looped)
