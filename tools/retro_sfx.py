#!/usr/bin/env python3
"""
retro_sfx.py — Procedural chiptune SFX and music generator for Pango (Godot 4).

Pure Python standard library (math, wave, struct, argparse) — no numpy required.
Mirrors the reference project's procedural retro audio philosophy, tuned for a
crisp early-80s micro/arcade palette: pulse waves with variable duty cycle,
triangle bass, and authentic 15-bit LFSR noise.

Usage:
    python3 tools/retro_sfx.py all
    python3 tools/retro_sfx.py shatter -o /tmp/shatter.wav
"""

import argparse
import math
import os
import struct
import wave

SAMPLE_RATE = 22050
TAU = 2.0 * math.pi


def lfsr_sequence(n, seed=0x7FFF, period_steps=1):
    """15-bit LFSR noise samples in [-1, 1] (NES/AY-inspired metallic retro noise)."""
    reg = seed & 0x7FFF or 0x7FFF
    out = []
    cur = 1.0
    for i in range(n):
        if i % period_steps == 0:
            bit = ((reg >> 0) ^ (reg >> 1)) & 1
            reg = (reg >> 1) | (bit << 14)
            cur = 1.0 if (reg & 1) else -1.0
        out.append(cur)
    return out


def white_noise(n, seed=1234):
    x = seed & 0xFFFFFFFF or 1
    out = []
    for _ in range(n):
        x ^= (x << 13) & 0xFFFFFFFF
        x ^= (x >> 17)
        x ^= (x << 5) & 0xFFFFFFFF
        out.append(((x & 0xFFFF) / 32768.0) - 1.0)
    return out


def lowpass(samples, cutoff_hz):
    rc = 1.0 / (TAU * max(cutoff_hz, 20.0))
    dt = 1.0 / SAMPLE_RATE
    alpha = dt / (rc + dt)
    y = 0.0
    out = []
    for s in samples:
        y += alpha * (s - y)
        out.append(y)
    return out


def highpass(samples, cutoff_hz):
    lp = lowpass(samples, cutoff_hz)
    return [s - l for s, l in zip(samples, lp)]


def envelope(n, attack=0.004, decay=None, sustain=0.0, release=None):
    """Simple ADSR envelope in seconds."""
    if decay is None:
        decay = max(0.0, n / SAMPLE_RATE - attack - (release or 0.0))
    if release is None:
        release = max(0.0, n / SAMPLE_RATE - attack - decay)
    env = []
    for i in range(n):
        t = i / SAMPLE_RATE
        if t < attack:
            v = t / max(attack, 1e-6)
        elif t < attack + decay:
            v = 1.0 + (sustain - 1.0) * ((t - attack) / max(decay, 1e-6))
        elif release > 0 and t > (n / SAMPLE_RATE - release):
            rem = max(0.0, (n / SAMPLE_RATE - t)) / release
            v = sustain * rem
        else:
            v = sustain
        env.append(max(0.0, v))
    # 2ms click-free edges
    fade = min(int(0.002 * SAMPLE_RATE), n // 4)
    for i in range(fade):
        f = i / max(fade, 1)
        env[i] *= f
        env[n - 1 - i] *= f
    return env


def synth_tone(duration, freq_fn, wave="square", duty=0.5, vib_hz=0.0, vib_depth=0.0):
    n = int(duration * SAMPLE_RATE)
    out = []
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        f = freq_fn(t)
        if vib_hz > 0.0:
            f *= 1.0 + vib_depth * math.sin(TAU * vib_hz * t)
        phase += f / SAMPLE_RATE
        p = phase % 1.0
        if wave == "square":
            s = 1.0 if p < duty else -1.0
        elif wave == "saw":
            s = 2.0 * p - 1.0
        elif wave == "triangle":
            s = 4.0 * abs(p - 0.5) - 1.0
        else:
            s = math.sin(TAU * p)
        out.append(s)
    return out


def mix(a, b, gain_a=1.0, gain_b=1.0, offset=0):
    n = max(len(a), offset + len(b))
    out = [0.0] * n
    for i, v in enumerate(a):
        out[i] += v * gain_a
    for i, v in enumerate(b):
        out[offset + i] += v * gain_b
    return out


def apply_env(samples, env):
    return [s * e for s, e in zip(samples, env)]


def normalize(samples, peak=0.85, drive=1.25):
    driven = [math.tanh(s * drive) for s in samples]
    m = max((abs(s) for s in driven), default=0.0)
    if m > 0.0:
        scale = peak / m
        return [s * scale for s in driven]
    return driven


def save_wav(path, samples):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    samples = normalize(samples)
    pcm = b"".join(struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767)) for s in samples)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SAMPLE_RATE)
        w.writeframes(pcm)


# ---------------------------------------------------------------------------
# SFX recipes
# ---------------------------------------------------------------------------

def make_step():
    d = 0.045
    t = synth_tone(d, lambda t: 620.0 - 1400.0 * t, "square", 0.25)
    e = envelope(len(t), attack=0.001, decay=0.03, sustain=0.0, release=0.015)
    return apply_env(t, e)


def make_push():
    d = 0.15
    body = synth_tone(d, lambda t: 260.0 * math.exp(-5.5 * t) + 70.0, "square", 0.5)
    e1 = envelope(len(body), attack=0.002, decay=0.12, sustain=0.0, release=0.03)
    nz = lowpass(white_noise(int(d * SAMPLE_RATE), 77), 1800)
    e2 = envelope(len(nz), attack=0.001, decay=0.06, sustain=0.0, release=0.04)
    return mix(apply_env(body, e1), apply_env(nz, e2), 0.85, 0.45)


def make_rustle():
    # Short, faint beginning scrape for slow-pushing a block: brief band-limited
    # noise rustle + a low descending grind, decaying quickly (no tail/end thump).
    d = 0.16
    n = int(d * SAMPLE_RATE)
    nz = lowpass(white_noise(n, 4242), 1100)
    e1 = envelope(n, attack=0.008, decay=0.09, sustain=0.0, release=0.05)
    grind = synth_tone(d, lambda t: 210.0 * math.exp(-9.0 * t) + 85.0, "saw")
    e2 = envelope(n, attack=0.004, decay=0.1, sustain=0.0, release=0.04)
    return mix(apply_env(nz, e1), apply_env(grind, e2), 0.9, 0.22)


def make_slide():
    # Seamless 0.8s loop: shimmering band-limited noise + airy harmonic hum.
    n = int(0.8 * SAMPLE_RATE)
    nz = lowpass(highpass(white_noise(n, 909), 900), 4200)
    out = []
    for i in range(n):
        t = i / SAMPLE_RATE
        hum = 0.18 * math.sin(TAU * 330.0 * t) + 0.12 * math.sin(TAU * 495.0 * t)
        mod = 0.65 + 0.35 * math.sin(TAU * 5.0 * t)
        # Crossfade seam for clean looping.
        s = (nz[i] * 0.28 + hum) * mod
        out.append(s)
    fade = 1024
    for i in range(fade):
        a = i / fade
        out[i] = out[i] * a + out[-1 - i] * (1.0 - a)
    return out[: n - fade]


def make_shatter(variant=0):
    d = 0.42
    n = int(d * SAMPLE_RATE)
    nz = highpass(white_noise(n, 300 + variant * 19), 1400)
    nz = lowpass(nz, 7500)
    e_nz = envelope(n, attack=0.001, decay=0.24, sustain=0.0, release=0.14)
    crash = apply_env(nz, e_nz)
    # Icy glassy descending pings
    notes = [1567.98, 1318.5, 1975.5, 1046.5] if variant == 0 else [1760.0, 1479.98, 2093.0, 1174.66]
    out = crash
    for idx, f in enumerate(notes):
        start = int((0.012 + idx * 0.028) * SAMPLE_RATE)
        dur = 0.16
        nn = int(dur * SAMPLE_RATE)
        tone = synth_tone(dur, lambda t, base=f: base * (1.0 - 0.25 * (t / dur)), "square", 0.25)
        ee = envelope(nn, attack=0.001, decay=0.08, sustain=0.0, release=0.07)
        seg = apply_env(tone, ee)
        need = start + len(seg)
        if len(out) < need:
            out += [0.0] * (need - len(out))
        for i, v in enumerate(seg):
            out[start + i] += v * (0.32 - idx * 0.05)
    thud = synth_tone(d, lambda t: 140.0 * math.exp(-8 * t) + 45, "triangle")
    out = mix(out, apply_env(thud, envelope(len(thud), 0.001, 0.12, 0.0, 0.1)), 1.0, 0.8)
    return out


def make_squish(variant=0):
    d = 0.22
    f0 = 640.0 if variant == 0 else 740.0
    t = synth_tone(d, lambda t: f0 * math.exp(-7.5 * t) + 90.0, "square", 0.375, vib_hz=38, vib_depth=0.08)
    e = envelope(len(t), attack=0.002, decay=0.15, sustain=0.05, release=0.06)
    pop = lowpass(white_noise(len(t), 555 + variant), 2200)
    ep = envelope(len(pop), attack=0.001, decay=0.045, sustain=0.0, release=0.02)
    return mix(apply_env(t, e), apply_env(pop, ep), 1.0, 0.6)


def make_player_hit():
    d = 0.78
    t1 = synth_tone(d, lambda t: 760.0 * math.exp(-3.6 * t) + 48.0, "saw", vib_hz=22, vib_depth=0.12)
    e1 = envelope(len(t1), attack=0.003, decay=0.55, sustain=0.0, release=0.2)
    t2 = synth_tone(d, lambda t: 380.0 * math.exp(-3.6 * t) + 32.0, "square", 0.5)
    e2 = envelope(len(t2), attack=0.003, decay=0.5, sustain=0.0, release=0.2)
    out = mix(apply_env(t1, e1), apply_env(t2, e2), 0.65, 0.45)
    return lowpass(out, 3600)


def make_round_clear():
    # Triumphant rising arcade fanfare (~1.35s).
    notes = [
        (0.00, 523.25, 0.11),  # C5
        (0.10, 659.25, 0.11),  # E5
        (0.20, 783.99, 0.11),  # G5
        (0.30, 1046.5, 0.20),  # C6
        (0.50, 783.99, 0.10),  # G5
        (0.60, 1046.5, 0.65),  # C6 long
    ]
    out = [0.0] * int(1.35 * SAMPLE_RATE)
    harm = [0.0] * len(out)
    for start, freq, dur in notes:
        s = int(start * SAMPLE_RATE)
        n = int(dur * SAMPLE_RATE)
        tone = synth_tone(dur, lambda t, f=freq: f, "square", 0.25, vib_hz=7 if dur > 0.3 else 0, vib_depth=0.012)
        env = envelope(n, attack=0.004, decay=min(0.1, dur * 0.4), sustain=0.55, release=min(0.08, dur * 0.4))
        seg = apply_env(tone, env)
        bass = synth_tone(dur, lambda t, f=freq * 0.5: f, "triangle")
        bseg = apply_env(bass, env)
        for i in range(n):
            if s + i < len(out):
                out[s + i] += seg[i] * 0.75
                harm[s + i] += bseg[i] * 0.6
    return mix(out, harm, 1.0, 0.8)


def make_diamond():
    notes = [1046.5, 1318.5, 1568.0, 2093.0, 2637.0]
    out = [0.0] * int(0.85 * SAMPLE_RATE)
    for idx, f in enumerate(notes):
        start = int(idx * 0.055 * SAMPLE_RATE)
        dur = 0.42 if idx == len(notes) - 1 else 0.18
        n = int(dur * SAMPLE_RATE)
        tone = synth_tone(dur, lambda t, ff=f: ff, "sine")
        overtone = synth_tone(dur, lambda t, ff=f * 2.0: ff, "square", 0.125)
        env = envelope(n, attack=0.002, decay=dur * 0.5, sustain=0.15, release=dur * 0.45)
        seg = apply_env(tone, env)
        oseg = apply_env(overtone, env)
        for i in range(n):
            out[start + i] += seg[i] * 0.7 + oseg[i] * 0.14
    return out


def make_hatch():
    d = 0.48
    t = synth_tone(d, lambda t: 420.0 + 180.0 * math.sin(TAU * 11.0 * t) + 300.0 * t, "square", 0.25)
    e = envelope(len(t), attack=0.005, decay=0.1, sustain=0.7, release=0.08)
    # Choppy pulse gating for urgency
    env = []
    for i, v in enumerate(e):
        tt = i / SAMPLE_RATE
        gate = 1.0 if (tt % 0.09) < 0.055 else 0.15
        env.append(v * gate)
    return apply_env(t, env)


def make_stun():
    d = 0.32
    t = synth_tone(d, lambda t: 520.0 + 240.0 * math.sin(TAU * 28.0 * t), "square", 0.5)
    e = envelope(len(t), attack=0.003, decay=0.2, sustain=0.2, release=0.1)
    return apply_env(t, e)


def make_bump():
    d = 0.07
    t = synth_tone(d, lambda t: 150.0 * math.exp(-20 * t) + 55.0, "triangle")
    e = envelope(len(t), attack=0.001, decay=0.05, sustain=0.0, release=0.02)
    return apply_env(t, e)


def make_crack():
    d = 0.14
    n = int(d * SAMPLE_RATE)
    nz = highpass(white_noise(n, 4242), 2200)
    e = envelope(n, attack=0.001, decay=0.07, sustain=0.0, release=0.06)
    t = synth_tone(d, lambda t: 980.0 * math.exp(-12 * t), "square", 0.2)
    te = envelope(len(t), attack=0.001, decay=0.04, sustain=0.0, release=0.04)
    return mix(apply_env(nz, e), apply_env(t, te), 0.8, 0.35)


def make_clink():
    d = 0.18
    t1 = synth_tone(d, lambda t: 1318.5, "sine")
    t2 = synth_tone(d, lambda t: 2093.0, "sine")
    e = envelope(len(t1), attack=0.001, decay=0.09, sustain=0.05, release=0.07)
    return mix(apply_env(t1, e), apply_env(t2, e), 0.8, 0.4)


def make_ui_select():
    d = 0.11
    out = [0.0] * int(d * SAMPLE_RATE)
    for start, f in [(0.0, 880.0), (0.045, 1320.0)]:
        s = int(start * SAMPLE_RATE)
        seg = synth_tone(0.06, lambda t, ff=f: ff, "square", 0.25)
        seg = apply_env(seg, envelope(len(seg), 0.002, 0.04, 0.0, 0.02))
        for i, v in enumerate(seg):
            out[s + i] += v * 0.8
    return out


def make_tally():
    d = 0.035
    t = synth_tone(d, lambda t: 1480.0, "square", 0.25)
    return apply_env(t, envelope(len(t), 0.001, 0.02, 0.0, 0.014))


def make_extra_life():
    notes = [659.25, 783.99, 1046.5, 1318.5, 1567.98, 2093.0]
    out = [0.0] * int(1.0 * SAMPLE_RATE)
    for idx, f in enumerate(notes):
        start = int(idx * 0.085 * SAMPLE_RATE)
        dur = 0.42 if idx == len(notes) - 1 else 0.11
        n = int(dur * SAMPLE_RATE)
        seg = synth_tone(dur, lambda t, ff=f: ff, "square", 0.25, vib_hz=9 if dur > 0.3 else 0, vib_depth=0.015)
        seg = apply_env(seg, envelope(n, 0.003, dur * 0.5, 0.45, dur * 0.4))
        for i in range(n):
            out[start + i] += seg[i] * 0.8
    return out


# ---------------------------------------------------------------------------

def make_kick():
    # Punchy boot-kick: sharp low thump + crisp leather slap + tiny air whoosh.
    d = 0.19
    n = int(d * SAMPLE_RATE)
    thump = synth_tone(d, lambda t: 250.0 * math.exp(-22.0 * t) + 52.0, "triangle")
    et = envelope(n, attack=0.001, decay=0.11, sustain=0.0, release=0.06)
    slap = lowpass(white_noise(n, 616), 3200)
    es = envelope(n, attack=0.0008, decay=0.045, sustain=0.0, release=0.025)
    body = mix(apply_env(thump, et), apply_env(slap, es), 1.0, 0.55)
    # Short metallic snap overtone
    snap = synth_tone(d, lambda t: 920.0 * math.exp(-28.0 * t) + 180.0, "square", 0.25)
    esn = envelope(n, attack=0.001, decay=0.028, sustain=0.0, release=0.02)
    return mix(body, apply_env(snap, esn), 1.0, 0.22)

# Music sequencer
# ---------------------------------------------------------------------------

NOTE_FREQ = {
    "C2": 65.41, "D2": 73.42, "E2": 82.41, "F2": 87.31, "G2": 98.00, "A2": 110.00, "B2": 123.47,
    "C3": 130.81, "D3": 146.83, "E3": 164.81, "F3": 174.61, "G3": 196.00, "A3": 220.00, "B3": 246.94,
    "C4": 261.63, "D4": 293.66, "E4": 329.63, "F4": 349.23, "G4": 392.00, "A4": 440.00, "B4": 493.88,
    "C5": 523.25, "D5": 587.33, "E5": 659.25, "F5": 698.46, "G5": 783.99, "A5": 880.00, "B5": 987.77,
    "C6": 1046.50, "Eb4": 311.13, "Eb5": 622.25, "Bb4": 466.16, "Bb3": 233.08, "Ab4": 415.30,
    "F#4": 369.99, "C#4": 277.18, "G#4": 415.30, "D#4": 311.13, "F#3": 185.00, "C#3": 138.59, "G#3": 207.65,
}


def render_music(bpm, bars_chords, melody_bars, bass_pattern, lead_duty=0.25, lead_gain=0.34):
    """
    bars_chords: list of chord root names per bar (len = num_bars)
    melody_bars: list of bars; each bar is list of 8 eighth-note tokens (note name or None for rest/extend)
    bass_pattern: list of 8 offsets/patterns or note names (relative octave handled explicitly in pattern)
    """
    eighth_sec = 60.0 / bpm / 2.0
    total_eighths = len(bars_chords) * 8
    total_sec = total_eighths * eighth_sec
    n = int(round(total_sec * SAMPLE_RATE))
    lead = [0.0] * n
    bass = [0.0] * n
    perc = [0.0] * n

    # Percussion & bass per eighth
    noise_buf = lfsr_sequence(int(SAMPLE_RATE * 0.12), seed=0x55AA, period_steps=2)
    for bar in range(len(bars_chords)):
        chord_root = bars_chords[bar]
        root_freq = NOTE_FREQ[chord_root] * 0.5  # bass octave
        for e in range(8):
            t0 = (bar * 8 + e) * eighth_sec
            s0 = int(round(t0 * SAMPLE_RATE))
            # Kick on 0 and 4, snare on 2 and 6, hat on odds
            if e in (0, 4):
                kn = int(0.11 * SAMPLE_RATE)
                kick = synth_tone(0.11, lambda t: 140.0 * math.exp(-28.0 * t) + 48.0, "triangle")
                ke = envelope(kn, 0.001, 0.08, 0.0, 0.03)
                for i in range(min(kn, n - s0)):
                    perc[s0 + i] += kick[i] * ke[i] * 0.9
            if e in (2, 6):
                sn = int(0.09 * SAMPLE_RATE)
                for i in range(min(sn, n - s0)):
                    perc[s0 + i] += noise_buf[i] * 0.42 * math.exp(-i / (SAMPLE_RATE * 0.028))
            if e % 2 == 1:
                hn = int(0.03 * SAMPLE_RATE)
                for i in range(min(hn, n - s0)):
                    perc[s0 + i] += noise_buf[(i * 2) % len(noise_buf)] * 0.16 * math.exp(-i / (SAMPLE_RATE * 0.009))

            # Bass: octave bounce pattern per eighth
            bfreq = root_freq * (2.0 if bass_pattern[e] == "up" else 1.0)
            bn = int(eighth_sec * 0.92 * SAMPLE_RATE)
            btone = synth_tone(eighth_sec * 0.92, lambda t, f=bfreq: f, "triangle")
            benv = envelope(bn, 0.004, eighth_sec * 0.4, 0.65, eighth_sec * 0.2)
            for i in range(min(bn, n - s0)):
                bass[s0 + i] += btone[i] * benv[i] * 0.62

    # Lead melody (eighth grid; None sustains previous note)
    for bar in range(len(melody_bars)):
        bar_notes = melody_bars[bar]
        cur_note = None
        for e in range(8):
            tok = bar_notes[e] if e < len(bar_notes) else None
            if tok is not None:
                cur_note = tok
                t0 = (bar * 8 + e) * eighth_sec
                # Find sustain length until next non-None
                run = 1
                while e + run < 8 and bar_notes[e + run] is None:
                    run += 1
                dur = run * eighth_sec * 0.9
                s0 = int(round(t0 * SAMPLE_RATE))
                nn = int(dur * SAMPLE_RATE)
                if tok in NOTE_FREQ and s0 < n:
                    # Melody plays an octave below the written notes with a rounder,
                    # softer triangle tone (fundamental-heavy, gentle attack) instead
                    # of the harsh square wave; bass/chords above are unchanged.
                    f = NOTE_FREQ[tok] * 0.5
                    tone = synth_tone(dur, lambda t, ff=f: ff, "triangle", lead_duty,
                                      vib_hz=6.5 if run >= 2 else 0.0, vib_depth=0.012)
                    env = envelope(nn, 0.015, dur * 0.5, 0.55, min(0.08, dur * 0.35))
                    for i in range(min(nn, n - s0)):
                        lead[s0 + i] += tone[i] * env[i] * lead_gain
            # Explicit rest marker "" cuts note
            if tok == "":
                cur_note = None

    lead = lowpass(lead, 2400)  # darken/round the octave-down melody further
    out = mix(lead, bass, 1.0, 1.0)
    out = mix(out, perc, 1.0, 0.6)
    out = lowpass(out, 6800)
    # Gentle loop seam blend (4ms)
    fade = 90
    for i in range(fade):
        a = i / fade
        out[i] *= a
    return out


def make_title_music():
    chords = ["C3", "G2", "A2", "F2", "C3", "G2", "F2", "G2"]
    bass = ["root", "up", "root", "up", "root", "up", "root", "up"]
    melody = [
        ["E4", None, "G4", None, "C5", None, "G4", None],
        ["A4", None, "G4", None, "D4", None, "G4", ""],
        ["A4", None, "C5", None, "B4", None, "A4", None],
        ["A4", "G4", "F4", None, "C4", None, "",   ""],
        ["E4", None, "G4", None, "C5", None, "",   None],
        ["D4", None, "G4", None, "B4", None, "",   None],
        ["A4", None, "F4", None, "D4", None, "",   ""],
        ["F4", None, "E4", None, "C4", None, "",   ""],
    ]
    # Second half variation (repeat with ending flourish)
    melody_full = melody + [
        # ["E4", None, "G4", None, "C5", None, "G4", None],
        # ["A4", None, "C5", None, "B4", None, "G4", None],
        # ["G4", None, "C5", None, "D4", None, "C4", None],
        ["", None, "", None, "", "", "", ""],
        ["", None, "", None, "", "", "", ""],
        ["", None, "", None, "", "", "", ""],
        ["", None, "", None, "", "", "", ""],
    ]
    chords_full = chords + ["C3", "G2", "A2", "G2"]
    return render_music(138, chords_full, melody_full, bass, lead_duty=0.25, lead_gain=0.32)


def make_gameplay_music():
    # Driving minor-key groove that sits nicely behind SFX.
    chords = ["A2", "A2", "F2", "G2", "A2", "A2", "F2", "G2"]
    bass = ["root", "root", "up", "root", "root", "up", "root", "root"]
    melody = [
        ["A4", None, "", "C5", "E5", None, "", "D5"],
        ["C5", None, "", "B4", "A4", None, "", ""],
        ["F4", None, "A4", None, "C5", None, "A4", None],
        ["G4", None, "B4", None, "D5", None, "", ""],
        ["A4", None, "", "C5", "E5", None, "G5", None],
        ["E5", None, "D5", None, "C5", None, "B4", None],
        ["F4", None, "A4", None, "C5", None, "F5", None],
        ["E5", None, "D5", None, "B4", None, "", ""],
    ]
    melody_full = melody * 2
    chords_full = chords * 2
    return render_music(148, chords_full, melody_full, bass, lead_duty=0.125, lead_gain=0.24)


SFX_BUILDERS = {
    "step": make_step,
    "push": make_push,
    "slide": make_slide,
    "shatter_01": lambda: make_shatter(0),
    "shatter_02": lambda: make_shatter(1),
    "squish_01": lambda: make_squish(0),
    "squish_02": lambda: make_squish(1),
    "player_hit": make_player_hit,
    "round_clear": make_round_clear,
    "diamond": make_diamond,
    "hatch": make_hatch,
    "stun": make_stun,
    "bump": make_bump,
    "crack": make_crack,
    "clink": make_clink,
    "ui_select": make_ui_select,
    "tally": make_tally,
    "extra_life": make_extra_life,
    "kick": make_kick,
    "rustle": make_rustle,
}


def _catalog_stems(root):
    """Stems declared in scripts/sfx_catalog.gd SPECS (single catalog source)."""
    import re
    path = os.path.join(root, "scripts", "sfx_catalog.gd")
    text = open(path, encoding="utf-8").read()
    m = re.search(r"const SPECS: Array\[Dictionary\] = \[(.*?)\n\]", text, re.S)
    if not m:
        raise SystemExit("retro_sfx: could not parse SPECS from sfx_catalog.gd")
    return re.findall(r'"stem":\s*"([^"]+)"', m.group(1))


def _validate_catalog(root):
    import re
    stems = _catalog_stems(root)
    builder_bases = set()
    for name in SFX_BUILDERS:
        base = re.sub(r"_\d+$", "", name)
        builder_bases.add(base)
    # "slide" is the dedicated slide-loop stem (SoundManager slide player),
    # not a SoundEvent; variant builders (shatter_01...) map to their base stem.
    allowed_bases = set(stems) | {"slide"}
    missing = [s for s in stems if s not in builder_bases]
    extra = sorted(builder_bases - allowed_bases)
    if missing or extra:
        raise SystemExit("retro_sfx: catalog/builders mismatch missing=%s extra=%s" % (missing, extra))


def main():
    parser = argparse.ArgumentParser(description="Generate Pango retro chiptune WAVs.")
    parser.add_argument("target", nargs="?", default="all", help="SFX name, 'music', or 'all'")
    parser.add_argument("-o", "--output", default=None, help="Output WAV path (single target only)")
    parser.add_argument("--project", default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    args = parser.parse_args()

    root = args.project
    _validate_catalog(root)
    if args.target in ("all", "sfx") and args.output is None:
        for name, fn in SFX_BUILDERS.items():
            p = os.path.join(root, "assets", "sounds", name + ".wav")
            save_wav(p, fn())
            print("wrote", p)
        for name, fn in [("title", make_title_music), ("gameplay", make_gameplay_music)]:
            p = os.path.join(root, "assets", "music", name + ".wav")
            save_wav(p, fn())
            print("wrote", p)
        return

    if args.target == "music" and args.output is None:
        for name, fn in [("title", make_title_music), ("gameplay", make_gameplay_music)]:
            p = os.path.join(root, "assets", "music", name + ".wav")
            save_wav(p, fn())
            print("wrote", p)
        return

    out = args.output or os.path.join(root, "assets", "sounds", args.target + ".wav")
    if args.target in SFX_BUILDERS:
        save_wav(out, SFX_BUILDERS[args.target]())
    elif args.target == "title":
        save_wav(out, make_title_music())
    elif args.target == "gameplay":
        save_wav(out, make_gameplay_music())
    else:
        raise SystemExit("Unknown target: " + args.target)
    print("wrote", out)


if __name__ == "__main__":
    main()
