"""How many angles every turning picture is drawn from, and how they lie on their sheet. The one place that
says so: views16.py, gen_buildings_all.py and gen_farms.py take it from here. The game's side of the same
numbers is VIEW_ANGLES (scripts/game/game_base.gd) and Mods.SHEET_COLS / SHEET_ROWS (scripts/autoload/mods.gd).

<name>.png is angle 0 at full size; <name>_turn.png is the sheet: angle a at column a % SHEET_COLS, row
a // SHEET_COLS, each at half size (the art is made of 2x2 pixel blocks, so each block is kept once and the
game draws the sheet twice as big).

Run alone it checks that every sheet on disk has this layout (exit code 1 if one is missing or was made with
another number of angles; needs nothing but Python):   python3 tools/art/angles.py
"""
import os
import struct
import sys

ANGLES = 256         # pictures per full turn, 1.4 degrees apart (the game picks the nearest); a multiple of 8
SHEET_COLS = 16
SHEET_ROWS = ANGLES // SHEET_COLS
MAX_SIDE = 4096      # older graphics cards load no picture wider or higher than this

SPR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites")


def degrees(a):
    return a * 360.0 / ANGLES


def half(size):
    return (size[0] + 1) // 2, (size[1] + 1) // 2


def sheet(frames):
    """All angles' full-size pictures (in order) as one sheet of half-size ones."""
    from PIL import Image
    assert len(frames) == ANGLES, f"{len(frames)} pictures for {ANGLES} angles"
    w, h = half(frames[0].size)
    out = Image.new("RGBA", (w * SHEET_COLS, h * SHEET_ROWS), (0, 0, 0, 0))
    assert max(out.size) <= MAX_SIDE, f"sheet of {out.size}: too big for older graphics cards, use more columns"
    for a, f in enumerate(frames):
        out.paste(f.resize((w, h), Image.NEAREST), (a % SHEET_COLS * w, a // SHEET_COLS * h))
    return out


def _png_size(path):
    with open(path, "rb") as f:
        return struct.unpack(">II", f.read(24)[16:24])


def check():
    """The sheets that don't fit their <name>.png and this layout, and how many there are in all."""
    bad, n = [], 0
    for folder, _dirs, files in os.walk(SPR):
        for f in files:
            if f.endswith("_turn.png"):
                n += 1
                one = os.path.join(folder, f[:-len("_turn.png")] + ".png")
                w, h = half(_png_size(one)) if os.path.exists(one) else (0, 0)
                if _png_size(os.path.join(folder, f)) != (w * SHEET_COLS, h * SHEET_ROWS):
                    bad.append(os.path.relpath(os.path.join(folder, f), SPR))
    return bad, n


if __name__ == "__main__":
    wrong, total = check()
    if wrong or total == 0:
        print(f"angle sheets: {len(wrong)} of {total} are not {ANGLES} angles, {SHEET_COLS} x {SHEET_ROWS}"
              + (f" (such as {wrong[0]})" if wrong else ""), file=sys.stderr)
        sys.exit(1)
    print(f"angle sheets: {total}, all {ANGLES} angles, {SHEET_COLS} x {SHEET_ROWS}")
