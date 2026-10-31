#!/usr/bin/env python3
# Blaise Canvas UI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
"""Build text/src/test/resources/fonts/cff-test.otf, a small CFF-flavoured
OpenType font made from Noto Sans Regular glyphs, for the CFF reader tests.

Glyph 'O' draws through a local subroutine and 'B' through a global one;
'A' carries stem hints and a hintmask.  Requires fontTools.
Usage: tools/make_cff_test_font.py <NotoSans-Regular.ttf> <output.otf>"""
import sys
from fontTools.ttLib import TTFont
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.cffLib import SubrsIndex, GlobalSubrsIndex
from fontTools.misc.psCharStrings import T2CharString

src = TTFont(sys.argv[1])
names = ['.notdef', 'space', 'A', 'B', 'O', 'a', 'g']
cmap = {0x20: 'space', 0x41: 'A', 0x42: 'B', 0x4F: 'O', 0x61: 'a', 0x67: 'g'}
gs = src.getGlyphSet()
widths = {n: src['hmtx'][n][0] for n in names}
charstrings = {}
for n in names:
    pen = T2CharStringPen(widths[n], gs)
    gs[n].draw(pen)
    charstrings[n] = pen.getCharString()

fb = FontBuilder(src['head'].unitsPerEm, isTTF=False)
fb.setupGlyphOrder(names)
fb.setupCharacterMap(cmap)
fb.setupCFF('CuiCffTest-Regular', {'FullName': 'Cui CFF Test'}, charstrings, {})
fb.setupHorizontalMetrics({n: (widths[n], 0) for n in names})
fb.setupHorizontalHeader(ascent=src['hhea'].ascent, descent=src['hhea'].descent)
fb.setupNameTable({'familyName': 'Cui CFF Test', 'styleName': 'Regular'})
fb.setupOS2(sTypoAscender=src['OS/2'].sTypoAscender, usWinAscent=src['OS/2'].usWinAscent,
            usWinDescent=src['OS/2'].usWinDescent)
fb.setupPost()

cff = fb.font['CFF '].cff
top = cff.topDictIndex[0]
cs = top.CharStrings
priv = top.Private

def body(name):
    cs[name].decompile()
    prog = list(cs[name].program)
    width = prog[0]
    rest = prog[1:]
    assert rest[-1] == 'endchar'
    return width, rest[:-1]

# 'O' through a local subroutine (bias 107 for fewer than 1240 subrs).
w, ops = body('O')
local = SubrsIndex()
local.append(T2CharString(program=ops + ['return']))
priv.Subrs = local
cs['O'].program = [w, 0 - 107, 'callsubr', 'endchar']
# 'B' through a global subroutine.
w, ops = body('B')
gsubrs = cff.GlobalSubrs
gsubrs.append(T2CharString(program=ops + ['return']))
cs['B'].program = [w, 0 - 107, 'callgsubr', 'endchar']
# 'A' with stem hints and a hintmask before the outline.
w, ops = body('A')
cs['A'].program = [w, 0, 50, 600, 40, 'hstem', 'hintmask', bytes([0xC0])] + ops + ['endchar']
for n in names:
    cs[n].compile()
fb.font.save(sys.argv[2])
print('wrote', sys.argv[2])
