"""Makes the existing building generators (gen_art.py, civ_buildings.py, gen_walls.py, gen_ruins.py) draw
in the more 3D style, without rewriting them: it swaps in better versions of their shared drawing pieces.

  box()        walls lit per pixel (brighter toward the top, darker at the foot), textured by material
               (mud plaster wearing through to brick, stone blocks, blue glazed brick, wood grain),
               a stone footing, roof-beam ends, and a flat roof sunk behind a raised parapet
  door()       recessed doorway with a lit jamb, a timber lintel and a stone sill
  windows()    recessed openings with sills and lintels
  banner()     team-colour banner with folds, on a pole
  crenels()    cleaner battlements
  poly()       big shapes (tents, pyramids, domes) get a gentle top-to-bottom shading
  pad()        flat ground pad; finish() then casts the building's shadow onto it and adds grain

Turned views: begin(turned=True) swaps which side is lit; the picture is mirrored afterwards, so a
rotated building keeps its light coming from the left.

Use: light3d.install(); for each image: light3d.begin(turned); img = <generator>; light3d.finish(img)
"""
import random

from PIL import Image, ImageDraw

import gen_art as A

CLEAR_PAD = False    # gen_buildings_all.py: buildings without their ground pad (see finish())
ST = {"turned": False, "boxes": [], "roofs": [], "pad": None, "rng": random.Random(1)}
ORIG = {}

STONE = (150, 140, 126)
STONE_J = (112, 104, 94)
BRICK = (192, 134, 92)
MORTAR = (164, 120, 84)
GLAZE_J = (34, 62, 128)
GLAZE_HI = (120, 160, 226)


def mul(c, f):
    return tuple(max(0, min(255, int(round(v * f)))) for v in c[:3])


def material(c):
    c = tuple(c[:3])
    if c in ST.get("matmap", {}):
        return ST["matmap"][c]      # a style's own wall colours share the lit wall's material
    r, g, b = c
    if g < 70 and r > 120 and abs(r - b) < 60:
        return "team"
    if b > r + 30:
        return "glaze"
    if abs(r - g) < 22 and abs(g - b) < 26 and (r + g + b) / 3 < 205:
        return "stone"            # (very light and pale = whitewash: plaster)
    if r + g + b < 330 and r > b:
        return "wood"
    if r >= g >= b - 10:
        return "plaster"
    return "plain"


def _cb():
    try:
        import civ_buildings as CB
        return CB
    except Exception:
        return None


def swap_pairs():
    """Colour pairs (lit, shaded) that trade places in a turned view."""
    pairs = [(A.WALL_L, A.WALL_D), (A.STONE_L, A.STONE_D), (A.WOOD_L, A.WOOD_D), (A.ROOF, A.ROOF_D)]
    CB = _cb()
    if CB:
        pairs += [(CB.BLUE_L, CB.BLUE_D), (CB.GREY_L, CB.GREY_D), (CB.TENT, CB.TENT_D), (CB.HIDE, CB.HIDE_D),
                  (CB.PLASTER, CB.PLASTER_D), (CB.GOLD, CB.GOLD_D)]
    m = {}
    for a, b in pairs:
        m[tuple(a)] = tuple(b)
        m[tuple(b)] = tuple(a)
    return m


def wall_sets():
    """Colours that are walls (lit and textured as walls) and roofs (just grain), for the current style."""
    walls = {tuple(c) for c in (A.WALL_L, A.WALL, A.WALL_D, A.STONE_L, A.STONE, A.STONE_D)}
    CB = _cb()
    if CB:
        walls |= {tuple(c) for c in (CB.BLUE, CB.BLUE_D, CB.BLUE_L, CB.GREY, CB.GREY_L, CB.GREY_D, CB.PLASTER, CB.PLASTER_D)}
    roofs = {tuple(c) for c in (A.ROOF, A.ROOF_D)}
    return walls, roofs


# ------------------------------------------------------------------ setup
def install():
    for k in ("box", "door", "windows", "banner", "crenels", "poly", "pad", "texture_walls", "face_rect"):
        if k not in ORIG:
            ORIG[k] = getattr(A, k)
    A.box = box
    A.door = door
    A.windows = windows
    A.banner = banner
    A.crenels = crenels
    A.poly = poly
    A.pad = pad
    A.face_rect = face_rect
    A.texture_walls = lambda img: None
    CB = _cb()
    if CB and "battered" not in ORIG:
        ORIG["battered"] = CB.battered
        CB.battered = battered


def _rec(d):
    return getattr(d, "recording", False)


def face_rect(iso, d, face, a0, b0, a1, b1, s0, s1, z0, z1, col):
    if _rec(d):
        d.ops.append(("feat", "rect", face, a0, b0, a1, b1, {"s0": s0, "s1": s1, "z0": z0, "z1": z1, "col": tuple(col)}))
        return
    ORIG["face_rect"](iso, d, face, a0, b0, a1, b1, s0, s1, z0, z1, col)


def uninstall():
    for k, f in ORIG.items():
        if k == "battered":
            _cb().battered = f
        else:
            setattr(A, k, f)


def begin(turned=False, seed=1, worn=True):
    ST["worn_ok"] = worn       # walls: off (the same patch on every piece reads as stains)
    ST["turned"] = turned
    ST["boxes"] = []
    ST["roofs"] = []
    ST["pad"] = None
    ST["iso"] = None
    ST["rng"] = random.Random(seed)
    ST["swap"] = swap_pairs()
    ST["walls"], ST["roofs_c"] = wall_sets()
    ST["matmap"] = {}
    lit = material(A.WALL_L)
    for c in (A.WALL_L, A.WALL, A.WALL_D, A.ROOF, A.ROOF_D):
        ST["matmap"][tuple(c)] = lit
    CB = _cb()
    if CB:
        m = material(CB.PLASTER)
        ST["matmap"][tuple(CB.PLASTER)] = m
        ST["matmap"][tuple(CB.PLASTER_D)] = m


# ------------------------------------------------------------------ helpers
def _img(d):
    return d._image


def _mask(pts, size):
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    x0, y0 = max(0, int(min(xs)) - 1), max(0, int(min(ys)) - 1)
    x1, y1 = min(size[0], int(max(xs)) + 2), min(size[1], int(max(ys)) + 2)
    if x1 <= x0 or y1 <= y0:
        return None
    m = Image.new("L", (x1 - x0, y1 - y0), 0)
    ImageDraw.Draw(m).polygon([(round(x - x0), round(y - y0)) for x, y in pts], fill=255)
    return x0, y0, m.load(), x1 - x0, y1 - y0


def _line(d, a, b, col, w=1):
    ORIG_LINE(d, a, b, col, w)


def ORIG_LINE(d, a, b, col, w=1):
    d.line([tuple(map(round, a)), tuple(map(round, b))], fill=tuple(col[:3]) + (255,), width=w)


def _swap(col):
    if ST["turned"] and col is not None:
        c = tuple(col[:3])
        if c in ST["swap"]:
            return ST["swap"][c] + tuple(col[3:])
    return col


# ------------------------------------------------------------------ the pieces
def pad(iso, d, col=(190, 160, 116)):
    if _rec(d):
        d.ops.append(("pad", tuple(col)))
        return
    ST["pad"] = tuple(col)
    ST["iso"] = iso
    n = iso.n
    ORIG["poly"](d, [iso.p(0, 0), iso.p(n, 0), iso.p(n, n), iso.p(0, n)], tuple(col) + (255,))


def _flat(pts):
    """A shape lying flat (a roof or terrace): every edge runs along the ground grid (slope 1/2)."""
    for i in range(len(pts)):
        dx = pts[(i + 1) % len(pts)][0] - pts[i][0]
        dy = pts[(i + 1) % len(pts)][1] - pts[i][1]
        if abs(dx) < 1 and abs(dy) < 1:
            continue
        if abs(abs(dy) - abs(dx) / 2) > 1.5 + 0.08 * abs(dx):
            return False
    return True


def poly(d, pts, fill, outline=None):
    if _rec(d):
        d.ops.append(("poly", list(pts), fill, outline))
        return
    if not (len(pts) >= 3 and _flat(pts) and max(p[1] for p in pts) - min(p[1] for p in pts) >= 8):
        fill = _swap(fill)            # flat roofs keep their colour when turned; walls and slopes swap
    ORIG["poly"](d, pts, fill, outline)
    ys = [p[1] for p in pts]
    if fill is None or len(pts) < 3:
        return
    xs = [p[0] for p in pts]
    fc0 = tuple(fill[:3])
    steep = any(abs(pts[i][1] - pts[(i + 1) % len(pts)][1]) > abs(pts[i][0] - pts[(i + 1) % len(pts)][0]) for i in range(len(pts)))
    if fc0 in ST.get("walls", ()) and steep and len(pts) <= 4 and max(ys) - min(ys) >= 10 and max(xs) - min(xs) >= 8:
        shade_quad(_img(d), pts, fc0, worn=0.45, seed=int(sum(xs) + 3 * sum(ys)))
        if outline:
            ORIG["poly"](d, pts, None, outline)
        return
    if fc0 in ST.get("roofs_c", ()) or (fc0 in ST.get("walls", ()) and not steep):
        img = _img(d)
        mk = _mask(pts, img.size)
        if mk:
            x0, y0, m, w, h = mk
            px = img.load()
            for y in range(h):
                for x in range(w):
                    if m[x, y] and px[x0 + x, y0 + y][:3] == fc0:
                        px[x0 + x, y0 + y] = mul(fc0, 1.0 + (ST["rng"].random() - 0.5) * 0.05) + (255,)
        return
    if max(ys) - min(ys) < 12:
        return
    # gentle shading on big flat shapes: lighter at the top, darker toward the ground
    img = _img(d)
    mk = _mask(pts, img.size)
    if mk is None:
        return
    x0, y0, m, w, h = mk
    px = img.load()
    fc = tuple(fill[:3])
    top, bot = min(ys), max(ys)
    for y in range(h):
        for x in range(w):
            if m[x, y]:
                c = px[x0 + x, y0 + y]
                if c[:3] == fc:
                    t = (y0 + y - top) / max(1.0, bot - top)
                    px[x0 + x, y0 + y] = mul(c, 1.06 - 0.16 * t) + (c[3],)


def _face(img, iso, face, a0, b0, a1, b1, z0, z1, col, worn, footing, seed):
    """One wall face of a box, lit and textured per pixel. Returns its polygon."""
    P = iso.p
    if face == "L":
        pts = [P(a0, b1, z1), P(a1, b1, z1), P(a1, b1, z0), P(a0, b1, z0)]
    else:
        pts = [P(a1, b1, z1), P(a1, b0, z1), P(a1, b0, z0), P(a1, b1, z0)]
    shade_quad(img, pts, col, worn=worn, footing=footing, ground=(z0 == 0), seed=seed,
               edge=0.92 if (face == "R") != ST["turned"] else 1.0)
    return pts


def _bottom_edge(pts):
    """The two consecutive points of a face that make its bottom edge (the lowest on screen)."""
    best, bi = None, 0
    for i in range(len(pts)):
        a, b = pts[i], pts[(i + 1) % len(pts)]
        if abs(a[0] - b[0]) < 1:
            continue
        yv = (a[1] + b[1]) / 2
        if best is None or yv > best:
            best, bi = yv, i
    return pts[bi], pts[(bi + 1) % len(pts)]


def shade_quad(img, pts, col, worn=0.0, footing=False, ground=False, seed=0, edge=1.0):
    """Light and texture any wall face (box side, leaning wall, pyramid side) per pixel. Height above
    the face's bottom edge stands in for z: brighter toward the top, darker at the foot."""
    mk = _mask(pts, img.size)
    if mk is None:
        return
    x0, y0, m, w, h = mk
    px = img.load()
    mat = material(col)
    ba, bb = _bottom_edge(pts)
    if ba[0] > bb[0]:
        ba, bb = bb, ba
    span = max(1e-6, bb[0] - ba[0])
    ytop = min(p[1] for p in pts)
    H = max(1.0, max(ba[1], bb[1]) - ytop)
    rr = random.Random(seed)
    patches = []
    if mat == "plaster" and H >= 14 and ST.get("worn_ok", True):
        if sum(col[:3]) / 3 > 205:
            worn *= 0.35                  # whitewash: only the odd chip
        for _ in range(int(worn * 2.5 + 0.5)):
            xc = rr.uniform(min(p[0] for p in pts) + 4, max(p[0] for p in pts) - 4)
            zz = rr.uniform(10, max(11, H - 12))
            patches.append((xc - rr.uniform(4, 9), xc + rr.uniform(4, 9), zz, zz + rr.uniform(8, 16)))
    for yy in range(h):
        y = y0 + yy
        for xx in range(w):
            if not m[xx, yy]:
                continue
            x = x0 + xx
            t = min(1.0, max(0.0, (x + 0.5 - ba[0]) / span))
            z = ba[1] + (bb[1] - ba[1]) * t - (y + 0.5)
            rel = z / H
            f = edge * (0.9 + 0.16 * rel)
            if ground and z < 8:
                f *= 0.86
            c = col
            xe = x // 2
            zi = int(z)
            if mat == "plaster":
                if footing and z < 8:
                    c = STONE_J if (zi % 8 < 2 or (xe + (zi // 8) * 3) % 9 == 0) else STONE
                elif any(p0 <= x <= p1 and q0 <= z <= q1 for p0, p1, q0, q1 in patches):
                    c = MORTAR if (zi % 8 < 2 or (xe + (zi // 8) * 3) % 6 == 0) else BRICK
                    c = mul(c, mul(col, 1)[0] / 220)
                else:
                    c = mul(col, 1.0 + (ST["rng"].random() - 0.5) * 0.05)
            elif mat == "stone":
                if zi % 10 < 2 or (xe + (zi // 10) * 4) % 8 == 0:
                    c = mul(col, 0.8)
                else:
                    c = mul(col, 1.0 + (ST["rng"].random() - 0.5) * 0.06)
            elif mat == "glaze":
                if zi % 6 < 2 or (xe + (zi // 6) * 3) % 6 == 0:
                    c = mul(col, 0.66)
                elif ST["rng"].random() < 0.03:
                    c = GLAZE_HI
            elif mat == "wood":
                if xe % 3 == 0:
                    c = mul(col, 0.88)
            px[x, y] = mul(c, f) + (255,)


def _top(img, iso, a0, b0, a1, b1, z, col, d):
    P = iso.p
    pts = [P(a0, b0, z), P(a1, b0, z), P(a1, b1, z), P(a0, b1, z)]
    mk = _mask(pts, img.size)
    if mk is None:
        return pts
    x0, y0, m, w, h = mk
    px = img.load()
    for y in range(h):
        for x in range(w):
            if m[x, y]:
                px[x0 + x, y0 + y] = mul(col, 1.04 + (ST["rng"].random() - 0.5) * 0.05) + (255,)
    return pts


def _parapet(img, d, iso, a0, b0, a1, b1, z, col, rim=0.12, depth=6):
    """Sink the roof behind a raised rim; the far rim's inner walls show (a strong 3D cue)."""
    P = iso.p
    ia0, ib0, ia1, ib1 = a0 + rim, b0 + rim, a1 - rim, b1 - rim
    _top(img, iso, ia0, ib0, ia1, ib1, z - depth, mul(col, 0.8), d)
    lit, dark = (0.9, 0.7) if not ST["turned"] else (0.7, 0.9)
    ORIG["poly"](d, [P(ia0, ib0, z), P(ia1, ib0, z), P(ia1, ib0, z - depth), P(ia0, ib0, z - depth)], mul(col, lit) + (255,))
    ORIG["poly"](d, [P(ia0, ib0, z), P(ia0, ib1, z), P(ia0, ib1, z - depth), P(ia0, ib0, z - depth)], mul(col, dark) + (255,))
    rc = mul(col, 1.08) + (255,)
    for q in [(a0, b0, a1, ib0), (a0, ib1, a1, b1), (a0, ib0, ia0, ib1), (ia1, ib0, a1, ib1)]:
        ORIG["poly"](d, [P(q[0], q[1], z), P(q[2], q[1], z), P(q[2], q[3], z), P(q[0], q[3], z)], rc)
    ORIG_LINE(d, P(ia0, ib1, z), P(ia1, ib1, z), mul(col, 0.7))
    ORIG_LINE(d, P(ia1, ib1, z), P(ia1, ib0, z), mul(col, 0.7))
    ST["roofs"].append((ia0, ib0, ia1, ib1, z, depth))


def _beams(d, iso, face, a0, b0, a1, b1, z, count, lf=1.0):
    for i in range(count):
        s = (i + 0.5) / count
        a = _on_face(iso, face, a0, b0, a1, b1, s, z, 0.0)
        b = _on_face(iso, face, a0, b0, a1, b1, s, z, 0.1)
        ORIG_LINE(d, (a[0], a[1] + 2), (b[0], b[1] + 2), mul(A.WALL_D, 0.85), 2)
        ORIG_LINE(d, a, b, mul(A.WOOD_L, lf), 2)


def _on_face(iso, face, a0, b0, a1, b1, s, z, out=0.0):
    if face == "L":
        return iso.p(a0 + (a1 - a0) * s, b1 + out, z)
    return iso.p(a1 + out, b1 - (b1 - b0) * s, z)


def _rect_on(d, iso, face, a0, b0, a1, b1, s0, s1, z0, z1, col, out=0.0):
    F = lambda s, z: _on_face(iso, face, a0, b0, a1, b1, s, z, out)
    ORIG["poly"](d, [F(s0, z1), F(s1, z1), F(s1, z0), F(s0, z0)], tuple(col[:3]) + (255,))


def box(iso, d, a0, b0, a1, b1, z0, z1, top=None, left=None, right=None, outline=True):
    top = top if top is not None else A.ROOF
    left = left if left is not None else A.WALL_L
    right = right if right is not None else A.WALL_D
    if _rec(d):
        d.ops.append(("box", a0, b0, a1, b1, z0, z1, tuple(top), tuple(left), tuple(right), outline))
        P = iso.p
        return ([P(a0, b1, z1), P(a1, b1, z1), P(a1, b1, z0), P(a0, b1, z0)],
                [P(a1, b1, z1), P(a1, b0, z1), P(a1, b0, z0), P(a1, b1, z0)],
                [P(a0, b0, z1), P(a1, b0, z1), P(a1, b1, z1), P(a0, b1, z1)])
    if ST["turned"]:
        left, right = right, left
    img = _img(d)
    # standing on a sunken roof: reach down to its floor, not float at the rim's height
    for (ra0, rb0, ra1, rb1, rz, dep) in ST["roofs"]:
        if abs(z0 - rz) < 0.6 and a0 >= ra0 - 0.01 and b0 >= rb0 - 0.01 and a1 <= ra1 + 0.01 and b1 <= rb1 + 0.01:
            z0 = rz - dep
            break
    hgt = z1 - z0
    big = (a1 - a0) >= 0.3 and (b1 - b0) >= 0.3 and hgt >= 10
    mat = material(left)
    seed = int(a0 * 131 + b0 * 71 + z0 * 7 + z1 * 3)
    footing = z0 == 0 and hgt >= 14 and mat == "plaster"
    worn = 0.7 if big else 0.0
    lf = _face(img, iso, "L", a0, b0, a1, b1, z0, z1, left, worn, footing, seed + 1)
    rf = _face(img, iso, "R", a0, b0, a1, b1, z0, z1, right, worn, footing, seed + 2)
    tp = _top(img, iso, a0, b0, a1, b1, z1, top, d)
    if big and (a1 - a0) >= 0.8 and (b1 - b0) >= 0.8 and hgt >= 12 and material(top) in ("plaster", "stone"):
        _parapet(img, d, iso, a0, b0, a1, b1, z1, top)
    if outline:
        o = A.OUT + (255,)
        for a, b in [(tp[0], tp[1]), (tp[1], tp[2]), (tp[2], tp[3]), (tp[3], tp[0]),
                     (lf[3], lf[2]), (lf[2], rf[2]), (lf[0], lf[3]), (rf[1], rf[2]), (lf[1], lf[2])]:
            d.line([tuple(map(round, a)), tuple(map(round, b))], fill=o)
        # the near corner catches the light
        x, ya = lf[1]
        _, yb = lf[2]
        ORIG_LINE(d, (x - 2, ya + 2), (x - 2, yb - 2), mul(left, 1.12), 2)
    if big and mat == "plaster" and hgt >= 18 and z0 == 0:
        _beams(d, iso, "L", a0, b0, a1, b1, z1 - 6, max(2, int((a1 - a0) * 1.6)), 1.0)
        _beams(d, iso, "R", a0, b0, a1, b1, z1 - 6, max(2, int((b1 - b0) * 1.6)), 0.8)
    if big and z0 == 0:
        ST["boxes"].append((a0, b0, a1, b1, z1))
    return lf, rf, tp


def battered(iso, d, a0, b0, a1, b1, z0, z1, k, top, left, right, outline=True):
    """A box whose walls lean inwards (civ_buildings.battered), drawn lit like any wall; recorded as a
    box with an inset so it turns like one."""
    top, left, right = tuple(top[:3]), tuple(left[:3]), tuple(right[:3])
    P = iso.p
    lf = [P(a0 + k, b1 - k, z1), P(a1 - k, b1 - k, z1), P(a1, b1, z0), P(a0, b1, z0)]
    rf = [P(a1 - k, b1 - k, z1), P(a1 - k, b0 + k, z1), P(a1, b0, z0), P(a1, b1, z0)]
    tp = [P(a0 + k, b0 + k, z1), P(a1 - k, b0 + k, z1), P(a1 - k, b1 - k, z1), P(a0 + k, b1 - k, z1)]
    if _rec(d):
        d.ops.append(("box", a0, b0, a1, b1, z0, z1, top, left, right, outline, k))
        return lf, rf, tp
    img = _img(d)
    shade_quad(img, lf, left, worn=0.45, ground=(z0 == 0), seed=int(a0 * 31 + b1 * 17))
    shade_quad(img, rf, right, worn=0.45, ground=(z0 == 0), seed=int(a1 * 29 + b0 * 13), edge=0.92)
    _top(img, iso, a0 + k, b0 + k, a1 - k, b1 - k, z1, top, d)
    if outline:
        for pts in (lf, rf, tp):
            for i in range(len(pts)):
                ORIG_LINE(d, pts[i], pts[(i + 1) % len(pts)], A.OUT)
    if (a1 - a0) >= 0.3 and z0 == 0 and z1 >= 10:
        ST["boxes"].append((a0, b0, a1, b1, z1))
    return lf, rf, tp


def door(iso, d, face, a0, b0, a1, b1, s=0.42, w=0.16, hgt=14):
    if _rec(d):
        d.ops.append(("feat", "door", face, a0, b0, a1, b1, {"s": s, "w": w, "hgt": hgt}))
        return
    lf = 1.0 if (face == "L") != ST["turned"] else 0.75
    _rect_on(d, iso, face, a0, b0, a1, b1, s - 0.02, s + w + 0.02, 0, hgt + 2, A.WOOD_D)
    _rect_on(d, iso, face, a0, b0, a1, b1, s, s + w, 0, hgt, (40, 28, 20))
    _rect_on(d, iso, face, a0, b0, a1, b1, s, s + w * 0.2, 0, hgt - 2, mul(A.WALL, 0.62 * lf))
    _rect_on(d, iso, face, a0, b0, a1, b1, s - 0.05, s + w + 0.05, hgt + 2, hgt + 6, mul(A.WOOD_L, lf), out=0.04)
    _rect_on(d, iso, face, a0, b0, a1, b1, s - 0.04, s + w + 0.04, hgt, hgt + 2, mul(A.WOOD_D, 0.8))
    _rect_on(d, iso, face, a0, b0, a1, b1, s - 0.03, s + w + 0.03, 0, 2, mul(STONE, lf), out=0.03)


def windows(iso, d, face, a0, b0, a1, b1, ss, z0, z1):
    if _rec(d):
        d.ops.append(("feat", "windows", face, a0, b0, a1, b1, {"ss": list(ss), "z0": z0, "z1": z1}))
        return
    lf = 1.0 if (face == "L") != ST["turned"] else 0.75
    for s in ss:
        _rect_on(d, iso, face, a0, b0, a1, b1, s, s + 0.06, z0, z1, (40, 28, 20))
        _rect_on(d, iso, face, a0, b0, a1, b1, s, s + 0.02, z0, z1 - 1, mul(A.WALL, 0.6 * lf))
        _rect_on(d, iso, face, a0, b0, a1, b1, s - 0.015, s + 0.075, z0 - 2, z0, mul(A.WALL_L, 1.1 * lf), out=0.02)
        _rect_on(d, iso, face, a0, b0, a1, b1, s - 0.015, s + 0.075, z1, z1 + 2, mul(A.WOOD, lf), out=0.02)


def banner(iso, d, face, a0, b0, a1, b1, s, z0, z1):
    if _rec(d):
        d.ops.append(("feat", "banner", face, a0, b0, a1, b1, {"s": s, "z0": z0, "z1": z1}))
        return
    w = 0.14
    for i in range(4):
        col = A.MAG if i % 2 == 0 else A.MAG_D
        _rect_on(d, iso, face, a0, b0, a1, b1, s + w * i / 4, s + w * (i + 1) / 4, z0, z1, col, out=0.02)
    _rect_on(d, iso, face, a0, b0, a1, b1, s + w * 0.3, s + w * 0.7, z0 - 3, z0, A.MAG_DD, out=0.02)
    _rect_on(d, iso, face, a0, b0, a1, b1, s - 0.03, s + w + 0.03, z1, z1 + 2, A.WOOD_D, out=0.03)


def crenels(iso, d, a0, b0, a1, b1, z, step=0.25):
    k = a0 + step * 0.2
    while k < a1 - 0.08:
        box(iso, d, k, b1 - 0.12, min(k + step * 0.5, a1), b1, z, z + 5, outline=False)
        k += step
    k = b0 + step * 0.2
    while k < b1 - 0.08:
        box(iso, d, a1 - 0.12, k, a1, min(k + step * 0.5, b1), z, z + 5, outline=False)
        k += step


# ------------------------------------------------------------------ after drawing
def finish(img):
    """Cast the shadows of the tall boxes onto the ground pad, darken the ground at the walls' feet,
    and give the pad a little grain."""
    iso = ST.get("iso")
    padc = ST["pad"]
    if iso is None or padc is None:
        return img
    if CLEAR_PAD:
        # the game's natural ground draws packed dirt round buildings and casts their shadows itself:
        # leave the pad out, so the building stands straight on the ground
        px = img.load()
        for y in range(img.size[1]):
            for x in range(img.size[0]):
                c = px[x, y]
                if c[3] and c[:3] == padc:
                    px[x, y] = (0, 0, 0, 0)
        return img
    n = iso.n
    P = iso.p
    sh = Image.new("L", img.size, 0)
    sd = ImageDraw.Draw(sh)
    for (a0, b0, a1, b1, z) in ST["boxes"]:
        L = min(0.7, z / 60.0)
        if not ST["turned"]:
            pts = [P(a1, b1), P(a1, b0), P(min(n, a1 + L), b0 + L * 0.3), P(min(n, a1 + L), min(n, b1 + 0.15))]
        else:
            pts = [P(a0, b1), P(a1, b1), P(a1 + L * 0.3, min(n, b1 + L)), P(max(0, a0 - 0.15), min(n, b1 + L))]
        sd.polygon([(round(x), round(y)) for x, y in pts], fill=255)
        # contact: a dark band right at the foot of the front walls
        sd.line([tuple(map(round, P(a0, b1 + 0.06))), tuple(map(round, P(a1 + 0.06, b1 + 0.06)))], fill=180, width=2)
        sd.line([tuple(map(round, P(a1 + 0.06, b1 + 0.06))), tuple(map(round, P(a1 + 0.06, b0)))], fill=180, width=2)
    px = img.load()
    sp = sh.load()
    rng = random.Random(3)
    for y in range(img.size[1]):
        for x in range(img.size[0]):
            c = px[x, y]
            if c[3] and c[:3] == padc:
                f = 1.0
                if sp[x, y] == 255:
                    f = 0.66
                elif sp[x, y]:
                    f = 0.8
                f *= 1.0 + rng.choice((0, 0, 0, -0.04, 0.04))
                px[x, y] = mul(c, f) + (255,)
    return img
