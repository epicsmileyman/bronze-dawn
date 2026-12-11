"""Marble look for the interface: dark brown marble panels (lighter brown and gold veins) with gold trim,
gold-leaf buttons, dark veined-marble icon slots, marble tooltips, an egg-and-dart band, a laurel
wreath ornament, gold coin slider. (Was Pompeian red: tools/art/gen_roman_ui.py in older versions.)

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


# ---- tileable marble: veins from periodic noise, so a panel's middle repeats without seams
CALACATTA = [(100, 71, 50), (90, 63, 44), (81, 56, 39), (112, 82, 58), (134, 102, 74)]   # dark brown marble with lighter veins
VEIN_GOLD = (168, 126, 62)
NERO = [(44, 40, 38), (36, 33, 31), (54, 49, 46), (84, 78, 72), (120, 108, 86)]


def _pnoise(x, y, P, seed, top=2, n=5):
    """Smooth noise that repeats every P pixels both ways (sum of whole-period waves)."""
    rnd = random.Random(seed)
    v = 0.0
    for k in range(n):
        fx, fy = rnd.randint(1, top), rnd.randint(1, top)
        ph1, ph2 = rnd.random() * math.tau, rnd.random() * math.tau
        amp = 1.0 / (1 + k * 0.5)
        v += amp * math.sin(math.tau * (fx * x / P) + ph1) * math.cos(math.tau * (fy * y / P) + ph2)
    return v / 2.0


def marble_tile(P, pal, gold_vein=None, seed=3):
    """P x P pixels of marble that tiles: soft clouds, one flowing dark vein with a soft halo, and a
    thin gold vein crossing it. pal: lightest, base, shade, vein, dark vein."""
    img = Image.new("RGBA", (P, P)); px = img.load()
    for y in range(P):
        for x in range(P):
            cloud = _pnoise(x, y, P, seed + 9, top=2, n=4)
            bend = _pnoise(x, y, P, seed, top=2, n=5) * 2.4
            w = math.sin(math.tau * (x + y) / P + bend)
            bend2 = _pnoise(x, y, P, seed + 21, top=2, n=4) * 2.0
            w2 = math.sin(math.tau * (x - 2 * y) / P + bend2 + 1.0)
            c = pal[1]
            if cloud > 0.35:
                c = pal[0]
            elif cloud < -0.4:
                c = pal[2]
            if abs(w) < 0.07:
                c = pal[4]
            elif abs(w) < 0.16:
                c = pal[3]
            elif abs(w) < 0.3 and c == pal[0]:
                c = pal[1]
            elif abs(w2) < 0.06:
                c = gold_vein if gold_vein else pal[3]
            px[x, y] = a(c)
    return img


def ui_panel():
    """136x136 (texture margin 8 at this scale): dark outline, gold moulding, then white marble whose
    middle 120x120 repeats (the panel style tiles it; big, so the repeat is hard to spot)."""
    S, F = 72, 8
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0)); px = img.load()
    tile = marble_tile(S - 2 * F, CALACATTA, VEIN_GOLD, seed=5)
    # marble under everything (the frame strips take the edge of the same stone)
    for y in range(S):
        for x in range(S):
            px[x, y] = tile.getpixel(((x - F) % (S - 2 * F), (y - F) % (S - 2 * F)))
    ring(px, 0, 0, S - 1, S - 1, INK)
    ring(px, 1, 1, S - 2, S - 2, GOLD, GOLD_L, GOLD_D)
    ring(px, 2, 2, S - 3, S - 3, GOLD_D)
    ring(px, 3, 3, S - 4, S - 4, GOLD, GOLD_L, GOLD_DD)
    ring(px, 4, 4, S - 5, S - 5, (54, 37, 25))
    # a thin inner gold fillet
    ring(px, 6, 6, S - 7, S - 7, GOLD, GOLD_L, GOLD_D)
    for cx, cy in ((3, 3), (S - 4, 3), (3, S - 4), (S - 4, S - 4)):
        for dx, dy in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)):
            px[cx + dx, cy + dy] = a(GOLD_L if (dx, dy) == (0, 0) else GOLD_D)
    return img


def egg_and_dart(w=32, h=12, base=GOLD_DD, egg=MARBLE, egg_d=MARBLE_D):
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
    """The top bar: a marble cornice with a gold edge and a row of small dentils (tiles across)."""
    img = Image.new("RGBA", (w, h)); px = img.load()
    tile = marble_tile(w, CALACATTA, VEIN_GOLD, seed=8)
    for y in range(h):
        for x in range(w):
            px[x, y] = tile.getpixel((x, y))
    for x in range(w):
        px[x, 0] = a(MARBLE_L)
        px[x, h - 1] = a(INK)
        px[x, h - 2] = a(GOLD_D)
        px[x, h - 3] = a(GOLD)
        px[x, h - 4] = a(GOLD_L)
    for x in range(0, w, 4):     # dentils
        for y in (h - 6, h - 5):
            px[x + 1, y] = a(MARBLE_D); px[x + 2, y] = a(MARBLE_D)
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
    """16x12: a gold-leaf tablet with a darker gold rim (hover: brighter, pressed: pressed in,
    disabled: plain grey stone)."""
    W, H = 16, 12
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0)); px = img.load()
    if state == "disabled":
        marble(px, 2, 2, W - 3, H - 3, STONE, (142, 136, 128), (160, 154, 146), 3)
        rim, rim_l, rim_d = STONE_D, (140, 134, 126), (86, 80, 76)
        bottom = STONE_D
    else:
        base, light, low = {
            "normal": ((228, 184, 86), (248, 222, 140), (200, 152, 62)),
            "hover": ((244, 206, 112), (255, 238, 172), (218, 172, 80)),
            "pressed": ((196, 148, 58), (214, 170, 78), (170, 124, 44)),
        }[state]
        marble(px, 2, 2, W - 3, H - 3, base, low, light, 5)
        rim, rim_l, rim_d = GOLD_D, GOLD, GOLD_DD
        bottom = low
    ring(px, 0, 0, W - 1, H - 1, INK)
    ring(px, 1, 1, W - 2, H - 2, rim, rim_l, rim_d)
    if state == "pressed":
        for x in range(2, W - 2):
            px[x, 2] = a((150, 104, 36))
    else:
        for x in range(2, W - 2):
            px[x, H - 3] = a(bottom)
    for cx, cy in ((0, 0), (W - 1, 0), (0, H - 1), (W - 1, H - 1)):
        px[cx, cy] = (0, 0, 0, 0)
    return img


def ui_slot():
    """16x16 icon slot: dark veined marble (so the icons stand out) in a gold frame."""
    S = 16
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0)); px = img.load()
    rect(px, 0, 0, S - 1, S - 1, NERO[1])      # plain: the middle gets stretched over big slots
    for x in range(3, S - 3):
        px[x, 3] = a(NERO[2])
    ring(px, 0, 0, S - 1, S - 1, INK)
    ring(px, 1, 1, S - 2, S - 2, GOLD, GOLD_L, GOLD_D)
    ring(px, 2, 2, S - 3, S - 3, INK, (20, 18, 16), (70, 64, 58))
    for cx, cy in ((0, 0), (S - 1, 0), (0, S - 1), (S - 1, S - 1)):
        px[cx, cy] = (0, 0, 0, 0)
    return img


def ui_field():
    """12x12 text field: a pale grey marble inset with a thin gold edge."""
    S = 12
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0)); px = img.load()
    rect(px, 0, 0, S - 1, S - 1, (50, 35, 25))
    ring(px, 0, 0, S - 1, S - 1, GOLD_D, GOLD_DD, GOLD)
    ring(px, 1, 1, S - 2, S - 2, (34, 23, 16), (28, 19, 13), (80, 58, 42))
    return img


def ui_papyrus():
    """16x16 tooltip: polished marble with a gold rule."""
    S = 16
    img = Image.new("RGBA", (S, S), a((240, 228, 204), 250)); px = img.load()
    ring(px, 0, 0, S - 1, S - 1, INK)
    ring(px, 1, 1, S - 2, S - 2, GOLD, GOLD_L, GOLD_D)
    ring(px, 2, 2, S - 3, S - 3, (220, 204, 176))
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
                px[x - side, y + 2] = a(GOLD_L)
    # medallion
    d.ellipse([cx - 3, 4, cx + 3, 10], fill=a(GOLD), outline=a(GOLD_DD))
    px[cx - 1, 6] = a(GOLD_L)
    px[cx, 7] = a(GOLD_D)
    # a ribbon below
    for x in range(cx - 4, cx + 5):
        px[x, 13] = a(GOLD_D)
    px[cx - 5, 14] = a(GOLD_DD); px[cx + 5, 14] = a(GOLD_DD)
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


def ui_toggle(on, disabled=False):
    """22x12 switch for the settings: gold track with the knob right when on, grey stone when off."""
    W, H = 22, 12
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(img)
    track = (GOLD if on else (176, 170, 162)) if not disabled else (196, 192, 186)
    edge = GOLD_DD if on else (110, 104, 98)
    d.rounded_rectangle([0, 2, W - 1, H - 3], radius=3, fill=a(track), outline=a(edge))
    d.line([(3, 3), (W - 4, 3)], fill=a(GOLD_L if on else (200, 194, 186)))
    kx = W - 6 if on else 5
    d.ellipse([kx - 4, 1, kx + 4, H - 2], fill=a(MARBLE_L if not disabled else (220, 216, 210)), outline=a(INK))
    d.point((kx - 1, 3), fill=a((255, 255, 255)))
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
    save(up(ui_toggle(True)), "ui/toggle_on.png")
    save(up(ui_toggle(False)), "ui/toggle_off.png")
    save(up(ui_toggle(True, True)), "ui/toggle_on_disabled.png")
    save(up(ui_toggle(False, True)), "ui/toggle_off_disabled.png")
    save(up(ui_bar(GOLD, GOLD_L)), "ui/bar_fill.png")
    save(up(ui_bar((70, 64, 60), (54, 50, 46))), "ui/bar_bg.png")
    # preview sheet
    names = ["panel", "band", "topbar", "button_normal", "button_hover", "button_pressed", "button_disabled",
             "slot", "field", "papyrus", "sun", "grabber", "bar_fill", "bar_bg"]
    sheet = Image.new("RGBA", (700, 420), (60, 60, 60, 255))
    x, y = 6, 6
    for n in names:
        im = Image.open(os.path.join(ROOT, "ui", n + ".png")).convert("RGBA")
        im = im.resize((im.width * 2, im.height * 2), Image.NEAREST)
        if x + im.width > 634:
            x = 6; y += 300 if y == 6 else 110
        sheet.paste(im, (x, y), im)
        x += im.width + 8
    sheet.save("/tmp/marble_ui.png")
    print("ok")
