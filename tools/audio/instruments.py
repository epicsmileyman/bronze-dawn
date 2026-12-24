"""Shared sample renderer for the music of Bronze Dawn.

Recorded instruments (VSCO-2-CE, CC0) and a few colours from FluidR3 (MIT) are played note by note:
velocity layers, round robins, nearest-sample pitch shift, legato with a small glide, humanised time,
per-instrument EQ / pan / reverb send, a dark convolution room, gentle limiting, LUFS normalisation, ogg.

Sample paths: env VSCO_DIR, VSCO1_DIR, SF2 (defaults below). Nothing from the libraries goes in the repo.

    from instruments import Score, Clock
    clk = Clock(66, rubato=0.03, seed=3)            # beats -> seconds, with ritardandi: clk.rit(b0, b1, 0.7)
    s = Score(clk, seed=3)
    s.play("harp", 0, "D3:1 A3:1 D4:2 r:1 F4:3", vel=0.5)
    s.chord("harp", 8, "D3 A3 F4", 4, vel=.4, roll=.05)
    s.hit("frame_drum", 8, vel=.5)
    s.master("out.ogg", lufs=-24)
"""
import glob
import hashlib
import json
import os
import re
import struct
import subprocess
import tempfile

import numpy as np
import pyloudnorm
import soundfile as sf
from scipy import signal
from scipy.ndimage import minimum_filter1d, uniform_filter1d

SR = 44100
VSCO = os.environ.get("VSCO_DIR", "/home/claude/samples/vsco")
VSCO1 = os.environ.get("VSCO1_DIR", "/home/claude/samples/vsco1perc")
SF2 = os.environ.get("SF2", "/usr/share/sounds/sf2/FluidR3_GM.sf2")
CACHE = os.environ.get("AUDIO_CACHE", "/tmp/bronze_audio_cache")

STEP = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def midi(n):
    """"A4" -> 69, "Bb3", "F#4"; "E4-" a quarter tone flat, "E4+30" 30 cents sharp. Numbers pass through."""
    if not isinstance(n, str):
        return float(n)
    m = re.match(r"^([A-G])([#b]?)(-?\d)(?:(-|\+)(\d*))?$", n)
    if not m:
        raise ValueError("note? " + n)
    v = STEP[m[1]] + {"#": 1, "b": -1, "": 0}[m[2]] + 12 * (int(m[3]) + 1)
    if m[4]:
        v += (-1 if m[4] == "-" else 1) * float(m[5] or 50) / 100.0
    return float(v)


def db(x):
    return 10 ** (x / 20.0)


# ------------------------------------------------------------------ resampling

_TAPS, _PH = 24, 1024


def _sinc_table(cut):
    x = np.arange(_TAPS) - _TAPS // 2 + 1
    fr = np.arange(_PH + 1)[:, None] / _PH
    d = x[None, :] - fr
    w = np.kaiser(4097, 7.5)
    win = np.interp((d / (_TAPS / 2) + 1) / 2, np.linspace(0, 1, 4097), w, 0, 0)
    t = np.sinc(d * cut) * cut * win
    return (t / t.sum(1, keepdims=True)).astype(np.float32)


_tables = {}


def read_at(x, pos):
    """Samples x (n, ch) at fractional positions, windowed sinc (band-limited when read faster)."""
    speed = max(1.0, float(np.max(np.diff(pos)))) if len(pos) > 1 else 1.0
    cut = round(min(1.0, 1.0 / speed) * 0.97, 2)
    if cut not in _tables:
        _tables[cut] = _sinc_table(cut)
    tab = _tables[cut]
    pad = np.pad(x, ((_TAPS, _TAPS + 2), (0, 0)))
    i = np.floor(pos).astype(np.int64)
    ph = ((pos - i) * _PH + 0.5).astype(np.int64)
    ok = (i >= 0) & (i < len(x))
    i = np.clip(i, 0, len(x) - 1)
    out = np.empty((len(pos), x.shape[1]), np.float32)
    off = np.arange(_TAPS) - _TAPS // 2 + 1 + _TAPS
    for a in range(0, len(pos), 65536):
        s = slice(a, a + 65536)
        out[s] = np.einsum("ntc,nt->nc", pad[i[s][:, None] + off[None, :]], tab[ph[s]])
    out[~ok] = 0
    return out


# ------------------------------------------------------------------ sample analysis

def find_f0(x, lo=28.0, hi=2600.0, expect=None):
    """Fundamental by normalised autocorrelation on the steady part; expect (Hz) narrows the search."""
    m = x.mean(1) if x.ndim > 1 else x
    env = uniform_filter1d(np.abs(m), 2205)
    p = int(np.argmax(env > env.max() * 0.5))
    seg = m[p + 3000:p + 3000 + 32768]
    if len(seg) < 8192:
        seg = m[p:p + 32768]
    seg = seg - seg.mean()
    n = len(seg)
    X = np.abs(np.fft.rfft(seg * np.hanning(n), 4 * n)) ** 2
    ac = np.fft.irfft(X)[:n]
    wc = np.fft.irfft(np.abs(np.fft.rfft(np.hanning(n), 4 * n)) ** 2)[:n]
    r = ac / np.maximum(wc, wc[0] * 0.02) / ac[0]
    if expect:
        lo, hi = expect / 1.12, expect * 1.12
    a, b = max(2, int(SR / hi)), min(n // 2, int(SR / lo) + 2)
    if expect:
        k = a + int(np.argmax(r[a:b]))
    else:
        pk = signal.argrelmax(r[a:b])[0] + a
        if not len(pk):
            return None
        k = int(next(q for q in pk if r[q] >= 0.88 * r[pk].max()))
    # refine on a far multiple of the period
    period = float(k)
    for mult in (1, 2, 4, 8, 16):
        c = int(round(period * mult))
        w = max(2, int(period * 0.12))
        if c - w < 1:
            continue
        if c + w + 2 >= min(n // 2, len(r)):
            break
        j = c - w + int(np.argmax(r[c - w:c + w + 1]))
        y0, y1, y2 = r[j - 1], r[j], r[j + 1]
        den = y0 - 2 * y1 + y2
        period = (j + (0.5 * (y0 - y2) / den if den else 0)) / mult
    return SR / period


def prep(x, sr):
    """Trim silence before the attack, short fade in, remove DC and rumble."""
    if sr != SR:
        g = np.gcd(sr, SR)
        x = signal.resample_poly(x, SR // g, sr // g, axis=0)
    x = signal.sosfiltfilt(signal.butter(2, 25, "hp", fs=SR, output="sos"), x, axis=0) if len(x) > 200 else x
    e = np.abs(x).max(1)
    a = int(np.argmax(e > e.max() * 0.02))
    a = max(0, a - 220)
    x = x[a:].astype(np.float32).copy()
    f = min(110, len(x))
    x[:f] *= np.linspace(0, 1, f)[:, None]
    f = min(4000, len(x))
    x[-f:] *= (np.linspace(1, 0, f) ** 2)[:, None]
    return x


# ------------------------------------------------------------------ instruments
# kind: "ring" plucked or struck, rings out by itself; "sus" held, faded at note end; "perc" unpitched.
# files: glob; vel: regex group for the layer, ordered list soft -> loud. gm: FluidR3 (bank, program).
# eq: hp/lp Hz, bells (Hz, dB, Q). level dB on the bus; pan -1..1; send = reverb send dB.

INSTR = {
    # plucked
    "harp": dict(kind="ring", files="Strings/Harp/*.wav", oct=0, level=0, pan=-.18, send=-9,
                 hp=55, lp=6500, bells=[(2800, -3, .8), (250, 1, .8)], rel=.5),
    "lyre": dict(kind="ring", files="Strings/Violin Section/Pizz/*.wav", vel=(r"_v(\d)_", "12"),
                 level=-1, pan=.22, send=-10, hp=90, lp=5000, bells=[(2600, -3, .8)], rel=.3),
    "viola_pizz": dict(kind="ring", files="Strings/Viola Section/pizz/*.wav", vel=(r"_v(\d)_", "12"),
                       level=-1, pan=.15, send=-10, hp=80, lp=4800, bells=[(2600, -3, .8)], rel=.3),
    "cello_pizz": dict(kind="ring", files="Strings/Cello Section/pizzT/*.wav", vel=(r"_v(\d)_", "12"),
                       level=0, pan=.1, send=-11, hp=45, lp=4000, bells=[(2400, -2, .8)], rel=.35),
    "bass_pizz": dict(kind="ring", files="Strings/Solo Contrabass/Pizz/*.wav", vel=(r"_v(\d)_", "13"),
                      level=0, pan=0., send=-14, hp=32, lp=2500, bells=[], rel=.35),
    "oud": dict(kind="ring", gm=(0, 24), level=0, pan=.2, send=-11, hp=65, lp=4200,
                bells=[(180, 2, .9), (420, 1.5, 1.), (2600, -4, .8)], rel=.18, course=(7, .011)),
    "santur": dict(kind="ring", gm=(0, 15), level=-3, pan=-.3, send=-8, hp=120, lp=5000,
                   bells=[(3000, -5, .7)], rel=.4),
    # winds
    "flute": dict(kind="sus", files="Woodwinds/Flute/susvib/*.wav", level=0, pan=.12, send=-7,
                  hp=150, lp=5200, bells=[(2800, -4, .8)], rel=.16, atk=.05),
    "ney": dict(kind="sus", files="Woodwinds/Flute/susNV/*.wav", vel=(r"_v(\d)_", "123"), level=0, pan=.1,
                send=-6, hp=140, lp=4600, bells=[(500, 1.5, .8), (2700, -4, .8)], rel=.2, atk=.07,
                vib=(4.6, 11, .7)),
    "clarinet": dict(kind="sus", files="Woodwinds/Clarinet/susLong/*.wav", vel=(r"_v(\d)_", "123"), level=0,
                     pan=-.12, send=-7, hp=100, lp=4000, bells=[(2500, -4, .8)], rel=.15, atk=.05,
                     vib=(4.8, 8, .8)),
    "duduk": dict(kind="sus", gm=(0, 69), level=-1, pan=-.1, send=-7, hp=110, lp=2700,
                  bells=[(420, 2, .8), (1700, -3, .8)], rel=.18, atk=.07, vib=(5.0, 10, .9)),
    "oboe": dict(kind="sus", files="Woodwinds/Oboe/Vib/*.wav", vel=(r"_v(\d)_", "13"), level=-2, pan=-.1,
                 send=-7, hp=160, lp=4000, bells=[(1400, -2, .8), (2800, -5, .8)], rel=.15, atk=.05),
    "bassoon": dict(kind="sus", files="Woodwinds/Bassoon/vib/*.wav", vel=(r"_v(\d)_", "12"), level=-1, pan=-.2,
                    send=-8, hp=55, lp=3200, bells=[(2400, -4, .8)], rel=.15, atk=.05),
    # bowed
    "violins": dict(kind="sus", files="Strings/Violin Section/susVib/*.wav", vel=(r"_v(\d)", "12"), level=-3,
                    pan=-.35, send=-6, hp=150, lp=4800, bells=[(2800, -5, .7)], rel=.45, atk=.35),
    "violas": dict(kind="sus", files="Strings/Viola Section/susvib/*.wav", vel=(r"_v(\d)_", "12"), level=-2,
                   pan=.28, send=-6, hp=100, lp=4000, bells=[(2600, -4, .7)], rel=.5, atk=.35),
    "celli": dict(kind="sus", files="Strings/Cello Section/susvib/*.wav", vel=(r"_v(\d)_", "13"), level=-1,
                  pan=.12, send=-7, hp=48, lp=3600, bells=[(2400, -4, .7)], rel=.5, atk=.3),
    "bass": dict(kind="sus", files="Strings/Solo Contrabass/SusVib/*.wav", vel=(r"_v(\d)_", "13"), level=-2,
                 pan=0., send=-12, hp=32, lp=1800, bells=[], rel=.4, atk=.25),
    "violin": dict(kind="sus", files="Strings/Solo Violin/Arco Vib/*.wav", vel=(r"_([pf])\.wav", "pf"), level=-2,
                   pan=-.15, send=-6, hp=170, lp=4500, bells=[(1200, -1, .8), (2900, -5, .7)], rel=.25, atk=.09),
    "celli_trem": dict(kind="sus", files="Strings/Cello Section/trem/*.wav", level=-2, pan=.12, send=-8,
                       hp=48, lp=3600, bells=[(2400, -4, .7)], rel=.4, atk=.2),
    "celli_spic": dict(kind="ring", files="Strings/Cello Section/spic/*.wav", vel=(r"_v(\d)_", None), level=0,
                       pan=.12, send=-11, hp=48, lp=3800, bells=[(2400, -4, .7)], rel=.25),
    "violas_spic": dict(kind="ring", files="Strings/Viola Section/spic/*.wav", vel=(r"_v(\d)_", None), level=-1,
                        pan=.28, send=-10, hp=100, lp=4000, bells=[(2600, -4, .7)], rel=.25),
    "bass_spic": dict(kind="ring", files="Strings/Solo Contrabass/Spic/*.wav", vel=(r"_v(\d)_", None), level=0,
                      pan=0., send=-13, hp=32, lp=2500, bells=[], rel=.25),
    # voices and brass
    "choir": dict(kind="sus", gm=(0, 53), level=-4, pan=0., send=-4, hp=120, lp=2800,
                  bells=[(2200, -4, .7)], rel=.9, atk=.7),
    "choir_ah": dict(kind="sus", gm=(0, 52), level=-4, pan=0., send=-4, hp=120, lp=2800,
                     bells=[(2200, -4, .7)], rel=.8, atk=.6),
    "horn": dict(kind="sus", files="Brass/F Horn/sus/*.wav", vel=(r"_v(\d)_", None), level=-3, pan=-.25,
                 send=-5, hp=70, lp=2600, bells=[(1800, -3, .8)], rel=.3, atk=.08),
    # drums (keys: any; pitch shift in semitones with tune=)
    "frame_drum": dict(kind="perc", root=1, files="VSCO 1 Percussion/drums/other/ethnic/giant/hand/*_hit_*.wav",
                       vel=(r"_hit_(p+|mp|f+)_", ["ppp", "pp", "p", "mp", "f", "ff"]), level=0, pan=-.08,
                       send=-11, hp=38, lp=3500, bells=[(2500, -3, .8)], rel=.4),
    "big_drum": dict(kind="perc", root=1, files="VSCO 1 Percussion/drums/other/ethnic/giant/mallet/*.wav",
                     vel=(r"_hit_(p+|mf|f+)_", ["pp", "mf", "f", "ff"]), level=0, pan=.05, send=-10, hp=32,
                     lp=2500, bells=[], rel=.6),
    "darbuka_low": dict(kind="perc", root=1, files="VSCO 1 Percussion/drums/other/ethnic/congo/open/ethnicLow*.wav",
                        vel=(r"_hit_(p+|mp|f+)_", ["pp", "mp", "f"]), level=-2, pan=.18, send=-12, hp=60,
                        lp=4500, bells=[(3000, -3, .8)], rel=.3),
    "darbuka_mute": dict(kind="perc", root=1, files="VSCO 1 Percussion/drums/other/ethnic/congo/muted/*.wav",
                         vel=(r"_hit_(p+|mp|f+)_", ["pp", "mp", "f"]), level=-4, pan=.25, send=-12, hp=90,
                         lp=4500, bells=[(3000, -3, .8)], rel=.2),
    "tambourine": dict(kind="perc", files="Percussion/Tamb1-Hit_*.wav", vel=(r"_v(\d)_", "12"), level=-14,
                       pan=.35, send=-9, hp=300, lp=6000, bells=[(3500, -3, .8)], rel=.3),
    "timpani": dict(kind="perc", files="Percussion/Timpani/Timpani*_Hit_*.wav", vel=(r"_v(\d)_", "13"), level=-2,
                    pan=.1, send=-9, hp=35, lp=2200, bells=[], rel=.8),
}


def _smf(events, ticks=480):
    """A tiny one-track MIDI file from (second, bytes); 120 bpm, 960 ticks a second."""
    out, last = b"", 0
    for t, msg in sorted(events, key=lambda e: e[0]):
        tick = int(round(t * 960))
        d, last = tick - last, tick
        v = [d & 127]
        while d > 127:
            d >>= 7
            v.append((d & 127) | 128)
        out += bytes(reversed(v)) + msg
    out += b"\x00\xff\x2f\x00"
    return b"MThd" + struct.pack(">IHHH", 6, 0, 1, ticks) + b"MTrk" + struct.pack(">I", len(out)) + out


def _fluid(bank, prog, keys, vels, hold, gap):
    """Plays keys x vels dry through fluidsynth, returns {(key, vel): stereo}."""
    ev, t, where = [(0, bytes([0xB0, 0, bank])), (0, bytes([0xC0, prog]))], .1, {}
    for k in keys:
        for v in vels:
            where[(k, v)] = t
            ev += [(t, bytes([0x90, k, v])), (t + hold, bytes([0x80, k, 0]))]
            t += hold + gap
    with tempfile.TemporaryDirectory() as d:
        open(d + "/a.mid", "wb").write(_smf(ev))
        subprocess.run(["fluidsynth", "-ni", "-R", "0", "-C", "0", "-g", "0.6", "-r", str(SR), "-O", "float",
                        "-T", "wav", "-F", d + "/a.wav", SF2, d + "/a.mid"], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        x, _ = sf.read(d + "/a.wav", always_2d=True, dtype="float32")
    return {kv: x[int(a * SR):int((a + hold + gap * .98) * SR)] for kv, a in where.items()}


class Instrument:
    def __init__(self, name):
        self.name, self.d = name, INSTR[name]
        self.kind = self.d["kind"]
        self.zones = []           # dicts: root (midi float), layer, x, gain
        self.last = {}
        self.data = {}
        os.makedirs(CACHE, exist_ok=True)
        if "gm" in self.d:
            self.layers = [50, 90]
        else:
            self._scan()

    def _scan(self):
        base = VSCO1 if self.d.get("root") else VSCO
        files = sorted(glob.glob(os.path.join(base, self.d["files"])))
        if not files:
            raise FileNotFoundError("%s: no samples %s/%s" % (self.name, base, self.d["files"]))
        vr = self.d.get("vel")
        found = [re.search(vr[0], os.path.basename(f))[1] if vr and re.search(vr[0], os.path.basename(f)) else ""
                 for f in files]
        order = list(vr[1]) if vr and vr[1] else sorted(set(found))
        key = hashlib.md5(json.dumps([files, self.kind, "v6"]).encode()).hexdigest()[:12]
        cf = os.path.join(CACHE, "%s_%s.json" % (self.name, key))
        meta = json.load(open(cf)) if os.path.exists(cf) else {}
        for f, l in zip(files, found):
            if f not in meta:
                x = self._load(f)
                m = [0.0, 0.0]
                w = min(len(x), int(SR * (.25 if self.kind != "sus" else 1.5)))
                off = 0 if self.kind != "sus" else min(int(.4 * SR), max(0, len(x) - w))
                m[1] = float(np.sqrt(np.mean(x[off:off + w] ** 2)) + 1e-9)
                if self.kind != "perc":
                    m[0] = self._root(f, x)
                meta[f] = m
            self.zones.append(dict(file=f, root=meta[f][0], rms=meta[f][1],
                                   layer=order.index(l) if l in order else 0))
        if self.kind != "perc" and "fixed" not in meta:
            self._agree(meta, files)
            meta["fixed"] = 1
            for z in self.zones:
                z["root"] = meta[z["file"]][0]
        json.dump(meta, open(cf, "w"))
        self.layers = sorted(set(z["layer"] for z in self.zones))

    def _root(self, f, x):
        """The name gives the note, the sound gives the octave (libraries disagree) and the exact tuning."""
        named = self._named(f)
        best, score = named, -1e9
        for o in (0, 12, 24, -12):
            hz = 440 * 2 ** ((named + o - 69) / 12)
            if hz > 5000 or hz < 25:
                continue
            f0 = find_f0(x, expect=hz)
            c = self._comb(x, f0)
            if c > score:
                best, score = 69 + 12 * np.log2(f0 / 440), c
        return float(best)

    def _agree(self, meta, files):
        """One library names all its octaves the same way: samples that disagree are measured again."""
        named = {f: self._named(f) for f in files}
        shift = [int(round((meta[f][0] - named[f]) / 12) * 12) for f in files]
        shift = max(set(shift), key=shift.count)
        off = float(np.median([meta[f][0] - named[f] - shift for f in files if abs(meta[f][0] - named[f] - shift) < .6]))
        for f in files:
            want = named[f] + shift
            if abs(meta[f][0] - want) > .6:
                f0 = find_f0(self._load(f), expect=440 * 2 ** ((want - 69) / 12))
                got = 69 + 12 * np.log2(f0 / 440)
                meta[f][0] = float(got if abs(got - want - off) < .35 else want + off)

    @staticmethod
    def _named(f):
        m = re.search(r"_([A-G])(#?)(-?\d)(?=[_.])", os.path.basename(f))
        return midi(m[1] + m[2] + m[3])

    @staticmethod
    def _comb(x, f0):
        """How well a harmonic comb on f0 explains the spectrum; penalises a comb an octave too low."""
        m = x.mean(1)[2000:2000 + 65536]
        X = np.abs(np.fft.rfft(m * np.hanning(len(m)), 131072))
        X = np.sqrt(X / X.max())
        g = lambda f: X[max(0, int(f * 131072 / SR) - 6):int(f * 131072 / SR) + 7].max(initial=0)
        h = [g(f0 * k) for k in range(1, 9) if f0 * k < 12000]
        if not f0 or not h:
            return -1.
        half = [g(f0 * (k - .5)) for k in range(1, 9) if f0 * k < 12000]
        w = 1 / np.arange(1, len(h) + 1) ** .5
        return float((np.array(h) * w).sum() / w.sum() - (np.array(half) * w).sum() / w.sum()
                     + .35 * (h[0] - max(half[1:3], default=0)))

    def _load(self, f):
        if f not in self.data:
            x, sr = sf.read(f, always_2d=True, dtype="float32")
            self.data[f] = prep(x[:, :2] if x.shape[1] > 1 else np.repeat(x, 2, 1), sr)
        return self.data[f]

    def need(self, keys):
        """FluidR3 colours are rendered once for the keys a score uses (every second key is enough)."""
        if "gm" not in self.d:
            return
        keys = sorted(set(int(round(k / 2.0) * 2) for k in keys))
        hold, gap = (7., 1.) if self.kind == "sus" else (4.5, .5)
        tag = hashlib.md5(json.dumps([self.d["gm"], keys, hold]).encode()).hexdigest()[:10]
        cf = os.path.join(CACHE, "gm_%s_%s.npz" % (self.name, tag))
        if os.path.exists(cf):
            z = np.load(cf)
            got = {tuple(int(q) for q in k.split("_")): z[k] for k in z.files}
        else:
            got = _fluid(*self.d["gm"], keys, self.layers, hold, gap)
            np.savez(cf, **{"%d_%d" % k: v for k, v in got.items()})
        self.zones = []
        for (k, v), x in got.items():
            x = prep(x, SR)
            fid = "gm%d_%d" % (k, v)
            self.data[fid] = x
            if self.kind == "sus":
                x = x[:int(6.8 * SR)]
                self.data[fid] = x
            w = int(SR * (.25 if self.kind != "sus" else 1.5))
            off = 0 if self.kind != "sus" else int(.4 * SR)
            f0 = find_f0(x, expect=440 * 2 ** ((k - 69) / 12))
            self.zones.append(dict(file=fid, root=float(69 + 12 * np.log2(f0 / 440)),
                                   rms=float(np.sqrt(np.mean(x[off:off + w] ** 2)) + 1e-9),
                                   layer=self.layers.index(v)))
        self.layers = [0, 1]

    def pick(self, key, vel, rng, only=None):
        layer = self.layers[min(len(self.layers) - 1, int(vel * len(self.layers)))]
        zones = [q for q in self.zones if re.search(only, q["file"])] if only else self.zones
        z = [q for q in zones if q["layer"] == layer]
        if not z:                    # this drum was not recorded that loud: the nearest layer
            near = min((abs(q["layer"] - layer) for q in zones))
            z = [q for q in zones if abs(q["layer"] - layer) == near]
        if self.kind != "perc":
            d = min(abs(q["root"] - key) for q in z)
            z = [q for q in z if abs(q["root"] - key) < d + .6]
        fresh = [q for q in z if q["file"] != self.last.get(int(key))] or z
        q = fresh[int(rng.integers(len(fresh)))]
        self.last[int(key)] = q["file"]
        return q

    def _long(self, x, n):
        """Extends a held sample by crossfading its steady middle, a different stretch each time."""
        if len(x) >= n:
            return x
        # where the player lets go: last point above 45% of the steady level
        e = uniform_filter1d(np.abs(x).max(1), 4410)
        steady = np.median(e[int(.3 * len(e)):int(.6 * len(e))])
        end = int(np.nonzero(e > steady * .55)[0][-1]) - 6000
        end = max(end, int(.4 * len(x)))
        a0 = min(int(.7 * SR), end // 4)
        xf = min(int(.6 * SR), (end - a0) // 3)
        up = np.sin(np.linspace(0, np.pi / 2, xf))[:, None].astype(np.float32)
        out, k = x[:end].copy(), 0
        while len(out) < n:
            st = a0 + int((end - a0) * (.05 + .22 * ((k * .618) % 1)))
            piece = x[st:end]
            tail = out[-xf:] * up[::-1] + piece[:xf] * up
            out = np.concatenate([out[:-xf], tail, piece[xf:]])
            k += 1
        return out

    def note(self, key, dur, vel, rng, legato_from=None, shape=None, ring=None, tune=0., vib=1., only=None,
             layer=None):
        """One note as stereo samples. legato_from: the previous key (glide, soft start). shape: gain points."""
        q = self.pick(key, vel if layer is None else layer, rng, only)
        x = self._load(q["file"]) if q["file"] not in self.data else self.data[q["file"]]
        semis = tune if self.kind == "perc" else key - q["root"]
        rate = 2 ** (semis / 12)
        rel = self.d["rel"]
        if self.kind == "sus":
            n = int((dur + rel) * SR)
        elif self.kind == "ring" and ring is None:
            n = int(min(len(x) / rate, (dur + 6) * SR))
        else:
            n = int(min(len(x) / rate, ((ring or 99) + rel) * SR))
        t = np.arange(n) / SR
        cents = np.zeros(n)
        if self.kind == "sus":
            if legato_from is not None:
                cents += (legato_from - key) * 100 * np.clip(1 - abs(key - legato_from) * .04, .35, 1) \
                    * np.exp(-(t / .045) ** 1.6)
            else:
                cents += -rng.uniform(8, 22) * np.exp(-t / .06)
            v = self.d.get("vib")
            if v and vib > 0:
                fr = v[0] * (1 + .06 * np.sin(2 * np.pi * .31 * t + rng.uniform(0, 6)))
                dep = v[1] * vib * np.clip((t - .35) / v[2], 0, 1) * (1 + .25 * np.sin(2 * np.pi * .43 * t + rng.uniform(0, 6)))
                cents += dep * np.sin(2 * np.pi * np.cumsum(fr) / SR + rng.uniform(0, 6))
        inc = rate * 2 ** (cents / 1200)
        start = int(.09 * SR) if legato_from is not None else 0
        pos = start + np.concatenate([[0], np.cumsum(inc[:-1])]) if n else np.zeros(0)
        if self.kind == "sus":
            x = self._long(x, int(pos[-1]) + 64)
        y = read_at(x, pos)
        y *= (db(-21) / q["rms"]) * (vel ** 1.35) * (1. if self.kind != "perc" else 1.4)
        e = np.ones(n, np.float32)
        if self.kind == "sus":
            a = self.d["atk"] if legato_from is None else .06
            a = int(min(a, dur * .5) * SR)
            e[:a] *= np.sin(np.linspace(0, np.pi / 2, a)) ** (1.2 if legato_from is None else 1)
            r = int(rel * SR)
            e[-r:] *= np.cos(np.linspace(0, np.pi / 2, r)) ** 1.6
            if shape is None:
                shape = [(0, .82), (.35, 1), (1, .72)]
            e *= np.interp(t, [p[0] * dur for p in shape], [p[1] for p in shape]).astype(np.float32)
        elif ring is not None or self.kind == "ring":
            hold = ring if ring is not None else dur + 5.5
            h = int(hold * SR)
            if h < n:
                e[h:] = np.exp(-np.arange(n - h) / (rel * SR / 3))
            f = min(2000, n)
            e[-f:] *= np.linspace(1, 0, f)
        return y * e[:, None]

    def channel(self, buf):
        """EQ, pan (keeps the recorded width), level; returns (dry, send)."""
        d = self.d
        sos = [signal.butter(2, d["hp"], "hp", fs=SR, output="sos"), signal.butter(2, d["lp"], "lp", fs=SR, output="sos")]
        for f, g, q in d["bells"]:
            A, w = 10 ** (g / 40), 2 * np.pi * f / SR
            al = np.sin(w) / (2 * q)
            b = [1 + al * A, -2 * np.cos(w), 1 - al * A]
            a = [1 + al / A, -2 * np.cos(w), 1 - al / A]
            sos.append(np.array([[b[0] / a[0], b[1] / a[0], b[2] / a[0], 1, a[1] / a[0], a[2] / a[0]]]))
        y = signal.sosfilt(np.vstack(sos), buf, axis=0)
        mid, side = y.mean(1), (y[:, 0] - y[:, 1]) / 2 * .7
        th = (d["pan"] + 1) * np.pi / 4
        y = np.stack([mid * np.cos(th) + side * .7, mid * np.sin(th) - side * .7], 1) * db(d["level"]) * 1.25
        return y, y * db(d["send"])


# ------------------------------------------------------------------ time

class Clock:
    """Beats to seconds: tempo changes, ritardandi and a slow drift, so nothing sits on a grid."""

    def __init__(self, bpm, rubato=.025, seed=1, beats=1200):
        self.res = 16
        n = beats * self.res
        rng = np.random.default_rng(seed + 77)
        g = np.interp(np.arange(n) / self.res, np.arange(0, beats + 4, 4), rng.normal(0, 1, beats // 4 + 1))
        self.bpm = bpm * (1 + rubato * g)
        self._t = None

    def tempo(self, b0, bpm):
        r = self.bpm[int(b0 * self.res):]
        r *= bpm / np.mean(r)
        self._t = None

    def rit(self, b0, b1, to=.75):
        """Slows from b0 to b1 down to `to` times the tempo, then a tempo again."""
        a, b = int(b0 * self.res), int(b1 * self.res)
        self.bpm[a:b] *= np.linspace(1, to, b - a) ** 1.2
        self._t = None

    def fermata(self, b, beats=1.):
        """Stretches the last quarter of a beat before b by this many beats."""
        a = int(b * self.res)
        k = max(1, self.res // 4)
        self.bpm[a - k:a] *= k / (k + beats * self.res)
        self._t = None

    def sec(self, b):
        if self._t is None:
            self._t = np.concatenate([[0], np.cumsum(60. / self.bpm / self.res)])
        return float(np.interp(b, np.arange(len(self._t)) / self.res, self._t))


# ------------------------------------------------------------------ room

def room(rt=2.4, seed=5, predelay=.022, dark=1.0):
    """A dense dark hall: decorrelated noise whose highs die first, no metallic echoes."""
    rng = np.random.default_rng(seed)
    n = int(SR * (rt * 1.25 + predelay))
    t = np.arange(n) / SR
    out = np.zeros((n, 2))
    for lo, hi, k in ((60, 250, 1.05), (250, 700, 1.), (700, 1800, .8), (1800, 4000, .5), (4000, 8000, .25)):
        nz = signal.sosfilt(signal.butter(2, [lo, hi], "bp", fs=SR, output="sos"), rng.normal(0, 1, (n, 2)), axis=0)
        r = rt * (k if lo < 700 else k / dark)
        g = {60: .8, 250: 1., 700: .8, 1800: .42 / dark, 4000: .12 / dark}[lo]
        out += nz * (np.exp(-6.9 * t / r) * (1 - np.exp(-t / .012)))[:, None] * g
    p = int(predelay * SR)
    out = np.concatenate([np.zeros((p, 2)), out])[:n]
    f = int(.2 * SR)
    out[-f:] *= np.linspace(1, 0, f)[:, None]
    return out / np.sqrt((out ** 2).sum(0).mean())


def soften(y, crest=7.):
    """Rounds the tip of a pluck to about `crest` dB over its body; returns it with its attack position."""
    e = uniform_filter1d(np.abs(y).max(1), 88)
    head = e[:int(.35 * SR)]
    if not len(head) or head.max() <= 0:
        return y, 0
    on = int(np.argmax(head > head.max() * .4))
    cut = max(0, on - int(.03 * SR))
    y, e = y[cut:].copy(), e[cut:]
    f = min(len(y), int(.012 * SR)) if cut else 0
    if f:
        y[:f] *= np.linspace(0, 1, f)[:, None]
    body = np.sqrt(np.mean(y[:int(.35 * SR)] ** 2) * 2)
    g = np.minimum(1, body * db(crest - 3) / np.maximum(e, 1e-9)) ** .75
    y *= uniform_filter1d(minimum_filter1d(g, 265), 177)[:, None]
    return y, on - cut


def true_peak(x):
    return 20 * np.log10(np.abs(signal.resample_poly(x, 4, 1, axis=0)).max() + 1e-12)


def limit(x, ceiling_db):
    """Look-ahead limiter: 8 ms ahead, slow recovery. Meant to touch only the odd peak."""
    pk = np.abs(x).max(1)
    g = np.minimum(1, db(ceiling_db) / np.maximum(pk, 1e-9))
    w = int(.016 * SR) | 1
    return x * uniform_filter1d(minimum_filter1d(g, 3 * w), w)[:, None]


def level_ride(x, target=-24., amount=.45, win=6.):
    """A slow hand on the fader: pulls passages part of the way to the target, over seconds."""
    k = signal.sosfilt(signal.butter(2, 90, "hp", fs=SR, output="sos"), x, axis=0)
    hop = SR // 10
    n = len(x) // hop
    e = (k[:n * hop] ** 2).sum(1).reshape(n, hop).mean(1)
    e = uniform_filter1d(e, int(win * 10), mode="nearest")
    lv = 10 * np.log10(e + 1e-9)
    ref = np.median(lv[lv > lv.max() - 25])
    g = np.clip((ref - lv) * amount, -6, 3.5)
    g = uniform_filter1d(g, int(win * 10), mode="nearest")
    return x * db(np.interp(np.arange(len(x)), np.arange(n) * hop + hop / 2, g))[:, None]


# ------------------------------------------------------------------ score

class Score:
    def __init__(self, clock, seed=1, timing=.010, velocity=.06, room_rt=2.4, dark=1.0, wet=1.0, levels=None, room_lu=None,
                 soft=False):
        # soft: plucks land on their beat (the finger noise before them does not count) and lose their sharp tip
        # room_lu: sets the reverb this many LU against the dry sum (-8 = under it) instead of the fixed `wet`
        self.clk, self.rng = clock, np.random.default_rng(seed)
        self.timing, self.velocity = timing, velocity
        self.rt, self.dark, self.wet, self.room_lu, self.soft = room_rt, dark, wet, room_lu, soft
        self.levels = levels or {}         # extra dB per instrument for this piece
        self.ev = []                       # (inst, sec, dur, key, vel, options)

    def _human(self, vel):
        return float(np.clip(vel * (1 + self.rng.normal(0, self.velocity)), .02, 1))

    def note(self, inst, beat, key, beats, vel=.5, **opt):
        t0, t1 = self.clk.sec(beat), self.clk.sec(beat + beats)
        j = float(np.clip(self.rng.normal(0, self.timing), -2.5 * self.timing, 2.5 * self.timing))
        t = max(0, t0 + j + opt.pop("late", 0))
        self.ev.append((inst, t, max(.05, t1 - t0), midi(key), self._human(vel), opt))
        return beat + beats

    def play(self, inst, beat, line, vel=.5, dyn=None, transpose=0, **opt):
        """A melody. Tokens "note:beats" with marks after the beats:
        ~ slur into the next note, ! accent, . short, ' a grace note from the scale step given as "x/": "Bb4/A4:2".
        r:beats rests. dyn = [(0, .8), (.6, 1.1), (1, .7)] shapes the phrase. Returns the end beat."""
        toks = line.split()
        parsed = []
        for k in toks:
            if k == "|":
                continue
            m = re.match(r"^(?:([^/:]+)/)?([^/:]+):([\d.]+?)([~!,]*)$", k)
            if not m:
                raise ValueError("token? " + k)
            parsed.append((m[1], m[2], float(m[3]), m[4]))
        total = sum(p[2] for p in parsed)
        b, slur, prev = 0., False, None
        for grace, name, d, marks in parsed:
            if name == "r":
                b, slur, prev = b + d, False, None
                continue
            key = midi(name) + transpose
            g = np.interp(b / total, [p[0] for p in dyn], [p[1] for p in dyn]) if dyn else 1.
            v = vel * g * (1.18 if "!" in marks else 1.)
            o = {"layer": vel, **opt}          # one velocity layer a phrase: no jump in tone inside it
            if slur:
                o["legato_from"] = prev
            at, length = beat + b, d * (.55 if "," in marks else 1.)
            if grace:
                gk, gd = midi(grace) + transpose, min(.22, d * .3)
                self.note(inst, at, gk, gd, v * .7, **o)
                at, length = at + gd, length - gd
                o["legato_from"] = gk
            self.note(inst, at, key, length, v, **o)
            slur, prev = "~" in marks, key
            b += d
        return beat + total

    def chord(self, inst, beat, names, beats, vel=.45, roll=0., down=False, **opt):
        """Notes together, or rolled by `roll` seconds a string with small irregularities."""
        ks = names.split() if isinstance(names, str) else list(names)
        ks = ks[::-1] if down else ks
        late = 0.
        for i, k in enumerate(ks):
            self.note(inst, beat, k, beats, layer=opt.get("layer", vel), vel=vel * (1 - .04 * (len(ks) - 1 - i)), late=late,
                      **{q: w for q, w in opt.items() if q != "layer"})
            late += roll * self.rng.uniform(.7, 1.35)
        return beat + beats

    def hit(self, inst, beat, vel=.5, tune=0., **opt):
        self.note(inst, beat, 60, .5, vel, tune=tune + self.rng.normal(0, .12), **opt)

    def render(self, tail=4.5, stems=False):
        end = max(t + d for _, t, d, _, _, _ in self.ev)
        n = int((end + tail + 6) * SR)
        dry, wet, st = np.zeros((n, 2)), np.zeros((n, 2)), {}
        for name in sorted(set(e[0] for e in self.ev)):
            ins = Instrument(name)
            mine = sorted((e for e in self.ev if e[0] == name), key=lambda e: e[1])
            ins.need([e[3] for e in mine])
            buf = np.zeros((n, 2), np.float32)
            for _, t, d, k, v, o in mine:
                vv = [(k, v, 0.)]
                if "course" in ins.d:                 # doubled strings, a hair apart in tune and time
                    c = ins.d["course"]
                    vv = [(k - c[0] / 200, v * .8, 0.), (k + c[0] / 200, v * .62, c[1] * self.rng.uniform(.6, 1.4))]
                for kk, v2, dt in vv:
                    y = ins.note(kk, d, v2, self.rng, **o)
                    a = int((t + dt) * SR)
                    if self.soft and ins.kind != "sus":
                        y, lead = soften(y, 7. if ins.kind == "ring" else 11.)
                        a = max(0, a - lead)
                    y = y[:n - a]
                    buf[a:a + len(y)] += y
            y, s = ins.channel(buf)
            g = db(self.levels.get(name, 0))
            dry += y * g
            wet += s * g
            if stems:
                st[name] = y * g
        ir = room(self.rt, dark=self.dark)
        rev = np.stack([signal.oaconvolve(wet[:, c], ir[:, c])[:n] for c in (0, 1)], 1)
        gain = self.wet * 1.6
        meter = pyloudnorm.Meter(SR)
        if self.room_lu is not None:
            gain = db(meter.integrated_loudness(dry) + self.room_lu - meter.integrated_loudness(rev))
        self.room_measured = meter.integrated_loudness(rev * gain) - meter.integrated_loudness(dry)
        out = dry + rev * gain
        # cut once the room has died away
        e = uniform_filter1d(np.abs(out).max(1), SR // 5)
        last = int(np.nonzero(e > e.max() * db(-52))[0][-1])
        last = min(n, max(last, int(end * SR)) + SR // 2)
        out = out[:last]
        f = min(last, int(2.5 * SR))
        out[-f:] *= (np.cos(np.linspace(0, np.pi / 2, f)) ** 1.5)[:, None]
        out[:200] *= np.linspace(0, 1, 200)[:, None]
        return (out, st) if stems else out

    def master(self, path, lufs=-24., peak=-6., ride=.45, kbps=112, narrow=False, **kw):
        x = master_bus(self.render(**kw), lufs, peak, ride, narrow)
        save(path, x, kbps)
        return x


def master_bus(x, lufs=-24., peak=-6., ride=.45, narrow=False):
    x = signal.sosfilt(signal.butter(2, 30, "hp", fs=SR, output="sos"), x, axis=0)
    if narrow:                                   # the lows in the middle, the rest not too wide
        mid, side = x.mean(1), (x[:, 0] - x[:, 1]) / 2
        side = signal.sosfilt(signal.butter(2, 170, "hp", fs=SR, output="sos"), side) * .75
        x = np.stack([mid + side, mid - side], 1)
    if ride:
        x = level_ride(x, amount=ride)
    meter = pyloudnorm.Meter(SR)
    for _ in range(3):
        x = x * db(lufs - meter.integrated_loudness(x))
        x = limit(x, peak)
    return x


def save(path, x, kbps=112):
    """.ogg through ffmpeg (libvorbis), or .wav 16-bit; a mono array gives a mono file."""
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    if path.endswith(".wav"):
        nz = np.random.default_rng(0)
        sf.write(path, x + (nz.random(x.shape) - nz.random(x.shape)) / 65536, SR, subtype="PCM_16")
        return
    with tempfile.NamedTemporaryFile(suffix=".wav") as f:
        sf.write(f.name, x, SR, subtype="FLOAT")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", f.name, "-c:a", "libvorbis", "-b:a", "%dk" % kbps,
                        "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", path], check=True)


if __name__ == "__main__":
    # a check of every instrument: detected roots against the names, and levels
    import sys
    for nm in sys.argv[1:] or INSTR:
        try:
            i = Instrument(nm)
        except FileNotFoundError as e:
            print("MISSING", e)
            continue
        if i.kind != "perc":
            i.need(range(48, 80, 4))
        print(nm, i.layers, [(os.path.basename(z["file"])[-22:], round(z["root"], 2)) for z in i.zones][:60])
