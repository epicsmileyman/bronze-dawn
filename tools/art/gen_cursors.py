"""Mouse cursors shown when your villagers or soldiers can act on what's under the mouse.

Each is 16x16 art pixels with the working end at the top-left (that's the click point).
The game scales them up with the UI scale.  Run: python3 tools/art/gen_cursors.py
"""
import os
from PIL import Image, ImageDraw

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites", "ui", "cursors")
S = 16
OUTLINE = (40, 24, 14, 255)
WOOD = (150, 100, 58, 255); WOOD_L = (190, 136, 84, 255)
BRZ = (214, 150, 64, 255); BRZ_L = (250, 206, 120, 255); BRZ_D = (150, 98, 38, 255)
STONE = (176, 170, 160, 255); STONE_L = (226, 222, 212, 255); STONE_D = (120, 114, 106, 255)
GREEN = (120, 170, 70, 255)


def canvas():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def handle(d, a, b, light=True):
    d.line([a, b], fill=WOOD, width=1)
    if light:
        # a lighter pixel line next to the handle reads as roundness
        d.line([(a[0] + 1, a[1]), (b[0] + 1, b[1])], fill=WOOD_L, width=1)


def outline(img):
    """Dark 1-pixel border around everything, so the cursor shows on any ground."""
    src = img.copy()
    px = src.load()
    out = img.load()
    for y in range(S):
        for x in range(S):
            if px[x, y][3] != 0:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < S and 0 <= ny < S and px[nx, ny][3] != 0:
                    out[x, y] = OUTLINE
                    break
    return img


def axe():
    img, d = canvas()
    handle(d, (13, 14), (3, 4))
    # blade sticks out to one side of the handle, cutting edge facing up-right
    d.polygon([(4, 6), (7, 9), (11, 5), (11, 3), (8, 1), (6, 1)], fill=BRZ)
    d.line([(8, 1), (11, 3)], fill=BRZ_L)
    d.line([(11, 3), (11, 5)], fill=BRZ_L)
    d.line([(5, 7), (6, 8)], fill=BRZ_D)
    return outline(img)


def pickaxe():
    img, d = canvas()
    handle(d, (13, 14), (6, 7))
    d.line([(1, 7), (3, 4), (6, 2), (9, 1)], fill=STONE, width=2)
    d.line([(1, 8), (1, 7)], fill=STONE_L)
    d.point([(10, 1), (11, 1)], fill=STONE_L)
    d.point([(5, 4), (6, 5)], fill=STONE_D)
    return outline(img)


def shovel():
    img, d = canvas()
    handle(d, (13, 14), (6, 7))
    d.line([(13, 14), (14, 13)], fill=WOOD_L)
    d.polygon([(1, 1), (5, 2), (7, 5), (5, 7), (2, 5)], fill=STONE)
    d.line([(1, 1), (5, 2)], fill=STONE_L)
    d.line([(1, 1), (2, 5)], fill=STONE_L)
    d.point([(5, 5)], fill=STONE_D)
    return outline(img)


def sickle():
    img, d = canvas()
    handle(d, (14, 14), (10, 10))
    # a curved blade that hooks round from the handle
    d.arc([1, 1, 11, 11], 180, 50, fill=BRZ, width=2)
    d.arc([2, 2, 10, 10], 200, 330, fill=BRZ_L, width=1)
    return outline(img)


def spear():
    img, d = canvas()
    handle(d, (14, 14), (4, 4))
    d.polygon([(0, 0), (5, 2), (4, 4), (2, 5)], fill=BRZ)
    d.line([(0, 0), (5, 2)], fill=BRZ_L)
    d.point([(5, 6), (6, 5)], fill=(200, 60, 50, 255))   # binding
    return outline(img)


def sword():
    img, d = canvas()
    d.line([(1, 1), (9, 9)], fill=STONE_L, width=1)
    d.line([(2, 1), (10, 9)], fill=STONE, width=1)
    d.line([(1, 2), (9, 10)], fill=STONE_D, width=1)
    d.line([(8, 12), (12, 8)], fill=BRZ, width=1)
    d.line([(7, 12), (12, 7)], fill=BRZ_L, width=1)
    d.line([(11, 11), (13, 13)], fill=WOOD, width=1)
    d.point([(14, 14)], fill=BRZ)
    return outline(img)


def hammer():
    img, d = canvas()
    handle(d, (13, 14), (5, 6))
    # a chunky head across the end of the handle
    d.polygon([(0, 7), (6, 1), (9, 4), (3, 10)], fill=STONE)
    d.line([(0, 7), (6, 1)], fill=STONE_L)
    d.line([(3, 10), (9, 4)], fill=STONE_D)
    d.line([(2, 6), (5, 3)], fill=BRZ)   # bronze band
    return outline(img)


def drop():
    """Carrying a load to a storehouse: a basket."""
    img, d = canvas()
    d.polygon([(2, 6), (12, 6), (11, 13), (3, 13)], fill=WOOD)
    for x in range(3, 12, 2):
        d.line([(x, 7), (x, 12)], fill=WOOD_L)
    d.arc([3, 1, 11, 10], 180, 360, fill=WOOD_L, width=1)
    d.point([(5, 5), (8, 5), (6, 4)], fill=GREEN)
    d.point([(1, 1)], fill=BRZ_L)   # the click point marker
    return outline(img)


if __name__ == "__main__":
    os.makedirs(OUT_DIR, exist_ok=True)
    sheet = Image.new("RGBA", (7 * 18 * 6, 18 * 6), (90, 120, 60, 255))
    for i, (name, fn) in enumerate([("axe", axe), ("pickaxe", pickaxe), ("shovel", shovel), ("sickle", sickle),
                                    ("spear", spear), ("sword", sword), ("hammer", hammer)]):
        img = fn()
        img.save(os.path.join(OUT_DIR, name + ".png"))
        sheet.alpha_composite(img.resize((S * 6, S * 6), Image.NEAREST), (i * 18 * 6 + 6, 6))
        print("wrote", name)
    sheet.save("/tmp/cursor_sheet.png")
