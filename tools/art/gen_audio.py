"""Generates sound effects for Bronze Dawn (the music comes from tools/audio/calm.py).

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
