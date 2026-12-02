"""Build the cute chubby spotted arctic seal stage hazard model + painted texture.
Run headless with Blender 4.3:
  blender --background --python tools/build_seal.py
Outputs:
  models/seal/seal_albedo.png (512x512 painted spotted cream coat, rosy cheeks, eyes, nose)
  models/seal/seal.glb (low-poly smooth-shaded single-mesh seal facing -Z, grounded at y=0)
"""
import math
import os
import random
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "models", "seal")
os.makedirs(OUT_DIR, exist_ok=True)
TEX_PATH = os.path.join(OUT_DIR, "seal_albedo.png")
GLB_PATH = os.path.join(OUT_DIR, "seal.glb")


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_texture():
    """Paint a 512x512 stylized spotted arctic seal texture (UV mapped by (u=around, v=nose->tail))."""
    W, H = 512, 512
    img = bpy.data.images.new("seal_albedo", width=W, height=H, alpha=False)
    pixels = [0.0] * (W * H * 4)

    # Deterministic cute grey spots on the back/sides (u in [0..1] around body, 0.5 = top back, 0/1 = belly; v in [0..1] 0=tail, 1=nose)
    rng = random.Random(42)
    spots = []
    # Back & upper flank spots (v from 0.14 to 0.78, u around 0.22..0.78)
    for _ in range(36):
        su = rng.uniform(0.20, 0.80)
        sv = rng.uniform(0.14, 0.76)
        rx = rng.uniform(0.025, 0.058)
        ry = rng.uniform(0.022, 0.050)
        shade = rng.uniform(0.44, 0.62)
        spots.append((su, sv, rx, ry, shade))
    # Cute spots on forehead/crown
    for su, sv, rx, ry in [(0.46, 0.82, 0.032, 0.024), (0.55, 0.84, 0.028, 0.022), (0.40, 0.79, 0.024, 0.020), (0.61, 0.79, 0.026, 0.020)]:
        spots.append((su, sv, rx, ry, 0.54))

    for y in range(H):
        v = y / float(H - 1)
        for x in range(W):
            u = x / float(W - 1)
            # u=0.5 is top of back, u=0.0/1.0 is underside belly.
            topness = max(0.0, 1.0 - abs(u - 0.5) * 2.0)  # 1 at spine, 0 at belly
            # Base coat: warm cream ivory back blending to soft creamy-white belly
            r = 0.96 - 0.09 * topness
            g = 0.94 - 0.09 * topness
            b = 0.89 - 0.06 * topness

            # Soft bluish-grey dorsal saddle tint along the back
            saddle = max(0.0, (topness - 0.35) / 0.65) * max(0.0, 1.0 - abs(v - 0.45) * 1.45)
            r = r * (1.0 - 0.14 * saddle) + 0.72 * (0.14 * saddle)
            g = g * (1.0 - 0.14 * saddle) + 0.77 * (0.14 * saddle)
            b = b * (1.0 - 0.14 * saddle) + 0.83 * (0.14 * saddle)

            # Scattered slate-grey spots
            for su, sv, rx, ry, sh in spots:
                du = (u - su) / rx
                dv = (v - sv) / ry
                d2 = du * du + dv * dv
                if d2 < 1.0:
                    w = max(0.0, min(1.0, (1.0 - math.sqrt(d2)) * 3.8))
                    sr, sg, sb = sh * 0.92, sh * 0.98, min(1.0, sh * 1.08)
                    r = r * (1.0 - w * 0.82) + sr * (w * 0.82)
                    g = g * (1.0 - w * 0.82) + sg * (w * 0.82)
                    b = b * (1.0 - w * 0.82) + sb * (w * 0.82)

            # Rosy pink cheek blushes near front face (v ~ 0.86, u ~ 0.30 and 0.70)
            for cu in (0.31, 0.69):
                du = (u - cu) / 0.065
                dv = (v - 0.855) / 0.036
                d2 = du * du + dv * dv
                if d2 < 1.0:
                    w = (1.0 - d2) * 0.42
                    r = r * (1.0 - w) + 0.98 * w
                    g = g * (1.0 - w) + 0.64 * w
                    b = b * (1.0 - w) + 0.66 * w

            # Flippers region (packed in bottom-left corner of UV: v < 0.09)
            if v < 0.09:
                r, g, b = 0.76, 0.79, 0.83

            # Eyes (packed in top-right/left front face v ~ 0.895, u ~ 0.385 & 0.615)
            for eu in (0.385, 0.615):
                du = (u - eu) / 0.046
                dv = (v - 0.895) / 0.036
                d2 = du * du + dv * dv
                if d2 < 1.0:
                    r, g, b = 0.08, 0.07, 0.09
                    # Big sparkling white catchlight
                    cu2 = ((u - (eu + 0.012)) / 0.015) ** 2 + ((v - 0.908) / 0.012) ** 2
                    cu3 = ((u - (eu - 0.015)) / 0.008) ** 2 + ((v - 0.884) / 0.007) ** 2
                    if cu2 < 1.0 or cu3 < 1.0:
                        r, g, b = 1.0, 1.0, 1.0

            # Cute dark button nose at tip (v > 0.945, u around 0.5)
            du = (u - 0.50) / 0.055
            dv = (v - 0.955) / 0.028
            if du * du + dv * dv < 1.0:
                r, g, b = 0.14, 0.12, 0.14
                # tiny glossy nose highlight
                if ((u - 0.51) / 0.018) ** 2 + ((v - 0.964) / 0.009) ** 2 < 1.0:
                    r, g, b = 0.48, 0.46, 0.50

            idx = (y * W + x) * 4
            pixels[idx] = r
            pixels[idx + 1] = g
            pixels[idx + 2] = b
            pixels[idx + 3] = 1.0

    img.pixels = pixels
    img.filepath_raw = TEX_PATH
    img.file_format = 'PNG'
    img.save()
    return img


def build_seal(img):
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")

    # 1. Main plump seal body + lifted round head along Z (tail at +Z, nose at -Z)
    # Rings: (z, center_y, rx, ry_top, ry_bot, v_uv)
    rings_spec = [
        (0.95, 0.18, 0.04, 0.04, 0.04, 0.11),
        (0.82, 0.21, 0.20, 0.16, 0.14, 0.17),
        (0.60, 0.28, 0.38, 0.30, 0.24, 0.28),
        (0.30, 0.34, 0.50, 0.42, 0.32, 0.42),
        (0.00, 0.37, 0.54, 0.46, 0.35, 0.55),
        (-0.28, 0.39, 0.49, 0.43, 0.34, 0.67),
        (-0.50, 0.44, 0.40, 0.37, 0.31, 0.76),  # neck tuck
        (-0.68, 0.56, 0.37, 0.36, 0.31, 0.83),  # round chubby head
        (-0.84, 0.56, 0.30, 0.28, 0.25, 0.89),  # face & eyes
        (-0.96, 0.51, 0.16, 0.14, 0.13, 0.94),  # muzzle
        (-1.02, 0.49, 0.04, 0.04, 0.04, 0.98),  # nose tip
    ]

    SEGS = 16
    ring_verts = []
    for z, cy, rx, ryt, ryb, vv in rings_spec:
        ring = []
        for i in range(SEGS):
            # angle a: 0 = bottom belly, PI = top spine, PI/2 = +X, 3PI/2 = -X
            a = (i / float(SEGS)) * math.tau
            x = math.sin(a) * rx
            c = -math.cos(a)  # -1 at bottom, +1 at top
            y = cy + (c * ryt if c >= 0.0 else c * ryb)
            y = max(0.02, y)  # flat soft resting belly on ice
            ring.append(bm.verts.new((x, y, z)))
        ring_verts.append((ring, vv))

    for r_idx in range(len(ring_verts) - 1):
        r0, v0 = ring_verts[r_idx]
        r1, v1 = ring_verts[r_idx + 1]
        for i in range(SEGS):
            j = (i + 1) % SEGS
            u0 = i / float(SEGS)
            u1 = (i + 1) / float(SEGS)
            f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
            f.smooth = True
            uvs = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
            for loop, uv in zip(f.loops, uvs):
                loop[uv_layer].uv = uv

    # Cap tail & nose tips
    for cap_ring, vv, flip in [(ring_verts[0][0], 0.10, True), (ring_verts[-1][0], 0.99, False)]:
        cx = sum(v.co.x for v in cap_ring) / SEGS
        cy = sum(v.co.y for v in cap_ring) / SEGS
        cz = sum(v.co.z for v in cap_ring) / SEGS + (0.03 if flip else -0.02)
        tip = bm.verts.new((cx, cy, cz))
        for i in range(SEGS):
            j = (i + 1) % SEGS
            f = bm.faces.new((cap_ring[j], cap_ring[i], tip) if flip else (cap_ring[i], cap_ring[j], tip))
            f.smooth = True
            for loop in f.loops:
                loop[uv_layer].uv = (0.5, vv)

    # 2. Cute side flippers (left & right) + forked rear tail flippers
    def add_flipper(pos, rot_xyz, scale_xyz):
        mat = Matrix.Translation(pos) @ Euler(rot_xyz, 'XYZ').to_matrix().to_4x4() @ Matrix.Diagonal((scale_xyz[0], scale_xyz[1], scale_xyz[2], 1.0))
        ret = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0, matrix=mat)
        for v in ret["verts"]:
            if v.co.y < 0.02:
                v.co.y = 0.02
            for f in v.link_faces:
                f.smooth = True
                for loop in f.loops:
                    loop[uv_layer].uv = (0.25, 0.04)

    # Side flippers (swept back slightly)
    add_flipper(Vector((-0.56, 0.15, -0.22)), (0.12, 0.45, -0.18), (0.24, 0.075, 0.16))
    add_flipper(Vector((0.56, 0.15, -0.22)), (0.12, -0.45, 0.18), (0.24, 0.075, 0.16))
    # Rear forked tail flippers
    add_flipper(Vector((-0.20, 0.13, 1.04)), (0.10, -0.48, -0.08), (0.14, 0.065, 0.24))
    add_flipper(Vector((0.20, 0.13, 1.04)), (0.10, 0.48, 0.08), (0.14, 0.065, 0.24))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    mesh = bpy.data.meshes.new("seal_mesh")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("seal", mesh)
    bpy.context.collection.objects.link(obj)

    # Material with our painted albedo texture
    mat = bpy.data.materials.new("seal_mat")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    tex_node = nt.nodes.new("ShaderNodeTexImage")
    tex_node.image = img
    nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.55
    mesh.materials.append(mat)

    bpy.ops.export_scene.gltf(
        filepath=GLB_PATH,
        export_format='GLB',
        export_texcoords=True,
        export_normals=True,
        export_materials='EXPORT',
        export_yup=True,
    )
    print(f"SEAL BUILT: {len(mesh.polygons)} faces -> {GLB_PATH}")


if __name__ == "__main__":
    clear_scene()
    image = make_texture()
    build_seal(image)
