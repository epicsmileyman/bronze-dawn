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

import angles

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


def stone(img: Image.Image, block: int, dx=0, dy=0) -> Image.Image:
    """The picture in stone; dx, dy (blocks) shift the pattern of light and dark blocks."""
    img = img.convert("RGBA")
    px = img.load()
    w, h = img.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a:
                n = (((x // block + dx) * 73856093) ^ ((y // block + dy) * 19349663)) % 7
                px[x, y] = _shade(r, g, b, n) + (a,)
    return img


def stone_sheet(img):
    """A sheet of angles in stone. The blocks' pattern hangs on where a picture lies on the sheet; each two
    neighbouring angles share one (the one they had when there were 128), so it changes no more often."""
    cols = angles.SHEET_COLS
    w, h = img.width // cols, img.height // angles.SHEET_ROWS
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    for a in range(angles.ANGLES):
        x, y = a % cols * w, a // cols * h
        k = a * 128 // angles.ANGLES
        out.paste(stone(img.crop((x, y, x + w, y + h)), 1, k % 16 * w, k // 16 * h), (x, y))
    return out


def main():
    roots = [""] + [f"civs/{c}/" for c in sorted(os.listdir(os.path.join(SPR, "civs")))]
    n = 0
    for root in roots:
        folder = os.path.join(SPR, root, "buildings")
        for st in range(3):
            for suffix in ("", "_turn"):
                src = os.path.join(folder, f"house_{st}{suffix}.png")
                if not os.path.exists(src):
                    continue
                img = Image.open(src)
                (stone_sheet(img) if suffix else stone(img, 2)).save(os.path.join(folder, f"stone_house_{st}{suffix}.png"))
                n += 1
    print(f"stone houses: {n} images", file=sys.stderr)


if __name__ == "__main__":
    main()
