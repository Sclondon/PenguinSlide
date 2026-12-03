"""Paint Gentoo penguin textures (base + 5 colour variants incl. Purple), generate Purple
textures for the other 4 penguin kinds, and boost Chinstrap's coat colours so they show up clearly!
"""
import math
import os
import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "models", "penguin")

GENTOO_VARIANTS = [
    ("penguin_gentoo.png",   (0.175, 0.172, 0.185)),  # Soft matte charcoal Gentoo (matches 20_gentoo_penguin.jpg)
    ("penguin_blue_1.png",   (0.135, 0.205, 0.325)),  # Deep slate-navy Gentoo
    ("penguin_blue_2.png",   (0.185, 0.285, 0.440)),  # Arctic cobalt Gentoo
    ("penguin_green_1.png",  (0.135, 0.285, 0.215)),  # Deep spruce-green Gentoo
    ("penguin_teal_1.png",   (0.125, 0.305, 0.325)),  # Deep ocean-teal Gentoo
    ("penguin_purple_1.png", (0.235, 0.180, 0.285)),  # Soft dusty plum-slate Gentoo
]


def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / max(1e-6, e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def paint_gentoo(filename, coat_rgb):
    W, H = 512, 512
    img = bpy.data.images.new(filename, width=W, height=H, alpha=False)
    pixels = [0.0] * (W * H * 4)

    belly_rgb = (0.968, 0.962, 0.945)
    patch_rgb = (0.985, 0.982, 0.972)
    eye_rgb   = (0.080, 0.078, 0.088)
    bill_rgb  = (0.850, 0.345, 0.195)   # Warm terracotta-orange Gentoo lower bill (matches 20_gentoo_penguin.jpg)
    bill_dark = (0.235, 0.232, 0.255)   # Soft slate-charcoal upper culmen
    foot_rgb  = (0.880, 0.430, 0.245)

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

                # Clean white belly starting smoothly below dark throat (matches 20_gentoo_penguin.jpg)
                chest_top = 0.365 + 0.042 * smoothstep(0.0, 0.22, uu)
                belly_edge = 0.218 + 0.042 * math.sin((v - 0.36) * 4.0) + 0.03 * smoothstep(0.68, 0.86, v)
                if v > 0.84:
                    w_belly = smoothstep(0.835, 0.86, v)
                else:
                    w_in_v = smoothstep(chest_top - 0.012, chest_top + 0.012, v)
                    w_in_u = 1.0 - smoothstep(belly_edge - 0.012, belly_edge + 0.012, uu)
                    w_belly = w_in_v * w_in_u
                r = r * (1.0 - w_belly) + belly_rgb[0] * w_belly
                g = g * (1.0 - w_belly) + belly_rgb[1] * w_belly
                b = b * (1.0 - w_belly) + belly_rgb[2] * w_belly

                # Iconic Gentoo white bonnet headband matching 20_gentoo_penguin.jpg:
                # 1. Sleek continuous thin white ribbon arching cleanly across the top of the crown (uu=0..0.32)
                crown_v = 0.052 + 0.075 * smoothstep(0.0, 0.28, uu)
                crown_half = 0.022 + 0.016 * smoothstep(0.14, 0.28, uu)
                crown_band = (1.0 - smoothstep(crown_half - 0.006, crown_half + 0.006, abs(v - crown_v))) * (1.0 - smoothstep(0.28, 0.34, uu))
                # 2. Smooth swept-back white ear-patch right behind/above each eye (uu ~ 0.19..0.34, v ~ 0.11..0.245)
                pu = (uu - 0.255) / 0.078
                pv = (v - 0.182) / 0.068
                ear_lobe = 1.0 - smoothstep(0.84, 1.04, math.sqrt(pu * pu + pv * pv))
                # Keep the lower front edge clean above the eye
                ear_lobe *= (1.0 - smoothstep(0.238, 0.258, v)) * smoothstep(0.145, 0.175, uu)
                w_patch = max(crown_band, ear_lobe)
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
