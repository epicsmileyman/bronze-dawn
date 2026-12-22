"""The small life of the five map types (scripts/game/wildlife.gd): herons, ducks, frogs, lizards, marmots, dragonflies,
butterflies, swallows, an eagle and a vulture (seen from above, 16 headings), and what the wind moves (dust devil, blown
sand, gusts over the grass, mist, cloud shadows). One sheet, mods/core/sprites/wildlife.png, and where each picture is in
it, wildlife.json (name -> [[x, y, w, h] per frame]). Only for looks: smaller than the animals one can hunt.
Things drawn at half size (the wind's: "x2" below) are shown twice as big, like the ground's own pixels.
Run: python3 tools/art/gen_wildlife.py
"""
import json, math, os, random
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "mods", "core", "sprites")
INK = (40, 28, 20)
PAL = {
    "k": INK, "w": (238, 236, 226), "g": (168, 176, 184), "G": (126, 136, 150), "D": (84, 92, 108),
    "y": (226, 170, 62), "o": (206, 122, 44), "b": (150, 112, 74), "B": (112, 80, 54), "t": (196, 160, 112),
    "T": (222, 194, 146), "e": (44, 104, 66), "E": (70, 140, 86), "l": (124, 176, 70), "L": (88, 136, 52),
    "s": (190, 148, 92), "S": (146, 106, 64), "r": (132, 76, 52), "c": (92, 196, 214), "C": (52, 128, 168),
    "i": (214, 238, 244), "n": (30, 34, 58), "N": (52, 62, 104),
}


def art(rows, ink=True):
    """A picture from letters (PAL; '.' = see-through), with the dark line round it that everything standing has."""
    w = max(len(r) for r in rows) + 2
    im = Image.new("RGBA", (w, len(rows) + 2), (0, 0, 0, 0))
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch in PAL:
                im.putpixel((x + 1, y + 1), PAL[ch] + (255,))
    if ink:
        src = im.copy()
        for y in range(im.height):
            for x in range(im.width):
                if src.getpixel((x, y))[3] == 0 and any(
                        0 <= x + a < im.width and 0 <= y + b < im.height and src.getpixel((x + a, y + b))[3]
                        for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    im.putpixel((x, y), INK + (255,))
    return im


S = {}
# ---- standing and swimming (all look to the right; feet or waterline at the bottom)
S["heron"] = [art(r) for r in ([
    ".......wn...",
    "......nwwyyy",
    ".......w....",
    ".......w....",
    "......ww....",
    "....gggw....",
    "..Ggggggw...",
    ".DGGggggg...",
    "DDDGGggg....",
    "..DD.Gg.....",
    ".....y.y....",
    ".....y.y....",
    ".....y.y....",
    ".....y.y...."], [
    "............",
    "............",
    "......nwn...",
    "......wwwyyy",
    "......ww....",
    "....ggww....",
    "..Gggggww...",
    ".DGGggggg...",
    "DDDGGggg....",
    "..DD.Gg.....",
    ".....y.y....",
    ".....y.y....",
    ".....y.y....",
    ".....y.y...."], [
    "............",
    "............",
    "............",
    "............",
    "....ggg.....",
    "..Gggggww...",
    ".DGGggggww..",
    "DDDGGgg..ww.",
    "..DD.Gg..wwn",
    ".....y.y..wy",
    ".....y.y...y",
    ".....y.y...y",
    ".....y.y....",
    ".....y.y...."])]
S["heron_fly"] = [art(r) for r in ([
    "....DD........",
    "....DGG.......",
    ".....GGg......",
    ".....GGgg.....",
    "yyyDgggggwwn..",
    "....ggggggwyyy"], [
    "..............",
    "yyyDgggggwwn..",
    "....ggggggwyyy",
    ".....GGgg.....",
    "....DGG.......",
    "....DD........"])]
S["duck"] = [art(r) for r in ([
    ".......ee..",
    ".......eeyy",
    "k.....www..",
    "wggggGrrr..",
    ".gggGGrrr..",
    "..ggggrr..."], [
    "...........",
    ".......ee..",
    "k......eeyy",
    "wggggGwrr..",
    ".gggGGrrr..",
    "..ggggrr..."], [
    "...kw......",
    "...ggg.....",
    "..gggGr....",
    "..ggGrr....",
    "..gggrr....",
    "..........."])]
S["hen"] = [art(r) for r in ([
    ".......bb..",
    ".......bBoo",
    "B.....tb...",
    "tbBbBbtt...",
    ".bbBbBtt...",
    "..ttttt...."], [
    "...........",
    ".......bb..",
    "B......bBoo",
    "tbBbBbtt...",
    ".bbBbBtt...",
    "..ttttt...."], [
    "...Bt......",
    "...bbb.....",
    "..bBbb.....",
    "..bbBt.....",
    "..bbbt.....",
    "..........."])]
S["duckling"] = [art(r) for r in (["...yy", "...yo", "byyy.", ".yyy."], ["...yy", "b..yo", "yyyy.", ".yyy."])]
S["duck_fly"] = [art(r) for r in ([
    "...GG......",
    "...GGg.....",
    "....Ggg....",
    "wgggggrreee",
    "..gggrr..yy"], [
    "wgggggrreee",
    "..gggrr..yy",
    "....Ggg....",
    "...GGg.....",
    "...GG......"])]
S["frog"] = [art(r) for r in ([
    "...ll..",
    ".Llllk.",
    "LLlllll",
    "LL.L.l."], [
    ".....ll.",
    "..Llllk.",
    ".LLlll.l",
    "LL......"])]
S["lizard"] = [art(r) for r in ([
    "..........ss.",
    "....sSsSssssk",
    "sSSss.s...s..",
    "S....s...s..."], [
    "..........ss.",
    "s...sSsSssssk",
    "SSSss..s.s...",
    "......s...s.."])]
S["marmot"] = [art(r) for r in ([
    "...t.t..",
    "..tbbbt.",
    "..bbkbB.",
    "..bttt..",
    ".bbtTt..",
    ".bbTTtb.",
    ".bbTTt..",
    ".BbTTb..",
    "BBbbbb.."], [
    "..t.t...",
    ".tbbbt..",
    ".Bbkbb..",
    "..tttb..",
    ".bbtTt..",
    ".bbTTtb.",
    ".bbTTt..",
    ".BbTTb..",
    "BBbbbb.."], [
    "........",
    "........",
    "........",
    ".....t..",
    "..bbbbb.",
    ".bbbbbkb",
    "Bbbbbbtt",
    "BBbbtTt.",
    ".B.b.b.."], [
    "...t.t..",
    "..tbbbt.",
    "..bbkbB.",
    "..bttt..",
    "........",
    "........",
    "........",
    "........",
    "........"])]
S["marmot_run"] = [art(r) for r in ([
    "........t..",
    "..bbbbbbbb.",
    "Bbbbbbbbbkb",
    "Bbbbbbbttt.",
    ".B.b...b.b."], [
    "........t..",
    "..bbbbbbbb.",
    "Bbbbbbbbbkb",
    ".bbbbbbttt.",
    "..Bb..bb..."])]
# (too small for a line round them)
S["dragonfly"] = [art(r, False) for r in (["..iii.iii..", "...iiiii...", "nCcCcCcccNn", ".nnnnnnnnn.", "...iiiii...", "..ii...ii.."],
                                             ["...........", "...iiiiii..", "nCcCcCcccNn", ".nnnnnnnnn.", "....iiii...", "..........."])]
for i, (a, b) in enumerate([("w", "g"), ("y", "o"), ("o", "r"), ("i", "c")]):
    S["butterfly_%d" % i] = [art([r.replace("1", a).replace("2", b) for r in rows], False) for rows in (
        ["11.11", "11k11", ".2k2."], ["1..1.", ".1k1.", "..k.."])]
S["burrow"] = [art([".kkkkkk.", "kkkkkkkk", ".kkkkkk."], False)]


# ---- birds from above, sailing: 16 headings (0 = to the right on screen, then clockwise), flattened like the ground
def bird(polys, size, flat, ink):
    out = []
    Z = 8
    for k in range(16):
        a = k * math.tau / 16
        big = Image.new("RGBA", (size * Z, size * Z), (0, 0, 0, 0))
        d = ImageDraw.Draw(big)
        for col, pts in polys:
            q = []
            for f, s in pts:
                x = f * math.cos(a) - s * math.sin(a)
                y = f * math.sin(a) + s * math.cos(a)
                q.append(((x + size / 2) * Z, (y * flat + size / 2) * Z))
            d.polygon(q, fill=col + (255,))
        im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        for y in range(size):
            for x in range(size):
                cnt = {}
                for yy in range(Z):
                    for xx in range(Z):
                        c = big.getpixel((x * Z + xx, y * Z + yy))
                        if c[3]:
                            cnt[c] = cnt.get(c, 0) + 1
                if sum(cnt.values()) >= Z * Z * 0.4:
                    im.putpixel((x, y), max(cnt, key=cnt.get))
        if ink:
            src = im.copy()
            for y in range(size):
                for x in range(size):
                    if src.getpixel((x, y))[3] == 0 and any(
                            0 <= x + u < size and 0 <= y + v < size and src.getpixel((x + u, y + v))[3]
                            for u, v in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                        im.putpixel((x, y), INK + (255,))
        out.append(im)
    return out


def both(col, pts):
    return [(col, pts), (col, [(f, -s) for f, s in pts])]


# griffon vulture: broad sandy wings with dark flight feathers, a short dark tail, a small pale head
S["vulture"] = bird(
    both((74, 56, 44), [(3, 0), (4, 6), (3, 13), (-1, 16), (-5, 13), (-5, 6), (-4, 0)])
    + both((188, 146, 96), [(3.6, 0), (4.4, 6), (3.2, 12), (0.6, 11), (0, 5), (-1, 0)])
    + [((74, 56, 44), [(-3, -2), (-7.5, -2.8), (-7.5, 2.8), (-3, 2)]), ((160, 118, 76), [(4, -2), (5, 0), (4, 2), (-5, 1.4), (-5, -1.4)]),
       ((232, 214, 184), [(4, -1.3), (7.5, -1), (7.5, 1), (4, 1.3)])], 38, 0.68, True)
# golden eagle: longer brown wings with pale patches, a longer tail with a white band, a golden head
S["eagle"] = bird(
    both((92, 62, 40), [(3, 0), (5, 6), (3.4, 14), (0, 16), (-3.4, 13), (-4, 5), (-3, 0)])
    + both((136, 94, 58), [(3.4, 1), (4.8, 6), (3.6, 11), (1.6, 10), (1, 1)])
    + [((232, 222, 200), [(-3, -1.8), (-7, -3), (-7, 3), (-3, 1.8)]), ((66, 44, 32), [(-6.4, -3), (-9.5, -3.2), (-9.5, 3.2), (-6.4, 3)]),
       ((104, 70, 44), [(4, -2), (5, 0), (4, 2), (-5, 1.6), (-5, -1.6)]), ((216, 162, 78), [(4, -1.5), (7.5, -1.1), (8.5, 0), (7.5, 1.1), (4, 1.5)])],
    38, 0.68, True)
SW = (36, 44, 78)
S["swallow"] = bird(both(SW, [(2, 0), (2.4, 2), (-0.6, 6.5), (-0.6, 3), (-1, 0)])
    + both(SW, [(-1, 0), (-5.6, 1.9), (-3, 0)]) + [((206, 96, 58), [(1.6, -1.1), (3.6, 0), (1.6, 1.1)])], 15, 0.75, False)
S["swallow_in"] = bird(both(SW, [(2, 0), (1.6, 1.8), (-3.6, 3.4), (-1.2, 1.2), (-1, 0)])
    + both(SW, [(-1, 0), (-5.6, 1.4), (-3, 0)]) + [((206, 96, 58), [(1.6, -1.1), (3.6, 0), (1.6, 1.1)])], 15, 0.75, False)

# ---- rings on the water, spreading
rings = []
for rx in (4, 6, 9):
    im = Image.new("RGBA", (21, 11), (0, 0, 0, 0))
    for k in range(80):
        a = k * math.tau / 80
        if rx < 9 or int(k / 6) % 2 == 0:
            im.putpixel((int(10.5 + math.cos(a) * rx), int(5.5 + math.sin(a) * rx * 0.45)), (196, 230, 238, 255))
    rings.append(im)
S["ring"] = rings
# the V behind a swimming duck (looking right)
wake = Image.new("RGBA", (20, 9), (0, 0, 0, 0))
for k in range(17):
    if k % 5 < 4:
        for s in (-1, 1):
            wake.putpixel((18 - k, 4 + int(round(s * (0.8 + k * 0.19)))), (196, 230, 238, 255 if k < 9 else 150))
S["wake"] = [wake]


# ---- the wind's (x2)
def noise(seed):
    r = random.Random(seed)
    g = {}

    def at(x, y):
        def v(i, j):
            if (i, j) not in g:
                g[(i, j)] = random.Random(seed * 7919 + i * 131 + j * 65537).random()
            return g[(i, j)]
        i, j = math.floor(x), math.floor(y)
        u, w = x - i, y - j
        u, w = u * u * (3 - 2 * u), w * w * (3 - 2 * w)
        return (v(i, j) * (1 - u) + v(i + 1, j) * u) * (1 - w) + (v(i, j + 1) * (1 - u) + v(i + 1, j + 1) * u) * w
    return at


BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def soft(w, h, col, seed, scale, gain=1.6, edge=1.0):
    """A soft lump with a ragged, dithered rim."""
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    n = noise(seed)
    for y in range(h):
        for x in range(w):
            dx, dy = (x + 0.5) / w * 2 - 1, (y + 0.5) / h * 2 - 1
            v = (1 - (dx * dx + dy * dy)) * gain + ((n(x / scale, y / scale * 2) * 0.65 + n(x / scale * 2.3 + 9, y / scale * 4.6) * 0.35) - 0.55) * 2.2 * edge
            v = min(v, (1 - (dx * dx + dy * dy)) * 2.5)      # (all gone before the picture's edge)
            if v > (BAYER[y % 4][x % 4] + 0.5) / 16 * 0.55:
                im.putpixel((x, y), col + (255,))
    return im


S["cloud"] = [soft(170, 84, (14, 22, 44), 3, 30.0), soft(130, 66, (14, 22, 44), 11, 24.0)]


def strip(w, h, col, seed):
    """A long thin veil, thinner and thinner to its rim (in steps, dithered between them)."""
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    n = noise(seed)
    for y in range(h):
        for x in range(w):
            dx, dy = (x + 0.5) / w * 2 - 1, (y + 0.5) / h * 2 - 1
            dy += math.sin(x / w * 5 + seed) * 0.25
            v = max(0.0, 1 - dx * dx) * max(0.0, 1 - dy * dy * 1.9) * (0.35 + 0.95 * n(x / 26.0, y / 5.0))
            lv = min(7, int(v * 8 + (BAYER[y % 4][x % 4] + 0.5) / 16))
            if lv > 0:
                im.putpixel((x, y), col + (int(lv / 7 * 255),))
    return im


S["mist"] = [strip(168, 24, (232, 242, 246), 5), strip(136, 20, (232, 242, 246), 8)]


def wind(size, col, seed, across):
    """Dashes along the wind, 16 headings: loose ones (8 do: half a turn on they look the same) or in a band across it."""
    out = []
    for k in range(16 if across else 8):
        a = k * math.pi / 8
        im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        r = random.Random(seed)
        ca, sa = math.cos(a), math.sin(a)
        for i in range(46 if across else 13):
            if across:
                s, f, ln = r.gauss(0, 0.4) * size * 0.55, r.gauss(0, 0.085) * size, r.randint(2, 4)
                f -= (s / size) ** 2 * size * 0.5          # (the middle of a gust runs ahead)
            else:
                s, f, ln = r.uniform(-0.2, 0.2) * size, r.gauss(0, 0.2) * size, r.randint(4, 9)
            for j in range(ln):
                x = size / 2 + (f + j) * ca - s * sa
                y = size / 2 + (f + j) * sa + s * ca * 0.62
                if 1 <= x < size - 1 and 1 <= y < size - 1:
                    im.putpixel((int(x), int(y)), col + (255 if 0 < j < ln - 1 else 150,))
        out.append(im)
    return out


S["gust"] = wind(34, (244, 240, 176), 21, True)
S["sand"] = wind(36, (255, 238, 200), 22, False)
dev = []
for f in range(4):
    im = Image.new("RGBA", (26, 40), (0, 0, 0, 0))
    r = random.Random(77)
    for i in range(210):
        h = r.random() ** 1.25
        rad = 1.6 + h * 9.0
        a = r.random() * math.tau + f * math.tau / 4 / (1 + (i % 2))
        x = 13 + math.cos(a) * rad + math.sin(h * 5 + 0.6) * 2.0
        y = 37 - h * 34 + math.sin(a) * rad * 0.3
        c = (214, 176, 118) if math.sin(a) > 0.1 else (176, 138, 88)
        if r.random() < 0.16:
            c = (244, 216, 164)
        for w in range(3 if h > 0.3 else 2):
            if 0 <= x + w < 26 and 0 <= y < 40:
                im.putpixel((int(x + w), int(y)), c + (235 - int(h * 130),))
    dev.append(im)
S["devil"] = dev

# ---- the sheet: rows of like height
W = 512
place = {k: [] for k in S}
x = y = row = 0
todo = sorted(((im.height, k, i, im) for k in S for i, im in enumerate(S[k])), key=lambda t: (-t[0], t[1], t[2]))
spots = []
for h, k, i, im in todo:
    if x + im.width + 1 > W:
        x, y, row = 0, y + row + 1, 0
    spots.append((k, i, im, x, y))
    row = max(row, h)
    x += im.width + 1
sheet = Image.new("RGBA", (W, y + row), (0, 0, 0, 0))
for k, i, im, px, py in sorted(spots, key=lambda t: (t[0], t[1])):
    sheet.paste(im, (px, py))
    place[k].append([px, py, im.width, im.height])
sheet.save(os.path.join(OUT, "wildlife.png"))
json.dump(place, open(os.path.join(OUT, "wildlife.json"), "w"), indent=None, separators=(",", ":"))
print("wildlife.png", sheet.size, len(spots), "pictures")
