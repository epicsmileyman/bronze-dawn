#!/usr/bin/env python3
"""Redraws every building (base art + each civilization) in the more 3D style (tools/art/light3d.py),
for all three construction stages, from 128 angles (tools/art/views3d.py records, tools/art/views16.py draws):
<name>.png is angle 0 and <name>_a1 .. _a127.png the others (a 128th of a turn each), used as the
view turns (Q/E, free spinning) and for a building turned with R (32 per quarter turn).
Also walls and gates (one view: their joins turn instead), the wooden watchtower and outposts.

Every image keeps its exact size, so buildings sit where they did.
Usage: python3 tools/art/gen_buildings_all.py [style ...]     styles: base wanderers egyptians babylonians
                                                              assyrians hittites romans  (default: all)
The ground pad under each building is left out (the game's natural ground draws dirt round it).
"""
import math
import os
import random
import sys
import time

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_art as A
import civ_buildings as CB
import gen_civs as GC
import gen_walls as GW
import gen_ruins as GR
import gen_bridges as GB
import light3d as L
import views3d as V
import views16 as V16

SPR = A.ROOT


def save_same(img, rel):
    """Save, insisting the picture is the same size as the one it replaces (if there is one)."""
    p = os.path.join(SPR, rel)
    if os.path.exists(p):
        old = Image.open(p).size
        assert old == img.size, f"{rel}: size {img.size} != {old}"
    A.save(img, rel)


def render(fn, turned, seed, worn=True):
    L.begin(turned, seed, worn)
    A.rng = random.Random(seed)
    img = fn()
    if img is None:
        return None
    L.finish(img)
    if turned:
        img = img.transpose(Image.FLIP_LEFT_RIGHT)
    return img


# ------------------------------------------------------------------ props on the ground in front
def _px(d, x, y, col, w=2, h=2):
    x, y = int(round(x)) // 2 * 2, int(round(y)) // 2 * 2       # on the 2x2 art-pixel grid
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=tuple(col) + (255,))


def p_pot(d, x, y, col=A.CLAY):
    _px(d, x - 2, y - 6, A.OUT, 6, 6)
    _px(d, x - 2, y - 6, col, 4, 4)
    _px(d, x - 2, y - 6, tuple(min(255, int(c * 1.25)) for c in col))
    _px(d, x - 2, y - 8, tuple(int(c * 0.75) for c in col), 4, 2)


def p_sack(d, x, y):
    _px(d, x - 4, y - 6, A.OUT, 8, 6)
    _px(d, x - 4, y - 6, (214, 190, 140), 6, 4)
    _px(d, x - 2, y - 8, (180, 156, 110), 2, 2)


def p_brazier(d, x, y):
    _px(d, x, y - 8, A.WOOD_D, 2, 8)
    _px(d, x - 2, y - 12, A.BRONZE_D, 6, 4)
    _px(d, x, y - 14, (255, 200, 80))
    _px(d, x - 2, y - 14, (236, 120, 40))


def p_dummy(d, x, y):
    _px(d, x, y - 22, A.WOOD_D, 2, 22)
    _px(d, x - 6, y - 18, A.WOOD, 14, 2)
    _px(d, x - 4, y - 18, A.OUT, 10, 12)
    _px(d, x - 2, y - 18, (214, 184, 96), 6, 10)
    _px(d, x - 2, y - 24, (196, 166, 84), 6, 4)


def p_target(d, x, y):
    _px(d, x - 2, y - 6, A.WOOD_D, 2, 6)
    _px(d, x + 2, y - 6, A.WOOD_D, 2, 6)
    _px(d, x - 6, y - 18, A.OUT, 12, 12)
    _px(d, x - 4, y - 16, (214, 184, 96), 8, 8)
    _px(d, x - 2, y - 14, A.MAG, 4, 4)


def p_anvil(d, x, y):
    _px(d, x - 2, y - 4, A.STONE_D, 4, 4)
    _px(d, x - 6, y - 8, A.OUT, 12, 4)
    _px(d, x - 4, y - 8, A.STONE, 8, 2)
    _px(d, x + 8, y - 4, (236, 120, 40), 4, 2)
    _px(d, x + 8, y - 6, (255, 200, 80), 2, 2)


PROPS = {
    "house": [(0.82, p_pot), (0.9, p_pot)],
    "tc": [(0.3, p_brazier), (0.62, p_brazier)],
    "temple": [(0.22, p_brazier), (0.78, p_brazier)],
    "barracks": [(0.2, p_dummy), (0.8, p_dummy)],
    "range": [(0.2, p_target), (0.75, p_target)],
    "storehouse": [(0.12, p_sack), (0.2, p_sack), (0.85, p_pot)],
    "smithy": [(0.8, p_anvil)],
}


PROP_H = {p_dummy: 24, p_target: 18, p_brazier: 14}       # how tall they are (px); the others 8


def add_props(img, kind, n):
    """A few things standing on the ground in front of the left wall (on the pad's front edge)."""
    if kind not in PROPS:
        return
    d = ImageDraw.Draw(img)
    iso = A.Iso(n, img.size[1] - n * A.TH)
    for s, fn in PROPS[kind]:
        x, y = iso.p(n * s, n - 0.05)
        with A.prop(d, fn.__name__[2:], n * s, n - 0.05, h=PROP_H.get(fn, 8)):
            fn(d, x, y)


def set_style(civ):
    for k, v in GC.DEFAULTS.items():
        setattr(A, k, v)
    A.STYLE = {}
    if civ:
        cfg = GC.CIVS[civ]
        for k, v in cfg["pal"].items():
            setattr(A, k, v)
        A.STYLE = cfg["style"]


MODULES = None


SHEET_COLS = 16      # the game's Mods.SHEET_COLS / SHEET_ROWS


def four_views(make, rel_base, post=None):
    """Record a generator once and render it from 128 angles (a 128th of a turn apart), so it turns
    smoothly with the view: <base>.png (angle 0, full size) and <base>_turn.png, a sheet of all 128
    angles (16 across, 8 down) at half size: the art is made of 2x2 pixel blocks, so each block is kept
    once and the game draws the sheet twice as big. Old loose angle files (_a1.., _v1-_v3) are removed."""
    mods = [A, CB, GW, GR, GB, sys.modules[__name__]]
    A.rng = random.Random(sum(map(ord, rel_base)))
    rec, img = V.record(make, mods)
    if rec is None or img is None:
        return 0
    iso = rec.iso
    frames = []
    for a in range(V16.ANGLES):
        im = V16.render(rec, img.size, iso.n, iso.h, a)
        if getattr(post, "by_angle", False):
            im = post(im, a)
        elif post:
            im = post(im)
        full = A.pixelate(im)
        if a == 0:
            save_same(full, f"{rel_base}.png")
        w, h = full.size
        frames.append(full.resize(((w + 1) // 2, (h + 1) // 2), Image.NEAREST))
    fw, fh = frames[0].size
    rows = (len(frames) + SHEET_COLS - 1) // SHEET_COLS
    sheet = Image.new("RGBA", (fw * SHEET_COLS, fh * rows), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        sheet.paste(f, ((i % SHEET_COLS) * fw, (i // SHEET_COLS) * fh))
    A.save(sheet, f"{rel_base}_turn.png")
    folder = os.path.dirname(os.path.join(SPR, rel_base))
    stem = os.path.basename(rel_base)
    for fn in os.listdir(folder):
        if fn.startswith(stem + "_a") or fn.startswith(stem + "_v"):
            rest = fn[len(stem) + 2:].split(".")[0]
            if rest.isdigit():
                os.remove(os.path.join(folder, fn))
    return 1


def buildings(civ):
    root = f"civs/{civ}/" if civ else ""
    kinds = list(A.BUILDINGS.items()) + [("market", (3, 44)), ("kiln", (2, 50))]
    count = 0
    for kind, (n, h) in kinds:
        if kind == "farm":
            continue                       # fields: flat, their colour shows the soil
        for st in range(3):
            def make():
                im = (CB.build(civ, kind, n, h, st) if civ else None) or A.building(kind, n, h, st)
                if st == 2 and im is not None and civ != "wanderers":
                    add_props(im, kind, n)
                return im
            count += four_views(make, f"{root}buildings/{kind}_{st}", A.tower_big if kind == "tower" else None)
    return count


def deck_outlined(im, a):
    """A bridge piece's outline, without the part along the end further from the viewer: that would lie on
    the piece behind it, a dark bar across the deck at every tile. (The near end's is covered by the next piece.)"""
    vw = V16.View(1, im.size[1] - A.TH, im.size, a * 2.0 * math.pi / V16.ANGLES)
    o, e = vw.p(0.0, 0.5), vw.p(1.0, 0.5)
    dx, dy = round(e[0] - o[0]), round(e[1] - o[1])
    if dy > 0 or (dy == 0 and dx > 0):
        dx, dy = -dx, -dy                       # (one tile along the bridge, away from the viewer)
    behind = Image.new("L", im.size, 0)
    behind.paste(im.getchannel("A"), (dx, dy))  # where the next piece that way is drawn
    out = im.copy()
    GW._outline(out)
    far, px, src = behind.load(), out.load(), im.load()
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            if src[x, y][3] == 0 and px[x, y][3] > 0 and far[x, y] > 200:
                px[x, y] = src[x, y]
    return out


deck_outlined.by_angle = True


def off_end_on(a):
    """How many pictures angle a is from seeing something that runs along x end-on (16 and 80 of 128)."""
    return abs((a - 16 + 32) % 64 - 32)


def deck_post(stage, gated):
    """deck_outlined, and seen (nearly) end-on the planks' lines drawn anew: there they lie level, closer
    together than two of the 2x2 blocks the picture is halved to, and the halving lost all but one a tile. Four
    a tile, each one block high (the same step from tile to tile)."""
    top, line = (GB.WOOD_D, GB.WOOD_DD) if gated else (GB.WOOD, GB.PLANK)
    v0, v1, z = 0.19, 0.81, GB.LIFT * 2             # (the deck between the rails)

    def post(im, a):
        if stage > 0 and off_end_on(a) <= 1:
            vw = V16.View(1, im.size[1] - A.TH, im.size, a * 2.0 * math.pi / V16.ANGLES)
            um = 1.0 if stage == 2 else 0.5
            mask = Image.new("L", im.size, 0)
            ImageDraw.Draw(mask).polygon([vw.p(u, v, z) for u, v in ((0, v0), (um, v0), (um, v1), (0, v1))], fill=255)
            m, px = mask.load(), im.load()
            for y in range(im.size[1]):
                for x in range(im.size[0]):
                    c = px[x, y]
                    if m[x, y] and c[3] == 255 and min(sum(abs(c[i] - k[i]) for i in range(3)) for k in (top, line)) < 30:
                        px[x, y] = tuple(top) + (255,)
                    else:
                        m[x, y] = 0
            for k in range(4):
                u = (k + 0.5) / 4
                if u < um:
                    (xa, ya), (xb, yb) = vw.p(u, v0, z), vw.p(u, v1, z)
                    for x in range(im.size[0]):
                        yy = ya + (yb - ya) * ((x // 2 * 2 + 1) - xa) / (xb - xa)
                        for y in (int(yy // 2) * 2, int(yy // 2) * 2 + 1):
                            if m[x, y]:
                                px[x, y] = tuple(line) + (255,)
        return deck_outlined(im, a)
    post.by_angle = True
    return post


def arm_merlons(im, a):
    """A brick wall's arm seen (nearly) end-on: a strip of each merlon's face shows above the next one, only a
    pixel or two of the same colour as the wall's top round it, and the halving to 2x2 blocks lost it (the wall
    looked bare). It is drawn anew here, one block high, in the wall's dark colour like the gaps from other sides."""
    if off_end_on(a) > 2:
        return im
    vw = V16.View(1, im.size[1] - A.TH, im.size, a * 2.0 * math.pi / V16.ANGLES)
    toward = 1 if vw.depth(1.0, 0.5) > vw.depth(0.0, 0.5) else -1
    px = im.load()
    r, z = GW.MERLON_R, GW.WALL_H + GW.MERLON_H
    for u in (0.5, 0.74, 0.98):                     # (the post's own, half under this arm, and the arm's)
        p, q = vw.p(u + toward * r, 0.5 - r, z), vw.p(u + toward * r, 0.5 + r, z)
        y = int((p[1] + q[1]) // 4) * 2
        for x in range(im.size[0]):
            if min(p[0], q[0]) <= x // 2 * 2 + 1 <= max(p[0], q[0]):
                for yy in (y, y + 1):
                    if px[x, yy][3] == 255 or u == 0.5 and toward == 1:      # (on the post's picture, under this one)
                        px[x, yy] = tuple(A.WALL_D) + (255,)
    return im


arm_merlons.by_angle = True


def walls(civ):
    root = f"civs/{civ}/" if civ else ""
    kinds = GW.BRICK_KINDS if civ else GW.KINDS
    count = 0
    for kind in kinds:
        for st in range(3):
            for m in range(16):
                img = render(lambda: GW.wall_piece(kind, m, st), False, 5 + m, worn=False)
                save_same(A.pixelate(img), f"{root}buildings/walls/{kind}_{st}_{m}.png")
                count += 1
        if "gate" in kind:
            for st in range(3):
                for ax in range(2):
                    img = render(lambda: GW.gate_wide(kind, ax, st), False, 7 + ax, worn=False)
                    save_same(A.pixelate(img), f"{root}buildings/walls/{kind}_wide_{st}_{ax}.png")
                    count += 1
    # parts for any view angle: a wall piece is its post plus an arm toward each neighbour; a gate is
    # one picture centred on its middle (gen_walls.wall_part / gate_centred)
    for kind in kinds:
        for st in range(3):
            L.ST["worn_ok"] = False
            if "gate" in kind:
                count += four_views(lambda: GW.gate_centred(kind, st), f"{root}buildings/walls/{kind}_wide_{st}_c")
            else:
                count += four_views(lambda: GW.wall_part(kind, "post", st), f"{root}buildings/walls/{kind}_{st}_post")
                count += four_views(lambda: GW.wall_part(kind, "arm", st), f"{root}buildings/walls/{kind}_{st}_arm",
                                    arm_merlons if kind == "brick_wall" and st == 2 else None)
    if not civ:
        def tower_post(im):
            GW._outline(im)
            return A.tower_big(im)
        for st in range(3):
            L.ST["worn_ok"] = False
            count += four_views(lambda: GW.wood_tower(st), f"buildings/wood_tower_{st}", tower_post)
            count += four_views(lambda: GR.outpost(st), f"buildings/outpost_{st}")
        # bridges: each piece runs along x (the game turns it for pieces along y)
        def outlined(im):
            GW._outline(im)
            return im
        for st in range(3):
            for gated in (False, True):
                name = "gate_bridge" if gated else "bridge"
                count += four_views(lambda: GB.deck3d(st, gated), f"buildings/bridges/{name}_{st}", deck_post(st, gated))
        for end in ("a", "b"):
            for op in (False, True):
                count += four_views(lambda: GB.gate_end3d(end, op), f"buildings/bridges/gate_bridge_end_{end}_{'open' if op else 'closed'}", outlined)
        # the old ruins lying about the map
        for kind in GR.RUINS:
            GR.rng.seed(sum(map(ord, kind)) * 7)
            count += four_views(lambda: GR.ruin(kind), f"buildings/ruins/ruin_{kind}")
    return count


def hand_drawn(civ):
    table = H.CIV_KINDS.get(civ) if civ else H.KINDS
    if not table:
        return 0
    folder = f"civs/{civ}/buildings" if civ else "buildings"
    for k, fn in table.items():
        save_same(fn(False), f"{folder}/{k}_2.png")
        save_same(fn(True), f"{folder}/{k}_2_turned.png")
    return 2 * len(table)


def main():
    styles = sys.argv[1:] or ["base"] + list(GC.CIVS)
    L.install()
    for s in styles:
        civ = "" if s == "base" else s
        t0 = time.time()
        set_style(civ)
        n = buildings(civ) + walls(civ)
        set_style("")
        print(f"{s}: {n} images in {time.time() - t0:.0f} s", flush=True)
    L.uninstall()
    set_style("")
    import gen_stone_houses          # the Stone Housing upgrade's houses, made from the new house art
    gen_stone_houses.main()
    import gen_farms                 # the fields' parts for a turned view
    gen_farms.parts()
    import prune_civ_dupes           # civ copies identical to the standard picture only take up space
    prune_civ_dupes.main()


if __name__ == "__main__":
    main()
