"""Makes the penguin's colour variations from the texture inside penguin.glb: only the charcoal
(back, head and flippers) is tinted. Cream, coral, eyes and the painted shading stay as they are.

    blender -b --factory-startup --python make_penguin_shades.py [-- <penguin.glb> <output folder>]

In the game's tools folder it reads and writes models/penguin/; a copy anywhere else reads
penguin.glb and writes the pictures beside itself. It prints a pixel check of every file it
writes, read back from disk.
"""
import bpy, sys, os, json, struct, zlib, tempfile
import numpy as np

# The charcoal as painted (CHARCOAL in build_penguin.py), and what each variation turns it into.
# sRGB, 0 to 255. Painted shading scales each colour just as it scales the neutral one.
NEUTRAL = (84, 77, 82)
SHADES = {
    "penguin_blue_1": (70, 81, 100),
    "penguin_blue_2": (61, 82, 113),
    "penguin_green_1": (68, 89, 81),
    "penguin_teal_1": (56, 89, 98),
}

# Parts of the texture that hold charcoal (x, y, width, height, y up: BODY_CELLS in build_penguin.py)
BODY = (0, 0, 364, 512)
FLIPPER = (384, 0, 112, 160)
# Strips of the body's own back and front colours, so the small mipmaps stay clean (as build_penguin.py's)
BACK_GUARD, FRONT_GUARD = (364, 384), (496, 512)
DARK_MAX = 100      # charcoal red is under this and cream is over CREAM_MIN; between them is an edge
CREAM_MIN = 185


def guard(px):
    """Runs the body's back and front colours on past its edges. The sheet repeats, so its
    left edge (the front) meets the sheet's right edge."""
    px[:, BACK_GUARD[0]:BACK_GUARD[1]] = px[:, BACK_GUARD[0] - 2:BACK_GUARD[0] - 1]
    px[:, FRONT_GUARD[0]:FRONT_GUARD[1]] = px[:, 1:2]


def glb_image(path, name):
    """The PNG bytes of a picture packed in a .glb."""
    data = open(path, "rb").read()
    size = struct.unpack_from("<I", data, 12)[0]
    head, body = json.loads(data[20:20 + size]), data[28 + size:]
    view = head["bufferViews"][next(i for i in head["images"] if i["name"] == name)["bufferView"]]
    at = view.get("byteOffset", 0)
    return body[at:at + view["byteLength"]]


def read_png(path):
    """A PNG as whole numbers 0 to 255, (height, width, rgb), y up."""
    im = bpy.data.images.load(path, check_existing=False)
    im.colorspace_settings.name = "sRGB"
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    bpy.data.images.remove(im)
    return np.rint(px.reshape(h, w, 4)[..., :3] * 255).astype(np.int32)


def write_png(path, px):
    h, w = px.shape[:2]
    rows = px[::-1].astype(np.uint8)
    raw = b"".join(b"\0" + r.tobytes() for r in rows)

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def charcoal_share(px):
    """How much of each pixel is charcoal (0 to 1) and the charcoal colour there."""
    share = np.zeros(px.shape[:2])
    dark = np.zeros(px.shape)
    x, y, w, h = FLIPPER
    share[y:y + h, x:x + w] = 1.0
    dark[y:y + h, x:x + w] = px[y:y + h, x:x + w]

    x, y, w, h = BODY
    part = px[y:y + h, x:x + w].astype(float)
    # the body's charcoal is one colour along each row: the commonest of its dark pixels
    known, rows = [], np.zeros((h, 3))
    for j in range(h):
        d = part[j][part[j, :, 0] < DARK_MAX]
        if len(d) > 8:
            rows[j] = np.median(d, axis=0)
            known.append(j)
    for c in range(3):
        rows[:, c] = np.interp(np.arange(h), known, rows[known, c])
    dk = np.repeat(rows[:, None, :], w, axis=1)
    # the cream beside an edge pixel: the mean of the clean cream within three pixels
    clean = (part[..., 0] > CREAM_MIN).astype(float)
    total, count = np.zeros(part.shape), np.zeros(clean.shape)
    pp, cc = np.pad(part * clean[..., None], ((3, 3), (3, 3), (0, 0))), np.pad(clean, 3)
    for dy in range(7):
        for dx in range(7):
            total += pp[dy:dy + h, dx:dx + w]
            count += cc[dy:dy + h, dx:dx + w]
    cream = total / np.maximum(count, 1)[..., None]
    span = np.where(count > 0, (cream - dk).sum(axis=2), 1e9)
    a = 1 - np.clip((part - dk).sum(axis=2) / span, 0, 1)
    a[count == 0] = (part[count == 0][:, 0] < DARK_MAX)
    # painted three by three, so an edge pixel is a whole number of ninths
    a = np.rint(a * 9) / 9
    share[y:y + h, x:x + w] = a
    dark[y:y + h, x:x + w] = dk
    guard(share)
    guard(dark)
    rebuilt = a[..., None] * dk + (1 - a[..., None]) * cream
    edge = (a > 0) & (a < 1)
    print(f"EDGES {int(edge.sum())} pixels part charcoal, part cream; charcoal and cream mixed back "
          f"together miss the original by at most {np.abs(rebuilt - part)[edge].max():.1f} of 255")
    return share, dark


def lab(rgb):
    c = np.asarray(rgb, float) / 255
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    xyz = c @ np.array([[0.4124, 0.2126, 0.0193], [0.3576, 0.7152, 0.1192], [0.1805, 0.0722, 0.9505]])
    t = xyz / np.array([0.95047, 1.0, 1.08883])
    t = np.where(t > 0.008856, np.cbrt(t), 7.787 * t + 16 / 116)
    return np.array([116 * t[1] - 16, 500 * (t[0] - t[1]), 200 * (t[1] - t[2])])


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    home = os.path.join(os.path.dirname(here), "models", "penguin") if os.path.basename(here) == "tools" else here
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    glb = args[0] if args else os.path.join(home, "penguin.glb")
    out = args[1] if len(args) > 1 else home
    temp = os.path.join(tempfile.mkdtemp(), "penguin_albedo.png")
    with open(temp, "wb") as f:
        f.write(glb_image(glb, "penguin_albedo"))
    px = read_png(temp)
    share, dark = charcoal_share(px)
    print(f"TEXTURE {px.shape[1]}x{px.shape[0]}: {int((share == 1).sum())} charcoal pixels, "
          f"{int((share == 0).sum())} others")
    colours = {"neutral": NEUTRAL, **SHADES}
    for name, colour in SHADES.items():
        change = dark * (np.array(colour) / np.array(NEUTRAL) - 1)
        new = np.clip(np.rint(px + share[..., None] * change), 0, 255).astype(np.int32)
        path = os.path.join(out, name + ".png")
        write_png(path, new)
        got = read_png(path)
        moved = (got != px).any(axis=2)
        # an edge pixel must be as far from the new charcoal as it was from the old
        off = np.abs(got - (px + share[..., None] * change)).max()
        wide = np.zeros(share.shape, bool)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                wide |= np.roll(share == 1, (dy, dx), (0, 1))
        print(f"CHECK {name}: {got.shape[1]}x{got.shape[0]}, changed {int(moved.sum())}, "
              f"of them not charcoal or an edge {int((moved & (share == 0)).sum())}, "
              f"charcoal left unchanged {int(((share == 1) & ~moved).sum())}, "
              f"edges not touching charcoal {int(((share > 0) & ~wide).sum())}, "
              f"off the intended colour by at most {off:.2f} of 255")
    names = list(colours)
    for n in names:
        l = lab(colours[n])
        print(f"LAB {n} {colours[n]}: lightness {l[0]:.1f}, a {l[1]:.1f}, b {l[2]:.1f}; difference from "
              + ", ".join(f"{m} {np.linalg.norm(l - lab(colours[m])):.1f}" for m in names if m != n))


main()
