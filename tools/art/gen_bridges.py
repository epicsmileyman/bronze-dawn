"""Bridges: a plank bridge and a gated bridge (stone piers, gatehouses at both ends that open and close),
built one tile at a time across water. Each piece is drawn running along the map's x axis; pieces
running along y use the same picture mirrored.
  bridge_<stage>.png            plank bridge: 0 piles, 1 frame, 2 done
  gate_bridge_<stage>.png       gated bridge deck
  gate_bridge_end_<a|b>_<open|closed>.png   gatehouse at the -x (a) or +x (b) end, drawn over the deck
  icons: bld_bridge.png, bld_gate_bridge.png, cmd_gate_open.png, cmd_gate_closed.png
Run: python3 tools/art/gen_bridges.py
"""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..", "mods", "core", "sprites")
OUT = (40, 28, 20)
W, H = 32, 48
TOP = (16.0, 32.0)          # the tile diamond's top corner (native pixels)
LIFT = 3                    # the deck sits this far above the water

WOOD = (172, 128, 80)
WOOD_D = (124, 88, 54)
WOOD_DD = (92, 64, 40)
PLANK = (146, 106, 66)
STONE = (150, 136, 116)
STONE_D = (108, 96, 82)
ROOF = (150, 70, 46)
ROOF_D = (112, 50, 34)


def P(u, v, up=0.0):
    """Point on the tile: u along x (0..1), v along y (0..1), lifted `up` pixels."""
    return (TOP[0] + u * 16 - v * 16, TOP[1] + u * 8 + v * 8 - up)


def poly(d, pts, col):
    d.polygon([(round(x), round(y)) for x, y in pts], fill=col)


def line(d, a, b, col, w=1):
    d.line([(round(a[0]), round(a[1])), (round(b[0]), round(b[1]))], fill=col, width=w)


def outline(img, skip=()):
    px = img.load()
    solid = {(x, y) for y in range(H) for x in range(W) if px[x, y][3] == 255}
    for (x, y) in list(solid):
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < W and 0 <= ny < H and (nx, ny) not in solid and px[nx, ny][3] < 200:
                px[nx, ny] = OUT + (255,)


def pile(d, u, v, col, col_d, depth=4, wide=1):
    """A post standing in the water, up to the deck."""
    x, y = P(u, v, LIFT)
    d.rectangle([round(x) - wide, round(y), round(x) + wide - 1, round(y) + LIFT + depth], fill=col)
    d.point((round(x) + wide - 1, round(y) + LIFT + depth), fill=col_d)


def deck(stage, gated):
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    v0, v1 = 0.14, 0.86
    pc, pd = (STONE, STONE_D) if gated else (WOOD_D, WOOD_DD)
    # piles / piers under the deck
    for u in (0.12, 0.88):
        pile(d, u, v1, pc, pd, 4, 2 if gated else 1)
    if stage == 0:
        for u in (0.12, 0.88):
            pile(d, u, v0, pc, pd, 4, 2 if gated else 1)
            x, y = P(u, v0, LIFT + 3)
            line(d, (x, y), (x, y + 3), WOOD_D)
        outline(img)
        return img
    # the two long beams
    line(d, P(0, v0, LIFT), P(1, v0, LIFT), WOOD_DD, 1)
    line(d, P(0, v1, LIFT), P(1, v1, LIFT), WOOD_DD, 1)
    # deck surface (half of it while it's going up)
    umax = 1.0 if stage == 2 else 0.5
    top = WOOD_D if gated else WOOD
    poly(d, [P(0, v0, LIFT), P(umax, v0, LIFT), P(umax, v1, LIFT), P(0, v1, LIFT)], top)
    # the deck's front edge (facing you)
    poly(d, [P(0, v1, LIFT), P(umax, v1, LIFT), P(umax, v1, LIFT - 2), P(0, v1, LIFT - 2)], WOOD_DD)
    # planks across the bridge
    k = 0
    u = 1 / 7
    while u < umax - 0.01:
        line(d, P(u, v0, LIFT), P(u, v1, LIFT), PLANK if not gated else WOOD_DD)
        u += 1 / 7
        k += 1
    if stage == 2:
        # railings: posts and a rail along both edges
        for vv in (v0, v1):
            for uu in (0.04, 0.5, 0.96):
                b = P(uu, vv, LIFT)
                t = P(uu, vv, LIFT + (6 if gated else 5))
                line(d, b, t, WOOD_DD, 2)
            rh = LIFT + (6 if gated else 5)
            line(d, P(0, vv, rh), P(1, vv, rh), WOOD_DD, 2)
            line(d, P(0, vv, rh + 1), P(1, vv, rh + 1), WOOD_D if vv == v0 else (200, 156, 104), 1)
            if gated:
                line(d, P(0, vv, LIFT + 3), P(1, vv, LIFT + 3), WOOD_DD, 1)
    outline(img)
    return img


def gate_end(end, open_):
    """The gatehouse over one end of a gated bridge: two posts, a roofed lintel, doors open or shut."""
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    u = 0.06 if end == "a" else 0.94
    v0, v1 = 0.1, 0.9
    hgt = 18
    # back post, then doors, then front post (so it overlaps right)
    def post(vv, col):
        b = P(u, vv, LIFT)
        t = P(u, vv, LIFT + hgt)
        d.rectangle([round(t[0]) - 1, round(t[1]), round(t[0]) + 1, round(b[1])], fill=col)
    post(v0, STONE_D)
    if not open_:
        # two door leaves across the opening
        for (va, vb) in ((v0 + 0.03, 0.5), (0.5, v1 - 0.03)):
            poly(d, [P(u, va, LIFT), P(u, vb, LIFT), P(u, vb, LIFT + 13), P(u, va, LIFT + 13)], WOOD_D)
            for k in range(1, 4):
                vv = va + (vb - va) * k / 4
                line(d, P(u, vv, LIFT), P(u, vv, LIFT + 13), WOOD_DD)
            line(d, P(u, va, LIFT + 4), P(u, vb, LIFT + 4), WOOD_DD)
            line(d, P(u, va, LIFT + 10), P(u, vb, LIFT + 10), WOOD_DD)
    else:
        # the leaves swung back along the railings
        du = 0.28 if end == "a" else -0.28
        for vv in (v0 + 0.04, v1 - 0.04):
            poly(d, [P(u, vv, LIFT), P(u + du, vv, LIFT), P(u + du, vv, LIFT + 13), P(u, vv, LIFT + 13)], WOOD_D)
            line(d, P(u + du / 2, vv, LIFT), P(u + du / 2, vv, LIFT + 13), WOOD_DD)
    post(v1, STONE)
    # lintel with a little tiled roof
    a = P(u, v0, LIFT + hgt)
    b = P(u, v1, LIFT + hgt)
    poly(d, [(a[0], a[1] + 1), (b[0], b[1] + 1), (b[0], b[1] - 2), (a[0], a[1] - 2)], WOOD_DD)
    poly(d, [(a[0] - 2, a[1] - 2), (b[0] - 2, b[1] - 2), (b[0] + 1, b[1] - 6), (a[0] + 1, a[1] - 6)], ROOF)
    line(d, (a[0] - 2, a[1] - 2), (b[0] - 2, b[1] - 2), ROOF_D)
    outline(img)
    return img


def icon_bridge(gated):
    s = 56
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([2, 38, 53, 52], fill=(70, 130, 160))                      # water
    for x in range(4, 52, 8):
        d.line([(x, 45), (x + 4, 45)], fill=(150, 200, 220))
    d.arc([8, 26, 48, 58], 180, 360, fill=STONE_D if gated else WOOD_DD, width=4)   # arch
    d.rectangle([2, 24, 53, 29], fill=WOOD if not gated else WOOD_D)      # deck
    d.line([(2, 29), (53, 29)], fill=WOOD_DD, width=1)
    for x in (4, 18, 37, 51):
        d.line([(x, 16), (x, 24)], fill=WOOD_DD, width=2)
    d.line([(2, 17), (53, 17)], fill=WOOD_D, width=2)
    if gated:
        for x0 in (2, 44):
            d.rectangle([x0, 6, x0 + 9, 24], fill=STONE)
            d.rectangle([x0 + 2, 14, x0 + 7, 24], fill=WOOD_DD)
            d.polygon([(x0 - 1, 7), (x0 + 5, 1), (x0 + 11, 7)], fill=ROOF)
    return img.resize((s, s))


def icon_gate(open_):
    s = 56
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([6, 8, 13, 50], fill=STONE)
    d.rectangle([42, 8, 49, 50], fill=STONE)
    d.rectangle([4, 4, 51, 10], fill=ROOF)
    if open_:
        d.polygon([(14, 14), (22, 18), (22, 50), (14, 48)], fill=WOOD_D)
        d.polygon([(41, 14), (33, 18), (33, 50), (41, 48)], fill=WOOD_D)
        d.line([(24, 32), (31, 32)], fill=(120, 220, 110), width=3)
        d.polygon([(31, 27), (37, 32), (31, 37)], fill=(120, 220, 110))
    else:
        d.rectangle([14, 12, 41, 50], fill=WOOD_D)
        for x in (21, 28, 35):
            d.line([(x, 12), (x, 50)], fill=WOOD_DD)
        d.line([(14, 30), (41, 30)], fill=(60, 44, 30), width=3)
        d.rectangle([24, 26, 31, 34], fill=(200, 170, 70))               # the bar's lock
    return img


if __name__ == "__main__":
    bdir = os.path.join(ROOT, "buildings", "bridges")
    os.makedirs(bdir, exist_ok=True)
    for st in range(3):
        deck(st, False).resize((W * 2, H * 2), Image.NEAREST).save(os.path.join(bdir, "bridge_%d.png" % st))
        deck(st, True).resize((W * 2, H * 2), Image.NEAREST).save(os.path.join(bdir, "gate_bridge_%d.png" % st))
    for end in ("a", "b"):
        for o in (True, False):
            gate_end(end, o).resize((W * 2, H * 2), Image.NEAREST).save(
                os.path.join(bdir, "gate_bridge_end_%s_%s.png" % (end, "open" if o else "closed")))
    idir = os.path.join(ROOT, "icons")
    icon_bridge(False).save(os.path.join(idir, "bld_bridge.png"))
    icon_bridge(True).save(os.path.join(idir, "bld_gate_bridge.png"))
    icon_gate(True).save(os.path.join(idir, "cmd_gate_open.png"))
    icon_gate(False).save(os.path.join(idir, "cmd_gate_closed.png"))
    # preview: a 4-piece span of each, along x and along y, over water
    prev = Image.new("RGBA", (360, 200), (66, 140, 168, 255))
    def put(im, x, y):
        prev.alpha_composite(im.resize((W * 2, H * 2), Image.NEAREST), (x, y))
    for k in range(4):
        put(deck(2, False), 20 + k * 32, 10 + k * 16)
    for k in range(4):
        put(deck(2, True), 190 + k * 32, 10 + k * 16)
        if k == 0:
            put(gate_end("a", False), 190 + k * 32, 10 + k * 16)
        if k == 3:
            put(gate_end("b", True), 190 + k * 32, 10 + k * 16)
    prev.resize((720, 400), Image.NEAREST).save("/tmp/bridges_preview.png")
    print("bridges done")


# ------------------------------------------------------------------ the same pieces in 3D (any view angle)
# tools/art/gen_buildings_all.py records these and draws them from 64 angles (views16.py); full-size
# pictures on a one-tile image (A.Iso(1, 64)), z in full-size pixels (twice the native ones above).
def _a():
    import gen_art as A
    return A


def deck3d(stage, gated):
    A = _a()
    iso = A.Iso(1, 64)
    img = iso.new()
    d = ImageDraw.Draw(img)
    lift = LIFT * 2
    v0, v1 = 0.14, 0.86
    pc, pd = (STONE, STONE_D) if gated else (WOOD_D, WOOD_DD)
    r = 0.06 if gated else 0.035

    def pile(u, v):
        A.box(iso, d, u - r, v - r, u + r, v + r, -10, lift, top=pc, left=pc, right=pd, outline=False)
    for u in (0.12, 0.88):
        for v in (v0, v1):
            pile(u, v)
    if stage == 0:
        for u in (0.12, 0.88):
            d.line([tuple(map(round, iso.p(u, v0, lift + 6))), tuple(map(round, iso.p(u, v0, lift)))], fill=WOOD_D + (255,), width=2)
        return img
    # the two long beams under the deck
    for v in (v0, v1):
        A.box(iso, d, 0.0, v - 0.03, 1.0, v + 0.03, lift - 5, lift - 2, top=WOOD_DD, left=WOOD_DD, right=WOOD_DD, outline=False)
    umax = 1.0 if stage == 2 else 0.5
    top = WOOD_D if gated else WOOD
    A.box(iso, d, 0.0, v0, umax, v1, lift - 3, lift, top=top, left=WOOD_DD, right=WOOD_DD, outline=False)
    u = 1 / 7
    while u < umax - 0.01:
        d.line([tuple(map(round, iso.p(u, v0, lift))), tuple(map(round, iso.p(u, v1, lift)))],
               fill=(PLANK if not gated else WOOD_DD) + (255,), width=2)
        u += 1 / 7
    if stage == 2:
        rh = lift + (12 if gated else 10)
        for vv in (v0, v1):
            for uu in (0.04, 0.5, 0.96):
                A.box(iso, d, uu - 0.025, vv - 0.025, uu + 0.025, vv + 0.025, lift, rh, top=WOOD_D, left=WOOD_DD, right=WOOD_DD, outline=False)
            A.box(iso, d, 0.0, vv - 0.02, 1.0, vv + 0.02, rh - 3, rh, top=(200, 156, 104), left=WOOD_D, right=WOOD_DD, outline=False)
            if gated:
                A.box(iso, d, 0.0, vv - 0.015, 1.0, vv + 0.015, lift + 5, lift + 7, top=WOOD_D, left=WOOD_DD, right=WOOD_DD, outline=False)
    return img


def gate_end3d(end, open_):
    """The gatehouse over the -x ("a") or +x ("b") end of a gated bridge piece. Its roof reaches past the
    tile, so the picture is 2x2 tiles with the bridge piece in the middle (the game centres it: sprite_pos)."""
    A = _a()
    iso = A.Iso(2, 64)
    img = iso.new()
    d = ImageDraw.Draw(img)
    lift = LIFT * 2
    u = 0.56 if end == "a" else 1.44
    v0, v1 = 0.6, 1.4
    hgt = 36
    r = 0.05
    for vv in (v0, v1):
        A.box(iso, d, u - r, vv - r, u + r, vv + r, lift, lift + hgt, top=STONE, left=STONE, right=STONE_D, outline=False)
    if not open_:
        A.box(iso, d, u - 0.015, v0 + r, u + 0.015, v1 - r, lift, lift + 32, top=WOOD_D, left=WOOD_D, right=WOOD_DD, outline=False)
        for k in range(1, 8):
            vv = v0 + r + (v1 - v0 - 2 * r) * k / 8
            A.face_rect(iso, d, "R", u - 0.015, v0 + r, u + 0.015, v1 - r, k / 8 - 0.01, k / 8 + 0.01, 0 + lift, lift + 32, WOOD_DD)
        A.face_rect(iso, d, "R", u - 0.015, v0 + r, u + 0.015, v1 - r, 0.0, 1.0, lift + 8, lift + 10, WOOD_DD)
        A.face_rect(iso, d, "R", u - 0.015, v0 + r, u + 0.015, v1 - r, 0.0, 1.0, lift + 24, lift + 26, WOOD_DD)
    else:
        du = 0.28 if end == "a" else -0.28
        for vv in (v0 + 0.06, v1 - 0.06):
            a0, a1 = min(u, u + du), max(u, u + du)
            A.box(iso, d, a0, vv - 0.015, a1, vv + 0.015, lift, lift + 26, top=WOOD_D, left=WOOD_D, right=WOOD_DD, outline=False)
    # lintel with a little tiled roof
    A.box(iso, d, u - 0.06, v0 - r, u + 0.06, v1 + r, lift + hgt - 4, lift + hgt + 2, top=WOOD_DD, left=WOOD_DD, right=WOOD_DD, outline=False)
    z0, z1 = lift + hgt + 2, lift + hgt + 10
    for side in (-1, 1):
        A.poly(d, [iso.p(u + side * 0.12, v0 - 0.08, z0), iso.p(u, v0 - 0.08, z1), iso.p(u, v1 + 0.08, z1),
                   iso.p(u + side * 0.12, v1 + 0.08, z0)], (ROOF if side > 0 else ROOF_D) + (255,))
    return img
