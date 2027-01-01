"""Draws icon.ico: a flat one-colour router with Wi-Fi arcs, no background plate. Run: python dev/icon.py"""
import math, pathlib, struct, zlib
COLOR, WHITE = (0x1E, 0x88, 0xE5), (255, 255, 255)
def shapes(size):
    """Coordinates on a 32-unit grid; small sizes get thicker strokes and one light so they stay readable."""
    small = size <= 20
    w = 4 if small else 3
    return dict(w=w, radii=(6, 13) if small else (5.5, 11.5), cy=17.5, y0=20, y1=30, r=3, lights=[(25, 25, 2)] if small else [(25, 25, 1.5), (20, 25, 1.5)])
def pixel(x, y, g):
    for lx, ly, lr in g["lights"]:
        if math.hypot(x - lx, y - ly) <= lr: return WHITE
    dx, dy = max(1 + g["r"] - x, x - (31 - g["r"]), 0), max(g["y0"] + g["r"] - y, y - (g["y1"] - g["r"]), 0)
    if math.hypot(dx, dy) <= g["r"]: return COLOR
    px, py = x - 16, g["cy"] - y
    for R in g["radii"]:
        a = max(-48, min(48, math.degrees(math.atan2(px, py))))  # arcs open 96 degrees upwards, with round ends
        if math.hypot(px - R * math.sin(math.radians(a)), py - R * math.cos(math.radians(a))) <= g["w"] / 2: return COLOR
def png(size, n=6):
    g, rows = shapes(size), b""
    for y in range(size):
        rows += b"\0"
        for x in range(size):
            hit = [c for i in range(n) for j in range(n) if (c := pixel((x + (i + .5) / n) * 32 / size, (y + (j + .5) / n) * 32 / size, g))]
            k = len(hit)
            rows += bytes([*(sum(c[i] for c in hit) // k for i in range(3)), 255 * k // (n * n)]) if k else b"\0\0\0\0"
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")
sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
images = [png(s, 3 if s > 64 else 6) for s in sizes]
out, offset = struct.pack("<HHH", 0, 1, len(sizes)), 6 + 16 * len(sizes)
for s, im in zip(sizes, images):
    out += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(im), offset); offset += len(im)
pathlib.Path(__file__).parent.parent.joinpath("icon.ico").write_bytes(out + b"".join(images))
