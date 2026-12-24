"""The calm music of Bronze Dawn: five in-game pieces and the menu theme, all our own melodies.

Run:  python3 tools/audio/calm.py [calm_1 ... menu_1]     -> sounds/music_<name>.ogg
Written out phrase by phrase (see instruments.py for the notation); "|" are bar lines and are checked.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from instruments import Clock, Score  # noqa: E402

OUT = os.environ.get("MUSIC_OUT", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "sounds"))

ARCH = [(0, .82), (.45, 1.1), (1, .74)]        # a phrase leans in and lets go
FALL = [(0, 1.05), (1, .7)]
RISE = [(0, .75), (.8, 1.12), (1, .95)]
SWELL = [(0, .35), (.45, 1), (1, .3)]          # held strings breathe
IN = [(0, .25), (.7, 1), (1, .8)]


class Piece(Score):
    """A score in bars."""

    def __init__(self, bpm, meter, seed, rubato=.03, **kw):
        kw.setdefault("room_lu", -7.5)       # LU: the room stays under the instruments
        kw.setdefault("soft", True)
        super().__init__(Clock(bpm, rubato, seed), seed, **kw)
        self.m = meter

    def ph(self, inst, bar, line, vel=.45, dyn=ARCH, **o):
        """A phrase from bar `bar` (may be fractional: 3.5 = the middle of bar 3)."""
        for i, part in enumerate(line.split("|")[:-1] if "|" in line else []):
            n = sum(float(re.sub(r"[~!,]", "", k.split(":")[1])) for k in part.split())
            if i and abs(n - self.m) > 1e-6:
                raise ValueError("bar %s of %s has %s beats: %s" % (bar + i, inst, n, part))
        return self.play(inst, bar * self.m, line, vel, dyn, **o)

    def pad(self, bar, bars, vel=.3, shape=SWELL, **voices):
        """Held notes: pad(4, 2, celli="D3 A3", violas="F4")."""
        for inst, ks in voices.items():
            self.chord(inst, bar * self.m, ks, bars * self.m, vel, roll=.04, shape=shape)

    def pl(self, inst, bar, ks, beats=4, vel=.4, roll=.055, **o):
        """A rolled chord or a single plucked note."""
        self.chord(inst, bar * self.m, ks, beats, vel, roll=roll, **o)

    def end(self, bar, slow_from, to=.68):
        self.clk.rit(slow_from * self.m, bar * self.m, to)


# ------------------------------------------------------------------ 1: harp, D Dorian

def calm_1():
    s = Piece(60, 4, 11, levels={"violas": -2, "celli": -1, "ney": -1})
    s.clk.rit(16 * 4 - 2, 16 * 4, .8)
    s.clk.rit(38 * 4 - 3, 38 * 4, .78)
    s.end(47, 44, .62)
    # the low strings wake first, two open fifths on the harp
    s.pad(0, 3, .26, IN, celli="D2 A2")
    s.pl("harp", .5, "D3 A3", 6, .34)
    s.pl("harp", 1.5, "D3 A3 E4", 6, .36)
    # A: the harp's question ...
    s.ph("harp", 2, "A4:1.5 C5:.5 B4:1 G4:1 | A4:3 r:1 | F4:1.5 A4:.5 G4:1 E4:1 | D4:3 r:1", .5)
    s.ph("harp", 2, "D3:2 G2:2 | A2:1 E3:3 | F2:2 C3:2 | D2:1 A2:1 D3:2", .34, FALL)
    # ... again, reaching higher
    s.ph("harp", 6, "A4:1.5 C5:.5 D5:1 B4:1 | C5:2 A4:1 G4:1 | F4:1 E4:.5 F4:.5 G4:1 E4:1 | D4:4", .54)
    s.ph("harp", 6, "D3:2 G2:1 D3:1 | A2:1 E3:1 C3:2 | Bb2:2 C3:2 | D2:1 A2:1 E3:2", .36, FALL)
    s.pad(6, 2, .22, celli="D3 A3")
    s.pad(8, 2.6, .24, celli="F2 C3", violas="A3")
    # the reed answers over held strings; the harp only marks the ground
    s.pad(11, 2, .27, celli="G2 D3", violas="B3")
    s.pad(13, 2.9, .27, celli="A2 E3", violas="C4")
    s.ph("ney", 11, "r:1 D5:1~ B4:.5~ C5:.5~ A4:1~ | G4:2.5~ A4:.5~ B4:1~ | A4:3 r:1 | r:1 G4:.5~ A4:.5~ C5:1~ B4:1~ | A4:3 r:1", .42)
    s.pl("harp", 11, "G2 D3 B3", 5, .3)
    s.pl("harp", 12.5, "D4 G4", 3, .26)
    s.pl("harp", 13, "A2 E3", 5, .3)
    s.pl("harp", 15.25, "E4", 2, .26)
    # B: down into the warm register, F and C
    s.ph("harp", 16, "C4:1 F4:1 A4:1.5 G4:.5 | E4:2 C4:2 | D4:1 F4:1 G4:.5 A4:.5 B4:1 | A4:3 r:1", .48)
    s.ph("harp", 16, "F2:1 C3:3 | C3:2 G2:2 | G2:1 D3:1 G3:2 | A2:1 E3:3", .34, FALL)
    s.ph("harp", 20, "C5:1 B4:.5 A4:.5 G4:1 A4:1 | F4:1.5 E4:.5 D4:2 | E4:1 G4:1 F4:.5 E4:.5 C4:1 | D4:4", .5)
    s.ph("harp", 20, "F2:1 C3:1 A3:2 | Bb2:2 F3:2 | C3:2 A2:2 | D2:1 A2:1 F3:2", .34, FALL)
    s.pad(16, 2, .24, celli="F2 C3", violas="A3")
    s.pad(18, 2, .24, celli="G2 D3", violas="B3")
    s.pad(20, 2, .26, celli="F2 C3", violas="A3 D4")
    s.pad(22, 2.7, .24, celli="A2 D3", violas="F3")
    # a clearing: only harp harmonies, far apart
    s.pad(24.7, 2.2, .2, celli="D3 A3")
    s.pad(26.6, 1.8, .2, celli="G2 D3", violas="B3")
    s.pad(28.1, 2, .2, celli="A2 E3", violas="C4")
    s.pl("harp", 25, "D3 A3 E4", 6, .36, .09)
    s.pl("harp", 25.75, "F4 A4", 4, .26, .09)
    s.pl("harp", 26.5, "G2 D3 B3 E4", 6, .34, .09)
    s.pl("harp", 28, "A2 E3 B3 C4", 5, .33, .09)
    s.ph("harp", 28.5, "E4:.5 G4:.5 A4:1 | C5:1.5 B4:.5 G4:2 |", .42)
    # the reed and the harp share the tune
    s.pad(30, 2, .26, celli="D3 A3")
    s.pad(32, 2, .28, celli="Bb2 F3", violas="D4")
    s.pad(34, 2, .3, celli="G2 D3", violas="B3 G4")
    s.pad(36, 1.9, .28, celli="A2 E3", violas="C4 E4")
    s.ph("ney", 30, "A4:1.5~ C5:.5~ B4:1~ G4:1~ | A4:3 r:1 | F4:1~ A4:1~ D5:1.5~ C5:.5~ | A4:2.5 r:1.5", .46)
    s.ph("harp", 30, "D3:1 A3:3 | r:1 E4:.5 F4:.5 E4:2 | Bb2:1 F3:3 | r:2 D4:.5 E4:.5 F4:1", .36)
    s.ph("ney", 34, "B4:1~ D5:1~ E5:1.5~ D5:.5~ | B4:1~ C5:.5~ B4:.5~ G4:2~ | A4:4~ | A4:2.5 r:1.5", .5)
    s.ph("harp", 34, "G2:1 D3:1 B3:2 | r:2 D4:1 B3:1 | A2:1 E3:1 C4:1 E4:1 | r:1 E3:3", .36)
    # last time, slower and barer
    s.ph("harp", 38, "A4:1.5 C5:.5 B4:1 G4:1 | A4:4 | F4:1.5 G4:.5 E4:2 | D4:4", .46)
    s.ph("harp", 38, "D3:4 | A2:1 E3:3 | Bb2:2 C3:2 | D2:1 A2:3", .32, FALL)
    s.pad(41, 3, .22, celli="D2 A2", violas="F3")
    s.ph("ney", 42, "r:1 F4:1~ G4:1~ E4:1~ | D4:3 r:1", .34, FALL)
    s.ph("harp", 44, "A4:1 C5:1 B4:2 | r:4 | r:4", .32, FALL)
    s.pad(45, 2, .18, celli="D2 A2")
    s.pl("harp", 45, "D2 A2 D3 A3 E4", 8, .25, .16)
    s.pl("harp", 46.5, "D5", 6, .22)
    return s


# ------------------------------------------------------------------ 2: oud, A hijaz, a slow six

def calm_2():
    s = Piece(138, 6, 23, levels={"frame_drum": -2, "darbuka_mute": -5, "celli": -2, "violas": -3, "ney": -1.5,
                                  "bass_pizz": -2})
    A1 = "A3:2 Bb3:1 C#4:3 | D4:2 C#4:1 Bb3:3 | C#4:2 D4:1 E4:2 F4:1 | E4:4 r:2"
    A2 = "F4:2 E4:1 D4:3 | E4:1 D4:1 C#4:1 D4:2 Bb3:1 | C#4:1 Bb3:1 A3:1 Bb3:2 G3:1 | A3:4 r:2"
    B1 = "D4:2 E4:1 F4:3 | G4:2 F4:1 E4:3 | F4:2 A4:1 G4:1 F4:1 E4:1 | D4:4 r:2"
    B2 = "E4:2 F4:1 G4:2 F4:1 | E4:1 F4:1 D4:1 C#4:3 | D4:1 C#4:1 Bb3:1 C#4:2 Bb3:1 | A3:4 r:2"

    def drum(bar, bars, vel=.34, thin=0):
        """A hand on a frame drum: low stroke, soft finger strokes that come and go, never the same bar twice."""
        for i in range(bars):
            b = (bar + i) * 6
            s.hit("frame_drum", b, vel * (1. if i % 2 == 0 else .85))
            for off, v, p in ((2, .45, .35), (3, .62, .75), (5, .5, .45)):
                if s.rng.random() < p - thin:
                    s.hit("frame_drum", b + off, vel * v, tune=3)
            if i % 4 == 3 and s.rng.random() > .4:
                s.hit("darbuka_mute", b + 4, vel * .7)
                s.hit("darbuka_mute", b + 5, vel * .55)

    def low(bar, roots, vel=.4):
        for i, r in enumerate(roots.split()):
            if r != "-":
                for k, n in enumerate(r.split("/")):
                    s.note("bass_pizz", (bar + i) * 6 + 3 * k, n, 3, vel * (1 - .15 * k))

    s.clk.rit(27 * 6, 28 * 6, .75)
    s.clk.rit(37 * 6 - 4, 37 * 6, .7)
    s.end(63, 59, .6)
    # open strings, a breath, the first turn of the tune
    s.ph("oud", 0, "A2:3 E3:3 | A3:4 r:2 | A2:2 E3:1 Bb3:1 A3:2 | r:6", .42, FALL)
    s.pad(1, 3, .2, IN, celli="A2 E3")
    s.ph("oud", 4, A1, .5)
    s.ph("oud", 7.67, "A2:2 |", .3)
    s.ph("oud", 8, A2, .52)
    low(8, "D2 G2/Bb2 G2 A1")
    # again, with the hand drum
    s.ph("oud", 12, "A3:2 Bb3:1 C#4:2 E4:1 | D4:1 E4:1 C#4:1 Bb3:3 | C#4:2 D4:1 E4:1 F4:1 G4:1 | E4:4 r:2", .52)
    s.ph("oud", 16, A2, .5)
    drum(12, 8)
    low(12, "A1/E2 G2 A1/A2 A1 D2/A2 G2 Bb1/G1 A1")
    # B: up a fourth
    s.pad(20, 2, .25, celli="D3 A3")
    s.pad(22, 1.9, .25, celli="Bb2 F3")
    s.pad(24, 2, .26, celli="A2 E3", violas="C#4")
    s.pad(26, 1.8, .22, celli="G2 D3", violas="Bb3")
    s.ph("oud", 20, B1, .54)
    s.ph("oud", 24, B2, .5)
    drum(20, 6, .32)
    low(20, "D2/A2 C3/G2 Bb1/F2 D2/A2 A1/E2 A1 G1/G2 A1")
    # alone: free time over one held fifth, the player thinks aloud
    s.pad(28, 5, .22, celli="A2 E3")
    s.pad(32.6, 4.2, .22, celli="A2 D3")
    s.ph("oud", 28.5, "E4:1 F4:.5 E4:.5 D4:.5 E4:3.5 r:3 D4:.5 E4:.5 F4:1 G4:.5 F4:.5 E4:.5 D4:.5 C#4:3 r:3 "
         "Bb3:.5 C#4:.5 D4:.5 E4:.5 D4:1 C#4:.5 D4:.5 Bb3:1 A3:4 r:4 "
         "A4:2 G4:.5 A4:.5 F4:1 E4:3 r:2 F4:.5 E4:.5 D4:.5 C#4:.5 D4:1 Bb3:1 C#4:.5 Bb3:.5 A3:5", .46, RISE)
    s.ph("oud", 30.4, "A2:3", .3)
    s.ph("oud", 33, "A2:3", .3)
    # the reed takes the tune, the oud only touches chords
    s.pad(38, 2, .25, celli="A2 E3")
    s.pad(40, 2, .25, celli="A2 E3", violas="C#4")
    s.pad(42, 2, .25, celli="D3 A3")
    s.pad(44, 1.8, .22, celli="G2 D3")
    s.ph("ney", 38, "A4:2~ Bb4:1~ C#5:3~ | D5:2~ C#5:1~ Bb4:3 | C#5:2~ D5:1~ E5:2~ F5:1~ | E5:4 r:2", .42)
    s.ph("ney", 42, "F5:2~ E5:1~ D5:3 | E5:1~ D5:1~ C#5:1~ D5:2~ Bb4:1 | C#5:1~ Bb4:1~ A4:1~ Bb4:2~ G4:1~ | A4:4 r:2", .42)
    for bar, ks in ((38, "A2 E3 C#4"), (39, "G3 D4"), (40, "A2 E3"), (41.5, "C#4 E4"), (42, "D3 A3 F4"),
                    (43, "G2 D3 Bb3"), (44.5, "G3 Bb3"), (45, "A2 E3 A3")):
        s.pl("oud", bar, ks, 3, .34, .03)
    drum(38, 8, .27, .15)
    low(38, "A1 - A1/E2 - D2 G2 G1 A1", .34)
    # B returns shared between them
    s.pad(46, 2, .25, celli="D3 A3", violas="F4")
    s.pad(48, 2, .25, celli="Bb2 F3", violas="D4")
    s.ph("oud", 46, B1, .52)
    s.ph("ney", 49.33, "A4:1~ D5:1~ E5:1~ F5:1~ | E5:3 r:3 |", .36)
    s.ph("oud", 50, B2, .5)
    drum(46, 7, .3)
    low(46, "D2/A2 C3/G2 Bb1/F2 D2/A2 A1/E2 A1 G1/G2 A1")
    # and the first turn once more, thinning out
    s.ph("oud", 55, "A3:2 Bb3:1 C#4:3 | D4:2 C#4:1 Bb3:3 | C#4:1 Bb3:1 A3:1 Bb3:2 G3:1 | A3:4 r:2", .44, FALL)
    s.pad(55, 3.6, .2, celli="A2 E3")
    low(55, "A1 - G1 A1", .32)
    s.hit("frame_drum", 55 * 6, .26)
    s.hit("frame_drum", 57 * 6, .22)
    s.ph("oud", 59.33, "E4:1 D4:1 C#4:2 | Bb3:3 r:3 | A2:1 E3:1 A3:4 |", .34, FALL)
    s.pl("oud", 62.3, "A2 E3 A3 C#4", 9, .24, .12)
    return s


# ------------------------------------------------------------------ 3: low reed over a drone, E bayati

def calm_3():
    s = Piece(50, 4, 37, rubato=.045, room_rt=3.0, levels={"choir": -4, "celli": -1, "violas": -3, "harp": -1.5})
    # F half sharp: the soft second step of the mode, only ever in the melody
    s.end(37, 34, .7)
    s.clk.rit(17 * 4, 18 * 4, .8)
    s.pad(0, 4.2, .28, IN, celli="E2 B2", bass="E1")
    s.pl("harp", 1, "E3 B3", 6, .3)
    s.pl("harp", 2.5, "D4", 4, .24)
    s.ph("duduk", 3, "r:2 D4:1~ F4+40/E4:1~ | E4:4~ | E4:1 r:1 G4:1~ F4+40:1~ | E4:3 r:1", .44)
    s.pad(4, 3, .28, celli="E2 B2")
    s.pl("harp", 6.75, "B3 E4", 4, .26)
    s.ph("duduk", 7, "E4:.5~ F4+40:.5~ G4:2~ A4:1~ | G4:1~ F4+40:.5~ G4:.5~ E4:2 | r:1 D4:1~ G4:1~ F4+40:1~ | E4:3.5 r:.5", .48)
    s.pad(7, 2, .28, celli="C3 G3", violas="E4")
    s.pad(9, 1, .26, celli="D3 A3")
    s.pad(10, 2, .28, celli="E2 B2")
    # the harp, a few plain notes
    s.ph("harp", 11, "r:1 B3:1 E4:1 G4:1 | A4:2 G4:1 E4:1 | D4:4", .38)
    s.pad(12, 1.9, .24, celli="A2 E3", violas="C4")
    s.pl("harp", 12, "A2 E3", 6, .28)
    s.pl("harp", 13.5, "D3 A3", 5, .28)
    # climbing: the fourth, the fifth, a voice or two underneath
    s.pad(14, 2, .3, celli="A2 E3", choir="A3 E4")
    s.pad(16, 2, .3, celli="G2 D3", choir="B3 D4")
    s.ph("duduk", 14, "A4:2.5~ G4:.5~ A4:1~ | B4:2~ C5:.5~ B4:.5~ A4:1~ | G4:1.5~ A4:.5~ B4:1~ A4:.5~ G4:.5~ | A4:3 r:1", .52)
    s.pad(18, 2, .3, celli="C3 G3", choir="C4 E4")
    s.pad(20, 2, .28, celli="D3 A3", choir="A3 D4")
    s.ph("duduk", 18, "r:1 B4:1~ C5:1.5~ D5:.5~ | B4:2~ A4:.5~ B4:.5~ G4:1~ | A4:1~ G4:.5~ F4+40:.5~ G4:1~ E4:1~ | D4:3 r:1", .52)
    s.pad(22, 2.6, .28, celli="E2 B2", bass="E1")
    s.ph("duduk", 22, "D4:.5~ F4+40:.5~ E4:3~ | E4:2.5 r:1.5", .42, FALL)
    # quiet: harp and air
    s.pl("harp", 23.5, "E3 B3 D4 G4", 6, .34, .12)
    s.pl("harp", 25, "C3 G3 B3 E4", 6, .32, .12)
    s.pl("harp", 26.5, "A2 E3 C4 D4", 6, .3, .12)
    s.ph("harp", 27.25, "G4:.5 A4:.5 B4:2 |", .32)
    s.pad(25, 3, .22, violas="E3 B3")
    # the first call again an octave of air above it
    s.pad(28, 2, .28, celli="E2 B2", choir="B3 E4")
    s.pad(30, 2, .28, celli="C3 G3", choir="G3 E4")
    s.pad(32, 1.1, .26, celli="D3 A3")
    s.pad(33, 3.4, .26, celli="E2 B2", bass="E1")
    s.ph("duduk", 28, "r:1 G4:1~ F4+40:1~ E4:1~ | E4:2.5 r:.5 D4:.5~ E4:.5~ | G4:2~ A4:.5~ G4:.5~ F4+40:1~ | G4:1~ E4:3", .46)
    s.ph("duduk", 32, "r:1 D4:1~ G4:1~ F4+40:1~ | E4:4~ | E4:2 r:2", .4, FALL)
    s.pl("harp", 34, "B3 E4", 5, .28)
    s.pl("harp", 35, "E2 B2 E3 B3", 8, .3, .15)
    s.pl("harp", 36.25, "G4", 6, .2)
    return s


# ------------------------------------------------------------------ 4: plucked lyre and clarinet, G, light three

def calm_4():
    s = Piece(84, 3, 41, rubato=.03, room_rt=2.0,
              levels={"frame_drum": -4, "santur": -1, "clarinet": -1.5, "violas": -4, "celli": -3})
    # G with a flat seventh
    A1 = "D4:1 G4:1 A4:1 | B4:2 A4:1 | G4:1 E4:1 G4:1 | D4:2 r:1"
    A2 = "E4:1 G4:1 A4:1 | B4:1 C5:1 A4:1 | F4:1 A4:1 G4:1 | G4:2 r:1"
    C1 = "B4:2~ C5:.5~ B4:.5~ | A4:2~ G4:1~ | A4:1~ B4:1~ G4:1~ | E4:2.5 r:.5"
    C2 = "C5:2~ D5:.5~ C5:.5~ | B4:1~ G4:1~ A4:1~ | F4:1.5~ G4:.5~ A4:1~ | G4:2.5 r:.5"

    def base(bar, roots, vel=.36):
        """Lyre bass: a low note and, now and then, an answer on two or three."""
        for i, c in enumerate(roots.split()):
            if c == "-":
                continue
            ks = c.split("/")
            s.note("cello_pizz", (bar + i) * 3, ks[0], 2.5, vel)
            for k, b in zip(ks[1:], (1, 2) if len(ks) > 2 else ((2,) if i % 3 else (1,))):
                s.note("viola_pizz", (bar + i) * 3 + b, k, 1.5, vel * .68)

    def tap(bar, bars, vel=.26):
        for i in range(bars):
            if s.rng.random() < .85:
                s.hit("frame_drum", (bar + i) * 3, vel, tune=2)
            if s.rng.random() < .4:
                s.hit("frame_drum", (bar + i) * 3 + 2, vel * .6, tune=5)

    s.clk.rit(34 * 3 + 1, 36 * 3, .78)
    s.clk.rit(59 * 3, 60 * 3, .8)
    s.end(78, 73, .62)
    base(0, "G2/D3 - G2/D3/G3 -", .32)
    s.pad(0, 4, .2, IN, celli="G2 D3")
    s.pad(3.8, 4.2, .18, celli="G2 D3")
    s.pad(8, 4, .18, celli="C3 G3")
    s.ph("lyre", 1.67, "D4:1 | G4:2 r:1 |", .3)
    s.ph("lyre", 4, A1, .46)
    base(4, "G2/D3 G2/B3 C3/G3 G2/D3")
    s.ph("lyre", 8, A2, .5)
    base(8, "C3/G3 G2/D3/G3 F2/C3 G2/D3")
    # the reed pipe replies
    s.pad(12, 4, .2, celli="G2 D3")
    s.ph("clarinet", 12, C1, .4)
    base(12, "G2/D3 D3/A3 E3/B3 E3")
    s.pad(16, 3.8, .22, celli="C3 G3")
    s.ph("clarinet", 16, C2, .42)
    base(16, "C3/G3 E3/B3 F2/C3 G2/D3")
    s.ph("lyre", 19.67, "D4:.5 E4:.5 |", .34)
    # the tune with a small dance in it
    s.ph("lyre", 20, "D4:1 G4:.5 A4:.5 G4:1 | B4:1.5 C5:.5 A4:1 | G4:1 E4:.5 F4:.5 G4:1 | D4:2 r:1", .5)
    s.ph("lyre", 24, "E4:1 G4:1 A4:.5 B4:.5 | D5:1.5 B4:.5 A4:1 | F4:1 A4:.5 G4:.5 F4:1 | G4:2 r:1", .52)
    base(20, "G2/D3 G2/B3/D3 C3/G3 G2/D3 C3/G3 G2/D3/B3 F2/C3 G2/D3", .38)
    tap(20, 14)
    # middle: E minor side, clarinet low, lyre in thirds of a phrase
    s.pad(28, 2, .22, celli="E3 B3")
    s.pad(30, 2, .22, celli="A2 E3", violas="C4")
    s.pad(32, 3.6, .22, celli="D3 A3")
    s.ph("clarinet", 28, "E4:1.5~ G4:.5~ B4:1~ | A4:1~ G4:1~ E4:1 | C4:1~ E4:1~ G4:1~ | A4:2.5 r:.5", .42)
    s.ph("lyre", 31.33, "E4:.5 A4:.5 C5:1 |", .36)
    s.ph("clarinet", 32, "F4:1.5~ G4:.5~ A4:1~ | C5:1~ B4:.5~ A4:.5~ G4:1~ | A4:3~ | A4:1.5 r:1.5", .42)
    base(28, "E3/B3 - A2/E3 A2/C4 D3/A3 G2/D3 D3/A3 -", .34)
    # rest: struck strings far off, no pulse
    s.pl("santur", 36, "G3 D4", 5, .32, .08)
    s.pl("santur", 37.33, "B4", 4, .24)
    s.pl("santur", 38.67, "C4 G4", 5, .3, .08)
    s.pl("santur", 40, "D5", 4, .22)
    s.pl("santur", 41, "F3 C4 A4", 5, .28, .08)
    s.ph("lyre", 42.33, "D4:.5 F4:.5 A4:1 | G4:3 |", .34)
    s.pad(35.7, 3.3, .22, celli="G2 D3", violas="B3")
    s.pad(38.6, 2.6, .22, celli="C3 G3", violas="E4")
    s.pad(41, 4.2, .22, celli="F2 C3", violas="A3")
    # both together: the clarinet sings long notes over the plucked tune
    s.ph("lyre", 45, A1, .46)
    s.ph("clarinet", 45, "r:3 | D4:2~ F4:1~ | E4:3~ | D4:2 r:1", .34)
    s.ph("lyre", 49, A2, .5)
    s.ph("clarinet", 49, "G4:2~ E4:1~ | D4:3~ | C4:2~ D4:1~ | B3:2.5 r:.5", .36)
    base(45, "G2/D3 G2/B3 C3/G3 G2/D3 C3/G3 G2/D3/G3 F2/C3 G2/D3", .36)
    tap(45, 15, .25)
    s.pad(53, 3.7, .22, celli="G2 D3")
    s.pad(57, 2.8, .24, celli="C3 G3", violas="E4")
    s.ph("clarinet", 53, "B4:2~ C5:.5~ B4:.5~ | D5:2~ B4:1~ | A4:1~ B4:.5~ A4:.5~ G4:1~ | E4:2.5 r:.5", .44)
    s.ph("clarinet", 57, C2, .42)
    base(53, "G2/D3 G2/B3 D3/A3 E3/B3 C3/G3 E3/B3 F2/C3 G2/D3", .36)
    s.ph("lyre", 56, "r:1 B4:.5 A4:.5 G4:1 |", .34)
    # home
    s.ph("lyre", 62, "D4:1 G4:1 A4:1 | B4:2 A4:1 | G4:1 E4:1 F4:1 | D4:2 r:1", .44)
    s.ph("lyre", 66, "E4:1 G4:1 A4:1 | B4:1 A4:1 G4:1 | F4:1 A4:1 G4:1 | G4:3", .42, FALL)
    base(62, "G2/D3 G2/B3 C3/G3 G2 C3/G3 G2/D3 F2/C3 G2/D3", .33)
    s.pad(69, 4, .2, celli="G2 D3")
    s.ph("clarinet", 70, "r:1 A4:1~ B4:1~ | G4:2.5 r:.5 |", .32, FALL)
    s.ph("lyre", 73, "D4:1 G4:1 A4:1 | B4:3 |", .32, FALL)
    s.pad(72.8, 4, .2, celli="G2 D3")
    s.pl("santur", 75, "G3 D4", 8, .17, .16)
    s.pl("lyre", 76, "B4", 4, .2)
    s.note("cello_pizz", 75 * 3, "G2", 6, .26)
    return s


# ------------------------------------------------------------------ 5: low strings at night, C nikriz

def calm_5():
    s = Piece(56, 4, 53, rubato=.035, room_rt=2.8, levels={"choir": -6, "violas": -1.5, "celli": 0, "harp": -1.5,
                                                          "bass": -2, "violins": -4})
    s.clk.rit(11 * 4 + 2, 12 * 4, .8)
    s.clk.rit(29 * 4 + 2, 30 * 4, .85)
    s.end(42, 38, .66)
    s.pad(0, 4.1, .2, IN, bass="C2", celli="C3 G3")
    s.pl("harp", 0, "C3 G3", 5, .34)
    s.pl("harp", 1, "D4 Eb4", 4, .28, .3)
    s.pl("harp", 2, "C3 G3 A3", 5, .32)
    s.ph("harp", 3, "r:1 F#4:1 G4:2 |", .3)
    # the cellos speak alone
    s.ph("celli", 4, "G3:2.5~ A3:.5~ G3:1~ | F#3:1~ Eb3:1~ D3:2 | Eb3:1.5~ F#3:.5~ G3:1~ A3:1~ | G3:3 r:1", .42)
    s.pl("harp", 5.5, "D3 A3", 4, .28)
    s.pl("harp", 7.25, "C3 G3 D4", 5, .3)
    s.ph("celli", 8, "G3:1.5~ Bb3:.5~ A3:1~ G3:1~ | C4:2~ Bb3:1~ A3:1~ | G3:1~ F#3:.5~ G3:.5~ Eb3:1~ D3:1~ | C3:3.5 r:.5", .46)
    s.pad(8, 2, .22, bass="C2")
    s.pad(10, 2, .22, bass="G1")
    s.pl("harp", 8, "C3 G3", 4, .28)
    s.pl("harp", 9, "F3 C4 Eb4", 4, .3)
    s.pl("harp", 11, "C3 G3 Eb4", 5, .32, .1)
    # violas answer, harp under them
    s.ph("violas", 12, "r:1 Eb4:1~ D4:1~ C4:1~ | D4:1.5~ Eb4:.5~ F#4:1~ Eb4:1~ | D4:3 r:1 | r:4", .4)
    s.ph("violas", 15, "r:2 G4:1~ F#4:1~ | Eb4:1.5~ F#4:.5~ G4:1~ A4:1~ | G4:1~ F#4:1~ D4:1~ Eb4:1~ | D4:3.5 r:.5", .42)
    s.pad(12, 2, .24, celli="C3 G3")
    s.pad(14, 1.8, .24, celli="G2 D3")
    s.pad(16, 2, .24, celli="C3 G3")
    s.pad(18, 1.7, .24, celli="D3 A3")
    s.ph("harp", 12, "C3:1 G3:3 | r:1 A3:1 C4:2 | G2:1 D3:1 Bb3:2 | r:2 G3:1 Bb3:1", .3, FALL)
    s.ph("harp", 16, "C3:1 G3:1 Eb4:2 | r:4 | D3:1 A3:1 F#4:2 | r:4", .3, FALL)
    # harp and distant voices; nothing hurries
    s.pad(20, 2, .28, choir="G3 C4", bass="C2")
    s.pad(22, 2, .28, choir="A3 D4", bass="D2")
    s.pad(24, 2, .28, choir="G3 Bb3", bass="G1")
    s.pad(26, 2.4, .26, choir="G3 C4", bass="C2")
    s.ph("harp", 20, "G4:2 F#4:.5 G4:.5 Eb4:1 | D4:1 C4:3 | A4:2 G4:.5 A4:.5 F#4:1 | D4:4", .4)
    s.ph("harp", 24, "Bb4:1.5 A4:.5 G4:1 D4:1 | F#4:1 G4:3 | Eb4:1 D4:.5 Eb4:.5 F#4:1 D4:1 | C4:4", .42)
    s.ph("harp", 20, "C3:4 | r:2 G3:2 | D3:4 | r:2 A3:2 | G2:4 | r:1 D3:3 | C3:2 G3:2 | r:4", .28, FALL)
    s.pad(27.6, 2.6, .24, IN, celli="G2 D3")
    s.ph("harp", 28, "r:1 D4:1 Eb4:.5 D4:.5 C4:1 | Bb3:1 D4:1 G4:2 |", .34)
    s.ph("violas", 28.75, "G4:1~ | F#4:1.5~ Eb4:.5~ D4:2 |", .32)
    # full but soft
    s.pad(30, 2, .28, bass="C2", violins="G4 C5")
    s.pad(32, 2, .26, bass="F2", violins="A4 C5")
    s.pad(34, 2, .28, bass="G1", violins="G4 Bb4")
    s.pad(36, 1.9, .24, bass="C2", violas="Eb4")
    s.ph("celli", 30, "G3:2.5~ A3:.5~ G3:1~ | C4:1.5~ D4:.5~ Eb4:1~ D4:1~ | C4:1~ A3:1~ Bb3:1~ A3:1~ | F#3:1~ G3:1~ A3:2", .45, RISE)
    s.ph("celli", 34, "D4:1.5~ C4:.5~ Bb3:1~ A3:1~ | G3:1~ F#3:.5~ G3:.5~ Eb3:1~ D3:1~ | C3:4~ | C3:2 r:2", .46, FALL)
    s.ph("harp", 30, "C3:1 G3:3 | r:2 Eb4:2 | F3:1 C4:3 | r:2 D4:2 | G2:1 D3:1 Bb3:2 | r:4 | C3:1 G3:1 D4:2", .3, FALL)
    # what is left of it
    s.ph("harp", 38, "G4:2 A4:.5 G4:.5 F#4:1 | Eb4:1 D4:3 |", .32, FALL)
    s.pad(38, 3.6, .2, celli="C3 G3")
    s.pl("harp", 40.5, "C3 G3 C4 D4", 9, .23, .16)
    s.pl("harp", 41.6, "G4", 6, .18)
    return s


# ------------------------------------------------------------------ the menu theme, D hijaz

def menu_1():
    s = Piece(54, 4, 67, rubato=.025, room_rt=2.9,
              levels={"choir": -5, "violins": -1.5, "violas": -2, "celli": -1, "frame_drum": -5, "flute": -4,
                      "harp": 1, "bass": -2})
    T1 = "D4:3~ A4:1~ | Bb4:1.5~ A4:.5~ G4:1~ A4:1~ | F#4:3 D4:1~ | Eb4:1~ F#4:.5~ Eb4:.5~ D4:2"
    T2 = "D4:3~ A4:1~ | C5:1.5~ Bb4:.5~ A4:1~ G4:1~ | A4:1~ G4:.5~ F#4:.5~ Eb4:1~ F#4:1~ | D4:3.5 r:.5"
    s.clk.rit(17 * 4, 18 * 4, .82)
    s.clk.rit(25 * 4 + 1, 26 * 4, .75)
    s.end(33, 29, .66)
    s.pad(0, 2.4, .3, IN, celli="D2 A2", bass="D1")
    s.pl("harp", 0, "D3 A3 D4", 6, .36, .1)
    s.pl("harp", 1.25, "Eb4", 2, .26)
    s.pl("harp", 1.5, "D4", 3, .28)
    # the theme, one low reed
    s.ph("duduk", 2, T1, .48)
    s.ph("duduk", 6, T2, .5)
    s.pad(2, 2, .28, celli="D3 A3")
    s.pad(4, 2, .28, celli="D3 A3")
    s.pad(6, 1, .28, celli="D3 A3")
    s.pad(7, 1, .28, celli="C3 G3", violas="Eb4")
    s.pad(8, 1, .28, celli="C3 G3", violas="Eb4")
    s.pad(9, 1.2, .28, celli="D3 A3", bass="D2")
    s.pl("harp", 3, "G2 D3 Bb3", 4, .32)
    s.pl("harp", 4.5, "D3 A3 F#4", 4, .3)
    s.pl("harp", 5.5, "D3 A3", 4, .28)
    s.pl("harp", 7, "C3 G3 Eb4", 4, .33)
    s.pl("harp", 9, "D3 A3 D4", 5, .34)
    s.ph("harp", 9.5, "F#4:.5 G4:.5 A4:1 |", .32)
    # second strain: harp sings, strings carry
    s.ph("harp", 10, "G4:2 Bb4:1 A4:1 | D5:3 C5:1 | Bb4:1.5 C5:.5 A4:1 G4:1 | F#4:4", .52)
    s.ph("harp", 10, "G2:1 D3:1 Bb3:2 | Bb2:1 F3:3 | C3:1 G3:1 Eb4:2 | D3:1 A3:3", .34, FALL)
    s.ph("celli", 14, "G3:2~ Bb3:1~ D4:1~ | Eb4:1.5~ D4:.5~ C4:1~ Bb3:1~ | A3:1~ Bb3:.5~ A3:.5~ G3:1~ F#3:1~ | A3:3.5 r:.5", .5)
    s.ph("harp", 14, "G2:1 D3:1 G4:2 | C3:1 G3:1 Eb4:2 | D3:1 A3:3 | D3:1 A3:1 D4:1 F#4:1", .34, FALL)
    s.pad(10, 2, .27, celli="G2 D3", violas="Bb3")
    s.pad(12, 1, .27, celli="C3 G3", violas="Eb4")
    s.pad(13, 1, .27, celli="D3 A3", violas="F#4")
    s.pad(14, 1, .27, bass="G1", violas="D4")
    s.pad(15, 1, .27, bass="C2", violas="G4")
    s.pad(16, 1.9, .27, bass="D2", violas="D4 F#4")
    # the theme whole: violins and flute, voices, one hand on a drum
    s.ph("violins", 18, T1, .46)
    s.ph("violins", 22, T2, .5)
    s.ph("flute", 18, T1, .32, transpose=12)
    s.ph("flute", 22, T2, .34, transpose=12)
    for bar, c, ch, b in ((18, "D3 A3", "A3 D4", "D2"), (19, "G2 D3", "Bb3 D4", "G1"), (20, "D3 A3", "A3 D4", "D2"),
                          (21, "C3 G3", "G3 C4", "C2"), (22, "D3 A3", "A3 D4", "D2"), (23, "A2 E3", "A3 C4", "A1"),
                          (24, "C3 G3", "G3 C4", "C2"), (25, "D3 A3", "A3 D4", "D2")):
        s.pad(bar, 1.12, .34, [(0, .55), (.5, 1), (1, .5)], celli=c, choir=ch, bass=b)
        if bar != 23:
            s.pl("harp", bar, c, 4, .36)
        s.hit("frame_drum", bar * 4, .42)
        if bar % 2:
            s.hit("frame_drum", bar * 4 + 2.5, .24, tune=2)
            s.hit("frame_drum", bar * 4 + 3, .3, tune=2)
        elif bar > 18:
            s.hit("frame_drum", bar * 4 + 3, .24, tune=2)
    # alone again
    s.pad(26, 3, .26, celli="D2 A2")
    s.pad(29, 3.6, .24, celli="D2 A2", bass="D1")
    s.ph("duduk", 27, "D4:3~ A4:1~ | Bb4:1.5~ A4:.5~ G4:1~ F#4:1~ | Eb4:1~ F#4:.5~ Eb4:.5~ D4:2~ | D4:2 r:2", .4, FALL)
    s.pl("harp", 28, "G2 D3", 5, .28)
    s.pl("harp", 29.5, "D3 A3", 5, .28)
    s.ph("harp", 30.5, "D4:1 A4:1 | Bb4:1.5 A4:.5 F#4:2 |", .3, FALL)
    s.pl("harp", 32.5, "D2 A2 D3 A3 D4", 9, .2, .17)
    return s


PIECES = {f.__name__: f for f in (calm_1, calm_2, calm_3, calm_4, calm_5, menu_1)}

if __name__ == "__main__":
    for nm in sys.argv[1:] or PIECES:
        p = os.path.join(OUT, "music_%s.ogg" % nm)
        piece = PIECES[nm]()
        x = piece.master(p, lufs=-24., peak=-6., ride=.55, narrow=True)
        print(nm, "%d:%02d" % divmod(len(x) // 44100, 60), os.path.getsize(p) // 1024, "KB", "room %.1f LU" % piece.room_measured, flush=True)
