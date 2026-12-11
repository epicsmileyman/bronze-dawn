"""The spawn point (rally flag): a mouse cursor, the flag drawn on the map, and the button icon.

Magenta cloth is repainted in the player's colour by the game.  Run: python3 tools/art/gen_flag.py
"""
import os
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites")
OUTLINE = (40, 24, 14, 255)
WOOD = (150, 100, 58, 255); WOOD_L = (190, 136, 84, 255); WOOD_D = (104, 66, 36, 255)
BRZ = (214, 150, 64, 255); BRZ_L = (250, 206, 120, 255)
MAG = (255, 0, 255, 255); MAG_D = (190, 0, 190, 255); MAG_L = (255, 120, 255, 255)
CLOTH = (196, 58, 40, 255); CLOTH_D = (140, 36, 26, 255); CLOTH_L = (232, 104, 70, 255)
STONE = (150, 144, 134, 255); STONE_L = (196, 190, 178, 255); STONE_D = (100, 96, 88, 255)


def outline(img):
    """Dark 1-pixel border around everything, so it shows on any ground."""
    w, h = img.size
    src = img.copy()
    px = src.load()
    out = img.load()
    for y in range(h):
        for x in range(w):
            if px[x, y][3] != 0:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and px[nx, ny][3] != 0:
                    out[x, y] = OUTLINE
                    break
    return img


def banner(d, x0, y0, w, h, base, dark, light):
    """A cloth hanging from the pole at (x0, y0), w x h, with a swallowtail and a fold."""
    pts = [(x0, y0), (x0 + w, y0 + 1), (x0 + w - 2, y0 + h // 2), (x0 + w, y0 + h - 1), (x0, y0 + h)]
    d.polygon(pts, fill=base)
    d.line([(x0, y0), (x0 + w, y0 + 1)], fill=light)
    d.line([(x0 + w // 2, y0 + 1), (x0 + w // 2, y0 + h - 1)], fill=dark)


def cursor():
    """16x16, the click point is the foot of the pole (bottom left)."""
    img = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.line([(2, 15), (2, 1)], fill=WOOD)
    d.line([(3, 14), (3, 2)], fill=WOOD_L)
    d.point([(2, 0), (3, 0)], fill=BRZ_L)
    banner(d, 4, 1, 10, 8, CLOTH, CLOTH_D, CLOTH_L)
    return outline(img)


def world_flag():
    """The flag stuck in the ground on the map: 16x30, the pole's foot at (4, 28)."""
    img = Image.new("RGBA", (16, 30), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # a little cairn of stones holding the pole
    d.ellipse([1, 25, 8, 29], fill=STONE)
    d.point([(3, 26), (5, 26)], fill=STONE_L)
    d.point([(2, 28), (7, 28)], fill=STONE_D)
    d.line([(4, 27), (4, 2)], fill=WOOD)
    d.line([(5, 26), (5, 3)], fill=WOOD_D)
    d.point([(4, 1), (5, 1)], fill=BRZ_L)
    d.point([(4, 2)], fill=BRZ)
    banner(d, 6, 3, 8, 9, MAG, MAG_D, MAG_L)
    return outline(img)


def icon():
    """56x56 button icon, drawn at 28x28 and doubled like the other icons."""
    S = 28
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # sky to grass, like the building icons
    for y in range(S):
        t = y / S
        d.line([(0, y), (S, y)], fill=(int(150 + 40 * t), int(196 + 10 * t), int(226 - 30 * t), 255))
    d.rectangle([0, 20, S, S], fill=(108, 150, 70, 255))
    d.line([(0, 20), (S, 20)], fill=(140, 180, 90, 255))
    # a dotted path walking up to the flag
    for x, y in ((2, 25), (5, 24), (8, 24), (11, 23)):
        d.point([(x, y), (x + 1, y)], fill=(222, 206, 150, 255))
    # the flag
    d.ellipse([10, 19, 17, 23], fill=STONE)
    d.point([(12, 20)], fill=STONE_L)
    d.line([(13, 21), (13, 4)], fill=WOOD)
    d.line([(14, 20), (14, 5)], fill=WOOD_D)
    d.point([(13, 3), (14, 3)], fill=BRZ_L)
    banner(d, 15, 5, 9, 9, MAG, MAG_D, MAG_L)
    img = outline(img)
    # frame
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, S - 1, S - 1], outline=OUTLINE)
    return img.resize((S * 2, S * 2), Image.NEAREST)


if __name__ == "__main__":
    cursor().save(os.path.join(ROOT, "ui", "cursors", "flag.png"))
    world_flag().save(os.path.join(ROOT, "ui", "rally_flag.png"))
    icon().save(os.path.join(ROOT, "icons", "spawn_point.png"))
    # a preview sheet
    sheet = Image.new("RGBA", (300, 130), (90, 120, 70, 255))
    sheet.paste(cursor().resize((64, 64), Image.NEAREST), (4, 4), cursor().resize((64, 64), Image.NEAREST))
    wf = world_flag().resize((64, 120), Image.NEAREST)
    sheet.paste(wf, (80, 4), wf)
    ic = icon().resize((112, 112), Image.NEAREST)
    sheet.paste(ic, (170, 4), ic)
    sheet.save("/tmp/flag_sheet.png")
    print("ok")
