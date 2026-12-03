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
SHADES = ["", "blue_1", "blue_2", "green_1", "teal_1", "purple_1"]

# ---- the painted colours

CHARCOAL = [(84, 77, 82), (70, 81, 100), (61, 82, 113), (68, 89, 81), (56, 89, 98), (92, 72, 108)]     # the first penguin's
COLOURS = {
    "gentoo": {
        "back": [(64, 62, 68), (52, 74, 108), (64, 92, 136), (52, 94, 74), (48, 96, 104), (86, 66, 102)],
        "belly": (248, 246, 240), "white": (252, 250, 246),
        "foot": (228, 102, 58), "beak": (74, 72, 80), "under": (226, 90, 48),
        "eye": (24, 24, 28), "glint": (92, 92, 98),
    },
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
        "back": [(30, 29, 31), (25, 31, 42), (21, 32, 50), (23, 36, 31), (18, 36, 41), (38, 28, 48)],
        "belly": (248, 246, 243), "line": (48, 44, 46),
        "foot": (238, 152, 170), "beak": (40, 39, 42), "under": (34, 33, 35),
        "eye": (36, 32, 33), "glint": (80, 74, 75),
    },
    "adelie": {
        "back": [(26, 25, 28), (22, 29, 42), (18, 30, 50), (20, 34, 30), (16, 34, 40), (34, 24, 44)],
        "belly": (248, 246, 242), "ring": (252, 250, 246),
        "foot": (238, 152, 170), "beak": (188, 72, 46), "under": (44, 40, 42),
        "eye": (20, 20, 22), "glint": (88, 88, 92),
    },
    "little_blue": {
        "back": [(74, 88, 114), (62, 84, 134), (52, 80, 148), (60, 96, 102), (48, 94, 124), (86, 74, 130)],
        "belly": (248, 242, 226),
        "foot": (240, 168, 180), "beak": (60, 65, 74), "under": (42, 46, 54),
        "eye": (28, 22, 24), "glint": (96, 88, 92),
    },
    "king": {
        "back": [(118, 124, 136), (96, 120, 152), (84, 120, 168), (94, 130, 124), (78, 130, 148), (116, 106, 150)],
        "head": [(22, 22, 25), (18, 25, 38), (15, 26, 46), (17, 30, 26), (14, 30, 36), (28, 20, 38)],
        "belly": (247, 243, 234), "orange": (246, 112, 24), "gold": (250, 158, 42), "pale": (250, 208, 116),
        "foot": (76, 72, 76), "beak": (36, 35, 39), "under": (28, 27, 31), "coral": (248, 108, 48),
        "eye": (24, 22, 24), "glint": (78, 76, 80),
    },
    "royal": {
        "back": [(72, 68, 74), (60, 72, 92), (52, 74, 106), (58, 80, 74), (48, 80, 90), (80, 64, 96)],
        "belly": (249, 247, 242), "cheek_shade": (236, 234, 230),
        "foot": (238, 152, 170), "beak": (196, 102, 50), "under": (166, 80, 38), "pink": (232, 152, 162),
        "eye": (64, 12, 16), "glint": (122, 54, 58),
        "crest": (248, 178, 56), "crest_tip": (234, 138, 38),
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
    "white": _one((148, 200, 233)), "ring": _one((152, 206, 238)), "cheek_shade": _one((136, 190, 228)), "line": _one((22, 74, 150)), "pink": _one((96, 176, 226)),
    "orange": _one((60, 176, 206)), "gold": _one((88, 192, 214)), "pale": _one((120, 202, 226)),
    "foot": _one((72, 166, 214)), "beak": _one((56, 152, 206)), "under": _one((42, 124, 190)), "coral": _one((124, 200, 228)),
    "eye": _one((12, 26, 66)), "glint": _one((150, 190, 226)),
    "crest": _one((100, 204, 222)), "crest_tip": _one((78, 184, 214)),
}
# the chinstrap and adelie are nearly all black, so their ice is deeper than ours
ICE_OF = {
    "chinstrap": {"back": [(0.0, (30, 88, 168)), (0.5, (40, 108, 188)), (1.0, (44, 112, 190))]},
    "adelie": {"back": [(0.0, (30, 88, 168)), (0.5, (40, 108, 188)), (1.0, (44, 112, 190))]},
}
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
    "gentoo": {
        "number": 0, "tall": 0.96, "broad": 1.00, "crown": 126.0,
        "heights": [(522, 522), (505, 506), (488, 492), (440, 442), (410, 412), (340, 349), (262, 284), (225, 252),
                    (201, 232), (170, 204), (85, 126.0)],
        "half": [(130, 24), (136, 42), (144, 54), (154, 63), (164, 69), (176, 73.5), (188, 76.5), (200, 78.5),
                 (214, 80.5), (230, 82.5), (248, 86.0), (266, 91.5), (288, 98.5), (314, 105.5), (344, 111.0),
                 (374, 113.5), (400, 112.5), (420, 109.0), (438, 102.5), (452, 94.5), (460, 88.5), (468, 81.5),
                 (476, 72.5), (484, 61.0)],
        "flipper": ((76, 268), (138, 422), 0.92), "feet": 0.86, "foot": {"ankle": (-0.5, -8.5, 24, 26)},
        "eye": (45.5, 196.0, 7.0, 9.8),
        "beak": _beak(30.0, 22.0, 17.5, 213.0, 44, 224), "beak_tip": (44, 225.0), "beak_point": (1.55, 1.25),
        "tail": {"y": 448, "wide": 19.0, "above": 21.0, "below": 13.0, "out": 46, "drop": 2, "share": (28.0, 31.0, 20.0)},
        "tail_bone": ((0, -82, 442), (0, -128, 450)),
    },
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
    "adelie": {
        "number": 5, "tall": 0.94, "broad": 1.05, "crown": 134.0,
        "heights": [(522, 522), (505, 506), (488, 492), (440, 442), (410, 411), (340, 348), (262, 286), (225, 254),
                    (201, 234), (170, 207), (85, 134.0)],
        "half": [(138, 23), (144, 42), (152, 56), (160, 64.5), (168, 71), (176, 76), (184, 80), (192, 83), (200, 85.5),
                 (212, 88.5), (228, 91.5), (244, 94.0), (260, 97.0), (276, 100.5), (295, 105.0), (320, 109.5), (350, 112.8),
                 (380, 113.8), (404, 111.8), (422, 108.0), (438, 102.2), (452, 94.5), (460, 88.5), (468, 81.5), (476, 72.5), (484, 61.0)],
        "flipper": ((80, 274), (142, 416), 0.94), "feet": 0.85, "foot": {"ankle": (-0.5, -8.5, 24, 26)},
        "eye": (46.0, 204.0, 7.6, 10.0),
        "beak": _beak(23, 18.5, 15.0, 220.0, 27, 224), "beak_tip": (27, 225), "beak_point": (1.45, 1.2),
    },
    "little_blue": {
        "number": 6, "tall": 0.80, "broad": 1.08, "crown": 128.0,
        "heights": [(522, 522), (505, 506), (488, 492), (440, 443), (410, 414), (340, 355), (262, 294), (225, 260),
                    (201, 236), (170, 206), (85, 128.0)],
        "half": [(132, 34), (138, 56), (146, 70), (154, 79), (164, 86.5), (176, 92.0), (190, 96.5), (206, 99.5), (224, 101.5),
                 (244, 102.5), (264, 104.0), (286, 107.5), (312, 112.5), (340, 116.5), (370, 118.0), (398, 116.5),
                 (420, 112.5), (436, 106.5), (452, 98.0), (460, 91.5), (468, 84.0), (476, 74.5), (484, 62.0)],
        "flipper": ((84, 282), (146, 422), 0.94), "feet": 0.88, "foot": {"ankle": (-0.5, -8.5, 24, 26)},
        "eye": (45.0, 204.0, 11.4, 13.8),
        "beak": _beak(31, 22.0, 17.5, 220.0, 46, 230), "beak_tip": (46, 231.5), "beak_point": (1.75, 1.35),
    },
    "king": {
        "number": 7, "tall": 1.16, "broad": 0.92, "crown": 42.0,
        "heights": [(522, 522), (505, 505), (488, 490.5), (440, 441), (410, 409), (340, 323), (262, 224), (225, 172),
                    (201, 142), (170, 112), (85, 42.0)],
        "half": [(46, 22), (54, 36), (62, 44), (70, 50), (78, 54.5), (86, 58), (94, 61), (102, 63.5), (112, 65.5),
                 (128, 68.5), (144, 71.5), (160, 75.0), (176, 79.0), (192, 84.0), (208, 89.0), (226, 94.0), (244, 98.0),
                 (268, 102.0), (300, 105.5), (340, 107.5), (380, 106.8), (396, 105.0), (412, 102.5), (428, 98.5),
                 (444, 93.5), (460, 87.0), (472, 82.0), (480, 77.5), (486, 72.5), (489, 67)],
        "bottom": [(0, 489), (40, 488.6), (66, 486.8), (80, 482), (90, 473), (98, 461), (107, 443)],
        "base": [(0, 488.2), (38, 487.7), (63, 485.7), (79, 480.5), (89, 471.5), (98, 459.5), (107, 443)],
        "legs": {"at": (52, -4), "down": 5.0, "wide": 23, "notch": 8.0, "notch_wide": 17},
        "foot": {"ankle": (-0.5, -8.5, 24.5, 25.5), "rise": 42},
        "flipper": ((75, 214), (138, 412), 1.00), "feet": 0.79,
        "eye": (42.5, 96.0, 5.6, 9.0),
        "beak": _beak(24, 16.5, 13.0, 117.5, 62, 134), "beak_tip": (62, 135.0), "beak_point": (1.55, 1.25),
        "tail": {"y": 443, "wide": 21.5, "above": 25.0, "below": 16.0, "out": 56, "drop": 5, "share": (30.0, 33.0, 21.6)},
        "tail_bone": ((0, -88, 435), (0, -142, 446)),
        "limits": '{"cape": {"thick": 0.075}}', "back": 1.08,
    },
    "royal": {
        "number": 8, "tall": 0.98, "broad": 1.00, "crown": 128.0,
        "heights": [(522, 522), (505, 506), (488, 492.5), (440, 442), (410, 411), (340, 346), (262, 276), (225, 245),
                    (201, 226), (170, 200), (85, 128.0)],
        "half": [(134, 32), (140, 47), (146, 56), (156, 67), (164, 73), (172, 78), (186, 84.5), (200, 89), (216, 94),
                 (232, 98), (248, 101.5), (264, 105.5), (288, 110.0), (318, 114.5), (348, 117.5), (378, 118.0), (402, 116.0),
                 (420, 113.0), (436, 107.5), (452, 99.0), (460, 92.5), (468, 85.0), (476, 76.0), (484, 63)],
        "flipper": ((84, 266), (150, 414), 0.94), "feet": 0.88, "foot": {"ankle": (-0.5, -8.5, 24, 26)},
        "eye": (49.0, 204.0, 7.2, 10.0),
        "beak": _beak(36.5, 32.0, 25.0, 219.0, 45, 231), "beak_tip": (45, 232.5), "beak_point": (1.72, 1.22),
        "cells": {"flipper": (384, 0, 64, 160), "crest": (448, 0, 48, 160)},
        "crests": {
            "crest": [
                ([(14, 88, 190), (26, 72, 166), (44, 54, 148), (68, 38, 142), (90, 28, 146)], 11.5, 10.0, 0.55),
                ([(16, 88, 192), (32, 72, 170), (54, 52, 156), (78, 34, 156), (96, 26, 166), (106, 22, 180)], 13.0, 10.5, 0.75),
                ([(17, 87, 194), (38, 74, 176), (62, 56, 168), (84, 40, 174), (96, 30, 188), (103, 25, 206)], 12.0, 10.0, 0.95),
            ],
            "crest_tucked_hat": [
                ([(66, 42, 195), (82, 39, 199), (96, 33, 207), (106, 29, 219)], 6.5, 6.0, 0.0),
                ([(68, 34, 205), (84, 30, 211), (96, 25, 221), (103, 22, 233)], 6.0, 5.5, 0.0),
                ([(70, 18, 200), (88, 12, 204), (101, 6, 212), (108, 2, 224)], 6.5, 6.0, 0.0),
            ],
            "crest_tucked_band": [
                ([(14, 48, 148), (26, 44, 138), (42, 38, 130), (60, 34, 128)], 6.0, 6.0, 0.0),
                ([(18, 48, 151), (36, 45, 143), (56, 41, 138), (74, 38, 140)], 6.5, 6.0, 0.0),
                ([(22, 48, 153), (44, 47, 149), (65, 45, 148), (83, 44, 152)], 6.0, 6.0, 0.0),
            ],
        },
        "crest_chains": {"crest_r": [(68, 42, 160), (106, 22, 180)]},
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
    "gentoo": [(400, 73), (420, 75), (440, 79), (458, 84), (474, 88), (490, 90)],
    "emperor": [(385, 73), (400, 74.5), (415, 77), (430, 80.5), (445, 84.5), (460, 88), (475, 90), (492, 90)],
    "macaroni": [(385, 73), (400, 74.5), (415, 77), (430, 80.5), (445, 84.5), (460, 88), (475, 90), (492, 90)],
    "chinstrap": [(410, 72.8), (430, 73.6), (452, 76.5), (466, 80.5), (478, 85.5), (486, 89), (494, 90)],
    "adelie": [(400, 73), (420, 75), (440, 79), (458, 84), (474, 88), (490, 90)],
    "little_blue": [(400, 73), (420, 75), (440, 79), (458, 84), (474, 88), (490, 90)],
    "king": [(385, 73), (400, 74.5), (415, 77), (430, 80.5), (445, 84.5), (460, 88), (475, 90), (492, 90)],
    "royal": [(385, 73), (400, 74.5), (415, 77), (430, 80.5), (445, 84.5), (460, 88), (475, 90), (492, 90)],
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


def adelie(x, y, front, r):
    # Classic plump tuxedo matching adelie_sheet.jpg: solid jet-black head & throat, clean curved
    # snow-white belly bib, and neat delicate bright white eye-rings!
    bib = [(0, 282), (18, 280), (36, 275), (52, 272), (66, 278), (79, 294), (91, 318), (100, 350),
           (106, 382), (107, 412), (103, 438), (93, 462), (76, 480), (54, 490)]
    belly = _area(bib, [(-5, 496), (-5, 282)], x, y, 1.4, 0.6)
    belly = _joined(front * belly, _round(x, front, r), y, SIDE["adelie"])
    # Neat, crisp white eye-ring framing the glossy black eyeball at (46.0, 204.0)
    ed = np.sqrt(((x - 46.0) / 1.0) ** 2 + ((y - 204.0) / 1.22) ** 2)
    ring = front * (1.0 - _smooth(9.6, 11.4, ed))
    return [("back", 1.0), ("belly", belly), ("ring", ring), ("belly", 1.0 * (y > 486.5))]


def little_blue(x, y, front, r):
    # Real-life Little Blue Penguin (Eudyptula minor): solid slate-indigo blue head covering the
    # entire forehead and BOTH eyes down to the lower cheeks; soft creamy-white chin & throat
    # starting cleanly underneath the beak and blending smoothly down into the plump white belly!
    bib = [(0, 234), (16, 234), (32, 232), (48, 229), (62, 234), (74, 248), (82, 270),
           (90, 298), (101, 336), (110, 376), (112, 414), (104, 448), (88, 472), (66, 487)]
    # Soft feather-blended transition along the chin/cheeks (soft=5.5) like real fairy penguin plumage!
    white = _area(bib, [(-5, 496), (-5, 234)], x, y, 5.5, 1.0)
    white = _joined(front * white, _round(x, front, r), y, SIDE["little_blue"])
    return [("back", 1.0), ("belly", white), ("belly", 1.0 * (y > 486.5))]


def king(x, y, front, r):
    # Real-life King Penguin (Aptenodytes patagonicus) details vs Emperor:
    # 1. Sharply black-bordered CLOSED burnt-orange spoon/comma ear patches on each side of the head
    # 2. Thin orange neck stripe feeding a deeply saturated tangerine-orange upper chest bib
    # 3. Crisp thin black border line down the flanks separating silvery-slate back from crisp white belly
    f, b = front * 1.0, 1.0 - front
    share = np.clip(x / np.maximum(r, 1e-6), 0, 1)
    face = [(64, 96), (60, 100), (57, 108), (55.5, 122), (54, 138), (49, 150), (40, 158), (24, 163), (10, 165.5), (0, 166)]
    black = _area(face, [(-9, 166), (-9, 20), (99, 20), (99, 96)], x, y, 1.3)
    # Deep tangerine-orange upper chest bib fading cleanly into crisp white belly
    bib_deep = 1 - _smooth(166, 202, y)
    bib_mid = 1 - _smooth(190, 232, y)
    bib_pale = 1 - _smooth(218, 258, y)
    # Closed spoon-shaped ear patch on side of head (sharp black border behind/below it!)
    ear_spoon = [(60, 102), (56, 112), (56, 126), (60, 140), (65, 152), (62, 164), (58, 174),
                 (68, 174), (74, 160), (77, 142), (76, 122), (72, 106), (66, 100)]
    spoon_mask = _area(ear_spoon + ear_spoon[:1], [], x, y, 1.6)
    # Crisp black border separating silvery-slate back from white belly along the flanks!
    flank = [(99, 178), (79, 170), (72, 168), (66, 174), (65, 188), (69, 206), (75, 224), (82, 246),
             (88, 272), (93, 300), (97, 334), (99, 368), (98, 396), (95, 420), (90, 444), (104, 450)]
    sides = _area(flank, [(160, 450), (160, 178)], x, y, 2.0)
    flank_line = (1 - _smooth(0.0, 5.5, _away(_spline(flank), x, y))) * (y > 170) * (y < 448)
    out = [("belly", 1.0),
           ("pale", f * bib_pale * 0.90),
           ("gold", f * bib_mid * 0.95),
           ("orange", f * bib_deep * (0.75 + 0.25 * _smooth(0, 50, 62 - x))),
           ("back", f * (1 - _joined(1 - sides, _round(x, front, r), y, SIDE["king"]))),
           ("head", f * flank_line * 0.88),
           ("head", f * black),
           ("orange", f * spoon_mask * 0.98),
           ("gold", f * spoon_mask * _smooth(132, 168, y) * 0.45)]
    # Back: silvery-slate mantle, jet-black cap, and black-bordered tangerine ear spoon peeking around sides
    nape = np.interp(x, [0, 14, 26, 40, 52, 66, 86], [114, 115.5, 118, 122, 126.5, 131, 136])
    back_ear = [(99, 102), (68, 102), (62, 108), (58, 120), (60, 136), (66, 150), (75, 162), (86, 170), (99, 174)]
    b_ear = _area(back_ear, [], x, y, 1.8)
    out += [("back", b),
            ("head", b * (1 - _smooth(-2.2, 2.2, y - nape))),
            ("head", b * (1 - _smooth(0.0, 5.0, _away(_spline(back_ear), x, y))) * (y > 100) * (y < 176) * 0.85),
            ("orange", b * b_ear * 0.95),
            ("gold", b * b_ear * _smooth(136, 168, y) * 0.40)]
    return out + [("belly", 1.0 * (y > 489.3))]


def royal(x, y, front, r):
    # Real-life Royal Penguin (Eudyptes schlegeli): CLEAN WHITE face, cheeks, chin & belly with a
    # subtle pale-silver cheek contour under the dark charcoal crown — unmistakably distinct from Macaroni!
    face = [(0, 206), (16, 195), (32, 184), (48, 179), (62, 182), (73, 194), (78, 212), (79, 236),
            (80, 262), (86, 290), (96, 320), (105, 352), (110, 384), (110, 416), (102, 446), (88, 470), (66, 485)]
    white = _area(face, [(-5, 496), (-5, 206)], x, y, 1.8, 0.9)
    # Subtle pale-silver chin/jaw shadow so the white face reads cleanly against the snow-white chest
    jaw = (1 - _smooth(0.0, 10.0, np.abs(y - 252.0))) * (x < 64.0) * front
    white = _joined(front * white, _round(x, front, r), y, SIDE["royal"])
    return [("back", 1.0), ("belly", white), ("cheek_shade", jaw * white * 0.45), ("belly", 1.0 * (y > 486.5))]


_GENTOO_DECAL = None


def _sample_gentoo_decal(u, v):
    """Bilinear-sample tools/gentoo_bonnet_decal.png alpha at u,v in [-1, 1]."""
    global _GENTOO_DECAL
    if _GENTOO_DECAL is None:
        import os, bpy
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "gentoo_bonnet_decal.png")
        im = bpy.data.images.load(path, check_existing=False)
        w, h = im.size
        px = np.empty(w * h * 4, np.float32)
        im.pixels.foreach_get(px)
        # Flip vertically so row 0 = v=-1 (top of PNG) and row h-1 = v=+1 (bottom of PNG)
        _GENTOO_DECAL = px.reshape(h, w, 4)[::-1, :, 3].copy()
        bpy.data.images.remove(im)
    img = _GENTOO_DECAL
    h, w = img.shape
    in_bounds = (u >= -1.0) & (u <= 1.0) & (v >= -1.0) & (v <= 1.0)
    fx = np.clip((u * 0.5 + 0.5) * (w - 1), 0.0, w - 1.001)
    fy = np.clip((v * 0.5 + 0.5) * (h - 1), 0.0, h - 1.001)
    x0 = fx.astype(np.int32)
    y0 = fy.astype(np.int32)
    tx = fx - x0
    ty = fy - y0
    a00 = img[y0, x0]
    a10 = img[y0, x0 + 1]
    a01 = img[y0 + 1, x0]
    a11 = img[y0 + 1, x0 + 1]
    val = (a00 * (1 - tx) + a10 * tx) * (1 - ty) + (a01 * (1 - tx) + a11 * tx) * ty
    return np.where(in_bounds, val, 0.0)


def gentoo(x, y, front, r):
    # Gentoo Penguin matching art/concepts/20_gentoo_penguin.jpg from all 4 angles:
    # 1. Clean pear-shaped snow-white belly starting smoothly below the charcoal throat, seamless at bottom
    bib = [(0, 264), (20, 263), (40, 261), (58, 266), (72, 279), (84, 302), (96, 336),
           (105, 374), (107, 408), (102, 438), (92, 462), (76, 480), (54, 490)]
    belly = _area(bib, [(-5, 496), (-5, 264)], x, y, 1.4, 0.4)
    ang = _round(x, front, r)
    belly = _joined(front * belly, ang, y, SIDE["gentoo"])
    # 2. 2D Bonnet Decal (tools/gentoo_bonnet_decal.png) projected orthogonally onto the top-front skull!
    #    Zero polar pinching, silky-smooth crown arch, plump teardrop ear-pads crossing/framing both eyes!
    f = np.sqrt(np.maximum(0.0, r * r - x * x)) * np.where(front, 1.0, -1.0)
    dy = 196.0 - y
    tilt = math.radians(12.0)
    ct, st = math.cos(tilt), math.sin(tilt)
    up_proj = dy * ct + f * st
    v_proj = f * ct - dy * st
    u_decal = x / 78.0
    v_decal = v_proj / 92.0 - 0.04
    # Clean bottom cutoff right across eye height (y <= 198, sloping slightly up toward back of head)
    bottom_y = 197.5 - 6.0 * _smooth(40.0, -10.0, f)
    bonnet = _sample_gentoo_decal(u_decal, v_decal) * _smooth(2.0, 10.0, up_proj) * (1.0 - _smooth(bottom_y - 2.0, bottom_y + 2.0, y))
    return [("back", 1.0), ("belly", belly), ("white", bonnet), ("belly", 1.0 * (y > 486.5))]


MARKINGS = {
    "gentoo": gentoo, "emperor": emperor, "magellanic": magellanic, "macaroni": macaroni, "chinstrap": chinstrap,
    "adelie": adelie, "little_blue": little_blue, "king": king, "royal": royal,
}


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
        elif kind == "king":
            # vivid orange-coral lower mandible stripe running long along the sleek black bill
            middle = 0.46 - 0.22 * _smooth(0.20, 0.72, u)
            deep = 0.14 * (1 - _smooth(0.22, 0.78, u)) + 0.018
            layers.append(("coral", (1 - _smooth(0.82, 1.08, np.abs(v - middle) / deep)) * (u < 0.78) * _smooth(0.08, 0.16, u)))
            shade = one
        elif kind == "adelie":
            # dark tip on the short reddish-terracotta beak
            layers.append(("under", _smooth(0.50, 0.72, u)))
        elif kind == "royal":
            # subtle fleshy pink gape at the base of the beak (real Royal penguin detail!)
            layers.append(("pink", (1 - _smooth(0.08, 0.20, u)) * _smooth(0.35, 0.55, v)))
        elif kind == "gentoo":
            # Sleek charcoal upper culmen tapering toward the tip, vibrant terracotta-orange lower mandible
            # clearly visible on the sides and lower bill (matching 20_gentoo_penguin.jpg!)
            culmen = 0.535 - 0.19 * _smooth(0.18, 0.85, u)
            orange_lower = _smooth(-0.025, 0.025, culmen - v)
            layers = [("beak", one), ("under", orange_lower)]
            shade = 1.0 - 0.25 * line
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
            c = np.array(row[min(look, len(row) - 1)] if isinstance(row, list) else row, float)
            c = c * (shade if name != "body" else dark if isinstance(row, list) else light)[..., None]
        q = (np.ones(u.shape) * share)[..., None]
        out = out * (1 - q) + c * q
    return out / 255
