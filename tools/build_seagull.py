"""Build a cute Wind Waker-style cartoon seagull with separate flappable wing_l / wing_r meshes.
Run headless with Blender 4.3:
  blender --background --python tools/build_seagull.py
Outputs:
  models/seagull/seagull_albedo.png (512x512 crisp cartoon gull palette)
  models/seagull/seagull.glb (body + wing_l + wing_r pivoted at shoulders, facing -Z)
"""
import math
import os
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "models", "seagull")
os.makedirs(OUT_DIR, exist_ok=True)
TEX_PATH = os.path.join(OUT_DIR, "seagull_albedo.png")
GLB_PATH = os.path.join(OUT_DIR, "seagull.glb")


def make_texture():
    """Simple crisp UV-region palette texture:
    v 0.00..0.25: snowy white body & tail
    v 0.25..0.50: golden-orange beak (with red gull spot near u > 0.72)
    v 0.50..0.75: cartoon slate-blue wing (u < 0.72) -> charcoal black wingtips (u >= 0.72)
    v 0.75..0.90: warm orange webbed feet
    v 0.90..1.00: crisp dark cartoon eyes with white catchlight
    """
    W, H = 256, 256
    img = bpy.data.images.new("seagull_albedo", width=W, height=H, alpha=False)
    pixels = [0.0] * (W * H * 4)
    for y in range(H):
        v = y / float(H - 1)
        for x in range(W):
            u = x / float(W - 1)
            if v < 0.25:
                r, g, b = 0.97, 0.97, 0.96
            elif v < 0.50:
                if u > 0.74:
                    r, g, b = 0.92, 0.24, 0.16  # classic red gull spot on beak tip
                else:
                    r, g, b = 0.98, 0.72, 0.16  # bright Wind Waker yellow-orange beak
            elif v < 0.75:
                if u > 0.70:
                    r, g, b = 0.16, 0.18, 0.22  # crisp black wingtips
                else:
                    r, g, b = 0.58, 0.68, 0.78  # soft Wind Waker slate-blue-grey wing
            elif v < 0.90:
                r, g, b = 0.95, 0.52, 0.18      # orange webbed feet
            else:
                r, g, b = 0.08, 0.08, 0.10      # glossy cartoon eye
                if u > 0.65:
                    r, g, b = 1.0, 1.0, 1.0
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


def make_mat(img):
    mat = bpy.data.materials.new("seagull_mat")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.75
    return mat


def add_sphere_part(bm, uv_layer, pos, rot, scale, u_val, v_val, subdiv=2):
    mat = Matrix.Translation(pos) @ Euler(rot, 'XYZ').to_matrix().to_4x4() @ Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
    ret = bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0, matrix=mat)
    for v in ret["verts"]:
        for f in v.link_faces:
            f.smooth = True
            for loop in f.loops:
                loop[uv_layer].uv = (u_val, v_val)


def build_body(mat):
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    # Plump Wind Waker torso (facing -Z)
    add_sphere_part(bm, uv, Vector((0, 0.0, 0.05)), (0.18, 0, 0), (0.34, 0.28, 0.48), 0.5, 0.12, 2)
    # Round cartoon head perched forward-up
    add_sphere_part(bm, uv, Vector((0, 0.28, -0.34)), (0, 0, 0), (0.24, 0.22, 0.25), 0.5, 0.12, 2)
    # Fan tail feathers at +Z
    add_sphere_part(bm, uv, Vector((0, 0.06, 0.56)), (-0.18, 0, 0), (0.26, 0.04, 0.22), 0.5, 0.12, 2)
    # Big curved cartoon golden beak at -Z
    add_sphere_part(bm, uv, Vector((0, 0.26, -0.62)), (0.14, 0, 0), (0.095, 0.085, 0.22), 0.35, 0.36, 2)
    # Red gull spot at beak tip
    add_sphere_part(bm, uv, Vector((0, 0.22, -0.78)), (0.25, 0, 0), (0.065, 0.055, 0.065), 0.85, 0.36, 1)
    # Big expressive Wind Waker eyes (left & right)
    for sx in (-1.0, 1.0):
        add_sphere_part(bm, uv, Vector((sx * 0.17, 0.34, -0.48)), (0, 0, 0), (0.065, 0.075, 0.055), 0.25, 0.95, 1)
        add_sphere_part(bm, uv, Vector((sx * 0.19, 0.36, -0.52)), (0, 0, 0), (0.025, 0.028, 0.022), 0.85, 0.95, 1)
        # Cute dangling orange webbed feet underneath
        add_sphere_part(bm, uv, Vector((sx * 0.12, -0.30, 0.02)), (0.25, 0, 0), (0.08, 0.04, 0.12), 0.5, 0.82, 1)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("body_mesh")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new("body", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def build_wing(name, side, mat):
    """Build one swept cartoon seagull wing pivoted at its shoulder origin (0,0,0)."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    # 4 sections along wing span from shoulder (x=0) out to tapered wingtip (x=side*1.25)
    # (span_x, y_camber, z_sweep, chord_front, chord_back, thick, u_color)
    secs = [
        (0.00, 0.00, -0.05, -0.22, 0.26, 0.065, 0.25),
        (0.45, 0.08, -0.10, -0.24, 0.22, 0.052, 0.38),
        (0.90, 0.04,  0.04, -0.18, 0.16, 0.036, 0.55),
        (1.28, -0.04, 0.22, -0.08, 0.08, 0.018, 0.85),  # crisp black wingtip!
    ]
    rings = []
    for sx, cy, cz, cf, cb, th, uu in secs:
        x = side * sx
        # 4-point airfoil cross-section: leading, top, trailing, bottom
        pts = [
            Vector((x, cy, cz + cf)),
            Vector((x, cy + th, cz + (cf + cb) * 0.35)),
            Vector((x, cy, cz + cb)),
            Vector((x, cy - th * 0.65, cz + (cf + cb) * 0.35)),
        ]
        rings.append(([bm.verts.new(p) for p in pts], uu))
    for i in range(len(rings) - 1):
        r0, u0 = rings[i]
        r1, u1 = rings[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            verts = (r0[k], r0[kn], r1[kn], r1[k]) if side > 0 else (r0[kn], r0[k], r1[k], r1[kn])
            f = bm.faces.new(verts)
            f.smooth = True
            for loop in f.loops:
                loop[uv].uv = ((u0 + u1) * 0.5, 0.62)
    # Cap tip
    tip_r, tip_u = rings[-1]
    f = bm.faces.new(tip_r if side > 0 else list(reversed(tip_r)))
    f.smooth = True
    for loop in f.loops:
        loop[uv].uv = (tip_u, 0.62)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_mesh")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector((side * 0.24, 0.10, -0.06))
    bpy.context.collection.objects.link(obj)
    return obj


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    img = make_texture()
    mat = make_mat(img)
    root = bpy.data.objects.new("seagull", None)
    bpy.context.collection.objects.link(root)
    body = build_body(mat)
    body.parent = root
    wl = build_wing("wing_l", -1.0, mat)
    wl.parent = root
    wr = build_wing("wing_r", 1.0, mat)
    wr.parent = root

    bpy.ops.export_scene.gltf(
        filepath=GLB_PATH,
        export_format='GLB',
        export_texcoords=True,
        export_normals=True,
        export_materials='EXPORT',
        export_yup=True,
    )
    print(f"SEAGULL BUILT -> {GLB_PATH}")
