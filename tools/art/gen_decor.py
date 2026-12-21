"""Scenery for the natural ground: rocks, boulders, bushes, grass tufts, flowers, desert scrub, reeds and
lily pads, in one sheet (mods/core/sprites/tiles/decor.png) plus where each one is
(mods/core/sprites/tiles/decor.json). Things that sway in the wind (tufts, reeds) have 2 frames.
Purely for looks: units walk through them and nothing can be gathered from them.
Run: python3 tools/art/gen_decor.py
"""
import json, math, os, random
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "mods", "core", "sprites", "tiles")
INK = (52, 40, 30)

rng = random.Random(7)


def canvas(w, h):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def put(img, x, y, c):
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), c + (255,) if len(c) == 3 else c)


def blob(img, cx, cy, rx, ry, cols, light=(-0.6, -0.8), outline=INK, seed=0):
    """A shaded lump (rock, bush): lit from the upper left, dark outline, a little ragged."""
    r = random.Random(seed)
    for y in range(int(cy - ry - 1), int(cy + ry + 2)):
        for x in range(int(cx - rx - 1), int(cx + rx + 2)):
            dx, dy = (x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry
            d = dx * dx + dy * dy
            wob = 1.0 + 0.12 * math.sin(math.atan2(dy, dx) * 5 + seed)
            if d <= wob:
                lit = dx * light[0] + dy * light[1]
                k = 0 if lit > 0.45 else 1 if lit > -0.1 else 2 if lit > -0.55 else 3
                if r.random() < 0.08:
                    k = min(3, k + 1)
                put(img, x, y, cols[k])
    # outline
    src = img.copy()
    for y in range(img.height):
        for x in range(img.width):
            if src.getpixel((x, y))[3] == 0:
                for ox, oy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    xx, yy = x + ox, y + oy
                    if 0 <= xx < img.width and 0 <= yy < img.height and src.getpixel((xx, yy))[3] > 0:
                        img.putpixel((x, y), outline + (255,))
                        break


# (no grey stone: grey means copper ore you can mine)
ROCK = [(206, 176, 136), (180, 148, 110), (148, 116, 86), (112, 86, 64)]        # red-brown earth stone
SANDSTONE = [(222, 196, 150), (196, 166, 120), (160, 130, 94), (124, 98, 72)]
BUSH = [(104, 150, 66), (78, 124, 52), (58, 98, 42), (42, 74, 32)]      # darker than the berry bushes you gather from
BUSH_DRY = [(170, 172, 90), (138, 140, 70), (108, 110, 54), (82, 84, 42)]


def shadow(img, cx, cy, rx, ry):
    """A soft shadow on the ground, down and to the right of a lump."""
    for y in range(img.height):
        for x in range(img.width):
            dx, dy = (x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry
            if dx * dx + dy * dy <= 1.0 and img.getpixel((x, y))[3] == 0:
                img.putpixel((x, y), (40, 30, 20, 70))


def rock(n):
    img = canvas(22, 16)
    shadow(img, 12, 13, 9, 3)
    cols = ROCK if n % 2 == 0 else SANDSTONE
    sub = canvas(22, 16)           # (on its own, or the outline would go round the shadow too)
    blob(sub, 10, 10, 7 + n % 2, 4.5, cols, seed=n)
    img.alpha_composite(sub)
    if n >= 1:
        sub = canvas(22, 16)
        blob(sub, 16, 12, 3.5, 2.5, cols, seed=n + 9)
        img.alpha_composite(sub)
    return img


def boulders(n):
    img = canvas(40, 30)
    shadow(img, 23, 26, 17, 4)
    cols = ROCK if n == 0 else SANDSTONE
    for i, (cx, cy, rx, ry) in enumerate([(13, 18, 9, 9), (26, 20, 8, 7), (20, 24, 6, 4), (31, 25, 4, 3)][: 3 + n]):
        sub = canvas(40, 30)
        blob(sub, cx, cy, rx, ry, cols, seed=n * 5 + i)
        img.alpha_composite(sub)
    return img


def bush(n, dry=False):
    img = canvas(24, 20)
    shadow(img, 13, 17, 9, 3)
    cols = BUSH_DRY if dry else BUSH
    parts = [(12, 13, 7, 5), (8, 11, 4, 4), (16, 11, 4, 4)] if n == 0 else [(12, 13, 7, 5), (12, 10, 5, 4)]
    for i, (cx, cy, rx, ry) in enumerate(parts):
        sub = canvas(24, 20)
        blob(sub, cx, cy, rx, ry, cols, seed=n * 3 + i + (20 if dry else 0))
        img.alpha_composite(sub)
    return img        # (no berries: only the gatherable Fruit Bushes have those)


def tuft(n, frame, dry=False):
    img = canvas(14, 12)
    r = random.Random(n)
    base = (96, 146, 56) if not dry else (176, 160, 92)
    light = (150, 196, 84) if not dry else (214, 196, 120)
    dark = (60, 100, 38) if not dry else (130, 112, 64)
    for b in range(5 + n % 3):
        x0 = 3 + b * 2 + r.randint(-1, 1)
        h = r.randint(5, 9)
        lean = (r.choice([-1, 0, 1]) + (1 if frame else 0))
        for k in range(h):
            x = x0 + int(round(lean * k / h * 1.5))
            put(img, x, 11 - k, light if k > h - 3 else base if k > 1 else dark)
    return img


def flowers(n):
    img = canvas(14, 10)
    petal = [(240, 236, 220), (242, 206, 72), (206, 70, 80), (176, 120, 210)][n % 4]
    r = random.Random(n + 40)
    for i in range(4):
        x, y = r.randint(2, 11), r.randint(3, 8)
        put(img, x, y + 1, (80, 120, 50))
        put(img, x, y, petal)
        put(img, x + 1, y, petal)
        put(img, x, y - 1, petal)
    return img


def scrub(n):
    """Dry desert scrub: twiggy, brown-grey."""
    img = canvas(18, 14)
    r = random.Random(n + 60)
    col = (140, 112, 76)
    for b in range(6):
        x, y = 9, 13
        ang = -math.pi / 2 + r.uniform(-1.1, 1.1)
        for k in range(r.randint(5, 9)):
            x += math.cos(ang); y += math.sin(ang)
            ang += r.uniform(-0.3, 0.3)
            put(img, int(round(x)), int(round(y)), col if k < 4 else (176, 150, 104))
    return img


def reeds(n, frame):
    img = canvas(16, 22)
    r = random.Random(n + 80)
    for b in range(5 + n):
        x0 = 3 + b * 2 + r.randint(-1, 1)
        h = r.randint(10, 17)
        lean = 0.8 if frame else 0.0
        for k in range(h):
            x = x0 + int(round(lean * k / h * 2))
            put(img, x, 21 - k, (78, 120, 54) if k < h - 3 else (110, 150, 70))
        if r.random() < 0.6:     # a brown head (bulrush / papyrus)
            x = x0 + int(round(lean * 2))
            put(img, x, 21 - h, (120, 84, 50)); put(img, x, 20 - h, (120, 84, 50)); put(img, x, 22 - h, (150, 110, 70))
    return img


def lily(n):
    img = canvas(14, 8)
    for (cx, cy, rr) in [(5, 4, 3.2), (10, 5, 2.4)][: 1 + n % 2]:
        for y in range(8):
            for x in range(14):
                dx, dy = (x + 0.5 - cx) / rr, (y + 0.5 - cy) / (rr * 0.55)
                if dx * dx + dy * dy <= 1.0 and not (dx > 0.1 and abs(dy) < 0.25):
                    put(img, x, y, (96, 150, 70) if dy < 0 else (70, 120, 56))
    if n == 2:
        put(img, 5, 2, (246, 220, 230)); put(img, 6, 2, (236, 160, 190)); put(img, 5, 1, (246, 220, 230))
    return img


def x2(img):
    return img.resize((img.width * 2, img.height * 2), Image.NEAREST)


if __name__ == "__main__":
    items = {}
    for i in range(3):
        items[f"rock_{i}"] = [rock(i)]
    for i in range(2):
        items[f"boulders_{i}"] = [boulders(i)]
    for i in range(2):
        items[f"bush_{i}"] = [bush(i)]
        items[f"bush_dry_{i}"] = [bush(i, True)]
    for i in range(3):
        items[f"tuft_{i}"] = [tuft(i, 0), tuft(i, 1)]
        items[f"tuft_dry_{i}"] = [tuft(i + 5, 0, True), tuft(i + 5, 1, True)]
    for i in range(4):
        items[f"flowers_{i}"] = [flowers(i)]
    for i in range(2):
        items[f"scrub_{i}"] = [scrub(i)]
    for i in range(3):
        items[f"reeds_{i}"] = [reeds(i, 0), reeds(i, 1)]
        items[f"lily_{i}"] = [lily(i)]
    # pack into one sheet (rows of up to 1024 px), every frame doubled to the 2-pixel art grid
    x = y = row_h = 0
    rects = {}
    placed = []
    for name, frames in items.items():
        rects[name] = []
        for f in frames:
            f2 = x2(f)
            if x + f2.width > 1024:
                x = 0; y += row_h + 2; row_h = 0
            placed.append((f2, x, y))
            rects[name].append([x, y, f2.width, f2.height])
            x += f2.width + 2
            row_h = max(row_h, f2.height)
    sheet = Image.new("RGBA", (1024, y + row_h + 2), (0, 0, 0, 0))
    for f2, px, py in placed:
        sheet.alpha_composite(f2, (px, py))
    sheet.save(os.path.join(OUT, "decor.png"))
    json.dump(rects, open(os.path.join(OUT, "decor.json"), "w"), indent=1)
    prev = Image.new("RGBA", sheet.size, (120, 160, 70, 255)); prev.alpha_composite(sheet)
    prev.resize((sheet.width, sheet.height)).save("/tmp/decor_preview.png")
    print("decor:", len(items), "kinds,", sheet.size)
