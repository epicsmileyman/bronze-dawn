"""Roman look for the interface: Pompeian-red panels with gold trim, white marble buttons, vellum
tooltips, an egg-and-dart band, a laurel wreath ornament, gold coin slider.

Writes the same files (same sizes) that tools/art/gen_art.py's make_ui() writes, so every layout stays
as it is; run this after gen_art.py.   python3 tools/art/gen_roman_ui.py
"""
import math
import os
import random
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "mods", "core", "sprites")
PX = 2
random.seed(7)

INK = (34, 12, 10)
RED = (132, 30, 26); RED_D = (98, 20, 18); RED_DD = (64, 14, 12); RED_L = (160, 46, 36)
GOLD = (222, 174, 70); GOLD_L = (252, 224, 140); GOLD_D = (150, 100, 34); GOLD_DD = (100, 62, 22)
MARBLE = (238, 232, 220); MARBLE_L = (252, 250, 244); MARBLE_V = (204, 196, 184); MARBLE_D = (176, 168, 156)
STONE = (150, 144, 136); STONE_D = (112, 106, 100); STONE_V = (130, 124, 118)
VELLUM = (244, 234, 208); VELLUM_D = (226, 212, 180)


def up(img):
    return img.resize((img.width * PX, img.height * PX), Image.NEAREST)


def save(img, rel):
    p = os.path.join(ROOT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    img.save(p)


def a(c, al=255):
    return tuple(c) + (al,)


def rect(px, x0, y0, x1, y1, c):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            px[x, y] = a(c)


def ring(px, x0, y0, x1, y1, c, tl=None, br=None):
    """A 1-pixel frame; tl/br colour the top-left and bottom-right sides for a bevel."""
    for x in range(x0, x1 + 1):
        px[x, y0] = a(tl or c)
        px[x, y1] = a(br or c)
    for y in range(y0, y1 + 1):
        px[x0, y] = a(tl or c)
        px[x1, y] = a(br or c)


def ui_panel():
    """24x24 (texture margin 8 at this scale): dark outline, triple gold moulding, Pompeian red."""
    S = 24
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0)); px = img.load()
    rect(px, 0, 0, S - 1, S - 1, RED)
    # faint fresco texture in the field
    for _ in range(10):      # faint fresco texture in the field (kept sparse: it tiles)
        x, y = random.randint(8, S - 9), random.randint(8, S - 9)
        px[x, y] = a((126, 28, 24))
    ring(px, 0, 0, S - 1, S - 1, INK)
    ring(px, 1, 1, S - 2, S - 2, GOLD, GOLD_L, GOLD_D)
    ring(px, 2, 2, S - 3, S - 3, GOLD_D)
    ring(px, 3, 3, S - 4, S - 4, RED_DD)
    ring(px, 4, 4, S - 5, S - 5, RED_D)
    # a thin inner gold fillet, like a fresco border
    ring(px, 6, 6, S - 7, S - 7, GOLD_D, GOLD, GOLD_DD)
    # little gold rosettes in the corners
    for cx, cy in ((3, 3), (S - 4, 3), (3, S - 4), (S - 4, S - 4)):
        for dx, dy in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)):
            px[cx + dx, cy + dy] = a(GOLD_L if (dx, dy) == (0, 0) else GOLD)
    return img


def egg_and_dart(w=32, h=12, base=RED_D, egg=MARBLE, egg_d=MARBLE_D):
    """The classical moulding: gold rules top and bottom, eggs and darts between (period 8)."""
    img = Image.new("RGBA", (w, h), a(base)); px = img.load()
    for x in range(w):
        px[x, 0] = a(INK); px[x, h - 1] = a(INK)
        px[x, 1] = a(GOLD_L); px[x, h - 2] = a(GOLD_D)
        px[x, 2] = a(GOLD); px[x, h - 3] = a(GOLD)
    for k in range(0, w, 8):
        # egg: an oval in a gold cup
        cx, cy = k + 4, h // 2
        for y in range(3, h - 3):
            for x in range(k + 1, k + 8):
                dx = (x + 0.5 - cx) / 2.6
                dy = (y + 0.5 - cy) / 3.2
                d = dx * dx + dy * dy
                if d <= 1.0:
                    px[x, y] = a(egg if d < 0.55 else egg_d)
                elif d <= 1.6:
                    px[x, y] = a(GOLD_D)
        px[cx - 1, cy - 1] = a(MARBLE_L)
        # dart between eggs
        dx = k
        for y in range(4, h - 3):
            px[dx, y] = a(GOLD if y < h - 5 else GOLD_D)
        px[dx, 3] = a(GOLD_L)
    return img


def ui_topbar(w=32, h=12):
    """The top bar: a dark red cornice with a gold edge and a row of small dentils."""
    img = Image.new("RGBA", (w, h), a(RED_DD)); px = img.load()
    for x in range(w):
        px[x, 0] = a(RED_D)
        px[x, h - 1] = a(INK)
        px[x, h - 2] = a(GOLD_D)
        px[x, h - 3] = a(GOLD)
        px[x, h - 4] = a(GOLD_L)
    for x in range(0, w, 4):     # dentils
        for y in (h - 6, h - 5):
            px[x + 1, y] = a(RED_D); px[x + 2, y] = a(RED_D)
    for x in range(w):
        if random.random() < 0.15:
            px[x, random.randint(1, h - 7)] = a(RED_D)
    return img


def marble(px, x0, y0, x1, y1, base, vein, light, seed):
    """Polished stone: plain in the middle (that part of a button gets stretched, so no specks there),
    a light band along the top and a soft shadow along the bottom."""
    rect(px, x0, y0, x1, y1, base)
    for x in range(x0, x1 + 1):
        px[x, y0] = a(light)
        px[x, y1] = a(vein)
    return
    rnd = random.Random(seed)
    # one soft meandering vein (just a shade darker than the stone)
    for v in range(1):
        y = rnd.randint(y0 + 1, y1 - 1)
        for x in range(x0, x1 + 1):
            if rnd.random() < 0.35:
                y = max(y0, min(y1, y + rnd.choice((-1, 1))))
            if rnd.random() < 0.8:
                px[x, y] = a(vein)
    for _ in range((x1 - x0) * (y1 - y0) // 14):
        px[rnd.randint(x0, x1), rnd.randint(y0, y1)] = a(light)


def ui_button(state):
    """16x12: a white marble tablet framed in gold (hover: polished, pressed: pressed in, disabled: grey stone)."""
    W, H = 16, 12
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0)); px = img.load()
    if state == "disabled":
        marble(px, 2, 2, W - 3, H - 3, STONE, (142, 136, 128), (160, 154, 146), 3)
        rim, rim_l, rim_d = STONE_D, (140, 134, 126), (86, 80, 76)
    else:
        base = {"normal": MARBLE, "hover": MARBLE_L, "pressed": MARBLE_D}[state]
        marble(px, 2, 2, W - 3, H - 3, base, (224, 216, 204) if state != "pressed" else (164, 156, 146), MARBLE_L, 5)
        rim, rim_l, rim_d = GOLD, GOLD_L, GOLD_D
        if state == "hover":
            rim, rim_l = GOLD_L, (255, 240, 180)
    ring(px, 0, 0, W - 1, H - 1, INK)
    ring(px, 1, 1, W - 2, H - 2, rim, rim_l, rim_d)
    if state == "pressed":
        for x in range(2, W - 2):
            px[x, 2] = a((140, 132, 122))
    else:
        for x in range(2, W - 2):
            px[x, H - 3] = a(MARBLE_D if state != "disabled" else STONE_D)
    # corners rounded off
    for cx, cy in ((0, 0), (W - 1, 0), (0, H - 1), (W - 1, H - 1)):
        px[cx, cy] = (0, 0, 0, 0)
    return img


def ui_slot():
    """16x16 icon slot: a recessed dark panel in a gold frame."""
    S = 16
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0)); px = img.load()
    rect(px, 0, 0, S - 1, S - 1, RED_DD)
    ring(px, 0, 0, S - 1, S - 1, INK)
    ring(px, 1, 1, S - 2, S - 2, GOLD, GOLD_L, GOLD_D)
    ring(px, 2, 2, S - 3, S - 3, INK, (30, 8, 8), RED_D)
    for cx, cy in ((0, 0), (S - 1, 0), (0, S - 1), (S - 1, S - 1)):
        px[cx, cy] = (0, 0, 0, 0)
    return img


def ui_field():
    """12x12 text field: dark wine inset with a thin gold edge."""
    S = 12
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0)); px = img.load()
    rect(px, 0, 0, S - 1, S - 1, (48, 14, 12))
    ring(px, 0, 0, S - 1, S - 1, GOLD_D, GOLD_DD, GOLD)
    ring(px, 1, 1, S - 2, S - 2, (30, 8, 8), (26, 6, 6), (60, 18, 14))
    return img


def ui_papyrus():
    """16x16 tooltip: pale vellum with a Pompeian-red rule."""
    S = 16
    img = Image.new("RGBA", (S, S), a(VELLUM, 250)); px = img.load()
    for _ in range(18):
        px[random.randint(3, S - 4), random.randint(3, S - 4)] = a(VELLUM_D, 250)
    ring(px, 0, 0, S - 1, S - 1, INK)
    ring(px, 1, 1, S - 2, S - 2, RED, RED_L, RED_D)
    ring(px, 2, 2, S - 3, S - 3, VELLUM_D)
    for cx, cy in ((0, 0), (S - 1, 0), (0, S - 1), (S - 1, S - 1)):
        px[cx, cy] = (0, 0, 0, 0)
    return img


def ui_laurel():
    """56x16 ornament: a gold laurel wreath (two branches meeting under a small medallion)."""
    W, H = 56, 16
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(img); px = img.load()
    cx = W // 2
    for side in (-1, 1):
        # the branch: a gentle arc from the centre outwards
        pts = []
        for i in range(0, 23):
            x = cx + side * (3 + i)
            y = 11 - int(round(4 * math.sin(i / 22 * math.pi * 0.9)))
            pts.append((x, y))
        for (x, y) in pts:
            px[x, y] = a(GOLD_D)
        # leaves in pairs along it
        for j in range(2, 22, 3):
            x, y = pts[j]
            for lx, ly, c in ((0, -1, GOLD), (0, -2, GOLD_L), (side, -2, GOLD), (0, 1, GOLD_D), (side, 2, GOLD_D), (side, 1, GOLD)):
                if 0 <= x + lx < W and 0 <= y + ly < H:
                    px[x + lx, y + ly] = a(c)
        # berries
        for j in (6, 13, 19):
            x, y = pts[j]
            if 0 <= y + 2 < H:
                px[x - side, y + 2] = a(RED_L)
    # medallion
    d.ellipse([cx - 3, 4, cx + 3, 10], fill=a(GOLD), outline=a(GOLD_DD))
    px[cx - 1, 6] = a(GOLD_L)
    px[cx, 7] = a(GOLD_D)
    # a ribbon below
    for x in range(cx - 4, cx + 5):
        px[x, 13] = a(RED)
    px[cx - 5, 14] = a(RED_D); px[cx + 5, 14] = a(RED_D)
    return img


def ui_grabber():
    """6x8: a gold coin (aureus) on its edge."""
    img = Image.new("RGBA", (6, 8), (0, 0, 0, 0)); px = img.load()
    for y in range(8):
        for x in range(6):
            dx = (x + 0.5 - 3) / 3
            dy = (y + 0.5 - 4) / 4
            d = dx * dx + dy * dy
            if d <= 1:
                px[x, y] = a(GOLD_L if d < 0.25 and x < 3 else (GOLD if d < 0.7 else GOLD_D))
    px[0, 4] = a(INK); px[5, 4] = a(INK)
    return img


def ui_bar(col, colL, edge=INK):
    img = Image.new("RGBA", (8, 6), (0, 0, 0, 0)); px = img.load()
    rect(px, 0, 0, 7, 5, col)
    for x in range(8):
        px[x, 0] = a(edge); px[x, 5] = a(edge)
        px[x, 1] = a(colL)
    for y in range(6):
        px[0, y] = a(edge); px[7, y] = a(edge)
    return img


if __name__ == "__main__":
    save(up(ui_panel()), "ui/panel.png")
    save(up(egg_and_dart()), "ui/band.png")
    save(up(ui_topbar()), "ui/topbar.png")
    for st in ["normal", "hover", "pressed", "disabled"]:
        save(up(ui_button(st)), f"ui/button_{st}.png")
    save(up(ui_slot()), "ui/slot.png")
    save(up(ui_field()), "ui/field.png")
    save(up(ui_papyrus()), "ui/papyrus.png")
    save(up(ui_laurel()), "ui/sun.png")
    save(up(ui_grabber()), "ui/grabber.png")
    save(up(ui_bar(GOLD, GOLD_L)), "ui/bar_fill.png")
    save(up(ui_bar((52, 14, 12), (40, 10, 8))), "ui/bar_bg.png")
    # preview sheet
    names = ["panel", "band", "topbar", "button_normal", "button_hover", "button_pressed", "button_disabled",
             "slot", "field", "papyrus", "sun", "grabber", "bar_fill", "bar_bg"]
    sheet = Image.new("RGBA", (640, 220), (60, 60, 60, 255))
    x, y = 6, 6
    for n in names:
        im = Image.open(os.path.join(ROOT, "ui", n + ".png")).convert("RGBA")
        im = im.resize((im.width * 2, im.height * 2), Image.NEAREST)
        if x + im.width > 634:
            x = 6; y += 110
        sheet.paste(im, (x, y), im)
        x += im.width + 8
    sheet.save("/tmp/roman_ui.png")
    print("ok")
