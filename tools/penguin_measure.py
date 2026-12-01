"""More checks on a built kind, for build_penguin.py --measure. Nothing is changed.

SIZE      how tall and wide it is, standing and sliding, and how far it is past the game's capsule
WINDING   faces whose normals and winding disagree, and parts that are inside out
SKIN      skin that a piece covers at rest and that comes through it in a pose
PINCH     how much the torso's faces shrink, at every second frame of every clip
"""
import bpy, math
from mathutils import Vector
from mathutils.bvhtree import BVHTree

# the game's capsule, from scenes/Penguin.tscn
RADIUS, HALF = 0.45, 0.25
POSES = [("stand", 1), ("slide", 0), ("tuck", 5)]
HEADWEAR = ("hat", "goggles", "earmuffs")


def run(m, rig, objs, builds):
    body, bb = objs["penguin"], builds["penguin"]
    kind = m.KIND_ID

    # ---- sizes. The capsule stands upright whatever the pose
    for clip, k in POSES + [("slide_left", 0), ("butt_slide", 6)]:
        m.at_frame(rig, clip, k)
        pts = m.posed(body)
        a, z = bb.parts["torso"][:2]
        out = 0.0
        for i in range(a, z):
            p = pts[i]
            up = min(HALF, max(-HALF, p.z))
            out = max(out, (p - Vector((0, 0, up))).length - RADIUS)
        box = [(min(p[c] for p in pts), max(p[c] for p in pts)) for c in range(3)]
        torso = [(min(pts[i][c] for i in range(a, z)), max(pts[i][c] for i in range(a, z))) for c in range(3)]
        side = max(abs(torso[0][0]), abs(torso[0][1])) - RADIUS
        print(f"SIZE {kind} {clip}: top {box[2][1] - m.GROUND:.3f} m over the ground; torso {torso[0][1] - torso[0][0]:.3f} wide, "
              f"{torso[1][1] - torso[1][0]:.3f} deep (forward {torso[1][1]:.3f}, back {torso[1][0]:.3f}); with flippers {box[0][1] - box[0][0]:.3f}, "
              f"front {box[1][1]:.3f}, back {box[1][0]:.3f}; torso past the capsule: at the side {side * 1000:.0f} mm, anywhere {out * 1000:.0f} mm")

    # ---- winding: each closed part has an even number of skins beyond every face, and each
    # face's corner normals are on its own side
    rig.animation_data.action = None
    m.set_pose(rig, {})
    for name, ob in objs.items():
        b, me = builds[name], ob.data
        bad, flipped, degenerate = 0, 0, 0
        normals = me.corner_normals
        for poly in me.polygons:
            if poly.area < 1e-9:
                degenerate += 1
                continue
            n = sum((Vector(normals[c].vector) for c in poly.loop_indices), Vector())
            if n.dot(poly.normal) <= 0:
                flipped += 1
        notes = []
        for part in b.parts:
            _, _, f0, f1 = b.parts[part]
            tris = []
            for i in range(f0, f1):
                q = b.f[i]
                tris += [(q[0], q[k], q[k + 1]) for k in range(1, len(q) - 1)]
            edges = {}
            for t in tris:
                for k in range(3):
                    e = (t[k], t[(k + 1) % 3])
                    edges[e] = edges.get(e, 0) + 1
            holes = sum(1 for (p, q) in edges if (q, p) not in edges)
            twice = sum(1 for n in edges.values() if n > 1)
            if twice:
                notes.append(f"{part}: {twice} edges used twice the same way")
            if (name, part) in m.OPEN:
                continue
            if holes:
                notes.append(f"{part}: {holes} open edges")
            tree = BVHTree.FromPolygons(b.v, tris)
            for t in tris:
                p, q, r = (b.v[k] for k in t)
                n = (q - p).cross(r - p)
                if n.length < 1e-9:
                    continue
                o, d, hits = (p + q + r) / 3 + n.normalized() * 1e-5, n.normalized(), 0
                while hits < 40:
                    h = tree.ray_cast(o, d)
                    if h[0] is None:
                        break
                    hits, o = hits + 1, h[0] + d * 1e-5
                bad += hits % 2
        print(f"WINDING {kind} {name}: {len(me.polygons)} faces, {degenerate} with no area, normals against winding {flipped}, "
              f"triangles facing in {bad}{'; ' + '; '.join(notes) if notes else ''}")

    # ---- skin through the clothes. A point of the skin counts if a piece is over it at rest
    f0, f1 = bb.parts["torso"][2:]
    points = []         # (corner ids), the middle of each face
    for i in range(f0, f1):
        points.append(bb.f[i])

    def skin_at(pts, q):
        c = sum((pts[k] for k in q), Vector()) / len(q)
        n = Vector()
        for k in range(1, len(q) - 1):
            n += (pts[q[k]] - pts[q[0]]).cross(pts[q[k + 1]] - pts[q[0]])
        return c, n.normalized()

    def tree_of(name):
        b = builds[name]
        return BVHTree.FromPolygons(m.posed(objs[name]), [tuple(q) for q in b.f])

    covered = {}
    m.set_pose(rig, {})
    rest = m.posed(body)
    for name in builds:
        if name == "penguin" or name.startswith("crest"):
            continue
        tree = tree_of(name)
        covered[name] = [q for q in points for c, n in [skin_at(rest, q)] if tree.ray_cast(c, n, 0.12)[0] is not None]
    for clip, k in POSES:
        m.at_frame(rig, clip, k)
        pts = m.posed(body)
        line = []
        for name, qs in covered.items():
            tree = tree_of(name)
            through, deep = 0, 0.0
            for q in qs:
                c, n = skin_at(pts, q)
                if tree.ray_cast(c + n * 1e-4, n, 0.15)[0] is None:
                    back = tree.ray_cast(c - n * 1e-4, -n, 0.06)
                    if back[0] is not None:
                        through, deep = through + 1, max(deep, back[3] * 1000)
            line.append(f"{name} {through} of {len(qs)}" + (f" ({deep:.0f} mm)" if through else ""))
        print(f"SKIN {kind} {clip}: " + ", ".join(line))

    # ---- headwear against the beak and eyes, and the crests against headwear and body wear
    for clip, k in POSES + [("trick_1", 6), ("trick_3", 5)]:
        m.at_frame(rig, clip, k)
        pts = {n: m.posed(o) for n, o in objs.items()}
        out = []
        for h in HEADWEAR:
            for part in ("beak", "eye_r"):
                for hp in builds[h].parts:
                    if hp == "lens":
                        continue
                    n, deep = m.meeting(pts["penguin"], bb, "penguin", part, pts[h], builds[h], h, hp)
                    if n:
                        out.append(f"{part} and {h}/{hp} {n} pairs, {deep:.0f} mm")
        print(f"FACE {kind} {clip} {k}: " + ("; ".join(out) or "clear"))
        for crest, worn in (("crest", ("scarf", "jumper", "cape")), ("crest_tucked_hat", ("hat", "scarf", "jumper", "cape")),
                            ("crest_tucked_band", ("goggles", "earmuffs", "scarf", "jumper", "cape"))):
            if crest not in builds:
                continue
            out = []
            for name in worn:
                best = (0.0, 0, "")
                for cp in builds[crest].parts:
                    for wp in builds[name].parts:
                        n, deep = m.meeting(pts[crest], builds[crest], crest, cp, pts[name], builds[name], name, wp)
                        if n and (deep, n) > best[:2]:
                            best = (deep, n, f"{cp} and {wp}")
                out.append(f"{name} " + (f"{best[1]} pairs, {best[0]:.0f} mm ({best[2]})" if best[1] else "clear"))
            hidden = sum(1 for p in builds[crest].parts if p.endswith("_0")
                         for q in ("eye_r", "eye_l", "beak")
                         if m.part_tree(pts[crest], builds[crest], p).overlap(m.part_tree(pts["penguin"], bb, q)))
            print(f"CREST {kind} {crest} {clip} {k}: " + ", ".join(out) + f"; crosses eyes or beak {hidden}")

    # ---- the ankles: how narrow the ring where the foot meets the leg gets, beside rest, and how
    # deep the legs' tops stay in the body
    count = 2 * (len(m.KIND["feet"]["outline"]) - 1)
    thin, deep = {}, {}
    torso_of = lambda pts: m.part_tree(pts, bb, "torso")
    m.set_pose(rig, {})
    start = {}

    def ring(pts, foot, n):
        a = bb.parts[foot][0]
        return pts[a + n * count:a + (n + 1) * count]

    def narrow(r):
        c = sum(r, Vector()) / len(r)
        return min(((r[k] - r[(k + count // 2) % count]).length for k in range(count // 2)))
    def within(tree, p):
        """By most of nine directions: the folded tail crosses the skin, so one ray can miscount."""
        votes = 0
        for d in ((1, .2, .1), (-1, .1, .3), (.2, 1, .1), (.1, -1, .2), (.3, .2, 1), (.1, .3, -1), (1, 1, 1), (-1, 1, -1), (1, -1, -1)):
            d, o, n = Vector(d).normalized(), p.copy(), 0
            while n < 40:
                hit = tree.ray_cast(o, d)
                if hit[0] is None:
                    break
                n, o = n + 1, hit[0] + d * 1e-5
            votes += n % 2
        return votes >= 5

    for foot in ("foot_r", "foot_l"):
        start[foot] = [narrow(ring(m.posed(body), foot, n)) for n in (4, 5)]
    for clip in sorted(a.name for a in bpy.data.actions):
        last = int(bpy.data.actions[clip].frame_range[1])
        worst, least = 9.0, 999.0
        for k in range(0, last + 1, 2):
            m.at_frame(rig, clip, k)
            pts = m.posed(body)
            tree = torso_of(pts)
            for foot in start:
                worst = min(worst, min(narrow(ring(pts, foot, n)) / w for n, w in zip((4, 5), start[foot])))
                for q in ring(pts, foot, 6)[::4]:
                    d = tree.find_nearest(q)[3] * 1000
                    least = min(least, d if within(tree, q) else -d)
        thin[clip], deep[clip] = worst, least
    print(f"ANKLE {kind} (narrowest beside rest, legs' tops inside the body by at least): "
          + ", ".join(f"{c} {thin[c]:.2f}/{deep[c]:.0f} mm" for c in thin))

    # ---- pinching, at every frame of every clip
    f0, f1 = bb.parts["torso"][2:]

    def area(v, q):
        return sum(((v[q[j]] - v[q[0]]).cross(v[q[j + 1]] - v[q[0]]) for j in range(1, len(q) - 1)), Vector()).length
    whole = [area(bb.v, bb.f[i]) for i in range(f0, f1)]
    line = []
    for clip in sorted(a.name for a in bpy.data.actions):
        last = int(bpy.data.actions[clip].frame_range[1])
        small, count = 9.0, 0
        for k in range(0, last + 1, 2):
            m.at_frame(rig, clip, k)
            pts = m.posed(body)
            shares = [area(pts, bb.f[i]) / max(w, 1e-9) for i, w in zip(range(f0, f1), whole)]
            small, count = min(small, min(shares)), max(count, sum(1 for s in shares if s < 0.25))
        line.append(f"{clip} {small:.2f}/{count}")
    print(f"PINCH {kind} (smallest torso face beside rest, most faces under a quarter): " + ", ".join(line))
    rig.animation_data.action = None
    bpy.context.scene.frame_set(1)
    m.set_pose(rig, {})
