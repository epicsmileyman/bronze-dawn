"""Command icons that aren't tied to one building.
  cmd_demolish.png   a mallet over a broken brick wall (Demolish)
Run: python3 tools/art/gen_cmd_icons.py
"""
import os
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites", "icons")
BRICK = (178, 92, 60)
BRICK_D = (128, 62, 40)
MORTAR = (96, 70, 52)
WOOD = (172, 128, 80)
WOOD_D = (110, 76, 46)
HEAD = (196, 150, 70)          # bronze
HEAD_D = (136, 98, 44)
OUT = (40, 28, 20)


def outline(img):
    px = img.load()
    w, h = img.size
    solid = {(x, y) for y in range(h) for x in range(w) if px[x, y][3] == 255}
    for (x, y) in list(solid):
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in solid:
                px[nx, ny] = OUT + (255,)


def demolish():
    s = 56
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # what's left of a wall: a stepped, broken top, and loose bricks fallen in front
    rows = [(40, 6, 46), (34, 6, 38), (28, 6, 26), (22, 6, 16)]        # (y, x0, x1)
    for i, (y, x0, x1) in enumerate(rows):
        d.rectangle([x0, y, x1, y + 5], fill=MORTAR)
        off = 0 if i % 2 == 0 else 5
        x = x0 + off - (5 if off else 0)
        while x < x1:
            d.rectangle([max(x, x0) + 1, y + 1, min(x + 9, x1) - 1, y + 4], fill=BRICK if (x // 10 + i) % 3 else BRICK_D)
            x += 10
    for (x, y, a) in [(44, 48, 0), (34, 49, 1), (49, 42, 1)]:
        if a:
            d.polygon([(x, y), (x + 6, y - 2), (x + 7, y + 2), (x + 1, y + 4)], fill=BRICK_D)
        else:
            d.rectangle([x, y, x + 7, y + 3], fill=BRICK)
    # the mallet, swung in from the top right
    d.line([(26, 30), (46, 10)], fill=WOOD_D, width=5)
    d.line([(26, 30), (46, 10)], fill=WOOD, width=3)
    d.polygon([(34, 4), (44, 0), (52, 14), (42, 18)], fill=HEAD_D)
    d.polygon([(36, 5), (43, 2), (50, 13), (43, 16)], fill=HEAD)
    outline(img)
    return img


if __name__ == "__main__":
    demolish().save(os.path.join(ROOT, "cmd_demolish.png"))
    print("command icons done")
