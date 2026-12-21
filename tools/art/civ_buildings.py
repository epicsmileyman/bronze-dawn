"""Building shapes for each civilization (used by gen_civs.py).

Every civilization gets its own architecture, not just its own colours:
  Wanderers   - nomad camp: goat-hair tents, a lookout platform on poles, standing stones
  Egyptians   - sloping (battered) whitewashed walls, pylon gateways, papyrus columns, beehive granaries, a pyramid
  Babylonians - mud brick with whole fronts of blue glazed brick, stepped battlements, gate towers, a ziggurat with a grand stair
  Assyrians   - grey fortress-palaces on stone platforms, towers at every corner, winged-bull gate guardians, a banded ziggurat
  Hittites    - cyclopean grey stone, round-arched lion gates, timber-framed upper floors, storage jars
  Romans      - white travertine and marble, red-tiled pitched roofs, columned porticoes and pediments, a castrum
Magenta still marks the player's colour (banners, awnings, pennants, hangings).
build(civ, kind, n, h, stage) returns an image, or None to use the default building.
"""
import math
import gen_art as A
from PIL import ImageDraw

MAG, MAG_D, MAG_DD = A.MAG, A.MAG_D, A.MAG_DD
GOLD = (232, 190, 84); GOLD_D = (178, 136, 52)
BLUE = (46, 92, 182); BLUE_D = (32, 66, 140); BLUE_L = (80, 128, 206)
GREY = (150, 146, 138); GREY_L = (188, 184, 176); GREY_D = (108, 104, 98); GREY_DD = (82, 78, 74)
TENT = (132, 104, 78); TENT_D = (100, 78, 60); TENT_L = (196, 168, 126)   # woven goat hair, with tan bands
TENT_END = (86, 64, 40)      # a tent's shaded end: red and blue far enough apart, whatever the shading, not to
                             # count as team colour (Mods.team_tex, TEAM_SHADER: red > 76, green < 64, |red - blue| < 39)
HIDE = (196, 164, 118); HIDE_D = (160, 128, 88)
PLASTER = (244, 238, 222); PLASTER_D = (214, 204, 180)


def L(c):
    return c + (255,)


# ---------------------------------------------------------------- drawing helpers
def ln(d, a, b, col, w=1):
    d.line([tuple(map(round, a)), tuple(map(round, b))], fill=L(col), width=w)


def outline_poly(d, pts):
    for i in range(len(pts)):
        ln(d, pts[i], pts[(i + 1) % len(pts)], A.OUT)


def battered(iso, d, a0, b0, a1, b1, z0, z1, k, top, left, right, outline=True):
    """A box whose walls lean inwards (Egyptian battered walls): the top is k tiles smaller each side."""
    P = iso.p
    lf = [P(a0 + k, b1 - k, z1), P(a1 - k, b1 - k, z1), P(a1, b1, z0), P(a0, b1, z0)]
    rf = [P(a1 - k, b1 - k, z1), P(a1 - k, b0 + k, z1), P(a1, b0, z0), P(a1, b1, z0)]
    tp = [P(a0 + k, b0 + k, z1), P(a1 - k, b0 + k, z1), P(a1 - k, b1 - k, z1), P(a0 + k, b1 - k, z1)]
    A.poly(d, lf, L(left)); A.poly(d, rf, L(right)); A.poly(d, tp, L(top))
    if outline:
        for pts in (lf, rf, tp):
            outline_poly(d, pts)
    return lf, rf, tp


def cornice(iso, d, a0, b0, a1, b1, z, k=0.0):
    """Egyptian cavetto cornice: a lip of colour along the top of the walls."""
    A.box(iso, d, a0 + k - 0.05, b1 - k - 0.12, a1 - k + 0.05, b1 - k + 0.05, z - 3, z + 1, top=PLASTER, left=BLUE, right=BLUE_D, outline=False)
    A.box(iso, d, a1 - k - 0.12, b0 + k - 0.05, a1 - k + 0.05, b1 - k + 0.05, z - 3, z + 1, top=PLASTER, left=BLUE, right=BLUE_D, outline=False)
    P = iso.p
    for s in range(0, 10):
        u = a0 + k + (a1 - a0 - 2 * k) * (s + 0.5) / 10
        ln(d, P(u, b1 - k + 0.05, z - 2), P(u, b1 - k + 0.05, z), GOLD if s % 2 else MAG)
        v = b1 - k - (b1 - b0 - 2 * k) * (s + 0.5) / 10
        ln(d, P(a1 - k + 0.05, v, z - 2), P(a1 - k + 0.05, v, z), GOLD if s % 2 else MAG)


def column(iso, d, u, v, z0, z1, shaft, cap, r=0.07):
    """A free-standing round column with a flared (papyrus) capital."""
    P = iso.p
    x0, y0 = P(u, v, z0); x1, y1 = P(u, v, z1)
    w = max(2, round(r * A.TW))
    with A.prop(d, "column", u, v, z0, h=z1 - z0):
        d.rectangle([round(x0) - w // 2, round(y1), round(x0) + w // 2, round(y0)], fill=L(shaft))
        d.line([(round(x0) + w // 2, round(y1)), (round(x0) + w // 2, round(y0))], fill=L(tuple(int(c * 0.8) for c in shaft)))
        d.rectangle([round(x1) - w // 2 - 2, round(y1) - 3, round(x1) + w // 2 + 2, round(y1)], fill=L(cap), outline=L(A.OUT))


def cone(iso, d, cu, cv, r, h, light, dark, segs=16, z0=0):
    """A cone (tent / hut), shaded from light (left) to dark (right)."""
    P = iso.p
    apex = P(cu, cv, z0 + h)
    pts = [(cu + r * math.cos(t), cv + r * math.sin(t)) for t in [i * 2 * math.pi / segs for i in range(segs)]]
    tris = []
    for i in range(segs):
        a, b = pts[i], pts[(i + 1) % segs]
        mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        tris.append((mid[0] + mid[1], a, b, mid))
    tris.sort()
    for _, a, b, mid in tris:
        # light comes from the left: faces pointing down-left are bright
        nx, ny = mid[0] - cu, mid[1] - cv
        f = (ny - nx) / (2 * r) * 0.5 + 0.5
        col = tuple(int(dark[k] + (light[k] - dark[k]) * f) for k in range(3))
        A.poly(d, [P(a[0], a[1], z0), P(b[0], b[1], z0), apex], L(col))
    # silhouette
    for i in range(segs):
        a = pts[i]
        if a[0] + a[1] > cu + cv - 0.2:
            pass
    ln(d, P(cu - r * 0.7, cv + r * 0.7, z0), apex, A.OUT)
    ln(d, P(cu + r * 0.7, cv - r * 0.7, z0), apex, A.OUT)
    return apex


def dome(iso, d, cu, cv, r, h, col, col_d, z0=0):
    """A beehive dome (granary / hut), built up in slices."""
    P = iso.p
    steps = max(6, int(h / 2))
    for i in range(steps + 1):
        t = i / steps
        rr = r * math.sqrt(max(0.0, 1 - t * t))
        z = z0 + h * t
        c = P(cu, cv, z)
        rx = rr * A.TW / math.sqrt(2) * 0.72
        ry = rr * A.TH / math.sqrt(2) * 0.72
        if rx < 0.6:
            continue
        shade = tuple(int(col_d[k] + (col[k] - col_d[k]) * (0.55 + 0.45 * t)) for k in range(3))
        with A.prop(d, "dome", cu, cv, z0, h=h):
            d.ellipse([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], fill=L(shade))
            # darker right-hand side
            d.chord([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], -60, 60, fill=L(tuple(int(v * 0.85) for v in shade)))
    c = P(cu, cv, z0)
    rx = r * A.TW / math.sqrt(2) * 0.72
    with A.prop(d, "dome", cu, cv, z0, h=h):
        d.arc([c[0] - rx, P(cu, cv, z0 + h)[1] - 2, c[0] + rx, c[1] + r * A.TH / math.sqrt(2) * 0.72], 180, 360, fill=L(A.OUT))


def ridge_tent(iso, d, a0, b0, a1, b1, h, eave, col, col_d, col_l, stripes=True, door=True):
    """A long goat-hair tent: ridge along u, sloping down to low eaves front and back."""
    P = iso.p
    mid = (b0 + b1) / 2
    back = [P(a0, b0, eave), P(a1, b0, eave), P(a1, mid, h), P(a0, mid, h)]
    front = [P(a0, mid, h), P(a1, mid, h), P(a1, b1, eave), P(a0, b1, eave)]
    A.poly(d, back, L(col_d)); outline_poly(d, back)
    # low walls under the eaves
    A.poly(d, [P(a0, b1, eave), P(a1, b1, eave), P(a1, b1, 0), P(a0, b1, 0)], L(col_d))
    A.poly(d, [P(a1, b0, eave), P(a1, b1, eave), P(a1, b1, 0), P(a1, b0, 0)], L(tuple(int(c * 0.7) for c in col_d)))
    A.poly(d, front, L(col)); outline_poly(d, front)
    gable = [P(a1, b0, eave), P(a1, mid, h), P(a1, b1, eave)]
    # (the plain brown would pass for magenta in the game's team-colour test and be painted: see TENT_END)
    A.poly(d, gable, L(TENT_END if col_d == TENT_D else tuple(int(c * 0.8) for c in col_d))); outline_poly(d, gable)
    if stripes:
        # woven bands across the cloth, front and back, and down the gable end
        for t in (0.3, 0.62):
            v = mid + (b1 - mid) * t
            z = h + (eave - h) * t
            ln(d, P(a0 + 0.05, v, z), P(a1 - 0.05, v, z), col_l, 2)
            vb = mid + (b0 - mid) * t
            ln(d, P(a0 + 0.05, vb, z), P(a1 - 0.05, vb, z), tuple(int(c * 0.85) for c in col_l))
        # the ridge seam catches the light
        ln(d, P(a0, mid, h), P(a1, mid, h), col_l)
        # guy ropes pegged out from the eaves
        for u in (a0 + 0.15, (a0 + a1) / 2, a1 - 0.15):
            ln(d, P(u, b1, eave), P(u, b1 + 0.25, 0), A.WOOD_D)
    if door:
        dm = (a0 + a1) / 2
        A.poly(d, [P(dm - 0.22, b1, 0), P(dm + 0.22, b1, 0), P(dm, b1, eave + 6)], L(A.DARK))
    # poles sticking up at the ridge ends
    for u in (a0 + 0.05, a1 - 0.05):
        ln(d, P(u, mid, h), P(u, mid, h + 5), A.WOOD_D, 2)


def pennant(iso, d, u, v, z0, z1, col=MAG):
    P = iso.p
    ln(d, P(u, v, z0), P(u, v, z1), A.WOOD_D, 2)
    x, y = P(u, v, z1)
    with A.prop(d, "pennant", u, v, z1 - 6, h=6):
        d.polygon([(round(x) + 1, round(y)), (round(x) + 9, round(y) + 3), (round(x) + 1, round(y) + 6)], fill=L(col))


def stepped_merlons(iso, d, a0, b0, a1, b1, z, step=0.3, col=None, col_d=None):
    """Babylonian stepped battlements: little two-step towers along the front top edges."""
    col = col or A.WALL_L
    col_d = col_d or A.WALL_D
    k = a0
    while k < a1 - 0.08:
        w = min(step * 0.6, a1 - k)
        A.box(iso, d, k, b1 - 0.14, k + w, b1, z, z + 4, top=col, left=col, right=col_d, outline=False)
        A.box(iso, d, k + w * 0.25, b1 - 0.1, k + w * 0.75, b1, z + 4, z + 7, top=col, left=col, right=col_d, outline=False)
        k += step
    k = b0
    while k < b1 - 0.08:
        w = min(step * 0.6, b1 - k)
        A.box(iso, d, a1 - 0.14, k, a1, k + w, z, z + 4, top=col, left=col, right=col_d, outline=False)
        A.box(iso, d, a1 - 0.1, k + w * 0.25, a1, k + w * 0.75, z + 4, z + 7, top=col, left=col, right=col_d, outline=False)
        k += step


def glazed_front(iso, d, a0, b0, a1, b1, z0, z1, animals=True):
    """Ishtar-gate glazed brick: blue walls with rows of golden animals."""
    for f in ("L", "R"):
        A.face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, z0, z1, BLUE if f == "L" else BLUE_D)
    if animals:
        P = iso.p
        for row in range(2):
            z = z0 + (z1 - z0) * (0.3 + row * 0.38)
            for s in range(1, 6):
                t = s / 6
                for (p0, p1) in (((a0 + (a1 - a0) * (t - 0.04), b1, z), (a0 + (a1 - a0) * (t + 0.04), b1, z)),
                                 ((a1, b1 - (b1 - b0) * (t - 0.04), z), (a1, b1 - (b1 - b0) * (t + 0.04), z))):
                    ln(d, P(*p0), P(*p1), GOLD, 2)
                    x, y = P(*p1)
                    with A.prop(d, "lion", *p1, wall=True):
                        d.point((round(x) + 1, round(y) - 2), fill=L(GOLD))
        for f in ("L", "R"):
            A.face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, z1 - 2, z1, GOLD_D)
            A.face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, z0, z0 + 2, GOLD_D)


def arch_door(iso, d, face, a0, b0, a1, b1, s, w, hgt, frame=None):
    """A round-topped doorway (Hittite / Babylonian gates)."""
    if frame:
        A.face_rect(iso, d, face, a0, b0, a1, b1, s - 0.03, s + w + 0.03, 0, hgt + 4, frame)
    A.face_rect(iso, d, face, a0, b0, a1, b1, s, s + w, 0, hgt - 3, A.DARK)
    A.face_rect(iso, d, face, a0, b0, a1, b1, s + w * 0.15, s + w * 0.85, hgt - 3, hgt, A.DARK)
    A.face_rect(iso, d, face, a0, b0, a1, b1, s + w * 0.35, s + w * 0.65, hgt, hgt + 1, A.DARK)


def statue(iso, d, u, v, h, col, col_d, wings=False):
    """A guardian beast at a gate (Assyrian lamassu / Hittite lion): a block with a head."""
    A.box(iso, d, u, v, u + 0.32, v + 0.16, 0, 3, top=GREY_L, left=GREY, right=GREY_D)
    A.box(iso, d, u + 0.02, v + 0.02, u + 0.3, v + 0.14, 3, h, top=col, left=col, right=col_d)
    P = iso.p
    x, y = P(u + 0.3, v + 0.14, h)
    d.rectangle([round(x) - 2, round(y) - 4, round(x) + 2, round(y)], fill=L(col), outline=L(A.OUT))
    if wings:
        x2, y2 = P(u + 0.1, v + 0.14, h)
        with A.prop(d, "wing", u + 0.1, v + 0.14, h, h=5):
            ln(d, (x2, y2 - 1), (x2 + 6, y2 - 5), col_d, 2)


def corner_tower(iso, d, a0, b0, a1, b1, z, top, left, right, cren=True, step=0.22):
    A.box(iso, d, a0, b0, a1, b1, 0, z, top=top, left=left, right=right)
    if cren:
        A.crenels(iso, d, a0, b0, a1, b1, z, step)


def timber_frame(iso, d, a0, b0, a1, b1, z0, z1):
    """Hittite timber-laced upper storey: posts and cross-beams over pale mud plaster."""
    for f in ("L", "R"):
        A.face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, z0, z1, A.WALL_L if f == "L" else A.WALL_D)
        A.face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, z0, z0 + 2, A.WOOD_D)
        A.face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, z1 - 2, z1, A.WOOD_D)
        for s in (0.0, 0.25, 0.5, 0.75, 0.97):
            A.face_rect(iso, d, f, a0, b0, a1, b1, s, s + 0.03, z0, z1, A.WOOD)


def cyclopean(iso, d, a0, b0, a1, b1, z0, z1, rows=3):
    """Huge irregular grey blocks, Hattusa style."""
    for f in ("L", "R"):
        A.face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, z0, z1, GREY_L if f == "L" else GREY)
        hrow = (z1 - z0) / rows
        for r in range(rows):
            zz = z0 + hrow * r
            A.face_rect(iso, d, f, a0, b0, a1, b1, 0, 1, round(zz), round(zz) + 1, GREY_D)
            off = 0.13 if r % 2 else 0.0
            s = off + 0.09
            while s < 1.0:
                A.face_rect(iso, d, f, a0, b0, a1, b1, s, s + 0.018, round(zz), round(zz + hrow), GREY_D)
                s += 0.27


# ---------------------------------------------------------------- each civilization
def wanderers(kind, iso, d, n, img):
    a0, b0, a1, b1 = 0.2, 0.2, n - 0.2, n - 0.2
    P = iso.p
    if kind == "tc":
        # the chieftain's great tent, a totem with the tribe's banner, a fire
        ridge_tent(iso, d, a0, b0 + 0.2, a1 - 0.3, b1, 38, 8, TENT, TENT_D, TENT_L)
        for k in range(4):
            A.face_rect(iso, d, "L", a0, b0 + 0.2, a1 - 0.3, b1, 0.08 + k * 0.24, 0.16 + k * 0.24, 1, 7, MAG if k % 2 else HIDE)
        ln(d, P(a1 - 0.1, b1 - 0.1, 0), P(a1 - 0.1, b1 - 0.1, 52), A.WOOD_D, 3)
        for z in (30, 38, 46):
            ln(d, P(a1 - 0.1, b1 - 0.1, z), P(a1 - 0.1, b1 - 0.1, z + 3), A.WOOD_L, 3)
        pennant(iso, d, a1 - 0.1, b1 - 0.1, 44, 56)
        fx, fy = P(a0 + 0.4, b1 + 0.0, 0)
        d.ellipse([fx - 5, fy - 3, fx + 5, fy + 3], fill=L(A.STONE_D))
        d.polygon([(fx - 3, fy - 1), (fx, fy - 9), (fx + 3, fy - 1)], fill=L((236, 140, 50)))
        d.polygon([(fx - 1, fy - 1), (fx, fy - 5), (fx + 1, fy - 1)], fill=L((255, 220, 120)))
    elif kind == "house":
        # a round hide tent
        c = n / 2
        apex = cone(iso, d, c, c, n * 0.4, 30, HIDE, HIDE_D)
        # a woven band in the owner's colour round the tent, a little proud of the hides, open at the door
        ring = [(math.cos(k * math.pi / 8), math.sin(k * math.pi / 8)) for k in range(16)]
        ra, rb = n * 0.4 * 0.84 + 0.02, n * 0.4 * 0.72 + 0.02
        segs = list(zip(ring, ring[1:] + ring[:1]))
        for (x0, y0), (x1, y1) in sorted(segs[:2] + segs[4:], key=lambda s: s[0][0] + s[0][1] + s[1][0] + s[1][1]):
            A.poly(d, [P(c + x0 * ra, c + y0 * ra, 4.8), P(c + x1 * ra, c + y1 * ra, 4.8),
                       P(c + x1 * rb, c + y1 * rb, 8.4), P(c + x0 * rb, c + y0 * rb, 8.4)], L((246, 0, 246)))      # (flat: MAG itself gets shaded, and gen_stone_houses greys the dark shade)
        with A.prop(d, "tent poles", c, c, 30, h=6, lift=0.5):
            ln(d, apex, (apex[0] - 3, apex[1] - 6), A.WOOD_D, 2); ln(d, apex, (apex[0] + 3, apex[1] - 6), A.WOOD_D, 2)
        A.poly(d, [P(c + 0.15, c + n * 0.38, 0), P(c + 0.45, c + n * 0.3, 0), P(c + 0.25, c + 0.3, 14)], L(A.DARK))
    elif kind == "barracks":
        # a war camp: a long tent, a rack of spears, a stake fence
        ridge_tent(iso, d, a0, b0, a1, b0 + (b1 - b0) * 0.6, 26, 6, TENT, TENT_D, TENT_L)
        for k in range(7):
            u = a0 + 0.2 + k * 0.3
            ln(d, P(u, b1 - 0.1, 0), P(u + 0.1, b1 - 0.1, 16), A.WOOD_D)
            d.point(tuple(map(round, P(u + 0.1, b1 - 0.1, 17))), fill=L(A.BRONZE))
        for k in range(9):
            v = b0 + k * (b1 - b0) / 8
            ln(d, P(a1, v, 0), P(a1, v, 8), A.WOOD)
        pennant(iso, d, a0 + 0.2, b1 - 0.2, 0, 26)
    elif kind == "range":
        # an open shooting ground: straw targets on posts and a lean-to
        ridge_tent(iso, d, a0, b0, a0 + 1.0, b0 + 1.2, 18, 4, HIDE, HIDE_D, HIDE, door=False)
        for k, (u, v) in enumerate([(a1 - 0.5, b0 + 0.5), (a1 - 0.5, b0 + 1.5), (a1 - 0.5, b1 - 0.5)]):
            ln(d, P(u, v, 0), P(u, v, 12), A.WOOD_D, 2)
            x, y = P(u, v, 16)
            with A.prop(d, "target", u, v, h=18):
                d.ellipse([x - 6, y - 6, x + 6, y + 6], fill=L((214, 184, 96)), outline=L(A.OUT))
                d.ellipse([x - 3, y - 3, x + 3, y + 3], fill=L(MAG))
        for k in range(10):
            u = a0 + k * (a1 - a0) / 9
            ln(d, P(u, b1, 0), P(u, b1, 6), A.WOOD)
    elif kind == "storehouse":
        # a hide lean-to at the back, baskets, sacks and jars piled in front
        for u, v in ((a0, b0), (a1, b0)):
            ln(d, P(u, v, 0), P(u, v, 22), A.WOOD_D, 2)
        aw = [P(a0, b0, 22), P(a1, b0, 22), P(a1, b0 + 0.8, 4), P(a0, b0 + 0.8, 4)]
        A.poly(d, aw, L(HIDE)); outline_poly(d, aw)
        for t in (0.33, 0.66):
            ln(d, P(a0 + (a1 - a0) * t, b0, 22), P(a0 + (a1 - a0) * t, b0 + 0.8, 4), MAG)
        for u, v in [(0.6, 1.1), (1.1, 1.0), (1.5, 1.2), (0.8, 1.5), (1.3, 1.6)]:
            x, y = P(u, v, 0)
            with A.prop(d, "basket", u, v, h=10):
                d.ellipse([x - 7, y - 10, x + 7, y + 2], fill=L((214, 182, 118)), outline=L(A.OUT))
                ln(d, (x - 6, y - 6), (x + 6, y - 6), (170, 136, 84))
        x, y = P(0.5, 1.6, 0)
        d.ellipse([x - 4, y - 11, x + 4, y], fill=L((196, 120, 76)), outline=L(A.OUT))
    elif kind == "smithy":
        # an open forge under a lean-to: anvil stone, bellows, glowing fire
        for u, v in ((a0, b0), (a1, b0)):
            ln(d, P(u, v, 0), P(u, v, 20), A.WOOD_D, 2)
        x, y = P(n / 2 - 0.2, n / 2 + 0.2, 0)
        d.ellipse([x - 9, y - 6, x + 9, y + 4], fill=L(A.STONE_D), outline=L(A.OUT))
        d.ellipse([x - 5, y - 5, x + 5, y + 1], fill=L((240, 130, 40)))
        d.ellipse([x - 2, y - 4, x + 2, y - 1], fill=L((255, 230, 140)))
        A.box(iso, d, n / 2 + 0.2, n / 2 + 0.1, n / 2 + 0.5, n / 2 + 0.3, 0, 6, top=GREY_L, left=GREY, right=GREY_D)
        roof = [P(a0, b0, 20), P(a1, b0, 20), P(a1, b0 + 0.7, 12), P(a0, b0 + 0.7, 12)]
        A.poly(d, roof, L(TENT_L)); outline_poly(d, roof)
        ln(d, P(a0 + 0.1, b0 + 0.6, 13), P(a1 - 0.1, b0 + 0.6, 13), MAG, 2)
        with A.prop(d, "smoke", n / 2 - 0.2, n / 2 + 0.2, 20, h=26, lift=0.5):
            for k in range(3):
                d.ellipse([x - 3 + k * 2, y - 26 - k * 7, x + 4 + k * 2, y - 20 - k * 7], fill=(150, 150, 150, 170))
    elif kind == "temple":
        # a ring of standing stones around a fire altar
        c = n / 2
        stones = []
        for i in range(10):
            t = i * 2 * math.pi / 10
            stones.append((c + 1.1 * math.cos(t), c + 1.1 * math.sin(t)))
        stones.sort(key=lambda s: s[0] + s[1])
        for (u, v) in stones:
            if u + v < c * 2:
                A.box(iso, d, u - 0.12, v - 0.12, u + 0.12, v + 0.12, 0, 22, top=GREY_L, left=GREY_L, right=GREY)
        A.box(iso, d, c - 0.3, c - 0.3, c + 0.3, c + 0.3, 0, 6, top=GREY_L, left=GREY, right=GREY_D)
        x, y = P(c, c, 6)
        d.polygon([(x - 4, y), (x, y - 12), (x + 4, y)], fill=L((236, 140, 50)))
        d.polygon([(x - 2, y), (x, y - 7), (x + 2, y)], fill=L((255, 220, 120)))
        for (u, v) in stones:
            if u + v >= c * 2:
                A.box(iso, d, u - 0.12, v - 0.12, u + 0.12, v + 0.12, 0, 22, top=GREY_L, left=GREY_L, right=GREY)
        pennant(iso, d, c + 0.9, c - 0.9, 0, 34)
    elif kind == "tower":
        # a lookout platform on four poles with a ladder
        a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
        for u, v in ((a0, b0), (a1, b0), (a0, b1), (a1, b1)):
            ln(d, P(u, v, 0), P(u, v, 52), A.WOOD_D, 2)
        for z in (16, 34):
            ln(d, P(a0, b1, z), P(a1, b1, z + 6), A.WOOD)
            ln(d, P(a1, b1, z), P(a1, b0, z + 6), A.WOOD)
        A.box(iso, d, a0 - 0.05, b0 - 0.05, a1 + 0.05, b1 + 0.05, 50, 54, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D)
        A.box(iso, d, a0, b1 - 0.05, a1, b1 + 0.05, 54, 60, top=HIDE, left=MAG, right=MAG_D, outline=False)
        A.box(iso, d, a1 - 0.05, b0, a1 + 0.05, b1, 54, 60, top=HIDE, left=MAG, right=MAG_D, outline=False)
        for z in range(4, 50, 6):
            ln(d, P(a0 + 0.2, b1 + 0.15, z), P(a0 + 0.55, b1 + 0.15, z), A.WOOD_L)
    else:
        return False
    return True


def egyptians(kind, iso, d, n, img):
    a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
    W, Wl, Wd = PLASTER, PLASTER, PLASTER_D
    P = iso.p
    if kind == "tc":
        # a hall behind a great pylon gateway: two sloping towers flanking the gate, flagpoles with pennants
        battered(iso, d, a0, b0, a1, b1 - 0.9, 0, 30, 0.08, W, Wl, Wd)
        cornice(iso, d, a0, b0, a1, b1 - 0.9, 30, 0.08)
        for (u0, u1) in ((a0, a0 + 1.0), (a1 - 1.0, a1)):
            pennant(iso, d, u0 + 0.5, b1 - 0.75, 40, 66)
            battered(iso, d, u0, b1 - 0.9, u1, b1, 0, 46, 0.12, W, Wl, Wd)
            cornice(iso, d, u0, b1 - 0.9, u1, b1, 46, 0.12)
            # carved relief: a big figure in the player's colour
            A.face_rect(iso, d, "L", u0 + 0.12, b1 - 0.9, u1 - 0.12, b1 - 0.12, 0.35, 0.65, 14, 32, MAG_D)
            A.face_rect(iso, d, "L", u0 + 0.12, b1 - 0.9, u1 - 0.12, b1 - 0.12, 0.42, 0.58, 30, 36, MAG_D)
        # the gate between the towers
        A.box(iso, d, a0 + 1.0, b1 - 0.6, a1 - 1.0, b1 - 0.1, 0, 28, top=W, left=Wl, right=Wd)
        A.face_rect(iso, d, "L", a0 + 1.0, b1 - 0.6, a1 - 1.0, b1 - 0.1, 0.2, 0.8, 0, 20, A.DARK)
        A.face_rect(iso, d, "L", a0 + 1.0, b1 - 0.6, a1 - 1.0, b1 - 0.1, 0, 1, 24, 28, BLUE)
        with A.prop(d, "palm", a1, b1 - 0.2, h=24):
            A.palm(d, round(P(a1, b1 - 0.2)[0]) + 2, round(P(a1, b1 - 0.2)[1]))
    elif kind == "house":
        battered(iso, d, a0, b0, a1, b1, 0, 22, 0.06, W, Wl, Wd)
        cornice(iso, d, a0, b0, a1, b1, 22, 0.06)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.5, 0.16, 12)
        A.windows(iso, d, "R", a0, b0, a1, b1, [0.3, 0.6], 14, 17)
        # roof windcatcher (malqaf) and a coloured awning
        A.box(iso, d, a0 + 0.2, b0 + 0.2, a0 + 0.6, b0 + 0.6, 22, 32, top=Wd, left=Wl, right=Wd)
        A.poly(d, [P(a0 + 0.2, b0 + 0.6, 32), P(a0 + 0.6, b0 + 0.6, 32), P(a0 + 0.6, b0 + 0.2, 36), P(a0 + 0.2, b0 + 0.2, 36)], L(PLASTER_D))
        A.box(iso, d, a0 + 0.9, b1 - 0.5, a1 - 0.1, b1 - 0.1, 22, 23, top=MAG, left=MAG_D, right=MAG_DD, outline=False)
        for u in (a0 + 0.95, a1 - 0.15):
            ln(d, P(u, b1 - 0.12, 22), P(u, b1 - 0.12, 30), A.WOOD_D)
        A.box(iso, d, a0 + 0.9, b1 - 0.5, a1 - 0.1, b1 - 0.1, 30, 31, top=MAG, left=MAG_D, right=MAG_DD, outline=False)
        with A.prop(d, "palm", a0, b1, h=20):
            A.palm(d, round(P(a0, b1)[0]) - 2, round(P(a0, b1)[1]), 0.8)
    elif kind == "barracks":
        # a walled compound with sloping walls, a gate and a drill yard
        battered(iso, d, a0, b0, a1, b0 + 1.0, 0, 30, 0.08, W, Wl, Wd)
        cornice(iso, d, a0, b0, a1, b0 + 1.0, 30, 0.08)
        A.poly(d, [P(a0, b0 + 1.0), P(a1, b0 + 1.0), P(a1, b1), P(a0, b1)], L((206, 182, 132)))
        battered(iso, d, a0, b1 - 0.25, a1, b1, 0, 14, 0.04, W, Wl, Wd)
        battered(iso, d, a1 - 0.25, b0 + 1.0, a1, b1, 0, 14, 0.04, W, Wl, Wd)
        A.face_rect(iso, d, "L", a0, b1 - 0.25, a1, b1, 0.4, 0.6, 0, 12, A.DARK)
        for s in (0.12, 0.25, 0.75, 0.88):
            A.face_rect(iso, d, "L", a0, b1 - 0.25, a1, b1, s, s + 0.07, 4, 10, MAG)
        pennant(iso, d, a0 + 0.3, b0 + 0.5, 30, 50)
        pennant(iso, d, a1 - 0.3, b0 + 0.5, 30, 50)
    elif kind == "range":
        # a covered colonnade at the back on papyrus columns, an open court with targets in front
        A.box(iso, d, a0, b0, a1, b0 + 0.4, 0, 22, top=W, left=Wl, right=Wd)
        roof = [P(a0, b0, 22), P(a1, b0, 22), P(a1, b0 + 1.1, 22), P(a0, b0 + 1.1, 22)]
        A.poly(d, roof, L(W)); outline_poly(d, roof)
        A.box(iso, d, a0, b0 + 1.0, a1, b0 + 1.12, 18, 23, top=W, left=BLUE, right=BLUE_D, outline=False)
        for k in range(5):
            column(iso, d, a0 + 0.15 + k * (a1 - a0 - 0.3) / 4, b0 + 1.05, 0, 18, PLASTER_D, (90, 160, 110))
        for (u, v) in ((a0 + 0.7, b1 - 0.5), (a1 - 0.7, b1 - 0.5)):
            ln(d, P(u, v, 0), P(u, v, 8), A.WOOD_D, 2)
            x, y = P(u, v, 12)
            with A.prop(d, "target", u, v, h=18):
                d.ellipse([x - 6, y - 6, x + 6, y + 6], fill=L((214, 184, 96)), outline=L(A.OUT))
                d.ellipse([x - 3, y - 3, x + 3, y + 3], fill=L(MAG))
        battered(iso, d, a0, b1 - 0.2, a1, b1, 0, 8, 0.03, W, Wl, Wd)
        pennant(iso, d, a1 - 0.2, b0 + 1.0, 22, 40)
    elif kind == "storehouse":
        # beehive granaries on a raised platform, a ladder up
        A.box(iso, d, a0, b0, a1, b1, 0, 6, top=Wd, left=Wl, right=Wd)
        for (u, v) in ((0.6, 0.6), (1.4, 0.6), (0.6, 1.4), (1.4, 1.4)):
            dome(iso, d, u, v, 0.42, 26, PLASTER, PLASTER_D, 6)
            x, y = P(u, v, 30)
            with A.prop(d, "dome", u, v, 6, h=26):
                d.rectangle([x - 1, y - 2, x + 2, y], fill=L(A.DARK))
        ln(d, P(1.4, 1.85, 0), P(1.4, 1.85, 24), A.WOOD_D)
        ln(d, P(1.6, 1.85, 0), P(1.6, 1.85, 24), A.WOOD_D)
        for z in range(3, 24, 4):
            ln(d, P(1.4, 1.85, z), P(1.6, 1.85, z), A.WOOD_L)
        pennant(iso, d, a0 + 0.1, b1 - 0.1, 0, 30)
    elif kind == "smithy":
        battered(iso, d, a0, b0, a1, b1, 0, 22, 0.06, W, Wl, Wd)
        cornice(iso, d, a0, b0, a1, b1, 22, 0.06)
        for s in (0.2, 0.45, 0.7):
            column(iso, d, a0 + (a1 - a0) * s + 0.1, b1 + 0.05, 0, 20, PLASTER_D, (90, 160, 110))
        A.face_rect(iso, d, "L", a0, b0, a1, b1, 0.1, 0.9, 0, 16, (90, 60, 40))
        A.face_rect(iso, d, "L", a0, b0, a1, b1, 0.35, 0.6, 2, 8, (236, 120, 40))
        A.box(iso, d, a0 + 0.2, b0 + 0.2, a0 + 0.5, b0 + 0.5, 22, 36, top=GREY, left=GREY_L, right=GREY_D)
        x, y = P(a0 + 0.35, b0 + 0.35, 36)
        with A.prop(d, "smoke", a0 + 0.35, b0 + 0.35, 36, h=18):
            for k in range(3):
                d.ellipse([x - 3 + k * 2, y - 6 - k * 6, x + 3 + k * 2, y - k * 6], fill=(150, 150, 150, 170))
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.5, 6, 20)
    elif kind == "tower":
        a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
        battered(iso, d, a0, b0, a1, b1, 0, 58, 0.14, W, Wl, Wd)
        cornice(iso, d, a0, b0, a1, b1, 58, 0.14)
        A.face_rect(iso, d, "L", a0 + 0.14, b0, a1 - 0.14, b1 - 0.14, 0.35, 0.65, 40, 48, A.DARK)
        A.face_rect(iso, d, "L", a0, b0, a1, b1, 0.35, 0.65, 0, 12, A.DARK)
        pennant(iso, d, (a0 + a1) / 2, (b0 + b1) / 2, 58, 74)
    else:
        return False
    return True


def babylonians(kind, iso, d, n, img):
    a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
    P = iso.p
    W, Wl, Wd, R = A.WALL, A.WALL_L, A.WALL_D, A.ROOF
    if kind == "tc":
        # Ishtar Gate: two blue glazed towers with stepped battlements, an arched gate, a palace behind
        A.box(iso, d, a0, b0, a1, b1 - 0.8, 0, 32, top=R, left=Wl, right=Wd)
        stepped_merlons(iso, d, a0, b0, a1, b1 - 0.8, 32)
        A.box(iso, d, a0 + 0.9, b1 - 0.8, a1 - 0.9, b1, 0, 30, top=R, left=BLUE, right=BLUE_D)
        glazed_front(iso, d, a0 + 0.9, b1 - 0.8, a1 - 0.9, b1, 0, 30, animals=False)
        arch_door(iso, d, "L", a0 + 0.9, b1 - 0.8, a1 - 0.9, b1, 0.25, 0.5, 20, GOLD_D)
        for (u0, u1) in ((a0, a0 + 0.9), (a1 - 0.9, a1)):
            A.box(iso, d, u0, b1 - 0.9, u1, b1, 0, 46, top=R, left=BLUE, right=BLUE_D)
            glazed_front(iso, d, u0, b1 - 0.9, u1, b1, 0, 46)
            stepped_merlons(iso, d, u0, b1 - 0.9, u1, b1, 46, 0.3, BLUE_L, BLUE_D)
        A.banner(iso, d, "R", a0, b0, a1, b1 - 0.8, 0.4, 8, 28)
    elif kind == "house":
        # a courtyard house: blank mud walls, stepped parapet, blue door frame, a palm in the court
        A.box(iso, d, a0, b0, a1, b1, 0, 24, top=R, left=Wl, right=Wd)
        A.poly(d, [P(a0 + 0.5, b0 + 0.5, 24), P(a1 - 0.5, b0 + 0.5, 24), P(a1 - 0.5, b1 - 0.5, 24), P(a0 + 0.5, b1 - 0.5, 24)], L((150, 112, 74)))
        stepped_merlons(iso, d, a0, b0, a1, b1, 24, 0.35)
        A.face_rect(iso, d, "L", a0, b0, a1, b1, 0.38, 0.62, 0, 16, BLUE)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.42, 0.16, 13)
        A.face_rect(iso, d, "R", a0, b0, a1, b1, 0.2, 0.8, 18, 21, MAG)
        with A.prop(d, "palm", n / 2, n / 2, 24, h=20):
            A.palm(d, round(P(n / 2, n / 2, 24)[0]), round(P(n / 2, n / 2, 24)[1]), 0.8)
    elif kind == "barracks":
        A.box(iso, d, a0, b0, a1, b1, 0, 30, top=R, left=Wl, right=Wd)
        A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, 16, 26, BLUE)
        A.face_rect(iso, d, "R", a0, b0, a1, b1, 0, 1, 16, 26, BLUE_D)
        for s in range(1, 8):
            A.face_rect(iso, d, "L", a0, b0, a1, b1, s / 8 - 0.02, s / 8 + 0.02, 19, 23, GOLD)
            A.face_rect(iso, d, "R", a0, b0, a1, b1, s / 8 - 0.02, s / 8 + 0.02, 19, 23, GOLD)
        stepped_merlons(iso, d, a0, b0, a1, b1, 30)
        arch_door(iso, d, "L", a0, b0, a1, b1, 0.42, 0.16, 16, GOLD_D)
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.3, 4, 14)
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.65, 4, 14)
    elif kind == "range":
        A.box(iso, d, a0, b0, a1, b0 + 1.0, 0, 24, top=R, left=Wl, right=Wd)
        stepped_merlons(iso, d, a0, b0, a1, b0 + 1.0, 24)
        A.face_rect(iso, d, "L", a0, b0, a1, b0 + 1.0, 0, 1, 12, 18, BLUE)
        A.box(iso, d, a0, b1 - 0.2, a1, b1, 0, 10, top=R, left=Wl, right=Wd)
        A.box(iso, d, a1 - 0.2, b0 + 1.0, a1, b1, 0, 10, top=R, left=Wl, right=Wd)
        for (u, v) in ((a0 + 0.6, b0 + 1.5), (a0 + 1.4, b0 + 1.5)):
            x, y = P(u, v, 12)
            ln(d, P(u, v, 0), P(u, v, 8), A.WOOD_D, 2)
            with A.prop(d, "target", u, v, h=18):
                d.ellipse([x - 6, y - 6, x + 6, y + 6], fill=L((214, 184, 96)), outline=L(A.OUT))
                d.ellipse([x - 3, y - 3, x + 3, y + 3], fill=L(MAG))
    elif kind == "storehouse":
        # a granary with a vaulted mud-brick roof
        A.box(iso, d, a0, b0, a1, b1, 0, 16, top=R, left=Wl, right=Wd)
        for k in range(6):
            t = k / 5
            z = 16 + 10 * math.sin(math.pi * (0.5 + t * 0.5)) if False else 16 + 10 * math.sin(math.pi * t / 2 + math.pi / 2)
        vault_l = [P(a0, b1, 16)]
        vault_r = []
        steps = 8
        for k in range(steps + 1):
            t = k / steps
            v = b1 - (b1 - b0) * t
            z = 16 + 12 * math.sin(math.pi * t)
            vault_l.append(P(a1, v, z))
        A.poly(d, [P(a0, b1, 16)] + [P(a0 + 0.001, b1 - (b1 - b0) * k / steps, 16 + 12 * math.sin(math.pi * k / steps)) for k in range(steps + 1)]
               + [P(a1, b0, 16)] + [P(a1, b1 - (b1 - b0) * k / steps, 16 + 12 * math.sin(math.pi * k / steps)) for k in range(steps, -1, -1)], L(R))
        A.poly(d, [P(a1, b1 - (b1 - b0) * k / steps, 16 + 12 * math.sin(math.pi * k / steps)) for k in range(steps + 1)] + [P(a1, b0, 16), P(a1, b1, 16)], L(Wd))
        for k in range(steps):
            ln(d, P(a1, b1 - (b1 - b0) * k / steps, 16 + 12 * math.sin(math.pi * k / steps)), P(a1, b1 - (b1 - b0) * (k + 1) / steps, 16 + 12 * math.sin(math.pi * (k + 1) / steps)), A.OUT)
        ln(d, P(a0, b1, 16), P(a1, b1, 16), A.OUT)
        A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, 10, 14, BLUE)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.4, 0.2, 10)
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.5, 2, 12)
    elif kind == "smithy":
        A.box(iso, d, a0, b0, a1, b1, 0, 22, top=R, left=Wl, right=Wd)
        stepped_merlons(iso, d, a0, b0, a1, b1, 22)
        A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, 14, 18, BLUE)
        arch_door(iso, d, "L", a0, b0, a1, b1, 0.3, 0.22, 13)
        A.face_rect(iso, d, "R", a0, b0, a1, b1, 0.15, 0.35, 2, 10, (236, 120, 40))
        A.box(iso, d, a0 + 0.2, b0 + 0.2, a0 + 0.55, b0 + 0.55, 22, 38, top=Wd, left=Wl, right=Wd)
        x, y = P(a0 + 0.37, b0 + 0.37, 38)
        with A.prop(d, "smoke", a0 + 0.37, b0 + 0.37, 38, h=18):
            for k in range(3):
                d.ellipse([x - 3 + k * 2, y - 6 - k * 6, x + 3 + k * 2, y - k * 6], fill=(150, 150, 150, 170))
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.6, 4, 12)
    elif kind == "temple":
        # Etemenanki: a three-stage ziggurat with a grand stairway up the front and a blue glazed shrine on top
        for k in range(3):
            inset = 0.15 + k * (n * 0.14)
            A.box(iso, d, inset, inset, n - inset, n - inset, k * 14, k * 14 + 14, top=R, left=Wl, right=Wd)
            for f in ("L", "R"):
                for s_ in range(1, 7):
                    A.face_rect(iso, d, f, inset, inset, n - inset, n - inset, s_ / 7 - 0.01, s_ / 7 + 0.01, k * 14 + 2, k * 14 + 12, Wd)
        # stairway: a lighter ramp of steps from the ground to the top terrace on the front face
        mid = n / 2
        for z in range(0, 42, 2):
            t = z / 42
            v = (n - 0.15) - t * (n * 0.28)
            A.box(iso, d, mid - 0.25, v - 0.12, mid + 0.25, v, z, z + 2, top=(232, 196, 146), left=(216, 178, 128), right=(180, 142, 98), outline=False)
        ln(d, P(mid - 0.25, n - 0.15, 0), P(mid - 0.25, n - 0.15 - n * 0.28, 42), A.OUT)
        ln(d, P(mid + 0.25, n - 0.15, 0), P(mid + 0.25, n - 0.15 - n * 0.28, 42), A.OUT)
        A.box(iso, d, n * 0.38, n * 0.38, n * 0.62, n * 0.62, 42, 58, top=BLUE_L, left=BLUE, right=BLUE_D)
        A.face_rect(iso, d, "L", n * 0.38, n * 0.38, n * 0.62, n * 0.62, 0, 1, 52, 55, GOLD)
        A.face_rect(iso, d, "R", n * 0.38, n * 0.38, n * 0.62, n * 0.62, 0, 1, 52, 55, GOLD)
        A.face_rect(iso, d, "L", n * 0.38, n * 0.38, n * 0.62, n * 0.62, 0.35, 0.65, 42, 50, A.DARK)
        A.banner(iso, d, "R", 0.15, 0.15, n - 0.15, n - 0.15, 0.3, 2, 12)
        A.banner(iso, d, "R", 0.15, 0.15, n - 0.15, n - 0.15, 0.7, 2, 12)
    elif kind == "tower":
        a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
        A.box(iso, d, a0, b0, a1, b1, 0, 56, top=A.ROOF, left=BLUE, right=BLUE_D)
        glazed_front(iso, d, a0, b0, a1, b1, 8, 50)
        stepped_merlons(iso, d, a0, b0, a1, b1, 56, 0.24, BLUE_L, BLUE_D)
        arch_door(iso, d, "L", a0, b0, a1, b1, 0.3, 0.4, 12, GOLD_D)
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.3, 30, 46)
    else:
        return False
    return True


def assyrians(kind, iso, d, n, img):
    a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
    P = iso.p
    W, Wl, Wd, R = A.WALL, A.WALL_L, A.WALL_D, A.ROOF
    t = 0.55   # corner tower size

    def fortress(a0, b0, a1, b1, zt, towers=True, zt2=12):
        # a stone platform, walls with battlements, towers at the corners (back tower first)
        A.box(iso, d, a0 - 0.05, b0 - 0.05, a1 + 0.05, b1 + 0.05, 0, 6, top=GREY_L, left=GREY_L, right=GREY)
        if towers:
            corner_tower(iso, d, a1 - t, b0, a1, b0 + t, zt + zt2, R, Wl, Wd)
        A.box(iso, d, a0, b0, a1, b1, 6, zt, top=R, left=Wl, right=Wd)
        for f in ("L", "R"):
            for k in range(1, 9):
                A.face_rect(iso, d, f, a0, b0, a1, b1, k / 9 - 0.012, k / 9 + 0.012, 8, zt - 2, Wd)
        A.crenels(iso, d, a0, b0, a1, b1, zt, 0.22)
        if towers:
            corner_tower(iso, d, a0, b1 - t, a0 + t, b1, zt + zt2, R, Wl, Wd)
            corner_tower(iso, d, a1 - t, b1 - t, a1, b1, zt + zt2, R, Wl, Wd)

    if kind == "tc":
        fortress(a0, b0, a1, b1, 36, True, 16)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.42, 0.16, 22)
        statue(iso, d, a0 + (a1 - a0) * 0.3, b1 + 0.02, 18, GREY_L, GREY, wings=True)
        statue(iso, d, a0 + (a1 - a0) * 0.6, b1 + 0.02, 18, GREY_L, GREY, wings=True)
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.3, 10, 32)
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.55, 10, 32)
        pennant(iso, d, a1 - t / 2, b1 - t / 2, 52, 68)
    elif kind == "house":
        fortress(a0, b0, a1, b1, 22, False)
        corner_tower(iso, d, a1 - 0.6, b1 - 0.6, a1, b1, 32, R, Wl, Wd)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.25, 0.16, 14)
        A.box(iso, d, a0 + 0.2, b0 + 0.2, a0 + 0.9, b0 + 0.9, 22, 23, top=MAG, left=MAG_D, right=MAG_DD, outline=False)
    elif kind == "barracks":
        fortress(a0, b0, a1, b1, 30, True, 14)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.42, 0.16, 18)
        for s in (0.25, 0.6):
            A.banner(iso, d, "R", a0, b0, a1, b1, s, 10, 28)
    elif kind == "range":
        fortress(a0, b0, a1, b0 + 1.2, 24, False)
        corner_tower(iso, d, a0, b0 + 0.6, a0 + 0.6, b0 + 1.2, 36, R, Wl, Wd)
        A.box(iso, d, a0, b1 - 0.2, a1, b1, 0, 10, top=R, left=Wl, right=Wd)
        A.crenels(iso, d, a0, b1 - 0.2, a1, b1, 10, 0.22)
        x, y = P(a0 + 1.5, b0 + 1.7, 10)
        ln(d, P(a0 + 1.5, b0 + 1.7, 0), P(a0 + 1.5, b0 + 1.7, 6), A.WOOD_D, 2)
        with A.prop(d, "target", a0 + 1.5, b0 + 1.7, h=18):
            d.ellipse([x - 6, y - 6, x + 6, y + 6], fill=L((214, 184, 96)), outline=L(A.OUT))
            d.ellipse([x - 3, y - 3, x + 3, y + 3], fill=L(MAG))
        A.banner(iso, d, "R", a0, b0, a1, b0 + 1.2, 0.5, 8, 20)
    elif kind == "storehouse":
        fortress(a0, b0, a1, b1, 24, False)
        for f in ("L", "R"):
            for s in (0.0, 0.48, 0.92):
                A.face_rect(iso, d, f, a0, b0, a1, b1, s, s + 0.08, 6, 24, Wl if f == "L" else W)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.6, 0.2, 14)
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.6, 8, 20)
    elif kind == "smithy":
        fortress(a0, b0, a1, b1, 22, False)
        A.face_rect(iso, d, "R", a0, b0, a1, b1, 0.15, 0.4, 7, 15, (236, 120, 40))
        A.door(iso, d, "L", a0, b0, a1, b1, 0.3, 0.18, 14)
        A.box(iso, d, a0 + 0.2, b0 + 0.2, a0 + 0.55, b0 + 0.55, 22, 40, top=GREY, left=GREY_L, right=GREY_D)
        x, y = P(a0 + 0.37, b0 + 0.37, 40)
        with A.prop(d, "smoke", a0 + 0.37, b0 + 0.37, 40, h=18):
            for k in range(3):
                d.ellipse([x - 3 + k * 2, y - 6 - k * 6, x + 3 + k * 2, y - k * 6], fill=(150, 150, 150, 170))
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.6, 8, 18)
    elif kind == "tower":
        a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
        # stone plinth first, the solid brick shaft standing on it
        A.box(iso, d, a0 - 0.05, b0 - 0.05, a1 + 0.05, b1 + 0.05, 0, 8, top=GREY_L, left=GREY_L, right=GREY)
        A.box(iso, d, a0, b0, a1, b1, 8, 52, top=R, left=Wl, right=Wd)
        # an overhanging fighting top
        A.box(iso, d, a0 - 0.08, b0 - 0.08, a1 + 0.08, b1 + 0.08, 52, 60, top=R, left=Wl, right=Wd)
        A.crenels(iso, d, a0 - 0.08, b0 - 0.08, a1 + 0.08, b1 + 0.08, 60, 0.2)
        A.windows(iso, d, "L", a0, b0, a1, b1, [0.45], 36, 44)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.38, 0.24, 14)
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.1, 14, 40)
    elif kind == "temple":
        # a ziggurat whose terraces are painted in bands (white, black, red, blue) with a gilded shrine
        bands = [(236, 230, 214), (70, 64, 60), (176, 70, 52), BLUE]
        for s in range(4):
            inset = 0.15 + s * (n * 0.11)
            c = bands[s]
            A.box(iso, d, inset, inset, n - inset, n - inset, s * 12, s * 12 + 12, top=c, left=c, right=tuple(int(v * 0.75) for v in c))
            A.crenels(iso, d, inset, inset, n - inset, n - inset, s * 12 + 12, 0.3)
        A.box(iso, d, n * 0.43, n * 0.43, n * 0.57, n * 0.57, 48, 58, top=GOLD, left=GOLD, right=GOLD_D)
        A.door(iso, d, "L", 0.15, 0.15, n - 0.15, n - 0.15, 0.44, 0.12, 10)
        A.banner(iso, d, "R", 0.15, 0.15, n - 0.15, n - 0.15, 0.5, 1, 10)
    else:
        return False
    return True


def hittites(kind, iso, d, n, img):
    a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
    P = iso.p
    R = A.ROOF

    def stone_house(a0, b0, a1, b1, zs, zt):
        A.box(iso, d, a0, b0, a1, b1, 0, zs, top=GREY_L, left=GREY_L, right=GREY)
        cyclopean(iso, d, a0, b0, a1, b1, 0, zs, 2 if zs < 18 else 3)
        if zt > zs:
            # upper storey of timber and plaster, overhanging a little
            A.box(iso, d, a0 - 0.05, b0 - 0.05, a1 + 0.05, b1 + 0.05, zs, zt, top=R, left=A.WALL_L, right=A.WALL_D)
            timber_frame(iso, d, a0 - 0.05, b0 - 0.05, a1 + 0.05, b1 + 0.05, zs, zt)
            A.box(iso, d, a0 - 0.1, b0 - 0.1, a1 + 0.1, b1 + 0.1, zt, zt + 2, top=A.WOOD_L, left=A.WOOD, right=A.WOOD_D)

    if kind == "tc":
        # a citadel: cyclopean walls, a projecting tower each side of a round-arched lion gate
        stone_house(a0, b0, a1, b1, 22, 36)
        for (u0, u1) in ((a0 - 0.05, a0 + 0.75), (a1 - 0.75, a1 + 0.05)):
            A.box(iso, d, u0, b1 - 0.75, u1, b1 + 0.05, 0, 46, top=GREY_L, left=GREY_L, right=GREY)
            cyclopean(iso, d, u0, b1 - 0.75, u1, b1 + 0.05, 0, 46, 5)
            A.crenels(iso, d, u0, b1 - 0.75, u1, b1 + 0.05, 46, 0.25)
        arch_door(iso, d, "L", a0, b0, a1, b1, 0.38, 0.24, 22, GREY_D)
        statue(iso, d, a0 + (a1 - a0) * 0.3, b1 + 0.02, 12, (214, 190, 140), (170, 146, 100))
        statue(iso, d, a0 + (a1 - a0) * 0.6, b1 + 0.02, 12, (214, 190, 140), (170, 146, 100))
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.45, 22, 34)
        pennant(iso, d, a1 - 0.35, b1 - 0.35, 46, 62)
    elif kind == "house":
        stone_house(a0, b0, a1, b1, 12, 26)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.45, 0.18, 11)
        A.windows(iso, d, "R", a0 - 0.05, b0 - 0.05, a1 + 0.05, b1 + 0.05, [0.3, 0.65], 17, 21)
        A.box(iso, d, a0 + 0.2, b1 - 0.5, a1 - 0.2, b1 - 0.1, 28, 29, top=MAG, left=MAG_D, right=MAG_DD, outline=False)
    elif kind == "barracks":
        stone_house(a0, b0, a1, b1, 24, 24)
        A.crenels(iso, d, a0, b0, a1, b1, 24, 0.25)
        A.box(iso, d, a1 - 0.7, b1 - 0.7, a1 + 0.05, b1 + 0.05, 0, 40, top=GREY_L, left=GREY_L, right=GREY)
        cyclopean(iso, d, a1 - 0.7, b1 - 0.7, a1 + 0.05, b1 + 0.05, 0, 40, 4)
        A.box(iso, d, a1 - 0.75, b1 - 0.75, a1 + 0.1, b1 + 0.1, 40, 48, top=R, left=A.WALL_L, right=A.WALL_D)
        timber_frame(iso, d, a1 - 0.75, b1 - 0.75, a1 + 0.1, b1 + 0.1, 40, 48)
        arch_door(iso, d, "L", a0, b0, a1, b1, 0.3, 0.18, 16, GREY_D)
        A.banner(iso, d, "R", a0, b0, a1, b1, 0.25, 8, 22)
    elif kind == "range":
        stone_house(a0, b0, a1, b0 + 1.0, 14, 14)
        # a timber shed roof on posts
        for k in range(4):
            ln(d, P(a0 + 0.1 + k * (a1 - a0 - 0.2) / 3, b1 - 0.1, 0), P(a0 + 0.1 + k * (a1 - a0 - 0.2) / 3, b1 - 0.1, 16), A.WOOD_D, 2)
        roof = [P(a0, b0 + 1.0, 20), P(a1, b0 + 1.0, 20), P(a1, b1, 16), P(a0, b1, 16)]
        A.poly(d, roof, L(A.WOOD_L)); outline_poly(d, roof)
        for k in range(1, 6):
            ln(d, P(a0 + k * (a1 - a0) / 6, b0 + 1.0, 20), P(a0 + k * (a1 - a0) / 6, b1, 16), A.WOOD)
        x, y = P(a0 + 0.8, b1 - 0.6, 8)
        d.ellipse([x - 6, y - 6, x + 6, y + 6], fill=L((214, 184, 96)), outline=L(A.OUT))
        d.ellipse([x - 3, y - 3, x + 3, y + 3], fill=L(MAG))
    elif kind == "storehouse":
        stone_house(a0, b0, a1, b1, 16, 16)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.3, 0.2, 12)
        # big storage jars (pithoi) outside
        for (u, v) in ((a1 + 0.02, b0 + 0.4), (a1 + 0.02, b0 + 0.9), (a0 + 1.2, b1 + 0.02)):
            x, y = P(u, v, 0)
            d.ellipse([x - 5, y - 13, x + 5, y], fill=L((196, 120, 76)), outline=L(A.OUT))
            d.rectangle([x - 2, y - 15, x + 2, y - 12], fill=L((170, 100, 62)), outline=L(A.OUT))
            ln(d, (x - 4, y - 8), (x + 4, y - 8), MAG)
    elif kind == "smithy":
        stone_house(a0, b0, a1, b1, 14, 24)
        A.face_rect(iso, d, "R", a0, b0, a1, b1, 0.15, 0.4, 2, 10, (236, 120, 40))
        A.door(iso, d, "L", a0, b0, a1, b1, 0.3, 0.18, 12)
        A.box(iso, d, a0 + 0.2, b0 + 0.2, a0 + 0.55, b0 + 0.55, 26, 40, top=GREY, left=GREY_L, right=GREY_D)
        x, y = P(a0 + 0.37, b0 + 0.37, 40)
        with A.prop(d, "smoke", a0 + 0.37, b0 + 0.37, 40, h=18):
            for k in range(3):
                d.ellipse([x - 3 + k * 2, y - 6 - k * 6, x + 3 + k * 2, y - k * 6], fill=(150, 150, 150, 170))
        A.banner(iso, d, "R", a0 - 0.05, b0 - 0.05, a1 + 0.05, b1 + 0.05, 0.6, 16, 23)
    elif kind == "tower":
        a0, b0, a1, b1 = 0.12, 0.12, n - 0.12, n - 0.12
        A.box(iso, d, a0, b0, a1, b1, 0, 46, top=GREY_L, left=GREY_L, right=GREY)
        cyclopean(iso, d, a0, b0, a1, b1, 0, 46, 5)
        A.box(iso, d, a0 - 0.06, b0 - 0.06, a1 + 0.06, b1 + 0.06, 46, 58, top=R, left=A.WALL_L, right=A.WALL_D)
        timber_frame(iso, d, a0 - 0.06, b0 - 0.06, a1 + 0.06, b1 + 0.06, 46, 58)
        A.crenels(iso, d, a0 - 0.06, b0 - 0.06, a1 + 0.06, b1 + 0.06, 58, 0.2)
        arch_door(iso, d, "L", a0, b0, a1, b1, 0.3, 0.4, 12)
        A.banner(iso, d, "R", a0 - 0.06, b0 - 0.06, a1 + 0.06, b1 + 0.06, 0.3, 48, 56)
    else:
        return False
    return True


TRAV = (236, 228, 208); TRAV_L = (248, 242, 226); TRAV_D = (204, 192, 166)     # travertine / marble
TILE_R = (182, 78, 50); TILE_D = (140, 56, 36); TILE_L = (212, 110, 74)         # terracotta roof tiles


def gable(iso, d, a0, b0, a1, b1, z, h, along="v", pediment=TRAV, tiles=True):
    """A tiled pitched roof. along="v": the ridge runs front to back and the triangular pediment faces the
    viewer's left (the L face); along="u": the ridge runs left to right, the gable end faces right."""
    P = iso.p
    if along == "v":
        m = (a0 + a1) / 2
        back = [P(a0, b0, z), P(m, b0, z + h), P(m, b1, z + h), P(a0, b1, z)]
        right = [P(m, b0, z + h), P(a1, b0, z), P(a1, b1, z), P(m, b1, z + h)]
        A.poly(d, back, L(TILE_L)); outline_poly(d, back)
        A.poly(d, right, L(TILE_R)); outline_poly(d, right)
        if tiles:
            for k in range(1, 8):
                t = k / 8
                ln(d, P(m + (a1 - m) * t, b0, z + h * (1 - t)), P(m + (a1 - m) * t, b1, z + h * (1 - t)), TILE_D)
        tri = [P(a0, b1, z), P(a1, b1, z), P(m, b1, z + h)]
        A.poly(d, tri, L(pediment)); outline_poly(d, tri)
        return tri
    m = (b0 + b1) / 2
    front = [P(a0, b1, z), P(a1, b1, z), P(a1, m, z + h), P(a0, m, z + h)]
    A.poly(d, front, L(TILE_R)); outline_poly(d, front)
    if tiles:
        for k in range(1, 6):
            u = a0 + (a1 - a0) * k / 6
            ln(d, P(u, b1, z), P(u, m, z + h), TILE_D)
    tri = [P(a1, b1, z), P(a1, b0, z), P(a1, m, z + h)]
    A.poly(d, tri, L(pediment)); outline_poly(d, tri)
    return tri


def romans(kind, iso, d, n, img):
    a0, b0, a1, b1 = 0.15, 0.15, n - 0.15, n - 0.15
    P = iso.p
    if kind == "tc":
        # the forum basilica: a stepped podium, a columned portico under a red-tiled pediment
        A.box(iso, d, a0, b0, a1, b1, 0, 6, top=TRAV_D, left=TRAV, right=TRAV_D)
        for k in range(3):     # front steps
            A.box(iso, d, a0 + 0.6, b1 - 0.02 + k * 0.1, a1 - 0.6, b1 + 0.08 + k * 0.1, 0, 6 - k * 2, top=TRAV_L, left=TRAV, right=TRAV_D, outline=False)
        A.box(iso, d, a0 + 0.15, b0 + 0.1, a1 - 0.15, b1 - 0.7, 6, 34, top=TRAV, left=TRAV_L, right=TRAV_D)
        A.windows(iso, d, "R", a0 + 0.15, b0 + 0.1, a1 - 0.15, b1 - 0.7, [0.25, 0.5, 0.75], 22, 28)
        A.face_rect(iso, d, "L", a0 + 0.15, b0 + 0.1, a1 - 0.15, b1 - 0.7, 0.4, 0.6, 6, 22, A.DARK)
        for k in range(6):
            column(iso, d, a0 + 0.2 + k * (a1 - a0 - 0.4) / 5, b1 - 0.12, 6, 32, TRAV_L, TRAV_D, 0.09)
        A.box(iso, d, a0 + 0.1, b0 + 0.05, a1 - 0.1, b1, 32, 36, top=TRAV, left=TRAV_L, right=TRAV_D)
        tri = gable(iso, d, a0 + 0.1, b0 + 0.05, a1 - 0.1, b1, 36, 18, "v")
        x, y = P((a0 + a1) / 2, b1, 42)
        d.ellipse([x - 3, y - 3, x + 3, y + 3], fill=L(MAG), outline=L(A.OUT))
        x, y = P((a0 + a1) / 2, b1, 54)
        d.rectangle([x - 1, y - 6, x + 1, y], fill=L(GOLD))          # gilded acroterion
        pennant(iso, d, a1 - 0.1, b0 + 0.1, 36, 60)
        statue(iso, d, a0 + 0.2, b1 + 0.25, 12, (214, 206, 190), (170, 162, 146))
    elif kind == "house":
        # a domus: white plaster, a red-tiled roof, a shuttered window, an awning in the player's colour
        A.box(iso, d, a0, b0, a1, b1, 0, 20, top=TRAV, left=TRAV_L, right=TRAV_D)
        A.door(iso, d, "L", a0, b0, a1, b1, 0.45, 0.16, 12)
        A.windows(iso, d, "R", a0, b0, a1, b1, [0.3, 0.62], 12, 16)
        A.face_rect(iso, d, "L", a0, b0, a1, b1, 0, 1, 0, 3, TILE_D)        # a red dado along the bottom
        gable(iso, d, a0 - 0.08, b0 - 0.08, a1 + 0.08, b1 + 0.08, 20, 13, "u")
        A.box(iso, d, a0 + 0.3, b1, a0 + 0.75, b1 + 0.25, 12, 13, top=MAG, left=MAG_D, right=MAG_DD, outline=False)
    elif kind == "temple":
        # a classical temple on a high podium: a stair, a deep porch of columns, a gilded pediment
        A.box(iso, d, a0, b0, a1, b1, 0, 12, top=TRAV_D, left=TRAV, right=TRAV_D)
        for k in range(4):
            A.box(iso, d, a0 + 0.55, b1 - 0.05 + k * 0.1, a1 - 0.55, b1 + 0.05 + k * 0.1, 0, 12 - k * 3, top=TRAV_L, left=TRAV, right=TRAV_D, outline=False)
        A.box(iso, d, a0 + 0.3, b0 + 0.2, a1 - 0.3, b1 - 1.0, 12, 40, top=TRAV, left=TRAV_L, right=TRAV_D)
        for row in (b1 - 0.55, b1 - 0.12):
            for k in range(5):
                column(iso, d, a0 + 0.25 + k * (a1 - a0 - 0.5) / 4, row, 12, 40, TRAV_L, TRAV_D, 0.1)
        for k in range(4):
            column(iso, d, a1 - 0.15, b0 + 0.35 + k * (b1 - b0 - 0.9) / 3, 12, 40, TRAV_L, TRAV_D, 0.1)
        A.box(iso, d, a0 + 0.1, b0 + 0.1, a1 - 0.1, b1, 40, 45, top=TRAV, left=GOLD, right=GOLD_D)
        tri = gable(iso, d, a0 + 0.1, b0 + 0.1, a1 - 0.1, b1, 45, 20, "v")
        x, y = P((a0 + a1) / 2, b1, 51)
        d.polygon([(x - 7, y + 3), (x + 7, y + 3), (x, y - 3)], fill=L(MAG))
        x, y = P((a0 + a1) / 2, b1, 65)
        d.ellipse([x - 2, y - 4, x + 2, y], fill=L(GOLD), outline=L(GOLD_D))
    elif kind == "barracks":
        # a castrum: stone walls with battlements, a gate, the legion's tents and its gilded eagle standard
        A.box(iso, d, a0, b0, a1, b1, 0, 3, top=(170, 150, 110), left=TRAV_D, right=TRAV_D, outline=False)
        for (u0, v0, u1, v1) in ((a0, b0, a1, b0 + 0.25), (a0, b0, a0 + 0.25, b1)):
            A.box(iso, d, u0, v0, u1, v1, 0, 20, top=TRAV_D, left=TRAV, right=TRAV_D)
            A.crenels(iso, d, u0, v0, u1, v1, 20, 0.25)
        for (u, v) in ((a0 + 0.9, b0 + 0.9), (a0 + 1.7, b0 + 0.9), (a0 + 0.9, b0 + 1.7)):
            ridge_tent(iso, d, u - 0.35, v - 0.3, u + 0.35, v + 0.3, 14, 4, (226, 214, 186), (190, 176, 146), (240, 232, 210), stripes=False)
        for (u0, v0, u1, v1) in ((a0, b1 - 0.25, a1, b1), (a1 - 0.25, b0, a1, b1)):
            A.box(iso, d, u0, v0, u1, v1, 0, 16, top=TRAV_D, left=TRAV, right=TRAV_D)
            A.crenels(iso, d, u0, v0, u1, v1, 16, 0.25)
        A.face_rect(iso, d, "L", a0, b1 - 0.25, a1, b1, 0.42, 0.58, 0, 12, A.DARK)
        for s in (0.25, 0.7):
            A.face_rect(iso, d, "L", a0, b1 - 0.25, a1, b1, s, s + 0.08, 4, 14, MAG)
        u, v = a1 - 0.5, b1 - 0.5
        ln(d, P(u, v, 16), P(u, v, 44), A.WOOD_D, 2)
        x, y = P(u, v, 46)
        d.polygon([(x - 5, y - 2), (x, y - 6), (x + 5, y - 2), (x, y + 1)], fill=L(GOLD), outline=L(GOLD_D))
    else:
        return False
    return True


CIV_BUILDERS = {"wanderers": wanderers, "egyptians": egyptians, "babylonians": babylonians,
                "assyrians": assyrians, "hittites": hittites, "romans": romans}


def build(civ, kind, n, h, stage):
    """Stage 2 (finished) in the civilization's own architecture; stage 1 is a half-built version."""
    fn = CIV_BUILDERS.get(civ)
    if fn is None or stage == 0:
        return None
    if civ == "wanderers" and kind == "tower":
        return None           # the brick watchtower is brick for everyone (the Wooden Watchtower is its own building)
    iso = A.Iso(n, h)
    img = iso.new()
    d = ImageDraw.Draw(img)
    A.pad(iso, d)
    if stage == 1:
        if civ != "wanderers":
            return None       # low walls and scaffolding in the civilization's own materials (gen_art default)
        # a camp going up: a frame of tent poles, a bundle of hides waiting
        P = iso.p
        a0, b0, a1, b1 = 0.2, 0.2, n - 0.2, n - 0.2
        hgt = 16 if kind != "tower" else 30
        for u, v in ((a0, b0), (a1, b0), (a0, b1), (a1, b1)):
            ln(d, P(u, v, 0), P(u, v, hgt), A.WOOD_D, 2)
        ln(d, P(a0, b1, hgt), P(a1, b1, hgt), A.WOOD)
        ln(d, P(a1, b1, hgt), P(a1, b0, hgt), A.WOOD)
        x, y = P(n / 2, n / 2, 0)
        d.ellipse([x - 9, y - 6, x + 9, y + 3], fill=L(HIDE), outline=L(A.OUT))
        ln(d, (x - 8, y - 2), (x + 8, y - 2), HIDE_D)
        ln(d, (x - 2, y - 6), (x - 2, y + 2), MAG)
        return img
    if not fn(kind, iso, d, n, img):
        return None
    A.texture_walls(img)
    return img
