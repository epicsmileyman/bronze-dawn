"""Stone houses: each civilization's house redrawn in grey stone (the Stone Housing upgrade).

Made from the house pictures (base + every civ, stages 0-2, and the _turn sheets of all angles): walls and
roofs become speckled grey stone (each 2x2 art block a slightly different shade), while team colour
(magenta), red tile roofs, outlines and dark doorways stay as they are. gen_buildings_all.py runs this
at the end, so run that (or this alone, after it) whenever the houses change.
"""
import colorsys
import functools
import os
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SPR = os.path.join(HERE, "..", "..", "mods", "core", "sprites")
STONE = (0.09, 0.07)          # hue (a warm grey), saturation


def _keep(r, g, b):
    if r > 200 and b > 200 and g < 90:
        return True            # team colour
    h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
    if v < 0.22:
        return True            # outlines, doorways
    if (h < 0.045 or h > 0.94) and s > 0.45:
        return True            # red tile roofs
    if 0.2 < h < 0.45 and s > 0.3:
        return True            # plants
    if 0.55 < h < 0.72 and s > 0.4:
        return True            # painted blue trim
    return False


@functools.lru_cache(maxsize=None)
def _shade(r, g, b, n):
    """One colour's stone grey, in shade n (0-6)."""
    if _keep(r, g, b):
        return r, g, b
    _, _, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
    # a little darker and flatter than the plaster, each block its own shade
    v2 = min(1.0, max(0.0, 0.08 + v * 0.66 + (n - 3) * 0.013))
    rr, gg, bb = colorsys.hsv_to_rgb(STONE[0], STONE[1], v2)
    return round(rr * 255), round(gg * 255), round(bb * 255)


def stone(img: Image.Image, block: int) -> Image.Image:
    img = img.convert("RGBA")
    px = img.load()
    w, h = img.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a:
                n = (((x // block) * 73856093) ^ ((y // block) * 19349663)) % 7
                px[x, y] = _shade(r, g, b, n) + (a,)
    return img


def main():
    roots = [""] + [f"civs/{c}/" for c in sorted(os.listdir(os.path.join(SPR, "civs")))]
    n = 0
    for root in roots:
        folder = os.path.join(SPR, root, "buildings")
        for st in range(3):
            for suffix, block in (("", 2), ("_turn", 1)):
                src = os.path.join(folder, f"house_{st}{suffix}.png")
                if not os.path.exists(src):
                    continue
                stone(Image.open(src), block).save(os.path.join(folder, f"stone_house_{st}{suffix}.png"))
                n += 1
    print(f"stone houses: {n} images", file=sys.stderr)


if __name__ == "__main__":
    main()
