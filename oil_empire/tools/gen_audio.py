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


def ambient(out, seconds=12.0):
    """Distant road hum: low brown noise with slow swells, seamless loop."""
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
    write(f"{out}/ambient_road.wav", out_s)


def music(out):
    """Calm 16-bar loop: soft pad chords + gentle plucked arpeggio, 96 BPM."""
    bpm = 96; beat = 60 / bpm; bars = 8
    prog = [(57, [0, 3, 7, 10]), (53, [0, 4, 7, 11]), (48, [0, 4, 7, 11]), (55, [0, 4, 7, 10])]  # Am7 Fmaj7 Cmaj7 G7
    total = int(SR * beat * 4 * bars)
    track = [0.0] * total
    def add(samples, at):
        s = int(at * SR)
        for i, v in enumerate(samples):
            if s + i < total: track[s + i] += v
    for bar in range(bars):
        root, ints = prog[bar % 4]
        t0 = bar * 4 * beat
        for iv in ints:  # pad
            add(tone(note(root + iv), 4 * beat, 0.06, a=0.4, harmonics=(1, .15), decay=4 * beat), t0)
        add(tone(note(root - 12), 4 * beat, 0.12, a=0.05, harmonics=(1, .3), decay=4 * beat), t0)  # bass
        pattern = [0, 2, 1, 3, 2, 1, 3, 2]
        for k, p in enumerate(pattern):  # eighth-note arpeggio
            add(tone(note(root + 12 + ints[p]), 0.5, 0.07, a=0.003, harmonics=(1, .5, .2), decay=0.45), t0 + k * beat / 2)
    write(f"{out}/music_garage.wav", track)


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "assets/audio"
    os.makedirs(out, exist_ok=True)
    sfx(out); ambient(out); music(out)
    print("written to", out)
