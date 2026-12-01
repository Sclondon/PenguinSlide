"""Builds the shark a racer rides (models/items/shark.glb) and its button icon.

    blender -b --factory-startup --python tools/build_shark.py

Saves tools/shark.blend (its picture is packed in it), models/items/shark.glb and
models/items/icon_shark.png. It uses build_items.py's parts, painters and icon camera, and
penguin_ride.py's numbers for where the penguin lies and holds on.

It started from GameCommon's blue shark (godot/blue-shark, build_blue_shark.py): where it's
deepest along its length, where the wrist of its tail is, its long swept pectorals, its tail
with a long upper lobe and a short lower one, and its blue back, brighter flank and pale belly.
It's about twice as deep and three times as wide, with a short round snout, and the first
dorsal is further forward and much bigger, to be held.

It faces Blender +Y (Godot -Z), in metres. Its origin is the penguin's while it rides: the
penguin's belly is at penguin_ride.BACK, and its flippers meet on the fin at penguin_ride.GRIP.
shaders/shark.gdshader bends it, but never between y 0.15 and 1.15, where the penguin holds on.
"""
import bpy, os, sys, math
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import build_items as B
import penguin_ride as ride

OUT = os.path.join(os.path.dirname(HERE), "models", "items")
C, step, mix = B.C, B.step, B.mix
NOSE = 1.86
ICON_BEND = 0.50                # how far the icon's shark curls

B.PAD = 12                      # every area's own colours run on this far past its UVs
B.ATLAS = np.full((B.TEX, B.TEX, 3), 0.5)
B.RECTS = {"body": (0, 0, 512, 288), "dorsal": (0, 288, 160, 112), "tail": (160, 288, 160, 112),
           "pectoral": (320, 288, 192, 112), "small": (0, 400, 160, 112), "eye": (160, 400, 112, 112)}

BACK_DEEP, BACK, FLANK, BELLY = C("1f4fa3"), C("2f6fd0"), C("5aa2ee"), C("fbf6ea")
DARK = C("173a7d")

# y, back, belly, half width
BODY = [(1.845, -.885, -1.005, .075), (1.80, -.825, -1.060, .150), (1.70, -.755, -1.130, .240),
        (1.52, -.685, -1.215, .345), (1.27, -.622, -1.285, .435), (.95, -.585, -1.328, .485),
        (.60, -.590, -1.330, .485), (.30, -.622, -1.305, .450), (0, -.672, -1.255, .395),
        (-.25, -.728, -1.200, .325), (-.50, -.800, -1.135, .235), (-.72, -.868, -1.065, .155),
        (-.90, -.895, -1.030, .110), (-1.00, -.905, -1.005, .070)]
WIDEST = .46        # of the way up from the belly


def body_rings(n, sides):
    rings = []
    for y, top, low, w in B.spline(BODY, n):
        mid = low + (top - low) * WIDEST
        ring = []
        for a in np.arange(sides) * 2 * math.pi / sides:
            c, s = math.cos(a), math.sin(a)
            ring.append((w * math.copysign(abs(s) ** .92, s), y, mid + ((top - mid) if c > 0 else (mid - low)) * c))
        rings.append(ring)
    return rings


def skin(P, U, V):
    y, z = P[..., 1], P[..., 2]
    col = mix(BACK_DEEP, BACK, step(0, .30, V))
    col = mix(col, FLANK, step(.24, .50, V) * .85)
    # one clean line to the pale belly: high on the cheek, and low at the tail
    line = .555 - .045 * step(1.1, 1.7, y) + .05 * step(.6, -.8, y) + .012 * np.sin(y * 5.0)
    col = mix(col, BELLY, step(line - .012, line + .012, V))
    # a small closed smile, lowest at the front
    smile = -1.046 + .080 * np.clip((1.82 - y) / .29, 0, 1.1) ** 2.2
    col = mix(col, DARK, (1 - step(.009, .017, np.abs(z - smile))) * step(1.515, 1.535, y))
    # three soft gills
    for g in (1.10, 1.02, .94):
        off = np.abs(y - (g + .9 * (z + .95) ** 2))
        col = mix(col, BACK_DEEP, .75 * (1 - step(.010, .020, off)) * (1 - step(.095, .12, np.abs(z + .945))))
    return col


def foil(m, rows, thick, normal, rect, painter, n=7, sides=8, cap=2):
    """A chubby fin: rows are (front edge, back edge) from the root out, the last one the middle
    of its rounded end. thick is half its thickness at the root and near its end."""
    normal = np.array(normal, float) / np.linalg.norm(normal)
    tip = np.array(rows[-1], float)
    flat = B.spline([np.concatenate([np.add(a, b) / 2, np.subtract(a, b) / 2]) for a, b in rows[:-1]], n)
    both = [(r, 1.0) for r in flat]
    for k in range(1, cap + 1):
        f = math.radians(90 * k / (cap + .6))
        both.append((np.concatenate([flat[-1][:3] + (tip - flat[-1][:3]) * math.sin(f), flat[-1][3:] * math.cos(f)]),
                     math.cos(f) ** .8))
    rings = []
    for i, (r, size) in enumerate(both):
        t = (thick[0] + (thick[1] - thick[0]) * min(1, i / (n - 1))) * size
        rings.append([r[:3] + r[3:] * math.cos(a) + normal * t * math.copysign(abs(math.sin(a)) ** .8, math.sin(a))
                      for a in (np.arange(sides) * 2 * math.pi / sides)])
    B.tube(m, rings, flat[0][:3], tip, rect, painter)


def tipped(a, b, at=.62):
    """One colour running into another, with a dark end."""
    return lambda P, U, V: mix(mix(a, b, step(.05, .55, U)), DARK, step(at, at + .22, U) * .85)


def upright(*rows):
    """Rows of a fin in the middle: (front y, its height, back y, its height)."""
    return [((0, f, z), (0, b, z2)) for f, z, b, z2 in rows]


def shark():
    m = B.Mesh()
    B.tube(m, body_rings(23, 18), (0, NOSE, -.945), (0, -1.03, -.955), "body", skin)
    # its back edge curves in, to leave room for a scarf or a collar under the penguin's chin
    foil(m, upright((1.60, -.78, .72, -.74), (1.545, -.64, .66, -.60), (1.45, -.46, .695, -.435),
                    (1.335, -.295, .81, -.29), (1.235, -.165, .925, -.17), (1.165, -.085, .985, -.09))
         + [(0, 1.035, -.015)], (.096, .042), (1, 0, 0), "dorsal", tipped(BACK_DEEP, BACK, .60), n=7, sides=10)
    # the tail: a long upper lobe and a short lower one
    foil(m, upright((-.72, -.93, -1.02, -1.00), (-.86, -.80, -1.13, -.93), (-1.01, -.58, -1.25, -.74),
                    (-1.15, -.36, -1.34, -.50), (-1.26, -.185, -1.39, -.28))
         + [(0, -1.42, -.085)], (.105, .070), (1, 0, 0), "tail", tipped(FLANK, FLANK, .74), n=6)
    foil(m, upright((-.76, -.98, -1.04, -.93), (-.90, -1.10, -1.14, -1.02), (-1.04, -1.205, -1.20, -1.14))
         + [(0, -1.215, -1.285)], (.090, .055), (1, 0, 0), "tail", None, n=4)
    for s in (1, -1):
        foil(m, [((s * .30, 1.14, -1.09), (s * .30, .58, -1.11)), ((s * .58, 1.04, -1.135), (s * .55, .55, -1.145)),
                 ((s * .86, .84, -1.145), (s * .80, .46, -1.15)), ((s * 1.08, .57, -1.12), (s * 1.01, .31, -1.125)),
                 (s * 1.165, .24, -1.10)],
             (.080, .042), (s * -.04, 0, 1), "pectoral", tipped(BACK, FLANK, .70) if s > 0 else None, n=5)
        foil(m, [((s * .16, -.22, -1.12), (s * .16, -.44, -1.08)), ((s * .25, -.30, -1.20), (s * .24, -.47, -1.17)),
                 (s * .31, -.50, -1.235)],
             (.040, .024), (1, 0, s * .6), "small", tipped(BACK, BACK, .7) if s > 0 else None, n=3, sides=6)
    # a small second dorsal, under the penguin's feet
    foil(m, upright((-.46, -.84, -.64, -.88), (-.50, -.765, -.66, -.80)) + [(0, -.665, -.735)],
         (.035, .022), (1, 0, 0), "small", None, n=3, sides=6)
    return m


def eyes(m, body):
    """Upright black ovals a little proud of the head, each with one white glint (painted)."""
    x0, y0, w, h = B.RECTS["eye"]
    u, v = np.meshgrid((np.arange(w) + .5 - B.PAD) / (w - 2 * B.PAD), (np.arange(h) + .5 - B.PAD) / (h - 2 * B.PAD))
    glint = np.hypot((u - .60) / .155, (v - .29) / .13)
    B.ATLAS[y0:y0 + h, x0:x0 + w] = mix(np.broadcast_to(C("17161c"), (h, w, 3)), C("ffffff"), 1 - step(.85, 1.1, glint))
    count = 12
    for s in (1, -1):
        at, n, _, _ = body.ray_cast(Vector((s * 3, 1.555, -.868)), Vector((-s, 0, 0)))
        n = (n if n.x * s > 0 else -n).normalized()
        fwd = (Vector((0, 1, 0)) - n * n.y).normalized()
        top = n.cross(fwd)
        if top.z < 0:
            top = -top
        verts, uvs = [at + n * .030], [(.5, .5)]
        for r, out in ((.62, .023), (1.0, -.004), (.95, -.035)):
            for k in range(count):
                a = 2 * math.pi * k / count
                verts.append(at + fwd * (.056 * r * math.cos(a)) + top * (.078 * r * math.sin(a)) + n * out)
                uvs.append((.5 + .5 * r * math.cos(a), .5 - .5 * r * math.sin(a)))
        verts.append(at - n * .04)
        uvs.append((.5, .5))
        faces, last = [], len(verts) - 1
        for k in range(count):
            j = (k + 1) % count
            faces.append([0, 1 + k, 1 + j])
            for r in (0, count):
                faces.append([1 + r + k, 1 + r + count + k, 1 + r + count + j, 1 + r + j])
            faces.append([1 + 2 * count + k, last, 1 + 2 * count + j])
        m.add([tuple(p) for p in verts], faces, [[B.rect_uv("eye", *uvs[i]) for i in f] for f in faces])


def inside_out(m, parts):
    """How many triangles face into their own closed part (an odd number of crossings)."""
    bad = 0
    pts = [Vector(p) for p in m.v]
    for f0, f1 in parts:
        tris = [(f[0], f[k], f[k + 1]) for f in m.f[f0:f1] for k in range(1, len(f) - 1)]
        tree = BVHTree.FromPolygons(pts, tris)
        for a, b, c in tris:
            n = (pts[b] - pts[a]).cross(pts[c] - pts[a])
            if n.length < 1e-9:
                continue
            n = n.normalized()
            o, hits = (pts[a] + pts[b] + pts[c]) / 3 + n * 1e-5, 0
            n = (n + Vector((.0013, .0021, .0017))).normalized()
            while hits < 40:
                hit = tree.ray_cast(o, n)
                if hit[0] is None:
                    break
                hits, o = hits + 1, hit[0] + n * 1e-5
            bad += hits % 2
    return bad


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    bpy.context.preferences.filepaths.save_version = 0
    parts, add = [], B.Mesh.add     # each call of add() is one closed part

    def counted(self, *args, **more):
        before = len(self.f)
        add(self, *args, **more)
        parts.append((before, len(self.f)))

    B.Mesh.add = counted
    m = shark()
    eyes(m, BVHTree.FromPolygons([tuple(p) for p in m.v], m.f[parts[0][0]:parts[0][1]]))
    B.Mesh.add = add
    print("SHARK faces turned the wrong way:", inside_out(m, parts), "of", sum(len(f) - 2 for f in m.f))
    fin = BVHTree.FromPolygons([tuple(p) for p in m.v], m.f[parts[1][0]:parts[1][1]])
    for dy in (-.05, 0, .05):
        hit = fin.ray_cast(Vector((1, ride.GRIP[1] + dy, ride.GRIP[2])), Vector((-1, 0, 0)))
        print("SHARK half the fin's thickness, %+.2f m along from the grip: %s" % (dy, hit[0] and round(hit[0].x, 4)))
    ob = m.build("shark", B.material("shark", B.image("shark", B.ATLAS), .5), origin=0)
    v = np.array(m.v)
    print("SHARK", sum(len(p.vertices) - 2 for p in ob.data.polygons), "triangles, from", v.min(0).round(3), "to", v.max(0).round(3))
    os.makedirs(OUT, exist_ok=True)
    ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "shark.glb"), export_format="GLB",
                              export_yup=True, export_animations=False, export_image_format="AUTO")
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "shark.blend"), compress=True)

    # the icon: leaping, head and tail curled down (only here: the models are already saved)
    B.light(scene)
    for p in ob.data.vertices:
        ahead, behind = max(0, p.co.y - .75), max(0, .55 - p.co.y)
        p.co.z -= ICON_BEND * (.18 * ahead ** 2 + .20 * behind ** 2)
    ob.data.update()
    B.camera(scene, ob, *(math.radians(a) for a in (56, 12, -36)), fill=.93)
    path = os.path.join(OUT, "icon_shark.png")
    B.save_png(B.edged(B.shoot(scene, path, 512), 7.0, C("10243c")), path)
    print("BUILT")


if __name__ == "__main__":
    main()
