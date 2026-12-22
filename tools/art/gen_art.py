#!/usr/bin/env python3
"""
Bronze Dawn art generator.

Draws every sprite in the game as original isometric pixel art:
sandy mud-brick buildings with construction stages, small animated units,
resource nodes, ground tiles and carved-stone icons.

Pure magenta (255,0,255) and its darker shades mark TEAM COLOUR. The game
swaps those pixels for each player's colour at load time, so modders should
use the same magenta in their own sprites.

Run:  python3 tools/art/gen_art.py      (needs Pillow)
"""
import contextlib
import os, random
import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites")
TW, TH = 64, 32  # tile size
PX = 2           # size of one art pixel on screen-pixels at 1x zoom (chunkier pixel art)

# ---------------------------------------------------------------- palette
SAND_L = (238, 214, 168); SAND = (220, 188, 136); SAND_D = (184, 148, 102)
WALL_L = (232, 196, 146); WALL = (206, 166, 116); WALL_D = (164, 124, 84)
ROOF = (214, 180, 128); ROOF_D = (182, 146, 98)
OUT = (92, 62, 40)
WOOD = (128, 86, 52); WOOD_D = (84, 54, 32); WOOD_L = (170, 120, 76)
GREEN = (112, 146, 62); GREEN_D = (70, 104, 44); GREEN_L = (150, 180, 80)
SKIN = (204, 146, 96); SKIN_D = (160, 104, 66)
HAIR = (48, 34, 26)
CLOTH = (236, 226, 200); CLOTH_D = (196, 184, 156)
BRONZE = (196, 138, 60); BRONZE_D = (140, 92, 36)
STONE = (168, 160, 148); STONE_D = (118, 112, 104); STONE_L = (204, 198, 188)
MAG = (255, 0, 255); MAG_D = (190, 0, 190); MAG_DD = (130, 0, 130)
DARK = (54, 38, 28)
WATER = (64, 140, 168); WATER_L = (110, 186, 206); WATER_D = (40, 104, 136)
CLAY = (176, 96, 64); CLAY_D = (130, 66, 44); CLAY_L = (204, 128, 88)

rng = random.Random(7)


def pixelate(img):
    """Halve the resolution (keeping dark outlines and magenta), then scale back up 2x."""
    if PX == 1:
        return img
    w, h = img.size
    w2, h2 = (w + 1) // 2, (h + 1) // 2
    px = np.zeros((h2 * 2, w2 * 2, 4), np.uint8)
    px[:h, :w] = np.asarray(img)
    c = px.reshape(h2, 2, w2, 2, 4).transpose(0, 2, 1, 3, 4).reshape(h2, w2, 4, 4)     # each block's 4 pixels
    alpha = c[..., 3]
    seen = alpha > 40
    # the darkest of the solid dark pixels, if any; else the commonest colour (the first of equals)
    light = c[..., :3].sum(axis=-1, dtype=np.int32)
    light[(alpha != 255) | (light >= 200)] = 9999
    code = c.astype(np.uint32) @ np.array([1 << 24, 1 << 16, 1 << 8, 1], np.uint32)
    count = ((code[..., :, None] == code[..., None, :]) & seen[..., None, :]).sum(axis=-1)
    count[~seen] = -1
    pick = np.where(light.min(axis=-1) < 9999, light.argmin(axis=-1), count.argmax(axis=-1))
    out = np.take_along_axis(c, pick[..., None, None], axis=2)[:, :, 0]
    out[seen.sum(axis=-1) < 2] = 0
    return Image.fromarray(out.repeat(2, axis=0).repeat(2, axis=1)[:h, :w].copy())


TOWER_SCALE = 1.5


def tower_big(img):
    """Towers stand on one tile but are drawn half as big again, so they tower over walls and people.
    Scaled before pixelate() so the result is still on the 2x2 art-pixel grid."""
    w, h = img.size
    return img.resize((round(w * TOWER_SCALE), round(h * TOWER_SCALE)), Image.NEAREST)


def save(img, rel):
    p = os.path.join(ROOT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    img.save(p)


def speckle(img, box_poly_mask, cols, n):
    """Sprinkle a few texture pixels inside a mask image."""
    w, h = img.size
    px = img.load(); mk = box_poly_mask.load()
    for _ in range(n):
        x, y = rng.randrange(w), rng.randrange(h)
        if mk[x, y]:
            px[x, y] = rng.choice(cols) + (255,)


def poly(d, pts, fill, outline=None):
    d.polygon([(round(x), round(y)) for x, y in pts], fill=fill, outline=outline)


# ---------------------------------------------------------------- tiles
def diamond(w=TW, h=TH, ox=0, oy=0):
    return [(ox + w / 2, oy), (ox + w - 1, oy + h / 2 - 0.5), (ox + w / 2, oy + h - 1), (ox, oy + h / 2 - 0.5)]


def pixel_diamond_mask(w, h):
    """Exact 2:1 diamond whose rows fit neighbouring tiles with no gaps or overlaps."""
    m = Image.new("1", (w, h))
    px = m.load()
    half = h // 2
    for r in range(h):
        k = r if r < half else h - 1 - r
        hw = 2 * (k + 1)          # half width of this row
        for x in range(w // 2 - hw, w // 2 + hw):
            px[x, r] = 1
    return m


def tile(base, dark, light, n, extra=None):
    w, h = TW // PX, TH // PX
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    mask = pixel_diamond_mask(w, h)
    img.paste(base + (255,), (0, 0), mask)
    d = ImageDraw.Draw(img)
    speckle(img, mask, [dark, light], n // (PX * PX) + 2)
    if extra: extra(img, d, mask)
    return img.resize((TW, TH), Image.NEAREST)


def grass_tufts(img, d, mask):
    px = img.load(); mk = mask.load()
    w, h = img.size
    for _ in range(3):
        x, y = rng.randrange(3, w - 3), rng.randrange(3, h - 2)
        if mk[x, y] and mk[x, y - 2] and mk[x + 1, y - 2]:
            px[x, y] = GREEN_D + (255,); px[x, y - 1] = GREEN + (255,); px[x + 1, y - 2] = GREEN_L + (255,)


def water_waves(img, d, mask):
    px = img.load(); mk = mask.load()
    w, h = img.size
    for _ in range(3):
        x, y = rng.randrange(4, w - 6), rng.randrange(3, h - 3)
        for k in range(3):
            if mk[x + k, y]: px[x + k, y] = WATER_L + (255,)


def make_tiles():
    for i in range(3):
        save(tile((196, 178, 112), (170, 152, 92), (214, 196, 132), 40, grass_tufts), f"tiles/grass_{i}.png")
    for i in range(2):
        save(tile(SAND, SAND_D, SAND_L, 40), f"tiles/sand_{i}.png")
    save(tile((182, 150, 108), (150, 120, 84), (204, 172, 128), 50), "tiles/dirt_0.png")
    for i in range(2):
        save(tile(WATER, WATER_D, WATER, 30, water_waves), f"tiles/water_{i}.png")


# ---------------------------------------------------------------- buildings
class Iso:
    """Maps (u, v, z) footprint coords to image pixels for an n-tile footprint."""
    def __init__(self, n, h):
        self.n, self.h = n, h
        self.W, self.H = n * TW, n * TH + h

    def p(self, u, v, z=0):
        return (self.W / 2 + (u - v) * TW / 2, self.h + (u + v) * TH / 2 - z)

    def new(self):
        return Image.new("RGBA", (self.W, self.H), (0, 0, 0, 0))


FARM_ORGANIC = False     # gen_farms.py: no fence posts/flag (it draws soft edges and the flag)


def pad(iso, d, col=(190, 160, 116)):
    n = iso.n
    poly(d, [iso.p(0, 0), iso.p(n, 0), iso.p(n, n), iso.p(0, n)], col + (255,))


def box(iso, d, a0, b0, a1, b1, z0, z1, top=ROOF, left=WALL_L, right=WALL_D, outline=True):
    """Axis-aligned iso box from (a0,b0) to (a1,b1) in tile units, height z0..z1 px."""
    P = iso.p
    lf = [P(a0, b1, z1), P(a1, b1, z1), P(a1, b1, z0), P(a0, b1, z0)]
    rf = [P(a1, b1, z1), P(a1, b0, z1), P(a1, b0, z0), P(a1, b1, z0)]
    tp = [P(a0, b0, z1), P(a1, b0, z1), P(a1, b1, z1), P(a0, b1, z1)]
    poly(d, lf, left + (255,)); poly(d, rf, right + (255,)); poly(d, tp, top + (255,))
    if outline:
        o = OUT + (255,)
        for a, b in [(tp[0], tp[1]), (tp[1], tp[2]), (tp[2], tp[3]), (tp[3], tp[0]),
                     (lf[3], lf[2]), (lf[2], rf[2]), (lf[0], lf[3]), (rf[1], rf[2]), (lf[1], lf[2])]:
            d.line([tuple(map(round, a)), tuple(map(round, b))], fill=o)
    return lf, rf, tp


def face_rect(iso, d, face, a0, b0, a1, b1, s0, s1, z0, z1, col):
    """Rectangle on a wall face. face 'L' (v=b1 plane) or 'R' (u=a1 plane); s in 0..1 along face."""
    P = iso.p
    if face == "L":
        u0 = a0 + (a1 - a0) * s0; u1 = a0 + (a1 - a0) * s1
        pts = [P(u0, b1, z1), P(u1, b1, z1), P(u1, b1, z0), P(u0, b1, z0)]
    else:
        v0 = b1 - (b1 - b0) * s0; v1 = b1 - (b1 - b0) * s1
        pts = [P(a1, v0, z1), P(a1, v1, z1), P(a1, v1, z0), P(a1, v0, z0)]
    poly(d, pts, col + (255,))


def crenels(iso, d, a0, b0, a1, b1, z, step=0.25):
    """Little merlons along the two front top edges."""
    k = a0
    while k < a1 - 0.05:
        box(iso, d, k, b1 - 0.12, min(k + step * 0.5, a1), b1, z, z + 4, outline=False)
        k += step
    k = b0
    while k < b1 - 0.05:
        box(iso, d, a1 - 0.12, k, a1, min(k + step * 0.5, b1), z, z + 4, outline=False)
        k += step


def scaffold(iso, d, a0, b0, a1, b1, z, foot=None):
    """Poles and rails round the front of a building site; foot = the height they stand at (given: they
    also sort against the walls they stand by, not just by how near they are)."""
    P = iso.p
    if foot is not None:
        for (u, v) in [(a0, b1), (a1, b1), (a1, b0), ((a0 + a1) / 2, b1), (a1, (b0 + b1) / 2)]:
            x, y = P(u, v, foot); x2, y2 = P(u, v, z + 6)
            with prop(d, "pole", u, v, foot, h=z + 6 - foot, rigid=False):
                d.line([(round(x), round(y)), (round(x2), round(y2))], fill=WOOD_D + (255,), width=2)
        for zz in (foot + (z - foot) * 0.45, z + 2):
            with prop(d, "rail", a1, b1, foot, h=zz - foot, rigid=False):
                d.line([tuple(map(round, P(a0, b1, zz))), tuple(map(round, P(a1, b1, zz)))], fill=WOOD + (255,))
                d.line([tuple(map(round, P(a1, b1, zz))), tuple(map(round, P(a1, b0, zz)))], fill=WOOD + (255,))
        return
    for (u, v) in [(a0, b1), (a1, b1), (a1, b0), ((a0 + a1) / 2, b1), (a1, (b0 + b1) / 2)]:
        x, y = P(u, v, 0); x2, y2 = P(u, v, z + 6)
        d.line([(round(x), round(y)), (round(x2), round(y2))], fill=WOOD_D + (255,), width=2)
    for zz in (z * 0.45, z + 2):
        d.line([tuple(map(round, P(a0, b1, zz))), tuple(map(round, P(a1, b1, zz)))], fill=WOOD + (255,))
        d.line([tuple(map(round, P(a1, b1, zz))), tuple(map(round, P(a1, b0, zz)))], fill=WOOD + (255,))


def texture_walls(img):
    px = img.load(); w, h = img.size
    for _ in range(w * h // 30):
        x, y = rng.randrange(w), rng.randrange(h)
        c = px[x, y]
        if c[3] and c[:3] in (WALL_L, WALL, WALL_D, ROOF):
            f = rng.choice([0.9, 0.94, 1.06])
            px[x, y] = tuple(min(255, int(v * f)) for v in c[:3]) + (255,)


def brick_lines(iso, d, lf, rf):
    # faint horizontal mortar lines on wall faces
    pass


def banner(iso, d, face, a0, b0, a1, b1, s, z0, z1):
    face_rect(iso, d, face, a0, b0, a1, b1, s, s + 0.14, z0, z1, MAG)
    face_rect(iso, d, face, a0, b0, a1, b1, s + 0.10, s + 0.14, z0, z1, MAG_D)


def door(iso, d, face, a0, b0, a1, b1, s=0.42, w=0.16, hgt=14):
    face_rect(iso, d, face, a0, b0, a1, b1, s - 0.02, s + w + 0.02, 0, hgt + 2, WOOD_D)
    face_rect(iso, d, face, a0, b0, a1, b1, s, s + w, 0, hgt, DARK)


def windows(iso, d, face, a0, b0, a1, b1, ss, z0, z1):
    for s in ss:
        face_rect(iso, d, face, a0, b0, a1, b1, s, s + 0.06, z0, z1, DARK)


class Prop:
    """A small thing drawn flat on the picture (a flag, a pot, a palm) and the point it stands on."""
    def __init__(self, name, u, v, z=0.0, h=0.0, lift=0.0, wall=False, rigid=True):
        self.name, self.u, self.v, self.z, self.h = name, u, v, z, h
        self.lift, self.wall, self.rigid = lift, wall, rigid


@contextlib.contextmanager
def prop(d, name, u, v, z=0.0, **kw):
    """Everything drawn inside belongs to one prop standing at (u, v, z): it keeps together and moves with
    that point when the view turns (views3d.py). h = how tall it is, lift = drawn later by so much (things
    on the very top), wall = painted on a wall (shows with that wall, copied to the opposite one),
    rigid=False = lines that do turn in 3D and only take their place in the drawing order from this."""
    old = getattr(d, "prop", None)
    if not getattr(d, "recording", False):
        yield
        return
    d.prop = Prop(name, u, v, z, **kw)
    try:
        yield
    finally:
        d.prop = old


def palm(img_d, x, y, s=1.0):
    d = img_d
    for k in range(int(16 * s)):
        d.point((x + k // 6, y - k), fill=WOOD + (255,)); d.point((x + 1 + k // 6, y - k), fill=WOOD_D + (255,))
    tx, ty = x + int(16 * s) // 6, y - int(16 * s)
    for dx, dy in [(-7, 3), (7, 3), (-5, -2), (5, -2), (0, -4), (-8, 0), (8, 0)]:
        d.line([(tx, ty), (tx + dx, ty + dy)], fill=GREEN + (255,), width=2)
        d.point((tx + dx, ty + dy + 1), fill=GREEN_D + (255,))


def civ_walls(iso, d, kind, a0, b0, a1, b1, zt):
    """A civilization's building decoration, drawn on the walls before doors, windows and banners."""
    st = STYLE
    if not st:
        return
    faces = ("L", "R")
    if st.get("stone_base"):
        # Hittite: dressed stone up to about half height, mud brick and a timber beam above
        zs = max(8, int(zt * 0.6))
        for f in faces:
            face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, 0, zs, STONE_L if f == "L" else STONE_D)
            # big irregular blocks: two courses with staggered joints
            for k in range(1, 5):
                face_rect(iso, d, f, a0, b0, a1, b1, k * 0.21, k * 0.21 + 0.02, 0, zs // 2, STONE_D if f == "L" else (96, 92, 86))
                face_rect(iso, d, f, a0, b0, a1, b1, k * 0.21 - 0.1, k * 0.21 - 0.08, zs // 2, zs, STONE_D if f == "L" else (96, 92, 86))
            face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, zs // 2, zs // 2 + 1, STONE_D)
            face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, zs - 2, zs, STONE_D)
            face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, zs, zs + 2, WOOD_D)
    if st.get("panels") and zt >= 16:
        # Mesopotamian recessed wall panels: thin vertical shadow lines up the brickwork
        for f in faces:
            for k in range(1, 8):
                face_rect(iso, d, f, a0, b0, a1, b1, k * 0.125, k * 0.125 + 0.025, 10, zt - 2, WALL_D if f == "L" else (110, 92, 72))
    if st.get("orthostat"):
        # Assyrian: carved stone slabs along the foot of the walls
        for f in faces:
            face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, 0, 9, STONE_L if f == "L" else STONE)
            for k in range(0, 10):
                face_rect(iso, d, f, a0, b0, a1, b1, k * 0.1 + 0.04, k * 0.1 + 0.06, 2, 8, STONE_D)
            face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, 9, 10, STONE_D)
    if st.get("glaze") and zt >= 18:
        # Babylonian: a band of blue glazed brick with yellow rosettes
        zg = int(zt * 0.55)
        for f in faces:
            face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, zg, zg + 6, (40, 84, 170) if f == "L" else (30, 64, 136))
            for k in range(1, 6):
                face_rect(iso, d, f, a0, b0, a1, b1, k * 0.17, k * 0.17 + 0.04, zg + 2, zg + 4, (236, 200, 90))
    if st.get("cornice"):
        # Egyptian: a painted cornice of coloured stripes along the top of the walls
        cols = [(46, 90, 170), (226, 186, 80), (60, 140, 110), MAG]
        for f in faces:
            k = 0
            u = 0.0
            while u < 1.0:
                face_rect(iso, d, f, a0, b0, a1, b1, u, min(1.0, u + 0.07), zt - 6, zt, cols[k % len(cols)])
                u += 0.07
                k += 1
            face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, zt - 7, zt - 6, OUT)


def obelisk(iso, d, u, v, h):
    """A tall stone needle with a gilded tip."""
    box(iso, d, u, v, u + 0.28, v + 0.28, 0, h, top=STONE_L, left=STONE_L, right=STONE)
    x, y = iso.p(u + 0.14, v + 0.14, h)
    d.polygon([(round(x) - 3, round(y) + 1), (round(x) + 3, round(y) + 1), (round(x), round(y) - 5)], fill=(236, 196, 90, 255))


# field, furrow, crop, crop highlight, plant every Nth spot
FARM_SOIL = ((150, 112, 70), (120, 86, 54), GREEN, GREEN_L, 1)


def farm_crops(n, every, row=None):
    """Where the plants of a field stand (u, v): all of them, or those of one row."""
    return [(i * n / (2 * n), j * n / (4 * n)) for i in (range(1, 2 * n) if row is None else [row])
            for j in range(2, 4 * n - 1, 2) if (i + j // 2) % every == 0]


def building(kind, n, h, stage):
    iso = Iso(n, h)
    img = iso.new(); d = ImageDraw.Draw(img)
    pad(iso, d)
    a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
    if stage == 0:
        box(iso, d, a0, b0, a1, b1, 0, 4, top=(170, 140, 100), left=WOOD, right=WOOD_D)
        scaffold(iso, d, a0, b0, a1, b1, 10)
        return img
    full = stage == 2
    if kind in ("market", "kiln"):
        return trade_building(kind, iso, d, img, n, full)
    if kind == "palace":
        return palace(iso, d, img, n, full)
    zt = {"tc": 44, "house": 24, "barracks": 30, "range": 22, "storehouse": 26, "smithy": 26,
          "temple": 14, "tower": 60, "farm": 0, "wall": 22}[kind]
    if not full:
        zt = max(6, zt // 2)
    if kind == "farm" and FARM_ORGANIC:
        img = iso.new(); d = ImageDraw.Draw(img)      # no tan pad under a soft-edged field
    if kind == "farm":
        # tilled field, crop rows; stage1 = bare rows. FARM_SOIL picks the soil colours (see gen_farms.py)
        field, row, crop, crop_l, every = FARM_SOIL
        poly(d, [iso.p(0.1, 0.1), iso.p(n - 0.1, 0.1), iso.p(n - 0.1, n - 0.1), iso.p(0.1, n - 0.1)], field + (255,))
        for i in range(1, 2 * n):
            u = i * n / (2 * n)
            d.line([tuple(map(round, iso.p(u, 0.2))), tuple(map(round, iso.p(u, n - 0.2)))], fill=row + (255,))
            if full:
                for u, v in farm_crops(n, every, i):
                    x, y = iso.p(u, v)
                    x, y = round(x) // 2 * 2, round(y) // 2 * 2   # land on the 2x2 art-pixel grid
                    d.rectangle([x, y - 4, x + 1, y - 1], fill=crop + (255,))
                    d.rectangle([x, y - 6, x + 1, y - 5], fill=crop_l + (255,))
        if FARM_ORGANIC:
            return img      # gen_farms.py softens the edges and adds the flag itself
        # fence posts + a little magenta flag
        for (u, v) in [(0.1, 0.1), (n - 0.1, 0.1), (n - 0.1, n - 0.1), (0.1, n - 0.1)]:
            x, y = iso.p(u, v); d.line([(round(x), round(y)), (round(x), round(y) - 6)], fill=WOOD_D + (255,), width=2)
        x, y = iso.p(n - 0.1, n - 0.1)
        d.line([(round(x), round(y) - 6), (round(x), round(y) - 16)], fill=WOOD_D + (255,))
        d.rectangle([round(x) + 1, round(y) - 16, round(x) + 6, round(y) - 12], fill=MAG + (255,))
        return img
    if kind == "temple" and STYLE.get("temple") == "pyramid":
        # Egyptian: a smooth-sided pyramid with a gilded capstone, and an obelisk out front
        top = n * 0.5
        hgt = 52 if full else 26
        P = iso.p
        apex = P(top, top, hgt)
        lft = [P(0.15, n - 0.15), P(n - 0.15, n - 0.15), apex]
        rgt = [P(n - 0.15, n - 0.15), P(n - 0.15, 0.15), apex]
        poly(d, lft, WALL_L + (255,), OUT + (255,)); poly(d, rgt, WALL_D + (255,), OUT + (255,))
        if full:
            cap = P(top, top, hgt - 12)
            for face in (lft, rgt):
                a = face[0]; b = face[1]
                f0 = (a[0] + (apex[0] - a[0]) * 0.77, a[1] + (apex[1] - a[1]) * 0.77)
                f1 = (b[0] + (apex[0] - b[0]) * 0.77, b[1] + (apex[1] - b[1]) * 0.77)
                poly(d, [f0, f1, apex], (236, 196, 90, 255))
            door(iso, d, "L", 0.15, 0.15, n - 0.15, n - 0.15, 0.45, 0.1, 8)
            banner(iso, d, "R", 0.15, 0.15, n - 0.15, n - 0.15, 0.5, 2, 10)
            obelisk(iso, d, 0.05, n - 0.45, 40)
        else:
            scaffold(iso, d, 0.15, 0.15, n - 0.15, n - 0.15, 20)
        texture_walls(img)
        return img
    if kind == "temple" and STYLE.get("temple") == "hall":
        # Hittite: a great stone hall around a courtyard, pillars at the gate
        zh = 26 if full else 12
        lf, rf, tp = box(iso, d, 0.15, 0.15, n - 0.15, n - 0.15, 0, zh)
        civ_walls(iso, d, "temple", 0.15, 0.15, n - 0.15, n - 0.15, zh)
        if full:
            # open courtyard on the roof
            poly(d, [iso.p(0.8, 0.8, zh), iso.p(n - 0.8, 0.8, zh), iso.p(n - 0.8, n - 0.8, zh), iso.p(0.8, n - 0.8, zh)], (150, 120, 84, 255), OUT + (255,))
            for s0 in (0.2, 0.35, 0.65, 0.8):
                face_rect(iso, d, "L", 0.15, 0.15, n - 0.15, n - 0.15, s0, s0 + 0.04, 0, zh - 2, STONE_D)
            door(iso, d, "L", 0.15, 0.15, n - 0.15, n - 0.15, 0.44, 0.14, 18)
            banner(iso, d, "R", 0.15, 0.15, n - 0.15, n - 0.15, 0.3, 8, 22)
            banner(iso, d, "R", 0.15, 0.15, n - 0.15, n - 0.15, 0.62, 8, 22)
            crenels(iso, d, 0.15, 0.15, n - 0.15, n - 0.15, zh)
        else:
            scaffold(iso, d, 0.15, 0.15, n - 0.15, n - 0.15, zh)
        texture_walls(img)
        return img
    if kind == "temple":
        # stepped ziggurat
        steps = 3 if full else 2
        for s in range(steps):
            inset = 0.15 + s * (n * 0.14)
            box(iso, d, inset, inset, n - inset, n - inset, s * 14, s * 14 + 14)
        if full:
            if STYLE.get("glaze"):
                # the shrine on top in blue glazed brick
                box(iso, d, n * 0.42, n * 0.42, n * 0.58, n * 0.58, 42, 54, top=(60, 104, 190), left=(40, 84, 170), right=(30, 64, 136))
            else:
                box(iso, d, n * 0.42, n * 0.42, n * 0.58, n * 0.58, 42, 54)
            if STYLE.get("crenels_all"):
                for s_ in range(steps):
                    inset = 0.15 + s_ * (n * 0.14)
                    crenels(iso, d, inset, inset, n - inset, n - inset, s_ * 14 + 14, 0.3)
            banner(iso, d, "R", 0.15, 0.15, n - 0.15, n - 0.15, 0.5, 2, 12)
            door(iso, d, "L", 0.15, 0.15, n - 0.15, n - 0.15, 0.42, 0.16, 12)
        else:
            scaffold(iso, d, a0, b0, a1, b1, 28)
        texture_walls(img)
        return img
    if kind == "tower":
        a0, b0, a1, b1 = 0.22, 0.22, n - 0.22, n - 0.22
    lf, rf, tp = box(iso, d, a0, b0, a1, b1, 0, zt, top=ROOF if full else (150, 118, 82))
    if not full:
        scaffold(iso, d, a0, b0, a1, b1, zt)
        texture_walls(img)
        return img
    civ_walls(iso, d, kind, a0, b0, a1, b1, zt)
    if STYLE.get("crenels_all") and kind in ("house", "storehouse", "smithy", "range"):
        crenels(iso, d, a0, b0, a1, b1, zt)
    if kind == "tc" and STYLE.get("obelisk"):
        obelisk(iso, d, a0 - 0.1, b1 - 1.1, 50)
    if kind == "tc":
        crenels(iso, d, a0, b0, a1, b1, zt)
        # corner tower
        box(iso, d, a1 - 0.9, b1 - 0.9, a1, b1, zt, zt + 18)
        crenels(iso, d, a1 - 0.9, b1 - 0.9, a1, b1, zt + 18, 0.3)
        door(iso, d, "L", a0, b0, a1, b1, 0.38, 0.14, 18)
        windows(iso, d, "L", a0, b0, a1, b1, [0.12, 0.7], 26, 32)
        windows(iso, d, "R", a0, b0, a1, b1, [0.15, 0.4], 26, 32)
        banner(iso, d, "R", a0, b0, a1, b1, 0.66, 8, 36)
        with prop(d, "palm", 0.1, n - 0.5, h=30):
            palm(d, round(iso.p(0.1, n - 0.5)[0]), round(iso.p(0.1, n - 0.5)[1]))
    elif kind == "house":
        door(iso, d, "L", a0, b0, a1, b1, 0.5, 0.18, 12)
        windows(iso, d, "R", a0, b0, a1, b1, [0.3], 14, 18)
        # roof terrace box + awning
        box(iso, d, a0, b0, a0 + (a1 - a0) * 0.5, b0 + (b1 - b0) * 0.5, zt, zt + 10)
        box(iso, d, a0 + (a1 - a0) * 0.55, b1 - 0.35, a1, b1, zt, zt + 2, top=MAG, left=MAG_D, right=MAG_DD, outline=False)
    elif kind == "barracks":
        crenels(iso, d, a0, b0, a1, b1, zt)
        door(iso, d, "L", a0, b0, a1, b1, 0.4, 0.18, 16)
        banner(iso, d, "R", a0, b0, a1, b1, 0.2, 6, 26)
        banner(iso, d, "R", a0, b0, a1, b1, 0.62, 6, 26)
        # spear rack on roof
        for k in range(5):
            x, y = iso.p(a0 + 0.3 + k * 0.25, b0 + 0.4, zt)
            with prop(d, "spear", a0 + 0.3 + k * 0.25, b0 + 0.4, zt, h=13):
                d.line([(round(x), round(y)), (round(x) + 1, round(y) - 12)], fill=WOOD_D + (255,))
                d.point((round(x) + 1, round(y) - 13), fill=BRONZE + (255,))
    elif kind == "range":
        door(iso, d, "L", a0, b0, a1, b1, 0.2, 0.16, 12)
        banner(iso, d, "R", a0, b0, a1, b1, 0.4, 4, 18)
        # straw target on roof
        x, y = iso.p(a0 + 0.8, b0 + 0.8, zt)
        d.ellipse([round(x) - 6, round(y) - 14, round(x) + 6, round(y) - 2], fill=(214, 184, 96, 255), outline=OUT + (255,))
        d.ellipse([round(x) - 3, round(y) - 11, round(x) + 3, round(y) - 5], fill=MAG + (255,))
    elif kind == "storehouse":
        door(iso, d, "L", a0, b0, a1, b1, 0.3, 0.2, 14)
        banner(iso, d, "R", a0, b0, a1, b1, 0.5, 6, 20)
        # baskets & sacks on roof
        for k, c in enumerate([(220, 190, 120), CLOTH_D, (220, 190, 120)]):
            x, y = iso.p(a0 + 0.4 + k * 0.35, b0 + 0.6, zt)
            d.ellipse([round(x) - 4, round(y) - 6, round(x) + 4, round(y)], fill=c + (255,), outline=OUT + (255,))
    elif kind == "smithy":
        door(iso, d, "L", a0, b0, a1, b1, 0.3, 0.18, 14)
        banner(iso, d, "R", a0, b0, a1, b1, 0.55, 6, 20)
        box(iso, d, a0 + 0.2, b0 + 0.2, a0 + 0.6, b0 + 0.6, zt, zt + 16, top=STONE, left=STONE_L, right=STONE_D)
        x, y = iso.p(a0 + 0.4, b0 + 0.4, zt + 16)
        with prop(d, "smoke", a0 + 0.4, b0 + 0.4, zt + 16, h=16):
            for k, c in enumerate([(120, 120, 120), (150, 150, 150), (180, 180, 180)]):
                d.ellipse([round(x) - 3 + k * 2, round(y) - 6 - k * 5, round(x) + 3 + k * 2, round(y) - k * 5], fill=c + (200,))
        # glowing forge mouth
        face_rect(iso, d, "R", a0, b0, a1, b1, 0.15, 0.35, 2, 10, (236, 120, 40))
    elif kind == "tower":
        crenels(iso, d, a0, b0, a1, b1, zt, 0.2)
        windows(iso, d, "L", a0, b0, a1, b1, [0.45], 40, 48)
        windows(iso, d, "R", a0, b0, a1, b1, [0.45], 40, 48)
        banner(iso, d, "R", a0, b0, a1, b1, 0.1, 10, 34)
        door(iso, d, "L", a0, b0, a1, b1, 0.38, 0.24, 12)
    texture_walls(img)
    return img


def palace(iso, d, img, n, full):
    """The Palace: a raised stone terrace with a long hall, a tall keep with a gilded finial, two wings
    around a courtyard with a colonnade, and a grand stair. Dressed in the civilization's style."""
    GOLD = (236, 196, 90); GOLD_D = (190, 150, 60)
    box(iso, d, 0.1, 0.1, n - 0.1, n - 0.1, 0, 8, top=STONE_L, left=STONE_L, right=STONE)
    if not full:
        box(iso, d, 0.4, 0.4, 3.6, 1.6, 8, 22, top=(150, 118, 82))
        box(iso, d, 0.4, 1.6, 1.3, 3.0, 8, 18, top=(150, 118, 82))
        box(iso, d, 2.7, 1.6, 3.6, 3.0, 8, 18, top=(150, 118, 82))
        scaffold(iso, d, 0.4, 0.4, 3.6, 1.6, 22, foot=8)
        scaffold(iso, d, 1.4, 0.5, 2.6, 1.5, 36, foot=16)      # (on the hall's sunken roof)
        texture_walls(img)
        return img
    glaze = STYLE.get("glaze")
    hall_l, hall_r = ((40, 84, 170), (30, 64, 136)) if glaze else (WALL_L, WALL_D)
    # the long back hall
    box(iso, d, 0.4, 0.4, 3.6, 1.6, 8, 36, top=ROOF, left=hall_l, right=hall_r)
    civ_walls(iso, d, "palace", 0.4, 0.4, 3.6, 1.6, 36)
    crenels(iso, d, 0.4, 0.4, 3.6, 1.6, 36, 0.3)
    # the keep rising from the middle of the hall
    box(iso, d, 1.45, 0.55, 2.55, 1.45, 36, 70, top=ROOF, left=WALL_L, right=WALL_D)
    windows(iso, d, "L", 1.45, 0.55, 2.55, 1.45, [0.3, 0.7], 52, 60)
    windows(iso, d, "R", 1.45, 0.55, 2.55, 1.45, [0.5], 52, 60)
    face_rect(iso, d, "L", 1.45, 0.55, 2.55, 1.45, 0, 1, 64, 67, GOLD)
    face_rect(iso, d, "R", 1.45, 0.55, 2.55, 1.45, 0, 1, 64, 67, GOLD_D)
    crenels(iso, d, 1.45, 0.55, 2.55, 1.45, 70, 0.22)
    # gilded finial and the owner's banner on top
    box(iso, d, 1.88, 0.88, 2.12, 1.12, 70, 80, top=GOLD, left=GOLD, right=GOLD_D)
    x, y = iso.p(2.0, 1.0, 80)
    with prop(d, "banner", 2.0, 1.0, 80, h=20):
        d.polygon([(round(x) - 4, round(y) + 1), (round(x) + 4, round(y) + 1), (round(x), round(y) - 7)], fill=GOLD + (255,), outline=OUT + (255,))
        d.line([(round(x), round(y) - 7), (round(x), round(y) - 20)], fill=WOOD_D + (255,))
        d.rectangle([round(x) + 1, round(y) - 20, round(x) + 10, round(y) - 14], fill=MAG + (255,))
    # door into the hall from the courtyard
    door(iso, d, "L", 0.4, 0.4, 3.6, 1.6, 0.5, 0.08, 18)
    # the two wings
    for (a0, a1) in ((0.4, 1.3), (2.7, 3.6)):
        box(iso, d, a0, 1.6, a1, 3.0, 8, 30, top=ROOF, left=hall_l, right=hall_r)
        civ_walls(iso, d, "palace", a0, 1.6, a1, 3.0, 30)
        crenels(iso, d, a0, 1.6, a1, 3.0, 30, 0.3)
        banner(iso, d, "L", a0, 1.6, a1, 3.0, 0.3, 10, 26)
        windows(iso, d, "R", a0, 1.6, a1, 3.0, [0.3, 0.7], 18, 24)
    # colonnade across the front of the courtyard, with a lintel
    for k in range(6):
        u = 1.38 + k * 0.25
        box(iso, d, u, 2.86, u + 0.09, 2.95, 8, 28, top=STONE_L, left=STONE_L, right=STONE, outline=False)
        box(iso, d, u - 0.02, 2.84, u + 0.11, 2.97, 26, 29, top=GOLD if glaze else STONE_L, left=GOLD if glaze else STONE_L, right=GOLD_D if glaze else STONE, outline=False)
    box(iso, d, 1.3, 2.84, 2.7, 2.98, 28, 32, top=ROOF, left=WALL_L, right=WALL_D)
    face_rect(iso, d, "L", 1.3, 2.84, 2.7, 2.98, 0.1, 0.9, 29, 31, GOLD)
    # the grand stair down from the terrace
    for k in range(4):
        box(iso, d, 1.65, 3.0 + k * 0.22, 2.35, 3.22 + k * 0.22, 0, 8 - k * 2, top=STONE_L, left=STONE_L, right=STONE_D, outline=False)
    # civilization touches
    if STYLE.get("obelisk"):
        obelisk(iso, d, 1.1, 3.4, 44)
        obelisk(iso, d, 2.62, 3.4, 44)
    if STYLE.get("orthostat") or STYLE.get("stone_base"):
        # guardian beasts flanking the stair (lamassu / lions)
        for u in (1.35, 2.45):
            box(iso, d, u, 3.3, u + 0.22, 3.62, 0, 14, top=STONE_L, left=STONE_L, right=STONE)
            x, y = iso.p(u + 0.11, 3.62, 14)
            d.ellipse([round(x) - 3, round(y) - 5, round(x) + 3, round(y)], fill=STONE_L + (255,), outline=OUT + (255,))
    texture_walls(img)
    return img


def stall(iso, d, u0, v0, u1, v1, h, awning_a, awning_b, trim=False):
    """A market stall: four posts, a striped sloping awning, goods on the counter. trim: a hem of the
    owner's colour hanging all round the awning's edge (just clear of it, so each side is a sheet of its own)."""
    P = iso.p
    for (u, v) in ((u0, v0), (u1, v0), (u0, v1), (u1, v1)):
        x, y = P(u, v, 0); x2, y2 = P(u, v, h + (2 if v == v0 else 0))
        d.line([(round(x), round(y)), (round(x2), round(y2))], fill=WOOD_D + (255,), width=2)
    box(iso, d, u0 + 0.05, v0 + 0.05, u1 - 0.05, v1 - 0.05, 0, 7, top=WOOD_L, left=WOOD, right=WOOD_D)
    for k, c in enumerate([(206, 170, 100), (176, 70, 52), (120, 160, 70), (214, 182, 118)]):
        x, y = P(u0 + 0.2 + k * (u1 - u0 - 0.3) / 4, (v0 + v1) / 2, 7)
        with prop(d, "goods", u0 + 0.2 + k * (u1 - u0 - 0.3) / 4, (v0 + v1) / 2, 7, h=4):
            d.ellipse([round(x) - 3, round(y) - 4, round(x) + 3, round(y) + 1], fill=c + (255,), outline=OUT + (255,))
    steps = 6
    for k in range(steps):
        t0, t1 = k / steps, (k + 1) / steps
        a = u0 + (u1 - u0) * t0; b = u0 + (u1 - u0) * t1
        poly(d, [P(a, v0, h + 2), P(b, v0, h + 2), P(b, v1, h - 3), P(a, v1, h - 3)], (awning_a if k % 2 == 0 else awning_b) + (255,))
    if trim:
        za, zb = h + 2, h - 3
        for (ua, va, z0), (ub, vb, z1), c in (((u0, v0 - 0.02, za), (u1, v0 - 0.02, za), MAG), ((u0 - 0.02, v0, za), (u0 - 0.02, v1, zb), MAG_D),
                                              ((u1 + 0.02, v0, za), (u1 + 0.02, v1, zb), MAG_D), ((u0, v1 + 0.02, zb), (u1, v1 + 0.02, zb), MAG)):
            poly(d, [P(ua, va, z0), P(ub, vb, z1), P(ub, vb, z1 - 4), P(ua, va, z0 - 4)], c + (255,))
    pts = [P(u0, v0, h + 2), P(u1, v0, h + 2), P(u1, v1, h - 3), P(u0, v1, h - 3)]
    for i in range(4):
        d.line([tuple(map(round, pts[i])), tuple(map(round, pts[(i + 1) % 4]))], fill=OUT + (255,))


def trade_building(kind, iso, d, img, n, full):
    """The Market (stalls around a little square) and the Brick Kiln (a domed oven and stacks of bricks)."""
    P = iso.p
    if kind == "market":
        poly(d, [P(0.1, 0.1), P(n - 0.1, 0.1), P(n - 0.1, n - 0.1), P(0.1, n - 0.1)], (206, 178, 128, 255))
        if not full:
            scaffold(iso, d, 0.3, 0.3, n - 0.3, n - 0.3, 10)
            stall(iso, d, 0.3, 0.3, 1.3, 1.1, 14, MAG, CLOTH)
            return img
        # back wall (in the civilization's building style), stalls, a well, jars and bales
        aw1, aw2 = STYLE.get("AWNING", (MAG, CLOTH))
        wall = STYLE.get("market_wall", "mud")
        if wall != "none":
            wl, wr, wt = WALL_L, WALL_D, ROOF
            if wall == "stone":
                wl, wr, wt = STONE_L, STONE, STONE_L
            elif wall == "glaze":
                wl, wr = (40, 84, 170), (30, 64, 136)
            box(iso, d, 0.15, 0.15, n - 0.15, 0.45, 0, 20, top=wt, left=wl, right=wr)
            box(iso, d, 0.15, 0.45, 0.45, n - 0.15, 0, 20, top=wt, left=wl, right=wr)
            if wall == "glaze":
                for k in range(1, 6):
                    face_rect(iso, d, "L", 0.15, 0.15, n - 0.15, 0.45, k / 6 - 0.02, k / 6 + 0.02, 8, 11, (236, 200, 90))
            if STYLE.get("cornice"):
                face_rect(iso, d, "L", 0.15, 0.15, n - 0.15, 0.45, 0, 1, 16, 20, (46, 90, 170))
                for k in range(0, 14):
                    face_rect(iso, d, "L", 0.15, 0.15, n - 0.15, 0.45, k / 14, k / 14 + 0.03, 16, 20, (226, 186, 80))
            if wall != "mud" or STYLE.get("crenels_all"):
                crenels(iso, d, 0.15, 0.15, n - 0.15, 0.45, 20)
            elif not STYLE.get("cornice"):
                crenels(iso, d, 0.15, 0.15, n - 0.15, 0.45, 20)
        else:
            for k in range(8):
                x, y = P(0.2 + k * 0.35, 0.2, 0)
                with prop(d, "stake", 0.2 + k * 0.35, 0.2, h=8):
                    d.line([(round(x), round(y)), (round(x), round(y) - 8)], fill=WOOD + (255,))
        trim = aw1 != MAG          # (awnings in the civilization's own colours: the owner's goes on their hems)
        stall(iso, d, 0.6, 0.6, 1.5, 1.3, 18, aw1, aw2, trim)
        stall(iso, d, 1.8, 0.6, 2.7, 1.3, 18, (196, 150, 70) if aw1 == MAG else aw2, aw1 if aw1 != MAG else CLOTH)
        x, y = P(1.5, 1.95, 0)
        d.ellipse([round(x) - 8, round(y) - 6, round(x) + 8, round(y) + 4], fill=STONE + (255,), outline=OUT + (255,))
        d.ellipse([round(x) - 5, round(y) - 4, round(x) + 5, round(y) + 1], fill=WATER_D + (255,))
        stall(iso, d, 0.6, 2.2, 1.4, 2.85, 16, aw2, aw1, trim)
        for (u, v) in ((2.3, 2.3), (2.6, 2.0), (2.5, 2.6)):
            x, y = P(u, v, 0)
            with prop(d, "jar", u, v, h=10):
                d.ellipse([round(x) - 4, round(y) - 10, round(x) + 4, round(y)], fill=CLAY + (255,), outline=OUT + (255,))
        x, y = P(2.0, 2.7, 0)
        d.rectangle([round(x) - 6, round(y) - 6, round(x) + 6, round(y)], fill=(214, 190, 120, 255), outline=OUT + (255,))
        if wall != "none":
            banner(iso, d, "L", 0.15, 0.15, n - 0.15, 0.45, 0.2, 6, 16)
        texture_walls(img)
        return img
    # kiln
    poly(d, [P(0.1, 0.1), P(n - 0.1, 0.1), P(n - 0.1, n - 0.1), P(0.1, n - 0.1)], (190, 160, 116, 255))
    cu, cv = n * 0.42, n * 0.42
    hgt = 34 if full else 14
    # a domed oven built up in rings
    for i in range(hgt + 1):
        t = i / max(hgt, 1)
        r = 0.78 * (1 - t * t * 0.85)
        c = P(cu, cv, i)
        rx = r * TW / 2 * 1.2; ry = r * TH / 2 * 1.2
        col = tuple(int(v * (0.85 + 0.15 * t)) for v in CLAY_L)
        with prop(d, "dome", cu, cv, h=hgt - 2):
            d.ellipse([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], fill=col + (255,))
            d.chord([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], -70, 70, fill=tuple(int(v * 0.8) for v in col) + (255,))
    if not full:
        scaffold(iso, d, 0.2, 0.2, n - 0.2, n - 0.2, 10)
        return img
    # glowing firing mouth, a chimney with smoke
    x, y = P(cu + 0.25, cv + 0.78, 0)
    d.ellipse([round(x) - 6, round(y) - 9, round(x) + 6, round(y) + 1], fill=DARK + (255,))
    d.ellipse([round(x) - 4, round(y) - 6, round(x) + 4, round(y)], fill=(240, 130, 40, 255))
    d.ellipse([round(x) - 2, round(y) - 4, round(x) + 2, round(y) - 1], fill=(255, 220, 120, 255))
    box(iso, d, cu - 0.1, cv - 0.1, cu + 0.1, cv + 0.1, hgt - 2, hgt + 8, top=CLAY_D, left=CLAY, right=CLAY_D)
    x, y = P(cu, cv, hgt + 8)
    for k, c in enumerate([(130, 130, 130), (160, 160, 160), (190, 190, 190)]):
        with prop(d, "smoke", cu, cv, hgt + 8, h=18):
            d.ellipse([round(x) - 3 + k * 2, round(y) - 6 - k * 6, round(x) + 3 + k * 2, round(y) - k * 6], fill=c + (190,))
    # stacks of finished bricks
    for (u, v) in ((n - 0.55, 0.35), (n - 0.55, 0.85), (1.1, n - 0.45)):
        for lay in range(3):
            box(iso, d, u - 0.22, v - 0.15, u + 0.22, v + 0.15, lay * 3, lay * 3 + 3, top=(196, 110, 70), left=(176, 92, 58), right=(140, 70, 44))
    # a pennant in the owner's colour on the chimney
    x, y = P(cu, cv, hgt + 8)
    with prop(d, "pennant", cu, cv, hgt + 8, h=10):
        d.line([(round(x) + 4, round(y)), (round(x) + 4, round(y) - 10)], fill=WOOD_D + (255,))
        d.rectangle([round(x) + 5, round(y) - 10, round(x) + 10, round(y) - 6], fill=MAG + (255,))
    return img


BUILDINGS = {  # kind: (size, image headroom)
    "tc": (3, 74), "house": (2, 40), "barracks": (3, 50), "range": (3, 44), "storehouse": (2, 40),
    "smithy": (2, 52), "temple": (3, 64), "tower": (1, 76), "farm": (2, 18), "palace": (4, 108),
}


def make_buildings():
    for kind, (n, h) in BUILDINGS.items():
        for st in range(3):
            save(pixelate(building(kind, n, h, st)), f"buildings/{kind}_{st}.png")


# ---------------------------------------------------------------- units
UW, UH = 24, 32
FX, FY = 12, 29  # feet


def unit_frame(kind, frame):
    img = Image.new("RGBA", (UW, UH), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse([FX - 6, FY - 2, FX + 6, FY + 2], fill=(0, 0, 0, 70))
    walk = {0: (0, 0), 1: (-2, 2), 2: (2, -2), 3: (-1, 1), 4: (0, 0)}[frame]
    # legs
    d.line([(FX - 2, FY - 7), (FX - 2 + walk[0], FY)], fill=SKIN_D + (255,), width=2)
    d.line([(FX + 1, FY - 7), (FX + 1 + walk[1], FY)], fill=SKIN + (255,), width=2)
    bob = -1 if frame in (1, 2) else 0
    by = FY - 8 + bob
    lean = 1 if frame == 3 else (2 if frame == 4 else 0)
    # body / tunic
    tunic = {"villager": CLOTH, "spearman": CLOTH, "archer": (200, 180, 140), "axeman": (170, 120, 80),
             "slinger": CLOTH, "chariot": CLOTH, "hero": (230, 210, 140)}.get(kind, CLOTH)
    d.rectangle([FX - 3 + lean, by - 9, FX + 3 + lean, by], fill=tunic + (255,), outline=OUT + (255,))
    d.line([(FX - 3 + lean, by - 3), (FX + 3 + lean, by - 3)], fill=MAG + (255,))  # team sash
    if kind in ("axeman", "hero"):
        d.rectangle([FX - 3 + lean, by - 9, FX + 3 + lean, by - 6], fill=BRONZE + (255,))  # bronze scale
    # head
    hx, hy = FX + lean, by - 13
    d.ellipse([hx - 3, hy - 3, hx + 3, hy + 3], fill=SKIN + (255,), outline=OUT + (255,))
    if kind in ("spearman", "axeman", "hero"):
        d.chord([hx - 3, hy - 4, hx + 3, hy + 2], 180, 360, fill=BRONZE + (255,))  # helmet
    else:
        d.chord([hx - 3, hy - 4, hx + 3, hy + 2], 180, 360, fill=HAIR + (255,))
    if kind == "hero":
        d.line([(hx - 1, hy - 6), (hx + 1, hy - 6)], fill=MAG + (255,))
    # arms + gear
    ax, ay = FX + 4 + lean, by - 7
    if kind == "villager":
        if frame == 4:
            d.line([(ax, ay), (ax + 4, ay + 5)], fill=WOOD_D + (255,), width=1)
            d.line([(ax + 3, ay + 5), (ax + 6, ay + 4)], fill=STONE_D + (255,), width=2)
        else:
            d.ellipse([FX - 7, by - 9, FX - 2, by - 3], fill=(206, 170, 100, 255), outline=OUT + (255,))  # basket
    elif kind == "spearman":
        tip = (ax + 6, ay - 12) if frame != 3 else (ax + 10, ay - 4)
        d.line([(ax - 2, ay + 6), tip], fill=WOOD_D + (255,))
        d.point(tip, fill=BRONZE + (255,))
        d.ellipse([FX - 8, by - 10, FX - 1, by - 2], fill=MAG + (255,), outline=MAG_DD + (255,))  # shield
        d.point((FX - 5, by - 6), fill=BRONZE + (255,))
    elif kind == "archer":
        pull = 2 if frame == 3 else 0
        d.arc([ax - 2, ay - 8, ax + 6, ay + 6], 280, 80, fill=WOOD + (255,))
        d.line([(ax + 2, ay - 7), (ax + 2 - pull, ay - 1), (ax + 2, ay + 5)], fill=CLOTH_D + (255,))
        d.rectangle([FX - 6, by - 10, FX - 4, by - 2], fill=MAG_D + (255,))  # quiver
    elif kind == "axeman":
        hx2, hy2 = (ax + 3, ay - 9) if frame != 3 else (ax + 7, ay - 2)
        d.line([(ax, ay + 2), (hx2, hy2)], fill=WOOD_D + (255,))
        d.polygon([(hx2 - 1, hy2 - 2), (hx2 + 3, hy2 - 1), (hx2 + 3, hy2 + 3), (hx2 - 1, hy2 + 2)], fill=BRONZE + (255,))
        d.rectangle([FX - 7, by - 9, FX - 3, by - 2], fill=MAG + (255,), outline=MAG_DD + (255,))
    elif kind == "slinger":
        sx = ax + (5 if frame == 3 else 1)
        d.line([(ax, ay), (sx, ay - 7)], fill=CLOTH_D + (255,))
        d.point((sx, ay - 8), fill=STONE_D + (255,))
    elif kind == "hero":
        d.line([(ax, ay + 3), (ax + 5, ay - 8 if frame != 3 else ay - 1)], fill=BRONZE_D + (255,), width=2)
        d.rectangle([FX - 8, by - 11, FX - 2, by - 1], fill=MAG + (255,), outline=BRONZE + (255,))
    return img


SW, SH = 14, 18          # unit frame in art pixels (shown at PX x)

# Civilization look (set by tools/art/gen_civs.py; empty = the Wanderers' default look).
#  robe: long robe to the ankles      bare_chest: Egyptian kilt, no shirt
#  accent: where the player colour goes on clothes: "sash", "collar", "fringe", "shawl"
#  beard: "short" / "square"          braid: long hair down the back
#  cap: civilian headwear: None, "round", "pointed"       leader_cap: "nemes", "pointed", "tiara", "round"
#  helmet: soldiers: "dome", "pointed", "crested", "headcloth"
#  CAP: cap colour, NEMES: (stripe, stripe) colours
STYLE = {}


def civ_figure(P, cx, top, sash_y, hx, hy, standing, kind):
    """Adds a civilization's dress to a figure already drawn with the default look."""
    if not STYLE:
        return
    soldier = kind in ("spearman", "axeman", "hero")
    st = STYLE
    tunic = {"archer": (206, 186, 142), "axeman": (176, 124, 82), "hero": (232, 212, 146), "leader": (236, 232, 220)}.get(kind, CLOTH)
    if kind in ("archer", "axeman", "hero") and "SOLDIER_CLOTH" in st:
        tunic = st["SOLDIER_CLOTH"]
    if kind == "leader" and "LEADER_CLOTH" in st:
        tunic = st["LEADER_CLOTH"]
    tunic_d = tuple(int(c * 0.8) for c in tunic)
    # recolour the tunic area for soldiers / leader in this civ's cloth
    if kind in ("archer", "axeman", "hero", "leader") and ("SOLDIER_CLOTH" in st or "LEADER_CLOTH" in st):
        for y in range(top, top + 6):
            for x in range(cx - 2, cx + 3):
                if y != sash_y and not (kind in ("axeman", "hero") and y in (top, top + 1)):
                    P(x, y, tunic_d if x == cx + 2 or y == top + 5 else tunic)
    accent = st.get("accent", "sash")
    if st.get("robe") and standing:
        rows = range(top + 6, 15)
        for y in rows:
            for x in range(cx - 2, cx + 3):
                P(x, y, tunic_d if x == cx + 2 else tunic)
    if st.get("bare_chest") and kind not in ("leader", "hero", "axeman"):
        for y in (top, top + 1, top + 2):
            for x in range(cx - 2, cx + 3):
                P(x, y, SKIN_D if x == cx + 2 else SKIN)
    if accent != "sash":
        # the default sash row goes back to cloth (or a plain belt)
        for x in range(cx - 2, cx + 3):
            P(x, sash_y, tunic_d)
    if accent == "collar":
        for x in range(cx - 2, cx + 3):
            P(x, top, MAG)
        P(cx - 1, top + 1, MAG_D); P(cx, top + 1, MAG); P(cx + 1, top + 1, MAG_D)
    elif accent == "fringe":
        hem = 14 if (st.get("robe") and standing) else top + 5
        for x in range(cx - 2, cx + 3):
            P(x, hem, MAG if x % 2 == 0 else MAG_D)
    elif accent == "shawl":
        for k in range(5):
            P(cx - 2 + k, top + k, MAG)
            P(cx - 2 + k, top + k + 1, MAG_D)
        if st.get("robe") and standing:
            for x in range(cx - 2, cx + 3):
                P(x, 14, MAG if x % 2 else MAG_D)
    # hair, beards and headwear
    if st.get("braid"):
        for y in range(hy + 2, hy + 6):
            P(hx - 3, y, HAIR)
    beard = st.get("beard")
    if True:
        if beard:
            # along the jaw and under the chin, leaving the face showing
            P(hx + 2, hy + 3, HAIR); P(hx - 1, hy + 3, HAIR)
            P(hx, hy + 4, HAIR); P(hx + 1, hy + 4, HAIR)
            if beard == "square":
                P(hx, hy + 5, HAIR); P(hx + 1, hy + 5, HAIR); P(hx + 2, hy + 4, HAIR)
    cap_col = st.get("CAP", (120, 70, 50))
    cap_d = tuple(int(c * 0.75) for c in cap_col)
    if kind == "leader":
        lc = st.get("leader_cap")
        if lc == "nemes":
            a, b = st.get("NEMES", ((40, 70, 150), (226, 186, 80)))
            for x in range(hx - 2, hx + 3):
                P(x, hy, a if x % 2 else b); P(x, hy + 1, b if x % 2 else a)
            P(hx - 1, hy - 1, b); P(hx, hy - 1, a); P(hx + 1, hy - 1, b)
            for y in range(hy + 2, hy + 6):          # lappets falling to the shoulders
                P(hx - 2, y, a if y % 2 else b)
            P(hx, hy - 1, MAG)                       # uraeus in the player's colour
        elif lc == "pointed":
            for y, w in ((hy - 4, 0), (hy - 3, 0), (hy - 2, 1), (hy - 1, 1), (hy, 2)):
                for x in range(hx - w, hx + w + 1):
                    P(x, y, cap_col if x <= hx else cap_d)
            for x in range(hx - 2, hx + 3):
                P(x, hy + 1, MAG)
        elif lc == "tiara":
            for y in range(hy - 3, hy + 1):
                for x in range(hx - 2, hx + 3):
                    P(x, y, cap_col if x < hx + 2 else cap_d)
            P(hx, hy - 4, cap_col)
            for x in range(hx - 2, hx + 3):
                P(x, hy - 1, MAG)
        elif lc == "round":
            for x in range(hx - 2, hx + 3):
                P(x, hy, cap_col); P(x, hy - 1, cap_col if abs(x - hx) < 2 else (0, 0, 0, 0))
            for x in range(hx - 3, hx + 4):
                P(x, hy + 1, MAG)
        return
    if soldier:
        hm = st.get("helmet", "dome")
        if hm == "pointed":
            P(hx, hy - 1, BRONZE); P(hx, hy - 2, BRONZE_D)
            P(hx - 1, hy - 1, BRONZE_D); P(hx + 1, hy - 1, BRONZE_D)
        elif hm == "crested":
            for x in range(hx - 2, hx + 2):
                P(x, hy - 1, MAG)
            P(hx - 3, hy, MAG_D)
        elif hm == "headcloth":
            for x in range(hx - 2, hx + 3):
                P(x, hy, CLOTH if x % 2 else MAG); P(x, hy + 1, MAG if x % 2 else CLOTH)
            P(hx - 1, hy - 1, CLOTH); P(hx, hy - 1, CLOTH); P(hx + 1, hy - 1, CLOTH)
            for y in range(hy + 2, hy + 5):
                P(hx - 2, y, CLOTH if y % 2 else MAG)
        return
    cap = st.get("cap")
    if cap == "round":
        for x in range(hx - 2, hx + 3):
            P(x, hy, cap_col); P(x, hy + 1, cap_d if x == hx + 2 else cap_col)
        P(hx - 1, hy - 1, cap_col); P(hx, hy - 1, cap_col); P(hx + 1, hy - 1, cap_d)
    elif cap == "pointed":
        for x in range(hx - 1, hx + 2):
            P(x, hy, cap_col)
        P(hx, hy - 1, cap_col); P(hx, hy - 2, cap_d)
        for x in range(hx - 2, hx + 3):
            P(x, hy + 1, cap_d)


def unit_small(kind, frame):
    """Hand-placed chunky unit, facing right. Frames: idle, walk, walk, attack, work."""
    img = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
    px = img.load()

    def P(x, y, c):
        if 0 <= x < SW and 0 <= y < SH:
            px[x, y] = c if len(c) == 4 else c + (255,)

    def line(x0, y0, x1, y1, c):
        n = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in range(n + 1):
            P(round(x0 + (x1 - x0) * i / n), round(y0 + (y1 - y0) * i / n), c)

    cx = 6
    bob = -1 if frame in (1, 2) else 0
    soldier = kind in ("spearman", "axeman", "hero")
    tunic = {"archer": (206, 186, 142), "axeman": (176, 124, 82), "hero": (232, 212, 146), "leader": (236, 232, 220),
             "scout": (150, 116, 74)}.get(kind, CLOTH)
    tunic_d = tuple(int(c * 0.8) for c in tunic)
    if kind == "scout":
        # a travelling cloak in the owner's colour, streaming out behind when running
        flow = {0: 0, 1: 1, 2: 2, 3: 0, 4: 1}[frame]
        for y in range(5 + bob, 13 + bob):
            P(cx - 3 - (flow if y > 8 + bob else 0), y, MAG_D if y % 3 else MAG)
            if y > 7 + bob:
                P(cx - 4 - (flow if y > 9 + bob else 0), y, MAG_DD)
    # legs
    dl, dr = {0: (0, 0), 1: (-1, 1), 2: (1, -1), 3: (-1, 1), 4: (0, 0)}[frame]
    for y in range(12, 16):
        k = 1 if y >= 14 else 0
        P(cx - 1 + dl * k, y, SKIN_D)
        P(cx + 1 + dr * k, y, SKIN)
    P(cx - 1 + dl, 16, DARK); P(cx + 1 + dr, 16, DARK)
    # tunic
    for y in range(6 + bob, 12 + bob):
        for x in range(cx - 2, cx + 3):
            P(x, y, tunic_d if x == cx + 2 or y == 11 + bob else tunic)
    for x in range(cx - 2, cx + 3):
        P(x, 9 + bob, MAG)                      # team sash
    if kind in ("axeman", "hero"):
        for x in range(cx - 2, cx + 3):
            P(x, 6 + bob, BRONZE); P(x, 7 + bob, BRONZE_D if x % 2 else BRONZE)
    # arms
    P(cx - 3, 7 + bob, SKIN_D); P(cx - 3, 8 + bob, SKIN_D)
    hand = (cx + 3, 8 + bob) if frame != 3 else (cx + 4, 7 + bob)
    P(cx + 3, 7 + bob, SKIN); P(*hand, SKIN)
    # head
    hy = 1 + bob
    for x in range(cx - 1, cx + 2):
        P(x, hy, BRONZE if soldier else HAIR)
    for x in range(cx - 2, cx + 3):
        P(x, hy + 1, BRONZE_D if soldier else HAIR)
        P(x, hy + 2, SKIN)
        P(x, hy + 3, SKIN)
    P(cx - 2, hy + 2, BRONZE_D if soldier else HAIR)
    P(cx + 1, hy + 2, DARK)                     # eye
    P(cx + 2, hy + 3, SKIN_D)
    P(cx, hy + 4, SKIN_D)                       # neck
    if kind == "hero":
        P(cx - 1, hy - 1, MAG); P(cx, hy - 1, MAG); P(cx + 1, hy - 1, MAG_D)
    # gear
    hx, hy2 = hand
    if kind == "villager":
        if frame == 4:
            line(hx, hy2, hx + 2, hy2 + 4, WOOD_D)
            P(hx + 3, hy2 + 4, STONE_D); P(hx + 2, hy2 + 5, STONE_D)
        else:
            for y in range(7 + bob, 11 + bob):
                P(cx - 4, y, (206, 170, 100)); P(cx - 3, y, (176, 140, 80))
            P(cx - 4, 7 + bob, WOOD_D)
    elif kind == "spearman":
        if frame == 3:
            line(cx + 1, 8 + bob, SW - 1, 8 + bob, WOOD_D); P(SW - 1, 8 + bob, BRONZE); P(SW - 1, 7 + bob, BRONZE_D)
        else:
            line(cx + 4, 0, cx + 4, 13 + bob, WOOD_D); P(cx + 4, 0, BRONZE); P(cx + 4, 1, BRONZE)
        for y in range(7 + bob, 12 + bob):       # round shield
            for x in range(cx - 5, cx - 1):
                edge = y in (7 + bob, 11 + bob) or x in (cx - 5, cx - 2)
                if not ((y in (7 + bob, 11 + bob)) and x in (cx - 5, cx - 2)):
                    P(x, y, MAG_DD if edge else MAG)
        P(cx - 4, 9 + bob, BRONZE)
    elif kind == "archer":
        sx = cx + 3 if frame != 3 else cx + 2
        for y, x in [(4, 4), (5, 5), (6, 5), (7, 5), (8, 5), (9, 5), (10, 5), (11, 4)]:
            P(cx + x, y + bob, WOOD)
        line(cx + 4, 4 + bob, sx, 8 + bob, CLOTH_D); line(sx, 8 + bob, cx + 4, 11 + bob, CLOTH_D)
        for y in range(6 + bob, 11 + bob):
            P(cx - 3, y, MAG_D)
        P(cx - 3, 5 + bob, WOOD_D)
    elif kind == "axeman":
        if frame == 3:
            line(cx + 3, 8 + bob, cx + 5, 6 + bob, WOOD_D)
            for y in range(4, 8):               # (the head just inside the frame's right edge)
                P(SW - 2, y + bob, BRONZE); P(SW - 1, y + bob, BRONZE_D)
        else:
            line(cx + 4, 3 + bob, cx + 4, 10 + bob, WOOD_D)
            for y in range(3, 6):
                P(cx + 5, y + bob, BRONZE); P(cx + 6, y + bob, BRONZE_D)
        for y in range(7 + bob, 11 + bob):
            P(cx - 4, y, MAG); P(cx - 3, y, MAG_D)
    elif kind == "scout":
        # a light walking spear held forward, a horn at the hip, a headband
        if frame == 3:
            line(cx + 1, 7 + bob, SW - 1, 6 + bob, WOOD_D); P(SW - 1, 6 + bob, BRONZE)
        else:
            line(cx + 4, 2 + bob, cx + 3, 13 + bob, WOOD_D); P(cx + 4, 1 + bob, BRONZE); P(cx + 4, 2 + bob, BRONZE_D)
        P(cx + 2, 10 + bob, (236, 224, 196)); P(cx + 3, 11 + bob, (236, 224, 196)); P(cx + 3, 10 + bob, (200, 186, 150))
        for x in range(cx - 2, cx + 3):
            P(x, 2 + bob, MAG)
    elif kind == "slinger":
        if frame == 3:
            line(hx, hy2, hx + 2, hy2 - 3, CLOTH_D); P(hx + 3, hy2 - 3, STONE_D)
        else:
            line(hx, hy2, hx, hy2 + 3, CLOTH_D); P(hx, hy2 + 4, STONE_D)
        P(cx - 3, 9 + bob, MAG_D); P(cx - 3, 10 + bob, MAG_D)
    elif kind == "hero":
        if frame == 3:
            line(cx + 4, 7 + bob, SW - 2, 5 + bob, BRONZE)
        else:
            line(cx + 4, 8 + bob, cx + 6, 2 + bob, BRONZE)
        P(cx + 4, 8 + bob, BRONZE_D)
        for y in range(6 + bob, 13 + bob):
            for x in range(cx - 5, cx - 1):
                P(x, y, BRONZE if x in (cx - 5, cx - 2) or y in (6 + bob, 12 + bob) else MAG)
    civ_figure(P, cx, 6 + bob, 9 + bob, cx, hy, True, kind)
    if kind == "leader":
        # long robe to the ankles, magenta cape, gold headband, tall staff
        for y in range(12 + bob, 15):
            for x in range(cx - 2, cx + 3):
                P(x, y, tunic_d if x == cx + 2 else tunic)
        for y in range(6 + bob, 14):
            P(cx - 3, y, MAG_D if y > 9 else MAG)
        if not STYLE.get("leader_cap"):
            for x in range(cx - 2, cx + 3):
                P(x, hy + 1, BRONZE)
            P(cx - 1, hy, HAIR); P(cx, hy, HAIR); P(cx + 1, hy, HAIR)
        else:
            civ_figure(P, cx, 6 + bob, 9 + bob, cx, hy, True, kind)
        sx = hx + 1 if frame != 3 else hx + 2
        line(sx, 1 + bob, sx, 15, WOOD_D)
        P(sx, 0 + bob, BRONZE); P(sx - 1, 1 + bob, BRONZE); P(sx + 1, 1 + bob, BRONZE)
    # dark outline around everything
    solid = [(x, y) for y in range(SH) for x in range(SW) if px[x, y][3] == 255]
    sset = set(solid)
    for (x, y) in solid:
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < SW and 0 <= ny < SH and (nx, ny) not in sset and px[nx, ny][3] < 255:
                px[nx, ny] = OUT + (255,)
    # ground shadow (under the outline)
    for x in range(cx - 3, cx + 4):
        if px[x, 17][3] == 0:
            px[x, 17] = (0, 0, 0, 70)
    return img



# ---------------------------------------------------------------- villager work animations
ACTIONS = ["farm", "chop", "mine", "dig", "build", "pick", "hunt", "butcher"]   # sheet rows 1..8


def villager_action(action, f):
    """One 14x18 frame of a villager doing a job, facing right. 4 frames per job."""
    img = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
    px = img.load()

    def P(x, y, c):
        if 0 <= x < SW and 0 <= y < SH:
            px[x, y] = c if len(c) == 4 else c + (255,)

    def line(x0, y0, x1, y1, c):
        n = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in range(n + 1):
            P(round(x0 + (x1 - x0) * i / n), round(y0 + (y1 - y0) * i / n), c)

    cx = 5
    kneel = action in ("build", "butcher")
    # how far the body leans into the work on each frame
    lean = {"farm": [0, 0, 1, 1], "chop": [0, 0, 1, 0], "mine": [-1, 0, 1, 1], "dig": [1, 0, -1, 0],
            "build": [0, 0, 1, 0], "pick": [0, 0, 0, 0], "hunt": [-1, 0, 1, 0], "butcher": [0, 1, 0, 1]}[action][f]
    top = 6 + (3 if kneel else 0)
    # legs
    if kneel:
        P(cx - 1, 14, SKIN_D); P(cx - 1, 15, SKIN_D); P(cx, 15, SKIN_D); P(cx + 1, 15, SKIN_D)
        P(cx + 2, 15, SKIN); P(cx + 2, 16, DARK); P(cx - 2, 16, DARK)
        for y in range(13, 15):
            P(cx + 1, y, SKIN)
    else:
        for y in range(12, 16):
            P(cx - 1, y, SKIN_D); P(cx + 1, y, SKIN)
        P(cx - 1, 16, DARK); P(cx + 1, 16, DARK)
    # tunic + sash
    bx = cx + lean
    for y in range(top, top + 6):
        for x in range(bx - 2, bx + 3):
            P(x, y, CLOTH_D if x == bx + 2 or y == top + 5 else CLOTH)
    for x in range(bx - 2, bx + 3):
        P(x, top + 3, MAG)
    # basket on the back (not when hunting)
    if action != "hunt":
        for y in range(top + 1, top + 5):
            P(bx - 3, y, (206, 170, 100))
    # head
    hx = bx + (1 if lean > 0 else 0)
    hy = top - 5
    for x in range(hx - 1, hx + 2):
        P(x, hy, HAIR)
    for x in range(hx - 2, hx + 3):
        P(x, hy + 1, HAIR); P(x, hy + 2, SKIN); P(x, hy + 3, SKIN)
    P(hx - 2, hy + 2, HAIR); P(hx + 1, hy + 2, DARK); P(hx + 2, hy + 3, SKIN_D); P(hx, hy + 4, SKIN_D)
    civ_figure(P, bx, top, top + 3, hx, hy, not kneel, "villager")
    sx, sy = bx + 2, top + 1            # shoulder
    # ---- tool / arm poses
    if action in ("farm", "chop", "mine", "build"):
        # (hand, tool-head) positions for the 4-frame swing (leaning in, sx + 4 is as far as a head fits in the frame)
        poses = {
            "farm":  [((sx + 1, sy - 3), (sx - 2, sy - 7)), ((sx + 2, sy - 2), (sx + 3, sy - 7)),
                      ((sx + 2, sy + 2), (sx + 4, sy + 8)), ((sx + 2, sy + 1), (sx + 4, sy + 5))],
            "chop":  [((sx, sy - 3), (sx - 3, sy - 6)), ((sx + 1, sy - 3), (sx + 2, sy - 8)),
                      ((sx + 2, sy), (sx + 4, sy - 1)), ((sx + 2, sy + 2), (sx + 5, sy + 5))],
            "mine":  [((sx, sy - 3), (sx - 3, sy - 6)), ((sx + 1, sy - 3), (sx + 2, sy - 8)),
                      ((sx + 2, sy + 1), (sx + 4, sy + 5)), ((sx + 2, sy + 1), (sx + 4, sy + 4))],
            "build": [((sx + 1, sy - 2), (sx + 1, sy - 6)), ((sx + 2, sy), (sx + 5, sy - 2)),
                      ((sx + 2, sy + 2), (sx + 4, sy + 4)), ((sx + 2, sy + 1), (sx + 5, sy + 1))],
        }
        (hx2, hy2), (tx, ty) = poses[action][f]
        line(sx, sy, hx2, hy2, SKIN)
        line(hx2, hy2, tx, ty, WOOD_D)
        if action == "farm":
            P(tx, ty, STONE_D); P(tx + 1, ty, STONE_D); P(tx + 1, ty + 1 if ty < 16 else ty, STONE_D)
            if f == 2:
                P(tx - 1, 16, (150, 110, 70)); P(tx - 2, 16, (150, 110, 70)); P(tx - 1, 15, (120, 86, 54))
        elif action == "chop":
            P(tx, ty, STONE_L); P(tx + 1, ty, STONE_D); P(tx, ty + 1, STONE_D); P(tx + 1, ty - 1, STONE_D)
            if f == 2:
                P(SW - 1, ty - 2, WOOD_L); P(SW - 2, ty + 2, WOOD); P(SW - 1, ty + 1, (220, 180, 120))
        elif action == "mine":
            P(tx - 1, ty - 1, STONE_D); P(tx, ty, STONE_D); P(tx + 1, ty, STONE_D); P(tx + 1, ty + 1, STONE_D)
            if f == 2:
                P(SW - 1, ty - 1, (255, 230, 120)); P(SW - 2, ty - 2, (255, 200, 80)); P(SW - 1, ty + 2, (255, 230, 120))
        elif action == "build":
            P(tx, ty, STONE_D); P(tx + 1, ty, STONE_D); P(tx, ty - 1, STONE_D)
            if f == 2:
                P(SW - 2, 16, (200, 180, 150, 200)); P(SW - 1, 15, (220, 200, 170, 160)); P(SW - 3, 15, (200, 180, 150, 180))
            # a mud brick being laid
            for x in range(SW - 4, SW - 1):
                P(x, 16, (196, 150, 100)); P(x, 17, (160, 118, 78))
    elif action == "dig":
        # shovel: down in the ground, lifting a lump of clay, tossing it, back
        poses = [((sx + 2, sy + 2), (sx + 4, sy + 8), None), ((sx + 2, sy), (sx + 5, sy + 3), (sx + 5, sy + 2)),
                 ((sx + 1, sy - 2), (sx + 3, sy - 6), (sx + 4, sy - 8)), ((sx + 2, sy + 1), (sx + 5, sy + 5), None)]
        (hx2, hy2), (tx, ty), lump = poses[f]
        line(sx, sy, hx2, hy2, SKIN)
        line(hx2, hy2, tx, ty, WOOD_D)
        P(tx, ty, STONE_D); P(tx + 1, ty, STONE_D); P(tx, ty + 1, STONE_D); P(tx + 1, ty + 1, STONE)
        if lump:
            P(lump[0], lump[1], CLAY); P(lump[0] + 1, lump[1], CLAY_D); P(lump[0], lump[1] - 1, CLAY_L)
    elif action == "pick":
        poses = [(sx + 3, sy - 5), (sx + 4, sy - 2), (sx - 3, sy + 3), (sx + 3, sy - 4)]
        hx2, hy2 = poses[f]
        line(sx, sy, hx2, hy2, SKIN)
        if f in (1, 2):
            P(hx2 + (0 if f == 2 else 1), hy2 - 1, (210, 50, 44)); P(hx2 + 1, hy2, (150, 40, 120))
    elif action == "hunt":
        # spear: wind up, throw, it flies, recover
        if f == 0:
            line(sx - 1, sy - 1, sx - 2, sy - 4, SKIN); line(sx - 6, sy - 3, sx + 3, sy - 6, WOOD_D); P(sx + 3, sy - 6, BRONZE)
        elif f == 1:
            line(sx, sy, sx + 2, sy - 4, SKIN); line(sx - 3, sy - 2, sx + 6, sy - 6, WOOD_D); P(sx + 6, sy - 6, BRONZE)
        elif f == 2:
            line(sx, sy, sx + 4, sy - 2, SKIN); line(sx + 5, sy - 5, SW - 1, sy - 7, WOOD_D); P(SW - 1, sy - 7, BRONZE)
        else:
            line(sx, sy, sx + 3, sy + 2, SKIN)
    elif action == "butcher":
        hx2, hy2 = [(sx + 3, sy + 2), (sx + 4, sy + 4), (sx + 3, sy + 3), (sx + 4, sy + 4)][f]
        line(sx, sy, hx2, hy2, SKIN)
        P(hx2 + 1, hy2 - 1, STONE_L); P(hx2 + 2, hy2 - 2, STONE_L)
        if f in (1, 3):
            P(SW - 2, 16, (170, 40, 40)); P(SW - 3, 17, (140, 30, 30))
    # back arm
    P(bx - 2, top + 1, SKIN_D)
    # outline + shadow, same as other units
    solid = [(x, y) for y in range(SH) for x in range(SW) if px[x, y][3] == 255]
    sset = set(solid)
    for (x, y) in solid:
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < SW and 0 <= ny < SH and (nx, ny) not in sset and px[nx, ny][3] < 255:
                px[nx, ny] = OUT + (255,)
    for x in range(cx - 3, cx + 4):
        if px[x, 17][3] == 0:
            px[x, 17] = (0, 0, 0, 70)
    return img


def carry_items():
    """What a villager carries home on the shoulder: food, wood, clay, metal (8x8 each)."""
    sheet = Image.new("RGBA", (32, 8), (0, 0, 0, 0)); d = ImageDraw.Draw(sheet)
    # food basket with fruit
    d.rectangle([1, 4, 6, 7], fill=(206, 170, 100, 255)); d.line([(1, 5), (6, 5)], fill=(160, 120, 60, 255))
    d.point((2, 3), fill=(210, 50, 44, 255)); d.point((4, 2), fill=(150, 40, 120, 255)); d.point((5, 3), fill=(230, 180, 60, 255)); d.point((3, 3), fill=(98, 150, 58, 255))
    # logs
    for i, y in enumerate((5, 3)):
        d.rectangle([8 + i, y, 14, y + 2], fill=WOOD + (255,)); d.point((15, y + 1), fill=(224, 184, 120, 255))
    # clay lump
    d.ellipse([17, 2, 23, 7], fill=CLAY + (255,)); d.point((19, 3), fill=CLAY_L + (255,)); d.point((21, 6), fill=CLAY_D + (255,))
    # copper ore
    d.polygon([(25, 6), (27, 2), (30, 3), (31, 6), (28, 7)], fill=STONE + (255,)); d.point((27, 4), fill=(210, 120, 60, 255)); d.point((29, 5), fill=(80, 170, 130, 255))
    out = sheet.copy(); px = out.load()
    for y in range(8):
        for x in range(32):
            if sheet.getpixel((x, y))[3] == 255:
                for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if 0 <= nx < 32 and 0 <= ny < 8 and sheet.getpixel((nx, ny))[3] == 0:
                        px[nx, ny] = OUT + (255,)
    return out


def gazelle_frames():
    """Gazelle: grazing (head up / head down) and lying dead. Same footprint as a resource tile."""
    frames = []
    for f in range(3):
        img = Image.new("RGBA", (32, 40), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
        BODY = (190, 132, 74); BODY_D = (150, 98, 52); BELLY = (240, 226, 200)
        d.ellipse([8, 36, 24, 39], fill=(0, 0, 0, 60))
        if f < 2:
            d.ellipse([9, 26, 22, 32], fill=BODY + (255,))
            d.line([(10, 31), (22, 31)], fill=BELLY + (255,))
            d.line([(13, 29), (21, 29)], fill=BODY_D + (255,))          # flank stripe
            for x in (10, 12, 19, 21):
                d.line([(x, 32), (x, 37)], fill=BODY_D + (255,))
            d.point((9, 27), fill=BELLY + (255,)); d.point((8, 26), fill=BODY_D + (255,))   # tail
            if f == 0:
                d.line([(21, 27), (23, 22)], fill=BODY + (255,), width=2)
                d.ellipse([22, 19, 26, 23], fill=BODY + (255,)); d.point((25, 21), fill=OUT + (255,))
                d.line([(23, 19), (22, 14)], fill=(70, 50, 36, 255)); d.line([(24, 19), (24, 14)], fill=(70, 50, 36, 255))
            else:
                d.line([(21, 28), (24, 33)], fill=BODY + (255,), width=2)
                d.ellipse([23, 32, 27, 36], fill=BODY + (255,))
                d.line([(24, 32), (22, 28)], fill=(70, 50, 36, 255)); d.line([(25, 32), (25, 28)], fill=(70, 50, 36, 255))
                d.point((27, 37), fill=(98, 150, 58, 255)); d.point((26, 37), fill=(150, 196, 80, 255))
        else:
            d.ellipse([7, 31, 22, 36], fill=BODY + (255,)); d.line([(9, 34), (21, 34)], fill=BELLY + (255,))
            d.ellipse([20, 32, 25, 36], fill=BODY + (255,)); d.line([(23, 32), (27, 29)], fill=(70, 50, 36, 255))
            for x in (11, 14, 17):
                d.line([(x, 36), (x + 3, 38)], fill=BODY_D + (255,))
            d.point((15, 33), fill=(160, 30, 30, 255)); d.point((16, 33), fill=(130, 20, 20, 255))
        px = img.load()
        solid = {(x, y) for y in range(40) for x in range(32) if px[x, y][3] == 255}
        for (x, y) in list(solid):
            for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if 0 <= nx < 32 and 0 <= ny < 40 and (nx, ny) not in solid and px[nx, ny][3] < 200:
                    px[nx, ny] = OUT + (255,)
        frames.append(img)
    return frames


def make_animals_and_carry():
    fr = gazelle_frames()
    sheet = Image.new("RGBA", (32 * 3, 40), (0, 0, 0, 0))
    for i, im in enumerate(fr):
        sheet.paste(im, (i * 32, 0))
    save(sheet.resize((sheet.width * PX, sheet.height * PX), Image.NEAREST), "resources/gazelle.png")
    ci = carry_items()
    save(ci.resize((ci.width * PX, ci.height * PX), Image.NEAREST), "units/carry.png")


def make_units():
    global UW, UH
    UW, UH = SW * PX, SH * PX
    for kind in ["villager", "spearman", "archer", "axeman", "slinger", "hero", "leader", "scout"]:
        rows = 1 + (len(ACTIONS) if kind == "villager" else 0)
        sheet = Image.new("RGBA", (UW * 5, UH * rows), (0, 0, 0, 0))
        for f in range(5):
            sheet.paste(unit_small(kind, f).resize((UW, UH), Image.NEAREST), (f * UW, 0))
        if kind == "villager":
            for r, act in enumerate(ACTIONS):
                for f in range(4):
                    sheet.paste(villager_action(act, f).resize((UW, UH), Image.NEAREST), (f * UW, (r + 1) * UH))
        save(sheet, f"units/{kind}.png")
    make_animals_and_carry()


# ---------------------------------------------------------------- resources
def res_img(kind, variant):
    iso = Iso(1, 48)
    img = iso.new(); d = ImageDraw.Draw(img)
    cx, cy = iso.p(0.5, 0.5)
    cx, cy = round(cx), round(cy)
    if kind == "palm":
        d.ellipse([cx - 10, cy - 3, cx + 10, cy + 3], fill=(0, 0, 0, 60))
        h = 30 + variant * 6
        for k in range(h):
            off = int((k / h) ** 2 * (5 if variant % 2 else -5))
            d.point((cx + off, cy - k), fill=WOOD + (255,)); d.point((cx + off + 1, cy - k), fill=WOOD_D + (255,))
            if k % 4 == 0: d.point((cx + off, cy - k), fill=WOOD_D + (255,))
        tx, ty = cx + (5 if variant % 2 else -5), cy - h
        for dx, dy in [(-14, 5), (14, 5), (-10, -3), (10, -3), (0, -7), (-15, 0), (15, 0), (-6, 6), (6, 6)]:
            d.line([(tx, ty), (tx + dx, ty + dy)], fill=GREEN + (255,), width=2)
            d.line([(tx + dx // 2, ty + dy // 2 + 1), (tx + dx, ty + dy + 1)], fill=GREEN_D + (255,))
        d.ellipse([tx - 2, ty - 1, tx + 2, ty + 3], fill=(140, 90, 40, 255))
    elif kind == "cedar":
        d.ellipse([cx - 12, cy - 3, cx + 12, cy + 3], fill=(0, 0, 0, 60))
        d.line([(cx, cy), (cx, cy - 8)], fill=WOOD_D + (255,), width=3)
        for k, (w, y) in enumerate([(14, 8), (11, 16), (8, 24), (5, 31)]):
            poly(d, [(cx - w, cy - y), (cx, cy - y - 12), (cx + w, cy - y)], (GREEN_D if k % 2 else (60, 92, 40)) + (255,))
            d.line([(cx - w, cy - y), (cx + w, cy - y)], fill=(44, 70, 30, 255))
    elif kind == "bush":
        d.ellipse([cx - 12, cy - 3, cx + 12, cy + 4], fill=(0, 0, 0, 60))
        d.ellipse([cx - 12, cy - 14, cx + 12, cy + 2], fill=GREEN_D + (255,))
        d.ellipse([cx - 9, cy - 16, cx + 8, cy - 2], fill=GREEN + (255,))
        for _ in range(9):
            x, y = cx + rng.randint(-9, 9), cy + rng.randint(-13, -2)
            d.rectangle([x, y, x + 1, y + 1], fill=(200, 60, 50, 255))
    elif kind == "clay":
        poly(d, diamond(TW - 8, TH - 6, 4, iso.h + 3), CLAY_D + (255,))
        poly(d, diamond(TW - 20, TH - 14, 10, iso.h + 7), (100, 52, 36, 255))
        for (ox, oy, r) in [(-14, -2, 7), (12, 0, 6), (0, 6, 5)]:
            d.ellipse([cx + ox - r, cy + oy - r, cx + ox + r, cy + oy + r // 2], fill=CLAY + (255,), outline=CLAY_D + (255,))
            d.point((cx + ox - 2, cy + oy - r + 2), fill=CLAY_L + (255,))
    elif kind == "metal":
        d.ellipse([cx - 16, cy - 3, cx + 16, cy + 5], fill=(0, 0, 0, 60))
        for (ox, oy, r) in [(-8, -2, 10), (8, 0, 8), (0, 4, 7)]:
            d.ellipse([cx + ox - r, cy + oy - r * 1.4, cx + ox + r, cy + oy + r * 0.4], fill=STONE + (255,), outline=STONE_D + (255,))
            d.ellipse([cx + ox - r // 2, cy + oy - r * 1.2, cx + ox, cy + oy - r * 0.6], fill=STONE_L + (255,))
        for _ in range(10):
            x, y = cx + rng.randint(-14, 12), cy + rng.randint(-14, 2)
            if img.getpixel((x, y))[3]:
                d.point((x, y), fill=rng.choice([(70, 150, 110), BRONZE, (220, 140, 60)]) + (255,))
    return img


def make_resources():
    for kind, nv in [("palm", 3), ("cedar", 2), ("bush", 2), ("clay", 1), ("metal", 1)]:
        for v in range(nv):
            save(pixelate(res_img(kind, v)), f"resources/{kind}_{v}.png")


# ---------------------------------------------------------------- icons
ICON_COLS = {"unit": (150, 168, 120), "building": (190, 160, 112), "tech": (176, 132, 96), "res": (160, 150, 140), "civ": (204, 170, 90)}


def carved_icon(src, cat):
    return _carved(src, cat).resize((40, 40), Image.NEAREST)


def _carved(src, cat):
    S = 20
    base = ICON_COLS[cat]
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, S - 1, S - 1], fill=tuple(int(c * 0.6) for c in base) + (255,))
    d.rectangle([1, 1, S - 2, S - 2], fill=base + (255,))
    d.line([(2, S - 3), (S - 3, S - 3)], fill=tuple(int(c * 0.75) for c in base) + (255,))
    s = src.copy()
    bb = s.getbbox()
    if bb: s = s.crop(bb)
    s.thumbnail((16, 16), Image.NEAREST)
    alpha = s.split()[3].point(lambda a: 255 if a > 100 else 0)
    hi = Image.new("RGBA", s.size, tuple(min(255, int(c * 1.25)) for c in base) + (255,))
    lo = Image.new("RGBA", s.size, tuple(int(c * 0.55) for c in base) + (255,))
    ox, oy = (S - s.width) // 2, (S - s.height) // 2
    img.paste(lo, (ox + 1, oy + 1), alpha)
    img.paste(hi, (ox, oy - 1), alpha)
    mid = Image.new("RGBA", s.size, tuple(int(c * 0.92) for c in base) + (255,))
    img.paste(mid, (ox, oy), alpha)
    return img


def glyph(name):
    g = Image.new("RGBA", (30, 30), (0, 0, 0, 0)); d = ImageDraw.Draw(g)
    c = (255, 255, 255, 255)
    if name == "bronze_weapons":
        d.line([(6, 24), (24, 6)], fill=c, width=3); d.polygon([(20, 4), (26, 4), (26, 10)], fill=c)
        d.line([(8, 18), (12, 22)], fill=c, width=3)
    elif name == "bronze_armor":
        d.polygon([(6, 6), (24, 6), (22, 24), (15, 27), (8, 24)], fill=c)
    elif name == "fletching":
        d.line([(5, 25), (25, 5)], fill=c, width=2); d.polygon([(21, 3), (27, 3), (27, 9)], fill=c)
        d.line([(5, 25), (3, 19)], fill=c, width=2); d.line([(5, 25), (11, 27)], fill=c, width=2)
    elif name == "irrigation":
        for y in (8, 15, 22):
            d.line([(3, y), (9, y - 3), (15, y), (21, y - 3), (27, y)], fill=c, width=2)
    elif name == "masonry":
        for r, y in enumerate((6, 13, 20)):
            for x in range(2 + (r % 2) * 4, 28, 8):
                d.rectangle([x, y, x + 6, y + 5], fill=c)
    elif name == "bronze_age":
        d.ellipse([5, 5, 25, 25], outline=c, width=3); d.ellipse([12, 12, 18, 18], fill=c)
        for a in range(8):
            import math
            x, y = 15 + 13 * math.cos(a * math.pi / 4), 15 + 13 * math.sin(a * math.pi / 4)
            d.line([(15, 15), (x, y)], fill=c)
    elif name == "wheel":
        d.ellipse([4, 4, 26, 26], outline=c, width=3)
        d.line([(15, 4), (15, 26)], fill=c, width=2); d.line([(4, 15), (26, 15)], fill=c, width=2)
    elif name == "tools":
        d.line([(6, 26), (20, 8)], fill=c, width=3); d.rectangle([16, 4, 26, 9], fill=c)
    elif name == "iron":
        d.polygon([(4, 20), (10, 12), (26, 12), (20, 20)], fill=c); d.polygon([(4, 20), (20, 20), (20, 24), (4, 24)], fill=c)
    elif name == "bow":
        d.arc([4, 3, 22, 27], 270, 90, fill=c, width=3); d.line([(13, 4), (13, 26)], fill=c, width=1)
        d.line([(6, 15), (27, 15)], fill=c, width=2); d.polygon([(24, 12), (28, 15), (24, 18)], fill=c)
    elif name == "sheaf":
        for x in (9, 15, 21):
            d.line([(15, 26), (x, 6)], fill=c, width=2); d.ellipse([x - 2, 3, x + 2, 9], fill=c)
        d.line([(10, 18), (20, 18)], fill=c, width=3)
    elif name == "spears":
        for x in (8, 15, 22):
            d.line([(x, 27), (x, 6)], fill=c, width=2); d.polygon([(x - 2, 7), (x, 2), (x + 2, 7)], fill=c)
    elif name == "tablet":
        d.rectangle([7, 3, 23, 27], fill=c)
        for y in range(7, 25, 4):
            for x in range(10, 21, 4):
                d.point((x, y), fill=(0, 0, 0, 0)); d.point((x + 1, y + 1), fill=(0, 0, 0, 0))
    elif name == "civ_wanderers":
        d.polygon([(3, 26), (15, 5), (27, 26)], fill=c); d.polygon([(12, 26), (15, 18), (18, 26)], fill=(0, 0, 0, 0))
    elif name == "civ_hittites":
        d.line([(15, 4), (15, 28)], fill=c, width=3)
        d.polygon([(15, 8), (4, 4), (4, 16), (15, 12)], fill=c); d.polygon([(15, 8), (26, 4), (26, 16), (15, 12)], fill=c)
    elif name == "civ_egyptians":
        d.polygon([(2, 26), (15, 4), (28, 26)], fill=c); d.line([(15, 4), (22, 26)], fill=(0, 0, 0, 0))
    elif name == "civ_assyrians":
        d.ellipse([11, 9, 19, 17], fill=c)
        d.polygon([(11, 13), (1, 8), (3, 13), (1, 17)], fill=c); d.polygon([(19, 13), (29, 8), (27, 13), (29, 17)], fill=c)
        d.line([(15, 17), (15, 26)], fill=c, width=2)
    elif name == "civ_babylonians":
        for i, (w, y) in enumerate([(26, 22), (19, 16), (12, 10), (6, 5)]):
            d.rectangle([15 - w // 2, y, 15 + w // 2, y + 5], fill=c)
    else:
        d.text((8, 8), name[:2].upper(), fill=c)
    return g


def make_icons():
    for kind in ["villager", "spearman", "archer", "axeman", "slinger", "hero", "leader"]:
        sheet = Image.open(os.path.join(ROOT, f"units/{kind}.png"))
        save(carved_icon(sheet.crop((0, 0, UW, UH)), "unit"), f"icons/unit_{kind}.png")
    for kind in BUILDINGS:
        save(carved_icon(Image.open(os.path.join(ROOT, f"buildings/{kind}_2.png")), "building"), f"icons/bld_{kind}.png")
    for t in ["bronze_weapons", "bronze_armor", "fletching", "irrigation", "masonry", "bronze_age", "wheel", "tools",
              "iron", "bow", "sheaf", "spears", "tablet"]:
        save(carved_icon(glyph(t), "tech"), f"icons/tech_{t}.png")
    for c in ["wanderers", "hittites", "egyptians", "assyrians", "babylonians"]:
        save(carved_icon(glyph("civ_" + c), "civ"), f"icons/civ_{c}.png")
    for r in ["food", "wood", "clay", "metal"]:
        src = {"food": "resources/bush_0.png", "wood": "resources/cedar_0.png", "clay": "resources/clay_0.png", "metal": "resources/metal_0.png"}[r]
        save(carved_icon(Image.open(os.path.join(ROOT, src)), "res"), f"icons/res_{r}.png")


# ---------------------------------------------------------------- UI
UI_OUT = (40, 26, 18)
CLAY_P = (92, 64, 42); CLAY_PL = (112, 80, 54); CLAY_PD = (70, 48, 32)
BRZ = (196, 138, 60); BRZ_L = (238, 190, 104); BRZ_D = (122, 80, 34)
SANDST = (214, 182, 130); SANDST_L = (236, 210, 160); SANDST_D = (168, 132, 88)
TURQ = (70, 160, 150); TURQ_D = (40, 104, 100)
PAPY = (232, 214, 170); PAPY_D = (200, 178, 130)


def up(img):
    return img.resize((img.width * PX, img.height * PX), Image.NEAREST)


def ui_panel():
    S = 24
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0)); px = img.load()
    for y in range(S):
        for x in range(S):
            px[x, y] = CLAY_P + (245,)
    for _ in range(40):
        x, y = rng.randrange(4, S - 4), rng.randrange(4, S - 4)
        px[x, y] = rng.choice([CLAY_PL, CLAY_PD]) + (245,)
    for i in range(S):
        for (x, y) in [(i, 0), (i, S - 1), (0, i), (S - 1, i)]:
            px[x, y] = UI_OUT + (255,)
        for (x, y, c) in [(i, 1, BRZ_L), (1, i, BRZ_L), (i, S - 2, BRZ_D), (S - 2, i, BRZ_D),
                          (i, 2, BRZ), (2, i, BRZ), (i, S - 3, BRZ), (S - 3, i, BRZ)]:
            if 0 < x < S - 1 and 0 < y < S - 1:
                px[x, y] = c + (255,)
        for (x, y) in [(i, 3), (3, i), (i, S - 4), (S - 4, i)]:
            if 2 < x < S - 3 and 2 < y < S - 3:
                px[x, y] = UI_OUT + (255,)
    # corner rivets
    for (x, y) in [(2, 2), (S - 3, 2), (2, S - 3), (S - 3, S - 3)]:
        px[x, y] = BRZ_L + (255,); px[x + (1 if x < 5 else -1), y] = BRZ_D + (255,)
    return img


def meander_band(w=32, h=12, base=CLAY_PD):
    """Repeating Greek-key band: a classic ancient border."""
    img = Image.new("RGBA", (w, h), base + (255,)); px = img.load()
    for x in range(w):
        px[x, 0] = UI_OUT + (255,); px[x, 1] = BRZ_L + (255,); px[x, h - 2] = BRZ_D + (255,); px[x, h - 1] = UI_OUT + (255,)
    # 8-pixel meander unit
    unit = ["########",
            "#......#",
            "#.####.#",
            "#.#..#.#",
            "#.#.##.#",
            "#.#....#",
            "#.######"]
    for x in range(w):
        for y in range(7):
            if unit[y][x % 8] == "#":
                px[x, 3 + y - 1] = BRZ + (255,)
    return img


def ui_button(state):
    W, H = 16, 12
    base, lt, dk, rim = {
        "normal": (SANDST, SANDST_L, SANDST_D, UI_OUT),
        "hover": ((232, 202, 150), (250, 232, 190), (186, 150, 100), BRZ_D),
        "pressed": (SANDST_D, SANDST, (140, 106, 70), UI_OUT),
        "disabled": ((128, 116, 100), (148, 136, 118), (104, 94, 80), (64, 54, 44)),
    }[state]
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0)); px = img.load()
    for y in range(H):
        for x in range(W):
            edge = x in (0, W - 1) or y in (0, H - 1)
            corner = (x in (0, W - 1)) and (y in (0, H - 1))
            if corner:
                continue
            if edge:
                px[x, y] = rim + (255,)
            elif (y == 1 or x == 1) and state != "pressed":
                px[x, y] = lt + (255,)
            elif (y == H - 2 or x == W - 2) and state != "pressed":
                px[x, y] = dk + (255,)
            elif state == "pressed" and (y == 1 or x == 1):
                px[x, y] = dk + (255,)
            else:
                px[x, y] = base + (255,)
    if state == "hover":   # bronze glint at the corners
        for (x, y) in [(1, 1), (W - 2, 1), (1, H - 2), (W - 2, H - 2)]:
            px[x, y] = BRZ_L + (255,)
    return img


def ui_slot():
    S = 16
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0)); px = img.load()
    for y in range(S):
        for x in range(S):
            if (x in (0, S - 1)) and (y in (0, S - 1)):
                continue
            if x in (0, S - 1) or y in (0, S - 1):
                px[x, y] = UI_OUT + (255,)
            elif x == 1 or y == 1:
                px[x, y] = BRZ_D + (255,)
            elif x == S - 2 or y == S - 2:
                px[x, y] = BRZ_L + (255,)
            else:
                px[x, y] = (46, 32, 24, 255)
    return img


def ui_field():
    S = 12
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0)); px = img.load()
    for y in range(S):
        for x in range(S):
            if x in (0, S - 1) or y in (0, S - 1):
                px[x, y] = UI_OUT + (255,)
            elif x == 1 or y == 1:
                px[x, y] = (30, 20, 14, 255)
            elif x == S - 2 or y == S - 2:
                px[x, y] = CLAY_PL + (255,)
            else:
                px[x, y] = (54, 38, 28, 255)
    return img


def ui_papyrus():
    S = 16
    img = Image.new("RGBA", (S, S), PAPY + (250,)); px = img.load()
    for y in range(S):
        for x in range(S):
            if x in (0, S - 1) or y in (0, S - 1):
                px[x, y] = UI_OUT + (255,)
            elif y in (1, S - 2):
                px[x, y] = PAPY_D + (255,)
            elif (x + y * 3) % 7 == 0:
                px[x, y] = (222, 202, 156, 250)   # papyrus fibres
    return img


def ui_cursor():
    rows = ["X...........",
            "XX..........",
            "XLX.........",
            "XLBX........",
            "XLBBX.......",
            "XLBBBX......",
            "XLBBBBX.....",
            "XLBBBBBX....",
            "XLBBBBBBX...",
            "XLBBBBXXXX..",
            "XLBXBBX.....",
            "XLX.XBBX....",
            "XX..XBBX....",
            "X....XBBX...",
            ".....XBBX...",
            "......XX...."]
    img = Image.new("RGBA", (12, 16), (0, 0, 0, 0)); px = img.load()
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch == "X": px[x, y] = UI_OUT + (255,)
            elif ch == "L": px[x, y] = BRZ_L + (255,)
            elif ch == "B": px[x, y] = BRZ + (255,)
    return img


def ui_sun():
    """Winged sun disk ornament for titles."""
    W, H = 56, 16
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
    cx, cy = W // 2, 8
    for side in (-1, 1):
        for k in range(5):
            y = cy - 3 + k * 2
            x0 = cx + side * 6
            x1 = cx + side * (24 - k * 3)
            d.line([(x0, y), (x1, y + (1 if k > 2 else 0))], fill=(TURQ if k % 2 == 0 else TURQ_D) + (255,), width=2)
        d.line([(cx + side * 6, cy - 4), (cx + side * 25, cy - 4)], fill=BRZ_L + (255,))
    d.ellipse([cx - 6, cy - 6, cx + 6, cy + 6], fill=UI_OUT + (255,))
    d.ellipse([cx - 5, cy - 5, cx + 5, cy + 5], fill=BRZ + (255,))
    d.ellipse([cx - 3, cy - 4, cx + 2, cy + 1], fill=BRZ_L + (255,))
    d.ellipse([cx - 3, cy + 6, cx + 3, cy + 9], fill=MAG_D + (255,))  # serpent tail hint, team colour
    return img


def ui_grabber():
    img = Image.new("RGBA", (6, 8), (0, 0, 0, 0)); px = img.load()
    for y in range(8):
        for x in range(6):
            if x in (0, 5) or y in (0, 7):
                if not ((x in (0, 5)) and (y in (0, 7))):
                    px[x, y] = UI_OUT + (255,)
            else:
                px[x, y] = (BRZ_L if x == 1 or y == 1 else BRZ) + (255,)
    return img


def ui_bar(col, colL):
    img = Image.new("RGBA", (8, 6), (0, 0, 0, 0)); px = img.load()
    for y in range(6):
        for x in range(8):
            px[x, y] = (colL if y < 2 else col) + (255,)
    return img


def make_ui():
    save(up(ui_panel()), "ui/panel.png")
    save(up(meander_band()), "ui/band.png")
    save(up(meander_band(32, 12, (52, 36, 26))), "ui/topbar.png")
    for st in ["normal", "hover", "pressed", "disabled"]:
        save(up(ui_button(st)), f"ui/button_{st}.png")
    save(up(ui_slot()), "ui/slot.png")
    save(up(ui_field()), "ui/field.png")
    save(up(ui_papyrus()), "ui/papyrus.png")
    save(up(ui_cursor()), "ui/cursor.png")
    save(up(ui_sun()), "ui/sun.png")
    save(up(ui_grabber()), "ui/grabber.png")
    save(up(ui_bar(BRZ, BRZ_L)), "ui/bar_fill.png")
    save(up(ui_bar((40, 28, 20), (30, 20, 14))), "ui/bar_bg.png")


if __name__ == "__main__":
    make_tiles(); make_buildings(); make_units(); make_resources(); make_ui()
    import sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import gen_icons
    gen_icons.make_icons(ROOT, save)   # full-colour icons (replace the old carved ones)
    print("art written to", os.path.abspath(ROOT))
