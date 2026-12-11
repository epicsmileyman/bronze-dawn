"""Farm fields for each soil quality: pale and sparse on poor soil, dark and lush on rich soil.
The field fills its square of ground, but its edge is soft and uneven, like the water's shore:
a wavy border of lighter, dry earth that breaks up into the grass in a pixel dither. No fence posts;
a small flag (in the owner's colour) stands inside the field.
Run: python3 tools/art/gen_farms.py  -> mods/core/sprites/buildings/farm_soil<0-4>.png (and farm_soil<0-4>_1.png while building)
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_art as A
from PIL import Image, ImageDraw

SOILS = [
    # field          furrow          crop            crop highlight  density
    ((198, 172, 122), (172, 146, 100), (170, 164, 78), (204, 194, 104), 3),   # poor: dusty, a few dry stalks
    ((178, 140, 94), (150, 114, 76), (140, 158, 66), (180, 190, 88), 2),      # thin
    ((150, 112, 70), (120, 86, 54), A.GREEN, A.GREEN_L, 1),                    # average (the old look)
    ((116, 82, 52), (90, 60, 38), (92, 150, 56), (132, 186, 72), 1),          # good: dark loam
    ((84, 56, 38), (60, 38, 26), (70, 140, 52), (112, 182, 70), 1),           # rich: black earth, lush crops
]


def _wave(t, seed):
    """Smooth bumps along the field's edge (t: 0..1 round the edge), repeating cleanly."""
    v = 0.0
    for k, (f, a) in enumerate(((2, 0.5), (3, 0.3), (5, 0.22), (8, 0.12))):
        v += a * math.sin(math.tau * f * t + seed * (1.7 + k * 0.9))
    return v


def soften(img, n, h, soil, seed):
    """Wavy, blended edges. Works on the art-pixel grid (2x2 screen pixels), so pixelate() keeps it."""
    field = soil[0]
    rim = tuple(min(255, int(c * 1.13 + 10)) for c in field)          # dry, lighter earth at the edge
    W = img.width
    px = img.load()
    for y in range(0, img.height, 2):
        for x in range(0, W, 2):
            if all(px[min(W - 1, x + dx), min(img.height - 1, y + dy)][3] == 0 for dx in (0, 1) for dy in (0, 1)):
                continue
            cx, cy = x + 1, y + 1
            a = (cx - W / 2) * 2 / A.TW          # u - v
            b = (cy - h) * 2 / A.TH              # u + v
            u, v = (a + b) / 2, (b - a) / 2
            if u < -0.3 or v < -0.3 or u > n + 0.3 or v > n + 0.3:
                continue
            # how far in from the edge (in tiles), and where along the edge we are
            e = min(u, v, n - u, n - v)
            ang = math.atan2(v - n / 2, u - n / 2) / math.tau % 1.0
            edge = 0.17 + 0.1 * _wave(ang, seed)
            # corners: rounded off
            cu, cv = min(u, n - u), min(v, n - v)
            if cu < 0.5 and cv < 0.5:
                e = min(e, 0.5 - math.hypot(0.5 - cu, 0.5 - cv))
            ax, ay = x // 2, y // 2
            sparse = (ax + 2 * ay) % 3 == 0
            if e < edge - 0.07:
                col = None                                      # grass
            elif e < edge:
                col = rim if sparse else None                   # a few crumbs of earth in the grass
            elif e < edge + 0.07:
                col = rim                                       # the dry-earth rim, like the water's shore
            else:
                continue
            for dy in (0, 1):
                for dx in (0, 1):
                    if x + dx < W and y + dy < img.height:
                        px[x + dx, y + dy] = (col + (255,)) if col else (0, 0, 0, 0)
    return img


def flag(img, n, h):
    """A little pole with a magenta flag (painted in the owner's colour in the game), inside the field."""
    iso = A.Iso(n, h)
    d = ImageDraw.Draw(img)
    x, y = iso.p(n - 0.55, n - 0.45)
    x, y = round(x) // 2 * 2, round(y) // 2 * 2
    d.rectangle([x, y - 16, x + 1, y], fill=A.WOOD_D + (255,))
    d.rectangle([x + 2, y - 16, x + 7, y - 12], fill=A.MAG + (255,))
    return img


if __name__ == "__main__":
    n, h = A.BUILDINGS["farm"]
    A.FARM_ORGANIC = True
    sheet = Image.new("RGBA", (5 * 140, 90), (120, 170, 64, 255))
    for i, soil in enumerate(SOILS):
        A.FARM_SOIL = soil
        for stage, name in ((2, f"buildings/farm_soil{i}.png"), (1, f"buildings/farm_soil{i}_1.png")):
            img = A.building("farm", n, h, stage)
            img = flag(soften(img, n, h, soil, seed=3 + i), n, h)
            img = A.pixelate(img)
            A.save(img, name)
            if stage == 2:
                sheet.alpha_composite(img, (i * 140, 5))
    sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST).save("/tmp/farm_soils.png")
    print("done")
