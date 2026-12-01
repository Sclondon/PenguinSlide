"""Builds the race items: four penguin foods, the ice crown (and the one a penguin wears), the pufferfish (small, puffed up, and
the pieces it bursts into), the bubble they float in, the ink puddle and the
snowball, and renders the seven button icons (design: art/concepts/08_items.jpg, with changes).

    blender -b --factory-startup --python tools/build_items.py

Saves tools/items.blend (textures packed), models/items/items.glb and models/items/icon_*.png.

Everything faces Blender +Y, which is Godot -Z, in metres. Each food is scaled so its longest
side is FOOD_SIZE and its origin is the middle of its box. Every part is a tube of rings (tube(),
fin(), limb()) with its own rectangle of the one 512 picture; a painter colours each pixel of the
rectangle from the point of the part's surface it lands on, in metres before that scaling. Left
and right sides share the same paint (the +X side's).

The bubble is a plain smooth sphere with no picture or UVs: models/items/bubble.gdshader moves
and colours it.
"""
import bpy, bmesh, os, math
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "models", "items")
os.makedirs(OUT, exist_ok=True)
TEX, PAD = 512, 3
FOOD_SIZE = 1.1
SIZES = {"sardines": 1.05, "ice_crystal": 1.05}     # the fan has corners: at 1.1 its noses run into the rim
BUBBLE_R = 0.75
SPIKES, SPIKES_MORE = 72, 36     # on both pufferfish; more on the big one
CROWN_TILT = 18.0       # degrees, built in: the bubble's crown leans towards whoever looks at it
CROWN_WORN = 0.93       # the worn crown's scale, for our penguin's head
PUFF_BIG = 1.75         # the puffed-up fish's longest side
PUFF_SMALL_BODY = (.325, .43, .345)     # half sizes before scaling: across, along, up
PUFF_BIG_BODY = (.62, .62, .62)         # main() prints the scale that takes one to the other
BALL_R = 0.55            # race.gd's snowball

ATLAS = np.full((TEX, TEX, 3), 0.5)     # row 0 is the TOP of the picture
RECTS = {                               # x, y (from the top), width, height
    "mackerel": (0, 0, 288, 160), "shrimp": (288, 0, 224, 160),
    "mantle": (0, 160, 160, 144), "squid_head": (160, 160, 112, 144),
    "sardine": (272, 160, 240, 112), "ink": (0, 304, 144, 144),
    "ball": (144, 304, 176, 96),
    "mack_fin": (0, 448, 48, 32), "sard_fin": (48, 448, 48, 32),
    "squid_fin": (96, 448, 48, 32), "squid_arm": (144, 448, 48, 32),
    "shrimp_tail": (192, 448, 48, 32), "shrimp_leg": (240, 448, 48, 32),
    "black": (288, 448, 32, 32),
    "puffer": (320, 304, 192, 112), "crystal": (320, 416, 96, 64),
    "crystal_edge": (416, 416, 32, 32), "puff_fin": (448, 416, 64, 32),
    "spike_top": (416, 448, 48, 32), "spike_belly": (416, 480, 48, 32),
    "drop": (464, 448, 48, 32), "puff_mouth": (464, 480, 48, 32),
    # still free: (144, 400, 176, 48), (0, 480, 320, 32), (320, 480, 96, 32). Do not move the rest.
}


def C(h):
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def step(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    return a + (b - a) * np.asarray(t)[..., None]


def spline(pts, n, ease=1.0):
    """Catmull-Rom through pts: n points evenly along it, or closer together near the start
    with ease over 1."""
    p = [np.array(q, float) for q in pts]
    p = [2 * p[0] - p[1]] + p + [2 * p[-1] - p[-2]]
    out = []
    for i in range(1, len(p) - 2):
        a, b, c, d = p[i - 1:i + 3]
        for t in np.arange(0, 1, 0.05):
            out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t
                             + (3 * b - a - 3 * c + d) * t ** 3))
    out.append(p[-2])
    out = np.array(out)
    run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(out, axis=0), axis=1))])
    want = run[-1] * np.linspace(0, 1, n) ** ease
    return np.stack([np.interp(want, run, out[:, k]) for k in range(out.shape[1])], 1)


# ------------------------------------------------------------------ meshes

class Mesh:
    def __init__(self):
        self.v, self.f, self.uv = [], [], []

    def add(self, verts, faces, uvs, closed=True):
        verts = [np.array(p, float) for p in verts]
        if closed:      # outward = positive volume
            vol = 0.0
            for f in faces:
                for k in range(1, len(f) - 1):
                    vol += np.dot(verts[f[0]], np.cross(verts[f[k]], verts[f[k + 1]]))
            flip = vol < 0
        else:
            a, b, c = (verts[i] for i in faces[0][:3])
            flip = np.cross(b - a, c - a)[2] < 0
        base = len(self.v)
        self.v += verts
        for f, u in zip(faces, uvs):
            if flip:
                f, u = f[::-1], u[::-1]
            self.f.append([base + i for i in f])
            self.uv.append(u)

    def turned(self, fn, other):
        """Adds a copy of another Mesh with its points moved by fn (no mirroring)."""
        base = len(self.v)
        self.v += [fn(p) for p in other.v]
        self.f += [[base + i for i in f] for f in other.f]
        self.uv += other.uv

    def build(self, name, mat, size=None, origin=None, smooth=True):
        v = np.array(self.v)
        lo, hi = v.min(0), v.max(0)
        if origin is None:
            v = v - (lo + hi) / 2
        if size:
            v = v * (size / (hi - lo).max())
        me = bpy.data.meshes.new(name)
        me.from_pydata(v.tolist(), [], self.f)
        layer = me.uv_layers.new(name="UVMap")
        flat = [c for f in self.uv for uv in f for c in uv]
        layer.data.foreach_set("uv", flat)
        me.polygons.foreach_set("use_smooth", [smooth] * len(me.polygons))
        me.materials.append(mat)
        me.validate()
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def rect_uv(rect, u, v):
    x, y, w, h = RECTS[rect]
    return ((x + PAD + u * (w - 2 * PAD)) / TEX, 1 - (y + PAD + v * (h - 2 * PAD)) / TEX)


def paint(rect, grid, us, painter):
    """Colours a rectangle: grid[ring][around] are the surface points at us[ring], evenly
    spaced around."""
    x, y, w, h = RECTS[rect]
    u = np.clip((np.arange(w) + .5 - PAD) / (w - 2 * PAD), 0, 1)
    v = np.clip((np.arange(h) + .5 - PAD) / (h - 2 * PAD), 0, 1)
    fi = np.interp(u, us, np.arange(len(us)))
    i = np.minimum(fi.astype(int), len(us) - 2)
    a = (fi - i)[None, :, None]
    m = grid.shape[1] - 1
    fj = v * m
    j = np.minimum(fj.astype(int), m - 1)
    b = (fj - j)[:, None, None]
    g = lambda di, dj: grid[i + di][:, j + dj].transpose(1, 0, 2)
    P = (g(0, 0) * (1 - a) + g(1, 0) * a) * (1 - b) + (g(0, 1) * (1 - a) + g(1, 1) * a) * b
    U, V = np.meshgrid(u, v)
    ATLAS[y:y + h, x:x + w] = np.clip(painter(P, U, V), 0, 1)


def tube(m, rings, tip0, tip1, rect, painter=None, fold=True):
    """A closed skin over rings of points (point 0 on top), with a point at each end. With
    fold, both sides share the picture: v 0 at the top, 1 underneath."""
    rings = np.array(rings, float)
    n, k = rings.shape[:2]
    mid = np.concatenate([[tip0], rings.mean(1), [tip1]])
    run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(mid, axis=0), axis=1))])
    us = run / run[-1]
    vv = (lambda j: (j if j <= k / 2 else k - j) / (k / 2)) if fold else (lambda j: j / k)
    verts = list(rings.reshape(-1, 3)) + [tip0, tip1]
    faces, uvs = [], []
    R = lambda u, v: rect_uv(rect, u, v)
    for j in range(k):
        j2 = (j + 1) % k
        faces.append([n * k, j2, j])
        uvs.append([R(us[0], vv(j + .5)), R(us[1], vv(j + 1)), R(us[1], vv(j))])
        for i in range(n - 1):
            faces.append([i * k + j, i * k + j2, (i + 1) * k + j2, (i + 1) * k + j])
            uvs.append([R(us[i + 1], vv(j)), R(us[i + 1], vv(j + 1)),
                        R(us[i + 2], vv(j + 1)), R(us[i + 2], vv(j))])
        faces.append([n * k + 1, (n - 1) * k + j, (n - 1) * k + j2])
        uvs.append([R(us[-1], vv(j + .5)), R(us[-2], vv(j)), R(us[-2], vv(j + 1))])
    m.add(verts, faces, uvs)
    if painter:
        cols = list(range(k // 2 + 1)) if fold else [j % k for j in range(k + 1)]
        g = np.concatenate([np.repeat(np.array(tip0, float)[None, None], len(cols), 1),
                            rings[:, cols],
                            np.repeat(np.array(tip1, float)[None, None], len(cols), 1)])
        paint(rect, g, us, painter)


def fin(m, root, stations, thick, normal, rect, painter=None, cap=3):
    """A chubby fin: stations are (front edge, back edge) pairs from the root out, the last
    entry the middle of its round end. root is buried in the body."""
    normal = np.array(normal, float)
    normal /= np.linalg.norm(normal)
    pairs = [(np.array(a, float), np.array(b, float)) for a, b in stations[:-1]]
    tip = np.array(stations[-1], float)
    rows = [np.concatenate([(a + b) / 2, (a - b) / 2]) for a, b in pairs]
    n = len(rows)
    if n > 1:       # one more ring between the pairs, on the curve that ends at the tip
        both = np.array(rows + [np.concatenate([tip, rows[-1][3:] * .5])])
        a, b, c = both[0], both[1], both[2]
        mid = (a * 3 + b * 6 - c) / 8
        rows = [a, mid, b]
    last = rows[-1]
    sizes = [1.0] * len(rows)
    for k in range(1, cap + 1):
        f = math.radians(90 * k / (cap + .55))
        c = last[:3] + (tip - last[:3]) * math.sin(f)
        rows.append(np.concatenate([c, last[3:] * math.cos(f)]))
        sizes.append(math.cos(f) ** .7)
    rings = []
    for i, (row, size) in enumerate(zip(rows, sizes)):
        c, h = row[:3], row[3:]
        t = thick / 2 * size * (1 - .25 * i / len(rows))
        rings.append([c + h * math.cos(a) + normal * t * math.sin(a)
                      for a in np.arange(6) * math.pi / 3])
    tube(m, rings, root, tip, rect, painter)


def limb(m, pts, radii, rect, sides=4, painter=None, blunt=False):
    """A tapering tube along pts; the first and last points are its ends."""
    if blunt:
        a, b = np.array(pts[-2], float), np.array(pts[-1], float)
        pts, radii = pts[:-1] + [a + (b - a) * .8, b], radii + [radii[-1] * .72]
    pts = np.array(pts, float)
    rings = []
    d0 = pts[1] - pts[0]
    side = np.cross(d0, [0.31, 0.2, 0.93])
    side /= np.linalg.norm(side)
    for i in range(1, len(pts) - 1):
        d = pts[i + 1] - pts[i - 1]
        d /= np.linalg.norm(d)
        side = side - d * np.dot(side, d)
        side /= np.linalg.norm(side)
        up = np.cross(d, side)
        rings.append([pts[i] + radii[i - 1] * (math.cos(a) * side + math.sin(a) * up)
                      for a in np.arange(sides) * 2 * math.pi / sides])
    tube(m, rings, pts[0], pts[-1], rect, painter)


def along(col_root, col_tip):
    return lambda P, U, V: mix(col_root, col_tip, step(.1, .95, U))


def dot(P, at, ry, rz):
    """1 inside an oval at (y, z) as seen from the side, soft at its edge."""
    d = np.hypot((P[..., 1] - at[0]) / ry, (P[..., 2] - at[1]) / rz)
    return 1 - step(.88, 1.1, d)


def eye(col, P, at, r, ring=None):
    if ring is not None:
        col = mix(col, ring, dot(P, at, r * 1.42, r * 1.42))
    col = mix(col, C("17161c"), dot(P, at, r, r * 1.12))
    return mix(col, C("ffffff"), dot(P, (at[0] + r * .28, at[1] + r * .42), r * .27, r * .27))


# ------------------------------------------------------------------ the foods

def fish_rings(prof, sides):
    """prof: (y, middle z, half height, half width) from the nose to the tail."""
    return [[(w * math.sin(a), y, z + h * math.cos(a))
             for a in np.arange(sides) * 2 * math.pi / sides] for y, z, h, w in prof]


def arrows(col, P, V, tips, reach, sweep, warm, dark, low, high):
    """Forward-pointing chevrons painted into a fish's skin: a warm middle with a navy edge.
    tips are the points' places along the fish. Each side has a whole chevron, and the back has
    its own, so they point at the head from the side and from above. Both sides share this
    paint and the model is mirrored, so neither side can point the wrong way."""
    y = P[..., 1]
    up, out = np.cos(math.pi * V), np.sin(math.pi * V)      # 1 to -1 down the side; 0 on the back
    mid = (low + high) / 2
    for tip, size in tips:
        for away, end in ((np.abs(up - mid), (high - low) / 2), (out, .44)):
            q = away / end
            here = step(1.06, .94, q)
            if end == .44:
                here = here * (up > 0)
            else:
                here = here * step(.40, .50, out)           # leaves the back to its own
            # the arms curve back a little and thin out, as markings on a fish do
            back = tip - y - sweep * size * (.72 * q + .36 * np.minimum(q, 1.2) ** 2) * (end / ((high - low) / 2)) ** .5
            thin = size * (1.12 - .72 * np.clip(q, 0, 1) ** 1.6)
            off = np.abs(back - reach * size)
            col = mix(col, C("0a2748"), here * step((warm / 2 + dark) * thin + .004, (warm / 2 + dark) * thin - .004, off))
            inner = step(.98, .84, q) * here
            col = mix(col, C("ffb02a"), inner * step(warm / 2 * thin + .004, warm / 2 * thin - .004, off))
    return col


def mackerel():
    m = Mesh()
    prof = [(.535, -.010, .040, .038), (.49, -.006, .088, .076), (.42, -.002, .134, .110),
            (.32, .002, .174, .138), (.20, .004, .196, .152), (.06, .004, .196, .150),
            (-.08, .004, .174, .130), (-.20, .004, .136, .098), (-.30, .004, .090, .064),
            (-.375, .004, .052, .040), (-.43, .004, .042, .030)]
    prof = spline(prof, 20, 1.25)

    def skin(P, U, V):
        y, z = P[..., 1], P[..., 2]
        wob = .012 * np.sin(y * 22)
        col = mix(C("0b6688"), C("1f9db4"), step(.05, .42, V))
        col = mix(col, C("f3f6e6"), step(.60, .72, V + wob))
        # what were its wavy bars: arrows, pointing at its head
        col = arrows(col, P, V, ((.205, 1.0), (.020, 1.0), (-.155, .86)), .0, .140, .066, .022, -.54, .86)
        # gill and mouth
        gill = np.abs(y - (.262 + 2.4 * (z + .01) ** 2))
        col = mix(col, C("0c4a60"), (1 - step(.006, .012, gill)) * step(.10, .085, np.abs(z + .01)))
        mouth = np.abs(z - (-.034 + .10 * (.535 - y)))
        col = mix(col, C("0c4a60"), (1 - step(.004, .009, mouth)) * step(.455, .465, y))
        return eye(col, P, (.405, .035), .027, C("f6f1d4"))

    tube(m, fish_rings(prof, 16), (0, .55, -.010), (0, -.445, .004), "mackerel", skin)
    f = "mack_fin"
    fin(m, (0, .08, .10), [((0, .17, .17), (0, -.04, .155)), ((0, .10, .26), (0, -.045, .22)),
                           (0, -.01, .305)], .06, (1, 0, 0), f, along(C("2c7482"), C("1d5a6c")))
    fin(m, (0, -.22, .06), [((0, -.17, .105), (0, -.275, .07)), (0, -.275, .170)], .045, (1, 0, 0), f)
    fin(m, (0, -.19, -.06), [((0, -.13, -.115), (0, -.25, -.075)), (0, -.265, -.185)], .045, (1, 0, 0), f)
    for s in (1, -1):
        fin(m, (0, -.33, -s * .01), [((0, -.385, s * .050), (0, -.435, -s * .016)),
                                     ((0, -.455, s * .150), (0, -.530, s * .075)),
                                     (0, -.575, s * .225)], .065, (1, 0, 0), f)
        fin(m, (s * .02, .27, -.05), [((s * .135, .20, -.015), (s * .135, .16, -.095)),
                                      ((s * .18, .13, -.04), (s * .175, .08, -.12)),
                                      (s * .195, .045, -.10)],
            .045, (1, s * .45, s * .35), f)
        fin(m, (s * .03, .11, -.10), [((s * .05, .15, -.17), (s * .05, .04, -.175)),
                                      (s * .08, .01, -.26)], .045, (1, 0, s * .4), f)
    return m


def sardine():
    """One sardine, 0.92 long with its tail's end at the origin, its nose at +Y."""
    m = Mesh()
    L = .92
    prof = [(.985, 0, .034, .030), (.93, 0, .064, .052), (.83, 0, .090, .070),
            (.68, 0, .105, .080), (.50, 0, .102, .076), (.35, 0, .080, .058),
            (.23, 0, .050, .036), (.155, 0, .030, .022)]
    prof = [(y * L, z, h, w) for y, z, h, w in spline(prof, 14, 1.2)]

    def skin(P, U, V):
        y, z = P[..., 1], P[..., 2]
        col = mix(C("1f3350"), C("2f4a6c"), step(0, .3, V))
        col = mix(col, C("b4c1ce"), step(.34, .42, V))          # a hard edge to the dark back
        col = mix(col, C("dfe6ea"), np.exp(-((V - .52) / .07) ** 2))
        col = mix(col, C("7d8ea4"), step(.66, .86, V))
        col = mix(col, C("33475f"), step(.88, .97, V))          # and a dark edge underneath
        col = arrows(col, P, V, ((.665, 1.0), (.525, 1.0), (.385, .84)), .0, .088, .052, .015, -.84, .84)
        gill = np.abs(y - (.73 + 3.0 * z ** 2))
        col = mix(col, C("2f4562"), (1 - step(.006, .012, gill)) * step(.075, .06, np.abs(z)))
        mouth = np.abs(z - (-.012 - .2 * (L - y)))
        col = mix(col, C("2f4562"), (1 - step(.003, .008, mouth)) * step(.865, .875, y))
        return eye(col, P, (.815, .012), .021, C("eef2f2"))

    tube(m, fish_rings(prof, 14), (0, L, 0), (0, .125, 0), "sardine", skin)
    f = "sard_fin"
    fin(m, (0, .48, .05), [((0, .53, .085), (0, .42, .075)), (0, .40, .16)], .04, (1, 0, 0), f,
        along(C("3b5270"), C("2a3f5c")))
    fin(m, (0, .36, -.03), [((0, .39, -.07), (0, .30, -.05)), (0, .28, -.115)], .04, (1, 0, 0), f)
    for s in (1, -1):
        fin(m, (0, .19, 0), [((0, .155, s * .044), (0, .085, -s * .004)),
                             (0, .01, s * .098)], .045, (1, 0, 0), f)
    return m


def sardines():
    one, m = sardine(), Mesh()
    for k in (-1, 0, 1):
        a, b = math.radians(20 * k), math.radians(13 * k)   # fanned up and down, and out a little

        def place(p, a=a, b=b, k=k):
            x, y, z = p[0], p[1] + .24, p[2]
            y, z = y * math.cos(a) - z * math.sin(a), y * math.sin(a) + z * math.cos(a)
            x, y = x * math.cos(b) + y * math.sin(b), -x * math.sin(b) + y * math.cos(b)
            return np.array([x + k * .035, y, z])
        m.turned(place, one)
    return m


def round_rings(prof, sides):
    """prof: (z, half width, half depth); point 0 is the back (-Y), so the fold is left/right."""
    return [[(rx * math.sin(a), -ry * math.cos(a), z)
             for a in np.arange(sides) * 2 * math.pi / sides] for z, rx, ry in prof]


def squid():
    m = Mesh()
    mantle = [(.535, .045, .042), (.47, .100, .092), (.36, .162, .150), (.22, .212, .194),
              (.08, .238, .218), (-.03, .238, .218), (-.085, .216, .198)]
    mantle = spline(mantle, 12, 1.15)

    def skin(P, U, V):
        z = P[..., 2]
        col = mix(C("b02f86"), C("e05fae"), step(.0, .65, U))
        rim = np.exp(-((z + .035) / .022) ** 2)
        col = mix(col, C("a52a80"), rim * .75)
        for zz, v, r in ((.30, .30, .017), (.20, .62, .021), (.12, .25, .019), (.36, .72, .014),
                         (.07, .80, .016), (.22, .08, .015), (.05, .48, .014)):
            d = np.hypot(z - zz, (V - v) * math.pi * .17)
            col = mix(col, C("9c2a82"), 1 - step(r * .75, r * 1.1, d))
        return col

    tube(m, round_rings(mantle, 20), (0, 0, .555), (0, 0, -.07), "mantle", skin)
    head = [(-.05, .15, .14), (-.14, .180, .165), (-.22, .170, .155), (-.28, .12, .11)]
    head = spline(head, 5)

    def face(P, U, V):
        z = P[..., 2]
        col = mix(C("c9489a"), C("f08cc4"), step(-.07, -.14, z))
        return eye(col, P, (.022, -.165), .026)
    tube(m, round_rings(head, 14), (0, 0, -.03), (0, 0, -.295), "squid_head", face)
    for s in (1, -1):
        fin(m, (s * .04, 0, .36), [((s * .07, 0, .505), (s * .13, 0, .20)),
                                   ((s * .235, 0, .435), (s * .25, 0, .250)),
                                   (s * .385, 0, .325)], .085, (0, 1, 0), "squid_fin",
            along(C("c74a9c"), C("a83090")), cap=5)
    for i in range(6):
        a = math.radians(60 * i + 30)
        o = np.array([math.sin(a), math.cos(a), 0])
        pts = [o * .07 + [0, 0, -.20], o * .125 + [0, 0, -.275], o * .165 + [0, 0, -.35],
               o * .245 + [0, 0, -.405]]
        limb(m, pts, [.058, .048], "squid_arm", 6,
             along(C("ee83bf"), C("c2479c")) if i == 0 else None, True)
    for s in (1, -1):
        pts = [(s * .05, .0, -.22), (s * .058, .0, -.30), (s * .05, .015, -.41),
               (s * .075, .02, -.485), (s * .10, .02, -.55)]
        limb(m, pts, [.034, .030, .054], "squid_arm", 6, blunt=True)
    return m


def shrimp():
    m = Mesh()
    # (y, z, radius) down the middle of the body, nose to tail
    keys = [(.478, .192, .040), (.42, .222, .078), (.29, .285, .122), (.10, .325, .152),
            (-.08, .305, .160), (-.235, .205, .160), (-.315, .045, .150), (-.300, -.125, .132),
            (-.200, -.265, .108), (-.055, -.335, .078), (.03, -.345, .050)]
    N = 18                      # the bands sit at every other 17th of the way along
    bands = np.array([5, 7, 9, 11, 13, 15]) / (N - 1)
    c = spline(keys, N)         # (where the legs go)
    ring_u = np.linspace(0, 1, 35) ** 1.05
    fine = spline(keys, 35, 1.05)
    rings = []
    for i in range(1, 34):
        y, z, r = fine[i]
        d = fine[i + 1][:2] - fine[i - 1][:2]
        d = d / np.linalg.norm(d)
        out = np.array([0, d[1], -d[0]])        # away from the middle of the curl
        if np.dot(out[1:], np.array([y, z]) - np.array([.02, -.02])) < 0:
            out = -out
        r *= 1.03 - .06 * np.exp(-((ring_u[i] - bands) / .017) ** 2).sum()
        rings.append([np.array([0, y, z]) + r * (math.cos(a) * out + .86 * math.sin(a) * np.array([1, 0, 0]))
                      for a in np.arange(12) * 2 * math.pi / 12])

    def skin(P, U, V):
        col = mix(C("ff9264"), C("ffb48c"), step(.35, .95, V))
        # dark red-orange bands from behind the head to the tail
        band = np.zeros_like(U)
        for b in bands:
            band = np.maximum(band, 1 - step(.011, .020, np.abs(U - b - .012 * np.cos(V * 3))))
        col = mix(col, C("d8402c"), band * (1 - .5 * step(.75, 1, V)))
        col = mix(col, C("ea5a3c"), step(.11, .0, U))
        col = mix(col, C("ea5a3c"), step(.90, 1.0, U))
        return eye(col, P, (.335, .285), .029)

    tube(m, rings, (0, c[0][0] + .012, c[0][1] - .005), (0, c[-1][0], c[-1][1]), "shrimp", skin)
    # tail fan: four blades, open as seen from the side and from above
    for s, e in ((1, 1), (-1, 1), (1, -1), (-1, -1)):
        d = np.array([s * .42, 1, .50 if e > 0 else -.30])
        d /= np.linalg.norm(d)
        n = np.cross(d, [s * -.6, 0, e])
        n /= np.linalg.norm(n)
        w = np.cross(n, d) * .058
        b = np.array([s * .012, .0, -.345 + e * .012])
        fin(m, b - d * .06, [(b - w * .5, b + w * .5), (b + d * .12 - w, b + d * .12 + w), b + d * .225],
            .06, n, "shrimp_tail", along(C("f26a44"), C("c92f26")) if s == e == 1 else None)
    # four pairs of legs along the inside of the curl
    for k, i in enumerate((4.6, 6.0, 7.4, 8.8)):
        y, z, r = (np.interp(i, range(N), c[:, n]) for n in range(3))
        inn = np.array([.06 - y, -.02 - z])
        inn /= np.linalg.norm(inn)
        for s in (1, -1):
            a = np.array([s * r * .40, y + inn[0] * r * .6, z + inn[1] * r * .6])
            e = np.array([s * r * .52, y + inn[0] * (r + .095) + .025, z + inn[1] * (r + .095)])
            limb(m, [a, a * .45 + e * .55, e], [.034], "shrimp_leg", 4,
                 along(C("e4553a"), C("d8402c")) if k == 0 and s == 1 else None)
    for s in (1, -1):       # short feelers
        limb(m, [(s * .03, .40, .235), (s * .05, .445, .290), (s * .075, .450, .345),
                 (s * .10, .420, .400), (s * .12, .365, .440), (s * .135, .29, .465)],
             [.018, .017, .016, .014], "shrimp_leg", 3)
    return m


# ------------------------------------------------------------------ ink, snowball, bubble

def ink():
    m = Mesh()
    n = 56
    th = np.arange(n) * 2 * math.pi / n
    edge = .74 * (1 + .03 * np.sin(2 * th + .6) + .06 * np.sin(3 * th + 2.1) + .05 * np.sin(4 * th + .9)
                  + .05 * np.sin(5 * th + .4))
    edge *= 1.6 / max(np.ptp(edge * np.cos(th)), np.ptp(edge * np.sin(th)))
    verts, faces, uvs = [], [], []
    levels = [(1.0, 0.0), (.955, .018), (.86, .030), (.5, .036)]
    UV = lambda p: rect_uv("ink", p[0] / 1.75 + .5, .5 - p[1] / 1.75)
    for s, z in levels:
        verts += [np.array([s * e * math.cos(a), s * e * math.sin(a), z]) for e, a in zip(edge, th)]
    verts.append(np.array([0, 0, .038]))
    for j in range(n):
        j2 = (j + 1) % n
        for i in range(3):
            faces.append([i * n + j, i * n + j2, (i + 1) * n + j2, (i + 1) * n + j])
        faces.append([3 * n + j, 3 * n + j2, 4 * n])
    v = np.array(verts)
    shift = (v.min(0) + v.max(0)) / 2 * [1, 1, 0]
    verts = [p - shift for p in verts]
    uvs = [[UV(verts[i]) for i in f] for f in faces]
    m.add(verts, faces, uvs, closed=False)

    x, y, w, h = RECTS["ink"]
    X, Y = np.meshgrid(((np.arange(w) + .5 - PAD) / (w - 2 * PAD) - .5) * 1.75,
                       (.5 - (np.arange(h) + .5 - PAD) / (h - 2 * PAD)) * 1.75)
    X, Y = X + shift[0], Y + shift[1]
    A, R = np.arctan2(Y, X), np.hypot(X, Y)
    E = np.interp(A % (2 * math.pi), np.append(th, 2 * math.pi), np.append(edge, edge[0]))
    q = R / E
    col = mix(C("40207e"), C("220c4c"), step(.95, .60, q))
    col = mix(col, C("160a30"), step(.93, 1.0, q))
    # glossy painted streaks: a long one following the edge, a short one after it, one opposite
    for a0, half, r0, t, hue, k in ((2.15, .52, .80, .050, "cdbcf2", .95), (1.36, .11, .80, .045, "cdbcf2", .95),
                                    (5.35, .42, .84, .026, "8c6fd0", .8)):
        da = np.abs((A - a0 + math.pi) % (2 * math.pi) - math.pi)
        end = np.sqrt(np.clip(1 - (da / half) ** 2, 0, 1))
        col = mix(col, C(hue), k * (1 - step(.55, 1.2, np.abs(q - r0) / (t * end + 1e-4))) * (da < half))
    ATLAS[y:y + h, x:x + w] = col
    return m


def snowball():
    m = Mesh()
    # (direction, how wide in degrees, how far out)
    lumps = [((.15, .1, 1), 50, .105), ((1, .25, .35), 50, .110), ((.25, 1, .15), 46, .100),
             ((-.75, .65, .45), 44, .095), ((-.85, -.55, .25), 50, .110), ((.2, -1, .35), 48, .105),
             ((.75, -.6, -.55), 45, .100), ((.55, .6, -.75), 47, .105), ((-.5, .55, -.8), 48, .100),
             ((-.35, -.5, -.95), 48, .105)]
    ls = [(np.array(d) / np.linalg.norm(d), math.radians(w), k * 1.75) for d, w, k in lumps]

    def rad(d):
        total = 0
        for n, w, k in ls:
            q = np.arccos(np.clip(d @ n, -1, 1)) / w
            total = total + np.exp(45 * k * (1 - q * q))
        return 1 + np.log(total) / 45
    rings = []
    for i in range(1, 20):
        a = math.pi * i / 20
        ring = []
        for j in range(20):
            b = 2 * math.pi * j / 20
            d = np.array([math.sin(a) * math.sin(b), math.sin(a) * math.cos(b), math.cos(a)])
            ring.append(d * rad(d))
        rings.append(ring)
    t0, t1 = np.array([0, 0, rad(np.array([0, 0, 1.]))]), np.array([0, 0, -rad(np.array([0, 0, -1.]))])
    r_all = np.linalg.norm(np.array(rings), axis=-1)
    lo, hi = np.percentile(r_all, 3), np.percentile(r_all, 75)
    print("SNOWBALL lumps stand out by", round(float(r_all.max() / r_all.min() - 1), 3))

    def skin(P, U, V):
        d = P / np.linalg.norm(P, axis=-1)[..., None]
        return mix(C("a6cdec"), C("f8fbff"), np.clip((rad(d) - lo) / (hi - lo), 0, 1))
    tube(m, rings, t0, t1, "ball", skin, fold=False)
    return m


def bubble():
    m, bm = Mesh(), bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=4, radius=BUBBLE_R)
    faces = [[v.index for v in f.verts] for f in bm.faces]
    m.add([v.co for v in bm.verts], faces, [[(0, 0)] * 3] * len(faces))
    bm.free()
    return m


# ------------------------------------------------------------------ ice crystal, pufferfish

def ice_paint():
    """The crown's colours: four blues for facets, a pale one for the inside, and frost for the
    band, all lighter at the top; and the dark blue of the edges."""
    x, y, w, h = RECTS["crystal"]
    tones = [("1c62bd", "9adcfb"), ("2575cf", "b4e8ff"), ("154fa3", "7cc8f4"), ("2f86dc", "c6efff"),
             ("86c6ee", "dcf5ff"), ("4b9bdb", "b5e2f8")]
    v = np.clip((np.arange(h) + .5 - PAD) / (h - 2 * PAD), 0, 1)[:, None]
    for k, (low, top) in enumerate(tones):
        ATLAS[y:y + h, x + k * 16:x + k * 16 + 16] = mix(C(top), C(low), np.repeat(v, 16, 1) ** .8)
    x, y, w, h = RECTS["crystal_edge"]
    ATLAS[y:y + h, x:x + w] = C("0c3478")


def ice_piece(m, bm, edges, wide, colour):
    """Cuts a dark strip along edges and adds the piece. colour(face) gives a tone of
    ice_paint() and how high up it each corner is."""
    strips = bmesh.ops.bevel(bm, geom=edges, offset=wide, segments=1, affect="EDGES", profile=.5)["faces"]
    for f in bm.faces:
        f.material_index = 0
    for f in strips:
        f.material_index = 1
    bm.verts.index_update()
    bm.normal_update()
    faces, uvs = [], []
    for f in bm.faces:
        faces.append([q.index for q in f.verts])
        if f.material_index:
            uvs.append([rect_uv("crystal_edge", .5, .5)] * len(f.verts))
        else:
            tone, at = colour(f)
            px = (RECTS["crystal"][0] + tone * 16 + 8) / TEX
            uvs.append([(px, rect_uv("crystal", 0, 1 - min(1, max(0, at(q.co))))[1]) for q in f.verts])
    m.add([q.co.copy() for q in bm.verts], faces, uvs)
    bm.free()


def ice_crown(worn=False):
    """A full, hollow ring of frosty ice with ten uneven crystals growing up out of it, tall in
    front (+Y) and short behind, all leaning out. Every part is closed, so the inside is drawn
    too. The worn one has a thinner band, to fit round a head, and fewer dark edges and shorter
    crystals. Its origin
    is the middle of the band's underside."""
    m = Mesh()
    # the band: ten flat sides, not quite even
    n = 10
    inner = ((.345, .20), (.312, 0)) if worn else ((.302, .20), (.262, 0))
    bm = bmesh.new()
    loops = []
    for k, (r, z) in enumerate(((.352, 0), (.402, .20)) + inner):
        row = []
        for i in range(n):
            a = math.tau * (i + .5) / n
            rough = (.008 if i % 2 else -.006) if k < 2 else 0
            top = .018 * math.sin(i * 2.4) if z else 0
            row.append(bm.verts.new(((r + rough) * math.sin(a), (r + rough) * math.cos(a), z + top)))
        loops.append(row)
    for k in range(4):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((loops[k][i], loops[k][j], loops[(k + 1) % 4][j], loops[(k + 1) % 4][i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    sharp = loops[:2] if worn else loops
    edges = [e for e in bm.edges if any(e.verts[0] in row and e.verts[1] in row for row in sharp)]

    def band(f):
        mid = f.calc_center_median()
        out = f.normal.dot(Vector((mid.x, mid.y, 0)).normalized())
        return (5 if out > .5 else 4), (lambda q: q.z / .22)
    ice_piece(m, bm, edges, .011, band)

    #    round from the front, length, width, lean out, lean along the band
    for deg, length, size, lean, skew in (
            (2, .80, 1.22, .10, .03), (38, .50, .98, .22, .10), (-36, .58, 1.02, .19, -.06),
            (73, .36, .94, .30, .05), (-71, .42, 1.02, .27, -.10), (107, .37, 1.00, .28, -.06),
            (-107, .29, .92, .31, .05), (143, .25, .95, .27, .08), (-141, .31, 1.00, .25, .02),
            (179, .27, .96, .26, -.08)):
        if worn:        # shorter on a head, so it stays in proportion
            length *= .58
        a = math.radians(deg)
        out, along = Vector((math.sin(a), math.cos(a), 0)), Vector((math.cos(a), -math.sin(a), 0))
        up = (Vector((0, 0, 1)) + out * lean + along * skew).normalized()
        foot = out * .345 + Vector((0, 0, .11))
        bm = bmesh.new()
        # a ridge outside, a flat face inside
        shape = ((0, .098), (.118, .022), (.074, -.066), (-.074, -.066), (-.118, .022))
        low, high = [[bm.verts.new(foot + up * (length * h) + (along * x * w + out * y * d) * size) for x, y in shape]
                     for h, w, d in ((0, .74, .50), (.60, 1.0, 1.0))]
        tip = bm.verts.new(foot + up * length + out * .012)
        bm.faces.new(low)
        for i in range(5):
            j = (i + 1) % 5
            bm.faces.new((low[i], low[j], high[j], high[i]))
            bm.faces.new((high[i], high[j], tip))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if worn:
            edges = [e for e in bm.edges if high[0] in e.verts and (low[0] in e.verts or tip in e.verts)]
        else:
            edges = [e for e in bm.edges if not all(q in low for q in e.verts)]

        def facet(f, out=out, along=along, up=up, foot=foot, length=length):
            at = lambda q: (q - foot).dot(up) / length
            if f.normal.dot(out) < -.35:
                return 4, at
            return (0 if f.normal.dot(along) > 0 else 1) + (2 if f.normal.dot(up) > .25 else 0), at
        ice_piece(m, bm, edges, .011, facet)

    if worn:
        m.v = [q * CROWN_WORN for q in m.v]
    else:
        # the game turns an item's -X side to whoever is looking, so that is where the front is
        c, d = math.cos(math.radians(CROWN_TILT)), math.sin(math.radians(CROWN_TILT))
        m.v = [np.array([-q[1] * c - q[2] * d, q[0], -q[1] * d + q[2] * c]) for q in m.v]
    return m


def old_ice_crystal():
    """Not used since 2026-12-01: the cluster the ice crown replaced, kept in case it is wanted.
    It paints over the crown's colours.

    Five chunky crystals. Every facet is flat, with a narrow dark strip cut along its edges."""
    m = Mesh()
    x, y, w, h = RECTS["crystal"]
    tones = [("1c62bd", "6fc3f5"), ("2575cf", "8fd6fb"), ("154fa3", "4ea4e6"), ("2f86dc", "a5e2fd")]
    v = np.clip((np.arange(h) + .5 - PAD) / (h - 2 * PAD), 0, 1)[:, None]
    for k, (low, top) in enumerate(tones):      # four columns, light at the top
        ATLAS[y:y + h, x + k * 24:x + k * 24 + 24] = mix(C(top), C(low), np.repeat(v, 24, 1) ** .8)
    x, y, w, h = RECTS["crystal_edge"]
    ATLAS[y:y + h, x:x + w] = C("0c3478")
    #         foot            leaning to       length radius  turn
    for foot, lean, length, rad, turn in (
            ((0, 0, -.42), (.03, .02, 1), .97, .225, .2),
            ((.17, .03, -.40), (.62, .12, 1), .66, .165, .7),
            ((-.17, -.03, -.40), (-.66, .05, 1), .60, .170, .1),
            ((.03, .15, -.40), (.08, .72, 1), .50, .150, .5),
            ((-.02, -.15, -.40), (-.12, -.70, 1), .56, .155, .9)):
        up = Vector(lean).normalized()
        turned = up.to_track_quat("Z", "Y").to_matrix()
        bm = bmesh.new()
        ring = lambda z, r: [bm.verts.new(Vector(foot) + turned @ Vector(
            (r * math.cos(turn + i * math.tau / 5), r * math.sin(turn + i * math.tau / 5), z * length)))
            for i in range(5)]
        low, high = ring(0, rad * .80), ring(.70, rad)
        tip = bm.verts.new(Vector(foot) + turned @ Vector((rad * .18, rad * .1, length)))
        bm.faces.new(low[::-1])
        for i in range(5):
            j = (i + 1) % 5
            bm.faces.new((low[i], low[j], high[j], high[i]))
            bm.faces.new((high[i], high[j], tip))
        edges = [e for e in bm.edges if not all(q in low for q in e.verts)]
        bmesh.ops.bevel(bm, geom=edges, offset=.016, segments=1, affect="EDGES", profile=.5)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bm.verts.index_update()
        bm.normal_update()
        verts = [q.co.copy() for q in bm.verts]
        faces, uvs = [], []
        for k, f in enumerate(bm.faces):
            faces.append([q.index for q in f.verts])
            if f.calc_area() > .006 and len(f.verts) >= 3 and min(e.calc_length() for e in f.edges) > .03:
                n = turned.transposed() @ f.normal
                col = int((math.atan2(n.y, n.x) - turn) / math.tau * 5 + 10) % 5 % 4
                if n.z > .2:
                    col = (col + 1) % 4
                uv = []
                for q in f.verts:
                    at = (up.dot(q.co - Vector(foot))) / length
                    px = RECTS["crystal"][0] + col * 24 + 12
                    uv.append((px / TEX, rect_uv("crystal", 0, 1 - min(1, max(0, at)))[1]))
                uvs.append(uv)
            else:
                uvs.append([rect_uv("crystal_edge", .5, .5)] * len(f.verts))
        bm.free()
        m.add(verts, faces, uvs)
    return m


def puffer(big):
    """The pufferfish, its body's middle at the origin. Small and big have the same rings the
    same way along, so they share their paint."""
    m = Mesh()
    n, k = 14, 18
    wx, ly, hz = (PUFF_BIG_BODY if big else PUFF_SMALL_BODY)
    rings = []
    for i in range(1, n + 1):
        a = math.pi * i / (n + 1)
        c, r = math.cos(a), math.sin(a)
        if not big and c < 0:       # narrows towards the tail
            r *= 1 + .30 * c
        rings.append([(wx * r * math.sin(b), ly * c, hz * r * math.cos(b))
                      for b in np.arange(k) * math.tau / k])

    def skin(P, U, V):
        col = mix(C("e0a03c"), C("f0bd5c"), step(0, .5, V))
        wave = .025 * np.sin(U * 15)
        col = mix(col, C("fbeecb"), step(.54, .60, V + wave))
        x, yy, z = P[..., 0] / .325, P[..., 1] / .43, P[..., 2] / .345
        for sy, deg, r in ((.42, 14, .13), (.10, 34, .15), (.10, 0, .11), (-.22, 12, .14), (-.20, 58, .12),
                           (-.50, 36, .12), (-.58, 4, .09), (.36, 46, .09), (-.62, 70, .08), (.12, 66, .09)):
            sr = math.sqrt(1 - sy * sy)
            d = np.sqrt((yy - sy) ** 2 + (x - sr * math.sin(math.radians(deg))) ** 2
                        + (z - sr * math.cos(math.radians(deg))) ** 2)
            col = mix(col, C("8f5a2a"), 1 - step(r * .8, r * 1.1, d))
        return eye(col, P, (.262, .075), .026)
    tube(m, rings, (0, ly, 0), (0, -ly, 0), "puffer", None if big else skin)
    # a tiny closed mouth
    f = 1.5 if big else 1.0
    lips = [(0, ly - .012 * f), (.028 * f, ly + .012 * f), (.026 * f, ly + .028 * f), (0, ly + .036 * f)]

    def mouth(P, U, V):
        return mix(C("d8923e"), C("6b4020"), (1 - step(.07, .15, np.abs(V - .52))) * step(.35, .5, U))
    tube(m, [[(1.35 * r * math.sin(b), q, -.02 * f + .8 * r * math.cos(b)) for b in np.arange(8) * math.tau / 8]
             for r, q in lips[1:3]], (0, lips[0][1], -.02 * f), (0, lips[3][1], -.02 * f), "puff_mouth",
         None if big else mouth)
    g = "puff_fin"
    t = -ly
    fin(m, (0, t + .10 * f, 0), [((0, t + .03 * f, .055 * f), (0, t + .03 * f, -.055 * f)),
                                 ((0, t - .10 * f, .125 * f), (0, t - .10 * f, -.125 * f)),
                                 (0, t - .17 * f, 0)], .07 * f, (1, 0, 0), g,
        None if big else along(C("d08a36"), C("b4702a")))
    fin(m, (0, -.50 * ly, .60 * hz), [((0, -.30 * ly, .86 * hz), (0, -.66 * ly, .60 * hz)),
                                      ((0, -.48 * ly, 1.06 * hz), (0, -.78 * ly, .84 * hz)),
                                      (0, -.74 * ly, 1.08 * hz)], .06 * f, (1, 0, 0), g)
    fin(m, (0, -.50 * ly, -.60 * hz), [((0, -.36 * ly, -.82 * hz), (0, -.66 * ly, -.58 * hz)),
                                       ((0, -.52 * ly, -.98 * hz), (0, -.78 * ly, -.80 * hz)),
                                       (0, -.74 * ly, -1.0 * hz)], .06 * f, (1, 0, 0), g)
    for e in (1, -1):
        fin(m, (e * .45 * wx, .12 * ly, -.06 * hz),
            [((e * .95 * wx, .02 * ly, .10 * hz), (e * .95 * wx, .02 * ly, -.24 * hz)),
             ((e * (wx + .05 * f), -.16 * ly, .20 * hz), (e * (wx + .05 * f), -.16 * ly, -.36 * hz)),
             (e * (wx + .08 * f), -.36 * ly, -.08 * hz)],
            .055 * f, (1, e * .45, 0), g)
    for d, extra in puff_spikes(big):
        # its foot on the skin, standing straight up from it
        taper = 1.0 if big or d[1] >= 0 else 1 + .30 * d[1]
        foot = np.array([d[0] * wx * taper, d[1] * ly, d[2] * hz * taper])
        way = np.array([d[0] / wx, d[1] / ly, d[2] / hz])
        if not big and d[1] < 0:        # the skin narrows here, so it faces further back
            way[1] -= .30 * (1 - d[1] ** 2) / ly
        way /= np.linalg.norm(way)
        long, wide = (.250, .060) if big else (.118, .037)
        if extra:
            long, wide = long * .72, wide * .80
        spike(m, way, 0, long, wide, "spike_top" if d[2] > -.12 else "spike_belly", 1, 8 if big and not extra else 6, foot)
    return m


def puff_spikes(big):
    """Where the spikes stand, as directions on a unit ball: [(direction, only on the big one)].
    Both fish have the same ones, left and right alike, so they can swap. None are near the
    eyes, the mouth or the fins."""
    def free(x, y, z):
        if np.dot((x, y, z), (.762, .610, .217)) > math.cos(math.radians(22)):      # eyes
            return False
        if y > math.cos(math.radians(31)) or y < -.86:                              # mouth, tail
            return False
        if x > .60 and -.60 < y < .20 and -.50 < z < .36:                           # side fins
            return False
        return not (x < .26 and y < -.22)                                           # top and bottom fins
    golden = math.pi * (3 - math.sqrt(5))
    spots = []
    for i in range(1600):
        y = 1 - 2 * (i + .5) / 1600
        r, a = math.sqrt(1 - y * y), i * golden
        spots.append((r * math.cos(a), y, r * math.sin(a)))
    spots = [q for q in spots if q[0] > .13] + [(0, math.cos(a), math.sin(a)) for a in np.arange(0, math.tau, .05)]
    spots = np.array([q for q in spots if free(*q)])
    # each one goes where it is farthest from all the others, so they spread out evenly
    nearest = np.full(len(spots), -1.0)
    out, first = [], int(np.argmax(spots[:, 2]))
    while len(out) < (SPIKES + SPIKES_MORE if big else SPIKES):
        i = int(np.argmin(nearest)) if out else first
        more = len(out) >= SPIKES       # the same for both of a pair
        for side in ((1, -1) if spots[i][0] > 0 else (1,)):
            q = spots[i] * [side, 1, 1]
            out.append((q, more))
            nearest = np.maximum(nearest, spots @ q)
    return out


def spike(m, way, start, length, wide, rect, rings, sides=6, foot=(0, 0, 0)):
    """A sharp cone along way, from the point start along it (from foot)."""
    way, foot = np.array(way, float), np.array(foot, float)
    side = np.cross(way, [.3, .9, .2])
    side /= np.linalg.norm(side)
    up = np.cross(way, side)
    shape = [(0, 1)] if rings == 1 else [(0, 1), (.38, .60), (.74, .24)]
    tube(m, [[foot + way * (start + a * length) + wide * r * (math.cos(b) * side + math.sin(b) * up)
              for b in np.arange(sides) * math.tau / sides] for a, r in shape],
         foot + way * (start - .25 * length), foot + way * (start + length), rect)


def swatch(rect, colours):
    """A rectangle that runs through colours from its left to its right."""
    x, y, w, h = RECTS[rect]
    u = np.clip((np.arange(w) + .5 - PAD) / (w - 2 * PAD), 0, 1)
    cols = np.array([C(c) for c in colours])
    at = np.linspace(0, 1, len(cols))
    ATLAS[y:y + h, x:x + w] = np.stack([np.interp(u, at, cols[:, i]) for i in range(3)], 1)[None]


def puff_spike():
    """Points to Blender +Z, which is Godot +Y, as a particle turned along its flight needs."""
    m = Mesh()
    spike(m, (0, 0, 1), 0, .22, .062, "spike_top", 3)
    return m


def puff_drop():
    m = Mesh()      # its round end leads, at Blender +Z
    prof = [(.060, .034), (.030, .056), (-.015, .050), (-.065, .028), (-.105, .011)]

    def skin(P, U, V):
        col = mix(C("1f6fc0"), C("58b4ee"), np.exp(-((U - .34) / .20) ** 2))
        col = mix(col, C("124a94"), step(.55, .95, U))
        col = mix(col, C("124a94"), step(.10, 0, U))
        return mix(col, C("e8f7ff"), 1 - step(.6, 1.0, np.hypot((U - .30) / .10, (V - .30) / .16)))
    tube(m, [[(r * math.sin(b), r * math.cos(b), z) for b in np.arange(6) * math.tau / 6] for z, r in prof],
         (0, 0, .078), (0, 0, -.130), "drop", skin)
    return m


def ice_skin():
    """Not used: penguin_ice.png and clothes_ice.png replaced it. A 256 tile: flat blue facets with pale lines between them, and frost in patches."""
    n = 256
    rng = np.random.default_rng(11)
    cells = 5
    seeds = np.array([((i + .5 + rng.uniform(-.38, .38)) / cells, (j + .5 + rng.uniform(-.38, .38)) / cells)
                      for i in range(cells) for j in range(cells)])
    shade = rng.uniform(0, 1, len(seeds))
    tilt = rng.uniform(-1, 1, (len(seeds), 2))
    X, Y = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n)
    dx = (X[..., None] - seeds[:, 0] + .5) % 1 - .5
    dy = (Y[..., None] - seeds[:, 1] + .5) % 1 - .5
    d = np.hypot(dx, dy)
    order = np.argsort(d, axis=-1)
    take = lambda a, k: np.take_along_axis(a, order[..., k:k + 1], -1)[..., 0]
    first = order[..., 0]
    gap = take(d, 1) - take(d, 0)
    lean = tilt[first][..., 0] * take(dx, 0) + tilt[first][..., 1] * take(dy, 0)
    col = mix(C("14509f"), C("2f86d6"), np.clip(shade[first] + lean * 3.0, 0, 1))
    T = math.tau
    frost = (np.sin(T * (X + 2 * Y) + 1) + np.sin(T * (2 * X - Y) + 2.2 + np.sin(T * Y))
             + .6 * np.sin(T * (3 * X + 2 * Y) + .5 + np.sin(T * (X - Y)))) / 2.6
    col = mix(col, C("8cc6ee"), .80 * step(.10, .95, frost))
    return mix(col, C("c9ebff"), .60 * (1 - step(.002, .015, gap)))


def image(name, px):
    h, w = px.shape[:2]
    if px.shape[2] == 3:
        px = np.dstack([px, np.ones((h, w))])
    im = bpy.data.images.new(name, w, h, alpha=True)
    im.alpha_mode = "STRAIGHT"
    im.pixels.foreach_set(px[::-1].astype(np.float32).ravel())
    im.update()
    im.pack()
    return im


def material(name, im, rough):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.use_backface_culling = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = 0
    if im is None:      # only a stand-in: the game draws the bubble with bubble.gdshader
        bsdf.inputs["Base Color"].default_value = (.6, .8, 1, 1)
        bsdf.inputs["Alpha"].default_value = .25
        mat.surface_render_method = "BLENDED"
        return mat
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = im
    tex.location = (-320, 200)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


# ------------------------------------------------------------------ icons

def light(scene):
    """Soft, even light, Standard view."""
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.view_settings.view_transform = "Standard"
    scene.eevee.taa_render_samples = 32
    w = bpy.data.worlds.new("soft")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = .75
    scene.world = w


def camera(scene, ob, yaw, pitch, roll=0.0, fill=1.0):
    """A flat (orthographic) camera that frames ob, with a sun over its left shoulder.
    yaw 0 looks at the item's front (+Y side), 90 at its right."""
    from mathutils import Matrix
    back = Vector((math.sin(yaw) * math.cos(pitch), math.cos(yaw) * math.cos(pitch), math.sin(pitch)))
    rot = back.to_track_quat("Z", "Y").to_matrix() @ Matrix.Rotation(roll, 3, "Z")
    pts = [rot.transposed() @ (ob.matrix_world @ v.co) for v in ob.data.vertices]
    lo = [min(p[i] for p in pts) for i in range(3)]
    hi = [max(p[i] for p in pts) for i in range(3)]
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = max(hi[0] - lo[0], hi[1] - lo[1]) / fill
    mid = rot @ Vector(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, hi[2] + 3))
    cam.matrix_world = Matrix.Translation(mid) @ rot.to_4x4()
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.data.angle = 1.5, .6
    sun.matrix_world = (rot @ Vector((-.45, .75, .8)).to_track_quat("Z", "Y").to_matrix()).to_4x4()
    for o in (cam, sun):
        scene.collection.objects.link(o)
    scene.camera = cam
    return cam, sun


def shoot(scene, path, size):
    scene.render.resolution_x = scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(path, check_existing=False)
    im.alpha_mode = "CHANNEL_PACKED"
    px = np.empty(size * size * 4, np.float32)
    im.pixels.foreach_get(px)
    bpy.data.images.remove(im)
    return px.reshape(size, size, 4)[::-1].astype(float)


def edged(px, width, colour):
    """Puts a thin dark edge round a picture twice the final size, then halves it."""
    a = px[..., 3]
    r = int(math.ceil(width))
    grown = a.copy()
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            k = min(1.0, max(0.0, width + .5 - math.hypot(dx, dy)))
            if k > 0:
                grown = np.maximum(grown, k * np.roll(a, (dy, dx), (0, 1)))
    rgb = px[..., :3] * a[..., None] + colour * (grown * (1 - a))[..., None]   # premultiplied
    out_a = a + grown * (1 - a)
    pre = np.dstack([rgb, out_a])
    pre = (pre[::2, ::2] + pre[1::2, ::2] + pre[::2, 1::2] + pre[1::2, 1::2]) / 4
    al = np.maximum(pre[..., 3:], 1e-5)
    return np.dstack([np.where(pre[..., 3:] > 1e-4, pre[..., :3] / al, colour), pre[..., 3]])


def save_png(px, path):
    h, w = px.shape[:2]
    if px.shape[2] == 3:
        px = np.dstack([px, np.ones((h, w))])
    im = bpy.data.images.new("out", w, h, alpha=True)
    im.alpha_mode = "CHANNEL_PACKED"
    im.pixels.foreach_set(np.clip(px[::-1], 0, 1).astype(np.float32).ravel())
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)


ICONS = {       # yaw, pitch, roll in degrees
    "mackerel": (-78, 12, 28), "sardines": (-84, 6, 0), "squid": (28, 8, 22), "shrimp": (-76, 8, 0),
    "snowball": (30, 15, 0), "ice_crystal": (-80, 8, 0), "pufferfish": (-66, 10, 0)}


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    bpy.context.preferences.filepaths.save_version = 0      # no .blend1
    foods = {"mackerel": mackerel(), "sardines": sardines(), "squid": squid(), "shrimp": shrimp()}
    extra = {"ink": ink(), "snowball": snowball()}
    bub = bubble()
    ice_paint()
    crystal, small, large = ice_crown(), puffer(False), puffer(True)
    worn = ice_crown(True)
    swatch("spike_top", ("fff0cc", "fff0cc", "ffe9b8", "ee9a3e", "c8500f"))
    swatch("spike_belly", ("ffe6b4", "ffe6b4", "fbd590", "e88a30", "c8500f"))
    pieces = {"puff_spike": puff_spike(), "puff_drop": puff_drop()}
    x, y, w, h = RECTS["black"]
    ATLAS[y:y + h, x:x + w] = C("17161c")
    items = material("items", image("items", ATLAS), .42)
    bmat = material("bubble", None, .1)
    obs = [m.build(n, items, size=SIZES.get(n, FOOD_SIZE)) for n, m in foods.items()]
    obs.append(extra["ink"].build("ink", items, origin=0))
    obs.append(extra["snowball"].build("snowball", items, size=BALL_R * 2))
    ball = bub.build("bubble", bmat, origin=0)
    ball.data.uv_layers.remove(ball.data.uv_layers[0])      # its shader needs none
    obs.append(ball)
    obs.append(crystal.build("ice_crystal", items, size=SIZES["ice_crystal"], smooth=False))
    obs.append(small.build("pufferfish", items, size=FOOD_SIZE))
    # put the big fish's body where the small one's is once it has grown
    sv, bv = np.array(small.v), np.array(large.v)
    f_small, f_big = FOOD_SIZE / np.ptp(sv, 0).max(), PUFF_BIG / np.ptp(bv, 0).max()
    grow = np.round(np.array(PUFF_BIG_BODY) * f_big / (np.array(PUFF_SMALL_BODY) * f_small), 2)
    print("PUFF grow pufferfish to Godot Vector3(%.2f, %.2f, %.2f), then show pufferfish_big at 1"
          % (grow[0], grow[2], grow[1]))
    body = -(sv.min(0) + sv.max(0)) / 2 * f_small * grow
    large.v = [q * f_big + body for q in large.v]
    obs.append(large.build("pufferfish_big", items, origin=0))
    obs += [q.build(n, items) for n, q in pieces.items()]
    obs.append(worn.build("ice_crown_worn", items, origin=0, smooth=False))
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "items.glb"), export_format="GLB",
                              export_yup=True, export_animations=False, export_image_format="AUTO")
    for i, ob in enumerate(obs):        # spread out in the .blend only
        ob.location.x = (i - 3) * 1.8
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "items.blend"), compress=True)

    light(scene)
    for name, (yaw, pitch, roll) in ICONS.items():
        ob = bpy.data.objects[name]
        ob.location.x = 0
        bpy.context.view_layer.update()
        for o in obs:
            o.hide_render = o is not ob
        rig = camera(scene, ob, *(math.radians(v) for v in (yaw, pitch, roll)), fill=.93)
        path = os.path.join(OUT, "icon_%s.png" % name)
        px = shoot(scene, path, 512)
        save_png(edged(px, 7.0, C("10243c")), path)
        for o in rig:
            bpy.data.objects.remove(o)
    print("BUILT", [(o.name, sum(len(p.vertices) - 2 for p in o.data.polygons)) for o in obs])


if __name__ == "__main__":
    main()
