"""Small pictures for the selection panel (scripts/ui/hud_selection.gd), one art pixel a pixel, shown at 2x:
  stat_*.png   what a unit or building can do: attack, range, armour, speed, load, room, soil, count
  mark_*.png   marks in the corner of a tablet: locked, cancel
  cmd_back.png, cmd_out.png   "back to the other buildings" and "everyone out", 4x, as big as the other command icons
Run: python3 tools/art/gen_stat_icons.py
"""
import os
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites", "icons")
OUT = (30, 21, 17, 255)
COL = {
    "b": (222, 170, 84), "B": (158, 108, 46), "h": (250, 224, 150),        # bronze
    "w": (176, 126, 74), "W": (112, 74, 42),                               # wood, leather
    "s": (226, 216, 196), "S": (160, 148, 132),                            # stone, bone, linen
    "r": (206, 74, 52), "R": (138, 40, 32),                                # red paint
    "g": (142, 176, 78), "G": (88, 118, 48),                               # green
    "e": (122, 84, 54), "E": (82, 54, 36),                                 # earth
    "k": (214, 156, 112), "d": (64, 44, 32),                               # skin, dark
}
PICS = {
    # a leaf-shaped bronze sword, point up
    "stat_attack": """
.......hh
......hbB
.....hbB.
....hbB..
W..hbB...
wWhbB....
.wWB.....
.wwW.....
w..wW....""",
    # an arrow over a bow's curve
    "stat_range": """
...wwW...
..s..wW..
.s....wW.
s......w.
SSSSSSShh
s......w.
.s....wW.
..s..wW..
...wwW...""",
    # a round-shouldered shield with a boss
    "stat_armor": """
.bbbbbbb.
bhrrrrrBB
brrrhrrRB
brrhbhrRB
brrrhrrRB
brrrrrrRB
.brrrrRB.
..brrRB..
...bBB...""",
    # a sandal with a strap
    "stat_speed": """
.........
..ww.....
.w..w....
.w...w...
.wW.wWw..
.wkWkkwW.
.wkkkkkwW
.wwwwwwww
.WWWWWWWW""",
    # a carrying basket
    "stat_carry": """
...www...
..w...w..
.w.....w.
wwwwwwwww
WwWwWwWwW
wWwWwWwWw
WwWwWwWwW
.wWwWwWw.
..WWWWW..""",
    # two heads side by side
    "stat_people": """
..dd.....
.dkkd.dd.
.dkkddkkd
..kk.dkkd
.ssss.kk.
ssssSbbbb
ssssSbbbB
ssssSbbbB
sssSSbbBB""",
    # a sprout in dark earth
    "stat_soil": """
.gg...gg.
gGGg.gGGg
.gGGgGGg.
..gGgGg..
....g....
....G....
eeeeGeeee
EeEeeeEeE
.EEEEEEE.""",
    # stones in a heap: how many pieces
    "stat_count": """
.........
...sss...
..sssSS..
..ssSSS..
.sss.sss.
sssSSssSS
sssSSssSS
ssSSSsSSS
.SSS.SSS.""",
    "mark_locked": """
..bbb..
.b...B.
.b...B.
hbbbbbB
bbbdbbB
bbbdbbB
.BBBBB.""",
    "mark_cancel": """
r...r
rr.rr
.rrr.
rr.rR
R...R""",
}
BIG = {
    "cmd_back": """
............
....b.......
...bb.......
..hbb.......
.hbbbbbbbb..
hbbbbbbbbbB.
.bbbbbbbbbB.
..bbbBBBBbB.
...bb....bB.
....B....bB.
.........bB.
.........BB.""",
    # a doorway with an arrow leading out of it
    "cmd_out": """
sssssss.....
sSSSSSs.....
sSddddS.....
sSdddd..b...
sSdddd..bb..
sSdhbbbbbbb.
sSdbbbbbbbbB
sSdBBBBBbbB.
sSdddd..bB..
sSdddd..B...
sSddddS.....
sSddddS.....""",
}


def picture(text, scale=1):
    rows = text.strip("\n").split("\n")
    w, h = max(len(r) for r in rows), len(rows)
    img = Image.new("RGBA", (w + 2, h + 2), (0, 0, 0, 0))
    solid = {(x, y): COL[c] for y, r in enumerate(rows) for x, c in enumerate(r) if c != "."}
    for (x, y) in solid:
        for dx, dy in ((0, 0), (2, 0), (0, 2), (2, 2), (1, 0), (0, 1), (2, 1), (1, 2)) if scale == 1 else ((1, 0), (0, 1), (2, 1), (1, 2)):
            img.putpixel((x + dx, y + dy), OUT)
    for (x, y), c in solid.items():
        img.putpixel((x + 1, y + 1), c + (255,))
    return img.resize((img.width * scale, img.height * scale), Image.NEAREST)


if __name__ == "__main__":
    for name, text in PICS.items():
        picture(text).save(os.path.join(ROOT, name + ".png"))
    for name, text in BIG.items():
        picture(text, 4).save(os.path.join(ROOT, name + ".png"))
    print("stat icons done")
