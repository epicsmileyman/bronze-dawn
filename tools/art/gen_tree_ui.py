"""The bare tablets of the upgrade cards (scripts/ui/upgrade_card.gd) and our sun emblem for researched things.
Pictures at one pixel per art pixel; the game doubles them where there is room.

  sprites/ui/card_clay.png   56x48  a blank clay tablet: stands in for a relief picture that isn't there
  sprites/ui/card_done.png   56x48  the dawn sky: stands in for a coloured picture that isn't there
  sprites/ui/card_sun.png    17x12  the emblem: a sun rising over the horizon

Run: python3 tools/art/gen_tree_ui.py
"""
import math
import os
import random
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites", "ui")
W, H = 56, 48


def clay():
    rnd = random.Random(11)
    im = Image.new("RGBA", (W, H))
    px = im.load()
    lumps = [(rnd.uniform(0, W), rnd.uniform(0, H), rnd.uniform(6, 14), rnd.choice([-1, 1])) for _ in range(14)]
    tones = [(178, 138, 92), (190, 150, 102), (201, 162, 112), (210, 173, 122), (219, 184, 134)]
    for y in range(H):
        for x in range(W):
            v = 2.2 - (x + y) / (W + H) * 0.9          # light from the top left
            for lx, ly, r, s in lumps:
                d = math.hypot(x - lx, (y - ly) * 1.3)
                if d < r:
                    v += 0.55 * s * (1 - d / r)
            v += 0.25 if (x + y) % 2 else -0.05          # (a coarse dither, like the other sheets)
            px[x, y] = tones[max(0, min(4, int(v + 0.5)))] + (255,)
    for _ in range(26):                                  # grit and straw marks
        x, y = rnd.randrange(3, W - 4), rnd.randrange(3, H - 3)
        px[x, y] = (156, 116, 76, 255)
        if rnd.random() < 0.5:
            px[x + 1, y] = (156, 116, 76, 255)
            px[x, y - 1] = (228, 196, 148, 255)
    return rim(im, (234, 204, 158), (146, 106, 70))


def rim(im, light, dark):
    px = im.load()
    for x in range(W):
        px[x, 0] = light + (255,)
        px[x, H - 1] = dark + (255,)
    for y in range(H):
        px[0, y] = light + (255,)
        px[W - 1, y] = dark + (255,)
    return im


def dawn():
    im = Image.new("RGBA", (W, H))
    px = im.load()
    sky = [(58, 74, 112), (82, 92, 126), (124, 108, 128), (176, 124, 110), (222, 156, 98), (244, 194, 120)]
    ground = [(150, 104, 66), (128, 88, 58), (106, 72, 50)]
    horizon = 35
    for y in range(H):
        for x in range(W):
            if y < horizon:
                f = y / horizon * (len(sky) - 1) + (0.5 if (x + y) % 2 else 0.0)
                px[x, y] = sky[min(len(sky) - 1, int(f))] + (255,)
            else:
                f = (y - horizon) / (H - horizon) * (len(ground) - 1) + (0.5 if (x + y) % 2 else 0.0)
                px[x, y] = ground[min(len(ground) - 1, int(f))] + (255,)
    return rim(im, (250, 220, 160), (74, 50, 38))


SUN = [
    "........y........",
    "...y....y....y...",
    "....y.......y....",
    "......ooooo......",
    ".y...oyyyyyo...y.",
    "..y.oywwyyyyo.y..",
    "....oywyyyyyo....",
    "yy.oywyyyyyyyo.yy",
    "...oyyyyyyyyyo...",
    "ddddddddddddddddd",
    "..ddddddddddddd..",
    "....ddddddddd....",
]


def sun():
    ink = {"y": (252, 206, 92), "w": (255, 244, 196), "o": (214, 132, 44), "d": (74, 48, 24)}
    im = Image.new("RGBA", (len(SUN[0]), len(SUN)))
    for y, row in enumerate(SUN):
        for x, c in enumerate(row):
            if c in ink:
                im.putpixel((x, y), ink[c] + (255,))
    return im


if __name__ == "__main__":
    clay().save(os.path.join(OUT, "card_clay.png"))
    dawn().save(os.path.join(OUT, "card_done.png"))
    sun().save(os.path.join(OUT, "card_sun.png"))
