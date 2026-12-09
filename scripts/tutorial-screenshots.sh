#!/bin/bash
# BlaiseUI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Regenerate the tutorial's screenshots (docs/manual/tutorial/images/stepNN.png).
# For each step, tutorial-screenshots/Shot.pas is compiled against that
# step's units; it opens the step's window on the headless backend, fills
# it in through the test driver, and saves a PNG.  Run it when a change to
# the toolkit changes how the steps look, and review the images.
# Usage: scripts/tutorial-screenshots.sh [step ...]   (default: all nine)
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BLAISE=$(command -v "${PASBUILD_COMPILER:-blaise}")
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
UNITS=()
for d in "$ROOT"/*/src/main/pascal; do UNITS+=(--unit-path "$d"); done
STEPS=("$@")
[ ${#STEPS[@]} -gt 0 ] || STEPS=(01 02 03 04 05 06 07 08 09)
mkdir -p "$ROOT/docs/manual/tutorial/images"
for N in "${STEPS[@]}"; do
  "$BLAISE" --source "$ROOT/scripts/tutorial-screenshots/Shot.pas" --output "$WORK/shot$N" \
    --unit-cache "$WORK/units$N" --unit-path "$ROOT/docs/manual/tutorial/examples/step$N/src/main/pascal" \
    "${UNITS[@]}" 2>&1 | grep -v '^note:' || true
  "$WORK/shot$N" "$N" "$ROOT/docs/manual/tutorial/images/step$N.png"
done
