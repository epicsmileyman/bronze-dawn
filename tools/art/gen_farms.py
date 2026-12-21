"""Farm fields for each soil quality: pale and sparse on poor soil, dark and lush on rich soil.
The field fills its square of ground, but its edge is soft and uneven, like the water's shore:
a wavy border of lighter, dry earth that breaks up into the grass in a pixel dither. No fence posts;
a small flag (in the owner's colour) stands inside the field.
Run: python3 tools/art/gen_farms.py  -> mods/core/sprites/buildings/farm_soil<0-4>.png (and farm_soil<0-4>_1.png while building)

For a turned view every field picture (farm_0-2 too) also comes in two parts, so the soil can lie on the
ground while what grows and stands on it stays upright (scripts/game/game_static.gd _draw_field):
  <name>_flat.png     the bare field: the game turns this with the ground
  <name>_up.png       crops, posts and flag alone, and <name>_up_turn.png: the same from 128 angles
                      (a sheet like the buildings', gen_buildings_all.py; not in git, made with those)
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_art as A
import light3d as L
import views3d as V
import views16 as V16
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


def flag(img, n, h, p=None):
    """A little pole with a magenta flag (painted in the owner's colour in the game), inside the field."""
    d = ImageDraw.Draw(img)
    x, y = (p or A.Iso(n, h).p)(n - 0.55, n - 0.45)
    x, y = round(x) // 2 * 2, round(y) // 2 * 2
    d.rectangle([x, y - 16, x + 1, y], fill=A.WOOD_D + (255,))
    d.rectangle([x + 2, y - 16, x + 7, y - 12], fill=A.MAG + (255,))
    return img


# ------------------------------------------------------------------ the parts for a turned view
def _sheet(name, frames):
    """The 128 angles as gen_buildings_all.four_views saves them: angle 0 full size, a half-size sheet."""
    A.save(frames[0], f"{name}_up.png")
    w, h = frames[0].size
    w, h = (w + 1) // 2, (h + 1) // 2
    cols = 16
    sheet = Image.new("RGBA", (w * cols, h * (len(frames) // cols)), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        sheet.paste(f.resize((w, h), Image.NEAREST), (i % cols * w, i // cols * h))
    A.save(sheet, f"{name}_up_turn.png")


def _upright(n, h, size, things):
    """Pictures from every angle of things standing at points of the field: [(u, v, draw(d, x, y))]."""
    out = []
    for a in range(V16.ANGLES):
        vw = V16.View(n, h, size, a * math.tau / V16.ANGLES)
        img = Image.new("RGBA", size, (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        for u, v, draw in sorted(things, key=lambda t: vw.depth(t[0], t[1])):
            x, y = vw.p(u, v)
            draw(d, x, y)
        out.append(A.pixelate(img))
    return out


def _crop(soil):
    def draw(d, x, y):
        x, y = round(x) // 2 * 2, round(y) // 2 * 2
        d.rectangle([x, y - 4, x + 1, y - 1], fill=soil[2] + (255,))
        d.rectangle([x, y - 6, x + 1, y - 5], fill=soil[3] + (255,))
    return draw


def _soil_flag(d, x, y):
    flag(d._image, 0, 0, lambda u, v: (x, y))


def _post(d, x, y):
    d.line([(round(x), round(y)), (round(x), round(y) - 6)], fill=A.WOOD_D + (255,), width=2)


def _post_flag(d, x, y):
    x, y = round(x), round(y)
    _post(d, x, y)
    d.line([(x, y - 6), (x, y - 16)], fill=A.WOOD_D + (255,))
    d.rectangle([x + 1, y - 16, x + 6, y - 12], fill=A.MAG + (255,))


def parts():
    """Every field picture's flat part and its upright parts from all angles."""
    n, h = A.BUILDINGS["farm"]
    size = A.Iso(n, h).new().size
    organic, soil0 = A.FARM_ORGANIC, A.FARM_SOIL
    A.FARM_ORGANIC = True
    for i, soil in enumerate(SOILS):
        A.FARM_SOIL = soil
        flat = A.pixelate(soften(A.building("farm", n, h, 1), n, h, soil, seed=3 + i))
        pole = (n - 0.55, n - 0.45, _soil_flag)
        crops = [(u, v, _crop(soil)) for u, v in A.farm_crops(n, soil[4])]
        for name, things in ((f"buildings/farm_soil{i}", crops + [pole]), (f"buildings/farm_soil{i}_1", [pole])):
            A.save(flat, f"{name}_flat.png")
            _sheet(name, _upright(n, h, size, things))
    # the plain fields (no soil known) and the site just marked out
    A.FARM_SOIL = soil0
    c = [(0.1, 0.1, _post), (n - 0.1, 0.1, _post), (0.1, n - 0.1, _post), (n - 0.1, n - 0.1, _post_flag)]
    bare = A.building("farm", n, h, 1)
    A.FARM_ORGANIC = organic
    ground = A.Iso(n, h).new()
    A.pad(A.Iso(n, h), ImageDraw.Draw(ground))
    for st in (1, 2):
        whole = ground.copy()
        whole.alpha_composite(bare)
        A.save(A.pixelate(whole), f"buildings/farm_{st}_flat.png")
        _sheet(f"buildings/farm_{st}", _upright(n, h, size, c))
    A.save(A.pixelate(ground), "buildings/farm_0_flat.png")
    installed = A.box is L.box
    if not installed:
        L.install()
    rec, img = V.record(lambda: A.building("farm", n, h, 0), [A])
    _sheet("buildings/farm_0", [A.pixelate(V16.render(rec, img.size, n, h, a)) for a in range(V16.ANGLES)])
    if not installed:
        L.uninstall()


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
    A.FARM_ORGANIC = False
    parts()
    print("done")
