"""Scenery for the natural ground: rocks, boulders, bushes, grass tufts, flowers, desert scrub, reeds and
lily pads, in one sheet (mods/core/sprites/tiles/decor.png) plus where each one is
(mods/core/sprites/tiles/decor.json). Things that sway in the wind (tufts, reeds) have 2 frames.
Purely for looks: units walk through them and nothing can be gathered from them.
Run: python3 tools/art/gen_decor.py
Each map type has scenery of its own (which goes where: _build_decor in scripts/game/game_fx.gd): the river's
papyrus, lotus and driftwood; the desert's camel-thorn, bones, sherds and little dunes; the plains' tall grass,
poppies, flax and ant hills; the lakes' cattails, ferns, mushrooms and mossy stones; the mountains' heather,
alpine flowers, scree, stumps and snow patches. <name>_dry_<n>: how <name>_<n> looks in autumn and winter.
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


def line(img, x0, y0, x1, y1, c):
    n = int(max(abs(x1 - x0), abs(y1 - y0), 1))
    for k in range(n + 1):
        put(img, int(round(x0 + (x1 - x0) * k / n)), int(round(y0 + (y1 - y0) * k / n)), c)


def flat(img, pts):
    """Pixels from a small picture in letters: [(x, y, colour), ...]"""
    for x, y, c in pts:
        put(img, x, y, c)


def under(img, cx, cy, rx, ry):
    """img on a soft shadow."""
    out = canvas(img.width, img.height)
    shadow(out, cx, cy, rx, ry)
    out.alpha_composite(img)
    return out


# ---- the river valley

def papyrus(n, frame, dry=False):
    """A clump of tall stalks with feathery umbels."""
    img = canvas(26, 30)
    r = random.Random(n + 200)
    stalk = [(92, 134, 58), (66, 104, 46)] if not dry else [(170, 148, 88), (136, 114, 66)]
    um = [(168, 190, 88), (126, 162, 68), (92, 126, 54)] if not dry else [(212, 188, 124), (182, 154, 94), (146, 120, 72)]
    k = 5 + n
    stems = sorted(((4 + 18 * (i + 0.5) / k + r.uniform(-1, 1), r.randint(14, 23)) for i in range(k)), key=lambda q: -q[1])
    for i, (x0, h) in enumerate(stems):
        lean = (x0 - 13) * 0.22 + (1.5 if frame else 0)
        xt, yt = x0 + lean, 28 - h
        line(img, x0, 29 - (i % 2), xt, yt, stalk[i % 2])
        for a in range(-3, 4):          # the umbel: a fan of threads
            an = -math.pi / 2 + a * 0.42
            ll = 3.6 - abs(a) * 0.25
            line(img, xt, yt, xt + math.cos(an) * ll, yt + math.sin(an) * ll * 0.85, um[0 if a < -1 else 1 if a < 2 else 2])
    for i in range(7):                   # leaves at the foot
        x = 4 + i * 3 + r.randint(-1, 1)
        line(img, x, 29, x + r.choice([-2, 2]), 29 - r.randint(3, 6), stalk[1])
    return img


def lotus(n, dry=False):
    """Pads with an open blue or white lotus standing over them."""
    img = canvas(22, 13)
    pads = [(6, 9, 4.6), (15, 8, 4.0), (11, 11, 3.0)][: 2 + n % 2]
    for (cx, cy, rr) in pads:
        for y in range(13):
            for x in range(22):
                dx, dy = (x + 0.5 - cx) / rr, (y + 0.5 - cy) / (rr * 0.5)
                if dx * dx + dy * dy <= 1.0 and not (dx > 0.1 and abs(dy) < 0.22):
                    up = dy < 0
                    put(img, x, y, ((102, 154, 76) if up else (70, 118, 58)) if not dry else ((150, 140, 78) if up else (116, 106, 60)))
    if not dry:
        for (cx, cy) in [(7, 5), (15, 4)][: 1 + n % 2]:
            c = [(150, 170, 236), (110, 126, 210), (224, 230, 250)] if n < 2 else [(250, 240, 240), (226, 200, 212), (255, 250, 246)]
            flat(img, [(cx - 3, cy, c[1]), (cx + 3, cy, c[1]), (cx - 2, cy + 1, c[1]), (cx + 2, cy + 1, c[1]), (cx - 2, cy - 1, c[0]), (cx + 2, cy - 1, c[0]),
                       (cx - 1, cy, c[0]), (cx + 1, cy, c[0]), (cx, cy - 2, c[2]), (cx, cy - 1, c[2]), (cx - 1, cy + 1, c[0]), (cx + 1, cy + 1, c[0]),
                       (cx, cy, (246, 212, 96)), (cx, cy + 1, c[1]), (cx, cy + 2, (70, 118, 58))])
    return img


def drift(n):
    """A bleached branch the flood left."""
    img = canvas(28, 13)
    c = [(190, 168, 136), (152, 130, 102), (114, 94, 72)]
    fl = (lambda x: x) if n == 0 else (lambda x: 27 - x)
    for (x0, y0, x1, y1) in [(3, 9, 12, 7), (12, 7, 24, 9)]:
        line(img, fl(x0), y0 - 1, fl(x1), y1 - 1, c[0]); line(img, fl(x0), y0, fl(x1), y1, c[1])
    line(img, fl(11), 6, fl(15), 2, c[1]); line(img, fl(15), 2, fl(18), 2, c[0]); line(img, fl(19), 7, fl(23), 5, c[0])
    line(img, fl(6), 8, fl(4), 5, c[1])
    line(img, fl(5), 10, fl(22), 10, c[2])
    return under(img, 14, 10, 12, 2)


# ---- the desert

def thorn(n, dry=False):
    """Camel-thorn: a low open cushion of grey-green twigs with a few pink flowers."""
    img = canvas(24, 17)
    r = random.Random(n + 230)
    c = [(158, 162, 104), (124, 132, 80), (92, 98, 60)] if not dry else [(184, 158, 110), (152, 124, 82), (116, 92, 62)]
    for b in range(17):
        an = -math.pi * (0.06 + 0.88 * (b + 0.5) / 17) + r.uniform(-0.1, 0.1)
        ll = r.uniform(6.5, 10.0)
        x1, y1 = 12 + math.cos(an) * ll, 15 + math.sin(an) * ll * 0.95
        line(img, 12 + math.cos(an) * 1.5, 15, x1, y1, c[2] if b % 3 == 0 else c[1])
        xm, ym = 12 + math.cos(an) * ll * 0.6, 15 + math.sin(an) * ll * 0.6
        line(img, xm, ym, xm + r.choice([-2, 2]), ym - 1, c[0])
        put(img, int(round(x1)), int(round(y1)), c[0])
        if not dry and b % 5 == 2:
            put(img, int(round(x1)), int(round(y1)), (206, 112, 128))
    return under(img, 13, 15, 9, 2)


def bones(n):
    """Old bleached bones: ribs in the sand, or a horned skull."""
    img = canvas(24, 14)
    w, m, k = (244, 236, 212), (214, 200, 168), (150, 128, 98)
    if n == 0:
        line(img, 3, 11, 20, 9, m); line(img, 3, 12, 20, 10, k)
        for i in range(5):
            x, h = 5 + i * 3, [4, 6, 7, 6, 4][i]
            line(img, x, 10 - i // 3, x + 1, 10 - h, w); line(img, x + 1, 10 - h, x + 3, 9 - h, w); put(img, x + 4, 10 - h, m)
    else:
        for y, a, b in [(5, 9, 14), (6, 9, 14), (7, 9, 14), (8, 10, 13), (9, 10, 13), (10, 10, 13), (11, 11, 12)]:
            line(img, a, y, b, y, w); put(img, b, y, m)
        flat(img, [(10, 7, k), (13, 7, k), (11, 11, k), (12, 10, m)])
        line(img, 8, 5, 5, 4, m); line(img, 5, 4, 4, 1, w); line(img, 15, 5, 18, 4, m); line(img, 18, 4, 19, 1, w)
        line(img, 17, 11, 21, 12, w); put(img, 21, 11, m); put(img, 17, 12, m)
    return under(img, 12, 12, 9, 2)


def sherds(n):
    """Bits of a broken jar, half in the sand."""
    img = canvas(18, 11)
    c = [(206, 132, 88), (172, 100, 66), (120, 68, 46)]
    if n == 0:                            # the shoulder of a jar with its neck
        for y, a, b in [(3, 6, 9), (4, 6, 9), (5, 4, 11), (6, 3, 12), (7, 3, 12), (8, 4, 11)]:
            line(img, a, y, b, y, c[1]); line(img, a, y, a + 2, y, c[0]); put(img, b, y, c[2])
        line(img, 4, 6, 11, 6, (92, 58, 44)); flat(img, [(7, 3, c[2]), (8, 3, c[2]), (8, 8, c[2]), (9, 7, c[2])])
        flat(img, [(14, 8, c[0]), (15, 8, c[1]), (15, 9, c[2]), (1, 9, c[1]), (2, 9, c[2])])
    else:
        for (x, y) in [(3, 6), (8, 4), (12, 7), (6, 9)]:
            flat(img, [(x, y, c[0]), (x + 1, y, c[0]), (x + 2, y, c[1]), (x + 1, y + 1, c[1]), (x + 2, y + 1, c[2]), (x, y - 1, c[0])])
        put(img, 9, 4, (92, 58, 44)); put(img, 13, 7, (92, 58, 44))
    return under(img, 9, 9, 7, 1.6)


def dune(n, dry=False):
    """A small ridge of blown sand: a lit back, a crest, a shaded slip face."""
    w, h, up, skew = [(44, 13, 5.6, 1.2), (28, 9, 3.2, -1.0), (58, 14, 6.2, -2.0), (36, 10, 3.6, 1.8)][n]
    base = h - 5.0
    img = canvas(w, h)
    lit, top, shade, deep = (232, 189, 134), (238, 200, 147), (210, 164, 113), (200, 152, 104)
    if dry:                      # (paler: under the snow's tint the shaded side would stand out dark)
        lit, top, shade, deep = (238, 212, 178), (242, 220, 190), (228, 200, 164), (222, 192, 156)
    for x in range(1, w - 1):
        u = (x + 0.5) / w
        rise = math.sin(u ** (0.7 + 0.2 * n) * math.pi) ** 0.8       # (the highest point: left, middle or right of it)
        crest = base - rise * up + skew * math.sin(u * 5.2 + n)
        foot = base + rise * 3.8 + 0.8 * math.sin(u * 7 + n * 2)
        for y in range(h):
            if crest <= y < crest + 1:
                put(img, x, y, top)
            elif crest < y < foot:
                k = (y - crest) / max(foot - crest, 1)
                if k < 0.55:
                    put(img, x, y, shade if (k < 0.35 or (x + y) % 2) else deep)
                elif (x + y) % 2 == 0 or k < 0.75:
                    put(img, x, y, shade)
            elif crest - 2.5 * rise < y <= crest and ((x + y) % 2 == 0 or y > crest - 1.5):
                put(img, x, y, lit)
    return img


# ---- the plains

def stand(n, frame, dry=False):
    """A stand of tall steppe grass with nodding seed heads: a tile's worth, so neighbours grow together."""
    img = canvas(34, 21)
    r = random.Random(n + 260)
    c = [(204, 188, 100), (170, 164, 80), (134, 138, 64), (108, 116, 54)] if not dry else [(230, 206, 138), (204, 174, 104), (168, 138, 80), (134, 108, 64)]
    head = (224, 204, 130) if not dry else (240, 220, 166)
    bl = []
    for i in range(46):
        a = r.uniform(0, 2 * math.pi); q = math.sqrt(r.random())
        bl.append((16.5 + math.cos(a) * q * 13, 16.5 + math.sin(a) * q * 3.6))
    for x0, y0 in sorted(bl, key=lambda p: p[1]):
        h = r.randint(7, 12)
        lean = r.uniform(-1.4, 1.4) + 0.7 + (1.8 if frame else 0)
        sh = r.randint(0, 1)
        for k in range(h):
            u = k / h
            put(img, int(round(x0 + lean * u * u)), int(round(y0 - k)), c[3] if u < 0.2 else c[2] if u < 0.45 else c[1] if u < 0.8 or sh else c[0])
        if r.random() < 0.5:
            x = int(round(x0 + lean)); y = int(round(y0 - h))
            put(img, x, y, head); put(img, x + 1, y + (1 if frame else 0), head)
    return img


def meadow(n, petal, dark, spread=9, leaf=(92, 130, 54)):
    """Many small flowers of one kind over a tile, with a little green under them."""
    img = canvas(30, 15)
    r = random.Random(n + 290)
    pts = []
    for i in range(400):
        a = r.uniform(0, 2 * math.pi); q = math.sqrt(r.random())
        x, y = int(15 + math.cos(a) * q * 13), int(8 + math.sin(a) * q * 5)
        if all(abs(x - u) > 2 or abs(y - v) > 1 for u, v in pts):
            pts.append((x, y))
        if len(pts) >= spread:
            break
    for x, y in sorted(pts, key=lambda p: p[1]):
        put(img, x, y + 1, leaf); put(img, x, y + 2, leaf); put(img, x - 1, y + 2, leaf)
        put(img, x, y, petal); put(img, x + 1, y, dark); put(img, x, y - 1, petal)
        if r.random() < 0.5:
            put(img, x + 1, y - 1, petal)
    return img


def anthill(n):
    img = canvas(18, 12)
    c = [(196, 156, 108), (166, 126, 84), (130, 96, 64)]
    for y in range(3, 11):
        hw = (y - 2) * 0.85 + 0.4
        for x in range(18):
            dx = x + 0.5 - 9 + n
            if abs(dx) <= hw:
                put(img, x, y, c[0] if dx < -hw * 0.3 else c[1] if dx < hw * 0.35 else c[2])
    put(img, 9 - n, 3, (70, 48, 34)); put(img, 8 - n, 3, (70, 48, 34))
    r = random.Random(n + 310)
    for i in range(8):
        put(img, r.randint(1, 16), r.randint(9, 11), (60, 42, 32) if i % 2 else c[1])
    return under(img, 11, 10, 7, 1.8)


# ---- the lakes

def cattail(n, frame, dry=False):
    """Bulrushes: broad blades and fat brown heads."""
    img = canvas(22, 28)
    r = random.Random(n + 330)
    c = [(116, 160, 84), (78, 126, 66), (54, 94, 52)] if not dry else [(206, 180, 112), (170, 142, 84), (130, 106, 64)]
    for i in range(9):
        x0 = 4 + i * 1.7 + r.uniform(-0.6, 0.6)
        h = r.randint(11, 19)
        lean = (x0 - 11) * 0.4 + (1.4 if frame else 0)
        for k in range(h):
            u = k / h
            x = int(round(x0 + lean * u * u)); y = 27 - (i % 2) - k
            put(img, x, y, c[2] if u < 0.25 else c[1] if i % 2 else c[0])
            if u < 0.5:
                put(img, x + 1, y, c[2])
    for i in range(3 + n % 2):
        x0 = 6 + i * 3.4 + r.uniform(-0.5, 0.5)
        h = 18 + r.randint(0, 6)
        lean = 1.4 if frame else 0
        line(img, x0, 27, x0 + lean, 27 - h, c[1])
        x = int(round(x0 + lean)); y = 27 - h
        for k in range(5):
            put(img, x, y + 1 + k, (142, 92, 52)); put(img, x + 1, y + 1 + k, (100, 62, 38))
        put(img, x, y - 1, c[0]); put(img, x, y, c[0])
    return img


def fern(n, dry=False):
    """A rosette of arching fronds."""
    img = canvas(22, 15)
    c = [(112, 160, 76), (74, 124, 60), (48, 88, 46)] if not dry else [(196, 146, 82), (158, 110, 62), (116, 80, 48)]
    for i, an in enumerate([-0.15, -0.5, -0.95, -1.45, -1.95, -2.45, -2.95][n % 2:]):
        for k in range(10):
            u = k / 10
            x = 11 + math.cos(an) * u * 10
            y = 12 + math.sin(an) * u * 10 + u * u * 4.5
            put(img, int(round(x)), int(round(y)), c[1])
            if k > 1 and k % 2 == 0:
                put(img, int(round(x)), int(round(y)) - 1, c[0]); put(img, int(round(x)), int(round(y)) + 1, c[2])
    return under(img, 12, 13, 8, 1.8)


def shroom(n):
    """A little ring of brown and cream mushrooms."""
    img = canvas(16, 11)
    cap = [(206, 152, 100), (164, 108, 68)] if n == 0 else [(238, 224, 190), (206, 182, 142)]
    for (x, y, b) in [(4, 4, 1), (9, 3, 0), (12, 6, 1), (6, 8, 0)][: 4 - n]:
        w = 2 if b else 1
        line(img, x - w, y, x + w, y, cap[0]); line(img, x - w + 1, y - 1, x + w - 1, y - 1, cap[0]); put(img, x + w, y, cap[1])
        put(img, x, y + 1, (232, 220, 194)); put(img, x, y + 2, (196, 178, 146))
    return img


def moss(n):
    """A low stone under a cap of moss."""
    img = canvas(20, 13)
    sub = canvas(20, 13)
    rx = 6.5 - n
    blob(sub, 9, 8, rx, 3.6, [(172, 156, 128), (146, 130, 106), (116, 102, 82), (88, 76, 62)], seed=n + 40)
    r = random.Random(n + 350)
    for y in range(13):
        for x in range(20):
            p = sub.getpixel((x, y))
            if p[3] == 255 and p[:3] != INK and y < 7.5 + r.uniform(-1.2, 1.2) + (x - 9) * -0.12:
                put(sub, x, y, (118, 152, 70) if y < 6 else (84, 122, 54))
    img.alpha_composite(sub)
    return under(img, 11, 11, 7, 1.8)


# ---- the mountains

def heather(n, dry=False):
    """A low cushion of heather."""
    img = canvas(26, 13)
    r = random.Random(n + 370)
    g = [(108, 126, 76), (78, 96, 58)] if not dry else [(150, 122, 86), (112, 88, 64)]
    f = [(190, 128, 178), (156, 94, 150), (212, 160, 200)] if not dry else [(174, 136, 104), (138, 104, 82), (194, 160, 124)]
    for i in range(44):
        a = r.uniform(0, 2 * math.pi); q = math.sqrt(r.random())
        x, y = int(13 + math.cos(a) * q * 11), int(8.5 + math.sin(a) * q * 3.4)
        put(img, x, y + 1, g[1]); put(img, x, y, g[0])
        if r.random() < 0.75:
            put(img, x, y - 1, r.choice(f)); put(img, x, y - 2, r.choice(f)) if r.random() < 0.5 else None
    return img


def scree(n):
    """A spill of flat broken stone, warm brown (grey would be copper ore)."""
    img = canvas(30, 14)
    r = random.Random(n + 390)
    c = [(184, 166, 142), (150, 132, 110), (116, 98, 82)]
    pts = []
    for i in range(60):
        a = r.uniform(0, 2 * math.pi); q = math.sqrt(r.random())
        x, y = int(14 + math.cos(a) * q * 12), int(7 + math.sin(a) * q * 4.6)
        if all(abs(x - u) > 3 or abs(y - v) > 1 for u, v in pts):
            pts.append((x, y))
    for x, y in sorted(pts[:11 + n], key=lambda p: p[1]):
        w = r.choice([0, 1, 1, 2])
        line(img, x + r.randint(0, 1), y, x + w, y, c[0]); line(img, x, y + 1, x + w, y + 1, c[1]); line(img, x + 1, y + 2, x + w, y + 2, c[2])
    return img


def stump(n):
    """An old weathered stump, low and grey-brown with a pale top."""
    img = canvas(16, 12)
    c = [(156, 126, 92), (122, 96, 70), (92, 70, 52)]
    for y in range(5, 10):
        for x in range(4, 12):
            put(img, x, y, c[0] if x < 6 else c[1] if x < 9 else c[2])
    flat(img, [(3, 9, c[1]), (2, 10, c[1]), (12, 9, c[2]), (13, 10, c[2]), (7, 10, c[1]), (8, 10, c[2])])
    for y, a, b in [(3, 6, 9), (4, 4, 11), (5, 5, 10)]:
        line(img, a, y, b, y, (206, 176, 130))
    line(img, 7, 4, 8, 4, (156, 122, 84))
    if n == 1:
        flat(img, [(4, 6, (110, 142, 66)), (5, 6, (110, 142, 66)), (4, 7, (86, 116, 52)), (5, 7, (110, 142, 66)), (4, 8, (86, 116, 52))])
    return under(img, 9, 10, 6, 1.6)


def snowpatch(n):
    """A patch of old snow lying in a hollow."""
    img = canvas(32, 14)
    r = random.Random(n + 410)
    a0 = r.uniform(0, 6)
    for y in range(14):
        for x in range(32):
            dx, dy = (x + 0.5 - 16) / (11.0 - n * 2), (y + 0.5 - 7) / (4.2 - n * 0.6)
            a = math.atan2(dy, dx)
            e = 1.0 + 0.16 * math.sin(a * 3 + a0) + 0.12 * math.sin(a * 5 + a0 * 2)
            q = math.hypot(dx, dy) / e
            if q <= 1.0:
                put(img, x, y, (234, 239, 242) if q < 0.72 or dy < -0.1 else (204, 214, 222))
            elif q <= 1.14 and dy > 0:
                put(img, x, y, (150, 140, 116, 150))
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
    for i in range(3):
        for nm, fn in [("papyrus", papyrus), ("cattail", cattail), ("stand", stand)]:
            items[f"{nm}_{i}"] = [fn(i, 0), fn(i, 1)]
            items[f"{nm}_dry_{i}"] = [fn(i, 0, True), fn(i, 1, True)]
        items[f"lotus_{i}"] = [lotus(i)]
        items[f"lotus_dry_{i}"] = [lotus(i, True)]
        # (flowers_...: these are flowers to the game: gone in winter, few in autumn, butterflies over them)
        items[f"flowers_poppy_{i}"] = [meadow(i, (204, 70, 50), (158, 46, 38), 7)]
        items[f"flowers_flax_{i}"] = [meadow(i + 5, (126, 146, 206), (98, 114, 176), 8, (118, 140, 74))]
        items[f"flowers_alpine_{i}"] = [meadow(i + 9, [(250, 246, 236), (226, 146, 176), (128, 124, 214)][i], [(222, 214, 190), (188, 104, 140), (94, 88, 176)][i], 8, (86, 112, 66))]
        items[f"scree_{i}"] = [scree(i)]
    for i in range(2):
        for nm, fn in [("thorn", thorn), ("fern", fern), ("heather", heather)]:
            items[f"{nm}_{i}"] = [fn(i)]
            items[f"{nm}_dry_{i}"] = [fn(i, True)]
        for nm, fn in [("drift", drift), ("bones", bones), ("sherds", sherds), ("anthill", anthill), ("shroom", shroom),
                       ("moss", moss), ("stump", stump), ("snowpatch", snowpatch)]:
            items[f"{nm}_{i}"] = [fn(i)]
    for i in range(4):
        items[f"dune_{i}"] = [dune(i)]
        items[f"dune_dry_{i}"] = [dune(i, True)]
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
