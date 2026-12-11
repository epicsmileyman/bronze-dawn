"""Art for the Market, the Brick Kiln, Leather, Bricks and the Bartering upgrade.

Run: python3 tools/art/gen_trade_art.py
(then python3 tools/art/gen_civs.py also makes each civilization's version of the two buildings)
"""
import os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_art as A
import gen_icons as I

TRADE_BUILDINGS = {"market": (3, 44), "kiln": (2, 50)}

GOLD = (232, 190, 84); RED = (176, 60, 48)
HIDE = (196, 156, 104); HIDE_D = (156, 116, 72); HIDE_L = (222, 190, 140)
BRICK = (190, 104, 66); BRICK_D = (140, 70, 44); BRICK_L = (220, 140, 96)


def bld_market():
    img = I.new(); P = I.Pen(img)
    P.rect(1, 22, 26, 26, (110, 150, 70))
    # two stalls with striped awnings
    for x0, c in ((1, I.MAG), (14, (196, 150, 70))):
        P.vline(x0 + 1, 10, 22, I.WOOD_D); P.vline(x0 + 11, 10, 22, I.WOOD_D)
        for k in range(6):
            P.rect(x0 + k * 2, 6 + k // 3, x0 + k * 2 + 1, 10, c if k % 2 == 0 else (240, 230, 210))
        P.rect(x0 + 1, 17, x0 + 11, 21, I.WOOD)
        P.ell(x0 + 2, 13, x0 + 6, 17, (214, 182, 118)); P.ell(x0 + 6, 13, x0 + 10, 17, RED)
    P.ell(10, 0, 17, 6, GOLD); P.p(13, 2, (255, 240, 170))
    return I.compose("building", img)


def bld_kiln():
    img = I.new(); P = I.Pen(img)
    P.rect(1, 22, 26, 26, (110, 150, 70))
    P.ell(3, 4, 21, 26, BRICK); P.ell(5, 6, 15, 18, BRICK_L)
    P.rect(10, 0, 13, 6, BRICK_D)
    P.ell(8, 15, 16, 24, (40, 26, 18)); P.ell(9, 17, 15, 23, (240, 130, 40)); P.ell(11, 19, 13, 22, (255, 220, 120))
    for y in (20, 23):
        P.rect(19, y, 26, y + 2, BRICK); P.hline(19, 26, y, BRICK_L)
    return I.compose("building", img)


def res_leather():
    img = I.new(); P = I.Pen(img)
    # a stretched hide
    P.poly([(4, 3), (13, 6), (22, 3), (24, 12), (21, 24), (13, 21), (5, 24), (2, 12)], HIDE)
    P.poly([(7, 7), (13, 9), (19, 7), (20, 13), (18, 20), (13, 18), (8, 20), (6, 13)], HIDE_L)
    for (x, y) in ((10, 12), (15, 14), (12, 16)):
        P.p(x, y, HIDE_D)
    for (x, y) in ((4, 3), (22, 3), (21, 24), (5, 24)):
        P.p(x, y, I.WOOD_D)
    return I.compose("res", img)


def res_bricks():
    img = I.new(); P = I.Pen(img)
    for (x, y) in [(2, 18), (14, 18), (8, 12), (20, 12), (5, 6), (14, 6)]:
        P.rect(x, y, x + 10, y + 5, BRICK); P.hline(x, x + 10, y, BRICK_L); P.rect(x + 8, y, x + 10, y + 5, BRICK_D)
    return I.compose("res", img)


def tech_bartering():
    img = I.new(); P = I.Pen(img)
    # balance scales: a sack against a hide
    P.vline(13, 4, 24, I.WOOD_D); P.rect(9, 23, 17, 25, I.WOOD_D)
    P.line(3, 7, 23, 5, GOLD, 2)
    P.line(4, 7, 2, 15, GOLD); P.line(4, 7, 8, 15, GOLD); P.rect(1, 15, 9, 17, GOLD)
    P.line(22, 5, 20, 13, GOLD); P.line(22, 5, 26, 13, GOLD); P.rect(19, 13, 27, 15, GOLD)
    P.ell(2, 10, 8, 15, (214, 182, 118))
    P.rect(20, 9, 26, 12, BRICK); P.hline(20, 26, 9, BRICK_L)
    P.ell(11, 1, 15, 5, GOLD)
    return I.compose("tech", img)


if __name__ == "__main__":
    A.rng = random.Random(11)
    for kind, (n, h) in TRADE_BUILDINGS.items():
        for st in range(3):
            A.save(A.pixelate(A.building(kind, n, h, st)), f"buildings/{kind}_{st}.png")
    A.save(bld_market(), "icons/bld_market.png")
    A.save(bld_kiln(), "icons/bld_kiln.png")
    A.save(res_leather(), "icons/res_leather.png")
    A.save(res_bricks(), "icons/res_bricks.png")
    A.save(tech_bartering(), "icons/tech_bartering.png")
    print("done")


def res_clay():
    """A glistening lump of wet river clay with a scoop taken out of it."""
    img = I.new(); P = I.Pen(img)
    WET = (150, 96, 70); WET_D = (110, 66, 46); WET_L = (190, 130, 98)
    P.ell(2, 9, 25, 25, WET_D)
    P.ell(3, 7, 24, 22, WET)
    P.ell(6, 8, 15, 15, WET_L)
    P.ell(14, 12, 21, 18, WET_D)
    P.ell(15, 13, 20, 16, (130, 82, 58))
    for (x, y) in ((8, 10), (9, 10), (19, 9)):
        P.p(x, y, (240, 220, 200))
    for (x, y) in ((5, 19), (11, 21), (21, 20)):
        P.p(x, y, WET_L)
    return I.compose("res", img)


if __name__ == "__main__":
    A.save(res_clay(), "icons/res_clay.png")


def res_research():
    """A clay tablet covered in wedge-shaped writing."""
    img = I.new(); P = I.Pen(img)
    T = (214, 176, 128); T_D = (172, 134, 92); T_L = (236, 206, 160)
    P.poly([(5, 3), (22, 2), (24, 24), (6, 25)], T_D)
    P.poly([(5, 2), (21, 1), (23, 22), (6, 23)], T)
    P.line(6, 2, 21, 1, T_L)
    for row in range(5):
        y = 5 + row * 4
        x = 8
        while x < 20:
            P.p(x, y, (110, 76, 46)); P.p(x + 1, y, (110, 76, 46)); P.p(x, y + 1, (140, 100, 64))
            x += 3 + (row + x) % 2
    return I.compose("res", img)


def tech_palaces():
    """A palace front: columns under a gilded roof with a banner."""
    img = I.new(); P = I.Pen(img)
    G = (236, 196, 90); G_D = (190, 150, 60); S = (226, 214, 190); S_D = (170, 158, 136)
    P.rect(2, 23, 25, 25, S_D); P.rect(4, 21, 23, 22, S)
    for x in (5, 9, 13, 17, 21):
        P.rect(x, 11, x + 1, 20, S); P.p(x + 1, 11, S_D)
    P.rect(3, 9, 24, 10, G)
    P.poly([(3, 8), (13, 2), (24, 8)], G_D)
    P.poly([(5, 8), (13, 4), (22, 8)], G)
    P.vline(13, 0, 3, (90, 60, 34)); P.rect(14, 0, 17, 2, (255, 0, 255))
    return I.compose("tech", img)


if __name__ == "__main__":
    A.save(res_research(), "icons/res_research.png")
    A.save(tech_palaces(), "icons/tech_palaces.png")
    A.rng = random.Random(13)
    for st in range(3):
        A.save(A.pixelate(A.building("palace", 4, 108, st)), f"buildings/palace_{st}.png")
    import gen_walls as W
    A.save(W.icon_from(A.building("palace", 4, 108, 2)), "icons/bld_palace.png")


def season_icon(kind):
    img = I.new(); P = I.Pen(img)
    if kind == "spring":
        # a sprouting plant with a flower
        P.vline(13, 10, 24, (70, 120, 40)); P.vline(14, 10, 24, (90, 150, 50))
        P.ell(5, 14, 13, 19, (110, 170, 60)); P.ell(14, 12, 22, 17, (130, 190, 70))
        for (x, y) in ((13, 3), (9, 7), (17, 7), (11, 11), (15, 11)):
            P.ell(x - 3, y - 3, x + 3, y + 3, (240, 170, 200))
        P.ell(11, 5, 16, 10, (250, 220, 90))
        P.rect(6, 24, 21, 25, (120, 86, 54))
    elif kind == "summer":
        for k in range(8):
            import math
            a = k * math.pi / 4
            P.line(13 + round(math.cos(a) * 7), 13 + round(math.sin(a) * 7), 13 + round(math.cos(a) * 12), 13 + round(math.sin(a) * 12), (250, 200, 60), 2)
        P.ell(7, 7, 19, 19, (250, 196, 60)); P.ell(9, 9, 16, 16, (255, 232, 130))
    elif kind == "autumn":
        P.poly([(13, 2), (20, 8), (24, 7), (21, 14), (24, 19), (16, 18), (13, 24), (10, 18), (2, 19), (5, 14), (2, 7), (6, 8)], (206, 104, 36))
        P.poly([(13, 5), (18, 10), (16, 16), (13, 21), (10, 16), (8, 10)], (232, 150, 52))
        P.vline(13, 6, 26, (120, 60, 26))
    else:
        for (dx, dy) in ((0, 1), (1, 0), (1, 1), (1, -1)):
            P.line(13 - dx * 11, 13 - dy * 11, 13 + dx * 11, 13 + dy * 11, (220, 236, 255), 2)
        for (dx, dy) in ((0, 1), (1, 0), (0, -1), (-1, 0)):
            ex, ey = 13 + dx * 8, 13 + dy * 8
            P.line(ex, ey, ex + (dy if dy else -1) * 3, ey + (dx if dx else -1) * 3, (180, 210, 250))
            P.line(ex, ey, ex - (dy if dy else -1) * 3, ey - (dx if dx else -1) * 3, (180, 210, 250))
        P.ell(10, 10, 16, 16, (250, 252, 255))
    return I.compose("res", img)


if __name__ == "__main__":
    for k in ("spring", "summer", "autumn", "winter"):
        A.save(season_icon(k), f"icons/season_{k}.png")
