"""The Slaver (lobby's hidden Slavery rule): the axeman's picture with the bronze helmet, armour and axe
swapped for dark leather (a cudgel and a leather cap) and a dark red kilt. Also its icon."""
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SPR = os.path.join(HERE, "..", "..", "mods", "core", "sprites")
SWAP = {(196, 138, 60): (78, 54, 38), (140, 92, 36): (52, 36, 26),       # bronze -> dark leather
        (176, 124, 82): (124, 56, 42), (140, 99, 65): (92, 40, 30)}       # kilt -> dark red


def recolor(img, tol=0):
    img = img.convert("RGBA")
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            for k, v in SWAP.items():
                if abs(r - k[0]) + abs(g - k[1]) + abs(b - k[2]) <= tol:
                    px[x, y] = v + (a,)
                    break
    return img


def main():
    recolor(Image.open(os.path.join(SPR, "units", "axeman.png"))).save(os.path.join(SPR, "units", "slaver.png"))
    recolor(Image.open(os.path.join(SPR, "icons", "unit_axeman.png")), 40).save(os.path.join(SPR, "icons", "unit_slaver.png"))


if __name__ == "__main__":
    main()
