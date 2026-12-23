"""The title on the main menu and the loading screen: mods/core/sprites/ui/menu_logo.png, BRONZE DAWN in carved
bronze capitals under our rising sun (docs/UI_STYLE.md). 1 art pixel = 2 screen pixels at 100%.
Run: python3 tools/art/gen_menu_ui.py
"""
import math
import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "mods", "core", "sprites", "ui", "menu_logo.png")
FONT = os.path.join(HERE, "..", "..", "fonts", "Cinzel.ttf")
PX = 2

INK = (38, 22, 14)
BRONZE = [(255, 236, 170), (246, 206, 116), (222, 166, 74), (184, 122, 50), (138, 84, 38)]   # light to dark
SUN = [(255, 244, 196), (255, 218, 122), (244, 178, 74), (214, 124, 52), (160, 74, 40)]


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def put(img, x, y, c, al=255):
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), tuple(c) + (al,))


def outline(img, c=INK, corners=False):
    """A dark line round everything drawn so far."""
    solid = {(x, y) for y in range(img.height) for x in range(img.width) if img.getpixel((x, y))[3] > 200}
    near = [(1, 0), (-1, 0), (0, 1), (0, -1)] + ([(1, 1), (-1, 1), (1, -1), (-1, -1)] if corners else [])
    for (x, y) in solid:
        for dx, dy in near:
            if (x + dx, y + dy) not in solid:
                put(img, x + dx, y + dy, c)


# ---------------------------------------------------------------- the rising sun
def sun(img, cx, base, r, reach):
    """Half a sun on a horizon line at y = base: a disc in three bands and long and short rays."""
    n = 13
    for k in range(n):
        ang = math.pi * (k + 0.5) / n
        far = reach if k % 2 == 0 else reach * 0.8
        for i in range(int((far - r - 2) * 4)):
            d = r + 3 + i / 4.0
            t = (d - r) / (far - r)
            half = (1.0 - t) * r * 0.105 + 0.35            # (a ray narrows to a point)
            for j in range(-8, 9):
                off = half * j / 8.0
                x = cx + math.cos(ang) * d - math.sin(ang) * off
                y = base - math.sin(ang) * d - math.cos(ang) * off
                if y < base - 0.5:
                    put(img, int(math.floor(x)), int(math.floor(y)), SUN[1] if off * math.cos(ang) > 0 and t < 0.7 else SUN[2 if t < 0.55 else 3])
    for y in range(int(base - r), base):
        for x in range(int(cx - r), int(cx + r) + 1):
            d = math.hypot(x + 0.5 - cx, y + 0.5 - base)
            if d <= r:
                band = 0 if d < r * 0.42 else (1 if d < r * 0.74 else (2 if d < r - 1.2 else 3))
                put(img, x, y, SUN[band])


# ---------------------------------------------------------------- the title
def carved(text, cap):
    """A word in capitals `cap` art pixels high: bronze from light to dark, a lit upper and a dark lower edge."""
    big = 8
    f = ImageFont.truetype(FONT, 100)
    f.set_variation_by_axes([900])
    box = f.getbbox("E")
    f = ImageFont.truetype(FONT, int(round(100 * cap * big / (box[3] - box[1]))))
    f.set_variation_by_axes([900])
    letters = []
    for ch in text:
        b = f.getbbox(ch)
        m = Image.new("L", (b[2] - b[0], cap * big + 8 * big), 0)
        eb = f.getbbox("E")
        ImageDraw.Draw(m).text((-b[0], 4 * big - eb[1]), ch, font=f, fill=255)
        m = m.resize((max(1, round(m.width / big)), cap + 8), Image.BOX)
        letters.append(m)
    gap = 2
    w = sum(m.width + gap for m in letters) - gap
    mask = Image.new("1", (w, cap + 8), 0)
    x = 0
    for m in letters:
        mask.paste(m.point(lambda v: 255 if v > 112 else 0).convert("1"), (x, 0))
        x += m.width + gap
    img = Image.new("RGBA", (w + 6, cap + 14), (0, 0, 0, 0))
    on = lambda i, j: 0 <= i < mask.width and 0 <= j < mask.height and mask.getpixel((i, j))
    for j in range(mask.height):
        for i in range(mask.width):
            if not on(i, j):
                continue
            t = max(0.0, min(1.0, (j - 4) / float(cap - 1)))
            c = mix(BRONZE[1], BRONZE[3], t) if t > 0.12 else BRONZE[1]
            if not on(i, j - 1) or not on(i - 1, j):
                c = mix(BRONZE[0], BRONZE[1], t)
            elif not on(i, j + 1) or not on(i + 1, j):
                c = mix(BRONZE[3], BRONZE[4], t)
            put(img, i + 3, j + 3, c)
    return img


def logo():
    cap, line = 19, 35                 # (letters 19 high; the horizon they stand under)
    top, low = carved("BRONZE", cap), carved("DAWN", cap)
    w = max(top.width, low.width) + 4
    img = Image.new("RGBA", (w, 96), (0, 0, 0, 0))
    cx = w // 2
    sun(img, cx, line, 13, 34)
    for x in range(2, w - 2):
        put(img, x, line, BRONZE[1])
        put(img, x, line + 1, BRONZE[3])
    img.alpha_composite(top, (cx - top.width // 2, line))
    y2 = line + cap + 6
    img.alpha_composite(low, (cx - low.width // 2, y2))
    # a rule with a small wedge mark to each side of DAWN
    edge = low.width // 2 + 3
    mid = y2 + 7 + cap // 2
    for s in (-1, 1):
        for k in range(edge, w // 2 - 2):
            put(img, cx + s * k, mid, BRONZE[2])
            put(img, cx + s * k, mid + 1, BRONZE[4])
        x0 = cx + s * (edge + 1)
        for k in range(4):
            for j in range(-(3 - k), 4 - k):
                put(img, x0 + s * k, mid + j, BRONZE[1] if j < 0 else BRONZE[3])
    outline(img, INK, True)
    # a soft shadow below, so it stands off the village
    out = Image.new("RGBA", (img.width, img.height + 2), (0, 0, 0, 0))
    for y in range(img.height):
        for x in range(img.width):
            if img.getpixel((x, y))[3] > 200:
                put(out, x, y + 2, (12, 7, 4), 150)
    out.alpha_composite(img)
    return out.crop(out.getbbox())


if __name__ == "__main__":
    img = logo()
    img.resize((img.width * PX, img.height * PX), Image.NEAREST).save(OUT)
    print("menu_logo.png", img.width * PX, img.height * PX)
