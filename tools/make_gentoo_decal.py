"""Generate a crisp, seamless 2D decal PNG of the Gentoo penguin's white crown-to-eye bonnet headband
(tools/gentoo_bonnet_decal.png) as a single smooth symmetric spline shape — no kinks, no polar pinching!
Coordinates in the 512x512 image:
  - Horizontal (u: -1..+1): left/right across the head (0 = crown centerline, +-1 = outer sides)
  - Vertical   (v: -1..+1): -1 = back of crown, +1 = forward toward the face/eyes
"""
import os
import struct
import zlib
import numpy as np

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "gentoo_bonnet_decal.png")


def spline(pts, per=24, closed=True):
    p = np.array(pts, float)
    n, out = len(p), []
    get = (lambda i: p[i % n]) if closed else (lambda i: p[min(max(i, 0), n - 1)])
    for i in range(n if closed else n - 1):
        a, b, c, d = (get(i + q) for q in (-1, 0, 1, 2))
        for q in range(per):
            t = q / per
            out.append(
                0.5 * (
                    2 * b
                    + (c - a) * t
                    + (2 * a - 5 * b + 4 * c - d) * t * t
                    + (3 * b - a - 3 * c + d) * t ** 3
                )
            )
    return np.array(out)


def signed_dist_poly(poly, u, v):
    # Point-in-polygon + exact distance to edges for crisp anti-aliased SDF
    inside = np.zeros(u.shape, bool)
    best_d2 = np.full(u.shape, 1e9)
    n = len(poly)
    for i in range(n):
        ax, ay = poly[i]
        bx, by = poly[(i + 1) % n]
        if ay != by:
            inside ^= ((ay > v) != (by > v)) & (u < (bx - ax) * (v - ay) / (by - ay) + ax)
        dx, dy = bx - ax, by - ay
        t = np.clip(((u - ax) * dx + (v - ay) * dy) / max(dx * dx + dy * dy, 1e-12), 0.0, 1.0)
        d2 = (u - (ax + t * dx)) ** 2 + (v - (ay + t * dy)) ** 2
        best_d2 = np.minimum(best_d2, d2)
    return np.sqrt(best_d2) * np.where(inside, 1.0, -1.0)


def write_png_rgba(path, px):
    h, w = px.shape[:2]
    raw = b"".join(b"\x00" + px[y].tobytes() for y in range(h))

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body))

    with open(path, "wb") as f:
        f.write(
            b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9))
            + chunk(b"IEND", b"")
        )


def make_decal(size=512):
    # Single continuous symmetric Gentoo headband silhouette (matching 20_gentoo_penguin.jpg):
    # - Sleek thin ribbon across the top crown (v ~ -0.34..-0.22 at u=0)
    # - Flaring smoothly into plump rounded teardrop/shield ear-pads on both sides
    # - Lower-front tips curving gently inward to meet & cross the eyes (u ~ +-0.58, v ~ +0.62)
    right_outer = [
        (0.00, -0.33),
        (0.24, -0.32),
        (0.48, -0.27),
        (0.72, -0.15),
        (0.90, 0.04),
        (0.95, 0.26),
        (0.88, 0.48),
        (0.72, 0.62),
        (0.56, 0.61),   # rounded front-inner tip that touches/crosses the eye!
    ]
    right_inner = [
        (0.46, 0.45),
        (0.44, 0.24),
        (0.42, 0.04),
        (0.32, -0.12),
        (0.16, -0.19),
        (0.00, -0.21),
    ]
    # Mirror cleanly to left side
    pts = (
        right_outer
        + right_inner
        + [(-x, y) for x, y in reversed(right_inner[:-1])]
        + [(-x, y) for x, y in reversed(right_outer[1:])]
    )
    poly = spline(pts, per=12, closed=True)

    xs = np.linspace(-1.0, 1.0, size)
    ys = np.linspace(-1.0, 1.0, size)
    u, v = np.meshgrid(xs, ys)
    sd = signed_dist_poly(poly, u, v)
    t = np.clip((sd + 0.014) / 0.028, 0.0, 1.0)
    alpha = t * t * (3.0 - 2.0 * t)

    px = np.zeros((size, size, 4), dtype=np.uint8)
    px[..., 0] = 255
    px[..., 1] = 255
    px[..., 2] = 255
    px[..., 3] = np.rint(alpha * 255).astype(np.uint8)
    write_png_rgba(OUT, px)
    print(f"WROTE SEAMLESS DECAL: {OUT}")


if __name__ == "__main__":
    make_decal()
