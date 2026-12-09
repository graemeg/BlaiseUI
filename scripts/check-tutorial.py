#!/usr/bin/env python3
# BlaiseUI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Check that every Pascal listing in docs/manual/tutorial/book.adoc is real code:
# each listing under "== Step N" must appear in docs/manual/tutorial/examples/stepNN,
# in one source file, line for line.  A line holding just "..." in a
# listing stands for left-out code: the parts around it are checked on
# their own.  Usage: scripts/check-tutorial.py
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
doc = open(os.path.join(ROOT, 'docs/manual/tutorial/book.adoc')).read().splitlines()


def sources(step):
    d = os.path.join(ROOT, 'docs/manual/tutorial/examples/step%02d' % step)
    files = glob.glob(d + '/src/**/*.pas', recursive=True)
    return [(f, [l.rstrip() for l in open(f).read().splitlines()]) for f in files]


def found(chunk, files):
    n = len(chunk)
    for _, lines in files:
        for i in range(len(lines) - n + 1):
            if lines[i:i + n] == chunk:
                return True
    return False


step = 0
failures = 0
checked = 0
i = 0
while i < len(doc):
    m = re.match(r'^== Step (\d+)', doc[i])
    if m:
        step = int(m.group(1))
    if doc[i].startswith(('[source,blaise]', '[source,pascal]')) and doc[i + 1] == '----':
        j = i + 2
        block = []
        while doc[j] != '----':
            block.append(doc[j].rstrip())
            j += 1
        if step > 0:
            chunk = []
            for line in block + ['...']:
                if line.strip() == '...':
                    if chunk:
                        checked += 1
                        if not found(chunk, sources(step)):
                            failures += 1
                            print('step %d, listing at line %d: not found in docs/manual/tutorial/examples/step%02d'
                                  % (step, i + 1, step))
                            print('  first line: ' + chunk[0])
                    chunk = []
                else:
                    chunk.append(line)
        i = j
    i += 1

print('%d listing parts checked, %d not found' % (checked, failures))
sys.exit(1 if failures else 0)
