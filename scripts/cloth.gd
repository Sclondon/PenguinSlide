extends SkeletonModifier3D
## Cloth that hangs off a skeleton: short chains of bones moved by one small Verlet solver after
## the animation has set the pose. Skinning draws the mesh as usual. Nothing in here knows about
## penguins: cloth_pieces.gd is the table of what there is and how each piece behaves.
##
## A child of the Skeleton3D, so it runs after the AnimationTree in the same frame, and every
## frame it starts from the animation's own pose.
##
## Points are worked out in a frame that moves with the wearer but doesn't turn with it, and that
## shrinks with it. So speed, however high, and a change of size can't stretch anything: speed is
## only wind (`air`, what feed() is given), and speeding up or slowing down is only a small push
## the other way. What is kept between steps is the way each bone points, seen from the bone its
## chain hangs from, so the bones never change length and the cloth rides along with the body
## between steps.
##
## The way of working is GameCommon's godot/bunting (bunting_flag.gd and bunting.gd, 2026-11-22):
## Verlet points, air pushing on each face by how fast it crosses it, the wearer's own speed as
## wind, a travelling ripple that grows with the wind, ties along and across, sleep when far off.
##
##   var kind := Pieces.of("first")
##   cloth.setup(kind["table"], kind["shapes"], kind["feet"], true, 3)   # once, as a child of the skeleton
##   cloth.wear(["hat", "cape"])                         # when the clothes change
##   cloth.feed(velocity, wind, size, ground_normal, gap)  # every physics step
##   cloth.set_ice(on)                                   # stiff, as it was, until it ends
##   cloth.reset()                                       # put somewhere else: start again

const STEP := 1.0 / 60.0
## The most steps in one frame. Any more time than that is let go.
const MOST_STEPS := 4
## After a frame longer than this it starts again from its pose (seconds, by the real clock:
## Godot hands on no more than a few physics steps, however long the frame was).
const LONG_FRAME := 0.25
## The game's own gravity, so cloth in free fall is weightless (m/s^2).
const GRAVITY := 19.0
## The wind is felt as w / (1 + w / this), so a fast slide streams it hard but never wildly.
const FELT := 20.0
const FELT_WATER := 3.0
## The fastest a point may move against the wearer, and the most one step may shove it (m/s).
const FASTEST := 9.0
const SHOVE := 0.9
## The furthest the body moves a point aside at once (m), and the fastest it can send it off (m/s).
const PUSH := 0.05
const BOUNCE := 1.0
## A change of speed this big in one physics step is a jump to somewhere else, not a bump (m/s).
const NOT_A_BUMP := 40.0
## How long forces take to come back after a fresh start, and ice takes to set (seconds).
const EASE_TIME := 0.35
const ICE_TIME := 0.15
## Asleep: this slow for this many steps in air this calm (m/s); a joint moved this far (m) wakes it.
const STILL := 0.03
const STILL_STEPS := 20
const CALM := 0.25
const STIR := 0.02
## Rivals: no steps beyond `far` metres from the camera, and again once nearer than `near`.
const FAR := 20.0
const NEAR := 17.0
const FULL := 0
const HALF := 1
const REST := 2

## 1 for under water: everything slow and heavy. In between is a mix.
var water := 0.0
## How long the last frame took (microseconds).
var cost_usec := 0

var _table: Dictionary = {}
var _shapes: Dictionary = {}
var _feet := 0.7
var _main := true
var _made := {}
var _worn: Array[Piece] = []
var _sk: Skeleton3D
var _detail := FULL
var _look_in := 0
var _acc := 0.0
var _last_usec := 0
# since the body was last sampled for a step: a frame can have none
var _span := 0.0
var _ease := 0.0
var _beat := 0.0
var _fresh := true
var _held := false
var _ice := false
var _stiff := 0.0
var _air := Vector3.ZERO
var _last_velocity := Vector3.INF
var _kick := Vector3.ZERO
var _size := 1.0
var _floor_n := Vector3.UP
var _floor_gap := 0.0

# the shapes it can't go through, each a capsule between two points with a radius at each
var _shape_bone := PackedInt32Array()
var _shape_bone_b := PackedInt32Array()
var _shape_a := PackedVector3Array()
var _shape_b := PackedVector3Array()
var _was_a := PackedVector3Array()
var _was_b := PackedVector3Array()
var _now_a := PackedVector3Array()
var _now_b := PackedVector3Array()
var _shape_ra := PackedFloat32Array()
var _shape_rb := PackedFloat32Array()
# where they are at the step being worked out (the pieces share these three)
var _mid_a := PackedVector3Array()
var _mid_line := PackedVector3Array()
var _mid_flat := PackedFloat32Array()
# the ones that anything worn can touch
var _used := PackedInt32Array()


## Call once it is a child of the skeleton. `main` is for the player's own: always worked out
## in full. `feet` is how far under the wearer's middle the ground is when it stands or lies on
## it. `number` (a racer's place on the grid) sets its ripple off from everyone else's.
func setup(table: Dictionary, shapes: Dictionary, feet: float, main := true, number := 0) -> void:
	_feet = feet
	_table = table
	_main = main
	_sk = get_skeleton()
	_shapes = {}
	for id: String in shapes:
		var row: Dictionary = shapes[id]
		var bone := _sk.find_bone(row["bone"])
		var bone_b := _sk.find_bone(row.get("bone_b", row["bone"]))
		_shapes[id] = _shape_bone.size()
		_shape_bone.append(bone)
		_shape_bone_b.append(bone_b)
		_shape_a.append(_sk.get_bone_global_rest(bone).affine_inverse() * (row["a"] as Vector3))
		_shape_b.append(_sk.get_bone_global_rest(bone_b).affine_inverse() * (row["b"] as Vector3))
		_shape_ra.append(row["ra"])
		_shape_rb.append(row["rb"])
	_was_a.resize(_shape_bone.size())
	_was_b.resize(_shape_bone.size())
	_now_a.resize(_shape_bone.size())
	_now_b.resize(_shape_bone.size())
	_mid_a.resize(_shape_bone.size())
	_mid_line.resize(_shape_bone.size())
	_mid_flat.resize(_shape_bone.size())
	_beat = number * 2.399
	_look_in = number % 8
	active = false


## What is worn now, by its name in the table. Anything else in the list is ignored.
func wear(names: Array) -> void:
	for piece in _worn:
		piece.let_go(_sk)
	_worn.clear()
	for id: String in names:
		if not _table.has(id):
			continue
		if not _made.has(id):
			var piece := Piece.new()
			piece.make(_sk, _table[id], _shapes, _feet)
			piece.use_shapes(_mid_a, _mid_line, _mid_flat, _shape_ra, _shape_rb)
			_made[id] = piece
		_worn.append(_made[id])
		_made[id].fresh = true
	_used.clear()
	for piece in _worn:
		for k in piece.touches():
			if not _used.has(k):
				_used.append(k)
	active = not _worn.is_empty()


## Every physics step: how fast the wearer is going, the wind where it is (both m/s, in the
## world), its size, and the ground: the way it faces, and how far the wearer is above lying or
## standing on it (0 on it, metres).
func feed(velocity: Vector3, wind: Vector3, size: float, ground_normal: Vector3, gap: float) -> void:
	if _last_velocity.is_finite():
		var change := velocity - _last_velocity
		if change.length_squared() < NOT_A_BUMP * NOT_A_BUMP:
			_kick = (_kick + change).limit_length(4.0)
	_last_velocity = velocity
	_air = wind - velocity
	_size = maxf(size, 0.05)
	_floor_n = _floor_n.lerp(ground_normal, 0.35).normalized()
	# (a little below 0 is for a wearer leaning over)
	_floor_gap = maxf(gap, -0.3)


func set_ice(on: bool) -> void:
	_ice = on


## It has been put somewhere else. Ice keeps its shape through this.
func reset() -> void:
	_last_velocity = Vector3.INF
	_kick = Vector3.ZERO
	if not _ice:
		_fresh = true


## For tests: a worn piece, and whether nothing is being worked out just now.
func piece_named(id: String) -> Piece:
	return _made.get(id)


func is_still() -> bool:
	return _held or _worn.all(func(p: Piece) -> bool: return p.asleep)


func detail() -> int:
	return _detail


func force_detail(level: int) -> void:
	_detail = level
	_look_in = 1 << 30


func _process_modification_with_delta(delta: float) -> void:
	if _worn.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	_pick_detail()
	if _ice:
		_stiff = minf(1.0, _stiff + delta / ICE_TIME)
	else:
		_stiff = 0.0
	var hold := _detail == REST or _stiff >= 1.0
	if t0 - _last_usec > LONG_FRAME * 1000000.0 and _last_usec > 0:
		reset()
	_last_usec = t0
	if hold:
		# (as it was, riding on the body)
		_held = true
		for p in _worn:
			if p.fresh:
				p.start(_sk, _turn())
			p.ride(_sk)
		cost_usec = Time.get_ticks_usec() - t0
		return
	_sample()
	if _fresh or _held:
		var again := _fresh
		for p in _worn:
			p.fresh = p.fresh or again
			p.resume()
		_place_shapes()
		_fresh = false
		_held = false
		_acc = 0.0
		_span = 0.0
		_ease = 0.0
		_kick = Vector3.ZERO
	for p in _worn:
		if p.fresh:
			p.start(_sk, _turn())
			_ease = 0.0
	var dt := STEP * (2.0 if _detail == HALF else 1.0)
	_acc += delta
	_span += delta
	var steps := int(_acc / dt)
	_acc -= steps * dt
	var skipped := maxi(0, steps - MOST_STEPS)
	var felt := _air / (1.0 + _air.length() / lerpf(FELT, FELT_WATER, water))
	var speed := felt.length()
	var floor_d := _floor_gap / _size
	for s in range(skipped, steps):
		# (how far each step is from where the body was at the last one to where it is now)
		var share := clampf(1.0 - ((steps - 1 - s) * dt + _acc) / maxf(_span, 0.0001), 0.0, 1.0)
		_ease = minf(1.0, _ease + dt / EASE_TIME)
		_beat += dt * (3.0 + speed * 1.5) * lerpf(1.0, 0.35, water)
		# (taken a third at a time, so it doesn't matter which step of a frame it falls in)
		var shove := (_kick * 0.35).limit_length(SHOVE)
		_kick -= _kick * 0.35
		var wake := speed > CALM or shove.length_squared() > 0.01
		for k in _used:
			var a := _was_a[k].lerp(_now_a[k], share)
			var line := _was_b[k].lerp(_now_b[k], share) - a
			_mid_a[k] = a
			_mid_line[k] = line
			_mid_flat[k] = 1.0 / maxf(line.length_squared(), 0.000001)
		for p in _worn:
			if p.asleep:
				if not wake and not p.stirred():
					continue
				p.resume()
			p.step(dt, share, felt * _ease, shove * _ease, _ease, 1.0 - _stiff, water, _beat, _floor_n, floor_d)
			if p.asleep:
				p.pose(_sk, 1.0)
	if steps > 0:
		_place_shapes()
		_span = 0.0
	var ahead := _acc / dt
	for p in _worn:
		if p.asleep:
			p.ride(_sk)
		else:
			p.pose(_sk, ahead)
	cost_usec = Time.get_ticks_usec() - t0


## The way the skeleton faces as it is drawn, without its size.
func _turn() -> Basis:
	return _sk.get_global_transform_interpolated().basis.orthonormalized()


func _pick_detail() -> void:
	if not _sk.is_visible_in_tree():
		_detail = REST
		_look_in = mini(_look_in, 1)
		return
	_look_in -= 1
	if _look_in > 0:
		return
	_look_in = 8
	if _main:
		_detail = FULL
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		_detail = HALF
		return
	var at := _sk.global_position
	var away := camera.global_position.distance_to(at)
	var limit := NEAR if _detail == REST else FAR
	_detail = HALF if away < limit and (away < 5.0 or camera.is_position_in_frustum(at)) else REST


## Where the animation has put everything this frame.
func _sample() -> void:
	var turn := _turn()
	for k in _used:
		_now_a[k] = turn * (_sk.get_bone_global_pose(_shape_bone[k]) * _shape_a[k])
		_now_b[k] = turn * (_sk.get_bone_global_pose(_shape_bone_b[k]) * _shape_b[k])
	for p in _worn:
		p.sample(_sk, turn)


## The end of one frame is the start of the next.
func _place_shapes() -> void:
	for k in _used:
		_was_a[k] = _now_a[k]
		_was_b[k] = _now_b[k]
	for p in _worn:
		p.settle()


## One piece of clothing: its chains, side by side if it is a sheet.
class Piece:
	var fresh := true
	var asleep := false
	## Where the points are (from the wearer's middle, in the world's directions, at full size):
	## the first joint of each chain comes last, after all the points that move.
	var at := PackedVector3Array()
	var speed := PackedVector3Array()
	var length := PackedFloat32Array()
	var chains := 0
	var rows := 0
	var count := 0
	# ties: from, to, length, strength, and 0 both ways, 1 only against stretching, 2 only against closing up
	var tie_a := PackedInt32Array()
	var tie_b := PackedInt32Array()
	var tie_rest := PackedFloat32Array()
	var tie_hold := PackedFloat32Array()
	var tie_kind := PackedInt32Array()

	var _base := -1
	var _bones := PackedInt32Array()
	var _start := PackedVector3Array()
	var _rest_dir := PackedVector3Array()
	var _rest_across := PackedVector3Array()
	var _bind: Array[Basis] = []
	var _pin_bone := PackedInt32Array()
	var _pin_at := PackedVector3Array()
	var _pin_share := PackedFloat32Array()
	var _pin_from := PackedInt32Array()
	var _touch := PackedInt32Array()
	var _touch_from := PackedInt32Array()
	var _sheet := false
	var _gravity := 1.0
	var _face := 2.0
	var _skin := 0.1
	var _flutter := 1.0
	var _damping := 1.0
	var _spring := 0.0
	var _bend := 0.0
	var _carry := 0.0
	var _feet := 0.7
	var _step_base := Transform3D.IDENTITY
	var _cone_cos := -1.0
	var _cone_sin := 0.0
	var _turn_cos := -1.0
	var _turn_sin := 0.0
	var _rise := 10.0
	var _thick := 0.02
	var _passes := 2

	var _was := Transform3D.IDENTITY
	var _now := Transform3D.IDENTITY
	var _pin_was := PackedVector3Array()
	var _pin_now := PackedVector3Array()
	var _old := PackedVector3Array()
	# 1 on the ground, less on the body: the wind moves it less there
	var _against := PackedFloat32Array()
	# which way it was pushed out this step, if it was
	var _hit := PackedVector3Array()
	# the way each bone points, seen from the base bone: a step ago, and now
	var _dir_was := PackedVector3Array()
	var _dir_now := PackedVector3Array()
	var _joint := PackedVector3Array()
	var _rot: Array[Quaternion] = []
	var _quiet := 0
	# the cloth's own arrays, not copies
	var _a := PackedVector3Array()
	var _line := PackedVector3Array()
	var _flat := PackedFloat32Array()
	var _ra := PackedFloat32Array()
	var _rb := PackedFloat32Array()
	var _slept_at := Transform3D.IDENTITY

	func make(sk: Skeleton3D, row: Dictionary, shapes: Dictionary, feet: float) -> void:
		var list: Array = row["chains"]
		chains = list.size()
		rows = (list[0]["bones"] as Array).size()
		count = chains * rows
		_sheet = chains > 1 and bool(row.get("sheet", false))
		_gravity = row.get("gravity", 1.0)
		_face = row.get("face", 2.0)
		_skin = row.get("skin", 0.1)
		_flutter = row.get("flutter", 1.0)
		_damping = row.get("damping", 1.0)
		_spring = row.get("spring", 0.0)
		_bend = row.get("bend", 0.0)
		_carry = row.get("carry", 0.0)
		_feet = feet
		_rise = row.get("rise", 10.0)
		_thick = row.get("thick", 0.02)
		_passes = row.get("passes", 2)
		var cone := deg_to_rad(float(row.get("swing", 180.0)))
		_cone_cos = cos(cone)
		_cone_sin = sin(cone)
		var fold := deg_to_rad(float(row.get("fold", 180.0)))
		_turn_cos = cos(fold)
		_turn_sin = sin(fold)
		at.resize(count + chains)
		for array: PackedVector3Array in [speed, _hit, _old, _dir_was, _dir_now, _joint, _rest_dir, _rest_across]:
			array.resize(count)
		length.resize(count)
		_against.resize(count)
		_bones.resize(count)
		_bind.resize(count)
		_rot.resize(count)
		_start.resize(chains)
		_pin_was.resize(chains)
		_pin_now.resize(chains)
		_base = sk.get_bone_parent(sk.find_bone(list[0]["bones"][0]))
		var base_rest := sk.get_bone_global_rest(_base)
		var back := base_rest.affine_inverse()
		for c in chains:
			var chain: Dictionary = list[c]
			_pin_from.append(_pin_bone.size())
			var first: Vector3 = sk.get_bone_global_rest(sk.find_bone(chain["bones"][0])).origin
			_start[c] = back * first
			var pins: Dictionary = chain["pins"]
			for id: String in pins:
				var bone := sk.find_bone(id)
				_pin_bone.append(bone)
				_pin_at.append(sk.get_bone_global_rest(bone).affine_inverse() * first)
				_pin_share.append(pins[id])
			for r in rows:
				var i := c * rows + r
				var bone := sk.find_bone(chain["bones"][r])
				var rest := sk.get_bone_global_rest(bone)
				_bones[i] = bone
				var end := rest.origin + rest.basis.y.normalized() * float(chain["tip"])
				if r + 1 < rows:
					end = sk.get_bone_global_rest(sk.find_bone(chain["bones"][r + 1])).origin
				_joint[i] = back * end
				length[i] = rest.origin.distance_to(end)
				_rest_dir[i] = (back.basis * (end - rest.origin)).normalized()
				_bind[i] = (back * rest).basis.orthonormalized()
				_touch_from.append(_touch.size())
				for id: String in chain["touch"][r]:
					_touch.append(shapes[id])
		_pin_from.append(_pin_bone.size())
		_touch_from.append(_touch.size())
		for i in count:
			_rest_across[i] = _across(i) if _sheet else Vector3.RIGHT
			_bind[i] = _frame(_rest_dir[i], _rest_across[i]).transposed() * _bind[i]
		if _sheet:
			_make_ties(row)

	func _make_ties(row: Dictionary) -> void:
		var hold: float = row.get("across", 0.8)
		var slant: float = row.get("slant", 0.5)
		for c in chains - 1:
			for r in rows:
				var i := c * rows + r
				_tie(i, i + rows, hold, 0)
				# one slant a square, leaning outward on both sides of the middle
				if c * 2 < chains - 1:
					_tie(_above(i + rows), i, slant, 0)
				else:
					_tie(_above(i), i + rows, slant, 0)
		# and it can't close up like a book
		for r in rows:
			_tie(r, (chains - 1) * rows + r, hold, 2)
			tie_rest[tie_rest.size() - 1] *= 0.72

	func _above(i: int) -> int:
		return count + i / rows if i % rows == 0 else i - 1

	func _rest_at(i: int) -> Vector3:
		return _start[i - count] if i >= count else _joint[i]

	func _tie(a: int, b: int, hold: float, kind: int) -> void:
		tie_a.append(a)
		tie_b.append(b)
		tie_rest.append(_rest_at(a).distance_to(_rest_at(b)))
		tie_hold.append(hold)
		tie_kind.append(kind)

	## From the chain on one side of a joint to the chain on the other.
	func _across(i: int) -> Vector3:
		var c := i / rows
		return _joint[i + rows if c + 1 < chains else i] - _joint[i - rows if c > 0 else i]

	static func _frame(along: Vector3, across: Vector3) -> Basis:
		var out := across.cross(along)
		out = out.normalized() if out.length_squared() > 1e-8 else along.cross(Vector3(0.36, 0.48, 0.8)).normalized()
		return Basis(along.cross(out), along, out)

	func sample(sk: Skeleton3D, turn: Basis) -> void:
		var pose := sk.get_bone_global_pose(_base)
		_now = Transform3D(turn * pose.basis, turn * pose.origin)
		for c in chains:
			var p := Vector3.ZERO
			for k in range(_pin_from[c], _pin_from[c + 1]):
				p += sk.get_bone_global_pose(_pin_bone[k]) * _pin_at[k] * _pin_share[k]
			_pin_now[c] = turn * p

	func settle() -> void:
		_was = _now
		for c in chains:
			_pin_was[c] = _pin_now[c]

	## From its pose, still.
	func start(sk: Skeleton3D, turn: Basis) -> void:
		sample(sk, turn)
		for i in count:
			_dir_now[i] = _rest_dir[i]
			_dir_was[i] = _rest_dir[i]
		fresh = false
		resume()
		pose(sk, 1.0)

	## From however it is held, still.
	func resume() -> void:
		asleep = false
		_quiet = 0
		settle()
		_step_base = _now
		for c in chains:
			var p := _pin_now[c]
			at[count + c] = p
			for r in rows:
				var i := c * rows + r
				_dir_was[i] = _dir_now[i]
				p += _now.basis * _dir_now[i] * length[i]
				at[i] = p
				speed[i] = Vector3.ZERO
				_against[i] = 0.0

	## Whether what it hangs from has moved enough to wake it.
	func stirred() -> bool:
		if _floor_moved(_now.basis.y, _slept_at.basis.y) or _floor_moved(_now.basis.x, _slept_at.basis.x):
			return true
		return _pin_now[0].distance_squared_to(_slept_at.origin) > STIR * STIR

	static func _floor_moved(a: Vector3, b: Vector3) -> bool:
		return a.dot(b) < 0.999

	func step(dt: float, share: float, felt: Vector3, shove: Vector3, ease_in: float, loose: float, water: float,
			beat: float, floor_n: Vector3, floor_d: float) -> void:
		var base := _was.interpolate_with(_now, share)
		var up := base.basis.y
		# (part of the body's own rocking and turning just carries the cloth along)
		var moved := base * _step_base.affine_inverse()
		_step_base = base
		var down := Vector3(0.0, -GRAVITY * _gravity * lerpf(1.0, 0.12, water) * ease_in * dt, 0.0)
		var keep := exp(-_damping * lerpf(1.0, 3.0, water) * dt) * loose
		var thick := lerpf(1.0, 4.0, water)
		var face := _face * thick * dt
		var skin := _skin * thick * dt
		var wind := felt.length()
		var ripple := _flutter * 0.3 * minf(wind, 12.0) * minf(wind, 12.0) * dt
		var spring := _spring * lerpf(1.0, 0.5, water) * dt
		var low := _thick - _feet - floor_d
		for c in chains:
			at[count + c] = _pin_was[c].lerp(_pin_now[c], share)
		# ---- forces
		for c in chains:
			var above := at[count + c]
			var side := base.basis * _rest_across[c * rows]
			for r in rows:
				var i := c * rows + r
				var x := at[i]
				if _carry > 0.0:
					x = x.lerp(moved * x, _carry)
				var v := speed[i]
				var link := x - above
				if _sheet:
					side = at[i + rows if c + 1 < chains else i] - at[i - rows if c > 0 else i]
				var n := side.cross(link).normalized()
				var lee := 1.0 - 0.5 * _against[i]
				var past := felt * lee - v
				var across := past.dot(n)
				var k := face * absf(across)
				v += n * (across * k / (1.0 + k))
				var along := past - n * across
				k = skin * along.length()
				v += along * (k / (1.0 + k))
				if ripple > 0.0:
					# two waves that never line up, running out to the free end, stronger and weaker
					var phase := beat + c * 1.9 - r * 1.15
					var w := sin(phase) * 0.6 + sin(beat * 1.73 + c * 0.8 - r * 0.8) * 0.4
					w *= 0.65 + 0.35 * sin(beat * 0.23 + c * 2.6)
					v += n * (w * ripple * (1.0 - 0.6 * _against[i]) * (r + 1) / rows)
				if spring > 0.0:
					v += (above + base.basis * _rest_dir[i] * length[i] - x) * spring
				v = ((v + down) * keep - shove).limit_length(FASTEST)
				_old[i] = x
				_hit[i] = Vector3.ZERO
				at[i] = x + v * dt
				_against[i] *= 0.8
				above = x
		# ---- what holds it together
		var ties := tie_a.size()
		for pass_n in _passes:
			for k in ties:
				var a := tie_a[k]
				var b := tie_b[k]
				var d := at[b] - at[a]
				var l := d.length()
				var kind := tie_kind[k]
				if l < 1e-6 or (kind == 1 and l < tie_rest[k]) or (kind == 2 and l > tie_rest[k]):
					continue
				d *= (l - tie_rest[k]) / l * tie_hold[k]
				if a >= count:
					at[b] -= d
				else:
					at[a] += d * 0.5
					at[b] -= d * 0.5
			for c in chains:
				var above := at[count + c]
				var pin := above
				var last := base.basis * _rest_dir[c * rows]
				for r in rows:
					var i := c * rows + r
					var d := (at[i] - above).normalized()
					if d == Vector3.ZERO:
						d = last
					if r > 0 and _bend > 0.0:
						d = d.lerp(last, _bend).normalized()
					var most := _cone_cos if r == 0 else _turn_cos
					var turned := d.dot(last)
					if turned < most:
						var off := (d - last * turned)
						off = off.normalized() if off.length_squared() > 1e-8 else base.basis.x
						d = last * most + off * (_cone_sin if r == 0 else _turn_sin)
					var x := above + d * length[i]
					# never up past the head
					var rise := (x - pin).dot(up) - _rise
					if rise > 0.0:
						x -= up * rise
					if pass_n > 0 or _passes == 1:
						x = _push_out(i, x)
					var under := x.dot(floor_n)
					if under < low:
						x += floor_n * (low - under)
						_against[i] = 1.0
					at[i] = x
					above = x
					last = d
		# ---- the bones' own lengths, exactly, off the body if that can be done, and off the ground
		var inside := base.basis.transposed()
		var fastest := 0.0
		for c in chains:
			var above := at[count + c]
			for r in rows:
				var i := c * rows + r
				var d := (at[i] - above).normalized()
				if d == Vector3.ZERO:
					d = base.basis * _dir_now[i]
				var x := above + d * length[i]
				var out := _push_out(i, x)
				if out != x:
					d = (out - above).normalized()
				# (turned up until its end is off the ground)
				var need := clampf((low - above.dot(floor_n)) / length[i], -1.0, 0.95)
				var dips := d.dot(floor_n)
				if dips < need:
					var flat := d - floor_n * dips
					flat = flat.normalized() if flat.length_squared() > 1e-8 else (base.basis.x - floor_n * base.basis.x.dot(floor_n)).normalized()
					d = floor_n * need + flat * sqrt(1.0 - need * need)
					_against[i] = 1.0
				x = above + d * length[i]
				at[i] = x
				_dir_was[i] = _dir_now[i]
				_dir_now[i] = inside * d
				# (cloth lying against something drags on it)
				var v := (x - _old[i]) / dt
				var off := v.dot(_hit[i])
				if off < 0.0 or off > BOUNCE:
					v -= _hit[i] * (off - clampf(off, 0.0, BOUNCE))
				v = (v * (1.0 - 0.5 * _against[i])).limit_length(FASTEST)
				speed[i] = v
				fastest = maxf(fastest, v.length_squared())
				above = x
		if fastest < STILL * STILL and wind < CALM and ease_in >= 1.0:
			_quiet += 1
			if _quiet > STILL_STEPS:
				asleep = true
				_slept_at = Transform3D(_now.basis, _pin_now[0])
				for i in count:
					_dir_was[i] = _dir_now[i]
		else:
			_quiet = 0

	func use_shapes(a: PackedVector3Array, line: PackedVector3Array, flat: PackedFloat32Array, ra: PackedFloat32Array, rb: PackedFloat32Array) -> void:
		_a = a
		_line = line
		_flat = flat
		_ra = ra
		_rb = rb

	func touches() -> PackedInt32Array:
		return _touch

	func _push_out(i: int, from: Vector3) -> Vector3:
		var x := from
		for t in range(_touch_from[i], _touch_from[i + 1]):
			var k := _touch[t]
			var out := x - _a[k]
			var s := clampf(out.dot(_line[k]) * _flat[k], 0.0, 1.0)
			out -= _line[k] * s
			var radius := _ra[k] + (_rb[k] - _ra[k]) * s + _thick
			var near := out.length_squared()
			if near < radius * radius and near > 1e-8:
				near = sqrt(near)
				out /= near
				x += out * minf(radius - near, PUSH)
				_hit[i] = out
				_against[i] = maxf(_against[i], 0.4)
		return x

	## For tests: how far a joint is inside the shapes it touches, not counting `thick` (m).
	func depth(i: int) -> float:
		var most := 0.0
		for t in range(_touch_from[i], _touch_from[i + 1]):
			var k := _touch[t]
			var out := at[i] - _a[k]
			var s := clampf(out.dot(_line[k]) * _flat[k], 0.0, 1.0)
			most = maxf(most, lerpf(_ra[k], _rb[k], s) - (out - _line[k] * s).length())
		return most

	## Turns the bones: `share` of the way from a step ago to now.
	func pose(sk: Skeleton3D, share: float) -> void:
		var back := _now.affine_inverse()
		for c in chains:
			var p := back * _pin_now[c]
			sk.set_bone_pose_position(_bones[c * rows], p)
			for r in rows:
				var i := c * rows + r
				p += _dir_was[i].lerp(_dir_now[i], share).normalized() * length[i]
				_joint[i] = p
		for c in chains:
			var above := back * _pin_now[c]
			var side := _rest_across[c * rows]
			var parent := Basis.IDENTITY
			for r in rows:
				var i := c * rows + r
				var along := (_joint[i] - above).normalized()
				if _sheet:
					side = _across(i)
				var frame := _frame(along, side)
				side = frame.x
				var turned := frame * _bind[i]
				_rot[i] = (parent.transposed() * turned).get_rotation_quaternion()
				sk.set_bone_pose_rotation(_bones[i], _rot[i])
				parent = turned
				above = _joint[i]

	## As it was last posed, on the body as it is now.
	func ride(sk: Skeleton3D) -> void:
		var back := sk.get_bone_global_pose(_base).affine_inverse()
		for c in chains:
			var p := Vector3.ZERO
			for k in range(_pin_from[c], _pin_from[c + 1]):
				p += sk.get_bone_global_pose(_pin_bone[k]) * _pin_at[k] * _pin_share[k]
			sk.set_bone_pose_position(_bones[c * rows], back * p)
		for i in count:
			sk.set_bone_pose_rotation(_bones[i], _rot[i])

	## Taken off: its bones go back to rest.
	func let_go(sk: Skeleton3D) -> void:
		for i in count:
			sk.reset_bone_pose(_bones[i])
		fresh = true

