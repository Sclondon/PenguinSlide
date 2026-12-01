"""Makes the ice look's two textures, penguin_ice.png and clothes_ice.png, from the two textures
inside penguin.glb. Same size, same layout, so the model wears them as they are.

    blender -b --factory-startup --python make_penguin_ice.py [-- <penguin.glb> <output folder>]

In the game's tools folder it reads and writes models/penguin/. It prints a check of each file,
read back from disk. Colours are sRGB, 0 to 255. Change them here and run it again.
"""
import bpy, sys, os, json, struct, zlib, tempfile
import numpy as np

# ---- the body. Each list runs up the body, (height, colour): 0 is under the belly, 1 the crown.
DEEP = [(0.0, (50, 120, 196)), (0.30, (64, 144, 214)), (0.58, (66, 148, 216)), (0.74, (46, 122, 198)),
        (1.0, (72, 148, 214))]                              # was charcoal
# Kept well under white: the race's sun and sky brighten a lit colour by more than half
PALE = [(0.0, (116, 172, 220)), (0.30, (124, 180, 224)), (0.60, (130, 186, 227)), (1.0, (138, 192, 230))]  # was cream
CHIN = (90, 146, 204)                                      # the soft shadow under the beak
FLIPPER_ICE = [(0.0, (64, 145, 214)), (0.5, (54, 130, 204)), (1.0, (90, 164, 222))]    # shoulder to tip
FOOT_ICE = (72, 166, 214)                                   # was coral
BEAK_ICE = (56, 152, 206)                                   # was coral
EYE_ICE = (12, 26, 66)
GLINT_ICE = (226, 242, 252)
# Broad soft frost on the deep ice: (how far round, 0 front to 1 back; height; width round; height; strength)
FROST = (150, 208, 244)
FROSTS = [(1.0, 0.50, 0.24, 0.13, 0.26), (0.62, 0.86, 0.22, 0.09, 0.22)]

# ---- the clothes: cell -> (colour at its foot, colour at its top, how much painted detail stays,
# how far that detail is blurred in pixels). The knitting stays only as soft shading.
CLOTHES = {
    "jumper": ((134, 188, 226), (88, 154, 208), 0.28, 2.4),
    "sleeve": ((96, 160, 212), (130, 186, 225), 0.28, 2.4),
    "scarf":  ((20, 78, 146), (34, 100, 168), 0.35, 2.0),
    "tail":   ((18, 74, 142), (34, 100, 168), 0.35, 2.4),
    "hat":    ((128, 182, 222), (150, 198, 232), 0.28, 2.6),
    "brim":   ((92, 158, 212), (110, 172, 220), 0.28, 2.6),
    "bobble": ((140, 190, 226), (168, 208, 236), 0.00, 0.0),    # its specks would pinch to a star at the top
    "puff":   ((134, 186, 224), (162, 204, 234), 0.00, 0.0),
    "band":   ((104, 168, 218), (104, 168, 218), 0.00, 0.0),
    "frame":  ((20, 64, 132), (20, 64, 132), 0.00, 0.0),
    "strap":  ((112, 176, 222), (112, 176, 222), 0.35, 2.4),
    "cape":   ((84, 150, 210), (116, 176, 222), 1.00, 2.0),
}
# The goggles' lens is plain glass: its colour at its foot, at its top, and in its glow and its two
# thin streaks (by how much brighter they are than the glass round them)
LENS = [(30, 88, 164), (64, 138, 206), (166, 208, 238)]

# ---- the layouts: BODY_CELLS and CLOTH_CELLS in build_penguin.py (x, y, width, height, y up)
BODY_CELLS = {"body": (0, 0, 364, 512), "flipper": (384, 0, 112, 160), "foot": (384, 160, 112, 176),
              "beak": (384, 336, 112, 80), "eye": (384, 416, 112, 96)}
CLOTH_CELLS = {"jumper": (0, 0, 256, 208), "sleeve": (256, 0, 128, 128), "scarf": (0, 208, 256, 128),
               "tail": (256, 128, 128, 208), "hat": (0, 336, 256, 128), "bobble": (256, 336, 128, 128),
               "puff": (384, 0, 128, 128), "band": (384, 128, 128, 32), "lens": (384, 160, 128, 128),
               "frame": (384, 288, 128, 32), "strap": (384, 320, 128, 80), "cape": (384, 400, 128, 112),
               "brim": (0, 464, 384, 48)}
# Strips of the body's own back and front colours, so the small mipmaps stay clean
BACK_GUARD, FRONT_GUARD = (364, 384), (496, 512)


def pad_of(cell):
    return 3 if cell == "body" else 12 if cell in BODY_CELLS else 8


# The colours build_penguin.py painted with
CORAL, BLACK = (240, 115, 88), (24, 21, 23)
CREAM = (246, 236, 219)
DARK_MAX = 100      # charcoal red is under this and cream is over CREAM_MIN; between them is an edge
CREAM_MIN = 185
LUM = np.array([0.299, 0.587, 0.114])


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
    raw = b"".join(b"\0" + r.tobytes() for r in px[::-1].astype(np.uint8))

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def cell_uv(name, w, h):
    """u and v of each pixel of a cell, as build_penguin.py's uv() lays them out."""
    y, x = np.mgrid[0:h, 0:w]
    pad = pad_of(name)
    return (np.clip((x + 0.5 - pad) / (w - 2 * pad), 0, 1), np.clip((y + 0.5 - pad) / (h - 2 * pad), 0, 1))


def guard(px):
    """Runs the body's back and front colours on past its edges. The sheet repeats, so its
    left edge (the front) meets the sheet's right edge."""
    px[:, BACK_GUARD[0]:BACK_GUARD[1]] = px[:, BACK_GUARD[0] - 2:BACK_GUARD[0] - 1]
    px[:, FRONT_GUARD[0]:FRONT_GUARD[1]] = px[:, 1:2]


def ramp(stops, v):
    """A colour for each v, eased between the stops so no stop shows as a band."""
    at = np.array([s[0] for s in stops])
    colours = np.array([s[1] for s in stops], float)
    i = np.clip(np.searchsorted(at, v, side="right") - 1, 0, len(at) - 2)
    t = (v - at[i]) / (at[i + 1] - at[i])
    t = (t * t * (3 - 2 * t))[..., None]
    return colours[i] * (1 - t) + colours[i + 1] * t


def blur(a, sigma):
    """Blurs one cell by itself, so nothing comes in from the next cell."""
    if sigma <= 0:
        return a
    r = int(np.ceil(sigma * 3))
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()
    for axis in (0, 1):
        pad = [(r, r) if n == axis else (0, 0) for n in range(2)]
        p = np.pad(a, pad, mode="edge")
        a = sum(k[i] * np.take(p, np.arange(i, i + a.shape[axis]), axis=axis) for i in range(2 * r + 1))
    return a


def charcoal_share(part):
    """How much of each pixel of the body cell is charcoal, 0 to 1, in the ninths it was painted in
    (make_penguin_shades.py's way)."""
    h, w = part.shape[:2]
    known, rows = [], np.zeros((h, 3))
    for j in range(h):
        d = part[j][part[j, :, 0] < DARK_MAX]
        if len(d) > 8:
            rows[j] = np.median(d, axis=0)
            known.append(j)
    for c in range(3):
        rows[:, c] = np.interp(np.arange(h), known, rows[known, c])
    dk = np.repeat(rows[:, None, :], w, axis=1)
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
    return np.rint(a * 9) / 9


def body_ice(px):
    out = np.zeros(px.shape)
    for name, (x, y, w, h) in BODY_CELLS.items():
        part = px[y:y + h, x:x + w].astype(float)
        u, v = cell_uv(name, w, h)
        if name == "body":
            deep = ramp(DEEP, v)
            frost = np.zeros(v.shape)
            for at, height, wide, tall, strong in FROSTS:
                # the paint is mirrored at the front (u 0) and the back (u 1): mirror the frost there
                # too, so it has no crease, and fade it out at the poles
                round_it = sum(np.exp(-0.5 * ((u - c) / wide) ** 2) for c in {at, 2 - at, -at})
                frost += strong * round_it * np.exp(-0.5 * ((v - height) / tall) ** 2)
            frost = (np.clip(frost, 0, 1) * np.sin(np.pi * v) ** 0.5)[..., None]
            deep = deep * (1 - frost) + np.array(FROST) * frost
            pale = ramp(PALE, v)
            # the warm shadow under the beak: how far the blue falls below the cream's
            warm = np.clip(1 - (part[..., 2] / part[..., 0]) / (CREAM[2] / CREAM[0]), 0, 1)
            warm = np.where(part[..., 0] > CREAM_MIN, np.clip(warm / 0.12, 0, 1), 0)[..., None]
            pale = pale * (1 - warm) + np.array(CHIN) * warm
            a = charcoal_share(part)[..., None]
            print(f"EDGES {int(((a > 0) & (a < 1)).sum())} mixed pixels on the body")
            c = deep * a + pale * (1 - a)
        elif name == "flipper":
            c = ramp(FLIPPER_ICE, v)
        elif name in ("foot", "beak"):
            # the coral's own light and dark, a little softer
            shade = blur(part @ LUM / (np.array(CORAL) @ LUM), 1.0)
            c = np.array(FOOT_ICE if name == "foot" else BEAK_ICE) * (1 + 0.8 * (shade - 1))[..., None]
        else:
            t = np.clip((part[..., 0] - BLACK[0]) / (237 - BLACK[0]), 0, 1)[..., None]
            c = np.array(EYE_ICE) * (1 - t) + np.array(GLINT_ICE) * t
        out[y:y + h, x:x + w] = c
    guard(out)
    return out


def clothes_ice(px):
    out = np.zeros(px.shape)
    for name, (x, y, w, h) in CLOTH_CELLS.items():
        part = px[y:y + h, x:x + w].astype(float)
        light = part @ LUM
        if name == "lens":
            # the glass itself is one brightness along each row: the middle one of them
            glass = np.median(light, axis=1)[:, None]
            glow = np.clip((light - glass - 2) / 90, 0, 0.8)[..., None]
            c = ramp([(0.0, LENS[0]), (1.0, LENS[1])], cell_uv(name, w, h)[1])
            c = c * (1 - glow) + np.array(LENS[2]) * glow
        else:
            low, high, keep, soft = CLOTHES[name]
            v = cell_uv(name, w, h)[1]
            e = pad_of(name) - 3     # (not the wide edges)
            shade = blur(light / light[e:h - e, e:w - e].mean(), soft)
            c = ramp([(0.0, low), (1.0, high)], v) * (1 + keep * (shade - 1))[..., None]
        out[y:y + h, x:x + w] = c
    return out


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    home = os.path.join(os.path.dirname(here), "models", "penguin") if os.path.basename(here) == "tools" else here
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    glb = args[0] if args else os.path.join(home, "penguin.glb")
    out = args[1] if len(args) > 1 else home
    os.makedirs(out, exist_ok=True)
    temp = tempfile.mkdtemp()
    for source, name, paint in (("penguin_albedo", "penguin_ice", body_ice),
                                ("clothes_albedo", "clothes_ice", clothes_ice)):
        path = os.path.join(temp, source + ".png")
        with open(path, "wb") as f:
            f.write(glb_image(glb, source))
        px = read_png(path)
        new = np.clip(np.rint(paint(px)), 0, 255).astype(np.int32)
        path = os.path.join(out, name + ".png")
        write_png(path, new)
        got = read_png(path)
        r, g, b = got[..., 0], got[..., 1], got[..., 2]
        print(f"CHECK {name}: {got.shape[1]}x{got.shape[0]} (source {px.shape[1]}x{px.shape[0]}), "
              f"as painted {bool((got == new).all())}, pixels not blue (red < green < blue) "
              f"{int((~((r < g) & (g < b))).sum())}, {os.path.getsize(path)} bytes")


main()
