"""Mountains for the Mountain Ranges map: big peaks (3x3 tiles), mid peaks (2x2) and crags (1x1), two
looks each. Warm earth-brown rock, lit from the front-left (shadows fall back-right like the rest of the
game), snow on the big peaks, scree and a grassy skirt at the foot.
Run: python3 tools/art/gen_mountains.py  -> mods/core/sprites/resources/mountain_<size>_<n>.png
"""
import os
import random
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(HERE, "..", "..", "mods", "core", "sprites", "resources")
OUT = (44, 32, 24)
LIT = (176, 146, 112)
MID = (138, 110, 84)
DARK = (98, 76, 58)
DEEP = (72, 56, 44)
SNOW = (238, 236, 228)
SNOW_D = (196, 200, 206)
GRASS = (104, 128, 62)
GRASS_D = (84, 106, 50)


def jag(p0, p1, rng, rough, depth=4):
    """A jagged line from p0 to p1 (midpoint displacement)."""
    pts = [p0, p1]
    for k in range(depth):
        out = [pts[0]]
        for i in range(len(pts) - 1):
            (x0, y0), (x1, y1) = pts[i], pts[i + 1]
            amp = rough / (k + 1)
            mx = (x0 + x1) / 2 + rng.uniform(-amp, amp) * 0.6
            my = (y0 + y1) / 2 + rng.uniform(-amp, amp)
            out += [(mx, my), (x1, y1)]
        pts = out
    return [(int(round(x)), int(round(y))) for x, y in pts]


def peak(d, px, apex_y, base_y, w, rng, snow):
    """One rugged peak: jagged outline, lit left face, shaded right face, side ridges, snow on top."""
    h = base_y - apex_y
    rough = max(2.0, h / 7)
    apex = (px, apex_y)
    bl = (px - w, base_y)
    br = (px + w, base_y)
    # shoulders make it less of a pyramid
    sl = (px - w * 0.55, apex_y + h * rng.uniform(0.35, 0.5))
    sr = (px + w * 0.5, apex_y + h * rng.uniform(0.3, 0.5))
    left_edge = jag(bl, sl, rng, rough) + jag(sl, apex, rng, rough)[1:]
    right_edge = jag(apex, sr, rng, rough) + jag(sr, br, rng, rough)[1:]
    ridge = jag(apex, (px + rng.randint(-w // 5, w // 5), base_y), rng, rough * 0.8)
    outline = left_edge + right_edge[1:]
    d.polygon(outline, fill=MID)
    # lit face: left edge to the ridge
    d.polygon(left_edge + list(reversed(ridge))[:-1], fill=LIT)
    # shaded face: ridge to the right edge
    d.polygon(ridge + list(reversed(right_edge))[:-1], fill=DARK)
    # side ridges and gullies
    for k in range(2 + w // 10):
        t = rng.uniform(0.25, 0.8)
        side = rng.choice((-1, 1))
        x0 = px + side * int(w * t * 0.5)
        y0 = apex_y + int(h * t * 0.7)
        x1 = x0 + side * rng.randint(3, max(4, w // 3))
        y1 = min(base_y - 1, y0 + rng.randint(h // 5, h // 2 + 1))
        d.line(jag((x0, y0), (x1, y1), rng, 1.5, 2), fill=(MID if side < 0 else DEEP))
    for k in range(3 + w // 5):
        y = rng.randint(apex_y + h // 3, base_y - 2)
        x = rng.randint(px - w // 2, px + w // 2)
        d.line([(x, y), (x + rng.randint(2, 5), y + rng.choice((0, 1)))], fill=(MID if x < px else DEEP))
    if snow:
        sh = h * 0.32
        cap_l = (px - w * 0.55 * sh / (h * 0.42), apex_y + sh)
        cap_r = (px + w * 0.5 * sh / (h * 0.4), apex_y + sh * 0.9)
        bottom = jag(cap_r, cap_l, rng, 3.0, 3)
        d.polygon([apex] + bottom, fill=SNOW)
        mid_i = len(bottom) // 2
        d.polygon([apex] + bottom[:mid_i + 1], fill=SNOW_D)
        d.polygon([apex] + bottom[mid_i:], fill=SNOW)


def mountain(n_tiles, seed):
    rng = random.Random(seed)
    W = 32 * n_tiles
    foot_h = 16 * n_tiles
    tall = {1: 26, 2: 46, 3: 72}[n_tiles]
    H = foot_h + tall
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    top = H - foot_h                      # the footprint diamond's top corner y
    cx = W // 2
    diamond = [(cx, top), (W - 1, top + foot_h // 2), (cx, H - 1), (0, top + foot_h // 2)]
    # grassy skirt, then the rocky base filling the footprint
    inner = [(cx, top + 2), (W - 4, top + foot_h // 2), (cx, H - 3), (3, top + foot_h // 2)]
    d.polygon(inner, fill=DEEP)
    # peaks, back to front
    if n_tiles == 1:
        specs = [(cx + rng.randint(-2, 2), top + foot_h // 2 - tall + rng.randint(0, 4), top + foot_h // 2 + 5, 14)]
    elif n_tiles == 2:
        specs = [(cx + rng.randint(8, 14), top + foot_h // 2 - tall + 12, top + foot_h // 2 + 5, 20),
                 (cx - rng.randint(2, 8), top + foot_h // 2 - tall + rng.randint(0, 6), top + foot_h // 2 + 13, 28)]
    else:
        specs = [(cx - rng.randint(16, 24), top + foot_h // 2 - tall + 26, top + foot_h // 2 + 4, 26),
                 (cx + rng.randint(14, 22), top + foot_h // 2 - tall + 16, top + foot_h // 2 + 8, 30),
                 (cx + rng.randint(-6, 4), top + foot_h // 2 - tall + rng.randint(0, 6), top + foot_h // 2 + 18, 42)]
    for (px, ay, by, w) in specs:
        px = max(w + 2, min(W - w - 3, px))          # (all of it inside the picture)
        peak(d, px, ay, by, w, rng, snow=(n_tiles == 3 and by - ay > 50) or (n_tiles == 2 and seed % 2 == 0 and by - ay > 40))
    # the foot follows the footprint's two front edges (a peak's own base is a level line)
    ip = img.load()
    for x in range(W):
        edge = int(top + foot_h / 2 + (1 - abs(x + 0.5 - cx) / (W / 2)) * foot_h / 2) - 1 - rng.randint(0, 1)
        low = max([y for y in range(H) if ip[x, y][3] and ip[x, y][:3] in (LIT, MID, DARK)], default=None)
        if low is None:
            continue
        for y in range(top + foot_h // 2, H):
            if y > edge:
                ip[x, y] = (0, 0, 0, 0)
            elif y > low:
                ip[x, y] = ip[x, low]
    # scree and boulders at the foot
    for k in range(4 * n_tiles):
        x = rng.randint(6, W - 7)
        y = rng.randint(top + foot_h // 2, H - 6)
        # keep inside the footprint diamond
        if abs(x - cx) / (W / 2) + abs(y - (top + foot_h / 2)) / (foot_h / 2) > 0.85:
            continue
        r = rng.randint(1, 2)
        d.ellipse([x - r, y - r, x + r + 1, y + r], fill=MID)
        d.point((x - r, y - r), fill=LIT)
    for k in range(5 * n_tiles):
        x = rng.randint(2, W - 3)
        y = rng.randint(top + foot_h // 2 - 2, H - 3)
        if abs(x - cx) / (W / 2) + abs(y - (top + foot_h / 2)) / (foot_h / 2) < 0.95:
            d.point((x, y), fill=GRASS_D)
    # outline the rock (not the grass skirt)
    px = img.load()
    rock = {(x, y) for y in range(H) for x in range(W)
            if px[x, y][3] == 255 and px[x, y][:3] not in (GRASS, GRASS_D)}
    for (x, y) in list(rock):
        if x in (0, W - 1):
            px[x, y] = OUT + (255,)
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y - 1)):
            if 0 <= nx < W and 0 <= ny < H and (nx, ny) not in rock and px[nx, ny][3] == 0:
                px[nx, ny] = OUT + (255,)
    return img.resize((W * 2, H * 2), Image.NEAREST)


if __name__ == "__main__":
    out = []
    for n in (1, 2, 3):
        for v in range(2):
            im = mountain(n, 100 * n + v)
            im.save(os.path.join(OUT_DIR, "mountain_%d_%d.png" % (n, v)))
            out.append(im)
    W = sum(i.width for i in out) + 10 * len(out)
    H = max(i.height for i in out)
    prev = Image.new("RGBA", (W, H), (118, 150, 72, 255))
    x = 0
    for im in out:
        prev.alpha_composite(im, (x, H - im.height))
        x += im.width + 10
    prev.save("/tmp/mountains_preview.png")
    print("mountains done")
