"""Generate a crisp, angular 2D decal PNG of the Gentoo penguin's white crown-to-eye bonnet headband
(tools/gentoo_bonnet_decal.png) matching art/concepts/20_gentoo_penguin.jpg:
  - Thin sleek crown ribbon across the top
  - Crisp, angular triangular/wedge wing on each side (NOT a round blob!)
  - Distinct turn at the outer-back corner and flat-angled lower edge sweeping right into the eye!
"""
import os
import struct
import zlib
import numpy as np

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "gentoo_bonnet_decal.png")


def spline(pts, per=16, closed=True):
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
    # Crisp, angular Gentoo bonnet silhouette (matching 20_gentoo_penguin.jpg):
    # - Sleek thin crown ribbon across the top center (v ~ -0.33..-0.23)
    # - Straighter, cleaner diagonal outer edge down to a crisp softened-angle back corner
    # - Flat-ish lower edge turning sharply inward right toward the eye tip!
    # - Clean arched inner brow edge turning sharply down into the eye!
    # Upright top-down bonnet decal (projected at ~12 deg tilt so it wraps straight down from crown):
    # - Thin white crown arch at top center (v ~ -0.18..-0.06 at u=0)
    # - Back edge sweeps straight down / slightly back to a distinct corner behind the eye (v ~ -0.28 at u=0.95)
    # - Bottom edge runs cleanly forward from that back corner into the eye (u=0.56, v=+0.54)
    # - Wide semicircular dark forehead dome framed by the inner edge!
    right_outer = [
        (0.00, -0.08),
        (0.26, -0.10),
        (0.54, -0.18),
        (0.80, -0.24),
        (0.96, -0.16),   # crisp outer-back corner behind the eye!
        (0.97, 0.14),
        (0.88, 0.42),
        (0.72, 0.56),
        (0.57, 0.54),   # front tip meeting/crossing the eye!
    ]
    right_inner = [
        (0.58, 0.38),   # wide smooth semicircular dark forehead dome!
        (0.58, 0.18),
        (0.50, 0.04),
        (0.35, 0.00),
        (0.18, 0.02),
        (0.00, 0.03),
    ]
    pts = (
        right_outer
        + right_inner
        + [(-x, y) for x, y in reversed(right_inner[:-1])]
        + [(-x, y) for x, y in reversed(right_outer[1:])]
    )
    poly = spline(pts, per=10, closed=True)

    xs = np.linspace(-1.0, 1.0, size)
    ys = np.linspace(-1.0, 1.0, size)
    u, v = np.meshgrid(xs, ys)
    sd = signed_dist_poly(poly, u, v)
    t = np.clip((sd + 0.012) / 0.024, 0.0, 1.0)
    alpha = t * t * (3.0 - 2.0 * t)

    px = np.zeros((size, size, 4), dtype=np.uint8)
    px[..., 0] = 255
    px[..., 1] = 255
    px[..., 2] = 255
    px[..., 3] = np.rint(alpha * 255).astype(np.uint8)
    write_png_rgba(OUT, px)
    print(f"WROTE ANGULAR DECAL: {OUT}")


if __name__ == "__main__":
    make_decal()
