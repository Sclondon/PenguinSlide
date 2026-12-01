"""Paints each kind's six body textures, 512x512, into models/penguin/: penguin_<kind>.png, its
four tints (penguin_<kind>_blue_1.png and so on) and penguin_<kind>_ice.png.

    blender -b --factory-startup --python tools/make_penguin_kinds.py [-- emperor macaroni ...]

The colours and markings are in penguin_kinds.py. The layout, the painting and the strips of
colour beside the body's edges are build_penguin.py's own, so they can't differ from the
model's. It reads each file back and checks it.
"""
import bpy, sys, os, struct, zlib
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import penguin_kinds as K

OUT = os.path.join(os.path.dirname(HERE), "models", "penguin")


def builder(kind):
    """build_penguin.py's functions for a kind, without building anything."""
    source = open(os.path.join(HERE, "build_penguin.py")).read()
    body, _, end = source.rpartition("\n\nmain()")
    assert body and not end.strip(), "build_penguin.py should end by calling main()"
    was, sys.argv = sys.argv, ["x", "--", "--kind=" + kind]
    names = {"__name__": "penguin_builder", "__file__": os.path.join(HERE, "build_penguin.py")}
    exec(compile(body, "build_penguin.py", "exec"), names)
    sys.argv = was
    return names


def write_png(path, px):
    h, w = px.shape[:2]
    # each row as its difference from the one before it, which packs the soft shading smaller
    rows = px[::-1].astype(np.int16)
    up = np.vstack([rows[:1], rows[1:] - rows[:-1]]).astype(np.uint8)
    raw = b"".join(b"\2" + r.tobytes() for r in up)

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def pixels(im):
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    return np.rint(px.reshape(h, w, 4)[..., :3] * 255).astype(np.int32)


def read_png(path):
    im = bpy.data.images.load(path, check_existing=False)
    out = pixels(im)
    bpy.data.images.remove(im)
    return out


def lab(rgb):
    c = np.asarray(rgb, float) / 255
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    xyz = c @ np.array([[0.4124, 0.2126, 0.0193], [0.3576, 0.7152, 0.1192], [0.1805, 0.0722, 0.9505]])
    t = xyz / np.array([0.95047, 1.0, 1.08883])
    t = np.where(t > 0.008856, np.cbrt(t), 7.787 * t + 16 / 116)
    return np.array([116 * t[1] - 16, 500 * (t[0] - t[1]), 200 * (t[1] - t[2])])


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    total = 0
    os.makedirs(OUT, exist_ok=True)
    for kind in [a for a in args if not a.startswith("--")] or K.KINDS:
        b = builder(kind)
        made = {}
        for look in [0] if "--quick" in sys.argv else list(range(len(K.SHADES))) + ["ice"]:
            b["paint_cell"] = lambda name, u, v, look=look: K.paint(kind, look, name, u, v, b["UV_ARC"], b["UV_YS"])
            im = b["make_image"](f"{kind}_{look}", b["BODY_CELLS"])
            px = made[look] = np.clip(pixels(im), 0, 255)
            tail = "ice" if look == "ice" else K.SHADES[look]
            path = os.path.join(OUT, f"penguin_{kind}{'_' + tail if tail else ''}.png")
            write_png(path, px)
            got, size = read_png(path), os.path.getsize(path)
            total += size
            line = f"CHECK {os.path.basename(path)}: {got.shape[1]}x{got.shape[0]}, {size} bytes, as painted {bool((got == px).all())}"
            # the strips of colour beside the body's back and front edges
            back, front = b["BACK_GUARD"], b["FRONT_GUARD"]
            strips = [bool((got[:, back[0]:back[1]] == got[:, back[0] - 2:back[0] - 1]).all()),
                      bool((got[:, front[0]:front[1]] == got[:, 1:2]).all())]
            line += f", back and front strips right {strips}"
            if look == 0:
                # at the side of the body, where the front's paint meets the back's
                x, y, w, h = b["INNER"]["body"]
                a, z = got[y:y + h, x + w // 2 - 2], got[y:y + h, x + w // 2 + 2]
                radius, wide, heights, _ = K.FIT[kind]
                off = np.abs(a - z).max(axis=1) > 40
                at = [heights(float(np.interp((j + 0.5) / h, b["UV_ARC"], b["UV_YS"])))[0] for j in np.where(off)[0]]
                runs = []
                for q in sorted(at):
                    if runs and q - runs[-1][1] < 4:
                        runs[-1][1] = q
                    else:
                        runs.append([q, q])
                line += ", front and back differ at the side at " + (", ".join(f"{q[0]:.0f}-{q[1]:.0f}" for q in runs) or "no height")
            if look == "ice":
                r, g, bl = got[..., 0], got[..., 1], got[..., 2]
                line += f", pixels not red < green < blue {int((~((r < g) & (g < bl))).sum())}"
            elif look:
                # only areas with a colour for each shade can change
                fixed = np.zeros(px.shape[:2], bool)
                for name in ("foot", "beak", "eye", "crest"):
                    if name in b["BODY_CELLS"]:
                        x, y, w, h = b["BODY_CELLS"][name]
                        fixed[y:y + h, x:x + w] = True
                moved = (px != made[0]).any(axis=2)
                line += f", changed {int(moved.sum())}, of them in feet, beak, eyes or crest {int((moved & fixed).sum())}"
            print(line)
        for area in [a for a, row in K.COLOURS[kind].items() if isinstance(row, list)]:
            for n, shade in enumerate(K.SHADES):
                print(f"LAB {kind} {area} {shade or 'neutral'}: " + " ".join(f"{x:.0f}" for x in lab(K.COLOURS[kind][area][n])))
        if kind in ("macaroni",):
            print("CELLS", b["BODY_CELLS"])
    print(f"TOTAL {total} bytes")


main()
