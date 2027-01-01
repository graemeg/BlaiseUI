#!/usr/bin/env python3
"""Check that BlaiseUI code uses American spelling.

The convention (docs/design-overview.adoc, "Spelling"): prose, that is
documentation, comments and user-visible text, is British English;
identifiers and file names are American English, as in the VCL, the LCL,
Qt, Cocoa and the Blaise RTL: TColor, alCenter, wsMaximized.

This script reads every tracked .pas file, skips comments and string
literals, and reports each identifier that uses a British spelling.  It
also reports tracked file names that do.  It exits with status 1 when it
finds any, so it can guard a commit or a CI job:

    python3 scripts/check-spelling.py

The same rules, as AMERICAN(), let a one-off rewrite convert identifiers.
"""
import re
import subprocess
import sys

# Verb stems that end in -is(e|es|ed|ing|er|ers|ation|ations) in British
# English and -iz(...) in American English.  Each stem is listed without
# the final 's'.
IZE_STEMS = (
    'normali', 'rasteri', 'recogni', 'capitali', 'quanti', 'maximi',
    'minimi', 'initiali', 'seriali', 'optimi', 'synchroni', 'customi',
    'finali', 'utili', 'summari', 'visuali', 'locali', 'prioriti',
    'speciali', 'saniti', 'tokeni', 'stabili', 'digiti', 'organi',
    'categori', 'characteri', 'standardi', 'serialis'[:-1], 'realiz'[:-1],
)

# Plain word pairs, British first.  Matched case-sensitively in the two
# forms Word and word, so CamelCase identifiers are caught in the middle.
WORDS = (
    ('Centred', 'Centered'), ('Centring', 'Centering'),
    ('Centre', 'Center'), ('Colour', 'Color'),
    ('Cancelled', 'Canceled'), ('Cancelling', 'Canceling'),
    ('Licence', 'License'), ('Grey', 'Gray'),
    ('Behaviour', 'Behavior'), ('Neighbour', 'Neighbor'),
    ('Favour', 'Favor'), ('Honour', 'Honor'), ('Flavour', 'Flavor'),
    ('Labelled', 'Labeled'), ('Labelling', 'Labeling'),
    ('Modelled', 'Modeled'), ('Modelling', 'Modeling'),
    ('Signalled', 'Signaled'), ('Signalling', 'Signaling'),
    ('Travelled', 'Traveled'), ('Travelling', 'Traveling'),
    ('Analyse', 'Analyze'), ('Catalogue', 'Catalog'),
    ('Defence', 'Defense'), ('Metre', 'Meter'),
    ('Artefact', 'Artifact'), ('Judgement', 'Judgment'),
    ('Programme', 'Program'), ('Ageing', 'Aging'),
)

_IZE = re.compile(
    r'(?i)(' + '|'.join(IZE_STEMS) + r')s(?=(?:e|es|ed|ing|er|ers|ation|ations)(?![a-z]))')
_WORDS = []
for _b, _a in WORDS:
    _WORDS.append((re.compile(_b), _a))
    _WORDS.append((re.compile(_b[0].lower() + _b[1:]), _a[0].lower() + _a[1:]))
# Longer British forms first, so 'Centred' is not half-eaten by 'Centre'.
_WORDS.sort(key=lambda p: -len(p[0].pattern))


def american(token):
    """Return TOKEN with its British spellings made American."""
    out = _IZE.sub(lambda m: m.group(1) + 'z', token)
    for rx, repl in _WORDS:
        out = rx.sub(repl, out)
    return out


def regions(src):
    """Split Pascal source into (kind, text) runs: code, comment, string."""
    out = []
    n = len(src)
    i = 0
    start = 0

    def flush(end):
        if end > start:
            out.append(('code', src[start:end]))

    while i < n:
        c = src[i]
        if c == '/' and src.startswith('//', i):
            flush(i)
            j = src.find('\n', i)
            j = n if j < 0 else j
            out.append(('comment', src[i:j]))
            i = start = j
        elif c == '{' and not src.startswith('{$', i):
            flush(i)
            j = src.find('}', i)
            j = n - 1 if j < 0 else j
            out.append(('comment', src[i:j + 1]))
            i = start = j + 1
        elif c == '{':
            j = src.find('}', i)
            i = (n if j < 0 else j + 1)
        elif c == '(' and src.startswith('(*', i):
            flush(i)
            j = src.find('*)', i)
            j = n - 2 if j < 0 else j
            out.append(('comment', src[i:j + 2]))
            i = start = j + 2
        elif c == "'":
            flush(i)
            if TEXT_BLOCK.match(src, i):
                # A text block opens with three quotes at the end of a
                # line; four quotes in a row is a quoted apostrophe.
                j = src.find("'''", src.find('\n', i))
                j = n - 3 if j < 0 else j
                out.append(('string', src[i:j + 3]))
                i = start = j + 3
            else:
                j = i + 1
                while j < n:
                    if src[j] == "'":
                        if j + 1 < n and src[j + 1] == "'":
                            j += 2
                            continue
                        break
                    if src[j] == '\n':
                        break
                    j += 1
                out.append(('string', src[i:j + 1]))
                i = start = j + 1
        else:
            i += 1
    flush(n)
    return out


TEXT_BLOCK = re.compile(r"'''[ \t]*\r?\n")
IDENT = re.compile(r'[A-Za-z_][A-Za-z0-9_]*')


def tracked(pattern=None):
    args = ['git', 'ls-files'] + ([pattern] if pattern else [])
    return subprocess.check_output(args, text=True).split('\n')[:-1]


def main():
    bad = []
    for path in tracked():
        base = path.rsplit('/', 1)[-1]
        if american(base) != base:
            bad.append('%s: file name is British (%s)' % (path, american(base)))
    for path in tracked('*.pas'):
        with open(path, encoding='utf-8') as fh:
            src = fh.read()
        line = 1
        for kind, text in regions(src):
            if kind == 'code':
                for m in IDENT.finditer(text):
                    tok = m.group(0)
                    if american(tok) != tok:
                        ln = line + text.count('\n', 0, m.start())
                        bad.append('%s:%d: %s -> %s' % (path, ln, tok, american(tok)))
            line += text.count('\n')
    for b in bad:
        print(b)
    if bad:
        print('\n%d British spelling(s) in identifiers or file names.' % len(bad))
        return 1
    print('Identifiers and file names use American spelling.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
