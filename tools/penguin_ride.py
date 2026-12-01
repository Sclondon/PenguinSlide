"""The `ride` clip: the penguin lies on the shark's back and holds its fin with both flippers.

An add-on to build_penguin.py, which calls add() just before make_moves():

    sys.path.insert(0, HERE); import penguin_ride; penguin_ride.add(globals())

It adds one row to MOVES, so it's made like every other belly clip: from the penguin's own body
and bones, whatever kind it is. Nothing else changes.

In the clip the origin is the penguin's usual one and its belly rests BACK below it, as in `slide`.
The shark is built round that: its back is there, and its fin is between the flippers' tips. Both
tips stay on GRIP while the body bounces, so they never slide. build_shark.py reads the numbers
below; scripts/shark_ride.gd and shaders/shark.gdshader have GRIP too.

The flippers are short and the body is round, so the shoulders also move toward the belly (as in
trick_3's clap). ease() finds the smallest move that keeps each flipper out of the body, so it
suits every kind.
"""
import math
import types

import numpy as np
from mathutils import Quaternion, Vector
from mathutils.bvhtree import BVHTree

FRAMES = 19                 # at 24 a second: 0.79 s
GRIP = (0.0, 0.79, -0.43)   # between the two tips: across, forward, up (metres, Blender's axes)
# half the fin's thickness, at these distances forward, at the grip's height (build_shark.py
# prints it): the flippers press PRESS into it, so no gap shows
FIN = ([0.69, 0.74, 0.79, 0.84, 0.90], [0.0, 0.023, 0.0489, 0.0546, 0.059])
PRESS = 0.003
BACK = -0.70                # the shark's back under the penguin
BOUNCE = 0.016              # how far the belly lifts, from its lowest
CHEST = 17.0                # degrees the body is tipped up, as the shark's back slopes
HEAD = 62.0
SHOULDER = 0.235            # how far forward the shoulders are
LONGEST = 0.16              # metres the flippers may stretch, as in the clap
TWIST = -14.0               # degrees each flipper is turned about its own length
PAST = 0.05                 # how far the end of each flipper reaches past the grip
_ease = {}


def spec_of(m, t):
    a = 2 * math.pi * t
    return dict(m.BELLY, body=(CHEST + 0.8 * math.sin(a), 0, 1.2 * math.sin(a)),
                head=(HEAD + 1.6 * math.sin(a - 0.7), 0, -1.0 * math.sin(a)),
                fr=(84 + 5 * math.sin(a - 1.0), 0.085, 0.03, 12, 0.0),
                fl=(84 + 5 * math.sin(a + 1.6), 0.085, 0.03, 12, 0.0))


def place(m, st, t):
    """Where the root goes: the belly on the back, and the shoulders at SHOULDER, so every kind
    is as near the fin."""
    at, _ = st.ground(spec_of(m, t), forward=0.0)
    if "forward" not in _ease:
        pb = st.rig.pose.bones["neck"]
        _ease["forward"] = SHOULDER - (pb.matrix @ pb.bone.matrix_local.inverted()
                                       @ st.rig.data.bones["flipper_r"].head_local).y
        print("RIDE moved %.3f m forward" % _ease["forward"])
    return at + Vector((0, _ease["forward"], BOUNCE * 0.5 * (1 - math.cos(2 * math.pi * t))))


def end_of(m, st, tag):
    """How far a flipper reaches from its shoulder, at rest."""
    bone = st.rig.data.bones["flipper_" + tag]
    axis = m.along(st.rig, tag)
    a, z = st.b.parts["flipper_" + tag][:2]
    return max((st.b.v[i] - bone.head_local).dot(axis) for i in range(a, z))


def hold(m, st, tag, side, out, down, middle):
    """Turns a flipper so that it lies against the fin, flat side in, with its shoulder moved
    out and toward the belly. middle is how far its own middle is from the fin's. Returns how far it still is from the fin (metres)."""
    neck = st.rig.pose.bones["neck"]
    back = (neck.matrix @ neck.bone.matrix_local.inverted()).inverted()
    bone = st.rig.data.bones["flipper_" + tag]
    axis = m.along(st.rig, tag)
    move = Vector((side * out, down, 0))
    target = back @ Vector((side * middle, GRIP[1], GRIP[2]))
    span = target - (bone.head_local + move)
    # down along the side, then round to the front, keeps the flat side in
    front = m.rx(90)
    q = (front @ axis).rotation_difference(span.normalized()) @ front @ Quaternion(axis, math.radians(side * TWIST))
    need = span.length - (end_of(m, st, tag) - PAST)
    more = min(LONGEST, max(0.0, need))
    if need < 0:            # longer flippers reach further past the fin
        more = max(need, -0.06)
    pb = st.rig.pose.bones["flipper_" + tag]
    rest = pb.bone.matrix_local.to_quaternion()
    pb.rotation_quaternion = rest.inverted() @ q @ rest
    pb.location = rest.inverted() @ (span.normalized() * more + move)
    return need - more


def gap(m, st, tag):
    """How far a flipper is from the fin (metres; less than 0: into it)."""
    pts = m.posed(st.body)
    a, z = st.b.parts["flipper_" + tag][:2]
    return min(abs(pts[i].x) - float(np.interp(pts[i].y, *FIN)) for i in range(a, z) if pts[i].y > FIN[0][0])


def in_body(m, st, tag):
    """How deep the outer part of a flipper is in the body (metres)."""
    pts = m.posed(st.body)
    a, z, f0, f1 = st.b.parts["torso"]
    tree = BVHTree.FromPolygons(pts, [tuple(st.b.f[i]) for i in range(f0, f1)])
    bone = st.rig.data.bones["flipper_" + tag]
    axis, long = m.along(st.rig, tag), end_of(m, st, tag)
    deep = 0.0
    a, z = st.b.parts["flipper_" + tag][:2]
    for i in range(a, z):
        if (st.b.v[i] - bone.head_local).dot(axis) > 0.45 * long:
            co, n, _, d = tree.find_nearest(pts[i])
            if (pts[i] - co).dot(n) < 0:
                deep = max(deep, d)
    return deep


def ease(m, st):
    """The smallest move of the shoulders (out, toward the belly) that keeps the flippers out."""
    import bpy
    best = None
    for out in (0.0, 0.02, 0.04, 0.06):
        for down in (0.0, 0.04, 0.08, 0.12, 0.16, 0.20):
            short = hold(m, st, "r", 1, out, down, 0.09)
            bpy.context.view_layer.update()
            score = 12 * max(0.0, in_body(m, st, "r") - 0.004) + 12 * max(0.0, short) + 0.6 * (out + down)
            if best is None or score < best[0]:
                best = (score, out, down, in_body(m, st, "r"), short)
    print("RIDE shoulders out %.2f, down %.2f: %.3f m in the body, %.3f m short of the fin" % best[1:])
    middle = 0.09
    for _ in range(5):
        short = hold(m, st, "r", 1, *best[1:3], middle)
        bpy.context.view_layer.update()
        off = gap(m, st, "r") + PRESS
        middle -= off
    hold(m, st, "r", 1, *best[1:3], middle)
    bpy.context.view_layer.update()
    print("RIDE gap to the fin %.4f m, %.4f m in the body" % (gap(m, st, "r"), in_body(m, st, "r")))
    return best[1], best[2], middle


def make(m):
    import bpy

    def move(st, t):
        at = place(m, st, t)
        st.put(spec_of(m, t), at)
        if "at" not in _ease:
            _ease["at"] = ease(m, st)
        for tag, side in (("r", 1), ("l", -1)):
            hold(m, st, tag, side, *_ease["at"])
        bpy.context.view_layer.update()
    return move


def add(g):
    """g: build_penguin.py's globals()."""
    m = types.SimpleNamespace(**g)
    g["MOVES"]["ride"] = (FRAMES, make(m), True)
