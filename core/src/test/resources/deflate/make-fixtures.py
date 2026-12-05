#!/usr/bin/env python3
"""Writes the inflater's fixtures: one 70 KB stream (text, noise, long runs
and repeats far back, so the 32 KB window is used) as data.bin, and that
stream compressed by Python's zlib in each way zlib writes: stored, fixed and
dynamic blocks, Huffman codes only, runs only (distance-1 matches), and with
full flushes that leave empty stored blocks between the others.

Run from this folder:  python3 make-fixtures.py"""
import zlib

def data():
    out = bytearray()
    seed = 2024
    words = [b'block', b'inflate', b'huffman', b'window', b'distance', b'length', b'literal']
    while len(out) < 72000:
        seed = (seed * 1103515245 + 12345) & 0x7fffffff
        kind = (seed >> 16) % 5
        if kind == 0:
            out += words[(seed >> 8) % len(words)] + b' '
        elif kind == 1:
            for _ in range(40):
                seed = (seed * 1103515245 + 12345) & 0x7fffffff
                out.append((seed >> 16) & 0xff)
        elif kind == 2:
            out += bytes([(seed >> 4) & 0xff]) * (3 + (seed >> 20) % 300)
        elif kind == 3 and len(out) > 40000:
            start = len(out) - 32000 - (seed >> 24) % 700
            out += out[start:start + 200]
        else:
            out += bytes([1, 2, 3, 4]) * (2 + (seed >> 18) % 50)
    return bytes(out)

def compress(raw, level=9, strategy=zlib.Z_DEFAULT_STRATEGY, flushes=0):
    c = zlib.compressobj(level, zlib.DEFLATED, 15, 9, strategy)
    if not flushes:
        return c.compress(raw) + c.flush()
    out = b''
    step = len(raw) // (flushes + 1) + 1
    for i in range(0, len(raw), step):
        out += c.compress(raw[i:i + step]) + c.flush(zlib.Z_FULL_FLUSH)
    return out + c.flush()

raw = data()
open('data.bin', 'wb').write(raw)
open('stored.zlib', 'wb').write(compress(raw, 0))
open('fast.zlib', 'wb').write(compress(raw, 1))
open('best.zlib', 'wb').write(compress(raw, 9))
open('fixed.zlib', 'wb').write(compress(raw, 6, zlib.Z_FIXED))
open('huffman-only.zlib', 'wb').write(compress(raw, 6, zlib.Z_HUFFMAN_ONLY))
open('rle.zlib', 'wb').write(compress(raw, 6, zlib.Z_RLE))
open('flushed.zlib', 'wb').write(compress(raw, 6, flushes=5))
