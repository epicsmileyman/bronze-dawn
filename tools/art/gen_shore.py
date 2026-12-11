"""Rounded shorelines: water tiles drawn on a second grid whose corners sit on the map's tile centres
(a "dual grid"). Each tile's 4 corners are water or land, so 16 shapes cover every shoreline.
Inside a tile the water edge follows a smooth curve, with a foam line and a strip of wet sand,
so rivers and lakes get round banks instead of staircase edges.

Run: python3 tools/art/gen_shore.py   -> mods/core/sprites/tiles/shore/shore_<mask>_<variant>.png
mask bits: 1 = top corner, 2 = right, 4 = bottom, 8 = left (in screen terms).
"""
import math
import os
import random
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites", "tiles", "shore")
W, H = 32, 16      # art pixels; saved at 2x like every other tile (64x32)
VARIANTS = {15: 4}  # open water gets a few variants so waves don't repeat; edges get 2
WATER = (64, 140, 168); WATER_D = (48, 118, 150); WATER_L = (110, 186, 206)
FOAM = (214, 236, 232); WET = (186, 160, 112); WET_D = (166, 140, 96)


def smooth(t):
    return t * t * (3 - 2 * t)


def field(mask, u, v, seed):
    a = 1.0 if mask & 1 else 0.0   # top    (u=0, v=0)
    b = 1.0 if mask & 2 else 0.0   # right  (u=1, v=0)
    c = 1.0 if mask & 4 else 0.0   # bottom (u=1, v=1)
    d = 1.0 if mask & 8 else 0.0   # left   (u=0, v=1)
    su, sv = smooth(u), smooth(v)
    f = a * (1 - su) * (1 - sv) + b * su * (1 - sv) + c * su * sv + d * (1 - su) * sv
    # gentle wobble so shores aren't perfectly geometric; zero on the tile's edges so tiles join up
    wob = math.sin(math.pi * u) * math.sin(math.pi * v)
    f += 0.07 * wob * math.sin(u * 9.1 + seed * 1.7) * math.cos(v * 7.3 + seed)
    return f


def make(mask, variant):
    rng = random.Random(mask * 97 + variant * 13 + 5)
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = img.load()
    vals = {}
    for y in range(H):
        for x in range(W):
            xi = x - W / 2 + 0.5
            yi = y + 0.5
            u = (xi / (W / 2) + yi / (H / 2)) / 2
            v = (yi / (H / 2) - xi / (W / 2)) / 2
            if u < 0 or v < 0 or u > 1 or v > 1:
                continue      # outside the diamond
            vals[(x, y)] = field(mask, u, v, variant)
    for (x, y), f in vals.items():
        if f >= 0.5:
            # water, a touch darker in the middle of open water
            px[x, y] = WATER + (255,)
        elif f >= 0.36:
            px[x, y] = (WET_D if f > 0.45 else WET) + (255,)
        elif f >= 0.28:
            # damp sand fading into whatever ground is underneath
            if (x + y) % 2 == 0:
                px[x, y] = WET + (150,)
    # foam: water pixels touching the wet sand
    for (x, y), f in vals.items():
        if f < 0.5:
            continue
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            g = vals.get((x + dx, y + dy))
            if g is not None and g < 0.5:
                px[x, y] = FOAM + (255,)
                break
    # little wave glints out in the water
    for _ in range(3 if mask == 15 else 1):
        for tries in range(20):
            x, y = rng.randrange(3, W - 6), rng.randrange(2, H - 2)
            if all(vals.get((x + k, y), 0) > 0.8 for k in range(3)):
                for k in range(3):
                    px[x + k, y] = WATER_L + (255,)
                break
    return img.resize((W * 2, H * 2), Image.NEAREST)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    sheet = Image.new("RGBA", (16 * 68, 4 * 36), (196, 178, 112, 255))
    for mask in range(1, 16):
        for v in range(VARIANTS.get(mask, 2)):
            img = make(mask, v)
            img.save(os.path.join(OUT, f"shore_{mask}_{v}.png"))
            if v < 4:
                sheet.alpha_composite(img, (mask * 68, v * 36))
    sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST).save("/tmp/shore_sheet.png")
    print("done")
