"""Take the flat tan base ("pad", colour 190,160,116) out of every building picture, so buildings stand
straight on the ground: the natural ground draws worn, packed dirt round them that blends into the land.
Only pixels of exactly that colour inside the footprint diamond are cleared (nothing above it uses it).
Fields are left alone (they have their own look). Run after the art generators:
    python3 tools/art/clear_pads.py
"""
import glob, os
from PIL import Image

PAD = (190, 160, 116)
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..", "mods", "core", "sprites")

n_files = n_px = 0
for f in sorted(glob.glob(os.path.join(ROOT, "buildings", "*.png")) + glob.glob(os.path.join(ROOT, "civs", "*", "buildings", "*.png"))):
    if "farm" in os.path.basename(f):
        continue
    im = Image.open(f).convert("RGBA")
    w, h = im.size
    px = im.load()
    changed = 0
    for y in range(h):
        for x in range(w):
            p = px[x, y]
            if p[3] > 0 and p[:3] == PAD and y >= (h - 1) - w / 2 + abs(x - w / 2) / 2 - 1:
                px[x, y] = (0, 0, 0, 0)
                changed += 1
    if changed:
        im.save(f)
        n_files += 1
        n_px += changed
print("cleared the base from %d pictures (%d pixels)" % (n_files, n_px))
