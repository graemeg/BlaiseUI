#!/usr/bin/env python3
"""Writes the BMP decoder's fixtures: small pictures in each header version,
depth and compression the decoder reads (1, 4 and 8 bits with a palette,
16 bits as 5-5-5 and through bit fields, 24 bits, 32 bits with and without
an alpha mask, RLE8 and RLE4 with runs, absolute runs, deltas and line
ends), bottom-up and top-down, and rows of every padding.  Beside each,
NAME.argb holds what DecodeBmp must return: each pixel premultiplied, as a
little-endian UInt32 (A shl 24 or R shl 16 or G shl 8 or B), computed here
from the source pixels rather than by decoding.

Run from this folder:  python3 make-fixtures.py"""
import struct

def muldiv255(x, y):
    t = x * y + 128
    return (t + (t >> 8)) >> 8

def write_argb(name, w, h, pixels):
    """pixels[y][x] = (r, g, b, a), top row first."""
    out = bytearray()
    for y in range(h):
        for x in range(w):
            r, g, b, a = pixels[y][x]
            out += struct.pack('<I', (a << 24) | (muldiv255(r, a) << 16) | (muldiv255(g, a) << 8) | muldiv255(b, a))
    open(name + '.argb', 'wb').write(out)

def pad(row):
    while len(row) % 4:
        row.append(0)
    return row

def info_header(size, w, h, bpp, compression, image_size, colours=0, masks=None):
    hdr = struct.pack('<IiiHHIIiiII', size, w, h, 1, bpp, compression, image_size, 2835, 2835, colours, 0)
    if size >= 52:
        hdr += struct.pack('<III', *masks[:3])
    if size >= 56:
        hdr += struct.pack('<I', masks[3])
    if size >= 108:
        hdr += b'sRGB'[::-1] + bytes(36) + bytes(12)  # colour space, endpoints, gamma
    if size >= 124:
        hdr += struct.pack('<IIII', 4, 0, 0, 0)       # intent, profile data, size, reserved
    assert len(hdr) == size, (len(hdr), size)
    return hdr

def write_bmp(name, header, palette, data):
    offset = 14 + len(header) + len(palette)
    open(name + '.bmp', 'wb').write(b'BM' + struct.pack('<IHHI', offset + len(data), 0, 0, offset) + header + palette + data)

def colour(x, y, salt=0):
    return ((x * 37 + y * 11 + salt) & 0xff, (x * 5 + y * 53 + salt * 3) & 0xff, (x * 91 + y * 7 + salt * 7) & 0xff)

def rows_bottom_up(h, make_row, top_down):
    order = range(h) if top_down else range(h - 1, -1, -1)
    data = bytearray()
    for y in order:
        data += pad(make_row(y))
    return data

# 24 bits, bottom-up and top-down; width 7 pads each row by 3 bytes.
for name, top_down in (('bgr24', False), ('bgr24-topdown', True)):
    w, h = 7, 5
    px = [[colour(x, y) + (255,) for x in range(w)] for y in range(h)]
    data = rows_bottom_up(h, lambda y: bytearray(b for x in range(w) for b in (px[y][x][2], px[y][x][1], px[y][x][0])), top_down)
    write_bmp(name, info_header(40, w, -h if top_down else h, 24, 0, len(data)), b'', data)
    write_argb(name, w, h, px)

# Palettes: 8 bits (20 colours used), 4 bits (width 9), 1 bit (width 13).
for name, bpp, w, h, used in (('pal8', 8, 6, 4, 20), ('pal4', 4, 9, 3, 16), ('pal1', 1, 13, 3, 2)):
    pal = [colour(i, 0, 99) for i in range(used)]
    idx = [[(x * 3 + y * 5) % used for x in range(w)] for y in range(h)]
    def row(y):
        bits = bytearray()
        acc, n = 0, 0
        for x in range(w):
            acc = (acc << bpp) | idx[y][x]
            n += bpp
            if n == 8:
                bits.append(acc); acc, n = 0, 0
        if n:
            bits.append(acc << (8 - n))
        return bits
    data = rows_bottom_up(h, row, False)
    palette = b''.join(bytes((b, g, r, 0)) for r, g, b in pal)
    write_bmp(name, info_header(40, w, h, bpp, 0, len(data), used if bpp == 8 else 0), palette, data)
    write_argb(name, w, h, [[pal[idx[y][x]] + (255,) for x in range(w)] for y in range(h)])

# A channel of n bits scales to 8 rounded to the nearest: v * 255 / (2**n - 1).
def five(v):
    return (v * 255 + 15) // 31

def six(v):
    return (v * 255 + 31) // 63

# 16 bits: 5-5-5 with no masks, and 5-6-5 through bit fields (V3 header).
w, h = 5, 3
src = [[(((x * 7 + y) & 31), ((x * 13 + y * 3) & 63), ((x + y * 9) & 31)) for x in range(w)] for y in range(h)]
data = rows_bottom_up(h, lambda y: bytearray(b''.join(struct.pack('<H', (r << 10) | ((g >> 1) << 5) | b) for r, g, b in src[y])), False)
write_bmp('rgb555', info_header(40, w, h, 16, 0, len(data)), b'', data)
write_argb('rgb555', w, h, [[(five(r), five(g >> 1), five(b), 255) for r, g, b in src[y]] for y in range(h)])
data = rows_bottom_up(h, lambda y: bytearray(b''.join(struct.pack('<H', (r << 11) | (g << 5) | b) for r, g, b in src[y])), False)
write_bmp('rgb565', info_header(56, w, h, 16, 3, len(data), masks=(0xF800, 0x07E0, 0x001F, 0)), b'', data)
write_argb('rgb565', w, h, [[(five(r), six(g), five(b), 255) for r, g, b in src[y]] for y in range(h)])

# 32 bits: BI_RGB with junk in the fourth byte (opaque), and a V5 header
# with an alpha mask (translucent pixels, premultiplied).
w, h = 4, 3
px = [[colour(x, y, 5) for x in range(w)] for y in range(h)]
data = rows_bottom_up(h, lambda y: bytearray(b for x in range(w) for b in (px[y][x][2], px[y][x][1], px[y][x][0], 0x5A)), False)
write_bmp('bgrx32', info_header(40, w, h, 32, 0, len(data)), b'', data)
write_argb('bgrx32', w, h, [[p + (255,) for p in row] for row in px])
alpha = [[(x * 80 + y * 40) & 0xff for x in range(w)] for y in range(h)]
data = rows_bottom_up(h, lambda y: bytearray(b for x in range(w) for b in (px[y][x][2], px[y][x][1], px[y][x][0], alpha[y][x])), False)
write_bmp('argb32', info_header(124, w, h, 32, 3, len(data), masks=(0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000)), b'', data)
write_argb('argb32', w, h, [[px[y][x] + (alpha[y][x],) for x in range(w)] for y in range(h)])

# The OS/2 core header (12 bytes, 3-byte palette entries), 8 bits.
w, h = 3, 2
pal = [colour(i, 1, 42) for i in range(256)]
idx = [[(x * 50 + y * 7) & 0xff for x in range(w)] for y in range(h)]
data = rows_bottom_up(h, lambda y: bytearray(idx[y]), False)
hdr = struct.pack('<IHHHH', 12, w, h, 1, 8)
write_bmp('core8', hdr, b''.join(bytes((b, g, r)) for r, g, b in pal), data)
write_argb('core8', w, h, [[pal[i] + (255,) for i in row] for row in idx])

# RLE8 and RLE4 (bottom-up).  Pixels the stream skips (a delta, an early
# line end, the end of the picture) are transparent, as browsers show them
# (macOS ImageIO paints them in palette entry 0).
def rle_picture(w, h, ops):
    """ops: list of ('run', n, i) / ('abs', [i...]) (at least 3: a 0 then 1 or 2 is a mark) / ('eol',) / ('delta', dx, dy) / ('eof',)
    applied from the bottom-left; returns index rows top first (None = skipped)."""
    grid = [[None] * w for _ in range(h)]
    x, y = 0, h - 1
    for op in ops:
        if op[0] == 'run':
            for k in range(op[1]):
                grid[y][x] = op[2] if not isinstance(op[2], tuple) else op[2][k % 2]; x += 1
        elif op[0] == 'abs':
            for i in op[1]:
                grid[y][x] = i; x += 1
        elif op[0] == 'eol':
            x, y = 0, y - 1
        elif op[0] == 'delta':
            x, y = x + op[1], y - op[2]
    return grid

w, h = 8, 4
ops8 = [('run', 5, 3), ('abs', [7, 8, 9]), ('eol',),
        ('abs', [1, 2, 3, 4]), ('delta', 2, 1), ('run', 2, 5), ('eol',),
        ('run', 8, 6), ('eof',)]
stream = bytearray()
for op in ops8:
    if op[0] == 'run': stream += bytes((op[1], op[2]))
    elif op[0] == 'abs':
        stream += bytes((0, len(op[1]))) + bytes(op[1])
        if len(op[1]) % 2: stream.append(0)
    elif op[0] == 'eol': stream += b'\x00\x00'
    elif op[0] == 'delta': stream += bytes((0, 2, op[1], op[2]))
    elif op[0] == 'eof': stream += b'\x00\x01'
pal = [colour(i, 2, 17) for i in range(10)]
grid = rle_picture(w, h, ops8)
write_bmp('rle8', info_header(40, w, h, 8, 1, len(stream), 10), b''.join(bytes((b, g, r, 0)) for r, g, b in pal), stream)
write_argb('rle8', w, h, [[(pal[i] + (255,)) if i is not None else (0, 0, 0, 0) for i in row] for row in grid])

w, h = 7, 3
ops4 = [('run', 4, (1, 2)), ('abs', [3, 4, 5]), ('eol',),
        ('abs', [5, 6, 7]), ('run', 3, (8, 8)), ('eol',),
        ('delta', 1, 0), ('run', 4, (9, 10)), ('eof',)]
stream = bytearray()
for op in ops4:
    if op[0] == 'run': stream += bytes((op[1], (op[2][0] << 4) | op[2][1]))
    elif op[0] == 'abs':
        n = len(op[1]); vals = op[1] + [0] * (n % 2)
        packed = bytes((vals[k] << 4) | vals[k + 1] for k in range(0, len(vals), 2))
        stream += bytes((0, n)) + packed
        if len(packed) % 2: stream.append(0)
    elif op[0] == 'eol': stream += b'\x00\x00'
    elif op[0] == 'delta': stream += bytes((0, 2, op[1], op[2]))
    elif op[0] == 'eof': stream += b'\x00\x01'
pal = [colour(i, 3, 23) for i in range(16)]
grid = rle_picture(w, h, ops4)
write_bmp('rle4', info_header(40, w, h, 4, 2, len(stream), 16), b''.join(bytes((b, g, r, 0)) for r, g, b in pal), stream)
write_argb('rle4', w, h, [[(pal[i] + (255,)) if i is not None else (0, 0, 0, 0) for i in row] for row in grid])
