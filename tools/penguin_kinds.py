"""The other kinds of penguin, as drawn in art/concepts/18_penguin_kinds.jpg (approved by the user,
2026-12-01), at the sizes of the brief. build_penguin.py builds them (--kind=emperor and so on) and
make_penguin_kinds.py paints their textures.

Everything in KINDS and the markings is in the sheet's own pixels, with the picture 2000 wide, which
is the size build_penguin.py's numbers are: x out from a penguin's middle, f forward, y DOWN, and
every foot at 522. "size" then makes the whole penguin bigger or smaller, evenly, about the ground,
and "broad" makes it a little wider and deeper. Neither touches the paint, which is worked out before them.

fit() makes build_penguin.py's one map from the first penguin's sheet to the kind's body, so that the
clothes, bones and cloth.gd's capsules all follow, and turns the rest of a kind's numbers into
build_penguin.py's values.

Colours are sRGB, 0 to 255. A row of five is one for each of SHADES; a single one is the same in all
five. Only the dark body areas have rows. The first of each row is the sheet's.
"""
import math
import numpy as np

# The order of looks.gd's COLOURS
SHADES = ["", "blue_1", "blue_2", "green_1", "teal_1"]

# ---- the painted colours

CHARCOAL = [(84, 77, 82), (70, 81, 100), (61, 82, 113), (68, 89, 81), (56, 89, 98)]     # the first penguin's
COLOURS = {
    "emperor": {
        "back": [(107, 109, 121), (89, 110, 142), (78, 111, 159), (87, 121, 115), (72, 121, 140)],
        "head": [(29, 29, 31), (24, 31, 42), (21, 32, 49), (23, 36, 31), (18, 36, 41)],
        "belly": (243, 230, 208), "orange": (250, 150, 44), "gold": (253, 190, 74), "pale": (250, 216, 136),
        "foot": (84, 77, 83), "beak": (86, 78, 92), "under": (46, 41, 44), "coral": (238, 122, 112),
        "eye": (30, 30, 32), "glint": (74, 74, 78),
    },
    "magellanic": {
        "back": CHARCOAL, "belly": (246, 236, 219), "white": (248, 242, 233), "pink": (240, 164, 178),
        "foot": (100, 93, 99), "beak": (60, 60, 62), "under": (104, 104, 104),
        "eye": (20, 20, 22), "glint": (66, 66, 69),
    },
    "macaroni": {
        "back": CHARCOAL, "belly": (247, 242, 233),
        "foot": (238, 150, 168), "beak": (206, 108, 52), "under": (194, 96, 44),
        "eye": (70, 8, 14), "glint": (122, 52, 58),
        "crest": (252, 172, 56), "crest_tip": (240, 150, 40),
    },
    "chinstrap": {
        "back": [(30, 29, 31), (25, 31, 42), (21, 32, 50), (23, 36, 31), (18, 36, 41)],
        "belly": (248, 246, 243), "line": (48, 44, 46),
        "foot": (238, 152, 170), "beak": (40, 39, 42), "under": (34, 33, 35),
        "eye": (36, 32, 33), "glint": (80, 74, 75),
    },
}

# ---- as ice: each area from its foot (0) to its top (1). As in make_penguin_ice.py, all well under
# white, and red < green < blue. The marks keep blues of their own, so they still read.
ICE_DARK = [(0.0, (50, 120, 196)), (0.30, (64, 144, 214)), (0.58, (66, 148, 216)), (0.74, (46, 122, 198)), (1.0, (72, 148, 214))]
ICE_PALE = [(0.0, (116, 172, 220)), (0.30, (124, 180, 224)), (0.60, (130, 186, 227)), (1.0, (142, 196, 232))]


def _one(c):
    return [(0.0, c), (1.0, c)]


ICE = {
    "back": ICE_DARK, "head": [(0.0, (28, 84, 162)), (1.0, (36, 96, 176))], "belly": ICE_PALE,
    "white": _one((148, 200, 233)), "line": _one((22, 74, 150)), "pink": _one((96, 176, 226)),
    "orange": _one((60, 176, 206)), "gold": _one((88, 192, 214)), "pale": _one((120, 202, 226)),
    "foot": _one((72, 166, 214)), "beak": _one((56, 152, 206)), "under": _one((42, 124, 190)), "coral": _one((124, 200, 228)),
    "eye": _one((12, 26, 66)), "glint": _one((150, 190, 226)),
    "crest": _one((100, 204, 222)), "crest_tip": _one((78, 184, 214)),
}
# the chinstrap is nearly all black, so its ice is deeper than ours
ICE_OF = {"chinstrap": {"back": [(0.0, (30, 88, 168)), (0.5, (40, 108, 188)), (1.0, (44, 112, 190))]}}
ICE_FROST = (150, 208, 244)
ICE_FROSTS = [(1.0, 0.50, 0.24, 0.13, 0.26), (0.62, 0.86, 0.22, 0.09, 0.22)]

# ---- the shapes, from the top row
#   number    its id in a look; ours is 0
#   tall      its height beside ours (437); size comes from this and its crown
#   broad     wider and deeper than drawn
#   heights   (y on the first, y on this one): the same places on the body
#   half      (y, half the body's width), as drawn, the flippers left out
#   bottom    the first's own outline up to y 443, where this one's is another shape
#   flipper   its shoulder and its tip (x, y), and how thick it is beside ours
#   feet      how big they are beside ours
#   eye       (x, y, half its width as drawn, half its height)
#   beak      rings: (how far off the face, half width, up, down, y), then its tip (off the face, y)


def _beak(w, up, dn, y, length, tip):
    """Short cheeks beside a narrow ridge that comes down to the tip, as all four are drawn: rings of (how
    far off the face, half width, up, down, y)."""
    rings = []
    for off, a, b, c, drop in ((-12, 1.0, 1.0, 1.0, 0.0), (3, 0.96, 0.92, 0.93, 0.0), (0.30, 0.56, 0.80, 0.74, 0.10),
                               (0.62, 0.31, 0.60, 0.34, 0.45), (0.88, 0.17, 0.32, 0.14, 0.80)):
        rings.append((off if abs(off) > 1 else off * length, w * a, up * b, dn * c, y + (tip - y) * drop))
    return rings


KINDS = {
    "emperor": {
        "number": 1, "tall": 1.20, "broad": 1.0, "crown": 39.0,
        "heights": [(522, 522), (505, 505), (488, 490.5), (440, 441), (410, 409), (340, 322), (262, 222), (225, 170),
                    (201, 141), (170, 112), (85, 39)],
        "half": [(44, 26), (52, 42), (60, 51.2), (68, 57.5), (76, 62), (84, 65.2), (92, 68), (100, 71), (108, 73),
                 (124, 75.8), (140, 78.5), (156, 81.2), (172, 84.5), (188, 89.5), (204, 94.5), (222, 99), (240, 102.5),
                 (265, 106.5), (300, 110.5), (340, 112.8), (380, 112.3), (396, 110.5), (412, 107.8), (428, 103.5),
                 (444, 98), (460, 90.8), (472, 85.5), (480, 81), (486, 76), (489, 70)],
        "bottom": [(0, 489), (40, 488.6), (66, 486.8), (80, 482), (90, 473), (98, 461), (107, 443)],     # as painted
        "base": [(0, 488.2), (38, 487.7), (63, 485.7), (79, 480.5), (89, 471.5), (98, 459.5), (107, 443)],
        "legs": {"at": (56, -4), "down": 5.0, "wide": 25, "notch": 8.0, "notch_wide": 19},
        "foot": {"ankle": (-0.5, -8.5, 25.5, 26.5), "rise": 42},
        "flipper": ((80, 212), (146, 408), 1.05), "feet": 0.82,
        "eye": (47.5, 95.5, 5.9, 9.8),
        "beak": _beak(38, 25, 17.5, 117.5, 46, 133), "beak_tip": (46, 133.5), "beak_point": (1.35, 1.2),
        # broader, and hanging lower
        # not as low as drawn: any lower, and it leaves a hollow under it when it folds up in a slide
        "tail": {"y": 443, "wide": 22.5, "above": 25.0, "below": 16.0, "out": 56, "drop": 5, "share": (30.0, 33.0, 21.6)},
        "tail_bone": ((0, -88, 435), (0, -142, 446)),
        # its back is longer between the cape's joints: the cape stays further off it, and the capsule is fuller
        "limits": '{"cape": {"thick": 0.075}}', "back": 1.10,
    },
    "magellanic": {
        "number": 2, "tall": 0.90, "broad": 1.0, "crown": 126.0,
        "heights": [(522, 522), (505, 506), (488, 492.5), (440, 442), (410, 413), (340, 353), (262, 290), (225, 258),
                    (201, 236), (170, 207), (85, 126)],
        "half": [(132, 33.5), (140, 49.8), (148, 59.5), (156, 66.5), (164, 71.8), (172, 75.8), (180, 79.2), (188, 82.2),
                 (196, 84.2), (212, 87), (228, 89), (244, 89.9), (260, 91), (276, 94), (290, 97.5), (310, 101.5),
                 (335, 105), (360, 107.3), (388, 108), (410, 106.5), (428, 103.5), (444, 97.8), (452, 93.2), (460, 87.8),
                 (468, 81.2), (476, 72.5), (484, 60)],
        "flipper": ((76, 277), (140, 421), 0.92), "feet": 0.82, "foot": {"ankle": (-0.5, -8.5, 24, 26)},
        "eye": (44.5, 193, 7.5, 11),
        "beak": _beak(28, 27.5, 21.5, 211, 38, 222), "beak_tip": (38, 223), "beak_point": (1.45, 1.1),
    },
    "macaroni": {
        "number": 3, "tall": 0.90, "broad": 1.07, "crown": 132.5,
        "heights": [(522, 522), (505, 506), (488, 492.5), (440, 442), (410, 411), (340, 347), (262, 280), (225, 250),
                    (201, 231), (170, 206), (85, 132.5)],
        "half": [(138, 33), (144, 48), (149, 56), (160, 68), (168, 75), (176, 80.5), (190, 87.3), (204, 92), (220, 97),
                 (236, 100.5), (252, 104), (268, 108), (290, 112.5), (320, 117.5), (350, 121), (380, 122), (404, 120.2),
                 (420, 117.5), (436, 112), (452, 102.8), (460, 96.2), (468, 88.5), (476, 78.5), (484, 65)],
        "flipper": ((88, 268), (157, 415), 0.95), "feet": 0.91, "foot": {"ankle": (-0.5, -8.5, 24, 26)},
        "eye": (57, 207, 8.1, 11.2),
        "beak": _beak(39.5, 37, 30, 222.5, 48, 234), "beak_tip": (48, 235.5), "beak_point": (1.75, 1.2),
        "cells": {"flipper": (384, 0, 64, 160), "crest": (448, 0, 48, 160)},
        # feathers on one side: (x, f, y) down the middle, half as wide and as thick at the fattest,
        # and how much of it moves. They spread from one point over the beak and lie over each other.
        "crests": {
            "crest": [
                ([(15, 90, 194), (24, 73, 167), (39, 55, 145), (61, 38, 132), (84, 29, 130)], 11.0, 10.0, 0.6),
                ([(16, 90, 195), (31, 73, 170), (53, 52, 152), (78, 34, 146), (96, 26, 151), (107, 22, 165)], 13.0, 10.5, 0.8),
                ([(17, 89, 196), (38, 76, 175), (61, 58, 163.5), (82, 40, 166), (96, 30, 179), (105, 25, 200)], 12.5, 10.0, 1.0),
            ],
            # under the hat: three small ones out from below its brim, beside and behind the eyes
            "crest_tucked_hat": [
                ([(70, 45, 199), (86, 42, 203), (100, 36, 211), (109, 32, 223)], 7.0, 6.5, 0.0),
                ([(72, 36, 209), (88, 32, 215), (100, 27, 225), (106, 24, 237)], 6.5, 6.0, 0.0),
                ([(74, 20, 204), (92, 14, 208), (105, 8, 216), (112, 4, 228)], 7.0, 6.5, 0.0),
            ],
            # with the goggles or the earmuffs: three above the frame, in front of the band and the puffs
            "crest_tucked_band": [
                ([(16, 50, 149), (28, 46, 138), (44, 40, 128), (62, 36, 124)], 6.5, 6.5, 0.0),
                ([(20, 50, 152), (38, 47, 144), (58, 43, 137), (76, 40, 138)], 7.0, 6.5, 0.0),
                ([(24, 50, 154), (46, 49, 150), (67, 47, 148), (85, 46, 152)], 6.5, 6.5, 0.0),
            ],
        },
        "crest_chains": {"crest_r": [(70, 46, 158), (108, 22, 176)]},
    },
    "chinstrap": {
        "number": 4, "tall": 0.95, "broad": 1.0, "crown": 139.5,
        "heights": [(522, 522), (505, 506), (488, 492), (440, 442), (410, 411), (340, 349), (262, 291), (225, 259),
                    (201, 239), (170, 212), (85, 139.5)],
        "half": [(142, 18), (148, 38.5), (156, 51.8), (164, 60), (172, 66), (180, 70.8), (188, 74.5), (196, 77.2), (204, 79.5),
                 (212, 81.4), (228, 84), (244, 85.6), (260, 87), (276, 90), (290, 92.5), (310, 96), (340, 100), (370, 102.8),
                 (395, 103.2), (420, 101.2), (436, 97.2), (452, 90.5), (460, 85.5), (468, 79.2), (476, 71.2), (484, 60)],
        "flipper": ((73, 277), (134, 417), 0.90), "feet": 0.81, "foot": {"ankle": (-0.5, -8.5, 24, 26)},
        "eye": (45, 211, 7.0, 9.9),
        "beak": _beak(26, 20.5, 16.5, 222.5, 35, 229), "beak_tip": (35, 230), "beak_point": (1.65, 1.4),
    },
}


# ------------------------------------------------------------------ fitting

# what paint() needs to know about a kind: the first's outline there, and how wide and where it is
FIT = {}


def fit(kind, first, steady, spline):
    """(the map, every value) for build_penguin.py."""
    k = KINDS[kind]
    profile, painted = first["profile"], None
    if "bottom" in k:
        painted = k["bottom"] + [p for p in profile if p[1] < 440]      # as its texture was laid out
        profile = k.get("base", k["bottom"]) + [p for p in profile if p[1] < 440]
    line = spline(profile)
    ys = np.minimum.accumulate(line[:, 1])

    def radius(y):
        return np.interp(-np.asarray(y, float), -ys, line[:, 0])
    size = k["tall"] * 437.0 / (522.0 - k["crown"])
    broad = k["broad"]
    heights, half = steady(k["heights"]), steady(k["half"])
    keys = [(700, 1.0), (522, 1.0), (505, 1.0)]
    at = [486, 478, 468, 456, 440, 425, 410, 390, 365, 340, 315, 290, 262, 245, 225, 201, 185, 170, 155, 140, 127, 115, 106, 99]
    at = [y for y in at if y < 475]         # the last rows close up by their own outline
    for y in at:
        keys.append((y, half(heights(y)[0])[0] / float(radius(y))))
    keys += [(60, keys[-1][1]), (-200, keys[-1][1])]
    wide = steady(keys)

    def own_height(y):          # the first's y where this kind's, as drawn, is y
        lo, hi = -600.0, 900.0
        for _ in range(60):
            mid = (lo + hi) / 2
            lo, hi = (mid, hi) if heights(mid)[0] < y else (lo, mid)
        return (lo + hi) / 2

    def back(x, f, y):          # a point as drawn, on the first's sheet
        y = own_height(y)
        w = wide(y)[0]
        return x / w, f / w, y

    def sized(curve, about, by):
        def at_(x):
            v, s = curve(x)
            return about + (v - about) * by, s * by
        return at_
    final = (sized(heights, 522.0, size), sized(wide, 0.0, size * broad), sized(wide, 0.0, size * broad))
    out = dict(first, profile=profile)
    if painted:
        out["profile_paint"] = painted
    out["legs"] = dict(first["legs"], **k.get("legs", {}))

    # flippers: ours, turned and resized to reach from this shoulder to this tip
    (sx, sy), (tx, ty), thick = k["flipper"]
    ax, ay = (tx - sx) / (170.0 - 92.0), (ty - sy) / (410.0 - 248.0)

    def arm(x, f, y):
        return back(sx + (x - 92.0) * ax, f * thick, sy + (y - 248.0) * ay)
    rows = []
    for x, f, y, t, c in first["flipper"]:
        p = arm(x, f, y)
        w = wide(p[2])[0]
        rows.append(p + (t * thick / w, c * thick / w))
    out["flipper"], out["flipper_tip"] = rows, arm(*first["flipper_tip"])
    bones = dict(first["bones"])
    for tag, side in (("r", 1), ("l", -1)):
        (hx, hf, hy), (bx, bf, by), parent = first["bones"]["flipper_r"]
        h, b = arm(hx, hf, hy), arm(bx, bf, by)
        bones["flipper_" + tag] = ((side * h[0], h[1], h[2]), (side * b[0], b[1], b[2]), parent)
        # feet are the same shape at their own size, standing on the ground
        n = k["feet"]
        (hx, hf, hy), (bx, bf, by), parent = first["bones"]["foot_r"]
        place = lambda x, f, y: back(side * x * n, f * n, 522 - (522 - y) * n)
        bones["foot_" + tag] = (place(hx, hf, hy), place(bx, bf, by), parent)
    if "tail_bone" in k:
        h, b = k["tail_bone"]
        bones["tail"] = (back(*h), back(*b), "body")
    out["bones"] = bones
    out["tail"] = dict(first["tail"], **k.get("tail", {}))
    ft = first["feet"]
    out["feet"] = dict(ft, **dict({"size": k["feet"], "at": tuple(v * k["feet"] for v in ft["at"])}, **k.get("foot", {})))
    out["legs"]["at"] = tuple(v * k["feet"] for v in out["legs"]["at"])
    capsules = dict(first["capsules"])
    s = 1.64 / 437.0

    def in_sheet(p):
        return p[0] / s, -p[2] / s, 522 - (p[1] + 0.70) / s

    def in_metres(x, f, y):
        return x * s, (522 - y) * s - 0.70, -f * s
    for tag, side in (("r", 1), ("l", -1)):
        bone, a, ra, b, rb, _ = first["capsules"]["flipper_r"]
        a, b = arm(*in_sheet(a)), arm(*in_sheet(b))
        a, b = (in_metres(side * q[0], q[1], q[2]) for q in (a, b))
        w = thick / wide(in_sheet(a)[2])[0]
        capsules["flipper_" + tag] = ("flipper_" + tag, a, ra * w, b, rb * thick / wide(in_sheet(b)[2])[0], None)
        bone, a, ra, b, rb, _ = first["capsules"]["foot_r"]
        n = k["feet"]
        small = lambda q: (side * q[0] * n, (q[1] + 0.70) * n - 0.70, q[2] * n)
        capsules["foot_" + tag] = ("foot_" + tag, small(a), ra * n, small(b), rb * n, None)
    bone, a, ra, b, rb, bone_b = capsules["back"]
    capsules["back"] = (bone, a, ra * k.get("back", 1.0), b, rb * k.get("back", 1.0), bone_b)
    out["capsules"] = capsules
    out["limits"] = k.get("limits", "{}")

    # the face
    x, y, w, h = k["eye"]
    r = half(y)[0]
    turn = math.asin(x / r)
    ey = own_height(y)
    out["eyes"] = dict(first["eyes"], at=(math.degrees(turn), ey),
                       size=(103.0 * w / (r * math.cos(turn)), h / heights(ey)[1]))
    rings = []
    for off, bw, up, dn, y in k["beak"] + [(k["beak_tip"][0], 0, 0, 0, k["beak_tip"][1])]:
        root = k["beak"][0][4]
        bx, bf, by = back(bw, half(root)[0] + off, y)
        tall = heights(by)[1]
        rings.append((bf, bx, up / tall, dn / tall, by))
    out["beak"] = rings[:-1]
    out["beak_tip"] = (0.0, rings[-1][0], rings[-1][4])
    out["beak_point"] = k["beak_point"]

    # headwear sits as far above these eyes as above ours, and the goggles arch over this beak
    up = first["eyes"]["at"][1] - ey
    out["hat"] = dict(first["hat"], up=up * 0.85)
    wide_beak, top, middle = rings[0][1], rings[0][4] - rings[0][2] + up, rings[0][4] + up
    top = min(top, 181.0)
    arch = [(max(76.0, wide_beak + 22), 211), (max(60.0, wide_beak + 8), 211), (max(38.0, wide_beak * 1.0), middle - 14),
            (max(22.0, wide_beak * 0.56), (top + middle) / 2 - 16), (0, top - 9)]
    out["goggles"] = dict(first["goggles"], up=up, half=first["goggles"]["half"][:7] + arch)

    if "crests" in k:
        out["crest_detail"] = 8
        out["crests"] = {n: [([back(*p) for p in pts], a, b, loose) for pts, a, b, loose in feathers]
                         for n, feathers in k["crests"].items()}
        chains = {}
        for n, pts in k["crest_chains"].items():
            chains[n] = [back(*p) for p in pts]
            chains[n.replace("_r", "_l")] = [back(-x, f, y) for x, f, y in pts]
        out["crest_chains"] = chains
        out["extra"] = CREST_CLOTH
    if "cells" in k:
        out["cells"] = k["cells"]
    FIT[kind] = (radius, wide, heights, half)
    print(f"FIT {kind}: size {size:.4f}, broad {broad}, eyes {up:.1f} higher than ours on the first's sheet")
    return final, out


# cloth.gd's table for the crest: one stiff bone on each side
CREST_CLOTH = ('{"crest": {"gravity": 0.0, "face": 0.0, "skin": 0.06, "flutter": 0.12, "damping": 14.0, "spring": 900.0, '
               '"swing": 6.0, "thick": 0.0, "passes": 1, "carry": 0.88, "chains": ['
               '{"name": "crest_l", "bones": ["crest_l_1"], "touch": [[]]}, '
               '{"name": "crest_r", "bones": ["crest_r_1"], "touch": [[]]}]}}')


# ------------------------------------------------------------------ the markings
# Each is a list of (colour, how much of it, 0 to 1), one over the other. x and y are where a point
# of the body is as drawn, front is whether it faces the front row's camera, and r is half as wide as the
# body is at y. An outline is down one side; the other mirrors it.


# (y, degrees round from the front) of the belly's edge, from its sides to its foot
SIDE = {
    "emperor": [(385, 73), (400, 74.5), (415, 77), (430, 80.5), (445, 84.5), (460, 88), (475, 90), (492, 90)],
    "macaroni": [(385, 73), (400, 74.5), (415, 77), (430, 80.5), (445, 84.5), (460, 88), (475, 90), (492, 90)],
    "chinstrap": [(410, 72.8), (430, 73.6), (452, 76.5), (466, 80.5), (478, 85.5), (486, 89), (494, 90)],
}


def _smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def _spline(pts, per=10, closed=False):
    p = np.array(pts, float)
    n, out = len(p), []
    get = (lambda i: p[i % n]) if closed else (lambda i: p[min(max(i, 0), n - 1)])
    for i in range(n if closed else n - 1):
        a, b, c, d = (get(i + q) for q in (-1, 0, 1, 2))
        for q in range(per):
            t = q / per
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    if not closed:
        out.append(p[-1])
    return np.array(out)


def _inside(poly, x, y):
    inside, j = np.zeros(x.shape, bool), len(poly) - 1
    for i in range(len(poly)):
        (xi, yi), (xj, yj) = poly[i], poly[j]
        if yi != yj:
            inside ^= ((yi > y) != (yj > y)) & (x < (xj - xi) * (y - yi) / (yj - yi) + xi)
        j = i
    return inside


def _away(line, x, y):
    """How far each point is from a line of points, if that is under 14 (further off doesn't matter).
    Each row of the body's area is at one height, so a piece of the line only looks at the rows near it."""
    best = np.full(x.shape, 1e9)
    rows = y[:, 0]
    for (ax, ay), (bx, by) in zip(line[:-1], line[1:]):
        near = np.where((rows > min(ay, by) - 18) & (rows < max(ay, by) + 18))[0]
        if not len(near):
            continue
        s = slice(near[0], near[-1] + 1)
        xs, ys = x[s], y[s]
        dx, dy = bx - ax, by - ay
        t = np.clip(((xs - ax) * dx + (ys - ay) * dy) / max(dx * dx + dy * dy, 1e-9), 0, 1)
        best[s] = np.minimum(best[s], (xs - ax - t * dx) ** 2 + (ys - ay - t * dy) ** 2)
    return np.sqrt(best)


def _area(line, close, x, y, soft=0.0, shake=0.0):
    """Inside a smooth line closed by the straight corners in close. soft is how wide its edge is,
    and shake makes the edge a little uneven, as if brushed."""
    curve = _spline(line)
    poly = np.vstack([curve, np.array(close, float)]) if close else curve
    if np.any(shake):
        # strokes of no even length, fading out where the edge runs up and down the sides
        rng = np.random.RandomState(3)
        strokes = sum(a * (np.interp(np.abs(x) / w, np.arange(400), rng.rand(400)) - 0.5) for w, a in ((0.9, 0.7), (2.6, 0.9), (7.0, 0.5)))
        y = y + strokes * shake * (1 - _smooth(45, 82, x))
    inside = _inside(poly, x, y)
    if not soft:
        return inside * 1.0
    d = _away(curve, x, y) * np.where(inside, 1, -1)
    return _smooth(-soft / 2, soft / 2, d)


def _round(x, front, r):
    """How many degrees round from the front each point is."""
    turn = np.degrees(np.arcsin(np.clip(x / np.maximum(r, 1e-6), 0, 1)))
    return np.where(front, turn, 180 - turn)


def _joined(above, turn, y, keys, soft=1.0):
    """An area's lower half by how far round its edge is at each height, taken over smoothly from above."""
    ys, edge = [q[0] for q in keys], [q[1] for q in keys]
    below = 1 - _smooth(-soft, soft, turn - np.interp(y, ys, edge))
    k = _smooth(ys[0], ys[0] + 16, y)
    return above * (1 - k) + below * k


def emperor(x, y, front, r):
    f, b = front * 1.0, 1.0 - front
    share = np.clip(x / np.maximum(r, 1e-6), 0, 1)
    # ---- the front: the black face's edge, from the side of the head to under the chin
    face = [(71, 95), (66, 97.5), (63, 103), (61.7, 117), (60.8, 134), (56.5, 147), (47.5, 155), (32, 160), (15, 162.5), (0, 163.2)]
    black = _area(face, [(-9, 163.2), (-9, 20), (99, 20), (99, 95)], x, y, 1.6)
    edge = _away(_spline(face), x, y)
    warm = 1 - _smooth(166, 254, y)
    # the sheet only shows the front and the back, so at the sides both become these
    meet = _smooth(0.86, 0.995, share) * (1 - _smooth(172, 200, y))
    gold_side, orange_side = 1 - _smooth(116, 162, y), 0.55 * (1 - _smooth(94, 128, y))
    # the grey shoulders coming round, and the sides
    grey = [(99, 180), (84, 173), (79, 167), (73, 165.5), (68.2, 170), (67, 180), (71, 192), (78.5, 207), (84.5, 220), (90.5, 238), (95.5, 260),
            (99, 280), (103, 305), (106, 335), (108, 365), (107.5, 390), (105, 412), (99, 440), (110, 446)]
    sides = _area(grey, [(160, 446), (160, 180)], x, y, 3.0)
    out = [("belly", 1.0), ("pale", f * warm * 0.95), ("gold", f * (1 - _smooth(163, 196, y)) * (0.45 + 0.55 * _smooth(0, 60, 75 - x))),
           ("gold", f * (y < 165) * (1 - _smooth(112, 160, y)) * 0.85 * (1 - meet)),
           ("orange", f * (1 - _smooth(0, 11, edge)) * (1 - _smooth(128, 168, y)) * 0.95 * (1 - meet)),
           ("orange", f * (1 - _smooth(0, 9, edge)) * 0.25 * (1 - meet)),
           ("pale", f * meet), ("gold", f * meet * gold_side), ("orange", f * meet * orange_side),
           ("back", f * (1 - _joined(1 - sides, _round(x, front, r), y, SIDE["emperor"]))), ("head", f * black)]
    # ---- the back: a slate cape up to a soft point on the nape, and the gold's other half
    nape = np.interp(x, [0, 15, 28, 42, 55, 70, 90], [115, 116.3, 119, 123, 127.5, 132, 137])
    lobe = [(99, 95), (72, 95), (66, 98), (60.5, 107), (58.6, 120), (62, 137), (69.5, 153), (79, 166), (86, 174), (99, 181)]
    gold = _area(lobe, [], x, y, 2.4)
    out += [("back", b), ("head", b * (1 - _smooth(-2.5, 2.5, y - nape))), ("pale", b * gold), ("gold", b * gold * gold_side),
            ("orange", b * gold * (1 - _smooth(94, 128, y)) * 0.8 * (1 - meet)), ("orange", b * gold * meet * orange_side)]
    return out + [("belly", 1.0 * (y > 489.3))]


def magellanic(x, y, front, r):
    f, b = front * 1.0, 1.0 - front
    share = np.clip(x / np.maximum(r, 1e-6), 0, 1)
    loop = [(12, 193), (12.5, 187), (14.8, 172.5), (20, 161.5), (30, 154.8), (45, 152), (58, 154.5), (68, 162), (76, 171), (90, 183)]
    under = [(99, 221), (88, 227), (85.5, 236), (80, 249), (70, 258.5), (55, 263.8), (35, 267.5), (15, 269.2), (0, 269.6)]
    white = _area(loop + under, [(-5, 269.6), (-5, 193)], x, y, 1.6, 1.4 * (y > 240))
    cheek = [(0, 260.8), (25, 259.3), (45, 253.8), (60, 245), (70, 233.5), (75.7, 220), (77.4, 209), (75.6, 197), (70, 184),
             (65, 177.5), (60.5, 175), (56, 177), (54, 183), (54.8, 193), (52.8, 203), (45, 207.8), (25, 204.6), (12, 200)]
    dark = _area(cheek, [(-5, 200), (-5, 260.8)], x, y, 1.4)
    pink = [(53.6, 185), (51, 176.5), (45, 172), (35, 170.6), (25, 175), (18.7, 183.7), (15.3, 195), (19, 201), (25, 204.7),
            (45, 208.3), (53.2, 203), (55, 193)]
    pink = _area(pink + pink[:1], [], x, y, 2.6)
    chest = [(0, 281), (30, 281.3), (50, 282.6), (65, 287.5), (77.5, 302.5), (87.5, 325), (97.5, 355), (104, 385), (107.2, 408), (125, 420)]
    chest = _area(chest, [(125, 500), (-5, 500), (-5, 281)], x, y, 1.8, 1.4)
    shoe = [(0, 298.6), (35, 301.3), (57.5, 310), (72.5, 325), (85, 350), (95, 380), (98.5, 408), (94.5, 438), (80, 464), (62, 482)]
    hole = [(0, 316.5), (35, 318.7), (52.5, 326), (67.5, 342.5), (80, 370), (89, 400), (91, 422), (86, 447), (75, 468), (60, 484)]
    band = _area(shoe, [(-5, 486), (-5, 298.6)], x, y, 1.8, 1.8) * (1 - _area(hole, [(-5, 490), (-5, 316.5)], x, y, 1.8, 1.8))
    out = [("back", 1.0), ("white", f * white), ("back", f * dark), ("pink", f * pink * (1 - dark)), ("belly", f * chest), ("back", f * band)]
    # ---- the back: the loop's other half, and the belly's white coming round the sides. They are
    # placed by how far across the body they are, as the sheet's two rows have different heads
    edge = np.interp(y, [170, 172, 176, 182, 193, 204, 212, 218, 223, 227], [1.0, 0.89, 0.79, 0.72, 0.68, 0.70, 0.75, 0.82, 0.91, 1.0])
    stripe = np.interp(y, [408, 413, 421, 432, 446, 465, 484], [1.0, 0.99, 0.965, 0.94, 0.918, 0.91, 0.93])
    out += [("white", b * _smooth(-0.008, 0.008, share - edge) * (y > 170) * (y < 227)),
            ("belly", b * _smooth(-0.006, 0.006, share - stripe) * (y > 408) * (y < 488))]
    return out + [("belly", 1.0 * (y > 486.5))]


def macaroni(x, y, front, r):
    bib = [(0, 291.5), (15, 290.6), (30, 287.5), (46, 280.8), (60, 276.6), (72, 278.2), (85, 287.5), (97.5, 307.5), (107.5, 335),
           (113.5, 365), (116.3, 395), (114.3, 425), (107, 450), (92, 471), (74, 484), (50, 491)]
    bib = _area(bib, [(-5, 496), (-5, 291.5)], x, y, 2.2, 1.2)
    bib = _joined(front * bib, _round(x, front, r), y, SIDE["macaroni"])
    return [("back", 1.0), ("belly", bib), ("belly", 1.0 * (y > 486.5))]


def chinstrap(x, y, front, r):
    face = [(8, 210), (11, 206.8), (17.5, 200.2), (27.5, 193), (37.5, 188.8), (48.7, 187.6), (60, 190.2), (70, 197.2), (76.2, 207),
            (79.3, 220), (79.3, 235), (77.2, 250), (73.8, 262.5), (70.8, 276), (69.3, 290), (71, 308), (77.5, 335), (87.5, 360),
            (94.8, 382), (97.8, 405), (95, 430), (87.5, 452), (75, 471), (60, 484), (40, 491)]
    white = _area(face, [(-5, 496), (-5, 210)], x, y, 1.0)
    line = _spline([(0, 256.5), (20, 253.8), (40, 245.2), (55, 235.4), (66, 227.6)])
    thin = np.interp(x, [0, 45, 66], [1.85, 1.75, 1.25])
    smile = 1 - _smooth(-0.5, 0.5, _away(line, x, y) - thin)
    white = _joined(front * white, _round(x, front, r), y, SIDE["chinstrap"])
    return [("back", 1.0), ("belly", white), ("line", front * smile), ("belly", 1.0 * (y > 486.5))]


MARKINGS = {"emperor": emperor, "magellanic": magellanic, "macaroni": macaroni, "chinstrap": chinstrap}


def cell_marks(kind, name, u, v):
    """The small areas' layers, and their painted light and shade."""
    one = np.ones(u.shape)
    if name == "flipper":       # v from the shoulder to the tip
        return [("back", one)], 1.0 - 0.10 * v + 0.10 * v * v
    if name == "foot":          # from above, toes at v = 1
        # (the same as foot_shade() in build_penguin.py)
        dip = sum(np.exp(-((u - 0.5 - side * 0.20 * (0.45 + 0.55 * v)) / 0.032) ** 2) for side in (-1, 1)) * np.clip((v - 0.42) / 0.40, 0, 1)
        ankle = np.exp(-((v - 0.26) / 0.16) ** 2 - ((u - 0.48) / 0.26) ** 2)
        return [("foot", one)], 0.99 + 0.035 * np.clip((v - 0.70) / 0.2, 0, 1) - 0.13 * dip - 0.05 * ankle
    if name == "beak":          # from the side, tip at u = 1, v = 0.5 at its widest
        # the mouth runs down from its corners to under the tip
        mouth = 0.485 - 0.27 * _smooth(0.22, 0.62, u)
        line = np.exp(-((v - mouth) / 0.022) ** 2)
        under = _smooth(-0.015, 0.015, mouth - v)
        layers, shade = [("beak", one), ("under", under)], 1.0 - 0.38 * line
        if kind == "emperor":
            # a drop on each cheek, narrowing in under the ridge
            middle = 0.49 - 0.15 * _smooth(0.28, 0.62, u)
            deep = 0.155 * (1 - _smooth(0.30, 0.64, u)) + 0.014
            layers.append(("coral", (1 - _smooth(0.85, 1.1, np.abs(v - middle) / deep)) * (u < 0.60) * _smooth(0.10, 0.18, u)))
            shade = one
        return layers, shade
    if name == "eye":
        glow = ((u - 0.40) / 0.16) ** 2 + ((v - 0.74) / 0.12) ** 2
        return [("eye", one), ("glint", 1 - _smooth(0.0, 1.6, glow))], one
    if name == "crest":         # v from the root to the tip; u runs half way round
        return [("crest", one), ("crest_tip", _smooth(0.35, 1.0, v))], 1.0 - 0.12 * np.exp(-((v - 0.06) / 0.10) ** 2)
    raise KeyError(name)


def _ramp(stops, v):
    at, colours = np.array([s[0] for s in stops]), np.array([s[1] for s in stops], float)
    i = np.clip(np.searchsorted(at, v, side="right") - 1, 0, len(at) - 2)
    t = (v - at[i]) / (at[i + 1] - at[i])
    t = (t * t * (3 - 2 * t))[..., None]
    return colours[i] * (1 - t) + colours[i + 1] * t


def _many(curve, y):
    """One of build_penguin.py's curves for a whole array, by looking it up."""
    at = np.linspace(80, 492, 825)
    return np.interp(y, at, np.array([curve(float(q))[0] for q in at]))


def paint(kind, look, name, u, v, arc, ys):
    """One area's colours, 0 to 1. look is a place in SHADES, or "ice". arc and ys say how high
    up the first penguin's sheet each v of the body is."""
    u, v = np.clip(u, 0, 1), np.clip(v, 0, 1)
    ice = look == "ice"
    if name == "body":
        radius, wide, heights, _ = FIT[kind]
        first_y = np.interp(v, arc, ys)
        r = radius(first_y) * _many(wide, first_y)
        layers = MARKINGS[kind](r * np.sin(np.pi * u), _many(heights, first_y), u <= 0.5, r)
        low, top = np.clip((first_y - 330) / 150, 0, 1), np.clip((200 - first_y) / 115, 0, 1)
        dark, light = 1.0 + 0.10 * top - 0.10 * low, 1.0 - 0.07 * low * low
    else:
        layers, shade = cell_marks(kind, name, u, v)
    out = np.zeros(u.shape + (3,))
    for colour, share in layers:
        if ice:
            c = _ramp(ICE_OF.get(kind, {}).get(colour, ICE[colour]), v)
            if colour == "back" and name == "body":
                frost = np.zeros(v.shape)
                for at, height, wide_, tall, strong in ICE_FROSTS:
                    round_it = sum(np.exp(-0.5 * ((u - q) / wide_) ** 2) for q in {at, 2 - at, -at})
                    frost += strong * round_it * np.exp(-0.5 * ((v - height) / tall) ** 2)
                frost = (np.clip(frost, 0, 1) * np.sin(np.pi * v) ** 0.5)[..., None]
                c = c * (1 - frost) + np.array(ICE_FROST) * frost
            if name != "body":
                c = c * (1 + 0.6 * (shade - 1))[..., None]
        else:
            row = COLOURS[kind][colour]
            c = np.array(row[look] if isinstance(row, list) else row, float)
            c = c * (shade if name != "body" else dark if isinstance(row, list) else light)[..., None]
        q = (np.ones(u.shape) * share)[..., None]
        out = out * (1 - q) + c * q
    return out / 255
