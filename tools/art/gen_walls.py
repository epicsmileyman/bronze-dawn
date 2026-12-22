"""Walls, gates and the wooden watchtower.

Wall and gate pieces are one tile each and come in 16 versions (one per combination of
neighbouring wall pieces), so a line of them joins up into one continuous wall:
    sprites/buildings/walls/<kind>_<stage>_<mask>.png
mask bits: 1 = piece at y-1 (N), 2 = x+1 (E), 4 = y+1 (S), 8 = x-1 (W).

Run: python3 tools/art/gen_walls.py          (default art)
     python3 tools/art/gen_civs.py           (also makes each civilization's brick walls)
"""
import os, random, sys
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_art as A
import gen_icons as I

H_IMG = 64          # image headroom above the tile
T0, T1 = 0.34, 0.66  # wall thickness across the tile
WALL_H = 28         # a finished brick wall's height (px)...
MERLON_R, MERLON_H = 0.07, 5   # ...and the merlons on it: half their width (tiles), their height (px)
KINDS = ["palisade", "brick_wall", "wood_gate", "brick_gate"]
BRICK_KINDS = ["brick_wall", "brick_gate"]


def _arms(mask):
    """Boxes (u0, v0, u1, v1) making up a wall piece, back to front."""
    back, front = [], []
    if mask & 1:
        back.append((T0, 0.0, T1, T1))
    if mask & 8:
        back.append((0.0, T0, T1, T1))
    if mask & 2:
        front.append((T0, T0, 1.0, T1))
    if mask & 4:
        front.append((T0, T0, T1, 1.0))
    return back + [(T0, T0, T1, T1)] + front


def _along(mask, step):
    """Points along the centre lines of the arms (for stakes and merlons), back to front."""
    pts = set()
    c = 0.5
    k = 0.0
    while k <= 1.0001:
        if (mask & 1 and k <= c) or (mask & 4 and k >= c):
            pts.add((c, round(k, 3)))
        if (mask & 8 and k <= c) or (mask & 2 and k >= c):
            pts.add((round(k, 3), c))
        k += step
    pts.add((c, c))
    return sorted(pts, key=lambda p: (p[0] + p[1], p[0]))


def _outline(img):
    """Dark outline around the silhouette."""
    px = img.load()
    w, h = img.size
    edge = []
    for y in range(h):
        for x in range(w):
            if px[x, y][3] > 0:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                xx, yy = x + dx, y + dy
                if 0 <= xx < w and 0 <= yy < h and px[xx, yy][3] > 200:
                    edge.append((x, y))
                    break
    for (x, y) in edge:
        px[x, y] = A.OUT + (255,)


def _stake(iso, d, u, v, z0, z1, band=False):
    r = 0.065
    A.box(iso, d, u - r, v - r, u + r, v + r, z0, z1, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D, outline=False)
    tip = iso.p(u + r, v + r, z1)
    x, y = iso.p(u, v, z1)
    poly = [iso.p(u - r, v + r, z1), iso.p(u + r, v + r, z1), iso.p(u + r, v - r, z1), (x, y - 6)]
    A.poly(d, poly, A.WOOD_L + (255,))
    if band:
        A.face_rect(iso, d, "L", u - r, v - r, u + r, v + r, 0, 1, z1 - 9, z1 - 6, A.MAG)
        A.face_rect(iso, d, "R", u - r, v - r, u + r, v + r, 0, 1, z1 - 9, z1 - 6, A.MAG_D)


def _brick_box(iso, d, a0, b0, a1, b1, z0, z1):
    A.box(iso, d, a0, b0, a1, b1, z0, z1, top=A.ROOF, left=A.WALL_L, right=A.WALL_D, outline=False)


def wall_piece(kind, mask, stage):
    iso = A.Iso(1, H_IMG)
    img = iso.new(); d = ImageDraw.Draw(img)
    full = stage == 2
    if kind in ("wood_gate", "brick_gate"):
        return gate_piece(kind, mask, stage, iso, img, d)
    if stage == 0:
        # foundation: a low line of stones/posts marking where the wall goes
        for (a0, b0, a1, b1) in _arms(mask):
            A.box(iso, d, a0 + 0.04, b0 + 0.04, a1 - 0.04, b1 - 0.04, 0, 3, top=(196, 170, 126), left=(170, 140, 100), right=(140, 112, 78), outline=False)
        _outline(img)
        return img
    if kind == "palisade":
        h = 26 if full else 12
        for (u, v) in _along(mask, 0.14):
            _stake(iso, d, u, v, 0, h + (2 if (int(u * 100) + int(v * 100)) % 3 == 0 else 0), band=full and abs(u - 0.5) < 0.01 and abs(v - 0.5) < 0.01)
        if full:
            # a cross beam tying the stakes together
            for (a0, b0, a1, b1) in _arms(mask):
                if a1 - a0 > b1 - b0:
                    d.line([tuple(map(round, iso.p(a0, 0.57, 14))), tuple(map(round, iso.p(a1, 0.57, 14)))], fill=A.WOOD_D + (255,))
                elif b1 - b0 > a1 - a0:
                    d.line([tuple(map(round, iso.p(0.57, b0, 14))), tuple(map(round, iso.p(0.57, b1, 14)))], fill=A.WOOD_D + (255,))
        _outline(img)
        return img
    # brick wall: thick mud-brick, crenellated on top, a stripe in the owner's colour
    h = 28 if full else 14
    for (a0, b0, a1, b1) in _arms(mask):
        _brick_box(iso, d, a0, b0, a1, b1, 0, h)
    if full:
        # mortar lines
        for z in range(5, h, 6):
            for (a0, b0, a1, b1) in _arms(mask):
                if b1 >= T1 - 0.001:
                    A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, z, z + 1, tuple(int(c * 0.86) for c in A.WALL_L))
                if a1 >= T1 - 0.001:
                    A.face_rect(iso, d, "R", a0, b0, a1, b1, 0, 1, z, z + 1, tuple(int(c * 0.86) for c in A.WALL_D))
        if A.STYLE.get("glaze"):
            for (a0, b0, a1, b1) in _arms(mask):
                A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, h - 10, h - 7, (40, 84, 170))
                A.face_rect(iso, d, "R", a0, b0, a1, b1, 0, 1, h - 10, h - 7, (30, 64, 136))
        if A.STYLE.get("orthostat") or A.STYLE.get("stone_base"):
            for (a0, b0, a1, b1) in _arms(mask):
                A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, 0, 8, A.STONE_L)
                A.face_rect(iso, d, "R", a0, b0, a1, b1, 0, 1, 0, 8, A.STONE)
        # owner's colour: a band on the central post
        A.face_rect(iso, d, "L", T0, T0, T1, T1, 0, 1, h - 6, h - 3, A.MAG)
        A.face_rect(iso, d, "R", T0, T0, T1, T1, 0, 1, h - 6, h - 3, A.MAG_D)
        r = 0.07
        for (u, v) in _along(mask, 0.24):
            A.box(iso, d, u - r, v - r, u + r, v + r, h, h + 5, top=A.ROOF, left=A.WALL_L, right=A.WALL_D, outline=False)
    _outline(img)
    return img


def gate_piece(kind, mask, stage, iso, img, d, L=1.0, woff=0.0, outline=True):
    """A gate L tiles long (gates are 2 wide: see gate_wide), pillars at both ends, doors between.
    woff moves it across (gate_centred)."""
    along_u = bool(mask & 10) or not (mask & 5)
    full = stage == 2
    brick = kind == "brick_gate"
    hp = (40 if brick else 34) if full else 14
    ht = hp - 10

    def B(s0, s1, w0, w1, z0, z1, which):
        # a box spanning s0..s1 along the gate and w0..w1 across it
        w0, w1 = w0 + woff, w1 + woff
        if along_u:
            a0, b0, a1, b1 = s0, w0, s1, w1
        else:
            a0, b0, a1, b1 = w0, s0, w1, s1
        if which == "brick":
            _brick_box(iso, d, a0, b0, a1, b1, z0, z1)
        elif which == "wood":
            A.box(iso, d, a0, b0, a1, b1, z0, z1, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D, outline=False)
        elif which == "door":
            A.box(iso, d, a0, b0, a1, b1, z0, z1, top=A.WOOD, left=(110, 72, 42), right=(86, 56, 32), outline=False)
        elif which == "found":
            A.box(iso, d, a0, b0, a1, b1, z0, z1, top=(196, 170, 126), left=(170, 140, 100), right=(140, 112, 78), outline=False)
        return a0, b0, a1, b1

    if stage == 0:
        B(0.0, L, 0.3, 0.7, 0, 3, "found")
        if outline:
            _outline(img)
        return img
    mat = "brick" if brick else "wood"
    pw = 0.26 if L <= 1 else 0.32                        # pillar width
    B(0.0, pw, 0.26, 0.74, 0, hp, mat)                   # back pillar
    if full:
        a0, b0, a1, b1 = B(pw, L - pw, 0.46, 0.54, 0, ht, "door")   # the doors
        face = "L" if along_u else "R"
        planks = 6 if L <= 1 else 12
        for k in range(1, planks):
            A.face_rect(iso, d, face, a0, b0, a1, b1, k / planks - 0.006, k / planks + 0.006, 0, ht, (70, 44, 24))
        A.face_rect(iso, d, face, a0, b0, a1, b1, 0.49, 0.51, 0, ht, (40, 26, 16))
        if L > 1:
            # iron bands across both leaves, and a ring on each
            for zb in (ht * 0.25, ht * 0.7):
                A.face_rect(iso, d, face, a0, b0, a1, b1, 0.02, 0.98, zb, zb + 2, (58, 44, 34))
        if woff:
            # (turned pictures: a sliver for the lintel to rest on, so it is drawn after the doors' planks)
            B(pw - 0.04, L - pw + 0.04, 0.3, 0.7, ht - 0.01, ht, mat)
        la0, lb0, la1, lb1 = B(pw - 0.04, L - pw + 0.04, 0.3, 0.7, ht, hp - 2, mat)   # lintel
        A.face_rect(iso, d, face, la0, lb0, la1, lb1, 0.3, 0.7, ht + 1, hp - 4, A.MAG)
    B(L - pw, L, 0.26, 0.74, 0, hp, mat)                 # front pillar
    tops = (0.06, 0.2, 0.8, 0.94) if L <= 1 else (0.06, 0.24, 0.62, 1.0, 1.38, 1.76, 1.94)
    if full and brick:
        r = 0.07
        for s in tops:
            B(s - r, s + r, 0.5 - r, 0.5 + r, hp, hp + 5, "brick")
    if full and not brick:
        for s in tops:
            u, v = (s, 0.5 + woff) if along_u else (0.5 + woff, s)
            x, y = iso.p(u, v, hp)
            A.poly(d, [(x - 4, y), (x + 4, y), (x, y - 6)], A.WOOD_L + (255,))
    if outline:
        _outline(img)
    return img


def gate_wide(kind, axis, stage):
    """A gate two tiles long. axis 0: along x (u), 1: along y (v). Drawn on a 2x2-tile image whose
    top corner is the gate's first tile (the game draws it from there)."""
    iso = A.Iso(2, H_IMG)
    img = iso.new(); d = ImageDraw.Draw(img)
    return gate_piece(kind, 2 if axis == 0 else 1, stage, iso, img, d, 2.0)


def wood_tower(stage):
    """A lookout platform on stilts with a thatched roof, wide enough at the foot to join a wall."""
    iso = A.Iso(1, 124)
    img = iso.new(); d = ImageDraw.Draw(img)
    if stage == 0:
        A.box(iso, d, 0.2, 0.2, 0.8, 0.8, 0, 4, top=(196, 170, 126), left=A.WOOD, right=A.WOOD_D, outline=False)
        A.scaffold(iso, d, 0.2, 0.2, 0.8, 0.8, 10)
        _outline(img)
        return img
    full = stage == 2
    top = 52 if full else 24
    # a solid mud-brick base up to the lookout, the wooden lookout, railing and thatched roof on top
    base = top - 10 if full else top
    A.box(iso, d, 0.2, 0.2, 0.8, 0.8, 0, base, top=A.ROOF, left=A.WALL_L, right=A.WALL_D, outline=False)
    for z in range(5, base, 6):
        A.face_rect(iso, d, "L", 0.2, 0.2, 0.8, 0.8, 0, 1, z, z + 1, tuple(int(c * 0.86) for c in A.WALL_L))
        A.face_rect(iso, d, "R", 0.2, 0.2, 0.8, 0.8, 0, 1, z, z + 1, tuple(int(c * 0.86) for c in A.WALL_D))
    A.door(iso, d, "L", 0.2, 0.2, 0.8, 0.8, 0.5, 0.26, 12)
    for (u, v) in ((0.22, 0.22), (0.78, 0.22), (0.22, 0.78), (0.78, 0.78)):
        A.box(iso, d, u - 0.05, v - 0.05, u + 0.05, v + 0.05, base, top, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D, outline=False)
    A.box(iso, d, 0.14, 0.14, 0.86, 0.86, top, top + 4, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D, outline=False)
    if full:
        for k in range(5):
            s = 0.14 + k * 0.18
            A.box(iso, d, s - 0.03, 0.83, s + 0.03, 0.86, top + 4, top + 12, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D, outline=False)
            A.box(iso, d, 0.83, s - 0.03, 0.86, s + 0.03, top + 4, top + 12, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D, outline=False)
        A.face_rect(iso, d, "L", 0.14, 0.14, 0.86, 0.86, 0.3, 0.7, top + 5, top + 10, A.MAG)
        # corner posts holding a high thatched roof, leaving room to see the archers
        eave = top + 34
        for (u, v) in ((0.16, 0.16), (0.84, 0.16), (0.16, 0.84), (0.84, 0.84)):
            A.box(iso, d, u - 0.03, v - 0.03, u + 0.03, v + 0.03, top + 4, eave, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D, outline=False)
        apex = iso.p(0.5, 0.5, eave + 22)
        roof = [(198, 168, 96), (170, 140, 74), (226, 198, 124)]
        A.poly(d, [iso.p(0.06, 0.94, eave), iso.p(0.94, 0.94, eave), apex], roof[0] + (255,))
        A.poly(d, [iso.p(0.94, 0.94, eave), iso.p(0.94, 0.06, eave), apex], roof[1] + (255,))
        for k in range(1, 6):
            d.line([tuple(map(round, iso.p(0.06 + 0.88 * k / 6, 0.94, eave))), tuple(map(round, apex))], fill=(160, 128, 66, 255))
        x, y = apex
        d.line([(round(x), round(y)), (round(x), round(y) - 10)], fill=A.WOOD_D + (255,))
        d.rectangle([round(x) + 1, round(y) - 10, round(x) + 6, round(y) - 6], fill=A.MAG + (255,))
    _outline(img)
    return img


def icon_from(img):
    """Fit a building sprite into an icon frame."""
    bb = img.getbbox()
    art = img.crop(bb)
    s = min((I.S - 2) / art.width, (I.S - 2) / art.height)
    art = art.resize((max(1, round(art.width * s)), max(1, round(art.height * s))), Image.NEAREST)
    canvas = I.new()
    canvas.alpha_composite(art, ((I.S - art.width) // 2, I.S - 1 - art.height))
    return I.compose("building", canvas)


def make(root="", kinds=KINDS, towers=True, icons=True):
    for kind in kinds:
        for st in range(3):
            for m in range(16):
                A.save(A.pixelate(wall_piece(kind, m, st)), f"{root}buildings/walls/{kind}_{st}_{m}.png")
    for kind in kinds:
        if "gate" in kind:
            for st in range(3):
                for ax in range(2):
                    A.save(A.pixelate(gate_wide(kind, ax, st)), f"{root}buildings/walls/{kind}_wide_{st}_{ax}.png")
    if towers:
        for st in range(3):
            A.save(A.pixelate(A.tower_big(wood_tower(st))), f"{root}buildings/wood_tower_{st}.png")
    if icons:
        for kind in kinds:
            # a short straight run seen from the side makes the clearest icon
            strip = Image.new("RGBA", (A.TW * 2, A.TH * 2 + H_IMG), (0, 0, 0, 0))
            for k, m in enumerate((2, 10, 8)):
                pc = wall_piece(kind if k == 1 or "gate" not in kind else ("brick_wall" if "brick" in kind else "palisade"), m, 2)
                strip.alpha_composite(pc, (k * A.TW // 2, k * A.TH // 2))
            A.save(icon_from(strip), f"{root}icons/bld_{kind}.png")
        A.save(icon_from(wood_tower(2)), f"{root}icons/bld_wood_tower.png")


if __name__ == "__main__":
    A.rng = random.Random(5)
    make()
    print("walls done")


# ------------------------------------------------------------------ parts for any view angle
def wall_part(kind, part, stage):
    """One part of a wall piece, so walls can be drawn from any angle (tools/art/gen_buildings_all.py
    renders these from 64 angles; the game puts a piece together from its post and an arm toward each
    neighbour): part "post" is the middle of the tile, "arm" runs from the middle to the +x (east)
    edge. Same look as wall_piece."""
    iso = A.Iso(1, H_IMG)
    img = iso.new(); d = ImageDraw.Draw(img)
    full = stage == 2
    post = part == "post"
    arms = [(T0, T0, T1, T1)] if post else [(0.5, T0, 1.0, T1)]
    c = 0.5
    if post:
        along = lambda step: [(c, c)]
    else:
        def along(step):
            pts = []
            k = c + step
            while k <= 1.0001:
                pts.append((round(k, 3), c))
                k += step
            return pts
    if stage == 0:
        for (a0, b0, a1, b1) in arms:
            A.box(iso, d, a0 + (0.04 if post else 0.0), b0 + 0.04, a1 - 0.04 * (1 if post else 0), b1 - 0.04, 0, 3,
                  top=(196, 170, 126), left=(170, 140, 100), right=(140, 112, 78), outline=False)
        return img
    if kind == "palisade":
        h = 26 if full else 12
        for (u, v) in along(0.14):
            _stake(iso, d, u, v, 0, h + (2 if (int(u * 100) + int(v * 100)) % 3 == 0 else 0), band=full and post)
        if full and not post:
            d.line([tuple(map(round, iso.p(0.5, 0.57, 14))), tuple(map(round, iso.p(1.0, 0.57, 14)))], fill=A.WOOD_D + (255,))
        return img
    h = WALL_H if full else 14
    for (a0, b0, a1, b1) in arms:
        _brick_box(iso, d, a0, b0, a1, b1, 0, h)
    if full:
        for z in range(5, h, 6):
            for (a0, b0, a1, b1) in arms:
                A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, z, z + 1, tuple(int(cc * 0.86) for cc in A.WALL_L))
                A.face_rect(iso, d, "R", a0, b0, a1, b1, 0, 1, z, z + 1, tuple(int(cc * 0.86) for cc in A.WALL_D))
        if A.STYLE.get("glaze"):
            for (a0, b0, a1, b1) in arms:
                A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, h - 10, h - 7, (40, 84, 170))
                A.face_rect(iso, d, "R", a0, b0, a1, b1, 0, 1, h - 10, h - 7, (30, 64, 136))
        if A.STYLE.get("orthostat") or A.STYLE.get("stone_base"):
            for (a0, b0, a1, b1) in arms:
                A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, 0, 8, A.STONE_L)
                A.face_rect(iso, d, "R", a0, b0, a1, b1, 0, 1, 0, 8, A.STONE)
        if post:
            A.face_rect(iso, d, "L", T0, T0, T1, T1, 0, 1, h - 6, h - 3, A.MAG)
            A.face_rect(iso, d, "R", T0, T0, T1, T1, 0, 1, h - 6, h - 3, A.MAG_D)
        r = MERLON_R
        for (u, v) in along(0.24):
            A.box(iso, d, u - r, v - r, u + r, v + r, h, h + MERLON_H, top=A.ROOF, left=A.WALL_L, right=A.WALL_D, outline=False)
    return img


def gate_centred(kind, stage):
    """A two-tile gate running along x, centred on a 2x2-tile image (its middle on the image's middle,
    across v 0.5..1.5), so it can be drawn turned to any angle about its middle."""
    iso = A.Iso(2, H_IMG)
    img = iso.new(); d = ImageDraw.Draw(img)
    return gate_piece(kind, 2, stage, iso, img, d, 2.0, woff=0.5, outline=False)
