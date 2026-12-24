"""The battle music of Bronze Dawn: three pieces, all our own melodies, played by instruments.py.

Run:  python3 tools/audio/battle.py [1 2 3]     -> sounds/music_battle_<n>.ogg
Tense but never loud: the drums are soft mallets and hands, every passage can be faded in or out of.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from instruments import INSTR, Clock, Score  # noqa: E402

OUT = os.environ.get("MUSIC_OUT", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "sounds"))

# Exact pitch (midi) of the five kettledrums as recorded. The quietest layer was recorded so softly that
# raising it brings up hiss, so the middle layer is played softly instead, behind a darker filter.
KETTLES = {1: 41.52, 2: 46.68, 3: 49.68, 4: 52.45}
INSTR["kettle"] = dict(INSTR["timpani"], files="Percussion/Timpani/Timpani*_Hit_v3_*.wav", vel=None, lp=1100, level=-3)
# The hand drum, felt rather than heard: less slap, more skin
INSTR["frame_soft"] = dict(INSTR["frame_drum"], lp=1900, bells=[(110, 2, .8), (1600, -3, .8)])
INSTR["horn_far"] = dict(INSTR["horn"], lp=1900, send=-1, pan=.3, level=-5)

ARCH = [(0, .82), (.5, 1.1), (1, .74)]
RISE = [(0, .7), (.85, 1.12), (1, 1)]
FALL = [(0, 1.05), (1, .66)]
SWELL = [(0, .35), (.5, 1), (1, .35)]
LEAN = [(0, .3), (.75, 1), (1, .6)]
DIE = [(0, 1), (.4, .7), (1, .08)]             # the last held notes go out by themselves


class Battle(Score):
    def __init__(self, bpm, meter, seed, rubato=.018, **kw):
        super().__init__(Clock(bpm, rubato, seed), seed, timing=.009, velocity=.09, wet=.34, **kw)
        self.m = meter

    def ph(self, inst, bar, line, vel=.45, dyn=ARCH, **o):
        """A phrase from bar `bar`; "|" are bar lines and are checked."""
        parts = [p for p in line.split("|") if p.strip()]
        for i, p in enumerate(parts):
            n = sum(float(k.split(":")[1].rstrip("~!,")) for k in p.split())
            if abs(n - self.m) > 1e-6:
                raise ValueError("%s bar %s: %s beats in %s" % (inst, bar + i, n, p))
        return self.play(inst, bar * self.m, line, vel, dyn, **o)

    def pad(self, bar, bars, vel=.3, shape=SWELL, **voices):
        for inst, ks in voices.items():
            self.chord(inst, bar * self.m, ks, bars * self.m, vel, roll=.03, shape=shape)

    def kettle(self, beat, key, vel=.4, late=0.):
        """A kettledrum tuned to key: either of the two nearest drums, so repeats differ in colour."""
        near = sorted(KETTLES, key=lambda k: abs(KETTLES[k] - key))[:2]
        near = [k for k in near if abs(KETTLES[k] - key) < 6] or near[:1]
        k = near[int(self.rng.random() < .3) % len(near)]
        self.note("kettle", beat, 60, .5, vel, tune=key - KETTLES[k], only="Timpani%d" % k, late=late)

    def roll(self, beat, beats, key, v0, v1, rate=9.):
        """A soft kettledrum roll that grows: single strokes, uneven like two hands."""
        t0, t1 = self.clk.sec(beat), self.clk.sec(beat + beats)
        n = max(3, int((t1 - t0) * rate))
        for i in range(n):
            f = i / n
            self.kettle(beat + beats * f, key, (v0 + (v1 - v0) * f) * (1. if i % 2 else .86))

    def drums(self, bar, bars, pats, vel=.4, arc=None):
        """pats: written-out bars used in turn, "drum@beat*strength ..."; ? marks a stroke that may be left out.
        arc = loudness at the start and end of the passage."""
        names = {"B": "big_drum", "F": "frame_soft", "d": "darbuka_low", "m": "darbuka_mute", "t": "tambourine"}
        a = arc or (1, 1)
        for i in range(bars):
            g = vel * (a[0] + (a[1] - a[0]) * (i / max(1, bars - 1)))
            for tok in pats[i % len(pats)].split():
                d, rest = tok[0], tok[2:]
                maybe = rest.endswith("?")
                at, _, s = rest.rstrip("?").partition("*")
                if maybe and self.rng.random() > .6:
                    continue
                self.hit(names[d], (bar + i) * self.m + float(at), g * float(s or 1))


# ------------------------------------------------------------------ 1: the line holds. D hijaz, four in a bar

def battle_1():
    s = Battle(88, 4, 41, room_rt=2.2, levels={"horn": -1, "horn_far": 0, "cello_pizz": 0, "celli": 1, "bass": -1,
                                               "violas": -2, "frame_soft": 2, "big_drum": 2, "darbuka_low": -3,
                                               "darbuka_mute": -4, "oud": -4, "kettle": 0})
    P1 = ["B@0 F@1.5*.55 F@3*.7", "B@0*.9 F@1.5*.5? F@2.5*.45 F@3*.75", "B@0 F@1*.4? F@1.5*.6 F@3*.65 F@3.5*.4?",
          "B@0*.85 F@2*.6 F@3*.7 F@3.5*.55"]
    P2 = ["B@0 F@.75*.4? F@1.5*.7 m@2*.6 F@2.5*.5 F@3*.8 m@3.5*.5?", "B@0*.9 m@1*.6 F@1.5*.7 B@2.5*.6 F@3*.75 m@3.25*.4?",
          "B@0 F@1.5*.7 m@2*.6? d@2.5*.6 F@3*.8 m@3.75*.4", "B@0*.9 F@1*.5 F@1.5*.65 B@2*.6 d@3*.7 d@3.5*.6 m@3.75*.5?"]
    # the pulse comes up out of the ground
    s.pad(0, 4, .34, LEAN, celli="D2 A2", bass="D2")
    s.drums(0, 4, P1, .34, (.75, 1))
    s.ph("cello_pizz", 2, "D2:1.5 A2:1.5 D2:1 | D2:1.5 A2:.5 Bb2:1 A2:1", .4)
    # the plucked figure; a horn far off
    s.drums(4, 8, P1, .4)
    fig = "D2:.5 D3:.5 r:.5 Eb3:.5 D3:.5 A2:.5 D2:1 | D2:.5 D3:.5 r:.5 F#3:.5 Eb3:.5 D3:.5 A2:1 | " \
          "D2:.5 D3:.5 r:.5 Eb3:.5 D3:.5 C3:.5 Bb2:1 | A2:.5 Bb2:.5 r:.5 A2:.5 G2:.5 F#2:.5 D2:1"
    fig2 = "G2:.5 G3:.5 r:.5 A3:.5 Bb3:.5 A3:.5 G2:1 | G2:.5 D3:.5 r:.5 G3:.5 F#3:.5 Eb3:.5 D3:1 | " \
           "C3:.5 C3:.5 r:.5 D3:.5 Eb3:.5 D3:.5 C3:1 | D2:.5 A2:.5 D3:.5 r:.5 Eb3:.5 D3:.5 D2:1"
    s.ph("cello_pizz", 4, fig, .44)
    s.ph("cello_pizz", 8, fig, .46)
    s.pad(4, 3.8, .27, celli="D2", bass="D2")
    s.pad(8, 3.9, .3, celli="D2 A2", bass="D2")
    s.ph("horn_far", 6, "r:1 A3:1~ D4:2~ | D4:3 r:1", .36, SWELL)
    s.ph("horn_far", 9, "r:1 A3:.5~ Bb3:.5~ A3:2~ | A3:1 r:3", .36, FALL)
    # the celli take the tune, low
    s.drums(12, 8, P2, .42, (.9, 1.1))
    s.ph("cello_pizz", 12, fig, .4)
    s.ph("cello_pizz", 16, fig2, .42)
    s.pad(12, 3.9, .26, bass="D2")
    s.pad(16, 1.9, .3, bass="G2")
    s.pad(18, 1.9, .3, bass="C2")
    s.ph("celli", 12, "D3:2~ Eb3:1~ F#3:1~ | G3:1.5~ F#3:.5~ Eb3:2 | F#3:1~ Eb3:1~ D3:1~ C3:1~ | D3:3 r:1", .5)
    s.ph("celli", 16, "G3:2~ A3:1~ Bb3:1~ | A3:1.5~ G3:.5~ F#3:2 | Eb3:1~ G3:1~ F#3:1~ Eb3:1~ | D3:3 r:1", .55)
    s.kettle(16 * 4, 43, .34)
    s.kettle(18 * 4, 36 + 12, .32)
    # horns call and answer over held violas
    s.drums(20, 8, P2, .46, (1, 1.1))
    s.pad(20, 2, .33, violas="A3 D4", celli="D2 A2", bass="D2")
    s.pad(22, 2, .33, violas="Bb3 D4", celli="G2 D3", bass="G2")
    s.pad(24, 2, .35, violas="G3 C4", celli="C3 Eb3", bass="C2")
    s.pad(26, 2, .33, violas="F#3 A3", celli="D2 A2", bass="D2")
    s.ph("horn", 20, "A3:1 D4:2~ Eb4:1~ | D4:3 r:1 | r:4 | r:4 | G3:1 C4:2~ Bb3:1~ | A3:3 r:1", .44, ARCH)
    s.ph("horn_far", 22, "r:1 G3:1 D4:2~ | D4:2 r:2 | r:4 | r:4 | r:1 D3:1 A3:2~ | A3:2 r:2", .42, ARCH)
    for b, r in ((20, 38), (22, 43), (24, 48), (26, 38), (27, 45)):
        s.kettle(b * 4, r, .4)
    s.kettle(21 * 4 + 3, 45, .28)
    s.kettle(23 * 4 + 3, 38, .3)
    s.kettle(25 * 4 + 2.5, 43, .28)
    s.ph("celli_spic", 20, "D3:.5 r:1 D3:.5 r:.5 A2:.5 D3:1 | r:.5 D3:.5 r:.5 D3:.5 Eb3:1 D3:1 | "
         "G2:.5 r:1 G2:.5 r:.5 D3:.5 G2:1 | r:.5 G2:.5 r:.5 G2:.5 Bb2:1 A2:1", .34)
    # it draws back: the drum alone with a few plucked notes
    s.drums(28, 6, ["B@0 F@3*.5", "F@1.5*.5 F@3*.6", "B@0*.8 F@2.5*.4? F@3*.5", "F@1.5*.45? F@3*.6 F@3.5*.35"], .36, (1, .85))
    s.ph("oud", 28, "D3:1 A3:.5 Bb3:.5 A3:2 | r:2 G3:.5 F#3:.5 Eb3:1 | D3:3 r:1 | r:1 A3:.5 C4:.5 Bb3:1 A3:1 | "
         "G3:1 F#3:.5 G3:.5 Eb3:2 | D3:3 r:1", .44)
    s.pad(28, 3, .24, violas="D3 A3", bass="D2")
    s.pad(31, 3, .26, violas="Eb3 G3", bass="C2")
    # and gathers again, celli and violas in octaves
    s.drums(34, 2, ["B@0 F@1.5*.6 F@3*.7", "B@0 F@1*.5 F@2*.6 F@3*.7 F@3.5*.6"], .38)
    s.pad(34, 2, .32, LEAN, celli="D2 A2", violas="A3", bass="D2")
    s.roll(35.25 * 4, 3, 38, .1, .3)
    s.drums(36, 8, P2, .47, (1, 1.12))
    s.ph("cello_pizz", 36, fig, .42)
    s.ph("cello_pizz", 40, fig2, .42)
    tune = "A3:2~ Bb3:1~ D4:1~ | C4:1.5~ Bb3:.5~ A3:2 | Bb3:1~ A3:1~ G3:1~ F#3:1~ | G3:2~ A3:1 r:1"
    tune2 = "D4:2~ Eb4:1~ D4:1~ | C4:1.5~ D4:.5~ Bb3:2 | A3:1~ C4:1~ Bb3:1~ G3:1~ | F#3:2~ Eb3:1~ D3:1"
    for inst, tr, v in (("celli", 0, .52), ("violas", 0, .44)):
        s.ph(inst, 36, tune, v, transpose=tr)
        s.ph(inst, 40, tune2, v + .03, transpose=tr)
    s.pad(36, 3.9, .32, bass="D2")
    s.pad(40, 1.9, .34, bass="G2")
    s.pad(42, 1.9, .34, bass="D2")
    for b, r in ((36, 38), (38, 43), (40, 43), (42, 45), (43, 38)):
        s.kettle(b * 4, r, .42)
    s.kettle(39 * 4 + 3, 45, .3)
    s.kettle(41 * 4 + 3, 38, .3)
    s.ph("horn", 41, "r:2 D3:.5 G3:1.5~ | G3:3 r:1 | r:1 A3:1 D4:2", .42, ARCH)
    # away over the hill
    s.drums(44, 6, P1, .4, (1, .55))
    s.pad(44, 4.5, .32, DIE, celli="D2 A2", violas="F#3")
    s.pad(44, 6, .3, DIE, bass="D2")
    s.ph("cello_pizz", 44, "D2:.5 D3:.5 r:.5 Eb3:.5 D3:.5 A2:.5 D2:1 | r:2 A2:.5 Bb2:.5 A2:1 | D2:4 | r:2 A2:2 | D2:4", .38, FALL)
    s.ph("horn_far", 45, "r:1 A3:1~ D4:2~ | D4:3 r:1", .34, SWELL)
    s.ph("horn_far", 48, "r:1 A3:3", .28, SWELL)
    s.clk.rit(46 * 4, 50 * 4, .82)
    return s


# ------------------------------------------------------------------ 2: skirmish. A hijaz, seven (3+2+2), plucked

def battle_2():
    s = Battle(196, 7, 57, room_rt=1.9, levels={"oud": -3, "cello_pizz": 0, "bass_pizz": -1, "violas": -2, "celli": 0,
                                                "duduk": -2, "frame_soft": 1.5, "big_drum": 1, "darbuka_low": -2,
                                                "darbuka_mute": -3, "violas_spic": -4, "celli_spic": -1,
                                                "horn": -2, "horn_far": -1, "tambourine": -4, "viola_pizz": -2})
    P1 = ["F@0 m@2*.4? F@3*.65 F@5*.7", "F@0*.95 F@3*.6 m@4*.45 F@5*.7 m@6*.4?", "F@0 m@1*.4? F@3*.7 F@5*.6 m@6*.45",
          "F@0*.9 F@2*.45 F@3*.6 m@5*.6 m@6*.5"]
    P2 = ["B@0 m@2*.5 d@3*.7 m@4*.4? d@5*.75 m@6*.5", "B@0*.9 m@1*.4? m@2*.5 F@3*.7 d@5*.7 F@6*.4?",
          "B@0 F@2*.5 d@3*.75 m@4*.5 F@5*.7 m@6*.5?", "B@0*.9 m@2*.45 F@3*.7 m@4*.4? B@5*.55 d@6*.6"]
    A1 = "A3:2 Bb3:1 C#4:1 D4:1 C#4:2 | E4:2 D4:1 C#4:1 Bb3:1 A3:2 | A3:2 C#4:1 D4:2 E4:1 F4:1 | E4:3 r:4"
    A2 = "F4:2 E4:1 D4:1 E4:1 D4:2 | C#4:2 D4:1 Bb3:1 C#4:1 A3:2 | G3:2 Bb3:1 A3:1 Bb3:1 C#4:2 | A3:3 r:4"
    B1 = "D4:3 E4:2 F4:2 | G4:2 F4:1 E4:2 D4:2 | E4:2 F4:1 E4:1 D4:1 C#4:2 | D4:3 r:4"
    low1 = "A2:3 E3:2 A2:2 | A2:3 E3:2 G2:2 | A2:3 F3:2 E3:2 | A2:3 E3:1 F3:1 E3:2"
    low2 = "D3:3 A2:2 D3:2 | A2:3 E3:2 A2:2 | G2:3 D3:2 G2:2 | A2:3 Bb2:2 A2:2"
    low3 = "D3:3 A2:2 F3:2 | C3:3 G2:2 C3:2 | Bb2:3 F3:2 Bb2:2 | A2:3 E3:2 A2:2"

    s.drums(0, 4, P1, .34, (.8, 1))
    s.ph("cello_pizz", 0, "A2:3 r:4 | A2:3 E3:4 | A2:3 r:2 G2:2 | A2:3 E3:2 A2:2", .4)
    s.pad(0, 4, .28, LEAN, celli="A2", bass="A1")
    # the oud alone with the hands
    s.drums(4, 8, P1, .39)
    s.ph("cello_pizz", 4, low1, .38)
    s.ph("cello_pizz", 8, low2, .4)
    s.ph("oud", 4, A1, .5)
    s.ph("oud", 8, A2, .5)
    s.pad(6, 2, .2, celli="A2 E3")
    # with short bows underneath
    s.drums(12, 8, P2, .4, (.95, 1.1))
    s.ph("cello_pizz", 12, low1, .38)
    s.ph("cello_pizz", 16, low2, .4)
    s.ph("oud", 12, A1, .52)
    s.ph("oud", 16, A2, .54)
    s.ph("viola_pizz", 13, "r:3 E4:2 C#4:2 | r:7 | r:3 A3:1 Bb3:1 C#4:2 | r:7 | r:3 A3:2 E3:2 | r:7 | r:3 E4:2 E3:2", .36)
    s.ph("celli_spic", 12, "A2:3 A2:2 A2:2 | A2:3 A2:2 G2:2 | A2:3 A2:2 A2:2 | A2:3 E3:4 | "
         "D3:3 D3:2 D3:2 | A2:3 A2:2 A2:2 | G2:3 G2:2 G2:2 | A2:3 Bb2:2 A2:2", .32)
    s.pad(16, 2, .24, violas="F3 A3")
    s.pad(18, 1.8, .26, violas="E3 G3")
    # B: violas sing, horn in the distance
    s.drums(20, 8, P2, .42, (1, 1.1))
    s.ph("cello_pizz", 20, low3, .4)
    s.ph("cello_pizz", 24, low3, .42)
    s.ph("violas", 20, "D4:3~ E4:2~ F4:2~ | G4:3~ E4:4 | F4:2~ E4:1~ D4:2~ C4:2~ | C#4:5 r:2", .46)
    s.ph("violas", 24, "F4:3~ E4:2~ D4:2~ | E4:3~ C4:4 | D4:2~ C4:1~ Bb3:2~ D4:2~ | C#4:3~ A3:4", .5)
    s.ph("oud", 20, "D3:1 A3:1 D4:1 r:4 | C3:1 G3:1 C4:1 r:2 E4:2 | Bb2:1 F3:1 D4:1 r:4 | r:3 A3:1 Bb3:1 C#4:2", .4)
    s.ph("oud", 24, B1, .42)
    s.pad(20, 2, .28, bass="D2")
    s.pad(22, 2, .28, bass="Bb1")
    s.pad(24, 2, .3, bass="D2")
    s.pad(26, 2, .3, bass="A1")
    s.ph("horn_far", 23, "r:3 A3:2 E4:2~ | E4:3 r:4", .38, ARCH)
    s.ph("horn_far", 27, "r:3 E3:2 A3:2~ | A3:5 r:2", .38, FALL)
    # easing: a reed over the drone, hands only
    s.drums(28, 9, ["F@0 F@5*.5", "F@0*.8 F@3*.45?", "F@0 m@3*.4 F@5*.5?", "F@0*.8 F@5*.55 m@6*.35"], .34, (1, .85))
    s.pad(28, 4, .27, celli="A2 E3", bass="A1")
    s.pad(32, 5, .28, celli="D3 A3", bass="D2")
    s.ph("duduk", 29, "E4:5~ F4:2~ | E4:3~ D4:2~ C#4:2~ | D4:3~ Bb3:4~ | C#4:3~ A3:4 | r:3 D4:2~ E4:2~ | F4:5~ E4:2~ | D4:2~ E4:1~ C#4:4~ | C#4:3 r:4", .42)
    s.ph("cello_pizz", 28, "A2:7 | r:5 E3:2 | A2:7 | r:3 E3:2 Bb2:2 | D3:7 | r:5 A2:2 | D3:7 | A2:3 E3:4 | A2:7", .36)
    # back in, tighter
    s.drums(37, 2, ["B@0 F@2*.5 F@3*.65 F@5*.7", "B@0 m@1*.4 F@2*.5 F@3*.65 m@4*.5 F@5*.75 F@6*.65"], .38, (.95, 1.05))
    s.ph("celli_spic", 37, "A2:3 A2:2 A2:2 | A2:2 A2:1 Bb2:2 A2:2", .32, RISE)
    s.ph("cello_pizz", 37, "A2:3 E3:2 A2:2 | A2:2 A2:1 Bb2:2 C#3:2", .4, RISE)
    s.drums(39, 12, P2, .43, (1, 1.1))
    s.ph("cello_pizz", 39, low1, .4)
    s.ph("cello_pizz", 43, low3, .42)
    s.ph("cello_pizz", 47, low2, .42)
    s.ph("celli_spic", 39, "A2:3 A2:2 A2:2 | A2:3 A2:2 G2:2 | A2:3 F2:2 E2:2 | A2:3 E3:4 | "
         "D3:3 D3:2 D3:2 | C3:3 C3:2 C3:2 | Bb2:3 Bb2:2 Bb2:2 | A2:3 A2:2 A2:2 | "
         "D3:3 D3:2 D3:2 | A2:3 A2:2 A2:2 | G2:3 G2:2 G2:2 | A2:3 Bb2:2 A2:2", .33)
    s.ph("oud", 39, A1, .54)
    s.ph("oud", 43, B1, .52)
    s.ph("oud", 47, A2, .54)
    s.ph("violas", 43, "A3:3~ Bb3:2~ A3:2~ | G3:3~ C4:4 | D4:3~ C4:2~ Bb3:2~ | A3:5 r:2", .42)
    s.pad(47, 2, .28, violas="F3 A3")
    s.pad(49, 1.9, .28, violas="D3 G3")
    s.pad(43, 2, .3, bass="D2")
    s.pad(45, 2, .3, bass="Bb1")
    s.pad(47, 3.8, .28, bass="A1")
    s.ph("horn", 41, "r:3 A3:2 E4:2~ | E4:5 r:2", .4, ARCH)
    s.ph("horn", 45, "r:3 D3:2 F3:2~ | E3:5 r:2", .38, ARCH)
    # thins out to the hands again
    s.drums(51, 6, P1, .36, (1, .55))
    s.ph("oud", 51, "A3:2 Bb3:1 C#4:1 Bb3:1 A3:2 | r:7 | A3:2 G3:1 Bb3:1 A3:3 | r:7 | A2:7", .42, FALL)
    s.ph("cello_pizz", 51, "A2:3 E3:4 | A2:3 E3:2 G2:2 | A2:7 | r:3 E3:4 | A2:7", .36, FALL)
    s.pad(51, 6, .3, DIE, celli="A2 E3", bass="A1")
    s.clk.rit(53 * 7, 57 * 7, .8)
    return s


# ------------------------------------------------------------------ 3: under the walls. G phrygian, a slow six

def battle_3():
    s = Battle(76, 6, 73, room_rt=2.8, levels={"celli_trem": -5, "celli": 1, "violas": -1, "horn": -1, "horn_far": 0,
                                               "choir": -3, "kettle": 0, "big_drum": 1.5, "frame_soft": 1.5,
                                               "darbuka_low": -4, "bass": 0, "cello_pizz": 0, "harp": -2, "bass_spic": -2,
                                               "violas_spic": -4})
    P1 = ["B@0 F@2.5*.45? F@3*.65 F@5*.5", "B@0*.9 F@3*.65 F@4.5*.4 F@5*.55", "B@0 F@1.5*.4? F@3*.7 F@5*.5 F@5.5*.4?",
          "B@0*.9 F@2*.45 F@3*.6 F@4*.45? F@5*.6"]
    P2 = ["B@0 F@1*.45 F@1.5*.5 B@3*.7 F@4.5*.5 F@5*.6", "B@0 F@1.5*.55 F@2*.4? B@3*.65 F@4*.5 F@5*.65 F@5.5*.45",
          "B@0 F@.5*.35? F@1.5*.55 F@2.5*.45 B@3*.7 F@5*.6", "B@0 F@1*.5 F@2*.5 B@3*.7 F@3.75*.35? F@4.5*.55 F@5*.6 F@5.5*.5"]
    step = "G2:1.5 D3:.5 Eb3:1 D3:1.5 Ab2:.5 G2:1"
    step2 = "G2:1.5 D3:.5 F3:1 Eb3:1 D3:1 Ab2:1"
    stepc = "C3:1.5 G2:.5 Ab2:1 G2:1.5 Eb3:.5 D3:1"
    stepa = "Ab2:1.5 Eb3:.5 F3:1 Eb3:1.5 C3:.5 Ab2:1"
    stepf = "F2:1.5 C3:.5 D3:1 C3:1.5 Ab2:.5 F2:1"

    # a held low fifth and slow kettledrums
    s.pad(0, 2.1, .36, LEAN, celli="G2 D3", bass="G1")
    s.drums(0, 2, ["B@0 F@3*.5", "B@0*.9 F@3*.55 F@5*.45"], .38, (.85, 1))
    s.kettle(0, 43, .36)
    s.kettle(6 + 4.5, 38, .24)
    # steps
    s.drums(2, 6, P1, .4)
    s.ph("cello_pizz", 2, " | ".join((step, step2, step, stepa, stepf, step)), .44)
    s.pad(2, 3, .27, celli="G2", bass="G1")
    s.pad(5, 1, .27, bass="Ab1", celli="Ab2")
    s.pad(6, 1, .27, bass="F1", celli="F2")
    s.pad(7, 1, .27, bass="G1", celli="G2")
    s.ph("horn_far", 3, "r:2 D3:1 G3:3~ | G3:2~ Ab3:1~ G3:3", .4)
    s.ph("horn_far", 6, "r:1 C4:2~ Bb3:1~ Ab3:2~ | G3:5 r:1", .4, FALL)
    for b, k in ((2, 43), (4, 43), (5, 44), (7, 43)):
        s.kettle(b * 6, k, .34)
    # the tune: celli, then violas over them
    s.drums(8, 8, P2, .43, (.95, 1.1))
    s.ph("cello_pizz", 8, " | ".join((step, stepc, stepa, step, stepc, stepf, stepa, step2)), .42)
    s.ph("celli", 8, "G3:3~ Ab3:1~ Bb3:2~ | C4:2~ Bb3:1~ G3:3 | Ab3:2~ G3:1~ F3:2~ Eb3:1~ | D3:5 r:1", .52)
    s.ph("violas", 12, "C4:3~ D4:1~ Eb4:2~ | D4:2~ C4:1~ Ab3:3 | Bb3:1~ C4:2~ Ab3:1~ F3:2~ | G3:5 r:1", .5)
    s.ph("celli", 12, "Eb3:3~ G3:3~ | F3:3~ C3:3 | Eb3:3~ C3:3~ | D3:5 r:1", .42)
    for b, r in ((8, "G1"), (9, "C2"), (10, "Ab1"), (11, "G1"), (12, "C2"), (13, "F1"), (14, "Ab1"), (15, "G1")):
        s.pad(b, 1.02, .3, [(0, .7), (.4, 1), (1, .7)], bass=r)
    for b, k in ((8, 43), (9, 48), (10, 44), (11, 43), (12, 48), (13, 41), (14, 44), (15, 43)):
        s.kettle(b * 6, k, .38)
        if b % 2:
            s.kettle(b * 6 + 5, k - 5 if k > 44 else k, .26)
    # stillness: shivering strings, harp, breath of a choir
    s.drums(16, 4, ["B@0 F@3*.5", "F@3*.45 F@5*.4", "B@0*.9 F@3*.5", "B@0*.8 F@3*.55 F@4.5*.45 F@5*.55"], .36, (.95, 1.05))
    s.pad(16, 2.05, .3, SWELL, celli_trem="G2 D3", choir="G3 D4")
    s.pad(18, 2.05, .32, LEAN, celli_trem="Ab2 Eb3", choir="Ab3 C4")
    s.pad(16, 2, .26, bass="G1")
    s.pad(18, 2, .28, bass="Ab1")
    s.ph("harp", 16, "G3:1 D4:1 Eb4:1 D4:3 | r:2 Ab3:1 G3:3 | Ab3:1 Eb4:1 F4:1 Eb4:3 | r:2 C4:1 Ab3:1 G3:1 F3:1", .4)
    s.roll(19.4 * 6, 3.6, 43, .1, .32)
    # the horns take it, everything walks
    s.drums(20, 6, P2, .47, (1.02, 1.1))
    s.ph("cello_pizz", 20, " | ".join((step, stepc, stepa, step2, stepf, step)), .44)
    s.ph("horn", 20, "G3:3~ Ab3:1~ Bb3:2~ | C4:2~ Bb3:1~ G3:3 | Ab3:2~ G3:1~ F3:3 | G3:4~ G3:1 r:1 | F3:2~ Ab3:1~ C4:3~ | Bb3:2~ Ab3:1~ G3:2 r:1", .46)
    s.ph("celli", 20, "D3:3~ G3:3 | Eb3:3~ C3:3 | C3:3~ Ab2:3 | D3:4~ D3:1 r:1 | C3:3~ F3:3~ | D3:5 r:1", .44)
    s.ph("violas", 20, "D4:6~ | Eb4:3~ G4:3~ | F4:3~ Eb4:3 | D4:5 r:1 | C4:3~ Ab4:3~ | G4:5 r:1", .4)
    s.ph("violas_spic", 20, "r:3 D4:1 r:1 D4:1 | r:3 Eb4:1 r:1 D4:1 | r:3 C4:1 r:1 C4:1 | r:3 D4:1 Eb4:1 D4:1 | r:3 C4:1 r:1 C4:1 | r:3 D4:1 r:2", .28)
    for b, r, k in ((20, "G1", 43), (21, "C2", 48), (22, "Ab1", 44), (23, "G1", 43), (24, "F1", 41), (25, "G1", 43)):
        s.pad(b, 1.02, .32, [(0, .7), (.4, 1), (1, .7)], bass=r)
        s.kettle(b * 6, k, .42)
        s.kettle(b * 6 + 3, 38 if k in (43, 41) else k, .28)
    # smoke
    s.drums(26, 4, ["B@0 F@3*.55 F@5*.45", "B@0*.9 F@3*.5", "B@0*.8 F@3*.5", "B@0*.7"], .38, (1, .65))
    s.pad(26, 4, .32, DIE, celli="G2 D3", bass="G1")
    s.pad(26, 3, .24, SWELL, choir="G3 D4")
    s.ph("cello_pizz", 26, step + " | G2:3 D3:3 | G2:6 | G2:6", .38, FALL)
    s.ph("horn_far", 27, "r:2 D3:1 G3:3~ | G3:5 r:1", .34, SWELL)
    s.clk.rit(27 * 6, 30 * 6, .8)
    return s


if __name__ == "__main__":
    import time
    for n in sys.argv[1:] or ["1", "2", "3"]:
        t = time.time()
        s = globals()["battle_" + n]()
        x = s.master(os.path.join(OUT, "music_battle_%s.ogg" % n), lufs=-24, peak=-7, ride=.5)
        print("battle_%s %.1f s (%.0f s of work)" % (n, len(x) / 44100, time.time() - t), flush=True)
