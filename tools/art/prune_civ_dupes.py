"""Removes a civilization's copy of a picture when it is byte-for-byte the standard one.

The game looks for sprites/civs/<civ>/x/y.png and falls back to sprites/x/y.png (Mods.civ_sprite), so an
identical copy only takes up space (27 MB of them before this existed). A picture and its _turn sheet
(all its angles) go together: both are removed only when both match, so a kept picture always has its sheet.
gen_buildings_all.py and gen_stone_houses.py run this at the end; safe to run at any time.
"""
import filecmp
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SPR = os.path.join(HERE, "..", "..", "mods", "core", "sprites")


def main():
    n = 0
    size = 0
    civs = os.path.join(SPR, "civs")
    for civ in sorted(os.listdir(civs)):
        for folder, _dirs, files in os.walk(os.path.join(civs, civ)):
            rel = os.path.relpath(folder, os.path.join(civs, civ))
            for f in sorted(files):
                if not f.endswith(".png") or f.endswith("_turn.png"):
                    continue
                group = [f, f[:-4] + "_turn.png"]
                mine = [os.path.join(folder, g) for g in group if os.path.exists(os.path.join(folder, g))]
                base = [os.path.join(SPR, rel, os.path.basename(m)) for m in mine]
                if len(mine) == 0 or os.path.exists(os.path.join(SPR, rel, group[1])) != (len(mine) == 2):
                    continue
                if all(os.path.exists(b) and filecmp.cmp(m, b, shallow=False) for m, b in zip(mine, base)):
                    for m in mine:
                        size += os.path.getsize(m)
                        os.remove(m)
                        if os.path.exists(m + ".import"):
                            os.remove(m + ".import")
                        n += 1
    print(f"civ copies identical to the standard picture removed: {n} files, {size / 1e6:.1f} MB", file=sys.stderr)


if __name__ == "__main__":
    main()
