"""Paint Gentoo penguin textures (base + 5 colour variants incl. Purple), generate Purple
textures for the other 4 penguin kinds, and boost Chinstrap's coat colours so they show up clearly!
"""
import math
import os
import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "models", "penguin")

GENTOO_VARIANTS = [
    ("penguin_gentoo.png",   (0.135, 0.145, 0.165)),  # Rich charcoal-black Gentoo
    ("penguin_blue_1.png",   (0.115, 0.185, 0.305)),  # Deep slate-navy Gentoo
    ("penguin_blue_2.png",   (0.165, 0.265, 0.420)),  # Arctic cobalt Gentoo
    ("penguin_green_1.png",  (0.115, 0.265, 0.195)),  # Deep spruce-green Gentoo
    ("penguin_teal_1.png",   (0.105, 0.285, 0.305)),  # Deep ocean-teal Gentoo
    ("penguin_purple_1.png", (0.215, 0.160, 0.265)),  # Soft dusty plum-slate Gentoo
]


def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / max(1e-6, e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def paint_gentoo(filename, coat_rgb):
    W, H = 512, 512
    img = bpy.data.images.new(filename, width=W, height=H, alpha=False)
    pixels = [0.0] * (W * H * 4)

    belly_rgb = (0.965, 0.960, 0.945)
    patch_rgb = (0.980, 0.980, 0.970)
    eye_rgb   = (0.065, 0.065, 0.075)
    bill_rgb  = (0.945, 0.355, 0.185)   # Vivid Gentoo orange-red bill sides
    bill_dark = (0.115, 0.110, 0.125)   # Tapered black top culmen like Emperor
    foot_rgb  = (0.945, 0.485, 0.275)

    for y in range(H):
        v = 1.0 - y / float(H - 1)
        for x in range(W):
            u = x / float(W - 1)
            if u >= 0.75 and u <= 0.97:
                if v < 0.19:
                    r, g, b = eye_rgb
                    du = (u - 0.875) / 0.026
                    dv = (v - 0.062) / 0.017
                    if du * du + dv * dv < 1.0:
                        r, g, b = 0.96, 0.97, 1.0
                elif v < 0.34:
                    # Gentoo bill: sleek black top culmen tapering down toward the tip (u=0.75 base -> 0.97 tip),
                    # matching the Emperor's accurate tapered dark upper beak!
                    t_tip = (u - 0.75) / 0.22
                    # Upper black edge sweeps smoothly down from v=0.235 at base to v=0.315 at tip
                    culmen_v = 0.232 + 0.085 * pow(max(0.0, t_tip), 1.35)
                    is_black = 1.0 - smoothstep(culmen_v - 0.008, culmen_v + 0.008, v)
                    r = bill_rgb[0] * (1.0 - is_black) + bill_dark[0] * is_black
                    g = bill_rgb[1] * (1.0 - is_black) + bill_dark[1] * is_black
                    b = bill_rgb[2] * (1.0 - is_black) + bill_dark[2] * is_black
                    # Subtle mouth seam line
                    mouth = 1.0 - smoothstep(0.002, 0.006, abs(v - (0.274 + t_tip * 0.015)))
                    r *= (1.0 - mouth * 0.38)
                    g *= (1.0 - mouth * 0.38)
                    b *= (1.0 - mouth * 0.38)
                elif v < 0.69:
                    r, g, b = foot_rgb
                    for tu in (0.832, 0.888):
                        line = (1.0 - smoothstep(0.002, 0.008, abs(u - tu))) * (1.0 - smoothstep(0.35, 0.56, v))
                        r *= (1.0 - line * 0.16)
                        g *= (1.0 - line * 0.22)
                        b *= (1.0 - line * 0.22)
                else:
                    r, g, b = coat_rgb
            else:
                uu = u if u < 0.75 else (1.0 - u) * 0.5
                r, g, b = coat_rgb

                # Clean white belly starting below dark throat
                chest_top = 0.355 + 0.055 * smoothstep(0.0, 0.22, uu)
                belly_edge = 0.225 + 0.045 * math.sin((v - 0.36) * 4.2) + 0.03 * smoothstep(0.68, 0.86, v)
                if v > 0.84:
                    w_belly = smoothstep(0.835, 0.86, v)
                else:
                    w_in_v = smoothstep(chest_top - 0.012, chest_top + 0.012, v)
                    w_in_u = 1.0 - smoothstep(belly_edge - 0.012, belly_edge + 0.012, uu)
                    w_belly = w_in_v * w_in_u
                r = r * (1.0 - w_belly) + belly_rgb[0] * w_belly
                g = g * (1.0 - w_belly) + belly_rgb[1] * w_belly
                b = b * (1.0 - w_belly) + belly_rgb[2] * w_belly

                # Iconic Gentoo white crown headband REACHING ALL THE WAY DOWN TO THE EYES!
                # Arches from right at the eye (uu ~ 0.12..0.28, v ~ 0.24..0.285) over the crown (uu ~ 0.28..0.44, v ~ 0.0..0.15)
                band_u = 0.36 - 0.20 * smoothstep(0.04, 0.275, v)
                # Wider teardrop ear-patch right behind/above the eye, smoothly tapering over the crown
                band_half_w = 0.052 + 0.055 * smoothstep(0.11, 0.23, v) * (1.0 - smoothstep(0.255, 0.295, v))
                in_band_u = 1.0 - smoothstep(band_half_w - 0.009, band_half_w + 0.009, abs(uu - band_u))
                in_band_v = (1.0 - smoothstep(0.268, 0.292, v)) * smoothstep(0.008, 0.032, v)
                crown_bridge = (1.0 - smoothstep(0.06, 0.095, v)) * (1.0 - smoothstep(0.075, 0.10, abs(uu - 0.36)))
                w_patch = max(in_band_u * in_band_v, crown_bridge)
                r = r * (1.0 - w_patch) + patch_rgb[0] * w_patch
                g = g * (1.0 - w_patch) + patch_rgb[1] * w_patch
                b = b * (1.0 - w_patch) + patch_rgb[2] * w_patch

            idx = (y * W + x) * 4
            pixels[idx] = r
            pixels[idx + 1] = g
            pixels[idx + 2] = b
            pixels[idx + 3] = 1.0

    img.pixels = pixels
    out_path = os.path.join(OUT_DIR, filename)
    img.filepath_raw = out_path
    img.file_format = 'PNG'
    img.save()
    print(f"PAINTED: {out_path}")


def recolor_dark_plumage(src_name, dst_name, target_rgb):
    """Recolour ONLY dark/neutral plumage pixels of a species texture (keeping white belly,
    yellow crests/neck, eyes, beak, and feet untouched) into a vivid coat colour!"""
    src_path = os.path.join(OUT_DIR, src_name)
    dst_path = os.path.join(OUT_DIR, dst_name)
    img = bpy.data.images.load(src_path, check_existing=False)
    W, H = img.size
    pix = list(img.pixels)
    tr, tg, tb = target_rgb
    for y in range(H):
        v = 1.0 - y / float(H - 1)
        for x in range(W):
            u = x / float(W - 1)
            # Keep eyes, beak, and feet strip untouched (u in 0.75..0.97, v < 0.69)
            if u >= 0.745 and u <= 0.975 and v < 0.695:
                continue
            idx = (y * W + x) * 4
            r, g, b = pix[idx], pix[idx + 1], pix[idx + 2]
            luma = 0.299 * r + 0.587 * g + 0.114 * b
            sat = max(r, g, b) - min(r, g, b)
            # Only tint dark/cool/neutral plumage (skip bright white belly & saturated yellow/orange markings)
            if luma < 0.56 and sat < 0.22:
                # Preserve subtle shading gradient of the original plumage
                shade = 0.65 + (luma / 0.56) * 0.65
                w = 1.0 - smoothstep(0.40, 0.56, luma)
                nr = min(1.0, tr * shade)
                ng = min(1.0, tg * shade)
                nb = min(1.0, tb * shade)
                pix[idx]     = r * (1.0 - w) + nr * w
                pix[idx + 1] = g * (1.0 - w) + ng * w
                pix[idx + 2] = b * (1.0 - w) + nb * w
    out_img = bpy.data.images.new(dst_name, width=W, height=H, alpha=False)
    out_img.pixels = pix
    out_img.filepath_raw = dst_path
    out_img.file_format = 'PNG'
    out_img.save()
    print(f"RECOLOURED: {dst_path}")


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    # 1. Gentoo base + 5 colours (incl. Purple)
    for fname, col in GENTOO_VARIANTS:
        paint_gentoo(fname, col)
    # 2. Soft dusty plum-purple coat for the other 4 penguin species
    for sp in ("emperor", "magellanic", "macaroni", "chinstrap"):
        recolor_dark_plumage(f"penguin_{sp}.png", f"penguin_{sp}_purple_1.png", (0.245, 0.180, 0.310))
    # 3. Boost Chinstrap's blue/green/teal coats so they show up vividly!
    chinstrap_boosts = [
        ("penguin_chinstrap_blue_1.png",  (0.16, 0.30, 0.54)),
        ("penguin_chinstrap_blue_2.png",  (0.22, 0.42, 0.68)),
        ("penguin_chinstrap_green_1.png", (0.16, 0.44, 0.30)),
        ("penguin_chinstrap_teal_1.png",  (0.14, 0.46, 0.50)),
    ]
    for dst, col in chinstrap_boosts:
        recolor_dark_plumage("penguin_chinstrap.png", dst, col)
