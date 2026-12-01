"""Builds the player penguin and its six pieces of clothing (design: art/concepts/04_penguin.jpg,
without the white line round the back of the head).

    blender -b --factory-startup --python tools/build_penguin.py [-- --kind=first] [--check]

Saves tools/penguin.blend (the textures are packed in it) and models/penguin/penguin.glb. The
other kinds (penguin_kinds.py) save penguin_<kind>.blend and penguin_<kind>.glb, which has no
pictures in it: the game puts on make_penguin_kinds.py's body textures and our clothes' one.
--check also poses every clip and prints the gaps between body, flippers and clothes.

Shapes are given in the sheet's own pixels: x to the penguin's right, f forward, y DOWN the
sheet (85 = top of the head, 522 = the ground). P() turns them into metres: 1.64 m tall, the
origin where the game's capsule has its centre (feet at -0.70), facing Blender +Y, which is
Godot -Z. Clothes are laid on the body with skin(theta, y, d): theta degrees round from the
front, d pixels off the skin, and take the body's own weights there, so they bend with it.
"""
import bpy, sys, os, math, json, struct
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


def plain(x, f, y):
    return Vector((x * S, f * S, (522.0 - y) * S + GROUND))


def steady(keys):
    """A smooth curve through (y, value) that never turns back, straight beyond its ends. Gives
    the value and its slope. Its slopes are weighted as Fritsch and Butland do."""
    keys = sorted(keys)
    xs, vs = [float(k[0]) for k in keys], [float(k[1]) for k in keys]
    h = [b - a for a, b in zip(xs, xs[1:])]
    d = [(b - a) / c for a, b, c in zip(vs, vs[1:], h)]
    m = [d[0]]
    for k in range(1, len(d)):
        if d[k - 1] * d[k] <= 0:
            m.append(0.0)
        else:
            w1, w2 = 2 * h[k] + h[k - 1], h[k] + 2 * h[k - 1]
            m.append((w1 + w2) / (w1 / d[k - 1] + w2 / d[k]))
    m.append(d[-1])

    def at(x):
        if x <= xs[0]:
            return vs[0] + (x - xs[0]) * m[0], m[0]
        if x >= xs[-1]:
            return vs[-1] + (x - xs[-1]) * m[-1], m[-1]
        i = int(np.searchsorted(xs, x, side="right")) - 1
        u = (x - xs[i]) / h[i]
        v = ((2 * u ** 3 - 3 * u * u + 1) * vs[i] + (u ** 3 - 2 * u * u + u) * h[i] * m[i]
             + (3 * u * u - 2 * u ** 3) * vs[i + 1] + (u ** 3 - u * u) * h[i] * m[i + 1])
        s = ((6 * u * u - 6 * u) * (vs[i] - vs[i + 1]) / h[i]
             + (3 * u * u - 4 * u + 1) * m[i] + (3 * u * u - 2 * u) * m[i + 1])
        return v, s
    return at


def warp(x, f, y):
    """Where a point of the first penguin's sheet is on this kind's. One map for everything
    (body, clothes, bones, cloth.gd's capsules): it never folds, so what is outside the body
    stays outside it. It only moves heights, and widths and depths at each height."""
    if MAP is None:
        return x, f, y
    heights, wide, deep = MAP
    return x * max(0.3, wide(y)[0]), f * max(0.3, deep(y)[0]), heights(y)[0]


def P(x, f, y):
    return plain(*warp(x, f, y))


def unwarp_height(new):
    lo, hi = -600.0, 900.0
    for _ in range(60):
        mid = (lo + hi) / 2
        if MAP[0](mid)[0] < new:
            lo = mid
        else:
            hi = mid
    return (lo + hi) / 2


def sheet(p):
    """The point of the first penguin's sheet that P() puts at p."""
    x, f, y = p.x / S, p.y / S, 522 - (p.z - GROUND) / S
    if MAP is None:
        return x, f, y
    y = unwarp_height(y)
    return x / max(0.3, MAP[1](y)[0]), f / max(0.3, MAP[2](y)[0]), y


def carried(point, loc):
    """A move in metres that starts at a point of the sheet, as this kind's body makes it: to
    the same place on the body, so the clips' reaches and lifts fit every shape."""
    if MAP is None or loc is None:
        return loc
    x, f, y = point
    return P(x + loc[0] / S, f + loc[1] / S, y - loc[2] / S) - P(x, f, y)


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


# ------------------------------------------------------------------ this kind of penguin

# Its body, where its bones rest and how the clothes that move fit it. For another kind, copy
# this, change the values and point KIND at the copy. Most of the other clothes are laid on the
# body by skin(), so they follow its profile, but their own heights on the sheet, and the hat's,
# goggles' and earmuffs' sizes, are still in their build functions. So are the beak, eyes,
# feet, tail and face paint.
FIRST = {
    "profile": [(0, 488), (42, 485), (76, 472), (104, 445), (121, 412), (127, 375), (126, 345),
                  (121, 305), (114, 265), (108, 230), (104, 200), (100.5, 170), (92.5, 141),
                  (78.5, 118), (56, 99.5), (29, 88.5), (0, 85)],      # (radius, y), from the bottom to the top
    "flipper": [(92, -14, 248, 17, 25), (105, -15, 262, 20, 35), (120, -16, 284, 19.5, 39.5),
           (135, -17, 312, 17.5, 40), (148, -18, 342, 16, 37), (158, -19, 370, 14, 31),
           (165, -20, 392, 11, 21.5), (168.5, -20, 405, 6.5, 12)],        # (x, f, y, half thickness, half width)
    "flipper_tip": (170, -20, 410),
    "nape": [(385, 0.0), (345, 0.18), (310, 0.45), (278, 0.60), (250, 0.66), (225, 0.66), (205, 0.57),
        (185, 0.43), (165, 0.25), (145, 0.0)],
    # (y, how far round (degrees) and up and down it spreads, how far it is pulled out, down, and in)
    "tail": {"y": 440, "wide": 21.0, "above": 23.0, "below": 16.0, "out": 54, "drop": 3, "pinch": 0.25,
             "share": (28.4, 31.0, 21.6)},      # the same, for how much of the skin goes with the tail bone
    # (forward, half width, up, down, y) for each ring, then the tip
    "beak": [(92, 27.5, 18.5, 19, 201), (106, 26.5, 18, 17.5, 201.6), (120, 21.5, 14.5, 13.5, 202.2),
             (133, 14.5, 9.5, 8.5, 201 + 3 * 0.6), (143, 7, 5, 4.5, 203.4)],
    "beak_tip": (0, 148.5, 204.5),
    "beak_point": (1, 1),       # how pointed its top and its underside are from the front: 1 is round
    # where they are (degrees round, y), half width and height, (size, off the skin) of each ring, the top
    "eyes": {"at": (31.2, 181), "size": (10.8, 15.8), "rings": [(1.0, -1.5), (1.0, 1.0), (0.72, 3.4)], "top": 4.6},
    # where they stand, how big, how far they turn out. The outline is (out, forward, how much of a dip
    # between two toes it is) from the heel round the outer side to the middle toe; the inner side
    # mirrors it. The ankle is an oval: its middle (out, forward), half its width and length. Then
    # how thick the toes are, how high the foot has risen at the ankle, and how far up it goes
    # into the body.
    "feet": {"at": (52, 1), "size": 1, "turn": 31,
             "outline": [(0, -36, 0), (13, -32.5, 0), (22, -21.5, 0), (25.5, -2, 0), (31, 30, 0), (37, 48, 0),
                         (39.5, 59.5, 0), (36.5, 68.5, 0), (29, 70.5, 0), (22.5, 66, 0.3), (18.5, 59.5, 1.0), (14.5, 69.5, 0.3),
                         (8.5, 78.5, 0), (0, 81.5, 0)],
             "ankle": (-0.5, -8.5, 22.5, 25.5), "toe": 20, "rise": 46, "top": 68,
             "held": (0.08, 0.5, 1.0)},     # how much the body carries the top three rings
    # the underside: (out, forward) of each leg, how far its soft swelling goes down and how wide it
    # is, and how far the middle between them is raised and how wide that is
    "legs": {"at": (48, -6), "down": 0.8, "wide": 27, "notch": 0.0, "notch_wide": 18},
    # the cream front: (theta, y) down one side, from under the beak, up beside the dark forehead,
    # over the eye patch, and down the belly.
    "face": [(0, 207), (8.5, 200), (10, 185), (11, 168), (12.5, 152), (16, 137), (23, 123), (34, 111.5),
             (48, 105.5), (62, 107), (73, 115), (78.5, 129), (78, 150), (75.5, 172), (71, 197),
             (64, 221), (57.5, 243), (55.5, 260), (57.5, 284), (62, 315), (65.5, 352), (66.5, 390),
             (64, 424), (55, 452), (36, 468), (16, 474), (0, 475)],
    # The cream underneath, as it slides on the sheet: (degrees round, y) along the edge of the dark.
    # One smooth curve: it leaves the belly's side edge the way that edge is going, turns on the
    # flank, goes round outside the foot and up to an arch below the tail. Only ours uses it.
    "under": [(63.6, 424), (63.1, 428), (62.2, 432), (61.4, 436), (61.0, 440), (61.2, 444.5), (62.4, 449.5), (65, 455),
              (69.5, 460.4), (76, 465), (84.5, 468.6), (95, 471), (107, 472), (120, 471.9), (134, 470.8), (149, 469.3),
              (165, 468), (180, 467.6)],
    # the other clothes. Where a pair is (y, more), the second is how much lower it is in front
    # than at the sides (the hat's and the jumper's collar's, and the scarf's)
    "scarf_wrap": {"y": (236, 14), "tall": 0.92, "rolls": [(0, -3), (24, -3), (30, 8), (27, 19), (15, 24), (2, 18),
                                                           (-12, 25), (-26, 20), (-31, 8), (-24, -3)]},
    "hat": {"up": 0, "low": (155, -9), "crown": [(99, 138), (105, 112), (104, 96), (96, 78), (79, 60), (51, 45)], "top": 39.0,
            "brim": [(2, -2), (6, 8), (1, 17), (-18, 21), (-37, 22), (-42, 14), (-38, 5), (-18, 3)],
            "stem": [50, 42, 34, 24], "bobble": (30, 30, 29)},
    "goggles": {"half": [(0, 138), (34, 136), (66, 137), (84, 143), (91, 158), (91, 180), (86, 200), (72, 211), (48, 213),
                         (34, 206), (22, 190), (0, 181)], "up": 0.0, "curve": 112.0, "strap": 171},
    "jumper": {"hem": (430, 17), "top": 258, "off": 9,
               "collar": [(262, 18, 0.80), (245, 24, 0.86), (226, 20, 0.93), (221, 10, 0.97), (230, -3, 1.0)]},
    "earmuffs": {"band": (114, 112, 186), "puff": (126, -4, 163), "puff_size": (33, 44, 46)},
    "cape_band": {"y": (244, 22), "knot": (267, 11)},
    # cloth.gd's capsules, as in cloth_pieces.gd: (bone, a, radius, b, radius, the bone for b)
    "capsules": {
        "body": ("body", (0.0, -0.137, 0.0), 0.469, (0.0, 0.133, 0.0), 0.443, None),
        "chest": ("neck", (0.0, 0.133, 0.0), 0.439, (0.0, 0.377, 0.0), 0.398, None),
        "nape": ("nape", (0.0, 0.276, 0.083), 0.308, (0.0, 0.490, 0.083), 0.293, None),
        "back": ("body", (0.0, 0.00, 0.15), 0.33, (0.0, 0.40, 0.11), 0.30, "nape"),
        "rump": ("body", (0.0, -0.200, 0.360), 0.170, (0.0, -0.460, 0.360), 0.170, None),
        "hips": ("body", (-0.16, -0.260, 0.290), 0.230, (0.16, -0.260, 0.290), 0.230, None),
        "tail": ("tail", (-0.06, -0.350, 0.530), 0.145, (0.06, -0.350, 0.530), 0.145, None),
        "flipper_l": ("flipper_l", (-0.413, 0.238, 0.060), 0.098, (-0.612, -0.186, 0.075), 0.075, None),
        "flipper_r": ("flipper_r", (0.413, 0.238, 0.060), 0.098, (0.612, -0.186, 0.075), 0.075, None),
        "foot_l": ("foot_l", (-0.218, -0.617, 0.030), 0.098, (-0.300, -0.655, -0.188), 0.083, None),
        "foot_r": ("foot_r", (0.218, -0.617, 0.030), 0.098, (0.300, -0.655, -0.188), 0.083, None),
    },
    "bones": {   # head (x, f, y), tail, parent
    "root": ((0, 0, 522 + GROUND / S), (0, 0, 522 + GROUND / S - 40), None),
    "body": ((0, 0, 400), (0, 0, 330), "root"),
    "neck": ((0, -84, 288), (0, -84, 240), "body"),       # both hinge near the nape, so bending
    "head": ((0, -84, 240), (0, -84, 120), "neck"),       # back opens the throat and not the nape
    "flipper_r": ((104, -15, 262), (166, -20, 400), "neck"),
    "flipper_l": ((-104, -15, 262), (-166, -20, 400), "neck"),
    "foot_r": ((58, -8, 482), (80, 60, 512), "body"),
    "foot_l": ((-58, -8, 482), (-80, 60, 512), "body"),
    # at rest except in the belly clips: nape lifts the skin of the upper back, so the back
    # runs straight into the raised head; tail folds the tail back along the body
    "nape": ((0, -100, 225), (0, -100, 190), "neck"),
    "tail": ((0, -88, 432), (0, -140, 440), "body"),
},
    "scarf_ends": {"scarf_a": (-60, 25, 8, 240, [(250, 18), (284, 14), (318, 11), (352, 9)]),
              "scarf_b": (-152, 26, 8, 228, [(246, 30), (294, 26), (342, 22), (390, 20)])},
    "bobble": [(0, 0, 41), (0, 0, 12)],
    "cape_joints": [250, 302, 354, 406, 458],
    # the cape at each of these heights: half its width, how far back its middle is, and its edges
    "cape_at": [236, 252, 275, 305, 342, 382, 422, 462],
    "cape_width": [100, 122, 138, 150, 162, 174, 185, 194],
    "cape_back": [118, 125, 131, 135, 141, 160, 186, 200],
    "cape_edge": [62, 64, 76, 80, 82, 84, 88, 92],
}
KIND_ID = next((a[7:] for a in sys.argv if a.startswith("--kind=")), "first")
KIND, MAP, PAINT = FIRST, None, None
if KIND_ID != "first":
    sys.path.insert(0, HERE)
    import penguin_kinds as PAINT
    # (its map, and everything the sheet gives in its own pixels, come from fit())
    MAP, KIND = PAINT.fit(KIND_ID, FIRST, steady, spline)
FILE = "penguin" if KIND_ID == "first" else "penguin_" + KIND_ID

# ------------------------------------------------------------------ the body's surface

# (radius, y) from the bottom to the top
PROFILE = spline(KIND["profile"])
ARC = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(PROFILE, axis=0).T))])
ARC /= ARC[-1]
YS = np.minimum.accumulate(PROFILE[:, 1])


# How far up the body each height is in its texture. A kind whose base has changed shape keeps the
# numbers it was painted with, so nothing above the base moves.
_UV = spline(KIND.get("profile_paint", KIND["profile"]))
UV_ARC = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(_UV, axis=0).T))])
UV_ARC /= UV_ARC[-1]
UV_YS = np.minimum.accumulate(_UV[:, 1])


def painted(a):
    """The v of the body's texture for a place along its outline."""
    if "profile_paint" not in KIND:
        return a
    return 0.0 if a <= 0 else 1.0 if a >= 1 else float(np.interp(-at_arc(a)[1], -UV_YS, UV_ARC))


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
    k = KIND["tail"]
    w = math.exp(-(off / k["wide"]) ** 2) * math.exp(-((y - k["y"]) / (k["above"] if y < k["y"] else k["below"])) ** 2)
    q = np.array([x * (1 - k["pinch"] * w), f - k["out"] * w, y + k["drop"] * w])
    if y > 452:
        # the legs' soft swellings under the body
        g = KIND["legs"]
        low = smooth(452, 482, y)
        near = math.exp(-((abs(x) - g["at"][0]) ** 2 + (f - g["at"][1]) ** 2) / g["wide"] ** 2)
        q[2] += low * (g["down"] * near - g["notch"] * math.exp(-(x / g["notch_wide"]) ** 2))
    return q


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


def tail_share(theta, y):
    """1 at the tail's tip, fading out over the rump: wider than the tail skin_arc() pulls out,
    so that it folds without a crease."""
    off = abs((theta + 180) % 360 - 180)
    at, (wide, above, below) = KIND["tail"]["y"], KIND["tail"]["share"]
    return math.exp(-((180 - off) / wide) ** 2) * math.exp(-((y - at) / (above if y < at else below)) ** 2)


def tail_only(theta, y):
    """As tail_share, but no wider than the tail itself: the rump beside it stays where it is, so
    it has no dents when the tail is folded back."""
    off = abs((theta + 180) % 360 - 180)
    k = KIND["tail"]
    out = math.exp(-((180 - off) / k["wide"]) ** 2) * math.exp(-((y - k["y"]) / (k["above"] if y < k["y"] else k["below"])) ** 2)
    return smooth(TAIL_FROM, TAIL_TO, out)


TAIL_FROM, TAIL_TO = 0.20, 1.0


def nape_share(theta, y):
    """The upper back and the back of the neck, where the dip behind a raised head would be."""
    off = abs((theta + 180) % 360 - 180)
    if not NAPE[-1][0] < y < NAPE[0][0]:
        return 0.0
    for (low, a), (high, b) in zip(NAPE, NAPE[1:]):
        if y >= high:
            return (a + (b - a) * smooth(0, 1, (low - y) / (low - high))) * smooth(70, 150, off)


# (y, share) down the middle of the back, fitted with BELLY so the back runs straight into the head
NAPE = KIND["nape"]
NAPE_HEAD = 0.8     # how far the nape bone goes with the head


def mix(a, b, k):
    out = {n: w * (1 - k) for n, w in a.items()}
    for n, w in b.items():
        out[n] = out.get(n, 0) + w * k
    return out


# ------------------------------------------------------------------ textures

# LAYOUT START (make_penguin_shades.py and make_penguin_ice.py have the same numbers)
# Small mipmaps mix each texel with its neighbours, so every area has its own colour round it:
# the edges are on multiples of 16 and the UVs stay at least 8 pixels inside them, which keeps
# the mipmaps down to a sixteenth of the size clean. The body fills its area to 3 pixels from
# its edge, so it has strips of its own colour beyond it instead (guard()).
BODY_CELLS = {"body": (0, 0, 364, 512), "flipper": (384, 0, 112, 160), "foot": (384, 160, 112, 176),
              "beak": (384, 336, 112, 80), "eye": (384, 416, 112, 96)}
CLOTH_CELLS = {"jumper": (0, 0, 256, 208), "sleeve": (256, 0, 128, 128), "scarf": (0, 208, 256, 128),
               "tail": (256, 128, 128, 208), "hat": (0, 336, 256, 128), "bobble": (256, 336, 128, 128),
               "puff": (384, 0, 128, 128), "band": (384, 128, 128, 32), "lens": (384, 160, 128, 128),
               "frame": (384, 288, 128, 32), "strap": (384, 320, 128, 80), "cape": (384, 400, 128, 112),
               "brim": (0, 464, 384, 48)}
BODY_CELLS = {**BODY_CELLS, **KIND.get("cells", {})}
CELLS = {**BODY_CELLS, **CLOTH_CELLS}
BACK_GUARD, FRONT_GUARD = (364, 384), (496, 512)


def pad_of(cell):
    return 3 if cell == "body" else 12 if cell in BODY_CELLS else 8


INNER = {n: (x + pad_of(n), y + pad_of(n), w - 2 * pad_of(n), h - 2 * pad_of(n)) for n, (x, y, w, h) in CELLS.items()}
# LAYOUT END


def uv(cell, u, v):
    x, y, w, h = INNER[cell]
    return ((x + u * w) / TEX, (y + v * h) / TEX)


def guard(px):
    """Runs the body's back and front colours on past its edges. The sheet repeats, so its
    left edge (the front) meets the sheet's right edge."""
    px[:, BACK_GUARD[0]:BACK_GUARD[1]] = px[:, BACK_GUARD[0] - 2:BACK_GUARD[0] - 1]
    px[:, FRONT_GUARD[0]:FRONT_GUARD[1]] = px[:, 1:2]


CHARCOAL = np.array([84, 77, 82]) / 255
CREAM = np.array([246, 236, 219]) / 255
CORAL = np.array([240, 115, 88]) / 255
BLACK = np.array([24, 21, 23]) / 255
RED = np.array([196, 40, 48]) / 255
YELLOW = np.array([247, 190, 52]) / 255
ORANGE = np.array([255, 122, 20]) / 255
LENS_LOW, LENS_HIGH = np.array([196, 92, 30]) / 255, np.array([244, 158, 66]) / 255
GREEN = np.array([62, 152, 74]) / 255
PURPLE = np.array([152, 98, 218]) / 255
BLUE = np.array([38, 96, 214]) / 255

PATCH = spline(KIND["face"], per=8)


# closed round everything below it, starting from inside the belly's own patch
UNDER = np.vstack([spline(KIND["under"], per=8), [(185, 467.6), (185, 520), (-5, 520), (-5, 424)]])


def within(line, theta, y):
    inside, j = np.zeros(theta.shape, bool), len(line) - 1
    for i in range(len(line)):
        (xi, yi), (xj, yj) = line[i], line[j]
        if yi != yj:
            inside ^= ((yi > y) != (yj > y)) & (theta < (xj - xi) * (y - yi) / (yj - yi) + xi)
        j = i
    return inside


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
    cream = in_patch(theta, y) | within(UNDER, theta, y)
    low = np.clip((y - 330) / 150, 0, 1)
    top = np.clip((200 - y) / 115, 0, 1)
    dark = CHARCOAL * (1.0 + 0.10 * top - 0.10 * low)[..., None]
    light = CREAM * (1.0 - 0.07 * low * low)[..., None]
    # a warm shadow under the beak
    chin = np.exp(-((theta / 13) ** 2 + ((y - 228) / 13) ** 2))[..., None]
    light = light * (1 - chin * np.array([0.10, 0.16, 0.20]))
    return np.where(cream[..., None], light, dark)


def soft_noise(u, v, size, seed):
    """Specks laid out over 384 by 384 points, wherever the cell is and however wide its edges."""
    rng = np.random.RandomState(seed)
    g = rng.rand(384 // size + 3, 384 // size + 3)
    xx, yy = ((np.clip(k, -0.02, 1.02) * 122 + 3) * 3 - 0.5 for k in (u, v))
    xx, yy = np.maximum(xx, 0) / size, np.maximum(yy, 0) / size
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
    """Tinted glass, lighter toward the top, with a soft glow in each half and two thin streaks.
    There is no face on it: every kind wears the same one."""
    x, y = (u - 0.5) * 200, 218 - v * 94
    up = np.clip(v, 0, 1)[..., None]
    c = LENS_LOW * (1 - up) + LENS_HIGH * up
    glow = np.exp(-((np.abs(x) - 50) / 26) ** 2 - ((y - 166) / 15) ** 2)[..., None] * 0.30
    c = c * (1 - glow) + np.array([255, 226, 160]) / 255 * glow
    shine = ((np.abs(x + 0.5 * y - 152) < 5) | (np.abs(x + 0.5 * y - 137) < 2.2)) & (y < 168) & (y > 142)
    return np.where(shine[..., None], c * 0.4 + 0.6, c)


def foot_shade(u, v):
    """Soft dips between the toes, lighter toes, and a little darker up at the ankle."""
    dip = sum(np.exp(-((u - 0.5 - side * 0.20 * (0.45 + 0.55 * v)) / 0.032) ** 2) for side in (-1, 1)) * np.clip((v - 0.42) / 0.40, 0, 1)
    toes = np.clip((v - 0.70) / 0.2, 0, 1)
    ankle = np.exp(-((v - 0.26) / 0.16) ** 2 - ((u - 0.48) / 0.26) ** 2)
    return 0.99 + 0.035 * toes - 0.13 * dip - 0.05 * ankle


def paint_cell(name, u, v):
    one = np.ones(u.shape)
    if PAINT and name in BODY_CELLS:
        return PAINT.paint(KIND_ID, 0, name, u, v, UV_ARC, UV_YS)
    if name == "body":
        a = np.clip(v, 0, 1)
        return body_colour(np.clip(u, 0, 1) * 180, np.interp(a, ARC, YS))
    if name == "flipper":   # v from the shoulder to the tip
        return CHARCOAL * (1.0 - 0.10 * v + 0.10 * v * v)[..., None]
    if name == "foot":      # seen from above, toes at v = 1
        return CORAL * foot_shade(u, v)[..., None]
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
        n = soft_noise(u, v, 9, 4) * 0.6 + soft_noise(u, v, 4, 5) * 0.4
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
        pad = pad_of(cell)
        u = ((px + 0.5) / up - pad) / (w - 2 * pad)
        v = ((py + 0.5) / up - pad) / (h - 2 * pad)
        c = np.clip(paint_cell(cell, u, v), 0, 1)
        img[y:y + h, x:x + w] = c.reshape(h, up, w, up, 3).mean(axis=(1, 3))
    if "body" in cells:
        guard(img)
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


def over_back(i, j, p):
    """As the body's skin there, without the tail (the cape hangs clear of it)."""
    return mix(bend(p[2]), {"nape": 1.0}, nape_share(math.degrees(math.atan2(p[0], p[1])), p[2]))


def by_height(i, j, p):
    w = over_back(i, j, p)
    return mix(w, {"tail": 1.0}, min(1.0, 1.1 * tail_share(math.degrees(math.atan2(p[0], p[1])), p[2])))


def by_height_smooth(i, j, p):
    return mix(over_back(i, j, p), {"tail": 1.0}, tail_only(math.degrees(math.atan2(p[0], p[1])), p[2]))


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


FLIPPER = KIND["flipper"]
FLIPPER_TIP = KIND["flipper_tip"]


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


def finer_rump(b, arcs, weigh, rows=(1, 8), cols=(10, 18)):
    """Cuts each face of the torso's grid about the tail, and in the bottom two rows, in four. A
    face beside them takes the new point on its edge too, so there are no gaps."""
    v0, f0 = b._v, b._f
    made = {}

    def point(i2, j2):      # in half steps
        if i2 % 2 == 0 and j2 % 2 == 0:
            return v0 + i2 // 2 * SEG + j2 // 2 % SEG
        key = (i2, j2 % (2 * SEG))
        if key not in made:
            a = (arcs[i2 // 2] + arcs[(i2 + 1) // 2]) / 2
            th = 360.0 * (j2 / 2) / SEG
            p = skin_arc(th if th <= 180 else th - 360, a)
            made[key] = b.vert(p, weigh(0, 0, p))
        return made[key]

    def at(i2, j2):
        return uv("body", half_u(j2 / 2, SEG), (painted(arcs[i2 // 2]) + painted(arcs[(i2 + 1) // 2])) / 2)
    inside = lambda i, j: (rows[0] <= i < rows[1] and cols[0] <= j % SEG < cols[1]) or 0 <= i < 2
    for i in range(0, rows[1]):
        for j in range(SEG):
            if not inside(i, j):
                continue
            quads = [[(2 * i + a + da, 2 * j + c + dc) for da, dc in ((0, 0), (0, 1), (1, 1), (1, 0))]
                     for a in (0, 1) for c in (0, 1)]
            for n, q in enumerate(quads):
                ids, uvs = [point(*k) for k in q], [at(*k) for k in q]
                if n == 0:
                    b.f[f0 + i * SEG + j], b.uv[f0 + i * SEG + j] = ids, uvs
                else:
                    b.face(ids, uvs)
    # the fan at the bottom takes the new points too
    fan = f0 + (len(arcs) - 1) * SEG
    for j in range(SEG):
        face, around = b.f[fan + j], b.uv[fan + j]
        ends = [point(0, 2 * j), point(0, 2 * j + 2)]
        k = next(k for k in range(3) if {face[k], face[(k + 1) % 3]} == set(ends))
        face.insert(k + 1, point(0, 2 * j + 1))
        around.insert(k + 1, at(0, 2 * j + 1))
    for i in range(1, rows[1] + 1):
        for j in range(SEG):
            if inside(i, j):
                continue
            ring = [(0, 0), (0, 1), (0, 2), (1, 2), (2, 2), (2, 1), (2, 0), (1, 0)]
            past = {(0, 1): (i - 1, j), (1, 2): (i, j + 1), (2, 1): (i + 1, j), (1, 0): (i, j - 1)}
            keep = [k for k in ring if k not in past or inside(*past[k])]
            if len(keep) > 4:
                b.f[f0 + i * SEG + j] = [point(2 * i + a, 2 * j + c) for a, c in keep]
                b.uv[f0 + i * SEG + j] = [at(2 * i + a, 2 * j + c) for a, c in keep]


def build_body(draft=False):
    """draft is the body before its tail was smoothed. The clips are placed by its points, so
    they stay exactly as approved."""
    b = Build("penguin")
    # body
    arcs = [arc_of(y) for y in (485.5, 479, 470, 458, 447, 438, 428, 414, 398, 381, 363, 345, 327, 310, 294, 278,
                                262, 247, 233, 218, 202, 183, 164, 145, 127, 110, 96, 88)]
    rows = [[skin_arc(360.0 * j / SEG if j <= SEG / 2 else 360.0 * j / SEG - 360, a) for j in range(SEG)] for a in arcs]
    full = [0.0] + arcs + [1.0]
    b.begin()
    weigh = by_height if draft else by_height_smooth
    b.grid(rows, weigh, lambda i, j: uv("body", half_u(j, SEG), painted(full[i + 1])),
           start=np.array([0, 0, 488.0]), finish=np.array([0, 0, 85.0]))
    if not draft:
        finer_rump(b, arcs, weigh)
    b.end("torso")
    for side, tag in ((1, "r"), (-1, "l")):
        idx = list(range(len(FLIPPER)))
        n = 10
        b.begin()
        b.grid(flipper_rows(side, idx, 0, n), flipper_weight(side, idx),
               lambda i, j: uv("flipper", half_u(j, n), min(max(i, 0) / len(idx), 1)),
               finish=np.array([FLIPPER_TIP[0] * side, FLIPPER_TIP[1], FLIPPER_TIP[2]], float))
        b.end("flipper_" + tag)
    # feet: the outline, rounded up from the sole over three plump toes, and then in to the ankle
    ft = KIND["feet"]
    half = ft["outline"]
    outline = half + [(-u, v, dip) for u, v, dip in half[-2:0:-1]]
    count = len(outline)
    flat = np.array([q[:2] for q in outline], float)
    dips = np.array([q[2] for q in outline], float)
    along = np.roll(flat, -1, axis=0) - np.roll(flat, 1, axis=0)
    inward = np.stack([-along[:, 1], along[:, 0]], axis=1) / np.linalg.norm(along, axis=1)[:, None]
    au, av, aw, al = ft["ankle"]
    # each point goes in to the place on the ankle that faces it
    turn = np.arctan2(flat[:, 0] - au, -(flat[:, 1] - av))
    ankle = np.stack([au + aw * np.sin(turn), av - al * np.cos(turn)], axis=1)
    toe, rise, top = ft["toe"], ft["rise"], ft["top"]
    front = np.array([smooth(8, 56, v) for v in flat[:, 1]])        # 1 at the toes, 0 at the heel
    rings = [(flat + inward * 4.5, np.zeros(count)),
             (flat, toe * (0.34 - 0.04 * dips)),
             (flat + inward * (0.4 + 3.0 * front)[:, None], toe * (0.80 - 0.14 * dips)),
             (flat + (ankle - flat) * 0.22, toe * (1.08 - 0.26 * dips) + (rise - toe) * 0.09),
             (flat + (ankle - flat) * 0.58, toe * (1.0 - 0.10 * dips) + (rise - toe) * 0.45),
             (ankle, np.full(count, float(rise))),
             (np.array([au, av]) + (ankle - [au, av]) * 0.96, np.full(count, float(top)))]
    for side, tag in ((1, "r"), (-1, "l")):
        yaw = math.radians(ft["turn"]) * side
        bone = "foot_" + tag

        def put(u, v, h):       # u is out from the other foot
            u, v, h = side * u * ft["size"], v * ft["size"], h * ft["size"]
            return np.array([side * ft["at"][0] + u * math.cos(yaw) + v * math.sin(yaw),
                             ft["at"][1] - u * math.sin(yaw) + v * math.cos(yaw), 522 - h])

        def fuv(i, j):
            if i < 0:
                return uv("foot", 0.5, 0.42)
            if i >= len(rings):
                return uv("foot", 0.5 + au / 92, (av + 42) / 124)
            q = rings[i][0][int(j) % count]
            return uv("foot", 0.5 + q[0] / 92, (q[1] + 42) / 124)
        # the ankle bends: its top always stays inside the body, where the body's bone carries it
        held = [0.0, 0.0, 0.0, 0.0, *ft["held"]]

        def carry(i, j, p):
            k = held[min(max(i, 0), len(held) - 1)]
            return {bone: 1 - k, "body": k} if k else {bone: 1.0}
        b.begin()
        b.grid([[put(q[0], q[1], h) for q, h in zip(*ring)] for ring in rings], carry, fuv,
               start=put(0, 12, 0), finish=put(au, av, top + 2))
        b.end("foot_" + tag)
    # beak
    n = 12
    rings = KIND["beak"]
    tallest = max(rings[0][2:4])

    def pointed(s):
        power = KIND["beak_point"][0 if s > 0 else 1]
        return s if power == 1 else math.copysign(abs(s) ** power, s)
    rows = []
    for f, w, up, dn, y in rings:
        rows.append([np.array([w * math.cos(a), f, y - (up if math.sin(a) > 0 else dn) * pointed(math.sin(a))])
                     for a in (2 * math.pi * j / n for j in range(n))])

    def buv(i, j):
        if i >= len(rows):
            return uv("beak", 1.0, 0.43)
        return uv("beak", i / len(rows), 0.5 + 0.48 * math.sin(2 * math.pi * j / n) * rings[i][2] / tallest)
    b.begin()
    b.grid(rows, head_only, buv, finish=np.array(KIND["beak_tip"]))
    b.end("beak")
    # eyes: low domes lying on the face
    n = 12
    ey = KIND["eyes"]
    (eth, ey_y), (ew, eh) = ey["at"], ey["size"]
    for side, tag in ((1, "r"), (-1, "l")):
        rows, tv = [], []
        for scale, d in ey["rings"]:
            rows.append([skin(side * eth + math.degrees(ew * scale * math.cos(a) / 103),
                              ey_y - eh * scale * math.sin(a), d) for a in (2 * math.pi * j / n for j in range(n))])
            tv.append(scale)

        def euv(i, j):
            if i >= len(tv):
                return uv("eye", 0.5, 0.5)
            a = 2 * math.pi * j / n
            return uv("eye", 0.5 + 0.48 * tv[i] * math.cos(a), 0.5 + 0.48 * tv[i] * math.sin(a))
        b.begin()
        b.grid(rows, head_only, euv, finish=skin(side * eth, ey_y, ey["top"]))
        b.end("eye_" + tag)
    return b


def ring_theta(j, n):
    t = 360.0 * (j % n) / n
    return t if t <= 180 else t - 360


# ------------------------------------------------------------------ what cloth.gd moves

# (theta, half width, thickness, where it tucks in, [(y, off the skin) at each joint])
SCARF_ENDS = KIND["scarf_ends"]
BOBBLE = KIND["bobble"]

CAPE_JOINTS = KIND["cape_joints"]     # the same down all three chains
CAPE_SIDE = 0.72                            # where the outer two run, as a share of half the width
_AT = KIND["cape_at"]


def cape_point(y, c, off=0.0):
    """The cape hanging still: c is -1 to 1 across it. The hem is rounded up at its corners."""
    w, d, e = (float(np.interp(y, _AT, KIND[k])) for k in ("cape_width", "cape_back", "cape_edge"))
    t = min(1.0, max(0.0, (y - 236) / (462 - 236)))
    x = c * w * (1 - 0.05 * t ** 4 * c ** 4)
    f = -(e + (d - e) * (1 - abs(c) ** 2.5)) - 5.0 * t * math.cos(c * math.pi * 3.0)
    r = math.hypot(x, f)
    k = 1 + off / r
    return np.array([x * k, f * k, y + 5 * c * c * t + t ** 3 * (9 * (1 - c * c) - 40 * abs(c) ** 3.5)])


def down_chain(chain, joints, y, amount=1.0):
    """Weights at height y along a chain's bones, easing from one to the next about each joint."""
    n = len(joints) - 1
    u = min(n - 0.001, max(0.0, float(np.interp(y, joints, range(n + 1)))))
    k = int(u)
    part = u - k
    other, share = k, 0.0
    if part < 0.42 and k > 0:
        other, share = k - 1, 0.5 - 0.5 * smooth(0, 0.42, part)
    elif part > 0.58 and k < n - 1:
        other, share = k + 1, 0.5 * smooth(0.58, 1.0, part)
    out = {f"{chain}_{k + 1}": amount * (1 - share)}
    if share > 0:
        out[f"{chain}_{other + 1}"] = amount * share
    return out


def cape_weight(c, y, p):
    if y < CAPE_JOINTS[0]:
        return over_back(0, 0, p)
    side = min(1.0, abs(c) / CAPE_SIDE)
    side = side * side * (3 - 2 * side)
    out = down_chain("cape_r" if c > 0 else "cape_l", CAPE_JOINTS, y, side)
    out.update(down_chain("cape_m", CAPE_JOINTS, y, 1 - side))
    return out


def stem_weight(i, j, p):
    k = smooth(0.0, 1.0, (47 - p[2]) / 12.0)
    return {"bobble_1": k, "head": 1 - k}


def cloth_chains():
    """name -> (parent bone, the weights that carry its first joint, its joints)."""
    out = {}
    for name, c in (("cape_l", -CAPE_SIDE), ("cape_m", 0.0), ("cape_r", CAPE_SIDE)):
        pts = [cape_point(y, c) for y in CAPE_JOINTS]
        out[name] = ("neck", over_back(0, 0, pts[0]), pts)
    for name, (c, _, _, _, path) in SCARF_ENDS.items():
        out[name] = ("neck", by_height(0, 0, skin(c, path[0][0])), [skin(c, y, d) for y, d in path])
    out["bobble"] = ("head", {"head": 1.0}, [np.array(p, float) for p in BOBBLE])
    for name, pts in KIND.get("crest_chains", {}).items():
        out[name] = ("head", {"head": 1.0}, [np.array(p, float) for p in pts])
    return out


def build_scarf():
    b = Build("scarf")
    n = 22
    # across: (height up from the middle, off the skin): two soft rolls, one over the other
    wrap = KIND["scarf_wrap"]
    prof = wrap["rolls"]
    rows = []
    for j in range(n):
        th = ring_theta(j, n)
        mid = wrap["y"][0] + wrap["y"][1] * math.cos(math.radians(th))
        k = wrap["tall"]
        rows.append([skin(th, mid - h * k, d) for h, d in prof])
    b.begin()
    b.grid(rows, by_height, lambda i, j: uv("scarf", 2 * i / n if i <= n / 2 else 2 - 2 * i / n, half_u(j, len(prof))),
           wrap_rows=True)
    b.end("wrap")
    # one end in front beside the flipper, one thrown over the shoulder to hang down the back:
    # neither is under the belly when it slides. Both swing from just under the wrap.
    for name, chain in (("end_over", "scarf_a"), ("end_under", "scarf_b")):
        c, w, thick, tuck, path = SCARF_ENDS[chain]
        ys = [p[0] for p in path]
        n_rows = 8
        rows, at = [], []
        for i in range(n_rows):
            t = i / (n_rows - 1)
            y = tuck + (ys[-1] - tuck) * t
            dd = float(np.interp(y, ys, [p[1] for p in path]))
            ww = w * (0.85 + 0.15 * t)
            r = []
            for s, o in ((-1, -0.5), (-1, 0.5), (0, 0.75), (1, 0.5), (1, -0.5), (0, -0.5)):
                r.append(skin(c + math.degrees(s * ww / 122), y, dd + o * thick))
            rows.append(r)
            at.append(y)
        mid = lambda r: sum(r) / len(r)
        b.begin()
        us = [0.0, 0.08, 0.5, 0.92, 1.0, 0.5, 0.0]

        def hang(i, j, p, chain=chain, c=c, at=at, ys=ys):
            y = at[min(max(i, 0), len(at) - 1)]
            return by_height(0, 0, skin(c, ys[0])) if y < ys[0] else down_chain(chain, ys, y)
        b.grid(rows, hang, lambda i, j: uv("tail", us[int(j)], 1 - min(max(i, 0), n_rows - 1) / (n_rows - 1)),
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
    hat = KIND["hat"]

    def low(th):    # the lower edge: above the eyes in front, lower behind
        return hat["low"][0] - hat["up"] + hat["low"][1] * math.cos(math.radians(th))
    # crown (tucked behind the brim)
    rows = []
    for r, y in hat["crown"]:
        y -= hat["up"] * smooth(40, 138, y)     # (its top stays where it is)
        rows.append([np.array([r * math.sin(math.radians(ring_theta(j, n))), r * math.cos(math.radians(ring_theta(j, n))), y])
                     for j in range(n)])
    b.begin()
    b.grid(rows, head_only, lambda i, j: uv("hat", half_u(j, n), min(i, 6) / 6), finish=np.array([0, 0, hat["top"]]))
    b.end("crown")
    # the turned-up brim, a fat rounded band
    prof = hat["brim"]
    rows = []
    for dy, d in prof:
        rows.append([_brim(ring_theta(j, n), low(ring_theta(j, n)), dy, d)
                     for j in range(n)])
    vs = [0.0, 0.1, 0.25, 0.5, 0.8, 1.0, 1.0, 0.5, 0.0]
    b.begin()
    b.grid(rows, head_only, lambda i, j: uv("brim", half_u(j, n), vs[i]), wrap_rows=True)
    b.end("brim")
    # a short stem for the bobble to sway on, from inside the crown to inside the bobble
    tube([(0, 0, y) for y in hat["stem"]], lambda i: (np.array([11.0 - i, 0, 0]), np.array([0, 11.0 - i, 0])),
         stem_weight, b, "stem", "bobble", n=4)
    lumpy_ball(b, "bobble", "bobble", BOBBLE[1], hat["bobble"], 12, 8, 0.07, lambda i, j, p: {"bobble_1": 1.0})
    return b


def _brim(th, y0, dy, d):
    """Straight up from the head at y0, so the brim does not follow the dome inward."""
    r = at_arc(arc_of(y0))[0] + d + min(0, dy) * 0.06
    t = math.radians(th)
    return np.array([r * math.sin(t), r * math.cos(t), y0 + dy])


def build_goggles():
    b = Build("goggles")

    # the lens outline in front view, clockwise from the top middle; it arches over the beak
    gog = KIND["goggles"]
    up = gog["up"]          # the whole thing, higher; the face on the lens goes with it
    half = [(x, y - up) for x, y in gog["half"]]
    ring = half + [(-x, y) for x, y in half[-2:0:-1]]
    m = len(ring)

    def on_face(x, y, d):
        r = at_arc(arc_of(y))[0] + d
        # a flatter curve than the face, so it stands off at the sides
        th = math.degrees(math.asin(max(-1, min(1, x / gog["curve"]))))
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
            q.append((0.5 + x / 200, (218 - up - y) / 94))
        rows.append(r)
        luv.append(q)
    b.begin()
    b.grid(rows, by_height, lambda i, j: uv("lens", *luv[i][j]), wrap=False)
    b.end("lens", P(0, 0, 174 - up))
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
        rows.append([skin(th, gog["strap"] - up + o, d) for o, d in prof])
    b.begin()
    vv = [1.0, 0.97, 0.5, 0.03, 0.0, 0.0]
    b.grid(rows, by_height, lambda i, j: uv("strap", min(max(i / n, 0), 1), vv[int(j)] if int(j) < 5 else 1.0),
           start=sum(rows[0]) / 5, finish=sum(rows[-1]) / 5)
    b.end("strap")
    return b


def build_jumper():
    b = Build("jumper")
    n = 20
    wool = KIND["jumper"]
    off = wool["off"]
    hem = lambda th: wool["hem"][0] - wool["hem"][1] * max(0.0, -math.cos(math.radians(th))) ** 2

    def row(t, d):  # t 0 at the hem, 1 under the collar
        out = []
        for j in range(n):
            th = ring_theta(j, n)
            out.append(skin(th, hem(th) + (wool["top"] - hem(th)) * t, d))
        return out
    rows = [row(0.0, -3), row(-0.01, off - 2), row(0.05, off + 3), row(0.13, off)]
    vs = [0.0, 0.02, 0.06, 0.11]
    for k in range(1, 6):
        t = 0.13 + 0.87 * k / 5
        rows.append(row(t, off))
        vs.append(0.11 + 0.65 * k / 5)
    for y, d, v in wool["collar"]:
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
        a = math.radians(-88 + 176 * i / n)
        wide, tall, y = KIND["earmuffs"]["band"]
        path.append(np.array([wide * math.sin(a), KIND["earmuffs"]["puff"][1], y - tall * math.cos(a)]))

    def across(i):
        a = math.radians(-88 + 176 * i / n)
        return np.array([math.sin(a), 0, -math.cos(a)]) * 5.0, np.array([0, 10.0, 0])
    tube(path, across, head_only, b, "band", "band", n=8)
    for side, tag in ((1, "r"), (-1, "l")):
        x, f, y = KIND["earmuffs"]["puff"]
        lumpy_ball(b, "puff_" + tag, "puff", (side * x, f, y), KIND["earmuffs"]["puff_size"], 14, 9, 0.055, head_only)
    return b


def build_cape():
    b = Build("cape")
    cols = 11
    ys = [236, 247, 258, 276, 296, 318, 341, 364, 388, 412, 436, 460]
    rown = len(ys)
    cs = [math.sin(math.pi / 2 * (-1 + 2 * k / (cols - 1))) for k in range(cols)]
    rows = [[cape_point(y, c, 3) for c in cs] + [cape_point(y, c, -2) for c in reversed(cs)] for y in ys]
    b.begin()

    def cuv(i, j):
        j = int(j) % (2 * cols)
        u = j / (cols - 1) if j < cols else (2 * cols - 1 - j) / (cols - 1)
        return uv("cape", u, 1 - (ys[i] - ys[0]) / (ys[-1] - ys[0]))
    ids = b.grid(rows, lambda i, j, p: cape_weight(cs[j] if j < cols else cs[2 * cols - 1 - j], ys[i], p), cuv)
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
        mid = KIND["cape_band"]["y"][0] + KIND["cape_band"]["y"][1] * max(0.0, math.cos(math.radians(th))) ** 2
        rows.append([skin(th, mid - o, d) for o, d in prof])
    b.begin()
    b.grid(rows, by_height, lambda i, j: uv("cape", 0.5, 0.6), wrap_rows=True)
    b.end("band")
    lumpy_ball(b, "knot", "cape", tuple(skin(0, *KIND["cape_band"]["knot"])), (12, 9, 12), 8, 5, 0.0, by_height)
    for s, tag in ((1, "r"), (-1, "l")):
        path = [skin(s * a, y, d) for a, y, d in ((1, 268, 9), (5, 280, 8), (10, 293, 7), (14, 305, 6))]
        half = [5, 9, 11, 3]
        tube(path, lambda i: (np.array([half[i], 0, -s * half[i] * 0.45]), np.array([0, 3.5, 0])), by_height, b,
             "tie_" + tag, "cape", n=6)
    return b


# ------------------------------------------------------------------ the macaroni's crest

def build_crest(name):
    """Soft, curved feathers, each a closed tapered tube: (x, f, y) along its middle, half
    its width and thickness at its fattest, and how much of it the chain moves. On this kind only, and it wears the
    body's material and has its own area of the body's texture."""
    b = Build(name)
    sides = KIND["crest_detail"]
    for side, tag in ((1, "r"), (-1, "l")):
        chain = "crest_" + tag + "_1"
        for number, (pts, width, thick, loose) in enumerate(KIND["crests"][name]):
            path = spline(pts, per=40)
            stops = (0.0, 0.06, 0.22, 0.40, 0.58, 0.74, 0.87, 0.95, 0.985, 1.0)
            fats = (0.0, 0.42, 0.66, 0.90, 1.0, 1.0, 0.86, 0.60, 0.34)       # narrow at the root, with a round tip
            at = [path[int(round(s * (len(path) - 1)))] for s in stops]
            rings = len(stops) - 1
            mid = [np.array([side * p[0], p[1], p[2]]) for p in at]
            rows, share = [], []
            for k in range(1, rings):
                along = mid[min(k + 1, rings)] - mid[k - 1]
                along /= np.linalg.norm(along)
                away = np.array([0.0, 1.0, 0.0])       # flat to the front, as drawn
                away -= along * np.dot(away, along)
                away /= np.linalg.norm(away)
                across = np.cross(along, away)
                fat = fats[k]
                rows.append([mid[k] + across * (width * fat * math.cos(a)) + away * (thick * fat * math.sin(a))
                             for a in (2 * math.pi * j / sides for j in range(sides))])
                share.append(stops[k])

            def hang(i, j, p, share=share, loose=loose):
                t = 0.0 if i < 0 else 1.0 if i >= len(share) else share[i]
                k = loose * smooth(0.12, 0.8, t)
                return {chain: k, "head": 1 - k} if k > 0 else {"head": 1.0}
            b.begin()
            # the ends' points are weighed as the rings beside them
            b.grid(rows, hang, lambda i, j, n=len(rows): uv("crest", half_u(j, sides), (min(max(i, -1), n) + 1) / (n + 1)),
                   start=mid[0], finish=mid[-1])
            b.end(f"feather_{tag}_{number}")
    return b


# ------------------------------------------------------------------ the scene

BONES = dict(KIND["bones"])

CLIP_BONES = list(BONES)        # the clips key these; the ones below always rest (cloth.gd moves them)
for _name, (_parent, _, _pts) in cloth_chains().items():
    for _k in range(len(_pts) - 1):
        BONES[f"{_name}_{_k + 1}"] = (tuple(_pts[_k]), tuple(_pts[_k + 1]), _parent if _k == 0 else f"{_name}_{_k}")


def print_kind():
    """This kind's row for scripts/cloth_pieces.gd, ready to paste (KINDROW at the start of each line).
    The capsules go through the same map as the body; a radius grows as the body round it does."""
    feet = -plain(0, 0, 522).z
    out = [f'"{KIND_ID}": {{', f'"feet": {feet:.2f},', '"pins": {']
    chains = cloth_chains()
    for name, (parent, pin, pts) in chains.items():
        total = sum(pin.values())
        share = ", ".join(f'"{n}": {round(w / total, 3)}' for n, w in pin.items() if w / total > 0.002)
        out.append(f'\t"{name}": {{{share}}},')
    tips = ", ".join(f'"{n}": {round((P(*pts[-1]) - P(*pts[-2])).length, 4)}' for n, (_, _, pts) in chains.items())
    out += ['},', f'"tips": {{{tips}}},', f'"limits": {KIND.get("limits", "{}")},']
    if "extra" in KIND:
        out.append(f'"extra": {KIND["extra"]},')
    out.append('"shapes": {')

    def moved(p, r):
        at = (p[0] / S, -p[2] / S, 522 - (p[1] - GROUND) / S)
        q = P(*at)
        k = 1.0 if MAP is None else math.sqrt(MAP[1](at[2])[0] * MAP[2](at[2])[0])
        return f"Vector3({q.x + 0.0:.3f}, {q.z:.3f}, {-q.y + 0.0:.3f})", f"{r * k:.3f}"
    for name, (bone, a, ra, b_, rb, bone_b) in KIND["capsules"].items():
        (va, ra), (vb, rb) = moved(a, ra), moved(b_, rb)
        more = f'"bone_b": "{bone_b}", ' if bone_b else ""
        out.append(f'\t"{name}": {{"bone": "{bone}", "a": {va}, {more}"b": {vb}, "ra": {ra}, "rb": {rb}}},')
    for line in out + ['},', '},']:
        print("KINDROW " + line)


def print_chains():
    """What scripts/cloth_pieces.gd says about each chain: its first joint's weights and its last length."""
    for name, (parent, pin, pts) in cloth_chains().items():
        total = sum(pin.values())
        print("CHAIN", name, parent, {n: round(w / total, 3) for n, w in pin.items() if w / total > 0.002},
              "tip", round((P(*pts[-1]) - P(*pts[-2])).length, 4))


def make_rig():
    arm = bpy.data.armatures.new("penguin_rig")
    rig = bpy.data.objects.new("penguin_rig", arm)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (h, t, parent) in BONES.items():
        e = arm.edit_bones.new(name)
        at = plain if name == "root" else P
        e.head, e.tail = at(*h), at(*t)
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
            x, f, y = sheet(p)
            th = math.degrees(math.atan2(x, f))
            gap = math.hypot(x, f) - at_arc(arc_of(y))[0]
            base = skin(th, y, 1.0) - skin(th, y, 0.0)
            bn = Vector((base[0], base[1], -base[2])).normalized()
            if MAP is not None:     # (the way this kind's skin faces there)
                at, e = skin(th, y), 0.5
                up, round_it = P(*skin(th, y - e)) - P(*skin(th, y + e)), P(*skin(th + e, y)) - P(*skin(th - e, y))
                new = up.cross(round_it).normalized()
                bn = new if new.dot(P(*(at + base)) - P(*at)) > 0 else -new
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
    "flip": ([(1, prone(82, 14, 14, flippers(48, 0), feet(60, 12, 14))),
              (8, prone(82, 14, 15, flippers(53, 0), feet(64, 12, 14))),
              (16, prone(82, 14, 14, flippers(48, 0), feet(60, 12, 14)))], "centre"),
}


def nape_rest(rig, neck, head, loc):
    """The rigid move (from the neck) nearest to how the back bent before nape had a share of it."""
    if not NAPE_POINTS:
        for th in range(96, 265, 12):
            for y in range(150, 384, 9):
                th2 = th if th <= 180 else th - 360
                k = nape_share(th2, y)
                if k > 0.01:
                    NAPE_POINTS.append((P(*skin(th2, y)), bend(y), k * k))
    n0, h0 = rig.data.bones["neck"].head_local, rig.data.bones["head"].head_local
    back = neck.inverted()
    a = np.array([p for p, _, _ in NAPE_POINTS])
    b = np.array([(n0 + back @ (p - n0)) * w["body"] + p * w["neck"] + (h0 + loc + head @ (p - h0)) * w["head"]
                  for p, w, _ in NAPE_POINTS])
    k = np.array([k for _, _, k in NAPE_POINTS])[:, None]
    ca, cb = (a * k).sum(0) / k.sum(), (b * k).sum(0) / k.sum()
    u, _, vt = np.linalg.svd(((a - ca) * k).T @ (b - cb))
    fix = np.diag([1, 1, np.sign(np.linalg.det(vt.T @ u.T))])
    q = Matrix((vt.T @ fix @ u.T).tolist()).to_quaternion()
    at = rig.data.bones["nape"].head_local
    return q, Vector(cb) + q @ (at - Vector(ca)) - at


NAPE_POINTS = []


def nape_between(rig, pose):
    """Where nape goes. With nothing asked of it, the back bends as it did before it was there.
    In the belly poses it goes most of the way with the head, with what the pose asks on top."""
    q, loc = pose.get("head", (None, None))
    q, loc = q or Quaternion(), Vector(loc or (0, 0, 0))
    more, lift = pose.get("nape", (None, None))
    more, lift = more or Quaternion(), Vector(lift or (0, 0, 0))
    hinge, at = rig.data.bones["head"].head_local, rig.data.bones["nape"].head_local
    share = min(1.0, -lift.y / 0.2)
    q1, l1 = Quaternion().slerp(q, NAPE_HEAD), (hinge + loc + q @ (at - hinge) - at) * NAPE_HEAD
    if share < 1:
        q0, l0 = nape_rest(rig, pose.get("neck", (None, None))[0] or Quaternion(), q, loc)
        q1, l1 = q0.slerp(q1, share), l0.lerp(l1, share)
    return q1 @ more, l1 + lift


def set_pose(rig, pose, root_at=(0, 0, 0)):
    pose = dict(pose, nape=nape_between(rig, pose))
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


TORSO_GRID = 28 * SEG + 2       # 28 rings and the two ends


def make_clips(rig, body, torso):
    rig.animation_data_create()
    for name, (keys, place) in CLIPS.items():
        at = Vector((0, 0, 0))
        if place:
            set_pose(rig, keys[0][1])
            pts = posed(body)
            lo = [min(p[k] for p in pts) for k in range(3)]
            hi = [max(p[k] for p in pts) for k in range(3)]
            grid = range(torso[0], min(torso[1], torso[0] + TORSO_GRID))
            mid = sum((pts[i] for i in grid), Vector()) / len(grid)
            at = Vector((0, -(lo[1] + hi[1]) / 2, GROUND - lo[2])) if place == "ground" else Vector((0, -mid.y, -mid.z))
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        rig.animation_data.action = act
        for frame, pose in keys:
            set_pose(rig, pose, at)
            for pb in (rig.pose.bones[n] for n in CLIP_BONES):
                pb.keyframe_insert("rotation_quaternion", frame=frame, group=pb.name)
                pb.keyframe_insert("location", frame=frame, group=pb.name)
        CLIPS[name] = (keys, at)
    rig.animation_data.action = None
    set_pose(rig, {})


# ------------------------------------------------------------------ walk and run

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


# ------------------------------------------------------------------ sliding, sitting, tricks and reactions

# Every belly clip has the same root turn (PRONE); rolls, leans and trick turns are on "body",
# so blends between them stay clean. Keyed on every frame from frame 0 at 24 a second.
# The torso's middle stays over the origin, and on the ground the lowest point stays at GROUND.
PRONE = 90.0
LEAN_ROLL = 22.0            # degrees of roll in slide_left and slide_right
UPRIGHT_FRAME = 14          # in tumble: on its feet, where the game may blend to stand

BELLY = dict(root=-PRONE, body=(0, 0, 0), neck=(0, 0, 0), head=(64, 0, 0), reach=(0.0, 0.077, 0.0),
             r=(86, 0, -45), l=(86, 0, -45), fr=(82, 0.085, 0.03, 0, 0), fl=(82, 0.085, 0.03, 0, 0),
             nape=(0.266, -0.10, -26), tail=(75, 0.08, 0.02))
STAND = dict(root=0, body=(0, 0, 0), neck=(0, 0, 0), head=(0, 0, 0), reach=(0.0, 0.0, 0.0),
             r=(28, 0, 0), l=(28, 0, 0), fr=(0, 0, 0, 0, 0), fl=(0, 0, 0, 0, 0),
             nape=(0.0, 0.0, 0), tail=(0, 0.0, 0.0))
AIR = dict(BELLY, head=(60, 0, 0), r=(96, -14, -45), l=(96, -14, -45),
           fr=(82, 0.085, 0.03, 10, 0), fl=(82, 0.085, 0.03, 10, 0))
SIT = dict(STAND, root=24, neck=(-3, 0, 0), head=(-6, 0, 0), r=(80, 12, -30), l=(80, 12, -30),
           fr=(-20, 0.17, 0.06, 6, 0), fl=(-20, 0.17, 0.06, 6, 0))


def wave(t, beats=1.0):
    return math.sin(2 * math.pi * beats * t)


def inout(t, a, b):
    """Up from 0 to 1 by a, and back down to 0 from b to the end."""
    return smooth(0, a, t) * (1 - smooth(b, 1, t))


def mixed(a, b, k):
    """A spec k of the way from a to b."""
    out = {}
    full = lambda v: tuple(v) + (0.0,) * (6 - len(v))
    for n in a:
        if isinstance(a[n], tuple):
            out[n] = tuple(x + (y - x) * k for x, y in zip(full(a[n]), full(b[n])))[:6 if n in "rl" else len(a[n])]
        else:
            out[n] = a[n] + (b[n] - a[n]) * k
    return out


def mirrored(s):
    """The same spec seen in a mirror."""
    flip = lambda v: (v[0], -v[1], -v[2])
    return dict(s, body=flip(s["body"]), neck=flip(s["neck"]), head=flip(s["head"]),
                reach=(-s["reach"][0],) + tuple(s["reach"][1:]), r=s["l"], l=s["r"], fr=s["fl"], fl=s["fr"])


def along(rig, tag):
    bone = rig.data.bones["flipper_" + tag]
    return (bone.tail_local - bone.head_local).normalized()


def pose_of(rig, s):
    """A spec as bone turns. body, neck and head are (back, side, roll): back raises the head,
    + side turns it to the right, + roll puts a belly-down penguin's right side down. Flippers
    are (out from the tail, down toward the belly, twist, longer by, shoulder moved outward, shoulder
    moved toward the belly), feet are (toes pointed
    back, toward the belly, toward the head, splay, outward). nape is (lifted, toward the head, turned),
    tail is (turned to point away from the head, toward the belly, away from the head)."""
    pose = {"root": (rx(s["root"]), None), "body": (rz(s["body"][2]) @ ry(s["body"][1]) @ rx(s["body"][0]), None),
            "neck": (rz(s["neck"][2]) @ ry(s["neck"][1]) @ rx(s["neck"][0]), None),
            "head": (rz(s["head"][2]) @ ry(s["head"][1]) @ rx(s["head"][0]), s["reach"]),
            "nape": (rx(s["nape"][2]), (0, -s["nape"][0], s["nape"][1])), "tail": (rx(s["tail"][0]), (0, s["tail"][1], -s["tail"][2]))}
    for tag, side in (("r", 1), ("l", -1)):
        w = tuple(s[tag]) + (0.0,) * (6 - len(s[tag]))
        axis = along(rig, tag)
        q = rz(side * w[1]) @ ry(-side * (w[0] - 24)) @ Quaternion(axis, math.radians(side * w[2]))
        pose["flipper_" + tag] = (q, (q @ axis) * stretch(rig, w[3]) + shoulder(side * w[4], w[5]))
        point, vent, up, splay, out = s["f" + tag]
        pose["foot_" + tag] = (ry(-side * splay) @ rx(-point), (side * out, vent, up))
    for n in ("head", "nape", "tail", "foot_r", "foot_l"):
        pose[n] = (pose[n][0], carried(BONES[n][0], pose[n][1]))
    return pose


def stretch(rig, longer):
    """How much longer a flipper goes so that its tip still reaches as far across this kind's
    body: less for longer flippers."""
    if MAP is None or longer <= 0:
        return longer
    full = 162 * S
    return max(0.0, body_size() * (full + longer) - full * flipper_size(rig))


def shoulder(x, f):
    """A move of the shoulder, as this kind is wide and deep there."""
    if MAP is None:
        return Vector((x, f, 0))
    y = BONES["flipper_r"][0][2]
    return Vector((x * MAP[1](y)[0], f * MAP[2](y)[0], 0))


def body_size():
    """How wide and deep this kind is beside the first, where the flippers meet in the clap."""
    y = BONES["flipper_r"][0][2]
    return (MAP[1](y)[0] + MAP[2](y)[0]) / 2


def flipper_size(rig):
    """How long this kind's flippers are beside the first's."""
    if MAP is None:
        return 1.0
    (h, t, _), bone = FIRST["bones"]["flipper_r"], rig.data.bones["flipper_r"]
    return (bone.tail_local - bone.head_local).length / (plain(*t) - plain(*h)).length


class Stage:
    """Poses the rig from specs and puts it on the ground or in the air."""

    def __init__(self, rig, body, b):
        self.rig, self.body, self.b = rig, body, b

    def low(self, pts, *parts):
        return min(pts[i].z for p in parts for i in range(*self.b.parts[p][:2]))

    def middle(self, pts):
        a, z = self.b.parts["torso"][:2]
        z = min(z, a + TORSO_GRID)      # (without the points finer_rump() adds)
        return sum((pts[i] for i in range(a, z)), Vector()) / (z - a)

    def put(self, spec, at=(0, 0, 0)):
        set_pose(self.rig, pose_of(self.rig, spec), at)
        return posed(self.body)

    def ground(self, spec, parts=("torso",), forward=None):
        pts = self.put(spec)
        y = -self.middle(pts).y if forward is None else forward
        at = Vector((0, y, GROUND - self.low(pts, *parts)))
        return at, self.put(spec, at)

    def air(self, spec):
        mid = self.middle(self.put(spec))
        at = -mid
        return at, self.put(spec, at)

    def off_ice(self, spec, gap=0.01, parts=("torso",), forward=None):
        """Lift a flipper that would go through the ice."""
        spec = dict(spec)
        at, pts = self.ground(spec, parts, forward)
        for tag in "rl":
            if self.low(pts, "flipper_" + tag) < GROUND + gap:
                self.flipper_to(spec, tag, GROUND + gap, at, -60.0, spec[tag][1])
        self.put(spec, at)
        return at

    def flipper_to(self, spec, tag, height, at, lo=0.0, hi=80.0):
        """Turn a flipper down until its lowest point is at height."""
        w = tuple(spec[tag])
        for _ in range(12):
            mid = (lo + hi) / 2
            spec[tag] = (w[0], mid) + w[2:]
            if self.low(self.put(spec, at), "flipper_" + tag) > height:
                lo = mid
            else:
                hi = mid
        spec[tag] = (w[0], lo) + w[2:]

    def aim(self, tag, target, longest):
        """The flipper turn and shift that puts its tip on a point of the posed penguin."""
        neck = self.rig.pose.bones["neck"]
        p = (neck.matrix @ neck.bone.matrix_local.inverted()).inverted() @ target
        bone = self.rig.data.bones["flipper_" + tag]
        span = p - bone.head_local
        q = along(self.rig, tag).rotation_difference(span.normalized())
        size = flipper_size(self.rig)
        return q, span.normalized() * min(longest * size, max(0.0, span.length - 162 * S * size))


def rise(keys, t):
    """A smooth curve that never turns back through (time, value) keys."""
    n = len(keys)
    d = [(keys[i + 1][1] - keys[i][1]) / (keys[i + 1][0] - keys[i][0]) for i in range(n - 1)]
    m = [0.0] + [0.0 if d[i - 1] * d[i] <= 0 else 2 * d[i - 1] * d[i] / (d[i - 1] + d[i]) for i in range(1, n - 1)] + [0.0]
    for i in range(n - 1):
        if t <= keys[i + 1][0] or i == n - 2:
            h = keys[i + 1][0] - keys[i][0]
            u = min(1.0, max(0.0, (t - keys[i][0]) / h))
            return ((2 * u ** 3 - 3 * u * u + 1) * keys[i][1] + (u ** 3 - 2 * u * u + u) * h * m[i]
                    + (3 * u * u - 2 * u ** 3) * keys[i + 1][1] + (u ** 3 - u * u) * h * m[i + 1])


def slide_spec(t):
    k = 1.5 * (1 - math.cos(2 * math.pi * t))
    return dict(BELLY, head=(64 + 0.4 * k, 0, 0), r=(86, -k, -45), l=(86, -k, -45))


def move_slide(st, t):
    st.off_ice(slide_spec(t))


def lean_spec(st, t):
    k = 1.5 * (1 - math.cos(2 * math.pi * t))
    s = dict(BELLY, body=(0, 3, LEAN_ROLL), neck=(0, 7, -4), head=(64 + 0.4 * k, 12, -6),
             r=(80, 0, -45), l=(92, -16 - k, -45),
             fr=(82, 0.085, 0.03, -16, 0), fl=(82, 0.085, 0.03, 16, 0))
    at, _ = st.ground(s)
    st.flipper_to(s, "r", GROUND + 0.02 + 0.01 * k, at)
    return s, at


def move_right(st, t):
    st.put(*lean_spec(st, t))


def move_left(st, t):
    s, at = lean_spec(st, t)
    st.put(mirrored(s), at)


def straighter():
    """How many degrees nearer its body this kind's flippers hang at rest than the first's."""
    if MAP is None:
        return 0
    lean = lambda h, t: math.degrees(math.atan2(t.x - h.x, h.z - t.z))
    (h, t, _), (h0, t0, _) = BONES["flipper_r"], FIRST["bones"]["flipper_r"]
    return max(0.0, lean(plain(*h0), plain(*t0)) - lean(P(*h), P(*t)))


def move_tuck(st, t):
    k = wave(t)
    st.ground(dict(BELLY, head=(58 + 0.5 * k, 0, 0), reach=(0, 0.10, 0.02), nape=(0.24, -0.09, -23),
                   r=(4 + straighter(), 0, 0, 0, 0.056, 0), l=(4 + straighter(), 0, 0, 0, 0.056, 0),
                   fr=(90 + k, 0.06, 0.03, -20, -0.035), fl=(90 + k, 0.06, 0.03, -20, -0.035)))


def move_brake(st, t):
    shake, side = wave(t, 2), wave(t)
    s = dict(BELLY, body=(6 + 0.4 * shake, 0, 1.2 * side), neck=(2, 0, 0), head=(64 + 0.8 * shake, 0, 0),
             r=(84, 62, -45, 0.0), l=(84, 62, -45, 0.0))
    for f in ("fr", "fl"):
        s[f] = (14, 0.0, 0.02, 0, 0)
    at, _ = st.ground(s)
    down = 62
    if MAP is not None:     # long flippers point down less, until they dig in as far as the first's
        for tag in "rl":
            if st.low(st.put(s, at), "flipper_" + tag) < GROUND - 0.02:
                st.flipper_to(s, tag, GROUND - 0.02, at, 0.0, 62.0)
        down = min(s["r"][1], s["l"][1])
    for tag in "rl":
        lo, hi = 0.0, 0.25
        for _ in range(12):
            mid = (lo + hi) / 2
            s[tag] = (84, down, -45, mid)
            if st.low(st.put(s, at), "flipper_" + tag) > GROUND - 0.02:
                lo = mid
            else:
                hi = mid
        if t == 0:
            print(f"BRAKE flipper_{tag} reaches {lo:.3f} m further")
        lo, hi = -0.05, 0.40
        for _ in range(12):
            mid = (lo + hi) / 2
            s["f" + tag] = (14, mid, 0.02, 0, 0)
            if st.low(st.put(s, at), "foot_" + tag) > GROUND + 0.001:
                lo = mid
            else:
                hi = mid
        s["f" + tag] = (14, lo, 0.02, 0, 0)
    st.put(s, at)


ALL = ("torso", "foot_r", "foot_l", "flipper_r", "flipper_l", "beak")


def sit_spec(t):
    w, k = wave(t), math.cos(2 * math.pi * t)
    return dict(SIT, root=24 + 1.2 * k, body=(0, 3.5 * w, 0), neck=(-3, -1.5 * w, 0), head=(-6, -2 * w, 0),
                r=(80 + 7 * w, 12, -30), l=(80 - 7 * w, 12, -30),
                fr=(-20 - 4 * w, 0.17, 0.06, 6, 0), fl=(-20 + 4 * w, 0.17, 0.06, 6, 0))


def move_sit(st, t):
    st.ground(sit_spec(t), ALL)


def move_sit_air(st, t):
    at, _ = st.ground(sit_spec(0), ALL)
    w = wave(t)
    s = dict(sit_spec(0), r=(89 + 5 * w, 4, -30), l=(89 + 5 * w, 4, -30), body=(0, 1.5 * wave(t), 0),
             fr=(-34 - 4 * w, 0.19, 0.09, 10, 0), fl=(-34 + 4 * w, 0.19, 0.09, 10, 0))
    st.put(s, at)


def move_spin_out(st, t):
    e = inout(t, 0.14, 0.74)
    start = math.exp(-((t - 0.12) / 0.07) ** 2)
    a = 2 * math.pi * 3 * t
    s = dict(BELLY, body=(7 * start * e, 4 * e * math.sin(a), 11 * e * math.sin(a)),
             neck=(5 * e * math.cos(a), 9 * e * math.sin(a), 0),
             head=(64 + e * (9 * start - 8 + 8 * math.cos(a)), 15 * e * math.sin(a), 12 * e * math.cos(a)),
             r=(86 + 26 * e * math.cos(a), e * (4 + 28 * math.sin(a)), -45),
             l=(86 - 26 * e * math.cos(a), e * (4 - 28 * math.sin(a)), -45),
             fr=(82 - e * (18 + 26 * math.sin(a * 1.0)), 0.085, 0.03, 18 * e, 0),
             fl=(82 - e * (18 - 26 * math.sin(a * 1.0)), 0.085, 0.03, 18 * e, 0))
    st.off_ice(s, 0.0)


def upright(st, s, world, steps):
    """Pose the upper body from a spec, then the body and each foot by where they go."""
    set_pose(st.rig, pose_of(st.rig, s))
    put_bone(st.rig, "body", world)
    for tag, (d, q) in steps.items():
        ankle = st.rig.data.bones["foot_" + tag].head_local.copy()
        a, z = st.b.parts["foot_" + tag][:2]
        low = min((q @ (st.b.v[i] - ankle) + ankle + d).z for i in range(a, z))
        d = d + Vector((0, 0, max(0.0, GROUND - low)))
        put_bone(st.rig, "foot_" + tag, Matrix.Translation(d) @ turn_about(ankle, q))


def move_spin_out_stand(st, t):
    e = inout(t, 0.14, 0.74)
    start = math.exp(-((t - 0.12) / 0.07) ** 2)
    a = 2 * math.pi * 3 * t
    s = dict(STAND, neck=(5 * e * math.cos(a) + 6 * start * e, 6 * e * math.sin(a), 0),
             head=(8 * e * math.cos(a) + 8 * start * e, 10 * e * math.sin(a), 0),
             r=(28 + e * (48 + 20 * math.sin(a)), e * 32 * math.cos(a), -20 * e),
             l=(28 + e * (48 - 20 * math.sin(a)), -e * 32 * math.cos(a), -20 * e))
    world = (Matrix.Translation((0.035 * e * math.sin(a), 0, -0.035 * e))
             @ turn_about(P(0, 0, 405), rx(7 * e * math.cos(a)) @ ry(8 * e * math.sin(a))))
    steps = {}
    for tag, side in (("r", 1), ("l", -1)):
        kick = e * max(0.0, -side * math.sin(a))
        steps[tag] = (Vector((side * 0.02 * kick, 0.09 * kick, 0.085 * kick)), rx(26 * kick))
    upright(st, s, world, steps)


def move_cheer_slide(st, t):
    pump = math.sin(2 * math.pi * t) ** 2
    k = smooth(0, 0.12, t) * (1 - smooth(0.88, 1, t))
    s = dict(BELLY, body=(0, 0, -5 * pump), head=(64 - 5 * k * pump, 4 * k * wave(t, 2), 0),
             r=(86 + 36 * pump, -10 * pump, -45), l=(86, -4 * pump, -45))
    st.off_ice(s, 0.0)


def move_cheer_stand(st, t):
    up = min(1.0, max(0.0, (t - 0.22) / 0.50))
    hop = 4 * up * (1 - up)
    squash = math.exp(-((t - 0.13) / 0.06) ** 2) + math.exp(-((t - 0.82) / 0.06) ** 2)
    squash *= smooth(0, 0.08, t) * (1 - smooth(0.93, 1, t))
    e = inout(t, 0.30, 0.72)
    s = dict(STAND, neck=(3 * e, 0, 0), head=(6 * e, 0, 0))
    out = 28 + e * (66 + 17 * wave(t, 3))
    s["r"] = s["l"] = (out, 8 * e, -25 * e)
    world = Matrix.Translation((0, 0, 0.20 * hop - 0.035 * squash))
    steps = {tag: (Vector((0, 0, 0.20 * hop)), rx(-22 * hop)) for tag in "rl"}
    upright(st, s, world, steps)


def move_trick_1(st, t):
    c = inout(t, 0.26, 0.70)
    turn = -360 * smooth(0.04, 0.96, t)
    ball = dict(AIR, nape=(0.0, 0.0, 0), tail=(0, 0.0, 0.0), neck=(-5, 0, 0), head=(-7, 0, 0), reach=(0, 0, 0),
                r=(60, 60, 0), l=(60, 60, 0), fr=(-84, 0.40, 0.21, 0, 0.07), fl=(-84, 0.40, 0.21, 0, 0.07))
    s = mixed(AIR, ball, c)
    s["body"] = (turn, 0, 0)
    pts = st.put(s)
    pose = pose_of(st.rig, s)
    for tag, side in (("r", 1), ("l", -1)):
        # the outermost toe, a little outside it
        a, z = st.b.parts["foot_" + tag][:2]
        toe = max(range(a, z), key=lambda i: st.b.v[i].x * side)
        centre = sum((pts[i] for i in range(a, z)), Vector()) / (z - a)
        target = pts[toe] + (pts[toe] - centre).normalized() * 0.035
        q, d = st.aim(tag, target, 0.16)
        own, shift = pose["flipper_" + tag]
        pose["flipper_" + tag] = (own.slerp(q, c), shift.lerp(d, c))
    set_pose(st.rig, pose)
    mid = st.middle(posed(st.body))
    set_pose(st.rig, pose, -mid)


def move_trick_2(st, t):
    c = inout(t, 0.25, 0.75)
    s = mixed(AIR, dict(AIR, head=(54, 0, 0), r=(112, 0, -45), l=(70, 0, -45),
                        fr=(60, 0.085, 0.03, 26, 0), fl=(88, 0.085, 0.03, 26, 0)), c)
    s["body"] = (0, 0, 360 * smooth(0.04, 0.96, t))
    st.air(s)


def move_trick_3(st, t):
    star = smooth(0.0, 0.24, t) * (1 - smooth(0.40, 0.58, t))
    clap = smooth(0.40, 0.60, t) * (1 - smooth(0.76, 1.0, t))
    pat = clap * (1 - 0.35 * math.exp(-((t - 0.68) / 0.035) ** 2))
    s = mixed(AIR, dict(AIR, body=(8, 0, 0), head=(66, 0, 0), r=(122, -10, -45), l=(122, -10, -45),
                        fr=(74, 0.085, 0.03, 48, 0.02), fl=(74, 0.085, 0.03, 48, 0.02)), star)
    s = mixed(s, dict(AIR, body=(-6, 0, 0), head=(54, 0, 0), r=(88, 125, -60, 0.16, 0.03, 0.25), l=(88, 125, -60, 0.16, 0.03, 0.25),
                      fr=(60, 0.085, 0.03, 0, 0), fl=(60, 0.085, 0.03, 0, 0)), pat)
    st.air(s)


def move_tumble(st, t):
    up = UPRIGHT_FRAME / 22
    turn = rise([(0, 0), (0.10, 16), (up - 0.09, 338), (up, 360), (up + 0.10, 376), (1, 450)], t)
    ball = math.exp(-((t - 0.30) / 0.16) ** 4)
    fly = ball * (0.5 - 0.5 * math.cos(2 * math.pi * 3 * t))
    curled = dict(STAND, neck=(-3, 0, 0), head=(-5, 0, 0), r=(50, 25, -15), l=(50, 25, -15),
                  fr=(-8, 0.06, 0.03, 0, 0), fl=(-8, 0.06, 0.03, 0, 0))
    teeter = dict(STAND, r=(88, 0, -30), l=(88, 0, -30))
    rolled = dict(STAND, neck=(-5, 0, 0), head=(-7, 0, 0), r=(74, 20, -30), l=(74, 20, -30),
                  fr=(-30, 0.14, 0.06, 8, 0), fl=(-30, 0.14, 0.06, 8, 0))
    flung = dict(rolled, r=(108, 10, -45), l=(96, 35, -45), fr=(-58, 0.16, 0.08, 30, 0.02), fl=(-12, 0.12, 0.05, 30, 0.02))
    s = mixed(mixed(curled, rolled, ball), mixed(curled, flung, ball), fly)
    s = mixed(s, teeter, smooth(up - 0.14, up, t))
    s = mixed(s, BELLY, smooth(up + 0.03, 1, t))
    s["root"] = -turn
    st.ground(s, ALL)


# name: (frames, pose, does it loop). make_moves() keys them after the older clips.
MOVES = {
    "slide": (24, move_slide, True), "slide_left": (24, move_left, True), "slide_right": (24, move_right, True),
    "tuck": (20, move_tuck, True), "brake": (12, move_brake, True),
    "butt_slide": (24, move_sit, True), "butt_air": (24, move_sit_air, True),
    "spin_out": (32, move_spin_out, False), "spin_out_stand": (32, move_spin_out_stand, False),
    "cheer_slide": (20, move_cheer_slide, False), "cheer_stand": (20, move_cheer_stand, False),
    "trick_1": (17, move_trick_1, True), "trick_2": (17, move_trick_2, True), "trick_3": (17, move_trick_3, True),
    "tumble": (22, move_tumble, False),
}


def clear_the_ice(st, act, frames):
    """Between two keys a fast roll can dip: raise the keys beside each dip, but not the last."""
    root = st.rig.data.bones["root"]
    up = root.matrix_local.to_quaternion().inverted() @ Vector((0, 0, 1))
    axis = max(range(3), key=lambda i: abs(up[i]))
    curve = next(c for c in act.fcurves if c.data_path == 'pose.bones["root"].location' and c.array_index == axis)
    for _ in range(12):
        lift = [0.0] * (frames + 1)
        for q in range(frames * 4):
            bpy.context.scene.frame_set(q // 4, subframe=(q % 4) / 4)
            bpy.context.view_layer.update()
            dip = GROUND - 0.006 - st.low(posed(st.body), *ALL)
            for k in {q // 4, (q + 3) // 4}:
                if dip > 0 and 0 < k < frames and k != UPRIGHT_FRAME:
                    lift[k] = max(lift[k], dip)
        if not any(lift):
            break
        for k, v in enumerate(lift):
            curve.keyframe_points[k].co.y += v * up[axis]
        curve.update()


def make_moves(rig, body, b):
    """Everything keyed frame by frame: walk and run, then MOVES."""
    st = Stage(rig, body, b)
    jobs = [(n, g["frames"], (lambda k, g=g: gait_pose(rig, b, g, k))) for n, g in GAITS.items()]
    for n, (frames, move, loop) in MOVES.items():
        jobs.append((n, frames, (lambda k, f=frames, m=move, o=loop: m(st, (k % f if o else k) / f))))
    for name, frames, pose in jobs:
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        last = {}
        for k in range(frames + 1):
            rig.animation_data.action = None
            pose(k)
            rig.animation_data.action = act
            for pb in (rig.pose.bones[n] for n in CLIP_BONES):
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
        if name == "tumble":
            clear_the_ice(st, act, frames)
        if name in GAITS:
            print(f"SPEED {name}: {frames / 24:.3f} s, {GAITS[name]['speed']:.3f} m/s")
    rig.animation_data.action = None
    set_pose(rig, {})


# ------------------------------------------------------------------ checks

OPEN = {("hat", "crown"), ("goggles", "lens"), ("jumper", "torso"), ("jumper", "sleeve_r"), ("jumper", "sleeve_l")}
HEAD_WEAR = ("hat", "goggles", "earmuffs")
BODY_WEAR = ("scarf", "jumper", "cape")
IN_AIR = ("trick_1", "trick_2", "trick_3", "butt_air", "flip")


def part_tree(pts, b, part):
    _, _, f0, f1 = b.parts[part]
    return BVHTree.FromPolygons(pts, [tuple(b.f[i]) for i in range(f0, f1)])


def is_inside(tr, p):
    """By counting crossings, so only for closed shells; two directions must agree."""
    for d in (Vector((0.137, 0.291, 0.947)), Vector((-0.643, 0.551, -0.532))):
        d, n, o = d.normalized(), 0, p.copy()
        while n < 60:
            hit = tr.ray_cast(o, d)
            if hit[0] is None:
                break
            n, o = n + 1, hit[0] + d * 1e-5
        if n % 2 == 0:
            return False
    return True


def sunk(tr, p, closed):
    """How far p is inside a shell, in millimetres (0 if it is outside). An open shell can only
    be judged close to its surface, so nothing deeper than 80 mm is counted."""
    co, n, _, d = tr.find_nearest(p)
    if closed:
        return d * 1000 if is_inside(tr, p) else 0.0
    return d * 1000 if (p - co).dot(n) < 0 and d < 0.08 else 0.0


def meeting(pa, a, name_a, part_a, pb, b, name_b, part_b):
    """(crossing triangle pairs, deepest point in mm) of two parts."""
    ta, tb = part_tree(pa, a, part_a), part_tree(pb, b, part_b)
    pairs = len(ta.overlap(tb))
    if not pairs:
        return 0, 0.0
    deep = max((sunk(tb, pa[i], (name_b, part_b) not in OPEN) for i in range(*a.parts[part_a][:2])), default=0)
    deep = max(deep, max((sunk(ta, pb[i], (name_a, part_a) not in OPEN) for i in range(*b.parts[part_b][:2])), default=0))
    return pairs, deep


def at_frame(rig, clip, k):
    rig.animation_data.action = bpy.data.actions[clip]
    bpy.context.scene.frame_set(int(k), subframe=k - int(k))
    bpy.context.view_layer.update()


def bones_at(rig, clip, k):
    at_frame(rig, clip, k)
    return {pb.name: (pb.rotation_quaternion.copy(), pb.location.copy()) for pb in rig.pose.bones}


def use_bones(rig, bones):
    rig.animation_data.action = None
    for pb in rig.pose.bones:
        pb.rotation_quaternion, pb.location = bones[pb.name]
    bpy.context.view_layer.update()


def halfway(a, b, godot):
    """Half of each pose. Godot's mixer multiplies half of one turn from rest by half of the other."""
    out = {}
    for n in a:
        (qa, la), (qb, lb) = a[n], b[n]
        if qa.w < 0:
            qa = -qa
        if qb.w < 0:
            qb = -qb
        q = Quaternion().slerp(qa, 0.5) @ Quaternion().slerp(qb, 0.5) if godot else qa.slerp(qb, 0.5)
        out[n] = (q, (la + lb) / 2)
    return out


def apart(a, b):
    """The furthest any bone differs: (degrees, millimetres)."""
    turn = max(math.degrees(2 * math.acos(min(1.0, abs(a[n][0].normalized().dot(b[n][0].normalized()))))) for n in a)
    return turn, max((a[n][1] - b[n][1]).length for n in a) * 1000


def check(rig, objs, builds):
    body, bb = objs["penguin"], builds["penguin"]
    parts = ("torso", "foot_r", "foot_l", "flipper_r", "flipper_l", "beak")
    lows = lambda pts: {p: min(pts[i].z for i in range(*bb.parts[p][:2])) - GROUND for p in parts}
    length = {**{n: g["frames"] for n, g in GAITS.items()}, **{n: m[0] for n, m in MOVES.items()}}

    # ---- loops and joins
    start = {n: bones_at(rig, n, 0) for n in length}
    start["stand"] = bones_at(rig, "stand", 1)
    for n, f in length.items():
        end = bones_at(rig, n, f)
        loops = n in GAITS or MOVES[n][2]
        want = [n] if loops else []
        if n in ("spin_out", "cheer_slide"):
            want, first = ["slide"], "slide"
        elif n in ("spin_out_stand", "cheer_stand"):
            want, first = ["stand"], "stand"
        else:
            first = None
            if n == "tumble":
                want = ["slide"]
        text = ", ".join("end from the start of %s %.3f deg %.3f mm" % ((w,) + apart(end, start[w])) for w in want)
        if first:
            text += ", start from the start of %s %.3f deg %.3f mm" % ((first,) + apart(start[n], start[first]))
        if n in ("trick_2", "trick_3"):
            text += ", start from trick_1's %.3f deg %.3f mm" % apart(start[n], start["trick_1"])
        print(f"JOIN {n} ({f} frames, {f / 24:.3f} s): {text}")

    # ---- ground, quarter frames
    for n, f in length.items():
        low, high, mids = 9.0, -9.0, []
        worst = {p: 9.0 for p in parts}
        for q in range(f * 4 + 1):
            at_frame(rig, n, q / 4)
            pts = posed(body)
            l = lows(pts)
            m = min(l.values())
            low, high = min(low, m), max(high, m)
            for p in parts:
                worst[p] = min(worst[p], l[p])
            a, z = bb.parts["torso"][:2]
            mids.append(sum((pts[i] for i in range(a, z)), Vector()) / (z - a))
        span = [max(m[k] for m in mids) - min(m[k] for m in mids) for k in range(3)]
        print(f"GROUND {n}: lowest point {low * 1000:.1f}..{high * 1000:.1f} mm over the ground; "
              + ", ".join(f"{p} {v * 1000:.0f}" for p, v in worst.items())
              + f"; torso middle moves {span[0] * 1000:.0f}, {span[1] * 1000:.0f}, {span[2] * 1000:.0f} mm, "
              f"at {tuple(round(c, 3) for c in mids[0])}")

    # ---- left and right
    pairs = {}
    for i, v in enumerate(bb.v):
        pairs.setdefault((round(v.x, 4), round(v.y, 4), round(v.z, 4)), []).append(i)
    twin = []
    for i, v in enumerate(bb.v):
        near = pairs.get((round(-v.x, 4) + 0.0, round(v.y, 4), round(v.z, 4)))
        if near:
            twin.append((i, near[0]))
    off = 0.0
    for k in range(0, 24, 3):
        at_frame(rig, "slide_left", k)
        left = posed(body)
        at_frame(rig, "slide_right", k)
        right = posed(body)
        for i, j in twin:
            p = left[j]
            off = max(off, (right[i] - Vector((-p.x, p.y, p.z))).length)
    print(f"MIRROR {len(twin)} of {len(bb.v)} points have a twin; left and right differ by at most {off * 1000:.3f} mm")

    # ---- blends, halfway
    for a, ka, b_, kb in (("slide", 0, "slide_left", 0), ("slide", 0, "slide_right", 0), ("slide", 6, "tuck", 5), ("slide", 0, "brake", 0),
                          ("trick_1", 0, "slide", 0), ("trick_1", 0, "butt_air", 0), ("trick_1", 0, "stand", 1),
                          ("butt_slide", 0, "butt_air", 0), ("butt_slide", 0, "tumble", 0), ("run", 2, "tumble", 0),
                          ("stand", 1, "tumble", 0), ("trick_1", 0, "tumble", 0), ("tumble", UPRIGHT_FRAME, "stand", 1),
                          ("butt_slide", 0, "stand", 1), ("slide", 0, "butt_slide", 0)):
        A, B = bones_at(rig, a, ka), bones_at(rig, b_, kb)
        out = []
        for godot in (False, True):
            use_bones(rig, halfway(A, B, godot))
            pts = posed(body)
            l = lows(pts)
            m = min(l, key=l.get)
            out.append((l[m] * 1000, m, pts))
        gap = max((x - y).length for x, y in zip(out[0][2], out[1][2])) * 1000
        print(f"HALF {a} {ka} + {b_} {kb}: lowest {out[1][0]:.0f} mm ({out[1][1]}), plain blend {out[0][0]:.0f} mm "
              f"({out[0][1]}), the two ways differ by up to {gap:.0f} mm")

    # ---- shape and clipping at chosen frames
    stops = [("stand", 1), ("slide", 0), ("slide", 12), ("slide_left", 0), ("slide_right", 0), ("slide_right", 12),
             ("tuck", 5), ("brake", 3), ("butt_slide", 6), ("butt_slide", 18), ("butt_air", 6)]
    stops += [("spin_out", k) for k in (4, 8, 12, 16, 20)] + [("spin_out_stand", k) for k in (4, 8, 12, 16, 20)]
    stops += [("cheer_slide", 5), ("cheer_slide", 15), ("cheer_stand", 8), ("cheer_stand", 12)]
    stops += [("trick_1", k) for k in (3, 6, 9, 12)] + [("trick_2", k) for k in (4, 8, 12)]
    stops += [("trick_3", k) for k in (0, 5, 10, 12)] + [("tumble", k) for k in (0, 4, 6, 8, 11, 14, 18)]
    for clip, k in stops:
        at_frame(rig, clip, k)
        pts = {n: posed(o) for n, o in objs.items()}
        bp = pts["penguin"]
        torso = part_tree(bp, bb, "torso")
        print(f"CLIP {clip} {k}")
        f0, f1 = bb.parts["torso"][2:]

        def area(P_, q):
            return sum(((P_[q[j]] - P_[q[0]]).cross(P_[q[j + 1]] - P_[q[0]]) for j in range(1, len(q) - 1)), Vector()).length
        small = min(area(bp, bb.f[i]) / max(area(bb.v, bb.f[i]), 1e-9) for i in range(f0, f1))
        ankles = []
        for p in ("foot_r", "foot_l"):
            e = bb.parts[p][1] - 1
            ankles.append((1 if is_inside(torso, bp[e]) else -1) * torso.find_nearest(bp[e])[3] * 1000)
        print(f"  smallest torso face {small:.2f} of rest; ankles inside by {ankles[0]:.0f}, {ankles[1]:.0f} mm")
        for tag in "rl":
            v0, v1 = bb.parts["flipper_" + tag][:2]
            into = max(sunk(torso, bp[i], True) for i in range(v0 + 40, v1))
            if into > 0:
                print(f"  flipper_{tag} into the body, from the fifth ring out: {into:.0f} mm")
            fl = part_tree(bp, bb, "flipper_" + tag)
            if clip == "trick_1":
                gap = min(part_tree(bp, bb, "foot_" + tag).find_nearest(bp[i])[3] for i in range(v0 + 60, v1))
                print(f"  flipper_{tag} is {gap * 1000:.0f} mm from its foot")
            if clip == "trick_3":
                print(f"  flipper_{tag} tip at x {bp[v1 - 1].x:.3f}")
            for foot in ("foot_r", "foot_l"):
                a, z = bb.parts[foot][:2]
                fo = part_tree(bp, bb, foot)
                if fl.overlap(fo):
                    print(f"  flipper_{tag} and {foot} touch, {max(sunk(fo, bp[i], True) for i in range(v0, v1)):.0f} mm deep")
            for name, b in builds.items():
                if name == "penguin":
                    continue
                for part in b.parts:
                    if part.startswith("sleeve") or (name, part) == ("jumper", "torso"):
                        continue
                    hits = fl.overlap(part_tree(pts[name], b, part))
                    if not hits:
                        continue
                    ring = max((bb.f[bb.parts["flipper_" + tag][2] + x][0] - v0) // 10 for x, _ in hits)
                    if name in ("scarf", "cape") and part in ("wrap", "band") and ring <= 2:
                        continue        # resting on the shoulder, as before
                    tr = part_tree(pts[name], b, part)
                    deep = max(sunk(tr, bp[i], (name, part) not in OPEN) for i in range(v0, v1))
                    print(f"  {name}/{part} crosses flipper_{tag}: {len(hits)} pairs, out to ring {ring} of 8, flipper {deep:.0f} mm in")
            jb, ju = builds["jumper"], pts["jumper"]
            g0, s0 = jb.parts["sleeve_" + tag][2], jb.parts["sleeve_" + tag][0]
            hits = part_tree(ju, jb, "sleeve_" + tag).overlap(part_tree(ju, jb, "torso"))
            ring = max(((jb.f[g0 + x][0] - s0) // 10 for x, _ in hits), default=-1)
            if ring > 4:
                print(f"  sleeve_{tag} crosses the jumper's body out to ring {ring} of 7")
        # bare skin through clothes
        tn = {}
        for i in range(f0, f1):
            q = bb.f[i]
            n = (bp[q[1]] - bp[q[0]]).cross(bp[q[2]] - bp[q[0]])
            for j in q:
                tn[j] = tn.get(j, Vector()) + n
        jt = part_tree(pts["jumper"], builds["jumper"], "torso")
        bare, near = 0, 99.0
        for i, n in tn.items():
            if 262 < sheet(bb.v[i])[2] < 400:
                hit = jt.ray_cast(bp[i], n.normalized(), 0.15)
                if hit[0] is None:
                    bare += 1
                else:
                    near = min(near, hit[3] * 1000)
        line = [f"jumper covers by {near:.0f} mm or more, {bare} bare"]
        for name, part in (("cape", "sheet"), ("scarf", "end_over"), ("scarf", "end_under"), ("goggles", "lens")):
            b = builds[name]
            tr = part_tree(pts[name], b, part)
            n = len(tr.overlap(torso))
            deep = max(sunk(torso, pts[name][i], True) for i in range(*b.parts[part][:2]))
            line.append(f"{name}/{part} crosses the skin {n} times, {deep:.0f} mm in")
        print("  " + "; ".join(line))
        for p in ("foot_r", "foot_l"):
            for name, part in (("cape", "sheet"), ("jumper", "torso"), ("scarf", "end_over")):
                hits = part_tree(bp, bb, p).overlap(part_tree(pts[name], builds[name], part))
                if hits:
                    print(f"  {p} crosses {name}/{part}: {len(hits)} pairs")
        if clip not in IN_AIR:
            wear = {n: min(p.z for p in pts[n]) - GROUND for n in builds if n != "penguin"}
            print("  clothes' lowest, mm over the ground: " + ", ".join(f"{n} {v * 1000:.0f}" for n, v in wear.items()))

    # ---- a head piece with a body piece
    for clip, k in (("stand", 1), ("slide", 0), ("slide_left", 0), ("slide_right", 0), ("tuck", 5), ("brake", 3), ("butt_slide", 6),
                    ("butt_air", 6), ("trick_1", 8), ("trick_2", 8), ("trick_3", 5), ("trick_3", 12), ("tumble", 6),
                    ("spin_out", 8), ("spin_out_stand", 8)):
        at_frame(rig, clip, k)
        pts = {n: posed(objs[n]) for n in HEAD_WEAR + BODY_WEAR}
        out = []
        for h in HEAD_WEAR:
            for w in BODY_WEAR:
                best = (0.0, 0, "")
                for hp in builds[h].parts:
                    for wp in builds[w].parts:
                        n, deep = meeting(pts[h], builds[h], h, hp, pts[w], builds[w], w, wp)
                        if n and (deep, n) > best[:2]:
                            best = (deep, n, f"{hp} in {wp}")
                out.append(f"{h}+{w} " + (f"{best[0]:.0f} mm ({best[2]}, {best[1]} pairs)" if best[1] else "clear"))
        print(f"PAIRS {clip} {k}: " + "; ".join(out))
    rig.animation_data.action = None
    bpy.context.scene.frame_set(1)
    set_pose(rig, {})


def drop_still_bones(path):
    """The exporter writes every bone into every clip. This takes out the ones the clips never
    move (cloth.gd's), and the data only they used."""
    data = open(path, "rb").read()
    size = struct.unpack_from("<I", data, 12)[0]
    g, blob = json.loads(data[20:20 + size]), data[28 + size:]
    ours = set(BONES) - set(CLIP_BONES)
    still = {i for i, n in enumerate(g["nodes"]) if n.get("name") in ours}
    used, gone = set(), 0
    for a in g["animations"]:
        keep = [c for c in a["channels"] if c["target"]["node"] not in still]
        gone += len(a["channels"]) - len(keep)
        samplers = sorted({c["sampler"] for c in keep})
        for c in keep:
            c["sampler"] = samplers.index(c["sampler"])
        a["samplers"] = [a["samplers"][k] for k in samplers]
        a["channels"] = keep
        used |= {x for k in a["samplers"] for x in (k["input"], k["output"])}
    for m in g["meshes"]:
        for p in m["primitives"]:
            used |= set(p["attributes"].values()) | {p["indices"]}
    used |= {k["inverseBindMatrices"] for k in g["skins"]}
    new = {old: k for k, old in enumerate(sorted(used))}
    g["accessors"] = [g["accessors"][k] for k in sorted(used)]
    for a in g["animations"]:
        for k in a["samplers"]:
            k["input"], k["output"] = new[k["input"]], new[k["output"]]
    for m in g["meshes"]:
        for p in m["primitives"]:
            p["attributes"] = {n: new[k] for n, k in p["attributes"].items()}
            p["indices"] = new[p["indices"]]
    for k in g["skins"]:
        k["inverseBindMatrices"] = new[k["inverseBindMatrices"]]
    views, out = {}, b""
    for holder in g["accessors"] + g["images"]:
        old = holder["bufferView"]
        if old not in views:
            v = dict(g["bufferViews"][old])
            at = v.get("byteOffset", 0)
            v["byteOffset"] = len(out)
            out += blob[at:at + v["byteLength"]]
            out += bytes(-len(out) % 4)
            views[old] = (len(views), v)
        holder["bufferView"] = views[old][0]
    g["bufferViews"] = [v for _, v in views.values()]
    g["buffers"] = [{"byteLength": len(out)}]
    head = json.dumps(g, separators=(",", ":")).encode()
    head += b" " * (-len(head) % 4)
    with open(path, "wb") as file:
        file.write(struct.pack("<III", 0x46546C67, 2, 28 + len(head) + len(out)))
        file.write(struct.pack("<II", len(head), 0x4E4F534A) + head + struct.pack("<II", len(out), 0x004E4942) + out)
    print(f"DROPPED {gone} unmoving channels; {len(data)} bytes down to {28 + len(head) + len(out)}")


def drop_pictures(path):
    """Takes the pictures out, so each kind's clothes don't bring another copy of their texture.
    The UVs and the materials' other settings stay."""
    data = open(path, "rb").read()
    size = struct.unpack_from("<I", data, 12)[0]
    g, blob = json.loads(data[20:20 + size]), data[28 + size:]
    for m in g["materials"]:
        m.get("pbrMetallicRoughness", {}).pop("baseColorTexture", None)
    for k in ("images", "textures", "samplers"):
        g.pop(k, None)
    views, out = {}, b""
    for a in g["accessors"]:
        old = a["bufferView"]
        if old not in views:
            v = dict(g["bufferViews"][old])
            at = v.get("byteOffset", 0)
            v["byteOffset"] = len(out)
            out += blob[at:at + v["byteLength"]]
            out += bytes(-len(out) % 4)
            views[old] = (len(views), v)
        a["bufferView"] = views[old][0]
    g["bufferViews"] = [v for _, v in views.values()]
    g["buffers"] = [{"byteLength": len(out)}]
    head = json.dumps(g, separators=(",", ":")).encode()
    head += b" " * (-len(head) % 4)
    with open(path, "wb") as file:
        file.write(struct.pack("<III", 0x46546C67, 2, 28 + len(head) + len(out)))
        file.write(struct.pack("<II", len(head), 0x4E4F534A) + head + struct.pack("<II", len(out), 0x004E4942) + out)
    print(f"NO PICTURES {len(data)} bytes down to {28 + len(head) + len(out)}")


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
    for name in KIND.get("crests", {}):
        b = build_crest(name)
        builds[name] = b
        objs[name] = make_object(b, mats["penguin"], rig)
        print("TRIS", name, sum(len(f) - 2 for f in b.f))
    blend_shoulders(objs["penguin"], builds["penguin"])
    print_chains()
    print_kind()
    # the first's clips stay as approved; the other kinds' are placed by the skin as it really is
    draft = build_body(MAP is None)
    draft.name = "draft"
    draft_ob = make_object(draft, mats["penguin"], rig)
    make_clips(rig, draft_ob, draft.parts["torso"])
    sys.path.insert(0, HERE); import penguin_zap; penguin_zap.add(globals(), rig)
    sys.path.insert(0, HERE); import penguin_ride; penguin_ride.add(globals())
    make_moves(rig, draft_ob, draft)
    draft_mesh = draft_ob.data
    bpy.data.objects.remove(draft_ob)
    bpy.data.meshes.remove(draft_mesh)
    if "--check" in sys.argv:
        check(rig, objs, builds)
    if "--measure" in sys.argv:
        sys.path.insert(0, HERE)
        import penguin_measure
        penguin_measure.run(sys.modules["__main__"], rig, objs, builds)
    out = GLB_DIR
    os.makedirs(out, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, FILE + ".blend"))
    bpy.ops.export_scene.gltf(filepath=os.path.join(out, FILE + ".glb"), export_format="GLB",
                              export_animations=True, export_animation_mode="ACTIONS",
                              export_force_sampling=True, export_optimize_animation_size=False,
                              export_def_bones=False, export_yup=True, export_image_format="AUTO")
    drop_still_bones(os.path.join(out, FILE + ".glb"))
    if MAP is not None:
        drop_pictures(os.path.join(out, FILE + ".glb"))
    print("BUILT")


main()
