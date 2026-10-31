#!/bin/sh
# Blaise Canvas UI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Run the widget tests with every window rendered by Metal (macOS only;
# docs/rendering-design.adoc, D37).  The widgets test runner is built with
# cui.toolkit.metal linked and UseMetalSurfaceRenderer installed, so each
# frame goes through the GPU canvas and the Metal executor and is read back
# into the headless surface; goldens are compared within the GPU tolerance.
# A separate program because the widgets module must not depend on Metal.
# Usage: scripts/check-metal-goldens.sh [path-to-blaise]
set -e
BLAISE=${1:-${PASBUILD_COMPILER:-blaise}}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/widgets/target"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"
# The widgets test runner's units, with Metal installed before the run.
sed -e 's/program TestRunner;/program MetalGoldens;/' \
    -e 's/  cui\.toolkit\.gpu;/  cui.toolkit.gpu, cui.toolkit.metal;/' \
    -e 's/  UseRendererFromEnvironment();/  UseMetalSurfaceRenderer();/' \
    "$ROOT/widgets/src/test/pascal/testrunner.pas" > "$TMP/MetalGoldens.pas"
UNITS=""
for M in core platform platform-cocoa graphics graphics-gpu graphics-metal text toolkit \
         toolkit-cocoa widgets; do
  UNITS="$UNITS --unit-path $ROOT/$M/src/main/pascal"
done
"$BLAISE" --source "$TMP/MetalGoldens.pas" $UNITS \
  --unit-path "$ROOT/widgets/src/test/pascal" --output "$OUT/MetalGoldens"
# The tests locate their goldens from the executable's directory.
cd "$OUT"
CUI_GPU_REPORT=${CUI_GPU_REPORT:-1} ./MetalGoldens
