"""Ground details for the seasons, drawn over the map tiles: snow drifts (winter), fallen leaves
(autumn), wild flowers (spring), dry grass (summer). Four variants each, one tile in size.

Run: python3 tools/art/gen_seasons.py
"""
import os, random, sys, math
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_art as A

TW, TH = A.TW, A.TH


def inside(x, y, m=2):
    # within the tile diamond (with a margin)
    return abs(x - TW / 2) / (TW / 2 - m) + abs(y - TH / 2) / (TH / 2 - m / 2) <= 1.0


def snow(rng):
    img = Image.new("RGBA", (TW, TH), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
    # soft drifts: overlapping ellipses, a shadowed lower edge
    for _ in range(rng.randint(5, 8)):
        cx, cy = rng.uniform(10, TW - 10), rng.uniform(7, TH - 7)
        if not inside(cx, cy, 8):
            continue
        rx, ry = rng.uniform(6, 14), rng.uniform(3, 6)
        d.ellipse([cx - rx, cy - ry + 1, cx + rx, cy + ry + 1], fill=(196, 212, 232, 255))
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(244, 248, 255, 255))
        d.ellipse([cx - rx * 0.5, cy - ry * 0.7, cx + rx * 0.3, cy - ry * 0.1], fill=(255, 255, 255, 255))
    for _ in range(10):
        x, y = rng.uniform(4, TW - 4), rng.uniform(2, TH - 2)
        if inside(x, y):
            d.point((x, y), fill=(255, 255, 255, 255))
    return _clip(img)


def leaves(rng):
    img = Image.new("RGBA", (TW, TH), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
    cols = [(204, 108, 36), (226, 162, 56), (176, 70, 34), (150, 96, 46), (232, 190, 70)]
    for _ in range(rng.randint(7, 13)):
        x, y = rng.uniform(6, TW - 6), rng.uniform(3, TH - 3)
        if not inside(x, y, 4):
            continue
        c = rng.choice(cols)
        a = rng.uniform(0, math.pi)
        dx, dy = math.cos(a) * 2.5, math.sin(a) * 1.2
        d.polygon([(x - dx, y - dy), (x - dy * 0.8, y + dx * 0.5), (x + dx, y + dy), (x + dy * 0.8, y - dx * 0.5)], fill=c + (255,))
        d.point((x + dx * 0.6, y + dy * 0.6), fill=tuple(int(v * 0.7) for v in c) + (255,))
    return _clip(img)


def flowers(rng):
    img = Image.new("RGBA", (TW, TH), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
    cols = [(250, 250, 240), (250, 220, 80), (236, 140, 190), (170, 140, 230), (240, 110, 90)]
    for _ in range(rng.randint(4, 8)):
        x, y = rng.uniform(8, TW - 8), rng.uniform(4, TH - 4)
        if not inside(x, y, 6):
            continue
        d.line([(x, y + 1), (x, y + 3)], fill=(90, 140, 50, 255))
        c = rng.choice(cols)
        d.rectangle([x - 1, y - 1, x + 1, y], fill=c + (255,))
        d.point((x, y), fill=(255, 230, 120, 255))
    return _clip(img)


def dry(rng):
    img = Image.new("RGBA", (TW, TH), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
    for _ in range(rng.randint(3, 6)):
        x, y = rng.uniform(8, TW - 8), rng.uniform(4, TH - 4)
        if not inside(x, y, 6):
            continue
        for k in range(-2, 3):
            d.line([(x + k, y + 2), (x + k * 1.6, y - 3 - rng.randint(0, 2))], fill=rng.choice([(196, 170, 96), (176, 150, 80), (214, 190, 120)]) + (255,))
    # a sun-baked patch
    if rng.random() < 0.5:
        cx, cy = rng.uniform(18, TW - 18), rng.uniform(10, TH - 10)
        d.ellipse([cx - 9, cy - 4, cx + 9, cy + 4], fill=(196, 176, 120, 110))
    return _clip(img)


def _clip(img):
    px = img.load()
    for y in range(TH):
        for x in range(TW):
            if not inside(x + 0.5, y + 0.5, 0):
                px[x, y] = (0, 0, 0, 0)
    return img


if __name__ == "__main__":
    rng = random.Random(77)
    for name, fn in (("snow", snow), ("leaves", leaves), ("flowers", flowers), ("dry", dry)):
        for v in range(4):
            A.save(A.pixelate(fn(rng)), f"tiles/season/{name}_{v}.png")
    print("season details done")
