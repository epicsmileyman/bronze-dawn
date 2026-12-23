"""The interface's own icons (docs/UI_STYLE.md, table at its end), saved at 1 art pixel = 1 pixel:
  clay icons      24x24  one dark brown shape with a light lower edge: looks pressed into a clay tablet button
  colour icons    24x24  resources and seasons, dark outline, for dark ground
  small icons     16x16  stats, and small resources (ui_res_food_s ...) for costs in descriptions
Shapes are drawn as geometry 8 times larger and cut to whole pixels, so diagonals and curves come out clean.
Run: python3 tools/art/gen_ui_icons.py [--sheet picture.png]     (--sheet also makes a contact sheet at 2x)
"""
import math
import os
import sys
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites", "icons", "ui")
SS = 8                                   # drawing scale before the cut to pixels

# pressed into clay
INK = (78, 46, 30)                       # the bottom of the print
INK_D = (52, 29, 20)                     # its shaded upper edge
MID = (128, 82, 52)                      # a shallower part
LIP = (248, 222, 172)                    # the lower edge catches the light
OUT = (30, 19, 15)                       # outline of the colour icons


class Art:
    """A small picture made of shapes. Each shape is given a colour, or None to cut a hole.
    `on=True` paints only where something is already drawn (light and shade)."""

    def __init__(self, n):
        self.n = n
        self.img = Image.new("RGBA", (n, n), (0, 0, 0, 0))

    def _put(self, draw, col, on):
        big = Image.new("L", (self.n * SS, self.n * SS), 0)
        draw(ImageDraw.Draw(big))
        small = big.resize((self.n, self.n), Image.BOX)
        s, px = small.load(), self.img.load()
        for y in range(self.n):
            for x in range(self.n):
                if s[x, y] >= 128 and not (on and px[x, y][3] == 0):
                    px[x, y] = (0, 0, 0, 0) if col is None else col + (255,)
        return self

    def poly(self, pts, col=INK, on=False):
        return self._put(lambda d: d.polygon([(x * SS, y * SS) for x, y in pts], fill=255), col, on)

    def rect(self, x0, y0, x1, y1, col=INK, on=False):
        """Whole pixels, both ends included."""
        return self._put(lambda d: d.rectangle([x0 * SS, y0 * SS, (x1 + 1) * SS - 1, (y1 + 1) * SS - 1], fill=255), col, on)

    def line(self, x0, y0, x1, y1, w=2.0, col=INK, on=False):
        """A bar with square ends."""
        a = math.atan2(y1 - y0, x1 - x0)
        dx, dy = -math.sin(a) * w / 2, math.cos(a) * w / 2
        return self.poly([(x0 + dx, y0 + dy), (x1 + dx, y1 + dy), (x1 - dx, y1 - dy), (x0 - dx, y0 - dy)], col, on)

    def path(self, pts, w=2.0, col=INK, on=False):
        for a, b in zip(pts, pts[1:]):
            self.line(a[0], a[1], b[0], b[1], w, col, on)
            self.disc(b[0], b[1], w / 2, w / 2, col, on)
        return self

    def disc(self, cx, cy, rx, ry=None, col=INK, on=False):
        ry = rx if ry is None else ry
        return self._put(lambda d: d.ellipse([(cx - rx) * SS, (cy - ry) * SS, (cx + rx) * SS - 1, (cy + ry) * SS - 1], fill=255), col, on)

    def arc(self, cx, cy, r, a0, a1, w=2.0, col=INK, on=False):
        """Part of a ring, degrees clockwise from the right."""
        n = max(6, int(abs(a1 - a0) / 6))
        pts = []
        for rr, rng in ((r + w / 2, range(n + 1)), (r - w / 2, range(n, -1, -1))):
            for i in rng:
                a = math.radians(a0 + (a1 - a0) * i / n)
                pts.append((cx + math.cos(a) * rr, cy + math.sin(a) * rr))
        return self.poly(pts, col, on)

    def dots(self, pts, col=INK, on=False):
        px = self.img.load()
        for x, y in pts:
            if not (on and px[x, y][3] == 0):
                px[x, y] = (0, 0, 0, 0) if col is None else col + (255,)
        return self

    def rows(self, x0, y0, rows, colours):
        """Pixels typed in by hand: one letter each, '.' = leave as it is, '_' = clear."""
        px = self.img.load()
        for j, row in enumerate(rows):
            for i, c in enumerate(row):
                if c != ".":
                    px[x0 + i, y0 + j] = (0, 0, 0, 0) if c == "_" else colours[c] + (255,)
        return self

    def flip(self):
        self.img = self.img.transpose(Image.FLIP_LEFT_RIGHT)
        return self

    def outline(self, col=OUT):
        src = self.img.copy().load()
        px = self.img.load()
        for y in range(self.n):
            for x in range(self.n):
                if src[x, y][3] == 0 and any(0 <= x + i < self.n and 0 <= y + j < self.n and src[x + i, y + j][3]
                                             for i, j in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    px[x, y] = col + (255,)
        return self

    def press(self):
        """The print's shade along its upper edges and the light on the clay under it."""
        src = self.img.copy().load()
        px = self.img.load()
        for y in range(self.n):
            for x in range(self.n):
                up = y > 0 and src[x, y - 1][3] > 0
                if src[x, y][3] == 0:
                    if up:
                        px[x, y] = LIP + (255,)
                elif not up and src[x, y][:3] == INK:
                    px[x, y] = INK_D + (255,)
        return self


CLAY, COLOUR, SMALL = {}, {}, {}         # name -> function that draws on an Art


def clay(f):
    CLAY[f.__name__.rstrip("_")] = f
    return f


def colour(f):
    COLOUR[f.__name__.rstrip("_")] = f
    return f


def small(f):
    SMALL[f.__name__.rstrip("_")] = f
    return f


# ------------------------------------------------------------------ pieces used by several icons
def sword(a, x0, y0, x1, y1, w=3.0, col=INK):
    """Pommel at x0,y0, point at x1,y1."""
    n = math.hypot(x1 - x0, y1 - y0)
    ux, uy = (x1 - x0) / n, (y1 - y0) / n
    at = lambda t, s=0.0: (x0 + ux * t - uy * s, y0 + uy * t + ux * s)
    a.poly([at(6.5, -w / 2), at(n - 3, -w / 2), at(n), at(n - 3, w / 2), at(6.5, w / 2)], col)
    a.line(*at(5.6, -4), *at(5.6, 4), 2.2, col)
    a.line(*at(0), *at(6), 2.0, col)


def head(a, cx, cy, r, col=INK):
    a.disc(cx, cy, r, r, col)


def person(a, cx, top, col=INK, w=5.0, h=9):
    """Head and shoulders-to-hem of someone in a tunic."""
    a.disc(cx, top + 2.5, 2.6, 2.6, col)
    a.poly([(cx - w * 0.6, top + 6), (cx + w * 0.6, top + 6), (cx + w, top + 9), (cx + w, top + 6 + h), (cx - w, top + 6 + h), (cx - w, top + 9)], col)


def arrow(a, x0, y0, x1, y1, w=3.0, hw=9.0, hl=5.5, col=INK):
    n = math.hypot(x1 - x0, y1 - y0)
    ux, uy = (x1 - x0) / n, (y1 - y0) / n
    a.line(x0, y0, x1 - ux * (hl - 0.5), y1 - uy * (hl - 0.5), w, col)
    bx, by = x1 - ux * hl, y1 - uy * hl
    a.poly([(x1, y1), (bx - uy * hw / 2, by + ux * hw / 2), (bx + uy * hw / 2, by - ux * hw / 2)], col)


def shield(a, cx, top, w, h, col=INK):
    a.poly([(cx - w / 2, top), (cx + w / 2, top), (cx + w / 2, top + h * 0.55), (cx + w * 0.3, top + h * 0.82), (cx, top + h),
            (cx - w * 0.3, top + h * 0.82), (cx - w / 2, top + h * 0.55)], col)


def tower(a, x0, x1, top, bottom, col=INK):
    a.rect(x0, top + 3, x1, top + 5, col)
    for x in range(x0, x1, 4):
        a.rect(x, top, x + 1, top + 3, col)
    a.rect(x1 - 1, top, x1, top + 3, col)
    a.rect(x0 + 1, top + 6, x1 - 1, bottom, col)


def house(a, x0, y0, col=INK):
    """12 wide, 11 high."""
    a.poly([(x0, y0 + 6), (x0 + 6, y0), (x0 + 12, y0 + 6)], col)
    a.rect(x0 + 1, y0 + 6, x0 + 10, y0 + 10, col)


def magnifier(a):
    a.disc(10, 10, 8.4)
    a.disc(10, 10, 6, 6, None)
    a.line(15.4, 15.4, 21.6, 21.6, 4)


def frame(a, x0, y0, x1, y1, w=2):
    a.rect(x0, y0, x1, y1)
    a.rect(x0 + w, y0 + w, x1 - w, y1 - w, None)


def hammer(a, col=INK):
    a.line(3.5, 21, 14, 10.5, 3, col)
    a.poly([(8.5, 5.5), (13, 1), (16, 2.5), (22, 8.5), (22.5, 11), (19.5, 13.5), (17, 13), (15.5, 11)], col)


# ------------------------------------------------------------------ clay: orders
@clay
def attack_move(a):
    sword(a, 1.5, 18.5, 17.5, 2.5)
    arrow(a, 9, 20, 22.5, 20, 2, 7, 4)


@clay
def move(a):
    # a foot print pair
    for x, y in ((4, 9), (13, 1)):
        a.disc(x + 3, y + 4, 3.1, 4.2)
        a.disc(x + 3.2, y + 10, 2.3, 2.6)
        a.rect(x + 1, y + 7, x + 4, y + 7, None)


@clay
def stop(a):
    # a raised hand
    for x, y in ((6, 4), (9, 2), (12, 3), (15, 5)):
        a.rect(x, y, x + 1, 13)
    a.poly([(6, 12), (17, 12), (17, 17), (14.5, 22), (8.5, 22), (6, 19)])
    a.path([(3, 12), (6.5, 17.5)], 2.6)


@clay
def gather(a):
    # a sickle and a stalk of grain
    a.arc(10, 10, 7.6, 150, 372, 3)
    a.poly([(16, 11), (19.2, 11), (14.4, 17.6), (13.4, 17)])
    a.line(5, 14, 2.6, 21.4, 3.2)
    a.line(18.5, 22, 18.5, 14, 1.6)
    for y in (13, 16):
        a.disc(20.6, y + 1, 1.3, 1.9)
        a.disc(16.6, y + 2.5, 1.2, 1.7)


@clay
def repair(a):
    hammer(a)
    # a crack being mended: plank with nails
    a.rect(12, 18, 21, 20)
    a.dots([(14, 19), (19, 19)], None)


@clay
def build(a):
    hammer(a)
    for x, y in ((14, 20), (18, 20), (16, 17)):
        a.rect(x, y, x + 2, y + 1)


@clay
def to_arms(a):
    # the alarm bell
    a.rect(10, 1, 13, 3)
    a.poly([(8, 5), (10, 3), (14, 3), (16, 5), (17.5, 14), (20.5, 17.4), (20.5, 19), (3.5, 19), (3.5, 17.4), (6.5, 14)])
    a.disc(12, 20.4, 2.6, 2)
    a.arc(12, 9, 10, 155, 205, 1.6)
    a.arc(12, 9, 10, -25, 25, 1.6)


@clay
def back_to_work(a):
    # a pick, and an arrow turning back
    a.arc(12, 16, 12.5, 232, 308, 3.2)
    a.line(12, 4, 12, 13, 2.8)
    a.arc(12, 16, 5.5, -60, 120, 2.4)
    a.arc(12, 16, 5.5, 120, 180, 2.4)


@clay
def garrison(a):
    # into the tower
    tower(a, 11, 22, 1, 21)
    a.rect(15, 15, 18, 21, None)
    arrow(a, 0.5, 14, 10, 14, 3, 9, 5)


@clay
def leave(a):
    tower(a, 1, 12, 1, 21)
    a.rect(5, 15, 8, 21, None)
    arrow(a, 14, 14, 23.5, 14, 3, 9, 5)


@clay
def rally(a):
    # the flag on its spot
    a.rect(8, 2, 9, 19)
    a.poly([(10, 2), (20.5, 6.5), (10, 11)])
    a.disc(9, 19.5, 6.5, 2.6)
    a.disc(9, 19.5, 4, 1.1, None)
    a.rect(8, 17, 9, 19)


@clay
def demolish(a):
    # a broken wall with loose bricks, a mallet over it
    a.rect(1, 18, 13, 21)
    a.rect(1, 14, 9, 17)
    a.rect(1, 10, 5, 13)
    a.rect(1, 13, 5, 13, None)
    a.rect(1, 17, 9, 17, None)
    a.dots([(5, 14), (5, 15), (5, 16), (3, 18), (3, 19), (3, 20), (3, 21), (9, 18), (9, 19), (9, 20), (9, 21)], None)
    a.poly([(16, 19), (19, 18), (20, 21), (16, 22)])
    a.line(10.5, 12.5, 17, 6, 2.4)
    a.line(13.5, 2.5, 20.5, 9.5, 5.4)


@clay
def upgrade(a):
    # a big arrow up over a course of brick
    a.poly([(12, 1), (20, 9.5), (15, 9.5), (15, 15), (9, 15), (9, 9.5), (4, 9.5)])
    a.rect(3, 17, 11, 19).rect(13, 17, 20, 19)
    a.rect(3, 21, 6, 22).rect(8, 21, 15, 22).rect(17, 21, 20, 22)


def _gate(a):
    a.rect(1, 3, 4, 21).rect(19, 3, 22, 21).rect(1, 2, 22, 5)
    for x in (1, 6, 11, 16, 21):
        a.rect(x, 0, x + 1, 2)


@clay
def gate_closed(a):
    _gate(a)
    for x in (6, 9, 12, 15):
        a.rect(x, 7, x + 1 + (x == 15), 21)
    a.rect(6, 12, 17, 14)


@clay
def gate_open(a):
    _gate(a)
    a.poly([(5, 7), (8.4, 9), (8.4, 22), (5, 22)], MID)
    a.poly([(19, 7), (15.6, 9), (15.6, 22), (19, 22)], MID)
    arrow(a, 12, 22, 12, 9.5, 2, 5, 4)


# stances
@clay
def stance_normal(a):
    # standing easy: a shield with a spear beside it
    shield(a, 9, 4, 14, 18)
    a.disc(9, 11.5, 2.6, 2.6, None)
    a.disc(9, 11.5, 1.1)
    a.rect(19, 6, 20, 21)
    a.poly([(20, 0), (22.4, 5), (20, 7.5), (17.6, 5)])


@clay
def stance_aggressive(a):
    # a sword swung forwards
    sword(a, 3, 21, 21, 3, 3.6)
    a.line(1, 5, 9, 5, 2)
    a.line(3, 9, 8, 9, 2)
    a.line(1, 1.9, 13, 1.9, 1.9)


@clay
def stance_guard(a):
    # a shield set down inside its ring
    shield(a, 12, 1, 13, 16)
    a.rect(11, 4, 12, 12, None).rect(8, 7, 15, 8, None)
    a.arc(12, 16.5, 9.6, 10, 170, 2.2)
    a.poly([(1, 18.5), (3.6, 14), (6, 18.6)])
    a.poly([(23, 18.5), (20.4, 14), (18, 18.6)])


@clay
def auto(a):
    # round and round
    for k in (0, 180):
        a.arc(12, 12, 7.8, k + 8, k + 135, 3.2)
        t = math.radians(k + 8)
        cx, cy = 12 + math.cos(t) * 7.8, 12 + math.sin(t) * 7.8
        s = 1 if k == 0 else -1
        a.poly([(cx - 4.6, cy + s * 0.6), (cx + 4.6, cy + s * 0.6), (cx + s * 0.4, cy - s * 5)])


@clay
def trade(a):
    # one there, one back
    arrow(a, 2, 7, 22, 7, 3.2, 10, 6)
    arrow(a, 22, 17, 2, 17, 3.2, 10, 6)


@clay
def send(a):
    # a jar handed over
    a.rect(4, 2, 11, 3)
    a.rect(6, 4, 9, 5)
    a.disc(8, 11.5, 6.2, 6.4)
    a.rect(6, 17, 9, 19)
    a.rect(4, 10, 11, 10, None)
    arrow(a, 14.5, 12, 23.5, 12, 3, 9, 5)


@clay
def train(a):
    # a soldier's helmet with its crest
    a.arc(12, 11, 9, 180, 330, 3)
    a.poly([(6, 13), (6.6, 8.6), (9, 6.4), (15, 6.4), (17.6, 9), (18, 13), (18, 21), (14.5, 21), (13.4, 14.4), (10.6, 14.4), (9.6, 21), (6, 21)])
    a.rect(8, 11, 10, 12, None).rect(13, 11, 15, 12, None)


@clay
def research(a):
    # a tablet full of wedge marks
    a.poly([(5, 1), (19, 1), (20, 3), (20, 20), (18, 22), (6, 22), (4, 20), (4, 3)])
    for y in (4, 9, 14):
        for x in (7, 11, 15):
            a.rect(x, y, x + 2, y, None)
            a.dots([(x + 1, y + 1), (x + 1, y + 2)], None)
    a.rect(7, 19, 12, 19, None)


@clay
def produce(a):
    # the kiln's fire
    a.poly([(12, 0.5), (14.6, 5), (18.6, 9), (20, 14), (18, 19.4), (14, 22), (10, 22), (6, 19.4), (4, 14.5), (5.6, 10), (8, 11.6), (9, 6)])
    a.poly([(12.4, 11), (15.4, 15), (15, 19), (12.4, 20.4), (9.4, 19), (9, 16), (11, 15)], None)


@clay
def cancel(a):
    a.disc(12, 12, 10)
    a.disc(12, 12, 7.2, 7.2, None)
    a.line(5.6, 5.6, 18.4, 18.4, 3)


@clay
def rotate(a):
    # turn what is being placed
    a.arc(12, 13, 8, -45, 225, 3)
    a.poly([(12.5, 1), (12.5, 11), (19.6, 6)])
    a.rect(10, 11, 13, 14)


# ------------------------------------------------------------------ clay: groups of commands
@clay
def economy(a):
    # a mud-brick house
    a.poly([(1, 11), (12, 1.4), (23, 11), (20.6, 13), (12, 5.6), (3.4, 13)])
    a.poly([(4, 13.6), (12, 7), (20, 13.6), (20, 22), (4, 22)])
    a.rect(10, 15, 13, 21, None)


@clay
def military(a):
    sword(a, 3, 21.5, 21, 2.5, 2.8)
    b = Art(24)
    sword(b, 3, 21.5, 21, 2.5, 2.8)
    b.flip()
    src, px = b.img.load(), a.img.load()
    for y in range(24):
        for x in range(24):
            if src[x, y][3]:
                px[x, y] = src[x, y]


@clay
def walls(a):
    # a battlement of cut brick
    for x in (1, 9, 17):
        a.rect(x, 3, x + 5, 8)
    a.rect(1, 8, 22, 20)
    a.rect(1, 12, 22, 12, None).rect(1, 16, 22, 16, None)
    for x, y in ((7, 9), (15, 9), (4, 13), (11, 13), (18, 13), (7, 17), (15, 17)):
        a.rect(x, y, x, y + 2 + (y == 17), None)


@clay
def upgrades(a):
    # our emblem: the sun coming up
    a.arc(12, 16, 3.4, 180, 360, 6.8)
    for k in (-90, -45, -135):
        t = math.radians(k)
        a.line(12 + math.cos(t) * 9, 16 + math.sin(t) * 9, 12 + math.cos(t) * 14, 16 + math.sin(t) * 14, 2.6)
    a.rect(1, 13, 3, 14).rect(20, 13, 22, 14)
    a.rect(1, 18, 22, 19)
    a.rect(5, 21, 18, 22)


@clay
def capital(a):
    # the village centre: a stepped temple with its door
    a.rect(8, 2, 15, 7).rect(4, 8, 19, 13).rect(1, 14, 22, 21)
    a.rect(1, 13, 22, 13, None).rect(4, 7, 19, 7, None)
    a.rect(10, 15, 13, 21, None)


@clay
def leader(a):
    # a crown
    a.poly([(2, 6), (7, 11), (12, 2.4), (17, 11), (22, 6), (20, 18), (4, 18)])
    a.rect(4, 20, 19, 21)
    a.disc(2.4, 5.4, 1.5).disc(21.6, 5.4, 1.5).disc(12, 2.6, 1.7)


# ------------------------------------------------------------------ clay: the frame round the match
@clay
def menu(a):
    for y in (4, 10, 16):
        a.rect(3, y, 20, y + 2)


@clay
def list_(a):
    for y in (3, 9, 15):
        a.rect(2, y, 5, y + 3).rect(8, y, 21, y + 3)
        a.rect(8, y + 3, 21, y + 3, None).rect(2, y + 3, 5, y + 3, None)


@clay
def scoreboard(a):
    # a winner's cup
    a.rect(6, 2, 17, 4)
    a.poly([(6, 4), (18, 4), (17, 11), (14, 14), (10, 14), (7, 11)])
    a.arc(6, 7, 3.4, 80, 280, 2)
    a.arc(18, 7, 3.4, -100, 100, 2)
    a.rect(11, 13, 12, 17).rect(8, 18, 15, 18).rect(6, 19, 17, 21)


@clay
def map_(a):
    # a folded map with a cross on it
    a.poly([(1, 4), (8, 1.6), (15, 5), (23, 2), (23, 19), (15, 22), (8, 18.6), (1, 21)])
    a.line(8.5, 2, 8.5, 19, 1, None).line(15.5, 5, 15.5, 22, 1, None)
    a.path([(3.5, 15), (5.5, 12.5)], 1.4, None).path([(10.6, 12), (13, 13.5)], 1.4, None)
    a.line(17.5, 7.5, 21, 11, 1.4, None).line(21, 7.5, 17.5, 11, 1.4, None)


@clay
def zoom_in(a):
    magnifier(a)
    a.rect(6, 9, 13, 10).rect(9, 6, 10, 13)


@clay
def zoom_out(a):
    magnifier(a)
    a.rect(6, 9, 13, 10)


@clay
def bug(a):
    # a beetle
    a.disc(12, 14, 6, 7.6)
    a.disc(12, 5.4, 3.4, 2.8)
    a.rect(6, 9, 17, 9, None)
    a.rect(12, 10, 12, 20, None)
    a.path([(6.5, 11), (3, 9), (2.6, 6)], 1.8).path([(17.5, 11), (21, 9), (21.4, 6)], 1.8)
    a.rect(1, 14, 6, 15).rect(17, 14, 22, 15)
    a.path([(7, 18), (3.6, 19.6), (3, 22)], 1.8).path([(17, 18), (20.4, 19.6), (21, 22)], 1.8)
    a.path([(10.4, 4), (8, 1.4)], 1.4).path([(13.6, 4), (16, 1.4)], 1.4)


@clay
def back(a):
    arrow(a, 22, 12, 2, 12, 5, 17, 9.5)


@clay
def next_(a):
    arrow(a, 2, 12, 22, 12, 5, 17, 9.5)


@clay
def tick(a):
    a.poly([(2, 12.6), (5.4, 9.2), (9.6, 13.4), (18.8, 3.6), (22.2, 7), (9.6, 20.4)])


@clay
def cross(a):
    a.line(4, 4, 20, 20, 4.8).line(20, 4, 4, 20, 4.8)


@clay
def plus(a):
    a.rect(10, 3, 13, 20).rect(3, 10, 20, 13)


@clay
def minus(a):
    a.rect(3, 10, 20, 13)


@clay
def settings(a):
    # a cog wheel
    for k in range(8):
        t = math.radians(k * 45)
        a.line(12, 12, 12 + math.cos(t) * 10.6, 12 + math.sin(t) * 10.6, 4.4)
    a.disc(12, 12, 7.8)
    a.disc(12, 12, 3.2, 3.2, None)


@clay
def play(a):
    a.poly([(5, 2), (21, 12), (5, 22)])


@clay
def pause(a):
    a.rect(5, 3, 9, 20).rect(14, 3, 18, 20)


@clay
def host(a):
    # my tent with my flag on it: others come here
    a.poly([(12, 7), (23, 22), (1, 22)])
    a.poly([(12, 13), (15.6, 22), (8.4, 22)], None)
    a.rect(11, 0, 12, 8)
    a.poly([(13, 0.4), (20, 2.8), (13, 5.4)])


@clay
def join(a):
    # through the door
    a.rect(11, 1, 22, 3).rect(19, 1, 22, 21).rect(11, 19, 22, 21)
    a.rect(11, 1, 13, 6).rect(11, 17, 13, 21)
    arrow(a, 1, 12, 16.5, 12, 3.4, 11, 6)


@clay
def quit(a):
    a.rect(1, 1, 12, 3).rect(1, 1, 4, 21).rect(1, 19, 12, 21)
    a.rect(10, 1, 12, 6).rect(10, 17, 12, 21)
    arrow(a, 7, 12, 23, 12, 3.4, 11, 6)


@clay
def resign(a):
    # the white flag
    a.rect(3, 1, 5, 22)
    a.poly([(6, 2), (10, 1.6), (14, 3.6), (21, 2.6), (21, 13), (14, 14), (10, 12), (6, 12.4)])
    a.poly([(7, 4), (10, 3.6), (14, 5.6), (19, 4.9), (19, 11.2), (14, 12), (10, 10), (7, 10.4)], None)


@clay
def copy(a):
    frame(a, 2, 2, 14, 16)
    a.rect(7, 6, 21, 22, None)
    a.rect(8, 7, 20, 21)
    for y in (10, 13, 16):
        a.rect(11, y, 17, y, None)


@clay
def folder(a):
    a.poly([(2, 4), (9, 4), (11, 6.6), (21, 6.6), (21, 9), (2, 9)])
    a.rect(2, 9, 21, 19)
    a.rect(4, 9, 21, 9, None)


@clay
def dice(a):
    # a new map by chance
    a.rect(3, 3, 20, 20)
    a.dots([(3, 3), (20, 3), (3, 20), (20, 20)], None)
    for x, y in ((6, 6), (15, 6), (11, 11), (6, 15), (15, 15)):
        a.rect(x, y, x + 2, y + 2, None)


@clay
def add_ai(a):
    # one more opponent
    person(a, 8, 2, w=6, h=13)
    a.rect(16, 8, 18, 16).rect(14, 11, 21, 13)


@clay
def colour_pick(a):
    # a pot of paint and its brush
    a.poly([(3, 10), (17, 10), (15.6, 21.6), (4.4, 21.6)])
    a.rect(2, 9, 17, 11)
    a.line(12, 9, 19.4, 1.6, 3)
    a.rect(6, 14, 8, 18, None)


@clay
def download(a):
    arrow(a, 12, 1, 12, 15.5, 4.6, 14, 7.5)
    a.rect(2, 16, 4, 21).rect(19, 16, 21, 21).rect(2, 19, 21, 21)


@clay
def reset(a):
    a.arc(12.5, 13, 7.8, -140, 130, 3)
    a.poly([(1.6, 2.6), (11.4, 6), (3, 13)])


@clay
def locked(a):
    a.arc(12, 9.4, 5.2, 180, 360, 2.8)
    a.rect(5, 9, 7, 11).rect(16, 9, 18, 11)
    a.rect(4, 11, 19, 21)
    a.rect(11, 14, 12, 18, None).dots([(10, 15), (13, 15), (10, 14), (13, 14)], None)


@clay
def show_me(a):
    # an eye
    a.poly([(0.6, 12), (6, 6.6), (12, 4.8), (18, 6.6), (23.4, 12), (18, 17.4), (12, 19.2), (6, 17.4)])
    a.poly([(3.6, 12), (7.4, 8.4), (12, 7), (16.6, 8.4), (20.4, 12), (16.6, 15.6), (12, 17), (7.4, 15.6)], None)
    a.disc(12, 12, 3.8)
    a.dots([(10, 10), (11, 10), (10, 11)], None)


@clay
def alert(a):
    a.poly([(12, 1), (23, 21.6), (1, 21.6)])
    a.rect(11, 8, 12, 14, None).rect(11, 17, 12, 18, None)


@clay
def view_left(a):
    a.arc(12, 14, 8.4, 200, 340, 3.2)
    a.poly([(0.8, 9.6), (9.2, 13), (2.4, 18.6)])
    a.disc(12, 18, 2.2, 1.8)


@clay
def view_right(a):
    view_left(a)
    a.flip()


@clay
def idle(a):
    # someone sitting with nothing to do
    a.disc(9, 5, 3.4)
    a.poly([(5.4, 9), (11.4, 9), (12.6, 13), (18, 13), (19.4, 14.6), (19.4, 21), (16, 21), (16, 17), (5.4, 17)])
    a.rect(3, 18, 13, 21)
    a.path([(15, 3), (18.4, 3), (15, 7), (18.6, 7)], 1.5)
    a.rect(20, 1, 22, 1).dots([(21, 2)]).rect(20, 3, 22, 3)


@clay
def group(a):
    # three standing together
    for x in (5, 19):
        a.disc(x, 7, 2.6)
        a.poly([(x - 4, 12), (x - 2, 10.4), (x + 2, 10.4), (x + 4, 12), (x + 4, 19), (x - 4, 19)])
    a.disc(12, 5.4, 4.6, 4.4, None)
    a.poly([(5.6, 11), (18.4, 11), (18.4, 22), (5.6, 22)], None)
    a.disc(12, 5.2, 3.2)
    a.poly([(7, 11.6), (9.6, 9.6), (14.4, 9.6), (17, 11.6), (17, 22), (7, 22)])


@clay
def sound(a):
    # a horn
    a.poly([(2, 9), (6, 9), (12, 3), (12, 21), (6, 15), (2, 15)])
    a.arc(12, 12, 5, -48, 48, 2).arc(12, 12, 9.4, -48, 48, 2)


@clay
def video(a):
    frame(a, 1, 3, 22, 17)
    a.rect(9, 18, 14, 19).rect(6, 20, 17, 21)
    a.poly([(5, 15), (10, 8.6), (13, 12), (15, 10), (19, 15)])


@clay
def controls(a):
    # keys
    a.rect(8, 3, 15, 10)
    for x in (0, 8, 16):
        a.rect(x, 12, x + 7 - (x == 16), 19)
    a.rect(11, 5, 12, 8, None).rect(10, 6, 13, 6, None)
    for x in (3, 11, 19):
        a.rect(x, 14, x + 1, 17, None)


@clay
def benchmark(a):
    # a stopwatch
    a.rect(10, 0, 13, 3)
    a.disc(12, 13, 9.6)
    a.disc(12, 13, 6.8, 6.8, None)
    a.line(12, 13, 16, 9, 2.2)
    a.line(18.4, 6.6, 20.6, 4.4, 2.4)


# ------------------------------------------------------------------ colours
W, W_D, W_L = (150, 98, 54), (104, 64, 38), (196, 140, 82)          # wood
GO, GO_D, GO_L = (232, 172, 62), (170, 108, 38), (255, 226, 130)    # gold, bread, grain
ST, ST_D, ST_L = (176, 172, 164), (112, 108, 106), (232, 228, 214)  # steel and stone
RE, RE_D, RE_L = (206, 66, 46), (138, 38, 34), (242, 124, 90)
GR, GR_D, GR_L = (110, 158, 62), (66, 106, 46), (172, 206, 98)
BL, BL_D, BL_L = (70, 134, 178), (44, 86, 130), (150, 206, 226)
CL, CL_D, CL_L = (186, 112, 74), (132, 72, 50), (224, 160, 112)     # wet clay
BR, BR_D, BR_L = (206, 92, 56), (142, 54, 38), (240, 142, 96)       # fired brick
SK, SK_D, SK_L = (212, 172, 118), (156, 112, 70), (242, 214, 166)   # skin, hide, tablet
CO, CO_D, CO_L = (226, 126, 62), (156, 72, 40), (255, 190, 126)     # copper
IC, IC_D, IC_L = (164, 212, 232), (92, 146, 184), (244, 252, 255)   # ice


@colour
def res_food(a):
    # a loaf and a bunch of dates
    a.disc(10, 13.5, 8.6, 6.6, GO)
    a.disc(9.6, 11.4, 7, 3.8, GO_L)
    a.disc(9.6, 12.4, 6.6, 3.6, GO)
    a.poly([(1, 15), (19, 15), (17, 21), (3, 21)], GO_D, True)
    for x in (5, 9, 13):
        a.line(x - 1, 13, x + 1.6, 9, 1.4, GO_D, True)
    a.disc(18, 15.5, 4, 4, RE).disc(17, 14.4, 1.6, 1.6, RE_L)
    a.arc(18, 15.5, 3.4, 10, 100, 1.4, RE_D, True)
    a.line(18, 11.6, 18.6, 8.4, 1.4, W_D)
    a.disc(20.4, 8.6, 2.2, 1.6, GR)


@colour
def res_wood(a):
    # two logs
    for y, x0, x1 in ((2, 4, 15), (12, 2, 13)):
        a.rect(x0, y, x1, y + 8, W)
        a.rect(x0, y, x1, y + 1, W_L)
        a.rect(x0, y + 7, x1, y + 8, W_D)
        a.rect(x0 + 2, y + 4, x0 + 7, y + 4, W_D)
    for cx, cy in ((17, 6.5), (15, 16.5)):
        a.disc(cx, cy, 5, 4.9, W_D)
        a.disc(cx, cy, 4, 3.9, SK_L)
        a.disc(cx, cy, 2.4, 2.4, SK)
        a.disc(cx, cy, 1, 1, W)


@colour
def res_clay(a):
    # a wet lump on a small heap
    a.poly([(1.6, 21), (2.4, 16), (6, 13), (7, 7.6), (11, 4), (16, 5), (18.4, 9), (18, 12.6), (21.4, 15.6), (22.4, 21)], CL)
    a.poly([(1.6, 21), (2, 18.4), (22, 18.4), (22.4, 21)], CL_D, True)
    a.path([(6.6, 13.6), (11, 14.6), (17.6, 12.8)], 1.6, CL_D, True)
    a.path([(8.6, 9), (11, 6.2), (14, 6.4)], 2, CL_L, True)
    a.path([(4, 17), (6.6, 15.4)], 1.6, CL_L, True)
    a.dots([(15, 9), (12, 11), (18, 16), (13, 17)], CL_D, True)


@colour
def res_metal(a):
    # an ox-hide ingot of copper
    a.poly([(1.6, 3), (6, 4), (8, 6), (16, 6), (18, 4), (22.4, 3), (20, 8), (19, 12), (20, 16), (22.4, 21), (18, 20), (16, 18), (8, 18), (6, 20), (1.6, 21), (4, 16), (5, 12), (4, 8)], CO)
    a.poly([(0, 16), (24, 16), (24, 22), (0, 22)], CO_D, True)
    a.poly([(8, 15.6), (6, 17), (18, 17), (16, 15.6)], CO, True)
    a.path([(3, 4.4), (6, 5.4), (8, 7.4), (16, 7.4), (18, 5.4), (21, 4.4)], 1.8, CO_L, True)
    a.path([(6.6, 9), (6.8, 12)], 1.4, CO_L, True)
    a.dots([(12, 10), (13, 10), (10, 13), (15, 12)], (92, 170, 140), True)


@colour
def res_leather(a):
    # a stretched hide
    a.poly([(9, 2), (15, 2), (16, 5), (21.6, 3), (22.4, 7), (18.4, 9.4), (18.4, 14), (22.4, 17), (20.6, 21), (15.4, 18.6), (12, 22.4), (8.6, 18.6), (3.4, 21), (1.6, 17), (5.6, 14), (5.6, 9.4), (1.6, 7), (2.4, 3), (8, 5)], (172, 112, 66))
    a.poly([(10, 5), (14, 5), (16, 8), (16, 15), (12, 19), (8, 15), (8, 8)], (210, 156, 100), True)
    a.poly([(10.5, 7), (13.5, 7), (14, 9), (13.6, 14), (12, 16), (10.4, 14), (10, 9)], (236, 192, 134), True)
    a.path([(3, 20), (8.6, 17.6), (12, 21.4), (15.4, 17.6), (21, 20)], 1.2, (118, 70, 44), True)


@colour
def res_bricks(a):
    # a stack
    for x, y in ((6, 2), (1, 9), (12, 9), (6, 16)):
        a.rect(x, y, x + 9, y + 4, BR).rect(x, y, x + 9, y, BR_L).rect(x, y + 4, x + 9, y + 4, BR_D).rect(x + 9, y + 1, x + 9, y + 4, BR_D)
    a.dots([(9, 4), (13, 5), (4, 11), (17, 12), (9, 18), (14, 19)], BR_D)


@colour
def res_research(a):
    # a clay tablet with wedge marks
    a.poly([(4, 1.6), (19, 1), (20.6, 3), (20, 20), (18, 22.4), (5, 22), (3, 20), (3.4, 4)], SK)
    a.poly([(4, 1.6), (19, 1), (20.6, 3), (3.4, 3.4)], SK_L, True)
    a.rect(3, 3, 4, 19, SK_L, True)
    a.rect(4, 20, 20, 22, SK_D, True).rect(19, 4, 20, 21, SK_D, True)
    dark = (96, 58, 38)
    for y in (5, 10, 15):
        for x in (6, 10, 14):
            if (x, y) != (14, 15):
                a.rect(x, y, x + 2, y, dark).dots([(x + 1, y + 1), (x + 1, y + 2)], dark)


@colour
def season_spring(a):
    # a flower
    a.rect(11, 14, 12, 22, GR_D)
    a.poly([(11, 21), (4, 19), (2.4, 14.6), (8, 15.6)], GR).poly([(13, 21), (20, 19), (21.6, 14.6), (16, 15.6)], GR)
    a.path([(4, 16), (9, 19)], 1.2, GR_L, True).path([(20, 16), (15, 19)], 1.2, GR_L, True)
    pink, pd, pl = (232, 132, 146), (186, 78, 104), (255, 194, 196)
    for k in range(5):
        t = math.radians(-90 + k * 72)
        a.disc(12 + math.cos(t) * 4.6, 8.4 + math.sin(t) * 4.6, 3.3, 3.3, pink)
        a.disc(12 + math.cos(t) * 5.2, 7.8 + math.sin(t) * 5.2, 1.6, 1.6, pl, True)
    a.disc(12, 8.4, 2.9, 2.9, GO).disc(11.4, 7.8, 1.3, 1.3, GO_L)


@colour
def season_summer(a):
    for k in range(8):
        t = math.radians(k * 45)
        c, s = math.cos(t), math.sin(t)
        a.poly([(12 + c * 11 , 12 + s * 11), (12 + c * 6 - s * 2.8, 12 + s * 6 + c * 2.8), (12 + c * 6 + s * 2.8, 12 + s * 6 - c * 2.8)], CO)
    a.disc(12, 12, 6.6, 6.6, GO).disc(11, 11, 4.6, 4.6, GO_L)


@colour
def season_autumn(a):
    # a turned leaf
    a.poly([(12, 1), (14.6, 6), (18, 4.4), (18, 8.6), (22.4, 9), (19.6, 13), (21, 16.4), (15.4, 16.4), (12, 19), (8.6, 16.4), (3, 16.4), (4.4, 13), (1.6, 9), (6, 8.6), (6, 4.4), (9.4, 6)], CO)
    a.poly([(12, 0), (24, 0), (24, 24), (12, 24)], CO_D, True)
    a.poly([(12, 1), (14.6, 6), (18, 4.4), (18, 8.6), (22, 9), (18, 12), (12, 15)], CO, True)
    a.poly([(12, 3), (9.8, 7), (7, 6.6), (7.4, 10), (4, 10), (12, 14)], (250, 172, 72), True)
    a.rect(11, 6, 12, 22, (120, 48, 32))
    a.path([(12, 15), (7, 12)], 1.1, (120, 48, 32), True).path([(12, 15), (17, 12)], 1.1, (120, 48, 32), True)


@colour
def season_winter(a):
    # a snow crystal
    for k in range(6):
        t = math.radians(-90 + k * 60)
        c, s = math.cos(t), math.sin(t)
        a.line(12, 12, 12 + c * 10.8, 12 + s * 10.8, 2.2, IC)
        for side in (-1, 1):
            u = t + side * math.radians(50)
            a.line(12 + c * 6, 12 + s * 6, 12 + c * 6 + math.cos(u) * 3.8, 12 + s * 6 + math.sin(u) * 3.8, 1.8, IC)
    a.disc(12, 12, 3.4, 3.4, IC_L)


# ------------------------------------------------------------------ small ones, typed in pixel by pixel (14x14 + outline)
INKS = {"s": ST, "S": ST_D, "w": ST_L, "g": GO, "G": GO_D, "y": GO_L, "b": W, "B": W_D, "t": W_L, "r": RE, "R": RE_D, "q": RE_L,
        "n": GR, "N": GR_D, "m": GR_L, "l": BL, "L": BL_D, "i": BL_L, "f": SK, "F": SK_D, "c": SK_L, "o": CO, "O": CO_D, "p": CO_L,
        "k": OUT, "K": BR, "J": BR_D, "j": BR_L, "a": CL, "A": CL_D, "e": CL_L, "h": (172, 112, 66), "H": (118, 70, 44), "d": (236, 192, 134)}


def typed(name, text):
    rows = [r.strip() for r in text.strip().split("\n")]
    assert len(rows) <= 14 and all(len(r) <= 14 for r in rows), name
    w = max(len(r) for r in rows)
    SMALL[name] = lambda a: a.rows(1 + (14 - w) // 2, 1 + (14 - len(rows)) // 2, rows, INKS)


typed("stat_attack", """
    ...........www
    ..........wws.
    .........wwsS.
    ........wwsS..
    .......wwsS...
    ......wwsS....
    gg...wwsS.....
    .gg.wwsS......
    .Gggwss.......
    ..GggS........
    ..bGgg........
    .bB.Ggg.......
    gG...Gg.......
    GG............
""")
typed("stat_range", """
    ....ttt.......
    ...c..ttb.....
    ...c....tb....
    ...c.....tb...
    ...c......tb..
    ...c......tb..
    r..c......tbw.
    rrbbbbbbbbbsww
    r..c......tbw.
    ...c......tb..
    ...c.....tb...
    ...c....tb....
    ...c..ttb.....
    ....ttt.......
""")
typed("stat_armor", """
    oooooooooooo
    opppoooooooO
    opooorroooOO
    opoorrrroooO
    opoorrrroooO
    opooorroooOO
    opoooooooOoO
    ooooooooooOO
    .ooooooooOO.
    .ooooooooOO.
    ..ooooooOO..
    ...ooooOO...
    ....ooOO....
    .....OO.....
""")
typed("stat_speed", """
    ....hhhh......
    ....dhhh......
    ....hhhh......
    w...dhhh......
    ww..hhhh......
    .www.hhhh.....
    wwwwwhhhhh....
    .wwwhhhhhhhh..
    ..wwhhdhhhhhhh
    ....hhhhhhhhhh
    ....HHHHHHHHHH
    ....HH...HHHHH
""")
typed("stat_life", """
    ..rrr....rrr..
    .rqqrr..rrrrr.
    rqqrrrrrrrrrrr
    rqrrrrrrrrrrRr
    rqrrrrrrrrrrRR
    rrrrrrrrrrrrRR
    .rrrrrrrrrrRR.
    ..rrrrrrrrRR..
    ...rrrrrrRR...
    ....rrrrRR....
    .....rrRR.....
    ......RR......
""")
typed("stat_food", """
    ...gg....gg...
    ..gyyg..gyyg..
    ...gg....gg...
    .gg.gg..gg.gg.
    gyyg.gggg.gyyg
    .ggg..yy..ggg.
    ...gg.gg.gg...
    .gg..gggg..gg.
    gyyg..GG..gyyg
    .gggg.GG.gggg.
    ....ggGGgg....
    ......GG......
    ......GG......
    ......GG......
""")
typed("stat_carry", """
    .....bbb......
    ....b...b.....
    ....HddH......
    ....BBBBB.....
    ...hhhhhhh....
    ..hddhhhhhh...
    .hddhhhhhhhH..
    .hdhhhhhhhhH..
    hdhhhhhhhhhhH.
    hdhhhhhhhhhHH.
    hhhhhhhhhhhHH.
    hhhhhhhhhhHHH.
    .hhhhhhhHHHH..
    ..HHHHHHHHH...
""")
typed("stat_sight", """
    ....cccccc....
    ..cwwwwwwwwc..
    .cwwwLLLLwwwc.
    cwwwLllllLwwwc
    cwwLlwkkllLwwc
    cwwLlkkkklLwwc
    cwwLllkkllLwwc
    .cwwLllllLwwc.
    ..cwwLLLLwwc..
    ....cccccc....
""")
typed("stat_workers", """
    ..sssssss.....
    .sS.bb..ss....
    .S..bb...s....
    ....bb...S....
    ....tb........
    ....tb..gggg..
    ....tb.gyyygg.
    ....tb.ggggGG.
    ....tb..gGG...
    ....tb.gyygg..
    ....tbgyyyggg.
    ....tbggggggGG
    ....bB.gggGGG.
    ....BB........
""")
typed("stat_people", """
    ...cff........
    ...fffF.ff....
    ...fffFfffF...
    ....fF.fffF...
    ..lllll.fF....
    .lilllLLrrrr..
    .lilllLLrrrrR.
    .lilllLLrrrrR.
    .lilllLLrrrrR.
    .lilllLLrrrrR.
    .lllllLLrrrRR.
    .LLLLLLLRRRR..
""")
typed("stat_soldiers", """
    .....rrrr.....
    ...rrrrrrrr...
    ..rrRooooRrr..
    ..rooppoooOr..
    ..oppooooooO..
    .opoooooooooO.
    .opoooooooooO.
    .okkkooookkkO.
    .okkkkookkkkO.
    .opookookoooO.
    .opookookoooO.
    .opookookoooO.
    ..ooo.kk.oOO..
    ..oo......OO..
""")
typed("stat_time", """
    bbbbbbbbbb
    .BBBBBBBB.
    .iwwwwwwl.
    .iyyyyyyl.
    ..iyyyyl..
    ...iyyl...
    ....yg....
    ...iygl...
    ..i.yg.l..
    .i..yg..l.
    .iyyyyggl.
    .iyyygggl.
    .bbbbbbbb.
    BBBBBBBBBB
""")
typed("stat_bonus", """
    ...ww.........
    ..wwss........
    ..wwss........
    ..wwss........
    ..wwss........
    ..wwss...nn...
    ..wwss...nn...
    ..wwss.nnnnnn.
    gggggggnnnnnn.
    GGGGGGG..nn...
    ...bB....nn...
    ...bB.........
    ...bB.........
    ..gggG........
""")
typed("stat_cooldown", """
    .......ggg....
    ...ggg..ggg...
    .ggyyy...ggg..
    .gy.......gg..
    gg........ggg.
    gg......gggggg
    gg.......gggg.
    gg........gg..
    ggg...........
    .ggg......gg..
    ..gggg..ggGG..
    ...GGGGGGGG...
    .....GGGG.....
""")
typed("stat_heal", """
    .....nnnn.....
    ....nmmmnN....
    ....nmnnnN....
    ....nmnnnN....
    .nnnnmnnnnnnn.
    nmmmmmnnnnnnnN
    nmnnnnnnnnnnnN
    nnnnnnnnnnnnNN
    .NNNnnnnnNNNN.
    ....nnnnnN....
    ....nnnnnN....
    ....nnnnNN....
    .....NNNN.....
""")
typed("stat_house", """
    ......cc......
    .....cffc.....
    ....cffffF....
    ...cffffffF...
    ..cffffffffF..
    .cffffffffffF.
    cFFFFFFFFFFFFF
    .eaaaaaaaaaA..
    .eaaaBBBaaaA..
    .eaaaBBBaaaA..
    .eaaaBBBaaaA..
    .eaaaBBBaaaA..
    .AAAABBBAAAA..
""")
typed("stat_garrison", """
    ws.wws.wws.sS
    wsswwsswwsssS
    wwwwwwwwwsssS
    .wssssssssSS.
    ..wssssssSS..
    ..wsskkssSS..
    ..wskkkksSS..
    ..wskkkksSS..
    ..wsssssSSS..
    ..wssssssSS..
    ..wssBBssSS..
    ..wsBBBBsSS..
    ..wsBBBBsSS..
    ..wsBBBBsSS..
""")
typed("stat_warmth", """
    ......r.......
    ......rr......
    .....rrr......
    ..r..rrrr.....
    ..rrrroorr.r..
    ..rrrooorrrr..
    .rrroooooorr..
    .rroooyooorrr.
    .rrooyyyoorrr.
    .rrooyyyyoorr.
    ..rroyyyyorr..
    ...rroyyorr...
    .BbbbbbbbbbbB.
    BB..BBBBBB..BB
""")
typed("stat_build", """
    ...ssssssS....
    ..swwwwwsSSS..
    ..swssssssSSS.
    ..ssssssssS.S.
    ..SSStbSSS....
    .....tb.......
    .....tb.......
    .....tb.......
    .....tb.......
    .....tb.......
    .....tb.......
    .....tb.......
    .....bB.......
    .....BB.......
""")
typed("stat_idle", """
    ......wwwwwww
    ..........ww.
    .........ww..
    ........ww...
    .......ww....
    ......wwwwwww
    .............
    iiiii........
    ...ii........
    ..ii.........
    .ii..........
    iiiii........
""")
typed("res_food_s", """
    ....ggggg.....
    ..ggyyyyygg...
    .gyyGyyGyyGg..
    .gyGyyGyyGyg..
    ggGggGggGgggg.
    gggggggggggGG.
    gggggggggrrrr.
    GgggggggrqqrrR
    GGGGGGGGrqrrrR
    .GGGGGGGrrrrrR
    ..GGGGGG.RRRR.
""")
typed("res_wood_s", """
    ..tttttttff...
    .bbbbbbbfccf..
    .bbBBbbbfcbf..
    .BBBBBBBfccf..
    ..kkkkkkkff...
    tttttttttff...
    bbbbbbbbfccfff
    bbBBBbbbfcbfcc
    BBBBBBBBfccfcb
    .........ff...
""")
typed("res_clay_s", """
    ......aaa.....
    ....aeeeaa....
    ...aeeaaaaa...
    ...aeaaaAaA...
    ...aaaaaaaA...
    ..aAAaaaaAAa..
    .aeeaAAAAaaaa.
    aeeaaaaaaaaAaA
    aeaaAaaaaaaaaA
    aaaaaaaAaaaaAA
    AAAAAAAAAAAAAA
""")
typed("res_metal_s", """
    oo..........oo
    opo........opo
    .oppppppppppO.
    ..oppooooooO..
    ..opooooooOO..
    ..opooooooOO..
    ..opooooooOO..
    ..oooooooOOO..
    .oooooooooOOO.
    oOO........OOO
    OO..........OO
""")
typed("res_leather_s", """
    .....hhhh.....
    hh...hddh...hh
    hhhhhhddhhhhhh
    .hhhhddddhhhH.
    ..hhddccddhH..
    ...hddccddH...
    ...hddccddH...
    ...hddccddH...
    ..hhddccddhH..
    .hhhhddddhhHH.
    hhhhhhddhhHHHH
    HH...hhhH...HH
    ......HH......
""")
typed("res_bricks_s", """
    ...jjjjjjj....
    ...KKKKKKJ....
    ...KKKKKKJ....
    ...JJJJJJJ....
    kkkkkkkkkkkkkk
    jjjjjjkjjjjjjj
    KKKKKJkKKKKKKJ
    KKKKKJkKKKKKKJ
    JJJJJJkJJJJJJJ
""")
typed("res_research_s", """
    .cccccccccc.
    ccccccccccfF
    cfBBBfBBBffF
    cffBfffBfffF
    cffBfffBfffF
    cffffffffffF
    cfBBBfBBBffF
    cffBfffBfffF
    cffBfffBfffF
    cffffffffffF
    cfBBBffffffF
    cffBffffffFF
    cffffffffFFF
    .FFFFFFFFFF.
""")


# ------------------------------------------------------------------
def make():
    out = {}
    for name, f in CLAY.items():
        a = Art(24)
        f(a)
        out["ui_" + name] = a.press().img
    for name, f in COLOUR.items():
        a = Art(24)
        f(a)
        out["ui_" + name] = a.outline().img
    for name, f in SMALL.items():
        a = Art(16)
        f(a)
        out["ui_" + name] = a.outline().img
    return out


def sheet(icons, path):
    """Every icon at 2x on the ground it is made for, with its name."""
    cols, cw, ch = 14, 104, 78
    groups = [("clay", ["ui_" + n for n in CLAY]), ("dark", ["ui_" + n for n in COLOUR]), ("dark", ["ui_" + n for n in SMALL])]
    rows = sum(-(-len(names) // cols) for _, names in groups)
    img = Image.new("RGB", (cols * cw, rows * ch), (46, 38, 34))
    d = ImageDraw.Draw(img)
    y = 0
    for ground, names in groups:
        for i, n in enumerate(names):
            x0, y0 = i % cols * cw, y + i // cols * ch
            if ground == "clay":
                d.rectangle([x0 + 22, y0 + 2, x0 + 81, y0 + 61], fill=(206, 170, 118), outline=(92, 62, 40), width=2)
            ic = icons[n].resize((icons[n].width * 2, icons[n].height * 2), Image.NEAREST)
            img.paste(ic, (x0 + 52 - ic.width // 2, y0 + 32 - ic.height // 2), ic)
            d.text((x0 + 52, y0 + 69), n[3:], fill=(220, 210, 190), anchor="mm")
        y += -(-len(names) // cols) * ch
    img.save(path)


if __name__ == "__main__":
    os.makedirs(ROOT, exist_ok=True)
    pictures = make()
    for key, pic in pictures.items():
        pic.save(os.path.join(ROOT, key + ".png"))
    if "--sheet" in sys.argv:
        sheet(pictures, sys.argv[sys.argv.index("--sheet") + 1])
    print("%d interface icons" % len(pictures))
