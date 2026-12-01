"""Models the UI's carved wood, snow and wool in Blender, renders every piece from the front
with one soft light, and packs them into textures/ui/atlas_*.png, with scripts/ui/atlas.gd
saying where each one is.

    blender -b --factory-startup --python tools/build_ui.py -- [--only=a,b] [--penguin=x.glb] [--colours=folder] [--kinds=folder]

--only renders just those names again and keeps the other pictures from last time (in
<temp>/fish_ui_pieces). Saves tools/ui.blend
(every piece laid out in a row), and draws the wardrobe hut as textures/ui/wardrobe_*.png.
Add scene_tall or scene_wide to --only to draw just those.

Sizes are in points: a phone screen is 375 wide, and S pixels are drawn for each point.
A flat piece starts as signed distances (positive inside) on a grid, so shapes can be joined
and cut. The distances give the carved edges, the worn paint and a real mesh. Wool is real
stitches. The heads, clothes and colours come from the penguin model itself.
"""
import bpy, math, os, sys, json, tempfile
import numpy as np
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "textures", "ui")
CACHE = os.path.join(tempfile.gettempdir(), "fish_ui_pieces")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ONLY = next((a[7:].split(",") for a in ARGS if a.startswith("--only=")), None)
PENGUIN = next((a[10:] for a in ARGS if a.startswith("--penguin=")), os.path.join(ROOT, "models", "penguin", "penguin.glb"))
for folder in (OUT, CACHE):
    os.makedirs(folder, exist_ok=True)

S = 3.0             # pixels for each point
FINE = 1.0          # above 1 for the saved .blend, whose meshes are coarser
STEP = 0.45         # points between mesh corners
PAD = 8             # empty pixels round each piece in the atlas
ATLAS = 2048
SAMPLES = 48


def rgb(h):
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


TEAL, DEEP, CREAM = rgb("3c9d99"), rgb("2a6377"), rgb("f5e5c0")
CORAL, MUSTARD = rgb("d9593c"), rgb("e3a52f")
WOOD, DARK = rgb("bd7c45"), rgb("41261a")
INK, SNOW, BEAK = rgb("35343f"), rgb("f4f9ff"), rgb("f07a4e")
PALE = rgb("fff6df")


# ---------------------------------------------------------------- noise and shapes

def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(x, y, seed=0):
    """Smooth noise, 0 to 1, one lattice cell for each unit."""
    table = np.random.RandomState(seed % 9973).rand(64, 64)
    xi, yi = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = x - xi, y - yi
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a, b = table[xi % 64, yi % 64], table[(xi + 1) % 64, yi % 64]
    c, e = table[xi % 64, (yi + 1) % 64], table[(xi + 1) % 64, (yi + 1) % 64]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + e * fx) * fy


def fbm(x, y, seed=0):
    return noise(x, y, seed) * .55 + noise(x * 2.1, y * 2.1, seed + 7) * .3 + noise(x * 4.3, y * 4.3, seed + 13) * .15


def poly(P, pts):
    """Signed distance to a closed polygon, positive inside."""
    X, Y = P
    best = np.full(X.shape, 1e9)
    inside = np.zeros(X.shape, bool)
    for i in range(len(pts)):
        (ax, ay), (bx, by) = pts[i], pts[(i + 1) % len(pts)]
        ex, ey = bx - ax, by - ay
        t = np.clip(((X - ax) * ex + (Y - ay) * ey) / max(1e-9, ex * ex + ey * ey), 0, 1)
        best = np.minimum(best, (X - ax - t * ex) ** 2 + (Y - ay - t * ey) ** 2)
        if ay != by:
            cross = (ay > Y) != (by > Y)
            inside ^= cross & (X < (bx - ax) * (Y - ay) / (by - ay) + ax)
    d = np.sqrt(best)
    return np.where(inside, d, -d)


def ell(P, cx, cy, rx, ry, turn=0.0):
    X, Y = P
    c, s = math.cos(turn), math.sin(turn)
    x, y = (X - cx) * c + (Y - cy) * s, -(X - cx) * s + (Y - cy) * c
    k = np.sqrt((x / rx) ** 2 + (y / ry) ** 2)
    g = np.sqrt((x / rx ** 2) ** 2 + (y / ry ** 2) ** 2) + 1e-9
    return np.where(k < .5, (1 - k) * min(rx, ry), k * (1 - k) / g)


def line(P, pts, w, w2=None):
    """A thick line with round ends, getting thinner or thicker from w to w2."""
    X, Y = P
    out = np.full(X.shape, -1e9)
    n = len(pts) - 1
    w2 = w if w2 is None else w2
    for i in range(n):
        (ax, ay), (bx, by) = pts[i], pts[i + 1]
        ex, ey = bx - ax, by - ay
        t = np.clip(((X - ax) * ex + (Y - ay) * ey) / max(1e-9, ex * ex + ey * ey), 0, 1)
        r = (w + (w2 - w) * (i + t) / n) / 2
        out = np.maximum(out, r - np.hypot(X - ax - t * ex, Y - ay - t * ey))
    return out


def curve(pts, per=5, closed=False):
    """Points along a smooth curve, few enough that it keeps small knife cuts."""
    p = [np.array(q, float) for q in pts]
    out = []
    n = len(p)
    for i in range(n if closed else n - 1):
        a = p[(i - 1) % n] if closed or i > 0 else 2 * p[0] - p[1]
        b, c = p[i], p[(i + 1) % n]
        e = p[(i + 2) % n] if closed or i + 2 < n else 2 * p[-1] - p[-2]
        for k in range(per):
            t = k / per
            out.append(tuple(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - e) * t * t + (3 * b - a - 3 * c + e) * t ** 3)))
    if not closed:
        out.append(tuple(p[-1]))
    return out


def cut(P, pts, w, w2=None, per=4, bend=True):
    """A stroke with flat, knife-cut ends."""
    line_pts = curve(pts, per) if bend and len(pts) > 2 else pts
    q = np.array(line_pts, float)
    tangent = np.gradient(q, axis=0)
    tangent /= np.linalg.norm(tangent, axis=1)[:, None] + 1e-9
    side = np.stack([-tangent[:, 1], tangent[:, 0]], 1)
    half = np.linspace(w, w if w2 is None else w2, len(q))[:, None] / 2
    left, right = q + side * half, q - side * half
    # one slab at a time: a sharp bend would make one outline cross itself
    out = np.full(P[0].shape, -1e9)
    for i in range(len(q) - 1):
        out = np.maximum(out, poly(P, [left[i], left[i + 1], right[i + 1], right[i]]))
    # the joins between slabs are inside the stroke
    if len(q) > 2:
        inner = line(P, [tuple(v) for v in q[1:-1]], min(w, w2 or w) * .98)
        out = np.maximum(out, inner) if len(q) > 3 else out
    return out


def ring(P, cx, cy, rx, ry, w):
    return np.minimum(ell(P, cx, cy, rx + w / 2, ry + w / 2), -ell(P, cx, cy, rx - w / 2, ry - w / 2))


def join(*ds):
    out = ds[0]
    for d in ds[1:]:
        out = np.maximum(out, d)
    return out


def blend(a, b, k):
    """Two shapes melted together."""
    h = np.clip(.5 + .5 * (a - b) / k, 0, 1)
    return b * (1 - h) + a * h + k * h * (1 - h)


def grid(w, h, step=None):
    step = (step or STEP) * FINE
    xs = np.arange(0, w + step, step)
    ys = np.arange(0, h + step, step)
    return np.meshgrid(xs, ys)


def placed(P, x, y, scale=1.0, turn=0.0, flip=False):
    """The grid as seen by a 100 x 100 drawing put with its middle at x, y."""
    X, Y = P[0] - x, P[1] - y
    c, s = math.cos(-turn), math.sin(-turn)
    X, Y = (X * c - Y * s) / scale, (X * s + Y * c) / scale
    return (-X if flip else X) + 50, Y + 50


# ---------------------------------------------------------------- scene

scene = bpy.context.scene
bpy.context.preferences.filepaths.save_version = 0      # no .blend1
for thing in list(bpy.data.objects):
    bpy.data.objects.remove(thing)
scene.render.engine = "CYCLES"
try:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "OPTIX"
    prefs.get_devices()
    for device in prefs.devices:
        device.use = device.type != "CPU"
    scene.cycles.device = "GPU"
except Exception as problem:
    print("rendering on the CPU:", problem)
scene.cycles.samples = SAMPLES
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 3
scene.cycles.seed = 4
scene.render.film_transparent = True
scene.render.image_settings.color_mode = "RGBA"
scene.view_settings.view_transform = "Standard"
scene.render.resolution_percentage = 100
scene.render.use_persistent_data = False
# the dark edge round the posed penguins, inside as well as out, so a flipper shows on its body
scene.render.line_thickness_mode = "ABSOLUTE"
scene.render.line_thickness = 1.0
inked = scene.view_layers[0].freestyle_settings
while inked.linesets:
    inked.linesets.remove(inked.linesets[0])
ink_set = inked.linesets.new("outline")
ink_set.select_silhouette = True
ink_set.select_border = False
ink_set.select_crease = False
ink_set.select_external_contour = True
inked_things = bpy.data.collections.new("inked")
scene.collection.children.link(inked_things)
ink_set.select_by_collection = True
ink_set.collection = inked_things
ink_set.linestyle.color = (.028, .016, .012)
ink_set.linestyle.thickness = 4.0
ink_set.linestyle.caps = "ROUND"

world = bpy.data.worlds.new("soft")
scene.world = world
world.use_nodes = True
back = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
back.inputs[0].default_value = (.86, .93, 1.0, 1)
back.inputs[1].default_value = .62
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 2.5
sun.data.angle = .5
sun.data.color = (1.0, .95, .86)
sun.rotation_euler = (math.radians(-38), math.radians(-30), 0)
scene.collection.objects.link(sun)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.type = "ORTHO"
cam.data.clip_end = 1000
scene.collection.objects.link(cam)
scene.camera = cam


def painted(name="painted", rough=.6, soft=0.0):
    """One material for everything painted: the colour is on the mesh."""
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    shade = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    colour = m.node_tree.nodes.new("ShaderNodeAttribute")
    colour.attribute_name = "Col"
    m.node_tree.links.new(colour.outputs["Color"], shade.inputs["Base Color"])
    shade.inputs["Roughness"].default_value = rough
    if soft:
        shade.inputs["Subsurface Weight"].default_value = soft
        shade.inputs["Subsurface Radius"].default_value = (1.2, 1.6, 2.2)
        shade.inputs["Subsurface Scale"].default_value = 1.0
    return m


def to_linear(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def relief(P, d, z, colour, material=None, name="relief"):
    """A mesh of the part of the grid where d > 0, with its rim exactly on the outline."""
    X, Y = P
    step = X[0, 1] - X[0, 0]
    gy, gx = np.gradient(d, step)
    size = np.maximum(gx * gx + gy * gy, .25)
    move = np.where(d < 0, d / size, 0)
    px, py = X - gx * move, Y - gy * move
    keep = d > -1.6 * step
    rows, cols = X.shape
    quads = keep[:-1, :-1] & keep[1:, :-1] & keep[:-1, 1:] & keep[1:, 1:]
    quads &= (d[:-1, :-1] > 0) | (d[1:, :-1] > 0) | (d[:-1, 1:] > 0) | (d[1:, 1:] > 0)
    r, c = np.nonzero(quads)
    corners = np.stack([r * cols + c, r * cols + c + 1, (r + 1) * cols + c + 1, (r + 1) * cols + c], 1)
    used, back_to = np.unique(corners, return_inverse=True)
    corners = back_to.reshape(-1, 4)
    points = np.stack([px.ravel()[used], py.ravel()[used], z.ravel()[used]], 1)
    mesh = bpy.data.meshes.new(name)
    mesh.vertices.add(len(points))
    mesh.vertices.foreach_set("co", points.ravel())
    mesh.loops.add(corners.size)
    mesh.loops.foreach_set("vertex_index", corners.ravel())
    mesh.polygons.add(len(corners))
    mesh.polygons.foreach_set("loop_start", np.arange(0, corners.size, 4))
    mesh.polygons.foreach_set("use_smooth", np.ones(len(corners), bool))
    mesh.update(calc_edges=True)
    paint = mesh.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    values = np.ones((len(points), 4))
    values[:, :3] = to_linear(colour.reshape(-1, 3)[used])
    paint.data.foreach_set("color", values.ravel())
    mesh.materials.append(material or painted())
    thing = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(thing)
    return thing


def floor(w, h, z=-.02):
    """Catches a piece's shadow, so it sits on whatever is behind it."""
    mesh = bpy.data.meshes.new("floor")
    mesh.from_pydata([(-20, -20, z), (w + 20, -20, z), (w + 20, h + 20, z), (-20, h + 20, z)], [], [(0, 1, 2, 3)])
    thing = bpy.data.objects.new("floor", mesh)
    thing.is_shadow_catcher = True
    scene.collection.objects.link(thing)
    return thing


def full(P, colour):
    return np.broadcast_to(colour, P[0].shape + (3,)).copy()


# ---------------------------------------------------------------- metal leaf

# darkest to brightest
METALS = {
    "gold": ("8f5208", "e0a014", "ffe04c", "fffbdc"),
    "silver": ("46525f", "8fa1b2", "d9e5ee", "ffffff"),
    "bronze": ("3f1a0e", "96491f", "cf7a45", "ffcda6"),
}


def leaf(P, z, metal, seed=1):
    """Hand-laid leaf over a shape: bright where its edges catch the light, with brush marks and
    the odd crease. The shine is painted on, so it never moves."""
    X, Y = P
    step = X[0, 1] - X[0, 0]
    gy, gx = np.gradient(z, step)
    brush = noise(X * .10 + Y * .04, Y * 1.25 - X * .25, seed) - .5
    cloud = fbm(X * .07, Y * .10, seed + 3) - .5
    tilt = (gx * .55 - gy * .85) / np.sqrt(1 + gx * gx + gy * gy)
    # two bands of light on the flat parts, as on real metal
    band = np.sin((X * .62 + Y) * .115 + 3.2 * cloud + seed)
    tone = np.clip({"gold": .60, "silver": .52}.get(metal, .47) + .62 * tilt + .20 * band + .30 * brush + .28 * cloud, 0, 1)
    stops = [rgb(c) for c in METALS[metal]]
    out = full(P, stops[0])
    for k, (a, b) in enumerate(((.0, .38), (.38, .74), (.74, .97))):
        t = np.clip((tone - a) / (b - a), 0, 1)[..., None]
        out = np.where((tone > a)[..., None], stops[k] * (1 - t) + stops[k + 1] * t, out)
    crease = smooth(.93, .97, 1 - np.abs(2 * noise(X * .075 + .4 * cloud, Y * .06, seed + 8) - 1))
    return out * (1 - .38 * crease)[..., None]


# ---------------------------------------------------------------- wood

def wood(P, boards, thick=6.0, bevel=4.2, side=5.0, seed=1, wear=1.0, knots=(), trim=None):
    """Carved and painted boards. boards is [(distance, paint or None)]; later ones are on top.
    Along the bottom you can see how thick the wood is."""
    X, Y = P
    for n, (d, paint) in enumerate(boards):
        sd = seed * 31 + n * 101
        # hand cut: the edge wanders a little, and the bevel is wider in some places
        d = d + (noise(X * .09, Y * .16, sd) - .5) * 1.5 + (noise(X * .03, Y * .5, sd + 1) - .5) * 1.6 * np.exp(-np.abs(d) / 5)
        facet = np.floor(noise(X * .06, Y * .06, sd + 2) * 5) / 5
        edge = bevel * (.75 + .7 * facet)
        t = np.clip(d / edge, 0, 1)
        z = thick * (.25 + .75 * (1 - (1 - t) ** 1.7)) * smooth(-.5, 1.0, d)
        bend = 7 * (fbm(X * .012, Y * .035, sd + 3) - .5)
        for kx, ky, kr in knots:
            r2 = ((X - kx) / 2.2) ** 2 + (Y - ky) ** 2
            bend = bend + np.sign(Y - ky + 1e-6) * kr * np.exp(-r2 / (kr * kr * 1.4))
        rings = (.5 + .5 * np.sin((Y + bend) * 2 * math.pi / 4.1 + 5 * noise(X * .01, Y * .1, sd + 4))) ** 4
        fine = noise(X * .05, Y * 1.5, sd + 5)
        cracks = smooth(.80, .88, noise(X * .016, Y * .42, sd + 6)) * smooth(1, 5, d)
        z = z - rings * .42 - fine * .28 - cracks * .9
        bare = WOOD * (1.02 - .36 * rings[..., None] - .2 * fine[..., None])
        bare = bare * (.86 + .3 * fbm(X * .02, Y * .08, sd + 8))[..., None]
        bare *= (1 - .45 * cracks[..., None])
        if paint is None:
            colour = bare
        else:
            worn = d - edge * (.22 + .95 * wear * noise(X * .05, Y * .18, sd + 9)) - 1.3 * wear * noise(X * .25, Y * .8, sd + 10)
            rubbed = smooth(.75, .83, noise(X * .028, Y * .6, sd + 11) + .10 * rings - .22 * smooth(6, 16, d)) * wear
            primer = np.clip(CREAM * .97 if paint is not CREAM else TEAL * 1.05, 0, 1)
            coat = paint * (1.03 - .13 * rings[..., None] - .10 * fine[..., None])
            coat = coat * (.90 + .2 * fbm(X * .03, Y * .06, sd + 12))[..., None]
            under = 2.6 * smooth(.42, .85, noise(X * .07, Y * .12, sd + 14))
            on_primer, on_paint = smooth(-.3, .3, worn), smooth(under - .1, under + .45, worn)
            on_primer = on_primer * (1 - rubbed)
            on_paint = on_paint * (1 - smooth(.0, .5, rubbed))
            colour = bare * (1 - on_primer)[..., None] + primer * on_primer[..., None]
            colour = colour * (1 - on_paint)[..., None] + coat * on_paint[..., None]
            z = z + on_paint * .35
        if trim:
            # leaf on the carved edge, worn through in places
            rubbed_off = smooth(.60, .68, noise(X * .10, Y * .24, sd + 15) + .22 * noise(X * .5, Y * .9, sd + 16))
            on_edge = smooth(-.2, .5, d) * (1 - smooth(.75, 1.15, d / edge)) * (1 - rubbed_off)
            colour = colour * (1 - on_edge)[..., None] + leaf(P, z * 1.2, trim, seed) * on_edge[..., None]
        lift = n * 2.5
        relief(P, d, z + lift + 3, colour)
        if side:
            # the thickness you see below it
            rows = int(round(side / (X[0, 1] - X[0, 0])))
            down = np.roll(d, -rows, 0)
            down[-rows:, :] = -5
            down = join(down, d)
            dark = full(P, DARK) * (1.0 + .5 * fine[..., None] + .35 * rings[..., None])
            relief(P, down + .25, np.clip(down, 0, 2) * .7 + lift - 1, dark, name="side")


def jag(x0, x1, y0, y1, seed, rough=3.0, notches=3):
    """A hand-cut board, with uneven ends where the grain splits."""
    r = np.random.RandomState(seed)
    pts = [(x0 + r.rand() * rough, y0 + r.rand() * rough * .5), ((x0 + x1) * (.4 + .2 * r.rand()) , y0 + r.rand() * rough * .8)]
    pts.append((x1 - r.rand() * rough, y0 + r.rand() * rough * .7))
    for k in range(notches):
        y = y0 + (y1 - y0) * (k + .7 + r.rand() * .4) / (notches + .8)
        deep = r.rand() * rough * 1.1
        pts += [(x1 - deep, y - 1.2), (x1 - rough * r.rand() * .6, y)]
    pts += [(x1 - r.rand() * rough, y1 - r.rand() * rough * .5), ((x0 + x1) * (.4 + .2 * r.rand()), y1 - r.rand() * rough * .6), (x0 + r.rand() * rough, y1 - r.rand() * rough * .7)]
    for k in range(notches):
        y = y1 - (y1 - y0) * (k + .7 + r.rand() * .4) / (notches + .8)
        deep = r.rand() * rough * 1.1
        pts += [(x0 + deep, y + 1.2), (x0 + rough * r.rand() * .6, y)]
    return pts


# ---------------------------------------------------------------- small carved things

def carve(P, layers, thick=3.4, bevel=2.4, rim=1.15, seed=3, catch=True, grain=True, metal=None):
    """Raised, painted shapes with a dark edge. layers is [(distance, paint, lift)]."""
    X, Y = P
    d, z = np.full(X.shape, -99.0), np.zeros(X.shape)
    colour = full(P, DARK)
    grains = noise(X * .12, Y * 1.1, seed) if grain else np.zeros(X.shape)
    for n, (dist, paint, lift) in enumerate(layers):
        dist = dist + (noise(X * .13, Y * .13, seed + n) - .5) * .7
        facet = .8 + .5 * np.floor(noise(X * .11, Y * .11, seed + 20 + n) * 4) / 4
        t = np.clip(dist / (bevel * facet), 0, 1)
        top = lift + thick * (1 - (1 - t) ** 1.6) - grains * .22 + .25 * noise(X * .2, Y * .2, seed + 40)
        here = smooth(-.12, .22, dist)[..., None]
        shade = (1.0 - .07 * grains) * (.95 + .09 * noise(X * .06, Y * .15, seed + 60))
        colour = colour * (1 - here) + paint * shade[..., None] * here
        z = np.where(dist > 0, top, z)
        d = np.maximum(d, dist)
    if metal:
        # small chips, mostly along the edges, show the wood
        chips = smooth(.86, .90, noise(X * .30, Y * .48, seed + 70) + .12 * (1 - smooth(.5, 3.5, d)))
        colour = leaf(P, z, metal, seed) * (1 - chips)[..., None] + WOOD * .82 * chips[..., None]
        z = z - .5 * chips
    relief(P, d, z + 1.5, colour, painted("leaf", .34) if metal else painted("icon", .62))
    if rim:
        relief(P, d + rim, np.clip(d + rim, 0, 1.2) + .1, full(P, DARK), painted("rim", .8))
    if catch:
        floor(X.max(), Y.max())


# Our own letters and numbers, cut with flat-ended strokes. Each is its width and a drawing in
# a box 100 tall.
W = 25


def glyph(P, c):
    L = lambda *pts, w=W, w2=None: cut(P, list(pts), w, w2, bend=False)
    K = lambda *pts, w=W, w2=None: cut(P, list(pts), w, w2)
    R = lambda cx, cy, rx, ry, w=W: line(P, [(cx + rx * math.cos(t), cy + ry * math.sin(t)) for t in np.linspace(.2, .2 + math.tau, 14)], w)
    if c == "0": return R(36, 50, 23, 37)
    if c == "1": return join(L((8, 70), (37, 91), w=20), L((35, 97), (35, 3), w=27))
    if c == "2": return join(K((10, 66), (18, 83), (36, 88), (54, 80), (56, 64), (45, 45), (28, 29), (13, 15)), L((4, 14), (69, 11), w=24))
    if c == "3": return join(K((9, 80), (30, 88), (51, 83), (54, 68), (45, 57), (28, 53)), K((28, 51), (49, 47), (60, 33), (51, 16), (30, 11), (7, 19)))
    if c == "4": return join(L((46, 97), (13, 32), w=24), L((4, 31), (74, 33), w=23), L((51, 62), (50, 3), w=25))
    if c == "5": return join(L((14, 88), (66, 89), w=23), L((21, 97), (18, 48), w=23), K((16, 56), (38, 60), (56, 50), (59, 33), (49, 16), (30, 11), (7, 17), w=23))
    if c == "6": return join(K((58, 91), (32, 78), (16, 54), (15, 33), w=23), R(39, 33, 24, 22, 22))
    if c == "7": return join(L((4, 87), (69, 89), w=24), L((58, 92), (27, 2), w=25, w2=28))
    if c == "8": return join(R(37, 72, 19, 18, 20), R(37, 31, 25, 21, 21))
    if c == "9": return join(K((17, 9), (43, 22), (59, 46), (60, 67), w=23), R(36, 67, 24, 22, 22))
    if c == "/": return L((6, 2), (38, 98), w=17)
    if c == "G": return join(K((66, 78), (48, 88), (27, 82), (15, 60), (15, 38), (28, 17), (48, 11), (68, 20)), L((66, 8), (64, 51), w=22), L((40, 45), (76, 45), w=19))
    if c == "O": return R(42, 50, 28, 37)
    if c == "F": return join(L((17, 98), (14, 2), w=26), L((8, 87), (68, 90), w=23), L((10, 51), (56, 53), w=22))
    if c == "i": return join(L((15, 62), (15, 2), w=25), poly(P, [(3, 91), (17, 98), (29, 87), (24, 72), (8, 72)]))
    if c == "s": return K((56, 53), (38, 59), (20, 55), (17, 43), (34, 34), (52, 27), (50, 14), (34, 10), (8, 15), w=22)
    if c == "h": return join(L((15, 99), (14, 2), w=25), K((16, 40), (30, 54), (47, 51), (53, 38), (54, 20), (54, 2), w=24))
    if c == "S": return K((68, 80), (48, 89), (25, 84), (19, 69), (33, 56), (54, 46), (66, 32), (59, 16), (38, 10), (8, 18), w=25)
    if c == "t": return join(L((21, 90), (20, 26), w=25), K((20, 34), (24, 15), (43, 13), w=23), L((2, 61), (45, 64), w=20))
    if c == "n": return join(L((15, 64), (14, 2), w=25), K((16, 40), (30, 54), (47, 51), (53, 38), (54, 20), (54, 2), w=24))
    if c == "r": return join(L((15, 64), (14, 2), w=25), K((17, 38), (27, 52), (46, 53), w=24))
    if c == "d": return join(L((56, 99), (56, 2), w=24), R(33, 31, 21, 20, 22))
    if c == "l": return L((15, 99), (16, 2), w=26)
    if c == "p": return join(L((14, 64), (12, -28), w=23), R(36, 31, 23, 21, 21))
    raise KeyError(c)


WIDE = {"0": 72, "1": 50, "2": 72, "3": 74, "4": 78, "5": 73, "6": 74, "7": 72, "8": 74, "9": 73, "/": 44, "G": 80, "O": 84,
        "F": 62, "i": 30, "s": 66, "h": 66, "S": 78, "l": 31, "p": 70, "t": 48, "n": 67, "r": 50, "d": 70}


def ampersand(P):
    """An & that is also a fish: the big loop is its body and head, and the ends are its tail."""
    w = 16
    loop = curve([(94, 8), (74, 32), (54, 55), (39, 74), (42, 91), (57, 93), (64, 80), (52, 66), (27, 52), (6, 33), (24, 12), (50, 5), (70, 17), (84, 38)], 5)
    tail = join(poly(P, [(78, 30), (92, 22), (113, 14), (104, 2), (88, -6), (72, 16)]), poly(P, [(74, 34), (80, 52), (96, 66), (104, 52), (97, 40), (88, 26)]))
    head = poly(P, curve([(-12, 34), (6, 50), (26, 56), (36, 40), (33, 18), (12, 12)], 3, True))
    out = join(line(P, loop, w), tail, head)
    cuts = join(line(P, curve([(30, 46), (24, 33), (28, 19)], 4), 2.6), line(P, [(-14, 27), (-2, 29)], 2.6),
                line(P, [(90, 15), (101, 10)], 2.2), line(P, [(87, 43), (95, 54)], 2.2))
    return [(out, MUSTARD, 0), (ell(P, 10, 38, 5.6, 6.4), PALE, 1.2), (ell(P, 9, 38, 3, 4), INK, 1.8), (np.minimum(cuts, out - 2), DARK, -.2)]


# ---------------------------------------------------------------- the pieces

PIECES = {}
# kept here but not drawn or packed: the wave button went on 2026-12-01 (the user's call), and
# the igloo took the crown's place so it isn't confused with the ice crown item
RETIRED = ("i_wave", "i_crown")
CAMERAS = {}         # pieces that need their own camera


def piece(name, w, h, scale=S):
    def keep(make):
        PIECES[name] = (w, h, scale, make)
        return make
    return keep


def boards(name, w, h, parts, **kw):
    """parts: [(points or a function of the grid, paint)]"""
    def make():
        P = grid(w, h)
        wood(P, [(poly(P, s) if isinstance(s, list) else s(P), paint) for s, paint in parts], **kw)
    PIECES[name] = (w, h, S, make)


# Race
PLACE = [(5, 22), (12, 93), (50, 96), (108, 89), (111, 28), (70, 8), (20, 11)]
boards("place", 116, 100, [(PLACE, TEAL)], seed=4, knots=[(92, 22, 7)])
for metal_name in METALS:
    boards("place_" + metal_name, 116, 100, [(PLACE, TEAL)], seed=4, knots=[(92, 22, 7)], trim=metal_name, bevel=5.6)
boards("lap", 96, 44, [([(3, 9), (6, 39), (80, 41), (93, 38), (83, 25), (94, 9), (78, 7)], DEEP)], seed=9, thick=4.5, side=4, bevel=3.2)
boards("pause", 60, 60, [([(9, 9), (4, 49), (22, 56), (54, 53), (56, 17), (40, 8)], MUSTARD)], seed=12, thick=5, side=4.5)
boards("action", 124, 124, [([(20, 14), (6, 40), (5, 82), (24, 114), (74, 119), (112, 104), (119, 58), (104, 19), (60, 9)], CORAL)],
       seed=21, thick=8, bevel=6, side=7, knots=[(22, 70, 8)])
boards("item", 84, 84, [([(14, 10), (5, 36), (12, 72), (40, 80), (75, 71), (79, 34), (66, 11)], CREAM)], seed=25, thick=6, side=5)


@piece("dish", 156, 156)
def dish():
    P = grid(156, 156)
    X, Y = P
    c = 78
    lobes = lambda r, k: join(line(P, [(c - r, c), (c + r, c)], k), line(P, [(c, c - r), (c, c + r)], k))
    out = blend(blend(line(P, [(c - 40, c + 1), (c + 40, c - 1)], 66), line(P, [(c, c - 41), (c, c + 40)], 64), 14), ell(P, c, c, 56, 56), 10)
    hollow = blend(line(P, [(c - 36, c), (c + 36, c)], 38), line(P, [(c, c - 36), (c, c + 36)], 38), 16)
    out = out + (noise(X * .07, Y * .07, 5) - .5) * 2.4
    hollow = hollow + (noise(X * .08, Y * .08, 8) - .5) * 1.2
    facet = np.floor(noise(X * .06, Y * .06, 2) * 5) / 5
    z = 11 * (1 - (1 - np.clip(out / (5 + 3 * facet), 0, 1)) ** 1.8)
    z = z - 8.5 * (1 - (1 - np.clip(hollow / 13, 0, 1)) ** 2)
    rings = (.5 + .5 * np.sin((Y + 8 * fbm(X * .012, Y * .04, 3)) * 2 * math.pi / 4.2)) ** 4
    fine = noise(X * .05, Y * 1.5, 6)
    z = z - .45 * rings - .3 * fine
    bare = WOOD * (1.02 - .34 * rings[..., None] - .2 * fine[..., None])
    coat = TEAL * (1.03 - .14 * rings[..., None] - .1 * fine[..., None]) * (.92 + .16 * fbm(X * .03, Y * .06, 11))[..., None]
    worn = np.minimum(out - 4.5 - 2.5 * noise(X * .06, Y * .2, 14), -hollow - 1.2 - 2 * noise(X * .08, Y * .3, 15))
    primer, paint = smooth(-.3, .3, worn)[..., None], smooth(.6, 1.2, worn)[..., None]
    colour = bare * (1 - primer) + CREAM * primer
    colour = colour * (1 - paint) + coat * paint
    inside = smooth(.5, 3.0, hollow)[..., None]
    colour = colour * (1 - inside) + bare * .72 * inside
    for dx, dy in ((-1, 0), (1, 0), (0, 1)):
        # cut into the rim and painted
        tip = (c + dx * 66, c + dy * 66)
        back_x, back_y = tip[0] - dx * 10, tip[1] - dy * 10
        mark = line(P, [(back_x - dy * 10, back_y + dx * 10), tip, (back_x + dy * 10, back_y - dx * 10)], 6.5)
        z = z - 1.6 * smooth(-.6, 1.4, mark)
        on = smooth(-.3, .3, mark)[..., None]
        colour = colour * (1 - on) + PALE * on
        edge = (smooth(-1.6, -.9, mark) * (1 - smooth(-.5, .1, mark)))[..., None]
        colour = colour * (1 - .75 * edge) + DARK * .75 * edge
    relief(P, out, z + 3, colour)
    n = int(6 / (X[0, 1] - X[0, 0]))
    down = np.roll(out, -n, 0)
    down[-n:, :] = -5
    relief(P, join(down, out) + .25, np.clip(join(down, out), 0, 2) * .7 - 1, full(P, DARK) * (1 + .4 * fine[..., None]), name="side")


def brake(P, colour):
    return [(line(P, [(7, 36), (22, 21), (37, 36)], 10), colour, 0), (line(P, [(7, 8), (37, 8)], 7.5), PALE, 0)]


@piece("mark_brake", 44, 50)
def mark_brake():
    P = grid(44, 50)
    carve(P, brake(P, CORAL))


@piece("mark_down", 34, 24)
def mark_down():
    P = grid(34, 24)
    carve(P, [(line(P, [(7, 16), (17, 7), (27, 16)], 6.5), PALE, 0)], thick=2.4)


@piece("mark_throw", 48, 42)
def mark_throw():
    """A curved arrow flying off the item: a tap throws one."""
    P = grid(48, 42, .3)
    bend = curve([(7, 8), (9, 22), (19, 31), (30, 28)], 5)
    carve(P, [(join(line(P, bend, 6, 7.5), poly(P, [(24, 39), (43, 23), (25, 15)])), PALE, 0)], rim=1.5)


@piece("mark_grip", 50, 44)
def mark_grip():
    """A flipper holding on over the edge: hold this one, don't tap it."""
    P = grid(50, 44, .3)
    arm = line(P, curve([(11, 12), (18, 16), (25, 21), (31, 26)], 5), 15, 15)
    tip = poly(P, curve([(22, 34), (34, 37), (43, 31), (42, 22), (35, 15), (26, 16)], 4, True))
    carve(P, [(blend(arm, tip, 4), rgb("55637f"), 0), (join(line(P, [(33, 29.5), (41, 30.5)], 1.6), line(P, [(33, 23), (40, 21)], 1.6)), DARK, .4)],
          thick=4, bevel=4, rim=1.8)


@piece("mark_jelly", 34, 36)
def mark_jelly():
    """Cut into the top of the steering while pushing up throws a jelly ahead."""
    P = grid(34, 36, .3)
    bell = np.minimum(ell(P, 17, 18, 13, 14.5), P[1] - 16)
    arms = join(*[line(P, curve([(x, 17), (x + 1.6, 12), (x - 1.2, 7), (x + .6, 3.5)], 4), 3.0, 2.2) for x in (8, 14, 20, 26)])
    spots = join(ell(P, 13, 24, 2.2, 2.8), ell(P, 21, 24, 2.2, 2.8))
    carve(P, [(arms, PALE, 0), (bell, rgb("bcdcea"), .6), (spots, PALE, 1.0)], thick=2.6, bevel=2.0, rim=1.4)


# Menus
def fish_board(P):
    body = poly(P, curve([(38, 46), (58, 80), (110, 97), (168, 88), (208, 52), (170, 20), (110, 9), (60, 18)], 3, True))
    tail = poly(P, [(50, 48), (34, 66), (8, 88), (16, 50), (6, 14), (34, 28)])
    fin = poly(P, [(92, 88), (112, 108), (142, 104), (138, 86)])
    return join(blend(body, tail, 3), fin)


@piece("play", 216, 114)
def play_board():
    P = grid(216, 114)
    wood(P, [(fish_board(P), CORAL)], seed=31, thick=8, bevel=6, side=7, knots=[(66, 34, 7)])
    gill = line(P, curve([(156, 80), (149, 64), (149, 46), (156, 28)], 5), 3.4)
    marks = [(gill, DARK, 0), (ell(P, 181, 60, 7.4, 8.2), PALE, 0), (ell(P, 182, 60, 4, 5), INK, 1),
             (line(P, [(31, 59), (21, 72)], 3), DARK, 0), (line(P, [(31, 40), (20, 28)], 3), DARK, 0)]
    carve(P, marks, thick=1.8, bevel=1.4, rim=.6, catch=False)
    for thing in scene.objects:
        if thing.name.startswith(("relief", "rim")) and thing.data.materials[0].name in ("icon", "rim") and not thing.hide_render:
            thing.location.z = 10.6
boards("wide_a", 132, 84, [([(8, 14), (3, 44), (12, 77), (120, 80), (127, 56), (118, 11), (64, 8)], MUSTARD)], seed=36, thick=6, side=5.5)
boards("wide_b", 132, 84, [([(6, 9), (9, 58), (26, 78), (106, 79), (126, 60), (128, 10), (70, 12)], TEAL)], seed=37, thick=6, side=5.5, knots=[(22, 30, 6)])
boards("back", 72, 60, [([(4, 32), (26, 54), (64, 56), (67, 30), (69, 11), (28, 9)], CREAM)], seed=41, thick=5, side=4.5)
boards("block_a", 72, 72, [([(8, 12), (5, 58), (30, 67), (66, 62), (67, 14), (44, 8)], TEAL)], seed=43, thick=5.5, side=5)
boards("block_b", 72, 72, [([(12, 9), (4, 34), (13, 64), (52, 68), (68, 46), (64, 11)], CORAL)], seed=44, thick=5.5, side=5)
boards("block_c", 72, 72, [([(6, 10), (9, 63), (61, 67), (68, 40), (60, 12), (32, 8)], MUSTARD)], seed=45, thick=5.5, side=5)
boards("block_d", 72, 72, [([(9, 13), (4, 50), (20, 67), (64, 65), (68, 22), (50, 8)], CREAM)], seed=46, thick=5.5, side=5)
boards("key", 46, 50, [([(5, 8), (3, 42), (18, 46), (42, 44), (43, 11), (26, 7)], CREAM)], seed=47, thick=4, side=4, bevel=3)

# Long boards: the middle stretches along the grain
boards("plate", 180, 50, [([(4, 10), (8, 44), (90, 45), (164, 45), (177, 41), (167, 27), (178, 10), (160, 8), (90, 8)], CREAM)], seed=51, thick=5, side=4.5)
boards("row_a", 180, 52, [(jag(3, 177, 8, 48, 5, 4), TEAL)], seed=52, thick=4.5, side=4, bevel=3.2)
boards("row_b", 180, 52, [(jag(3, 177, 8, 48, 6, 4), CREAM)], seed=53, thick=4.5, side=4, bevel=3.2)
boards("row_c", 180, 52, [(jag(3, 177, 8, 48, 7, 4), MUSTARD)], seed=54, thick=4.5, side=4, bevel=3.2)
boards("shelf", 180, 22, [(jag(2, 178, 6, 20, 8, 3, 1), None)], seed=55, thick=5, side=4, bevel=3.4)
boards("rail_a", 190, 88, [(jag(3, 187, 46, 84, 11, 4, 2), TEAL), (jag(6, 184, 8, 49, 12, 4, 2), TEAL)], seed=56, thick=5, side=5)
boards("rail_b", 190, 88, [(jag(6, 184, 46, 84, 13, 4, 2), CREAM), (jag(3, 187, 8, 49, 14, 4, 2), CREAM)], seed=57, thick=5, side=5)


def upright(name, paint, seed):
    """A tall board for the wall: the same wood turned on its side."""
    w, h = 64, 230

    def make():
        X, Y = grid(w, h)
        Q = (Y, X)
        d = np.minimum(X - 1.2, w - 1.2 - X) + (noise(Y * .03, X * .1, seed) - .5) * .5
        before = set(scene.objects)
        wood((X, Y), [], seed=seed)
        # the same sums as wood(), with the grain running up
        bend = 7 * (fbm(Y * .012, X * .05, seed) - .5)
        rings = (.5 + .5 * np.sin((X + bend) * 2 * math.pi / 5.2)) ** 4
        fine = noise(Y * .05, X * 1.5, seed + 1)
        rub = smooth(.74, .84, noise(Y * .02, X * .5, seed + 2))
        coat = paint * (1.02 - .12 * rings[..., None] - .1 * fine[..., None]) * (.9 + .2 * fbm(Y * .02, X * .06, seed + 3))[..., None]
        bare = WOOD * .8 * (1 - .3 * rings[..., None])
        worn = smooth(1.2, 2.4, d + noise(Y * .06, X * .3, seed + 5) - .5) * (1 - rub)
        colour = bare * (1 - worn[..., None]) + coat * worn[..., None]
        z = 4 * (1 - (1 - np.clip(d / 2.6, 0, 1)) ** 2) - .4 * rings - .25 * fine
        relief((X, Y), np.full(X.shape, 9.0), z, np.where(d[..., None] < .4, DARK, colour))
    PIECES[name] = (w, h, 2.0, make)


upright("wall_a", rgb("c9774f"), 61)
upright("wall_b", rgb("c06d49"), 62)


@piece("peg", 20, 22)
def peg():
    P = grid(20, 22, .3)
    carve(P, [(poly(P, [(4, 5), (3, 16), (8, 19), (16, 18), (17, 7), (12, 3)]), WOOD * .9, 2)], thick=6, bevel=3, rim=.8)


# Snow, laid over the top edge of a board. Boards look finished without it.
def snow(name, w, h, bumps, seed):
    @piece(name, w, h)
    def make():
        P = grid(w, h)
        X, Y = P
        r = np.random.RandomState(seed)
        d = np.full(X.shape, -99.0)
        base = h - 14
        for k in range(bumps):
            x = 10 + (w - 20) * (k + .5 + (r.rand() - .5) * .6) / bumps
            end = min(1.0, min(x, w - x) / (w * .2))
            size = (w - 20) / bumps * (.75 + .35 * r.rand())
            d = blend(d, ell(P, x, base, size, (6.5 + 4 * r.rand()) * (.6 + .4 * end)), 3.5)
            if r.rand() < .7:
                d = blend(d, line(P, [(x, base - 2), (x + (r.rand() - .5) * 4, base - 4 - 8 * r.rand() * end)], 11 * (.75 + .5 * r.rand())), 4.5)
        d = blend(d, line(P, [(10, base), (w - 10, base + 1)], 11), 3)
        d = d + (noise(X * .16, Y * .16, seed) - .5) * 1.3
        z = 5.5 * np.sqrt(np.clip(1 - (1 - np.clip(d / 7, 0, 1)) ** 2, 0, 1)) + .9 * fbm(X * .25, Y * .25, seed + 3) + .35 * noise(X * 1.3, Y * 1.3, seed + 5)
        low = smooth(1.5, 7.0, d)[..., None]
        colour = full(P, rgb("c5dcf0")) * (1 - low) + SNOW * low
        relief(P, d, z, colour, painted("snow", .75, .25))
        floor(w, h)


snow("snow_s", 64, 38, 3, 71)
snow("snow_m", 108, 40, 5, 72)
snow("snow_l", 176, 44, 7, 75)


# Wool
def stitch_mesh():
    """One half of a knitted V: a plump strand with a few threads in it."""
    if "stitch" in bpy.data.meshes:
        return bpy.data.meshes["stitch"]
    verts, faces, around, along = [], [], 14, 10
    for i in range(along + 1):
        t = i / along
        r = math.sin(math.pi * min(.97, max(.03, t))) ** .55
        for k in range(around):
            a = math.tau * k / around
            fat = 1 + .10 * math.cos(3 * a + t * 5)
            verts.append(((t - .5) * 2, r * .42 * fat * math.cos(a), r * .42 * fat * math.sin(a)))
    for i in range(along):
        for k in range(around):
            a, b = i * around + k, i * around + (k + 1) % around
            faces.append((a, a + around, b + around, b))
    mesh = bpy.data.meshes.new("stitch")
    mesh.from_pydata(verts, [], faces)
    for f in mesh.polygons:
        f.use_smooth = True
    return mesh


def wool(colour):
    name = "wool_%02x%02x%02x" % tuple(int(v * 255) for v in colour)
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    shade = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shade.inputs["Base Color"].default_value = (*to_linear(colour), 1)
    shade.inputs["Roughness"].default_value = .95
    shade.inputs["Sheen Weight"].default_value = .25
    return m


def stitch(at, along, out, length, colour):
    thing = bpy.data.objects.new("stitch", stitch_mesh())
    scene.collection.objects.link(thing)
    x = Vector(along).normalized()
    z = Vector(out)
    z = (z - x * z.dot(x)).normalized()
    y = z.cross(x)
    half = length / 2
    thing.matrix_world = Matrix.Translation(at) @ Matrix(((x[0] * half, y[0] * half, z[0] * half, 0), (x[1] * half, y[1] * half, z[1] * half, 0),
                                                           (x[2] * half, y[2] * half, z[2] * half, 0), (0, 0, 0, 1)))
    thing.material_slots  # the mesh is shared, so the colour goes on the object
    if not thing.data.materials:
        thing.data.materials.append(None)
    thing.material_slots[0].link = "OBJECT"
    thing.material_slots[0].material = wool(colour)
    return thing


def cord(name, colours, period=8, w=60, h=15):
    """A straight knitted cord whose ends match, for drawing along any path."""
    @piece(name, w, h)
    def make():
        gap = w / period
        for k in range(-2, period + 3):
            colour = colours[(k % period) * len(colours) // period]
            for row in (-1, 1):
                stitch((gap * (k + .5), h / 2 + row * 2.75, 5), (1, -row * .62, 0), (0, row * .5, 1), gap * 1.62, colour)
                stitch((gap * (k + .5), h / 2 + row * 4.0, 2), (1, -row * .3, 0), (0, row, .4), gap * 1.5, colour * .62)


cord("cord_pick", [CORAL, CORAL, PALE, PALE])
cord("cord_hang", [MUSTARD])
cord("cord_focus", [DEEP, DEEP, PALE, PALE])


@piece("knob", 66, 66)
def knob():
    c, r = 33.0, 26.5
    rows = 9
    for k in range(rows):
        # rows of Vs round a ball, tipped a little towards us
        lat = -math.pi / 2 + math.pi * (k + .5) / rows
        around = max(5, int(round(19 * math.cos(lat))))
        for j in range(around):
            lon = math.tau * (j + .5 * (k % 2)) / around
            n = Vector((math.cos(lat) * math.sin(lon), math.sin(lat), math.cos(lat) * math.cos(lon)))
            n.rotate(Matrix.Rotation(.45, 3, "Z") @ Matrix.Rotation(.5, 3, "X"))
            if n.z < -.3:
                continue
            up = Vector((0, 1, 0))
            up.rotate(Matrix.Rotation(.45, 3, "Z") @ Matrix.Rotation(.5, 3, "X"))
            right = up.cross(n).normalized()
            up = n.cross(right)
            size = r * math.pi / rows
            for side in (-1, 1):
                at = Vector((c, c, 30)) + n * r * .96 + right * side * size * .31
                stitch(at, up * .85 + right * side * .52, n, size * 1.72, MUSTARD if (k % 4) != 1 else PALE)
    ball = bpy.ops.mesh.primitive_uv_sphere_add(radius=r * .95, location=(c, c, 30))
    bpy.context.object.data.materials.append(wool(MUSTARD * .5))


# Numbers and letters
for letter in "0123456789/":
    def make_number(letter=letter):
        k = .62
        P = grid(WIDE[letter] * k + 6, 68)
        carve(P, [(glyph((np.array((P[0] - 3) / k), (P[1] - 3) / k), letter) * k, PALE, 0)], thick=5, bevel=4.4, rim=1.9, seed=ord(letter))
    PIECES["n_" + ("slash" if letter == "/" else letter)] = (WIDE[letter] * .62 + 6, 68, S, make_number)
for letter in "123GO":
    def make_big(letter=letter):
        k = .95
        P = grid(WIDE[letter] * k + 8, 103)
        carve(P, [(glyph(((P[0] - 4) / k, (P[1] - 4) / k), letter) * k, PALE, 0)], thick=7, bevel=6.5, rim=2.6, seed=ord(letter))
    PIECES["b_" + letter] = (WIDE[letter] * .95 + 8, 103, 2.4, make_big)


# The places: a big number with small raised letters after it, all as one picture
ORDER = {1: ("st", "gold"), 2: ("nd", "silver"), 3: ("rd", "bronze")}


def make_place(n):
    def make():
        P = grid(104, 72, .34)
        after, metal = ORDER.get(n, ("th", None))
        big, small, gap = .62, .31, 3.0
        # the letters share strokes' edges, so they can sit close
        wide = WIDE[str(n)] * big + gap + sum(WIDE[c] for c in after) * small + 1.0
        x = (104 - wide) / 2
        d = glyph(((P[0] - x) / big, (P[1] - 5) / big), str(n)) * big
        x += WIDE[str(n)] * big + gap
        for c in after:
            d = join(d, glyph(((P[0] - x) / small, (P[1] - 35.5) / small), c) * small)
            x += WIDE[c] * small + 1.0
        carve(P, [(d, PALE, 0)], thick=5, bevel=3.6, rim=1.9, seed=40 + n, metal=metal)
    return make


for place_now in range(1, 9):
    PIECES["p_%d" % place_now] = (104, 72, S, make_place(place_now))


@piece("title", 340, 206, 2.9)
def title():
    P = grid(340, 206, .5)
    top = [(12, 112), (8, 188), (60, 194), (150, 196), (214, 190), (222, 172), (212, 156), (226, 122), (190, 110), (90, 106)]
    low = [(104, 26), (92, 64), (104, 102), (180, 108), (258, 100), (330, 92), (334, 56), (322, 12), (250, 10), (170, 20)]
    wood(P, [(poly(P, low), TEAL), (poly(P, top), CORAL)], seed=81, thick=8, bevel=6, side=7, wear=.9, knots=[(30, 176, 8), (312, 30, 8)])
    for thing in scene.objects:
        if thing.name.startswith("relief") or thing.name.startswith("side"):
            thing.location.z -= 14
    layers = []

    def word(text, x, y, k, fall, lean, gap):
        for n, c in enumerate(text):
            tilt = lean + (-1) ** n * .035
            Q = placed(P, x + WIDE[c] * k / 2, y + fall * n + 50 * k, k, tilt)
            Q = (Q[0] - 50 + WIDE[c] / 2, Q[1])
            layers.append((glyph(Q, c) * k, PALE, 0))
            x += WIDE[c] * k + gap
    word("Fish", 22, 118, .70, -.2, .03, 6)
    # each letter sits a little lower than the one before
    word("Slips", 110, 36, .66, -1.6, -.05, 6.2)
    for d, paint, lift in ampersand(placed(P, 270, 146, .88, .0)):
        layers.append((d * .88, paint, lift + 1.5))
    carve(P, layers, thick=6, bevel=5, rim=2.2, seed=83, catch=False)


# Symbols: 48 points, or 80 for the big button
def symbol(name, draw, size=48, **kw):
    def make():
        P = grid(size, size, .3 if size < 60 else .4)
        k = size / 100
        k *= .92
        Q = ((P[0] - size / 2) / k + 50, (P[1] - size / 2) / k + 50)
        layers = [(d * k, paint, lift) for d, paint, lift in draw(Q)]
        carve(P, layers, thick=kw.get("thick", 2.8), bevel=kw.get("bevel", 2.1), rim=kw.get("rim", 1.15), seed=len(PIECES))
    PIECES["i_" + name] = (size, size, S, make)


one = lambda d, paint=PALE: [(d, paint, 0)]
arc = lambda cx, cy, r, a, b, n=18: [(cx + r * math.cos(t), cy + r * math.sin(t)) for t in np.linspace(a, b, n)]


def spin_arrow(P, cx, cy, r, a, b, w, tip):
    pts = arc(cx, cy, r, a, b)
    way = 1 if b > a else -1
    ex, ey = pts[-1]
    tx, ty = -math.sin(b) * way, math.cos(b) * way
    nx, ny = math.cos(b), math.sin(b)
    head = poly(P, [(ex + nx * tip, ey + ny * tip), (ex + tx * tip * 1.5, ey + ty * tip * 1.5), (ex - nx * tip, ey - ny * tip)])
    return join(line(P, pts, w), head)


def jumper(P):
    body = poly(P, [(28, 12), (27, 60), (35, 86), (65, 86), (73, 60), (72, 12)])
    arms = join(cut(P, [(33, 76), (10, 34)], 20), cut(P, [(67, 76), (90, 34)], 20))
    neck = cut(P, [(34, 88), (66, 88)], 13)
    stripe = np.minimum(join(line(P, [(26, 46), (34, 54), (42, 46), (50, 54), (58, 46), (66, 54), (74, 46)], 5)), body - 1)
    return [(arms, CORAL * .95, 0), (body, CORAL, .5), (neck, PALE, 1), (stripe, PALE, .9), (cut(P, [(27, 16), (73, 16)], 9), PALE, 1)]


def igloo(P):
    dome = np.minimum(ell(P, 50, 14, 43, 70), P[1] - 12)
    door = np.minimum(ell(P, 50, 12, 15, 30), P[1] - 12)
    cuts = join(line(P, [(12, 42), (88, 42)], 3.5), line(P, [(24, 66), (76, 66)], 3.5), line(P, [(50, 42), (50, 64)], 3.5),
                line(P, [(32, 66), (36, 78)], 3), line(P, [(68, 66), (64, 78)], 3), line(P, [(24, 14), (24, 42)], 3), line(P, [(76, 14), (76, 42)], 3))
    return [(dome, PALE, 0), (np.minimum(cuts, dome - 3), rgb("8fbcc9"), .2), (door + 3, rgb("8fbcc9"), .5), (door, INK, -.4)]


def small_fish(P, paint=PALE, eye=INK):
    body = poly(P, curve([(24, 50), (48, 74), (76, 70), (95, 50), (76, 30), (48, 26)], 4, True))
    tail = poly(P, [(44, 54), (26, 72), (3, 80), (12, 50), (3, 20), (26, 28), (44, 46)])
    return [(join(body, tail), paint, 0), (ell(P, 77, 55, 5, 6), eye, 1), (line(P, [(60, 38), (64, 50), (60, 62)], 4), paint * .6, .3)]


def lock(P):
    shackle = np.minimum(ring(P, 50, 56, 20, 28, 11), P[1] - 48)
    body = poly(P, [(17, 10), (14, 54), (30, 58), (84, 56), (86, 14), (60, 8)])
    return [(shackle, PALE, 0), (body, PALE, .4), (join(ell(P, 50, 37, 7, 7), line(P, [(50, 36), (50, 22)], 6)), INK, 0)]


def door_open(P):
    frame = np.minimum(poly(P, [(14, 6), (14, 94), (86, 94), (86, 6)]), -poly(P, [(27, -6), (27, 81), (73, 81), (73, -6)]))
    leaf = poly(P, [(27, 8), (27, 81), (58, 70), (58, 0)])
    return [(frame, PALE, 0), (poly(P, [(27, 8), (27, 81), (73, 81), (73, 8)]), INK, -1.5), (leaf, MUSTARD, 1), (ell(P, 51, 36, 4, 5), DARK, 1.6)]


def leave(P):
    frame = np.minimum(poly(P, [(6, 8), (6, 92), (58, 92), (58, 8)]), -poly(P, [(19, 20), (19, 80), (72, 80), (72, 20)]))
    frame = join(frame, poly(P, [(44, 74), (44, 92), (58, 92), (58, 74)]), poly(P, [(44, 8), (44, 26), (58, 26), (58, 8)]))
    arrow = join(cut(P, [(34, 50), (76, 50)], 14), poly(P, [(68, 74), (97, 50), (68, 26)]))
    return [(frame, PALE, 0), (arrow, CORAL, 1)]


def track(P):
    """A bend of track, and an arrow dropping back onto it."""
    left = curve([(6, 10), (22, 30), (24, 52), (44, 64)], 6)
    run = line(P, curve([(8, 14), (44, 18), (72, 28), (94, 14)], 6), 20, 15)
    groove = line(P, curve([(8, 14), (44, 18), (72, 28), (94, 14)], 6), 5)
    down = join(line(P, curve([(14, 62), (26, 88), (48, 88), (58, 68)], 6), 10), poly(P, [(38, 68), (80, 72), (60, 40)]))
    return [(run, rgb("8fd0d2"), 0), (groove, PALE, .6), (down, PALE, 0)]


def swap(P):
    top = join(cut(P, [(12, 70), (70, 70)], 12), poly(P, [(64, 92), (95, 70), (64, 48)]))
    low = join(cut(P, [(88, 28), (30, 28)], 12), poly(P, [(36, 50), (5, 28), (36, 6)]))
    return [(top, PALE, 0), (low, MUSTARD, 0)]


def cup(P):
    bowl = poly(P, [(24, 90), (30, 52), (44, 40), (56, 40), (70, 52), (76, 90)])
    ears = join(ring(P, 24, 70, 13, 14, 8), ring(P, 76, 70, 13, 14, 8))
    stem = join(poly(P, [(45, 46), (43, 20), (57, 20), (55, 46)]), poly(P, [(28, 6), (32, 22), (68, 22), (72, 6)]))
    return [(ears, MUSTARD * .9, 0), (stem, MUSTARD * .92, 0), (bowl, MUSTARD, .6)] + [(d * .34, p, l + 1) for d, p, l in small_fish(placed(P, 50, 68, .34))]


def crown(P):
    return [(poly(P, [(12, 16), (6, 72), (30, 50), (50, 86), (70, 50), (94, 72), (88, 16)]), MUSTARD, 0),
            (cut(P, [(12, 18), (88, 18)], 12), CORAL, .8)]


def clock(P):
    face = ell(P, 50, 46, 36, 37)
    top = join(cut(P, [(50, 78), (50, 96)], 14), cut(P, [(38, 94), (62, 94)], 9), cut(P, [(76, 74), (86, 84)], 10))
    return [(top, PALE, 0), (face, PALE, .3), (ell(P, 50, 46, 27, 28), DEEP, -.3), (line(P, [(50, 66), (50, 46), (64, 38)], 7), PALE, .8)]


def waves_of_signal(P, colour=PALE):
    out = [(ell(P, 50, 18, 10, 10), colour, 0)]
    for r in (30, 52):
        out.append((line(P, arc(50, 16, r, .7, math.pi - .7), 10.5), colour, 0))
    return out


def lost(P):
    return waves_of_signal(P) + [(line(P, [(16, 10), (86, 88)], 17), DARK, 1), (line(P, [(17, 11), (85, 87)], 11), CORAL, 2.5)]


def again(P):
    return join(spin_arrow(P, 50, 48, 32, 2.0, -2.9 + .0, 13, 17))


def both_ways(P):
    return join(spin_arrow(P, 50, 50, 33, 2.9, .75, 11, 14), spin_arrow(P, 50, 50, 33, -.25, -2.4, 11, 14))


def key_(P):
    return join(ring(P, 27, 62, 16, 16, 12), cut(P, [(40, 54), (90, 22)], 12), cut(P, [(70, 36), (60, 18)], 10), cut(P, [(86, 26), (77, 10)], 10))


def flag(P):
    cloth = poly(P, [(24, 90), (54, 94), (92, 84), (86, 64), (90, 46), (54, 54), (24, 48)])
    cells = join(*[poly(P, [(24 + 22 * i, 91 - 2 * i), (46 + 22 * i, 91 - 2 * i), (46 + 22 * i, 71 - 2 * i), (24 + 22 * i, 71 - 2 * i)]) if (i % 2) == 0
                   else poly(P, [(24 + 22 * i, 70), (46 + 22 * i, 70), (46 + 22 * i, 46), (24 + 22 * i, 46)]) for i in range(3)])
    return [(cut(P, [(20, 98), (16, 3)], 10), MUSTARD, 0), (cloth, PALE, .3), (np.minimum(cells, cloth - 1), INK, .6)]


def make_room(P):
    base = [(d * .84, p, l) for d, p, l in igloo(placed(P, 42, 42, .84))]
    return base + [(join(cut(P, [(78, 51), (78, 99)], 19), cut(P, [(54, 75), (102, 75)], 19)), DARK, 1.0),
                   (join(cut(P, [(78, 56), (78, 94)], 13), cut(P, [(59, 75), (97, 75)], 13)), MUSTARD, 3)]


symbol("pause", lambda P: one(join(cut(P, [(32, 86), (30, 14)], 22), cut(P, [(69, 88), (70, 15)], 22))))
symbol("play", lambda P: one(poly(P, [(24, 8), (20, 92), (30, 94), (90, 54), (90, 46), (32, 7)])), 64, thick=3.6, bevel=3)
symbol("back", lambda P: one(join(cut(P, [(34, 50), (94, 52)], 20), poly(P, [(48, 88), (4, 50), (48, 12)]))))
symbol("next", lambda P: one(poly(P, curve([(30, 90), (46, 92), (84, 52), (84, 46), (46, 8), (28, 12), (56, 50)], 1, True))))
symbol("again", lambda P: one(again(P)))
symbol("turn", lambda P: one(both_ways(P)))
symbol("jumper", jumper, 60)
symbol("cup", cup)
symbol("fish", small_fish)
symbol("clock", clock)
symbol("make", make_room, 60)
symbol("key", lambda P: one(key_(P), MUSTARD), 60)
symbol("home", igloo)
symbol("open", door_open)
symbol("lock", lock)
symbol("leave", leave)
symbol("tick", lambda P: one(join(cut(P, [(10, 52), (40, 18)], 19), cut(P, [(34, 16), (90, 86)], 19))))
symbol("cross", lambda P: one(join(cut(P, [(14, 14), (86, 86)], 20), cut(P, [(14, 86), (86, 14)], 20))))
symbol("rub", lambda P: [(poly(P, [(4, 50), (34, 86), (94, 84), (95, 18), (34, 14)]), PALE, 0),
                          (join(line(P, [(48, 36), (76, 64)], 9), line(P, [(48, 64), (76, 36)], 9)), INK, .5)])
symbol("crown", crown)
symbol("track", track)
symbol("flag", flag)
symbol("lost", lost)
symbol("link", lambda P: waves_of_signal(P))
symbol("bubble", lambda P: one(join(ell(P, 18, 50, 11, 11), ell(P, 50, 50, 11, 11), ell(P, 82, 50, 11, 11))))


@piece("dot", 22, 22)
def dot():
    """A plain white disc: tidy() draws it, for the map line."""
    floor(22, 22)


@piece("ice_block", 104, 92)
def ice_block():
    P = grid(104, 92)
    X, Y = P
    d = poly(P, [(4, 5), (2, 84), (34, 89), (101, 86), (102, 8), (60, 3)]) + (noise(X * .1, Y * .1, 4) - .5) * 1.4
    t = np.clip(d / 6, 0, 1)
    z = 9 * (1 - (1 - t) ** 1.6) + 5 * noise(X * .022 + Y * .012, Y * .025 - X * .01, 9)
    streak = smooth(.62, .8, noise(X * .03 + Y * .05, Y * .09 - X * .03, 12))
    colour = full(P, rgb("6cc3cc")) * (.85 + .3 * fbm(X * .03, Y * .03, 3))[..., None]
    colour = colour * (1 - .5 * streak[..., None]) + PALE * .5 * streak[..., None]
    rim = (1 - smooth(1, 6, d))[..., None]
    colour = colour * (1 - .65 * rim) + SNOW * .65 * rim
    relief(P, d, z + 2, colour, painted("ice", .25))
    relief(P, d + 1.4, np.clip(d + 1.4, 0, 1), full(P, DEEP * .6))


@piece("trophy", 76, 84)
def trophy():
    """A stand-in until the trophy has its own design: a fish on a snowball."""
    P = grid(76, 84)
    ball = ell(P, 38, 27, 24, 23)
    layers = [(ball, SNOW, 0)] + [(d * .62, p, l + 2) for d, p, l in small_fish(placed(P, 38, 60, .62, .25), MUSTARD)]
    carve(P, layers, thick=7, bevel=9, rim=1.6, grain=False)


# ---------------------------------------------------------------- things made from the penguin

COLOURS = ["", "penguin_blue_1", "penguin_blue_2", "penguin_green_1", "penguin_teal_1"]
HEADS, BODIES = ["hat", "goggles", "earmuffs"], ["scarf", "jumper", "cape"]
# the other kinds' models and pictures are in --kinds, or with our own
KIND_PATH = next((a[8:] for a in ARGS if a.startswith("--kinds=")), os.path.dirname(PENGUIN))
KINDS = {"ours": PENGUIN}
for other in ("emperor", "magellanic", "macaroni", "chinstrap"):
    if os.path.exists(os.path.join(KIND_PATH, "penguin_%s.glb" % other)):
        KINDS[other] = os.path.join(KIND_PATH, "penguin_%s.glb" % other)
HEAD_SIZE, COAT_SIZE, CLOTHES_SIZE = 44, 64, 96
COLOUR_PATH = next((a[10:] for a in ARGS if a.startswith("--colours=")), os.path.join(ROOT, "models", "penguin"))
loaded = {}


def penguin(kind, clip="stand", part=0.0):
    """The penguin's meshes, posed by one of its own clips, `part` of the way through."""
    if kind not in loaded:
        before, moves = set(bpy.data.objects), set(bpy.data.actions)
        bpy.ops.import_scene.gltf(filepath=KINDS[kind])
        new = set(bpy.data.objects) - before
        rig = next(o for o in new if o.type == "ARMATURE")
        for track_ in rig.animation_data.nla_tracks if rig.animation_data else []:
            track_.mute = True
        things = {o.name.split(".")[0]: o for o in new if o.type == "MESH" and o.parent == rig}
        for o in new:
            o.hide_render = True
        loaded[kind] = {"rig": rig, "things": things, "moves": set(bpy.data.actions) - moves}
        if kind != "ours":
            # their models leave the pictures out: the skin has its own, and the clothes share ours
            wool_ = penguin("ours")["hat"].data.materials[0]
            for name, thing in things.items():
                thing.data.materials.clear()
                thing.data.materials.append(wool_)
            for name in things:
                if name == "penguin" or name.startswith("crest"):
                    things[name].data.materials[0] = skin_of(kind)
        print("penguin parts:", kind, sorted(things))
    poses = loaded[kind]
    key = (clip, part)
    if key not in poses:
        poses["rig"].animation_data.action = next(a for a in poses["moves"] if a.name.startswith(clip + "_penguin"))
        first, last = poses["rig"].animation_data.action.frame_range
        frame = first + (last - first) * part
        scene.frame_set(int(frame), subframe=frame - int(frame))
        deps = bpy.context.evaluated_depsgraph_get()
        poses[key] = {}
        for name, thing in poses["things"].items():
            mesh = bpy.data.meshes.new_from_object(thing.evaluated_get(deps))
            mesh.transform(thing.matrix_world)
            poses[key][name] = bpy.data.objects.new(name, mesh)
    return poses[key]


def posed(clip, part, x, y, size, yaw=0.0, pitch=0.0, roll=0.0, colour=1, squash=.55, lift=2.0):
    """The real penguin as a raised figure: seen from its right side, facing right, then turned
    (yaw towards us, pitch to see its back, roll as a drawing). `size` is its longest side."""
    body = bpy.data.objects.new("figure", penguin("ours", clip, part)["penguin"].data)
    inked_things.objects.link(body)
    colour_of(body, colour)
    side = Matrix(((0, 1, 0, 0), (0, 0, 1, 0), (1, 0, 0, 0), (0, 0, 0, 1)))
    turn = Matrix.Rotation(roll, 4, "Z") @ Matrix.Rotation(pitch, 4, "X") @ side @ Matrix.Rotation(-yaw, 4, "Z")
    at = np.array([tuple(turn @ v.co) for v in body.data.vertices])
    low, high = at.min(0), at.max(0)
    k = size / max(high[0] - low[0], high[1] - low[1])
    middle = (low + high) / 2
    body.matrix_world = (Matrix.Translation((x, y, lift)) @ Matrix.Diagonal((k, k, k * squash, 1))
                         @ Matrix.Translation((-middle[0], -middle[1], -low[2])) @ turn)
    body["outline"] = True
    return body


def pose_symbol(name, size, lines, *figures):
    """Real penguins with a few carved lines. figures are the arguments for posed()."""
    def make():
        P = grid(size, size, .4)
        k = size * .92 / 100
        Q = ((P[0] - size / 2) / k + 50, (P[1] - size / 2) / k + 50)
        layers = [(d * k, paint, lift) for d, paint, lift in lines(Q)] if lines else []
        if layers:
            carve(P, layers, thick=3.2, bevel=2.5, rim=1.5, seed=len(name))
        else:
            floor(size, size)
        for clip, part, x, y, big, extra in figures:
            posed(clip, part, size / 2 + (x - 50) * k, size / 2 + (y - 50) * k, big * k, **extra)
    PIECES["i_" + name] = (size, size, S, make)


def facing(points_to_scene, *things):
    """Puts copies of penguin parts in front of the camera: points_to_scene is (scale, middle, turn)."""
    scale, middle, turn = points_to_scene
    # the model faces +Y with z up; we look down -Z, with y up
    look = Matrix.Rotation(-math.pi / 2, 4, "X") @ Matrix.Rotation(math.pi + turn, 4, "Z")
    out = []
    for thing in things:
        copy = bpy.data.objects.new(thing.name, thing.data)
        scene.collection.objects.link(copy)
        centre = look @ Vector(middle)
        copy.matrix_world = Matrix.Scale(scale, 4) @ Matrix.Translation(-centre) @ look
        out.append(copy)
    return out


def skin_of(kind):
    m = penguin("ours")["penguin"].data.materials[0].copy()
    m.name = "skin_" + kind
    next(n for n in m.node_tree.nodes if n.type == "TEX_IMAGE").image = bpy.data.images.load(
        os.path.join(KIND_PATH, "penguin_%s.png" % kind), check_existing=True)
    return m


def colour_of(body, index, kind="ours"):
    if not COLOURS[index]:
        return
    mesh = body.data.copy()
    body.data = mesh
    material = mesh.materials[0].copy()
    mesh.materials[0] = material
    picture = next(n for n in material.node_tree.nodes if n.type == "TEX_IMAGE")
    path = os.path.join(COLOUR_PATH, COLOURS[index] + ".png")
    if kind != "ours":
        path = os.path.join(KIND_PATH, COLOURS[index].replace("penguin_", "penguin_%s_" % kind) + ".png")
    picture.image = bpy.data.images.load(path, check_existing=True)


def head_view(kind):
    """Every kind's head comes out the same width. The goggles show how wide that is."""
    reach = lambda k: max(v.co.x for v in penguin(k)["goggles"].data.vertices)
    part = reach(kind) / reach("ours")
    top = max(v.co.z for v in penguin(kind)["penguin"].data.vertices)
    return HEAD_SIZE / (1.64 * .86 * part), (0, 0, top - 1.64 * .13 * part), .0


def put(things, w, h):
    for t in things:
        t.location += Vector((w / 2, h / 2, 60))


def make_head(kind, index):
    def make():
        parts = penguin(kind)
        body = facing(head_view(kind), parts["penguin"])
        colour_of(body[0], index, kind)
        put(body, HEAD_SIZE, HEAD_SIZE)
    return make


def crest_for(kind, part):
    """The macaroni's crest is tucked under what's on its head, as it is in the game."""
    name = {"hat": "crest_tucked_hat", "goggles": "crest_tucked_band", "earmuffs": "crest_tucked_band", "bare": "crest"}.get(part)
    return name if name in penguin(kind) else None


def make_worn(kind, part):
    def make():
        parts = penguin(kind)
        shown = [parts[name] for name in (part, crest_for(kind, part)) if name in parts]
        things = facing(head_view(kind), parts["penguin"], *shown)
        things[0].is_holdout = True
        put(things, HEAD_SIZE, HEAD_SIZE)
    return make


def body_colour(index):
    """The colour on the penguin's back, taken from its own picture."""
    mesh = penguin("ours")["penguin"].data
    picture = next(n for n in mesh.materials[0].node_tree.nodes if n.type == "TEX_IMAGE").image
    if COLOURS[index]:
        picture = bpy.data.images.load(os.path.join(COLOUR_PATH, COLOURS[index] + ".png"), check_existing=True)
    w, h = picture.size
    pixels = np.empty(w * h * 4, np.float32)
    picture.pixels.foreach_get(pixels)
    pixels = pixels.reshape(h, w, 4)
    layer = mesh.uv_layers.active.data
    found = []
    for face in mesh.polygons:
        if face.normal.y < -.75 and .0 < face.center.z < .6:
            u, v = np.mean([tuple(layer[k].uv) for k in face.loop_indices], 0)
            found.append(pixels[int(v * h) % h, int(u * w) % w, :3])
    return np.median(np.array(found), 0)


def daub():
    m = painted("daub", .34)
    next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Specular IOR Level"].default_value = .5
    return m


def make_coat(index):
    """A thick daub of paint. Only its colour changes."""
    def make():
        size = COAT_SIZE
        P = grid(size, size, .28)
        X, Y = P
        q = size / 60
        d = blend(ell(P, 29 * q, 31 * q, 21 * q, 18 * q, .25), ell(P, 36 * q, 27 * q, 16 * q, 15 * q, -.4), 6)
        d = d + 2.0 * (noise(X * .09, Y * .09, 90) - .5)
        # brush marks, going round a little. Every colour is this same daub
        along, across = X * math.cos(.5) + Y * math.sin(.5), -X * math.sin(.5) + Y * math.cos(.5)
        across = across + 3 * np.sin(along * .07)
        marks = noise(along * .035, across * .42, 95)
        puff = np.sqrt(np.clip(1 - (1 - np.clip(d / 11, 0, 1)) ** 2, 0, 1))
        for _ in range(90):
            # the shapes meet in creases
            puff = np.where(d > 1.5, (np.roll(puff, 2, 0) + np.roll(puff, -2, 0) + np.roll(puff, 2, 1) + np.roll(puff, -2, 1)) / 4, puff)
        z = 10 * puff + 2.0 * marks * smooth(2, 9, d)
        colour = body_colour(index)
        relief(P, d, z, full(P, colour), daub())
        # a second light, so it comes out as bright as its own colour
        light("SUN", (0, 0, 60), 1.5, (1, .98, .94), .2, (12, -10, 0))
        print("colour", index, [int(v * 255) for v in colour])
        floor(size, size)
    return make


# how each hangs: turned round, tipped to look down into it, and where its peg is (parts of the
# picture), with the peg behind (False) or in front (True)
HANG = {"hat": (.0, .25, .5, .93, False), "goggles": (0, .95, .5, .93, True), "earmuffs": (.0, .12, .5, .80, True),
        "scarf": (-.38, .22, .5, .90, True), "jumper": (.0, .55, .5, .86, True), "cape": (.0, .02, .5, .95, False)}


def clear_lens(thing):
    """The lenses show the face behind them. Off the face, they're one plain colour."""
    mesh = thing.data.copy()
    thing.data = mesh
    material = mesh.materials[0].copy()
    mesh.materials[0] = material
    node = next(n for n in material.node_tree.nodes if n.type == "TEX_IMAGE")
    picture = node.image
    w, h = picture.size
    pixels = np.empty(w * h * 4, np.float32)
    picture.pixels.foreach_get(pixels)
    pixels = pixels.reshape(h, w, 4)
    uv = np.array([tuple(k.uv) for k in mesh.uv_layers.active.data])
    x0, y0 = np.floor(uv.min(0) * (w, h)).astype(int)
    x1, y1 = np.ceil(uv.max(0) * (w, h)).astype(int)
    own = pixels[y0:y1, x0:x1, :3]
    # the frame and strap are strong orange; everything else in there is lens
    # the face and eyes are the only dark things in it that aren't the strap's strong orange
    face_ = (own[..., 0] < .93) & (own[..., 2] > .09)
    own[face_] = rgb("f8a552")
    copy = bpy.data.images.new("goggles", w, h)
    copy.pixels.foreach_set(pixels.ravel())
    copy.pack()
    node.image = copy


def make_clothes(part):
    def make():
        size = CLOTHES_SIZE
        turn, tip, px, py, in_front = HANG[part]
        thing = bpy.data.objects.new(part, penguin("ours")[part].data)
        scene.collection.objects.link(thing)
        if part == "goggles":
            clear_lens(thing)
        # from in front, with z up the picture
        look = Matrix.Rotation(tip, 4, "X") @ Matrix.Rotation(-math.pi / 2, 4, "X") @ Matrix.Rotation(math.pi + turn, 4, "Z")
        at = np.array([tuple(look @ v.co) for v in thing.data.vertices])
        low, high = at.min(0), at.max(0)
        k = size * .90 / max(high[0] - low[0], (high[1] - low[1]) * 1.08)
        middle = (low + high) / 2
        # in the middle, with room for its peg
        tall = (high[1] - low[1]) * k
        head = min(size * .955, size * .53 + tall / 2)
        if not in_front:
            head = min(size * .90, head)
        shift = Vector((size / 2 - middle[0] * k, head - high[1] * k, 2 - low[2] * k * .36))
        thing.matrix_world = Matrix.Translation(shift) @ Matrix.Diagonal((k, k, k * .36, 1)) @ look
        P = grid(size, size, .4)
        x, y = size * px, head - tall * (1 - py) if in_front else head + 1
        w = 5.4
        d = poly(P, [(x - w, y - w), (x - w * .9, y + w), (x - 1, y + w * 1.25), (x + w, y + w * .85), (x + w * .95, y - w * .9), (x + 1, y - w * 1.2)])
        grains = noise(P[0] * .5, P[1] * 1.6, 6)
        t = np.clip(d / 2.4, 0, 1)
        deep = (high[2] - low[2]) * k * .36
        top = deep * .52 + 5 if in_front else 1
        relief(P, d, top + 4 * (1 - (1 - t) ** 2) - grains * .5, WOOD[None, None] * (1.0 - .2 * grains[..., None]), name="peg")
        floor(size, size)
    return make


# ---- symbols with the real penguin in them: (clip, part of it, x, y, size, turns), in a 100 box

def speed_lines(*spots):
    return lambda P: [(join(*[line(P, [(x0, y), (x1, y)], 7) for x0, x1, y in spots]), PALE, 0)]


pose_symbol("tuck", 84, speed_lines((2, 17, 66), (0, 12, 48), (3, 16, 30)),
            ("tuck", .25, 59, 49, 80, dict(yaw=.55, pitch=.12, roll=.0)))
pose_symbol("jump", 84, lambda P: [(join(line(P, [(22, 3), (50, 19), (78, 3)], 10)), PALE, 0)],
            ("cheer_stand", .5, 50, 65, 70, dict(yaw=1.15, pitch=.0)))
pose_symbol("dive", 84, lambda P: [(line(P, [(6, 5), (94, 5)], 9), PALE, 0), (join(line(P, [(6, 76), (20, 88)], 7), line(P, [(2, 54), (12, 63)], 7)), PALE, 0)],
            ("slide", .25, 57, 54, 84, dict(yaw=.95, pitch=.50, roll=-.72)))
pose_symbol("trick", 84, lambda P: [(join(spin_arrow(P, 50, 50, 43, 2.5, -.2, 8, 11), spin_arrow(P, 50, 50, 43, -.65, -3.35, 8, 11)), PALE, 0)],
            ("trick_2", .75, 50, 50, 68, dict(yaw=.0, pitch=.0)))


def waves(P):
    hill = [(x, 31 + 11 * math.sin(x * .098 + .6)) for x in np.linspace(4, 96, 30)]
    return [(line(P, hill, 9), PALE, 0), (line(P, [(x, y - 18) for x, y in hill], 9), PALE, 0)]


pose_symbol("wave", 84, waves, ("tuck", .25, 51, 72, 64, dict(yaw=.55, pitch=.12, roll=-.26)))
pose_symbol("friends", 72, None, ("stand", 0, 32, 50, 72, dict(yaw=1.95, colour=0)), ("stand", 0, 68, 50, 72, dict(yaw=1.2, colour=2, lift=4.0)))
pose_symbol("quick", 72, speed_lines((0, 18, 74), (0, 12, 54), (0, 16, 34)), ("walk", .25, 57, 50, 88, dict(yaw=.75)))

for kind_name in KINDS:
    for number in range(len(COLOURS)):
        PIECES["head_%s_%d" % (kind_name, number)] = (HEAD_SIZE, HEAD_SIZE, S, make_head(kind_name, number))
    for part_name in HEADS + BODIES + (["bare"] if kind_name == "macaroni" else []):
        PIECES["on_%s_%s" % (kind_name, part_name)] = (HEAD_SIZE, HEAD_SIZE, S, make_worn(kind_name, part_name))
for number in range(len(COLOURS)):
    PIECES["coat_%d" % number] = (COAT_SIZE, COAT_SIZE, S, make_coat(number))
for part_name in HEADS + BODIES:
    PIECES["wear_" + part_name] = (CLOTHES_SIZE, CLOTHES_SIZE, S, make_clothes(part_name))


# ---------------------------------------------------------------- places to stand: the wardrobe hut and the title's ledge
#
# Metres, x to the right, y away from us, z up, with the penguin's feet at zero. The camera is
# the same as stage.gd's, so the game's penguin stands in the picture.

FEET = -.7                  # the model's own height for the ground
STAGE_HALF = 1.26           # half of what stage.gd fits in (its top and feet)
STAGE_LOW = -.10            # the bottom of that, under the feet
STAGE_TURN = .32
EYE = STAGE_LOW + STAGE_HALF
AWAY = STAGE_HALF / math.tan(math.radians(12))
# left, top, width, height (metres, at the penguin) and pixels for each metre
SCENES = {"tall": (-1.5, 2.65, 3.0, 5.9, 345), "wide": (-1.55, 2.5, 6.0, 2.9, 340)}


def hewn(light=1.0, red=0.0, name="hewn"):
    """Warm, unpainted wood, with the grain along each piece's own x."""
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n, link = m.node_tree.nodes, m.node_tree.links.new
    shade = next(k for k in n if k.type == "BSDF_PRINCIPLED")
    shade.inputs["Roughness"].default_value = .72
    where, info = n.new("ShaderNodeTexCoord"), n.new("ShaderNodeObjectInfo")
    shift = n.new("ShaderNodeVectorMath")
    shift.operation = "MULTIPLY_ADD"
    shift.inputs[1].default_value = (1.1, 11, 11)
    link(where.outputs["Object"], shift.inputs[0])
    far = n.new("ShaderNodeMath")
    far.operation = "MULTIPLY"
    far.inputs[1].default_value = 37.0
    link(info.outputs["Random"], far.inputs[0])
    link(far.outputs[0], shift.inputs[2])
    broad, fine = n.new("ShaderNodeTexNoise"), n.new("ShaderNodeTexNoise")
    broad.inputs["Scale"].default_value, broad.inputs["Detail"].default_value, broad.inputs["Distortion"].default_value = 1.5, 3, .9
    fine.inputs["Scale"].default_value, fine.inputs["Detail"].default_value = 6.5, 4
    for tex in (broad, fine):
        link(shift.outputs[0], tex.inputs["Vector"])
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = .30, .72
    low, high = rgb("6a3618"), rgb("cb803f")
    for k, c in ((0, low), (1, high)):
        ramp.color_ramp.elements[k].color = (*to_linear(np.clip(c * light + np.array([red, 0, 0]), 0, 1)), 1)
    mix = n.new("ShaderNodeMath")
    mix.operation = "MULTIPLY_ADD"
    mix.inputs[1].default_value = .45
    link(fine.outputs["Fac"], mix.inputs[0])
    half = n.new("ShaderNodeMath")
    half.operation = "MULTIPLY"
    half.inputs[1].default_value = .58
    link(broad.outputs["Fac"], half.inputs[0])
    link(half.outputs[0], mix.inputs[2])
    link(mix.outputs[0], ramp.inputs["Fac"])
    link(ramp.outputs["Color"], shade.inputs["Base Color"])
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = .7, .012
    link(mix.outputs[0], bump.inputs["Height"])
    link(bump.outputs["Normal"], shade.inputs["Normal"])
    return m


def plain(name, colour, rough=.6, metal=0.0, shine=0.0):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    shade = next(k for k in m.node_tree.nodes if k.type == "BSDF_PRINCIPLED")
    shade.inputs["Base Color"].default_value = (*to_linear(colour), 1)
    shade.inputs["Roughness"].default_value = rough
    shade.inputs["Metallic"].default_value = metal
    if shine:
        shade.inputs["Emission Color"].default_value = (*to_linear(colour), 1)
        shade.inputs["Emission Strength"].default_value = shine
    return m


def loft(name, rings, material, caps=True):
    """A closed skin through rings of points, all the same length."""
    verts = [tuple(p) for ring_ in rings for p in ring_]
    n = len(rings[0])
    faces = [(i * n + k, i * n + (k + 1) % n, (i + 1) * n + (k + 1) % n, (i + 1) * n + k)
             for i in range(len(rings) - 1) for k in range(n)]
    if caps:
        faces += [tuple(range(n))[::-1], tuple((len(rings) - 1) * n + k for k in range(n))]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    import bmesh
    b = bmesh.new()
    b.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(b, faces=b.faces)
    b.to_mesh(mesh)
    b.free()
    for f in mesh.polygons:
        f.use_smooth = len(f.vertices) == 4
    mesh.materials.append(material)
    thing = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(thing)
    return thing


def beam(a, b, wide, deep, seed=0, material=None, rough=.05):
    """A hand-cut beam or plank from a to b: `wide` across as we see it, `deep` away from us."""
    a, b = Vector(a), Vector(b)
    long = (b - a).length
    r = np.random.RandomState(seed)
    steps = max(6, int(long / .09))
    rings = []
    for i in range(steps + 1):
        t = i / steps
        end = min(1, min(t, 1 - t) * long / .018 + .80)
        sway = (fbm(np.array(t * long * 2.2), np.array(seed * 1.7), seed) - .5) * wide * rough * 2.2
        ring_ = []
        for k in range(20):
            ang = math.tau * k / 20
            c, s = math.cos(ang), math.sin(ang)
            reach = (abs(c) ** 7 + abs(s) ** 7) ** (-1 / 7)
            lump = 1 + rough * 1.6 * (noise(np.array(t * long * 5 + 3), np.array(k * .55 + seed), seed + 2) - .5)
            ring_.append(((t - .5) * long, c * reach * deep / 2 * end * lump, s * reach * wide / 2 * end * lump + sway))
        rings.append(ring_)
    thing = loft("beam", rings, material or hewn())
    along = (b - a).normalized()
    away = Vector((0, 1, 0))
    up = along.cross(away).normalized()
    if up.z < 0 or (abs(up.z) < .01 and up.x < 0):
        up = -up
    away = up.cross(along)
    thing.matrix_world = Matrix.Translation((a + b) / 2) @ Matrix(((along.x, away.x, up.x, 0), (along.y, away.y, up.y, 0), (along.z, away.z, up.z, 0), (0, 0, 0, 1)))
    return thing


def white():
    m = plain("deep_snow", rgb("f3f7ff"), .8)
    shade = next(k for k in m.node_tree.nodes if k.type == "BSDF_PRINCIPLED")
    shade.inputs["Subsurface Weight"].default_value = .0
    # bluer than it is red, or shadows on it look pink
    shade.inputs["Subsurface Radius"].default_value = (.35, .6, 1.0)
    shade.inputs["Subsurface Scale"].default_value = .03
    if not any(k.type == "BUMP" for k in m.node_tree.nodes):
        n, link = m.node_tree.nodes, m.node_tree.links.new
        tex, bump = n.new("ShaderNodeTexNoise"), n.new("ShaderNodeBump")
        tex.inputs["Scale"].default_value, tex.inputs["Detail"].default_value = 70, 4
        bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = .25, .006
        link(tex.outputs["Fac"], bump.inputs["Height"])
        link(bump.outputs["Normal"], shade.inputs["Normal"])
    return m


def snowfall(a, b, deep, tall, drip=.06, seed=0):
    """Snow lying along the top of something from a to b, hanging over its front."""
    a, b = Vector(a), Vector(b)
    long = (b - a).length
    along = (b - a) / long
    steps = max(10, int(long / .018))
    rings = []
    for i in range(steps + 1):
        t = i / steps
        x = t * long
        end = (1 - (1 - min(1, min(t, 1 - t) * long / (tall * .9))) ** 3) ** (1 / 3) * .97 + .03
        puff = tall * end * (.75 + .6 * fbm(np.array(x * 6.0), np.array(seed * 3.1), seed))
        hang = drip * end * (.25 + 2.0 * max(0, float(noise(np.array(x * 13.0), np.array(seed * 1.3), seed + 5)) - .35))
        ring_ = []
        for k in range(24):
            ang = math.tau * k / 24
            c, s = math.cos(ang), math.sin(ang)
            y = c * deep / 2 * (.9 + .1 * end)
            z = s * puff if s > 0 else s * tall * .35 * end
            if c < -.35:
                z -= hang * smooth(-.35, -.95, c) * (1 if s < .5 else .3)
            ring_.append(a + along * x + Vector((0, y, z)))
        rings.append(ring_)
    return loft("snow", rings, white())


def snow_ledge(x0, x1, front, back_, seed=3):
    """The deep snow to stand on: flat where the feet are, then rolling over the front edge."""
    xs = np.linspace(x0, x1, int((x1 - x0) / .014))
    rings = []
    for x in xs:
        end = min(1.0, (min(x - x0, x1 - x)) / .12)
        end = math.sqrt(max(0.0, 1 - (1 - end) ** 2))
        hang = .07 + .13 * max(0, float(fbm(np.array(x * 4.4), np.array(seed * 1.0), seed)) - .28) * 2 + .05 * float(noise(np.array(x * 14.0), np.array(2.0), seed))
        lip = -front + .035 * (float(noise(np.array(x * 6.0), np.array(5.0), seed)) - .5)
        ring_ = [(x, back_, -.13)]
        for k in range(17):
            y = back_ + (lip - back_) * k / 16
            away = smooth(.25, .75, math.hypot(x, y))
            bumps = .12 * (float(fbm(np.array(x * 3.0 + 9), np.array(y * 3.0), seed + 2)) - .4) * float(away)
            ring_.append((x, y, (bumps - .002) * end - .12 * (1 - end)))
        for k in range(1, 8):
            ang = math.pi * k / 7
            ring_.append((x, lip - .055 * math.sin(ang), -hang * end * (1 - math.cos(ang)) / 2 - .12 * (1 - end)))
        ring_.append((x, lip + .10, -.13))
        # the ends are round seen from above too
        half = (lip + back_) / 2
        ring_ = [(px, half + (py - half) * (.5 + .5 * end), pz) for px, py, pz in ring_]
        rings.append(ring_)
    return loft("ledge_snow", rings, white())


def shadow_penguin():
    """Seen only as its shadow."""
    thing = bpy.data.objects.new("shadow_penguin", penguin("ours")["penguin"].data)
    scene.collection.objects.link(thing)
    # the model faces +y, and here we're on the -y side
    thing.matrix_world = Matrix.Translation((0, 0, .10 - FEET)) @ Matrix.Rotation(math.pi + STAGE_TURN, 4, "Z")
    thing.visible_camera = False
    return thing


def light(kind, at, power, colour, size, aim=None):
    thing = bpy.data.objects.new("light", bpy.data.lights.new("light", kind))
    thing.data.energy, thing.data.color = power, colour
    if kind == "SUN":
        thing.data.angle = size
    elif kind == "AREA":
        thing.data.size = size
    else:
        thing.data.shadow_soft_size = size
    thing.location = at
    if aim is not None:
        thing.rotation_euler = (Vector(aim) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(thing)
    return thing


def stage_camera(left, top, wide, tall, away=AWAY, eye=EYE):
    cam.data.type = "PERSP"
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.sensor_width = 36
    cam.data.lens = 36 * away / wide
    cam.data.shift_x = (left + wide / 2) / wide
    cam.data.shift_y = (top - tall / 2 - eye) / wide
    cam.location = (0, -away, eye)
    cam.rotation_euler = (math.pi / 2, 0, 0)


def pine(x, y, ground, tall, seed):
    r = np.random.RandomState(seed)
    beam((x, y, ground), (x, y, ground + tall * .3), tall * .06, tall * .06, seed)
    tiers = 8
    for n in range(tiers):
        low = ground + tall * (.12 + .74 * n / tiers)
        high = low + tall * .26
        wide = tall * .27 * (1 - .80 * n / tiers)
        rings = []
        lobes = 13 + n % 4
        colours = []
        for i in range(9):
            t = i / 8
            ring_ = []
            for k in range(48):
                ang = math.tau * k / 48 + n
                fringe = 1 + .22 * t * abs(math.sin(lobes * ang / 2)) - .10 * t * (k % 3 == 0)
                reach = wide * (.04 + .96 * t ** .85) * fringe
                droop = tall * .03 * t * t * (1.4 - abs(math.sin(lobes * ang / 2)))
                ring_.append((x + reach * math.cos(ang), y + reach * math.sin(ang), high + (low - high) * t - droop))
                cover = smooth(.47, .57, fbm(np.array(ang * 2.2 + n), np.array(t * 2.2 + seed), seed + n) + .16 * (1 - t) - .12 * (t > .93))
                colours.append(rgb("2c5548") * (.8 + .4 * r.rand()) * (1 - cover) + rgb("eef4ff") * cover)
            rings.append(ring_)
        rings.append([(x, y, low + tall * .05)] * 48)
        colours += [rgb("1d3a33")] * 48
        tier = loft("pine", rings, painted("pine", .85), caps=False)
        tier.data.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        values = np.ones((len(colours), 4))
        values[:, :3] = to_linear(np.array(colours))
        tier.data.color_attributes["Col"].data.foreach_set("color", values.ravel())


def outdoors():
    """Evening sky, mountains, snow banks and pines, at both sides of the hut."""
    sky = bpy.data.materials.new("sky")
    sky.use_nodes = True
    n, link = sky.node_tree.nodes, sky.node_tree.links.new
    n.clear()
    out, glow, colour = n.new("ShaderNodeOutputMaterial"), n.new("ShaderNodeEmission"), n.new("ShaderNodeAttribute")
    colour.attribute_name = "Col"
    link(colour.outputs["Color"], glow.inputs["Color"])
    link(glow.outputs[0], out.inputs["Surface"])
    X, Y = np.meshgrid(np.linspace(-60, 60, 120), np.linspace(-6, 32, 90))
    t = (Y + 2) / 26
    stops = [(-.2, "ffd9a6"), (.12, "ffc19a"), (.32, "eba9ae"), (.55, "a99bc9"), (1.2, "6f88c2")]
    c = full((X, Y), rgb(stops[0][1]))
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        k = np.clip((t - p0) / (p1 - p0), 0, 1)[..., None]
        c = np.where((t > p0)[..., None], rgb(c0) * (1 - k) + rgb(c1) * k, c)
    puff = smooth(.52, .78, fbm(X * .07 + 2, Y * .22, 21))[..., None] * .5
    c = c * (1 - puff) + rgb("ffe0c8") * puff
    stand = lambda y: Matrix(((1, 0, 0, 0), (0, 0, -1, y), (0, 1, 0, 0), (0, 0, 0, 1)))
    back_ = relief((X, Y), np.full(X.shape, 9.0), X * 0, c, sky, "sky")
    back_.matrix_world = stand(46)
    back_.visible_diffuse = False
    for far, high, base, dark, pale, seed in ((34, 10.5, .2, "8f9dca", "f6d9d6", 5), (24, 6.0, -.3, "7690c0", "eef1fb", 9)):
        X, Y = np.meshgrid(np.linspace(-30, 30, 420), np.linspace(-3, 14, 130))
        ridge = np.zeros(X.shape)
        for k, (size, part) in enumerate(((6.5, .6), (2.9, .27), (1.2, .13))):
            ridge += part * (1 - np.abs(2 * noise(X / size + seed * 3.3, X * 0 + k + .5, seed + k) - 1))
        d = base + high * (.25 + .85 * ridge) - Y
        # sharp ridges running down from the top, lit from one side
        warp = X + 1.1 * fbm(X * .5, Y * .5, seed + 8)
        crag = (1 - np.abs(2 * noise(warp * .42 + Y * .10, Y * .10, seed + 9) - 1)) + .5 * (1 - np.abs(2 * noise(warp * 1.0 - Y * .22, Y * .25, seed + 10) - 1))
        shade_ = smooth(-.22, .22, np.gradient(crag, X[0, 1] - X[0, 0], axis=1))[..., None]
        c = rgb(pale) * (1 - shade_) + rgb(dark) * shade_
        relief((X, Y), d, crag * .5, c, painted("mountain", .9), "mountain").matrix_world = stand(far)
    # rolling snow
    X, Y = np.meshgrid(np.linspace(-26, 26, 260), np.linspace(.75, 24, 150))
    z = -.40 + .9 * (fbm(X * .22, Y * .25, 31) - .1) * smooth(1.0, 4.0, Y) + .045 * (Y - 1)
    bank = relief((X, Y), np.full(X.shape, 9.0), z, full((X, Y), rgb("eaf1ff")), white(), "bank")
    for x, y, tall, seed in ((-1.80, 3.2, 2.9, 1), (-3.1, 5.2, 3.0, 2), (1.78, 3.3, 2.7, 3), (3.3, 4.6, 3.3, 4), (4.9, 4.3, 2.7, 5),
                             (6.4, 5.6, 3.4, 6), (-4.6, 7.5, 3.2, 7), (3.9, 8.4, 3.1, 8), (8.0, 7.5, 3.4, 9), (-1.85, 6.8, 2.4, 10), (5.9, 9.5, 3.0, 11)):
        pine(x, y, -.25 + .045 * y, tall, seed)


def blanket(x0, wide, beam_z, beam_y, half, long):
    """A knitted blanket over a beam: every stitch is real."""
    cols = 20
    gap = wide / cols
    tall = gap * .92
    rows = int(long / tall)
    over = 9
    red, deep, cream = rgb("b92f2b"), rgb("8d1f24"), rgb("f3dfb9")
    for r in range(rows + over):
        for c in range(cols):
            sway = .012 * math.sin(c * .55 + r * .03) * min(1, r / 18)
            x = x0 + (c + .5) * gap + .010 * math.sin(r * .11)
            if r < rows:
                at = Vector((x, beam_y - half - .012 - sway, beam_z - long + r * tall))
                up, face_ = Vector((0, 0, 1)), Vector((0, -1, 0))
            else:
                ang = math.pi * (r - rows + .5) / over
                at = Vector((x, beam_y - math.cos(ang) * (half + .012), beam_z + math.sin(ang) * (half + .012)))
                up, face_ = Vector((0, math.sin(ang), math.cos(ang))), Vector((0, -math.cos(ang), math.sin(ang)))
            zig = abs(c % 10 - 4.5)
            band = r % 30
            colour = red
            if band in (3, 4, 25, 26):
                colour = deep
            if 0 <= band - 8 - zig < 2.2 or 0 <= band - 14 - zig < 2.2:
                colour = cream
            for side in (-1, 1):
                stitch(at + Vector((side * gap * .25, 0, 0)), up + Vector((side * .55, 0, 0)), face_, tall * 1.85, colour)
    for c in range(0, cols, 2):
        x = x0 + (c + 1) * gap
        for k in range(3):
            for side in (-1, 1):
                stitch((x + side * .005, beam_y - half - .012, beam_z - long - .022 - k * .03), (side * .12 + .05 * math.sin(c), 0, 1), (0, -1, 0), .05,
                       deep if c % 4 else red)


def lantern(x, y, z):
    """Its glass is lit from inside. z is the middle of the glass."""
    metal = plain("iron", rgb("4b3a30"), .45, .7)
    warm = plain("lantern_glass", rgb("ffb347"), .3, 0, 1.7)
    flame = plain("flame", rgb("fff0b8"), .3, 0, 5.0)

    def turned(profile, material, sides=28):
        rings = [[(x + rr * math.cos(math.tau * k / sides), y + rr * math.sin(math.tau * k / sides), z + h) for k in range(sides)] for rr, h in profile]
        thing = loft("lantern", rings, material)
        return thing

    turned([(.015, -.20), (.125, -.195), (.13, -.165), (.105, -.15), (.10, -.135)], metal)
    glass = turned([(.082, -.135), (.096, -.06), (.096, .06), (.082, .135)], warm)
    core = turned([(.004, -.10), (.030, -.07), (.036, -.03), (.022, .03), (.003, .075)], flame)
    for part in (glass, core):
        part.visible_shadow = False
    core.location.y = -.085
    turned([(.10, .13), (.145, .14), (.14, .165), (.085, .215), (.055, .255), (.06, .27), (.02, .285)], metal)
    for k in range(4):
        ang = math.tau * (k + .5) / 4
        cx, cy = x + .112 * math.cos(ang), y + .112 * math.sin(ang)
        beam((cx, cy, z - .16), (cx, cy, z + .15), .014, .014, k, metal, 0)
    for h in (-.05, .05):
        rings = []
        for k in range(29):
            a = math.tau * k / 28
            rings.append([(x + (.104 + .006 * math.cos(b)) * math.cos(a), y + (.104 + .006 * math.cos(b)) * math.sin(a), z + h + .006 * math.sin(b))
                          for b in np.linspace(0, math.tau, 8, endpoint=False)])
        loft("lantern", rings, metal, caps=False)
    rings = []
    for k in range(25):
        a = math.pi * k / 24
        rings.append([(x + (.07 + .009 * math.cos(b)) * math.cos(a), y + .009 * math.sin(b), z + .27 + (.085 + .009 * math.cos(b)) * math.sin(a))
                      for b in np.linspace(0, math.tau, 8, endpoint=False)])
    loft("lantern", rings, metal)


def hut():
    """The wardrobe's scene. See 09_wardrobe.png."""
    outdoors()
    door, post, warm = hewn(.92, 0, "door_wood"), hewn(1.08, 0, "post_wood"), hewn(1.2, .02, "front_wood")
    # the door: planks with dark gaps, and two cross boards
    beam((-.86, 1.0, 1.4), (.86, 1.0, 1.4), 3.4, .04, 1, plain("gap", rgb("2a140b"), .9), 0)
    r = np.random.RandomState(4)
    for k in range(8):
        x = -.655 + .187 * k
        beam((x, .90 + .012 * r.rand(), -.1), (x + .006 * (r.rand() - .5), .90, 2.5), .178, .07, 10 + k, door, .03)
    beam((-.8, .83, 2.12), (.8, .83, 2.09), .15, .06, 20, door)
    # posts, the crossbeam and the gable
    for side in (-1, 1):
        beam((side * .86, .72, -.15), (side * .88, .72, 2.5), .21, .22, 30 + side, post)
    beam((-1.5, .55, 2.30), (1.5, .55, 2.33), .22, .2, 33, post)
    for side in (-1, 1):
        beam((side * 1.75, .42, 2.02), (side * .02, .42, 2.98), .2, .22, 36 + side, post)
        snowfall((side * 1.8, .38, 2.12), (side * .02, .38, 3.1), .32, .10, .07, 40 + side)
        beam((side * .88, .58, 1.93), (side * .52, .58, 2.27), .11, .12, 44 + side, post)
    # the beam with the blanket, at the left, and a bracket at the right
    beam((-1.62, .36, 1.47), (-.66, .36, 1.45), .13, .14, 50, post)
    snowfall((-1.60, .34, 1.545), (-1.08, .34, 1.545), .19, .06, .05, 51)
    blanket(-1.07, .35, 1.46, .36, .085, .80)
    beam((.74, .48, 1.30), (1.22, .48, 1.33), .13, .16, 53, post)
    snowfall((.78, .46, 1.375), (1.20, .46, 1.405), .2, .07, .06, 54)
    beam((.78, .50, 1.02), (1.12, .50, 1.00), .11, .12, 55, post)
    # short posts in front, with snow on top
    for side, tall in ((-1, .62), (1, .56)):
        x = side * 1.04
        beam((x, .12, -.2), (x, .12, tall), .25, .25, 60 + side, warm)
        snowfall((x - .155, .10, tall + .0), (x + .155, .10, tall + .0), .33, .15, .07, 62 + side)
    beam((.76, .26, 2.23), (.76, .62, 2.25), .07, .07, 66, post)
    lantern(.76, .30, 1.72)
    beam((.76, .30, 2.065), (.76, .30, 2.26), .016, .016, 67, plain("iron", rgb("4b3a30"), .45, .7), 0)
    # the ledge, and the boards under it
    beam((-1.62, -.12, -.22), (1.62, -.12, -.22), .2, 1.15, 70, warm, .02)
    snow_ledge(-1.60, 1.60, .66, .72, 8)
    beam((-1.5, -.42, -2.1), (1.5, -.42, -2.1), 3.5, .04, 90, plain("gap", rgb("2a140b"), .9), 0)
    for k in range(13):
        z = -.42 - .245 * k
        beam((-1.45 - .05 * (k % 2), -.56 + .03 * (k % 2), z), (1.45 + .05 * ((k + 1) % 2), -.56 + .03 * (k % 2), z - .006), .232, .09, 71 + k, warm if k % 3 else post)
    for side in (-1, 1):
        beam((side * 1.50, -.52, -3.6), (side * 1.50, -.52, -.28), .2, .2, 85 + side, post)
        snowfall((side * 1.30, -.60, -1.98), (side * 1.72, -.60, -1.98), .4, .14, .05, 88 + side)
    shadow_penguin()
    light("POINT", (.76, .20, 1.70), 62, (1.0, .58, .24), .10)
    light("AREA", (1.5, -1.9, 2.5), 62, (1.0, .72, .42), 1.1, (0, .4, .9))
    light("SUN", (0, 0, 5), 1.35, (1.0, .80, .62), .5, (1.9, 3.0, 0))
    back.inputs[0].default_value = (.74, .76, 1.0, 1)
    back.inputs[1].default_value = .44
    sun.hide_render = True


def title_ledge():
    """A small snowy ledge for the title's penguin."""
    warm = hewn(1.12, 0, "post_wood")
    beam((-.80, -.02, -.17), (.80, -.02, -.165), .16, .80, 5, warm, .03)
    for side in (-1, 1):
        beam((side * .52, -.30, -.40), (side * .52, -.30, -.20), .13, .16, 8 + side, warm)
    snow_ledge(-.82, .82, .46, .42, 14)
    shadow_penguin()
    sun.rotation_euler = (math.radians(40), math.radians(-24), 0)


def render_scene(name):
    left, top, wide, tall, dense = SCENES[name]
    path = os.path.join(OUT, "wardrobe_%s.png" % name)
    if ONLY and "scene_" + name not in ONLY and os.path.exists(path):
        return
    before = set(scene.objects)
    hut()
    stage_camera(left, top, wide, tall)
    scene.render.resolution_x, scene.render.resolution_y = int(wide * dense), int(tall * dense)
    scene.render.film_transparent = False
    scene.render.image_settings.color_mode = "RGB"
    scene.cycles.samples = 160
    scene.cycles.max_bounces = 6
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for o in set(scene.objects) - before:
        if o.name not in KEPT:
            bpy.data.objects.remove(o)
    plain_light()
    print("drawn scene", name, "%d x %d, %.1f MB in memory" % (wide * dense, tall * dense, wide * dense * tall * dense * 3 / 1048576), flush=True)


def plain_light():
    sun.hide_render = False
    sun.rotation_euler = (math.radians(-38), math.radians(-30), 0)
    back.inputs[0].default_value = (.86, .93, 1.0, 1)
    back.inputs[1].default_value = .62
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.cycles.samples = SAMPLES
    scene.cycles.max_bounces = 3
    cam.data.type = "ORTHO"
    cam.data.sensor_fit = "AUTO"
    cam.data.shift_x = cam.data.shift_y = 0
    cam.rotation_euler = (0, 0, 0)


KEPT = set()
# the title's ledge, in points: 150 for each metre, with the feet this far across and down
LEDGE_M = 150
PIECES["ledge"] = (270, 96, 2.6, title_ledge)
CAMERAS["ledge"] = lambda: stage_camera(-.9, .26, 1.8, .64)


# ---------------------------------------------------------------- render and pack
def read_png(path):
    image = bpy.data.images.load(path)
    image.colorspace_settings.name = "Non-Color"
    w, h = image.size
    out = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(out)
    bpy.data.images.remove(image)
    return out.reshape(h, w, 4)[::-1]


def write_png(path, pixels):
    h, w = pixels.shape[:2]
    image = bpy.data.images.new("out", w, h, alpha=True)
    image.colorspace_settings.name = "Non-Color"
    image.alpha_mode = "STRAIGHT"
    image.pixels.foreach_set(pixels[::-1].astype(np.float32).ravel())
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()
    bpy.data.images.remove(image)


def tidy(name, pixels, scale):
    """Clears the faint leftovers of a shadow, and gives the heads a round chin and a dark edge."""
    pixels = pixels.copy()
    alpha = pixels[..., 3]
    if name == "dot":
        rows, cols = alpha.shape
        y, x = np.mgrid[0:rows, 0:cols] + .5
        pixels[..., :3] = 1
        pixels[..., 3] = np.clip(30.5 - np.hypot(x - cols / 2, y - rows / 2), 0, 1)
        return pixels
    if name.startswith(("head_", "on_")):
        rows, cols = alpha.shape
        y, x = np.mgrid[0:rows, 0:cols]
        cx, cy, r = cols / 2, rows * .642, cols * .323
        # the chin and cheeks are round; hats can stick out above
        away = np.where(y > cy, np.hypot(x - cx, y - cy), np.abs(x - cx) * (.8 if name.startswith("on_") else 1)) - r
        alpha = alpha * np.clip(.5 - away, 0, 1)
        reach = int(round(1.5 * scale))
        wide = np.zeros_like(alpha)
        for dy in range(-reach, reach + 1):
            for dx in range(-reach, reach + 1):
                off = math.hypot(dx, dy)
                if off <= reach + .5:
                    wide = np.maximum(wide, np.roll(alpha, (dy, dx), (0, 1)) * min(1, reach + .5 - off))
        pixels[..., :3] = pixels[..., :3] * alpha[..., None] + INK * .55 * (1 - alpha[..., None])
        pixels[..., 3] = wide
    elif not name.startswith("wall_"):
        alpha = np.clip((alpha - .07) / .93, 0, 1)
        # a shadow fades out before the picture's edge, so it's never cut off straight
        rows, cols = alpha.shape
        y, x = np.mgrid[0:rows, 0:cols]
        edge = np.minimum(np.minimum(x, cols - 1 - x), np.minimum(y, rows - 1 - y))
        pixels[..., 3] = np.where((alpha < .93) & (pixels[..., :3].max(-1) < .25), alpha * smooth(0, 11 * scale, edge), alpha)
    return pixels


def render(name, shelf_x):
    w, h, scale, make = PIECES[name]
    path = os.path.join(CACHE, name + ".png")
    if ONLY and name not in ONLY and os.path.exists(path):
        return False
    holder = bpy.data.collections.new(name)
    before = set(scene.objects)
    make()
    made = [o for o in set(scene.objects) - before if not o.hide_render]
    scene.render.resolution_x, scene.render.resolution_y = int(round(w * scale)), int(round(h * scale))
    cam.location = (w / 2, h / 2, 300)
    cam.data.ortho_scale = max(scene.render.resolution_x, scene.render.resolution_y) / scale
    if name in CAMERAS:
        CAMERAS[name]()
    scene.render.use_freestyle = any("outline" in o for o in made)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    plain_light()
    # kept for the .blend, each out of the way of the others
    scene.collection.children.link(holder)
    for o in made:
        for c in list(o.users_collection):
            c.objects.unlink(o)
        holder.objects.link(o)
        o.location.x += shelf_x
        o.hide_render = True
    scene.render.use_freestyle = False
    print("drawn", name, flush=True)
    return True


def pack():
    """Trims each picture, then packs them, tallest first."""
    found = []
    for name, (w, h, scale, _) in PIECES.items():
        pixels = tidy(name, read_png(os.path.join(CACHE, name + ".png")), scale)
        solid = pixels[..., 3] > .012
        if not solid.any():
            # such as the emperor's cape, which is too low to show with its head
            print("nothing to see:", name)
            continue
        rows, cols = np.nonzero(solid.any(1))[0], np.nonzero(solid.any(0))[0]
        y0, y1, x0, x1 = rows[0], rows[-1] + 1, cols[0], cols[-1] + 1
        if name.startswith("cord_") or name.startswith("wall_"):
            x0, x1 = 0, pixels.shape[1]
        if name.startswith("wall_"):
            y0, y1 = 0, pixels.shape[0]
        found.append((name, pixels[y0:y1, x0:x1], x0 / scale, y0 / scale, w, h, scale))
    # the race's own pieces first, so they share one atlas
    first_ = ("place", "p_", "lap", "pause", "action", "item", "dish", "knob", "mark_", "n_", "b_", "cord_", "head_", "on_", "dot", "snow_", "key", "block_d",
              "i_pause", "i_tuck", "i_jump", "i_dive", "i_trick", "i_lost", "i_link", "i_bubble", "i_flag")
    found.sort(key=lambda f: (not f[0].startswith(first_), -f[1].shape[0]))
    pages, table = [], {}
    for name, pic, ox, oy, w, h, scale in found:
        ph, pw = pic.shape[0] + PAD * 2, pic.shape[1] + PAD * 2
        spot = None
        # as high up as it fits, on the first picture with room. "tops" is how far down each
        # column is filled
        for page in range(len(pages) + 1):
            if page == len(pages):
                pages.append({"tops": np.zeros(ATLAS, int), "pixels": np.zeros((ATLAS, ATLAS, 4), np.float32)})
            tops = pages[page]["tops"]
            best = min(((int(tops[x0:x0 + pw].max()), x0) for x0 in range(0, ATLAS - pw + 1, 4)))
            if best[0] + ph <= ATLAS:
                spot = {"page": page, "y": best[0], "x": best[1]}
                tops[best[1]:best[1] + pw] = best[0] + ph
                break
        x, y = spot["x"] + PAD, spot["y"] + PAD
        sheet = pages[spot["page"]]["pixels"]
        sheet[y:y + pic.shape[0], x:x + pic.shape[1]] = pic
        if name.startswith("cord_") or name.startswith("wall_"):
            # the ends carry on past the edge, so joins don't show
            for k in range(1, PAD // 2 + 1):
                sheet[y:y + pic.shape[0], x - k] = pic[:, -k if name.startswith("cord_") else 0]
                sheet[y:y + pic.shape[0], x + pic.shape[1] - 1 + k] = pic[:, k - 1 if name.startswith("cord_") else -1]
        table[name] = (spot["page"], x, y, pic.shape[1], pic.shape[0], round(ox, 3), round(oy, 3), round(w, 3), round(h, 3), scale)
    tall = []
    for n, page in enumerate(pages):
        height = min(ATLAS, int(math.ceil(page["tops"].max() / 128) * 128))
        tall.append(height)
        write_png(os.path.join(OUT, "atlas_%d.png" % n), page["pixels"][:height])
        print("atlas_%d: %d x %d, %.1f MB, %.0f%% full" % (n, ATLAS, height, ATLAS * height * 4 / 1048576,
              100 * (page["pixels"][:height, :, 3] > 0).mean()))
    scenes = ", ".join("\"%s\": [%s]" % (k, ", ".join(str(n) for n in v[:4])) for k, v in SCENES.items())
    lines = ["extends RefCounted", "## Where each piece is in the atlases. Made by tools/build_ui.py: don't edit.", "##",
             "## name: [atlas, x, y, width, height (pixels), left, top, whole width, whole height (points), pixels a point]", "",
             "const PAGES := %d" % len(pages),
             "## The wardrobe pictures: left, top, width and height in metres, from the penguin's feet.", "const SCENES := {%s}" % scenes,
             "const PIECES := {"]
    for name in sorted(table):
        lines.append("\t\"%s\": [%s]," % (name, ", ".join(str(v) for v in table[name])))
    lines += ["}", ""]
    os.makedirs(os.path.join(ROOT, "scripts", "ui"), exist_ok=True)
    with open(os.path.join(ROOT, "scripts", "ui", "atlas.gd"), "w", newline="\n") as f:
        f.write("\n".join(lines))


for old_name in RETIRED:
    PIECES.pop(old_name, None)
shelf = 0.0
drawn = 0
for piece_name in list(PIECES):
    drawn += render(piece_name, shelf + 400)
    shelf += PIECES[piece_name][0] + 20
pack()
for scene_name in SCENES:
    render_scene(scene_name)
print("DONE", drawn, "drawn of", len(PIECES))
if not ONLY:
    # the same pieces again with coarser meshes, to look at and edit
    FINE = 2.2
    for o in list(bpy.data.objects):
        if o not in (sun, cam):
            bpy.data.objects.remove(o)
    loaded.clear()
    KEPT.clear()
    bpy.ops.outliner.orphans_purge(do_recursive=True)
    shelf = 0.0
    for piece_name, (w, h, scale, make) in PIECES.items():
        before = set(scene.objects)
        make()
        holder = bpy.data.collections.new(piece_name)
        scene.collection.children.link(holder)
        for o in set(scene.objects) - before:
            for c in list(o.users_collection):
                c.objects.unlink(o)
            holder.objects.link(o)
            o.location.x += shelf
        plain_light()
        shelf += w + 20
    # the wardrobe's hut is behind the pieces
    before = set(scene.objects)
    hut()
    stage_camera(*SCENES["tall"][:4])
    scene.render.film_transparent = False
    scene.render.filepath = ""
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "ui.blend"), compress=True)
