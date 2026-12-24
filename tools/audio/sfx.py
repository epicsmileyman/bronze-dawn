"""Builds the game's sound effects and ambience loops from real CC0 recordings.

The recordings are not in this repository (sounds/CREDITS.md says where each one comes from). Put
them in one folder and run:
    python3 -I tools/audio/sfx.py <samples folder> [name ...]
    <samples>/lav       git clone https://github.com/lavenderdotpet/CC0-Public-Domain-Sounds
    <samples>/omarchy   git clone https://github.com/funcoder/omarchy-ambient
    <samples>/blanket   git clone https://github.com/rafaelmardojai/blanket
    <samples>/vsco      git clone https://github.com/sgossner/VSCO-2-CE
Every sound is a few recordings laid over each other: trimmed, darkened, faded and levelled.
"""
import os
import subprocess
import sys
import tempfile
import zlib
from math import gcd

import numpy as np
import soundfile as sf
from scipy.signal import butter, lfilter, resample_poly, sosfilt, sosfiltfilt

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "sounds")
SRC = ""
# where the short names below point to, inside the samples folder
SETS = {
    "wm": "lav/100-CC0-wood-metal-SFX/%s.ogg",
    "s2": "lav/100-cc0-sfx-2/sfx100v2_%s.ogg",
    "bf": "lav/75-cc0-breaking-falling-hit-sfx/bfh1_%s.ogg",
    "rp": "lav/80-CC0-RPG-SFX/%s.ogg",
    "mud": "lav/25-CC0-mud-sfx/mud_%s.ogg",
    "wet": "lav/40-cc0-water-splash-slime-sfx/%s.ogg",
    "ki": "lav/kenney_impactsounds/Audio/%s.ogg",
    "kr": "lav/kenney_rpgaudio/Audio/%s.ogg",
    "sw": "lav/Micro Pack - Organic Wooshes/%s.wav",
    "vc": "vsco/Strings/Cello Section/pizzT/pizzT_%s.wav",
}


# ------------------------------------------------------------------ tools
def filt(x, kind, hz, order=2):
    return sosfilt(butter(order, hz, kind, fs=SR, output="sos"), x, axis=0)


def dip(x, hz, db, q=0.8):
    """A peaking filter: takes db away around hz."""
    a = 10 ** (db / 40)
    w = 2 * np.pi * hz / SR
    al = np.sin(w) / (2 * q)
    b = [1 + al * a, -2 * np.cos(w), 1 - al * a]
    c = [1 + al / a, -2 * np.cos(w), 1 - al / a]
    return lfilter(np.array(b) / c[0], np.array(c) / c[0], x, axis=0)


def k_weight(x):
    """ITU-R BS.1770 weighting (44.1 kHz)."""
    x = lfilter([1.5308412300498355, -2.6509799951536985, 1.1690790799210682],
                [1.0, -1.6636551132560204, 0.7125954280732254], x, axis=0)
    return lfilter([1.0, -2.0, 1.0], [1.0, -1.9891696736297957, 0.9891990357870394], x, axis=0)


def momentary(x):
    """Loudest 400 ms, in LUFS (a shorter sound counts with silence around it)."""
    x = x[:, None] if x.ndim == 1 else x
    n = int(SR * 0.4)
    e = np.pad((k_weight(np.pad(x, ((0, n), (0, 0)))) ** 2).sum(1), (n, 0))
    c = np.cumsum(e)
    return -0.691 + 10 * np.log10((c[n:] - c[:-n]).max() / n + 1e-12)


def resample(x, sr, speed=1.0):
    up, down = SR * 1000, int(round(sr * speed * 1000))
    g = gcd(up, down)
    up, down = up // g, down // g
    if up > 2000:                          # odd ratios: near enough is fine
        k = up / 1000
        up, down = 1000, int(round(down / k))
    return resample_poly(x, up, down, axis=0)


_cache = {}


def load(name):
    if name not in _cache:
        s, f = name.split(":")
        x, sr = sf.read(os.path.join(SRC, SETS[s] % f), always_2d=True)
        _cache[name] = (x.mean(1), sr)
    return _cache[name]


def layer(name, gain=0.0, at=0.0, speed=1.0, lp=5000, hp=50, hold=0.08, fall=0.08, skip=0.0, soft=0.0015):
    """One recording: from its first hit (+ skip seconds), hold seconds as it is, then dying away
    (fall = time constant). gain in dB against the other layers."""
    x, sr = load(name)
    x = resample(x, sr, speed)
    a = np.abs(x)
    start = max(0, int(np.argmax(a > a.max() * 0.06)) - int(SR * 0.003)) + int(SR * skip)
    x = x[start:]
    x = filt(filt(x, "low", lp), "high", hp)
    t = np.arange(len(x)) / SR
    x = x * np.exp(-np.maximum(t - hold, 0) / fall) * np.minimum(t / soft, 1)
    n = min(len(x), int(SR * 0.03))        # level by the loudest 30 ms
    c = np.cumsum(np.concatenate([[0], x ** 2]))
    x = x / np.sqrt((c[n:] - c[:-n]).max() / n + 1e-12) * 10 ** (gain / 20)
    return np.concatenate([np.zeros(int(SR * at)), x])


def build(layers, lufs, top=6000, peak=-7.0):
    parts = [layer(**l) if isinstance(l, dict) else layer(*l[0], **l[1]) for l in layers]
    x = np.zeros(max(map(len, parts)))
    for p in parts:
        x[: len(p)] += p
    x = dip(filt(x, "low", top), 3200, -3)
    end = np.nonzero(np.abs(x) > np.abs(x).max() * 0.0012)[0][-1] + 1
    x = x[:end]
    f = min(len(x) // 3, int(SR * 0.03))
    x[-f:] *= np.cos(np.linspace(0, np.pi / 2, f)) ** 2
    x[:20] *= np.linspace(0, 1, 20)
    g = 10 ** ((lufs - momentary(x)) / 20)
    lim = 10 ** (peak / 20)
    x = x * g
    if np.abs(x).max() > lim:              # round off the odd sharp peak, never clip it
        k = lim * 0.6
        a = np.abs(x)
        x = np.where(a > k, np.sign(x) * (k + (lim - k) * np.tanh((a - k) / (lim - k))), x)
    return x


def L(name, gain=0.0, **kw):
    return dict(name=name, gain=gain, **kw)


# ------------------------------------------------------------------ the sounds
def chop():
    """An axe in a trunk: a dull wooden body, with a little bite of splitting wood."""
    body = [("wm:wood_hit_04", 1.0), ("s2:wood_hit_03", 0.95), ("wm:wood_slam_02", 1.05),
            ("bf:wood_hit_03", 0.92), ("wm:wood_hit_08", 1.12), ("rp:wood_03", 0.88)]
    bite = ["wm:wood_hit_06", "rp:wood_05", "kr:chop", "wm:wood_breaking_01", "rp:wood_05", "wm:wood_hit_06"]
    low = ["wm:wood_hit_09", "bf:wood_hit_02", "s2:wood_hit_02"] * 2
    return -28, 4200, [[L(b, 0, speed=s, lp=3800, hold=0.05, fall=0.05),
                        L(bite[i], -9, speed=0.85 + 0.03 * i, lp=4200, hold=0.03, fall=0.03),
                        L(low[i], -5, at=0.003, speed=0.9 + 0.03 * i, lp=900, hold=0.05, fall=0.05)]
                       for i, (b, s) in enumerate(body)]


def mine():
    """A pick on rock: a short stone knock, then a few crumbs."""
    hit = [("bf:rock_breaking_01", 0.8), ("bf:rock_falling_02", 0.85), ("s2:wood_hit_03", 1.25),
           ("bf:rock_falling_08", 0.62), ("bf:rock_breaking_01", 0.95), ("bf:rock_hit_01", 0.6)]
    crumbs = ["rp:stones_01", "rp:stones_04", "rp:stones_02", "s2:stones_01", "rp:stones_03", "bf:rock_falling_03"]
    low = ["wm:wood_hit_09", "bf:wood_hit_01", "bf:wood_hit_03"] * 2
    return -30, 3200, [[L(h, 0, speed=s, lp=2700, hold=0.035, fall=0.03, soft=0.003),
                        L(low[i], -4, speed=1.0 + 0.05 * i, lp=1100, hold=0.03, fall=0.035),
                        L(crumbs[i], -15, at=0.05 + 0.008 * i, speed=0.75, lp=3000, hold=0.1, fall=0.07)]
                       for i, (h, s) in enumerate(hit)]


def hammer():
    """A wooden mallet on a peg or a beam."""
    r = [("wm:wood_hammer_01", 1.0, "bf:wood_hit_01"), ("wm:wood_hammer_02", 0.92, "wm:wood_hit_08"),
         ("wm:wood_misc_08", 0.9, "wm:wood_hit_09"), ("wm:wood_hit_07", 0.85, "bf:wood_hit_03"),
         ("wm:wood_close_01", 1.15, "wm:wood_hit_05"), ("wm:wood_hammer_01", 0.86, "s2:wood_hit_02")]
    return -29, 3800, [[L(a, 0, speed=s, lp=3200, hold=0.04, fall=0.04),
                        L(b, -4, at=0.002, lp=1400, hold=0.03, fall=0.04)] for a, s, b in r]


def farm():
    """A hoe in soil and the rustle of stalks."""
    r = [("mud:12", "kr:cloth4"), ("mud:08", "kr:cloth3"), ("mud:13", "kr:cloth1"),
         ("mud:14", "kr:cloth2"), ("mud:20", "kr:cloth3"), ("mud:02", "kr:cloth4")]
    return -30, 3200, [[L(a, 0, speed=0.85 + 0.03 * i, lp=2600, hold=0.12, fall=0.07, soft=0.006),
                        L(b, -9, at=0.06, speed=1.1 - 0.03 * i, lp=3000, hp=250, hold=0.12, fall=0.08, soft=0.02)]
                       for i, (a, b) in enumerate(r)]


def melee():
    """A blow on a shield: wood and hide, with a dull touch of bronze in some."""
    r = [("wm:wood_slam_01", "ki:impactPunch_medium_000", "ki:impactPlate_medium_000"),
         ("wm:wood_slam_04", "ki:impactPunch_medium_002", "ki:impactPlate_medium_001"),
         ("s2:wood_hit_03", "ki:impactPunch_heavy_001", "ki:impactPlate_medium_002"),
         ("wm:wood_hit_04", "ki:impactPunch_medium_003", "ki:impactPlate_medium_004"),
         ("rp:wood_03", "ki:impactPunch_medium_001", "ki:impactPlate_medium_000"),
         ("wm:wood_close_02", "ki:impactPunch_medium_004", "ki:impactPlate_medium_002")]
    return -28, 3800, [[L(a, 0, speed=0.9 + 0.04 * i, lp=3400, hold=0.05, fall=0.045),
                        L(b, -2, at=0.004, lp=1200, hold=0.05, fall=0.05),
                        L(c, -10 - 2 * (i % 3), at=0.002, speed=0.9 + 0.05 * (i % 3), lp=3000, hp=200, hold=0.03, fall=0.04)]
                       for i, (a, b, c) in enumerate(r)]


def melee2():
    """A blow on a body: leather and cloth, no metal."""
    r = [("bf:hit_06", "kr:dropLeather"), ("s2:hit_01", "kr:handleSmallLeather"), ("bf:hit_08", "kr:cloth4"),
         ("bf:hit_07", "kr:handleSmallLeather"), ("s2:hit_02", "kr:dropLeather"), ("wm:wood_hit_08", "kr:cloth3")]
    return -29, 3000, [[L(a, 0, speed=0.9 + 0.03 * i, lp=2400, hold=0.05, fall=0.045),
                        L("ki:impactPunch_medium_00%d" % (i % 5), -4, at=0.003, lp=900, hold=0.04, fall=0.05),
                        L(b, -10, at=0.02, lp=2600, hold=0.07, fall=0.05, soft=0.008)] for i, (a, b) in enumerate(r)]


def arrow():
    """A bow string let go (a cello string, plucked and damped at once) and the arrow's breath."""
    r = [("vc:D2_v1_RR1", "sw:Swish 1"), ("vc:F2_v1_RR1", "sw:Swish 3"), ("vc:A2_v1_RR2", "sw:Swish 5"),
         ("vc:D2_v1_RR2", "sw:Swish 6"), ("vc:F2_v1_RR2", "sw:Classic Swish 2"), ("vc:B1_v1_RR1", "sw:Gentle Swish")]
    sp = [1.31, 1.12, 0.93, 1.42, 1.2, 1.55]
    return -30, 3600, [[L(a, 0, speed=sp[i], lp=1500, hp=90, hold=0.025, fall=0.035),
                        L("kr:handleSmallLeather", -12, speed=1.2, lp=2500, hp=200, hold=0.02, fall=0.02),
                        L(b, -4, at=0.03, speed=0.8 + 0.03 * i, lp=3200, hp=300, hold=0.09, fall=0.05, soft=0.02)]
                       for i, (a, b) in enumerate(r)]


def death():
    """Someone goes down: cloth, then a soft heavy fall. No voice."""
    r = [("bf:hit_07", "kr:cloth1", "kr:dropLeather"), ("bf:hit_02", "kr:cloth3", "kr:handleSmallLeather"),
         ("wm:wood_misc_07", "kr:cloth4", "kr:dropLeather"), ("bf:hit_06", "kr:cloth2", "kr:handleSmallLeather"),
         ("rp:misc_02", "kr:cloth1", "kr:dropLeather")]
    return -29, 2400, [[L(b, -7, lp=2400, hold=0.2, fall=0.09, soft=0.03),
                        L(a, 0, at=0.13 + 0.012 * i, speed=0.8 + 0.03 * i, lp=700, hold=0.09, fall=0.09, soft=0.004),
                        L(c, -8, at=0.24 + 0.02 * i, speed=0.8, lp=1500, hold=0.08, fall=0.07, soft=0.01)]
                       for i, (a, b, c) in enumerate(r)]


def destroyed():
    """A house comes down: a beam cracks, the walls slide, stones and timber settle."""
    a = [L("wm:wood_breaking_01", -8, speed=0.6, lp=3000, hold=0.2, fall=0.1),
         L("bf:falling_04", 0, at=0.12, speed=0.55, lp=1500, hold=1.0, fall=0.45, soft=0.05),
         L("bf:hit_02", 2, at=0.22, speed=0.6, lp=500, hold=0.3, fall=0.3),
         L("bf:wood_falling_01", -3, at=0.35, speed=0.7, lp=2800, hold=0.4, fall=0.2),
         L("bf:rock_breaking_01", -4, at=0.62, speed=0.65, lp=2500, hold=0.3, fall=0.25),
         L("wm:wood_falling_05", -9, at=0.95, speed=0.7, lp=2600, hold=0.4, fall=0.2),
         L("bf:rock_falling_03", -11, at=1.35, speed=0.7, lp=2400, hold=0.5, fall=0.25),
         L("rp:stones_01", -17, at=1.95, speed=0.7, lp=2200, hold=0.3, fall=0.2)]
    b = [L("wm:wood_slam_02", -4, speed=0.7, lp=2600, hold=0.2, fall=0.12),
         L("bf:falling_05", 0, at=0.1, speed=0.5, lp=1400, hold=0.9, fall=0.4, soft=0.05),
         L("wm:wood_misc_07", 2, at=0.3, speed=0.55, lp=500, hold=0.3, fall=0.3),
         L("wm:wood_falling_03", -5, at=0.42, speed=0.65, lp=2800, hold=0.4, fall=0.2),
         L("bf:breaking_01", -5, at=0.55, speed=0.6, lp=1800, hold=0.6, fall=0.35, soft=0.02),
         L("rp:item_stone_01", -5, at=0.85, speed=0.7, lp=2200, hold=0.4, fall=0.25),
         L("bf:wood_falling_02", -10, at=1.3, speed=0.7, lp=2600, hold=0.3, fall=0.2),
         L("rp:stones_02", -14, at=1.6, speed=0.65, lp=2200, hold=0.5, fall=0.25)]
    c = [L("wm:wood_breaking_01", -9, speed=0.5, lp=2800, hold=0.2, fall=0.1),
         L("wm:wood_slam_03", -3, at=0.1, speed=0.6, lp=2200, hold=0.3, fall=0.15),
         L("bf:falling_04", 0, at=0.2, speed=0.48, lp=1300, hold=1.0, fall=0.5, soft=0.08),
         L("bf:hit_07", 2, at=0.4, speed=0.55, lp=500, hold=0.3, fall=0.3),
         L("bf:rock_falling_02", -6, at=0.7, speed=0.6, lp=2200, hold=0.4, fall=0.2),
         L("bf:wood_falling_01", -6, at=1.0, speed=0.62, lp=2400, hold=0.4, fall=0.25),
         L("rp:stones_03", -14, at=1.5, speed=0.65, lp=2200, hold=0.5, fall=0.3)]
    return -26, 3000, [a, b, c, [dict(l, speed=l["speed"] * 1.12, at=l.get("at", 0) * 0.88) for l in b[:1] + a[1:5] + b[5:]]]


def splash():
    r = ["wet:splash_02", "wet:splash_13", "wet:splash_11", "wet:splash_04"]
    return -29, 3600, [[L(a, 0, speed=0.72 + 0.02 * i, lp=2300, hold=0.4, fall=0.2, soft=0.006),
                        L("bf:hit_02", -6, at=0.02, speed=1.1, lp=450, hold=0.05, fall=0.07)] for i, a in enumerate(r)]


def ui_click():
    """A fingertip on a small wooden box."""
    return -34, 2600, [[L("wm:wood_hit_05", 0, speed=1.25, lp=2400, hp=150, hold=0.014, fall=0.013, soft=0.004)],
                       [L("bf:wood_hit_01", 0, speed=1.5, lp=2400, hp=150, hold=0.014, fall=0.013, soft=0.004)],
                       [L("s2:footstep_wood_03", 0, speed=1.3, lp=2400, hp=150, hold=0.014, fall=0.013, soft=0.004)]]


def ui_select():
    """Two small wooden pieces touch."""
    return -33, 2800, [[L("wm:wood_hammer_02", 0, speed=1.45, lp=2500, hp=200, hold=0.02, fall=0.02)],
                       [L("wm:wood_hit_07", 0, speed=1.3, lp=2500, hp=200, hold=0.02, fall=0.02)],
                       [L("wm:wood_misc_08", 0, speed=1.35, lp=2500, hp=200, hold=0.02, fall=0.02)]]


def ui_command():
    """A low, short knock: "go"."""
    return -32, 2000, [[L("bf:wood_hit_03", 0, speed=1.0, lp=1500, hold=0.03, fall=0.025)],
                       [L("wm:wood_close_02", 0, speed=1.05, lp=1500, hold=0.03, fall=0.025)],
                       [L("kr:footstep07", 0, speed=0.95, lp=1500, hold=0.03, fall=0.025)]]


def ui_place():
    """A stone block set down on earth."""
    crumb = ["rp:stones_04", "rp:stones_01", "rp:stones_02"]
    return -31, 2400, [[L(a, 0, speed=s, lp=1300, hold=0.05, fall=0.04),
                        L(crumb[i], -13, at=0.02, speed=0.8, lp=2300, hold=0.05, fall=0.04)]
                       for i, (a, s) in enumerate([("wm:wood_hit_09", 1.0), ("bf:hit_07", 1.1), ("bf:wood_hit_02", 1.05)])]


def ui_error():
    """Two dull knocks: no."""
    return -32, 1400, [[L(a, 0, speed=s, lp=1000, hold=0.03, fall=0.025),
                        L(a, -2, at=0.13, speed=s * 0.86, lp=850, hold=0.035, fall=0.03)]
                       for a, s in [("wm:wood_hit_08", 1.0), ("bf:wood_hit_01", 0.8)]]


# ------------------------------------------------------------------ ambience
def loop(x, secs, cross=4.0):
    """Its last seconds melt into its first ones, so the end meets the start."""
    n, c = int(SR * secs), int(SR * cross)
    a = x[: n + c].copy()
    w = np.sqrt(np.linspace(0, 1, c))[:, None]
    a[:c] = a[:c] * w + a[n: n + c] * w[::-1]
    return a[:n]


def smooth_level(x, amount=0.6, win=3.0):
    """Evens out slow swells (gusts, a loud wave) by the given share."""
    step = SR // 10
    e = np.sqrt([np.mean(x[i:i + step] ** 2) + 1e-12 for i in range(0, len(x) - step + 1, step)])
    k = max(1, int(win * 10))
    w = np.hanning(k + 2)[1:-1]
    e = np.convolve(np.pad(e, k, mode="edge"), w / w.sum(), "same")[k:-k]
    g = (np.median(e) / e) ** amount
    return x * np.interp(np.arange(len(x)), np.arange(len(g)) * step + step / 2, g)[:, None]


def calm_peaks(x, over=6.0, amount=0.65):
    """Holds loud moments (a bird close to the microphone) down to a little above the usual level."""
    step = SR // 50
    e = np.sqrt([np.mean(x[i:i + step] ** 2) + 1e-12 for i in range(0, len(x) - step + 1, step)])
    lim = np.median(e) * 10 ** (over / 20)
    g = np.minimum(1, lim / e) ** amount
    g = np.array([g[max(0, i - 3): i + 6].min() for i in range(len(g))])      # early and slow: no pumping
    g = np.convolve(np.pad(g, 5, mode="edge"), np.hanning(13)[1:-1] / np.hanning(13).sum(), "valid")
    return x * np.interp(np.arange(len(x)), np.arange(len(g)) * step + step / 2, g)[:, None]


def field(path, start=0.0, secs=None):
    x, sr = sf.read(os.path.join(SRC, path), always_2d=True, start=0)
    x = x[int(sr * start): int(sr * (start + secs)) if secs else None]
    return resample(x, sr)


def grains(x, secs, rng, size=7.0, cross=2.5):
    """A longer stretch out of a short even recording: long overlapping pieces, never twice alike."""
    out = np.zeros((int(SR * secs), x.shape[1]))
    n, c = int(SR * size), int(SR * cross)
    w = np.ones(n)
    w[:c] = np.sqrt(np.linspace(0, 1, c))
    w[-c:] = w[:c][::-1]
    last = -n
    for s in range(0, len(out) - n, n - c):
        a = 0
        for _ in range(20):
            a = int(rng.integers(0, len(x) - n))
            if abs(a - last) > SR * 2:
                break
        last = a
        g = x[a:a + n]
        out[s:s + n] += (g[:, ::-1] if rng.random() < 0.5 else g) * w[:, None]
    return out


def both_ways(x, kind, hz, order=1):
    return sosfiltfilt(butter(order, hz, kind, fs=SR, output="sos"), x, axis=0)


def unit(x):
    return x / np.sqrt(np.mean(k_weight(x) ** 2))


def amb_day(rng):
    birds = field("omarchy/sounds/birds.ogg", 62, 84)
    # further away: duller, and the nearest calls held back a little
    birds = calm_peaks(both_ways(both_ways(birds, "low", 3000), "high", 300))
    wind = field("omarchy/sounds/wind.ogg", 118, 84)
    wind = smooth_level(both_ways(both_ways(wind, "low", 900), "high", 90), 0.7)
    n = min(len(birds), len(wind))
    return unit(birds[:n]) * 0.8 + unit(wind[:n]), 78


def amb_winter(rng):
    x = field("blanket/data/resources/sounds/wind.ogg")
    a = grains(both_ways(x, "low", 1600), 80, rng)
    b = field("omarchy/sounds/wind.ogg", 195, 80)
    b = smooth_level(both_ways(both_ways(b, "low", 700), "high", 200), 0.5)
    n = min(len(a), len(b))
    return (both_ways(unit(a[:n]) + unit(b[:n]) * 0.7, "high", 90))[int(SR * 3): int(SR * 70)], 62


def amb_water(rng):
    x = field("omarchy/sounds/waves.ogg", 60, 80)
    return smooth_level(both_ways(both_ways(x, "low", 1300), "high", 110), 0.5, 5.0), 74


def amb_desert(rng):
    x = field("omarchy/sounds/wind.ogg", 20, 80)
    return smooth_level(both_ways(both_ways(x, "low", 2600), "high", 160), 0.7), 74


# ------------------------------------------------------------------ writing
ONE_SHOTS = [chop, mine, hammer, farm, melee, melee2, arrow, death, destroyed, splash,
             ui_click, ui_select, ui_command, ui_place, ui_error]
AMBIENCE = [amb_day, amb_winter, amb_water, amb_desert]
AMB_LUFS = -36.0


def main():
    global SRC
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    SRC = os.path.abspath(sys.argv[1])
    only = sys.argv[2:]
    for f in ONE_SHOTS:
        name = f.__name__
        if only and name not in only:
            continue
        lufs, top, variants = f()
        for i, layers in enumerate(variants, 1):
            x = build(layers, lufs, top)
            noise = np.random.default_rng(i).uniform(-0.5, 0.5, len(x)) / 32768      # dither
            sf.write(os.path.join(OUT, "%s_%d.wav" % (name, i)), x + noise, SR, subtype="PCM_16")
        print(name, len(variants))
    for f in AMBIENCE:
        name = f.__name__
        if only and name not in only:
            continue
        x, secs = f(np.random.default_rng(zlib.crc32(name.encode())))
        x = loop(x, secs)
        x *= 10 ** ((AMB_LUFS + 0.691) / 20) / np.sqrt((k_weight(x) ** 2).mean(0).sum())
        with tempfile.TemporaryDirectory() as d:
            tmp = os.path.join(d, "a.wav")
            sf.write(tmp, x, SR, subtype="FLOAT")
            subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis",
                            "-q:a", "3", os.path.join(OUT, name + ".ogg")], check=True)
        print(name, "%.0fs" % secs)


if __name__ == "__main__":
    main()
