"""Four views of every building, from the existing (front-view-only) generators.

The building generators draw one picture: the two front walls and the roof, back to front. To see a
building from all four sides, this module RECORDS what a generator draws, with 3D positions
(every iso.p(u, v, z) call is remembered, and drawing calls are matched back to those points), then
RENDERS the recording from side k (0-3), the footprint turned k quarter turns like the game's view:

  * boxes are turned and drawn by tools/art/light3d.py (lit from the upper left whichever wall faces you)
  * wall features (doors, windows, banners, bands) go on the wall they belong to, or are hidden if it
    faces away; the generators never drew the back walls, so their features are mirrored onto them
  * thin things along a roof's front edges (battlements, railings, cornices) are mirrored to the back
    edges; centred shapes drawn only from the front (tents, pyramids, domes) get their back halves
  * everything is sorted back to front; things standing on a box are drawn after it
  * free shapes are shown only from the side they face, and lit/shaded by which way they face now
  * anything else (little props drawn in screen space) moves with the 3D point it was drawn at

Matches the game: side k shows the footprint turned like the game's rot_xy for view k.
"""
import math

from PIL import Image, ImageDraw

import gen_art as A
import light3d as L

VIEW = (1.0, 1.0, 32.0)   # toward the viewer in (tile, tile, screen px) units


# ------------------------------------------------------------------ recording
class P3(tuple):
    """A screen point that remembers the 3D point it came from."""
    def __new__(cls, xy, uvz):
        t = super().__new__(cls, xy)
        t.uvz = uvz
        return t


_REC = {"cur": None}


_BaseIso = A.Iso


class RecordingIso(_BaseIso):
    def p(self, u, v, z=0):
        xy = _BaseIso.p(self, u, v, z)
        r = _REC["cur"]
        if r is not None:
            r.iso = self
            r.pmap[(round(xy[0]), round(xy[1]))] = (u, v, z)
            r.recent.append(((xy[0], xy[1]), (u, v, z)))
        return P3(xy, (u, v, z))


class Recorder:
    """Stands in for ImageDraw.Draw while recording: keeps every call."""
    recording = True

    def __init__(self, img):
        self._image = img
        self.ops = []
        self.pmap = {}
        self.recent = []
        self.iso = None
        self.prop = None         # the prop being drawn (gen_art.prop), and which calls belong to which
        self.props = {}

    def _add(self, op):
        if self.prop is not None:
            self.props[len(self.ops)] = self.prop
        self.ops.append(op)

    def _raw(self, name, xy, kw):
        self._add(("raw", name, xy, kw))

    def polygon(self, xy, fill=None, outline=None, width=1):
        self._add(("rawpoly", list(xy), fill, outline))

    def line(self, xy, fill=None, width=1, joint=None):
        self._add(("rawline", list(xy), fill, width))

    def ellipse(self, xy, fill=None, outline=None, width=1):
        self._raw("ellipse", xy, {"fill": fill, "outline": outline, "width": width})

    def rectangle(self, xy, fill=None, outline=None, width=1):
        self._raw("rectangle", xy, {"fill": fill, "outline": outline, "width": width})

    def point(self, xy, fill=None):
        self._raw("point", xy, {"fill": fill})

    def arc(self, xy, start, end, fill=None, width=1):
        self._raw("arc", xy, {"start": start, "end": end, "fill": fill, "width": width})

    def chord(self, xy, start, end, fill=None, outline=None, width=1):
        self._raw("chord", xy, {"start": start, "end": end, "fill": fill, "outline": outline, "width": width})

    def pieslice(self, xy, start, end, fill=None, outline=None, width=1):
        self._raw("pieslice", xy, {"start": start, "end": end, "fill": fill, "outline": outline, "width": width})

    def __getattr__(self, name):
        raise AttributeError("views3d.Recorder can't record ImageDraw.%s yet" % name)


class _FakeImageDraw:
    @staticmethod
    def Draw(img, mode=None):
        r = _REC["cur"]
        if r is not None and r._image is img:
            return r
        r = Recorder(img)
        _REC["cur"] = r
        return r


def record(fn, modules):
    """Run a generator with drawing recorded. Returns (recorder, image size, iso)."""
    saved = {}
    _REC["cur"] = None
    for m in modules:
        saved[m] = (getattr(m, "ImageDraw", None), getattr(m, "Iso", None))
        m.ImageDraw = _FakeImageDraw
        if hasattr(m, "Iso"):
            m.Iso = RecordingIso
    A.Iso = RecordingIso
    try:
        img = fn()
    finally:
        for m, (idw, iso) in saved.items():
            if idw is not None:
                m.ImageDraw = idw
            if iso is not None:
                m.Iso = iso
        A.Iso = _BaseIso
    r = _REC["cur"]
    _REC["cur"] = None
    return r, img


# ------------------------------------------------------------------ geometry
def rot(k, n, u, v):
    if k == 1:
        return n - v, u
    if k == 2:
        return n - u, n - v
    if k == 3:
        return v, n - u
    return u, v


def rot_dir(k, du, dv):
    for _ in range(k):
        du, dv = -dv, du
    return du, dv


def rot_rect(k, n, a0, b0, a1, b1):
    c = [rot(k, n, a0, b0), rot(k, n, a1, b1)]
    return min(c[0][0], c[1][0]), min(c[0][1], c[1][1]), max(c[0][0], c[1][0]), max(c[0][1], c[1][1])


FACES = {  # world face -> (outward normal, direction s runs along it)
    "L": ((0, 1), (1, 0)), "R": ((1, 0), (0, -1)), "-L": ((0, -1), (1, 0)), "-R": ((-1, 0), (0, -1)),
}
SCREEN = {(0, 1): "L", (1, 0): "R"}
POS = {"L": (1, 0), "R": (0, -1)}


def face_after(k, face):
    """Where a box's wall ends up from side k: ("L"/"R", flip s?) or None if it faces away."""
    nrm, sd = FACES[face]
    nn = rot_dir(k, *nrm)
    sf = SCREEN.get(nn)
    if sf is None:
        return None
    sd2 = rot_dir(k, *sd)
    return sf, sd2 != POS[sf]


def plane_rect(face, a0, b0, a1, b1):
    """For a mirrored feature: the box seen so its back wall is the 'face' wall (same rect)."""
    return a0, b0, a1, b1


def normal3(pts):
    """Outward normal of a 3D polygon (oriented toward the base viewer), or None if degenerate."""
    best = None
    for i in range(len(pts)):
        a, b, c = pts[i], pts[(i + 1) % len(pts)], pts[(i + 2) % len(pts)]
        ux, uy, uz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
        vx, vy, vz = c[0] - a[0], c[1] - a[1], c[2] - a[2]
        nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
        m = abs(nx) * 32 + abs(ny) * 32 + abs(nz)
        if best is None or m > best[0]:
            best = (m, (nx, ny, nz))
    if best is None or best[0] < 1e-6:
        return None
    nx, ny, nz = best[1]
    if nx * VIEW[0] + ny * VIEW[1] + nz * VIEW[2] < 0:
        nx, ny, nz = -nx, -ny, -nz
    return nx, ny, nz


def steep(nrm):
    """A wall-like surface (more upright than 45 degrees), as opposed to a roof or the ground."""
    return nrm is not None and (abs(nrm[0]) + abs(nrm[1])) > 16 * abs(nrm[2])


def visible(k, nrm):
    if nrm is None:
        return True
    du, dv = rot_dir(k, nrm[0], nrm[1])
    return du * VIEW[0] + dv * VIEW[1] + nrm[2] * VIEW[2] > 1e-6


# ------------------------------------------------------------------ rendering
class Item:
    __slots__ = ("kind", "data", "key", "order", "box", "pts3", "nrm", "anchor", "sheet", "prop", "foot")

    def __init__(self, kind, data, order):
        self.kind, self.data, self.order = kind, data, order
        self.key = 0.0
        self.box = None
        self.pts3 = None
        self.nrm = None
        self.anchor = None
        self.prop = None         # a gen_art.Prop: stands where that says, sorted by views16.prop_key
        self.sheet = False       # a lone sheet (awning, flag cloth): seen from both sides
        self.foot = None         # (a0, b0, a1, b1, lowest z) of the whole roof / tent a face belongs to


def _lookup(rec, xy):
    return rec.pmap.get((round(xy[0]), round(xy[1])))


def _nearest(rec, xy, maxd=40.0):
    best, bd = None, maxd * maxd
    for (sxy, uvz) in reversed(rec.recent[-400:]):
        d = (sxy[0] - xy[0]) ** 2 + (sxy[1] - xy[1]) ** 2
        if d < bd:
            bd, best = d, uvz
            if d < 1:
                break
    return best


def _flat_pts(xy):
    if len(xy) and isinstance(xy[0], (int, float)):
        return [(xy[i], xy[i + 1]) for i in range(0, len(xy), 2)]
    return [tuple(p) for p in xy]


def _on_box(b, p, tol=0.04):
    """Which part of box b the 3D point p lies on: a face name, "T" (on top) or None."""
    a0, b0, a1, b1, z0, z1 = b
    u, v, z = p
    inside_u = a0 - tol <= u <= a1 + tol
    inside_v = b0 - tol <= v <= b1 + tol
    if inside_u and inside_v and abs(z - z1) <= 2:
        return "T"
    if not (z0 - 1 <= z <= z1 + 1):
        return None
    if abs(v - b1) <= tol and inside_u:
        return "L"
    if abs(u - a1) <= tol and inside_v:
        return "R"
    return None


def build_items(rec, n):
    """Turn a recording into items with 3D data, adding the back halves the front view never drew."""
    items = []
    boxes = []        # (rect6, item)
    k_order = 0

    def add(kind, data, **kw):
        nonlocal k_order
        it = Item(kind, data, k_order)
        k_order += 1
        for a, b in kw.items():
            setattr(it, a, b)
        items.append(it)
        return it

    for oi, op in enumerate(rec.ops):
        t = op[0]
        prop = rec.props.get(oi)
        if prop is not None and prop.rigid:
            # part of a named prop: moves in one piece with the point the prop stands on (guessing the
            # nearest known point for each stroke tore flags, dummies and flames apart as the view turned)
            if t == "raw":
                name, xy, kw = op[1], op[2], op[3]
            elif t == "rawpoly":
                name, xy, kw = "polygon", _flat_pts(op[1]), {"fill": op[2], "outline": op[3]}
            else:
                name, xy, kw = "line", _flat_pts(op[1]), {"fill": op[2], "width": op[3]}
            add("raw", (name, xy, kw), anchor=(prop.u, prop.v, prop.z), prop=None if prop.wall else prop)
            continue
        if t == "pad":
            add("pad", op[1])
        elif t == "box":
            a0, b0, a1, b1, z0, z1 = op[1:7]
            it = add("box", op)
            boxes.append(((a0, b0, a1, b1, z0, z1), it))
        elif t == "feat":
            # attach to the box it was drawn on (same rectangle; latest first)
            rect = op[3:7]
            host = None
            for (bb, bit) in reversed(boxes):
                if all(abs(bb[i] - rect[i]) < 1e-6 for i in range(4)):
                    host = bit
                    break
            if host is None:
                # drawn on a rectangle of its own: the box whose matching wall it sits on (or just in front of)
                fz0, fz1 = op[7].get("z0", 0), op[7].get("z1", 0)
                for (bb, bit) in reversed(boxes):
                    a0, b0, a1, b1, z0, z1 = bb
                    if not (z0 - 2 <= fz0 and fz1 <= z1 + 8):
                        continue
                    if op[2] == "L" and abs(rect[3] - b1) <= 0.25 and rect[0] >= a0 - 0.05 and rect[2] <= a1 + 0.05:
                        host = bit
                        break
                    if op[2] == "R" and abs(rect[2] - a1) <= 0.25 and rect[1] >= b0 - 0.05 and rect[3] <= b1 + 0.05:
                        host = bit
                        break
            add("feat", op, box=host)
        elif t in ("poly", "rawpoly"):
            pts = op[1]
            fill, outline = op[2], op[3]
            p3 = []
            for p in pts:
                uvz = getattr(p, "uvz", None) or _lookup(rec, p)
                if uvz is None:
                    p3 = None
                    break
                p3.append(uvz)
            if p3:
                add("poly3", (fill, outline), pts3=p3, nrm=normal3(p3), prop=prop)
            else:
                c = _flat_pts(pts)
                cx = sum(p[0] for p in c) / len(c)
                cy = sum(p[1] for p in c) / len(c)
                add("raw", ("polygon", c, {"fill": fill, "outline": outline}), anchor=_nearest(rec, (cx, cy)))
        elif t == "rawline":
            pts = _flat_pts(op[1])
            p3 = [getattr(p, "uvz", None) or _lookup(rec, p) for p in pts]
            if len(pts) == 2 and all(p3):
                add("line3", (op[2], op[3]), pts3=p3, prop=prop)
            else:
                cx = sum(p[0] for p in pts) / len(pts)
                cy = sum(p[1] for p in pts) / len(pts)
                add("raw", ("line", pts, {"fill": op[2], "width": op[3]}), anchor=_nearest(rec, (cx, cy)))
        elif t == "raw":
            name, xy, kw = op[1], op[2], op[3]
            c = _flat_pts(xy) if not isinstance(xy, tuple) or len(xy) != 2 or not isinstance(xy[0], (int, float)) else [xy]
            cx = sum(p[0] for p in c) / len(c)
            cy = sum(p[1] for p in c) / len(c)
            add("raw", (name, xy, kw), anchor=_nearest(rec, (cx, cy)))

    # ---- attach polys / lines / props drawn on a box's wall or roof to that box
    for it in items:
        if it.kind in ("poly3", "line3", "raw") and it.box is None and it.prop is None:
            pts = it.pts3 or ([it.anchor] if it.anchor else [])
            if not pts:
                continue
            for (bb, bit) in reversed(boxes):
                where = [_on_box(bb, p) for p in pts]
                if all(w is not None for w in where):
                    it.box = bit
                    break

    extra = []
    # ---- back walls: mirror each front-wall feature (and wall-flat polys) onto the opposite wall
    for it in items:
        if it.kind == "feat" and it.data[2] in ("L", "R"):
            op = list(it.data)
            op[2] = "-" + op[2]
            extra.append(Item("feat", tuple(op), it.order + 0.5))
            extra[-1].box = it.box
        elif it.kind == "poly3" and it.box is not None and it.nrm is not None:
            bb = it.box.data[1:7]
            nx, ny, nz = it.nrm
            if abs(nz) < 1e-6 and (abs(nx) < 1e-6 or abs(ny) < 1e-6):
                # a flat shape on a wall: copy it to the wall opposite
                if abs(nx) < 1e-6:
                    pts = [(u, bb[1] + bb[3] - v, z) for (u, v, z) in it.pts3]
                else:
                    pts = [(bb[0] + bb[2] - u, v, z) for (u, v, z) in it.pts3]
                cp = Item("poly3", it.data, it.order + 0.5)
                cp.pts3, cp.nrm, cp.box = pts, (-nx, -ny, nz), it.box
                extra.append(cp)
        elif it.kind == "raw" and it.box is not None and it.anchor is not None:
            bb = it.box.data[1:7]
            w = _on_box(bb, it.anchor)
            if w in ("L", "R"):
                u, v, z = it.anchor
                anc = (u, bb[1] + bb[3] - v, z) if w == "L" else (bb[0] + bb[2] - u, v, z)
                cp = Item("raw", it.data, it.order + 0.5)
                cp.anchor, cp.box = anc, it.box
                cp.data = it.data
                extra.append(cp)
                cp.nrm = ("mirror", it.anchor)
    # ---- thin things along a roof's front edges: mirror to the back edges
    for (bb, bit) in boxes:
        a0, b0, a1, b1, z0, z1 = bb
        for (pb, pit) in boxes:
            if pit is bit:
                continue
            pa0, pb0, pa1, pb1, pz0, pz1 = pb
            if (pa1 - pa0) < 0.5 or (pb1 - pb0) < 0.5 or abs(z0 - pz1) > 7 or z0 < pz1 - 7:
                continue
            if not (pa0 - 0.05 <= a0 and a1 <= pa1 + 0.05 and pb0 - 0.05 <= b0 and b1 <= pb1 + 0.05):
                continue
            op = list(bit.data)
            k = pit.data[11] if len(pit.data) > 11 else 0.0       # (sloping walls: their top is this much smaller)
            if min(abs(b1 - pb1), abs(b1 - pb1 + k - 0.05)) < 0.05 and (b1 - b0) < 0.25:
                op[2], op[4] = pb0 + pb1 - b1, pb0 + pb1 - b0
                w = "L"
            elif min(abs(a1 - pa1), abs(a1 - pa1 + k - 0.05)) < 0.05 and (a1 - a0) < 0.25:
                op[1], op[3] = pa0 + pa1 - a1, pa0 + pa1 - a0
                w = "R"
            else:
                break
            cp = Item("box", tuple(op), bit.order + 0.5)
            extra.append(cp)
            # the marks painted on its outer side (a cornice's coloured bands) go with it, and show only
            # when that side faces the camera
            for ln in [i for i in items if k > 0 and i.kind == "line3" and i.box is not None and i.nrm is None]:
                if all(z0 <= p[2] <= z1 and (abs(p[1] - b1) < 0.01 and a0 <= p[0] <= a1 if w == "L" else
                                             abs(p[0] - a1) < 0.01 and b0 <= p[1] <= b1) for p in ln.pts3):
                    ln.box = bit
                    ln.nrm = (0, 1, 0) if w == "L" else (1, 0, 0)
                    c2 = Item("line3", ln.data, ln.order + 0.5)
                    c2.pts3 = [(u, pb0 + pb1 - v, z) if w == "L" else (pa0 + pa1 - u, v, z) for (u, v, z) in ln.pts3]
                    c2.nrm, c2.box = (-ln.nrm[0], -ln.nrm[1], 0), cp
                    extra.append(c2)
            break
    # ---- free shapes drawn only from the front (tents, pyramids, domes, leaning walls): each connected
    # shape (polygons sharing corners) gets its back half, turned half a turn about its own centre
    free = [it for it in items if it.kind == "poly3" and it.box is None and it.nrm is not None and it.prop is None]
    parent = list(range(len(free)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    seen = {}
    for i, it in enumerate(free):
        for p in it.pts3:
            key = (round(p[0], 3), round(p[1], 3), round(p[2], 1))
            j = seen.get(key)
            if j is not None and i - j <= 3:       # (counted in shapes: outlines and seams drawn between don't matter)
                parent[find(i)] = find(j)
            seen[key] = i
    groups = {}
    for i, it in enumerate(free):
        groups.setdefault(find(i), []).append(it)
    for run in groups.values():
        us = [p[0] for it in run for p in it.pts3]
        vs = [p[1] for it in run for p in it.pts3]
        zs = [p[2] for it in run for p in it.pts3]
        cu, cv, cz = (min(us) + max(us)) / 2, (min(vs) + max(vs)) / 2, min(zs)
        for it in run:
            it.foot = (min(us), min(vs), max(us), max(vs), cz)
        # each face points away from the middle of its shape (a tent's back slope faces backwards)
        for it in run:
            m = [sum(p[i] for p in it.pts3) / len(it.pts3) for i in range(3)]
            nx, ny, nz = it.nrm
            dot = nx * (m[0] - cu) + ny * (m[1] - cv) + nz * (m[2] - cz)
            if dot < -1e-6 and len(run) > 1:
                it.nrm = (-nx, -ny, -nz)
        if len(run) == 1:
            run[0].sheet = True
            continue
        if not any(steep(it.nrm) for it in run):
            continue       # flat things (rugs, roofs): nothing behind them
        have = {tuple(sorted((round(p[0], 2), round(p[1], 2), round(p[2])) for p in it.pts3)) for it in run}
        for it in run:
            pts = [(2 * cu - u, 2 * cv - v, z) for (u, v, z) in it.pts3]
            if tuple(sorted((round(p[0], 2), round(p[1], 2), round(p[2])) for p in pts)) in have:
                continue   # the shape already has that side
            cp = Item("poly3", it.data, it.order - 0.25)
            cp.pts3 = pts
            nx, ny, nz = it.nrm
            cp.nrm = (-nx, -ny, nz)
            cp.foot = it.foot
            extra.append(cp)
    for cp in extra:
        if cp.kind == "box":
            boxes.append((cp.data[1:7], cp))
    items.extend(extra)
    return items, boxes


def render(rec, size, n, h, k, finish=True):
    """Draw recording `rec` seen from side k. Returns a new image of the same size."""
    img = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    iso = _BaseIso(n, h)
    items, boxes = build_items(rec, n)
    L.begin(False, 1)
    L.ST["iso"] = iso

    def P(u, v, z):
        ru, rv = rot(k, n, u, v)
        return iso.p(ru, rv, z)

    def depth(u, v):
        ru, rv = rot(k, n, u, v)
        return ru + rv

    # keys: boxes by their turned centre; things standing on a box come after it
    for it in items:
        if it.kind == "pad":
            it.key = -1e9
        elif it.kind == "box":
            a0, b0, a1, b1, z0, z1 = it.data[1:7]
            it.key = depth((a0 + a1) / 2, (b0 + b1) / 2)
        elif it.kind in ("poly3", "line3"):
            us = [p[0] for p in it.pts3]
            vs = [p[1] for p in it.pts3]
            it.key = depth(sum(us) / len(us), sum(vs) / len(vs))
        elif it.kind == "raw":
            it.key = depth(it.anchor[0], it.anchor[1]) if it.anchor else depth(n / 2, n / 2)
        elif it.kind == "feat":
            r = it.data[3:7]
            it.key = depth((r[0] + r[2]) / 2, (r[1] + r[3]) / 2) + 0.01
    box_items = [it for it in items if it.kind == "box"]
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
                if lo >= pz1 - 7 and lo > pz0 and a0 >= pa0 - 0.05 and a1 <= pa1 + 0.05 and b0 >= pb0 - 0.05 and b1 <= pb1 + 0.05 \
                        and (pa1 - pa0) * (pb1 - pb0) >= (a1 - a0) * (b1 - b0):
                    it.key = max(it.key, pb.key + 1e-3)
    for it in items:
        if it.box is not None and it.kind != "box":
            it.key = it.box.key
    rank = {"pad": 0, "box": 1, "feat": 2, "poly3": 2, "line3": 2, "raw": 2}
    items.sort(key=lambda it: (it.key, 0 if it.box is None or it.kind == "box" else 1,
                               rank[it.kind] if it.box is not None else 0, it.order))

    swap = L.swap_pairs()
    for it in items:
        if it.kind == "pad":
            L.pad(iso, d, it.data)
        elif it.kind == "box":
            op = it.data
            ra0, rb0, ra1, rb1 = rot_rect(k, n, *op[1:5])
            if len(op) > 11:     # leaning walls
                L.battered(iso, d, ra0, rb0, ra1, rb1, op[5], op[6], op[11], op[7], op[8], op[9], op[10])
            else:
                L.box(iso, d, ra0, rb0, ra1, rb1, op[5], op[6], top=op[7], left=op[8], right=op[9], outline=op[10])
        elif it.kind == "feat":
            _feat(iso, d, k, n, it.data)
        elif it.kind == "poly3":
            if not it.sheet and not visible(k, it.nrm):
                continue
            fill, outline = it.data
            if fill is not None and steep(it.nrm):
                du, dv = rot_dir(k, it.nrm[0], it.nrm[1])
                c = tuple(fill[:3])
                if c in swap:
                    lit_now = dv > du
                    du0, dv0 = it.nrm[0], it.nrm[1]
                    lit_then = dv0 > du0
                    if lit_now != lit_then:
                        fill = swap[c] + tuple(fill[3:])
            pts = [P(*p) for p in it.pts3]
            L.poly(d, pts, fill, outline)
        elif it.kind == "line3":
            fill, width = it.data
            a, b = (P(*p) for p in it.pts3)
            d.line([tuple(map(round, a)), tuple(map(round, b))], fill=fill, width=width)
        elif it.kind == "raw":
            name, xy, kw = it.data
            src = it.nrm[1] if isinstance(it.nrm, tuple) and it.nrm and it.nrm[0] == "mirror" else it.anchor
            if it.anchor is None:
                dx = dy = 0.0
            else:
                p0 = iso.p(src[0], src[1], src[2])
                p1 = P(*it.anchor)
                dx, dy = p1[0] - p0[0], p1[1] - p0[1]
            if it.box is not None and it.anchor is not None:
                w = _on_box(it.box.data[1:7], it.anchor)
                if w in ("L", "R") and face_after(k, w) is None:
                    continue
                if w is None and isinstance(it.nrm, tuple) and it.nrm and it.nrm[0] == "mirror":
                    pass
            pts = _flat_pts(xy) if not (isinstance(xy, tuple) and len(xy) == 2 and isinstance(xy[0], (int, float))) else [xy]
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
    if finish:
        L.finish(img)
    return img


def _feat(iso, d, k, n, op):
    kind, face = op[1], op[2]
    a0, b0, a1, b1 = op[3:7]
    prm = op[7]
    fa = face_after(k, face)
    if fa is None:
        return
    sf, flip = fa
    ra0, rb0, ra1, rb1 = rot_rect(k, n, a0, b0, a1, b1)
    if kind == "door":
        s, w = prm["s"], prm["w"]
        if flip:
            s = 1 - s - w
        L.door(iso, d, sf, ra0, rb0, ra1, rb1, s, w, prm["hgt"])
    elif kind == "windows":
        ss = [1 - s - 0.06 if flip else s for s in prm["ss"]]
        L.windows(iso, d, sf, ra0, rb0, ra1, rb1, ss, prm["z0"], prm["z1"])
    elif kind == "banner":
        s = 1 - prm["s"] - 0.14 if flip else prm["s"]
        L.banner(iso, d, sf, ra0, rb0, ra1, rb1, s, prm["z0"], prm["z1"])
    elif kind == "rect":
        s0, s1 = prm["s0"], prm["s1"]
        if flip:
            s0, s1 = 1 - s1, 1 - s0
        L.face_rect(iso, d, sf, ra0, rb0, ra1, rb1, s0, s1, prm["z0"], prm["z1"], prm["col"])
