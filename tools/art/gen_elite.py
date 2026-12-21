#!/usr/bin/env python3
"""Elite (tier 2) versions of the four soldier sprites, for every civilization, plus their icons and the
upgrade icons. Made from the existing art: a bronze helmet with a crest in team colour (magenta gets
recoloured at load), bronze armour over light cloth, and two gold chevrons on the icons.
Usage: python3 tools/art/gen_elite.py [project_root]"""
import colorsys
import os
import sys

from PIL import Image, ImageDraw

root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "..")
spr = os.path.join(root, "mods", "core", "sprites")
UNITS = ["spearman", "axeman", "archer", "slinger"]
FW, FH = 28, 36              # one animation frame; the art is drawn in 2x2 blocks
TEAM = (232, 0, 232)         # magenta: becomes the player's colour in game
BRONZE_HI = (246, 196, 96)
BRONZE = (214, 148, 58)
BRONZE_DK = (122, 74, 28)
SCALE_A = (206, 142, 58)
SCALE_B = (172, 110, 40)


def is_team(c):
    r, g, b, a = c
    return a > 0 and g < 64 and r > 76 and abs(r - b) < 40


def elite_frame(fr, walking=False):
    fr = fr.copy()
    px = fr.load()
    # head: the top 6 rows of the figure, between x 6 and 17 (weapons sit further right)
    top = None
    for y in range(FH):
        if any(px[x, y][3] > 0 for x in range(6, 18)):
            top = y
            break
    if top is None:
        return fr
    # helmet: rows top+2..top+5 bronze (rim darker), keeping the shape that's there
    # (walking, the figure stands a block higher and its head's top outline is off the picture: one row
    # of helmet under the crest, or the rim would cover the eyes)
    for y in range(top + 2, min(FH, top + (4 if walking else 6))):
        xs = [x for x in range(6, 18) if px[x, y][3] > 0]
        if not xs:
            continue
        for x in xs:
            rim = y >= top + 4 or x in (xs[0], xs[0] + 1, xs[-1], xs[-1] - 1)
            hi = y < top + 4 and x in (xs[0] + 2, xs[0] + 3)
            px[x, y] = (BRONZE_DK if rim else BRONZE_HI if hi else BRONZE) + (255,)
    # crest: a wide arc in team colour on the top two rows, dark tips at the ends
    for y in (top, top + 1):
        for x in range(8, 18):
            tip = x in (8, 9, 16, 17)
            px[x, y] = ((150, 0, 150) if tip else TEAM) + (255,)
    # armour: light, greyish cloth on the body becomes bronze scales (rows alternate)
    for y in range(top + 10, min(FH, top + 26)):
        for x in range(FW):
            c = px[x, y]
            if c[3] == 0 or is_team(c):
                continue
            h, l, s = colorsys.rgb_to_hls(c[0] / 255, c[1] / 255, c[2] / 255)
            if l > 0.66 and s < 0.55:
                px[x, y] = (SCALE_A if (y // 2) % 2 == 0 else SCALE_B) + (255,)
    return fr


def elite_sheet(path, out):
    im = Image.open(path).convert("RGBA")
    o = Image.new("RGBA", im.size, (0, 0, 0, 0))
    for i in range(im.size[0] // FW):
        o.paste(elite_frame(im.crop((i * FW, 0, (i + 1) * FW, FH)), i in (1, 2)), (i * FW, 0))
    o.save(out)


def chevrons(im, x, y, scale=1):
    """Two gold chevrons (the tier-2 mark) with a dark outline, top-left corner at x,y."""
    d = ImageDraw.Draw(im)
    for k in range(2):
        yy = y + k * 7 * scale
        pts = [(x, yy + 6 * scale), (x + 7 * scale, yy), (x + 14 * scale, yy + 6 * scale)]
        d.line(pts, fill=(60, 34, 10, 255), width=5 * scale, joint="curve")
        d.line(pts, fill=(250, 200, 70, 255), width=3 * scale, joint="curve")
    return im


def main():
    made = 0
    dirs = [os.path.join(spr, "units")]
    civ_root = os.path.join(spr, "civs")
    for c in sorted(os.listdir(civ_root)):
        d = os.path.join(civ_root, c, "units")
        if os.path.isdir(d):
            dirs.append(d)
    for d in dirs:
        for u in UNITS:
            p = os.path.join(d, u + ".png")
            if os.path.exists(p):
                elite_sheet(p, os.path.join(d, "elite_%s.png" % u))
                made += 1
    for u in UNITS:
        icon = Image.open(os.path.join(spr, "icons", "unit_%s.png" % u)).convert("RGBA")
        chevrons(icon.copy(), 38, 4).save(os.path.join(spr, "icons", "unit_elite_%s.png" % u))
        # the upgrade's icon: the soldier with a big up-arrow of chevrons
        t = icon.copy()
        d = ImageDraw.Draw(t)
        d.rectangle((0, 0, 55, 55), outline=(250, 200, 70, 255), width=2)
        chevrons(t, 36, 3)
        t.save(os.path.join(spr, "icons", "tech_elite_%s.png" % u))
        made += 2
    print("elite art: %d files" % made)


main()
