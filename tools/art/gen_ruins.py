"""Abandoned buildings scattered over every map, and the Outpost that claims them.

Each kind of ruin gives a different +5% bonus to whoever has an Outpost right beside it, and each
looks like what it used to be: an old granary, a woodcutters' lodge, a potter's yard, a mine, a fort,
a shrine. They are worn, cracked, half-collapsed and overgrown.

Run: python3 tools/art/gen_ruins.py
"""
import os, random, sys
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_art as A
import gen_icons as I

rng = random.Random(21)

DUST = (182, 160, 122)
DUST_D = (156, 134, 100)
OLD_L = (196, 176, 140)    # weathered mud brick
OLD = (170, 150, 116)
OLD_D = (132, 114, 86)
OLD_TOP = (186, 166, 130)
STONE_L = (178, 172, 160)
STONE = (148, 142, 132)
STONE_D = (110, 104, 96)
WOOD_OLD = (112, 90, 66)
WOOD_OLD_D = (78, 62, 46)
WOOD_OLD_L = (140, 114, 84)
WEED = (104, 132, 64)
WEED_D = (74, 100, 46)
WEED_L = (138, 164, 82)
TERRA = (168, 92, 60)
TERRA_D = (124, 66, 42)
TERRA_L = (196, 122, 84)
WHEAT = (214, 180, 92)
WHEAT_D = (176, 142, 64)
COPPER = (196, 112, 60)
COPPER_L = (232, 154, 92)
DARK = (40, 30, 22)


def P(iso, u, v, z=0):
    return tuple(map(round, iso.p(u, v, z)))


def ground(iso, d, n):
    # a worn, dusty patch, ragged at the edges
    pts = []
    for k in range(16):
        import math
        a = k / 16 * math.tau
        r = 0.48 * n + rng.uniform(-0.06, 0.04) * n
        pts.append(iso.p(n / 2 + math.cos(a) * r, n / 2 + math.sin(a) * r))
    A.poly(d, pts, DUST + (255,))
    for _ in range(26):
        u, v = rng.uniform(0.2, n - 0.2), rng.uniform(0.2, n - 0.2)
        x, y = P(iso, u, v)
        d.rectangle([x, y, x + 1, y], fill=DUST_D + (255,))


def weeds(iso, d, n, count=14, area=None):
    for _ in range(count):
        if area:
            u, v = rng.uniform(area[0], area[2]), rng.uniform(area[1], area[3])
        else:
            u, v = rng.uniform(0.15, n - 0.15), rng.uniform(0.15, n - 0.15)
        x, y = P(iso, u, v)
        for k in range(3):
            c = [WEED, WEED_D, WEED_L][k]
            d.line([(x - 1 + k, y), (x - 2 + k * 2, y - 3 - rng.randrange(3))], fill=c + (255,))


def crack(d, x0, y0, length, col=DARK):
    x, y = x0, y0
    for _ in range(length):
        nx, ny = x + rng.choice([-1, 0, 1]), y + 1
        d.line([(x, y), (nx, ny)], fill=col + (255,))
        x, y = nx, ny


def broken_box(iso, d, a0, b0, a1, b1, z0, z1, top=OLD_TOP, left=OLD_L, right=OLD_D, bites=3):
    """A wall block whose top edge is crumbled away in a few places."""
    A.box(iso, d, a0, b0, a1, b1, z0, z1, top=top, left=left, right=right, outline=False)
    # bites out of the top: drawn as wedges of 'sky' (transparent) on the front faces
    for _ in range(bites):
        s = rng.uniform(0.1, 0.8)
        w = rng.uniform(0.1, 0.25)
        depth = rng.randint(3, 8)
        face = rng.choice("LR")
        if face == "L":
            u0 = a0 + (a1 - a0) * s
            u1 = min(a1, u0 + (a1 - a0) * w)
            pts = [iso.p(u0, b1, z1 + 1), iso.p(u1, b1, z1 + 1), iso.p((u0 + u1) / 2, b1, z1 - depth)]
        else:
            v1 = b1 - (b1 - b0) * s
            v0 = max(b0, v1 - (b1 - b0) * w)
            pts = [iso.p(a1, v1, z1 + 1), iso.p(a1, v0, z1 + 1), iso.p(a1, (v0 + v1) / 2, z1 - depth)]
        d.polygon(pts, fill=(0, 0, 0, 0))
    # a crack or two
    x, y = P(iso, a0 + (a1 - a0) * 0.4, b1, z1 - 2)
    crack(d, x, y, max(3, (z1 - z0) // 2))


def rubble(iso, d, u, v, k=5, col=(OLD_L, OLD, OLD_D)):
    for _ in range(k):
        du, dv = rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2)
        s = rng.uniform(0.04, 0.09)
        A.box(iso, d, u + du - s, v + dv - s, u + du + s, v + dv + s, 0, rng.randint(2, 5), top=col[0], left=col[1], right=col[2], outline=False)


# ------------------------------------------------------------------ the six ruins
def granary(iso, d, n):
    """Old Granary: a cracked beehive grain store with its top fallen in, spilled sheaves."""
    cu, cv = 1.0, 0.95
    hgt = 30
    for i in range(hgt + 1):
        t = i / hgt
        r = 0.62 * (1 - t * t * 0.7)
        c = iso.p(cu, cv, i)
        rx = r * A.TW / 2 * 1.2; ry = r * A.TH / 2 * 1.2
        col = tuple(int(v * (0.85 + 0.15 * t)) for v in OLD_L)
        d.ellipse([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], fill=col + (255,))
        d.chord([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], -70, 70, fill=tuple(int(v * 0.8) for v in col) + (255,))
    # the top caved in: a dark jagged hole
    c = iso.p(cu, cv, hgt - 2)
    d.polygon([(c[0] - 11, c[1] - 2), (c[0] - 6, c[1] - 6), (c[0] - 1, c[1] - 3), (c[0] + 4, c[1] - 7), (c[0] + 10, c[1] - 1),
               (c[0] + 5, c[1] + 4), (c[0] - 7, c[1] + 3)], fill=DARK + (255,))
    x, y = P(iso, cu - 0.2, cv + 0.5, 18)
    crack(d, x, y, 12)
    x, y = P(iso, cu + 0.35, cv + 0.3, 22)
    crack(d, x, y, 10)
    # doorway
    x, y = P(iso, cu + 0.1, cv + 0.62, 0)
    d.rectangle([x - 3, y - 11, x + 3, y], fill=DARK + (255,))
    # spilled sheaves and grain
    for (u, v) in ((1.55, 1.5), (0.45, 1.55), (1.6, 1.15)):
        x, y = P(iso, u, v)
        d.ellipse([x - 6, y - 3, x + 6, y + 2], fill=WHEAT_D + (255,))
        for k in range(-4, 5, 2):
            d.line([(x + k, y), (x + k // 2, y - 9)], fill=WHEAT + (255,))
        d.line([(x - 4, y - 4), (x + 4, y - 4)], fill=WOOD_OLD_D + (255,))
    rubble(iso, d, 0.4, 0.6, 4)
    weeds(iso, d, n, 16)


def lodge(iso, d, n):
    """Woodcutters' Lodge: a collapsed timber A-frame, stacked logs, stumps with an axe."""
    # back wall stub
    broken_box(iso, d, 0.35, 0.3, 1.5, 0.5, 0, 14, top=WOOD_OLD_L, left=WOOD_OLD, right=WOOD_OLD_D, bites=2)
    # the fallen roof: two slanted plank slabs, one leaning on the ground
    A.poly(d, [iso.p(0.35, 0.5, 14), iso.p(1.5, 0.5, 14), iso.p(1.5, 1.2, 0), iso.p(0.35, 1.2, 0)], WOOD_OLD_L + (255,))
    for k in range(1, 8):
        u = 0.35 + k * (1.15 / 8)
        d.line([P(iso, u, 0.5, 14), P(iso, u, 1.2, 0)], fill=WOOD_OLD_D + (255,))
    # broken rafters sticking up
    for u in (0.5, 1.3):
        d.line([P(iso, u, 0.45, 12), P(iso, u + 0.1, 0.4, 28)], fill=WOOD_OLD_D + (255,), width=2)
    # log pile
    for row in range(3):
        for k in range(3 - row):
            x, y = P(iso, 1.55 + k * 0.12 + row * 0.06, 1.55 - k * 0.12 + row * 0.06, row * 5 + 3)
            d.ellipse([x - 4, y - 4, x + 4, y + 3], fill=WOOD_OLD + (255,), outline=WOOD_OLD_D + (255,))
            d.ellipse([x - 2, y - 2, x + 2, y + 1], fill=(196, 160, 110, 255))
    # stumps, one with an axe in it
    for (u, v, axe) in ((0.55, 1.6, True), (1.0, 1.75, False)):
        x, y = P(iso, u, v)
        d.rectangle([x - 5, y - 6, x + 5, y], fill=WOOD_OLD + (255,))
        d.ellipse([x - 5, y - 9, x + 5, y - 3], fill=(196, 160, 110, 255), outline=WOOD_OLD_D + (255,))
        if axe:
            d.line([(x + 1, y - 7), (x + 8, y - 17)], fill=WOOD_OLD_D + (255,), width=2)
            d.polygon([(x - 1, y - 5), (x + 4, y - 9), (x + 2, y - 3)], fill=(130, 120, 110, 255))
    weeds(iso, d, n, 14)


def pottery(iso, d, n):
    """Potter's Yard: a broken kiln ring, heaps of shards, cracked storage jars."""
    # kiln ring, half fallen
    cu, cv = 0.85, 0.8
    for i in range(14):
        t = i / 14
        r = 0.45
        c = iso.p(cu, cv, i)
        rx = r * A.TW / 2 * 1.2; ry = r * A.TH / 2 * 1.2
        d.ellipse([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], fill=TERRA + (255,))
        d.chord([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], -70, 70, fill=TERRA_D + (255,))
    c = iso.p(cu, cv, 14)
    d.ellipse([c[0] - 13, c[1] - 6, c[0] + 13, c[1] + 6], fill=DARK + (255,))
    d.polygon([(c[0] + 2, c[1] - 7), (c[0] + 14, c[1] - 1), (c[0] + 14, c[1] + 12), (c[0] + 4, c[1] + 6)], fill=(0, 0, 0, 0))
    x, y = P(iso, cu, cv + 0.45, 8)
    crack(d, x, y, 7, TERRA_D)
    # jars: one whole, one cracked, one on its side
    def jar(u, v, broken=False, lying=False):
        x, y = P(iso, u, v)
        if lying:
            d.ellipse([x - 8, y - 6, x + 6, y + 1], fill=TERRA_L + (255,), outline=TERRA_D + (255,))
            d.ellipse([x + 4, y - 5, x + 8, y], fill=DARK + (255,))
            return
        d.ellipse([x - 6, y - 14, x + 6, y], fill=TERRA_L + (255,), outline=TERRA_D + (255,))
        d.rectangle([x - 3, y - 17, x + 3, y - 13], fill=TERRA + (255,))
        if broken:
            d.polygon([(x + 1, y - 13), (x + 6, y - 9), (x + 6, y - 2), (x + 2, y - 6)], fill=DARK + (255,))
    jar(1.55, 0.9)
    jar(1.65, 1.25, broken=True)
    jar(1.25, 1.6, lying=True)
    # shard heaps
    for (u, v) in ((0.5, 1.5), (1.0, 1.7), (0.35, 1.15)):
        for _ in range(9):
            x, y = P(iso, u + rng.uniform(-0.15, 0.15), v + rng.uniform(-0.1, 0.1))
            c = rng.choice([TERRA, TERRA_L, TERRA_D])
            d.polygon([(x, y), (x + rng.randint(2, 4), y - 1), (x + 1, y + 2)], fill=c + (255,))
    weeds(iso, d, n, 12)


def mine(iso, d, n):
    """Abandoned Mine: a rocky mound with a timbered shaft, an overturned ore cart."""
    # rocky mound
    for (u, v, s, h) in ((0.7, 0.6, 0.55, 26), (1.25, 0.55, 0.4, 18), (0.5, 1.05, 0.35, 14)):
        for i in range(h + 1):
            t = i / h
            r = s * (1 - t * t * 0.8)
            c = iso.p(u, v, i)
            rx = r * A.TW / 2 * 1.2; ry = r * A.TH / 2 * 1.2
            col = tuple(int(x * (0.82 + 0.18 * t)) for x in STONE_L)
            d.ellipse([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], fill=col + (255,))
            d.chord([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], -70, 70, fill=tuple(int(x * 0.78) for x in col) + (255,))
    # copper streaks
    for _ in range(6):
        x, y = P(iso, rng.uniform(0.5, 1.2), rng.uniform(0.5, 0.9), rng.randint(6, 18))
        d.rectangle([x, y, x + 1, y + 1], fill=COPPER_L + (255,))
    # the shaft: a dark mouth in a block of rock at the mound's foot, framed by old timbers, one beam
    # fallen (solid shapes, so it stays put as the view turns)
    def timber(a0, b0, a1, b1, z0, z1):
        A.box(iso, d, a0, b0, a1, b1, z0, z1, top=WOOD_OLD_L, left=WOOD_OLD, right=WOOD_OLD_D, outline=False)
    # (no corner straight below a mound's middle on screen: the mounds' rings would be tied to it)
    A.box(iso, d, 0.78, 0.8, 1.24, 1.2, 0, 17, top=STONE_L, left=STONE_L, right=STONE, outline=False)
    A.box(iso, d, 0.86, 1.2, 1.17, 1.21, 0, 15, top=DARK, left=DARK, right=DARK, outline=False)     # (a box: a flat shape gets a twin on the back)
    timber(0.79, 1.2, 0.87, 1.27, 0, 16)
    timber(1.16, 1.2, 1.23, 1.27, 0, 16)
    timber(0.77, 1.2, 1.26, 1.27, 16, 20)
    d.line([iso.p(1.26, 1.24, 18), iso.p(1.42, 1.34, 0)], fill=WOOD_OLD_D + (255,), width=2)   # fallen
    # rails and a cart on its side, spilling ore
    d.line([P(iso, 1.0, 1.1), P(iso, 1.7, 1.8)], fill=(110, 100, 90, 255))
    d.line([P(iso, 1.15, 1.05), P(iso, 1.8, 1.65)], fill=(110, 100, 90, 255))
    x, y = P(iso, 1.5, 1.45)
    d.polygon([(x - 8, y - 4), (x + 4, y - 9), (x + 8, y - 1), (x - 4, y + 3)], fill=WOOD_OLD + (255,), outline=WOOD_OLD_D + (255,))
    d.ellipse([x - 9, y - 1, x - 4, y + 4], fill=(90, 84, 76, 255))
    for _ in range(6):
        ox, oy = x + rng.randint(-2, 12), y + rng.randint(0, 6)
        d.ellipse([ox, oy, ox + 3, oy + 2], fill=rng.choice([COPPER, COPPER_L, STONE]) + (255,))
    weeds(iso, d, n, 8, area=(1.2, 1.2, 1.9, 1.9))


def fort(iso, d, n):
    """Fallen Fort: broken stone walls in an L, a toppled tower, a shield and a broken spear."""
    broken_box(iso, d, 0.2, 0.2, 1.8, 0.48, 0, 24, top=STONE_L, left=STONE_L, right=STONE, bites=4)
    broken_box(iso, d, 0.2, 0.48, 0.48, 1.6, 0, 18, top=STONE_L, left=STONE_L, right=STONE, bites=3)
    # crenels left on the stretch that still stands
    for k in range(4):
        u = 1.0 + k * 0.2
        A.box(iso, d, u, 0.36, u + 0.1, 0.48, 24, 28, top=STONE_L, left=STONE_L, right=STONE, outline=False)
    # the corner tower, fallen into a heap of blocks
    for _ in range(9):
        u, v = 1.55 + rng.uniform(-0.25, 0.2), 1.35 + rng.uniform(-0.25, 0.25)
        s = rng.uniform(0.07, 0.12)
        z = rng.randint(0, 6)
        A.box(iso, d, u - s, v - s, u + s, v + s, z, z + rng.randint(4, 7), top=STONE_L, left=STONE, right=STONE_D, outline=False)
    # dark doorway through the long wall (on the wall's own face, so it turns with it)
    A.face_rect(iso, d, "L", 0.2, 0.2, 1.8, 0.48, 0.36, 0.52, 0, 14, DARK)
    # a round shield face down and a broken spear
    x, y = P(iso, 1.05, 1.35)
    d.ellipse([x - 7, y - 4, x + 7, y + 3], fill=(150, 104, 54, 255), outline=WOOD_OLD_D + (255,))
    d.ellipse([x - 2, y - 2, x + 2, y + 1], fill=(190, 150, 80, 255))
    d.line([P(iso, 0.7, 1.75), P(iso, 1.25, 1.65)], fill=WOOD_OLD_D + (255,), width=2)
    d.polygon([P(iso, 1.25, 1.65), P(iso, 1.38, 1.6), P(iso, 1.28, 1.7)], fill=(150, 144, 132, 255))
    weeds(iso, d, n, 14)


def shrine(iso, d, n):
    """Broken Shrine: a stepped platform, broken columns, a fallen drum and a toppled statue."""
    A.box(iso, d, 0.2, 0.2, 1.8, 1.8, 0, 5, top=OLD_TOP, left=OLD_L, right=OLD_D, outline=False)
    A.box(iso, d, 0.45, 0.45, 1.55, 1.55, 5, 9, top=STONE_L, left=STONE_L, right=STONE, outline=False)
    # columns: back ones taller, front ones snapped off
    for (u, v, h) in ((0.6, 0.6, 34), (1.4, 0.6, 26), (0.6, 1.4, 12), (1.4, 1.4, 7)):
        A.box(iso, d, u - 0.08, v - 0.08, u + 0.08, v + 0.08, 9, 9 + h, top=STONE_L, left=STONE_L, right=STONE, outline=False)
        x, y = P(iso, u + 0.08, v + 0.08, 9 + h)
        d.polygon([(x - 8, y - 4), (x - 4, y - 7), (x - 1, y - 3), (x, y)], fill=(0, 0, 0, 0))
    # a lintel stone still on the two back columns, cracked
    A.box(iso, d, 0.5, 0.52, 1.0, 0.68, 43, 47, top=STONE_L, left=STONE_L, right=STONE, outline=False)
    # fallen column drum
    x, y = P(iso, 1.55, 1.75)
    d.ellipse([x - 9, y - 6, x + 5, y + 1], fill=STONE_L + (255,), outline=STONE_D + (255,))
    d.ellipse([x + 2, y - 5, x + 8, y], fill=STONE + (255,), outline=STONE_D + (255,))
    # toppled statue lying on the platform
    x, y = P(iso, 1.0, 1.05, 9)
    d.ellipse([x - 12, y - 3, x + 8, y + 3], fill=(196, 168, 110, 255), outline=(150, 124, 76, 255))
    d.ellipse([x + 6, y - 4, x + 12, y + 2], fill=(206, 178, 120, 255), outline=(150, 124, 76, 255))
    # a bowl for offerings, long empty
    x, y = P(iso, 0.85, 1.3, 9)
    d.ellipse([x - 4, y - 2, x + 4, y + 2], fill=(120, 110, 96, 255))
    weeds(iso, d, n, 12)
    weeds(iso, d, n, 5, area=(0.5, 0.5, 1.5, 1.5))


RUINS = {"granary": granary, "lodge": lodge, "pottery": pottery, "mine": mine, "fort": fort, "shrine": shrine}


def ruin(kind):
    n = 2
    iso = A.Iso(n, 64)
    img = iso.new(); d = ImageDraw.Draw(img)
    ground(iso, d, n)
    RUINS[kind](iso, d, n)
    return img


def outpost(stage):
    """A small wooden lookout post with a flag in the owner's colour."""
    iso = A.Iso(1, 70)
    img = iso.new(); d = ImageDraw.Draw(img)
    A.pad(iso, d)
    if stage == 0:
        A.box(iso, d, 0.25, 0.25, 0.75, 0.75, 0, 3, top=(190, 160, 116), left=A.WOOD, right=A.WOOD_D)
        A.scaffold(iso, d, 0.25, 0.25, 0.75, 0.75, 8)
        return img
    full = stage == 2
    top = 26 if full else 12
    # a low stone footing, four posts, a plank platform with a rail, a lean-to roof and a flag
    A.box(iso, d, 0.22, 0.22, 0.78, 0.78, 0, 5, top=(176, 170, 158), left=(176, 170, 158), right=(140, 134, 124))
    for (u, v) in ((0.28, 0.28), (0.72, 0.28), (0.28, 0.72), (0.72, 0.72)):
        A.box(iso, d, u - 0.04, v - 0.04, u + 0.04, v + 0.04, 5, top, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D, outline=False)
    if not full:
        A.scaffold(iso, d, 0.25, 0.25, 0.75, 0.75, top)
        return img
    A.box(iso, d, 0.2, 0.2, 0.8, 0.8, top, top + 3, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D)
    d.line([P(iso, 0.2, 0.8, top + 10), P(iso, 0.8, 0.8, top + 10)], fill=A.WOOD_D + (255,), width=2)
    d.line([P(iso, 0.8, 0.8, top + 10), P(iso, 0.8, 0.2, top + 10)], fill=A.WOOD_D + (255,), width=2)
    for (u, v) in ((0.2, 0.8), (0.8, 0.8), (0.8, 0.2)):
        d.line([P(iso, u, v, top + 3), P(iso, u, v, top + 10)], fill=A.WOOD_D + (255,))
    with A.prop(d, "roof", 0.5, 0.5, top + 14, h=8, lift=0.4, rigid=False):      # (over the rails from every side)
        A.poly(d, [iso.p(0.15, 0.85, top + 16), iso.p(0.85, 0.85, top + 16), iso.p(0.85, 0.15, top + 22), iso.p(0.15, 0.15, top + 22)], (190, 160, 96, 255))
        A.poly(d, [iso.p(0.85, 0.85, top + 16), iso.p(0.85, 0.15, top + 22), iso.p(0.85, 0.15, top + 20), iso.p(0.85, 0.85, top + 14)], (150, 124, 70, 255))
    x, y = P(iso, 0.5, 0.5, top + 20)
    with A.prop(d, "flag", 0.5, 0.5, top + 20, h=16, lift=0.5):       # (over the roof from every side)
        d.line([(x, y), (x, y - 16)], fill=A.WOOD_D + (255,), width=2)
        d.polygon([(x + 1, y - 16), (x + 11, y - 13), (x + 1, y - 9)], fill=A.MAG + (255,))
    return img


def icon_from(img):
    bb = img.getbbox()
    art = img.crop(bb)
    s = min((I.S - 2) / art.width, (I.S - 2) / art.height)
    art = art.resize((max(1, round(art.width * s)), max(1, round(art.height * s))), Image.NEAREST)
    canvas = I.new()
    canvas.alpha_composite(art, ((I.S - art.width) // 2, I.S - 1 - art.height))
    return I.compose("building", canvas)


if __name__ == "__main__":
    for kind in RUINS:
        rng.seed(sum(map(ord, kind)) * 7)
        im = ruin(kind)
        A.save(A.pixelate(im), f"buildings/ruins/ruin_{kind}.png")
        A.save(icon_from(im), f"icons/ruin_{kind}.png")
    for st in range(3):
        A.save(A.pixelate(outpost(st)), f"buildings/outpost_{st}.png")
    A.save(icon_from(outpost(2)), "icons/bld_outpost.png")
    print("ruins done")
