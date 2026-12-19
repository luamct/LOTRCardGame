#!/usr/bin/env python3
"""Synthesizes the table's sound effects into assets/audio/*.wav (44.1 kHz, mono, 16 bits).

No samples from anywhere: every sound is made of sines and filtered noise below, so to
change one, change its recipe and run this again: python3 tools/generate_sounds.py
"""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parent.parent / "assets" / "audio"


def render(seconds, sample):
    return [sample(i / RATE) for i in range(int(seconds * RATE))]


def noise(seconds, low, high, seed):
    """White noise between two cutoffs in Hz, each either a number or a function of time"""
    rng = random.Random(seed)
    fast = slow = 0.0
    out = []
    for i in range(int(seconds * RATE)):
        t = i / RATE
        white = rng.uniform(-1, 1)
        top, bottom = (c(t) if callable(c) else c for c in (high, low))
        fast += (1 - math.exp(-2 * math.pi * top / RATE)) * (white - fast)
        slow += (1 - math.exp(-2 * math.pi * bottom / RATE)) * (fast - slow)
        out.append(fast - slow)
    return out


def envelope(samples, attack, decay):
    """Rises over `attack` seconds, then falls to 1/e every `decay` seconds"""
    return [s * min(1.0, i / RATE / attack) * math.exp(-max(0.0, i / RATE - attack) / decay)
            for i, s in enumerate(samples)]


def tone(seconds, partials, attack, decay):
    return envelope(render(seconds, lambda t: sum(a * math.sin(2 * math.pi * f * t) for f, a in partials)), attack, decay)


def drop(seconds, start, end, fall, attack, decay):
    """A sine sliding from `start` to `end` Hz: the body of a thump"""
    phase = 0.0
    out = []
    for i in range(int(seconds * RATE)):
        phase += 2 * math.pi * (end + (start - end) * math.exp(-i / RATE / fall)) / RATE
        out.append(math.sin(phase))
    return envelope(out, attack, decay)


def mix(*parts):
    """Adds (samples, gain, start in seconds)"""
    out = [0.0] * max(int(at * RATE) + len(s) for s, _, at in parts)
    for samples, gain, at in parts:
        first = int(at * RATE)
        for i, s in enumerate(samples):
            out[first + i] += s * gain
    return out


def notes(frequencies, gap, length, decay):
    return mix(*[(tone(length, [(f, 1.0), (2 * f, 0.25), (3 * f, 0.08)], 0.008, decay), 1.0, i * gap)
                 for i, f in enumerate(frequencies)])


# name: (samples, peak from 0 to 1)
SOUNDS = {
    "card": (envelope(noise(0.14, 700, 4200, 1), 0.02, 0.035), 0.35),
    "reveal": (envelope(noise(0.32, 500, lambda t: 1500 + 14000 * t, 2), 0.14, 0.06), 0.45),
    "hit": (mix((drop(0.32, 190, 55, 0.04, 0.002, 0.08), 1.0, 0), (envelope(noise(0.12, 200, 2600, 3), 0.001, 0.025), 1.6, 0)), 0.85),
    "block": (mix((tone(0.4, [(870, 1.0), (1410, 0.7), (2230, 0.45), (3170, 0.25)], 0.001, 0.07), 0.5, 0),
                  (envelope(noise(0.05, 1500, 7000, 4), 0.001, 0.01), 0.8, 0)), 0.5),
    "destroyed": (mix((drop(0.6, 120, 38, 0.09, 0.004, 0.16), 1.0, 0), (envelope(noise(0.6, 90, 900, 5), 0.01, 0.15), 2.2, 0.02)), 0.8),
    "threat": (mix((tone(0.7, [(98, 1.0), (196, 0.4), (294, 0.15)], 0.05, 0.2), 1.0, 0),
                   (tone(0.6, [(103.8, 0.8), (207.6, 0.3)], 0.05, 0.18), 0.8, 0.09)), 0.6),
    "progress": (notes([659.3, 880.0], 0.07, 0.35, 0.09), 0.4),
    "victory": (notes([392.0, 493.9, 587.3, 784.0], 0.16, 1.1, 0.35), 0.6),
    "defeat": (notes([220.0, 207.7, 164.8, 110.0], 0.26, 1.3, 0.4), 0.6),
}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (samples, peak) in SOUNDS.items():
        top = max(abs(s) for s in samples)
        fade = int(0.01 * RATE)
        last = len(samples) - 1
        data = [s / top * peak * min(1.0, (last - i) / fade) for i, s in enumerate(samples)]
        with wave.open(str(OUT / (name + ".wav")), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(b"".join(struct.pack("<h", round(s * 32767)) for s in data))
        print("%-10s %.2f s  peak %.2f" % (name, len(data) / RATE, peak))


if __name__ == "__main__":
    main()
