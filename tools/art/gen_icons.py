"""
Bronze Dawn icon painter: full-colour 28x28 pixel-art icons, saved at 2x (56x56).

Every icon = a coloured backing tile for its category + a hand-placed picture
with a dark outline. Run through tools/art/gen_art.py (it calls make_icons()).
"""
import math, os
from PIL import Image, ImageDraw

S = 28
SCALE = 2

OUT = (36, 22, 14)
SKIN = (206, 146, 96); SKIN_D = (164, 106, 66); SKIN_L = (226, 176, 128)
HAIR = (46, 32, 24); BEARD = (58, 40, 28)
BRZ = (204, 144, 62); BRZ_L = (246, 202, 118); BRZ_D = (132, 86, 36)
GOLD = (236, 190, 70); GOLD_L = (255, 230, 140)
CLOTH = (240, 230, 206); CLOTH_D = (198, 184, 154)
WOOD = (134, 90, 54); WOOD_D = (88, 56, 34); WOOD_L = (170, 120, 76)
STONE = (170, 162, 150); STONE_D = (116, 110, 102); STONE_L = (210, 204, 194)
MUD = (222, 186, 134); MUD_D = (176, 136, 90); MUD_L = (240, 214, 170)
GREEN = (98, 150, 58); GREEN_D = (60, 100, 40); GREEN_L = (150, 196, 80)
RED = (196, 56, 46); RED_D = (130, 32, 28)
WATER = (64, 150, 186); WATER_L = (140, 206, 228); WATER_D = (40, 100, 140)
MAG = (255, 0, 255); MAG_D = (190, 0, 190); MAG_DD = (130, 0, 130)
IRON = (150, 156, 166); IRON_L = (204, 210, 220); IRON_D = (92, 96, 106)
COPPER = (206, 112, 60); COPPER_L = (240, 160, 100); COPPER_D = (140, 64, 34)
FIRE = (250, 160, 50); FIRE_L = (255, 230, 120)
CLAYC = (186, 94, 62); CLAYC_L = (220, 130, 90); CLAYC_D = (130, 60, 40)
LAPIS = (40, 80, 170); LAPIS_L = (80, 130, 220)
TURQ = (70, 170, 160)

BACKS = {  # top colour, bottom colour
    "unit": ((214, 124, 80), (128, 58, 40)),
    "building": ((150, 196, 220), (86, 132, 168)),
    "tech": ((84, 150, 146), (36, 74, 78)),
    "res": ((226, 196, 132), (164, 124, 74)),
    "civ": ((246, 204, 104), (156, 104, 34)),
}


def new():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


class Pen:
    def __init__(self, img):
        self.img = img
        self.px = img.load()
        self.d = ImageDraw.Draw(img)

    def p(self, x, y, c):
        if 0 <= x < S and 0 <= y < S:
            self.px[x, y] = c + (255,) if len(c) == 3 else c

    def rect(self, x0, y0, x1, y1, c):
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.p(x, y, c)

    def line(self, x0, y0, x1, y1, c, w=1):
        self.d.line([(x0, y0), (x1, y1)], fill=c + (255,), width=w)

    def poly(self, pts, c):
        self.d.polygon(pts, fill=c + (255,))

    def ell(self, x0, y0, x1, y1, c):
        self.d.ellipse([x0, y0, x1, y1], fill=c + (255,))

    def hline(self, x0, x1, y, c):
        for x in range(x0, x1 + 1):
            self.p(x, y, c)

    def vline(self, x, y0, y1, c):
        for y in range(y0, y1 + 1):
            self.p(x, y, c)


def outline(img):
    px = img.load()
    solid = {(x, y) for y in range(S) for x in range(S) if px[x, y][3] > 200}
    for (x, y) in list(solid):
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < S and 0 <= ny < S and (nx, ny) not in solid:
                px[nx, ny] = OUT + (255,)
    return img


def backing(cat):
    top, bot = BACKS[cat]
    img = new(); px = img.load()
    for y in range(S):
        t = y / (S - 1)
        c = tuple(int(top[i] * (1 - t) + bot[i] * t) for i in range(3))
        for x in range(S):
            px[x, y] = c + (255,)
    # soft vignette rays for a bit of life
    for y in range(S):
        for x in range(S):
            if (x + y) % 6 == 0 and y < S - 3:
                r, g, b, a = px[x, y]
                px[x, y] = (min(255, r + 10), min(255, g + 10), min(255, b + 10), 255)
    for i in range(S):
        px[i, 0] = OUT + (255,); px[i, S - 1] = OUT + (255,); px[0, i] = OUT + (255,); px[S - 1, i] = OUT + (255,)
    for i in range(1, S - 1):
        r, g, b, _ = px[i, 1]; px[i, 1] = (min(255, r + 40), min(255, g + 40), min(255, b + 40), 255)
        r, g, b, _ = px[i, S - 2]; px[i, S - 2] = (r // 2, g // 2, b // 2, 255)
    # cut corners
    for (x, y) in [(0, 0), (S - 1, 0), (0, S - 1), (S - 1, S - 1)]:
        px[x, y] = (0, 0, 0, 0)
    return img


def compose(cat, art):
    base = backing(cat)
    outline(art)
    base.alpha_composite(art)
    return base.resize((S * SCALE, S * SCALE), Image.NEAREST)


# =============================================================== troop busts
def bust(kind):
    img = new(); P = Pen(img)
    cx = 13
    # shoulders / tunic
    tunic = {"archer": (204, 184, 140), "axeman": (176, 124, 82), "champion": (232, 212, 146),
             "leader": (240, 236, 224), "slinger": (220, 204, 170), "scout": (150, 116, 74)}.get(kind, CLOTH)
    tunic_d = tuple(int(c * 0.82) for c in tunic)
    P.ell(cx - 9, 19, cx + 9, 33, tunic)
    P.ell(cx + 2, 21, cx + 9, 33, tunic_d)
    if kind in ("axeman", "champion"):
        P.ell(cx - 9, 19, cx + 9, 33, BRZ)
        for y in range(21, 27, 2):
            P.hline(cx - 6, cx + 6, y, BRZ_D)
        P.hline(cx - 7, cx + 7, 19, BRZ_L)
    if kind == "leader":
        P.poly([(cx - 9, 27), (cx - 4, 19), (cx - 2, 27)], MAG)       # cape over shoulder
        P.poly([(cx + 9, 27), (cx + 4, 19), (cx + 2, 27)], MAG_D)
    if kind not in ("axeman", "champion", "leader"):
        P.line(cx - 7, 22, cx + 6, 26, MAG, 2)                        # team sash
    # neck + head
    P.rect(cx - 2, 16, cx + 2, 20, SKIN_D)
    P.ell(cx - 6, 5, cx + 6, 18, SKIN)
    P.ell(cx + 1, 7, cx + 6, 17, SKIN_D)
    P.p(cx + 3, 11, OUT); P.p(cx + 2, 11, OUT); P.p(cx - 2, 11, OUT); P.p(cx - 3, 11, OUT)  # eyes
    P.p(cx + 2, 10, HAIR); P.p(cx - 2, 10, HAIR)
    P.hline(cx - 1, cx + 1, 15, SKIN_D)                              # mouth
    P.p(cx, 13, SKIN_D)                                               # nose
    beard = kind in ("leader", "champion", "axeman", "spearman")
    if beard:
        P.ell(cx - 5, 13, cx + 5, 20, BEARD)
        P.hline(cx - 1, cx + 1, 15, (90, 60, 40))
        for y in range(15, 20, 2):
            P.hline(cx - 3, cx + 3, y, (40, 26, 18))
    # headwear
    if kind in ("spearman", "axeman", "champion"):
        P.ell(cx - 7, 2, cx + 7, 12, BRZ)                             # bronze helmet
        P.rect(cx - 7, 8, cx + 7, 9, BRZ_D)
        P.ell(cx - 5, 3, cx - 1, 6, BRZ_L)
        P.rect(cx - 7, 9, cx - 5, 14, BRZ)                            # cheek guard
        if kind == "champion":
            P.poly([(cx - 4, 2), (cx + 6, -1), (cx + 9, 4), (cx + 2, 4)], MAG)   # crest
            P.line(cx - 3, 1, cx + 8, 1, MAG_D)
        if kind == "axeman":
            P.vline(cx, -1, 2, BRZ_D)
    elif kind == "leader":
        P.ell(cx - 6, 3, cx + 6, 10, HAIR)
        P.hline(cx - 6, cx + 6, 8, GOLD)                              # gold circlet
        P.p(cx, 7, GOLD_L); P.p(cx, 8, RED)
    elif kind == "archer":
        P.ell(cx - 6, 3, cx + 6, 10, HAIR)
        P.hline(cx - 6, cx + 6, 8, RED)                               # headband
        P.p(cx - 6, 9, RED); P.p(cx - 7, 10, RED)
    elif kind == "slinger":
        P.ell(cx - 6, 3, cx + 6, 10, HAIR)
        P.hline(cx - 6, cx + 5, 8, CLOTH_D)
    elif kind == "scout":
        P.ell(cx - 6, 3, cx + 6, 10, HAIR)
        P.hline(cx - 6, cx + 6, 8, MAG)                               # headband in the owner's colour
        P.p(cx - 7, 9, MAG); P.p(cx - 8, 10, MAG_D)
    else:  # villager: straw hat
        P.ell(cx - 9, 5, cx + 9, 10, (230, 200, 110))
        P.ell(cx - 5, 2, cx + 5, 8, (214, 180, 92))
        P.hline(cx - 5, cx + 5, 7, (170, 130, 60))
    # gear
    if kind == "spearman":
        P.line(23, 1, 23, 27, WOOD_D, 2); P.poly([(22, 3), (23, -1), (25, 3)], BRZ_L); P.rect(22, 3, 24, 5, BRZ)
        P.ell(0, 15, 11, 27, MAG); P.ell(2, 17, 9, 25, MAG_D); P.ell(4, 19, 7, 23, BRZ)
    elif kind == "archer":
        P.d.arc([16, 1, 30, 27], 250, 110, fill=WOOD + (255,), width=2)
        P.line(24, 2, 24, 26, CLOTH_D)
        P.line(6, 16, 26, 16, WOOD_L); P.poly([(25, 14), (27, 16), (25, 18)], STONE_L)
        P.rect(1, 18, 4, 27, MAG_D); P.line(2, 14, 2, 18, WOOD_D); P.p(1, 14, RED); P.p(3, 14, CLOTH)
    elif kind == "axeman":
        P.line(23, 4, 21, 27, WOOD_D, 2)
        P.poly([(22, 2), (27, 0), (27, 10), (22, 8)], BRZ); P.line(27, 0, 27, 10, BRZ_L)
        P.rect(0, 18, 6, 27, MAG); P.rect(1, 19, 5, 26, MAG_D)
    elif kind == "scout":
        P.line(23, 0, 22, 27, WOOD_D, 2); P.poly([(22, 3), (23, -1), (25, 3)], BRZ_L)          # walking spear
        P.poly([(0, 16), (7, 14), (9, 27), (0, 27)], MAG_D); P.poly([(1, 18), (6, 16), (7, 27), (1, 27)], MAG)  # cloak
        P.d.arc([14, 19, 22, 27], 180, 360, fill=(236, 224, 196, 255), width=2)              # horn
    elif kind == "slinger":
        P.line(20, 20, 24, 6, CLOTH_D); P.line(24, 6, 26, 11, CLOTH_D); P.ell(24, 9, 27, 12, STONE)
        P.rect(1, 21, 5, 26, (160, 120, 70))
    elif kind == "champion":
        P.line(21, 26, 26, 3, BRZ_L, 2); P.line(19, 20, 25, 22, BRZ_D, 2); P.p(26, 2, (255, 255, 230))
        P.ell(0, 14, 11, 27, GOLD); P.ell(2, 16, 9, 25, MAG); P.ell(4, 19, 7, 22, GOLD_L)
    elif kind == "leader":
        P.line(24, 2, 24, 27, WOOD_D, 2)
        P.ell(21, 0, 27, 5, GOLD); P.p(24, 2, RED)
    elif kind == "villager":
        P.line(22, 8, 25, 27, WOOD_D, 2); P.poly([(19, 6), (26, 5), (25, 9)], STONE)      # hoe
        P.ell(0, 19, 8, 27, (206, 170, 100)); P.hline(1, 7, 21, (170, 130, 70)); P.hline(1, 7, 24, (170, 130, 70))
    return compose("unit", img)


# =============================================================== buildings
def mudhouse(P, x0, y0, x1, y1, roof=True, door=True):
    P.rect(x0, y0, x1, y1, MUD)
    P.rect(x1 - 2, y0, x1, y1, MUD_D)
    P.hline(x0, x1, y0, MUD_L)
    if door:
        dx = (x0 + x1) // 2 - 1
        P.rect(dx, y1 - 5, dx + 2, y1, (60, 40, 28))


def bld_icon(kind):
    img = new(); P = Pen(img)
    ground = (110, 150, 70)
    if kind == "tc":
        P.rect(1, 22, 26, 26, ground)
        mudhouse(P, 2, 12, 24, 23)
        for x in range(2, 25, 3):
            P.rect(x, 10, x + 1, 11, MUD)
        mudhouse(P, 15, 4, 23, 12, door=False)
        for x in range(15, 24, 3):
            P.rect(x, 2, x + 1, 3, MUD)
        P.rect(8, 16, 10, 18, (60, 40, 28)); P.rect(19, 7, 20, 9, (60, 40, 28))
        P.vline(6, 1, 12, WOOD_D); P.rect(7, 1, 11, 5, MAG); P.rect(7, 4, 11, 5, MAG_D)
    elif kind == "house":
        P.rect(1, 22, 26, 26, ground)
        mudhouse(P, 4, 11, 23, 23)
        mudhouse(P, 4, 5, 13, 11, door=False)
        P.rect(14, 9, 23, 10, MAG); P.line(14, 11, 23, 11, MAG_D)
        P.rect(17, 14, 19, 16, (60, 40, 28))
    elif kind == "storehouse":
        P.rect(1, 22, 26, 26, ground)
        mudhouse(P, 3, 10, 24, 23)
        for i, c in enumerate([(220, 190, 120), CLOTH_D, (220, 190, 120)]):
            P.ell(5 + i * 6, 4, 10 + i * 6, 10, c)
        P.ell(3, 17, 8, 23, (200, 160, 90)); P.ell(19, 17, 24, 23, (230, 200, 130))
    elif kind == "farm":
        P.ell(16, 1, 26, 10, (250, 210, 90)); P.ell(18, 3, 24, 8, (255, 236, 150))
        P.rect(1, 13, 26, 26, (140, 100, 60))
        for x in range(2, 26, 4):
            for y in range(14, 26, 1):
                if (y + x) % 3 == 0:
                    P.p(x, y, GREEN_D)
            P.line(x, 26, x + 1, 10, (220, 190, 90))
            P.p(x + 1, 10, (250, 220, 120)); P.p(x, 11, (250, 220, 120))
    elif kind == "barracks":
        P.rect(1, 22, 26, 26, ground)
        mudhouse(P, 2, 12, 25, 23)
        for x in range(2, 26, 3):
            P.rect(x, 10, x + 1, 11, MUD)
        for x0, x1 in [(4, 22), (22, 4)]:
            P.line(x0, 2, x1, 20, WOOD_D, 2)
        P.poly([(3, 0), (5, 0), (5, 4)], BRZ_L); P.poly([(21, 0), (23, 0), (21, 4)], BRZ_L)
        P.ell(9, 6, 17, 14, MAG); P.ell(11, 8, 15, 12, BRZ)
    elif kind == "range":
        P.rect(1, 22, 26, 26, ground)
        P.vline(13, 14, 26, WOOD_D)
        P.ell(4, 2, 22, 20, (222, 196, 110)); P.ell(7, 5, 19, 17, RED); P.ell(10, 8, 16, 14, (240, 230, 200)); P.ell(12, 10, 14, 12, RED)
        P.line(26, 3, 14, 11, WOOD_L); P.p(26, 2, CLOTH); P.p(25, 2, RED)
    elif kind == "smithy":
        P.ell(14, 2, 24, 12, FIRE); P.ell(16, 5, 22, 11, FIRE_L)
        P.rect(4, 15, 22, 18, IRON); P.rect(8, 19, 18, 24, IRON_D); P.hline(4, 22, 15, IRON_L)
        P.poly([(22, 15), (26, 17), (22, 18)], IRON)
        P.line(4, 4, 12, 12, WOOD_D, 2); P.rect(2, 2, 6, 5, IRON_D)
        for (x, y) in [(10, 13), (13, 12), (16, 13)]:
            P.p(x, y, FIRE_L)
    elif kind == "temple":
        P.rect(1, 23, 26, 26, ground)
        for i, (x0, x1) in enumerate([(2, 25), (5, 22), (8, 19), (11, 16)]):
            y1 = 23 - i * 5
            P.rect(x0, y1 - 4, x1, y1, MUD if i % 2 == 0 else MUD_L)
            P.rect(x1 - 2, y1 - 4, x1, y1, MUD_D)
        P.vline(13, 7, 22, (130, 96, 60))
        P.rect(12, 0, 15, 3, LAPIS); P.p(13, 0, LAPIS_L)
        P.rect(10, 19, 12, 22, (60, 40, 28))
    elif kind == "tower":
        P.rect(1, 23, 26, 26, ground)
        mudhouse(P, 9, 6, 18, 24)
        for x in range(9, 19, 3):
            P.rect(x, 3, x + 1, 5, MUD)
        P.rect(12, 9, 14, 12, (60, 40, 28))
        P.vline(16, 0, 6, WOOD_D); P.rect(17, 0, 21, 3, MAG)
        P.line(2, 2, 7, 8, WOOD_L); P.line(20, 14, 26, 11, WOOD_L)
    return compose("building", img)


# =============================================================== techs
def tech_icon(kind):
    img = new(); P = Pen(img)
    if kind == "bronze_age":
        for a in range(12):
            ang = a * math.pi / 6
            P.line(13, 13, 13 + int(12 * math.cos(ang)), 13 + int(12 * math.sin(ang)), GOLD)
        P.ell(6, 6, 20, 20, BRZ); P.ell(8, 8, 16, 16, BRZ_L); P.ell(13, 13, 18, 18, BRZ_D)
    elif kind == "tools":
        P.line(4, 25, 18, 6, WOOD, 2); P.poly([(14, 3), (23, 2), (21, 7)], IRON)
        P.d.arc([8, 6, 26, 24], 200, 330, fill=BRZ_L + (255,), width=3)
        P.line(20, 24, 24, 19, WOOD_D, 2)
    elif kind == "irrigation":
        P.rect(1, 12, 26, 26, (130, 96, 58))
        P.poly([(10, 12), (16, 12), (20, 26), (6, 26)], WATER)
        P.line(12, 14, 14, 24, WATER_L)
        for x in (3, 22, 25):
            P.line(x, 24, x, 12, GREEN); P.p(x, 11, GREEN_L)
        P.ell(16, 1, 25, 9, (250, 210, 90))
    elif kind == "wheel":
        P.ell(2, 2, 25, 25, WOOD_D); P.ell(4, 4, 23, 23, (0, 0, 0, 0)[:3])
        P.d.ellipse([2, 2, 25, 25], outline=WOOD + (255,), width=3)
        for a in range(4):
            ang = a * math.pi / 4
            P.line(13 - int(10 * math.cos(ang)), 13 - int(10 * math.sin(ang)), 13 + int(10 * math.cos(ang)), 13 + int(10 * math.sin(ang)), WOOD_L, 2)
        P.ell(10, 10, 16, 16, BRZ)
        img.putpixel((13, 13), BRZ_L + (255,))
    elif kind == "bronze_weapons":
        for (x0, y0, x1, y1) in [(3, 24, 22, 4), (24, 24, 5, 4)]:
            P.line(x0, y0, x1, y1, BRZ, 3)
            P.line(x0, y0, (x0 + x1) // 2, (y0 + y1) // 2, BRZ_L, 1)
        P.rect(3, 19, 8, 20, WOOD_D); P.rect(19, 19, 24, 20, WOOD_D)
        P.p(22, 4, (255, 250, 220)); P.p(5, 4, (255, 250, 220))
    elif kind == "bronze_armor":
        P.poly([(5, 4), (11, 2), (16, 2), (22, 4), (24, 12), (20, 24), (7, 24), (3, 12)], BRZ)
        P.poly([(8, 5), (13, 4), (13, 22), (8, 22), (6, 12)], BRZ_L)
        for y in (10, 14, 18):
            P.hline(7, 20, y, BRZ_D)
        P.ell(11, 6, 16, 9, BRZ_D)
    elif kind == "fletching":
        for i, y in enumerate((6, 13, 20)):
            P.line(2, y + 4, 22, y - 2, WOOD_L)
            P.poly([(22, y - 4), (26, y - 3), (23, y)], IRON)
            P.poly([(2, y + 4), (0, y + 1), (5, y + 2)], RED if i != 1 else CLOTH)
            P.poly([(2, y + 4), (3, y + 7), (6, y + 4)], RED_D if i != 1 else CLOTH_D)
    elif kind == "masonry":
        for r in range(4):
            y = 8 + r * 5
            for x in range(-3 + (r % 2) * 4, 27, 8):
                P.rect(x, y, x + 6, y + 3, CLAYC if (x + r) % 3 else CLAYC_L)
                P.hline(x, x + 6, y + 3, CLAYC_D)
        P.poly([(14, 1), (24, 1), (21, 6)], IRON); P.line(21, 5, 18, 9, WOOD_D, 2)
    elif kind == "walls":
        P.rect(1, 22, 26, 26, (110, 150, 70))
        P.rect(1, 10, 26, 23, STONE); P.rect(1, 10, 26, 11, STONE_L)
        for x in range(1, 27, 4):
            P.rect(x, 7, x + 1, 9, STONE)
        P.rect(9, 14, 17, 23, (60, 40, 28)); P.ell(9, 11, 17, 18, (60, 40, 28))
        P.rect(1, 4, 6, 23, STONE_D); P.rect(21, 4, 26, 23, STONE_D)
        P.ell(18, 12, 21, 15, GOLD); P.ell(6, 12, 9, 15, GOLD)                  # lions
        for y in range(13, 23, 3):
            P.hline(1, 26, y, (140, 134, 124))
    elif kind == "iron":
        P.poly([(3, 18), (9, 11), (25, 11), (19, 18)], IRON_L)
        P.poly([(3, 18), (19, 18), (19, 23), (3, 23)], IRON)
        P.poly([(19, 18), (25, 11), (25, 16), (19, 23)], IRON_D)
        for (x, y) in [(6, 5), (13, 3), (20, 6), (10, 8), (17, 2)]:
            P.p(x, y, FIRE_L); P.p(x + 1, y + 1, FIRE)
    elif kind == "iron_sword":
        P.line(5, 22, 21, 6, IRON, 3); P.line(5, 22, 20, 7, IRON_L)
        P.line(3, 17, 10, 24, BRZ_D, 2); P.line(2, 25, 5, 22, WOOD_D, 3)
        P.p(22, 5, (255, 255, 255))
    elif kind == "bow":
        P.d.arc([4, 1, 24, 27], 260, 100, fill=WOOD + (255,), width=3)
        P.d.arc([4, 1, 24, 27], 280, 80, fill=BRZ_L + (255,), width=1)
        P.line(14, 2, 14, 26, CLOTH_D)
        P.line(2, 14, 26, 14, WOOD_L); P.poly([(24, 12), (27, 14), (24, 16)], BRZ)
        P.poly([(2, 14), (0, 11), (4, 13)], RED); P.poly([(2, 14), (0, 17), (4, 15)], RED)
    elif kind == "sheaf":
        for x in (8, 11, 14, 17, 20):
            P.line(14, 26, x, 6, (210, 170, 70))
            P.ell(x - 2, 2, x + 2, 9, (236, 200, 90)); P.p(x, 3, (255, 236, 150))
        P.rect(9, 16, 19, 18, (150, 100, 50))
    elif kind == "spears":
        for i, x in enumerate((5, 11, 17, 23)):
            P.line(x, 26, x, 4, WOOD_D, 2)
            P.poly([(x - 1, 5), (x, 0), (x + 2, 5)], BRZ_L)
        for x in (2, 14):
            P.ell(x, 14, x + 11, 25, MAG); P.ell(x + 3, 17, x + 8, 22, BRZ)
    elif kind == "tablet":
        P.rect(5, 2, 22, 26, CLAYC_L); P.rect(19, 2, 22, 26, CLAYC); P.hline(5, 22, 2, (240, 170, 120))
        for y in range(5, 25, 4):
            for x in range(7, 19, 3):
                P.p(x, y, CLAYC_D); P.p(x + 1, y + 1, CLAYC_D); P.p(x, y + 1, CLAYC_D)
    elif kind == "pottery":
        P.ell(6, 6, 21, 25, CLAYC); P.ell(8, 8, 14, 22, CLAYC_L); P.rect(10, 2, 17, 6, CLAYC_D); P.rect(9, 1, 18, 2, CLAYC)
        P.hline(7, 20, 13, (90, 50, 30)); P.hline(7, 20, 15, (230, 200, 150))
        P.d.arc([1, 8, 9, 18], 90, 270, fill=CLAYC_D + (255,), width=2); P.d.arc([18, 8, 26, 18], 270, 90, fill=CLAYC_D + (255,), width=2)
    elif kind == "plough":
        P.rect(0, 20, 27, 26, (130, 96, 58))
        for x in range(1, 27, 4):
            P.line(x, 26, x + 2, 21, (100, 70, 40))
        P.line(3, 6, 20, 19, WOOD, 2); P.poly([(18, 18), (25, 22), (19, 22)], BRZ); P.line(6, 4, 10, 12, WOOD_D, 2)
        P.ell(14, 3, 25, 11, (240, 230, 210)); P.ell(22, 4, 27, 9, (240, 230, 210)); P.p(25, 6, OUT); P.line(23, 3, 22, 1, CLOTH_D)
    elif kind == "axes":
        for (x0, y0, x1, y1, f) in [(4, 25, 18, 5, 1), (23, 25, 9, 5, -1)]:
            P.line(x0, y0, x1, y1, WOOD, 2)
            hx = x1
            P.poly([(hx, y1), (hx + 6 * f, y1 - 3), (hx + 6 * f, y1 + 6), (hx, y1 + 4)], BRZ)
            P.line(hx + 6 * f, y1 - 3, hx + 6 * f, y1 + 6, BRZ_L)
        for (x, y) in [(13, 22), (16, 24), (11, 25)]:
            P.p(x, y, WOOD_L)
    elif kind == "mining":
        P.poly([(0, 27), (0, 12), (8, 6), (19, 6), (27, 12), (27, 27)], STONE_D)
        P.poly([(8, 27), (8, 14), (13, 10), (19, 14), (19, 27)], (40, 30, 24))
        P.line(6, 27, 6, 12, WOOD, 2); P.line(21, 27, 21, 12, WOOD, 2); P.line(5, 12, 22, 12, WOOD_L, 2)
        P.p(3, 18, COPPER); P.p(24, 20, COPPER_L); P.p(2, 23, (90, 180, 140)); P.p(25, 15, COPPER)
        P.ell(12, 18, 15, 21, FIRE); P.p(13, 17, FIRE_L)
    elif kind == "watch":
        P.rect(8, 8, 19, 27, MUD); P.rect(16, 8, 19, 27, MUD_D)
        for x in range(8, 20, 3):
            P.rect(x, 5, x + 1, 7, MUD)
        P.rect(12, 12, 14, 16, (40, 26, 18))
        P.line(21, 4, 21, 14, WOOD_D); P.ell(19, 0, 24, 5, FIRE); P.p(21, 1, FIRE_L)
        P.ell(2, 1, 8, 5, (240, 240, 220)); P.ell(4, 2, 6, 4, OUT)
    elif kind == "drill":
        for i, x in enumerate((3, 11, 19)):
            P.line(x + 4, 27, x + 4, 2, WOOD_D)
            P.poly([(x + 3, 3), (x + 4, 0), (x + 5, 3)], BRZ_L)
            P.ell(x, 12, x + 7, 23, MAG if i != 1 else MAG_D); P.ell(x + 2, 15, x + 5, 19, BRZ)
    elif kind == "recurve":
        P.ell(13, 6, 27, 20, (222, 196, 110)); P.ell(16, 9, 24, 17, RED); P.ell(19, 12, 21, 14, (240, 230, 200))
        P.d.arc([1, 1, 14, 27], 260, 100, fill=WOOD + (255,), width=2)
        P.line(8, 2, 8, 26, CLOTH_D)
        for k in range(3):
            P.line(9, 8 + k * 2, 19 + k, 12 + k, WOOD_L)
    elif kind == "medicine":
        P.ell(4, 14, 23, 25, CLAYC); P.ell(6, 14, 21, 18, CLAYC_D); P.ell(7, 15, 20, 17, (120, 170, 90))
        for x, h in ((8, 4), (13, 1), (18, 5)):
            P.line(x, 15, x, h + 2, GREEN_D); P.ell(x - 2, h, x + 2, h + 4, GREEN); P.p(x, h + 1, GREEN_L)
        P.p(22, 8, (240, 240, 255)); P.p(23, 6, (240, 240, 255)); P.p(24, 9, (240, 240, 255))
    elif kind == "royalguard":
        P.ell(5, 4, 22, 22, BRZ); P.ell(7, 6, 13, 12, BRZ_L); P.rect(5, 14, 22, 15, BRZ_D)
        P.rect(5, 14, 8, 24, BRZ); P.rect(19, 14, 22, 24, BRZ)
        P.poly([(8, 4), (20, 0), (26, 6), (17, 5)], RED); P.line(9, 3, 24, 2, RED_D)
        P.rect(11, 16, 16, 18, (40, 26, 18))
        P.ell(1, 18, 9, 26, GOLD); P.ell(3, 20, 7, 24, RED)
    elif kind == "law":
        P.poly([(7, 3), (20, 3), (23, 7), (23, 26), (4, 26), (4, 7)], STONE); P.rect(19, 4, 23, 26, STONE_D)
        P.ell(9, 6, 18, 13, STONE_L); P.ell(11, 7, 16, 12, RED)
        for y in range(15, 25, 3):
            P.hline(7, 19, y, STONE_D)
    elif kind == "pyramid":
        P.rect(0, 22, 27, 26, (210, 180, 110))
        P.poly([(10, 21), (17, 5), (25, 21)], (232, 200, 130)); P.poly([(17, 5), (25, 21), (19, 21)], (190, 150, 90))
        P.rect(1, 15, 8, 20, (220, 190, 120)); P.line(1, 21, 9, 21, WOOD_D, 2)
        P.line(8, 17, 13, 14, (200, 170, 110)); P.ell(12, 11, 15, 14, SKIN); P.rect(12, 14, 14, 20, CLOTH)
    elif kind == "medjay":
        P.ell(4, 4, 17, 17, SKIN); P.ell(5, 3, 16, 9, HAIR); P.hline(4, 17, 8, CLOTH)
        P.p(13, 11, OUT); P.p(9, 11, OUT)
        P.rect(3, 17, 18, 27, CLOTH); P.line(3, 20, 18, 24, MAG, 2)
        for i in range(3):
            P.line(18 + i * 2, 10 + i * 5, 27, 10 + i * 5, (240, 220, 160))
    elif kind == "ram":
        P.rect(2, 10, 24, 20, WOOD); P.hline(2, 24, 10, WOOD_L); P.poly([(2, 8), (13, 2), (24, 8)], (150, 110, 70))
        P.rect(22, 13, 27, 17, BRZ); P.p(27, 15, BRZ_L)
        for x in (5, 19):
            P.ell(x - 3, 19, x + 3, 25, WOOD_D); P.p(x, 22, BRZ)
    elif kind == "roads":
        P.rect(0, 0, 27, 27, (120, 160, 80))
        P.poly([(9, 0), (18, 0), (27, 27), (0, 27)], STONE)
        for y in range(2, 27, 5):
            for x in range(-4, 30, 7):
                P.rect(x + (y // 5 % 2) * 3, y, x + 5 + (y // 5 % 2) * 3, y + 3, STONE_L if (x + y) % 2 else STONE)
        P.ell(17, 4, 26, 13, WOOD_D); P.d.ellipse([17, 4, 26, 13], outline=WOOD + (255,), width=2); P.line(21, 4, 21, 13, WOOD_L)
    elif kind == "gardens":
        for i, (x0, x1) in enumerate([(1, 26), (5, 22), (9, 18)]):
            y1 = 26 - i * 7
            P.rect(x0, y1 - 5, x1, y1, MUD if i % 2 == 0 else MUD_L)
            for x in range(x0, x1 + 1, 3):
                P.ell(x - 1, y1 - 8, x + 2, y1 - 4, GREEN if (x + i) % 2 else GREEN_D)
        P.line(13, 4, 13, 12, WATER_L); P.line(14, 4, 14, 12, WATER)
        P.ell(11, 0, 16, 5, GREEN_L)
    elif kind == "math":
        P.rect(3, 3, 24, 25, CLAYC_L); P.rect(21, 3, 24, 25, CLAYC)
        # cuneiform numerals: wedges in groups
        for row, cnt in enumerate((1, 2, 3, 6)):
            y = 6 + row * 5
            for k in range(cnt):
                x = 6 + k * 3
                P.p(x, y, CLAYC_D); P.p(x, y + 1, CLAYC_D); P.p(x + 1, y, CLAYC_D)
    elif kind == "legion":
        # a red legionary shield (scutum) with a gold boss and lightning
        P.rect(7, 3, 20, 24, RED_D); P.rect(8, 4, 19, 23, RED)
        P.ell(11, 11, 16, 16, GOLD); P.p(13, 12, GOLD_L)
        P.line(10, 6, 12, 10, GOLD); P.line(17, 6, 15, 10, GOLD); P.line(10, 21, 12, 17, GOLD); P.line(17, 21, 15, 17, GOLD)
        P.line(22, 2, 22, 25, WOOD_D); P.poly([(20, 2), (22, -1), (24, 2)], IRON_L)
    elif kind == "testudo":
        # the tortoise: rows of red shields locked together
        for row in range(3):
            for col in range(3):
                x = 2 + col * 8 + (4 if row == 1 else 0); y = 4 + row * 7
                if x > 20:
                    continue
                P.rect(x, y, x + 7, y + 6, RED_D); P.rect(x + 1, y + 1, x + 6, y + 5, RED)
                P.p(x + 3, y + 3, GOLD)
    elif kind == "concrete":
        # a round arch of dressed stone on two piers
        P.rect(3, 12, 8, 25, STONE); P.rect(19, 12, 24, 25, STONE)
        for i in range(9):
            ang = math.pi * (1 + i / 8)
            x = 13.5 + 8 * math.cos(ang); y = 13 + 8 * math.sin(ang)
            P.ell(int(x) - 2, int(y) - 2, int(x) + 2, int(y) + 2, STONE_L if i % 2 else STONE)
        P.hline(3, 24, 25, STONE_D); P.p(13, 5, GOLD)
    elif kind == "aqueduct":
        # an aqueduct: a water channel carried on a row of tall round arches
        SKY = (150, 196, 226)
        P.rect(0, 4, 27, 25, STONE)
        P.hline(0, 27, 4, STONE_L); P.rect(0, 5, 27, 6, WATER); P.hline(0, 27, 5, WATER_L)
        P.hline(0, 27, 8, STONE_D)
        for x in (1, 10, 19):
            P.rect(x + 1, 13, x + 6, 25, SKY)       # the opening
            P.ell(x + 1, 10, x + 6, 16, SKY)         # its round top
            P.vline(x + 7, 9, 25, STONE_D)
        P.hline(0, 27, 25, STONE_D)
    elif kind == "paths":
        # a worn dirt path winding through grass, with footprints
        P.rect(0, 0, 27, 27, GREEN)
        for (x, y) in [(2, 3), (22, 5), (4, 20), (24, 22), (20, 14), (6, 11)]:
            P.p(x, y, GREEN_L); P.p(x + 1, y + 1, GREEN_D)
        P.poly([(9, 0), (16, 0), (17, 8), (21, 15), (19, 27), (9, 27), (12, 16), (8, 8)], MUD_D)
        P.poly([(10, 0), (14, 0), (15, 8), (19, 15), (17, 27), (11, 27), (14, 16), (10, 8)], MUD)
        for (x, y) in [(12, 3), (13, 10), (16, 15), (15, 21)]:
            P.rect(x, y, x + 1, y + 2, MUD_D)
            P.rect(x + 2, y + 2, x + 3, y + 4, MUD_D)
    return compose("tech", img)


# =============================================================== resources
def res_icon(kind):
    img = new(); P = Pen(img)
    if kind == "food":
        P.ell(2, 10, 20, 24, (200, 140, 70)); P.ell(4, 10, 18, 18, (226, 174, 100))
        for x in (6, 10, 14):
            P.line(x, 13, x + 2, 11, (160, 100, 50))
        P.ell(15, 12, 25, 22, RED); P.ell(17, 13, 20, 16, (240, 120, 100))
        P.ell(19, 17, 26, 24, (140, 60, 140)); P.p(21, 18, (200, 130, 200))
        P.line(20, 11, 22, 7, GREEN_D); P.ell(21, 5, 26, 9, GREEN)
    elif kind == "wood":
        for i, (x, y) in enumerate([(2, 15), (12, 15), (7, 7)]):
            P.rect(x, y, x + 12, y + 7, WOOD); P.hline(x, x + 12, y, WOOD_L); P.hline(x, x + 12, y + 7, WOOD_D)
            P.ell(x + 10, y, x + 15, y + 7, (224, 184, 120)); P.ell(x + 12, y + 2, x + 13, y + 5, (190, 140, 84))
    elif kind == "clay":
        for i, (x, y) in enumerate([(2, 17), (14, 17), (8, 10), (5, 3)]):
            P.rect(x, y, x + 11, y + 5, CLAYC); P.hline(x, x + 11, y, CLAYC_L); P.rect(x + 9, y, x + 11, y + 5, CLAYC_D)
            P.p(x + 3, y + 2, CLAYC_D)
    elif kind == "metal":
        # oxhide copper ingot, the Bronze Age trade shape
        P.poly([(2, 7), (8, 9), (19, 9), (25, 7), (22, 14), (25, 21), (19, 19), (8, 19), (2, 21), (5, 14)], COPPER)
        P.poly([(5, 9), (8, 10), (19, 10), (22, 9), (20, 13), (7, 13)], COPPER_L)
        P.hline(8, 19, 18, COPPER_D)
        P.p(9, 15, (90, 180, 140)); P.p(16, 16, (90, 180, 140)); P.p(17, 12, (255, 220, 170))
    return compose("res", img)


# =============================================================== civilizations
def civ_icon(kind):
    img = new(); P = Pen(img)
    if kind == "wanderers":
        P.poly([(2, 24), (13, 3), (25, 24)], (196, 164, 110)); P.poly([(13, 3), (25, 24), (16, 24)], (160, 126, 80))
        P.poly([(10, 24), (13, 15), (16, 24)], (60, 40, 28))
        P.line(13, 0, 13, 4, WOOD_D); P.line(10, 1, 13, 4, WOOD_D)
        P.ell(19, 22, 26, 26, FIRE); P.p(22, 21, FIRE_L)
    elif kind == "hittites":
        P.ell(1, 1, 26, 26, RED_D); P.ell(3, 3, 24, 24, RED)
        P.line(13, 4, 13, 25, WOOD_D, 2)
        P.poly([(13, 7), (4, 3), (4, 15), (13, 11)], IRON_L); P.poly([(13, 7), (22, 3), (22, 15), (13, 11)], IRON)
    elif kind == "egyptians":
        P.ell(15, 1, 25, 11, GOLD_L)
        P.rect(0, 22, 27, 26, (210, 180, 110))
        P.poly([(1, 24), (12, 5), (23, 24)], (232, 200, 130)); P.poly([(12, 5), (23, 24), (14, 24)], (190, 150, 90))
        P.poly([(9, 10), (12, 5), (15, 10)], GOLD)
        P.rect(23, 20, 25, 23, LAPIS)
    elif kind == "assyrians":
        P.ell(9, 8, 18, 17, GOLD); P.ell(11, 10, 15, 14, GOLD_L)
        for i in range(4):
            y = 9 + i * 2
            P.line(9, y, 1, y - 3 + i, TURQ if i % 2 == 0 else LAPIS, 2)
            P.line(18, y, 26, y - 3 + i, TURQ if i % 2 == 0 else LAPIS, 2)
        P.poly([(10, 17), (13, 26), (17, 17)], LAPIS)
    elif kind == "babylonians":
        P.rect(0, 0, 27, 27, LAPIS)
        for y in range(2, 26, 4):
            for x in range(0, 28, 6):
                P.rect(x + (y // 4 % 2) * 3, y, x + 4 + (y // 4 % 2) * 3, y + 2, LAPIS_L)
        for i, (x0, x1) in enumerate([(3, 24), (6, 21), (9, 18), (11, 16)]):
            y1 = 25 - i * 5
            P.rect(x0, y1 - 4, x1, y1, GOLD if i % 2 == 0 else GOLD_L)
        P.vline(13, 9, 24, BRZ_D)
    elif kind == "romans":
        # the eagle (aquila) with spread wings over a laurel wreath
        for side in (-1, 1):
            for k in range(7):
                ang = math.pi * (0.15 + k * 0.12)
                x = 13.5 + side * 10.5 * math.cos(ang)
                y = 15 + 9.5 * math.sin(ang)
                P.ell(int(x) - 1, int(y) - 1, int(x) + 1, int(y) + 1, GREEN if k % 2 else GREEN_L)
        P.poly([(13, 7), (2, 3), (4, 8), (9, 11), (13, 13)], GOLD)          # left wing
        P.poly([(14, 7), (25, 3), (23, 8), (18, 11), (14, 13)], GOLD)       # right wing
        P.line(3, 4, 9, 9, GOLD_L); P.line(24, 4, 18, 9, GOLD_L)
        P.ell(11, 5, 16, 14, GOLD); P.ell(12, 3, 15, 7, GOLD_L)            # body, head
        P.p(15, 5, RED_D)
        P.poly([(11, 14), (13, 19), (16, 14)], GOLD)                         # tail
        P.rect(9, 19, 18, 21, RED)                                          # the standard's red bar
    return compose("civ", img)


# =============================================================== all
def make_icons(root, save):
    for u in ["villager", "spearman", "archer", "axeman", "slinger", "hero", "leader", "scout"]:
        save(bust("champion" if u == "hero" else u), f"icons/unit_{u}.png")
    for b in ["tc", "house", "storehouse", "farm", "barracks", "range", "smithy", "temple", "tower"]:
        save(bld_icon(b), f"icons/bld_{b}.png")
    for t in ["bronze_age", "tools", "irrigation", "wheel", "bronze_weapons", "bronze_armor", "fletching", "masonry",
              "walls", "iron", "iron_sword", "bow", "sheaf", "spears", "tablet",
              "pottery", "plough", "axes", "mining", "watch", "drill", "recurve", "medicine",
              "royalguard", "law", "pyramid", "medjay", "ram", "roads", "paths", "gardens", "math",
              "legion", "testudo", "concrete", "aqueduct"]:
        save(tech_icon(t), f"icons/tech_{t}.png")
    for r in ["food", "wood", "clay", "metal"]:
        save(res_icon(r), f"icons/res_{r}.png")
    for c in ["wanderers", "hittites", "egyptians", "assyrians", "babylonians", "romans"]:
        save(civ_icon(c), f"icons/civ_{c}.png")
