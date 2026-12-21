"""Any-angle views of a building, for smooth view turning: the recording views3d.py makes of a generator
(boxes, wall features, 3D shapes, props) drawn as real 3D faces seen from angle a (in 128ths of a
turn, the footprint turned about its centre like the game's view), lit from the camera's upper left
whatever way the walls face.

  * a box is 4 walls + its top (sunk behind a parapet on big flat roofs); every wall faces some way
    and is shown, lit and textured (plaster wearing to brick, stone blocks, glazed brick, wood) in
    its own wall coordinates, so the texture turns with the wall
  * doors, windows, banners and bands are flat rectangles on their wall (front walls' copies on the
    back walls, from views3d.build_items)
  * 3D shapes (tents, domes, pyramids) are drawn from the faces that face the camera, shaded by which
    way they face now
  * props drawn flat (pots, braziers) move with the 3D point they stand on

Angles 0, 32, 64, 96 match views3d's sides 0-3 closely (same geometry, a little different texture).
"""
import math
import random

import numpy as np
from PIL import Image, ImageDraw

import gen_art as A
import light3d as L
import views3d as V

VIEW = V.VIEW
ANGLES = 128         # pictures per full turn (the game picks the nearest)


class View:
    """The footprint turned by angle (radians) about its centre, then the game's iso projection."""

    def __init__(self, n, h, size, ang):
        self.n, self.h = n, h
        self.W = size[0]
        self.c = n / 2.0
        self.cs, self.sn = math.cos(ang), math.sin(ang)

    def rot(self, u, v):
        du, dv = u - self.c, v - self.c
        return self.c + du * self.cs - dv * self.sn, self.c + du * self.sn + dv * self.cs

    def rdir(self, du, dv):
        return du * self.cs - dv * self.sn, du * self.sn + dv * self.cs

    def p(self, u, v, z=0.0):
        ru, rv = self.rot(u, v)
        return (self.W / 2 + (ru - rv) * A.TW / 2, self.h + (ru + rv) * A.TH / 2 - z)

    def depth(self, u, v):
        ru, rv = self.rot(u, v)
        return ru + rv

    def facing(self, nrm):
        """Does a surface with this (unturned) normal face the camera?"""
        if nrm is None:
            return True
        du, dv = self.rdir(nrm[0], nrm[1])
        return du * VIEW[0] + dv * VIEW[1] + nrm[2] * VIEW[2] > 1e-6

    def light(self, nrm):
        """0 = facing the camera's right (the shaded side) .. 1 = facing its left (the lit side)."""
        du, dv = self.rdir(nrm[0], nrm[1])
        m = math.hypot(du, dv)
        if m < 1e-9:
            return 1.0
        du, dv = du / m, dv / m
        return max(0.0, min(1.0, (dv - du + 1.0) / 2.0))


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def lum(c):
    return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]


# ------------------------------------------------------------------ pixels
def _poly_mask(pts, size):
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    x0, y0 = max(0, int(math.floor(min(xs))) - 1), max(0, int(math.floor(min(ys))) - 1)
    x1, y1 = min(size[0], int(math.ceil(max(xs))) + 2), min(size[1], int(math.ceil(max(ys))) + 2)
    if x1 <= x0 or y1 <= y0:
        return None
    m = Image.new("L", (x1 - x0, y1 - y0), 0)
    ImageDraw.Draw(m).polygon([(round(x - x0), round(y - y0)) for x, y in pts], fill=255)
    return x0, y0, np.array(m) > 0


def _put(img, x0, y0, mask, rgb):
    """rgb: (h, w, 3) array; write where mask, fully opaque."""
    arr = np.array(img)
    h, w = mask.shape
    sub = arr[y0:y0 + h, x0:x0 + w]
    sub[mask, :3] = np.clip(rgb[mask], 0, 255).astype(np.uint8)
    sub[mask, 3] = 255
    arr[y0:y0 + h, x0:x0 + w] = sub
    img.paste(Image.fromarray(arr), (0, 0))


def wall_face(img, vw, pts3, col_lit, col_dark, nrm, z0, seed, worn=0.0, footing=False, ground=False,
              plain=False):
    """A flat wall (any planar polygon whose normal is horizontal-ish), lit and textured in its own
    coordinates: s runs along it (tiles), z up it (px above the wall's foot z0)."""
    scr = [vw.p(*p) for p in pts3]
    mk = _poly_mask(scr, img.size)
    if mk is None:
        return scr
    x0, y0, mask = mk
    w = vw.light(nrm)
    col = lerp(col_dark, col_lit, w)
    edge = 0.92 + 0.08 * w
    # wall coordinates: s along the wall's horizontal direction, z up
    sdir = (-nrm[1], nrm[0])
    m = math.hypot(*sdir) or 1.0
    sdir = (sdir[0] / m, sdir[1] / m)
    o = pts3[0]
    # screen = O + s * dS + z * dZ (iso is linear): solve per pixel
    pO = vw.p(o[0], o[1], 0)
    pS = vw.p(o[0] + sdir[0], o[1] + sdir[1], 0)
    dS = (pS[0] - pO[0], pS[1] - pO[1])
    dZ = (0.0, -1.0)
    det = dS[0] * dZ[1] - dS[1] * dZ[0]
    hgt, wid = mask.shape
    ys, xs = np.mgrid[0:hgt, 0:wid]
    X = xs + x0 + 0.5 - pO[0]
    Y = ys + y0 + 0.5 - pO[1]
    if abs(det) < 1e-6:
        # seen edge-on: plain colour
        s = np.zeros_like(X, dtype=float)
        z = -Y
    else:
        s = (X * dZ[1] - Y * dZ[0]) / det
        z = (dS[0] * Y - dS[1] * X) / det
    zr = z - z0
    ztop = max(p[2] for p in pts3) - z0
    H = max(1.0, ztop)
    rel = np.clip(zr / H, 0, 1)
    f = edge * (0.9 + 0.16 * rel)
    if ground:
        f = np.where(zr < 8, f * 0.86, f)
    mat = "plain" if plain else L.material(col_lit)
    base = np.array(col, dtype=float)
    rng = np.random.default_rng(abs(int(seed)))
    noise = 1.0 + (rng.random(mask.shape) - 0.5) * 0.05
    rgb = np.empty(mask.shape + (3,), dtype=float)
    rgb[:] = base
    zi = np.floor(zr).astype(int)
    xe = np.floor(s * 16).astype(int)          # ~2 screen pixels per column, like the front view
    if mat == "plaster":
        rgb *= noise[..., None]
        brick = (zi % 8 < 2) | ((xe + (zi // 8) * 3) % 6 == 0)
        if footing:
            ft = zr < 8
            stone_j = (zi % 8 < 2) | ((xe + (zi // 8) * 3) % 9 == 0)
            rgb[ft & stone_j] = L.STONE_J
            rgb[ft & ~stone_j] = L.STONE
        if worn > 0 and H >= 14 and L.ST.get("worn_ok", True):
            if sum(col_lit[:3]) / 3 > 205:
                worn *= 0.35
            rr = random.Random(seed)
            smin, smax = float(s[mask].min()), float(s[mask].max())
            for _ in range(int(worn * 2.5 + 0.5)):
                if smax - smin < 0.3:
                    break
                sc = rr.uniform(smin + 0.12, smax - 0.12)
                zz = rr.uniform(10, max(11, H - 12))
                pa = (s > sc - rr.uniform(0.12, 0.28)) & (s < sc + rr.uniform(0.12, 0.28)) & (zr > zz) & (zr < zz + rr.uniform(8, 16))
                k = col[0] / 220
                rgb[pa & brick] = np.array(L.MORTAR) * k
                rgb[pa & ~brick] = np.array(L.BRICK) * k
    elif mat == "stone":
        j = (zi % 10 < 2) | ((xe + (zi // 10) * 4) % 8 == 0)
        rgb = np.where(j[..., None], base * 0.8, base * (1.0 + (rng.random(mask.shape)[..., None] - 0.5) * 0.06))
    elif mat == "glaze":
        j = (zi % 6 < 2) | ((xe + (zi // 6) * 3) % 6 == 0)
        rgb = np.where(j[..., None], base * 0.66, rgb)
        hi = (rng.random(mask.shape) < 0.03) & ~j
        rgb[hi] = L.GLAZE_HI
    elif mat == "wood":
        rgb = np.where((xe % 3 == 0)[..., None], base * 0.88, rgb)
    rgb *= f[..., None]
    _put(img, x0, y0, mask, rgb)
    return scr


def flat_face(img, vw, pts3, col, seed, grain=0.05, shade=1.04):
    scr = [vw.p(*p) for p in pts3]
    mk = _poly_mask(scr, img.size)
    if mk is None:
        return scr
    x0, y0, mask = mk
    rng = np.random.default_rng(abs(int(seed)))
    rgb = np.empty(mask.shape + (3,), dtype=float)
    rgb[:] = np.array(col[:3], dtype=float) * shade
    rgb *= (1.0 + (rng.random(mask.shape) - 0.5) * grain)[..., None]
    _put(img, x0, y0, mask, rgb)
    return scr


def _outline(d, pts, col=None):
    col = (A.OUT if col is None else col) + (255,)
    for i in range(len(pts)):
        a, b = pts[i], pts[(i + 1) % len(pts)]
        d.line([tuple(map(round, a)), tuple(map(round, b))], fill=col)


def _poly_fill(d, pts, col):
    d.polygon([(round(x), round(y)) for x, y in pts], fill=tuple(col[:3]) + (255,))


# ------------------------------------------------------------------ boxes
# a box's walls: (normal, the wall's corners as (u, v) at the foot, as fractions of the rect)
def _box_walls(a0, b0, a1, b1, k=0.0):
    """[(normal, foot corners, top corners)] for the 4 walls; k = inward lean (battered walls)."""
    t0, t1, s0, s1 = a0 + k, b0 + k, a1 - k, b1 - k
    return [
        ((0, 1, 0), ((a0, b1), (a1, b1)), ((t0, s1), (s0, s1))),      # front-left wall ("L")
        ((1, 0, 0), ((a1, b1), (a1, b0)), ((s0, s1), (s0, t1))),      # front-right wall ("R")
        ((0, -1, 0), ((a1, b0), (a0, b0)), ((s0, t1), (t0, t1))),     # back of "L"
        ((-1, 0, 0), ((a0, b0), (a0, b1)), ((t0, t1), (t0, s1))),     # back of "R"
    ]


FACE_NRM = {"L": (0, 1), "R": (1, 0), "-L": (0, -1), "-R": (-1, 0)}


def draw_box(img, d, vw, op, z0_override=None):
    a0, b0, a1, b1, z0, z1 = op[1:7]
    top, left, right, outline = op[7], op[8], op[9], op[10]
    k = op[11] if len(op) > 11 else 0.0
    if z0_override is not None:
        z0 = z0_override
    hgt = z1 - z0
    big = (a1 - a0) >= 0.3 and (b1 - b0) >= 0.3 and hgt >= 10
    mat = L.material(left)
    seed = int(a0 * 131 + b0 * 71 + z0 * 7 + z1 * 3)
    footing = z0 == 0 and hgt >= 14 and mat == "plaster" and k == 0
    worn = (0.7 if big else 0.0) if k == 0 else 0.45
    walls = _box_walls(a0, b0, a1, b1, k)
    vis = [w for w in walls if vw.facing(w[0])]
    # far walls first (a box's visible walls don't overlap, but be safe)
    vis.sort(key=lambda w: vw.depth((w[1][0][0] + w[1][1][0]) / 2, (w[1][0][1] + w[1][1][1]) / 2))
    faces = []
    for i, (nrm, foot, tp) in enumerate(vis):
        pts = [(tp[0][0], tp[0][1], z1), (tp[1][0], tp[1][1], z1), (foot[1][0], foot[1][1], z0), (foot[0][0], foot[0][1], z0)]
        scr = wall_face(img, vw, pts, left, right, nrm, z0, seed + 1 + walls.index((nrm, foot, tp)),
                        worn=worn, footing=footing, ground=(z0 == 0))
        faces.append((nrm, pts, scr))
    tq = [(a0 + k, b0 + k, z1), (a1 - k, b0 + k, z1), (a1 - k, b1 - k, z1), (a0 + k, b1 - k, z1)]
    tscr = flat_face(img, vw, tq, top, seed + 9)
    para = big and k == 0 and (a1 - a0) >= 0.8 and (b1 - b0) >= 0.8 and hgt >= 12 and L.material(top) in ("plaster", "stone")
    if para:
        _parapet(img, d, vw, a0, b0, a1, b1, z1, top)
    if outline:
        for nrm, pts, scr in faces:
            _outline(d, scr)
        _outline(d, tscr)
        # the edge nearest the camera catches the light
        if len(faces) >= 2:
            near = max(faces, key=lambda f: vw.depth(*f[1][2][:2]))
            pass
    if big and mat == "plaster" and hgt >= 18 and z0 == 0 and k == 0:
        for nrm, pts, scr in faces:
            (fa, fb) = (pts[3][:2], pts[2][:2])
            ln = math.hypot(fb[0] - fa[0], fb[1] - fa[1])
            cnt = max(2, int(ln * 1.6))
            lf = 0.8 + 0.2 * vw.light(nrm)
            for i in range(cnt):
                s = (i + 0.5) / cnt
                u = fa[0] + (fb[0] - fa[0]) * s
                v = fa[1] + (fb[1] - fa[1]) * s
                pa = vw.p(u, v, z1 - 6)
                pb = vw.p(u + nrm[0] * 0.1, v + nrm[1] * 0.1, z1 - 6)
                d.line([(round(pa[0]), round(pa[1] + 2)), (round(pb[0]), round(pb[1] + 2))], fill=L.mul(A.WALL_D, 0.85) + (255,), width=2)
                d.line([tuple(map(round, pa)), tuple(map(round, pb))], fill=L.mul(A.WOOD_L, lf) + (255,), width=2)
    return para


def _parapet(img, d, vw, a0, b0, a1, b1, z, col, rim=0.12, depth=6):
    ia0, ib0, ia1, ib1 = a0 + rim, b0 + rim, a1 - rim, b1 - rim
    flat_face(img, vw, [(ia0, ib0, z - depth), (ia1, ib0, z - depth), (ia1, ib1, z - depth), (ia0, ib1, z - depth)],
              L.mul(col, 0.8), 77)
    # the rim's inner walls (they face inwards: the far ones show)
    inner = [((0, -1, 0), (ia0, ib1), (ia1, ib1)), ((-1, 0, 0), (ia1, ib1), (ia1, ib0)),
             ((0, 1, 0), (ia1, ib0), (ia0, ib0)), ((1, 0, 0), (ia0, ib0), (ia0, ib1))]
    for nrm, p, q in inner:
        if not vw.facing(nrm):
            continue
        f = 0.7 + 0.2 * vw.light(nrm)
        pts = [vw.p(p[0], p[1], z), vw.p(q[0], q[1], z), vw.p(q[0], q[1], z - depth), vw.p(p[0], p[1], z - depth)]
        _poly_fill(d, pts, L.mul(col, f))
    rc = L.mul(col, 1.08)
    for qd in [(a0, b0, a1, ib0), (a0, ib1, a1, b1), (a0, ib0, ia0, ib1), (ia1, ib0, a1, ib1)]:
        _poly_fill(d, [vw.p(qd[0], qd[1], z), vw.p(qd[2], qd[1], z), vw.p(qd[2], qd[3], z), vw.p(qd[0], qd[3], z)], rc)


# ------------------------------------------------------------------ wall features
def _face_pt(face, a0, b0, a1, b1, s, out):
    """(u, v) of fraction s along a box wall, `out` tiles in front of it. Back walls ("-L", "-R") keep
    the same u / v as the front wall they copy (a mirror through the box's middle)."""
    if face == "L":
        return a0 + (a1 - a0) * s, b1 + out
    if face == "R":
        return a1 + out, b1 - (b1 - b0) * s
    if face == "-L":
        return a0 + (a1 - a0) * s, b0 - out
    return a0 - out, b1 - (b1 - b0) * s


def feature_rects(op):
    """A wall feature as flat rectangles: [(s0, s1, z0, z1, colour, out, lit?)] (lit? = shade with the wall)."""
    kind, face = op[1], op[2]
    prm = op[7]
    R = []
    if kind == "door":
        s, w, hgt = prm["s"], prm["w"], prm["hgt"]
        R += [(s - 0.02, s + w + 0.02, 0, hgt + 2, A.WOOD_D, 0.0, False),
              (s, s + w, 0, hgt, (40, 28, 20), 0.0, False),
              (s, s + w * 0.2, 0, hgt - 2, L.mul(A.WALL, 0.62), 0.0, True),
              (s - 0.05, s + w + 0.05, hgt + 2, hgt + 6, A.WOOD_L, 0.04, True),
              (s - 0.04, s + w + 0.04, hgt, hgt + 2, L.mul(A.WOOD_D, 0.8), 0.0, False),
              (s - 0.03, s + w + 0.03, 0, 2, L.STONE, 0.03, True)]
    elif kind == "windows":
        for s in prm["ss"]:
            z0, z1 = prm["z0"], prm["z1"]
            R += [(s, s + 0.06, z0, z1, (40, 28, 20), 0.0, False),
                  (s, s + 0.02, z0, z1 - 1, L.mul(A.WALL, 0.6), 0.0, True),
                  (s - 0.015, s + 0.075, z0 - 2, z0, L.mul(A.WALL_L, 1.1), 0.02, True),
                  (s - 0.015, s + 0.075, z1, z1 + 2, A.WOOD, 0.02, True)]
    elif kind == "banner":
        s, w = prm["s"], 0.14
        z0, z1 = prm["z0"], prm["z1"]
        for i in range(4):
            R.append((s + w * i / 4, s + w * (i + 1) / 4, z0, z1, A.MAG if i % 2 == 0 else A.MAG_D, 0.02, False))
        R.append((s + w * 0.3, s + w * 0.7, z0 - 3, z0, A.MAG_DD, 0.02, False))
        R.append((s - 0.03, s + w + 0.03, z1, z1 + 2, A.WOOD_D, 0.03, False))
    elif kind == "rect":
        R.append((prm["s0"], prm["s1"], prm["z0"], prm["z1"], tuple(prm["col"]), 0.0, False))
    return R


def draw_feature(d, vw, op):
    face = op[2]
    nrm = FACE_NRM.get(face)
    if nrm is None or not vw.facing((nrm[0], nrm[1], 0)):
        return
    a0, b0, a1, b1 = op[3:7]
    lf = 0.75 + 0.25 * vw.light((nrm[0], nrm[1], 0))
    for s0, s1, z0, z1, col, out, lit in feature_rects(op):
        p = _face_pt(face, a0, b0, a1, b1, s0, out)
        q = _face_pt(face, a0, b0, a1, b1, s1, out)
        c = L.mul(col, lf) if lit else tuple(col[:3])
        _poly_fill(d, [vw.p(p[0], p[1], z1), vw.p(q[0], q[1], z1), vw.p(q[0], q[1], z0), vw.p(p[0], p[1], z0)], c)


# ------------------------------------------------------------------ the picture
def prop_key(it, boxes, vw):
    """Where a named prop (gen_art.prop) comes in the back-to-front order: in front of a box when it
    stands before one of its walls that shows, behind it when that wall faces away; after a box it stands
    on, before one it is under."""
    p = it.prop
    u, v, z = p.u, p.v, p.z
    if it.kind == "line3":
        u, v = (sum(q[i] for q in it.pts3) / 2 for i in (0, 1))
        z = min(q[2] for q in it.pts3)
    key = vw.depth(u, v) + p.lift
    if p.lift:
        return key
    lo, hi = -1e9, 1e9
    e = 1e-6
    for b in boxes:
        a0, b0, a1, b1, z0, z1 = b.data[1:7]
        inside = a0 + e < u < a1 - e and b0 + e < v < b1 - e
        if z >= z1 - 7:
            if inside and z >= z1 - 1 or inside and z1 - z0 >= 12:       # (on it, or on its sunken roof)
                lo = max(lo, b.key)
                if max(a1 - a0, b1 - b0) < 1.0:
                    return b.key + 5e-4      # (on a counter, a chimney, a turret: right after it)
        elif z + p.h <= z0 + 1:
            if inside:
                hi = min(hi, b.key)
        elif not inside:
            out = [n for n, o in (((1, 0, 0), u >= a1 - e), ((-1, 0, 0), u <= a0 + e),
                                  ((0, 1, 0), v >= b1 - e), ((0, -1, 0), v <= b0 + e)) if o]
            see = [vw.facing(n) for n in out]
            if all(see):
                lo = max(lo, b.key)
            elif not any(see):
                hi = min(hi, b.key)
    # (a small step: under the awning or roof over the same box, which comes 1e-3 after it)
    if key <= lo:
        return lo + 5e-4
    if key >= hi and hi - 5e-4 > lo:
        return hi - 5e-4
    return key


def _pairs():
    """(lit, shaded) colour pairs: a 3D shape's faces take the mix that fits the way they face now."""
    out = {}
    for a, b in L.swap_pairs().items():
        lit, dark = (a, b) if lum(a) >= lum(b) else (b, a)
        out[a] = (lit, dark)
    return out


def render(rec, size, n, h, a, steps=ANGLES):
    """Draw recording `rec` seen from angle a (0 .. steps-1, of a full turn). Returns a new image of the same size."""
    img = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    vw = View(n, h, size, a * 2.0 * math.pi / steps)
    iso0 = A.Iso(n, h)
    items, boxes = V.build_items(rec, n)
    L.begin(False, 1)
    pairs = _pairs()
    walls_c, roofs_c = L.wall_sets()

    # boxes standing on a big flat roof reach down to its sunken floor
    sunk = []
    for it in items:
        if it.kind != "box":
            continue
        a0, b0, a1, b1, z0, z1 = it.data[1:7]
        top, left = it.data[7], it.data[8]
        k = it.data[11] if len(it.data) > 11 else 0.0
        if k == 0 and (a1 - a0) >= 0.8 and (b1 - b0) >= 0.8 and z1 - z0 >= 12 and L.material(top) in ("plaster", "stone"):
            sunk.append((a0 + 0.12, b0 + 0.12, a1 - 0.12, b1 - 0.12, z1, 6))
    z0_of = {}
    for it in items:
        if it.kind != "box":
            continue
        a0, b0, a1, b1, z0, z1 = it.data[1:7]
        for (ra0, rb0, ra1, rb1, rz, dep) in sunk:
            if abs(z0 - rz) < 0.6 and a0 >= ra0 - 0.01 and b0 >= rb0 - 0.01 and a1 <= ra1 + 0.01 and b1 <= rb1 + 0.01:
                z0_of[id(it)] = rz - dep
                break

    # sort back to front (as views3d: boxes by their centre, things standing on a box after it)
    for it in items:
        if it.kind == "pad":
            it.key = -1e9
        elif it.kind == "box":
            a0, b0, a1, b1 = it.data[1:5]
            it.key = vw.depth((a0 + a1) / 2, (b0 + b1) / 2)
        elif it.kind in ("poly3", "line3"):
            us = [p[0] for p in it.pts3]
            vs = [p[1] for p in it.pts3]
            it.key = vw.depth(sum(us) / len(us), sum(vs) / len(vs))
        elif it.kind == "raw":
            it.key = vw.depth(it.anchor[0], it.anchor[1]) if it.anchor else vw.depth(n / 2, n / 2)
        elif it.kind == "feat":
            r = it.data[3:7]
            it.key = vw.depth((r[0] + r[2]) / 2, (r[1] + r[3]) / 2) + 0.01
    box_items = [it for it in items if it.kind == "box"]
    # roofs and tents (all their faces together), and the slabs a roof lies on: when wider than the walls
    # just under them they go over those walls from every side (else the wall's flat top covers the roof)
    lids = {id(it): it.foot for it in items if it.kind == "poly3" and it.box is None and it.foot is not None}
    for it in box_items:
        r = it.data[1:7]
        if any(abs(f[4] - r[5]) < 0.6 and all(abs(f[i] - r[i]) < 0.02 for i in range(4)) for f in lids.values()):
            lids[id(it)] = r[:5]
    for _ in range(3):
        for it in box_items + [i for i in items if i.kind in ("poly3", "line3") and i.box is None]:
            if it.kind == "box":
                a0, b0, a1, b1, z0, z1 = it.data[1:7]
                lo = z0
            else:
                us = [p[0] for p in it.pts3]
                vs = [p[1] for p in it.pts3]
                a0, a1, b0, b1 = min(us), max(us), min(vs), max(vs)
                lo = min(p[2] for p in it.pts3)
            for pb in box_items:
                if pb is it:
                    continue
                pa0, pb0, pa1, pb1, pz0, pz1 = pb.data[1:7]
                if it.kind == "line3" and pz1 - pz0 < 12 and (abs(b0 - pb1) < 0.01 and a1 - a0 < 0.3 or abs(a0 - pa1) < 0.01 and b1 - b0 < 0.3) \
                        and all(abs(p[2] - lo) < 0.01 for p in it.pts3):
                    continue           # (a rung of a ladder leaning on the front of a low platform, not standing on it)
                if lo >= pz1 - 7 and lo > pz0 and a0 >= pa0 - 0.05 and a1 <= pa1 + 0.05 and b0 >= pb0 - 0.05 and b1 <= pb1 + 0.05 \
                        and (pa1 - pa0) * (pb1 - pb0) >= (a1 - a0) * (b1 - b0):
                    if it.kind == "box" and z1 - z0 <= 2 and b1 - b0 < 0.2 and a1 - a0 < 0.9:
                        # a step of a stair up a stepped building: on the far side it is behind the upper floors
                        it.key = max(it.key, pb.key + (1e-6 if pz1 - pz0 <= 2 else 1e-3 + 1e-4 * min(0.0, vw.depth((a0 + a1) / 2, (b0 + b1) / 2)
                                                                                                    - vw.depth((pa0 + pa1) / 2, (pb0 + pb1) / 2))))
                    else:
                        it.key = max(it.key, pb.key + 1e-3)
                elif id(it) in lids:
                    f = lids[id(it)]
                    if abs(f[4] - pz1) <= 3 and f[4] > pz0 and pz1 - pz0 >= 12 and f[0] <= pa0 + 0.05 and f[1] <= pb0 + 0.05 \
                            and f[2] >= pa1 - 0.05 and f[3] >= pb1 - 0.05:
                        it.key = max(it.key, pb.key + 1e-3)
    for it in items:
        # a lone sloping sheet overhead (a shed roof): over the things standing under it
        if it.kind == "poly3" and it.sheet and it.foot is not None and it.box is None and not V.steep(it.nrm) \
                and max(p[2] for p in it.pts3) > it.foot[4] + 1:
            f = it.foot
            under = False
            for un in items:
                if un.kind == "raw" and un.box is None and un.anchor is not None and un.anchor[2] < f[4] \
                        and f[0] < un.anchor[0] < f[2] and f[1] < un.anchor[1] < f[3]:
                    it.key = max(it.key, un.key + 1e-3)
                    under = True
            for ln in items:                   # (its seams and edges stay on top of it)
                if under and ln.kind == "line3" and ln.box is None and all(p[2] > f[4] - 0.01 and f[0] - 0.01 < p[0] < f[2] + 0.01
                                                                 and f[1] - 0.01 < p[1] < f[3] + 0.01 for p in ln.pts3):
                    ln.key = max(ln.key, it.key)
    for it in items:
        if it.box is not None and it.kind != "box":
            it.key = it.box.key
    for it in items:
        # shapes lying on the ground itself (a ruin's dusty patch): under everything, as first drawn
        if it.kind == "poly3" and it.box is None and all(abs(p[2]) < 0.01 for p in it.pts3):
            it.key = -1e8 + it.order * 1e-3
    for it in items:
        if it.prop is not None:
            it.key = prop_key(it, box_items, vw)
    rank = {"pad": 0, "box": 1, "feat": 2, "poly3": 2, "line3": 2, "raw": 2}
    items.sort(key=lambda it: (it.key, 0 if it.box is None or it.kind == "box" else 1,
                               rank[it.kind] if it.box is not None else 0, it.order))

    for it in items:
        if it.kind == "pad":
            continue                   # the game's ground draws round buildings
        if it.kind == "box":
            draw_box(img, d, vw, it.data, z0_of.get(id(it)))
        elif it.kind == "feat":
            draw_feature(d, vw, it.data)
        elif it.kind == "poly3":
            if not it.sheet and not vw.facing(it.nrm):
                continue
            fill, outline = it.data
            if fill is not None and len(fill) > 3 and fill[3] == 0:
                # a bite cut out of a wall (ruins): cut it from what's drawn so far
                d.polygon([(round(x), round(y)) for x, y in (vw.p(*p) for p in it.pts3)], fill=(0, 0, 0, 0))
                continue
            if fill is None:
                if outline:
                    _outline(d, [vw.p(*p) for p in it.pts3], tuple(outline[:3]))
                continue
            fc = tuple(fill[:3])
            st = V.steep(it.nrm)
            if st and fc in pairs:
                lit, dark = pairs[fc]
                fc = lerp(dark, lit, vw.light(it.nrm))
            if st and tuple(fill[:3]) in walls_c and len(it.pts3) <= 4:
                lit, dark = pairs.get(tuple(fill[:3]), (tuple(fill[:3]), tuple(fill[:3])))
                z0 = min(p[2] for p in it.pts3)
                scr = wall_face(img, vw, it.pts3, lit, dark, it.nrm, z0, int(it.order * 7 + 3), worn=0.45)
            else:
                scr = [vw.p(*p) for p in it.pts3]
                if tuple(fill[:3]) in roofs_c or not st:
                    flat_face(img, vw, it.pts3, fc, int(it.order * 5 + 1), grain=0.05, shade=1.0)
                else:
                    _poly_fill(d, scr, fc)
                    _gentle(img, scr, fc)
            if outline:
                _outline(d, scr, tuple(outline[:3]))
        elif it.kind == "line3":
            if it.nrm is not None and not vw.facing(it.nrm):
                continue
            fill, width = it.data
            a, b = (vw.p(*p) for p in it.pts3)
            d.line([tuple(map(round, a)), tuple(map(round, b))], fill=fill, width=width)
        elif it.kind == "raw":
            name, xy, kw = it.data
            mirror = isinstance(it.nrm, tuple) and it.nrm and it.nrm[0] == "mirror"
            src = it.nrm[1] if mirror else it.anchor
            if it.anchor is None:
                dx = dy = 0.0
            else:
                p0 = iso0.p(src[0], src[1], src[2])
                p1 = vw.p(*it.anchor)
                dx, dy = p1[0] - p0[0], p1[1] - p0[1]
            if it.box is not None and it.anchor is not None:
                w = V._on_box(it.box.data[1:7], src)
                if w in ("L", "R"):
                    nrm = FACE_NRM[w] if not mirror else (-FACE_NRM[w][0], -FACE_NRM[w][1])
                    if not vw.facing((nrm[0], nrm[1], 0)):
                        continue
            _raw(d, name, xy, kw, dx, dy)
    return img


def _gentle(img, pts, fc):
    """Big shapes (tents, pyramids): lighter at the top, darker toward the ground."""
    ys = [p[1] for p in pts]
    if max(ys) - min(ys) < 12:
        return
    mk = _poly_mask(pts, img.size)
    if mk is None:
        return
    x0, y0, mask = mk
    arr = np.array(img)
    h, w = mask.shape
    sub = arr[y0:y0 + h, x0:x0 + w].astype(float)
    top, bot = min(ys), max(ys)
    yy = (np.arange(h)[:, None] + y0 - top) / max(1.0, bot - top)
    f = 1.06 - 0.16 * np.clip(yy, 0, 1)
    same = mask & np.all(sub[..., :3] == np.array(fc, dtype=float), axis=-1)
    sub[..., :3] = np.where(same[..., None], np.clip(sub[..., :3] * f[..., None], 0, 255), sub[..., :3])
    arr[y0:y0 + h, x0:x0 + w] = sub.astype(np.uint8)
    img.paste(Image.fromarray(arr), (0, 0))


def _raw(d, name, xy, kw, dx, dy):
    pts = V._flat_pts(xy) if not (isinstance(xy, tuple) and len(xy) == 2 and isinstance(xy[0], (int, float))) else [xy]
    moved = [(p[0] + dx, p[1] + dy) for p in pts]
    fn = getattr(d, name)
    if name == "point":
        fn(moved, **kw)
    elif name == "polygon":
        d.polygon([(round(x), round(y)) for x, y in moved], **kw)
    else:
        flat = [round(c) for p in moved for c in p]
        if name in ("ellipse", "rectangle", "arc", "chord", "pieslice"):
            flat = [min(flat[0], flat[2]), min(flat[1], flat[3]), max(flat[0], flat[2]), max(flat[1], flat[3])]
        if name in ("arc", "chord", "pieslice"):
            kw = dict(kw)
            st, en = kw.pop("start"), kw.pop("end")
            fn(flat, st, en, **kw)
        else:
            fn(flat, **kw)
