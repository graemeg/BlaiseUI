#!/usr/bin/env python3
"""Writes the PNG decoder's fixtures: small pictures in the colour types and
layouts the decoder handles, every row filter, interlaced and not, IDAT split
across chunks, and stored, fixed and dynamic deflate blocks.  Beside each,
NAME.argb holds what DecodePng must return: each pixel premultiplied, as a
little-endian UInt32 (A shl 24 or R shl 16 or G shl 8 or B), computed here
from the source pixels rather than by decoding.

Run from this folder:  python3 make-fixtures.py"""
import struct, zlib

def chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)

def paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c

def filter_rows(rows, bpp, first_filter):
    out = bytearray()
    prev = bytes(len(rows[0])) if rows else b''
    for i, row in enumerate(rows):
        f = (first_filter + i) % 5
        out.append(f)
        for x, v in enumerate(row):
            a = row[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            pred = [0, a, b, (a + b) // 2, paeth(a, b, c)][f]
            out.append((v - pred) & 0xff)
        prev = row
    return out

ADAM7 = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)]

def encode(w, h, pixels, colour_type, depth, interlace=False, level=9, idat_size=None, trns=None, strategy=None):
    """pixels: rows of samples (tuples per pixel, each sample 0..2**depth-1)."""
    channels = {0: 1, 2: 3, 4: 2, 6: 4}[colour_type]
    bpp = max(1, channels * depth // 8)
    def row_bytes(row):
        out = bytearray()
        for px in row:
            for s in px:
                out += s.to_bytes(depth // 8, 'big')
        return bytes(out)
    raw = bytearray()
    if interlace:
        for sx, sy, dx, dy in ADAM7:
            rows = [row_bytes([pixels[y][x] for x in range(sx, w, dx)]) for y in range(sy, h, dy)]
            rows = [r for r in rows if r]
            if rows:
                raw += filter_rows(rows, bpp, sy)
    else:
        raw += filter_rows([row_bytes(r) for r in pixels], bpp, 0)
    if strategy is not None:
        c = zlib.compressobj(level, zlib.DEFLATED, 15, 9, strategy)
        data = c.compress(bytes(raw)) + c.flush()
    else:
        data = zlib.compress(bytes(raw), level)
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, depth, colour_type, 0, 0, 1 if interlace else 0))
    if trns is not None:
        png += chunk(b'tRNS', b''.join(v.to_bytes(2, 'big') for v in trns))
    step = idat_size or len(data) or 1
    for i in range(0, max(len(data), 1), step):
        png += chunk(b'IDAT', data[i:i + step])
    return png + chunk(b'IEND', b'')

def muldiv255(x, y):
    t = x * y + 128
    return (t + (t >> 8)) >> 8

def expected(pixels, colour_type, depth, trns=None):
    out = bytearray()
    for row in pixels:
        for px in row:
            hi = [s >> 8 if depth == 16 else s for s in px]
            if colour_type == 6:
                r, g, b, a = hi
            elif colour_type == 2:
                r, g, b = hi
                a = 0 if trns is not None and tuple(px) == tuple(trns) else 255
            elif colour_type == 4:
                r = g = b = hi[0]
                a = hi[1]
            else:
                r = g = b = hi[0]
                a = 255
            v = (a << 24) | (muldiv255(r, a) << 16) | (muldiv255(g, a) << 8) | muldiv255(b, a)
            out += struct.pack('<I', v)
    return bytes(out)

def picture(w, h, channels, depth=8, period=None):
    """Gradients and noise, so every filter has work to do; with a period,
    rows repeat, which makes long back-references."""
    top = (1 << depth) - 1
    seed = 12345
    rows = []
    for y in range(h):
        yy = y % period if period else y
        row = []
        for x in range(w):
            seed = (seed * 1103515245 + 12345) & 0x7fffffff
            noise = (seed >> 16) % 23 if not period else (x * 7 + yy * 13) % 23
            px = [(x * 37 + yy * 11 + noise) % (top + 1), (x * 5 + yy * 29) % (top + 1),
                  (x * yy + noise * 3) % (top + 1)][:channels]
            if channels == 2:
                px = [px[0], (x * 41 + yy * 17) % (top + 1)]
            if channels == 4:
                # Opaque, clear and in-between alphas.
                px.append([top, 0, top // 2, (x * 13 + yy) % (top + 1)][(x + yy) % 4])
            row.append(tuple(px))
        rows.append(row)
    return rows

def write(name, w, h, pixels, colour_type, depth, **kw):
    open(name + '.png', 'wb').write(encode(w, h, pixels, colour_type, depth, **kw))
    open(name + '.argb', 'wb').write(expected(pixels, colour_type, depth, kw.get('trns')))

W, H = 37, 23
write('rgba8', W, H, picture(W, H, 4), 6, 8)
write('rgb8', W, H, picture(W, H, 3), 2, 8, level=6)
rgb = picture(W, H, 3)
write('rgb8-trns', W, H, rgb, 2, 8, trns=rgb[5][7])
write('rgba8-interlaced', W, H, picture(W, H, 4), 6, 8, interlace=True)
write('rgb8-interlaced', W, H, picture(W, H, 3), 2, 8, interlace=True)
write('rgb8-split-idat', W, H, picture(W, H, 3), 2, 8, level=1, idat_size=64)
write('rgba8-stored', W, H, picture(W, H, 4), 6, 8, level=0)
write('rgba8-fixed', W, H, picture(W, H, 4), 6, 8, strategy=zlib.Z_FIXED)
write('rgba16', W, H, picture(W, H, 4, 16), 6, 16)
write('greyalpha8', W, H, picture(W, H, 2), 4, 8)
# Rows of 2400 bytes that repeat every five rows, as the filters do: matches far back.
write('rgba8-far', 600, 40, picture(600, 40, 4, period=5), 6, 8)
