"""The short tunes and signals of Bronze Dawn: recorded instruments, soft, dry enough to be small.

Run:  python3 tools/audio/battle_jingles.py [name ...]     -> sounds/<name>.wav (16-bit mono, 44.1 kHz)
"""
import os
import sys

import numpy as np
import pyloudnorm
from scipy import signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import battle  # noqa: E402,F401  (adds the soft kettledrum, frame drum and far horn)
from instruments import INSTR, SR, Clock, Score, db, limit, midi, save  # noqa: E402

OUT = os.environ.get("MUSIC_OUT", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "sounds"))
INSTR["marimba"] = dict(kind="ring", files="Percussion/Marimba/*.wav", level=0, pan=0, send=-12, hp=70, lp=2600,
                        bells=[(2400, -4, .8)], rel=.3)
INSTR["log_lo"] = dict(kind="perc", files="Percussion/LogDrumLo_*.wav", vel=(r"_v(\d)_", "123"), level=0, pan=0,
                       send=-12, hp=80, lp=2400, bells=[(2400, -4, .8)], rel=.2)
INSTR["log_hi"] = dict(INSTR["log_lo"], files="Percussion/LogDrumHi_*.wav")


def score(seed, rt=1.1, wet=.3, **levels):
    # one beat = one second; the last silent event keeps the renderer's closing fade off the music
    return Score(Clock(60, 0, seed), seed, timing=.005, velocity=.04, room_rt=rt, wet=wet, levels=levels)


def momentary(x):
    """Loudest 400 ms (LUFS); short sounds are padded with silence, as the ear would hear them."""
    x = np.concatenate([np.zeros(SR // 5), x, np.zeros(SR // 2)])
    for f in pyloudnorm.Meter(SR)._filters.values():
        x = f.apply_filter(x)
    c = np.cumsum(np.concatenate([[0], x ** 2]))
    n = int(.4 * SR)
    return float(-.691 + 10 * np.log10(((c[n:] - c[:-n]) / n).max() + 1e-12))


def finish(s, name, length, lufs, fade, attack=.004, lp=None, peak=-9.):
    s.ev.append((s.ev[0][0], length + 5, .1, midi("D4"), 0., {}))
    x = s.render().mean(1)
    x = x[:int(length * SR)].copy()
    if lp:
        x = signal.sosfilt(signal.butter(2, lp, "lp", fs=SR, output="sos"), x)
    a, f = int(attack * SR), int(fade * SR)
    x[:a] *= np.sin(np.linspace(0, np.pi / 2, a)) ** 2
    x[-f:] *= np.cos(np.linspace(0, np.pi / 2, f)) ** 2
    for _ in range(2):
        x = x * db(lufs - momentary(x))
        x = limit(x[:, None], peak)[:, 0]
    save(os.path.join(OUT, name + ".wav"), x)


def victory():
    """The horns come home: a rising call, the strings open under it, a harp lets go."""
    s = score(5, 2.2, .4, horn=1, violas=-2, celli=0, harp=0, kettle=-2)
    s.kettle = battle.Battle.kettle.__get__(s)
    s.play("horn", 0, "D3:.42 A3:.38 D4:.8~ E4:.4~ F#4:2.3", .48, [(0, .85), (.6, 1.05), (1, .8)])
    s.play("horn", .8, "F#3:.8~ A3:.4~ A3:2.3", .38, [(0, .8), (1, .8)])
    s.chord("celli", .75, "D2 A2", 3.6, .42, shape=[(0, .4), (.45, 1), (1, .3)])
    s.chord("violas", 1.95, "A3 D4", 2.5, .4, shape=[(0, .4), (.4, 1), (1, .3)])
    s.chord("harp", 0, "D2 A2 D3", 2, .4, roll=.05)
    s.chord("harp", 2, "D3 A3 D4 F#4 A4 D5", 4, .42, roll=.085)
    s.kettle(0, 38, .34)
    s.kettle(2, 38, .38)
    s.note("harp", 3.4, "D2", 2, .3)
    finish(s, "victory", 6.2, -22.5, 1.8)


def defeat():
    """A reed sinks to the ground note over the celli; two far drums."""
    s = score(6, 2.4, .42, duduk=0, celli=0, bass=-1, big_drum=0, harp=-2)
    s.play("duduk", .15, "A3:.9~ G3:.45~ F3:.85~ E3:.7~ D3:2.1", .46, [(0, .85), (.3, 1.05), (1, .6)])
    s.chord("celli", 0, "D3 A2", 2.2, .4, shape=[(0, .5), (.4, 1), (1, .6)])
    s.chord("celli", 2.2, "A2 E3", .95, .36, shape=[(0, .7), (.5, 1), (1, .7)])
    s.chord("celli", 3.05, "D2 A2", 2.2, .4, shape=[(0, .7), (.3, 1), (1, .2)])
    s.note("bass", 3.05, "D2", 2.2, .36)
    s.hit("big_drum", .02, .34, tune=-3)
    s.hit("big_drum", 3.05, .38, tune=-3)
    s.note("harp", 3.1, "D2", 3, .34)
    finish(s, "defeat", 6.2, -23.5, 1.8)


def alert():
    """One soft horn call, a rising fourth, on a felt drum: noticed, never sharp."""
    s = score(7, 1.2, .3, horn=0, big_drum=-6)
    s.play("horn", 0, "A3:.26 D4:.62", .42, [(0, .85), (1, 1)], shape=[(0, .75), (.3, 1), (1, .5)])
    s.play("horn", .28, "A3:.58", .26, shape=[(0, .7), (.4, 1), (1, .5)])
    s.hit("big_drum", 0, .3)
    finish(s, "alert", 1.25, -24, .4, .012, lp=1900)


def housing():
    """Two notes that sink and stop: no more room."""
    s = score(8, 1., .3, marimba=-1, clarinet=-3, harp=0)
    for i, (n, lo) in enumerate((("G4", "C4"), ("D4", "G3"))):
        s.note("harp", .27 * i, n, .6, .42)
        s.note("marimba", .27 * i, lo, .6, .34)
        s.note("clarinet", .27 * i, n, (.26, .45)[i], .3, shape=[(0, .5), (.4, 1), (1, .3)])
    finish(s, "housing", 1.05, -25.5, .4, .008, lp=2400)


def research_done():
    """Four strings of a lyre, up, and one low one."""
    s = score(9, 1.3, .35, harp=0, viola_pizz=-4)
    for t, n, v in ((0, "D3", .34), (.0, "A3", .36), (.13, "D4", .38), (.27, "E4", .4), (.44, "A4", .42)):
        s.note("harp", t, n, 1, v)
    s.note("viola_pizz", .44, "A3", .8, .3)
    finish(s, "research_done", 1.45, -27, .55)


def trained(k):
    """Two light plucks, a step or a fourth apart."""
    s = score(20 + k, .9, .26, harp=0, viola_pizz=-3)
    a, b, gap = (("A3", "D4", .115), ("G3", "C4", .13), ("A3", "E4", .105))[k - 1]
    s.note("harp", 0, a, .5, .34, ring=.35)
    s.note("harp", gap, b, .5, .4, ring=.4)
    s.note("viola_pizz", gap, a, .4, .3)
    finish(s, "trained_%d" % k, .72, -30.5, .3, .005, lp=2400)


def build_done(k):
    """A wooden knock or two, like the last peg going in, and one low string."""
    s = score(30 + k, .8, .24, marimba=0, log_lo=-3, harp=-3)
    a, b, gap = (("D3", "A3", .14), ("D3", "G3", .155), ("C3", "G3", .13))[k - 1]
    s.hit("log_lo", 0, .3, tune=-1)
    s.note("marimba", 0, a, .4, .34, ring=.3)
    s.note("marimba", gap, b, .4, .4, ring=.35)
    s.note("harp", gap, a, .6, .34, ring=.4)
    finish(s, "build_done_%d" % k, .78, -30, .3, .005, lp=1300)


ALL = {"victory": victory, "defeat": defeat, "alert": alert, "housing": housing, "research_done": research_done}
for _k in (1, 2, 3):
    ALL["trained_%d" % _k] = lambda k=_k: trained(k)
    ALL["build_done_%d" % _k] = lambda k=_k: build_done(k)

if __name__ == "__main__":
    for nm in sys.argv[1:] or ALL:
        ALL[nm]()
        print(nm, flush=True)
