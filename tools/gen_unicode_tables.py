#!/usr/bin/env python3
#
# Blaise Canvas UI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Generate core/src/main/pascal/cui.core.unicodedata.pas from the Unicode
# Character Database files in data/unicode.  A development-time tool: the
# generated unit is committed, so building the toolkit needs no Python.
#
#   python3 tools/gen_unicode_tables.py
#
# Each property becomes a table of non-overlapping ranges (start, end,
# value) sorted by start and looked up by binary search; adjacent ranges
# with the same value are merged.

import os
import re

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..'))
DATA = os.path.join(ROOT, 'data', 'unicode')
OUT = os.path.join(ROOT, 'core', 'src', 'main', 'pascal', 'cui.core.unicodedata.pas')

MAXCP = 0x10FFFF

# Long property-value names used in @missing lines.
LONG_NAMES = {'Left_To_Right': 'L', 'Right_To_Left': 'R', 'Arabic_Letter': 'AL',
              'European_Terminator': 'ET', 'Unknown': 'XX', 'Ideographic': 'ID',
              'Prefix_Numeric': 'PR', 'Neutral': 'N', 'Wide': 'W'}


def parse_ranges(name, field=1, missing=True, filt=None):
    """Return a dict cp->value for a file of 'range ; value' lines; also
    returns the @missing defaults as a list of (lo, hi, value)."""
    vals = {}
    defaults = []
    with open(os.path.join(DATA, name), encoding='utf-8') as f:
        for line in f:
            m = re.match(r'#\s*@missing:\s*([0-9A-F]+)(?:\.\.([0-9A-F]+))?\s*;\s*([^;#\s]+)', line)
            if m and missing:
                lo = int(m.group(1), 16)
                hi = int(m.group(2) or m.group(1), 16)
                defaults.append((lo, hi, LONG_NAMES.get(m.group(3), m.group(3))))
                continue
            line = line.split('#', 1)[0].strip()
            if not line:
                continue
            parts = [p.strip() for p in line.split(';')]
            if filt and not filt(parts):
                continue
            r = parts[0]
            if '..' in r:
                lo, hi = (int(x, 16) for x in r.split('..'))
            else:
                lo = hi = int(r, 16)
            v = parts[field]
            for cp in range(lo, hi + 1):
                vals[cp] = v
    return vals, defaults


def to_ranges(lookup, default):
    """Collapse cp->value (with a default) into (lo, hi, value) ranges that
    skip the default value."""
    out = []
    cur = None
    for cp in range(MAXCP + 1):
        v = lookup(cp)
        if v == default:
            if cur:
                out.append(cur)
                cur = None
            continue
        if cur and cur[2] == v and cur[1] == cp - 1:
            cur = (cur[0], cp, v)
        else:
            if cur:
                out.append(cur)
            cur = (cp, cp, v)
    if cur:
        out.append(cur)
    return out


def with_defaults(vals, defaults, base):
    # Later @missing lines take precedence over earlier ones (UCD convention).
    def look(cp):
        v = vals.get(cp)
        if v is not None:
            return v
        d = base
        for lo, hi, dv in defaults:
            if lo <= cp <= hi:
                d = dv
        return d
    return look


def emit_table(lines, name, ranges, enum_index):
    lines.append('  %sStart: array[0..%d] of UInt32 = (' % (name, len(ranges) - 1))
    lines.extend(wrap(['$%X' % r[0] for r in ranges]))
    lines.append('  %sEnd: array[0..%d] of UInt32 = (' % (name, len(ranges) - 1))
    lines.extend(wrap(['$%X' % r[1] for r in ranges]))
    lines.append('  %sValue: array[0..%d] of UInt8 = (' % (name, len(ranges) - 1))
    lines.extend(wrap([str(enum_index[r[2]]) for r in ranges]))


def wrap(items, per=12):
    out = []
    for i in range(0, len(items), per):
        chunk = ', '.join(items[i:i + per])
        out.append('    ' + chunk + (',' if i + per < len(items) else ');'))
    return out


def main():
    # Grapheme_Cluster_Break
    gcb_vals, _ = parse_ranges('GraphemeBreakProperty.txt', missing=False)
    gcb_enum = ['Other', 'CR', 'LF', 'Control', 'Extend', 'ZWJ', 'Regional_Indicator',
                'Prepend', 'SpacingMark', 'L', 'V', 'T', 'LV', 'LVT']
    gcb = to_ranges(lambda cp: gcb_vals.get(cp, 'Other'), 'Other')

    # Extended_Pictographic
    ep_vals, _ = parse_ranges('emoji-data.txt', missing=False,
                              filt=lambda p: p[1] == 'Extended_Pictographic')
    ep = to_ranges(lambda cp: 'Y' if cp in ep_vals else 'N', 'N')

    # Indic_Conjunct_Break
    incb_vals, _ = parse_ranges('DerivedCoreProperties-InCB.txt', field=2, missing=False)
    incb_enum = ['None', 'Linker', 'Consonant', 'Extend']
    incb = to_ranges(lambda cp: incb_vals.get(cp, 'None'), 'None')

    # Line_Break
    lb_vals, lb_def = parse_ranges('LineBreak.txt')
    lb_enum = ['XX', 'BK', 'CR', 'LF', 'CM', 'NL', 'SG', 'WJ', 'ZW', 'GL', 'SP', 'ZWJ',
               'B2', 'BA', 'BB', 'HY', 'CB', 'CL', 'CP', 'EX', 'IN', 'NS', 'OP', 'QU',
               'IS', 'NU', 'PO', 'PR', 'SY', 'AI', 'AK', 'AL', 'AP', 'AS', 'CJ', 'EB',
               'EM', 'H2', 'H3', 'HL', 'ID', 'JL', 'JV', 'JT', 'RI', 'SA', 'VF', 'VI']
    lbl = with_defaults(lb_vals, lb_def, 'XX')
    lb = to_ranges(lbl, 'XX')
    for r in lb:
        assert r[2] in lb_enum, r

    # East_Asian_Width
    eaw_vals, eaw_def = parse_ranges('EastAsianWidth.txt')
    eaw_enum = ['N', 'A', 'H', 'W', 'F', 'Na']
    eaw = to_ranges(with_defaults(eaw_vals, eaw_def, 'N'), 'N')

    # Bidi_Class
    bc_vals, bc_def = parse_ranges('DerivedBidiClass.txt')
    bc_enum = ['L', 'R', 'AL', 'EN', 'ES', 'ET', 'AN', 'CS', 'NSM', 'BN', 'B', 'S', 'WS',
               'ON', 'LRE', 'LRO', 'RLE', 'RLO', 'PDF', 'LRI', 'RLI', 'FSI', 'PDI']
    bc = to_ranges(with_defaults(bc_vals, bc_def, 'L'), 'L')

    # General categories needed by line breaking: Pi, Pf, and unassigned (Cn).
    gc = {}
    assigned = set()
    with open(os.path.join(DATA, '..', '..', 'data', 'unicode', 'UnicodeData-gc.txt')
              if False else os.path.join(DATA, 'UnicodeData-gc.txt'), encoding='utf-8') as f:
        for line in f:
            if not line.strip() or line.startswith('#'):
                continue
            r, v = [p.strip() for p in line.split(';')]
            lo, hi = (int(x, 16) for x in r.split('..')) if '..' in r else (int(r, 16),) * 2
            for cp in range(lo, hi + 1):
                gc[cp] = v
                assigned.add(cp)
    gc_enum = ['Other', 'Pi', 'Pf', 'Cn']
    gcr = to_ranges(lambda cp: gc.get(cp, 'Cn') if gc.get(cp, 'Cn') in ('Pi', 'Pf', 'Cn') else 'Other',
                    'Other')

    # Bidi brackets and mirroring.
    brackets = []
    with open(os.path.join(DATA, 'BidiBrackets.txt'), encoding='utf-8') as f:
        for line in f:
            line = line.split('#', 1)[0].strip()
            if not line:
                continue
            a, b, t = [p.strip() for p in line.split(';')]
            brackets.append((int(a, 16), int(b, 16), 1 if t == 'o' else 2))
    mirrors = []
    with open(os.path.join(DATA, 'BidiMirroring.txt'), encoding='utf-8') as f:
        for line in f:
            line = line.split('#', 1)[0].strip()
            if not line:
                continue
            a, b = [p.strip() for p in line.split(';')]
            mirrors.append((int(a, 16), int(b, 16)))

    L = []
    L.append('{')
    L.append('  Blaise Canvas UI')
    L.append('  Copyright (c) 2026 Graeme Geldenhuys')
    L.append('  SPDX-License-Identifier: Apache-2.0 WITH Swift-exception')
    L.append('  Licensed under the Apache License v2.0 with Runtime Library Exception.')
    L.append('  See LICENSE file in the project root for full license terms.')
    L.append('}')
    L.append('')
    L.append('{ GENERATED by tools/gen_unicode_tables.py from the Unicode Character')
    L.append('  Database 15.1.0 in data/unicode (Unicode licence: data/unicode/LICENSE.txt).')
    L.append('  Do not edit by hand.')
    L.append('')
    L.append('  Character properties used by text segmentation and bidi: range tables')
    L.append('  searched in O(log n).  Written to move to the Blaise stdlib later (D23). }')
    L.append('')
    L.append('unit cui.core.unicodedata;')
    L.append('')
    L.append('interface')
    L.append('')
    L.append('type')
    L.append('  TGraphemeBreak = (' + ', '.join('gb' + v.replace('_', '') for v in gcb_enum) + ');')
    L.append('  TIndicConjunctBreak = (' + ', '.join('icb' + v for v in incb_enum) + ');')
    L.append('  TLineBreakClass = (' + ', '.join('lb' + v for v in lb_enum) + ');')
    L.append('  TEastAsianWidth = (' + ', '.join('ea' + v for v in eaw_enum) + ');')
    L.append('  TBidiClass = (' + ', '.join('bc' + v for v in bc_enum) + ');')
    L.append('  TBracketType = (btNone, btOpen, btClose);')
    L.append('')
    L.append('const')
    L.append("  UnicodeVersion = '15.1.0';")
    L.append('')
    L.append('function GraphemeBreakOf(ACodepoint: UInt32): TGraphemeBreak;')
    L.append('function IsExtendedPictographic(ACodepoint: UInt32): Boolean;')
    L.append('function IndicConjunctBreakOf(ACodepoint: UInt32): TIndicConjunctBreak;')
    L.append('function LineBreakClassOf(ACodepoint: UInt32): TLineBreakClass;')
    L.append('function EastAsianWidthOf(ACodepoint: UInt32): TEastAsianWidth;')
    L.append('function BidiClassOf(ACodepoint: UInt32): TBidiClass;')
    L.append('function IsInitialPunctuation(ACodepoint: UInt32): Boolean;')
    L.append('function IsFinalPunctuation(ACodepoint: UInt32): Boolean;')
    L.append('function IsUnassigned(ACodepoint: UInt32): Boolean;')
    L.append('{ For a paired bracket: its type and its pair; btNone otherwise. }')
    L.append('function BracketOf(ACodepoint: UInt32; out APair: UInt32): TBracketType;')
    L.append('{ The mirrored glyph''s code point, or ACodepoint itself. }')
    L.append('function MirrorOf(ACodepoint: UInt32): UInt32;')
    L.append('')
    L.append('implementation')
    L.append('')
    L.append('const')
    emit_table(L, 'Gcb', gcb, {v: i for i, v in enumerate(gcb_enum)})
    emit_table(L, 'Ep', ep, {'Y': 1})
    emit_table(L, 'Incb', incb, {v: i for i, v in enumerate(incb_enum)})
    emit_table(L, 'Lb', lb, {v: i for i, v in enumerate(lb_enum)})
    emit_table(L, 'Eaw', eaw, {v: i for i, v in enumerate(eaw_enum)})
    emit_table(L, 'Bc', bc, {v: i for i, v in enumerate(bc_enum)})
    emit_table(L, 'Gc', gcr, {v: i for i, v in enumerate(gc_enum)})
    L.append('  BracketCode: array[0..%d] of UInt32 = (' % (len(brackets) - 1))
    L.extend(wrap(['$%X' % b[0] for b in brackets]))
    L.append('  BracketPair: array[0..%d] of UInt32 = (' % (len(brackets) - 1))
    L.extend(wrap(['$%X' % b[1] for b in brackets]))
    L.append('  BracketKind: array[0..%d] of UInt8 = (' % (len(brackets) - 1))
    L.extend(wrap([str(b[2]) for b in brackets]))
    L.append('  MirrorCode: array[0..%d] of UInt32 = (' % (len(mirrors) - 1))
    L.extend(wrap(['$%X' % m[0] for m in mirrors]))
    L.append('  MirrorPair: array[0..%d] of UInt32 = (' % (len(mirrors) - 1))
    L.extend(wrap(['$%X' % m[1] for m in mirrors]))
    L.append('')
    L.append('''{ Index of the range containing ACodepoint, or -1. }
function FindRange(const AStarts, AEnds: array of UInt32; ACodepoint: UInt32): Int;
var
  Lo, Hi, Mid: Int;
begin
  Lo := 0;
  Hi := Length(AStarts) - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if ACodepoint < AStarts[Mid] then
      Hi := Mid - 1
    else if ACodepoint > AEnds[Mid] then
      Lo := Mid + 1
    else
      Exit(Mid);
  end;
  Result := -1;
end;

function FindCode(const ACodes: array of UInt32; ACodepoint: UInt32): Int;
var
  Lo, Hi, Mid: Int;
begin
  Lo := 0;
  Hi := Length(ACodes) - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if ACodepoint < ACodes[Mid] then
      Hi := Mid - 1
    else if ACodepoint > ACodes[Mid] then
      Lo := Mid + 1
    else
      Exit(Mid);
  end;
  Result := -1;
end;

function GraphemeBreakOf(ACodepoint: UInt32): TGraphemeBreak;
var
  I: Int;
begin
  I := FindRange(GcbStart, GcbEnd, ACodepoint);
  if I < 0 then
    Result := gbOther
  else
    Result := TGraphemeBreak(GcbValue[I]);
end;

function IsExtendedPictographic(ACodepoint: UInt32): Boolean;
begin
  Result := FindRange(EpStart, EpEnd, ACodepoint) >= 0;
end;

function IndicConjunctBreakOf(ACodepoint: UInt32): TIndicConjunctBreak;
var
  I: Int;
begin
  I := FindRange(IncbStart, IncbEnd, ACodepoint);
  if I < 0 then
    Result := icbNone
  else
    Result := TIndicConjunctBreak(IncbValue[I]);
end;

function LineBreakClassOf(ACodepoint: UInt32): TLineBreakClass;
var
  I: Int;
begin
  I := FindRange(LbStart, LbEnd, ACodepoint);
  if I < 0 then
    Result := lbXX
  else
    Result := TLineBreakClass(LbValue[I]);
end;

function EastAsianWidthOf(ACodepoint: UInt32): TEastAsianWidth;
var
  I: Int;
begin
  I := FindRange(EawStart, EawEnd, ACodepoint);
  if I < 0 then
    Result := eaN
  else
    Result := TEastAsianWidth(EawValue[I]);
end;

function BidiClassOf(ACodepoint: UInt32): TBidiClass;
var
  I: Int;
begin
  I := FindRange(BcStart, BcEnd, ACodepoint);
  if I < 0 then
    Result := bcL
  else
    Result := TBidiClass(BcValue[I]);
end;

function GcClass(ACodepoint: UInt32): Int;
var
  I: Int;
begin
  I := FindRange(GcStart, GcEnd, ACodepoint);
  if I < 0 then
    Result := 0
  else
    Result := GcValue[I];
end;

function IsInitialPunctuation(ACodepoint: UInt32): Boolean;
begin
  Result := GcClass(ACodepoint) = 1;
end;

function IsFinalPunctuation(ACodepoint: UInt32): Boolean;
begin
  Result := GcClass(ACodepoint) = 2;
end;

function IsUnassigned(ACodepoint: UInt32): Boolean;
begin
  Result := GcClass(ACodepoint) = 3;
end;

function BracketOf(ACodepoint: UInt32; out APair: UInt32): TBracketType;
var
  I: Int;
begin
  I := FindCode(BracketCode, ACodepoint);
  if I < 0 then
  begin
    APair := ACodepoint;
    Exit(btNone);
  end;
  APair := BracketPair[I];
  Result := TBracketType(BracketKind[I]);
end;

function MirrorOf(ACodepoint: UInt32): UInt32;
var
  I: Int;
begin
  I := FindCode(MirrorCode, ACodepoint);
  if I < 0 then
    Result := ACodepoint
  else
    Result := MirrorPair[I];
end;

end.''')
    with open(OUT, 'w', encoding='utf-8') as f:
        f.write('\n'.join(L) + '\n')
    print('wrote', OUT, 'ranges: gcb', len(gcb), 'lb', len(lb), 'bc', len(bc), 'eaw', len(eaw))


if __name__ == '__main__':
    main()
