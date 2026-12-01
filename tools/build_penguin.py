"""Builds the player penguin and its six pieces of clothing (design: art/concepts/04_penguin.jpg,
without the white line round the back of the head).

    blender -b --factory-startup --python tools/build_penguin.py [-- --check]

Saves tools/penguin.blend (the textures are packed in it) and models/penguin/penguin.glb.
--check also poses every clip and prints the gaps between body, flippers and clothes.

Shapes are given in the sheet's own pixels: x to the penguin's right, f forward, y DOWN the
sheet (85 = top of the head, 522 = the ground). P() turns them into metres: 1.64 m tall, the
origin where the game's capsule has its centre (feet at -0.70), facing Blender +Y, which is
Godot -Z. Clothes are laid on the body with skin(theta, y, d): theta degrees round from the
front, d pixels off the skin, and take the body's own weights there, so they bend with it.
"""
import bpy, sys, os, math
import numpy as np
from mathutils import Vector, Quaternion, Matrix
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
# In the game's tools folder it writes tools/penguin.blend and models/penguin/penguin.glb;
# a copy anywhere else writes both beside itself.
IN_GAME = os.path.basename(HERE) == "tools"
GLB_DIR = os.path.join(os.path.dirname(HERE), "models", "penguin") if IN_GAME else HERE
S = 1.64 / 437.0
GROUND = -0.70
SEG = 28
TEX = 512


def P(x, f, y):
    return Vector((x * S, f * S, (522.0 - y) * S + GROUND))


def smooth(a, b, v):
    t = min(1.0, max(0.0, (v - a) / (b - a)))
    return t * t * (3 - 2 * t)


def spline(pts, per=12, closed=False):
    """Catmull-Rom through pts."""
    n, out = len(pts), []
    get = (lambda i: pts[i % n]) if closed else (lambda i: pts[min(max(i, 0), n - 1)])
    for i in range(n if closed else n - 1):
        a, b, c, d = (np.array(get(i + k), float) for k in (-1, 0, 1, 2))
        for k in range(per):
            t = k / per
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t
                              + (3 * b - a - 3 * c + d) * t ** 3))
    if not closed:
        out.append(np.array(pts[-1], float))
    return np.array(out)


# ------------------------------------------------------------------ the body's surface

# (radius, y) from the bottom to the top
PROFILE = spline([(0, 488), (42, 485), (76, 472), (104, 445), (121, 412), (127, 375), (126, 345),
                  (121, 305), (114, 265), (108, 230), (104, 200), (100.5, 170), (92.5, 141),
                  (78.5, 118), (56, 99.5), (29, 88.5), (0, 85)])
ARC = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(PROFILE, axis=0).T))])
ARC /= ARC[-1]
YS = np.minimum.accumulate(PROFILE[:, 1])


def arc_of(y):
    return float(np.interp(-y, -YS, ARC))


def at_arc(a):
    return float(np.interp(a, ARC, PROFILE[:, 0])), float(np.interp(a, ARC, YS))


def skin_arc(theta, a):
    """A point of the bare body in sheet units (x, f, y); the tail is pulled out of it."""
    r, y = at_arc(a)
    t = math.radians(theta)
    x, f = r * math.sin(t), r * math.cos(t)
    off = abs((theta - 180 + 180) % 360 - 180) if theta >= 0 else abs(abs(theta) - 180)
    w = math.exp(-(off / 21.0) ** 2) * math.exp(-((y - 440) / (23.0 if y < 440 else 16.0)) ** 2)
    return np.array([x * (1 - 0.25 * w), f - 54 * w, y + 3 * w])


def skin(theta, y, d=0.0):
    a = min(max(arc_of(y), 0.004), 0.996)
    p = skin_arc(theta, a)
    if d == 0.0:
        return p
    e = 0.004
    up = skin_arc(theta, min(a + e, 1)) - skin_arc(theta, max(a - e, 0))
    side = skin_arc(theta + 1.0, a) - skin_arc(theta - 1.0, a)
    n = np.cross(up, side)
    n /= np.linalg.norm(n)
    r = np.array([p[0], p[1], 0.0])
    if np.dot(n, r) < 0:
        n = -n
    return p + n * d


def bend(y):
    """Body, neck and head weights at height y: one long smooth bend from chest to chin."""
    t = min(1.0, max(0.0, (340.0 - y) / (340.0 - 214.0)))
    return {"body": (1 - t) ** 2, "neck": 2 * t * (1 - t), "head": t * t}


def mix(a, b, k):
    out = {n: w * (1 - k) for n, w in a.items()}
    for n, w in b.items():
        out[n] = out.get(n, 0) + w * k
    return out


# ------------------------------------------------------------------ textures

BODY_CELLS = {"body": (0, 0, 364, 512), "flipper": (364, 0, 148, 160), "foot": (364, 160, 148, 170),
              "beak": (364, 330, 148, 90), "eye": (364, 420, 148, 92)}
CLOTH_CELLS = {"jumper": (0, 0, 256, 200), "sleeve": (256, 0, 128, 128), "scarf": (0, 200, 256, 128),
               "tail": (256, 128, 128, 200), "hat": (0, 328, 256, 128), "bobble": (256, 328, 128, 128),
               "puff": (384, 0, 128, 128), "band": (384, 128, 128, 32), "lens": (384, 160, 128, 130),
               "frame": (384, 290, 128, 30), "strap": (384, 320, 128, 80), "cape": (384, 400, 128, 112),
               "brim": (0, 456, 384, 56)}
CELLS = {**BODY_CELLS, **CLOTH_CELLS}
PAD = 3.0


def uv(cell, u, v):
    x, y, w, h = CELLS[cell]
    return ((x + PAD + u * (w - 2 * PAD)) / TEX, (y + PAD + v * (h - 2 * PAD)) / TEX)


CHARCOAL = np.array([84, 77, 82]) / 255
CREAM = np.array([246, 236, 219]) / 255
CORAL = np.array([240, 115, 88]) / 255
BLACK = np.array([24, 21, 23]) / 255
RED = np.array([196, 40, 48]) / 255
YELLOW = np.array([247, 190, 52]) / 255
ORANGE = np.array([255, 122, 20]) / 255
GREEN = np.array([62, 152, 74]) / 255
PURPLE = np.array([152, 98, 218]) / 255
BLUE = np.array([38, 96, 214]) / 255

# The cream front: (theta, y) down one side, from under the beak, up beside the dark
# forehead, over the eye patch, and down the belly. The other side mirrors it.
PATCH = spline([(0, 207), (8.5, 200), (10, 185), (11, 168), (12.5, 152), (16, 137), (23, 123), (34, 111.5),
                (48, 105.5), (62, 107), (73, 115), (78.5, 129), (78, 150), (75.5, 172), (71, 197),
                (64, 221), (57.5, 243), (55.5, 260), (57.5, 284), (62, 315), (65.5, 352), (66.5, 390),
                (64, 424), (55, 452), (36, 468), (16, 474), (0, 475)], per=8)


def in_patch(theta, y):
    px, py = np.append(PATCH[:, 0], [-5.0, -5.0]), np.append(PATCH[:, 1], [475.0, 207.0])
    inside = np.zeros(theta.shape, bool)
    j = len(px) - 1
    for i in range(len(px)):
        if py[i] != py[j]:
            cross = (py[i] > y) != (py[j] > y)
            inside ^= cross & (theta < (px[j] - px[i]) * (y - py[i]) / (py[j] - py[i]) + px[i])
        j = i
    return inside


def body_colour(theta, y):
    """The body's paint at theta 0..180 and sheet height y (arrays)."""
    theta, k = np.abs(theta), None
    cream = in_patch(theta, y) | (y > 480.5)
    low = np.clip((y - 330) / 150, 0, 1)
    top = np.clip((200 - y) / 115, 0, 1)
    dark = CHARCOAL * (1.0 + 0.10 * top - 0.10 * low)[..., None]
    light = CREAM * (1.0 - 0.07 * low * low)[..., None]
    # a warm shadow under the beak
    chin = np.exp(-((theta / 13) ** 2 + ((y - 228) / 13) ** 2))[..., None]
    light = light * (1 - chin * np.array([0.10, 0.16, 0.20]))
    return np.where(cream[..., None], light, dark)


def soft_noise(shape, size, seed):
    rng = np.random.RandomState(seed)
    h, w = shape
    g = rng.rand(h // size + 3, w // size + 3)
    yy, xx = np.mgrid[0:h, 0:w] / size
    iy, ix = yy.astype(int), xx.astype(int)
    fy, fx = yy - iy, xx - ix
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    return (g[iy, ix] * (1 - fx) + g[iy, ix + 1] * fx) * (1 - fy) + (g[iy + 1, ix] * (1 - fx) + g[iy + 1, ix + 1] * fx) * fy


def knit(u, v, ribs, rows, base):
    """Columns of V stitches."""
    a = np.mod(u * ribs, 1.0)
    side = np.abs(a - 0.5) * 2
    stitch = np.mod(v * rows - side * 0.8, 1.0)
    s = 0.80 + 0.28 * np.sin(np.pi * stitch) ** 0.7
    s = s * (1 - 0.20 * np.clip((side - 0.75) / 0.25, 0, 1)) * (1 - 0.10 * np.clip((0.12 - side) / 0.12, 0, 1))
    return base * s[..., None]


def lens_colour(u, v):
    x, y = (u - 0.5) * 200, 218 - v * 94
    theta = np.degrees(np.arcsin(np.clip(x / 104, -1, 1)))
    c = body_colour(theta, y)
    eye = ((np.abs(x) - 53) / 10.5) ** 2 + ((y - 181) / 16) ** 2 < 1
    c = np.where(eye[..., None], BLACK, c)
    tint = np.array([255, 176, 92]) / 255
    c = c * tint * 0.80 + tint * 0.20
    shine = ((np.abs(x + 0.5 * y - 152) < 5) | (np.abs(x + 0.5 * y - 137) < 2.2)) & (y < 168) & (y > 142)
    return np.where(shine[..., None], c * 0.4 + 0.6, c)


def paint_cell(name, u, v):
    one = np.ones(u.shape)
    if name == "body":
        a = np.clip(v, 0, 1)
        return body_colour(np.clip(u, 0, 1) * 180, np.interp(a, ARC, YS))
    if name == "flipper":   # v from the shoulder to the tip
        return CHARCOAL * (1.0 - 0.10 * v + 0.10 * v * v)[..., None]
    if name == "foot":      # seen from above, toes at v = 1
        web = np.zeros(u.shape)
        for toe in (-0.21, 0.21):
            web += np.exp(-((u - 0.5 - toe * (0.35 + 0.65 * v)) / 0.035) ** 2) * np.clip((v - 0.35) / 0.4, 0, 1)
        return CORAL * (0.97 + 0.05 * v - 0.06 * web)[..., None]
    if name == "beak":      # from the side, tip at u = 1
        line = np.exp(-((v - 0.47 + 0.05 * u) / 0.035) ** 2)
        return CORAL * (1.02 - 0.10 * (v < 0.47 - 0.05 * u) - 0.35 * line)[..., None]
    if name == "eye":
        c = BLACK * one[..., None]
        shine = ((u - 0.60) / 0.13) ** 2 + ((v - 0.72) / 0.10) ** 2 < 1
        return np.where(shine[..., None], np.array([0.93, 0.93, 0.95]), c)
    if name == "jumper":    # v 0 at the hem, the collar over 0.78, ribbed hem under 0.1
        c = knit(u, v, 15, 17, GREEN)
        rib = GREEN * (0.82 + 0.26 * np.abs(np.sin(np.pi * u * 26)))[..., None]
        c = np.where(((v < 0.10) | (v > 0.78))[..., None], rib, c)
        edge = np.exp(-((v - 0.10) / 0.012) ** 2) + np.exp(-((v - 0.78) / 0.02) ** 2)
        return c * (1 - 0.35 * edge)[..., None]
    if name == "sleeve":    # v 0 at the shoulder
        c = knit(u, v, 8, 10, GREEN)
        rib = GREEN * (0.82 + 0.26 * np.abs(np.sin(np.pi * u * 14)))[..., None]
        c = np.where((v > 0.80)[..., None], rib, c)
        return c * (1 - 0.35 * np.exp(-((v - 0.80) / 0.02) ** 2))[..., None]
    if name == "scarf":     # u along it, v round it: V stitches run along
        c = knit(v, u, 8, 22, RED)
        return c
    if name == "tail":
        c = knit(u, v, 4, 14, RED)
        return c * (1 - 0.18 * (v < 0.10))[..., None]
    if name == "hat":
        return knit(u, v, 11, 9, YELLOW) * (0.94 + 0.08 * v)[..., None]
    if name == "brim":
        return knit(u, v, 14, 3, YELLOW * 0.97)
    if name in ("bobble", "puff"):
        n = soft_noise(u.shape, 9, 4) * 0.6 + soft_noise(u.shape, 4, 5) * 0.4
        return (YELLOW if name == "bobble" else PURPLE) * (0.80 + 0.36 * n)[..., None]
    if name == "band":
        return PURPLE * 0.92 * one[..., None]
    if name == "lens":
        return lens_colour(u, v)
    if name == "frame":
        return ORANGE * one[..., None]
    if name == "strap":     # bright, with two pale stripes and darker edges
        c = ORANGE * one[..., None]
        stripe = np.abs(np.abs(v - 0.5) - 0.17) < 0.055
        c = np.where(stripe[..., None], np.array([1.0, 0.86, 0.45]), c)
        return np.where((np.abs(v - 0.5) > 0.42)[..., None], ORANGE * 0.80, c)
    if name == "cape":      # u across, v from the hem (0) to the neck
        fold = np.cos((u - 0.5) * 2 * math.pi * 3.0)
        c = BLUE * (0.97 + 0.11 * fold * (1 - 0.6 * v) + 0.05 * (1 - v))[..., None]
        return c * (1 - 0.15 * (v < 0.05))[..., None]
    raise KeyError(name)


def make_image(name, cells):
    img = np.zeros((TEX, TEX, 3))
    up = 3
    for cell, (x, y, w, h) in cells.items():
        py, px = np.mgrid[0:h * up, 0:w * up]
        u = ((px + 0.5) / up - PAD) / (w - 2 * PAD)
        v = ((py + 0.5) / up - PAD) / (h - 2 * PAD)
        c = np.clip(paint_cell(cell, u, v), 0, 1)
        img[y:y + h, x:x + w] = c.reshape(h, up, w, up, 3).mean(axis=(1, 3))
    out = np.ones((TEX, TEX, 4), np.float32)
    out[..., :3] = img
    im = bpy.data.images.new(name, TEX, TEX, alpha=False)
    im.colorspace_settings.name = "sRGB"
    im.pixels.foreach_set(out.ravel())
    im.update()
    im.pack()
    return im


def make_material(name, image, rough):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = True
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = image
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = 0.0
    return m


# ------------------------------------------------------------------ mesh building

class Build:
    def __init__(self, name):
        self.name, self.v, self.w, self.f, self.uv, self.parts = name, [], [], [], [], {}

    def begin(self):
        self._v, self._f = len(self.v), len(self.f)

    def end(self, part, c=None):
        """Turn the part's faces outward (its volume is positive) and remember its range."""
        fs = range(self._f, len(self.f))
        c = c or sum((self.v[i] for i in range(self._v, len(self.v))), Vector()) / (len(self.v) - self._v)
        vol = 0.0
        for i in fs:
            q = [self.v[k] - c for k in self.f[i]]
            for k in range(1, len(q) - 1):
                vol += q[0].dot(q[k].cross(q[k + 1]))
        if vol < 0:
            for i in fs:
                self.f[i].reverse()
                self.uv[i].reverse()
        self.parts[part] = (self._v, len(self.v), self._f, len(self.f))

    def vert(self, p, w):
        self.v.append(P(*p))
        self.w.append(w)
        return len(self.v) - 1

    def face(self, ids, uvs):
        # drop corners that meet (poles)
        keep = [k for k in range(len(ids)) if ids[k] != ids[k - 1]]
        if len(keep) >= 3:
            self.f.append([ids[k] for k in keep])
            self.uv.append([uvs[k] for k in keep])

    def grid(self, rows, weight, uvf, wrap=True, wrap_rows=False, start=None, finish=None):
        """Skin rows of points. weight(i, j, p) and uvf(i, j) with j running one past the end
        on a wrapped row; start/finish are single points closing the ends."""
        ids = [[self.vert(p, weight(i, j, p)) for j, p in enumerate(r)] for i, r in enumerate(rows)]
        n = len(rows[0])
        at = lambda i, j: ids[i % len(ids)][j % n]
        for i in range(len(rows) if wrap_rows else len(rows) - 1):
            for j in range(n if wrap else n - 1):
                self.face([at(i, j), at(i, j + 1), at(i + 1, j + 1), at(i + 1, j)],
                          [uvf(i, j), uvf(i, j + 1), uvf(i + 1, j + 1), uvf(i + 1, j)])
        last = len(rows) - 1
        for point, i, out in ((start, 0, -1), (finish, last, last + 1)):
            if point is None:
                continue
            c = self.vert(point, weight(i, 0, point))
            for j in range(n if wrap else n - 1):
                tri, tuv = [at(i, j), at(i, j + 1), c], [uvf(i, j), uvf(i, j + 1), uvf(out, j + 0.5)]
                if out < 0:
                    tri.reverse()
                    tuv.reverse()
                self.face(tri, tuv)
        return ids


def by_height(i, j, p):
    return bend(p[2])


def head_only(i, j, p):
    return {"head": 1.0}


def half_u(j, n):
    """u for a ring that starts at the front: both sides share one half of the paint."""
    t = (j % n) / n
    return 2 * t if t <= 0.5 else 2 - 2 * t


def tube(path, across, weight, b, part, cell, n=8, uvrep=1.0, closed=False):
    """A closed tube: path points, across(i) -> (A, B) half-axis vectors."""
    rows = []
    for i, p in enumerate(path):
        A, B = across(i)
        rows.append([np.array(p) + A * math.cos(2 * math.pi * k / n) + B * math.sin(2 * math.pi * k / n)
                     for k in range(n)])
    b.begin()
    m = len(path) - (0 if closed else 1)
    b.grid(rows, weight, lambda i, j: uv(cell, min(max(i / m, 0), 1), half_u(j, n)), wrap_rows=closed,
           start=None if closed else path[0], finish=None if closed else path[-1])
    b.end(part)


FLIPPER = [(92, -14, 248, 17, 25), (105, -15, 262, 20, 35), (120, -16, 284, 19.5, 39.5),
           (135, -17, 312, 17.5, 40), (148, -18, 342, 16, 37), (158, -19, 370, 14, 31),
           (165, -20, 392, 11, 21.5), (168.5, -20, 405, 6.5, 12)]
FLIPPER_TIP = (170, -20, 410)


def flipper_frame(i):
    a = np.array(FLIPPER[max(i - 1, 0)][:3], float)
    c = np.array(FLIPPER[min(i + 1, len(FLIPPER) - 1)][:3], float)
    t = (c - a) / np.linalg.norm(c - a)
    return np.array([t[2], 0.0, -t[0]])     # across its thickness, outward


def flipper_rows(side, idx, grow, n):
    rows = []
    for i in idx:
        x, f, y, th, ch = FLIPPER[i]
        out = flipper_frame(i)
        row = []
        for k in range(n):
            a = 2 * math.pi * k / n
            p = np.array([x, f, y], float) + out * (math.cos(a) * (th + grow)) + np.array([0, math.sin(a) * (ch + grow), 0])
            row.append(p * np.array([side, 1, 1]))
        rows.append(row)
    return rows


def flipper_weight(side, idx):
    bone = "flipper_r" if side > 0 else "flipper_l"
    k = [0.0, 0.30, 0.75, 1.0, 1.0, 1.0, 1.0, 1.0]
    return lambda i, j, p: mix(bend(p[2]), {bone: 1.0}, k[idx[i]])


def build_body():
    b = Build("penguin")
    # body
    arcs = [arc_of(y) for y in (485.5, 479, 470, 458, 447, 438, 428, 414, 398, 381, 363, 345, 327, 310, 294, 278,
                                262, 247, 233, 218, 202, 183, 164, 145, 127, 110, 96, 88)]
    rows = [[skin_arc(360.0 * j / SEG if j <= SEG / 2 else 360.0 * j / SEG - 360, a) for j in range(SEG)] for a in arcs]
    full = [0.0] + arcs + [1.0]
    b.begin()
    b.grid(rows, by_height, lambda i, j: uv("body", half_u(j, SEG), full[i + 1]),
           start=np.array([0, 0, 488.0]), finish=np.array([0, 0, 85.0]))
    b.end("torso")
    for side, tag in ((1, "r"), (-1, "l")):
        idx = list(range(len(FLIPPER)))
        n = 10
        b.begin()
        b.grid(flipper_rows(side, idx, 0, n), flipper_weight(side, idx),
               lambda i, j: uv("flipper", half_u(j, n), min(max(i, 0) / len(idx), 1)),
               finish=np.array([FLIPPER_TIP[0] * side, FLIPPER_TIP[1], FLIPPER_TIP[2]], float))
        b.end("flipper_" + tag)
    # feet: one outline, stacked in rings from the sole up to the ankle inside the body
    half = [(0, 80), (10, 76), (16, 65), (24, 73), (34, 72), (42, 60), (42, 36), (36, 8), (29, -16), (19, -33)]
    outline = half + [(0, -38)] + [(-x, v) for x, v in half[:0:-1]]
    for side, tag in ((1, "r"), (-1, "l")):
        yaw = math.radians(20) * side
        bone = "foot_" + tag

        def put(u, v, h):
            return np.array([side * 60 + u * math.cos(yaw) + v * math.sin(yaw),
                             4 - u * math.sin(yaw) + v * math.cos(yaw), 522 - h])
        flat, rows = [], []
        for scale, rise in ((0.90, 0.0), (1.0, 0.32), (0.93, 0.74), (0.70, 1.0), (0.40, 1.22)):
            row, fr = [], []
            for u, v in outline:
                uu, vv = u * scale, -12 + (v + 12) * scale
                tall = 40 - 24 * smooth(-12, 62, vv)
                row.append(put(uu, vv, rise * tall))
                fr.append((0.5 + uu / 92, (vv + 42) / 124))
            rows.append(row)
            flat.append(fr)

        def fuv(i, j):
            if i < 0 or i >= len(flat):
                return uv("foot", 0.5, 0.25)
            return uv("foot", *flat[i][int(j) % len(outline)])
        b.begin()
        b.grid(rows, lambda i, j, p: {bone: 1.0}, fuv, start=put(0, -8, 0), finish=put(0, -12, 54))
        b.end("foot_" + tag)
    # beak
    n = 12
    rings = [(92, 27.5, 18.5, 19), (106, 26.5, 18, 17.5), (120, 21.5, 14.5, 13.5), (133, 14.5, 9.5, 8.5), (143, 7, 5, 4.5)]
    rows = []
    for k, (f, w, up, dn) in enumerate(rings):
        rows.append([np.array([w * math.cos(a), f, 201 + k * 0.6 - (up if math.sin(a) > 0 else dn) * math.sin(a)])
                     for a in (2 * math.pi * j / n for j in range(n))])

    def buv(i, j):
        if i >= len(rows):
            return uv("beak", 1.0, 0.43)
        return uv("beak", i / len(rows), 0.5 + 0.48 * math.sin(2 * math.pi * j / n) * rings[i][2] / 19)
    b.begin()
    b.grid(rows, head_only, buv, finish=np.array([0, 148.5, 204.5]))
    b.end("beak")
    # eyes: low domes lying on the face
    n = 12
    for side, tag in ((1, "r"), (-1, "l")):
        rows, tv = [], []
        for scale, d in ((1.0, -1.5), (1.0, 1.0), (0.72, 3.4)):
            rows.append([skin(side * 31.2 + math.degrees(10.8 * scale * math.cos(a) / 103),
                              181 - 15.8 * scale * math.sin(a), d) for a in (2 * math.pi * j / n for j in range(n))])
            tv.append(scale)

        def euv(i, j):
            if i >= len(tv):
                return uv("eye", 0.5, 0.5)
            a = 2 * math.pi * j / n
            return uv("eye", 0.5 + 0.48 * tv[i] * math.cos(a), 0.5 + 0.48 * tv[i] * math.sin(a))
        b.begin()
        b.grid(rows, head_only, euv, finish=skin(side * 31.2, 181, 4.6))
        b.end("eye_" + tag)
    return b


def ring_theta(j, n):
    t = 360.0 * (j % n) / n
    return t if t <= 180 else t - 360


def build_scarf():
    b = Build("scarf")
    n = 22
    # across: (height up from the middle, off the skin): two soft rolls, one over the other
    prof = [(0, -3), (24, -3), (30, 8), (27, 19), (15, 24), (2, 18), (-12, 25), (-26, 20), (-31, 8), (-24, -3)]
    rows = []
    for j in range(n):
        th = ring_theta(j, n)
        mid = 236 + 14 * math.cos(math.radians(th))
        k = 0.92
        rows.append([skin(th, mid - h * k, d) for h, d in prof])
    b.begin()
    b.grid(rows, by_height, lambda i, j: uv("scarf", 2 * i / n if i <= n / 2 else 2 - 2 * i / n, half_u(j, len(prof))),
           wrap_rows=True)
    b.end("wrap")
    for name, c, w, top, bot, d, thick in (("end_under", -14, 24, 262, 334, 5, 7), ("end_over", -28, 26, 258, 356, 13, 8)):
        rows = []
        for i in range(6):
            t = i / 5
            y = top + (bot - top) * t
            dd = d * (1 - 0.55 * t) + 2
            ww = w * (0.85 + 0.15 * t)
            r = []
            for s, o in ((-1, 0), (-1, 1), (0, 1.25), (1, 1), (1, 0), (0, 0)):
                r.append(skin(c + math.degrees(s * ww / 122), y, dd + o * thick))
            rows.append(r)
        mid = lambda r: sum(r) / len(r)
        b.begin()
        us = [0.0, 0.08, 0.5, 0.92, 1.0, 0.5, 0.0]
        b.grid(rows, by_height, lambda i, j: uv("tail", us[int(j)], 1 - min(max(i, 0), 5) / 5),
               start=mid(rows[0]), finish=mid(rows[-1]))
        b.end(name)
    return b


def lumpy_ball(b, part, cell, centre, radii, n, m, lump, weight, axis=None):
    rng = np.random.RandomState(7)
    rows = []
    for i in range(1, m):
        p = math.pi * i / m
        row = []
        for j in range(n):
            a = 2 * math.pi * (j + 0.5 * (i % 2)) / n
            k = 1 + lump * (rng.rand() - 0.5) * 2
            row.append(np.array(centre) + np.array([math.sin(p) * math.cos(a) * radii[0],
                                                    math.sin(p) * math.sin(a) * radii[1],
                                                    -math.cos(p) * radii[2]]) * k)
        rows.append(row)
    b.begin()
    c = np.array(centre, float)
    b.grid(rows, weight, lambda i, j: uv(cell, half_u(int(j), n), min(max((i + 1) / m, 0), 1)),
           start=c + np.array([0, 0, -radii[2]]), finish=c + np.array([0, 0, radii[2]]))
    b.end(part)


def build_hat():
    b = Build("hat")
    n = 22

    def low(th):    # the lower edge: above the eyes in front, lower behind
        return 155 - 9 * math.cos(math.radians(th))
    # crown (tucked behind the brim)
    rows = []
    for r, y in ((99, 138), (105, 112), (104, 96), (96, 78), (79, 60), (51, 45)):
        rows.append([np.array([r * math.sin(math.radians(ring_theta(j, n))), r * math.cos(math.radians(ring_theta(j, n))), y])
                     for j in range(n)])
    b.begin()
    b.grid(rows, head_only, lambda i, j: uv("hat", half_u(j, n), min(i, 6) / 6), finish=np.array([0, 0, 39.0]))
    b.end("crown")
    # the turned-up brim, a fat rounded band
    prof = [(2, -2), (6, 8), (1, 17), (-18, 21), (-37, 22), (-42, 14), (-38, 5), (-18, 3)]
    rows = []
    for dy, d in prof:
        rows.append([_brim(ring_theta(j, n), low(ring_theta(j, n)), dy, d)
                     for j in range(n)])
    vs = [0.0, 0.1, 0.25, 0.5, 0.8, 1.0, 1.0, 0.5, 0.0]
    b.begin()
    b.grid(rows, head_only, lambda i, j: uv("brim", half_u(j, n), vs[i]), wrap_rows=True)
    b.end("brim")
    lumpy_ball(b, "bobble", "bobble", (0, 0, 12), (30, 30, 29), 12, 8, 0.07, head_only)
    return b


def _brim(th, y0, dy, d):
    """Straight up from the head at y0, so the brim does not follow the dome inward."""
    r = at_arc(arc_of(y0))[0] + d + min(0, dy) * 0.06
    t = math.radians(th)
    return np.array([r * math.sin(t), r * math.cos(t), y0 + dy])


def build_goggles():
    b = Build("goggles")

    # the lens outline in front view, clockwise from the top middle; it arches over the beak
    half = [(0, 138), (34, 136), (66, 137), (84, 143), (91, 158), (91, 180), (86, 200), (72, 211), (48, 213),
            (34, 206), (22, 190), (0, 181)]
    ring = half + [(-x, y) for x, y in half[-2:0:-1]]
    m = len(ring)

    def on_face(x, y, d):
        r = at_arc(arc_of(y))[0] + d
        # a flatter curve than the face, so it stands off at the sides
        th = math.degrees(math.asin(max(-1, min(1, x / 112.0))))
        t = math.radians(th)
        return np.array([r * math.sin(t), r * math.cos(t), y])

    c = [np.array(q, float) for q in ring]
    edge = spline(half, per=8)
    turn = int(np.argmax(edge[:, 0]))
    top, low = edge[:turn + 1], edge[turn:][::-1]
    xs = [91.5 * math.sin(math.pi / 2 * (-1 + 2 * k / 14)) for k in range(15)]
    rows, luv = [], []
    for k in (0.0, 0.33, 0.67, 1.0):
        r, q = [], []
        for x in xs:
            y0 = np.interp(abs(x), np.maximum.accumulate(top[:, 0]), top[:, 1])
            y1 = np.interp(abs(x), np.maximum.accumulate(low[:, 0]), low[:, 1])
            y = y0 + (y1 - y0) * k
            r.append(on_face(x, y, 8 + 4 * math.sin(math.pi * k)))
            q.append((0.5 + x / 200, (218 - y) / 94))
        rows.append(r)
        luv.append(q)
    b.begin()
    b.grid(rows, by_height, lambda i, j: uv("lens", *luv[i][j]), wrap=False)
    b.end("lens", P(0, 0, 174))
    # frame: a fat rounded rim round the outline
    rows = []
    prof = [(-5, 2), (-6, 12), (0, 17), (6, 12), (6, 2)]
    for i in range(m):
        t = c[(i + 1) % m] - c[i - 1]
        nrm = np.array([t[1], -t[0]]) / np.linalg.norm(t)
        rows.append([on_face(*(c[i] + nrm * o), d) for o, d in prof])
    b.begin()
    b.grid(rows, by_height, lambda i, j: uv("frame", 0.5, 0.5), wrap_rows=True)
    b.end("frame")
    # strap: wide, round the back of the head
    n = 16
    prof = [(-22, 1.5), (-22, 8), (0, 10.5), (22, 8), (22, 1.5)]
    rows = []
    for i in range(n + 1):
        th = 60 + 240 * i / n
        th = th if th <= 180 else th - 360
        rows.append([skin(th, 171 + o, d) for o, d in prof])
    b.begin()
    vv = [1.0, 0.97, 0.5, 0.03, 0.0, 0.0]
    b.grid(rows, by_height, lambda i, j: uv("strap", min(max(i / n, 0), 1), vv[int(j)] if int(j) < 5 else 1.0),
           start=sum(rows[0]) / 5, finish=sum(rows[-1]) / 5)
    b.end("strap")
    return b


def build_jumper():
    b = Build("jumper")
    n = 20
    hem = lambda th: 430 - 17 * max(0.0, -math.cos(math.radians(th))) ** 2

    def row(t, d):  # t 0 at the hem, 1 under the collar
        out = []
        for j in range(n):
            th = ring_theta(j, n)
            out.append(skin(th, hem(th) + (258 - hem(th)) * t, d))
        return out
    rows = [row(0.0, -3), row(-0.01, 7), row(0.05, 12), row(0.13, 9)]
    vs = [0.0, 0.02, 0.06, 0.11]
    for k in range(1, 6):
        t = 0.13 + 0.87 * k / 5
        rows.append(row(t, 9))
        vs.append(0.11 + 0.65 * k / 5)
    for y, d, v in ((262, 18, 0.80), (245, 24, 0.86), (226, 20, 0.93), (221, 10, 0.97), (230, -3, 1.0)):
        rows.append([skin(ring_theta(j, n), y + 5 * math.cos(math.radians(ring_theta(j, n))), d) for j in range(n)])
        vs.append(v)
    b.begin()
    b.grid(rows, by_height, lambda i, j: uv("jumper", half_u(j, n), vs[i]))
    b.end("torso")
    for side, tag in ((1, "r"), (-1, "l")):
        idx = [0, 1, 2, 3, 4, 5]
        m = 10
        rows = flipper_rows(side, idx, 6, m)
        last = flipper_rows(side, [5], 9, m)[0]
        drop = np.array([side * 3.0, 0, 9.0])
        rows[5] = last
        rows.append([p + drop for p in flipper_rows(side, [5], 7, m)[0]])
        rows.append([p + drop for p in flipper_rows(side, [5], -2, m)[0]])
        wt = flipper_weight(side, idx + [5, 5])
        b.begin()
        vs2 = [0, 0.16, 0.33, 0.5, 0.66, 0.82, 0.97, 1.0]
        b.grid(rows, wt, lambda i, j: uv("sleeve", half_u(j, m), vs2[i]))
        b.end("sleeve_" + tag)
    return b


def build_earmuffs():
    b = Build("earmuffs")
    n = 14
    path = []
    for i in range(n + 1):
        a = math.radians(-100 + 200 * i / n)
        path.append(np.array([114 * math.sin(a), -4.0, 186 - 112 * math.cos(a)]))

    def across(i):
        a = math.radians(-100 + 200 * i / n)
        return np.array([math.sin(a), 0, -math.cos(a)]) * 5.0, np.array([0, 10.0, 0])
    tube(path, across, head_only, b, "band", "band", n=8)
    for side, tag in ((1, "r"), (-1, "l")):
        lumpy_ball(b, "puff_" + tag, "puff", (side * 126, -4, 178), (33, 44, 49), 14, 9, 0.055, head_only)
    return b


def build_cape():
    b = Build("cape")
    cols, rown = 13, 8
    ys = [236, 252, 275, 305, 342, 382, 422, 458]
    W = [100, 120, 134, 144, 153, 162, 170, 178]        # half width
    D = [118, 125, 131, 135, 138, 142, 158, 182]        # how far back its middle is
    E = [62, 64, 76, 80, 82, 84, 88, 92]                # and its edges

    def pt(i, c, off):
        x = c * W[i]
        f = -(E[i] + (D[i] - E[i]) * (1 - abs(c) ** 2.5))
        fold = 5.0 * (i / (rown - 1)) * math.cos(c * math.pi * 3.0)
        f -= fold
        r = math.hypot(x, f)
        return np.array([x, f, ys[i] + 5 * c * c * i / rown]) * np.array([1 + off / r, 1 + off / r, 1])
    front, back = [], []
    rows = []
    for i in range(rown):
        cs = [math.sin(math.pi / 2 * (-1 + 2 * k / (cols - 1))) for k in range(cols)]
        rows.append([pt(i, c, 3) for c in cs] + [pt(i, c, -2) for c in reversed(cs)])
    b.begin()

    def cuv(i, j):
        j = int(j) % (2 * cols)
        u = j / (cols - 1) if j < cols else (2 * cols - 1 - j) / (cols - 1)
        return uv("cape", u, 1 - i / (rown - 1))
    ids = b.grid(rows, by_height, cuv)
    for i, flip in ((0, False), (rown - 1, True)):      # close the neck edge and the hem
        for k in range(cols - 1):
            q = [k, 2 * cols - 1 - k, 2 * cols - 2 - k, k + 1]
            if flip:
                q.reverse()
            b.face([ids[i][j] for j in q], [cuv(i, j) for j in q])
    b.end("sheet")
    # the neck band, down to the knot in front
    n = 20
    prof = [(9, -2), (8, 9), (0, 13), (-8, 9), (-9, -2)]
    rows = []
    for j in range(n):
        th = ring_theta(j, n)
        mid = 244 + 22 * max(0.0, math.cos(math.radians(th))) ** 2
        rows.append([skin(th, mid - o, d) for o, d in prof])
    b.begin()
    b.grid(rows, by_height, lambda i, j: uv("cape", 0.5, 0.6), wrap_rows=True)
    b.end("band")
    lumpy_ball(b, "knot", "cape", tuple(skin(0, 267, 11)), (12, 9, 12), 8, 5, 0.0, by_height)
    for s, tag in ((1, "r"), (-1, "l")):
        path = [skin(s * a, y, d) for a, y, d in ((1, 268, 9), (5, 280, 8), (10, 293, 7), (14, 305, 6))]
        half = [5, 9, 11, 3]
        tube(path, lambda i: (np.array([half[i], 0, -s * half[i] * 0.45]), np.array([0, 3.5, 0])), by_height, b,
             "tie_" + tag, "cape", n=6)
    return b


# ------------------------------------------------------------------ the scene

BONES = {   # head (x, f, y), tail, parent
    "root": ((0, 0, 522 + GROUND / S), (0, 0, 522 + GROUND / S - 40), None),
    "body": ((0, 0, 400), (0, 0, 330), "root"),
    "neck": ((0, -84, 288), (0, -84, 240), "body"),       # both hinge near the nape, so bending
    "head": ((0, -84, 240), (0, -84, 120), "neck"),       # back opens the throat and not the nape
    "flipper_r": ((104, -15, 262), (166, -20, 400), "neck"),
    "flipper_l": ((-104, -15, 262), (-166, -20, 400), "neck"),
    "foot_r": ((58, -8, 482), (80, 60, 512), "body"),
    "foot_l": ((-58, -8, 482), (-80, 60, 512), "body"),
}


def make_rig():
    arm = bpy.data.armatures.new("penguin_rig")
    rig = bpy.data.objects.new("penguin_rig", arm)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (h, t, parent) in BONES.items():
        e = arm.edit_bones.new(name)
        e.head, e.tail = P(*h), P(*t)
        if parent:
            e.parent = arm.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    return rig


def make_object(b, mat, rig):
    me = bpy.data.meshes.new(b.name)
    me.from_pydata([tuple(v) for v in b.v], [], b.f)
    layer = me.uv_layers.new(name="UVMap")
    k = 0
    for poly in b.uv:
        for c in poly:
            layer.data[k].uv = c
            k += 1
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.materials.append(mat)
    me.update()
    ob = bpy.data.objects.new(b.name, me)
    bpy.context.collection.objects.link(ob)
    for name in BONES:
        ob.vertex_groups.new(name=name)
    for i, w in enumerate(b.w):
        total = sum(w.values())
        for bone, k in w.items():
            if k / total > 0.001:
                ob.vertex_groups[bone].add([i], k / total, "REPLACE")
    ob.parent = rig
    ob.modifiers.new("Armature", "ARMATURE").object = rig
    return ob


def blend_shoulders(ob, b):
    """Near the body the flippers take the body's shading, so the join does not show."""
    me = ob.data
    normals = [Vector(v.vector) for v in me.vertex_normals]
    for part in ("flipper_r", "flipper_l"):
        for i in range(*b.parts[part][:2]):
            p = b.v[i]
            x, f, y = p.x / S, p.y / S, 522 - (p.z - GROUND) / S
            th = math.degrees(math.atan2(x, f))
            gap = math.hypot(x, f) - at_arc(arc_of(y))[0]
            base = skin(th, y, 1.0) - skin(th, y, 0.0)
            bn = Vector((base[0], base[1], -base[2])).normalized()
            k = (1 - smooth(4, 30, gap)) * smooth(0.0, 0.5, normals[i].dot(bn))
            normals[i] = normals[i].lerp(bn, k).normalized()
    me.normals_split_custom_set_from_vertices(normals)


def rx(deg):
    return Quaternion((1, 0, 0), math.radians(deg))


def ry(deg):
    return Quaternion((0, 1, 0), math.radians(deg))


def rz(deg):
    return Quaternion((0, 0, 1), math.radians(deg))


def flippers(spread, sweep=0.0):
    """spread: out from the sides; sweep: tips toward the belly."""
    return {"flipper_r": (rx(sweep) @ ry(-spread), None), "flipper_l": (rx(sweep) @ ry(spread), None)}


def feet(point, shift, out=0.0):
    return {"foot_r": (rz(-out) @ rx(-point), (0, shift * S, 0)), "foot_l": (rz(out) @ rx(-point), (0, shift * S, 0))}


def prone(lean, neck, head, *more):
    pose = {"root": (rx(-lean), None), "neck": (rx(neck), None), "head": (rx(head), None)}
    for m in more:
        pose.update(m)
    return pose


# name -> [(frame, pose)], the last the same as the first so they loop; and where the root goes
CLIPS = {
    "stand": ([(1, {**flippers(4)}), (24, {"neck": (rx(1.5), None), "head": (rx(1.0), None), **flippers(7)}),
               (48, {**flippers(4)})], None),
    "slide": ([(1, prone(86, 37, 37, flippers(12, 4), feet(80, 20, 6))),
               (12, prone(86, 37, 38.5, flippers(15, 4), feet(86, 20, 6))),
               (24, prone(86, 37, 37, flippers(12, 4), feet(80, 20, 6)))], "ground"),
    "tuck": ([(1, prone(88, 33, 33, flippers(3, 3), feet(90, 20, -4))),
              (10, prone(88, 33, 34, flippers(3.5, 3), feet(91, 20, -4))),
              (20, prone(88, 33, 33, flippers(3, 3), feet(90, 20, -4)))], "ground"),
    "flip": ([(1, prone(82, 14, 14, flippers(48, 0), feet(60, 12, 14))),
              (8, prone(82, 14, 15, flippers(53, 0), feet(64, 12, 14))),
              (16, prone(82, 14, 14, flippers(48, 0), feet(60, 12, 14)))], "centre"),
}


def set_pose(rig, pose, root_at=(0, 0, 0)):
    for pb in rig.pose.bones:
        q, loc = pose.get(pb.name, (None, None))
        rest = pb.bone.matrix_local.to_quaternion()
        pb.rotation_quaternion = rest.inverted() @ (q or Quaternion()) @ rest
        loc = Vector(root_at if pb.name == "root" else (loc or (0, 0, 0)))
        pb.location = rest.inverted() @ loc
    bpy.context.view_layer.update()


def posed(ob):
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
    me = ev.to_mesh()
    out = [v.co.copy() for v in me.vertices]
    ev.to_mesh_clear()
    return out


def make_clips(rig, body, torso):
    rig.animation_data_create()
    for name, (keys, place) in CLIPS.items():
        at = Vector((0, 0, 0))
        if place:
            set_pose(rig, keys[0][1])
            pts = posed(body)
            lo = [min(p[k] for p in pts) for k in range(3)]
            hi = [max(p[k] for p in pts) for k in range(3)]
            mid = sum((pts[i] for i in range(*torso[:2])), Vector()) / (torso[1] - torso[0])
            at = Vector((0, -(lo[1] + hi[1]) / 2, GROUND - lo[2])) if place == "ground" else Vector((0, -mid.y, -mid.z))
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        rig.animation_data.action = act
        for frame, pose in keys:
            set_pose(rig, pose, at)
            for pb in rig.pose.bones:
                pb.keyframe_insert("rotation_quaternion", frame=frame, group=pb.name)
                pb.keyframe_insert("location", frame=frame, group=pb.name)
        CLIPS[name] = (keys, at)
    rig.animation_data.action = None
    set_pose(rig, {})


# ------------------------------------------------------------------ walk, run and brake

# Keyed on every frame from frame 0. In walk and run each planted foot stays flat at GROUND
# and goes straight back at a steady speed, 2 * reach / (plant / 24) metres a second: move
# the penguin at that speed at normal playback, and scale both together for others.
GAITS = {
    "walk": dict(frames=16, plant=10, reach=0.125, lift=0.085, toe=14, roll=10, sway=0.055, bob=0.010, drop=0.030,
                 yaw=6, lean=2, look=2, spread=24, back=4, flap=7),
    "run": dict(frames=10, plant=5, reach=0.14, lift=0.12, toe=28, roll=13, sway=0.045, bob=0.018, drop=0.052,
                yaw=10, lean=24, look=17, spread=54, back=21, flap=6),
}
for _g in GAITS.values():
    _g["speed"] = 2 * _g["reach"] / (_g["plant"] / 24.0)


def turn_about(point, q):
    return Matrix.Translation(point) @ q.to_matrix().to_4x4() @ Matrix.Translation(-point)


def put_bone(rig, name, world):
    """Pose a bone so that it has been moved by world from where it rests."""
    pb = rig.pose.bones[name]
    pb.matrix = world @ pb.bone.matrix_local
    bpy.context.view_layer.update()


def gait_pose(rig, b, g, k):
    t = (k % g["frames"]) / g["frames"]
    plant = g["plant"] / g["frames"]
    beat = 2 * math.pi * (t - plant / 2)        # 0 when the right foot is halfway through its step
    r = math.cos(beat)
    swing = math.sin(beat)
    look = g["look"]
    pose = {"neck": (rx(look / 2) @ ry(-g["roll"] * 0.25 * r), None),
            "head": (rx(look / 2) @ ry(-g["roll"] * 0.30 * r), None)}
    for tag, s in (("r", 1), ("l", -1)):
        out = g["spread"] - g["flap"] * r * s
        pose["flipper_" + tag] = (rz(-s * g["back"]) @ rx(8 * swing * s) @ ry(-s * out), None)
    set_pose(rig, pose)
    # the body rocks about the middle of its round underside and shifts over the planted foot
    centre = P(0, 0, 405)
    world = (Matrix.Translation((g["sway"] * r, 0, g["bob"] * abs(r) - g["drop"]))
             @ turn_about(centre, rz(g["yaw"] * swing) @ ry(g["roll"] * r) @ rx(-g["lean"])))
    put_bone(rig, "body", world)
    for tag, s, off in (("r", 1, 0.0), ("l", -1, 0.5)):
        u = (t - off) % 1.0
        ankle = rig.data.bones["foot_" + tag].head_local.copy()
        if u <= plant:
            d, q = Vector((0, g["reach"] * (1 - 2 * u / plant), 0)), Quaternion()
        else:
            w = (u - plant) / (1 - plant)
            e = w * w * (3 - 2 * w)
            up = math.sin(math.pi * w)
            q = rx(-g["toe"] * math.sin(2 * math.pi * w) * (1 if w < 0.5 else 0.6))
            d = Vector((-s * 0.02 * up, g["reach"] * (2 * e - 1), g["lift"] * up))
            # never let a tipped toe or heel under the ground
            a, z, _, _ = b.parts["foot_" + tag]
            low = min((q @ (b.v[i] - ankle) + ankle).z for i in range(a, z))
            d.z += max(0.0, GROUND - low)
        put_bone(rig, "foot_" + tag, Matrix.Translation(d) @ turn_about(ankle, q))


BRAKE = dict(frames=12, lean=77, neck=24, head=43, sweep=53, spread=6, dig=0.02)


def brake_pose(rig, body, b, at, k):
    g = BRAKE
    k %= g["frames"]
    shake = math.sin(4 * math.pi * k / g["frames"])
    side = math.sin(2 * math.pi * k / g["frames"])
    base = prone(g["lean"], g["neck"], g["head"] + 0.8 * shake, feet(14, 36, 10))
    base["root"] = (ry(1.2 * side) @ rx(-g["lean"] + 0.5 * shake), None)
    base["neck"] = (rx(g["neck"]) @ ry(1.0 * side), None)

    def low(part):
        pts = posed(body)
        return min(pts[i].z for i in range(*b.parts[part][:2]))

    set_pose(rig, base, at)
    at = Vector((0, at.y, at.z + GROUND - low("torso")))
    set_pose(rig, base, at)
    # each flipper reaches down until its tip is dug into the ice, each foot until its toes touch it
    for tag, s in (("r", 1), ("l", -1)):
        q = rx(g["sweep"]) @ ry(-s * g["spread"] - 1.5 * side)
        bone = rig.data.bones["flipper_" + tag]
        along = q @ (bone.tail_local - bone.head_local).normalized()
        lo, hi = 0.0, 0.25
        for _ in range(12):
            mid = (lo + hi) / 2
            base["flipper_" + tag] = (q, along * mid)
            set_pose(rig, base, at)
            if low("flipper_" + tag) > GROUND - g["dig"]:
                lo = mid
            else:
                hi = mid
        if k == 0:
            print(f"BRAKE flipper_{tag} reaches {mid:.3f} m further, its tip at {low('flipper_' + tag):.3f}")
        q = base["foot_" + tag][0]
        lo, hi = -0.05, 0.40
        for _ in range(12):
            mid = (lo + hi) / 2
            base["foot_" + tag] = (q, (0, mid, 0.02))
            set_pose(rig, base, at)
            if low("foot_" + tag) > GROUND + 0.001:
                lo = mid
            else:
                hi = mid
        base["foot_" + tag] = (q, (0, lo, 0.02))
        if k == 0:
            print(f"BRAKE foot_{tag} moved {lo:.3f} m toward the belly")
    set_pose(rig, base, at)


def make_moves(rig, body, b):
    """walk, run and brake, after the first four clips, which this leaves alone."""
    slide_at = CLIPS["slide"][1]
    jobs = [(n, g["frames"], (lambda k, g=g: gait_pose(rig, b, g, k))) for n, g in GAITS.items()]
    jobs.append(("brake", BRAKE["frames"], lambda k: brake_pose(rig, body, b, slide_at, k)))
    for name, frames, pose in jobs:
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        last = {}
        for k in range(frames + 1):
            rig.animation_data.action = None
            pose(k)
            rig.animation_data.action = act
            for pb in rig.pose.bones:
                q = pb.rotation_quaternion.copy()
                if pb.name in last and last[pb.name].dot(q) < 0:
                    q.negate()
                    pb.rotation_quaternion = q
                last[pb.name] = q
                pb.keyframe_insert("rotation_quaternion", frame=k, group=pb.name)
                pb.keyframe_insert("location", frame=k, group=pb.name)
        for c in act.fcurves:
            for key in c.keyframe_points:
                key.interpolation = "LINEAR"
        if name in GAITS:
            print(f"SPEED {name}: {frames / 24:.3f} s, {GAITS[name]['speed']:.3f} m/s")
    rig.animation_data.action = None
    set_pose(rig, {})


# ------------------------------------------------------------------ checks

def check(rig, objs, builds):
    body, bb = objs["penguin"], builds["penguin"]

    def tree(pts, b, part):
        _, _, f0, f1 = b.parts[part]
        return BVHTree.FromPolygons(pts, [tuple(b.f[i]) for i in range(f0, f1)])

    OPEN = ("crown", "lens", "torso", "sleeve_r", "sleeve_l")

    def inside(tr, p):
        d, n, o = Vector((0.137, 0.291, 0.947)).normalized(), 0, p.copy()
        while n < 60:
            hit = tr.ray_cast(o, d)
            if hit[0] is None:
                break
            n, o = n + 1, hit[0] + d * 1e-5
        return n % 2 == 1

    def depth(tr, p):   # + outside, - inside, in millimetres
        co, n, _, d = tr.find_nearest(p)
        return (d if (p - co).dot(n) >= 0 else -d) * 1000

    stops = [(c, 0) for c in CLIPS]
    stops += [(c, k) for c, g in (*GAITS.items(), ("brake", BRAKE)) for k in range(0, g["frames"], 2)]
    for clip, k in stops:
        at = (0, 0, 0)
        if clip in CLIPS:
            rig.animation_data.action = None
            at = CLIPS[clip][1] or at
            set_pose(rig, CLIPS[clip][0][0][1], at)
        else:
            rig.animation_data.action = bpy.data.actions[clip]
            bpy.context.scene.frame_set(k)
            bpy.context.view_layer.update()
            clip = f"{clip} frame {k}"
        pts = {k: posed(o) for k, o in objs.items()}
        bp = pts["penguin"]
        torso = tree(bp, bb, "torso")
        zs = [p.z for p in bp]
        ys = [p.y for p in bp]
        print(f"CHECK {clip}: root at {tuple(round(c, 3) for c in (at or (0, 0, 0)))}, z {min(zs):.3f}..{max(zs):.3f}, y {min(ys):.3f}..{max(ys):.3f}")
        lows = {p: min(bp[i].z for i in range(*bb.parts[p][:2])) for p in ("torso", "foot_r", "foot_l", "flipper_r", "flipper_l")}
        print("  lowest: " + ", ".join(f"{p} {v:.4f}" for p, v in lows.items()))
        chest = [i for i in range(*bb.parts["torso"][:2]) if bb.v[i].y > 0.3 and 270 < 522 - (bb.v[i].z - GROUND) / S < 300]
        print(f"  front of the chest: {min(bp[i].z for i in chest) - GROUND:.3f} m over the ground")
        for p in ("foot_r", "foot_l"):
            e = bb.parts[p][1] - 1
            print(f"  {p}: top of the ankle {'inside' if inside(torso, bp[e]) else 'OUTSIDE'} the body by {torso.find_nearest(bp[e])[3] * 1000:.0f} mm")
        # folding: every torso face still points the way its skin does
        v0, v1, f0, f1 = bb.parts["torso"]
        squash = 9.0
        rest = bb.v
        for i in range(f0, f1):
            q = bb.f[i]
            area = lambda P_: sum(((P_[q[k]] - P_[q[0]]).cross(P_[q[k + 1]] - P_[q[0]]) for k in range(1, len(q) - 1)), Vector()).length
            squash = min(squash, area(bp) / max(area(rest), 1e-9))
        folded = 0
        for i in range(f0, f1):
            q = bb.f[i]
            c = sum((bp[k] for k in q), Vector()) / len(q)
            n = (bp[q[1]] - bp[q[0]]).cross(bp[q[2]] - bp[q[0]]).normalized()
            hit = torso.ray_cast(c + n * 0.002, n, 0.06)
            if hit[0] is not None:
                folded += 1
        print(f"  torso: smallest face area against rest {squash:.2f}, faces within 60 mm of another one facing them {folded}")
        for tag in "rl":
            v0, v1 = bb.parts["flipper_" + tag][:2]
            free = range(v0 + 40, v1)
            print(f"  flipper_{tag}: nearest to the body from the fifth ring out {min(depth(torso, bp[i]) for i in free):.1f} mm")
            fl = tree(bp, bb, "flipper_" + tag)
            for name, b in builds.items():
                for part, (a0, a1, _, _) in b.parts.items():
                    if name == "penguin" or part.startswith("sleeve"):
                        continue
                    shell = tree(pts[name], b, part)
                    pairs = fl.overlap(shell)
                    if not pairs:
                        continue
                    deep = max([fl.find_nearest(pts[name][i])[3] * 1000 for i in range(a0, a1) if inside(fl, pts[name][i])], default=0)
                    if part not in OPEN:
                        deep = max([deep] + [shell.find_nearest(bp[i])[3] * 1000 for i in range(v0, v1) if inside(shell, bp[i])])
                    ring = max((bb.f[bb.parts["flipper_" + tag][2] + k][0] - v0) // 10 for k, _ in pairs)
                    print(f"    {name}/{part} crosses flipper_{tag}: {len(pairs)} pairs, out to ring {ring} of 8, {deep:.0f} mm deep")
            if clip != "flip":
                ju, jb = pts["jumper"], builds["jumper"]
                jt = tree(ju, jb, "torso")
                s0, s1 = jb.parts["sleeve_" + tag][:2]
                print(f"    sleeve_{tag} to the jumper's body from its fifth ring out: {min(depth(jt, ju[i]) for i in range(s0 + 40, s1 - 10)):.1f} mm")
                st = tree(ju, jb, "sleeve_" + tag)
                g0 = jb.parts["sleeve_" + tag][2]
                hits = [(jb.f[g0 + x][0] - s0) // 10 for x, _ in st.overlap(jt)]
                print(f"    sleeve_{tag} crosses the jumper's body out to ring {max(hits, default=-1)} of 7")
                print(f"    flipper under its sleeve: {max(depth(st, bp[i]) for i in range(v0 + 10, v0 + 50)):.1f} mm (under 0 = covered)")
        # bare skin showing through clothes: torso points against each shell that covers it
        for name, part in (("jumper", "torso"), ("hat", "crown"), ("goggles", "strap"), ("goggles", "lens"),
                           ("cape", "sheet"), ("scarf", "wrap"), ("scarf", "end_over"), ("scarf", "end_under"),
                           ("earmuffs", "band")):
            b = builds[name]
            a0, a1, g0, g1 = b.parts[part]
            vals = sorted((depth(torso, pts[name][i]) for i in range(a0, a1)))
            # faces whose middle is under the skin although their corners are all outside
            sunk = 0
            for i in range(g0, g1):
                q = b.f[i]
                if all(depth(torso, pts[name][k]) > 1 for k in q):
                    for t in range(1, len(q) - 1):
                        c = (pts[name][q[0]] + pts[name][q[t]] + pts[name][q[t + 1]]) / 3
                        sunk += depth(torso, c) < 0
            print(f"  {name}/{part}: to the skin {vals[0]:.1f}..{vals[-1]:.1f} mm, triangles cut by the skin {sunk}")
        jt = tree(pts["jumper"], builds["jumper"], "torso")
        near, bare = [], 0
        tn = {}
        for i in range(f0, f1):
            q = bb.f[i]
            n = (bp[q[1]] - bp[q[0]]).cross(bp[q[2]] - bp[q[0]])
            for k in q:
                tn[k] = tn.get(k, Vector()) + n
        for i, n in tn.items():
            if 262 < 522 - (bb.v[i].z - GROUND) / S < 400:
                n.normalize()
                hit = jt.ray_cast(bp[i], n, 0.12)
                if hit[0] is None:
                    bare += 1
                else:
                    near.append(hit[3] * 1000)
        print(f"  jumper: {len(near)} skin points covered by {min(near):.1f} mm or more, {bare} bare")
        hd = [(n, p) for n, p in (("hat", "brim"), ("earmuffs", "puff_r"), ("goggles", "frame"))]
        for n, p in hd:
            a0, a1 = builds[n].parts[p][:2]
            back = tree(pts[n], builds[n], p)
            print(f"  {n}/{p}: to the skin {min(depth(torso, pts[n][i]) for i in range(a0, a1)):.1f}..{max(depth(torso, pts[n][i]) for i in range(a0, a1)):.1f} mm")
    check_steps(rig, body, bb)
    rig.animation_data.action = None
    bpy.context.scene.frame_set(1)
    set_pose(rig, {})


def check_steps(rig, body, bb):
    """Every quarter of a frame: feet above the ground, planted feet level and at the stated
    speed, the belly's height in brake, and each loop's end against its start."""
    for clip, g in (*GAITS.items(), ("brake", BRAKE)):
        rig.animation_data.action = bpy.data.actions[clip]
        n = g["frames"]
        lowest, belly, slip, high, root = 9.0, [], 0.0, {"r": 0.0, "l": 0.0}, 0.0
        first = None
        for q in range(n * 4 + 1):
            bpy.context.scene.frame_set(q // 4, subframe=(q % 4) / 4)
            bpy.context.view_layer.update()
            pts = posed(body)
            if q == 0:
                first = pts
            belly.append(min(pts[i].z for i in range(*bb.parts["torso"][:2])))
            root = max(root, abs(rig.pose.bones["root"].matrix.translation.y - rig.data.bones["root"].head_local.y))
            for tag, off in (("r", 0), ("l", n // 2)):
                a, z = bb.parts["foot_" + tag][:2]
                low = min(pts[i].z for i in range(a, z))
                lowest = min(lowest, low)
                high[tag] = max(high[tag], low - GROUND)
                if "plant" in g:
                    u = (q / 4 - off) % n
                    if u <= g["plant"]:
                        want = g["reach"] - g["speed"] * u / 24
                        slip = max(slip, *(((pts[i] - bb.v[i]) - Vector((0, want, 0))).length for i in range(a, z)))
        apart = max((a - b).length for a, b in zip(first, pts))
        print(f"STEPS {clip}: lowest foot point {lowest:.4f}, feet lifted up to {high['r']:.3f} and {high['l']:.3f} m, "
              f"planted foot off its line by at most {slip * 1000:.2f} mm, belly {min(belly):.4f}..{max(belly):.4f}, "
              f"root forward {root:.4f}, loop end from start {apart * 1000:.3f} mm")


def main():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    bpy.context.scene.render.fps = 24
    mats = {"penguin": make_material("penguin", make_image("penguin_albedo", BODY_CELLS), 0.55),
            "clothes": make_material("clothes", make_image("clothes_albedo", CLOTH_CELLS), 0.85)}
    rig = make_rig()
    builds, objs = {}, {}
    for fn in (build_body, build_scarf, build_hat, build_goggles, build_jumper, build_earmuffs, build_cape):
        b = fn()
        builds[b.name] = b
        objs[b.name] = make_object(b, mats["penguin" if b.name == "penguin" else "clothes"], rig)
        print("TRIS", b.name, sum(len(f) - 2 for f in b.f))
    blend_shoulders(objs["penguin"], builds["penguin"])
    make_clips(rig, objs["penguin"], builds["penguin"].parts["torso"])
    make_moves(rig, objs["penguin"], builds["penguin"])
    if "--check" in sys.argv:
        check(rig, objs, builds)
    out = GLB_DIR
    os.makedirs(out, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "penguin.blend"))
    bpy.ops.export_scene.gltf(filepath=os.path.join(out, "penguin.glb"), export_format="GLB",
                              export_animations=True, export_animation_mode="ACTIONS",
                              export_force_sampling=True, export_optimize_animation_size=False,
                              export_def_bones=False, export_yup=True, export_image_format="AUTO")
    print("BUILT")


main()
