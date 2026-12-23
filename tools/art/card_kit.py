"""Drawing kit for the picture cards of the Upgrades window (gen_cards.py draws the scenes with it).

A Card is a small picture made of flat shapes with dark outlines, in the manner of an ancient carved and painted
relief. Every shape is drawn once and kept in three layers: its colour, its lines (how deep they are cut) and its
height. From these come both versions: the painted one and the one in bare clay (`painted()`, `relief()`).

Coordinates are art pixels, y down; pixel i covers i..i+1.
"""
import math
import numpy as np
from PIL import Image, ImageDraw

SS = 6      # shapes are cut out at this many times the size, then each pixel is in or out: clean edges, no blur
PX = 2      # saved at 2 screen pixels per art pixel, like the rest of the interface

INK = (40, 22, 18)
SKIN = (190, 114, 72); SKIN_L = (218, 152, 104); SKIN_D = (138, 78, 50)
CREAM = (242, 228, 190); WHITE = (250, 242, 218); OCHRE = (222, 168, 78); RED = (180, 58, 40); RED_D = (124, 38, 32)
BLUE = (46, 90, 150); BLUE_D = (30, 54, 98); TEAL = (66, 142, 140); GREEN = (118, 142, 60); GREEN_D = (72, 102, 50)
BRONZE = (222, 154, 58); BRONZE_L = (252, 214, 120); BRONZE_D = (158, 94, 36); GOLD = (244, 194, 72)
IRON = (146, 158, 168); IRON_L = (212, 220, 222); IRON_D = (92, 100, 112)
WOOD = (150, 94, 50); WOOD_L = (190, 132, 76); WOOD_D = (100, 60, 34)
STONE = (206, 192, 162); STONE_L = (230, 220, 194); STONE_D = (160, 144, 118); MUD = (208, 158, 104); MUD_D = (168, 118, 74)
BRICK = (190, 104, 62); BRICK_D = (150, 76, 46); WATER = (74, 146, 178); WATER_L = (166, 212, 214)
HAIR = (54, 34, 28); HAIR_L = (92, 60, 44); GREY = (178, 168, 152); LEATHER = (156, 90, 48); STRAW = (226, 188, 100)
FIRE = (242, 120, 38); FIRE_L = (255, 214, 96)

# the sky from the top down, then the ground: (sky top, sky low, ground, ground's lit edge)
MOODS = {
    "dawn": ((236, 178, 112), (248, 212, 150), (196, 136, 82), (222, 168, 104)),
    "day": ((142, 194, 194), (196, 220, 200), (190, 164, 96), (214, 194, 122)),
    "green": ((152, 200, 196), (212, 224, 190), (132, 146, 70), (164, 174, 90)),
    "sand": ((240, 214, 160), (248, 230, 186), (218, 172, 104), (236, 200, 132)),
    "dusk": ((172, 84, 62), (222, 130, 78), (120, 72, 50), (156, 96, 62)),
    "night": ((34, 48, 88), (58, 80, 122), (62, 60, 70), (86, 84, 90)),
    "room": ((124, 78, 56), (140, 90, 62), (164, 116, 76), (190, 140, 92)),
    "plaster": ((226, 194, 142), (232, 204, 156), (170, 116, 74), (194, 140, 92)),
}
CLAY = (198, 136, 92); CLAY_LIGHT = (238, 188, 138)


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def dark(c, t=0.24):
    return mix(c, INK, t)


def light(c, t=0.35):
    return mix(c, (255, 246, 214), t)


def lum(c):
    return (c[0] * 0.3 + c[1] * 0.59 + c[2] * 0.11) / 255.0


def grow(m):
    """The mask and its 4 neighbours."""
    r = m.copy()
    r[1:] |= m[:-1]; r[:-1] |= m[1:]; r[:, 1:] |= m[:, :-1]; r[:, :-1] |= m[:, 1:]
    return r


class Card:
    def __init__(self, w=56, h=48):
        self.w, self.h = w, h
        self.rgb = np.zeros((h, w, 3), np.uint8)
        self.cut = np.zeros((h, w))             # how deep a line is cut here (0: no line)
        self.high = np.zeros((h, w))            # 0: the background; above: a shape's own tone in the clay
        self.ops = None                         # inside a group: the shapes waiting for their common outline

    # ---- cutting shapes out
    def _mask(self, draw):
        im = Image.new("L", (self.w * SS, self.h * SS), 0)
        draw(ImageDraw.Draw(im))
        return np.asarray(im.resize((self.w, self.h), Image.BOX)) >= 127

    def m_poly(self, pts):
        q = [(x * SS, y * SS) for x, y in pts]
        return self._mask(lambda d: d.polygon(q, fill=255))

    def m_ell(self, cx, cy, rx, ry):
        return self._mask(lambda d: d.ellipse([(cx - rx) * SS, (cy - ry) * SS, (cx + rx) * SS - 1, (cy + ry) * SS - 1], fill=255))

    def m_limb(self, pts, wide):
        """A bent bar with round ends: wide is one width or one per point."""
        ws = wide if isinstance(wide, (list, tuple)) else [wide] * len(pts)

        def go(d):
            for i, (x, y) in enumerate(pts):
                r = ws[i] / 2.0
                d.ellipse([(x - r) * SS, (y - r) * SS, (x + r) * SS, (y + r) * SS], fill=255)
                if i:
                    x0, y0 = pts[i - 1]
                    n = math.hypot(x - x0, y - y0) or 1.0
                    ux, uy = -(y - y0) / n, (x - x0) / n
                    r0 = ws[i - 1] / 2.0
                    d.polygon([((x0 + ux * r0) * SS, (y0 + uy * r0) * SS), ((x + ux * r) * SS, (y + uy * r) * SS),
                               ((x - ux * r) * SS, (y - uy * r) * SS), ((x0 - ux * r0) * SS, (y0 - uy * r0) * SS)], fill=255)
        return self._mask(go)

    # ---- putting them down
    def shape(self, m, col, line=True, shade=True, clip=None):
        """Fill a mask with a flat colour; a dark line round it, and a darker edge on the side away from the light."""
        if self.ops is not None:
            self.ops.append((m, col, line, shade))
            return m
        self._put(m, col, INK if line is True else line, 1.0, shade, clip)
        return m

    def _put(self, m, col, line, depth, shade, clip):
        if clip is not None:
            m = m & clip
        if line:
            ring = grow(m) & ~m
            if clip is not None:
                ring &= clip
            self.rgb[ring] = line
            self.cut[ring] = depth
            self.high[ring] = 0.5
        self.rgb[m] = col
        self.cut[m] = 0
        self.high[m] = lum(col)
        if shade and m.sum() > 14:
            inner = np.zeros_like(m)
            inner[:-1, :-1] = m[1:, 1:]
            edge = m & ~inner
            edge[-1] = False; edge[:, -1] = False
            self.rgb[edge] = dark(col, 0.26)

    def group(self):
        self.ops = []

    def done(self):
        """End of a group: one dark outline round all of it, softer lines between its parts."""
        ops, self.ops = self.ops, None
        if not ops:
            return
        union = np.zeros((self.h, self.w), bool)
        for m, _c, _l, _s in ops:
            union |= m
        ring = grow(union) & ~union
        self.rgb[ring] = INK; self.cut[ring] = 1.0; self.high[ring] = 0.5
        for m, col, line, shade in ops:
            self._put(m, col, dark(col, 0.62) if line is True else line, 0.75, shade, union)

    def poly(self, pts, col, **k):
        return self.shape(self.m_poly(pts), col, **k)

    def box(self, x0, y0, x1, y1, col, **k):
        return self.shape(self.m_poly([(x0, y0), (x1, y0), (x1, y1), (x0, y1)]), col, **k)

    def ell(self, cx, cy, rx, ry, col, **k):
        return self.shape(self.m_ell(cx, cy, rx, ry), col, **k)

    def limb(self, pts, wide, col, **k):
        return self.shape(self.m_limb(pts, wide), col, **k)

    def dot(self, x, y, col, cut=0.0):
        """One pixel; cut > 0 makes it part of the carving."""
        x, y = int(math.floor(x)), int(math.floor(y))
        if 0 <= x < self.w and 0 <= y < self.h:
            if self.ops is not None:
                m = np.zeros((self.h, self.w), bool)
                m[y, x] = True
                self.ops.append((m, col, None, False))
                return
            self.rgb[y, x] = col
            self.cut[y, x] = cut

    def line(self, x0, y0, x1, y1, col=INK, cut=1.0, step=1, only=None):
        """A 1-pixel line (step 2: dotted); only: stay inside this mask."""
        n = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
        for i in range(0, n, step):
            t = i / max(1, n - 1)
            x, y = int(math.floor(x0 + (x1 - x0) * t + 0.001)), int(math.floor(y0 + (y1 - y0) * t + 0.001))
            if only is None or (0 <= x < self.w and 0 <= y < self.h and only[y, x]):
                self.dot(x, y, col, cut)

    def stamp(self, x, y, rows, pal, flip=False, line=None):
        """Hand-set pixels: one letter per pixel, '.' is empty."""
        by = {}
        for j, r in enumerate(rows):
            for i, ch in enumerate(r[::-1] if flip else r):
                xx, yy = int(x) + i, int(y) + j
                if ch != "." and 0 <= xx < self.w and 0 <= yy < self.h:
                    by.setdefault(ch, []).append((yy, xx))
        whole = np.zeros((self.h, self.w), bool)
        for pts in by.values():
            for p in pts:
                whole[p] = True
        if line and self.ops is None:
            self.shape(whole, (128, 128, 128), line=line, shade=False)
        for ch, pts in by.items():
            m = np.zeros((self.h, self.w), bool)
            for p in pts:
                m[p] = True
            self.shape(m, pal[ch], line=None, shade=False)
            if self.ops is None and pal[ch] == INK:
                self.cut[m] = 1.0

    # ---- backgrounds
    def sky(self, mood, ground=None, sun=None, sun_col=None):
        """Flat sky in three bands and the ground from y = ground down; sun = (x, y, radius)."""
        top, low, gr, lit = MOODS[mood]
        g = self.h if ground is None else ground
        for y in range(self.h):
            t = 0.0 if y < g * 0.38 else (0.5 if y < g * 0.72 else 1.0)
            self.rgb[y] = mix(top, low, t)
        if sun:
            sx, sy, r = sun
            sc = sun_col or mix(low, (255, 236, 170), 0.75)
            self.rgb[self.m_ell(sx, sy, r + 2, r + 2)] = mix(sc, low, 0.55)
            m = self.m_ell(sx, sy, r, r)
            self.rgb[m] = sc
            self.high[m] = 0.8
        if ground is not None:
            self.rgb[g:] = gr
            self.high[g:] = 0.42
            self.rgb[g] = lit
            self.rgb[g - 1] = dark(gr, 0.55); self.cut[g - 1] = 0.7

    def hills(self, pts, col, line=True):
        """A ridge: its points from left to right, closed below."""
        self.poly([(-2, self.h + 2)] + pts + [(self.w + 2, self.h + 2)], col, line=dark(col, 0.4) if line else None, shade=False)

    def speckle(self, seed, box, col, n):
        r = np.random.RandomState(seed)
        for _ in range(n):
            self.dot(r.randint(box[0], box[2]), r.randint(box[1], box[3]), col)

    def bricks(self, m, col, bw=5, bh=3, cut=0.6, ofs=0, dirs=None):
        """Courses of blocks scratched into a mask."""
        ys, xs = np.nonzero(m)
        if not len(ys):
            return
        c = dark(col, 0.34)
        y0 = ys.min()
        for y, x in zip(ys, xs):
            r = (y - y0) // bh
            if (y - y0) % bh == bh - 1 or (x + ofs + (bw // 2 if r % 2 else 0)) % bw == 0:
                self.rgb[y, x] = c
                self.cut[y, x] = cut

    # ---- the two finished versions
    def painted(self):
        return Image.fromarray(self.rgb, "RGB")

    def relief(self):
        """Bare clay: the same lines pressed in, each with a lit edge to its lower right; shapes stand a little
        above the ground, dark things a little darker."""
        out = np.zeros((self.h, self.w, 3), np.uint8)
        hi, cut = self.high, self.cut
        for y in range(self.h):
            for x in range(self.w):
                h = self.high[y, x]
                c = dark(CLAY, 0.17) if h == 0 else mix(dark(CLAY, 0.2), light(CLAY, 0.16), min(1.0, max(0.0, round((h - 0.12) * 4.5) / 3.0)))
                k = cut[y, x]
                if 0 < h < 0.2 and k == 0:          # hair, eyes, hooves
                    c = mix(CLAY, (74, 36, 24), 0.5)
                elif h > 0 and k == 0:              # two colours meeting without a line: a faint step
                    for yy, xx in ((y, x - 1), (y - 1, x), (y, x + 1), (y + 1, x)):
                        if 0 <= yy < self.h and 0 <= xx < self.w and cut[yy, xx] == 0 and hi[yy, xx] - h > 0.17:
                            c = mix(c, (74, 36, 24), 0.24)
                            break
                if k > 0:
                    c = mix(CLAY, (74, 36, 24), 0.28 + 0.6 * k)
                elif x and y and (self.cut[y - 1, x - 1] >= 0.7 or self.cut[y - 1, x] >= 1.0 and self.cut[y, x - 1] >= 1.0):
                    c = mix(c, CLAY_LIGHT, 0.75)
                out[y, x] = c
        return Image.fromarray(out, "RGB")


# ================================================================ heads, set by hand, looking right
# s skin, d mouth/ear, w white of the eye, k black, h hair, H hair's light, b beard, B beard's light, m metal, M its shade,
# L its light, p plume or cloth, P its shade, g gold. (rows, column of the neck, row where the neck ends)
HEADS = {
    "short": (["..hhhh...", ".hhhhhhh.", "hhhhhhhh.", "hhhsssss.", "hhsswkss.", "hhsssssss", ".hssssss.", "..ssssdd.", "..sssss..", "..sss...."], 3, 9),
    "beard": (["..hhhh...", ".hHhhHhh.", "hhhhhhhh.", "hHhsssss.", "hhsswkss.", "hHhssssss", "hhbssbbb.", "hHbbBbdd.", ".hbBbbBb.", "..bbBbbb.", "..Bbbb..."], 3, 9),
    "grey": (["..ssss...", ".ssssss..", "ssssssss.", "hhssssss.", "hhsswkss.", "hhsssssss", ".hbbsbbb.", "..bBbbdd.", "..bbbBbb.", "...bbbb..", "...Bbb..."], 3, 9),
    "bald": (["..ssss...", ".ssssss..", "ssssssss.", "ssssssss.", "ssdswkss.", "ssdssssss", ".sssssss.", "..ssssdd.", "..sssss..", "..sss...."], 3, 9),
    "wig": (["..hhhhh..", ".hhhhhhh.", "hhhhhhhh.", "hhggggggg", "hhhswkss.", "hhhssssss", "hhhsssss.", "hhhsssdd.", "hhhssss..", "hhhsss..."], 4, 9),
    "woman": (["..hhhhh..", ".hhhhhhh.", "hhpppppp.", "hhhsssss.", "hhhswkss.", "hhhssssss", "hhhsssss.", "hhhssspp.", "hhhssss..", "hhhsss...", "hhh......", "hh......."], 4, 9),
    "band": (["..hhhh...", ".hhhhhhh.", "hhhhhhhh.", "ppppppppp", "phsswkss.", "phsssssss", "p.ssssss.", "..ssssdd.", "..sssss..", "..sss...."], 3, 9),
    "wrap": (["..pppp...", ".pppppp..", "pppppppp.", "PPPPPPPPP", "ppsswkss.", "ppsssssss", "ppbbsbbb.", "pppbbbdd.", "ppppbbb..", ".pppp...."], 3, 9),
    "cone": (["....m....", "...Lm....", "...Lmm...", "..LmmmM..", ".LmmmmmM.", ".mmmmmmM.", "gggggggg.", "hhsswkss.", "hHhssssss", "hhbssbbb.", "hHbbBbdd.", ".hbBbbBb.", "..bbBbbb.", "..Bbbb..."], 3, 12),
    "crest": (["..ppppp..", ".ppPpPppp", "pp.Lmm.pp", "p.LmmmmM.", "p.mmmmmM.", ".mmmmmmmM", ".mmswkss.", ".mmssssss", ".mmmssss.", ".mmm.sdd.", "..msss...", "..sss...."], 4, 11),
    "bronze": (["...Lmm...", "..Lmmmm..", ".Lmmmmmm.", ".mmmmmmM.", "gggggggg.", ".mmswkss.", ".mmssssss", ".hmmssss.", "..bbbbdd.", "..bbbbb..", "..sss...."], 4, 10),
    "roman": (["...ppp...", "..Lmmmm..", ".Lmmmmmm.", ".mmmmmmmM", ".mmswkss.", "MmmmsssSS", "MMmmmsss.", "..mmmsdd.", "..msss...", "..sss...."], 4, 9),
    "centurion": (["..ppPpp..", ".ppPpPpp.", "pppPpPppp", "..LmmmM..", ".mmmmmmMM", ".mmswkss.", "MmmmsssSS", "MMmmmsss.", "..mmmsdd.", "..msss...", "..sss...."], 4, 10),
    "nemes": (["..gpgpg..", ".gpgpgpg.", "gpgpgpgpg", "gpgpsssss", "pgpswkss.", "gpgssssss", "pgpgssss.", "gpgpssdd.", "pgpgsss..", ".gpgsb...", ".p...b..."], 4, 9),
    "king": (["...ppp...", "...ppp...", "..ppppp..", "..gggggg.", ".gggggggg", "hHhswkss.", "hhhssssss", "hHbssbbb.", "hhbbBbdd.", "hHbBbbBb.", ".hbbBbbb.", "..BbbBb..", "..bbBbb.."], 3, 10),
}
SMALL = {
    "short": (["..hhh.", ".hhhhh", ".hhsss", ".hsks.", ".sssss", "..sss.", "..ss.."], 3, 6),
    "beard": (["..hhh.", ".hhhhh", ".hhsss", ".hsks.", ".hbsss", ".bbbbb", "..bbb."], 3, 6),
    "wrap": (["..ppp.", ".ppppp", ".PPPPP", ".psks.", ".ppsss", ".ppss.", "..ss.."], 3, 6),
    "bald": (["..sss.", ".sssss", ".sssss", ".ssks.", ".sssss", "..sss.", "..ss.."], 3, 6),
    "wig": (["..hhh.", ".hhhhh", ".hgggg", ".hhks.", ".hhsss", ".hhss.", ".hhs.."], 3, 6),
    "woman": (["..hhh.", ".hhhhh", ".hppps", ".hhks.", ".hhsss", ".hhss.", ".hhs.."], 3, 6),
    "cone": (["...m..", "..Lm..", "..Lmm.", ".LmmmM", ".ggggg", ".hsks.", ".hbsss", ".bbbbb", "..bbb."], 3, 8),
    "bronze": (["..Lmm.", ".LmmmM", ".ggggg", ".mmks.", ".mmsss", "..bbb.", "..ss.."], 3, 6),
    "roman": (["..ppp.", ".LmmmM", ".mmmmM", ".mmks.", "Mmmsss", "..mss.", "..ss.."], 3, 6),
    "crest": ([".pppp.", "pp.mpp", "p.LmmM", ".mmmmM", ".mmks.", ".mmsss", "..mss.", "..ss.."], 3, 7),
}


def bend(a, b, l1, l2, side):
    """Where the elbow or knee is, between a and b; and b itself, pulled in if it is out of reach."""
    dx, dy = b[0] - a[0], b[1] - a[1]
    d = math.hypot(dx, dy) or 0.001
    if d > (l1 + l2) * 0.995:
        k = (l1 + l2) * 0.995 / d
        dx, dy, d = dx * k, dy * k, d * k
        b = (a[0] + dx, a[1] + dy)
    t = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
    h = math.sqrt(max(0.0, l1 * l1 - t * t)) * side
    return (a[0] + dx / d * t - dy / d * h, a[1] + dy / d * t + dx / d * h), b


# hip and the two feet (near, far), from the point between the feet
POSES = {
    "stand": ((0, -13), (-2, 0), (2, 0)),
    "stride": ((0, -12.4), (-5, 0), (5, 0)),
    "walk": ((0, -12.6), (4, 0), (-4, -0.6)),
    "run": ((0, -13), (-8, -4), (6.5, -1)),
    "lunge": ((0, -10.6), (-8.5, 0), (6, 0)),
    "push": ((-1, -11), (-8, 0), (1, 0)),
    "kneel": ((0, -7.4), (-6, -0.5), (4.5, 0)),
    "sit": ((0, -7.2), (6, 0), (7.5, 0)),
    "bend": ((-1, -11.8), (-3, 0), (3, 0)),
    "ride": ((0, -4), (2.5, 5.5), (3.5, 5)),
}


def fig(c, x, y, s=1.0, face=1, pose="stand", near=(4, -14), far=None, head="short", lean=0.0, skin=SKIN, cloth=WHITE, dress="kilt",
        belt=RED, trim=None, mid=None, back=None, hair=HAIR, metal=BRONZE, plume=RED, elbow=1, elbow2=None, nod=0, sash=None, lone=True):
    """A person in side view, 32 pixels tall at s = 1, standing on (x, y), looking right (face 1) or left (-1).
    near, far: where the hands are, from (x, y), as if looking right. mid(near hand, far hand) draws what is held
    in front of the body and behind the near arm; back(near, far) what is behind the body. Returns both hands."""
    def at(p):
        return (x + p[0] * s * face, y + p[1] * s)
    hip0, fn, ff = POSES[pose]
    a = math.radians(lean)
    chest0 = (hip0[0] + math.sin(a) * 8.6, hip0[1] - math.cos(a) * 8.6)
    hip, chest = at(hip0), at(chest0)
    nx, ny = math.cos(a) * face, math.sin(a)       # across the shoulders, to the front
    sh_n = (chest[0] - nx * 2.4 * s, chest[1] - ny * 2.4 * s + 0.6 * s)
    sh_f = (chest[0] + nx * 2.6 * s, chest[1] + ny * 2.6 * s + 0.6 * s)
    en, hn = bend(sh_n, at(near), 5.4 * s, 5.4 * s, elbow * face)
    if far:
        ef, hf = bend(sh_f, at(far), 5.4 * s, 5.4 * s, (elbow if elbow2 is None else elbow2) * face)
    own = lone and c.ops is None
    if own:
        c.group()
    if back:
        back(hn, hf if far else hn)
    dk = mix(skin, INK, 0.16)
    aw = [3.6 * s, 3.0 * s, 2.6 * s]
    if far:
        c.limb([sh_f, ef, hf], aw, dk, shade=False)
    robe = dress in ("robe", "coat")
    for foot, col in ((ff, dk), (fn, skin)):
        f = at(foot)
        ank = (f[0], f[1] - 1.4 * s)
        kn, ank = bend(hip, ank, 6.4 * s, 6.2 * s, -face)
        c.limb([hip, kn, ank], [4.4 * s, 3.5 * s, 2.5 * s], col, shade=False)
        c.poly([(ank[0] - 1.3 * s * face, ank[1] - 0.4), (ank[0] + 1.2 * s * face, ank[1] - 0.4), (ank[0] + 3.4 * s * face, f[1]), (ank[0] - 1.4 * s * face, f[1])],
               col if dress != "coat" else LEATHER, shade=False, line=None)
        if foot is ff and not robe:
            continue
    # the body: broad shoulders seen from the front, as the old carvers did
    tcol = cloth if dress in ("robe", "coat", "tunic") else skin
    if dress in ("scale", "plate"):
        tcol = metal
    wn = 2.9 * s
    body = c.poly([(chest[0] - nx * 4.6 * s, chest[1] - ny * 4.6 * s), (chest[0] + nx * 4.6 * s, chest[1] + ny * 4.6 * s),
                   (hip[0] + wn * face, hip[1] + 0.8 * s), (hip[0] - wn * face, hip[1] + 0.8 * s)], tcol)
    if dress in ("scale", "plate"):
        d2 = dark(metal, 0.42)
        ys, xs = np.nonzero(body)
        for yy, xx in zip(ys, xs):
            if (yy % 2 == 0 and (xx + yy // 2) % 2 == 0) if dress == "scale" else (yy % 3 == 0):
                c.dot(xx, yy, d2)
    if sash:
        c.limb([(chest[0] - nx * 3.6 * s, chest[1] + 0.8 * s), (hip[0] + wn * 0.7 * face, hip[1] - 0.6 * s)], 1.6 * s, sash, line=None, shade=False)
    # the skirt follows the thighs
    kn_n, _ = bend(hip, at((fn[0], fn[1] - 1.4)), 6.4 * s, 6.2 * s, -face)
    kn_f, _ = bend(hip, at((ff[0], ff[1] - 1.4)), 6.4 * s, 6.2 * s, -face)
    if robe:
        fx = sorted([at(fn)[0], at(ff)[0]])
        yb = y - 2.0 * s
        if pose in ("sit", "kneel", "ride"):
            kk = max((kn_n, kn_f), key=lambda k: k[0] * face)
            sk = [(hip[0] - 3.4 * s * face, hip[1] - 1), (hip[0] + 2 * s * face, hip[1] - 2), (kk[0] + 2 * s * face, kk[1] - 1.5 * s),
                  (kk[0] + 2.4 * s * face, yb), (hip[0] - (3 if pose == "sit" else 6) * s * face, yb if pose != "sit" else hip[1] + 3 * s)]
        else:
            sk = [(hip[0] - 3.0 * s, hip[1] - 1), (hip[0] + 3.0 * s, hip[1] - 1), (max(fx[1] + 2.2 * s, hip[0] + 4 * s), yb), (min(fx[0] - 1.8 * s, hip[0] - 4 * s), yb)]
        mk = c.poly(sk, cloth)
        if trim:
            ys, xs = np.nonzero(mk)
            for yy, xx in zip(ys, xs):
                if yy >= int(yb) - 1:
                    c.dot(xx, yy, trim if xx % 2 or yy % 2 else dark(trim))
    else:
        k = 0.86
        pn = (hip[0] + (kn_n[0] - hip[0]) * k, hip[1] + (kn_n[1] - hip[1]) * k)
        pf = (hip[0] + (kn_f[0] - hip[0]) * k, hip[1] + (kn_f[1] - hip[1]) * k)
        lo, hi = (pn, pf) if pn[0] < pf[0] else (pf, pn)
        mk = c.poly([(hip[0] - 3.2 * s, hip[1] - 0.8 * s), (hip[0] + 3.2 * s, hip[1] - 0.8 * s), (hi[0] + 2.9 * s, hi[1]), (hi[0] + 1.6 * s, hi[1] + 1.4 * s),
                     (lo[0] - 1.6 * s, lo[1] + 1.4 * s), (lo[0] - 2.9 * s, lo[1])], cloth)
        if trim:
            ys, xs = np.nonzero(mk)
            for xx in set(xs):
                c.dot(xx, ys[xs == xx].max(), trim)
    if belt:
        c.poly([(hip[0] - 3.3 * s, hip[1] - 1.2 * s), (hip[0] + 3.3 * s, hip[1] - 1.2 * s), (hip[0] + 3.3 * s, hip[1] + 0.6 * s), (hip[0] - 3.3 * s, hip[1] + 0.6 * s)], belt, line=None, shade=False)
    rows, px, py = (HEADS if s >= 0.84 else SMALL)[head]
    w = len(rows[0])
    hx = round(chest[0] + math.sin(a) * 1.6 * s * face)
    hy = round(chest[1]) + (1 if s >= 0.84 else 0) + nod
    hb = GREY if head == "grey" else hair
    pal = {"s": skin, "d": SKIN_D, "w": WHITE, "k": INK, "h": hb, "H": mix(hb, (200, 150, 110), 0.3), "b": hb, "B": mix(hb, (200, 150, 110), 0.3),
           "m": metal, "M": dark(metal, 0.35), "L": light(metal, 0.5), "p": plume, "P": dark(plume, 0.3), "g": GOLD, "S": skin}
    c.stamp(hx - (px if face > 0 else w - 1 - px), hy - py, rows, pal, face < 0)
    if mid:
        mid(hn, hf if far else hn)
    c.limb([sh_n, en, hn], aw, cloth if dress in ("robe", "coat") else skin, shade=False)
    if dress in ("robe", "coat"):
        c.limb([((en[0] + hn[0]) / 2, (en[1] + hn[1]) / 2), hn], 2.4 * s, skin, line=None, shade=False)
    if own:
        c.done()
    return hn, (hf if far else hn)


# ================================================================ things
def staff(c, x0, y0, x1, y1, col=WOOD, wide=1.0):
    c.limb([(x0, y0), (x1, y1)], wide, col, shade=False)


def _dir(a, b):
    n = math.hypot(b[0] - a[0], b[1] - a[1]) or 1.0
    return (b[0] - a[0]) / n, (b[1] - a[1]) / n


def spear(c, a, b, tip=BRONZE, wood=WOOD_L, size=1.0):
    """From the butt a to the point b."""
    ux, uy = _dir(a, b)
    L = 6 * size
    q = (b[0] - ux * L, b[1] - uy * L)
    c.limb([a, q], 1.1, wood, shade=False)
    w = 2.2 * size
    c.poly([b, (q[0] + ux * 2 - uy * w, q[1] + uy * 2 + ux * w), q, (q[0] + ux * 2 + uy * w, q[1] + uy * 2 - ux * w)], tip, shade=False)


def sword(c, a, b, metal=BRONZE, wide=2.2, hilt=GOLD):
    """From the grip a to the point b."""
    ux, uy = _dir(a, b)
    g = (a[0] + ux * 1.5, a[1] + uy * 1.5)
    w = wide / 2
    e = (b[0] - ux * 2.5, b[1] - uy * 2.5)
    c.poly([(g[0] - uy * w, g[1] + ux * w), (e[0] - uy * w, e[1] + ux * w), b, (e[0] + uy * w, e[1] - ux * w), (g[0] + uy * w, g[1] - ux * w)], metal)
    c.limb([(g[0] - uy * 2.3, g[1] + ux * 2.3), (g[0] + uy * 2.3, g[1] - ux * 2.3)], 1.2, hilt, shade=False)
    c.limb([(a[0] - ux * 2, a[1] - uy * 2), g], 1.2, hilt, shade=False)


def axe(c, a, b, metal=BRONZE, size=1.0, side=1, wood=WOOD):
    """Handle from a up to b, the blade near b on the side given."""
    c.limb([a, b], 1.4, wood, shade=False)
    ux, uy = _dir(a, b)
    px, py = -uy * side, ux * side
    p = (b[0] - ux * 1.8, b[1] - uy * 1.8)
    t = size
    c.poly([(p[0] + ux * 1.1, p[1] + uy * 1.1), (p[0] + px * 4.6 * t + ux * 3.4 * t, p[1] + py * 4.6 * t + uy * 3.4 * t), (p[0] + px * 6 * t, p[1] + py * 6 * t),
            (p[0] + px * 4.6 * t - ux * 3.4 * t, p[1] + py * 4.6 * t - uy * 3.4 * t), (p[0] - ux * 1.1, p[1] - uy * 1.1)], metal)


def bow(c, hand, face, size=10.0, pull=None, col=WOOD_L, arrow=True, recurve=False, up=0.0, tip=BRONZE, thick=1.5):
    """Held at hand, aimed to the side `face` (up: radians above level); pull: where the string is drawn to."""
    ca, sa = math.cos(up), math.sin(up)

    def at(f, u):       # f forward, u up, from the hand
        return hand[0] + (f * ca - u * sa) * face, hand[1] - (f * sa + u * ca)
    if recurve:
        side = [(-1.5, 1.0), (-4.5, 0.86), (-1.2, 0.72), (0.4, 0.4), (-0.6, 0.0)]
        side = [(-2.6, 1.0), (-4.2, 0.84), (-1.4, 0.55), (0.6, 0.26), (0, 0)]
    else:
        side = [(-4.2, 1.0), (-1.9, 0.72), (-0.4, 0.38), (0, 0)]
    pts = [at(f, u * size) for f, u in side] + [at(f, -u * size) for f, u in side[-2::-1]]
    p = pull or at(-3.6, 0)
    for e in (pts[0], pts[-1]):
        c.line(e[0], e[1], p[0], p[1], CREAM, 0.8)
    c.limb(pts, thick, col, shade=False)
    if arrow and pull:
        q = at(4, 0)
        c.limb([p, q], 1.0, STRAW, shade=False)
        ux, uy = _dir(p, q)
        c.poly([(q[0] + ux * 3, q[1] + uy * 3), (q[0] - uy * 1.4, q[1] + ux * 1.4), (q[0] + uy * 1.4, q[1] - ux * 1.4)], tip, shade=False)


def arrow(c, a, b, col=STRAW, fl=RED, tip=BRONZE):
    ux, uy = _dir(a, b)
    c.limb([a, b], 1.0, col, shade=False)
    c.poly([(b[0] + ux * 2.4, b[1] + uy * 2.4), (b[0] - uy * 1.5, b[1] + ux * 1.5), (b[0] + uy * 1.5, b[1] - ux * 1.5)], tip, shade=False)
    c.limb([a, (a[0] + ux * 3, a[1] + uy * 3)], 2.0, fl, shade=False)


def round_shield(c, x, y, r, col=BRONZE, rim=None, boss=GOLD, rx=None):
    rx = rx or r
    c.ell(x, y, rx, r, rim or dark(col, 0.2))
    c.ell(x, y, rx - 1.6, r - 1.6, col, line=None)
    if r > 4:
        c.ell(x, y, rx * 0.34, r * 0.34, boss, shade=False)


def tower_shield(c, x, y, w, h, col=LEATHER, spot=CREAM, rim=None):
    """A tall hide shield with a round top, standing on y."""
    pts = [(x - w / 2, y), (x - w / 2, y - h * 0.72), (x - w * 0.3, y - h * 0.94), (x, y - h), (x + w * 0.3, y - h * 0.94), (x + w / 2, y - h * 0.72), (x + w / 2, y)]
    m = c.poly(pts, col)
    if spot:
        c.ell(x - w * 0.12, y - h * 0.68, w * 0.2, h * 0.1, spot, line=None, shade=False)
        c.ell(x + w * 0.16, y - h * 0.36, w * 0.18, h * 0.12, spot, line=None, shade=False)
    return m


def scutum(c, x, y, w, h, col=RED):
    """The legion's curved shield: gold rim, boss and thunderbolt."""
    c.box(x, y, x + w, y + h, GOLD)
    m = c.box(x + 1, y + 1, x + w - 1, y + h - 1, col, line=None)
    cx, cy = x + w / 2, y + h / 2
    if w >= 7:
        c.line(cx, y + 2, cx, y + h - 3, GOLD, 0.7)
        c.line(x + 2, y + 3, cx, cy - 1, GOLD, 0.5); c.line(x + w - 3, y + 3, cx, cy - 1, GOLD, 0.5)
        c.line(x + 2, y + h - 4, cx, cy + 1, GOLD, 0.5); c.line(x + w - 3, y + h - 4, cx, cy + 1, GOLD, 0.5)
    c.ell(cx, cy, 1.9, 1.9, BRONZE_L, shade=False)
    return m


def wheel(c, x, y, r, spokes=6, col=WOOD, rim=WOOD_D, hole=None, turn=0.2):
    """Spoked, or (spokes 0) of solid planks."""
    if spokes:
        m = c.m_ell(x, y, r, r) & ~c.m_ell(x, y, r - 1.9, r - 1.9)
        for i in range(spokes // 2):
            a = turn + math.pi * i / (spokes // 2)
            c.limb([(x - math.cos(a) * (r - 1), y - math.sin(a) * (r - 1)), (x + math.cos(a) * (r - 1), y + math.sin(a) * (r - 1))], 1.2, col, shade=False)
        c.shape(m, rim, shade=False)
        c.ell(x, y, 1.6, 1.6, GOLD, shade=False)
    else:
        c.ell(x, y, r, r, rim)
        m = c.ell(x, y, r - 1.6, r - 1.6, col, line=None)
        for dx in (-0.36, 0.36):
            c.line(x + r * dx, y - r, x + r * dx, y + r, dark(col, 0.45), 0.7, only=m)
        c.line(x - r * 0.7, y - r * 0.45, x + r * 0.7, y - r * 0.45, rim, 0.7, only=m)
        c.line(x - r * 0.7, y + r * 0.45, x + r * 0.7, y + r * 0.45, rim, 0.7, only=m)
        c.ell(x, y, r * 0.22 + 0.6, r * 0.22 + 0.6, GOLD, shade=False)


def jar(c, x, y, w, h, col=BRICK, band=CREAM, handles=False):
    """Standing on y."""
    if handles:
        for d in (-1, 1):
            c.limb([(x + d * w * 0.2, y - h * 0.94), (x + d * w * 0.52, y - h * 0.86), (x + d * w * 0.42, y - h * 0.62)], 1.0, dark(col), shade=False)
    m = c.poly([(x - w * 0.22, y), (x - w * 0.5, y - h * 0.48), (x - w * 0.4, y - h * 0.7), (x - w * 0.2, y - h * 0.82), (x - w * 0.2, y - h * 0.9), (x - w * 0.32, y - h),
                (x + w * 0.32, y - h), (x + w * 0.2, y - h * 0.9), (x + w * 0.2, y - h * 0.82), (x + w * 0.4, y - h * 0.7), (x + w * 0.5, y - h * 0.48), (x + w * 0.22, y)], col)
    if band and c.ops is None:
        yy = y - h * 0.55
        c.line(x - w / 2, yy, x + w / 2, yy, band, 0.6, only=m)
        if h >= 11:
            c.line(x - w / 2, yy + 2, x + w / 2, yy + 2, band, 0.6, step=2, only=m)
    return m


def basket(c, x, y, w, h, fill=None, col=STRAW):
    if fill:
        for i in range(3):
            c.ell(x - w * 0.28 + i * w * 0.28, y - h - 0.2 - (0.9 if i == 1 else 0), w * 0.2, 1.9, fill, shade=False)
    m = c.poly([(x - w * 0.36, y), (x - w / 2, y - h), (x + w / 2, y - h), (x + w * 0.36, y)], col)
    ys, xs = np.nonzero(m)
    for yy, xx in zip(ys, xs):
        if (xx + (yy // 2) * 1) % 3 == 0 and yy > ys.min():
            c.dot(xx, yy, dark(col, 0.34), 0.5)


def tree(c, x, y, h, col=GREEN, r=None, trunk=WOOD):
    r = r or h * 0.34
    c.group()
    c.limb([(x, y), (x + 0.4, y - h * 0.5), (x, y - h * 0.66)], [h * 0.13 + 1.2, h * 0.09 + 1, 1.4], trunk)
    for dx, dy, k in ((-0.62, -0.02, 0.62), (0.66, 0.05, 0.6), (0, -0.42, 0.78)):
        c.ell(x + dx * r, y - h + r * (1.1 + dy), r * k, r * k * 0.86, col if dx <= 0 else dark(col, 0.12))
    c.done()
    for dx, dy in ((-0.8, 0.9), (-0.3, 0.45), (0.1, 1.05), (0.5, 0.7), (-0.2, 1.3), (0.8, 1.2)):
        c.dot(x + dx * r, y - h + r * dy, light(col, 0.4)); c.dot(x + dx * r + 1, y - h + r * dy + 1, dark(col, 0.45), 0.4)


def palm(c, x, y, h, lean=1.5, col=GREEN_D, dates=True):
    top = (x + lean, y - h)
    m = c.limb([(x, y), (x + lean * 0.35, y - h * 0.5), top], [2.6, 1.9, 1.7], WOOD)
    ys, xs = np.nonzero(m)
    for yy, xx in zip(ys, xs):
        if yy % 3 == 0:
            c.dot(xx, yy, WOOD_D, 0.6)
    r = h * 0.36 + 2
    c.group()
    for dx, dy, e in ((-1, 0.55, 0.5), (1, 0.55, 0.5), (-0.95, -0.05, 0.35), (0.95, -0.05, 0.35), (-0.5, -0.62, 0.3), (0.5, -0.62, 0.3)):
        c.limb([top, (top[0] + dx * r * 0.55, top[1] + dy * r * 0.35 - r * 0.22 * e * 2), (top[0] + dx * r, top[1] + dy * r)], [2.0, 2.3, 1.0], col if dy < 0.3 else dark(col, 0.16), shade=False)
    if dates:
        c.ell(top[0] - 1.4, top[1] + 2.0, 1.3, 1.5, OCHRE, shade=False)
        c.ell(top[0] + 1.6, top[1] + 2.0, 1.3, 1.5, OCHRE, shade=False)
    c.done()


def cypress(c, x, y, h, col=GREEN_D):
    c.poly([(x - h * 0.13, y - 1), (x - h * 0.17, y - h * 0.4), (x, y - h), (x + h * 0.17, y - h * 0.4), (x + h * 0.13, y - 1)], col)


def barley(c, x0, x1, y, h=8, col=STRAW, step=3):
    """A stand of ripe corn."""
    for i, x in enumerate(range(int(x0), int(x1), step)):
        hh = h - (i * 5 % 3)
        c.line(x, y - 1, x, y - hh, dark(col, 0.3), 0.8)
        for k in range(3):
            c.dot(x - 1, y - hh + k * 1.0 - (1 if k == 0 else 0), col, 0); c.dot(x + 1, y - hh + k, col, 0)
        c.dot(x, y - hh - 1, light(col), 0)
        c.dot(x + 1, y - 2, GREEN, 0.4)


def tuft(c, x, y, col=GREEN_D):
    c.dot(x, y - 1, col, 0.6); c.dot(x - 1, y - 2, col, 0.6); c.dot(x + 1, y - 2, col, 0.6); c.dot(x + 1, y - 1, col, 0.6); c.dot(x, y - 3, col, 0.4)


def water(c, x0, y0, x1, y1, col=WATER, line=True):
    m = c.box(x0, y0, x1, y1, col, shade=False, line=line)
    for y in range(int(y0) + 1, int(y1), 2):
        for x in range(int(x0), int(x1)):
            if (x + y * 2) % 6 < 3:
                c.dot(x, y + (1 if (x + y * 2) % 6 == 1 and y + 1 < y1 else 0) * 0, WATER_L, 0.45)
    return m


def fire(c, x, y, h, w=None):
    w = w or h * 0.6
    c.poly([(x - w / 2, y), (x - w * 0.55, y - h * 0.4), (x - w * 0.25, y - h * 0.55), (x - w * 0.1, y - h), (x + w * 0.2, y - h * 0.6), (x + w * 0.42, y - h * 0.75), (x + w * 0.52, y - h * 0.3), (x + w / 2, y)], FIRE, shade=False)
    c.poly([(x - w * 0.24, y), (x - w * 0.2, y - h * 0.3), (x, y - h * 0.62), (x + w * 0.24, y - h * 0.25), (x + w * 0.2, y)], FIRE_L, shade=False, line=None)


def smoke(c, x, y, n=4, d=1, col=(150, 122, 108)):
    for i in range(n - 1, -1, -1):
        r = 1.4 + i * 0.75
        c.ell(x + d * (i * 1.7 + (0.8 if i % 2 else 0)), y - i * 3.0, r, r * 0.85, light(col, 0.06 * i), line=None)


def cuneiform(c, m, step=4, col=None, seed=3):
    """Rows of wedges pressed into a mask."""
    r = np.random.RandomState(seed)
    ys, xs = np.nonzero(m)
    if not len(ys):
        return
    for y in range(ys.min() + 1, ys.max() - 0, step):
        x = xs[ys == min(y, ys.max())].min() + 1
        while True:
            k = r.randint(0, 4)
            pts = [[(0, 0), (1, 0), (0, 1)], [(0, 0), (0, 1), (1, 1)], [(0, 1), (1, 0), (2, 1)], [(0, 0), (1, 1), (0, 1)]][k]
            wide = max(p[0] for p in pts) + 2
            if x + wide > xs.max() + 1:
                break
            for dx, dy in pts:
                if y + dy < c.h and x + dx < c.w and m[y + dy, x + dx]:
                    c.dot(x + dx, y + dy, col or dark(MUD, 0.65), 0.9)
            x += wide
    return m


def merlons(c, x0, x1, y, col=MUD, w=3, gap=2, h=3, stepped=False):
    x = x0
    while x + w <= x1 + 0.01:
        if stepped:
            c.poly([(x, y), (x, y - h * 0.5), (x + w * 0.3, y - h * 0.5), (x + w * 0.3, y - h), (x + w * 0.7, y - h), (x + w * 0.7, y - h * 0.5), (x + w, y - h * 0.5), (x + w, y)], col, shade=False)
        else:
            c.box(x, y - h, x + w, y, col, shade=False)
        x += w + gap


def star(c, x, y, col=CREAM):
    c.dot(x, y, col, 0.6)
    c.dot(x - 1, y, mix(col, (58, 80, 122), 0.5)); c.dot(x + 1, y, mix(col, (58, 80, 122), 0.5)); c.dot(x, y - 1, mix(col, (58, 80, 122), 0.5)); c.dot(x, y + 1, mix(col, (58, 80, 122), 0.5))


def bird(c, x, y, col=INK):
    for dx, dy in ((-2, -1), (-1, 0), (0, 1), (1, 0), (2, -1)):
        c.dot(x + dx, y + dy, col, 0.7)


# ================================================================ animals (x: middle of the body, y: the ground)
def _beast(c, x, y, face, s, body, legs, col, wide=(2.9, 2.0), belly=None, hoof=INK):
    def P(p):
        return x + p[0] * s * face, y + p[1] * s
    for i, (a, k, f) in enumerate(legs):
        cc = dark(col, 0.2) if i % 2 == 0 else col
        c.limb([P(a), P(k), P((f[0], f[1] - 1))], [wide[0] * s * 1.25, wide[0] * s * 0.8, wide[1] * s * 0.85], cc, shade=False)
        if hoof:
            q = P(f)
            c.box(q[0] - 1.1 * s, q[1] - 1.3 * s, q[0] + 1.1 * s, q[1], hoof, line=None, shade=False)
    m = c.poly([P(p) for p in body], col)
    return P, m


def ox(c, x, y, face=1, s=1.0, col=(196, 130, 76), yoke=True):
    c.group()
    legs = [((-6.5, -9), (-7.6, -5), (-6.4, 0)), ((-8, -9), (-8.6, -5), (-10, 0)), ((5.5, -9), (6.8, -5), (7.6, 0)), ((4.5, -8), (4.4, -4), (3.2, 0))]
    P, _m = _beast(c, x, y, face, s, [(-10, -14), (-5, -15), (2, -15.4), (5, -18), (9, -16), (9.5, -12), (8, -8), (2, -6.6), (-6, -7.2), (-9.5, -8)], legs, col, (3.2, 2.4))
    c.limb([P((-10, -13)), P((-11.8, -9)), P((-11.4, -4))], 1.1 * s, dark(col, 0.3), shade=False)
    c.poly([P(p) for p in [(8, -17), (12, -17.6), (15.6, -13.4), (16.4, -11), (14.6, -9.8), (12, -11), (8.6, -11)]], col)       # head
    c.limb([P((12, -17)), P((14.4, -19.5)), P((14, -22))], [1.6 * s, 1.3 * s, 0.9 * s], CREAM, shade=False)
    c.poly([P(p) for p in [(11, -17), (8.4, -18.2), (10.2, -15.4)]], dark(col, 0.25), shade=False)
    p = P((13, -14)); c.dot(p[0], p[1], INK)
    p = P((15.6, -11)); c.dot(p[0], p[1], INK)
    if yoke:
        c.limb([P((7.4, -19.4)), P((8.2, -10))], 1.8 * s, WOOD_D, shade=False)
    c.done()
    return P((7.6, -18))


def horse(c, x, y, face=1, s=1.0, col=(166, 98, 58), gallop=True, mane=HAIR, plume=None, bridle=RED, group=True):
    if group:
        c.group()
    if gallop:
        legs = [((-6.5, -9), (-10, -6.5), (-14, -2.5)), ((-7.5, -9), (-9, -4.5), (-12.6, 0)), ((5.5, -9), (10.4, -7.8), (13.4, -4)), ((4.5, -8.6), (9, -5.4), (13, -1))]
    else:
        legs = [((-6.5, -9), (-7.4, -5), (-6, 0)), ((-7.5, -9), (-8.4, -5), (-9.4, 0)), ((5.5, -9), (8.8, -7), (8.2, -2.4)), ((4.5, -9), (4.6, -5), (4.2, 0))]
    c.limb([(x - 9 * s * face, y - 14 * s), (x - 13 * s * face, y - 13 * s), (x - 14.5 * s * face, y - 7 * s)], [1.8 * s, 2.8 * s, 1.0], mane, shade=False)
    P, _m = _beast(c, x, y, face, s, [(-9.5, -13), (-7.5, -15), (-3, -14.4), (3, -14.2), (6, -16), (9.4, -21.6), (12, -22.4), (11.4, -16.6), (9, -11), (6.5, -8), (0, -8), (-6, -7.4), (-9, -8.6)], legs, col, (2.8, 1.8))
    c.poly([P(p) for p in [(8.8, -22), (10.6, -24.6), (12.4, -23.2), (17.4, -18.2), (16.6, -16), (14.6, -16.2), (11.4, -18)]], col)
    c.limb([P((9.6, -23.6)), P((7.2, -20)), P((5, -15.6))], [1.4 * s, 2.2 * s, 1.4 * s], mane, line=None, shade=False)
    p = P((12.4, -21)); c.dot(p[0], p[1], INK)
    if bridle:
        c.line(*P((14.6, -20)), *P((13.6, -17)), bridle, 0.6)
        c.line(*P((13.6, -17.4)), *P((6, -14.6)), bridle, 0.6)
    if plume:
        c.limb([P((10.4, -24.4)), P((10, -28)), P((7.6, -28.6))], [1.6 * s, 2.0 * s, 1.0], plume, shade=False)
    if group:
        c.done()
    return P((0, -14.4))


def donkey(c, x, y, face=1, s=1.0, col=(158, 140, 122), load=None):
    c.group()
    legs = [((-5, -8), (-5.6, -4), (-4.4, 0)), ((-6, -8), (-6.6, -4), (-7.6, 0)), ((4.4, -8), (5.4, -4), (6.4, 0)), ((3.4, -8), (3.2, -4), (2.2, 0))]
    P, _m = _beast(c, x, y, face, s, [(-7.6, -12), (-3, -13), (4, -13), (7.6, -17), (10, -16.4), (8.6, -11), (6, -7.4), (0, -6.6), (-6.4, -7)], legs, col, (2.6, 1.8))
    c.limb([P((-7.6, -11.6)), P((-9.2, -6.6))], [1.0 * s, 1.6 * s], dark(col, 0.4), shade=False)
    c.poly([P(p) for p in [(7, -17.6), (10, -18.4), (14, -14), (13, -12.2), (9.4, -13.6)]], col)
    c.limb([P((8.4, -18)), P((7.4, -22.6))], [1.8 * s, 1.1 * s], col, shade=False)
    c.limb([P((9.6, -18)), P((10, -22.4))], [1.6 * s, 1.0 * s], dark(col), shade=False)
    p = P((10.4, -16)); c.dot(p[0], p[1], INK)
    if load:
        c.ell(*P((-1.4, -11.4)), 4.6 * s, 4.4 * s, load)
        c.line(*P((-1.4, -15.6)), *P((-1.4, -7.6)), dark(load, 0.5), 0.7)
    c.done()


def dog(c, x, y, face=1, s=1.0, col=(206, 160, 104), run=True):
    c.group()
    legs = [((-4, -6), (-6.4, -4.6), (-8.6, -1.6)), ((-4.6, -6), (-6, -3), (-8, 0)), ((3.6, -6), (6.2, -4.8), (8.6, -2)), ((3, -6), (5.4, -3.2), (8, -0.6))] if run else \
           [((-4, -6), (-4.6, -3), (-3.6, 0)), ((-4.6, -6), (-5.4, -3), (-5.4, 0)), ((3.6, -6), (3.6, -3), (4.2, 0)), ((3, -6), (2.8, -3), (2.4, 0))]
    P, _m = _beast(c, x, y, face, s, [(-5.8, -8.4), (-1, -8.4), (3.6, -9.4), (6, -11), (6.6, -8), (4.4, -4.6), (0, -5.8), (-5, -5)], legs, col, (2.0, 1.5), hoof=None)
    c.limb([P((-5.6, -8)), P((-8.4, -9.6)), P((-9.2, -12.4)), P((-7.4, -13))], 1.3 * s, col, shade=False)
    c.poly([P(p) for p in [(4.6, -11.4), (5.4, -14.4), (6.8, -12.4), (8.4, -11.8), (11, -9.8), (10.4, -8.6), (6, -8.4)]], col)
    p = P((7.6, -10.8)); c.dot(p[0], p[1], INK)
    c.line(*P((5, -10)), *P((5.4, -7.6)), RED, 0.6)
    c.done()


def goat(c, x, y, face=1, s=1.0, col=CREAM):
    c.group()
    legs = [((-3.4, -5.4), (-3.8, -3), (-2.8, 0)), ((-4, -5.4), (-4.4, -3), (-5, 0)), ((3.4, -5.4), (3.6, -3), (4.4, 0)), ((2.8, -5.4), (2.6, -3), (2, 0))]
    P, _m = _beast(c, x, y, face, s, [(-5.4, -8.8), (3.4, -9), (5.4, -12), (7, -11), (5, -5), (-4.8, -4.4)], legs, col, (1.9, 1.4))
    c.poly([P(p) for p in [(5, -13.4), (7.4, -13.4), (10, -10.6), (9.2, -9.4), (6, -10.4)]], col)
    c.limb([P((6, -13)), P((4.6, -15.8)), P((2.4, -15.6))], [1.4 * s, 1.1 * s, 0.8 * s], WOOD_D, shade=False)
    c.dot(*P((7.4, -11.9)), INK)
    c.line(*P((8.4, -9)), *P((8.2, -7.6)), dark(col, 0.4))
    c.done()


# ================================================================ little people for the big scenes (feet at x, y)
def mini(c, x, y, cloth=WHITE, skin=SKIN, face=1, pose=0, hair=HAIR, line=True):
    """10 pixels tall. pose 0 stand, 1 pull or push with the arms out in front, 2 a load on the head, 3 an arm raised."""
    rows = [["..hh..", "..hs..", "..ss..", ".ssss.", ".scss.", ".sccs.", "..cc..", ".ccc..", "..s.s.", "..s.s."],
            ["...hh.", "...hs.", "..ss..", ".sssss", ".ss.ss", ".cc...", ".ccc..", ".s.s..", "s...s.", "s...s."],
            [".pppp.", ".pppp.", "s.hh..", "s.hss.", "s.sss.", ".sssss", "..cc..", "..cc..", ".ccc..", "..s.s.", ".s..s."],
            ["....s.", "..hh.s", "..hs.s", "..ssss", ".sss..", ".s.s..", "..cc..", ".ccc..", "..s.s.", "..s.s."]][pose]
    c.stamp(x - 3, y - len(rows), rows, {"h": hair, "s": skin, "c": cloth, "p": MUD_D}, face < 0, line=INK if line else None)
