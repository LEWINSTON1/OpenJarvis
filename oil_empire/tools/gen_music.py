#!/usr/bin/env python3
"""Original music, ambience and the sound effects of 1.3 (pure synthesis, needs numpy).

    python3 tools/gen_music.py assets/audio

Everything is written so that a phone speaker can play it: little below
200 Hz carries a tune on its own. Deterministic.
"""
import sys, wave
import numpy as np

SR = 32000
rng = np.random.default_rng(7)


def hz(n): return 440.0 * 2 ** ((n - 69) / 12)
def tt(d): return np.arange(int(SR * d)) / SR


def fft_filter(x, lo=0.0, hi=1e9):
    f = np.fft.rfftfreq(len(x), 1 / SR)
    g = 1 / (1 + (np.maximum(f, 1e-6) / hi) ** 6)
    if lo > 0: g = g / (1 + (lo / np.maximum(f, 1e-6)) ** 6)
    return np.fft.irfft(np.fft.rfft(x) * g, len(x))


def save(path, x, peak=0.9):
    x = np.atleast_2d(x)
    x = x * (peak / max(1e-9, np.abs(x).max()))
    with wave.open(path, "wb") as w:
        w.setnchannels(x.shape[0]); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((np.clip(x.T, -1, 1) * 32767).astype("<i2").tobytes())


# --- Instruments ----------------------------------------------------------

def keys(n, d, a=0.2):
    """Electric piano: a round tone with a bell that fades first."""
    t = tt(d + 0.5); f = hz(n)
    mod = np.sin(2 * np.pi * f * 2 * t) * np.exp(-t * 5) * 0.9
    v = np.sin(2 * np.pi * f * t + mod) + 0.25 * np.sin(2 * np.pi * f * 4 * t) * np.exp(-t * 9)
    rel = np.clip((d + 0.5 - t) / 0.5, 0, 1)
    return a * v * np.exp(-t * 1.1) * np.minimum(1, t / 0.006) * rel


def pluck(n, d=0.5, a=0.2):
    t = tt(d); f = hz(n)
    v = sum(np.sin(2 * np.pi * f * k * t) * np.exp(-t * (5 + 4 * k)) / k for k in (1, 2, 3, 4, 5))
    return a * v * np.minimum(1, t / 0.002)


def bass(n, d, a=0.3):
    t = tt(d); f = hz(n)
    v = np.tanh(1.8 * (np.sin(2 * np.pi * f * t) + 0.55 * np.sin(4 * np.pi * f * t) + 0.35 * np.sin(6 * np.pi * f * t)))
    return a * v * np.minimum(1, t / 0.005) * np.exp(-t * 1.5) * np.clip((d - t) / 0.03, 0, 1)


def pad(ns, d, a=0.05):
    t = tt(d); v = np.zeros(len(t))
    for n in ns:
        for det in (-0.06, 0.05):
            f = hz(n + det)
            v += np.sin(2 * np.pi * f * t + rng.uniform(0, 6)) + 0.4 * np.sin(4 * np.pi * f * t) + 0.2 * np.sin(6 * np.pi * f * t)
    return a * v * np.sin(np.pi * np.clip(t / d, 0, 1)) ** 0.5


def kick(a=0.5):
    t = tt(0.25)
    return a * (np.sin(2 * np.pi * np.cumsum(48 + 150 * np.exp(-t * 28)) / SR) * np.exp(-t * 13) + 0.2 * rng.normal(size=len(t)) * np.exp(-t * 250))


def noise_hit(d, dec, lo, hi, a):
    t = tt(d)
    return a * fft_filter(rng.normal(size=len(t)), lo, hi) * np.exp(-t * dec) * np.minimum(1, t / 0.002)


class Song:
    def __init__(self, bpm, bars):
        self.beat = 60 / bpm; self.n = int(SR * self.beat * 4 * bars); self.bars = bars
        self.x = np.zeros((2, self.n))
    def put(self, s, bar, beat, pan=0.0, gain=1.0):
        # Tails wrap into the start: the loop has no seam.
        i = (int((bar * 4 + beat) * self.beat * SR) + np.arange(len(s))) % self.n
        np.add.at(self.x[0], i, s * gain * np.sqrt((1 - pan) / 2) * 1.4)
        np.add.at(self.x[1], i, s * gain * np.sqrt((1 + pan) / 2) * 1.4)
    def finish(self):
        # A gentle glue: soft saturation keeps the level even.
        x = self.x / np.sqrt((self.x ** 2).mean()) * 0.2
        return np.tanh(1.25 * x)


def main_theme():
    """'Open for business': 104 BPM, warm keys, a walking tune, light groove."""
    s = Song(104, 32); b = s.beat
    prog = [(41, (57, 60, 64, 67)), (43, (59, 62, 65, 69)), (40, (55, 59, 62, 67)), (45, (55, 60, 64, 67)),
            (38, (57, 60, 65, 69)), (43, (59, 62, 65, 69)), (48, (55, 59, 64, 67)), (45, (55, 60, 64, 69))]
    tune_a = [(0, 76, 1), (1, 79, .5), (1.5, 81, 1), (3, 79, 1), (4, 74, 1.5), (6, 77, .5), (6.5, 76, 1.5),
              (8, 74, 1), (9, 76, .5), (9.5, 79, 1.5), (11.5, 71, .5), (12, 72, 2.5)]
    tune_b = [(0, 81, .5), (.5, 84, .5), (1, 81, 1), (2.5, 77, 1), (4, 79, .5), (4.5, 83, .5), (5, 79, 1), (6.5, 74, 1),
              (8, 76, 1), (9, 79, 1), (10, 83, 1.5), (12, 84, 1), (13, 81, 1), (14, 79, 1.5)]
    for bar in range(32):
        root, ch = prog[bar % 8]; part = bar // 8   # 0 calm, 1 groove, 2 tune up, 3 full
        s.put(pad([n + 12 for n in ch[:3]], 4 * b), bar, 0, 0, 0.7)
        for at, d in ((0, 1.4), (1.5, 1.0), (2.75, 1.0)):
            for j, n in enumerate(ch):
                s.put(keys(n, d * b, 0.13), bar, at + j * 0.012, -0.35 + 0.2 * j)
        for at, d, up in ((0, 1.2, 0), (1.5, .5, 0), (2.5, 1, 7), (3.5, .45, 12)):
            s.put(bass(root + up, d * b, 0.26), bar, at)
        if part:
            for at in (0, 2.5) if part == 1 else (0, 1.75, 2.5): s.put(kick(0.5), bar, at)
            for at in (1, 3): s.put(noise_hit(.18, 24, 900, 7000, .34), bar, at, .1)
        for k in range(8): s.put(noise_hit(.06, 70, 5000, 14000, .10 if k % 2 else .055), bar, k * .5 + (.04 if k % 2 else 0), .4)
        if part in (0, 2, 3):
            for k in range(8):
                s.put(pluck(ch[(0, 2, 1, 3, 2, 1, 3, 2)[k]] + 24, .4, .045), bar, k * .5 + .25, .55 if k % 2 else -.55)
    for start, tune, g in ((8, tune_a, 1), (12, tune_a, 1), (16, tune_b, .9), (20, tune_a, 1), (24, tune_b, 1), (28, tune_a, 1)):
        for at, n, d in tune: s.put(keys(n, d * b, .21) + 0, start, at, .12, g)
        if start >= 24:
            for at, n, d in tune: s.put(pluck(n + 12, .5, .06), start, at + .02, -.3)
    return s.finish()


def night_theme():
    """'Night shift': 80 BPM, slow and soft, for the evening and the night."""
    s = Song(80, 16); b = s.beat
    prog = [(38, (57, 60, 65, 69)), (43, (57, 59, 65, 69)), (48, (55, 59, 64, 67)), (45, (55, 60, 64, 71)),
            (41, (57, 60, 64, 67)), (40, (55, 59, 62, 66)), (45, (55, 60, 64, 67)), (43, (57, 60, 62, 65))]
    tune = [(0, 77, 2), (2.5, 76, .5), (3, 72, 1), (4, 74, 3), (8, 71, 1), (9, 74, 1), (10, 79, 1.5), (12, 76, 3),
            (16, 72, 1), (17, 76, 1), (18, 81, 1.5), (20, 78, 1), (21, 74, 2), (24, 72, 1.5), (26, 74, .5), (26.5, 76, 1.5), (28, 74, 3)]
    for bar in range(16):
        root, ch = prog[bar % 8]
        s.put(pad([n + 12 for n in ch], 4 * b, .06), bar, 0)
        for j, n in enumerate(ch): s.put(keys(n, 2.4 * b, .15), bar, j * .09, -.4 + .25 * j)
        for j, n in enumerate(ch[1:]): s.put(keys(n, 1.2 * b, .1), bar, 2.5 + j * .03, .3)
        s.put(bass(root, 1.9 * b, .22), bar, 0); s.put(bass(root + 7, .9 * b, .17), bar, 2.5)
        s.put(kick(.3), bar, 0); s.put(noise_hit(.2, 20, 900, 5000, .16), bar, 2, .15)
        for k in range(8): s.put(noise_hit(.05, 70, 5000, 13000, .04), bar, k * .5, .4)
        for k in (1, 4, 6): s.put(pluck(ch[k % 4] + 24, .7, .04), bar, k * .5, -.5 if k % 4 else .5)
    for start in (0, 8):
        for at, n, d in tune: s.put(keys(n + (12 if start and at >= 16 and n < 73 else 0), d * b, .19), start, at, .1)
    return s.finish()


def ambience():
    """A quiet street: soft air, cars far away, birds."""
    n = SR * 20; f = np.fft.rfftfreq(n, 1 / SR)
    # Built from a spectrum, so it repeats without a seam.
    def bed(c, w, a):
        sp = np.exp(-((np.log2(np.maximum(f, 1)) - np.log2(c)) / w) ** 2) * np.exp(1j * rng.uniform(0, 2 * np.pi, len(f)))
        v = np.fft.irfft(sp, n); return a * v / v.std()
    t = np.arange(n) / SR
    x = bed(420, .9, .05) * (.75 + .25 * np.cos(2 * np.pi * t / 20)) + bed(900, .7, .05) * np.maximum(0, np.sin(2 * np.pi * (t / 10 - .2))) ** 3
    for at in (1.2, 4.1, 5.0, 8.7, 12.3, 13.1, 16.8):
        base = rng.uniform(2400, 3900)
        for j in range(rng.integers(2, 5)):
            c = tt(rng.uniform(.06, .11)); fr = base * (1 + .3 * np.sin(np.pi * c / c[-1]))
            i0 = int((at + j * .13) * SR)
            x[i0:i0 + len(c)] += .13 * np.sin(2 * np.pi * np.cumsum(fr) / SR) * np.sin(np.pi * c / c[-1]) ** 2
    return x


# --- Effects --------------------------------------------------------------

def seq(items, d):
    out = np.zeros(int(SR * d))
    for at, s in items:
        i = int(at * SR); m = min(len(s), len(out) - i); out[i:i + m] += s[:m]
    return out


def bell(n, d, a=.3):
    t = tt(d); f = hz(n)
    return a * (np.sin(2 * np.pi * f * t) + .5 * np.sin(2 * np.pi * f * 2.76 * t) * np.exp(-t * 9) + .25 * np.sin(2 * np.pi * f * 5.4 * t) * np.exp(-t * 18)) * np.exp(-t * 4.5 / d * .9) * np.minimum(1, t / .002)


def sweep(f0, f1, d, a=.4):
    t = tt(d); f = f0 * (f1 / f0) ** (t / d)
    return a * np.sin(2 * np.pi * np.cumsum(f) / SR) * np.sin(np.pi * t / d) ** .7


def effects(out):
    knock = lambda f, a: a * (np.sin(2 * np.pi * f * tt(.09)) * np.exp(-tt(.09) * 45)) + noise_hit(.09, 60, 700, 6000, a * .8)
    # Money spent: a till drawer, then two low coins.
    save(f"{out}/sfx_spend.wav", seq([(0, noise_hit(.09, 45, 500, 5000, .5)), (.05, bell(79, .25, .25)), (.12, bell(74, .4, .3))], .55), .75)
    # Building: three hammer blows and a settling thud.
    save(f"{out}/sfx_build.wav", seq([(0, knock(620, .7)), (.16, knock(560, .7)), (.32, knock(680, .8)), (.5, knock(240, 1.1)), (.52, bell(76, .5, .18))], 1.05), .85)
    save(f"{out}/sfx_xp.wav", seq([(i * .045, bell(n, .3, .2)) for i, n in enumerate((84, 88, 91, 96, 100))], .55), .55)
    # A small fanfare for an achievement.
    fan = lambda n, d: .2 * sum(np.sin(2 * np.pi * hz(n) * k * tt(d)) / k for k in (1, 2, 3, 4, 5)) * np.minimum(1, tt(d) / .015) * np.clip((d - tt(d)) / (d * .5), 0, 1)
    save(f"{out}/sfx_achievement.wav", seq([(0, fan(67, .16)), (.14, fan(67, .12)), (.26, fan(72, .2)), (.44, fan(76, .9)), (.44, fan(79, .9)), (.44, fan(84, .9)), (.5, bell(96, .9, .16)), (.62, bell(100, .8, .12))], 1.45), .85)
    save(f"{out}/sfx_open.wav", seq([(0, sweep(380, 900, .13)), (.02, noise_hit(.12, 30, 1200, 7000, .15))], .16), .5)
    save(f"{out}/sfx_close.wav", seq([(0, sweep(820, 340, .12)), (0, noise_hit(.1, 35, 1000, 6000, .12))], .15), .45)
    save(f"{out}/sfx_notify.wav", seq([(0, bell(81, .3, .3)), (.11, bell(88, .45, .3))], .6), .6)
    save(f"{out}/sfx_select.wav", seq([(0, bell(79, .16, .3)), (.06, bell(86, .28, .3))], .36), .6)


if __name__ == "__main__":
    o = sys.argv[1]
    save(f"{o}/music_main.wav", main_theme(), .92)
    save(f"{o}/music_night.wav", night_theme(), .85)
    save(f"{o}/ambient_road.wav", ambience(), .5)
    effects(o)
