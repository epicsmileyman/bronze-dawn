"""The picture cards of the Upgrades window: one small scene for every upgrade (mods/core/techs.json) and a landmark
for every civilization (civs.json), each in two versions: painted, and pressed into bare clay (<name>_relief.png).
All our own compositions, drawn with card_kit.py. Upgrades are 56x48 art pixels, civilizations 96x48; the files are
twice that size, like the rest of the interface.

Run: python3 tools/art/gen_cards.py [names...]          (SHEET=<file.png> also writes a contact sheet for looking at)
"""
import json
import math
import os
import sys
from PIL import Image
from card_kit import *      # noqa: F401,F403  (the whole drawing kit)
from card_kit import wheel as wheel_part        # there is a scene of that name

CORE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core")
OUT = os.path.join(CORE, "sprites", "cards")
SCENES = {}


def scene(f):
    SCENES[f.__name__] = f
    return f


# ================================================================ the village
@scene
def bronze_age(c):
    """The first pour: glowing bronze runs from the crucible into an axe mould."""
    c.sky("dusk", 41, sun=(43, 13, 8))
    smoke(c, 45, 21, 5, 1, (120, 62, 52))
    c.poly([(35, 41), (37, 27), (40, 22), (50, 22), (53, 27), (55, 41)], BRICK)                    # the furnace
    c.poly([(41, 41), (41, 35), (43, 32), (47, 32), (49, 35), (49, 41)], INK, shade=False, line=None)
    fire(c, 45, 41, 8, 7)
    for x, y in ((40, 26), (46, 25), (51, 30), (38, 32)):
        c.line(x, y, x + 2, y, BRICK_D, 0.6)

    def pot(n, f):
        c.limb([n, (n[0] + 8, n[1] + 1)], 1.2, WOOD_L, shade=False)
        c.poly([(n[0] + 6, n[1] - 3), (n[0] + 13, n[1] - 1), (n[0] + 11, n[1] + 4), (n[0] + 7, n[1] + 4)], STONE_D)
        c.poly([(n[0] + 7, n[1] - 3), (n[0] + 13, n[1] - 1.6), (n[0] + 12, n[1]), (n[0] + 7, n[1] - 1)], FIRE_L, line=None, shade=False)
    fig(c, 11, 42, 1.05, 1, "stride", near=(8, -15), far=(9, -18), head="band", cloth=LEATHER, belt=RED_D, lean=8, mid=pot)
    c.box(24, 38, 37, 43, STONE)
    c.poly([(26, 40), (29, 40), (33, 38.6), (35, 40.6), (33, 42), (29, 41.4), (26, 41.4)], FIRE_L, line=dark(STONE, 0.5), shade=False)
    c.limb([(32.5, 28), (32.8, 39)], 1.4, FIRE_L, line=FIRE, shade=False)
    for x, y in ((29, 36), (36, 35), (30, 32), (37, 31), (35, 24)):
        c.dot(x, y, FIRE_L)


@scene
def tools(c):
    """A rack of good tools over a full basket."""
    c.sky("room", 40)
    c.box(3, 6, 53, 9, WOOD)
    for x in (9, 22, 35, 47):
        c.box(x, 9, x + 1, 12, WOOD_D, line=None, shade=False)
    # adze, sickle, pick, mallet hang from their pegs
    c.limb([(9.5, 12), (9.5, 33)], 2, WOOD_L)
    c.poly([(8, 12), (15, 13), (17, 18), (14, 16.5), (8, 16)], BRONZE)
    c.limb([(22.5, 33), (22.5, 24)], 2.4, WOOD_L)
    m = c.m_ell(26, 18, 8, 8) & ~c.m_ell(28, 19.6, 6.4, 6.6)
    m[:, 32:] = False
    c.shape(m, BRONZE)
    c.limb([(35.5, 11), (35.5, 32)], 2, WOOD_L)
    c.poly([(28.6, 17.4), (32, 13.6), (36, 12.6), (40, 13.6), (43, 17.4), (39, 16), (32, 16)], BRONZE)
    c.limb([(47.5, 12), (47.5, 27)], 2, WOOD_L)
    c.box(43.5, 26, 51.5, 33, WOOD)
    basket(c, 17, 45, 19, 8, OCHRE)
    c.limb([(33, 44), (50, 44)], 3, WOOD); c.limb([(35, 41), (48, 41)], 3, WOOD_L)
    for x in (33, 50):
        c.ell(x, 44, 1.2, 1.6, WOOD_L, line=None, shade=False)


@scene
def irrigation(c):
    """The shaduf lifts river water into the field's channel."""
    c.sky("green", 34, sun=(46, 9, 5))
    c.hills([(-2, 30), (12, 26), (26, 30), (40, 27), (58, 30)], (166, 182, 116))
    c.box(-2, 34, 58, 50, (132, 146, 70), line=None, shade=False)
    c.poly([(30, 36), (58, 36), (58, 50), (24, 50)], MUD_D, shade=False)
    for y in (39, 44):
        c.line(28, y, 56, y, dark(MUD_D, 0.4), 0.6)
    barley(c, 33, 56, 40, 9, GREEN, 4); barley(c, 31, 56, 45, 9, STRAW, 4)
    c.poly([(-2, 40), (21, 40), (28, 34), (33, 34), (24, 50), (-2, 50)], WATER, shade=False)
    for x, y in ((2, 43), (9, 45), (15, 42), (6, 47), (17, 46), (26, 38), (23, 42)):
        c.line(x, y, x + 3, y, WATER_L, 0.5)
    c.limb([(23, 36), (23, 15)], 2.2, WOOD)
    c.limb([(38, 20), (23, 14.5), (6, 7)], [2.2, 1.8, 1.4], WOOD_L)
    c.ell(39, 21, 3.6, 3.2, MUD_D)
    c.line(6, 8, 6, 30, CREAM, 0.8)
    c.poly([(3, 31), (10, 31), (9, 37), (4, 37)], LEATHER); c.line(4, 31, 8, 31, WATER_L)
    fig(c, 14, 40, 0.86, -1, "stand", near=(9, -17), far=(9, -22), head="wig", cloth=WHITE, belt=BLUE)


@scene
def wheel(c):
    """The wheelwright and his great wheel."""
    c.sky("day", 41)
    c.hills([(-2, 34), (16, 29), (34, 34), (58, 30)], (170, 176, 120))
    c.box(-2, 41, 58, 50, (190, 164, 96), line=None, shade=False)
    big_wheel(c, 37, 25, 16.5, 6, WOOD_L, WOOD, turn=0.5)
    c.ell(37, 25, 3.4, 3.4, BRONZE)
    c.ell(37, 25, 1.2, 1.2, INK, line=None, shade=False)

    def mallet(n, f):
        c.limb([n, (n[0] + 5, n[1] - 6)], 1.4, WOOD_D, shade=False)
        c.limb([(n[0] + 2.6, n[1] - 7.6), (n[0] + 7.6, n[1] - 4)], 3.6, STONE)
    fig(c, 11, 43, 1.0, 1, "lunge", near=(3, -26), far=(10, -16), head="band", cloth=OCHRE, belt=RED, plume=RED, elbow=-1, mid=mallet)
    c.box(46, 40, 55, 44, WOOD); c.line(47, 42, 53, 42, WOOD_D, 0.6)
    for x, y in ((25, 43), (30, 44), (21, 45)):
        c.line(x, y, x + 2, y, STRAW, 0)


def big_wheel(c, x, y, r, spokes, col, rim, turn):
    """A big open wheel: a rim of three pegged parts, the ground seen between the spokes."""
    for i in range(spokes // 2):
        a = turn + math.pi * i / (spokes // 2)
        c.limb([(x - math.cos(a) * (r - 2), y - math.sin(a) * (r - 2)), (x + math.cos(a) * (r - 2), y + math.sin(a) * (r - 2))], 2.4, col)
    m = c.m_ell(x, y, r, r) & ~c.m_ell(x, y, r - 4, r - 4)
    c.shape(m, rim)
    for i in range(spokes):
        a = turn + math.pi / spokes + 2 * math.pi * i / spokes
        c.line(x + math.cos(a) * (r - 3.6), y + math.sin(a) * (r - 3.6), x + math.cos(a) * (r - 0.6), y + math.sin(a) * (r - 0.6), dark(rim, 0.6), 0.8, only=m)


@scene
def bronze_weapons(c):
    """New bronze laid out on a red cloth: sickle sword, axe, dagger, spear heads."""
    c.sky("plaster")
    c.poly([(4, 5), (52, 5), (54, 44), (2, 44)], RED)
    for x in range(4, 53, 3):
        c.line(x, 45, x, 46, OCHRE, 0.5)
    c.line(4, 7, 52, 7, OCHRE, 0.6); c.line(3, 42, 53, 42, OCHRE, 0.6)
    c.group()                                                       # the sickle sword
    c.limb([(9, 38), (13, 28)], 2.4, WOOD_D)
    c.limb([(13.4, 27), (15.6, 21), (21, 19), (24, 14), (22, 9.6)], [2.4, 2.6, 3.4, 3.4, 1.4], BRONZE)
    c.done()
    c.limb([(14, 21), (18, 18.4), (21, 14)], 1, BRONZE_L, line=None, shade=False)
    axe(c, (28, 39), (28, 11), BRONZE, 1.45, 1, WOOD_L)
    c.line(36, 13, 36, 18, BRONZE_L, 0)
    c.group()                                                       # the dagger
    c.poly([(43, 34), (45.4, 21), (47.8, 34)], BRONZE)
    c.poly([(41.4, 33), (49.4, 33), (48.4, 35.4), (42.4, 35.4)], GOLD, shade=False)
    c.limb([(45.4, 35), (45.4, 38.6)], 2, CREAM, shade=False)
    c.done()
    c.line(45, 25, 45, 32, BRONZE_L, 0)
    for x in (42, 48):
        c.poly([(x, 10), (x + 2, 14), (x + 0.6, 17.6), (x - 0.6, 17.6), (x - 2, 14)], BRONZE)


@scene
def bronze_armor(c):
    """A warrior's bronze: plumed helmet, scale coat and round shield on their stand."""
    c.sky("room", 42)
    c.box(26, 38, 30, 44, WOOD_D); c.box(19, 43, 37, 45, WOOD)
    c.group()
    m = c.poly([(17, 19), (24, 17), (32, 17), (39, 19), (40, 25), (36, 25), (37, 39), (19, 39), (20, 25), (16, 25)], BRONZE)
    c.done()
    for y in range(19, 39, 3):
        for x in range(15, 41):
            if m[y, x] and (x + (y // 3) * 2) % 4 != 0:
                c.dot(x, y + (1 if (x + (y // 3) * 2) % 4 == 2 and y + 1 < 39 else 0), BRONZE_D, 0.6)
    c.box(20, 30, 36, 32, RED, line=RED_D, shade=False)
    c.group()                                                       # the helmet
    c.poly([(23, 14), (23, 8), (25, 5), (28, 4), (31, 5), (33, 8), (33, 14), (31, 16), (31, 11.4), (25, 11.4), (25, 16)], BRONZE)
    c.done()
    c.box(23, 9, 33, 10, GOLD, line=None, shade=False)
    c.box(26, 12, 30, 16, WOOD_D, line=None, shade=False)
    c.poly([(26.6, 4), (24, 1), (18, 2), (15, 8), (17, 9.4), (20, 5.6), (25.6, 5)], RED)
    round_shield(c, 45, 33, 9.4, BRONZE, BRONZE_D)
    for i in range(8):
        a = i * math.pi / 4
        c.dot(45 + math.cos(a) * 6, 33 + math.sin(a) * 6, BRONZE_L)
    spear(c, (7, 45), (7, 5), BRONZE)
    c.poly([(9, 41), (10, 32), (14, 32), (15, 41)], BRONZE); c.line(12, 33, 12, 39, BRONZE_D, 0.6)


@scene
def fletching(c):
    """The fletcher sights along a new arrow; feathers and finished ones beside him."""
    c.sky("plaster", 41)
    c.box(6, 33, 17, 41, WOOD)
    c.line(6, 36, 16, 36, WOOD_D, 0.6)

    def shaft(n, f):
        arrow(c, (n[0] - 7, n[1] + 2.4), (n[0] + 21, n[1] - 5.4), STRAW, RED)
    fig(c, 12, 42, 1.05, 1, "sit", near=(5, -18), far=(11, -20), head="bald", cloth=GREEN, belt=WOOD_D, mid=shaft, skin=SKIN_L)
    c.group()                                                       # a quiver full of arrows
    for i, x in enumerate((39, 42, 45, 48)):
        c.limb([(43 + i * 0.6, 34), (x, 15 - (i % 2) * 2)], 1.0, STRAW, shade=False)
        c.poly([(x - 1.4, 13 - (i % 2) * 2), (x + 1.4, 13 - (i % 2) * 2), (x + 1, 19 - (i % 2) * 2), (x - 0.8, 19 - (i % 2) * 2)], (RED, CREAM, BLUE, RED)[i], shade=False)
    c.poly([(38, 24), (49, 24), (47, 43), (41, 43)], LEATHER)
    c.done()
    c.line(38, 27, 48, 27, OCHRE, 0.7); c.line(41, 39, 46, 39, OCHRE, 0.7)
    for x, col in ((27, CREAM), (32, RED)):
        c.poly([(x, 44), (x + 4, 40), (x + 5.4, 40.4), (x + 2, 44.6)], col, shade=False)


@scene
def masonry(c):
    """A mason dresses a block on the rising wall."""
    c.sky("day", 42)
    c.box(29, 32, 58, 42, STONE, line=INK)
    for j, y in enumerate((32, 22, 12)):
        for k in range(3):
            x = 29 + k * 11 - (5 if j == 1 else 0)
            if j == 2 and k < 2 or j == 1 and k == 0:
                continue
            c.box(x, y, x + 10, y + 9, (STONE, STONE_L, mix(STONE, OCHRE, 0.2))[(j + k) % 3])
    c.box(29, 32, 39, 41, STONE_L)
    c.box(29, 26, 34, 31, STONE)

    def chisel(n, f):
        c.limb([f, (f[0] + 6, f[1] + 3)], 1.6, BRONZE, shade=False)
        c.limb([n, (n[0] + 4, n[1] - 4)], 1.4, WOOD_L, shade=False)
        c.limb([(n[0] + 1.6, n[1] - 6), (n[0] + 6.6, n[1] - 2)], 3.8, WOOD)
    fig(c, 13, 43, 1.02, 1, "stride", near=(1, -27), far=(9, -18), head="beard", cloth=CREAM, belt=BLUE, trim=BLUE, elbow=-1, mid=chisel)
    for x, y in ((26, 20), (24, 25), (28, 18), (25, 31)):
        c.dot(x, y, WHITE)
    c.poly([(20, 44), (22, 41.6), (25, 42), (26, 44)], STONE); c.poly([(3, 45), (4, 43), (7, 43), (8, 45)], STONE_L)


@scene
def stone_housing(c):
    """A stone house of two floors, a family at home in it."""
    c.sky("green", 41)
    c.ell(6, 32, 9, 10, GREEN_D, line=dark(GREEN_D, 0.4)); c.ell(54, 33, 7, 9, GREEN, line=dark(GREEN_D, 0.3))
    c.box(-2, 41, 58, 50, (132, 146, 70), line=None, shade=False)
    m = c.box(9, 24, 47, 42, STONE)
    c.bricks(m, STONE, 7, 4)
    m = c.box(9, 10, 33, 23, STONE_L)
    c.bricks(m, STONE_L, 7, 4, ofs=2)
    c.box(7, 8, 35, 10, WOOD); c.box(32, 22, 49, 24, WOOD)
    for x in (10, 16, 22, 28):
        c.box(x, 10, x + 2, 12, WOOD_D, line=None, shade=False)
    c.box(14, 14, 19, 20, INK, shade=False); c.line(16, 14, 16, 19, WOOD, 0)
    c.box(24, 14, 29, 20, INK, shade=False); c.line(26, 14, 26, 19, WOOD, 0)
    c.box(22, 28, 32, 42, INK, shade=False); c.box(21, 26, 33, 28, WOOD_L)
    fig(c, 27, 42, 0.42, 1, "stand", near=(3, -14), head="woman", cloth=RED, dress="robe") if False else mini(c, 27, 42, RED, pose=3)
    c.box(38, 29, 43, 35, INK, shade=False); c.line(40, 29, 40, 34, WOOD, 0)
    mini(c, 41, 22, BLUE, pose=0, face=-1)                          # on the roof terrace
    jar(c, 14, 44, 6, 8); jar(c, 51, 44, 5, 6, OCHRE, RED)
    c.poly([(26, 43), (29, 43), (34, 48), (22, 48)], MUD, line=None, shade=False)


@scene
def beaten_paths(c):
    """A trail worn into the grass, winding home; a woman with a bundle on her head walks it."""
    c.sky("green", 22, sun=(12, 9, 5))
    c.hills([(-2, 20), (10, 15), (24, 20), (40, 13), (58, 19)], (150, 172, 106))
    c.box(-2, 22, 58, 50, (132, 146, 70), line=None, shade=False)
    m = c.poly([(33, 22), (36, 22), (44, 27), (40, 32), (24, 37), (22, 41), (32, 48), (54, 50), (8, 50), (4, 43), (12, 34), (30, 29), (36, 26)], MUD, line=dark(GREEN_D, 0.1), shade=False)
    c.speckle(4, (4, 24, 50, 48), (150, 162, 82), 40)
    for x, y in ((38, 28), (30, 32), (22, 34), (14, 39), (12, 44), (22, 46), (32, 47)):
        c.line(x, y, x + 1, y, MUD_D, 0.6)
    c.box(31, 16, 39, 22, MUD); c.box(34, 18, 36, 22, INK, line=None, shade=False)
    tree(c, 49, 33, 18, GREEN_D)
    for x, y in ((3, 31), (45, 42), (51, 45), (28, 27), (10, 28)):
        tuft(c, x, y)

    def load(n, f):
        c.ell(n[0] + 0.5, n[1] - 1.4, 7, 3.8, STRAW)
        c.line(n[0] - 2, n[1] - 5, n[0] - 2, n[1] + 1, RED, 0.7); c.line(n[0] + 3, n[1] - 5, n[0] + 3, n[1] + 1, RED, 0.7)
    fig(c, 20, 45, 0.86, 1, "stride", near=(1.5, -30), far=(6, -13), head="woman", cloth=RED, dress="robe", trim=OCHRE, belt=OCHRE, plume=OCHRE, elbow=-1, mid=load)


@scene
def paved_roads(c):
    """Laying fired brick, course after course."""
    c.sky("day", 20)
    c.hills([(-2, 18), (14, 12), (30, 17), (46, 11), (58, 16)], (170, 176, 120))
    c.box(-2, 20, 58, 50, (190, 164, 96), line=None, shade=False)
    cypress(c, 7, 24, 15); cypress(c, 49, 25, 17); cypress(c, 41, 22, 11)
    m = c.poly([(26, 20), (31, 20), (50, 50), (6, 50)], BRICK, shade=False)
    y, k = 21, 0
    while y < 48:
        c.line(0, y, 55, y, BRICK_D, 0.7, only=m)
        n = 2 + k // 6
        nxt = y + 2 + k * 0.42
        for i in range(-6, 8):
            t = (y - 20) / 30.0
            x = 28.5 + (i + (0.5 if k % 2 else 0)) * (1.6 + 6.4 * t)
            c.line(x, y, x, min(47, int(nxt)), BRICK_D, 0.7, only=m)
        y, k = int(round(nxt)), k + 1
    c.poly([(22, 33), (58, 33), (58, 50), (33, 50)], MUD, line=dark(MUD, 0.5), shade=False)
    c.speckle(5, (34, 36, 56, 48), MUD_D, 16)
    for i, (x, y) in enumerate(((45, 44), (50, 44), (47.5, 41))):
        c.box(x, y, x + 4.6, y + 2.4, BRICK if i else BRICK_D)

    def brick(n, f):
        c.box(n[0] - 3, n[1] - 1, n[0] + 4, n[1] + 3, BRICK)
    fig(c, 38, 45, 1.0, -1, "kneel", near=(10, -6), far=(12, -7), head="short", cloth=WHITE, belt=BLUE, lean=34, mid=brick)


@scene
def pottery(c):
    """The potter draws up a jar on the wheel."""
    c.sky("room", 41)
    c.box(31, 10, 56, 12, WOOD); c.box(31, 23, 56, 25, WOOD)
    jar(c, 36, 10, 6, 8, BRICK); jar(c, 44, 10, 7, 9, OCHRE, RED); jar(c, 52, 10, 6, 7, CREAM, BLUE)
    jar(c, 41, 23, 6, 8, CREAM, RED); jar(c, 50, 23, 8, 9, BRICK, CREAM, True)
    c.box(25, 39, 29, 44, WOOD_D); c.ell(27, 44, 8, 2.2, STONE_D)
    c.ell(27, 38, 7.4, 2.2, WOOD_L)
    jar(c, 27, 37.4, 10, 14, BRICK, None)
    c.line(24, 31, 30, 31, BRICK_D, 0.6); c.line(24, 33, 30, 33, BRICK_D, 0.6)
    c.box(3, 34, 13, 42, WOOD); c.line(4, 38, 12, 38, WOOD_D, 0.6)
    fig(c, 9, 43, 1.0, 1, "sit", near=(13.4, -16), far=(14, -19), head="woman", cloth=TEAL, dress="robe", trim=CREAM, belt=OCHRE, lean=10, plume=RED, elbow=1)
    jar(c, 46, 45, 11, 16, BRICK, CREAM, True)


@scene
def plough(c):
    """An ox draws the plough, the ploughman leaning on its handle."""
    c.sky("dawn", 37, sun=(45, 12, 6))
    c.hills([(-2, 34), (20, 29), (40, 33), (58, 30)], (172, 158, 92))
    c.box(-2, 37, 58, 50, (150, 100, 62), line=None, shade=False)
    for y in (43, 46):
        c.line(0, y, 55, y, (112, 70, 46), 0.7); c.line(0, y + 1, 55, y + 1, (182, 128, 82), 0)
    c.line(0, 40, 19, 40, (112, 70, 46), 0.7)
    y = ox(c, 40, 41, 1, 0.92, (206, 142, 84))
    c.limb([(44, 26), (22, 38)], 1.6, WOOD_L, shade=False)
    c.limb([(15, 25), (19, 37), (24, 41.6)], [1.6, 2, 2.4], WOOD)
    c.poly([(20, 38), (26, 42.6), (21, 42.6)], BRONZE)
    c.poly([(14, 43), (18, 40), (21, 43)], (112, 70, 46), shade=False)
    fig(c, 6, 42, 0.92, 1, "stride", near=(9.6, -18), far=(9, -20), head="wrap", cloth=CREAM, belt=RED, plume=WHITE, lean=12)
    bird(c, 26, 10); bird(c, 33, 7)


@scene
def bronze_axes(c):
    """A woodcutter swings bronze into a cedar; chips fly."""
    c.sky("green", 41)
    for x, h in ((3, 26), (52, 28)):
        c.poly([(x - 5, 41), (x, 41 - h), (x + 5, 41)], (128, 164, 112), line=(108, 146, 100), shade=False)
    m = c.poly([(35, -2), (47, -2), (47, 26), (50, 43), (32, 43), (35, 34), (40, 30.4), (35, 27)], WOOD)
    for x, y0, y1 in ((38, 2, 20), (42, 5, 27), (45, 1, 14), (39, 36, 41), (44, 32, 41), (47, 34, 40)):
        c.line(x, y0, x, y1, WOOD_D, 0.6)
    c.poly([(35, 27.4), (40.4, 30.4), (35, 33.6)], STRAW, line=None, shade=False)
    c.poly([(48, 8), (58, 2), (58, 14)], GREEN_D); c.poly([(33, 5), (22, -1), (36, -2)], GREEN_D); c.poly([(48, 19), (58, 14), (58, 24)], GREEN_D)
    c.box(-2, 41, 32, 50, (132, 146, 70), line=None, shade=False) if False else None

    def ax(n, f):
        axe(c, (n[0] - 6, n[1] + 1), (n[0] + 15, n[1] + 0.6), BRONZE, 1.15, 1, WOOD_L)
    fig(c, 12, 43, 1.04, 1, "lunge", near=(6, -14.4), far=(11, -14.6), head="beard", cloth=RED, belt=OCHRE, lean=6, mid=ax)
    for x, y in ((31, 22), (28, 25), (30, 35), (27, 19), (26, 38), (33, 38), (24, 43), (29, 44)):
        c.dot(x, y, STRAW, 0.3); c.dot(x + 1, y, WOOD_L, 0.3)


@scene
def shaft_mining(c):
    """Under the hill: a timbered gallery, a miner at the vein, a basket going up the shaft."""
    c.sky("day", 11)
    c.box(-2, 11, 58, 50, (122, 84, 62), line=None, shade=False)
    c.speckle(9, (0, 14, 56, 48), (104, 70, 52), 60); c.speckle(8, (0, 14, 56, 48), (142, 102, 74), 40)
    c.poly([(6, 11), (17, 11), (17, 23), (51, 23), (54, 28), (54, 44), (6, 44)], (58, 36, 34), shade=False)
    for x in (5, 16):
        c.box(x, 10, x + 2, 24 if x > 5 else 44, WOOD, shade=False)
    c.box(17, 22, 52, 25, WOOD)
    for x in (21, 42):
        c.box(x, 25, x + 3, 44, WOOD_L)
    c.limb([(3, 7), (20, 7)], 2, WOOD_L); c.limb([(4, 12), (2, 4)], 1.6, WOOD); c.limb([(19, 12), (21, 4)], 1.6, WOOD)
    c.ell(11.5, 7, 3.2, 2.4, WOOD_D)
    c.line(11, 9, 11, 27, CREAM, 0.8)
    c.poly([(8, 28), (15, 28), (14, 34), (9, 34)], STRAW); c.ell(11.5, 27.4, 2.6, 1.6, TEAL, shade=False)
    c.poly([(48, 27), (56, 24), (58, 44), (50, 44), (47, 38)], (142, 102, 74))
    for x, y in ((50, 30), (53, 34), (50, 38), (54, 29), (53, 41)):
        c.poly([(x - 1.6, y), (x, y - 1.6), (x + 1.8, y), (x, y + 1.6)], TEAL if (x + y) % 2 else BRONZE_L, line=INK, shade=False)

    def pick(n, f):
        c.limb([n, (n[0] + 7, n[1] - 5)], 1.4, WOOD_L, shade=False)
        c.poly([(n[0] + 4, n[1] - 9), (n[0] + 8, n[1] - 7), (n[0] + 10, n[1] - 1), (n[0] + 6, n[1] - 4)], BRONZE)
    fig(c, 33, 44, 0.76, 1, "lunge", near=(6, -20), far=(9, -19), head="beard", cloth=OCHRE, belt=RED, mid=pick)
    c.poly([(23, 44), (24.6, 41), (28, 40.6), (30, 44)], TEAL)
    c.poly([(37.4, 28), (39.4, 28), (39, 31), (37.8, 31)], BRICK, shade=False); fire(c, 38.4, 28, 4, 2.6)


@scene
def town_watch(c):
    """Night: a lookout on the wall blows the horn beside the fire basket."""
    c.sky("night", 44)
    c.rgb[c.m_ell(46, 10, 5.4, 5.4) & ~c.m_ell(43.6, 8.6, 4.8, 4.8)] = (250, 236, 180)
    c.high[c.m_ell(46, 10, 5.4, 5.4) & ~c.m_ell(43.6, 8.6, 4.8, 4.8)] = 0.8
    for x, y in ((8, 7), (20, 4), (33, 9), (52, 22), (37, 20), (4, 18), (30, 3)):
        star(c, x, y)
    c.hills([(-2, 38), (12, 34), (30, 38), (46, 33), (58, 37)], (40, 56, 88))
    m = c.box(5, 31, 39, 50, (150, 124, 108))
    c.bricks(m, (150, 124, 108), 7, 4)
    m = c.box(39, 38, 58, 50, (130, 106, 98))
    c.bricks(m, (130, 106, 98), 7, 4)
    merlons(c, 39, 58, 38, (130, 106, 98), 4, 3, 4)
    c.box(3, 29, 41, 31.6, (176, 148, 122))

    def horn(n, f):
        c.limb([(n[0] - 2.4, n[1] - 0.6), (n[0] + 2.6, n[1] - 0.4), (n[0] + 7, n[1] - 5)], [1, 2.4, 4.4], CREAM)
    spear(c, (12, 29), (12, 1), BRONZE_L)
    fig(c, 18, 29, 0.86, 1, "stand", near=(7, -22), far=(8, -23), head="bronze", cloth=RED, dress="scale", belt=RED_D, mid=horn)
    c.limb([(35, 29), (35, 20)], 1.6, IRON_D); c.poly([(31, 16), (39, 16), (37, 20), (33, 20)], IRON_D)
    fire(c, 35, 16, 8, 6)
    merlons(c, 3, 8, 29, (176, 148, 122), 4, 3, 4)


@scene
def military_drill(c):
    """Left, right: recruits march in step behind tall hide shields while the drum beats time."""
    c.sky("sand", 41, sun=(9, 9, 5))
    for i, x in enumerate((50, 38, 26)):
        def arms(n, f, xx=x, k=i):
            spear(c, (xx - 5, 32), (xx - 1, 3 + 0 * k), BRONZE)
        fig(c, x - 4, 43, 0.92, 1, "stride", near=(-1, -19), far=(7, -16), head=("short", "band", "beard")[i], cloth=WHITE, belt=RED, back=arms, skin=(SKIN, SKIN_L, SKIN)[i])
        tower_shield(c, x + 1.4, 34, 9, 18, (LEATHER, OCHRE, LEATHER)[i], CREAM if i != 1 else RED)
    fig(c, 6, 45, 0.8, 1, "stand", near=(5, -17), far=(9, -17), head="bald", cloth=BLUE, dress="robe", trim=GOLD, belt=GOLD)
    c.group(); c.poly([(9, 27), (17, 28), (16, 36), (10, 36)], RED); c.ell(13, 27.6, 4.4, 1.8, CREAM, shade=False); c.done()
    for x in (10, 13, 15):
        c.line(x, 30, x, 35, GOLD, 0.5)


@scene
def recurve_practice(c):
    """At the butts: arrow after arrow into the straw."""
    c.sky("day", 40)
    c.hills([(-2, 35), (18, 31), (36, 35), (58, 31)], (170, 176, 120))
    c.box(-2, 40, 58, 50, (190, 164, 96), line=None, shade=False)
    c.limb([(43, 44), (47, 26)], 2, WOOD); c.limb([(54, 44), (50, 26)], 2, WOOD)
    for r, col in ((10.4, STRAW), (7.2, CREAM), (4.4, RED), (1.8, GOLD)):
        c.ell(48, 25, r * 0.72, r, col, line=INK if r > 10 else dark(col, 0.45), shade=False)
    for x, y in ((46, 21), (48, 27), (45, 28)):
        arrow_in(c, x, y)
    fig(c, 14, 43, 1.04, 1, "stride", near=(1.6, -23), far=(12, -22), head="band", cloth=GREEN, belt=WOOD_D, plume=RED, elbow=-1, sash=LEATHER,
        back=lambda n, f: bow(c, f, 1, 12.5, n, WOOD, recurve=True, thick=2.0))
    c.limb([(30, 44), (37, 45)], 1, STRAW, shade=False)


def arrow_in(c, x, y, d=-1):
    """An arrow standing in a target, its feathers towards the archer."""
    c.limb([(x, y), (x + 8 * d, y - 1.4)], 1.0, WOOD_L, shade=False)
    c.limb([(x + 6.6 * d, y - 1.2), (x + 9 * d, y - 1.6)], 2.2, RED, shade=False)


@scene
def medicine(c):
    """A healer gives a sick man a bowl of herbs; more hang drying above."""
    c.sky("plaster", 42)
    c.box(0, 5, 56, 7, WOOD)
    for i, x in enumerate((6, 14, 35, 43, 51)):
        c.line(x, 7, x, 9, CREAM, 0.6)
        c.poly([(x - 1, 9), (x + 1.6, 9), (x + 3, 14 + i % 2), (x + 0.4, 17), (x - 2.6, 14 + i % 2)], (GREEN, GREEN_D, OCHRE, GREEN, RED)[i])
    c.box(25, 35, 54, 38, WOOD); c.box(27, 38, 29, 45, WOOD_D); c.box(50, 38, 52, 45, WOOD_D)
    c.box(26, 32, 54, 35, CREAM)
    c.group()                                                       # the patient, propped up, under a blanket
    c.limb([(33, 31), (30, 24)], 6.4, SKIN)
    c.poly([(33, 33), (33, 27), (40, 27), (44, 24.6), (48, 27), (54, 30), (54, 34), (33, 34)], BLUE)
    c.stamp(25, 13, HEADS["short"][0], {"h": HAIR, "s": SKIN, "w": WHITE, "k": INK, "d": SKIN_D}, True)
    c.done()
    c.line(36, 29, 52, 32, CREAM, 0.6)

    def bowl(n, f):
        c.poly([(n[0] - 1, n[1] - 3), (n[0] + 7, n[1] - 3), (n[0] + 5, n[1] + 0.6), (n[0] + 1, n[1] + 0.6)], BRONZE)
    fig(c, 12, 45, 1.04, 1, "stand", near=(9, -18), far=(10, -17), head="woman", cloth=WHITE, dress="robe", trim=TEAL, belt=TEAL, plume=TEAL, lean=6, mid=bowl)
    jar(c, 40, 45, 6, 6, OCHRE, RED)


@scene
def bartering(c):
    """Two traders and the scales between them."""
    c.sky("sand", 41)
    c.poly([(-2, 0), (58, 0), (58, 7), (-2, 7)], RED, shade=False)
    for i, x in enumerate(range(0, 56, 8)):
        c.poly([(x, 0), (x + 8, 0), (x + 8, 7), (x + 4, 10), (x, 7)], (RED, CREAM)[i % 2], shade=False)
    c.limb([(28, 41), (28, 15)], 1.8, BRONZE); c.poly([(24, 43), (32, 43), (30, 40), (26, 40)], BRONZE)
    c.limb([(19, 18), (37, 15)], 1.6, BRONZE)
    c.ell(28, 14.6, 1.6, 1.6, GOLD, shade=False)
    for x, y, col in ((19, 19, OCHRE), (37, 16, TEAL)):
        c.line(x, y, x - 3, y + 8, INK, 0.8); c.line(x, y, x + 3, y + 8, INK, 0.8)
        c.ell(x + 0.5, y + 7.6, 2.4, 1.8, col, shade=False)
        c.poly([(x - 4, y + 8), (x + 5, y + 8), (x + 3, y + 10.4), (x - 2, y + 10.4)], BRONZE)
    fig(c, 8, 43, 0.98, 1, "stand", near=(8, -15), far=(9, -23), head="wrap", cloth=BLUE, dress="robe", trim=GOLD, belt=GOLD, plume=WHITE)
    fig(c, 49, 43, 0.98, -1, "stand", near=(7, -14), far=(10, -20), head="beard", cloth=OCHRE, dress="robe", trim=RED, belt=RED, skin=SKIN_L)
    basket(c, 18, 45, 9, 6, RED); jar(c, 38, 45, 7, 10, BRICK, CREAM)


@scene
def palaces(c):
    """A palace on its terrace: stairs, red columns, banners."""
    c.sky("dawn", 42, sun=(28, 12, 9))
    c.box(3, 12, 15, 42, MUD); c.box(41, 12, 53, 42, MUD)
    c.box(3, 21, 15, 23, BLUE, line=None, shade=False); c.box(41, 21, 53, 23, BLUE, line=None, shade=False)
    for x in (5, 9, 13, 43, 47, 51):
        c.dot(x, 21, GOLD); c.dot(x, 22, GOLD)
    merlons(c, 2.6, 16, 12, MUD, 4, 1, 4, True); merlons(c, 40.6, 54, 12, MUD, 4, 1, 4, True)
    c.box(15, 18, 41, 36, INK, shade=False)
    c.box(15, 14, 41, 19, OCHRE); c.box(15, 16, 41, 17.4, RED, line=None, shade=False)
    for x in (17, 23, 30.6, 36.6):
        c.box(x, 21, x + 2.6, 36, RED); c.box(x - 0.8, 19.4, x + 3.4, 21.4, GOLD, shade=False)
    c.box(26.4, 24, 29.8, 36, FIRE_L, line=None, shade=False)
    for i in range(4):
        c.box(18 - i * 1.6, 35 + i * 2, 38 + i * 1.6, 37 + i * 2, STONE_L if i % 2 else STONE, line=dark(STONE, 0.5), shade=False)
    for x in (9, 47):
        c.box(x - 2, 27, x + 2, 36, RED); c.line(x, 28, x, 34, GOLD, 0.6); c.poly([(x - 2, 36), (x + 2, 36), (x, 38.6)], RED, line=None, shade=False)
    mini(c, 21, 47, WHITE); mini(c, 36, 47, BLUE, face=-1)


# ================================================================ the elite soldiers
@scene
def elite_spearmen(c):
    """An elite spearman thrusts from behind his shield."""
    c.sky("dusk", 41, sun=(40, 18, 12))
    fig(c, 21, 44, 1.22, 1, "lunge", near=(-1, -19), far=(9, -16), head="crest", cloth=RED, dress="scale", belt=GOLD, trim=GOLD, plume=RED,
        mid=lambda n, f: spear(c, (n[0] - 14, n[1] + 3), (n[0] + 36, n[1] - 7), BRONZE_L, size=1.4))
    round_shield(c, 33, 29, 10, BRONZE, BRONZE_D, RED, 7.6)
    for i in range(8):
        a = i * math.pi / 4 + 0.4
        c.line(33 + math.cos(a) * 3.6, 29 + math.sin(a) * 4.4, 33 + math.cos(a) * 4.6, 29 + math.sin(a) * 6, BRONZE_L, 0.4)


@scene
def elite_axemen(c):
    """An elite axeman, axe high for the blow."""
    c.sky("dusk", 42, sun=(16, 16, 11))
    for x in (43, 50):
        spear(c, (x + 4, 46), (x, 20), IRON, WOOD_D)
    tower_shield(c, 48, 45, 11, 15, WOOD, None); c.line(44, 34, 52, 42, INK, 0.9)
    fig(c, 24, 44, 1.22, 1, "lunge", near=(-1, -31), far=(4, -31), head="bronze", cloth=BLUE, dress="scale", belt=GOLD, trim=GOLD, elbow=-1,
        back=lambda n, f: axe(c, (n[0] - 7, n[1] + 6), (n[0] + 15, n[1] - 5), BRONZE_L, 1.7, 1, WOOD))


@scene
def elite_archers(c):
    """Elite archers loose a volley over the walls."""
    c.sky("day", 42)
    for x, y in ((34, 7), (42, 4), (40, 12), (49, 9), (47, 17)):
        arrow(c, (x, y), (x + 6, y - 2.4), WOOD_L, RED)
    c.box(44, 32, 58, 42, MUD); merlons(c, 44, 58, 32, MUD, 3, 2, 3)
    fig(c, 17, 44, 1.2, 1, "kneel", near=(-0.6, -20), far=(9, -24), head="crest", cloth=GREEN, dress="scale", belt=GOLD, trim=GOLD, plume=BLUE, elbow=-1, lean=-8,
        back=lambda n, f: (c.poly([(4, 18), (9, 15), (15, 31), (10, 33)], RED), c.line(4, 20, 9, 17, GOLD, 0.7),
                           bow(c, f, 1, 14, n, WOOD, recurve=True, up=0.42, thick=2.2)))


@scene
def elite_slingers(c):
    """An elite slinger whirls the sling; stones ready in the bag."""
    c.sky("sand", 42)
    c.hills([(-2, 38), (14, 28), (24, 34), (42, 24), (58, 34)], (232, 188, 122))
    c.box(-2, 42, 58, 50, (218, 172, 104), line=None, shade=False)
    m = c.m_ell(27, 9, 21, 6.6) & ~c.m_ell(27, 9, 20, 5.6)
    ys, xs = m.nonzero()
    for y, x in zip(ys, xs):
        if (x * 3 + y) % 7 < 4:
            c.dot(x, y, WHITE, 0.4)

    def sling(n, f):
        c.line(n[0], n[1], 46, 10, LEATHER, 0.9); c.line(n[0], n[1] - 1, 46, 8, LEATHER, 0.9)
        c.ell(47, 9, 2.8, 2.2, LEATHER, shade=False); c.ell(47, 8.4, 1.6, 1.6, STONE_L, line=None, shade=False)
    fig(c, 24, 44, 1.12, -1, "stride", near=(-4, -29), far=(8, -18), head="band", cloth=RED, belt=GOLD, trim=GOLD, plume=GOLD, dress="kilt", sash=LEATHER, elbow=1, back=sling)
    c.ell(33, 29, 4, 4.4, LEATHER); c.line(30, 27, 35, 27, GOLD, 0.7)
    for x, y in ((41, 44), (45, 44), (43, 41.6)):
        c.ell(x, y, 2, 1.6, STONE)


# ================================================================ Hittites
@scene
def iron_smelting(c):
    """In the mountains: a smelter treads the bellows, the furnace glows."""
    c.sky("dawn", 41)
    c.hills([(-2, 26), (9, 12), (18, 22), (30, 7), (43, 21), (50, 14), (58, 22)], (156, 116, 108))
    c.poly([(26, 11.6), (30, 7), (34.6, 12), (31, 11), (29, 13)], CREAM, line=None, shade=False)
    c.poly([(6, 16.6), (9, 12), (12, 16), (9, 15)], CREAM, line=None, shade=False)
    c.box(-2, 41, 58, 50, (196, 136, 82), line=None, shade=False)
    smoke(c, 44, 13, 5, 1)
    c.poly([(33, 43), (35, 26), (39, 15), (49, 15), (53, 26), (55, 43)], MUD_D)
    c.ell(44, 15, 5, 1.6, FIRE, shade=False)
    for x, y in ((38, 24), (47, 22), (41, 28), (50, 30)):
        c.line(x, y, x + 2, y, dark(MUD_D, 0.4), 0.6)
    c.poly([(38, 43), (38, 36), (41, 32), (46, 32), (49, 36), (49, 43)], INK, shade=False)
    fire(c, 43.6, 43, 9, 8)
    c.limb([(27, 41), (38, 40)], 2, WOOD_D)
    c.ell(24, 41, 5, 2.8, LEATHER); c.ell(12, 42, 5, 2.4, LEATHER)
    c.line(20, 40, 27, 40, OCHRE, 0.6)
    c.line(13, 40, 9, 22, CREAM, 0.7)
    fig(c, 17, 40, 0.98, 1, "stride", near=(-6, -17), far=(7, -21), head="beard", cloth=RED, belt=OCHRE, elbow2=-1)
    c.line(23, 20, 24, 38, CREAM, 0.7)
    c.ell(33, 45, 3, 1.6, IRON_D); c.ell(28, 46, 2, 1.4, IRON)


@scene
def hattusa_walls(c):
    """The Lion Gate of Hattusa."""
    c.sky("day", 43)
    c.hills([(-2, 22), (12, 16), (26, 20), (44, 13), (58, 19)], (166, 176, 140))
    c.box(-2, 43, 58, 50, (190, 164, 96), line=None, shade=False)
    m = c.box(-2, 13, 58, 44, STONE)
    c.bricks(m, STONE, 9, 5)
    m = c.box(-1, 7, 12, 44, STONE_L); c.bricks(m, STONE_L, 8, 5)
    m = c.box(44, 7, 57, 44, STONE_L); c.bricks(m, STONE_L, 8, 5)
    merlons(c, 13, 44, 13, STONE, 4, 2, 4, True); merlons(c, -1, 13, 7, STONE_L, 4, 1, 4, True); merlons(c, 44, 58, 7, STONE_L, 4, 1, 4, True)
    arch = [(20, 44), (20.6, 31), (23, 23), (26, 19.4), (30, 19.4), (33, 23), (35.4, 31), (36, 44)]
    c.poly([(x + (-2.6 if x < 28 else 2.6), y - (2.6 if y < 44 else 0)) for x, y in arch], STONE_L)
    c.poly(arch, INK, shade=False)
    c.poly([(28, 26), (30, 28), (30.4, 43), (25.6, 43), (26, 28)], WOOD, shade=False)
    for f in (-1, 1):                                               # a lion on each side, looking out at you
        x = 28 + f * 13.4
        c.group()
        c.poly([(x - 4.4, 44), (x - 4.4, 36), (x + 4.4, 36), (x + 4.4, 44)], OCHRE)
        c.ell(x, 31, 6, 6.2, mix(OCHRE, BRICK, 0.55))
        c.ell(x, 31.4, 3.8, 4.2, OCHRE, shade=False)
        c.limb([(x - 3, 38), (x - 3, 43)], 3.2, OCHRE, shade=False); c.limb([(x + 3, 38), (x + 3, 43)], 3.2, OCHRE, shade=False)
        c.done()
        for d in (-2, 1):
            c.dot(x + d, 30, INK, 1)
        c.line(x - 1, 33, x, 33, INK, 1); c.line(x - 2, 35, x + 1, 35, RED_D, 1)


@scene
def royal_guard(c):
    """The king's bodyguard with the golden spear, before the double eagle."""
    c.sky("room")
    c.box(24, 3, 54, 40, RED); c.box(26, 5, 52, 38, RED, line=GOLD, shade=False)
    c.group()                                                       # the double-headed eagle on the hanging
    c.poly([(39, 13), (44, 17), (43, 26), (46, 33), (39, 30), (32, 33), (35, 26), (34, 17)], GOLD)
    for f in (-1, 1):
        c.poly([(39 + f * 4, 18), (39 + f * 11, 12), (39 + f * 11, 24), (39 + f * 9, 22), (39 + f * 8.4, 27), (39 + f * 6.4, 23.6), (39 + f * 4, 26)], GOLD)
        c.limb([(39 + f * 1, 16), (39 + f * 3.4, 10.4), (39 + f * 6.6, 10.6)], [2.6, 2.6, 1.2], GOLD, shade=False)
    c.done()
    c.dot(35, 10, INK, 1); c.dot(42, 10, INK, 1)
    for x in range(25, 54, 3):
        c.line(x, 41, x, 42, GOLD, 0.6)
    spear(c, (30, 47), (30, 2), GOLD, WOOD, 1.5)
    fig(c, 17, 47, 1.3, 1, "stand", near=(9, -22), far=(9, -14), head="cone", cloth=BLUE, dress="scale", belt=GOLD, trim=GOLD, metal=GOLD, elbow=1,
        mid=lambda n, f: sword(c, (17 - 3, 28), (6, 42), IRON, 3))


@scene
def hittite_law(c):
    """The Great King under the winged sun gives the law to a kneeling builder."""
    c.sky("plaster", 42)
    c.group()                                                       # the winged sun
    for f in (-1, 1):
        c.poly([(28, 5), (28 + f * 20, 3), (28 + f * 18, 6), (28 + f * 14, 6.6), (28 + f * 13, 9), (28 + f * 8, 9), (28 + f * 6, 11), (28, 10)], BLUE)
        c.poly([(28, 5), (28 + f * 12, 4.4), (28 + f * 8, 7), (28, 8)], RED, shade=False)
    c.ell(28, 7.4, 4.2, 4.2, GOLD)
    c.done()

    def tab(n, f):
        m = c.box(f[0] - 1, f[1] - 9, f[0] + 9, f[1] + 3, MUD)
        cuneiform(c, m, 3)
    c.limb([(4, 43), (4, 19), (6, 16), (9, 17)], 1.4, GOLD, shade=False)
    fig(c, 14, 44, 0.98, 1, "stand", near=(-9, -17), far=(8, -17), head="king", cloth=RED, dress="robe", trim=GOLD, belt=GOLD, plume=OCHRE, elbow=1, mid=tab)
    fig(c, 43, 44, 0.98, -1, "kneel", near=(8, -17), far=(9, -19), head="short", cloth=CREAM, belt=BLUE, elbow=1)
    c.box(48, 40, 55, 44, STONE); c.box(50, 36, 56, 39.4, STONE_L)


# ================================================================ Egyptians
@scene
def composite_bows(c):
    """A bowman in a war chariot draws the great composite bow at full gallop."""
    c.sky("sand", 41, sun=(9, 9, 5))
    c.hills([(-2, 39), (10, 32), (17, 38), (58, 38)], (232, 188, 122))
    c.box(-2, 41, 58, 50, (218, 172, 104), line=None, shade=False)
    horse(c, 41, 43, 1, 0.94, (236, 222, 196), True, (110, 74, 54), BLUE, RED)
    c.limb([(18, 36), (30, 34), (44, 29)], 1.4, GOLD, shade=False)
    fig(c, 13, 37, 0.86, 1, "stand", near=(0, -23), far=(11, -22), head="wig", cloth=WHITE, belt=BLUE, trim=GOLD, elbow=-1, sash=RED,
        back=lambda n, f: bow(c, f, 1, 11.5, n, WOOD_D, recurve=True, thick=2.0, up=0.08))
    c.poly([(5, 38), (6, 26), (18, 27), (22, 33), (22, 38)], BLUE); c.line(6, 28, 17, 28, GOLD, 0.6); c.line(7, 36, 20, 36, GOLD, 0.6)
    c.ell(12, 32, 2, 2, GOLD, shade=False)
    c.group(); wheel_part(c, 13, 39, 6.6, 6, OCHRE, GOLD); c.done()


@scene
def nile_granaries(c):
    """Beehive granaries by the river, corn poured in from the top."""
    c.sky("day", 40, sun=(47, 8, 5))
    palm(c, 51, 41, 24, 1.5)
    for x in (39, 25, 11):
        m = c.poly([(x - 8, 42), (x - 8, 28), (x - 6.4, 21), (x - 3, 17), (x + 3, 17), (x + 6.4, 21), (x + 8, 28), (x + 8, 42)], WHITE)
        c.box(x - 3, 33, x + 3, 40, WOOD, shade=False); c.line(x - 3, 36, x + 2, 36, WOOD_D, 0.7)
        c.line(x - 8, 30, x + 7, 30, BLUE, 0.6, only=m); c.line(x - 8, 28, x + 7, 28, RED, 0.6, only=m)
        c.ell(x, 17, 2.6, 1.2, INK, shade=False)
    c.limb([(16, 42), (21, 18)], 1.2, WOOD_D, shade=False); c.limb([(20, 42), (25, 18)], 1.2, WOOD_D, shade=False)
    for i in range(6):
        c.line(17 + i * 0.8, 39 - i * 4, 20 + i * 0.8, 39 - i * 4, WOOD_D, 0.8)
    mini(c, 20, 18, WHITE, pose=1, face=-1)
    c.poly([(12, 11), (17, 11), (16, 14.6), (12.6, 14)], STRAW)
    c.line(12, 12, 11, 16, OCHRE, 0.5); c.line(11, 13, 10, 16, OCHRE, 0.5)
    water(c, -2, 44, 58, 50)
    for x in (31, 36, 46):
        c.ell(x, 42, 2.8, 2.4, OCHRE)
        c.dot(x, 40, RED, 0.8)


@scene
def pyramid_builders(c):
    """A gang hauls a block up the ramp of the half-built pyramid."""
    c.sky("sand", 43, sun=(47, 9, 6))
    for i in range(6):
        m = c.box(3 + i * 5.4, 37 - i * 6, 58, 44 - i * 6, (STONE_L, STONE)[i % 2])
        c.bricks(m, (STONE_L, STONE)[i % 2], 7, 6, ofs=i * 3)
    c.poly([(-2, 50), (-2, 45), (58, 25), (58, 50)], MUD)
    for x in range(2, 56, 6):
        y = 45.6 - x * 0.345
        c.line(x, y, x + 1, y, WOOD_D, 0.7)
    c.speckle(2, (10, 44, 56, 48), MUD_D, 20)
    def yy(x):
        return 45.4 - (x + 2) * 0.333
    c.limb([(20, yy(20) - 4), (52, yy(52) - 6)], 1.0, CREAM, shade=False)
    for x, col in ((31, WHITE), (39, OCHRE), (47, WHITE)):
        mini(c, x, yy(x) + 1, col, pose=1)
    c.limb([(4, yy(4) - 0.6), (20, yy(20) - 0.6)], 2.2, WOOD)
    c.poly([(5, yy(5) - 10.4), (18, yy(18) - 10.4), (18, yy(18) - 1.6), (5, yy(5) - 1.6)], WHITE)
    c.line(7, yy(7) - 7, 7, yy(7) - 5, STONE_D, 0.6); c.line(13, yy(13) - 4, 15, yy(15) - 4, STONE_D, 0.6)


@scene
def medjay(c):
    """A Medjay scout and his hound run down the desert."""
    c.sky("dusk", 36, sun=(42, 20, 11))
    c.hills([(-2, 34), (13, 27), (28, 35), (44, 30), (58, 35)], (190, 98, 60))
    c.hills([(-2, 40), (20, 36), (40, 41), (58, 38)], (226, 152, 84))
    fig(c, 17, 42, 1.12, 1, "run", near=(-6, -17), far=(11, -19), head="band", cloth=WHITE, belt=RED, trim=RED, plume=RED, skin=(112, 66, 48), hair=(36, 22, 22), lean=14, sash=GOLD, elbow=-1, elbow2=1,
        back=lambda n, f: (c.poly([(4, 18), (8, 15), (17, 28), (12, 31)], OCHRE), bow(c, f, 1, 10.5, None, WOOD, arrow=False, thick=1.8, up=0.3)))
    dog(c, 42, 45, 1, 1.0, (226, 176, 112))
    for x, y in ((7, 45), (12, 46), (29, 46)):
        c.line(x, y, x + 2, y, (190, 118, 66), 0.4)


# ================================================================ Assyrians
@scene
def iron_weapons(c):
    """The armourer hammers a glowing blade; finished iron hangs behind."""
    c.sky("room", 42)
    c.box(30, 4, 55, 6, WOOD)
    for x in (34, 41, 48):
        c.group()
        c.limb([(x + 0.5, 6), (x + 0.5, 10)], 1.6, WOOD_D, shade=False); c.box(x - 1.6, 9.4, x + 2.6, 10.8, GOLD, shade=False)
        c.poly([(x - 0.8, 11), (x + 1.8, 11), (x + 1.8, 21), (x + 0.5, 24), (x - 0.8, 21)], IRON, shade=False)
        c.done()
        c.line(x, 12, x, 20, IRON_L, 0)
    c.poly([(27, 33), (45, 33), (43, 37), (40, 38), (42, 45), (30, 45), (32, 38), (29, 37)], IRON_D)
    c.limb([(24, 32), (41, 31.4)], 2, FIRE, shade=False); c.line(30, 31, 40, 31, FIRE_L)

    def hammer(n, f):
        c.limb([n, (n[0] + 7, n[1] - 3)], 1.5, WOOD_L, shade=False)
        c.poly([(n[0] + 5, n[1] - 7), (n[0] + 9, n[1] - 8), (n[0] + 11, n[1] + 0.4), (n[0] + 7, n[1] + 1.4)], IRON)
    fig(c, 13, 45, 1.1, 1, "stride", near=(6, -25), far=(9.6, -12), head="beard", cloth=LEATHER, dress="kilt", belt=WOOD_D, elbow=-1, elbow2=1, mid=hammer, sash=LEATHER)
    for x, y in ((29, 26), (36, 27), (39, 28), (27, 29), (43, 27), (34, 24), (45, 30)):
        c.dot(x, y, FIRE_L); c.dot(x + (1 if x > 33 else -1), y - 1, FIRE)
    c.box(47, 36, 55, 45, BRICK); fire(c, 51, 36, 7, 6)


@scene
def standing_army(c):
    """Rank behind rank of pointed helmets, shields and spears."""
    c.sky("sand", 44)
    for r, (y, n, x0, step, s) in enumerate(((27, 7, 1, 9, 0.8), (36, 6, 4, 10, 0.9), (47, 5, 6, 12, 1.0))):
        k = r * 0.12
        for i in range(n):
            x = x0 + i * step
            spear(c, (x + 5, y), (x + 5, y - 24 + r), mix(IRON_L, (240, 214, 160), 0.24 - k), WOOD, 0.9)
        for i in range(n):
            x = x0 + i * step
            c.group()
            c.poly([(x - 4, y + 3), (x - 4, y - 7), (x - 2, y - 9), (x + 3, y - 9), (x + 5, y - 7), (x + 5, y + 3)], (BLUE, RED, BLUE)[r])
            rows, px, py = SMALL["cone"]
            c.stamp(x - 2, y - 17, rows, {"s": SKIN, "k": INK, "h": HAIR, "b": HAIR, "m": IRON, "M": IRON_D, "L": IRON_L, "g": GOLD})
            c.done()
            round_shield(c, x + 0.6, y - 2.4, 4.8, (BRONZE, BRONZE, BRONZE)[r], BRONZE_D, RED)


@scene
def siege_craft(c):
    """A covered ram on wheels breaks the wall while archers shoot from its turret."""
    c.sky("dawn", 42)
    m = c.poly([(43, 5), (58, 5), (58, 44), (45, 44), (43, 36), (47, 33), (44, 27)], MUD); c.bricks(m, MUD, 6, 4)
    merlons(c, 43, 58, 5, MUD, 4, 2, 4)
    for x, y, s in ((40, 41, 2.4), (44, 43, 2), (41, 24, 1.4), (39, 34, 1.4), (36, 43, 1.6)):
        c.poly([(x - s, y), (x, y - s), (x + s, y - 0.4), (x + 0.4, y + s * 0.8)], MUD_D)
    c.limb([(20, 27), (42, 30.6)], 3, WOOD); c.poly([(38, 27.6), (43, 28), (46, 31), (42.4, 33.4), (38, 33)], IRON)
    m = c.poly([(3, 38), (3, 24), (8, 19), (28, 19), (34, 27), (34, 38)], LEATHER)
    for y in (24, 30):
        c.line(3, y, 33, y, dark(LEATHER, 0.4), 0.7, only=m)
    for x in (10, 18, 26):
        c.line(x, 19, x, 37, dark(LEATHER, 0.4), 0.7, only=m)
        for y in (22, 27, 34):
            c.dot(x - 4, y, OCHRE)
    c.group()
    fig(c, 17, 21, 0.8, 1, "stand", near=(1, -23), far=(10, -22), head="cone", cloth=RED, dress="tunic", metal=IRON, elbow=-1, back=lambda n, f: bow(c, f, 1, 8, n, WOOD_D))
    c.done()
    m = c.poly([(10, 23), (10, 13), (24, 13), (24, 23)], WOOD); merlons(c, 10, 25, 13, WOOD, 3, 2.4, 2.4)
    c.line(10, 17, 23, 17, WOOD_D, 0.7)
    for x in (10, 27):
        c.group(); wheel_part(c, x, 39, 5.6, 6, OCHRE, WOOD_D); c.done()
    arrow(c, (30, 9), (37, 6.4), STRAW, RED, IRON)


@scene
def royal_roads(c):
    """A king's messenger gallops past the milestone."""
    c.sky("day", 38, sun=(8, 9, 5))
    c.hills([(-2, 33), (12, 25), (26, 32), (42, 22), (58, 30)], (176, 172, 118))
    c.box(-2, 38, 58, 50, (190, 164, 96), line=None, shade=False)
    m = c.box(-2, 41, 58, 47, STONE, line=INK, shade=False); c.bricks(m, STONE, 8, 3)
    c.poly([(45, 41), (45, 20), (47, 17), (52, 17), (54, 20), (54, 41)], STONE_L)
    c.group(); c.ell(49.5, 21.4, 2, 2, GOLD, shade=False); c.done()
    m = c.box(46, 26, 53, 39, STONE_L, line=None, shade=False); cuneiform(c, m, 3, dark(STONE, 0.6))
    c.group()
    horse(c, 22, 43, 1, 1.0, (140, 78, 50), True, HAIR, RED, GOLD, group=False)
    fig(c, 20.5, 27.4, 0.86, 1, "ride", near=(7.6, -8), far=(9.4, -9), head="cone", cloth=BLUE, dress="tunic", trim=GOLD, belt=GOLD, metal=IRON, lean=10)
    c.done()
    c.poly([(16, 15), (8, 12), (3, 16), (6, 18), (3, 22), (10, 22), (15, 21)], RED)
    c.line(5, 16, 13, 15, GOLD, 0.5)


# ================================================================ Babylonians
@scene
def code_of_laws(c):
    """The law stone: the king before the sun god, the laws in rows below."""
    c.sky("dawn", 43, sun=(28, 19, 17))
    c.box(8, 42, 48, 46, STONE)
    pts = [(13, 42), (14, 12), (16, 6), (21, 2), (28, 1), (35, 2), (40, 6), (42, 12), (43, 42)]
    BAS = (92, 88, 96)
    c.poly(pts, BAS)
    c.box(16, 23.4, 40, 24.4, GOLD, line=None, shade=False)
    m = c.poly([(15, 26), (41, 26), (41.4, 41), (14.6, 41)], BAS, line=None, shade=False)
    cuneiform(c, m, 3, (212, 196, 160))
    s = {"g": (244, 214, 140), "s": (212, 196, 160), "d": (150, 138, 124), "k": INK}
    c.stamp(17, 8, ["..sss...", ".sssss..", ".sgggs..", "..sss...", "..sss.ss", ".sssss..", ".sssss..", "..sss...", "..sdss..", "..sdss..", "..sdss..", "..sdss..", ".ssdsss.", ".ssdsss."], s, False, INK)
    c.stamp(28, 7, ["..g.g...", "..ggg...", "..sss...", "..sss...", "g.sss.g.", "gsssssg.", ".s.sss.s", "ss.sss.s", ".sssss.s", ".ssddsss", "sssss.ss", "..sss.ss", "..sssdss", ".sssssss", ".ssddsss"], s, False, INK)
    c.ell(26.4, 11, 1.6, 1.6, GOLD, line=None, shade=False)
    mini(c, 4, 47, BLUE, pose=3); mini(c, 53, 47, RED, face=-1)


@scene
def ziggurat_builders(c):
    """The stepped tower grows: scaffolds, ramps and brick carriers."""
    c.sky("dawn", 43, sun=(9, 11, 6))
    for i, (x0, x1, y0, col) in enumerate(((2, 54, 33, MUD), (9, 47, 23, BRICK), (16, 40, 14, MUD))):
        m = c.box(x0, y0, x1, y0 + 11, col); c.bricks(m, col, 6, 3, 0.35, ofs=i * 2)
        for x in range(x0 + 4, x1 - 3, 7):
            c.box(x, y0 + 2, x + 2, y0 + 10, dark(col, 0.2), line=None, shade=False)
        c.box(x0, y0, x1, y0 + 1.4, light(col), line=None, shade=False)
    m = c.box(21, 8, 31, 14, BLUE); c.bricks(m, BLUE, 5, 3)
    for x in (33, 38):
        c.limb([(x, 14), (x, 3)], 1.0, WOOD_L, shade=False)
    c.limb([(31, 8), (41, 8)], 1.0, WOOD_L, shade=False); c.limb([(33, 13), (38, 8)], 1.0, WOOD_L, shade=False)
    m = c.poly([(20, 44), (26, 14), (30, 14), (36, 44)], STONE_L)
    for y in range(16, 44, 2):
        c.line(18, y, 38, y, STONE_D, 0.6, only=m)
    mini(c, 28, 43, WHITE, pose=2); mini(c, 28, 26, OCHRE, pose=2, face=-1)
    mini(c, 11, 33, RED, pose=1); mini(c, 46, 23, WHITE, pose=2, face=-1)
    for x, y in ((5, 46), (10, 46), (7.5, 43)):
        c.box(x, y - 2, x + 4.4, y, BRICK)
    c.poly([(42, 47), (44, 43), (52, 43), (54, 47)], MUD_D)


@scene
def hanging_gardens(c):
    """Terraces of trees and falling water."""
    c.sky("day", 44)
    LAP = (232, 196, 134)
    for i, (x0, y0) in enumerate(((0, 33), (12, 22), (24, 11))):
        c.box(x0, y0, 58, y0 + 12, LAP)
        for x in range(x0 + 4, 56, 9):
            c.poly([(x, y0 + 12), (x, y0 + 6), (x + 1.6, y0 + 4), (x + 3.4, y0 + 4), (x + 5, y0 + 6), (x + 5, y0 + 12)], dark(BLUE_D, 0.3), shade=False)
        c.box(x0 - 1, y0 - 1, 58, y0 + 1, STONE_L)
    tree(c, 6, 32, 15, GREEN_D); cypress(c, 17, 21, 15); tree(c, 40, 10, 12, GREEN, 5); palm(c, 30, 10, 11, 0.6, dates=False); palm(c, 51, 10, 10, 0.6, dates=False)
    for x, y, n in ((3, 34, 6), (13, 23, 5), (15, 23, 8), (25, 12, 8), (27, 12, 4), (43, 12, 7), (45, 12, 4), (54, 12, 9), (24, 34, 5), (52, 34, 6), (50, 23, 6), (11, 34, 4), (32, 23, 4)):
        for k in range(n):
            c.dot(x + (k % 3 == 1), y + k, GREEN_D if k % 2 else GREEN, 0.5)
            c.dot(x + (k % 3 == 1) - 1, y + k, GREEN, 0.0)
    for x in (22, 25, 42, 47):
        c.ell(x, 21, 2.6, 2.2, (GREEN, GREEN_D)[x % 2]); c.dot(x, 20, RED)
    c.box(35, 10, 39, 45, WATER, shade=False)                          # the fall
    for y in range(11, 45):
        c.dot(36 if y % 4 < 2 else 37, y, WATER_L, 0.4)
    water(c, 20, 45, 58, 50)
    mini(c, 12, 47, RED, pose=0)


@scene
def babylonian_math(c):
    """The square and its diagonals on a clay tablet, a hand with the stylus."""
    c.sky("room")
    c.speckle(3, (0, 0, 56, 48), dark((132, 84, 59), 0.2), 30)
    c.poly([(5, 8), (8, 4), (37, 3), (41, 7), (42, 38), (38, 43), (9, 44), (5, 40)], MUD)
    c.poly([(23.5, 9), (37, 23), (23.5, 37), (10, 23)], light(MUD, 0.3), line=dark(MUD, 0.65), shade=False)
    c.line(23, 10, 23, 36, dark(MUD, 0.65), 0.9); c.line(11, 23, 36, 23, dark(MUD, 0.65), 0.9)

    def nail(x, y):
        c.dot(x, y, INK, 1); c.dot(x + 1, y, INK, 1); c.dot(x, y + 1, INK, 1)

    def hook(x, y):
        c.dot(x + 1, y - 1, INK, 1); c.dot(x, y, INK, 1); c.dot(x + 1, y + 1, INK, 1)
    for x in (8, 11):
        hook(x, 9)
    nail(14, 8); nail(32, 7); nail(35, 7); nail(35, 10)
    for x in (15, 18):
        nail(x, 21)
    for x in (26, 29, 32):
        nail(x, 20)
    hook(26, 27); hook(29, 27); nail(32, 27); nail(9, 36); nail(12, 36); nail(9, 39); nail(12, 39); nail(33, 36); nail(36, 36)
    c.group()                                                       # the hand
    c.limb([(37, 29), (53, 10)], 1.8, STRAW, shade=False)
    c.poly([(60, 24), (52, 20), (46, 22), (44, 26), (46, 33), (52, 36), (60, 38)], SKIN)
    for i in range(3):
        c.limb([(50, 24 + i * 3.6), (45, 23.4 + i * 3.6), (42.6, 25 + i * 3.0)], [3.6, 3.2, 2.6], SKIN, shade=False)
    c.limb([(50, 22), (46, 18.6), (43.6, 20.6)], [3.6, 3.2, 2.6], SKIN_L, shade=False)
    c.done()
    c.poly([(54, 20), (60, 18), (60, 42), (54, 39)], BLUE); c.line(54, 22, 54, 37, GOLD, 0.6)


# ================================================================ Romans
@scene
def legionary_drill(c):
    """Under the centurion's eye a recruit works at the post."""
    c.sky("day", 41)
    m = c.box(-2, 24, 58, 38, WOOD, line=INK, shade=False)          # the palisade
    for x in range(0, 58, 4):
        c.poly([(x, 38), (x, 24), (x + 2, 21), (x + 4, 24), (x + 4, 38)], WOOD_L if x % 8 else WOOD, shade=False, line=dark(WOOD_D, 0.3))
    c.box(-2, 38, 58, 50, (190, 164, 96), line=None, shade=False)
    c.box(48, 13, 52, 44, WOOD_D); c.line(47, 20, 49, 22, STRAW, 0.7); c.line(47, 25, 50, 26, STRAW, 0.7)
    fig(c, 31, 45, 0.98, 1, "lunge", near=(6.4, -17), far=(7, -14), head="roman", cloth=RED, dress="plate", metal=IRON, belt=LEATHER, mid=lambda n, f: sword(c, n, (n[0] + 11, n[1] - 2), WOOD_L, 2.2, WOOD))
    scutum(c, 34, 22.6, 7, 17)
    fig(c, 9, 45, 1.02, 1, "stand", near=(8.6, -20), far=(4, -16), head="centurion", cloth=RED, dress="scale", metal=IRON_L, belt=GOLD, trim=GOLD,
        back=lambda n, f: c.poly([(5, 21), (1, 26), (0, 42), (6, 42)], RED), mid=lambda n, f: staff(c, n[0] - 3, n[1] + 9, n[0] + 1.6, n[1] - 5, WOOD_L, 1.4))


@scene
def testudo(c):
    """The tortoise: a wall and a roof of shields, arrows sticking in it."""
    c.sky("dawn", 42)
    for x in (12, 21, 30, 39):
        c.box(x, 36, x + 3, 45, SKIN, shade=False); c.box(x - 0.4, 43, x + 4.4, 45, LEATHER, shade=False)
        c.box(x + 4, 36, x + 7, 45, SKIN_D, shade=False); c.box(x + 3.6, 43, x + 8.4, 45, LEATHER, shade=False)
    c.box(7, 17, 52, 38, INK, shade=False)
    for i, x in enumerate((5, 16, 27, 38)):                         # the roof, overlapping like tiles
        c.poly([(x, 16), (x + 4, 9), (x + 15, 9), (x + 12, 16)], RED)
        c.line(x + 2, 15, x + 11, 15, GOLD, 0.6); c.line(x + 5, 10, x + 13, 10, GOLD, 0.6)
        c.ell(x + 7.6, 12.6, 1.6, 1.2, BRONZE_L, shade=False)
    for x in (7, 18, 29, 40):                                       # eyes behind the rims
        c.box(x + 2, 17, x + 9, 21, IRON, line=None, shade=False); c.box(x + 3, 19, x + 9, 21, SKIN, line=None, shade=False); c.dot(x + 6, 19, INK, 1); c.dot(x + 8, 19, INK, 1)
    for x in (6, 17, 28, 39):
        scutum(c, x, 21, 11, 18, RED)
    for x, y in ((14, 9), (37, 10), (45, 9)):
        c.limb([(x, y), (x + 4, y - 7)], 1.0, WOOD_L, shade=False); c.limb([(x + 3.2, y - 5.6), (x + 4.4, y - 8)], 2.2, CREAM, shade=False)
    for y in (24, 28):
        sword(c, (50, y + 0.5), (56, y + 0.5), IRON_L, 1.6) if y == 24 else None


@scene
def roman_concrete(c):
    """Concrete tipped onto the timber centring of a vault."""
    c.sky("day", 43)
    m = c.poly([(1, 44), (1, 20), (55, 20), (55, 44)], BRICK); c.bricks(m, BRICK, 6, 3)
    ring = c.m_ell(28, 42, 21, 21) & ~c.m_ell(28, 42, 16, 17)
    ring[43:] = False
    for y in range(20):
        ring[y] = False
    c.box(3, 14, 53, 23, (176, 172, 160)); c.speckle(6, (4, 15, 52, 22), STONE_D, 26); c.speckle(7, (4, 15, 52, 22), BRICK, 12); c.speckle(5, (4, 15, 52, 22), STONE_L, 16)
    c.shape(ring, (176, 172, 160))
    ys, xs = ring.nonzero()
    for i in range(0, len(ys), 9):
        c.dot(xs[i], ys[i], (STONE_D, BRICK, STONE_L)[i % 3])
    inner = c.m_ell(28, 42, 15.4, 16.4); inner[43:] = False
    c.shape(inner, (84, 58, 52), shade=False)
    for a in (0.5, 1.05, 1.57, 2.09, 2.64):
        c.limb([(28, 42), (28 + math.cos(a) * 14, 42 - math.sin(a) * 15)], 1.6, WOOD_L, shade=False)
    c.limb([(14, 42), (42, 42)], 2, WOOD)
    c.box(33, 11, 35, 14, WOOD_D, line=None, shade=False)

    def bucket(n, f):
        c.poly([(n[0] - 1, n[1] - 4), (n[0] + 6, n[1] - 1), (n[0] + 3.4, n[1] + 4), (n[0] - 2, n[1] + 1.6)], WOOD)
        c.poly([(n[0] + 6, n[1]), (n[0] + 8, n[1] + 4), (n[0] + 8, n[1] + 9), (n[0] + 5, n[1] + 9), (n[0] + 5, n[1] + 4)], (176, 172, 160), shade=False)
    fig(c, 15, 14, 0.42, 1, "stand", near=(3, -3)) if False else None
    mini(c, 16, 14, RED, pose=1)
    bucket((20, 8), None)
    mini(c, 45, 14, OCHRE, pose=3, face=-1); c.limb([(41, 4), (41, 14)], 1, WOOD_L, shade=False)


@scene
def aqueducts(c):
    """Two tiers of arches carry the water across the valley."""
    c.sky("day", 41, sun=(48, 8, 4))
    c.hills([(-2, 15), (6, 13), (18, 26), (34, 33), (48, 28), (58, 24)], (150, 172, 118))
    c.hills([(-2, 34), (14, 38), (30, 41), (58, 38)], (132, 146, 70))
    top = 15
    m = c.box(-2, top, 58, 27, STONE_L); c.bricks(m, STONE_L, 8, 4, 0.35)
    m = c.box(-2, 27, 58, 43, STONE); c.bricks(m, STONE, 8, 4, 0.35)
    for x in range(-1, 58, 10):
        c.poly([(x, 27), (x, 21.6), (x + 1.4, 19.4), (x + 3.5, 18.6), (x + 5.6, 19.4), (x + 7, 21.6), (x + 7, 27)], (176, 206, 194), shade=False)
    for x in (-6, 10, 26, 42):
        c.poly([(x, 44), (x, 35), (x + 2, 31.6), (x + 6, 30), (x + 10, 31.6), (x + 12, 35), (x + 12, 44)], (164, 184, 124), shade=False)
    c.box(-2, 26, 58, 28, STONE_L, shade=False)
    c.box(-2, top - 2, 58, top, WATER, shade=False)
    for x in range(1, 56, 6):
        c.line(x, top - 2, x + 2, top - 2, WATER_L, 0.5)
    c.box(-2, 43, 58, 50, (132, 146, 70), line=None, shade=False)
    m = c.poly([(20, 50), (28, 42), (36, 42), (38, 50)], WATER, shade=False)
    c.line(28, 44, 32, 44, WATER_L, 0.5); c.line(25, 46, 30, 46, WATER_L, 0.5)
    cypress(c, 7, 45, 14); goat(c, 48, 46, -1, 0.8); tree(c, 15, 45, 12, GREEN, 4.4)


# ================================================================ the civilizations: a landmark each, 96x48
@scene
def civ_wanderers(c):
    """A camp under the evening sky: hide tents, a fire, goats."""
    c.sky("dusk", 38, sun=(50, 25, 12))
    c.hills([(-2, 33), (16, 27), (32, 34), (58, 30), (78, 25), (98, 33)], (150, 78, 58))
    c.box(-2, 38, 98, 50, (150, 98, 62), line=None, shade=False)
    tent(c, 20, 42, 34, 25, OCHRE, RED); tent(c, 77, 41, 32, 22, CREAM, BLUE)
    c.limb([(43, 45), (53, 43)], 2, WOOD); c.limb([(43, 43), (53, 45)], 2, WOOD_D); fire(c, 48, 43, 11, 8)
    smoke(c, 49, 28, 5, 1, (160, 88, 70))
    fig(c, 37, 45, 0.74, 1, "sit", near=(8, -12), far=(9, -14), head="wrap", cloth=BLUE, dress="robe", trim=GOLD, plume=WHITE)
    fig(c, 60, 45, 0.76, -1, "stand", near=(8, -14), far=(7, -18), head="woman", cloth=RED, dress="robe", trim=GOLD, plume=GOLD)
    goat(c, 88, 46, -1, 0.95); goat(c, 74, 47, 1, 0.8, (120, 82, 60)); jar(c, 6, 46, 6, 8)


def tent(c, x, y, w, h, col, stripe):
    top = y - h
    for d in (-1, 1):
        c.limb([(x + d * 1, top + 3), (x - d * 3, top - 3)], 1.0, WOOD_D, shade=False)
    m = c.poly([(x - w / 2, y), (x - w * 0.2, top + h * 0.4), (x, top), (x + w * 0.2, top + h * 0.4), (x + w / 2, y)], col)
    for k in (-0.36, 0.36):
        c.line(x, top, x + w * k, y, dark(col, 0.4), 0.6, only=m)
    for t in (0.62, 0.68):
        c.line(x - w, top + h * t, x + w, top + h * t, stripe, 0.5, only=m)
    c.poly([(x - 4, y), (x - 0.4, top + h * 0.42), (x + 0.6, top + h * 0.42), (x + 4.6, y)], INK, shade=False)
    c.poly([(x + 0.6, top + h * 0.42), (x + 7, y - 2), (x + 4.6, y)], light(col), shade=False)


@scene
def civ_hittites(c):
    """Hattusa on its rock: walls climbing the hill, a gate with lions, storm mountains."""
    c.sky("day", 43)
    c.hills([(-2, 26), (12, 12), (24, 21), (40, 6), (54, 18), (72, 9), (86, 20), (98, 13)], (150, 160, 160))
    for x, y in ((40, 6), (72, 9), (12, 12)):
        c.poly([(x - 4, y + 5), (x, y), (x + 4, y + 4.4), (x + 1, y + 3.6), (x - 1, y + 5.6)], WHITE, line=None, shade=False)
    c.hills([(-2, 36), (14, 32), (26, 24), (70, 23), (84, 32), (98, 36)], (166, 148, 96))
    m = c.box(34, 14, 62, 28, MUD); merlons(c, 34, 63, 14, MUD, 4, 2, 4, True)             # the temple on top
    for x in (38, 44, 50, 56):
        c.box(x, 18, x + 3, 25, INK, shade=False)
    c.box(34, 15, 62, 16, RED, line=None, shade=False)
    for f in (-1, 1):
        x0, x1 = 48 + f * 10, 48 + f * 50
        m = c.poly([(x0, 28), (x1, 34), (x1, 50), (x0, 50)], STONE); c.bricks(m, STONE, 8, 4)
        for k in range(5):
            x = 48 + f * (24 + k * 6)
            y = 28 + (abs(x - 48) - 10) * 0.15
            c.box(x - 1.6, y - 3.4, x + 1.6, y + 0.4, STONE, shade=False)
        x = 48 + f * 35
        m = c.box(x - 6, 24, x + 6, 50, STONE_L); c.bricks(m, STONE_L, 7, 4); merlons(c, x - 6, x + 7, 24, STONE_L, 3, 1.4, 4, True)
        c.box(x - 1, 30, x + 1, 35, INK, line=None, shade=False)
        x = 48 + f * 14.4
        m = c.box(x - 6, 20, x + 6, 50, STONE_L); c.bricks(m, STONE_L, 7, 4); merlons(c, x - 6, x + 7, 20, STONE_L, 3, 1.4, 4, True)
        c.box(x - 1, 26, x + 1, 31, INK, line=None, shade=False)
    c.poly([(39, 46), (40, 34), (43, 28), (53, 28), (56, 34), (57, 46)], STONE)
    c.poly([(42, 46), (43, 35), (46, 30.4), (50, 30.4), (53, 35), (54, 46)], INK, shade=False)
    c.poly([(44, 48), (47, 38), (49, 38), (52, 48)], MUD, line=None, shade=False)
    for f in (-1, 1):
        x = 48 + f * 9
        c.group(); c.box(x - 3, 40, x + 3, 47, OCHRE); c.ell(x, 37, 4, 4, mix(OCHRE, BRICK, 0.6)); c.ell(x, 37.4, 2.4, 2.6, OCHRE, shade=False); c.done()
        c.dot(x - 1, 36, INK, 1); c.dot(x + 1, 36, INK, 1); c.dot(x, 38, INK, 1)
    c.box(-2, 46, 98, 50, (190, 164, 96), line=INK, shade=False); c.poly([(42, 50), (45, 46), (51, 46), (54, 50)], MUD, line=None, shade=False)


@scene
def civ_egyptians(c):
    """The great pyramids and the sphinx above the Nile."""
    c.sky("sand", 38, sun=(74, 11, 7))
    for x, y, w in ((74, 18, 20), (30, 3, 40)):
        c.poly([(x - w * 0.86, 39), (x, y), (x + w * 0.3, 39)], (238, 200, 128), shade=False)
        c.poly([(x, y), (x + w * 0.86, 39), (x + w * 0.3, 39)], (196, 146, 90), shade=False)
        c.poly([(x - 3.4, y + 4), (x, y), (x + 3.4, y + 4)], GOLD, shade=False)
        for k in range(1, 6):
            yy = y + (39 - y) * k / 6
            q = (yy - y) / (39 - y)
            c.line(x - w * 0.86 * q + 3, yy, x + w * 0.3 * q - 4, yy, (208, 164, 98), 0.45, step=1 if k % 2 else 2)
    c.group()                                                       # the sphinx
    c.poly([(46, 40), (48, 33), (54, 30.6), (68, 31), (72, 34), (74, 40)], OCHRE)
    c.poly([(38, 40), (38, 37.4), (50, 36.6), (50, 40)], OCHRE)
    c.poly([(44, 31), (44, 23), (46, 19.6), (52, 19.6), (55, 24), (56, 33), (48, 33)], BLUE)
    c.poly([(43, 22.6), (48, 22), (50, 24), (50, 30), (45, 31), (43.4, 29)], (232, 184, 104), shade=False)
    c.done()
    for y in (22, 25, 28, 31):
        c.line(51, y, 54, y, GOLD, 0.6)
    c.dot(45, 25, INK, 1); c.dot(46, 25, INK, 1); c.line(43, 29, 45, 29, INK, 1); c.limb([(45, 31.6), (45, 34)], 1.4, GOLD, shade=False)
    palm(c, 88, 40, 21, 1.6); palm(c, 82, 40, 14, -1.6); palm(c, 6, 40, 15, -1)
    water(c, -2, 41, 98, 50)
    c.poly([(16, 42), (20, 45.6), (38, 45.6), (43, 41), (38, 43), (21, 43)], WOOD)                   # a boat
    c.limb([(29, 43), (29, 27)], 1, WOOD_D, shade=False); c.poly([(30, 28), (39, 38), (30, 40)], WHITE); c.line(31, 34, 35, 34, RED, 0.5)
    for x in (58, 61, 64, 68):
        c.line(x, 42, x, 47, GREEN_D, 0.7); c.dot(x, 41, WOOD_D, 0.7)


@scene
def civ_assyrians(c):
    """A palace gate between winged bulls with human heads."""
    c.sky("dawn", 43)
    m = c.box(-2, 14, 98, 44, MUD); c.bricks(m, MUD, 8, 4, 0.35)
    merlons(c, 0, 98, 14, MUD, 5, 1.6, 4, True)
    c.box(-2, 16, 98, 19, BLUE, shade=False)
    for x in range(2, 96, 5):
        c.dot(x, 17, GOLD, 0.5); c.dot(x + 1, 17, GOLD, 0.5)
    for x in (30, 66):
        m = c.box(x - 7, 7, x + 7, 44, light(MUD, 0.25)); merlons(c, x - 7, x + 8, 7, light(MUD, 0.25), 4, 1, 4, True)
        c.box(x - 7, 10, x + 7, 13, BLUE, shade=False)
        for k in range(-5, 6, 3):
            c.dot(x + k, 11, GOLD, 0.5)
    c.poly([(37, 44), (37, 25), (40, 17), (45, 13), (51, 13), (56, 17), (59, 25), (59, 44)], BLUE)
    for a in range(9):
        t = math.pi * a / 8
        c.dot(48 + math.cos(t) * 9.6, 25 - math.sin(t) * 9.6, GOLD, 0.5)
    c.poly([(40, 44), (40, 26), (42.4, 20), (46, 17), (50, 17), (53.6, 20), (56, 26), (56, 44)], INK, shade=False)
    c.poly([(45, 44), (46.6, 27), (49.4, 27), (51, 44)], FIRE_L, line=None, shade=False)
    for f in (-1, 1):
        lamassu(c, 48 + f * 21, 45, f)
    for x in (5, 91):
        spear(c, (x, 45), (x, 20), IRON_L)
        fig(c, x + (3 if x < 48 else -3), 45, 0.72, 1 if x < 48 else -1, "stand", near=(-3, -17) if False else (4, -15), head="cone", cloth=RED, dress="robe", trim=GOLD, metal=IRON, belt=GOLD)
    c.box(-2, 45, 98, 50, STONE, shade=False)


def lamassu(c, x, y, f):
    """A winged bull with a crowned, bearded head, looking to the side f."""
    def P(a, b):
        return x + a * f, y + b
    S = (222, 206, 172)
    c.group()
    for a, b in ((-8, -9), (-5, -10), (4, -10), (7, -9)):
        c.limb([P(a, -11), P(b + 9 + a if False else a, 0 - 1)], [3.4, 2.4], S if a in (-8, 7) else dark(S, 0.2), shade=False)
    c.limb([P(-9.6, -15), P(-11.4, -6)], 1.4, dark(S, 0.35), shade=False)
    c.poly([P(-10, -16), P(4, -17.6), P(9, -19), P(9.6, -10), P(6, -7.4), P(-8, -8)], S)
    c.poly([P(5, -17), P(-1, -27), P(-10, -30), P(-12, -26), P(-9, -20), P(-3, -14.4), P(4, -13)], BLUE)
    c.poly([P(4.6, -17), P(5, -23), P(10, -23), P(10.8, -17), P(9.4, -14), P(6, -14)], HAIR_L)
    c.poly([P(6, -28), P(10.6, -28), P(11.6, -23.4), P(10.4, -21), P(6.6, -21)], SKIN_L, shade=False)
    c.poly([P(4.6, -31.6), P(10.6, -31.6), P(10.8, -27), P(4.6, -27)], GOLD)
    c.limb([P(5, -27), P(5, -20)], 2, HAIR_L, shade=False)
    c.done()
    for k in range(4):
        c.line(*P(-10 + k * 2.4, -27 + k * 1.2), *P(-4 + k * 2, -18.4 + k), CREAM, 0.6)
    c.dot(*P(9.4, -25), INK, 1)


@scene
def civ_babylonians(c):
    """The blue gate of Babylon, the stepped tower behind it."""
    c.sky("dawn", 43, sun=(82, 11, 6))
    for i, (x0, x1, y0) in enumerate(((2, 40, 25), (6, 36, 18), (10, 32, 12), (14, 28, 7), (17, 25, 2))):
        m = c.box(x0, y0, x1, y0 + 9, (BRICK, MUD, BRICK, MUD, BLUE)[i]); c.box(x0, y0, x1, y0 + 1, light((BRICK, MUD, BRICK, MUD, BLUE)[i]), line=None, shade=False)
        for x in range(x0 + 3, x1 - 2, 5):
            c.line(x, y0 + 2, x, y0 + 6, dark((BRICK, MUD, BRICK, MUD, BLUE)[i], 0.3), 0.5)
    m = c.poly([(18, 34), (20, 7), (22, 7), (24, 34)], CREAM)
    for y in range(9, 34, 2):
        c.line(17, y, 25, y, STONE_D, 0.5, only=m)
    palm(c, 90, 34, 15, 1.2)
    BL = (44, 96, 160)
    m = c.box(-2, 31, 98, 46, BL); c.bricks(m, BL, 6, 3, 0.3); merlons(c, 0, 98, 31, BL, 4, 2, 4, True)
    c.box(-2, 41, 98, 42, GOLD, line=None, shade=False)
    for x0 in (39, 63):
        m = c.box(x0, 11, x0 + 13, 46, BL); c.bricks(m, BL, 6, 3, 0.3); merlons(c, x0 - 0.6, x0 + 14, 11, BL, 4, 0.8, 4, True)
        c.box(x0, 13, x0 + 13, 14.4, GOLD, line=None, shade=False); c.box(x0, 42, x0 + 13, 43, GOLD, line=None, shade=False)
        for y, k in ((18, 1), (26, -1), (34, 1)):
            beast(c, x0 + 6.5, y, k)
    m = c.box(52, 16, 63, 46, BL); merlons(c, 51.4, 64, 16, BL, 3, 1.4, 3, True)
    c.poly([(53, 46), (53, 28), (55, 23), (60, 23), (62, 28), (62, 46)], GOLD, shade=False)
    c.poly([(54.4, 46), (54.4, 28.6), (56, 25), (59, 25), (60.6, 28.6), (60.6, 46)], INK, shade=False)
    c.poly([(56.6, 46), (57.4, 32), (58, 32), (59, 46)], FIRE_L, line=None, shade=False)
    for x, k in ((8, 1), (20, 1), (31, 1), (84, -1), (93, -1)):
        beast(c, x, 36, k)
    c.box(-2, 46, 98, 50, STONE_L, shade=False)
    mini(c, 48, 47, RED); mini(c, 72, 47, WHITE, face=-1, pose=2)


def beast(c, x, y, f):
    """One of the striding animals in glazed brick."""
    c.stamp(x - 4, y - 1, ["......gg", "g...gggw", ".gggggg.", ".gggggg.", ".g.g.g.g"], {"g": GOLD, "w": WHITE}, f < 0)


@scene
def civ_romans(c):
    """The forum: a temple, a triumphal column and the great amphitheatre."""
    c.sky("day", 43, sun=(8, 9, 4))
    c.hills([(-2, 34), (20, 29), (44, 32), (70, 28), (98, 33)], (160, 178, 124))
    T = (232, 204, 158)
    m = c.poly([(52, 44), (52, 16), (56, 13), (66, 11), (82, 10), (98, 11), (98, 44)], T)            # the amphitheatre
    for r, (y, h) in enumerate(((16, 7), (25, 7), (34, 9))):
        for k, x in enumerate((54, 60, 67, 74.6, 82.4, 90)):
            w = (3.4, 4.4, 5, 5.4, 5.4, 5.4)[k]
            c.poly([(x, y + h), (x, y + 2), (x + w * 0.3, y), (x + w * 0.7, y), (x + w, y + 2), (x + w, y + h)], (92, 58, 48), shade=False, line=dark(T, 0.5))
        c.line(52, y + h + 1, 95, y + h + 1, dark(T, 0.45), 0.7)
    c.box(44, 14, 48, 44, STONE_L)                                   # the column
    for k in range(5):
        c.line(44, 19 + k * 5, 47, 17 + k * 5, STONE_D, 0.6)
    c.box(43, 12, 49, 14, STONE_L); c.box(42, 40, 50, 45, STONE_L); c.group(); c.poly([(46, 4), (48, 8), (47, 12), (45, 12), (44, 8)], GOLD); c.done()
    c.poly([(1, 19), (20, 8), (39, 19)], WHITE); c.poly([(8, 17.6), (20, 11), (32, 17.6)], RED, line=dark(WHITE, 0.4), shade=False)
    c.ell(20, 15, 1.6, 1.6, GOLD, line=None, shade=False)
    c.box(1, 19, 39, 22, WHITE); c.box(4, 22, 36, 40, (150, 84, 60), shade=False)
    c.box(17, 26, 23, 40, INK, shade=False)
    for x in (3.4, 10, 25.6, 32.4):
        c.box(x, 24, x + 4, 39, WHITE); c.line(x + 1, 25, x + 1, 38, STONE, 0.4); c.box(x - 0.6, 22.6, x + 4.6, 24, GOLD, shade=False)
    for i in range(3):
        c.box(2 - i, 39 + i * 2, 38 + i, 41 + i * 2, STONE_L, line=dark(STONE, 0.5), shade=False)
    c.box(-2, 45, 98, 50, STONE, shade=False)
    cypress(c, 52, 45, 15); mini(c, 26, 47, RED); mini(c, 34, 47, WHITE, face=-1, pose=3); mini(c, 62, 47, WHITE); cypress(c, 93, 46, 17)


# ================================================================
def ids():
    techs = json.load(open(os.path.join(CORE, "techs.json"), encoding="utf-8"))
    civs = json.load(open(os.path.join(CORE, "civs.json"), encoding="utf-8"))
    return [t for t in techs if not t.startswith("_")] + ["civ_" + k for k in civs if not k.startswith("_")]


def up(im):
    return im.resize((im.width * PX, im.height * PX), Image.NEAREST)


def main():
    want = sys.argv[1:]
    names = [n for n in ids() if not want or n in want]
    missing = [n for n in names if n not in SCENES]
    if missing:
        sys.exit("no scene drawn for: " + ", ".join(missing))
    os.makedirs(OUT, exist_ok=True)
    done = []
    for n in names:
        c = Card(96 if n.startswith("civ_") else 56, 48)
        SCENES[n](c)
        a, b = c.painted(), c.relief()
        up(a).save(os.path.join(OUT, n + ".png"), optimize=True)
        up(b).save(os.path.join(OUT, n + "_relief.png"), optimize=True)
        done.append((a, b))
    if os.environ.get("SHEET"):
        k, cols = int(os.environ.get("ZOOM", "3")), int(os.environ.get("COLS", "5"))
        w = max(a.width for a, _ in done)
        rows = (len(done) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * (w + 3) * k, rows * 101 * k), (44, 32, 28))
        for i, (a, b) in enumerate(done):
            x, y = (i % cols) * (w + 3) * k, (i // cols) * 101 * k
            sheet.paste(a.resize((a.width * k, 48 * k), Image.NEAREST), (x, y))
            sheet.paste(b.resize((b.width * k, 48 * k), Image.NEAREST), (x, y + 49 * k))
        sheet.save(os.environ["SHEET"])
    print("cards: %d pictures in two versions" % len(done))


if __name__ == "__main__":
    main()
