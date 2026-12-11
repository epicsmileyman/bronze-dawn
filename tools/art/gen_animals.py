"""Wild animals (like the gazelle in gen_art.py): grazing head up, head down, and lying dead, in one
3-frame sheet each - hare, deer, ostrich, wild boar, aurochs - plus fish shoals for the water.
Run: python3 tools/art/gen_animals.py   -> mods/core/sprites/resources/<animal>.png, fish_0.png, fish_1.png
"""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(HERE, "..", "..", "mods", "core", "sprites", "resources")
OUT = (40, 28, 20)
HORN = (70, 50, 36)


def outline(img):
    px = img.load()
    w, h = img.size
    solid = {(x, y) for y in range(h) for x in range(w) if px[x, y][3] == 255}
    for (x, y) in list(solid):
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in solid and px[nx, ny][3] < 200:
                px[nx, ny] = OUT + (255,)


def quadruped(W, H, body, legs, colors, head, extra=None):
    """body: (x0, y0, x1, y1) of the barrel; legs: length; head: (size, neck length); extra(draw, f, hx, hy)."""
    BODY, BODY_D, BELLY = colors
    frames = []
    foot = H - 3
    for f in range(3):
        img = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
        x0, y0, x1, y1 = body
        d.ellipse([x0 - 1, foot - 1, x1 + 1, foot + 2], fill=(0, 0, 0, 60))
        hs, neck = head
        if f < 2:
            top = foot - legs - (y1 - y0)
            d.ellipse([x0, top, x1, top + (y1 - y0)], fill=BODY + (255,))
            d.line([(x0 + 2, top + (y1 - y0) - 1), (x1 - 2, top + (y1 - y0) - 1)], fill=BELLY + (255,))
            for lx in (x0 + 2, x0 + 4, x1 - 4, x1 - 2):
                d.line([(lx, top + (y1 - y0) - 1), (lx, foot)], fill=BODY_D + (255,))
            d.point((x0, top + 1), fill=BODY_D + (255,))   # tail
            if f == 0:     # head up
                hx, hy = x1 + neck // 2, top - neck + 2
                d.line([(x1 - 2, top + 2), (hx, hy + hs // 2)], fill=BODY + (255,), width=2)
            else:          # grazing
                hx, hy = x1 + neck // 2 + 1, foot - hs - 1
                d.line([(x1 - 2, top + 3), (hx, hy + 1)], fill=BODY + (255,), width=2)
                d.point((hx + hs, foot), fill=(98, 150, 58, 255)); d.point((hx + hs - 1, foot), fill=(150, 196, 80, 255))
            d.ellipse([hx, hy, hx + hs + 1, hy + hs], fill=BODY + (255,))
            d.point((hx + hs - 1, hy + 1), fill=OUT + (255,))
            if extra:
                extra(d, f, hx, hy)
        else:              # lying dead
            ly = foot - (y1 - y0) // 2 - 2
            d.ellipse([x0 - 1, ly, x1 - 1, ly + (y1 - y0) - 1], fill=BODY + (255,))
            d.line([(x0 + 1, ly + (y1 - y0) - 3), (x1 - 2, ly + (y1 - y0) - 3)], fill=BELLY + (255,))
            d.ellipse([x1 - 2, ly + 1, x1 + hs - 1, ly + 1 + hs], fill=BODY + (255,))
            if extra:
                extra(d, 2, x1 - 2, ly + 1)
            for lx in (x0 + 3, x0 + 6, x0 + 9):
                d.line([(lx, ly + (y1 - y0) - 1), (lx + 3, foot)], fill=BODY_D + (255,))
            d.point(((x0 + x1) // 2, ly + 2), fill=(160, 30, 30, 255)); d.point(((x0 + x1) // 2 + 1, ly + 2), fill=(130, 20, 20, 255))
        outline(img)
        frames.append(img)
    return frames


def hare():
    def ears(d, f, hx, hy):
        if f < 2:
            d.line([(hx, hy), (hx - 1, hy - 3)], fill=(150, 120, 90, 255)); d.line([(hx + 1, hy), (hx + 1, hy - 3)], fill=(150, 120, 90, 255))
    return quadruped(20, 20, (7, 0, 13, 3), 1, ((170, 140, 104), (130, 104, 76), (226, 214, 190)), (2, 1), ears)


def deer():
    def antlers(d, f, hx, hy):
        if f < 2:
            for ax in (hx + 1, hx + 3):
                d.line([(ax, hy), (ax - 1, hy - 5)], fill=HORN + (255,))
                d.point((ax - 2, hy - 3), fill=HORN + (255,)); d.point((ax, hy - 4), fill=HORN + (255,))
    return quadruped(34, 42, (8, 0, 24, 7), 8, ((168, 108, 62), (128, 78, 42), (236, 220, 196)), (4, 6), antlers)


def boar():
    def tusks(d, f, hx, hy):
        d.point((hx + 4, hy + 3), fill=(240, 236, 220, 255)); d.point((hx + 5, hy + 2), fill=(240, 236, 220, 255))
        if f < 2:
            for x in range(10, 22, 2):
                d.point((x, hy + 1 if f == 0 else hy - 5), fill=(60, 44, 34, 255))     # bristly back
    return quadruped(34, 36, (7, 0, 24, 9), 4, ((96, 72, 56), (66, 48, 38), (130, 104, 84)), (5, 2), tusks)


def aurochs():
    def horns(d, f, hx, hy):
        if f < 2:
            d.line([(hx + 1, hy), (hx - 2, hy - 3)], fill=(220, 210, 180, 255)); d.point((hx - 2, hy - 4), fill=(60, 50, 40, 255))
            d.line([(hx + 4, hy), (hx + 6, hy - 3)], fill=(220, 210, 180, 255)); d.point((hx + 6, hy - 4), fill=(60, 50, 40, 255))
    return quadruped(42, 42, (8, 0, 29, 11), 7, ((70, 52, 40), (46, 34, 26), (110, 90, 70)), (7, 4), horns)


def ostrich():
    frames = []
    W, H = 30, 46
    foot = H - 3
    BODY, WING, NECK = (56, 48, 44), (238, 232, 220), (214, 170, 140)
    for f in range(3):
        img = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
        d.ellipse([8, foot - 1, 22, foot + 2], fill=(0, 0, 0, 60))
        if f < 2:
            d.line([(13, foot - 12), (12, foot)], fill=NECK + (255,)); d.line([(17, foot - 12), (18, foot)], fill=NECK + (255,))
            d.ellipse([8, foot - 20, 22, foot - 11], fill=BODY + (255,))
            d.ellipse([7, foot - 18, 13, foot - 13], fill=WING + (255,))
            if f == 0:
                d.line([(20, foot - 18), (21, foot - 31)], fill=NECK + (255,), width=2)
                d.ellipse([20, foot - 34, 24, foot - 30], fill=NECK + (255,)); d.point((23, foot - 32), fill=OUT + (255,))
            else:
                d.line([(20, foot - 16), (24, foot - 4)], fill=NECK + (255,), width=2)
                d.ellipse([23, foot - 5, 27, foot - 1], fill=NECK + (255,))
        else:
            d.ellipse([5, foot - 8, 20, foot - 1], fill=BODY + (255,)); d.ellipse([6, foot - 7, 11, foot - 3], fill=WING + (255,))
            d.line([(19, foot - 3), (27, foot - 2)], fill=NECK + (255,), width=2)
            d.point((12, foot - 6), fill=(160, 30, 30, 255))
        outline(img)
        frames.append(img)
    return frames


def fish(n):
    """A shoal under the surface: dark shapes and a silver glint (drawn over the water)."""
    img = Image.new("RGBA", (32, 24), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
    spots = [(8, 12), (15, 9), (20, 14), (12, 16), (23, 10)] if n == 0 else [(10, 10), (17, 13), (22, 9), (13, 15)]
    for i, (x, y) in enumerate(spots):
        d.ellipse([x - 3, y - 1, x + 2, y + 1], fill=(30, 60, 70, 150))
        d.point((x + 3, y), fill=(30, 60, 70, 150))
        if i % 2 == 0:
            d.point((x - 1, y - 1), fill=(220, 236, 240, 220))
    return img


def sheet(frames):
    w, h = frames[0].size
    s = Image.new("RGBA", (w * len(frames), h), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        s.paste(f, (i * w, 0))
    return s.resize((s.width * 2, s.height * 2), Image.NEAREST)


if __name__ == "__main__":
    for name, fn in (("hare", hare), ("deer", deer), ("boar", boar), ("aurochs", aurochs), ("ostrich", ostrich)):
        sheet(fn()).save(os.path.join(OUT_DIR, name + ".png"))
    for n in range(2):
        f = fish(n)
        f.resize((f.width * 2, f.height * 2), Image.NEAREST).save(os.path.join(OUT_DIR, "fish_%d.png" % n))
    # preview
    names = ["hare", "deer", "boar", "aurochs", "ostrich"]
    ims = [Image.open(os.path.join(OUT_DIR, n + ".png")) for n in names] + [Image.open(os.path.join(OUT_DIR, "gazelle.png"))]
    W = max(i.width for i in ims); H = sum(i.height + 4 for i in ims)
    prev = Image.new("RGBA", (W, H), (120, 170, 70, 255))
    y = 0
    for im in ims:
        prev.alpha_composite(im, (0, y)); y += im.height + 4
    prev.resize((prev.width * 2, prev.height * 2), Image.NEAREST).save("/tmp/animals_preview.png")
    print("animals done")
