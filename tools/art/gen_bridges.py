"""Bridges: a plank bridge and a gated bridge (stone piers, gatehouses at both ends that open and close),
built one tile at a time across water. Each piece is drawn running along the map's x axis; pieces
running along y use the same picture turned.
gen_buildings_all.py records deck3d and gate_end3d and draws them from every angle:
  bridge_<stage>.png            plank bridge: 0 piles, 1 frame, 2 done
  gate_bridge_<stage>.png       gated bridge deck
  gate_bridge_end_<a|b>_<open|closed>.png   gatehouse at the -x (a) or +x (b) end, drawn over the deck
Run alone it draws only the icons: bld_bridge.png, bld_gate_bridge.png, cmd_gate_open.png, cmd_gate_closed.png
"""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..", "mods", "core", "sprites")
OUT = (40, 28, 20)
LIFT = 3                    # the deck sits this far above the water (x2: art pixels)

WOOD = (172, 128, 80)
WOOD_D = (124, 88, 54)
WOOD_DD = (92, 64, 40)
PLANK = (146, 106, 66)
STONE = (150, 136, 116)
STONE_D = (108, 96, 82)
ROOF = (150, 70, 46)
ROOF_D = (112, 50, 34)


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
    idir = os.path.join(ROOT, "icons")
    icon_bridge(False).save(os.path.join(idir, "bld_bridge.png"))
    icon_bridge(True).save(os.path.join(idir, "bld_gate_bridge.png"))
    icon_gate(True).save(os.path.join(idir, "cmd_gate_open.png"))
    icon_gate(False).save(os.path.join(idir, "cmd_gate_closed.png"))
    print("bridge icons done")


# ------------------------------------------------------------------ the pieces in 3D (any view angle)
# Full-size pictures on a one-tile image (A.Iso(1, 64)), z in full-size pixels.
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
