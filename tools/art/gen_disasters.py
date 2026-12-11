"""
Bronze Dawn: the pictures in the natural-disaster pop-up (flood, wildfire, locusts, blizzard).
Small pixel-art scenes, 64x44 pixels, saved at 3x into mods/core/sprites/icons/disaster_<id>.png.
Also a small 28x28 icon of each (2x) for the top bar: disaster_<id>_small.png.
Run from the project folder: python3 tools/art/gen_disasters.py
"""
import math, os, random
from PIL import Image, ImageDraw

W, H = 64, 44
OUT = (36, 22, 14)
HERE = os.path.dirname(os.path.abspath(__file__))
DEST = os.path.join(HERE, "..", "..", "mods", "core", "sprites", "icons")


def sky(d, top, bottom, h=H):
    for y in range(h):
        t = y / (h - 1)
        d.line([(0, y), (W, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))


def frame(img):
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W - 1, H - 1], outline=OUT)
    return img


def hut(d, x, y, wall=(222, 186, 134), roof=(150, 70, 40)):
    d.rectangle([x, y, x + 9, y + 6], fill=wall, outline=OUT)
    d.polygon([(x - 2, y), (x + 5, y - 6), (x + 12, y)], fill=roof, outline=OUT)
    d.rectangle([x + 4, y + 3, x + 5, y + 6], fill=(70, 46, 30))


def palm(d, x, y, col=(70, 130, 50), trunk=(120, 82, 50)):
    d.line([(x, y), (x + 1, y - 10)], fill=trunk, width=2)
    for a in (-2.6, -2.0, -1.2, -0.6, -0.1):
        d.line([(x + 1, y - 10), (x + 1 + int(6 * math.cos(a)), y - 10 + int(4 * math.sin(a)) + 2)], fill=col, width=2)


def flood():
    img = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(img)
    sky(d, (120, 150, 170), (176, 190, 196))
    # dark rain clouds
    for cx, cy, r in ((10, 4, 7), (22, 2, 8), (38, 5, 7), (54, 3, 8)):
        d.ellipse([cx - r, cy - r // 2, cx + r, cy + r // 2 + 2], fill=(92, 104, 116))
    for i in range(26):
        x = (i * 13) % W
        y = 9 + (i * 7) % 12
        d.line([(x, y), (x - 1, y + 3)], fill=(150, 176, 196))
    # far bank
    d.rectangle([0, 22, W, 25], fill=(120, 150, 70))
    palm(d, 8, 24); palm(d, 52, 24)
    # flood water over the fields, with a half-drowned hut and wheat tips
    for y in range(25, H):
        t = (y - 25) / (H - 25)
        d.line([(0, y), (W, y)], fill=(int(70 + 30 * t), int(120 + 10 * t), int(150 - 20 * t)))
    hut(d, 24, 26)
    d.rectangle([22, 31, 37, 33], fill=(80, 128, 150))      # water up the walls
    for x in range(4, 18, 3):
        d.line([(x, 34), (x, 31)], fill=(214, 186, 90))
    for x in range(44, 60, 3):
        d.line([(x, 37), (x, 34)], fill=(214, 186, 90))
    # ripples
    for (x, y) in ((6, 40), (18, 37), (40, 41), (54, 30), (30, 38)):
        d.line([(x, y), (x + 5, y)], fill=(170, 210, 226))
    return frame(img)


def wildfire():
    img = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(img)
    sky(d, (60, 30, 26), (214, 110, 50))
    # smoke
    for cx, cy, r, c in ((14, 8, 9, (70, 56, 52)), (30, 5, 10, (84, 66, 60)), (48, 9, 9, (74, 58, 54))):
        d.ellipse([cx - r, cy - r + 2, cx + r, cy + r - 2], fill=c)
    d.rectangle([0, 34, W, H], fill=(70, 52, 34))
    random.seed(4)
    for x in (6, 16, 27, 38, 49, 58):
        # burnt trunks with flames
        d.line([(x, 36), (x, 22)], fill=(40, 26, 20), width=2)
        d.line([(x, 27), (x - 3, 24)], fill=(40, 26, 20))
        d.line([(x, 25), (x + 3, 22)], fill=(40, 26, 20))
        for k, (c, h, w) in enumerate((((230, 70, 30), 16, 5), ((250, 150, 40), 12, 4), ((255, 230, 120), 7, 2))):
            top = 36 - h - random.randint(0, 3)
            d.polygon([(x - w, 37), (x, top), (x + w, 37)], fill=c)
    # embers
    for i in range(18):
        d.point((random.randint(1, W - 2), random.randint(2, 30)), fill=(255, 200, 90))
    d.rectangle([0, 38, W, H], fill=(54, 38, 26))
    return frame(img)


def locusts():
    img = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(img)
    sky(d, (196, 170, 120), (226, 204, 150))
    # the field
    d.rectangle([0, 30, W, H], fill=(196, 160, 70))
    for x in range(1, W, 3):
        h = 6 if x % 2 else 4
        d.line([(x, 30), (x, 30 - h)], fill=(220, 188, 80))
        d.point((x, 30 - h), fill=(240, 214, 110))
    # bare stalks where it has been
    for x in range(40, W, 3):
        d.line([(x, 30), (x, 26)], fill=(150, 120, 60))
    hut(d, 6, 22)
    # the swarm: a dark cloud of dots
    random.seed(7)
    for i in range(360):
        a = random.random() * math.tau
        r = random.random() ** 0.6
        x = int(38 + math.cos(a) * r * 24)
        y = int(14 + math.sin(a) * r * 11)
        c = (60, 48, 30) if random.random() < 0.7 else (110, 96, 52)
        if 0 < x < W - 1 and 0 < y < H - 1:
            d.point((x, y), fill=c)
    # one big locust up front
    d.ellipse([12, 8, 22, 12], fill=(120, 120, 40), outline=OUT)
    d.line([(20, 9), (26, 5)], fill=OUT)
    d.line([(14, 12), (12, 16)], fill=OUT)
    d.line([(18, 12), (20, 16)], fill=OUT)
    d.polygon([(13, 9), (20, 4), (22, 9)], fill=(190, 200, 160), outline=OUT)
    return frame(img)


def blizzard():
    img = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(img)
    sky(d, (150, 166, 186), (214, 224, 236))
    d.rectangle([0, 32, W, H], fill=(236, 242, 250))
    hut(d, 26, 26, wall=(206, 194, 176), roof=(120, 90, 80))
    d.polygon([(24, 26), (31, 20), (38, 26)], fill=(246, 250, 255))       # snow on the roof
    d.rectangle([22, 31, 40, 33], fill=(246, 250, 255))                   # drifts
    # a cold villager leaning into the wind
    d.rectangle([48, 26, 50, 33], fill=(150, 60, 50), outline=OUT)
    d.ellipse([47, 22, 51, 26], fill=(206, 146, 96), outline=OUT)
    # driving snow and wind streaks
    random.seed(3)
    for i in range(70):
        x = random.randint(0, W)
        y = random.randint(0, H)
        d.line([(x, y), (x + 2, y + 1)], fill=(255, 255, 255))
    for i in range(7):
        y = 4 + i * 5
        x = random.randint(0, 40)
        d.line([(x, y), (x + 14, y + 3)], fill=(226, 234, 244))
    return frame(img)


def small(big):
    s = big.resize((28, 20), Image.NEAREST)
    out = Image.new("RGBA", (28, 28), (0, 0, 0, 0))
    out.paste(s, (0, 4))
    return out.resize((56, 56), Image.NEAREST)


if __name__ == "__main__":
    os.makedirs(DEST, exist_ok=True)
    for name, fn in (("flood", flood), ("wildfire", wildfire), ("locusts", locusts), ("blizzard", blizzard)):
        img = fn()
        img.resize((W * 3, H * 3), Image.NEAREST).save(os.path.join(DEST, "disaster_%s.png" % name))
        small(img).save(os.path.join(DEST, "disaster_%s_small.png" % name))
    print("disaster pictures written")
