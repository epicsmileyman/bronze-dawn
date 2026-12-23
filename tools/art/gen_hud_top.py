"""The stone ring round the food in the middle of the resource bar, ui/hud_dial.png, drawn at 1 art pixel = 2 screen
pixels (docs/UI_STYLE.md). The coloured ring that shows how long the food lasts is drawn into its groove by
scripts/ui/hud_dial.gd.
Run: python3 tools/art/gen_hud_top.py
"""
import math
import os
import random
from PIL import Image

UI = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites", "ui")
INK = (30, 22, 18)
STONE = [(214, 186, 142), (200, 170, 126), (186, 156, 114)]
STONE_L = (238, 216, 176)
STONE_D = (142, 112, 80)
BRONZE = (196, 132, 60)
BRONZE_L = (246, 202, 116)
BRONZE_D = (118, 72, 34)
GROOVE = (24, 18, 16)
UMBER = (52, 41, 36)
UMBER_D = (40, 31, 28)

# (scripts/ui/hud_dial.gd uses the same radii: OUTER is half the picture, the groove lies between GROOVE_IN and GROOVE_OUT)
SIZE = 58
OUTER, GROOVE_OUT, GROOVE_IN = 29.0, 24.0, 20.5


def save(img, name):
    img.resize((img.width * 2, img.height * 2), Image.NEAREST).save(os.path.join(UI, name + ".png"))


def dial():
    rnd = random.Random(11)
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    px = img.load()
    c = (SIZE - 1) / 2.0
    n = 15                                   # blocks in the ring, not all as long
    cuts = [(i + rnd.uniform(-0.16, 0.16)) * math.tau / n for i in range(n)]
    tones = [rnd.randrange(3) for _ in range(n)]
    for y in range(SIZE):
        for x in range(SIZE):
            dx, dy = x - c, y - c
            r = math.hypot(dx, dy)
            if r > OUTER:
                continue
            light = -(dx + dy) / max(r, 0.1) / math.sqrt(2)          # +1 at the top left
            if r > OUTER - 1:
                col = INK
            elif r > GROOVE_OUT + 1:
                ang = math.atan2(dy, dx) % math.tau
                k = max([i for i in range(n) if cuts[i] <= ang], default=n - 1)
                near = min(abs((ang - a + math.pi) % math.tau - math.pi) for a in cuts) * r
                col = STONE[tones[k]]
                if near < 0.55:
                    col = STONE_D
                elif r > OUTER - 2:
                    col = STONE_L if light > 0.1 else STONE_D
                elif r < GROOVE_OUT + 2:
                    col = STONE_D if light > 0.1 else STONE_L
                elif rnd.random() < 0.07:
                    col = STONE_D
            elif r > GROOVE_OUT:
                col = INK
            elif r > GROOVE_IN:
                col = GROOVE
            elif r > GROOVE_IN - 1:
                col = BRONZE_L if light > 0.55 else (BRONZE if light > -0.4 else BRONZE_D)
            elif r > GROOVE_IN - 2:
                col = INK
            else:
                col = UMBER_D if light > 0.2 and r > GROOVE_IN - 4 else UMBER
            px[x, y] = col + (255,)
    # bronze pins
    for a in (45, 135, 225, 315):
        bx = round(c + math.cos(math.radians(a)) * 26.3 - 0.5)
        by = round(c + math.sin(math.radians(a)) * 26.3 - 0.5)
        for (ox, oy, col) in ((0, 0, BRONZE_L), (1, 0, BRONZE), (0, 1, BRONZE), (1, 1, BRONZE_D)):
            px[bx + ox, by + oy] = col + (255,)
    save(img, "hud_dial")


if __name__ == "__main__":
    dial()
    print("food dial done")
