#!/bin/bash
# BlaiseUI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Regenerate the front covers of the EPUB books
# (docs/manual/<book>/images/cover.png, 1600x2400).  Each shows a step of the
# tutorial, taken at twice the size by tutorial-screenshots/Shot.pas, except
# the Programming Guide's, which shows guide-cover/Shot.pas's window.  The
# covers carry no version, so they need no change for a release.
# Needs ImageMagick 7 (magick).  Usage: scripts/book-covers.sh
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BLAISE=$(command -v "${PASBUILD_COMPILER:-blaise}")
FONTS="$ROOT/text/src/main/pascal/fonts"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
UNITS=()
for d in "$ROOT"/*/src/main/pascal; do UNITS+=(--unit-path "$d"); done

# shot <step>: a 2x screenshot of the step, in $WORK/step<step>.png
shot() {
  local log="$WORK/shot$1.log"
  if ! "$BLAISE" --source "$ROOT/scripts/tutorial-screenshots/Shot.pas" --output "$WORK/shot$1" \
      --unit-cache "$WORK/units$1" \
      --unit-path "$ROOT/docs/manual/tutorial/examples/step$1/src/main/pascal" \
      "${UNITS[@]}" > "$log" 2>&1; then
    grep -v '^note:' "$log" >&2
    exit 1
  fi
  "$WORK/shot$1" "$1" "$WORK/step$1.png" 2
}

# guide_shot: a 2x screenshot of the Programming Guide's window, in
# $WORK/guide.png
guide_shot() {
  local log="$WORK/guide.log"
  if ! "$BLAISE" --source "$ROOT/scripts/guide-cover/Shot.pas" --output "$WORK/guideshot" \
      --unit-cache "$WORK/unitsguide" \
      --unit-path "$ROOT/docs/manual/programming-guide/examples/src/main/pascal" \
      "${UNITS[@]}" > "$log" 2>&1; then
    grep -v '^note:' "$log" >&2
    exit 1
  fi
  "$WORK/guideshot" "$WORK/guide.png"
}

# cover <step> <title> <subtitle> <book>
cover() {
  local w=1360 h x out="$ROOT/docs/manual/$4/images/cover.png"
  mkdir -p "$(dirname "$out")"
  magick "$WORK/$1.png" -filter Lanczos -resize ${w}x "$WORK/s.png"
  h=$(magick identify -format %h "$WORK/s.png")
  # rounded corners, then a shadow
  magick -size ${w}x"$h" xc:none -fill white \
    -draw "roundrectangle 0,0,$((w - 1)),$((h - 1)),18,18" "$WORK/mask.png"
  magick "$WORK/s.png" "$WORK/mask.png" -alpha off -compose CopyOpacity -composite "$WORK/r.png"
  magick "$WORK/r.png" \( +clone -background black -shadow 60x30+0+24 \) +swap \
    -background none -layers merge +repage "$WORK/rs.png"
  x=$(((1600 - $(magick identify -format %w "$WORK/rs.png")) / 2))
  magick -size 1600x2400 gradient:'#1b3f9c'-'#0b1531' \
    -font "$FONTS/NotoSans-Bold.ttf" -fill '#8fb6ff' -pointsize 52 -annotate +120+210 'BlaiseUI' \
    -fill '#ffffff' -pointsize 128 -interline-spacing -10 -annotate +114+420 "$2" \
    -font "$FONTS/NotoSans-Regular.ttf" -fill '#c9d6f2' -pointsize 50 -interline-spacing 6 \
    -annotate +120+716 "$3" \
    "$WORK/rs.png" -geometry +$x+900 -composite \
    -font "$FONTS/NotoSans-Regular.ttf" -fill '#c9d6f2' -pointsize 50 \
    -gravity SouthWest -annotate +120+92 'Graeme Geldenhuys' \
    -fill '#8fb6ff' -gravity SouthEast -annotate +120+92 'github.com/graemeg/BlaiseUI' \
    -strip "$out"
  echo "wrote $out"
}

shot 08
shot 09
cover step08 'Getting Started
with BlaiseUI' 'Setting up, and the ideas
you need to write an application' getting-started
cover step09 'BlaiseUI Tutorial
Pocket Ledger' 'An expense tracker, built
in nine steps' tutorial
guide_shot
cover guide 'The BlaiseUI
Programming Guide' 'How BlaiseUI works, and
why it works that way' programming-guide
