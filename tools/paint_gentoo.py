"""Paint Gentoo penguin textures for the first penguin (base + 4 colour variants) so he
fits cohesively with the Emperor, Magellanic, Macaroni, and Chinstrap flock:
- Rich deep charcoal-black hood/back/flippers (and deep tinted variants)
- Iconic white Gentoo headband patch arching from above each eye over the crown
- Crisp clean white chest/belly starting cleanly below the dark throat
- Vivid orange-red Gentoo bill with dark top culmen ridge & warm orange feet
"""
import math
import os
import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "models", "penguin")

VARIANTS = [
    ("penguin_gentoo.png",  (0.135, 0.145, 0.165)),  # Rich charcoal-black Gentoo
    ("penguin_blue_1.png",  (0.115, 0.175, 0.275)),  # Deep slate-navy Gentoo
    ("penguin_blue_2.png",  (0.155, 0.225, 0.340)),  # Arctic cobalt Gentoo
    ("penguin_green_1.png", (0.115, 0.225, 0.185)),  # Deep spruce-green Gentoo
    ("penguin_teal_1.png",  (0.105, 0.235, 0.255)),  # Deep ocean-teal Gentoo
]


def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / max(1e-6, e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def paint_one(filename, coat_rgb):
    W, H = 512, 512
    img = bpy.data.images.new(filename, width=W, height=H, alpha=False)
    pixels = [0.0] * (W * H * 4)

    belly_rgb = (0.965, 0.960, 0.945)   # Crisp clean penguin white (matches Chinstrap)
    patch_rgb = (0.975, 0.975, 0.965)   # Bright white Gentoo crown headband
    eye_rgb   = (0.065, 0.065, 0.075)
    bill_rgb  = (0.935, 0.365, 0.205)   # Vivid Gentoo orange-red bill
    bill_dark = (0.160, 0.150, 0.165)   # Sleek dark top culmen ridge
    foot_rgb  = (0.945, 0.485, 0.275)   # Warm orange Gentoo feet

    for y in range(H):
        # Blender image y=0 is bottom; UV v=0 is top of image -> v = 1 - y/(H-1)
        v = 1.0 - y / float(H - 1)
        for x in range(W):
            u = x / float(W - 1)

            if u >= 0.75 and u <= 0.97:
                # Right strip: eye (v 0..0.19), beak (v 0.19..0.34), feet (v 0.34..0.69), flippers (v 0.69..1.0)
                if v < 0.19:
                    r, g, b = eye_rgb
                    # Crisp white catchlight oval
                    du = (u - 0.875) / 0.026
                    dv = (v - 0.062) / 0.017
                    if du * du + dv * dv < 1.0:
                        r, g, b = 0.96, 0.97, 1.0
                elif v < 0.34:
                    # Gentoo bill: dark culmen ridge along top edge, vivid orange-red sides, dark mouth line
                    r, g, b = bill_rgb
                    culmen = 1.0 - smoothstep(0.215, 0.232, v)
                    r = r * (1.0 - culmen) + bill_dark[0] * culmen
                    g = g * (1.0 - culmen) + bill_dark[1] * culmen
                    b = b * (1.0 - culmen) + bill_dark[2] * culmen
                    # Subtle mouth seam line around v ~ 0.272
                    mouth = 1.0 - smoothstep(0.002, 0.007, abs(v - (0.268 + (u - 0.75) * 0.035)))
                    r *= (1.0 - mouth * 0.45)
                    g *= (1.0 - mouth * 0.45)
                    b *= (1.0 - mouth * 0.45)
                elif v < 0.69:
                    # Warm orange feet with soft toe-webbing lines
                    r, g, b = foot_rgb
                    for tu in (0.832, 0.888):
                        line = (1.0 - smoothstep(0.002, 0.008, abs(u - tu))) * (1.0 - smoothstep(0.35, 0.56, v))
                        r *= (1.0 - line * 0.16)
                        g *= (1.0 - line * 0.22)
                        b *= (1.0 - line * 0.22)
                else:
                    # Flippers match coat
                    r, g, b = coat_rgb
            else:
                # Body, head, throat, belly (u in 0..0.75, wrapped on far right u > 0.97 -> front seam)
                uu = u if u < 0.75 else (1.0 - u) * 0.5
                r, g, b = coat_rgb

                # 1. Clean white belly starting below the dark Gentoo throat (v > 0.36)
                # Width of white belly tapers nicely at upper chest and widens smoothly toward bottom
                chest_top = 0.355 + 0.055 * smoothstep(0.0, 0.22, uu)
                belly_edge = 0.225 + 0.045 * math.sin((v - 0.36) * 4.2) + 0.03 * smoothstep(0.68, 0.86, v)
                if v > 0.84:
                    # Bottom underside is white (matches UV layout)
                    w_belly = smoothstep(0.835, 0.86, v)
                else:
                    w_in_v = smoothstep(chest_top - 0.012, chest_top + 0.012, v)
                    w_in_u = 1.0 - smoothstep(belly_edge - 0.012, belly_edge + 0.012, uu)
                    w_belly = w_in_v * w_in_u
                r = r * (1.0 - w_belly) + belly_rgb[0] * w_belly
                g = g * (1.0 - w_belly) + belly_rgb[1] * w_belly
                b = b * (1.0 - w_belly) + belly_rgb[2] * w_belly

                # 2. Iconic Gentoo white crown headband!
                # Arches from just above/behind the eye (uu ~ 0.19..0.38, v ~ 0.14..0.24)
                # right over the crown (uu ~ 0.28..0.44, v ~ 0.00..0.15)
                # Centerline of headband in (uu, v): starts at (0.24, 0.21) and rises to (0.37, 0.04)
                band_u = 0.37 - 0.13 * smoothstep(0.04, 0.21, v)
                # Wider triangular ear-patch behind the eye (v ~ 0.16..0.22), slightly narrower over crown
                band_half_w = 0.048 + 0.036 * smoothstep(0.08, 0.19, v) * (1.0 - smoothstep(0.20, 0.25, v))
                in_band_u = 1.0 - smoothstep(band_half_w - 0.009, band_half_w + 0.009, abs(uu - band_u))
                in_band_v = (1.0 - smoothstep(0.225, 0.245, v)) * smoothstep(0.01, 0.035, v)
                # Also connect across the very top pole (v < 0.08, uu 0.28..0.45) so there's no dark gap on top
                crown_bridge = (1.0 - smoothstep(0.06, 0.095, v)) * (1.0 - smoothstep(0.07, 0.095, abs(uu - 0.36)))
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


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for fname, col in VARIANTS:
        paint_one(fname, col)
