"""Buildings and people in each civilization's own style.

The Wanderers keep the default art. Each civilization gets its own copies under
mods/core/sprites/civs/<civ>/ (same file names as the default art); the game uses them
for a player once they've founded that civilization. Magenta parts still become the
player's colour (banners, shields, sashes, collars, fringes, plumes).

Run: python3 tools/art/gen_civs.py
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_art as A
import civ_buildings as CB
from PIL import Image

DEFAULTS = {k: getattr(A, k) for k in ("WALL_L", "WALL", "WALL_D", "ROOF", "ROOF_D", "CLOTH", "CLOTH_D",
                                       "HAIR", "SKIN", "SKIN_D")}

CIVS = {
    # Wanderers: a nomad camp - goat-hair tents, hide huts, a lookout on poles, standing stones
    # (their people keep the default look)
    "wanderers": {"pal": {}, "style": {"market_wall": "none", "AWNING": ((150, 110, 70), (210, 180, 130)), "_people_default": True}, "people": False},
    # Egypt: whitewashed limestone, painted cornices, obelisks and a pyramid;
    # white linen kilts, bare chests, broad collars, striped nemes headcloths
    "egyptians": {
        "pal": {"WALL_L": (242, 234, 212), "WALL": (226, 214, 186), "WALL_D": (186, 170, 140),
                "ROOF": (236, 226, 200), "ROOF_D": (204, 190, 160),
                "CLOTH": (248, 244, 232), "CLOTH_D": (214, 206, 186), "HAIR": (22, 16, 12),
                "SKIN": (178, 112, 68), "SKIN_D": (136, 80, 46)},
        "style": {"cornice": True, "obelisk": True, "temple": "pyramid", "AWNING": ((46, 90, 170), (248, 244, 232)), "bare_chest": True,
                  "accent": "collar", "helmet": "headcloth", "leader_cap": "nemes",
                  "NEMES": ((44, 78, 160), (232, 192, 84)), "LEADER_CLOTH": (250, 246, 236)},
    },
    # Babylon: sun-dried mud brick, bands of blue glazed brick with yellow rosettes, a ziggurat;
    # long wrapped robes with fringed hems, beards, round caps
    "babylonians": {
        "pal": {"WALL_L": (220, 176, 124), "WALL": (196, 150, 100), "WALL_D": (156, 112, 72),
                "ROOF": (210, 168, 116), "ROOF_D": (178, 136, 90),
                "CLOTH": (196, 150, 96), "CLOTH_D": (156, 114, 70), "HAIR": (30, 20, 16),
                "SKIN": (196, 138, 90), "SKIN_D": (152, 100, 62)},
        "style": {"glaze": True, "panels": True, "temple": "ziggurat", "market_wall": "glaze", "robe": True, "accent": "fringe", "beard": "short",
                  "cap": "round", "CAP": (90, 60, 110), "helmet": "dome", "leader_cap": "round",
                  "LEADER_CLOTH": (238, 0, 238), "SOLDIER_CLOTH": (170, 120, 80)},
    },
    # Assyria: grey-brown brick on carved stone slabs, battlements on everything;
    # long robes with a shawl and fringe, long square beards, conical helmets, the royal tiara
    "assyrians": {
        "pal": {"WALL_L": (196, 184, 162), "WALL": (170, 156, 134), "WALL_D": (126, 112, 94),
                "ROOF": (184, 172, 150), "ROOF_D": (152, 140, 120),
                "CLOTH": (214, 200, 168), "CLOTH_D": (172, 158, 128), "HAIR": (26, 18, 14),
                "SKIN": (200, 140, 92), "SKIN_D": (156, 102, 64)},
        "style": {"orthostat": True, "panels": True, "crenels_all": True, "AWNING": ((176, 60, 48), (230, 222, 200)), "temple": "ziggurat", "robe": True, "accent": "shawl",
                  "beard": "square", "helmet": "pointed", "leader_cap": "tiara", "CAP": (236, 230, 214),
                  "LEADER_CLOTH": (226, 214, 186), "SOLDIER_CLOTH": (150, 120, 92)},
    },
    # Hatti: dressed-stone lower walls with mud brick and timber above, a pillared stone temple hall;
    # short wool tunics, long braided hair, tall pointed caps, crested helmets
    "hittites": {
        "pal": {"WALL_L": (226, 200, 156), "WALL": (204, 176, 132), "WALL_D": (160, 132, 94),
                "ROOF": (214, 188, 146), "ROOF_D": (180, 152, 112),
                "CLOTH": (168, 74, 60), "CLOTH_D": (126, 52, 42), "HAIR": (40, 26, 18),
                "SKIN": (210, 152, 104), "SKIN_D": (164, 112, 74)},
        "style": {"stone_base": True, "temple": "hall", "market_wall": "stone", "AWNING": ((120, 64, 52), (226, 210, 170)), "accent": "sash", "braid": True,
                  "cap": "pointed", "CAP": (226, 220, 200), "helmet": "crested", "leader_cap": "pointed",
                  "LEADER_CLOTH": (232, 226, 206), "SOLDIER_CLOTH": (120, 64, 52)},
    },
    # Rome: white travertine and marble, red terracotta tiles, columns and pediments;
    # red wool tunics, crested legionary helmets, a white toga for the leader
    "romans": {
        "pal": {"WALL_L": (244, 238, 222), "WALL": (230, 222, 202), "WALL_D": (196, 184, 160),
                "ROOF": (184, 80, 52), "ROOF_D": (142, 58, 38),
                "CLOTH": (172, 44, 38), "CLOTH_D": (130, 30, 26), "HAIR": (46, 30, 20),
                "SKIN": (214, 160, 116), "SKIN_D": (170, 120, 82)},
        "style": {"AWNING": ((172, 44, 38), (244, 238, 222)), "accent": "sash", "helmet": "crested",
                  "LEADER_CLOTH": (246, 242, 230), "SOLDIER_CLOTH": (172, 44, 38)},
    },
}

UNITS = ["villager", "spearman", "archer", "axeman", "slinger", "hero", "leader", "scout"]


def make(civ, cfg):
    for k, v in DEFAULTS.items():
        setattr(A, k, v)
    for k, v in cfg["pal"].items():
        setattr(A, k, v)
    A.STYLE = cfg["style"]
    A.rng = random.Random(hash(civ) & 0xffff)
    root = f"civs/{civ}/"
    for kind, (n, h) in list(A.BUILDINGS.items()) + [("market", (3, 44)), ("kiln", (2, 50))]:
        if kind == "farm":
            continue      # fields look the same everywhere (their colour shows the soil)
        for st in range(3):
            img = CB.build(civ, kind, n, h, st) or A.building(kind, n, h, st)
            if kind == "tower":
                img = A.tower_big(img)
            A.save(A.pixelate(img), f"{root}buildings/{kind}_{st}.png")
    import gen_walls
    gen_walls.make(root, kinds=gen_walls.BRICK_KINDS, towers=False, icons=False)
    if not cfg.get("people", True):
        return
    A.UW, A.UH = A.SW * A.PX, A.SH * A.PX
    UW, UH = A.UW, A.UH
    for kind in UNITS:
        rows = 1 + (len(A.ACTIONS) if kind == "villager" else 0)
        sheet = Image.new("RGBA", (UW * 5, UH * rows), (0, 0, 0, 0))
        for f in range(5):
            sheet.paste(A.unit_small(kind, f).resize((UW, UH), Image.NEAREST), (f * UW, 0))
        if kind == "villager":
            for r, act in enumerate(A.ACTIONS):
                for f in range(4):
                    sheet.paste(A.villager_action(act, f).resize((UW, UH), Image.NEAREST), (f * UW, (r + 1) * UH))
        A.save(sheet, f"{root}units/{kind}.png")


if __name__ == "__main__":
    only = sys.argv[1:]          # e.g. python3 tools/art/gen_civs.py romans   (just that one)
    for civ, cfg in CIVS.items():
        if only and civ not in only:
            continue
        make(civ, cfg)
        print("made", civ)
    # leave gen_art as it was
    for k, v in DEFAULTS.items():
        setattr(A, k, v)
    A.STYLE = {}
