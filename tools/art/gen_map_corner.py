"""The stone corner the small map is set into (sprites/ui/map_corner.png), and the pressed-in signs of its tablets
and of the windows' close button (sprites/ui/sign_*.png). Our own drawing: sandstone blocks laid in courses, a rim of
wedge-cut blocks round the diamond, bronze pins.

The places are fixed (scripts/ui/map_corner.gd counts on them, in screen pixels): the picture is 278x144, the map's
diamond is 256x128 at (8, 10); the lower left and lower right corners have room for tablets.
Run: python3 tools/art/gen_map_corner.py
"""
import os
import random
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites", "ui")
PX = 2
W, H = 139, 72                  # in art pixels
MX, MY, MW, MH = 4, 5, 128, 64  # the diamond
RIM = 7.0                       # how thick the rim stands round it
rnd = random.Random(23)

SAND = [(206, 178, 134), (196, 166, 122), (214, 188, 146), (188, 158, 116), (202, 170, 128)]
LIGHT = 26
MORTAR = (92, 70, 50)
INK = (40, 28, 22)
BRONZE = (196, 140, 62); BRONZE_L = (240, 200, 116); BRONZE_D = (120, 78, 36)


def tint(c, d):
    return tuple(max(0, min(255, v + d)) for v in c)


def save(img, name):
    img.resize((img.width * PX, img.height * PX), Image.NEAREST).save(os.path.join(OUT, name + ".png"))


def out_of_map(x, y):
    """How far (up or down) a pixel's middle lies outside the diamond; below 0: on the map."""
    cx, cy = MX + MW / 2, MY + MH / 2
    return (abs(x + 0.5 - cx) / (MW / 2) + abs(y + 0.5 - cy) / (MH / 2) - 1) * MH / 2


# the courses of the masonry, from the ground up: (top, bottom, where the joints are)
COURSES = []
_y = H
while _y > 0:
    h = rnd.choice([8, 9, 10])
    joints, x = [], rnd.randint(6, 14)
    while x < W:
        joints.append(x)
        x += rnd.randint(11, 19)
    COURSES.append((_y - h, _y, joints))
    _y -= h


def block(x, y):
    """Which stone this pixel belongs to (None: no stone here)."""
    d = out_of_map(x, y)
    if d < 0:
        return None
    left, top = x < MX + MW / 2, y < MY + MH / 2
    if d < RIM:
        # the rim: blocks cut square to the diamond's edge
        return ("rim", left, top, int((x if left else W - x) + (3 if top else 0)) // 13)
    if top:
        # above the middle only a stepped shoulder on the left, where the wall runs up the edge of the screen
        if not (left and x < 34 - (30 - y) * 1.0 and y > 9):
            return None
    for t, b, joints in COURSES:
        if t <= y < b:
            return ("wall", t, sum(1 for j in joints if j <= x))
    return None


def corner():
    grid = [[block(x, y) for x in range(W)] for y in range(H)]

    def at(x, y):
        return grid[y][x] if 0 <= x < W and 0 <= y < H else grid[min(max(y, 0), H - 1)][min(max(x, 0), W - 1)]
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = img.load()
    colour = {}
    for y in range(H):
        for x in range(W):
            b = grid[y][x]
            if b is None:
                continue
            if b not in colour:
                colour[b] = tint(rnd.choice(SAND), rnd.randint(-8, 6) + (6 if b[0] == "rim" else -10))
            c = colour[b]
            d = out_of_map(x, y)
            up, le, dn, ri = at(x, y - 1), at(x - 1, y), at(x, y + 1), at(x + 1, y)
            if d < 1.0:
                c = INK
            elif d < 2.1:
                c = BRONZE_L if y < MY + MH / 2 and x < MX + MW / 2 else (BRONZE_D if y > MY + MH / 2 and x > MX + MW / 2 else BRONZE)
            elif d < 3.0:
                c = MORTAR
            elif up is None or ri is None or le is None or dn is None:
                c = INK                      # the outline against the game
            elif dn != b or ri != b:
                c = MORTAR
            elif up != b or le != b:
                c = tint(c, LIGHT)
            else:
                r = rnd.random()             # grain, and a chip now and then
                c = tint(c, -20 if r < 0.05 else (-9 if r < 0.22 else (9 if r < 0.34 else 0)))
            px[x, y] = tuple(c) + (255,)
    # chips out of the outline
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            if grid[y][x] is not None and out_of_map(x, y) > 5 and rnd.random() < 0.07 and \
                    sum(1 for q in (at(x - 1, y), at(x + 1, y), at(x, y - 1), at(x, y + 1)) if q is None) >= 2:
                px[x, y] = (0, 0, 0, 0)
    # bronze pins where the rim's corners meet
    for cx, cy in [(MX + MW // 2, 2), (8, 24)]:
        for dy in range(-2, 3):
            for dx in range(-2, 3):
                if abs(dx) + abs(dy) < 4 and 0 <= cy + dy:
                    e = abs(dx) == 2 or abs(dy) == 2
                    px[cx + dx, cy + dy] = (INK if e else (BRONZE_L if dx + dy < 0 else (BRONZE if dx + dy < 2 else BRONZE_D))) + (255,)
    save(img, "map_corner")


SIGNS = {
    "zoom_out": ["..........", "..........", "..........", ".########.", ".########.", ".########.", "..........", "..........", "..........", ".........."],
    "zoom_in": ["..........", "...###....", "...###....", "...###....", ".#######..", ".#######..", ".#######..", "...###....", "...###....", "...###...."],
    # the whole map: a diamond with a sun over its middle line
    "map": ["....##....", "...####...", "..##..##..", ".##.##.##.", "##.####.##", "##......##", ".##.##.##.", "..##..##..", "...####...", "....##...."],
    "close": ["..........", ".##....##.", ".###..###.", "..######..", "...####...", "...####...", "..######..", ".###..###.", ".##....##.", ".........."],
    # what one side gives becomes the other: an arrow
    "arrow": ["..........", ".....#....", ".....##...", ".....###..", "#########.", "##########", "#########.", ".....###..", ".....##...", ".....#...."],
}


# the rising sun over the horizon (the score): g gold, l light, d dark
SUN = ["......l......", "..l...l...l..", "...l..l..l...", ".....ggg.....", ".l..ggggg..l.", "..lggllggggl.", "...glllgggg..",
       "..ggllggggd..", "ddddddddddddd", ".g.ggg.ggg.g.", "...gg.ggg.g.."]


def sun():
    img = Image.new("RGBA", (13, 13), (0, 0, 0, 0))
    for y, row in enumerate(SUN):
        for x, ch in enumerate(row):
            if ch != ".":
                img.putpixel((x, y + 1), {"g": BRONZE_L, "l": (255, 236, 176), "d": BRONZE}[ch] + (255,))
    save(img, "sign_sun")


def signs():
    for name, rows in SIGNS.items():
        light = (250, 232, 200) if name in ("close", "arrow") else None
        img = Image.new("RGBA", (11, 11), (0, 0, 0, 0))
        px = img.load()
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                if ch == "#":
                    if light:
                        px[x + 1, y + 1] = (60, 24, 18, 255)
                    else:
                        px[x + 1, y + 1] = (246, 220, 170, 255)      # the lit lower edge of the dent
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                if ch == "#":
                    px[x, y] = (light or (74, 44, 28)) + (255,)
        save(img, "sign_" + name)


if __name__ == "__main__":
    corner()
    signs()
    sun()
