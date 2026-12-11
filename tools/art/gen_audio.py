"""Generates every sound effect and the music loop for Bronze Dawn.

All sounds are synthesized from scratch (no samples), so they are free to use and mod.
Run:  python3 tools/art/gen_audio.py      -> writes sounds/*.wav
"""
import os
import wave
import numpy as np

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "sounds")
rng = np.random.default_rng(7)


def t(sec):
    return np.arange(int(SR * sec)) / SR


def env(n, a=0.005, d=0.2, curve=4.0):
    """Fast attack, exponential decay envelope of n samples."""
    x = np.arange(n) / SR
    att = np.clip(x / max(a, 1e-4), 0, 1)
    dec = np.exp(-np.maximum(x - a, 0) / max(d, 1e-4) * curve / 4.0)
    return att * dec


def noise(sec):
    return rng.uniform(-1, 1, int(SR * sec))


def lowpass(x, cutoff):
    a = np.exp(-2 * np.pi * cutoff / SR)
    y = np.zeros_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc = (1 - a) * v + a * acc
        y[i] = acc
    return y


def highpass(x, cutoff):
    return x - lowpass(x, cutoff)


def tone(freq, sec, kind="sine"):
    ph = 2 * np.pi * np.cumsum(np.full(int(SR * sec), freq) if np.isscalar(freq) else freq) / SR
    if kind == "sine":
        return np.sin(ph)
    if kind == "tri":
        return 2 / np.pi * np.arcsin(np.sin(ph))
    if kind == "saw":
        return 2 * ((ph / (2 * np.pi)) % 1.0) - 1
    if kind == "square":
        return np.sign(np.sin(ph))


def pluck(freq, sec, bright=0.5, decay=0.996):
    """Karplus-Strong plucked string - sounds like a lyre."""
    n = int(SR * sec)
    p = max(2, int(SR / freq))
    buf = rng.uniform(-1, 1, p)
    buf = lowpass(buf, 1500 + bright * 6000)
    out = np.zeros(n)
    for i in range(n):
        out[i] = buf[i % p]
        j = (i + 1) % p
        buf[i % p] = decay * 0.5 * (buf[i % p] + buf[j])
    return out


def mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[: len(p)] += p
    return out


def at(x, offset_sec, total=None):
    pad = np.zeros(int(SR * offset_sec))
    y = np.concatenate([pad, x])
    if total:
        y = np.pad(y, (0, max(0, int(SR * total) - len(y))))[: int(SR * total)]
    return y


def save(name, x, peak=0.85):
    x = np.asarray(x, dtype=np.float64)
    m = np.max(np.abs(x)) or 1.0
    x = x / m * peak
    # tiny fade-out so nothing clicks
    f = min(len(x), 200)
    x[-f:] *= np.linspace(1, 0, f)
    data = (x * 32767).astype(np.int16)
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    print("wrote", name, "%.2fs" % (len(x) / SR))


# ------------------------------------------------------------------ UI
# Soft, short, woody: these play on every click, so they must never be harsh (no noise bursts,
# no square waves, nothing above ~2 kHz to speak of).
def soft_tap(f0, f1, sec, decay, partials=((1, 1.0), (2.0, 0.18), (3.9, 0.05))):
    n = int(SR * sec)
    f = np.linspace(f0, f1, n)
    x = sum(tone(f * m, sec) * a * env(n, 0.002, decay / m) for m, a in partials)
    return lowpass(x, 2500)


def ui_click():
    # a little wooden "tok"
    return soft_tap(560, 470, 0.07, 0.025)


def ui_select():
    # one soft marimba note
    return soft_tap(660, 660, 0.22, 0.09, ((1, 1.0), (4.0, 0.12)))


def ui_command():
    # a low, muted knock: "go"
    return soft_tap(250, 205, 0.12, 0.05)


def ui_error():
    # two low, muted notes going down (not a buzzer)
    a = soft_tap(220, 220, 0.16, 0.06)
    b = soft_tap(175, 175, 0.22, 0.08)
    return mix(a, at(b, 0.1))


def ui_place():
    # setting something down on earth: a soft thud
    n = int(SR * 0.2)
    th = tone(np.linspace(130, 70, n), 0.2) * env(n, 0.002, 0.08)
    dust = lowpass(lowpass(noise(0.2), 500), 500) * env(n, 0.004, 0.04)
    return th + dust * 0.5


# ------------------------------------------------------------------ events
def chime(notes, gap=0.09, length=0.9, bright=0.8):
    parts = [at(pluck(f, length, bright, 0.997) * env(int(SR * length), 0.001, length * 0.45), i * gap)
             for i, f in enumerate(notes)]
    return mix(*parts)


def build_done():
    hammer = mix(*[at(lowpass(noise(0.06), 3000) * env(int(SR * 0.06), 0.001, 0.015), i * 0.13) for i in range(3)])
    return mix(hammer * 0.8, at(chime([294, 370, 440, 587], 0.08, 0.9), 0.38))


def research_done():
    bell = mix(*[at(tone(f, 1.4) * env(int(SR * 1.4), 0.002, 0.5) * 0.4
                    + tone(f * 2.76, 1.4) * env(int(SR * 1.4), 0.002, 0.25) * 0.15, i * 0.1)
                 for i, f in enumerate([587, 740, 880, 1175])])
    return bell


def trained():
    # short horn call
    n = int(SR * 0.45)
    f = 220 * (1 + 0.004 * np.sin(2 * np.pi * 5 * t(0.45)))
    x = lowpass(tone(f, 0.45, "saw"), 1400)
    e = np.minimum(np.arange(n) / (SR * 0.04), 1) * np.exp(-np.arange(n) / (SR * 0.3))
    return x * e


def horn(notes, dur):
    parts = []
    off = 0.0
    for f, d in zip(notes, dur):
        n = int(SR * d)
        vib = f * (1 + 0.006 * np.sin(2 * np.pi * 5.5 * t(d)))
        x = lowpass(tone(vib, d, "saw") * 0.6 + tone(vib * 0.5, d, "saw") * 0.4, 900)
        e = np.minimum(np.arange(n) / (SR * 0.06), 1) * np.minimum((n - np.arange(n)) / (SR * 0.12), 1)
        parts.append(at(x * e, off))
        off += d * 0.92
    return mix(*parts)


def alert():
    return horn([147, 147, 196], [0.35, 0.25, 0.8])


def victory():
    drums = mix(*[at(tone(np.linspace(90, 50, 5000), 5000 / SR) * env(5000, 0.001, 0.12), i * 0.25) for i in range(4)])
    return mix(horn([220, 277, 330, 440], [0.3, 0.3, 0.3, 1.3]) * 0.8, drums * 0.6,
               at(chime([440, 554, 659, 880], 0.07, 1.6), 1.0) * 0.6)


def defeat():
    return mix(horn([220, 208, 175, 147], [0.5, 0.5, 0.5, 1.6]) * 0.9,
               at(tone(np.linspace(80, 40, int(SR * 1.5)), 1.5) * env(int(SR * 1.5), 0.002, 0.6), 1.5) * 0.5)


# ------------------------------------------------------------------ world
def melee():
    n = int(SR * 0.3)
    parts = [tone(f, 0.3) * env(n, 0.0005, d) for f, d in [(1230, 0.12), (1874, 0.08), (2711, 0.05), (3460, 0.04)]]
    clank = sum(parts) * 0.3
    hit = highpass(noise(0.3), 2000) * env(n, 0.0005, 0.02)
    return clank + hit * 0.8


def melee2():
    n = int(SR * 0.25)
    thud = tone(np.linspace(160, 80, n), 0.25) * env(n, 0.0005, 0.05)
    hit = lowpass(noise(0.25), 2500) * env(n, 0.0005, 0.03)
    return thud + hit


def arrow():
    n = int(SR * 0.28)
    x = noise(0.28)
    sweep = np.linspace(3000, 900, n)
    y = np.zeros(n)
    acc = 0.0
    for i in range(n):
        a = np.exp(-2 * np.pi * sweep[i] / SR)
        acc = (1 - a) * x[i] + a * acc
        y[i] = acc
    e = np.sin(np.linspace(0, np.pi, n)) ** 2
    return highpass(y, 400) * e


def chop():
    n = int(SR * 0.14)
    k = tone(np.linspace(420, 260, n), 0.14, "tri") * env(n, 0.0005, 0.03)
    w = lowpass(noise(0.14), 1800) * env(n, 0.0005, 0.02)
    return k * 0.7 + w


def mine():
    n = int(SR * 0.2)
    ring = (tone(2300, 0.2) + tone(3170, 0.2) * 0.6) * env(n, 0.0005, 0.05)
    tick = highpass(noise(0.2), 3000) * env(n, 0.0005, 0.01)
    return ring * 0.4 + tick


def hammer():
    n = int(SR * 0.12)
    k = tone(np.linspace(700, 500, n), 0.12, "tri") * env(n, 0.0005, 0.025)
    w = lowpass(noise(0.12), 2500) * env(n, 0.0005, 0.015)
    return k * 0.6 + w


def farm():
    n = int(SR * 0.2)
    return lowpass(noise(0.2), 900) * env(n, 0.01, 0.06)


def death():
    n = int(SR * 0.4)
    thud = tone(np.linspace(110, 45, n), 0.4) * env(n, 0.001, 0.15)
    dust = lowpass(noise(0.4), 700) * env(n, 0.01, 0.12)
    return thud + dust * 0.6


def destroyed():
    n = int(SR * 1.3)
    rumble = lowpass(noise(1.3), 400) * env(n, 0.01, 0.6)
    cracks = mix(*[at(highpass(noise(0.05), 1500) * env(int(SR * 0.05), 0.0005, 0.01) * rng.uniform(0.4, 1), rng.uniform(0, 0.8))
                   for _ in range(9)])
    return mix(rumble, cracks[:n] * 0.5)


# ------------------------------------------------------------------ music
# Three calm tracks (about 2.5 minutes each) that the game plays in turn, with quiet gaps between them.
# Stereo, 44.1 kHz, written as Ogg Vorbis (small files). Instruments, all synthesized:
#   pad   - soft held chords (detuned sine voices), slow swells
#   harp  - lyre/harp: decaying harmonics, brighter ones fade first
#   ney   - breathy reed flute with gentle vibrato
#   drum  - a soft frame drum, only in some sections
# with a hall reverb over everything.
from scipy.signal import fftconvolve, butter, sosfilt

MSR = 44100


def mt(sec):
    return np.arange(int(MSR * sec)) / MSR


def m_env(n, a, r):
    x = np.ones(n)
    na = max(1, int(MSR * a))
    nr = max(1, int(MSR * r))
    x[:na] = np.linspace(0, 1, min(na, n))[:n] if na <= n else np.linspace(0, 1, n)
    if nr < n:
        x[-nr:] *= np.linspace(1, 0, nr)
    return x


def m_harp(f, dur, mrng, bright=1.0):
    t_ = mt(dur)
    x = np.zeros_like(t_)
    for k in range(1, 9):
        if f * k > 7000:
            break
        amp = (1.0 / k ** 1.4) * (bright if k > 2 else 1.0)
        x += amp * np.sin(2 * np.pi * f * k * t_ * (1 + 0.0007 * k) + mrng.uniform(0, 6.28)) * np.exp(-t_ * (0.9 + 0.8 * k))
    x *= np.minimum(t_ / 0.004, 1)
    return x


def m_pad(freqs, dur):
    t_ = mt(dur)
    x = np.zeros_like(t_)
    for f in freqs:
        for d in (-0.0018, 0.0, 0.0021):
            x += np.sin(2 * np.pi * f * (1 + d) * t_) * 0.33
        x += np.sin(2 * np.pi * f * 2 * t_) * 0.06
    return x / max(1, len(freqs)) * m_env(len(t_), min(1.8, dur / 3), min(1.8, dur / 3))


def m_ney(f, dur, mrng):
    t_ = mt(dur)
    vib = 1 + 0.004 * np.sin(2 * np.pi * 5.0 * t_) * np.clip((t_ - 0.25) / 0.4, 0, 1)
    ph = 2 * np.pi * np.cumsum(f * vib) / MSR
    x = np.sin(ph) + 0.22 * np.sin(2 * ph) + 0.06 * np.sin(3 * ph)
    sos = butter(2, [f * 0.8, f * 3.0], btype="band", fs=MSR, output="sos")
    breath = sosfilt(sos, mrng.uniform(-1, 1, len(t_))) * 0.5
    return (x + breath) * m_env(len(t_), 0.14, min(0.35, dur / 2))


def m_drum(kind, mrng):
    if kind == "dum":
        t_ = mt(0.5)
        f = 105 * np.exp(-t_ * 6) + 62
        x = np.sin(2 * np.pi * np.cumsum(f) / MSR) * np.exp(-t_ * 7)
        sos = butter(2, 600, fs=MSR, output="sos")
        return x + sosfilt(sos, mrng.uniform(-1, 1, len(t_))) * np.exp(-t_ * 30) * 0.3
    t_ = mt(0.15)
    sos = butter(2, [900, 2600], btype="band", fs=MSR, output="sos")
    return sosfilt(sos, mrng.uniform(-1, 1, len(t_))) * np.exp(-t_ * 40) * 0.9


def m_reverb(stereo, mrng, secs=3.2, wet=0.32):
    n = int(MSR * secs)
    t_ = np.arange(n) / MSR
    sos = butter(1, 3500, fs=MSR, output="sos")
    out = np.zeros_like(stereo)
    for ch in range(2):
        ir = sosfilt(sos, mrng.uniform(-1, 1, n)) * np.exp(-t_ / (secs / 5.5))
        ir[: int(MSR * 0.012)] = 0          # a little gap before the reflections
        ir /= np.sqrt(np.sum(ir ** 2))
        out[:, ch] = fftconvolve(stereo[:, ch], ir)[: len(stereo)]
    return stereo * (1 - wet) + out * wet * 1.6


NOTE = {n: i for i, n in enumerate(["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"])}
NOTE.update({"G#": 8, "D#": 3, "A#": 10, "Db": 1, "Gb": 6})


def hz(name, octave):
    return 440.0 * 2 ** ((NOTE[name] + 12 * (octave + 1) - 69) / 12)


def make_track(seed, bpm, scale, chords, sections, drum_in, ney_in, tonic_oct=3):
    """chords: list of chord-note-name lists (one per 2 bars); sections: per chord, a set of parts."""
    mrng = np.random.default_rng(seed)
    beat = 60.0 / bpm
    seg = 8 * beat
    total = seg * len(chords) + 6.0
    N = int(MSR * total)
    L = np.zeros(N)
    R = np.zeros(N)

    def put(x, t0, gain, pan):
        s0 = int(MSR * t0)
        e = min(N, s0 + len(x))
        if e <= s0:
            return
        L[s0:e] += x[: e - s0] * gain * np.sqrt(1 - pan)
        R[s0:e] += x[: e - s0] * gain * np.sqrt(pan)

    scale_hz = [hz(n, o) for o in (4, 5) for n in scale]
    last = 2
    for ci, chord in enumerate(chords):
        t0 = ci * seg
        parts = sections[ci]
        root = hz(chord[0], 2)
        # pad: the chord, held for the whole segment (slightly overlapping the next)
        if "pad" in parts:
            put(m_pad([hz(c, 3) for c in chord] + [root], seg + 1.2), t0, 0.12, 0.5)
        # harp: a slow broken chord, notes ringing into each other
        if "harp" in parts:
            tones = [hz(c, 4) for c in chord] + [hz(chord[0], 5), hz(chord[1], 5)]
            patt = [0, 2, 1, 3, 2, 4, 3, 1] if ci % 2 == 0 else [0, 1, 2, 4, 3, 2, 1, 2]
            for k, idx in enumerate(patt):
                if mrng.random() < 0.15 and k > 0:
                    continue
                put(m_harp(tones[idx % len(tones)], 3.0, mrng, 0.8), t0 + k * beat + mrng.uniform(0, 0.02), 0.17, 0.3 + 0.4 * (k % 2))
        if "bass" in parts:
            put(m_harp(root, 4.0, mrng, 0.5), t0, 0.2, 0.5)
            put(m_harp(root, 4.0, mrng, 0.5), t0 + 4 * beat, 0.14, 0.5)
        # ney: a phrase that starts on a chord note and wanders a step or two at a time
        if "ney" in parts:
            chord_idx = [i for i, f in enumerate(scale_hz) if any(abs(np.log2(f / hz(c, 4)) % 1) < 0.01 or abs(np.log2(f / hz(c, 4)) % 1) > 0.99 for c in chord)]
            rhythms = [[(0, 3), (3, 1), (4, 4)], [(0, 2), (2, 2), (4, 3)], [(1, 3), (4, 1.5), (5.5, 2.5)], [(0, 6)]]
            rh = rhythms[mrng.integers(len(rhythms))]
            for j, (st, ln) in enumerate(rh):
                if j == 0:
                    last = min(chord_idx, key=lambda i: abs(i - last)) if chord_idx else last
                else:
                    last = int(np.clip(last + mrng.choice([-2, -1, -1, 1, 1, 2]), 0, len(scale_hz) - 1))
                if j == len(rh) - 1 and chord_idx:
                    last = min(chord_idx, key=lambda i: abs(i - last))
                put(m_ney(scale_hz[last], ln * beat * 0.95, mrng), t0 + st * beat, 0.15, 0.55)
        if "drum" in parts:
            for bar in range(2):
                for off, kind, g in [(0, "dum", 0.42), (1.5, "tek", 0.12), (2, "tek", 0.1), (2.5, "dum", 0.3), (3, "tek", 0.12)]:
                    put(m_drum(kind, mrng), t0 + (bar * 4 + off) * beat, g, 0.45)
    st = np.stack([L, R], axis=1)
    st = m_reverb(st, mrng)
    # fade in and out: each track stands alone (the game leaves a quiet gap between them)
    fi = int(MSR * 3.0)
    fo = int(MSR * 6.0)
    st[:fi] *= np.linspace(0, 1, fi)[:, None]
    st[-fo:] *= np.linspace(1, 0, fo)[:, None]
    return st


def track_river():
    # D dorian, unhurried: dawn over the river
    ch = [["D", "F", "A"], ["C", "E", "G"], ["Bb", "D", "F"], ["C", "E", "G"],
          ["D", "F", "A"], ["F", "A", "C"], ["G", "Bb", "D"], ["A", "C", "E"]] * 3
    sec = []
    for i in range(len(ch)):
        if i < 2:
            sec.append({"pad", "harp"} if i else {"pad"})
        elif i < 8:
            sec.append({"pad", "harp", "bass"})
        elif i < 16:
            sec.append({"pad", "harp", "bass", "ney", "drum"} if i % 4 else {"pad", "harp", "bass", "ney"})
        elif i < 20:
            sec.append({"pad", "harp"})
        else:
            sec.append({"pad", "harp", "ney"} if i < 23 else {"pad"})
    return make_track(11, 66, ["D", "E", "F", "G", "A", "B", "C"], ch, sec, True, True)


def track_fields():
    # A minor, slow and open: fields at harvest (flute and harp, no drums)
    ch = [["A", "C", "E"], ["F", "A", "C"], ["G", "B", "D"], ["E", "G", "B"],
          ["A", "C", "E"], ["D", "F", "A"], ["F", "A", "C"], ["E", "G#", "B"]] * 3
    sec = []
    for i in range(len(ch)):
        if i < 2:
            sec.append({"pad"})
        elif i < 6:
            sec.append({"pad", "harp"})
        elif i < 18:
            sec.append({"pad", "harp", "ney", "bass"} if i % 3 else {"pad", "harp", "bass"})
        else:
            sec.append({"pad", "harp"} if i < 22 else {"pad"})
    return make_track(23, 58, ["A", "B", "C", "D", "E", "F", "G"], ch, sec, False, True)


def track_city():
    # G mixolydian, a little livelier: a city at work
    ch = [["G", "B", "D"], ["F", "A", "C"], ["C", "E", "G"], ["G", "B", "D"],
          ["E", "G", "B"], ["C", "E", "G"], ["D", "F#", "A"], ["G", "B", "D"]] * 3
    sec = []
    for i in range(len(ch)):
        if i < 2:
            sec.append({"pad", "harp"})
        elif i < 10:
            sec.append({"pad", "harp", "bass", "drum"})
        elif i < 18:
            sec.append({"pad", "harp", "bass", "drum", "ney"})
        elif i < 22:
            sec.append({"pad", "harp", "bass"})
        else:
            sec.append({"pad", "harp"} if i < 23 else {"pad"})
    return make_track(37, 76, ["G", "A", "B", "C", "D", "E", "F"], ch, sec, True, True)


def save_ogg(name, st, peak=0.6):
    import subprocess, tempfile
    st = st / (np.max(np.abs(st)) or 1.0) * peak
    data = (st * 32767).astype(np.int16)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        tmp = f.name
    with wave.open(tmp, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(MSR)
        w.writeframes(data.tobytes())
    out = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis", "-q:a", "4", out], check=True)
    os.remove(tmp)
    print("wrote", name, "%.0fs" % (len(st) / MSR))


if __name__ == "__main__":
    save("ui_click", ui_click(), 0.28)
    save("ui_select", ui_select(), 0.3)
    save("ui_command", ui_command(), 0.34)
    save("ui_error", ui_error(), 0.36)
    save("ui_place", ui_place(), 0.45)
    save("build_done", build_done())
    save("research_done", research_done())
    save("trained", trained(), 0.6)
    save("alert", alert(), 0.8)
    save("victory", victory())
    save("defeat", defeat())
    save("melee", melee(), 0.6)
    save("melee2", melee2(), 0.6)
    save("arrow", arrow(), 0.5)
    save("chop", chop(), 0.5)
    save("mine", mine(), 0.45)
    save("hammer", hammer(), 0.5)
    save("farm", farm(), 0.4)
    save("death", death(), 0.6)
    save("destroyed", destroyed(), 0.7)
    save_ogg("music_1", track_river())
    save_ogg("music_2", track_fields())
    save_ogg("music_3", track_city())
