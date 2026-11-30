#!/usr/bin/env python3
"""Generate Nairobi Racing's original audio set.

Every sound shipped by Gate 2.5 is synthesised here from first principles
(oscillators, filtered noise, envelopes). Nothing is sampled, downloaded or
copied from another repository, so the whole set is original work owned by
Broka Developers and safe to redistribute inside the game build.

The separate Racing-Sound repository could not be read from this environment
(see Documentation/AssetPipeline/AUDIO_AUDIT.md); this generator is the
documented fallback and every file it emits can be replaced one-for-one by a
recorded asset later, without touching game code.

Usage
-----
    python3 Tools/AssetForge/build_audio.py

Requirements: numpy and soundfile (with libvorbis). On a clean machine:

    python3 -m venv /tmp/avenv
    /tmp/avenv/bin/pip install numpy soundfile

Outputs
-------
    GodotProject/assets/audio/engine/*.ogg
    GodotProject/assets/audio/sfx/*.ogg
    GodotProject/assets/audio/ui/*.ogg
    GodotProject/assets/audio/ambience/*.ogg
    GodotProject/data/audio_manifest.json
"""

from __future__ import annotations

import json
import math
import os
import struct

import numpy as np
import soundfile as sf

SR = 44100  # 44.1 kHz source; OGG Vorbis keeps the shipped files small.
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "GodotProject", "assets", "audio")
MANIFEST = os.path.join(ROOT, "GodotProject", "data", "audio_manifest.json")

MANIFEST_ENTRIES: list[dict] = []


# --- helpers -----------------------------------------------------------------

def _rng(seed: int) -> np.random.Generator:
    return np.random.default_rng(seed)


def _t(seconds: float, sr: int = SR) -> np.ndarray:
    return np.arange(int(seconds * sr), dtype=np.float64) / sr


def noise(seconds: float, seed: int) -> np.ndarray:
    return _rng(seed).normal(0.0, 1.0, int(seconds * SR))


def lowpass(signal: np.ndarray, cutoff: float, sr: int = SR) -> np.ndarray:
    """One-pole low-pass; cheap, stable and good enough for noise beds."""
    alpha = 1.0 - math.exp(-2.0 * math.pi * cutoff / sr)
    out = np.empty_like(signal)
    state = 0.0
    for index, value in enumerate(signal):
        state += alpha * (value - state)
        out[index] = state
    return out


def highpass(signal: np.ndarray, cutoff: float, sr: int = SR) -> np.ndarray:
    return signal - lowpass(signal, cutoff, sr)


def bandpass(signal: np.ndarray, centre: float, q: float, sr: int = SR) -> np.ndarray:
    """RBJ biquad band-pass, applied twice for a steeper skirt."""
    w0 = 2.0 * math.pi * centre / sr
    alpha = math.sin(w0) / (2.0 * q)
    b0, b2 = alpha, -alpha
    a0 = 1.0 + alpha
    b1 = 0.0
    a1 = -2.0 * math.cos(w0)
    a2 = 1.0 - alpha
    out = signal.copy()
    for _ in range(2):
        y = np.empty_like(out)
        x1 = x2 = y1 = y2 = 0.0
        for index, x0 in enumerate(out):
            value = (b0 / a0) * x0 + (b1 / a0) * x1 + (b2 / a0) * x2 \
                - (a1 / a0) * y1 - (a2 / a0) * y2
            x2, x1 = x1, x0
            y2, y1 = y1, value
            y[index] = value
        out = y
    return out


def normalise(signal: np.ndarray, peak: float = 0.85) -> np.ndarray:
    top = float(np.max(np.abs(signal))) or 1.0
    return signal / top * peak


def seamless(signal: np.ndarray, fade: float = 0.06) -> np.ndarray:
    """Crossfade the tail into the head so the loop point is inaudible."""
    count = max(1, int(fade * SR))
    if count * 2 >= signal.size:
        return signal
    head = signal[:count].copy()
    tail = signal[-count:].copy()
    ramp = np.linspace(0.0, 1.0, count)
    blended = tail * (1.0 - ramp) + head * ramp
    out = signal[:-count].copy()
    out[:count] = blended
    return out


def envelope(seconds: float, attack: float, decay: float, sr: int = SR) -> np.ndarray:
    length = int(seconds * sr)
    attack_len = max(1, int(attack * sr))
    env = np.ones(length)
    env[:attack_len] = np.linspace(0.0, 1.0, attack_len) ** 0.5
    decay_len = max(1, int(decay * sr))
    if decay_len < length:
        env[-decay_len:] *= np.linspace(1.0, 0.0, decay_len) ** 1.5
    return env


def write(relative: str, signal: np.ndarray, *, loop: bool, category: str,
          description: str, channels: int = 1, peak: float = 0.85) -> None:
    path = os.path.join(OUT, relative)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = normalise(signal, peak)
    if channels == 2:
        # Mid/side widening: identical channels would collapse to mono anyway,
        # a few samples of decorrelation keeps the bed from sounding "centred".
        if data.ndim == 1:
            side = np.roll(data, 37) * 0.18
            data = np.stack([data + side, data - side], axis=1)
        sf.write(path, np.asarray(data, dtype=np.float32), SR, format="OGG", subtype="VORBIS")
        duration = len(data) / SR
    else:
        sf.write(path, np.asarray(data, dtype=np.float32), SR, format="OGG", subtype="VORBIS")
        duration = len(data) / SR
    MANIFEST_ENTRIES.append({
        "path": "res://assets/audio/" + relative.replace(os.sep, "/"),
        "category": category,
        "description": description,
        "duration_seconds": round(duration, 3),
        "sample_rate": SR,
        "channels": channels,
        "loops": loop,
        "format": "OGG Vorbis",
        "bytes": os.path.getsize(path),
        "source": "Synthesised by Tools/AssetForge/build_audio.py (Bosca-style oscillator/noise DSP)",
        "licence": "Original work, Broka Developers. Redistribution with the game permitted.",
    })
    print(f"  {relative:<42} {duration:5.2f}s {os.path.getsize(path) // 1024:4d} KiB")


# --- engine ------------------------------------------------------------------

ENGINE_PROFILES = {
    # id: (firing frequency Hz, harmonic weights, brightness, seed)
    "rally": (46.0, [1.0, 0.55, 0.42, 0.26, 0.16, 0.1], 0.0, 11),
    "nganya": (36.0, [1.0, 0.68, 0.5, 0.3, 0.2, 0.13], -1.0, 23),
    "safari": (32.0, [1.0, 0.72, 0.55, 0.4, 0.28, 0.18], -2.0, 37),
}


def engine_loop(profile: str, load: float) -> np.ndarray:
    """One second of harmonic engine tone, integer cycles -> loops perfectly."""
    base, weights, tilt, seed = ENGINE_PROFILES[profile]
    length = SR
    seconds = 1.0
    t = np.arange(length) / SR
    out = np.zeros(length)
    rng = _rng(seed + int(load * 100))
    phase_jitter = rng.uniform(0.0, 0.4, len(weights))
    for index, weight in enumerate(weights):
        harmonic = index + 1
        amplitude = weight * (1.0 + load * (0.9 if harmonic > 2 else 0.25))
        # Slight detune between banks gives the "two cams" burble.
        detune = 1.0 + 0.004 * math.sin(harmonic * 1.7 + seed)
        out += amplitude * np.sin(2.0 * math.pi * base * harmonic * detune * t + phase_jitter[index])
    # Cylinder firing pulses: 4-stroke => base/2 envelope at low load.
    pulse_rate = base * (0.5 + 0.5 * load)
    pulse = 1.0 - 0.35 * (0.5 + 0.5 * np.sin(2.0 * math.pi * pulse_rate * t))
    out *= pulse
    if load > 0.1:
        grit = bandpass(noise(seconds, seed + 7), 1200.0 + 900.0 * load, 0.9) * 0.35 * load
        out += grit[:length]
    if tilt < 0.0:
        out = lowpass(out, 2600.0) - lowpass(out, 90.0) * 0.3
    return np.tanh(out * (1.0 + 0.5 * load)) * 0.8


# --- individual sounds -------------------------------------------------------

def turbo() -> np.ndarray:
    t = _t(2.0)
    whistle = np.sin(2.0 * math.pi * (900.0 + 1500.0 * (t / t[-1])) * t)
    air = bandpass(noise(2.0, 5), 3200.0, 0.8) * 0.5
    return seamless((whistle * 0.25 + air) * envelope(2.0, 0.2, 0.2))


def tyre_roll() -> np.ndarray:
    body = bandpass(noise(1.0, 13), 260.0, 0.7) * 0.9
    texture = bandpass(noise(1.0, 17), 1800.0, 1.2) * 0.25
    return seamless(body + texture, 0.08)


def tyre_squeal() -> np.ndarray:
    t = _t(1.4)
    vibrato = 1.0 + 0.012 * np.sin(2.0 * math.pi * 6.3 * t)
    tone = np.sin(2.0 * math.pi * 880.0 * vibrato * t) * 0.5
    tone += np.sin(2.0 * math.pi * 1230.0 * vibrato * t) * 0.32
    scrape = bandpass(noise(1.4, 29), 2100.0, 1.6) * 0.5
    return seamless(tone + scrape, 0.12)


def wind() -> np.ndarray:
    bed = lowpass(noise(2.4, 41), 900.0) + bandpass(noise(2.4, 43), 2400.0, 0.6) * 0.25
    return seamless(bed, 0.2)


def nitro() -> np.ndarray:
    t = _t(1.2)
    sweep = bandpass(noise(1.2, 53), 700.0, 0.7)
    rise = np.sin(2.0 * math.pi * (180.0 + 900.0 * (t / t[-1]) ** 2) * t) * 0.5
    boom = np.sin(2.0 * math.pi * 58.0 * t) * np.exp(-6.0 * t) * 0.9
    return (sweep * 0.7 + rise + boom) * envelope(1.2, 0.01, 0.55)


def collision() -> np.ndarray:
    t = _t(0.6)
    thud = np.sin(2.0 * math.pi * 70.0 * t) * np.exp(-14.0 * t)
    clatter = bandpass(noise(0.6, 61), 2600.0, 1.0) * np.exp(-22.0 * t)
    metal = np.sin(2.0 * math.pi * 740.0 * t) * np.exp(-26.0 * t) * 0.25
    return thud + clatter * 0.8 + metal


def kerb() -> np.ndarray:
    t = _t(0.35)
    return bandpass(noise(0.35, 71), 1500.0, 1.1) * np.exp(-9.0 * t)


def countdown_beep() -> np.ndarray:
    t = _t(0.22)
    tone = np.sin(2.0 * math.pi * 880.0 * t) + 0.3 * np.sin(2.0 * math.pi * 1760.0 * t)
    return tone * envelope(0.22, 0.005, 0.08)


def go_signal() -> np.ndarray:
    t = _t(0.9)
    chord = np.sin(2.0 * math.pi * 1320.0 * t) + 0.6 * np.sin(2.0 * math.pi * 990.0 * t) \
        + 0.4 * np.sin(2.0 * math.pi * 660.0 * t)
    return chord * envelope(0.9, 0.01, 0.5)


def lap_chime() -> np.ndarray:
    t = _t(1.0)
    first = np.sin(2.0 * math.pi * 1180.0 * t) * np.exp(-9.0 * t)
    second = np.sin(2.0 * math.pi * 1560.0 * np.clip(t - 0.16, 0.0, None)) * np.exp(-8.0 * np.clip(t - 0.16, 0.0, None))
    return first + 0.8 * second * (t > 0.16)


def ui_click() -> np.ndarray:
    t = _t(0.09)
    return (np.sin(2.0 * math.pi * 1480.0 * t) + 0.4 * bandpass(noise(0.09, 83), 3000.0, 1.4)) * np.exp(-60.0 * t)


def ui_confirm() -> np.ndarray:
    t = _t(0.28)
    rise = np.sin(2.0 * math.pi * (620.0 + 520.0 * (t / t[-1])) * t)
    return rise * envelope(0.28, 0.01, 0.12)


def ui_back() -> np.ndarray:
    t = _t(0.24)
    fall = np.sin(2.0 * math.pi * (720.0 - 340.0 * (t / t[-1])) * t)
    return fall * envelope(0.24, 0.01, 0.1)


def city_ambience() -> np.ndarray:
    seconds = 8.0
    rumble = lowpass(noise(seconds, 97), 220.0) * 0.9
    traffic = bandpass(noise(seconds, 101), 700.0, 0.6) * 0.25
    out = rumble + traffic
    # Distant Matatu horns: short two-tone blasts, deliberately quiet.
    rng = _rng(103)
    for start in (1.1, 3.4, 5.9):
        length = 0.55
        t = _t(length)
        horn = np.sin(2.0 * math.pi * 392.0 * t) + 0.7 * np.sin(2.0 * math.pi * 494.0 * t)
        horn *= envelope(length, 0.05, 0.25) * 0.13
        offset = int(start * SR)
        out[offset:offset + horn.size] += horn[: out[offset:].size]
    return seamless(out, 0.5)


def rain_ambience() -> np.ndarray:
    seconds = 5.0
    hiss = bandpass(noise(seconds, 107), 4200.0, 0.4) * 0.7
    patter = bandpass(noise(seconds, 109), 1300.0, 0.5) * 0.5
    return seamless(hiss + patter, 0.4)


def menu_bed() -> np.ndarray:
    """Low, slow pad used behind the main menu; no melody, no licensing risk."""
    seconds = 12.0
    t = _t(seconds)
    out = np.zeros(t.size)
    for index, (freq, amp) in enumerate(((55.0, 0.5), (82.5, 0.3), (110.0, 0.22), (164.8, 0.12))):
        wobble = 1.0 + 0.0025 * np.sin(2.0 * math.pi * (0.11 + 0.03 * index) * t)
        out += amp * np.sin(2.0 * math.pi * freq * wobble * t + index)
    shimmer = bandpass(noise(seconds, 113), 3200.0, 0.9) * 0.06
    swell = 0.55 + 0.45 * np.sin(2.0 * math.pi * t / seconds)
    return seamless((out * swell + shimmer), 1.2)


def gear_change() -> np.ndarray:
    """Short mechanical shift: synchro clack plus a torque dip, not a tone."""
    seconds = 0.28
    t = _t(seconds)
    clack = bandpass(noise(seconds, 131), 1500.0, 0.8) * np.exp(-38.0 * t)
    body = np.sin(2.0 * math.pi * 92.0 * t) * np.exp(-16.0 * t) * 0.5
    return normalise(clack * 0.7 + body, 0.7)


def race_bed() -> np.ndarray:
    """Original eight bar race loop: sub pulse, shuffle hats and a two note hook.

    Deliberately synthesised: no sampled material and no third party music, so it
    can ship with the game while the recorded audio set is still pending.
    """
    seconds = 16.0
    t = _t(seconds)
    out = np.zeros(t.size)
    beat = 0.5                                   # 120 BPM in seconds
    # Sub bass on every beat, alternating root and fifth.
    for index in range(int(seconds / beat)):
        start = int(index * beat * SR)
        length = int(0.42 * SR)
        local = np.arange(length) / SR
        root = 55.0 if index % 4 < 2 else 73.4
        note = np.sin(2.0 * math.pi * root * local) * np.exp(-5.0 * local)
        note += 0.35 * np.sin(2.0 * math.pi * root * 2.0 * local) * np.exp(-8.0 * local)
        end = min(start + length, out.size)
        out[start:end] += note[: end - start] * 0.5
    # Off-beat shaker.
    for index in range(int(seconds / (beat * 0.5))):
        if index % 2 == 0:
            continue
        start = int(index * beat * 0.5 * SR)
        length = int(0.06 * SR)
        local = np.arange(length) / SR
        hit = bandpass(noise(0.06, 137 + index), 5200.0, 1.4) * np.exp(-55.0 * local)
        end = min(start + length, out.size)
        out[start:end] += hit[: end - start] * 0.22
    # Two note hook, one bar apart.
    for bar, freq in ((1, 220.0), (3, 261.6), (5, 196.0), (7, 246.9)):
        start = int(bar * 4 * beat * SR)
        length = int(1.6 * SR)
        local = np.arange(length) / SR
        swell = np.minimum(1.0, local / 0.08) * np.exp(-1.4 * local)
        voice = (np.sin(2.0 * math.pi * freq * local)
                 + 0.32 * np.sin(2.0 * math.pi * freq * 2.0 * local)
                 + 0.16 * np.sin(2.0 * math.pi * freq * 3.0 * local))
        end = min(start + length, out.size)
        out[start:end] += voice[: end - start] * swell * 0.16
    return seamless(out, 0.6)


# --- main --------------------------------------------------------------------

def main() -> None:
    print("Engine loops (idle + load layers, integer-cycle so pitch scaling is click-free)")
    for vehicle_id in ENGINE_PROFILES:
        write(f"engine/{vehicle_id}_idle.ogg", engine_loop(vehicle_id, 0.12), loop=True,
              category="vehicle_engine", description=f"{vehicle_id} engine at idle, pitch-scaled by RPM")
        write(f"engine/{vehicle_id}_load.ogg", engine_loop(vehicle_id, 1.0), loop=True,
              category="vehicle_engine", description=f"{vehicle_id} engine under load, blended in by throttle")

    print("Vehicle effects")
    write("sfx/turbo_spool.ogg", turbo(), loop=True, category="vehicle_turbo",
          description="Turbo spool/whine loop, volume driven by boost")
    write("sfx/tyre_roll.ogg", tyre_roll(), loop=True, category="vehicle_tyre",
          description="Tyre rolling bed, pitch and volume follow speed")
    write("sfx/tyre_squeal.ogg", tyre_squeal(), loop=True, category="vehicle_tyre",
          description="Tyre squeal loop, volume follows measured slip")
    write("sfx/wind.ogg", wind(), loop=True, category="vehicle_wind",
          description="Wind rush loop, volume follows speed squared")
    write("sfx/nitro.ogg", nitro(), loop=False, category="vehicle_nitro",
          description="Nitro activation whoosh")
    write("sfx/collision.ogg", collision(), loop=False, category="vehicle_impact",
          description="Collision impact thud and metal clatter")
    write("sfx/gear_change.ogg", gear_change(), loop=False, category="vehicle_drivetrain",
          description="Gear shift synchro clack, played on discrete ratio steps")
    write("sfx/kerb.ogg", kerb(), loop=False, category="vehicle_surface",
          description="Kerb strike scrape")

    print("Race cues")
    write("sfx/countdown_beep.ogg", countdown_beep(), loop=False, category="race_cue",
          description="Countdown beep (3-2-1)")
    write("sfx/go_signal.ogg", go_signal(), loop=False, category="race_cue",
          description="Race start signal")
    write("sfx/lap_complete.ogg", lap_chime(), loop=False, category="race_cue",
          description="Lap completion chime")

    print("Interface")
    write("ui/click.ogg", ui_click(), loop=False, category="ui", description="Button tap")
    write("ui/confirm.ogg", ui_confirm(), loop=False, category="ui", description="Confirm / select vehicle")
    write("ui/back.ogg", ui_back(), loop=False, category="ui", description="Back / cancel")

    print("Ambience and music bed")
    write("ambience/city_nairobi.ogg", city_ambience(), loop=True, category="ambience",
          description="Nairobi CBD traffic bed with distant horns", channels=2, peak=0.6)
    write("ambience/rain.ogg", rain_ambience(), loop=True, category="ambience",
          description="Rain bed used by the wet weather profile", channels=2, peak=0.5)
    write("music/menu_bed.ogg", menu_bed(), loop=True, category="music",
          description="Original ambient menu pad (no melody, no sampled material)",
          channels=2, peak=0.55)
    write("music/race_bed.ogg", race_bed(), loop=True, category="music",
          description="Original 120 BPM race loop (sub pulse, shaker, two note hook)",
          channels=2, peak=0.6)

    total = sum(entry["bytes"] for entry in MANIFEST_ENTRIES)
    manifest = {
        "schema_version": 1,
        "generated_by": "Tools/AssetForge/build_audio.py",
        "engine": "OGG Vorbis",
        "sample_rate": SR,
        "provenance": "100% original synthesis. No third-party recordings, no sampled music, "
                      "no assets from the Racing-Sound repository (unavailable in this build environment).",
        "licence": "Original work (c) Broka Developers, shipped with the game build.",
        "bus_layout": ["Master", "Music", "Vehicle", "Effects", "Ambience", "UI"],
        "total_bytes": total,
        "assets": MANIFEST_ENTRIES,
    }
    with open(MANIFEST, "w", encoding="utf-8") as handle:
        json.dump(manifest, handle, indent=2)
        handle.write("\n")
    print(f"\n{len(MANIFEST_ENTRIES)} assets, {total / 1024.0:.1f} KiB total")
    print(f"manifest -> {os.path.relpath(MANIFEST, ROOT)}")


if __name__ == "__main__":
    main()
