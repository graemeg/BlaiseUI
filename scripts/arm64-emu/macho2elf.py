# Blaise Canvas UI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Rewrite Blaise's macos-arm64 assembly (Mach-O syntax) as GNU as input for
# an ELF aarch64 object: section names, @PAGE/@PAGEOFF relocations, weak
# definitions, libc's leading underscore, and duplicate weak bodies (a
# Mach-O file may repeat a .weak_definition; an ELF file may not).
# Usage: python3 macho2elf.py <in.s> <out.s>
import re
import sys

src = open(sys.argv[1]).read().splitlines()
out = []
seen = set()
skip = False
label = re.compile(r'^([A-Za-z_.$][A-Za-z0-9_.$]*):\s*$')
for line in src:
    m = label.match(line)
    if m and not m.group(1).startswith('L'):
        name = m.group(1)
        if name in seen:
            skip = True
            continue
        seen.add(name)
        skip = False
    elif skip and line.startswith(('.globl', '.weak', '.section', '.text', '.data', '.bss')):
        skip = False
    if skip:
        continue
    line = re.sub(r'^\.section __DATA,__(thread_)?bss', '.bss', line)
    line = re.sub(r'^\.section __DATA,__[a-z_]+', '.data', line)
    line = re.sub(r'^\.section __TEXT,__[a-z_]+', '.section .rodata', line)
    line = re.sub(r'^\.weak_definition', '.weak', line)
    line = re.sub(r'([A-Za-z0-9_.$]+)@PAGEOFF', r':lo12:\1', line)
    line = re.sub(r'([A-Za-z0-9_.$]+)@PAGE', r'\1', line)
    out.append(line)
# Darwin thread variables: a descriptor tv_X is {thunk, key, &ts_X}.  Put
# ts_X's size in the key slot, so the shim's per-thread copy knows how much
# to allocate and copy (shim.s, darwin.c).
sizes = {}
current = None
DATA = {'.byte': 1, '.word': 4, '.quad': 8, '.double': 8}
for line in out:
    m = label.match(line)
    if m:
        current = m.group(1) if re.match(r'_?ts_', m.group(1)) else None
        if current:
            sizes[current] = 0
        continue
    if current:
        parts = line.split(None, 1)
        if parts and parts[0] == '.zero':
            sizes[current] += int(parts[1])
        elif parts and parts[0] in DATA:
            sizes[current] += DATA[parts[0]] * len(parts[1].split(','))
        elif parts and not parts[0].startswith('.balign'):
            current = None
for i in range(len(out) - 2):
    if out[i].strip() == '.quad __tlv_bootstrap' and out[i + 1].strip() == '.quad 0':
        target = out[i + 2].split()[-1]
        out[i + 1] = '\t.quad %d' % max(sizes.get(target, 0), 8)
text = '\n'.join(out) + '\n'

# A lower-case name with one leading underscore is a C symbol (_memcpy);
# Blaise's own lower-case symbols carry these prefixes.
BLAISE_PREFIXES = ('cui', 'rtl', 'vtable', 'itab', 'impllist', 'typeinfo', 'g_', 'blaise')


# The RTL's Linux layout describes x86-64's struct stat; darwin.c converts.
RENAME = {'stat': 'emu_stat', 'lstat': 'emu_lstat', 'fstat': 'emu_fstat'}


def strip(m):
    if m.group(1).startswith(BLAISE_PREFIXES):
        return m.group(0)
    return RENAME.get(m.group(1), m.group(1))


text = re.sub(r'(?<![A-Za-z0-9_.$])_([a-z][a-z0-9_]*)(?![A-Za-z0-9_.$])', strip, text)
open(sys.argv[2], 'w').write(text)
