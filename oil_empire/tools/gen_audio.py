#!/usr/bin/env python3
"""Generates the game's original audio (pure synthesis, standard library only).

    python3 tools/gen_audio.py assets/audio

Deterministic (fixed random seed), so re-running reproduces the same files.
"""
import math, os, random, struct, sys, wave

SR = 22050
rng = random.Random(42)


def write(path, samples, sr=SR):
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = 0.89 / peak if peak > 0.89 else 1.0
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s * scale)) * 32767)) for s in samples))


def env(t, a, d, total):
    if t < a: return t / a
    return max(0.0, 1.0 - (t - a) / max(1e-6, d)) if t < total else 0.0


def tone(freq, dur, amp=0.5, a=0.005, harmonics=(1.0, 0.3, 0.1), decay=None):
    n = int(SR * dur); decay = decay or dur
    out = []
    for i in range(n):
        t = i / SR
        e = env(t, a, decay, dur)
        v = sum(h * math.sin(2 * math.pi * freq * (k + 1) * t) for k, h in enumerate(harmonics))
        out.append(amp * e * v)
    return out


def mix(*tracks, offsets=None):
    offsets = offsets or [0.0] * len(tracks)
    n = max(int(o * SR) + len(t) for t, o in zip(tracks, offsets))
    out = [0.0] * n
    for t, o in zip(tracks, offsets):
        s = int(o * SR)
        for i, v in enumerate(t):
            out[s + i] += v
    return out


def note(n):  # MIDI note -> Hz
    return 440.0 * 2 ** ((n - 69) / 12)


def sfx(out):
    write(f"{out}/sfx_click.wav", tone(1400, 0.045, 0.5, a=0.001, harmonics=(1.0, 0.2)))
    write(f"{out}/sfx_cash.wav", mix(tone(note(84), 0.18, 0.35, harmonics=(1, .5, .2)),
                                      tone(note(91), 0.35, 0.35, harmonics=(1, .5, .2)), offsets=[0, 0.07]))
    write(f"{out}/sfx_upgrade.wav", mix(*[tone(note(n), 0.32, 0.3, harmonics=(1, .4, .15)) for n in (72, 76, 79, 84)],
                                         offsets=[0, 0.07, 0.14, 0.21]))
    write(f"{out}/sfx_reward.wav", mix(*[tone(note(n), 0.5, 0.28, harmonics=(1, .6, .3, .1)) for n in (79, 84, 88, 91)],
                                        offsets=[0, 0.09, 0.18, 0.27]))
    write(f"{out}/sfx_error.wav", mix(tone(note(55), 0.12, 0.4, harmonics=(1, .5)), tone(note(52), 0.16, 0.4, harmonics=(1, .5)),
                                       offsets=[0, 0.11]))
    # Pour: filtered noise with a rising "bubbling" amplitude.
    n = int(SR * 0.6); lp = 0.0; pour = []
    for i in range(n):
        t = i / SR
        lp += 0.08 * (rng.uniform(-1, 1) - lp)
        wobble = 0.6 + 0.4 * math.sin(2 * math.pi * (18 + 10 * t) * t)
        pour.append(lp * 2.2 * wobble * env(t, 0.05, 0.25, 0.6))
    write(f"{out}/sfx_pour.wav", pour)
    # Coins: a quick cascade of bright pings (bulk sales, trades).
    coins = [tone(note(n), 0.22, 0.22, a=0.001, harmonics=(1, .6, .25), decay=0.2)
             for n in (88, 91, 93, 96, 93, 98)]
    write(f"{out}/sfx_coins.wav", mix(*coins, offsets=[0.0, 0.05, 0.1, 0.15, 0.2, 0.26]))
    # Pop: a bubbly upward blip (something new appears in the world).
    n = int(SR * 0.16); pop = []
    for i in range(n):
        t = i / SR
        f = 380 + 1500 * (t / 0.16) ** 0.6
        pop.append(0.55 * math.sin(2 * math.pi * f * t) * env(t, 0.004, 0.14, 0.16))
    write(f"{out}/sfx_pop.wav", pop)
    # Horn: a friendly two-note "beep-beep" of a fuel truck.
    def honk(f, dur):
        out_h = []
        for i in range(int(SR * dur)):
            t = i / SR
            v = sum(h * (1 if math.sin(2 * math.pi * f * k * t) > 0 else -1) for k, h in ((1, .5), (2, .2)))
            out_h.append(0.45 * v * env(t, 0.01, dur - 0.02, dur))
        return out_h
    write(f"{out}/sfx_horn.wav", mix(honk(330, 0.14), honk(392, 0.2), offsets=[0, 0.19]))
    # Ding: the pump's bell when a car is full.
    write(f"{out}/sfx_ding.wav", tone(note(96), 0.45, 0.25, a=0.001, harmonics=(1, .3, .12, .05), decay=0.42))


def sfx_11(out):
    """1.1: transition, level up, new enterprise."""
    rng = random.Random(5)
    n = int(SR * 1.3); low = 0.0; w = []
    for i in range(n):
        t = i / SR
        k = 0.02 + 0.16 * math.sin(math.pi * min(1.0, t / 1.3)) ** 2
        low += (rng.uniform(-1, 1) - low) * k
        w.append(low * 1.5 * math.sin(math.pi * t / 1.3) ** 1.5)
    write(f"{out}/sfx_whoosh.wav", w)
    parts = [tone(note(m), d, 0.26, a=0.006, harmonics=(1, .5, .25, .12), decay=d * 0.8) for m, d in [(67, .22), (72, .22), (76, .22), (79, 1.0), (84, 1.0), (88, 1.0)]]
    write(f"{out}/sfx_level.wav", mix(*parts, offsets=[0, .12, .24, .38, .38, .5]))
    parts = [tone(note(m), .5, 0.17, a=0.003, harmonics=(1, .2, .3), decay=.35) for m in (72, 76, 79, 83, 86, 91)]
    write(f"{out}/sfx_unlock.wav", mix(*parts, offsets=[0, .07, .14, .21, .28, .36]))


def chirp(f0, f1, dur, amp):
    out_c = []; ph = 0.0
    for i in range(int(SR * dur)):
        t = i / SR
        f = f0 + (f1 - f0) * (t / dur)
        ph += 2 * math.pi * f / SR
        out_c.append(amp * math.sin(ph) * math.sin(math.pi * t / dur) ** 2)
    return out_c


def ambient(out, seconds=16.0):
    """Distant road hum with slow swells and a few birds, seamless loop."""
    n = int(SR * seconds); b = 0.0; raw = []
    for i in range(n):
        b = 0.995 * b + 0.02 * rng.uniform(-1, 1)
        raw.append(b)
    fade = int(SR * 1.0)  # crossfade end into start for a clean loop
    for i in range(fade):
        k = i / fade
        raw[i] = raw[i] * k + raw[n - fade + i] * (1 - k)
    raw = raw[:n - fade]
    m = len(raw)
    out_s = [v * (0.7 + 0.3 * math.sin(2 * math.pi * i / m * 2)) for i, v in enumerate(raw)]
    # Birds: short chirp phrases here and there (kept off the loop seam).
    peak = max(abs(v) for v in out_s)
    for _ in range(7):
        at = rng.uniform(0.5, m / SR - 2.0)
        base = rng.uniform(2600, 4200)
        for j in range(rng.randint(2, 4)):
            c = chirp(base, base * rng.uniform(1.15, 1.5), rng.uniform(0.05, 0.09), peak * 0.22)
            s0 = int((at + j * rng.uniform(0.09, 0.14)) * SR)
            for i, v in enumerate(c):
                if s0 + i < m:
                    out_s[s0 + i] += v
    write(f"{out}/ambient_road.wav", out_s)


def drum_kick():
    n = int(SR * 0.22); out_k = []; ph = 0.0
    for i in range(n):
        t = i / SR
        f = 150 * math.exp(-t * 18) + 45
        ph += 2 * math.pi * f / SR
        out_k.append(0.55 * math.sin(ph) * math.exp(-t * 14))
    return out_k


def drum_noise(dur, decay, amp, hp):
    out_n = []; prev = 0.0; lp = 0.0
    for i in range(int(SR * dur)):
        t = i / SR
        w = rng.uniform(-1, 1)
        lp += hp * (w - lp)
        out_n.append(amp * (w - lp) * math.exp(-t * decay))
    return out_n


def marimba(freq, dur, amp):
    """Wooden mallet: fundamental + a quickly fading 4th harmonic."""
    out_m = []
    for i in range(int(SR * dur)):
        t = i / SR
        v = math.sin(2 * math.pi * freq * t) * math.exp(-t * 5.5) \
            + 0.35 * math.sin(2 * math.pi * freq * 4 * t) * math.exp(-t * 22)
        out_m.append(amp * v * min(1.0, t / 0.002))
    return out_m


def music(out):
    """Cheerful 16-bar loop for a cartoon tycoon: bouncy bass, marimba
    melody, off-beat chord plucks and light drums. 112 BPM, C major."""
    bpm = 112; beat = 60 / bpm; bars = 16
    total = int(SR * beat * 4 * bars)
    track = [0.0] * total
    def add(samples, at):
        s0 = int(at * SR)
        for i, v in enumerate(samples):
            j = (s0 + i) % total  # wrap tails into the start: seamless loop
            track[j] += v
    # C  Am  F  G | C  Em  F  G  (twice, second time with a lift)
    prog = [(48, [0, 4, 7]), (45, [0, 3, 7]), (41, [0, 4, 7]), (43, [0, 4, 7]),
            (48, [0, 4, 7]), (40, [0, 3, 7]), (41, [0, 4, 7]), (43, [0, 4, 7, 10])]
    kick = drum_kick(); snare = drum_noise(0.16, 22, 0.32, 0.25); hat = drum_noise(0.05, 70, 0.12, 0.7)
    scale = [0, 2, 4, 7, 9, 12, 14, 16]   # C major pentatonic, two octaves
    mrng = random.Random(7)
    motif = [mrng.choice(range(len(scale))) for _ in range(8)]
    for bar in range(bars):
        root, ints = prog[bar % 8]
        t0 = bar * 4 * beat
        # Bass: root on 1 and 3, fifth on the "and" of 2 and 4.
        for k, (off, iv) in enumerate([(0, 0), (1.5, 7), (2, 0), (3.5, 7)]):
            add(tone(note(root - 12 + iv), beat * 0.45, 0.20, a=0.004, harmonics=(1, .45, .15), decay=beat * 0.4), t0 + off * beat)
        # Off-beat chord plucks.
        for off in (0.5, 1.5, 2.5, 3.5):
            for iv in ints:
                add(tone(note(root + 12 + iv), beat * 0.3, 0.035, a=0.003, harmonics=(1, .5, .3, .1), decay=beat * 0.28), t0 + off * beat)
        # Melody: a motif that answers itself; rests now and then.
        phrase = motif if bar % 2 == 0 else [m + (1 if bar % 4 == 1 else -1) for m in motif]
        for k in range(8):
            if (bar % 4 == 3 and k >= 6) or (k % 4 == 3 and mrng.random() < 0.35):
                continue
            deg = max(0, min(len(scale) - 1, phrase[k]))
            lift = 12 if bar >= 8 else 0
            add(marimba(note(60 + scale[deg] + lift), beat * 0.9, 0.16), t0 + k * beat / 2)
        # Drums
        for b in range(4):
            if b in (0, 2):
                add(kick, t0 + b * beat)
            else:
                add(snare, t0 + b * beat)
            add(hat, t0 + b * beat + beat / 2)
        if bar % 4 == 3:
            add(snare, t0 + 3.75 * beat)
    write(f"{out}/music_main.wav", track)


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "assets/audio"
    os.makedirs(out, exist_ok=True)
    sfx(out); sfx_11(out); ambient(out); music(out)
    print("written to", out)
