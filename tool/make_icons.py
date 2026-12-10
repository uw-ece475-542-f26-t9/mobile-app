"""Draws the Hercules Fatigue Monitor emblem (a flexed bicep inside a laurel
wreath) and writes every app icon and the splash logo from it.

Needs rsvg-convert (brew install librsvg / apt install librsvg2-bin).
Run from the repo root:  python3 tool/make_icons.py
"""
import math
import os
import struct
import subprocess
import sys
import tempfile
import zlib

TEAL_DARK, TEAL = '#0B3C49', '#0F7C8C'

# The flexed arm (like the flexed-bicep emoji), in a 100 x 100 box: shoulder
# on the left, bicep on top, forearm up to the fist.
ARM = (
    'M8,64 C10,44 22,30 37,29 C50,28 58,38 59,50 L60,56 '
    'C59,48 60,40 62,34 C56,33 52,28 53,21 C54,12 62,7 71,7 '
    'C80,7 86,12 86,20 C86,27 82,32 78,34 C84,46 90,60 89,72 '
    'C88,84 79,91 67,91 C50,91 28,90 8,88 Z'
)
# Lines that shape the muscle: under the bicep, and the curled fingers.
ARM_LINES = [
    'M60,56 C57,63 50,67 41,67',
    'M54,19 C58,20 62,19 65,16',
    'M53,26 C57,28 61,27 64,24',
]


def laurel(cx, cy, r, gold):
    """Two laurel branches curving up either side, open at the top."""
    out = []
    for side in (-1, 1):
        # Angles in degrees from straight down, out to near the top.
        start, end, n = 18, 150, 9
        a0, a1 = math.radians(start), math.radians(end)
        def at(a, rr=r):
            return cx + side * rr * math.sin(a), cy + rr * math.cos(a)
        steps = 40
        pts = [at(a0 + (a1 - a0) * i / steps) for i in range(steps + 1)]
        d = 'M' + ' L'.join(f'{x:.1f},{y:.1f}' for x, y in pts)
        out.append(f'<path d="{d}" fill="none" stroke="{gold}" '
                   f'stroke-width="{r * 0.035:.1f}" stroke-linecap="round"/>')
        for i in range(n):
            t = (i + 0.6) / n
            a = a0 + (a1 - a0) * t
            size = r * (0.17 - 0.06 * t)
            x, y = at(a)
            # Tangent direction, pointing along the branch toward its tip.
            tang = math.degrees(math.atan2(-math.sin(a), side * math.cos(a)))
            for flip in (-1, 1):
                rot = tang + flip * 38 * side
                ox = x + math.cos(math.radians(rot)) * size * 0.55
                oy = y + math.sin(math.radians(rot)) * size * 0.55
                out.append(
                    f'<ellipse cx="{ox:.1f}" cy="{oy:.1f}" rx="{size * 0.62:.1f}" '
                    f'ry="{size * 0.24:.1f}" fill="{gold}" '
                    f'transform="rotate({rot:.1f} {ox:.1f} {oy:.1f})"/>')
        # A leaf at the tip.
        x, y = at(a1)
        tang = math.degrees(math.atan2(-math.sin(a1), side * math.cos(a1)))
        size = r * 0.12
        ox = x + math.cos(math.radians(tang)) * size * 0.5
        oy = y + math.sin(math.radians(tang)) * size * 0.5
        out.append(f'<ellipse cx="{ox:.1f}" cy="{oy:.1f}" rx="{size * 0.6:.1f}" '
                   f'ry="{size * 0.22:.1f}" fill="{gold}" '
                   f'transform="rotate({tang:.1f} {ox:.1f} {oy:.1f})"/>')
    return '\n'.join(out)


def emblem(scale=1.0):
    """The wreath and arm, centred in a 1024 box; scale < 1 shrinks it."""
    s = scale
    arm_size = 560 * s
    ax = 512 - arm_size * 0.50
    ay = 512 - arm_size * 0.52
    lines = ''.join(
        f'<path d="{d}" fill="none" stroke="#C8901C" stroke-width="2.2" '
        f'stroke-linecap="round"/>' for d in ARM_LINES)
    return f'''
  <g>{laurel(512, 512, 390 * s, 'url(#gold)')}</g>
  <g transform="translate({ax:.1f},{ay:.1f}) scale({arm_size / 100:.3f})">
    <path d="{ARM}" fill="url(#arm)" stroke="#C8901C" stroke-width="1.6"
          stroke-linejoin="round"/>
    {lines}
  </g>'''


DEFS = f'''
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="{TEAL_DARK}"/>
      <stop offset="1" stop-color="{TEAL}"/>
    </linearGradient>
    <linearGradient id="gold" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#FFE08A"/>
      <stop offset="1" stop-color="#E0A526"/>
    </linearGradient>
    <linearGradient id="arm" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#FFF8E6"/>
      <stop offset="1" stop-color="#F6D98E"/>
    </linearGradient>
  </defs>'''


def svg(background, scale):
    """background: 'square' (full bleed), 'circle', 'rounded' (with a
    margin, like macOS and web icons) or None (transparent)."""
    bg = {
        'square': '<rect width="1024" height="1024" fill="url(#bg)"/>',
        'circle': '<circle cx="512" cy="512" r="500" fill="url(#bg)"/>',
        'rounded': '<rect x="100" y="100" width="824" height="824" rx="185" '
                   'fill="url(#bg)"/>',
        None: '',
    }[background]
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" '
            f'width="1024" height="1024">{DEFS}\n  {bg}{emblem(scale)}\n</svg>\n')


def render(svg_text, size, path, opaque=False):
    os.makedirs(os.path.dirname(path) or '.', exist_ok=True)
    with tempfile.NamedTemporaryFile('w', suffix='.svg', delete=False) as f:
        f.write(svg_text)
    try:
        subprocess.run(['rsvg-convert', '-w', str(size), '-h', str(size),
                        '-o', path, f.name], check=True)
    finally:
        os.unlink(f.name)
    if opaque:
        drop_alpha(path)


def drop_alpha(path):
    """iOS app icons must not have an alpha channel: rewrite RGBA as RGB."""
    data = open(path, 'rb').read()
    chunks, pos = [], 8
    while pos < len(data):
        length, = struct.unpack('>I', data[pos:pos + 4])
        chunks.append((data[pos + 4:pos + 8], data[pos + 8:pos + 8 + length]))
        pos += 12 + length
    ihdr = chunks[0][1]
    w, h, depth, ctype = struct.unpack('>IIBB', ihdr[:10])
    if ctype == 2:
        return  # already RGB
    assert depth == 8 and ctype == 6, 'expected 8-bit RGBA'
    raw = zlib.decompress(b''.join(c for t, c in chunks if t == b'IDAT'))
    stride, bpp = w * 4, 4
    prev, rows, i = bytearray(stride), [], 0
    for _ in range(h):
        ftype, line = raw[i], bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if ftype == 1: line[x] = (line[x] + a) & 255
            elif ftype == 2: line[x] = (line[x] + b) & 255
            elif ftype == 3: line[x] = (line[x] + (a + b) // 2) & 255
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        rows.append(line)
        prev = line
    out = bytearray()
    for line in rows:
        out.append(0)
        for x in range(0, stride, 4):
            out += line[x:x + 3]
    def chunk(t, c):
        return struct.pack('>I', len(c)) + t + c + struct.pack(
            '>I', zlib.crc32(t + c) & 0xffffffff)
    png = (b'\x89PNG\r\n\x1a\n'
           + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
           + chunk(b'IDAT', zlib.compress(bytes(out), 9))
           + chunk(b'IEND', b''))
    open(path, 'wb').write(png)


def write_ico(svg_text, path, sizes=(16, 24, 32, 48, 64, 128, 256)):
    """A Windows .ico holding a PNG per size."""
    pngs = []
    with tempfile.TemporaryDirectory() as tmp:
        for s in sizes:
            p = os.path.join(tmp, f'{s}.png')
            render(svg_text, s, p)
            pngs.append(open(p, 'rb').read())
    header = struct.pack('<HHH', 0, 1, len(sizes))
    offset = 6 + 16 * len(sizes)
    entries, blobs = b'', b''
    for s, png in zip(sizes, pngs):
        entries += struct.pack('<BBBBHHII', s % 256, s % 256, 0, 0, 1, 32,
                               len(png), offset + len(blobs))
        blobs += png
    open(path, 'wb').write(header + entries + blobs)


def main():
    if len(sys.argv) > 1 and sys.argv[1] == '--preview':
        render(svg('rounded', 0.92), 512, sys.argv[2])
        return
    square, circle = svg('square', 0.86), svg('circle', 0.80)
    rounded, maskable = svg('rounded', 0.70), svg('square', 0.64)
    open('assets/branding/hercules_icon.svg', 'w').write(rounded)
    render(svg(None, 1.0), 512, 'assets/branding/emblem.png')

    render(rounded, 32, 'web/favicon.png')
    for s in (192, 512):
        render(rounded, s, f'web/icons/Icon-{s}.png')
        render(maskable, s, f'web/icons/Icon-maskable-{s}.png')

    for folder, s in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96),
                      ('xxhdpi', 144), ('xxxhdpi', 192)]:
        render(circle, s,
               f'android/app/src/main/res/mipmap-{folder}/ic_launcher.png')

    ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for name in os.listdir(ios):
        if name.startswith('Icon-App-') and name.endswith('.png'):
            pt, mult = name[len('Icon-App-'):-len('.png')].split('@')
            px = round(float(pt.split('x')[0]) * int(mult[:-1]))
            render(square, px, f'{ios}/{name}', opaque=True)

    mac = 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
    for s in (16, 32, 64, 128, 256, 512, 1024):
        render(rounded, s, f'{mac}/app_icon_{s}.png')

    write_ico(rounded, 'windows/runner/resources/app_icon.ico')
    print('Icons written.')


if __name__ == '__main__':
    main()
