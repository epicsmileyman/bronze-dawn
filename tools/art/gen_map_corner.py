"""The stone the small map is set into (sprites/ui/map_corner.png), the raised step on top of the windows
(window_step.png) and the light arrow of a bargain (sign_arrow.png). Laid with the masonry of gen_stone_ui.py.

scripts/ui/map_corner.gd counts on the measures of the corner (screen pixels): the picture is 240x128, flush with the
screen's lower left corner; the map's diamond is 224x112 at (8, 6). Stone only below its two lower edges, with room for
two tablets of 28 at each side; the upper edges have just a slim bronze rim.
Run: python3 tools/art/gen_map_corner.py
"""
import random

import numpy as np

from gen_stone_ui import INK, canvas, masonry, put, save

BRONZE = (196, 140, 62); BRONZE_L = (240, 200, 116); BRONZE_D = (120, 78, 36)


def map_corner():
    W, H = 120, 64; ox, oy, dw, dh = 4, 3, 112, 56
    a, ids = canvas(W, H), np.zeros((H, W), int)
    courses = [(31, 40), (40, 48), (48, 56), (56, 64)]
    rnd = random.Random(4)
    joints = []
    for _ in courses:
        x, row = rnd.randint(9, 15), []
        while x < W - 5:
            row.append(x)
            x += rnd.randint(11, 18)
        joints.append(row)
    rim = {}
    for y in range(H):
        for x in range(W):
            u = abs(x + 0.5 - (ox + dw / 2)) / (dw / 2); v = (y + 0.5 - (oy + dh / 2)) / (dh / 2)
            over = (u + abs(v) - 1.0) * dh / 2          # how far outside the diamond, up and down
            if over < 0:
                continue
            if over < 3.2:
                left = x < ox + dw / 2
                # (light falls from the upper left; ink on both sides)
                rim[(x, y)] = INK if over < 1.0 or (v < 0 and over >= 2.1) else (
                    BRONZE_L if v < 0 and left else (BRONZE_D if v > 0 and not left else BRONZE))
            elif v > 0:
                for k, (y0, y1) in enumerate(courses):
                    if y0 <= y < y1:
                        ids[y, x] = -1 if y == y1 - 1 and y1 < H or x in joints[k] else 1000 + k * 100 + sum(1 for j in joints[k] if j <= x)
    masonry(a, ids, 13)
    for (x, y), c in rim.items():
        put(a, x, y, c)
    # the right end, against the game
    for y in range(H):
        if ids[y, W - 1]:
            put(a, W - 1, y, INK)
    return a


def window_step():
    """Three blocks standing on the middle of a window's upper edge: 176x20 on the screen, the lowest rows hidden by it."""
    W, H = 88, 10
    a, ids = canvas(W, H), np.zeros((H, W), int)
    for y in range(1, H):
        for x in range(1, W - 1):
            if y < 4 and (x < 5 or x >= W - 5):          # the shoulders
                continue
            ids[y, x] = -1 if x in (27, 60) else 1 + (x > 27) + (x > 60)
    masonry(a, ids, 5)
    solid = ids != 0
    for y in range(H):
        for x in range(W):
            if not solid[y, x] and any(0 <= y + j < H and 0 <= x + i < W and solid[y + j, x + i] for i, j in ((1, 0), (-1, 0), (0, 1))):
                put(a, x, y, INK)
    return a


ARROW = ["..........", ".....#....", ".....##...", ".....###..", "#########.", "##########", "#########.", ".....###..", ".....##...", ".....#...."]


def sign_arrow():
    a = canvas(11, 11)
    for c, d in (((60, 24, 18), 1), ((250, 232, 200), 0)):
        for y, row in enumerate(ARROW):
            for x, ch in enumerate(row):
                if ch == "#":
                    put(a, x + d, y + d, c)
    return a


if __name__ == "__main__":
    save(map_corner(), "map_corner")
    save(window_step(), "window_step")
    save(sign_arrow(), "sign_arrow")
