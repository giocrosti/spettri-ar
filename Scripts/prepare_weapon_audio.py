"""Prepare stereo WAV variants from the CC0 sources listed in Resources/LICENZE.md.

Usage: python Scripts/prepare_weapon_audio.py SOURCE_DIR FFMPEG
SOURCE_DIR contains the downloaded MP3 files named after their cues.
"""

import array
import math
import random
import subprocess
import sys
import wave
from pathlib import Path

RATE = 44100
OUTPUT = Path(__file__).resolve().parents[1] / "Resources" / "Audio"
# Duration, target peak, high-pass difference gain.
RECORDED = {
    "p9": (0.27, 0.74, 0.25),
    "m45": (0.37, 0.84, -0.15),
    "smg9": (0.19, 0.67, 0.28),
    "pdw57": (0.18, 0.71, 0.40),
    "ar556": (0.26, 0.83, 0.18),
    "ak762": (0.31, 0.87, -0.12),
    "emptyClick": (0.13, 0.26, 0.3),
    "reload": (0.52, 0.35, 0.1),
    "slide": (0.35, 0.40, 0.1),
    "casing": (0.15, 0.13, 0.2),
}
LASER = {
    "lx1": (0.17, 2900, 420, 0.64),
    "lxc": (0.34, 1850, 160, 0.79),
    "charging": (0.6, 220, 1300, 0.22),
}


def decode(path, ffmpeg):
    raw = subprocess.check_output(
        [ffmpeg, "-v", "error", "-i", str(path), "-f", "s16le", "-ac", "2",
         "-ar", str(RATE), "-"], stderr=subprocess.DEVNULL,
    )
    samples = array.array("h")
    samples.frombytes(raw)
    if sys.byteorder != "little":
        samples.byteswap()
    return [(samples[i] / 32768, samples[i + 1] / 32768) for i in range(0, len(samples), 2)]


def recorded_variants(source, ffmpeg, duration, level, brightness):
    data = decode(source, ffmpeg)
    peak = max(max(abs(l), abs(r)) for l, r in data)
    onset = next(i for i, (l, r) in enumerate(data) if max(abs(l), abs(r)) > peak * 0.12)
    start = max(0, onset - int(0.002 * RATE))
    count = int(duration * RATE)
    for variant, speed in enumerate((0.965, 1.0, 1.035), 1):
        result = []
        last_l, last_r = 0.0, 0.0
        eq = brightness + (variant - 2) * 0.10
        for i in range(count):
            cursor = start + i * speed
            j = int(cursor)
            if j + 1 < len(data):
                fraction = cursor - j
                l = data[j][0] * (1 - fraction) + data[j + 1][0] * fraction
                r = data[j][1] * (1 - fraction) + data[j + 1][1] * fraction
            else:
                l, r = 0.0, 0.0
            # Slight tonal differences in addition to the playback pitch shift.
            filtered_l = l + eq * (l - last_l)
            filtered_r = r + eq * (r - last_r)
            last_l, last_r = l, r
            envelope = min(1, i / 30, (count - i - 1) / (RATE * 0.025))
            result.append((filtered_l * envelope, filtered_r * envelope))
        yield result, level


def laser_variants(duration, start, end, level, charging):
    count = int(duration * RATE)
    for variant in range(3):
        rng = random.Random(1903 + variant)
        result = []
        for i in range(count):
            t = i / RATE
            phase = 2 * math.pi * (start * t + 0.5 * (end - start) * t * t / duration)
            phase *= 1 + (variant - 1) * 0.028
            envelope = min(1, t / 0.004, (count - i - 1) / (RATE * 0.035))
            envelope *= (t / duration) ** 0.6 if charging else math.exp(-t * 12)
            carrier = math.sin(phase + 0.23 * math.sin(phase * 0.13))
            harmonic = math.sin(phase * 1.47)
            noise = rng.uniform(-0.15, 0.15)
            l = (carrier * 0.72 + harmonic * 0.18 + noise) * envelope
            r = (carrier * 0.72 + math.sin(phase * 1.47 + 0.18) * 0.18 - noise) * envelope
            result.append((l, r))
        yield result, level


def save(name, samples, level):
    peak = max(max(abs(l), abs(r)) for l, r in samples)
    frames = array.array("h")
    for left, right in samples:
        frames.extend((round(left / peak * level * 32767), round(right / peak * level * 32767)))
    if sys.byteorder != "little":
        frames.byteswap()
    with wave.open(str(OUTPUT / name), "wb") as file:
        file.setnchannels(2)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(frames.tobytes())


def main(source_dir, ffmpeg):
    for cue, profile in RECORDED.items():
        variants = recorded_variants(source_dir / f"{cue}.mp3", ffmpeg, *profile)
        for index, (samples, level) in enumerate(variants, 1):
            save(f"{cue}_{index}.wav", samples, level)
    for cue, profile in LASER.items():
        for index, (samples, level) in enumerate(laser_variants(*profile, cue == "charging"), 1):
            save(f"{cue}_{index}.wav", samples, level)


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2])
