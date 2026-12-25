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



def sfx_20(out):
    """2.0: a sound for every kind of enterprise, and two signals."""
    rng = random.Random(20)

    def noise(dur, k, shape, amp=1.0):
        low = 0.0; o = []
        for i in range(int(SR * dur)):
            t = i / SR
            low += (rng.uniform(-1, 1) - low) * k(t)
            o.append(low * amp * shape(t))
        return o

    fade = lambda d: (lambda t: math.sin(math.pi * min(1.0, t / d)) ** 1.2)
    # Wash: water swells and dies away while brushes swish.
    write(f"{out}/sfx_wash.wav", noise(1.8, lambda t: 0.35, lambda t: fade(1.8)(t) * (0.6 + 0.4 * math.sin(2 * math.pi * 3.2 * t)), 0.9))
    # Lorry: air brake.
    write(f"{out}/sfx_brake.wav", noise(0.7, lambda t: 0.6, lambda t: env(t, 0.02, 0.6, 0.7) ** 2, 0.8))
    # Workshop: a ratchet.
    ticks = [tone(2100 + 90 * (i % 2), 0.03, 0.4, a=0.001, harmonics=(1, .6, .4)) for i in range(7)]
    write(f"{out}/sfx_wrench.wav", mix(*ticks, offsets=[i * 0.055 for i in range(7)]))
    # Pumpjack: a slow double thump.
    write(f"{out}/sfx_pumpjack.wav", mix(tone(62, 0.35, 0.7, a=0.01, harmonics=(1, .4, .2)), tone(48, 0.5, 0.7, a=0.02, harmonics=(1, .5)), tone(520, 0.22, 0.05, a=0.05, harmonics=(1, .7)), offsets=[0, 0.42, 0.3]))
    # Refinery: a soft hiss of steam.
    write(f"{out}/sfx_steam.wav", noise(1.5, lambda t: 0.8, fade(1.5), 0.5))
    # Cafe: cups.
    write(f"{out}/sfx_cups.wav", mix(tone(2637, 0.3, 0.3, a=0.001, harmonics=(1, .3, .5)), tone(3136, 0.35, 0.22, a=0.001, harmonics=(1, .2, .4)), offsets=[0, 0.09]))
    # A new corporation level: a broad, warm chord.
    parts = [tone(note(m), 1.6, 0.17, a=0.03, harmonics=(1, .5, .3, .15), decay=1.5) for m in (48, 55, 60, 64, 67, 72, 79)]
    write(f"{out}/sfx_corp.wav", mix(*parts, offsets=[0, 0, .1, .2, .3, .42, .56]))
    # A question for the owner.
    write(f"{out}/sfx_event.wav", mix(tone(note(76), .28, .3, harmonics=(1, .3)), tone(note(81), .28, .3, harmonics=(1, .3)), tone(note(79), .5, .3, harmonics=(1, .3)), offsets=[0, .13, .26]))


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "assets/audio"
    os.makedirs(out, exist_ok=True)
    sfx(out); sfx_11(out); sfx_20(out)  # music, ambience and the 1.3 effects: gen_music.py
    print("written to", out)
