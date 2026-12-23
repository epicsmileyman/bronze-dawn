"""The pieces of the interface, "carved stone at dawn" (docs/UI_STYLE.md): sandstone blocks round a dark inside, baked
clay tablets for buttons, a painted band of rising half suns, dark insets, bronze pins. scripts/ui/ui_theme.gd says
which piece is used where, and with which margins.

One art pixel is drawn as 2x2 screen pixels. Pieces that grow are cut in nine: the corners stay, the edges and the
middle repeat (their drawing repeats without a seam). The grey pieces (*_fill, trim_paint) are tinted in the game.
Keep the panel picture small (76x76 before doubling): a much bigger one has crashed Godot.
Run: python3 tools/art/gen_stone_ui.py   (a sheet of everything goes to /tmp/stone_ui.png)
"""
import math
import os
import random
import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites", "ui")

INK = (30, 21, 17)
MORTAR = (70, 51, 39)
STONES = [(196, 167, 122), (187, 156, 111), (204, 177, 133), (180, 150, 109), (199, 163, 114)]     # warm sandstone, block by block
INSIDE = (68, 55, 47); INSIDE_D = (62, 50, 43); INSIDE_L = (73, 60, 51)
DEEP = (43, 34, 30)
BRONZE = (190, 128, 62); BRONZE_L = (242, 196, 118); BRONZE_D = (112, 68, 34)
CREAM = (240, 222, 180); CREAM_D = (196, 166, 118)
GOLD = (240, 190, 78); GOLD_L = (255, 230, 144); GOLD_D = (176, 116, 40)


def canvas(w, h):
    return np.zeros((h, w, 4), np.uint8)


def put(a, x, y, c, al=255):
    if 0 <= y < a.shape[0] and 0 <= x < a.shape[1]:
        a[y, x] = (*[int(max(0, min(255, v))) for v in c[:3]], al)


def fill(a, x0, y0, x1, y1, c, al=255):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            put(a, x, y, c, al)


def ring(a, x0, y0, x1, y1, c, br=None):
    """A frame one pixel wide; `br`: another colour for its bottom and right sides."""
    for y in range(y0, y1 + 1):
        put(a, x0, y, c); put(a, x1, y, br or c)
    for x in range(x0, x1 + 1):
        put(a, x, y0, c); put(a, x, y1, br or c)


def cut(a, n=1):
    """Takes the corners off: n pixels along each side."""
    h, w = a.shape[:2]
    for i in range(n):
        for j in range(n - i):
            for y, x in ((i, j), (i, w - 1 - j), (h - 1 - i, j), (h - 1 - i, w - 1 - j)):
                a[y, x] = 0


def mul(c, k):
    return tuple(max(0, min(255, v * k)) for v in c)


def mix(c, d, k):
    return tuple(p + (q - p) * k for p, q in zip(c, d))


def save(a, name):
    img = Image.fromarray(a, "RGBA")
    img.resize((img.width * 2, img.height * 2), Image.NEAREST).save(os.path.join(OUT, name + ".png"))


# ---------------------------------------------------------------- masonry
def masonry(a, ids, seed, tile_x=0, tile_y=0):
    """Paints blocks: `ids` says which block each pixel belongs to (0: nothing, -1: the joint between blocks). Every block
    gets its own tone, a light edge at the top and left, a dark one at the bottom and right, grain and a few pits.
    tile_x / tile_y: (first, period) of a stretch that repeats, so its grain does too."""
    h, w = ids.shape
    rnd = random.Random(seed)
    grain = {}
    tones = {}

    def at(y, x):
        return ids[y, x] if 0 <= y < h and 0 <= x < w else 0
    for y in range(h):
        for x in range(w):
            i = ids[y, x]
            if i == 0:
                continue
            if i < 0:
                put(a, x, y, MORTAR)
                continue
            if i not in tones:
                tones[i] = random.Random(seed * 31 + int(i)).choice(STONES)
            c = tones[i]
            key = (y, x)
            g = grain.setdefault(key, rnd.random())
            up, left = at(y - 1, x) != i, at(y, x - 1) != i
            down, right = at(y + 1, x) != i, at(y, x + 1) != i
            down2 = at(y + 2, x) != i
            if (up and left) or (down and right):
                c = mul(c, 1.0 if up else 0.62)
            elif up:
                c = mix(c, (255, 240, 205), 0.55)
            elif left:
                c = mix(c, (255, 240, 205), 0.32)
            elif down:
                c = mul(c, 0.66)
            elif right:
                c = mul(c, 0.76)
            elif down2 and g < 0.75:
                c = mul(c, 0.88)
            elif g < 0.05:
                c = mul(c, 0.78)            # a pit
            elif g < 0.17:
                c = mul(c, 0.93)
            elif g > 0.9:
                c = mix(c, (255, 240, 205), 0.2)
            put(a, x, y, c)


def pin(a, cx, cy):
    """A bronze pin's head, 5x5, its middle at (cx, cy)."""
    for y in range(-2, 3):
        for x in range(-2, 3):
            if abs(x) + abs(y) < 4:
                edge = abs(x) == 2 or abs(y) == 2
                put(a, cx + x, cy + y, (74, 44, 26) if edge else BRONZE)
    put(a, cx - 1, cy - 1, BRONZE_L); put(a, cx, cy - 1, BRONZE_L); put(a, cx - 1, cy, BRONZE_L)
    put(a, cx + 1, cy + 1, BRONZE_D); put(a, cx, cy + 1, BRONZE_D); put(a, cx + 1, cy, BRONZE_D)


def inside_tone(x, y, period=48):
    """The dark inside of a panel: soft blotches that repeat every `period` pixels."""
    t = math.tau / period
    v = math.sin(t * (x + 2 * y) + 0.7) * math.cos(t * (2 * x - y)) + 0.6 * math.sin(t * (3 * x + y) + 2.1) * math.cos(t * (3 * y - 2 * x) + 1.0)
    v += (random.Random((x % period) * 977 + (y % period) * 131).random() - 0.5) * 0.5
    return INSIDE_L if v > 0.75 else (INSIDE_D if v < -0.75 else INSIDE)


def edge_blocks(joints, depths, period):
    """One side of a frame, unrolled: for each place along it, which block and how deep it goes. joints: where a new
    block begins."""
    out = []
    for s in range(period):
        n = sum(1 for j in joints if j <= s) - 1
        out.append((n % len(joints), depths[n % len(joints)], s in joints))
    return out


def stone_panel(corner, period, deep, pins=True, seed=4):
    """A frame of cut blocks round the dark inside. corner: size of the corners (they stay as they are), period: length
    of the stretch between them (it repeats), deep: how thick the frame is, with its dark outlines."""
    S = corner * 2 + period
    a = canvas(S, S)
    for y in range(S):
        for x in range(S):
            put(a, x, y, inside_tone(x - corner, y - corner, period))
    ids = np.zeros((S, S), int)
    sides = {
        "top": ([0, 13, 22, 38] if period >= 48 else [0, 14], [deep - 1, deep - 2, deep - 1, deep - 2]),
        "bottom": ([0, 9, 25, 35] if period >= 48 else [0, 10], [deep - 1, deep - 1, deep - 2, deep - 1]),
        "left": ([0, 11, 27, 37] if period >= 48 else [0, 12], [deep - 2, deep - 1, deep - 1, deep - 2]),
        "right": ([0, 16, 25, 39] if period >= 48 else [0, 9], [deep - 1, deep - 2, deep - 1, deep - 1]),
    }
    k = 0
    for side, (joints, depths) in sides.items():
        k += 10
        for s, (n, d, joint) in enumerate(edge_blocks(joints, depths, period)):
            for t in range(1, d + 1):
                o = corner + s
                x, y = {"top": (o, t), "bottom": (o, S - 1 - t), "left": (t, o), "right": (S - 1 - t, o)}[side]
                ids[y, x] = -1 if joint or t == d else k + n + 1
    # the corners: one big block each, a little deeper than the sides
    big = min(corner - 1, deep + 2)
    for cy in (0, 1):
        for cx in (0, 1):
            for v in range(1, corner):
                for u in range(1, corner):
                    x, y = (u if cx == 0 else S - 1 - u), (v if cy == 0 else S - 1 - v)
                    if u <= big and v <= big:
                        ids[y, x] = -1 if u == big or v == big else 1 + cy * 2 + cx
                    elif u <= deep - 1 or v <= deep - 1:
                        # what is left between the corner block and the stretch that repeats
                        t = v if v <= deep - 1 else u
                        ids[y, x] = -1 if t == deep - 1 else 5 + cy * 2 + cx + (10 if t == v else 0)
    # chips off some blocks' corners
    rnd = random.Random(seed)
    spots = [(x, y) for y in range(2, S - 2) for x in range(2, S - 2) if ids[y, x] > 0
             and (ids[y, x - 1] == -1 or ids[y, x + 1] == -1) and (ids[y - 1, x] in (0, -1) or ids[y + 1, x] in (0, -1))]
    for x, y in spots:
        if rnd.random() < 0.55:
            ids[y, x] = -1
    masonry(a, ids, seed)
    ring(a, 0, 0, S - 1, S - 1, INK)
    # the shadow the frame throws on the inside
    solid = ids != 0
    for y in range(1, S - 1):
        for x in range(1, S - 1):
            if solid[y, x]:
                if ids[y, x] == -1 and (not solid[y + 1, x] or not solid[y, x + 1] or not solid[y - 1, x] or not solid[y, x - 1]):
                    put(a, x, y, INK)
                continue
            if solid[y - 1, x] or solid[y, x - 1]:
                put(a, x, y, (44, 35, 30))
            elif (y >= 2 and solid[y - 2, x]) or (x >= 2 and solid[y, x - 2]):
                put(a, x, y, (54, 43, 37))
    if pins:
        p = (big + 1) // 2
        for cy in (p, S - 1 - p):
            for cx in (p, S - 1 - p):
                pin(a, cx, cy)
    cut(a, 1)
    return a


# ---------------------------------------------------------------- clay tablets
CLAY = {   # face, light edge, dark edge, lip (the side of the tablet seen from above)
    "normal": ((211, 165, 112), (240, 205, 154), (178, 130, 82), (138, 92, 56)),
    "hover": ((231, 190, 136), (255, 228, 180), (198, 150, 98), (156, 106, 64)),
    "active": ((243, 201, 88), (255, 236, 156), (212, 158, 54), (158, 104, 34)),
    "pressed": ((224, 174, 74), (184, 128, 48), (240, 200, 110), (158, 104, 34)),
    "disabled": ((154, 145, 135), (176, 167, 156), (132, 123, 114), (100, 92, 85)),
    "open": ((104, 96, 90), (74, 67, 62), (128, 119, 111), (74, 67, 62)),
    "red_normal": ((178, 62, 44), (222, 112, 82), (142, 42, 32), (100, 28, 24)),
    "red_hover": ((206, 80, 56), (246, 144, 108), (166, 54, 40), (120, 36, 28)),
    "red_pressed": ((150, 46, 34), (108, 30, 24), (184, 74, 54), (100, 28, 24)),
}


def tablet(look, seed=11):
    """32x32: corners of 4, the middle 24 repeats. Raised looks have a lip along the bottom, pressed ones lie deep."""
    S = 32
    face, light, dark, lip = CLAY[look]
    a = canvas(S, S)
    rnd = random.Random(seed)
    down = look.endswith("pressed") or look == "open"
    fill(a, 0, 0, S - 1, S - 1, INK)
    fill(a, 1, 1, S - 2, S - 2, face)
    for y in range(4, S - 4):
        for x in range(4, S - 4):
            g = rnd.random()
            if g < 0.045:
                put(a, x, y, mix(face, dark, 0.45))
                if x + 1 < S - 4:
                    put(a, x + 1, y, mix(face, dark, 0.25))
            elif g > 0.965:
                put(a, x, y, mix(face, light, 0.4))
    ring(a, 1, 1, S - 2, S - 2, light, dark)
    if down:
        for x in range(2, S - 2):
            put(a, x, 2, mix(face, light, 0.5))
    else:
        for x in range(1, S - 1):
            put(a, x, S - 2, lip)
            put(a, x, S - 3, dark)
        put(a, 2, 2, light); put(a, S - 3, S - 4, dark)
    cut(a, 1)
    for y, x in ((1, 1), (1, S - 2), (S - 2, 1), (S - 2, S - 2)):
        put(a, x, y, INK)
    return a


def wide(look):
    """40x32, corners of 8: a big tablet with a line scratched into the clay all round, for the menus' buttons."""
    face, light, dark, lip = CLAY[look]
    small = tablet(look)
    a = canvas(40, 32)
    a[:, :16] = small[:, :16]; a[:, 24:] = small[:, 16:]
    a[:, 16:24] = small[:, 8:16]
    y1 = 27 if look != "pressed" else 28
    line, glow = mix(face, dark, 0.95), mix(face, light, 0.6)
    ring(a, 4, 4, 35, y1 - 1, glow)
    ring(a, 3, 3, 34, y1 - 2, line)
    for x0, y0 in ((3, 3), (33, 3), (3, y1 - 4), (33, y1 - 4)):        # small squares in the corners
        fill(a, x0, y0, x0 + 2, y0 + 2, line)
        put(a, x0 + 1, y0 + 1, glow)
    return a


def tab(look):
    """A tab: a tablet standing on the line of the page under it (no lip, no bottom edge)."""
    a = tablet(look)
    S = 32
    face, light, dark, lip = CLAY[look]
    for y in range(S - 4, S):
        for x in range(1, S - 1):
            put(a, x, y, light if x == 1 else (dark if x == S - 2 else face))
        put(a, 0, y, INK); put(a, S - 1, y, INK)
    if look != "active":
        for x in range(S):
            put(a, x, S - 1, INK)
            if 0 < x < S - 1:
                put(a, x, S - 2, dark)
    return a


def from_rows(rows, colours):
    a = canvas(len(rows[0]), len(rows))
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch in colours:
                put(a, x, y, colours[ch])
    return a


def cross():
    """The cross pressed into the red tablet."""
    return from_rows(["ll....ll", "lll..lll", ".llllll.", "..llll..", "..llll..", ".llllll.", "lll..lll", "dd....dd"],
                     {"l": (255, 232, 204), "d": (240, 200, 168)})


# ---------------------------------------------------------------- dark fields
def inset():
    a = canvas(16, 16)
    fill(a, 0, 0, 15, 15, DEEP)
    ring(a, 0, 0, 15, 15, (24, 18, 15), (104, 84, 68))
    ring(a, 1, 1, 14, 14, (31, 24, 21), (50, 40, 35))
    for y, x in ((0, 15), (15, 0)):
        put(a, x, y, (60, 47, 39))
    return a


def field(focus):
    """Something to type in: an inset with a bronze edge (bright while typing)."""
    a = canvas(16, 16)
    fill(a, 0, 0, 15, 15, (36, 28, 24))
    ring(a, 0, 0, 15, 15, INK)
    ring(a, 1, 1, 14, 14, GOLD if focus else (136, 100, 62), GOLD_D if focus else (112, 80, 50))
    for x in range(2, 14):
        put(a, x, 2, (24, 18, 15))
    cut(a, 1)
    return a


def plaque():
    """The small dark plate a heading stands on: stepped corners, a sandstone edge, a pin at each end."""
    w, h = 24, 16
    a = canvas(w, h)
    fill(a, 0, 0, w - 1, h - 1, (48, 38, 33))
    ring(a, 0, 0, w - 1, h - 1, INK)
    ring(a, 1, 1, w - 2, h - 2, (222, 198, 154), (156, 126, 88))
    ring(a, 2, 2, w - 3, h - 3, (32, 25, 21))
    for sx in (0, 1):
        for sy in (0, 1):
            def at(x, y, c, al=255):
                put(a, x if sx == 0 else w - 1 - x, y if sy == 0 else h - 1 - y, c, al)
            for x, y in ((0, 0), (1, 0), (0, 1)):
                at(x, y, (0, 0, 0), 0)
            at(2, 0, INK); at(0, 2, INK); at(1, 1, INK)
            edge = (222, 198, 154) if sy == 0 else (156, 126, 88)
            at(2, 1, edge); at(1, 2, edge); at(2, 2, edge)
            at(3, 3, (32, 25, 21))
    return a


def tip_box():
    """The box of the descriptions: almost black, a thin sandstone line."""
    a = canvas(16, 16)
    fill(a, 0, 0, 15, 15, (37, 29, 26), 248)
    ring(a, 0, 0, 15, 15, (18, 13, 11))
    ring(a, 1, 1, 14, 14, (186, 158, 114), (134, 106, 72))
    ring(a, 2, 2, 13, 13, (25, 19, 17))
    cut(a, 1)
    for y, x in ((1, 1), (1, 14), (14, 1), (14, 14)):
        put(a, x, y, BRONZE_L)
    return a


def tip_title():
    """The strip a description's title stands on."""
    a = canvas(12, 12)
    fill(a, 0, 0, 11, 11, (84, 62, 45))
    for x in range(12):
        put(a, x, 0, (108, 82, 58)); put(a, x, 10, (186, 158, 114)); put(a, x, 11, (25, 19, 17))
    return a


def title_strip():
    """The dark strip along the top of a panel or window that a name stands on."""
    a = canvas(12, 16)
    fill(a, 0, 0, 11, 15, (43, 34, 30))
    for x in range(12):
        put(a, x, 0, (26, 20, 17)); put(a, x, 1, (35, 27, 24)); put(a, x, 14, (150, 122, 84)); put(a, x, 15, (32, 25, 21))
    return a


def cost(ground):
    """A box for one part of a price: green ground: there's enough of it, red: too little, plain: a time, a number."""
    face, light, dark = {"ok": ((58, 98, 46), (112, 160, 84), (36, 64, 30)), "short": ((140, 42, 32), (212, 98, 74), (92, 26, 22)),
                         "plain": ((64, 52, 45), (132, 108, 82), (40, 32, 28))}[ground]
    a = canvas(16, 16)
    fill(a, 0, 0, 15, 15, face)
    ring(a, 0, 0, 15, 15, INK)
    ring(a, 1, 1, 14, 14, light, dark)
    cut(a, 1)
    return a


def step():
    """The raised step in the middle of a window's top edge: a course of three blocks, 72x11; its corners of 24 stay, so
    the middle block takes all the length. It covers the edge under it."""
    W, H = 72, 11
    a, ids = canvas(W, H), np.zeros((H, W), int)
    for y in range(H):
        for x in range(W):
            low = y >= 5
            if (x < 6 or x >= W - 6) and not low:
                continue            # the step's own shoulders
            if y == H - 1 or y == 0 or x in (0, W - 1):
                put(a, x, y, INK)
            elif low and (x < 6 or x >= W - 6):
                ids[y, x] = 1 if x < 6 else 2
            else:
                ids[y, x] = -1 if x in (22, W - 23) else (3 if x < 22 else (5 if x > W - 23 else 4))
    masonry(a, ids, 17)
    for x in list(range(0, 6)) + list(range(W - 6, W)):
        put(a, x, 4, INK)
    for y in range(0, 5):
        put(a, 5, y, INK); put(a, W - 6, y, INK)
    for x in range(24, W - 24):          # (this stretch repeats: only streaks along it)
        for y in range(3, H - 3):
            put(a, x, y, mul(STONES[0], 0.95 if y % 3 == 0 else 1.0))
    disc(a, 14.5, 5.5, 2.5, BRONZE, BRONZE_L, BRONZE_D); disc(a, W - 14.5, 5.5, 2.5, BRONZE, BRONZE_L, BRONZE_D)
    return a


def rule():
    """The line running out from a heading: light above, dark below, a bead at both ends."""
    a = canvas(16, 5)
    for x in range(2, 14):
        put(a, x, 2, (206, 184, 144)); put(a, x, 3, (36, 28, 24))
    for cx in (1, 14):
        for y in range(1, 4):
            for x in range(cx - 1, cx + 2):
                if abs(x - cx) + abs(y - 2) < 2:
                    put(a, x, y, BRONZE)
        put(a, cx, 1, BRONZE_L); put(a, cx, 2, BRONZE_L); put(a, cx, 4, INK)
    return a


# ---------------------------------------------------------------- bars
def bar_frame():
    a = canvas(12, 8)
    fill(a, 0, 0, 11, 7, (34, 26, 23))
    ring(a, 0, 0, 11, 7, INK)
    ring(a, 1, 1, 10, 6, (150, 116, 76), (112, 82, 52))
    for x in range(2, 10):
        put(a, x, 2, (22, 16, 14))
    cut(a, 1)
    return a


def bar_fill():
    """Grey: tinted green, yellow, red, gold..."""
    a = canvas(8, 4)
    for y, v in enumerate((255, 226, 200, 150)):
        for x in range(8):
            put(a, x, y, (v, v, v))
    for y in range(4):
        put(a, 7, y, mul(tuple(int(v) for v in a[y, 7][:3]), 0.8))
    return a


def scroll(kind):
    if kind == "track":
        a = canvas(6, 12)
        fill(a, 0, 0, 5, 11, (38, 30, 26))
        ring(a, 0, 0, 5, 11, INK, (92, 74, 60))
        return a
    face, light, dark, lip = CLAY[kind]
    a = canvas(6, 16)
    fill(a, 0, 0, 5, 15, INK)
    fill(a, 1, 1, 4, 14, face)
    for y in range(1, 15):
        put(a, 1, y, light); put(a, 4, y, dark)
    put(a, 1, 1, light); put(a, 2, 1, light); put(a, 3, 1, light)
    for x in range(1, 5):
        put(a, x, 14, lip)
    cut(a, 1)
    return a


def grabber(look):
    """The slider's handle: a small clay tablet with a groove."""
    face, light, dark, lip = CLAY[look]
    a = canvas(8, 11)
    fill(a, 0, 0, 7, 10, INK)
    fill(a, 1, 1, 6, 9, face)
    ring(a, 1, 1, 6, 9, light, dark)
    for x in range(1, 7):
        put(a, x, 9, lip)
    for y in range(3, 7):
        put(a, 3, y, lip); put(a, 4, y, light)
    cut(a, 1)
    return a


def disc(a, cx, cy, r, c, light=None, dark=None):
    for y in range(a.shape[0]):
        for x in range(a.shape[1]):
            dx, dy = x + 0.5 - cx, y + 0.5 - cy
            d = math.hypot(dx, dy)
            if d <= r:
                k = c
                if light and d > r - 1.2:
                    k = light if dx + dy < 0 else dark
                put(a, x, y, k)


def toggle(on, off_duty=False):
    """A switch: a clay sun sliding in a groove, which is gold behind it when on."""
    W, H = 22, 12
    a = canvas(W, H)
    groove = GOLD if on else (54, 43, 37)
    if off_duty:
        groove = (132, 118, 92) if on else (66, 56, 50)
    fill(a, 0, 2, W - 1, 9, INK)
    fill(a, 1, 3, W - 2, 8, groove)
    for x in range(1, W - 1):
        put(a, x, 3, mul(groove, 0.72))
    for y, x in ((2, 0), (2, W - 1), (9, 0), (9, W - 1)):
        a[y, x] = 0
    cx = W - 6 if on else 6
    face, light, dark, lip = CLAY["disabled" if off_duty else ("normal" if on else "disabled")]
    if not on and not off_duty:
        face, light, dark = (178, 164, 146), (214, 200, 180), (134, 120, 104)
    disc(a, cx, 6, 6, INK)
    disc(a, cx, 6, 5, face, light, dark)
    if on:
        disc(a, cx, 6, 2, (150, 98, 50) if not off_duty else dark)
    return a


def check(on, off_duty=False, round_=False):
    """A box to tick (round_: one of several)."""
    S = 12
    a = canvas(S, S)
    edge, floor = (150, 116, 76), (36, 28, 24)
    if off_duty:
        edge = (104, 92, 82)
    if round_:
        disc(a, 6, 6, 6, INK); disc(a, 6, 6, 5, edge); disc(a, 6, 6, 4, floor)
        if on:
            disc(a, 6, 6, 2.6, GOLD if not off_duty else (140, 130, 112))
        return a
    fill(a, 0, 0, S - 1, S - 1, INK); fill(a, 1, 1, S - 2, S - 2, edge); fill(a, 2, 2, S - 3, S - 3, floor)
    cut(a, 1)
    if on:
        c = GOLD if not off_duty else (140, 130, 112)
        for x, y in ((3, 5), (4, 6), (5, 7), (6, 6), (7, 5), (8, 4), (9, 3)):
            put(a, x, y, mix(c, (255, 255, 255), 0.35)); put(a, x, y + 1, c)
    return a


def arrow():
    return from_rows(["ddddddd", ".ddddd.", "..ddd..", "...d..."], {"d": (66, 38, 22)})


# ---------------------------------------------------------------- the painted band
def trim():
    """Half suns rising over a line, 12 high, repeating every 24. Two pictures: the paint (grey, takes the player's
    colour) and what is always the same (lines, suns, rays)."""
    W, H = 24, 12
    paint, fixed = canvas(W, H), canvas(W, H)
    rnd = random.Random(5)
    for y in range(H):
        for x in range(W):
            v = 236 - (y - 2) * 7
            if rnd.random() < 0.10:
                v -= 22          # worn paint
            put(paint, x, y, (v, v, v))
    dark = (38, 24, 20)
    cx, base = 12, 9
    for y in range(2, 10):
        for x in range(W):
            dx, dy = x + 0.5 - cx, base + 0.5 - y
            d = math.hypot(dx, dy)
            if d <= 3.7:
                put(fixed, x, y, GOLD_L if d < 2.2 else CREAM)
            elif d <= 4.6:
                put(fixed, x, y, dark)
    # rays: one up, two slanting, two low
    for pts in (((11, 2), (12, 2), (11, 3), (12, 3)), ((6, 4), (7, 5)), ((17, 4), (16, 5)), ((5, 8), (6, 8)), ((17, 8), (18, 8))):
        for x, y in pts:
            put(fixed, x, y, CREAM)
    # between two suns: a small stepped hill
    for y, half in ((9, 3), (8, 2), (7, 1)):
        for x in range(-half, half):
            put(fixed, x % W, y, dark if y == 9 or abs(x + 0.5) > half - 1 else CREAM_D)
    put(fixed, 23, 3, CREAM); put(fixed, 0, 3, CREAM)
    for x in range(W):
        put(fixed, x, 0, INK); put(fixed, x, 1, (222, 194, 142)); put(fixed, x, 10, (190, 154, 100)); put(fixed, x, 11, INK)
    return paint, fixed


# ---------------------------------------------------------------- dial, map stone, emblem
def dial():
    """The big round dial (48x48): a ring of blocks, a groove the filling lies in, a dark face. And the filling, grey."""
    S = 48; c = 24.0
    a, f, ids = canvas(S, S), canvas(S, S), np.zeros((S, S), int)
    cuts = [7, 47, 80, 124, 160, 203, 236, 280, 318]
    for y in range(S):
        for x in range(S):
            dx, dy = x + 0.5 - c, y + 0.5 - c
            r = math.hypot(dx, dy); ang = math.degrees(math.atan2(dy, dx)) % 360
            if r > 24:
                continue
            if r > 23 or 17.6 < r <= 18.5:
                put(a, x, y, INK)
            elif r > 18.5:
                n = sum(1 for k in cuts if k <= ang) % len(cuts)
                near = min(abs((ang - k + 180) % 360 - 180) for k in cuts)
                ids[y, x] = -1 if math.radians(near) * r < 0.55 else n + 1
            elif r > 13.6:
                put(a, x, y, (30, 23, 20) if dy < 0 else (38, 30, 26))
                v = 255 if r < 15 else (222 if r < 16.4 else 176)
                if abs((ang + 7.5) % 15 - 7.5) * math.radians(1) * r < 0.5:
                    v *= 0.72           # notches: like rays
                put(f, x, y, (v, v, v))
            elif r > 12.6:
                put(a, x, y, (138, 106, 68) if dy > 0 else (96, 72, 48))
            else:
                put(a, x, y, (54, 43, 37) if r < 11.6 or dy > 0 else (38, 30, 26))
    masonry(a, ids, 9)
    # the ring is round: light from above, shade below
    for y in range(S):
        for x in range(S):
            if ids[y, x] > 0:
                put(a, x, y, mul(tuple(int(v) for v in a[y, x][:3]), 1.08 - 0.26 * y / S))
    for cx, cy in ((24, 2), (24, 45), (2, 24), (45, 24)):
        pin(a, cx, cy)
    return a, f


def map_stone():
    """The stone the small map lies on, flush with the bottom left corner of the screen: 126x74. The diamond (120x60, its
    box begins at (2, 4)) is a hole; blocks only below its two lower edges, with room for two small buttons (14x14) in
    a row at the foot of both sides; along the upper edges just a thin bronze line."""
    W, H = 126, 74; ox, oy = 2, 4
    a, ids = canvas(W, H), np.zeros((H, W), int)
    rim = 6.5          # thickness of the rim, measured up and down
    courses = [(31, 44), (44, 56), (56, 74)]
    joints = [[13, 118], [20, 44, 84, 107], [32, 62, 96]]
    for y in range(H):
        for x in range(W):
            u = abs(x + 0.5 - (ox + 60)) / 60.0; v = (y + 0.5 - (oy + 30)) / 30.0
            over = (u + abs(v) - 1.0) * 30.0            # how far outside the diamond, up and down
            if over <= 0:
                continue
            if v < 0:
                if over <= 4.0:
                    put(a, x, y, INK if over <= 1.0 or over > 3.0 else (BRONZE if over <= 2.0 else BRONZE_L))
            elif over <= 1.0 or x in (0, W - 1) or y == H - 1:
                put(a, x, y, INK)
            elif over <= rim:
                along = abs(x - (ox + 59.5)) / 12.0 + 0.5            # the same to both sides, a keystone in the middle
                n = int(along)
                edge = (along - n) * 12.0
                ids[y, x] = -1 if edge < 1.0 or over > rim - 1.0 else 200 + n + (50 if x > ox + 60 and n else 0)
            else:
                for k, (y0, y1) in enumerate(courses):
                    if y0 <= y < y1:
                        ids[y, x] = -1 if (y == y1 - 1 and k < 2) or x in joints[k] else 1000 + k * 100 + sum(1 for j in joints[k] if j <= x)
    masonry(a, ids, 13)
    return a


def emblem():
    """The game's sign: the sun rising over the horizon, 56x26."""
    W, H = 56, 26
    a = canvas(W, H)
    cx, base = 28.0, 18
    for y in range(base):
        for x in range(W):
            dx, dy = x + 0.5 - cx, base - (y + 0.5)
            r = math.hypot(dx, dy); ang = math.degrees(math.atan2(dy, dx))
            k = (abs(ang - 90) + 11) % 22 - 11           # rays every 22 degrees, the same to both sides
            long = 14 if int((abs(ang - 90) + 11) // 22) % 2 else 17.5
            if r <= 7:
                put(a, x, y, (255, 240, 176) if r < 3.6 and dx < 2 else (GOLD_L if r < 5.6 else GOLD))
            elif r <= 8:
                put(a, x, y, GOLD_D)
            elif 9 < r <= long and abs(math.radians(k)) * r < 1.75 * (1 - (r - 9) / (long - 9) * 0.65):
                put(a, x, y, GOLD_L if r < 11 else (GOLD if r < 14.5 else BRONZE))
    # the horizon and two waves of land under it
    for x in range(2, 54):
        put(a, x, 18, CREAM); put(a, x, 19, BRONZE)
    for x in range(8, 48):
        put(a, x, 21, BRONZE)
    for x in range(16, 40):
        put(a, x, 23, BRONZE_D)
    return outlined(a)


def outlined(a):
    """A dark line round a drawing, so it reads on stone, clay and the map."""
    h, w = a.shape[:2]
    out = a.copy()
    for y in range(h):
        for x in range(w):
            if a[y, x, 3] == 0 and any(0 <= y + j < h and 0 <= x + i < w and a[y + j, x + i, 3] for i, j in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                put(out, x, y, INK)
    return out


def emblem_small():
    """The same sign for a corner of a card or a button: 16x11."""
    a = from_rows(["................",
                   ".......rr.......",
                   "...r...rr...r...",
                   "....r......r....",
                   "......gggg......",
                   ".r...glllgg...r.",
                   "..r..gllggg..r..",
                   ".....gggggg.....",
                   ".cccccccccccccc.",
                   "...bbbbbbbbbb...",
                   "................"],
                  {"r": GOLD, "g": GOLD, "l": GOLD_L, "c": CREAM, "b": BRONZE})
    return outlined(a)


if __name__ == "__main__":
    pieces = {"panel": stone_panel(14, 48, 9), "panel_thin": stone_panel(9, 24, 5, False, 6),
              "inset": inset(), "field": field(False), "field_focus": field(True), "plaque": plaque(),
              "tip_box": tip_box(), "tip_title": tip_title(), "rule": rule(), "title_strip": title_strip(), "step": step(), "cross": cross(),
              "bar_frame": bar_frame(), "bar_fill": bar_fill(), "scroll_track": scroll("track"),
              "scroll_normal": scroll("normal"), "scroll_hover": scroll("hover"),
              "grabber": grabber("normal"), "grabber_hover": grabber("hover"),
              "toggle_on": toggle(True), "toggle_off": toggle(False),
              "toggle_on_disabled": toggle(True, True), "toggle_off_disabled": toggle(False, True),
              "check_on": check(True), "check_off": check(False),
              "check_on_disabled": check(True, True), "check_off_disabled": check(False, True),
              "radio_on": check(True, False, True), "radio_off": check(False, False, True),
              "arrow": arrow(), "map_stone": map_stone(), "emblem": emblem(), "emblem_small": emblem_small()}
    for look in CLAY:
        pieces["button_" + look] = tablet(look)
    for look in ("normal", "hover", "active"):
        pieces["tab_" + look] = tab(look)
    for look in ("normal", "hover", "pressed", "disabled"):
        pieces["wide_" + look] = wide(look)
    for ground in ("ok", "short", "plain"):
        pieces["cost_" + ground] = cost(ground)
    pieces["trim_paint"], pieces["trim_lines"] = trim()
    pieces["dial"], pieces["dial_fill"] = dial()
    sheet = Image.new("RGBA", (1300, 1000), (96, 120, 80, 255))
    x = y = row = 6
    row = 0
    for name, art in pieces.items():
        save(art, name)
        im = Image.fromarray(art, "RGBA"); im = im.resize((im.width * 4, im.height * 4), Image.NEAREST)
        if x + im.width > 1290:
            x = 6; y += row + 8; row = 0
        sheet.paste(im, (x, y), im)
        x += im.width + 8; row = max(row, im.height)
    sheet.save("/tmp/stone_ui.png")
    print(len(pieces), "pieces written to", os.path.abspath(OUT))
