#!/usr/bin/env python3
"""Generate a quiet ambient pad + soft pluck loop (no samples, pure synthesis). usage: music.py out.wav"""
import sys, wave
import numpy as np
SR, DUR = 44100, 40.0
N = int(SR * DUR); t = np.arange(N) / SR
rng = np.random.default_rng(7)
def hz(m): return 440.0 * 2 ** ((m - 69) / 12)
# chord every 5 s (midi): Cmaj9, Am9, Fmaj7, G6, then repeat; ends on Cmaj9
chords = [[48,55,59,62,64],[45,52,55,59,64],[41,48,52,57,64],[43,50,55,59,64]]
L = np.zeros(N); R = np.zeros(N)
seg = 5.0
for k in range(int(DUR / seg)):
    ch = chords[k % 4]; a = int(k * seg * SR); b = int(min(N, (k + 1) * seg * SR + 2.5 * SR))
    tt = t[a:b] - k * seg
    env = np.minimum(1, tt / 2.2) * np.exp(-np.maximum(0, tt - seg) / 1.2)   # slow swell, long release
    for j, m in enumerate(ch):
        for det, pan in ((-0.12, -0.4), (0.12, 0.4), (0.0, 0.0)):
            f = hz(m) * 2 ** (det / 12)
            w = np.sin(2 * np.pi * f * tt) + 0.25 * np.sin(2 * np.pi * 2 * f * tt + j)
            lfo = 0.85 + 0.15 * np.sin(2 * np.pi * (0.11 + 0.03 * j) * tt + j)
            v = w * env * lfo * (0.05 if m < 55 else 0.032)
            L[a:b] += v * (1 - max(0, pan)); R[a:b] += v * (1 + min(0, pan))
# soft plucks: pentatonic-ish arpeggio from 4 s on, one note per 0.625 s (96 bpm eighths), sparse
pent = [72, 74, 76, 79, 81, 84]
step = 0.625; i = 0
for tn in np.arange(4.0, 38.5, step):
    if rng.random() < 0.38: continue
    m = pent[(i * 5 + int(tn // 5)) % len(pent)] ; i += 1
    a = int(tn * SR); ln = int(1.6 * SR); tt = np.arange(ln) / SR
    env = np.exp(-tt * 3.2) * np.minimum(1, tt / 0.004)
    v = (np.sin(2 * np.pi * hz(m) * tt) + 0.3 * np.sin(2 * np.pi * 2 * hz(m) * tt)) * env * 0.05
    pan = rng.uniform(-.5, .5); e = min(N, a + ln)
    L[a:e] += v[:e - a] * (1 - max(0, pan)); R[a:e] += v[:e - a] * (1 + min(0, pan))
# global fades
fade = np.minimum(1, t / 1.5) * np.minimum(1, (DUR - t) / 2.0)
L *= fade; R *= fade
# simple feedback echo for space
def echo(x, d, g):
    y = x.copy(); n = int(d * SR); y[n:] += g * x[:-n]; return y
L = echo(echo(L, .31, .35), .53, .25); R = echo(echo(R, .37, .35), .61, .25)
peak = max(abs(L).max(), abs(R).max()); g = 10 ** (-18 / 20) / peak       # peak at -18 dBFS
st = np.stack([L * g, R * g], 1)
pcm = (np.clip(st, -1, 1) * 32767).astype('<i2')
with wave.open(sys.argv[1], 'wb') as wf:
    wf.setnchannels(2); wf.setsampwidth(2); wf.setframerate(SR); wf.writeframes(pcm.tobytes())
