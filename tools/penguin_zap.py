"""The zapped reaction, for any kind of penguin: the cartoon `skeleton` mesh on the kind's own
bones, and the `zapped` clip. Nothing else in the build changes. build_penguin.py calls add()
just before make_moves():

    sys.path.insert(0, HERE); import penguin_zap; penguin_zap.add(globals(), rig)

Everything is in build_penguin.py's sheet (pixels, y down) and goes through its Build and P(),
so a kind's own map moves it too. Sizes come from the kind's outline, bones, flippers, eyes,
beak and feet. check() prints how deep inside the body the bones stay in every clip: call it
after make_moves(), before the draft body is removed, with the finished body and its Build.
"""
import math
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

FRAMES = 22             # at 24 a second: 0.917 s
OUT_BY = 3              # the star is fully out (a little past it)
HELD_TO = 15            # and starts to relax here
# Corners with this u are the dark holes of the eyes; everything else is bone.
BONE, HOLE = (0.25, 0.5), (0.75, 0.5)


def build_skeleton(g):
    Build, KIND, bend, mix, smooth = (g[n] for n in ("Build", "KIND", "bend", "mix", "smooth"))
    bones = KIND["bones"]
    b = Build("skeleton")
    radius = lambda y: g["at_arc"](g["arc_of"](y))[0]
    top = float(g["YS"][-1])
    body_w = lambda i, j, p: bend(p[2])
    head_w = lambda i, j, p: {"head": 1.0}

    def ring(centre, a, bb, n):
        """Round centre, on the two half-axes."""
        return [np.array(centre, float) + np.array(a) * math.cos(t) + np.array(bb) * math.sin(t)
                for t in (2 * math.pi * k / n for k in range(n))]

    def part(name, rows, weight, start, finish, uvf=lambda i, j: BONE):
        b.begin()
        b.grid(rows, weight, uvf, start=start, finish=finish)
        b.end(name)

    def rod(name, path, sizes, weight, n=5, flat=1.0, side=(0, 1, 0)):
        """A round-ended bone along path. sizes are its half widths; flat is thickness to width,
        and side is roughly the way its width runs."""
        path = [np.array(p, float) for p in path]
        rows = []
        for k, p in enumerate(path):
            t = path[min(k + 1, len(path) - 1)] - path[max(k - 1, 0)]
            t /= np.linalg.norm(t)
            w = np.array(side, float) - t * np.dot(side, t)
            w /= np.linalg.norm(w)
            rows.append(ring(p, w * sizes[k], np.cross(t, w) * sizes[k] * flat, n))
        first, last = path[0] - path[1], path[-1] - path[-2]
        part(name, rows, weight, path[0] + first / np.linalg.norm(first) * sizes[0] * 0.55,
             path[-1] + last / np.linalg.norm(last) * sizes[-1] * 0.55)

    # ---------------- the skull: round on top, a little narrower at the cheeks
    eyes = KIND.get("eyes", {"at": (31.2, 181)})
    eye_y = eyes["at"][1]
    crown, chin = top + 24, eye_y + 48
    mid, tall = (crown + chin) / 2, (chin - crown) / 2
    wide = radius(eye_y) - 26

    def skull(theta, y, off=0.0):
        s = max(-1.0, min(1.0, (y - mid) / tall))
        r = min(wide * math.sqrt(max(0.0, 1 - abs(s) ** 2.3)) * (1 - 0.14 * max(0.0, s)), radius(y) - 10) + off
        return np.array([r * math.sin(math.radians(theta)), 3 + r * math.cos(math.radians(theta)), y])
    n = 16
    part("skull", [[skull(360 * j / n, mid + tall * s) for j in range(n)] for s in (-0.90, -0.62, -0.24, 0.16, 0.54, 0.86)],
         head_w, np.array([0, 3, crown]), np.array([0, 3, chin]))
    # big round eye holes, laid just over it
    n = 11
    for side, tag in ((1, "r"), (-1, "l")):
        hw, hh = wide * 0.27, tall * 0.35

        def hole(k, a, off, side=side):
            return skull(side * 33 + math.degrees(hw * k * math.cos(a) / wide), eye_y - 4 - hh * k * math.sin(a), off)
        part("hole_" + tag, [[hole(1.0, 2 * math.pi * j / n, o) for j in range(n)] for o in (-3.0, 4.0)], head_w,
             None, hole(0, 0, 6.0), lambda i, j: HOLE)
    # its beak, inside the beak
    beak = KIND.get("beak", [(92, 27.5, 18.5, 19, 201), (133, 14.5, 9.5, 8.5, 202.8), (143, 7, 5, 4.5, 203.4)])
    tip = KIND.get("beak_tip", (0, 148.5, 204.5))

    def bill(f, k):
        return float(np.interp(f, [r[0] for r in beak], [r[k] for r in beak]))
    f0, f1 = beak[0][0], tip[1]
    stops = [(wide * 0.72, 0.80), (f0 + (f1 - f0) * 0.12, 0.74), (f0 + (f1 - f0) * 0.52, 0.72), (f0 + (f1 - f0) * 0.80, 0.62)]
    part("bill", [ring((0, f, bill(f, 4)), (bill(f, 1) * k, 0, 0), (0, 0, min(bill(f, 2), bill(f, 3)) * k), 8) for f, k in stops],
         head_w, None, np.array([0, f1 - 7, bill(f1, 4) + 0.5]))

    # ---------------- the spine: chunky beads, from the skull to the pelvis
    hips = bones["foot_r"][0][2] - 64
    up = chin - 8
    beads, rows = 6, []

    def back(y):
        return -min(34.0, radius(y) * 0.3)
    step = (hips - up) / beads
    for k in range(beads):
        for t, r in ((0.16, 11.0), (0.5, 19.0), (0.84, 11.0)) if k else ((0.5, 18.0), (0.84, 11.0)):
            y = up + (k + t) * step
            rows.append(ring((0, back(y), y), (r, 0, 0), (0, r * 0.85, 0), 6))
    part("spine", rows, body_w, np.array([0, back(up), up]), np.array([0, back(hips), hips]))

    # ---------------- three pairs of ribs, biggest in the middle
    for k, (t, size, drop) in enumerate(((0.21, 0.86, 10), (0.43, 1.0, 16), (0.65, 0.88, 16))):
        y0 = up + t * (hips - up)
        for side, tag in ((1, "r"), (-1, "l")):
            path = []
            for a in (4, 34, 64, 94, 124, 150):
                y = y0 + drop * math.sin(math.radians(a)) * 1.2
                r = (radius(y) - 30) * size
                f = back(y0) * 0.5 - math.cos(math.radians(a)) * r * 0.62
                path.append((side * math.sin(math.radians(a)) * r, max(f, back(y0) - 22), y))
            rod(f"rib_{tag}_{k}", path, (8, 9.5, 10, 10, 9, 6.5), body_w, 5, 1.0, (0, 0, 1))

    # ---------------- pelvis and tail
    hip_f = back(hips) * 0.6
    part("pelvis", [ring((0, hip_f, hips + dy), (w, 0, 0), (0, d, 0), 8)
                    for dy, w, d in ((-11, 40, 20), (3, 54, 27), (17, 36, 21))],
         body_w, np.array([0, hip_f, hips - 17]), np.array([0, hip_f, hips + 23]))
    tail_y = KIND.get("tail", {"y": 440})["y"]
    end = -float(g["skin"](180, tail_y)[1])       # how far back the tail is pulled out of the body
    base = radius(tail_y) * 0.55

    def tail_w(i, j, p):
        return mix(bend(p[2]), {"tail": 1.0}, smooth(end * 0.5, end * 0.9, -p[1]))
    rod("tailbone", [(0, -base - (end - base) * t, tail_y + dy) for t, dy in ((0.0, -8), (0.28, -4), (0.56, -1))],
        (13, 10, 6), tail_w, 6, 0.75, (1, 0, 0))

    # ---------------- flippers: an upper bone, and a broad, rounded hand
    rows_of = KIND["flipper"]
    ys = [r[2] for r in rows_of]
    share = [0.0, 0.30, 0.75, 1.0, 1.0, 1.0, 1.0, 1.0]      # as flipper_weight()
    for side, tag in ((1, "r"), (-1, "l")):
        def wing_w(i, j, p, bone="flipper_" + tag):
            return mix(bend(p[2]), {bone: 1.0}, float(np.interp(p[2], ys, share[:len(ys)])))

        for name, spans in (("upper", ((0.12, 0.40), (0.20, 0.30), (0.36, 0.28), (0.45, 0.40))),
                            ("hand", ((0.50, 0.40), (0.58, 0.36), (0.74, 0.52), (0.88, 0.52)))):
            path, sizes = [], []
            for t, k in spans:
                x, f, y, _, ch = (float(np.interp(t * (len(rows_of) - 1), range(len(rows_of)), c)) for c in zip(*rows_of))
                path.append((side * x, f, y))
                sizes.append(ch * k)
            rod(f"{name}_{tag}", path, sizes, wing_w, 5, 0.66)

    # ---------------- stubby legs, and three round toes on each foot. Where they go comes from the
    # kind's values (KIND["feet"]), never the foot's mesh. The body carries the top of the ankle
    # (its "held"), so the leg is weighted the same way. check_feet() says if they fit.
    feet = KIND["feet"]
    big = feet["size"]
    toes = dict({"out": 24, "side": 54, "middle": 63, "thick": 1.0, "leg": 9.0}, **KIND.get("zap_feet", {}))
    for side, tag in ((1, "r"), (-1, "l")):
        bone = "foot_" + tag
        yaw = math.radians(feet["turn"]) * side

        def put(u, v, h, side=side, yaw=yaw):
            u, v, h = u * big, v * big, h * big
            return np.array([side * feet["at"][0] + u * math.cos(yaw) + v * math.sin(yaw),
                             feet["at"][1] - u * math.sin(yaw) + v * math.cos(yaw), 522 - h])

        def leg_w(i, j, p, bone=bone):
            return mix(bend(p[2]), {bone: 1.0}, smooth(522 - feet["top"] * big, 522 - 0.5 * feet["rise"] * big, p[2]))
        ankle = put(feet["ankle"][0] * side, feet["ankle"][1], feet["rise"] * 0.62)
        hip = np.array([side * 34, hip_f, hips + 4])
        knee = hip * 0.45 + ankle * 0.55
        rod("leg_" + tag, [hip, knee, ankle], [11, toes["leg"] * big, toes["leg"] * big], leg_w, 6)
        for k, (u, v) in enumerate(((-toes["out"], toes["side"]), (0, toes["middle"]), (toes["out"], toes["side"]))):
            rod(f"toe_{tag}_{k}", [put(u * 0.22, -10, 18), put(u, v, 8.5)],
                (7 * toes["thick"] * big, 5.8 * toes["thick"] * big),
                lambda i, j, p, bone=bone: {bone: 1.0}, 4, 0.75, (math.cos(yaw), -math.sin(yaw), 0))
    return b


def make_material(bpy):
    """Only so the mesh has one: the game draws it with zap.gdshader."""
    m = bpy.data.materials.new("skeleton")
    m.use_nodes = True
    m.use_backface_culling = True
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (1.0, 0.93, 0.76, 1.0)
    p.inputs["Roughness"].default_value = 0.6
    return m


def make_zapped(g):
    AIR, STAND, mixed, smooth = g["AIR"], g["STAND"], g["mixed"], g["smooth"]
    star = dict(STAND, body=(5, 0, 0), neck=(14, 0, 0), head=(33, 0, 0), r=(128, -4, -62, 0.03, 0.035), l=(128, -4, -62, 0.03, 0.035),
                fr=(78, 0.02, 0.03, 62, 0.075), fl=(78, 0.02, 0.03, 62, 0.075))
    gathered = dict(STAND, body=(-5, 0, 0), neck=(-4, 0, 0), head=(-4, 0, 0), r=(62, 8, -35), l=(62, 8, -35),
                    fr=(40, 0.04, 0.03, 14, 0.01), fl=(40, 0.04, 0.03, 14, 0.01))

    def move(st, t):
        k = t * FRAMES
        if k >= FRAMES - 0.001:
            return g["MOVES"]["trick_1"][1](st, 0.0)        # exactly the shared air pose
        # out fast, a little too far, and back to the star
        out = smooth(0, OUT_BY, k) + 0.10 * math.exp(-((k - OUT_BY - 0.4) / 1.1) ** 2)
        s = mixed(gathered, star, out)
        s["r"] = s["l"] = mixed(gathered, star, min(out, 1.0))["r"]     # (any further would pinch the shoulders)
        # small, sharp shivers: there and back every 3 frames, the two sides against each other
        shake = smooth(OUT_BY, OUT_BY + 1, k) * (1 - smooth(HELD_TO - 3, HELD_TO + 1, k))
        v = shake * (1, -0.75, -0.35)[int(k + 0.001) % 3]

        def add(a, *d):
            return tuple(x + (d[n] if n < len(d) else 0) for n, x in enumerate(a))
        s["r"], s["l"] = add(s["r"], 5 * v, 0, 4 * v), add(s["l"], -5 * v, 0, 4 * v)
        s["fr"], s["fl"] = add(s["fr"], 0, 0, 0, 5 * v), add(s["fl"], 0, 0, 0, -5 * v)
        s["head"] = add(s["head"], 1.5 * v, 2.5 * v, 1.5 * v)
        st.air(mixed(s, AIR, smooth(HELD_TO, FRAMES, k)))
    return move


def add(g, rig):
    import bpy
    b = build_skeleton(g)
    ob = g["make_object"](b, make_material(bpy), rig)
    print("TRIS skeleton", sum(len(f) - 2 for f in b.f), "BONES", sorted({n for w in b.w for n in w}))
    g["MOVES"]["zapped"] = (FRAMES, make_zapped(g), False)
    g["ZAP"] = (ob, b)


def surrounded(tr, p):
    """Whether most of five rays say a closed shell is round p: one can slip along an edge and miscount."""
    odd = 0
    for d in ((0.137, 0.291, 0.947), (-0.643, 0.551, -0.532), (0.9, 0.1, -0.3), (-0.2, -0.9, 0.35), (0.3, -0.5, -0.8)):
        d, o, n = Vector(d).normalized(), p.copy(), 0
        while n < 60:
            hit = tr.ray_cast(o, d)
            if hit[0] is None:
                break
            n, o = n + 1, hit[0] + d * 1e-5
        odd += n % 2
    return odd >= 3


def check_fit(g, rig, body, parts, only=""):
    """How deep inside the body the bones stay (those whose names start with `only`), in every
    clip: the least, and where. Less than 0 is outside. Returns the least, in millimetres."""
    import bpy
    ob, b = g["ZAP"]
    worst = (9e9,)
    shells = [p for p in parts.parts if not p.startswith("eye")]
    for name in [a.name for a in bpy.data.actions]:
        first, last = bpy.data.actions[name].frame_range
        low = (9e9,)
        for k in range(int(first), int(last) + 1, 1 if name == "zapped" else 2):
            g["at_frame"](rig, name, k)
            skin, bones = g["posed"](body), g["posed"](ob)
            # (a flipper and the beak are open at one end, so they go by the nearest face)
            trees = [(g["part_tree"](skin, parts, p), p[:7] == "flipper" or p == "beak") for p in shells]
            for part, (v0, v1, _, _) in b.parts.items():
                for i in range(v0, v1) if part.startswith(only) else ():
                    depth = []
                    for tr, is_open in trees:
                        co, nrm, _, off = tr.find_nearest(bones[i])
                        within = (bones[i] - co).dot(nrm) < 0 if is_open else surrounded(tr, bones[i])
                        depth.append(off if within else -off)
                    low = min(low, (max(depth), name, k, part))
        print("COVER %-15s least %6.1f mm at frame %s, %s" % (name, low[0] * 1000, low[2], low[3]))
        worst = min(worst, low)
    print("COVER WORST %s%.1f mm: %s frame %s, %s" % (only and only + "* ", worst[0] * 1000, *worst[1:]))
    return worst[0] * 1000


def check_feet(g, rig, body, parts):
    """Run this again whenever the feet, legs or ankle weights change."""
    return min(check_fit(g, rig, body, parts, "toe_"), check_fit(g, rig, body, parts, "leg_"))


def check(g, rig, body, parts):
    import bpy
    b = g["ZAP"][1]
    check_fit(g, rig, body, parts)
    # inside-out faces: from just off each face, its own closed part must not be round it
    bad, rest = 0, [Vector(v) for v in b.v]
    for part, (_, _, f0, f1) in b.parts.items():
        if part[:4] in ("hole", "bill"):        # open underneath, where they meet the skull
            continue
        # (cut up as below, or a bent face's middle can lie under its own skin)
        tr = BVHTree.FromPolygons(rest, [(f[0], f[m], f[m + 1]) for f in b.f[f0:f1] for m in range(1, len(f) - 1)])
        for f in b.f[f0:f1]:
            for m in range(1, len(f) - 1):
                p, q, r = rest[f[0]], rest[f[m]], rest[f[m + 1]]
                nrm = (q - p).cross(r - p)
                if nrm.length > 1e-10 and g["is_inside"](tr, (p + q + r) / 3 + nrm.normalized() * 2e-4):
                    bad += 1
                    print("INSIDE OUT", part)
    print("INSIDE OUT", bad)
    for k in range(FRAMES + 1):
        g["at_frame"](rig, "zapped", k)
        pts = g["posed"](body)
        a, z = parts.parts["torso"][:2]
        mid = sum((pts[i] for i in range(a, z)), Vector()) / (z - a)
        print("ZAPPED", k, "low %.3f high %.3f half width %.3f centre off %.3f" % (
            min(p.z for p in pts), max(p.z for p in pts), max(abs(p.x) for p in pts), mid.length))
