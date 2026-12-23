"""Pictures for the top of the match screen (docs/UI_STYLE.md), drawn at 1 art pixel = 2 screen pixels:
  ui/hud_dial.png       the stone ring round the food in the middle of the resource bar (the ring that shows how
                        long the food lasts is drawn into its groove by scripts/ui/hud_dial.gd)
  ui/hud_people.png     a tiny villager: how many gather something
  ui/hud_soldier.png    a tiny helmet: how many soldiers
  ui/hud_menu.png hud_score.png hud_map.png hud_note.png   icons for the small tablet buttons, pressed into the clay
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
PRESSED = (74, 46, 30)            # an icon pressed into clay, and the light on its lower edge
PRESSED_L = (244, 216, 168)

# (scripts/ui/hud_dial.gd uses the same radii: OUTER is half the picture, the groove lies between GROOVE_IN and GROOVE_OUT)
SIZE = 54
OUTER, GROOVE_OUT, GROOVE_IN = 27.0, 22.0, 18.5


def save(img, name):
    img.resize((img.width * 2, img.height * 2), Image.NEAREST).save(os.path.join(UI, name + ".png"))


def dial():
    rnd = random.Random(11)
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    px = img.load()
    c = (SIZE - 1) / 2.0
    n = 14                                   # blocks in the ring, not all as long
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
        bx = round(c + math.cos(math.radians(a)) * 24.3 - 0.5)
        by = round(c + math.sin(math.radians(a)) * 24.3 - 0.5)
        for (ox, oy, col) in ((0, 0, BRONZE_L), (1, 0, BRONZE), (0, 1, BRONZE), (1, 1, BRONZE_D)):
            px[bx + ox, by + oy] = col + (255,)
    save(img, "hud_dial")


def from_rows(rows, colours):
    img = Image.new("RGBA", (max(map(len, rows)), len(rows)), (0, 0, 0, 0))
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch in colours:
                img.putpixel((x, y), colours[ch] + (255,))
    return img


def pressed(rows, name):
    """The icon in dark brown, with a light edge under and right of it."""
    w, h = max(map(len, rows)) + 1, len(rows) + 1
    on = {(x, y) for y, r in enumerate(rows) for x, ch in enumerate(r) if ch == "#"}
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for (x, y) in on:
        if (x + 1, y + 1) not in on:
            img.putpixel((x + 1, y + 1), PRESSED_L + (255,))
    for (x, y) in on:
        img.putpixel((x, y), PRESSED + (255,))
    save(img, name)


def small():
    cloth = {"h": (92, 58, 36), "s": (222, 168, 118), "c": (222, 206, 168), "d": (164, 142, 106), "i": INK}
    from_rows(["..ii..",
               ".ihhi.",
               ".issi.",
               "iccdi.",
               "iccddi",
               "iccddi",
               ".iiii."], cloth).save(os.path.join(UI, "hud_people.png"))
    from_rows(["..ii...",
               ".irri..",
               "ibbbbi.",
               "ibBbbdi",
               "ibiiidi",
               "ibi.idi",
               ".i...i."], {"b": BRONZE, "B": BRONZE_L, "d": BRONZE_D, "r": (190, 58, 44), "i": INK}).save(os.path.join(UI, "hud_soldier.png"))


def buttons():
    pressed(["###########",
             "###########",
             "...........",
             "...........",
             "###########",
             "###########",
             "...........",
             "...........",
             "###########",
             "###########"], "hud_menu")
    # a wreath-less cup would say "won": three columns of different height, the middle one the best
    pressed(["....###....",
             "....###....",
             "....###....",
             "###.###....",
             "###.###....",
             "###.###.###",
             "###.###.###",
             "###.###.###",
             "...........",
             "###########"], "hud_score")
    # the map: a diamond with a river through it
    pressed([".....#.....",
             "...##.##...",
             "..##...##..",
             ".##.#...##.",
             "##..##...##",
             "#....##...#",
             "##....##.##",
             ".##....###.",
             "..##...##..",
             "...##.##...",
             ".....#....."], "hud_map")
    # a beetle: something is wrong here
    pressed(["..#.....#..",
             "...#...#...",
             "#...###...#",
             ".#.#####.#.",
             "..###.###..",
             "#.###.###.#",
             ".####.####.",
             "..###.###..",
             ".#.##.##.#.",
             "#...#.#...#"], "hud_note")


if __name__ == "__main__":
    dial()
    small()
    buttons()
    print("top bar pictures done")
