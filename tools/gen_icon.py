#!/usr/bin/env python3
"""Generate the SensorGlove app icon and asset catalog (stdlib only, deterministic).

  python3 tools/gen_icon.py           write the asset catalog
  python3 tools/gen_icon.py --check   regenerate in memory and verify the committed files

The icon is a 1024x1024 opaque RGB PNG (no alpha): a diagonal brand-indigo
gradient (#4F46E5 -> #818CF8) with a white open-hand (glove) glyph.
"""
import argparse
import json
import math
import struct
import sys
import zlib
from pathlib import Path

SIZE = 1024
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
TOP_LEFT = (0x4F, 0x46, 0xE5)
BOTTOM_RIGHT = (0x81, 0x8C, 0xF8)
WHITE = (255, 255, 255)

ASSETS = Path(__file__).resolve().parent.parent / "ios" / "SensorGlove" / "Resources" / "Assets.xcassets"
ICON = ASSETS / "AppIcon.appiconset" / "icon-1024.png"

# The glyph is a union of capsules: (x0, y0, x1, y1, radius).
CAPSULES = (
    (372, 330, 372, 600, 52),  # index
    (490, 250, 490, 600, 52),  # middle
    (608, 285, 608, 600, 52),  # ring
    (722, 385, 722, 620, 48),  # little
    (390, 690, 275, 525, 56),  # thumb
)
# Palm: a rounded rectangle (left, top, right, bottom, corner radius).
PALM = (320, 515, 770, 815, 130)
# Wrist cuff, separated from the palm by a gap.
CUFF = (360, 848, 730, 904, 28)


def capsule_distance(px, py, x0, y0, x1, y1, radius):
    dx, dy = x1 - x0, y1 - y0
    t = ((px - x0) * dx + (py - y0) * dy) / float(dx * dx + dy * dy)
    t = min(1.0, max(0.0, t))
    ex, ey = px - (x0 + t * dx), py - (y0 + t * dy)
    return math.sqrt(ex * ex + ey * ey) - radius


def rounded_rect_distance(px, py, left, top, right, bottom, radius):
    qx = abs(px - (left + right) / 2.0) - ((right - left) / 2.0 - radius)
    qy = abs(py - (top + bottom) / 2.0) - ((bottom - top) / 2.0 - radius)
    ox, oy = max(qx, 0.0), max(qy, 0.0)
    return math.sqrt(ox * ox + oy * oy) + min(max(qx, qy), 0.0) - radius


def glyph_distance(px, py):
    d = min(rounded_rect_distance(px, py, *PALM), rounded_rect_distance(px, py, *CUFF))
    for capsule in CAPSULES:
        d = min(d, capsule_distance(px, py, *capsule))
    return d


def pixel_rows():
    """Return the raw PNG scanlines (filter byte 0 + RGB) for the icon."""
    span = 2 * (SIZE - 1)
    gradient = [
        tuple(TOP_LEFT[c] + ((BOTTOM_RIGHT[c] - TOP_LEFT[c]) * s + span // 2) // span for c in range(3))
        for s in range(span + 1)
    ]
    raw = bytearray()
    for y in range(SIZE):
        raw.append(0)
        for x in range(SIZE):
            colour = gradient[x + y]
            # Bounding box of the glyph; everything outside is pure background.
            if 200 <= x <= 800 and 180 <= y <= 920:
                cover = 0.5 - glyph_distance(x + 0.5, y + 0.5)
                if cover >= 1.0:
                    colour = WHITE
                elif cover > 0.0:
                    colour = tuple(int(colour[c] + (WHITE[c] - colour[c]) * cover + 0.5) for c in range(3))
            raw.extend(colour)
    return bytes(raw)


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def png_bytes():
    header = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)  # 8-bit, colour type 2 = RGB
    return PNG_MAGIC + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(pixel_rows(), 9)) + chunk(b"IEND", b"")


def decode(data):
    """Return (IHDR, raw scanlines) of a PNG."""
    if data[:8] != PNG_MAGIC:
        raise ValueError("not a PNG")
    offset, header, idat = 8, None, b""
    while offset < len(data):
        (length,) = struct.unpack(">I", data[offset:offset + 4])
        kind = data[offset + 4:offset + 8]
        body = data[offset + 8:offset + 8 + length]
        if kind == b"IHDR":
            header = body
        elif kind == b"IDAT":
            idat += body
        offset += 12 + length
    return header, zlib.decompress(idat)


def json_text(obj):
    return json.dumps(obj, indent=2) + "\n"


def colour_entry(rgb, dark=False):
    entry = {
        "color": {
            "color-space": "srgb",
            "components": {
                "alpha": "1.000",
                "red": "0x%02X" % rgb[0],
                "green": "0x%02X" % rgb[1],
                "blue": "0x%02X" % rgb[2],
            },
        },
        "idiom": "universal",
    }
    if dark:
        entry["appearances"] = [{"appearance": "luminosity", "value": "dark"}]
    return entry


def json_files():
    info = {"author": "xcode", "version": 1}
    return {
        ASSETS / "Contents.json": json_text({"info": info}),
        ASSETS / "AppIcon.appiconset" / "Contents.json": json_text({
            "images": [{"filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
            "info": info,
        }),
        ASSETS / "AccentColor.colorset" / "Contents.json": json_text({
            "colors": [colour_entry(TOP_LEFT), colour_entry(BOTTOM_RIGHT, dark=True)],
            "info": info,
        }),
    }


def check():
    problems = []
    for path, text in json_files().items():
        if not path.is_file() or path.read_text(encoding="utf-8") != text:
            problems.append("differs or missing: %s" % path)
    if not ICON.is_file():
        problems.append("missing: %s" % ICON)
    else:
        committed = ICON.read_bytes()
        width, height, depth, colour_type = struct.unpack(">IIBB", committed[16:26])
        if committed[:8] != PNG_MAGIC or (width, height, depth, colour_type) != (SIZE, SIZE, 8, 2):
            problems.append("bad PNG header: %s" % ICON)
        else:
            expected = png_bytes()
            # Compressed bytes can differ between zlib builds, so fall back to comparing pixels.
            if committed != expected and decode(committed) != decode(expected):
                problems.append("pixels differ: %s" % ICON)
    for problem in problems:
        print(problem, file=sys.stderr)
    if not problems:
        print("icon assets OK")
    return 1 if problems else 0


def write():
    for path, text in json_files().items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8", newline="\n")
    ICON.write_bytes(png_bytes())
    print("wrote %s" % ASSETS)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="verify committed files without writing")
    args = parser.parse_args()
    if args.check:
        return check()
    write()
    return 0


if __name__ == "__main__":
    sys.exit(main())
