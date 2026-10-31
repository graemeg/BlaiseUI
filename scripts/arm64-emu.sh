#!/bin/bash
# Blaise Canvas UI
# Copyright (c) 2026 Graeme Geldenhuys
# SPDX-License-Identifier: Apache-2.0 WITH Swift-exception
#
# Run Blaise's macOS arm64 code on Linux x86_64 under qemu, to reproduce
# arm64 code-generation problems without a Mac.  Blaise lists linux-arm64 as
# a target but cannot generate code for it yet, so this compiles for
# macos-arm64 with the external assembler and linker, rewrites the assembly
# as ELF (arm64-emu/macho2elf.py), swaps the Darwin RTL leaves for the Linux
# ones (layout, errno) and links statically against glibc.  The machine code
# under test is exactly what the Mac would run; only the RTL's OS layer
# differs.  See docs/arm64-emulation.adoc.
#
# Usage:
#   scripts/arm64-emu.sh setup                 install qemu-user and the aarch64 cross tools (apt)
#   scripts/arm64-emu.sh build <blaise args>   compile a program, e.g. --source X.pas --output X
#   scripts/arm64-emu.sh test <module>         build a module's tests and run them under qemu
#   scripts/arm64-emu.sh run <binary> [args]   run a built binary under qemu
#
# The compiler is $PASBUILD_COMPILER, else 'blaise' on the PATH.  Work files
# go to $CUI_ARM64_EMU_DIR (default ~/.cache/cui-arm64-emu).
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
export EMU_TOOLS="$ROOT/scripts/arm64-emu"
export EMU_WORK=${CUI_ARM64_EMU_DIR:-$HOME/.cache/cui-arm64-emu}
BLAISE=$(command -v "${PASBUILD_COMPILER:-blaise}" || true)

need_tools() {
  for t in qemu-aarch64 aarch64-linux-gnu-gcc python3; do
    command -v $t >/dev/null || { echo "missing $t: run '$0 setup'" >&2; exit 1; }
  done
  [ -n "$BLAISE" ] || { echo "no Blaise compiler: set PASBUILD_COMPILER" >&2; exit 1; }
}

blaise_arm() {
  PATH="$EMU_TOOLS/bin:$PATH" "$BLAISE" --target macos-arm64 --assembler external \
    --linker external --rtl-cache "$EMU_WORK/emu-rtl-cache" "$@"
}

# The RTL with the Linux layout and errno leaves, rebuilt when the compiler
# changes.  The RTL sources sit beside the compiler (rtl-src), as in a bundle.
ensure_rtl() {
  mkdir -p "$EMU_WORK"
  local stamp="$EMU_WORK/rtl/.compiler"
  local id; id="$BLAISE $(stat -c %Y "$(readlink -f "$BLAISE")")"
  if [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$id" ]; then return; fi
  local src; src=$(sed -n 's/^rtl-src=//p' "$(dirname "$(readlink -f "$BLAISE")")/blaise.cfg" 2>/dev/null | head -1)
  case "$src" in
    "") src="$(dirname "$(readlink -f "$BLAISE")")/rtl-src";;
    /*) ;;
    \~*) src="$HOME${src:1}";;
    *) src="$(dirname "$(readlink -f "$BLAISE")")/$src";;
  esac
  [ -f "$src/runtime.mem.pas" ] || { echo "RTL sources not found at $src" >&2; exit 1; }
  echo "building the arm64 RTL from $src" >&2
  rm -rf "$EMU_WORK/rtl"; mkdir -p "$EMU_WORK/rtl/units"
  for u in rtl.platform runtime.atomic runtime.setjmp runtime.utf8 runtime.mem runtime.str \
      runtime.set runtime.arc runtime.weak runtime.float runtime.math runtime.thread runtime.exc \
      runtime.errno.linux rtl.platform.layout.linux rtl.platform.posix; do
    PATH="$EMU_TOOLS/bin:$PATH" "$BLAISE" --backend native --assembler external --target macos-arm64 \
      --source "$src/$u.pas" --unit-path "$src" --unit-cache "$EMU_WORK/rtl/units" \
      --output "$EMU_WORK/rtl/$u.o" > "$EMU_WORK/rtl/$u.log" 2>&1 ||
      { echo "RTL unit $u failed:" >&2; tail -5 "$EMU_WORK/rtl/$u.log" >&2; exit 1; }
  done
  if [ ! -s "$EMU_WORK/libc.syms" ]; then
    aarch64-linux-gnu-nm --defined-only -g /usr/aarch64-linux-gnu/lib/libc.a \
      /usr/aarch64-linux-gnu/lib/libm.a 2>/dev/null | awk 'NF==3{print $3}' | sort -u > "$EMU_WORK/libc.syms"
  fi
  echo "$id" > "$stamp"
}

case "$1" in
  setup)
    apt-get install -y qemu-user gcc-aarch64-linux-gnu libc6-dev-arm64-cross
    ;;
  build)
    shift; need_tools; ensure_rtl
    blaise_arm "$@" 2>&1 | grep -v '^note: .* was built for another target' || true
    ;;
  test)
    need_tools; ensure_rtl
    M="$ROOT/$2"
    [ -f "$M/src/test/pascal/testrunner.pas" ] || { echo "no tests in $2" >&2; exit 1; }
    args=()
    for d in "$ROOT"/*/src/main/pascal; do args+=(--unit-path "$d"); done
    mkdir -p "$M/target"
    blaise_arm --source "$M/src/test/pascal/testrunner.pas" --output "$M/target/TestRunnerArm64" \
      --unit-cache "$EMU_WORK/units/$2" --unit-path "$M/src/test/pascal" "${args[@]}" 2>&1 |
      grep -v '^note: .* was built for another target' || true
    [ -x "$M/target/TestRunnerArm64" ] || { echo "build failed" >&2; exit 1; }
    cd "$M/target" && exec qemu-aarch64 ./TestRunnerArm64
    ;;
  run)
    shift; exec qemu-aarch64 "$@"
    ;;
  *)
    sed -n '2,/^set -e/p' "$0" | sed 's/^# \{0,1\}//' | grep -v '^set -e'
    exit 1
    ;;
esac
