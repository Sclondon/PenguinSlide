extends RefCounted
## The X-ray of a penguin that has just been stung. It says nothing about the rules: whoever
## uses it says how long ago the sting was, every frame, and everything shown comes from that
## alone. So every copy of the game shows the same thing at the same moment, at any frame
## rate, even if it only hears of the sting halfway through.
##
## penguin_look.gd puts the materials on and takes them off, as it does for ice and the flash:
##
##   mesh.material_override = zap.material_for(mesh)     # while playing()
##
## With no zap those look just like the normal ones, so nothing shows as they change over.
## stop() ends it at once, whatever the meshes are wearing.
##
## Each racer has its own few materials, all of the one program, so how far into the X-ray it
## is goes in a plain material uniform. Not instance uniforms: those share one buffer, which a
## browser can keep small (16 KB on many phones), and the track's bubbles and puffs use it too.
## A mesh that got no room there would never show the X-ray, with nothing to say why.

const SHADER := preload("res://shaders/zap.gdshader")
## How long the X-ray's part lasts (seconds). The flash while it's protected must wait for
## this: see FLASHES.
const TIME := 0.75
## When it's an X-ray: from, to. At most 3 flashes in any second, counting the flash while
## it's protected (2.8 a second), if that starts from nothing at TIME. Measure again before
## changing any of these.
const FLASHES: Array[Vector2] = [Vector2(0.0, 0.2), Vector2(0.35, 0.6)]
## How long each change takes, just after those times (seconds).
const EASE := 0.05
## One steady X-ray, with slower changes and no flicks, for anyone who wants fewer flashes.
const STEADY: Array[Vector2] = [Vector2(0.0, 0.5)]
const STEADY_EASE := 0.2
## How far under its middle each kind's star goes (metres). The ground is GROUND under it.
const REACH := {"first": 0.970, "gentoo": 0.945, "emperor": 1.133, "magellanic": 0.859, "macaroni": 0.914, "chinstrap": 0.930, "adelie": 0.925, "little_blue": 0.780, "king": 1.110, "royal": 0.960}
const GROUND := 0.7

static var reduce_flashes := false

## This racer's own: one for each normal material, the edge drawn after each, and the bones.
var _made := {}
var _edge: ShaderMaterial
var _bone: ShaderMaterial

var _bones: MeshInstance3D
var _meshes: Array[MeshInstance3D] = []
var _time := 0.0
var _playing := false
var _calm := false
## The share of its pixels that are X-ray just now.
var amount := 0.0


## `skeleton` is the model's own mesh of that name; `meshes` are the body and all the clothes.
func setup(skeleton: MeshInstance3D, meshes: Array[MeshInstance3D]) -> void:
	_bones = skeleton
	_meshes = meshes
	_edge = _new(2)
	_bone = _new(3)
	_bones.material_override = _bone
	_bones.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mesh in _meshes:
		material_for(mesh)
	_show(0.0, 0.0, 0.0)


## `zap_time` is how long the racer is zapped for: shorter than TIME cuts this short too.
## `calm` is one steady X-ray, for when it has just been flashing for another reason.
func start(zap_time: float, calm := false) -> void:
	_calm = calm
	_time = minf(zap_time, TIME)
	_playing = _time > 0.0


## Call every frame, after the materials have been put on.
func update(time_since_hit: float) -> void:
	if not _playing:
		return
	if time_since_hit >= _time or not is_finite(time_since_hit):
		stop()
		return
	var t := maxf(time_since_hit, 0.0)
	var fade := smoothstep(0.0, 0.04, t) * (1.0 - smoothstep(_time - 0.12, _time, t))
	# (anything else it wears instead, such as ice, has no X-ray)
	if _wearing():
		_show(amount_at(t, _time, _calm), fade, t)
	else:
		_show(0.0, 0.0, 0.0)


## Ends it now, with no X-ray left on.
func stop() -> void:
	_playing = false
	_show(0.0, 0.0, 0.0)


func playing() -> bool:
	return _playing


## The share of its pixels that are X-ray this long after the sting.
static func amount_at(t: float, zap_time := TIME, calm := false) -> float:
	# with no time for both flicks, there's one shorter steady one
	var steady := reduce_flashes or calm or zap_time < FLASHES[-1].y + EASE
	var ease_time := STEADY_EASE if steady else EASE
	var most := 0.0
	for span: Vector2 in (STEADY if steady else FLASHES):
		var to := minf(span.y, zap_time - ease_time)
		most = maxf(most, smoothstep(span.x, span.x + ease_time, t) * (1.0 - smoothstep(to, to + ease_time, t)))
	return most


## How much higher to draw it, so the star clears the ground (metres, at full size: multiply
## by the racer's size).
static func lift(t: float, zap_time: float, kind := "first") -> float:
	if t < 0.0 or t >= zap_time:
		return 0.0
	var share := t / zap_time
	return (REACH[kind] - GROUND + 0.08 + 0.22 * sin(PI * share)) * smoothstep(0.0, 0.08, share) * (1.0 - smoothstep(0.74, 1.0, share))


## Extra wind for the cloth, so that it puffs out: add it to the wind feed() is given.
static func puff(t: float, up: Vector3) -> Vector3:
	return up * 16.0 * (1.0 - smoothstep(0.06, 0.30, t)) if t >= 0.0 else Vector3.ZERO


## What a mesh wears while it's zapped: what it normally wears, and the X-ray.
func material_for(mesh: MeshInstance3D) -> ShaderMaterial:
	var own: Material = mesh.get_surface_override_material(0)
	if own == null:
		own = mesh.mesh.surface_get_material(0)
	var body := mesh.name == &"penguin"
	var key := [own, body]
	if not _made.has(key):
		var made := _new(0 if body else 1)
		if own is ShaderMaterial:
			var sm := own as ShaderMaterial
			made.set_shader_parameter("albedo_tex", sm.get_shader_parameter(&"albedo_tex"))
			made.set_shader_parameter("roughness_amount", 1.0)
			made.set_shader_parameter("specular_amount", 0.0)
			made.set_shader_parameter("two_sided", true)
		elif own is BaseMaterial3D:
			var bm := own as BaseMaterial3D
			made.set_shader_parameter("albedo_tex", bm.albedo_texture)
			made.set_shader_parameter("roughness_amount", bm.roughness)
			made.set_shader_parameter("specular_amount", bm.metallic_specular)
			made.set_shader_parameter("two_sided", bm.cull_mode == BaseMaterial3D.CULL_DISABLED)
		made.set_shader_parameter("zap", amount)
		made.next_pass = _edge
		_made[key] = made
	return _made[key]


## For the loading screen: a dressed penguin, half X-ray and half not, with its bones and
## crackles, so that nothing is compiled in a race.
static func warm(skeleton: MeshInstance3D, meshes: Array[MeshInstance3D]) -> void:
	var look = new()
	look.setup(skeleton, meshes)
	for mesh in meshes:
		mesh.material_override = look.material_for(mesh)
	look._show(0.5, 1.0, 0.0)
	skeleton.visible = true


static func _new(part: int) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = SHADER
	made.set_shader_parameter("part", part)
	return made


func _wearing() -> bool:
	for mesh in _meshes:
		if mesh.visible:
			return mesh.material_override == material_for(mesh)
	return false


func _show(zap: float, crackle: float, clock: float) -> void:
	amount = zap
	if _bones == null:
		return
	_bones.visible = zap > 0.0
	for made: ShaderMaterial in _made.values() + [_edge, _bone]:
		made.set_shader_parameter("zap", zap)
		made.set_shader_parameter("crackle", crackle)
		made.set_shader_parameter("zap_clock", clock)
