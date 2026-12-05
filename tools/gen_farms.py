"""Farm fields for each soil quality: pale and sparse on poor soil, dark and lush on rich soil.
Run: python3 tools/gen_farms.py  -> mods/core/sprites/buildings/farm_soil<0-4>.png (and farm_soil<0-4>_1.png while building)
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_art as A
from PIL import Image

SOILS = [
    # field          furrow          crop            crop highlight  density
    ((198, 172, 122), (172, 146, 100), (170, 164, 78), (204, 194, 104), 3),   # poor: dusty, a few dry stalks
    ((178, 140, 94), (150, 114, 76), (140, 158, 66), (180, 190, 88), 2),      # thin
    ((150, 112, 70), (120, 86, 54), A.GREEN, A.GREEN_L, 1),                    # average (the old look)
    ((116, 82, 52), (90, 60, 38), (92, 150, 56), (132, 186, 72), 1),          # good: dark loam
    ((84, 56, 38), (60, 38, 26), (70, 140, 52), (112, 182, 70), 1),           # rich: black earth, lush crops
]

if __name__ == "__main__":
    n, h = A.BUILDINGS["farm"]
    sheet = Image.new("RGBA", (5 * 140, 90), (196, 178, 112, 255))
    for i, soil in enumerate(SOILS):
        A.FARM_SOIL = soil
        full = A.pixelate(A.building("farm", n, h, 2))
        A.save(full, f"buildings/farm_soil{i}.png")
        A.save(A.pixelate(A.building("farm", n, h, 1)), f"buildings/farm_soil{i}_1.png")
        sheet.alpha_composite(full, (i * 140, 5))
    sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST).save("/tmp/farm_soils.png")
    print("done")
