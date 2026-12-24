#!/usr/bin/env python3
"""Generate the two SensorGlove notification sounds (44.1 kHz, 16-bit, mono PCM WAV).

Deterministic: no randomness, and floats are added with plain loops (the built-in
sum() changed its float algorithm in Python 3.12).

  python3 tools/gen_sounds.py           write both files
  python3 tools/gen_sounds.py --check   regenerate in memory, verify committed files
                                        (same format and length, samples within 1)
"""
import argparse
import io
import math
import struct
import sys
import wave
from pathlib import Path

RATE = 44100
FULL_SCALE = 32767
MAX_SECONDS = 30.0
OUT_DIR = Path(__file__).resolve().parent.parent / "ios" / "SensorGlove" / "Resources" / "Sounds"


def tone(freq, t, harmonics):
    value = 0.0
    for multiple, amplitude in harmonics:
        value += amplitude * math.sin(2.0 * math.pi * freq * multiple * t)
    return value


def message_samples():
    """1.2 s chime: 880 Hz, then 1320 Hz; 20 ms attack and exponential decay."""
    harmonics = ((1, 1.0), (2, 0.30), (3, 0.12))
    total = int(RATE * 1.2)
    attack = int(RATE * 0.020)
    release = int(RATE * 0.020)
    out = [0.0] * total
    # (first frame, frame count, frequency, decay time constant in seconds)
    notes = ((0, int(RATE * 0.60), 880.0, 0.18),
             (int(RATE * 0.35), total - int(RATE * 0.35), 1320.0, 0.25))
    for start, length, freq, tau in notes:
        for i in range(length):
            t = i / RATE
            envelope = math.exp(-t / tau)
            if i < attack:
                envelope *= i / attack
            if i >= length - release:
                envelope *= (length - 1 - i) / release
            out[start + i] += envelope * tone(freq, t, harmonics)
    return out


def emergency_samples():
    """10.0 s of 960/720 Hz alternating every 0.25 s, 5 ms ramps on each segment."""
    harmonics = ((1, 1.0), (2, 0.35), (3, 0.30), (5, 0.12))
    segment = RATE // 4
    ramp = int(RATE * 0.005)
    out = []
    for n in range(40):
        freq = 960.0 if n % 2 == 0 else 720.0
        for i in range(segment):
            envelope = 1.0
            if i < ramp:
                envelope = i / ramp
            elif i >= segment - ramp:
                envelope = (segment - 1 - i) / ramp
            out.append(envelope * tone(freq, i / RATE, harmonics))
    return out


def wav_bytes(samples, peak_dbfs):
    """Scale so the loudest sample is at peak_dbfs, and pack as a WAV file."""
    gain = FULL_SCALE * 10.0 ** (peak_dbfs / 20.0) / max(abs(s) for s in samples)
    pcm = struct.pack("<%dh" % len(samples), *[int(round(s * gain)) for s in samples])
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as writer:
        writer.setnchannels(1)
        writer.setsampwidth(2)
        writer.setframerate(RATE)
        writer.writeframes(pcm)
    return buffer.getvalue()


# name, generator, target peak, allowed peak range (dBFS), expected duration (s)
SOUNDS = (
    ("glove_message.wav", message_samples, -6.0, (-6.5, -5.5), 1.2),
    ("glove_emergency.wav", emergency_samples, -0.5, (-1.0, 0.0), 10.0),
)


def inspect(data, peak_range, expected_seconds):
    """Return (summary, list of broken limits) for the bytes of a WAV file."""
    with wave.open(io.BytesIO(data), "rb") as reader:
        rate = reader.getframerate()
        width = reader.getsampwidth()
        channels = reader.getnchannels()
        frames = reader.getnframes()
        raw = reader.readframes(frames)
    problems = []
    if (rate, width, channels) != (RATE, 2, 1):
        problems.append("format is not %d Hz, 16-bit, mono" % RATE)
        return "rate=%d width=%d channels=%d" % (rate, width, channels), problems
    values = struct.unpack("<%dh" % (len(raw) // 2), raw)
    seconds = frames / rate
    peak = max((abs(v) for v in values), default=0)
    peak_dbfs = 20.0 * math.log10(peak / FULL_SCALE) if peak else float("-inf")
    clipped = 0
    for v in values:
        if v >= FULL_SCALE or v <= -FULL_SCALE:
            clipped += 1
    if seconds >= MAX_SECONDS:
        problems.append("duration is not under %.0f s" % MAX_SECONDS)
    if abs(seconds - expected_seconds) > 0.001:
        problems.append("duration is not %.1f s" % expected_seconds)
    if not peak_range[0] <= peak_dbfs <= peak_range[1]:
        problems.append("peak outside %.1f..%.1f dBFS" % peak_range)
    if clipped:
        problems.append("%d full-scale samples" % clipped)
    summary = "rate=%d width=%d channels=%d duration=%.3fs peak=%.2fdBFS full_scale=%d bytes=%d" % (
        rate, width, channels, seconds, peak_dbfs, clipped, len(data))
    return summary, problems


def compare(committed, fresh):
    """Problems if the files differ in header, length, or any sample by more than 1.

    The tolerance is for math.sin/exp differences between platform maths libraries.
    """
    def read(data):
        with wave.open(io.BytesIO(data), "rb") as reader:
            params = reader.getparams()
            raw = reader.readframes(params.nframes)
        return params, struct.unpack("<%dh" % (len(raw) // 2), raw)

    fresh_params, fresh_values = read(fresh)
    params, values = read(committed)
    # The wave module writes a 44-byte header; it and the file size must match exactly.
    if (params != fresh_params or committed[:44] != fresh[:44]
            or len(committed) != len(fresh) or len(values) != len(fresh_values)):
        return ["format or frame count differs from generator output"]
    off = 0
    for a, b in zip(values, fresh_values):
        if abs(a - b) > 1:
            off += 1
    return ["%d samples differ from generator output by more than 1" % off] if off else []


def main():
    parser = argparse.ArgumentParser(description="Generate SensorGlove alert sounds.")
    parser.add_argument("--check", action="store_true",
                        help="verify the committed files instead of writing them")
    args = parser.parse_args()

    failed = False
    if not args.check:
        OUT_DIR.mkdir(parents=True, exist_ok=True)
    for name, generate, target, peak_range, seconds in SOUNDS:
        path = OUT_DIR / name
        fresh = wav_bytes(generate(), target)
        if not args.check:
            path.write_bytes(fresh)
        if not path.is_file():
            print("FAIL %s: missing" % name)
            failed = True
            continue
        committed = path.read_bytes()
        try:
            summary, problems = inspect(committed, peak_range, seconds)
            problems += compare(committed, fresh)
        except (wave.Error, EOFError, struct.error) as error:
            summary, problems = "unreadable", [str(error) or "truncated file"]
        status = "FAIL" if problems else "OK"
        print("%s %s: %s%s" % (status, name, summary,
                               "".join("; " + p for p in problems)))
        failed = failed or bool(problems)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
