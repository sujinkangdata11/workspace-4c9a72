"""Build the app's geometric icon using only the Python standard library."""
from pathlib import Path
import math
import struct
import subprocess
import tempfile
import zlib

ROOT = Path(__file__).resolve().parent

def rounded(x, y, left, top, width, height, radius):
    dx = max(left + radius - x, 0, x - (left + width - radius))
    dy = max(top + radius - y, 0, y - (top + height - radius))
    return left <= x <= left + width and top <= y <= top + height and dx * dx + dy * dy <= radius * radius

def pixel(x, y):
    color = (0, 0, 0, 0)
    if rounded(x, y, 25, 25, 974, 974, 220): color = (43, 94, 78, 255)
    if rounded(x, y, 185, 172, 574, 598, 65): color = (123, 158, 133, 255)
    if rounded(x, y, 228, 215, 574, 598, 65): color = (192, 207, 180, 255)
    if rounded(x, y, 271, 258, 574, 598, 65): color = (249, 246, 235, 255)
    if 550 <= x <= 572 and 510 <= y <= 727: color = (43, 94, 78, 255)
    if ((x - 610) / 59) ** 2 + ((y - 659) / 24) ** 2 <= 1: color = (76, 126, 87, 255)
    for i in range(7):
        angle = i * 2 * math.pi / 7
        cx, cy = 560 + 76 * math.cos(angle), 497 + 76 * math.sin(angle)
        if ((x - cx) / 58) ** 2 + ((y - cy) / 58) ** 2 <= 1: color = (218, 141, 119, 255)
    if (x - 560) ** 2 + (y - 497) ** 2 <= 49 ** 2: color = (237, 199, 119, 255)
    return bytes(color)

def chunk(kind, data):
    return struct.pack('!I', len(data)) + kind + data + struct.pack('!I', zlib.crc32(kind + data) & 0xffffffff)

with tempfile.TemporaryDirectory(prefix='clipart-icon-') as temp:
    temp = Path(temp)
    raw = b''.join(b'\0' + b''.join(pixel(x, y) for x in range(1024)) for y in range(1024))
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('!2I5B', 1024, 1024, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b'')
    source = temp / 'icon.png'; source.write_bytes(png)
    iconset = temp / 'AppIcon.iconset'; iconset.mkdir()
    for size in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            name = f'icon_{size}x{size}' + ('@2x' if scale == 2 else '') + '.png'
            subprocess.run(['/usr/bin/sips', '-z', str(size * scale), str(size * scale), str(source), '--out', str(iconset / name)], check=True, stdout=subprocess.DEVNULL)
    records = []
    for code, name in [('icp4', 'icon_16x16.png'), ('icp5', 'icon_32x32.png'), ('ic07', 'icon_128x128.png'), ('ic08', 'icon_256x256.png'), ('ic09', 'icon_512x512.png'), ('ic10', 'icon_512x512@2x.png')]:
        data = (iconset / name).read_bytes()
        records.append(code.encode('ascii') + struct.pack('!I', len(data) + 8) + data)
    body = b''.join(records)
    (ROOT / 'AppIcon.icns').write_bytes(b'icns' + struct.pack('!I', len(body) + 8) + body)
print(ROOT / 'AppIcon.icns')
